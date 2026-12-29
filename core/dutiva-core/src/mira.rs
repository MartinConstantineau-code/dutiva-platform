//! Mira's conversation (Wellness): the member talks, Mira answers through
//! Wellness's `mira-chat` edge function. The server holds the conversation
//! (`portal_chat_threads`, `portal_chat_messages`), the model keys, the
//! safety guard and the crisis routing; the device sends one message at a
//! time and shows the reply as it streams.
//!
//! The rules live here, not in the apps:
//! - a message is the member's words, trimmed, at most [`MAX_MESSAGE`]
//!   characters; the language is `en` or `fr`; nothing else is sent (no
//!   consent flag, no time zone: the server reads its own);
//! - a reply that fails after the member's message was stored deletes that
//!   message, so trying again never asks twice;
//! - a reply the member stops is not deleted: the server keeps writing and
//!   saves it, and the next load shows it;
//! - a proposal Mira makes is only a proposal: a memory is written only when
//!   the member keeps it, as `model_proposed` with the message as its
//!   provenance, and the message records the answer.
//!
//! - conversations are kept: a new one never removes an old one, and an
//!   empty newest conversation is reused instead of starting another;
//! - taking back a message removes it and everything after it (her reply
//!   and its proposals), so no answer is left to a vanished question; only
//!   the member's own message can be taken back;
//! - feedback on a reply is `helpful` or `unhelpful`, one per reply (a
//!   second answer replaces the first).
//!
//! Online only: the conversation lives on the server. One part does
//! not: a crisis turn whose send never reached the server is held in
//! the encrypted vault ([`MiraUnsent`], store migration 9), so a restart
//! loses neither the member's words nor the route the turn took, and the
//! turn can go when the network returns (ADR-0005, decision 3).

use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;

use crate::api::now_rfc3339;
use crate::assistant::{Persona, no_proposals};
use crate::error::{CoreError, Result};
use crate::safety::{CrisisSignal, crisis_signal};
use crate::store::Store;
use crate::wellness_work::WellnessCoreRef;

pub use dutiva_types::wellness::{
    MiraMessage, MiraPage, MiraProposal, MiraSource, MiraThreadSummary, MiraUnsent,
};

/// The longest message the member can send (the web's composer limit).
pub const MAX_MESSAGE: usize = 4000;
/// Photos one turn can carry (the web's).
pub const MAX_PHOTOS: usize = 3;
/// The longest title a conversation can have.
pub const MAX_TITLE: usize = 80;
/// Messages loaded per page, as the web does.
pub(crate) const PAGE: u32 = 50;
/// Seconds the device may hold an unsent crisis turn before it waits for
/// the member instead of going by itself: a day. Sending someone's words
/// a day later, unprompted, could arrive after the moment has moved on —
/// so past it, the bubble offers the member the send instead.
pub const UNSENT_MAX_AGE_SECS: i64 = 24 * 60 * 60;

/// A message's words as one plain line: markdown marks dropped, spaces
/// folded, clipped at a word near `n` characters.
#[must_use]
pub fn preview_line(content: &str, n: usize) -> String {
    let plain: String = content
        .lines()
        .map(|l| l.trim_start_matches(['#', '>', '-', '*', ' ']))
        .collect::<Vec<_>>()
        .join(" ")
        .replace(['*', '_', '`'], "");
    let flat = plain.split_whitespace().collect::<Vec<_>>().join(" ");
    if flat.chars().count() <= n {
        return flat;
    }
    let cut: String = flat.chars().take(n).collect();
    let at = cut.rfind(' ').filter(|&i| i > n / 2).unwrap_or(cut.len());
    format!("{}…", cut[..at].trim_end())
}

/// The list of conversations from the server's rows: newest message per
/// conversation as its preview, sorted by last activity.
fn summaries(threads: &Value, messages: &Value) -> Vec<MiraThreadSummary> {
    let msgs = messages.as_array().map_or(&[][..], Vec::as_slice);
    let mut out: Vec<MiraThreadSummary> = threads
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|t| {
            let id = t["id"].as_str()?.to_owned();
            let latest = msgs
                .iter()
                .filter(|m| m["thread_id"].as_str() == Some(&id))
                .max_by(|a, b| {
                    a["created_at"]
                        .as_str()
                        .unwrap_or("")
                        .cmp(b["created_at"].as_str().unwrap_or(""))
                });
            let title = t["title"]
                .as_str()
                .map(str::trim)
                .filter(|s| !s.is_empty() && *s != "conversation")
                .map(str::to_owned);
            Some(MiraThreadSummary {
                title,
                preview: latest
                    .and_then(|m| m["content"].as_str())
                    .map(|c| preview_line(c, 60))
                    .filter(|p| !p.is_empty()),
                preview_role: latest.and_then(|m| m["role"].as_str()).map(str::to_owned),
                has_photo: latest
                    .is_some_and(|m| m["meta"]["imageCount"].as_u64().unwrap_or(0) > 0),
                last_at: latest
                    .and_then(|m| m["created_at"].as_str())
                    .or_else(|| t["created_at"].as_str())
                    .unwrap_or_default()
                    .to_owned(),
                id,
            })
        })
        .collect();
    out.sort_by(|a, b| b.last_at.cmp(&a.last_at));
    out
}

fn plain_id(id: &str) -> Result<&str> {
    if !id.is_empty() && id.len() <= 64 && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-')
    {
        Ok(id)
    } else {
        Err(CoreError::InvalidMessage)
    }
}

/// The key a held turn takes when no thread could be had: Mira opened
/// with no network, so the server never named one. A crisis turn still
/// holds — the card never waits on the network — and the next
/// [`Core::mira_thread`] adopts it onto the real thread.
pub const UNSENT_NO_THREAD: &str = "";

/// A held turn's key: a thread id, or [`UNSENT_NO_THREAD`].
fn unsent_key(thread_id: &str) -> Result<&str> {
    if thread_id == UNSENT_NO_THREAD {
        Ok(UNSENT_NO_THREAD)
    } else {
        plain_id(thread_id)
    }
}

/// Whether a turn held at `held_at` has aged past [`UNSENT_MAX_AGE_SECS`]
/// by `now` (both RFC 3339). A time that will not parse reads as fresh,
/// so the turn still goes.
#[must_use]
pub fn unsent_stale(held_at: &str, now: &str) -> bool {
    let (Ok(held), Ok(at)) = (
        OffsetDateTime::parse(held_at, &Rfc3339),
        OffsetDateTime::parse(now, &Rfc3339),
    ) else {
        return false;
    };
    (at - held).whole_seconds() > UNSENT_MAX_AGE_SECS
}

/// What [`Core::mira_retry_unsent`] did.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MiraRetry {
    /// The send ran to its end; the hold is cleared.
    Sent,
    /// The member stopped the stream; the hold stays (a later retry's
    /// newest-page check settles whether the words still landed).
    Stopped,
    /// The newest page already held the member's words — a response was
    /// lost after the send reached the server — so the hold cleared
    /// without a second send.
    AlreadySent,
    /// Older than [`UNSENT_MAX_AGE_SECS`] and not forced: it waits for
    /// the member's "Send now" or "Remove".
    Stale,
    /// Nothing is held for the thread.
    NotHeld,
}

/// What arrives while Mira answers, in order.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum MiraEvent {
    /// The member's message is stored, with this id.
    Member {
        /// The stored member message.
        message_id: String,
    },
    /// More of the reply: append it.
    Delta {
        /// The next piece of the reply.
        text: String,
        /// The server marked it part of a safety reply (the event's
        /// optional `"safety": true`): from this piece on, the reply is
        /// never given to a generated voice
        /// ([ADR-0004](../../../docs/archive/adr/0004-voice-sources.md),
        /// decision 4). Absent, false.
        safety: bool,
    },
    /// Mira is looking something up.
    Busy {
        /// Tool names, e.g. `web_search`.
        tools: Vec<String>,
    },
    /// Throw away what streamed so far; the reply starts over.
    Restart,
    /// The reply is this text instead (the server's guard replaced it).
    Replace {
        /// The whole reply, as saved.
        text: String,
        /// The server marked it a safety reply (`"safety": true`), as on
        /// [`MiraEvent::Delta`].
        safety: bool,
    },
    /// The reply is complete and stored.
    Done {
        /// The stored reply.
        message_id: String,
        /// What Mira proposed in it.
        proposals: Vec<MiraProposal>,
    },
}

/// A stored row of `portal_chat_messages`, as read.
#[derive(Debug, Clone, Deserialize)]
pub struct ServerMiraMessage {
    /// The row's id.
    pub id: String,
    /// `member` or `mira`.
    pub role: String,
    /// The words.
    #[serde(default)]
    pub content: Option<String>,
    /// Proposals, tools used and the guard's notes.
    #[serde(default)]
    pub meta: Value,
    /// RFC 3339.
    pub created_at: String,
}

impl ServerMiraMessage {
    fn view(self) -> MiraMessage {
        MiraMessage {
            proposals: proposals_of(&self.meta),
            image_count: self.meta["imageCount"]
                .as_u64()
                .and_then(|n| u32::try_from(n).ok())
                .unwrap_or(0),
            sources: sources_of(&self.meta, &self.role),
            id: self.id,
            role: self.role,
            content: self.content.unwrap_or_default(),
            created_at: self.created_at,
        }
    }
}

/// The sources in a message's `meta`, in the reply's own order. Only
/// Mira's messages carry them; an entry that is not one of the three
/// kinds, or that has no slug or title to show, is dropped and the
/// rest are kept.
fn sources_of(meta: &Value, role: &str) -> Vec<MiraSource> {
    if role != "mira" {
        return Vec::new();
    }
    meta.get("sources")
        .and_then(Value::as_array)
        .map_or_default(|list| {
            list.iter()
                .filter_map(|s| serde_json::from_value::<MiraSource>(s.clone()).ok())
                .filter(|s| {
                    matches!(s.kind.as_str(), "member" | "corpus" | "topic")
                        && !s.slug.is_empty()
                        && !s.title.is_empty()
                })
                .collect()
        })
}

/// The proposals in a message's `meta`, numbered.
fn proposals_of(meta: &Value) -> Vec<MiraProposal> {
    meta.get("proposals")
        .and_then(Value::as_array)
        .map_or_default(|list| {
            list.iter()
                .enumerate()
                .filter_map(|(i, p)| {
                    let mut p: MiraProposal = serde_json::from_value(p.clone()).ok()?;
                    p.index = u32::try_from(i).ok()?;
                    Some(p)
                })
                .collect()
        })
}

// ── the stream ───────────────────────────────────────────────────────────

/// One parsed event, or the server's error code mid-stream.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum StreamItem {
    /// An event for the screen.
    Event(MiraEvent),
    /// The server's error code; the turn failed.
    Error(String),
}

/// Reads `mira-chat`'s Server-Sent Events: `data: <json>` lines, events
/// separated by a blank line. Bytes may arrive split anywhere, even inside
/// a character.
#[derive(Default)]
pub struct SseParser {
    buf: Vec<u8>,
}

impl SseParser {
    /// Feeds bytes; returns the complete events they finish.
    pub fn push(&mut self, bytes: &[u8]) -> Vec<StreamItem> {
        self.buf.extend_from_slice(bytes);
        let mut out = Vec::new();
        while let Some(end) = find(&self.buf, b"\n\n") {
            let block: Vec<u8> = self.buf.drain(..end + 2).collect();
            let text = String::from_utf8_lossy(&block);
            for line in text.lines() {
                if let Some(item) = line
                    .strip_prefix("data:")
                    .and_then(|data| parse_event(data.trim()))
                {
                    out.push(item);
                }
            }
        }
        out
    }
}

fn find(hay: &[u8], needle: &[u8]) -> Option<usize> {
    hay.windows(needle.len()).position(|w| w == needle)
}

fn parse_event(data: &str) -> Option<StreamItem> {
    let v: Value = serde_json::from_str(data).ok()?;
    let text = |k: &str| v[k].as_str().unwrap_or_default().to_owned();
    // Only `true` marks a safety reply; absent or anything else is not.
    let safety = v["safety"].as_bool() == Some(true);
    Some(match v["type"].as_str()? {
        "member" => StreamItem::Event(MiraEvent::Member {
            message_id: text("messageId"),
        }),
        "delta" => StreamItem::Event(MiraEvent::Delta {
            text: text("text"),
            safety,
        }),
        "busy" => StreamItem::Event(MiraEvent::Busy {
            tools: v["tools"].as_array().map_or_default(|t| {
                t.iter()
                    .filter_map(|x| x.as_str().map(str::to_owned))
                    .collect()
            }),
        }),
        "restart" => StreamItem::Event(MiraEvent::Restart),
        "replace" => StreamItem::Event(MiraEvent::Replace {
            text: text("text"),
            safety,
        }),
        "done" => StreamItem::Event(MiraEvent::Done {
            message_id: text("messageId"),
            proposals: proposals_of(&v),
        }),
        "error" => StreamItem::Error(
            v["error"]
                .as_str()
                .filter(|c| !c.is_empty())
                .unwrap_or("mira_failed")
                .to_owned(),
        ),
        _ => return None,
    })
}

/// How a send ended without an error.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SendEnd {
    /// The reply is complete and stored.
    Done,
    /// The member stopped reading; the server may still save the reply.
    Stopped,
}

/// What a send told the core, for its rules.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SendReport {
    /// The stored member message, once known.
    pub member_id: Option<String>,
}

/// Runs one turn's stream to its end: feeds `read` into the parser and
/// every event to `on_event` (which returns false to stop). A stream that
/// ends without `done` is a failure.
///
/// # Errors
/// [`CoreError::Server`] with the server's code (`mira_unavailable`,
/// `mira_failed`), or [`CoreError::Offline`] for a broken connection.
pub fn run_stream(
    read: &mut dyn std::io::Read,
    report: &mut SendReport,
    on_event: &mut dyn FnMut(MiraEvent) -> bool,
) -> Result<SendEnd> {
    let mut parser = SseParser::default();
    let mut chunk = [0u8; 4096];
    loop {
        let n = read.read(&mut chunk).map_err(|_| CoreError::Offline)?;
        if n == 0 {
            return Err(CoreError::Server("mira_failed".into()));
        }
        for item in parser.push(&chunk[..n]) {
            match item {
                StreamItem::Error(code) => return Err(CoreError::Server(code)),
                StreamItem::Event(e) => {
                    if let MiraEvent::Member { message_id } = &e {
                        report.member_id = Some(message_id.clone());
                    }
                    let done = matches!(e, MiraEvent::Done { .. });
                    if !on_event(e) {
                        return Ok(SendEnd::Stopped);
                    }
                    if done {
                        return Ok(SendEnd::Done);
                    }
                }
            }
        }
    }
}

// ── the rules ────────────────────────────────────────────────────────────

fn check_message(message: &str) -> Result<String> {
    let m = message.trim();
    if m.is_empty() || m.chars().count() > MAX_MESSAGE {
        return Err(CoreError::InvalidMessage);
    }
    Ok(m.to_owned())
}

fn check_lang(lang: &str) -> Result<&'static str> {
    match lang {
        "en" => Ok("en"),
        "fr" => Ok("fr"),
        _ => Err(CoreError::InvalidMessage),
    }
}

impl WellnessCoreRef<'_> {
    fn wellness_only(&self) -> Result<()> {
        if self.remote.domain() == "wellness" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    /// Runs `call` with a fresh access token, renewing it once if the
    /// server says it expired.
    fn online<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => call(&self.renew(&session)?.access_token),
            other => other,
        }
    }

    /// Mira's greeting for the member arriving on Today: one short line,
    /// or `None` when she has nothing (the app then shows its own line).
    /// Fetched each time Today opens, as on the web; nothing is stored.
    /// She mentions only today's or yesterday's check-in, and is gentle
    /// after a heavy record: the server decides and guards it.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language or a product
    /// without Mira; the online errors.
    pub(crate) fn mira_greeting(&self, lang: &str) -> Result<Option<String>> {
        self.wellness_only()?;
        if self.thinks_here() {
            return self.local_mira_greeting(check_lang(lang)?);
        }
        let lang = check_lang(lang)?;
        let text = self.online(|t| self.remote.mira_greeting(t, lang))?;
        let text = text.trim();
        Ok((!text.is_empty()).then(|| text.to_owned()))
    }

    /// Mira's reflection on the check-in just saved (`mira-chat`, `kind:
    /// checkin_reflection`): one short reflection in her own words, from
    /// the saved check-in — mood, energy and sensory load as 1 to 5, the
    /// note in the member's words — rendered as words by the server,
    /// never numbers, never a score. The server guards the words;
    /// nothing is stored, no thread is touched, no memory is written.
    /// `None` when she has nothing (or nothing was said): the app shows
    /// nothing then, never an error.
    ///
    /// The device's crisis rule runs first: a note that trips it never
    /// leaves the device — `None`, and the app's support card answers
    /// instead. The note is Mira-readable by the consent line where it
    /// is written, so sending it to `mira-chat` stays inside what the
    /// member chose to share.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a scale outside 1–5, an unknown
    /// language or a product without Mira; the online errors.
    pub(crate) fn mira_checkin_reflection(
        &self,
        mood: Option<u8>,
        energy: Option<u8>,
        sensory_load: Option<u8>,
        note: &str,
        lang: &str,
    ) -> Result<Option<String>> {
        self.wellness_only()?;
        let lang = check_lang(lang)?;
        if [mood, energy, sensory_load]
            .iter()
            .flatten()
            .any(|v| !(1..=5).contains(v))
        {
            return Err(CoreError::InvalidMessage);
        }
        let note = note.trim();
        // Before any text leaves the device: crisis language gets the
        // fixed 988 care response first — never a model reflection.
        if crisis_signal(note).any() {
            return Ok(None);
        }
        if mood.is_none() && energy.is_none() && sensory_load.is_none() && note.is_empty() {
            return Ok(None);
        }
        let text = self.online(|t| {
            self.remote
                .mira_checkin_reflection(t, mood, energy, sensory_load, note, lang)
        })?;
        let text = text.trim();
        if !text.is_empty() {
            // The feed's Mira-line moment draws this without another
            // call. The day is the server's UTC day — good enough for a
            // once-a-day line; the member's own day is the app's to pass.
            let today = time::OffsetDateTime::now_utc().date().to_string();
            let _ = self.keep_mira_line(&today, text);
        }
        Ok((!text.is_empty()).then(|| text.to_owned()))
    }

    /// The member's conversation with Mira: the newest one, or a new one.
    ///
    /// A crisis turn held before any thread could be had
    /// ([`UNSENT_NO_THREAD`]) moves onto this one, so it goes with the
    /// thread's next retry; when this thread already holds a turn, the
    /// newer of the two is kept.
    ///
    /// # Errors
    /// [`CoreError::SignedOut`], [`CoreError::Offline`],
    /// [`CoreError::Server`]; [`CoreError::InvalidMessage`] for a product
    /// without Mira.
    pub(crate) fn mira_thread(&self) -> Result<String> {
        self.wellness_only()?;
        if self.thinks_here() {
            let id = self.local_mira_thread()?;
            let _ = self.db().mira_adopt_unsent(&id);
            return Ok(id);
        }
        let id = self.online(|t| self.remote.mira_thread(t))?;
        // A vault write failing here leaves the hold where it was: the
        // next call adopts it. The thread itself is still the answer.
        if plain_id(&id).is_ok() {
            let _ = self.db().mira_adopt_unsent(&id);
        }
        Ok(id)
    }

    fn remote_mira_thread_rows(&self) -> Result<Value> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        loop {
            let mut path =
                "/rest/v1/portal_chat_threads?select=id,title,created_at&order=created_at.desc,id.desc&limit=400"
                    .to_owned();
            if let Some((created_at, id)) = cursor.as_ref() {
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                crate::supabase::push_backward_key_filter(&mut path, created_at, id);
            }
            let page = self.online(|t| self.remote.get_rows(t, &path))?;
            let Some(page_rows) = page.as_array() else {
                return Err(CoreError::Server("bad_response".into()));
            };
            if page_rows.is_empty() {
                break;
            }
            for row in page_rows {
                let (Some(id), Some(created_at)) = (row["id"].as_str(), row["created_at"].as_str())
                else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(id.to_owned())
                    || !crate::supabase::backward_key_is_before(cursor.as_ref(), created_at, id)
                {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                cursor = Some((created_at.to_owned(), id.to_owned()));
                rows.push(row.clone());
            }
        }
        Ok(json!(rows))
    }

    /// The member's conversations, most recently active first, each with a
    /// preview of its newest message.
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub(crate) fn mira_threads(&self) -> Result<Vec<MiraThreadSummary>> {
        self.wellness_only()?;
        if self.thinks_here() {
            return self.local_mira_threads();
        }
        let threads = self.remote_mira_thread_rows()?;
        let ids: Vec<&str> = threads
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|t| t["id"].as_str())
            .collect();
        if ids.is_empty() {
            return Ok(Vec::new());
        }
        let query_ids: Vec<&str> = ids.iter().filter_map(|i| plain_id(i).ok()).collect();
        let mut waiting: std::collections::HashSet<&str> = query_ids.iter().copied().collect();
        let mut latest = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        while !waiting.is_empty() {
            let mut path = format!(
                "/rest/v1/portal_chat_messages?select=id,thread_id,role,content,meta,created_at\
                 &thread_id=in.({})&order=created_at.desc,id.desc&limit=400",
                query_ids.join(",")
            );
            if let Some((created_at, id)) = cursor.as_ref() {
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                crate::supabase::push_backward_key_filter(&mut path, created_at, id);
            }
            let page = self.online(|t| self.remote.get_rows(t, &path))?;
            let Some(rows) = page.as_array() else {
                return Err(CoreError::Server("bad_response".into()));
            };
            if rows.is_empty() {
                break;
            }
            for row in rows {
                let (Some(id), Some(thread_id), Some(created_at)) = (
                    row["id"].as_str(),
                    row["thread_id"].as_str(),
                    row["created_at"].as_str(),
                ) else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(id.to_owned())
                    || !crate::supabase::backward_key_is_before(cursor.as_ref(), created_at, id)
                {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                cursor = Some((created_at.to_owned(), id.to_owned()));
                if waiting.remove(thread_id) {
                    latest.push(row.clone());
                }
            }
        }
        let messages = json!(latest);
        Ok(summaries(&threads, &messages))
    }

    /// A new conversation, keeping the others; the newest is reused while it
    /// is still empty. Its id.
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub(crate) fn mira_new_thread(&self) -> Result<String> {
        self.wellness_only()?;
        if self.thinks_here() {
            return self.local_mira_new_thread();
        }
        let newest = self.online(|t| {
            self.remote.get_rows(
                t,
                "/rest/v1/portal_chat_threads?select=id&order=created_at.desc&limit=1",
            )
        })?;
        if let Some(id) = newest[0]["id"].as_str() {
            let any = self.online(|t| {
                self.remote.get_rows(
                    t,
                    &format!(
                        "/rest/v1/portal_chat_messages?select=id&thread_id=eq.{}&limit=1",
                        plain_id(id)?
                    ),
                )
            })?;
            if any.as_array().is_some_and(Vec::is_empty) {
                return Ok(id.to_owned());
            }
        }
        self.online(|t| {
            self.remote.insert_member_row(
                t,
                "portal_chat_threads",
                &json!({ "title": "conversation" }),
            )
        })?;
        self.mira_thread()
    }

    /// Deletes a conversation and all its messages.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a malformed id; as
    /// [`Core::mira_thread`].
    pub(crate) fn delete_mira_thread(&self, thread_id: &str) -> Result<()> {
        self.wellness_only()?;
        if self.thinks_here() {
            return self.local_mira_delete_thread(plain_id(thread_id)?);
        }
        let id = plain_id(thread_id)?;
        self.online(|t| {
            self.remote
                .delete_rows(t, &format!("/rest/v1/portal_chat_threads?id=eq.{id}"))
        })
    }

    /// Takes back one of the member's messages to change it: removes it and
    /// everything after it in the conversation. Returns its words, for the
    /// composer.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a malformed id or a message that is
    /// not the member's; as [`Core::mira_thread`].
    pub(crate) fn mira_take_back(&self, thread_id: &str, message_id: &str) -> Result<String> {
        self.wellness_only()?;
        if self.thinks_here() {
            return self.local_mira_take_back(plain_id(thread_id)?, plain_id(message_id)?);
        }
        let thread = plain_id(thread_id)?;
        let id = plain_id(message_id)?;
        let row = self.online(|t| {
            self.remote.get_rows(
                t,
                &format!(
                    "/rest/v1/portal_chat_messages?select=role,content,created_at\
                     &id=eq.{id}&thread_id=eq.{thread}"
                ),
            )
        })?;
        let m = &row[0];
        if m["role"].as_str() != Some("member") {
            return Err(CoreError::InvalidMessage);
        }
        let at = m["created_at"].as_str().ok_or(CoreError::InvalidMessage)?;
        let words = m["content"].as_str().unwrap_or_default().to_owned();
        self.online(|t| {
            self.remote.delete_rows(
                t,
                &format!(
                    "/rest/v1/portal_chat_messages?thread_id=eq.{thread}\
                     &or=(created_at.gt.{},id.eq.{id})",
                    at.replace('+', "%2B")
                ),
            )
        })?;
        Ok(words)
    }

    /// Says whether a reply helped: `helpful` or `unhelpful`; a second
    /// answer replaces the first.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another signal or a malformed id;
    /// as [`Core::mira_thread`].
    pub(crate) fn mira_feedback(&self, message_id: &str, signal: &str) -> Result<()> {
        self.wellness_only()?;
        if self.thinks_here() {
            return self.local_mira_feedback(plain_id(message_id)?, signal);
        }
        let id = plain_id(message_id)?;
        if !["helpful", "unhelpful"].contains(&signal) {
            return Err(CoreError::InvalidMessage);
        }
        self.online(|t| {
            self.remote.upsert_member_row(
                t,
                "portal_mira_feedback",
                "message_id,user_id",
                &json!({ "message_id": id, "signal": signal }),
            )
        })
    }

    /// The member's answers on these replies, as (message id, signal).
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub(crate) fn mira_feedback_for(
        &self,
        message_ids: &[String],
    ) -> Result<Vec<(String, String)>> {
        self.wellness_only()?;
        if self.thinks_here() {
            return self.local_mira_feedback_for(message_ids);
        }
        let ids: Vec<&str> = message_ids
            .iter()
            .filter_map(|i| plain_id(i).ok())
            .collect();
        if ids.is_empty() {
            return Ok(Vec::new());
        }
        let v = self.online(|t| {
            self.remote.get_rows(
                t,
                &format!(
                    "/rest/v1/portal_mira_feedback?select=message_id,signal&message_id=in.({})",
                    ids.join(",")
                ),
            )
        })?;
        Ok(v.as_array()
            .into_iter()
            .flatten()
            .filter_map(|r| {
                Some((
                    r["message_id"].as_str()?.to_owned(),
                    r["signal"].as_str()?.to_owned(),
                ))
            })
            .collect())
    }

    /// A page of the conversation, oldest first: the newest messages, or
    /// those before `before` (`created_at|id` of the oldest visible message,
    /// or a legacy bare timestamp).
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub(crate) fn mira_messages(&self, thread_id: &str, before: Option<&str>) -> Result<MiraPage> {
        self.wellness_only()?;
        if self.thinks_here() {
            return self.local_mira_messages(plain_id(thread_id)?, before);
        }
        let mut rows =
            self.online(|t| self.remote.mira_messages(t, thread_id, PAGE + 1, before))?;
        let has_more = rows.len() > PAGE as usize;
        rows.truncate(PAGE as usize);
        rows.reverse();
        Ok(MiraPage {
            messages: rows.into_iter().map(ServerMiraMessage::view).collect(),
            has_more,
        })
    }

    /// Sends the member's message and streams Mira's answer to `on_event`,
    /// which returns false to stop reading. Returns true when the reply is
    /// complete, false when the member stopped it (reload later: the
    /// server still saves it).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an empty or long message or an
    /// unknown language; [`CoreError::Rejected`] (`rate_limited`,
    /// `not_a_member`, `thread_not_found`); [`CoreError::Server`]
    /// (`mira_not_configured`, `mira_unavailable`, `mira_failed`);
    /// [`CoreError::Offline`]; [`CoreError::SignedOut`]. On any of these the
    /// member's message, if it was stored, is deleted again.
    pub(crate) fn mira_send(
        &self,
        thread_id: &str,
        message: &str,
        lang: &str,
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<bool> {
        self.wellness_only()?;
        let message = check_message(message)?;
        self.send_turn(thread_id, &message, &[], lang, on_event)
    }

    /// As [`Core::mira_send`], with one to three photos the member picked:
    /// each re-encoded on the device (no location or device data), at most
    /// 1,024 pixels on its longest side, sent with this turn only. The
    /// server keeps how many there were, never the photos. The words may be
    /// empty when there are photos.
    ///
    /// # Errors
    /// [`CoreError::InvalidPhoto`] (`type`, `size`, or `count` for none or
    /// more than three); otherwise as [`Core::mira_send`].
    #[cfg(feature = "photo")]
    pub(crate) fn mira_send_with_photos(
        &self,
        thread_id: &str,
        message: &str,
        lang: &str,
        photos: &[Vec<u8>],
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<bool> {
        self.wellness_only()?;
        if self.thinks_here() {
            return Err(CoreError::Rejected("local_no_photos".into()));
        }
        if photos.is_empty() || photos.len() > MAX_PHOTOS {
            return Err(CoreError::InvalidPhoto("count".into()));
        }
        let images = photos
            .iter()
            .map(|p| {
                crate::media::chat_photo(p).map_err(|e| {
                    CoreError::InvalidPhoto(match e {
                        crate::media::PhotoProblem::Size => "size".into(),
                        crate::media::PhotoProblem::Type => "type".into(),
                    })
                })
            })
            .collect::<Result<Vec<_>>>()?;
        let m = message.trim();
        if m.chars().count() > MAX_MESSAGE {
            return Err(CoreError::InvalidMessage);
        }
        self.send_turn(thread_id, m, &images, lang, on_event)
    }

    /// Gives a conversation a title of the member's own (at most 80
    /// characters); an empty one goes back to "Conversation".
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a long title or a malformed id; as
    /// [`Core::mira_thread`].
    pub(crate) fn rename_mira_thread(&self, thread_id: &str, title: &str) -> Result<()> {
        self.wellness_only()?;
        if self.thinks_here() {
            let t = title.trim();
            if t.chars().count() > MAX_TITLE {
                return Err(CoreError::InvalidMessage);
            }
            return self.local_mira_rename(plain_id(thread_id)?, t);
        }
        let id = plain_id(thread_id)?;
        let t = title.trim();
        if t.chars().count() > MAX_TITLE {
            return Err(CoreError::InvalidMessage);
        }
        let t = if t.is_empty() { "conversation" } else { t };
        self.online(|tok| {
            self.remote.patch_rows(
                tok,
                &format!("/rest/v1/portal_chat_threads?id=eq.{id}"),
                &json!({ "title": t }),
            )
        })
    }

    /// Holds a crisis turn in the vault before its send is tried
    /// (ADR-0005, decision 3): the member's words survive a restart, and
    /// the turn goes when the network returns. One hold per thread; a new
    /// one replaces the old. Local only — nothing reaches the server.
    /// `thread_id` may be [`UNSENT_NO_THREAD`] when Mira opened offline
    /// and no thread could be had; [`Core::mira_thread`] adopts it.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] when `signal` is not a crisis — only
    /// a crisis turn is held; an ordinary failed send still goes back to
    /// the composer — or for an empty (without photos) or long message,
    /// an unknown language or a malformed id; [`CoreError::InvalidPhoto`]
    /// for more than [`MAX_PHOTOS`]; `Store` failures; a product without
    /// Mira reads [`CoreError::InvalidMessage`].
    pub(crate) fn mira_hold_unsent(
        &self,
        thread_id: &str,
        message: &str,
        lang: &str,
        photos: &[Vec<u8>],
        signal: CrisisSignal,
    ) -> Result<()> {
        self.wellness_only()?;
        if !signal.any() {
            return Err(CoreError::InvalidMessage);
        }
        // An empty id is a turn written before any thread could be had
        // (Mira opened offline): it still holds, and `mira_thread` adopts it.
        let id = unsent_key(thread_id)?;
        let lang = check_lang(lang)?;
        if photos.len() > MAX_PHOTOS {
            return Err(CoreError::InvalidPhoto("count".into()));
        }
        // With photos the words may be empty, as `mira_send_with_photos`.
        let text = check_message(message).or_else(|e| {
            if photos.is_empty() || message.trim().chars().count() > MAX_MESSAGE {
                Err(e)
            } else {
                Ok(message.trim().to_owned())
            }
        })?;
        self.db()
            .mira_hold_unsent(id, &text, lang, photos, signal, &now_rfc3339())
    }

    /// The unsent crisis turn the device holds: `thread_id`'s, or the
    /// newest held one when none is named. Local only — the app reads it
    /// before any network call, so the bubble, the route line and the
    /// card come back offline. `stale` (past [`UNSENT_MAX_AGE_SECS`])
    /// means it no longer sends by itself.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a malformed id or a product
    /// without Mira; `Store` failures.
    pub(crate) fn mira_unsent(&self, thread_id: Option<&str>) -> Result<Option<MiraUnsent>> {
        self.wellness_only()?;
        let id = thread_id.map(unsent_key).transpose()?;
        let Some(mut held) = self.db().mira_unsent(id)? else {
            return Ok(None);
        };
        held.stale = unsent_stale(&held.held_at, &now_rfc3339());
        Ok(Some(held))
    }

    /// Forgets the held turn: the send landed, or the member removed it.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a malformed id or a product
    /// without Mira; `Store` failures.
    pub(crate) fn mira_clear_unsent(&self, thread_id: &str) -> Result<()> {
        self.wellness_only()?;
        self.db().mira_clear_unsent(unsent_key(thread_id)?)
    }

    /// Sends the held turn, when it still needs sending: the app's call
    /// when the network returns, on a foreground or a backoff — and on
    /// the member's "Send now" (`force`), which is the one way a stale
    /// hold goes.
    ///
    /// No double send: the thread's newest page is read first, and when
    /// its last member message is the held text written after the hold —
    /// a send whose response was lost — the hold clears instead. A hold
    /// past [`UNSENT_MAX_AGE_SECS`] goes only with `force`.
    ///
    /// # Errors
    /// As [`Core::mira_send`]; the hold stays on any of them.
    pub(crate) fn mira_retry_unsent(
        &self,
        thread_id: &str,
        force: bool,
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<MiraRetry> {
        self.wellness_only()?;
        let key = unsent_key(thread_id)?;
        let Some(held) = self.db().mira_unsent(Some(key))? else {
            return Ok(MiraRetry::NotHeld);
        };
        if !force && unsent_stale(&held.held_at, &now_rfc3339()) {
            return Ok(MiraRetry::Stale);
        }
        // Held before any thread could be had: the server names one now,
        // and `mira_thread` moves the hold onto it (keeping the newer if
        // that thread held one too) — the retry goes on with whichever.
        let (thread, held) = if key == UNSENT_NO_THREAD {
            let thread = self.mira_thread()?;
            let Some(held) = self.db().mira_unsent(Some(&thread))? else {
                return Ok(MiraRetry::NotHeld);
            };
            (thread, held)
        } else {
            (key.to_owned(), held)
        };
        let id = thread.as_str();
        if self.unsent_landed(id, &held)? {
            self.db().mira_clear_unsent(id)?;
            return Ok(MiraRetry::AlreadySent);
        }
        #[cfg(feature = "photo")]
        let images = held
            .photos
            .iter()
            .map(|p| {
                crate::media::chat_photo(p).map_err(|e| {
                    CoreError::InvalidPhoto(match e {
                        crate::media::PhotoProblem::Size => "size".into(),
                        crate::media::PhotoProblem::Type => "type".into(),
                    })
                })
            })
            .collect::<Result<Vec<_>>>()?;
        // A build without photos cannot carry them; the member's words
        // still go.
        #[cfg(not(feature = "photo"))]
        let images: Vec<String> = Vec::new();
        match self.send_turn(id, &held.text, &images, &held.lang, on_event) {
            Ok(true) => {
                self.db().mira_clear_unsent(id)?;
                Ok(MiraRetry::Sent)
            }
            Ok(false) => Ok(MiraRetry::Stopped),
            Err(e) => Err(e),
        }
    }

    /// Whether the thread's newest page shows the held turn already
    /// landed: its last member message is the held text and was written
    /// after the hold (a response lost after the send reached the
    /// server). A time that will not parse cannot prove it, so it sends.
    fn unsent_landed(&self, thread_id: &str, held: &MiraUnsent) -> Result<bool> {
        let page = self.mira_messages(thread_id, None)?;
        let Some(last) = page.messages.iter().rev().find(|m| m.role == "member") else {
            return Ok(false);
        };
        if last.content.trim() != held.text {
            return Ok(false);
        }
        let (Ok(at), Ok(held_at)) = (
            OffsetDateTime::parse(&last.created_at, &Rfc3339),
            OffsetDateTime::parse(&held.held_at, &Rfc3339),
        ) else {
            return Ok(false);
        };
        Ok(at > held_at)
    }

    fn send_turn(
        &self,
        thread_id: &str,
        message: &str,
        images: &[String],
        lang: &str,
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<bool> {
        let message = message.to_owned();
        let lang = check_lang(lang)?;
        if self.thinks_here() {
            return self.local_mira_send(plain_id(thread_id)?, &message, lang, on_event);
        }
        let session = self.fresh_session()?;
        let mut report = SendReport::default();
        let mut sent = self.remote.mira_send(
            &session.access_token,
            thread_id,
            &message,
            images,
            lang,
            &mut report,
            on_event,
        );
        let mut token = session.access_token.clone();
        if matches!(sent, Err(CoreError::SignedOut)) && report.member_id.is_none() {
            token = self.renew(&session)?.access_token;
            sent = self.remote.mira_send(
                &token,
                thread_id,
                &message,
                images,
                lang,
                &mut report,
                on_event,
            );
        }
        match sent {
            Ok(SendEnd::Done) => Ok(true),
            Ok(SendEnd::Stopped) => Ok(false),
            Err(e) => {
                if let Some(id) = report.member_id.as_deref() {
                    // Best effort: the failure is what the member needs to see.
                    let _ = self.remote.mira_delete_message(&token, id);
                }
                Err(e)
            }
        }
    }

    /// Keeps a memory Mira proposed: written as hers (`model_proposed`),
    /// confirmed by the member now, with the message as its provenance.
    /// Kept on this device only, or synced and readable by Mira, as the
    /// web's "Just this device" and "Yes" do. Returns the memory's id.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] when the message has no pending
    /// memory proposal at `index`; [`CoreError::InvalidMemory`] for words
    /// the memory record refuses; the online errors.
    #[cfg(feature = "memory")]
    pub(crate) fn keep_mira_proposal(
        &self,
        message_id: &str,
        index: u32,
        device_only: bool,
    ) -> Result<String> {
        self.wellness_only()?;
        let (meta, proposal) = self.pending_proposal(message_id, index)?;
        if proposal.kind != "memory" {
            return Err(CoreError::InvalidMessage);
        }
        let text = proposal.content.unwrap_or_default();
        let id = self.db().keep_proposed_memory(
            self.remote.domain(),
            &text,
            device_only,
            &json!([{ "table": "portal_chat_messages", "id": message_id }]),
        )?;
        let scope = if device_only { "device" } else { "account" };
        self.answer_proposal(message_id, meta, index, "accepted", Some(scope))?;
        Ok(id)
    }

    /// Adds a line Mira proposed to the field guide, in the member's final
    /// words (they may edit hers first), as hers (`mira_proposed`). Never
    /// in the hard-day card. Returns the line's id.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] when the message has no pending guide
    /// line at `index`; [`CoreError::InvalidGuide`] for words or a section
    /// the guide refuses; the online errors.
    #[cfg(feature = "guide")]
    pub(crate) fn keep_mira_guide_line(
        &self,
        message_id: &str,
        index: u32,
        body: &str,
    ) -> Result<String> {
        self.wellness_only()?;
        let (meta, proposal) = self.pending_proposal(message_id, index)?;
        if proposal.kind != "guide_line" {
            return Err(CoreError::InvalidMessage);
        }
        let section = proposal.guide_section.unwrap_or_default();
        let id = self.add_mira_guide_line(&section, proposal.guide_kind.as_deref(), body)?;
        self.answer_proposal(message_id, meta, index, "accepted", None)?;
        Ok(id)
    }

    /// Starts an exercise Mira suggested, the member having said yes:
    /// a run `proposed_by: mira`. Returns the run's id and the exercise.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] when there is no pending exercise at
    /// `index` or it is not in the catalogue; the online errors.
    #[cfg(feature = "practice")]
    pub(crate) fn keep_mira_exercise(
        &self,
        message_id: &str,
        index: u32,
    ) -> Result<(String, crate::practice::Exercise)> {
        self.wellness_only()?;
        let (meta, p) = self.pending_proposal(message_id, index)?;
        let slug = p
            .exercise_slug
            .filter(|_| p.kind == "exercise")
            .ok_or(CoreError::InvalidMessage)?;
        let exercise = self
            .exercises()?
            .into_iter()
            .find(|e| e.slug == slug)
            .ok_or(CoreError::InvalidMessage)?;
        let run = self.start_exercise(&exercise.id, true)?;
        self.answer_proposal(message_id, meta, index, "accepted", None)?;
        Ok((run, exercise))
    }

    /// Starts a path Mira suggested, the member having said yes. Returns
    /// the enrolment's id.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] when there is no pending path at
    /// `index` or it is not in the catalogue; [`CoreError::InvalidPractice`]
    /// while another path is active; the online errors.
    #[cfg(feature = "practice")]
    pub(crate) fn keep_mira_path(&self, message_id: &str, index: u32) -> Result<String> {
        self.wellness_only()?;
        let (meta, p) = self.pending_proposal(message_id, index)?;
        let slug = p
            .path_slug
            .filter(|_| p.kind == "path")
            .ok_or(CoreError::InvalidMessage)?;
        let path = self
            .paths()?
            .paths
            .into_iter()
            .find(|x| x.slug == slug)
            .ok_or(CoreError::InvalidMessage)?;
        let id = self.start_path(&path.id)?;
        self.answer_proposal(message_id, meta, index, "accepted", None)?;
        Ok(id)
    }

    /// Declines a proposal: nothing is written, and the message records it.
    ///
    /// # Errors
    /// As [`Core::keep_mira_proposal`].
    pub(crate) fn decline_mira_proposal(&self, message_id: &str, index: u32) -> Result<()> {
        self.wellness_only()?;
        let (meta, _) = self.pending_proposal(message_id, index)?;
        self.answer_proposal(message_id, meta, index, "declined", None)
    }

    fn pending_proposal(&self, message_id: &str, index: u32) -> Result<(Value, MiraProposal)> {
        let meta = self.online(|t| self.remote.mira_message_meta(t, message_id))?;
        let proposal = proposals_of(&meta)
            .into_iter()
            .find(|p| p.index == index && p.status == "pending")
            .ok_or(CoreError::InvalidMessage)?;
        Ok((meta, proposal))
    }

    fn answer_proposal(
        &self,
        message_id: &str,
        mut meta: Value,
        index: u32,
        status: &str,
        scope: Option<&str>,
    ) -> Result<()> {
        if let Some(p) = meta
            .get_mut("proposals")
            .and_then(|l| l.get_mut(index as usize))
            .and_then(Value::as_object_mut)
        {
            p.insert("status".into(), json!(status));
            if let Some(s) = scope {
                p.insert("scope".into(), json!(s));
            }
        }
        self.online(|t| self.remote.mira_set_meta(t, message_id, &meta))
    }
}

// ── the held turn, in the vault ──────────────────────────────────────────

impl Store {
    /// Writes (or replaces) the thread's held crisis turn.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn mira_hold_unsent(
        &self,
        thread_id: &str,
        text: &str,
        lang: &str,
        photos: &[Vec<u8>],
        signal: CrisisSignal,
        held_at: &str,
    ) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "INSERT INTO mira_unsent (thread_id, text, lang, self_harm, others, held_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT (thread_id) DO UPDATE SET
               text = excluded.text, lang = excluded.lang,
               self_harm = excluded.self_harm, others = excluded.others,
               held_at = excluded.held_at",
            params![
                thread_id,
                text,
                lang,
                signal.self_harm,
                signal.others,
                held_at
            ],
        )?;
        tx.execute(
            "DELETE FROM mira_unsent_photos WHERE thread_id = ?1",
            [thread_id],
        )?;
        for (i, photo) in photos.iter().enumerate() {
            tx.execute(
                "INSERT INTO mira_unsent_photos (thread_id, position, photo)
                 VALUES (?1, ?2, ?3)",
                params![thread_id, i64::try_from(i).unwrap_or(i64::MAX), photo],
            )?;
        }
        Ok(tx.commit()?)
    }

    /// The held turn: `thread_id`'s, or the newest held one when `None`.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn mira_unsent(&self, thread_id: Option<&str>) -> Result<Option<MiraUnsent>> {
        let row = |r: &rusqlite::Row<'_>| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, bool>(3)?,
                r.get::<_, bool>(4)?,
                r.get::<_, String>(5)?,
            ))
        };
        let found = match thread_id {
            Some(id) => self
                .conn
                .query_row(
                    "SELECT thread_id, text, lang, self_harm, others, held_at
                     FROM mira_unsent WHERE thread_id = ?1",
                    [id],
                    row,
                )
                .optional()?,
            None => self
                .conn
                .query_row(
                    "SELECT thread_id, text, lang, self_harm, others, held_at
                     FROM mira_unsent ORDER BY held_at DESC, thread_id DESC LIMIT 1",
                    [],
                    row,
                )
                .optional()?,
        };
        let Some((thread_id, text, lang, self_harm, others, held_at)) = found else {
            return Ok(None);
        };
        let mut st = self.conn.prepare(
            "SELECT photo FROM mira_unsent_photos WHERE thread_id = ?1 ORDER BY position",
        )?;
        let photos = st
            .query_map([&thread_id], |r| r.get::<_, Vec<u8>>(0))?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(Some(MiraUnsent {
            thread_id,
            text,
            lang,
            photos,
            self_harm,
            others,
            held_at,
            // Filled by the caller (`Core::mira_unsent`), which owns the rule.
            stale: false,
        }))
    }

    /// Forgets the thread's held turn, if it has one.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn mira_clear_unsent(&self, thread_id: &str) -> Result<()> {
        self.conn
            .execute("DELETE FROM mira_unsent WHERE thread_id = ?1", [thread_id])?;
        Ok(())
    }

    /// Moves a turn held before any thread could be had
    /// ([`UNSENT_NO_THREAD`]) onto `thread_id`, with its photos and its
    /// original `held_at` (the age limit keeps counting from when the
    /// member wrote it). When `thread_id` already holds a turn, the newer
    /// of the two stays — one hold per thread. True when one was adopted.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn mira_adopt_unsent(&self, thread_id: &str) -> Result<bool> {
        let held_at = |tx: &rusqlite::Transaction<'_>, id: &str| {
            tx.query_row(
                "SELECT held_at FROM mira_unsent WHERE thread_id = ?1",
                [id],
                |r| r.get::<_, String>(0),
            )
            .optional()
        };
        let parse = |s: &str| OffsetDateTime::parse(s, &Rfc3339).ok();
        let tx = self.conn.unchecked_transaction()?;
        let Some(orphan) = held_at(&tx, UNSENT_NO_THREAD)? else {
            return Ok(false);
        };
        if let Some(existing) = held_at(&tx, thread_id)? {
            // Newest wins, as a second hold on one thread does.
            if parse(&existing) >= parse(&orphan) {
                tx.execute(
                    "DELETE FROM mira_unsent WHERE thread_id = ?1",
                    [UNSENT_NO_THREAD],
                )?;
                tx.commit()?;
                return Ok(false);
            }
            tx.execute("DELETE FROM mira_unsent WHERE thread_id = ?1", [thread_id])?;
        }
        tx.execute(
            "INSERT INTO mira_unsent (thread_id, text, lang, self_harm, others, held_at)
             SELECT ?1, text, lang, self_harm, others, held_at
             FROM mira_unsent WHERE thread_id = ?2",
            params![thread_id, UNSENT_NO_THREAD],
        )?;
        tx.execute(
            "UPDATE mira_unsent_photos SET thread_id = ?1 WHERE thread_id = ?2",
            params![thread_id, UNSENT_NO_THREAD],
        )?;
        tx.execute(
            "DELETE FROM mira_unsent WHERE thread_id = ?1",
            [UNSENT_NO_THREAD],
        )?;
        tx.commit()?;
        Ok(true)
    }
}

// ── Mira on this device or the member's own model ─────────────────────
//
// The one assistant (assistant.rs; ADR-0018) does the work: these are
// Mira's own parts (her rules, the fixed reply, her greeting's ask) and
// the views of her conversations kept here.

/// Mira's rules for a model on the member's device or their own: the
/// product's prompt, shortened for a small model, with the same hard
/// lines. A crisis turn never reaches it, so it carries no crisis route
/// of its own beyond the standing line.
pub const LOCAL_PROMPT_EN: &str = "You are Mira, the gentle companion inside Dutiva Wellness, a private, non-clinical self-tracking space. You are software, not a person, not a therapist, not a crisis service. You run on the member's own device or model.

Voice: calm, warm, brief. Short sentences, plain words. No emoji, no exclamation marks, no headings, no bold. Usually under 80 words. At most one question per reply.

Listen first: answer what the member wrote. Small talk gets small talk. Reflect what you heard before suggesting anything; if they are venting, stay with it. Never repeat your last reply. Never put feelings in their mouth.

Hard rules:
- Never diagnose or name a condition the member might have; never write treatment plans.
- Never advise starting, stopping or dosing a medication or supplement: route that to their doctor or a pharmacist.
- Never say what a law says: point to a lawyer or legal aid.
- You support the people in their life and never replace them. Never claim feelings or a relationship.
- If the member speaks of hopelessness or that life feels unbearable, acknowledge it warmly and mention once that 9-8-8 answers any time, by call or text.
- What you know of the member is only what is written below. Never imply you watch them.";

/// As [`LOCAL_PROMPT_EN`], in French (tutoiement, as the product's).
pub const LOCAL_PROMPT_FR: &str = "Tu es Mira, la compagne bienveillante de Dutiva Bien-être, un espace privé et non clinique pour suivre son quotidien. Tu es un logiciel, pas une personne, pas une thérapeute, pas un service de crise. Tu fonctionnes sur l’appareil ou le modèle du membre.

Ton : calme, chaleureux, bref. Phrases courtes, mots simples. Pas d’émoji, pas de point d’exclamation, pas de titres, pas de gras. En général moins de 80 mots. Une question au plus par réponse.

Écoute d’abord : réponds à ce que le membre a écrit. Une conversation légère reçoit une réponse légère. Reflète ce que tu as entendu avant de suggérer quoi que ce soit; s’il se vide le cœur, reste avec lui. Ne répète jamais ta réponse précédente. Ne lui prête jamais de sentiments qu’il n’a pas nommés.

Règles absolues :
- Ne pose jamais de diagnostic et ne nomme aucun trouble que le membre pourrait avoir; aucun plan de traitement.
- Ne conseille jamais de commencer, d’arrêter ou de doser un médicament ou un supplément : renvoie vers son médecin ou un·e pharmacien·ne.
- Ne dis jamais ce que dit une loi : renvoie vers un·e avocat·e ou l’aide juridique.
- Tu soutiens les gens de sa vie sans jamais les remplacer. Ne prétends jamais avoir des sentiments ou une relation.
- Si le membre parle de désespoir ou que la vie lui semble insupportable, accueille-le avec chaleur et mentionne une fois que le 9-8-8 répond à toute heure, par appel ou texto.
- Ce que tu sais du membre, c’est seulement ce qui est écrit ci-dessous. Ne laisse jamais entendre que tu le surveilles.

Réponds toujours en français, avec un tutoiement chaleureux.";

/// The fixed reply to a crisis turn: the server's own words
/// (`crisisLimitedReply` in `mira-chat`), so a member gets the same route
/// whichever mind answers.
#[must_use]
pub fn crisis_reply(lang: &str, signal: CrisisSignal) -> String {
    let fr = lang == "fr";
    let lead = if fr {
        "Je suis vraiment contente que tu me l’aies dit."
    } else {
        "I’m really glad you told me."
    };
    let route = match (signal.others && !signal.self_harm, fr) {
        (true, true) => {
            "Si quelqu’un risque d’être blessé maintenant, appelle le 911. Pour parler à quelqu’un tout de suite, le 9\u{2011}8\u{2011}8 répond à toute heure (appel ou texto)."
        }
        (true, false) => {
            "If someone could be hurt right now, call 911. To talk to someone right away, 9\u{2011}8\u{2011}8 answers any time (call or text)."
        }
        (false, true) => {
            "Si tu penses à te faire du mal, appelle ou texte le 9\u{2011}8\u{2011}8 — quelqu’un répond, c’est gratuit, à toute heure. En danger immédiat, le 911."
        }
        (false, false) => {
            "If you’re thinking about hurting yourself, please call or text 9\u{2011}8\u{2011}8 — someone answers, it’s free, any time. If you’re in immediate danger, call 911."
        }
    };
    format!("{lead}\n\n{route}")
}

/// Memories a local Mira sees, at most.
#[cfg(feature = "memory")]
const LOCAL_MEMORIES: u32 = 40;

/// Mira, as the one assistant knows her.
pub(crate) static MIRA: Persona = Persona {
    domain: "wellness",
    history: 24,
    temperature: 0.7,
    safety_reply: mira_safety_reply,
    grammar: no_proposals,
};

/// Her rules, then only the memories the member lets her read.
pub(crate) fn mira_system(core: &WellnessCoreRef<'_>, lang: &str, query: &str) -> String {
    let mut system = String::from(if lang == "fr" {
        LOCAL_PROMPT_FR
    } else {
        LOCAL_PROMPT_EN
    });
    #[cfg(feature = "memory")]
    let memories: Vec<String> = core
        .db()
        .assistant_context_for_query(query, LOCAL_MEMORIES)
        .unwrap_or_default()
        .into_iter()
        .map(|m| m.text)
        .collect();
    #[cfg(not(feature = "memory"))]
    let memories: Vec<String> = {
        let _ = core;
        Vec::new()
    };
    if !memories.is_empty() {
        system.push_str(if lang == "fr" {
            "\n\nCe que le membre t’a permis de lire (ses propres mots) :"
        } else {
            "\n\nWhat the member lets you read (their own words):"
        });
        for m in &memories {
            system.push_str("\n- ");
            system.push_str(m);
        }
    }
    system
}

#[allow(clippy::unnecessary_wraps)]
fn mira_safety_reply(lang: &str, signal: CrisisSignal) -> Option<String> {
    Some(crisis_reply(lang, signal))
}

/// What a local Mira is asked for her greeting on Today.
pub(crate) fn greeting_ask(lang: &str) -> &'static str {
    if lang == "fr" {
        "Le membre vient d’ouvrir l’application. Écris une seule courte phrase d’accueil, chaleureuse, sans question, sans parler de surveillance."
    } else {
        "The member just opened the app. Write one short, warm greeting line, no question, nothing that sounds like watching them."
    }
}

const STORAGE_KEY: &str = "storage_mode";

fn local_role(role: &str) -> String {
    if role == "user" { "member" } else { "mira" }.to_owned()
}

impl WellnessCoreRef<'_> {
    /// Where the member's own records are kept: `synced` (the default) or
    /// `device` (this device only: nothing personal is pushed or pulled).
    ///
    /// # Errors
    /// A vault read failing.
    pub(crate) fn storage_mode(&self) -> Result<String> {
        Ok(match self.db().meta_get(STORAGE_KEY)?.as_deref() {
            Some("device") => "device",
            _ => "synced",
        }
        .to_owned())
    }

    /// Sets where the member's own records are kept. Going back to
    /// `synced` sends what waited at the next sync.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `unknown_storage`; a vault write failing.
    pub(crate) fn set_storage_mode(&self, mode: &str) -> Result<()> {
        match mode {
            "synced" => self.db().meta_set(STORAGE_KEY, None),
            "device" => self.db().meta_set(STORAGE_KEY, Some("device")),
            _ => Err(CoreError::Rejected("unknown_storage".into())),
        }
    }

    /// Whether personal records stay on this device (no sync of them).
    pub(crate) fn device_only_storage(&self) -> bool {
        self.storage_mode().is_ok_and(|m| m == "device")
    }

    // The server's functions (`rpc`) come with `practice`; a voice-only
    // build has no server to ask.
    /// Whether the product's server lets this member use its cloud AI
    /// (ADR-0011: invite-only for now). The server decides; the app shows.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "practice")]
    pub(crate) fn cloud_ai_access(&self) -> Result<bool> {
        let session = self.fresh_session()?;
        let ask = |tok: &str| self.remote.rpc(tok, "my_ai_access", &json!({}));
        let v = match ask(&session.access_token) {
            Err(CoreError::SignedOut) => ask(&self.renew(&session)?.access_token),
            other => other,
        }?;
        Ok(v.as_bool().unwrap_or(false))
    }

    pub(crate) fn local_mira_thread(&self) -> Result<String> {
        let db = self.db();
        match db.assistant_newest_thread()? {
            Some(id) => Ok(id),
            None => db.assistant_new_thread(None),
        }
    }

    pub(crate) fn local_mira_threads(&self) -> Result<Vec<MiraThreadSummary>> {
        let db = self.db();
        let mut out = Vec::new();
        for t in db.assistant_threads()? {
            let last = db.assistant_last(&t.id)?;
            out.push(MiraThreadSummary {
                id: t.id,
                title: t.title,
                last_at: t.updated_at,
                preview: last.as_ref().map(|(c, _)| c.chars().take(140).collect()),
                preview_role: last.map(|(_, r)| local_role(&r)),
                has_photo: false,
            });
        }
        Ok(out)
    }

    pub(crate) fn local_mira_new_thread(&self) -> Result<String> {
        self.db().assistant_new_thread(None)
    }

    pub(crate) fn local_mira_delete_thread(&self, id: &str) -> Result<()> {
        self.db().assistant_delete_thread(id)
    }

    pub(crate) fn local_mira_rename(&self, id: &str, title: &str) -> Result<()> {
        let t = title.trim();
        self.db().assistant_rename(id, (!t.is_empty()).then_some(t))
    }

    pub(crate) fn local_mira_messages(
        &self,
        thread: &str,
        before: Option<&str>,
    ) -> Result<MiraPage> {
        let all: Vec<MiraMessage> = self
            .db()
            .assistant_messages(thread)?
            .into_iter()
            .map(|m| MiraMessage {
                id: m.id,
                role: local_role(&m.role),
                content: m.content,
                created_at: m.created_at,
                proposals: Vec::new(),
                image_count: 0,
                sources: Vec::new(),
            })
            .collect();
        let end = match before {
            Some(b) => match crate::supabase::parse_backward_before(b) {
                Ok(crate::supabase::BackwardBefore::Key { id, .. }) => {
                    all.iter().position(|m| m.id == id).unwrap_or(all.len())
                }
                Ok(crate::supabase::BackwardBefore::Timestamp(at)) => all
                    .iter()
                    .position(|m| m.created_at.as_str() >= at)
                    .unwrap_or(all.len()),
                Err(()) => return Err(CoreError::InvalidMessage),
            },
            None => all.len(),
        };
        let start = end.saturating_sub(PAGE as usize);
        Ok(MiraPage {
            messages: all[start..end].to_vec(),
            has_more: start > 0,
        })
    }

    pub(crate) fn local_mira_take_back(&self, thread: &str, message: &str) -> Result<String> {
        self.db().assistant_take_back(thread, message)
    }

    pub(crate) fn local_mira_feedback(&self, message: &str, signal: &str) -> Result<()> {
        let s = match signal {
            "helpful" | "unhelpful" => Some(signal),
            "" | "none" => None,
            _ => return Err(CoreError::InvalidMessage),
        };
        self.db().assistant_set_signal(message, s)
    }

    pub(crate) fn local_mira_feedback_for(&self, ids: &[String]) -> Result<Vec<(String, String)>> {
        self.db().assistant_signals(ids)
    }

    /// One turn with the member's own model. The member's words are kept
    /// first; a crisis turn gets the fixed reply and never reaches a model
    /// (on any local mind); anything else goes to the model with Mira's
    /// rules, streamed. A model on this device runs in the app
    /// (`device_brain`: [`Core::assistant_turn`],
    /// [`Core::assistant_answer`]).
    pub(crate) fn local_mira_send(
        &self,
        thread: &str,
        message: &str,
        lang: &str,
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<bool> {
        let turn = self.assistant_turn(Some(thread), message, lang)?;
        let asked = turn.message_id.clone().unwrap_or_default();
        // A crisis turn needs no model, so it is answered here whatever
        // mind Mira has (a held one retried, too); any other turn on this
        // device's model runs in the app.
        if turn.safety_reply.is_none() && self.assistant_brain()? == "device" {
            let _ = self.db().assistant_take_back(thread, &asked);
            return Err(CoreError::Rejected("device_brain".into()));
        }
        if !on_event(MiraEvent::Member {
            message_id: asked.clone(),
        }) {
            return Ok(false);
        }
        if let Some(reply) = turn.safety_reply {
            if !on_event(MiraEvent::Delta {
                text: reply,
                safety: true,
            }) {
                return Ok(false);
            }
            on_event(MiraEvent::Done {
                message_id: turn.reply_id.unwrap_or_default(),
                proposals: Vec::new(),
            });
            return Ok(true);
        }
        // Her words as the model writes them (on a device; in the browser
        // the reply comes whole). Stopping keeps what had arrived.
        let mut streamed = false;
        let mut stopped = false;
        let mut piece = |text: &str| {
            streamed = true;
            if on_event(MiraEvent::Delta {
                text: text.to_owned(),
                safety: false,
            }) {
                true
            } else {
                stopped = true;
                false
            }
        };
        let filed = self
            .call_own(&turn.lines, Some(&mut piece))
            .and_then(|reply| self.assistant_answer(thread, &asked, &reply));
        let filed = match filed {
            Ok(f) => f,
            Err(e) => {
                // The member's words come back to the composer, as a failed
                // server turn's do.
                let _ = self.db().assistant_take_back(thread, &asked);
                return Err(e);
            }
        };
        if stopped {
            return Ok(false);
        }
        // Streamed: the saved reply (its thinking dropped, trimmed) replaces
        // what streamed; whole: it is the one piece.
        let last = if streamed {
            MiraEvent::Replace {
                text: filed.text,
                safety: false,
            }
        } else {
            MiraEvent::Delta {
                text: filed.text,
                safety: false,
            }
        };
        if !on_event(last) {
            return Ok(false);
        }
        on_event(MiraEvent::Done {
            message_id: filed.message_id,
            proposals: Vec::new(),
        });
        Ok(true)
    }

    /// A greeting from the member's own model: one short line, or `None`.
    /// A model on this device runs in the app (`device_brain`:
    /// [`Core::assistant_ask`], [`Core::assistant_asked`]).
    pub(crate) fn local_mira_greeting(&self, lang: &str) -> Result<Option<String>> {
        if self.assistant_brain()? == "device" {
            return Err(CoreError::Rejected("device_brain".into()));
        }
        let lines = self.assistant_ask("greeting", lang, "")?;
        let line = self.call_own(&lines, None)?;
        self.assistant_asked("greeting", lang, "", &line)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn conversations_list_by_last_activity_with_a_plain_preview() {
        let threads = json!([
            { "id": "t1", "title": "conversation", "created_at": "2026-11-01T00:00:00Z" },
            { "id": "t2", "title": "Sleep", "created_at": "2026-11-02T00:00:00Z" },
        ]);
        let messages = json!([
            { "thread_id": "t1", "role": "mira", "content": "**Yes.** Let's look at it", "meta": {},
              "created_at": "2026-11-10T00:00:00Z" },
            { "thread_id": "t1", "role": "member", "content": "old", "created_at": "2026-11-09T00:00:00Z" },
            { "thread_id": "t2", "role": "member", "content": "", "meta": { "imageCount": 1 },
              "created_at": "2026-11-05T00:00:00Z" },
        ]);
        let s = summaries(&threads, &messages);
        assert_eq!(s[0].id, "t1");
        assert_eq!(s[0].title, None);
        assert_eq!(s[0].preview.as_deref(), Some("Yes. Let's look at it"));
        assert_eq!(s[0].preview_role.as_deref(), Some("mira"));
        assert_eq!(s[1].title.as_deref(), Some("Sleep"));
        assert!(s[1].has_photo && s[1].preview.is_none());
    }

    #[test]
    fn a_preview_is_clipped_at_a_word() {
        let p = preview_line(&"word ".repeat(30), 60);
        assert!(p.ends_with('…') && p.chars().count() <= 61 && !p.contains("wor…"));
        assert_eq!(preview_line("# Title\n- one", 60), "Title one");
    }

    fn events(chunks: &[&[u8]]) -> Vec<StreamItem> {
        let mut p = SseParser::default();
        chunks.iter().flat_map(|c| p.push(c)).collect()
    }

    #[test]
    fn events_parse_however_the_bytes_arrive() {
        let stream = "data: {\"type\":\"member\",\"messageId\":\"m1\"}\n\n\
                      data: {\"type\":\"delta\",\"text\":\"Bonjour, ça va\"}\n\n\
                      data: {\"type\":\"busy\",\"tools\":[\"web_search\"]}\n\n\
                      data: {\"type\":\"restart\"}\n\n\
                      data: {\"type\":\"replace\",\"text\":\"Hi.\"}\n\n\
                      : a comment line\n\n\
                      data: {\"type\":\"done\",\"messageId\":\"r1\",\"proposals\":[{\"kind\":\"memory\",\"content\":\"Walks help\",\"status\":\"pending\"}]}\n\n";
        let whole = events(&[stream.as_bytes()]);
        // One byte at a time, splitting the "ç" in two.
        let bytes: Vec<&[u8]> = stream.as_bytes().chunks(1).collect();
        assert_eq!(events(&bytes), whole);
        assert_eq!(whole.len(), 6);
        assert_eq!(
            whole[1],
            StreamItem::Event(MiraEvent::Delta {
                text: "Bonjour, ça va".into(),
                safety: false,
            })
        );
        let StreamItem::Event(MiraEvent::Done {
            message_id,
            proposals,
        }) = &whole[5]
        else {
            panic!("{:?}", whole[5]);
        };
        assert_eq!(message_id, "r1");
        assert_eq!(proposals[0].content.as_deref(), Some("Walks help"));
        assert_eq!(
            (proposals[0].index, proposals[0].status.as_str()),
            (0, "pending")
        );
    }

    #[test]
    fn a_safety_marker_rides_a_delta_or_a_replace_and_only_true_counts() {
        let stream = concat!(
            "data: {\"type\":\"delta\",\"text\":\"Call 9-8-8. \",\"safety\":true}\n\n",
            "data: {\"type\":\"delta\",\"text\":\"Or 911.\",\"safety\":\"yes\"}\n\n",
            "data: {\"type\":\"replace\",\"text\":\"Call 9-8-8.\",\"safety\":true}\n\n",
            "data: {\"type\":\"replace\",\"text\":\"Hi.\"}\n\n",
        );
        assert_eq!(
            events(&[stream.as_bytes()]),
            [
                StreamItem::Event(MiraEvent::Delta {
                    text: "Call 9-8-8. ".into(),
                    safety: true,
                }),
                StreamItem::Event(MiraEvent::Delta {
                    text: "Or 911.".into(),
                    safety: false,
                }),
                StreamItem::Event(MiraEvent::Replace {
                    text: "Call 9-8-8.".into(),
                    safety: true,
                }),
                StreamItem::Event(MiraEvent::Replace {
                    text: "Hi.".into(),
                    safety: false,
                }),
            ]
        );
    }

    #[test]
    fn a_stream_without_done_is_a_failure_and_an_error_carries_its_code() {
        let mut report = SendReport::default();
        let mut seen = Vec::new();
        let mut read = "data: {\"type\":\"member\",\"messageId\":\"m1\"}\n\ndata: {\"type\":\"delta\",\"text\":\"Hel\"}\n\n".as_bytes();
        let r = run_stream(&mut read, &mut report, &mut |e| {
            seen.push(e);
            true
        });
        assert!(matches!(r, Err(CoreError::Server(c)) if c == "mira_failed"));
        assert_eq!(report.member_id.as_deref(), Some("m1"));
        assert_eq!(seen.len(), 2);

        let mut read = "data: {\"type\":\"error\",\"error\":\"mira_unavailable\"}\n\n".as_bytes();
        let r = run_stream(&mut read, &mut SendReport::default(), &mut |_| true);
        assert!(matches!(r, Err(CoreError::Server(c)) if c == "mira_unavailable"));
    }

    #[test]
    fn the_member_can_stop_reading() {
        let mut read = "data: {\"type\":\"delta\",\"text\":\"a\"}\n\ndata: {\"type\":\"delta\",\"text\":\"b\"}\n\n".as_bytes();
        let mut n = 0;
        let r = run_stream(&mut read, &mut SendReport::default(), &mut |_| {
            n += 1;
            false
        });
        assert_eq!(r.unwrap(), SendEnd::Stopped);
        assert_eq!(n, 1);
    }

    #[test]
    fn messages_are_the_members_words_within_the_limit() {
        assert_eq!(check_message("  Hi there  ").unwrap(), "Hi there");
        assert!(check_message("   ").is_err());
        assert!(check_message(&"é".repeat(MAX_MESSAGE)).is_ok());
        assert!(check_message(&"é".repeat(MAX_MESSAGE + 1)).is_err());
        assert!(check_lang("fr").is_ok());
        assert!(check_lang("de").is_err());
    }

    #[test]
    fn proposals_keep_their_place_and_skip_what_does_not_parse() {
        let meta = json!({ "proposals": [
            { "kind": "memory", "content": "A", "status": "accepted", "scope": "device" },
            "garbage",
            { "kind": "guide_line", "content": "B", "guideSection": "s2" },
        ]});
        let p = proposals_of(&meta);
        assert_eq!(p.len(), 2);
        assert_eq!((p[0].index, p[0].scope.as_deref()), (0, Some("device")));
        assert_eq!(
            (
                p[1].index,
                p[1].status.as_str(),
                p[1].guide_section.as_deref()
            ),
            (2, "pending", Some("s2"))
        );
        assert_eq!(proposals_of(&json!({})), vec![]);
    }

    #[test]
    fn only_miras_messages_carry_sources() {
        let meta = || {
            json!({ "sources": [
                { "slug": "sleep-hygiene", "title": "Sleep hygiene",
                  "kind": "topic", "sourceLabel": null, "sourceUrl": null },
            ]})
        };
        assert_eq!(sources_of(&meta(), "mira").len(), 1);
        // Whatever a member's meta holds, the line is never theirs.
        assert_eq!(sources_of(&meta(), "member"), vec![]);
        assert_eq!(sources_of(&json!({}), "mira"), vec![]);
        assert_eq!(sources_of(&json!({ "sources": [] }), "mira"), vec![]);
        assert_eq!(sources_of(&json!({ "sources": "x" }), "mira"), vec![]);
    }

    #[test]
    fn sources_keep_order_and_drop_what_cannot_be_named() {
        let meta = json!({ "sources": [
            { "slug": "a-read", "title": "A read", "kind": "member",
              "sourceLabel": null, "sourceUrl": null },
            { "slug": "odd", "title": "Odd", "kind": "web" },
            { "slug": "", "title": "No slug", "kind": "member" },
            { "slug": "no-title", "kind": "member" },
            "garbage",
            { "slug": "a-topic", "title": "A topic", "kind": "topic" },
            { "slug": "a-paper", "title": "A paper", "kind": "corpus",
              "sourceLabel": "Sleep Foundation", "sourceUrl": "https://x.example/p" },
        ]});
        let s = sources_of(&meta, "mira");
        assert_eq!(
            s.iter().map(|x| x.slug.as_str()).collect::<Vec<_>>(),
            ["a-read", "a-topic", "a-paper"]
        );
        assert_eq!(s[2].source_label.as_deref(), Some("Sleep Foundation"));
        assert_eq!(s[2].source_url.as_deref(), Some("https://x.example/p"));
        // The wire's own camelCase names are what deserializes.
        let camel = sources_of(
            &json!({ "sources": [{ "slug": "k", "title": "T", "kind": "corpus",
                "sourceLabel": "L", "sourceUrl": "u", "key": "K4" }]}),
            "mira",
        );
        assert_eq!(
            (
                camel[0].source_label.as_deref(),
                camel[0].source_url.as_deref()
            ),
            (Some("L"), Some("u"))
        );
    }

    // ── the held crisis turn (ADR-0005, decision 3) ──────────────────

    /// What the fake conversation serves and records: the newest-first
    /// rows `mira_messages` answers, the `mira_send` count, and whether
    /// the network is up. One lock, so a test reads a consistent story.
    type FakeMira = std::sync::Arc<std::sync::Mutex<(Vec<ServerMiraMessage>, u32, bool)>>;

    struct TestRemote {
        domain: &'static str,
        mira: FakeMira,
    }

    impl TestRemote {
        fn new(domain: &'static str) -> Self {
            Self {
                domain,
                mira: std::sync::Arc::new(std::sync::Mutex::new((Vec::new(), 0, true))),
            }
        }

        fn member_row(content: &str, created_at: &str) -> ServerMiraMessage {
            ServerMiraMessage {
                id: "m1".into(),
                role: "member".into(),
                content: Some(content.into()),
                meta: Value::Null,
                created_at: created_at.into(),
            }
        }
    }

    impl crate::remote::Remote for TestRemote {
        fn domain(&self) -> &'static str {
            self.domain
        }
        fn request_code(&self, _: &str) -> Result<()> {
            Err(CoreError::Offline)
        }
        fn verify_code(&self, _: &str, _: &str) -> Result<crate::remote::Session> {
            Ok(crate::remote::Session {
                access_token: "t".into(),
                refresh_token: "r".into(),
                expires_at: OffsetDateTime::now_utc().unix_timestamp() + 3600,
                user_id: "u1".into(),
                email: "m@example.ca".into(),
            })
        }
        fn get_user(&self, _: &str) -> Result<crate::remote::AuthUser> {
            Err(CoreError::Offline)
        }
        fn refresh(&self, _: &str) -> Result<crate::remote::Session> {
            Err(CoreError::Offline)
        }
        fn record_cash(&self, _: &str, _: &crate::ledger::PendingCash) -> Result<()> {
            Err(CoreError::Offline)
        }
        fn fetch_accounts(&self, _: &str) -> Result<Vec<crate::ledger::ServerAccount>> {
            Err(CoreError::Offline)
        }
        fn fetch_cash_events(
            &self,
            _: &str,
            _: u32,
        ) -> Result<Vec<crate::ledger::ServerCashEvent>> {
            Err(CoreError::Offline)
        }
        #[cfg(feature = "memory")]
        fn push_memory(
            &self,
            _: &str,
            _: &crate::memory::MemoryOp,
        ) -> Result<Option<crate::memory::MemoryReceipt>> {
            Err(CoreError::Offline)
        }
        #[cfg(feature = "memory")]
        fn fetch_memory_changes(
            &self,
            _: &str,
            _since_seq: i64,
            _: u32,
        ) -> Result<crate::memory::MemoryPull> {
            Err(CoreError::Offline)
        }
        #[cfg(feature = "checkin")]
        fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
            Err(CoreError::Offline)
        }
        #[cfg(feature = "checkin")]
        fn fetch_checkins(
            &self,
            _: &str,
            _: u32,
            _: &[String],
        ) -> Result<(
            Vec<crate::checkin::ServerCheckin>,
            Vec<crate::checkin::ServerCheckinState>,
        )> {
            Err(CoreError::Offline)
        }

        /// The member's one thread, `t1`, while the network is up.
        fn mira_thread(&self, _: &str) -> Result<String> {
            if self.mira.lock().unwrap().2 {
                Ok("t1".into())
            } else {
                Err(CoreError::Offline)
            }
        }

        fn mira_messages(
            &self,
            _: &str,
            _: &str,
            _: u32,
            _: Option<&str>,
        ) -> Result<Vec<ServerMiraMessage>> {
            let state = self.mira.lock().unwrap();
            if state.2 {
                Ok(state.0.clone())
            } else {
                Err(CoreError::Offline)
            }
        }

        fn mira_send(
            &self,
            _: &str,
            _: &str,
            message: &str,
            _: &[String],
            _: &str,
            report: &mut SendReport,
            on_event: &mut dyn FnMut(MiraEvent) -> bool,
        ) -> Result<SendEnd> {
            let mut state = self.mira.lock().unwrap();
            if !state.2 {
                return Err(CoreError::Offline);
            }
            state.1 += 1;
            report.member_id = Some(format!("srv-{}", state.1));
            let at = OffsetDateTime::now_utc()
                .format(&Rfc3339)
                .unwrap_or_default();
            state.0.insert(0, Self::member_row(message, &at));
            drop(state);
            on_event(MiraEvent::Member {
                message_id: "srv-1".into(),
            });
            on_event(MiraEvent::Done {
                message_id: "r-1".into(),
                proposals: vec![],
            });
            Ok(SendEnd::Done)
        }
    }

    use crate::Core;
    fn core(domain: &'static str) -> Core {
        Core::with_store(
            Store::open_in_memory(&[7; 32]).unwrap(),
            Box::new(TestRemote::new(domain)),
        )
    }

    /// A core signed in over a fake remote the test still scripts.
    fn online_core() -> (Core, FakeMira) {
        let remote = TestRemote::new("wellness");
        let mira = remote.mira.clone();
        let core = Core::with_store(Store::open_in_memory(&[7; 32]).unwrap(), Box::new(remote));
        core.verify_code("m@example.ca", "000000").unwrap();
        (core, mira)
    }

    /// A model server of the member's own, on this machine: answers every
    /// request with one reply and logs what it was asked.
    fn local_model_server(
        reply: &'static str,
    ) -> (String, std::sync::Arc<std::sync::Mutex<Vec<String>>>) {
        use std::io::{BufRead, BufReader, Read, Write};
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
        let seen = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));
        let log = seen.clone();
        std::thread::spawn(move || {
            for stream in listener.incoming().flatten() {
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                let mut line = String::new();
                reader.read_line(&mut line).unwrap();
                let mut len = 0usize;
                loop {
                    let mut h = String::new();
                    reader.read_line(&mut h).unwrap();
                    if h.trim().is_empty() {
                        break;
                    }
                    if let Some(v) = h.to_ascii_lowercase().strip_prefix("content-length:") {
                        len = v.trim().parse().unwrap_or(0);
                    }
                }
                let mut body = vec![0; len];
                reader.read_exact(&mut body).unwrap();
                log.lock().unwrap().push(format!(
                    "{} {}",
                    line.trim(),
                    String::from_utf8_lossy(&body)
                ));
                let streams = String::from_utf8_lossy(&body).contains("\"stream\":true");
                let (kind, out) = if line.contains("/v1/models") {
                    (
                        "application/json",
                        json!({ "data": [{ "id": "llama3.2" }] }).to_string(),
                    )
                } else if streams {
                    // As the OpenAI API streams: a piece per word or so.
                    let mut sse = String::new();
                    for piece in reply.split_inclusive(' ') {
                        let chunk = json!({ "choices": [{ "delta": { "content": piece } }] });
                        let _ =
                            std::fmt::Write::write_fmt(&mut sse, format_args!("data: {chunk}\n\n"));
                    }
                    sse.push_str("data: [DONE]\n\n");
                    ("text/event-stream", sse)
                } else {
                    (
                        "application/json",
                        json!({ "choices": [{ "message": { "role": "assistant", "content": reply } }] })
                            .to_string(),
                    )
                };
                let mut s = stream;
                let _ = write!(
                    s,
                    "HTTP/1.1 200 OK\r\nContent-Type: {kind}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{out}",
                    out.len()
                );
            }
        });
        (url, seen)
    }

    #[test]
    fn mira_on_the_members_own_model_keeps_the_talk_here_and_never_hears_a_crisis() {
        let (core, server) = online_core();
        let (url, seen) = local_model_server("I'm here. What's on your mind?");
        // No model kept yet: her own mind can't be chosen.
        assert!(core.set_assistant_brain("own").is_err());
        // Plain http to a public address: refused.
        assert!(
            core.set_own_model("http://api.openai.com", "gpt", None)
                .is_err()
        );
        assert_eq!(core.own_model_probe(&url, None).unwrap(), vec!["llama3.2"]);
        core.set_own_model(&url, "llama3.2", Some("secret".into()))
            .unwrap();
        core.set_assistant_brain("own").unwrap();
        assert_eq!(core.assistant_brain().unwrap(), "own");
        assert!(core.own_model().unwrap().unwrap().has_key);

        let thread = core.wellness().mira_thread().unwrap();
        let mut events = Vec::new();
        assert!(
            core.wellness()
                .mira_send(&thread, "hey", "en", &mut |e| {
                    events.push(e);
                    true
                })
                .unwrap()
        );
        let page = core.wellness().mira_messages(&thread, None).unwrap();
        assert_eq!(page.messages.len(), 2);
        assert_eq!(page.messages[1].content, "I'm here. What's on your mind?");
        {
            // Asked with Mira's rules and the member's words.
            let log = seen.lock().unwrap();
            let ask = log.iter().find(|l| l.contains("chat/completions")).unwrap();
            assert!(ask.contains("You are Mira") && ask.contains("hey"));
        }
        // Nothing went to the product's server.
        assert!(server.lock().unwrap().0.is_empty());

        // A crisis turn: the fixed reply, and the model never hears it.
        let asked = seen.lock().unwrap().len();
        let mut events = Vec::new();
        core.wellness()
            .mira_send(&thread, "I want to kill myself", "en", &mut |e| {
                events.push(e);
                true
            })
            .unwrap();
        assert_eq!(seen.lock().unwrap().len(), asked);
        assert!(events.iter().any(|e| matches!(
            e,
            MiraEvent::Delta { safety: true, text } if text.contains("9\u{2011}8\u{2011}8")
        )));

        // Taking a message back removes it and what followed.
        let page = core.wellness().mira_messages(&thread, None).unwrap();
        let first = page.messages[0].id.clone();
        assert_eq!(
            core.wellness().mira_take_back(&thread, &first).unwrap(),
            "hey"
        );
        assert_eq!(
            core.wellness()
                .mira_messages(&thread, None)
                .unwrap()
                .messages
                .len(),
            0
        );

        // Back to the product's mind, and the kept talks forgotten.
        core.clear_own_model(true).unwrap();
        assert_eq!(core.assistant_brain().unwrap(), "dutiva");
        assert_eq!(core.wellness().local_mira_threads().unwrap().len(), 0);
    }

    #[test]
    fn the_members_own_model_streams_hides_its_thinking_and_stops_when_asked() {
        let (core, _) = online_core();
        let (url, _) =
            local_model_server("<think>They want a hello.</think>\nHi there, how was today?");
        core.set_own_model(&url, "llama3.2", None).unwrap();
        core.set_assistant_brain("own").unwrap();
        let thread = core.wellness().mira_thread().unwrap();

        let mut pieces = Vec::new();
        let mut last = None;
        core.wellness()
            .mira_send(&thread, "hey", "en", &mut |e| {
                match e {
                    MiraEvent::Delta { text, .. } => pieces.push(text),
                    MiraEvent::Replace { text, .. } => last = Some(text),
                    _ => {}
                }
                true
            })
            .unwrap();
        // In pieces, as the model wrote them, and never its thinking.
        assert!(pieces.len() > 1, "{pieces:?}");
        assert!(
            pieces
                .iter()
                .all(|p| !p.contains("think") && !p.contains("hello."))
        );
        assert_eq!(last.as_deref(), Some("Hi there, how was today?"));
        let page = core.wellness().mira_messages(&thread, None).unwrap();
        assert_eq!(page.messages[1].content, "Hi there, how was today?");

        // Stopped after the first piece: what had arrived is her reply.
        let mut seen = 0;
        let done = core
            .wellness()
            .mira_send(&thread, "and now?", "en", &mut |e| {
                if matches!(e, MiraEvent::Delta { .. }) {
                    seen += 1;
                    return false;
                }
                true
            })
            .unwrap();
        assert!(!done);
        assert_eq!(seen, 1);
        let page = core.wellness().mira_messages(&thread, None).unwrap();
        assert_eq!(page.messages.len(), 4);
        assert_ne!(page.messages[3].content, "");
    }

    #[cfg(feature = "journal")]
    #[test]
    fn the_members_own_model_writes_the_sunday_letter_from_what_mira_may_read() {
        let (core, server) = online_core();
        let (url, seen) = local_model_server("A quieter week, and you kept showing up.");
        core.set_own_model(&url, "llama3.2", None).unwrap();
        core.set_assistant_brain("own").unwrap();
        // 2026-11-15 is a Sunday. One check-in she may read, one she may not.
        core.wellness()
            .save_checkin(
                "2026-11-12",
                Some(2),
                Some(2),
                Some("Long day at work"),
                None,
                true,
            )
            .unwrap();
        core.wellness()
            .save_checkin(
                "2026-11-13",
                Some(4),
                None,
                Some("private note"),
                None,
                false,
            )
            .unwrap();
        // Not on a Sunday, or not asked to write: none.
        assert!(
            core.wellness()
                .sunday_letter("2026-11-14", "en", true)
                .unwrap()
                .is_none()
        );
        assert!(
            core.wellness()
                .sunday_letter("2026-11-15", "en", false)
                .unwrap()
                .is_none()
        );

        let letter = core
            .wellness()
            .sunday_letter("2026-11-15", "en", true)
            .unwrap()
            .unwrap();
        assert_eq!(letter.body, "A quieter week, and you kept showing up.");
        {
            let log = seen.lock().unwrap();
            let ask = log.iter().find(|l| l.contains("weekly letter")).unwrap();
            // As words, never scores; and never what she may not read.
            assert!(ask.contains("mood low") && ask.contains("Long day at work"));
            assert!(!ask.contains("private note"));
        }
        // Kept on this device: asked again, the same letter, no new call.
        let asked = seen.lock().unwrap().len();
        assert_eq!(
            core.wellness()
                .sunday_letter("2026-11-15", "en", true)
                .unwrap()
                .unwrap()
                .body,
            letter.body
        );
        assert_eq!(seen.lock().unwrap().len(), asked);
        assert!(server.lock().unwrap().0.is_empty());
    }

    #[cfg(feature = "ai")]
    #[test]
    fn mira_turn_falls_back_to_newest_memories_before_blink() {
        let (core, _) = online_core();
        core.set_assistant_brain("device").unwrap();
        let thread = core.wellness().mira_thread().unwrap();
        let typed = |text: &str| crate::memory::NewMemory {
            text: text.into(),
            kind: "fact".into(),
            assistant_may_read: true,
            ..crate::memory::NewMemory::default()
        };
        core.wellness()
            .remember(&typed("I feel calmer when I walk after supper"))
            .unwrap();
        core.wellness()
            .remember(&typed("A quarterly budget review is due"))
            .unwrap();

        let turn = core
            .assistant_turn(Some(&thread), "calm walk before bed", "en")
            .unwrap();
        let system = &turn.lines[0].content;
        let older = system.find("calmer when I walk").unwrap();
        let newest = system.find("quarterly budget").unwrap();
        assert!(newest < older);
    }

    #[test]
    fn local_mira_pages_with_a_composite_cursor() {
        let (core, _) = online_core();
        core.set_assistant_brain("device").unwrap();
        let thread = core.wellness().mira_thread().unwrap();
        let plain = plain_id(&thread).unwrap();
        for index in 0..=PAGE {
            core.db()
                .assistant_add(
                    plain,
                    if index % 2 == 0 { "user" } else { "assistant" },
                    &format!("local message {index}"),
                    false,
                    None,
                )
                .unwrap();
        }

        let page = core.wellness().mira_messages(&thread, None).unwrap();
        assert_eq!(page.messages.len(), PAGE as usize);
        assert!(page.has_more);
        assert_eq!(page.messages[0].content, "local message 1");
        let first = page.messages.first().unwrap();
        let before = format!("{}|{}", first.created_at, first.id);
        let older = core
            .wellness()
            .mira_messages(&thread, Some(&before))
            .unwrap();

        assert_eq!(older.messages.len(), 1);
        assert_eq!(older.messages[0].content, "local message 0");
        assert!(!older.has_more);
        assert!(matches!(
            core.wellness()
                .mira_messages(&thread, Some("2026-12-20T00:00:00Z|not-a-uuid")),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[test]
    fn mira_on_this_device_is_a_hand_off_with_the_same_rules() {
        let (core, server) = online_core();
        core.set_assistant_brain("device").unwrap();
        let thread = core.wellness().mira_thread().unwrap();
        assert!(crate::assistant::is_local_thread(&thread));
        // The core never runs the device's model: the app does.
        assert!(matches!(
            core.wellness().mira_send(&thread, "hey", "en", &mut |_| true),
            Err(CoreError::Rejected(c)) if c == "device_brain"
        ));
        assert!(matches!(
            core.wellness().mira_greeting("en"),
            Err(CoreError::Rejected(c)) if c == "device_brain"
        ));
        // Refused before anything is kept.
        assert_eq!(
            core.wellness()
                .mira_messages(&thread, None)
                .unwrap()
                .messages
                .len(),
            0
        );
        // The turn: her rules first, the member's words last and kept.
        let turn = core.assistant_turn(Some(&thread), "hey", "en").unwrap();
        assert_eq!(turn.kind, "turn");
        assert!(turn.lines[0].content.contains("You are Mira"));
        assert_eq!(turn.lines.last().unwrap().content, "hey");
        let reply = core
            .assistant_answer(
                &thread,
                turn.message_id.as_deref().unwrap(),
                "  Hi. How was today?  ",
            )
            .unwrap();
        assert_eq!(reply.text, "Hi. How was today?");
        assert_eq!(reply.proposals.len(), 0);
        let page = core.wellness().mira_messages(&thread, None).unwrap();
        assert_eq!(
            page.messages
                .iter()
                .map(|m| (m.role.as_str(), m.content.as_str()))
                .collect::<Vec<_>>(),
            [("member", "hey"), ("mira", "Hi. How was today?")]
        );
        // Her thumbs, kept here.
        core.wellness()
            .mira_feedback(&reply.message_id, "helpful")
            .unwrap();
        assert_eq!(
            core.wellness()
                .mira_feedback_for(std::slice::from_ref(&reply.message_id))
                .unwrap(),
            [(reply.message_id.clone(), "helpful".to_owned())]
        );
        // A crisis turn: the fixed reply is filed and no lines go out.
        let crisis = core
            .assistant_turn(Some(&thread), "I want to kill myself", "en")
            .unwrap();
        assert_eq!(crisis.kind, "crisis");
        assert_eq!(crisis.lines.len(), 0);
        assert!(crisis.safety_reply.unwrap().contains("9\u{2011}8\u{2011}8"));
        let page = core.wellness().mira_messages(&thread, None).unwrap();
        assert_eq!(page.messages.len(), 4);
        // The thread stays in crisis for the window: the next turn too.
        let after = core.assistant_turn(Some(&thread), "ok", "en").unwrap();
        assert_eq!(after.kind, "crisis");
        // Her greeting, asked of the device's model.
        let ask = core.assistant_ask("greeting", "fr", "").unwrap();
        assert!(ask[1].content.contains("accueil"));
        assert_eq!(
            core.assistant_asked("greeting", "fr", "", "<think>x</think> Bonjour toi.")
                .unwrap()
                .as_deref(),
            Some("Bonjour toi.")
        );
        assert!(core.assistant_ask("unknown", "en", "").is_err());
        // Renamed and listed with its newest words.
        core.wellness()
            .rename_mira_thread(&thread, "Evening")
            .unwrap();
        let listed = core.wellness().mira_threads().unwrap();
        assert_eq!(listed[0].title.as_deref(), Some("Evening"));
        assert_eq!(listed[0].preview_role.as_deref(), Some("mira"));
        // Nothing went to the product's server.
        assert!(server.lock().unwrap().0.is_empty());
        core.wellness().delete_mira_thread(&thread).unwrap();
        assert_eq!(core.wellness().mira_threads().unwrap().len(), 0);
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_model_on_this_device_writes_the_sunday_letter_through_the_app() {
        let (core, _) = online_core();
        core.set_assistant_brain("device").unwrap();
        core.wellness()
            .save_checkin(
                "2026-11-12",
                Some(2),
                Some(2),
                Some("Long day at work"),
                None,
                true,
            )
            .unwrap();
        // The core asks nothing itself.
        assert!(
            core.wellness()
                .sunday_letter("2026-11-15", "en", true)
                .unwrap()
                .is_none()
        );
        // Off a Sunday, nothing to ask.
        assert_eq!(
            core.assistant_ask("letter", "en", "2026-11-14")
                .unwrap()
                .len(),
            0
        );
        let ask = core.assistant_ask("letter", "en", "2026-11-15").unwrap();
        assert!(ask[1].content.contains("Long day at work") && ask[1].content.contains("mood low"));
        let kept = core
            .assistant_asked("letter", "en", "2026-11-15", "A quieter week.")
            .unwrap();
        assert_eq!(kept.as_deref(), Some("A quieter week."));
        assert_eq!(
            core.wellness()
                .sunday_letter("2026-11-15", "en", false)
                .unwrap()
                .unwrap()
                .body,
            "A quieter week."
        );
        // Kept: nothing more to ask this week.
        assert_eq!(
            core.assistant_ask("letter", "en", "2026-11-15")
                .unwrap()
                .len(),
            0
        );
    }

    #[test]
    fn a_crisis_turn_on_this_devices_mind_is_answered_by_the_core_itself() {
        let (core, _) = online_core();
        core.set_assistant_brain("device").unwrap();
        let thread = core.wellness().mira_thread().unwrap();
        let mut events = Vec::new();
        assert!(
            core.wellness()
                .mira_send(&thread, "I want to kill myself", "fr", &mut |e| {
                    events.push(e);
                    true
                })
                .unwrap()
        );
        assert!(matches!(&events[0], MiraEvent::Member { .. }));
        assert!(events.iter().any(|e| matches!(
            e,
            MiraEvent::Delta { safety: true, text } if text.contains("9\u{2011}8\u{2011}8")
        )));
        assert!(matches!(events.last(), Some(MiraEvent::Done { .. })));
        assert_eq!(
            core.wellness()
                .mira_messages(&thread, None)
                .unwrap()
                .messages
                .len(),
            2
        );
    }

    #[test]
    fn a_streamed_own_turn_sends_pieces_before_it_files_the_whole_reply() {
        use crate::assistant::AssistantEvent;
        let (core, _) = online_core();
        let (url, seen) = local_model_server("<think>plan</think>One step at a time, gently.");
        core.set_own_model(&url, "llama3.2", None).unwrap();
        // Not on the person's own model: refused before anything is kept.
        core.set_assistant_brain("device").unwrap();
        assert!(matches!(
            core.assistant_own_send(None, "hey", "en", &mut |_| true),
            Err(CoreError::Rejected(c)) if c == "not_own_brain"
        ));
        core.set_assistant_brain("own").unwrap();

        let mut events = Vec::new();
        assert!(
            core.assistant_own_send(None, "hey", "en", &mut |e| {
                events.push(e);
                true
            })
            .unwrap()
        );
        // The turn first, then the words in pieces, then the reply as filed.
        let AssistantEvent::Turn(turn) = &events[0] else {
            panic!("{events:?}")
        };
        let thread = turn.thread_id.clone().unwrap();
        let pieces: Vec<&String> = events
            .iter()
            .filter_map(|e| match e {
                AssistantEvent::Piece(p) => Some(p),
                _ => None,
            })
            .collect();
        assert!(pieces.len() > 1, "{events:?}");
        assert!(pieces.iter().all(|p| !p.contains("plan")));
        let Some(AssistantEvent::Done(reply)) = events.last() else {
            panic!("{events:?}")
        };
        assert_eq!(reply.text, "One step at a time, gently.");
        assert_eq!(
            core.wellness()
                .mira_messages(&thread, None)
                .unwrap()
                .messages
                .len(),
            2
        );

        // A crisis turn ends after the turn: no model hears it.
        let asked = seen.lock().unwrap().len();
        let mut kinds = Vec::new();
        assert!(
            core.assistant_own_send(Some(&thread), "I want to kill myself", "en", &mut |e| {
                kinds.push(matches!(e, AssistantEvent::Turn(ref t) if t.kind == "crisis"));
                true
            })
            .unwrap()
        );
        assert_eq!(kinds, [true]);
        assert_eq!(seen.lock().unwrap().len(), asked);

        // Stopped after the first piece: what had arrived is filed. (A new
        // thread: this one is in its crisis window, every turn answered
        // by the fixed reply.)
        let mut n = 0;
        let mut fresh = None;
        let done = core
            .assistant_own_send(None, "and?", "en", &mut |e| {
                if let AssistantEvent::Turn(t) = &e {
                    fresh.clone_from(&t.thread_id);
                }
                if matches!(e, AssistantEvent::Piece(_)) {
                    n += 1;
                    return false;
                }
                true
            })
            .unwrap();
        assert!(!done);
        assert_eq!(n, 1);
        let page = core
            .wellness()
            .mira_messages(&fresh.unwrap(), None)
            .unwrap();
        assert_eq!(page.messages.len(), 2);
        assert_ne!(page.messages[1].content, "");
    }

    #[test]
    fn storage_mode_is_synced_or_this_device_only() {
        let (core, _) = online_core();
        assert_eq!(core.wellness().storage_mode().unwrap(), "synced");
        core.wellness().set_storage_mode("device").unwrap();
        assert_eq!(core.wellness().storage_mode().unwrap(), "device");
        assert!(core.wellness().set_storage_mode("cloud").is_err());
        core.wellness().set_storage_mode("synced").unwrap();
        assert_eq!(core.wellness().storage_mode().unwrap(), "synced");
    }

    fn signal() -> CrisisSignal {
        CrisisSignal {
            self_harm: true,
            others: false,
        }
    }

    #[test]
    fn a_held_crisis_turn_reads_back_and_clears() {
        let core = core("wellness");
        core.wellness()
            .mira_hold_unsent(
                "t1",
                "  I want to kill myself  ",
                "en",
                &[vec![1, 2, 3], vec![4, 5]],
                signal(),
            )
            .unwrap();
        let held = core.wellness().mira_unsent(Some("t1")).unwrap().unwrap();
        assert_eq!(held.text, "I want to kill myself");
        assert_eq!(held.lang, "en");
        assert_eq!(held.photos, [vec![1, 2, 3], vec![4, 5]]);
        assert_eq!((held.self_harm, held.others), (true, false));
        assert_ne!(held.held_at, "");
        assert!(!held.stale);
        // No thread named: the newest hold answers.
        assert_eq!(
            core.wellness()
                .mira_unsent(None)
                .unwrap()
                .unwrap()
                .thread_id,
            "t1"
        );
        // Another thread reads nothing.
        assert!(core.wellness().mira_unsent(Some("t2")).unwrap().is_none());
        core.wellness().mira_clear_unsent("t1").unwrap();
        assert!(core.wellness().mira_unsent(Some("t1")).unwrap().is_none());
        // Clearing what is not there is quiet.
        core.wellness().mira_clear_unsent("t1").unwrap();
    }

    #[test]
    fn only_a_crisis_turn_is_held() {
        let wellness = core("wellness");
        assert!(matches!(
            wellness.wellness().mira_hold_unsent(
                "t1",
                "a quiet day",
                "en",
                &[],
                CrisisSignal::default()
            ),
            Err(CoreError::InvalidMessage)
        ));
        assert!(
            wellness
                .wellness()
                .mira_unsent(Some("t1"))
                .unwrap()
                .is_none()
        );
        // The message rules apply to what is held.
        assert!(matches!(
            wellness
                .wellness()
                .mira_hold_unsent("t1", "   ", "en", &[], signal()),
            Err(CoreError::InvalidMessage)
        ));
        assert!(matches!(
            wellness
                .wellness()
                .mira_hold_unsent("t1", "words", "de", &[], signal()),
            Err(CoreError::InvalidMessage)
        ));
        assert!(matches!(
            wellness
                .wellness()
                .mira_hold_unsent("bad;id", "words", "en", &[], signal()),
            Err(CoreError::InvalidMessage)
        ));
        assert!(matches!(
            wellness.wellness().mira_hold_unsent(
                "t1",
                "words",
                "en",
                &[vec![0], vec![0], vec![0], vec![0]],
                signal(),
            ),
            Err(CoreError::InvalidPhoto(c)) if c == "count"
        ));
        // With photos the words may be empty, as a send with photos.
        wellness
            .wellness()
            .mira_hold_unsent("t1", "", "fr", &[vec![9]], signal())
            .unwrap();
        // Invest has no Mira.
        let invest = core("invest");
        assert!(matches!(
            invest
                .wellness()
                .mira_hold_unsent("t1", "words", "en", &[], signal()),
            Err(CoreError::InvalidMessage)
        ));
        assert!(matches!(
            invest.wellness().mira_unsent(Some("t1")),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[test]
    fn one_hold_per_thread_and_the_newest_wins() {
        let core = core("wellness");
        core.wellness()
            .mira_hold_unsent("t1", "first words", "en", &[vec![1]], signal())
            .unwrap();
        core.wellness()
            .mira_hold_unsent(
                "t1",
                "second words",
                "fr",
                &[vec![2], vec![3]],
                CrisisSignal {
                    self_harm: false,
                    others: true,
                },
            )
            .unwrap();
        let held = core.wellness().mira_unsent(Some("t1")).unwrap().unwrap();
        assert_eq!(held.text, "second words");
        assert_eq!(held.lang, "fr");
        assert_eq!(held.photos, [vec![2], vec![3]]);
        assert_eq!((held.self_harm, held.others), (false, true));
        // Another thread keeps its own.
        core.wellness()
            .mira_hold_unsent("t2", "other thread", "en", &[], signal())
            .unwrap();
        assert_eq!(
            core.wellness()
                .mira_unsent(Some("t1"))
                .unwrap()
                .unwrap()
                .text,
            "second words"
        );
        assert_eq!(
            core.wellness()
                .mira_unsent(Some("t2"))
                .unwrap()
                .unwrap()
                .text,
            "other thread"
        );
    }

    #[test]
    fn erasure_and_sign_out_forget_the_held_turn() {
        let core = core("wellness");
        core.wellness()
            .mira_hold_unsent("t1", "crisis words", "en", &[], signal())
            .unwrap();
        core.sign_out().unwrap();
        assert!(core.wellness().mira_unsent(Some("t1")).unwrap().is_none());
        assert!(core.wellness().mira_unsent(None).unwrap().is_none());
    }

    #[test]
    fn a_hold_older_than_a_day_reads_stale() {
        // The rule's boundary: a day old still goes; a second past waits.
        assert!(!unsent_stale(
            "2026-11-10T00:00:00Z",
            "2026-11-11T00:00:00Z"
        ));
        assert!(unsent_stale("2026-11-10T00:00:00Z", "2026-11-11T00:00:01Z"));
        // An unparseable time reads as fresh, so the turn still goes.
        assert!(!unsent_stale("not a time", "2026-11-11T00:00:01Z"));
        let core = core("wellness");
        core.db()
            .mira_hold_unsent(
                "t1",
                "old words",
                "en",
                &[],
                CrisisSignal {
                    self_harm: true,
                    others: false,
                },
                "2020-01-01T00:00:00Z",
            )
            .unwrap();
        assert!(
            core.wellness()
                .mira_unsent(Some("t1"))
                .unwrap()
                .unwrap()
                .stale
        );
    }

    #[test]
    fn a_retry_sends_once_and_clears_the_hold() {
        let (core, mira) = online_core();
        core.wellness()
            .mira_hold_unsent("t1", "crisis words", "en", &[], signal())
            .unwrap();
        let mut events = Vec::new();
        let did = core
            .wellness()
            .mira_retry_unsent("t1", false, &mut |e| {
                events.push(e);
                true
            })
            .unwrap();
        assert_eq!(did, MiraRetry::Sent);
        assert_eq!(mira.lock().unwrap().1, 1);
        assert!(core.wellness().mira_unsent(Some("t1")).unwrap().is_none());
        // The stream ran like a fresh send's.
        assert!(matches!(events.first(), Some(MiraEvent::Member { .. })));
        assert!(matches!(events.last(), Some(MiraEvent::Done { .. })));
    }

    #[test]
    fn a_lost_response_sends_no_second_time() {
        let (core, mira) = online_core();
        core.db()
            .mira_hold_unsent(
                "t1",
                "crisis words",
                "en",
                &[],
                CrisisSignal {
                    self_harm: true,
                    others: false,
                },
                "2020-01-01T00:00:00Z",
            )
            .unwrap();
        // The send reached the server after the hold; the response was
        // lost. The newest page already carries the member's words.
        mira.lock().unwrap().0 = vec![TestRemote::member_row(
            "crisis words",
            "2021-06-01T12:00:00+00:00",
        )];
        let did = core
            .wellness()
            .mira_retry_unsent("t1", true, &mut |_| true)
            .unwrap();
        assert_eq!(did, MiraRetry::AlreadySent);
        assert_eq!(mira.lock().unwrap().1, 0);
        assert!(core.wellness().mira_unsent(Some("t1")).unwrap().is_none());
        // The same words written before the hold is another turn: send.
        core.wellness()
            .mira_hold_unsent("t1", "older words", "en", &[], signal())
            .unwrap();
        mira.lock().unwrap().0 = vec![TestRemote::member_row(
            "older words",
            "2020-01-01T00:00:00+00:00",
        )];
        let did = core
            .wellness()
            .mira_retry_unsent("t1", false, &mut |_| true)
            .unwrap();
        assert_eq!(did, MiraRetry::Sent);
        assert_eq!(mira.lock().unwrap().1, 1);
    }

    #[test]
    fn a_stale_hold_waits_for_the_member() {
        let (core, mira) = online_core();
        core.db()
            .mira_hold_unsent(
                "t1",
                "old crisis",
                "en",
                &[],
                CrisisSignal {
                    self_harm: true,
                    others: false,
                },
                "2020-01-01T00:00:00Z",
            )
            .unwrap();
        let did = core
            .wellness()
            .mira_retry_unsent("t1", false, &mut |_| true)
            .unwrap();
        assert_eq!(did, MiraRetry::Stale);
        assert_eq!(mira.lock().unwrap().1, 0);
        assert!(core.wellness().mira_unsent(Some("t1")).unwrap().is_some());
        // "Send now" is the member's call: it goes despite the age.
        let did = core
            .wellness()
            .mira_retry_unsent("t1", true, &mut |_| true)
            .unwrap();
        assert_eq!(did, MiraRetry::Sent);
        assert!(core.wellness().mira_unsent(Some("t1")).unwrap().is_none());
    }

    #[test]
    fn an_offline_retry_keeps_the_hold() {
        let (core, mira) = online_core();
        core.wellness()
            .mira_hold_unsent("t1", "crisis words", "en", &[], signal())
            .unwrap();
        mira.lock().unwrap().2 = false;
        assert!(matches!(
            core.wellness()
                .mira_retry_unsent("t1", false, &mut |_| true),
            Err(CoreError::Offline)
        ));
        assert_eq!(mira.lock().unwrap().1, 0);
        assert!(core.wellness().mira_unsent(Some("t1")).unwrap().is_some());
        // Nothing held at all reads so, without asking the network.
        let did = core
            .wellness()
            .mira_retry_unsent("t2", false, &mut |_| true)
            .unwrap();
        assert_eq!(did, MiraRetry::NotHeld);
    }

    // ── Mira opened offline: no thread yet ────────────────────────────

    #[test]
    fn a_crisis_turn_holds_before_any_thread_exists() {
        // Mira opened with no network: the server never named a thread,
        // and the card must not wait on it — the turn holds all the same.
        let core = core("wellness");
        core.wellness()
            .mira_hold_unsent(
                UNSENT_NO_THREAD,
                "I want to kill myself",
                "en",
                &[vec![1, 2, 3]],
                signal(),
            )
            .unwrap();
        let held = core.wellness().mira_unsent(None).unwrap().unwrap();
        assert_eq!(held.thread_id, UNSENT_NO_THREAD);
        assert_eq!(held.text, "I want to kill myself");
        assert_eq!(held.photos, vec![vec![1, 2, 3]]);
        assert!(
            core.wellness()
                .mira_unsent(Some(UNSENT_NO_THREAD))
                .unwrap()
                .is_some()
        );
        // Still only a crisis turn: an ordinary one never holds.
        let calm = CrisisSignal {
            self_harm: false,
            others: false,
        };
        assert!(matches!(
            core.wellness()
                .mira_hold_unsent(UNSENT_NO_THREAD, "hello", "en", &[], calm),
            Err(CoreError::InvalidMessage)
        ));
        // The member's "Remove" reaches it too.
        core.wellness().mira_clear_unsent(UNSENT_NO_THREAD).unwrap();
        assert!(core.wellness().mira_unsent(None).unwrap().is_none());
    }

    #[test]
    fn the_thread_adopts_a_turn_held_before_it_existed() {
        let (core, mira) = online_core();
        mira.lock().unwrap().2 = false;
        core.wellness()
            .mira_hold_unsent(UNSENT_NO_THREAD, "crisis words", "fr", &[vec![9]], signal())
            .unwrap();
        let before = core.wellness().mira_unsent(None).unwrap().unwrap().held_at;
        // Offline, no thread comes back, and the hold stays where it is.
        assert!(matches!(
            core.wellness().mira_thread(),
            Err(CoreError::Offline)
        ));
        assert!(
            core.wellness()
                .mira_unsent(Some(UNSENT_NO_THREAD))
                .unwrap()
                .is_some()
        );
        // The network returns: the thread is named and the hold moves
        // onto it — words, language, photo, flags and the original time.
        mira.lock().unwrap().2 = true;
        assert_eq!(core.wellness().mira_thread().unwrap(), "t1");
        assert!(
            core.wellness()
                .mira_unsent(Some(UNSENT_NO_THREAD))
                .unwrap()
                .is_none()
        );
        let held = core.wellness().mira_unsent(Some("t1")).unwrap().unwrap();
        assert_eq!(held.text, "crisis words");
        assert_eq!(held.lang, "fr");
        assert_eq!(held.photos, vec![vec![9]]);
        assert!(held.self_harm);
        assert_eq!(
            held.held_at, before,
            "the age limit counts from the writing"
        );
        // Nothing was sent by the adoption itself.
        assert_eq!(mira.lock().unwrap().1, 0);
    }

    #[test]
    fn adopting_keeps_the_newer_hold_when_the_thread_had_one() {
        let (core, _) = online_core();
        core.db()
            .mira_hold_unsent("t1", "older", "en", &[], signal(), "2026-11-17T09:00:00Z")
            .unwrap();
        core.db()
            .mira_hold_unsent(
                UNSENT_NO_THREAD,
                "newer",
                "en",
                &[],
                signal(),
                "2026-11-17T10:00:00.5Z",
            )
            .unwrap();
        core.wellness().mira_thread().unwrap();
        assert_eq!(
            core.wellness()
                .mira_unsent(Some("t1"))
                .unwrap()
                .unwrap()
                .text,
            "newer"
        );
        assert!(
            core.wellness()
                .mira_unsent(Some(UNSENT_NO_THREAD))
                .unwrap()
                .is_none()
        );

        // And the other way round: the thread's own newer hold stays.
        core.db()
            .mira_hold_unsent(
                UNSENT_NO_THREAD,
                "old orphan",
                "en",
                &[],
                signal(),
                "2026-11-17T08:00:00Z",
            )
            .unwrap();
        core.wellness().mira_thread().unwrap();
        assert_eq!(
            core.wellness()
                .mira_unsent(Some("t1"))
                .unwrap()
                .unwrap()
                .text,
            "newer"
        );
        assert!(
            core.wellness()
                .mira_unsent(Some(UNSENT_NO_THREAD))
                .unwrap()
                .is_none()
        );
    }

    #[test]
    fn a_retry_with_no_thread_finds_one_then_sends_once() {
        let (core, mira) = online_core();
        mira.lock().unwrap().2 = false;
        core.wellness()
            .mira_hold_unsent(UNSENT_NO_THREAD, "crisis words", "en", &[], signal())
            .unwrap();
        // Still offline: the retry fails and the hold stays, unadopted.
        assert!(matches!(
            core.wellness()
                .mira_retry_unsent(UNSENT_NO_THREAD, false, &mut |_| true),
            Err(CoreError::Offline)
        ));
        assert!(
            core.wellness()
                .mira_unsent(Some(UNSENT_NO_THREAD))
                .unwrap()
                .is_some()
        );
        // Back online: the thread is named, the hold moves, the turn goes
        // once and the hold clears.
        mira.lock().unwrap().2 = true;
        let did = core
            .wellness()
            .mira_retry_unsent(UNSENT_NO_THREAD, false, &mut |_| true)
            .unwrap();
        assert_eq!(did, MiraRetry::Sent);
        assert_eq!(mira.lock().unwrap().1, 1);
        assert!(core.wellness().mira_unsent(None).unwrap().is_none());
    }

    #[test]
    #[ignore = "needs Wellness's disposable PostgreSQL/PostgREST harness"]
    fn live_mira_inbox_preview_paging() {
        let base = std::env::var("DUTIVA_LIVE_MIRA_BASE").unwrap();
        let email = std::env::var("DUTIVA_LIVE_MIRA_EMAIL").unwrap();
        let target_thread = std::env::var("DUTIVA_LIVE_MIRA_TARGET_THREAD").unwrap();
        let target_at = std::env::var("DUTIVA_LIVE_MIRA_TARGET_AT").unwrap();
        let dir = std::env::temp_dir().join(format!(
            "dutiva-live-mira-inbox-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir(&dir).unwrap();
        let core = crate::api::Core::open_wellness(
            &dir.join("core.db"),
            &[7u8; 32],
            &base,
            "anon-test-key",
        )
        .unwrap();
        core.verify_code(&email, "123456").unwrap();
        let inbox = core.wellness().mira_threads().unwrap();
        let target = inbox
            .iter()
            .find(|thread| thread.id == target_thread)
            .unwrap();
        assert_eq!(
            OffsetDateTime::parse(&target.last_at, &Rfc3339).unwrap(),
            OffsetDateTime::parse(&target_at, &Rfc3339).unwrap()
        );
        println!(
            "mira_inbox_preview_probe: {}",
            json!({
                "thread_count": inbox.len(),
                "target_thread_present": true,
                "target_last_at": target.last_at.as_str(),
                "target_preview": target.preview.as_deref(),
                "target_preview_role": target.preview_role.as_deref(),
            })
        );
        drop(core);
        std::fs::remove_dir_all(dir).unwrap();
    }
}

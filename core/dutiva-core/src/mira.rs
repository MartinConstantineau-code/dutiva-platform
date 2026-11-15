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
//! Online only: the conversation lives on the server.

use serde::Deserialize;
use serde_json::{Value, json};

use crate::api::Core;
use crate::error::{CoreError, Result};

/// The longest message the member can send (the web's composer limit).
pub const MAX_MESSAGE: usize = 4000;
/// Photos one turn can carry (the web's).
pub const MAX_PHOTOS: usize = 3;
/// The longest title a conversation can have.
pub const MAX_TITLE: usize = 80;
/// Messages loaded per page, as the web does.
pub(crate) const PAGE: u32 = 50;

/// One conversation, for the list of them.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MiraThreadSummary {
    /// The server's id.
    pub id: String,
    /// Its title, when it has one of its own (not the default).
    pub title: Option<String>,
    /// Its newest message as plain text, at most about 60 characters.
    pub preview: Option<String>,
    /// Who wrote that message (`member` or `mira`).
    pub preview_role: Option<String>,
    /// That message carried a photo.
    pub has_photo: bool,
    /// When it was last active (RFC 3339).
    pub last_at: String,
}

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

/// One message in the conversation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MiraMessage {
    /// The server's id.
    pub id: String,
    /// `member` or `mira`.
    pub role: String,
    /// The words, as stored (Mira's are the guarded, final text).
    pub content: String,
    /// RFC 3339.
    pub created_at: String,
    /// What Mira proposed in this reply, with the member's answer.
    pub proposals: Vec<MiraProposal>,
    /// Photos the member's message carried (the server keeps the count,
    /// never the photos).
    pub image_count: u32,
    /// The knowledge a knowledge-backed reply named at its end — only a
    /// `mira` message carries them, whatever a member's `meta` holds.
    pub sources: Vec<MiraSource>,
}

/// One knowledge entry a reply cited (`meta.sources`): what the reply
/// drew on, so the member can read it too. A member read opens the
/// library, a topic its Knowledge Centre page, and a corpus source the
/// original it names.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct MiraSource {
    /// The read's, chunk's or topic page's slug.
    pub slug: String,
    /// Its title, shown to the member.
    pub title: String,
    /// `member`, `corpus` or `topic` — anything else is dropped.
    pub kind: String,
    /// Who published it (corpus sources); the wire's `sourceLabel`.
    #[serde(default, rename = "sourceLabel")]
    pub source_label: Option<String>,
    /// Where the original lives (corpus sources); `sourceUrl`.
    #[serde(default, rename = "sourceUrl")]
    pub source_url: Option<String>,
}

/// Something Mira proposed. Only `memory` proposals can be kept natively
/// for now; the others wait for their screens.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct MiraProposal {
    /// Its place in the reply's list, for keeping or declining it.
    #[serde(skip)]
    pub index: u32,
    /// `memory`, `guide_line`, `exercise`, `screening` or `path`.
    pub kind: String,
    /// The proposed words (a memory or a guide line).
    #[serde(default)]
    pub content: Option<String>,
    /// For a guide line: the section (`s1`..`s9`, never `s6`).
    #[serde(default, rename = "guideSection")]
    pub guide_section: Option<String>,
    /// For a guide line: its kind (`sign`, `move`, `reason`, `note`).
    #[serde(default, rename = "guideKind")]
    pub guide_kind: Option<String>,
    /// For an exercise: its slug in the catalogue.
    #[serde(default, rename = "exerciseSlug")]
    pub exercise_slug: Option<String>,
    /// For a path: its slug in the catalogue.
    #[serde(default, rename = "pathSlug")]
    pub path_slug: Option<String>,
    /// `pending`, `accepted` or `declined`.
    #[serde(default = "pending")]
    pub status: String,
    /// For a kept memory: `account` or `device`.
    #[serde(default)]
    pub scope: Option<String>,
}

fn pending() -> String {
    "pending".into()
}

/// A page of the conversation, oldest first.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MiraPage {
    /// The messages, oldest first.
    pub messages: Vec<MiraMessage>,
    /// Earlier messages exist: ask again with `before` = the first one's time.
    pub has_more: bool,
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
        /// ([ADR-0004](../../../docs/adr/0004-voice-sources.md),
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
        .map(|list| {
            list.iter()
                .filter_map(|s| serde_json::from_value::<MiraSource>(s.clone()).ok())
                .filter(|s| {
                    matches!(s.kind.as_str(), "member" | "corpus" | "topic")
                        && !s.slug.is_empty()
                        && !s.title.is_empty()
                })
                .collect()
        })
        .unwrap_or_default()
}

/// The proposals in a message's `meta`, numbered.
fn proposals_of(meta: &Value) -> Vec<MiraProposal> {
    meta.get("proposals")
        .and_then(Value::as_array)
        .map(|list| {
            list.iter()
                .enumerate()
                .filter_map(|(i, p)| {
                    let mut p: MiraProposal = serde_json::from_value(p.clone()).ok()?;
                    p.index = u32::try_from(i).ok()?;
                    Some(p)
                })
                .collect()
        })
        .unwrap_or_default()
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
            tools: v["tools"]
                .as_array()
                .map(|t| {
                    t.iter()
                        .filter_map(|x| x.as_str().map(str::to_owned))
                        .collect()
                })
                .unwrap_or_default(),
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

impl Core {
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
    pub fn mira_greeting(&self, lang: &str) -> Result<Option<String>> {
        self.wellness_only()?;
        let lang = check_lang(lang)?;
        let text = self.online(|t| self.remote.mira_greeting(t, lang))?;
        let text = text.trim();
        Ok((!text.is_empty()).then(|| text.to_owned()))
    }

    /// The member's conversation with Mira: the newest one, or a new one.
    ///
    /// # Errors
    /// [`CoreError::SignedOut`], [`CoreError::Offline`],
    /// [`CoreError::Server`]; [`CoreError::InvalidMessage`] for a product
    /// without Mira.
    pub fn mira_thread(&self) -> Result<String> {
        self.wellness_only()?;
        self.online(|t| self.remote.mira_thread(t))
    }

    /// The member's conversations, most recently active first, each with a
    /// preview of its newest message.
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub fn mira_threads(&self) -> Result<Vec<MiraThreadSummary>> {
        self.wellness_only()?;
        let threads = self.online(|t| {
            self.remote.get_rows(
                t,
                "/rest/v1/portal_chat_threads?select=id,title,created_at&order=created_at.desc",
            )
        })?;
        let ids: Vec<&str> = threads
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|t| t["id"].as_str())
            .collect();
        if ids.is_empty() {
            return Ok(Vec::new());
        }
        let messages =
            self.online(|t| {
                self.remote.get_rows(
                t,
                &format!(
                    "/rest/v1/portal_chat_messages?select=thread_id,role,content,meta,created_at\
                     &thread_id=in.({})&order=created_at.desc&limit=400",
                    ids.iter().filter_map(|i| plain_id(i).ok()).collect::<Vec<_>>().join(",")
                ),
            )
            })?;
        Ok(summaries(&threads, &messages))
    }

    /// A new conversation, keeping the others; the newest is reused while it
    /// is still empty. Its id.
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub fn mira_new_thread(&self) -> Result<String> {
        self.wellness_only()?;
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
    pub fn delete_mira_thread(&self, thread_id: &str) -> Result<()> {
        self.wellness_only()?;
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
    pub fn mira_take_back(&self, thread_id: &str, message_id: &str) -> Result<String> {
        self.wellness_only()?;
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
    pub fn mira_feedback(&self, message_id: &str, signal: &str) -> Result<()> {
        self.wellness_only()?;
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
    pub fn mira_feedback_for(&self, message_ids: &[String]) -> Result<Vec<(String, String)>> {
        self.wellness_only()?;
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
    /// those before `before` (a message's `created_at`).
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub fn mira_messages(&self, thread_id: &str, before: Option<&str>) -> Result<MiraPage> {
        self.wellness_only()?;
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
    pub fn mira_send(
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
    pub fn mira_send_with_photos(
        &self,
        thread_id: &str,
        message: &str,
        lang: &str,
        photos: &[Vec<u8>],
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<bool> {
        self.wellness_only()?;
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
    pub fn rename_mira_thread(&self, thread_id: &str, title: &str) -> Result<()> {
        self.wellness_only()?;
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
    pub fn keep_mira_proposal(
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
    pub fn keep_mira_guide_line(&self, message_id: &str, index: u32, body: &str) -> Result<String> {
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
    pub fn keep_mira_exercise(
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
    pub fn keep_mira_path(&self, message_id: &str, index: u32) -> Result<String> {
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
    pub fn decline_mira_proposal(&self, message_id: &str, index: u32) -> Result<()> {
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
}

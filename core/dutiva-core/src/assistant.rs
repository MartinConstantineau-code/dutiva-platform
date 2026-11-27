//! One assistant on this device, for every product
//! ([ADR-0018](../../../docs/adr/0018-one-ai-pattern.md), amended
//! 2026-11-22): Wellness's Mira and Invest's Tally work the same way.
//!
//! **Where the assistant thinks** is this device's choice
//! ([`Core::assistant_brain`], one of [`BRAINS`]), never synced:
//! - `dutiva` (the default): the product's server (`mira.rs`, `tally.rs`);
//! - `device`: a model on this phone, computer or browser. The engines are
//!   the app's platform plugin (`dutiva_device_ai`): the core builds the
//!   turn ([`Core::assistant_turn`]), the app hands it to the engine, which
//!   streams its words to the screen, and the core files the whole reply
//!   ([`Core::assistant_answer`]). No server runs on the device;
//! - `own`: the person's own model, which the core calls itself
//!   ([`Core::call_own`]): a server on their device or network (`http`
//!   only at a private address, an optional token), or a cloud provider at
//!   an `https` address with **their own key** ([`chat_base`]). The key is
//!   kept in this vault's meta, never synced or shown again, sent only to
//!   that address, and forgotten when the address changes.
//!
//! **Safety first.** Building a turn runs the crisis rule over the
//! person's words and the thread's recent turns before anything else. A
//! crisis turn reaches no model: the product's fixed safety reply (Mira's)
//! is filed and shown with the crisis card, or, for a product without one
//! (Tally's), nothing is kept and the app shows the card.
//!
//! **Kept here only.** A `device` or `own` conversation lives in this
//! vault (`assistant_threads`, `assistant_messages`; migration 22), never
//! on the product's server or the person's other devices. The export
//! carries it; sign-out and erase wipe it. New threads' ids start with
//! [`LOCAL_PREFIX`].
//!
//! **A local model proposes; the person decides.** A reply may carry
//! proposals in the product's grammar ([`lift_proposals`] for Tally's
//! `REMEMBER:` / `WATCH:`); each stays open until the person keeps or
//! dismisses it ([`Core::settle_assistant_proposal`]). Mira's grammar has
//! none yet.
//!
//! Each product supplies only what is its own ([`Persona`]): its rules and
//! context, its fixed safety reply and its proposal grammar.

use std::time::Duration;

use rusqlite::{OptionalExtension, params};
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::error::{CoreError, Result};
use crate::http::{Client, Method, Request};
pub use crate::model_api::{chat_base, private_endpoint};
use crate::model_api::{model_names, read_stream, strip_thinking, turn_signal};
use crate::safety::CrisisSignal;
use crate::store::Store;

/// Where an assistant may think.
pub const BRAINS: &[&str] = &["dutiva", "device", "own"];

/// Where a person's own model usually listens: Ollama, then LM Studio,
/// then the common llama.cpp / vLLM / Jan port. "Find it for me" tries
/// these.
pub const OWN_MODEL_SUGGESTIONS: [&str; 4] = [
    "http://localhost:11434",
    "http://localhost:1234",
    "http://localhost:8080",
    "http://localhost:1337",
];

/// A conversation kept on this device: a new one's id starts with this.
pub const LOCAL_PREFIX: &str = "local-";

const BRAIN_KEY: &str = "assistant_brain";
const URL_KEY: &str = "own_model_url";
const MODEL_KEY: &str = "own_model_name";
const KEY_KEY: &str = "own_model_key";

/// How long the person's own model may take (a laptop's CPU is slow).
const ANSWER_TIMEOUT: Duration = Duration::from_secs(180);
/// How long listing its models may take.
const PROBE_TIMEOUT: Duration = Duration::from_secs(8);
/// The longest reply kept.
const REPLY_MAX: usize = 12_000;
/// The longest message taken.
const MESSAGE_MAX: usize = 8000;
/// The most proposals kept from one reply.
const PROPOSALS_MAX: usize = 2;
/// The longest proposed fact kept.
const PROPOSAL_TEXT_MAX: usize = 300;
/// A thread's title, from its first words.
const TITLE_MAX: usize = 60;

/// The person's own model, as kept (the key never leaves the vault
/// through this view).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OwnModel {
    /// The `OpenAI`-style base address, e.g. `http://localhost:11434/v1`
    /// or `https://openrouter.ai/api/v1`.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key (or a private server's token) is kept for it.
    pub has_key: bool,
    /// A cloud provider (a public `https` address): what the person types
    /// goes to it, under its terms.
    pub cloud: bool,
}

/// One line of a turn: `system`, `user` or `assistant`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A turn built for a model on this device (or the person's own).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AssistantTurn {
    /// `turn` (run the model on [`lines`](Self::lines), then
    /// [`Core::assistant_answer`]) or `crisis` (no model runs: show the
    /// crisis card, and [`safety_reply`](Self::safety_reply) when there
    /// is one).
    pub kind: String,
    /// A crisis turn about someone else being hurt: 911 first.
    pub others: bool,
    /// The thread the person's words were filed in; none for a crisis
    /// turn of a product without a fixed reply (nothing is kept).
    pub thread_id: Option<String>,
    /// The person's words as filed.
    pub message_id: Option<String>,
    /// The fixed reply's id, filed with a crisis turn.
    pub reply_id: Option<String>,
    /// The assistant's rules and context first, then the conversation's
    /// last turns, then the person's words. Empty for a crisis turn.
    pub lines: Vec<ChatLine>,
    /// The product's fixed safety reply to a crisis turn, as filed.
    pub safety_reply: Option<String>,
}

/// A reply as filed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AssistantReply {
    /// Its thread.
    pub thread_id: String,
    /// The reply's id.
    pub message_id: String,
    /// The reply as kept: a reasoning model's working dropped, its
    /// proposal lines lifted out.
    pub text: String,
    /// What it proposed, each open.
    pub proposals: Vec<LocalProposal>,
}

/// What a streamed turn with the person's own model reports
/// ([`Core::assistant_own_send`]), in order.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AssistantEvent {
    /// The turn as built: the person's words filed (or a crisis turn,
    /// which ends here).
    Turn(AssistantTurn),
    /// More of the reply, as the model writes it.
    Piece(String),
    /// The whole reply, as filed.
    Done(AssistantReply),
}

/// Something a local model proposed with a reply: it applies only on the
/// person's say.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalProposal {
    /// The reply it came with.
    pub message_id: String,
    /// Its place among that reply's proposals.
    pub index: u32,
    /// `memory` (a fact to keep) or `watch` (a symbol to watch).
    pub kind: String,
    /// The fact, or the symbol.
    pub value: String,
    /// `open`, `kept` or `dismissed`.
    pub state: String,
}

/// A reply with its proposals lifted out: the words left, and
/// `(kind, value)` pairs.
pub type Lifted = (String, Vec<(String, String)>);

/// What a product supplies to the one assistant: everything else is
/// shared.
pub(crate) struct Persona {
    /// The product's domain (`Remote::domain`), also the domain of a
    /// memory kept from a proposal.
    pub domain: &'static str,
    /// Earlier turns the model sees.
    pub history: usize,
    /// The sampling temperature asked of the person's own model.
    pub temperature: f64,
    /// The assistant's rules, then what it may know, in `lang`.
    pub system: fn(&Core, &str) -> String,
    /// The fixed reply to a crisis turn, filed and shown with the card;
    /// `None`: nothing is kept and the app shows the card alone.
    pub safety_reply: fn(&str, CrisisSignal) -> Option<String>,
    /// Lifts the proposals out of a reply: the reply without them, and
    /// `(kind, value)` pairs.
    pub grammar: fn(&str) -> Lifted,
}

/// A grammar with no proposals: the reply as it is.
#[cfg(feature = "mira")]
pub(crate) fn no_proposals(reply: &str) -> Lifted {
    (reply.trim().to_owned(), Vec::new())
}

/// Tally's grammar: lifts a reply's proposal lines (`REMEMBER:`/
/// `RETENIR:`, `WATCH:`/`SUIVRE:`) out of it, keeping up to two, each
/// checked (a fact of a sentence, a symbol as the watchlist takes it).
#[must_use]
pub fn lift_proposals(reply: &str) -> Lifted {
    let mut kept = Vec::new();
    let mut found = Vec::new();
    for line in reply.lines() {
        let bare = line
            .trim()
            .trim_start_matches(['-', '*', ' '])
            .trim_matches('*');
        let Some((tag, rest)) = bare.split_once(':') else {
            kept.push(line);
            continue;
        };
        let kind = match tag.trim().to_ascii_uppercase().as_str() {
            "REMEMBER" | "RETENIR" => "memory",
            "WATCH" | "SUIVRE" => "watch",
            _ => {
                kept.push(line);
                continue;
            }
        };
        let value = rest.trim().trim_matches(['*', '"', '`']).trim();
        let ok = match kind {
            "memory" => !value.is_empty() && value.chars().count() <= PROPOSAL_TEXT_MAX,
            _ => {
                !value.is_empty()
                    && value.len() <= 20
                    && value
                        .chars()
                        .all(|c| c.is_ascii_alphanumeric() || ".-^=:/".contains(c))
            }
        };
        if ok && found.len() < PROPOSALS_MAX {
            let value = if kind == "watch" {
                value.to_ascii_uppercase()
            } else {
                value.to_owned()
            };
            found.push((kind.to_owned(), value));
        }
    }
    (kept.join("\n").trim().to_owned(), found)
}

/// Whether a thread is one kept on this device (Tally lists them beside
/// the server's; Mira's are all one or the other).
#[must_use]
pub fn is_local_thread(id: &str) -> bool {
    id.starts_with(LOCAL_PREFIX)
}

fn local_id() -> String {
    format!("{LOCAL_PREFIX}{}", Uuid::new_v4())
}

fn checked_text(text: &str) -> Result<&str> {
    let text = text.trim();
    if text.is_empty() {
        return Err(CoreError::Rejected("empty_message".into()));
    }
    if text.chars().count() > MESSAGE_MAX {
        return Err(CoreError::Rejected("message_too_long".into()));
    }
    Ok(text)
}

fn check_lang(lang: &str) -> Result<&'static str> {
    match lang {
        "en" => Ok("en"),
        "fr" => Ok("fr"),
        _ => Err(CoreError::InvalidMessage),
    }
}

/// A thread as kept.
#[derive(Debug, Clone)]
pub(crate) struct ThreadRow {
    pub id: String,
    pub title: Option<String>,
    pub updated_at: String,
}

/// A message as kept.
#[derive(Debug, Clone)]
pub(crate) struct MessageRow {
    pub id: String,
    /// `user` or `assistant`.
    pub role: String,
    pub content: String,
    pub created_at: String,
    pub crisis: bool,
}

fn proposals_of(message_id: &str, raw: &str) -> Vec<LocalProposal> {
    let list: Vec<Value> = serde_json::from_str(raw).unwrap_or_default();
    list.iter()
        .enumerate()
        .map(|(i, p)| LocalProposal {
            message_id: message_id.to_owned(),
            index: u32::try_from(i).unwrap_or(u32::MAX),
            kind: p["kind"].as_str().unwrap_or_default().to_owned(),
            value: p["value"].as_str().unwrap_or_default().to_owned(),
            state: p["state"].as_str().unwrap_or("open").to_owned(),
        })
        .collect()
}

impl Store {
    pub(crate) fn assistant_threads(&self) -> Result<Vec<ThreadRow>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, title, updated_at FROM assistant_threads ORDER BY updated_at DESC",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok(ThreadRow {
                id: r.get(0)?,
                title: r.get(1)?,
                updated_at: r.get(2)?,
            })
        })?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }

    pub(crate) fn assistant_thread_exists(&self, id: &str) -> Result<bool> {
        Ok(self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM assistant_threads WHERE id = ?1)",
            [id],
            |r| r.get(0),
        )?)
    }

    pub(crate) fn assistant_new_thread(&self, title: Option<&str>) -> Result<String> {
        let id = local_id();
        let now = now_rfc3339();
        self.conn.execute(
            "INSERT INTO assistant_threads (id, title, created_at, updated_at) VALUES (?1, ?2, ?3, ?3)",
            params![id, title, now],
        )?;
        Ok(id)
    }

    #[cfg(feature = "mira")]
    pub(crate) fn assistant_newest_thread(&self) -> Result<Option<String>> {
        Ok(self
            .conn
            .query_row(
                "SELECT id FROM assistant_threads ORDER BY updated_at DESC LIMIT 1",
                [],
                |r| r.get(0),
            )
            .optional()?)
    }

    /// A thread's messages, oldest first.
    pub(crate) fn assistant_messages(&self, thread: &str) -> Result<Vec<MessageRow>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, role, content, created_at, crisis FROM assistant_messages
             WHERE thread_id = ?1 ORDER BY created_at, rowid",
        )?;
        let rows = stmt.query_map([thread], |r| {
            Ok(MessageRow {
                id: r.get(0)?,
                role: r.get(1)?,
                content: r.get(2)?,
                created_at: r.get(3)?,
                crisis: r.get(4)?,
            })
        })?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }

    /// The newest message of a thread: `(content, role)`.
    #[cfg(feature = "mira")]
    pub(crate) fn assistant_last(&self, thread: &str) -> Result<Option<(String, String)>> {
        Ok(self
            .conn
            .query_row(
                "SELECT content, role FROM assistant_messages WHERE thread_id = ?1
                 ORDER BY created_at DESC, rowid DESC LIMIT 1",
                [thread],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?)
    }

    fn assistant_add(
        &self,
        thread: &str,
        role: &str,
        content: &str,
        crisis: bool,
        proposals: Option<&str>,
    ) -> Result<String> {
        let id = Uuid::new_v4().to_string();
        let now = now_rfc3339();
        self.conn.execute(
            "INSERT INTO assistant_messages (id, thread_id, role, content, created_at, crisis, proposals)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![id, thread, role, content, now, crisis, proposals],
        )?;
        self.conn.execute(
            "UPDATE assistant_threads SET updated_at = ?2 WHERE id = ?1",
            params![thread, now],
        )?;
        Ok(id)
    }

    #[cfg(feature = "mira")]
    pub(crate) fn assistant_rename(&self, id: &str, title: Option<&str>) -> Result<()> {
        self.conn.execute(
            "UPDATE assistant_threads SET title = ?2 WHERE id = ?1",
            params![id, title],
        )?;
        Ok(())
    }

    pub(crate) fn assistant_delete_thread(&self, id: &str) -> Result<()> {
        self.conn
            .execute("DELETE FROM assistant_messages WHERE thread_id = ?1", [id])?;
        self.conn
            .execute("DELETE FROM assistant_threads WHERE id = ?1", [id])?;
        Ok(())
    }

    /// Takes back one of the person's messages and everything after it in
    /// its thread; returns its words.
    pub(crate) fn assistant_take_back(&self, thread: &str, message: &str) -> Result<String> {
        let (words, at, row): (String, String, i64) = self
            .conn
            .query_row(
                "SELECT content, created_at, rowid FROM assistant_messages
                 WHERE id = ?1 AND thread_id = ?2 AND role = 'user'",
                params![message, thread],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?
            .ok_or(CoreError::InvalidMessage)?;
        self.conn.execute(
            "DELETE FROM assistant_messages WHERE thread_id = ?1
               AND (created_at > ?2 OR (created_at = ?2 AND rowid >= ?3))",
            params![thread, at, row],
        )?;
        Ok(words)
    }

    #[cfg(feature = "mira")]
    pub(crate) fn assistant_set_signal(&self, message: &str, signal: Option<&str>) -> Result<()> {
        self.conn.execute(
            "UPDATE assistant_messages SET signal = ?2 WHERE id = ?1 AND role = 'assistant'",
            params![message, signal],
        )?;
        Ok(())
    }

    #[cfg(feature = "mira")]
    pub(crate) fn assistant_signals(&self, ids: &[String]) -> Result<Vec<(String, String)>> {
        let mut out = Vec::new();
        for id in ids {
            if let Some(s) = self
                .conn
                .query_row(
                    "SELECT signal FROM assistant_messages WHERE id = ?1 AND signal IS NOT NULL",
                    [id],
                    |r| r.get::<_, String>(0),
                )
                .optional()?
            {
                out.push((id.clone(), s));
            }
        }
        Ok(out)
    }

    /// Forgets every conversation kept on this device.
    pub(crate) fn assistant_forget_all(&self) -> Result<()> {
        self.conn
            .execute_batch("DELETE FROM assistant_messages; DELETE FROM assistant_threads;")?;
        Ok(())
    }

    fn assistant_proposals(&self, thread: &str) -> Result<Vec<LocalProposal>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, proposals FROM assistant_messages
             WHERE thread_id = ?1 AND proposals IS NOT NULL ORDER BY created_at, rowid",
        )?;
        let rows = stmt.query_map([thread], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
        })?;
        let mut out = Vec::new();
        for row in rows {
            let (id, raw) = row?;
            out.extend(proposals_of(&id, &raw));
        }
        Ok(out)
    }

    fn proposal_list(&self, message: &str) -> Result<Vec<Value>> {
        let raw: Option<String> = self
            .conn
            .query_row(
                "SELECT proposals FROM assistant_messages WHERE id = ?1",
                [message],
                |r| r.get(0),
            )
            .optional()?
            .flatten();
        Ok(raw
            .and_then(|r| serde_json::from_str(&r).ok())
            .unwrap_or_default())
    }

    fn set_proposal_list(&self, message: &str, list: Vec<Value>) -> Result<()> {
        self.conn.execute(
            "UPDATE assistant_messages SET proposals = ?2 WHERE id = ?1",
            params![message, Value::Array(list).to_string()],
        )?;
        Ok(())
    }

    /// Sets one open proposal's state; returns it as it was.
    fn settle_proposal(&self, message: &str, index: u32, state: &str) -> Result<LocalProposal> {
        let mut list = self.proposal_list(message)?;
        let i = usize::try_from(index).unwrap_or(usize::MAX);
        let Some(p) = list.get_mut(i) else {
            return Err(CoreError::Rejected("proposal_not_found".into()));
        };
        let was = LocalProposal {
            message_id: message.to_owned(),
            index,
            kind: p["kind"].as_str().unwrap_or_default().to_owned(),
            value: p["value"].as_str().unwrap_or_default().to_owned(),
            state: p["state"].as_str().unwrap_or("open").to_owned(),
        };
        if was.state != "open" {
            return Err(CoreError::Rejected("proposal_settled".into()));
        }
        p["state"] = json!(state);
        self.set_proposal_list(message, list)?;
        Ok(was)
    }

    #[cfg(feature = "memory")]
    fn reopen_proposal(&self, message: &str, index: u32) -> Result<()> {
        let mut list = self.proposal_list(message)?;
        if let Some(p) = list.get_mut(usize::try_from(index).unwrap_or(usize::MAX)) {
            p["state"] = json!("open");
        }
        self.set_proposal_list(message, list)
    }

    /// Every conversation kept on this device, for the export: threads
    /// with their messages, oldest message first (Invest's; Wellness's
    /// export reads the tables whole).
    #[cfg(all(feature = "tally", feature = "journal"))]
    pub(crate) fn assistant_export(&self) -> Result<Value> {
        let threads = self.assistant_threads()?;
        let mut out = Vec::with_capacity(threads.len());
        for t in threads {
            let messages: Vec<Value> = self
                .assistant_messages(&t.id)?
                .into_iter()
                .map(
                    |m| json!({ "role": m.role, "content": m.content, "created_at": m.created_at }),
                )
                .collect();
            out.push(json!({
                "id": t.id, "title": t.title, "updated_at": t.updated_at, "messages": messages,
            }));
        }
        Ok(Value::Array(out))
    }
}

impl Core {
    /// The product's assistant.
    pub(crate) fn persona(&self) -> Result<&'static Persona> {
        let p: &'static Persona = match self.remote.domain() {
            #[cfg(feature = "mira")]
            "wellness" => &crate::mira::MIRA,
            #[cfg(feature = "tally")]
            "invest" => &crate::tally::TALLY,
            _ => return Err(CoreError::InvalidMessage),
        };
        debug_assert_eq!(p.domain, self.remote.domain());
        Ok(p)
    }

    /// Where the assistant thinks on this device: `dutiva` (the default),
    /// `device` or `own`.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a product without an assistant;
    /// a vault read.
    pub fn assistant_brain(&self) -> Result<String> {
        self.persona()?;
        let kept = self.db().meta_get(BRAIN_KEY)?;
        Ok(kept
            .filter(|b| matches!(b.as_str(), "device" | "own"))
            .unwrap_or_else(|| "dutiva".to_owned()))
    }

    /// Whether the assistant thinks on this device or the person's own
    /// model now: its conversations are the ones kept here.
    pub(crate) fn thinks_here(&self) -> bool {
        self.assistant_brain().is_ok_and(|b| b != "dutiva")
    }

    /// Chooses where the assistant thinks: one of [`BRAINS`]. `own` needs
    /// the person's model kept first ([`Core::set_own_model`]). Whether a
    /// device has a model is the app's to know (its engines).
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `unknown_brain`, or `no_own_model` for
    /// `own` without one; a vault write.
    pub fn set_assistant_brain(&self, brain: &str) -> Result<()> {
        self.persona()?;
        if !BRAINS.contains(&brain) {
            return Err(CoreError::Rejected("unknown_brain".into()));
        }
        if brain == "own" && self.own_model()?.is_none() {
            return Err(CoreError::Rejected("no_own_model".into()));
        }
        self.db()
            .meta_set(BRAIN_KEY, (brain != "dutiva").then_some(brain))
    }

    /// The person's own model, if one is kept.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a product without an assistant;
    /// a vault read.
    pub fn own_model(&self) -> Result<Option<OwnModel>> {
        self.persona()?;
        let db = self.db();
        let (Some(url), Some(model)) = (db.meta_get(URL_KEY)?, db.meta_get(MODEL_KEY)?) else {
            return Ok(None);
        };
        let cloud = chat_base(&url).is_ok_and(|(_, c)| c);
        Ok(Some(OwnModel {
            url,
            model,
            has_key: db.meta_get(KEY_KEY)?.is_some_and(|k| !k.is_empty()),
            cloud,
        }))
    }

    /// Keeps the person's own model: its address ([`chat_base`]), its
    /// name, and their key or token (`Some("")` forgets it; `None` keeps
    /// the one kept for the same address). A new address forgets the old
    /// key.
    ///
    /// # Errors
    /// The address's refusals; [`CoreError::InvalidMessage`] for an empty
    /// or overlong model name; a vault write.
    pub fn set_own_model(&self, url: &str, model: &str, key: Option<String>) -> Result<()> {
        self.persona()?;
        let (base, _) = chat_base(url)?;
        let model = model.trim();
        if model.is_empty() || model.chars().count() > 200 {
            return Err(CoreError::InvalidMessage);
        }
        let db = self.db();
        let same = db.meta_get(URL_KEY)?.as_deref() == Some(base.as_str());
        match key {
            Some(k) => {
                let k = k.trim().to_owned();
                db.meta_set(KEY_KEY, (!k.is_empty()).then_some(k.as_str()))?;
            }
            None if !same => db.meta_set(KEY_KEY, None)?,
            None => {}
        }
        db.meta_set(URL_KEY, Some(&base))?;
        db.meta_set(MODEL_KEY, Some(model))
    }

    /// Forgets the person's own model and its key; the assistant goes back
    /// to the product's server if it was on it. The conversations kept
    /// here stay unless `forget_talks`.
    ///
    /// # Errors
    /// A vault write.
    pub fn clear_own_model(&self, forget_talks: bool) -> Result<()> {
        self.persona()?;
        let db = self.db();
        for k in [URL_KEY, MODEL_KEY, KEY_KEY] {
            db.meta_set(k, None)?;
        }
        if db.meta_get(BRAIN_KEY)?.as_deref() == Some("own") {
            db.meta_set(BRAIN_KEY, None)?;
        }
        if forget_talks {
            db.assistant_forget_all()?;
        }
        Ok(())
    }

    /// The models an address serves, sorted: the `OpenAI` listing
    /// (`{base}/models`), then, at a private address, Ollama's own
    /// (`/api/tags`). `key` is used as given (`None`: the one kept for
    /// that address).
    ///
    /// # Errors
    /// The address's refusals; `Rejected` `needs_key` when it refuses
    /// without one; [`CoreError::Offline`] when nothing answers.
    pub fn own_model_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>> {
        self.persona()?;
        let (base, cloud) = chat_base(url)?;
        let key = match key {
            Some(k) => Some(k),
            None => self.kept_key_for(&base)?,
        };
        let client = Client::new(PROBE_TIMEOUT);
        let get = |address: String| {
            let mut req = Request::new(Method::Get, address);
            if let Some(k) = key.as_deref().filter(|k| !k.is_empty()) {
                req = req.header("Authorization", format!("Bearer {k}"));
            }
            client.send(req).map_err(|()| CoreError::Offline)
        };
        let resp = get(format!("{base}/models"))?;
        match resp.status {
            401 | 403 => return Err(CoreError::Rejected("needs_key".into())),
            200..=299 => {
                let names = model_names(&resp.json_value());
                if !names.is_empty() || cloud {
                    return Ok(names);
                }
            }
            s if cloud => return Err(CoreError::Server(format!("own_http_{s}"))),
            _ => {}
        }
        // Ollama's own listing, at its origin.
        let origin = base
            .find("://")
            .and_then(|i| base[i + 3..].find('/').map(|j| &base[..i + 3 + j]))
            .unwrap_or(&base);
        let resp = get(format!("{origin}/api/tags"))?;
        match resp.status {
            401 | 403 => Err(CoreError::Rejected("needs_key".into())),
            200..=299 => Ok(model_names(&resp.json_value())),
            s => Err(CoreError::Server(format!("own_http_{s}"))),
        }
    }

    fn kept_key_for(&self, base: &str) -> Result<Option<String>> {
        let db = self.db();
        if db.meta_get(URL_KEY)?.as_deref() == Some(base) {
            db.meta_get(KEY_KEY)
        } else {
            Ok(None)
        }
    }

    /// Builds a turn for a model on this device or the person's own, in
    /// `thread_id` (a new conversation when none). The crisis rule runs
    /// first, over the words and the thread's recent turns: a crisis turn
    /// is `crisis` with no lines, and the product's fixed reply (when it
    /// has one) is filed with the words. Otherwise the person's words are
    /// filed, and the lines are the assistant's rules and context, the
    /// conversation's last turns, then the words; the app runs the model
    /// and files its reply ([`Core::assistant_answer`]), or takes the
    /// words back ([`Core::assistant_take_back`]) when it can't.
    ///
    /// # Errors
    /// `Rejected`: `empty_message`, `message_too_long`,
    /// `thread_not_found`, `dutiva_brain` (the assistant thinks on the
    /// product's server); [`CoreError::InvalidMessage`] for another
    /// language or a product without an assistant; a vault write.
    pub fn assistant_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<AssistantTurn> {
        let p = self.persona()?;
        let lang = check_lang(lang)?;
        let text = checked_text(text)?;
        if !self.thinks_here() {
            return Err(CoreError::Rejected("dutiva_brain".into()));
        }
        let history = match thread_id {
            Some(t) => {
                let db = self.db();
                if !db.assistant_thread_exists(t)? {
                    return Err(CoreError::Rejected("thread_not_found".into()));
                }
                db.assistant_messages(t)?
            }
            None => Vec::new(),
        };
        // The person's words, and any fixed reply already given: a thread
        // in crisis stays in crisis for the window.
        let recent: Vec<String> = history
            .iter()
            .filter(|m| m.role == "user" || m.crisis)
            .map(|m| m.content.clone())
            .collect();
        let signal = turn_signal(text, &recent);
        let title: String = text.chars().take(TITLE_MAX).collect();
        if signal.any() {
            let others = signal.others && !signal.self_harm;
            let Some(reply) = (p.safety_reply)(lang, signal) else {
                return Ok(AssistantTurn {
                    kind: "crisis".into(),
                    others,
                    thread_id: None,
                    message_id: None,
                    reply_id: None,
                    lines: Vec::new(),
                    safety_reply: None,
                });
            };
            let db = self.db();
            let thread = match thread_id {
                Some(t) => t.to_owned(),
                None => db.assistant_new_thread(Some(title.trim()))?,
            };
            let asked = db.assistant_add(&thread, "user", text, true, None)?;
            let answered = db.assistant_add(&thread, "assistant", &reply, true, None)?;
            return Ok(AssistantTurn {
                kind: "crisis".into(),
                others,
                thread_id: Some(thread),
                message_id: Some(asked),
                reply_id: Some(answered),
                lines: Vec::new(),
                safety_reply: Some(reply),
            });
        }
        // Built with no lock held: the context reads the vault itself.
        let mut lines = vec![ChatLine {
            role: "system".into(),
            content: (p.system)(self, lang),
        }];
        let skip = history.len().saturating_sub(p.history);
        for m in &history[skip..] {
            lines.push(ChatLine {
                role: m.role.clone(),
                content: m.content.clone(),
            });
        }
        lines.push(ChatLine {
            role: "user".into(),
            content: text.to_owned(),
        });
        let db = self.db();
        let thread = match thread_id {
            Some(t) => t.to_owned(),
            None => db.assistant_new_thread(Some(title.trim()))?,
        };
        let asked = db.assistant_add(&thread, "user", text, false, None)?;
        Ok(AssistantTurn {
            kind: "turn".into(),
            others: false,
            thread_id: Some(thread),
            message_id: Some(asked),
            reply_id: None,
            lines,
            safety_reply: None,
        })
    }

    /// Files a model's reply to the person's words `message_id` in
    /// `thread_id`, kept on this device only: a reasoning model's working
    /// dropped, its proposals lifted out (each open until the person says).
    /// An empty reply takes the words back.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found` for words not in that thread;
    /// [`CoreError::Server`] `local_empty` for an empty reply; a vault
    /// write.
    pub fn assistant_answer(
        &self,
        thread_id: &str,
        message_id: &str,
        reply: &str,
    ) -> Result<AssistantReply> {
        let p = self.persona()?;
        let db = self.db();
        let asked: bool = db.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM assistant_messages
               WHERE id = ?1 AND thread_id = ?2 AND role = 'user')",
            params![message_id, thread_id],
            |r| r.get(0),
        )?;
        if !asked {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        let reply: String = strip_thinking(reply).chars().take(REPLY_MAX).collect();
        let (text, found) = (p.grammar)(reply.trim());
        if text.is_empty() {
            let _ = db.assistant_take_back(thread_id, message_id);
            return Err(CoreError::Server("local_empty".into()));
        }
        let offered = (!found.is_empty()).then(|| {
            Value::Array(
                found
                    .iter()
                    .map(|(kind, value)| json!({ "kind": kind, "value": value, "state": "open" }))
                    .collect(),
            )
            .to_string()
        });
        let id = db.assistant_add(thread_id, "assistant", &text, false, offered.as_deref())?;
        let proposals = offered.map_or_else(Vec::new, |raw| proposals_of(&id, &raw));
        Ok(AssistantReply {
            thread_id: thread_id.to_owned(),
            message_id: id,
            text,
            proposals,
        })
    }

    /// Takes back the person's words `message_id` and everything after
    /// them (a model that could not answer, or the person's own say);
    /// returns the words, for the composer.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for words not in that thread; a vault
    /// write.
    pub fn assistant_take_back(&self, thread_id: &str, message_id: &str) -> Result<String> {
        self.persona()?;
        self.db().assistant_take_back(thread_id, message_id)
    }

    /// Forgets one conversation kept on this device.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found` for a thread not kept here; a vault
    /// write.
    pub fn forget_assistant_thread(&self, thread_id: &str) -> Result<()> {
        self.persona()?;
        let db = self.db();
        if !db.assistant_thread_exists(thread_id)? {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        db.assistant_delete_thread(thread_id)
    }

    /// What a local model proposed in one conversation, oldest first
    /// (none for a thread not kept here).
    ///
    /// # Errors
    /// A vault read.
    pub fn assistant_proposals(&self, thread_id: &str) -> Result<Vec<LocalProposal>> {
        self.persona()?;
        self.db().assistant_proposals(thread_id)
    }

    /// The person's say on one proposal. Keeping a fact writes it as a
    /// memory they keep now (confirmed, synced, readable by the assistant,
    /// its provenance the conversation). Keeping a symbol only marks it:
    /// the app adds it through the watchlist, whose server checks it.
    /// Dismissing applies nothing.
    ///
    /// # Errors
    /// `Rejected`: `proposal_not_found`, `proposal_settled`; a memory's
    /// own refusals; a vault write.
    pub fn settle_assistant_proposal(
        &self,
        message_id: &str,
        index: u32,
        keep: bool,
    ) -> Result<()> {
        let p = self.persona()?;
        let state = if keep { "kept" } else { "dismissed" };
        let was = self.db().settle_proposal(message_id, index, state)?;
        #[cfg(feature = "memory")]
        if keep && was.kind == "memory" {
            let provenance = json!([{ "kind": "assistant_local", "message_id": message_id }]);
            if let Err(e) = self
                .db()
                .keep_proposed_memory(p.domain, &was.value, false, &provenance)
            {
                // Nothing kept: the proposal stays open.
                let _ = self.db().reopen_proposal(message_id, index);
                return Err(e);
            }
        }
        #[cfg(not(feature = "memory"))]
        let _ = (was, p);
        Ok(())
    }

    /// A one-off ask of the assistant that isn't a turn of a conversation
    /// (Mira's `greeting` on Today, her Sunday `letter` on `today`), for a
    /// model on this device: its lines, or none when there is nothing to
    /// ask (no letter due, or a week with nothing she may read).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown ask, language or day,
    /// or a product whose assistant has no such ask; a vault read.
    pub fn assistant_ask(&self, kind: &str, lang: &str, today: &str) -> Result<Vec<ChatLine>> {
        let p = self.persona()?;
        let lang = check_lang(lang)?;
        let ask = self.one_off_ask(kind, lang, today)?;
        Ok(match ask {
            Some(ask) => vec![
                ChatLine {
                    role: "system".into(),
                    content: (p.system)(self, lang),
                },
                ChatLine {
                    role: "user".into(),
                    content: ask,
                },
            ],
            None => Vec::new(),
        })
    }

    /// Files what a model on this device answered to [`Core::assistant_ask`]:
    /// a greeting comes back as one short line (`None` when empty); a
    /// letter is kept as this week's and comes back.
    ///
    /// # Errors
    /// As [`Core::assistant_ask`]; a vault write.
    pub fn assistant_asked(
        &self,
        kind: &str,
        lang: &str,
        today: &str,
        reply: &str,
    ) -> Result<Option<String>> {
        self.persona()?;
        let lang = check_lang(lang)?;
        let reply = strip_thinking(reply);
        let reply = reply.trim();
        if reply.is_empty() {
            return Ok(None);
        }
        match kind {
            #[cfg(feature = "mira")]
            "greeting" if self.remote.domain() == "wellness" => {
                Ok(Some(reply.chars().take(280).collect()))
            }
            #[cfg(feature = "journal")]
            "letter" if self.remote.domain() == "wellness" => {
                self.keep_local_letter(today, lang, reply)
            }
            _ => {
                let _ = (lang, today);
                Err(CoreError::InvalidMessage)
            }
        }
    }

    /// The words of a one-off ask, per product.
    fn one_off_ask(&self, kind: &str, lang: &str, today: &str) -> Result<Option<String>> {
        match kind {
            #[cfg(feature = "mira")]
            "greeting" if self.remote.domain() == "wellness" => {
                Ok(Some(crate::mira::greeting_ask(lang).to_owned()))
            }
            #[cfg(feature = "journal")]
            "letter" if self.remote.domain() == "wellness" => self.letter_ask(today, lang),
            _ => {
                let _ = (lang, today);
                Err(CoreError::InvalidMessage)
            }
        }
    }

    /// Asks the person's own model, at its address, with `lines`. With
    /// `on_piece`, off the browser, the reply streams: each piece goes to
    /// it as the model writes (its thinking held back), and returning
    /// false stops the reply there; what had arrived is the reply. The
    /// whole reply, thinking dropped, comes back.
    ///
    /// # Errors
    /// `Rejected`: `no_own_model`, `own_model_unreachable`, `needs_key`,
    /// `own_model_missing`, `rate_limited`, the address's refusals;
    /// [`CoreError::Server`] `own_http_*` or `local_empty`.
    pub(crate) fn call_own(
        &self,
        lines: &[ChatLine],
        on_piece: Option<&mut dyn FnMut(&str) -> bool>,
    ) -> Result<String> {
        let p = self.persona()?;
        // The browser's core reads a response only whole.
        let on_piece = if cfg!(target_arch = "wasm32") {
            None
        } else {
            on_piece
        };
        let model = self
            .own_model()?
            .ok_or_else(|| CoreError::Rejected("no_own_model".into()))?;
        // Checked again at every call: an address kept by an older build
        // still has to pass today's rule.
        let (base, _) = chat_base(&model.url)?;
        let key = self.db().meta_get(KEY_KEY)?;
        let messages: Vec<Value> = lines
            .iter()
            .map(|l| json!({ "role": l.role, "content": l.content }))
            .collect();
        let mut req = Request::new(Method::Post, format!("{base}/chat/completions")).json(&json!({
            "model": model.model,
            "messages": messages,
            "stream": on_piece.is_some(),
            "temperature": p.temperature,
        }));
        if let Some(k) = key.as_deref().filter(|k| !k.is_empty()) {
            req = req.header("Authorization", format!("Bearer {k}"));
        }
        let resp = Client::new(ANSWER_TIMEOUT)
            .send(req)
            .map_err(|()| CoreError::Rejected("own_model_unreachable".into()))?;
        match resp.status {
            200..=299 => {}
            401 | 403 => return Err(CoreError::Rejected("needs_key".into())),
            404 => return Err(CoreError::Rejected("own_model_missing".into())),
            429 => return Err(CoreError::Rejected("rate_limited".into())),
            s => return Err(CoreError::Server(format!("own_http_{s}"))),
        }
        let text = if let Some(on_piece) = on_piece {
            read_stream(resp.into_reader(), on_piece)
        } else {
            let body = resp.json_value();
            body["choices"][0]["message"]["content"]
                .as_str()
                .or_else(|| body["message"]["content"].as_str())
                .unwrap_or_default()
                .to_owned()
        };
        let text = strip_thinking(&text);
        if text.is_empty() {
            return Err(CoreError::Server("local_empty".into()));
        }
        Ok(text)
    }

    /// One turn with the person's own model, streamed (ADR-0018: words show
    /// as they come, on every local mind). The events, in order: `Turn`
    /// (the turn as built, the person's words filed; a crisis turn ends
    /// there and reaches no model), then `Piece`s of the reply as the model
    /// writes them (its thinking held back; in the browser the reply comes
    /// as one piece), then `Done` with the whole reply as filed (proposals
    /// lifted out then). `on_event` returning false stops it: what had
    /// arrived is the reply, filed, and no `Done` follows. Returns whether
    /// it ran to the end.
    ///
    /// # Errors
    /// [`Core::assistant_turn`]'s; `Rejected` `not_own_brain` when the
    /// assistant doesn't think on the person's own model; [`Core::call_own`]'s
    /// (the words are taken back).
    pub fn assistant_own_send(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        on_event: &mut dyn FnMut(AssistantEvent) -> bool,
    ) -> Result<bool> {
        self.persona()?;
        if self.assistant_brain()? != "own" {
            return Err(CoreError::Rejected("not_own_brain".into()));
        }
        let turn = self.assistant_turn(thread_id, text, lang)?;
        let ids = (turn.thread_id.clone(), turn.message_id.clone());
        let crisis = turn.kind == "crisis";
        let lines = turn.lines.clone();
        if !on_event(AssistantEvent::Turn(turn)) {
            return Ok(false);
        }
        if crisis {
            return Ok(true);
        }
        let (Some(thread), Some(asked)) = ids else {
            return Ok(false);
        };
        let mut stopped = false;
        let mut piece = |p: &str| {
            if on_event(AssistantEvent::Piece(p.to_owned())) {
                true
            } else {
                stopped = true;
                false
            }
        };
        let filed = self
            .call_own(&lines, Some(&mut piece))
            .and_then(|reply| self.assistant_answer(&thread, &asked, &reply));
        let filed = match filed {
            Ok(f) => f,
            Err(e) => {
                let _ = self.db().assistant_take_back(&thread, &asked);
                return Err(e);
            }
        };
        if stopped {
            return Ok(false);
        }
        on_event(AssistantEvent::Done(filed));
        Ok(true)
    }

    /// One whole turn with the person's own model, not streamed: the
    /// turn, then the reply filed (or the words taken back). Tally's;
    /// Mira's streams (`mira.rs`).
    #[cfg(feature = "tally")]
    pub(crate) fn own_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<(AssistantTurn, Option<AssistantReply>)> {
        let turn = self.assistant_turn(thread_id, text, lang)?;
        let (Some(thread), Some(asked)) = (turn.thread_id.clone(), turn.message_id.clone()) else {
            return Ok((turn, None));
        };
        if turn.kind == "crisis" {
            return Ok((turn, None));
        }
        match self
            .call_own(&turn.lines, None)
            .and_then(|reply| self.assistant_answer(&thread, &asked, &reply))
        {
            Ok(reply) => Ok((turn, Some(reply))),
            Err(e) => {
                let _ = self.db().assistant_take_back(&thread, &asked);
                Err(e)
            }
        }
    }
}

// ── The assistant's chat proposals in the one queue (ADR-0034) ─────────

/// A fact the assistant proposed in a conversation, to keep as a memory.
pub const CHAT_KEEP_MEMORY: &str = "chat.keep_memory";
/// A symbol Tally proposed in a conversation, to watch (the app adds it).
pub const CHAT_WATCH: &str = "chat.watch";

#[cfg(feature = "agent")]
impl Core {
    /// Every open proposal the assistant made in a conversation kept on
    /// this device, as a suggestion in the one queue (`organize`): the
    /// same say as on its card, which settles both.
    pub(crate) fn chat_agent_candidates(&self) -> Result<Vec<crate::agent::Candidate>> {
        if self.persona().is_err() {
            return Ok(Vec::new());
        }
        let mut out = Vec::new();
        let threads = self.db().assistant_threads()?;
        for t in threads {
            for p in self.db().assistant_proposals(&t.id)? {
                if p.state != "open" {
                    continue;
                }
                let action = match p.kind.as_str() {
                    "memory" => CHAT_KEEP_MEMORY,
                    "watch" => CHAT_WATCH,
                    _ => continue,
                };
                out.push(crate::agent::Candidate {
                    kind: "organize",
                    action,
                    dedupe: format!("chat.{}:{}:{}", p.kind, p.message_id, p.index),
                    subject: vec![p.message_id.clone()],
                    args: vec![p.value.clone(), t.title.clone().unwrap_or_default()],
                    payload: json!({ "message": p.message_id, "index": p.index }),
                    sources: vec![t.id.clone()],
                });
            }
        }
        Ok(out)
    }

    fn chat_settle(&self, payload: &Value, keep: bool) -> Result<()> {
        let message = payload["message"].as_str().unwrap_or_default();
        let index = payload["index"]
            .as_u64()
            .and_then(|i| u32::try_from(i).ok())
            .unwrap_or(u32::MAX);
        self.settle_assistant_proposal(message, index, keep)
    }

    pub(crate) fn chat_agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        match action {
            CHAT_KEEP_MEMORY | CHAT_WATCH => {
                self.chat_settle(payload, true)?;
                Ok(Value::Null)
            }
            _ => Err(CoreError::Rejected("unknown_action".into())),
        }
    }

    pub(crate) fn chat_agent_declined(&self, action: &str, payload: &Value) -> Result<()> {
        if matches!(action, CHAT_KEEP_MEMORY | CHAT_WATCH) {
            // Settled on its card already: nothing more to say.
            match self.chat_settle(payload, false) {
                Err(CoreError::Rejected(c)) if c == "proposal_settled" => {}
                other => other?,
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn own_addresses_are_cloud_or_private() {
        assert_eq!(
            chat_base("http://localhost:11434").unwrap(),
            ("http://localhost:11434/v1".into(), false)
        );
        assert_eq!(
            chat_base(" https://openrouter.ai/api/v1/ ").unwrap(),
            ("https://openrouter.ai/api/v1".into(), true)
        );
        assert_eq!(
            chat_base("https://generativelanguage.googleapis.com/v1beta/openai").unwrap(),
            (
                "https://generativelanguage.googleapis.com/v1beta/openai".into(),
                true
            )
        );
        assert_eq!(
            chat_base("https://192.168.1.20:8443").unwrap(),
            ("https://192.168.1.20:8443/v1".into(), false)
        );
        for bad in [
            "http://api.openai.com/v1",
            "ftp://localhost",
            "https://",
            "https://u:p@host/v1",
            "https://host/v1?x=1",
            "localhost:11434",
        ] {
            assert!(chat_base(bad).is_err(), "{bad}");
        }
        assert!(matches!(
            chat_base("http://api.openai.com/v1"),
            Err(CoreError::Rejected(c)) if c == "not_private"
        ));
    }

    #[test]
    fn only_private_addresses_pass_the_private_check() {
        for ok in [
            "http://localhost:11434",
            "http://localhost:1234/v1",
            "http://127.0.0.1:8080/",
            "https://192.168.1.20:443",
            "http://10.0.0.5",
            "http://172.20.1.1:11434",
            "http://my-pc.local:11434",
            "http://[::1]:11434",
            "http://[fd12::1]:8080",
        ] {
            assert!(private_endpoint(ok).is_ok(), "{ok}");
        }
        for bad in [
            "https://api.openai.com",
            "http://8.8.8.8",
            "http://172.32.0.1",
            "http://evil.com#@localhost",
            "http://user@localhost",
            "ftp://localhost",
            "localhost:11434",
            "http://localhost.evil.com",
        ] {
            assert!(private_endpoint(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn proposals_are_lifted_out_of_the_reply_and_checked() {
        let (text, found) = lift_proposals(
            "XEQT is about a third of it.\n\nREMEMBER: Saves for a house by 2030\n- WATCH: vfv.to\nWATCH: not a symbol!\nSUIVRE: XIC.TO",
        );
        assert_eq!(text, "XEQT is about a third of it.");
        assert_eq!(
            found,
            [
                ("memory".to_owned(), "Saves for a house by 2030".to_owned()),
                ("watch".to_owned(), "VFV.TO".to_owned()),
            ]
        );
        let (plain, none) = lift_proposals("Note: nothing to propose.");
        assert_eq!(
            (plain.as_str(), none.len()),
            ("Note: nothing to propose.", 0)
        );
    }

    #[test]
    fn a_local_thread_is_known_by_its_id() {
        assert!(is_local_thread("local-1234"));
        assert!(!is_local_thread("c1"));
        assert!(local_id().starts_with(LOCAL_PREFIX));
    }

    #[test]
    fn names_and_thinking() {
        let v = json!({ "data": [{ "id": "llama3.2" }, { "id": "nomic-embed-text" }],
                        "models": [{ "name": "qwen3:4b" }, { "name": "llama3.2" }] });
        assert_eq!(model_names(&v), vec!["llama3.2", "qwen3:4b"]);
        assert_eq!(strip_thinking("<think>hmm</think>\nHello."), "Hello.");
    }
}

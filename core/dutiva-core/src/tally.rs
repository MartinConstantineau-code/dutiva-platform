//! Tally as the device sees her (Invest; phase 4 of
//! `docs/plans/invest-native.md`): the holder's conversations with her,
//! and the review inbox where everything she or the daily check proposes
//! waits for a yes.
//!
//! Safety first: every message the holder writes goes through the core's
//! own `crisis_signal` before it leaves the device. A crisis turn is never
//! sent: the app shows fixed words and the 9-8-8 route instead, so no
//! model ever sees it. The server runs the same matcher over the same
//! export (`invest-ai`, `_shared/crisis.ts`) and answers the same way if
//! a message reaches it another way.
//!
//! A turn goes to `invest-ai` `chat` and lands here once the server has
//! answered: the thread is read again whole, so the device shows exactly
//! what the server filed. A turn that fails is never posted again on its
//! own (a turn that reached the server would be filed twice); the holder
//! sends it again, and the next sync shows what landed.
//!
//! Nothing Tally proposes applies itself: it is an `agent_suggestions`
//! row until the holder accepts it (`invest-bot` `accept-suggestion`,
//! after which the book is read again) or dismisses it. Every verdict
//! stays the server's.

use rusqlite::params;
use serde::Deserialize;
use serde_json::{Value, json};
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::store::Store;

/// Threads the device keeps, most recent first.
pub(crate) const THREADS_KEPT: u32 = 50;
/// Messages the device keeps across them, newest first.
pub(crate) const MESSAGES_KEPT: u32 = 600;
/// Pending proposals the device keeps, newest first.
pub(crate) const SUGGESTIONS_KEPT: u32 = 100;
/// The longest message the server reads.
pub const MESSAGE_MAX: usize = 8000;
/// What a holder may say about one of Tally's answers.
pub const REACTIONS: &[&str] = &["helpful", "incorrect", "unclear", "risky"];

const READ_AT: &str = "tally.read_at";

// ── what the server sends ─────────────────────────────────────────────

/// One conversation (`invest_chat_threads`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerThread {
    /// Server id.
    pub id: String,
    /// Its first words, or the holder's name for it.
    pub title: Option<String>,
    /// Closed by the holder.
    pub closed_at: Option<String>,
    /// The last turn.
    pub updated_at: String,
}

/// One message (`invest_chat_messages`).
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ServerMessage {
    /// Server id.
    pub id: String,
    /// Its thread.
    pub thread_id: String,
    /// `user`, `assistant` or `system`.
    pub role: String,
    /// The text; an assistant's in English.
    pub content: String,
    /// An assistant's French, its actions, warnings, and `crisis`.
    pub action: Option<Value>,
    /// An action undone by the holder.
    #[serde(default)]
    pub action_undone: bool,
    /// Where the answer's facts came from.
    pub sources: Option<Value>,
    /// `up` or `down`.
    pub feedback: Option<String>,
    /// When it was written.
    pub created_at: String,
}

/// One proposal waiting for the holder (`agent_suggestions`, pending).
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ServerSuggestion {
    /// Server id.
    pub id: String,
    /// `strategy`, `thesis`, `goal`, `order`, `watchlist`, `memory`, …
    pub kind: String,
    /// In English.
    pub title: String,
    /// In French, when written.
    pub title_fr: Option<String>,
    /// What accepting it would apply.
    pub payload: Value,
    /// When it was proposed.
    pub created_at: String,
}

/// Everything one read brings.
#[derive(Debug, Clone, PartialEq, Default, Deserialize)]
pub struct ServerTally {
    /// Most recent first.
    pub threads: Vec<ServerThread>,
    /// Newest first.
    pub messages: Vec<ServerMessage>,
    /// Newest first.
    pub suggestions: Vec<ServerSuggestion>,
}

// ── what the screens get ──────────────────────────────────────────────

/// One conversation in the list.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ThreadView {
    /// Server id.
    pub id: String,
    /// Its first words, or the holder's name for it; empty when none.
    pub title: String,
    /// The last turn, RFC 3339.
    pub updated_at: String,
    /// Closed by the holder.
    pub closed: bool,
    /// Kept on this device only: a conversation with a device model or
    /// the holder's own (ADR-0015).
    pub on_device: bool,
}

/// One message, in the holder's language.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MessageView {
    /// Server id.
    pub id: String,
    /// `user` or `assistant`.
    pub role: String,
    /// The text, in the holder's language where Tally wrote both.
    pub text: String,
    /// How many proposals it filed in the review inbox.
    pub proposed: u32,
    /// Its warnings, as the server wrote them.
    pub warnings: Vec<String>,
    /// Its proposals were undone.
    pub undone: bool,
    /// It filed proposals that can still be undone.
    pub can_undo: bool,
    /// `up` or `down`, once the holder said.
    pub feedback: Option<String>,
    /// A crisis turn's fixed reply: show the 9-8-8 card with it.
    pub crisis: bool,
    /// When it was written.
    pub created_at: String,
}

/// One proposal waiting for a yes, in the holder's language.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SuggestionView {
    /// Server id.
    pub id: String,
    /// `strategy`, `thesis`, `goal`, `order`, `watchlist`, `memory`, …
    pub kind: String,
    /// In the holder's language where written.
    pub title: String,
    /// When it was proposed.
    pub created_at: String,
}

/// Tally's tab.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TallyView {
    /// Open conversations, most recent first, then closed ones.
    pub threads: Vec<ThreadView>,
    /// The review inbox, newest first.
    pub suggestions: Vec<SuggestionView>,
    /// When this device last read them; none before the first sync.
    pub read_at: Option<String>,
}

/// How sending a message went.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TallySent {
    /// `reply` (Tally answered; the thread is read again) or `crisis`
    /// (the message carried a crisis signal: it was not sent, or the
    /// server answered with its fixed words).
    pub kind: String,
    /// The thread it landed in; none for a crisis turn kept on the
    /// device.
    pub thread_id: Option<String>,
    /// A crisis turn about someone else being hurt: 911 first.
    pub others: bool,
}

fn lang_ok(lang: &str) -> Result<bool> {
    match lang {
        "en" => Ok(false),
        "fr" => Ok(true),
        _ => Err(CoreError::InvalidMessage),
    }
}

fn now() -> String {
    OffsetDateTime::now_utc()
        .format(&Rfc3339)
        .unwrap_or_default()
}

fn json_of(s: Option<String>) -> Option<Value> {
    s.and_then(|s| serde_json::from_str(&s).ok())
}

fn message_view(m: &ServerMessage, french: bool) -> MessageView {
    let action = m.action.as_ref();
    let fr = action
        .and_then(|a| a.get("fr"))
        .and_then(Value::as_str)
        .filter(|s| !s.trim().is_empty());
    let text = if french && m.role == "assistant" {
        fr.unwrap_or(&m.content).to_string()
    } else {
        m.content.clone()
    };
    let proposed = action
        .and_then(|a| a.get("actions"))
        .and_then(Value::as_array)
        .map_or(0, Vec::len);
    let warnings = action
        .and_then(|a| a.get("warnings"))
        .and_then(Value::as_array)
        .map_or_else(Vec::new, |w| {
            w.iter()
                .filter_map(|x| {
                    x.as_str().map(str::to_owned).or_else(|| {
                        x.get("message")
                            .or_else(|| x.get("code"))
                            .and_then(Value::as_str)
                            .map(str::to_owned)
                    })
                })
                .collect()
        });
    MessageView {
        id: m.id.clone(),
        role: m.role.clone(),
        text,
        proposed: u32::try_from(proposed).unwrap_or(u32::MAX),
        warnings,
        undone: m.action_undone,
        can_undo: proposed > 0 && !m.action_undone,
        feedback: m.feedback.clone(),
        crisis: action
            .and_then(|a| a.get("crisis"))
            .and_then(Value::as_bool)
            .unwrap_or(false),
        created_at: m.created_at.clone(),
    }
}

fn put_message(conn: &rusqlite::Connection, m: &ServerMessage) -> Result<()> {
    conn.execute(
        "INSERT OR REPLACE INTO tally_messages (id, thread_id, role, content, action,
           action_undone, sources, feedback, created_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
        params![
            m.id,
            m.thread_id,
            m.role,
            m.content,
            m.action.as_ref().map(Value::to_string),
            m.action_undone,
            m.sources.as_ref().map(Value::to_string),
            m.feedback,
            m.created_at
        ],
    )?;
    Ok(())
}

fn put_thread(conn: &rusqlite::Connection, t: &ServerThread) -> Result<()> {
    conn.execute(
        "INSERT OR REPLACE INTO tally_threads (id, title, closed_at, updated_at)
         VALUES (?1, ?2, ?3, ?4)",
        params![t.id, t.title, t.closed_at, t.updated_at],
    )?;
    Ok(())
}

impl Store {
    /// Replaces the device's copy of Tally with what the server sent, in
    /// one step.
    pub(crate) fn replace_tally(&mut self, s: &ServerTally) -> Result<()> {
        let tx = self.conn.transaction()?;
        tx.execute_batch(
            "DELETE FROM tally_threads; DELETE FROM tally_messages;
             DELETE FROM tally_suggestions;",
        )?;
        for t in &s.threads {
            put_thread(&tx, t)?;
        }
        for m in s.messages.iter().take(MESSAGES_KEPT as usize) {
            put_message(&tx, m)?;
        }
        for x in &s.suggestions {
            tx.execute(
                "INSERT OR REPLACE INTO tally_suggestions (id, kind, title, title_fr, payload,
                   created_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    x.id,
                    x.kind,
                    x.title,
                    x.title_fr,
                    x.payload.to_string(),
                    x.created_at
                ],
            )?;
        }
        tx.execute(
            "INSERT INTO meta (key, value) VALUES (?1, ?2)
             ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![READ_AT, now()],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// One thread's messages as the server now has them.
    pub(crate) fn replace_thread(
        &mut self,
        thread: Option<&ServerThread>,
        thread_id: &str,
        messages: &[ServerMessage],
    ) -> Result<()> {
        let tx = self.conn.transaction()?;
        if let Some(t) = thread {
            put_thread(&tx, t)?;
        }
        tx.execute(
            "DELETE FROM tally_messages WHERE thread_id = ?1",
            params![thread_id],
        )?;
        for m in messages {
            put_message(&tx, m)?;
        }
        tx.commit()?;
        Ok(())
    }

    fn tally_view(&self, french: bool) -> Result<TallyView> {
        let threads = self
            .conn
            .prepare(
                "SELECT id, COALESCE(title, ''), closed_at, updated_at FROM tally_threads
                 ORDER BY closed_at IS NOT NULL, updated_at DESC, id",
            )?
            .query_map([], |r| {
                Ok(ThreadView {
                    id: r.get(0)?,
                    title: r.get(1)?,
                    closed: r.get::<_, Option<String>>(2)?.is_some(),
                    updated_at: r.get(3)?,
                    on_device: false,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let suggestions = self
            .conn
            .prepare(
                "SELECT id, kind, title, title_fr, created_at FROM tally_suggestions
                 ORDER BY created_at DESC, id",
            )?
            .query_map([], |r| {
                let en: String = r.get(2)?;
                let fr: Option<String> = r.get(3)?;
                Ok(SuggestionView {
                    id: r.get(0)?,
                    kind: r.get(1)?,
                    title: if french {
                        fr.filter(|f| !f.trim().is_empty()).unwrap_or(en)
                    } else {
                        en
                    },
                    created_at: r.get(4)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(TallyView {
            threads,
            suggestions,
            read_at: self.meta_get(READ_AT)?,
        })
    }

    fn thread_messages(&self, thread_id: &str) -> Result<Vec<ServerMessage>> {
        let rows = self
            .conn
            .prepare(
                "SELECT id, thread_id, role, content, action, action_undone, sources, feedback,
                   created_at FROM tally_messages WHERE thread_id = ?1
                 ORDER BY created_at, id",
            )?
            .query_map(params![thread_id], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, Option<String>>(4)?,
                    r.get::<_, bool>(5)?,
                    r.get::<_, Option<String>>(6)?,
                    r.get::<_, Option<String>>(7)?,
                    r.get::<_, String>(8)?,
                ))
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows
            .into_iter()
            .map(
                |(id, thread_id, role, content, action, undone, sources, feedback, at)| {
                    ServerMessage {
                        id,
                        thread_id,
                        role,
                        content,
                        action: json_of(action),
                        action_undone: undone,
                        sources: json_of(sources),
                        feedback,
                        created_at: at,
                    }
                },
            )
            .collect())
    }

    fn has_suggestion(&self, id: &str) -> Result<bool> {
        Ok(self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM tally_suggestions WHERE id = ?1)",
            params![id],
            |r| r.get(0),
        )?)
    }

    fn drop_suggestion(&self, id: &str) -> Result<()> {
        self.conn
            .execute("DELETE FROM tally_suggestions WHERE id = ?1", params![id])?;
        Ok(())
    }
}

fn refusal(body: &Value) -> CoreError {
    CoreError::Rejected(
        body.get("error")
            .and_then(Value::as_str)
            .unwrap_or("unknown")
            .to_owned(),
    )
}

impl Core {
    fn tally_only(&self) -> Result<()> {
        if self.remote.domain() == "invest" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    fn tally_online<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => call(&self.renew(&session)?.access_token),
            other => other,
        }
    }

    /// Reads Tally whole and replaces the device's copy (a step of
    /// Invest's sync). A failed read keeps the last copy.
    pub(crate) fn read_tally(&self, session: &crate::remote::Session) -> Result<()> {
        let s = self.remote.fetch_tally(&session.access_token)?;
        self.db().replace_tally(&s)
    }

    /// Tally's tab in `lang` (`en` or `fr`): conversations and the review
    /// inbox.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another language or product; a
    /// store failure.
    pub fn tally(&self, lang: &str) -> Result<TallyView> {
        self.tally_only()?;
        let french = lang_ok(lang)?;
        let db = self.db();
        let mut view = db.tally_view(french)?;
        // Conversations kept on this device (ADR-0015) sit with the open
        // ones, most recent first.
        let local = db.local_tally_threads()?;
        if !local.is_empty() {
            let (open, closed): (Vec<_>, Vec<_>) =
                view.threads.into_iter().partition(|t| !t.closed);
            let mut open: Vec<ThreadView> = open.into_iter().chain(local).collect();
            open.sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
            view.threads = open.into_iter().chain(closed).collect();
        }
        Ok(view)
    }

    /// One conversation's messages, oldest first, in `lang`.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another language or product; a
    /// store failure.
    pub fn tally_messages(&self, thread_id: &str, lang: &str) -> Result<Vec<MessageView>> {
        self.tally_only()?;
        let french = lang_ok(lang)?;
        if crate::tally_local::is_local_thread(thread_id) {
            return self.db().local_tally_messages(thread_id);
        }
        Ok(self
            .db()
            .thread_messages(thread_id)?
            .iter()
            .filter(|m| m.role != "system")
            .map(|m| message_view(m, french))
            .collect())
    }

    /// Sends a message to Tally, in `thread_id` or a new conversation,
    /// asked in `lang` (`en` or `fr`). The core's `crisis_signal` runs
    /// first: a crisis turn is never sent (`kind` `crisis`, no thread),
    /// and the app shows the fixed words and the 9-8-8 route. Otherwise
    /// the turn goes where Tally thinks ([`Core::tally_brain`]): to
    /// `invest-ai` `chat`, whose thread is then read again, or to the
    /// holder's own model, kept on this device (ADR-0015). A thread kept
    /// on this device always stays there.
    ///
    /// # Errors
    /// `Rejected`: `empty_message`, `message_too_long`, `thread_not_found`,
    /// `rate_limited`, `no_provider` and the server's own; `device_brain`
    /// when a device model must answer (the app runs it:
    /// `tally_local_turn`, `tally_local_answer`); `no_own_model`,
    /// `needs_key`, `own_model_unreachable`, `own_model_missing` for the
    /// holder's own; the online errors. A failed turn is never sent again
    /// on its own.
    pub fn tally_send(&self, thread_id: Option<&str>, text: &str, lang: &str) -> Result<TallySent> {
        self.tally_only()?;
        lang_ok(lang)?;
        let local_thread = thread_id.is_some_and(crate::tally_local::is_local_thread);
        match self.tally_brain()?.as_str() {
            "own" if local_thread || thread_id.is_none() => {
                return self.own_tally_turn(thread_id, text, lang);
            }
            "device" if local_thread || thread_id.is_none() => {
                return Err(CoreError::Rejected("device_brain".into()));
            }
            _ if local_thread => {
                // Tally went back to the server: this conversation stays
                // on the device, read-only until she's here again.
                return Err(CoreError::Rejected("thread_on_device".into()));
            }
            _ => {}
        }
        self.server_turn(thread_id, text, None)
    }

    /// Tally interviews the holder on one article of their Charter draft
    /// (`a1` to `a10`; `invest-ai` `chat` with `mode: "interview"`). Each
    /// clause she proposes waits in the review inbox; accepting it writes
    /// it into the draft. The interview is Dutiva's server's: on this
    /// device or the holder's own model it is refused.
    ///
    /// # Errors
    /// `Rejected`: `unknown_article`, `interview_on_server` (Tally thinks
    /// elsewhere), `no_draft`, and [`Core::tally_send`]'s.
    pub fn tally_interview(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        article: &str,
    ) -> Result<TallySent> {
        self.tally_only()?;
        lang_ok(lang)?;
        if !crate::charter_draft::valid_article(article) {
            return Err(CoreError::Rejected("unknown_article".into()));
        }
        if self.tally_brain()? != "dutiva"
            || thread_id.is_some_and(crate::tally_local::is_local_thread)
        {
            return Err(CoreError::Rejected("interview_on_server".into()));
        }
        if self.charter_draft("")?.is_none() {
            return Err(CoreError::Rejected("no_draft".into()));
        }
        // Tally reads the draft as the server has it.
        self.save_charter_draft()?;
        self.server_turn(thread_id, text, Some(article))
    }

    fn server_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        interview: Option<&str>,
    ) -> Result<TallySent> {
        let text = text.trim();
        if text.is_empty() {
            return Err(CoreError::Rejected("empty_message".into()));
        }
        if text.chars().count() > MESSAGE_MAX {
            return Err(CoreError::Rejected("message_too_long".into()));
        }
        let signal = crate::safety::crisis_signal(text);
        if signal.any() {
            return Ok(TallySent {
                kind: "crisis".into(),
                thread_id: None,
                others: signal.others && !signal.self_harm,
            });
        }
        let mut body = json!({ "action": "chat", "text": text, "threadId": thread_id });
        if let Some(article) = interview {
            body["mode"] = json!("interview");
            body["article"] = json!(article);
        }
        let (status, answer) = self.tally_online(|token| self.remote.invest_ai(token, &body))?;
        if !(200..300).contains(&status) {
            return Err(refusal(&answer));
        }
        let landed = answer
            .get("threadId")
            .and_then(Value::as_str)
            .map(str::to_owned)
            .or_else(|| thread_id.map(str::to_owned));
        if let Some(id) = &landed {
            // The device shows exactly what the server filed. A failed
            // read keeps the turn on the server; the next sync shows it.
            let _ = self.reread_thread(id);
        }
        let crisis = answer
            .get("crisis")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        Ok(TallySent {
            kind: if crisis { "crisis" } else { "reply" }.into(),
            thread_id: landed,
            others: false,
        })
    }

    fn reread_thread(&self, thread_id: &str) -> Result<()> {
        let (thread, messages) =
            self.tally_online(|token| self.remote.fetch_thread(token, thread_id))?;
        self.db()
            .replace_thread(thread.as_ref(), thread_id, &messages)
    }

    /// What the holder thinks of one of Tally's answers: `helpful`,
    /// `incorrect`, `unclear` or `risky`.
    ///
    /// # Errors
    /// `Rejected`: `unknown_reaction`, `message_not_found`; the online
    /// errors.
    pub fn tally_react(&self, thread_id: &str, message_id: &str, event: &str) -> Result<()> {
        self.tally_only()?;
        if !REACTIONS.contains(&event) {
            return Err(CoreError::Rejected("unknown_reaction".into()));
        }
        let body = json!({ "action": "reaction", "messageId": message_id, "event": event });
        self.ai_ok(&body)?;
        let _ = self.reread_thread(thread_id);
        Ok(())
    }

    /// Takes back the proposals one of Tally's answers filed
    /// (`undo-chat-action`).
    ///
    /// # Errors
    /// `Rejected`: `message_not_found`, `already_undone`; the online
    /// errors.
    pub fn tally_undo(&self, thread_id: &str, message_id: &str) -> Result<()> {
        self.tally_only()?;
        let body = json!({ "action": "undo-chat-action", "messageId": message_id });
        self.ai_ok(&body)?;
        let _ = self.reread_thread(thread_id);
        self.settled_tally();
        Ok(())
    }

    fn ai_ok(&self, body: &Value) -> Result<Value> {
        let (status, answer) = self.tally_online(|token| self.remote.invest_ai(token, body))?;
        if (200..300).contains(&status) {
            Ok(answer)
        } else {
            Err(refusal(&answer))
        }
    }

    /// After an accept or an undo: the book, the trades, the check-ups
    /// and the inbox read again. The change is already the server's.
    fn settled_tally(&self) {
        let _ = self.sync();
    }

    /// Accepts a proposal from the review inbox (`accept-suggestion`):
    /// the server applies it, then the book is read again.
    ///
    /// # Errors
    /// `Rejected`: `suggestion_not_found` and the server's own refusals
    /// (a conflict, a Charter flag); the online errors.
    pub fn accept_suggestion(&self, id: &str) -> Result<()> {
        self.tally_only()?;
        if !self.db().has_suggestion(id)? {
            return Err(CoreError::Rejected("suggestion_not_found".into()));
        }
        let body = json!({ "action": "accept-suggestion", "suggestionId": id });
        let (status, answer) = self.tally_online(|token| self.remote.invest_bot(token, &body))?;
        if !(200..300).contains(&status) {
            return Err(refusal(&answer));
        }
        self.db().drop_suggestion(id)?;
        self.settled_tally();
        Ok(())
    }

    /// Dismisses a proposal: it leaves the inbox; nothing applies.
    ///
    /// # Errors
    /// The online errors.
    pub fn dismiss_suggestion(&self, id: &str) -> Result<()> {
        self.tally_only()?;
        self.tally_online(|token| self.remote.dismiss_suggestion(token, id))?;
        self.db().drop_suggestion(id)
    }

    /// Whether Tally can answer now (`model-status`): false when no
    /// provider is serving or the holder's allowance is spent.
    ///
    /// # Errors
    /// The online errors.
    pub fn tally_available(&self) -> Result<bool> {
        self.tally_only()?;
        let answer = self.ai_ok(&json!({ "action": "model-status" }))?;
        Ok(answer
            .get("available")
            .or_else(|| answer.get("ok"))
            .and_then(Value::as_bool)
            .unwrap_or(true))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn message(id: &str, role: &str, content: &str, action: Option<Value>) -> ServerMessage {
        ServerMessage {
            id: id.into(),
            thread_id: "t1".into(),
            role: role.into(),
            content: content.into(),
            action,
            action_undone: false,
            sources: None,
            feedback: None,
            created_at: format!("2026-11-21T10:00:0{id}Z"),
        }
    }

    #[test]
    fn an_answer_reads_in_the_holders_language_with_its_proposals() {
        let a = message(
            "2",
            "assistant",
            "XEQT is 32% of your portfolio.",
            Some(json!({
                "fr": "XEQT représente 32 % de votre portefeuille.",
                "actions": [{ "kind": "draft_goal" }],
                "warnings": [{ "code": "stale_price", "message": "Prices are a day old." }],
            })),
        );
        let en = message_view(&a, false);
        assert_eq!(en.text, "XEQT is 32% of your portfolio.");
        assert_eq!((en.proposed, en.can_undo), (1, true));
        assert_eq!(en.warnings, ["Prices are a day old."]);
        let fr = message_view(&a, true);
        assert_eq!(fr.text, "XEQT représente 32 % de votre portefeuille.");
        // The holder's own words are never translated.
        let q = message_view(&message("1", "user", "How big is XEQT?", None), true);
        assert_eq!(q.text, "How big is XEQT?");
        let crisis = message_view(
            &message("3", "assistant", "…", Some(json!({ "crisis": true }))),
            false,
        );
        assert!(crisis.crisis && !crisis.can_undo);
    }

    #[test]
    fn the_inbox_and_threads_read_back_in_order() {
        let mut store = Store::open_in_memory(&[7; 32]).unwrap();
        store
            .replace_tally(&ServerTally {
                threads: vec![
                    ServerThread {
                        id: "old".into(),
                        title: Some("Closed one".into()),
                        closed_at: Some("2026-11-01T00:00:00Z".into()),
                        updated_at: "2026-11-20T00:00:00Z".into(),
                    },
                    ServerThread {
                        id: "t1".into(),
                        title: None,
                        closed_at: None,
                        updated_at: "2026-11-19T00:00:00Z".into(),
                    },
                ],
                messages: vec![message("1", "user", "Hi", None)],
                suggestions: vec![ServerSuggestion {
                    id: "s1".into(),
                    kind: "goal".into(),
                    title: "Save for a house".into(),
                    title_fr: Some("Épargner pour une maison".into()),
                    payload: json!({}),
                    created_at: "2026-11-20T00:00:00Z".into(),
                }],
            })
            .unwrap();
        let v = store.tally_view(true).unwrap();
        assert_eq!(
            v.threads.iter().map(|t| t.id.as_str()).collect::<Vec<_>>(),
            ["t1", "old"]
        );
        assert_eq!(v.suggestions[0].title, "Épargner pour une maison");
        assert_eq!(store.thread_messages("t1").unwrap().len(), 1);
    }
}

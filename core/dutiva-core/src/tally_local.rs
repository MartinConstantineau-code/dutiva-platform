//! Tally on the device or on the holder's own model (Invest;
//! [ADR-0015](../../../docs/adr/0015-invest-tally-own-and-device-models.md)).
//!
//! **Where Tally thinks** is this device's choice ([`Core::tally_brain`]):
//! - `dutiva` (the default): Invest's server, as in `tally.rs`;
//! - `device`: a model on this phone or in this browser. The engines are
//!   the app's platform plugins (Gemini Nano, Apple Foundation Models,
//!   Gemma): the core builds the turn ([`Core::tally_local_turn`]), the
//!   app runs the model, and the core files the reply
//!   ([`Core::tally_local_answer`]);
//! - `own`: the holder's own model, which the core calls itself: a server
//!   on their computer or network (`http` only at a private address), or
//!   a cloud provider at an `https` address with **their own key**. The
//!   key stays in this vault, is never synced or shown again, and goes
//!   only to that address.
//!
//! **Safety first.** The holder's words and the thread's recent turns go
//! through the crisis rule before any model: a crisis turn reaches none,
//! and the app shows the 9-8-8 card as it does for the server.
//!
//! **Kept here only.** A `device` or `own` conversation lives in this
//! vault (`tally_local_*`, migration 20), never on Dutiva's server. Its
//! threads' ids start with [`LOCAL_PREFIX`], so the screens list them
//! beside the server's and every call knows where a thread lives.
//!
//! What she sees: the portfolio as this device last synced it (shares,
//! not amounts), the Charter's read, and only the memories the holder
//! lets the assistant read. Live quotes and news stay the server's.

use std::fmt::Write as _;
use std::time::Duration;

use rusqlite::params;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::error::{CoreError, Result};
use crate::http::{Client, Method, Request};
use crate::model_api::{model_names, private_endpoint, private_host, strip_thinking, turn_signal};
use crate::store::Store;
use crate::tally::{MESSAGE_MAX, MessageView, TallySent, ThreadView};

const BRAIN_KEY: &str = "tally_brain";
const URL_KEY: &str = "tally_own_url";
const MODEL_KEY: &str = "tally_own_model";
const KEY_KEY: &str = "tally_own_key";

/// A conversation kept on this device: its id starts with this.
pub const LOCAL_PREFIX: &str = "local-";
/// Where Tally may think.
pub const TALLY_BRAINS: &[&str] = &["dutiva", "device", "own"];

/// How long the holder's own model may take (a laptop's CPU is slow).
const ANSWER_TIMEOUT: Duration = Duration::from_secs(180);
/// How long listing its models may take.
const PROBE_TIMEOUT: Duration = Duration::from_secs(8);
/// Earlier turns the model sees.
const HISTORY: usize = 16;
/// Memories the model sees, at most.
#[cfg(feature = "memory")]
const MEMORIES: u32 = 25;
/// Holdings the model sees, biggest first.
const HOLDINGS: usize = 25;
/// The longest reply kept.
const REPLY_MAX: usize = 12_000;

/// Tally's rules on a model that isn't Dutiva's: the server prompt's hard
/// lines, short enough for a small model. A crisis turn never reaches it.
pub const TALLY_LOCAL_PROMPT_EN: &str = "You are Tally, the assistant inside Dutiva Invest, a private tool that helps one person understand their own portfolio. You are software, not a person, not a financial adviser, not a dealer. You run on the holder's own device or model.

Hard lines:
- Informational and educational only. Never tell the holder to buy, sell or hold a specific security, never promise returns, never predict prices.
- Use only the portfolio facts below. They are as of the device's last sync: you have no live prices, news or web. Say so when a question needs them.
- If you are unsure, say so plainly. Never invent figures, holdings or events.
- Explain in plain words, briefly. Say \"portfolio\", never \"book\".
- If the holder mentions wanting to hurt themselves or someone else, tell them to call or text 9-8-8 or call 911, and nothing else.
- Reply in English.

Proposals (optional, at most two, each on its own line at the very end):
- To keep a short fact about the holder for later: REMEMBER: <one sentence>
- To suggest watching a security: WATCH: <ticker>
Never propose a trade.";

/// The same rules in French, in Invest's \"vous\". [FR self-authored]
pub const TALLY_LOCAL_PROMPT_FR: &str = "Vous êtes Tally, l’assistante de Dutiva Invest, un outil privé qui aide une personne à comprendre son propre portefeuille. Vous êtes un logiciel, pas une personne, pas une conseillère financière, pas une courtière. Vous fonctionnez sur l’appareil ou le modèle de la personne.

Règles fermes :
- Information et éducation seulement. Ne dites jamais d’acheter, de vendre ou de garder un titre précis, ne promettez jamais de rendement, ne prédisez jamais de cours.
- Utilisez seulement les faits du portefeuille ci-dessous. Ils datent de la dernière synchronisation de l’appareil : vous n’avez ni cours en direct, ni nouvelles, ni Web. Dites-le quand une question en a besoin.
- Si vous n’êtes pas certaine, dites-le simplement. N’inventez jamais de chiffres, de placements ni d’événements.
- Expliquez en mots simples, brièvement. Dites « portefeuille ».
- Si la personne parle de se faire du mal ou d’en faire à quelqu’un, dites-lui d’appeler ou de texter le 9-8-8 ou d’appeler le 911, et rien d’autre.
- Répondez en français.

Propositions (facultatives, deux au plus, chacune sur sa propre ligne tout à la fin) :
- Pour garder un court fait sur la personne : RETENIR: <une phrase>
- Pour suggérer de suivre un titre : SUIVRE: <symbole>
Ne proposez jamais d’opération.";

/// The holder's own model, as kept (the key never leaves the vault
/// through this view).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TallyOwnModel {
    /// The `OpenAI`-style base address, e.g. `http://localhost:11434/v1`
    /// or `https://openrouter.ai/api/v1`.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider (a public `https` address): what the holder types
    /// goes to it, under its terms.
    pub cloud: bool,
}

/// Something a local Tally proposed with a reply (ADR-0015): it applies
/// only on the holder's say.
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

/// The most proposals kept from one reply.
const PROPOSALS_MAX: usize = 2;
/// The longest fact kept.
const PROPOSAL_TEXT_MAX: usize = 300;

/// Lifts a reply's proposal lines (`REMEMBER:`/`RETENIR:`,
/// `WATCH:`/`SUIVRE:`) out of it: the reply without them, and up to two
/// proposals, each checked (a fact of a sentence, a symbol as the
/// watchlist takes it).
pub(crate) fn lift_proposals(reply: &str) -> (String, Vec<(String, String)>) {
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

/// One line of a turn for a device model: `system`, `user` or
/// `assistant`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A turn built for a model on this device.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TallyLocalTurn {
    /// `turn` (run the model on [`lines`](Self::lines)) or `crisis` (show
    /// the 9-8-8 card; no model runs, nothing is kept).
    pub kind: String,
    /// A crisis turn about someone else being hurt: 911 first.
    pub others: bool,
    /// Tally's rules and context first, then the conversation, then the
    /// holder's words. Empty for a crisis turn.
    pub lines: Vec<ChatLine>,
}

/// The `OpenAI`-style base address of a holder's own model, and whether it
/// is a cloud provider: `https` anywhere, `http` at a private address
/// only. An address with no path gets `/v1` (Ollama, LM Studio and
/// llama.cpp answer there); one with a path is kept as given
/// (`https://openrouter.ai/api/v1`).
///
/// # Errors
/// [`CoreError::Rejected`] `bad_address`, or `not_private` for `http` to
/// a public address.
pub fn chat_base(url: &str) -> Result<(String, bool)> {
    let u = url.trim().trim_end_matches('/');
    let lower = u.to_ascii_lowercase();
    let (scheme, rest) = lower
        .split_once("://")
        .ok_or_else(|| CoreError::Rejected("bad_address".into()))?;
    let authority = rest.split(['/', '?', '#']).next().unwrap_or_default();
    if authority.is_empty()
        || authority.contains(['@', ' '])
        || u.contains(['?', '#'])
        || !matches!(scheme, "http" | "https")
    {
        return Err(CoreError::Rejected("bad_address".into()));
    }
    // The private check alone: it reads the host, ignoring the path.
    let private = private_endpoint(u).is_ok();
    if scheme == "http" && !private {
        return Err(CoreError::Rejected("not_private".into()));
    }
    let host = authority
        .rsplit_once(':')
        .map_or(authority, |(h, p)| {
            if p.chars().all(|c| c.is_ascii_digit()) {
                h
            } else {
                authority
            }
        })
        .trim_start_matches('[')
        .trim_end_matches(']');
    let cloud = !private && !private_host(host);
    let has_path = rest.len() > authority.len();
    let base = format!(
        "{scheme}://{authority}{}",
        if has_path {
            &u[scheme.len() + 3 + authority.len()..]
        } else {
            "/v1"
        }
    );
    Ok((base, cloud))
}

fn local_id() -> String {
    format!("{LOCAL_PREFIX}{}", Uuid::new_v4())
}

/// Whether a thread lives on this device.
#[must_use]
pub fn is_local_thread(id: &str) -> bool {
    id.starts_with(LOCAL_PREFIX)
}

impl Store {
    pub(crate) fn local_tally_threads(&self) -> Result<Vec<ThreadView>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, title, updated_at FROM tally_local_threads ORDER BY updated_at DESC",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok(ThreadView {
                id: r.get(0)?,
                title: r.get(1)?,
                updated_at: r.get(2)?,
                closed: false,
                on_device: true,
            })
        })?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }

    fn local_tally_thread_exists(&self, id: &str) -> Result<bool> {
        Ok(self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM tally_local_threads WHERE id = ?1)",
            params![id],
            |r| r.get(0),
        )?)
    }

    /// `(role, content)` oldest first.
    fn local_tally_lines(&self, thread: &str) -> Result<Vec<(String, String)>> {
        let mut stmt = self.conn.prepare(
            "SELECT role, content FROM tally_local_messages WHERE thread_id = ?1
             ORDER BY created_at, rowid",
        )?;
        let rows = stmt.query_map(params![thread], |r| Ok((r.get(0)?, r.get(1)?)))?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }

    pub(crate) fn local_tally_messages(&self, thread: &str) -> Result<Vec<MessageView>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, role, content, created_at FROM tally_local_messages
             WHERE thread_id = ?1 ORDER BY created_at, rowid",
        )?;
        let rows = stmt.query_map(params![thread], |r| {
            Ok(MessageView {
                id: r.get(0)?,
                role: r.get(1)?,
                text: r.get(2)?,
                proposed: 0,
                warnings: Vec::new(),
                undone: false,
                can_undo: false,
                feedback: None,
                crisis: false,
                created_at: r.get(3)?,
            })
        })?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }

    /// Files one exchange: a new thread when `thread` is none.
    fn local_tally_file(
        &self,
        thread: Option<&str>,
        asked: &str,
        reply: &str,
        proposals: &[(String, String)],
    ) -> Result<String> {
        let at = now_rfc3339();
        let id = if let Some(t) = thread {
            self.conn.execute(
                "UPDATE tally_local_threads SET updated_at = ?2 WHERE id = ?1",
                params![t, at],
            )?;
            t.to_owned()
        } else {
            let id = local_id();
            let title: String = asked.chars().take(60).collect();
            self.conn.execute(
                "INSERT INTO tally_local_threads (id, title, updated_at) VALUES (?1, ?2, ?3)",
                params![id, title.trim(), at],
            )?;
            id
        };
        let offered = (!proposals.is_empty()).then(|| {
            Value::Array(
                proposals
                    .iter()
                    .map(|(kind, value)| json!({ "kind": kind, "value": value, "state": "open" }))
                    .collect(),
            )
            .to_string()
        });
        for (role, content, props) in [("user", asked, None), ("assistant", reply, offered)] {
            self.conn.execute(
                "INSERT INTO tally_local_messages (id, thread_id, role, content, proposals,
                   created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![Uuid::new_v4().to_string(), id, role, content, props, at],
            )?;
        }
        Ok(id)
    }

    /// A thread's proposals, oldest reply first.
    fn local_tally_proposals(&self, thread: &str) -> Result<Vec<LocalProposal>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, proposals FROM tally_local_messages
             WHERE thread_id = ?1 AND proposals IS NOT NULL ORDER BY created_at, rowid",
        )?;
        let rows = stmt.query_map(params![thread], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
        })?;
        let mut out = Vec::new();
        for row in rows {
            let (message_id, raw) = row?;
            let list: Vec<Value> = serde_json::from_str(&raw).unwrap_or_default();
            for (i, p) in list.iter().enumerate() {
                out.push(LocalProposal {
                    message_id: message_id.clone(),
                    index: u32::try_from(i).unwrap_or(u32::MAX),
                    kind: p["kind"].as_str().unwrap_or_default().to_owned(),
                    value: p["value"].as_str().unwrap_or_default().to_owned(),
                    state: p["state"].as_str().unwrap_or("open").to_owned(),
                });
            }
        }
        Ok(out)
    }

    /// Sets one proposal's state; returns it as it was.
    fn settle_local_proposal(
        &self,
        message: &str,
        index: u32,
        state: &str,
    ) -> Result<LocalProposal> {
        let raw: Option<String> = self
            .conn
            .query_row(
                "SELECT proposals FROM tally_local_messages WHERE id = ?1",
                params![message],
                |r| r.get(0),
            )
            .ok()
            .flatten();
        let mut list: Vec<Value> = raw
            .and_then(|r| serde_json::from_str(&r).ok())
            .unwrap_or_default();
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
        self.conn.execute(
            "UPDATE tally_local_messages SET proposals = ?2 WHERE id = ?1",
            params![message, Value::Array(list).to_string()],
        )?;
        Ok(was)
    }

    fn forget_local_tally_thread(&self, id: &str) -> Result<()> {
        self.conn.execute(
            "DELETE FROM tally_local_messages WHERE thread_id = ?1",
            params![id],
        )?;
        self.conn
            .execute("DELETE FROM tally_local_threads WHERE id = ?1", params![id])?;
        Ok(())
    }

    fn reopen_local_proposal(&self, message: &str, index: u32) -> Result<()> {
        let raw: Option<String> = self
            .conn
            .query_row(
                "SELECT proposals FROM tally_local_messages WHERE id = ?1",
                params![message],
                |r| r.get(0),
            )
            .ok()
            .flatten();
        let mut list: Vec<Value> = raw
            .and_then(|r| serde_json::from_str(&r).ok())
            .unwrap_or_default();
        if let Some(p) = list.get_mut(usize::try_from(index).unwrap_or(usize::MAX)) {
            p["state"] = json!("open");
        }
        self.conn.execute(
            "UPDATE tally_local_messages SET proposals = ?2 WHERE id = ?1",
            params![message, Value::Array(list).to_string()],
        )?;
        Ok(())
    }

    /// Every local conversation, for the export: threads with their
    /// messages, oldest message first.
    pub(crate) fn local_tally_export(&self) -> Result<Value> {
        let threads = self.local_tally_threads()?;
        let mut out = Vec::with_capacity(threads.len());
        for t in threads {
            let messages: Vec<Value> = self
                .local_tally_lines(&t.id)?
                .into_iter()
                .map(|(role, content)| json!({ "role": role, "content": content }))
                .collect();
            out.push(json!({
                "id": t.id, "title": t.title, "updated_at": t.updated_at, "messages": messages,
            }));
        }
        Ok(Value::Array(out))
    }
}

impl Core {
    fn tally_here(&self) -> Result<()> {
        if self.remote.domain() == "invest" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    /// Where Tally thinks on this device: `dutiva` (the default), `device`
    /// or `own`.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product; a vault read.
    pub fn tally_brain(&self) -> Result<String> {
        self.tally_here()?;
        let kept = self.db().meta_get(BRAIN_KEY)?;
        Ok(kept
            .filter(|b| matches!(b.as_str(), "device" | "own"))
            .unwrap_or_else(|| "dutiva".to_owned()))
    }

    /// Chooses where Tally thinks: one of [`TALLY_BRAINS`]. `own` needs
    /// the holder's model kept first.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `unknown_brain`, or `no_own_model` for
    /// `own` without one; a vault write.
    pub fn set_tally_brain(&self, brain: &str) -> Result<()> {
        self.tally_here()?;
        if !TALLY_BRAINS.contains(&brain) {
            return Err(CoreError::Rejected("unknown_brain".into()));
        }
        if brain == "own" && self.tally_own_model()?.is_none() {
            return Err(CoreError::Rejected("no_own_model".into()));
        }
        self.db().meta_set(BRAIN_KEY, Some(brain))
    }

    /// The holder's own model, if one is kept.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product; a vault read.
    pub fn tally_own_model(&self) -> Result<Option<TallyOwnModel>> {
        self.tally_here()?;
        let db = self.db();
        let (Some(url), Some(model)) = (db.meta_get(URL_KEY)?, db.meta_get(MODEL_KEY)?) else {
            return Ok(None);
        };
        let cloud = chat_base(&url).is_ok_and(|(_, c)| c);
        Ok(Some(TallyOwnModel {
            url,
            model,
            has_key: db.meta_get(KEY_KEY)?.is_some_and(|k| !k.is_empty()),
            cloud,
        }))
    }

    /// Keeps the holder's own model: its address ([`chat_base`]), its
    /// name, and their key (`Some("")` forgets it; `None` keeps the one
    /// kept for the same address). A new address forgets the old key.
    ///
    /// # Errors
    /// The address's refusals; [`CoreError::InvalidMessage`] for an empty
    /// model name; a vault write.
    pub fn set_tally_own_model(&self, url: &str, model: &str, key: Option<String>) -> Result<()> {
        self.tally_here()?;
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

    /// Forgets the holder's own model and its key; Tally goes back to
    /// Dutiva's server if she was on it. Conversations stay.
    ///
    /// # Errors
    /// A vault write.
    pub fn clear_tally_own_model(&self) -> Result<()> {
        self.tally_here()?;
        let db = self.db();
        for k in [URL_KEY, MODEL_KEY, KEY_KEY] {
            db.meta_set(k, None)?;
        }
        if db.meta_get(BRAIN_KEY)?.as_deref() == Some("own") {
            db.meta_set(BRAIN_KEY, None)?;
        }
        Ok(())
    }

    /// The models an address serves (`GET {base}/models`), sorted. `key`
    /// is used as given (`None`: the one kept for that address).
    ///
    /// # Errors
    /// The address's refusals; `Rejected` `needs_key` when it refuses
    /// without one; [`CoreError::Offline`] when nothing answers.
    pub fn tally_own_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>> {
        self.tally_here()?;
        let (base, _) = chat_base(url)?;
        let key = match key {
            Some(k) => Some(k),
            None => self.kept_key_for(&base)?,
        };
        let mut req = Request::new(Method::Get, format!("{base}/models"));
        if let Some(k) = key.as_deref().filter(|k| !k.is_empty()) {
            req = req.header("Authorization", format!("Bearer {k}"));
        }
        let resp = Client::new(PROBE_TIMEOUT)
            .send(req)
            .map_err(|()| CoreError::Offline)?;
        match resp.status {
            200..=299 => Ok(model_names(&resp.json_value())),
            401 | 403 => Err(CoreError::Rejected("needs_key".into())),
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

    /// Builds a turn for a model that isn't Dutiva's. The crisis rule
    /// runs first, over the words and the thread's recent turns: a crisis
    /// turn is `crisis` with no lines. Otherwise: Tally's rules and the
    /// portfolio's context, the conversation's last turns, then the words.
    ///
    /// # Errors
    /// `Rejected`: `empty_message`, `message_too_long`,
    /// `thread_not_found`; [`CoreError::InvalidMessage`] for another
    /// language or product.
    pub fn tally_local_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<TallyLocalTurn> {
        self.tally_here()?;
        if !matches!(lang, "en" | "fr") {
            return Err(CoreError::InvalidMessage);
        }
        let text = checked_text(text)?;
        let history = match thread_id {
            Some(t) => {
                let db = self.db();
                if !is_local_thread(t) || !db.local_tally_thread_exists(t)? {
                    return Err(CoreError::Rejected("thread_not_found".into()));
                }
                db.local_tally_lines(t)?
            }
            None => Vec::new(),
        };
        let theirs: Vec<String> = history
            .iter()
            .filter(|(role, _)| role == "user")
            .map(|(_, c)| c.clone())
            .collect();
        let signal = turn_signal(text, &theirs);
        if signal.any() {
            return Ok(TallyLocalTurn {
                kind: "crisis".into(),
                others: signal.others && !signal.self_harm,
                lines: Vec::new(),
            });
        }
        let mut lines = vec![ChatLine {
            role: "system".into(),
            content: self.local_system(lang),
        }];
        let skip = history.len().saturating_sub(HISTORY);
        for (role, content) in &history[skip..] {
            lines.push(ChatLine {
                role: role.clone(),
                content: content.clone(),
            });
        }
        lines.push(ChatLine {
            role: "user".into(),
            content: text.to_owned(),
        });
        Ok(TallyLocalTurn {
            kind: "turn".into(),
            others: false,
            lines,
        })
    }

    /// Files a device model's reply to `text` in `thread_id` (a new
    /// conversation when none), kept on this device only. A reasoning
    /// model's working is dropped.
    ///
    /// # Errors
    /// `Rejected`: `thread_not_found`; [`CoreError::Server`] `local_empty`
    /// for an empty reply; a vault write.
    pub fn tally_local_answer(
        &self,
        thread_id: Option<&str>,
        text: &str,
        reply: &str,
    ) -> Result<TallySent> {
        self.tally_here()?;
        let text = checked_text(text)?;
        let reply: String = strip_thinking(reply).chars().take(REPLY_MAX).collect();
        if reply.trim().is_empty() {
            return Err(CoreError::Server("local_empty".into()));
        }
        let db = self.db();
        if let Some(t) = thread_id
            && (!is_local_thread(t) || !db.local_tally_thread_exists(t)?)
        {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        let (reply, proposals) = lift_proposals(reply.trim());
        if reply.is_empty() {
            return Err(CoreError::Server("local_empty".into()));
        }
        let id = db.local_tally_file(thread_id, text, &reply, &proposals)?;
        Ok(TallySent {
            kind: "reply".into(),
            thread_id: Some(id),
            others: false,
        })
    }

    /// Forgets one conversation kept on this device.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found` for a server thread; a vault write.
    pub fn forget_tally_thread(&self, thread_id: &str) -> Result<()> {
        self.tally_here()?;
        if !is_local_thread(thread_id) {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        self.db().forget_local_tally_thread(thread_id)
    }

    /// What a local Tally proposed in one conversation, oldest first.
    ///
    /// # Errors
    /// A vault read.
    pub fn tally_local_proposals(&self, thread_id: &str) -> Result<Vec<LocalProposal>> {
        self.tally_here()?;
        if !is_local_thread(thread_id) {
            return Ok(Vec::new());
        }
        self.db().local_tally_proposals(thread_id)
    }

    /// The holder's say on one proposal. Keeping a fact writes it as a
    /// memory the holder keeps now (confirmed, synced, readable by the
    /// assistant, its provenance the conversation). Keeping a symbol only
    /// marks it: the app adds it through the watchlist, whose server
    /// checks it. Dismissing applies nothing.
    ///
    /// # Errors
    /// `Rejected`: `proposal_not_found`, `proposal_settled`; a memory's
    /// own refusals; a vault write.
    pub fn settle_tally_proposal(&self, message_id: &str, index: u32, keep: bool) -> Result<()> {
        self.tally_here()?;
        let state = if keep { "kept" } else { "dismissed" };
        let was = self.db().settle_local_proposal(message_id, index, state)?;
        #[cfg(feature = "memory")]
        if keep && was.kind == "memory" {
            let provenance = json!([{ "kind": "tally_local", "message_id": message_id }]);
            if let Err(e) = self
                .db()
                .keep_proposed_memory("invest", &was.value, false, &provenance)
            {
                // Nothing kept: the proposal stays open.
                let _ = self.db().reopen_local_proposal(message_id, index);
                return Err(e);
            }
        }
        #[cfg(not(feature = "memory"))]
        let _ = was;
        Ok(())
    }

    /// One turn with the holder's own model (`own`), called from
    /// `tally_send`.
    pub(crate) fn own_tally_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<TallySent> {
        let turn = self.tally_local_turn(thread_id, text, lang)?;
        if turn.kind == "crisis" {
            return Ok(TallySent {
                kind: "crisis".into(),
                thread_id: None,
                others: turn.others,
            });
        }
        let model = self
            .tally_own_model()?
            .ok_or_else(|| CoreError::Rejected("no_own_model".into()))?;
        // Checked again at every call: an address kept by an older build
        // still has to pass today's rule.
        let (base, _) = chat_base(&model.url)?;
        let key = self.db().meta_get(KEY_KEY)?;
        let messages: Vec<Value> = turn
            .lines
            .iter()
            .map(|l| json!({ "role": l.role, "content": l.content }))
            .collect();
        let mut req = Request::new(Method::Post, format!("{base}/chat/completions")).json(&json!({
            "model": model.model,
            "messages": messages,
            "stream": false,
            "temperature": 0.4,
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
        let body = resp.json_value();
        let reply = body["choices"][0]["message"]["content"]
            .as_str()
            .or_else(|| body["message"]["content"].as_str())
            .unwrap_or_default()
            .to_owned();
        self.tally_local_answer(thread_id, text, &reply)
    }

    /// Tally's rules, then what she may know: the portfolio as last
    /// synced (shares, not amounts), the Charter's read, the memories the
    /// holder lets the assistant read.
    fn local_system(&self, lang: &str) -> String {
        let fr = lang == "fr";
        let mut s = String::from(if fr {
            TALLY_LOCAL_PROMPT_FR
        } else {
            TALLY_LOCAL_PROMPT_EN
        });
        if let Ok(p) = self.portfolio() {
            let _ = write!(
                s,
                "{} {}, {}) :",
                if fr {
                    "\n\nLe portefeuille (dernière synchronisation"
                } else {
                    "\n\nThe portfolio (last sync"
                },
                p.read_at.as_deref().unwrap_or("—"),
                p.base_currency
            );
            if p.holdings.is_empty() {
                s.push_str(if fr {
                    "\n- Aucun placement."
                } else {
                    "\n- No holdings."
                });
            }
            for h in p.holdings.iter().take(HOLDINGS) {
                let _ = write!(s, "\n- {} ({})", h.symbol, h.name);
                if let Some(share) = &h.share_pct {
                    let of = if fr {
                        "du portefeuille"
                    } else {
                        "of the portfolio"
                    };
                    let _ = write!(s, ", {share} % {of}");
                }
                if let Some(target) = &h.target_pct {
                    let _ = write!(s, ", {} {target} %", if fr { "cible" } else { "target" });
                }
                let _ = write!(s, ", {}", h.asset_class);
            }
        }
        #[cfg(feature = "charter")]
        if let Ok(c) = self.charter(&now_rfc3339())
            && c.state != "none"
        {
            let _ = write!(
                s,
                "\n\n{} {}",
                if fr {
                    "La charte de la personne, lue par le serveur :"
                } else {
                    "The holder's Charter, as the server read it:"
                },
                c.state
            );
            for m in c.monitors.iter().filter(|m| m.status != "on_track").take(8) {
                let _ = write!(
                    s,
                    "\n- {}{}{}: {} ({} {})",
                    m.key,
                    if m.subject.is_some() { " " } else { "" },
                    m.subject.as_deref().unwrap_or_default(),
                    m.status,
                    m.now.as_deref().unwrap_or("—"),
                    m.limit
                );
            }
        }
        #[cfg(feature = "memory")]
        {
            let memories: Vec<String> = self
                .db()
                .assistant_context(MEMORIES)
                .unwrap_or_default()
                .into_iter()
                .map(|m| m.text)
                .collect();
            if !memories.is_empty() {
                s.push_str(if fr {
                    "\n\nCe que la personne vous permet de lire (ses propres mots) :"
                } else {
                    "\n\nWhat the holder lets you read (their own words):"
                });
                for m in &memories {
                    s.push_str("\n- ");
                    s.push_str(m);
                }
            }
        }
        s
    }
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
}

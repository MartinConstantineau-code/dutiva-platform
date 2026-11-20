//! The member's own choices about where Mira thinks and where their
//! words are kept ([ADR-0012](../../../docs/adr/0012-wellness-own-model-own-storage.md)).
//!
//! **Mira's mind.** By default Mira is the product's server (`mira-chat`,
//! invite-only for now: ADR-0011). A member may instead point her at a
//! model of their own, running on their device or their home network
//! (Ollama, LM Studio: anything that speaks the `OpenAI` chat API). Then:
//! - the conversation is kept in this vault, never on Dutiva's server;
//! - the model is called from here, with Mira's own rules
//!   ([`LOCAL_PROMPT_EN`] / [`LOCAL_PROMPT_FR`]), the conversation and only
//!   the memories the member lets Mira read;
//! - a crisis turn never reaches it: the device's rule marks the turn, and
//!   the fixed reply (the server's own words) and the help card answer;
//! - only a private address is accepted (localhost, the device, the home
//!   network), so no words go to a third party's cloud and no provider
//!   key ever sits in a client (AGENTS.md rule 5). A token for the
//!   member's own server may be kept; it stays in this encrypted vault.
//!
//! **Where the words are kept.** `synced` (the default) sends the
//! member's own records to the product's server, as always; `device`
//! keeps them on this device only: nothing personal is pushed or pulled,
//! and what is queued waits, so turning sync back on sends it. (A server
//! of the member's own is a different backend for the whole app, chosen
//! before the core opens; nothing here changes for it.)

use std::time::Duration;

use rusqlite::{OptionalExtension, params};
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::error::{CoreError, Result};
use crate::http::{Client, Method, Request};
use crate::mira::{MiraEvent, MiraMessage, MiraPage, MiraThreadSummary};
use crate::safety::{CrisisSignal, crisis_signal, crisis_window};
use crate::store::Store;

const BRAIN_KEY: &str = "mira_brain";
const URL_KEY: &str = "local_model_url";
const MODEL_KEY: &str = "local_model_name";
const TOKEN_KEY: &str = "local_model_token";
const STORAGE_KEY: &str = "storage_mode";

/// How long a local model may take to answer (a laptop's CPU is slow).
const ANSWER_TIMEOUT: Duration = Duration::from_secs(180);
/// How long finding a model may take: a local server answers at once.
const PROBE_TIMEOUT: Duration = Duration::from_secs(4);
/// Turns of the conversation the model sees.
const HISTORY: usize = 24;
/// Memories the model sees, at most.
#[cfg(feature = "memory")]
const MEMORIES: u32 = 40;
/// Messages per page, as the server's.
const PAGE: usize = 50;

/// Where a member's own model usually listens: Ollama, then LM Studio,
/// then the common llama.cpp / vLLM / Jan port. The app tries these when
/// the member asks it to find their model.
pub const LOCAL_MODEL_SUGGESTIONS: [&str; 4] = [
    "http://localhost:11434",
    "http://localhost:1234",
    "http://localhost:8080",
    "http://localhost:1337",
];

/// The member's own model, as kept (the token itself never leaves the
/// vault through this view).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalModel {
    /// The server's base address, e.g. `http://localhost:11434`.
    pub url: String,
    /// The model's name on that server, e.g. `llama3.2`.
    pub model: String,
    /// Whether an access token is kept for it.
    pub has_token: bool,
}

/// Mira's rules for a model of the member's own: the product's prompt,
/// shortened for a small model, with the same hard lines. A crisis turn
/// never reaches it, so it carries no crisis route of its own beyond the
/// standing line.
pub const LOCAL_PROMPT_EN: &str = "You are Mira, the gentle companion inside Dutiva Wellness, a private, non-clinical self-tracking space. You are software, not a person, not a therapist, not a crisis service. You run on the member's own computer.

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
pub const LOCAL_PROMPT_FR: &str = "Tu es Mira, la compagne bienveillante de Dutiva Bien-être, un espace privé et non clinique pour suivre son quotidien. Tu es un logiciel, pas une personne, pas une thérapeute, pas un service de crise. Tu fonctionnes sur l’ordinateur du membre.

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

/// The base address of a model server, if it is private: `http` or
/// `https`, on localhost, a loopback or link-local address, a home
/// network's (10/8, 172.16/12, 192.168/16, `fc00::/7`) or a `.local` name.
/// A trailing `/` or `/v1` is dropped.
///
/// # Errors
/// [`CoreError::Rejected`] `not_private` for any other address, and
/// `bad_address` for one that isn't an address at all.
pub fn private_endpoint(url: &str) -> Result<String> {
    let url = url.trim();
    let (scheme, rest) = url
        .split_once("://")
        .ok_or_else(|| CoreError::Rejected("bad_address".into()))?;
    if !matches!(scheme.to_ascii_lowercase().as_str(), "http" | "https") {
        return Err(CoreError::Rejected("bad_address".into()));
    }
    let authority = rest.split(['/', '?', '#']).next().unwrap_or_default();
    if authority.is_empty() || authority.contains('@') {
        return Err(CoreError::Rejected("bad_address".into()));
    }
    let host = if let Some(v6) = authority.strip_prefix('[') {
        v6.split(']')
            .next()
            .unwrap_or_default()
            .to_ascii_lowercase()
    } else {
        authority
            .rsplit_once(':')
            .map_or(authority, |(h, port)| {
                if port.chars().all(|c| c.is_ascii_digit()) {
                    h
                } else {
                    authority
                }
            })
            .to_ascii_lowercase()
    };
    if !private_host(&host) {
        return Err(CoreError::Rejected("not_private".into()));
    }
    let path = &rest[authority.len()..];
    let mut base = format!(
        "{}://{}{path}",
        scheme.to_ascii_lowercase(),
        authority.to_ascii_lowercase()
    );
    while base.ends_with('/') {
        base.pop();
    }
    if let Some(stripped) = base.strip_suffix("/v1") {
        base = stripped.to_owned();
    }
    Ok(base)
}

fn private_host(host: &str) -> bool {
    if host == "localhost"
        || host.ends_with(".localhost")
        // An mDNS name (`my-pc.local`); `host` is already lowercase.
        || host.rsplit_once('.').is_some_and(|(_, tld)| tld == "local")
    {
        return true;
    }
    if let Ok(ip) = host.parse::<std::net::Ipv4Addr>() {
        return ip.is_loopback() || ip.is_private() || ip.is_link_local();
    }
    if let Ok(ip) = host.parse::<std::net::Ipv6Addr>() {
        let first = ip.segments()[0];
        return ip.is_loopback() || (first & 0xfe00) == 0xfc00 || (first & 0xffc0) == 0xfe80;
    }
    false
}

/// What a member's message and the thread's recent turns signal, as the
/// app's own check does: the words alone, or the window's merged flags.
fn turn_signal(message: &str, recent: &[String]) -> CrisisSignal {
    let own = crisis_signal(message);
    if own.any() {
        return own;
    }
    let mut merged = CrisisSignal {
        self_harm: false,
        others: false,
    };
    for t in recent.iter().rev().take(crisis_window()) {
        let s = crisis_signal(t);
        merged.self_harm |= s.self_harm;
        merged.others |= s.others;
    }
    merged
}

impl Store {
    fn local_threads(&self) -> Result<Vec<MiraThreadSummary>> {
        let mut stmt = self.conn.prepare(
            "SELECT t.id, t.title, t.last_at,
               (SELECT content FROM local_mira_messages m WHERE m.thread_id = t.id
                  ORDER BY m.created_at DESC, m.rowid DESC LIMIT 1),
               (SELECT role FROM local_mira_messages m WHERE m.thread_id = t.id
                  ORDER BY m.created_at DESC, m.rowid DESC LIMIT 1)
             FROM local_mira_threads t ORDER BY t.last_at DESC",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok(MiraThreadSummary {
                id: r.get(0)?,
                title: r.get(1)?,
                last_at: r.get(2)?,
                preview: r
                    .get::<_, Option<String>>(3)?
                    .map(|p| p.chars().take(140).collect()),
                preview_role: r.get(4)?,
                has_photo: false,
            })
        })?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }

    fn local_new_thread(&self) -> Result<String> {
        let id = Uuid::new_v4().to_string();
        let now = now_rfc3339();
        self.conn.execute(
            "INSERT INTO local_mira_threads (id, title, created_at, last_at) VALUES (?1, NULL, ?2, ?2)",
            params![id, now],
        )?;
        Ok(id)
    }

    fn local_newest_thread(&self) -> Result<Option<String>> {
        Ok(self
            .conn
            .query_row(
                "SELECT id FROM local_mira_threads ORDER BY last_at DESC LIMIT 1",
                [],
                |r| r.get(0),
            )
            .optional()?)
    }

    fn local_thread_exists(&self, id: &str) -> Result<bool> {
        Ok(self
            .conn
            .query_row(
                "SELECT 1 FROM local_mira_threads WHERE id = ?1",
                [id],
                |_| Ok(()),
            )
            .optional()?
            .is_some())
    }

    fn local_messages(&self, thread: &str) -> Result<Vec<MiraMessage>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, role, content, created_at FROM local_mira_messages
             WHERE thread_id = ?1 ORDER BY created_at, rowid",
        )?;
        let rows = stmt.query_map([thread], |r| {
            Ok(MiraMessage {
                id: r.get(0)?,
                role: r.get(1)?,
                content: r.get(2)?,
                created_at: r.get(3)?,
                proposals: Vec::new(),
                image_count: 0,
                sources: Vec::new(),
            })
        })?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }

    fn local_add_message(
        &self,
        thread: &str,
        role: &str,
        content: &str,
        crisis: bool,
    ) -> Result<String> {
        let id = Uuid::new_v4().to_string();
        let now = now_rfc3339();
        self.conn.execute(
            "INSERT INTO local_mira_messages (id, thread_id, role, content, created_at, crisis)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            params![id, thread, role, content, now, crisis],
        )?;
        self.conn.execute(
            "UPDATE local_mira_threads SET last_at = ?2 WHERE id = ?1",
            params![thread, now],
        )?;
        Ok(id)
    }

    fn local_delete_thread(&self, id: &str) -> Result<()> {
        self.conn
            .execute("DELETE FROM local_mira_messages WHERE thread_id = ?1", [id])?;
        self.conn
            .execute("DELETE FROM local_mira_threads WHERE id = ?1", [id])?;
        Ok(())
    }

    fn local_rename(&self, id: &str, title: Option<&str>) -> Result<()> {
        self.conn.execute(
            "UPDATE local_mira_threads SET title = ?2 WHERE id = ?1",
            params![id, title],
        )?;
        Ok(())
    }

    /// Takes back a member message and everything after it in its thread;
    /// returns its words.
    fn local_take_back(&self, thread: &str, message: &str) -> Result<String> {
        let (words, at): (String, String) = self
            .conn
            .query_row(
                "SELECT content, created_at FROM local_mira_messages
                 WHERE id = ?1 AND thread_id = ?2 AND role = 'member'",
                params![message, thread],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?
            .ok_or(CoreError::InvalidMessage)?;
        let row: i64 = self.conn.query_row(
            "SELECT rowid FROM local_mira_messages WHERE id = ?1",
            [message],
            |r| r.get(0),
        )?;
        self.conn.execute(
            "DELETE FROM local_mira_messages WHERE thread_id = ?1
               AND (created_at > ?2 OR (created_at = ?2 AND rowid >= ?3))",
            params![thread, at, row],
        )?;
        Ok(words)
    }

    fn local_set_feedback(&self, message: &str, signal: Option<&str>) -> Result<()> {
        self.conn.execute(
            "UPDATE local_mira_messages SET signal = ?2 WHERE id = ?1 AND role = 'mira'",
            params![message, signal],
        )?;
        Ok(())
    }

    fn local_feedback(&self, ids: &[String]) -> Result<Vec<(String, String)>> {
        let mut out = Vec::new();
        for id in ids {
            if let Some(s) = self
                .conn
                .query_row(
                    "SELECT signal FROM local_mira_messages WHERE id = ?1 AND signal IS NOT NULL",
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

    /// Forgets every conversation kept with the member's own model.
    fn local_forget_all(&self) -> Result<()> {
        self.conn.execute("DELETE FROM local_mira_messages", [])?;
        self.conn.execute("DELETE FROM local_mira_threads", [])?;
        Ok(())
    }
}

impl Core {
    // ── Settings ──────────────────────────────────────────────────────

    /// Which mind answers: `dutiva` (the product's server, the default) or
    /// `local` (the member's own model).
    ///
    /// # Errors
    /// A vault read failing.
    pub fn mira_brain(&self) -> Result<String> {
        Ok(match self.db().meta_get(BRAIN_KEY)?.as_deref() {
            Some("local") => "local",
            _ => "dutiva",
        }
        .to_owned())
    }

    /// Whether the member's own model answers now.
    pub(crate) fn mira_local(&self) -> bool {
        self.mira_brain().is_ok_and(|b| b == "local")
    }

    /// Chooses Mira's mind. `local` needs a model kept
    /// ([`Core::set_local_model`]).
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `unknown_brain`, or `no_local_model` when
    /// none is kept; a vault write failing.
    pub fn set_mira_brain(&self, brain: &str) -> Result<()> {
        match brain {
            "dutiva" => self.db().meta_set(BRAIN_KEY, None),
            "local" => {
                if self.local_model()?.is_none() {
                    return Err(CoreError::Rejected("no_local_model".into()));
                }
                self.db().meta_set(BRAIN_KEY, Some("local"))
            }
            _ => Err(CoreError::Rejected("unknown_brain".into())),
        }
    }

    /// The member's own model, if one is kept.
    ///
    /// # Errors
    /// A vault read failing.
    pub fn local_model(&self) -> Result<Option<LocalModel>> {
        let db = self.db();
        let (Some(url), Some(model)) = (db.meta_get(URL_KEY)?, db.meta_get(MODEL_KEY)?) else {
            return Ok(None);
        };
        Ok(Some(LocalModel {
            url,
            model,
            has_token: db.meta_get(TOKEN_KEY)?.is_some_and(|t| !t.is_empty()),
        }))
    }

    /// Keeps the member's own model: its server's address (private only),
    /// the model's name, and an access token if that server wants one
    /// (`None` keeps the one already kept, `Some("")` forgets it).
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `not_private` / `bad_address`
    /// ([`private_endpoint`]); [`CoreError::InvalidMessage`] for an empty
    /// or overlong model name; a vault write failing.
    pub fn set_local_model(&self, url: &str, model: &str, token: Option<String>) -> Result<()> {
        let base = private_endpoint(url)?;
        let model = model.trim();
        if model.is_empty() || model.chars().count() > 200 {
            return Err(CoreError::InvalidMessage);
        }
        let db = self.db();
        db.meta_set(URL_KEY, Some(&base))?;
        db.meta_set(MODEL_KEY, Some(model))?;
        if let Some(t) = token {
            let t = t.trim();
            db.meta_set(TOKEN_KEY, (!t.is_empty()).then_some(t))?;
        }
        Ok(())
    }

    /// Forgets the member's own model; Mira goes back to the product's
    /// mind. The conversations kept with it stay unless `forget_talks`.
    ///
    /// # Errors
    /// A vault write failing.
    pub fn clear_local_model(&self, forget_talks: bool) -> Result<()> {
        let db = self.db();
        for k in [BRAIN_KEY, URL_KEY, MODEL_KEY, TOKEN_KEY] {
            db.meta_set(k, None)?;
        }
        if forget_talks {
            db.local_forget_all()?;
        }
        Ok(())
    }

    /// Asks a model server what it offers: its models' names. Tries the
    /// `OpenAI` listing (`/v1/models`), then Ollama's (`/api/tags`).
    /// `token` is used as given (`None`: the kept one, for its own server).
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `not_private` / `bad_address`, or
    /// `needs_token` when the server refuses without one;
    /// [`CoreError::Offline`] when nothing answers there.
    pub fn local_model_probe(&self, url: &str, token: Option<String>) -> Result<Vec<String>> {
        let base = private_endpoint(url)?;
        let token = match token {
            Some(t) => Some(t),
            None => self.kept_token_for(&base)?,
        };
        let client = Client::new(PROBE_TIMEOUT);
        let get = |path: &str| {
            let mut req = Request::new(Method::Get, format!("{base}{path}"));
            if let Some(t) = token.as_deref().filter(|t| !t.is_empty()) {
                req = req.header("Authorization", format!("Bearer {t}"));
            }
            client.send(req).map_err(|()| CoreError::Offline)
        };
        let resp = get("/v1/models")?;
        match resp.status {
            401 | 403 => return Err(CoreError::Rejected("needs_token".into())),
            200..=299 => {
                let names = model_names(&resp.json_value());
                if !names.is_empty() {
                    return Ok(names);
                }
            }
            _ => {}
        }
        let resp = get("/api/tags")?;
        match resp.status {
            401 | 403 => Err(CoreError::Rejected("needs_token".into())),
            200..=299 => Ok(model_names(&resp.json_value())),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    fn kept_token_for(&self, base: &str) -> Result<Option<String>> {
        let db = self.db();
        if db.meta_get(URL_KEY)?.as_deref() == Some(base) {
            db.meta_get(TOKEN_KEY)
        } else {
            Ok(None)
        }
    }

    /// Where the member's own records are kept: `synced` (the default) or
    /// `device` (this device only: nothing personal is pushed or pulled).
    ///
    /// # Errors
    /// A vault read failing.
    pub fn storage_mode(&self) -> Result<String> {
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
    pub fn set_storage_mode(&self, mode: &str) -> Result<()> {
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
    pub fn cloud_ai_access(&self) -> Result<bool> {
        let session = self.fresh_session()?;
        let ask = |tok: &str| self.remote.rpc(tok, "my_ai_access", &json!({}));
        let v = match ask(&session.access_token) {
            Err(CoreError::SignedOut) => ask(&self.renew(&session)?.access_token),
            other => other,
        }?;
        Ok(v.as_bool().unwrap_or(false))
    }

    // ── Mira's conversation, kept here ────────────────────────────────

    pub(crate) fn local_mira_thread(&self) -> Result<String> {
        let db = self.db();
        match db.local_newest_thread()? {
            Some(id) => Ok(id),
            None => db.local_new_thread(),
        }
    }

    pub(crate) fn local_mira_threads(&self) -> Result<Vec<MiraThreadSummary>> {
        self.db().local_threads()
    }

    pub(crate) fn local_mira_new_thread(&self) -> Result<String> {
        self.db().local_new_thread()
    }

    pub(crate) fn local_mira_delete_thread(&self, id: &str) -> Result<()> {
        self.db().local_delete_thread(id)
    }

    pub(crate) fn local_mira_rename(&self, id: &str, title: &str) -> Result<()> {
        let t = title.trim();
        self.db().local_rename(id, (!t.is_empty()).then_some(t))
    }

    pub(crate) fn local_mira_messages(
        &self,
        thread: &str,
        before: Option<&str>,
    ) -> Result<MiraPage> {
        let all = self.db().local_messages(thread)?;
        let end = match before {
            Some(b) => all.iter().position(|m| m.id == b).unwrap_or(all.len()),
            None => all.len(),
        };
        let start = end.saturating_sub(PAGE);
        Ok(MiraPage {
            messages: all[start..end].to_vec(),
            has_more: start > 0,
        })
    }

    pub(crate) fn local_mira_take_back(&self, thread: &str, message: &str) -> Result<String> {
        self.db().local_take_back(thread, message)
    }

    pub(crate) fn local_mira_feedback(&self, message: &str, signal: &str) -> Result<()> {
        let s = match signal {
            "helpful" | "unhelpful" => Some(signal),
            "" | "none" => None,
            _ => return Err(CoreError::InvalidMessage),
        };
        self.db().local_set_feedback(message, s)
    }

    pub(crate) fn local_mira_feedback_for(&self, ids: &[String]) -> Result<Vec<(String, String)>> {
        self.db().local_feedback(ids)
    }

    /// One turn with the member's own model. The member's words are kept
    /// first; a crisis turn gets the fixed reply and never reaches the
    /// model; anything else goes to the model with Mira's rules.
    pub(crate) fn local_mira_send(
        &self,
        thread: &str,
        message: &str,
        lang: &str,
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<bool> {
        let (history, member_id) = {
            let db = self.db();
            if !db.local_thread_exists(thread)? {
                return Err(CoreError::Rejected("thread_not_found".into()));
            }
            let history = db.local_messages(thread)?;
            let recent: Vec<String> = history.iter().map(|m| m.content.clone()).collect();
            let signal = turn_signal(message, &recent);
            let id = db.local_add_message(thread, "member", message, signal.any())?;
            if signal.any() {
                drop(db);
                return self.local_fixed(thread, &id, &crisis_reply(lang, signal), true, on_event);
            }
            (history, id)
        };
        if !on_event(MiraEvent::Member {
            message_id: member_id.clone(),
        }) {
            return Ok(false);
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
        let reply = match self.ask_local_model(lang, &history, message, Some(&mut piece)) {
            Ok(r) => r,
            Err(e) => {
                // The member's words come back to the composer, as a failed
                // server turn's do.
                let _ = self.db().local_take_back(thread, &member_id);
                return Err(e);
            }
        };
        let id = self.db().local_add_message(thread, "mira", &reply, false)?;
        if stopped {
            return Ok(false);
        }
        // Streamed: the saved reply (its thinking dropped, trimmed) replaces
        // what streamed; whole: it is the one piece.
        let last = if streamed {
            MiraEvent::Replace {
                text: reply,
                safety: false,
            }
        } else {
            MiraEvent::Delta {
                text: reply,
                safety: false,
            }
        };
        if !on_event(last) {
            return Ok(false);
        }
        on_event(MiraEvent::Done {
            message_id: id,
            proposals: Vec::new(),
        });
        Ok(true)
    }

    fn local_fixed(
        &self,
        thread: &str,
        member_id: &str,
        reply: &str,
        safety: bool,
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<bool> {
        let id = self.db().local_add_message(thread, "mira", reply, safety)?;
        if !on_event(MiraEvent::Member {
            message_id: member_id.to_owned(),
        }) {
            return Ok(false);
        }
        if !on_event(MiraEvent::Delta {
            text: reply.to_owned(),
            safety,
        }) {
            return Ok(false);
        }
        on_event(MiraEvent::Done {
            message_id: id,
            proposals: Vec::new(),
        });
        Ok(true)
    }

    /// A greeting from the member's own model: one short line, or `None`.
    pub(crate) fn local_mira_greeting(&self, lang: &str) -> Result<Option<String>> {
        let ask = if lang == "fr" {
            "Le membre vient d’ouvrir l’application. Écris une seule courte phrase d’accueil, chaleureuse, sans question, sans parler de surveillance."
        } else {
            "The member just opened the app. Write one short, warm greeting line, no question, nothing that sounds like watching them."
        };
        let line = self.ask_local_model(lang, &[], ask, None)?;
        let line = line.trim();
        Ok((!line.is_empty()).then(|| line.chars().take(280).collect()))
    }

    /// Asks the member's model. With [`on_piece`], on a device, the reply
    /// streams: each piece goes to it as the model writes (its thinking
    /// held back), and returning false stops the reply there; what had
    /// arrived is the reply. The whole reply, thinking dropped, comes back.
    fn ask_local_model(
        &self,
        lang: &str,
        history: &[MiraMessage],
        message: &str,
        on_piece: Option<&mut dyn FnMut(&str) -> bool>,
    ) -> Result<String> {
        // The browser's core reads a response only whole.
        let on_piece = if cfg!(target_arch = "wasm32") {
            None
        } else {
            on_piece
        };
        let model = self
            .local_model()?
            .ok_or_else(|| CoreError::Rejected("no_local_model".into()))?;
        // Checked again at every call: an address kept by an older build
        // still has to be private.
        let base = private_endpoint(&model.url)?;
        let token = self.db().meta_get(TOKEN_KEY)?;
        let mut system = String::from(if lang == "fr" {
            LOCAL_PROMPT_FR
        } else {
            LOCAL_PROMPT_EN
        });
        #[cfg(feature = "memory")]
        let memories: Vec<String> = self
            .db()
            .assistant_context(MEMORIES)
            .unwrap_or_default()
            .into_iter()
            .map(|m| m.text)
            .collect();
        #[cfg(not(feature = "memory"))]
        let memories: Vec<String> = Vec::new();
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
        let mut messages = vec![json!({ "role": "system", "content": system })];
        let skip = history.len().saturating_sub(HISTORY);
        for m in &history[skip..] {
            let role = if m.role == "member" {
                "user"
            } else {
                "assistant"
            };
            messages.push(json!({ "role": role, "content": m.content }));
        }
        messages.push(json!({ "role": "user", "content": message }));
        let mut req =
            Request::new(Method::Post, format!("{base}/v1/chat/completions")).json(&json!({
                "model": model.model,
                "messages": messages,
                "stream": on_piece.is_some(),
                "temperature": 0.7,
            }));
        if let Some(t) = token.as_deref().filter(|t| !t.is_empty()) {
            req = req.header("Authorization", format!("Bearer {t}"));
        }
        let resp = Client::new(ANSWER_TIMEOUT)
            .send(req)
            .map_err(|()| CoreError::Rejected("local_model_unreachable".into()))?;
        let status = resp.status;
        match status {
            200..=299 => {}
            401 | 403 => return Err(CoreError::Rejected("needs_token".into())),
            404 => return Err(CoreError::Rejected("local_model_missing".into())),
            s => return Err(CoreError::Server(format!("local_http_{s}"))),
        }
        if let Some(on_piece) = on_piece {
            let text = read_stream(resp.into_reader(), on_piece);
            let text = strip_thinking(&text);
            if text.is_empty() {
                return Err(CoreError::Server("local_empty".into()));
            }
            return Ok(text);
        }
        let body = resp.json_value();
        let text = body["choices"][0]["message"]["content"]
            .as_str()
            .or_else(|| body["message"]["content"].as_str())
            .unwrap_or_default()
            .trim()
            .to_owned();
        if text.is_empty() {
            return Err(CoreError::Server("local_empty".into()));
        }
        Ok(strip_thinking(&text))
    }
}

#[cfg(feature = "journal")]
impl Core {
    /// The week's letter from the member's own model: the last seven days
    /// as this device keeps them, only what the member lets Mira read (a
    /// check-in Mira may read, while the mood chart is open to her; a
    /// journal page shared with her, while the journal is), told as words,
    /// never scores. `None` when the week holds nothing she may read.
    pub(crate) fn local_letter(&self, day: time::Date, lang: &str) -> Result<Option<String>> {
        let from = (day - time::Duration::days(6)).to_string();
        let to = day.to_string();
        let fr = lang == "fr";
        let lines = self.week_lines(&from, &to, fr)?;
        if lines.is_empty() {
            return Ok(None);
        }
        let ask = if fr {
            format!(
                "Voici la semaine du membre (du {from} au {to}), seulement ce qu’il t’a permis de lire :
{}

Écris la lettre hebdomadaire de Mira : trois courts paragraphes — ce que la semaine a contenu (nomme les vraies choses, n’invente rien), une observation douce offerte avec prudence, une petite suggestion ou question pour la semaine qui vient. Pas de langage clinique, pas de diagnostic, pas d’émoji, pas de point d’exclamation, pas de listes ni de titres, 120 à 180 mots.",
                lines.join("
")
            )
        } else {
            format!(
                "Here is the member's week ({from} to {to}), only what they let you read:
{}

Write Mira's weekly letter: three short paragraphs — what the week held (name the real things, never invent), one gentle observation offered tentatively, one small suggestion or question to carry into next week. No clinical language, no diagnosis, no emoji, no exclamation marks, no lists or headers, 120 to 180 words.",
                lines.join("
")
            )
        };
        let letter = self.ask_local_model(lang, &[], &ask, None)?;
        let letter = letter.trim();
        Ok((!letter.is_empty()).then(|| letter.to_owned()))
    }

    /// The week's lines as the letter is told them (see [`Core::local_letter`]).
    fn week_lines(&self, from: &str, to: &str, fr: bool) -> Result<Vec<String>> {
        let words = |scale: [&'static str; 5], n: i64| {
            usize::try_from(n - 1)
                .ok()
                .and_then(|i| scale.get(i).copied())
        };
        let mood = if fr {
            ["en difficulté", "bas", "stable", "bien", "lumineux"]
        } else {
            ["struggling", "low", "steady", "good", "bright"]
        };
        let energy = if fr {
            ["vidé", "fatigué", "égal", "éveillé", "plein"]
        } else {
            ["drained", "tired", "even", "awake", "full"]
        };
        let mut lines = Vec::new();
        {
            let db = self.db();
            let open = |part: &str| -> Result<bool> {
                Ok(db
                    .conn
                    .query_row(
                        "SELECT allowed FROM journey_privacy WHERE part = ?1",
                        [part],
                        |r| r.get::<_, bool>(0),
                    )
                    .optional()?
                    .unwrap_or(true))
            };
            if open("mood_chart")? {
                let mut stmt = db.conn.prepare(
                    "SELECT day, mood, energy, note FROM checkins
                     WHERE day BETWEEN ?1 AND ?2 AND mira_reads = 1 ORDER BY day",
                )?;
                let rows = stmt.query_map(params![from, to], |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, Option<i64>>(1)?,
                        r.get::<_, Option<i64>>(2)?,
                        r.get::<_, Option<String>>(3)?,
                    ))
                })?;
                for row in rows {
                    let (d, m, e, note) = row?;
                    let mut parts = Vec::new();
                    if let Some(w) = m.and_then(|m| words(mood, m)) {
                        parts.push(if fr {
                            format!("humeur {w}")
                        } else {
                            format!("mood {w}")
                        });
                    }
                    if let Some(w) = e.and_then(|e| words(energy, e)) {
                        parts.push(if fr {
                            format!("énergie {w}")
                        } else {
                            format!("energy {w}")
                        });
                    }
                    if let Some(n) = note.filter(|n| !n.trim().is_empty()) {
                        parts.push(format!("« {} »", n.trim()));
                    }
                    if !parts.is_empty() {
                        lines.push(format!("{d} — {}", parts.join(", ")));
                    }
                }
            }
            if open("journal")? {
                let mut stmt = db.conn.prepare(
                    "SELECT substr(created_at, 1, 10), body FROM journal_entries
                     WHERE deleted = 0 AND shared_at IS NOT NULL
                       AND substr(created_at, 1, 10) BETWEEN ?1 AND ?2 ORDER BY created_at",
                )?;
                let rows = stmt.query_map(params![from, to], |r| {
                    Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                })?;
                for row in rows {
                    let (d, body) = row?;
                    let body: String = body.chars().take(600).collect();
                    lines.push(if fr {
                        format!("{d} — page du journal : « {body} »")
                    } else {
                        format!("{d} — journal page: “{body}”")
                    });
                }
            }
        }
        Ok(lines)
    }
}

/// Model names from an `OpenAI` listing (`data[].id`) or Ollama's
/// (`models[].name`), sorted, without duplicates.
fn model_names(v: &Value) -> Vec<String> {
    let mut names: Vec<String> = v["data"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|m| m["id"].as_str())
        .chain(
            v["models"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|m| m["name"].as_str().or_else(|| m["model"].as_str())),
        )
        .filter(|n| !n.is_empty() && !n.contains("embed"))
        .map(str::to_owned)
        .collect();
    names.sort();
    names.dedup();
    names
}

/// Reads an `OpenAI`-style stream (`data: {…}` lines, `data: [DONE]` at
/// the end), handing each piece of the reply to [`on_piece`] as it comes;
/// returns everything read. A reasoning model's `<think>…</think>` at the
/// start is held back from [`on_piece`] (it is its working, not its reply).
fn read_stream(
    body: Box<dyn std::io::Read + Send>,
    on_piece: &mut dyn FnMut(&str) -> bool,
) -> String {
    use std::io::BufRead;
    let mut all = String::new();
    let mut shown = 0usize;
    for line in std::io::BufReader::new(body).lines() {
        let Ok(line) = line else { break };
        let Some(data) = line.strip_prefix("data:") else {
            continue;
        };
        let data = data.trim();
        if data == "[DONE]" {
            break;
        }
        let Ok(v) = serde_json::from_str::<Value>(data) else {
            continue;
        };
        let piece = v["choices"][0]["delta"]["content"]
            .as_str()
            .or_else(|| v["message"]["content"].as_str())
            .unwrap_or_default();
        if piece.is_empty() {
            continue;
        }
        all.push_str(piece);
        // What may be shown: nothing while a leading <think> is open; after
        // it, everything past its close.
        let visible_from = if all.trim_start().starts_with("<think>") {
            match all.find("</think>") {
                Some(end) => end + "</think>".len(),
                None => continue,
            }
        } else if "<think>".starts_with(all.trim_start()) {
            // Could still become a <think>: wait for more.
            continue;
        } else {
            0
        };
        let start = shown.max(visible_from);
        if start < all.len() {
            // The reply's first words lose the blank lines a model leads with.
            let out = if shown == 0 {
                all[start..].trim_start()
            } else {
                &all[start..]
            };
            shown = all.len();
            if !out.is_empty() && !on_piece(out) {
                break;
            }
        }
    }
    all
}

/// A reasoning model's `<think>…</think>` is its working, not its reply.
fn strip_thinking(text: &str) -> String {
    let mut out = text.to_owned();
    while let (Some(a), Some(b)) = (out.find("<think>"), out.find("</think>")) {
        if b < a {
            break;
        }
        out.replace_range(a..b + "</think>".len(), "");
    }
    out.trim().to_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_private_addresses_are_kept() {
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
        assert_eq!(
            private_endpoint(" http://Localhost:1234/v1/ ").unwrap(),
            "http://localhost:1234"
        );
    }

    #[test]
    fn the_crisis_reply_is_the_servers_route() {
        let s = crisis_reply(
            "en",
            CrisisSignal {
                self_harm: true,
                others: false,
            },
        );
        assert!(s.starts_with("I’m really glad you told me."));
        assert!(s.contains("9\u{2011}8\u{2011}8"));
        let o = crisis_reply(
            "fr",
            CrisisSignal {
                self_harm: false,
                others: true,
            },
        );
        assert!(o.contains("911"));
    }

    #[test]
    fn names_and_thinking() {
        let v = json!({ "data": [{ "id": "llama3.2" }, { "id": "nomic-embed-text" }],
                        "models": [{ "name": "qwen3:4b" }, { "name": "llama3.2" }] });
        assert_eq!(model_names(&v), vec!["llama3.2", "qwen3:4b"]);
        assert_eq!(strip_thinking("<think>hmm</think>\nHello."), "Hello.");
    }
}

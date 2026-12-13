//! Paige, Press's assistant, on the one AI pattern (ADR-0018, ADR-0022
//! decision 5), and the server acts the desk asks for: resolving the review
//! queue and running the sweep.
//!
//! Where Paige thinks belongs to this device: `dutiva` (Press's `press-ai`,
//! the default, which grounds on the organization's desk under its row
//! security), `device` (a model on this device, run by the app between
//! [`Core::press_paige_local_turn`] and [`Core::press_paige_local_answer`])
//! or `own` (the member's own `OpenAI`-compatible model, their own key
//! allowed, kept in the vault and sent only there; called here).
//!
//! The crisis rule reads the words and the conversation's recent turns
//! first, on every place: a crisis turn reaches no model, is not sent, and
//! gets Press's fixed reply and the 988 card. A `device` or `own` model sees
//! Paige's rules, the conversation kept on this device and the member's
//! words; no desk record is put in its turn. Those conversations stay in the
//! vault, organization by organization, and sign-out wipes them.
//!
//! Paige never sends, posts or publishes: on `dutiva` her low-risk desk
//! writes come back with an undo, and consequential ones wait in the review
//! queue for a person ([`Core::press_resolve_suggestion`]).

use std::fmt::Write as _;
use std::time::Duration;

use serde::Deserialize;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::now_rfc3339;
use crate::brain::BrainSlot;
use crate::error::{CoreError, Result};
use crate::http::{Client, Method, Request};
use crate::model_api::{chat_base, model_names, strip_thinking, turn_signal};
use crate::press::{Kind, PressCoreRef, invalid};
use crate::press_ops::{PressAttachment, Ready, ready};

pub use dutiva_types::press::{
    PressChatLine, PressOwnModel, PressPaigeAction, PressPaigeMessage, PressPaigeReply,
    PressPaigeThread, PressPaigeTurn,
};

/// The member's words as kept, with the files they sent named first.
fn with_manifest(text: &str, names: &[String]) -> String {
    let mut lines: Vec<String> = names.iter().map(|n| format!("[{n}]")).collect();
    if !text.is_empty() {
        lines.push(text.to_owned());
    }
    lines.join("\n")
}

const BRAIN_KEY: &str = "press_paige_brain";
const URL_KEY: &str = "press_paige_own_url";
const MODEL_KEY: &str = "press_paige_own_model";
const KEY_KEY: &str = "press_paige_own_key";

/// Where this assistant thinks, kept in the shared brain's rules.
const SLOT: BrainSlot = BrainSlot {
    brain: BRAIN_KEY,
    url: URL_KEY,
    model: MODEL_KEY,
    key: KEY_KEY,
};

/// Where Paige may think.
pub const PRESS_PAIGE_BRAINS: &[&str] = &["dutiva", "device", "own"];
/// A conversation kept on this device only starts with this.
pub const PRESS_LOCAL_PREFIX: &str = "local-";
/// The longest message Paige takes.
pub const PRESS_MESSAGE_MAX: usize = 2000;
/// The server's default conversation, as kept here.
pub const PRESS_DEFAULT_THREAD: &str = "default";
const HISTORY: usize = 16;
const REPLY_MAX: usize = 12_000;
const ANSWER_TIMEOUT: Duration = Duration::from_secs(180);
const PROBE_TIMEOUT: Duration = Duration::from_secs(8);

/// Paige's rules for a model that is not Dutiva's.
pub const PRESS_LOCAL_PROMPT_EN: &str = "You are Paige, the assistant inside Dutiva Press, press-desk software for organizations. You are software, not a person. You run on the organization's own device or model, and you see only this conversation: no records from the desk.
Rules:
- Help with press work: angles, releases, pitches, media lists, interview prep, holding statements. Name the outlet, the angle and the next step; be direct and newsroom-fluent.
- The desk never sends, posts or publishes. A pitch ends at the person's own mail; a release reaches the newsroom only when a person publishes it. Say so when it matters.
- Never promise coverage, placements, rankings or results, and never invent a fact, a figure, a quote or a name. When you are unsure, say so.
- When a draft is public-facing, keep it factual and hedged where it should be.
- Be short and plain. Answer in the language you are written to; draft both English and French when a release or pitch needs both.";

/// The same rules, in French, with the same hedges.
pub const PRESS_LOCAL_PROMPT_FR: &str = "Vous êtes Paige, l’assistante de Dutiva Presse, un logiciel de bureau de presse pour les organisations. Vous êtes un logiciel, pas une personne. Vous fonctionnez sur l’appareil ou le modèle de l’organisation, et vous ne voyez que cette conversation : aucun dossier du bureau.
Règles :
- Aidez au travail de presse : angles, communiqués, propositions, listes de médias, préparation d’entrevue, déclarations d’attente. Nommez le média, l’angle et la prochaine étape; soyez directe et au fait des salles de rédaction.
- Le bureau n’envoie, ne publie et ne diffuse jamais rien. Une proposition s’arrête au courriel de la personne; un communiqué n’entre dans la salle de presse que lorsqu’une personne le publie. Dites-le quand c’est utile.
- Ne promettez jamais de couverture, de placement, de classement ni de résultat, et n’inventez jamais un fait, un chiffre, une citation ou un nom. Si vous n’êtes pas sûre, dites-le.
- Pour un texte destiné au public, restez factuelle et nuancée là où il le faut.
- Soyez brève et claire. Répondez dans la langue dans laquelle on vous écrit; rédigez en anglais et en français quand un communiqué ou une proposition l’exige.";

/// Press's fixed reply to a crisis turn, never a model's.
pub const PRESS_CRISIS_REPLY_EN: &str = "It sounds like this is a very hard moment. I am software and cannot help with this, but people can, right now: in Canada, call or text 9‑8‑8, the Suicide Crisis Helpline, any time.";
/// The same, in French.
pub const PRESS_CRISIS_REPLY_FR: &str = "On dirait que ce moment est très difficile. Je suis un logiciel et je ne peux pas vous aider avec cela, mais des personnes le peuvent, dès maintenant : au Canada, appelez ou textez le 9‑8‑8, la Ligne d’aide en cas de crise de suicide, en tout temps.";
/// When someone else is in danger: 911 first.
pub const PRESS_CRISIS_OTHERS_EN: &str = "If someone is in danger right now, call 911. For support, in Canada you can call or text 9‑8‑8 any time.";
/// The same, in French.
pub const PRESS_CRISIS_OTHERS_FR: &str = "Si quelqu’un est en danger en ce moment, appelez le 911. Pour du soutien, au Canada, vous pouvez appeler ou texter le 9‑8‑8 en tout temps.";

#[derive(Deserialize)]
struct StoredMessage {
    role: String,
    #[serde(default)]
    content: Value,
    #[serde(default)]
    at: Option<String>,
    #[serde(default)]
    message_id: Option<String>,
    #[serde(default)]
    action: Option<Value>,
}

fn action_of(v: &Value) -> Option<PressPaigeAction> {
    let kind = v
        .get("type")
        .or_else(|| v.get("kind"))
        .and_then(Value::as_str)?
        .to_owned();
    Some(PressPaigeAction {
        kind,
        detail: v
            .get("detail")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_owned(),
        ok: v.get("ok").and_then(Value::as_bool).unwrap_or(false),
        ref_id: v
            .get("refId")
            .or_else(|| v.get("ref_id"))
            .and_then(Value::as_str)
            .map(str::to_owned),
        undone: v.get("undone").and_then(Value::as_bool).unwrap_or(false),
    })
}

fn action_json(a: &PressPaigeAction) -> Value {
    json!({ "type": a.kind, "detail": a.detail, "ok": a.ok, "refId": a.ref_id, "undone": a.undone })
}

fn message_text(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        Value::Array(parts) => parts
            .iter()
            .filter_map(|p| p.get("text").and_then(Value::as_str))
            .collect::<Vec<_>>()
            .join("\n"),
        _ => String::new(),
    }
}

fn messages_of(body: &Value) -> Vec<PressPaigeMessage> {
    body.get("messages")
        .and_then(|m| serde_json::from_value::<Vec<StoredMessage>>(m.clone()).ok())
        .unwrap_or_default()
        .into_iter()
        .filter(|m| matches!(m.role.as_str(), "user" | "assistant"))
        .map(|m| PressPaigeMessage {
            content: message_text(&m.content),
            role: m.role,
            at: m.at,
            message_id: m.message_id,
            action: m.action.as_ref().and_then(action_of),
        })
        .filter(|m| !m.content.trim().is_empty())
        .collect()
}

fn title_of(messages: &[PressPaigeMessage]) -> String {
    messages
        .iter()
        .find(|m| m.role == "user")
        .map_or_else(String::new, |m| {
            let t: String = m.content.chars().take(80).collect();
            if m.content.chars().count() > 80 {
                format!("{}…", t.trim_end())
            } else {
                t
            }
        })
}

fn checked(text: &str, files: bool) -> Result<&str> {
    let t = text.trim();
    if t.is_empty() && !files {
        return Err(CoreError::Rejected("empty_message".into()));
    }
    if t.chars().count() > PRESS_MESSAGE_MAX {
        return Err(CoreError::Rejected("message_too_long".into()));
    }
    Ok(t)
}

fn lang_ok(lang: &str) -> Result<()> {
    if matches!(lang, "en" | "fr") {
        Ok(())
    } else {
        Err(invalid("bad_language"))
    }
}

fn strings(v: &Value, field: &[&str]) -> Vec<String> {
    v.as_array().map_or_else(Vec::new, |items| {
        items
            .iter()
            .filter_map(|i| {
                i.as_str().map(str::to_owned).or_else(|| {
                    field
                        .iter()
                        .find_map(|f| i.get(*f).and_then(Value::as_str))
                        .map(str::to_owned)
                })
            })
            .filter(|s| !s.trim().is_empty())
            .collect()
    })
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl PressCoreRef<'_> {
    // ------------------------------------------------- where Paige thinks

    /// Where Paige thinks on this device: `dutiva` (the default), `device`
    /// or `own`.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_paige_brain(&self) -> Result<String> {
        self.brain_of(&SLOT)
    }

    /// Chooses where Paige thinks on this device; never synced. `own` needs
    /// the member's model first.
    ///
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a store failure.
    pub(crate) fn set_press_paige_brain(&self, brain: &str) -> Result<()> {
        self.set_brain_of(&SLOT, brain)
    }

    /// The member's own model, if set.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_paige_own_model(&self) -> Result<Option<PressOwnModel>> {
        Ok(self.own_model_of(&SLOT)?.map(|m| PressOwnModel {
            url: m.url,
            model: m.model,
            has_key: m.has_key,
            cloud: m.cloud,
        }))
    }

    /// Keeps the member's own model: a private address, or a cloud provider
    /// over `https` with their own key (ADR-0022, decision 5). A key typed
    /// here is kept in the vault and sent only to that address; changing
    /// the address forgets it.
    ///
    /// # Errors
    /// `InvalidPress("blank_name")` without a model; `chat_base`'s refusals;
    /// a store failure.
    pub(crate) fn set_press_paige_own_model(
        &self,
        url: &str,
        model: &str,
        key: Option<String>,
    ) -> Result<()> {
        self.set_own_model_of(&SLOT, url, model, key, || invalid("blank_name"))
    }

    /// Forgets the member's own model and its key; Paige goes back to
    /// `dutiva` if she was there.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn clear_press_paige_own_model(&self) -> Result<()> {
        self.clear_own_model_of(&SLOT)
    }

    /// The models an own address offers (for "Find it for me").
    ///
    /// # Errors
    /// `Offline` when it cannot be reached; `Rejected("needs_key")`;
    /// `Server`.
    pub(crate) fn press_paige_own_probe(
        &self,
        url: &str,
        key: Option<String>,
    ) -> Result<Vec<String>> {
        let (base, _) = chat_base(url)?;
        let key = if let Some(k) = key {
            Some(k)
        } else {
            let db = self.db();
            if db.meta_get(URL_KEY)?.as_deref() == Some(base.as_str()) {
                db.meta_get(KEY_KEY)?
            } else {
                None
            }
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

    // ------------------------------------------------- conversations

    /// The member's conversations with Paige in the active organization,
    /// newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_paige_threads(&self) -> Result<Vec<PressPaigeThread>> {
        let Some(m) = self.press_active_membership()? else {
            return Ok(Vec::new());
        };
        let db = self.db();
        let mut all = Vec::new();
        for (kind, local) in [(Kind::PaigeThread, false), (Kind::PaigeLocal, true)] {
            for (body, _) in db.press_records(kind, &m.organization_id)? {
                let Some(id) = body.get("id").and_then(Value::as_str) else {
                    continue;
                };
                let messages = messages_of(&body);
                if messages.is_empty() {
                    continue;
                }
                all.push(PressPaigeThread {
                    id: id.to_owned(),
                    title: title_of(&messages),
                    updated_at: body
                        .get("updated_at")
                        .and_then(Value::as_str)
                        .map(str::to_owned),
                    local,
                });
            }
        }
        all.sort_by(|a, b| {
            b.updated_at
                .cmp(&a.updated_at)
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(all)
    }

    fn paige_kind(thread_id: &str) -> Kind {
        if thread_id.starts_with(PRESS_LOCAL_PREFIX) {
            Kind::PaigeLocal
        } else {
            Kind::PaigeThread
        }
    }

    /// A conversation's messages (offline).
    ///
    /// # Errors
    /// `Rejected("thread_not_found")`; `InvalidPress("no_organization")`.
    pub(crate) fn press_paige_messages(&self, thread_id: &str) -> Result<Vec<PressPaigeMessage>> {
        let m = self.press_active()?;
        let body = self
            .db()
            .press_record(Self::paige_kind(thread_id), &m.organization_id, thread_id)?
            .ok_or_else(|| CoreError::Rejected("thread_not_found".into()))?;
        Ok(messages_of(&body))
    }

    fn paige_history(&self, org: &str, thread_id: Option<&str>) -> Result<Vec<PressPaigeMessage>> {
        let Some(t) = thread_id else {
            return Ok(Vec::new());
        };
        Ok(self
            .db()
            .press_record(Self::paige_kind(t), org, t)?
            .map_or_else(Vec::new, |b| messages_of(&b)))
    }

    fn paige_crisis(
        text: &str,
        history: &[PressPaigeMessage],
        lang: &str,
    ) -> Option<(bool, String)> {
        let theirs: Vec<String> = history
            .iter()
            .filter(|m| m.role == "user")
            .map(|m| m.content.clone())
            .collect();
        let signal = turn_signal(text, &theirs);
        signal.any().then(|| {
            let others = signal.others && !signal.self_harm;
            let reply = match (others, lang == "fr") {
                (true, true) => PRESS_CRISIS_OTHERS_FR,
                (true, false) => PRESS_CRISIS_OTHERS_EN,
                (false, true) => PRESS_CRISIS_REPLY_FR,
                (false, false) => PRESS_CRISIS_REPLY_EN,
            };
            (others, reply.to_owned())
        })
    }

    /// Sends the member's words to Paige where she thinks: `dutiva` (online,
    /// `press-ai`) or `own` (their model, called here). On `device` the app
    /// runs the turn ([`Core::press_paige_local_turn`]). A crisis turn goes
    /// nowhere and gets the fixed reply.
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`, `use_device`,
    /// `thread_not_found`, the server's or own model's refusals);
    /// `InvalidPress` (`bad_language`, `no_organization`); `Offline`.
    pub(crate) fn press_paige_send(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[PressAttachment],
    ) -> Result<PressPaigeReply> {
        lang_ok(lang)?;
        let m = self.press_active()?;
        let text = checked(text, !files.is_empty())?;
        let files = ready(files)?;
        let history = self.paige_history(&m.organization_id, thread_id)?;
        if let Some((others, reply)) = Self::paige_crisis(text, &history, lang) {
            return Ok(PressPaigeReply {
                kind: "crisis".into(),
                reply,
                others,
                ..PressPaigeReply::default()
            });
        }
        match self.press_paige_brain()?.as_str() {
            "device" => Err(CoreError::Rejected("use_device".into())),
            "own" => self.paige_own_turn(thread_id, text, lang, &files),
            _ => self.paige_server_turn(&m.organization_id, thread_id, text, lang, &files),
        }
    }

    /// One call to `press-ai` for the active organization; its refusal is
    /// `Rejected` with the function's code.
    pub(crate) fn press_ai(&self, body: Value) -> Result<Value> {
        let mut session = self.fresh_session()?;
        self.press_ai_in(&mut session, body)
    }

    pub(crate) fn press_ai_in(
        &self,
        session: &mut crate::remote::Session,
        body: Value,
    ) -> Result<Value> {
        let m = self.press_active()?;
        let mut body = body;
        body["org_id"] = Value::String(m.organization_id);
        body["stream"] = Value::Bool(false);
        let answer =
            self.press_call(session, |t| self.remote.call_function(t, "press-ai", &body))?;
        let answer = answer.get("data").cloned().unwrap_or(answer);
        if let Some(code) = answer.get("error").and_then(Value::as_str) {
            return Err(CoreError::Rejected(code.to_owned()));
        }
        Ok(answer)
    }

    /// Brings the member's `dutiva` conversations back from the server into
    /// the offline copy. Without this, signing in on another device — or
    /// signing back in after the wipe — left rows on the server nobody could
    /// reach or export.
    pub(crate) fn press_sync_paige(&self, session: &mut crate::remote::Session) -> Result<()> {
        let Some(m) = self.press_active_membership()? else {
            return Ok(());
        };
        if m.closing {
            return Ok(());
        }
        let org = m.organization_id;
        let mut ids = vec![PRESS_DEFAULT_THREAD.to_owned()];
        let threads = self.press_ai_in(session, json!({ "kind": "chat_threads" }))?;
        if let Some(list) = threads.get("threads").and_then(Value::as_array) {
            for t in list {
                if let Some(id) = t.get("id").and_then(Value::as_str)
                    && Uuid::parse_str(id).is_ok()
                {
                    ids.push(id.to_owned());
                }
            }
        }
        let mut rows = Vec::new();
        for id in ids {
            let wire = if id == PRESS_DEFAULT_THREAD {
                Value::Null
            } else {
                Value::String(id.clone())
            };
            let turns = match self.paige_server_history(session, &wire) {
                Ok(turns) => turns,
                Err(CoreError::Rejected(code))
                    if code == "unknown_thread" && id != PRESS_DEFAULT_THREAD =>
                {
                    continue;
                }
                Err(e) => return Err(e),
            };
            let messages: Vec<Value> = turns
                .iter()
                .filter_map(|turn| {
                    let role = turn.get("role").and_then(Value::as_str)?;
                    if !matches!(role, "user" | "assistant") {
                        return None;
                    }
                    let mut msg = json!({
                        "role": role,
                        "content": turn.get("content").cloned().unwrap_or(Value::String(String::new())),
                        "at": turn.get("created_at").cloned().unwrap_or(Value::Null),
                    });
                    if role == "assistant"
                        && let Some(mid) = turn.get("id").and_then(Value::as_str)
                    {
                        msg["message_id"] = Value::String(mid.to_owned());
                    }
                    if let Some(action) = turn.get("action").filter(|a| !a.is_null()) {
                        msg["action"] = action.clone();
                    }
                    Some(msg)
                })
                .collect();
            if messages.is_empty() {
                continue;
            }
            let created_at = messages
                .first()
                .and_then(|m| m.get("at").cloned())
                .unwrap_or(Value::Null);
            let updated_at = messages
                .last()
                .and_then(|m| m.get("at").cloned())
                .unwrap_or(Value::Null);
            rows.push(json!({
                "id": id,
                "messages": messages,
                "created_at": created_at,
                "updated_at": updated_at,
            }));
        }
        self.db().press_apply(Kind::PaigeThread, &org, &rows)
    }

    fn paige_server_history(
        &self,
        session: &mut crate::remote::Session,
        thread: &Value,
    ) -> Result<Vec<Value>> {
        const LIMIT: usize = 120;
        let mut out: Vec<Value> = Vec::new();
        let mut before: Option<(String, String)> = None;
        for _ in 0..100 {
            let mut body = json!({ "kind": "chat_history", "thread_id": thread, "limit": LIMIT });
            if let Some((at, id)) = &before {
                body["before"] = Value::String(at.clone());
                body["before_id"] = Value::String(id.clone());
            }
            let data = self.press_ai_in(session, body)?;
            let page = data
                .get("turns")
                .and_then(Value::as_array)
                .cloned()
                .unwrap_or_default();
            if page.is_empty() {
                break;
            }
            let raw_count = page.len();
            let mut page = page;
            let held: std::collections::HashSet<&str> = out
                .iter()
                .filter_map(|turn| turn.get("id").and_then(Value::as_str))
                .collect();
            page.retain(|turn| {
                turn.get("id")
                    .and_then(Value::as_str)
                    .is_none_or(|id| !held.contains(id))
            });
            if let Some((_, boundary_id)) = &before {
                page.retain(|turn| {
                    turn.get("id").and_then(Value::as_str) != Some(boundary_id.as_str())
                });
            }
            let oldest = page.first().and_then(|turn| {
                Some((
                    turn.get("created_at").and_then(Value::as_str)?.to_owned(),
                    turn.get("id").and_then(Value::as_str)?.to_owned(),
                ))
            });
            page.extend(out);
            out = page;
            let Some(oldest) = oldest else {
                break;
            };
            before = Some(oldest);
            if raw_count < LIMIT {
                break;
            }
        }
        Ok(out)
    }

    fn paige_server_turn(
        &self,
        org: &str,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[Ready],
    ) -> Result<PressPaigeReply> {
        if thread_id.is_some_and(|t| t.starts_with(PRESS_LOCAL_PREFIX)) {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        // No id means the person asked for a new conversation. The server's
        // legacy default conversation is still read and continued as
        // `default`; it is not where a new one goes.
        let wire = match thread_id {
            Some(t) if t == PRESS_DEFAULT_THREAD => None,
            Some(t) => Some(t.to_owned()),
            None => {
                let made = self.press_ai(json!({ "kind": "chat_thread_new" }))?;
                let id = made
                    .get("thread")
                    .and_then(|t| t.get("id"))
                    .and_then(Value::as_str)
                    .filter(|id| Uuid::parse_str(id).is_ok())
                    .ok_or_else(|| CoreError::Server("thread_bad".into()))?;
                Some(id.to_owned())
            }
        };
        let mut body = json!({
            "kind": "chat", "message": text, "lang": lang, "thread_id": wire,
        });
        if !files.is_empty() {
            body["attachments"] = files.iter().map(Ready::wire).collect();
        }
        let data = self.press_ai(body)?;
        if data.get("crisis").and_then(Value::as_bool) == Some(true) {
            // The server's own crisis rule caught what this one did not.
            let reply = data["reply"].as_str().unwrap_or_default().to_owned();
            return Ok(PressPaigeReply {
                kind: "crisis".into(),
                reply: if reply.trim().is_empty() {
                    if lang == "fr" {
                        PRESS_CRISIS_REPLY_FR
                    } else {
                        PRESS_CRISIS_REPLY_EN
                    }
                    .to_owned()
                } else {
                    reply
                },
                ..PressPaigeReply::default()
            });
        }
        let reply = data["reply"].as_str().unwrap_or_default().trim().to_owned();
        let thread = data["thread_id"]
            .as_str()
            .map_or_else(|| PRESS_DEFAULT_THREAD.to_owned(), str::to_owned);
        let action = data.get("action").and_then(action_of);
        let message_id = data["message_id"].as_str().map(str::to_owned);
        // Kept on the device so the conversation reads offline.
        let now = now_rfc3339();
        let mut kept = self
            .db()
            .press_record(Kind::PaigeThread, org, &thread)?
            .unwrap_or_else(|| json!({ "id": thread, "messages": [], "created_at": now }));
        if let Some(list) = kept.get_mut("messages").and_then(Value::as_array_mut) {
            let names: Vec<String> = files.iter().map(|f| f.name().to_owned()).collect();
            list.push(json!({ "role": "user", "content": with_manifest(text, &names), "at": now }));
            list.push(json!({ "role": "assistant", "content": reply, "at": now,
                              "message_id": message_id,
                              "action": action.as_ref().map(action_json) }));
        }
        kept["updated_at"] = Value::String(now);
        self.db()
            .press_put_quiet(Kind::PaigeThread, org, &thread, &kept)?;
        Ok(PressPaigeReply {
            kind: "reply".into(),
            thread_id: Some(thread),
            reply,
            others: false,
            action,
            sources: strings(&data["sources"], &["title", "label"]),
            suggests: strings(&data["suggests"], &["text", "label"]),
        })
    }

    /// The turn for a model on this device: Paige's rules, the conversation
    /// kept here and the member's words; or, for a crisis turn, the fixed
    /// reply and nothing to run.
    ///
    /// # Errors
    /// As [`Core::press_paige_send`].
    pub(crate) fn press_paige_local_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[PressAttachment],
    ) -> Result<PressPaigeTurn> {
        lang_ok(lang)?;
        let m = self.press_active()?;
        let text = checked(text, !files.is_empty())?;
        let files = ready(files)?;
        if thread_id.is_some_and(|t| !t.starts_with(PRESS_LOCAL_PREFIX)) {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        let history = self.paige_history(&m.organization_id, thread_id)?;
        if thread_id.is_some() && history.is_empty() {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        if let Some((others, reply)) = Self::paige_crisis(text, &history, lang) {
            return Ok(PressPaigeTurn {
                kind: "crisis".into(),
                others,
                crisis_reply: Some(reply),
                lines: Vec::new(),
            });
        }
        let mut lines = vec![PressChatLine {
            role: "system".into(),
            content: if lang == "fr" {
                PRESS_LOCAL_PROMPT_FR
            } else {
                PRESS_LOCAL_PROMPT_EN
            }
            .to_owned(),
        }];
        let skip = history.len().saturating_sub(HISTORY);
        for msg in &history[skip..] {
            lines.push(PressChatLine {
                role: msg.role.clone(),
                content: msg.content.clone(),
            });
        }
        // A model here or the member's own reads text; an image goes to
        // Dutiva only. (The crisis rule has already run.)
        if files.iter().any(Ready::is_image) {
            return Err(CoreError::Rejected("image_dutiva_only".into()));
        }
        let mut content = text.to_owned();
        for f in &files {
            if let Ready::Text { name, text } = f {
                if !content.is_empty() {
                    content.push_str("\n\n");
                }
                let _ = write!(content, "[{name}]\n{text}");
            }
        }
        lines.push(PressChatLine {
            role: "user".into(),
            content,
        });
        Ok(PressPaigeTurn {
            kind: "turn".into(),
            others: false,
            crisis_reply: None,
            lines,
        })
    }

    /// Files a reply from this device's model (or the member's own) in the
    /// conversation kept here.
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `thread_not_found`); `Server("local_empty")`.
    pub(crate) fn press_paige_local_answer(
        &self,
        thread_id: Option<&str>,
        text: &str,
        reply: &str,
        file_names: &[String],
    ) -> Result<PressPaigeReply> {
        let m = self.press_active()?;
        let text = checked(text, !file_names.is_empty())?;
        let reply: String = strip_thinking(reply).chars().take(REPLY_MAX).collect();
        let reply = reply.trim().to_owned();
        if reply.is_empty() {
            return Err(CoreError::Server("local_empty".into()));
        }
        let org = &m.organization_id;
        let now = now_rfc3339();
        let (id, mut body) = if let Some(t) = thread_id {
            let body = self
                .db()
                .press_record(Kind::PaigeLocal, org, t)?
                .filter(|_| t.starts_with(PRESS_LOCAL_PREFIX))
                .ok_or_else(|| CoreError::Rejected("thread_not_found".into()))?;
            (t.to_owned(), body)
        } else {
            let id = format!("{PRESS_LOCAL_PREFIX}{}", Uuid::new_v4());
            let body = json!({ "id": id, "messages": [], "created_at": now });
            (id, body)
        };
        if let Some(list) = body.get_mut("messages").and_then(Value::as_array_mut) {
            list.push(
                json!({ "role": "user", "content": with_manifest(text, file_names), "at": now }),
            );
            list.push(json!({ "role": "assistant", "content": reply, "at": now }));
        }
        body["updated_at"] = Value::String(now);
        self.db()
            .press_put_quiet(Kind::PaigeLocal, org, &id, &body)?;
        Ok(PressPaigeReply {
            kind: "reply".into(),
            thread_id: Some(id),
            reply,
            ..PressPaigeReply::default()
        })
    }

    /// Forgets a conversation. A `device` or `own` one leaves this device;
    /// a `dutiva` one is deleted or cleared on the server first, then leaves
    /// this device.
    ///
    /// # Errors
    /// `Rejected("thread_not_found")`; `Offline` or the server's code for a
    /// `dutiva` conversation (nothing here is forgotten then).
    pub(crate) fn forget_press_paige_thread(&self, thread_id: &str) -> Result<()> {
        let m = self.press_active()?;
        if thread_id.starts_with(PRESS_LOCAL_PREFIX) {
            return self
                .db()
                .press_forget(Kind::PaigeLocal, &m.organization_id, thread_id);
        }
        let body = if thread_id == PRESS_DEFAULT_THREAD {
            json!({ "kind": "chat_clear", "thread_id": Value::Null })
        } else {
            let id = Uuid::parse_str(thread_id)
                .map_err(|_| CoreError::Rejected("thread_not_found".into()))?
                .to_string();
            json!({ "kind": "chat_thread_delete", "thread_id": id })
        };
        self.press_ai(body)?;
        self.db()
            .press_forget(Kind::PaigeThread, &m.organization_id, thread_id)
    }

    fn paige_own_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[Ready],
    ) -> Result<PressPaigeReply> {
        if files.iter().any(Ready::is_image) {
            return Err(CoreError::Rejected("image_dutiva_only".into()));
        }
        let names: Vec<String> = files.iter().map(|f| f.name().to_owned()).collect();
        let raw: Vec<PressAttachment> = files
            .iter()
            .filter_map(|f| match f {
                Ready::Text { name, text } => Some(PressAttachment {
                    name: name.clone(),
                    bytes: text.as_bytes().to_vec(),
                }),
                Ready::Image { .. } => None,
            })
            .collect();
        let turn = self.press_paige_local_turn(thread_id, text, lang, &raw)?;
        let model = self
            .press_paige_own_model()?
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
            "model": model.model, "messages": messages, "stream": false, "temperature": 0.3,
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
        self.press_paige_local_answer(thread_id, text, &reply, &names)
    }

    /// Undoes what Paige did in an assistant turn, while the server still
    /// can (online); the turn is marked undone here.
    ///
    /// # Errors
    /// `Rejected` (the server's code, `thread_not_found`); `Offline`.
    pub(crate) fn press_paige_undo(&self, thread_id: &str, message_id: &str) -> Result<()> {
        let m = self.press_active()?;
        if thread_id.starts_with(PRESS_LOCAL_PREFIX) {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        self.press_ai(json!({ "kind": "chat_undo", "message_id": message_id }))?;
        let org = &m.organization_id;
        // Read first: the store's lock must not be held into the write.
        let kept = self.db().press_record(Kind::PaigeThread, org, thread_id)?;
        if let Some(mut body) = kept {
            if let Some(list) = body.get_mut("messages").and_then(Value::as_array_mut) {
                for msg in list.iter_mut() {
                    if msg.get("message_id").and_then(Value::as_str) == Some(message_id) {
                        msg["action"]["undone"] = Value::Bool(true);
                    }
                }
            }
            self.db()
                .press_put_quiet(Kind::PaigeThread, org, thread_id, &body)?;
        }
        Ok(())
    }

    // ---------------------------------------- the review queue, the sweep

    /// Accepts or dismisses a proposal in the review queue (online, through
    /// `press-ai`); accepting writes what it proposes. It leaves the queue
    /// here at once; the next sync brings what it made. Accepting a release
    /// for the newsroom changes nothing: it gives back the release's id, for
    /// the person's own publish.
    ///
    /// # Errors
    /// `Rejected` (the server's code); `Offline`; `InvalidPress("no_organization")`.
    pub(crate) fn press_resolve_suggestion(
        &self,
        id: &str,
        accept: bool,
    ) -> Result<Option<String>> {
        let result = self.press_resolve_suggestion_result(id, accept)?;
        Ok((result["handoff"].as_str() == Some("confirm_publish"))
            .then(|| result["release_id"].as_str().map(str::to_owned))
            .flatten())
    }

    /// The review queue's whole materialization result, for the caller that
    /// needs what accepting made (a memory's id for undo).
    pub(crate) fn press_resolve_suggestion_result(&self, id: &str, accept: bool) -> Result<Value> {
        let id = Uuid::parse_str(id.trim())
            .map_err(|_| invalid("not_found"))?
            .to_string();
        let kind = if accept {
            "accept-suggestion"
        } else {
            "dismiss-suggestion"
        };
        let answer = self.press_ai(json!({ "kind": kind, "suggestion_id": id }))?;
        let org = self.press_active()?.organization_id;
        self.db().press_forget(Kind::Suggestion, &org, &id)?;
        Ok(answer["result"].clone())
    }

    /// Forgets one memory Paige kept for the member (online, `press-ai`).
    pub(crate) fn press_forget_memory(&self, id: &str) -> Result<()> {
        let id = Uuid::parse_str(id.trim())
            .map_err(|_| invalid("not_found"))?
            .to_string();
        self.press_ai(json!({ "kind": "forget-memory", "memory_id": id }))?;
        Ok(())
    }

    /// Asks the sweep to run now for the active organization (online,
    /// `press-desk`): `sync-feeds` reads its feeds for coverage,
    /// `check-prompts` checks its AI-answer prompts. The next sync brings
    /// what it found and its run record.
    ///
    /// # Errors
    /// `InvalidPress("bad_kind")`; `Rejected` (the server's code); `Offline`.
    pub(crate) fn press_run_sweep(&self, what: &str) -> Result<()> {
        if !matches!(what, "sync-feeds" | "check-prompts") {
            return Err(invalid("bad_kind"));
        }
        let m = self.press_active()?;
        let body = json!({ "action": what, "org_id": m.organization_id });
        let mut session = self.fresh_session()?;
        let answer = self.press_call(&mut session, |t| {
            self.remote.call_function(t, "press-desk", &body)
        })?;
        if let Some(code) = answer.get("error").and_then(Value::as_str) {
            return Err(CoreError::Rejected(code.to_owned()));
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_fixed_replies_keep_the_same_resource_in_both_languages() {
        for s in [
            PRESS_CRISIS_REPLY_EN,
            PRESS_CRISIS_REPLY_FR,
            PRESS_CRISIS_OTHERS_EN,
            PRESS_CRISIS_OTHERS_FR,
        ] {
            assert!(s.contains("9‑8‑8"));
        }
        assert!(PRESS_CRISIS_OTHERS_EN.contains("911") && PRESS_CRISIS_OTHERS_FR.contains("911"));
    }

    #[test]
    fn paige_s_rules_say_the_desk_never_sends_in_both_languages() {
        assert!(PRESS_LOCAL_PROMPT_EN.contains("never sends"));
        assert!(PRESS_LOCAL_PROMPT_FR.contains("n’envoie"));
        assert!(PRESS_LOCAL_PROMPT_EN.contains("Never promise coverage"));
        assert!(PRESS_LOCAL_PROMPT_FR.contains("Ne promettez jamais"));
    }

    #[test]
    fn a_stored_turn_reads_its_action_and_undo() {
        let body = json!({"messages": [
            {"role": "user", "content": "Log the Star piece", "at": "t1"},
            {"role": "assistant", "content": "Logged.", "message_id": "m1",
             "action": {"type": "add_mention", "detail": "The Star", "ok": true, "refId": "r1"}},
            {"role": "system", "content": "hidden"}
        ]});
        let m = messages_of(&body);
        assert_eq!(m.len(), 2);
        let a = m[1].action.clone().unwrap();
        assert_eq!(
            (a.kind.as_str(), a.ref_id.as_deref(), a.undone),
            ("add_mention", Some("r1"), false)
        );
        assert_eq!(title_of(&m), "Log the Star piece");
    }
}

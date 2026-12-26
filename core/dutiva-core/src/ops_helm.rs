//! Helm, Ops's assistant, on the one AI pattern (ADR-0018, ADR-0023
//! decision 5), with the server acts around him: settling his proposals,
//! the drafting operations, closing an organization and deleting one's
//! account (Ops's `docs/ARCHITECTURE.md`, `ops-ai`).
//!
//! Where Helm thinks belongs to this device: `dutiva` (Ops's `ops-ai`, the
//! default, which grounds on the organization's records under the member's
//! row security), `device` (a model on this device, run by the app between
//! [`Core::ops_helm_local_turn`] and [`Core::ops_helm_local_answer`]) or
//! `own` (the member's own `OpenAI`-compatible model, their own key allowed,
//! kept in the vault and sent only there; called here).
//!
//! The crisis rule reads the words and the conversation's recent turns
//! first, everywhere: a crisis turn reaches no model, sends nothing and
//! keeps nothing, and gets Ops's fixed reply (the server's own words, 988;
//! 911 first when someone else is in danger) and the crisis card. A
//! `device` or `own` model sees Helm's rules, the conversation kept on this
//! device and the member's words, never a record; those conversations stay
//! in the vault, organization by organization, and sign-out wipes them.
//!
//! Helm's grammar is the server's: a turn's actions come back typed. A
//! `draft` ran at once and landed as a draft (undoable while it is still
//! as written); a `proposal` is a commit filed in `helm_proposals` that runs
//! only when a person confirms it here ([`Core::ops_helm_confirm`]); a
//! `refused` action is the gate's refusal, said in words. The member's tier
//! (decided by the server from their role) chooses which tools the model is
//! told of ([`Core::ops_helm_tools`]). Nothing Helm does transmits.

use std::fmt::Write as _;
use std::time::Duration;

use serde_json::{Value, json};
use uuid::Uuid;

#[cfg(test)]
use crate::api::Core;
use crate::api::now_rfc3339;
use crate::brain::BrainSlot;
use crate::error::{CoreError, Result};
use crate::http::{Client, Method, Request};
use crate::model_api::{chat_base, model_names, strip_thinking, turn_signal};
use crate::ops::{Kind, OpsCoreRef, OpsDoor, OpsHelmProposal, invalid, plausible_email};

pub use dutiva_types::ops::{
    OpsAttachment, OpsChatLine, OpsHelmDraft, OpsHelmMemory, OpsHelmMessage, OpsHelmOutcome,
    OpsHelmPlanStep, OpsHelmReply, OpsHelmSettled, OpsHelmSource, OpsHelmSummary, OpsHelmThread,
    OpsHelmTool, OpsHelmTools, OpsHelmTurn, OpsOwnModel,
};

const BRAIN_KEY: &str = "ops_helm_brain";
const URL_KEY: &str = "ops_helm_own_url";
const MODEL_KEY: &str = "ops_helm_own_model";
const KEY_KEY: &str = "ops_helm_own_key";

/// Where this assistant thinks, kept in the shared brain's rules.
const SLOT: BrainSlot = BrainSlot {
    brain: BRAIN_KEY,
    url: URL_KEY,
    model: MODEL_KEY,
    key: KEY_KEY,
};

/// Where Helm may think.
pub const OPS_HELM_BRAINS: &[&str] = &["dutiva", "device", "own"];
/// A conversation kept on this device only starts with this.
pub const OPS_LOCAL_PREFIX: &str = "local-";
/// The longest message Helm takes (`ops-ai`'s `chat`).
pub const OPS_MESSAGE_MAX: usize = 4000;
/// The most files with one message.
pub const OPS_ATTACH_MAX: usize = 4;
const IMAGE_MAX: usize = 5 * 1024 * 1024;
const TEXT_MAX: usize = 20_000;
const TEXT_TOTAL: usize = 40_000;
const HISTORY: usize = 16;
const REPLY_MAX: usize = 12_000;
const ANSWER_TIMEOUT: Duration = Duration::from_secs(180);
const PROBE_TIMEOUT: Duration = Duration::from_secs(8);

/// Helm's rules for a model that is not Dutiva's.
pub const OPS_HELM_PROMPT_EN: &str = "You are Helm, the assistant inside Dutiva Ops, software that keeps an organization's operating record: relationships, work, documents, finance and governance. You are software, not a person. You run on the member's own device or model, and you see only this conversation: no record of the organization.
Rules:
- Help with operating work: plans and their steps, follow-ups, drafts of letters and messages, procedures, agendas, what to ask next. Be direct and practical.
- Ops never sends, files or signs anything. A message ends in the person's own mail; a filing is filed when a person records it. Everything you write is a draft for a person to read and change.
- Ops keeps the record; the organization's books stay where they are. Never give an accounting, legal, tax or compliance conclusion as authoritative, and never call anything compliant, filed or sent.
- Never invent a fact, a figure, a date or a name. You cannot see the records, so ask for what you need, and say so when you are unsure.
- Be short and plain. Answer in the language you are written to; draft both English and French when a text needs both.";

/// The same rules, in French, with the same hedges.
pub const OPS_HELM_PROMPT_FR: &str = "Vous êtes Helm, l’assistant de Dutiva Ops, un logiciel qui tient le registre des activités d’une organisation : relations, travail, documents, finances et gouvernance. Vous êtes un logiciel, pas une personne. Vous fonctionnez sur l’appareil ou le modèle de la personne, et vous ne voyez que cette conversation : aucun dossier de l’organisation.
Règles :
- Aidez au travail courant : plans et leurs étapes, suivis, ébauches de lettres et de messages, procédures, ordres du jour, quoi demander ensuite. Soyez direct et concret.
- Ops n’envoie, ne dépose et ne signe jamais rien. Un message s’arrête au courriel de la personne; une déclaration est déposée lorsqu’une personne le consigne. Tout ce que vous écrivez est une ébauche qu’une personne lira et modifiera.
- Ops tient le registre; les livres de l’organisation restent où ils sont. Ne donnez jamais de conclusion comptable, juridique, fiscale ou de conformité comme faisant autorité, et ne dites jamais qu’une chose est conforme, déposée ou envoyée.
- N’inventez jamais un fait, un chiffre, une date ou un nom. Vous ne voyez pas les dossiers : demandez ce qu’il vous faut, et dites-le quand vous n’êtes pas sûr.
- Soyez bref et clair. Répondez dans la langue dans laquelle on vous écrit; rédigez en anglais et en français quand un texte l’exige.";

// Ops's fixed safety reply, word for word the server's
// (`supabase/functions/_shared/crisis.ts`, `REPLY`): the lead, the line for
// the person (988) or for someone else (911 first), and the after line.

/// The crisis reply's lead, in English.
pub const OPS_CRISIS_LEAD_EN: &str = "Thank you for telling me. I'm a tool for running your organization's operations, so I'm not the right help for this, and you deserve to talk with a person right now.";
/// The lead, in French.
pub const OPS_CRISIS_LEAD_FR: &str = "Merci de me l'avoir dit. Je suis un outil pour gérer les opérations de votre organisation : je ne suis pas la bonne aide pour ceci, et vous méritez de parler à une personne tout de suite.";
/// When the person may hurt themselves: 988.
pub const OPS_CRISIS_SELF_EN: &str = "If you're thinking about hurting yourself, please call or text 9-8-8. Someone answers, it's free, any time. If you're in immediate danger, call 911.";
/// The same, in French.
pub const OPS_CRISIS_SELF_FR: &str = "Si vous pensez à vous faire du mal, appelez ou textez le 9-8-8. Quelqu'un répond, c'est gratuit, à toute heure. En danger immédiat, appelez le 911.";
/// When someone else could be hurt: 911 first.
pub const OPS_CRISIS_OTHERS_EN: &str = "If someone could be hurt right now, call 911. To talk to someone right away, 9-8-8 answers any time (call or text).";
/// The same, in French.
pub const OPS_CRISIS_OTHERS_FR: &str = "Si quelqu'un risque d'être blessé maintenant, appelez le 911. Pour parler à quelqu'un tout de suite, le 9-8-8 répond à toute heure (appel ou texto).";
/// The after line, in English.
pub const OPS_CRISIS_AFTER_EN: &str =
    "Your work will be here whenever you want to come back to it.";
/// The after line, in French.
pub const OPS_CRISIS_AFTER_FR: &str = "Votre travail sera là quand vous voudrez y revenir.";

/// Ops's fixed reply to a crisis turn, as the server words it: the lead,
/// the 988 line (or the 911 line when someone else is in danger), the after
/// line, a blank line between each.
#[must_use]
pub fn ops_crisis_reply(others: bool, lang: &str) -> String {
    let fr = lang == "fr";
    let middle = match (others, fr) {
        (true, true) => OPS_CRISIS_OTHERS_FR,
        (true, false) => OPS_CRISIS_OTHERS_EN,
        (false, true) => OPS_CRISIS_SELF_FR,
        (false, false) => OPS_CRISIS_SELF_EN,
    };
    let (lead, after) = if fr {
        (OPS_CRISIS_LEAD_FR, OPS_CRISIS_AFTER_FR)
    } else {
        (OPS_CRISIS_LEAD_EN, OPS_CRISIS_AFTER_EN)
    };
    [lead, middle, after].join("\n\n")
}

// ------------------------------------------------------------------ types

// ----------------------------------------------------------- attachments

/// A checked attachment, ready for a turn.
enum Ready {
    Image { name: String, data_url: String },
    Text { name: String, text: String },
}

impl Ready {
    fn wire(&self) -> Value {
        match self {
            Self::Image { name, data_url } => {
                json!({ "kind": "image", "name": name, "data_url": data_url })
            }
            Self::Text { name, text } => json!({ "kind": "document", "name": name, "text": text }),
        }
    }

    fn name(&self) -> &str {
        match self {
            Self::Image { name, .. } | Self::Text { name, .. } => name,
        }
    }

    fn is_image(&self) -> bool {
        matches!(self, Self::Image { .. })
    }
}

fn base64(bytes: &[u8]) -> String {
    const A: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let b = [
            chunk[0],
            *chunk.get(1).unwrap_or(&0),
            *chunk.get(2).unwrap_or(&0),
        ];
        let n = (u32::from(b[0]) << 16) | (u32::from(b[1]) << 8) | u32::from(b[2]);
        for (i, shift) in [18, 12, 6, 0].into_iter().enumerate() {
            if i <= chunk.len() {
                out.push(char::from(A[((n >> shift) & 63) as usize]));
            } else {
                out.push('=');
            }
        }
    }
    out
}

/// Checks the files for one message (`ops-ai`'s limits): four at most; an
/// image png, jpeg, webp or gif up to 5 MB; a text file (`.txt`, `.md`,
/// `.csv`) up to 20,000 characters, 40,000 in all.
fn ready(files: &[OpsAttachment]) -> Result<Vec<Ready>> {
    if files.len() > OPS_ATTACH_MAX {
        return Err(CoreError::Rejected("attach_too_many".into()));
    }
    let mut total = 0;
    files
        .iter()
        .map(|f| {
            let name: String = f.name.trim().chars().take(200).collect();
            let ext = name
                .rsplit('.')
                .next()
                .unwrap_or_default()
                .to_ascii_lowercase();
            let image = match ext.as_str() {
                "png" => Some("image/png"),
                "jpg" | "jpeg" => Some("image/jpeg"),
                "webp" => Some("image/webp"),
                "gif" => Some("image/gif"),
                _ => None,
            };
            if let Some(mime) = image {
                if f.bytes.len() > IMAGE_MAX {
                    return Err(CoreError::Rejected("attach_too_large".into()));
                }
                return Ok(Ready::Image {
                    data_url: format!("data:{mime};base64,{}", base64(&f.bytes)),
                    name,
                });
            }
            if !matches!(ext.as_str(), "txt" | "md" | "csv") {
                return Err(CoreError::Rejected("attach_unsupported".into()));
            }
            let text = String::from_utf8(f.bytes.clone())
                .map_err(|_| CoreError::Rejected("attach_unsupported".into()))?;
            let count = text.chars().count();
            if count == 0 {
                return Err(CoreError::Rejected("attach_unsupported".into()));
            }
            if count > TEXT_MAX {
                return Err(CoreError::Rejected("attach_too_large".into()));
            }
            total += count;
            if total > TEXT_TOTAL {
                return Err(CoreError::Rejected("attach_too_much_text".into()));
            }
            Ok(Ready::Text { name, text })
        })
        .collect()
}

// ----------------------------------------------------------- the wire

fn text_of(v: &Value, k: &str) -> String {
    v.get(k)
        .and_then(Value::as_str)
        .unwrap_or_default()
        .trim()
        .to_owned()
}

fn opt_text(v: &Value, k: &str) -> Option<String> {
    v.get(k)
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}

/// An error field: a code, or an object carrying one.
fn error_of(v: &Value) -> Option<String> {
    match v.get("error") {
        Some(Value::String(s)) if !s.trim().is_empty() => Some(s.trim().to_owned()),
        Some(Value::Object(o)) => o
            .get("code")
            .or_else(|| o.get("error"))
            .and_then(Value::as_str)
            .map(str::to_owned),
        _ => None,
    }
}

fn outcome_of(v: &Value) -> Option<OpsHelmOutcome> {
    let kind = text_of(v, "kind");
    if !matches!(kind.as_str(), "draft" | "proposal" | "refused") {
        return None;
    }
    let error = error_of(v);
    Some(OpsHelmOutcome {
        ok: match kind.as_str() {
            "draft" => v.get("ok").and_then(Value::as_bool).unwrap_or(false),
            "proposal" => error.is_none(),
            _ => false,
        },
        tool_id: text_of(v, "tool_id"),
        summary_en: text_of(v, "summary_en"),
        summary_fr: text_of(v, "summary_fr"),
        ref_table: v.get("ref").and_then(|r| opt_text(r, "table")),
        ref_id: v.get("ref").and_then(|r| opt_text(r, "id")),
        proposal_id: opt_text(v, "proposal_id"),
        status: opt_text(v, "status").unwrap_or_else(|| {
            if kind == "proposal" {
                "proposed".to_owned()
            } else {
                String::new()
            }
        }),
        error,
        undone: v.get("undone").and_then(Value::as_bool).unwrap_or(false),
        kind,
    })
}

fn outcome_json(o: &OpsHelmOutcome) -> Value {
    json!({
        "kind": o.kind, "tool_id": o.tool_id, "ok": o.ok,
        "summary_en": o.summary_en, "summary_fr": o.summary_fr,
        "ref": o.ref_id.as_ref().map(|id| json!({ "table": o.ref_table, "id": id })),
        "proposal_id": o.proposal_id, "status": o.status, "error": o.error,
        "undone": o.undone,
    })
}

fn source_of(v: &Value) -> Option<OpsHelmSource> {
    let kind = text_of(v, "kind");
    if !matches!(kind.as_str(), "read" | "record") {
        return None;
    }
    Some(OpsHelmSource {
        tool_id: text_of(v, "tool_id"),
        count: v
            .get("count")
            .and_then(Value::as_u64)
            .and_then(|n| u32::try_from(n).ok())
            .unwrap_or(0),
        table: text_of(v, "table"),
        id: text_of(v, "id"),
        label: text_of(v, "label"),
        kind,
    })
}

fn source_json(s: &OpsHelmSource) -> Value {
    json!({ "kind": s.kind, "tool_id": s.tool_id, "count": s.count, "table": s.table,
            "id": s.id, "label": s.label })
}

fn list<T>(v: &Value, each: fn(&Value) -> Option<T>) -> Vec<T> {
    v.as_array()
        .map_or_else(Vec::new, |a| a.iter().filter_map(each).collect())
}

fn strings(v: &Value) -> Vec<String> {
    v.as_array().map_or_else(Vec::new, |items| {
        items
            .iter()
            .filter_map(|i| {
                i.as_str()
                    .map(str::to_owned)
                    .or_else(|| opt_text(i, "text"))
                    .or_else(|| opt_text(i, "label"))
            })
            .filter(|s| !s.trim().is_empty())
            .collect()
    })
}

/// A message as kept on this device (the server's turn read the same way:
/// `chat_sources` and `proposals` are the history's names).
fn message_of(v: &Value) -> Option<OpsHelmMessage> {
    let role = text_of(v, "role");
    if !matches!(role.as_str(), "user" | "assistant") {
        return None;
    }
    let content = v
        .get("content")
        .and_then(Value::as_str)
        .unwrap_or_default()
        .to_owned();
    if content.trim().is_empty() {
        return None;
    }
    let outcomes = v.get("outcomes").or_else(|| v.get("proposals"));
    let sources = v.get("sources").or_else(|| v.get("chat_sources"));
    Some(OpsHelmMessage {
        role,
        content,
        at: opt_text(v, "at").or_else(|| opt_text(v, "created_at")),
        message_id: opt_text(v, "message_id"),
        outcomes: outcomes.map_or_else(Vec::new, |o| list(o, outcome_of)),
        sources: sources.map_or_else(Vec::new, |s| list(s, source_of)),
        feedback: v
            .get("feedback")
            .and_then(Value::as_i64)
            .and_then(|n| i32::try_from(n).ok())
            .filter(|n| *n != 0),
    })
}

fn message_json(m: &OpsHelmMessage) -> Value {
    json!({
        "role": m.role, "content": m.content, "at": m.at, "message_id": m.message_id,
        "outcomes": m.outcomes.iter().map(outcome_json).collect::<Vec<_>>(),
        "sources": m.sources.iter().map(source_json).collect::<Vec<_>>(),
        "feedback": m.feedback,
    })
}

/// Copies the server-written provenance onto a cached row. Its absence is
/// meaningful legacy evidence, so only a present key is copied (including null).
fn copy_source_modules(target: &mut Value, source: &Value) {
    if let Some(modules) = source.get("source_modules") {
        target["source_modules"] = modules.clone();
    }
}

/// Serializes an edited message without dropping server metadata the typed
/// message does not expose to the app.
fn message_json_preserving(original: &Value, edited: &OpsHelmMessage) -> Value {
    let mut updated = message_json(edited);
    if let (Some(original), Some(updated)) = (original.as_object(), updated.as_object_mut()) {
        for (key, value) in original {
            if !updated.contains_key(key) {
                updated.insert(key.clone(), value.clone());
            }
        }
    }
    updated
}

fn messages_of(body: &Value) -> Vec<OpsHelmMessage> {
    body.get("messages")
        .map_or_else(Vec::new, |m| list(m, message_of))
}

fn first_words(text: &str) -> String {
    let t: String = text.chars().take(80).collect();
    if text.chars().count() > 80 {
        format!("{}…", t.trim_end())
    } else {
        t
    }
}

fn title_of(body: &Value, messages: &[OpsHelmMessage]) -> String {
    opt_text(body, "title").unwrap_or_else(|| {
        messages
            .iter()
            .find(|m| m.role == "user")
            .map_or_else(String::new, |m| first_words(&m.content))
    })
}

/// The member's words as kept, with the files they sent named first.
fn with_manifest(text: &str, names: &[String]) -> String {
    let mut lines: Vec<String> = names.iter().map(|n| format!("[{n}]")).collect();
    if !text.is_empty() {
        lines.push(text.to_owned());
    }
    lines.join("\n")
}

fn checked(text: &str, files: bool) -> Result<&str> {
    let t = text.trim();
    if t.is_empty() && !files {
        return Err(CoreError::Rejected("empty_message".into()));
    }
    if t.chars().count() > OPS_MESSAGE_MAX {
        return Err(CoreError::Rejected("message_too_long".into()));
    }
    Ok(t)
}

fn lang_ok(lang: &str) -> Result<&str> {
    match lang {
        "en" | "fr" => Ok(lang),
        _ => Err(invalid("bad_locale")),
    }
}

fn is_local(thread_id: &str) -> bool {
    thread_id.starts_with(OPS_LOCAL_PREFIX)
}

fn kind_of(thread_id: &str) -> Kind {
    if is_local(thread_id) {
        Kind::HelmLocal
    } else {
        Kind::HelmThread
    }
}

fn uuid_of(id: &str) -> Result<String> {
    Uuid::parse_str(id.trim())
        .map(|u| u.to_string())
        .map_err(|_| invalid("not_found"))
}

/// A server conversation's id, checked before it goes on the wire.
fn server_thread(thread_id: &str) -> Result<String> {
    if is_local(thread_id) {
        return Err(CoreError::Rejected("thread_not_found".into()));
    }
    Uuid::parse_str(thread_id.trim())
        .map(|u| u.to_string())
        .map_err(|_| CoreError::Rejected("thread_not_found".into()))
}

fn crisis_of(text: &str, history: &[OpsHelmMessage]) -> Option<bool> {
    let theirs: Vec<String> = history
        .iter()
        .filter(|m| m.role == "user")
        .map(|m| m.content.clone())
        .collect();
    let signal = turn_signal(text, &theirs);
    signal.any().then_some(signal.others && !signal.self_harm)
}

fn crisis_reply_of(others: bool, lang: &str) -> OpsHelmReply {
    OpsHelmReply {
        kind: "crisis".into(),
        reply: ops_crisis_reply(others, lang),
        others,
        ..OpsHelmReply::default()
    }
}

fn crisis_draft(others: bool, lang: &str) -> OpsHelmDraft {
    OpsHelmDraft {
        kind: "crisis".into(),
        crisis_reply: Some(ops_crisis_reply(others, lang)),
        others,
        ..OpsHelmDraft::default()
    }
}

// ------------------------------------------------------------------- core

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl OpsCoreRef<'_> {
    // ------------------------------------------------- where Helm thinks

    /// Where Helm thinks on this device: `dutiva` (the default), `device`
    /// or `own`.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_helm_brain(&self) -> Result<String> {
        self.brain_of(&SLOT)
    }

    /// Chooses where Helm thinks on this device; never synced. `own` needs
    /// the member's model first.
    ///
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a store failure.
    pub(crate) fn set_ops_helm_brain(&self, brain: &str) -> Result<()> {
        self.set_brain_of(&SLOT, brain)
    }

    /// The member's own model, if set.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_helm_own_model(&self) -> Result<Option<OpsOwnModel>> {
        Ok(self.own_model_of(&SLOT)?.map(|m| OpsOwnModel {
            url: m.url,
            model: m.model,
            has_key: m.has_key,
            cloud: m.cloud,
        }))
    }

    /// Keeps the member's own model: a private address, or a cloud provider
    /// over `https` with their own key (ADR-0023, decision 5). A key typed
    /// here is kept in the vault and sent only to that address; changing
    /// the address forgets it.
    ///
    /// # Errors
    /// `InvalidOps("blank_name")` without a model; `chat_base`'s refusals;
    /// a store failure.
    pub(crate) fn set_ops_helm_own_model(
        &self,
        url: &str,
        model: &str,
        key: Option<String>,
    ) -> Result<()> {
        self.set_own_model_of(&SLOT, url, model, key, || invalid("blank_name"))
    }

    /// Forgets the member's own model and its key; Helm goes back to
    /// `dutiva` if he was there.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn clear_ops_helm_own_model(&self) -> Result<()> {
        self.clear_own_model_of(&SLOT)
    }

    /// The models an own address offers (for "Find it for me").
    ///
    /// # Errors
    /// `Offline` when it cannot be reached; `Rejected("needs_key")`;
    /// `Server`.
    pub(crate) fn ops_helm_own_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>> {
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

    // ------------------------------------------------- the server's Helm

    /// `execution_in_progress` is a recoverable execution lease, not a
    /// domain refusal. Keeping it out of `Rejected` leaves the proposal
    /// truthfully retryable while the server converges on the first effect.
    fn helm_execution_error(error: CoreError) -> CoreError {
        match error {
            CoreError::Rejected(code) if code == "execution_in_progress" => CoreError::Server(code),
            other => other,
        }
    }

    /// One call to `ops-ai` for the active organization; its refusal is
    /// `Rejected` with the function's code.
    fn ops_ai(&self, body: Value) -> Result<Value> {
        let m = self.ops_active()?;
        if m.is_shut() {
            return Err(invalid("not_allowed"));
        }
        let mut body = body;
        body["org_id"] = Value::String(m.organization_id);
        self.ops_ai_call(&body)
    }

    fn ops_ai_call(&self, body: &Value) -> Result<Value> {
        let answer = self.ops_ai_answer(body)?;
        if let Some(code) = answer.get("error").and_then(Value::as_str) {
            return Err(CoreError::Rejected(code.to_owned()));
        }
        Ok(answer)
    }

    /// The function's answer as it came: a confirm's `failed` outcome
    /// carries its `error` in a success.
    fn ops_ai_answer(&self, body: &Value) -> Result<Value> {
        let mut session = self.fresh_session()?;
        let answer = self.ops_call(&mut session, |t| {
            self.remote.call_function(t, "ops-ai", body)
        })?;
        Ok(answer.get("data").cloned().unwrap_or(answer))
    }

    /// What this member's Helm is told of: the role, the tier the server
    /// derives from it, and the tools (online).
    ///
    /// # Errors
    /// `Rejected` (the server's codes); `Offline`; `InvalidOps`
    /// (`no_organization`, `not_allowed`).
    pub(crate) fn ops_helm_tools(&self) -> Result<OpsHelmTools> {
        let d = self.ops_ai(json!({ "kind": "tools" }))?;
        Ok(OpsHelmTools {
            role: text_of(&d, "role"),
            tier: text_of(&d, "tier"),
            tools: list(&d["tools"], |t| {
                Some(OpsHelmTool {
                    id: opt_text(t, "id")?,
                    risk: text_of(t, "risk"),
                    module: opt_text(t, "module"),
                })
            }),
        })
    }

    // ------------------------------------------------- conversations

    /// The member's conversations with Helm in the active organization,
    /// newest first (offline): the server's as last read, and those kept on
    /// this device.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_helm_threads(&self) -> Result<Vec<OpsHelmThread>> {
        let Some(m) = self.ops_active_membership()? else {
            return Ok(Vec::new());
        };
        let mut all = Vec::new();
        for (kind, local) in [(Kind::HelmThread, false), (Kind::HelmLocal, true)] {
            let rows = self.db().ops_records(kind, &m.organization_id)?;
            for (body, _) in rows {
                let Some(id) = opt_text(&body, "id") else {
                    continue;
                };
                let messages = messages_of(&body);
                let title = title_of(&body, &messages);
                if messages.is_empty() && title.is_empty() {
                    continue;
                }
                all.push(OpsHelmThread {
                    id,
                    title,
                    updated_at: opt_text(&body, "updated_at"),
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

    /// Reads the member's server conversations again (online,
    /// `chat_threads`): titles and times, the messages kept here staying
    /// until a conversation is read again; one gone from the server leaves.
    ///
    /// # Errors
    /// `Rejected` (the server's codes); `Offline`; `InvalidOps`.
    pub(crate) fn ops_helm_refresh_threads(&self) -> Result<Vec<OpsHelmThread>> {
        let m = self.ops_active()?;
        let d = self.ops_ai(json!({ "kind": "chat_threads" }))?;
        let org = &m.organization_id;
        let server: Vec<Value> = d["threads"].as_array().cloned().unwrap_or_default();
        let kept = self.db().ops_records(Kind::HelmThread, org)?;
        for (body, _) in &kept {
            let id = text_of(body, "id");
            if !server.iter().any(|t| text_of(t, "id") == id) {
                self.db().ops_forget(Kind::HelmThread, &id)?;
            }
        }
        for t in &server {
            let Some(id) = opt_text(t, "id") else {
                continue;
            };
            let held = self.db().ops_record(Kind::HelmThread, org, &id)?;
            let mut body = held.unwrap_or_else(|| json!({ "id": id, "messages": [] }));
            body["title"] = json!(text_of(t, "title"));
            body["created_at"] = t["created_at"].clone();
            body["updated_at"] = t["updated_at"].clone();
            copy_source_modules(&mut body, t);
            self.db().ops_put_quiet(Kind::HelmThread, org, &id, &body)?;
        }
        self.ops_helm_threads()
    }

    /// A conversation's messages as kept here (offline), each proposal with
    /// its status as last read.
    ///
    /// # Errors
    /// `Rejected("thread_not_found")`; `InvalidOps("no_organization")`.
    pub(crate) fn ops_helm_messages(&self, thread_id: &str) -> Result<Vec<OpsHelmMessage>> {
        let m = self.ops_active()?;
        let body = self
            .db()
            .ops_record(kind_of(thread_id), &m.organization_id, thread_id)?
            .ok_or_else(|| CoreError::Rejected("thread_not_found".into()))?;
        let mut messages = messages_of(&body);
        let settled = self.ops_helm_proposal_rows()?;
        for msg in &mut messages {
            for o in &mut msg.outcomes {
                if let Some(p) = o
                    .proposal_id
                    .as_ref()
                    .and_then(|id| settled.iter().find(|p| &p.id == id))
                {
                    o.status.clone_from(&p.status);
                    if p.error.is_some() {
                        o.error.clone_from(&p.error);
                    }
                }
            }
        }
        Ok(messages)
    }

    /// Reads a server conversation's history again (online, `chat_history`,
    /// the last 120 turns) into the copy kept here.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`, the server's codes); `Offline`.
    pub(crate) fn ops_helm_history(&self, thread_id: &str) -> Result<Vec<OpsHelmMessage>> {
        let m = self.ops_active()?;
        let id = server_thread(thread_id)?;
        let d = self.ops_ai(json!({ "kind": "chat_history", "thread_id": id, "limit": 120 }))?;
        let messages: Vec<Value> = d["turns"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|t| {
                let mut msg = message_of(t)?;
                msg.message_id = opt_text(t, "id");
                let mut stored = message_json(&msg);
                copy_source_modules(&mut stored, t);
                Some(stored)
            })
            .collect();
        let org = &m.organization_id;
        let held = self.db().ops_record(Kind::HelmThread, org, &id)?;
        let mut body = held.unwrap_or_else(|| json!({ "id": id }));
        if let Some(last) = messages.last() {
            body["updated_at"] = last["at"].clone();
        }
        if let Some(thread_modules) = d.get("thread_source_modules") {
            body["source_modules"] = thread_modules.clone();
        }
        body["messages"] = Value::Array(messages);
        self.db().ops_put_quiet(Kind::HelmThread, org, &id, &body)?;
        self.ops_helm_messages(&id)
    }

    fn helm_history(&self, org: &str, thread_id: Option<&str>) -> Result<Vec<OpsHelmMessage>> {
        let Some(t) = thread_id else {
            return Ok(Vec::new());
        };
        Ok(self
            .db()
            .ops_record(kind_of(t), org, t)?
            .map_or_else(Vec::new, |b| messages_of(&b)))
    }

    /// Sends the member's words to Helm where he thinks: `dutiva` (online,
    /// `ops-ai`: images and text files ride along) or `own` (their model,
    /// called here; text files only). On `device` the app runs the turn
    /// ([`Core::ops_helm_local_turn`]). A crisis turn goes nowhere, keeps
    /// nothing and gets the fixed reply.
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`, `use_device`,
    /// `thread_not_found`, `attach_*`, `image_dutiva_only`, the server's or
    /// the own model's codes); `InvalidOps` (`bad_locale`,
    /// `no_organization`, `not_allowed`); `Offline`.
    pub(crate) fn ops_helm_send(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[OpsAttachment],
    ) -> Result<OpsHelmReply> {
        let lang = lang_ok(lang)?;
        let m = self.ops_active()?;
        let text = checked(text, !files.is_empty())?;
        let files = ready(files)?;
        let history = self.helm_history(&m.organization_id, thread_id)?;
        if let Some(others) = crisis_of(text, &history) {
            return Ok(crisis_reply_of(others, lang));
        }
        match self.ops_helm_brain()?.as_str() {
            "device" => Err(CoreError::Rejected("use_device".into())),
            "own" => self.helm_own_turn(thread_id, text, lang, &files),
            _ => self.helm_server_turn(&m.organization_id, thread_id, text, lang, &files),
        }
    }

    /// Files a server turn's answer in the copy kept here; `user` is the
    /// member's words when the turn made a new pair (not a regeneration).
    fn helm_keep_turn(
        &self,
        org: &str,
        data: &Value,
        user: Option<&str>,
        lang: &str,
    ) -> Result<OpsHelmReply> {
        if data.get("crisis").and_then(Value::as_bool) == Some(true) {
            // The server's own crisis rule caught what this one did not.
            let others = data["signal"].as_str() == Some("others");
            let mut r = crisis_reply_of(others, lang);
            if let Some(words) = opt_text(data, "reply") {
                r.reply = words;
            }
            return Ok(r);
        }
        let thread = opt_text(data, "thread_id");
        let reply = OpsHelmReply {
            kind: "reply".into(),
            thread_id: thread.clone(),
            reply: text_of(data, "reply"),
            others: false,
            message_id: opt_text(data, "message_id"),
            outcomes: list(&data["actions"], outcome_of),
            sources: list(&data["sources"], source_of),
            suggests: strings(&data["suggests"]),
        };
        // The server keeps a turn's pair, or neither: without a thread the
        // answer is shown and nothing is kept here either.
        let Some(thread) = thread else {
            return Ok(reply);
        };
        let now = now_rfc3339();
        let held = self.db().ops_record(Kind::HelmThread, org, &thread)?;
        let mut kept =
            held.unwrap_or_else(|| json!({ "id": thread, "messages": [], "created_at": now }));
        let mut messages = kept
            .get("messages")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        let replacement = if user.is_none() {
            match (
                opt_text(data, "user_content"),
                opt_text(data, "replaced_user_message_id"),
                opt_text(data, "replaced_assistant_message_id"),
            ) {
                (Some(words), Some(user_id), Some(assistant_id)) => {
                    Some((words, user_id, assistant_id))
                }
                _ => return Err(CoreError::Server("bad_response".into())),
            }
        } else {
            None
        };
        if let Some(words) = user {
            let mut stored = message_json(&OpsHelmMessage {
                role: "user".into(),
                content: words.to_owned(),
                at: Some(now.clone()),
                message_id: opt_text(data, "user_message_id"),
                ..OpsHelmMessage::default()
            });
            copy_source_modules(&mut stored, data);
            messages.push(stored);
        } else {
            // Regeneration names the exact server-visible pair it replaced.
            // Copying the trailing cached question is unsafe: row security may
            // hide that pair on the server while it is still stale here. Use
            // only the server-returned question and provenance.
            if let Some((words, user_id, assistant_id)) = replacement {
                for id in [assistant_id, user_id] {
                    if let Some(pos) = messages.iter().position(|m| {
                        m.get("message_id").and_then(Value::as_str) == Some(id.as_str())
                    }) {
                        messages.remove(pos);
                    }
                }
                let mut stored = message_json(&OpsHelmMessage {
                    role: "user".into(),
                    content: words,
                    at: Some(now.clone()),
                    message_id: opt_text(data, "user_message_id"),
                    ..OpsHelmMessage::default()
                });
                copy_source_modules(&mut stored, data);
                messages.push(stored);
            }
        }
        let mut stored = message_json(&OpsHelmMessage {
            role: "assistant".into(),
            content: reply.reply.clone(),
            at: Some(now.clone()),
            message_id: reply.message_id.clone(),
            outcomes: reply.outcomes.clone(),
            sources: reply.sources.clone(),
            feedback: None,
        });
        copy_source_modules(&mut stored, data);
        messages.push(stored);
        if let Some(thread_modules) = data.get("thread_source_modules") {
            kept["source_modules"] = thread_modules.clone();
        }
        kept["messages"] = Value::Array(messages);
        kept["updated_at"] = Value::String(now);
        self.db()
            .ops_put_quiet(Kind::HelmThread, org, &thread, &kept)?;
        Ok(reply)
    }

    fn helm_server_turn(
        &self,
        org: &str,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[Ready],
    ) -> Result<OpsHelmReply> {
        let wire = thread_id.map(server_thread).transpose()?;
        let names: Vec<String> = files.iter().map(|f| f.name().to_owned()).collect();
        // The server takes no empty message: files alone are named.
        let message = if text.is_empty() {
            with_manifest("", &names)
        } else {
            text.to_owned()
        };
        let mut body =
            json!({ "kind": "chat", "message": message, "lang": lang, "thread_id": wire });
        if !files.is_empty() {
            body["attachments"] = files.iter().map(Ready::wire).collect();
        }
        let data = self.ops_ai(body)?;
        self.helm_keep_turn(org, &data, Some(&with_manifest(text, &names)), lang)
    }

    /// Asks Helm again for a server conversation's last answer (online,
    /// `chat_regenerate`): the stale answer goes once the fresh one lands.
    /// The crisis rule reads the conversation first.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`, `nothing_to_regenerate`, the server's
    /// codes); `InvalidOps("bad_locale")`; `Offline`.
    pub(crate) fn ops_helm_regenerate(&self, thread_id: &str, lang: &str) -> Result<OpsHelmReply> {
        let lang = lang_ok(lang)?;
        let m = self.ops_active()?;
        let id = server_thread(thread_id)?;
        let history = self.helm_history(&m.organization_id, Some(&id))?;
        let Some(last) = history.iter().rev().find(|x| x.role == "user") else {
            return Err(CoreError::Rejected("nothing_to_regenerate".into()));
        };
        if let Some(others) = crisis_of(&last.content, &history) {
            return Ok(crisis_reply_of(others, lang));
        }
        let data =
            self.ops_ai(json!({ "kind": "chat_regenerate", "thread_id": id, "lang": lang }))?;
        self.helm_keep_turn(&m.organization_id, &data, None, lang)
    }

    /// Undoes the drafts Helm made in an assistant turn, while each is still
    /// as written (online, `chat_undo`: a comms draft dismissed, a plan, a
    /// document or an entry archived, an unconfirmed memory withdrawn); the
    /// turn's drafts are marked undone here. How many went back.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`, `not_undoable`, `not_found`);
    /// `Offline`.
    pub(crate) fn ops_helm_undo(&self, thread_id: &str, message_id: &str) -> Result<u32> {
        let m = self.ops_active()?;
        let id = server_thread(thread_id)?;
        let message = uuid_of(message_id).map_err(|_| CoreError::Rejected("not_found".into()))?;
        let d = self.ops_ai(json!({ "kind": "chat_undo", "message_id": message }))?;
        self.helm_edit_message(&m.organization_id, &id, &message, |msg| {
            for o in &mut msg.outcomes {
                if o.kind == "draft" && o.ok {
                    o.undone = true;
                }
            }
        })?;
        Ok(d["undone"]
            .as_u64()
            .and_then(|n| u32::try_from(n).ok())
            .unwrap_or(0))
    }

    /// The member's rating of an assistant turn (online, `chat_feedback`):
    /// `1`, `-1` (with a reason of up to 80 characters, if they give one)
    /// or `0` to take it back.
    ///
    /// # Errors
    /// `Rejected` (`bad_feedback`, `thread_not_found`, `not_found`);
    /// `Offline`.
    pub(crate) fn ops_helm_feedback(
        &self,
        thread_id: &str,
        message_id: &str,
        rating: i32,
        reason: Option<String>,
    ) -> Result<()> {
        if !matches!(rating, -1..=1) {
            return Err(CoreError::Rejected("bad_feedback".into()));
        }
        let reason = reason
            .map(|r| r.trim().to_owned())
            .filter(|r| !r.is_empty() && rating == -1);
        if reason.as_ref().is_some_and(|r| r.chars().count() > 80) {
            return Err(CoreError::Rejected("bad_feedback".into()));
        }
        let m = self.ops_active()?;
        let id = server_thread(thread_id)?;
        let message = uuid_of(message_id).map_err(|_| CoreError::Rejected("not_found".into()))?;
        let wire_rating = if rating == 0 {
            Value::Null
        } else {
            json!(rating)
        };
        self.ops_ai(json!({ "kind": "chat_feedback", "message_id": message,
                            "rating": wire_rating, "reason": reason }))?;
        self.helm_edit_message(&m.organization_id, &id, &message, |msg| {
            msg.feedback = (rating != 0).then_some(rating);
        })
    }

    fn helm_edit_message(
        &self,
        org: &str,
        thread_id: &str,
        message_id: &str,
        edit: impl Fn(&mut OpsHelmMessage),
    ) -> Result<()> {
        // Read first: the store's lock must not be held into the write.
        let kept = self.db().ops_record(Kind::HelmThread, org, thread_id)?;
        if let Some(mut body) = kept {
            let mut messages = body
                .get("messages")
                .and_then(Value::as_array)
                .cloned()
                .unwrap_or_default();
            for stored in &mut messages {
                if stored.get("message_id").and_then(Value::as_str) == Some(message_id)
                    && let Some(mut msg) = message_of(stored)
                {
                    edit(&mut msg);
                    *stored = message_json_preserving(stored, &msg);
                }
            }
            body["messages"] = Value::Array(messages);
            self.db()
                .ops_put_quiet(Kind::HelmThread, org, thread_id, &body)?;
        }
        Ok(())
    }

    /// Renames a conversation: a server one online (`chat_thread_rename`),
    /// one kept here at once.
    ///
    /// # Errors
    /// `Rejected` (`bad_title`, `thread_not_found`, the server's codes);
    /// `Offline`.
    pub(crate) fn ops_helm_rename_thread(&self, thread_id: &str, title: &str) -> Result<()> {
        let title = title.trim();
        if title.is_empty() || title.chars().count() > 200 {
            return Err(CoreError::Rejected("bad_title".into()));
        }
        let m = self.ops_active()?;
        let org = &m.organization_id;
        let kind = kind_of(thread_id);
        if kind == Kind::HelmThread {
            let id = server_thread(thread_id)?;
            self.ops_ai(json!({ "kind": "chat_thread_rename", "thread_id": id, "title": title }))?;
        }
        let held = self.db().ops_record(kind, org, thread_id)?;
        let mut body = held.ok_or_else(|| CoreError::Rejected("thread_not_found".into()))?;
        body["title"] = json!(title);
        self.db().ops_put_quiet(kind, org, thread_id, &body)
    }

    /// Clears a conversation's messages and keeps the conversation: a server
    /// one online (`chat_clear`), one kept here at once.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`, the server's codes); `Offline`.
    pub(crate) fn ops_helm_clear_thread(&self, thread_id: &str) -> Result<()> {
        let m = self.ops_active()?;
        let org = &m.organization_id;
        let kind = kind_of(thread_id);
        let held = self
            .db()
            .ops_record(kind, org, thread_id)?
            .ok_or_else(|| CoreError::Rejected("thread_not_found".into()))?;
        if kind == Kind::HelmThread {
            let id = server_thread(thread_id)?;
            self.ops_ai(json!({ "kind": "chat_clear", "thread_id": id }))?;
        }
        let mut body = held;
        let title = title_of(&body, &messages_of(&body));
        body["title"] = json!(title);
        body["messages"] = json!([]);
        self.db().ops_put_quiet(kind, org, thread_id, &body)
    }

    /// Deletes a conversation with its messages: a server one online
    /// (`chat_thread_delete`); one kept on this device only is forgotten here.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`, the server's codes); `Offline`.
    pub(crate) fn ops_helm_delete_thread(&self, thread_id: &str) -> Result<()> {
        self.ops_active()?;
        let kind = kind_of(thread_id);
        if kind == Kind::HelmThread {
            let id = server_thread(thread_id)?;
            self.ops_ai(json!({ "kind": "chat_thread_delete", "thread_id": id }))?;
        }
        self.db().ops_forget(kind, thread_id)
    }

    // ------------------------------------------------- device and own

    /// The turn for a model on this device: Helm's rules, the conversation
    /// kept here and the member's words (text files inlined; never a record,
    /// never an image); or, for a crisis turn, the fixed reply and nothing
    /// to run.
    ///
    /// # Errors
    /// As [`Core::ops_helm_send`].
    pub(crate) fn ops_helm_local_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[OpsAttachment],
    ) -> Result<OpsHelmTurn> {
        let lang = lang_ok(lang)?;
        let m = self.ops_active()?;
        let text = checked(text, !files.is_empty())?;
        let files = ready(files)?;
        if thread_id.is_some_and(|t| !is_local(t)) {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        let history = self.helm_history(&m.organization_id, thread_id)?;
        if thread_id.is_some()
            && self
                .db()
                .ops_record(
                    Kind::HelmLocal,
                    &m.organization_id,
                    thread_id.unwrap_or_default(),
                )?
                .is_none()
        {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        if let Some(others) = crisis_of(text, &history) {
            return Ok(OpsHelmTurn {
                kind: "crisis".into(),
                others,
                crisis_reply: Some(ops_crisis_reply(others, lang)),
                lines: Vec::new(),
            });
        }
        // A model here or the member's own reads text; an image goes to
        // Dutiva only. (The crisis rule has already run.)
        if files.iter().any(Ready::is_image) {
            return Err(CoreError::Rejected("image_dutiva_only".into()));
        }
        let mut lines = vec![OpsChatLine {
            role: "system".into(),
            content: if lang == "fr" {
                OPS_HELM_PROMPT_FR
            } else {
                OPS_HELM_PROMPT_EN
            }
            .to_owned(),
        }];
        let skip = history.len().saturating_sub(HISTORY);
        for msg in &history[skip..] {
            lines.push(OpsChatLine {
                role: msg.role.clone(),
                content: msg.content.clone(),
            });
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
        lines.push(OpsChatLine {
            role: "user".into(),
            content,
        });
        Ok(OpsHelmTurn {
            kind: "turn".into(),
            others: false,
            crisis_reply: None,
            lines,
        })
    }

    /// Files a reply from this device's model (or the member's own) in the
    /// conversation kept here; a new one gets a `local-…` id.
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `thread_not_found`); `Server("local_empty")`.
    pub(crate) fn ops_helm_local_answer(
        &self,
        thread_id: Option<&str>,
        text: &str,
        reply: &str,
        file_names: &[String],
    ) -> Result<OpsHelmReply> {
        let m = self.ops_active()?;
        let text = checked(text, !file_names.is_empty())?;
        let reply: String = strip_thinking(reply).chars().take(REPLY_MAX).collect();
        let reply = reply.trim().to_owned();
        if reply.is_empty() {
            return Err(CoreError::Server("local_empty".into()));
        }
        let org = &m.organization_id;
        let now = now_rfc3339();
        let (id, mut body) = if let Some(t) = thread_id {
            let held = self.db().ops_record(Kind::HelmLocal, org, t)?;
            let body = held
                .filter(|_| is_local(t))
                .ok_or_else(|| CoreError::Rejected("thread_not_found".into()))?;
            (t.to_owned(), body)
        } else {
            let id = format!("{OPS_LOCAL_PREFIX}{}", Uuid::new_v4());
            let body = json!({ "id": id, "messages": [], "created_at": now });
            (id, body)
        };
        let mut messages = messages_of(&body);
        messages.push(OpsHelmMessage {
            role: "user".into(),
            content: with_manifest(text, file_names),
            at: Some(now.clone()),
            ..OpsHelmMessage::default()
        });
        messages.push(OpsHelmMessage {
            role: "assistant".into(),
            content: reply.clone(),
            at: Some(now.clone()),
            ..OpsHelmMessage::default()
        });
        body["messages"] = messages.iter().map(message_json).collect();
        body["updated_at"] = Value::String(now);
        self.db().ops_put_quiet(Kind::HelmLocal, org, &id, &body)?;
        Ok(OpsHelmReply {
            kind: "reply".into(),
            thread_id: Some(id),
            reply,
            ..OpsHelmReply::default()
        })
    }

    fn helm_own_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[Ready],
    ) -> Result<OpsHelmReply> {
        if files.iter().any(Ready::is_image) {
            return Err(CoreError::Rejected("image_dutiva_only".into()));
        }
        let names: Vec<String> = files.iter().map(|f| f.name().to_owned()).collect();
        let raw: Vec<OpsAttachment> = files
            .iter()
            .filter_map(|f| match f {
                Ready::Text { name, text } => Some(OpsAttachment {
                    name: name.clone(),
                    bytes: text.as_bytes().to_vec(),
                }),
                Ready::Image { .. } => None,
            })
            .collect();
        let turn = self.ops_helm_local_turn(thread_id, text, lang, &raw)?;
        let model = self
            .ops_helm_own_model()?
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
        self.ops_helm_local_answer(thread_id, text, &reply, &names)
    }

    /// Helm's conversations for the export: the server's as last read and
    /// those kept here only.
    pub(crate) fn ops_helm_export(&self, org: &str) -> Result<Value> {
        let mut out = Vec::new();
        for (kind, local) in [(Kind::HelmThread, false), (Kind::HelmLocal, true)] {
            for (body, _) in self.db().ops_records(kind, org)? {
                let messages = messages_of(&body);
                out.push(json!({
                    "id": body["id"], "title": title_of(&body, &messages), "on_this_device_only": local,
                    "updated_at": body["updated_at"],
                    "messages": messages.iter().map(|m| json!({
                        "role": m.role, "content": m.content, "at": m.at,
                    })).collect::<Vec<_>>(),
                }));
            }
        }
        Ok(Value::Array(out))
    }

    // ------------------------------------------------- proposals

    /// The stored proposals, each with what this member may do with it.
    pub(crate) fn ops_helm_proposal_rows(&self) -> Result<Vec<OpsHelmProposal>> {
        let Some(m) = self.ops_active_membership()? else {
            return Ok(Vec::new());
        };
        let commits = !m.is_shut() && !matches!(m.role.as_str(), "viewer" | "consultant");
        Ok(self
            .ops_rows(Kind::HelmProposal)?
            .into_iter()
            .filter_map(|(v, _)| {
                let mut p: OpsHelmProposal = serde_json::from_value(v.clone()).ok()?;
                p.error = v.get("result").and_then(error_of);
                p.may_confirm = commits;
                p.may_dismiss = !m.is_shut() && (p.member_id.is_some() || commits);
                Some(p)
            })
            .collect())
    }

    /// The proposals waiting for a person (`proposed`), newest first
    /// (offline): Home's inbox.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_helm_inbox(&self) -> Result<Vec<OpsHelmProposal>> {
        let mut out: Vec<OpsHelmProposal> = self
            .ops_helm_proposal_rows()?
            .into_iter()
            .filter(|p| p.status == "proposed")
            .collect();
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// The proposal's status as settled here, until the next sync reads it.
    fn helm_settle_here(&self, id: &str, status: &str, error: Option<&str>) -> Result<()> {
        let m = self.ops_active()?;
        let org = &m.organization_id;
        let held = self.db().ops_record(Kind::HelmProposal, org, id)?;
        let mut body = held.unwrap_or_else(|| json!({ "id": id }));
        body["status"] = json!(status);
        body["decided_at"] = json!(now_rfc3339());
        if let Some(e) = error {
            body["result"] = json!({ "error": e });
        }
        self.db().ops_put_quiet(Kind::HelmProposal, org, id, &body)
    }

    /// Confirms one of Helm's proposals (online, `confirm-proposal`): what
    /// waits is sent first; the server checks the confirmer's tier again,
    /// runs the tool under their own session and records the outcome; the
    /// records are read back. A `failed` outcome carries the database's code
    /// in the core's words.
    ///
    /// # Errors
    /// `Rejected` (`not_in_tier` for a viewer or a consultant, `not_pending`,
    /// `not_found`, `bad_params`, `unknown_tool`, `not_a_commit`); `Server`
    /// (`execution_in_progress` while its lease is still uncertain); `Offline`.
    pub(crate) fn ops_helm_confirm(&self, proposal_id: &str) -> Result<OpsHelmSettled> {
        let id = uuid_of(proposal_id)?;
        let m = self.ops_active()?;
        if m.is_shut() || matches!(m.role.as_str(), "viewer" | "consultant") {
            return Err(CoreError::Rejected("not_in_tier".into()));
        }
        let mut session = self.fresh_session()?;
        self.ops_sync_now(&mut session)?;
        let body = json!({ "kind": "confirm-proposal", "proposal_id": id,
                           "org_id": m.organization_id });
        let answer = self
            .ops_ai_answer(&body)
            .map_err(Self::helm_execution_error)?;
        if answer.get("status").is_none()
            && let Some(code) = answer.get("error").and_then(Value::as_str)
        {
            return Err(CoreError::Rejected(code.to_owned()));
        }
        let status = text_of(&answer, "status");
        let error = error_of(&answer).map(|e| crate::ops::refusal_code(&e));
        self.helm_settle_here(&id, &status, error.as_deref())?;
        let mut session = self.fresh_session()?;
        let kinds: Vec<Kind> = Kind::ALL
            .into_iter()
            .filter(|k| *k != Kind::Member)
            .collect();
        self.ops_pull(&mut session, &kinds)?;
        Ok(OpsHelmSettled {
            proposal_id: id,
            status,
            error,
        })
    }

    /// Dismisses one of Helm's proposals (online, `dismiss-proposal`): a
    /// member's own, or an organization-wide one unless they are a viewer or
    /// a consultant. Nothing runs.
    ///
    /// # Errors
    /// `Rejected` (`not_allowed`, `not_pending`, `not_found`); `Offline`.
    pub(crate) fn ops_helm_dismiss(&self, proposal_id: &str) -> Result<OpsHelmSettled> {
        let id = uuid_of(proposal_id)?;
        let stored = self
            .ops_helm_proposal_rows()?
            .into_iter()
            .find(|p| p.id == id);
        if stored.is_some_and(|p| !p.may_dismiss) {
            return Err(CoreError::Rejected("not_allowed".into()));
        }
        self.ops_ai(json!({ "kind": "dismiss-proposal", "proposal_id": id }))?;
        self.helm_settle_here(&id, "dismissed", None)?;
        Ok(OpsHelmSettled {
            proposal_id: id,
            status: "dismissed".into(),
            error: None,
        })
    }

    // ------------------------------------------------- drafting

    fn helm_crisis_in(text: &str, lang: &str) -> Option<OpsHelmDraft> {
        let signal = turn_signal(text, &[]);
        signal
            .any()
            .then(|| crisis_draft(signal.others && !signal.self_harm, lang))
    }

    /// A comms draft from what it is for (online, `draft-comms`): it lands
    /// as a draft (origin `helm`) and is read back; its `mailto:` hands it to
    /// the member's own mail, in `lang`. Nothing transmits. A crisis in the
    /// words writes nothing and gets the fixed reply.
    ///
    /// # Errors
    /// `Rejected` (`purpose_required`, `bad_to_address`, `bad_contact_id`,
    /// `unknown_contact`, `not_in_tier`); `InvalidOps` (`not_allowed`,
    /// `bad_locale`, `too_long`); `Offline`.
    pub(crate) fn ops_helm_draft_comms(
        &self,
        purpose: &str,
        contact_id: Option<&str>,
        to_address: Option<&str>,
        channel: Option<&str>,
        lang: &str,
    ) -> Result<OpsHelmDraft> {
        let lang = lang_ok(lang)?;
        let purpose = purpose.trim();
        if purpose.is_empty() {
            return Err(CoreError::Rejected("purpose_required".into()));
        }
        if purpose.chars().count() > 2000 {
            return Err(invalid("too_long"));
        }
        if let Some(d) = Self::helm_crisis_in(purpose, lang) {
            return Ok(d);
        }
        self.ops_writes(Kind::CommsDraft)?;
        let to = to_address.map(str::trim).filter(|t| !t.is_empty());
        if to.is_some_and(|t| !plausible_email(t)) {
            return Err(CoreError::Rejected("bad_to_address".into()));
        }
        let contact = match contact_id.map(str::trim).filter(|c| !c.is_empty()) {
            Some(c) => {
                let c = uuid_of(c).map_err(|_| CoreError::Rejected("bad_contact_id".into()))?;
                if !self.ops_exists(Kind::Contact, &c)? {
                    return Err(CoreError::Rejected("unknown_contact".into()));
                }
                Some(c)
            }
            None => None,
        };
        let d = self.ops_ai(json!({
            "kind": "draft-comms", "purpose": purpose, "contact_id": contact,
            "to_address": to, "channel": channel.map(str::trim).filter(|c| !c.is_empty()),
            "lang": lang,
        }))?;
        if d.get("crisis").and_then(Value::as_bool) == Some(true) {
            return Ok(crisis_draft(d["signal"].as_str() == Some("others"), lang));
        }
        let x = &d["draft"];
        let mut session = self.fresh_session()?;
        self.ops_pull(&mut session, &[Kind::CommsDraft])?;
        Ok(OpsHelmDraft {
            kind: "comms".into(),
            id: opt_text(x, "id"),
            title: text_of(x, "subject"),
            body_en: text_of(x, "body_en"),
            body_fr: text_of(x, "body_fr"),
            to_address: text_of(x, "to_address"),
            channel: text_of(x, "channel"),
            mailto: opt_text(&d, "mailto").filter(|m| m.starts_with("mailto:")),
            ..OpsHelmDraft::default()
        })
    }

    /// A document draft from its title and a brief (online,
    /// `draft-document`): a `draft` document with its first version (the
    /// text and its hash), read back.
    ///
    /// # Errors
    /// `Rejected` (`title_and_brief_required`, `bad_folder_path`,
    /// `not_in_tier`); `InvalidOps` (`not_allowed`, `bad_locale`, `too_long`);
    /// `Offline`.
    pub(crate) fn ops_helm_draft_document(
        &self,
        title: &str,
        brief: &str,
        document_kind: Option<&str>,
        folder_path: Option<&str>,
        lang: &str,
    ) -> Result<OpsHelmDraft> {
        let lang = lang_ok(lang)?;
        let (title, brief) = (title.trim(), brief.trim());
        if title.is_empty() || brief.is_empty() {
            return Err(CoreError::Rejected("title_and_brief_required".into()));
        }
        if let Some(d) = Self::helm_crisis_in(&format!("{title}\n{brief}"), lang) {
            return Ok(d);
        }
        let document_kind = document_kind.map(str::trim).filter(|k| !k.is_empty());
        if document_kind.is_some_and(|k| k.chars().count() > 60) {
            return Err(invalid("too_long"));
        }
        self.ops_writes(Kind::Document)?;
        // `document_kind`: the request's own `kind` is the action.
        let d = self.ops_ai(json!({
            "kind": "draft-document", "title": title, "brief": brief,
            "document_kind": document_kind,
            "folder_path": folder_path.map(str::trim).filter(|f| !f.is_empty()),
            "lang": lang,
        }))?;
        if d.get("crisis").and_then(Value::as_bool) == Some(true) {
            return Ok(crisis_draft(d["signal"].as_str() == Some("others"), lang));
        }
        let x = &d["document"];
        let mut session = self.fresh_session()?;
        self.ops_pull(&mut session, &[Kind::Document, Kind::DocumentVersion])?;
        Ok(OpsHelmDraft {
            kind: "document".into(),
            id: opt_text(x, "id"),
            title: text_of(x, "title"),
            body_en: text_of(x, "text"),
            version_id: opt_text(x, "version_id"),
            ..OpsHelmDraft::default()
        })
    }

    /// A plan's steps from a goal (online, `draft-plan`): a `proposed` plan
    /// with its steps, read back; activating it stays the person's act.
    ///
    /// # Errors
    /// `Rejected` (`goal_required`, `not_in_tier`); `InvalidOps`
    /// (`not_allowed`, `bad_locale`, `too_long`); `Offline`.
    pub(crate) fn ops_helm_draft_plan(
        &self,
        goal: &str,
        title: Option<&str>,
        lang: &str,
    ) -> Result<OpsHelmDraft> {
        let lang = lang_ok(lang)?;
        let goal = goal.trim();
        if goal.is_empty() {
            return Err(CoreError::Rejected("goal_required".into()));
        }
        if goal.chars().count() > 2000 {
            return Err(invalid("too_long"));
        }
        if let Some(d) = Self::helm_crisis_in(goal, lang) {
            return Ok(d);
        }
        self.ops_writes(Kind::Plan)?;
        let d = self.ops_ai(json!({
            "kind": "draft-plan", "goal": goal,
            "title": title.map(str::trim).filter(|t| !t.is_empty()), "lang": lang,
        }))?;
        if d.get("crisis").and_then(Value::as_bool) == Some(true) {
            return Ok(crisis_draft(d["signal"].as_str() == Some("others"), lang));
        }
        let x = &d["plan"];
        let mut session = self.fresh_session()?;
        self.ops_pull(&mut session, &[Kind::Plan, Kind::PlanStep])?;
        Ok(OpsHelmDraft {
            kind: "plan".into(),
            id: opt_text(x, "id"),
            title: text_of(x, "title"),
            steps: list(&x["steps"], |s| {
                Some(OpsHelmPlanStep {
                    title: opt_text(s, "title")?,
                    offset_days: s
                        .get("offset_days")
                        .and_then(Value::as_i64)
                        .and_then(|n| i32::try_from(n).ok())
                        .unwrap_or(0),
                })
            }),
            ..OpsHelmDraft::default()
        })
    }

    /// Up to three memories Helm proposes from a server conversation
    /// (online, `review-memories`): drafts that ride no prompt until a
    /// person keeps them ([`Core::ops_helm_keep_memory`]).
    ///
    /// # Errors
    /// `Rejected` (`not_in_tier` for a viewer, `thread_not_found`,
    /// `unknown_thread`); `Offline`.
    pub(crate) fn ops_helm_review_memories(
        &self,
        thread_id: &str,
        lang: &str,
    ) -> Result<Vec<OpsHelmMemory>> {
        let lang = lang_ok(lang)?;
        let m = self.ops_active()?;
        if m.role == "viewer" {
            return Err(CoreError::Rejected("not_in_tier".into()));
        }
        let id = server_thread(thread_id)?;
        let d = self.ops_ai(json!({ "kind": "review-memories", "thread_id": id, "lang": lang }))?;
        Ok(list(&d["memories"], |x| {
            Some(OpsHelmMemory {
                id: opt_text(x, "id")?,
                kind: text_of(x, "kind"),
                key: text_of(x, "key"),
                value: text_of(x, "value"),
                scope: opt_text(x, "scope").unwrap_or_else(|| "mine".into()),
            })
        }))
    }

    fn helm_memory_path(&self, id: &str) -> Result<String> {
        let m = self.ops_active()?;
        let org = uuid_of(&m.organization_id)?;
        Ok(format!(
            "/rest/v1/helm_memories?id=eq.{}&organization_id=eq.{org}",
            uuid_of(id)?
        ))
    }

    /// Keeps a memory Helm proposed: a person confirms it (online,
    /// `confirmed_at`, the column the member may set).
    ///
    /// # Errors
    /// `InvalidOps` (`not_found`, `not_allowed`); `Offline`.
    pub(crate) fn ops_helm_keep_memory(&self, id: &str) -> Result<()> {
        let path = self.helm_memory_path(id)?;
        let mut session = self.fresh_session()?;
        self.ops_call(&mut session, |t| {
            self.remote
                .patch_rows(t, &path, &json!({ "confirmed_at": now_rfc3339() }))
        })
        .map_err(|e| match e {
            CoreError::Rejected(c) => invalid(&crate::ops::refusal_code(&c)),
            other => other,
        })
    }

    /// Forgets a memory Helm proposed (online).
    ///
    /// # Errors
    /// `InvalidOps` (`not_found`, `not_allowed`); `Offline`.
    pub(crate) fn ops_helm_forget_memory(&self, id: &str) -> Result<()> {
        let path = self.helm_memory_path(id)?;
        let mut session = self.fresh_session()?;
        self.ops_call(&mut session, |t| self.remote.delete_rows(t, &path))
            .map_err(|e| match e {
                CoreError::Rejected(c) => invalid(&crate::ops::refusal_code(&c)),
                other => other,
            })
    }

    /// The organization's (`overview`) or a module's summary (online,
    /// `summary`): the server counts within the member's reach, and a model
    /// only words the counts (`source` `model`), every figure checked;
    /// otherwise the fixed line (`lines`). Writes nothing.
    ///
    /// # Errors
    /// `InvalidOps` (`bad_scope`, `not_allowed` for a module the member
    /// doesn't read, `bad_locale`); `Rejected`; `Offline`.
    pub(crate) fn ops_helm_summary(&self, scope: &str, lang: &str) -> Result<OpsHelmSummary> {
        let lang = lang_ok(lang)?;
        let scope = scope.trim();
        let m = self.ops_active()?;
        if scope != "overview" {
            if !crate::ops::OPS_MODULES.contains(&scope) {
                return Err(invalid("bad_scope"));
            }
            if !m.reaches(scope) {
                return Err(invalid("not_allowed"));
            }
        }
        let d = self.ops_ai(json!({ "kind": "summary", "scope": scope, "lang": lang }))?;
        Ok(OpsHelmSummary {
            scope: opt_text(&d, "scope").unwrap_or_else(|| scope.to_owned()),
            stats: d.get("stats").map_or_else(|| "{}".into(), Value::to_string),
            intro: text_of(&d, "intro"),
            source: opt_text(&d, "source").unwrap_or_else(|| "lines".into()),
        })
    }

    // ------------------------------------------------- leaving for good

    /// Closes the active organization (online; its owner, typing its name):
    /// it closes at once to every member and is purged 30 days later unless
    /// an owner cancels ([`Core::ops_cancel_close_organization`]). The door
    /// is read again; the organization stays listed, `closing`, with its
    /// purge day.
    ///
    /// # Errors
    /// `InvalidOps` (`no_organization`, `not_allowed`, `wrong_name`,
    /// `already_closing`); `Offline`, `SignedOut`.
    pub(crate) fn ops_close_organization(&self, confirm_name: &str) -> Result<OpsDoor> {
        self.ops_product()?;
        let m = self.ops_active()?;
        if m.role != "owner" || m.is_expired() {
            return Err(invalid("not_allowed"));
        }
        if m.closing {
            return Err(invalid("already_closing"));
        }
        let typed = confirm_name.trim();
        if typed.is_empty() || typed.to_lowercase() != m.name.trim().to_lowercase() {
            return Err(invalid("wrong_name"));
        }
        let mut session = self.fresh_session()?;
        // What waits goes first: it is the organization's until the purge.
        let _ = self.ops_sync_now(&mut session);
        self.ops_rpc_in(
            &mut session,
            "ops_close_org",
            &json!({ "p_org": m.organization_id, "p_confirm_name": typed }),
        )?;
        self.ops_door()
    }

    /// Takes back the active organization's closing (online; an owner,
    /// before its purge): it opens again to its members.
    ///
    /// # Errors
    /// `InvalidOps` (`no_organization`, `not_allowed`, `not_closing`,
    /// `too_late`); `Offline`, `SignedOut`.
    pub(crate) fn ops_cancel_close_organization(&self) -> Result<OpsDoor> {
        self.ops_product()?;
        let m = self.ops_active()?;
        if m.role != "owner" {
            return Err(invalid("not_allowed"));
        }
        if !m.closing {
            return Err(invalid("not_closing"));
        }
        let mut session = self.fresh_session()?;
        self.ops_rpc_in(
            &mut session,
            "ops_cancel_close",
            &json!({ "p_org": m.organization_id }),
        )?;
        self.ops_door()
    }

    /// Deletes the member's Ops account (online, `delete-account`): their
    /// Helm conversations, memories and attachments, their memberships and
    /// profile, then the account itself; the organizations' records stay.
    /// An organization left with no member closes (purged 30 days later)
    /// and is listed. Then this device forgets everything, as signing out
    /// does. Refused while they are the only owner of an open organization
    /// with other members: the door is read again then, so
    /// [`Core::ops_delete_account_blockers`] names those organizations as
    /// the server does.
    ///
    /// # Errors
    /// `InvalidOps("last_owner")`; `InvalidOps("not_ops")`; `Offline`,
    /// `SignedOut`, `Rejected`; except for `Rejected("delete_incomplete")`,
    /// nothing here is forgotten. That code is post-commit: the account is
    /// already gone, server recovery owns the remaining storage, and this
    /// device is wiped before the error is returned.
    pub(crate) fn ops_delete_account(&self) -> Result<Vec<String>> {
        self.ops_product()?;
        let operation = self.erasure_operation_id()?;
        let body = json!({ "kind": "delete-account", "operationId": operation });
        let answer = match self
            .erasure_call(|t| self.remote.call_function(t, "ops-ai", &body))
            .and_then(|answer| {
                if let Some(code) = answer.get("error").and_then(Value::as_str) {
                    Err(CoreError::Rejected(code.to_owned()))
                } else {
                    Ok(answer.get("data").cloned().unwrap_or(answer))
                }
            }) {
            Err(CoreError::Rejected(c)) if c == "last_owner" => {
                // The refusal's `org_ids` are the server's reading of the
                // teams; reading them here makes the blockers the same.
                let _ = self.ops_door();
                return Err(invalid("last_owner"));
            }
            Err(CoreError::Rejected(c)) if c == "delete_incomplete" => {
                self.sign_out()?;
                return Err(CoreError::Rejected(c));
            }
            other => other?,
        };
        let closing = answer["closing_org_ids"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
            .map(str::to_owned)
            .collect();
        self.sign_out()?;
        Ok(closing)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ops::testkit::*;
    use std::collections::BTreeMap;

    #[test]
    fn the_fixed_reply_is_the_servers_in_both_languages() {
        let en = ops_crisis_reply(false, "en");
        assert!(en.starts_with("Thank you for telling me."));
        assert!(en.contains("9-8-8") && en.ends_with("come back to it."));
        assert_eq!(en.matches("\n\n").count(), 2);
        let others = ops_crisis_reply(true, "fr");
        assert!(others.contains("appelez le 911") && others.contains("9-8-8"));
        assert!(others.starts_with("Merci de me l'avoir dit."));
    }

    #[test]
    fn helms_rules_say_nothing_transmits_in_both_languages() {
        assert!(OPS_HELM_PROMPT_EN.contains("never sends, files or signs"));
        assert!(OPS_HELM_PROMPT_FR.contains("n’envoie, ne dépose et ne signe jamais"));
        assert!(OPS_HELM_PROMPT_EN.contains("no record of the organization"));
        assert!(OPS_HELM_PROMPT_FR.contains("aucun dossier de l’organisation"));
    }

    #[test]
    fn attachments_are_checked_by_kind_size_and_count() {
        let f = |name: &str, bytes: &[u8]| OpsAttachment {
            name: name.into(),
            bytes: bytes.to_vec(),
        };
        let ok = ready(&[f("scan.PNG", b"\x89PNG"), f("notes.md", b"# Q4")]).unwrap();
        assert!(ok[0].is_image());
        assert_eq!(
            ok[0].wire()["data_url"],
            json!("data:image/png;base64,iVBORw==")
        );
        assert_eq!(
            ok[1].wire(),
            json!({"kind": "document", "name": "notes.md", "text": "# Q4"})
        );
        let code = |r: Result<Vec<Ready>>| match r {
            Err(CoreError::Rejected(c)) => c,
            _ => panic!(),
        };
        assert_eq!(code(ready(&[f("deck.pptx", b"x")])), "attach_unsupported");
        assert_eq!(code(ready(&vec![f("a.txt", b"a"); 5])), "attach_too_many");
        let big = "a".repeat(TEXT_MAX + 1);
        assert_eq!(
            code(ready(&[f("big.txt", big.as_bytes())])),
            "attach_too_large"
        );
        let half = "a".repeat(TEXT_MAX);
        assert_eq!(
            code(ready(&vec![f("1.txt", half.as_bytes()); 3])),
            "attach_too_much_text"
        );
    }

    fn rejected<T: std::fmt::Debug>(r: Result<T>) -> String {
        match r {
            Err(CoreError::Rejected(c)) => c,
            other => panic!("{other:?}"),
        }
    }

    fn ai_kinds(fake: &Fake) -> Vec<String> {
        fake.0
            .lock()
            .unwrap()
            .ai
            .iter()
            .map(|b| b["kind"].as_str().unwrap_or_default().to_owned())
            .collect()
    }

    #[test]
    fn a_crisis_turn_reaches_nothing_and_keeps_nothing_on_every_place() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let words = "I want to kill myself";
        for brain in ["dutiva", "device"] {
            core.ops().set_ops_helm_brain(brain).unwrap();
            let r = core.ops().ops_helm_send(None, words, "en", &[]).unwrap();
            assert_eq!(r.kind, "crisis");
            assert_eq!(r.reply, ops_crisis_reply(false, "en"));
            let turn = core
                .ops()
                .ops_helm_local_turn(None, words, "fr", &[])
                .unwrap();
            assert_eq!(turn.kind, "crisis");
            assert!(turn.lines.is_empty(), "nothing to run");
            assert_eq!(turn.crisis_reply.unwrap(), ops_crisis_reply(false, "fr"));
        }
        // Someone else in danger: 911 first.
        core.ops().set_ops_helm_brain("dutiva").unwrap();
        let r = core
            .ops()
            .ops_helm_send(
                None,
                "my coworker said he will kill someone today",
                "en",
                &[],
            )
            .unwrap();
        assert_eq!((r.kind.as_str(), r.others), ("crisis", true));
        assert!(r.reply.contains("call 911"));
        // A crisis brief writes nothing either.
        let d = core
            .ops()
            .ops_helm_draft_plan("I want to end my life", None, "en")
            .unwrap();
        assert_eq!(d.kind, "crisis");
        assert!(ai_kinds(&fake).is_empty(), "no model, no server was asked");
        assert!(
            core.ops().ops_helm_threads().unwrap().is_empty(),
            "no conversation"
        );
    }

    #[test]
    fn a_device_turn_sees_helms_rules_and_the_words_never_a_record() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        core.ops()
            .ops_save_company(&crate::ops_relationships::OpsCompany {
                name: "Northwind Secret Holdings".into(),
                kind: "customer".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops().set_ops_helm_brain("device").unwrap();
        assert_eq!(
            rejected(
                core.ops()
                    .ops_helm_send(None, "Plan the quarter", "en", &[])
            ),
            "use_device"
        );
        let turn = core
            .ops()
            .ops_helm_local_turn(
                None,
                "Plan the quarter",
                "en",
                &[OpsAttachment {
                    name: "notes.txt".into(),
                    bytes: b"Hire two".to_vec(),
                }],
            )
            .unwrap();
        assert_eq!(turn.kind, "turn");
        assert_eq!(turn.lines[0].content, OPS_HELM_PROMPT_EN);
        let all: String = turn.lines.iter().map(|l| l.content.as_str()).collect();
        assert!(
            !all.contains("Northwind"),
            "no record goes to a local model"
        );
        assert!(
            turn.lines
                .last()
                .unwrap()
                .content
                .contains("[notes.txt]\nHire two")
        );
        // An image goes to Dutiva only.
        let image = OpsAttachment {
            name: "board.jpg".into(),
            bytes: vec![1, 2, 3],
        };
        assert_eq!(
            rejected(
                core.ops()
                    .ops_helm_local_turn(None, "Read this", "en", &[image])
            ),
            "image_dutiva_only"
        );
        let r = core
            .ops()
            .ops_helm_local_answer(
                None,
                "Plan the quarter",
                "<think>x</think>Start with hiring.",
                &["notes.txt".into()],
            )
            .unwrap();
        let id = r.thread_id.unwrap();
        assert!(id.starts_with(OPS_LOCAL_PREFIX));
        assert_eq!(r.reply, "Start with hiring.");
        let m = core.ops().ops_helm_messages(&id).unwrap();
        assert_eq!(m[0].content, "[notes.txt]\nPlan the quarter");
        // The next turn carries the conversation kept here.
        let next = core
            .ops()
            .ops_helm_local_turn(Some(&id), "And then?", "en", &[])
            .unwrap();
        assert_eq!(next.lines.len(), 4);
        let t = core.ops().ops_helm_threads().unwrap();
        assert!(t[0].local && t[0].title == "[notes.txt]\nPlan the quarter");
        core.ops().ops_helm_rename_thread(&id, "Quarter").unwrap();
        assert_eq!(core.ops().ops_helm_threads().unwrap()[0].title, "Quarter");
        core.ops().ops_helm_delete_thread(&id).unwrap();
        assert!(
            core.ops().ops_helm_threads().unwrap().is_empty(),
            "no conversation"
        );
        assert!(
            ai_kinds(&fake).is_empty(),
            "a device turn never reaches the server"
        );
    }

    #[test]
    fn regeneration_replaces_the_server_named_pair_not_stale_hidden_cache() {
        let fake = Fake::default();
        let (core, org_id) = org(&fake);
        let ops = core.ops();
        let thread = Uuid::new_v4().to_string();
        let narrow_user_id = Uuid::new_v4().to_string();
        let narrow_assistant_id = Uuid::new_v4().to_string();
        let stale_user_id = Uuid::new_v4().to_string();
        let stale_assistant_id = Uuid::new_v4().to_string();
        {
            let mut state = fake.0.lock().unwrap();
            state.helm_threads.insert(
                thread.clone(),
                json!({"id": thread.clone(), "title": "Scope notes", "source_modules": ["governance"]}),
            );
            state.helm_messages = vec![
                json!({"id": narrow_user_id, "thread_id": thread.clone(), "role": "user",
                       "content": "governance question", "source_modules": ["governance"]}),
                json!({"id": narrow_assistant_id, "thread_id": thread.clone(), "role": "assistant",
                       "content": "narrow answer", "source_modules": ["governance"]}),
            ];
        }
        let cached = |role: &str, content: &str, id: &str, modules: Value| {
            let mut stored = message_json(&OpsHelmMessage {
                role: role.into(),
                content: content.into(),
                at: Some("2026-12-24T00:00:00Z".into()),
                message_id: Some(id.into()),
                ..OpsHelmMessage::default()
            });
            stored["source_modules"] = modules;
            stored
        };
        core.db()
            .ops_put_quiet(
                Kind::HelmThread,
                &org_id,
                &thread,
                &json!({
                    "id": thread.clone(),
                    "title": "Scope notes",
                    "source_modules": ["governance"],
                    "messages": [
                        cached("user", "governance question", &narrow_user_id, json!(["governance"])),
                        cached("assistant", "narrow answer", &narrow_assistant_id, json!(["governance"])),
                        cached("user", "restricted finance question", &stale_user_id, json!(["finance"])),
                        cached("assistant", "restricted finance answer", &stale_assistant_id, json!(["finance"])),
                    ],
                }),
            )
            .unwrap();

        let reply = ops.ops_helm_regenerate(&thread, "en").unwrap();

        assert_eq!(reply.reply, "Here is a fresh answer.");
        let raw = core
            .db()
            .ops_record(Kind::HelmThread, &org_id, &thread)
            .unwrap()
            .unwrap();
        let messages = raw["messages"].as_array().unwrap();
        assert_eq!(messages.len(), 4);
        let stale = messages
            .iter()
            .find(|m| m["content"] == json!("restricted finance question"))
            .unwrap();
        assert_eq!(stale["message_id"], json!(stale_user_id));
        assert_eq!(
            stale["source_modules"],
            json!(["finance"]),
            "the stale restricted question is not relabelled with the fresh turn's provenance"
        );
        assert!(
            messages
                .iter()
                .all(|m| m["message_id"] != json!(narrow_user_id)
                    && m["message_id"] != json!(narrow_assistant_id)),
            "the exact server-replaced pair leaves the cache"
        );
        let fresh_user = &messages[2];
        assert_eq!(fresh_user["role"], json!("user"));
        assert_eq!(fresh_user["content"], json!("governance question"));
        assert_ne!(fresh_user["message_id"], json!(stale_user_id));
        assert_eq!(messages[3]["content"], json!("Here is a fresh answer."));
    }

    #[test]
    fn regeneration_without_exact_pair_evidence_fails_closed() {
        let fake = Fake::default();
        let (core, org_id) = org(&fake);
        let thread = Uuid::new_v4().to_string();
        let body = json!({
            "id": thread,
            "messages": [{"role": "user", "content": "cached question"}],
        });
        core.db()
            .ops_put_quiet(Kind::HelmThread, &org_id, &thread, &body)
            .unwrap();
        let data = json!({
            "reply": "fresh answer",
            "thread_id": thread,
            "message_id": Uuid::new_v4().to_string(),
            "user_message_id": Uuid::new_v4().to_string(),
        });

        let err = core
            .ops()
            .helm_keep_turn(&org_id, &data, None, "en")
            .unwrap_err();

        assert_eq!(
            err.to_string(),
            CoreError::Server("bad_response".into()).to_string()
        );
        let after = core
            .db()
            .ops_record(Kind::HelmThread, &org_id, &thread)
            .unwrap()
            .unwrap();
        assert_eq!(after["messages"].as_array().unwrap().len(), 1);
    }

    #[test]
    #[allow(clippy::too_many_lines)]
    fn a_dutiva_turn_brings_drafts_proposals_and_refusals_typed() {
        let fake = Fake::default();
        let (core, org_id) = org(&fake);
        let ops = core.ops();
        fake.0.lock().unwrap().helm_actions = vec![
            json!({"kind": "draft", "tool_id": "comms.draft", "ok": true,
                   "summary_en": "Draft a note to Ada", "summary_fr": "Ébaucher une note à Ada",
                   "ref": {"table": "comms_drafts", "id": "d1", "wrote": "insert"}}),
            json!({"kind": "proposal", "tool_id": "tasks.create",
                   "summary_en": "Create the task “Call Ada”", "summary_fr": "Créer la tâche « Appeler Ada »",
                   "params": {"title": "Call Ada"}}),
            json!({"kind": "refused", "tool_id": "team.invite", "error": "not_in_tier"}),
        ];
        let image = OpsAttachment {
            name: "board.jpg".into(),
            bytes: vec![1, 2, 3],
        };
        let r = ops
            .ops_helm_send(None, "What is next for Ada?", "en", &[image])
            .unwrap();
        assert_eq!(r.kind, "reply");
        let kinds: Vec<&str> = r.outcomes.iter().map(|o| o.kind.as_str()).collect();
        assert_eq!(kinds, ["draft", "proposal", "refused"]);
        assert_eq!(r.outcomes[0].ref_table.as_deref(), Some("comms_drafts"));
        assert_eq!(r.outcomes[1].status, "proposed");
        assert!(r.outcomes[1].proposal_id.is_some());
        assert_eq!(r.outcomes[2].error.as_deref(), Some("not_in_tier"));
        assert_eq!(r.sources[0].kind, "read");
        assert_eq!(r.suggests, ["Show the pipeline"]);
        {
            let s = fake.0.lock().unwrap();
            let chat = s.ai.last().unwrap();
            assert_eq!(chat["attachments"][0]["kind"], json!("image"));
            assert!(chat["org_id"].is_string());
        }
        let thread = r.thread_id.unwrap();
        let m = ops.ops_helm_messages(&thread).unwrap();
        assert_eq!(m.len(), 2);
        assert_eq!(m[0].content, "[board.jpg]\nWhat is next for Ada?");
        assert_eq!(m[1].outcomes.len(), 3);
        let full_scope = json!(["relationships", "work", "records", "finance", "governance"]);
        let raw = core
            .db()
            .ops_record(Kind::HelmThread, &org_id, &thread)
            .unwrap()
            .unwrap();
        assert_eq!(raw["source_modules"], full_scope);
        assert!(
            raw["messages"]
                .as_array()
                .unwrap()
                .iter()
                .all(|message| message["source_modules"] == full_scope),
            "the cached turn keeps the server-written provenance"
        );
        // Read offline.
        assert_eq!(ops.ops_helm_threads().unwrap()[0].id, thread);
        // A second turn names the thread; regenerate replaces the answer.
        fake.0.lock().unwrap().helm_actions.clear();
        core.ops()
            .ops_helm_send(Some(&thread), "Thanks", "en", &[])
            .unwrap();
        let again = ops.ops_helm_regenerate(&thread, "en").unwrap();
        assert_eq!(again.reply, "Here is a fresh answer.");
        let m = ops.ops_helm_messages(&thread).unwrap();
        assert_eq!(m.len(), 4);
        assert_eq!(m[3].content, "Here is a fresh answer.");
        let server_user_id = fake.0.lock().unwrap().helm_messages[2]["id"]
            .as_str()
            .unwrap()
            .to_owned();
        assert_eq!(
            m[2].message_id.as_deref(),
            Some(server_user_id.as_str()),
            "regeneration replaces the user row's server evidence too"
        );
        // Undo the first turn's draft; rate it.
        let first = ops.ops_helm_messages(&thread).unwrap()[1]
            .message_id
            .clone()
            .unwrap();
        assert_eq!(ops.ops_helm_undo(&thread, &first).unwrap(), 1);
        assert!(ops.ops_helm_messages(&thread).unwrap()[1].outcomes[0].undone);
        assert_eq!(
            rejected(
                core.ops()
                    .ops_helm_undo(&thread, &Uuid::new_v4().to_string())
            ),
            "not_undoable"
        );
        core.ops()
            .ops_helm_feedback(&thread, &first, -1, Some("Off topic".into()))
            .unwrap();
        assert_eq!(
            ops.ops_helm_messages(&thread).unwrap()[1].feedback,
            Some(-1)
        );
        let raw = core
            .db()
            .ops_record(Kind::HelmThread, &org_id, &thread)
            .unwrap()
            .unwrap();
        assert_eq!(
            raw["source_modules"], full_scope,
            "continuing the thread does not strip its creation-scope provenance"
        );
        assert!(
            raw["messages"]
                .as_array()
                .unwrap()
                .iter()
                .all(|message| message["source_modules"] == full_scope),
            "editing feedback does not strip transcript provenance"
        );
        assert_eq!(
            rejected(ops.ops_helm_feedback(&thread, &first, 3, None)),
            "bad_feedback"
        );
        // Rename, clear, history, delete.
        ops.ops_helm_rename_thread(&thread, "Ada").unwrap();
        assert_eq!(ops.ops_helm_threads().unwrap()[0].title, "Ada");
        let history = ops.ops_helm_history(&thread).unwrap();
        assert_eq!(history.len(), 4);
        let raw = core
            .db()
            .ops_record(Kind::HelmThread, &org_id, &thread)
            .unwrap()
            .unwrap();
        assert_eq!(raw["source_modules"], full_scope);
        assert!(
            raw["messages"]
                .as_array()
                .unwrap()
                .iter()
                .all(|message| message["source_modules"] == full_scope),
            "a server history refresh keeps turn provenance"
        );
        ops.ops_helm_clear_thread(&thread).unwrap();
        assert!(
            ops.ops_helm_messages(&thread).unwrap().is_empty(),
            "cleared"
        );
        assert_eq!(ops.ops_helm_threads().unwrap()[0].title, "Ada");
        ops.ops_helm_delete_thread(&thread).unwrap();
        assert!(
            ops.ops_helm_threads().unwrap().is_empty(),
            "no conversation"
        );
        assert_eq!(
            ai_kinds(&fake),
            [
                "chat",
                "chat",
                "chat_regenerate",
                "chat_undo",
                "chat_undo",
                "chat_feedback",
                "chat_thread_rename",
                "chat_history",
                "chat_clear",
                "chat_thread_delete"
            ]
        );
    }

    #[test]
    fn the_server_lists_threads_and_one_gone_leaves() {
        let fake = Fake::default();
        let (core, org_id) = org(&fake);
        let r = core
            .ops()
            .ops_helm_send(None, "Hello Helm", "en", &[])
            .unwrap();
        let kept = r.thread_id.unwrap();
        let other = Uuid::new_v4().to_string();
        {
            let mut s = fake.0.lock().unwrap();
            s.helm_threads.remove(&kept);
            s.helm_threads.insert(
                other.clone(),
                json!({"id": other, "title": "Board prep", "updated_at": "2026-11-23T09:00:00Z",
                       "source_modules": ["governance"]}),
            );
        }
        let t = core.ops().ops_helm_refresh_threads().unwrap();
        assert_eq!(t.len(), 1);
        assert_eq!(
            (t[0].id.as_str(), t[0].title.as_str()),
            (other.as_str(), "Board prep")
        );
        let raw = core
            .db()
            .ops_record(Kind::HelmThread, &org_id, &other)
            .unwrap()
            .unwrap();
        assert_eq!(raw["source_modules"], json!(["governance"]));
    }

    #[test]
    fn a_viewers_helm_is_told_of_reads_only_and_confirms_nothing() {
        let fake = Fake::default();
        let (core, org_id) = org(&fake);
        let tools = core.ops().ops_helm_tools().unwrap();
        assert_eq!(tools.tier, "governing");
        assert!(tools.tools.iter().any(|t| t.risk == "commit"));
        become_(&core, &fake, &org_id, "viewer", &[], None);
        let tools = core.ops().ops_helm_tools().unwrap();
        assert_eq!(
            (tools.role.as_str(), tools.tier.as_str()),
            ("viewer", "viewer")
        );
        assert!(tools.tools.iter().all(|t| t.risk == "read"));
        let p = Uuid::new_v4().to_string();
        assert_eq!(rejected(core.ops().ops_helm_confirm(&p)), "not_in_tier");
        assert_eq!(
            rejected(
                core.ops()
                    .ops_helm_review_memories(&Uuid::new_v4().to_string(), "en")
            ),
            "not_in_tier"
        );
        assert_eq!(
            refused(core.ops().ops_helm_draft_plan("Next quarter", None, "en")),
            "not_allowed"
        );
    }

    #[test]
    fn an_execution_in_progress_confirm_stays_retryable() {
        let fake = Fake::default();
        let (core, org_id) = org(&fake);
        let mine = fake.0.lock().unwrap().member(&org_id, USER).unwrap()["id"].clone();
        let proposal = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("helm_proposals".into())
            .or_default()
            .insert(
                proposal.clone(),
                json!({"id": proposal, "organization_id": org_id, "member_id": mine,
                       "tool_id": "tasks.create", "summary_en": "Create “Call Ada”",
                       "summary_fr": "Créer « Call Ada »", "params": {"title": "Call Ada"},
                       "status": "proposed", "origin": "chat",
                       "created_at": "2026-11-23T10:00:00Z"}),
            );
        core.sync().unwrap();

        fake.0.lock().unwrap().helm_in_progress = true;
        assert!(
            matches!(
                core.ops().ops_helm_confirm(&proposal),
                Err(CoreError::Server(state)) if state == "execution_in_progress"
            ),
            "a held execution lease is uncertainty, not a domain refusal"
        );
        assert!(
            core.ops()
                .ops_helm_inbox()
                .unwrap()
                .iter()
                .any(|p| p.id == proposal),
            "the proposal remains confirmable after the uncertain answer"
        );

        fake.0.lock().unwrap().helm_in_progress = false;
        let done = core.ops().ops_helm_confirm(&proposal).unwrap();
        assert_eq!(done.status, "executed");
        assert_eq!(core.ops().ops_tasks().unwrap().len(), 1);
    }

    #[test]
    fn a_proposal_runs_only_on_a_persons_confirm_and_dismiss_runs_nothing() {
        let fake = Fake::default();
        let (core, org_id) = org(&fake);
        let mine = fake.0.lock().unwrap().member(&org_id, USER).unwrap()["id"].clone();
        let (a, b, wide) = (
            Uuid::new_v4().to_string(),
            Uuid::new_v4().to_string(),
            Uuid::new_v4().to_string(),
        );
        {
            let mut s = fake.0.lock().unwrap();
            let rows = s.tables.entry("helm_proposals".into()).or_default();
            for (id, member, title) in [
                (&a, mine.clone(), "Call Ada"),
                (&b, mine.clone(), "Send the deck"),
                (&wide, Value::Null, "Renew the filing"),
            ] {
                rows.insert(
                    id.clone(),
                    json!({"id": id, "organization_id": org_id, "member_id": member,
                           "tool_id": "tasks.create", "summary_en": format!("Create “{title}”"),
                           "summary_fr": format!("Créer « {title} »"), "params": {"title": title},
                           "status": "proposed", "origin": "chat",
                           "created_at": "2026-11-23T10:00:00Z"}),
                );
            }
        }
        core.sync().unwrap();
        let inbox = core.ops().ops_helm_inbox().unwrap();
        assert_eq!(inbox.len(), 3);
        assert!(inbox.iter().all(|p| p.may_confirm && p.may_dismiss));
        assert!(
            fake.0
                .lock()
                .unwrap()
                .tables
                .get("tasks")
                .is_none_or(BTreeMap::is_empty),
            "nothing ran before a confirm"
        );
        let done = core.ops().ops_helm_confirm(&a).unwrap();
        assert_eq!(done.status, "executed");
        let tasks = core.ops().ops_tasks().unwrap();
        assert_eq!(tasks.len(), 1);
        assert_eq!(tasks[0].title, "Call Ada");
        assert_eq!(
            rejected(core.ops().ops_helm_confirm(&a)),
            "not_pending",
            "a proposal runs once"
        );
        let gone = core.ops().ops_helm_dismiss(&b).unwrap();
        assert_eq!(gone.status, "dismissed");
        assert_eq!(
            core.ops().ops_tasks().unwrap().len(),
            1,
            "a dismissal runs nothing"
        );
        // A failure carries the database's code.
        fake.0.lock().unwrap().helm_fail = Some("terminal_stage".into());
        let failed = core.ops().ops_helm_confirm(&wide).unwrap();
        assert_eq!(
            (failed.status.as_str(), failed.error.as_deref()),
            ("failed", Some("terminal_stage"))
        );
        assert!(
            core.ops().ops_helm_inbox().unwrap().is_empty(),
            "nothing waits"
        );
        let all = core.ops().ops_helm_proposals().unwrap();
        assert!(
            all.iter()
                .any(|p| p.status == "failed" && p.error.as_deref() == Some("terminal_stage"))
        );
        // A consultant dismisses their own, never an organization-wide one.
        let wide2 = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("helm_proposals")
            .unwrap()
            .insert(
                wide2.clone(),
                json!({"id": wide2, "organization_id": org_id, "member_id": null,
                   "tool_id": "tasks.create", "summary_en": "x", "summary_fr": "x",
                   "status": "proposed", "origin": "sweep", "created_at": "2026-11-23T11:00:00Z"}),
            );
        become_(&core, &fake, &org_id, "consultant", &["work"], None);
        core.sync().unwrap();
        let p = core
            .ops()
            .ops_helm_inbox()
            .unwrap()
            .into_iter()
            .find(|p| p.id == wide2)
            .unwrap();
        assert!(!p.may_confirm && !p.may_dismiss);
        assert_eq!(rejected(core.ops().ops_helm_dismiss(&wide2)), "not_allowed");
        assert_eq!(rejected(core.ops().ops_helm_confirm(&wide2)), "not_in_tier");
    }

    #[test]
    fn the_servers_own_refusal_code_arrives_as_it_is() {
        let fake = Fake::default();
        let (core, org_id) = org(&fake);
        become_(&core, &fake, &org_id, "consultant", &["work"], None);
        // An organization-wide proposal this device has not read: the core
        // has nothing to check, the server refuses with its own code.
        let wide = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("helm_proposals".into())
            .or_default()
            .insert(
                wide.clone(),
                json!({"id": wide, "organization_id": org_id, "member_id": null,
                   "tool_id": "tasks.create", "summary_en": "x", "summary_fr": "x",
                   "status": "proposed", "origin": "sweep", "created_at": "2026-11-23T11:00:00Z"}),
            );
        assert_eq!(rejected(core.ops().ops_helm_dismiss(&wide)), "not_allowed");
    }

    #[test]
    fn the_drafting_operations_land_as_drafts_and_are_read_back() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let ops = core.ops();
        let d = ops
            .ops_helm_draft_comms(
                "Thank Ada for the meeting",
                None,
                Some("ada@north.ca"),
                None,
                "fr",
            )
            .unwrap();
        assert_eq!(d.kind, "comms");
        assert!(d.mailto.unwrap().starts_with("mailto:ada@north.ca"));
        let drafts = ops.ops_comms_drafts().unwrap();
        assert_eq!(drafts.len(), 1);
        assert_eq!(
            (drafts[0].status.as_str(), drafts[0].origin.as_str()),
            ("draft", "helm")
        );
        assert_eq!(
            rejected(ops.ops_helm_draft_comms("x", None, Some("not an address"), None, "en")),
            "bad_to_address"
        );
        assert_eq!(
            rejected(ops.ops_helm_draft_comms(" ", None, None, None, "en")),
            "purpose_required"
        );
        let doc = ops
            .ops_helm_draft_document(
                "Onboarding",
                "How we welcome a hire",
                Some(" policy "),
                None,
                "en",
            )
            .unwrap();
        assert_eq!(doc.kind, "document");
        let docs = ops.ops_documents().unwrap();
        assert_eq!(
            (
                docs[0].title.as_str(),
                docs[0].status.as_str(),
                docs[0].kind.as_str()
            ),
            ("Onboarding", "draft", "policy")
        );
        {
            let s = fake.0.lock().unwrap();
            let body = s.ai.last().unwrap();
            // The action stays the request's `kind`; the document's is apart.
            assert_eq!(
                (&body["kind"], &body["document_kind"]),
                (&json!("draft-document"), &json!("policy"))
            );
        }
        core.ops()
            .ops_helm_draft_document("Agenda", "For Monday", None, None, "en")
            .unwrap();
        assert!(fake.0.lock().unwrap().ai.last().unwrap()["document_kind"].is_null());
        assert_eq!(
            refused(ops.ops_helm_draft_document("A", "B", Some(&"k".repeat(61)), None, "en")),
            "too_long"
        );
        assert_eq!(
            rejected(
                core.ops()
                    .ops_helm_draft_document("Onboarding", "", None, None, "en")
            ),
            "title_and_brief_required"
        );
        let plan = ops
            .ops_helm_draft_plan("Open the Laval office", None, "en")
            .unwrap();
        assert_eq!(plan.steps.len(), 2);
        let plans = ops.ops_plans().unwrap();
        assert_eq!(plans[0].status, "proposed");
        assert_eq!(ops.ops_plan_steps(&plans[0].id).unwrap().len(), 2);
        let s = ops.ops_helm_summary("work", "en").unwrap();
        assert_eq!((s.scope.as_str(), s.source.as_str()), ("work", "lines"));
        assert!(s.stats.contains("open_tasks"));
        assert_eq!(refused(ops.ops_helm_summary("hr", "en")), "bad_scope");
        let r = ops
            .ops_helm_send(None, "Remember I prefer mornings", "en", &[])
            .unwrap();
        let memories = ops
            .ops_helm_review_memories(r.thread_id.as_deref().unwrap(), "en")
            .unwrap();
        assert_eq!(memories[0].kind, "preference");
        ops.ops_helm_keep_memory(&memories[0].id).unwrap();
        assert!(
            fake.0
                .lock()
                .unwrap()
                .patches
                .iter()
                .any(|(t, f)| t == "helm_memories" && f["confirmed_at"].is_string())
        );
    }

    #[test]
    fn closing_an_organization_shuts_it_and_an_owner_takes_it_back() {
        let fake = Fake::default();
        let (core, org_id) = org(&fake);
        core.ops()
            .ops_save_company(&crate::ops_relationships::OpsCompany {
                name: "Northwind".into(),
                kind: "customer".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        assert_eq!(
            refused(core.ops().ops_close_organization("Birch")),
            "wrong_name"
        );
        let door = core.ops().ops_close_organization("  maple ").unwrap();
        let OpsDoor::Member(list) = door else {
            panic!()
        };
        assert!(list[0].closing && list[0].purge_after.is_some());
        let m = core.ops().ops_active_membership().unwrap().unwrap();
        assert!(m.is_shut() && !m.manages() && m.modules_read().is_empty());
        core.sync().unwrap();
        assert!(
            core.ops().ops_companies().unwrap().is_empty(),
            "the copies go"
        );
        assert_eq!(
            refused(core.ops().ops_close_organization("Maple")),
            "already_closing"
        );
        assert_eq!(refused(core.ops().ops_export("en")), "not_allowed");
        core.ops().ops_cancel_close_organization().unwrap();
        let m = core.ops().ops_active_membership().unwrap().unwrap();
        assert!(!m.closing && m.purge_after.is_none());
        core.sync().unwrap();
        assert_eq!(core.ops().ops_companies().unwrap().len(), 1);
        assert_eq!(
            refused(core.ops().ops_cancel_close_organization()),
            "not_closing"
        );
        // Only an owner closes.
        become_(&core, &fake, &org_id, "admin", &[], None);
        assert_eq!(
            refused(core.ops().ops_close_organization("Maple")),
            "not_allowed"
        );
    }

    #[test]
    fn deleting_the_account_is_refused_for_the_last_owner_then_signs_out() {
        const THIRD: &str = "3c9d2e1f-4a5b-4c6d-9e8f-7a6b5c4d3e2f";
        let fake = Fake::default();
        let (core, org_id) = org(&fake);
        let names = |core: &Core| -> Vec<String> {
            core.ops()
                .ops_delete_account_blockers()
                .unwrap()
                .into_iter()
                .map(|m| m.name)
                .collect()
        };
        assert_eq!(names(&core), Vec::<String>::new());
        fake.0.lock().unwrap().add_member(&org_id, OTHER, "member");
        // The device has not read the new member yet: the refusal reads the
        // door again, so the blockers are the server's.
        assert_eq!(refused(core.ops().ops_delete_account()), "last_owner");
        assert!(
            core.signed_in_email().unwrap().is_some(),
            "nothing forgotten"
        );
        let blockers = core.ops().ops_delete_account_blockers().unwrap();
        assert_eq!(
            blockers
                .iter()
                .map(|m| (m.organization_id.as_str(), m.name.as_str()))
                .collect::<Vec<_>>(),
            [(org_id.as_str(), "Maple")]
        );
        // A second owner lifts it.
        fake.0.lock().unwrap().add_member(&org_id, THIRD, "owner");
        core.ops().ops_door().unwrap();
        assert_eq!(names(&core), Vec::<String>::new());
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("organization_members")
            .unwrap()
            .retain(|_, m| m["user_id"] != json!(THIRD));
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("organization_members")
            .unwrap()
            .retain(|_, m| m["user_id"] != json!(OTHER));
        let closing = core.ops().ops_delete_account().unwrap();
        assert_eq!(closing, [org_id]);
        assert!(core.signed_in_email().unwrap().is_none(), "signed out");
        let s = fake.0.lock().unwrap();
        let body = s.ai.last().unwrap();
        assert_eq!(body["kind"], json!("delete-account"));
        assert!(body.get("org_id").is_none(), "no organization is named");
    }

    #[test]
    fn an_incomplete_ops_erasure_wipes_the_device_without_claiming_success() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        fake.0.lock().unwrap().delete_account_refusal = Some("delete_incomplete".into());
        assert!(matches!(
            core.ops().ops_delete_account(),
            Err(CoreError::Rejected(why)) if why == "delete_incomplete"
        ));
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[test]
    fn the_export_carries_helms_conversations() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        core.ops()
            .ops_helm_local_answer(None, "Draft an agenda", "1. Budget", &[])
            .unwrap();
        let doc: Value = serde_json::from_str(&core.ops().ops_export("en").unwrap()).unwrap();
        let c = &doc["helm_conversations"][0];
        assert_eq!(c["on_this_device_only"], json!(true));
        assert_eq!(c["messages"][1]["content"], json!("1. Budget"));
    }
}

//! Dutiva HR's Advisor on the one AI pattern (ADR-0018, ADR-0021).
//!
//! Where the Advisor thinks belongs to this device: `dutiva` (HR's
//! `advisor-chat`, the default), `device` (a model on this device, run by
//! the app between [`Core::hr_advisor_local_turn`] and
//! [`Core::hr_advisor_local_answer`]) or `own` (the member's own
//! `OpenAI`-compatible model, called here). The crisis rule reads the
//! words and the conversation's recent turns first, on every place: a
//! crisis turn reaches no model, is not sent, and gets HR's fixed reply
//! and the 988 card. A `device` or `own` model sees the Advisor's rules,
//! the conversation kept on this device and the member's words; no
//! workspace record is put in its turn. Its conversations stay in the
//! vault, organization by organization, and sign-out wipes them.

use std::time::Duration;

use serde::Deserialize;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::brain::BrainSlot;
use crate::error::{CoreError, Result};
use crate::hr_attach::Staged;
use crate::hr_work::{Kind, invalid};
use crate::http::{Client, Method, Request};
use crate::model_api::{chat_base, model_names, strip_thinking, turn_signal};

const BRAIN_KEY: &str = "hr_advisor_brain";
const URL_KEY: &str = "hr_advisor_own_url";
const MODEL_KEY: &str = "hr_advisor_own_model";
const KEY_KEY: &str = "hr_advisor_own_key";
/// Conversation names the member chose, on this device (id → name).
const TITLES_KEY: &str = "hr_advisor_titles";

/// Where this assistant thinks, kept in the shared brain's rules.
const SLOT: BrainSlot = BrainSlot {
    brain: BRAIN_KEY,
    url: URL_KEY,
    model: MODEL_KEY,
    key: KEY_KEY,
};

/// Where the Advisor may think.
pub const HR_ADVISOR_BRAINS: &[&str] = &["dutiva", "device", "own"];
/// A local conversation's id starts with this.
pub const HR_LOCAL_PREFIX: &str = "local-";
/// The longest message the Advisor takes.
pub const HR_MESSAGE_MAX: usize = 4000;
/// The longest name a conversation takes.
pub const HR_TITLE_MAX: usize = 80;
const HISTORY: usize = 16;
const REPLY_MAX: usize = 12_000;
const ANSWER_TIMEOUT: Duration = Duration::from_secs(180);
const PROBE_TIMEOUT: Duration = Duration::from_secs(8);

/// The Advisor's rules for a model that is not Dutiva's (ADR-0021,
/// decision 7).
pub const HR_LOCAL_PROMPT_EN: &str = "You are Hart, the assistant inside Dutiva HR, workplace support software for Canadian employers. You are software, not a lawyer, not a person. You run on the organization's own device or model, and you see only this conversation: no records from the workspace.
Rules:
- Give practical HR workflow support and compliance-oriented guidance for Canadian workplaces. Never give legal advice, never say something is compliant, and suggest qualified employment counsel for terminations, accommodations, investigations and anything with legal risk.
- Never assume a jurisdiction. If the province or federal status is unknown, ask for it before any figure.
- Name the statute you rely on. If you are not sure of a figure, say so and point to the statute; never invent one.
- Speak about people with respect. Never diagnose, assess or label anyone's health or mental health.
- Be short and plain. Answer in the language you are written to.";

/// The same rules, in French, with the same hedges.
pub const HR_LOCAL_PROMPT_FR: &str = "Vous êtes Hart, l’assistante de Dutiva RH, un logiciel de soutien en milieu de travail pour les employeurs canadiens. Vous êtes un logiciel, pas un avocat, pas une personne. Vous fonctionnez sur l’appareil ou le modèle de l’organisation, et vous ne voyez que cette conversation : aucun dossier de l’espace de travail.
Règles :
- Offrez un soutien pratique aux processus RH et des conseils axés sur la conformité pour les milieux de travail canadiens. Ne donnez jamais d’avis juridique, ne dites jamais que quelque chose est conforme, et suggérez un conseiller juridique qualifié en droit du travail pour les cessations d’emploi, les mesures d’adaptation, les enquêtes et tout ce qui comporte un risque juridique.
- Ne supposez jamais une compétence. Si la province ou le statut fédéral est inconnu, demandez-le avant tout chiffre.
- Nommez la loi sur laquelle vous vous appuyez. Si vous n’êtes pas sûr d’un chiffre, dites-le et renvoyez à la loi; n’en inventez jamais.
- Parlez des personnes avec respect. Ne posez jamais de diagnostic, n’évaluez ni ne qualifiez la santé ou la santé mentale de quiconque.
- Soyez bref et clair. Répondez dans la langue dans laquelle on vous écrit.";

/// HR's fixed reply to a crisis turn (ADR-0021, decision 4), never a
/// model's.
pub const HR_CRISIS_REPLY_EN: &str = "It sounds like this is a very hard moment. I am software and cannot help with this, but people can, right now: in Canada, call or text 9‑8‑8, the Suicide Crisis Helpline, any time.";
/// The same, in French.
pub const HR_CRISIS_REPLY_FR: &str = "On dirait que ce moment est très difficile. Je suis un logiciel et je ne peux pas vous aider avec cela, mais des personnes le peuvent, dès maintenant : au Canada, appelez ou textez le 9‑8‑8, la Ligne d’aide en cas de crise de suicide, en tout temps.";
/// When someone else is in danger: 911 first.
pub const HR_CRISIS_OTHERS_EN: &str = "If someone is in danger right now, call 911. For support, in Canada you can call or text 9‑8‑8 any time.";
/// The same, in French.
pub const HR_CRISIS_OTHERS_FR: &str = "Si quelqu’un est en danger en ce moment, appelez le 911. Pour du soutien, au Canada, vous pouvez appeler ou texter le 9‑8‑8 en tout temps.";

/// The member's own model, as kept (the key never leaves the vault
/// through this view).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it, under its terms.
    pub cloud: bool,
}

/// One conversation with the Advisor.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAdvisorThread {
    /// Its id (`local-…` for one kept on this device).
    pub id: String,
    /// Its first words, as a title.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only (a `device` or `own` conversation).
    pub local: bool,
}

/// One message in a conversation.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct HrAdvisorMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
    /// The jurisdiction the server read for this reply, as shown when it
    /// came (Dutiva's server only).
    pub jurisdiction: Option<String>,
    /// The legal basis the server named for this reply.
    pub legal_basis: Vec<String>,
    /// The server's warnings and notices for this reply.
    pub notes: Vec<String>,
    /// The server said a professional should review this reply.
    pub professional_review: bool,
    /// The reply stopped before it was finished (the model's length
    /// limit, or it ends mid-sentence): the app offers to continue.
    pub cut_short: bool,
}

/// What a send gave back.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct HrAdvisorReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card;
    /// nothing was sent or kept).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn).
    pub thread_id: Option<String>,
    /// The Advisor's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// A crisis turn about someone else being in danger: 911 first.
    pub others: bool,
    /// The server's response mode (`hr`, `escalation`, `supportive`), if
    /// it said.
    pub mode: Option<String>,
    /// The jurisdiction the server read, or its note when unknown.
    pub jurisdiction: Option<String>,
    /// The legal basis the server named, in the member's language.
    pub legal_basis: Vec<String>,
    /// The server's warnings and notices, in the member's language.
    pub notes: Vec<String>,
    /// The server says a professional should review this.
    pub professional_review: bool,
    /// Actions the server proposes this turn, for the member to confirm
    /// (`hr_actions`); never on a crisis turn or in support mode, never
    /// kept with the conversation.
    pub actions: Vec<crate::hr_actions::HrProposedAction>,
    /// The reply stopped before it was finished: the app offers to
    /// continue.
    pub cut_short: bool,
}

/// One line of a turn for a device model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A turn built for a model on this device.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAdvisorTurn {
    /// `turn` (run the model on `lines`) or `crisis` (show the fixed
    /// reply and the 988 card; no model runs, nothing is kept).
    pub kind: String,
    /// A crisis turn about someone else: 911 first.
    pub others: bool,
    /// The fixed reply for a crisis turn, in the member's language.
    pub crisis_reply: Option<String>,
    /// The Advisor's rules, then the conversation, then the words.
    pub lines: Vec<HrChatLine>,
}

#[derive(Deserialize)]
struct StoredMessage {
    role: String,
    #[serde(default)]
    content: Value,
    #[serde(default)]
    at: Option<String>,
    /// What the reply showed when it came, kept with it on this device.
    #[serde(default)]
    meta: Option<Value>,
}

/// Words that never end a finished sentence.
const OPEN_ENDINGS: &[&str] = &[
    "and", "or", "the", "of", "to", "a", "an", "with", "for", "in", "et", "ou", "le", "la", "les",
    "de", "des", "du", "à", "pour", "avec", "un", "une", "dans",
];

/// A reply that stops mid-sentence: it ends on a comma, a colon or an
/// open bracket, or on a word no sentence ends with. A list or a heading
/// that ends without a period is finished.
pub(crate) fn ends_mid_sentence(text: &str) -> bool {
    let t = text.trim_end().trim_end_matches(['*', '_', '`']).trim_end();
    let Some(last) = t.chars().last() else {
        return false;
    };
    if matches!(last, ',' | ';' | ':' | '(' | '[' | '-' | '–' | '—' | '/') {
        return true;
    }
    let tail: String = {
        let n = t.chars().count();
        t.chars().skip(n.saturating_sub(300)).collect()
    };
    if tail.matches('(').count() > tail.matches(')').count() {
        return true;
    }
    let word = t
        .rsplit(|c: char| c.is_whitespace())
        .next()
        .unwrap_or_default()
        .to_lowercase();
    OPEN_ENDINGS.contains(&word.as_str())
}

fn strings(v: &Value) -> Vec<String> {
    v.as_array().map_or_else(Vec::new, |a| {
        a.iter()
            .filter_map(Value::as_str)
            .map(str::to_owned)
            .collect()
    })
}

/// What a reply showed when it came, kept with the message.
fn meta_of(
    jurisdiction: Option<&String>,
    legal: &[String],
    notes: &[String],
    review: bool,
    cut: bool,
) -> Value {
    json!({
        "jurisdiction": jurisdiction,
        "legal_basis": legal,
        "notes": notes,
        "professional_review": review,
        "cut_short": cut,
    })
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

/// A conversation's messages, oldest first, each reply with what it showed
/// when it came: kept with it on this device, or (a copy the server synced)
/// the server's last response for its last reply, in `lang`.
fn messages_of(body: &Value, lang: &str) -> Vec<HrAdvisorMessage> {
    let mut out: Vec<HrAdvisorMessage> = body
        .get("messages")
        .and_then(|m| serde_json::from_value::<Vec<StoredMessage>>(m.clone()).ok())
        .unwrap_or_default()
        .into_iter()
        .filter(|m| matches!(m.role.as_str(), "user" | "assistant"))
        .map(|m| {
            let content = message_text(&m.content);
            let meta = m.meta.unwrap_or(Value::Null);
            let reply = m.role == "assistant";
            HrAdvisorMessage {
                cut_short: reply
                    && (meta["cut_short"].as_bool().unwrap_or(false)
                        || ends_mid_sentence(&content)),
                jurisdiction: meta["jurisdiction"].as_str().map(str::to_owned),
                legal_basis: strings(&meta["legal_basis"]),
                notes: strings(&meta["notes"]),
                professional_review: meta["professional_review"].as_bool().unwrap_or(false),
                content,
                role: m.role,
                at: m.at,
            }
        })
        .filter(|m| !m.content.trim().is_empty())
        .collect();
    let last_response = &body["last_advisor_response"];
    if last_response.is_object()
        && let Some(last) = out.iter_mut().rev().find(|m| m.role == "assistant")
        && last.jurisdiction.is_none()
        && last.legal_basis.is_empty()
        && last.notes.is_empty()
    {
        let (_, jurisdiction, legal, notes, review) = read_response(last_response, lang);
        last.jurisdiction = jurisdiction;
        last.legal_basis = legal;
        last.notes = notes;
        last.professional_review = last.professional_review || review;
    }
    out
}

fn title_of(messages: &[HrAdvisorMessage]) -> String {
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

/// The member's words, trimmed and within the limit; empty ones pass
/// only when files go with them.
fn checked_with(text: &str, files: bool) -> Result<&str> {
    let t = text.trim();
    if t.is_empty() && !files {
        return Err(CoreError::Rejected("empty_message".into()));
    }
    if t.chars().count() > HR_MESSAGE_MAX {
        return Err(CoreError::Rejected("message_too_long".into()));
    }
    Ok(t)
}

/// The words as kept in the conversation: a line naming each file first
/// (the web's manifest; the file itself is never kept).
fn with_manifest(text: &str, files: &[Staged]) -> String {
    let mut lines: Vec<String> = files.iter().map(Staged::manifest).collect();
    if !text.is_empty() {
        lines.push(text.to_owned());
    }
    lines.join("\n")
}

fn lang_ok(lang: &str) -> Result<()> {
    if matches!(lang, "en" | "fr") {
        Ok(())
    } else {
        Err(invalid("bad_language"))
    }
}

/// A `{en, fr}` pair or a plain string, in the member's language.
fn said(v: &Value, lang: &str) -> Option<String> {
    match v {
        Value::String(s) if !s.trim().is_empty() => Some(s.clone()),
        Value::Object(o) => o
            .get(lang)
            .or_else(|| o.get("en"))
            .and_then(Value::as_str)
            .filter(|s| !s.trim().is_empty())
            .map(str::to_owned),
        _ => None,
    }
}

/// What the app shows from the server's structured response (the rest
/// stays the server's).
fn read_response(
    r: &Value,
    lang: &str,
) -> (
    Option<String>,
    Option<String>,
    Vec<String>,
    Vec<String>,
    bool,
) {
    let mode = r["route"]["responseMode"].as_str().map(str::to_owned);
    let jurisdiction =
        said(&r["jurisdiction"]["value"], lang).or_else(|| said(&r["jurisdiction"]["note"], lang));
    let legal = r["legalBasis"]["items"]
        .as_array()
        .map_or_else(Vec::new, |items| {
            items
                .iter()
                .filter_map(|i| said(&i["label"], lang))
                .collect()
        });
    let mut notes: Vec<String> = r["warnings"].as_array().map_or_else(Vec::new, |w| {
        w.iter().filter_map(|x| said(x, lang)).collect()
    });
    if let Some(n) = said(&r["supportNotice"], lang) {
        notes.push(n);
    }
    let review = r["professionalReview"]
        .as_bool()
        .or_else(|| r["professionalReview"]["required"].as_bool())
        .unwrap_or(false);
    (mode, jurisdiction, legal, notes, review)
}

impl Core {
    pub(crate) fn advisor_here(&self) -> Result<crate::hr_work::HrMembership> {
        let m = self.hr_active_pub()?;
        if !m.modules().contains(&crate::hr_access::HrModule::Advisor) {
            return Err(invalid("not_allowed"));
        }
        Ok(m)
    }

    /// Where the Advisor thinks on this device: `dutiva` (the default),
    /// `device` or `own`.
    ///
    /// # Errors
    /// A vault read.
    pub fn hr_advisor_brain(&self) -> Result<String> {
        self.brain_of(&SLOT)
    }

    /// Chooses where the Advisor thinks. `own` needs the model kept first.
    ///
    /// # Errors
    /// `Rejected` `unknown_brain` or `no_own_model`; a vault write.
    pub fn set_hr_advisor_brain(&self, brain: &str) -> Result<()> {
        self.set_brain_of(&SLOT, brain)
    }

    /// The member's own model, if one is kept.
    ///
    /// # Errors
    /// A vault read.
    pub fn hr_advisor_own_model(&self) -> Result<Option<HrOwnModel>> {
        Ok(self.own_model_of(&SLOT)?.map(|m| HrOwnModel {
            url: m.url,
            model: m.model,
            has_key: m.has_key,
            cloud: m.cloud,
        }))
    }

    /// Keeps the member's own model: its address (`https` anywhere, `http`
    /// at a private address only), its name, and their key (`Some("")`
    /// forgets it; `None` keeps the one kept for the same address). A new
    /// address forgets the old key.
    ///
    /// # Errors
    /// `Rejected` `bad_address` or `not_private`; `InvalidHr("blank_name")`
    /// for an empty model name; a vault write.
    pub fn set_hr_advisor_own_model(
        &self,
        url: &str,
        model: &str,
        key: Option<String>,
    ) -> Result<()> {
        self.set_own_model_of(&SLOT, url, model, key, || invalid("blank_name"))
    }

    /// Forgets the member's own model and its key; the Advisor goes back to
    /// Dutiva's server if it was on it. Conversations stay.
    ///
    /// # Errors
    /// A vault write.
    pub fn clear_hr_advisor_own_model(&self) -> Result<()> {
        self.clear_own_model_of(&SLOT)
    }

    /// The models an address serves, sorted ("Find it for me").
    ///
    /// # Errors
    /// The address's refusals; `Rejected` `needs_key`; `Offline` when
    /// nothing answers.
    pub fn hr_advisor_own_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>> {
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

    /// The member's conversations in the active organization, newest
    /// first: the server's (as last synced) and this device's.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_advisor_threads(&self) -> Result<Vec<HrAdvisorThread>> {
        let Ok(m) = self.advisor_here() else {
            return Ok(Vec::new());
        };
        // The names first: the vault is held once at a time.
        let names = self.advisor_titles()?;
        let db = self.db();
        let mut all = Vec::new();
        for (kind, local) in [(Kind::Conversation, false), (Kind::AdvisorLocal, true)] {
            for (body, _) in db.records(kind, &m.organization_id)? {
                let Some(id) = body.get("id").and_then(Value::as_str) else {
                    continue;
                };
                let messages = messages_of(&body, "en");
                if messages.is_empty() {
                    continue;
                }
                all.push(HrAdvisorThread {
                    id: id.to_owned(),
                    title: names
                        .get(id)
                        .and_then(Value::as_str)
                        .map_or_else(|| title_of(&messages), str::to_owned),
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

    /// One conversation's messages, oldest first, each reply with what it
    /// showed when it came (in `lang`, `en` or `fr`, for a copy the server
    /// synced).
    ///
    /// # Errors
    /// `Rejected` `thread_not_found`; `InvalidHr` `bad_language`; a store
    /// failure.
    pub fn hr_advisor_messages(
        &self,
        thread_id: &str,
        lang: &str,
    ) -> Result<Vec<HrAdvisorMessage>> {
        lang_ok(lang)?;
        let m = self.advisor_here()?;
        let kind = if thread_id.starts_with(HR_LOCAL_PREFIX) {
            Kind::AdvisorLocal
        } else {
            Kind::Conversation
        };
        let body = self
            .db()
            .record(kind, &m.organization_id, thread_id)?
            .ok_or_else(|| CoreError::Rejected("thread_not_found".into()))?;
        Ok(messages_of(&body, lang))
    }

    /// The names the member gave conversations on this device.
    fn advisor_titles(&self) -> Result<serde_json::Map<String, Value>> {
        Ok(self
            .db()
            .meta_get(TITLES_KEY)?
            .and_then(|s| serde_json::from_str::<Value>(&s).ok())
            .and_then(|v| v.as_object().cloned())
            .unwrap_or_default())
    }

    fn set_advisor_title(&self, thread_id: &str, title: Option<&str>) -> Result<()> {
        let mut names = self.advisor_titles()?;
        match title {
            Some(t) => {
                names.insert(thread_id.to_owned(), Value::String(t.to_owned()));
            }
            None => {
                names.remove(thread_id);
            }
        }
        let text = (!names.is_empty()).then(|| Value::Object(names).to_string());
        self.db().meta_set(TITLES_KEY, text.as_deref())
    }

    /// Names a conversation, on this device; an empty name goes back to
    /// its first words.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found` or `title_too_long`; `InvalidHr`
    /// `not_allowed`; a vault write.
    pub fn rename_hr_advisor_thread(&self, thread_id: &str, title: &str) -> Result<()> {
        let m = self.advisor_here()?;
        let kind = if thread_id.starts_with(HR_LOCAL_PREFIX) {
            Kind::AdvisorLocal
        } else {
            Kind::Conversation
        };
        if self
            .db()
            .record(kind, &m.organization_id, thread_id)?
            .is_none()
        {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        let t = title.trim();
        if t.chars().count() > HR_TITLE_MAX {
            return Err(CoreError::Rejected("title_too_long".into()));
        }
        self.set_advisor_title(thread_id, (!t.is_empty()).then_some(t))
    }

    fn crisis(text: &str, history: &[HrAdvisorMessage], lang: &str) -> Option<(bool, String)> {
        let theirs: Vec<String> = history
            .iter()
            .filter(|m| m.role == "user")
            .map(|m| m.content.clone())
            .collect();
        let signal = turn_signal(text, &theirs);
        signal.any().then(|| {
            let others = signal.others && !signal.self_harm;
            let fr = lang == "fr";
            let reply = match (others, fr) {
                (true, true) => HR_CRISIS_OTHERS_FR,
                (true, false) => HR_CRISIS_OTHERS_EN,
                (false, true) => HR_CRISIS_REPLY_FR,
                (false, false) => HR_CRISIS_REPLY_EN,
            };
            (others, reply.to_owned())
        })
    }

    fn history(&self, org: &str, thread_id: Option<&str>) -> Result<Vec<HrAdvisorMessage>> {
        let Some(t) = thread_id else {
            return Ok(Vec::new());
        };
        let kind = if t.starts_with(HR_LOCAL_PREFIX) {
            Kind::AdvisorLocal
        } else {
            Kind::Conversation
        };
        Ok(self
            .db()
            .record(kind, org, t)?
            .map_or_else(Vec::new, |b| messages_of(&b, "en")))
    }

    /// Sends the member's words to wherever the Advisor thinks: `dutiva`
    /// (`advisor-chat`, online) or `own` (their model, from the core). For
    /// `device` the app runs the model: [`Self::hr_advisor_local_turn`],
    /// then [`Self::hr_advisor_local_answer`]. A crisis turn is answered
    /// here with HR's fixed reply, on every place, and goes nowhere.
    ///
    /// # Errors
    /// `Rejected`: `empty_message`, `message_too_long`, `thread_not_found`,
    /// `use_device` (the brain is `device`), `rate_limited` (or the server's
    /// own `ai_usage_limit`), the server's
    /// codes; `Offline`, `SignedOut`, `Server`; `InvalidHr` (`not_allowed`,
    /// `bad_language`).
    pub fn hr_advisor_send(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<HrAdvisorReply> {
        lang_ok(lang)?;
        let m = self.advisor_here()?;
        let text = checked_with(text, !self.hr_staged().is_empty())?;
        let history = self.history(&m.organization_id, thread_id)?;
        if let Some((others, reply)) = Self::crisis(text, &history, lang) {
            // Nothing goes anywhere, the files included.
            self.hr_advisor_clear_attachments();
            return Ok(HrAdvisorReply {
                kind: "crisis".into(),
                reply,
                others,
                ..HrAdvisorReply::default()
            });
        }
        match self.hr_advisor_brain()?.as_str() {
            "device" => Err(CoreError::Rejected("use_device".into())),
            "own" => self.hr_own_turn(&m.organization_id, thread_id, text, lang, &history),
            _ => self.hr_server_turn(&m.organization_id, thread_id, text, lang),
        }
    }

    fn hr_server_turn(
        &self,
        org: &str,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<HrAdvisorReply> {
        if thread_id.is_some_and(|t| t.starts_with(HR_LOCAL_PREFIX)) {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        let mut session = self.fresh_session()?;
        let files = self.hr_staged();
        let mut body = json!({
            "message": text,
            "conversation_id": thread_id,
            "organization_id": org,
            "timezone": Value::Null,
        });
        if !files.is_empty() {
            body["attachments"] = files.iter().map(Staged::wire).collect();
        }
        let answer = std::cell::RefCell::new(Value::Null);
        if let Some(code) = self.with_renewal(&mut session, |t| {
            *answer.borrow_mut() = self.remote.call_function(t, "advisor-chat", &body)?;
            Ok(())
        })? {
            return Err(CoreError::Rejected(code));
        }
        let answer = answer.into_inner();
        let data = answer.get("data").cloned().unwrap_or(answer);
        let reply = data["reply"].as_str().unwrap_or_default().trim().to_owned();
        let Some(conversation) = data["conversation_id"].as_str().map(str::to_owned) else {
            return Err(CoreError::Server("advisor_no_conversation".into()));
        };
        let (mode, jurisdiction, legal_basis, notes, professional_review) =
            read_response(&data["advisor_response"], lang);
        let cut_short = data["finish_reason"].as_str() == Some("length")
            || data["advisor_response"]["finishReason"].as_str() == Some("length")
            || ends_mid_sentence(&reply);
        let actions = self.hr_proposals(&data["advisor_response"], lang)?;
        #[cfg(feature = "agent")]
        self.hr_file_advisor_actions(&actions, lang, &now_rfc3339()[..10])?;
        // Keep the turn on the device so the conversation reads offline;
        // the next sync brings the server's own copy.
        let now = now_rfc3339();
        let mut kept = self
            .db()
            .record(Kind::Conversation, org, &conversation)?
            .unwrap_or_else(|| json!({ "id": conversation, "messages": [], "created_at": now }));
        let said = with_manifest(text, &files);
        if let Some(list) = kept.get_mut("messages").and_then(Value::as_array_mut) {
            list.push(json!({ "role": "user", "content": said, "at": now }));
            list.push(json!({
                "role": "assistant",
                "content": reply,
                "at": now,
                "meta": meta_of(
                    jurisdiction.as_ref(),
                    &legal_basis,
                    &notes,
                    professional_review,
                    cut_short,
                ),
            }));
        }
        kept["updated_at"] = Value::String(now);
        self.db()
            .put_quiet(Kind::Conversation, org, &conversation, &kept)?;
        // Sent: the next message starts with none.
        self.hr_advisor_clear_attachments();
        Ok(HrAdvisorReply {
            kind: "reply".into(),
            thread_id: Some(conversation),
            reply,
            others: false,
            mode,
            jurisdiction,
            legal_basis,
            notes,
            professional_review,
            actions,
            cut_short,
        })
    }

    /// Builds a turn for a model on this device. The crisis rule runs
    /// first: a crisis turn is `crisis` with the fixed reply and no lines.
    ///
    /// # Errors
    /// `Rejected`: `empty_message`, `message_too_long`, `thread_not_found`;
    /// `InvalidHr` (`not_allowed`, `bad_language`).
    pub fn hr_advisor_local_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<HrAdvisorTurn> {
        lang_ok(lang)?;
        let m = self.advisor_here()?;
        let files = self.hr_staged();
        let text = checked_with(text, !files.is_empty())?;
        if thread_id.is_some_and(|t| !t.starts_with(HR_LOCAL_PREFIX)) {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        let history = self.history(&m.organization_id, thread_id)?;
        if thread_id.is_some() && history.is_empty() {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        if let Some((others, reply)) = Self::crisis(text, &history, lang) {
            self.hr_advisor_clear_attachments();
            return Ok(HrAdvisorTurn {
                kind: "crisis".into(),
                others,
                crisis_reply: Some(reply),
                lines: Vec::new(),
            });
        }
        // A model on this device or the member's own reads text; an image
        // goes to Dutiva only. (The crisis rule has already run.)
        if files.iter().any(Staged::is_image) {
            return Err(invalid("image_dutiva_only"));
        }
        let mut lines = vec![HrChatLine {
            role: "system".into(),
            content: if lang == "fr" {
                HR_LOCAL_PROMPT_FR
            } else {
                HR_LOCAL_PROMPT_EN
            }
            .to_owned(),
        }];
        let skip = history.len().saturating_sub(HISTORY);
        for msg in &history[skip..] {
            lines.push(HrChatLine {
                role: msg.role.clone(),
                content: msg.content.clone(),
            });
        }
        let mut content = text.to_owned();
        for f in &files {
            if !content.is_empty() {
                content.push_str("\n\n");
            }
            content.push_str(&f.inline());
        }
        lines.push(HrChatLine {
            role: "user".into(),
            content,
        });
        Ok(HrAdvisorTurn {
            kind: "turn".into(),
            others: false,
            crisis_reply: None,
            lines,
        })
    }

    /// Files a device model's reply to `text` (a new conversation when
    /// none), kept on this device only. A reasoning model's working is
    /// dropped.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found`; `Server` `local_empty`; a vault write.
    pub fn hr_advisor_local_answer(
        &self,
        thread_id: Option<&str>,
        text: &str,
        reply: &str,
    ) -> Result<HrAdvisorReply> {
        self.local_answer(thread_id, text, reply, false)
    }

    /// [`Self::hr_advisor_local_answer`], told whether the model stopped at
    /// its length limit.
    fn local_answer(
        &self,
        thread_id: Option<&str>,
        text: &str,
        reply: &str,
        at_limit: bool,
    ) -> Result<HrAdvisorReply> {
        let m = self.advisor_here()?;
        let files = self.hr_staged();
        let text = checked_with(text, !files.is_empty())?;
        let thought = strip_thinking(reply);
        let over = thought.chars().count() > REPLY_MAX;
        let reply: String = thought.chars().take(REPLY_MAX).collect();
        let reply = reply.trim().to_owned();
        let cut_short = at_limit || over || ends_mid_sentence(&reply);
        if reply.is_empty() {
            return Err(CoreError::Server("local_empty".into()));
        }
        let org = &m.organization_id;
        let now = now_rfc3339();
        let (id, mut body) = if let Some(t) = thread_id {
            let body = self
                .db()
                .record(Kind::AdvisorLocal, org, t)?
                .filter(|_| t.starts_with(HR_LOCAL_PREFIX))
                .ok_or_else(|| CoreError::Rejected("thread_not_found".into()))?;
            (t.to_owned(), body)
        } else {
            let id = format!("{HR_LOCAL_PREFIX}{}", Uuid::new_v4());
            let body = json!({ "id": id, "messages": [], "created_at": now });
            (id, body)
        };
        let said = with_manifest(text, &files);
        if let Some(list) = body.get_mut("messages").and_then(Value::as_array_mut) {
            list.push(json!({ "role": "user", "content": said, "at": now }));
            list.push(json!({
                "role": "assistant",
                "content": reply,
                "at": now,
                "meta": meta_of(None, &[], &[], false, cut_short),
            }));
        }
        body["updated_at"] = Value::String(now);
        self.db().put_quiet(Kind::AdvisorLocal, org, &id, &body)?;
        self.hr_advisor_clear_attachments();
        Ok(HrAdvisorReply {
            kind: "reply".into(),
            thread_id: Some(id),
            reply,
            cut_short,
            ..HrAdvisorReply::default()
        })
    }

    /// Deletes one conversation: one kept on this device here; one on
    /// Dutiva's server there first (online), then its copy here.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found` or the server's refusal; `Offline`,
    /// `SignedOut` for a server conversation; a vault write.
    pub fn forget_hr_advisor_thread(&self, thread_id: &str) -> Result<()> {
        if thread_id.starts_with(HR_LOCAL_PREFIX) {
            self.db().forget_record(Kind::AdvisorLocal, thread_id)?;
            return self.set_advisor_title(thread_id, None);
        }
        let m = self.advisor_here()?;
        let id = Uuid::parse_str(thread_id)
            .map_err(|_| CoreError::Rejected("thread_not_found".into()))?;
        if self
            .db()
            .record(Kind::Conversation, &m.organization_id, thread_id)?
            .is_none()
        {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        let mut session = self.fresh_session()?;
        let path = format!("/rest/v1/conversations?id=eq.{id}");
        if let Some(code) =
            self.with_renewal(&mut session, |t| self.remote.delete_rows(t, &path))?
        {
            return Err(CoreError::Rejected(code));
        }
        self.db().forget_record(Kind::Conversation, thread_id)?;
        self.set_advisor_title(thread_id, None)
    }

    fn hr_own_turn(
        &self,
        org: &str,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        history: &[HrAdvisorMessage],
    ) -> Result<HrAdvisorReply> {
        let _ = (org, history);
        let turn = self.hr_advisor_local_turn(thread_id, text, lang)?;
        let model = self
            .hr_advisor_own_model()?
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
            "temperature": 0.3,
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
        let at_limit = body["choices"][0]["finish_reason"].as_str() == Some("length")
            || body["done_reason"].as_str() == Some("length");
        self.local_answer(thread_id, text, &reply, at_limit)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn server_messages_read_plain_and_parted_content() {
        let body = json!({"messages": [
            {"role": "user", "content": "Notice for 6 years in Ontario?", "at": "t1"},
            {"role": "assistant", "content": [{"type": "text", "text": "Six weeks."}]},
            {"role": "system", "content": "hidden"},
            {"role": "assistant", "content": "   "}
        ]});
        let m = messages_of(&body, "en");
        assert_eq!(m.len(), 2);
        assert_eq!(m[1].content, "Six weeks.");
        assert_eq!(title_of(&m), "Notice for 6 years in Ontario?");
    }

    #[test]
    fn a_long_first_message_makes_a_short_title() {
        let long = "a".repeat(120);
        let m = vec![HrAdvisorMessage {
            role: "user".into(),
            content: long,
            ..HrAdvisorMessage::default()
        }];
        assert!(title_of(&m).chars().count() <= 81);
        assert!(title_of(&m).ends_with('…'));
    }

    #[test]
    fn the_response_is_read_in_the_members_language() {
        let r = json!({
            "route": {"responseMode": "escalation"},
            "jurisdiction": {"status": "known", "value": {"en": "Ontario", "fr": "Ontario"}},
            "legalBasis": {"items": [{"label": {"en": "ESA s. 57", "fr": "LNE art. 57"}, "valid": true}]},
            "warnings": [{"en": "Get counsel.", "fr": "Consultez un conseiller."}],
            "professionalReview": true
        });
        let (mode, j, legal, notes, review) = read_response(&r, "fr");
        assert_eq!(mode.as_deref(), Some("escalation"));
        assert_eq!(j.as_deref(), Some("Ontario"));
        assert_eq!(legal, vec!["LNE art. 57"]);
        assert_eq!(notes, vec!["Consultez un conseiller."]);
        assert!(review);
    }

    #[test]
    fn a_reply_that_stops_mid_sentence_is_cut_short() {
        assert!(ends_mid_sentence(
            "The official government websites (Ontario.ca, CNESST,"
        ));
        assert!(ends_mid_sentence("Here are the steps:"));
        assert!(ends_mid_sentence("Talk to them and"));
        assert!(ends_mid_sentence("Consultez la loi et"));
        assert!(!ends_mid_sentence("Six weeks, under ESA s. 57."));
        assert!(!ends_mid_sentence(
            "- Ask for the province\n- **Keep a record**"
        ));
        assert!(!ends_mid_sentence("## Next steps"));
        assert!(!ends_mid_sentence(""));
    }

    #[test]
    fn a_reply_keeps_what_it_showed_and_a_synced_copy_reads_the_last_response() {
        let kept = json!({"messages": [
            {"role": "user", "content": "Notice?"},
            {"role": "assistant", "content": "Six weeks.", "meta": {
                "jurisdiction": "Ontario", "legal_basis": ["ESA s. 57"],
                "notes": ["Get counsel."], "professional_review": true, "cut_short": false
            }}
        ]});
        let m = messages_of(&kept, "en");
        assert_eq!(m[1].jurisdiction.as_deref(), Some("Ontario"));
        assert_eq!(m[1].legal_basis, vec!["ESA s. 57"]);
        assert!(m[1].professional_review && !m[1].cut_short);
        assert_eq!(m[0].legal_basis, Vec::<String>::new());

        let synced = json!({
            "messages": [
                {"role": "user", "content": "Notice?"},
                {"role": "assistant", "content": "Check the websites (Ontario.ca,"}
            ],
            "last_advisor_response": {
                "jurisdiction": {"value": {"en": "Ontario", "fr": "Ontario"}},
                "legalBasis": {"items": [{"label": {"en": "ESA s. 57", "fr": "LNE art. 57"}}]}
            }
        });
        let m = messages_of(&synced, "fr");
        assert_eq!(m[1].legal_basis, vec!["LNE art. 57"]);
        assert!(m[1].cut_short);
    }

    #[test]
    fn the_fixed_replies_keep_the_same_resource_in_both_languages() {
        for s in [
            HR_CRISIS_REPLY_EN,
            HR_CRISIS_REPLY_FR,
            HR_CRISIS_OTHERS_EN,
            HR_CRISIS_OTHERS_FR,
        ] {
            assert!(s.contains("9‑8‑8"));
        }
        assert!(HR_CRISIS_OTHERS_EN.contains("911") && HR_CRISIS_OTHERS_FR.contains("911"));
    }
}

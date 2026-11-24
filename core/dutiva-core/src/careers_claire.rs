//! Claire, the search coach, on the one AI pattern (ADR-0018; ADR-0026,
//! decision 8). Where she thinks belongs to this device: `dutiva`
//! (`candidate-ai`'s chat, the default), `device` (a model on this device,
//! run by the app between [`Core::careers_claire_local_turn`] and
//! [`Core::careers_claire_local_answer`]) or `own` (the candidate's own
//! `OpenAI`-compatible model, called here, their key kept in the vault).
//!
//! The crisis rule runs first, on every place: the candidate's words and
//! their last turns in the conversation. A crisis turn reaches no model, is
//! not sent, and gets HR's fixed reply with 988 (911 when someone else is
//! in danger); `candidate-ai` holds the same rule for its own turns. A
//! `device` or `own` model sees Claire's rules, the conversation kept on
//! this device and the candidate's words, and the parts of their profile
//! only when they turn that on. Those conversations stay in the vault.

use std::time::Duration;

use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::careers::{Kind, opt, s};
use crate::error::{CoreError, Result};
use crate::http::{Client, Method, Request};
use crate::model_api::{chat_base, model_names, strip_thinking, turn_signal};

const BRAIN_KEY: &str = "careers_claire_brain";
const URL_KEY: &str = "careers_claire_own_url";
const MODEL_KEY: &str = "careers_claire_own_model";
const KEY_KEY: &str = "careers_claire_own_key";
const SHARE_KEY: &str = "careers_claire_share_profile";

/// Where Claire may think.
pub const CLAIRE_BRAINS: &[&str] = &["dutiva", "device", "own"];
/// A conversation kept on this device starts with this.
pub const CLAIRE_LOCAL_PREFIX: &str = "local-";
/// The server's own default conversation (its `thread_id` is null).
pub const CLAIRE_DEFAULT_THREAD: &str = "default";
/// The longest message Claire takes (the server's limit).
pub const CLAIRE_MESSAGE_MAX: usize = 1200;
const HISTORY: usize = 16;
const REPLY_MAX: usize = 12_000;
const ANSWER_TIMEOUT: Duration = Duration::from_secs(180);
const PROBE_TIMEOUT: Duration = Duration::from_secs(8);

/// Claire's rules for a model that is not Dutiva's.
pub const CLAIRE_LOCAL_PROMPT_EN: &str = "You are Claire, the job-search coach inside Dutiva Careers, for people looking for work in Canada. You are software, not a recruiter, not a person. You run on the candidate's own device or model, and you see only this conversation (and the profile details they chose to share, if any).
Rules:
- Help them search, prepare and apply: what to look for, how to read a posting, how to present what they have done, how to get ready for an interview.
- Never invent or embellish experience, credentials or results. Work only with what they tell you.
- Never promise an outcome, and never say what an employer will decide.
- Do not give legal, immigration or tax advice; suggest a licensed professional for work permits, contracts and disputes.
- Be kind and plain. A job search is hard; say so when it helps. Answer in the language you are written to.";

/// The same rules, in French, with the same hedges.
pub const CLAIRE_LOCAL_PROMPT_FR: &str = "Vous êtes Claire, la coach de recherche d’emploi de Dutiva Carrières, pour les personnes qui cherchent du travail au Canada. Vous êtes un logiciel, pas une recruteuse, pas une personne. Vous fonctionnez sur l’appareil ou le modèle de la personne candidate, et vous ne voyez que cette conversation (et les éléments de profil qu’elle a choisi de partager, s’il y en a).
Règles :
- Aidez-la à chercher, à se préparer et à postuler : quoi chercher, comment lire une offre, comment présenter ce qu’elle a fait, comment se préparer à une entrevue.
- N’inventez et n’embellissez jamais une expérience, un diplôme ou un résultat. Travaillez seulement avec ce qu’elle vous dit.
- Ne promettez jamais un résultat et ne dites jamais ce qu’un employeur décidera.
- Ne donnez pas d’avis juridique, d’immigration ou fiscal; suggérez un professionnel agréé pour les permis de travail, les contrats et les litiges.
- Soyez bienveillante et simple. Une recherche d’emploi est difficile; dites-le quand cela aide. Répondez dans la langue dans laquelle on vous écrit.";

/// The fixed reply to a crisis turn, HR's (the same words `candidate-ai`
/// and the Advisor give).
pub const CLAIRE_CRISIS_REPLY_EN: &str = "It sounds like this is a very hard moment. I am software and cannot help with this, but people can, right now: in Canada, call or text 988, the Suicide Crisis Helpline, any time.";
/// The same, in French.
pub const CLAIRE_CRISIS_REPLY_FR: &str = "On dirait que ce moment est très difficile. Je suis un logiciel et je ne peux pas vous aider avec cela, mais des personnes le peuvent, dès maintenant : au Canada, appelez ou textez le 988, la Ligne d’aide en cas de crise de suicide, en tout temps.";
/// When someone else is in danger.
pub const CLAIRE_CRISIS_OTHERS_EN: &str = "If someone is in danger right now, call 911. For support, in Canada you can call or text 988 any time.";
/// The same, in French.
pub const CLAIRE_CRISIS_OTHERS_FR: &str = "Si quelqu’un est en danger en ce moment, appelez le 911. Pour du soutien, au Canada, vous pouvez appeler ou texter le 988 en tout temps.";

/// The candidate's own model, as kept (the key never leaves the vault
/// through this view).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// A key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what they type goes to it, under its terms.
    pub cloud: bool,
}

/// One conversation with Claire.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersClaireThread {
    /// Its id (`local-…` on this device; `default` the server's first).
    pub id: String,
    /// Its title, or its first words.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only.
    pub local: bool,
}

/// One message in a conversation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersClaireMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
}

/// What a send gave back.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct CareersClaireReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn on a device).
    pub thread_id: Option<String>,
    /// Claire's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// A crisis turn about someone else being in danger: 911 first.
    pub others: bool,
    /// Up to three short things to ask next.
    pub suggests: Vec<String>,
    /// Where her answer came from, as the server named it.
    pub sources: Vec<String>,
}

/// One line of a turn for a device model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A turn built for a model on this device.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersClaireTurn {
    /// `turn` (run the model on `lines`) or `crisis` (show the fixed reply
    /// and the 988 card; no model runs, nothing is kept).
    pub kind: String,
    /// A crisis turn about someone else: 911 first.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// Claire's rules, then the conversation, then the words.
    pub lines: Vec<CareersChatLine>,
}

fn messages_of(body: &Value) -> Vec<CareersClaireMessage> {
    body["messages"].as_array().map_or_else(Vec::new, |list| {
        list.iter()
            .filter_map(|m| {
                let role = s(m, "role");
                let content = s(m, "content");
                (matches!(role.as_str(), "user" | "assistant") && !content.trim().is_empty()).then(
                    || CareersClaireMessage {
                        role,
                        content,
                        at: opt(m, "at"),
                    },
                )
            })
            .collect()
    })
}

fn title_of(body: &Value, messages: &[CareersClaireMessage]) -> String {
    if let Some(t) = opt(body, "title") {
        return t;
    }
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

fn checked(text: &str) -> Result<&str> {
    let t = text.trim();
    if t.is_empty() {
        return Err(CoreError::Rejected("empty_message".into()));
    }
    if t.chars().count() > CLAIRE_MESSAGE_MAX {
        return Err(CoreError::Rejected("message_too_long".into()));
    }
    Ok(t)
}

fn lang_ok(lang: &str) -> Result<()> {
    if matches!(lang, "en" | "fr") {
        Ok(())
    } else {
        Err(CoreError::Rejected("bad_language".into()))
    }
}

/// The fixed reply when the words, or the candidate's last turns, carry a
/// crisis signal.
fn crisis(text: &str, history: &[CareersClaireMessage], lang: &str) -> Option<(bool, String)> {
    let theirs: Vec<String> = history
        .iter()
        .filter(|m| m.role == "user")
        .map(|m| m.content.clone())
        .collect();
    let signal = turn_signal(text, &theirs);
    signal.any().then(|| {
        let others = signal.others && !signal.self_harm;
        let reply = match (others, lang == "fr") {
            (true, true) => CLAIRE_CRISIS_OTHERS_FR,
            (true, false) => CLAIRE_CRISIS_OTHERS_EN,
            (false, true) => CLAIRE_CRISIS_REPLY_FR,
            (false, false) => CLAIRE_CRISIS_REPLY_EN,
        };
        (others, reply.to_owned())
    })
}

impl Core {
    fn claire_kind(thread: &str) -> Kind {
        if thread.starts_with(CLAIRE_LOCAL_PREFIX) {
            Kind::ClaireLocal
        } else {
            Kind::Claire
        }
    }

    /// Keeps a conversation as it now stands, nothing queued.
    fn claire_keep(&self, kind: Kind, id: &str, body: &Value) -> Result<()> {
        self.db().conn.execute(
            "INSERT INTO careers_records (kind, id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, 0, 0, NULL)
             ON CONFLICT (kind, id) DO UPDATE SET body = excluded.body",
            rusqlite::params![kind.code(), id, body.to_string()],
        )?;
        Ok(())
    }

    fn claire_history(&self, thread: Option<&str>) -> Result<Vec<CareersClaireMessage>> {
        let Some(t) = thread else {
            return Ok(Vec::new());
        };
        Ok(self
            .db()
            .careers_get(Self::claire_kind(t), t)?
            .map_or_else(Vec::new, |b| messages_of(&b)))
    }

    /// Where Claire thinks on this device: `dutiva` (the default), `device`
    /// or `own`.
    ///
    /// # Errors
    /// A vault read.
    pub fn careers_claire_brain(&self) -> Result<String> {
        Ok(self
            .db()
            .meta_get(BRAIN_KEY)?
            .filter(|b| matches!(b.as_str(), "device" | "own"))
            .unwrap_or_else(|| "dutiva".to_owned()))
    }

    /// Chooses where Claire thinks. `own` needs the model kept first.
    ///
    /// # Errors
    /// `Rejected` `unknown_brain` or `no_own_model`; a vault write.
    pub fn set_careers_claire_brain(&self, brain: &str) -> Result<()> {
        if !CLAIRE_BRAINS.contains(&brain) {
            return Err(CoreError::Rejected("unknown_brain".into()));
        }
        if brain == "own" && self.careers_claire_own_model()?.is_none() {
            return Err(CoreError::Rejected("no_own_model".into()));
        }
        self.db().meta_set(BRAIN_KEY, Some(brain))
    }

    /// Whether a `device` or `own` model may read the candidate's profile
    /// (their headline, role, years, location and summary). Off until they
    /// turn it on; Dutiva's server reads the portal's rows either way.
    ///
    /// # Errors
    /// A vault read.
    pub fn careers_claire_shares_profile(&self) -> Result<bool> {
        Ok(self.db().meta_get(SHARE_KEY)?.as_deref() == Some("on"))
    }

    /// Turns sharing the profile with a local model on or off.
    ///
    /// # Errors
    /// A vault write.
    pub fn set_careers_claire_shares_profile(&self, on: bool) -> Result<()> {
        self.db().meta_set(SHARE_KEY, on.then_some("on"))
    }

    /// The candidate's own model, if one is kept.
    ///
    /// # Errors
    /// A vault read.
    pub fn careers_claire_own_model(&self) -> Result<Option<CareersOwnModel>> {
        let db = self.db();
        let (Some(url), Some(model)) = (db.meta_get(URL_KEY)?, db.meta_get(MODEL_KEY)?) else {
            return Ok(None);
        };
        Ok(Some(CareersOwnModel {
            cloud: chat_base(&url).is_ok_and(|(_, c)| c),
            url,
            model,
            has_key: db.meta_get(KEY_KEY)?.is_some_and(|k| !k.is_empty()),
        }))
    }

    /// Keeps the candidate's own model: its address (`https` anywhere,
    /// `http` at a private address only), its name, and their key
    /// (`Some("")` forgets it; `None` keeps the one for the same address).
    ///
    /// # Errors
    /// `Rejected` `bad_address`, `not_private` or `blank_name`.
    pub fn set_careers_claire_own_model(
        &self,
        url: &str,
        model: &str,
        key: Option<String>,
    ) -> Result<()> {
        let (base, _) = chat_base(url)?;
        let model = model.trim();
        if model.is_empty() || model.chars().count() > 200 {
            return Err(CoreError::Rejected("blank_name".into()));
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

    /// Forgets the candidate's own model and its key; Claire goes back to
    /// Dutiva's server if she was on it. Conversations stay.
    ///
    /// # Errors
    /// A vault write.
    pub fn clear_careers_claire_own_model(&self) -> Result<()> {
        let db = self.db();
        for k in [URL_KEY, MODEL_KEY, KEY_KEY] {
            db.meta_set(k, None)?;
        }
        if db.meta_get(BRAIN_KEY)?.as_deref() == Some("own") {
            db.meta_set(BRAIN_KEY, None)?;
        }
        Ok(())
    }

    /// The models an address serves, sorted ("Find it for me").
    ///
    /// # Errors
    /// The address's refusals; `Rejected` `needs_key`; `Offline`.
    pub fn careers_claire_own_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>> {
        let (base, _) = chat_base(url)?;
        let key = if key.is_some() {
            key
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
            st => Err(CoreError::Server(format!("own_http_{st}"))),
        }
    }

    /// Claire's conversations, newest first: Dutiva's (as last read) and
    /// this device's.
    ///
    /// # Errors
    /// `InvalidCareers("not_careers")`; a store failure.
    pub fn careers_claire_threads(&self) -> Result<Vec<CareersClaireThread>> {
        self.careers_product()?;
        let db = self.db();
        let mut all = Vec::new();
        for (kind, local) in [(Kind::Claire, false), (Kind::ClaireLocal, true)] {
            for (body, _) in db.careers_all(kind)? {
                let messages = messages_of(&body);
                if messages.is_empty() {
                    continue;
                }
                all.push(CareersClaireThread {
                    id: s(&body, "id"),
                    title: title_of(&body, &messages),
                    updated_at: opt(&body, "updated_at"),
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

    /// One conversation's messages, oldest first.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found`.
    pub fn careers_claire_messages(&self, thread_id: &str) -> Result<Vec<CareersClaireMessage>> {
        self.careers_product()?;
        let body = self
            .db()
            .careers_get(Self::claire_kind(thread_id), thread_id)?
            .ok_or_else(|| CoreError::Rejected("thread_not_found".into()))?;
        Ok(messages_of(&body))
    }

    /// Reads Claire's conversations on Dutiva's server again (online), so
    /// they read offline: each one's last 60 turns.
    ///
    /// # Errors
    /// `Offline`, `SignedOut`, `Rejected`.
    pub fn careers_claire_refresh(&self) -> Result<()> {
        self.careers_product()?;
        let call = |body: Value| -> Result<Value> {
            let mut session = self.fresh_session()?;
            let out = std::cell::RefCell::new(Value::Null);
            if let Some(code) = self.careers_send(&mut session, |t| {
                *out.borrow_mut() = self.remote.call_function(t, "candidate-ai", &body)?;
                Ok(())
            })? {
                return Err(CoreError::Rejected(code));
            }
            let v = out.into_inner();
            Ok(v.get("data").cloned().unwrap_or(v))
        };
        let listed = call(json!({ "kind": "chat_threads" }))?;
        let mut threads: Vec<(Option<String>, Option<String>, Option<String>)> =
            vec![(None, None, None)];
        for t in listed["threads"].as_array().cloned().unwrap_or_default() {
            threads.push((opt(&t, "id"), opt(&t, "title"), opt(&t, "created_at")));
        }
        let mut rows = Vec::new();
        for (id, title, created) in threads {
            let turns = call(json!({ "kind": "chat_history", "threadId": id, "limit": 60 }))?;
            let messages: Vec<Value> = turns["turns"]
                .as_array()
                .cloned()
                .unwrap_or_default()
                .iter()
                .map(|m| json!({ "role": s(m, "role"), "content": s(m, "content"), "at": opt(m, "created_at") }))
                .collect();
            if messages.is_empty() {
                continue;
            }
            let updated = messages.last().and_then(|m| opt(m, "at")).or(created);
            rows.push(json!({
                "id": id.unwrap_or_else(|| CLAIRE_DEFAULT_THREAD.to_owned()),
                "title": title, "messages": messages, "updated_at": updated,
            }));
        }
        self.db().careers_apply(Kind::Claire, &rows)
    }

    /// Sends the candidate's words to wherever Claire thinks: `dutiva`
    /// (online) or `own` (their model, from the core). For `device` the app
    /// runs the model: [`Self::careers_claire_local_turn`], then
    /// [`Self::careers_claire_local_answer`]. A crisis turn is answered here
    /// with the fixed reply, on every place, and goes nowhere. `None` starts
    /// a new conversation.
    ///
    /// # Errors
    /// `Rejected`: `empty_message`, `message_too_long`, `bad_language`,
    /// `thread_not_found`, `use_device`, `daily_limit` and the server's
    /// codes; `Offline`, `SignedOut`, `Server`.
    pub fn careers_claire_send(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<CareersClaireReply> {
        self.careers_product()?;
        lang_ok(lang)?;
        let text = checked(text)?;
        let history = self.claire_history(thread_id)?;
        if let Some((others, reply)) = crisis(text, &history, lang) {
            return Ok(CareersClaireReply {
                kind: "crisis".into(),
                reply,
                others,
                ..CareersClaireReply::default()
            });
        }
        match self.careers_claire_brain()?.as_str() {
            "device" => Err(CoreError::Rejected("use_device".into())),
            "own" => self.claire_own_turn(thread_id, text, lang),
            _ => self.claire_server_turn(thread_id, text, lang),
        }
    }

    fn claire_server_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<CareersClaireReply> {
        if thread_id.is_some_and(|t| t.starts_with(CLAIRE_LOCAL_PREFIX)) {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        let call = |body: &Value| -> Result<Value> {
            let mut session = self.fresh_session()?;
            let out = std::cell::RefCell::new(Value::Null);
            if let Some(code) = self.careers_send(&mut session, |t| {
                *out.borrow_mut() = self.remote.call_function(t, "candidate-ai", body)?;
                Ok(())
            })? {
                return Err(CoreError::Rejected(code));
            }
            let v = out.into_inner();
            Ok(v.get("data").cloned().unwrap_or(v))
        };
        // A new conversation is a new thread on the server.
        let thread = if let Some(t) = thread_id {
            t.to_owned()
        } else {
            let made = call(&json!({ "kind": "chat_thread_new" }))?;
            opt(&made["thread"], "id")
                .ok_or_else(|| CoreError::Server("claire_no_thread".into()))?
        };
        let server_thread = (thread != CLAIRE_DEFAULT_THREAD).then_some(thread.as_str());
        let v = call(
            &json!({ "kind": "chat", "message": text, "lang": lang, "threadId": server_thread }),
        )?;
        if let Some(code) = opt(&v, "code") {
            return Err(CoreError::Rejected(code));
        }
        let reply = s(&v, "reply").trim().to_owned();
        let is_crisis = v["crisis"].as_bool().unwrap_or(false);
        let now = now_rfc3339();
        let mut kept = self
            .db()
            .careers_get(Kind::Claire, &thread)?
            .unwrap_or_else(|| json!({ "id": thread, "messages": [] }));
        if let Some(list) = kept.get_mut("messages").and_then(Value::as_array_mut) {
            list.push(json!({ "role": "user", "content": text, "at": now }));
            list.push(json!({ "role": "assistant", "content": reply, "at": now }));
        }
        kept["updated_at"] = json!(now);
        self.claire_keep(Kind::Claire, &thread, &kept)?;
        Ok(CareersClaireReply {
            kind: if is_crisis { "crisis" } else { "reply" }.into(),
            thread_id: Some(thread),
            reply,
            others: v["others"].as_bool().unwrap_or(false),
            suggests: crate::careers::strings(&v["suggests"]),
            sources: v["sources"].as_array().map_or_else(Vec::new, |a| {
                a.iter().filter_map(|x| opt(x, "label")).collect()
            }),
        })
    }

    /// Builds a turn for a model on this device. The crisis rule runs first:
    /// a crisis turn is `crisis` with the fixed reply and no lines.
    ///
    /// # Errors
    /// `Rejected`: `empty_message`, `message_too_long`, `bad_language`,
    /// `thread_not_found`.
    pub fn careers_claire_local_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<CareersClaireTurn> {
        self.careers_product()?;
        lang_ok(lang)?;
        let text = checked(text)?;
        if thread_id.is_some_and(|t| !t.starts_with(CLAIRE_LOCAL_PREFIX)) {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        let history = self.claire_history(thread_id)?;
        if thread_id.is_some() && history.is_empty() {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        if let Some((others, reply)) = crisis(text, &history, lang) {
            return Ok(CareersClaireTurn {
                kind: "crisis".into(),
                others,
                crisis_reply: Some(reply),
                lines: Vec::new(),
            });
        }
        let mut system = if lang == "fr" {
            CLAIRE_LOCAL_PROMPT_FR
        } else {
            CLAIRE_LOCAL_PROMPT_EN
        }
        .to_owned();
        if self.careers_claire_shares_profile()?
            && let Some(p) = self.careers_profile()?
        {
            let mut facts = Vec::new();
            for (label, v) in [
                ("Headline", Some(p.headline.clone())),
                ("Current role", p.current_role.clone()),
                (
                    "Years of experience",
                    p.years_experience.map(|y| y.to_string()),
                ),
                ("Location", Some(p.location.clone())),
                ("Summary", Some(p.summary.clone())),
            ] {
                if let Some(v) = v.filter(|v| !v.trim().is_empty()) {
                    facts.push(format!("- {label}: {v}"));
                }
            }
            if !facts.is_empty() {
                system.push_str("\n\nWhat they shared from their profile:\n");
                system.push_str(&facts.join("\n"));
            }
        }
        let mut lines = vec![CareersChatLine {
            role: "system".into(),
            content: system,
        }];
        let skip = history.len().saturating_sub(HISTORY);
        for m in &history[skip..] {
            lines.push(CareersChatLine {
                role: m.role.clone(),
                content: m.content.clone(),
            });
        }
        lines.push(CareersChatLine {
            role: "user".into(),
            content: text.to_owned(),
        });
        Ok(CareersClaireTurn {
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
    /// `Rejected` `thread_not_found`; `Server` `local_empty`.
    pub fn careers_claire_local_answer(
        &self,
        thread_id: Option<&str>,
        text: &str,
        reply: &str,
    ) -> Result<CareersClaireReply> {
        self.careers_product()?;
        let text = checked(text)?;
        let reply: String = strip_thinking(reply).chars().take(REPLY_MAX).collect();
        let reply = reply.trim().to_owned();
        if reply.is_empty() {
            return Err(CoreError::Server("local_empty".into()));
        }
        let now = now_rfc3339();
        let (id, mut body) = if let Some(t) = thread_id {
            let body = self
                .db()
                .careers_get(Kind::ClaireLocal, t)?
                .filter(|_| t.starts_with(CLAIRE_LOCAL_PREFIX))
                .ok_or_else(|| CoreError::Rejected("thread_not_found".into()))?;
            (t.to_owned(), body)
        } else {
            let id = format!("{CLAIRE_LOCAL_PREFIX}{}", Uuid::new_v4());
            (id.clone(), json!({ "id": id, "messages": [] }))
        };
        if let Some(list) = body.get_mut("messages").and_then(Value::as_array_mut) {
            list.push(json!({ "role": "user", "content": text, "at": now }));
            list.push(json!({ "role": "assistant", "content": reply, "at": now }));
        }
        body["updated_at"] = json!(now);
        self.claire_keep(Kind::ClaireLocal, &id, &body)?;
        Ok(CareersClaireReply {
            kind: "reply".into(),
            thread_id: Some(id),
            reply,
            ..CareersClaireReply::default()
        })
    }

    /// Forgets one conversation kept on this device.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found` for one on the server.
    pub fn forget_careers_claire_thread(&self, thread_id: &str) -> Result<()> {
        if !thread_id.starts_with(CLAIRE_LOCAL_PREFIX) {
            return Err(CoreError::Rejected("thread_not_found".into()));
        }
        self.db().conn.execute(
            "DELETE FROM careers_records WHERE kind = ?1 AND id = ?2",
            rusqlite::params![Kind::ClaireLocal.code(), thread_id],
        )?;
        Ok(())
    }

    fn claire_own_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<CareersClaireReply> {
        let turn = self.careers_claire_local_turn(thread_id, text, lang)?;
        let model = self
            .careers_claire_own_model()?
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
            st => return Err(CoreError::Server(format!("own_http_{st}"))),
        }
        let body = resp.json_value();
        let reply = body["choices"][0]["message"]["content"]
            .as_str()
            .or_else(|| body["message"]["content"].as_str())
            .unwrap_or_default()
            .to_owned();
        self.careers_claire_local_answer(thread_id, text, &reply)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_fixed_replies_keep_the_same_resource_in_both_languages() {
        for r in [
            CLAIRE_CRISIS_REPLY_EN,
            CLAIRE_CRISIS_REPLY_FR,
            CLAIRE_CRISIS_OTHERS_EN,
            CLAIRE_CRISIS_OTHERS_FR,
        ] {
            assert!(r.contains("988"));
        }
        assert!(CLAIRE_CRISIS_OTHERS_FR.contains("911"));
    }

    #[test]
    fn a_crisis_reads_the_words_and_the_candidates_last_turns() {
        let earlier = vec![CareersClaireMessage {
            role: "user".into(),
            content: "I keep thinking about suicide".into(),
            at: None,
        }];
        assert!(crisis("yes", &earlier, "en").is_some());
        assert!(crisis("How do I answer a salary question?", &[], "en").is_none());
        let (others, reply) = crisis("I'm going to hurt someone", &[], "fr").unwrap();
        assert!(others && reply.contains("911"));
    }
}

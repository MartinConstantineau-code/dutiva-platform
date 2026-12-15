//! The rest of a candidate's Careers (ADR-0026): leaving with their data
//! (decision 10), the four AI tools on Dutiva's `candidate-ai` (decision 8),
//! and the job-search agent's settings and log (decision 9). The agent runs
//! on the server; from here the candidate configures it, reads what it
//! prepared, approves or skips a package, and asks for a search now.
//!
//! Everything the agent decides (what it found, the match, what it sends)
//! is the server's (rule 3): the device only reads it. Applying on the
//! candidate's behalf (`auto_submit`) is consent based (ADR-0034, amended
//! 2026-11-27): only after they agree to its words, never above the daily
//! limit they agreed to, and withdrawn as easily; the server's check holds
//! the same rule.

use serde_json::{Value, json};

use crate::careers::{
    CareersCoreRef, CareersSync, Kind, MAX_RESUME, bounded, invalid, opt, s, strings,
};
use crate::error::{CoreError, Result};
use crate::remote::Session;

pub use dutiva_types::careers::{CareersAgentScan, CareersToolResult};

/// A package the agent may hold (`candidate_external_applications`).
pub const AGENT_STATUSES: [&str; 8] = [
    "needs_review",
    "queued",
    "submitted",
    "manual_required",
    "unconfirmed",
    "skipped",
    "closed",
    "failed",
];
/// How freely the agent applies: `review` (each package waits for the
/// candidate) or `auto_submit` (sent on their behalf, only with their
/// consent: [`Core::careers_consent_auto_submit`]).
pub const AGENT_AUTONOMIES: [&str; 2] = ["review", "auto_submit"];
/// The consent wording's version the app shows: agreeing to another is
/// refused, so a change of words asks again.
pub const AUTO_SUBMIT_CONSENT_VERSION: &str = "2026-11-27";
/// The job boards the agent can watch.
pub const AGENT_BOARDS: [&str; 2] = ["greenhouse", "lever"];
/// The most the agent may send in a day (`daily_apply_cap`).
pub const MAX_DAILY_APPLY: u32 = 25;
/// The four AI tools, as `candidate-ai` names them.
pub const CAREERS_TOOLS: [&str; 4] = [
    "tailor-resume",
    "cover-letter",
    "match-score",
    "interview-prep",
];

/// Rows per export request: the server's usual ceiling, so a full page
/// means there may be more.
const EXPORT_PAGE: usize = 1000;

/// The agent's settings.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CareersAgentSettings {
    /// The agent watches the boards.
    pub enabled: bool,
    /// `review` (packages wait for the candidate) or `auto_submit` (sent on
    /// their behalf, only while their consent stands).
    pub autonomy: String,
    /// Words a role must match.
    pub keywords: Vec<String>,
    /// Places a role may be.
    pub locations: Vec<String>,
    /// Remote roles count.
    pub remote_ok: bool,
    /// The server's match score a posting must reach (0 to 100).
    pub min_match_score: u32,
    /// The boards watched, as `ats:slug` (`greenhouse:maple`).
    pub boards: Vec<String>,
    /// The most it sends in a day.
    pub daily_apply_cap: u32,
    /// When the candidate agreed to applications sent on their behalf
    /// (RFC 3339); none without consent. Read only: given and withdrawn
    /// through their own calls.
    pub auto_submit_consented_at: Option<String>,
    /// The daily limit they agreed to; `auto_submit` never runs above it.
    pub auto_submit_consented_cap: Option<u32>,
    /// Whether its change waits for the server, or was refused.
    pub sync: CareersSync,
}

impl Default for CareersAgentSettings {
    /// The web's defaults: off, review first.
    fn default() -> Self {
        Self {
            enabled: false,
            autonomy: "review".into(),
            keywords: Vec::new(),
            locations: Vec::new(),
            remote_ok: true,
            min_match_score: 70,
            boards: Vec::new(),
            daily_apply_cap: 5,
            auto_submit_consented_at: None,
            auto_submit_consented_cap: None,
            sync: CareersSync::default(),
        }
    }
}

/// One package the agent prepared.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CareersAgentApplication {
    /// The package's id.
    pub id: String,
    /// One of [`AGENT_STATUSES`].
    pub status: String,
    /// The employer.
    pub company: String,
    /// The role.
    pub title: String,
    /// Where.
    pub location: String,
    /// The posting.
    pub url: String,
    /// Where to apply by hand, if the board gives one.
    pub apply_url: Option<String>,
    /// `greenhouse` or `lever`.
    pub source: String,
    /// The résumé the agent tailored.
    pub tailored_resume: String,
    /// The cover letter it wrote.
    pub cover_letter: String,
    /// The server's match score.
    pub match_score: Option<u32>,
    /// `greenhouse_api` or `manual`, once sent.
    pub channel: Option<String>,
    /// When it was sent (RFC 3339).
    pub submitted_at: Option<String>,
    /// What went wrong, if it did.
    pub error: Option<String>,
    /// When it was prepared (RFC 3339).
    pub created_at: String,
    /// The candidate may approve or skip it now.
    pub awaiting: bool,
    /// Whether its change waits for the server, or was refused.
    pub sync: CareersSync,
}

/// A whole score from 0 to 100, from a JSON number (a fractional one
/// rounded, through its text so nothing is truncated by a cast).
fn whole(v: &Value) -> Option<u32> {
    v.as_i64()
        .or_else(|| v.as_f64().and_then(|f| format!("{f:.0}").parse().ok()))
        .and_then(|n: i64| u32::try_from(n.clamp(0, 100)).ok())
}

fn settings_of(v: &Value, sync: CareersSync) -> CareersAgentSettings {
    let d = CareersAgentSettings::default();
    CareersAgentSettings {
        enabled: v["enabled"].as_bool().unwrap_or(false),
        autonomy: opt(v, "autonomy")
            .filter(|a| AGENT_AUTONOMIES.contains(&a.as_str()))
            .unwrap_or(d.autonomy),
        keywords: strings(&v["keywords"]),
        locations: strings(&v["locations"]),
        remote_ok: v["remote_ok"].as_bool().unwrap_or(true),
        min_match_score: whole(&v["min_match_score"]).unwrap_or(d.min_match_score),
        boards: v["boards"].as_array().map_or_else(Vec::new, |b| {
            b.iter()
                .filter_map(|x| Some(format!("{}:{}", x["ats"].as_str()?, x["slug"].as_str()?)))
                .collect()
        }),
        daily_apply_cap: v["daily_apply_cap"]
            .as_u64()
            .and_then(|n| u32::try_from(n).ok())
            .unwrap_or(d.daily_apply_cap),
        auto_submit_consented_at: opt(v, "auto_submit_consented_at"),
        auto_submit_consented_cap: v["auto_submit_consented_cap"]
            .as_u64()
            .and_then(|n| u32::try_from(n).ok()),
        sync,
    }
}

fn package_of(v: &Value, sync: CareersSync) -> CareersAgentApplication {
    let job = &v["candidate_discovered_jobs"];
    let status = s(v, "status");
    CareersAgentApplication {
        id: s(v, "id"),
        awaiting: status == "needs_review",
        status,
        company: s(job, "company"),
        title: s(job, "title"),
        location: s(job, "location"),
        url: s(job, "url"),
        apply_url: opt(job, "apply_url"),
        source: s(job, "source"),
        tailored_resume: s(v, "tailored_resume"),
        cover_letter: s(v, "cover_letter"),
        match_score: whole(&v["match_score"]),
        channel: opt(v, "channel"),
        submitted_at: opt(v, "submitted_at"),
        error: opt(v, "error"),
        created_at: s(v, "created_at"),
        sync,
    }
}

/// The settings as the server takes them, or the rule they break.
///
/// # Errors
/// `InvalidCareers` (`bad_autonomy`, `bad_board`, `bad_number`,
/// `too_long`).
pub fn clean_agent_settings(a: &CareersAgentSettings) -> Result<Value> {
    if !AGENT_AUTONOMIES.contains(&a.autonomy.as_str()) {
        return Err(invalid("bad_autonomy"));
    }
    if a.min_match_score > 100 || a.daily_apply_cap == 0 || a.daily_apply_cap > MAX_DAILY_APPLY {
        return Err(invalid("bad_number"));
    }
    let words = |list: &[String]| -> Result<Vec<String>> {
        if list.len() > 20 {
            return Err(invalid("too_long"));
        }
        let mut out = Vec::new();
        for w in list {
            let w = bounded(w, 80)?;
            if !w.is_empty() && !out.contains(&w) {
                out.push(w);
            }
        }
        Ok(out)
    };
    if a.boards.len() > 20 {
        return Err(invalid("too_long"));
    }
    let mut boards = Vec::new();
    for b in &a.boards {
        let (ats, slug) = b
            .trim()
            .split_once(':')
            .ok_or_else(|| invalid("bad_board"))?;
        let slug = slug.trim().to_ascii_lowercase();
        let ok_slug = !slug.is_empty()
            && slug.len() <= 80
            && slug
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_');
        if !AGENT_BOARDS.contains(&ats.trim()) || !ok_slug {
            return Err(invalid("bad_board"));
        }
        boards.push(json!({ "ats": ats.trim(), "slug": slug }));
    }
    Ok(json!({
        "enabled": a.enabled,
        "autonomy": a.autonomy,
        "keywords": words(&a.keywords)?,
        "locations": words(&a.locations)?,
        "remote_ok": a.remote_ok,
        "min_match_score": a.min_match_score,
        "boards": boards,
        "daily_apply_cap": a.daily_apply_cap,
    }))
}

/// A tool's answer read into its result (the web's `parseModelResponse`
/// shapes, camelCase as `candidate-ai` sends them).
fn tool_result(tool: &str, v: &Value) -> CareersToolResult {
    let text = |k: &str| {
        v[k].as_str()
            .map(str::trim)
            .filter(|t| !t.is_empty())
            .map(str::to_owned)
    };
    CareersToolResult {
        tool: tool.to_owned(),
        text: text("tailoredResume").or_else(|| text("coverLetter")),
        score: whole(&v["score"]),
        suggestions: strings(&v["suggestions"]),
        questions: strings(&v["questions"]),
        talking_points: strings(&v["talkingPoints"]),
    }
}

fn export_page_rows(
    core: &CareersCoreRef<'_>,
    session: &mut Session,
    table: &str,
    filter: &str,
    order: &str,
) -> Result<Value> {
    let mut all = Vec::new();
    loop {
        let path = format!(
            "/rest/v1/{table}?select=*&{filter}{order}&limit={EXPORT_PAGE}&offset={}",
            all.len()
        );
        let page = core.careers_read(session, &path)?;
        let n = page.len();
        all.extend(page);
        if n < EXPORT_PAGE {
            return Ok(Value::Array(all));
        }
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl CareersCoreRef<'_> {
    fn careers_call(&self, name: &str, body: &Value) -> Result<Value> {
        let mut session = self.fresh_session()?;
        let out = std::cell::RefCell::new(Value::Null);
        if let Some(code) = self.careers_send(&mut session, |t| {
            *out.borrow_mut() = self.remote.call_function(t, name, body)?;
            Ok(())
        })? {
            return Err(CoreError::Rejected(code));
        }
        let v = out.into_inner();
        Ok(v.get("data").cloned().unwrap_or(v))
    }

    /// Everything the candidate has here, as one JSON file to keep: their
    /// profile and applications, the agent's settings, discoveries and
    /// packages, and Claire's server conversations — plus the conversations
    /// kept only on this device. Syncs first, then reads the server's own
    /// rows page by page, so the file is not limited to this device's
    /// offline cache.
    ///
    /// # Errors
    /// `InvalidCareers("not_careers")`; the online errors; a store failure.
    #[allow(clippy::too_many_lines)]
    pub(crate) fn careers_export(&self) -> Result<String> {
        self.careers_product()?;
        // Best effort, as the other products' copies: the file says when a
        // last change could not reach the server before the read.
        let synced = self.sync_all();
        let mut session = self.fresh_session()?;
        let user = session.user_id.clone();
        let singleton = |v: &Value| {
            v.as_array()
                .and_then(|a| a.first())
                .cloned()
                .unwrap_or(Value::Null)
        };

        let profiles = export_page_rows(
            self,
            &mut session,
            "candidate_profiles",
            &format!("user_id=eq.{user}"),
            "",
        )?;
        let profile = singleton(&profiles);
        let candidate = profile["id"].as_str().unwrap_or_default().to_owned();
        let mut owned = |table: &str| -> Result<Value> {
            if candidate.is_empty() {
                return Ok(json!([]));
            }
            export_page_rows(
                self,
                &mut session,
                table,
                &format!("candidate_id=eq.{candidate}"),
                "&order=id.asc",
            )
        };
        let applications = owned("candidate_applications")?;
        let discoveries = owned("candidate_discovered_jobs")?;
        let packages = owned("candidate_external_applications")?;
        let agent_settings = export_page_rows(
            self,
            &mut session,
            "candidate_agent_settings",
            &format!("user_id=eq.{user}"),
            "",
        )?;
        let claire_threads = export_page_rows(
            self,
            &mut session,
            "candidate_chat_threads",
            &format!("user_id=eq.{user}"),
            "&order=id.asc",
        )?;
        let claire_messages = export_page_rows(
            self,
            &mut session,
            "candidate_chat_messages",
            &format!("user_id=eq.{user}"),
            "&order=id.asc",
        )?;

        // Conversations that never leave this device are part of the copy,
        // separately named rather than mixed into the server's threads.
        let local_rows = |k: Kind| -> Result<Vec<Value>> {
            Ok(self
                .db()
                .careers_all(k)?
                .into_iter()
                .map(|(mut v, _)| {
                    if let Some(o) = v.as_object_mut() {
                        o.retain(|key, _| !key.starts_with('_'));
                    }
                    v
                })
                .collect())
        };
        let out = json!({
            "product": "Dutiva Careers",
            "sync": match &synced {
                Ok(report) if report.rejected == 0 => "complete".to_owned(),
                Ok(report) => format!("incomplete: {} change(s) refused", report.rejected),
                Err(e) => format!("incomplete: {e}"),
            },
            "exported_at": crate::api::now_rfc3339(),
            "profile": profile,
            "applications": applications,
            "agent_settings": singleton(&agent_settings),
            "agent_discovered_jobs": discoveries,
            "agent_applications": packages,
            "claire_threads": claire_threads,
            "claire_messages": claire_messages,
            "claire_conversations_on_this_device": local_rows(Kind::ClaireLocal)?,
            "pending_or_refused_changes_on_this_device": {
                "profile": local_rows(Kind::Profile)?
                    .into_iter()
                    .zip(self.db().careers_all(Kind::Profile)?)
                    .filter_map(|(row, (_, sync))| (sync.pending || sync.error.is_some()).then_some(row))
                    .collect::<Vec<_>>(),
                "applications": local_rows(Kind::Application)?
                    .into_iter()
                    .zip(self.db().careers_all(Kind::Application)?)
                    .filter_map(|(row, (_, sync))| (sync.pending || sync.error.is_some()).then_some(row))
                    .collect::<Vec<_>>(),
                "agent_settings": local_rows(Kind::AgentSettings)?
                    .into_iter()
                    .zip(self.db().careers_all(Kind::AgentSettings)?)
                    .filter_map(|(row, (_, sync))| (sync.pending || sync.error.is_some()).then_some(row))
                    .collect::<Vec<_>>(),
                "agent_applications": local_rows(Kind::AgentApplication)?
                    .into_iter()
                    .zip(self.db().careers_all(Kind::AgentApplication)?)
                    .filter_map(|(row, (_, sync))| (sync.pending || sync.error.is_some()).then_some(row))
                    .collect::<Vec<_>>(),
            },
        });
        Ok(serde_json::to_string_pretty(&out)?)
    }

    /// Deletes the candidate's own HR/Careers account (online,
    /// `delete-personal-account`): the candidate profile and applications,
    /// HR memberships and personal rows, the support identity and the auth
    /// user go; organization-owned records stay with their organizations.
    /// Then this device forgets everything, as signing out does. Refused
    /// while the person is the last active owner of an open HR organization.
    ///
    /// # Errors
    /// `InvalidCareers` (`last_owner`); `InvalidCareers("not_careers")`;
    /// `Offline`, `SignedOut`, `Rejected`; except for
    /// `Rejected("delete_incomplete")`, nothing here is forgotten. That
    /// code is post-commit: the account is already gone, server recovery
    /// owns the remaining storage, and this device is wiped before the
    /// error is returned.
    pub(crate) fn careers_delete_account(&self) -> Result<()> {
        self.careers_product()?;
        let operation = self.erasure_operation_id()?;
        let body = json!({ "operationId": operation });
        if let Err(e) = self.erasure_call(|t| {
            self.remote
                .call_function(t, "delete-personal-account", &body)
        }) {
            return match e {
                CoreError::Rejected(c) if c == "last_owner" => Err(invalid("last_owner")),
                CoreError::Rejected(c) if c == "delete_incomplete" => {
                    self.sign_out()?;
                    Err(CoreError::Rejected(c))
                }
                other => Err(other),
            };
        }
        self.sign_out()
    }

    /// Deletes the candidate's profile on the server (its applications go
    /// with it), then this device's copy of their Careers records. Their
    /// account stays, signed in; they can make a new profile. Online.
    ///
    /// # Errors
    /// `InvalidCareers("no_profile")`; `Offline`, `SignedOut`, `Rejected`.
    pub(crate) fn careers_delete_profile(&self) -> Result<()> {
        self.careers_product()?;
        let id = self
            .careers_profile()?
            .map(|p| p.id)
            .filter(|i| !i.is_empty())
            .ok_or_else(|| invalid("no_profile"))?;
        let id = uuid::Uuid::parse_str(&id).map_err(|_| invalid("no_profile"))?;
        let base_revision = self.careers_server_revision(Kind::Profile, &id.to_string())?;
        let mut session = self.fresh_session()?;
        let args = json!({
            "p_operation_id": uuid::Uuid::new_v4().to_string(),
            "p_table": Kind::Profile.table(),
            "p_row_id": id.to_string(),
            "p_base_revision": base_revision,
            "p_body": {},
            "p_deleted": true,
        });
        if let Err(code) = self.careers_rpc(&mut session, "candidate_row_sync_write", &args)? {
            return Err(CoreError::Rejected(code));
        }
        self.db().conn.execute(
            "DELETE FROM careers_records WHERE kind IN (?1, ?2, ?3)",
            rusqlite::params![
                Kind::Profile.code(),
                Kind::Application.code(),
                Kind::AgentApplication.code()
            ],
        )?;
        Ok(())
    }

    /// The agent's settings as last read (the web's defaults before the
    /// first save). Offline.
    ///
    /// # Errors
    /// As [`Core::careers_export`].
    pub(crate) fn careers_agent_settings(&self) -> Result<CareersAgentSettings> {
        self.careers_product()?;
        Ok(self
            .db()
            .careers_all(Kind::AgentSettings)?
            .into_iter()
            .next()
            .map_or_else(CareersAgentSettings::default, |(v, s)| settings_of(&v, s)))
    }

    /// Saves the agent's settings, queued.
    ///
    /// # Errors
    /// `SignedOut`; `InvalidCareers` (`bad_autonomy`, `bad_board`,
    /// `bad_number`, `too_long`).
    pub(crate) fn careers_save_agent_settings(
        &self,
        settings: &CareersAgentSettings,
    ) -> Result<()> {
        self.careers_product()?;
        let user = self.careers_user()?;
        let stored = self.careers_agent_settings()?;
        // Applying on their behalf only while their consent stands, and
        // never above the limit it named: raising it asks again.
        if settings.autonomy == "auto_submit"
            && !stored.auto_submit_consented_cap.is_some_and(|cap| {
                stored.auto_submit_consented_at.is_some() && settings.daily_apply_cap <= cap
            })
        {
            return Err(invalid("consent_needed"));
        }
        let mut row = clean_agent_settings(settings)?;
        row["user_id"] = json!(user);
        row["id"] = json!(user);
        row["updated_at"] = json!(crate::api::now_rfc3339());
        let version = self
            .db()
            .careers_all(Kind::AgentSettings)?
            .into_iter()
            .next()
            .and_then(|(v, _)| opt(&v, "auto_submit_consent_version"));
        row["auto_submit_consented_at"] = json!(stored.auto_submit_consented_at);
        row["auto_submit_consent_version"] = json!(version);
        row["auto_submit_consented_cap"] = json!(stored.auto_submit_consented_cap);
        if let Some(revision) = self.careers_server_revision(Kind::AgentSettings, &user)? {
            row["sync_revision"] = json!(revision);
        }
        self.db().careers_put(Kind::AgentSettings, &user, &row)
    }

    /// The candidate agrees, in the words of [`AUTO_SUBMIT_CONSENT_VERSION`],
    /// to applications sent on their behalf, up to `daily_cap` a day:
    /// `auto_submit` is turned on at that limit, with the consent kept
    /// (queued). Noted in the assistant's log.
    ///
    /// # Errors
    /// `SignedOut`; `InvalidCareers` (`bad_consent` for other words,
    /// `bad_number`).
    pub(crate) fn careers_consent_auto_submit(&self, version: &str, daily_cap: u32) -> Result<()> {
        self.careers_product()?;
        if version != AUTO_SUBMIT_CONSENT_VERSION {
            return Err(invalid("bad_consent"));
        }
        if daily_cap == 0 || daily_cap > MAX_DAILY_APPLY {
            return Err(invalid("bad_number"));
        }
        let user = self.careers_user()?;
        let s = CareersAgentSettings {
            autonomy: "auto_submit".into(),
            daily_apply_cap: daily_cap,
            ..self.careers_agent_settings()?
        };
        let mut row = clean_agent_settings(&s)?;
        let now = crate::api::now_rfc3339();
        row["user_id"] = json!(user);
        row["id"] = json!(user);
        row["updated_at"] = json!(now);
        row["auto_submit_consented_at"] = json!(now);
        row["auto_submit_consent_version"] = json!(version);
        row["auto_submit_consented_cap"] = json!(daily_cap);
        if let Some(revision) = self.careers_server_revision(Kind::AgentSettings, &user)? {
            row["sync_revision"] = json!(revision);
        }
        self.db().careers_put(Kind::AgentSettings, &user, &row)?;
        #[cfg(feature = "agent")]
        self.agent_note(
            "send",
            CAREERS_AUTO_SUBMIT_CONSENTED,
            &format!("careers.consent:{now}"),
            &[daily_cap.to_string()],
        )?;
        Ok(())
    }

    /// Withdraws that consent: back to `review`, the consent cleared
    /// (queued). Noted in the log. Nothing to do without one.
    ///
    /// # Errors
    /// `SignedOut`.
    pub(crate) fn careers_withdraw_auto_submit(&self) -> Result<()> {
        self.careers_product()?;
        let user = self.careers_user()?;
        let s = self.careers_agent_settings()?;
        if s.auto_submit_consented_at.is_none() && s.autonomy != "auto_submit" {
            return Ok(());
        }
        let mut row = clean_agent_settings(&CareersAgentSettings {
            autonomy: "review".into(),
            ..s
        })?;
        let now = crate::api::now_rfc3339();
        row["user_id"] = json!(user);
        row["id"] = json!(user);
        row["updated_at"] = json!(now);
        row["auto_submit_consented_at"] = Value::Null;
        row["auto_submit_consent_version"] = Value::Null;
        row["auto_submit_consented_cap"] = Value::Null;
        if let Some(revision) = self.careers_server_revision(Kind::AgentSettings, &user)? {
            row["sync_revision"] = json!(revision);
        }
        self.db().careers_put(Kind::AgentSettings, &user, &row)?;
        #[cfg(feature = "agent")]
        self.agent_note(
            "send",
            CAREERS_AUTO_SUBMIT_WITHDRAWN,
            &format!("careers.withdraw:{now}"),
            &[],
        )?;
        Ok(())
    }

    /// The packages the agent prepared, newest first, as last read.
    ///
    /// # Errors
    /// As [`Core::careers_export`].
    pub(crate) fn careers_agent_applications(&self) -> Result<Vec<CareersAgentApplication>> {
        self.careers_product()?;
        let mut out: Vec<CareersAgentApplication> = self
            .db()
            .careers_all(Kind::AgentApplication)?
            .into_iter()
            .map(|(v, s)| package_of(&v, s))
            .collect();
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at).then(a.id.cmp(&b.id)));
        Ok(out)
    }

    /// Skips a package still waiting, or closes one whose external send outcome is
    /// uncertain, queued.
    ///
    /// # Errors
    /// `InvalidCareers` (`not_found`, `application_closed`).
    pub(crate) fn careers_agent_skip(&self, id: &str) -> Result<()> {
        self.careers_product()?;
        let mut body = self
            .db()
            .careers_get(Kind::AgentApplication, id)?
            .ok_or_else(|| invalid("not_found"))?;
        let current = s(&body, "status");
        if !matches!(current.as_str(), "needs_review" | "unconfirmed") {
            return Err(invalid("application_closed"));
        }
        body["status"] = json!(if current == "unconfirmed" {
            "closed"
        } else {
            "skipped"
        });
        self.db().careers_put(Kind::AgentApplication, id, &body)
    }

    /// Asks the agent to search the candidate's boards now (online); then
    /// a sync reads what it prepared.
    ///
    /// # Errors
    /// `Offline`, `SignedOut`, `Rejected` (the server's codes).
    pub(crate) fn careers_agent_scan(&self) -> Result<CareersAgentScan> {
        self.careers_product()?;
        let v = self.careers_call("candidate-job-agent", &json!({ "action": "scan" }))?;
        let n = |k: &str| {
            v[k].as_u64()
                .and_then(|x| u32::try_from(x).ok())
                .unwrap_or(0)
        };
        Ok(CareersAgentScan {
            discovered: n("discovered"),
            scored: n("scored"),
            prepared: n("prepared"),
            submitted: n("submitted"),
            errors: n("errors"),
        })
    }

    /// Approves a package waiting for review: the server sends it, or
    /// marks it for applying by hand (online). Its new status.
    ///
    /// # Errors
    /// `InvalidCareers` (`not_found`, `application_closed`); `Offline`,
    /// `SignedOut`, `Rejected`.
    pub(crate) fn careers_agent_submit(&self, id: &str) -> Result<String> {
        self.careers_product()?;
        let mut body = self
            .db()
            .careers_get(Kind::AgentApplication, id)?
            .ok_or_else(|| invalid("not_found"))?;
        if s(&body, "status") != "needs_review" {
            return Err(invalid("application_closed"));
        }
        let v = self.careers_call(
            "candidate-job-agent",
            &json!({ "action": "submit", "application_id": id }),
        )?;
        let status = opt(&v, "status").unwrap_or_else(|| "queued".into());
        body["status"] = json!(status);
        if let Some(c) = opt(&v, "channel") {
            body["channel"] = json!(c);
        }
        // As the server holds it now: nothing queued.
        self.db().conn.execute(
            "UPDATE careers_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
            rusqlite::params![Kind::AgentApplication.code(), id, body.to_string()],
        )?;
        Ok(status)
    }

    /// Runs one of the four tools on Dutiva's `candidate-ai` (online), over
    /// the candidate's résumé (`resume`, or the profile's when empty) and a
    /// role: its title, description and requirements, from a posting or
    /// pasted. The tools never invent experience (the server's prompts);
    /// the result is a draft for the candidate to read and change.
    ///
    /// # Errors
    /// `InvalidCareers` (`unknown_tool`, `blank_resume`, `blank_job`, `too_long`);
    /// `Rejected` (`daily_limit`, the server's codes), `Offline`,
    /// `SignedOut`.
    pub(crate) fn careers_tool(
        &self,
        tool: &str,
        job_title: &str,
        job_description: &str,
        requirements: &[String],
        resume: &str,
        lang: &str,
    ) -> Result<CareersToolResult> {
        self.careers_product()?;
        if !CAREERS_TOOLS.contains(&tool) {
            return Err(invalid("unknown_tool"));
        }
        let profile = self.careers_profile()?.unwrap_or_default();
        let resume = if resume.trim().is_empty() {
            profile.resume_text.clone()
        } else {
            bounded(resume, MAX_RESUME)?
        };
        if resume.trim().is_empty() {
            return Err(invalid("blank_resume"));
        }
        let title = bounded(job_title, 200)?;
        let description = bounded(job_description, 20_000)?;
        if title.trim().is_empty() || description.trim().is_empty() {
            return Err(invalid("blank_job"));
        }
        let requirements: Vec<String> = requirements
            .iter()
            .map(|r| bounded(r, 500))
            .collect::<Result<Vec<_>>>()?
            .into_iter()
            .filter(|r| !r.is_empty())
            .take(40)
            .collect();
        let mut payload = json!({
            "resumeText": resume,
            "jobTitle": title,
            "jobDescription": description,
            "requirements": requirements,
            "language": if lang == "fr" { "fr" } else { "en" },
        });
        if tool == "cover-letter" {
            payload["candidateName"] = json!(profile.name);
        }
        let v = self.careers_call(
            "candidate-ai",
            &json!({ "feature": tool, "payload": payload }),
        )?;
        if let Some(code) = v["code"].as_str() {
            return Err(CoreError::Rejected(code.to_owned()));
        }
        Ok(tool_result(tool, &v))
    }
}

// ── Claire's suggestions (ADR-0034) ──────────────────────────────────

/// Careers: send a package the agent prepared (the candidate's tap).
pub const CAREERS_SEND_PACKAGE: &str = "careers.send_package";
/// Careers: the log's note that the candidate agreed to applications sent
/// on their behalf (its argument: the daily limit agreed to).
pub const CAREERS_AUTO_SUBMIT_CONSENTED: &str = "careers.auto_submit_consented";
/// Careers: the log's note that they withdrew it.
pub const CAREERS_AUTO_SUBMIT_WITHDRAWN: &str = "careers.auto_submit_withdrawn";

#[cfg(feature = "agent")]
#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl CareersCoreRef<'_> {
    /// Claire's proposals: each package the server's agent prepared that
    /// waits for the candidate, as one suggestion (`send`, so never alone).
    /// Approving sends it (online); declining skips it.
    pub(crate) fn careers_agent_candidates(&self) -> Result<Vec<crate::agent::Candidate>> {
        if self.careers_user().is_err() {
            return Ok(Vec::new());
        }
        Ok(self
            .careers_agent_applications()?
            .into_iter()
            .filter(|a| a.awaiting)
            .map(|a| crate::agent::Candidate {
                kind: "send",
                action: CAREERS_SEND_PACKAGE,
                dedupe: format!("careers.package:{}", a.id),
                subject: vec![a.id.clone()],
                args: vec![
                    a.title.clone(),
                    a.company.clone(),
                    a.match_score.map_or_else(String::new, |s| s.to_string()),
                ],
                payload: json!({ "package": a.id }),
                sources: vec![a.id],
            })
            .collect())
    }

    pub(crate) fn careers_agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        match action {
            CAREERS_SEND_PACKAGE => {
                let status =
                    self.careers_agent_submit(payload["package"].as_str().unwrap_or_default())?;
                Ok(json!({ "status": status }))
            }
            _ => Err(crate::error::CoreError::Rejected("unknown_action".into())),
        }
    }

    pub(crate) fn careers_agent_declined(&self, action: &str, payload: &Value) -> Result<()> {
        if action == CAREERS_SEND_PACKAGE {
            let id = payload["package"].as_str().unwrap_or_default();
            if self
                .careers_agent_applications()?
                .iter()
                .any(|a| a.id == id && a.awaiting)
            {
                self.careers_agent_skip(id)?;
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_agent_takes_only_its_own_words_and_bounds() {
        let ok = CareersAgentSettings {
            boards: vec!["greenhouse:Maple-Bakery".into()],
            keywords: vec!["baker".into(), "baker".into(), " ".into()],
            ..CareersAgentSettings::default()
        };
        let row = clean_agent_settings(&ok).unwrap();
        assert_eq!(
            row["boards"],
            json!([{"ats": "greenhouse", "slug": "maple-bakery"}])
        );
        assert_eq!(row["keywords"], json!(["baker"]));
        let bad = |f: &dyn Fn(&mut CareersAgentSettings), code: &str| {
            let mut a = ok.clone();
            f(&mut a);
            assert!(
                matches!(clean_agent_settings(&a), Err(CoreError::InvalidCareers(c)) if c == code)
            );
        };
        bad(&|a| a.autonomy = "yolo".into(), "bad_autonomy");
        bad(&|a| a.boards = vec!["workday:maple".into()], "bad_board");
        bad(&|a| a.boards = vec!["lever:../x".into()], "bad_board");
        bad(&|a| a.daily_apply_cap = 0, "bad_number");
        bad(&|a| a.min_match_score = 101, "bad_number");
    }

    #[test]
    fn a_package_and_a_tool_read_as_the_server_sends_them() {
        let p = package_of(
            &json!({"id": "x", "status": "needs_review", "match_score": 81.6,
                    "candidate_discovered_jobs": {"company": "Maple", "title": "Baker",
                    "url": "https://boards.greenhouse.io/maple/jobs/1", "source": "greenhouse"}}),
            CareersSync::default(),
        );
        assert!(p.awaiting && p.match_score == Some(82) && p.company == "Maple");
        let t = tool_result(
            "interview-prep",
            &json!({"questions": ["Why sourdough?"], "talkingPoints": ["Ten years"]}),
        );
        assert_eq!(
            (t.questions.len(), t.talking_points.len(), t.text),
            (1, 1, None)
        );
        let c = tool_result("cover-letter", &json!({"coverLetter": "Dear Maple"}));
        assert_eq!(c.text.as_deref(), Some("Dear Maple"));
    }
}

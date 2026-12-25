//! Careers' product surface (ADR-0031): the candidate's records, board,
//! job-search agent, Claire, and the shared account/sync/assistant services.
//! It adapts the owned `dutiva_core::CareersCore`; no rule lives here.

use crate::api::core::{AgentProposal, AgentRun, AgentSettings, Failure, FailureKind, SyncResult};
use flutter_rust_bridge::frb;
use std::path::Path;

/// The candidate's profile, with their résumé as text.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct CareersProfile {
    /// The profile's id (empty before the first save).
    pub id: String,
    /// Their name.
    pub name: String,
    /// The email employers reach them at.
    pub email: String,
    /// A phone number.
    pub phone: Option<String>,
    /// Where they are.
    pub location: String,
    /// A line under their name.
    pub headline: String,
    /// A few sentences about them.
    pub summary: String,
    /// Their résumé, as text.
    pub resume_text: String,
    /// A cover letter they reuse.
    pub cover_letter: Option<String>,
    /// Their `LinkedIn` address.
    pub linkedin: Option<String>,
    /// Their own site.
    pub website: Option<String>,
    /// Their current role.
    pub current_role: Option<String>,
    /// Years of experience, 0 to 60.
    pub years_experience: Option<u32>,
    /// `authorized`, `needs_sponsorship` or `unknown`.
    pub work_authorization: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "careers")]
pub(crate) fn careers_profile_out(x: dutiva_core::careers::CareersProfile) -> CareersProfile {
    CareersProfile {
        id: x.id,
        name: x.name,
        email: x.email,
        phone: x.phone,
        location: x.location,
        headline: x.headline,
        summary: x.summary,
        resume_text: x.resume_text,
        cover_letter: x.cover_letter,
        linkedin: x.linkedin,
        website: x.website,
        current_role: x.current_role,
        years_experience: x.years_experience,
        work_authorization: x.work_authorization,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}

#[cfg(feature = "careers")]
pub(crate) fn careers_profile_in(x: CareersProfile) -> dutiva_core::careers::CareersProfile {
    dutiva_core::careers::CareersProfile {
        id: x.id,
        name: x.name,
        email: x.email,
        phone: x.phone,
        location: x.location,
        headline: x.headline,
        summary: x.summary,
        resume_text: x.resume_text,
        cover_letter: x.cover_letter,
        linkedin: x.linkedin,
        website: x.website,
        current_role: x.current_role,
        years_experience: x.years_experience,
        work_authorization: x.work_authorization,
        sync: dutiva_core::careers::CareersSync::default(),
    }
}

/// One of the candidate's applications.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersApplication {
    /// The application's id.
    pub id: String,
    /// The posting it answers.
    pub posting_id: String,
    /// The posting's title, if still on the board.
    pub posting_title: Option<String>,
    /// The employer, if the posting is still on the board.
    pub organization_name: Option<String>,
    /// Its status.
    pub status: String,
    /// When it was sent (RFC 3339; empty until the server has it).
    pub applied_at: String,
    /// The cover letter sent with it.
    pub cover_letter: Option<String>,
    /// The résumé as sent.
    pub resume: String,
    /// The candidate may withdraw it now.
    pub may_withdraw: bool,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "careers")]
pub(crate) fn careers_application_out(
    x: dutiva_core::careers::CareersApplication,
) -> CareersApplication {
    CareersApplication {
        id: x.id,
        posting_id: x.posting_id,
        posting_title: x.posting_title,
        organization_name: x.organization_name,
        status: x.status,
        applied_at: x.applied_at,
        cover_letter: x.cover_letter,
        resume: x.resume,
        may_withdraw: x.may_withdraw,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}

/// The job-search agent's settings.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersAgentSettings {
    /// The agent watches the boards.
    pub enabled: bool,
    /// `review` or `auto_submit` (only while the candidate's consent
    /// stands).
    pub autonomy: String,
    /// Words a role must match.
    pub keywords: Vec<String>,
    /// Places a role may be.
    pub locations: Vec<String>,
    /// Remote roles count.
    pub remote_ok: bool,
    /// The server's match score a posting must reach.
    pub min_match_score: u32,
    /// The boards watched, as `ats:slug`.
    pub boards: Vec<String>,
    /// The most it sends in a day.
    pub daily_apply_cap: u32,
    /// When the candidate agreed to applications sent on their behalf;
    /// none without consent. Read only.
    pub auto_submit_consented_at: Option<String>,
    /// The daily limit they agreed to. Read only.
    pub auto_submit_consented_cap: Option<u32>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "careers")]
pub(crate) fn careers_agent_out(
    x: dutiva_core::careers_more::CareersAgentSettings,
) -> CareersAgentSettings {
    CareersAgentSettings {
        enabled: x.enabled,
        autonomy: x.autonomy,
        keywords: x.keywords,
        locations: x.locations,
        remote_ok: x.remote_ok,
        min_match_score: x.min_match_score,
        boards: x.boards,
        daily_apply_cap: x.daily_apply_cap,
        auto_submit_consented_at: x.auto_submit_consented_at,
        auto_submit_consented_cap: x.auto_submit_consented_cap,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}

#[cfg(feature = "careers")]
pub(crate) fn careers_agent_in(
    x: CareersAgentSettings,
) -> dutiva_core::careers_more::CareersAgentSettings {
    dutiva_core::careers_more::CareersAgentSettings {
        enabled: x.enabled,
        autonomy: x.autonomy,
        keywords: x.keywords,
        locations: x.locations,
        remote_ok: x.remote_ok,
        min_match_score: x.min_match_score,
        boards: x.boards,
        daily_apply_cap: x.daily_apply_cap,
        auto_submit_consented_at: x.auto_submit_consented_at,
        auto_submit_consented_cap: x.auto_submit_consented_cap,
        sync: dutiva_core::careers::CareersSync::default(),
    }
}

/// One package the agent prepared.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersAgentApplication {
    /// The package's id.
    pub id: String,
    /// Its status.
    pub status: String,
    /// The employer.
    pub company: String,
    /// The role.
    pub title: String,
    /// Where.
    pub location: String,
    /// The posting.
    pub url: String,
    /// Where to apply by hand.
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
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "careers")]
pub(crate) fn careers_package_out(
    x: dutiva_core::careers_more::CareersAgentApplication,
) -> CareersAgentApplication {
    CareersAgentApplication {
        id: x.id,
        status: x.status,
        company: x.company,
        title: x.title,
        location: x.location,
        url: x.url,
        apply_url: x.apply_url,
        source: x.source,
        tailored_resume: x.tailored_resume,
        cover_letter: x.cover_letter,
        match_score: x.match_score,
        channel: x.channel,
        submitted_at: x.submitted_at,
        error: x.error,
        created_at: x.created_at,
        awaiting: x.awaiting,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}

pub use dutiva_types::careers::{
    CareersAgentScan, CareersBoardFilter, CareersChatLine, CareersClaireMessage,
    CareersClaireReply, CareersClaireSource, CareersClaireThread, CareersClaireTurn, CareersFacets,
    CareersOwnModel, CareersPosting, CareersResumeFields, CareersToolResult,
};

// flutter_rust_bridge's mirrors compile-check these shared Careers records
// and let the monolithic surface pass the core's own types.

/// What the board shows: every field empty or zero shows everything.
#[frb(mirror(CareersBoardFilter))]
pub struct _CareersBoardFilter {
    /// Words to look for in the title, team, place, employer and type.
    pub query: String,
    /// One location, exactly.
    pub location: String,
    /// `remote`, `hybrid` or `onsite`.
    pub workplace: String,
    /// One employer, exactly.
    pub employer: String,
    /// One team, exactly.
    pub department: String,
    /// A yearly salary the posting must reach (one of `SALARY_BANDS`).
    pub salary_min: u32,
    /// `newest` (the default) or `relevance` (with words to rank by).
    pub sort: String,
}

/// The choices the board's filters offer, from what is on it.
#[frb(mirror(CareersFacets))]
pub struct _CareersFacets {
    /// The locations, sorted.
    pub locations: Vec<String>,
    /// The employers, sorted.
    pub employers: Vec<String>,
    /// The teams, sorted.
    pub departments: Vec<String>,
    /// `remote`, `hybrid`, `onsite`, those present, in that order.
    pub workplaces: Vec<String>,
    /// The salary floors at least one posting reaches.
    pub salary_bands: Vec<u32>,
}

/// One posting on the public board (`public_job_postings`: active ones,
/// with their organization's name).
#[frb(mirror(CareersPosting))]
pub struct _CareersPosting {
    /// The posting's id.
    pub id: String,
    /// Its address on the web board.
    pub slug: String,
    /// The employer.
    pub organization_name: String,
    /// The role.
    pub title: String,
    /// The team.
    pub department: String,
    /// Where.
    pub location: String,
    /// As the employer wrote it ("Full-time", "Temps partiel").
    pub employment: String,
    /// The role, in the employer's words.
    pub description: String,
    /// What it asks for.
    pub requirements: Vec<String>,
    /// What the role does.
    pub responsibilities: Vec<String>,
    /// What it offers.
    pub benefits: Vec<String>,
    /// The salary's floor, as decimal text, if published.
    pub salary_min: Option<String>,
    /// The salary's ceiling, as decimal text, if published.
    pub salary_max: Option<String>,
    /// `year` or `hour`.
    pub salary_period: String,
    /// A word from the employer.
    pub employer_blurb: Option<String>,
    /// When it was posted (RFC 3339).
    pub posted: Option<String>,
    /// When applications close (RFC 3339), if they do.
    pub closing: Option<String>,
    /// `remote`, `hybrid` or `onsite`, read from its location and type.
    pub workplace: String,
}

/// What a search found and did.
#[frb(mirror(CareersAgentScan))]
pub struct _CareersAgentScan {
    /// Postings found.
    pub discovered: u32,
    /// Postings scored.
    pub scored: u32,
    /// Packages prepared.
    pub prepared: u32,
    /// Packages sent.
    pub submitted: u32,
    /// Boards or postings that failed.
    pub errors: u32,
}

/// What one of the four tools gave back; the fields its tool fills.
#[frb(mirror(CareersToolResult))]
pub struct _CareersToolResult {
    /// `tailor-resume`, `cover-letter`, `match-score` or `interview-prep`.
    pub tool: String,
    /// The tailored résumé or the cover letter.
    pub text: Option<String>,
    /// The match score (0 to 100).
    pub score: Option<u32>,
    /// What to change to match better.
    pub suggestions: Vec<String>,
    /// Questions to prepare for.
    pub questions: Vec<String>,
    /// Points to make.
    pub talking_points: Vec<String>,
}

/// One line of a turn for a device model.
#[frb(mirror(CareersChatLine))]
pub struct _CareersChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// One message in a conversation.
#[frb(mirror(CareersClaireMessage))]
pub struct _CareersClaireMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
}

/// One source Claire's answer named.
#[frb(mirror(CareersClaireSource))]
pub struct _CareersClaireSource {
    /// What it is, in plain words.
    pub label: String,
    /// Where it opens, when there is a link.
    pub url: Option<String>,
}

/// What a send gave back.
#[frb(mirror(CareersClaireReply))]
pub struct _CareersClaireReply {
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
    /// Where her answer came from, with its link when there is one.
    pub sources: Vec<CareersClaireSource>,
}

/// One conversation with Claire.
#[frb(mirror(CareersClaireThread))]
pub struct _CareersClaireThread {
    /// Its id (`local-…` on this device; `default` the server's first).
    pub id: String,
    /// Its title, or its first words.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only.
    pub local: bool,
}

/// A turn built for a model on this device.
#[frb(mirror(CareersClaireTurn))]
pub struct _CareersClaireTurn {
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

/// The candidate's own model, as kept (the key never leaves the vault
/// through this view).
#[frb(mirror(CareersOwnModel))]
pub struct _CareersOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// A key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what they type goes to it, under its terms.
    pub cloud: bool,
}

/// What a résumé says, as far as the rules can tell; `None` where they
/// cannot.
#[frb(mirror(CareersResumeFields))]
pub struct _CareersResumeFields {
    /// The résumé's words, cut to the profile's limit.
    pub text: String,
    /// The name at the top.
    pub name: Option<String>,
    /// An email address.
    pub email: Option<String>,
    /// A phone number.
    pub phone: Option<String>,
    /// A `LinkedIn` address.
    pub linkedin: Option<String>,
    /// Another web address.
    pub website: Option<String>,
    /// "City, ON" or "City, Canada" near the top.
    pub location: Option<String>,
    /// The line under the name.
    pub headline: Option<String>,
    /// The summary section.
    pub summary: Option<String>,
    /// The current role.
    pub current_role: Option<String>,
    /// "10+ years of experience".
    pub years_experience: Option<u32>,
}

/// The Careers product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct CareersCore(dutiva_core::CareersCore);

impl CareersCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        dutiva_core::CareersCore::restore_vault_snapshot(Path::new(&db_path), &bytes)
            .map_err(Into::into)
    }

    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
    }

    /// How many changes the vault has taken since it opened.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    /// Starts a sign-in code for the candidate's email.
    pub fn request_code(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.request_code(&email)?)
    }

    /// Verifies the emailed sign-in code.
    pub fn verify_code(&self, email: String, code: String) -> Result<(), Failure> {
        Ok(self.0.verify_code(&email, &code)?)
    }

    /// Accepts the emailed sign-in link's landing URL.
    pub fn accept_link(&self, url: String) -> Result<(), Failure> {
        Ok(self.0.accept_link(&url)?)
    }

    /// The signed-in email, if there is one.
    pub fn signed_in_email(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.signed_in_email()?)
    }

    /// Signs out and wipes this product's copy.
    pub fn sign_out(&self) -> Result<(), Failure> {
        Ok(self.0.sign_out()?)
    }

    /// Sends queued changes and reads the candidate's records again.
    pub fn sync(&self) -> Result<SyncResult, Failure> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }

    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets how far the assistant may go.
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses or resumes the assistant.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// Runs the assistant's due sweep.
    pub fn agent_run(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now because the person asked.
    pub fn agent_ask(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_ask()?)
    }
    /// Proposals waiting for the person.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_proposals()?)
    }
    /// The assistant's recent log.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Approves a proposal.
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a proposal.
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Undoes a settled proposal where Careers can.
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Brings a proposal back later.
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// Mutes the kind of act a proposal belongs to.
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Unmutes one kind of act.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// Sets the assistant's weekly review day, or clears it.
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_weekly(day)?)
    }

    /// file and key of its own, never the HR app's.
    pub fn open_careers(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Self, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::CareersCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(Self)
            .map_err(Into::into)
    }
    /// The candidate's profile (offline); none before they make one.
    pub fn careers_profile(&self) -> Result<Option<CareersProfile>, Failure> {
        Ok(self.0.careers_profile()?.map(careers_profile_out))
    }
    /// Saves the candidate's profile, queued; its id.
    pub fn careers_save_profile(&self, profile: CareersProfile) -> Result<String, Failure> {
        Ok(self.0.careers_save_profile(careers_profile_in(profile))?)
    }
    /// The board for a filter, open on `today` (`YYYY-MM-DD`), offline.
    pub fn careers_board(
        &self,
        filter: CareersBoardFilter,
        today: String,
    ) -> Result<Vec<CareersPosting>, Failure> {
        Ok(self.0.careers_board(&filter, &today)?)
    }
    /// The board's filter choices, from the postings open on `today`.
    pub fn careers_board_facets(&self, today: String) -> Result<CareersFacets, Failure> {
        Ok(self.0.careers_board_facets(&today)?)
    }
    /// One posting as last read; none once it has left the board.
    pub fn careers_posting(&self, id: String) -> Result<Option<CareersPosting>, Failure> {
        Ok(self.0.careers_posting(&id)?)
    }
    /// The candidate's applications, newest first (offline).
    pub fn careers_applications(&self) -> Result<Vec<CareersApplication>, Failure> {
        Ok(self
            .0
            .careers_applications()?
            .into_iter()
            .map(careers_application_out)
            .collect())
    }
    /// sends the profile's. The application's id.
    pub fn careers_apply(
        &self,
        posting_id: String,
        cover_letter: Option<String>,
        resume: String,
        today: String,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .careers_apply(&posting_id, cover_letter, &resume, &today)?)
    }
    /// Everything the candidate has here, as one JSON file (offline).
    pub fn careers_export(&self) -> Result<String, Failure> {
        Ok(self.0.careers_export()?)
    }
    /// Deletes the candidate's profile and its applications (online).
    pub fn careers_delete_profile(&self) -> Result<(), Failure> {
        Ok(self.0.careers_delete_profile()?)
    }
    /// Deletes the candidate's own HR/Careers account (online), then wipes
    /// this device. Organization-owned records stay with their organizations.
    pub fn careers_delete_account(&self) -> Result<(), Failure> {
        Ok(self.0.careers_delete_account()?)
    }
    /// The job-search agent's settings, as last read.
    pub fn careers_agent_settings(&self) -> Result<CareersAgentSettings, Failure> {
        Ok(careers_agent_out(self.0.careers_agent_settings()?))
    }
    /// Saves the agent's settings, queued.
    pub fn careers_save_agent_settings(
        &self,
        settings: CareersAgentSettings,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .careers_save_agent_settings(&careers_agent_in(settings))?)
    }
    /// applications sent on their behalf, up to `daily_cap` a day.
    pub fn careers_consent_auto_submit(
        &self,
        version: String,
        daily_cap: u32,
    ) -> Result<(), Failure> {
        Ok(self.0.careers_consent_auto_submit(&version, daily_cap)?)
    }
    /// Withdraws that consent: back to review.
    pub fn careers_withdraw_auto_submit(&self) -> Result<(), Failure> {
        Ok(self.0.careers_withdraw_auto_submit()?)
    }
    /// The packages the agent prepared, newest first.
    pub fn careers_agent_applications(&self) -> Result<Vec<CareersAgentApplication>, Failure> {
        Ok(self
            .0
            .careers_agent_applications()?
            .into_iter()
            .map(careers_package_out)
            .collect())
    }
    /// Skips a package still waiting, queued.
    pub fn careers_agent_skip(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.careers_agent_skip(&id)?)
    }
    /// Asks the agent to search now (online).
    pub fn careers_agent_scan(&self) -> Result<CareersAgentScan, Failure> {
        Ok(self.0.careers_agent_scan()?)
    }
    /// Approves a package waiting for review (online); its new status.
    pub fn careers_agent_submit(&self, id: String) -> Result<String, Failure> {
        Ok(self.0.careers_agent_submit(&id)?)
    }
    /// One of the four tools on Dutiva's server (online).
    pub fn careers_tool(
        &self,
        tool: String,
        job_title: String,
        job_description: String,
        requirements: Vec<String>,
        resume: String,
        lang: String,
    ) -> Result<CareersToolResult, Failure> {
        Ok(self.0.careers_tool(
            &tool,
            &job_title,
            &job_description,
            &requirements,
            &resume,
            &lang,
        )?)
    }
    /// Where Claire thinks: `dutiva`, `device` or `own`.
    pub fn careers_claire_brain(&self) -> Result<String, Failure> {
        Ok(self.0.careers_claire_brain()?)
    }
    /// Chooses where Claire thinks.
    pub fn set_careers_claire_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_careers_claire_brain(&brain)?)
    }
    /// Whether a local model may read the candidate's profile.
    pub fn careers_claire_shares_profile(&self) -> Result<bool, Failure> {
        Ok(self.0.careers_claire_shares_profile()?)
    }
    /// Turns sharing the profile with a local model on or off.
    pub fn set_careers_claire_shares_profile(&self, on: bool) -> Result<(), Failure> {
        Ok(self.0.set_careers_claire_shares_profile(on)?)
    }
    /// The candidate's own model, if one is kept.
    pub fn careers_claire_own_model(&self) -> Result<Option<CareersOwnModel>, Failure> {
        Ok(self.0.careers_claire_own_model()?)
    }
    /// Keeps the candidate's own model and, if given, their key.
    pub fn set_careers_claire_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_careers_claire_own_model(&url, &model, key)?)
    }
    /// Forgets the candidate's own model and its key.
    pub fn clear_careers_claire_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_careers_claire_own_model()?)
    }
    /// The models an address serves.
    pub fn careers_claire_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.careers_claire_own_probe(&url, key)?)
    }
    /// Claire's conversations, newest first.
    pub fn careers_claire_threads(&self) -> Result<Vec<CareersClaireThread>, Failure> {
        Ok(self.0.careers_claire_threads()?)
    }
    /// One conversation's messages, oldest first.
    pub fn careers_claire_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<CareersClaireMessage>, Failure> {
        Ok(self.0.careers_claire_messages(&thread_id)?)
    }
    /// Reads Claire's conversations on Dutiva's server again (online).
    pub fn careers_claire_refresh(&self) -> Result<(), Failure> {
        Ok(self.0.careers_claire_refresh()?)
    }
    /// Sends the candidate's words to Claire; a crisis turn goes nowhere.
    pub fn careers_claire_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<CareersClaireReply, Failure> {
        Ok(self
            .0
            .careers_claire_send(thread_id.as_deref(), &text, &lang)?)
    }
    /// A turn for a model on this device; a crisis turn has no lines.
    pub fn careers_claire_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<CareersClaireTurn, Failure> {
        Ok(self
            .0
            .careers_claire_local_turn(thread_id.as_deref(), &text, &lang)?)
    }
    /// Files a device model's reply, kept on this device only.
    pub fn careers_claire_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
    ) -> Result<CareersClaireReply, Failure> {
        Ok(self
            .0
            .careers_claire_local_answer(thread_id.as_deref(), &text, &reply)?)
    }
    /// Forgets one conversation kept on this device.
    pub fn forget_careers_claire_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_careers_claire_thread(&thread_id)?)
    }
    /// Withdraws one of the candidate's applications, queued.
    pub fn careers_withdraw(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.careers_withdraw(&id)?)
    }
    /// Accepts the authoritative server row for one conflicted candidate row;
    /// the singleton agent-settings row may pass an empty id.
    pub fn careers_use_server_row(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.careers_use_server_row(&kind, &id)?)
    }
    /// Reapplies one conflicted local row over the authoritative revision last read.
    pub fn careers_keep_local_row(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.careers_keep_local_row(&kind, &id)?)
    }
}

/// A résumé file's words, read into the profile's fields (PDF, Word or
/// plain text, on the device).
#[frb(sync)]
pub fn careers_read_resume(name: String, bytes: Vec<u8>) -> Result<CareersResumeFields, Failure> {
    Ok(dutiva_core::CareersCore::read_resume(&name, &bytes)?)
}

/// The profile with what a résumé says: its text replaces the résumé;
/// every other field fills only where the candidate left it empty.
#[frb(sync)]
pub fn careers_prefill_profile(
    profile: CareersProfile,
    read: CareersResumeFields,
) -> CareersProfile {
    careers_profile_out(dutiva_core::CareersCore::prefill_profile(
        careers_profile_in(profile),
        read,
    ))
}

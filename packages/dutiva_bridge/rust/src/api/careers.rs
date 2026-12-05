//! Careers' product surface (ADR-0031): the candidate's records, board,
//! job-search agent, Claire, and the shared account/sync/assistant services.
//! It adapts the owned `dutiva_core::CareersCore`; no rule lives here.

use crate::api::core::{
    AgentProposal, AgentRun, AgentSettings, CareersAgentApplication, CareersAgentScan,
    CareersAgentSettings, CareersApplication, CareersBoardFilter, CareersClaireMessage,
    CareersClaireReply, CareersClaireThread, CareersClaireTurn, CareersFacets, CareersOwnModel,
    CareersPosting, CareersProfile, CareersResumeFields, CareersToolResult, Failure, FailureKind,
    SyncResult, careers_agent_in, careers_agent_out, careers_application_out, careers_package_out,
    careers_profile_in, careers_profile_out,
};
use flutter_rust_bridge::frb;
use std::path::Path;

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
    ) -> Result<CareersToolResult, Failure> {
        Ok(self
            .0
            .careers_tool(&tool, &job_title, &job_description, &requirements, &resume)?)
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

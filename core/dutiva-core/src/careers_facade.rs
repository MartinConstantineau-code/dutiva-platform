//! Dutiva Careers' owned product facade (ADR-0031).
//!
//! `CareersCore` is the object product adapters hold. The candidate's
//! rules stay in the `careers*` modules; this facade exposes Careers plus
//! the shared account, sync, vault and assistant services without exposing
//! another product's core surface.

use std::path::Path;

use crate::api::{Core, SyncReport};
use crate::careers::{
    CareersApplication, CareersBoardFilter, CareersCoreRef, CareersFacets, CareersPosting,
    CareersProfile,
};
use crate::careers_claire::{
    CareersClaireMessage, CareersClaireReply, CareersClaireThread, CareersClaireTurn,
    CareersOwnModel,
};
use crate::careers_more::{
    CareersAgentApplication, CareersAgentScan, CareersAgentSettings, CareersToolResult,
};
#[cfg(feature = "resume")]
use crate::careers_resume::CareersResumeFields;
use crate::error::Result;

/// Careers' owned product core. Thread-safe; hold one for the app's lifetime.
pub struct CareersCore {
    core: Core,
}

macro_rules! delegate {
    ($($(#[$meta:meta])* pub fn $name:ident(&self $(, $arg:ident : $ty:ty)* $(,)?) -> $ret:ty;)*) => {
        impl CareersCore {
            $(
                $(#[$meta])*
                /// # Errors
                /// As the corresponding method on [`Core`].
                pub fn $name(&self $(, $arg: $ty)*) -> $ret {
                    self.core.$name($($arg),*)
                }
            )*
        }
    };
}

macro_rules! delegate_product {
    ($($(#[$meta:meta])* pub fn $name:ident(&self $(, $arg:ident : $ty:ty)* $(,)?) -> $ret:ty;)*) => {
        impl CareersCore {
            $(
                $(#[$meta])*
                /// # Errors
                /// As the corresponding crate-private implementation method.
                pub fn $name(&self $(, $arg: $ty)*) -> $ret {
                    self.borrow().$name($($arg),*)
                }
            )*
        }
    };
}

impl CareersCore {
    /// Opens Dutiva Careers against HR's Supabase project: a candidate's own
    /// records and the public board in a vault of its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    pub fn open(db_path: &Path, key: &[u8; 32], url: &str, anon_key: &str) -> Result<Self> {
        Core::open_careers(db_path, key, url, anon_key).map(|core| Self { core })
    }

    /// How many changes the vault has taken since it opened.
    #[must_use]
    pub fn vault_changes(&self) -> u64 {
        self.core.vault_changes()
    }

    /// Puts a vault's saved bytes back before it is opened (the browser).
    ///
    /// # Errors
    /// As [`Core::restore_vault_snapshot`].
    pub fn restore_vault_snapshot(db_path: &Path, bytes: &[u8]) -> Result<()> {
        Core::restore_vault_snapshot(db_path, bytes)
    }

    pub(crate) fn borrow(&self) -> CareersCoreRef<'_> {
        CareersCoreRef::new(&self.core)
    }

    /// Reads a résumé's words on the device.
    ///
    /// # Errors
    /// As [`crate::careers_resume::read_resume`].
    #[cfg(feature = "resume")]
    pub fn read_resume(name: &str, bytes: &[u8]) -> Result<CareersResumeFields> {
        crate::careers_resume::read_resume(name, bytes)
    }

    /// The profile with what a résumé says, filling only empty fields.
    #[cfg(feature = "resume")]
    #[must_use]
    pub fn prefill_profile(profile: CareersProfile, read: CareersResumeFields) -> CareersProfile {
        crate::careers_resume::prefill_profile(profile, read)
    }
}

delegate! {
    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>>;
    /// Starts a sign-in code for the candidate's email.
    pub fn request_code(&self, email: &str) -> Result<()>;
    /// Verifies the emailed sign-in code.
    pub fn verify_code(&self, email: &str, code: &str) -> Result<()>;
    /// Accepts the emailed sign-in link's landing URL.
    pub fn accept_link(&self, url: &str) -> Result<()>;
    /// The signed-in email, if there is one.
    pub fn signed_in_email(&self) -> Result<Option<String>>;
    /// Signs out and wipes this product's copy.
    pub fn sign_out(&self) -> Result<()>;
    /// Sends queued changes and reads the candidate's records again.
    pub fn sync(&self) -> Result<SyncReport>;
}

delegate_product! {
    /// The candidate's profile from the device's copy.
    pub fn careers_profile(&self) -> Result<Option<CareersProfile>>;
    /// Saves the candidate's profile and queues it.
    pub fn careers_save_profile(&self, profile: CareersProfile) -> Result<String>;
    /// The public board for a filter, as last read.
    pub fn careers_board(&self, filter: &CareersBoardFilter, today: &str) -> Result<Vec<CareersPosting>>;
    /// The board's filter choices.
    pub fn careers_board_facets(&self, today: &str) -> Result<CareersFacets>;
    /// One public posting.
    pub fn careers_posting(&self, id: &str) -> Result<Option<CareersPosting>>;
    /// The candidate's applications.
    pub fn careers_applications(&self) -> Result<Vec<CareersApplication>>;
    /// Applies to an open posting.
    pub fn careers_apply(&self, posting_id: &str, cover_letter: Option<String>, resume: &str, today: &str) -> Result<String>;
    /// Withdraws an application that is still open.
    pub fn careers_withdraw(&self, id: &str) -> Result<()>;
    /// Accepts the authoritative server row for one conflicted candidate row
    /// (`profile`, `application`, `agent_settings` or `agent_application`;
    /// the singleton settings row may pass an empty id).
    pub fn careers_use_server_row(&self, kind: &str, id: &str) -> Result<()>;
    /// Reapplies one conflicted local row over the authoritative revision last
    /// read, with the same kind and id rules as `careers_use_server_row`.
    pub fn careers_keep_local_row(&self, kind: &str, id: &str) -> Result<()>;
    /// Everything the candidate has here, as one JSON document.
    pub fn careers_export(&self) -> Result<String>;
    /// Deletes the candidate's profile and this device's copy.
    pub fn careers_delete_profile(&self) -> Result<()>;
    /// Deletes the candidate's own HR/Careers account and wipes this device.
    pub fn careers_delete_account(&self) -> Result<()>;

    /// The job-search agent's settings.
    pub fn careers_agent_settings(&self) -> Result<CareersAgentSettings>;
    /// Saves the job-search agent's settings.
    pub fn careers_save_agent_settings(&self, settings: &CareersAgentSettings) -> Result<()>;
    /// Records consent to automatic applications.
    pub fn careers_consent_auto_submit(&self, version: &str, daily_cap: u32) -> Result<()>;
    /// Withdraws automatic-application consent.
    pub fn careers_withdraw_auto_submit(&self) -> Result<()>;
    /// Packages the job-search agent prepared.
    pub fn careers_agent_applications(&self) -> Result<Vec<CareersAgentApplication>>;
    /// Skips a prepared package.
    pub fn careers_agent_skip(&self, id: &str) -> Result<()>;
    /// Runs the job-search scan.
    pub fn careers_agent_scan(&self) -> Result<CareersAgentScan>;
    /// Submits a prepared package.
    pub fn careers_agent_submit(&self, id: &str) -> Result<String>;
    /// Runs one of Careers' writing tools.
    pub fn careers_tool(&self, tool: &str, job_title: &str, job_description: &str, requirements: &[String], resume: &str, lang: &str) -> Result<CareersToolResult>;

    /// Where Claire thinks on this device.
    pub fn careers_claire_brain(&self) -> Result<String>;
    /// Chooses where Claire thinks.
    pub fn set_careers_claire_brain(&self, brain: &str) -> Result<()>;
    /// Whether a local model may read the shared profile parts.
    pub fn careers_claire_shares_profile(&self) -> Result<bool>;
    /// Turns sharing those profile parts on or off.
    pub fn set_careers_claire_shares_profile(&self, on: bool) -> Result<()>;
    /// The candidate's own model, if one is kept.
    pub fn careers_claire_own_model(&self) -> Result<Option<CareersOwnModel>>;
    /// Keeps the candidate's own model.
    pub fn set_careers_claire_own_model(&self, url: &str, model: &str, key: Option<String>) -> Result<()>;
    /// Forgets the candidate's own model.
    pub fn clear_careers_claire_own_model(&self) -> Result<()>;
    /// Lists the models an own-model address offers.
    pub fn careers_claire_own_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>>;
    /// Claire's conversations.
    pub fn careers_claire_threads(&self) -> Result<Vec<CareersClaireThread>>;
    /// One Claire conversation's messages.
    pub fn careers_claire_messages(&self, thread_id: &str) -> Result<Vec<CareersClaireMessage>>;
    /// Refreshes Claire's server conversations.
    pub fn careers_claire_refresh(&self) -> Result<()>;
    /// Sends Claire a turn through Dutiva.
    pub fn careers_claire_send(&self, thread_id: Option<&str>, text: &str, lang: &str) -> Result<CareersClaireReply>;
    /// Builds a Claire turn for a device or own model.
    pub fn careers_claire_local_turn(&self, thread_id: Option<&str>, text: &str, lang: &str) -> Result<CareersClaireTurn>;
    /// Keeps a device or own model's answer.
    pub fn careers_claire_local_answer(&self, thread_id: Option<&str>, text: &str, reply: &str) -> Result<CareersClaireReply>;
    /// Forgets one Claire conversation.
    pub fn forget_careers_claire_thread(&self, thread_id: &str) -> Result<()>;
}

#[cfg(feature = "agent")]
delegate! {
    /// The person's assistant settings.
    pub fn agent_settings(&self) -> Result<crate::agent::AgentSettings>;
    /// Sets how far the assistant may go.
    pub fn agent_set_level(&self, level: &str) -> Result<crate::agent::AgentSettings>;
    /// Pauses or resumes the assistant.
    pub fn agent_set_paused(&self, paused: bool) -> Result<crate::agent::AgentSettings>;
    /// Lets a kind of action run on its own, or stops it.
    pub fn agent_set_act(&self, kind: &str, on: bool) -> Result<crate::agent::AgentSettings>;
    /// Runs the assistant's due sweep.
    pub fn agent_run(&self) -> Result<crate::agent::AgentRun>;
    /// Asks the assistant to look now.
    pub fn agent_ask(&self) -> Result<crate::agent::AgentRun>;
    /// Proposals waiting for the person.
    pub fn agent_proposals(&self) -> Result<Vec<crate::agent::AgentProposal>>;
    /// The assistant's recent log.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<crate::agent::AgentProposal>>;
    /// Approves a proposal.
    pub fn agent_approve(&self, id: &str) -> Result<crate::agent::AgentProposal>;
    /// Declines a proposal.
    pub fn agent_decline(&self, id: &str) -> Result<crate::agent::AgentProposal>;
    /// Undoes a settled proposal where the product can.
    pub fn agent_undo(&self, id: &str) -> Result<crate::agent::AgentProposal>;
    /// Brings a proposal back later.
    pub fn agent_later(&self, id: &str, days: u32) -> Result<crate::agent::AgentProposal>;
    /// Mutes the kind of act a proposal belongs to.
    pub fn agent_mute(&self, id: &str) -> Result<crate::agent::AgentSettings>;
    /// Unmutes one kind of act.
    pub fn agent_unmute(&self, action: &str) -> Result<crate::agent::AgentSettings>;
    /// Sets the assistant's weekly review day, or clears it.
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<crate::agent::AgentSettings>;
}

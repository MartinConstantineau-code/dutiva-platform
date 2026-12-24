//! Dutiva Press's owned product facade (ADR-0031).
//!
//! `PressCore` is the object product adapters hold. The desk's rules stay in
//! the `press*` modules; this facade exposes Press plus the shared account,
//! sync, vault and assistant services without exposing another product's core
//! surface.

use std::path::Path;

use crate::api::{Core, SyncReport};
use crate::error::Result;
use crate::press::{
    PressCalendarItem, PressCampaign, PressContact, PressContent, PressCoreRef, PressDeskCounts,
    PressDoor, PressInvitation, PressMembership, PressMention, PressOutlet, PressPitch,
    PressRelease, PressTeamMember,
};
use crate::press_desk::{
    PressAsset, PressBrief, PressDeskRun, PressFeed, PressGeoPrompt, PressKeyword, PressList,
    PressListMember, PressReport, PressSuggestion,
};
use crate::press_ops::{PressAttachment, PressDraft, PressLinkMeta};
use crate::press_paige::{
    PressOwnModel, PressPaigeMessage, PressPaigeReply, PressPaigeThread, PressPaigeTurn,
};

/// Press's owned product core. Thread-safe; hold one for the app's lifetime.
pub struct PressCore {
    core: Core,
}

macro_rules! delegate {
    ($($(#[$meta:meta])* pub fn $name:ident(&self $(, $arg:ident : $ty:ty)* $(,)?) -> $ret:ty;)*) => {
        impl PressCore {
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
        impl PressCore {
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

impl PressCore {
    /// Opens Dutiva Press against its Supabase project: the member's
    /// organizations and their desks in a vault of its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    pub fn open(db_path: &Path, key: &[u8; 32], url: &str, anon_key: &str) -> Result<Self> {
        Core::open_press(db_path, key, url, anon_key).map(|core| Self { core })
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

    pub(crate) fn borrow(&self) -> PressCoreRef<'_> {
        PressCoreRef::new(&self.core)
    }
}

delegate! {
    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>>;
    /// Starts a sign-in code for the member's email.
    pub fn request_code(&self, email: &str) -> Result<()>;
    /// Verifies the emailed sign-in code.
    pub fn verify_code(&self, email: &str, code: &str) -> Result<()>;
    /// Accepts the emailed sign-in link's landing URL.
    pub fn accept_link(&self, url: &str) -> Result<()>;
    /// The signed-in email, if there is one.
    pub fn signed_in_email(&self) -> Result<Option<String>>;
    /// Signs out and wipes this product's copy.
    pub fn sign_out(&self) -> Result<()>;
    /// Sends queued changes and reads the desk's records again.
    pub fn sync(&self) -> Result<SyncReport>;
}

delegate_product! {
    /// The organizations this member belongs to, as last read (offline).
    pub fn press_memberships(&self) -> Result<Vec<PressMembership>>;
    /// The organization the member works in: the one chosen, else the first.
    pub fn press_active_membership(&self) -> Result<Option<PressMembership>>;
    /// Works in another of the member's organizations.
    pub fn set_press_active_organization(&self, organization_id: &str) -> Result<()>;
    /// How far the organization lets Paige go, kind by kind (ADR-0034).
    pub fn press_agent_ceiling(&self) -> Result<Vec<crate::agent::AgentCap>>;
    /// Sets the organization's ceiling (an admin's), replacing the one
    /// before. What waits in a kind turned off is withdrawn here at once.
    pub fn press_set_agent_ceiling(&self, caps: &[crate::agent::AgentCap]) -> Result<Vec<crate::agent::AgentCap>>;
    /// The door (online): claims any invitation waiting for this email,
    /// then reads the member's organizations.
    pub fn press_door(&self) -> Result<PressDoor>;
    /// Creates the member's organization's desk (self-serve); they are its
    /// owner and work in it.
    pub fn press_create_organization(&self, name: &str) -> Result<PressDoor>;
    /// Leaves the active organization (online); its desk leaves this device.
    pub fn press_leave_organization(&self) -> Result<PressDoor>;
    /// Closes the active organization (online; its owner, with its exact
    /// name typed); purged after the returned day unless kept in time.
    pub fn press_close_organization(&self, confirm_name: &str) -> Result<String>;
    /// Takes back an organization's closing before its purge day (online;
    /// an owner), whether or not it is active.
    pub fn press_cancel_organization_close(&self, organization_id: &str) -> Result<PressDoor>;
    /// The active organization's team, with each member's sign-in email
    /// (online).
    pub fn press_team(&self) -> Result<Vec<PressTeamMember>>;
    /// The invitations waiting to be claimed (online; owners and admins).
    pub fn press_invitations(&self) -> Result<Vec<PressInvitation>>;
    /// Invites someone by email (online; owners and admins): `admin` or
    /// `member`.
    pub fn press_invite(&self, email: &str, role: &str) -> Result<()>;
    /// Withdraws an invitation still waiting (online; owners and admins).
    pub fn press_withdraw_invitation(&self, id: &str) -> Result<()>;
    /// Changes a team member's role (online). Only an owner touches an owner;
    /// the last owner stays.
    pub fn press_set_role(&self, user_id: &str, role: &str) -> Result<()>;
    /// Removes a team member (online); the last owner stays.
    pub fn press_remove_member(&self, user_id: &str) -> Result<()>;
    /// The active organization's own website, as last read (offline).
    pub fn press_organization_website(&self) -> Result<String>;
    /// Sets the organization's own website (online; owners and admins).
    /// Empty clears it.
    pub fn press_set_organization_website(&self, website: &str) -> Result<()>;
    /// Everything the member may read in the active organization, as the
    /// device holds it, in one JSON document (offline).
    pub fn press_export(&self) -> Result<String>;
    /// Deletes the member's own Press account (online), then wipes this
    /// device. Refused while they are the last owner with a team behind them.
    pub fn press_delete_account(&self) -> Result<()>;
    /// The desk's campaigns, newest first (offline).
    pub fn press_campaigns(&self) -> Result<Vec<PressCampaign>>;
    /// Saves a campaign (offline, queued). A status moves only as the desk
    /// allows (`draft → active ⇄ paused → done`).
    pub fn press_save_campaign(&self, c: &PressCampaign) -> Result<String>;
    /// The desk's content, newest first (offline).
    pub fn press_content(&self) -> Result<Vec<PressContent>>;
    /// Saves a piece of content (offline, queued). Scheduled needs a time;
    /// published needs the address a human says it went out at (and is
    /// stamped then).
    pub fn press_save_content(&self, c: &PressContent) -> Result<String>;
    /// The desk's releases, newest first (offline).
    pub fn press_releases(&self) -> Result<Vec<PressRelease>>;
    /// Saves a release (offline, queued): `draft` or `scheduled` only; the
    /// newsroom is its own act ([`Core::press_publish_release`]). Its
    /// address comes from the English headline when none is given, and is
    /// the organization's only one.
    pub fn press_save_release(&self, r: &PressRelease) -> Result<String>;
    /// Publishes a release to the public newsroom: the human act, and the
    /// only way there. Both languages' headline and body are needed.
    pub fn press_publish_release(&self, id: &str) -> Result<()>;
    /// Takes a release back out of the newsroom (a human act too): it is a
    /// draft again.
    pub fn press_unpublish_release(&self, id: &str) -> Result<()>;
    /// The desk's outlets, by name (offline).
    pub fn press_outlets(&self) -> Result<Vec<PressOutlet>>;
    /// Saves an outlet (offline, queued).
    pub fn press_save_outlet(&self, o: &PressOutlet) -> Result<String>;
    /// The desk's contacts, by name (offline).
    pub fn press_contacts(&self) -> Result<Vec<PressContact>>;
    /// Saves a contact (offline, queued).
    pub fn press_save_contact(&self, c: &PressContact) -> Result<String>;
    /// The desk's pitches, newest first (offline).
    pub fn press_pitches(&self) -> Result<Vec<PressPitch>>;
    /// Saves a pitch's words and links (offline, queued). Its status moves
    /// only through [`Core::press_mark_pitch_sent`] and
    /// [`Core::press_pitch_outcome`].
    pub fn press_save_pitch(&self, p: &PressPitch) -> Result<String>;
    /// The `mailto:` that hands a pitch to the member's own mail, in
    /// `lang`'s words (the other language's when those are blank). The desk
    /// never sends.
    pub fn press_pitch_mailto(&self, id: &str, lang: &str) -> Result<String>;
    /// Marks a pitch sent, as the human says it was (now, or the time
    /// given).
    pub fn press_mark_pitch_sent(&self, id: &str, at: Option<String>) -> Result<()>;
    /// Records what came of a sent pitch: `replied`, `coverage`,
    /// `declined` or `none`, with a note.
    pub fn press_pitch_outcome(&self, id: &str, outcome: &str, note: &str) -> Result<()>;
    /// The desk's coverage, newest first (offline).
    pub fn press_mentions(&self) -> Result<Vec<PressMention>>;
    /// Logs a mention (offline, queued): its address unwrapped and kept
    /// once per organization; the human's tone is the mark, the machine's
    /// stays a suggestion.
    pub fn press_save_mention(&self, m: &PressMention) -> Result<String>;
    /// The editorial calendar between two days (`YYYY-MM-DD`, inclusive):
    /// campaign spans that touch it, scheduled content, release dates and
    /// pitch follow-ups, by day. Read-only: each item opens its record.
    pub fn press_calendar(&self, from: &str, to: &str, lang: &str) -> Result<Vec<PressCalendarItem>>;
    /// The Desk's counts as of `today` (`YYYY-MM-DD`), from stored rows.
    pub fn press_desk_counts(&self, today: &str) -> Result<PressDeskCounts>;
    /// The desk's media lists, by name (offline).
    pub fn press_lists(&self) -> Result<Vec<PressList>>;
    /// Saves a list (offline, queued).
    pub fn press_save_list(&self, l: &PressList) -> Result<String>;
    /// Who is on a list (offline).
    pub fn press_list_members(&self, list_id: &str) -> Result<Vec<PressListMember>>;
    /// Puts a contact on a list, once (offline, queued).
    pub fn press_add_to_list(&self, list_id: &str, contact_id: &str) -> Result<String>;
    /// The desk's tracked keywords, alphabetically (offline).
    pub fn press_keywords(&self) -> Result<Vec<PressKeyword>>;
    /// Saves a keyword (offline, queued): once per desk, whatever its case.
    /// Its position moves only by a check.
    pub fn press_save_keyword(&self, k: &PressKeyword) -> Result<String>;
    /// Records a human's check of a keyword's rank (1 to 100, or none when it
    /// is not in the first hundred): the old rank becomes the previous.
    pub fn press_check_keyword(&self, id: &str, position: Option<u8>) -> Result<()>;
    /// The desk's tracked AI-answer prompts, newest first (offline).
    pub fn press_geo_prompts(&self) -> Result<Vec<PressGeoPrompt>>;
    /// Saves a prompt to track (offline, queued): once per desk.
    pub fn press_save_geo_prompt(&self, p: &PressGeoPrompt) -> Result<String>;
    /// Records a person's spot-check: what the answer did, and their note.
    pub fn press_check_geo_prompt(&self, id: &str, result: &str, note: &str) -> Result<()>;
    /// The desk's feeds (offline).
    pub fn press_feeds(&self) -> Result<Vec<PressFeed>>;
    /// Saves a feed (offline, queued): a public address, once per desk.
    pub fn press_save_feed(&self, f: &PressFeed) -> Result<String>;
    /// The desk's briefs, newest first (offline).
    pub fn press_briefs(&self) -> Result<Vec<PressBrief>>;
    /// Saves a brief (offline, queued).
    pub fn press_save_brief(&self, b: &PressBrief) -> Result<String>;
    /// The desk's press kit (offline).
    pub fn press_assets(&self) -> Result<Vec<PressAsset>>;
    /// Saves a press-kit asset (offline, queued); never one in the newsroom,
    /// which comes out first. Showing it there is its own act
    /// ([`Core::press_set_asset_visible`]).
    pub fn press_save_asset(&self, a: &PressAsset) -> Result<String>;
    /// Uploads a press-kit asset's file (online), checked from its bytes,
    /// and links the server's private object to the row.
    pub fn press_upload_asset_file(&self, id: &str, bytes: &[u8]) -> Result<String>;
    /// Shows a press-kit asset in the public newsroom, or takes it out: the
    /// human act. Its text, when it has any, is needed in both languages; a
    /// logo or photo needs its file.
    pub fn press_set_asset_visible(&self, id: &str, visible: bool) -> Result<()>;
    /// Deletes a record (offline, queued). What went out stays: a release in
    /// the newsroom or a visible asset comes out first (`published`); a
    /// pitch once sent is kept (`sent_kept`). A list takes its members with
    /// it.
    pub fn press_delete_record(&self, kind: &str, id: &str) -> Result<()>;
    /// Accepts the authoritative server row for one conflicted desk record.
    pub fn press_use_server_row(&self, kind: &str, id: &str) -> Result<()>;
    /// Reapplies one conflicted local change over the authoritative revision
    /// last read; a conflicted delete is reapplied as a delete.
    pub fn press_keep_local_row(&self, kind: &str, id: &str) -> Result<()>;
    /// The active organization's public newsroom address in `lang`
    /// (`/newsroom/<org>` or `/fr/salle-de-presse/<org>`), or of one of its
    /// releases when `release_id` is given and that release is in the
    /// newsroom (offline). `None` for a release that is not.
    pub fn press_newsroom_url(&self, lang: &str, release_id: Option<&str>) -> Result<Option<String>>;
    /// The active organization's newsroom contact email, as last read
    /// (offline); empty when none is set.
    pub fn press_newsroom_email(&self) -> Result<String>;
    /// Sets the newsroom's contact email (online; owners and admins). Empty
    /// clears it.
    pub fn press_set_newsroom_email(&self, email: &str) -> Result<()>;
    /// The review queue's pending proposals, newest first, as last synced
    /// (offline). Resolving one is online, through `press-ai`.
    pub fn press_suggestions(&self) -> Result<Vec<PressSuggestion>>;
    /// The sweep's latest runs, newest first, as last synced (offline).
    pub fn press_desk_runs(&self) -> Result<Vec<PressDeskRun>>;
    /// The month's report (`month` as `YYYY-MM`; `today` as `YYYY-MM-DD`,
    /// the reader's day), from stored rows only. A day is the reader's:
    /// `today` and every date are read as the dates they name.
    pub fn press_report(&self, month: &str, today: &str) -> Result<PressReport>;
    /// What a pasted link says about itself (online, `fetch-meta`; no model):
    /// for the coverage form.
    pub fn press_fetch_meta(&self, url: &str) -> Result<PressLinkMeta>;
    /// A content draft in both languages from a kind and a few notes
    /// (online); it fills the form and is saved only by the person.
    pub fn press_draft_content(&self, kind: &str, channel: &str, title: &str, notes: &str) -> Result<PressDraft>;
    /// A release draft in both languages from its angle and facts (online):
    /// the dateline leads, and the organization's own boilerplate follows
    /// verbatim when it has one. It fills the form only.
    pub fn press_write_release(&self, angle: &str, facts: &str) -> Result<PressDraft>;
    /// The machine's tone for a headline (online): a suggestion beside the
    /// person's mark, never in its place. With a logged mention's id the
    /// server keeps it as that mention's suggestion.
    pub fn press_suggest_tone(&self, title: &str, source: &str, mention_id: Option<&str>) -> Result<String>;
    /// The month's opening paragraph in `lang` (online), written over the
    /// core's own report: the numbers are the core's, never the model's.
    pub fn press_month_summary(&self, month: &str, today: &str, lang: &str) -> Result<String>;
    /// Asks Paige for a pitch to a contact; it waits in the review queue
    /// (online). The send stays the person's, from their own mail.
    pub fn press_propose_pitch(&self, contact_id: &str, angle: &str, lang: &str) -> Result<()>;
    /// Asks Paige which of the desk's contacts suit a story, for a list
    /// (new or this one); her picks wait in the review queue (online).
    pub fn press_propose_media_list(&self, story: &str, list_id: Option<&str>, list_name: &str, lang: &str) -> Result<()>;
    /// Asks Paige for a brief: `interview_prep` about a subject (and a
    /// contact), or `crisis` language for a situation; it waits in the review
    /// queue (online).
    pub fn press_propose_brief(&self, kind: &str, subject: &str, contact_id: Option<&str>) -> Result<()>;
    /// Asks Paige for prompts worth tracking in AI answers; they wait in the
    /// review queue (online).
    pub fn press_propose_prompts(&self, lang: &str) -> Result<()>;
    /// Where Paige thinks on this device: `dutiva` (the default), `device`
    /// or `own`.
    pub fn press_paige_brain(&self) -> Result<String>;
    /// Chooses where Paige thinks on this device; never synced. `own` needs
    /// the member's model first.
    pub fn set_press_paige_brain(&self, brain: &str) -> Result<()>;
    /// The member's own model, if set.
    pub fn press_paige_own_model(&self) -> Result<Option<PressOwnModel>>;
    /// Keeps the member's own model: a private address, or a cloud provider
    /// over `https` with their own key (ADR-0022, decision 5). A key typed
    /// here is kept in the vault and sent only to that address; changing
    /// the address forgets it.
    pub fn set_press_paige_own_model(&self, url: &str, model: &str, key: Option<String>) -> Result<()>;
    /// Forgets the member's own model and its key; Paige goes back to
    /// `dutiva` if she was there.
    pub fn clear_press_paige_own_model(&self) -> Result<()>;
    /// The models an own address offers (for "Find it for me").
    pub fn press_paige_own_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>>;
    /// The member's conversations with Paige in the active organization,
    /// newest first (offline).
    pub fn press_paige_threads(&self) -> Result<Vec<PressPaigeThread>>;
    /// A conversation's messages (offline).
    pub fn press_paige_messages(&self, thread_id: &str) -> Result<Vec<PressPaigeMessage>>;
    /// Sends the member's words to Paige where she thinks: `dutiva` (online,
    /// `press-ai`) or `own` (their model, called here). On `device` the app
    /// runs the turn ([`Core::press_paige_local_turn`]). A crisis turn goes
    /// nowhere and gets the fixed reply.
    pub fn press_paige_send(&self, thread_id: Option<&str>, text: &str, lang: &str, files: &[PressAttachment]) -> Result<PressPaigeReply>;
    /// The turn for a model on this device: Paige's rules, the conversation
    /// kept here and the member's words; or, for a crisis turn, the fixed
    /// reply and nothing to run.
    pub fn press_paige_local_turn(&self, thread_id: Option<&str>, text: &str, lang: &str, files: &[PressAttachment]) -> Result<PressPaigeTurn>;
    /// Files a reply from this device's model (or the member's own) in the
    /// conversation kept here.
    pub fn press_paige_local_answer(&self, thread_id: Option<&str>, text: &str, reply: &str, file_names: &[String]) -> Result<PressPaigeReply>;
    /// Forgets a conversation kept on this device only.
    pub fn forget_press_paige_thread(&self, thread_id: &str) -> Result<()>;
    /// Undoes what Paige did in an assistant turn, while the server still
    /// can (online); the turn is marked undone here.
    pub fn press_paige_undo(&self, thread_id: &str, message_id: &str) -> Result<()>;
    /// Accepts or dismisses a proposal in the review queue (online, through
    /// `press-ai`); accepting writes what it proposes. It leaves the queue
    /// here at once; the next sync brings what it made. Accepting a release
    /// for the newsroom changes nothing: it gives back the release's id, for
    /// the person's own publish.
    pub fn press_resolve_suggestion(&self, id: &str, accept: bool) -> Result<Option<String>>;
    /// Asks the sweep to run now for the active organization (online,
    /// `press-desk`): `sync-feeds` reads its feeds for coverage,
    /// `check-prompts` checks its AI-answer prompts. The next sync brings
    /// what it found and its run record.
    pub fn press_run_sweep(&self, what: &str) -> Result<()>;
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

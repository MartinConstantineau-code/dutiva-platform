//! Press's product surface (ADR-0031): the desk, newsroom, review queue,
//! Paige, and the shared account/sync/assistant services. It adapts the owned
//! `dutiva_core::PressCore`; no rule lives here.

use crate::api::core::{
    AgentCap, AgentProposal, AgentRun, AgentSettings, Failure, FailureKind, PressAsset,
    PressAttachment, PressBrief, PressCalendarItem, PressCampaign, PressContact, PressContent,
    PressDeskCounts, PressDeskRun, PressDoor, PressDraft, PressFeed, PressGeoPrompt, PressKeyword,
    PressLinkMeta, PressList, PressListMember, PressMembership, PressMention, PressOutlet,
    PressOwnModel, PressPaigeMessage, PressPaigeReply, PressPaigeThread, PressPaigeTurn,
    PressPitch, PressRelease, PressReport, PressSuggestion, SyncResult, press_asset_in,
    press_asset_out, press_brief_in, press_brief_out, press_campaign_in, press_campaign_out,
    press_contact_in, press_contact_out, press_content_in, press_content_out, press_door_out,
    press_feed_in, press_feed_out, press_geo_prompt_in, press_geo_prompt_out, press_keyword_in,
    press_keyword_out, press_list_in, press_list_member_out, press_list_out, press_membership_out,
    press_mention_in, press_mention_out, press_outlet_in, press_outlet_out, press_pitch_in,
    press_pitch_out, press_release_in, press_release_out,
};
use flutter_rust_bridge::frb;
use std::path::Path;

/// The Press product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct PressCore(dutiva_core::PressCore);

impl PressCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        dutiva_core::PressCore::restore_vault_snapshot(Path::new(&db_path), &bytes)
            .map_err(Into::into)
    }

    /// Opens Dutiva Press: the member's organizations and their desks.
    pub fn open_press(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<PressCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::PressCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(Self)
            .map_err(Into::into)
    }

    /// How many changes the vault has taken since it opened.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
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

    /// member's organizations. Run after sign-in.
    pub fn press_door(&self) -> Result<PressDoor, Failure> {
        Ok(press_door_out(self.0.press_door()?))
    }
    /// Creates the member's organization's desk (self-serve); they own it.
    pub fn press_create_organization(&self, name: String) -> Result<PressDoor, Failure> {
        Ok(press_door_out(self.0.press_create_organization(&name)?))
    }
    /// Leaves the active organization (online); `last_owner` for its only owner.
    pub fn press_leave_organization(&self) -> Result<PressDoor, Failure> {
        Ok(press_door_out(self.0.press_leave_organization()?))
    }
    /// The member's organizations, as last read.
    pub fn press_memberships(&self) -> Result<Vec<PressMembership>, Failure> {
        Ok(self
            .0
            .press_memberships()?
            .into_iter()
            .map(press_membership_out)
            .collect())
    }
    /// The organization the member works in.
    pub fn press_active_membership(&self) -> Result<Option<PressMembership>, Failure> {
        Ok(self.0.press_active_membership()?.map(press_membership_out))
    }
    /// Works in another of the member's organizations.
    pub fn set_press_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_press_active_organization(&organization_id)?)
    }
    /// The desk's campaigns (offline).
    pub fn press_campaigns(&self) -> Result<Vec<PressCampaign>, Failure> {
        Ok(self
            .0
            .press_campaigns()?
            .into_iter()
            .map(press_campaign_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_campaign(&self, campaign: PressCampaign) -> Result<String, Failure> {
        Ok(self.0.press_save_campaign(&press_campaign_in(campaign))?)
    }
    /// The desk's content (offline).
    pub fn press_content(&self) -> Result<Vec<PressContent>, Failure> {
        Ok(self
            .0
            .press_content()?
            .into_iter()
            .map(press_content_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_content(&self, content: PressContent) -> Result<String, Failure> {
        Ok(self.0.press_save_content(&press_content_in(content))?)
    }
    /// The desk's releases (offline).
    pub fn press_releases(&self) -> Result<Vec<PressRelease>, Failure> {
        Ok(self
            .0
            .press_releases()?
            .into_iter()
            .map(press_release_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_release(&self, release: PressRelease) -> Result<String, Failure> {
        Ok(self.0.press_save_release(&press_release_in(release))?)
    }
    /// The desk's outlets (offline).
    pub fn press_outlets(&self) -> Result<Vec<PressOutlet>, Failure> {
        Ok(self
            .0
            .press_outlets()?
            .into_iter()
            .map(press_outlet_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_outlet(&self, outlet: PressOutlet) -> Result<String, Failure> {
        Ok(self.0.press_save_outlet(&press_outlet_in(outlet))?)
    }
    /// The desk's contacts (offline).
    pub fn press_contacts(&self) -> Result<Vec<PressContact>, Failure> {
        Ok(self
            .0
            .press_contacts()?
            .into_iter()
            .map(press_contact_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_contact(&self, contact: PressContact) -> Result<String, Failure> {
        Ok(self.0.press_save_contact(&press_contact_in(contact))?)
    }
    /// The desk's pitches (offline).
    pub fn press_pitches(&self) -> Result<Vec<PressPitch>, Failure> {
        Ok(self
            .0
            .press_pitches()?
            .into_iter()
            .map(press_pitch_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_pitch(&self, pitch: PressPitch) -> Result<String, Failure> {
        Ok(self.0.press_save_pitch(&press_pitch_in(pitch))?)
    }
    /// The desk's mentions (offline).
    pub fn press_mentions(&self) -> Result<Vec<PressMention>, Failure> {
        Ok(self
            .0
            .press_mentions()?
            .into_iter()
            .map(press_mention_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_mention(&self, mention: PressMention) -> Result<String, Failure> {
        Ok(self.0.press_save_mention(&press_mention_in(mention))?)
    }
    /// Publishes a release to the newsroom: the human act.
    pub fn press_publish_release(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.press_publish_release(&id)?)
    }
    /// Takes a release back out of the newsroom.
    pub fn press_unpublish_release(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.press_unpublish_release(&id)?)
    }
    /// The `mailto:` that hands a pitch to the member's own mail.
    pub fn press_pitch_mailto(&self, id: String, lang: String) -> Result<String, Failure> {
        Ok(self.0.press_pitch_mailto(&id, &lang)?)
    }
    /// Marks a pitch sent, as the human says it was.
    pub fn press_mark_pitch_sent(&self, id: String, at: Option<String>) -> Result<(), Failure> {
        Ok(self.0.press_mark_pitch_sent(&id, at)?)
    }
    /// Records what came of a sent pitch.
    pub fn press_pitch_outcome(
        &self,
        id: String,
        outcome: String,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self.0.press_pitch_outcome(&id, &outcome, &note)?)
    }
    /// The editorial calendar between two days (offline).
    pub fn press_calendar(
        &self,
        from: String,
        to: String,
        lang: String,
    ) -> Result<Vec<PressCalendarItem>, Failure> {
        Ok(self.0.press_calendar(&from, &to, &lang)?)
    }
    /// The Desk's counts as of `today` (offline).
    pub fn press_desk_counts(&self, today: String) -> Result<PressDeskCounts, Failure> {
        Ok(self.0.press_desk_counts(&today)?)
    }
    /// The desk's lists (offline).
    pub fn press_lists(&self) -> Result<Vec<PressList>, Failure> {
        Ok(self
            .0
            .press_lists()?
            .into_iter()
            .map(press_list_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_list(&self, list: PressList) -> Result<String, Failure> {
        Ok(self.0.press_save_list(&press_list_in(list))?)
    }
    /// The desk's keywords (offline).
    pub fn press_keywords(&self) -> Result<Vec<PressKeyword>, Failure> {
        Ok(self
            .0
            .press_keywords()?
            .into_iter()
            .map(press_keyword_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_keyword(&self, keyword: PressKeyword) -> Result<String, Failure> {
        Ok(self.0.press_save_keyword(&press_keyword_in(keyword))?)
    }
    /// The desk's geo prompts (offline).
    pub fn press_geo_prompts(&self) -> Result<Vec<PressGeoPrompt>, Failure> {
        Ok(self
            .0
            .press_geo_prompts()?
            .into_iter()
            .map(press_geo_prompt_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_geo_prompt(&self, geo_prompt: PressGeoPrompt) -> Result<String, Failure> {
        Ok(self
            .0
            .press_save_geo_prompt(&press_geo_prompt_in(geo_prompt))?)
    }
    /// The desk's feeds (offline).
    pub fn press_feeds(&self) -> Result<Vec<PressFeed>, Failure> {
        Ok(self
            .0
            .press_feeds()?
            .into_iter()
            .map(press_feed_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_feed(&self, feed: PressFeed) -> Result<String, Failure> {
        Ok(self.0.press_save_feed(&press_feed_in(feed))?)
    }
    /// The desk's briefs (offline).
    pub fn press_briefs(&self) -> Result<Vec<PressBrief>, Failure> {
        Ok(self
            .0
            .press_briefs()?
            .into_iter()
            .map(press_brief_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_brief(&self, brief: PressBrief) -> Result<String, Failure> {
        Ok(self.0.press_save_brief(&press_brief_in(brief))?)
    }
    /// The desk's assets (offline).
    pub fn press_assets(&self) -> Result<Vec<PressAsset>, Failure> {
        Ok(self
            .0
            .press_assets()?
            .into_iter()
            .map(press_asset_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_asset(&self, asset: PressAsset) -> Result<String, Failure> {
        Ok(self.0.press_save_asset(&press_asset_in(asset))?)
    }
    /// Who is on a list (offline).
    pub fn press_list_members(&self, list_id: String) -> Result<Vec<PressListMember>, Failure> {
        Ok(self
            .0
            .press_list_members(&list_id)?
            .into_iter()
            .map(press_list_member_out)
            .collect())
    }
    /// Puts a contact on a list, once (offline, queued).
    pub fn press_add_to_list(
        &self,
        list_id: String,
        contact_id: String,
    ) -> Result<String, Failure> {
        Ok(self.0.press_add_to_list(&list_id, &contact_id)?)
    }
    /// Records a human's check of a keyword's rank (none: not in the first hundred).
    pub fn press_check_keyword(&self, id: String, position: Option<u8>) -> Result<(), Failure> {
        Ok(self.0.press_check_keyword(&id, position)?)
    }
    /// Records a person's spot-check of an AI-answer prompt.
    pub fn press_check_geo_prompt(
        &self,
        id: String,
        result: String,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self.0.press_check_geo_prompt(&id, &result, &note)?)
    }
    /// Shows a press-kit asset in the public newsroom, or takes it out: the human act.
    pub fn press_set_asset_visible(&self, id: String, visible: bool) -> Result<(), Failure> {
        Ok(self.0.press_set_asset_visible(&id, visible)?)
    }
    /// Deletes a record (offline, queued); what went out is kept.
    pub fn press_delete_record(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.press_delete_record(&kind, &id)?)
    }
    /// The review queue's pending proposals, as last synced (offline).
    pub fn press_suggestions(&self) -> Result<Vec<PressSuggestion>, Failure> {
        Ok(self.0.press_suggestions()?)
    }
    /// The sweep's latest runs, as last synced (offline).
    pub fn press_desk_runs(&self) -> Result<Vec<PressDeskRun>, Failure> {
        Ok(self.0.press_desk_runs()?)
    }
    /// The month's report (`YYYY-MM`), from stored rows, as of the reader's `today`.
    pub fn press_report(&self, month: String, today: String) -> Result<PressReport, Failure> {
        Ok(self.0.press_report(&month, &today)?)
    }
    /// for a release not in the newsroom).
    pub fn press_newsroom_url(
        &self,
        lang: String,
        release_id: Option<String>,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.press_newsroom_url(&lang, release_id.as_deref())?)
    }
    /// The newsroom's contact email, as last read; empty when none.
    pub fn press_newsroom_email(&self) -> Result<String, Failure> {
        Ok(self.0.press_newsroom_email()?)
    }
    /// Sets the newsroom's contact email (online; owners and admins).
    pub fn press_set_newsroom_email(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.press_set_newsroom_email(&email)?)
    }
    /// Where Paige thinks on this device: `dutiva`, `device` or `own`.
    pub fn press_paige_brain(&self) -> Result<String, Failure> {
        Ok(self.0.press_paige_brain()?)
    }
    /// Chooses where Paige thinks on this device; never synced.
    pub fn set_press_paige_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_press_paige_brain(&brain)?)
    }
    /// The member's own model for Paige, if set.
    pub fn press_paige_own_model(&self) -> Result<Option<PressOwnModel>, Failure> {
        Ok(self.0.press_paige_own_model()?)
    }
    /// Keeps the member's own model (its key, if typed, stays in the vault).
    pub fn set_press_paige_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_press_paige_own_model(&url, &model, key)?)
    }
    /// Forgets the member's own model and its key.
    pub fn clear_press_paige_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_press_paige_own_model()?)
    }
    /// The models an own address offers ("Find it for me").
    pub fn press_paige_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.press_paige_own_probe(&url, key)?)
    }
    /// The member's conversations with Paige, newest first (offline).
    pub fn press_paige_threads(&self) -> Result<Vec<PressPaigeThread>, Failure> {
        Ok(self.0.press_paige_threads()?)
    }
    /// A conversation's messages (offline).
    pub fn press_paige_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<PressPaigeMessage>, Failure> {
        Ok(self.0.press_paige_messages(&thread_id)?)
    }
    /// Sends the member's words to Paige where she thinks (`dutiva` or `own`).
    pub fn press_paige_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<PressAttachment>,
    ) -> Result<PressPaigeReply, Failure> {
        Ok(self
            .0
            .press_paige_send(thread_id.as_deref(), &text, &lang, &files)?)
    }
    /// The turn for a model on this device (or the fixed reply for a crisis turn).
    pub fn press_paige_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<PressAttachment>,
    ) -> Result<PressPaigeTurn, Failure> {
        Ok(self
            .0
            .press_paige_local_turn(thread_id.as_deref(), &text, &lang, &files)?)
    }
    /// Files a reply from this device's model in the conversation kept here.
    pub fn press_paige_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<PressPaigeReply, Failure> {
        Ok(self
            .0
            .press_paige_local_answer(thread_id.as_deref(), &text, &reply, &file_names)?)
    }
    /// Forgets a conversation kept on this device only.
    pub fn forget_press_paige_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_press_paige_thread(&thread_id)?)
    }
    /// Undoes what Paige did in an assistant turn, while the server can (online).
    pub fn press_paige_undo(&self, thread_id: String, message_id: String) -> Result<(), Failure> {
        Ok(self.0.press_paige_undo(&thread_id, &message_id)?)
    }
    /// newsroom comes back by id, for the person's own publish.
    pub fn press_resolve_suggestion(
        &self,
        id: String,
        accept: bool,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.press_resolve_suggestion(&id, accept)?)
    }
    /// Asks the sweep to run now: `sync-feeds` or `check-prompts` (online).
    pub fn press_run_sweep(&self, what: String) -> Result<(), Failure> {
        Ok(self.0.press_run_sweep(&what)?)
    }
    /// What a pasted link says about itself (online; no model).
    pub fn press_fetch_meta(&self, url: String) -> Result<PressLinkMeta, Failure> {
        Ok(self.0.press_fetch_meta(&url)?)
    }
    /// A content draft in both languages (online); it fills the form only.
    pub fn press_draft_content(
        &self,
        kind: String,
        channel: String,
        title: String,
        notes: String,
    ) -> Result<PressDraft, Failure> {
        Ok(self
            .0
            .press_draft_content(&kind, &channel, &title, &notes)?)
    }
    /// A release draft in both languages (online); it fills the form only.
    pub fn press_write_release(&self, angle: String, facts: String) -> Result<PressDraft, Failure> {
        Ok(self.0.press_write_release(&angle, &facts)?)
    }
    /// The machine's tone for a headline: a suggestion, never the person's mark.
    pub fn press_suggest_tone(
        &self,
        title: String,
        source: String,
        mention_id: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .press_suggest_tone(&title, &source, mention_id.as_deref())?)
    }
    /// The month's opening paragraph over the core's own numbers (online).
    pub fn press_month_summary(
        &self,
        month: String,
        today: String,
        lang: String,
    ) -> Result<String, Failure> {
        Ok(self.0.press_month_summary(&month, &today, &lang)?)
    }
    /// Asks Paige for a pitch to a contact, for the review queue (online).
    pub fn press_propose_pitch(
        &self,
        contact_id: String,
        angle: String,
        lang: String,
    ) -> Result<(), Failure> {
        Ok(self.0.press_propose_pitch(&contact_id, &angle, &lang)?)
    }
    /// Asks Paige which contacts suit a story, for the review queue (online).
    pub fn press_propose_media_list(
        &self,
        story: String,
        list_id: Option<String>,
        list_name: String,
        lang: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .press_propose_media_list(&story, list_id.as_deref(), &list_name, &lang)?)
    }
    /// Asks Paige for a brief (`interview_prep` or `crisis`), for the review queue (online).
    pub fn press_propose_brief(
        &self,
        kind: String,
        subject: String,
        contact_id: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .press_propose_brief(&kind, &subject, contact_id.as_deref())?)
    }
    /// Asks Paige for prompts worth tracking, for the review queue (online).
    pub fn press_propose_prompts(&self, lang: String) -> Result<(), Failure> {
        Ok(self.0.press_propose_prompts(&lang)?)
    }
    /// (only the kinds it lowers).
    pub fn press_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.press_agent_ceiling()?)
    }
    /// (`unknown_kind`, `unknown_level`); the product's `not_allowed`.
    pub fn press_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.press_set_agent_ceiling(&caps)?)
    }
}

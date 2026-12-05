//! Ops's product surface (ADR-0031): organization, records, relationships,
//! work, finance, governance, Helm, and shared account/sync/assistant
//! services. It adapts the owned `dutiva_core::OpsCore`; no rule lives here.

use crate::api::core::{
    AgentCap, AgentProposal, AgentRun, AgentSettings, Failure, FailureKind, OpsAccount,
    OpsAccountBalance, OpsActivity, OpsApproval, OpsAttachment, OpsAuditEvent, OpsCapitalCall,
    OpsCommitment, OpsCommsDraft, OpsCommsLog, OpsCompany, OpsContact, OpsDeal, OpsDocument,
    OpsDocumentLink, OpsDocumentVersion, OpsDoor, OpsEntity, OpsExportFile, OpsFiling,
    OpsFinanceDecision, OpsGovDecision, OpsGovRecord, OpsHelmDraft, OpsHelmMemory, OpsHelmMessage,
    OpsHelmProposal, OpsHelmReply, OpsHelmSettled, OpsHelmSummary, OpsHelmThread, OpsHelmTools,
    OpsHelmTurn, OpsHolding, OpsHome, OpsInvitation, OpsKnowledgeEntry, OpsMembership, OpsMovement,
    OpsNotification, OpsOfficer, OpsOpportunity, OpsOwnModel, OpsParty, OpsPlan, OpsPlanStep,
    OpsRecordKind, OpsRecordRef, OpsShareholder, OpsTask, OpsTeamMember, OpsWorkflow,
    OpsWorkflowRun, SyncResult, ops_account_in, ops_account_out, ops_activity_in, ops_activity_out,
    ops_approval_out, ops_capital_call_in, ops_capital_call_out, ops_commitment_in,
    ops_commitment_out, ops_comms_draft_in, ops_comms_draft_out, ops_comms_log_in,
    ops_comms_log_out, ops_company_in, ops_company_out, ops_contact_in, ops_contact_out,
    ops_deal_in, ops_deal_out, ops_document_in, ops_document_link_in, ops_document_link_out,
    ops_document_out, ops_document_version_out, ops_door_out, ops_entity_in, ops_entity_out,
    ops_filing_in, ops_filing_out, ops_finance_decision_in, ops_finance_decision_out,
    ops_gov_decision_in, ops_gov_decision_out, ops_gov_record_in, ops_gov_record_out,
    ops_holding_in, ops_holding_out, ops_home_out, ops_knowledge_entry_in, ops_knowledge_entry_out,
    ops_membership_out, ops_movement_in, ops_movement_out, ops_notification_out, ops_officer_in,
    ops_officer_out, ops_opportunity_in, ops_opportunity_out, ops_party_in, ops_party_out,
    ops_plan_in, ops_plan_out, ops_plan_step_in, ops_plan_step_out, ops_shareholder_in,
    ops_shareholder_out, ops_task_in, ops_task_out, ops_workflow_in, ops_workflow_out,
};
use flutter_rust_bridge::frb;
use std::path::Path;

/// The Ops product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct OpsCore(dutiva_core::OpsCore);

impl OpsCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        dutiva_core::OpsCore::restore_vault_snapshot(Path::new(&db_path), &bytes)
            .map_err(Into::into)
    }

    /// Opens Dutiva Ops: the member's organizations and their records.
    pub fn open_ops(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<OpsCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::OpsCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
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

    /// The organizations this member belongs to, as last read (offline); an expired one included, flagged.
    pub fn ops_memberships(&self) -> Result<Vec<OpsMembership>, Failure> {
        Ok(self
            .0
            .ops_memberships()?
            .into_iter()
            .map(ops_membership_out)
            .collect())
    }
    /// The organization the member works in: the one chosen, else the first.
    pub fn ops_active_membership(&self) -> Result<Option<OpsMembership>, Failure> {
        Ok(self.0.ops_active_membership()?.map(ops_membership_out))
    }
    /// Works in another of the member's organizations.
    pub fn set_ops_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_ops_active_organization(&organization_id)?)
    }
    /// The door (online): claims any invitation waiting for this email, then reads the member's organizations and each one's team.
    pub fn ops_door(&self) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_door()?))
    }
    /// Creates the member's organization (self-serve); they are its owner and work in it.
    pub fn ops_create_organization(&self, name: String) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_create_organization(&name)?))
    }
    /// Leaves the active organization (online; an expired member may too); its records leave this device.
    pub fn ops_leave_organization(&self) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_leave_organization()?))
    }
    /// The member's own id in the active organization (what an assignee or an author names), as the last sync read the team.
    pub fn ops_my_member_id(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.ops_my_member_id()?)
    }
    /// The active organization's team, by role then joining (offline).
    pub fn ops_team(&self) -> Result<Vec<OpsTeamMember>, Failure> {
        Ok(self.0.ops_team()?.into_iter().collect())
    }
    /// Sets a member's role, a consultant's modules and the access window together (online; owners and admins; only an owner touches an owner). The team is read again.
    pub fn ops_set_role(
        &self,
        user_id: String,
        role: String,
        modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .ops_set_role(&user_id, &role, &modules, access_expires_at.as_deref())?)
    }
    /// Removes someone from the active organization (online; owners and admins; the last owner stays).
    pub fn ops_remove_member(&self, user_id: String) -> Result<(), Failure> {
        Ok(self.0.ops_remove_member(&user_id)?)
    }
    /// Invites an address into the active organization (online; owners and admins; `ops_invite`): any role but owner, a consultant into at least one module, the membership's window once claimed. Nothing is sent: the app hands the note ([`Core::ops_invitation_mailto`]) to the inviter's own mail. The invitation's id.
    pub fn ops_invite(
        &self,
        email: String,
        role: String,
        modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .ops_invite(&email, &role, &modules, access_expires_at.as_deref())?)
    }
    /// The note that invites `email` into the active organization as `role`, as a `mailto:` for the inviter's own mail, in `lang`'s words (`fr`, else English): the organization, the role, where to sign in ([`OPS_SIGN_IN_URL`]) and with which address. Offline; Ops sends nothing.
    pub fn ops_invitation_mailto(
        &self,
        email: String,
        role: String,
        lang: String,
    ) -> Result<String, Failure> {
        Ok(self.0.ops_invitation_mailto(&email, &role, &lang)?)
    }
    /// Edits the active organization's profile (online; owners and admins; `ops_update_org`): its name, legal name, country (two letters) and default language (`en`, `fr`); `None` keeps a field. The door is read again.
    pub fn ops_update_organization(
        &self,
        name: Option<String>,
        legal_name: Option<String>,
        country: Option<String>,
        default_locale: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.ops_update_organization(
            name.as_deref(),
            legal_name.as_deref(),
            country.as_deref(),
            default_locale.as_deref(),
        )?)
    }
    /// Sets the name the member goes by, which their teams see (online; their own profile; blank: none). The door is read again.
    pub fn ops_set_display_name(&self, name: String) -> Result<(), Failure> {
        Ok(self.0.ops_set_display_name(&name)?)
    }
    /// The active organization's open invitations (online; owners and admins).
    pub fn ops_invitations(&self) -> Result<Vec<OpsInvitation>, Failure> {
        Ok(self.0.ops_invitations()?.into_iter().collect())
    }
    /// Withdraws an open invitation (online; owners and admins).
    pub fn ops_withdraw_invitation(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_withdraw_invitation(&id)?)
    }
    /// Deletes any record by its kind (`company`, `contact`, `opportunity`, `activity`, `comms_draft`, `comms_log`, `task`, `plan`, `plan_step`, `workflow`, `approval`, `document`, `document_link`, `knowledge`, `entity`, `party`, `account`, `movement`, `holding`, `deal`, `commitment`, `capital_call`, `finance_decision`, `gov_record`, `gov_decision`, `officer`, `shareholder`, `filing`, `notification`) (offline, queued), by the module's delete floor. A document's version is never deleted but with its document; what the server writes is not deleted here.
    pub fn ops_delete_record(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_delete_record(&kind, &id)?)
    }
    /// The member's notifications, newest first (offline).
    pub fn ops_notifications(&self) -> Result<Vec<OpsNotification>, Failure> {
        Ok(self
            .0
            .ops_notifications()?
            .into_iter()
            .map(ops_notification_out)
            .collect())
    }
    /// Marks a notification read (offline, queued).
    pub fn ops_mark_notification_read(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_mark_notification_read(&id)?)
    }
    /// The organization's audit trail, newest first (owners and admins; the latest 200 as the last sync read them).
    pub fn ops_audit_events(&self) -> Result<Vec<OpsAuditEvent>, Failure> {
        Ok(self.0.ops_audit_events()?.into_iter().collect())
    }
    /// Helm's proposals for this member and the organization, newest first, as the last sync read them (settled through Helm).
    pub fn ops_helm_proposals(&self) -> Result<Vec<OpsHelmProposal>, Failure> {
        Ok(self.0.ops_helm_proposals()?.into_iter().collect())
    }
    /// Home as of `now` (RFC 3339 with the member's offset; blank for this moment in UTC): the member's tasks due that day and those late, approvals they may decide, open opportunities, the records changed last, filings due within 30 days or late, unread notifications. From stored rows only, within the member's reach.
    pub fn ops_home(&self, now: String) -> Result<OpsHome, Failure> {
        Ok(ops_home_out(self.0.ops_home(&now)?))
    }
    /// Where Helm thinks on this device: `dutiva`, `device` or `own`.
    pub fn ops_helm_brain(&self) -> Result<String, Failure> {
        Ok(self.0.ops_helm_brain()?)
    }
    /// Chooses where Helm thinks on this device; never synced.
    pub fn set_ops_helm_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_ops_helm_brain(&brain)?)
    }
    /// The member's own model for Helm, if set.
    pub fn ops_helm_own_model(&self) -> Result<Option<OpsOwnModel>, Failure> {
        Ok(self.0.ops_helm_own_model()?)
    }
    /// Keeps the member's own model for Helm (its key, if typed, stays in the vault).
    pub fn set_ops_helm_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_ops_helm_own_model(&url, &model, key)?)
    }
    /// Forgets the member's own model and its key.
    pub fn clear_ops_helm_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_ops_helm_own_model()?)
    }
    /// The models an own address offers ("Find it for me").
    pub fn ops_helm_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_helm_own_probe(&url, key)?)
    }
    /// What this member's Helm is told of: role, tier and tools (online).
    pub fn ops_helm_tools(&self) -> Result<OpsHelmTools, Failure> {
        Ok(self.0.ops_helm_tools()?)
    }
    /// The member's conversations with Helm, newest first (offline).
    pub fn ops_helm_threads(&self) -> Result<Vec<OpsHelmThread>, Failure> {
        Ok(self.0.ops_helm_threads()?.into_iter().collect())
    }
    /// Reads the member's server conversations again (online).
    pub fn ops_helm_refresh_threads(&self) -> Result<Vec<OpsHelmThread>, Failure> {
        Ok(self.0.ops_helm_refresh_threads()?.into_iter().collect())
    }
    /// A conversation's messages as kept here (offline).
    pub fn ops_helm_messages(&self, thread_id: String) -> Result<Vec<OpsHelmMessage>, Failure> {
        Ok(self.0.ops_helm_messages(&thread_id)?.into_iter().collect())
    }
    /// Reads a server conversation's history again (online).
    pub fn ops_helm_history(&self, thread_id: String) -> Result<Vec<OpsHelmMessage>, Failure> {
        Ok(self.0.ops_helm_history(&thread_id)?.into_iter().collect())
    }
    /// Sends the member's words to Helm where he thinks (`dutiva` or `own`), with any files; a crisis turn goes nowhere.
    pub fn ops_helm_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<OpsAttachment>,
    ) -> Result<OpsHelmReply, Failure> {
        Ok(self
            .0
            .ops_helm_send(thread_id.as_deref(), &text, &lang, &files)?)
    }
    /// Asks Helm again for a server conversation's last answer (online).
    pub fn ops_helm_regenerate(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<OpsHelmReply, Failure> {
        Ok(self.0.ops_helm_regenerate(&thread_id, &lang)?)
    }
    /// Undoes the drafts of an assistant turn while each is as written (online); how many went back.
    pub fn ops_helm_undo(&self, thread_id: String, message_id: String) -> Result<u32, Failure> {
        Ok(self.0.ops_helm_undo(&thread_id, &message_id)?)
    }
    /// The member's rating of an assistant turn: 1, -1 (with a reason) or 0 (online).
    pub fn ops_helm_feedback(
        &self,
        thread_id: String,
        message_id: String,
        rating: i32,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .ops_helm_feedback(&thread_id, &message_id, rating, reason)?)
    }
    /// Renames a conversation (a server one online).
    pub fn ops_helm_rename_thread(&self, thread_id: String, title: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_rename_thread(&thread_id, &title)?)
    }
    /// Clears a conversation's messages and keeps it (a server one online).
    pub fn ops_helm_clear_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_clear_thread(&thread_id)?)
    }
    /// Deletes a conversation (a server one online; one kept here is forgotten).
    pub fn ops_helm_delete_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_delete_thread(&thread_id)?)
    }
    /// The turn for a model on this device (or the fixed reply for a crisis turn).
    pub fn ops_helm_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<OpsAttachment>,
    ) -> Result<OpsHelmTurn, Failure> {
        Ok(self
            .0
            .ops_helm_local_turn(thread_id.as_deref(), &text, &lang, &files)?)
    }
    /// Files a reply from this device's model in the conversation kept here.
    pub fn ops_helm_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<OpsHelmReply, Failure> {
        Ok(self
            .0
            .ops_helm_local_answer(thread_id.as_deref(), &text, &reply, &file_names)?)
    }
    /// The proposals waiting for a person, newest first (offline).
    pub fn ops_helm_inbox(&self) -> Result<Vec<OpsHelmProposal>, Failure> {
        Ok(self.0.ops_helm_inbox()?.into_iter().collect())
    }
    /// Confirms one of Helm's proposals (online): the server runs it under the confirmer's session.
    pub fn ops_helm_confirm(&self, proposal_id: String) -> Result<OpsHelmSettled, Failure> {
        Ok(self.0.ops_helm_confirm(&proposal_id)?)
    }
    /// Dismisses one of Helm's proposals (online); nothing runs.
    pub fn ops_helm_dismiss(&self, proposal_id: String) -> Result<OpsHelmSettled, Failure> {
        Ok(self.0.ops_helm_dismiss(&proposal_id)?)
    }
    /// A comms draft from what it is for (online), handed to the member's own mail; nothing transmits.
    pub fn ops_helm_draft_comms(
        &self,
        purpose: String,
        contact_id: Option<String>,
        to_address: Option<String>,
        channel: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        Ok(self.0.ops_helm_draft_comms(
            &purpose,
            contact_id.as_deref(),
            to_address.as_deref(),
            channel.as_deref(),
            &lang,
        )?)
    }
    /// A document draft from its title and a brief (online).
    pub fn ops_helm_draft_document(
        &self,
        title: String,
        brief: String,
        document_kind: Option<String>,
        folder_path: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        Ok(self.0.ops_helm_draft_document(
            &title,
            &brief,
            document_kind.as_deref(),
            folder_path.as_deref(),
            &lang,
        )?)
    }
    /// A proposed plan with its steps from a goal (online).
    pub fn ops_helm_draft_plan(
        &self,
        goal: String,
        title: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        Ok(self.0.ops_helm_draft_plan(&goal, title.as_deref(), &lang)?)
    }
    /// Up to three memories Helm proposes from a conversation (online); drafts until kept.
    pub fn ops_helm_review_memories(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<OpsHelmMemory>, Failure> {
        Ok(self
            .0
            .ops_helm_review_memories(&thread_id, &lang)?
            .into_iter()
            .collect())
    }
    /// Keeps a memory Helm proposed (online).
    pub fn ops_helm_keep_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_keep_memory(&id)?)
    }
    /// Forgets a memory Helm proposed (online).
    pub fn ops_helm_forget_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_forget_memory(&id)?)
    }
    /// The organization's or a module's summary: the server's counts, worded (online).
    pub fn ops_helm_summary(&self, scope: String, lang: String) -> Result<OpsHelmSummary, Failure> {
        Ok(self.0.ops_helm_summary(&scope, &lang)?)
    }
    /// Closes the active organization (its owner, typing its name; online): purged in 30 days unless cancelled.
    pub fn ops_close_organization(&self, confirm_name: String) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_close_organization(&confirm_name)?))
    }
    /// Takes back the active organization's closing (an owner, before its purge; online).
    pub fn ops_cancel_close_organization(&self) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_cancel_close_organization()?))
    }
    /// Deletes the member's Ops account (online), then forgets this device's copy; the organizations it leaves closing.
    pub fn ops_delete_account(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_delete_account()?)
    }
    /// The member's organizations that keep their account (offline): those they alone own while others still belong, open ones only, as the door last read each team. After a `last_owner` refusal the door has just been read again, so these are the ones the server named.
    pub fn ops_delete_account_blockers(&self) -> Result<Vec<OpsMembership>, Failure> {
        Ok(self
            .0
            .ops_delete_account_blockers()?
            .into_iter()
            .map(ops_membership_out)
            .collect())
    }
    /// Every kind of record the organization keeps (the team aside), with its table, the modules that reach it, whether a document may be linked to it or an approval asked of it, and what this member may do with it (offline). The app asks this instead of keeping a list.
    pub fn ops_record_kinds(&self) -> Result<Vec<OpsRecordKind>, Failure> {
        Ok(self.0.ops_record_kinds()?.into_iter().collect())
    }
    /// The stored records of a table the member reaches, each with what a person would call it, by that title (offline): what a link or an approval offers. A merged contact is left out.
    pub fn ops_records_of(&self, table: String) -> Result<Vec<OpsRecordRef>, Failure> {
        Ok(self.0.ops_records_of(&table)?.into_iter().collect())
    }
    /// What a person would call a stored record of `table`, if it is here and the member reaches it (offline): an approval's subject, a link.
    pub fn ops_record_title(&self, table: String, id: String) -> Result<Option<String>, Failure> {
        Ok(self.0.ops_record_title(&table, &id)?)
    }
    /// Everything the member reaches in the active organization, from the device's copy as of the last sync and what waits to be sent, as one JSON document (offline): the organization's profile, the member, the team, each module's records by table (money as exact decimal text beside its currency, dates as stored), their notifications, and the trail for owners and admins. No other organization's rows, no key or token. The trail's `export` row goes on the next sync. `lang` (`fr`, else English) words the note.
    pub fn ops_export(&self, lang: String) -> Result<String, Failure> {
        Ok(self.0.ops_export(&lang)?)
    }
    /// Each table the member reaches that holds a record, as one CSV file (`crm_companies.csv`; offline; RFC 4180, a header of every column, `id` first; a list or an object as its JSON): the same rows as [`Core::ops_export`], one export for the trail.
    pub fn ops_export_csv(&self) -> Result<Vec<OpsExportFile>, Failure> {
        Ok(self.0.ops_export_csv()?.into_iter().collect())
    }
    /// The organization's companies, by name (offline).
    pub fn ops_companies(&self) -> Result<Vec<OpsCompany>, Failure> {
        Ok(self
            .0
            .ops_companies()?
            .into_iter()
            .map(ops_company_out)
            .collect())
    }
    /// Saves a company (offline, queued).
    pub fn ops_save_company(&self, c: OpsCompany) -> Result<String, Failure> {
        Ok(self.0.ops_save_company(&ops_company_in(c))?)
    }
    /// The organization's contacts, by name (offline); merged ones are kept as history, not listed.
    pub fn ops_contacts(&self) -> Result<Vec<OpsContact>, Failure> {
        Ok(self
            .0
            .ops_contacts()?
            .into_iter()
            .map(ops_contact_out)
            .collect())
    }
    /// Saves a contact (offline, queued); its dedupe key is made here and another unmerged contact with the same one is refused.
    pub fn ops_save_contact(&self, c: OpsContact) -> Result<String, Failure> {
        Ok(self.0.ops_save_contact(&ops_contact_in(c))?)
    }
    /// Merges a contact into another (offline, queued): `from` points at `into` and its activities move there. Nothing is deleted.
    pub fn ops_merge_contact(&self, from: String, into: String) -> Result<(), Failure> {
        Ok(self.0.ops_merge_contact(&from, &into)?)
    }
    /// The organization's opportunities, newest first (offline).
    pub fn ops_opportunities(&self) -> Result<Vec<OpsOpportunity>, Failure> {
        Ok(self
            .0
            .ops_opportunities()?
            .into_iter()
            .map(ops_opportunity_out)
            .collect())
    }
    /// Saves an opportunity (offline, queued). Its stage moves among `lead`, `qualified` and `proposal`, then to `won` or `lost`, which stay; `closed_at` is stamped on closing; a reason only when lost.
    pub fn ops_save_opportunity(&self, o: OpsOpportunity) -> Result<String, Failure> {
        Ok(self.0.ops_save_opportunity(&ops_opportunity_in(o))?)
    }
    /// The organization's activities, latest first (offline).
    pub fn ops_activities(&self) -> Result<Vec<OpsActivity>, Failure> {
        Ok(self
            .0
            .ops_activities()?
            .into_iter()
            .map(ops_activity_out)
            .collect())
    }
    /// Logs an activity (offline, queued); its links must be stored here.
    pub fn ops_save_activity(&self, a: OpsActivity) -> Result<String, Failure> {
        Ok(self.0.ops_save_activity(&ops_activity_in(a))?)
    }
    /// The organization's comms drafts, newest first (offline).
    pub fn ops_comms_drafts(&self) -> Result<Vec<OpsCommsDraft>, Failure> {
        Ok(self
            .0
            .ops_comms_drafts()?
            .into_iter()
            .map(ops_comms_draft_out)
            .collect())
    }
    /// Saves a comms draft (offline, queued): `draft ⇄ approved`, or `dismissed`. A recorded or dismissed draft is final; `sent_recorded` comes only from [`Core::ops_record_comms_sent`].
    pub fn ops_save_comms_draft(&self, d: OpsCommsDraft) -> Result<String, Failure> {
        Ok(self.0.ops_save_comms_draft(&ops_comms_draft_in(d))?)
    }
    /// The `mailto:` that hands a draft to the member's own mail, to its `to_address` (blank: the person picks), in `lang`'s words (the other language's when those are blank). Ops never sends.
    pub fn ops_comms_mailto(&self, id: String, lang: String) -> Result<String, Failure> {
        Ok(self.0.ops_comms_mailto(&id, &lang)?)
    }
    /// Records that a draft went out, as the member attests (now, or the time given): `sent_recorded`, final.
    pub fn ops_record_comms_sent(&self, id: String, at: Option<String>) -> Result<(), Failure> {
        Ok(self.0.ops_record_comms_sent(&id, at.as_deref())?)
    }
    /// The organization's comms log, latest first (offline).
    pub fn ops_comms_log(&self) -> Result<Vec<OpsCommsLog>, Failure> {
        Ok(self
            .0
            .ops_comms_log()?
            .into_iter()
            .map(ops_comms_log_out)
            .collect())
    }
    /// Logs a correspondence (offline, queued).
    pub fn ops_save_comms_log(&self, l: OpsCommsLog) -> Result<String, Failure> {
        Ok(self.0.ops_save_comms_log(&ops_comms_log_in(l))?)
    }
    /// The tasks, with `overdue` as of now (offline): open ones by due date, then the closed.
    pub fn ops_tasks(&self) -> Result<Vec<OpsTask>, Failure> {
        Ok(self.0.ops_tasks()?.into_iter().map(ops_task_out).collect())
    }
    /// Saves a task (offline, queued). A new one is open, in progress or blocked; done and cancelled are final.
    pub fn ops_save_task(&self, t: OpsTask) -> Result<String, Failure> {
        Ok(self.0.ops_save_task(&ops_task_in(t))?)
    }
    /// Moves a task to another status (offline, queued), as a save would.
    pub fn ops_set_task_status(&self, id: String, status: String) -> Result<(), Failure> {
        Ok(self.0.ops_set_task_status(&id, &status)?)
    }
    /// The plans, newest first (offline).
    pub fn ops_plans(&self) -> Result<Vec<OpsPlan>, Failure> {
        Ok(self.0.ops_plans()?.into_iter().map(ops_plan_out).collect())
    }
    /// Saves a plan (offline, queued): `draft ⇄ proposed`, `active → completed`, anything but archived to `archived`. Activating is [`Core::ops_activate_plan`].
    pub fn ops_save_plan(&self, p: OpsPlan) -> Result<String, Failure> {
        Ok(self.0.ops_save_plan(&ops_plan_in(p))?)
    }
    /// Activates a draft or proposed plan starting on `start` (`YYYY-MM-DD`): each step becomes a task, due `offset_days` after the start, assigned to its default, sourced to the step. Its id.
    pub fn ops_activate_plan(&self, id: String, start: String) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_activate_plan(&id, &start)?)
    }
    /// A plan's steps, in order (offline).
    pub fn ops_plan_steps(&self, plan_id: String) -> Result<Vec<OpsPlanStep>, Failure> {
        Ok(self
            .0
            .ops_plan_steps(&plan_id)?
            .into_iter()
            .map(ops_plan_step_out)
            .collect())
    }
    /// Saves a plan's step (offline, queued); a new one at position 0 goes after the last. Two steps never share a place.
    pub fn ops_save_plan_step(&self, s: OpsPlanStep) -> Result<String, Failure> {
        Ok(self.0.ops_save_plan_step(&ops_plan_step_in(s))?)
    }
    /// Moves a step to `position` (from 1; past the end is the end) and renumbers its plan 1, 2, 3… (offline, queued).
    pub fn ops_move_plan_step(&self, id: String, position: u32) -> Result<(), Failure> {
        Ok(self.0.ops_move_plan_step(&id, position)?)
    }
    /// The workflows, by title (offline).
    pub fn ops_workflows(&self) -> Result<Vec<OpsWorkflow>, Failure> {
        Ok(self
            .0
            .ops_workflows()?
            .into_iter()
            .map(ops_workflow_out)
            .collect())
    }
    /// Saves a workflow (offline, queued): its steps in order, its recurrence, whether it fires.
    pub fn ops_save_workflow(&self, w: OpsWorkflow) -> Result<String, Failure> {
        Ok(self.0.ops_save_workflow(&ops_workflow_in(w))?)
    }
    /// The workflows' latest runs, newest first, as the server wrote them.
    pub fn ops_workflow_runs(&self) -> Result<Vec<OpsWorkflowRun>, Failure> {
        Ok(self.0.ops_workflow_runs()?.into_iter().collect())
    }
    /// Fires an active workflow by hand (online; Work's write; `ops_start_workflow`), about one linkable record or none: what waits is sent first, then the server writes the run and an open task per step, sourced to the run, which are read back. The run's id.
    pub fn ops_start_workflow(
        &self,
        workflow_id: String,
        subject_type: Option<String>,
        subject_id: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self.0.ops_start_workflow(
            &workflow_id,
            subject_type.as_deref(),
            subject_id.as_deref(),
        )?)
    }
    /// The approvals, pending first, then newest (offline).
    pub fn ops_approvals(&self) -> Result<Vec<OpsApproval>, Failure> {
        Ok(self
            .0
            .ops_approvals()?
            .into_iter()
            .map(ops_approval_out)
            .collect())
    }
    /// Asks for an approval of a record (offline, queued): pending, the member its requester. A subject the member reaches must be stored here. Its id.
    pub fn ops_request_approval(
        &self,
        subject_type: String,
        subject_id: String,
        note: String,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .ops_request_approval(&subject_type, &subject_id, &note)?)
    }
    /// Decides a pending approval, once (offline, queued): a manager or above who isn't its requester; stamped with who and when.
    pub fn ops_decide_approval(
        &self,
        id: String,
        approve: bool,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self.0.ops_decide_approval(&id, approve, &note)?)
    }
    /// The documents, the latest changed first (offline).
    pub fn ops_documents(&self) -> Result<Vec<OpsDocument>, Failure> {
        Ok(self
            .0
            .ops_documents()?
            .into_iter()
            .map(ops_document_out)
            .collect())
    }
    /// Saves a document's details (offline, queued); its versions come from [`Core::ops_add_document_version`].
    pub fn ops_save_document(&self, d: OpsDocument) -> Result<String, Failure> {
        Ok(self.0.ops_save_document(&ops_document_in(d))?)
    }
    /// A document's versions, by number (offline).
    pub fn ops_document_versions(
        &self,
        document_id: String,
    ) -> Result<Vec<OpsDocumentVersion>, Failure> {
        Ok(self
            .0
            .ops_document_versions(&document_id)?
            .into_iter()
            .map(ops_document_version_out)
            .collect())
    }
    /// Adds a version to a document (offline, queued): numbered after the last, at `storage_path` (blank: the organization's place for it), its text kept with it (at most 1 MiB) and its hash computed here; it becomes the document's current version. Its id.
    pub fn ops_add_document_version(
        &self,
        document_id: String,
        storage_path: String,
        content: String,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .ops_add_document_version(&document_id, &storage_path, &content)?)
    }
    /// Other documents with the same content as this one (a warning; never merged).
    pub fn ops_document_duplicates(&self, id: String) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_document_duplicates(&id)?)
    }
    /// The links from documents to records (offline).
    pub fn ops_document_links(&self) -> Result<Vec<OpsDocumentLink>, Failure> {
        Ok(self
            .0
            .ops_document_links()?
            .into_iter()
            .map(ops_document_link_out)
            .collect())
    }
    /// The documents linked to a record (offline): records surface their documents by link.
    pub fn ops_documents_for(
        &self,
        entity_type: String,
        entity_id: String,
    ) -> Result<Vec<OpsDocument>, Failure> {
        Ok(self
            .0
            .ops_documents_for(&entity_type, &entity_id)?
            .into_iter()
            .map(ops_document_out)
            .collect())
    }
    /// Links a document to a record (offline, queued), once.
    pub fn ops_save_document_link(&self, l: OpsDocumentLink) -> Result<String, Failure> {
        Ok(self.0.ops_save_document_link(&ops_document_link_in(l))?)
    }
    /// The knowledge entries, by title (offline).
    pub fn ops_knowledge(&self) -> Result<Vec<OpsKnowledgeEntry>, Failure> {
        Ok(self
            .0
            .ops_knowledge()?
            .into_iter()
            .map(ops_knowledge_entry_out)
            .collect())
    }
    /// Saves a knowledge entry (offline, queued); nothing returns to draft.
    pub fn ops_save_knowledge(&self, k: OpsKnowledgeEntry) -> Result<String, Failure> {
        Ok(self.0.ops_save_knowledge(&ops_knowledge_entry_in(k))?)
    }
    /// Marks a knowledge entry reviewed now (offline, queued).
    pub fn ops_mark_knowledge_reviewed(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_mark_knowledge_reviewed(&id)?)
    }
    /// The entities, by legal name (offline).
    pub fn ops_entities(&self) -> Result<Vec<OpsEntity>, Failure> {
        Ok(self
            .0
            .ops_entities()?
            .into_iter()
            .map(ops_entity_out)
            .collect())
    }
    /// Saves an entity (offline, queued); its parent never makes a cycle.
    pub fn ops_save_entity(&self, e: OpsEntity) -> Result<String, Failure> {
        Ok(self.0.ops_save_entity(&ops_entity_in(e))?)
    }
    /// The parties, by name (offline).
    pub fn ops_parties(&self) -> Result<Vec<OpsParty>, Failure> {
        Ok(self
            .0
            .ops_parties()?
            .into_iter()
            .map(ops_party_out)
            .collect())
    }
    /// Saves a party (offline, queued). Its CRM company, when the member reaches relationships, must be stored here.
    pub fn ops_save_party(&self, p: OpsParty) -> Result<String, Failure> {
        Ok(self.0.ops_save_party(&ops_party_in(p))?)
    }
    /// The accounts, by name (offline).
    pub fn ops_accounts(&self) -> Result<Vec<OpsAccount>, Failure> {
        Ok(self
            .0
            .ops_accounts()?
            .into_iter()
            .map(ops_account_out)
            .collect())
    }
    /// Saves an account (offline, queued); its currency is fixed once it has movements.
    pub fn ops_save_account(&self, a: OpsAccount) -> Result<String, Failure> {
        Ok(self.0.ops_save_account(&ops_account_in(a))?)
    }
    /// The movements, latest booked first (offline).
    pub fn ops_movements(&self) -> Result<Vec<OpsMovement>, Failure> {
        Ok(self
            .0
            .ops_movements()?
            .into_iter()
            .map(ops_movement_out)
            .collect())
    }
    /// Books a movement (offline, queued): signed, never zero, in its account's currency.
    pub fn ops_save_movement(&self, m: OpsMovement) -> Result<String, Failure> {
        Ok(self.0.ops_save_movement(&ops_movement_in(m))?)
    }
    /// An account's balance: the exact sum of its stored movements, in its currency (offline). A record, not a ledger: what was booked here.
    pub fn ops_account_balance(&self, account_id: String) -> Result<String, Failure> {
        Ok(self.0.ops_account_balance(&account_id)?)
    }
    /// Every account's balance at once (offline): the exact sum of each one's stored movements, in its currency, for each account the member reaches.
    pub fn ops_account_balances(&self) -> Result<Vec<OpsAccountBalance>, Failure> {
        Ok(self.0.ops_account_balances()?.into_iter().collect())
    }
    /// The holdings (offline).
    pub fn ops_holdings(&self) -> Result<Vec<OpsHolding>, Failure> {
        Ok(self
            .0
            .ops_holdings()?
            .into_iter()
            .map(ops_holding_out)
            .collect())
    }
    /// Saves a holding (offline, queued); its position's amounts exact.
    pub fn ops_save_holding(&self, h: OpsHolding) -> Result<String, Failure> {
        Ok(self.0.ops_save_holding(&ops_holding_in(h))?)
    }
    /// The deals, newest first (offline).
    pub fn ops_deals(&self) -> Result<Vec<OpsDeal>, Failure> {
        Ok(self.0.ops_deals()?.into_iter().map(ops_deal_out).collect())
    }
    /// Saves a deal (offline, queued): its stage moves among the open ones or to `closed` or `passed`, which stay.
    pub fn ops_save_deal(&self, d: OpsDeal) -> Result<String, Failure> {
        Ok(self.0.ops_save_deal(&ops_deal_in(d))?)
    }
    /// The commitments, each with `called` the exact sum of its received calls (offline).
    pub fn ops_commitments(&self) -> Result<Vec<OpsCommitment>, Failure> {
        Ok(self
            .0
            .ops_commitments()?
            .into_iter()
            .map(ops_commitment_out)
            .collect())
    }
    /// Saves a commitment (offline, queued). `called` is never sent; the commitment can't drop below what has been received, nor change currency once called.
    pub fn ops_save_commitment(&self, c: OpsCommitment) -> Result<String, Failure> {
        Ok(self.0.ops_save_commitment(&ops_commitment_in(c))?)
    }
    /// The capital calls, by due day (offline).
    pub fn ops_capital_calls(&self) -> Result<Vec<OpsCapitalCall>, Failure> {
        Ok(self
            .0
            .ops_capital_calls()?
            .into_iter()
            .map(ops_capital_call_out)
            .collect())
    }
    /// Saves a capital call (offline, queued) in its commitment's currency; received, it is dated and counts toward `called`, which may not pass `committed`.
    pub fn ops_save_capital_call(&self, c: OpsCapitalCall) -> Result<String, Failure> {
        Ok(self.0.ops_save_capital_call(&ops_capital_call_in(c))?)
    }
    /// The decision journal, latest first (offline).
    pub fn ops_finance_decisions(&self) -> Result<Vec<OpsFinanceDecision>, Failure> {
        Ok(self
            .0
            .ops_finance_decisions()?
            .into_iter()
            .map(ops_finance_decision_out)
            .collect())
    }
    /// Writes a decision journal entry (offline, queued), in the member's own words.
    pub fn ops_save_finance_decision(&self, d: OpsFinanceDecision) -> Result<String, Failure> {
        Ok(self
            .0
            .ops_save_finance_decision(&ops_finance_decision_in(d))?)
    }
    /// The minute book, latest first (offline).
    pub fn ops_gov_records(&self) -> Result<Vec<OpsGovRecord>, Failure> {
        Ok(self
            .0
            .ops_gov_records()?
            .into_iter()
            .map(ops_gov_record_out)
            .collect())
    }
    /// Saves a minute-book record (offline, queued): `draft → final → archived`; a final one never returns to draft.
    pub fn ops_save_gov_record(&self, r: OpsGovRecord) -> Result<String, Failure> {
        Ok(self.0.ops_save_gov_record(&ops_gov_record_in(r))?)
    }
    /// The governance decisions, latest first (offline).
    pub fn ops_gov_decisions(&self) -> Result<Vec<OpsGovDecision>, Failure> {
        Ok(self
            .0
            .ops_gov_decisions()?
            .into_iter()
            .map(ops_gov_decision_out)
            .collect())
    }
    /// Saves a governance decision (offline, queued).
    pub fn ops_save_gov_decision(&self, d: OpsGovDecision) -> Result<String, Failure> {
        Ok(self.0.ops_save_gov_decision(&ops_gov_decision_in(d))?)
    }
    /// The directors and officers (offline): serving ones first.
    pub fn ops_officers(&self) -> Result<Vec<OpsOfficer>, Failure> {
        Ok(self
            .0
            .ops_officers()?
            .into_iter()
            .map(ops_officer_out)
            .collect())
    }
    /// Saves a director or officer (offline, queued); a resignation is not before the appointment.
    pub fn ops_save_officer(&self, o: OpsOfficer) -> Result<String, Failure> {
        Ok(self.0.ops_save_officer(&ops_officer_in(o))?)
    }
    /// The shareholders, largest holding first (offline).
    pub fn ops_shareholders(&self) -> Result<Vec<OpsShareholder>, Failure> {
        Ok(self
            .0
            .ops_shareholders()?
            .into_iter()
            .map(ops_shareholder_out)
            .collect())
    }
    /// Saves a shareholding (offline, queued); the count is exact.
    pub fn ops_save_shareholder(&self, h: OpsShareholder) -> Result<String, Failure> {
        Ok(self.0.ops_save_shareholder(&ops_shareholder_in(h))?)
    }
    /// The filings, by due day (offline).
    pub fn ops_filings(&self) -> Result<Vec<OpsFiling>, Failure> {
        Ok(self
            .0
            .ops_filings()?
            .into_iter()
            .map(ops_filing_out)
            .collect())
    }
    /// Saves a filing (offline, queued). A new one is `upcoming` (blank) or `filed` (on `filed_at`, today when blank); a held one keeps its status, which only the sweep moves by date ([`Core::ops_mark_filing_filed`] records it filed, [`Core::ops_unfile_filing`] takes that back); a filed one is edited only once taken back.
    pub fn ops_save_filing(&self, f: OpsFiling) -> Result<String, Failure> {
        Ok(self.0.ops_save_filing(&ops_filing_in(f))?)
    }
    /// Takes back a filing's filed mark (offline, queued): `upcoming` again, its filed day cleared; the sweep re-dates it on its next pass.
    pub fn ops_unfile_filing(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_unfile_filing(&id)?)
    }
    /// Records a filing filed, on `on` (today when blank): a member's record that it was filed, not a certification. Final.
    pub fn ops_mark_filing_filed(&self, id: String, on: Option<String>) -> Result<(), Failure> {
        Ok(self.0.ops_mark_filing_filed(&id, on.as_deref())?)
    }
    /// (only the kinds it lowers).
    pub fn ops_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.ops_agent_ceiling()?)
    }
    /// (`unknown_kind`, `unknown_level`); the product's `not_allowed`.
    pub fn ops_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.ops_set_agent_ceiling(&caps)?)
    }
}

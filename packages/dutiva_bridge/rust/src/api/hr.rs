//! Dutiva HR's product surface (ADR-0031): organization, records, documents,
//! hiring, analytics, compliance, support, Advisor, and shared
//! account/sync/assistant services. It adapts the owned `dutiva_core::HrCore`;
//! no rule lives here.

use crate::api::core::{
    AgentCap, AgentProposal, AgentRun, AgentSettings, Failure, FailureKind, HrActionOutcome,
    HrAdvisorMessage, HrAdvisorReply, HrAdvisorThread, HrAdvisorTurn, HrAnalytics, HrAnswer,
    HrApplication, HrAssessment, HrAttachment, HrCase, HrCaseNote, HrClosingOrganization,
    HrDeadline, HrDocContext, HrDocument, HrDocumentDetail, HrDoor, HrExportFile, HrFieldValue,
    HrFinding, HrFlowRun, HrFlowSummary, HrGenericRecord, HrGuide, HrGuideSummary, HrInvitation,
    HrLawUpdate, HrMembership, HrMemoryFact, HrModelProvider, HrModelRoute, HrNewDocument,
    HrNotification, HrObligation, HrOrganization, HrOvertimePay, HrOwnModel, HrPerson, HrPolicy,
    HrRecordSpec, HrRendered, HrScore, HrScoreSnapshot, HrSigner, HrSigningPackage, HrStoredExport,
    HrTask, HrTeamMember, HrTemplateCategory, HrTemplateQuestion, HrTemplateSummary,
    HrTerminationPay, HrTicket, SyncResult, hr_analytics_out, hr_application_out, hr_case_in,
    hr_case_out, hr_door, hr_finding_in, hr_finding_out, hr_membership, hr_note_out,
    hr_obligation_in, hr_obligation_out, hr_overtime, hr_person_in, hr_person_out, hr_policy_in,
    hr_policy_out, hr_stored_export_out, hr_task_in, hr_task_out, hr_termination,
};
use flutter_rust_bridge::frb;
use std::path::Path;

/// Dutiva HR's product core object.
#[frb(opaque)]
pub struct HrCore(dutiva_core::HrCore);

impl HrCore {
    /// Opens Dutiva HR against its Supabase project: the member's
    /// organizations and their workspace in a vault of their own.
    pub fn open_hr(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<HrCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::HrCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(HrCore)
            .map_err(Into::into)
    }

    /// HR's door (online): claims any waiting invitation, then reads the
    /// member's organizations. Run after sign-in.
    #[cfg(feature = "hr")]
    pub fn hr_door(&self) -> Result<HrDoor, Failure> {
        Ok(hr_door(self.0.hr_door()?))
    }

    /// Creates the member's organization (self-serve) and lets them in.
    /// `Rejected("waitlist")` or `Rejected("capacity_reached")` when the
    /// platform is full.
    #[cfg(feature = "hr")]
    pub fn hr_create_organization(
        &self,
        name: String,
        legal_name: Option<String>,
    ) -> Result<HrDoor, Failure> {
        Ok(hr_door(self.0.hr_create_organization(&name, legal_name)?))
    }

    /// Asks to delete the active organization (online; its owner only),
    /// typing its name. It closes to every member at once and is purged in
    /// 30 days unless an owner keeps it; the door as it now stands.
    #[cfg(feature = "hr")]
    pub fn hr_close_organization(&self, confirm_name: String) -> Result<HrDoor, Failure> {
        Ok(hr_door(self.0.hr_close_organization(&confirm_name)?))
    }

    /// The organizations the signed-in person owns and asked to delete.
    #[cfg(feature = "hr")]
    pub fn hr_closing_organizations(&self) -> Result<Vec<HrClosingOrganization>, Failure> {
        Ok(self.0.hr_closing_organizations()?)
    }

    /// Keeps an organization its owner asked to delete, before its purge.
    #[cfg(feature = "hr")]
    pub fn hr_keep_organization(&self, organization_id: String) -> Result<HrDoor, Failure> {
        Ok(hr_door(self.0.hr_keep_organization(&organization_id)?))
    }

    /// Leaves the active organization (online); the door as it now stands.
    /// `InvalidHr("last_owner")` for its only owner.
    #[cfg(feature = "hr")]
    pub fn hr_leave_organization(&self) -> Result<HrDoor, Failure> {
        Ok(hr_door(self.0.hr_leave_organization()?))
    }

    /// The open cases' and tasks' due dates, soonest first (offline).
    #[cfg(feature = "hr")]
    pub fn hr_deadlines(&self) -> Result<Vec<HrDeadline>, Failure> {
        Ok(self.0.hr_deadlines()?)
    }

    /// The member's organizations, as last read.
    #[cfg(feature = "hr")]
    pub fn hr_memberships(&self) -> Result<Vec<HrMembership>, Failure> {
        Ok(self
            .0
            .hr_memberships()?
            .into_iter()
            .map(hr_membership)
            .collect())
    }

    /// The organization the member is working in.
    #[cfg(feature = "hr")]
    pub fn hr_active_membership(&self) -> Result<Option<HrMembership>, Failure> {
        Ok(self.0.hr_active_membership()?.map(hr_membership))
    }

    /// Works in another of the member's organizations.
    #[cfg(feature = "hr")]
    pub fn set_hr_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_hr_active_organization(&organization_id)?)
    }

    /// The team, by name.
    #[cfg(feature = "hr")]
    pub fn hr_people(&self) -> Result<Vec<HrPerson>, Failure> {
        Ok(self.0.hr_people()?.into_iter().map(hr_person_out).collect())
    }

    /// Who may manage a person (empty id for someone new), by name.
    #[cfg(feature = "hr")]
    pub fn hr_manager_choices(&self, person_id: String) -> Result<Vec<HrPerson>, Failure> {
        Ok(self
            .0
            .hr_manager_choices(&person_id)?
            .into_iter()
            .map(hr_person_out)
            .collect())
    }

    /// Adds (empty id) or changes a person; returns the id.
    #[cfg(feature = "hr")]
    pub fn hr_save_person(&self, person: HrPerson) -> Result<String, Failure> {
        Ok(self.0.hr_save_person(hr_person_in(person))?)
    }

    /// The cases: open ones first, resolved at the end.
    #[cfg(feature = "hr")]
    pub fn hr_cases(&self) -> Result<Vec<HrCase>, Failure> {
        Ok(self.0.hr_cases()?.into_iter().map(hr_case_out).collect())
    }

    /// Opens (empty id) or changes a case; returns the id.
    #[cfg(feature = "hr")]
    pub fn hr_save_case(&self, case: HrCase) -> Result<String, Failure> {
        Ok(self.0.hr_save_case(hr_case_in(case))?)
    }

    /// A case's notes, oldest first.
    #[cfg(feature = "hr")]
    pub fn hr_case_notes(&self, case_id: String) -> Result<Vec<HrCaseNote>, Failure> {
        Ok(self
            .0
            .hr_case_notes(&case_id)?
            .into_iter()
            .map(hr_note_out)
            .collect())
    }

    /// Adds a note to a case; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_add_case_note(&self, case_id: String, body: String) -> Result<String, Failure> {
        Ok(self.0.hr_add_case_note(&case_id, &body)?)
    }

    /// The tasks: unfinished first by due date, then the rest.
    #[cfg(feature = "hr")]
    pub fn hr_tasks(&self) -> Result<Vec<HrTask>, Failure> {
        Ok(self.0.hr_tasks()?.into_iter().map(hr_task_out).collect())
    }

    /// Adds (empty id) or changes a task; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_save_task(&self, task: HrTask) -> Result<String, Failure> {
        Ok(self.0.hr_save_task(hr_task_in(task))?)
    }

    /// The policies, by name.
    #[cfg(feature = "hr")]
    pub fn hr_policies(&self) -> Result<Vec<HrPolicy>, Failure> {
        Ok(self
            .0
            .hr_policies()?
            .into_iter()
            .map(hr_policy_out)
            .collect())
    }

    /// Adds or changes a policy; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_save_policy(&self, policy: HrPolicy) -> Result<String, Failure> {
        Ok(self.0.hr_save_policy(hr_policy_in(policy))?)
    }

    /// The findings: open first, most severe first.
    #[cfg(feature = "hr")]
    pub fn hr_findings(&self) -> Result<Vec<HrFinding>, Failure> {
        Ok(self
            .0
            .hr_findings()?
            .into_iter()
            .map(hr_finding_out)
            .collect())
    }

    /// Adds or changes a finding; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_save_finding(&self, finding: HrFinding) -> Result<String, Failure> {
        Ok(self.0.hr_save_finding(hr_finding_in(finding))?)
    }

    /// The obligations, by when they are next due.
    #[cfg(feature = "hr")]
    pub fn hr_obligations(&self) -> Result<Vec<HrObligation>, Failure> {
        Ok(self
            .0
            .hr_obligations()?
            .into_iter()
            .map(hr_obligation_out)
            .collect())
    }

    /// Adds or changes an obligation; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_save_obligation(&self, obligation: HrObligation) -> Result<String, Failure> {
        Ok(self.0.hr_save_obligation(hr_obligation_in(obligation))?)
    }

    /// HR's compliance score now, from the device's copy.
    #[cfg(feature = "hr")]
    pub fn hr_compliance_score(&self) -> Result<HrScore, Failure> {
        Ok(self.0.hr_compliance_score()?)
    }

    /// The score by month as the server recorded it, newest first.
    #[cfg(feature = "hr")]
    pub fn hr_score_history(&self) -> Result<Vec<HrScoreSnapshot>, Failure> {
        Ok(self.0.hr_score_history()?)
    }

    /// The member's notifications, newest first.
    #[cfg(feature = "hr")]
    pub fn hr_notifications(&self) -> Result<Vec<HrNotification>, Failure> {
        Ok(self.0.hr_notifications()?)
    }

    /// Marks one notification read (online), or every one with none.
    #[cfg(feature = "hr")]
    pub fn hr_mark_notifications_read(&self, id: Option<String>) -> Result<(), Failure> {
        Ok(self.0.hr_mark_notifications_read(id.as_deref())?)
    }

    /// Where the Advisor thinks on this device: `dutiva`, `device` or `own`.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_brain(&self) -> Result<String, Failure> {
        Ok(self.0.hr_advisor_brain()?)
    }

    /// Chooses where the Advisor thinks.
    #[cfg(feature = "hr")]
    pub fn set_hr_advisor_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_hr_advisor_brain(&brain)?)
    }

    /// The member's own model, if one is kept.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_own_model(&self) -> Result<Option<HrOwnModel>, Failure> {
        Ok(self.0.hr_advisor_own_model()?)
    }

    /// Keeps the member's own model (`key`: `Some("")` forgets it).
    #[cfg(feature = "hr")]
    pub fn set_hr_advisor_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_hr_advisor_own_model(&url, &model, key)?)
    }

    /// Forgets the member's own model and its key.
    #[cfg(feature = "hr")]
    pub fn clear_hr_advisor_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_hr_advisor_own_model()?)
    }

    /// The models an address serves.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.hr_advisor_own_probe(&url, key)?)
    }

    /// The member's conversations, newest first.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_threads(&self) -> Result<Vec<HrAdvisorThread>, Failure> {
        Ok(self.0.hr_advisor_threads()?)
    }

    /// One conversation's messages, oldest first, each reply with what it
    /// showed when it came.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_messages(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<HrAdvisorMessage>, Failure> {
        Ok(self.0.hr_advisor_messages(&thread_id, &lang)?)
    }

    /// Sends the member's words where the Advisor thinks (`dutiva` or
    /// `own`); a crisis turn is answered with the fixed reply.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<HrAdvisorReply, Failure> {
        Ok(self.0.hr_advisor_send(thread_id.as_deref(), &text, &lang)?)
    }

    /// Builds a turn for a model on this device.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<HrAdvisorTurn, Failure> {
        Ok(self
            .0
            .hr_advisor_local_turn(thread_id.as_deref(), &text, &lang)?)
    }

    /// Files a device model's reply, kept on this device only.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
    ) -> Result<HrAdvisorReply, Failure> {
        Ok(self
            .0
            .hr_advisor_local_answer(thread_id.as_deref(), &text, &reply)?)
    }

    /// Deletes one conversation: here, or on the server first (online).
    #[cfg(feature = "hr")]
    pub fn forget_hr_advisor_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_hr_advisor_thread(&thread_id)?)
    }

    /// Names a conversation on this device; an empty name goes back to
    /// its first words.
    #[cfg(feature = "hr")]
    pub fn rename_hr_advisor_thread(
        &self,
        thread_id: String,
        title: String,
    ) -> Result<(), Failure> {
        Ok(self.0.rename_hr_advisor_thread(&thread_id, &title)?)
    }

    /// The organization's documents.
    #[cfg(feature = "hr")]
    pub fn hr_documents(&self, lang: String) -> Result<Vec<HrDocument>, Failure> {
        Ok(self.0.hr_documents(&lang)?)
    }

    /// One document, its current version drawn, its trail and signers.
    #[cfg(feature = "hr")]
    pub fn hr_document(&self, id: String, lang: String) -> Result<HrDocumentDetail, Failure> {
        Ok(self.0.hr_document(&id, &lang)?)
    }

    /// Makes a document from a template; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_create_document(&self, new: HrNewDocument) -> Result<String, Failure> {
        Ok(self.0.hr_create_document(&new)?)
    }

    /// Approves a draft.
    #[cfg(feature = "hr")]
    pub fn hr_approve_document(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_approve_document(&id)?)
    }

    /// Archives a document.
    #[cfg(feature = "hr")]
    pub fn hr_archive_document(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_archive_document(&id)?)
    }

    /// Sends an approved document for signature (online).
    #[cfg(feature = "hr")]
    pub fn hr_send_for_signature(
        &self,
        id: String,
        signers: Vec<HrSigner>,
        lang: String,
    ) -> Result<(), Failure> {
        Ok(self.0.hr_send_for_signature(&id, &signers, &lang)?)
    }

    /// Takes a document back from its signers (online).
    #[cfg(feature = "hr")]
    pub fn hr_void_signature(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_void_signature(&id)?)
    }

    /// Starts a workflow run, kept on this device.
    #[cfg(feature = "hr")]
    pub fn hr_flow_start(&self, slug: String, lang: String) -> Result<HrFlowRun, Failure> {
        Ok(self.0.hr_flow_start(&slug, &lang)?)
    }

    /// A run, where it stands.
    #[cfg(feature = "hr")]
    pub fn hr_flow_run(&self, id: String, lang: String) -> Result<HrFlowRun, Failure> {
        Ok(self.0.hr_flow_run(&id, &lang)?)
    }

    /// The runs on this device, newest first.
    #[cfg(feature = "hr")]
    pub fn hr_flow_runs(&self, lang: String) -> Result<Vec<HrFlowRun>, Failure> {
        Ok(self.0.hr_flow_runs(&lang)?)
    }

    /// Answers the step a run is at.
    #[cfg(feature = "hr")]
    pub fn hr_flow_answer(
        &self,
        id: String,
        answer: Option<String>,
        lang: String,
    ) -> Result<HrFlowRun, Failure> {
        Ok(self.0.hr_flow_answer(&id, answer, &lang)?)
    }

    /// Goes back one step.
    #[cfg(feature = "hr")]
    pub fn hr_flow_back(&self, id: String, lang: String) -> Result<HrFlowRun, Failure> {
        Ok(self.0.hr_flow_back(&id, &lang)?)
    }

    /// Forgets a run.
    #[cfg(feature = "hr")]
    pub fn forget_hr_flow_run(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.forget_hr_flow_run(&id)?)
    }

    /// The law changes Dutiva noticed, newest first.
    #[cfg(feature = "hr")]
    pub fn hr_law_updates(&self, lang: String) -> Result<Vec<HrLawUpdate>, Failure> {
        Ok(self.0.hr_law_updates(&lang)?)
    }

    /// The records of `kind`, for one person when given.
    #[cfg(feature = "hr")]
    pub fn hr_records(
        &self,
        kind: String,
        person_id: Option<String>,
    ) -> Result<Vec<HrGenericRecord>, Failure> {
        Ok(self.0.hr_records(&kind, person_id.as_deref())?)
    }

    /// Adds (empty id) or changes a record of `kind`; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_save_record(
        &self,
        kind: String,
        id: String,
        person_id: Option<String>,
        values: Vec<HrFieldValue>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .hr_save_record(&kind, &id, person_id.as_deref(), &values)?)
    }

    /// The organization's settings, as last synced.
    #[cfg(feature = "hr")]
    pub fn hr_organization(&self) -> Result<HrOrganization, Failure> {
        Ok(self.0.hr_organization()?)
    }

    /// Changes the organization's settings (queued); billing stays the server's.
    #[cfg(feature = "hr")]
    pub fn hr_save_organization(&self, organization: HrOrganization) -> Result<(), Failure> {
        Ok(self.0.hr_save_organization(organization)?)
    }

    /// The team (online).
    #[cfg(feature = "hr")]
    pub fn hr_team(&self) -> Result<Vec<HrTeamMember>, Failure> {
        Ok(self.0.hr_team()?)
    }

    /// Invitations not yet accepted (online).
    #[cfg(feature = "hr")]
    pub fn hr_invitations(&self) -> Result<Vec<HrInvitation>, Failure> {
        Ok(self.0.hr_invitations()?)
    }

    /// Invites someone (online); whether the email went.
    #[cfg(feature = "hr")]
    pub fn hr_invite(
        &self,
        email: String,
        role: String,
        granted_modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<bool, Failure> {
        Ok(self.0.hr_invite(
            &email,
            &role,
            &granted_modules,
            access_expires_at.as_deref(),
        )?)
    }

    /// Withdraws an invitation (online).
    #[cfg(feature = "hr")]
    pub fn hr_revoke_invitation(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_revoke_invitation(&id)?)
    }

    /// Changes a member's role (online).
    #[cfg(feature = "hr")]
    pub fn hr_set_member_role(&self, member_id: String, role: String) -> Result<(), Failure> {
        Ok(self.0.hr_set_member_role(&member_id, &role)?)
    }

    /// Changes a scoped member's modules and end date (online).
    #[cfg(feature = "hr")]
    pub fn hr_set_member_scope(
        &self,
        member_id: String,
        granted_modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.hr_set_member_scope(
            &member_id,
            &granted_modules,
            access_expires_at.as_deref(),
        )?)
    }

    /// Removes a member (online).
    #[cfg(feature = "hr")]
    pub fn hr_remove_member(&self, member_id: String) -> Result<(), Failure> {
        Ok(self.0.hr_remove_member(&member_id)?)
    }

    /// Stripe's checkout for a plan (online), to open in the browser.
    #[cfg(feature = "hr")]
    pub fn hr_billing_checkout(&self, plan: String, period: String) -> Result<String, Failure> {
        Ok(self.0.hr_billing_checkout(&plan, &period)?)
    }

    /// Stripe's billing portal (online), to open in the browser.
    #[cfg(feature = "hr")]
    pub fn hr_billing_portal(&self) -> Result<String, Failure> {
        Ok(self.0.hr_billing_portal()?)
    }

    /// Everything the member may read in the organization, as JSON.
    #[cfg(feature = "hr")]
    pub fn hr_export(&self) -> Result<String, Failure> {
        Ok(self.0.hr_export()?)
    }

    /// Asks Dutiva for help (online); the request's reference.
    #[cfg(feature = "hr")]
    pub fn hr_support_request(
        &self,
        category: String,
        subject: String,
        description: String,
        lang: String,
    ) -> Result<HrTicket, Failure> {
        Ok(self
            .0
            .hr_support_request(&category, &subject, &description, &lang)?)
    }

    /// The Advisor's facts, for one person, case or conversation when given.
    #[cfg(feature = "hr")]
    pub fn hr_memory_facts(
        &self,
        scope: Option<String>,
        entity_id: Option<String>,
        lang: String,
    ) -> Result<Vec<HrMemoryFact>, Failure> {
        Ok(self
            .0
            .hr_memory_facts(scope.as_deref(), entity_id.as_deref(), &lang)?)
    }

    /// Confirms a fact the Advisor inferred.
    #[cfg(feature = "hr")]
    pub fn hr_confirm_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_confirm_memory(&id)?)
    }

    /// Corrects a fact's words.
    #[cfg(feature = "hr")]
    pub fn hr_correct_memory(&self, id: String, statement: String) -> Result<(), Failure> {
        Ok(self.0.hr_correct_memory(&id, &statement)?)
    }

    /// Forgets a fact.
    #[cfg(feature = "hr")]
    pub fn hr_forget_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_forget_memory(&id)?)
    }

    /// Every analytics figure as of `today` (`YYYY-MM-DD`, offline).
    #[cfg(feature = "hr")]
    pub fn hr_analytics(&self, today: String) -> Result<HrAnalytics, Failure> {
        Ok(hr_analytics_out(self.0.hr_analytics(&today)?))
    }

    /// The applications to the organization's postings, newest first
    /// (offline; empty without Hiring).
    #[cfg(feature = "hr")]
    pub fn hr_applications(&self) -> Result<Vec<HrApplication>, Failure> {
        Ok(self
            .0
            .hr_applications()?
            .into_iter()
            .map(hr_application_out)
            .collect())
    }

    /// Moves an application to `status`, sent at the next sync.
    #[cfg(feature = "hr")]
    pub fn hr_set_application_status(&self, id: String, status: String) -> Result<(), Failure> {
        Ok(self.0.hr_set_application_status(&id, &status)?)
    }

    /// Everything assessed about a candidate (offline; owners and admins).
    #[cfg(feature = "hr")]
    pub fn hr_candidate_assessment(&self, candidate_id: String) -> Result<HrAssessment, Failure> {
        Ok(self.0.hr_candidate_assessment(&candidate_id)?)
    }

    /// A signed document as a watermarked PDF (online; owners and admins).
    #[cfg(feature = "hr")]
    pub fn hr_export_document_pdf(
        &self,
        id: String,
        lang: String,
    ) -> Result<HrExportFile, Failure> {
        Ok(self.0.hr_export_document_pdf(&id, &lang)?)
    }

    /// Any document's current version as a watermarked PDF or Word file
    /// (`pdf` or `docx`); not stored.
    #[cfg(feature = "hr")]
    pub fn hr_export_document(
        &self,
        id: String,
        lang: String,
        format: String,
    ) -> Result<HrExportFile, Failure> {
        Ok(self.0.hr_export_document(&id, &lang, &format)?)
    }

    /// A document's stored copies, newest first (offline).
    #[cfg(feature = "hr")]
    pub fn hr_document_exports(&self, id: String) -> Result<Vec<HrStoredExport>, Failure> {
        Ok(self
            .0
            .hr_document_exports(&id)?
            .into_iter()
            .map(hr_stored_export_out)
            .collect())
    }

    /// A signed link to a stored copy, good for an hour (online).
    #[cfg(feature = "hr")]
    pub fn hr_stored_export_link(
        &self,
        export_id: String,
        lang: String,
    ) -> Result<String, Failure> {
        Ok(self.0.hr_stored_export_link(&export_id, &lang)?)
    }

    /// A signed document's completion record as text.
    #[cfg(feature = "hr")]
    pub fn hr_completion_record(&self, id: String, lang: String) -> Result<HrExportFile, Failure> {
        Ok(self.0.hr_completion_record(&id, &lang)?)
    }

    /// What a signing link opens; no session is used (online).
    #[cfg(feature = "hr")]
    pub fn hr_signing_package(&self, token: String) -> Result<HrSigningPackage, Failure> {
        Ok(self.0.hr_signing_package(&token)?)
    }

    /// Notes that the signer opened the document (best effort).
    #[cfg(feature = "hr")]
    pub fn hr_signing_viewed(&self, token: String) -> Result<(), Failure> {
        Ok(self.0.hr_signing_viewed(&token)?)
    }

    /// Signs with the typed name and the signature's PNG; whether the
    /// document is now signed by everyone.
    #[cfg(feature = "hr")]
    pub fn hr_sign_by_token(
        &self,
        token: String,
        signed_name: String,
        png: Vec<u8>,
    ) -> Result<bool, Failure> {
        Ok(self.0.hr_sign_by_token(&token, &signed_name, &png)?)
    }

    /// Declines to sign.
    #[cfg(feature = "hr")]
    pub fn hr_decline_by_token(&self, token: String) -> Result<(), Failure> {
        Ok(self.0.hr_decline_by_token(&token)?)
    }

    /// Runs an action the member confirmed, checked again whole (the
    /// tool, its params, the member's role, the record it names).
    /// `today` is the member's day (`YYYY-MM-DD`).
    #[cfg(feature = "hr")]
    pub fn hr_run_action(
        &self,
        tool: String,
        params: String,
        lang: String,
        today: String,
    ) -> Result<HrActionOutcome, Failure> {
        Ok(self.0.hr_run_action(&tool, &params, &lang, &today)?)
    }

    /// Attaches a file to the next Advisor message, read on this device.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_attach(&self, name: String, bytes: Vec<u8>) -> Result<HrAttachment, Failure> {
        Ok(self.0.hr_advisor_attach(&name, &bytes)?)
    }

    /// What is attached to the next message, in order.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_attachments(&self) -> Vec<HrAttachment> {
        self.0.hr_advisor_attachments()
    }

    /// Removes one attachment.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_detach(&self, id: String) {
        self.0.hr_advisor_detach(&id);
    }

    /// Removes every attachment (leaving the conversation).
    #[cfg(feature = "hr")]
    pub fn hr_advisor_clear_attachments(&self) {
        self.0.hr_advisor_clear_attachments();
    }

    /// Whether the signed-in person is Dutiva staff (online).
    #[cfg(feature = "hr")]
    pub fn hr_is_staff(&self) -> Result<bool, Failure> {
        Ok(self.0.hr_is_staff()?)
    }

    /// The model providers, by name (online; staff only).
    #[cfg(feature = "hr")]
    pub fn hr_model_providers(&self) -> Result<Vec<HrModelProvider>, Failure> {
        Ok(self.0.hr_model_providers()?)
    }

    /// The model routes, by key (online; staff only).
    #[cfg(feature = "hr")]
    pub fn hr_model_routes(&self) -> Result<Vec<HrModelRoute>, Failure> {
        Ok(self.0.hr_model_routes()?)
    }

    /// Registers a provider; its id (online; staff only).
    #[cfg(feature = "hr")]
    pub fn hr_register_model_provider(
        &self,
        name: String,
        base_url: String,
        secret: Option<String>,
        accepts: Vec<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .hr_register_model_provider(&name, &base_url, secret.as_deref(), &accepts)?)
    }

    /// Points a route at a provider and model (online; staff only).
    #[cfg(feature = "hr")]
    pub fn hr_assign_model_route(
        &self,
        route_id: String,
        provider_id: String,
        model: String,
        accepts: Vec<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .hr_assign_model_route(&route_id, &provider_id, &model, &accepts)?)
    }

    /// Turns a provider on or off (online; staff only).
    #[cfg(feature = "hr")]
    pub fn hr_set_model_provider_active(
        &self,
        provider_id: String,
        active: bool,
    ) -> Result<(), Failure> {
        Ok(self.0.hr_set_model_provider_active(&provider_id, active)?)
    }

    /// Puts a vault's saved bytes back at `db_path` before it is opened
    /// there (the browser, ADR-0008); never over a vault already there.
    /// The bytes stay encrypted: only the key that wrote them opens them.
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        Ok(dutiva_core::HrCore::restore_vault_snapshot(
            Path::new(&db_path),
            &bytes,
        )?)
    }

    /// The vault's bytes at rest, still encrypted, every change in them,
    /// for the browser to keep between visits (ADR-0008).
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
    }

    /// How many changes the vault has taken since it opened; a new
    /// snapshot is worth keeping when this moves.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    pub fn request_code(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.request_code(&email)?)
    }

    pub fn verify_code(&self, email: String, code: String) -> Result<(), Failure> {
        Ok(self.0.verify_code(&email, &code)?)
    }

    /// Signs in from the emailed link's landing URL — the browser build
    /// passes the page's address when it opens with session tokens in the
    /// fragment.
    pub fn accept_link(&self, url: String) -> Result<(), Failure> {
        Ok(self.0.accept_link(&url)?)
    }

    pub fn signed_in_email(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.signed_in_email()?)
    }

    pub fn sign_out(&self) -> Result<(), Failure> {
        Ok(self.0.sign_out()?)
    }

    pub fn last_sync_at(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.last_sync_at()?)
    }

    pub fn cloud_ai_on(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_on())
    }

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

    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `Rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_level(&level)?)
    }

    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_paused(paused)?)
    }

    /// Lets a kind of action run on its own, or stops it.
    /// `Rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }

    /// How many actions of one kind may run on their own in a day.
    /// `Rejected` (`out_of_range`).
    pub fn agent_set_daily_max(&self, max: u32) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_daily_max(max)?)
    }

    /// How far a kind of action may go now: `off`, `suggest`, `prepare`
    /// or `act`. `Rejected` (`unknown_kind`).
    pub fn agent_effective(&self, kind: String) -> Result<String, Failure> {
        Ok(self.0.agent_effective(&kind)?.as_str().to_owned())
    }

    /// HR: how far the organization lets its members' assistants go, kind
    /// by kind (only the kinds it lowers).
    #[cfg(feature = "hr")]
    pub fn hr_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.hr_agent_ceiling()?)
    }

    /// HR: sets the organization's ceiling (an admin's; queued with its
    /// settings). `Rejected` (`unknown_kind`, `unknown_level`); `InvalidHr`
    /// (`not_allowed`).
    #[cfg(feature = "hr")]
    pub fn hr_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.hr_set_agent_ceiling(&caps)?)
    }

    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_run()?)
    }

    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_ask()?)
    }

    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_proposals()?)
    }

    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_log(limit)?)
    }

    /// Applies a pending proposal, as the person. `Rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_approve(&id)?)
    }

    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `Rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_decline(&id)?)
    }

    /// Takes back what a proposal did. `Rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_undo(&id)?)
    }

    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `Rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_later(&id, days)?)
    }

    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `Rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_mute(&id)?)
    }

    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_unmute(&action)?)
    }

    /// The weekly look's day, 1 (Monday) to 7, or none. `Rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_weekly(day)?)
    }
}

/// Statutory minimum weeks of notice for `completed_months` of service
/// in `jurisdiction` (`ON`, `QC`, `FED`); `None` where it is not
/// encoded, which the app shows as a hedge, never as zero.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_notice_weeks(jurisdiction: String, completed_months: u32) -> Option<u32> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr::Jurisdiction::from_code(&jurisdiction)
            .and_then(|j| dutiva_core::hr::notice_weeks(j, completed_months))
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&completed_months);
        None
    }
}

/// Statutory termination pay in lieu of notice; `None` where the
/// jurisdiction is not encoded.
///
/// # Errors
/// `InvalidAmount`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_termination_pay(
    jurisdiction: String,
    completed_months: u32,
    annual_salary: String,
) -> Result<Option<HrTerminationPay>, Failure> {
    #[cfg(feature = "hr")]
    {
        let Some(j) = dutiva_core::hr::Jurisdiction::from_code(&jurisdiction) else {
            return Ok(None);
        };
        Ok(
            dutiva_core::hr::termination_pay(j, completed_months, &annual_salary)?
                .map(hr_termination),
        )
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&completed_months, &annual_salary);
        unsupported_product()
    }
}

/// One week's statutory overtime pay; `None` where the jurisdiction is
/// not encoded.
///
/// # Errors
/// `InvalidAmount`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_overtime_pay(
    jurisdiction: String,
    hours_worked: String,
    hourly_rate: String,
) -> Result<Option<HrOvertimePay>, Failure> {
    #[cfg(feature = "hr")]
    {
        let Some(j) = dutiva_core::hr::Jurisdiction::from_code(&jurisdiction) else {
            return Ok(None);
        };
        Ok(dutiva_core::hr::overtime_pay(j, &hours_worked, &hourly_rate)?.map(hr_overtime))
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&hours_worked, &hourly_rate);
        unsupported_product()
    }
}

/// The HR template library, in `lang`, with how each applies to an
/// organization of `headcount` people.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_document_templates(
    lang: String,
    headcount: u32,
    unionized: bool,
) -> Vec<HrTemplateSummary> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_documents::hr_document_templates(&lang, headcount, unionized)
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&headcount, &unionized);
        Vec::new()
    }
}

/// The library's categories, in order.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_document_categories(lang: String) -> Vec<HrTemplateCategory> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_documents::hr_document_categories(&lang)
    }
    #[cfg(not(feature = "hr"))]
    {
        Vec::new()
    }
}

/// A template's questions.
///
/// # Errors
/// `InvalidHr("no_template")`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_document_questions(
    tid: String,
    lang: String,
) -> Result<Vec<HrTemplateQuestion>, Failure> {
    #[cfg(feature = "hr")]
    {
        Ok(dutiva_core::hr_documents::hr_document_questions(
            &tid, &lang,
        )?)
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&lang);
        unsupported_product()
    }
}

/// A template filled with `answers` for `ctx`.
///
/// # Errors
/// `InvalidHr` (`no_template`, `bad_jurisdiction`, `bad_language`).
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_render_document(
    tid: String,
    answers: Vec<HrAnswer>,
    ctx: HrDocContext,
) -> Result<HrRendered, Failure> {
    #[cfg(feature = "hr")]
    {
        Ok(dutiva_core::hr_documents::hr_render_document(
            &tid, &answers, &ctx,
        )?)
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&answers, &ctx);
        unsupported_product()
    }
}

/// Every HR workflow, in `lang`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_flows(lang: String) -> Vec<HrFlowSummary> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_flows::hr_flows(&lang)
    }
    #[cfg(not(feature = "hr"))]
    {
        Vec::new()
    }
}

/// The HR guides, then the short articles, in `lang`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_guides(lang: String) -> Vec<HrGuideSummary> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_flows::hr_guides(&lang)
    }
    #[cfg(not(feature = "hr"))]
    {
        Vec::new()
    }
}

/// One HR guide.
///
/// # Errors
/// `InvalidHr("not_found")`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_guide(slug: String, lang: String) -> Result<HrGuide, Failure> {
    #[cfg(feature = "hr")]
    {
        Ok(dutiva_core::hr_flows::hr_guide(&slug, &lang)?)
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&lang);
        unsupported_product()
    }
}

/// Every schema-driven HR record kind, with its fields.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_record_specs() -> Vec<HrRecordSpec> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_more::hr_record_specs()
    }
    #[cfg(not(feature = "hr"))]
    {
        Vec::new()
    }
}

/// The statuses an employer may choose for an application now in
/// `status` (none for one the candidate withdrew).
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_application_status_choices(status: String) -> Vec<String> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_applications::application_status_choices(&status)
    }
    #[cfg(not(feature = "hr"))]
    {
        Vec::new()
    }
}

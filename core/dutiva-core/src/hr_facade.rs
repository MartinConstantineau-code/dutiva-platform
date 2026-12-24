//! Dutiva HR's owned product facade (ADR-0031).
//!
//! `HrCore` is the object product adapters hold. HR's rules stay in the
//! `hr*` modules; this facade exposes them plus the shared account, sync,
//! vault and assistant-autonomy services without exposing another product's
//! core surface.

use std::path::Path;

use crate::agent::{AgentProposal, AgentRun, AgentSettings, Level};
use crate::api::{Core, SyncReport};
use crate::error::Result;
use crate::hr_actions::HrActionOutcome;
use crate::hr_advisor::{
    HrAdvisorMessage, HrAdvisorReply, HrAdvisorThread, HrAdvisorTurn, HrOwnModel,
};
use crate::hr_analytics::HrAnalytics;
use crate::hr_applications::HrApplication;
use crate::hr_attach::HrAttachment;
use crate::hr_calendar::HrDeadline;
use crate::hr_care::{HrMemoryFact, HrTicket};
use crate::hr_close::HrClosingOrganization;
use crate::hr_compliance::{
    HrFinding, HrNotification, HrObligation, HrPolicy, HrScore, HrScoreSnapshot, HrTask,
};
use crate::hr_documents::{HrDocument, HrDocumentDetail, HrNewDocument, HrSigner};
use crate::hr_export::{HrExportFile, HrStoredExport};
use crate::hr_flows::{HrFlowRun, HrLawUpdate};
use crate::hr_hiring::HrAssessment;
use crate::hr_models::{HrModelProvider, HrModelRoute};
use crate::hr_more::{HrFieldValue, HrGenericRecord};
use crate::hr_settings::{HrInvitation, HrOrganization, HrTeamMember};
use crate::hr_sign::HrSigningPackage;
use crate::hr_work::{HrCase, HrCaseNote, HrDoor, HrMembership, HrPerson};

/// HR's owned product core. Thread-safe; hold one for the app's lifetime.
pub struct HrCore {
    core: Core,
}

impl HrCore {
    /// Opens Dutiva HR against its Supabase project: the member's
    /// organizations and their workspace in a vault of their own.
    ///
    /// # Errors
    /// As [`Core::open_hr`].
    pub fn open(db_path: &Path, key: &[u8; 32], url: &str, anon_key: &str) -> Result<Self> {
        Core::open_hr(db_path, key, url, anon_key).map(|core| Self { core })
    }

    /// Puts a vault's saved bytes back before it is opened (the browser).
    ///
    /// # Errors
    /// As [`Core::restore_vault_snapshot`].
    pub fn restore_vault_snapshot(db_path: &Path, bytes: &[u8]) -> Result<()> {
        Core::restore_vault_snapshot(db_path, bytes)
    }

    /// What a signing link opens: the document and the signer's part.
    /// No session is needed or used.
    ///
    /// # Errors
    /// `InvalidHr` (`bad_link` for a link that is malformed, unknown,
    /// revoked, expired or voided; `sign_limit` when the server has seen
    /// too many tries); `Offline`; `Server`.
    pub fn hr_signing_package(&self, token: &str) -> Result<HrSigningPackage> {
        self.core.hr().hr_signing_package(token)
    }

    /// Notes on the document's trail that the signer opened it. Best
    /// effort: the page carries on whatever it answers.
    ///
    /// # Errors
    /// As `hr_signing_package`.
    pub fn hr_signing_viewed(&self, token: &str) -> Result<()> {
        self.core.hr().hr_signing_viewed(token)
    }

    /// Signs with the signer's typed name and the PNG of their signature
    /// (drawn or typed), having agreed to sign electronically. Returns
    /// whether the document is now signed by everyone.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_name`, `too_long`, `no_signature` for an image
    /// that is not a PNG or is too large, `already_done`, `bad_link`,
    /// `sign_limit`); `Offline`; `Server`.
    pub fn hr_sign_by_token(&self, token: &str, signed_name: &str, png: &[u8]) -> Result<bool> {
        self.core.hr().hr_sign_by_token(token, signed_name, png)
    }

    /// Declines to sign.
    ///
    /// # Errors
    /// `InvalidHr` (`already_done`, `bad_link`, `sign_limit`); `Offline`;
    /// `Server`.
    pub fn hr_decline_by_token(&self, token: &str) -> Result<()> {
        self.core.hr().hr_decline_by_token(token)
    }

    /// Asks to delete the active organization (online; its owner only),
    /// `confirm_name` being its name as typed. The organization closes to
    /// every member at once and is purged in 30 days unless an owner
    /// cancels; the door is read again, so the answer is where the member
    /// stands now.
    ///
    /// # Errors
    /// `InvalidHr`: `no_organization`, `not_allowed` (not its owner),
    /// `wrong_name`, `already_requested`, `billing_active`, `legal_hold`;
    /// `Offline`, `SignedOut`, `Rejected`.
    pub fn hr_close_organization(&self, confirm_name: &str) -> Result<HrDoor> {
        self.core.hr().hr_close_organization(confirm_name)
    }

    /// The organizations the signed-in person owns and has asked to delete,
    /// soonest purge first (online).
    ///
    /// # Errors
    /// `Offline`, `SignedOut`, `Rejected`.
    pub fn hr_closing_organizations(&self) -> Result<Vec<HrClosingOrganization>> {
        self.core.hr().hr_closing_organizations()
    }

    /// Keeps an organization its owner asked to delete (online; before its
    /// purge): it opens again to its members, and becomes the active one.
    ///
    /// # Errors
    /// `InvalidHr`: `not_allowed`, `not_requested`, `too_late`; `Offline`,
    /// `SignedOut`, `Rejected`.
    pub fn hr_keep_organization(&self, organization_id: &str) -> Result<HrDoor> {
        self.core.hr().hr_keep_organization(organization_id)
    }

    /// Deletes the member's own HR/Careers account (online), then wipes
    /// this device. Organization-owned records stay with their organizations.
    /// Refused while the member is the last active owner of an open
    /// organization.
    ///
    /// # Errors
    /// `InvalidHr` (`last_owner`); `Offline`, `SignedOut`, `Rejected`, and
    /// then nothing here is forgotten.
    pub fn hr_delete_account(&self) -> Result<()> {
        self.core.hr().hr_delete_account()
    }

    /// Leaves the active organization (online): the member's own
    /// membership goes, and its copy leaves this device; the door as it now
    /// stands.
    ///
    /// # Errors
    /// `InvalidHr`: `no_organization`, `not_a_member`, `last_owner` (the
    /// only owner; another must be named first); `Offline`, `SignedOut`,
    /// `Rejected`.
    pub fn hr_leave_organization(&self) -> Result<HrDoor> {
        self.core.hr().hr_leave_organization()
    }

    /// The organizations this member belongs to, as last read (offline).
    ///
    /// # Errors
    /// `InvalidHr("not_hr")` outside HR; a store failure.
    pub fn hr_memberships(&self) -> Result<Vec<HrMembership>> {
        self.core.hr().hr_memberships()
    }

    /// The organization the member is working in: the one they chose, else
    /// the first they belong to.
    ///
    /// # Errors
    /// As [`Core::hr_memberships`].
    pub fn hr_active_membership(&self) -> Result<Option<HrMembership>> {
        self.core.hr().hr_active_membership()
    }

    /// Works in another of the member's organizations.
    ///
    /// # Errors
    /// `InvalidHr("not_a_member")` for an organization not theirs.
    pub fn set_hr_active_organization(&self, organization_id: &str) -> Result<()> {
        self.core.hr().set_hr_active_organization(organization_id)
    }

    /// The door (online): claims any invitation waiting for this email,
    /// then reads the member's organizations. Run after sign-in.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`; `InvalidHr("not_hr")` outside HR.
    pub fn hr_door(&self) -> Result<HrDoor> {
        self.core.hr().hr_door()
    }

    /// Creates the member's organization (self-serve) and lets them in.
    ///
    /// # Errors
    /// `InvalidHr("blank_name")`; `Rejected("waitlist")` when the platform
    /// is at capacity and the member joined the waitlist,
    /// `Rejected("capacity_reached")` when it is full; the trait's errors.
    pub fn hr_create_organization(&self, name: &str, legal_name: Option<String>) -> Result<HrDoor> {
        self.core.hr().hr_create_organization(name, legal_name)
    }

    /// The team, by name (offline). Empty when the member may not open
    /// People.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_people(&self) -> Result<Vec<HrPerson>> {
        self.core.hr().hr_people()
    }

    /// Who may manage `person_id` (empty for someone new), by name: anyone
    /// else on the team still employed, never someone who reports to them
    /// (directly or through others: a loop); their current manager stays
    /// listed even once gone (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_manager_choices(&self, person_id: &str) -> Result<Vec<HrPerson>> {
        self.core.hr().hr_manager_choices(person_id)
    }

    /// Adds a person (an empty `id`) or changes one; queued for the server.
    /// Returns the person's id.
    ///
    /// # Errors
    /// `InvalidHr` with the broken rule (`blank_name`, `bad_email`,
    /// `bad_date`, `ends_before_start`, `bad_jurisdiction`…), or
    /// `not_allowed` for a member who does not write; a store failure.
    pub fn hr_save_person(&self, person: HrPerson) -> Result<String> {
        self.core.hr().hr_save_person(person)
    }

    /// The cases: open ones first (by due date), resolved ones at the end
    /// (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_cases(&self) -> Result<Vec<HrCase>> {
        self.core.hr().hr_cases()
    }

    /// Opens a case (an empty `id`) or changes one; queued. Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_title`, `bad_case_type`, `bad_status`,
    /// `bad_person`, `not_allowed`…); a store failure.
    pub fn hr_save_case(&self, case: HrCase) -> Result<String> {
        self.core.hr().hr_save_case(case)
    }

    /// A case's notes, oldest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_case_notes(&self, case_id: &str) -> Result<Vec<HrCaseNote>> {
        self.core.hr().hr_case_notes(case_id)
    }

    /// Adds a note to a case; queued. Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_note`, `no_case`, `not_allowed`); a store failure.
    pub fn hr_add_case_note(&self, case_id: &str, body: &str) -> Result<String> {
        self.core.hr().hr_add_case_note(case_id, body)
    }

    /// A signed document as a watermarked PDF (online; owners and admins):
    /// the copy stored, listed and the export on the document's trail.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `not_signed`, `export_limit`,
    /// `not_allowed`); `Offline`, `SignedOut`, `Rejected`.
    pub fn hr_export_document_pdf(&self, id: &str, lang: &str) -> Result<HrExportFile> {
        self.core.hr().hr_export_document_pdf(id, lang)
    }

    /// Any document's current version as a watermarked PDF or Word file
    /// (online for the claim; the device decides when it cannot reach it):
    /// the web's document studio export. Not stored.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `bad_param` for a format other than `pdf`
    /// or `docx`, `export_limit`, `not_allowed`).
    pub fn hr_export_document(&self, id: &str, lang: &str, format: &str) -> Result<HrExportFile> {
        self.core.hr().hr_export_document(id, lang, format)
    }

    /// A document's stored copies, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_document_exports(&self, id: &str) -> Result<Vec<HrStoredExport>> {
        self.core.hr().hr_document_exports(id)
    }

    /// A signed link to a stored copy, good for an hour (online), after
    /// the guard and the server's claim.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `export_limit`); `Offline`, `SignedOut`,
    /// `Rejected`.
    pub fn hr_stored_export_link(&self, export_id: &str, lang: &str) -> Result<String> {
        self.core.hr().hr_stored_export_link(export_id, lang)
    }

    /// A signed document's completion record as text, after the guard and
    /// the server's claim.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `not_signed`, `export_limit`).
    pub fn hr_completion_record(&self, id: &str, lang: &str) -> Result<HrExportFile> {
        self.core.hr().hr_completion_record(id, lang)
    }

    /// As the corresponding method on [`Core`].
    pub fn cloud_ai_on(&self) -> bool {
        self.core.cloud_ai_on()
    }

    /// Emails a sign-in code.
    ///
    /// # Errors
    /// [`CoreError::Offline`], [`CoreError::Rejected`] (e.g. `rate_limited`).
    pub fn request_code(&self, email: &str) -> Result<()> {
        self.core.request_code(email)
    }

    /// Signs in with the emailed code. A different person signing in on
    /// this device starts from an empty database.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] for a wrong or expired code.
    pub fn verify_code(&self, email: &str, code: &str) -> Result<()> {
        self.core.verify_code(email, code)
    }

    /// Signs in from the emailed link: the landing URL it redirects to
    /// carries the session tokens in its fragment, and the auth server
    /// says who they belong to — the same check the code goes through.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] (`link_expired` when the auth server says
    /// the link was used or ran out, `bad_link` when the URL carries no
    /// usable tokens), [`CoreError::SignedOut`] when the tokens no longer
    /// stand, and the usual offline/server failures.
    pub fn accept_link(&self, url: &str) -> Result<()> {
        self.core.accept_link(url)
    }

    /// The signed-in email, if any. Works offline.
    ///
    /// # Errors
    /// Any store failure.
    pub fn signed_in_email(&self) -> Result<Option<String>> {
        self.core.signed_in_email()
    }

    /// Signs out and erases everything this device holds for the member,
    /// including entries not yet synced.
    ///
    /// # Errors
    /// Any store failure.
    pub fn sign_out(&self) -> Result<()> {
        self.core.sign_out()
    }

    /// RFC 3339 time of the last complete sync, if any.
    ///
    /// # Errors
    /// Any store failure.
    pub fn last_sync_at(&self) -> Result<Option<String>> {
        self.core.last_sync_at()
    }

    /// As the corresponding method on [`Core`].
    /// # Errors
    /// As [`Core::sync`].
    pub fn sync(&self) -> Result<SyncReport> {
        self.core.sync()
    }

    /// Accepts the authoritative server row for one conflicted mutable record.
    ///
    /// # Errors
    /// `InvalidHr` (`bad_kind`, `not_conflicted`, `no_organization`); a store failure.
    pub fn hr_use_server_row(&self, kind: &str, id: &str) -> Result<()> {
        self.core.hr().hr_use_server_row(kind, id)
    }

    /// Reapplies one conflicted local change over the authoritative revision last read.
    ///
    /// # Errors
    /// `InvalidHr` (`bad_kind`, `not_conflicted`, `no_organization`); a store failure.
    pub fn hr_keep_local_row(&self, kind: &str, id: &str) -> Result<()> {
        self.core.hr().hr_keep_local_row(kind, id)
    }

    /// The tasks: unfinished ones first by due date (undated last), then
    /// completed and cancelled ones (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_tasks(&self) -> Result<Vec<HrTask>> {
        self.core.hr().hr_tasks()
    }

    /// Adds (empty id) or changes a task; queued. Completing it stamps
    /// `completed_at`; reopening clears it. Any member who may open
    /// Compliance writes tasks (`is_org_member`). Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_title`, `too_long`, `bad_category`,
    /// `bad_priority`, `bad_status`, `bad_date`, `not_allowed`).
    pub fn hr_save_task(&self, task: HrTask) -> Result<String> {
        self.core.hr().hr_save_task(task)
    }

    /// The policies, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_policies(&self) -> Result<Vec<HrPolicy>> {
        self.core.hr().hr_policies()
    }

    /// Adds or changes a policy; queued. Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_name`, `bad_status`, `bad_date`, `not_allowed`).
    pub fn hr_save_policy(&self, policy: HrPolicy) -> Result<String> {
        self.core.hr().hr_save_policy(policy)
    }

    /// The findings: open ones first, most severe first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_findings(&self) -> Result<Vec<HrFinding>> {
        self.core.hr().hr_findings()
    }

    /// Adds or changes a finding; queued. Resolving or dismissing it stamps
    /// `resolved_at`. Any member who may open Compliance writes findings.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_title`, `bad_severity`, `bad_status`,
    /// `too_long`, `not_allowed`).
    pub fn hr_save_finding(&self, finding: HrFinding) -> Result<String> {
        self.core.hr().hr_save_finding(finding)
    }

    /// The obligations, by when they are next due (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_obligations(&self) -> Result<Vec<HrObligation>> {
        self.core.hr().hr_obligations()
    }

    /// Adds or changes an obligation; queued. Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_title`, `bad_status`, `bad_date`, `too_long`,
    /// `not_allowed`).
    pub fn hr_save_obligation(&self, o: HrObligation) -> Result<String> {
        self.core.hr().hr_save_obligation(o)
    }

    /// HR's compliance score now, from the device's copy (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_compliance_score(&self) -> Result<HrScore> {
        self.core.hr().hr_compliance_score()
    }

    /// The score by month as the server recorded it, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_score_history(&self) -> Result<Vec<HrScoreSnapshot>> {
        self.core.hr().hr_score_history()
    }

    /// The member's notifications, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_notifications(&self) -> Result<Vec<HrNotification>> {
        self.core.hr().hr_notifications()
    }

    /// Marks one notification read (online), or every one when `id` is
    /// `None`; the device's copy follows.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`, `Rejected`; `InvalidHr`
    /// (`not_found`, `no_organization`).
    pub fn hr_mark_notifications_read(&self, which: Option<&str>) -> Result<()> {
        self.core.hr().hr_mark_notifications_read(which)
    }

    /// The organization's settings, as last synced (offline).
    ///
    /// # Errors
    /// `InvalidHr("no_organization")`; a store failure.
    pub fn hr_organization(&self) -> Result<HrOrganization> {
        self.core.hr().hr_organization()
    }

    /// Changes the organization's settings (queued). Billing stays the
    /// server's: plan, status and period are never sent.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_name`, `too_long`, `bad_jurisdiction`,
    /// `bad_language`, `bad_module`, `bad_number`, `not_allowed`).
    pub fn hr_save_organization(&self, o: HrOrganization) -> Result<()> {
        self.core.hr().hr_save_organization(o)
    }

    /// The team, as the server lists it (online).
    ///
    /// # Errors
    /// `Offline`, `SignedOut`, `Rejected`; `InvalidHr("no_organization")`.
    pub fn hr_team(&self) -> Result<Vec<HrTeamMember>> {
        self.core.hr().hr_team()
    }

    /// Invitations not yet accepted (online).
    ///
    /// # Errors
    /// `Offline`, `SignedOut`; `InvalidHr("not_allowed")`.
    pub fn hr_invitations(&self) -> Result<Vec<HrInvitation>> {
        self.core.hr().hr_invitations()
    }

    /// Invites someone (online): the invitation, then its email. Returns
    /// whether the email went (the invitation stands either way; they can
    /// also sign in with that address and be let in).
    ///
    /// # Errors
    /// `InvalidHr` (`bad_email`, `bad_role`, `bad_module`, `not_allowed`
    /// for an owner invited by a non-owner); `Offline`, `Rejected`.
    pub fn hr_invite(
        &self,
        email: &str,
        role_code: &str,
        granted_modules: &[String],
        access_expires_at: Option<&str>,
    ) -> Result<bool> {
        self.core
            .hr()
            .hr_invite(email, role_code, granted_modules, access_expires_at)
    }

    /// Withdraws an invitation (online).
    ///
    /// # Errors
    /// `Offline`, `Rejected`; `InvalidHr` (`not_found`, `not_allowed`).
    pub fn hr_revoke_invitation(&self, id: &str) -> Result<()> {
        self.core.hr().hr_revoke_invitation(id)
    }

    /// Changes a member's role (online).
    ///
    /// # Errors
    /// `InvalidHr` (`bad_role`, `not_yourself`, `not_allowed` for an
    /// owner's change by a non-owner, `not_found`); `Offline`, `Rejected`.
    pub fn hr_set_member_role(&self, member_id: &str, role_code: &str) -> Result<()> {
        self.core.hr().hr_set_member_role(member_id, role_code)
    }

    /// Changes which modules a consultant or viewer may open, and until
    /// when (online).
    ///
    /// # Errors
    /// As [`Self::hr_set_member_role`]; `bad_module`.
    pub fn hr_set_member_scope(
        &self,
        member_id: &str,
        granted_modules: &[String],
        access_expires_at: Option<&str>,
    ) -> Result<()> {
        self.core
            .hr()
            .hr_set_member_scope(member_id, granted_modules, access_expires_at)
    }

    /// Removes a member from the organization (online).
    ///
    /// # Errors
    /// As [`Self::hr_set_member_role`].
    pub fn hr_remove_member(&self, member_id: &str) -> Result<()> {
        self.core.hr().hr_remove_member(member_id)
    }

    /// Where to pay for a plan (online): Stripe's checkout, opened in the
    /// browser. The plan changes when Stripe tells the server.
    ///
    /// # Errors
    /// `InvalidHr` (`bad_plan`, `not_allowed`); `Offline`, `Rejected`,
    /// `Server`.
    pub fn hr_billing_checkout(&self, plan: &str, period: &str) -> Result<String> {
        self.core.hr().hr_billing_checkout(plan, period)
    }

    /// Where to manage billing (online): Stripe's portal, in the browser.
    ///
    /// # Errors
    /// `InvalidHr("not_allowed")`; `Offline`, `Rejected`, `Server`.
    pub fn hr_billing_portal(&self) -> Result<String> {
        self.core.hr().hr_billing_portal()
    }

    /// Attaches a file to the next Advisor message: an image (PNG, JPEG,
    /// WebP, GIF) or a document (PDF, DOCX, XLSX, TXT, MD, CSV, TSV,
    /// JSON), read on this device. Kept until the message is sent.
    ///
    /// # Errors
    /// `InvalidHr`: `too_many_files` (four already), `unsupported_file`,
    /// `file_too_large`, `empty_file` (or no text in it), `unreadable_file`,
    /// `too_much_text` (the message's documents already hold all they may),
    /// `not_allowed`.
    pub fn hr_advisor_attach(&self, name: &str, bytes: &[u8]) -> Result<HrAttachment> {
        self.core.hr().hr_advisor_attach(name, bytes)
    }

    /// As the corresponding method on [`Core`].
    pub fn hr_advisor_attachments(&self) -> Vec<HrAttachment> {
        self.core.hr().hr_advisor_attachments()
    }

    /// Removes one attachment.
    pub fn hr_advisor_detach(&self, id: &str) {
        self.core.hr().hr_advisor_detach(id);
    }

    /// Removes every attachment (leaving the conversation).
    pub fn hr_advisor_clear_attachments(&self) {
        self.core.hr().hr_advisor_clear_attachments();
    }

    /// The applications to the organization's postings, newest first, from
    /// the device's copy (offline). Empty for a member who may not open
    /// Hiring.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_applications(&self) -> Result<Vec<HrApplication>> {
        self.core.hr().hr_applications()
    }

    /// Moves an application to `status`, drafted here and patched alone at
    /// the next sync; the server's guard decides.
    ///
    /// # Errors
    /// `InvalidHr("not_allowed")` for a member who may not change Hiring;
    /// `InvalidHr("not_found")` for an application not on this device;
    /// `InvalidHr("bad_status")` for a status the employer may not set;
    /// `InvalidHr("application_withdrawn")` for one the candidate withdrew.
    pub fn hr_set_application_status(&self, id: &str, status: &str) -> Result<()> {
        self.core.hr().hr_set_application_status(id, status)
    }

    /// The organization's documents: open ones first, newest first;
    /// archived ones at the end (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_documents(&self, lang: &str) -> Result<Vec<HrDocument>> {
        self.core.hr().hr_documents(lang)
    }

    /// One document: its record, its current version drawn (as frozen), its
    /// audit trail and who signs (offline).
    ///
    /// # Errors
    /// `InvalidHr("not_found")`; a store failure.
    pub fn hr_document(&self, id: &str, lang: &str) -> Result<HrDocumentDetail> {
        self.core.hr().hr_document(id, lang)
    }

    /// As the corresponding method on [`Core`].
    /// # Errors
    /// As [`Core::hr_create_document`].
    pub fn hr_create_document(&self, new: &HrNewDocument) -> Result<String> {
        self.core.hr().hr_create_document(new)
    }

    /// Approves a draft (queued), as the web's review does.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `bad_status` for one that is not a draft,
    /// `not_allowed`).
    pub fn hr_approve_document(&self, id: &str) -> Result<()> {
        self.core.hr().hr_approve_document(id)
    }

    /// Archives a document (queued). A document out for signature is voided
    /// first, through [`Self::hr_void_signature`].
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `bad_status` while it is out for
    /// signature, `not_allowed`).
    pub fn hr_archive_document(&self, id: &str) -> Result<()> {
        self.core.hr().hr_archive_document(id)
    }

    /// As the corresponding method on [`Core`].
    /// # Errors
    /// As [`Core::hr_send_for_signature`].
    pub fn hr_send_for_signature(&self, id: &str, signers: &[HrSigner], lang: &str) -> Result<()> {
        self.core.hr().hr_send_for_signature(id, signers, lang)
    }

    /// Takes a document back from its signers (online): the server voids
    /// the envelope.
    ///
    /// # Errors
    /// `Offline`, `SignedOut`, `Rejected`; `InvalidHr("not_allowed")`.
    pub fn hr_void_signature(&self, id: &str) -> Result<()> {
        self.core.hr().hr_void_signature(id)
    }

    /// Every analytics figure for the active organization as of `today`
    /// (the member's local day, `YYYY-MM-DD`), from the device's copy
    /// (offline). A figure whose module the member may not open is empty.
    ///
    /// # Errors
    /// `InvalidHr`: `no_organization`, `not_allowed` (Analytics is not one
    /// of the member's modules), `bad_date`; a store failure.
    pub fn hr_analytics(&self, today: &str) -> Result<HrAnalytics> {
        self.core.hr().hr_analytics(today)
    }

    /// Where the Advisor thinks on this device: `dutiva` (the default),
    /// `device` or `own`.
    ///
    /// # Errors
    /// A vault read.
    pub fn hr_advisor_brain(&self) -> Result<String> {
        self.core.hr().hr_advisor_brain()
    }

    /// Chooses where the Advisor thinks. `own` needs the model kept first.
    ///
    /// # Errors
    /// `Rejected` `unknown_brain` or `no_own_model`; a vault write.
    pub fn set_hr_advisor_brain(&self, brain: &str) -> Result<()> {
        self.core.hr().set_hr_advisor_brain(brain)
    }

    /// The member's own model, if one is kept.
    ///
    /// # Errors
    /// A vault read.
    pub fn hr_advisor_own_model(&self) -> Result<Option<HrOwnModel>> {
        self.core.hr().hr_advisor_own_model()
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
        self.core.hr().set_hr_advisor_own_model(url, model, key)
    }

    /// Forgets the member's own model and its key; the Advisor goes back to
    /// Dutiva's server if it was on it. Conversations stay.
    ///
    /// # Errors
    /// A vault write.
    pub fn clear_hr_advisor_own_model(&self) -> Result<()> {
        self.core.hr().clear_hr_advisor_own_model()
    }

    /// The models an address serves, sorted ("Find it for me").
    ///
    /// # Errors
    /// The address's refusals; `Rejected` `needs_key`; `Offline` when
    /// nothing answers.
    pub fn hr_advisor_own_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>> {
        self.core.hr().hr_advisor_own_probe(url, key)
    }

    /// The member's conversations in the active organization, newest
    /// first: the server's (as last synced) and this device's.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_advisor_threads(&self) -> Result<Vec<HrAdvisorThread>> {
        self.core.hr().hr_advisor_threads()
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
        self.core.hr().hr_advisor_messages(thread_id, lang)
    }

    /// Names a conversation, on this device; an empty name goes back to
    /// its first words.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found` or `title_too_long`; `InvalidHr`
    /// `not_allowed`; a vault write.
    pub fn rename_hr_advisor_thread(&self, thread_id: &str, title: &str) -> Result<()> {
        self.core.hr().rename_hr_advisor_thread(thread_id, title)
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
        self.core.hr().hr_advisor_send(thread_id, text, lang)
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
        self.core.hr().hr_advisor_local_turn(thread_id, text, lang)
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
        self.core
            .hr()
            .hr_advisor_local_answer(thread_id, text, reply)
    }

    /// Deletes one conversation: one kept on this device here; one on
    /// Dutiva's server there first (online), then its copy here.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found` or the server's refusal; `Offline`,
    /// `SignedOut` for a server conversation; a vault write.
    pub fn forget_hr_advisor_thread(&self, thread_id: &str) -> Result<()> {
        self.core.hr().forget_hr_advisor_thread(thread_id)
    }

    /// The records of `kind`, newest first (by its date where it has one),
    /// for one person when `person_id` is given (offline). Empty when the
    /// member may not open its module.
    ///
    /// # Errors
    /// `InvalidHr("no_kind")`; a store failure.
    pub fn hr_records(&self, kind: &str, person_id: Option<&str>) -> Result<Vec<HrGenericRecord>> {
        self.core.hr().hr_records(kind, person_id)
    }

    /// Adds (empty id) or changes a record of `kind`, checked against its
    /// schema; queued. A kind the server never changes takes no edit.
    /// Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`no_kind`, `missing_answers`, `too_long`, `bad_date`,
    /// `bad_number`, `bad_status`, `bad_email`, `bad_person`,
    /// `not_found`, `not_allowed`).
    pub fn hr_save_record(
        &self,
        kind: &str,
        id: &str,
        person_id: Option<&str>,
        values: &[HrFieldValue],
    ) -> Result<String> {
        self.core.hr().hr_save_record(kind, id, person_id, values)
    }

    /// The open cases' and tasks' due dates, soonest first (offline). Only
    /// what the member may open: a scope without cases shows no cases.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_deadlines(&self) -> Result<Vec<HrDeadline>> {
        self.core.hr().hr_deadlines()
    }

    /// The person's choices.
    ///
    /// # Errors
    /// A store failure.
    pub fn agent_settings(&self) -> Result<AgentSettings> {
        self.core.agent_settings()
    }

    /// "Fewer like this": declines the pending proposal and stops making
    /// any of its kind of suggestion (its action) on this device; what
    /// else of that kind waits is withdrawn. Taken back with
    /// [`Core::agent_unmute`].
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_pending`.
    pub fn agent_mute(&self, id: &str) -> Result<AgentSettings> {
        self.core.agent_mute(id)
    }

    /// Suggests that kind again (what was declined stays declined).
    ///
    /// # Errors
    /// A store failure.
    pub fn agent_unmute(&self, action: &str) -> Result<AgentSettings> {
        self.core.agent_unmute(action)
    }

    /// The weekly look's day, 1 (Monday) to 7, or none. On that day the
    /// first run looks as "Look now" does (proposals only, nothing acts),
    /// at `suggest` too.
    ///
    /// # Errors
    /// `Rejected("out_of_range")`.
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings> {
        self.core.agent_set_weekly(day)
    }

    /// Sets the level. Leaving `prepare` withdraws what is pending: the
    /// person no longer wants the assistant working unasked.
    ///
    /// # Errors
    /// `Rejected("unknown_level")`; a store failure.
    pub fn agent_set_level(&self, level: &str) -> Result<AgentSettings> {
        self.core.agent_set_level(level)
    }

    /// Pauses the assistant (no runs, nothing acts on its own), or picks
    /// up again.
    ///
    /// # Errors
    /// A store failure.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings> {
        self.core.agent_set_paused(paused)
    }

    /// Lets a kind of action run on its own, or stops it.
    ///
    /// # Errors
    /// `Rejected`: `unknown_kind`; `above_ceiling` for a kind that may never
    /// act (record, send, money, verdict); `org_ceiling` for one the
    /// organization keeps from acting.
    pub fn agent_set_act(&self, kind: &str, on: bool) -> Result<AgentSettings> {
        self.core.agent_set_act(kind, on)
    }

    /// How many actions of one kind may run on their own in a day.
    ///
    /// # Errors
    /// `Rejected("out_of_range")` above [`DAILY_MAX_LIMIT`].
    pub fn agent_set_daily_max(&self, max: u32) -> Result<AgentSettings> {
        self.core.agent_set_daily_max(max)
    }

    /// How far a kind may go now: the person's level, `act` where they
    /// allowed it, never above the kind's ceiling or the organization's;
    /// `suggest` at most while paused.
    ///
    /// # Errors
    /// `Rejected("unknown_kind")`; a store failure.
    pub fn agent_effective(&self, kind: &str) -> Result<Level> {
        self.core.agent_effective(kind)
    }

    /// Works through what this product's assistant can prepare: expires
    /// what waited too long, makes the proposals it finds, and applies
    /// those whose kind may act (within the day's limit). Does nothing
    /// below `prepare` or while paused.
    ///
    /// # Errors
    /// A store failure; a product's own refusal while looking.
    pub fn agent_run(&self) -> Result<AgentRun> {
        self.core.agent_run()
    }

    /// Looks now, because the person asked ("Look now"): at `suggest` or
    /// above, or while paused, makes the proposals it finds and leaves
    /// every one for the person; nothing acts on its own. Does nothing at
    /// `off`.
    ///
    /// # Errors
    /// As [`Core::agent_run`].
    pub fn agent_ask(&self) -> Result<AgentRun> {
        self.core.agent_ask()
    }

    /// What waits for the person, oldest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>> {
        self.core.agent_proposals()
    }

    /// Puts a pending proposal off ("Later"): out of sight for `days`
    /// ([`LATER_DAYS`] when 0), then back; it waits [`PROPOSAL_DAYS`] more
    /// from then before it expires. Nothing changes, and it is not made
    /// again meanwhile.
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_pending`, `out_of_range` above
    /// [`LATER_MAX_DAYS`].
    pub fn agent_later(&self, id: &str, days: u32) -> Result<AgentProposal> {
        self.core.agent_later(id, days)
    }

    /// What became of every decided proposal, newest first: the log.
    ///
    /// # Errors
    /// A store failure.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>> {
        self.core.agent_log(limit)
    }

    /// Applies a pending proposal, as the person.
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_pending` (decided or expired);
    /// `org_ceiling` for a kind the organization turned off.
    pub fn agent_approve(&self, id: &str) -> Result<AgentProposal> {
        self.core.agent_approve(id)
    }

    /// Declines a pending proposal: nothing changes, and it isn't made again.
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_pending`.
    pub fn agent_decline(&self, id: &str) -> Result<AgentProposal> {
        self.core.agent_decline(id)
    }

    /// Takes back what a proposal did, while that can still be done.
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_done`, `cannot_undo` (the change can no
    /// longer be taken back).
    pub fn agent_undo(&self, id: &str) -> Result<AgentProposal> {
        self.core.agent_undo(id)
    }

    /// Everything the member may read in the active organization, as one
    /// JSON document (offline: the device's copy).
    ///
    /// # Errors
    /// `InvalidHr("no_organization")`; a store failure.
    pub fn hr_export(&self) -> Result<String> {
        self.core.hr().hr_export()
    }

    /// Asks Dutiva for help (online). Returns the request's reference.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_title`, `blank_note`, `too_long`,
    /// `bad_category`); `Offline`, `Rejected("rate_limited")`, `Server`.
    pub fn hr_support_request(
        &self,
        category: &str,
        subject: &str,
        description: &str,
        lang: &str,
    ) -> Result<HrTicket> {
        self.core
            .hr()
            .hr_support_request(category, subject, description, lang)
    }

    /// The Advisor's facts, for one person, case or conversation when
    /// given; forgotten ones are gone (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_memory_facts(
        &self,
        scope: Option<&str>,
        entity_id: Option<&str>,
        lang: &str,
    ) -> Result<Vec<HrMemoryFact>> {
        self.core.hr().hr_memory_facts(scope, entity_id, lang)
    }

    /// Confirms a fact the Advisor inferred (queued).
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `not_allowed`).
    pub fn hr_confirm_memory(&self, id: &str) -> Result<()> {
        self.core.hr().hr_confirm_memory(id)
    }

    /// Corrects a fact's words (queued); the same words in both languages,
    /// as the web corrects one.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_note`, `too_long`, `not_found`, `not_allowed`).
    pub fn hr_correct_memory(&self, id: &str, statement: &str) -> Result<()> {
        self.core.hr().hr_correct_memory(id, statement)
    }

    /// Forgets a fact (queued): the Advisor no longer reads it.
    ///
    /// # Errors
    /// `InvalidHr` (`legal_hold`, `not_found`, `not_allowed`).
    pub fn hr_forget_memory(&self, id: &str) -> Result<()> {
        self.core.hr().hr_forget_memory(id)
    }

    /// Starts a run of a workflow, kept on this device. Returns it.
    ///
    /// # Errors
    /// `InvalidHr` (`no_flow`, `not_allowed`, `no_organization`).
    pub fn hr_flow_start(&self, slug: &str, lang: &str) -> Result<HrFlowRun> {
        self.core.hr().hr_flow_start(slug, lang)
    }

    /// A run, where it stands.
    ///
    /// # Errors
    /// `InvalidHr("not_found")`.
    pub fn hr_flow_run(&self, id: &str, lang: &str) -> Result<HrFlowRun> {
        self.core.hr().hr_flow_run(id, lang)
    }

    /// The runs on this device, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_flow_runs(&self, lang: &str) -> Result<Vec<HrFlowRun>> {
        self.core.hr().hr_flow_runs(lang)
    }

    /// Answers the step a run is at: a choice's id, a number for an input
    /// (as typed), or nothing to continue past a task. An answer that does
    /// not fit leaves the run where it is.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `bad_answer` for a number that is not
    /// one, negative, or fractional where whole ones are asked).
    pub fn hr_flow_answer(
        &self,
        id: &str,
        answer: Option<String>,
        lang: &str,
    ) -> Result<HrFlowRun> {
        self.core.hr().hr_flow_answer(id, answer, lang)
    }

    /// Goes back one step, dropping the answer that led on.
    ///
    /// # Errors
    /// `InvalidHr("not_found")`.
    pub fn hr_flow_back(&self, id: &str, lang: &str) -> Result<HrFlowRun> {
        self.core.hr().hr_flow_back(id, lang)
    }

    /// Forgets a run.
    ///
    /// # Errors
    /// A store failure.
    pub fn forget_hr_flow_run(&self, id: &str) -> Result<()> {
        self.core.hr().forget_hr_flow_run(id)
    }

    /// The law changes Dutiva noticed, newest first (as last synced).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_law_updates(&self, lang: &str) -> Result<Vec<HrLawUpdate>> {
        self.core.hr().hr_law_updates(lang)
    }

    /// Whether the signed-in person is Dutiva staff, who manage where the
    /// Advisor runs (online).
    ///
    /// # Errors
    /// `Offline`, `SignedOut`, `Rejected`.
    pub fn hr_is_staff(&self) -> Result<bool> {
        self.core.hr().hr_is_staff()
    }

    /// The model providers, by name (online; staff only).
    ///
    /// # Errors
    /// `InvalidHr("not_allowed")`; `Offline`, `SignedOut`, `Rejected`.
    pub fn hr_model_providers(&self) -> Result<Vec<HrModelProvider>> {
        self.core.hr().hr_model_providers()
    }

    /// The model routes, by key (online; staff only).
    ///
    /// # Errors
    /// As [`Self::hr_model_providers`].
    pub fn hr_model_routes(&self) -> Result<Vec<HrModelRoute>> {
        self.core.hr().hr_model_routes()
    }

    /// Registers a provider the Advisor may use: an `https` address
    /// Dutiva's servers can reach (a self-hosted model on a network needs
    /// a tunnel or a public name), the name of the secret holding its key
    /// if it needs one (never the key itself), and what it accepts.
    /// Returns its id (online; staff only).
    ///
    /// # Errors
    /// `InvalidHr` (`blank_name`, `too_long`, `bad_address`,
    /// `bad_secret_name`, `bad_modality`, `not_allowed`); `Offline`,
    /// `SignedOut`, `Rejected`.
    pub fn hr_register_model_provider(
        &self,
        name: &str,
        base_url: &str,
        secret: Option<&str>,
        accepts: &[String],
    ) -> Result<String> {
        self.core
            .hr()
            .hr_register_model_provider(name, base_url, secret, accepts)
    }

    /// Points a route at a provider and model, active, with what it
    /// accepts; the rest of its configuration (a time limit) is kept. The
    /// next turn uses it (online; staff only).
    ///
    /// # Errors
    /// `InvalidHr` (`blank_model`, `too_long`, `bad_modality`, `not_found`
    /// for a route or provider that is not there, `not_allowed`);
    /// `Offline`, `SignedOut`, `Rejected`.
    pub fn hr_assign_model_route(
        &self,
        route_id: &str,
        provider_id: &str,
        model: &str,
        accepts: &[String],
    ) -> Result<()> {
        self.core
            .hr()
            .hr_assign_model_route(route_id, provider_id, model, accepts)
    }

    /// Turns a provider on or off (online; staff only).
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `not_allowed`); `Offline`, `SignedOut`,
    /// `Rejected`.
    pub fn hr_set_model_provider_active(&self, provider_id: &str, active: bool) -> Result<()> {
        self.core
            .hr()
            .hr_set_model_provider_active(provider_id, active)
    }

    /// Runs an action the member confirmed, checked again whole: the
    /// tool, its params, this member's role, then the record it names.
    /// A write goes through the same path as the screens' (queued, or
    /// online for sending a document). `today` is the member's day
    /// (`YYYY-MM-DD`), stamped on a message marked sent.
    ///
    /// # Errors
    /// `InvalidHr`: `unknown_tool`, `bad_param`, `not_allowed`,
    /// `not_found` (nothing by that name), `bad_status` (a document that
    /// cannot be approved, or sent before it is approved),
    /// `already_sent`, `bad_email`, `bad_language`, and the writes' own;
    /// `Offline` and the rest when sending a document.
    pub fn hr_run_action(
        &self,
        tool_id: &str,
        params: &str,
        lang: &str,
        today: &str,
    ) -> Result<HrActionOutcome> {
        self.core.hr().hr_run_action(tool_id, params, lang, today)
    }

    /// How far the organization lets its members' assistants go, kind by
    /// kind (ADR-0034): only the kinds it lowers. None outside an
    /// organization.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_agent_ceiling(&self) -> Result<Vec<crate::agent::AgentCap>> {
        self.core.hr().hr_agent_ceiling()
    }

    /// Sets the organization's ceiling (an admin's), replacing the one
    /// before; synced with the organization's settings. What waits in a
    /// kind turned off is withdrawn here at once.
    ///
    /// # Errors
    /// `InvalidHr`: `no_organization`, `not_allowed`; `Rejected`:
    /// `unknown_kind`, `unknown_level`.
    pub fn hr_set_agent_ceiling(
        &self,
        caps: &[crate::agent::AgentCap],
    ) -> Result<Vec<crate::agent::AgentCap>> {
        self.core.hr().hr_set_agent_ceiling(caps)
    }

    /// The vault's bytes at rest, for the app to keep (see the module).
    ///
    /// # Errors
    /// As [`Store::at_rest`].
    pub fn vault_snapshot(&self) -> Result<Vec<u8>> {
        self.core.vault_snapshot()
    }

    /// As the corresponding method on [`Core`].
    pub fn vault_changes(&self) -> u64 {
        self.core.vault_changes()
    }

    /// Everything assessed about a candidate, from the device's copy
    /// (offline). Empty for a member who is not an owner or admin, or who
    /// may not open Hiring.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_candidate_assessment(&self, candidate_id: &str) -> Result<HrAssessment> {
        self.core.hr().hr_candidate_assessment(candidate_id)
    }
}

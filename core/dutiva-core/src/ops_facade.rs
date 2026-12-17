//! Dutiva Ops's owned product facade (ADR-0031).
//!
//! `OpsCore` is the object product adapters hold. The estate's rules stay in
//! the `ops*` modules; this facade exposes Ops plus the shared account,
//! sync, vault and assistant services without exposing another product's core
//! surface.

use std::path::Path;

use crate::api::{Core, SyncReport};
use crate::error::Result;
use crate::ops::{
    OpsAuditEvent, OpsCoreRef, OpsDoor, OpsExportFile, OpsHelmProposal, OpsHome, OpsInvitation,
    OpsMembership, OpsNotification, OpsRecordKind, OpsRecordRef, OpsTeamMember,
};
use crate::ops_finance::{
    OpsAccount, OpsAccountBalance, OpsCapitalCall, OpsCommitment, OpsDeal, OpsEntity,
    OpsFinanceDecision, OpsHolding, OpsMovement, OpsParty,
};
use crate::ops_governance::{OpsFiling, OpsGovDecision, OpsGovRecord, OpsOfficer, OpsShareholder};
use crate::ops_helm::{
    OpsAttachment, OpsHelmDraft, OpsHelmMemory, OpsHelmMessage, OpsHelmReply, OpsHelmSettled,
    OpsHelmSummary, OpsHelmThread, OpsHelmTools, OpsHelmTurn, OpsOwnModel,
};
use crate::ops_records::{OpsDocument, OpsDocumentLink, OpsDocumentVersion, OpsKnowledgeEntry};
use crate::ops_relationships::{
    OpsActivity, OpsCommsDraft, OpsCommsLog, OpsCompany, OpsContact, OpsOpportunity,
};
use crate::ops_work::{OpsApproval, OpsPlan, OpsPlanStep, OpsTask, OpsWorkflow, OpsWorkflowRun};

/// Ops's owned product core. Thread-safe; hold one for the app's lifetime.
pub struct OpsCore {
    core: Core,
}

macro_rules! delegate {
    ($($(#[$meta:meta])* pub fn $name:ident(&self $(, $arg:ident : $ty:ty)* $(,)?) -> $ret:ty;)*) => {
        impl OpsCore {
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
        impl OpsCore {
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

impl OpsCore {
    /// Opens Dutiva Ops against its Supabase project: the member's
    /// organizations and their estate in a vault of its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    pub fn open(db_path: &Path, key: &[u8; 32], url: &str, anon_key: &str) -> Result<Self> {
        Core::open_ops(db_path, key, url, anon_key).map(|core| Self { core })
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

    pub(crate) fn borrow(&self) -> OpsCoreRef<'_> {
        OpsCoreRef::new(&self.core)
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
    /// The organizations this member belongs to, as last read (offline);
    /// an expired one included, flagged.
    ///
    /// # Errors
    /// `InvalidOps("not_ops")` outside Ops; a store failure.
    pub fn ops_memberships(&self) -> Result<Vec<OpsMembership>>;
    /// The organization the member works in: the one chosen, else the first.
    ///
    /// # Errors
    /// As [`Core::ops_memberships`].
    pub fn ops_active_membership(&self) -> Result<Option<OpsMembership>>;
    /// Works in another of the member's organizations.
    ///
    /// # Errors
    /// `InvalidOps("not_a_member")` for an organization not theirs.
    pub fn set_ops_active_organization(&self, organization_id: &str) -> Result<()>;
    /// The door (online): claims any invitation waiting for this email,
    /// then reads the member's organizations and each one's team.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`; `InvalidOps("not_ops")`.
    pub fn ops_door(&self) -> Result<OpsDoor>;
    /// Creates the member's organization (self-serve); they are its owner
    /// and work in it.
    ///
    /// # Errors
    /// `InvalidOps` (`blank_name`, `too_long`, `not_signed_in`); the
    /// remote's errors.
    pub fn ops_create_organization(&self, name: &str) -> Result<OpsDoor>;
    /// Leaves the active organization (online; an expired member may too);
    /// its records leave this device.
    ///
    /// # Errors
    /// `InvalidOps` (`no_organization`, `not_a_member`, `last_owner`); the
    /// remote's errors.
    pub fn ops_leave_organization(&self) -> Result<OpsDoor>;
    /// The member's own id in the active organization (what an assignee or
    /// an author names), as the last sync read the team.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_my_member_id(&self) -> Result<Option<String>>;
    /// The active organization's team, by role then joining (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_team(&self) -> Result<Vec<OpsTeamMember>>;
    /// The member's organizations that keep their account (offline): those
    /// they alone own while others still belong, open ones only (the
    /// server's `last_owner` rule for `delete-account`), as the door last
    /// read each team. Empty when nothing stands in the way; after a
    /// `last_owner` refusal the door has just been read again, so these are
    /// the ones the server named. The member names another owner in each,
    /// or leaves it, first.
    ///
    /// # Errors
    /// `InvalidOps("not_ops")` outside Ops; a store failure.
    pub fn ops_delete_account_blockers(&self) -> Result<Vec<OpsMembership>>;
    /// Sets a member's role, a consultant's modules and the access window
    /// together (online; owners and admins; only an owner touches an
    /// owner). The team is read again.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_role`, `bad_modules`,
    /// `bad_expiry`, `not_found`, `last_owner`); the remote's errors.
    pub fn ops_set_role(
        &self,
        user_id: &str,
        role: &str,
        modules: &[String],
        access_expires_at: Option<&str>,
    ) -> Result<()>;
    /// Removes someone from the active organization (online; owners and
    /// admins; the last owner stays).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `not_found`, `last_owner`); the
    /// remote's errors.
    pub fn ops_remove_member(&self, user_id: &str) -> Result<()>;
    /// Invites an address into the active organization (online; owners and
    /// admins; `ops_invite`): any role but owner, a consultant into at least
    /// one module, the membership's window once claimed. Nothing is sent:
    /// the app hands the note ([`Core::ops_invitation_mailto`]) to the
    /// inviter's own mail. The invitation's id.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_email`, `bad_role`, `bad_modules`,
    /// `bad_expiry`, `already_member`, `already_invited`); the remote's
    /// errors.
    pub fn ops_invite(
        &self,
        email: &str,
        role: &str,
        modules: &[String],
        access_expires_at: Option<&str>,
    ) -> Result<String>;
    /// The note that invites `email` into the active organization as
    /// `role`, as a `mailto:` for the inviter's own mail, in `lang`'s words
    /// (`fr`, else English): the organization, the role, where to sign in
    /// ([`OPS_SIGN_IN_URL`]) and with which address. Offline; Ops sends
    /// nothing.
    ///
    /// # Errors
    /// `InvalidOps` (`bad_email`, `bad_role`, `no_organization`).
    pub fn ops_invitation_mailto(&self, email: &str, role: &str, lang: &str) -> Result<String>;
    /// How far the organization lets Helm go, kind by kind (ADR-0034).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_agent_ceiling(&self) -> Result<Vec<crate::agent::AgentCap>>;
    /// Sets the organization's ceiling (an admin's), replacing the one
    /// before. What waits in a kind turned off is withdrawn here at once.
    ///
    /// # Errors
    /// `InvalidOps`: `no_organization`, `not_allowed`; `Rejected`:
    /// `unknown_kind`, `unknown_level`; the remote's errors.
    pub fn ops_set_agent_ceiling(
        &self,
        caps: &[crate::agent::AgentCap],
    ) -> Result<Vec<crate::agent::AgentCap>>;
    /// Edits the active organization's profile (online; owners and admins;
    /// `ops_update_org`): its name, legal name, country (two letters) and
    /// default language (`en`, `fr`); `None` keeps a field. The door is read
    /// again.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_name`, `too_long`,
    /// `bad_country`, `bad_locale`); the remote's errors.
    pub fn ops_update_organization(
        &self,
        name: Option<&str>,
        legal_name: Option<&str>,
        country: Option<&str>,
        default_locale: Option<&str>,
    ) -> Result<()>;
    /// Sets the name the member goes by, which their teams see (online;
    /// their own profile; blank: none). The door is read again.
    ///
    /// # Errors
    /// `InvalidOps("too_long")` past 120 characters; the remote's errors.
    pub fn ops_set_display_name(&self, name: &str) -> Result<()>;
    /// The active organization's open invitations (online; owners and
    /// admins).
    ///
    /// # Errors
    /// `InvalidOps("not_allowed")`; the remote's errors.
    pub fn ops_invitations(&self) -> Result<Vec<OpsInvitation>>;
    /// Withdraws an open invitation (online; owners and admins).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `not_found`); the remote's errors.
    pub fn ops_withdraw_invitation(&self, id: &str) -> Result<()>;
    /// Deletes any record by its kind (`company`, `contact`, `opportunity`,
    /// `activity`, `comms_draft`, `comms_log`, `task`, `plan`, `plan_step`,
    /// `workflow`, `approval`, `document`, `document_link`, `knowledge`,
    /// `entity`, `party`, `account`, `movement`, `holding`, `deal`,
    /// `commitment`, `capital_call`, `finance_decision`, `gov_record`,
    /// `gov_decision`, `officer`, `shareholder`, `filing`, `notification`)
    /// (offline, queued), by the module's delete floor. A document's
    /// version is never deleted but with its document; what the server
    /// writes is not deleted here.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `immutable`, `not_found`,
    /// `no_organization`).
    pub fn ops_delete_record(&self, kind: &str, id: &str) -> Result<()>;
    /// Accepts the authoritative server copy for one conflicted mutable
    /// record, or the server's deletion of it.
    ///
    /// # Errors
    /// `InvalidOps` (`bad_kind`, `not_conflicted`, `no_organization`).
    pub fn ops_use_server_row(&self, kind: &str, id: &str) -> Result<()>;
    /// Reapplies this device's conflicting mutation over the server revision
    /// read with the conflict, as a new operation. A conflicted deletion is
    /// reapplied as a deletion.
    ///
    /// # Errors
    /// `InvalidOps` (`bad_kind`, `not_conflicted`, `no_organization`).
    pub fn ops_keep_local_row(&self, kind: &str, id: &str) -> Result<()>;
    /// The member's notifications, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_notifications(&self) -> Result<Vec<OpsNotification>>;
    /// Marks a notification read (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_found`, `no_organization`).
    pub fn ops_mark_notification_read(&self, id: &str) -> Result<()>;
    /// The organization's audit trail, newest first (owners and admins; the
    /// latest 200 as the last sync read them).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_audit_events(&self) -> Result<Vec<OpsAuditEvent>>;
    /// Helm's proposals for this member and the organization, newest first,
    /// as the last sync read them (settled through Helm).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_helm_proposals(&self) -> Result<Vec<OpsHelmProposal>>;
    /// Home as of `now` (RFC 3339 with the member's offset; blank for this
    /// moment in UTC): the member's tasks due that day and those late,
    /// approvals they may decide, open opportunities, the records changed
    /// last, filings due within 30 days or late, unread notifications. From
    /// stored rows only, within the member's reach.
    ///
    /// # Errors
    /// `InvalidOps("bad_date")`; a store failure.
    pub fn ops_home(&self, now: &str) -> Result<OpsHome>;
    /// Every kind of record the organization keeps (the team aside), with
    /// its table, the modules that reach it, whether a document may be
    /// linked to it or an approval asked of it, and what this member may
    /// do with it (offline). The app asks this instead of keeping a list.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_record_kinds(&self) -> Result<Vec<OpsRecordKind>>;
    /// The stored records of a table the member reaches, each with what a
    /// person would call it, by that title (offline): what a link or an
    /// approval offers. A merged contact is left out.
    ///
    /// # Errors
    /// `InvalidOps("bad_entity")` for a table Ops doesn't keep.
    pub fn ops_records_of(&self, table: &str) -> Result<Vec<OpsRecordRef>>;
    /// What a person would call a stored record of `table`, if it is here
    /// and the member reaches it (offline): an approval's subject, a link.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_record_title(&self, table: &str, id: &str) -> Result<Option<String>>;
    /// Everything the member reaches in the active organization, from the
    /// device's copy as of the last sync and what waits to be sent, as one
    /// JSON document (offline): the organization's profile, the member, the
    /// team, each module's records by table (money as exact decimal text
    /// beside its currency, dates as stored), their notifications, and the
    /// trail for owners and admins. No other organization's rows, no key
    /// or token. The trail's `export` row goes on the next sync. `lang`
    /// (`fr`, else English) words the note.
    ///
    /// # Errors
    /// `InvalidOps` (`no_organization`, `not_allowed` past the window); a
    /// store failure.
    pub fn ops_export(&self, lang: &str) -> Result<String>;
    /// Each table the member reaches that holds a record, as one CSV file
    /// (`crm_companies.csv`; offline; RFC 4180, a header of every column,
    /// `id` first; a list or an object as its JSON): the same rows as
    /// [`Core::ops_export`], one export for the trail.
    ///
    /// # Errors
    /// `InvalidOps` (`no_organization`, `not_allowed` past the window); a
    /// store failure.
    pub fn ops_export_csv(&self) -> Result<Vec<OpsExportFile>>;
    /// The documents, the latest changed first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_documents(&self) -> Result<Vec<OpsDocument>>;
    /// Saves a document's details (offline, queued); its versions come
    /// from [`Core::ops_add_document_version`].
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`,
    /// `bad_folder`, `bad_tag`, `bad_status`, `no_version`, `not_found`).
    pub fn ops_save_document(&self, d: &OpsDocument) -> Result<String>;
    /// A document's versions, by number (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_document_versions(&self, document_id: &str) -> Result<Vec<OpsDocumentVersion>>;
    /// Adds a version to a document (offline, queued): numbered after the
    /// last, at `storage_path` (blank: the organization's place for it),
    /// its text kept with it (at most 1 MiB) and its hash computed here; it
    /// becomes the document's current version. Its id.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `too_long`, `not_found`).
    pub fn ops_add_document_version(
        &self,
        document_id: &str,
        storage_path: &str,
        content: &str,
    ) -> Result<String>;
    /// Other documents with the same content as this one (a warning; never
    /// merged).
    ///
    /// # Errors
    /// `InvalidOps("not_found")`; a store failure.
    pub fn ops_document_duplicates(&self, id: &str) -> Result<Vec<String>>;
    /// The links from documents to records (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_document_links(&self) -> Result<Vec<OpsDocumentLink>>;
    /// The documents linked to a record (offline): records surface their
    /// documents by link.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_documents_for(
        &self,
        entity_type: &str,
        entity_id: &str,
    ) -> Result<Vec<OpsDocument>>;
    /// Links a document to a record (offline, queued), once.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_entity`, `duplicate`,
    /// `not_found`).
    pub fn ops_save_document_link(&self, l: &OpsDocumentLink) -> Result<String>;
    /// The knowledge entries, by title (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_knowledge(&self) -> Result<Vec<OpsKnowledgeEntry>>;
    /// Saves a knowledge entry (offline, queued); nothing returns to draft.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`, `bad_kind`,
    /// `bad_tag`, `bad_status`, `not_found`).
    pub fn ops_save_knowledge(&self, k: &OpsKnowledgeEntry) -> Result<String>;
    /// Marks a knowledge entry reviewed now (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `not_found`).
    pub fn ops_mark_knowledge_reviewed(&self, id: &str) -> Result<()>;
    /// The organization's companies, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_companies(&self) -> Result<Vec<OpsCompany>>;
    /// Saves a company (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_name`, `too_long`, `bad_kind`,
    /// `not_found`, `no_organization`).
    pub fn ops_save_company(&self, c: &OpsCompany) -> Result<String>;
    /// The organization's contacts, by name (offline); merged ones are kept
    /// as history, not listed.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_contacts(&self) -> Result<Vec<OpsContact>>;
    /// Saves a contact (offline, queued); its dedupe key is made here and
    /// another unmerged contact with the same one is refused.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_name`, `too_long`, `bad_email`,
    /// `duplicate`, `not_found`, `no_organization`).
    pub fn ops_save_contact(&self, c: &OpsContact) -> Result<String>;
    /// Merges a contact into another (offline, queued): `from` points at
    /// `into` and its activities move there. Nothing is deleted.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_merge`, `not_found`).
    pub fn ops_merge_contact(&self, from: &str, into: &str) -> Result<()>;
    /// The organization's opportunities, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_opportunities(&self) -> Result<Vec<OpsOpportunity>>;
    /// Saves an opportunity (offline, queued). Its stage moves among
    /// `lead`, `qualified` and `proposal`, then to `won` or `lost`, which
    /// stay; `closed_at` is stamped on closing; a reason only when lost.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_company`, `blank_title`,
    /// `too_long`, `bad_stage`, `terminal_stage`, `bad_reason`,
    /// `bad_amount`, `bad_currency`, `bad_date`, `bad_member`,
    /// `not_found`, `no_organization`).
    pub fn ops_save_opportunity(&self, o: &OpsOpportunity) -> Result<String>;
    /// The organization's activities, latest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_activities(&self) -> Result<Vec<OpsActivity>>;
    /// Logs an activity (offline, queued); its links must be stored here.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_kind`, `too_long`, `bad_date`,
    /// `bad_member`, `not_found`, `no_organization`).
    pub fn ops_save_activity(&self, a: &OpsActivity) -> Result<String>;
    /// The organization's comms drafts, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_comms_drafts(&self) -> Result<Vec<OpsCommsDraft>>;
    /// Saves a comms draft (offline, queued): `draft ⇄ approved`, or
    /// `dismissed`. A recorded or dismissed draft is final; `sent_recorded`
    /// comes only from [`Core::ops_record_comms_sent`].
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_channel`, `bad_status`,
    /// `terminal_stage`, `bad_email`, `too_long`, `not_found`,
    /// `no_organization`).
    pub fn ops_save_comms_draft(&self, d: &OpsCommsDraft) -> Result<String>;
    /// The `mailto:` that hands a draft to the member's own mail, to its
    /// `to_address` (blank: the person picks), in `lang`'s words (the other
    /// language's when those are blank). Ops never sends.
    ///
    /// # Errors
    /// `InvalidOps` (`not_found`, `no_organization`).
    pub fn ops_comms_mailto(&self, id: &str, lang: &str) -> Result<String>;
    /// Records that a draft went out, as the member attests (now, or the
    /// time given): `sent_recorded`, final.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `terminal_stage`, `bad_date`,
    /// `not_found`).
    pub fn ops_record_comms_sent(&self, id: &str, at: Option<&str>) -> Result<()>;
    /// The organization's comms log, latest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_comms_log(&self) -> Result<Vec<OpsCommsLog>>;
    /// Logs a correspondence (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_channel`, `bad_direction`,
    /// `too_long`, `bad_date`, `not_found`, `no_organization`).
    pub fn ops_save_comms_log(&self, l: &OpsCommsLog) -> Result<String>;
    /// The tasks, with `overdue` as of now (offline): open ones by due
    /// date, then the closed.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_tasks(&self) -> Result<Vec<OpsTask>>;
    /// Saves a task (offline, queued). A new one is open, in progress or
    /// blocked; done and cancelled are final.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`,
    /// `bad_status`, `bad_priority`, `bad_source`, `bad_recurrence`,
    /// `bad_date`, `bad_member`, `not_found`, `no_organization`).
    pub fn ops_save_task(&self, t: &OpsTask) -> Result<String>;
    /// Moves a task to another status (offline, queued), as a save would.
    ///
    /// # Errors
    /// As [`Core::ops_save_task`].
    pub fn ops_set_task_status(&self, id: &str, status: &str) -> Result<()>;
    /// The plans, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_plans(&self) -> Result<Vec<OpsPlan>>;
    /// Saves a plan (offline, queued): `draft ⇄ proposed`, `active →
    /// completed`, anything but archived to `archived`. Activating is
    /// [`Core::ops_activate_plan`].
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`,
    /// `bad_status`, `not_found`, `no_organization`).
    pub fn ops_save_plan(&self, p: &OpsPlan) -> Result<String>;
    /// Activates a draft or proposed plan starting on `start`
    /// (`YYYY-MM-DD`): each step becomes a task, due `offset_days` after
    /// the start, assigned to its default, sourced to the step. Its id.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_status`, `no_steps`, `bad_date`,
    /// `not_found`).
    pub fn ops_activate_plan(&self, id: &str, start: &str) -> Result<Vec<String>>;
    /// A plan's steps, in order (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_plan_steps(&self, plan_id: &str) -> Result<Vec<OpsPlanStep>>;
    /// Saves a plan's step (offline, queued); a new one at position 0 goes
    /// after the last. Two steps never share a place.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_plan`, `blank_title`, `too_long`,
    /// `bad_position`, `bad_offset`, `bad_member`, `not_found`).
    pub fn ops_save_plan_step(&self, s: &OpsPlanStep) -> Result<String>;
    /// Moves a step to `position` (from 1; past the end is the end) and
    /// renumbers its plan 1, 2, 3… (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_position`, `not_found`).
    pub fn ops_move_plan_step(&self, id: &str, position: u32) -> Result<()>;
    /// The workflows, by title (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_workflows(&self) -> Result<Vec<OpsWorkflow>>;
    /// Saves a workflow (offline, queued): its steps in order, its
    /// recurrence, whether it fires.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`,
    /// `bad_recurrence`, `bad_date`, `not_found`).
    pub fn ops_save_workflow(&self, w: &OpsWorkflow) -> Result<String>;
    /// The workflows' latest runs, newest first, as the server wrote them.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_workflow_runs(&self) -> Result<Vec<OpsWorkflowRun>>;
    /// Fires an active workflow by hand (online; Work's write;
    /// `ops_start_workflow`), about one linkable record or none: what waits
    /// is sent first, then the server writes the run and an open task per
    /// step, sourced to the run, which are read back. The run's id.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `not_found`, `workflow_paused`,
    /// `no_steps`, `bad_subject`); the remote's errors.
    pub fn ops_start_workflow(
        &self,
        workflow_id: &str,
        subject_type: Option<&str>,
        subject_id: Option<&str>,
    ) -> Result<String>;
    /// The approvals, pending first, then newest (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_approvals(&self) -> Result<Vec<OpsApproval>>;
    /// Asks for an approval of a record (offline, queued): pending, the
    /// member its requester. A subject the member reaches must be stored
    /// here. Its id.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_subject`, `too_long`,
    /// `not_found`, `no_organization`).
    pub fn ops_request_approval(
        &self,
        subject_type: &str,
        subject_id: &str,
        note: &str,
    ) -> Result<String>;
    /// Decides a pending approval, once (offline, queued): a manager or
    /// above who isn't its requester; stamped with who and when.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `approval_needs_manager`,
    /// `approval_not_own`, `approval_decided`, `too_long`, `not_found`).
    pub fn ops_decide_approval(&self, id: &str, approve: bool, note: &str) -> Result<()>;
    /// The entities, by legal name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_entities(&self) -> Result<Vec<OpsEntity>>;
    /// Saves an entity (offline, queued); its parent never makes a cycle.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_name`, `too_long`, `bad_kind`,
    /// `entity_cycle`, `bad_percent`, `not_found`).
    pub fn ops_save_entity(&self, e: &OpsEntity) -> Result<String>;
    /// The parties, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_parties(&self) -> Result<Vec<OpsParty>>;
    /// Saves a party (offline, queued). Its CRM company, when the member
    /// reaches relationships, must be stored here.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_name`, `too_long`, `bad_type`,
    /// `bad_email`, `not_found`).
    pub fn ops_save_party(&self, p: &OpsParty) -> Result<String>;
    /// The accounts, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_accounts(&self) -> Result<Vec<OpsAccount>>;
    /// Saves an account (offline, queued); its currency is fixed once it
    /// has movements.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `blank_name`, `too_long`,
    /// `bad_kind`, `bad_currency`, `currency_fixed`, `not_found`).
    pub fn ops_save_account(&self, a: &OpsAccount) -> Result<String>;
    /// The movements, latest booked first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_movements(&self) -> Result<Vec<OpsMovement>>;
    /// Books a movement (offline, queued): signed, never zero, in its
    /// account's currency.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_account`, `bad_amount`,
    /// `bad_currency`, `wrong_currency`, `bad_kind`, `bad_date`,
    /// `too_long`, `not_found`).
    pub fn ops_save_movement(&self, m: &OpsMovement) -> Result<String>;
    /// An account's balance: the exact sum of its stored movements, in its
    /// currency (offline). A record, not a ledger: what was booked here.
    ///
    /// # Errors
    /// `InvalidOps("not_found")`; a store failure.
    pub fn ops_account_balance(&self, account_id: &str) -> Result<String>;
    /// Every account's balance at once (offline): the exact sum of each
    /// one's stored movements, in its currency, for each account the member
    /// reaches.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_account_balances(&self) -> Result<Vec<OpsAccountBalance>>;
    /// The holdings (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_holdings(&self) -> Result<Vec<OpsHolding>>;
    /// Saves a holding (offline, queued); its position's amounts exact.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `bad_kind`, `bad_number`,
    /// `bad_amount`, `bad_currency`, `bad_date`, `not_found`).
    pub fn ops_save_holding(&self, h: &OpsHolding) -> Result<String>;
    /// The deals, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_deals(&self) -> Result<Vec<OpsDeal>>;
    /// Saves a deal (offline, queued): its stage moves among the open ones
    /// or to `closed` or `passed`, which stay.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `blank_title`,
    /// `too_long`, `bad_kind`, `bad_stage`, `terminal_stage`,
    /// `bad_amount`, `bad_currency`, `bad_date`, `bad_member`,
    /// `not_found`).
    pub fn ops_save_deal(&self, d: &OpsDeal) -> Result<String>;
    /// The commitments, each with `called` the exact sum of its received
    /// calls (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_commitments(&self) -> Result<Vec<OpsCommitment>>;
    /// Saves a commitment (offline, queued). `called` is never sent; the
    /// commitment can't drop below what has been received, nor change
    /// currency once called.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_party`, `no_entity`, `bad_amount`,
    /// `bad_currency`, `over_committed`, `currency_fixed`, `bad_date`,
    /// `not_found`).
    pub fn ops_save_commitment(&self, c: &OpsCommitment) -> Result<String>;
    /// The capital calls, by due day (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_capital_calls(&self) -> Result<Vec<OpsCapitalCall>>;
    /// Saves a capital call (offline, queued) in its commitment's currency;
    /// received, it is dated and counts toward `called`, which may not pass
    /// `committed`.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_commitment`, `bad_status`,
    /// `bad_amount`, `bad_currency`, `wrong_currency`, `bad_date`,
    /// `over_committed`, `too_long`, `not_found`).
    pub fn ops_save_capital_call(&self, c: &OpsCapitalCall) -> Result<String>;
    /// The decision journal, latest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_finance_decisions(&self) -> Result<Vec<OpsFinanceDecision>>;
    /// Writes a decision journal entry (offline, queued), in the member's
    /// own words.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`, `bad_date`,
    /// `not_found`).
    pub fn ops_save_finance_decision(&self, d: &OpsFinanceDecision) -> Result<String>;
    /// The minute book, latest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_gov_records(&self) -> Result<Vec<OpsGovRecord>>;
    /// Saves a minute-book record (offline, queued): `draft → final →
    /// archived`; a final one never returns to draft.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `bad_kind`, `blank_title`,
    /// `too_long`, `bad_status`, `bad_date`, `not_found`).
    pub fn ops_save_gov_record(&self, r: &OpsGovRecord) -> Result<String>;
    /// The governance decisions, latest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_gov_decisions(&self) -> Result<Vec<OpsGovDecision>>;
    /// Saves a governance decision (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `blank_title`, `too_long`,
    /// `bad_date`, `not_found`).
    pub fn ops_save_gov_decision(&self, d: &OpsGovDecision) -> Result<String>;
    /// The directors and officers (offline): serving ones first.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_officers(&self) -> Result<Vec<OpsOfficer>>;
    /// Saves a director or officer (offline, queued); a resignation is not
    /// before the appointment.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `no_party`, `bad_role`,
    /// `too_long`, `bad_date`, `ends_before_start`, `not_found`).
    pub fn ops_save_officer(&self, o: &OpsOfficer) -> Result<String>;
    /// The shareholders, largest holding first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_shareholders(&self) -> Result<Vec<OpsShareholder>>;
    /// Saves a shareholding (offline, queued); the count is exact.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `no_party`, `too_long`,
    /// `bad_number`, `bad_percent`, `bad_date`, `not_found`).
    pub fn ops_save_shareholder(&self, h: &OpsShareholder) -> Result<String>;
    /// The filings, by due day (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_filings(&self) -> Result<Vec<OpsFiling>>;
    /// Saves a filing (offline, queued). A new one is `upcoming` (blank) or
    /// `filed` (on `filed_at`, today when blank); a held one keeps its
    /// status, which only the sweep moves by date
    /// ([`Core::ops_mark_filing_filed`] records it filed,
    /// [`Core::ops_unfile_filing`] takes that back); a filed one is edited
    /// only once taken back.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `bad_kind`, `too_long`,
    /// `bad_date`, `filing_status_by_sweep`, `already_filed`, `not_found`).
    pub fn ops_save_filing(&self, f: &OpsFiling) -> Result<String>;
    /// Takes back a filing's filed mark (offline, queued): `upcoming` again,
    /// its filed day cleared; the sweep re-dates it on its next pass.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_status` when it isn't filed,
    /// `not_found`).
    pub fn ops_unfile_filing(&self, id: &str) -> Result<()>;
    /// Records a filing filed, on `on` (today when blank): a member's
    /// record that it was filed, not a certification. Final.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `already_filed`, `bad_date`,
    /// `not_found`).
    pub fn ops_mark_filing_filed(&self, id: &str, on: Option<&str>) -> Result<()>;
    /// Where Helm thinks on this device: `dutiva` (the default), `device`
    /// or `own`.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_helm_brain(&self) -> Result<String>;
    /// Chooses where Helm thinks on this device; never synced. `own` needs
    /// the member's model first.
    ///
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a store failure.
    pub fn set_ops_helm_brain(&self, brain: &str) -> Result<()>;
    /// The member's own model, if set.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_helm_own_model(&self) -> Result<Option<OpsOwnModel>>;
    /// Keeps the member's own model: a private address, or a cloud provider
    /// over `https` with their own key (ADR-0023, decision 5). A key typed
    /// here is kept in the vault and sent only to that address; changing
    /// the address forgets it.
    ///
    /// # Errors
    /// `InvalidOps("blank_name")` without a model; `chat_base`'s refusals;
    /// a store failure.
    pub fn set_ops_helm_own_model(
        &self,
        url: &str,
        model: &str,
        key: Option<String>,
    ) -> Result<()>;
    /// Forgets the member's own model and its key; Helm goes back to
    /// `dutiva` if he was there.
    ///
    /// # Errors
    /// A store failure.
    pub fn clear_ops_helm_own_model(&self) -> Result<()>;
    /// The models an own address offers (for "Find it for me").
    ///
    /// # Errors
    /// `Offline` when it cannot be reached; `Rejected("needs_key")`;
    /// `Server`.
    pub fn ops_helm_own_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>>;
    /// What this member's Helm is told of: the role, the tier the server
    /// derives from it, and the tools (online).
    ///
    /// # Errors
    /// `Rejected` (the server's codes); `Offline`; `InvalidOps`
    /// (`no_organization`, `not_allowed`).
    pub fn ops_helm_tools(&self) -> Result<OpsHelmTools>;
    /// The member's conversations with Helm in the active organization,
    /// newest first (offline): the server's as last read, and those kept on
    /// this device.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_helm_threads(&self) -> Result<Vec<OpsHelmThread>>;
    /// Reads the member's server conversations again (online,
    /// `chat_threads`): titles and times, the messages kept here staying
    /// until a conversation is read again; one gone from the server leaves.
    ///
    /// # Errors
    /// `Rejected` (the server's codes); `Offline`; `InvalidOps`.
    pub fn ops_helm_refresh_threads(&self) -> Result<Vec<OpsHelmThread>>;
    /// A conversation's messages as kept here (offline), each proposal with
    /// its status as last read.
    ///
    /// # Errors
    /// `Rejected("thread_not_found")`; `InvalidOps("no_organization")`.
    pub fn ops_helm_messages(&self, thread_id: &str) -> Result<Vec<OpsHelmMessage>>;
    /// Reads a server conversation's history again (online, `chat_history`,
    /// the last 120 turns) into the copy kept here.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`, the server's codes); `Offline`.
    pub fn ops_helm_history(&self, thread_id: &str) -> Result<Vec<OpsHelmMessage>>;
    /// Sends the member's words to Helm where he thinks: `dutiva` (online,
    /// `ops-ai`: images and text files ride along) or `own` (their model,
    /// called here; text files only). On `device` the app runs the turn
    /// ([`Core::ops_helm_local_turn`]). A crisis turn goes nowhere, keeps
    /// nothing and gets the fixed reply.
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`, `use_device`,
    /// `thread_not_found`, `attach_*`, `image_dutiva_only`, the server's or
    /// the own model's codes); `InvalidOps` (`bad_locale`,
    /// `no_organization`, `not_allowed`); `Offline`.
    pub fn ops_helm_send(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[OpsAttachment],
    ) -> Result<OpsHelmReply>;
    /// Asks Helm again for a server conversation's last answer (online,
    /// `chat_regenerate`): the stale answer goes once the fresh one lands.
    /// The crisis rule reads the conversation first.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`, `nothing_to_regenerate`, the server's
    /// codes); `InvalidOps("bad_locale")`; `Offline`.
    pub fn ops_helm_regenerate(&self, thread_id: &str, lang: &str) -> Result<OpsHelmReply>;
    /// Undoes the drafts Helm made in an assistant turn, while each is still
    /// as written (online, `chat_undo`: a comms draft dismissed, a plan, a
    /// document or an entry archived, an unconfirmed memory withdrawn); the
    /// turn's drafts are marked undone here. How many went back.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`, `not_undoable`, `not_found`);
    /// `Offline`.
    pub fn ops_helm_undo(&self, thread_id: &str, message_id: &str) -> Result<u32>;
    /// The member's rating of an assistant turn (online, `chat_feedback`):
    /// `1`, `-1` (with a reason of up to 80 characters, if they give one)
    /// or `0` to take it back.
    ///
    /// # Errors
    /// `Rejected` (`bad_feedback`, `thread_not_found`, `not_found`);
    /// `Offline`.
    pub fn ops_helm_feedback(
        &self,
        thread_id: &str,
        message_id: &str,
        rating: i32,
        reason: Option<String>,
    ) -> Result<()>;
    /// Renames a conversation: a server one online (`chat_thread_rename`),
    /// one kept here at once.
    ///
    /// # Errors
    /// `Rejected` (`bad_title`, `thread_not_found`, the server's codes);
    /// `Offline`.
    pub fn ops_helm_rename_thread(&self, thread_id: &str, title: &str) -> Result<()>;
    /// Clears a conversation's messages and keeps the conversation: a server
    /// one online (`chat_clear`), one kept here at once.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`, the server's codes); `Offline`.
    pub fn ops_helm_clear_thread(&self, thread_id: &str) -> Result<()>;
    /// Deletes a conversation with its messages: a server one online
    /// (`chat_thread_delete`); one kept on this device only is forgotten here.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`, the server's codes); `Offline`.
    pub fn ops_helm_delete_thread(&self, thread_id: &str) -> Result<()>;
    /// The turn for a model on this device: Helm's rules, the conversation
    /// kept here and the member's words (text files inlined; never a record,
    /// never an image); or, for a crisis turn, the fixed reply and nothing
    /// to run.
    ///
    /// # Errors
    /// As [`Core::ops_helm_send`].
    pub fn ops_helm_local_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[OpsAttachment],
    ) -> Result<OpsHelmTurn>;
    /// Files a reply from this device's model (or the member's own) in the
    /// conversation kept here; a new one gets a `local-…` id.
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `thread_not_found`); `Server("local_empty")`.
    pub fn ops_helm_local_answer(
        &self,
        thread_id: Option<&str>,
        text: &str,
        reply: &str,
        file_names: &[String],
    ) -> Result<OpsHelmReply>;
    /// The proposals waiting for a person (`proposed`), newest first
    /// (offline): Home's inbox.
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_helm_inbox(&self) -> Result<Vec<OpsHelmProposal>>;
    /// Confirms one of Helm's proposals (online, `confirm-proposal`): what
    /// waits is sent first; the server checks the confirmer's tier again,
    /// runs the tool under their own session and records the outcome; the
    /// records are read back. A `failed` outcome carries the database's code
    /// in the core's words.
    ///
    /// # Errors
    /// `Rejected` (`not_in_tier` for a viewer or a consultant, `not_pending`,
    /// `not_found`, `bad_params`, `unknown_tool`, `not_a_commit`); `Server`
    /// (`execution_in_progress` while its lease is still uncertain); `Offline`.
    pub fn ops_helm_confirm(&self, proposal_id: &str) -> Result<OpsHelmSettled>;
    /// Dismisses one of Helm's proposals (online, `dismiss-proposal`): a
    /// member's own, or an organization-wide one unless they are a viewer or
    /// a consultant. Nothing runs.
    ///
    /// # Errors
    /// `Rejected` (`not_allowed`, `not_pending`, `not_found`); `Offline`.
    pub fn ops_helm_dismiss(&self, proposal_id: &str) -> Result<OpsHelmSettled>;
    /// A comms draft from what it is for (online, `draft-comms`): it lands
    /// as a draft (origin `helm`) and is read back; its `mailto:` hands it to
    /// the member's own mail, in `lang`. Nothing transmits. A crisis in the
    /// words writes nothing and gets the fixed reply.
    ///
    /// # Errors
    /// `Rejected` (`purpose_required`, `bad_to_address`, `bad_contact_id`,
    /// `unknown_contact`, `not_in_tier`); `InvalidOps` (`not_allowed`,
    /// `bad_locale`, `too_long`); `Offline`.
    pub fn ops_helm_draft_comms(
        &self,
        purpose: &str,
        contact_id: Option<&str>,
        to_address: Option<&str>,
        channel: Option<&str>,
        lang: &str,
    ) -> Result<OpsHelmDraft>;
    /// A document draft from its title and a brief (online,
    /// `draft-document`): a `draft` document with its first version (the
    /// text and its hash), read back.
    ///
    /// # Errors
    /// `Rejected` (`title_and_brief_required`, `bad_folder_path`,
    /// `not_in_tier`); `InvalidOps` (`not_allowed`, `bad_locale`, `too_long`);
    /// `Offline`.
    pub fn ops_helm_draft_document(
        &self,
        title: &str,
        brief: &str,
        document_kind: Option<&str>,
        folder_path: Option<&str>,
        lang: &str,
    ) -> Result<OpsHelmDraft>;
    /// A plan's steps from a goal (online, `draft-plan`): a `proposed` plan
    /// with its steps, read back; activating it stays the person's act.
    ///
    /// # Errors
    /// `Rejected` (`goal_required`, `not_in_tier`); `InvalidOps`
    /// (`not_allowed`, `bad_locale`, `too_long`); `Offline`.
    pub fn ops_helm_draft_plan(
        &self,
        goal: &str,
        title: Option<&str>,
        lang: &str,
    ) -> Result<OpsHelmDraft>;
    /// Up to three memories Helm proposes from a server conversation
    /// (online, `review-memories`): drafts that ride no prompt until a
    /// person keeps them ([`Core::ops_helm_keep_memory`]).
    ///
    /// # Errors
    /// `Rejected` (`not_in_tier` for a viewer, `thread_not_found`,
    /// `unknown_thread`); `Offline`.
    pub fn ops_helm_review_memories(
        &self,
        thread_id: &str,
        lang: &str,
    ) -> Result<Vec<OpsHelmMemory>>;
    /// Keeps a memory Helm proposed: a person confirms it (online,
    /// `confirmed_at`, the column the member may set).
    ///
    /// # Errors
    /// `InvalidOps` (`not_found`, `not_allowed`); `Offline`.
    pub fn ops_helm_keep_memory(&self, id: &str) -> Result<()>;
    /// Forgets a memory Helm proposed (online).
    ///
    /// # Errors
    /// `InvalidOps` (`not_found`, `not_allowed`); `Offline`.
    pub fn ops_helm_forget_memory(&self, id: &str) -> Result<()>;
    /// The organization's (`overview`) or a module's summary (online,
    /// `summary`): the server counts within the member's reach, and a model
    /// only words the counts (`source` `model`), every figure checked;
    /// otherwise the fixed line (`lines`). Writes nothing.
    ///
    /// # Errors
    /// `InvalidOps` (`bad_scope`, `not_allowed` for a module the member
    /// doesn't read, `bad_locale`); `Rejected`; `Offline`.
    pub fn ops_helm_summary(&self, scope: &str, lang: &str) -> Result<OpsHelmSummary>;
    /// Closes the active organization (online; its owner, typing its name):
    /// it closes at once to every member and is purged 30 days later unless
    /// an owner cancels ([`Core::ops_cancel_close_organization`]). The door
    /// is read again; the organization stays listed, `closing`, with its
    /// purge day.
    ///
    /// # Errors
    /// `InvalidOps` (`no_organization`, `not_allowed`, `wrong_name`,
    /// `already_closing`); `Offline`, `SignedOut`.
    pub fn ops_close_organization(&self, confirm_name: &str) -> Result<OpsDoor>;
    /// Takes back the active organization's closing (online; an owner,
    /// before its purge): it opens again to its members.
    ///
    /// # Errors
    /// `InvalidOps` (`no_organization`, `not_allowed`, `not_closing`,
    /// `too_late`); `Offline`, `SignedOut`.
    pub fn ops_cancel_close_organization(&self) -> Result<OpsDoor>;
    /// Deletes the member's Ops account (online, `delete-account`): their
    /// Helm conversations, memories and attachments, their memberships and
    /// profile, then the account itself; the organizations' records stay.
    /// An organization left with no member closes (purged 30 days later)
    /// and is listed. Then this device forgets everything, as signing out
    /// does. Refused while they are the only owner of an open organization
    /// with other members: the door is read again then, so
    /// [`Core::ops_delete_account_blockers`] names those organizations as
    /// the server does.
    ///
    /// # Errors
    /// `InvalidOps("last_owner")`; `InvalidOps("not_ops")`; `Offline`,
    /// `SignedOut`, `Rejected`, and then nothing here is forgotten.
    pub fn ops_delete_account(&self) -> Result<Vec<String>>;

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

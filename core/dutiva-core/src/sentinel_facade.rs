//! Dutiva Sentinel's owned product facade (ADR-0031).
//!
//! `SentinelCore` is the object product adapters hold. The estate's rules stay in
//! the `sentinel*` modules; this facade exposes Sentinel plus the shared account,
//! sync, vault and assistant services without exposing another product's core
//! surface.

use std::path::Path;

use crate::api::{Core, SyncReport};
use crate::error::Result;
use crate::sentinel::{
    SentinelAddressProof, SentinelAsset, SentinelAttestation, SentinelCheck, SentinelControl,
    SentinelCoreRef, SentinelDoor, SentinelFinding, SentinelFindingEvent, SentinelGate,
    SentinelImport, SentinelIntelItem, SentinelManagedEnrollmentStatus,
    SentinelManagedExecutionStatus, SentinelManagedInvitation, SentinelManagedPlanPage,
    SentinelMembership, SentinelMemory, SentinelPostureMark, SentinelProbeRun, SentinelRiskAccept,
    SentinelSuggestion, SentinelSweepRun, SentinelVerification, SentinelWatchItem,
};
use crate::sentinel_book::{
    SentinelChallenge, SentinelInvite, SentinelTeamMember, SentinelVerifyOutcome,
    SentinelWatchSummary,
};
use crate::sentinel_vigil::{
    SentinelAttachment, SentinelOwnModel, SentinelVigilMessage, SentinelVigilReply,
    SentinelVigilThread, SentinelVigilTurn,
};

/// Sentinel's owned product core. Thread-safe; hold one for the app's lifetime.
pub struct SentinelCore {
    core: Core,
}

macro_rules! delegate {
    ($($(#[$meta:meta])* pub fn $name:ident(&self $(, $arg:ident : $ty:ty)* $(,)?) -> $ret:ty;)*) => {
        impl SentinelCore {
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
        impl SentinelCore {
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

impl SentinelCore {
    /// Opens Dutiva Sentinel against its Supabase project: the member's
    /// organizations and their estate in a vault of its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    pub fn open(db_path: &Path, key: &[u8; 32], url: &str, anon_key: &str) -> Result<Self> {
        Core::open_sentinel(db_path, key, url, anon_key).map(|core| Self { core })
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

    pub(crate) fn borrow(&self) -> SentinelCoreRef<'_> {
        SentinelCoreRef::new(&self.core)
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
    ///
    /// # Errors
    /// `InvalidSentinel("not_sentinel")` outside Sentinel; a store failure.
    pub fn sentinel_memberships(&self) -> Result<Vec<SentinelMembership>>;
    /// The organization the member works in: the one chosen, else the first.
    ///
    /// # Errors
    /// As [`Core::sentinel_memberships`].
    pub fn sentinel_active_membership(&self) -> Result<Option<SentinelMembership>>;
    /// Works in another of the member's organizations.
    ///
    /// # Errors
    /// `InvalidSentinel("not_a_member")` for an organization not theirs.
    pub fn set_sentinel_active_organization(&self, organization_id: &str) -> Result<()>;
    /// How far the organization lets Vigil go, kind by kind (ADR-0034).
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_agent_ceiling(&self) -> Result<Vec<crate::agent::AgentCap>>;
    /// Sets the organization's ceiling (an admin's), replacing the one
    /// before. What waits in a kind turned off is withdrawn here at once.
    ///
    /// # Errors
    /// `InvalidSentinel`: `no_organization`, `admin_only`; `Rejected`:
    /// `unknown_kind`, `unknown_level`; the remote's errors.
    pub fn sentinel_set_agent_ceiling(
        &self,
        caps: &[crate::agent::AgentCap],
    ) -> Result<Vec<crate::agent::AgentCap>>;
    /// The door (online): claims any invitation waiting for this email,
    /// then reads the member's organizations.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`; `InvalidSentinel("not_sentinel")`.
    pub fn sentinel_door(&self) -> Result<SentinelDoor>;
    /// Creates the member's organization (self-serve); they are its owner
    /// and work in it.
    ///
    /// # Errors
    /// `InvalidSentinel` (`blank_name`, `too_long`); the remote's errors.
    pub fn sentinel_create_organization(&self, name: &str) -> Result<SentinelDoor>;
    /// Leaves the active organization (online); its estate leaves this
    /// device, with the member's own memories and conversations in it.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `not_a_member`, `last_owner`);
    /// the remote's errors.
    pub fn sentinel_leave_organization(&self) -> Result<SentinelDoor>;
    /// The register (offline): by kind, then identifier; archived assets
    /// only when asked for.
    ///
    /// # Errors
    /// A store failure; `InvalidSentinel("not_sentinel")`.
    pub fn sentinel_assets(&self, include_archived: bool) -> Result<Vec<SentinelAsset>>;
    /// One asset (offline).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub fn sentinel_asset(&self, id: &str) -> Result<SentinelAsset>;
    /// Registers or edits an asset (offline, queued). A new one arrives
    /// unverified; its identifier is put in canonical form and kept once per
    /// kind in the organization, then fixed. Widening the probe policy
    /// (a higher tier, a port added) or declaring an asset internal is an
    /// owner's or admin's; anyone narrows it. An internal asset is never
    /// probed, so its tier stays 0.
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_kind`, `bad_identifier`, `identifier_fixed`,
    /// `duplicate`, `bad_criticality`, `bad_stack`, `bad_policy`,
    /// `bad_port`, `too_many_ports`, `bad_tag`, `too_long`, `admin_only`,
    /// `not_found`, `no_organization`).
    pub fn sentinel_save_asset(&self, a: &SentinelAsset) -> Result<String>;
    /// Archives an asset (or brings it back), offline: an archived asset
    /// leaves the checks' scope.
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub fn sentinel_archive_asset(&self, id: &str, archived: bool) -> Result<()>;
    /// Deletes an asset and everything filed about it (offline, queued): an
    /// owner's or admin's.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `not_found`).
    pub fn sentinel_delete_asset(&self, id: &str) -> Result<()>;
    /// The organization's emergency managed-execution pause state (online).
    /// Database authority state only, never device stop, rollback, network or
    /// execution proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `bad_managed_status`); the remote's errors.
    pub fn sentinel_managed_execution_status(&self) -> Result<SentinelManagedExecutionStatus>;
    /// Sets the organization's emergency managed-execution pause state
    /// (online, owner/admin). Repeating the same state is exact. Database
    /// authority mutation only, never device stop, rollback, network or
    /// execution proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`,
    /// `managed_state_changed`, `bad_managed_status`); the remote's errors.
    pub fn sentinel_managed_set_execution_paused(&self, paused: bool) -> Result<()>;
    /// One asset's managed enrollment and invitation authority (online).
    /// Database authority state only, never device or execution proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `bad_managed_status`); the remote's errors.
    pub fn sentinel_managed_enrollment_status(
        &self,
        asset_id: &str,
    ) -> Result<SentinelManagedEnrollmentStatus>;
    /// Mints a one-use managed-enrollment invitation (online). Its secret is
    /// returned once and never persisted by the core.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `bad_managed_status`); the remote's errors.
    pub fn sentinel_managed_invite(&self, asset_id: &str) -> Result<SentinelManagedInvitation>;
    /// Cancels an outstanding managed-enrollment invitation (online).
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `managed_state_changed`); the remote's errors.
    pub fn sentinel_managed_withdraw_invitation(
        &self,
        asset_id: &str,
        invitation_id: &str,
    ) -> Result<()>;
    /// Revokes an active managed enrollment (online). Authority reduction
    /// only; never uninstall, rollback or device evidence.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `managed_state_changed`); the remote's errors.
    pub fn sentinel_managed_revoke_enrollment(
        &self,
        asset_id: &str,
        enrollment_id: &str,
    ) -> Result<()>;
    /// Offboards a host or device from managed authority (online). Terminal
    /// database-authority reduction only; never uninstall, rollback, network
    /// delivery, device or execution evidence. Exact retry reconciles the
    /// server's archived row into the local estate.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `managed_state_changed`); a sync or remote error.
    pub fn sentinel_managed_offboard_asset(&self, asset_id: &str) -> Result<()>;
    /// Reads one bounded newest-first page of managed-plan review evidence
    /// (online, owner/admin). Strict validation covers exact shape, cursor
    /// echo/order, parameter bytes and digest binding. Database evidence only;
    /// never command admission, dispatch, execution, rollback or connectivity.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `bad_managed_plan_page`); the remote's errors.
    pub fn sentinel_managed_plan_page(
        &self,
        asset_id: &str,
        before_epoch: Option<i64>,
        before_id: Option<&str>,
        limit: u32,
    ) -> Result<SentinelManagedPlanPage>;
    /// Approves one reviewed managed plan exactly as presented (online,
    /// owner/admin). The deterministic expiry is the immutable plan expiry,
    /// making a lost response exactly retryable. Database authority evidence
    /// only; never dispatch or execution proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`,
    /// `managed_state_changed`, `bad_managed_plan_page`); the remote's errors.
    pub fn sentinel_managed_approve_plan(
        &self,
        plan_id: &str,
        parameters_digest: &str,
        expires_at_epoch_microseconds: i64,
    ) -> Result<String>;
    /// Reserves one approved immutable managed plan for review (online,
    /// owner/admin). Exact retry reconciliation is not fresh authority. Review
    /// evidence only; never command admission, dispatch, network delivery,
    /// device execution or rollback proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`,
    /// `managed_state_changed`, `bad_managed_plan_page`); the remote's errors.
    pub fn sentinel_managed_reserve_review(
        &self,
        plan_id: &str,
        parameters_digest: &str,
    ) -> Result<()>;
    /// Withdraws one managed plan's approval (online, owner/admin). Exact
    /// retry is safe. Database-authority reduction only; never command recall,
    /// network delivery, device execution or rollback proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`,
    /// `managed_state_changed`, `bad_managed_plan_page`); the remote's errors.
    pub fn sentinel_managed_withdraw_approval(&self, plan_id: &str) -> Result<()>;
    /// Exports this organization's managed-audit evidence from its genesis
    /// row as one JSON array of exact server pages (online, owner/admin).
    /// Every page shape, cursor, row hash and hash-chain link is verified in
    /// Rust before the export is returned. Evidence only; never network
    /// delivery, device execution, rollback or connectivity proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`,
    /// `bad_managed_audit_export`); the remote's errors.
    pub fn sentinel_managed_audit_export_json(&self) -> Result<String>;
    /// An asset's verification challenges, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_verifications(&self, asset_id: &str) -> Result<Vec<SentinelVerification>>;
    /// An asset's address proofs (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_address_proofs(&self, asset_id: &str) -> Result<Vec<SentinelAddressProof>>;
    /// Starts proving an asset (online): the server mints the challenge and
    /// the asset is pending. `dns_txt` for a domain; `file_challenge` for a
    /// host, service or deploy (a host's proof is also its addresses').
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_method`, `verified`, `archived`, `not_found`);
    /// the remote's errors.
    pub fn sentinel_start_verification(
        &self,
        asset_id: &str,
        method: &str,
    ) -> Result<SentinelChallenge>;
    /// Asks the server to look for the asset's challenge now (online:
    /// `sentinel-bot`'s `verify-asset`), then reads the asset again. Only
    /// the server writes `verified`.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_challenge`, `not_found`, `rate_limited`); the
    /// remote's errors.
    pub fn sentinel_check_verification(&self, asset_id: &str) -> Result<SentinelVerifyOutcome>;
    /// The checks (offline): by kind, then title.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_checks(&self) -> Result<Vec<SentinelCheck>>;
    /// Writes a check (offline, queued), keeping only its kind's thresholds.
    /// Its kind is fixed once written. A probing check (`http_surface`,
    /// `port_surface`) is turned on only by an owner or admin; anyone turns
    /// one off.
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_kind`, `kind_fixed`, `blank_title`,
    /// `too_long`, `bad_cadence`, `bad_severity`, `bad_scope`, `bad_params`,
    /// `admin_only`, `not_found`, `no_organization`).
    pub fn sentinel_save_check(&self, c: &SentinelCheck) -> Result<String>;
    /// Deletes a check (offline, queued): an owner's or admin's. Its
    /// findings stay, without it.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `not_found`).
    pub fn sentinel_delete_check(&self, id: &str) -> Result<()>;
    /// The assets a check reaches now (offline).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub fn sentinel_check_targets(&self, check_id: &str) -> Result<Vec<SentinelAsset>>;
    /// Whether a check of `check_kind` may probe an asset now, and why not
    /// (offline; the server decides at run time).
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_found`, `bad_kind`, `no_organization`).
    pub fn sentinel_gate(&self, asset_id: &str, check_kind: &str) -> Result<SentinelGate>;
    /// The findings in triage order (offline): reopened, new, acknowledged,
    /// dismissed, resolved; worst first within each.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_findings(&self) -> Result<Vec<SentinelFinding>>;
    /// One finding (offline).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub fn sentinel_finding(&self, id: &str) -> Result<SentinelFinding>;
    /// A finding's history, oldest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_finding_events(&self, finding_id: &str) -> Result<Vec<SentinelFindingEvent>>;
    /// Triages a finding (offline, queued): `acknowledged` or `dismissed`,
    /// with a note. Never `resolved`: that is a passing check's.
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_status`, `resolved`, `too_long`, `not_found`).
    pub fn sentinel_triage(&self, id: &str, status: &str, note: &str) -> Result<()>;
    /// Accepts a finding's risk until `expires_at` (offline, queued): an
    /// owner's or admin's, reasoned, within 365 days, on a finding not
    /// resolved. The server then dismisses the finding; when the accept
    /// lapses, a condition still true reopens.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `blank_reason`, `too_long`,
    /// `bad_expiry`, `resolved`, `not_found`).
    pub fn sentinel_accept_risk(
        &self,
        finding_id: &str,
        reason: &str,
        expires_at: &str,
    ) -> Result<String>;
    /// The organization's risk-accepts, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_risk_accepts(&self) -> Result<Vec<SentinelRiskAccept>>;
    /// Revokes a risk-accept (online): an owner's or admin's. The next sweep
    /// re-arms the finding if its condition still holds.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `revoked`, `not_found`); the
    /// remote's errors.
    pub fn sentinel_revoke_risk_accept(&self, id: &str) -> Result<()>;
    /// The watch list (offline): by kind, then value.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_watch_items(&self) -> Result<Vec<SentinelWatchItem>>;
    /// Adds or edits a watch item (offline, queued): a product, vendor or
    /// keyword, each value once per kind. A lookalike-domain watch waits for
    /// a source of newly seen names, so it is not offered yet (`bad_kind`).
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_kind`, `blank_value`, `too_long`,
    /// `bad_severity`, `duplicate`, `not_found`).
    pub fn sentinel_save_watch_item(&self, w: &SentinelWatchItem) -> Result<String>;
    /// Removes a watch item (offline, queued).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub fn sentinel_delete_watch_item(&self, id: &str) -> Result<()>;
    /// The intel stream (offline): items the estate's open findings cite
    /// first (with the assets), then exploited ones, then the newest.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_intel(&self) -> Result<Vec<SentinelIntelItem>>;
    /// A framework's controls with the organization's state (offline), in
    /// the catalogue's order.
    ///
    /// # Errors
    /// `InvalidSentinel("bad_framework")`; a store failure.
    pub fn sentinel_controls(&self, framework: &str) -> Result<Vec<SentinelControl>>;
    /// Assesses a control (offline, queued): an owner's or admin's. The
    /// sweep's roll folds it in; a gap the evidence shows outranks it.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `bad_status`, `too_long`,
    /// `not_found`).
    pub fn sentinel_assess_control(
        &self,
        control_id: &str,
        status: &str,
        note: &str,
    ) -> Result<()>;
    /// The attestations (offline): soonest to lapse first.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_attestations(&self) -> Result<Vec<SentinelAttestation>>;
    /// Records or edits an attestation (offline, queued): about an asset or
    /// a named subject, holding at most 90 days (90 when no end is given).
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_claim`, `no_subject`, `too_long`,
    /// `bad_expiry`, `not_found`).
    pub fn sentinel_save_attestation(&self, a: &SentinelAttestation) -> Result<String>;
    /// Removes an attestation (offline, queued): its maker's or an admin's
    /// (the server decides).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub fn sentinel_delete_attestation(&self, id: &str) -> Result<()>;
    /// The posture marks, newest first (offline): the Standing curve.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_posture_marks(&self) -> Result<Vec<SentinelPostureMark>>;
    /// The sweep's runs, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_sweep_runs(&self) -> Result<Vec<SentinelSweepRun>>;
    /// The probe log, newest first (offline): an asset's, or all.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_probe_runs(&self, asset_id: Option<&str>) -> Result<Vec<SentinelProbeRun>>;
    /// The imported reports, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_imports(&self) -> Result<Vec<SentinelImport>>;
    /// The review queue, newest first (offline): pending items only.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_suggestions(&self) -> Result<Vec<SentinelSuggestion>>;
    /// Dismisses a suggestion (offline, queued).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub fn sentinel_dismiss_suggestion(&self, id: &str) -> Result<()>;
    /// Accepts a suggestion (online, `sentinel-ai`'s `accept-suggestion`):
    /// the server writes what it proposed (a drafted check arrives
    /// disabled), then the estate is read again. The id of what it wrote.
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_found`, `admin_only`, `stale`); the remote's
    /// errors.
    pub fn sentinel_accept_suggestion(&self, id: &str) -> Result<Option<String>>;
    /// What Watch shows at `now` (RFC 3339), from the stored rows only.
    ///
    /// # Errors
    /// `InvalidSentinel("bad_date")`; a store failure.
    pub fn sentinel_watch_summary(&self, now: &str) -> Result<SentinelWatchSummary>;
    /// The triage queue Watch shows: open findings not yet acknowledged
    /// (reopened, then new), worst first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_triage_queue(&self) -> Result<Vec<SentinelFinding>>;
    /// Runs the checks now (online, `sentinel-bot`'s `run`): a forced sweep
    /// of the organization, rate-limited per member, then the estate read
    /// again. The run's id.
    ///
    /// # Errors
    /// `InvalidSentinel("rate_limited")`; the remote's errors.
    pub fn sentinel_run_checks(&self) -> Result<Option<String>>;
    /// Imports a scan report the organization ran itself (online,
    /// `sentinel-bot`'s `import-report`): nmap XML, at most 5 MB. Its rows
    /// fold into findings through the same dedupe; a malformed file applies
    /// nothing and says why. The import's record.
    ///
    /// # Errors
    /// `InvalidSentinel` (`empty_file`, `file_too_large`, `bad_format`,
    /// `unreadable_file`); the remote's errors.
    pub fn sentinel_import_report(&self, file_name: &str, content: &str) -> Result<SentinelImport>;
    /// Sets the organization's scan ceiling, 0–2 (online): an owner's or
    /// admin's.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `bad_policy`); the remote's errors.
    pub fn sentinel_set_scan_ceiling(&self, tier: u32) -> Result<()>;
    /// The team (online): every member with their email and role.
    ///
    /// # Errors
    /// `InvalidSentinel("not_a_member")`; the remote's errors.
    pub fn sentinel_team(&self) -> Result<Vec<SentinelTeamMember>>;
    /// The invitations waiting to be claimed (online): an owner's or
    /// admin's view.
    ///
    /// # Errors
    /// `InvalidSentinel("admin_only")`; the remote's errors.
    pub fn sentinel_invites(&self) -> Result<Vec<SentinelInvite>>;
    /// Invites someone by email (online): an owner's or admin's; `admin` or
    /// `member`. Whoever signs in with that address joins.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `bad_email`, `bad_role`); the
    /// remote's errors (`23505`: already invited).
    pub fn sentinel_invite(&self, email: &str, role: &str) -> Result<()>;
    /// Withdraws an invitation (online).
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `not_found`); the remote's errors.
    pub fn sentinel_withdraw_invite(&self, id: &str) -> Result<()>;
    /// Changes a member's role (online). Only an owner names or demotes an
    /// owner; the last owner stays.
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_allowed`, `not_found`, `bad_role`,
    /// `last_owner`); the remote's errors.
    pub fn sentinel_set_role(&self, user_id: &str, role: &str) -> Result<()>;
    /// Removes a member (online).
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_allowed`, `not_found`, `last_owner`); the
    /// remote's errors.
    pub fn sentinel_remove_member(&self, user_id: &str) -> Result<()>;
    /// Asks to delete the organization (online): an owner's, typing its
    /// name; it goes 30 days on unless an owner takes it back.
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_allowed`, `name_mismatch`); the remote's
    /// errors.
    pub fn sentinel_request_deletion(&self, typed_name: &str) -> Result<()>;
    /// Takes back a deletion request (online).
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_allowed`, `not_requested`); the remote's
    /// errors.
    pub fn sentinel_cancel_deletion(&self) -> Result<()>;
    /// What the member asked Vigil to remember in this organization, newest
    /// first (offline). Only their own: no one else's is on this device.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_memories(&self) -> Result<Vec<SentinelMemory>>;
    /// Keeps something for Vigil to remember (offline, queued): a
    /// preference, context, decision or exception, about an asset or the
    /// whole estate. It shapes Vigil's words; it never suppresses a finding
    /// (that is a dismissal or a risk-accept).
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_kind`, `blank_value`, `too_long`,
    /// `not_found`, `no_organization`).
    pub fn sentinel_save_memory(&self, m: &SentinelMemory) -> Result<String>;
    /// Forgets a memory (offline, queued).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub fn sentinel_delete_memory(&self, id: &str) -> Result<()>;
    /// Accepts the authoritative server row for one conflicted estate record.
    pub fn sentinel_use_server_row(&self, kind: &str, id: &str) -> Result<()>;
    /// Reapplies one conflicted local change over the authoritative revision
    /// last read; a conflicted delete is reapplied as a delete.
    pub fn sentinel_keep_local_row(&self, kind: &str, id: &str) -> Result<()>;
    /// Deletes the member's own account (online, `sentinel-bot`'s
    /// `delete-account`), then wipes this device. Their memberships and
    /// conversations go with it; each organization's estate stays with the
    /// organization. Refused while they are an organization's last owner.
    ///
    /// # Errors
    /// `InvalidSentinel("last_owner")`; the remote's errors.
    pub fn sentinel_delete_account(&self) -> Result<()>;
    /// The organization's estate as this device holds it, as JSON (offline):
    /// assets, checks, findings and their history, risk-accepts, watch
    /// items, assessments, attestations, posture marks and the probe log.
    /// For export.
    ///
    /// # Errors
    /// `InvalidSentinel("no_organization")`; a store failure.
    pub fn sentinel_export_json(&self) -> Result<String>;
    /// Where Vigil thinks on this device: `dutiva` (the default), `device`
    /// or `own`.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_vigil_brain(&self) -> Result<String>;
    /// Chooses where Vigil thinks on this device; never synced. `own` needs
    /// the member's model first.
    ///
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a store failure.
    pub fn set_sentinel_vigil_brain(&self, brain: &str) -> Result<()>;
    /// The member's own model, if set.
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_vigil_own_model(&self) -> Result<Option<SentinelOwnModel>>;
    /// Keeps the member's own model: a private address, or a cloud provider
    /// over `https` with their own key (ADR-0024, decision 5). A key typed
    /// here is kept in the vault and sent only to that address; changing the
    /// address forgets it.
    ///
    /// # Errors
    /// `InvalidSentinel("blank_name")` without a model; `chat_base`'s
    /// refusals; a store failure.
    pub fn set_sentinel_vigil_own_model(
        &self,
        url: &str,
        model: &str,
        key: Option<String>,
    ) -> Result<()>;
    /// Forgets the member's own model and its key; Vigil goes back to
    /// `dutiva` if it was there.
    ///
    /// # Errors
    /// A store failure.
    pub fn clear_sentinel_vigil_own_model(&self) -> Result<()>;
    /// The models an own address offers (for "Find it for me").
    ///
    /// # Errors
    /// `Offline` when it cannot be reached; `Rejected("needs_key")`;
    /// `Server`.
    pub fn sentinel_vigil_own_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>>;
    /// The member's conversations with Vigil in the active organization,
    /// newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn sentinel_vigil_threads(&self) -> Result<Vec<SentinelVigilThread>>;
    /// A conversation's messages (offline).
    ///
    /// # Errors
    /// `Rejected("thread_not_found")`; `InvalidSentinel("no_organization")`.
    pub fn sentinel_vigil_messages(&self, thread_id: &str) -> Result<Vec<SentinelVigilMessage>>;
    /// Sends the member's words to Vigil where it thinks: `dutiva` (online,
    /// `sentinel-ai`) or `own` (their model, called here). On `device` the
    /// app runs the turn ([`Core::sentinel_vigil_local_turn`]). A crisis turn
    /// goes nowhere and gets the fixed reply.
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`, `use_device`,
    /// `thread_not_found`, `attach_too_many`, `attach_unsupported`,
    /// `attach_too_large`, `attach_too_much_text`, `image_dutiva_only`, the
    /// server's or own model's refusals); `InvalidSentinel` (`bad_language`,
    /// `no_organization`); `Offline`.
    pub fn sentinel_vigil_send(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[SentinelAttachment],
    ) -> Result<SentinelVigilReply>;
    /// The turn for a model on this device: Vigil's rules, the conversation
    /// kept here and the member's words; or, for a crisis turn, the fixed
    /// reply and nothing to run.
    ///
    /// # Errors
    /// As [`Core::sentinel_vigil_send`].
    pub fn sentinel_vigil_local_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        files: &[SentinelAttachment],
    ) -> Result<SentinelVigilTurn>;
    /// Files a reply from this device's model (or the member's own) in the
    /// conversation kept here.
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `thread_not_found`); `Server("local_empty")`.
    pub fn sentinel_vigil_local_answer(
        &self,
        thread_id: Option<&str>,
        text: &str,
        reply: &str,
        file_names: &[String],
    ) -> Result<SentinelVigilReply>;
    /// Forgets a conversation kept on this device only.
    ///
    /// # Errors
    /// `Rejected("thread_not_found")` for one that is not local.
    pub fn forget_sentinel_vigil_thread(&self, thread_id: &str) -> Result<()>;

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

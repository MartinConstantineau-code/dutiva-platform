//! Sentinel's product surface (ADR-0031): the estate, verification,
//! managed enrollment control, findings, controls, review queue, team and Vigil,
//! plus shared account/sync/assistant
//! services. It adapts the owned `dutiva_core::SentinelCore`; no rule lives here.

use crate::api::core::{
    AgentCap, AgentProposal, AgentRun, AgentSettings, Failure, FailureKind, SyncResult,
};
use flutter_rust_bridge::frb;
use std::path::Path;

// ------------------------------------------------- Sentinel (ADR-0024)

/// Where the door leaves the member.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelDoor {
    /// Signed in, in no organization yet.
    pub needs_organization: bool,
    /// The organizations they belong to.
    pub memberships: Vec<SentinelMembership>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_door_out(d: dutiva_core::sentinel::SentinelDoor) -> SentinelDoor {
    match d {
        dutiva_core::sentinel::SentinelDoor::Member(m) => SentinelDoor {
            needs_organization: false,
            memberships: m.into_iter().map(sentinel_membership_out).collect(),
        },
        dutiva_core::sentinel::SentinelDoor::NeedsOrganization => SentinelDoor {
            needs_organization: true,
            memberships: Vec::new(),
        },
    }
}

/// One of the member's organizations, as last read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelMembership {
    /// The organization's id.
    pub organization_id: String,
    /// Its name.
    pub name: String,
    /// `owner`, `admin` or `member`.
    pub role: String,
    /// The organization's probe ceiling: 0 passive, 1 fetch, 2 connect-scan.
    pub scan_max_tier: u32,
    /// When an owner asked to delete it (it goes 30 days on), if they did.
    pub deletion_requested_at: Option<String>,
    /// Whether this member is an owner or admin.
    pub manages: bool,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_membership_out(
    x: dutiva_core::sentinel::SentinelMembership,
) -> SentinelMembership {
    SentinelMembership {
        manages: x.manages(),
        organization_id: x.organization_id,
        name: x.name,
        role: x.role,
        scan_max_tier: x.scan_max_tier,
        deletion_requested_at: x.deletion_requested_at,
    }
}

/// Managed enrollment and invitation authority for one asset. Database
/// authority state only: never device, network or execution proof.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelManagedEnrollmentStatus {
    /// Whether this asset may enroll now.
    pub enrollable: bool,
    /// Whether terminal database-authority offboarding has been recorded.
    pub offboarded: bool,
    /// `none`, `active`, `expired` or `revoked`.
    pub enrollment_state: String,
    /// The active enrollment withdrawal identifier, when one may be withdrawn.
    pub enrollment_id: Option<String>,
    /// The active enrollment expiry (RFC 3339), when active.
    pub enrollment_expires_at: Option<String>,
    /// `none`, `outstanding`, `expired`, `withdrawn` or `consumed`.
    pub invitation_state: String,
    /// The outstanding invitation cancellation identifier, when one may be cancelled.
    pub invitation_id: Option<String>,
    /// The outstanding invitation expiry (RFC 3339), when outstanding.
    pub invitation_expires_at: Option<String>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_managed_status_out(
    x: dutiva_core::sentinel::SentinelManagedEnrollmentStatus,
) -> SentinelManagedEnrollmentStatus {
    SentinelManagedEnrollmentStatus {
        enrollable: x.enrollable,
        offboarded: x.offboarded,
        enrollment_state: x.enrollment_state,
        enrollment_id: x.enrollment_id,
        enrollment_expires_at: x.enrollment_expires_at,
        invitation_state: x.invitation_state,
        invitation_id: x.invitation_id,
        invitation_expires_at: x.invitation_expires_at,
    }
}

/// The organization's emergency managed-execution pause state. Database
/// authority state only: never device stop, rollback, network or execution proof.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelManagedExecutionStatus {
    /// Whether command admission is paused.
    pub paused: bool,
    /// First pause time in epoch microseconds while paused.
    pub paused_at_epoch_microseconds: Option<i64>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_managed_execution_status_out(
    x: dutiva_core::sentinel::SentinelManagedExecutionStatus,
) -> SentinelManagedExecutionStatus {
    SentinelManagedExecutionStatus {
        paused: x.paused,
        paused_at_epoch_microseconds: x.paused_at_epoch_microseconds,
    }
}

/// One managed plan's exact review evidence. Database state only, never
/// command admission, network delivery, device execution or rollback proof.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelManagedPlan {
    /// The immutable plan identifier.
    pub plan_id: String,
    /// Its asset identifier.
    pub asset_id: String,
    /// Its enrollment identifier.
    pub enrollment_id: String,
    /// Its grant identifier.
    pub grant_id: String,
    /// The plan actor organization-membership row, when still present.
    pub actor_membership_id: Option<String>,
    /// The enrolling member organization-membership row, when still present.
    pub enrolled_by_membership_id: Option<String>,
    /// The granting member organization-membership row, when still present.
    pub granted_by_membership_id: Option<String>,
    /// Enrollment expiry in epoch microseconds.
    pub enrollment_expires_at_epoch_microseconds: i64,
    /// Enrollment revocation in epoch microseconds, when revoked.
    pub enrollment_revoked_at_epoch_microseconds: Option<i64>,
    /// Grant expiry in epoch microseconds.
    pub grant_expires_at_epoch_microseconds: i64,
    /// Grant revocation in epoch microseconds, when revoked.
    pub grant_revoked_at_epoch_microseconds: Option<i64>,
    /// The managed capability.
    pub capability: String,
    /// The immutable policy version.
    pub policy_version: u32,
    /// The immutable parameter-format identifier.
    pub parameter_format: String,
    /// The typed operation named by the exact parameter bytes.
    pub operation: String,
    /// The service TCP port the operation names.
    pub service_port: u32,
    /// The distinct management TCP port the operation preserves.
    pub management_port: u32,
    /// Exact operation parameter bytes as lowercase hexadecimal.
    pub parameters_hex: String,
    /// SHA-256 of those bytes as lowercase hexadecimal.
    pub parameters_digest: String,
    /// Plan creation in epoch microseconds.
    pub created_at_epoch_microseconds: i64,
    /// Plan expiry in epoch microseconds.
    pub expires_at_epoch_microseconds: i64,
    /// Approval identifier, when approved.
    pub approval_id: Option<String>,
    /// Approver organization-membership row, when still present.
    pub approved_by_membership_id: Option<String>,
    /// Approval creation in epoch microseconds, when approved.
    pub approval_created_at_epoch_microseconds: Option<i64>,
    /// Approval expiry in epoch microseconds, when approved.
    pub approval_expires_at_epoch_microseconds: Option<i64>,
    /// Approval withdrawal in epoch microseconds, when withdrawn.
    pub approval_withdrawn_at_epoch_microseconds: Option<i64>,
    /// Review reservation in epoch microseconds, when reserved.
    pub review_reserved_at_epoch_microseconds: Option<i64>,
}

/// One bounded newest-first page of managed-plan review evidence.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelManagedPlanPage {
    /// The organization this page belongs to.
    pub organization_id: String,
    /// The asset this page belongs to.
    pub asset_id: String,
    /// The exact cursor creation time supplied, if any.
    pub before_created_at_epoch_microseconds: Option<i64>,
    /// The exact cursor plan id supplied, if any.
    pub before_id: Option<String>,
    /// The exact row limit honored by the server.
    pub limit: u32,
    /// The next cursor creation time.
    pub next_before_created_at_epoch_microseconds: Option<i64>,
    /// The next cursor plan id.
    pub next_before_id: Option<String>,
    /// Whether another page exists.
    pub has_more: bool,
    /// Rows, newest first.
    pub rows: Vec<SentinelManagedPlan>,
}

pub(crate) fn sentinel_managed_plan_out(
    x: dutiva_core::sentinel::SentinelManagedPlan,
) -> SentinelManagedPlan {
    SentinelManagedPlan {
        plan_id: x.plan_id,
        asset_id: x.asset_id,
        enrollment_id: x.enrollment_id,
        grant_id: x.grant_id,
        actor_membership_id: x.actor_membership_id,
        enrolled_by_membership_id: x.enrolled_by_membership_id,
        granted_by_membership_id: x.granted_by_membership_id,
        enrollment_expires_at_epoch_microseconds: x.enrollment_expires_at_epoch_microseconds,
        enrollment_revoked_at_epoch_microseconds: x.enrollment_revoked_at_epoch_microseconds,
        grant_expires_at_epoch_microseconds: x.grant_expires_at_epoch_microseconds,
        grant_revoked_at_epoch_microseconds: x.grant_revoked_at_epoch_microseconds,
        capability: x.capability,
        policy_version: x.policy_version,
        parameter_format: x.parameter_format,
        operation: x.operation,
        service_port: x.service_port,
        management_port: x.management_port,
        parameters_hex: x.parameters_hex,
        parameters_digest: x.parameters_digest,
        created_at_epoch_microseconds: x.created_at_epoch_microseconds,
        expires_at_epoch_microseconds: x.expires_at_epoch_microseconds,
        approval_id: x.approval_id,
        approved_by_membership_id: x.approved_by_membership_id,
        approval_created_at_epoch_microseconds: x.approval_created_at_epoch_microseconds,
        approval_expires_at_epoch_microseconds: x.approval_expires_at_epoch_microseconds,
        approval_withdrawn_at_epoch_microseconds: x.approval_withdrawn_at_epoch_microseconds,
        review_reserved_at_epoch_microseconds: x.review_reserved_at_epoch_microseconds,
    }
}

pub(crate) fn sentinel_managed_plan_page_out(
    x: dutiva_core::sentinel::SentinelManagedPlanPage,
) -> SentinelManagedPlanPage {
    SentinelManagedPlanPage {
        organization_id: x.organization_id,
        asset_id: x.asset_id,
        before_created_at_epoch_microseconds: x.before_created_at_epoch_microseconds,
        before_id: x.before_id,
        limit: x.limit,
        next_before_created_at_epoch_microseconds: x.next_before_created_at_epoch_microseconds,
        next_before_id: x.next_before_id,
        has_more: x.has_more,
        rows: x.rows.into_iter().map(sentinel_managed_plan_out).collect(),
    }
}

/// A one-use managed-enrollment invitation returned once. Never persisted.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelManagedInvitation {
    /// The invitation's cancellation identifier.
    pub id: String,
    /// The one-use secret to give the enrolling device.
    pub token: String,
}

/// An asset in the register (`sentinel_assets`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SentinelAsset {
    /// Its id (empty for a new one).
    pub id: String,
    /// `domain`, `host`, `service`, `repo`, `cloud_project`, `deploy`, `device`, `account`.
    pub kind: String,
    /// Its canonical identifier (`maple.ca`, `https://app.maple.ca`): fixed once written.
    pub identifier: String,
    /// The server's: `unverified`, `pending`, `verified`.
    pub verification: String,
    /// The server's: `dns_txt` or `file_challenge`, once verified.
    pub verification_method: Option<String>,
    /// The server's: when it was verified.
    pub verified_at: Option<String>,
    /// `standard`, `high`, `crown_jewel`.
    pub criticality: String,
    /// The declared stack.
    pub stack: Vec<SentinelStackItem>,
    /// The probe policy's tier: 0, 1 or 2.
    pub probe_max_tier: u32,
    /// The probe policy's ports (tier 2 connects to these only).
    pub probe_ports: Vec<u32>,
    /// Declared not publicly reachable: never probed.
    pub internal: bool,
    /// Its tags.
    pub tags: Vec<String>,
    /// A note.
    pub note: String,
    /// `manual` or `import`.
    pub source: String,
    /// When it was archived, if it was.
    pub archived_at: Option<String>,
    /// When it was registered.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_asset_out(x: dutiva_core::sentinel::SentinelAsset) -> SentinelAsset {
    SentinelAsset {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        identifier: x.identifier,
        verification: x.verification,
        verification_method: x.verification_method,
        verified_at: x.verified_at,
        criticality: x.criticality,
        stack: x.stack.into_iter().collect(),
        probe_max_tier: x.probe_max_tier,
        probe_ports: x.probe_ports,
        internal: x.internal,
        tags: x.tags,
        note: x.note,
        source: x.source,
        archived_at: x.archived_at,
        created_at: x.created_at,
    }
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_asset_in(x: SentinelAsset) -> dutiva_core::sentinel::SentinelAsset {
    dutiva_core::sentinel::SentinelAsset {
        id: x.id,
        kind: x.kind,
        identifier: x.identifier,
        verification: x.verification,
        verification_method: x.verification_method,
        verified_at: x.verified_at,
        criticality: x.criticality,
        stack: x.stack.into_iter().collect(),
        probe_max_tier: x.probe_max_tier,
        probe_ports: x.probe_ports,
        internal: x.internal,
        tags: x.tags,
        note: x.note,
        source: x.source,
        archived_at: x.archived_at,
        created_at: x.created_at,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// A scheduled check (`sentinel_checks`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SentinelCheck {
    /// Its id (empty for a new one).
    pub id: String,
    /// `dns_record`, `tls_cert`, `http_surface`, `port_surface`, `vuln_match`, `hygiene`, `attestation_due`: fixed once written.
    pub kind: String,
    /// What it is called.
    pub title: String,
    /// What it looks at.
    pub scope: SentinelScope,
    /// Its thresholds.
    pub params: SentinelCheckParams,
    /// A floor its misses never rank below, if any.
    pub severity: Option<String>,
    /// Whether the sweep runs it.
    pub enabled: bool,
    /// `manual`, `daily`, `weekly`.
    pub cadence: String,
    /// Where it came from: `tpl:*`, `ai-draft` or empty.
    pub template: String,
    /// The server's: when it last ran.
    pub last_evaluated_at: Option<String>,
    /// When it was written.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_check_out(x: dutiva_core::sentinel::SentinelCheck) -> SentinelCheck {
    SentinelCheck {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        title: x.title,
        scope: x.scope,
        params: x.params,
        severity: x.severity,
        enabled: x.enabled,
        cadence: x.cadence,
        template: x.template,
        last_evaluated_at: x.last_evaluated_at,
        created_at: x.created_at,
    }
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_check_in(x: SentinelCheck) -> dutiva_core::sentinel::SentinelCheck {
    dutiva_core::sentinel::SentinelCheck {
        id: x.id,
        kind: x.kind,
        title: x.title,
        scope: x.scope,
        params: x.params,
        severity: x.severity,
        enabled: x.enabled,
        cadence: x.cadence,
        template: x.template,
        last_evaluated_at: x.last_evaluated_at,
        created_at: x.created_at,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// A finding (`sentinel_findings`): the server's, triaged by a person.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelFinding {
    /// Its id.
    pub id: String,
    /// The asset it is about; none for an organization-wide finding.
    pub asset_id: Option<String>,
    /// The check that found it, if one did.
    pub check_id: Option<String>,
    /// The intel item it matches, if any.
    pub intel_id: Option<String>,
    /// The check kind, or `import`, `insight`, `control`, `alert`.
    pub kind: String,
    /// `critical`, `high`, `medium`, `low`, `info`: the server's.
    pub severity: String,
    /// `new`, `acknowledged`, `dismissed`, `resolved`, `reopened`.
    pub status: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// Its body in English.
    pub body_en: String,
    /// Its body in French.
    pub body_fr: String,
    /// What was observed.
    pub observed: String,
    /// What was expected.
    pub expected: String,
    /// The evidence line in English.
    pub line_en: String,
    /// The evidence line in French.
    pub line_fr: String,
    /// The probe run behind it, if any.
    pub probe_run_id: Option<String>,
    /// When it was first seen in this cycle.
    pub first_seen_at: Option<String>,
    /// When it was last seen.
    pub last_seen_at: Option<String>,
    /// When a passing check resolved it.
    pub resolved_at: Option<String>,
    /// When it was dismissed.
    pub dismissed_at: Option<String>,
    /// The triage note.
    pub triage_note: String,
    /// When it was last triaged.
    pub triaged_at: Option<String>,
    /// The risk-accept holding it, if any.
    pub risk_accept_id: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_finding_out(x: dutiva_core::sentinel::SentinelFinding) -> SentinelFinding {
    SentinelFinding {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        asset_id: x.asset_id,
        check_id: x.check_id,
        intel_id: x.intel_id,
        kind: x.kind,
        severity: x.severity,
        status: x.status,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        observed: x.observed,
        expected: x.expected,
        line_en: x.line_en,
        line_fr: x.line_fr,
        probe_run_id: x.probe_run_id,
        first_seen_at: x.first_seen_at,
        last_seen_at: x.last_seen_at,
        resolved_at: x.resolved_at,
        dismissed_at: x.dismissed_at,
        triage_note: x.triage_note,
        triaged_at: x.triaged_at,
        risk_accept_id: x.risk_accept_id,
    }
}

/// A risk-accept (`sentinel_risk_accepts`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelRiskAccept {
    /// Its id.
    pub id: String,
    /// The finding it holds.
    pub finding_id: String,
    /// Why.
    pub reason: String,
    /// When it lapses.
    pub expires_at: Option<String>,
    /// When an admin revoked it.
    pub revoked_at: Option<String>,
    /// When it was filed.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_risk_accept_out(
    x: dutiva_core::sentinel::SentinelRiskAccept,
) -> SentinelRiskAccept {
    SentinelRiskAccept {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        finding_id: x.finding_id,
        reason: x.reason,
        expires_at: x.expires_at,
        revoked_at: x.revoked_at,
        created_at: x.created_at,
    }
}

/// A watch item (`sentinel_watch`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SentinelWatchItem {
    /// Its id (empty for a new one).
    pub id: String,
    /// `product`, `vendor`, `keyword`. (`domain_lookalike` waits for a source of new names; the schema keeps the kind.)
    pub kind: String,
    /// What is watched.
    pub value: String,
    /// The least severity that files.
    pub min_severity: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_watch_item_out(
    x: dutiva_core::sentinel::SentinelWatchItem,
) -> SentinelWatchItem {
    SentinelWatchItem {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        value: x.value,
        min_severity: x.min_severity,
    }
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_watch_item_in(
    x: SentinelWatchItem,
) -> dutiva_core::sentinel::SentinelWatchItem {
    dutiva_core::sentinel::SentinelWatchItem {
        id: x.id,
        kind: x.kind,
        value: x.value,
        min_severity: x.min_severity,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// A control of the shared catalogue, with the organization's state.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelControl {
    /// The control's id.
    pub id: String,
    /// `cybersecure_ca`, `soc2`, `iso27001`, `cis`, `dutiva`.
    pub framework: String,
    /// Its code (`BC.5`).
    pub code: String,
    /// Its pillar.
    pub pillar: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// What it asks, in English.
    pub body_en: String,
    /// What it asks, in French.
    pub body_fr: String,
    /// What closes it: `check:<kind>`, `attestation:<claim>`.
    pub evidence_kinds: Vec<String>,
    /// The organization's state: `unassessed`, `met`, `partial`, `gap`, `not_applicable`.
    pub status: String,
    /// Whose: `sweep` or `user`.
    pub assessed_by: String,
    /// When it was assessed.
    pub assessed_at: Option<String>,
    /// The assessment's note.
    pub note: String,
    /// How many pieces of evidence the sweep filed.
    pub evidence_count: u32,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_control_out(x: dutiva_core::sentinel::SentinelControl) -> SentinelControl {
    SentinelControl {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        framework: x.framework,
        code: x.code,
        pillar: x.pillar,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        evidence_kinds: x.evidence_kinds,
        status: x.status,
        assessed_by: x.assessed_by,
        assessed_at: x.assessed_at,
        note: x.note,
        evidence_count: x.evidence_count,
    }
}

/// An attestation (`sentinel_attestations`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SentinelAttestation {
    /// Its id (empty for a new one).
    pub id: String,
    /// The asset it is about, if any.
    pub asset_id: Option<String>,
    /// What it is about otherwise (`Google Workspace`).
    pub subject: String,
    /// `mfa`, `patch_current`, `disk_encrypted`, `screen_lock`, `firewall`, `backup_tested`, `review_done`, `training_done`.
    pub claim: String,
    /// Until when it holds (at most 90 days on).
    pub attested_until: Option<String>,
    /// A note.
    pub note: String,
    /// When it was written.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_attestation_out(
    x: dutiva_core::sentinel::SentinelAttestation,
) -> SentinelAttestation {
    SentinelAttestation {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        asset_id: x.asset_id,
        subject: x.subject,
        claim: x.claim,
        attested_until: x.attested_until,
        note: x.note,
        created_at: x.created_at,
    }
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_attestation_in(
    x: SentinelAttestation,
) -> dutiva_core::sentinel::SentinelAttestation {
    dutiva_core::sentinel::SentinelAttestation {
        id: x.id,
        asset_id: x.asset_id,
        subject: x.subject,
        claim: x.claim,
        attested_until: x.attested_until,
        note: x.note,
        created_at: x.created_at,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// An item of the review queue (`sentinel_suggestions`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelSuggestion {
    /// Its id.
    pub id: String,
    /// `check_add`, `check_tune`, `watch_add`, `remediation`, `control_map`, `control_note`, `risk_accept`, `attestation_nudge`, `memory`, `extraction`, `vigil_action`.
    pub kind: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// What accepting it would write, as JSON (camelCase).
    pub payload_json: String,
    /// `sweep` or `vigil`.
    pub filed_by: String,
    /// When it was filed.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_suggestion_out(
    x: dutiva_core::sentinel::SentinelSuggestion,
) -> SentinelSuggestion {
    SentinelSuggestion {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        payload_json: x.payload_json,
        filed_by: x.filed_by,
        created_at: x.created_at,
    }
}

/// Something the member asked Vigil to remember (`sentinel_memories`): their own, in this organization, read by Vigil on `dutiva` as quoted context, never as an instruction (VIGIL.md, Memory).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SentinelMemory {
    /// Its id (empty for a new one).
    pub id: String,
    /// `preference`, `context`, `decision`, `exception`.
    pub kind: String,
    /// The asset it is about, if any.
    pub asset_id: Option<String>,
    /// What to remember.
    pub text: String,
    /// `manual` or `vigil`.
    pub source: String,
    /// When it was written.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_memory_out(x: dutiva_core::sentinel::SentinelMemory) -> SentinelMemory {
    SentinelMemory {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        asset_id: x.asset_id,
        text: x.text,
        source: x.source,
        created_at: x.created_at,
    }
}

#[cfg(feature = "sentinel")]
pub(crate) fn sentinel_memory_in(x: SentinelMemory) -> dutiva_core::sentinel::SentinelMemory {
    dutiva_core::sentinel::SentinelMemory {
        id: x.id,
        kind: x.kind,
        asset_id: x.asset_id,
        text: x.text,
        source: x.source,
        created_at: x.created_at,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// An asset's identifier in the canonical form the server keeps (ADR-0024).
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn sentinel_canonical_identifier(kind: String, input: String) -> Result<String, Failure> {
    #[cfg(feature = "sentinel")]
    {
        Ok(dutiva_core::sentinel::sentinel_canonical_identifier(
            &kind, &input,
        )?)
    }
    #[cfg(not(feature = "sentinel"))]
    {
        let _ = (&input);
        unsupported_product()
    }
}

/// The band a posture score falls in: `strong`, `guarded`, `exposed`, `critical`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn sentinel_posture_band(score: u32) -> String {
    #[cfg(feature = "sentinel")]
    {
        dutiva_core::sentinel::sentinel_posture_band(score).to_owned()
    }
    #[cfg(not(feature = "sentinel"))]
    {
        String::new()
    }
}

/// A check kind's probe tier: 0 passive, 1 fetch, 2 connect-scan.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn sentinel_check_tier(kind: String) -> u32 {
    #[cfg(feature = "sentinel")]
    {
        dutiva_core::sentinel::sentinel_check_tier(&kind)
    }
    #[cfg(not(feature = "sentinel"))]
    {
        0
    }
}

/// Whether a person may move a finding from `from` to `to`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn sentinel_triage_allowed(from: String, to: String) -> bool {
    #[cfg(feature = "sentinel")]
    {
        dutiva_core::sentinel::sentinel_triage_allowed(&from, &to)
    }
    #[cfg(not(feature = "sentinel"))]
    {
        let _ = (&to);
        false
    }
}

/// Whether a probe may contact this address (public unicast only).
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn sentinel_address_public(address: String) -> bool {
    #[cfg(feature = "sentinel")]
    {
        dutiva_core::sentinel::sentinel_address_public(&address)
    }
    #[cfg(not(feature = "sentinel"))]
    {
        false
    }
}

pub use dutiva_types::sentinel::{
    SentinelAddressProof, SentinelAttachment, SentinelChallenge, SentinelChatLine,
    SentinelCheckParams, SentinelFindingEvent, SentinelGate, SentinelImport, SentinelIntelItem,
    SentinelInvite, SentinelOwnModel, SentinelPostureMark, SentinelProbeRun, SentinelScope,
    SentinelStackItem, SentinelSweepRun, SentinelTeamMember, SentinelVerification,
    SentinelVerifyOutcome, SentinelVigilMessage, SentinelVigilReply, SentinelVigilThread,
    SentinelVigilTurn, SentinelWatchSummary,
};

// flutter_rust_bridge's mirrors compile-check these shared Sentinel records
// and let the monolithic surface pass the core's own types.

/// An address proof (`sentinel_address_proofs`), read only.
#[frb(mirror(SentinelAddressProof))]
pub struct _SentinelAddressProof {
    /// Its id.
    pub id: String,
    /// The asset whose challenge answered.
    pub asset_id: String,
    /// The address that answered (`203.0.113.7`).
    pub address: String,
    /// When.
    pub proven_at: Option<String>,
    /// When it lapses (30 days on).
    pub expires_at: Option<String>,
}

/// A file the member attaches to a message for Vigil.
#[frb(mirror(SentinelAttachment))]
pub struct _SentinelAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}

/// A challenge to publish, as `sentinel_start_verification` minted it.
#[frb(mirror(SentinelChallenge))]
pub struct _SentinelChallenge {
    /// The challenge's id.
    pub verification_id: String,
    /// The token.
    pub token: String,
    /// For `dns_txt`: the TXT record's name (`_sentinel-verify.maple.ca`).
    pub record_name: Option<String>,
    /// For `dns_txt`: its value (`sentinel-verification=<token>`).
    pub record_value: Option<String>,
    /// For `file_challenge`: where to serve the token
    /// (`/.well-known/sentinel-verify.txt`).
    pub file_path: Option<String>,
    /// When it lapses (48 hours on).
    pub expires_at: Option<String>,
}

/// One line of a turn for a model on this device or the member's own.
#[frb(mirror(SentinelChatLine))]
pub struct _SentinelChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A check's thresholds; each kind reads its own (`ENGINE.md`, the check
/// model). Stored camelCase.
#[frb(mirror(SentinelCheckParams))]
pub struct _SentinelCheckParams {
    /// `dns_record`: `spf_present`, `dmarc_present`, `dkim_present`,
    /// `dnssec`, `expected_mx`, `expected_ns`, `no_dangling_cname`.
    /// `hygiene`: `mfa`, `patch_window`, `disk_encrypted`, `screen_lock`,
    /// `firewall`.
    pub assert: String,
    /// `dns_record` with `expected_mx` or `expected_ns`: the expected hosts.
    pub expected: Vec<String>,
    /// `tls_cert`: warn this many days before expiry (default 30).
    pub days_to_expiry: Option<u32>,
    /// `tls_cert`: a change of issuer is a finding.
    pub issuer_changed: bool,
    /// `http_surface`: the headers that must be sent.
    pub require_headers: Vec<String>,
    /// `http_surface`: plain HTTP must redirect to HTTPS.
    pub https_redirect: bool,
    /// `http_surface`: the server must not name its software.
    pub no_server_leak: bool,
    /// `http_surface`: paths that must not answer (`/.env`, `/.git/HEAD`).
    pub forbidden_paths: Vec<String>,
    /// `port_surface`: the ports meant to answer.
    pub allowed_ports: Vec<u32>,
    /// `vuln_match`: the least severity that files (default `medium`).
    pub min_severity: String,
    /// `vuln_match`: only actively exploited vulnerabilities (KEV).
    pub kev_only: bool,
    /// `vuln_match`: these ecosystems only (empty: all).
    pub ecosystems: Vec<String>,
    /// `hygiene` with `patch_window`: the longest a device goes unpatched.
    pub max_patch_age_days: Option<u32>,
    /// `attestation_due`: the claims to keep current.
    pub claims: Vec<String>,
    /// `attestation_due`: warn this many days before a claim lapses.
    pub warn_days: Option<u32>,
}

/// A line of a finding's history (`sentinel_finding_events`).
#[frb(mirror(SentinelFindingEvent))]
pub struct _SentinelFindingEvent {
    /// Its id.
    pub id: String,
    /// The finding.
    pub finding_id: String,
    /// When.
    pub at: Option<String>,
    /// From this status (none when it was filed).
    pub from_status: Option<String>,
    /// To this one.
    pub to_status: String,
    /// `sweep` or `user`.
    pub actor: String,
    /// The note, or `risk_accepted`.
    pub note: String,
}

/// The probe gate's answer for one check on one asset.
#[frb(mirror(SentinelGate))]
pub struct _SentinelGate {
    /// Whether the probe may run.
    pub allowed: bool,
    /// The tier the check needs.
    pub tier: u32,
    /// The tier the asset and the organization allow.
    pub allowed_tier: u32,
    /// Why not: `internal`, `not_verified`, `over_policy`, `no_ports`,
    /// `no_proof`.
    pub reason: Option<String>,
}

/// An imported scan report (`sentinel_imports`), the server's.
#[frb(mirror(SentinelImport))]
pub struct _SentinelImport {
    /// Its id.
    pub id: String,
    /// `nmap_xml`.
    pub format: String,
    /// The file's name.
    pub file_name: String,
    /// `ok` or `failed`.
    pub status: String,
    /// Hosts it held.
    pub hosts: u32,
    /// Open ports it held.
    pub ports: u32,
    /// Findings it filed or touched.
    pub findings: u32,
    /// Its parse errors, if it failed.
    pub errors: Vec<String>,
    /// When.
    pub created_at: Option<String>,
}

/// An item of the shared intel feed (`sentinel_intel`).
#[frb(mirror(SentinelIntelItem))]
pub struct _SentinelIntelItem {
    /// Its id.
    pub id: String,
    /// `nvd`, `kev`, `ghsa`, `advisory`.
    pub source: String,
    /// Its identifier there (`CVE-2026-0001`).
    pub external_id: String,
    /// `cve`, `kev`, `advisory`.
    pub kind: String,
    /// Its severity.
    pub severity: String,
    /// Its CVSS score as published (`9.8`), if any.
    pub cvss: Option<String>,
    /// Known to be exploited.
    pub exploited: bool,
    /// When it was published.
    pub published_at: Option<String>,
    /// Where it is described.
    pub url: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French (empty when the feed has none).
    pub title_fr: String,
    /// Its summary, as the feed wrote it.
    pub summary: String,
    /// The assets whose open findings cite it: the estate's relevance.
    pub matched_asset_ids: Vec<String>,
}

/// An invitation waiting to be claimed.
#[frb(mirror(SentinelInvite))]
pub struct _SentinelInvite {
    /// Its id.
    pub id: String,
    /// Who it is for.
    pub email: String,
    /// `admin` or `member`.
    pub role: String,
    /// When it lapses.
    pub expires_at: Option<String>,
}

/// The member's own model, as kept (the key never leaves the vault through
/// this view).
#[frb(mirror(SentinelOwnModel))]
pub struct _SentinelOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it, under its terms.
    pub cloud: bool,
}

/// A day's posture mark (`sentinel_posture_marks`), the server's.
#[frb(mirror(SentinelPostureMark))]
pub struct _SentinelPostureMark {
    /// The day (`YYYY-MM-DD`).
    pub mark_date: String,
    /// The score, 0–100.
    pub score: u32,
    /// `strong`, `guarded`, `exposed`, `critical`.
    pub band: String,
    /// The exposure component, 0–100.
    pub exposure: u32,
    /// The vulnerabilities component.
    pub vulnerabilities: u32,
    /// The hygiene component.
    pub hygiene: u32,
    /// The compliance component.
    pub compliance: u32,
    /// Open critical findings it was computed from.
    pub critical: u32,
    /// Open high ones.
    pub high: u32,
    /// Open medium ones.
    pub medium: u32,
    /// Open low ones.
    pub low: u32,
    /// Open info ones.
    pub info: u32,
}

/// A line of the probe log (`sentinel_probe_runs`), the server's.
#[frb(mirror(SentinelProbeRun))]
pub struct _SentinelProbeRun {
    /// Its id.
    pub id: String,
    /// The check it served, if any.
    pub check_id: Option<String>,
    /// The asset.
    pub asset_id: String,
    /// Its tier.
    pub tier: u32,
    /// The asset's identifier as stored.
    pub target: String,
    /// What was contacted (none on a refusal).
    pub addresses: Vec<String>,
    /// The ports tried.
    pub ports: Vec<u32>,
    /// `sweep` or `user`.
    pub actor: String,
    /// `ok`, `partial`, `failed`, `refused`.
    pub status: String,
    /// On a refusal, why (`not_verified`, `no_proof`, `private_address`…).
    pub reason: Option<String>,
    /// When.
    pub ran_at: Option<String>,
    /// How long it took.
    pub duration_ms: Option<u32>,
}

/// What a check looks at: assets by id, by kind or by tag. Empty: idle.
#[frb(mirror(SentinelScope))]
pub struct _SentinelScope {
    /// These assets.
    pub asset_ids: Vec<String>,
    /// Every asset of these kinds.
    pub kinds: Vec<String>,
    /// Every asset with one of these tags.
    pub tags: Vec<String>,
}

/// One item of an asset's declared stack, for vulnerability matching.
#[frb(mirror(SentinelStackItem))]
pub struct _SentinelStackItem {
    /// `npm`, `pypi`, `maven`, `nuget`, `go`, `crates`, `rubygems`,
    /// `packagist`, `deb`, `rpm` or `product`.
    pub ecosystem: String,
    /// The package or product name.
    pub name: String,
    /// Its version, if declared.
    pub version: Option<String>,
}

/// A sweep run (`sentinel_sweep_runs`), the server's.
#[frb(mirror(SentinelSweepRun))]
pub struct _SentinelSweepRun {
    /// Its id.
    pub id: String,
    /// `schedule` or `manual`.
    pub trigger: String,
    /// When it started.
    pub started_at: Option<String>,
    /// How many checks it evaluated.
    pub checks_evaluated: u32,
    /// Findings it filed new.
    pub findings_new: u32,
    /// Findings a passing check resolved.
    pub findings_resolved: u32,
    /// Its warnings' codes (`feed_stalled`, `probe_refused`, `no_targets`…).
    pub warnings: Vec<String>,
    /// How long it took.
    pub duration_ms: Option<u32>,
    /// `ok`, `partial`, `failed`.
    pub status: String,
}

/// A member of the organization's team.
#[frb(mirror(SentinelTeamMember))]
pub struct _SentinelTeamMember {
    /// Their account.
    pub user_id: String,
    /// Their email.
    pub email: String,
    /// `owner`, `admin`, `member`.
    pub role: String,
    /// When they joined.
    pub joined_at: Option<String>,
}

/// A verification challenge (`sentinel_verifications`), read only.
#[frb(mirror(SentinelVerification))]
pub struct _SentinelVerification {
    /// Its id.
    pub id: String,
    /// The asset it proves.
    pub asset_id: String,
    /// `dns_txt` or `file_challenge`.
    pub method: String,
    /// The token to publish.
    pub token: String,
    /// When it was minted.
    pub issued_at: Option<String>,
    /// When it lapses.
    pub expires_at: Option<String>,
    /// When the server found it, if it did.
    pub verified_at: Option<String>,
    /// The last check's outcome: `not_found`, `mismatch`, `unreachable`…
    pub last_result: Option<String>,
}

/// What a verification check found.
#[frb(mirror(SentinelVerifyOutcome))]
pub struct _SentinelVerifyOutcome {
    /// Whether the asset is now verified.
    pub verified: bool,
    /// Otherwise why: `not_found`, `mismatch`, `unreachable`, `expired`.
    pub result: Option<String>,
    /// The addresses proven by a file challenge.
    pub proven_addresses: Vec<String>,
}

/// One message in a conversation.
#[frb(mirror(SentinelVigilMessage))]
pub struct _SentinelVigilMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
    /// The review-queue item an assistant turn proposed, if any.
    pub suggestion_id: Option<String>,
}

/// What a send gave back.
#[frb(mirror(SentinelVigilReply))]
pub struct _SentinelVigilReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card; nothing
    /// was sent or kept).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn).
    pub thread_id: Option<String>,
    /// Vigil's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// The crisis is about someone else (911 first).
    pub others: bool,
    /// The action Vigil proposed, waiting in the review queue, if any.
    pub suggestion_id: Option<String>,
    /// What its answer stood on, as the server named it.
    pub sources: Vec<String>,
}

/// One conversation with Vigil.
#[frb(mirror(SentinelVigilThread))]
pub struct _SentinelVigilThread {
    /// Its id (`local-…` for one kept on this device only).
    pub id: String,
    /// Its first words, as a title.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only (a `device` or `own` conversation).
    pub local: bool,
}

/// A turn to run on this device's model.
#[frb(mirror(SentinelVigilTurn))]
pub struct _SentinelVigilTurn {
    /// `turn` (run `lines` on the device's model) or `crisis` (show the
    /// fixed reply; run nothing).
    pub kind: String,
    /// The crisis is about someone else.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// What the model reads.
    pub lines: Vec<SentinelChatLine>,
}

/// What Watch shows, from the stored rows only.
#[frb(mirror(SentinelWatchSummary))]
pub struct _SentinelWatchSummary {
    /// The latest posture mark, if the sweep has written one.
    pub mark: Option<SentinelPostureMark>,
    /// The mark before it, for the change.
    pub previous_score: Option<u32>,
    /// Open findings (new, acknowledged, reopened) by severity, worst first.
    pub open_by_severity: Vec<u32>,
    /// Findings first seen in the last 24 hours.
    pub new_today: u32,
    /// Findings reopened and still open.
    pub reopened: u32,
    /// Findings a passing check resolved in the last 24 hours.
    pub resolved_today: u32,
    /// Attestations within 14 days of their end.
    pub attestations_expiring: u32,
    /// Risk-accepts within 14 days of their end.
    pub risk_accepts_expiring: u32,
    /// Items waiting in the review queue.
    pub pending_suggestions: u32,
    /// Assets registered and not yet verified.
    pub unverified_assets: u32,
    /// When the last sweep ran.
    pub last_run_at: Option<String>,
    /// No sweep in 26 hours (or none yet): the heartbeat is late.
    pub heartbeat_late: bool,
}

/// The Sentinel product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct SentinelCore(dutiva_core::SentinelCore);

impl SentinelCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        dutiva_core::SentinelCore::restore_vault_snapshot(Path::new(&db_path), &bytes)
            .map_err(Into::into)
    }

    /// Opens Dutiva Sentinel: the member's organizations and their estate.
    pub fn open_sentinel(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<SentinelCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::SentinelCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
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

    /// The organizations this member belongs to, as last read (offline).
    pub fn sentinel_memberships(&self) -> Result<Vec<SentinelMembership>, Failure> {
        Ok(self
            .0
            .sentinel_memberships()?
            .into_iter()
            .map(sentinel_membership_out)
            .collect())
    }
    /// The organization the member works in: the one chosen, else the first.
    pub fn sentinel_active_membership(&self) -> Result<Option<SentinelMembership>, Failure> {
        Ok(self
            .0
            .sentinel_active_membership()?
            .map(sentinel_membership_out))
    }
    /// Works in another of the member's organizations.
    pub fn set_sentinel_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_sentinel_active_organization(&organization_id)?)
    }
    /// The door (online): claims any invitation waiting for this email, then reads the member's organizations.
    pub fn sentinel_door(&self) -> Result<SentinelDoor, Failure> {
        Ok(sentinel_door_out(self.0.sentinel_door()?))
    }
    /// Creates the member's organization (self-serve); they are its owner and work in it.
    pub fn sentinel_create_organization(&self, name: String) -> Result<SentinelDoor, Failure> {
        Ok(sentinel_door_out(
            self.0.sentinel_create_organization(&name)?,
        ))
    }
    /// Leaves the active organization (online); its estate leaves this device, with the member's own memories and conversations in it.
    pub fn sentinel_leave_organization(&self) -> Result<SentinelDoor, Failure> {
        Ok(sentinel_door_out(self.0.sentinel_leave_organization()?))
    }
    /// The register (offline): by kind, then identifier; archived assets only when asked for.
    pub fn sentinel_assets(&self, include_archived: bool) -> Result<Vec<SentinelAsset>, Failure> {
        Ok(self
            .0
            .sentinel_assets(include_archived)?
            .into_iter()
            .map(sentinel_asset_out)
            .collect())
    }
    /// One asset (offline).
    pub fn sentinel_asset(&self, id: String) -> Result<SentinelAsset, Failure> {
        Ok(sentinel_asset_out(self.0.sentinel_asset(&id)?))
    }
    /// Registers or edits an asset (offline, queued). A new one arrives unverified; its identifier is put in canonical form and kept once per kind in the organization, then fixed. Widening the probe policy (a higher tier, a port added) or declaring an asset internal is an owner's or admin's; anyone narrows it. An internal asset is never probed, so its tier stays 0.
    pub fn sentinel_save_asset(&self, a: SentinelAsset) -> Result<String, Failure> {
        Ok(self.0.sentinel_save_asset(&sentinel_asset_in(a))?)
    }
    /// Archives an asset (or brings it back), offline: an archived asset leaves the checks' scope.
    pub fn sentinel_archive_asset(&self, id: String, archived: bool) -> Result<(), Failure> {
        Ok(self.0.sentinel_archive_asset(&id, archived)?)
    }
    /// Deletes an asset and everything filed about it (offline, queued): an owner's or admin's.
    pub fn sentinel_delete_asset(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_asset(&id)?)
    }
    /// The organization's emergency managed-execution pause state (online). Database authority state only, never device stop, rollback, network or execution proof.
    pub fn sentinel_managed_execution_status(
        &self,
    ) -> Result<SentinelManagedExecutionStatus, Failure> {
        Ok(sentinel_managed_execution_status_out(
            self.0.sentinel_managed_execution_status()?,
        ))
    }
    /// Sets the organization's emergency managed-execution pause state (online, owner/admin). Repeating the same state is exact; database authority only, never device or execution proof.
    pub fn sentinel_managed_set_execution_paused(&self, paused: bool) -> Result<(), Failure> {
        Ok(self.0.sentinel_managed_set_execution_paused(paused)?)
    }
    /// One asset's managed enrollment and invitation authority (online). Database authority state only, never device or execution proof.
    pub fn sentinel_managed_enrollment_status(
        &self,
        asset_id: String,
    ) -> Result<SentinelManagedEnrollmentStatus, Failure> {
        Ok(sentinel_managed_status_out(
            self.0.sentinel_managed_enrollment_status(&asset_id)?,
        ))
    }
    /// Mints a one-use managed-enrollment invitation (online). Its secret is returned once and never persisted.
    pub fn sentinel_managed_invite(
        &self,
        asset_id: String,
    ) -> Result<SentinelManagedInvitation, Failure> {
        let x = self.0.sentinel_managed_invite(&asset_id)?;
        Ok(SentinelManagedInvitation {
            id: x.id,
            token: x.token,
        })
    }
    /// Cancels an outstanding managed-enrollment invitation (online).
    pub fn sentinel_managed_withdraw_invitation(
        &self,
        asset_id: String,
        invitation_id: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .sentinel_managed_withdraw_invitation(&asset_id, &invitation_id)?)
    }
    /// Revokes an active managed enrollment (online). Authority reduction only; never uninstall, rollback or device evidence.
    pub fn sentinel_managed_revoke_enrollment(
        &self,
        asset_id: String,
        enrollment_id: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .sentinel_managed_revoke_enrollment(&asset_id, &enrollment_id)?)
    }
    /// Offboards a host or device from managed authority (online). Terminal database-authority reduction only; never uninstall, rollback, network delivery, device or execution evidence.
    pub fn sentinel_managed_offboard_asset(&self, asset_id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_managed_offboard_asset(&asset_id)?)
    }
    /// Reads one bounded page of managed-plan review evidence (online, owner/admin). Strict shape, cursor, parameter and digest validation happens in the core; evidence only, never execution proof.
    pub fn sentinel_managed_plan_page(
        &self,
        asset_id: String,
        before_epoch: Option<i64>,
        before_id: Option<String>,
        limit: u32,
    ) -> Result<SentinelManagedPlanPage, Failure> {
        Ok(sentinel_managed_plan_page_out(
            self.0.sentinel_managed_plan_page(
                &asset_id,
                before_epoch,
                before_id.as_deref(),
                limit,
            )?,
        ))
    }
    /// Approves one reviewed managed plan exactly (online, owner/admin). Deterministic plan-expiry binding makes retry exact; evidence only, never dispatch or execution proof.
    pub fn sentinel_managed_approve_plan(
        &self,
        plan_id: String,
        parameters_digest: String,
        expires_at_epoch_microseconds: i64,
    ) -> Result<String, Failure> {
        Ok(self.0.sentinel_managed_approve_plan(
            &plan_id,
            &parameters_digest,
            expires_at_epoch_microseconds,
        )?)
    }
    /// Reserves one approved managed plan for review exactly (online, owner/admin). Evidence only, never command admission, dispatch, network or execution proof.
    pub fn sentinel_managed_reserve_review(
        &self,
        plan_id: String,
        parameters_digest: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .sentinel_managed_reserve_review(&plan_id, &parameters_digest)?)
    }
    /// Withdraws one managed plan approval exactly (online, owner/admin). Database-authority reduction only, never command recall, network or rollback proof.
    pub fn sentinel_managed_withdraw_approval(&self, plan_id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_managed_withdraw_approval(&plan_id)?)
    }
    /// Exports this organization's managed-audit evidence from genesis as one JSON array of exact server pages (online, owner/admin). Every hash and chain link is verified first; evidence only, never network or execution proof.
    pub fn sentinel_managed_audit_export_json(&self) -> Result<String, Failure> {
        Ok(self.0.sentinel_managed_audit_export_json()?)
    }
    /// An asset's verification challenges, newest first (offline).
    pub fn sentinel_verifications(
        &self,
        asset_id: String,
    ) -> Result<Vec<SentinelVerification>, Failure> {
        Ok(self
            .0
            .sentinel_verifications(&asset_id)?
            .into_iter()
            .collect())
    }
    /// An asset's address proofs (offline).
    pub fn sentinel_address_proofs(
        &self,
        asset_id: String,
    ) -> Result<Vec<SentinelAddressProof>, Failure> {
        Ok(self
            .0
            .sentinel_address_proofs(&asset_id)?
            .into_iter()
            .collect())
    }
    /// Starts proving an asset (online): the server mints the challenge and the asset is pending. `dns_txt` for a domain; `file_challenge` for a host, service or deploy (a host's proof is also its addresses').
    pub fn sentinel_start_verification(
        &self,
        asset_id: String,
        method: String,
    ) -> Result<SentinelChallenge, Failure> {
        Ok(self.0.sentinel_start_verification(&asset_id, &method)?)
    }
    /// Asks the server to look for the asset's challenge now (online: `sentinel-bot`'s `verify-asset`), then reads the asset again. Only the server writes `verified`.
    pub fn sentinel_check_verification(
        &self,
        asset_id: String,
    ) -> Result<SentinelVerifyOutcome, Failure> {
        Ok(self.0.sentinel_check_verification(&asset_id)?)
    }
    /// The checks (offline): by kind, then title.
    pub fn sentinel_checks(&self) -> Result<Vec<SentinelCheck>, Failure> {
        Ok(self
            .0
            .sentinel_checks()?
            .into_iter()
            .map(sentinel_check_out)
            .collect())
    }
    /// Writes a check (offline, queued), keeping only its kind's thresholds. Its kind is fixed once written. A probing check (`http_surface`, `port_surface`) is turned on only by an owner or admin; anyone turns one off.
    pub fn sentinel_save_check(&self, c: SentinelCheck) -> Result<String, Failure> {
        Ok(self.0.sentinel_save_check(&sentinel_check_in(c))?)
    }
    /// Deletes a check (offline, queued): an owner's or admin's. Its findings stay, without it.
    pub fn sentinel_delete_check(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_check(&id)?)
    }
    /// The assets a check reaches now (offline).
    pub fn sentinel_check_targets(&self, check_id: String) -> Result<Vec<SentinelAsset>, Failure> {
        Ok(self
            .0
            .sentinel_check_targets(&check_id)?
            .into_iter()
            .map(sentinel_asset_out)
            .collect())
    }
    /// Whether a check of `check_kind` may probe an asset now, and why not (offline; the server decides at run time).
    pub fn sentinel_gate(
        &self,
        asset_id: String,
        check_kind: String,
    ) -> Result<SentinelGate, Failure> {
        Ok(self.0.sentinel_gate(&asset_id, &check_kind)?)
    }
    /// The findings in triage order (offline): reopened, new, acknowledged, dismissed, resolved; worst first within each.
    pub fn sentinel_findings(&self) -> Result<Vec<SentinelFinding>, Failure> {
        Ok(self
            .0
            .sentinel_findings()?
            .into_iter()
            .map(sentinel_finding_out)
            .collect())
    }
    /// One finding (offline).
    pub fn sentinel_finding(&self, id: String) -> Result<SentinelFinding, Failure> {
        Ok(sentinel_finding_out(self.0.sentinel_finding(&id)?))
    }
    /// A finding's history, oldest first (offline).
    pub fn sentinel_finding_events(
        &self,
        finding_id: String,
    ) -> Result<Vec<SentinelFindingEvent>, Failure> {
        Ok(self
            .0
            .sentinel_finding_events(&finding_id)?
            .into_iter()
            .collect())
    }
    /// Triages a finding (offline, queued): `acknowledged` or `dismissed`, with a note. Never `resolved`: that is a passing check's.
    pub fn sentinel_triage(&self, id: String, status: String, note: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_triage(&id, &status, &note)?)
    }
    /// Accepts a finding's risk until `expires_at` (offline, queued): an owner's or admin's, reasoned, within 365 days, on a finding not resolved. The server then dismisses the finding; when the accept lapses, a condition still true reopens.
    pub fn sentinel_accept_risk(
        &self,
        finding_id: String,
        reason: String,
        expires_at: String,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .sentinel_accept_risk(&finding_id, &reason, &expires_at)?)
    }
    /// The organization's risk-accepts, newest first (offline).
    pub fn sentinel_risk_accepts(&self) -> Result<Vec<SentinelRiskAccept>, Failure> {
        Ok(self
            .0
            .sentinel_risk_accepts()?
            .into_iter()
            .map(sentinel_risk_accept_out)
            .collect())
    }
    /// Revokes a risk-accept (online): an owner's or admin's. The next sweep re-arms the finding if its condition still holds.
    pub fn sentinel_revoke_risk_accept(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_revoke_risk_accept(&id)?)
    }
    /// The watch list (offline): by kind, then value.
    pub fn sentinel_watch_items(&self) -> Result<Vec<SentinelWatchItem>, Failure> {
        Ok(self
            .0
            .sentinel_watch_items()?
            .into_iter()
            .map(sentinel_watch_item_out)
            .collect())
    }
    /// Adds or edits a watch item (offline, queued): a product, vendor or keyword, each value once per kind. A lookalike-domain watch waits for a source of newly seen names, so it is not offered yet (`bad_kind`).
    pub fn sentinel_save_watch_item(&self, w: SentinelWatchItem) -> Result<String, Failure> {
        Ok(self
            .0
            .sentinel_save_watch_item(&sentinel_watch_item_in(w))?)
    }
    /// Removes a watch item (offline, queued).
    pub fn sentinel_delete_watch_item(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_watch_item(&id)?)
    }
    /// The intel stream (offline): items the estate's open findings cite first (with the assets), then exploited ones, then the newest.
    pub fn sentinel_intel(&self) -> Result<Vec<SentinelIntelItem>, Failure> {
        Ok(self.0.sentinel_intel()?.into_iter().collect())
    }
    /// A framework's controls with the organization's state (offline), in the catalogue's order.
    pub fn sentinel_controls(&self, framework: String) -> Result<Vec<SentinelControl>, Failure> {
        Ok(self
            .0
            .sentinel_controls(&framework)?
            .into_iter()
            .map(sentinel_control_out)
            .collect())
    }
    /// Assesses a control (offline, queued): an owner's or admin's. The sweep's roll folds it in; a gap the evidence shows outranks it.
    pub fn sentinel_assess_control(
        &self,
        control_id: String,
        status: String,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .sentinel_assess_control(&control_id, &status, &note)?)
    }
    /// The attestations (offline): soonest to lapse first.
    pub fn sentinel_attestations(&self) -> Result<Vec<SentinelAttestation>, Failure> {
        Ok(self
            .0
            .sentinel_attestations()?
            .into_iter()
            .map(sentinel_attestation_out)
            .collect())
    }
    /// Records or edits an attestation (offline, queued): about an asset or a named subject, holding at most 90 days (90 when no end is given).
    pub fn sentinel_save_attestation(&self, a: SentinelAttestation) -> Result<String, Failure> {
        Ok(self
            .0
            .sentinel_save_attestation(&sentinel_attestation_in(a))?)
    }
    /// Removes an attestation (offline, queued): its maker's or an admin's (the server decides).
    pub fn sentinel_delete_attestation(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_attestation(&id)?)
    }
    /// The posture marks, newest first (offline): the Standing curve.
    pub fn sentinel_posture_marks(&self) -> Result<Vec<SentinelPostureMark>, Failure> {
        Ok(self.0.sentinel_posture_marks()?.into_iter().collect())
    }
    /// The sweep's runs, newest first (offline).
    pub fn sentinel_sweep_runs(&self) -> Result<Vec<SentinelSweepRun>, Failure> {
        Ok(self.0.sentinel_sweep_runs()?.into_iter().collect())
    }
    /// The probe log, newest first (offline): an asset's, or all.
    pub fn sentinel_probe_runs(
        &self,
        asset_id: Option<String>,
    ) -> Result<Vec<SentinelProbeRun>, Failure> {
        Ok(self
            .0
            .sentinel_probe_runs(asset_id.as_deref())?
            .into_iter()
            .collect())
    }
    /// The imported reports, newest first (offline).
    pub fn sentinel_imports(&self) -> Result<Vec<SentinelImport>, Failure> {
        Ok(self.0.sentinel_imports()?.into_iter().collect())
    }
    /// The review queue, newest first (offline): pending items only.
    pub fn sentinel_suggestions(&self) -> Result<Vec<SentinelSuggestion>, Failure> {
        Ok(self
            .0
            .sentinel_suggestions()?
            .into_iter()
            .map(sentinel_suggestion_out)
            .collect())
    }
    /// Dismisses a suggestion (offline, queued).
    pub fn sentinel_dismiss_suggestion(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_dismiss_suggestion(&id)?)
    }
    /// Accepts a suggestion (online, `sentinel-ai`'s `accept-suggestion`): the server writes what it proposed (a drafted check arrives disabled), then the estate is read again. The id of what it wrote.
    pub fn sentinel_accept_suggestion(&self, id: String) -> Result<Option<String>, Failure> {
        Ok(self.0.sentinel_accept_suggestion(&id)?)
    }
    /// What Watch shows at `now` (RFC 3339), from the stored rows only.
    pub fn sentinel_watch_summary(&self, now: String) -> Result<SentinelWatchSummary, Failure> {
        Ok(self.0.sentinel_watch_summary(&now)?)
    }
    /// The triage queue Watch shows: open findings not yet acknowledged (reopened, then new), worst first (offline).
    pub fn sentinel_triage_queue(&self) -> Result<Vec<SentinelFinding>, Failure> {
        Ok(self
            .0
            .sentinel_triage_queue()?
            .into_iter()
            .map(sentinel_finding_out)
            .collect())
    }
    /// Runs the checks now (online, `sentinel-bot`'s `run`): a forced sweep of the organization, rate-limited per member, then the estate read again. The run's id.
    pub fn sentinel_run_checks(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.sentinel_run_checks()?)
    }
    /// Imports a scan report the organization ran itself (online, `sentinel-bot`'s `import-report`): nmap XML, at most 5 MB. Its rows fold into findings through the same dedupe; a malformed file applies nothing and says why. The import's record.
    pub fn sentinel_import_report(
        &self,
        file_name: String,
        content: String,
    ) -> Result<SentinelImport, Failure> {
        Ok(self.0.sentinel_import_report(&file_name, &content)?)
    }
    /// Sets the organization's scan ceiling, 0–2 (online): an owner's or admin's.
    pub fn sentinel_set_scan_ceiling(&self, tier: u32) -> Result<(), Failure> {
        Ok(self.0.sentinel_set_scan_ceiling(tier)?)
    }
    /// The team (online): every member with their email and role.
    pub fn sentinel_team(&self) -> Result<Vec<SentinelTeamMember>, Failure> {
        Ok(self.0.sentinel_team()?.into_iter().collect())
    }
    /// The invitations waiting to be claimed (online): an owner's or admin's view.
    pub fn sentinel_invites(&self) -> Result<Vec<SentinelInvite>, Failure> {
        Ok(self.0.sentinel_invites()?.into_iter().collect())
    }
    /// Invites someone by email (online): an owner's or admin's; `admin` or `member`. Whoever signs in with that address joins.
    pub fn sentinel_invite(&self, email: String, role: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_invite(&email, &role)?)
    }
    /// Withdraws an invitation (online).
    pub fn sentinel_withdraw_invite(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_withdraw_invite(&id)?)
    }
    /// Changes a member's role (online). Only an owner names or demotes an owner; the last owner stays.
    pub fn sentinel_set_role(&self, user_id: String, role: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_set_role(&user_id, &role)?)
    }
    /// Removes a member (online).
    pub fn sentinel_remove_member(&self, user_id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_remove_member(&user_id)?)
    }
    /// Asks to delete the organization (online): an owner's, typing its name; it goes 30 days on unless an owner takes it back.
    pub fn sentinel_request_deletion(&self, typed_name: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_request_deletion(&typed_name)?)
    }
    /// Takes back a deletion request (online).
    pub fn sentinel_cancel_deletion(&self) -> Result<(), Failure> {
        Ok(self.0.sentinel_cancel_deletion()?)
    }
    /// What the member asked Vigil to remember in this organization, newest first (offline). Only their own: no one else's is on this device.
    pub fn sentinel_memories(&self) -> Result<Vec<SentinelMemory>, Failure> {
        Ok(self
            .0
            .sentinel_memories()?
            .into_iter()
            .map(sentinel_memory_out)
            .collect())
    }
    /// Keeps something for Vigil to remember (offline, queued): a preference, context, decision or exception, about an asset or the whole estate. It shapes Vigil's words; it never suppresses a finding (that is a dismissal or a risk-accept).
    pub fn sentinel_save_memory(&self, m: SentinelMemory) -> Result<String, Failure> {
        Ok(self.0.sentinel_save_memory(&sentinel_memory_in(m))?)
    }
    /// Forgets a memory (offline, queued).
    pub fn sentinel_delete_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_memory(&id)?)
    }
    /// Accepts the authoritative server row for one conflicted estate record.
    pub fn sentinel_use_server_row(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_use_server_row(&kind, &id)?)
    }
    /// Reapplies one conflicted local change over the authoritative revision last read; a conflicted delete is reapplied as a delete.
    pub fn sentinel_keep_local_row(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_keep_local_row(&kind, &id)?)
    }
    /// Deletes the member's own account (online, `sentinel-bot`'s `delete-account`), then wipes this device. Their memberships and conversations go with it; each organization's estate stays with the organization. Refused while they are an organization's last owner.
    pub fn sentinel_delete_account(&self) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_account()?)
    }
    /// The organization's estate as this device holds it, as JSON (offline): assets, checks, findings and their history, risk-accepts, watch items, assessments, attestations, posture marks and the probe log. For export.
    pub fn sentinel_export_json(&self) -> Result<String, Failure> {
        Ok(self.0.sentinel_export_json()?)
    }
    /// Where Vigil thinks on this device: `dutiva` (the default), `device` or `own`.
    pub fn sentinel_vigil_brain(&self) -> Result<String, Failure> {
        Ok(self.0.sentinel_vigil_brain()?)
    }
    /// Chooses where Vigil thinks on this device; never synced. `own` needs the member's model first.
    pub fn set_sentinel_vigil_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_sentinel_vigil_brain(&brain)?)
    }
    /// The member's own model, if set.
    pub fn sentinel_vigil_own_model(&self) -> Result<Option<SentinelOwnModel>, Failure> {
        Ok(self.0.sentinel_vigil_own_model()?)
    }
    /// Keeps the member's own model: a private address, or a cloud provider over `https` with their own key (ADR-0024, decision 5). A key typed here is kept in the vault and sent only to that address; changing the address forgets it.
    pub fn set_sentinel_vigil_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_sentinel_vigil_own_model(&url, &model, key)?)
    }
    /// Forgets the member's own model and its key; Vigil goes back to `dutiva` if it was there.
    pub fn clear_sentinel_vigil_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_sentinel_vigil_own_model()?)
    }
    /// The models an own address offers (for "Find it for me").
    pub fn sentinel_vigil_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.sentinel_vigil_own_probe(&url, key)?)
    }
    /// The member's conversations with Vigil in the active organization, newest first (offline).
    pub fn sentinel_vigil_threads(&self) -> Result<Vec<SentinelVigilThread>, Failure> {
        Ok(self.0.sentinel_vigil_threads()?.into_iter().collect())
    }
    /// A conversation's messages (offline).
    pub fn sentinel_vigil_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<SentinelVigilMessage>, Failure> {
        Ok(self
            .0
            .sentinel_vigil_messages(&thread_id)?
            .into_iter()
            .collect())
    }
    /// Sends the member's words to Vigil where it thinks: `dutiva` (online, `sentinel-ai`) or `own` (their model, called here). On `device` the app runs the turn ([`Core::sentinel_vigil_local_turn`]). A crisis turn goes nowhere and gets the fixed reply.
    pub fn sentinel_vigil_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<SentinelAttachment>,
    ) -> Result<SentinelVigilReply, Failure> {
        Ok(self.0.sentinel_vigil_send(
            thread_id.as_deref(),
            &text,
            &lang,
            &files.into_iter().collect::<Vec<_>>(),
        )?)
    }
    /// The turn for a model on this device: Vigil's rules, the conversation kept here and the member's words; or, for a crisis turn, the fixed reply and nothing to run.
    pub fn sentinel_vigil_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<SentinelAttachment>,
    ) -> Result<SentinelVigilTurn, Failure> {
        Ok(self.0.sentinel_vigil_local_turn(
            thread_id.as_deref(),
            &text,
            &lang,
            &files.into_iter().collect::<Vec<_>>(),
        )?)
    }
    /// Files a reply from this device's model (or the member's own) in the conversation kept here.
    pub fn sentinel_vigil_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<SentinelVigilReply, Failure> {
        Ok(self
            .0
            .sentinel_vigil_local_answer(thread_id.as_deref(), &text, &reply, &file_names)?)
    }
    /// Forgets a conversation kept on this device only.
    pub fn forget_sentinel_vigil_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_sentinel_vigil_thread(&thread_id)?)
    }
    /// (only the kinds it lowers).
    pub fn sentinel_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.sentinel_agent_ceiling()?)
    }
    /// (`unknown_kind`, `unknown_level`); `InvalidSentinel` (`admin_only`).
    pub fn sentinel_set_agent_ceiling(
        &self,
        caps: Vec<AgentCap>,
    ) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.sentinel_set_agent_ceiling(&caps)?)
    }
}

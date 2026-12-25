//! Dutiva Ops (ADR-0023): an organization's operating record, cached on the
//! device and synced, as Press's desk is (ADR-0022).
//!
//! - **The door:** claim any invitation waiting for this email
//!   (`ops_claim_invitations`), read the member's organizations
//!   (`ops_memberships`: the member's id, the organization's profile, the
//!   role, a consultant's `granted_modules`, the access window, `expired`)
//!   and each team (`ops_team`: addresses and names), or create one
//!   (`ops_create_org`; its creator is its owner). Leaving keeps the last
//!   owner. Owners and admins manage the team and the profile online
//!   (`ops_set_role`, `ops_remove_member`, `ops_invite`,
//!   `ops_update_org`); the invitation's note is written here, handed to
//!   the inviter's own mail.
//! - **Reach, as the server decides it** (`DATA_MODEL.md`, Access): every
//!   role reads every module but a consultant, who reads and drafts only in
//!   the modules granted; relationships, work and records write at
//!   `member` and delete at `manager`; finance and governance write at
//!   `professional` and delete at `admin`; a viewer writes nothing, a
//!   consultant deletes nothing; an entity and a party are reached through
//!   finance or governance; past `access_expires_at` a member reaches
//!   nothing. A list returns nothing the member can't reach and a save
//!   refuses `not_allowed` before it is queued, so the app never shows
//!   what the server's row security would refuse. The server still decides.
//! - **The records:** the four modules' tables (`ops_relationships.rs`,
//!   `ops_work.rs`, `ops_records.rs`, `ops_finance.rs`,
//!   `ops_governance.rs`), one row shape on the device (the server row as
//!   JSON) with the per-row revision outbox, and what the server writes
//!   (the team, notifications, workflow runs, the audit trail, Helm's
//!   proposals), read on every sync.
//! - **Money** is a decimal string beside its ISO 4217 currency, parsed and
//!   formatted through one path ([`ops_money`]); never a float. A value the
//!   server sends as `numeric` is read as text.
//! - **Home:** the first screen's counts and lists, from stored rows only.
//! - **Export:** everything the member reaches in the active organization,
//!   as JSON (and one table as CSV), from the device's copy; the trail's
//!   `export` row is sent on the next sync (`ops_record_export`).
//! - **Refusals:** a server's code is read as the core's name for the same
//!   rule (`refusal_code`), so a row's `sync_error` and an online act's
//!   `InvalidOps` speak the app's words.
//!
//! Ops records; people act: nothing here transmits (a comms draft is handed
//! to the person's own mail as a `mailto:`).

use std::fmt::Write as _;

use rusqlite::{OptionalExtension, params};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use time::format_description::well_known::Rfc3339;
use time::macros::format_description;
use time::{Date, OffsetDateTime, UtcOffset};
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::error::{CoreError, Result};
use crate::remote::Session;
use crate::store::Store;

pub use dutiva_types::ops::{
    OpsAuditEvent, OpsExportFile, OpsHelmProposal, OpsInvitation, OpsRecentItem, OpsRecordKind,
    OpsRecordRef, OpsTeamMember,
};

const ACTIVE_ORG: &str = "ops_active_organization";
/// Meta key prefix: a membership's member id and its organization's profile,
/// by organization, as the door last read them (JSON).
const ORG_META: &str = "ops_org:";
/// Meta key prefix: exports taken here and not yet in the trail, by
/// organization (a count).
const EXPORTS: &str = "ops_exports:";

/// Where an invited person signs in: Ops's web app (`FACTS.md`), and the
/// app on any device.
pub const OPS_SIGN_IN_URL: &str = "https://ops.dutiva.ca/app";

/// The five modules, as the server names them.
pub const OPS_MODULES: [&str; 5] = ["relationships", "work", "records", "finance", "governance"];

/// The seven roles, highest first.
pub const OPS_ROLES: [&str; 7] = [
    "owner",
    "admin",
    "manager",
    "professional",
    "member",
    "consultant",
    "viewer",
];

pub(crate) fn invalid(code: &str) -> CoreError {
    CoreError::InvalidOps(code.to_owned())
}

/// A row deleted on this device, waiting for the server to delete it too.
const DELETED: &str = "_deleted";
/// The durable operation identity minted for one deliberate row mutation.
const OPS_OP_ID: &str = "_op_id";
/// The server revision of an admitted first phase whose deferred phase is
/// still outstanding. This is device-local continuation state, never wire data.
const OPS_MAIN_REVISION: &str = "_main_revision";
/// The authoritative row last read beside a conflicted local copy. It stays
/// device-local and is removed once the conflict is resolved.
const SERVER_BODY: &str = "_server_body";
/// Whether a visible conflicted row was meant to be deleted. Device-local
/// resolution state, never wire data.
const CONFLICT_DELETE: &str = "_conflict_delete";
/// Whether a child row is hidden while its parent's delete waits for the
/// server. Device-local cascade state, never wire data.
const CASCADE_DELETED: &str = "_cascade_deleted";
/// Whether the parent's delete is admitted and the next server read decides
/// this child's fate. Device-local cascade state, never wire data.
const CASCADE_ADMITTED: &str = "_cascade_delete_admitted";
/// Whether a quiet task is only the device's preview of a plan activation.
/// Device-local provenance, never wire data.
pub(crate) const ACTIVATION_PREVIEW: &str = "_activation_preview";

fn compare_write_kind(kind: Kind) -> bool {
    matches!(kind.access(), Access::Write | Access::Own)
}

/// The wire operation for one phase of one deliberate mutation. If the
/// device's knowledge changes the action or base it must present, that phase
/// gets its own receipt key; a retry in the same local state derives the same
/// identity exactly.
fn mutation_operation_id(operation_id: &str, action: &str, base_revision: Option<i64>) -> String {
    Uuid::new_v5(
        &Uuid::NAMESPACE_URL,
        format!("ops-row|{operation_id}|{action}|{base_revision:?}").as_bytes(),
    )
    .to_string()
}

fn is_deleted(v: &Value) -> bool {
    v.get(DELETED).and_then(Value::as_bool) == Some(true)
}

fn cascade_deleted(v: &Value) -> bool {
    v.get(CASCADE_DELETED).and_then(Value::as_bool) == Some(true)
}

fn hidden_from_reads(v: &Value) -> bool {
    is_deleted(v) || cascade_deleted(v)
}

// ------------------------------------------------------------------ types

/// One of the member's organizations, as the door last read it.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsMembership {
    /// The organization's id.
    pub organization_id: String,
    /// The member's own id there (`organization_members.id`): what an
    /// assignee or an author names.
    pub member_id: String,
    /// Its name.
    pub name: String,
    /// Its legal name (blank when not given, or for an expired member).
    pub legal_name: String,
    /// Its country, two letters (`CA`).
    pub country: String,
    /// The language it works in by default (`en`, `fr`).
    pub default_locale: String,
    /// `owner`, `admin`, `manager`, `professional`, `member`, `consultant`
    /// or `viewer`.
    pub role: String,
    /// A consultant's modules; empty for every other role.
    pub granted_modules: Vec<String>,
    /// When the member's access ends (RFC 3339), if it does.
    pub access_expires_at: Option<String>,
    /// The server's flag: the window had passed when the door read it.
    pub expired: bool,
    /// The organization is closing (`ops_close_org`): it opens to no member
    /// until an owner cancels, and is purged at `purge_after`.
    pub closing: bool,
    /// When a closing organization is purged (RFC 3339).
    pub purge_after: Option<String>,
}

/// A role's rank, as the server ranks it (owner 70 … viewer 10).
#[must_use]
pub fn ops_role_rank(role: &str) -> u8 {
    match role {
        "owner" => 70,
        "admin" => 60,
        "manager" => 50,
        "professional" => 40,
        "member" => 30,
        "consultant" => 20,
        "viewer" => 10,
        _ => 0,
    }
}

/// The lowest rank that writes (`delete == false`) or deletes in a module
/// (`ops_module_floor`); `None` for a module that doesn't exist.
fn module_floor(module: &str, delete: bool) -> Option<u8> {
    match (module, delete) {
        ("relationships" | "work" | "records", false) => Some(30),
        ("relationships" | "work" | "records", true) => Some(50),
        ("finance" | "governance", false) => Some(40),
        ("finance" | "governance", true) => Some(60),
        _ => None,
    }
}

impl OpsMembership {
    /// Whether the access window has passed (the server's flag, or the
    /// clock since): an expired member reaches nothing.
    #[must_use]
    pub fn is_expired(&self) -> bool {
        self.expired
            || self
                .access_expires_at
                .as_deref()
                .and_then(|t| OffsetDateTime::parse(t, &Rfc3339).ok())
                .is_some_and(|t| t <= OffsetDateTime::now_utc())
    }

    /// Whether the member reaches nothing here: the window has passed, or
    /// the organization is closing (the server's reach helpers answer as
    /// for a non-member).
    #[must_use]
    pub fn is_shut(&self) -> bool {
        self.closing || self.is_expired()
    }

    /// Whether this member manages the team (`owner`, `admin`).
    #[must_use]
    pub fn manages(&self) -> bool {
        !self.is_shut() && matches!(self.role.as_str(), "owner" | "admin")
    }

    /// `can_reach_module`: reads.
    #[must_use]
    pub fn reaches(&self, module: &str) -> bool {
        OPS_MODULES.contains(&module)
            && !self.is_shut()
            && (self.role != "consultant" || self.granted_modules.iter().any(|m| m == module))
    }

    /// `can_write_module`: inserts and updates.
    #[must_use]
    pub fn writes(&self, module: &str) -> bool {
        let Some(floor) = module_floor(module, false) else {
            return false;
        };
        if self.is_shut() {
            return false;
        }
        match self.role.as_str() {
            "viewer" => false,
            "consultant" => self.granted_modules.iter().any(|m| m == module),
            role => ops_role_rank(role) >= floor,
        }
    }

    /// `can_delete_module`: deletes; never a consultant or a viewer.
    #[must_use]
    pub fn deletes(&self, module: &str) -> bool {
        let Some(floor) = module_floor(module, true) else {
            return false;
        };
        !self.is_shut()
            && !matches!(self.role.as_str(), "consultant" | "viewer")
            && ops_role_rank(&self.role) >= floor
    }

    /// The modules this member reads, in order.
    #[must_use]
    pub fn modules_read(&self) -> Vec<String> {
        OPS_MODULES
            .iter()
            .filter(|m| self.reaches(m))
            .map(|m| (*m).to_owned())
            .collect()
    }

    /// The modules this member writes, in order.
    #[must_use]
    pub fn modules_written(&self) -> Vec<String> {
        OPS_MODULES
            .iter()
            .filter(|m| self.writes(m))
            .map(|m| (*m).to_owned())
            .collect()
    }

    /// The modules this member deletes in, in order.
    #[must_use]
    pub fn modules_deleted(&self) -> Vec<String> {
        OPS_MODULES
            .iter()
            .filter(|m| self.deletes(m))
            .map(|m| (*m).to_owned())
            .collect()
    }
}

/// Where the member stands after signing in.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum OpsDoor {
    /// In at least one organization (an expired one included, flagged);
    /// the active one is set.
    Member(Vec<OpsMembership>),
    /// Signed in, in no organization: they create one (self-serve).
    NeedsOrganization,
}

/// A record's sync state on this device.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct OpsSyncState {
    /// Changed here and not yet accepted by the server.
    pub pending: bool,
    /// The server's refusal code, if it refused the last change.
    pub error: Option<String>,
}

/// An in-app notification, written by the server in both languages.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsNotification {
    /// Its id.
    pub id: String,
    /// What it is about (the server's kind).
    pub kind: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// Its body in English.
    pub body_en: String,
    /// Its body in French.
    pub body_fr: String,
    /// Where in the app it leads.
    pub route_link: String,
    /// When the member read it.
    pub read_at: Option<String>,
    /// When it was written.
    pub created_at: Option<String>,
    /// Its sync state (a read mark waiting to be sent).
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// Home, the first screen: from stored rows only, within the member's reach.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsHome {
    /// The member's tasks due today and not yet late.
    pub tasks_due_today: Vec<crate::ops_work::OpsTask>,
    /// The member's tasks past due and still open.
    pub tasks_overdue: Vec<crate::ops_work::OpsTask>,
    /// Approvals pending that this member may decide.
    pub approvals_waiting: Vec<crate::ops_work::OpsApproval>,
    /// Opportunities not yet won or lost.
    pub open_opportunities: Vec<crate::ops_relationships::OpsOpportunity>,
    /// Documents and knowledge entries changed most recently (ten).
    pub recent_records: Vec<OpsRecentItem>,
    /// Filings not yet filed, due within 30 days or already late.
    pub upcoming_filings: Vec<crate::ops_governance::OpsFiling>,
    /// Notifications not yet read.
    pub unread_notifications: u32,
}

// ------------------------------------------------------------------- kinds

/// How the member may write a kind.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Access {
    /// Insert, update, delete (by the module's floors).
    Write,
    /// Insert only: immutable once written (`document_versions`).
    InsertOnly,
    /// The server's alone.
    ReadOnly,
    /// The member's own notifications: mark read, clear.
    Own,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Kind {
    Member,
    Company,
    Contact,
    Opportunity,
    Activity,
    CommsDraft,
    CommsLog,
    Entity,
    Party,
    Account,
    Movement,
    Holding,
    Deal,
    Commitment,
    CapitalCall,
    FinanceDecision,
    Document,
    DocumentVersion,
    DocumentLink,
    Knowledge,
    GovRecord,
    GovDecision,
    Officer,
    Shareholder,
    Filing,
    Task,
    Plan,
    PlanStep,
    Workflow,
    WorkflowRun,
    Approval,
    Notification,
    AuditEvent,
    HelmProposal,
    /// A conversation with Helm on `dutiva`, kept here to read offline;
    /// never sent (the server keeps its own). Not in `ALL`.
    HelmThread,
    /// A conversation with Helm on `device` or `own`: on this device only.
    HelmLocal,
}

impl Kind {
    /// Every kind, parents before children: the order the outbox is sent in.
    pub(crate) const ALL: [Self; 34] = [
        Self::Member,
        Self::Company,
        Self::Contact,
        Self::Opportunity,
        Self::Activity,
        Self::CommsDraft,
        Self::CommsLog,
        Self::Entity,
        Self::Party,
        Self::Account,
        Self::Movement,
        Self::Holding,
        Self::Deal,
        Self::Commitment,
        Self::CapitalCall,
        Self::FinanceDecision,
        Self::Document,
        Self::DocumentVersion,
        Self::DocumentLink,
        Self::Knowledge,
        Self::GovRecord,
        Self::GovDecision,
        Self::Officer,
        Self::Shareholder,
        Self::Filing,
        Self::Task,
        Self::Plan,
        Self::PlanStep,
        Self::Workflow,
        Self::WorkflowRun,
        Self::Approval,
        Self::Notification,
        Self::AuditEvent,
        Self::HelmProposal,
    ];

    pub(crate) fn code(self) -> &'static str {
        match self {
            Self::Member => "member",
            Self::Company => "company",
            Self::Contact => "contact",
            Self::Opportunity => "opportunity",
            Self::Activity => "activity",
            Self::CommsDraft => "comms_draft",
            Self::CommsLog => "comms_log",
            Self::Entity => "entity",
            Self::Party => "party",
            Self::Account => "account",
            Self::Movement => "movement",
            Self::Holding => "holding",
            Self::Deal => "deal",
            Self::Commitment => "commitment",
            Self::CapitalCall => "capital_call",
            Self::FinanceDecision => "finance_decision",
            Self::Document => "document",
            Self::DocumentVersion => "document_version",
            Self::DocumentLink => "document_link",
            Self::Knowledge => "knowledge",
            Self::GovRecord => "gov_record",
            Self::GovDecision => "gov_decision",
            Self::Officer => "officer",
            Self::Shareholder => "shareholder",
            Self::Filing => "filing",
            Self::Task => "task",
            Self::Plan => "plan",
            Self::PlanStep => "plan_step",
            Self::Workflow => "workflow",
            Self::WorkflowRun => "workflow_run",
            Self::Approval => "approval",
            Self::Notification => "notification",
            Self::AuditEvent => "audit_event",
            Self::HelmProposal => "helm_proposal",
            Self::HelmThread => "helm_thread",
            Self::HelmLocal => "helm_local",
        }
    }

    fn from_code(code: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|k| k.code() == code)
    }

    pub(crate) fn from_table(table: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|k| k.table() == table)
    }

    pub(crate) fn table(self) -> &'static str {
        match self {
            Self::Member => "organization_members",
            Self::Company => "crm_companies",
            Self::Contact => "crm_contacts",
            Self::Opportunity => "crm_opportunities",
            Self::Activity => "crm_activities",
            Self::CommsDraft => "comms_drafts",
            Self::CommsLog => "comms_log",
            Self::Entity => "finance_entities",
            Self::Party => "finance_parties",
            Self::Account => "finance_accounts",
            Self::Movement => "finance_movements",
            Self::Holding => "finance_holdings",
            Self::Deal => "finance_deals",
            Self::Commitment => "finance_commitments",
            Self::CapitalCall => "finance_capital_calls",
            Self::FinanceDecision => "finance_decisions",
            Self::Document => "documents",
            Self::DocumentVersion => "document_versions",
            Self::DocumentLink => "document_links",
            Self::Knowledge => "knowledge_entries",
            Self::GovRecord => "gov_records",
            Self::GovDecision => "gov_decisions",
            Self::Officer => "gov_officers",
            Self::Shareholder => "gov_shareholders",
            Self::Filing => "gov_filings",
            Self::Task => "tasks",
            Self::Plan => "plans",
            Self::PlanStep => "plan_steps",
            Self::Workflow => "workflows",
            Self::WorkflowRun => "workflow_runs",
            Self::Approval => "approvals",
            Self::Notification => "notifications",
            Self::AuditEvent => "audit_events",
            Self::HelmProposal => "helm_proposals",
            // Kept here only: not in `ALL`, so never read from or sent to
            // a table.
            Self::HelmThread | Self::HelmLocal => "",
        }
    }

    /// The module(s) whose reach governs the kind; empty for the server's
    /// own rows (the team, notifications, the trail, proposals).
    pub(crate) fn modules(self) -> &'static [&'static str] {
        match self {
            Self::Company
            | Self::Contact
            | Self::Opportunity
            | Self::Activity
            | Self::CommsDraft
            | Self::CommsLog => &["relationships"],
            Self::Entity | Self::Party => &["finance", "governance"],
            Self::Account
            | Self::Movement
            | Self::Holding
            | Self::Deal
            | Self::Commitment
            | Self::CapitalCall
            | Self::FinanceDecision => &["finance"],
            Self::Document | Self::DocumentVersion | Self::DocumentLink | Self::Knowledge => {
                &["records"]
            }
            Self::GovRecord
            | Self::GovDecision
            | Self::Officer
            | Self::Shareholder
            | Self::Filing => &["governance"],
            Self::Task
            | Self::Plan
            | Self::PlanStep
            | Self::Workflow
            | Self::WorkflowRun
            | Self::Approval => &["work"],
            Self::Member
            | Self::Notification
            | Self::AuditEvent
            | Self::HelmProposal
            | Self::HelmThread
            | Self::HelmLocal => &[],
        }
    }

    fn access(self) -> Access {
        match self {
            Self::DocumentVersion => Access::InsertOnly,
            Self::Member
            | Self::WorkflowRun
            | Self::AuditEvent
            | Self::HelmProposal
            | Self::HelmThread
            | Self::HelmLocal => Access::ReadOnly,
            Self::Notification => Access::Own,
            _ => Access::Write,
        }
    }

    /// `numeric` columns: read as text so no float ever holds them.
    fn numeric(self) -> &'static [&'static str] {
        match self {
            Self::Opportunity | Self::Deal => &["value"],
            Self::Movement | Self::CapitalCall => &["amount"],
            Self::Commitment => &["committed", "called"],
            Self::Entity => &["ownership_pct"],
            Self::Shareholder => &["share_count", "ownership_pct"],
            _ => &[],
        }
    }

    /// Columns the server sets, never sent.
    fn server_set(self) -> &'static [&'static str] {
        match self {
            // `called` follows the received calls (`ops_capital_call_ledger`).
            Self::Commitment => &["created_by", "created_at", "updated_at", "called"],
            // The requester and the decider are stamped by `ops_approvals_guard`.
            Self::Approval => &[
                "created_by",
                "created_at",
                "updated_at",
                "requested_by_member_id",
                "decided_by_member_id",
                "decided_at",
            ],
            // The current version follows the version row, written by the
            // server's document trigger in the same transaction.
            Self::Document => &[
                "created_by",
                "created_at",
                "updated_at",
                "current_version_id",
                "content_hash",
            ],
            // The writer is the caller's membership, stamped by migration
            // 0011's attribution triggers.
            Self::Activity | Self::CommsDraft | Self::DocumentVersion | Self::FinanceDecision => {
                &["created_by", "created_at", "updated_at", "author_member_id"]
            }
            Self::CommsLog => &[
                "created_by",
                "created_at",
                "updated_at",
                "logged_by_member_id",
            ],
            // The server stamps when activation happened; the member chooses
            // only the start day.
            Self::Plan => &["created_by", "created_at", "updated_at", "activated_at"],
            // Task provenance and recurrence lineage come from the server's
            // activation, workflow and sweep transactions.
            Self::Task => &[
                "created_by",
                "created_at",
                "updated_at",
                "source_type",
                "source_id",
                "recurrence_of",
            ],
            _ => &["created_by", "created_at", "updated_at"],
        }
    }

    /// An update sends only these columns (the column grants).
    fn patch_fields(self) -> Option<&'static [&'static str]> {
        match self {
            Self::Approval => Some(&["status", "note"]),
            Self::Notification => Some(&["read_at"]),
            _ => None,
        }
    }

    /// Columns constrained by rows the same sync may only just send (a
    /// parent entity, a merged contact, a holding's deal, a document whose
    /// first version is not there yet): sent after everything else, the
    /// insert carrying the value given here.
    fn deferred(self) -> &'static [(&'static str, &'static str)] {
        match self {
            Self::Contact => &[("merged_into_id", "")],
            Self::Entity => &[("parent_entity_id", "")],
            Self::Holding => &[("source_deal_id", "")],
            Self::Document => &[("status", "draft")],
            Self::Plan => &[("status", "draft"), ("activation_start", "")],
            _ => &[],
        }
    }

    /// What the sync reads, past `select=` and the organization.
    fn select(self) -> String {
        let mut s = "*".to_owned();
        for c in self.numeric() {
            let _ = write!(s, ",{c}_text:{c}::text");
        }
        s
    }

    /// Rows the server deletes with this one (`on delete cascade`): the
    /// child kind and the column naming the parent.
    fn cascades(self) -> &'static [(Self, &'static str)] {
        match self {
            Self::Company => &[(Self::Opportunity, "company_id")],
            Self::Entity => &[
                (Self::Account, "entity_id"),
                (Self::Holding, "entity_id"),
                (Self::Deal, "entity_id"),
                (Self::Commitment, "entity_id"),
                (Self::GovRecord, "entity_id"),
                (Self::GovDecision, "entity_id"),
                (Self::Officer, "entity_id"),
                (Self::Shareholder, "entity_id"),
                (Self::Filing, "entity_id"),
            ],
            Self::Party => &[
                (Self::Commitment, "party_id"),
                (Self::Officer, "party_id"),
                (Self::Shareholder, "party_id"),
            ],
            Self::Account => &[(Self::Movement, "account_id")],
            Self::Commitment => &[(Self::CapitalCall, "commitment_id")],
            Self::Document => &[
                (Self::DocumentVersion, "document_id"),
                (Self::DocumentLink, "document_id"),
            ],
            Self::Plan => &[(Self::PlanStep, "plan_id")],
            Self::Workflow => &[(Self::WorkflowRun, "workflow_id")],
            _ => &[],
        }
    }
}

fn kind_reads(m: &OpsMembership, kind: Kind) -> bool {
    if m.is_shut() {
        return false;
    }
    match kind {
        Kind::Member
        | Kind::Notification
        | Kind::HelmProposal
        | Kind::HelmThread
        | Kind::HelmLocal => true,
        Kind::AuditEvent => m.manages(),
        k => k.modules().iter().any(|module| m.reaches(module)),
    }
}

fn kind_writes(m: &OpsMembership, kind: Kind) -> bool {
    match kind.access() {
        Access::Write | Access::InsertOnly => kind.modules().iter().any(|module| m.writes(module)),
        Access::Own => !m.is_shut(),
        Access::ReadOnly => false,
    }
}

fn kind_deletes(m: &OpsMembership, kind: Kind) -> bool {
    match kind.access() {
        Access::Write => kind.modules().iter().any(|module| m.deletes(module)),
        Access::Own => !m.is_shut(),
        Access::InsertOnly | Access::ReadOnly => false,
    }
}

/// A stored row made ready to read into a type: nulls dropped (so a
/// default stands in) and a `numeric` the server sent as a number kept as
/// its literal text; a column read as text (`value_text`) takes its place.
fn prepared(kind: Kind, v: Value) -> Value {
    let mut v = with_numeric_text(kind, v);
    if let Value::Object(o) = &mut v {
        o.retain(|_, x| !x.is_null());
    }
    v
}

/// A row with each `numeric` as its literal text (a column read as text,
/// `value_text`, in its place), nulls kept.
fn with_numeric_text(kind: Kind, mut v: Value) -> Value {
    if let Value::Object(o) = &mut v {
        for c in kind.numeric() {
            if let Some(t) = o.remove(&format!("{c}_text")) {
                o.insert((*c).to_owned(), t);
            }
            let number = match o.get(*c) {
                Some(Value::Number(n)) => Some(n.to_string()),
                _ => None,
            };
            if let Some(text) = number {
                o.insert((*c).to_owned(), Value::String(text));
            }
        }
    }
    v
}

// ----------------------------------------------------------------- the rules

pub(crate) fn one_of(value: &str, allowed: &[&str], code: &str) -> Result<String> {
    if allowed.contains(&value) {
        Ok(value.to_owned())
    } else {
        Err(invalid(code))
    }
}

/// `value`, or `default` when it is blank, one of `allowed`.
pub(crate) fn one_of_or(
    value: &str,
    default: &str,
    allowed: &[&str],
    code: &str,
) -> Result<String> {
    let v = value.trim();
    one_of(if v.is_empty() { default } else { v }, allowed, code)
}

pub(crate) fn required(value: &str, max: usize, code: &str) -> Result<String> {
    let v = value.trim();
    if v.is_empty() {
        return Err(invalid(code));
    }
    if v.chars().count() > max {
        return Err(invalid("too_long"));
    }
    Ok(v.to_owned())
}

pub(crate) fn text(value: &str, max: usize) -> Result<String> {
    let v = value.trim();
    if v.chars().count() > max {
        return Err(invalid("too_long"));
    }
    Ok(v.to_owned())
}

pub(crate) fn day(value: Option<&str>) -> Result<Option<Date>> {
    match value.map(str::trim).filter(|v| !v.is_empty()) {
        None => Ok(None),
        Some(v) => Date::parse(
            v.get(..10).unwrap_or(v),
            format_description!("[year]-[month]-[day]"),
        )
        .map(Some)
        .map_err(|_| invalid("bad_date")),
    }
}

pub(crate) fn day_text(d: Date) -> String {
    format!("{:04}-{:02}-{:02}", d.year(), u8::from(d.month()), d.day())
}

/// A day as text, or `None` for a blank one.
pub(crate) fn day_opt(value: Option<&str>) -> Result<Option<String>> {
    Ok(day(value)?.map(day_text))
}

/// A moment (RFC 3339, or a bare day meaning its noon in UTC), as RFC 3339
/// in UTC.
pub(crate) fn instant(value: Option<&str>) -> Result<Option<String>> {
    let Some(v) = value.map(str::trim).filter(|v| !v.is_empty()) else {
        return Ok(None);
    };
    let t = match OffsetDateTime::parse(v, &Rfc3339) {
        Ok(t) => t,
        // A bare day is its noon in UTC: the same day in every zone from
        // UTC-11 to UTC+11.
        Err(_) if v.len() == 10 => day(Some(v))?
            .ok_or_else(|| invalid("bad_date"))?
            .with_hms(12, 0, 0)
            .map_err(|_| invalid("bad_date"))?
            .assume_utc(),
        Err(_) => return Err(invalid("bad_date")),
    };
    Ok(Some(
        t.to_offset(UtcOffset::UTC)
            .format(&Rfc3339)
            .map_err(|_| invalid("bad_date"))?,
    ))
}

pub(crate) fn parse_instant(value: &str) -> Option<OffsetDateTime> {
    OffsetDateTime::parse(value.trim(), &Rfc3339)
        .ok()
        .or_else(|| {
            day(Some(value))
                .ok()
                .flatten()
                .and_then(|d| d.with_hms(12, 0, 0).ok())
                .map(time::PrimitiveDateTime::assume_utc)
        })
}

pub(crate) fn today() -> Date {
    OffsetDateTime::now_utc().date()
}

/// What sign an amount may carry.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OpsSign {
    /// Zero or more (a value, a commitment).
    NonNegative,
    /// More than zero (a capital call).
    Positive,
    /// Any but zero (a movement, signed).
    NonZero,
}

/// The largest amount `numeric(20,2)` holds: 18 digits before the cents.
const MONEY_LIMIT: Decimal = Decimal::from_parts(2_808_348_672, 232_830_643, 0, false, 0);

/// A typed decimal through the platform's one grouping conversion. An
/// optional `$` may lead or trail; spaces and commas must form valid
/// thousands groups, and an ambiguous three-digit comma fraction is refused.
fn clean_number(input: &str) -> Option<Decimal> {
    let s = input.trim();
    let s = s
        .strip_prefix('$')
        .or_else(|| s.strip_suffix('$'))
        .unwrap_or(s)
        .trim();
    crate::money::parse_member_decimal(s)
}

/// Money: an exact decimal, two places at most, 18 digits before them at
/// most, of the sign allowed; on the wire with two places (`1234.50`).
/// The one path every Ops amount takes (AGENTS.md rule 6).
///
/// # Errors
/// `InvalidOps("bad_amount")` for anything else.
pub fn ops_money(value: &str, sign: OpsSign) -> Result<String> {
    let d = clean_number(value).ok_or_else(|| invalid("bad_amount"))?;
    let fits = d.scale() <= 2 && d.abs() < MONEY_LIMIT;
    let signed = match sign {
        OpsSign::NonNegative => !d.is_sign_negative() || d.is_zero(),
        OpsSign::Positive => d > Decimal::ZERO,
        OpsSign::NonZero => !d.is_zero(),
    };
    if !fits || !signed {
        return Err(invalid("bad_amount"));
    }
    Ok(crate::money::to_wire(d))
}

/// Money that may be left out.
pub(crate) fn money_opt(value: Option<&str>, sign: OpsSign) -> Result<Option<String>> {
    match value.map(str::trim).filter(|v| !v.is_empty()) {
        None => Ok(None),
        Some(v) => ops_money(v, sign).map(Some),
    }
}

/// An amount as an exact decimal (a stored one; zero for none or junk).
pub(crate) fn decimal(value: Option<&str>) -> Decimal {
    value
        .and_then(|v| crate::money::parse_decimal_exact(v.trim()))
        .unwrap_or_default()
}

/// An ISO 4217 code: three letters, upper-cased; `CAD` when blank.
///
/// # Errors
/// `InvalidOps("bad_currency")` for anything else.
pub fn ops_currency(value: &str) -> Result<String> {
    let v = value.trim().to_ascii_uppercase();
    if v.is_empty() {
        return Ok("CAD".to_owned());
    }
    if v.len() == 3 && v.chars().all(|c| c.is_ascii_uppercase()) {
        Ok(v)
    } else {
        Err(invalid("bad_currency"))
    }
}

/// A percentage, 0 to 100 with two places at most.
pub(crate) fn percent(value: Option<&str>) -> Result<Option<String>> {
    let Some(v) = value.map(str::trim).filter(|v| !v.is_empty()) else {
        return Ok(None);
    };
    let d = clean_number(v.trim_end_matches('%')).ok_or_else(|| invalid("bad_percent"))?;
    if d.scale() > 2 || (d.is_sign_negative() && !d.is_zero()) || d > Decimal::from(100) {
        return Err(invalid("bad_percent"));
    }
    Ok(Some(crate::money::to_wire(d)))
}

/// A share count: zero or more, four places at most (`numeric(20,4)`).
pub(crate) fn shares(value: &str) -> Result<String> {
    let d = clean_number(value).ok_or_else(|| invalid("bad_number"))?;
    if d.scale() > 4
        || (d.is_sign_negative() && !d.is_zero())
        || d.abs() >= MONEY_LIMIT / Decimal::from(100)
    {
        return Err(invalid("bad_number"));
    }
    let mut d = d;
    d.rescale(4);
    Ok(d.to_string())
}

/// An id the member chose (a uuid), or null.
pub(crate) fn optional_id(v: Option<&str>) -> Result<Value> {
    match v.map(str::trim).filter(|v| !v.is_empty()) {
        None => Ok(Value::Null),
        Some(id) => Ok(Value::String(
            Uuid::parse_str(id)
                .map_err(|_| invalid("not_found"))?
                .to_string(),
        )),
    }
}

/// A server's refusal, as the core names the same rule: a trigger's code
/// (SQLSTATE `P0001`, the message exactly the code) where the core says it
/// otherwise, and Postgres's own states where no trigger names one.
pub(crate) fn refusal_code(code: &str) -> String {
    match code {
        "currency_in_use" => "currency_fixed",
        "back_to_draft" | "approval_starts_pending" | "proposal_transition" => "bad_status",
        "approval_subject_fixed" | "called_follows_calls" => "immutable",
        "organization_fixed" => "bad_organization",
        // A unique index, a foreign key, a CHECK, a missing grant or a row
        // security refusal (PostgREST's 403).
        "23505" => "duplicate",
        "23503" => "not_found",
        "23514" | "22P02" | "22003" => "bad_value",
        "42501" | "not_a_member" => "not_allowed",
        other => other,
    }
    .to_owned()
}

/// Whether an immutable document version already on the server is the row
/// this device tried to file. The server owns the number and can renumber a
/// collision in its insert transaction; everything else the client sent must
/// be exact, with the canonical storage path following the server's number.
fn document_version_replay_matches(sent: &Value, server: &Value) -> bool {
    let (Some(sent), Some(server)) = (sent.as_object(), server.as_object()) else {
        return false;
    };
    let (Some(given), Some(actual)) = (
        sent.get("version_no").and_then(Value::as_i64),
        server.get("version_no").and_then(Value::as_i64),
    ) else {
        return false;
    };
    if actual < given {
        return false;
    }
    sent.iter().all(|(key, value)| {
        if key == "version_no" {
            return true;
        }
        if key == "storage_path" {
            let default_given = format!(
                "{}/{}/v{given}",
                sent.get("organization_id")
                    .and_then(Value::as_str)
                    .unwrap_or_default(),
                sent.get("document_id")
                    .and_then(Value::as_str)
                    .unwrap_or_default()
            );
            let expected = if value.as_str() == Some(default_given.as_str()) {
                let org = sent
                    .get("organization_id")
                    .and_then(Value::as_str)
                    .unwrap_or_default();
                let doc = sent
                    .get("document_id")
                    .and_then(Value::as_str)
                    .unwrap_or_default();
                json!(format!("{org}/{doc}/v{actual}"))
            } else {
                value.clone()
            };
            return server.get(key) == Some(&expected);
        }
        server.get(key) == Some(value)
    })
}

/// An online act's error, a refusal in the core's words.
fn refused_as_ops(e: CoreError) -> CoreError {
    match e {
        CoreError::Rejected(code) => invalid(&refusal_code(&code)),
        other => other,
    }
}

fn modules_ok(role: &str, modules: &[String]) -> bool {
    modules.iter().all(|m| OPS_MODULES.contains(&m.as_str()))
        && (role == "consultant") != modules.is_empty()
}

// ------------------------------------------------------------------- store

/// A queued row: its kind, id, revision, body, and whether the server
/// already holds it.
type Queued = (Kind, String, i64, Value, bool);

/// Every cascade descendant currently stored under `id`, each with its raw
/// body. The cascade graph is static and acyclic; the set is a guard rather
/// than a rule the graph relies on.
fn ops_cascade_descendants(
    tx: &rusqlite::Transaction<'_>,
    kind: Kind,
    org: &str,
    id: &str,
) -> Result<Vec<(Kind, String, Value)>> {
    let mut out = Vec::new();
    let mut seen = std::collections::BTreeSet::new();
    let mut stack = vec![(kind, id.to_owned())];
    while let Some((parent_kind, parent_id)) = stack.pop() {
        for (child_kind, column) in parent_kind.cascades() {
            let rows = {
                let mut stmt = tx.prepare(
                    "SELECT id, body FROM ops_records
                     WHERE kind = ?1 AND organization_id = ?2",
                )?;
                stmt.query_map(params![child_kind.code(), org], |r| {
                    Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                })?
                .collect::<std::result::Result<Vec<_>, _>>()?
            };
            for (child_id, body) in rows {
                let body: Value = serde_json::from_str(&body)?;
                if body.get(*column).and_then(Value::as_str) != Some(parent_id.as_str()) {
                    continue;
                }
                if seen.insert((child_kind.code(), child_id.clone())) {
                    stack.push((*child_kind, child_id.clone()));
                    out.push((*child_kind, child_id, body));
                }
            }
        }
    }
    Ok(out)
}

fn ops_mark_cascade_tx(
    tx: &rusqlite::Transaction<'_>,
    kind: Kind,
    org: &str,
    id: &str,
    hidden: bool,
) -> Result<()> {
    for (child_kind, child_id, mut body) in ops_cascade_descendants(tx, kind, org, id)? {
        if let Some(obj) = body.as_object_mut() {
            if hidden {
                obj.insert(CASCADE_DELETED.into(), Value::Bool(true));
            } else {
                obj.remove(CASCADE_DELETED);
                obj.remove(CASCADE_ADMITTED);
            }
        }
        tx.execute(
            "UPDATE ops_records SET body = ?4
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![child_kind.code(), org, child_id, body.to_string()],
        )?;
    }
    Ok(())
}

/// Marks a server-admitted cascade delete. Clean children can leave at once:
/// if the server moved one out of the cascade instead, its next read brings
/// it back. A child with unsent or refused local facts stays hidden only
/// until that read proves whether the server still holds it.
fn ops_admit_cascade_tx(
    tx: &rusqlite::Transaction<'_>,
    kind: Kind,
    org: &str,
    id: &str,
) -> Result<()> {
    for (child_kind, child_id, mut body) in ops_cascade_descendants(tx, kind, org, id)? {
        let clean = tx.query_row(
            "SELECT revision <= sent AND error IS NULL FROM ops_records
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![child_kind.code(), org, child_id],
            |r| r.get::<_, bool>(0),
        )?;
        if clean {
            tx.execute(
                "DELETE FROM ops_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![child_kind.code(), org, child_id],
            )?;
        } else {
            if let Some(obj) = body.as_object_mut() {
                obj.insert(CASCADE_ADMITTED.into(), Value::Bool(true));
            }
            tx.execute(
                "UPDATE ops_records SET body = ?4
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![child_kind.code(), org, child_id, body.to_string()],
            )?;
        }
    }
    tx.execute(
        "DELETE FROM ops_records
         WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
        params![kind.code(), org, id],
    )?;
    Ok(())
}

/// Settles cascade children whose parent delete the server admitted: a
/// child the server still holds was moved out of the cascade and is visible
/// again; one it no longer holds is gone with the cascade.
fn ops_apply_cascade_admitted_tx(
    tx: &rusqlite::Transaction<'_>,
    kind: Kind,
    org: &str,
    rows: &[Value],
) -> Result<()> {
    let stored: Vec<(String, String)> = tx
        .prepare(
            "SELECT id, body FROM ops_records
             WHERE kind = ?1 AND organization_id = ?2",
        )?
        .query_map(params![kind.code(), org], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
        })?
        .collect::<std::result::Result<_, _>>()?;
    for (id, body) in stored {
        let mut body: Value = serde_json::from_str(&body)?;
        if body.get(CASCADE_ADMITTED).and_then(Value::as_bool) != Some(true) {
            continue;
        }
        let still_on_server = rows
            .iter()
            .any(|row| row.get("id").and_then(Value::as_str) == Some(id.as_str()));
        if still_on_server {
            if let Some(obj) = body.as_object_mut() {
                obj.remove(CASCADE_DELETED);
                obj.remove(CASCADE_ADMITTED);
            }
            tx.execute(
                "UPDATE ops_records SET body = ?4
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id, body.to_string()],
            )?;
        } else {
            tx.execute(
                "DELETE FROM ops_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
            )?;
        }
    }
    Ok(())
}

/// Whether a marked activation-preview task still has its activation pending
/// or refused. Server-derived task rows are not marked: they must refresh,
/// complete and disappear exactly as the server reads them. A preview also
/// leaves once the server row for its step exists, even when the local
/// activation remains refused.
fn ops_activation_preview_kept_tx(
    tx: &rusqlite::Transaction<'_>,
    org: &str,
    task: &Value,
    server_rows: &[Value],
) -> Result<bool> {
    if task.get(ACTIVATION_PREVIEW).and_then(Value::as_bool) != Some(true)
        || task.get("source_type").and_then(Value::as_str) != Some("plan_step")
    {
        return Ok(false);
    }
    let Some(step_id) = task.get("source_id").and_then(Value::as_str) else {
        return Ok(false);
    };
    if server_rows.iter().any(|row| {
        row.get("source_type").and_then(Value::as_str) == Some("plan_step")
            && row.get("source_id").and_then(Value::as_str) == Some(step_id)
    }) {
        return Ok(false);
    }
    let step = tx
        .query_row(
            "SELECT body FROM ops_records
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![Kind::PlanStep.code(), org, step_id],
            |row| row.get::<_, String>(0),
        )
        .optional()?;
    let Some(step) = step else {
        return Ok(false);
    };
    let step: Value = serde_json::from_str(&step)?;
    let Some(plan_id) = step.get("plan_id").and_then(Value::as_str) else {
        return Ok(false);
    };
    let plan = tx
        .query_row(
            "SELECT body, revision, sent, error FROM ops_records
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![Kind::Plan.code(), org, plan_id],
            |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, Option<String>>(3)?,
                ))
            },
        )
        .optional()?;
    let Some((plan, revision, sent, error)) = plan else {
        return Ok(false);
    };
    let plan: Value = serde_json::from_str(&plan)?;
    Ok(plan.get("status").and_then(Value::as_str) == Some("active")
        && (revision > sent || error.is_some()))
}

fn ops_forget_cascade_tx(
    tx: &rusqlite::Transaction<'_>,
    kind: Kind,
    org: &str,
    id: &str,
) -> Result<()> {
    for (child_kind, child_id, _) in ops_cascade_descendants(tx, kind, org, id)? {
        tx.execute(
            "DELETE FROM ops_records
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![child_kind.code(), org, child_id],
        )?;
    }
    tx.execute(
        "DELETE FROM ops_records
         WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
        params![kind.code(), org, id],
    )?;
    Ok(())
}

/// The modules a role can reach before lifecycle state is considered. Every
/// non-consultant member reads all modules; a consultant reads only grants.
fn ops_role_module_scope(
    role: &str,
    granted_modules: &[String],
) -> std::collections::BTreeSet<String> {
    if role == "consultant" {
        granted_modules
            .iter()
            .filter(|module| OPS_MODULES.contains(&module.as_str()))
            .cloned()
            .collect()
    } else {
        OPS_MODULES
            .iter()
            .map(|module| (*module).to_owned())
            .collect()
    }
}

/// Erases rows the membership's current module scope does not reach. This is
/// unconditional on every membership replacement so a device upgraded after a
/// narrower scope was cached still self-corrects, including queued writes.
fn ops_erase_unreachable_module_rows_tx(
    tx: &rusqlite::Transaction<'_>,
    membership: &OpsMembership,
) -> Result<()> {
    for kind in Kind::ALL {
        if !kind.modules().is_empty()
            && !kind
                .modules()
                .iter()
                .any(|module| membership.reaches(module))
        {
            tx.execute(
                "DELETE FROM ops_records
                 WHERE organization_id = ?1 AND kind = ?2",
                params![membership.organization_id, kind.code()],
            )?;
        }
    }
    Ok(())
}

/// Whether an Ops assistant proposal or undo record can no longer be shown
/// under the membership's current module scope. Non-Ops actions belong to
/// another product's assistant and are not this cache policy's evidence.
/// Unknown Ops actions fail closed: without a module mapping, keeping them
/// could disclose the narrowed data they quote.
fn ops_agent_evidence_unreachable(action: &str, membership: &OpsMembership) -> bool {
    match action {
        crate::ops_work::OPS_MOVE_DUE | crate::ops_work::OPS_DECIDE_APPROVAL => {
            !membership.reaches("work")
        }
        action if action.starts_with("ops.") => true,
        _ => false,
    }
}

/// Drops only the org-scoped assistant evidence whose source module is no
/// longer reachable. Work evidence survives a finance or governance narrowing
/// when Work remains granted, preserving undo for a change the member may
/// still edit.
fn ops_erase_unreachable_agent_evidence_tx(
    tx: &rusqlite::Transaction<'_>,
    membership: &OpsMembership,
) -> Result<()> {
    let rows = tx
        .prepare("SELECT id, action FROM agent_proposals WHERE organization_id = ?1")?
        .query_map(params![membership.organization_id], |row| {
            Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
        })?
        .collect::<std::result::Result<Vec<_>, _>>()?;
    for (id, action) in rows {
        if ops_agent_evidence_unreachable(&action, membership) {
            tx.execute("DELETE FROM agent_proposals WHERE id = ?1", params![id])?;
        }
    }
    Ok(())
}

/// Whether cached Helm evidence may remain under the membership's current
/// module scope. Missing or null provenance is legacy unknown evidence: it may
/// quote any module, so only the whole module set reaches it.
fn ops_helm_provenance_visible(provenance: Option<&Value>, membership: &OpsMembership) -> bool {
    match provenance {
        None | Some(Value::Null) => OPS_MODULES.iter().all(|module| membership.reaches(module)),
        Some(Value::Array(modules)) => modules.iter().all(|module| {
            module
                .as_str()
                .is_some_and(|module| membership.reaches(module))
        }),
        Some(_) => false,
    }
}

/// Applies row security's provenance boundary to the server transcript copy
/// already inside the encrypted cache. A thread the server would hide leaves
/// whole; inside a visible thread, only the turns whose provenance remains
/// reachable stay. This runs on every membership replacement because offline
/// scope evidence can change while no transcript sync is possible.
fn ops_filter_helm_transcripts_tx(
    tx: &rusqlite::Transaction<'_>,
    membership: &OpsMembership,
) -> Result<()> {
    let rows = tx
        .prepare(
            "SELECT id, body FROM ops_records
             WHERE organization_id = ?1 AND kind = 'helm_thread'",
        )?
        .query_map(params![membership.organization_id], |row| {
            Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
        })?
        .collect::<std::result::Result<Vec<_>, _>>()?;
    for (id, raw) in rows {
        let mut body: Value = if let Ok(body) = serde_json::from_str(&raw) {
            body
        } else {
            tx.execute(
                "DELETE FROM ops_records WHERE kind = 'helm_thread' AND id = ?1",
                params![id],
            )?;
            continue;
        };
        if !ops_helm_provenance_visible(body.get("source_modules"), membership) {
            tx.execute(
                "DELETE FROM ops_records WHERE kind = 'helm_thread' AND id = ?1",
                params![id],
            )?;
            continue;
        }
        let filtered = body
            .get("messages")
            .and_then(Value::as_array)
            .map(|messages| {
                let filtered = messages
                    .iter()
                    .filter(|message| {
                        ops_helm_provenance_visible(message.get("source_modules"), membership)
                    })
                    .cloned()
                    .collect::<Vec<_>>();
                (filtered, messages.len())
            });
        if let Some((filtered, before)) = filtered
            && filtered.len() != before
        {
            body["messages"] = Value::Array(filtered);
            tx.execute(
                "UPDATE ops_records SET body = ?3
                 WHERE kind = 'helm_thread' AND organization_id = ?2 AND id = ?1",
                params![id, membership.organization_id, body.to_string()],
            )?;
        }
    }
    Ok(())
}

fn ops_previous_module_scopes_tx(
    tx: &rusqlite::Transaction<'_>,
) -> Result<std::collections::BTreeMap<String, std::collections::BTreeSet<String>>> {
    Ok(tx
        .prepare("SELECT organization_id, role, granted_modules FROM ops_memberships")?
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
            ))
        })?
        .collect::<std::result::Result<Vec<_>, _>>()?
        .into_iter()
        .map(|(org, role, grants)| {
            let scope = serde_json::from_str::<Vec<String>>(&grants).map_or_else(
                |_| {
                    OPS_MODULES
                        .iter()
                        .map(|module| (*module).to_owned())
                        .collect()
                },
                |grants| ops_role_module_scope(&role, &grants),
            );
            (org, scope)
        })
        .collect())
}

/// Applies the current membership's cache hygiene. Module rows are enforced
/// every time. Unscoped server assistant evidence is dropped whenever the
/// observed scope narrowed or the current scope is already partial: a device
/// upgrading after the narrowing cannot rely on having observed the transition,
/// and server-side redaction cannot erase copies already written here. The
/// server can provide still-visible evidence again if access widens.
fn ops_apply_member_scope_cache_policy_tx(
    tx: &rusqlite::Transaction<'_>,
    membership: &OpsMembership,
    previous_scope: Option<&std::collections::BTreeSet<String>>,
) -> Result<()> {
    ops_erase_unreachable_module_rows_tx(tx, membership)?;
    ops_filter_helm_transcripts_tx(tx, membership)?;
    if !membership.manages() {
        // The audit trail is owner/admin evidence rather than module data;
        // like membership revocation, a demotion must not leave it readable
        // in the encrypted cache merely because the organization remains.
        tx.execute(
            "DELETE FROM ops_records
             WHERE organization_id = ?1 AND kind = 'audit_event'",
            params![membership.organization_id],
        )?;
    }
    let current = ops_role_module_scope(&membership.role, &membership.granted_modules);
    let narrowed = previous_scope
        .is_some_and(|previous| previous.iter().any(|module| !current.contains(module)));
    let partial = OPS_MODULES.iter().any(|module| !current.contains(*module));
    if narrowed || partial {
        ops_erase_unreachable_agent_evidence_tx(tx, membership)?;
    }
    Ok(())
}

/// Erases every server-scoped row and assistant proposal for an organization
/// whose access is closed or expired. A device/own Helm conversation is the
/// member's own local conversation and is not organization server evidence.
fn ops_erase_shut_organization_tx(tx: &rusqlite::Transaction<'_>, org: &str) -> Result<()> {
    tx.execute(
        "DELETE FROM ops_records
         WHERE organization_id = ?1 AND kind <> 'helm_local'",
        params![org],
    )?;
    tx.execute(
        "DELETE FROM agent_proposals WHERE organization_id = ?1",
        params![org],
    )?;
    Ok(())
}

impl Store {
    fn ops_replace_memberships(&self, memberships: &[OpsMembership]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        let previous_scopes = ops_previous_module_scopes_tx(&tx)?;
        tx.execute("DELETE FROM ops_memberships", [])?;
        for m in memberships {
            tx.execute(
                "INSERT INTO ops_memberships
                   (organization_id, name, role, granted_modules, access_expires_at, expired)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    m.organization_id,
                    m.name,
                    m.role,
                    serde_json::to_string(&m.granted_modules)?,
                    m.access_expires_at,
                    m.expired
                ],
            )?;
        }
        // An organization no longer theirs leaves the device with its records.
        let kept = serde_json::to_string(
            &memberships
                .iter()
                .map(|m| m.organization_id.as_str())
                .collect::<Vec<_>>(),
        )?;
        tx.execute(
            "DELETE FROM ops_records
             WHERE organization_id NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        tx.execute(
            "DELETE FROM meta WHERE key LIKE 'ops_org:%'
             AND substr(key, 9) NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        tx.execute(
            "DELETE FROM agent_proposals
             WHERE organization_id IS NOT NULL
               AND organization_id NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        for m in memberships {
            if m.is_shut() {
                ops_erase_shut_organization_tx(&tx, &m.organization_id)?;
            } else {
                ops_apply_member_scope_cache_policy_tx(
                    &tx,
                    m,
                    previous_scopes.get(&m.organization_id),
                )?;
            }
            let extra = json!({
                "member_id": m.member_id, "legal_name": m.legal_name,
                "country": m.country, "default_locale": m.default_locale,
                "closing": m.closing, "purge_after": m.purge_after,
            });
            tx.execute(
                "INSERT INTO meta (key, value) VALUES (?1, ?2)
                 ON CONFLICT (key) DO UPDATE SET value = excluded.value",
                params![
                    format!("{ORG_META}{}", m.organization_id),
                    extra.to_string()
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Whether the server already holds a stored row.
    fn ops_on_server(&self, kind: Kind, id: &str) -> Result<bool> {
        Ok(self
            .conn
            .query_row(
                "SELECT on_server FROM ops_records WHERE kind = ?1 AND id = ?2",
                params![kind.code(), id],
                |r| r.get::<_, bool>(0),
            )
            .optional()?
            .unwrap_or(false))
    }

    fn ops_memberships(&self) -> Result<Vec<OpsMembership>> {
        let rows: Vec<(String, String, String, String, Option<String>, bool)> = self
            .conn
            .prepare(
                "SELECT organization_id, name, role, granted_modules, access_expires_at, expired
                 FROM ops_memberships ORDER BY name, organization_id",
            )?
            .query_map([], |r| {
                Ok((
                    r.get(0)?,
                    r.get(1)?,
                    r.get(2)?,
                    r.get(3)?,
                    r.get(4)?,
                    r.get(5)?,
                ))
            })?
            .collect::<std::result::Result<_, _>>()?;
        rows.into_iter()
            .map(
                |(organization_id, name, role, modules, access_expires_at, expired)| {
                    let extra: Value = self
                        .meta_get(&format!("{ORG_META}{organization_id}"))?
                        .and_then(|v| serde_json::from_str(&v).ok())
                        .unwrap_or_default();
                    let field = |k: &str| extra[k].as_str().unwrap_or_default().to_owned();
                    Ok(OpsMembership {
                        member_id: field("member_id"),
                        legal_name: field("legal_name"),
                        country: field("country"),
                        default_locale: field("default_locale"),
                        organization_id,
                        name,
                        role,
                        granted_modules: serde_json::from_str(&modules)?,
                        access_expires_at,
                        expired,
                        closing: extra["closing"].as_bool() == Some(true),
                        purge_after: extra["purge_after"].as_str().map(str::to_owned),
                    })
                },
            )
            .collect()
    }

    fn ops_put(&self, kind: Kind, org: &str, id: &str, body: &Value) -> Result<()> {
        let mut body = body.clone();
        if let Some(obj) = body.as_object_mut() {
            // A deliberate write is a new mutation, not a continuation of an
            // older conflict or its resolution evidence.
            obj.remove(SERVER_BODY);
            obj.remove(CONFLICT_DELETE);
        }
        self.conn.execute(
            "INSERT INTO ops_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 1, 0, NULL)
             ON CONFLICT (kind, id) DO UPDATE SET
               body = excluded.body, revision = ops_records.revision + 1, error = NULL",
            params![kind.code(), id, org, body.to_string()],
        )?;
        Ok(())
    }

    /// Queues a delete and hides its cascade descendants in one local
    /// transaction. The children are not forgotten until the server admits
    /// the delete, so their unsent changes survive a conflict.
    fn ops_put_delete(&self, kind: Kind, org: &str, id: &str, body: &Value) -> Result<()> {
        let mut body = body.clone();
        if let Some(obj) = body.as_object_mut() {
            obj.remove(SERVER_BODY);
            obj.remove(CONFLICT_DELETE);
        }
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "INSERT INTO ops_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 1, 0, NULL)
             ON CONFLICT (kind, id) DO UPDATE SET
               body = excluded.body, revision = ops_records.revision + 1, error = NULL",
            params![kind.code(), id, org, body.to_string()],
        )?;
        ops_mark_cascade_tx(&tx, kind, org, id, true)?;
        tx.commit()?;
        Ok(())
    }

    /// Queues a write that abandons a conflicted delete, restoring its
    /// cascade descendants in the same local transaction.
    fn ops_put_unhiding_cascade(
        &self,
        kind: Kind,
        org: &str,
        id: &str,
        body: &Value,
    ) -> Result<()> {
        let mut body = body.clone();
        if let Some(obj) = body.as_object_mut() {
            obj.remove(SERVER_BODY);
            obj.remove(CONFLICT_DELETE);
        }
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "INSERT INTO ops_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 1, 0, NULL)
             ON CONFLICT (kind, id) DO UPDATE SET
               body = excluded.body, revision = ops_records.revision + 1, error = NULL",
            params![kind.code(), id, org, body.to_string()],
        )?;
        ops_mark_cascade_tx(&tx, kind, org, id, false)?;
        tx.commit()?;
        Ok(())
    }

    /// Keeps a row that is never sent (revision 0): Helm's conversations,
    /// and a proposal's status as Helm last settled it.
    pub(crate) fn ops_put_quiet(
        &self,
        kind: Kind,
        org: &str,
        id: &str,
        body: &Value,
    ) -> Result<()> {
        self.conn.execute(
            "INSERT INTO ops_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 0, 0, NULL)
             ON CONFLICT (kind, id) DO UPDATE SET body = excluded.body",
            params![kind.code(), id, org, body.to_string()],
        )?;
        Ok(())
    }

    pub(crate) fn ops_record(&self, kind: Kind, org: &str, id: &str) -> Result<Option<Value>> {
        self.conn
            .query_row(
                "SELECT body FROM ops_records WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
                |r| r.get::<_, String>(0),
            )
            .optional()?
            .map(|b| serde_json::from_str(&b).map_err(Into::into))
            .transpose()
    }

    pub(crate) fn ops_records(&self, kind: Kind, org: &str) -> Result<Vec<(Value, OpsSyncState)>> {
        self.conn
            .prepare(
                "SELECT body, revision > sent AND error IS NULL, error FROM ops_records
                 WHERE kind = ?1 AND organization_id = ?2 ORDER BY rowid",
            )?
            .query_map(params![kind.code(), org], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    OpsSyncState {
                        pending: r.get(1)?,
                        error: r.get(2)?,
                    },
                ))
            })?
            .map(|row| {
                let (body, state) = row?;
                Ok((serde_json::from_str(&body)?, state))
            })
            .collect()
    }

    /// What waits to be sent for `org`: kind, id, revision, body, and
    /// whether the server already holds the row.
    fn ops_queued(&self, org: &str) -> Result<Vec<Queued>> {
        let rows: Vec<(String, String, i64, String, bool)> = self
            .conn
            .prepare(
                "SELECT kind, id, revision, body, on_server FROM ops_records
                 WHERE organization_id = ?1 AND revision > sent AND error IS NULL
                 ORDER BY rowid",
            )?
            .query_map(params![org], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?))
            })?
            .collect::<std::result::Result<_, _>>()?;
        let mut out: Vec<Queued> = rows
            .into_iter()
            .filter_map(|(kind, id, rev, body, on_server)| {
                let kind = Kind::from_code(&kind)?;
                Some(
                    serde_json::from_str(&body)
                        .map(|b: Value| (kind, id, rev, b, on_server))
                        .map_err(Into::into),
                )
            })
            .filter(|row| {
                row.as_ref()
                    .map_or(true, |(_, _, _, body, _)| !cascade_deleted(body))
            })
            .collect::<Result<_>>()?;
        // Parents before children; within a kind, in the order made.
        out.sort_by_key(|(kind, ..)| Kind::ALL.iter().position(|k| k == kind));
        Ok(out)
    }

    pub(crate) fn ops_forget(&self, kind: Kind, id: &str) -> Result<()> {
        self.conn.execute(
            "DELETE FROM ops_records WHERE kind = ?1 AND id = ?2",
            params![kind.code(), id],
        )?;
        Ok(())
    }

    /// Marks a row the server has deleted, with cascade descendants decided
    /// by the server read that follows admission.
    pub(crate) fn ops_admit_cascade(&self, kind: Kind, org: &str, id: &str) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        ops_admit_cascade_tx(&tx, kind, org, id)?;
        tx.commit()?;
        Ok(())
    }

    /// Forgets a row the server has deleted, with the descendants its
    /// database cascade removed in the same admission.
    pub(crate) fn ops_forget_cascade(&self, kind: Kind, org: &str, id: &str) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        ops_forget_cascade_tx(&tx, kind, org, id)?;
        tx.commit()?;
        Ok(())
    }

    /// Erases a shut organization even when its membership was already cached
    /// before this enforcement version; a fresh membership replacement normally
    /// performs the same deletion atomically.
    fn ops_erase_shut_organization(&self, org: &str) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        ops_erase_shut_organization_tx(&tx, org)?;
        tx.commit()?;
        Ok(())
    }

    fn ops_sent(
        &self,
        kind: Kind,
        id: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        if error.is_none() && server_revision.is_some() {
            let current = tx
                .query_row(
                    "SELECT body, revision FROM ops_records WHERE kind = ?1 AND id = ?2",
                    params![kind.code(), id],
                    |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)),
                )
                .optional()?;
            if let Some((body, current_revision)) = current {
                let mut body: Value = serde_json::from_str(&body)?;
                // The admitted revision remains the base for a newer local
                // revision too: that newer edit was made on top of the facts
                // this write carried. Keep its own operation id; only the
                // revision whose response just arrived is finished.
                body["sync_revision"] = json!(server_revision);
                if let Some(obj) = body.as_object_mut() {
                    obj.remove(OPS_MAIN_REVISION);
                    obj.remove(SERVER_BODY);
                    obj.remove(CONFLICT_DELETE);
                    if current_revision == revision {
                        obj.remove(OPS_OP_ID);
                    }
                }
                tx.execute(
                    "UPDATE ops_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
                    params![kind.code(), id, body.to_string()],
                )?;
            }
        }
        if let Some(code) = error {
            let current = tx
                .query_row(
                    "SELECT body, organization_id FROM ops_records WHERE kind = ?1 AND id = ?2",
                    params![kind.code(), id],
                    |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)),
                )
                .optional()?;
            if let Some((body, org)) = current {
                let mut restored: Value = serde_json::from_str(&body)?;
                let conflicted = matches!(code, "sync_conflict" | "key_conflict");
                let was_delete = is_deleted(&restored);
                let mut changed = false;
                if was_delete {
                    if let Some(obj) = restored.as_object_mut() {
                        obj.remove(DELETED);
                        if conflicted {
                            obj.insert(CONFLICT_DELETE.into(), Value::Bool(true));
                        } else {
                            obj.remove(CONFLICT_DELETE);
                            obj.remove(SERVER_BODY);
                        }
                        changed = true;
                    }
                } else if !conflicted && let Some(obj) = restored.as_object_mut() {
                    let had_evidence = obj.remove(SERVER_BODY).is_some();
                    let had_delete = obj.remove(CONFLICT_DELETE).is_some();
                    changed = had_evidence || had_delete;
                }
                if changed {
                    tx.execute(
                        "UPDATE ops_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
                        params![kind.code(), id, restored.to_string()],
                    )?;
                }
                if was_delete && !conflicted {
                    ops_mark_cascade_tx(&tx, kind, &org, id, false)?;
                }
            }
        }
        tx.execute(
            "UPDATE ops_records SET sent = max(sent, ?3), error = ?4,
               on_server = on_server OR ?4 IS NULL
             WHERE kind = ?1 AND id = ?2",
            params![kind.code(), id, revision, error],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Records that the first compare-write phase is on the server without
    /// marking the mutation sent: its deferred phase is still outstanding.
    /// The revision is kept even when the member has already edited or
    /// deleted the row again, because that newer mutation was made on top of
    /// the facts the first phase carried.
    fn ops_note_server_revision(
        &self,
        kind: Kind,
        id: &str,
        revision: i64,
        server_revision: i64,
    ) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        let current = tx
            .query_row(
                "SELECT body, revision FROM ops_records WHERE kind = ?1 AND id = ?2",
                params![kind.code(), id],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)),
            )
            .optional()?;
        if let Some((body, current_revision)) = current {
            let mut body: Value = serde_json::from_str(&body)?;
            body["sync_revision"] = json!(server_revision);
            if current_revision == revision {
                body[OPS_MAIN_REVISION] = json!(server_revision);
            }
            tx.execute(
                "UPDATE ops_records SET body = ?3, on_server = 1 WHERE kind = ?1 AND id = ?2",
                params![kind.code(), id, body.to_string()],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Records one fact in the queued mutation only while it is still the
    /// same local revision, so a retry after a lost response is exact.
    fn ops_record_mutation_fact(
        &self,
        kind: Kind,
        id: &str,
        revision: i64,
        key: &str,
        value: Value,
    ) -> Result<()> {
        let current = self
            .conn
            .query_row(
                "SELECT body, revision FROM ops_records WHERE kind = ?1 AND id = ?2",
                params![kind.code(), id],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)),
            )
            .optional()?;
        if let Some((body, current_revision)) = current
            && current_revision == revision
        {
            let mut body: Value = serde_json::from_str(&body)?;
            body[key] = value;
            self.conn.execute(
                "UPDATE ops_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
                params![kind.code(), id, body.to_string()],
            )?;
        }
        Ok(())
    }

    /// Puts one just-attempted revision back on the outbox. An unacknowledged
    /// write is retried through its exact receipt; when its first phase is
    /// durably marked admitted, the retry resumes only the deferred phase.
    fn ops_requeue(&self, kind: Kind, id: &str, revision: i64) -> Result<()> {
        self.conn.execute(
            "UPDATE ops_records SET sent = max(0, ?3 - 1), error = NULL
             WHERE kind = ?1 AND id = ?2",
            params![kind.code(), id, revision],
        )?;
        Ok(())
    }

    fn ops_refused(&self, kind: Kind, id: &str, error: &str) -> Result<()> {
        self.conn.execute(
            "UPDATE ops_records SET error = ?3 WHERE kind = ?1 AND id = ?2",
            params![kind.code(), id, error],
        )?;
        Ok(())
    }

    /// Replaces `org`'s rows of `kind` with the server's, keeping every row
    /// still held here (queued or refused) and noting that the server holds
    /// it.
    pub(crate) fn ops_apply(&self, kind: Kind, org: &str, rows: &[Value]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        ops_apply_cascade_admitted_tx(&tx, kind, org, rows)?;
        let removable: Vec<(String, String)> = tx
            .prepare(
                "SELECT id, body FROM ops_records
                 WHERE kind = ?1 AND organization_id = ?2
                   AND revision <= sent AND error IS NULL",
            )?
            .query_map(params![kind.code(), org], |r| {
                Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
            })?
            .collect::<std::result::Result<_, _>>()?;
        for (id, body) in removable {
            let body: Value = serde_json::from_str(&body)?;
            let still_on_server = rows
                .iter()
                .any(|row| row.get("id").and_then(Value::as_str) == Some(id.as_str()));
            if cascade_deleted(&body) && still_on_server {
                continue;
            }
            if kind == Kind::Task && ops_activation_preview_kept_tx(&tx, org, &body, rows)? {
                continue;
            }
            tx.execute(
                "DELETE FROM ops_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
            )?;
        }
        let conflicted: Vec<(String, String)> = tx
            .prepare(
                "SELECT id, body FROM ops_records
                 WHERE kind = ?1 AND organization_id = ?2
                   AND error IN ('sync_conflict', 'key_conflict')",
            )?
            .query_map(params![kind.code(), org], |r| {
                Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
            })?
            .collect::<std::result::Result<_, _>>()?;
        for (id, body) in conflicted {
            let mut local: Value = serde_json::from_str(&body)?;
            let server = rows
                .iter()
                .find(|row| row.get("id").and_then(Value::as_str) == Some(id.as_str()))
                .map_or(Value::Null, |row| prepared(kind, row.clone()));
            if let Some(obj) = local.as_object_mut() {
                obj.insert(SERVER_BODY.into(), server);
            }
            tx.execute(
                "UPDATE ops_records SET body = ?4
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id, local.to_string()],
            )?;
        }
        for row in rows {
            let Some(id) = row.get("id").and_then(Value::as_str) else {
                continue;
            };
            tx.execute(
                "INSERT INTO ops_records
                   (kind, id, organization_id, body, revision, sent, error, on_server)
                 VALUES (?1, ?2, ?3, ?4, 0, 0, NULL, 1)
                 ON CONFLICT (kind, id) DO UPDATE SET on_server = 1",
                params![
                    kind.code(),
                    id,
                    org,
                    prepared(kind, row.clone()).to_string()
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Replaces one conflicted local row with the authoritative copy read
    /// beside it, or removes it when the server no longer has it. Cascade
    /// descendants hidden for a conflicted delete come back with the parent;
    /// accepting the server's deletion removes them too.
    pub(crate) fn ops_use_server_row(&self, kind: Kind, org: &str, id: &str) -> Result<bool> {
        let tx = self.conn.unchecked_transaction()?;
        let current = tx
            .query_row(
                "SELECT body, error FROM ops_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, Option<String>>(1)?)),
            )
            .optional()?;
        let Some((body, error)) = current else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) {
            return Ok(false);
        }
        let body: Value = serde_json::from_str(&body)?;
        let Some(server) = body.get(SERVER_BODY) else {
            return Ok(false);
        };
        if server.is_object() {
            tx.execute(
                "UPDATE ops_records
                 SET body = ?4, revision = 0, sent = 0, error = NULL, on_server = 1
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id, server.to_string()],
            )?;
            ops_mark_cascade_tx(&tx, kind, org, id, false)?;
        } else {
            ops_admit_cascade_tx(&tx, kind, org, id)?;
        }
        tx.commit()?;
        Ok(true)
    }

    /// Requeues the conflicted local mutation as a new deliberate mutation on
    /// top of the authoritative revision last read. A conflicted delete stays
    /// a delete; a conflicted write stays a write. Any deferred phase is run
    /// again as part of the new mutation.
    pub(crate) fn ops_keep_local_row(&self, kind: Kind, org: &str, id: &str) -> Result<bool> {
        let tx = self.conn.unchecked_transaction()?;
        let current = tx
            .query_row(
                "SELECT body, revision, error FROM ops_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<String>>(2)?,
                    ))
                },
            )
            .optional()?;
        let Some((body, revision, error)) = current else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) {
            return Ok(false);
        }
        let mut body: Value = serde_json::from_str(&body)?;
        let Some(server) = body.get(SERVER_BODY).cloned() else {
            return Ok(false);
        };
        let was_delete = body.get(CONFLICT_DELETE).and_then(Value::as_bool) == Some(true);
        if server.is_null() && was_delete {
            // The server already reached the same end state: the row is gone.
            // Keeping this device's deletion therefore resolves rather than
            // retrying a delete that can never compare-write again.
            ops_admit_cascade_tx(&tx, kind, org, id)?;
            tx.commit()?;
            return Ok(true);
        }
        let reinsert = server.is_null();
        if let Some(obj) = body.as_object_mut() {
            let base = server.get("sync_revision").and_then(Value::as_i64);
            if let Some(base) = base {
                obj.insert("sync_revision".into(), json!(base));
            } else {
                obj.remove("sync_revision");
            }
            obj.remove(CONFLICT_DELETE);
            if was_delete {
                obj.insert(DELETED.into(), Value::Bool(true));
            }
            obj.remove(SERVER_BODY);
            obj.remove(OPS_MAIN_REVISION);
            obj.insert(OPS_OP_ID.into(), json!(Uuid::new_v4().to_string()));
        }
        tx.execute(
            "UPDATE ops_records SET body = ?4, revision = ?5, error = NULL,
               on_server = CASE WHEN ?6 THEN 0 ELSE 1 END
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![
                kind.code(),
                org,
                id,
                body.to_string(),
                revision + 1,
                reinsert
            ],
        )?;
        tx.commit()?;
        Ok(true)
    }
}

// -------------------------------------------------------------------- core

/// Ops's product implementation context (ADR-0031). It borrows the shared
/// core but exposes only shared store/account/session/model services and
/// Ops's remote; it never dereferences to the whole crate-private core.
pub(crate) struct OpsCoreRef<'a> {
    core: &'a Core,
    pub(crate) remote: &'a dyn crate::remote::Remote,
}

impl<'a> OpsCoreRef<'a> {
    pub(crate) fn new(core: &'a Core) -> Self {
        Self {
            core,
            remote: &*core.remote,
        }
    }

    pub(crate) fn db(&self) -> std::sync::MutexGuard<'_, Store> {
        self.core.db()
    }

    pub(crate) fn fresh_session(&self) -> Result<Session> {
        self.core.fresh_session()
    }

    pub(crate) fn erasure_operation_id(&self) -> Result<String> {
        self.core.erasure_operation_id()
    }

    pub(crate) fn erasure_call<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        self.core.erasure_call(call)
    }

    pub(crate) fn renew(&self, session: &Session) -> Result<Session> {
        self.core.renew(session)
    }

    pub(crate) fn sign_out(&self) -> Result<()> {
        self.core.sign_out()
    }

    pub(crate) fn brain_of(&self, slot: &crate::brain::BrainSlot) -> Result<String> {
        self.core.brain_of(slot)
    }

    pub(crate) fn set_brain_of(&self, slot: &crate::brain::BrainSlot, brain: &str) -> Result<()> {
        self.core.set_brain_of(slot, brain)
    }

    pub(crate) fn own_model_of(
        &self,
        slot: &crate::brain::BrainSlot,
    ) -> Result<Option<crate::brain::KeptModel>> {
        self.core.own_model_of(slot)
    }

    pub(crate) fn set_own_model_of(
        &self,
        slot: &crate::brain::BrainSlot,
        url: &str,
        model: &str,
        key: Option<String>,
        blank: impl FnOnce() -> CoreError,
    ) -> Result<()> {
        self.core.set_own_model_of(slot, url, model, key, blank)
    }

    pub(crate) fn clear_own_model_of(&self, slot: &crate::brain::BrainSlot) -> Result<()> {
        self.core.clear_own_model_of(slot)
    }

    pub(crate) fn agent_store_org_ceiling(&self, org: &str, value: &Value) -> Result<()> {
        self.core.agent_store_org_ceiling(org, value)
    }

    pub(crate) fn agent_stored_org_ceiling(
        &self,
        org: &str,
    ) -> Result<Vec<crate::agent::AgentCap>> {
        self.core.agent_stored_org_ceiling(org)
    }

    pub(crate) fn agent_withdraw_capped(&self, caps: &[crate::agent::AgentCap]) -> Result<()> {
        self.core.agent_withdraw_capped(caps)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // product-context seam
impl Core {
    pub(crate) fn ops(&self) -> OpsCoreRef<'_> {
        OpsCoreRef::new(self)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl OpsCoreRef<'_> {
    pub(crate) fn ops_product(&self) -> Result<()> {
        if self.remote.domain() == "ops" {
            Ok(())
        } else {
            Err(invalid("not_ops"))
        }
    }

    /// One online call, renewing the session once if it had lapsed.
    pub(crate) fn ops_call<T>(
        &self,
        session: &mut Session,
        call: impl Fn(&str) -> Result<T>,
    ) -> Result<T> {
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                call(&session.access_token)
            }
            other => other,
        }
    }

    /// An RPC whose answer is `{…}` or `{error}`: the error as
    /// `InvalidOps(code)`.
    fn ops_rpc(&self, name: &str, args: &Value) -> Result<Value> {
        let mut session = self.fresh_session()?;
        self.ops_rpc_in(&mut session, name, args)
    }

    pub(crate) fn ops_rpc_in(
        &self,
        session: &mut Session,
        name: &str,
        args: &Value,
    ) -> Result<Value> {
        let out = self
            .ops_call(session, |t| self.remote.rpc(t, name, args))
            .map_err(refused_as_ops)?;
        match out.get("error").and_then(Value::as_str) {
            Some(code) => Err(invalid(&refusal_code(code))),
            None => Ok(out),
        }
    }

    /// The organizations this member belongs to, as last read (offline);
    /// an expired one included, flagged.
    ///
    /// # Errors
    /// `InvalidOps("not_ops")` outside Ops; a store failure.
    pub(crate) fn ops_memberships(&self) -> Result<Vec<OpsMembership>> {
        self.ops_product()?;
        self.db().ops_memberships()
    }

    /// The organization the member works in: the one chosen, else the first.
    ///
    /// # Errors
    /// As [`Core::ops_memberships`].
    pub(crate) fn ops_active_membership(&self) -> Result<Option<OpsMembership>> {
        let all = self.ops_memberships()?;
        let chosen = self.db().meta_get(ACTIVE_ORG)?;
        Ok(chosen
            .and_then(|id| all.iter().find(|m| m.organization_id == id).cloned())
            .or_else(|| all.into_iter().next()))
    }

    /// Works in another of the member's organizations.
    ///
    /// # Errors
    /// `InvalidOps("not_a_member")` for an organization not theirs.
    pub(crate) fn set_ops_active_organization(&self, organization_id: &str) -> Result<()> {
        if !self
            .ops_memberships()?
            .iter()
            .any(|m| m.organization_id == organization_id)
        {
            return Err(invalid("not_a_member"));
        }
        self.db().meta_set(ACTIVE_ORG, Some(organization_id))
    }

    pub(crate) fn ops_active(&self) -> Result<OpsMembership> {
        self.ops_active_membership()?
            .ok_or_else(|| invalid("no_organization"))
    }

    /// The door (online): claims any invitation waiting for this email,
    /// then reads the member's organizations and each one's team.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`; `InvalidOps("not_ops")`.
    pub(crate) fn ops_door(&self) -> Result<OpsDoor> {
        self.ops_product()?;
        let mut session = self.fresh_session()?;
        self.ops_read_memberships(&mut session)
    }

    fn ops_read_memberships(&self, session: &mut Session) -> Result<OpsDoor> {
        // A refused claim still lets the door read.
        let _ = self.ops_call(session, |t| {
            self.remote
                .rpc(t, "ops_claim_invitations", &json!({}))
                .map(|_| ())
        });
        let rows = self.ops_call(session, |t| {
            self.remote.rpc(t, "ops_memberships", &json!({}))
        })?;
        let Some(rows) = rows.as_array() else {
            return Err(CoreError::Server("bad_response".into()));
        };
        let mut memberships = Vec::new();
        for r in rows {
            let required = |key: &str| {
                r.get(key)
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))
            };
            let Some(modules) = r.get("granted_modules").and_then(Value::as_array) else {
                return Err(CoreError::Server("bad_response".into()));
            };
            let mut granted_modules = Vec::new();
            for module in modules {
                let Some(module) = module.as_str() else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                granted_modules.push(module.to_owned());
            }
            let flag = |key: &str| match r.get(key) {
                Some(Value::Bool(value)) => Ok(*value),
                _ => Err(CoreError::Server("bad_response".into())),
            };
            for key in ["access_expires_at", "purge_after"] {
                if !matches!(r.get(key), Some(Value::Null | Value::String(_))) {
                    return Err(CoreError::Server("bad_response".into()));
                }
            }
            if !matches!(r.get("agent_ceiling"), Some(Value::Object(_))) {
                return Err(CoreError::Server("bad_response".into()));
            }
            memberships.push(OpsMembership {
                organization_id: required("organization_id")?.to_owned(),
                member_id: required("member_id")?.to_owned(),
                name: required("name")?.to_owned(),
                legal_name: required("legal_name")?.to_owned(),
                country: required("country")?.to_owned(),
                default_locale: required("default_locale")?.to_owned(),
                role: required("role")?.to_owned(),
                granted_modules,
                access_expires_at: r
                    .get("access_expires_at")
                    .and_then(Value::as_str)
                    .map(str::to_owned),
                expired: flag("expired")?,
                closing: flag("closing")?,
                purge_after: r
                    .get("purge_after")
                    .and_then(Value::as_str)
                    .map(str::to_owned),
            });
        }
        for row in rows {
            if let Some(org) = row.get("organization_id").and_then(Value::as_str) {
                self.agent_store_org_ceiling(org, &row["agent_ceiling"])?;
            }
        }
        self.db().ops_replace_memberships(&memberships)?;
        for m in &memberships {
            self.ops_read_team(session, m)?;
        }
        Ok(if memberships.is_empty() {
            OpsDoor::NeedsOrganization
        } else {
            OpsDoor::Member(memberships)
        })
    }

    /// Reads an organization's team (`ops_team`: each member's address and
    /// name); an expired member reads none (and keeps none).
    fn ops_read_team(&self, session: &mut Session, m: &OpsMembership) -> Result<()> {
        let org = &m.organization_id;
        if m.is_shut() {
            return self.db().ops_apply(Kind::Member, org, &[]);
        }
        let org_id = Uuid::parse_str(org).map_err(|_| invalid("bad_organization"))?;
        let rows = self.ops_rpc_in(session, "ops_team", &json!({ "p_org": org_id.to_string() }))?;
        let Some(rows) = rows.as_array() else {
            return Err(CoreError::Server("bad_response".into()));
        };
        for row in rows {
            for key in [
                "member_id",
                "user_id",
                "email",
                "display_name",
                "role",
                "joined_at",
            ] {
                if row.get(key).and_then(Value::as_str).is_none() {
                    return Err(CoreError::Server("bad_response".into()));
                }
            }
            let Some(modules) = row.get("granted_modules").and_then(Value::as_array) else {
                return Err(CoreError::Server("bad_response".into()));
            };
            if modules.iter().any(|module| module.as_str().is_none()) {
                return Err(CoreError::Server("bad_response".into()));
            }
            if !matches!(
                row.get("access_expires_at"),
                Some(Value::Null | Value::String(_))
            ) {
                return Err(CoreError::Server("bad_response".into()));
            }
        }
        let rows: Vec<Value> = rows
            .iter()
            .map(|r| {
                let mut r = r.clone();
                if let Some(o) = r.as_object_mut()
                    && let Some(id) = o.remove("member_id")
                {
                    o.insert("id".into(), id);
                }
                r
            })
            .collect();
        self.db().ops_apply(Kind::Member, org, &rows)
    }

    /// Creates the member's organization (self-serve); they are its owner
    /// and work in it.
    ///
    /// # Errors
    /// `InvalidOps` (`blank_name`, `too_long`, `not_signed_in`); the
    /// remote's errors.
    pub(crate) fn ops_create_organization(&self, name: &str) -> Result<OpsDoor> {
        self.ops_product()?;
        let name = required(name, 200, "blank_name")?;
        let answer = self.ops_rpc("ops_create_org", &json!({ "p_name": name }))?;
        if let Some(id) = answer.get("id").and_then(Value::as_str) {
            self.db().meta_set(ACTIVE_ORG, Some(id))?;
        }
        self.ops_door()
    }

    /// Leaves the active organization (online; an expired member may too);
    /// its records leave this device.
    ///
    /// # Errors
    /// `InvalidOps` (`no_organization`, `not_a_member`, `last_owner`); the
    /// remote's errors.
    pub(crate) fn ops_leave_organization(&self) -> Result<OpsDoor> {
        let m = self.ops_active()?;
        self.ops_rpc("ops_leave_org", &json!({ "p_org": m.organization_id }))?;
        self.db().meta_set(ACTIVE_ORG, None)?;
        self.ops_door()
    }

    // ------------------------------------------------------------- the team

    /// The member's own id in the active organization (what an assignee or
    /// an author names), as the last sync read the team.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_my_member_id(&self) -> Result<Option<String>> {
        Ok(self
            .ops_active_membership()?
            .map(|m| m.member_id)
            .filter(|id| !id.is_empty()))
    }

    /// The active organization's team, by role then joining (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_team(&self) -> Result<Vec<OpsTeamMember>> {
        let mut out = self.ops_list(Kind::Member, |_: &mut OpsTeamMember, _| {})?;
        out.sort_by(|a, b| {
            ops_role_rank(&b.role)
                .cmp(&ops_role_rank(&a.role))
                .then(a.joined_at.cmp(&b.joined_at))
        });
        Ok(out)
    }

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
    pub(crate) fn ops_delete_account_blockers(&self) -> Result<Vec<OpsMembership>> {
        let mut out = Vec::new();
        for m in self.ops_memberships()? {
            if m.role != "owner" || m.closing {
                continue;
            }
            let others: Vec<OpsTeamMember> = self
                .db()
                .ops_records(Kind::Member, &m.organization_id)?
                .into_iter()
                .filter(|(v, _)| !hidden_from_reads(v))
                .filter_map(|(v, _)| serde_json::from_value(prepared(Kind::Member, v)).ok())
                .filter(|t: &OpsTeamMember| t.id != m.member_id)
                .collect();
            if !others.is_empty() && !others.iter().any(|t| t.role == "owner") {
                out.push(m);
            }
        }
        Ok(out)
    }

    /// Whether `member_id` names someone on the active team (or nobody).
    pub(crate) fn ops_member_ref(&self, member_id: Option<&str>) -> Result<Value> {
        let v = optional_id(member_id).map_err(|_| invalid("bad_member"))?;
        if let Value::String(id) = &v
            && !self.ops_team()?.iter().any(|m| &m.id == id)
        {
            return Err(invalid("bad_member"));
        }
        Ok(v)
    }

    fn ops_team_check(
        role: &str,
        modules: &[String],
        expires: Option<&str>,
    ) -> Result<Option<String>> {
        one_of(role, &OPS_ROLES, "bad_role")?;
        if !modules_ok(role, modules) {
            return Err(invalid("bad_modules"));
        }
        let expires = instant(expires).map_err(|_| invalid("bad_expiry"))?;
        if role == "owner" && expires.is_some() {
            return Err(invalid("bad_expiry"));
        }
        Ok(expires)
    }

    /// Sets a member's role, a consultant's modules and the access window
    /// together (online; owners and admins; only an owner touches an
    /// owner). The team is read again.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_role`, `bad_modules`,
    /// `bad_expiry`, `not_found`, `last_owner`); the remote's errors.
    pub(crate) fn ops_set_role(
        &self,
        user_id: &str,
        role: &str,
        modules: &[String],
        access_expires_at: Option<&str>,
    ) -> Result<()> {
        let m = self.ops_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        let expires = Self::ops_team_check(role, modules, access_expires_at)?;
        let user = Uuid::parse_str(user_id.trim()).map_err(|_| invalid("not_found"))?;
        self.ops_rpc(
            "ops_set_role",
            &json!({ "p_org": m.organization_id, "p_user": user.to_string(), "p_role": role,
                     "p_modules": modules, "p_access_expires_at": expires }),
        )?;
        self.ops_door().map(|_| ())
    }

    /// Removes someone from the active organization (online; owners and
    /// admins; the last owner stays).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `not_found`, `last_owner`); the
    /// remote's errors.
    pub(crate) fn ops_remove_member(&self, user_id: &str) -> Result<()> {
        let m = self.ops_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        let user = Uuid::parse_str(user_id.trim()).map_err(|_| invalid("not_found"))?;
        self.ops_rpc(
            "ops_remove_member",
            &json!({ "p_org": m.organization_id, "p_user": user.to_string() }),
        )?;
        self.ops_door().map(|_| ())
    }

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
    pub(crate) fn ops_invite(
        &self,
        email: &str,
        role: &str,
        modules: &[String],
        access_expires_at: Option<&str>,
    ) -> Result<String> {
        let m = self.ops_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        let email = email.trim().to_lowercase();
        if !plausible_email(&email) {
            return Err(invalid("bad_email"));
        }
        if role == "owner" {
            return Err(invalid("bad_role"));
        }
        let expires = Self::ops_team_check(role, modules, access_expires_at)?;
        if self
            .ops_team()?
            .iter()
            .any(|t| t.email.eq_ignore_ascii_case(&email))
        {
            return Err(invalid("already_member"));
        }
        let answer = self.ops_rpc(
            "ops_invite",
            &json!({ "p_org": m.organization_id, "p_email": email, "p_role": role,
                     "p_modules": modules, "p_access_expires_at": expires }),
        )?;
        Ok(answer["id"].as_str().unwrap_or_default().to_owned())
    }

    /// The note that invites `email` into the active organization as
    /// `role`, as a `mailto:` for the inviter's own mail, in `lang`'s words
    /// (`fr`, else English): the organization, the role, where to sign in
    /// ([`OPS_SIGN_IN_URL`]) and with which address. Offline; Ops sends
    /// nothing.
    ///
    /// # Errors
    /// `InvalidOps` (`bad_email`, `bad_role`, `no_organization`).
    pub(crate) fn ops_invitation_mailto(
        &self,
        email: &str,
        role: &str,
        lang: &str,
    ) -> Result<String> {
        let m = self.ops_active()?;
        let email = email.trim().to_lowercase();
        if !plausible_email(&email) {
            return Err(invalid("bad_email"));
        }
        let role = role_words(role.trim(), lang).ok_or_else(|| invalid("bad_role"))?;
        let (subject, body) = if lang == "fr" {
            (
                // [FR self-authored]
                format!("Joignez-vous à {} sur Dutiva Ops", m.name),
                format!(
                    "Vous êtes invité à {} sur Dutiva Ops comme {role}. Connectez-vous à \
                     {OPS_SIGN_IN_URL} avec cette adresse ({email}) : l’invitation vous y attend.",
                    m.name
                ),
            )
        } else {
            (
                format!("Join {} on Dutiva Ops", m.name),
                format!(
                    "You are invited to {} on Dutiva Ops as {role}. Sign in at \
                     {OPS_SIGN_IN_URL} with this email address ({email}); the invitation waits \
                     for you there.",
                    m.name
                ),
            )
        };
        Ok(format!(
            "mailto:{}?subject={}&body={}",
            encode_mailto(&email).replace("%40", "@"),
            encode_mailto(&subject),
            encode_mailto(&body),
        ))
    }

    /// How far the organization lets Helm go, kind by kind (ADR-0034).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_agent_ceiling(&self) -> Result<Vec<crate::agent::AgentCap>> {
        let Some(m) = self.ops_active_membership()? else {
            return Ok(Vec::new());
        };
        self.agent_stored_org_ceiling(&m.organization_id)
    }

    /// Sets the organization's ceiling (an admin's), replacing the one
    /// before. What waits in a kind turned off is withdrawn here at once.
    ///
    /// # Errors
    /// `InvalidOps`: `no_organization`, `not_allowed`; `Rejected`:
    /// `unknown_kind`, `unknown_level`; the remote's errors.
    pub(crate) fn ops_set_agent_ceiling(
        &self,
        caps: &[crate::agent::AgentCap],
    ) -> Result<Vec<crate::agent::AgentCap>> {
        let m = self.ops_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        let value = crate::agent::caps_value(caps)?;
        let mut session = self.fresh_session()?;
        let path = format!("/rest/v1/organizations?id=eq.{}", m.organization_id);
        self.ops_call(&mut session, |t| {
            self.remote
                .patch_rows(t, &path, &json!({ "agent_ceiling": value }))
        })?;
        self.agent_store_org_ceiling(&m.organization_id, &value)?;
        let now = self.ops_agent_ceiling()?;
        self.agent_withdraw_capped(&now)?;
        Ok(now)
    }

    /// Edits the active organization's profile (online; owners and admins;
    /// `ops_update_org`): its name, legal name, country (two letters) and
    /// default language (`en`, `fr`); `None` keeps a field. The door is read
    /// again.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_name`, `too_long`,
    /// `bad_country`, `bad_locale`); the remote's errors.
    pub(crate) fn ops_update_organization(
        &self,
        name: Option<&str>,
        legal_name: Option<&str>,
        country: Option<&str>,
        default_locale: Option<&str>,
    ) -> Result<()> {
        let m = self.ops_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        let name = name.map(|n| required(n, 200, "blank_name")).transpose()?;
        let legal_name = legal_name.map(|n| text(n, 300)).transpose()?;
        let country = country
            .map(|c| {
                let c = c.trim().to_ascii_uppercase();
                if c.len() == 2 && c.chars().all(|x| x.is_ascii_uppercase()) {
                    Ok(c)
                } else {
                    Err(invalid("bad_country"))
                }
            })
            .transpose()?;
        let locale = default_locale
            .map(|l| one_of(l.trim(), &["en", "fr"], "bad_locale"))
            .transpose()?;
        self.ops_rpc(
            "ops_update_org",
            &json!({ "p_org": m.organization_id, "p_name": name, "p_legal_name": legal_name,
                     "p_country": country, "p_default_locale": locale }),
        )?;
        self.ops_door().map(|_| ())
    }

    /// Sets the name the member goes by, which their teams see (online;
    /// their own profile; blank: none). The door is read again.
    ///
    /// # Errors
    /// `InvalidOps("too_long")` past 120 characters; the remote's errors.
    pub(crate) fn ops_set_display_name(&self, name: &str) -> Result<()> {
        self.ops_product()?;
        let name = text(name, 120)?;
        let mut session = self.fresh_session()?;
        let row = json!({ "id": session.user_id, "display_name": name });
        self.ops_call(&mut session, |t| {
            self.remote.upsert_member_row(t, "profiles", "id", &row)
        })
        .map_err(refused_as_ops)?;
        self.ops_read_memberships(&mut session).map(|_| ())
    }

    /// The active organization's open invitations (online; owners and
    /// admins).
    ///
    /// # Errors
    /// `InvalidOps("not_allowed")`; the remote's errors.
    fn ops_invitation_rows(&self, org: Uuid) -> Result<Vec<Value>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after = String::new();
        let mut session = self.fresh_session()?;
        loop {
            let mut path = format!(
                "/rest/v1/org_invites?select=id,email,role,granted_modules,access_expires_at,expires_at,created_at&organization_id=eq.{org}&accepted_at=is.null&order=id.asc&limit=500"
            );
            if !after.is_empty() {
                let _ = write!(path, "&id=gt.{after}");
            }
            let page = self
                .ops_call(&mut session, |t| self.remote.get_rows(t, &path))
                .map_err(refused_as_ops)?;
            let Some(page) = page.as_array() else {
                return Err(CoreError::Server("bad_response".into()));
            };
            if page.is_empty() {
                break;
            }
            for row in page {
                let id = row
                    .get("id")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                let created_at = row
                    .get("created_at")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                if Uuid::parse_str(id).is_err()
                    || id.bytes().any(|byte| byte.is_ascii_uppercase())
                    || !crate::supabase::rfc3339_cursor(created_at)
                {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(id.to_owned()) || (!after.is_empty() && id <= after.as_str()) {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                id.clone_into(&mut after);
                rows.push(row.clone());
            }
        }
        rows.sort_by(|a, b| {
            (
                b["created_at"].as_str().unwrap_or_default(),
                b["id"].as_str().unwrap_or_default(),
            )
                .cmp(&(
                    a["created_at"].as_str().unwrap_or_default(),
                    a["id"].as_str().unwrap_or_default(),
                ))
        });
        Ok(rows)
    }

    pub(crate) fn ops_invitations(&self) -> Result<Vec<OpsInvitation>> {
        let m = self.ops_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        let rows = self.ops_invitation_rows(org)?;
        Ok(rows
            .into_iter()
            .filter_map(|r| serde_json::from_value(prepared(Kind::Member, r)).ok())
            .collect())
    }

    /// Withdraws an open invitation (online; owners and admins).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `not_found`); the remote's errors.
    pub(crate) fn ops_withdraw_invitation(&self, id: &str) -> Result<()> {
        let m = self.ops_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        let id = Uuid::parse_str(id.trim()).map_err(|_| invalid("not_found"))?;
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        let path = format!("/rest/v1/org_invites?id=eq.{id}&organization_id=eq.{org}");
        let mut session = self.fresh_session()?;
        self.ops_call(&mut session, |t| self.remote.delete_rows(t, &path))
            .map_err(refused_as_ops)
    }

    // ---------------------------------------------------------- the book

    /// The active organization's rows of `kind` the member can reach; none
    /// for a kind they can't.
    pub(crate) fn ops_list<T: serde::de::DeserializeOwned>(
        &self,
        kind: Kind,
        with_state: impl Fn(&mut T, OpsSyncState),
    ) -> Result<Vec<T>> {
        Ok(self
            .ops_rows(kind)?
            .into_iter()
            .filter_map(|(v, s)| {
                let mut t: T = serde_json::from_value(v).ok()?;
                with_state(&mut t, s);
                Some(t)
            })
            .collect())
    }

    /// The active organization's rows of `kind` the member can reach, as
    /// JSON ready to read, with their sync state; deleted ones left out.
    pub(crate) fn ops_rows(&self, kind: Kind) -> Result<Vec<(Value, OpsSyncState)>> {
        let Some(m) = self.ops_active_membership()? else {
            return Ok(Vec::new());
        };
        if !kind_reads(&m, kind) {
            return Ok(Vec::new());
        }
        let rows = self.db().ops_records(kind, &m.organization_id)?;
        Ok(rows
            .into_iter()
            .filter(|(v, _)| !hidden_from_reads(v))
            .map(|(v, s)| (prepared(kind, v), s))
            .collect())
    }

    /// The stored row of `kind` the member can reach, as JSON.
    pub(crate) fn ops_body(&self, kind: Kind, id: &str) -> Result<Value> {
        let m = self.ops_active()?;
        if !kind_reads(&m, kind) {
            return Err(invalid("not_found"));
        }
        let id = Uuid::parse_str(id.trim())
            .map_err(|_| invalid("not_found"))?
            .to_string();
        let v = self.db().ops_record(kind, &m.organization_id, &id)?;
        v.filter(|v| !hidden_from_reads(v))
            .map(|v| prepared(kind, v))
            .ok_or_else(|| invalid("not_found"))
    }

    pub(crate) fn ops_get<T: serde::de::DeserializeOwned>(
        &self,
        kind: Kind,
        id: &str,
    ) -> Result<T> {
        serde_json::from_value(self.ops_body(kind, id)?).map_err(|_| invalid("not_found"))
    }

    /// Whether the member reaches `kind` at all.
    pub(crate) fn ops_reaches(&self, kind: Kind) -> Result<bool> {
        Ok(self
            .ops_active_membership()?
            .is_some_and(|m| kind_reads(&m, kind)))
    }

    /// Whether a row of `kind` the member can reach is stored here.
    pub(crate) fn ops_exists(&self, kind: Kind, id: &str) -> Result<bool> {
        match self.ops_body(kind, id) {
            Ok(_) => Ok(true),
            Err(CoreError::InvalidOps(c)) if c == "not_found" => Ok(false),
            Err(e) => Err(e),
        }
    }

    /// Whether this stored task is only the device's activation preview.
    pub(crate) fn ops_is_activation_preview(&self, kind: Kind, id: &str) -> Result<bool> {
        Ok(kind == Kind::Task
            && self
                .ops_body(kind, id)?
                .get(ACTIVATION_PREVIEW)
                .and_then(Value::as_bool)
                == Some(true))
    }

    /// A reference to a row of `kind` that must be stored here (or none).
    pub(crate) fn ops_ref(&self, kind: Kind, id: Option<&str>) -> Result<Value> {
        let v = optional_id(id)?;
        if let Value::String(id) = &v
            && !self.ops_exists(kind, id)?
        {
            return Err(invalid("not_found"));
        }
        Ok(v)
    }

    /// A reference that must be given and stored here.
    pub(crate) fn ops_ref_required(&self, kind: Kind, id: &str, code: &str) -> Result<String> {
        if id.trim().is_empty() {
            return Err(invalid(code));
        }
        match self.ops_ref(kind, Some(id))? {
            Value::String(s) => Ok(s),
            _ => Err(invalid(code)),
        }
    }

    /// Saves over the row as last read, so columns the app does not edit
    /// survive; a new record gets an id and its creation time. Refused
    /// `not_allowed` when the member doesn't write the kind.
    pub(crate) fn ops_save(&self, kind: Kind, id: &str, fields: Value) -> Result<String> {
        let m = self.ops_active()?;
        if !kind_writes(&m, kind) {
            return Err(invalid("not_allowed"));
        }
        let org = m.organization_id;
        let id = if id.trim().is_empty() {
            Uuid::new_v4().to_string()
        } else {
            let id = Uuid::parse_str(id.trim())
                .map_err(|_| invalid("not_found"))?
                .to_string();
            if kind.access() == Access::InsertOnly {
                return Err(invalid("immutable"));
            }
            let held = self.db().ops_record(kind, &org, &id)?;
            if held.is_none_or(|v| hidden_from_reads(&v)) {
                return Err(invalid("not_found"));
            }
            id
        };
        let stored = self.db().ops_record(kind, &org, &id)?;
        let abandons_conflicted_delete = stored
            .as_ref()
            .is_some_and(|v| v.get(CONFLICT_DELETE).and_then(Value::as_bool) == Some(true));
        let mut body = stored.map_or_else(|| json!({}), |v| prepared(kind, v));
        if let (Some(base), Value::Object(over)) = (body.as_object_mut(), fields) {
            for (k, v) in over {
                base.insert(k, v);
            }
        }
        if body.get("created_at").is_none_or(Value::is_null) {
            body["created_at"] = Value::String(now_rfc3339());
        }
        body["updated_at"] = Value::String(now_rfc3339());
        body["id"] = Value::String(id.clone());
        if compare_write_kind(kind) {
            body[OPS_OP_ID] = Value::String(Uuid::new_v4().to_string());
            if let Some(obj) = body.as_object_mut() {
                obj.remove(OPS_MAIN_REVISION);
            }
        }
        if abandons_conflicted_delete {
            self.db().ops_put_unhiding_cascade(kind, &org, &id, &body)?;
        } else {
            self.db().ops_put(kind, &org, &id, &body)?;
        }
        Ok(id)
    }

    /// Whether the member writes `kind` (for the module files' checks made
    /// before anything else).
    pub(crate) fn ops_writes(&self, kind: Kind) -> Result<()> {
        if kind_writes(&self.ops_active()?, kind) {
            Ok(())
        } else {
            Err(invalid("not_allowed"))
        }
    }

    /// Deletes a record (offline, queued): it leaves the lists at once and
    /// the server on the next sync; rows the server cascades stay hidden
    /// with their unsent changes until admission and the server read decide
    /// them.
    pub(crate) fn ops_delete(&self, kind: Kind, id: &str) -> Result<()> {
        let m = self.ops_active()?;
        if !kind_deletes(&m, kind) {
            return Err(invalid("not_allowed"));
        }
        let mut body = self.ops_body(kind, id)?;
        if kind == Kind::Task && body.get(ACTIVATION_PREVIEW).and_then(Value::as_bool) == Some(true)
        {
            return Err(invalid("immutable"));
        }
        let id = body["id"].as_str().unwrap_or_default().to_owned();
        body[DELETED] = Value::Bool(true);
        body[OPS_OP_ID] = Value::String(Uuid::new_v4().to_string());
        if let Some(obj) = body.as_object_mut() {
            obj.remove(OPS_MAIN_REVISION);
        }
        self.db()
            .ops_put_delete(kind, &m.organization_id, &id, &body)
    }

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
    pub(crate) fn ops_delete_record(&self, kind: &str, id: &str) -> Result<()> {
        let k = Kind::from_code(kind.trim()).ok_or_else(|| invalid("not_found"))?;
        match k.access() {
            Access::InsertOnly => Err(invalid("immutable")),
            Access::ReadOnly => Err(invalid("not_allowed")),
            Access::Write | Access::Own => self.ops_delete(k, id),
        }
    }

    fn ops_conflict_kind(kind: &str) -> Result<Kind> {
        let Some(kind) = Kind::from_code(kind.trim()) else {
            return Err(invalid("bad_kind"));
        };
        if !compare_write_kind(kind) {
            return Err(invalid("bad_kind"));
        }
        Ok(kind)
    }

    /// Accepts the authoritative server copy for one conflicted mutable row,
    /// or the server's deletion of it.
    ///
    /// # Errors
    /// `InvalidOps` (`bad_kind`, `not_conflicted`, `no_organization`).
    pub(crate) fn ops_use_server_row(&self, kind: &str, id: &str) -> Result<()> {
        let kind = Self::ops_conflict_kind(kind)?;
        let org = self.ops_active()?.organization_id;
        let id = Uuid::parse_str(id.trim())
            .map_err(|_| invalid("not_conflicted"))?
            .to_string();
        if self.db().ops_use_server_row(kind, &org, &id)? {
            Ok(())
        } else {
            Err(invalid("not_conflicted"))
        }
    }

    /// Reapplies this device's conflicting mutation over the server revision
    /// read with the conflict, as a new operation.
    ///
    /// # Errors
    /// `InvalidOps` (`bad_kind`, `not_conflicted`, `no_organization`).
    pub(crate) fn ops_keep_local_row(&self, kind: &str, id: &str) -> Result<()> {
        let kind = Self::ops_conflict_kind(kind)?;
        let org = self.ops_active()?.organization_id;
        let id = Uuid::parse_str(id.trim())
            .map_err(|_| invalid("not_conflicted"))?
            .to_string();
        if self.db().ops_keep_local_row(kind, &org, &id)? {
            Ok(())
        } else {
            Err(invalid("not_conflicted"))
        }
    }

    // ------------------------------------------- what the server writes

    /// The member's notifications, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_notifications(&self) -> Result<Vec<OpsNotification>> {
        let mut out = self.ops_list(Kind::Notification, |n: &mut OpsNotification, s| n.sync = s)?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Marks a notification read (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_found`, `no_organization`).
    pub(crate) fn ops_mark_notification_read(&self, id: &str) -> Result<()> {
        let n: OpsNotification = self.ops_get(Kind::Notification, id)?;
        if n.read_at.is_some() {
            return Ok(());
        }
        self.ops_save(
            Kind::Notification,
            &n.id,
            json!({ "read_at": now_rfc3339() }),
        )
        .map(|_| ())
    }

    /// The organization's audit trail, newest first (owners and admins), as
    /// the last sync read it.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_audit_events(&self) -> Result<Vec<OpsAuditEvent>> {
        let Some(m) = self.ops_active_membership()? else {
            return Ok(Vec::new());
        };
        if !kind_reads(&m, Kind::AuditEvent) {
            return Ok(Vec::new());
        }
        let rows = self
            .db()
            .ops_records(Kind::AuditEvent, &m.organization_id)?;
        let s = |v: &Value, k: &str| v.get(k).and_then(Value::as_str).map(str::to_owned);
        let mut out: Vec<OpsAuditEvent> = rows
            .into_iter()
            .map(|(v, _)| OpsAuditEvent {
                id: s(&v, "id").unwrap_or_default(),
                actor_user_id: s(&v, "actor_user_id"),
                action: s(&v, "action").unwrap_or_default(),
                entity_type: s(&v, "entity_type").unwrap_or_default(),
                entity_id: s(&v, "entity_id"),
                detail: v
                    .get("detail")
                    .map_or_else(|| "{}".to_owned(), Value::to_string),
                created_at: s(&v, "created_at"),
            })
            .collect();
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Helm's proposals for this member and the organization, newest first,
    /// as the last sync read them (settled through Helm).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_helm_proposals(&self) -> Result<Vec<OpsHelmProposal>> {
        let mut out = self.ops_helm_proposal_rows()?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    // ------------------------------------------------------------- home

    /// Home as of `now` (RFC 3339 with the member's offset; blank for this
    /// moment in UTC): the member's tasks due that day and those late,
    /// approvals they may decide, open opportunities, the records changed
    /// last, filings due within 30 days or late, unread notifications. From
    /// stored rows only, within the member's reach.
    ///
    /// # Errors
    /// `InvalidOps("bad_date")`; a store failure.
    pub(crate) fn ops_home(&self, now: &str) -> Result<OpsHome> {
        let now = if now.trim().is_empty() {
            OffsetDateTime::now_utc()
        } else {
            OffsetDateTime::parse(now.trim(), &Rfc3339).map_err(|_| invalid("bad_date"))?
        };
        let today = now.date();
        let me = self.ops_my_member_id()?;
        let mine = |a: &Option<String>| me.is_some() && a == &me;
        let mut due_today = Vec::new();
        let mut overdue = Vec::new();
        for t in self.ops_tasks_at(now)? {
            if !mine(&t.assignee_member_id) || !t.is_open() {
                continue;
            }
            // Due today stays "today" all day, even past its hour.
            let local_day = t
                .due_at
                .as_deref()
                .and_then(parse_instant)
                .map(|d| d.to_offset(now.offset()).date());
            if local_day == Some(today) {
                due_today.push(t);
            } else if t.overdue {
                overdue.push(t);
            }
        }
        let m = self.ops_active_membership()?;
        let approvals_waiting = self
            .ops_approvals()?
            .into_iter()
            .filter(|a| {
                a.status == "pending"
                    && m.as_ref()
                        .is_some_and(|m| ops_role_rank(&m.role) >= 50 && m.writes("work"))
                    && a.requested_by_member_id != me
            })
            .collect();
        let open_opportunities = self
            .ops_opportunities()?
            .into_iter()
            .filter(|o| !matches!(o.stage.as_str(), "won" | "lost"))
            .collect();
        let mut recent: Vec<OpsRecentItem> = self
            .ops_documents()?
            .into_iter()
            .map(|d| OpsRecentItem {
                kind: "document".into(),
                at: d.updated_at.or(d.created_at).unwrap_or_default(),
                id: d.id,
                title: d.title,
            })
            .chain(self.ops_knowledge()?.into_iter().map(|k| OpsRecentItem {
                kind: "knowledge".into(),
                at: k.updated_at.or(k.created_at).unwrap_or_default(),
                id: k.id,
                title: k.title,
            }))
            .collect();
        recent.sort_by(|a, b| b.at.cmp(&a.at));
        recent.truncate(10);
        let horizon = today + time::Duration::days(30);
        let mut upcoming_filings: Vec<_> = self
            .ops_filings()?
            .into_iter()
            .filter(|f| {
                f.status != "filed"
                    && day(Some(&f.due_at))
                        .ok()
                        .flatten()
                        .is_some_and(|d| d <= horizon)
            })
            .collect();
        upcoming_filings.sort_by(|a, b| a.due_at.cmp(&b.due_at));
        let unread = self
            .ops_notifications()?
            .iter()
            .filter(|n| n.read_at.is_none())
            .count();
        Ok(OpsHome {
            tasks_due_today: due_today,
            tasks_overdue: overdue,
            approvals_waiting,
            open_opportunities,
            recent_records: recent,
            upcoming_filings,
            unread_notifications: u32::try_from(unread).unwrap_or(u32::MAX),
        })
    }

    // ------------------------------------------------------------- the sync

    /// Sends what is queued for the active organization, then reads what
    /// the member reaches of it again. A refusal stays on its row with the
    /// server's code. A new row is inserted, a held one updated (never a
    /// second insert); columns the server sets are never sent.
    #[allow(clippy::too_many_lines)]
    pub(crate) fn sync_ops(&self, session: &mut Session) -> Result<u32> {
        if let OpsDoor::NeedsOrganization = self.ops_read_memberships(session)? {
            return Ok(0);
        }
        let Some(m) = self.ops_active_membership()? else {
            return Ok(0);
        };
        let org = m.organization_id.clone();
        let org_id = Uuid::parse_str(&org).map_err(|_| invalid("bad_organization"))?;
        if m.is_shut() {
            // Past the window, or in a closing organization, the member
            // reaches nothing: every copy goes, including a change still
            // queued from before the revocation. Helm's server conversations
            // go with them; a device/own conversation kept on this device
            // stays theirs.
            self.db().ops_erase_shut_organization(&org)?;
            return Ok(0);
        }
        let mut pushed = 0;
        let queued = self.db().ops_queued(&org)?;
        // A step delete leaves the server-visible set ambiguous until it is
        // admitted: the row is hidden here but still has a place there. Hold
        // the plan's other step writes and its ordering RPC together rather
        // than compressing the visible rows around that hidden place.
        let mut plans_with_step_deletions = std::collections::BTreeSet::new();
        for (step, _) in self.db().ops_records(Kind::PlanStep, &org)? {
            if is_deleted(&step)
                && let Some(plan) = step["plan_id"].as_str()
            {
                plans_with_step_deletions.insert(plan.to_owned());
            }
        }
        // Plans whose steps moved or arrived: their order is set through
        // `ops_move_plan_step` once the rows are sent, so no two steps share
        // a place at any moment (`plan_steps_position_uniq`).
        let mut plans_ordered: Vec<String> = Vec::new();
        for (kind, _, _, body, _) in &queued {
            if *kind == Kind::PlanStep
                && kind_writes(&m, Kind::PlanStep)
                && !is_deleted(body)
                && let Some(plan) = body["plan_id"].as_str()
                && !plans_with_step_deletions.contains(plan)
                && !plans_ordered.iter().any(|p| p == plan)
            {
                plans_ordered.push(plan.to_owned());
            }
        }
        let mut later: Vec<(Kind, String, i64, Value)> = Vec::new();
        let mut compare_revisions: std::collections::BTreeMap<String, (i64, String)> =
            std::collections::BTreeMap::new();
        for (kind, id, revision, mut body, on_server) in queued {
            let write_power = if is_deleted(&body) {
                kind_deletes(&m, kind)
            } else {
                kind_writes(&m, kind)
            };
            if kind.access() == Access::ReadOnly || !write_power {
                // A mutation queued while the member had the needed write or
                // delete power is held locally while that power is reduced. It
                // is not admission evidence under the narrower current scope;
                // if the scope is restored, the same queued mutation can finish.
                continue;
            }
            if kind == Kind::PlanStep
                && !is_deleted(&body)
                && body["plan_id"]
                    .as_str()
                    .is_some_and(|plan| plans_with_step_deletions.contains(plan))
            {
                // Step order is server state, not independent row content.
                // While a sibling delete is unresolved, admitting this edit
                // would consume the only outbox evidence that later retries
                // the ordering RPC.
                continue;
            }
            let compare_write = compare_write_kind(kind);
            let mut base_revision = None;
            let mut operation_id = None;
            if compare_write {
                base_revision = body.get("sync_revision").and_then(Value::as_i64);
                if on_server && base_revision.is_none() {
                    // Rows cached before the admission migration carry no server
                    // revision. Read and keep it once so a retry after a lost
                    // response still presents the same compare-and-write facts.
                    // Post-cutover admission writes the revision and on-server
                    // state in one local transaction, so this path is the
                    // legacy compatibility path rather than a guess at current
                    // server ordering.
                    let row_id = Uuid::parse_str(&id).map_err(|_| invalid("not_found"))?;
                    let path = format!(
                        "/rest/v1/{}?select=id,sync_revision&id=eq.{row_id}&organization_id=eq.{org_id}",
                        kind.table()
                    );
                    base_revision = self
                        .ops_call(session, |t| self.remote.get_rows(t, &path))?
                        .as_array()
                        .and_then(|rows| rows.first())
                        .and_then(|server| server.get("sync_revision"))
                        .and_then(Value::as_i64);
                    if let Some(base) = base_revision {
                        self.db().ops_record_mutation_fact(
                            kind,
                            &id,
                            revision,
                            "sync_revision",
                            json!(base),
                        )?;
                        body["sync_revision"] = json!(base);
                    }
                }
                if body.get(OPS_OP_ID).and_then(Value::as_str).is_none() {
                    let minted = Uuid::new_v4().to_string();
                    self.db().ops_record_mutation_fact(
                        kind,
                        &id,
                        revision,
                        OPS_OP_ID,
                        json!(minted),
                    )?;
                    body[OPS_OP_ID] = json!(minted);
                }
                operation_id = body
                    .get(OPS_OP_ID)
                    .and_then(Value::as_str)
                    .map(str::to_owned);
            }
            let path = format!(
                "/rest/v1/{}?id=eq.{id}&organization_id=eq.{org_id}",
                kind.table()
            );
            if is_deleted(&body) {
                if !on_server {
                    self.db().ops_forget_cascade(kind, &org, &id)?;
                    continue;
                }
                if compare_write {
                    let wire_operation = operation_id
                        .as_deref()
                        .map(|operation| mutation_operation_id(operation, "delete", base_revision));
                    let args = json!({
                        "p_operation_id": wire_operation,
                        "p_table": kind.table(),
                        "p_row_id": id,
                        "p_organization_id": org,
                        "p_base_revision": base_revision,
                        "p_action": "delete",
                        "p_body": {},
                    });
                    match self.ops_rpc_in(session, "ops_row_sync_write", &args) {
                        Ok(_) => {
                            self.db().ops_admit_cascade(kind, &org, &id)?;
                            pushed += 1;
                        }
                        Err(CoreError::InvalidOps(code)) => {
                            self.db().ops_sent(
                                kind,
                                &id,
                                revision,
                                Some(&refusal_code(&code)),
                                None,
                            )?;
                        }
                        Err(e) => return Err(e),
                    }
                } else {
                    match self.ops_call(session, |t| self.remote.delete_rows(t, &path)) {
                        Ok(()) => {
                            self.db().ops_admit_cascade(kind, &org, &id)?;
                            pushed += 1;
                        }
                        Err(CoreError::Rejected(code)) => {
                            self.db().ops_sent(
                                kind,
                                &id,
                                revision,
                                Some(&refusal_code(&code)),
                                None,
                            )?;
                        }
                        Err(e) => return Err(e),
                    }
                }
                continue;
            }
            let admitted_first_revision = if compare_write && !is_deleted(&body) {
                body.get(OPS_MAIN_REVISION).and_then(Value::as_i64)
            } else {
                None
            };
            // A held row's patch keeps its nulls, so a field cleared here is
            // cleared there too; a new row leaves them to the defaults.
            let mut row = if on_server {
                with_numeric_text(kind, body)
            } else {
                prepared(kind, body)
            };
            let mut has_deferred = false;
            if let Some(obj) = row.as_object_mut() {
                for c in kind.server_set() {
                    obj.remove(*c);
                }
                obj.remove(OPS_OP_ID);
                obj.remove(OPS_MAIN_REVISION);
                obj.remove(SERVER_BODY);
                obj.remove(CONFLICT_DELETE);
                obj.remove(CASCADE_DELETED);
                obj.remove(CASCADE_ADMITTED);
                obj.remove("sync_revision");
                if kind == Kind::PlanStep {
                    // A held step's place moves only through the RPC; a new
                    // one lands past every other and is moved there too.
                    if on_server {
                        obj.remove("position");
                    } else {
                        let at = obj.get("position").and_then(Value::as_i64).unwrap_or(0);
                        obj.insert("position".into(), json!(100_000 + at));
                    }
                }
                obj.insert("organization_id".into(), Value::String(org.clone()));
                let mut deferred = serde_json::Map::new();
                for (c, insert_as) in kind.deferred() {
                    let v = obj.remove(*c).unwrap_or(Value::Null);
                    if on_server || !v.is_null() {
                        deferred.insert((*c).to_owned(), v);
                    }
                    if !on_server {
                        obj.insert(
                            (*c).to_owned(),
                            if insert_as.is_empty() {
                                Value::Null
                            } else {
                                Value::String((*insert_as).to_owned())
                            },
                        );
                    }
                }
                if !deferred.is_empty() {
                    has_deferred = true;
                    later.push((kind, id.clone(), revision, Value::Object(deferred)));
                }
            }
            let mut server_revision = admitted_first_revision;
            let sent = if admitted_first_revision.is_some() {
                // The first phase is durably known to be on the server. Do
                // not write it again; resume the exact deferred phase. This
                // is what makes a response lost after that first commit
                // indistinguishable from one lost before it.
                Ok(())
            } else if compare_write {
                let write_row = if on_server {
                    let fields: serde_json::Map<String, Value> = match kind.patch_fields() {
                        Some(keys) => keys
                            .iter()
                            .filter_map(|k| row.get(*k).map(|v| ((*k).to_owned(), v.clone())))
                            .collect(),
                        None => row
                            .as_object()
                            .into_iter()
                            .flatten()
                            .filter(|(k, _)| k.as_str() != "id" && k.as_str() != "organization_id")
                            .map(|(k, v)| (k.clone(), v.clone()))
                            .collect(),
                    };
                    Value::Object(fields)
                } else {
                    row.clone()
                };
                let action = if on_server { "update" } else { "insert" };
                let wire_operation = operation_id
                    .as_deref()
                    .map(|operation| mutation_operation_id(operation, action, base_revision));
                let args = json!({
                    "p_operation_id": wire_operation,
                    "p_table": kind.table(),
                    "p_row_id": id,
                    "p_organization_id": org,
                    "p_base_revision": base_revision,
                    "p_action": action,
                    "p_body": write_row,
                });
                match self.ops_rpc_in(session, "ops_row_sync_write", &args) {
                    Ok(result) => {
                        server_revision = result.get("revision").and_then(Value::as_i64);
                        if server_revision.is_some() {
                            Ok(())
                        } else {
                            Err(CoreError::Server("row_sync_revision_missing".into()))
                        }
                    }
                    Err(CoreError::InvalidOps(code)) => Err(CoreError::Rejected(code)),
                    Err(e) => Err(e),
                }
            } else {
                self.ops_call(session, |t| {
                    if on_server {
                        let fields: serde_json::Map<String, Value> = match kind.patch_fields() {
                            Some(keys) => keys
                                .iter()
                                .filter_map(|k| row.get(*k).map(|v| ((*k).to_owned(), v.clone())))
                                .collect(),
                            None => row
                                .as_object()
                                .into_iter()
                                .flatten()
                                .filter(|(k, _)| {
                                    k.as_str() != "id" && k.as_str() != "organization_id"
                                })
                                .map(|(k, v)| (k.clone(), v.clone()))
                                .collect(),
                        };
                        self.remote.patch_rows(t, &path, &Value::Object(fields))
                    } else if kind.access() == Access::InsertOnly {
                        match self.remote.insert_member_row(t, kind.table(), &row) {
                            Err(CoreError::Rejected(code)) if code == "23505" => {
                                let replay_path = format!(
                                    "/rest/v1/{}?select=*&id=eq.{}&organization_id=eq.{org_id}",
                                    kind.table(),
                                    Uuid::parse_str(&id).map_err(|_| invalid("not_found"))?
                                );
                                let rows = self.remote.get_rows(t, &replay_path)?;
                                let replayed = rows.as_array().is_some_and(|rows| {
                                    rows.iter()
                                        .any(|server| document_version_replay_matches(&row, server))
                                });
                                if replayed {
                                    Ok(())
                                } else {
                                    Err(CoreError::Rejected("key_conflict".into()))
                                }
                            }
                            other => other,
                        }
                    } else {
                        self.remote.upsert_member_row(t, kind.table(), "id", &row)
                    }
                })
            };
            let refused = match sent {
                Ok(()) => None,
                Err(CoreError::Rejected(code)) => Some(refusal_code(&code)),
                Err(e) => return Err(e),
            };
            if refused.is_some() {
                later.retain(|(k, i, ..)| !(*k == kind && *i == id));
            }
            if refused.is_none() && has_deferred {
                let revision_key = format!("{}:{id}", kind.code());
                match (server_revision, operation_id) {
                    (Some(main_revision), Some(main_operation)) => {
                        // Keep the mutation queued until its deferred phase
                        // lands, but durably note the admitted base first. A
                        // newer edit or a restart then compares from what is
                        // known to be on the server instead of guessing the
                        // current revision.
                        self.db()
                            .ops_note_server_revision(kind, &id, revision, main_revision)?;
                        compare_revisions.insert(revision_key, (main_revision, main_operation));
                    }
                    _ => return Err(CoreError::Server("row_sync_revision_missing".into())),
                }
            } else {
                self.db()
                    .ops_sent(kind, &id, revision, refused.as_deref(), server_revision)?;
            }
            if refused.is_none() {
                pushed += 1;
            }
        }
        for (kind, id, revision, fields) in later {
            if kind == Kind::Plan
                && fields.get("status") == Some(&json!("active"))
                && self
                    .db()
                    .ops_records(Kind::PlanStep, &org)?
                    .into_iter()
                    .any(|(step, sync)| {
                        step.get("plan_id").and_then(Value::as_str) == Some(id.as_str())
                            && (sync.pending || sync.error.is_some())
                    })
            {
                // The server derives activation tasks from the steps it
                // holds. Activating while a step mutation is still refused,
                // held or otherwise pending would derive tasks from a
                // different step set than the member sees; leave the act
                // queued until the step is corrected, admitted or removed.
                self.db().ops_requeue(kind, &id, revision)?;
                continue;
            }
            let revision_key = format!("{}:{id}", kind.code());
            let Some((base_revision, main_operation)) = compare_revisions.get(&revision_key) else {
                self.db().ops_requeue(kind, &id, revision)?;
                return Err(CoreError::Server("row_sync_revision_missing".into()));
            };
            let deferred_operation = Uuid::new_v5(
                &Uuid::NAMESPACE_URL,
                format!("ops-row-deferred|{main_operation}|{fields}").as_bytes(),
            )
            .to_string();
            let args = json!({
                "p_operation_id": deferred_operation,
                "p_table": kind.table(),
                "p_row_id": id,
                "p_organization_id": org,
                "p_base_revision": base_revision,
                "p_action": "update",
                "p_body": fields,
            });
            match self.ops_rpc_in(session, "ops_row_sync_write", &args) {
                Ok(result) => {
                    let Some(server_revision) = result.get("revision").and_then(Value::as_i64)
                    else {
                        self.db().ops_requeue(kind, &id, revision)?;
                        return Err(CoreError::Server("row_sync_revision_missing".into()));
                    };
                    self.db()
                        .ops_sent(kind, &id, revision, None, Some(server_revision))?;
                }
                Err(CoreError::InvalidOps(code)) => {
                    self.db().ops_refused(kind, &id, &refusal_code(&code))?;
                }
                Err(e) => {
                    self.db().ops_requeue(kind, &id, revision)?;
                    return Err(e);
                }
            }
        }
        for plan in plans_ordered {
            self.ops_send_plan_order(session, &org, &plan)?;
        }
        // Exports taken here go to the trail, one row each.
        let key = format!("{EXPORTS}{org}");
        let mut left: u32 = self
            .db()
            .meta_get(&key)?
            .and_then(|n| n.parse().ok())
            .unwrap_or(0);
        while left > 0 {
            match self.ops_rpc_in(session, "ops_record_export", &json!({ "p_org": org })) {
                Ok(_) | Err(CoreError::InvalidOps(_)) => {}
                Err(e) => return Err(e),
            }
            left -= 1;
            let rest = (left > 0).then(|| left.to_string());
            self.db().meta_set(&key, rest.as_deref())?;
        }
        for kind in Kind::ALL {
            if kind == Kind::Member {
                continue; // read with the door
            }
            if !kind_reads(&m, kind) {
                self.db().ops_apply(kind, &org, &[])?;
                continue;
            }
            let rows = self.ops_read_rows(session, kind, &org_id)?;
            self.db().ops_apply(kind, &org, &rows)?;
        }
        Ok(pushed)
    }

    /// A plan's steps in the order they have here, set on the server one
    /// step at a time (`ops_move_plan_step`, each in one transaction); a
    /// step the server doesn't hold is left out, a refusal stays on its row.
    fn ops_send_plan_order(&self, session: &mut Session, org: &str, plan: &str) -> Result<()> {
        let rows = self.db().ops_records(Kind::PlanStep, org)?;
        let mut steps: Vec<(i64, String)> = rows
            .into_iter()
            .filter(|(v, _)| !hidden_from_reads(v) && v["plan_id"].as_str() == Some(plan))
            .filter_map(|(v, _)| Some((v["position"].as_i64()?, v["id"].as_str()?.to_owned())))
            .collect();
        steps.sort();
        let mut place = 0;
        for (_, id) in steps {
            let held = self.db().ops_on_server(Kind::PlanStep, &id)?;
            if !held {
                continue;
            }
            place += 1;
            let args = json!({ "p_step": id, "p_position": place });
            match self.ops_rpc_in(session, "ops_move_plan_step", &args) {
                Ok(_) => {}
                Err(CoreError::InvalidOps(code)) => {
                    self.db().ops_refused(Kind::PlanStep, &id, &code)?;
                }
                Err(e) => return Err(e),
            }
        }
        Ok(())
    }

    /// Every row of `kind` the member may read, a keyset page at a time.
    /// `PostgREST` caps one answer (`max-rows`); without paging the cache
    /// would replace the organization's copy with a silent prefix, and an
    /// export would no longer be everything the member reaches.
    fn ops_read_rows(
        &self,
        session: &mut Session,
        kind: Kind,
        org_id: &Uuid,
    ) -> Result<Vec<Value>> {
        const PAGE: usize = 1000;
        let mut out = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after = String::new();
        loop {
            let mut path = format!(
                "/rest/v1/{}?select={}&organization_id=eq.{org_id}&order=id.asc&limit={PAGE}",
                kind.table(),
                kind.select()
            );
            if !after.is_empty() {
                let _ = write!(path, "&id=gt.{after}");
            }
            let rows = self.ops_call(session, |t| self.remote.get_rows(t, &path))?;
            let Some(rows) = rows.as_array() else {
                return Err(CoreError::Server("bad_response".into()));
            };
            if rows.is_empty() {
                return Ok(out);
            }
            let mut next = None;
            for row in rows {
                let id = row
                    .get("id")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                if Uuid::parse_str(id).is_err() {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(id.to_owned()) {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                next = Some(id.to_owned());
                out.push(row.clone());
            }
            after = next.ok_or_else(|| CoreError::Server("bad_response".into()))?;
        }
    }

    /// Reads `kinds` of the active organization again from the server.
    pub(crate) fn ops_pull(&self, session: &mut Session, kinds: &[Kind]) -> Result<()> {
        let m = self.ops_active()?;
        let org_id =
            Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        for kind in kinds {
            if !kind_reads(&m, *kind) {
                continue;
            }
            let rows = self.ops_read_rows(session, *kind, &org_id)?;
            self.db().ops_apply(*kind, &m.organization_id, &rows)?;
        }
        Ok(())
    }

    /// The session's sync as one of Ops's own acts (online).
    pub(crate) fn ops_sync_now(&self, session: &mut Session) -> Result<()> {
        self.sync_ops(session).map(|_| ())
    }
}

// ----------------------------------------------- kinds, titles and export

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl OpsCoreRef<'_> {
    /// Every kind of record the organization keeps (the team aside), with
    /// its table, the modules that reach it, whether a document may be
    /// linked to it or an approval asked of it, and what this member may
    /// do with it (offline). The app asks this instead of keeping a list.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_record_kinds(&self) -> Result<Vec<OpsRecordKind>> {
        let m = self.ops_active_membership()?;
        Ok(Kind::ALL
            .into_iter()
            .filter(|k| *k != Kind::Member)
            .map(|k| {
                let may = |f: fn(&OpsMembership, Kind) -> bool| m.as_ref().is_some_and(|m| f(m, k));
                let reach = [
                    ("read", may(kind_reads)),
                    ("write", may(kind_writes)),
                    ("delete", may(kind_deletes)),
                ]
                .into_iter()
                .filter(|(_, on)| *on)
                .map(|(x, _)| x.to_owned())
                .collect();
                OpsRecordKind {
                    kind: k.code().to_owned(),
                    table: k.table().to_owned(),
                    modules: k.modules().iter().map(|x| (*x).to_owned()).collect(),
                    linkable: crate::ops_records::OPS_LINKABLE.contains(&k.table()),
                    approvable: crate::ops_work::OPS_APPROVAL_SUBJECTS.contains(&k.table()),
                    reach,
                }
            })
            .collect())
    }

    /// The stored records of a table the member reaches, each with what a
    /// person would call it, by that title (offline): what a link or an
    /// approval offers. A merged contact is left out.
    ///
    /// # Errors
    /// `InvalidOps("bad_entity")` for a table Ops doesn't keep.
    pub(crate) fn ops_records_of(&self, table: &str) -> Result<Vec<OpsRecordRef>> {
        let kind = Kind::from_table(table.trim())
            .filter(|k| *k != Kind::Member)
            .ok_or_else(|| invalid("bad_entity"))?;
        let rows = self.ops_rows(kind)?;
        let parties: Vec<(String, String)> = if matches!(
            kind,
            Kind::Commitment | Kind::Holding | Kind::Officer | Kind::Shareholder
        ) {
            self.ops_rows(Kind::Party)?
                .into_iter()
                .map(|(v, _)| (field(&v, "id"), field(&v, "name")))
                .collect()
        } else {
            Vec::new()
        };
        let party = |v: &Value| {
            let id = field(v, "party_id");
            parties
                .iter()
                .find(|(p, _)| *p == id)
                .map(|(_, n)| n.clone())
                .filter(|n| !n.is_empty())
        };
        let mut out: Vec<OpsRecordRef> = Vec::new();
        for (v, _) in rows {
            if kind == Kind::Contact && !field(&v, "merged_into_id").is_empty() {
                continue;
            }
            if kind == Kind::Task
                && v.get(ACTIVATION_PREVIEW).and_then(Value::as_bool) == Some(true)
            {
                continue;
            }
            let first = |keys: &[&str]| {
                keys.iter()
                    .map(|k| field(&v, k))
                    .find(|x| !x.is_empty())
                    .unwrap_or_default()
            };
            let money = |k: &str| format!("{} {}", field(&v, k), field(&v, "currency"));
            let title = match kind {
                Kind::Entity => first(&["legal_name"]),
                Kind::CommsDraft => first(&["subject"]),
                Kind::CommsLog => first(&["counterparty", "channel"]),
                Kind::Movement => {
                    let memo = first(&["memo"]);
                    if memo.is_empty() {
                        money("amount")
                    } else {
                        memo
                    }
                }
                Kind::Commitment => party(&v).unwrap_or_else(|| money("committed")),
                Kind::CapitalCall => first(&["reference", "due_date"]),
                Kind::Holding => party(&v).unwrap_or_else(|| first(&["kind"])),
                Kind::Officer => party(&v).unwrap_or_else(|| first(&["title", "role"])),
                Kind::Shareholder => party(&v).unwrap_or_else(|| first(&["share_class"])),
                Kind::Filing => first(&["kind"]),
                Kind::Approval => {
                    let note = first(&["note"]);
                    if note.is_empty() {
                        self.ops_record_title(&field(&v, "subject_type"), &field(&v, "subject_id"))?
                            .unwrap_or_default()
                    } else {
                        note
                    }
                }
                Kind::WorkflowRun => first(&["fired_at"]),
                Kind::Notification => first(&["title_en"]),
                Kind::DocumentVersion => first(&["storage_path"]),
                _ => first(&["title", "name", "subject", "legal_name"]),
            };
            out.push(OpsRecordRef {
                id: field(&v, "id"),
                title,
            });
        }
        out.sort_by_key(|r| r.title.to_lowercase());
        Ok(out)
    }

    /// What a person would call a stored record of `table`, if it is here
    /// and the member reaches it (offline): an approval's subject, a link.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_record_title(&self, table: &str, id: &str) -> Result<Option<String>> {
        if table.trim() == "approvals" || Kind::from_table(table.trim()).is_none() {
            // An approval names its subject; it is never its own subject.
            return Ok(None);
        }
        Ok(self
            .ops_records_of(table)?
            .into_iter()
            .find(|r| r.id == id.trim())
            .map(|r| r.title))
    }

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
    pub(crate) fn ops_export(&self, lang: &str) -> Result<String> {
        let m = self.ops_active()?;
        if m.is_shut() {
            return Err(invalid("not_allowed"));
        }
        let mut modules = serde_json::Map::new();
        let mut own = serde_json::Map::new();
        for kind in Kind::ALL {
            if kind == Kind::Member || !kind_reads(&m, kind) {
                continue;
            }
            let rows: Vec<Value> = self
                .ops_rows(kind)?
                .into_iter()
                .map(|(v, _)| export_row(v))
                .collect();
            let group = match kind.modules() {
                [] => {
                    own.insert(kind.table().to_owned(), Value::Array(rows));
                    continue;
                }
                [_, _, ..] => "entities",
                [one] => *one,
            };
            modules
                .entry(group.to_owned())
                .or_insert_with(|| json!({}))
                .as_object_mut()
                .map(|o| o.insert(kind.table().to_owned(), Value::Array(rows)));
        }
        let team: Vec<Value> = self
            .ops_team()?
            .into_iter()
            .map(|t| {
                json!({ "member_id": t.id, "email": t.email, "display_name": t.display_name,
                        "role": t.role, "granted_modules": t.granted_modules,
                        "access_expires_at": t.access_expires_at, "joined_at": t.joined_at })
            })
            .collect();
        let note = if lang == "fr" {
            // [FR self-authored]
            "Tout ce que vous atteignez dans cette organisation, tel que cet appareil l’a lu à la \
             dernière synchronisation, avec ce qui attend d’être envoyé. Les montants sont des \
             décimales exactes à côté de leur devise; les dates sont telles que consignées."
        } else {
            "Everything you reach in this organization, as this device read it at the last sync, \
             with what waits to be sent. Amounts are exact decimals beside their currency; dates \
             are as recorded."
        };
        let mut doc = json!({
            "format": "dutiva-ops-export",
            "version": 1,
            "exported_at": now_rfc3339(),
            "language": if lang == "fr" { "fr" } else { "en" },
            "note": note,
            "organization": {
                "id": m.organization_id, "name": m.name, "legal_name": m.legal_name,
                "country": m.country, "default_locale": m.default_locale,
            },
            "member": {
                "member_id": m.member_id, "role": m.role, "granted_modules": m.granted_modules,
                "access_expires_at": m.access_expires_at,
                "modules_read": m.modules_read(), "modules_written": m.modules_written(),
            },
            "team": team,
            "modules": modules,
        });
        for (k, v) in own {
            doc[k] = v;
        }
        doc["helm_conversations"] = self.ops_helm_export(&m.organization_id)?;
        self.ops_note_export(&m.organization_id)?;
        Ok(serde_json::to_string_pretty(&doc)?)
    }

    /// Each table the member reaches that holds a record, as one CSV file
    /// (`crm_companies.csv`; offline; RFC 4180, a header of every column,
    /// `id` first; a list or an object as its JSON): the same rows as
    /// [`Core::ops_export`], one export for the trail.
    ///
    /// # Errors
    /// `InvalidOps` (`no_organization`, `not_allowed` past the window); a
    /// store failure.
    pub(crate) fn ops_export_csv(&self) -> Result<Vec<OpsExportFile>> {
        let m = self.ops_active()?;
        if m.is_shut() {
            return Err(invalid("not_allowed"));
        }
        let mut out = Vec::new();
        for kind in Kind::ALL {
            if kind == Kind::Member || !kind_reads(&m, kind) {
                continue;
            }
            let rows: Vec<Value> = self
                .ops_rows(kind)?
                .into_iter()
                .map(|(v, _)| export_row(v))
                .collect();
            if rows.is_empty() {
                continue;
            }
            out.push(OpsExportFile {
                name: format!("{}.csv", kind.table()),
                mime: "text/csv".into(),
                text: csv_of(&rows),
            });
        }
        self.ops_note_export(&m.organization_id)?;
        Ok(out)
    }

    /// An export taken here, for the trail on the next sync.
    fn ops_note_export(&self, org: &str) -> Result<()> {
        let key = format!("{EXPORTS}{org}");
        let db = self.db();
        let n: u32 = db.meta_get(&key)?.and_then(|n| n.parse().ok()).unwrap_or(0);
        db.meta_set(&key, Some(&(n.saturating_add(1)).to_string()))
    }
}

/// A stored row's text field, trimmed (empty for none).
fn field(v: &Value, k: &str) -> String {
    v.get(k)
        .and_then(Value::as_str)
        .unwrap_or_default()
        .trim()
        .to_owned()
}

/// A row as an export gives it: the device's own markers left out.
fn export_row(mut v: Value) -> Value {
    if let Some(o) = v.as_object_mut() {
        o.retain(|k, _| !k.starts_with('_'));
    }
    v
}

/// Rows as CSV: a header of every column, `id` first.
fn csv_of(rows: &[Value]) -> String {
    let mut cols: Vec<String> = vec!["id".to_owned()];
    let mut rest: std::collections::BTreeSet<String> = std::collections::BTreeSet::new();
    for r in rows {
        for k in r.as_object().into_iter().flatten().map(|(k, _)| k) {
            if k != "id" {
                rest.insert(k.clone());
            }
        }
    }
    cols.extend(rest);
    let mut out = cols
        .iter()
        .map(|c| csv_field(c))
        .collect::<Vec<_>>()
        .join(",");
    out.push_str("\r\n");
    for r in rows {
        let line = cols
            .iter()
            .map(|c| {
                match r.get(c) {
                    None | Some(Value::Null) => csv_field(""),
                    // A spreadsheet reads an unprotected `=`, `+`, `-` or `@`
                    // as a formula even inside CSV quotes. Text a member typed
                    // is neutralized for that use; numbers, booleans and JSON
                    // values keep their exact characters, as does the JSON export.
                    Some(Value::String(s)) => csv_field(&csv_text(s)),
                    Some(other) => csv_field(&other.to_string()),
                }
            })
            .collect::<Vec<_>>()
            .join(",");
        out.push_str(&line);
        out.push_str("\r\n");
    }
    out
}

/// Exported text made safe to open as a spreadsheet cell. The apostrophe is
/// the spreadsheet's own text marker; the JSON export keeps the exact text.
fn csv_text(s: &str) -> String {
    let starts = s.trim_start().chars().next();
    let negative_decimal = s.strip_prefix('-').is_some_and(|n| {
        n.chars().filter(|c| *c == '.').count() <= 1
            && n.chars().any(|c| c.is_ascii_digit())
            && n.chars().all(|c| c.is_ascii_digit() || c == '.')
    });
    if matches!(starts, Some('=' | '+' | '-' | '@')) && !negative_decimal {
        format!("'{s}")
    } else {
        s.to_owned()
    }
}

/// One CSV field, quoted when it must be.
fn csv_field(s: &str) -> String {
    if s.contains([',', '"', '\n', '\r']) {
        format!("\"{}\"", s.replace('"', "\"\""))
    } else {
        s.to_owned()
    }
}

/// A role in an invitation's sentence (`as a member`, `comme membre`).
fn role_words(role: &str, lang: &str) -> Option<&'static str> {
    let fr = lang == "fr";
    // [FR self-authored]
    Some(match (role, fr) {
        ("admin", false) => "an admin",
        ("admin", true) => "administrateur",
        ("manager", false) => "a manager",
        ("manager", true) => "gestionnaire",
        ("professional", false) => "a professional",
        ("professional", true) => "professionnel",
        ("member", false) => "a member",
        ("member", true) => "membre",
        ("consultant", false) => "a consultant",
        ("consultant", true) => "consultant",
        ("viewer", false) => "a viewer",
        ("viewer", true) => "lecteur",
        _ => return None,
    })
}

/// An address that could be one: something, `@`, a dotted domain.
pub(crate) fn plausible_email(email: &str) -> bool {
    let Some((local, domain)) = email.split_once('@') else {
        return false;
    };
    !local.is_empty()
        && domain.contains('.')
        && !domain.starts_with('.')
        && !domain.ends_with('.')
        && !email.chars().any(char::is_whitespace)
        && email.len() <= 254
}

/// Percent-encodes a `mailto:` part.
pub(crate) fn encode_mailto(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || b"-._~".contains(&b) {
            out.push(char::from(b));
        } else {
            let _ = write!(out, "%{b:02X}");
        }
    }
    out
}

#[cfg(test)]
pub(crate) mod testkit {
    //! Ops's project as far as the core reaches it, in memory: the door's
    //! RPCs, the team, every table, writes logged.
    use super::*;
    use crate::remote::{AuthUser, Remote};
    use std::collections::BTreeMap;
    use std::sync::{Arc, Mutex};

    pub(crate) const USER: &str = "6f1c1f9e-3b55-4d8a-9a52-0c7d1f0d4a11";
    pub(crate) const OTHER: &str = "0b8e6c1e-2f3a-4c5d-8e9f-1a2b3c4d5e6f";

    #[derive(Default)]
    pub(crate) struct Server {
        /// organization id → name.
        pub orgs: BTreeMap<String, String>,
        /// Every table's rows by id; `organization_members` holds the team.
        pub tables: BTreeMap<String, BTreeMap<String, Value>>,
        /// Refuse writes to this table with this code.
        pub refuse: Option<(String, String)>,
        /// Every call: `rpc name`, `get table`, `upsert table`, `insert
        /// table`, `patch table`, `delete table`.
        pub log: Vec<String>,
        /// Exact collection read paths, for paging evidence.
        pub read_paths: Vec<String>,
        /// Collection reads malformed into an object instead of an array, by table.
        pub object_reads: std::collections::BTreeSet<String>,
        /// Collection reads carrying rows missing required fields, by table or RPC.
        pub malformed_rows: std::collections::BTreeSet<String>,
        /// Every patch's fields, by table.
        pub patches: Vec<(String, Value)>,
        /// Every inserted or upserted row as the core sent it, by table.
        pub sent: Vec<(String, Value)>,
        pub claimed: u32,
        /// Each organization's profile (`legal_name`, `country`,
        /// `default_locale`), as `ops_update_org` left it.
        pub org_profiles: BTreeMap<String, Value>,
        /// The sign-in address of each account but the member's own.
        pub emails: BTreeMap<String, String>,
        /// `ops_record_export` calls.
        pub exports: u32,
        /// Every `ops-ai` request, as sent.
        pub ai: Vec<Value>,
        /// The actions the next chat turn comes back with.
        pub helm_actions: Vec<Value>,
        /// Helm's server conversations by id.
        pub helm_threads: BTreeMap<String, Value>,
        /// Helm's server messages, in order (`thread_id` on each).
        pub helm_messages: Vec<Value>,
        /// A confirm that fails with this database code.
        pub helm_fail: Option<String>,
        /// Whether the fake server is holding Helm's execution lease.
        pub helm_in_progress: bool,
        /// The next account deletion's refusal.
        pub delete_account_refusal: Option<String>,
        /// Closing organizations and their purge time.
        pub closing: BTreeMap<String, String>,
        /// Durable compare-and-write receipts by operation id.
        pub row_ops: BTreeMap<String, Value>,
        /// Delete-final row keys (`table:id`).
        pub row_tombstones: std::collections::BTreeSet<String>,
        /// The fake server's monotonically increasing row admission revision.
        pub next_row_sync_revision: i64,
        /// Compare-write RPC count and a one-call transport failure injection.
        pub row_sync_calls: usize,
        pub row_sync_fail_call: Option<usize>,
        /// Whether the injected failure happens after the write committed.
        pub row_sync_fail_after: bool,
    }

    #[derive(Clone, Default)]
    pub(crate) struct Fake(pub Arc<Mutex<Server>>);

    fn table_of(path: &str) -> String {
        path.trim_start_matches("/rest/v1/")
            .split('?')
            .next()
            .unwrap()
            .to_owned()
    }

    fn param<'a>(path: &'a str, key: &str) -> Option<&'a str> {
        path.split(['?', '&'])
            .find_map(|p| p.strip_prefix(&format!("{key}=eq.")))
    }

    impl Server {
        pub(crate) fn member(&self, org: &str, user: &str) -> Option<Value> {
            self.tables
                .get("organization_members")?
                .values()
                .find(|m| m["organization_id"] == json!(org) && m["user_id"] == json!(user))
                .cloned()
        }

        pub(crate) fn set_me(
            &mut self,
            org: &str,
            role: &str,
            modules: &[&str],
            expires: Option<&str>,
        ) {
            let id = self.member(org, USER).unwrap()["id"]
                .as_str()
                .unwrap()
                .to_owned();
            let row = self
                .tables
                .get_mut("organization_members")
                .unwrap()
                .get_mut(&id)
                .unwrap();
            row["role"] = json!(role);
            row["granted_modules"] = json!(modules);
            row["access_expires_at"] = json!(expires);
        }

        pub(crate) fn add_member(&mut self, org: &str, user: &str, role: &str) -> String {
            let id = Uuid::new_v4().to_string();
            self.tables
                .entry("organization_members".into())
                .or_default()
                .insert(
                    id.clone(),
                    json!({"id": id, "organization_id": org, "user_id": user, "role": role,
                       "granted_modules": [], "access_expires_at": null,
                       "joined_at": "2026-11-20T10:00:00Z"}),
                );
            id
        }

        fn compare_table(table: &str) -> bool {
            matches!(
                table,
                "crm_companies"
                    | "crm_contacts"
                    | "crm_opportunities"
                    | "crm_activities"
                    | "comms_drafts"
                    | "comms_log"
                    | "tasks"
                    | "plans"
                    | "plan_steps"
                    | "workflows"
                    | "approvals"
                    | "documents"
                    | "document_links"
                    | "knowledge_entries"
                    | "finance_entities"
                    | "finance_parties"
                    | "finance_accounts"
                    | "finance_movements"
                    | "finance_deals"
                    | "finance_commitments"
                    | "finance_capital_calls"
                    | "finance_holdings"
                    | "finance_decisions"
                    | "gov_records"
                    | "gov_decisions"
                    | "gov_officers"
                    | "gov_shareholders"
                    | "gov_filings"
                    | "notifications"
            )
        }

        fn backfill_row_sync(&mut self, table: &str) {
            if !Self::compare_table(table) {
                return;
            }
            let Some(rows) = self.tables.get_mut(table) else {
                return;
            };
            let mut next = rows
                .values()
                .filter_map(|row| row.get("sync_revision").and_then(Value::as_i64))
                .max()
                .unwrap_or(0)
                .max(self.next_row_sync_revision);
            for row in rows.values_mut() {
                if row.get("sync_revision").and_then(Value::as_i64).is_none() {
                    next += 1;
                    row["sync_revision"] = json!(next);
                }
            }
            self.next_row_sync_revision = next;
        }

        fn stamp_row_sync(&mut self, table: &str, id: &str) -> i64 {
            let current = self
                .tables
                .get(table)
                .and_then(|rows| rows.get(id))
                .and_then(|row| row.get("sync_revision"))
                .and_then(Value::as_i64)
                .unwrap_or(0);
            self.next_row_sync_revision = self.next_row_sync_revision.max(current) + 1;
            let revision = self.next_row_sync_revision;
            if let Some(row) = self.tables.get_mut(table).and_then(|rows| rows.get_mut(id)) {
                row["sync_revision"] = json!(revision);
            }
            revision
        }

        /// Migration 0011's plan trigger: activation and its derived tasks
        /// are one server transaction.
        fn derive_plan_tasks(&mut self, plan_id: &str) {
            if let Some(row) = self
                .tables
                .get_mut("plans")
                .and_then(|rows| rows.get_mut(plan_id))
            {
                row["activated_at"] = json!("2026-11-23T12:00:00Z");
            }
            let Some(plan) = self
                .tables
                .get("plans")
                .and_then(|rows| rows.get(plan_id))
                .cloned()
            else {
                return;
            };
            let org = plan["organization_id"]
                .as_str()
                .unwrap_or_default()
                .to_owned();
            let start = plan["activation_start"]
                .as_str()
                .filter(|day| !day.is_empty())
                .unwrap_or("2026-11-23")
                .to_owned();
            let steps: Vec<Value> = self.tables.get("plan_steps").map_or_default(|rows| {
                rows.values()
                    .filter(|st| st["plan_id"] == json!(plan_id))
                    .cloned()
                    .collect()
            });
            for step in steps {
                let step_id = step["id"].as_str().unwrap_or_default().to_owned();
                let exists = self.tables.get("tasks").is_some_and(|rows| {
                    rows.values().any(|t| {
                        t["source_type"] == json!("plan_step") && t["source_id"] == json!(step_id)
                    })
                });
                if exists {
                    continue;
                }
                let due = day(Some(&start)).unwrap().unwrap()
                    + time::Duration::days(step["offset_days"].as_i64().unwrap_or_default());
                let task = Uuid::new_v4().to_string();
                self.tables.entry("tasks".into()).or_default().insert(
                    task.clone(),
                    json!({"id": task, "organization_id": org, "title": step["title"],
                           "assignee_member_id": step["default_assignee_member_id"],
                           "due_at": instant(Some(&day_text(due))).unwrap(),
                           "status": "open", "priority": "normal",
                           "source_type": "plan_step", "source_id": step_id,
                           "recurrence": null, "links": [],
                           "created_at": "2026-11-23T12:00:00Z"}),
                );
                self.stamp_row_sync("tasks", &task);
            }
        }

        /// The database cascade that deletes rows with their parent, as the
        /// server performs it in the same transaction.
        fn cascade_delete(&mut self, table: &str, id: &str) {
            if let Some(kind) = Kind::from_table(table) {
                for (child_kind, column) in kind.cascades() {
                    let child_table = child_kind.table();
                    let children: Vec<String> =
                        self.tables.get(child_table).map_or_default(|rows| {
                            rows.iter()
                                .filter(|(_, row)| {
                                    row.get(*column).and_then(Value::as_str) == Some(id)
                                })
                                .map(|(child_id, _)| child_id.clone())
                                .collect()
                        });
                    for child_id in children {
                        self.cascade_delete(child_table, &child_id);
                    }
                }
            }
            self.tables.get_mut(table).and_then(|rows| rows.remove(id));
        }

        /// Migration 0016's exact receipt, base-revision compare and
        /// delete-final tombstone, as far as core sync depends on them.
        #[allow(clippy::too_many_lines)]
        fn row_sync_write(&mut self, args: &Value) -> Result<Value> {
            let operation = args["p_operation_id"].as_str().unwrap_or_default();
            let table = args["p_table"].as_str().unwrap_or_default();
            let id = args["p_row_id"].as_str().unwrap_or_default();
            let org = args["p_organization_id"].as_str().unwrap_or_default();
            let action = args["p_action"].as_str().unwrap_or_default();
            let base = args.get("p_base_revision").and_then(Value::as_i64);
            if operation.is_empty()
                || !Self::compare_table(table)
                || id.is_empty()
                || org.is_empty()
            {
                return Err(CoreError::Rejected("bad_sync_write".into()));
            }
            if let Some(receipt) = self.row_ops.get(operation) {
                if receipt["args"] == *args {
                    return Ok(receipt["result"].clone());
                }
                return Err(CoreError::Rejected("key_conflict".into()));
            }
            if let Some((refuse_table, code)) = &self.refuse
                && refuse_table == table
            {
                return Err(CoreError::Rejected(code.clone()));
            }
            let tombstone = format!("{table}:{id}");
            let exists = self
                .tables
                .get(table)
                .is_some_and(|rows| rows.contains_key(id));
            match action {
                "insert" => {
                    if exists || self.row_tombstones.contains(&tombstone) {
                        return Err(CoreError::Rejected("key_conflict".into()));
                    }
                    if base.is_some() {
                        return Err(CoreError::Rejected("sync_conflict".into()));
                    }
                    let Some(body) = args.get("p_body").and_then(Value::as_object) else {
                        return Err(CoreError::Rejected("bad_sync_write".into()));
                    };
                    self.sent
                        .push((table.to_owned(), Value::Object(body.clone())));
                    let mut row = Value::Object(body.clone());
                    for key in [
                        "sync_revision",
                        "created_by",
                        "created_at",
                        "updated_at",
                        OPS_OP_ID,
                        SERVER_BODY,
                        CONFLICT_DELETE,
                        CASCADE_DELETED,
                        CASCADE_ADMITTED,
                    ] {
                        if body.contains_key(key) {
                            return Err(CoreError::Rejected("bad_sync_write".into()));
                        }
                    }
                    row["id"] = json!(id);
                    row["organization_id"] = json!(org);
                    row["created_by"] = json!(USER);
                    row["created_at"] = json!("2026-11-23T12:00:00Z");
                    row["updated_at"] = json!("2026-11-23T12:00:00Z");
                    if table == "approvals" {
                        row["requested_by_member_id"] = self
                            .member(org, USER)
                            .map_or(Value::Null, |m| m["id"].clone());
                    }
                    self.tables
                        .entry(table.to_owned())
                        .or_default()
                        .insert(id.to_owned(), row);
                }
                "update" | "delete" => {
                    if !exists {
                        return Err(CoreError::Rejected("sync_conflict".into()));
                    }
                    let current = self
                        .tables
                        .get(table)
                        .and_then(|rows| rows.get(id))
                        .and_then(|row| row.get("sync_revision"))
                        .and_then(Value::as_i64)
                        .unwrap_or(0);
                    if base != Some(current) {
                        return Err(CoreError::Rejected("sync_conflict".into()));
                    }
                    if action == "delete" {
                        self.cascade_delete(table, id);
                        self.row_tombstones.insert(tombstone);
                    } else {
                        let Some(body) = args.get("p_body").and_then(Value::as_object) else {
                            return Err(CoreError::Rejected("bad_sync_write".into()));
                        };
                        for key in [
                            "sync_revision",
                            "created_by",
                            "created_at",
                            "updated_at",
                            OPS_OP_ID,
                            SERVER_BODY,
                            CONFLICT_DELETE,
                            CASCADE_DELETED,
                            CASCADE_ADMITTED,
                        ] {
                            if body.contains_key(key) {
                                return Err(CoreError::Rejected("bad_sync_write".into()));
                            }
                        }
                        if table == "approvals"
                            && body.keys().any(|key| key != "status" && key != "note")
                        {
                            return Err(CoreError::Rejected("bad_sync_write".into()));
                        }
                        if table == "notifications" && body.keys().any(|key| key != "read_at") {
                            return Err(CoreError::Rejected("bad_sync_write".into()));
                        }
                        self.patches
                            .push((table.to_owned(), Value::Object(body.clone())));
                        self.sent
                            .push((table.to_owned(), Value::Object(body.clone())));
                        let activates =
                            table == "plans" && body.get("status") == Some(&json!("active"));
                        if let Some(row) =
                            self.tables.get_mut(table).and_then(|rows| rows.get_mut(id))
                        {
                            if let Some(out) = row.as_object_mut() {
                                for (key, value) in body {
                                    if key != "id" && key != "organization_id" {
                                        out.insert(key.clone(), value.clone());
                                    }
                                }
                            }
                            row["updated_at"] = json!("2026-11-23T12:00:00Z");
                        }
                        if activates {
                            self.derive_plan_tasks(id);
                        }
                    }
                }
                _ => return Err(CoreError::Rejected("bad_sync_write".into())),
            }
            let revision = if action == "delete" {
                self.next_row_sync_revision += 1;
                self.next_row_sync_revision
            } else {
                self.stamp_row_sync(table, id)
            };
            let result = json!({
                "result": "ok", "revision": revision, "table": table, "row_id": id,
                "organization_id": org, "action": action,
            });
            self.row_ops.insert(
                operation.to_owned(),
                json!({"args": args, "result": result}),
            );
            Ok(result)
        }

        fn email_of(&self, user: &str) -> String {
            if user == USER {
                return "ada@maple.ca".into();
            }
            self.emails.get(user).cloned().unwrap_or_default()
        }

        /// `ops-ai`, as far as the core reaches it: the tier from the role,
        /// conversations, the grammar's outcomes, the confirm path, drafting
        /// and the account.
        #[allow(clippy::too_many_lines)]
        fn helm(&mut self, body: &Value) -> Result<Value> {
            self.ai.push(body.clone());
            let kind = body["kind"].as_str().unwrap_or_default().to_owned();
            if kind == "delete-account" {
                if let Some(code) = self.delete_account_refusal.take() {
                    return Err(CoreError::Rejected(code));
                }
                let mine: Vec<Value> = self
                    .tables
                    .get("organization_members")
                    .into_iter()
                    .flat_map(BTreeMap::values)
                    .filter(|m| m["user_id"] == json!(USER))
                    .cloned()
                    .collect();
                let mut closing = Vec::new();
                for me in &mine {
                    let org = me["organization_id"]
                        .as_str()
                        .unwrap_or_default()
                        .to_owned();
                    let others = self.tables["organization_members"]
                        .values()
                        .filter(|m| {
                            m["organization_id"] == json!(org) && m["user_id"] != json!(USER)
                        })
                        .count();
                    if me["role"] == json!("owner") && self.owners(&org) <= 1 && others > 0 {
                        return Err(CoreError::Rejected("last_owner".into()));
                    }
                    if others == 0 {
                        closing.push(json!(org));
                    }
                }
                let members = self.tables.get_mut("organization_members").unwrap();
                members.retain(|_, m| m["user_id"] != json!(USER));
                return Ok(json!({"deleted": true, "closing_org_ids": closing}));
            }
            let org = body["org_id"].as_str().unwrap_or_default().to_owned();
            let Some(me) = self.member(&org, USER) else {
                return Err(CoreError::Rejected("not_a_member".into()));
            };
            let role = me["role"].as_str().unwrap_or_default().to_owned();
            let tier = match role.as_str() {
                "viewer" => "viewer",
                "consultant" => "consultant",
                "owner" | "admin" => "governing",
                _ => "member",
            };
            let lang = body["lang"].as_str().unwrap_or("en");
            let thread_id = body["thread_id"].as_str().map(str::to_owned);
            let granted = me["granted_modules"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(Value::as_str)
                .collect::<Vec<_>>();
            let source_modules = ["relationships", "work", "records", "finance", "governance"]
                .into_iter()
                .filter(|module| role != "consultant" || granted.contains(module))
                .collect::<Vec<_>>();
            let assistant = |s: &mut Self, thread: &str, reply: &str, actions: &[Value]| {
                let (u, a) = (Uuid::new_v4().to_string(), Uuid::new_v4().to_string());
                s.helm_messages
                    .push(json!({"id": u, "thread_id": thread, "role": "user",
                    "content": body["message"], "source_modules": source_modules,
                    "created_at": "2026-11-23T12:00:00Z"}));
                s.helm_messages
                    .push(json!({"id": a, "thread_id": thread, "role": "assistant",
                    "content": reply, "proposals": actions, "source_modules": source_modules,
                    "chat_sources": [{"kind": "read", "tool_id": "work.tasks", "count": 2}],
                    "created_at": "2026-11-23T12:00:01Z"}));
                (u, a)
            };
            match kind.as_str() {
                "tools" => {
                    let all = [
                        ("work.tasks", "read", "work"),
                        ("relationships.pipeline", "read", "relationships"),
                        ("comms.draft", "draft", "relationships"),
                        ("tasks.create", "commit", "work"),
                        ("team.invite", "commit", ""),
                    ];
                    let tools: Vec<Value> = all
                        .iter()
                        .filter(|(id, risk, _)| match tier {
                            "viewer" => *risk == "read",
                            "consultant" => *risk != "commit",
                            "member" => *id != "team.invite",
                            _ => true,
                        })
                        .map(|(id, risk, module)| {
                            json!({"id": id, "risk": risk,
                                   "module": if module.is_empty() { Value::Null } else { json!(module) }})
                        })
                        .collect();
                    Ok(json!({"role": role, "tier": tier, "tools": tools}))
                }
                "chat" => {
                    let thread = thread_id.unwrap_or_else(|| {
                        let id = Uuid::new_v4().to_string();
                        self.helm_threads.insert(
                            id.clone(),
                            json!({"id": id, "title": body["message"], "updated_at": "2026-11-23T12:00:00Z",
                                   "source_modules": source_modules}),
                        );
                        id
                    });
                    let mut actions = std::mem::take(&mut self.helm_actions);
                    for a in &mut actions {
                        if a["kind"] == json!("proposal") {
                            let id = Uuid::new_v4().to_string();
                            a["proposal_id"] = json!(id);
                            self.tables
                                .entry("helm_proposals".into())
                                .or_default()
                                .insert(
                                    id.clone(),
                                    json!({"id": id, "organization_id": org, "member_id": me["id"],
                                       "tool_id": a["tool_id"], "summary_en": a["summary_en"],
                                       "summary_fr": a["summary_fr"], "params": a["params"],
                                       "status": "proposed", "origin": "chat",
                                       "created_at": "2026-11-23T12:00:00Z"}),
                                );
                        }
                    }
                    let (u, a) = assistant(self, &thread, "Here is what I found.", &actions);
                    let thread_source = self
                        .helm_threads
                        .get(&thread)
                        .and_then(|t| t.get("source_modules"))
                        .cloned()
                        .unwrap_or(Value::Null);
                    Ok(
                        json!({"reply": "Here is what I found.", "crisis": false, "actions": actions,
                              "sources": [{"kind": "read", "tool_id": "work.tasks", "count": 2}],
                              "suggests": ["Show the pipeline"], "message_id": a,
                              "user_message_id": u, "thread_id": thread,
                              "source_modules": source_modules,
                              "thread_source_modules": thread_source}),
                    )
                }
                "chat_regenerate" => {
                    let thread = thread_id.unwrap_or_default();
                    let n = self.helm_messages.len();
                    let stale_user = self.helm_messages[n - 2].clone();
                    let stale_assistant = self.helm_messages[n - 1].clone();
                    let asked = stale_user["content"].clone();
                    self.helm_messages.truncate(n - 2);
                    let (u, a) = assistant(self, &thread, "Here is a fresh answer.", &[]);
                    self.helm_messages[n - 2]["content"] = asked.clone();
                    let thread_source = self
                        .helm_threads
                        .get(&thread)
                        .and_then(|t| t.get("source_modules"))
                        .cloned()
                        .unwrap_or(Value::Null);
                    Ok(
                        json!({"reply": "Here is a fresh answer.", "crisis": false, "actions": [],
                              "sources": [], "suggests": [], "message_id": a,
                              "user_message_id": u, "thread_id": thread,
                              "source_modules": source_modules,
                              "thread_source_modules": thread_source,
                              "user_content": asked,
                              "replaced_user_message_id": stale_user["id"],
                              "replaced_assistant_message_id": stale_assistant["id"]}),
                    )
                }
                "chat_undo" => {
                    let id = body["message_id"].as_str().unwrap_or_default();
                    let had = self.helm_messages.iter().any(|m| {
                        m["id"] == json!(id)
                            && m["proposals"]
                                .as_array()
                                .is_some_and(|p| p.iter().any(|o| o["kind"] == json!("draft")))
                    });
                    if had {
                        Ok(json!({"ok": true, "undone": 1}))
                    } else {
                        Err(CoreError::Rejected("not_undoable".into()))
                    }
                }
                "chat_history" => {
                    let thread = body["thread_id"].as_str().unwrap_or_default();
                    let turns: Vec<Value> = self
                        .helm_messages
                        .iter()
                        .filter(|m| m["thread_id"] == body["thread_id"])
                        .cloned()
                        .collect();
                    let thread_source = self
                        .helm_threads
                        .get(thread)
                        .and_then(|t| t.get("source_modules"))
                        .cloned()
                        .unwrap_or(Value::Null);
                    Ok(json!({"turns": turns, "thread_source_modules": thread_source}))
                }
                "chat_threads" => {
                    Ok(json!({"threads": self.helm_threads.values().cloned().collect::<Vec<_>>()}))
                }
                "chat_thread_rename" => {
                    let t = body["thread_id"].as_str().unwrap_or_default();
                    match self.helm_threads.get_mut(t) {
                        Some(row) => {
                            row["title"] = body["title"].clone();
                            Ok(json!({"ok": true}))
                        }
                        None => Err(CoreError::Rejected("unknown_thread".into())),
                    }
                }
                "chat_thread_delete" | "chat_clear" => {
                    let t = body["thread_id"].clone();
                    self.helm_messages.retain(|m| m["thread_id"] != t);
                    if kind == "chat_thread_delete" {
                        self.helm_threads.remove(t.as_str().unwrap_or_default());
                        Ok(json!({"deleted": true}))
                    } else {
                        Ok(json!({"cleared": true}))
                    }
                }
                "chat_feedback" => Ok(json!({"ok": true})),
                "confirm-proposal" | "dismiss-proposal" => {
                    let id = body["proposal_id"].as_str().unwrap_or_default().to_owned();
                    let Some(p) = self
                        .tables
                        .get("helm_proposals")
                        .and_then(|t| t.get(&id))
                        .cloned()
                    else {
                        return Err(CoreError::Rejected("not_found".into()));
                    };
                    if p["status"] != json!("proposed") {
                        return Err(CoreError::Rejected("not_pending".into()));
                    }
                    let confirm = kind == "confirm-proposal";
                    if confirm && self.helm_in_progress {
                        return Err(CoreError::Rejected("execution_in_progress".into()));
                    }
                    let gated = matches!(tier, "viewer" | "consultant");
                    if gated && (confirm || p["member_id"].is_null()) {
                        let code = if confirm {
                            "not_in_tier"
                        } else {
                            "not_allowed"
                        };
                        return Err(CoreError::Rejected(code.into()));
                    }
                    let fail = if confirm { self.helm_fail.take() } else { None };
                    let status = match (confirm, &fail) {
                        (false, _) => "dismissed",
                        (true, Some(_)) => "failed",
                        (true, None) => "executed",
                    };
                    if status == "executed" {
                        let task = Uuid::new_v4().to_string();
                        self.tables.entry("tasks".into()).or_default().insert(
                            task.clone(),
                            json!({"id": task, "organization_id": org, "title": p["params"]["title"],
                                   "status": "open", "priority": "normal",
                                   "created_at": "2026-11-23T12:00:00Z"}),
                        );
                    }
                    let row = self
                        .tables
                        .get_mut("helm_proposals")
                        .unwrap()
                        .get_mut(&id)
                        .unwrap();
                    row["status"] = json!(status);
                    if let Some(code) = &fail {
                        row["result"] = json!({"error": code});
                        return Ok(json!({"proposal_id": id, "status": status, "error": code}));
                    }
                    Ok(json!({"proposal_id": id, "status": status, "result": {}}))
                }
                "draft-comms" => {
                    let id = Uuid::new_v4().to_string();
                    let to = body["to_address"].as_str().unwrap_or_default().to_owned();
                    let draft = json!({"id": id, "organization_id": org, "subject": "Thank you",
                        "body_en": "Thank you for the meeting.", "body_fr": "Merci pour la rencontre.",
                        "to_address": to, "channel": "email", "status": "draft", "origin": "helm",
                        "created_at": "2026-11-23T12:00:00Z"});
                    self.tables
                        .entry("comms_drafts".into())
                        .or_default()
                        .insert(id, draft.clone());
                    let words = if lang == "fr" { "Merci" } else { "Thank%20you" };
                    Ok(json!({"draft": draft, "mailto": format!("mailto:{to}?subject={words}")}))
                }
                "draft-document" => {
                    let (id, v) = (Uuid::new_v4().to_string(), Uuid::new_v4().to_string());
                    self.tables.entry("documents".into()).or_default().insert(
                        id.clone(),
                        json!({"id": id, "organization_id": org, "title": body["title"],
                               "status": "draft",
                               "kind": body["document_kind"].as_str().unwrap_or("other"),
                               "current_version_id": v,
                               "created_at": "2026-11-23T12:00:00Z"}),
                    );
                    self.tables
                        .entry("document_versions".into())
                        .or_default()
                        .insert(
                            v.clone(),
                            json!({"id": v, "organization_id": org, "document_id": id, "version": 1,
                               "content": "Welcome.", "created_at": "2026-11-23T12:00:00Z"}),
                        );
                    Ok(
                        json!({"document": {"id": id, "version_id": v, "title": body["title"],
                                           "status": "draft", "text": "Welcome."}}),
                    )
                }
                "draft-plan" => {
                    let id = Uuid::new_v4().to_string();
                    self.tables.entry("plans".into()).or_default().insert(
                        id.clone(),
                        json!({"id": id, "organization_id": org, "title": "Open the office",
                               "status": "proposed", "origin": "helm",
                               "created_at": "2026-11-23T12:00:00Z"}),
                    );
                    let steps = [("Sign the lease", 0), ("Hire a lead", 14)];
                    for (i, (t, d)) in steps.iter().enumerate() {
                        let sid = Uuid::new_v4().to_string();
                        self.tables.entry("plan_steps".into()).or_default().insert(
                            sid.clone(),
                            json!({"id": sid, "organization_id": org, "plan_id": id, "title": t,
                                   "offset_days": d, "position": i + 1}),
                        );
                    }
                    Ok(
                        json!({"plan": {"id": id, "title": "Open the office", "status": "proposed",
                        "steps": steps.iter().map(|(t, d)| json!({"title": t, "offset_days": d})).collect::<Vec<_>>()}}),
                    )
                }
                "review-memories" => Ok(json!({"memories": [
                    {"id": Uuid::new_v4().to_string(), "kind": "preference", "key": "meetings",
                     "value": "Mornings", "scope": "mine"}]})),
                "summary" => Ok(json!({"scope": body["scope"],
                    "stats": {"open_tasks": 0, "overdue_tasks": 0}, "intro": "No task is open.",
                    "source": "lines"})),
                _ => Err(CoreError::Rejected("unknown_kind".into())),
            }
        }

        fn owners(&self, org: &str) -> usize {
            self.tables["organization_members"]
                .values()
                .filter(|m| m["organization_id"] == json!(org) && m["role"] == json!("owner"))
                .count()
        }
    }

    impl Remote for Fake {
        fn domain(&self) -> &'static str {
            "ops"
        }
        fn request_code(&self, _: &str) -> Result<()> {
            Ok(())
        }
        fn verify_code(&self, email: &str, _: &str) -> Result<Session> {
            Ok(Session {
                access_token: "t".into(),
                refresh_token: "r".into(),
                expires_at: i64::MAX / 2,
                user_id: USER.into(),
                email: email.into(),
            })
        }
        fn get_user(&self, _: &str) -> Result<AuthUser> {
            Err(CoreError::Offline)
        }
        fn refresh(&self, _: &str) -> Result<Session> {
            Err(CoreError::SignedOut)
        }
        fn record_cash(&self, _: &str, _: &crate::ledger::PendingCash) -> Result<()> {
            Err(CoreError::Offline)
        }
        fn fetch_accounts(&self, _: &str) -> Result<Vec<crate::ledger::ServerAccount>> {
            Err(CoreError::Offline)
        }
        fn fetch_cash_events(
            &self,
            _: &str,
            _: u32,
        ) -> Result<Vec<crate::ledger::ServerCashEvent>> {
            Err(CoreError::Offline)
        }
        #[cfg(feature = "memory")]
        fn push_memory(
            &self,
            _: &str,
            _: &crate::memory::MemoryOp,
        ) -> Result<Option<crate::memory::MemoryReceipt>> {
            panic!("Ops has no personal memory vault")
        }
        #[cfg(feature = "memory")]
        fn fetch_memory_changes(
            &self,
            _: &str,
            _since_seq: i64,
            _: u32,
        ) -> Result<crate::memory::MemoryPull> {
            panic!("Ops has no personal memory vault")
        }
        #[cfg(feature = "checkin")]
        fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
            panic!("Ops has no check-ins")
        }
        #[cfg(feature = "checkin")]
        fn fetch_checkins(
            &self,
            _: &str,
            _: u32,
            _: &[String],
        ) -> Result<(
            Vec<crate::checkin::ServerCheckin>,
            Vec<crate::checkin::ServerCheckinState>,
        )> {
            panic!("Ops has no check-ins")
        }
        #[allow(clippy::too_many_lines)]
        fn rpc(&self, _: &str, name: &str, args: &Value) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            s.log.push(format!("rpc {name}"));
            let org = args["p_org"].as_str().unwrap_or_default().to_owned();
            let my_role = s
                .member(&org, USER)
                .and_then(|m| m["role"].as_str().map(str::to_owned));
            if name == "ops_row_sync_write" {
                s.row_sync_calls += 1;
                let fail = s.row_sync_fail_call == Some(s.row_sync_calls);
                if fail && !s.row_sync_fail_after {
                    s.row_sync_fail_call = None;
                    return Err(CoreError::Offline);
                }
                let out = s.row_sync_write(args);
                if fail && out.is_ok() {
                    s.row_sync_fail_call = None;
                    return Err(CoreError::Offline);
                }
                return out;
            }
            if matches!(name, "ops_memberships" | "ops_team") && s.object_reads.contains(name) {
                return Ok(json!({}));
            }
            if matches!(name, "ops_memberships" | "ops_team") && s.malformed_rows.contains(name) {
                return Ok(json!([{"organization_id": "dddddddd-0000-4000-8000-0000000000aa"}]));
            }
            match name {
                "ops_claim_invitations" => {
                    s.claimed += 1;
                    Ok(json!(0))
                }
                "ops_memberships" => {
                    let rows: Vec<Value> = s
                        .tables
                        .get("organization_members")
                        .into_iter()
                        .flat_map(BTreeMap::values)
                        .filter(|m| m["user_id"] == json!(USER))
                        .map(|m| {
                            let org = m["organization_id"].as_str().unwrap();
                            let expired = m["access_expires_at"]
                                .as_str()
                                .and_then(|t| OffsetDateTime::parse(t, &Rfc3339).ok())
                                .is_some_and(|t| t <= OffsetDateTime::now_utc());
                            let p = s.org_profiles.get(org).cloned().unwrap_or_default();
                            let p = |k: &str, d: &str| {
                                if expired {
                                    json!("")
                                } else {
                                    p.get(k).cloned().unwrap_or_else(|| json!(d))
                                }
                            };
                            json!({"organization_id": org, "member_id": m["id"], "name": s.orgs[org],
                                   "legal_name": p("legal_name", ""), "country": p("country", "CA"),
                                   "default_locale": p("default_locale", "en"), "role": m["role"],
                                   "granted_modules": m["granted_modules"],
                                   "access_expires_at": m["access_expires_at"], "expired": expired,
                                   "closing": s.closing.contains_key(org),
                                   "purge_after": s.closing.get(org),
                                   "agent_ceiling": {}})
                        })
                        .collect();
                    Ok(Value::Array(rows))
                }
                "ops_create_org" => {
                    let id = Uuid::new_v4().to_string();
                    s.orgs
                        .insert(id.clone(), args["p_name"].as_str().unwrap().to_owned());
                    s.add_member(&id, USER, "owner");
                    Ok(json!({"id": id}))
                }
                "ops_set_role" => {
                    if !matches!(my_role.as_deref(), Some("owner" | "admin")) {
                        return Ok(json!({"error": "not_allowed"}));
                    }
                    let user = args["p_user"].as_str().unwrap();
                    let Some(them) = s.member(&org, user) else {
                        return Ok(json!({"error": "not_found"}));
                    };
                    if them["role"] == json!("owner")
                        && args["p_role"] != json!("owner")
                        && s.owners(&org) <= 1
                    {
                        return Ok(json!({"error": "last_owner"}));
                    }
                    let id = them["id"].as_str().unwrap().to_owned();
                    let row = s
                        .tables
                        .get_mut("organization_members")
                        .unwrap()
                        .get_mut(&id)
                        .unwrap();
                    row["role"] = args["p_role"].clone();
                    row["granted_modules"] = args["p_modules"].clone();
                    row["access_expires_at"] = args["p_access_expires_at"].clone();
                    Ok(json!({}))
                }
                "ops_remove_member" => {
                    let user = args["p_user"].as_str().unwrap();
                    let Some(them) = s.member(&org, user) else {
                        return Ok(json!({"error": "not_found"}));
                    };
                    if them["role"] == json!("owner") && s.owners(&org) <= 1 {
                        return Ok(json!({"error": "last_owner"}));
                    }
                    s.tables
                        .get_mut("organization_members")
                        .unwrap()
                        .remove(them["id"].as_str().unwrap());
                    Ok(json!({}))
                }
                "ops_leave_org" => {
                    let Some(me) = s.member(&org, USER) else {
                        return Ok(json!({"error": "not_a_member"}));
                    };
                    if me["role"] == json!("owner") && s.owners(&org) <= 1 {
                        return Ok(json!({"error": "last_owner"}));
                    }
                    s.tables
                        .get_mut("organization_members")
                        .unwrap()
                        .remove(me["id"].as_str().unwrap());
                    Ok(json!({}))
                }
                "ops_team" => {
                    let expired = s.member(&org, USER).is_none_or(|m| {
                        m["access_expires_at"]
                            .as_str()
                            .and_then(|t| OffsetDateTime::parse(t, &Rfc3339).ok())
                            .is_some_and(|t| t <= OffsetDateTime::now_utc())
                    });
                    if expired {
                        return Ok(json!([]));
                    }
                    let rows: Vec<Value> = s.tables["organization_members"]
                        .values()
                        .filter(|m| m["organization_id"] == json!(org))
                        .map(|m| {
                            let user = m["user_id"].as_str().unwrap_or_default();
                            let name = s
                                .tables
                                .get("profiles")
                                .and_then(|p| p.get(user))
                                .and_then(|p| p["display_name"].as_str())
                                .unwrap_or_default();
                            json!({"member_id": m["id"], "user_id": user, "email": s.email_of(user),
                                   "display_name": name, "role": m["role"],
                                   "granted_modules": m["granted_modules"],
                                   "access_expires_at": m["access_expires_at"],
                                   "joined_at": m["joined_at"]})
                        })
                        .collect();
                    Ok(Value::Array(rows))
                }
                "ops_invite" => {
                    if !matches!(my_role.as_deref(), Some("owner" | "admin")) {
                        return Ok(json!({"error": "not_allowed"}));
                    }
                    let email = args["p_email"].as_str().unwrap_or_default().to_owned();
                    let taken = s
                        .tables
                        .get("org_invites")
                        .into_iter()
                        .flat_map(BTreeMap::values)
                        .any(|i| i["organization_id"] == json!(org) && i["email"] == json!(email));
                    if taken {
                        return Ok(json!({"error": "already_invited"}));
                    }
                    let id = Uuid::new_v4().to_string();
                    s.tables.entry("org_invites".into()).or_default().insert(
                        id.clone(),
                        json!({"id": id, "organization_id": org, "email": email,
                               "role": args["p_role"], "granted_modules": args["p_modules"],
                               "access_expires_at": args["p_access_expires_at"],
                               "invited_by": USER}),
                    );
                    Ok(json!({"id": id}))
                }
                "ops_update_org" => {
                    if !matches!(my_role.as_deref(), Some("owner" | "admin")) {
                        return Ok(json!({"error": "not_allowed"}));
                    }
                    if let Some(name) = args["p_name"].as_str() {
                        s.orgs.insert(org.clone(), name.to_owned());
                    }
                    let p = s
                        .org_profiles
                        .entry(org.clone())
                        .or_insert_with(|| json!({}));
                    for (k, a) in [
                        ("legal_name", "p_legal_name"),
                        ("country", "p_country"),
                        ("default_locale", "p_default_locale"),
                    ] {
                        if !args[a].is_null() {
                            p[k] = args[a].clone();
                        }
                    }
                    Ok(json!({}))
                }
                "ops_record_export" => {
                    s.exports += 1;
                    Ok(json!({}))
                }
                "ops_close_org" => {
                    if my_role.as_deref() != Some("owner") {
                        return Ok(json!({"error": "not_allowed"}));
                    }
                    if s.closing.contains_key(&org) {
                        return Ok(json!({"error": "already_closing"}));
                    }
                    let typed = args["p_confirm_name"].as_str().unwrap_or_default();
                    if typed.trim().to_lowercase() != s.orgs[&org].to_lowercase() {
                        return Ok(json!({"error": "wrong_name"}));
                    }
                    s.closing.insert(org, "2026-12-23T12:00:00Z".into());
                    Ok(json!({"purge_after": "2026-12-23T12:00:00Z"}))
                }
                "ops_cancel_close" => {
                    if my_role.as_deref() != Some("owner") {
                        return Ok(json!({"error": "not_allowed"}));
                    }
                    if s.closing.remove(&org).is_none() {
                        return Ok(json!({"error": "not_closing"}));
                    }
                    Ok(json!({}))
                }
                "ops_move_plan_step" => {
                    let step = args["p_step"].as_str().unwrap_or_default().to_owned();
                    let Some(plan) = s
                        .tables
                        .get("plan_steps")
                        .and_then(|t| t.get(&step))
                        .map(|r| r["plan_id"].clone())
                    else {
                        return Ok(json!({"error": "not_found"}));
                    };
                    let steps = s.tables.get_mut("plan_steps").unwrap();
                    let mut others: Vec<(i64, String)> = steps
                        .values()
                        .filter(|r| r["plan_id"] == plan && r["id"] != json!(step))
                        .map(|r| {
                            (
                                r["position"].as_i64().unwrap_or(0),
                                r["id"].as_str().unwrap().to_owned(),
                            )
                        })
                        .collect();
                    others.sort();
                    let at = args["p_position"].as_u64().unwrap_or(0);
                    if at < 1 || at > others.len() as u64 + 1 {
                        return Ok(json!({"error": "bad_position"}));
                    }
                    let mut order: Vec<String> = others.into_iter().map(|(_, id)| id).collect();
                    order.insert(usize::try_from(at - 1).unwrap(), step);
                    for (i, id) in order.iter().enumerate() {
                        steps.get_mut(id).unwrap()["position"] = json!(i + 1);
                    }
                    Ok(json!({}))
                }
                "ops_start_workflow" => {
                    let wf = args["p_workflow"].as_str().unwrap_or_default().to_owned();
                    let Some(w) = s.tables.get("workflows").and_then(|t| t.get(&wf)).cloned()
                    else {
                        return Ok(json!({"error": "not_found"}));
                    };
                    if w["active"] != json!(true) {
                        return Ok(json!({"error": "workflow_paused"}));
                    }
                    let steps = w["steps"].as_array().cloned().unwrap_or_default();
                    if steps.is_empty() {
                        return Ok(json!({"error": "no_steps"}));
                    }
                    let org = w["organization_id"].clone();
                    let run = Uuid::new_v4().to_string();
                    s.tables.entry("workflow_runs".into()).or_default().insert(
                        run.clone(),
                        json!({"id": run, "organization_id": org, "workflow_id": wf,
                               "status": "done", "fired_at": "2026-11-23T12:00:00Z",
                               "subject_type": args["p_subject_type"],
                               "subject_id": args["p_subject_id"], "created_by": USER}),
                    );
                    for step in steps {
                        let id = Uuid::new_v4().to_string();
                        s.tables.entry("tasks".into()).or_default().insert(
                            id.clone(),
                            json!({"id": id, "organization_id": org, "title": step["title"],
                                   "status": "open", "priority": "normal",
                                   "source_type": "workflow_run", "source_id": run,
                                   "created_at": "2026-11-23T12:00:00Z"}),
                        );
                    }
                    Ok(json!({"id": run}))
                }
                _ => Err(CoreError::Rejected("unknown".into())),
            }
        }
        fn call_function(&self, _: &str, name: &str, body: &Value) -> Result<Value> {
            assert_eq!(name, "ops-ai", "Helm's server is ops-ai");
            self.0.lock().unwrap().helm(body)
        }
        fn get_rows(&self, _: &str, path: &str) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            let table = table_of(path);
            s.log.push(format!("get {table}"));
            s.read_paths.push(path.to_owned());
            if s.object_reads.contains(&table) {
                return Ok(json!({}));
            }
            if table == "organizations" {
                let ids = path
                    .split("id=in.(")
                    .nth(1)
                    .and_then(|rest| rest.split(')').next())
                    .unwrap_or_default()
                    .split(',')
                    .filter(|id| !id.is_empty())
                    .take(1000)
                    .map(|id| json!({"id": id, "agent_ceiling": {}}))
                    .collect();
                return Ok(Value::Array(ids));
            }
            let org = param(path, "organization_id").unwrap().to_owned();
            s.backfill_row_sync(&table);
            let after = path
                .split(['?', '&'])
                .find_map(|p| p.strip_prefix("id=gt."))
                .unwrap_or_default()
                .to_owned();
            let limit = path
                .split(['?', '&'])
                .find_map(|p| p.strip_prefix("limit="))
                .and_then(|n| n.parse::<usize>().ok())
                .unwrap_or(usize::MAX);
            Ok(Value::Array(s.tables.get(&table).map_or_else(
                Vec::new,
                |rows| {
                    let mut page: Vec<Value> = rows
                        .values()
                        .filter(|r| r["organization_id"] == json!(org))
                        .filter(|r| {
                            after.is_empty()
                                || r["id"].as_str().unwrap_or_default() > after.as_str()
                        })
                        .filter(|r| param(path, "id").is_none_or(|id| r["id"].as_str() == Some(id)))
                        .cloned()
                        .collect();
                    page.sort_by(|a, b| a["id"].as_str().cmp(&b["id"].as_str()));
                    page.into_iter().take(limit.min(500)).collect()
                },
            )))
        }
        fn delete_rows(&self, _: &str, path: &str) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            let table = table_of(path);
            s.log.push(format!("delete {table}"));
            assert!(
                param(path, "organization_id").is_some(),
                "a delete is scoped to the organization"
            );
            let id = param(path, "id").unwrap().to_owned();
            if let Some(rows) = s.tables.get_mut(&table) {
                rows.remove(&id);
            }
            Ok(())
        }
        fn upsert_member_row(&self, _: &str, table: &str, _: &str, row: &Value) -> Result<()> {
            self.write("upsert", table, row)
        }
        fn insert_member_row(&self, _: &str, table: &str, row: &Value) -> Result<()> {
            if let Some(id) = row["id"].as_str()
                && self
                    .0
                    .lock()
                    .unwrap()
                    .tables
                    .get(table)
                    .is_some_and(|rows| rows.contains_key(id))
            {
                return Err(CoreError::Rejected("23505".into()));
            }
            self.write("insert", table, row)
        }
        fn patch_rows(&self, _: &str, path: &str, fields: &Value) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            let table = table_of(path);
            s.log.push(format!("patch {table}"));
            s.patches.push((table.clone(), fields.clone()));
            if let Some((t, code)) = &s.refuse
                && *t == table
            {
                return Err(CoreError::Rejected(code.clone()));
            }
            let id = param(path, "id").unwrap().to_owned();
            if let Some(row) = s.tables.get_mut(&table).and_then(|r| r.get_mut(&id))
                && let (Some(row), Some(f)) = (row.as_object_mut(), fields.as_object())
            {
                for (k, v) in f {
                    row.insert(k.clone(), v.clone());
                }
            }
            if table == "plans" && fields.get("status") == Some(&json!("active")) {
                if let Some(row) = s.tables.get_mut("plans").and_then(|rows| rows.get_mut(&id)) {
                    row["activated_at"] = json!("2026-11-23T12:00:00Z");
                }
                // Migration 0011's trigger: activation and its derived tasks
                // are one database transaction; missing steps only.
                let Some(plan) = s
                    .tables
                    .get("plans")
                    .and_then(|rows| rows.get(&id))
                    .cloned()
                else {
                    return Ok(());
                };
                let org = plan["organization_id"]
                    .as_str()
                    .unwrap_or_default()
                    .to_owned();
                let start = plan["activation_start"]
                    .as_str()
                    .unwrap_or_default()
                    .to_owned();
                let steps: Vec<Value> = s.tables.get("plan_steps").map_or_default(|rows| {
                    rows.values()
                        .filter(|st| st["plan_id"] == json!(id))
                        .cloned()
                        .collect()
                });
                for step in steps {
                    let step_id = step["id"].as_str().unwrap_or_default().to_owned();
                    let exists = s.tables.get("tasks").is_some_and(|rows| {
                        rows.values().any(|t| {
                            t["source_type"] == json!("plan_step")
                                && t["source_id"] == json!(step_id)
                        })
                    });
                    if exists {
                        continue;
                    }
                    let due = day(Some(&start)).unwrap().unwrap()
                        + time::Duration::days(step["offset_days"].as_i64().unwrap_or_default());
                    let task = Uuid::new_v4().to_string();
                    s.tables.entry("tasks".into()).or_default().insert(
                        task.clone(),
                        json!({"id": task, "organization_id": org, "title": step["title"],
                               "assignee_member_id": step["default_assignee_member_id"],
                               "due_at": instant(Some(&day_text(due))).unwrap(),
                               "status": "open", "priority": "normal",
                               "source_type": "plan_step", "source_id": step_id,
                               "recurrence": null, "links": [],
                               "created_at": "2026-11-23T12:00:00Z"}),
                    );
                }
            }
            Ok(())
        }
    }

    impl Fake {
        fn write(&self, how: &str, table: &str, row: &Value) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            s.log.push(format!("{how} {table}"));
            if let Some((t, code)) = &s.refuse
                && t == table
            {
                return Err(CoreError::Rejected(code.clone()));
            }
            for c in ["created_by", "created_at", "updated_at"] {
                assert!(row.get(c).is_none(), "{c} is the server's ({table})");
            }
            if table == "documents" {
                for c in ["current_version_id", "content_hash"] {
                    assert!(row.get(c).is_none(), "{c} follows the version trigger");
                }
            }
            s.sent.push((table.to_owned(), row.clone()));
            let id = row["id"]
                .as_str()
                .map_or_else(|| Uuid::new_v4().to_string(), str::to_owned);
            let mut row = row.clone();
            if table == "document_versions" {
                // Migration 0011's numbering trigger: the server gives the
                // next number, never trusting the client's collision-prone one.
                let org = row["organization_id"]
                    .as_str()
                    .unwrap_or_default()
                    .to_owned();
                let document = row["document_id"].as_str().unwrap_or_default().to_owned();
                let given = row["version_no"].as_i64().unwrap_or(1);
                let next = s.tables.get("document_versions").map_or(1, |rows| {
                    rows.values()
                        .filter(|v| {
                            v["organization_id"] == json!(org)
                                && v["document_id"] == json!(document)
                        })
                        .filter_map(|v| v["version_no"].as_i64())
                        .max()
                        .unwrap_or(0)
                        + 1
                });
                row["version_no"] = json!(next);
                let default_path = format!("{org}/{document}/v{given}");
                if row["storage_path"] == json!(default_path) {
                    row["storage_path"] = json!(format!("{org}/{document}/v{next}"));
                }
            }
            if table == "approvals" {
                // `ops_approvals_guard`: the requester is the caller.
                let org = row["organization_id"]
                    .as_str()
                    .unwrap_or_default()
                    .to_owned();
                row["requested_by_member_id"] = s
                    .member(&org, USER)
                    .map_or(Value::Null, |m| m["id"].clone());
            }
            row["id"] = json!(id);
            row["created_by"] = json!(USER);
            row["created_at"] = json!("2026-11-23T12:00:00Z");
            let version_derives = table == "document_versions";
            let document = row["document_id"].as_str().unwrap_or_default().to_owned();
            let version_id = id.clone();
            let version_hash = row.get("content_hash").cloned().unwrap_or(Value::Null);
            s.tables
                .entry(table.into())
                .or_default()
                .insert(id.clone(), row);
            if Server::compare_table(table) {
                s.stamp_row_sync(table, &id);
            }
            if version_derives {
                // The same transaction files the new immutable version as the
                // document's current one.
                if let Some(d) = s
                    .tables
                    .get_mut("documents")
                    .and_then(|rows| rows.get_mut(&document))
                {
                    d["current_version_id"] = json!(version_id);
                    d["content_hash"] = version_hash;
                }
            }
            Ok(())
        }
    }

    pub(crate) fn core(fake: &Fake) -> Core {
        let core = Core::with_store(
            Store::open_in_memory(&[7; 32]).unwrap(),
            Box::new(fake.clone()),
        );
        core.verify_code("ada@maple.ca", "123456").unwrap();
        core
    }

    /// A signed-in owner of a new organization, `Maple`.
    pub(crate) fn org(fake: &Fake) -> (Core, String) {
        let core = core(fake);
        core.ops().ops_create_organization("Maple").unwrap();
        let org = core
            .ops()
            .ops_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        (core, org)
    }

    /// The member's role changes on the server; the door reads it.
    pub(crate) fn become_(
        core: &Core,
        fake: &Fake,
        org: &str,
        role: &str,
        modules: &[&str],
        expires: Option<&str>,
    ) {
        fake.0.lock().unwrap().set_me(org, role, modules, expires);
        core.ops().ops_door().unwrap();
    }

    pub(crate) fn refused<T: std::fmt::Debug>(r: Result<T>) -> String {
        match r {
            Err(CoreError::InvalidOps(c)) => c,
            other => panic!("{other:?}"),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::testkit::*;
    use super::*;
    use crate::ops_finance::{OpsEntity, OpsMovement};
    use crate::ops_relationships::{OpsCompany, OpsOpportunity};
    use crate::ops_work::{OpsPlan, OpsPlanStep, OpsTask};

    fn m(role: &str, modules: &[&str], expires: Option<&str>) -> OpsMembership {
        OpsMembership {
            organization_id: "o".into(),
            name: "Maple".into(),
            role: role.into(),
            granted_modules: modules.iter().map(|s| (*s).to_owned()).collect(),
            access_expires_at: expires.map(str::to_owned),
            expired: false,
            ..Default::default()
        }
    }

    /// `rwd` per module in `OPS_MODULES` order, as `DATA_MODEL.md`'s table.
    fn reach(m: &OpsMembership) -> String {
        OPS_MODULES
            .iter()
            .map(|x| {
                format!(
                    "{}{}{}",
                    if m.reaches(x) { 'r' } else { '-' },
                    if m.writes(x) { 'w' } else { '-' },
                    if m.deletes(x) { 'd' } else { '-' }
                )
            })
            .collect::<Vec<_>>()
            .join(" ")
    }

    #[test]
    fn reach_is_the_servers_per_role_grant_and_window() {
        for (role, want) in [
            ("owner", "rwd rwd rwd rwd rwd"),
            ("admin", "rwd rwd rwd rwd rwd"),
            ("manager", "rwd rwd rwd rw- rw-"),
            ("professional", "rw- rw- rw- rw- rw-"),
            ("member", "rw- rw- rw- r-- r--"),
            ("viewer", "r-- r-- r-- r-- r--"),
        ] {
            assert_eq!(reach(&m(role, &[], None)), want, "{role}");
        }
        // A consultant reads and drafts in the granted modules only, never deletes.
        assert_eq!(
            reach(&m("consultant", &["relationships", "governance"], None)),
            "rw- --- --- --- rw-"
        );
        // Past the window, nothing; before it, the role's reach.
        assert_eq!(
            reach(&m("admin", &[], Some("2020-01-01T00:00:00Z"))),
            "--- --- --- --- ---"
        );
        assert_eq!(
            reach(&m("member", &[], Some("2999-01-01T00:00:00Z"))),
            "rw- rw- rw- r-- r--"
        );
        let mut flagged = m("owner", &[], None);
        flagged.expired = true;
        assert!(!flagged.reaches("work") && !flagged.manages());
        // An entity and a party: either finance or governance reaches them.
        let gov = m("consultant", &["governance"], None);
        assert!(kind_reads(&gov, Kind::Entity) && kind_writes(&gov, Kind::Party));
        assert!(!kind_reads(&gov, Kind::Account) && !kind_deletes(&gov, Kind::Entity));
        assert!(!kind_reads(&m("member", &[], None), Kind::AuditEvent));
        assert!(kind_reads(&m("admin", &[], None), Kind::AuditEvent));
        assert!(!kind_writes(&m("owner", &[], None), Kind::WorkflowRun));
        assert!(!kind_deletes(&m("owner", &[], None), Kind::DocumentVersion));
    }

    #[test]
    fn the_door_makes_an_organization_and_its_creator_owns_it() {
        let fake = Fake::default();
        let core = core(&fake);
        assert_eq!(core.ops().ops_door().unwrap(), OpsDoor::NeedsOrganization);
        assert_eq!(
            refused(core.ops().ops_create_organization("  ")),
            "blank_name"
        );
        assert_eq!(
            refused(core.ops().ops_create_organization(&"x".repeat(201))),
            "too_long"
        );
        let OpsDoor::Member(all) = core
            .ops()
            .ops_create_organization(" Érable & Cie ")
            .unwrap()
        else {
            panic!()
        };
        assert_eq!(all.len(), 1);
        assert_eq!(all[0].name, "Érable & Cie");
        assert_eq!(all[0].role, "owner");
        assert!(all[0].manages());
        assert!(fake.0.lock().unwrap().claimed >= 1);
        // The team was read, and the member's own id with it.
        let team = core.ops().ops_team().unwrap();
        assert_eq!(team.len(), 1);
        assert_eq!(team[0].user_id, USER);
        assert_eq!(
            core.ops().ops_my_member_id().unwrap().as_deref(),
            Some(team[0].id.as_str())
        );
        // The last owner stays.
        assert_eq!(refused(core.ops().ops_leave_organization()), "last_owner");
        assert_eq!(
            refused(
                core.ops()
                    .set_ops_active_organization(&Uuid::new_v4().to_string())
            ),
            "not_a_member"
        );
    }

    #[test]
    fn owners_and_admins_manage_the_team_and_the_rules_hold_before_the_call() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let mo = fake.0.lock().unwrap().add_member(&org, OTHER, "member");
        core.ops().ops_door().unwrap();
        assert_eq!(core.ops().ops_team().unwrap().len(), 2);
        let none: &[String] = &[];
        assert_eq!(
            refused(core.ops().ops_set_role(OTHER, "boss", none, None)),
            "bad_role"
        );
        assert_eq!(
            refused(core.ops().ops_set_role(OTHER, "consultant", none, None)),
            "bad_modules"
        );
        assert_eq!(
            refused(
                core.ops()
                    .ops_set_role(OTHER, "member", &["work".to_owned()], None)
            ),
            "bad_modules"
        );
        assert_eq!(
            refused(
                core.ops()
                    .ops_set_role(OTHER, "consultant", &["payroll".to_owned()], None)
            ),
            "bad_modules"
        );
        assert_eq!(
            refused(
                core.ops()
                    .ops_set_role(OTHER, "owner", none, Some("2027-01-01T00:00:00Z"))
            ),
            "bad_expiry"
        );
        core.ops()
            .ops_set_role(
                OTHER,
                "consultant",
                &["finance".to_owned()],
                Some("2027-01-01"),
            )
            .unwrap();
        let them = core
            .ops()
            .ops_team()
            .unwrap()
            .into_iter()
            .find(|t| t.id == mo)
            .unwrap();
        assert_eq!(them.role, "consultant");
        assert_eq!(them.granted_modules, vec!["finance"]);
        assert_eq!(
            them.access_expires_at.as_deref(),
            Some("2027-01-01T12:00:00Z")
        );
        // The server's last-owner rule comes back as the code.
        assert_eq!(
            refused(core.ops().ops_set_role(USER, "admin", none, None)),
            "last_owner"
        );
        core.ops().ops_remove_member(OTHER).unwrap();
        assert_eq!(core.ops().ops_team().unwrap().len(), 1);
        // A member manages nothing: refused before any call.
        become_(&core, &fake, &org, "member", &[], None);
        let before = fake.0.lock().unwrap().log.len();
        assert_eq!(refused(core.ops().ops_remove_member(OTHER)), "not_allowed");
        assert_eq!(
            refused(core.ops().ops_invite("x@y.ca", "member", none, None)),
            "not_allowed"
        );
        assert_eq!(fake.0.lock().unwrap().log.len(), before);
    }

    #[test]
    fn invitations_are_a_role_and_a_window_and_nothing_is_sent() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let none: &[String] = &[];
        assert_eq!(
            refused(core.ops().ops_invite("not an email", "member", none, None)),
            "bad_email"
        );
        assert_eq!(
            refused(core.ops().ops_invite("a@b.ca", "owner", none, None)),
            "bad_role"
        );
        assert_eq!(
            refused(core.ops().ops_invite("a@b.ca", "consultant", none, None)),
            "bad_modules"
        );
        assert_eq!(
            refused(core.ops().ops_invite("ADA@maple.ca", "member", none, None)),
            "already_member"
        );
        let id = core
            .ops()
            .ops_invite(
                " Cora@Advisors.CA ",
                "consultant",
                &["governance".to_owned()],
                None,
            )
            .unwrap();
        {
            let s = fake.0.lock().unwrap();
            assert!(s.log.contains(&"rpc ops_invite".to_owned()));
            assert!(
                !s.log
                    .iter()
                    .any(|l| l.contains("org_invites") && l.starts_with("insert"))
            );
            let inv = &s.tables["org_invites"][&id];
            assert_eq!(inv["email"], json!("cora@advisors.ca"));
            assert_eq!(inv["invited_by"], json!(USER));
        }
        assert_eq!(
            refused(
                core.ops()
                    .ops_invite("cora@advisors.ca", "viewer", none, None)
            ),
            "already_invited"
        );
        // The note for the inviter's own mail, in their language; nothing sent.
        let before = fake.0.lock().unwrap().log.len();
        let en = core
            .ops()
            .ops_invitation_mailto("Cora@Advisors.ca", "consultant", "en")
            .unwrap();
        assert_eq!(
            en,
            format!(
                "mailto:cora@advisors.ca?subject=Join%20Maple%20on%20Dutiva%20Ops&body={}",
                encode_mailto(&format!(
                    "You are invited to Maple on Dutiva Ops as a consultant. Sign in at \
                     {OPS_SIGN_IN_URL} with this email address (cora@advisors.ca); the \
                     invitation waits for you there."
                ))
            )
        );
        let fr = core
            .ops()
            .ops_invitation_mailto("cora@advisors.ca", "viewer", "fr")
            .unwrap();
        assert!(fr.contains(&encode_mailto("comme lecteur")));
        assert!(fr.contains(&encode_mailto(OPS_SIGN_IN_URL)));
        assert!(fr.contains("subject=Joignez-vous%20%C3%A0%20Maple"));
        assert_eq!(fake.0.lock().unwrap().log.len(), before);
        assert_eq!(
            refused(core.ops().ops_invitation_mailto("cora", "member", "en")),
            "bad_email"
        );
        assert_eq!(
            refused(core.ops().ops_invitation_mailto("a@b.ca", "owner", "en")),
            "bad_role"
        );
    }

    #[test]
    fn the_door_names_the_member_and_the_team_names_everyone() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let mo = fake.0.lock().unwrap().add_member(&org, OTHER, "member");
        fake.0
            .lock()
            .unwrap()
            .emails
            .insert(OTHER.into(), "mo@maple.ca".into());
        fake.0.lock().unwrap().log.clear();
        core.ops().ops_door().unwrap();
        let m = core.ops().ops_active_membership().unwrap().unwrap();
        let me = fake.0.lock().unwrap().member(&org, USER).unwrap()["id"]
            .as_str()
            .unwrap()
            .to_owned();
        // The member's id comes with the door, the team through ops_team.
        assert_eq!(m.member_id, me);
        assert_eq!(core.ops().ops_my_member_id().unwrap(), Some(me));
        assert_eq!(
            (
                m.country.as_str(),
                m.default_locale.as_str(),
                m.legal_name.as_str()
            ),
            ("CA", "en", "")
        );
        {
            let log = &fake.0.lock().unwrap().log;
            assert!(log.contains(&"rpc ops_team".to_owned()));
            assert!(!log.contains(&"get organization_members".to_owned()));
        }
        let them = core
            .ops()
            .ops_team()
            .unwrap()
            .into_iter()
            .find(|t| t.id == mo)
            .unwrap();
        assert_eq!(
            (them.email.as_str(), them.display_name.as_str()),
            ("mo@maple.ca", "")
        );
        // A name the member gives themselves, seen by the team.
        assert_eq!(
            refused(core.ops().ops_set_display_name(&"x".repeat(121))),
            "too_long"
        );
        core.ops().ops_set_display_name("  Ada Lovelace ").unwrap();
        let mine = core
            .ops()
            .ops_team()
            .unwrap()
            .into_iter()
            .find(|t| t.user_id == USER)
            .unwrap();
        assert_eq!(
            (mine.email.as_str(), mine.display_name.as_str()),
            ("ada@maple.ca", "Ada Lovelace")
        );
        // Expired, the team leaves the device.
        become_(
            &core,
            &fake,
            &org,
            "member",
            &[],
            Some("2020-01-01T00:00:00Z"),
        );
        assert_eq!(core.ops().ops_team().unwrap().len(), 0);
    }

    #[test]
    fn owners_and_admins_edit_the_organizations_profile() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        assert_eq!(
            refused(
                core.ops()
                    .ops_update_organization(Some("  "), None, None, None)
            ),
            "blank_name"
        );
        assert_eq!(
            refused(
                core.ops()
                    .ops_update_organization(None, None, Some("Canada"), None)
            ),
            "bad_country"
        );
        assert_eq!(
            refused(
                core.ops()
                    .ops_update_organization(None, None, None, Some("de"))
            ),
            "bad_locale"
        );
        assert_eq!(
            refused(
                core.ops()
                    .ops_update_organization(None, Some(&"x".repeat(301)), None, None)
            ),
            "too_long"
        );
        core.ops()
            .ops_update_organization(
                Some(" Érable & Cie "),
                Some("Érable et Compagnie inc."),
                Some("ca"),
                Some("fr"),
            )
            .unwrap();
        let m = core.ops().ops_active_membership().unwrap().unwrap();
        assert_eq!(
            (
                m.name.as_str(),
                m.legal_name.as_str(),
                m.country.as_str(),
                m.default_locale.as_str()
            ),
            ("Érable & Cie", "Érable et Compagnie inc.", "CA", "fr")
        );
        // A None keeps the field.
        core.ops()
            .ops_update_organization(Some("Maple"), None, None, None)
            .unwrap();
        let m = core.ops().ops_active_membership().unwrap().unwrap();
        assert_eq!((m.name.as_str(), m.country.as_str()), ("Maple", "CA"));
        become_(&core, &fake, &org, "manager", &[], None);
        let before = fake.0.lock().unwrap().log.len();
        assert_eq!(
            refused(
                core.ops()
                    .ops_update_organization(Some("Mine"), None, None, None)
            ),
            "not_allowed"
        );
        assert_eq!(fake.0.lock().unwrap().log.len(), before);
    }

    #[test]
    fn the_servers_refusals_read_as_the_cores_codes() {
        for (server, core_code) in [
            ("currency_in_use", "currency_fixed"),
            ("back_to_draft", "bad_status"),
            ("approval_starts_pending", "bad_status"),
            ("proposal_transition", "bad_status"),
            ("approval_subject_fixed", "immutable"),
            ("called_follows_calls", "immutable"),
            ("organization_fixed", "bad_organization"),
            ("23505", "duplicate"),
            ("23503", "not_found"),
            ("23514", "bad_value"),
            ("42501", "not_allowed"),
            ("not_a_member", "not_allowed"),
            ("terminal_stage", "terminal_stage"),
            ("filing_status_by_sweep", "filing_status_by_sweep"),
            ("over_committed", "over_committed"),
            ("wrong_currency", "wrong_currency"),
            ("entity_cycle", "entity_cycle"),
            ("approval_decided", "approval_decided"),
        ] {
            assert_eq!(refusal_code(server), core_code, "{server}");
        }
    }

    #[test]
    #[allow(clippy::too_many_lines)]
    fn the_record_kinds_and_their_titles_are_the_cores() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let ops = core.ops();
        let kinds = ops.ops_record_kinds().unwrap();
        let k = |t: &str| kinds.iter().find(|k| k.table == t).unwrap().clone();
        assert_eq!(k("finance_entities").modules, vec!["finance", "governance"]);
        assert_eq!(k("finance_entities").kind, "entity");
        assert!(k("crm_companies").linkable && !k("crm_companies").approvable);
        assert!(k("gov_filings").linkable && k("gov_filings").approvable);
        assert!(!k("document_versions").linkable);
        assert_eq!(k("document_versions").reach, vec!["read", "write"]);
        assert_eq!(k("workflow_runs").reach, vec!["read"]);
        assert_eq!(k("crm_companies").reach, vec!["read", "write", "delete"]);
        assert!(!kinds.iter().any(|k| k.table == "organization_members"));
        assert_eq!(
            kinds.iter().filter(|k| k.linkable).count(),
            crate::ops_records::OPS_LINKABLE.len()
        );
        assert_eq!(
            kinds.iter().filter(|k| k.approvable).count(),
            crate::ops_work::OPS_APPROVAL_SUBJECTS.len()
        );
        let party = ops
            .ops_save_party(&crate::ops_finance::OpsParty {
                name: "North Fund".into(),
                party_type: "investor".into(),
                ..Default::default()
            })
            .unwrap();
        let entity = ops
            .ops_save_entity(&OpsEntity {
                legal_name: "Maple Holdings".into(),
                ..Default::default()
            })
            .unwrap();
        let commitment = ops
            .ops_save_commitment(&crate::ops_finance::OpsCommitment {
                party_id: party.clone(),
                entity_id: entity.clone(),
                committed: "250000".into(),
                currency: "CAD".into(),
                ..Default::default()
            })
            .unwrap();
        let account = ops
            .ops_save_account(&crate::ops_finance::OpsAccount {
                entity_id: entity.clone(),
                name: "Operating".into(),
                ..Default::default()
            })
            .unwrap();
        let movement = ops
            .ops_save_movement(&OpsMovement {
                account_id: account,
                amount: "1 500,50".into(),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            core.ops()
                .ops_record_title("finance_commitments", &commitment)
                .unwrap()
                .as_deref(),
            Some("North Fund")
        );
        assert_eq!(
            core.ops()
                .ops_record_title("finance_movements", &movement)
                .unwrap()
                .as_deref(),
            Some("1500.50 CAD")
        );
        assert_eq!(
            ops.ops_records_of("finance_entities").unwrap(),
            vec![OpsRecordRef {
                id: entity.clone(),
                title: "Maple Holdings".into()
            }]
        );
        let approval = ops
            .ops_request_approval("finance_commitments", &commitment, "")
            .unwrap();
        assert_eq!(
            ops.ops_record_title("approvals", &approval).unwrap(),
            None,
            "an approval names its subject"
        );
        assert_eq!(
            ops.ops_records_of("approvals").unwrap()[0].title,
            "North Fund"
        );
        assert_eq!(refused(ops.ops_records_of("payroll")), "bad_entity");
        // Out of reach, a table lists nothing and a kind says so.
        become_(&core, &fake, &org, "consultant", &["relationships"], None);
        assert_eq!(ops.ops_records_of("finance_entities").unwrap().len(), 0);
        let kinds = ops.ops_record_kinds().unwrap();
        let entities = kinds
            .iter()
            .find(|k| k.table == "finance_entities")
            .unwrap();
        assert_eq!(entities.reach.len(), 0);
        let companies = kinds.iter().find(|k| k.table == "crm_companies").unwrap();
        assert_eq!(companies.reach, vec!["read", "write"]);
    }

    #[test]
    fn the_export_is_what_the_member_reaches_and_the_trail_hears_of_it() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let entity = core
            .ops()
            .ops_save_entity(&OpsEntity {
                legal_name: "Maple Holdings".into(),
                ..Default::default()
            })
            .unwrap();
        let account = core
            .ops()
            .ops_save_account(&crate::ops_finance::OpsAccount {
                entity_id: entity,
                name: "Operating, main".into(),
                currency: "CAD".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops()
            .ops_save_movement(&OpsMovement {
                account_id: account.clone(),
                amount: "-0.10".into(),
                memo: "=Fee \"A\"".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops()
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        // Another organization's row on the same device never leaves with it.
        let other = Uuid::new_v4().to_string();
        core.db()
            .ops_put(
                Kind::Company,
                &other,
                &Uuid::new_v4().to_string(),
                &json!({"name": "Not ours"}),
            )
            .unwrap();
        let doc: Value = serde_json::from_str(&core.ops().ops_export("fr").unwrap()).unwrap();
        assert_eq!(doc["format"], json!("dutiva-ops-export"));
        assert_eq!(doc["organization"]["id"], json!(org));
        assert_eq!(doc["organization"]["name"], json!("Maple"));
        assert_eq!(doc["member"]["role"], json!("owner"));
        assert_eq!(doc["team"][0]["email"], json!("ada@maple.ca"));
        assert!(doc["note"].as_str().unwrap().starts_with("Tout ce que"));
        let companies = doc["modules"]["relationships"]["crm_companies"]
            .as_array()
            .unwrap();
        assert_eq!(companies.len(), 1);
        assert_eq!(companies[0]["name"], json!("Birch"));
        let m = &doc["modules"]["finance"]["finance_movements"][0];
        assert_eq!(
            (m["amount"].clone(), m["currency"].clone()),
            (json!("-0.10"), json!("CAD"))
        );
        assert!(doc["modules"]["entities"]["finance_entities"].is_array());
        assert!(!doc.to_string().contains("Not ours"));
        assert!(!doc.to_string().contains("access_token"));
        // Each table as CSV, quoted where it must be; an empty one left out.
        let files = core.ops().ops_export_csv().unwrap();
        let names: Vec<&str> = files.iter().map(|f| f.name.as_str()).collect();
        assert!(names.contains(&"crm_companies.csv") && !names.contains(&"tasks.csv"));
        let csv = &files
            .iter()
            .find(|f| f.name == "finance_movements.csv")
            .unwrap()
            .text;
        let mut lines = csv.split("\r\n");
        let header: Vec<&str> = lines.next().unwrap().split(',').collect();
        assert_eq!(header[0], "id");
        assert!(header.contains(&"amount") && header.contains(&"currency"));
        assert!(
            csv.contains("\"'=Fee \"\"A\"\"\""),
            "a typed formula never opens as one"
        );
        assert!(csv.contains(",-0.10,"), "a signed amount stays numeric");
        // Each export goes to the trail on the next sync, once.
        assert_eq!(fake.0.lock().unwrap().exports, 0);
        core.sync().unwrap();
        assert_eq!(fake.0.lock().unwrap().exports, 2);
        core.sync().unwrap();
        assert_eq!(fake.0.lock().unwrap().exports, 2);
        // A consultant's export holds their modules only.
        become_(&core, &fake, &org, "consultant", &["relationships"], None);
        let doc: Value = serde_json::from_str(&core.ops().ops_export("en").unwrap()).unwrap();
        let modules: Vec<&String> = doc["modules"].as_object().unwrap().keys().collect();
        assert_eq!(modules, vec!["relationships"]);
        assert!(
            core.ops()
                .ops_export_csv()
                .unwrap()
                .iter()
                .all(|f| f.name.starts_with("crm_"))
        );
        assert!(
            doc.get("audit_events").is_none(),
            "the trail is the admins'"
        );
    }

    #[test]
    fn a_consultant_sees_and_drafts_only_what_is_granted() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let entity = core
            .ops()
            .ops_save_entity(&OpsEntity {
                legal_name: "Maple Holdings".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops()
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops()
            .ops_save_task(&OpsTask {
                title: "File the return".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        become_(&core, &fake, &org, "consultant", &["governance"], None);
        // Work and relationships are absent, not greyed; the entity is reached
        // through governance.
        assert_eq!(core.ops().ops_tasks().unwrap().len(), 0);
        assert_eq!(core.ops().ops_companies().unwrap().len(), 0);
        assert_eq!(core.ops().ops_entities().unwrap().len(), 1);
        assert_eq!(
            refused(core.ops().ops_save_task(&OpsTask {
                title: "x".into(),
                ..Default::default()
            })),
            "not_allowed"
        );
        assert_eq!(
            refused(core.ops().ops_delete_record("entity", &entity)),
            "not_allowed"
        );
        // The sync asks only for what the grant reaches.
        fake.0.lock().unwrap().log.clear();
        core.sync().unwrap();
        let log = fake.0.lock().unwrap().log.clone();
        assert!(log.contains(&"get gov_filings".to_owned()));
        assert!(log.contains(&"get finance_entities".to_owned()));
        assert!(!log.contains(&"get tasks".to_owned()));
        assert!(!log.contains(&"get finance_accounts".to_owned()));
        assert!(!log.contains(&"get audit_events".to_owned()));
        assert_eq!(core.ops().ops_audit_events().unwrap().len(), 0);
    }

    #[test]
    #[allow(clippy::too_many_lines)]
    fn module_scope_reduction_erases_unreachable_rows_queued_writes_and_assistant_cache() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        core.ops()
            .ops_save_entity(&OpsEntity {
                legal_name: "Maple Holdings".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops()
            .ops_save_company(&OpsCompany {
                name: "Synced company".into(),
                ..Default::default()
            })
            .unwrap();
        let me = core.ops().ops_my_member_id().unwrap();
        core.ops()
            .ops_save_task(&OpsTask {
                title: "Synced overdue task".into(),
                assignee_member_id: me,
                due_at: Some("2020-01-01".into()),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        core.ops()
            .ops_save_company(&OpsCompany {
                name: "Queued company".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops()
            .ops_save_task(&OpsTask {
                title: "Queued task".into(),
                ..Default::default()
            })
            .unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        core.db()
            .ops_put_quiet(
                Kind::HelmThread,
                &org,
                "helm-thread",
                &json!({"id": "helm-thread", "title": "Server Helm", "messages": [{"role": "assistant", "content": "Derived evidence"}]}),
            )
            .unwrap();
        let count = |kind: &str| {
            core.db()
                .conn
                .query_row(
                    "SELECT COUNT(*) FROM ops_records
                     WHERE organization_id = ?1 AND kind = ?2",
                    params![org, kind],
                    |row| row.get::<_, i64>(0),
                )
                .unwrap()
        };
        let proposals = || {
            core.db()
                .conn
                .query_row(
                    "SELECT COUNT(*) FROM agent_proposals WHERE organization_id = ?1",
                    [&org],
                    |row| row.get::<_, i64>(0),
                )
                .unwrap()
        };
        assert_eq!(count("company"), 2);
        assert_eq!(count("task"), 2);
        assert_eq!(count("entity"), 1);
        assert_eq!(count("helm_thread"), 1);
        assert_eq!(proposals(), 1);

        become_(&core, &fake, &org, "consultant", &["governance"], None);

        assert_eq!(
            count("company"),
            0,
            "membership replacement physically erases newly unreachable rows"
        );
        assert_eq!(count("task"), 0);
        assert_eq!(
            count("entity"),
            1,
            "a row still reached through governance is not erased merely because finance was removed"
        );
        assert_eq!(
            proposals(),
            0,
            "server-owned assistant evidence is dropped when the member's module scope narrows"
        );
        assert_eq!(
            count("helm_thread"),
            0,
            "unscoped server Helm cache is dropped with it"
        );
        assert_eq!(core.ops().ops_companies().unwrap().len(), 0);
        assert_eq!(core.ops().ops_tasks().unwrap().len(), 0);
        assert_eq!(core.ops().ops_entities().unwrap().len(), 1);

        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let companies = s.tables.get("crm_companies");
        assert!(
            !companies.is_some_and(|rows| rows
                .values()
                .any(|row| row["name"] == json!("Queued company"))),
            "a write queued before the grant narrowed is never admitted afterward"
        );
        let tasks = s.tables.get("tasks");
        assert!(
            !tasks.is_some_and(|rows| rows
                .values()
                .any(|row| row["title"] == json!("Queued task"))),
            "a queued task in a removed module is never admitted afterward"
        );
    }

    #[test]
    fn already_narrow_scope_redacts_stale_transcript_evidence() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        become_(&core, &fake, &org, "consultant", &["governance"], None);
        core.db()
            .ops_put_quiet(
                Kind::HelmThread,
                &org,
                "stale-helm-thread",
                &json!({"id": "stale-helm-thread", "title": "Stale server Helm", "messages": [{"role": "assistant", "content": "Derived evidence"}]}),
            )
            .unwrap();
        core.db()
            .ops_put_quiet(
                Kind::HelmThread,
                &org,
                "visible-helm-thread",
                &json!({
                    "id": "visible-helm-thread",
                    "title": "Visible server Helm",
                    "source_modules": [],
                    "messages": [
                        {"role": "user", "content": "governance question", "source_modules": ["governance"]},
                        {"role": "assistant", "content": "wide answer", "source_modules": ["governance", "work"]},
                        {"role": "assistant", "content": "legacy answer"},
                        {"role": "assistant", "content": "clean answer", "source_modules": []}
                    ]
                }),
            )
            .unwrap();

        become_(&core, &fake, &org, "consultant", &["governance"], None);

        assert!(
            core.db()
                .ops_record(Kind::HelmThread, &org, "stale-helm-thread")
                .unwrap()
                .is_none(),
            "a device that first observes the already-narrow scope still drops unknown provenance"
        );
        let visible = core
            .db()
            .ops_record(Kind::HelmThread, &org, "visible-helm-thread")
            .unwrap()
            .unwrap();
        let contents = visible["messages"]
            .as_array()
            .unwrap()
            .iter()
            .map(|message| message["content"].as_str().unwrap())
            .collect::<Vec<_>>();
        assert_eq!(
            contents,
            ["governance question", "clean answer"],
            "the visible thread keeps only turns whose provenance remains reachable"
        );
    }

    #[test]
    fn module_scope_reduction_keeps_undo_for_still_reachable_work() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        become_(&core, &fake, &org, "consultant", &["finance", "work"], None);
        let me = core.ops().ops_my_member_id().unwrap();
        core.ops()
            .ops_save_task(&OpsTask {
                title: "Undoable overdue task".into(),
                assignee_member_id: me,
                due_at: Some("2020-01-01".into()),
                ..Default::default()
            })
            .unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        let proposal = core.agent_proposals().unwrap().remove(0);
        let done = core.agent_approve(&proposal.id).unwrap();
        assert!(done.undoable);

        become_(&core, &fake, &org, "consultant", &["work"], None);

        let kept = core.agent_log(10).unwrap();
        assert_eq!(
            kept.len(),
            1,
            "work assistant evidence survives narrowing finance away when work remains granted"
        );
        assert!(kept[0].undoable);
        assert_eq!(core.agent_undo(&proposal.id).unwrap().state, "undone");
    }

    #[test]
    fn write_permission_reduction_holds_queued_mutations_until_write_power_returns() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        core.ops()
            .ops_save_company(&OpsCompany {
                name: "Clean company".into(),
                ..Default::default()
            })
            .unwrap();
        let target = core
            .ops()
            .ops_save_company(&OpsCompany {
                name: "Server company".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        core.ops()
            .ops_save_company(&OpsCompany {
                id: target.clone(),
                name: "Queued while authorized".into(),
                ..Default::default()
            })
            .unwrap();
        let count = || {
            core.db()
                .conn
                .query_row(
                    "SELECT COUNT(*) FROM ops_records
                     WHERE organization_id = ?1 AND kind = 'company'",
                    [&org],
                    |row| row.get::<_, i64>(0),
                )
                .unwrap()
        };
        assert_eq!(count(), 2);

        become_(&core, &fake, &org, "viewer", &[], None);

        assert_eq!(
            count(),
            2,
            "readable rows and their held mutations are not confidentiality violations"
        );
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            assert!(
                !s.tables.get("crm_companies").is_some_and(|rows| rows
                    .values()
                    .any(|row| row["name"] == json!("Queued while authorized"))),
                "the edit is not admitted while write power is reduced"
            );
        }
        let held = core
            .ops()
            .ops_companies()
            .unwrap()
            .into_iter()
            .find(|company| company.id == target)
            .unwrap();
        assert_eq!(held.name, "Queued while authorized");
        assert!(
            held.sync.pending,
            "the mutation survives locally for possible recovery"
        );

        become_(&core, &fake, &org, "owner", &[], None);
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert!(
            s.tables.get("crm_companies").is_some_and(|rows| rows
                .values()
                .any(|row| row["name"] == json!("Queued while authorized"))),
            "restored write power lets the same queued mutation finish"
        );
        let finished = core
            .ops()
            .ops_companies()
            .unwrap()
            .into_iter()
            .find(|company| company.id == target)
            .unwrap();
        assert!(!finished.sync.pending);
    }

    #[test]
    fn write_permission_reduction_holds_plan_ordering_until_write_power_returns() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let plan = core
            .ops()
            .ops_save_plan(&OpsPlan {
                title: "Open the office".into(),
                status: "draft".into(),
                ..Default::default()
            })
            .unwrap();
        let first = core
            .ops()
            .ops_save_plan_step(&OpsPlanStep {
                plan_id: plan.clone(),
                title: "Sign the lease".into(),
                ..Default::default()
            })
            .unwrap();
        let second = core
            .ops()
            .ops_save_plan_step(&OpsPlanStep {
                plan_id: plan.clone(),
                title: "Buy the keys".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        core.ops().ops_move_plan_step(&second, 1).unwrap();
        assert_eq!(core.ops().ops_plan_steps(&plan).unwrap()[0].id, second);

        become_(&core, &fake, &org, "viewer", &[], None);
        fake.0.lock().unwrap().log.clear();
        core.sync().unwrap();
        assert!(
            !fake
                .0
                .lock()
                .unwrap()
                .log
                .iter()
                .any(|line| line == "rpc ops_move_plan_step"),
            "a reduced member must not present the queued order as fresh write authority"
        );
        assert!(
            core.ops()
                .ops_plan_steps(&plan)
                .unwrap()
                .iter()
                .any(|step| step.id == first && step.sync.pending),
            "the reorder remains locally pending while writes are reduced"
        );

        become_(&core, &fake, &org, "owner", &[], None);
        fake.0.lock().unwrap().log.clear();
        core.sync().unwrap();
        assert!(
            fake.0
                .lock()
                .unwrap()
                .log
                .iter()
                .any(|line| line == "rpc ops_move_plan_step"),
            "restored write power lets the same queued order finish"
        );
    }

    #[test]
    fn delete_permission_reduction_holds_queued_deletes_until_power_returns() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let company = core
            .ops()
            .ops_save_company(&OpsCompany {
                name: "Delete me after demotion".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        core.ops().ops_delete_record("company", &company).unwrap();
        assert_eq!(core.db().ops_queued(&org).unwrap().len(), 1);

        become_(&core, &fake, &org, "member", &[], None);
        let calls_before = fake.0.lock().unwrap().row_sync_calls;
        core.sync().unwrap();
        assert_eq!(
            fake.0.lock().unwrap().row_sync_calls,
            calls_before,
            "a member without delete power must not present the queued deletion"
        );
        assert_eq!(
            core.db().ops_queued(&org).unwrap().len(),
            1,
            "the deletion survives locally rather than becoming a permanent refusal"
        );
        assert!(
            fake.0
                .lock()
                .unwrap()
                .tables
                .get("crm_companies")
                .is_some_and(|rows| rows.contains_key(&company)),
            "the server row is untouched while delete power is reduced"
        );

        become_(&core, &fake, &org, "owner", &[], None);
        core.sync().unwrap();
        assert!(
            fake.0.lock().unwrap().row_sync_calls > calls_before,
            "restored delete power retries the same queued deletion"
        );
        assert!(
            !fake
                .0
                .lock()
                .unwrap()
                .tables
                .get("crm_companies")
                .is_some_and(|rows| rows.contains_key(&company)),
            "the same deletion finishes after power returns"
        );
    }

    #[test]
    fn server_tasks_refresh_even_while_another_plan_edit_is_refused() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let plan = Uuid::new_v4().to_string();
        let step = Uuid::new_v4().to_string();
        let cached = Uuid::new_v4().to_string();
        core.db()
            .ops_put_quiet(
                Kind::Plan,
                &org,
                &plan,
                &json!({"id": plan, "title": "Opening", "status": "active"}),
            )
            .unwrap();
        core.db()
            .ops_refused(Kind::Plan, &plan, "sync_conflict")
            .unwrap();
        core.db()
            .ops_put_quiet(
                Kind::Task,
                &org,
                &cached,
                &json!({"id": cached, "organization_id": org, "title": "Server copy",
                        "status": "open", "source_type": "plan_step", "source_id": step}),
            )
            .unwrap();

        core.db().ops_apply(Kind::Task, &org, &[]).unwrap();

        assert!(
            core.db()
                .ops_record(Kind::Task, &org, &cached)
                .unwrap()
                .is_none(),
            "an unmarked cached server task must not be kept as a preview"
        );
    }

    #[test]
    fn an_activation_preview_leaves_when_the_server_task_for_its_step_arrives() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let plan = Uuid::new_v4().to_string();
        let step = Uuid::new_v4().to_string();
        let preview = Uuid::new_v4().to_string();
        let server = Uuid::new_v4().to_string();
        core.db()
            .ops_put_quiet(
                Kind::Plan,
                &org,
                &plan,
                &json!({"id": plan, "title": "Opening", "status": "active"}),
            )
            .unwrap();
        core.db()
            .ops_refused(Kind::Plan, &plan, "sync_conflict")
            .unwrap();
        core.db()
            .ops_put_quiet(
                Kind::PlanStep,
                &org,
                &step,
                &json!({"id": step, "plan_id": plan, "title": "Open"}),
            )
            .unwrap();
        core.db()
            .ops_put_quiet(
                Kind::Task,
                &org,
                &preview,
                &json!({"id": preview, "organization_id": org, "title": "Preview",
                        "status": "open", "source_type": "plan_step", "source_id": step,
                        ACTIVATION_PREVIEW: true}),
            )
            .unwrap();

        core.db()
            .ops_apply(
                Kind::Task,
                &org,
                &[
                    json!({"id": server, "organization_id": org, "title": "Server copy",
                         "status": "open", "source_type": "plan_step", "source_id": step}),
                ],
            )
            .unwrap();

        assert!(
            core.db()
                .ops_record(Kind::Task, &org, &preview)
                .unwrap()
                .is_none(),
            "the authoritative server task replaces the preview even during a conflict"
        );
        assert!(
            core.db()
                .ops_record(Kind::Task, &org, &server)
                .unwrap()
                .is_some()
        );
    }

    #[test]
    fn a_held_step_delete_holds_activation_until_the_step_set_is_server_exact() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let plan = core
            .ops()
            .ops_save_plan(&OpsPlan {
                title: "Open the office".into(),
                status: "draft".into(),
                ..Default::default()
            })
            .unwrap();
        let first = core
            .ops()
            .ops_save_plan_step(&OpsPlanStep {
                plan_id: plan.clone(),
                title: "Sign the lease".into(),
                ..Default::default()
            })
            .unwrap();
        let second = core
            .ops()
            .ops_save_plan_step(&OpsPlanStep {
                plan_id: plan.clone(),
                title: "Buy the keys".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        core.ops().ops_delete_record("plan_step", &second).unwrap();

        become_(&core, &fake, &org, "member", &[], None);
        core.ops().ops_activate_plan(&plan, "2026-12-01").unwrap();
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            assert_eq!(
                s.tables["plans"][&plan]["status"],
                json!("draft"),
                "activation must not derive tasks from a server step set the member no longer sees"
            );
            assert!(
                !s.tables.get("tasks").is_some_and(|rows| rows
                    .values()
                    .any(|task| task["source_id"] == json!(second))),
                "the hidden held step must not become an activation task"
            );
        }
        assert!(
            core.ops().ops_plans().unwrap()[0].sync.pending,
            "activation stays queued while the step deletion is held"
        );
        assert_eq!(
            core.ops()
                .ops_tasks()
                .unwrap()
                .into_iter()
                .filter(|task| task.source_id.as_deref() == Some(first.as_str()))
                .count(),
            1,
            "the offline activation preview remains visible while activation is held"
        );

        become_(&core, &fake, &org, "owner", &[], None);
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(s.tables["plans"][&plan]["status"], json!("active"));
        assert!(
            !s.tables
                .get("tasks")
                .is_some_and(|rows| rows.values().any(|task| task["source_id"] == json!(second))),
            "after admission the deleted step still derives no task"
        );
        assert!(
            s.tables
                .get("tasks")
                .is_some_and(|rows| rows.values().any(|task| task["source_id"] == json!(first))),
            "the remaining step activates normally"
        );
        drop(s);
        assert_eq!(
            core.ops()
                .ops_tasks()
                .unwrap()
                .into_iter()
                .filter(|task| task.source_id.as_deref() == Some(first.as_str()))
                .count(),
            1,
            "the server-derived task replaces rather than duplicates the preview"
        );
    }

    #[test]
    fn a_held_step_delete_holds_sibling_step_writes_and_ordering() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let plan = core
            .ops()
            .ops_save_plan(&OpsPlan {
                title: "Open the office".into(),
                status: "draft".into(),
                ..Default::default()
            })
            .unwrap();
        let first = core
            .ops()
            .ops_save_plan_step(&OpsPlanStep {
                plan_id: plan.clone(),
                title: "Sign the lease".into(),
                ..Default::default()
            })
            .unwrap();
        let second = core
            .ops()
            .ops_save_plan_step(&OpsPlanStep {
                plan_id: plan.clone(),
                title: "Buy the keys".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        core.ops().ops_delete_record("plan_step", &second).unwrap();

        become_(&core, &fake, &org, "member", &[], None);
        core.ops()
            .ops_save_plan_step(&OpsPlanStep {
                id: first.clone(),
                plan_id: plan.clone(),
                title: "Sign the amended lease".into(),
                ..Default::default()
            })
            .unwrap();
        fake.0.lock().unwrap().log.clear();
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            assert_eq!(
                s.tables["plan_steps"][&first]["title"],
                json!("Sign the lease"),
                "the sibling edit is held rather than consuming the ordering evidence"
            );
            assert_eq!(
                s.tables["plan_steps"][&second]["position"],
                json!(2),
                "the still-server-visible step is not implicitly moved to the end"
            );
            assert!(
                !s.log.iter().any(|line| line == "rpc ops_move_plan_step"),
                "no ordering RPC runs while the deleted step's server place is unresolved"
            );
        }
        assert!(
            core.ops()
                .ops_plan_steps(&plan)
                .unwrap()
                .iter()
                .any(|step| step.id == first && step.sync.pending),
            "the sibling edit remains pending locally"
        );

        become_(&core, &fake, &org, "owner", &[], None);
        core.sync().unwrap();
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert!(!s.tables["plan_steps"].contains_key(&second));
        assert_eq!(
            s.tables["plan_steps"][&first]["title"],
            json!("Sign the amended lease")
        );
        assert_eq!(s.tables["plan_steps"][&first]["position"], json!(1));
    }

    #[test]
    fn demotion_from_team_management_erases_the_cached_audit_trail() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let event = Uuid::new_v4().to_string();
        core.db()
            .ops_apply(
                Kind::AuditEvent,
                &org,
                &[json!({
                    "id": event,
                    "actor_user_id": USER,
                    "action": "test_action",
                    "entity_type": "test",
                    "entity_id": null,
                    "detail": {},
                    "created_at": "2026-01-01T00:00:00Z"
                })],
            )
            .unwrap();
        let count = || {
            core.db()
                .conn
                .query_row(
                    "SELECT COUNT(*) FROM ops_records
                     WHERE organization_id = ?1 AND kind = 'audit_event'",
                    [&org],
                    |row| row.get::<_, i64>(0),
                )
                .unwrap()
        };
        assert_eq!(count(), 1);
        assert_eq!(core.ops().ops_audit_events().unwrap().len(), 1);

        become_(&core, &fake, &org, "member", &[], None);

        assert_eq!(
            count(),
            0,
            "membership replacement physically erases owner/admin audit evidence after demotion"
        );
        assert_eq!(core.ops().ops_audit_events().unwrap().len(), 0);
    }

    #[test]
    fn an_expired_grant_reaches_nothing_and_may_still_leave() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        core.ops()
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        core.ops()
            .ops_save_company(&OpsCompany {
                name: "Cedar".into(),
                ..Default::default()
            })
            .unwrap();
        let me = core.ops().ops_my_member_id().unwrap();
        core.ops()
            .ops_save_task(&OpsTask {
                title: "Renew insurance".into(),
                assignee_member_id: me,
                due_at: Some("2020-01-01".into()),
                ..Default::default()
            })
            .unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        let physical_counts = || {
            let cached: i64 = core
                .db()
                .conn
                .query_row(
                    "SELECT COUNT(*) FROM ops_records WHERE organization_id = ?1",
                    [&org],
                    |row| row.get(0),
                )
                .unwrap();
            let proposals: i64 = core
                .db()
                .conn
                .query_row(
                    "SELECT COUNT(*) FROM agent_proposals WHERE organization_id = ?1",
                    [&org],
                    |row| row.get(0),
                )
                .unwrap();
            (cached, proposals)
        };
        assert!(physical_counts().0 > 0 && physical_counts().1 > 0);
        fake.0.lock().unwrap().add_member(&org, OTHER, "owner");
        become_(
            &core,
            &fake,
            &org,
            "consultant",
            &["relationships"],
            Some("2020-01-01T00:00:00Z"),
        );
        let m = core.ops().ops_active_membership().unwrap().unwrap();
        assert!(m.expired && m.is_expired());
        assert_eq!(
            physical_counts(),
            (0, 0),
            "membership replacement itself must erase the shut organization's rows and proposals"
        );
        assert_eq!(core.ops().ops_companies().unwrap().len(), 0);
        assert_eq!(core.ops().ops_team().unwrap().len(), 0);
        assert_eq!(
            refused(core.ops().ops_save_company(&OpsCompany {
                name: "x".into(),
                ..Default::default()
            })),
            "not_allowed"
        );
        fake.0.lock().unwrap().log.clear();
        core.sync().unwrap();
        assert!(
            !fake
                .0
                .lock()
                .unwrap()
                .log
                .iter()
                .any(|l| l.starts_with("get crm"))
        );
        assert_eq!(physical_counts(), (0, 0));
        let cedar_sent = fake
            .0
            .lock()
            .unwrap()
            .tables
            .get("crm_companies")
            .is_some_and(|rows| rows.values().any(|row| row["name"] == json!("Cedar")));
        assert!(!cedar_sent, "a write queued before expiry must not be sent");
        assert_eq!(
            core.ops().ops_leave_organization().unwrap(),
            OpsDoor::NeedsOrganization
        );
    }

    #[test]
    fn each_role_writes_and_deletes_by_the_floors() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let entity = core
            .ops()
            .ops_save_entity(&OpsEntity {
                legal_name: "Maple".into(),
                ..Default::default()
            })
            .unwrap();
        let company = core
            .ops()
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        become_(&core, &fake, &org, "viewer", &[], None);
        assert_eq!(core.ops().ops_entities().unwrap().len(), 1);
        assert_eq!(
            refused(core.ops().ops_save_company(&OpsCompany {
                name: "x".into(),
                ..Default::default()
            })),
            "not_allowed"
        );
        become_(&core, &fake, &org, "member", &[], None);
        core.ops()
            .ops_save_company(&OpsCompany {
                name: "Cedar".into(),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_save_entity(&OpsEntity {
                legal_name: "x".into(),
                ..Default::default()
            })),
            "not_allowed"
        );
        assert_eq!(
            refused(core.ops().ops_delete_record("company", &company)),
            "not_allowed"
        );
        become_(&core, &fake, &org, "manager", &[], None);
        assert_eq!(
            refused(core.ops().ops_delete_record("entity", &entity)),
            "not_allowed"
        );
        core.ops().ops_delete_record("company", &company).unwrap();
        become_(&core, &fake, &org, "admin", &[], None);
        core.ops().ops_delete_record("entity", &entity).unwrap();
        assert_eq!(core.ops().ops_entities().unwrap().len(), 0);
        assert_eq!(
            refused(core.ops().ops_delete_record("workflow_run", &entity)),
            "not_allowed"
        );
        assert_eq!(
            refused(core.ops().ops_delete_record("nonsense", &entity)),
            "not_found"
        );
    }

    #[test]
    fn the_outbox_inserts_once_updates_after_and_a_refusal_stays_on_its_row() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let ops = core.ops();
        let birch = ops
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        assert!(ops.ops_companies().unwrap()[0].sync.pending);
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            let row = &s.tables["crm_companies"][&birch];
            assert_eq!(row["organization_id"], json!(org));
            assert!(s.log.contains(&"rpc ops_row_sync_write".to_owned()));
        }
        assert!(!ops.ops_companies().unwrap()[0].sync.pending);
        // A change to a held row is an update, without the server's columns.
        core.ops()
            .ops_save_company(&OpsCompany {
                id: birch.clone(),
                name: "Birch & Co".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            let (_, fields) = s
                .patches
                .iter()
                .rfind(|(t, _)| t == "crm_companies")
                .unwrap();
            assert_eq!(fields["name"], json!("Birch & Co"));
            for c in [
                "id",
                "organization_id",
                "created_by",
                "created_at",
                "updated_at",
            ] {
                assert!(fields.get(c).is_none(), "{c}");
            }
            assert_eq!(
                s.tables["crm_companies"][&birch]["name"],
                json!("Birch & Co")
            );
        }
        // A refusal stays on its row; the others go.
        fake.0.lock().unwrap().refuse = Some(("crm_companies".into(), "42501".into()));
        let cedar = ops
            .ops_save_company(&OpsCompany {
                name: "Cedar".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        let c = ops
            .ops_companies()
            .unwrap()
            .into_iter()
            .find(|c| c.id == cedar)
            .unwrap();
        // Read in the core's words: row security's 42501 is `not_allowed`.
        assert_eq!(c.sync.error.as_deref(), Some("not_allowed"));
        assert!(!c.sync.pending);
        fake.0.lock().unwrap().refuse = None;
        // Another member's row arrives on the next sync.
        let other = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("crm_companies")
            .unwrap()
            .insert(
                other.clone(),
                json!({"id": other, "organization_id": org, "name": "Grace's", "kind": "customer"}),
            );
        core.sync().unwrap();
        assert_eq!(ops.ops_companies().unwrap().len(), 3);
        // A delete is queued and leaves the server; one never sent never calls.
        ops.ops_delete_record("company", &birch).unwrap();
        assert_eq!(ops.ops_companies().unwrap().len(), 2);
        let local = ops
            .ops_save_company(&OpsCompany {
                name: "Gone".into(),
                ..Default::default()
            })
            .unwrap();
        ops.ops_delete_record("company", &local).unwrap();
        fake.0.lock().unwrap().log.clear();
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert!(!s.tables["crm_companies"].contains_key(&birch));
        assert_eq!(
            s.log
                .iter()
                .filter(|l| *l == "rpc ops_row_sync_write")
                .count(),
            1
        );
    }

    #[test]
    fn a_pre_migration_row_enters_compare_write_by_reading_its_revision_once() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let id = Uuid::new_v4().to_string();
        {
            let mut s = fake.0.lock().unwrap();
            s.tables.entry("crm_companies".into()).or_default().insert(
                id.clone(),
                json!({
                    "id": id,
                    "organization_id": org,
                    "name": "Birch before",
                    "domain": "",
                    "kind": "prospect",
                    "notes_en": "",
                    "notes_fr": "",
                    "created_by": USER,
                    "created_at": "2026-11-23T12:00:00Z",
                    "updated_at": "2026-11-23T12:00:00Z",
                }),
            );
            s.tables
                .get_mut("crm_companies")
                .unwrap()
                .get_mut(&id)
                .unwrap()["sync_revision"] = json!(1);
            s.next_row_sync_revision = 1;
        }
        core.db()
            .ops_apply(
                Kind::Company,
                &org,
                &[json!({
                    "id": id,
                    "organization_id": org,
                    "name": "Birch before",
                    "domain": "",
                    "kind": "prospect",
                    "notes_en": "",
                    "notes_fr": "",
                })],
            )
            .unwrap();
        core.ops()
            .ops_save_company(&OpsCompany {
                id: id.clone(),
                name: "Birch after".into(),
                kind: "customer".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(s.tables["crm_companies"][&id]["name"], json!("Birch after"));
        assert_eq!(s.tables["crm_companies"][&id]["sync_revision"], json!(2));
        drop(s);
        assert_eq!(
            core.ops().ops_body(Kind::Company, &id).unwrap()["sync_revision"],
            json!(2)
        );
    }

    #[test]
    fn an_admitted_revision_survives_a_newer_local_revision() {
        let store = Store::open_in_memory(&[7; 32]).unwrap();
        let kind = Kind::Company;
        let org = Uuid::new_v4().to_string();
        let id = Uuid::new_v4().to_string();
        store
            .ops_put(
                kind,
                &org,
                &id,
                &json!({"id": id, "name": "first", OPS_OP_ID: "first"}),
            )
            .unwrap();
        store
            .ops_put(
                kind,
                &org,
                &id,
                &json!({"id": id, "name": "second", OPS_OP_ID: "second"}),
            )
            .unwrap();
        store.ops_sent(kind, &id, 1, None, Some(7)).unwrap();
        let body = store.ops_record(kind, &org, &id).unwrap().unwrap();
        assert_eq!(body["sync_revision"], json!(7));
        assert_eq!(body[OPS_OP_ID], json!("second"));
        store.ops_note_server_revision(kind, &id, 1, 8).unwrap();
        let body = store.ops_record(kind, &org, &id).unwrap().unwrap();
        assert_eq!(body["sync_revision"], json!(8));
        assert!(body.get(OPS_MAIN_REVISION).is_none());
        store.ops_note_server_revision(kind, &id, 2, 8).unwrap();
        assert_eq!(
            store.ops_record(kind, &org, &id).unwrap().unwrap()[OPS_MAIN_REVISION],
            json!(8)
        );
        store.ops_sent(kind, &id, 1, None, Some(9)).unwrap();
        let body = store.ops_record(kind, &org, &id).unwrap().unwrap();
        assert_eq!(body["sync_revision"], json!(9));
        assert_eq!(body[OPS_OP_ID], json!("second"));
        assert!(body.get(OPS_MAIN_REVISION).is_none());
    }

    #[test]
    fn a_lost_compare_write_response_retries_exactly_and_delete_stays_final() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let id = core
            .ops()
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            s.row_sync_fail_call = Some(1);
            s.row_sync_fail_after = true;
        }
        assert!(matches!(core.sync(), Err(CoreError::Offline)));
        assert!(core.ops().ops_companies().unwrap()[0].sync.pending);
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            assert_eq!(
                s.row_sync_calls, 2,
                "the second sync replays the same wire operation"
            );
            assert_eq!(s.row_ops.len(), 1, "and the server keeps one receipt");
            assert_eq!(s.tables["crm_companies"][&id]["sync_revision"], json!(1));
        }
        assert!(!core.ops().ops_companies().unwrap()[0].sync.pending);
        core.ops().ops_delete_record("company", &id).unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            s.row_sync_fail_call = Some(3);
            s.row_sync_fail_after = true;
        }
        assert!(matches!(core.sync(), Err(CoreError::Offline)));
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(s.row_sync_calls, 4, "the delete retry is exact too");
        assert_eq!(s.row_ops.len(), 2);
        assert!(!s.tables["crm_companies"].contains_key(&id));
        assert!(s.row_tombstones.contains(&format!("crm_companies:{id}")));
    }

    #[test]
    fn a_stale_collaborative_write_conflicts_without_overwriting() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let id = core
            .ops()
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("crm_companies")
                .unwrap()
                .get_mut(&id)
                .unwrap();
            row["name"] = json!("Another member's Birch");
            row["sync_revision"] = json!(99);
        }
        core.ops()
            .ops_save_company(&OpsCompany {
                id: id.clone(),
                name: "Stale local Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        let company = core
            .ops()
            .ops_companies()
            .unwrap()
            .into_iter()
            .find(|company| company.id == id)
            .unwrap();
        assert_eq!(company.sync.error.as_deref(), Some("sync_conflict"));
        let s = fake.0.lock().unwrap();
        let row = &s.tables["crm_companies"][&id];
        assert_eq!(row["name"], json!("Another member's Birch"));
        assert_eq!(row["sync_revision"], json!(99));
    }

    fn company_and_opportunity(core: &Core) -> (String, String) {
        let company = core
            .ops()
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        let opportunity = core
            .ops()
            .ops_save_opportunity(&OpsOpportunity {
                company_id: company.clone(),
                title: "Renewal".into(),
                stage: "lead".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        (company, opportunity)
    }

    fn conflicted_company_delete(fake: &Fake) -> (Core, String, String, String) {
        let (core, org) = org(fake);
        let (company, opportunity) = company_and_opportunity(&core);
        let mut edited = core.ops().ops_opportunities().unwrap().remove(0);
        edited.title = "Unsynced renewal".into();
        core.ops().ops_save_opportunity(&edited).unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("crm_companies")
                .unwrap()
                .get_mut(&company)
                .unwrap();
            row["name"] = json!("Another member's Birch");
            row["sync_revision"] = json!(99);
            s.row_sync_calls = 0;
        }
        core.ops().ops_delete_record("company", &company).unwrap();
        core.sync().unwrap();
        (core, org, company, opportunity)
    }

    #[test]
    fn deleting_a_company_hides_cascade_children_without_discarding_unsent_changes() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let (company, opportunity) = company_and_opportunity(&core);
        let mut edited = core.ops().ops_opportunities().unwrap().remove(0);
        edited.title = "Unsynced renewal".into();
        core.ops().ops_save_opportunity(&edited).unwrap();

        core.ops().ops_delete_record("company", &company).unwrap();

        let child = core
            .db()
            .ops_record(Kind::Opportunity, &org, &opportunity)
            .unwrap()
            .expect("the unsynced child edit stays stored while the delete waits");
        assert_eq!(child[CASCADE_DELETED], json!(true));
        assert_eq!(child["title"], json!("Unsynced renewal"));
        assert_eq!(core.ops().ops_opportunities().unwrap().len(), 0);
    }

    #[test]
    fn a_hidden_clean_child_the_server_deleted_leaves_the_device() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let (company, opportunity) = company_and_opportunity(&core);
        {
            let mut s = fake.0.lock().unwrap();
            s.tables
                .get_mut("crm_opportunities")
                .unwrap()
                .remove(&opportunity);
            let row = s
                .tables
                .get_mut("crm_companies")
                .unwrap()
                .get_mut(&company)
                .unwrap();
            row["sync_revision"] = json!(99);
        }
        core.ops().ops_delete_record("company", &company).unwrap();
        core.sync().unwrap();

        assert!(
            core.db()
                .ops_record(Kind::Opportunity, &org, &opportunity)
                .unwrap()
                .is_none()
        );
        let parent = core
            .db()
            .ops_record(Kind::Company, &org, &company)
            .unwrap()
            .unwrap();
        assert_eq!(parent[CONFLICT_DELETE], json!(true));
    }

    #[test]
    fn an_admitted_cascade_delete_preserves_a_dirty_child_the_server_moved_out() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let (company, opportunity) = company_and_opportunity(&core);
        let other_company = core
            .ops()
            .ops_save_company(&OpsCompany {
                name: "Cedar".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        let mut edited = core.ops().ops_opportunities().unwrap().remove(0);
        edited.title = "Unsynced renewal".into();
        core.ops().ops_save_opportunity(&edited).unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let child = s
                .tables
                .get_mut("crm_opportunities")
                .unwrap()
                .get_mut(&opportunity)
                .unwrap();
            child["company_id"] = json!(other_company.clone());
            child["sync_revision"] = json!(99);
        }

        core.ops().ops_delete_record("company", &company).unwrap();
        core.sync().unwrap();

        let child = core
            .db()
            .ops_record(Kind::Opportunity, &org, &opportunity)
            .unwrap()
            .expect("the moved child's unsent edit survives the admitted parent delete");
        assert!(child.get(CASCADE_DELETED).is_none());
        assert!(child.get(CASCADE_ADMITTED).is_none());
        assert_eq!(child["title"], json!("Unsynced renewal"));
        assert_eq!(core.ops().ops_opportunities().unwrap().len(), 1);

        core.sync().unwrap();
        let conflicted = core.ops().ops_opportunities().unwrap().remove(0);
        assert_eq!(conflicted.sync.error.as_deref(), Some("sync_conflict"));
        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["crm_opportunities"][&opportunity]["company_id"],
            json!(other_company)
        );
    }

    #[test]
    fn a_conflicted_ops_delete_keeps_the_server_copy_and_cascade_evidence() {
        let fake = Fake::default();
        let (core, org, company, opportunity) = conflicted_company_delete(&fake);
        let row = core
            .ops()
            .ops_companies()
            .unwrap()
            .into_iter()
            .find(|row| row.id == company)
            .unwrap();
        assert_eq!(row.sync.error.as_deref(), Some("sync_conflict"));
        assert_eq!(core.ops().ops_opportunities().unwrap().len(), 0);
        {
            let s = fake.0.lock().unwrap();
            assert_eq!(
                s.row_sync_calls, 1,
                "the hidden child's mutation is not admitted independently"
            );
        }
        let db = core.db();
        let parent = db
            .ops_record(Kind::Company, &org, &company)
            .unwrap()
            .unwrap();
        assert!(parent.get(DELETED).is_none());
        assert_eq!(parent[CONFLICT_DELETE], json!(true));
        assert_eq!(parent[SERVER_BODY]["name"], json!("Another member's Birch"));
        let child = db
            .ops_record(Kind::Opportunity, &org, &opportunity)
            .unwrap()
            .unwrap();
        assert_eq!(child[CASCADE_DELETED], json!(true));
        assert_eq!(child["title"], json!("Unsynced renewal"));
    }

    #[test]
    fn accepting_the_ops_server_row_restores_the_cascade_with_unsent_changes() {
        let fake = Fake::default();
        let (core, org, company, opportunity) = conflicted_company_delete(&fake);

        core.ops().ops_use_server_row("company", &company).unwrap();

        let row = core
            .ops()
            .ops_companies()
            .unwrap()
            .into_iter()
            .find(|row| row.id == company)
            .unwrap();
        assert_eq!(row.name, "Another member's Birch");
        assert_eq!(row.sync.error, None);
        let child = core
            .ops()
            .ops_opportunities()
            .unwrap()
            .into_iter()
            .find(|row| row.id == opportunity)
            .unwrap();
        assert_eq!(child.title, "Unsynced renewal");
        assert!(child.sync.pending);
        let raw = core
            .db()
            .ops_record(Kind::Opportunity, &org, &opportunity)
            .unwrap()
            .unwrap();
        assert!(raw.get(CASCADE_DELETED).is_none());
    }

    #[test]
    fn keeping_an_ops_conflicted_delete_reapplies_it_with_its_cascade() {
        let fake = Fake::default();
        let (core, org, company, opportunity) = conflicted_company_delete(&fake);
        let first_operation = core
            .db()
            .ops_record(Kind::Company, &org, &company)
            .unwrap()
            .unwrap()[OPS_OP_ID]
            .as_str()
            .unwrap()
            .to_owned();

        core.ops().ops_keep_local_row("company", &company).unwrap();
        let rebased = core
            .db()
            .ops_record(Kind::Company, &org, &company)
            .unwrap()
            .unwrap();
        assert_eq!(rebased[DELETED], json!(true));
        assert_eq!(rebased["sync_revision"], json!(99));
        assert!(rebased.get(SERVER_BODY).is_none());
        assert_ne!(rebased[OPS_OP_ID].as_str().unwrap(), first_operation);

        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            assert!(!s.tables["crm_companies"].contains_key(&company));
            assert!(!s.tables["crm_opportunities"].contains_key(&opportunity));
        }
        assert!(
            core.db()
                .ops_record(Kind::Company, &org, &company)
                .unwrap()
                .is_none()
        );
        assert!(
            core.db()
                .ops_record(Kind::Opportunity, &org, &opportunity)
                .unwrap()
                .is_none()
        );
    }

    #[test]
    fn a_conflicted_ops_write_reapplies_over_the_read_server_revision() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let id = core
            .ops()
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("crm_companies")
                .unwrap()
                .get_mut(&id)
                .unwrap();
            row["name"] = json!("Another member's Birch");
            row["sync_revision"] = json!(99);
        }
        core.ops()
            .ops_save_company(&OpsCompany {
                id: id.clone(),
                name: "Stale local Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        let before = core
            .db()
            .ops_record(Kind::Company, &org, &id)
            .unwrap()
            .unwrap();
        let first_operation = before[OPS_OP_ID].as_str().unwrap().to_owned();
        assert_eq!(before[SERVER_BODY]["name"], json!("Another member's Birch"));

        core.ops().ops_keep_local_row("company", &id).unwrap();
        let rebased = core
            .db()
            .ops_record(Kind::Company, &org, &id)
            .unwrap()
            .unwrap();
        assert_eq!(rebased["sync_revision"], json!(99));
        assert!(rebased.get(SERVER_BODY).is_none());
        assert_ne!(rebased[OPS_OP_ID].as_str().unwrap(), first_operation);
        core.sync().unwrap();

        let s = fake.0.lock().unwrap();
        let server = &s.tables["crm_companies"][&id];
        assert_eq!(server["name"], json!("Stale local Birch"));
        assert!(server.get(SERVER_BODY).is_none());
        assert!(server.get(OPS_OP_ID).is_none());
    }

    #[test]
    fn keeping_an_ops_insert_conflict_retries_as_an_update_over_the_server_row() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let id = core
            .ops()
            .ops_save_company(&OpsCompany {
                name: "Local Birch".into(),
                ..Default::default()
            })
            .unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            s.tables.entry("crm_companies".into()).or_default().insert(
                id.clone(),
                json!({
                    "id": id.clone(),
                    "organization_id": org.clone(),
                    "name": "Server Birch",
                    "sync_revision": 5,
                }),
            );
        }
        core.sync().unwrap();
        let conflicted = core
            .db()
            .ops_record(Kind::Company, &org, &id)
            .unwrap()
            .unwrap();
        assert_eq!(conflicted[SERVER_BODY]["name"], json!("Server Birch"));

        core.ops().ops_keep_local_row("company", &id).unwrap();
        core.sync().unwrap();

        let s = fake.0.lock().unwrap();
        assert_eq!(s.tables["crm_companies"][&id]["name"], json!("Local Birch"));
    }

    #[test]
    fn keeping_an_ops_write_whose_server_row_is_gone_reinserts_it() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let id = core
            .ops()
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("crm_companies")
            .unwrap()
            .remove(&id);
        core.ops()
            .ops_save_company(&OpsCompany {
                id: id.clone(),
                name: "Restored local Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        let conflicted = core
            .db()
            .ops_record(Kind::Company, &org, &id)
            .unwrap()
            .unwrap();
        assert_eq!(conflicted[SERVER_BODY], Value::Null);

        core.ops().ops_keep_local_row("company", &id).unwrap();
        core.sync().unwrap();

        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["crm_companies"][&id]["name"],
            json!("Restored local Birch")
        );
    }

    #[test]
    fn keeping_an_ops_delete_whose_server_row_is_gone_resolves_to_that_deletion() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let (company, opportunity) = company_and_opportunity(&core);
        {
            let mut s = fake.0.lock().unwrap();
            s.tables.get_mut("crm_companies").unwrap().remove(&company);
            s.tables
                .get_mut("crm_opportunities")
                .unwrap()
                .remove(&opportunity);
        }
        core.ops().ops_delete_record("company", &company).unwrap();
        core.sync().unwrap();
        let conflicted = core
            .db()
            .ops_record(Kind::Company, &org, &company)
            .unwrap()
            .unwrap();
        assert_eq!(conflicted[SERVER_BODY], Value::Null);
        assert_eq!(conflicted[CONFLICT_DELETE], json!(true));

        core.ops().ops_keep_local_row("company", &company).unwrap();

        assert!(
            core.db()
                .ops_record(Kind::Company, &org, &company)
                .unwrap()
                .is_none()
        );
        assert!(
            core.db()
                .ops_record(Kind::Opportunity, &org, &opportunity)
                .unwrap()
                .is_none()
        );
    }

    #[test]
    fn editing_a_conflicted_ops_delete_abandons_it_and_restores_the_cascade() {
        let fake = Fake::default();
        let (core, org, company, opportunity) = conflicted_company_delete(&fake);
        let mut row = core
            .ops()
            .ops_companies()
            .unwrap()
            .into_iter()
            .find(|row| row.id == company)
            .unwrap();
        row.name = "Edited Birch".into();

        core.ops().ops_save_company(&row).unwrap();

        let parent = core
            .db()
            .ops_record(Kind::Company, &org, &company)
            .unwrap()
            .unwrap();
        assert!(parent.get(DELETED).is_none());
        assert!(parent.get(CONFLICT_DELETE).is_none());
        assert!(parent.get(SERVER_BODY).is_none());
        let child = core
            .db()
            .ops_record(Kind::Opportunity, &org, &opportunity)
            .unwrap()
            .unwrap();
        assert!(child.get(CASCADE_DELETED).is_none());
        assert_eq!(core.ops().ops_opportunities().unwrap().len(), 1);
    }

    #[test]
    fn ops_export_leaves_conflict_and_cascade_evidence_on_the_device() {
        let fake = Fake::default();
        let (core, _, _, _) = conflicted_company_delete(&fake);
        let export = core.ops().ops_export("en").unwrap();
        for hidden in [
            SERVER_BODY,
            CONFLICT_DELETE,
            CASCADE_DELETED,
            CASCADE_ADMITTED,
            OPS_OP_ID,
        ] {
            assert!(!export.contains(hidden), "export contains {hidden}");
        }
        assert!(!export.contains("Unsynced renewal"));
    }

    #[test]
    fn money_is_exact_with_its_currency_and_one_path() {
        assert_eq!(ops_money("1 234,50", OpsSign::Positive).unwrap(), "1234.50");
        assert_eq!(ops_money("1,234.5", OpsSign::Positive).unwrap(), "1234.50");
        assert_eq!(
            ops_money("999999999999999999.99", OpsSign::NonNegative).unwrap(),
            "999999999999999999.99"
        );
        assert_eq!(ops_money("-12.30", OpsSign::NonZero).unwrap(), "-12.30");
        for bad in [
            "",
            "abc",
            "1.234",
            "1,234",
            "1,23,4",
            "1000000000000000000",
            "1e5",
            "0x10",
            "--1",
        ] {
            assert_eq!(
                refused(ops_money(bad, OpsSign::NonNegative)),
                "bad_amount",
                "{bad}"
            );
        }
        assert_eq!(refused(ops_money("-1", OpsSign::NonNegative)), "bad_amount");
        assert_eq!(refused(ops_money("0", OpsSign::Positive)), "bad_amount");
        assert_eq!(refused(ops_money("0.00", OpsSign::NonZero)), "bad_amount");
        assert_eq!(ops_currency("usd").unwrap(), "USD");
        assert_eq!(ops_currency("").unwrap(), "CAD");
        for bad in ["US", "USDX", "U$D", "12A"] {
            assert_eq!(refused(ops_currency(bad)), "bad_currency");
        }
        // A server `numeric` read as a number keeps its literal digits.
        let row = prepared(
            Kind::Movement,
            serde_json::from_str(r#"{"id":"x","amount":12345.67,"memo":null}"#).unwrap(),
        );
        assert_eq!(row["amount"], json!("12345.67"));
        assert!(row.get("memo").is_none());
        let row = prepared(
            Kind::Movement,
            json!({"amount": 1.5, "amount_text": "1.50"}),
        );
        assert_eq!(row["amount"], json!("1.50"));
        // A movement's amount survives the outbox digit for digit.
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let e = core
            .ops()
            .ops_save_entity(&OpsEntity {
                legal_name: "Maple".into(),
                ..Default::default()
            })
            .unwrap();
        let a = core
            .ops()
            .ops_save_account(&crate::ops_finance::OpsAccount {
                entity_id: e,
                name: "Operating".into(),
                currency: "usd".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops()
            .ops_save_movement(&OpsMovement {
                account_id: a,
                amount: "123456789012345678.91".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let row = s.tables["finance_movements"].values().next().unwrap();
        assert_eq!(row["amount"], json!("123456789012345678.91"));
        assert_eq!(row["currency"], json!("USD"));
    }

    #[test]
    fn signing_out_wipes_the_organization() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        core.ops()
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sign_out().unwrap();
        core.verify_code("ada@maple.ca", "1").unwrap();
        assert_eq!(core.ops().ops_memberships().unwrap().len(), 0);
        assert_eq!(core.ops().ops_companies().unwrap().len(), 0);
        assert_eq!(core.ops().ops_team().unwrap().len(), 0);
    }

    #[test]
    fn what_the_server_writes_is_read_and_a_notification_is_marked_read() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let me = core.ops().ops_my_member_id().unwrap().unwrap();
        let n = Uuid::new_v4().to_string();
        let audit = Uuid::new_v4().to_string();
        {
            let mut s = fake.0.lock().unwrap();
            s.tables.entry("notifications".into()).or_default().insert(
                n.clone(),
                json!({
                "id": n, "organization_id": org, "member_id": me, "kind": "task_due",
                "title_en": "A task is due", "title_fr": "Une tâche est due",
                "body_en": "", "body_fr": "", "route_link": "/work", "read_at": null,
                "created_at": "2026-11-23T09:00:00Z"}),
            );
            s.tables.entry("audit_events".into()).or_default().insert(
                audit.clone(),
                json!({
                "id": audit, "organization_id": org, "actor_user_id": USER, "action": "update",
                "entity_type": "tasks", "entity_id": n,
                "detail": {"changed": ["status"], "status": {"from": "open", "to": "done"}},
                "created_at": "2026-11-23T09:00:00Z"}),
            );
        }
        core.sync().unwrap();
        let list = core.ops().ops_notifications().unwrap();
        assert_eq!(list[0].title_fr, "Une tâche est due");
        assert_eq!(
            core.ops()
                .ops_home("2026-11-23T12:00:00-05:00")
                .unwrap()
                .unread_notifications,
            1
        );
        core.ops().ops_mark_notification_read(&n).unwrap();
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            let (_, fields) = s
                .patches
                .iter()
                .rfind(|(t, _)| t == "notifications")
                .unwrap();
            assert_eq!(fields.as_object().unwrap().len(), 1, "only read_at");
            assert!(s.tables["notifications"][&n]["read_at"].is_string());
        }
        let trail = core.ops().ops_audit_events().unwrap();
        assert_eq!(trail[0].action, "update");
        assert!(trail[0].detail.contains("\"to\":\"done\""));
        assert_eq!(
            refused(core.ops().ops_delete_record("audit_event", &audit)),
            "not_allowed"
        );
        core.ops().ops_delete_record("notification", &n).unwrap();
        assert_eq!(core.ops().ops_notifications().unwrap().len(), 0);
    }

    #[test]
    fn a_large_server_collection_is_read_page_by_page() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let me = core.ops().ops_my_member_id().unwrap().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let rows = s.tables.entry("notifications".into()).or_default();
            for i in 0..1005usize {
                let id = format!("00000000-0000-0000-0000-{i:012x}");
                rows.insert(
                    id.clone(),
                    json!({"id": id, "organization_id": org, "member_id": me, "kind": "task_due",
                           "title_en": "A task is due", "title_fr": "Une tâche est due",
                           "body_en": "", "body_fr": "", "route_link": "/work", "read_at": null,
                           "created_at": "2026-11-23T09:00:00Z"}),
                );
            }
        }
        core.sync().unwrap();
        assert_eq!(core.ops().ops_notifications().unwrap().len(), 1005);
        let s = fake.0.lock().unwrap();
        assert!(
            s.log
                .iter()
                .filter(|l| l.starts_with("get notifications"))
                .count()
                > 1,
            "one PostgREST answer cannot hold the collection"
        );
        let terminal = "id=gt.00000000-0000-0000-0000-0000000003ec";
        assert!(
            s.read_paths
                .iter()
                .any(|p| p.starts_with("/rest/v1/notifications?") && p.contains(terminal)),
            "the terminal empty-page read is required: {:?}",
            s.read_paths
        );
    }

    #[test]
    fn a_capped_ops_invitation_page_still_lists_every_invitation() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let target = format!("00000000-0000-4000-8000-{:012x}", 500);
        {
            let mut server = fake.0.lock().unwrap();
            let rows = server.tables.entry("org_invites".into()).or_default();
            for index in 0..=500 {
                let id = format!("00000000-0000-4000-8000-{index:012x}");
                rows.insert(
                    id.clone(),
                    json!({
                        "id": id,
                        "organization_id": org,
                        "email": format!("invitee-{index}@example.ca"),
                        "role": "member",
                        "granted_modules": [],
                        "access_expires_at": null,
                        "expires_at": "2027-01-02T00:00:00Z",
                        "created_at": format!("2026-12-19T00:{:02}:{:02}Z", index / 60, index % 60),
                        "accepted_at": null,
                    }),
                );
            }
        }

        let invitations = core.ops().ops_invitations().unwrap();

        assert_eq!(invitations.len(), 501);
        assert!(invitations.iter().any(|row| row.id == target));
        assert_eq!(
            invitations.first().map(|row| row.id.as_str()),
            Some(target.as_str())
        );
        let terminal = format!("id=gt.{target}");
        assert!(
            fake.0
                .lock()
                .unwrap()
                .read_paths
                .iter()
                .any(|path| path.starts_with("/rest/v1/org_invites?") && path.contains(&terminal)),
            "the terminal empty-page read is required"
        );
    }

    #[test]
    fn malformed_ops_invitation_evidence_fails_closed() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("org_invites".into())
            .or_default()
            .insert(
                "bad".into(),
                json!({"id": "not-a-uuid", "organization_id": org, "email": "bad@example.ca",
                   "role": "member", "granted_modules": [], "access_expires_at": null,
                   "expires_at": "2027-01-02T00:00:00Z", "created_at": "2026-12-19T00:00:00Z",
                   "accepted_at": null}),
            );

        let Err(CoreError::Server(failure)) = core.ops().ops_invitations() else {
            panic!("malformed Ops invitation evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[test]
    fn duplicated_ops_invitation_evidence_fails_closed() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let duplicated = "00000000-0000-4000-8000-0000000000d1";
        {
            let mut server = fake.0.lock().unwrap();
            let rows = server.tables.entry("org_invites".into()).or_default();
            for key in ["a", "b"] {
                rows.insert(
                    key.into(),
                    json!({"id": duplicated, "organization_id": org, "email": format!("{key}@example.ca"),
                           "role": "member", "granted_modules": [], "access_expires_at": null,
                           "expires_at": "2027-01-02T00:00:00Z", "created_at": "2026-12-19T00:00:00Z",
                           "accepted_at": null}),
                );
            }
        }

        let Err(CoreError::Server(failure)) = core.ops().ops_invitations() else {
            panic!("duplicated Ops invitation evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[test]
    fn a_malformed_ops_paging_key_fails_closed() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let me = core.ops().ops_my_member_id().unwrap().unwrap();
        fake.0.lock().unwrap().tables.entry("notifications".into()).or_default().insert(
            "bad".into(),
            json!({"id": "not-a-uuid", "organization_id": org, "member_id": me, "kind": "task_due",
                   "title_en": "A task is due", "title_fr": "Une tâche est due",
                   "body_en": "", "body_fr": "", "route_link": "/work", "read_at": null,
                   "created_at": "2026-11-23T09:00:00Z"}),
        );
        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("malformed paging key did not fail closed")
        };
        assert_eq!(failure, "bad_response");
    }

    #[test]
    fn a_duplicated_ops_paging_key_fails_closed() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let me = core.ops().ops_my_member_id().unwrap().unwrap();
        let duplicated = "00000000-0000-4000-8000-0000000000d1";
        {
            let mut s = fake.0.lock().unwrap();
            let rows = s.tables.entry("notifications".into()).or_default();
            for key in ["a", "b"] {
                rows.insert(
                    key.into(),
                    json!({"id": duplicated, "organization_id": org, "member_id": me, "kind": "task_due",
                           "title_en": format!("Duplicate {key}"), "title_fr": "Une tâche est due",
                           "body_en": "", "body_fr": "", "route_link": "/work", "read_at": null,
                           "created_at": "2026-11-23T09:00:00Z"}),
                );
            }
        }
        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("duplicated paging key did not fail closed")
        };
        assert_eq!(failure, "bad_pagination");
    }

    #[test]
    fn a_malformed_ops_team_row_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let core = core(&fake);
        core.ops().ops_create_organization("Maple").unwrap();
        assert_eq!(core.ops().ops_team().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .malformed_rows
            .insert("ops_team".into());

        let Err(CoreError::Server(failure)) = core.ops().ops_door() else {
            panic!("malformed Ops team row evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.ops().ops_team().unwrap().len(), 1);
    }

    #[test]
    fn a_malformed_ops_team_shape_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let core = core(&fake);
        core.ops().ops_create_organization("Maple").unwrap();
        assert_eq!(core.ops().ops_team().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .object_reads
            .insert("ops_team".into());

        let Err(CoreError::Server(failure)) = core.ops().ops_door() else {
            panic!("malformed Ops team evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.ops().ops_team().unwrap().len(), 1);
    }

    #[test]
    fn a_malformed_ops_membership_row_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let core = core(&fake);
        core.ops().ops_create_organization("Maple").unwrap();
        assert_eq!(core.ops().ops_memberships().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .malformed_rows
            .insert("ops_memberships".into());

        let Err(CoreError::Server(failure)) = core.ops().ops_door() else {
            panic!("malformed Ops membership row evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.ops().ops_memberships().unwrap().len(), 1);
    }

    #[test]
    fn a_malformed_ops_membership_shape_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let core = core(&fake);
        core.ops().ops_create_organization("Maple").unwrap();
        assert_eq!(core.ops().ops_memberships().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .object_reads
            .insert("ops_memberships".into());

        let Err(CoreError::Server(failure)) = core.ops().ops_door() else {
            panic!("malformed Ops membership evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.ops().ops_memberships().unwrap().len(), 1);
    }

    #[test]
    fn a_malformed_ops_collection_shape_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let me = core.ops().ops_my_member_id().unwrap().unwrap();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("notifications".into())
            .or_default()
            .insert(
                "n".into(),
                json!({"id": "00000000-0000-4000-8000-000000000103", "organization_id": org,
                   "member_id": me, "kind": "task_due", "title_en": "A task is due",
                   "title_fr": "Une tâche est due", "body_en": "", "body_fr": "",
                   "route_link": "/work", "read_at": null, "created_at": "2026-11-23T09:00:00Z"}),
            );
        core.sync().unwrap();
        assert_eq!(core.ops().ops_notifications().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .object_reads
            .insert("notifications".into());

        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("malformed collection shape did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.ops().ops_notifications().unwrap().len(), 1);
    }

    #[test]
    fn without_an_organization_lists_are_empty_and_acts_say_so() {
        let fake = Fake::default();
        let core = core(&fake);
        assert_eq!(core.ops().ops_memberships().unwrap().len(), 0);
        assert_eq!(core.ops().ops_companies().unwrap().len(), 0);
        assert_eq!(
            refused(core.ops().ops_leave_organization()),
            "no_organization"
        );
    }
}

//! Dutiva Ops (ADR-0023): an organization's operating record, cached on the
//! device and synced, as Press's desk is (ADR-0022).
//!
//! - **The door:** claim any invitation waiting for this email
//!   (`ops_claim_invitations`), read the member's organizations
//!   (`ops_memberships`: the role, a consultant's `granted_modules`, the
//!   access window, `expired`), or create one (`ops_create_org`; its
//!   creator is its owner). Leaving keeps the last owner. Owners and
//!   admins manage the team online (`ops_set_role`, `ops_remove_member`,
//!   invitations).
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
//!
//! Ops records; people act: nothing here transmits (a comms draft is handed
//! to the person's own mail as a `mailto:`).

use std::fmt::Write as _;
use std::str::FromStr;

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

const ACTIVE_ORG: &str = "ops_active_organization";
/// Meta key prefix: the member's own `organization_members.id`, by
/// organization, as the last sync read the team.
const MEMBER_ID: &str = "ops_member_id:";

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

fn is_deleted(v: &Value) -> bool {
    v.get(DELETED).and_then(Value::as_bool) == Some(true)
}

// ------------------------------------------------------------------ types

/// One of the member's organizations, as the door last read it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsMembership {
    /// The organization's id.
    pub organization_id: String,
    /// Its name.
    pub name: String,
    /// `owner`, `admin`, `manager`, `professional`, `member`, `consultant`
    /// or `viewer`.
    pub role: String,
    /// A consultant's modules; empty for every other role.
    pub granted_modules: Vec<String>,
    /// When the member's access ends (RFC 3339), if it does.
    pub access_expires_at: Option<String>,
    /// The server's flag: the window had passed when the door read it.
    pub expired: bool,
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

    /// Whether this member manages the team (`owner`, `admin`).
    #[must_use]
    pub fn manages(&self) -> bool {
        !self.is_expired() && matches!(self.role.as_str(), "owner" | "admin")
    }

    /// `can_reach_module`: reads.
    #[must_use]
    pub fn reaches(&self, module: &str) -> bool {
        OPS_MODULES.contains(&module)
            && !self.is_expired()
            && (self.role != "consultant" || self.granted_modules.iter().any(|m| m == module))
    }

    /// `can_write_module`: inserts and updates.
    #[must_use]
    pub fn writes(&self, module: &str) -> bool {
        let Some(floor) = module_floor(module, false) else {
            return false;
        };
        if self.is_expired() {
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
        !self.is_expired()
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

/// A member of the active organization's team, as the last sync read it.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsTeamMember {
    /// The membership's id (`organization_members.id`): what an assignee,
    /// an owner or an author names.
    pub id: String,
    /// The person's account id: what the team's calls name.
    pub user_id: String,
    /// Their role.
    pub role: String,
    /// A consultant's modules.
    pub granted_modules: Vec<String>,
    /// When their access ends, if it does.
    pub access_expires_at: Option<String>,
    /// When they joined.
    pub joined_at: Option<String>,
}

/// An invitation to the active organization, waiting to be claimed.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsInvitation {
    /// Its id.
    pub id: String,
    /// The address invited (lower-cased).
    pub email: String,
    /// The role it gives.
    pub role: String,
    /// A consultant's modules.
    pub granted_modules: Vec<String>,
    /// The membership's window once claimed.
    pub access_expires_at: Option<String>,
    /// When the invitation itself lapses.
    pub expires_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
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

/// One entry of the organization's audit trail (owners and admins).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsAuditEvent {
    /// Its id.
    pub id: String,
    /// Who did it (an account id), if known.
    pub actor_user_id: Option<String>,
    /// `insert`, `update`, `delete` or `export`.
    pub action: String,
    /// The table it touched.
    pub entity_type: String,
    /// The row it touched.
    pub entity_id: Option<String>,
    /// What changed, as the server's JSON (`{"changed": [...]}` and a
    /// lifecycle column's from and to).
    pub detail: String,
    /// When.
    pub created_at: Option<String>,
}

/// A proposal Helm filed (read here; settled through Helm, build step 5).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsHelmProposal {
    /// Its id.
    pub id: String,
    /// The member it is for; none for an organization-wide one.
    pub member_id: Option<String>,
    /// The tool it would run.
    pub tool_id: String,
    /// What it would do, in English.
    pub summary_en: String,
    /// What it would do, in French.
    pub summary_fr: String,
    /// `proposed`, `confirmed`, `dismissed`, `executed`, `failed`.
    pub status: String,
    /// `chat` or `sweep`.
    pub origin: String,
    /// When it was filed.
    pub created_at: Option<String>,
}

/// One recently changed record, for Home.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsRecentItem {
    /// `document` or `knowledge`.
    pub kind: String,
    /// Its id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// When it last changed (or was made).
    pub at: String,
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
        }
    }

    fn from_code(code: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|k| k.code() == code)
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
            Self::Member | Self::Notification | Self::AuditEvent | Self::HelmProposal => &[],
        }
    }

    fn access(self) -> Access {
        match self {
            Self::DocumentVersion => Access::InsertOnly,
            Self::Member | Self::WorkflowRun | Self::AuditEvent | Self::HelmProposal => {
                Access::ReadOnly
            }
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

    /// Columns that point at rows the same sync may only just send (the
    /// document's current version, a parent entity, a merged contact, a
    /// holding's deal): sent after everything else, the insert carrying
    /// the value given here.
    fn deferred(self) -> &'static [(&'static str, &'static str)] {
        match self {
            Self::Contact => &[("merged_into_id", "")],
            Self::Entity => &[("parent_entity_id", "")],
            Self::Holding => &[("source_deal_id", "")],
            Self::Document => &[("current_version_id", ""), ("status", "draft")],
            _ => &[],
        }
    }

    /// What the sync reads, past `select=` and the organization.
    fn select(self) -> String {
        if self == Self::Member {
            return "id,user_id,role,granted_modules,access_expires_at,joined_at".to_owned();
        }
        let mut s = "*".to_owned();
        for c in self.numeric() {
            let _ = write!(s, ",{c}_text:{c}::text");
        }
        s
    }

    fn read_filter(self) -> &'static str {
        match self {
            Self::Notification | Self::AuditEvent => "&order=created_at.desc&limit=200",
            Self::HelmProposal => "&order=created_at.desc&limit=100",
            Self::WorkflowRun => "&order=fired_at.desc&limit=200",
            _ => "",
        }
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
    if m.is_expired() {
        return false;
    }
    match kind {
        Kind::Member | Kind::Notification | Kind::HelmProposal => true,
        Kind::AuditEvent => m.manages(),
        k => k.modules().iter().any(|module| m.reaches(module)),
    }
}

fn kind_writes(m: &OpsMembership, kind: Kind) -> bool {
    match kind.access() {
        Access::Write | Access::InsertOnly => kind.modules().iter().any(|module| m.writes(module)),
        Access::Own => !m.is_expired(),
        Access::ReadOnly => false,
    }
}

fn kind_deletes(m: &OpsMembership, kind: Kind) -> bool {
    match kind.access() {
        Access::Write => kind.modules().iter().any(|module| m.deletes(module)),
        Access::Own => !m.is_expired(),
        Access::InsertOnly | Access::ReadOnly => false,
    }
}

/// A stored row made ready to read into a type: nulls dropped (so a
/// default stands in) and a `numeric` the server sent as a number kept as
/// its literal text; a column read as text (`value_text`) takes its place.
fn prepared(kind: Kind, mut v: Value) -> Value {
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
        o.retain(|_, x| !x.is_null());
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

/// A typed number, cleaned: spaces (also the no-break ones), a `$` and a
/// thousands separator gone, a lone comma read as the decimal mark
/// (`1 234,50`). `None` when it is not a plain decimal.
fn clean_number(input: &str) -> Option<Decimal> {
    let s: String = input
        .trim()
        .chars()
        .filter(|c| !matches!(c, ' ' | '\u{a0}' | '\u{202f}' | '$'))
        .collect();
    let s = if s.contains('.') {
        s.replace(',', "")
    } else {
        s.replace(',', ".")
    };
    let digits = s.strip_prefix('-').unwrap_or(&s);
    if digits.is_empty()
        || !digits.chars().all(|c| c.is_ascii_digit() || c == '.')
        || digits.matches('.').count() > 1
    {
        return None;
    }
    Decimal::from_str(&s).ok()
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
        .and_then(|v| Decimal::from_str(v.trim()).ok())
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

fn modules_ok(role: &str, modules: &[String]) -> bool {
    modules.iter().all(|m| OPS_MODULES.contains(&m.as_str()))
        && (role == "consultant") != modules.is_empty()
}

// ------------------------------------------------------------------- store

/// A queued row: its kind, id, revision, body, and whether the server
/// already holds it.
type Queued = (Kind, String, i64, Value, bool);

impl Store {
    fn ops_replace_memberships(&self, memberships: &[OpsMembership]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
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
        tx.commit()?;
        Ok(())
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
                    Ok(OpsMembership {
                        organization_id,
                        name,
                        role,
                        granted_modules: serde_json::from_str(&modules)?,
                        access_expires_at,
                        expired,
                    })
                },
            )
            .collect()
    }

    fn ops_put(&self, kind: Kind, org: &str, id: &str, body: &Value) -> Result<()> {
        self.conn.execute(
            "INSERT INTO ops_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 1, 0, NULL)
             ON CONFLICT (kind, id) DO UPDATE SET
               body = excluded.body, revision = ops_records.revision + 1, error = NULL",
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

    fn ops_records(&self, kind: Kind, org: &str) -> Result<Vec<(Value, OpsSyncState)>> {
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
                        .map(|b| (kind, id, rev, b, on_server))
                        .map_err(Into::into),
                )
            })
            .collect::<Result<_>>()?;
        // Parents before children; within a kind, in the order made.
        out.sort_by_key(|(kind, ..)| Kind::ALL.iter().position(|k| k == kind));
        Ok(out)
    }

    fn ops_forget(&self, kind: Kind, id: &str) -> Result<()> {
        self.conn.execute(
            "DELETE FROM ops_records WHERE kind = ?1 AND id = ?2",
            params![kind.code(), id],
        )?;
        Ok(())
    }

    fn ops_sent(&self, kind: Kind, id: &str, revision: i64, error: Option<&str>) -> Result<()> {
        self.conn.execute(
            "UPDATE ops_records SET sent = max(sent, ?3), error = ?4,
               on_server = on_server OR ?4 IS NULL
             WHERE kind = ?1 AND id = ?2",
            params![kind.code(), id, revision, error],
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
    fn ops_apply(&self, kind: Kind, org: &str, rows: &[Value]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "DELETE FROM ops_records WHERE kind = ?1 AND organization_id = ?2
             AND revision <= sent AND error IS NULL",
            params![kind.code(), org],
        )?;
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
}

// -------------------------------------------------------------------- core

impl Core {
    fn ops_product(&self) -> Result<()> {
        if self.remote.domain() == "ops" {
            Ok(())
        } else {
            Err(invalid("not_ops"))
        }
    }

    /// One online call, renewing the session once if it had lapsed.
    fn ops_call<T>(&self, session: &mut Session, call: impl Fn(&str) -> Result<T>) -> Result<T> {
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
        let out = self.ops_call(&mut session, |t| self.remote.rpc(t, name, args))?;
        match out.get("error").and_then(Value::as_str) {
            Some(code) => Err(invalid(code)),
            None => Ok(out),
        }
    }

    /// The organizations this member belongs to, as last read (offline);
    /// an expired one included, flagged.
    ///
    /// # Errors
    /// `InvalidOps("not_ops")` outside Ops; a store failure.
    pub fn ops_memberships(&self) -> Result<Vec<OpsMembership>> {
        self.ops_product()?;
        self.db().ops_memberships()
    }

    /// The organization the member works in: the one chosen, else the first.
    ///
    /// # Errors
    /// As [`Core::ops_memberships`].
    pub fn ops_active_membership(&self) -> Result<Option<OpsMembership>> {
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
    pub fn set_ops_active_organization(&self, organization_id: &str) -> Result<()> {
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
    pub fn ops_door(&self) -> Result<OpsDoor> {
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
        let memberships: Vec<OpsMembership> = rows.as_array().map_or_else(Vec::new, |rows| {
            rows.iter()
                .filter_map(|r| {
                    Some(OpsMembership {
                        organization_id: r.get("organization_id")?.as_str()?.to_owned(),
                        name: r.get("name")?.as_str()?.to_owned(),
                        role: r.get("role")?.as_str()?.to_owned(),
                        granted_modules: r
                            .get("granted_modules")
                            .and_then(Value::as_array)
                            .map_or_else(Vec::new, |a| {
                                a.iter()
                                    .filter_map(Value::as_str)
                                    .map(str::to_owned)
                                    .collect()
                            }),
                        access_expires_at: r
                            .get("access_expires_at")
                            .and_then(Value::as_str)
                            .map(str::to_owned),
                        expired: r.get("expired").and_then(Value::as_bool) == Some(true),
                    })
                })
                .collect()
        });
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

    /// Reads an organization's team and keeps the member's own id; an
    /// expired member reads none (and keeps none).
    fn ops_read_team(&self, session: &mut Session, m: &OpsMembership) -> Result<()> {
        let org = &m.organization_id;
        let mine = format!("{MEMBER_ID}{org}");
        if m.is_expired() {
            self.db().ops_apply(Kind::Member, org, &[])?;
            return self.db().meta_set(&mine, None);
        }
        let org_id = Uuid::parse_str(org).map_err(|_| invalid("bad_organization"))?;
        let path = format!(
            "/rest/v1/organization_members?select={}&organization_id=eq.{org_id}",
            Kind::Member.select()
        );
        let rows = self.ops_call(session, |t| self.remote.get_rows(t, &path))?;
        let rows = rows.as_array().cloned().unwrap_or_default();
        let me = rows
            .iter()
            .find(|r| r.get("user_id").and_then(Value::as_str) == Some(session.user_id.as_str()))
            .and_then(|r| r.get("id").and_then(Value::as_str))
            .map(str::to_owned);
        let db = self.db();
        db.ops_apply(Kind::Member, org, &rows)?;
        db.meta_set(&mine, me.as_deref())
    }

    /// Creates the member's organization (self-serve); they are its owner
    /// and work in it.
    ///
    /// # Errors
    /// `InvalidOps` (`blank_name`, `too_long`, `not_signed_in`); the
    /// remote's errors.
    pub fn ops_create_organization(&self, name: &str) -> Result<OpsDoor> {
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
    pub fn ops_leave_organization(&self) -> Result<OpsDoor> {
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
    pub fn ops_my_member_id(&self) -> Result<Option<String>> {
        let Some(m) = self.ops_active_membership()? else {
            return Ok(None);
        };
        self.db()
            .meta_get(&format!("{MEMBER_ID}{}", m.organization_id))
    }

    /// The active organization's team, by role then joining (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_team(&self) -> Result<Vec<OpsTeamMember>> {
        let mut out = self.ops_list(Kind::Member, |_: &mut OpsTeamMember, _| {})?;
        out.sort_by(|a, b| {
            ops_role_rank(&b.role)
                .cmp(&ops_role_rank(&a.role))
                .then(a.joined_at.cmp(&b.joined_at))
        });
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
    pub fn ops_set_role(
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
    pub fn ops_remove_member(&self, user_id: &str) -> Result<()> {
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
    /// admins): any role but owner, a consultant into at least one module,
    /// the membership's window once claimed. Nothing is sent: the app hands
    /// the invitation to the inviter's own mail.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_email`, `bad_role`, `bad_modules`,
    /// `bad_expiry`, `duplicate`); the remote's errors.
    pub fn ops_invite(
        &self,
        email: &str,
        role: &str,
        modules: &[String],
        access_expires_at: Option<&str>,
    ) -> Result<()> {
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
        let mut session = self.fresh_session()?;
        let row = json!({
            "organization_id": m.organization_id, "email": email, "role": role,
            "granted_modules": modules, "access_expires_at": expires,
            "invited_by": session.user_id,
        });
        match self.ops_call(&mut session, |t| {
            self.remote.insert_member_row(t, "org_invites", &row)
        }) {
            Err(CoreError::Rejected(code)) if code == "23505" => Err(invalid("duplicate")),
            other => other,
        }
    }

    /// The active organization's open invitations (online; owners and
    /// admins).
    ///
    /// # Errors
    /// `InvalidOps("not_allowed")`; the remote's errors.
    pub fn ops_invitations(&self) -> Result<Vec<OpsInvitation>> {
        let m = self.ops_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        let path = format!(
            "/rest/v1/org_invites?select=id,email,role,granted_modules,access_expires_at,expires_at,created_at\
             &organization_id=eq.{org}&accepted_at=is.null&order=created_at.desc"
        );
        let mut session = self.fresh_session()?;
        let rows = self.ops_call(&mut session, |t| self.remote.get_rows(t, &path))?;
        Ok(rows
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|r| serde_json::from_value(prepared(Kind::Member, r.clone())).ok())
            .collect())
    }

    /// Withdraws an open invitation (online; owners and admins).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `not_found`); the remote's errors.
    pub fn ops_withdraw_invitation(&self, id: &str) -> Result<()> {
        let m = self.ops_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        let id = Uuid::parse_str(id.trim()).map_err(|_| invalid("not_found"))?;
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        let path = format!("/rest/v1/org_invites?id=eq.{id}&organization_id=eq.{org}");
        let mut session = self.fresh_session()?;
        self.ops_call(&mut session, |t| self.remote.delete_rows(t, &path))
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
            .filter(|(v, _)| !is_deleted(v))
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
        v.filter(|v| !is_deleted(v))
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
            if held.is_none_or(|v| is_deleted(&v)) {
                return Err(invalid("not_found"));
            }
            id
        };
        let stored = self.db().ops_record(kind, &org, &id)?;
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
        self.db().ops_put(kind, &org, &id, &body)?;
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
    /// the server on the next sync; rows the server deletes with it leave
    /// this device too.
    pub(crate) fn ops_delete(&self, kind: Kind, id: &str) -> Result<()> {
        let m = self.ops_active()?;
        if !kind_deletes(&m, kind) {
            return Err(invalid("not_allowed"));
        }
        let mut body = self.ops_body(kind, id)?;
        let id = body["id"].as_str().unwrap_or_default().to_owned();
        body[DELETED] = Value::Bool(true);
        self.db().ops_put(kind, &m.organization_id, &id, &body)?;
        self.ops_cascade(&m.organization_id, kind, &id)
    }

    fn ops_cascade(&self, org: &str, kind: Kind, id: &str) -> Result<()> {
        for (child, column) in kind.cascades() {
            let rows = self.db().ops_records(*child, org)?;
            for (v, _) in rows {
                if v.get(*column).and_then(Value::as_str) == Some(id)
                    && let Some(child_id) = v.get("id").and_then(Value::as_str)
                {
                    self.db().ops_forget(*child, child_id)?;
                    self.ops_cascade(org, *child, child_id)?;
                }
            }
        }
        Ok(())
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
    pub fn ops_delete_record(&self, kind: &str, id: &str) -> Result<()> {
        let k = Kind::from_code(kind.trim()).ok_or_else(|| invalid("not_found"))?;
        match k.access() {
            Access::InsertOnly => Err(invalid("immutable")),
            Access::ReadOnly => Err(invalid("not_allowed")),
            Access::Write | Access::Own => self.ops_delete(k, id),
        }
    }

    // ------------------------------------------- what the server writes

    /// The member's notifications, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_notifications(&self) -> Result<Vec<OpsNotification>> {
        let mut out = self.ops_list(Kind::Notification, |n: &mut OpsNotification, s| n.sync = s)?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Marks a notification read (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_found`, `no_organization`).
    pub fn ops_mark_notification_read(&self, id: &str) -> Result<()> {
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

    /// The organization's audit trail, newest first (owners and admins; the
    /// latest 200 as the last sync read them).
    ///
    /// # Errors
    /// A store failure.
    pub fn ops_audit_events(&self) -> Result<Vec<OpsAuditEvent>> {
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
    pub fn ops_helm_proposals(&self) -> Result<Vec<OpsHelmProposal>> {
        let mut out = self.ops_list(Kind::HelmProposal, |_: &mut OpsHelmProposal, _| {})?;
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
    pub fn ops_home(&self, now: &str) -> Result<OpsHome> {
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
        if m.is_expired() {
            // Past the window the member reaches nothing: the copies go.
            for kind in Kind::ALL {
                self.db().ops_apply(kind, &org, &[])?;
            }
            return Ok(0);
        }
        let mut pushed = 0;
        let queued = self.db().ops_queued(&org)?;
        // Steps reordered on a plan: each first to a free place, so no two
        // share a position at any moment (`plan_steps_position_uniq`).
        for (kind, id, _, body, on_server) in &queued {
            if *kind == Kind::PlanStep && *on_server && !is_deleted(body) {
                let path = format!("/rest/v1/plan_steps?id=eq.{id}&organization_id=eq.{org_id}");
                let parked = 100_000 + body["position"].as_i64().unwrap_or(0);
                let _ = self.ops_call(session, |t| {
                    self.remote
                        .patch_rows(t, &path, &json!({ "position": parked }))
                });
            }
        }
        let mut later: Vec<(Kind, String, Value)> = Vec::new();
        for (kind, id, revision, body, on_server) in queued {
            if kind.access() == Access::ReadOnly {
                continue;
            }
            let path = format!(
                "/rest/v1/{}?id=eq.{id}&organization_id=eq.{org_id}",
                kind.table()
            );
            if is_deleted(&body) {
                if !on_server {
                    self.db().ops_forget(kind, &id)?;
                    continue;
                }
                match self.ops_call(session, |t| self.remote.delete_rows(t, &path)) {
                    Ok(()) => {
                        self.db().ops_forget(kind, &id)?;
                        pushed += 1;
                    }
                    Err(CoreError::Rejected(code)) => {
                        self.db().ops_sent(kind, &id, revision, Some(&code))?;
                    }
                    Err(e) => return Err(e),
                }
                continue;
            }
            let mut row = prepared(kind, body);
            if let Some(obj) = row.as_object_mut() {
                for c in kind.server_set() {
                    obj.remove(*c);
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
                    later.push((kind, id.clone(), Value::Object(deferred)));
                }
            }
            let sent = self.ops_call(session, |t| {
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
                            .filter(|(k, _)| k.as_str() != "id" && k.as_str() != "organization_id")
                            .map(|(k, v)| (k.clone(), v.clone()))
                            .collect(),
                    };
                    self.remote.patch_rows(t, &path, &Value::Object(fields))
                } else if kind.access() == Access::InsertOnly {
                    self.remote.insert_member_row(t, kind.table(), &row)
                } else {
                    self.remote.upsert_member_row(t, kind.table(), "id", &row)
                }
            });
            let refused = match sent {
                Ok(()) => None,
                Err(CoreError::Rejected(code)) => Some(code),
                Err(e) => return Err(e),
            };
            if refused.is_some() {
                later.retain(|(k, i, _)| !(*k == kind && *i == id));
            }
            self.db()
                .ops_sent(kind, &id, revision, refused.as_deref())?;
            if refused.is_none() {
                pushed += 1;
            }
        }
        for (kind, id, fields) in later {
            let path = format!(
                "/rest/v1/{}?id=eq.{id}&organization_id=eq.{org_id}",
                kind.table()
            );
            match self.ops_call(session, |t| self.remote.patch_rows(t, &path, &fields)) {
                Ok(()) => {}
                Err(CoreError::Rejected(code)) => self.db().ops_refused(kind, &id, &code)?,
                Err(e) => return Err(e),
            }
        }
        for kind in Kind::ALL {
            if kind == Kind::Member {
                continue; // read with the door
            }
            if !kind_reads(&m, kind) {
                self.db().ops_apply(kind, &org, &[])?;
                continue;
            }
            let path = format!(
                "/rest/v1/{}?select={}&organization_id=eq.{org_id}{}",
                kind.table(),
                kind.select(),
                kind.read_filter()
            );
            let rows = self.ops_call(session, |t| self.remote.get_rows(t, &path))?;
            let rows = rows.as_array().cloned().unwrap_or_default();
            self.db().ops_apply(kind, &org, &rows)?;
        }
        Ok(pushed)
    }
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
        /// Every patch's fields, by table.
        pub patches: Vec<(String, Value)>,
        /// Every inserted or upserted row as the core sent it, by table.
        pub sent: Vec<(String, Value)>,
        pub claimed: u32,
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
        fn member(&self, org: &str, user: &str) -> Option<Value> {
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
        fn push_memory(&self, _: &str, _: &crate::memory::MemoryOp) -> Result<()> {
            panic!("Ops has no personal memory vault")
        }
        #[cfg(feature = "memory")]
        fn fetch_memory_changes(
            &self,
            _: &str,
            _: Option<&str>,
            _: Option<&str>,
            _: u32,
        ) -> Result<Vec<crate::memory::ServerMemory>> {
            panic!("Ops has no personal memory vault")
        }
        #[cfg(feature = "checkin")]
        fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<()> {
            panic!("Ops has no check-ins")
        }
        #[cfg(feature = "checkin")]
        fn fetch_checkins(&self, _: &str, _: u32) -> Result<Vec<crate::checkin::ServerCheckin>> {
            panic!("Ops has no check-ins")
        }
        fn rpc(&self, _: &str, name: &str, args: &Value) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            s.log.push(format!("rpc {name}"));
            let org = args["p_org"].as_str().unwrap_or_default().to_owned();
            let my_role = s
                .member(&org, USER)
                .and_then(|m| m["role"].as_str().map(str::to_owned));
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
                            json!({"organization_id": org, "name": s.orgs[org], "role": m["role"],
                                   "granted_modules": m["granted_modules"],
                                   "access_expires_at": m["access_expires_at"], "expired": expired})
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
                _ => Err(CoreError::Rejected("unknown".into())),
            }
        }
        fn get_rows(&self, _: &str, path: &str) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            let table = table_of(path);
            s.log.push(format!("get {table}"));
            let org = param(path, "organization_id").unwrap().to_owned();
            Ok(Value::Array(s.tables.get(&table).map_or_else(
                Vec::new,
                |rows| {
                    rows.values()
                        .filter(|r| r["organization_id"] == json!(org))
                        .cloned()
                        .collect()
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
            s.sent.push((table.to_owned(), row.clone()));
            let id = row["id"]
                .as_str()
                .map_or_else(|| Uuid::new_v4().to_string(), str::to_owned);
            let mut row = row.clone();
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
            s.tables.entry(table.into()).or_default().insert(id, row);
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
        core.ops_create_organization("Maple").unwrap();
        let org = core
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
        core.ops_door().unwrap();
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
    use crate::ops_relationships::OpsCompany;
    use crate::ops_work::OpsTask;

    fn m(role: &str, modules: &[&str], expires: Option<&str>) -> OpsMembership {
        OpsMembership {
            organization_id: "o".into(),
            name: "Maple".into(),
            role: role.into(),
            granted_modules: modules.iter().map(|s| (*s).to_owned()).collect(),
            access_expires_at: expires.map(str::to_owned),
            expired: false,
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
        assert_eq!(core.ops_door().unwrap(), OpsDoor::NeedsOrganization);
        assert_eq!(refused(core.ops_create_organization("  ")), "blank_name");
        assert_eq!(
            refused(core.ops_create_organization(&"x".repeat(201))),
            "too_long"
        );
        let OpsDoor::Member(all) = core.ops_create_organization(" Érable & Cie ").unwrap() else {
            panic!()
        };
        assert_eq!(all.len(), 1);
        assert_eq!(all[0].name, "Érable & Cie");
        assert_eq!(all[0].role, "owner");
        assert!(all[0].manages());
        assert!(fake.0.lock().unwrap().claimed >= 1);
        // The team was read, and the member's own id with it.
        let team = core.ops_team().unwrap();
        assert_eq!(team.len(), 1);
        assert_eq!(team[0].user_id, USER);
        assert_eq!(
            core.ops_my_member_id().unwrap().as_deref(),
            Some(team[0].id.as_str())
        );
        // The last owner stays.
        assert_eq!(refused(core.ops_leave_organization()), "last_owner");
        assert_eq!(
            refused(core.set_ops_active_organization(&Uuid::new_v4().to_string())),
            "not_a_member"
        );
    }

    #[test]
    fn owners_and_admins_manage_the_team_and_the_rules_hold_before_the_call() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let mo = fake.0.lock().unwrap().add_member(&org, OTHER, "member");
        core.ops_door().unwrap();
        assert_eq!(core.ops_team().unwrap().len(), 2);
        let none: &[String] = &[];
        assert_eq!(
            refused(core.ops_set_role(OTHER, "boss", none, None)),
            "bad_role"
        );
        assert_eq!(
            refused(core.ops_set_role(OTHER, "consultant", none, None)),
            "bad_modules"
        );
        assert_eq!(
            refused(core.ops_set_role(OTHER, "member", &["work".to_owned()], None)),
            "bad_modules"
        );
        assert_eq!(
            refused(core.ops_set_role(OTHER, "consultant", &["payroll".to_owned()], None)),
            "bad_modules"
        );
        assert_eq!(
            refused(core.ops_set_role(OTHER, "owner", none, Some("2027-01-01T00:00:00Z"))),
            "bad_expiry"
        );
        core.ops_set_role(
            OTHER,
            "consultant",
            &["finance".to_owned()],
            Some("2027-01-01"),
        )
        .unwrap();
        let them = core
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
            refused(core.ops_set_role(USER, "admin", none, None)),
            "last_owner"
        );
        core.ops_remove_member(OTHER).unwrap();
        assert_eq!(core.ops_team().unwrap().len(), 1);
        // A member manages nothing: refused before any call.
        become_(&core, &fake, &org, "member", &[], None);
        let before = fake.0.lock().unwrap().log.len();
        assert_eq!(refused(core.ops_remove_member(OTHER)), "not_allowed");
        assert_eq!(
            refused(core.ops_invite("x@y.ca", "member", none, None)),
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
            refused(core.ops_invite("not an email", "member", none, None)),
            "bad_email"
        );
        assert_eq!(
            refused(core.ops_invite("a@b.ca", "owner", none, None)),
            "bad_role"
        );
        assert_eq!(
            refused(core.ops_invite("a@b.ca", "consultant", none, None)),
            "bad_modules"
        );
        core.ops_invite(
            " Cora@Advisors.CA ",
            "consultant",
            &["governance".to_owned()],
            None,
        )
        .unwrap();
        let s = fake.0.lock().unwrap();
        let inv = s.tables["org_invites"].values().next().unwrap();
        assert_eq!(inv["email"], json!("cora@advisors.ca"));
        assert_eq!(inv["invited_by"], json!(USER));
    }

    #[test]
    fn a_consultant_sees_and_drafts_only_what_is_granted() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let entity = core
            .ops_save_entity(&OpsEntity {
                legal_name: "Maple Holdings".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops_save_company(&OpsCompany {
            name: "Birch".into(),
            ..Default::default()
        })
        .unwrap();
        core.ops_save_task(&OpsTask {
            title: "File the return".into(),
            ..Default::default()
        })
        .unwrap();
        core.sync().unwrap();
        become_(&core, &fake, &org, "consultant", &["governance"], None);
        // Work and relationships are absent, not greyed; the entity is reached
        // through governance.
        assert_eq!(core.ops_tasks().unwrap().len(), 0);
        assert_eq!(core.ops_companies().unwrap().len(), 0);
        assert_eq!(core.ops_entities().unwrap().len(), 1);
        assert_eq!(
            refused(core.ops_save_task(&OpsTask {
                title: "x".into(),
                ..Default::default()
            })),
            "not_allowed"
        );
        assert_eq!(
            refused(core.ops_delete_record("entity", &entity)),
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
        assert_eq!(core.ops_audit_events().unwrap().len(), 0);
    }

    #[test]
    fn an_expired_grant_reaches_nothing_and_may_still_leave() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        core.ops_save_company(&OpsCompany {
            name: "Birch".into(),
            ..Default::default()
        })
        .unwrap();
        core.sync().unwrap();
        fake.0.lock().unwrap().add_member(&org, OTHER, "owner");
        become_(
            &core,
            &fake,
            &org,
            "admin",
            &[],
            Some("2020-01-01T00:00:00Z"),
        );
        let m = core.ops_active_membership().unwrap().unwrap();
        assert!(m.expired && m.is_expired());
        assert_eq!(core.ops_companies().unwrap().len(), 0);
        assert_eq!(core.ops_team().unwrap().len(), 0);
        assert_eq!(
            refused(core.ops_save_company(&OpsCompany {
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
        assert_eq!(
            core.ops_leave_organization().unwrap(),
            OpsDoor::NeedsOrganization
        );
    }

    #[test]
    fn each_role_writes_and_deletes_by_the_floors() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let entity = core
            .ops_save_entity(&OpsEntity {
                legal_name: "Maple".into(),
                ..Default::default()
            })
            .unwrap();
        let company = core
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        become_(&core, &fake, &org, "viewer", &[], None);
        assert_eq!(core.ops_entities().unwrap().len(), 1);
        assert_eq!(
            refused(core.ops_save_company(&OpsCompany {
                name: "x".into(),
                ..Default::default()
            })),
            "not_allowed"
        );
        become_(&core, &fake, &org, "member", &[], None);
        core.ops_save_company(&OpsCompany {
            name: "Cedar".into(),
            ..Default::default()
        })
        .unwrap();
        assert_eq!(
            refused(core.ops_save_entity(&OpsEntity {
                legal_name: "x".into(),
                ..Default::default()
            })),
            "not_allowed"
        );
        assert_eq!(
            refused(core.ops_delete_record("company", &company)),
            "not_allowed"
        );
        become_(&core, &fake, &org, "manager", &[], None);
        assert_eq!(
            refused(core.ops_delete_record("entity", &entity)),
            "not_allowed"
        );
        core.ops_delete_record("company", &company).unwrap();
        become_(&core, &fake, &org, "admin", &[], None);
        core.ops_delete_record("entity", &entity).unwrap();
        assert_eq!(core.ops_entities().unwrap().len(), 0);
        assert_eq!(
            refused(core.ops_delete_record("workflow_run", &entity)),
            "not_allowed"
        );
        assert_eq!(
            refused(core.ops_delete_record("nonsense", &entity)),
            "not_found"
        );
    }

    #[test]
    fn the_outbox_inserts_once_updates_after_and_a_refusal_stays_on_its_row() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let birch = core
            .ops_save_company(&OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        assert!(core.ops_companies().unwrap()[0].sync.pending);
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            let row = &s.tables["crm_companies"][&birch];
            assert_eq!(row["organization_id"], json!(org));
            assert!(s.log.contains(&"upsert crm_companies".to_owned()));
        }
        assert!(!core.ops_companies().unwrap()[0].sync.pending);
        // A change to a held row is an update, without the server's columns.
        core.ops_save_company(&OpsCompany {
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
        let cedar = core
            .ops_save_company(&OpsCompany {
                name: "Cedar".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        let c = core
            .ops_companies()
            .unwrap()
            .into_iter()
            .find(|c| c.id == cedar)
            .unwrap();
        assert_eq!(c.sync.error.as_deref(), Some("42501"));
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
        assert_eq!(core.ops_companies().unwrap().len(), 3);
        // A delete is queued and leaves the server; one never sent never calls.
        core.ops_delete_record("company", &birch).unwrap();
        assert_eq!(core.ops_companies().unwrap().len(), 2);
        let local = core
            .ops_save_company(&OpsCompany {
                name: "Gone".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops_delete_record("company", &local).unwrap();
        fake.0.lock().unwrap().log.clear();
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert!(!s.tables["crm_companies"].contains_key(&birch));
        assert_eq!(
            s.log
                .iter()
                .filter(|l| *l == "delete crm_companies")
                .count(),
            1
        );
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
            .ops_save_entity(&OpsEntity {
                legal_name: "Maple".into(),
                ..Default::default()
            })
            .unwrap();
        let a = core
            .ops_save_account(&crate::ops_finance::OpsAccount {
                entity_id: e,
                name: "Operating".into(),
                currency: "usd".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops_save_movement(&OpsMovement {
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
        core.ops_save_company(&OpsCompany {
            name: "Birch".into(),
            ..Default::default()
        })
        .unwrap();
        core.sign_out().unwrap();
        core.verify_code("ada@maple.ca", "1").unwrap();
        assert_eq!(core.ops_memberships().unwrap().len(), 0);
        assert_eq!(core.ops_companies().unwrap().len(), 0);
        assert_eq!(core.ops_team().unwrap().len(), 0);
    }

    #[test]
    fn what_the_server_writes_is_read_and_a_notification_is_marked_read() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let me = core.ops_my_member_id().unwrap().unwrap();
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
        let list = core.ops_notifications().unwrap();
        assert_eq!(list[0].title_fr, "Une tâche est due");
        assert_eq!(
            core.ops_home("2026-11-23T12:00:00-05:00")
                .unwrap()
                .unread_notifications,
            1
        );
        core.ops_mark_notification_read(&n).unwrap();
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
        let trail = core.ops_audit_events().unwrap();
        assert_eq!(trail[0].action, "update");
        assert!(trail[0].detail.contains("\"to\":\"done\""));
        assert_eq!(
            refused(core.ops_delete_record("audit_event", &audit)),
            "not_allowed"
        );
        core.ops_delete_record("notification", &n).unwrap();
        assert_eq!(core.ops_notifications().unwrap().len(), 0);
    }

    #[test]
    fn without_an_organization_lists_are_empty_and_acts_say_so() {
        let fake = Fake::default();
        let core = core(&fake);
        assert_eq!(core.ops_memberships().unwrap().len(), 0);
        assert_eq!(core.ops_companies().unwrap().len(), 0);
        assert_eq!(refused(core.ops_leave_organization()), "no_organization");
    }
}

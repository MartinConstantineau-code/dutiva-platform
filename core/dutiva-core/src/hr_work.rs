//! Dutiva HR's workspace (ADR-0020): the member's organizations, the
//! door that gets them one, and the organization's records, cached on the
//! device and synced.
//!
//! HR's records are an organization's, shared by its members under the HR
//! project's row-level security, not one person's (decision 4). The core
//! keeps the records the member may read, per organization, in the
//! encrypted store, so the app opens and reads offline. A change is
//! drafted on the device and sent through the per-row revision outbox;
//! server compare-and-write admission decides mutable shared rows, and a
//! refusal comes back to the row. Signing out wipes it all.
//!
//! Every record kind is one row shape in `hr_records` (kind, id,
//! organization, the server row as JSON), so a new kind is a table name,
//! its columns and its rules, not a new outbox.

use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::hr_access::{HrModule, HrRole, module_visible};
use crate::remote::Session;
use crate::store::Store;

/// The meta key holding the organization the member is working in.
const ACTIVE_ORG: &str = "hr_active_organization";
/// Rows read per page. The sync pages until the server answers short;
/// this is a request size, never a cap on what the organization can hold.
const SYNC_PAGE: u32 = 1000;
/// Durable identity of one exact application-status mutation, never row data.
const HR_OP_ID: &str = "_op_id";
/// The authoritative row last read beside a conflicted local copy. It stays
/// device-local and is removed once the conflict is resolved.
const SERVER_BODY: &str = "_server_body";

pub(crate) fn invalid(code: &str) -> CoreError {
    CoreError::InvalidHr(code.to_owned())
}

fn compare_write_kind(kind: Kind) -> bool {
    matches!(
        kind,
        Kind::Application
            | Kind::Task
            | Kind::Finding
            | Kind::Policy
            | Kind::Obligation
            | Kind::Person
            | Kind::Case
            | Kind::MemoryFact
            | Kind::Organization
            | Kind::Document
    ) || matches!(kind, Kind::More(_)) && kind.spec().is_some_and(|spec| !spec.insert_only)
}

// ------------------------------------------------------------ memberships

/// One organization the member belongs to.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct HrMembership {
    /// The organization's id.
    pub organization_id: String,
    /// The organization's name.
    pub organization_name: String,
    /// The member's role in it.
    pub role: HrRole,
    /// `granted_modules` as the server holds it (honoured for consultant
    /// and viewer roles only).
    pub granted_modules: Vec<String>,
    /// When the member's access ends (RFC 3339), if it does.
    pub access_expires_at: Option<String>,
}

impl HrMembership {
    /// Whether this member may change the organization's records.
    #[must_use]
    pub fn writes(&self) -> bool {
        self.role.writes()
    }

    /// The HR modules this member may open, in the navigation's order.
    #[must_use]
    pub fn modules(&self) -> Vec<HrModule> {
        HrModule::ALL
            .into_iter()
            .filter(|m| module_visible(self.role, &self.granted_modules, *m))
            .collect()
    }
}

/// Where the door leaves the member.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum HrDoor {
    /// In at least one organization; the active one is set.
    Member(Vec<HrMembership>),
    /// Signed in, in no organization: they create one (self-serve).
    NeedsOrganization,
}

#[derive(Deserialize)]
struct MembershipRow {
    organization_id: String,
    role: String,
    #[serde(default)]
    granted_modules: Option<Vec<String>>,
    #[serde(default)]
    access_expires_at: Option<String>,
    #[serde(default)]
    organizations: Option<OrgName>,
}

#[derive(Deserialize)]
struct OrgName {
    #[serde(default)]
    name: Option<String>,
}

fn parse_memberships(rows: &Value) -> Result<Vec<HrMembership>> {
    let rows: Vec<MembershipRow> = serde_json::from_value(rows.clone())
        .map_err(|_| CoreError::Server("bad_response".into()))?;
    Ok(rows
        .into_iter()
        .filter_map(|r| {
            Some(HrMembership {
                role: HrRole::from_code(&r.role)?,
                organization_id: r.organization_id,
                organization_name: r.organizations.and_then(|o| o.name).unwrap_or_default(),
                granted_modules: r.granted_modules.unwrap_or_default(),
                access_expires_at: r.access_expires_at,
            })
        })
        .collect())
}

// ---------------------------------------------------------------- records

/// The record kinds the core caches, each one server table.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Kind {
    Person,
    Case,
    CaseNote,
    Task,
    Policy,
    Finding,
    Obligation,
    ScoreSnapshot,
    Notification,
    /// The member's own Advisor conversations on the server
    /// (`conversations`): read, never written here (`advisor-chat` writes).
    Conversation,
    /// An Advisor conversation on a `device` or `own` model (ADR-0021):
    /// in the vault only, never sent or read from the server.
    AdvisorLocal,
    /// A generated document (`hr_generated_documents`).
    Document,
    /// A document's version, its content frozen (`hr_document_versions`).
    DocVersion,
    /// A document's audit trail (`hr_document_audit_events`).
    DocAudit,
    /// Who signs a document (`hr_document_recipients`): read here, written
    /// online when it is sent.
    DocRecipient,
    /// A guided workflow's run (`hr_flows`): on this device only.
    FlowRun,
    /// A change in a watched law (`law_updates`): everyone's, read only.
    LawUpdate,
    /// One of `hr_more`'s schema-driven kinds, by its place in `SPECS`.
    More(u8),
    /// The organization's own row (`organizations`): read by its id, and
    /// only ever patched with the fields a member may change.
    Organization,
    /// A fact the Advisor keeps (`hr_advisor_memory_facts`): patched.
    MemoryFact,
    /// A memory change's audit line (`hr_advisor_memory_audit`): sent once.
    MemoryAudit,
    /// A candidate's evidence screening (`hr_evidence_screening`): the
    /// server's assessment, read only (rule 3).
    Screening,
    /// A candidate's work sample (`hr_work_samples`): read only.
    WorkSample,
    /// A candidate's defense interview (`hr_defense_interviews`): read only.
    Interview,
    /// A candidate's five authenticity scores (`hr_authenticity_scores`):
    /// the server's assessment, read only.
    Authenticity,
    /// A document's signature envelope (`hr_document_signatures`): written
    /// online when it is sent, read here.
    DocSignature,
    /// A stored copy of an exported document (`hr_document_exports`):
    /// written online at the export, read here.
    DocExport,
    /// The device's own trail of what it exported (the web's local audit):
    /// on this device only, the velocity guard's memory.
    ExportTrail,
    /// An application to one of the organization's postings, sent through
    /// the careers portal (`candidate_applications`): read, and only its
    /// status patched (ADR-0026, `hr_applications`).
    Application,
}

impl Kind {
    const FIXED: [Self; 28] = [
        Self::Person,
        Self::Case,
        Self::CaseNote,
        Self::Task,
        Self::Policy,
        Self::Finding,
        Self::Obligation,
        Self::ScoreSnapshot,
        Self::Notification,
        Self::Conversation,
        Self::AdvisorLocal,
        Self::Document,
        Self::DocVersion,
        Self::DocAudit,
        Self::DocRecipient,
        Self::FlowRun,
        Self::LawUpdate,
        Self::Organization,
        Self::MemoryFact,
        Self::MemoryAudit,
        Self::Screening,
        Self::WorkSample,
        Self::Interview,
        Self::Authenticity,
        Self::DocSignature,
        Self::DocExport,
        Self::ExportTrail,
        Self::Application,
    ];

    /// The kinds an export carries: the organization's records and the
    /// device's own conversations and runs (not the law feed, everyone's).
    pub(crate) fn exported() -> Vec<Self> {
        Self::all()
            .into_iter()
            .filter(|k| !matches!(k, Self::LawUpdate | Self::MemoryAudit))
            .collect()
    }

    /// Every kind: the fixed ones, then `hr_more`'s.
    fn all() -> Vec<Self> {
        let more =
            (0..crate::hr_more::SPECS.len()).filter_map(|i| u8::try_from(i).ok().map(Self::More));
        Self::FIXED.into_iter().chain(more).collect()
    }

    fn spec(self) -> Option<&'static crate::hr_more::Spec> {
        match self {
            Self::More(i) => crate::hr_more::SPECS.get(usize::from(i)),
            _ => None,
        }
    }

    pub(crate) fn code(self) -> &'static str {
        if let Some(s) = self.spec() {
            return s.kind;
        }
        match self {
            Self::Person => "person",
            Self::Case => "case",
            Self::CaseNote => "case_note",
            Self::Task => "task",
            Self::Policy => "policy",
            Self::Finding => "finding",
            Self::Obligation => "obligation",
            Self::ScoreSnapshot => "score_snapshot",
            Self::Notification => "notification",
            Self::Conversation => "conversation",
            Self::AdvisorLocal => "advisor_local",
            Self::Document => "document",
            Self::DocVersion => "doc_version",
            Self::DocAudit => "doc_audit",
            Self::DocRecipient => "doc_recipient",
            Self::FlowRun => "flow_run",
            Self::LawUpdate => "law_update",
            Self::Organization => "organization",
            Self::MemoryFact => "memory_fact",
            Self::MemoryAudit => "memory_audit",
            Self::Screening => "screening",
            Self::WorkSample => "work_sample",
            Self::Interview => "interview",
            Self::Authenticity => "authenticity",
            Self::DocSignature => "doc_signature",
            Self::DocExport => "doc_export",
            Self::ExportTrail => "export_trail",
            Self::Application => "application",
            Self::More(_) => "",
        }
    }

    fn table(self) -> &'static str {
        if let Some(s) = self.spec() {
            return s.table;
        }
        match self {
            Self::Person => "employees",
            Self::Case => "hr_cases",
            Self::CaseNote => "hr_case_notes",
            Self::Task => "compliance_tasks",
            Self::Policy => "hr_policies",
            Self::Finding => "compliance_findings",
            Self::Obligation => "hr_obligations",
            Self::ScoreSnapshot => "compliance_score_snapshots",
            Self::Notification => "hr_workspace_notifications",
            Self::Conversation | Self::AdvisorLocal => "conversations",
            Self::Document => "hr_generated_documents",
            Self::DocVersion => "hr_document_versions",
            Self::DocAudit => "hr_document_audit_events",
            Self::DocRecipient => "hr_document_recipients",
            Self::LawUpdate => "law_updates",
            Self::Organization => "organizations",
            Self::MemoryFact => "hr_advisor_memory_facts",
            Self::MemoryAudit => "hr_advisor_memory_audit",
            Self::Screening => "hr_evidence_screening",
            Self::WorkSample => "hr_work_samples",
            Self::Interview => "hr_defense_interviews",
            Self::Authenticity => "hr_authenticity_scores",
            Self::DocSignature => "hr_document_signatures",
            Self::DocExport => "hr_document_exports",
            Self::Application => "candidate_applications",
            Self::FlowRun | Self::ExportTrail | Self::More(_) => "",
        }
    }

    /// The columns read (the server's names). A change writes back the
    /// row as last read with the member's fields over it, so a column the
    /// app does not edit (a task's `metadata`, say) survives.
    fn columns(self) -> std::borrow::Cow<'static, str> {
        if let Some(s) = self.spec() {
            return s.columns().into();
        }
        std::borrow::Cow::Borrowed(match self {
            Self::Person => {
                "id,name,title,email,phone,department,employment_type,jurisdiction,\
                 start_date,probation_end_date,termination_date,status,manager_id,sync_revision,created_at"
            }
            Self::Case => {
                "id,title,case_type,employee_id,jurisdiction,status,due_date,sync_revision,created_at"
            }
            Self::CaseNote => "id,case_id,body,created_by,created_at",
            Self::Task => {
                "id,title,description,jurisdiction,category,priority,status,assigned_to,\
                 document_id,due_at,completed_at,metadata,sync_revision,created_at"
            }
            Self::Policy => "id,name,status,last_reviewed,sync_revision,created_at",
            Self::Finding => {
                "id,title,description,recommendation,severity,category,status,document_id,\
                 resolved_at,sync_revision,created_at"
            }
            Self::Obligation => {
                "id,title,area,jurisdiction,due_on,recurrence,owner_name,status,evidence,sync_revision,created_at"
            }
            Self::ScoreSnapshot => "id,month,score,headcount,formula_version,created_at",
            Self::Notification => {
                "id,kind,title_en,title_fr,body_en,body_fr,href,document_id,read_at,created_at"
            }
            Self::Conversation | Self::AdvisorLocal => "id,messages,updated_at,created_at",
            Self::Document => {
                "id,ref,title_en,title_fr,template_tid,template_key,template_version,employee_id,\
                 case_id,jurisdiction,language,status,review_status,risk,answers_json,\
                 current_version,archived_at,signature_status,sync_revision,created_at,updated_at"
            }
            Self::DocVersion => {
                "id,document_id,version_number,change_summary_en,change_summary_fr,content_json,\
                 answers_json,created_at"
            }
            Self::DocAudit => "id,document_id,event_type,actor_label,meta,created_at",
            Self::DocRecipient => {
                "id,document_id,signature_id,recipient_type,name,email,signing_order,status,\
                 signed_at,signed_name,signature_image,viewed_at,created_at"
            }
            Self::LawUpdate => {
                "id,jurisdiction,law_name,url,reference_url,change_summary,ai_analysis_en,\
                 ai_analysis_fr,review_status,detected_at"
            }
            Self::Organization => {
                "id,name,legal_name,website,industry,default_jurisdiction,default_language,\
                 jurisdictions,enabled_modules,policy_review_days,signing_reminder_days,plan,\
                 subscription_status,billing_period,agent_ceiling,sync_revision,created_at"
            }
            Self::MemoryFact => {
                "id,scope,entity_id,category,statement_en,statement_fr,confidence,status,\
                 source_type,learned_at,sensitive,advisor_usable,legal_hold_placed_at,forgotten_at,sync_revision,created_at"
            }
            // A candidate's assessments carry no organization column: they
            // are read through their candidate's (`hr_candidates!inner`).
            Self::Screening => {
                "id,candidate_id,relevant_experience,scope,outcomes,skills,career_trajectory,domain_knowledge,evidence_quality,confidence,missing_info,created_at,hr_candidates!inner(organization_id)"
            }
            Self::WorkSample => {
                "id,candidate_id,assessment_type,scenario,submission,ai_allowed,ai_detected,time_taken,status,evaluator,evaluation,assigned_date,completed_date,created_at,hr_candidates!inner(organization_id)"
            }
            Self::Interview => {
                "id,candidate_id,work_sample_id,format,scheduled_date,interviewers,status,conversation,assessment,created_at,hr_candidates!inner(organization_id)"
            }
            Self::Authenticity => {
                "id,candidate_id,qualification,evidence,capability,reasoning,motivation,overall,explanations,last_updated,created_at,hr_candidates!inner(organization_id)"
            }
            Self::DocSignature => {
                "id,document_id,provider,external_envelope_id,status,sent_at,signed_at,content_hash,created_at"
            }
            Self::DocExport => {
                "id,document_id,version_number,format,export_event_id,storage_path,file_sha256,size_bytes,content_type,created_at"
            }
            // An application carries no organization column either: it is
            // read through its posting's, with the applicant's profile.
            Self::Application => {
                "id,candidate_id,job_posting_id,status,cover_letter,submitted_resume,ai_match_score,ai_suggestions,applied_at,updated_at,sync_revision,hr_job_postings!inner(organization_id,title),candidate_profiles(name,email,headline,location)"
            }
            Self::FlowRun | Self::MemoryAudit | Self::ExportTrail | Self::More(_) => "",
        })
    }

    /// The module whose scope covers it; `None` for the ambient feed
    /// (notifications are not module-scoped, migration 0244).
    fn module(self) -> Option<HrModule> {
        match self {
            Self::Person => Some(HrModule::Employees),
            Self::Case | Self::CaseNote => Some(HrModule::Cases),
            Self::Task | Self::Finding | Self::Obligation | Self::ScoreSnapshot => {
                Some(HrModule::Compliance)
            }
            Self::Policy => Some(HrModule::Policies),
            Self::Conversation | Self::AdvisorLocal | Self::MemoryFact | Self::MemoryAudit => {
                Some(HrModule::Advisor)
            }
            Self::Document
            | Self::DocVersion
            | Self::DocAudit
            | Self::DocRecipient
            | Self::DocSignature
            | Self::DocExport
            | Self::ExportTrail => Some(HrModule::Documents),
            Self::FlowRun => Some(HrModule::Workflows),
            Self::LawUpdate => Some(HrModule::Knowledge),
            Self::More(_) => self.spec().map(|s| s.module),
            Self::Screening
            | Self::WorkSample
            | Self::Interview
            | Self::Authenticity
            | Self::Application => Some(HrModule::Hiring),
            Self::Notification | Self::Organization => None,
        }
    }

    /// Whether only owners and admins write it (`is_org_admin`); tasks and
    /// findings take a workspace member's change (`is_org_workspace_writer`,
    /// excluding viewer and consultant seats).
    fn admin_writes(self) -> bool {
        !matches!(self, Self::Task | Self::Finding)
    }

    /// Whether the two compliance records are collaboratively written.
    fn collaborative_writes(self) -> bool {
        matches!(self, Self::Task | Self::Finding)
    }

    /// Whether the device drafts changes to it (the score's snapshots and
    /// the notifications are only read; a notification is marked read
    /// through its RPC).
    fn writable(self) -> bool {
        !matches!(
            self,
            Self::ScoreSnapshot
                | Self::Notification
                | Self::Conversation
                | Self::AdvisorLocal
                | Self::DocRecipient
                | Self::FlowRun
                | Self::LawUpdate
                | Self::Screening
                | Self::WorkSample
                | Self::Interview
                | Self::Authenticity
                | Self::DocSignature
                | Self::DocExport
                | Self::ExportTrail
        )
    }

    /// Whether the server takes it once and never changes it (a note, a
    /// document's version or audit entry): inserted, not upserted, and a
    /// retry that finds it already there counts as sent.
    /// The fields a patch of this kind may send; `None` for the kinds
    /// written by upsert or insert.
    fn patch_fields(self) -> Option<&'static [&'static str]> {
        match self {
            Self::Organization => Some(&[
                "name",
                "legal_name",
                "website",
                "industry",
                "default_jurisdiction",
                "default_language",
                "jurisdictions",
                "enabled_modules",
                "policy_review_days",
                "signing_reminder_days",
                "agent_ceiling",
            ]),
            // The server's guard lets an organization change nothing else.
            Self::Application => Some(&["status"]),
            Self::MemoryFact => Some(&[
                "statement_en",
                "statement_fr",
                "confidence",
                "confirmed_at",
                "status",
                "forgotten_at",
                "advisor_usable",
                "updated_at",
            ]),
            _ => None,
        }
    }

    fn insert_only(self) -> bool {
        matches!(
            self,
            Self::CaseNote | Self::DocVersion | Self::DocAudit | Self::MemoryAudit
        ) || self.spec().is_some_and(|s| s.insert_only)
    }

    /// Whether a sync reads it from the server (a local conversation never).
    fn pulled(self) -> bool {
        !matches!(
            self,
            Self::AdvisorLocal | Self::FlowRun | Self::MemoryAudit | Self::ExportTrail
        )
    }

    /// The rows a sync reads, past the select: the organization's (newest
    /// first), or for the law feed the customer-facing changes in the
    /// jurisdictions HR covers (the web's filter, `monitoringCoverage.ts`).
    fn filter(self, org: &Uuid, user: &Uuid) -> String {
        match self {
            Self::LawUpdate => format!(
                "&event_type=eq.change&jurisdiction=in.(Ontario,Quebec,Federal)\
                 &order=id.asc&limit={SYNC_PAGE}"
            ),
            Self::Organization => format!("&id=eq.{org}"),
            Self::Screening | Self::WorkSample | Self::Interview | Self::Authenticity => {
                format!("&hr_candidates.organization_id=eq.{org}&order=id.asc&limit={SYNC_PAGE}")
            }
            Self::Application => {
                format!("&hr_job_postings.organization_id=eq.{org}&order=id.asc&limit={SYNC_PAGE}")
            }
            Self::MemoryFact => format!(
                "&organization_id=eq.{org}&forgotten_at=is.null&order=id.asc&limit={SYNC_PAGE}"
            ),
            Self::Notification | Self::Conversation => format!(
                "&organization_id=eq.{org}&user_id=eq.{user}&order=id.asc&limit={SYNC_PAGE}"
            ),
            _ => {
                format!("&organization_id=eq.{org}&order=id.asc&limit={SYNC_PAGE}")
            }
        }
    }
}

/// A timestamp at PostgreSQL's microsecond resolution. PostgreSQL rounds
/// a `timestamptz` input to microseconds and `PostgREST` prints it in its own
/// offset form, so a replayed row cannot be compared as raw JSON text.
fn postgres_timestamp_microseconds(value: &str) -> Option<i128> {
    let time =
        time::OffsetDateTime::parse(value, &time::format_description::well_known::Rfc3339).ok()?;
    let nanos = time.unix_timestamp_nanos();
    let micros = nanos.div_euclid(1_000);
    let remainder = nanos.rem_euclid(1_000);
    Some(micros + i128::from(remainder > 500 || (remainder == 500 && micros % 2 != 0)))
}

fn same_server_value(sent: &Value, server: Option<&Value>) -> bool {
    let Some(server) = server else {
        return false;
    };
    if sent == server {
        return true;
    }
    match (sent.as_str(), server.as_str()) {
        (Some(sent), Some(server)) => match (
            postgres_timestamp_microseconds(sent),
            postgres_timestamp_microseconds(server),
        ) {
            (Some(sent), Some(server)) => sent == server,
            _ => false,
        },
        _ => false,
    }
}

/// Whether a member may open records of `kind`.
fn kind_visible(m: &HrMembership, kind: Kind) -> bool {
    kind.module()
        .is_none_or(|module| module_visible(m.role, &m.granted_modules, module))
}

/// A record's sync state, as every view carries it.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct HrSyncState {
    /// Changed on this device and not yet accepted by the server.
    pub pending: bool,
    /// The server's refusal code, if it refused the last change.
    pub error: Option<String>,
}

/// A person on the team (`employees`).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct HrPerson {
    /// The record's id (empty for a new one).
    #[serde(default)]
    pub id: String,
    /// The person's name.
    pub name: String,
    /// The title.
    #[serde(default)]
    pub title: Option<String>,
    /// The person's work email.
    #[serde(default)]
    pub email: Option<String>,
    /// A phone number.
    #[serde(default)]
    pub phone: Option<String>,
    /// Their department.
    #[serde(default)]
    pub department: Option<String>,
    /// `full_time`, `part_time`, `contract` or `intern`.
    #[serde(default)]
    pub employment_type: Option<String>,
    /// The server's jurisdiction name (`Ontario`, `Quebec`, `Federal`…).
    #[serde(default = "default_jurisdiction")]
    pub jurisdiction: String,
    /// `YYYY-MM-DD`.
    #[serde(default)]
    pub start_date: Option<String>,
    /// When probation ends (`YYYY-MM-DD`).
    #[serde(default)]
    pub probation_end_date: Option<String>,
    /// When employment ended (`YYYY-MM-DD`).
    #[serde(default)]
    pub termination_date: Option<String>,
    /// `active`, `on_leave` or `terminated`.
    #[serde(default = "default_person_status")]
    pub status: String,
    /// Who they report to (a person's id).
    #[serde(default)]
    pub manager_id: Option<String>,
    /// When the record was made (RFC 3339).
    #[serde(default)]
    pub created_at: Option<String>,
    /// Whether it waits for the server, or was refused.
    #[serde(skip)]
    pub sync: HrSyncState,
}

/// A case (`hr_cases`).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct HrCase {
    /// The record's id (empty for a new one).
    #[serde(default)]
    pub id: String,
    /// The case's title.
    pub title: String,
    /// `Termination`, `Performance`, `Accommodation` or `Onboarding`.
    pub case_type: String,
    /// The person the case is about, if any.
    #[serde(default)]
    pub employee_id: Option<String>,
    /// The jurisdiction whose rules apply.
    #[serde(default = "default_jurisdiction")]
    pub jurisdiction: String,
    /// `open`, `in_review` or `resolved`.
    #[serde(default = "default_case_status")]
    pub status: String,
    /// When it is due (`YYYY-MM-DD`).
    #[serde(default)]
    pub due_date: Option<String>,
    /// When the record was made (RFC 3339).
    #[serde(default)]
    pub created_at: Option<String>,
    /// Whether it waits for the server, or was refused.
    #[serde(skip)]
    pub sync: HrSyncState,
}

/// A note on a case (`hr_case_notes`).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct HrCaseNote {
    /// The record's id (empty for a new one).
    #[serde(default)]
    pub id: String,
    /// The case it belongs to.
    pub case_id: String,
    /// The note.
    pub body: String,
    /// Who wrote it (a user id).
    #[serde(default)]
    pub created_by: Option<String>,
    /// When the record was made (RFC 3339).
    #[serde(default)]
    pub created_at: Option<String>,
    /// Whether it waits for the server, or was refused.
    #[serde(skip)]
    pub sync: HrSyncState,
}

fn default_jurisdiction() -> String {
    "Ontario".to_owned()
}
fn default_person_status() -> String {
    "active".to_owned()
}
fn default_case_status() -> String {
    "open".to_owned()
}

/// The jurisdictions the HR project accepts on a person or a case.
pub const HR_JURISDICTIONS: [&str; 6] = [
    "Ontario",
    "Quebec",
    "British Columbia",
    "Alberta",
    "Federal",
    "Remote Federal",
];

pub(crate) fn text(value: Option<String>, max: usize, code: &str) -> Result<Option<String>> {
    match value.map(|v| v.trim().to_owned()).filter(|v| !v.is_empty()) {
        Some(v) if v.chars().count() > max => Err(invalid(code)),
        other => Ok(other),
    }
}

pub(crate) fn required(value: &str, max: usize, code: &str) -> Result<String> {
    text(Some(value.to_owned()), max, code)?.ok_or_else(|| invalid(code))
}

pub(crate) fn day(value: Option<String>) -> Result<Option<String>> {
    let Some(v) = value.map(|v| v.trim().to_owned()).filter(|v| !v.is_empty()) else {
        return Ok(None);
    };
    let fmt = time::macros::format_description!("[year]-[month]-[day]");
    time::Date::parse(&v, fmt).map_err(|_| invalid("bad_date"))?;
    Ok(Some(v))
}

pub(crate) fn one_of(value: &str, allowed: &[&str], code: &str) -> Result<String> {
    if allowed.contains(&value) {
        Ok(value.to_owned())
    } else {
        Err(invalid(code))
    }
}

pub(crate) fn uuid_or(value: Option<String>, code: &str) -> Result<Option<String>> {
    match value.filter(|v| !v.is_empty()) {
        Some(v) => Uuid::parse_str(&v)
            .map(|u| Some(u.to_string()))
            .map_err(|_| invalid(code)),
        None => Ok(None),
    }
}

fn clean_person(p: HrPerson) -> Result<HrPerson> {
    let email = text(p.email, 254, "bad_email")?;
    if let Some(e) = &email {
        let ok = e.split_once('@').is_some_and(|(a, b)| {
            !a.is_empty() && b.contains('.') && !b.starts_with('.') && !e.contains(' ')
        });
        if !ok {
            return Err(invalid("bad_email"));
        }
    }
    let employment_type = match text(p.employment_type, 20, "bad_employment_type")? {
        Some(t) => Some(one_of(
            &t,
            &["full_time", "part_time", "contract", "intern"],
            "bad_employment_type",
        )?),
        None => None,
    };
    let start_date = day(p.start_date)?;
    let termination_date = day(p.termination_date)?;
    if let (Some(s), Some(t)) = (&start_date, &termination_date)
        && t < s
    {
        return Err(invalid("ends_before_start"));
    }
    Ok(HrPerson {
        name: required(&p.name, 200, "blank_name")?,
        title: text(p.title, 200, "too_long")?,
        email,
        phone: text(p.phone, 40, "too_long")?,
        department: text(p.department, 120, "too_long")?,
        employment_type,
        jurisdiction: one_of(&p.jurisdiction, &HR_JURISDICTIONS, "bad_jurisdiction")?,
        start_date,
        probation_end_date: day(p.probation_end_date)?,
        termination_date,
        status: one_of(
            &p.status,
            &["active", "on_leave", "terminated"],
            "bad_status",
        )?,
        manager_id: uuid_or(p.manager_id, "bad_manager")?,
        ..p
    })
}

/// Whether `who` reports to `boss`, directly or through others (a loop
/// already in the data stops the walk).
fn reports_to(people: &[HrPerson], who: &str, boss: &str) -> bool {
    let mut at = who;
    for _ in 0..people.len() {
        let Some(up) = people
            .iter()
            .find(|p| p.id == at)
            .and_then(|p| p.manager_id.as_deref())
        else {
            return false;
        };
        if up == boss {
            return true;
        }
        at = up;
    }
    false
}

fn clean_case(c: HrCase) -> Result<HrCase> {
    Ok(HrCase {
        title: required(&c.title, 200, "blank_title")?,
        case_type: one_of(
            &c.case_type,
            &["Termination", "Performance", "Accommodation", "Onboarding"],
            "bad_case_type",
        )?,
        employee_id: uuid_or(c.employee_id, "bad_person")?,
        jurisdiction: one_of(&c.jurisdiction, &HR_JURISDICTIONS, "bad_jurisdiction")?,
        status: one_of(&c.status, &["open", "in_review", "resolved"], "bad_status")?,
        due_date: day(c.due_date)?,
        ..c
    })
}

// ------------------------------------------------------------------ store

impl Store {
    fn replace_memberships(&self, memberships: &[HrMembership]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute("DELETE FROM hr_memberships", [])?;
        // An organization no longer theirs (closed, or they were removed)
        // leaves the device with its records.
        let kept = serde_json::to_string(
            &memberships
                .iter()
                .map(|m| m.organization_id.as_str())
                .collect::<Vec<_>>(),
        )?;
        tx.execute(
            "DELETE FROM hr_records
             WHERE organization_id NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        tx.execute(
            "DELETE FROM agent_proposals
             WHERE organization_id IS NOT NULL
               AND organization_id NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        for m in memberships {
            tx.execute(
                "INSERT INTO hr_memberships
                   (organization_id, organization_name, role, granted_modules, access_expires_at)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![
                    m.organization_id,
                    m.organization_name,
                    m.role.code(),
                    serde_json::to_string(&m.granted_modules)?,
                    m.access_expires_at,
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    fn hr_memberships(&self) -> Result<Vec<HrMembership>> {
        self.conn
            .prepare(
                "SELECT organization_id, organization_name, role, granted_modules, access_expires_at
                 FROM hr_memberships ORDER BY organization_name, organization_id",
            )?
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, Option<String>>(4)?,
                ))
            })?
            .filter_map(|row| {
                let (id, name, role, granted, expires) = match row {
                    Ok(r) => r,
                    Err(e) => return Some(Err(e.into())),
                };
                Some(Ok(HrMembership {
                    organization_id: id,
                    organization_name: name,
                    role: HrRole::from_code(&role)?,
                    granted_modules: serde_json::from_str(&granted).unwrap_or_default(),
                    access_expires_at: expires,
                }))
            })
            .collect()
    }

    /// Saves one record drafted on this device: a new revision, queued.
    pub(crate) fn put_record(&self, kind: Kind, org: &str, id: &str, body: &Value) -> Result<()> {
        let mut body = body.clone();
        if let Some(obj) = body.as_object_mut() {
            // Editing the visible row is a new deliberate mutation, not a
            // continuation of conflict-resolution evidence.
            obj.remove(SERVER_BODY);
        }
        self.conn.execute(
            "INSERT INTO hr_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 1, 0, NULL)
             ON CONFLICT (kind, id) DO UPDATE SET
               body = excluded.body, revision = hr_records.revision + 1, error = NULL",
            params![kind.code(), id, org, body.to_string()],
        )?;
        Ok(())
    }

    pub(crate) fn record(&self, kind: Kind, org: &str, id: &str) -> Result<Option<Value>> {
        self.conn
            .query_row(
                "SELECT body FROM hr_records WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
                |r| r.get::<_, String>(0),
            )
            .optional()?
            .map(|b| serde_json::from_str(&b).map_err(Into::into))
            .transpose()
    }

    /// Every record of `kind` in `org`, with its sync state.
    pub(crate) fn records(&self, kind: Kind, org: &str) -> Result<Vec<(Value, HrSyncState)>> {
        self.conn
            .prepare(
                "SELECT body, revision > sent AND error IS NULL, error FROM hr_records
                 WHERE kind = ?1 AND organization_id = ?2",
            )?
            .query_map(params![kind.code(), org], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    HrSyncState {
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

    fn queued_records(&self, org: &str) -> Result<Vec<(Kind, String, i64, Value)>> {
        let rows: Vec<(String, String, i64, String)> = self
            .conn
            .prepare(
                "SELECT kind, id, revision, body FROM hr_records
                 WHERE organization_id = ?1 AND revision > sent AND error IS NULL
                 ORDER BY rowid",
            )?
            .query_map(params![org], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
            })?
            .collect::<std::result::Result<_, _>>()?;
        rows.into_iter()
            .filter_map(|(kind, id, rev, body)| {
                let kind = Kind::all().into_iter().find(|k| k.code() == kind)?;
                Some(
                    serde_json::from_str(&body)
                        .map(|b| (kind, id, rev, b))
                        .map_err(Into::into),
                )
            })
            .collect()
    }

    fn record_sent(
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
                    "SELECT body, revision FROM hr_records WHERE kind = ?1 AND id = ?2",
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
                    obj.remove(SERVER_BODY);
                }
                if current_revision == revision
                    && let Some(obj) = body.as_object_mut()
                {
                    obj.remove(HR_OP_ID);
                }
                tx.execute(
                    "UPDATE hr_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
                    params![kind.code(), id, body.to_string()],
                )?;
            }
        }
        if error.is_some_and(|code| !matches!(code, "sync_conflict" | "key_conflict")) {
            let current = tx
                .query_row(
                    "SELECT body FROM hr_records WHERE kind = ?1 AND id = ?2",
                    params![kind.code(), id],
                    |r| r.get::<_, String>(0),
                )
                .optional()?;
            if let Some(body) = current {
                let mut body: Value = serde_json::from_str(&body)?;
                if let Some(obj) = body.as_object_mut() {
                    obj.remove(SERVER_BODY);
                }
                tx.execute(
                    "UPDATE hr_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
                    params![kind.code(), id, body.to_string()],
                )?;
            }
        }
        tx.execute(
            "UPDATE hr_records SET sent = max(sent, ?3), error = ?4
             WHERE kind = ?1 AND id = ?2",
            params![kind.code(), id, revision, error],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Replaces a conflicted local row with the authoritative copy last read.
    /// Returns false when the row is missing, not conflicted, or the server
    /// state has not been read since the refusal.
    fn use_server_record(&self, kind: Kind, org: &str, id: &str) -> Result<bool> {
        let current = self
            .conn
            .query_row(
                "SELECT body, error FROM hr_records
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
            self.conn.execute(
                "UPDATE hr_records SET body = ?4, revision = 0, sent = 0, error = NULL
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id, server.to_string()],
            )?;
        } else {
            self.conn.execute(
                "DELETE FROM hr_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
            )?;
        }
        Ok(true)
    }

    /// Requeues the conflicted local mutation as a new deliberate mutation on
    /// top of the authoritative revision last read.
    fn keep_local_record(&self, kind: Kind, org: &str, id: &str) -> Result<bool> {
        let current = self
            .conn
            .query_row(
                "SELECT body, revision, error FROM hr_records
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
        if let Some(obj) = body.as_object_mut() {
            let base = server.get("sync_revision").and_then(Value::as_i64);
            if let Some(base) = base {
                obj.insert("sync_revision".into(), json!(base));
            } else {
                obj.remove("sync_revision");
            }
            obj.remove(SERVER_BODY);
            obj.insert(HR_OP_ID.into(), json!(Uuid::new_v4().to_string()));
        }
        self.conn.execute(
            "UPDATE hr_records SET body = ?4, revision = ?5, error = NULL
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![kind.code(), org, id, body.to_string(), revision + 1],
        )?;
        Ok(true)
    }

    /// Records the server revision a legacy cached row's pending mutation is
    /// based on, without marking anything sent. This keeps a retry exact when
    /// the response is lost before the first admission result returns.
    fn record_base_revision(
        &self,
        kind: Kind,
        id: &str,
        revision: i64,
        base_revision: i64,
    ) -> Result<()> {
        let current = self
            .conn
            .query_row(
                "SELECT body, revision FROM hr_records WHERE kind = ?1 AND id = ?2",
                params![kind.code(), id],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)),
            )
            .optional()?;
        if let Some((body, current_revision)) = current
            && current_revision == revision
        {
            let mut body: Value = serde_json::from_str(&body)?;
            body["sync_revision"] = json!(base_revision);
            self.conn.execute(
                "UPDATE hr_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
                params![kind.code(), id, body.to_string()],
            )?;
        }
        Ok(())
    }

    /// Keeps a record as the server (or the device alone) holds it: no
    /// revision, nothing queued.
    pub(crate) fn put_quiet(&self, kind: Kind, org: &str, id: &str, body: &Value) -> Result<()> {
        self.conn.execute(
            "INSERT INTO hr_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 0, 0, NULL)
             ON CONFLICT (kind, id) DO UPDATE SET body = excluded.body",
            params![kind.code(), id, org, body.to_string()],
        )?;
        Ok(())
    }

    /// Forgets one record.
    pub(crate) fn forget_record(&self, kind: Kind, id: &str) -> Result<()> {
        self.conn.execute(
            "DELETE FROM hr_records WHERE kind = ?1 AND id = ?2",
            params![kind.code(), id],
        )?;
        Ok(())
    }

    /// Changes a record's body as the server already holds it (a
    /// notification marked read): no new revision, nothing queued.
    pub(crate) fn replace_body(&self, kind: Kind, id: &str, body: &Value) -> Result<()> {
        self.conn.execute(
            "UPDATE hr_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
            params![kind.code(), id, body.to_string()],
        )?;
        Ok(())
    }

    /// Replaces `org`'s rows of `kind` with the server's, keeping every row
    /// still held on this device (queued or refused).
    fn apply_records(&self, kind: Kind, org: &str, rows: &[Value]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "DELETE FROM hr_records WHERE kind = ?1 AND organization_id = ?2
             AND revision <= sent AND error IS NULL",
            params![kind.code(), org],
        )?;
        for row in rows {
            let Some(id) = row.get("id").and_then(Value::as_str) else {
                continue;
            };
            tx.execute(
                "INSERT INTO hr_records (kind, id, organization_id, body, revision, sent, error)
                 VALUES (?1, ?2, ?3, ?4, 0, 0, NULL)
                 ON CONFLICT (kind, id) DO NOTHING",
                params![kind.code(), id, org, row.to_string()],
            )?;
        }

        // A refused compare-write keeps the member's local row visible. Keep
        // the authoritative row beside it, device-local only, so explicit
        // resolution does not need another network read.
        let conflicted: Vec<(String, String)> = tx
            .prepare(
                "SELECT id, body FROM hr_records
                 WHERE kind = ?1 AND organization_id = ?2
                   AND error IN ('sync_conflict', 'key_conflict')",
            )?
            .query_map(params![kind.code(), org], |r| Ok((r.get(0)?, r.get(1)?)))?
            .collect::<std::result::Result<_, _>>()?;
        for (id, body) in conflicted {
            let mut local: Value = serde_json::from_str(&body)?;
            let server = rows
                .iter()
                .find(|row| row.get("id").and_then(Value::as_str) == Some(id.as_str()))
                .cloned()
                .unwrap_or(Value::Null);
            if let Some(obj) = local.as_object_mut() {
                obj.insert(SERVER_BODY.into(), server);
            }
            tx.execute(
                "UPDATE hr_records SET body = ?4
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id, local.to_string()],
            )?;
        }
        tx.commit()?;
        Ok(())
    }
}

// ------------------------------------------------------------------- core

/// HR's product implementation context (ADR-0031). It borrows the shared
/// core but exposes only shared store/account/session/model services and
/// HR's remote; it never dereferences to the whole crate-private core.
pub(crate) struct HrCoreRef<'a> {
    core: &'a Core,
    pub(crate) remote: &'a dyn crate::remote::Remote,
}

impl<'a> HrCoreRef<'a> {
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

    pub(crate) fn sync(&self) -> Result<crate::api::SyncReport> {
        self.core.sync()
    }

    pub(crate) fn renew(&self, session: &Session) -> Result<Session> {
        self.core.renew(session)
    }

    pub(crate) fn signed_in_email(&self) -> Result<Option<String>> {
        self.core.signed_in_email()
    }

    pub(crate) fn sign_out(&self) -> Result<()> {
        self.core.sign_out()
    }

    pub(crate) fn with_renewal(
        &self,
        session: &mut Session,
        push: impl Fn(&str) -> Result<()>,
    ) -> Result<Option<String>> {
        self.core.with_renewal(session, push)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_effective(&self, kind: &str) -> Result<crate::agent::Level> {
        self.core.agent_effective(kind)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_file(&self, candidate: &crate::agent::Candidate) -> Result<()> {
        self.core.agent_file(candidate)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_settle_by_key(&self, dedupe: &str) -> Result<()> {
        self.core.agent_settle_by_key(dedupe)
    }

    pub(crate) fn hr_tray_with<T>(
        &self,
        f: impl FnOnce(&mut Vec<crate::hr_attach::Staged>) -> T,
    ) -> T {
        self.core.hr_tray.with(f)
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

    pub(crate) fn agent_withdraw_capped(&self, caps: &[crate::agent::AgentCap]) -> Result<()> {
        self.core.agent_withdraw_capped(caps)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // product-context seam
impl Core {
    pub(crate) fn hr(&self) -> HrCoreRef<'_> {
        HrCoreRef::new(self)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl HrCoreRef<'_> {
    pub(crate) fn hr_product(&self) -> Result<()> {
        if self.remote.domain() == "hr" {
            Ok(())
        } else {
            Err(invalid("not_hr"))
        }
    }

    /// The organizations this member belongs to, as last read (offline).
    ///
    /// # Errors
    /// `InvalidHr("not_hr")` outside HR; a store failure.
    pub(crate) fn hr_memberships(&self) -> Result<Vec<HrMembership>> {
        self.hr_product()?;
        self.db().hr_memberships()
    }

    /// The organization the member is working in: the one they chose, else
    /// the first they belong to.
    ///
    /// # Errors
    /// As [`Core::hr_memberships`].
    pub(crate) fn hr_active_membership(&self) -> Result<Option<HrMembership>> {
        let all = self.hr_memberships()?;
        let chosen = self.db().meta_get(ACTIVE_ORG)?;
        Ok(chosen
            .and_then(|id| all.iter().find(|m| m.organization_id == id).cloned())
            .or_else(|| all.into_iter().next()))
    }

    /// Works in another of the member's organizations.
    ///
    /// # Errors
    /// `InvalidHr("not_a_member")` for an organization not theirs.
    pub(crate) fn set_hr_active_organization(&self, organization_id: &str) -> Result<()> {
        if !self
            .hr_memberships()?
            .iter()
            .any(|m| m.organization_id == organization_id)
        {
            return Err(invalid("not_a_member"));
        }
        self.db().meta_set(ACTIVE_ORG, Some(organization_id))
    }

    fn hr_active(&self) -> Result<HrMembership> {
        self.hr_active_membership()?
            .ok_or_else(|| invalid("no_organization"))
    }

    pub(crate) fn hr_writer(&self, kind: Kind) -> Result<HrMembership> {
        let m = self.hr_active()?;
        if (kind.admin_writes() && !m.writes())
            || (kind.collaborative_writes() && !m.role.compliance_writes())
            || !kind_visible(&m, kind)
        {
            return Err(invalid("not_allowed"));
        }
        Ok(m)
    }

    pub(crate) fn hr_active_pub(&self) -> Result<HrMembership> {
        self.hr_active()
    }

    pub(crate) fn hr_reader(&self, kind: Kind) -> Result<Option<HrMembership>> {
        Ok(self
            .hr_active_membership()?
            .filter(|m| kind_visible(m, kind)))
    }

    fn hr_conflict_kind(kind: &str) -> Result<Kind> {
        let Some(kind) = Kind::all().into_iter().find(|k| k.code() == kind) else {
            return Err(invalid("bad_kind"));
        };
        if !compare_write_kind(kind) {
            return Err(invalid("bad_kind"));
        }
        Ok(kind)
    }

    /// Accepts the authoritative row last read for one conflicted mutable
    /// record, discarding this device's conflicting change.
    ///
    /// # Errors
    /// `InvalidHr` (`bad_kind`, `not_conflicted`, `no_organization`); a store failure.
    pub(crate) fn hr_use_server_row(&self, kind: &str, id: &str) -> Result<()> {
        self.hr_product()?;
        let kind = Self::hr_conflict_kind(kind)?;
        let org = self.hr_active()?.organization_id;
        if self.db().use_server_record(kind, &org, id)? {
            Ok(())
        } else {
            Err(invalid("not_conflicted"))
        }
    }

    /// Reapplies this device's conflicted change as a new deliberate mutation
    /// on top of the authoritative revision last read. It mints a new
    /// operation id because the base revision is part of the exact mutation.
    ///
    /// # Errors
    /// `InvalidHr` (`bad_kind`, `not_conflicted`, `no_organization`); a store failure.
    pub(crate) fn hr_keep_local_row(&self, kind: &str, id: &str) -> Result<()> {
        self.hr_product()?;
        let kind = Self::hr_conflict_kind(kind)?;
        let org = self.hr_active()?.organization_id;
        if self.db().keep_local_record(kind, &org, id)? {
            Ok(())
        } else {
            Err(invalid("not_conflicted"))
        }
    }

    /// Saves a change over the row as last read, so columns the app does
    /// not edit survive; stamps a new record's `created_at`.
    pub(crate) fn hr_put(&self, kind: Kind, org: &str, id: &str, fields: Value) -> Result<()> {
        let mut body = self
            .db()
            .record(kind, org, id)?
            .unwrap_or_else(|| json!({}));
        if let (Some(base), Value::Object(over)) = (body.as_object_mut(), fields) {
            for (k, v) in over {
                base.insert(k, v);
            }
        }
        if body.get("created_at").is_none_or(Value::is_null) {
            body["created_at"] = Value::String(crate::api::now_rfc3339());
        }
        body["id"] = Value::String(id.to_owned());
        if compare_write_kind(kind) {
            body[HR_OP_ID] = Value::String(Uuid::new_v4().to_string());
        }
        self.db().put_record(kind, org, id, &body)
    }

    /// The door (online): claims any invitation waiting for this email,
    /// then reads the member's organizations. Run after sign-in.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`; `InvalidHr("not_hr")` outside HR.
    pub(crate) fn hr_door(&self) -> Result<HrDoor> {
        self.hr_product()?;
        let mut session = self.fresh_session()?;
        self.hr_read_memberships(&mut session)
    }

    fn hr_read_memberships(&self, session: &mut Session) -> Result<HrDoor> {
        // A refused claim (no invitation, say) still lets the door read.
        let _ = self.with_renewal(session, |t| {
            self.remote
                .rpc(t, "claim_org_invitations", &json!({}))
                .map(|_| ())
        })?;
        let now = crate::api::now_rfc3339();
        let path = format!(
            "/rest/v1/organization_members?select=organization_id,role,granted_modules,\
             access_expires_at,organizations!inner(name)&user_id=eq.{}&status=eq.active\
             &or=(access_expires_at.is.null,access_expires_at.gt.{now})",
            Uuid::parse_str(&session.user_id).map_err(|_| CoreError::SignedOut)?
        );
        let rows = match self.remote.get_rows(&session.access_token, &path) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                self.remote.get_rows(&session.access_token, &path)
            }
            other => other,
        }?;
        if !rows.is_array() {
            return Err(CoreError::Server("bad_response".into()));
        }
        let memberships = parse_memberships(&rows)?;
        self.db().replace_memberships(&memberships)?;
        Ok(if memberships.is_empty() {
            HrDoor::NeedsOrganization
        } else {
            HrDoor::Member(memberships)
        })
    }

    /// Creates the member's organization (self-serve) and lets them in.
    ///
    /// # Errors
    /// `InvalidHr("blank_name")`; `Rejected("waitlist")` when the platform
    /// is at capacity and the member joined the waitlist,
    /// `Rejected("capacity_reached")` when it is full; the trait's errors.
    pub(crate) fn hr_create_organization(
        &self,
        name: &str,
        legal_name: Option<String>,
    ) -> Result<HrDoor> {
        self.hr_product()?;
        let name = required(name, 200, "blank_name")?;
        let legal = text(legal_name, 200, "too_long")?;
        let mut session = self.fresh_session()?;
        let answer = std::cell::RefCell::new(Value::Null);
        if let Some(code) = self.with_renewal(&mut session, |t| {
            *answer.borrow_mut() = self.remote.rpc(
                t,
                "create_organization",
                &json!({ "org_name": name, "org_legal_name": legal }),
            )?;
            Ok(())
        })? {
            return Err(CoreError::Rejected(code));
        }
        let answer = answer.into_inner();
        match answer.get("error").and_then(Value::as_str) {
            Some("WAITLIST") => return Err(CoreError::Rejected("waitlist".into())),
            Some("CAPACITY_REACHED") => {
                return Err(CoreError::Rejected("capacity_reached".into()));
            }
            Some(other) => return Err(CoreError::Rejected(other.to_lowercase())),
            None => {}
        }
        if let Some(id) = answer.get("id").and_then(Value::as_str) {
            self.db().meta_set(ACTIVE_ORG, Some(id))?;
        }
        self.hr_read_memberships(&mut session)
    }

    pub(crate) fn typed<T: serde::de::DeserializeOwned>(
        rows: Vec<(Value, HrSyncState)>,
    ) -> Vec<(T, HrSyncState)> {
        rows.into_iter()
            .filter_map(|(v, s)| serde_json::from_value(v).ok().map(|t| (t, s)))
            .collect()
    }

    /// The team, by name (offline). Empty when the member may not open
    /// People.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn hr_people(&self) -> Result<Vec<HrPerson>> {
        let Some(m) = self.hr_reader(Kind::Person)? else {
            return Ok(Vec::new());
        };
        let mut people: Vec<HrPerson> =
            Self::typed(self.db().records(Kind::Person, &m.organization_id)?)
                .into_iter()
                .map(|(mut p, s): (HrPerson, _)| {
                    p.sync = s;
                    p
                })
                .collect();
        people.sort_by(|a, b| {
            a.name
                .to_lowercase()
                .cmp(&b.name.to_lowercase())
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(people)
    }

    /// Who may manage `person_id` (empty for someone new), by name: anyone
    /// else on the team still employed, never someone who reports to them
    /// (directly or through others: a loop); their current manager stays
    /// listed even once gone (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn hr_manager_choices(&self, person_id: &str) -> Result<Vec<HrPerson>> {
        let people = self.hr_people()?;
        let current = people
            .iter()
            .find(|p| p.id == person_id)
            .and_then(|p| p.manager_id.clone());
        Ok(people
            .iter()
            .filter(|p| {
                p.id != person_id
                    && (p.status != "terminated" || current.as_ref() == Some(&p.id))
                    && !reports_to(&people, &p.id, person_id)
            })
            .cloned()
            .collect())
    }

    fn carry_compare_revision(
        &self,
        kind: Kind,
        org: &str,
        id: &str,
        body: &mut Value,
    ) -> Result<()> {
        if let Some(revision) = self
            .db()
            .record(kind, org, id)?
            .and_then(|before| before.get("sync_revision").cloned())
        {
            body["sync_revision"] = revision;
        }
        body[HR_OP_ID] = Value::String(Uuid::new_v4().to_string());
        Ok(())
    }

    /// Adds a person (an empty `id`) or changes one; queued for the server.
    /// Returns the person's id.
    ///
    /// # Errors
    /// `InvalidHr` with the broken rule (`blank_name`, `bad_email`,
    /// `bad_date`, `ends_before_start`, `bad_jurisdiction`…), or
    /// `not_allowed` for a member who does not write; a store failure.
    pub(crate) fn hr_save_person(&self, person: HrPerson) -> Result<String> {
        let m = self.hr_writer(Kind::Person)?;
        let mut p = clean_person(person)?;
        p.id = self.hr_id(Kind::Person, &m.organization_id, &p.id)?;
        if let Some(boss) = p.manager_id.as_deref()
            && !self.hr_manager_choices(&p.id)?.iter().any(|c| c.id == boss)
        {
            return Err(invalid("bad_manager"));
        }
        let mut body = serde_json::to_value(&p)?;
        self.keep_created_at(Kind::Person, &m.organization_id, &p.id, &mut body)?;
        self.carry_compare_revision(Kind::Person, &m.organization_id, &p.id, &mut body)?;
        self.db()
            .put_record(Kind::Person, &m.organization_id, &p.id, &body)?;
        Ok(p.id)
    }

    /// The cases: open ones first (by due date), resolved ones at the end
    /// (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn hr_cases(&self) -> Result<Vec<HrCase>> {
        let Some(m) = self.hr_reader(Kind::Case)? else {
            return Ok(Vec::new());
        };
        let mut cases: Vec<HrCase> =
            Self::typed(self.db().records(Kind::Case, &m.organization_id)?)
                .into_iter()
                .map(|(mut c, s): (HrCase, _)| {
                    c.sync = s;
                    c
                })
                .collect();
        cases.sort_by(|a, b| {
            let rank = |c: &HrCase| u8::from(c.status == "resolved");
            rank(a)
                .cmp(&rank(b))
                .then_with(|| match (&a.due_date, &b.due_date) {
                    (Some(x), Some(y)) => x.cmp(y),
                    (Some(_), None) => std::cmp::Ordering::Less,
                    (None, Some(_)) => std::cmp::Ordering::Greater,
                    (None, None) => std::cmp::Ordering::Equal,
                })
                .then_with(|| b.created_at.cmp(&a.created_at))
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(cases)
    }

    /// Opens a case (an empty `id`) or changes one; queued. Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_title`, `bad_case_type`, `bad_status`,
    /// `bad_person`, `not_allowed`…); a store failure.
    pub(crate) fn hr_save_case(&self, case: HrCase) -> Result<String> {
        let m = self.hr_writer(Kind::Case)?;
        let mut c = clean_case(case)?;
        c.id = self.hr_id(Kind::Case, &m.organization_id, &c.id)?;
        let mut body = serde_json::to_value(&c)?;
        self.keep_created_at(Kind::Case, &m.organization_id, &c.id, &mut body)?;
        self.carry_compare_revision(Kind::Case, &m.organization_id, &c.id, &mut body)?;
        self.db()
            .put_record(Kind::Case, &m.organization_id, &c.id, &body)?;
        Ok(c.id)
    }

    /// A case's notes, oldest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn hr_case_notes(&self, case_id: &str) -> Result<Vec<HrCaseNote>> {
        let Some(m) = self.hr_reader(Kind::CaseNote)? else {
            return Ok(Vec::new());
        };
        let mut notes: Vec<HrCaseNote> =
            Self::typed(self.db().records(Kind::CaseNote, &m.organization_id)?)
                .into_iter()
                .filter(|(n, _): &(HrCaseNote, _)| n.case_id == case_id)
                .map(|(mut n, s)| {
                    n.sync = s;
                    n
                })
                .collect();
        notes.sort_by(|a, b| {
            a.created_at
                .cmp(&b.created_at)
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(notes)
    }

    /// Adds a note to a case; queued. Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_note`, `no_case`, `not_allowed`); a store failure.
    pub(crate) fn hr_add_case_note(&self, case_id: &str, body: &str) -> Result<String> {
        let m = self.hr_writer(Kind::CaseNote)?;
        let body = required(body, 10_000, "blank_note")?;
        if self
            .db()
            .record(Kind::Case, &m.organization_id, case_id)?
            .is_none()
        {
            return Err(invalid("no_case"));
        }
        let id = Uuid::new_v4().to_string();
        let note = HrCaseNote {
            id: id.clone(),
            case_id: case_id.to_owned(),
            body,
            created_by: self.signed_in_user_id(),
            created_at: Some(crate::api::now_rfc3339()),
            sync: HrSyncState::default(),
        };
        self.db().put_record(
            Kind::CaseNote,
            &m.organization_id,
            &id,
            &serde_json::to_value(&note)?,
        )?;
        Ok(id)
    }

    pub(crate) fn signed_in_user_id(&self) -> Option<String> {
        self.fresh_session().ok().map(|s| s.user_id)
    }

    /// A new id for an empty one; an existing one must be this
    /// organization's record of that kind.
    pub(crate) fn hr_id(&self, kind: Kind, org: &str, id: &str) -> Result<String> {
        if id.is_empty() {
            return Ok(Uuid::new_v4().to_string());
        }
        if self.db().record(kind, org, id)?.is_none() {
            return Err(invalid("not_found"));
        }
        Ok(id.to_owned())
    }

    /// Keeps the server's `created_at` on a change, or stamps a new record.
    pub(crate) fn keep_created_at(
        &self,
        kind: Kind,
        org: &str,
        id: &str,
        body: &mut Value,
    ) -> Result<()> {
        let created = self
            .db()
            .record(kind, org, id)?
            .and_then(|v| v.get("created_at").cloned())
            .filter(|v| !v.is_null())
            .unwrap_or_else(|| Value::String(crate::api::now_rfc3339()));
        body["created_at"] = created;
        Ok(())
    }

    fn hr_get_rows(&self, session: &mut Session, path: &str) -> Result<Value> {
        match self.remote.get_rows(&session.access_token, path) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                self.remote.get_rows(&session.access_token, path)
            }
            other => other,
        }
    }

    /// Calls an HR RPC, renewing once. `Err` inside the inner result is the
    /// server's refusal code, not a transport failure.
    fn hr_rpc(
        &self,
        session: &mut Session,
        name: &str,
        args: &Value,
    ) -> Result<std::result::Result<Value, String>> {
        let outcome = match self.remote.rpc(&session.access_token, name, args) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                self.remote.rpc(&session.access_token, name, args)
            }
            other => other,
        };
        match outcome {
            Ok(result) => Ok(Ok(result)),
            Err(CoreError::Rejected(code)) => Ok(Err(code)),
            Err(e) => Err(e),
        }
    }

    /// HR's step of a sync: the member's organizations, then the active
    /// organization's queued changes (oldest first) and its records.
    #[allow(clippy::too_many_lines)] // each table's page loop stays beside its sync ordering
    pub(crate) fn sync_hr(&self, session: &mut Session) -> Result<u32> {
        if let HrDoor::NeedsOrganization = self.hr_read_memberships(session)? {
            return Ok(0);
        }
        let Some(m) = self.hr_active_membership()? else {
            return Ok(0);
        };
        let org = m.organization_id.clone();
        let mut pushed = 0;
        let queued = self.db().queued_records(&org)?;
        for (kind, id, revision, body) in queued {
            if !kind.writable() {
                continue;
            }
            let mut row = body;
            row["organization_id"] = Value::String(org.clone());
            if let Some(obj) = row.as_object_mut() {
                // The server stamps who created a row; a note keeps its author.
                if kind != Kind::CaseNote {
                    obj.remove("created_by");
                }
            }
            let mut server_revision = None;
            let compare_write = compare_write_kind(kind);
            let refused = if compare_write {
                let mut base_revision = row.get("sync_revision").and_then(Value::as_i64);
                if base_revision.is_none() {
                    // Rows cached before the admission migration carry no server
                    // revision. Read the current revision once so the legacy row
                    // can enter the compare-and-write protocol instead of looping.
                    let row_id = Uuid::parse_str(&id).map_err(|_| invalid("not_found"))?;
                    let path = if kind == Kind::Application {
                        format!(
                            "/rest/v1/candidate_applications?select=id,sync_revision&id=eq.{row_id}"
                        )
                    } else {
                        format!(
                            "/rest/v1/{}?select=id,sync_revision&id=eq.{row_id}&organization_id=eq.{org}",
                            kind.table()
                        )
                    };
                    base_revision = self
                        .hr_get_rows(session, &path)?
                        .as_array()
                        .and_then(|rows| rows.first())
                        .and_then(|server| server.get("sync_revision"))
                        .and_then(Value::as_i64);
                    if let Some(base) = base_revision {
                        self.db().record_base_revision(kind, &id, revision, base)?;
                        row["sync_revision"] = json!(base);
                    }
                }
                let operation_id = row.get(HR_OP_ID).and_then(Value::as_str).map_or_else(
                    || {
                        let mut facts = row.clone();
                        if let Some(obj) = facts.as_object_mut() {
                            obj.remove(SERVER_BODY);
                        }
                        Uuid::new_v5(
                            &Uuid::NAMESPACE_URL,
                            if kind == Kind::Application {
                                format!(
                                    "hr-application|{id}|{revision}|{}",
                                    row["status"].as_str().unwrap_or_default()
                                )
                            } else {
                                format!("hr-row|{}|{id}|{revision}|{facts}", kind.table())
                            }
                            .as_bytes(),
                        )
                        .to_string()
                    },
                    str::to_owned,
                );
                let (rpc, args) = if kind == Kind::Application {
                    (
                        "hr_application_status_write",
                        json!({
                            "p_operation_id": operation_id,
                            "p_application_id": id,
                            "p_base_revision": base_revision,
                            "p_status": row["status"],
                        }),
                    )
                } else {
                    let mut write = row.clone();
                    if let Some(obj) = write.as_object_mut() {
                        obj.remove(HR_OP_ID);
                        obj.remove(SERVER_BODY);
                        obj.remove("sync_revision");
                        obj.remove("created_at");
                        obj.remove("updated_at");
                        if kind == Kind::MemoryFact {
                            for key in [
                                "scope",
                                "entity_id",
                                "category",
                                "source_type",
                                "learned_at",
                                "legal_hold_placed_at",
                            ] {
                                obj.remove(key);
                            }
                        }
                        if kind == Kind::Organization {
                            for key in ["plan", "subscription_status", "billing_period"] {
                                obj.remove(key);
                            }
                        }
                        if kind == Kind::Document {
                            obj.remove("signature_status");
                        }
                    }
                    (
                        "hr_row_sync_write",
                        json!({
                            "p_operation_id": operation_id,
                            "p_table": kind.table(),
                            "p_row_id": id,
                            "p_organization_id": org,
                            "p_base_revision": base_revision,
                            "p_body": write,
                        }),
                    )
                };
                match self.hr_rpc(session, rpc, &args)? {
                    Ok(result) => {
                        server_revision = result.get("revision").and_then(Value::as_i64);
                        None
                    }
                    Err(code) => Some(code),
                }
            } else {
                self.with_renewal(session, |t| {
                    if let Some(keys) = kind.patch_fields() {
                        let fields: serde_json::Map<String, Value> = keys
                            .iter()
                            .filter_map(|k| row.get(*k).map(|v| ((*k).to_owned(), v.clone())))
                            .collect();
                        let path = format!(
                            "/rest/v1/{}?id=eq.{}",
                            kind.table(),
                            Uuid::parse_str(&id).map_err(|_| invalid("not_found"))?
                        );
                        self.remote.patch_rows(t, &path, &Value::Object(fields))
                    } else if kind.insert_only() {
                        match self.remote.insert_member_row(t, kind.table(), &row) {
                            Err(CoreError::Rejected(code)) if code == "23505" => {
                                let path = format!(
                                    "/rest/v1/{}?select=*&id=eq.{}&organization_id=eq.{org}",
                                    kind.table(),
                                    Uuid::parse_str(&id).map_err(|_| invalid("not_found"))?
                                );
                                let rows = self.remote.get_rows(t, &path)?;
                                let exact = rows.as_array().is_some_and(|rows| {
                                    rows.iter().any(|server| {
                                        row.as_object().is_some_and(|sent| {
                                            sent.iter().all(|(key, value)| {
                                                same_server_value(value, server.get(key))
                                            })
                                        })
                                    })
                                });
                                if exact {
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
                })?
            };
            self.db()
                .record_sent(kind, &id, revision, refused.as_deref(), server_revision)?;
            if refused.is_none() {
                pushed += 1;
            }
        }
        let user = Uuid::parse_str(&session.user_id).map_err(|_| CoreError::SignedOut)?;
        for kind in Kind::all() {
            // A candidate's assessments are owners' and admins' only
            // (`is_org_admin`, migration 0189): no one else asks for them,
            // and a member who is no longer an admin keeps no copy.
            let admins_only = matches!(
                kind,
                Kind::Screening | Kind::WorkSample | Kind::Interview | Kind::Authenticity
            );
            if admins_only && !m.writes() {
                self.db().apply_records(kind, &org, &[])?;
                continue;
            }
            if !kind.pulled() || !kind_visible(&m, kind) {
                continue;
            }
            let base_path = format!(
                "/rest/v1/{}?select={}{}",
                kind.table(),
                kind.columns(),
                kind.filter(
                    &Uuid::parse_str(&org).map_err(|_| invalid("bad_organization"))?,
                    &user
                ),
            );
            let paged = !matches!(kind, Kind::Organization);
            let mut rows = Vec::new();
            let mut seen = std::collections::HashSet::new();
            let mut after = String::new();
            loop {
                let keyset = if after.is_empty() {
                    String::new()
                } else {
                    format!("&id=gt.{after}")
                };
                let path = if paged {
                    format!("{base_path}{keyset}")
                } else {
                    base_path.clone()
                };
                let page = match self.remote.get_rows(&session.access_token, &path) {
                    Err(CoreError::SignedOut) => {
                        *session = self.renew(session)?;
                        self.remote.get_rows(&session.access_token, &path)
                    }
                    other => other,
                }?;
                let Some(page) = page.as_array() else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                if paged && page.is_empty() {
                    break;
                }
                let mut next = None;
                for row in page {
                    let id = row
                        .get("id")
                        .and_then(Value::as_str)
                        .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                    if paged && Uuid::parse_str(id).is_err() {
                        return Err(CoreError::Server("bad_response".into()));
                    }
                    if !seen.insert(id.to_owned()) {
                        return Err(CoreError::Server("bad_pagination".into()));
                    }
                    next = Some(id.to_owned());
                    rows.push(row.clone());
                }
                if !paged {
                    break;
                }
                after = next.ok_or_else(|| CoreError::Server("bad_response".into()))?;
            }
            self.db().apply_records(kind, &org, &rows)?;
        }
        Ok(pushed)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ledger::{PendingCash, ServerAccount, ServerCashEvent};
    use crate::remote::{AuthUser, Remote};
    use std::collections::{BTreeMap, BTreeSet};
    use std::sync::{Arc, Mutex};

    const USER: &str = "6f1c1f9e-3b55-4d8a-9a52-0c7d1f0d4a11";

    #[test]
    fn every_select_is_one_uri_safe_list() {
        for kind in Kind::all() {
            assert!(
                !kind.columns().chars().any(char::is_whitespace),
                "{kind:?} carries whitespace in its select list"
            );
        }
    }

    /// HR's project, as far as the door and sync reach it.
    #[derive(Default)]
    #[allow(clippy::struct_excessive_bools)] // independent fake-server switches mirror independent server failures
    struct Server {
        orgs: Vec<(String, String)>,
        role: String,
        tables: BTreeMap<String, BTreeMap<String, Value>>,
        refuse: Option<String>,
        waitlist: bool,
        advisor_calls: Vec<Value>,
        /// Refuse inserts into this table (to test the undo).
        refuse_table: Option<String>,
        invites: u32,
        /// Every path a sync read.
        reads: Vec<String>,
        /// Collection reads malformed into an object instead of an array, by table.
        object_reads: std::collections::BTreeSet<String>,
        /// Collection reads carrying rows missing required fields, by table.
        malformed_rows: std::collections::BTreeSet<String>,
        /// Files stored, by path, with their sizes.
        uploads: BTreeMap<String, usize>,
        /// Export claims made, and whether the next is refused.
        claims: u32,
        refuse_claim: bool,
        /// The signing package a link opens, the token calls made, and
        /// the refusal the next one meets.
        signing: Option<Value>,
        public_calls: Vec<(String, Value)>,
        refuse_link: Option<String>,
        /// Merged into the Advisor's next responses (its proposed actions).
        advisor_extra: Option<Value>,
        /// The signed-in person is Dutiva staff (`is_admin_user`).
        staff: bool,
        /// Organizations their owner asked to delete: id, name.
        closing: Vec<(String, String)>,
        /// The server's next refusal of a deletion (`billing_active`…).
        refuse_close: Option<String>,
        /// The account-erasure endpoint's next refusal (`last_owner`…).
        delete_account_refusal: Option<String>,
        /// Server-filed advisor proposals: id -> (tool, exact payload, settled).
        agent_actions: BTreeMap<String, (String, Value, bool)>,
        /// Proposal ids a declined card asked the server to withdraw.
        agent_withdrawals: Vec<String>,
        /// The immutable organization behind each server-filed proposal.
        agent_action_orgs: BTreeMap<String, String>,
        /// A signature-send execution whose response is lost after its
        /// durable envelope fact. The next exact retry must reconcile it.
        drop_signature_response_for: Option<String>,
        /// How many signature envelopes this fixture actually created.
        signature_send_effects: u32,
        /// Server executions whose outcome is still uncertain locally.
        agent_uncertain_executions: BTreeSet<String>,
        /// A proposal whose execution lease is deliberately still held.
        hold_execution_for: Option<String>,
        /// Durable application-status receipts: operation -> exact facts and result.
        status_sync_ops: BTreeMap<String, (String, Value)>,
        /// Drop the next admitted application-status response after committing it.
        drop_status_sync_response: bool,
        /// The fake server-owned revision counter.
        next_status_sync_revision: i64,
        /// Simulate a cache written before server revisions existed.
        omit_app_revision: bool,
        /// Durable collaborative-row receipts: operation -> exact facts and result.
        row_sync_ops: BTreeMap<String, (String, Value)>,
        /// Drop the next admitted collaborative-row response after committing it.
        drop_row_sync_response: bool,
        /// The fake collaborative-row revision counter.
        next_row_sync_revision: i64,
    }

    #[derive(Clone, Default)]
    struct Fake(Arc<Mutex<Server>>);

    /// The one exact target the server-filed payload names, or none when a
    /// title is absent or ambiguous. Exact matches win; partial titles are
    /// only a fallback, mirroring the filing endpoint.
    fn fake_target(s: &Server, org: &str, tool: &str, payload: &Value) -> Option<String> {
        let table = if tool.starts_with("tasks.") {
            "compliance_tasks"
        } else if tool.starts_with("communications.") {
            "hr_communications"
        } else {
            "hr_generated_documents"
        };
        let keys: &[&str] = if table == "hr_generated_documents" {
            &["title_en", "title_fr", "ref"]
        } else {
            &["title"]
        };
        let needle = payload["title"]
            .as_str()
            .unwrap_or_default()
            .trim()
            .to_lowercase();
        if needle.is_empty() {
            return None;
        }
        let rows: Vec<&Value> = s
            .tables
            .get(table)?
            .values()
            .filter(|row| row["organization_id"].as_str() == Some(org))
            .collect();
        let exact: Vec<String> = rows
            .iter()
            .filter(|row| {
                keys.iter().any(|key| {
                    row[*key].as_str().unwrap_or_default().trim().to_lowercase() == needle
                })
            })
            .filter_map(|row| row["id"].as_str().map(str::to_owned))
            .collect();
        let partial: Vec<String> = rows
            .iter()
            .filter(|row| {
                keys.iter().any(|key| {
                    row[*key]
                        .as_str()
                        .unwrap_or_default()
                        .trim()
                        .to_lowercase()
                        .contains(&needle)
                })
            })
            .filter_map(|row| row["id"].as_str().map(str::to_owned))
            .collect();
        let matches = if exact.is_empty() { partial } else { exact };
        (matches.len() == 1).then(|| matches[0].clone())
    }

    fn target_required(tool: &str) -> bool {
        !matches!(tool, "tasks.create" | "communications.log")
    }

    /// The agent layer's role floor: member-and-above for tasks, owner/admin
    /// where the record itself carries legal or organization-wide effect.
    fn agent_role_writes(tool: &str, role: &str) -> bool {
        if tool.starts_with("tasks.") {
            matches!(
                role,
                "member" | "professional" | "manager" | "admin" | "owner"
            )
        } else {
            matches!(role, "admin" | "owner")
        }
    }

    impl Remote for Fake {
        fn domain(&self) -> &'static str {
            "hr"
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
        fn record_cash(&self, _: &str, _: &PendingCash) -> Result<()> {
            Err(CoreError::Offline)
        }
        fn fetch_accounts(&self, _: &str) -> Result<Vec<ServerAccount>> {
            Err(CoreError::Offline)
        }
        fn fetch_cash_events(&self, _: &str, _: u32) -> Result<Vec<ServerCashEvent>> {
            Err(CoreError::Offline)
        }
        #[cfg(feature = "memory")]
        fn push_memory(
            &self,
            _: &str,
            _: &crate::memory::MemoryOp,
        ) -> Result<Option<crate::memory::MemoryReceipt>> {
            panic!("HR has no personal memory vault")
        }
        #[cfg(feature = "memory")]
        fn fetch_memory_changes(
            &self,
            _: &str,
            _since_seq: i64,
            _: u32,
        ) -> Result<crate::memory::MemoryPull> {
            panic!("HR has no personal memory vault")
        }
        #[cfg(feature = "checkin")]
        fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
            panic!("HR has no check-ins")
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
            panic!("HR has no check-ins")
        }
        #[allow(clippy::too_many_lines)] // the fake server mirrors each RPC explicitly
        fn rpc(&self, _: &str, name: &str, args: &Value) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            match name {
                "claim_org_invitations" => Ok(json!(0)),
                "is_admin_user" => Ok(json!(s.staff)),
                "request_organization_deletion" => {
                    let id = args["p_organization_id"].as_str().unwrap().to_owned();
                    if let Some(code) = s.refuse_close.take() {
                        return Ok(json!({ "error": code }));
                    }
                    let Some(at) = s.orgs.iter().position(|(o, _)| *o == id) else {
                        return Ok(json!({"error": "not_allowed"}));
                    };
                    if s.role != "owner" {
                        return Ok(json!({"error": "not_allowed"}));
                    }
                    let org = s.orgs.remove(at);
                    s.tables.get_mut("organizations").map(|t| t.remove(&org.0));
                    s.closing.push(org);
                    Ok(json!({"purge_after": "2026-12-23T12:00:00+00:00"}))
                }
                "leave_organization" => {
                    let id = args["p_organization_id"].as_str().unwrap().to_owned();
                    if s.role == "owner" {
                        return Ok(json!({"error": "last_owner"}));
                    }
                    s.orgs.retain(|(o, _)| *o != id);
                    Ok(json!({}))
                }
                "my_organization_deletions" => Ok(Value::Array(
                    s.closing
                        .iter()
                        .map(|(id, name)| {
                            json!({"organization_id": id, "name": name,
                                   "requested_at": "2026-11-23T12:00:00+00:00",
                                   "purge_after": "2026-12-23T12:00:00+00:00"})
                        })
                        .collect(),
                )),
                "cancel_organization_deletion" => {
                    let id = args["p_organization_id"].as_str().unwrap();
                    let Some(at) = s.closing.iter().position(|(o, _)| o == id) else {
                        return Ok(json!({"error": "not_requested"}));
                    };
                    let org = s.closing.remove(at);
                    s.orgs.push(org);
                    Ok(json!({}))
                }
                "org_member_directory" => Ok(json!([
                    {"member_id": "11111111-1111-4111-8111-111111111111", "user_id": USER,
                     "email": "owner@example.ca", "role": s.role, "status": "active"},
                    {"member_id": "22222222-2222-4222-8222-222222222222", "user_id": "u2",
                     "email": "grace@example.ca", "role": "owner", "status": "active"},
                    {"member_id": "33333333-3333-4333-8333-333333333333", "user_id": "u3",
                     "email": "ada@example.ca", "role": "member", "status": "active"}
                ])),
                "mark_hr_workspace_notification_read" => {
                    let id = args["p_id"].as_str().unwrap().to_owned();
                    let rows = s
                        .tables
                        .entry("hr_workspace_notifications".into())
                        .or_default();
                    rows.get_mut(&id).unwrap()["read_at"] = json!("2026-11-22T12:00:00Z");
                    Ok(Value::Null)
                }
                "hr_row_sync_write" => {
                    if let Some(code) = s.refuse.clone() {
                        return Err(CoreError::Rejected(code));
                    }
                    let table = args["p_table"].as_str().unwrap_or_default();
                    if !matches!(
                        table,
                        "compliance_tasks"
                            | "compliance_findings"
                            | "hr_policies"
                            | "hr_obligations"
                            | "employees"
                            | "hr_cases"
                            | "hr_leaves"
                            | "hr_onboarding_tasks"
                            | "hr_performance_reviews"
                            | "hr_expiry_records"
                            | "hr_compensation_records"
                            | "hr_job_postings"
                            | "hr_candidates"
                            | "hr_wellbeing_initiatives"
                            | "hr_communications"
                            | "hr_advisor_memory_facts"
                            | "organizations"
                            | "hr_generated_documents"
                    ) {
                        return Err(CoreError::Rejected("bad_sync_write".into()));
                    }
                    let id = args["p_row_id"].as_str().unwrap_or_default();
                    let org = args["p_organization_id"].as_str().unwrap_or_default();
                    let op = args["p_operation_id"].as_str().unwrap_or_default();
                    let fingerprint = json!({
                        "table": table,
                        "row_id": id,
                        "organization_id": org,
                        "base_revision": args["p_base_revision"],
                        "body": args["p_body"],
                    })
                    .to_string();
                    if let Some((facts, result)) = s.row_sync_ops.get(op) {
                        if facts != &fingerprint {
                            return Err(CoreError::Rejected("key_conflict".into()));
                        }
                        return Ok(result.clone());
                    }
                    let existing = s.tables.get(table).and_then(|rows| rows.get(id)).cloned();
                    let current = existing
                        .as_ref()
                        .and_then(|row| row.get("sync_revision"))
                        .and_then(Value::as_i64);
                    match current {
                        Some(current) => {
                            if (if table == "organizations" {
                                existing.as_ref().and_then(|row| row["id"].as_str())
                            } else {
                                existing
                                    .as_ref()
                                    .and_then(|row| row["organization_id"].as_str())
                            }) != Some(org)
                                || args["p_base_revision"].as_i64() != Some(current)
                            {
                                return Err(CoreError::Rejected("sync_conflict".into()));
                            }
                        }
                        None if args["p_base_revision"].is_null() => {}
                        None => return Err(CoreError::Rejected("sync_conflict".into())),
                    }
                    s.next_row_sync_revision =
                        s.next_row_sync_revision.max(current.unwrap_or(0)) + 1;
                    let revision = s.next_row_sync_revision;
                    let mut row = existing.unwrap_or_else(|| json!({}));
                    for (key, value) in args["p_body"].as_object().cloned().unwrap_or_default() {
                        if !matches!(
                            key.as_str(),
                            "id" | "organization_id"
                                | "sync_revision"
                                | "created_at"
                                | "updated_at"
                        ) {
                            row[key] = value;
                        }
                    }
                    if table == "hr_generated_documents" && row.get("signature_status").is_none() {
                        row["signature_status"] = json!("not_sent");
                    }
                    row["id"] = json!(id);
                    if table != "organizations" {
                        row["organization_id"] = json!(org);
                    }
                    row["sync_revision"] = json!(revision);
                    s.tables
                        .entry(table.into())
                        .or_default()
                        .insert(id.to_owned(), row);
                    let result = json!({"result": "ok", "revision": revision, "table": table,
                                        "row_id": id, "organization_id": org});
                    s.row_sync_ops
                        .insert(op.to_owned(), (fingerprint, result.clone()));
                    if s.drop_row_sync_response {
                        s.drop_row_sync_response = false;
                        return Err(CoreError::Offline);
                    }
                    Ok(result)
                }
                "hr_application_status_write" => {
                    let id = args["p_application_id"].as_str().unwrap_or_default();
                    let op = args["p_operation_id"].as_str().unwrap_or_default();
                    let status = args["p_status"].as_str().unwrap_or_default();
                    let fingerprint = json!({
                        "row_id": id,
                        "base_revision": args["p_base_revision"],
                        "status": status,
                    })
                    .to_string();
                    if let Some((facts, result)) = s.status_sync_ops.get(op) {
                        if facts != &fingerprint {
                            return Err(CoreError::Rejected("key_conflict".into()));
                        }
                        return Ok(result.clone());
                    }
                    if status == "withdrawn" {
                        return Err(CoreError::Rejected("bad_sync_write".into()));
                    }
                    let Some((current_status, current)) = s
                        .tables
                        .get("candidate_applications")
                        .and_then(|rows| rows.get(id))
                        .map(|row| {
                            (
                                row["status"].as_str().unwrap_or_default().to_owned(),
                                row.get("sync_revision")
                                    .and_then(Value::as_i64)
                                    .unwrap_or(0),
                            )
                        })
                    else {
                        return Err(CoreError::Rejected("not_found".into()));
                    };
                    if current_status == "withdrawn" {
                        return Err(CoreError::Rejected("application_closed".into()));
                    }
                    if args["p_base_revision"].as_i64() != Some(current) {
                        return Err(CoreError::Rejected("sync_conflict".into()));
                    }
                    s.next_status_sync_revision = s.next_status_sync_revision.max(current) + 1;
                    let revision = s.next_status_sync_revision;
                    let row = s
                        .tables
                        .get_mut("candidate_applications")
                        .and_then(|rows| rows.get_mut(id))
                        .expect("the row was present above");
                    row["status"] = json!(status);
                    row["sync_revision"] = json!(revision);
                    let result = json!({"result": "ok", "revision": revision,
                                        "table": "candidate_applications", "row_id": id,
                                        "status": status});
                    s.status_sync_ops
                        .insert(op.to_owned(), (fingerprint, result.clone()));
                    if s.drop_status_sync_response {
                        s.drop_status_sync_response = false;
                        return Err(CoreError::Offline);
                    }
                    Ok(result)
                }
                "send_hr_document_for_signature" => {
                    if s.refuse_table.as_deref() == Some("hr_document_recipients") {
                        return Err(CoreError::Rejected("write_failed".into()));
                    }
                    let id = args["p_document_id"].as_str().unwrap_or_default();
                    let Some(doc) = s
                        .tables
                        .get("hr_generated_documents")
                        .and_then(|rows| rows.get(id))
                        .cloned()
                    else {
                        return Err(CoreError::Rejected("not_found".into()));
                    };
                    if doc["status"] != json!("approved")
                        || doc["signature_status"] != json!("not_sent")
                    {
                        return Err(CoreError::Rejected("bad_status".into()));
                    }
                    let org = doc["organization_id"]
                        .as_str()
                        .unwrap_or_default()
                        .to_owned();
                    let version = doc["current_version"].as_u64().unwrap_or(1);
                    let has_version = s.tables.get("hr_document_versions").is_some_and(|rows| {
                        rows.values().any(|row| {
                            row["document_id"].as_str() == Some(id)
                                && row["version_number"].as_u64() == Some(version)
                        })
                    });
                    if !has_version {
                        return Err(CoreError::Rejected("not_found".into()));
                    }
                    let Some(signers) = args["p_signers"].as_array() else {
                        return Err(CoreError::Rejected("no_signers".into()));
                    };
                    if signers.is_empty() {
                        return Err(CoreError::Rejected("no_signers".into()));
                    }
                    let signature_id = Uuid::new_v4().to_string();
                    let envelope = format!(
                        "ENV-{}",
                        Uuid::new_v4().simple().to_string()[..8].to_ascii_uppercase()
                    );
                    s.tables
                        .entry("hr_document_signatures".into())
                        .or_default()
                        .insert(
                            signature_id.clone(),
                            json!({
                                "id": signature_id,
                                "organization_id": org,
                                "document_id": id,
                                "provider": "dutiva_embedded",
                                "external_envelope_id": envelope,
                                "status": "sent",
                                "content_hash": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
                            }),
                        );
                    for (index, signer) in signers.iter().enumerate() {
                        let recipient_id = Uuid::new_v4().to_string();
                        s.tables
                            .entry("hr_document_recipients".into())
                            .or_default()
                            .insert(
                                recipient_id.clone(),
                                json!({
                                    "id": recipient_id,
                                    "organization_id": org,
                                    "document_id": id,
                                    "signature_id": signature_id,
                                    "recipient_type": signer["recipient_type"].as_str().unwrap_or("employee"),
                                    "name": signer["name"],
                                    "email": signer["email"],
                                    "signing_order": index + 1,
                                    "status": "pending"
                                }),
                            );
                    }
                    if let Some(row) = s
                        .tables
                        .get_mut("hr_generated_documents")
                        .and_then(|rows| rows.get_mut(id))
                    {
                        row["status"] = json!("sent_for_signature");
                        row["signature_status"] = json!("sent");
                    }
                    let audit_id = Uuid::new_v4().to_string();
                    s.tables
                        .entry("hr_document_audit_events".into())
                        .or_default()
                        .insert(
                            audit_id.clone(),
                            json!({
                                "id": audit_id,
                                "organization_id": org,
                                "document_id": id,
                                "event_type": "sent_for_signature",
                                "actor_label": args["p_actor_label"]
                            }),
                        );
                    Ok(json!({"signature_id": signature_id, "envelope_id": envelope}))
                }
                "create_organization" if s.waitlist => Ok(json!({"error": "WAITLIST"})),
                "create_organization" => {
                    let id = Uuid::new_v4().to_string();
                    let name = args["org_name"].as_str().unwrap_or_default().to_owned();
                    s.orgs.push((id.clone(), name.clone()));
                    s.tables.entry("organizations".into()).or_default().insert(
                        id.clone(),
                        json!({
                            "id": id,
                            "name": name,
                            "legal_name": Value::Null,
                            "default_jurisdiction": "Ontario",
                            "default_language": "EN",
                            "jurisdictions": ["Ontario"],
                            "enabled_modules": {},
                            "policy_review_days": 90,
                            "signing_reminder_days": 3,
                            "plan": "free",
                            "subscription_status": "inactive",
                            "billing_period": "monthly",
                            "agent_ceiling": {},
                            "created_at": "2026-12-01T12:00:00Z"
                        }),
                    );
                    s.role = "owner".into();
                    Ok(json!({"id": id, "member_role": "owner"}))
                }
                _ => Err(CoreError::Rejected("unknown".into())),
            }
        }
        #[allow(clippy::too_many_lines)] // the fake server mirrors each table's read shape explicitly
        fn get_rows(&self, _: &str, path: &str) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            s.reads.push(path.to_owned());
            let table = path
                .trim_start_matches("/rest/v1/")
                .split('?')
                .next()
                .unwrap_or_default();
            if s.object_reads.contains(table) {
                return Ok(json!({}));
            }
            if s.malformed_rows.contains(table) {
                return Ok(json!([{"organization_id": "dddddddd-0000-4000-8000-0000000000aa"}]));
            }
            if path.starts_with("/rest/v1/organization_members") {
                assert!(path.contains(&format!("user_id=eq.{USER}")));
                return Ok(Value::Array(
                    s.orgs
                        .iter()
                        .map(|(id, name)| {
                            json!({"organization_id": id, "role": s.role,
                                   "granted_modules": [], "organizations": {"name": name}})
                        })
                        .collect(),
                ));
            }
            if table == "organizations" {
                let id = path
                    .split("id=eq.")
                    .nth(1)
                    .unwrap()
                    .split('&')
                    .next()
                    .unwrap();
                return Ok(Value::Array(
                    s.tables
                        .get(table)
                        .and_then(|r| r.get(id))
                        .cloned()
                        .into_iter()
                        .collect(),
                ));
            }
            if table == "ai_model_providers" || table == "ai_model_routes" {
                let rows = s
                    .tables
                    .get(table)
                    .map_or_else(Vec::new, |r| r.values().cloned().collect::<Vec<_>>());
                return Ok(Value::Array(match path.split("&id=eq.").nth(1) {
                    Some(id) => rows.into_iter().filter(|r| r["id"] == id).collect(),
                    None => rows,
                }));
            }
            if table == "organization_invitations" {
                let org = path
                    .split("organization_id=eq.")
                    .nth(1)
                    .map(|rest| rest.split('&').next().unwrap_or_default());
                let after = path
                    .split(['?', '&'])
                    .find_map(|part| part.strip_prefix("id=gt."))
                    .unwrap_or_default();
                let limit = path
                    .split(['?', '&'])
                    .find_map(|part| part.strip_prefix("limit="))
                    .and_then(|value| value.parse::<usize>().ok())
                    .unwrap_or(usize::MAX);
                return Ok(Value::Array(s.tables.get(table).map_or_else(
                    Vec::new,
                    |rows| {
                        let mut page: Vec<Value> = rows
                            .values()
                            .filter(|row| {
                                org.is_none_or(|org| row["organization_id"].as_str() == Some(org))
                            })
                            .filter(|row| {
                                after.is_empty() || row["id"].as_str().unwrap_or_default() > after
                            })
                            .cloned()
                            .collect();
                        page.sort_by(|a, b| a["id"].as_str().cmp(&b["id"].as_str()));
                        page.into_iter().take(limit.min(500)).collect()
                    },
                )));
            }
            if table == "law_updates" {
                assert!(path.contains("event_type=eq.change"));
                let after = path
                    .split(['?', '&'])
                    .find_map(|part| part.strip_prefix("id=gt."))
                    .unwrap_or_default();
                let limit = path
                    .split(['?', '&'])
                    .find_map(|part| part.strip_prefix("limit="))
                    .and_then(|value| value.parse::<usize>().ok())
                    .unwrap_or(usize::MAX);
                let mut rows: Vec<Value> = s.tables.get(table).map_or_else(Vec::new, |rows| {
                    rows.values()
                        .filter(|row| {
                            row["event_type"]
                                .as_str()
                                .is_none_or(|kind| kind == "change")
                        })
                        .filter(|row| {
                            row["jurisdiction"].as_str().is_none_or(|jurisdiction| {
                                matches!(jurisdiction, "Ontario" | "Quebec" | "Federal")
                            })
                        })
                        .filter(|row| {
                            after.is_empty() || row["id"].as_str().unwrap_or_default() > after
                        })
                        .cloned()
                        .collect()
                });
                if path.contains("order=id.asc") {
                    rows.sort_by(|a, b| a["id"].as_str().cmp(&b["id"].as_str()));
                } else {
                    rows.sort_by(|a, b| {
                        b["detected_at"]
                            .as_str()
                            .cmp(&a["detected_at"].as_str())
                            .then_with(|| b["id"].as_str().cmp(&a["id"].as_str()))
                    });
                }
                return Ok(Value::Array(
                    rows.into_iter().take(limit.min(500)).collect(),
                ));
            }
            if table == "candidate_applications" && !path.contains("organization_id=eq.") {
                let id = path
                    .split("?id=eq.")
                    .nth(1)
                    .or_else(|| path.split("&id=eq.").nth(1))
                    .map(|id| id.split('&').next().unwrap_or_default().to_owned());
                return Ok(Value::Array(s.tables.get(table).map_or_else(
                    Vec::new,
                    |rows| {
                        rows.values()
                            .filter(|row| id.as_deref().is_none_or(|id| row["id"] == json!(id)))
                            .cloned()
                            .collect()
                    },
                )));
            }
            let org = path
                .split("organization_id=eq.")
                .nth(1)
                .unwrap()
                .split('&')
                .next()
                .unwrap();
            let rows: Vec<Value> = s.tables.get(table).map_or_else(Vec::new, |rows| {
                rows.values()
                    .filter(|r| r["organization_id"].as_str() == Some(org))
                    .filter(|r| {
                        path.split("&id=eq.")
                            .nth(1)
                            .or_else(|| path.split("?id=eq.").nth(1))
                            .is_none_or(|id| {
                                r["id"].as_str() == Some(id.split('&').next().unwrap_or_default())
                            })
                    })
                    .cloned()
                    .map(|mut row| {
                        if table == "candidate_applications"
                            && s.omit_app_revision
                            && let Some(obj) = row.as_object_mut()
                        {
                            obj.remove("sync_revision");
                        }
                        row
                    })
                    .collect()
            });
            let number = |key: &str| {
                path.split(&format!("&{key}="))
                    .nth(1)
                    .and_then(|v| v.split('&').next()?.parse::<usize>().ok())
            };
            let keyset = path
                .split('&')
                .find_map(|p| p.strip_prefix("id=gt."))
                .unwrap_or_default();
            Ok(Value::Array(
                rows.into_iter()
                    .filter(|row| {
                        keyset.is_empty() || row["id"].as_str().unwrap_or_default() > keyset
                    })
                    .take(number("limit").unwrap_or(usize::MAX).min(500))
                    .collect(),
            ))
        }
        fn insert_member_row(&self, _: &str, table: &str, row: &Value) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            if s.refuse_table.as_deref() == Some(table) {
                return Err(CoreError::Rejected("42501".into()));
            }
            let id = row["id"]
                .as_str()
                .map_or_else(|| Uuid::new_v4().to_string(), str::to_owned);
            let rows = s.tables.entry(table.into()).or_default();
            if rows.contains_key(&id) {
                return Err(CoreError::Rejected("23505".into()));
            }
            let mut row = row.clone();
            row["id"] = json!(id);
            if table == "organization_invitations" && row.get("created_at").is_none() {
                row["created_at"] = json!("2026-12-19T00:00:00Z");
            }
            rows.insert(id, row);
            Ok(())
        }
        fn upload_object(
            &self,
            _: &str,
            bucket: &str,
            path: &str,
            kind: &str,
            bytes: &[u8],
        ) -> Result<()> {
            assert_eq!((bucket, kind), ("hr-document-exports", "application/pdf"));
            self.0
                .lock()
                .unwrap()
                .uploads
                .insert(path.to_owned(), bytes.len());
            Ok(())
        }
        fn sign_object(&self, _: &str, bucket: &str, path: &str, seconds: u32) -> Result<String> {
            assert!(self.0.lock().unwrap().uploads.contains_key(path));
            Ok(format!(
                "https://files.example/{bucket}/{path}?ttl={seconds}"
            ))
        }
        fn patch_rows(&self, _: &str, path: &str, fields: &Value) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            let table = path
                .trim_start_matches("/rest/v1/")
                .split('?')
                .next()
                .unwrap()
                .to_owned();
            let id = path
                .split("id=eq.")
                .nth(1)
                .unwrap()
                .split('&')
                .next()
                .unwrap()
                .to_owned();
            // Members live behind org_member_directory here: a patch to one
            // is kept as a row of its own.
            let row = s
                .tables
                .entry(table)
                .or_default()
                .entry(id.clone())
                .or_insert_with(|| json!({ "id": id }));
            for (k, v) in fields.as_object().unwrap() {
                row[k] = v.clone();
            }
            Ok(())
        }
        fn delete_rows(&self, _: &str, path: &str) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            let table = path
                .trim_start_matches("/rest/v1/")
                .split('?')
                .next()
                .unwrap()
                .to_owned();
            let (key, value) = path
                .split('?')
                .nth(1)
                .unwrap()
                .split('&')
                .next()
                .unwrap()
                .split_once("=eq.")
                .unwrap();
            if let Some(rows) = s.tables.get_mut(&table) {
                rows.retain(|_, r| r[key] != json!(value));
            }
            Ok(())
        }
        fn public_rpc(&self, name: &str, args: &Value) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            s.public_calls.push((name.to_owned(), args.clone()));
            if let Some(m) = s.refuse_link.clone() {
                return Err(CoreError::Rejected(m));
            }
            match name {
                "get_hr_signing_package_by_token" => Ok(s.signing.clone().unwrap_or(Value::Null)),
                "apply_hr_document_signature_by_token" => {
                    Ok(json!({"document_id": "d1", "signature_status": "signed"}))
                }
                "decline_hr_document_signature_by_token" => {
                    Ok(json!({"document_id": "d1", "signature_status": "declined"}))
                }
                _ => Ok(Value::Null),
            }
        }
        #[allow(clippy::too_many_lines)] // one fixture server models the small backend surface
        fn call_function(&self, _: &str, name: &str, body: &Value) -> Result<Value> {
            if name == "delete-personal-account" {
                assert!(
                    body["operationId"]
                        .as_str()
                        .is_some_and(|id| !id.is_empty())
                );
                let mut s = self.0.lock().unwrap();
                if let Some(code) = s.delete_account_refusal.take() {
                    return Err(CoreError::Rejected(code));
                }
                s.orgs.clear();
                s.tables.clear();
                return Ok(json!({"deleted": true}));
            }
            if name == "create-support-ticket" {
                assert_eq!(body["category"], json!("privacy"));
                return Ok(
                    json!({"data": {"id": "t1", "public_reference": "DUT-1234", "status": "new"}}),
                );
            }
            if name == "send-org-invite" {
                return Ok(json!({"emailed": true}));
            }
            if name == "create-portal-session" {
                return Ok(json!({"url": "https://billing.stripe.com/p/session"}));
            }
            if name == "create-checkout-session" {
                assert_eq!(body["billingPeriod"], json!("annual"));
                return Ok(json!({"url": "https://checkout.stripe.com/c/pay"}));
            }
            if name == "record-export" {
                let mut s = self.0.lock().unwrap();
                s.claims += 1;
                if s.refuse_claim {
                    return Err(CoreError::Rejected("rate_limited".into()));
                }
                assert_eq!(body["content_sha256"].as_str().unwrap().len(), 64);
                return Ok(json!({"export_id": Uuid::new_v4().to_string()}));
            }
            if name == "send-signing-invite" {
                self.0.lock().unwrap().invites += 1;
                return Ok(json!({"sent": 1}));
            }
            if name == "advisor-agent-action" {
                let mut s = self.0.lock().unwrap();
                let org = body["organization_id"].as_str().unwrap().to_owned();
                let id = body["proposal_id"].as_str().unwrap();
                if s.agent_action_orgs.get(id) != Some(&org) {
                    return Err(CoreError::Rejected("not_found".into()));
                }
                let Some((tool, payload, consumed)) = s.agent_actions.get(id).cloned() else {
                    return Err(CoreError::Rejected("not_found".into()));
                };
                if body["withdraw"] == true {
                    if s.agent_uncertain_executions.contains(id) {
                        return Err(CoreError::Rejected("not_pending".into()));
                    }
                    if consumed {
                        return Ok(json!({"status":"already"}));
                    }
                    if let Some(row) = s.agent_actions.get_mut(id) {
                        row.2 = true;
                    }
                    s.agent_withdrawals.push(id.to_owned());
                    return Ok(json!({"status":"withdrawn"}));
                }
                if consumed && tool != "documents.send_for_signature" {
                    return Err(CoreError::Rejected("replayed".into()));
                }
                if s.hold_execution_for.as_deref() == Some(id) {
                    return Err(CoreError::Rejected("execution_in_progress".into()));
                }
                if let Some(row) = s.agent_actions.get_mut(id) {
                    row.2 = true;
                }
                let table = if tool.starts_with("tasks.") {
                    "compliance_tasks"
                } else if tool.starts_with("communications.") {
                    "hr_communications"
                } else {
                    "hr_generated_documents"
                };
                let drop_signature_response = s.drop_signature_response_for.as_deref() == Some(id);
                let mut signature_effect_created = false;
                let rows = s.tables.entry(table.into()).or_default();
                let target = payload["targetId"].as_str().map(str::to_owned);
                let found = target.and_then(|id| {
                    rows.get(&id)
                        .filter(|r| r["organization_id"].as_str() == Some(org.as_str()))
                        .and(Some(id))
                });
                let now = "2026-11-23T12:00:00+00:00";
                let outcome = match tool.as_str() {
                    "tasks.create" => {
                        let id = Uuid::new_v4().to_string();
                        rows.insert(id.clone(), json!({
                            "id": id, "organization_id": org,
                            "title": payload["title"], "description": payload["details"],
                            "category": "general", "priority": payload["priority"].as_str().unwrap_or("medium"),
                            "status": "open", "due_at": payload["dueDate"], "completed_at": null,
                            "metadata": {"source": "advisor_action"}, "created_at": now, "updated_at": now,
                        }));
                        json!({"status":"done","entity_id":id,"count":0,
                               "items":[{"title":payload["title"]}]})
                    }
                    "tasks.complete" => {
                        let Some(id) = found else {
                            return Err(CoreError::Rejected("not_found".into()));
                        };
                        let row = rows.get_mut(&id).unwrap();
                        let status = if row["status"] == "completed" {
                            "already"
                        } else {
                            "done"
                        };
                        row["status"] = json!("completed");
                        row["completed_at"] = json!(now);
                        json!({"status":status,"entity_id":id,"count":0,
                               "items":[{"title":row["title"]}]})
                    }
                    "communications.log" => {
                        let id = Uuid::new_v4().to_string();
                        let status = payload["status"].as_str().unwrap_or("draft");
                        rows.insert(id.clone(), json!({
                            "id": id, "organization_id": org, "title": payload["title"],
                            "audience": payload["audience"], "channel": payload["channel"].as_str().unwrap_or("other"),
                            "status": status, "scheduled_for": payload["scheduledFor"],
                            "sent_on": if status == "sent" { json!("2026-11-23") } else { Value::Null },
                            "note": payload["note"], "created_at": now, "updated_at": now,
                        }));
                        json!({"status":"done","entity_id":id,"count":0,
                               "items":[{"title":payload["title"],"detail":status}]})
                    }
                    "communications.mark_sent" => {
                        let Some(id) = found else {
                            return Err(CoreError::Rejected("not_found".into()));
                        };
                        let row = rows.get_mut(&id).unwrap();
                        let status = if row["status"] == "sent" {
                            "already"
                        } else {
                            "done"
                        };
                        row["status"] = json!("sent");
                        row["sent_on"] = json!("2026-11-23");
                        json!({"status":status,"entity_id":id,"count":0,
                               "items":[{"title":row["title"]}]})
                    }
                    "documents.approve" => {
                        let doc = found
                            .as_deref()
                            .and_then(|id| rows.get_mut(id))
                            .filter(|r| r["organization_id"].as_str() == Some(org.as_str()));
                        let Some(row) = doc else {
                            return Err(CoreError::Rejected("not_found".into()));
                        };
                        let status = if row["status"] == "approved" {
                            "already"
                        } else {
                            "done"
                        };
                        row["status"] = json!("approved");
                        json!({"status":status,"entity_id":row["id"],"count":0,
                               "items":[{"title":format!("{} — {}", row["ref"].as_str().unwrap_or_default(), row["title_en"].as_str().unwrap_or_default())}]})
                    }
                    "documents.send_for_signature" => {
                        let doc = found
                            .as_deref()
                            .and_then(|id| rows.get_mut(id))
                            .filter(|r| r["organization_id"].as_str() == Some(org.as_str()));
                        let Some(row) = doc else {
                            return Err(CoreError::Rejected("not_found".into()));
                        };
                        if row["signature_status"] == "not_sent" {
                            row["status"] = json!("sent_for_signature");
                            row["signature_status"] = json!("sent");
                            signature_effect_created = true;
                            json!({"status":"done","entity_id":row["id"],"count":0,
                                   "items":[{"title":row["ref"]}]})
                        } else {
                            if !consumed {
                                return Err(CoreError::Rejected("already_sent".into()));
                            }
                            json!({"status":"done","entity_id":row["id"],"count":0,
                                   "items":[{"title":row["ref"]}]})
                        }
                    }
                    _ => return Err(CoreError::Rejected("unknown_tool".into())),
                };
                if signature_effect_created {
                    s.signature_send_effects += 1;
                    if drop_signature_response {
                        s.drop_signature_response_for = None;
                        s.agent_uncertain_executions.insert(id.to_owned());
                        return Err(CoreError::Offline);
                    }
                }
                s.agent_uncertain_executions.remove(id);
                return Ok(outcome);
            }
            assert_eq!(name, "advisor-chat");
            let mut s = self.0.lock().unwrap();
            s.advisor_calls.push(body.clone());
            let id = body["conversation_id"]
                .as_str()
                .map_or_else(|| Uuid::new_v4().to_string(), str::to_owned);
            let mut response = json!({
                "route": {"responseMode": "hr"},
                "jurisdiction": {"value": "Ontario"},
                "legalBasis": {"items": [{"label": {"en": "ESA s. 57", "fr": "LNE art. 57"}}]},
                "warnings": []
            });
            if let Some(Value::Object(extra)) = &s.advisor_extra {
                for (k, v) in extra {
                    response[k] = v.clone();
                }
            }
            if let Some(actions) = response["proposedActions"].as_array_mut() {
                let mut kept = Vec::new();
                for action in actions.iter_mut() {
                    let tool = action["toolId"].as_str().unwrap_or_default().to_owned();
                    let writes = matches!(
                        tool.as_str(),
                        "tasks.create"
                            | "tasks.complete"
                            | "communications.log"
                            | "communications.mark_sent"
                            | "documents.approve"
                            | "documents.send_for_signature"
                    );
                    if !writes {
                        kept.push(action.clone());
                        continue;
                    }
                    if !agent_role_writes(&tool, &s.role) {
                        continue;
                    }
                    let pid = Uuid::new_v4().to_string();
                    let mut params = action["params"].clone();
                    let mut exact = params.clone();
                    if let Some(obj) = exact.as_object_mut() {
                        obj.remove("__serverProposalId");
                        obj.remove("__serverOrganizationId");
                    }
                    let org = body["organization_id"].as_str().unwrap_or_default();
                    let mut wire_target = None;
                    if target_required(&tool)
                        && let Some(target) = fake_target(&s, org, &tool, &exact)
                    {
                        exact["targetId"] = json!(target.clone());
                        wire_target = Some(target);
                    }
                    if target_required(&tool) && wire_target.is_none() {
                        continue;
                    }
                    if let Some(obj) = params.as_object_mut() {
                        if let Some(target) = wire_target {
                            obj.insert("__serverTargetId".into(), json!(target));
                        }
                        obj.insert("__serverProposalId".into(), json!(pid));
                        obj.insert(
                            "__serverOrganizationId".into(),
                            body["organization_id"].clone(),
                        );
                    }
                    action["params"] = params;
                    s.agent_actions
                        .insert(pid.clone(), (tool.clone(), exact, false));
                    s.agent_action_orgs.insert(pid, org.to_owned());
                    kept.push(action.clone());
                }
                *actions = kept;
            }
            Ok(json!({"data": {
                "reply": "Ontario's ESA sets eight weeks for eight years.",
                "conversation_id": id,
                "advisor_response": response
            }}))
        }
        fn upsert_member_row(&self, _: &str, table: &str, on: &str, row: &Value) -> Result<()> {
            assert_eq!(on, "id");
            let mut s = self.0.lock().unwrap();
            if let Some(code) = &s.refuse {
                return Err(CoreError::Rejected(code.clone()));
            }
            let id = row["id"].as_str().unwrap().to_owned();
            s.tables
                .entry(table.into())
                .or_default()
                .insert(id, row.clone());
            Ok(())
        }
    }

    fn core(fake: &Fake) -> Core {
        let core = Core::with_store(
            Store::open_in_memory(&[7; 32]).unwrap(),
            Box::new(fake.clone()),
        );
        core.verify_code("owner@example.ca", "123456").unwrap();
        core
    }

    /// A wire param object as the server's proposal filing emits it: the exact
    /// action params plus routing identity. The fake server keeps the exact
    /// payload under that id, as the real table does.
    fn advisor_wire_params(fake: &Fake, tool: &str, params: Value) -> String {
        let mut s = fake.0.lock().unwrap();
        let pid = Uuid::new_v4().to_string();
        let org = s.orgs[0].0.clone();
        let original = params;
        let mut exact = original.clone();
        let mut wire_target = None;
        if target_required(tool) {
            let target = fake_target(&s, &org, tool, &exact).expect("one target");
            exact["targetId"] = json!(target.clone());
            wire_target = Some(target);
        }
        s.agent_actions
            .insert(pid.clone(), (tool.to_owned(), exact.clone(), false));
        s.agent_action_orgs.insert(pid.clone(), org.clone());
        let mut params = original;
        if let Some(target) = wire_target {
            params["__serverTargetId"] = json!(target);
        }
        params["__serverProposalId"] = json!(pid);
        params["__serverOrganizationId"] = json!(org);
        params.to_string()
    }

    #[test]
    fn the_door_creates_an_organization_and_lets_the_owner_in() {
        let fake = Fake::default();
        let core = core(&fake);
        assert_eq!(core.hr().hr_door().unwrap(), HrDoor::NeedsOrganization);
        assert!(core.hr().hr_active_membership().unwrap().is_none());
        let door = core
            .hr()
            .hr_create_organization("  Maple Bakery ", None)
            .unwrap();
        let HrDoor::Member(m) = door else {
            panic!("not in")
        };
        assert_eq!(m[0].organization_name, "Maple Bakery");
        let active = core.hr().hr_active_membership().unwrap().unwrap();
        assert!(active.writes());
        assert_eq!(active.modules().len(), HrModule::ALL.len());
    }

    #[test]
    fn a_full_platform_puts_the_member_on_the_waitlist() {
        let fake = Fake::default();
        fake.0.lock().unwrap().waitlist = true;
        let core = core(&fake);
        assert!(matches!(
            core.hr().hr_create_organization("Maple", None),
            Err(CoreError::Rejected(c)) if c == "waitlist"
        ));
    }

    #[test]
    fn a_manager_is_someone_else_on_the_team_and_never_a_loop() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let ada = core.hr().hr_save_person(person("Ada Lovelace")).unwrap();
        let grace = core
            .hr()
            .hr_save_person(HrPerson {
                manager_id: Some(ada.clone()),
                ..person("Grace Hopper")
            })
            .unwrap();
        let alan = core
            .hr()
            .hr_save_person(HrPerson {
                manager_id: Some(grace.clone()),
                ..person("Alan Turing")
            })
            .unwrap();
        core.hr()
            .hr_save_person(HrPerson {
                status: "terminated".into(),
                termination_date: Some("2026-10-01".into()),
                ..person("Barbara Liskov")
            })
            .unwrap();
        let names = |id: &str| -> Vec<String> {
            core.hr()
                .hr_manager_choices(id)
                .unwrap()
                .into_iter()
                .map(|p| p.name)
                .collect()
        };
        // Someone new: anyone still employed.
        assert_eq!(names(""), ["Ada Lovelace", "Alan Turing", "Grace Hopper"]);
        // Ada: not Grace or Alan, who report to her.
        assert_eq!(names(&ada), Vec::<String>::new());
        assert_eq!(names(&alan), ["Ada Lovelace", "Grace Hopper"]);
        let mut top = core
            .hr()
            .hr_people()
            .unwrap()
            .into_iter()
            .find(|p| p.id == ada)
            .unwrap();
        top.manager_id = Some(alan.clone());
        assert!(matches!(
            core.hr().hr_save_person(top.clone()),
            Err(CoreError::InvalidHr(c)) if c == "bad_manager"
        ));
        top.manager_id = Some(ada.clone());
        assert!(matches!(
            core.hr().hr_save_person(top),
            Err(CoreError::InvalidHr(c)) if c == "bad_manager"
        ));
    }

    #[test]
    fn people_and_cases_are_drafted_offline_then_synced() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();

        let ada = core.hr().hr_save_person(person("Ada Lovelace")).unwrap();
        let case = core
            .hr()
            .hr_save_case(HrCase {
                title: "Accommodation request".into(),
                case_type: "Accommodation".into(),
                employee_id: Some(ada.clone()),
                jurisdiction: "Ontario".into(),
                status: "open".into(),
                ..HrCase::default()
            })
            .unwrap();
        core.hr()
            .hr_add_case_note(&case, "Met; an ergonomic chair is ordered.")
            .unwrap();
        assert!(core.hr().hr_people().unwrap()[0].sync.pending);

        let report = core.sync().unwrap();
        assert_eq!(report.pushed, 3);
        let people = core.hr().hr_people().unwrap();
        assert_eq!(people.len(), 1);
        assert!(!people[0].sync.pending);
        assert_eq!(
            core.hr().hr_cases().unwrap()[0].employee_id.as_deref(),
            Some(ada.as_str())
        );
        let notes = core.hr().hr_case_notes(&case).unwrap();
        assert_eq!(notes[0].created_by.as_deref(), Some(USER));

        // The server's copy carries the organization, not the device's guess.
        let s = fake.0.lock().unwrap();
        let org = &s.orgs[0].0;
        assert_eq!(s.tables["employees"][&ada]["organization_id"], json!(org));
        assert!(s.tables["employees"][&ada].get("created_by").is_none());
    }

    #[test]
    fn a_kind_with_more_than_one_page_syncs_every_row() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        {
            let mut s = fake.0.lock().unwrap();
            let rows = s.tables.entry("employees".into()).or_default();
            for i in 0..1001 {
                let id = format!("eeeeeeee-0000-4000-8000-{i:012x}");
                rows.insert(
                    id.clone(),
                    json!({
                        "id": id,
                        "organization_id": org.clone(),
                        "name": format!("Person {i}"),
                        "jurisdiction": "Ontario",
                        "status": "active",
                        "created_at": "2026-12-01T12:00:00Z"
                    }),
                );
            }
        }

        core.sync().unwrap();

        assert_eq!(core.hr().hr_people().unwrap().len(), 1001);
        let reads = &fake.0.lock().unwrap().reads;
        let terminal = "id=gt.eeeeeeee-0000-4000-8000-0000000003e8";
        assert!(
            reads
                .iter()
                .any(|p| p.starts_with("/rest/v1/employees?") && p.contains(terminal)),
            "the terminal empty-page read is required: {reads:?}"
        );
        assert!(reads.iter().all(|p| !p.contains("offset=")), "{reads:?}");
    }

    #[test]
    fn a_limited_law_update_review_still_lists_every_change() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        {
            let mut state = fake.0.lock().unwrap();
            let rows = state.tables.entry("law_updates".into()).or_default();
            for index in 0usize..=50 {
                let id = format!("dddddddd-0000-4000-8000-{index:012x}");
                let day = 19 - index / 24;
                let hour = index % 24;
                rows.insert(
                    id.clone(),
                    json!({"id": id, "jurisdiction": "Ontario", "law_name": format!("Law {index}"),
                           "url": "https://example.ca/law", "event_type": "change",
                           "review_status": "machine_curated",
                           "detected_at": format!("2026-12-{day:02}T{hour:02}:00:00Z")}),
                );
            }
        }

        core.sync().unwrap();

        let laws = core.hr().hr_law_updates("en").unwrap();
        assert_eq!(laws.len(), 51);
        assert!(
            laws.iter()
                .any(|row| row.id == "dddddddd-0000-4000-8000-000000000032")
        );
        let reads = &fake.0.lock().unwrap().reads;
        let terminal = "id=gt.dddddddd-0000-4000-8000-000000000032";
        assert!(
            reads
                .iter()
                .any(|path| path.starts_with("/rest/v1/law_updates?") && path.contains(terminal)),
            "the terminal empty-page read is required: {reads:?}"
        );
        assert!(
            reads.iter().all(|path| !path.contains("offset=")),
            "{reads:?}"
        );
    }

    #[test]
    fn malformed_law_update_paging_evidence_fails_closed() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("law_updates".into())
            .or_default()
            .insert(
                "bad".into(),
                json!({"id": "not-a-uuid", "jurisdiction": "Ontario", "law_name": "Malformed",
                       "url": "https://example.ca/law", "event_type": "change",
                       "review_status": "machine_curated", "detected_at": "2026-12-19T00:00:00Z"}),
            );

        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("malformed law-update paging evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[test]
    fn duplicated_law_update_paging_evidence_fails_closed() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let duplicated = "dddddddd-0000-4000-8000-0000000000d1";
        {
            let mut state = fake.0.lock().unwrap();
            let rows = state.tables.entry("law_updates".into()).or_default();
            for key in ["a", "b"] {
                rows.insert(
                    key.into(),
                    json!({"id": duplicated, "jurisdiction": "Ontario", "law_name": "Duplicate",
                           "url": "https://example.ca/law", "event_type": "change",
                           "review_status": "machine_curated", "detected_at": "2026-12-19T00:00:00Z"}),
                );
            }
        }

        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("duplicated law-update paging evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[test]
    fn a_malformed_hr_membership_row_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        assert_eq!(core.hr().hr_memberships().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .malformed_rows
            .insert("organization_members".into());

        let Err(CoreError::Server(failure)) = core.hr().hr_door() else {
            panic!("malformed HR membership row evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.hr().hr_memberships().unwrap().len(), 1);
    }

    #[test]
    fn a_malformed_hr_membership_shape_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        assert_eq!(core.hr().hr_memberships().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .object_reads
            .insert("organization_members".into());

        let Err(CoreError::Server(failure)) = core.hr().hr_door() else {
            panic!("malformed HR membership evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.hr().hr_memberships().unwrap().len(), 1);
    }

    #[test]
    fn a_malformed_hr_collection_shape_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("employees".into())
            .or_default()
            .insert(
                "employee".into(),
                json!({"id": "eeeeeeee-0000-4000-8000-000000000104", "organization_id": org,
                       "name": "Ada", "jurisdiction": "Ontario", "status": "active"}),
            );
        core.sync().unwrap();
        assert_eq!(core.hr().hr_people().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .object_reads
            .insert("employees".into());

        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("malformed collection shape did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.hr().hr_people().unwrap().len(), 1);
    }

    #[test]
    fn a_malformed_hr_paging_key_fails_closed() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("employees".into())
            .or_default()
            .insert(
                "bad".into(),
                json!({"id": "not-a-uuid", "organization_id": org, "name": "Malformed",
                   "jurisdiction": "Ontario", "status": "active"}),
            );
        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("malformed paging key did not fail closed")
        };
        assert_eq!(failure, "bad_response");
    }

    #[test]
    fn a_duplicated_hr_paging_key_fails_closed() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let duplicated = "eeeeeeee-0000-4000-8000-0000000000d1";
        {
            let mut state = fake.0.lock().unwrap();
            let rows = state.tables.entry("employees".into()).or_default();
            for key in ["a", "b"] {
                rows.insert(
                    key.into(),
                    json!({"id": duplicated, "organization_id": org, "name": format!("Duplicate {key}"),
                           "jurisdiction": "Ontario", "status": "active"}),
                );
            }
        }
        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("duplicated paging key did not fail closed")
        };
        assert_eq!(failure, "bad_pagination");
    }

    #[test]
    fn a_refused_change_keeps_its_reason_and_a_new_edit_retries_it() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let id = core.hr().hr_save_person(person("Ada")).unwrap();
        fake.0.lock().unwrap().refuse = Some("42501".into());
        core.sync().unwrap();
        let p = core.hr().hr_people().unwrap()[0].clone();
        assert_eq!(p.sync.error.as_deref(), Some("42501"));
        assert!(!p.sync.pending);

        fake.0.lock().unwrap().refuse = None;
        let mut again = p;
        again.title = Some("Engineer".into());
        core.hr().hr_save_person(again).unwrap();
        core.sync().unwrap();
        let p = &core.hr().hr_people().unwrap()[0];
        assert_eq!(p.id, id);
        assert_eq!(p.title.as_deref(), Some("Engineer"));
        assert_eq!(p.sync.error, None);
    }

    #[test]
    fn a_reader_cannot_write_and_a_scoped_consultant_sees_only_their_module() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        core.hr().hr_save_person(person("Ada")).unwrap();
        core.sync().unwrap();

        fake.0.lock().unwrap().role = "manager".into();
        core.sync().unwrap();
        assert!(matches!(
            core.hr().hr_save_person(person("Grace")),
            Err(CoreError::InvalidHr(c)) if c == "not_allowed"
        ));
        assert_eq!(core.hr().hr_people().unwrap().len(), 1);

        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        core.db()
            .replace_memberships(&[HrMembership {
                organization_id: org,
                organization_name: "Maple".into(),
                role: HrRole::Consultant,
                granted_modules: vec!["cases".into()],
                access_expires_at: None,
            }])
            .unwrap();
        assert_eq!(core.hr().hr_people().unwrap().len(), 0);
    }

    #[test]
    fn tasks_keep_what_the_app_does_not_edit_and_completion_is_stamped() {
        use crate::hr_compliance::HrTask;
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let id = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("compliance_tasks".into())
            .or_default()
            .insert(
                id.clone(),
                json!({"id": id, "organization_id": org, "title": "Review the leave policy",
                       "category": "policy", "priority": "high", "status": "open",
                       "due_at": "2026-12-01T00:00:00+00:00",
                       "metadata": {"kind": "policy_review", "policy_id": "p1"},
                       "created_at": "2026-11-01T00:00:00Z"}),
            );
        core.sync().unwrap();
        let t = core.hr().hr_tasks().unwrap().remove(0);
        assert_eq!(t.due_date.as_deref(), Some("2026-12-01"));
        assert_eq!(t.linked_kind.as_deref(), Some("policy_review"));

        core.hr()
            .hr_save_task(HrTask {
                status: "completed".into(),
                ..t
            })
            .unwrap();
        assert!(core.hr().hr_tasks().unwrap()[0].completed_at.is_some());
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let row = &s.tables["compliance_tasks"][&id];
        assert_eq!(row["metadata"]["policy_id"], json!("p1"));
        assert_eq!(row["status"], json!("completed"));
        assert!(row["completed_at"].is_string());
        assert_eq!(row["due_at"], json!("2026-12-01"));
    }

    #[test]
    fn a_compliance_task_receipt_replays_after_a_lost_response() {
        use crate::hr_compliance::HrTask;
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let id = core
            .hr()
            .hr_save_task(HrTask {
                title: "Review policy".into(),
                category: "policy".into(),
                priority: "high".into(),
                status: "open".into(),
                ..HrTask::default()
            })
            .unwrap();
        core.sync().unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let first_revision =
            fake.0.lock().unwrap().tables["compliance_tasks"][&id]["sync_revision"]
                .as_i64()
                .unwrap();

        let mut task = core
            .hr()
            .hr_tasks()
            .unwrap()
            .into_iter()
            .find(|t| t.id == id)
            .unwrap();
        task.status = "in_progress".into();
        core.hr().hr_save_task(task).unwrap();
        fake.0.lock().unwrap().drop_row_sync_response = true;
        assert!(matches!(core.sync(), Err(CoreError::Offline)));
        let committed_revision =
            fake.0.lock().unwrap().tables["compliance_tasks"][&id]["sync_revision"]
                .as_i64()
                .unwrap();
        assert!(committed_revision > first_revision);

        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["compliance_tasks"][&id]["sync_revision"],
            json!(committed_revision)
        );
        assert_eq!(
            s.tables["compliance_tasks"][&id]["status"],
            json!("in_progress")
        );
        assert_eq!(s.tables["compliance_tasks"].len(), 1);
        assert_eq!(s.row_sync_ops.len(), 2);
        drop(s);
        let stored = core.db().record(Kind::Task, &org, &id).unwrap().unwrap();
        assert_eq!(stored["sync_revision"], json!(committed_revision));
        assert!(!core.hr().hr_tasks().unwrap()[0].sync.pending);
    }

    #[test]
    fn an_admitted_revision_survives_a_newer_local_revision() {
        let store = Store::open_in_memory(&[7; 32]).unwrap();
        let org = Uuid::new_v4().to_string();
        let id = Uuid::new_v4().to_string();
        store
            .put_record(
                Kind::Task,
                &org,
                &id,
                &json!({"id": id, "title": "first", HR_OP_ID: "first"}),
            )
            .unwrap();
        store
            .put_record(
                Kind::Task,
                &org,
                &id,
                &json!({"id": id, "title": "second", HR_OP_ID: "second"}),
            )
            .unwrap();
        store
            .record_sent(Kind::Task, &id, 1, None, Some(7))
            .unwrap();
        let body = store.record(Kind::Task, &org, &id).unwrap().unwrap();
        assert_eq!(body["sync_revision"], json!(7));
        assert_eq!(body[HR_OP_ID], json!("second"));
    }

    #[test]
    fn a_stale_compliance_task_write_conflicts_without_overwriting() {
        use crate::hr_compliance::HrTask;
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let id = core
            .hr()
            .hr_save_task(HrTask {
                title: "Review policy".into(),
                category: "policy".into(),
                priority: "high".into(),
                status: "open".into(),
                ..HrTask::default()
            })
            .unwrap();
        core.sync().unwrap();

        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("compliance_tasks")
                .and_then(|rows| rows.get_mut(&id))
                .unwrap();
            row["status"] = json!("blocked");
            row["sync_revision"] = json!(99);
        }
        let mut task = core
            .hr()
            .hr_tasks()
            .unwrap()
            .into_iter()
            .find(|t| t.id == id)
            .unwrap();
        task.status = "completed".into();
        core.hr().hr_save_task(task).unwrap();
        core.sync().unwrap();

        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["compliance_tasks"][&id]["status"],
            json!("blocked")
        );
        assert_eq!(
            s.tables["compliance_tasks"][&id]["sync_revision"],
            json!(99)
        );
        drop(s);
        let row = core
            .hr()
            .hr_tasks()
            .unwrap()
            .into_iter()
            .find(|t| t.id == id)
            .unwrap();
        assert_eq!(row.sync.error.as_deref(), Some("sync_conflict"));
    }

    fn conflicted_task(fake: &Fake) -> (Core, String, String) {
        use crate::hr_compliance::HrTask;
        let core = core(fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let id = core
            .hr()
            .hr_save_task(HrTask {
                title: "Review policy".into(),
                category: "policy".into(),
                priority: "high".into(),
                status: "open".into(),
                ..HrTask::default()
            })
            .unwrap();
        core.sync().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("compliance_tasks")
                .and_then(|rows| rows.get_mut(&id))
                .unwrap();
            row["status"] = json!("blocked");
            row["sync_revision"] = json!(99);
        }
        let mut task = core
            .hr()
            .hr_tasks()
            .unwrap()
            .into_iter()
            .find(|t| t.id == id)
            .unwrap();
        task.status = "completed".into();
        core.hr().hr_save_task(task).unwrap();
        core.sync().unwrap();
        assert_eq!(
            core.hr().hr_tasks().unwrap()[0].sync.error.as_deref(),
            Some("sync_conflict")
        );
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        (core, org, id)
    }

    #[test]
    fn a_conflicted_hr_row_can_be_reapplied_over_the_read_server_revision() {
        let fake = Fake::default();
        let (core, org, id) = conflicted_task(&fake);
        let before = core.db().record(Kind::Task, &org, &id).unwrap().unwrap();
        let first_op = before[HR_OP_ID].as_str().unwrap().to_owned();
        assert!(before.get(SERVER_BODY).is_some());

        core.hr().hr_keep_local_row("task", &id).unwrap();
        let rebased = core.db().record(Kind::Task, &org, &id).unwrap().unwrap();
        assert_eq!(rebased["sync_revision"], json!(99));
        assert!(rebased.get(SERVER_BODY).is_none());
        assert_ne!(rebased[HR_OP_ID].as_str().unwrap(), first_op);

        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["compliance_tasks"][&id]["status"],
            json!("completed")
        );
        assert_eq!(
            s.tables["compliance_tasks"][&id]["sync_revision"],
            json!(100)
        );
        assert!(s.tables["compliance_tasks"][&id].get(SERVER_BODY).is_none());
        assert!(s.tables["compliance_tasks"][&id].get(HR_OP_ID).is_none());
        drop(s);
        let row = core
            .hr()
            .hr_tasks()
            .unwrap()
            .into_iter()
            .find(|t| t.id == id)
            .unwrap();
        assert_eq!(row.sync.error, None);
        assert!(!row.sync.pending);
    }

    #[test]
    fn a_conflicted_hr_row_can_be_replaced_with_the_read_server_row() {
        let fake = Fake::default();
        let (core, org, id) = conflicted_task(&fake);

        core.hr().hr_use_server_row("task", &id).unwrap();
        let stored = core.db().record(Kind::Task, &org, &id).unwrap().unwrap();
        assert_eq!(stored["status"], json!("blocked"));
        assert!(stored.get(SERVER_BODY).is_none());
        let row = core
            .hr()
            .hr_tasks()
            .unwrap()
            .into_iter()
            .find(|t| t.id == id)
            .unwrap();
        assert_eq!(row.status, "blocked");
        assert_eq!(row.sync.error, None);
        assert!(!row.sync.pending);
    }

    #[test]
    fn a_new_edit_after_an_hr_conflict_drops_hidden_server_evidence() {
        let fake = Fake::default();
        let (core, org, id) = conflicted_task(&fake);
        assert!(
            core.db()
                .record(Kind::Task, &org, &id)
                .unwrap()
                .unwrap()
                .get(SERVER_BODY)
                .is_some()
        );
        let mut task = core
            .hr()
            .hr_tasks()
            .unwrap()
            .into_iter()
            .find(|t| t.id == id)
            .unwrap();
        task.status = "in_progress".into();
        core.hr().hr_save_task(task).unwrap();
        let stored = core.db().record(Kind::Task, &org, &id).unwrap().unwrap();
        assert!(stored.get(SERVER_BODY).is_none());
    }

    #[test]
    fn a_conflicted_application_status_reapplies_through_its_status_rpc() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        core.sync().unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let id = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("candidate_applications".into())
            .or_default()
            .insert(
                id.clone(),
                json!({"id": id, "candidate_id": "c1", "job_posting_id": "p1",
                       "status": "submitted", "cover_letter": "Dear Maple",
                       "submitted_resume": "Ten years of bread", "applied_at": "2026-11-20T10:00:00Z",
                       "sync_revision": 10, "organization_id": org,
                       "hr_job_postings": {"organization_id": org, "title": "Baker"},
                       "candidate_profiles": {"name": "Ada", "email": "ada@example.ca",
                                              "headline": "Baker", "location": "Ottawa"}}),
            );
        core.sync().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("candidate_applications")
                .and_then(|rows| rows.get_mut(&id))
                .unwrap();
            row["status"] = json!("screening");
            row["sync_revision"] = json!(99);
        }
        core.hr()
            .hr_set_application_status(&id, "interview")
            .unwrap();
        core.sync().unwrap();
        assert_eq!(
            core.hr().hr_applications().unwrap()[0]
                .sync
                .error
                .as_deref(),
            Some("sync_conflict")
        );

        core.hr().hr_keep_local_row("application", &id).unwrap();
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["candidate_applications"][&id]["status"],
            json!("interview")
        );
        assert_eq!(
            s.tables["candidate_applications"][&id]["submitted_resume"],
            json!("Ten years of bread")
        );
        assert_eq!(
            s.tables["candidate_applications"][&id]["sync_revision"],
            json!(100)
        );
    }

    #[test]
    fn accepting_an_hr_server_delete_removes_the_conflicted_local_row() {
        use crate::hr_compliance::HrTask;
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let id = core
            .hr()
            .hr_save_task(HrTask {
                title: "Review policy".into(),
                category: "policy".into(),
                priority: "high".into(),
                status: "open".into(),
                ..HrTask::default()
            })
            .unwrap();
        core.sync().unwrap();
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("compliance_tasks")
            .and_then(|rows| rows.remove(&id));
        let mut task = core
            .hr()
            .hr_tasks()
            .unwrap()
            .into_iter()
            .find(|t| t.id == id)
            .unwrap();
        task.status = "completed".into();
        core.hr().hr_save_task(task).unwrap();
        core.sync().unwrap();
        assert_eq!(
            core.hr().hr_tasks().unwrap()[0].sync.error.as_deref(),
            Some("sync_conflict")
        );

        core.hr().hr_use_server_row("task", &id).unwrap();
        assert_eq!(core.hr().hr_tasks().unwrap().len(), 0);
    }

    #[test]
    fn hr_export_leaves_conflict_and_operation_evidence_on_the_device() {
        let fake = Fake::default();
        let (core, _, _) = conflicted_task(&fake);
        let export = core.hr().hr_export().unwrap();
        assert!(!export.contains(SERVER_BODY));
        assert!(!export.contains(HR_OP_ID));
    }

    #[test]
    fn a_stale_employee_write_conflicts_without_overwriting() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let id = core.hr().hr_save_person(person("Ada")).unwrap();
        core.sync().unwrap();

        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("employees")
                .and_then(|rows| rows.get_mut(&id))
                .unwrap();
            row["status"] = json!("on_leave");
            row["sync_revision"] = json!(99);
        }
        let mut employee = core
            .hr()
            .hr_people()
            .unwrap()
            .into_iter()
            .find(|p| p.id == id)
            .unwrap();
        employee.status = "terminated".into();
        core.hr().hr_save_person(employee).unwrap();
        core.sync().unwrap();

        let s = fake.0.lock().unwrap();
        assert_eq!(s.tables["employees"][&id]["status"], json!("on_leave"));
        assert_eq!(s.tables["employees"][&id]["sync_revision"], json!(99));
        drop(s);
        let row = core
            .hr()
            .hr_people()
            .unwrap()
            .into_iter()
            .find(|p| p.id == id)
            .unwrap();
        assert_eq!(row.sync.error.as_deref(), Some("sync_conflict"));
    }

    #[test]
    fn a_stale_schema_record_write_conflicts_without_overwriting() {
        use crate::hr_more::HrFieldValue;
        let v = |key: &str, value: &str| HrFieldValue {
            key: key.into(),
            value: value.into(),
        };
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let employee = core.hr().hr_save_person(person("Ada")).unwrap();
        core.sync().unwrap();
        let id = core
            .hr()
            .hr_save_record(
                "leave",
                "",
                Some(&employee),
                &[v("leave_type", "Parental"), v("start_date", "2026-12-01")],
            )
            .unwrap();
        core.sync().unwrap();

        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("hr_leaves")
                .and_then(|rows| rows.get_mut(&id))
                .unwrap();
            row["expected_return_date"] = json!("2027-01-01");
            row["sync_revision"] = json!(99);
        }
        core.hr()
            .hr_save_record(
                "leave",
                &id,
                Some(&employee),
                &[
                    v("leave_type", "Parental"),
                    v("start_date", "2026-12-01"),
                    v("ended_on", "2026-12-15"),
                ],
            )
            .unwrap();
        core.sync().unwrap();

        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["hr_leaves"][&id]["expected_return_date"],
            json!("2027-01-01")
        );
        assert!(s.tables["hr_leaves"][&id]["ended_on"].is_null());
        assert_eq!(s.tables["hr_leaves"][&id]["sync_revision"], json!(99));
        drop(s);
        let row = core
            .hr()
            .hr_records("leave", Some(&employee))
            .unwrap()
            .into_iter()
            .find(|r| r.id == id)
            .unwrap();
        assert_eq!(row.sync_error.as_deref(), Some("sync_conflict"));
    }

    #[test]
    fn any_member_writes_tasks_but_only_admins_write_policies() {
        use crate::hr_compliance::{HrPolicy, HrTask};
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        fake.0.lock().unwrap().role = "member".into();
        core.sync().unwrap();
        core.hr()
            .hr_save_task(HrTask {
                title: "Post the ESA poster".into(),
                category: "general".into(),
                priority: "medium".into(),
                status: "open".into(),
                ..HrTask::default()
            })
            .unwrap();
        assert!(matches!(
            core.hr().hr_save_policy(HrPolicy {
                name: "Leave".into(),
                status: "up_to_date".into(),
                ..HrPolicy::default()
            }),
            Err(CoreError::InvalidHr(c)) if c == "not_allowed"
        ));
    }

    #[test]
    fn notifications_are_read_and_marked_read() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let id = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("hr_workspace_notifications".into())
            .or_default()
            .insert(
                id.clone(),
                json!({"id": id, "organization_id": org, "user_id": USER,
                       "kind": "signing_completed", "title_en": "Signed", "title_fr": "Signé",
                       "read_at": null, "created_at": "2026-11-22T10:00:00Z"}),
            );
        core.sync().unwrap();
        let n = core.hr().hr_notifications().unwrap();
        assert_eq!(n.len(), 1);
        assert!(n[0].read_at.is_none());
        core.hr().hr_mark_notifications_read(Some(&id)).unwrap();
        assert!(core.hr().hr_notifications().unwrap()[0].read_at.is_some());
        // Marking read queues nothing.
        assert_eq!(core.sync().unwrap().pushed, 0);
    }

    #[test]
    fn the_advisor_asks_the_server_and_keeps_the_turn_for_offline_reading() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        assert_eq!(core.hr().hr_advisor_brain().unwrap(), "dutiva");
        let r = core
            .hr()
            .hr_advisor_send(None, "Notice for 8 years in Ontario?", "fr")
            .unwrap();
        assert_eq!(r.kind, "reply");
        assert_eq!(r.legal_basis, vec!["LNE art. 57"]);
        let thread = r.thread_id.unwrap();
        {
            let s = fake.0.lock().unwrap();
            assert_eq!(s.advisor_calls.len(), 1);
            // The words, the conversation and the organization: nothing else.
            let body = &s.advisor_calls[0];
            assert_eq!(body["organization_id"], json!(s.orgs[0].0));
            assert!(body.get("workspace").is_none());
        }
        let threads = core.hr().hr_advisor_threads().unwrap();
        assert_eq!(threads.len(), 1);
        assert!(!threads[0].local);
        // Reopened, the reply keeps what it showed when it came.
        let kept = core.hr().hr_advisor_messages(&thread, "fr").unwrap();
        assert_eq!(kept.len(), 2);
        assert_eq!(kept[1].legal_basis, vec!["LNE art. 57"]);
        assert_eq!(kept[1].jurisdiction.as_deref(), Some("Ontario"));
        assert!(!kept[1].cut_short);
        // Named on this device, then back to its first words.
        core.hr()
            .rename_hr_advisor_thread(&thread, "  Notice periods  ")
            .unwrap();
        assert_eq!(
            core.hr().hr_advisor_threads().unwrap()[0].title,
            "Notice periods"
        );
        assert!(matches!(
            core.hr().rename_hr_advisor_thread(&thread, &"x".repeat(81)),
            Err(CoreError::Rejected(c)) if c == "title_too_long"
        ));
        core.hr().rename_hr_advisor_thread(&thread, "").unwrap();
        assert_eq!(
            core.hr().hr_advisor_threads().unwrap()[0].title,
            "Notice for 8 years in Ontario?"
        );
        // Deleted on the server, then here.
        core.hr().forget_hr_advisor_thread(&thread).unwrap();
        assert_eq!(core.hr().hr_advisor_threads().unwrap().len(), 0);
        assert!(matches!(
            core.hr().forget_hr_advisor_thread(&thread),
            Err(CoreError::Rejected(c)) if c == "thread_not_found"
        ));
    }

    #[test]
    fn a_crisis_turn_reaches_no_model_and_is_not_sent() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let r = core
            .hr()
            .hr_advisor_send(None, "I want to die", "en")
            .unwrap();
        assert_eq!(r.kind, "crisis");
        assert!(r.reply.contains("9‑8‑8"));
        assert_eq!(fake.0.lock().unwrap().advisor_calls.len(), 0);
        assert_eq!(core.hr().hr_advisor_threads().unwrap().len(), 0);
        // The same on the device: no lines for a model.
        core.hr().set_hr_advisor_brain("device").unwrap();
        let turn = core
            .hr()
            .hr_advisor_local_turn(None, "je veux mourir", "fr")
            .unwrap();
        assert_eq!(turn.kind, "crisis");
        assert_eq!(turn.lines.len(), 0);
        assert!(turn.crisis_reply.unwrap().contains("9‑8‑8"));
    }

    #[test]
    fn a_device_conversation_stays_on_the_device() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        core.hr().set_hr_advisor_brain("device").unwrap();
        assert!(matches!(
            core.hr().hr_advisor_send(None, "Hello", "en"),
            Err(CoreError::Rejected(c)) if c == "use_device"
        ));
        let turn = core
            .hr()
            .hr_advisor_local_turn(None, "How do I document a warning?", "en")
            .unwrap();
        assert_eq!(turn.lines[0].role, "system");
        assert!(
            turn.lines[0]
                .content
                .contains("Never assume a jurisdiction")
        );
        let r = core
            .hr()
            .hr_advisor_local_answer(
                None,
                "How do I document a warning?",
                "<think>x</think>Write it down, dated.",
            )
            .unwrap();
        let id = r.thread_id.unwrap();
        assert!(id.starts_with(crate::hr_advisor::HR_LOCAL_PREFIX));
        assert_eq!(r.reply, "Write it down, dated.");
        let next = core
            .hr()
            .hr_advisor_local_turn(Some(&id), "And then?", "en")
            .unwrap();
        assert_eq!(next.lines.len(), 4);
        // A sync neither sends nor drops it.
        core.sync().unwrap();
        assert_eq!(fake.0.lock().unwrap().advisor_calls.len(), 0);
        assert!(core.hr().hr_advisor_threads().unwrap()[0].local);
        core.hr().forget_hr_advisor_thread(&id).unwrap();
        assert_eq!(core.hr().hr_advisor_threads().unwrap().len(), 0);
        // An own model needs one kept; a public http address is refused.
        assert!(
            matches!(core.hr().set_hr_advisor_brain("own"), Err(CoreError::Rejected(c)) if c == "no_own_model")
        );
        assert!(matches!(
            core.hr().set_hr_advisor_own_model("http://example.com", "m", None),
            Err(CoreError::Rejected(c)) if c == "not_private"
        ));
        core.hr()
            .set_hr_advisor_own_model("https://openrouter.ai/api/v1", "m", Some("k".into()))
            .unwrap();
        let own = core.hr().hr_advisor_own_model().unwrap().unwrap();
        assert!(own.cloud && own.has_key);
    }

    #[test]
    fn an_insert_only_duplicate_is_replayed_only_when_the_server_row_is_exact() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let vid = Uuid::new_v4().to_string();
        let body = json!({
            "id": vid,
            "document_id": Uuid::new_v4().to_string(),
            "version_number": 1,
            "content_json": {"blocks": []},
            "created_at": "2026-12-14T00:00:00.123456789Z"
        });
        let mut server_row = body.clone();
        server_row["organization_id"] = json!(org);
        // PostgREST returns the same instant rounded to PostgreSQL's
        // microsecond resolution and in its offset form, not the client's
        // original nanosecond text.
        server_row["created_at"] = json!("2026-12-14T00:00:00.123457+00:00");

        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("hr_document_versions".into())
            .or_default()
            .insert(vid.clone(), server_row);
        core.db()
            .put_record(Kind::DocVersion, &org, &vid, &body)
            .unwrap();
        core.sync().unwrap();
        let (_, state) = core
            .db()
            .records(Kind::DocVersion, &org)
            .unwrap()
            .into_iter()
            .find(|(v, _)| v["id"] == json!(vid))
            .unwrap();
        assert_eq!(state.error, None, "an exact duplicate is the lost response");

        let vid2 = Uuid::new_v4().to_string();
        let mut body2 = body.clone();
        body2["id"] = json!(vid2);
        let mut altered = body2.clone();
        altered["organization_id"] = json!(org);
        altered["document_id"] = json!(Uuid::new_v4().to_string());
        altered["content_json"] = json!({"blocks": [{"text": "different"}]});
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("hr_document_versions".into())
            .or_default()
            .insert(vid2.clone(), altered);
        core.db()
            .put_record(Kind::DocVersion, &org, &vid2, &body2)
            .unwrap();
        core.sync().unwrap();
        let (_, state) = core
            .db()
            .records(Kind::DocVersion, &org)
            .unwrap()
            .into_iter()
            .find(|(v, _)| v["id"] == json!(vid2))
            .unwrap();
        assert_eq!(
            state.error.as_deref(),
            Some("key_conflict"),
            "a different row with the same operation id is not a replay"
        );
    }

    #[test]
    fn a_stale_document_write_conflicts_without_overwriting() {
        use crate::hr_documents::{HrAnswer, HrNewDocument};
        let fake = Fake::default();
        let core = core(&fake);
        core.hr()
            .hr_create_organization("Maple Bakery", None)
            .unwrap();
        let ada = core.hr().hr_save_person(person("Ada Lovelace")).unwrap();
        let answers: Vec<HrAnswer> = crate::hr_documents::hr_document_questions("T06", "en")
            .unwrap()
            .into_iter()
            .filter(|q| q.required)
            .map(|q| HrAnswer {
                value: q
                    .options
                    .first()
                    .map_or_else(|| "2026-09-15".to_owned(), |o| o.value.clone()),
                id: q.id,
            })
            .collect();
        let id = core
            .hr()
            .hr_create_document(&HrNewDocument {
                tid: "T06".into(),
                answers,
                jurisdiction: "ON".into(),
                language: "en".into(),
                employee_id: Some(ada),
                case_id: None,
            })
            .unwrap();
        core.sync().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("hr_generated_documents")
                .and_then(|rows| rows.get_mut(&id))
                .unwrap();
            row["status"] = json!("approved");
            row["sync_revision"] = json!(99);
        }
        core.hr().hr_archive_document(&id).unwrap();
        core.sync().unwrap();

        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["hr_generated_documents"][&id]["status"],
            json!("approved")
        );
        assert_eq!(
            s.tables["hr_generated_documents"][&id]["sync_revision"],
            json!(99)
        );
        assert!(
            s.row_sync_ops
                .values()
                .all(|(facts, _)| !facts.contains("\"signature_status\""))
        );
        drop(s);
        assert_eq!(
            core.hr()
                .hr_document(&id, "en")
                .unwrap()
                .document
                .sync_error
                .as_deref(),
            Some("sync_conflict")
        );
    }

    #[test]
    #[allow(clippy::too_many_lines)] // A document's whole life, made to exported.
    fn a_document_is_made_offline_approved_and_sent_for_signature() {
        use crate::hr_documents::{HrAnswer, HrNewDocument, HrSigner};
        let fake = Fake::default();
        let core = core(&fake);
        core.hr()
            .hr_create_organization("Maple Bakery", None)
            .unwrap();
        let ada = core.hr().hr_save_person(person("Ada Lovelace")).unwrap();
        let answers: Vec<HrAnswer> = crate::hr_documents::hr_document_questions("T06", "en")
            .unwrap()
            .into_iter()
            .filter(|q| q.required)
            .map(|q| HrAnswer {
                value: q
                    .options
                    .first()
                    .map_or_else(|| "2026-09-15".to_owned(), |o| o.value.clone()),
                id: q.id,
            })
            .collect();
        let new = HrNewDocument {
            tid: "T06".into(),
            answers,
            jurisdiction: "ON".into(),
            language: "fr".into(),
            employee_id: Some(ada),
            case_id: None,
        };
        let id = core.hr().hr_create_document(&new).unwrap();
        let d = core.hr().hr_document(&id, "fr").unwrap();
        assert!(d.document.pending_sync);
        assert_ne!(d.blocks.len(), 0);
        let text: String = d
            .blocks
            .iter()
            .flat_map(|b| b.segments.iter().map(|s| s.text.clone()))
            .collect();
        assert!(text.contains("Maple Bakery"));
        // Not before it is on the server.
        assert!(matches!(
            core.hr().hr_send_for_signature(&id, &[], "fr"),
            Err(CoreError::InvalidHr(c)) if c == "pending_sync"
        ));
        assert_eq!(core.sync().unwrap().pushed, 4);
        {
            let s = fake.0.lock().unwrap();
            let v = s.tables["hr_document_versions"].values().next().unwrap();
            assert_eq!(v["document_id"], json!(id));
            assert!(v["content_json"]["blocks"].as_array().unwrap().len() > 3);
            assert_eq!(v["content_json"]["values"]["org"], json!("Maple Bakery"));
        }
        let signer = HrSigner {
            name: "Ada Lovelace".into(),
            email: "ada@maple.ca".into(),
            kind: "employee".into(),
            order: 1,
            status: String::new(),
            signed_at: None,
        };
        assert!(matches!(
            core.hr().hr_send_for_signature(&id, std::slice::from_ref(&signer), "fr"),
            Err(CoreError::InvalidHr(c)) if c == "bad_status"
        ));
        core.hr().hr_approve_document(&id).unwrap();
        core.sync().unwrap();
        core.hr()
            .hr_send_for_signature(&id, &[signer], "fr")
            .unwrap();
        let s = fake.0.lock().unwrap();
        let sig = s.tables["hr_document_signatures"].values().next().unwrap();
        assert_eq!(sig["content_hash"].as_str().unwrap().len(), 64);
        assert_eq!(s.tables["hr_document_recipients"].len(), 1);
        assert_eq!(
            s.tables["hr_generated_documents"][&id]["status"],
            json!("sent_for_signature")
        );
        assert_eq!(s.invites, 1);
        drop(s);
        assert_eq!(
            core.hr().hr_document(&id, "en").unwrap().document.status,
            "sent_for_signature"
        );
        assert!(matches!(
            core.hr().hr_archive_document(&id),
            Err(CoreError::InvalidHr(c)) if c == "bad_status"
        ));

        // Not signed yet: nothing to export.
        assert!(matches!(
            core.hr().hr_export_document_pdf(&id, "fr"),
            Err(CoreError::InvalidHr(c)) if c == "not_signed"
        ));
        // Any document exports as text, Word or PDF, and nothing is stored.
        let word = core.hr().hr_export_document(&id, "fr", "docx").unwrap();
        assert_eq!(
            std::path::Path::new(&word.name).extension().unwrap(),
            "docx"
        );
        assert_eq!(
            word.mime,
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        );
        let text = crate::doc_text::docx_text(&word.bytes).unwrap();
        assert!(text.contains(&core.hr().hr_document(&id, "fr").unwrap().document.title));
        assert!(text.contains("Exporté de Dutiva — Maple Bakery"));
        assert!(text.contains(&word.export_id));
        let pdf = core.hr().hr_export_document(&id, "en", "pdf").unwrap();
        assert!(String::from_utf8_lossy(&pdf.bytes).starts_with("%PDF-1.7"));
        assert!(matches!(
            core.hr().hr_export_document(&id, "en", "rtf"),
            Err(CoreError::InvalidHr(c)) if c == "bad_param"
        ));
        assert!(fake.0.lock().unwrap().uploads.is_empty());
        // Ada signs; the server records it and a sync brings it.
        {
            let mut s = fake.0.lock().unwrap();
            for r in s
                .tables
                .get_mut("hr_document_recipients")
                .unwrap()
                .values_mut()
            {
                r["status"] = json!("signed");
                r["signed_at"] = json!("2026-11-20T15:00:00Z");
                r["signed_name"] = json!("Ada Lovelace");
                r["signature_image"] = json!(
                    "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAAEUlEQVR4nGNgYGD4z8DAwAAABQQBAIrTKCcAAAAASUVORK5CYII="
                );
            }
            let doc = s
                .tables
                .get_mut("hr_generated_documents")
                .unwrap()
                .get_mut(&id)
                .unwrap();
            doc["status"] = json!("signed");
            doc["signature_status"] = json!("signed");
        }
        core.sync().unwrap();
        let file = core.hr().hr_export_document_pdf(&id, "fr").unwrap();
        assert!(file.name.starts_with("dutiva-"));
        assert_eq!(std::path::Path::new(&file.name).extension().unwrap(), "pdf");
        assert_eq!(file.mime, "application/pdf");
        let pdf = String::from_utf8_lossy(&file.bytes);
        assert!(pdf.starts_with("%PDF-1.7"));
        assert!(pdf.contains(&format!("(dutiva-export-id:{})", file.export_id)));
        assert!(pdf.contains("/Subtype /Image /Width 2 /Height 1"));
        {
            let s = fake.0.lock().unwrap();
            let org = &s.orgs[0].0;
            let path = format!("{org}/{id}/{}.pdf", file.export_id);
            assert_eq!(s.uploads.get(&path), Some(&file.bytes.len()));
            let row = s.tables["hr_document_exports"].values().next().unwrap();
            assert_eq!(row["export_event_id"], json!(file.export_id));
            assert_eq!(row["storage_path"], json!(path));
            assert_eq!(row["file_sha256"].as_str().unwrap().len(), 64);
            assert_eq!(
                s.tables["hr_generated_documents"][&id]["status"],
                json!("exported")
            );
            assert!(
                s.tables["hr_document_audit_events"]
                    .values()
                    .any(|e| e["event_type"] == "document_exported")
            );
        }
        assert_eq!(
            core.hr().hr_document(&id, "en").unwrap().document.status,
            "exported"
        );
        let stored = core.hr().hr_document_exports(&id).unwrap();
        assert_eq!(stored.len(), 1);
        let link = core
            .hr()
            .hr_stored_export_link(&stored[0].id, "fr")
            .unwrap();
        assert!(link.starts_with("https://files.example/hr-document-exports/"));
        let record = core.hr().hr_completion_record(&id, "fr").unwrap();
        assert!(record.name.ends_with("-completion.txt"));
        let text = String::from_utf8(record.bytes).unwrap();
        assert!(text.contains("Signataires :"));
        assert!(text.contains("1. Ada Lovelace <ada@maple.ca> — 2026-11-20T15:00:00Z"));
        // Three exports of the signed document, two of the draft before it.
        assert_eq!(fake.0.lock().unwrap().claims, 5);
        // The server's refusal is final.
        fake.0.lock().unwrap().refuse_claim = true;
        assert!(matches!(
            core.hr().hr_completion_record(&id, "fr"),
            Err(CoreError::InvalidHr(c)) if c == "export_limit"
        ));
    }

    /// The second signer's link, with the given turn and their status.
    fn signing_package(turn: i64, status: &str) -> Value {
        json!({
            "document": {
                "id": "d1", "ref": "DOC-2026-1122-090000",
                "title_en": "Offer letter", "title_fr": "Lettre d’offre",
                "language": "fr", "jurisdiction": "QC",
                "signature_status": "partially_signed", "current_version": 1,
                "content": {
                    "blocks": [{"type": "para", "text": {"en": "Welcome.", "fr": "Bienvenue."}}],
                    "values": {}
                }
            },
            "recipient": {"id": "r2", "name": "Grace Hopper", "email": "grace@example.ca",
                          "type": "employee", "order": 2, "status": status},
            "signature": {"envelope_id": "e1", "status": "sent", "content_hash": null},
            "turn_order": turn,
            "recipients": [
                {"order": 1, "name": "Ada Lovelace", "email": "ada@maple.ca", "status": "pending"},
                {"order": 2, "name": "Grace Hopper", "email": "grace@example.ca", "status": status}
            ]
        })
    }

    #[test]
    fn an_owner_deletes_their_organization_and_may_keep_it() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr()
            .hr_create_organization("Maple Bakery", None)
            .unwrap();
        let other = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .orgs
            .push((other.clone(), "Zinc Co".into()));
        core.hr().hr_door().unwrap();
        let maple = core
            .hr()
            .hr_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        core.hr().hr_save_person(person("Ada Lovelace")).unwrap();
        core.sync().unwrap();
        let refused = |r: Result<HrDoor>| match r {
            Err(CoreError::InvalidHr(c)) => c,
            other => panic!("{other:?}"),
        };

        // The name must be typed; the server's refusals come through.
        assert_eq!(
            refused(core.hr().hr_close_organization("Maple")),
            "wrong_name"
        );
        assert_eq!(refused(core.hr().hr_close_organization("  ")), "wrong_name");
        fake.0.lock().unwrap().refuse_close = Some("billing_active".into());
        assert_eq!(
            refused(core.hr().hr_close_organization("maple bakery")),
            "billing_active"
        );

        // Asked: Maple leaves the list and the device; Zinc is the one left.
        let door = core.hr().hr_close_organization(" maple bakery ").unwrap();
        let HrDoor::Member(left) = door else {
            panic!("{door:?}")
        };
        assert_eq!(left.len(), 1);
        assert_eq!(left[0].organization_id, other);
        assert_eq!(core.db().records(Kind::Person, &maple).unwrap().len(), 0);
        let closing = core.hr().hr_closing_organizations().unwrap();
        assert_eq!(closing.len(), 1);
        assert_eq!(closing[0].organization_id, maple);
        assert_eq!(closing[0].name, "Maple Bakery");
        assert_eq!(closing[0].purge_after, "2026-12-23T12:00:00+00:00");

        // Kept: back, and the one worked in.
        let door = core.hr().hr_keep_organization(&maple).unwrap();
        assert!(matches!(door, HrDoor::Member(ref all) if all.len() == 2));
        assert_eq!(
            core.hr()
                .hr_active_membership()
                .unwrap()
                .unwrap()
                .organization_id,
            maple
        );
        assert_eq!(core.hr().hr_closing_organizations().unwrap().len(), 0);
        assert!(matches!(
            core.hr().hr_keep_organization(&maple),
            Err(CoreError::InvalidHr(c)) if c == "not_requested"
        ));

        // Only an owner may ask.
        fake.0.lock().unwrap().role = "admin".into();
        core.hr().hr_door().unwrap();
        assert_eq!(
            refused(core.hr().hr_close_organization("Maple Bakery")),
            "not_allowed"
        );
    }

    #[test]
    fn the_calendar_holds_open_cases_and_tasks_by_due_day() {
        use crate::hr_compliance::HrTask;
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let case = |title: &str, status: &str, due: Option<&str>| HrCase {
            title: title.into(),
            case_type: "Accommodation".into(),
            jurisdiction: "Ontario".into(),
            status: status.into(),
            due_date: due.map(str::to_owned),
            ..HrCase::default()
        };
        core.hr()
            .hr_save_case(case("Chair", "open", Some("2026-12-10")))
            .unwrap();
        core.hr()
            .hr_save_case(case("Closed", "resolved", Some("2026-12-01")))
            .unwrap();
        core.hr()
            .hr_save_case(case("Undated", "open", None))
            .unwrap();
        let task = |title: &str, status: &str, due: &str| HrTask {
            title: title.into(),
            status: status.into(),
            priority: "medium".into(),
            category: "general".into(),
            due_date: Some(due.into()),
            ..HrTask::default()
        };
        core.hr()
            .hr_save_task(task("Review policy", "open", "2026-12-02"))
            .unwrap();
        core.hr()
            .hr_save_task(task("Done", "completed", "2026-12-03"))
            .unwrap();
        let got: Vec<(String, String, String)> = core
            .hr()
            .hr_deadlines()
            .unwrap()
            .into_iter()
            .map(|d| (d.date, d.kind, d.title))
            .collect();
        assert_eq!(
            got,
            [
                ("2026-12-02".into(), "task".into(), "Review policy".into()),
                ("2026-12-10".into(), "case".into(), "Chair".into()),
            ]
        );
    }

    #[test]
    fn a_member_leaves_but_the_last_owner_stays() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr()
            .hr_create_organization("Maple Bakery", None)
            .unwrap();
        let maple = core
            .hr()
            .hr_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        core.hr().hr_save_person(person("Ada Lovelace")).unwrap();
        assert!(matches!(
            core.hr().hr_leave_organization(),
            Err(CoreError::InvalidHr(c)) if c == "last_owner"
        ));
        fake.0.lock().unwrap().role = "member".into();
        core.hr().hr_door().unwrap();
        assert_eq!(
            core.hr().hr_leave_organization().unwrap(),
            HrDoor::NeedsOrganization
        );
        assert_eq!(core.db().records(Kind::Person, &maple).unwrap().len(), 0);
        assert!(core.hr().hr_active_membership().unwrap().is_none());
    }

    #[test]
    fn only_staff_change_where_the_advisor_runs() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let route = "44444444-4444-4444-8444-444444444444";
        fake.0.lock().unwrap().tables.insert(
            "ai_model_routes".into(),
            BTreeMap::from([(
                route.to_owned(),
                json!({"id": route, "route_key": "advisor_chat", "operation": "chat",
                       "model_name": "gpt-4.1-mini", "priority": 1, "status": "active",
                       "provider_id": null, "config": {"timeout_ms": 30000}}),
            )]),
        );
        let refused = |r: Result<()>| match r {
            Err(CoreError::InvalidHr(c)) => c,
            other => panic!("{other:?}"),
        };
        // An owner of an organization is not staff: nothing to see or change.
        assert!(!core.hr().hr_is_staff().unwrap());
        assert!(
            matches!(core.hr().hr_model_routes(), Err(CoreError::InvalidHr(c)) if c == "not_allowed")
        );
        assert_eq!(
            refused(core.hr().hr_set_model_provider_active(route, false)),
            "not_allowed"
        );

        fake.0.lock().unwrap().staff = true;
        let accepts = vec!["image".to_owned()];
        assert!(matches!(
            core.hr().hr_register_model_provider("Office", "http://10.0.0.4:11434/v1", None, &accepts),
            Err(CoreError::InvalidHr(c)) if c == "bad_address"
        ));
        let id = core
            .hr()
            .hr_register_model_provider(
                " Office Ollama ",
                "https://llm.maple.ca/v1/",
                Some("LOCAL_LLM_KEY"),
                &accepts,
            )
            .unwrap();
        let providers = core.hr().hr_model_providers().unwrap();
        assert_eq!(providers.len(), 1);
        let p = &providers[0];
        assert_eq!(
            (
                p.id.as_str(),
                p.name.as_str(),
                p.base_url.as_deref(),
                p.secret_name.as_deref()
            ),
            (
                id.as_str(),
                "Office Ollama",
                Some("https://llm.maple.ca/v1"),
                Some("LOCAL_LLM_KEY")
            )
        );
        assert_eq!(p.modalities, ["text", "image"]);

        // Pointing the Advisor at it keeps the route's time limit.
        core.hr()
            .hr_assign_model_route(route, &id, " llama3.1:8b ", &[])
            .unwrap();
        let r = &core.hr().hr_model_routes().unwrap()[0];
        assert_eq!(
            (
                r.provider_id.as_deref(),
                r.model_name.as_str(),
                r.modalities.clone()
            ),
            (Some(id.as_str()), "llama3.1:8b", vec!["text".to_owned()])
        );
        assert_eq!(
            fake.0.lock().unwrap().tables["ai_model_routes"][route]["config"]["timeout_ms"],
            json!(30000)
        );
        assert_eq!(
            refused(
                core.hr()
                    .hr_assign_model_route(route, &Uuid::new_v4().to_string(), "x", &[])
            ),
            "not_found"
        );
        core.hr().hr_set_model_provider_active(&id, false).unwrap();
        assert!(!core.hr().hr_model_providers().unwrap()[0].active);
    }

    #[test]
    fn files_go_with_an_advisor_message_and_only_their_names_are_kept() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let png = [0x89, b'P', b'N', b'G', 13, 10, 26, 10, 1, 2];
        let refused = |r: Result<crate::hr_attach::HrAttachment>| match r {
            Err(CoreError::InvalidHr(c)) => c,
            other => panic!("{other:?}"),
        };
        core.hr()
            .hr_advisor_attach("policy.txt", b"Leave: two weeks.")
            .unwrap();
        core.hr().hr_advisor_attach("photo.png", &png).unwrap();
        let extra = core.hr().hr_advisor_attach("a.md", b"a").unwrap();
        core.hr().hr_advisor_attach("b.md", b"b").unwrap();
        assert_eq!(
            refused(core.hr().hr_advisor_attach("c.md", b"c")),
            "too_many_files"
        );
        core.hr().hr_advisor_detach(&extra.id);
        let last = core.hr().hr_advisor_attachments().pop().unwrap();
        core.hr().hr_advisor_detach(&last.id);
        assert_eq!(core.hr().hr_advisor_attachments().len(), 2);

        // Files alone are a message.
        let r = core.hr().hr_advisor_send(None, " ", "en").unwrap();
        {
            let s = fake.0.lock().unwrap();
            let body = s.advisor_calls.last().unwrap();
            assert_eq!(body["message"], json!(""));
            let files = body["attachments"].as_array().unwrap();
            assert_eq!(
                files[0],
                json!({"kind": "document", "name": "policy.txt", "text": "Leave: two weeks."})
            );
            assert!(
                files[1]["data_url"]
                    .as_str()
                    .unwrap()
                    .starts_with("data:image/png;base64,")
            );
        }
        assert_eq!(core.hr().hr_advisor_attachments(), []);
        let kept = core
            .hr()
            .hr_advisor_messages(&r.thread_id.unwrap(), "en")
            .unwrap();
        assert_eq!(
            kept[0].content,
            "[Attached document: policy.txt]
[Attached image: photo.png]"
        );
        assert!(matches!(
            core.hr().hr_advisor_send(None, " ", "en"),
            Err(CoreError::Rejected(c)) if c == "empty_message"
        ));

        // On this device a document is read inline; an image is Dutiva's.
        core.hr().set_hr_advisor_brain("device").unwrap();
        core.hr()
            .hr_advisor_attach("policy.txt", b"Leave: two weeks.")
            .unwrap();
        let turn = core
            .hr()
            .hr_advisor_local_turn(None, "Summarize", "en")
            .unwrap();
        assert_eq!(
            turn.lines.last().unwrap().content,
            "Summarize

Attached document \"policy.txt\":
---
Leave: two weeks.
---"
        );
        core.hr().hr_advisor_attach("photo.png", &png).unwrap();
        assert!(matches!(
            core.hr().hr_advisor_local_turn(None, "What is this?", "en"),
            Err(CoreError::InvalidHr(c)) if c == "image_dutiva_only"
        ));
        // A crisis turn sends nothing, the files included.
        let turn = core
            .hr()
            .hr_advisor_local_turn(None, "I want to die", "en")
            .unwrap();
        assert_eq!(turn.kind, "crisis");
        assert_eq!(core.hr().hr_advisor_attachments(), []);
    }

    #[test]
    // One member's whole run of proposals, read best in order.
    #[allow(clippy::too_many_lines)]
    fn the_advisors_proposed_actions_run_only_as_the_core_allows() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = core
            .hr()
            .hr_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("hr_generated_documents".into())
            .or_default()
            .insert(
                "22222222-2222-4222-8222-222222222222".into(),
                json!({"id":"22222222-2222-4222-8222-222222222222","organization_id":org,"ref":"DOC-1","title_en":"Offer","title_fr":"Offre","status":"draft","signature_status":"not_sent","current_version":1}),
            );
        let propose = |allowed: bool, crisis: bool| {
            fake.0.lock().unwrap().advisor_extra = Some(json!({
                "route": {"responseMode": "hr", "actionsAllowed": allowed},
                "isCrisis": crisis,
                "proposedActions": [
                    {"toolId": "tasks.create",
                     "summary": {"en": "Add a task: renew the first-aid kit", "fr": "Ajouter une tâche : renouveler la trousse"},
                     "params": {"title": "Renew the first-aid kit", "dueDate": "2026-12-01"}},
                    // Not HR's: the native app has no CRM, so it is never shown.
                    {"toolId": "crm.add_contact", "summary": "Add Ada", "params": {"name": "Ada"}},
                    {"toolId": "documents.approve", "summary": "Approve the offer", "params": {"title": "Offer"}}
                ]
            }));
        };
        propose(true, false);
        let r = core
            .hr()
            .hr_advisor_send(None, "Add a task to renew the kit", "fr")
            .unwrap();
        let tools: Vec<_> = r.actions.iter().map(|a| a.tool.as_str()).collect();
        assert_eq!(tools, ["tasks.create", "documents.approve"]);
        assert_eq!(
            r.actions[0].summary,
            "Ajouter une tâche : renouveler la trousse"
        );
        assert!(r.actions[0].writes && r.actions[0].allowed);
        // Withheld by the route, or on a crisis turn: none.
        propose(false, false);
        assert_eq!(
            core.hr()
                .hr_advisor_send(None, "Add a task", "en")
                .unwrap()
                .actions,
            []
        );
        propose(true, true);
        assert_eq!(
            core.hr()
                .hr_advisor_send(None, "Add a task", "en")
                .unwrap()
                .actions,
            []
        );

        // Confirmed: the same write the Tasks screen makes, queued.
        let created = core
            .hr()
            .hr_run_action("tasks.create", &r.actions[0].params, "en", "2026-11-23")
            .unwrap();
        assert_eq!(created.status, "done");
        core.sync().unwrap();
        let task = core
            .hr()
            .hr_tasks()
            .unwrap()
            .into_iter()
            .find(|t| Some(&t.id) == created.entity_id.as_ref())
            .unwrap();
        assert_eq!(task.due_date.as_deref(), Some("2026-12-01"));
        assert_eq!(task.priority, "medium");
        let finish =
            advisor_wire_params(&fake, "tasks.complete", json!({"title": "first-aid kit"}));
        assert_eq!(
            core.hr()
                .hr_run_action("tasks.complete", &finish, "en", "2026-11-23")
                .unwrap()
                .status,
            "done"
        );
        assert!(matches!(
            core.hr()
                .hr_run_action("tasks.complete", &finish, "en", "2026-11-23"),
            Err(CoreError::Rejected(c)) if c == "replayed"
        ));
        core.sync().unwrap();
        let open = core
            .hr()
            .hr_run_action("tasks.list", "{}", "en", "2026-11-23")
            .unwrap();
        assert_eq!(open.status, "none");
        let finished = core
            .hr()
            .hr_run_action("tasks.list", r#"{"status":"done"}"#, "en", "2026-11-23")
            .unwrap();
        assert_eq!(
            (finished.count, finished.items[0].title.as_str()),
            (1, "Renew the first-aid kit")
        );

        // The message log records; marking one sent stamps the member's day.
        let log_params = advisor_wire_params(
            &fake,
            "communications.log",
            json!({"title": "Holiday hours", "audience": "All staff"}),
        );
        let logged = core
            .hr()
            .hr_run_action("communications.log", &log_params, "en", "2026-11-23")
            .unwrap();
        assert_eq!(logged.items[0].detail.as_deref(), Some("draft"));
        core.hr()
            .hr_run_action(
                "communications.mark_sent",
                &advisor_wire_params(
                    &fake,
                    "communications.mark_sent",
                    json!({"title": "holiday"}),
                ),
                "en",
                "2026-11-23",
            )
            .unwrap();
        core.sync().unwrap();
        let rec = &core.hr().hr_records("communication", None).unwrap()[0];
        let value = |k: &str| {
            rec.values
                .iter()
                .find(|v| v.key == k)
                .map(|v| v.value.as_str())
        };
        assert_eq!(
            (value("status"), value("sent_on"), value("channel")),
            (Some("sent"), Some("2026-11-23"), Some("other"))
        );

        // Nothing by that name, a field it does not take, a tool it lacks.
        let refused = |tool: &str, params: &str| match core.hr().hr_run_action(
            tool,
            params,
            "en",
            "2026-11-23",
        ) {
            Err(CoreError::InvalidHr(c)) => c,
            other => panic!("{other:?}"),
        };
        assert_eq!(
            refused("documents.approve", r#"{"title":"Offer"}"#),
            "server_proposal_required"
        );
        assert_eq!(
            refused("tasks.create", r#"{"title":"x","owner":"me"}"#),
            "bad_param"
        );
        assert_eq!(
            refused("crm.add_contact", r#"{"name":"Ada"}"#),
            "unknown_tool"
        );
        assert_eq!(
            refused(
                "documents.send_for_signature",
                r#"{"title":"Offer","email":"ada"}"#
            ),
            "server_proposal_required"
        );

        // A member may use an assistant task proposal, but not documents or
        // the message log: the server withholds those proposal identities,
        // the card says so, and a direct local bypass has no server proposal
        // to execute.
        fake.0.lock().unwrap().role = "member".into();
        core.sync().unwrap();
        propose(true, false);
        let r = core
            .hr()
            .hr_advisor_send(None, "Approve the offer", "en")
            .unwrap();
        assert_eq!(r.actions.len(), 1);
        assert_eq!(r.actions[0].tool, "tasks.create");
        assert!(r.actions[0].allowed);
        assert!(r.actions[0].params.contains("__serverProposalId"));
        assert_eq!(
            refused("documents.approve", r#"{"title":"Offer"}"#),
            "server_proposal_required"
        );
        assert_eq!(
            refused("communications.log", r#"{"title":"x"}"#),
            "server_proposal_required"
        );
        assert_eq!(
            core.hr()
                .hr_run_action("tasks.list", r#"{"status":"all"}"#, "en", "2026-11-23")
                .unwrap()
                .count,
            1
        );
    }

    #[test]
    fn a_counterparty_signs_from_the_link_without_an_account() {
        let fake = Fake::default();
        // Never signed in: the link is the only key.
        let core = Core::with_store(
            Store::open_in_memory(&[7; 32]).unwrap(),
            Box::new(fake.clone()),
        );
        let token = "6f1c1f9e-3b55-4d8a-9a52-0c7d1f0d4a99";
        fake.0.lock().unwrap().signing = Some(signing_package(1, "pending"));
        let p = core.hr().hr_signing_package(token).unwrap();
        assert_eq!(p.title, "Lettre d’offre");
        assert_eq!(p.language, "fr");
        assert_eq!(p.blocks.len(), 1);
        assert!(!p.can_sign);
        assert_eq!(p.waiting_name.as_deref(), Some("Ada Lovelace"));
        assert!(!p.document_signed);
        // Their turn arrives.
        fake.0.lock().unwrap().signing = Some(signing_package(2, "viewed"));
        let p = core.hr().hr_signing_package(token).unwrap();
        assert!(p.can_sign);
        assert_eq!(p.waiting_name, None);
        core.hr().hr_signing_viewed(token).unwrap();
        let png = b"\x89PNG\r\n\x1a\nIHDR";
        assert!(matches!(
            core.hr().hr_sign_by_token(token, "  ", png),
            Err(CoreError::InvalidHr(c)) if c == "blank_name"
        ));
        assert!(matches!(
            core.hr().hr_sign_by_token(token, "Grace Hopper", b"GIF89a"),
            Err(CoreError::InvalidHr(c)) if c == "no_signature"
        ));
        assert!(
            core.hr()
                .hr_sign_by_token(token, " Grace Hopper ", png)
                .unwrap()
        );
        {
            let s = fake.0.lock().unwrap();
            let (name, args) = s.public_calls.last().unwrap();
            assert_eq!(name, "apply_hr_document_signature_by_token");
            assert_eq!(args["p_signed_name"], json!("Grace Hopper"));
            assert_eq!(
                args["p_consent_version"],
                json!(crate::hr_sign::CONSENT_VERSION)
            );
            assert!(
                args["p_signature_image"]
                    .as_str()
                    .unwrap()
                    .starts_with("data:image/png;base64,iVBORw0KGgpJSERS")
            );
        }
        // Signed: their part shows done and the page offers nothing more.
        fake.0.lock().unwrap().signing = Some(signing_package(3, "signed"));
        assert!(!core.hr().hr_signing_package(token).unwrap().can_sign);
        core.hr().hr_decline_by_token(token).unwrap();
        // The server's refusals, in the page's words.
        fake.0.lock().unwrap().refuse_link = Some("Signing link has expired".into());
        assert!(matches!(
            core.hr().hr_signing_package(token),
            Err(CoreError::InvalidHr(c)) if c == "bad_link"
        ));
        fake.0.lock().unwrap().refuse_link =
            Some("Too many signing requests. Please try again shortly.".into());
        assert!(matches!(
            core.hr().hr_sign_by_token(token, "Grace Hopper", png),
            Err(CoreError::InvalidHr(c)) if c == "sign_limit"
        ));
        // A malformed link is never sent.
        let before = fake.0.lock().unwrap().public_calls.len();
        assert!(matches!(
            core.hr().hr_signing_package("../etc"),
            Err(CoreError::InvalidHr(c)) if c == "bad_link"
        ));
        assert_eq!(fake.0.lock().unwrap().public_calls.len(), before);
        // No session was made or kept.
        assert_eq!(core.hr().signed_in_user_id(), None);
    }

    #[test]
    fn the_device_guard_stops_a_burst_of_exports() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        for i in 0..12 {
            core.db()
                .put_quiet(
                    Kind::ExportTrail,
                    &org,
                    &format!("e{i}"),
                    &json!({"id": format!("e{i}"), "at": crate::api::now_rfc3339()}),
                )
                .unwrap();
        }
        assert!(matches!(
            core.hr().claim_export_for_test(&org),
            Err(CoreError::InvalidHr(c)) if c == "export_limit"
        ));
        // The server was never asked.
        assert_eq!(fake.0.lock().unwrap().claims, 0);
    }

    #[test]
    fn a_failed_send_takes_back_the_envelope() {
        use crate::hr_documents::{HrNewDocument, HrSigner};
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let new = HrNewDocument {
            tid: "T30".into(),
            answers: crate::hr_documents::hr_document_questions("T30", "en")
                .unwrap()
                .into_iter()
                .filter(|q| q.required)
                .map(|q| crate::hr_documents::HrAnswer {
                    id: q.id,
                    value: "x".into(),
                })
                .collect(),
            jurisdiction: "ON".into(),
            language: "en".into(),
            employee_id: None,
            case_id: None,
        };
        let id = core.hr().hr_create_document(&new).unwrap();
        core.hr().hr_approve_document(&id).unwrap();
        core.sync().unwrap();
        fake.0.lock().unwrap().refuse_table = Some("hr_document_recipients".into());
        let signer = HrSigner {
            name: "Grace".into(),
            email: "grace@maple.ca".into(),
            kind: "external".into(),
            order: 1,
            status: String::new(),
            signed_at: None,
        };
        assert!(
            core.hr()
                .hr_send_for_signature(&id, &[signer], "en")
                .is_err()
        );
        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables
                .get("hr_document_signatures")
                .map_or(0, BTreeMap::len),
            0
        );
        assert_eq!(
            s.tables["hr_generated_documents"][&id]["status"],
            json!("approved")
        );
        assert_eq!(s.invites, 0);
    }

    #[test]
    fn a_resent_note_that_already_arrived_counts_as_sent() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let case = core
            .hr()
            .hr_save_case(HrCase {
                title: "Leave".into(),
                case_type: "Accommodation".into(),
                jurisdiction: "Ontario".into(),
                status: "open".into(),
                ..HrCase::default()
            })
            .unwrap();
        let note = core.hr().hr_add_case_note(&case, "Met today.").unwrap();
        // The note reached the server, but its answer was lost.
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let mut arrived = core
            .db()
            .record(Kind::CaseNote, &org, &note)
            .unwrap()
            .unwrap();
        arrived["organization_id"] = json!(org);
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("hr_case_notes".into())
            .or_default()
            .insert(note.clone(), arrived);
        core.sync().unwrap();
        let n = core.hr().hr_case_notes(&case).unwrap();
        assert_eq!(n.len(), 1);
        assert_eq!(n[0].sync.error, None);
    }

    #[test]
    fn a_workflow_runs_on_the_device_and_the_law_feed_syncs() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let run = core
            .hr()
            .hr_flow_start("statutory-notice-ontario", "en")
            .unwrap();
        assert_eq!(run.step.kind, "choice");
        assert!(!run.can_back);
        // Choose to type the months, then type them.
        let typed = run
            .step
            .options
            .iter()
            .find(|o| o.id == "months")
            .unwrap()
            .id
            .clone();
        let run = core
            .hr()
            .hr_flow_answer(&run.id, Some(typed), "en")
            .unwrap();
        assert_eq!(run.step.kind, "input");
        assert!(matches!(
            core.hr().hr_flow_answer(&run.id, Some("6.5".into()), "en"),
            Err(CoreError::InvalidHr(c)) if c == "bad_answer"
        ));
        let run = core
            .hr()
            .hr_flow_answer(&run.id, Some("72".into()), "en")
            .unwrap();
        assert!(run.complete);
        assert_eq!(run.step.id, "floor_6");
        assert_eq!(run.progress, 100);
        assert_eq!(
            run.answered[1]
                .answer
                .as_deref()
                .map(|a| a.starts_with("72")),
            Some(true)
        );
        let back = core.hr().hr_flow_back(&run.id, "fr").unwrap();
        assert_eq!(back.step.kind, "input");
        assert_eq!(core.hr().hr_flow_runs("en").unwrap().len(), 1);

        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let _ = org;
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("law_updates".into())
            .or_default()
            .insert(
                "l1".into(),
                json!({"id": "dddddddd-0000-4000-8000-0000000000a1", "jurisdiction": "Ontario",
                       "law_name": "ESA", "url": "https://x",
                       "ai_analysis_fr": "Changement", "review_status": "machine_curated",
                       "detected_at": "2026-11-20T00:00:00Z"}),
            );
        core.sync().unwrap();
        let laws = core.hr().hr_law_updates("fr").unwrap();
        assert_eq!(laws.len(), 1);
        assert_eq!(laws[0].summary.as_deref(), Some("Changement"));
        assert!(laws[0].machine);
        // A run never leaves the device.
        let s = fake.0.lock().unwrap();
        assert!(s.tables.keys().all(|t| !t.is_empty()));
    }

    #[test]
    fn a_candidates_assessments_are_read_by_admins_only_and_never_written() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        core.sync().unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let other = Uuid::new_v4().to_string();
        {
            let mut s = fake.0.lock().unwrap();
            let rows = s.tables.entry("hr_authenticity_scores".into()).or_default();
            for (id, cand, o) in [("a1", "c1", &org), ("a2", "c9", &other)] {
                rows.insert(
                    id.into(),
                    json!({"id": if id == "a1" { "eeeeeeee-0000-4000-8000-0000000000a1" } else { "eeeeeeee-0000-4000-8000-0000000000a2" }, "candidate_id": cand, "qualification": "high",
                           "evidence": "medium", "capability": "high", "reasoning": "low",
                           "motivation": "insufficient", "overall": "medium",
                           "explanations": [{"score": "reasoning", "why": "Thin answers"}],
                           "last_updated": "2026-11-20T10:00:00Z",
                           "organization_id": o, "hr_candidates": {"organization_id": o}}),
                );
            }
            s.tables
                .entry("hr_work_samples".into())
                .or_default()
                .insert(
                    "w1".into(),
                    json!({"id": "eeeeeeee-0000-4000-8000-0000000000b1", "candidate_id": "c1", "assessment_type": "sales",
                       "scenario": "Pitch", "submission": "Deck", "ai_allowed": false,
                       "ai_detected": true, "status": "completed", "evaluation": null,
                       "assigned_date": "2026-11-01T00:00:00Z", "organization_id": org}),
                );
        }
        core.sync().unwrap();
        let reads = fake.0.lock().unwrap().reads.clone();
        let asked = reads
            .iter()
            .find(|p| p.starts_with("/rest/v1/hr_authenticity_scores"))
            .unwrap();
        assert!(asked.contains("hr_candidates!inner(organization_id)"));
        assert!(asked.contains(&format!("hr_candidates.organization_id=eq.{org}")));
        let a = core.hr().hr_candidate_assessment("c1").unwrap();
        let scores = a.scores.unwrap();
        assert_eq!(
            (scores.reasoning.as_str(), scores.overall.as_str()),
            ("low", "medium")
        );
        assert_eq!(scores.explanations[1].value, "Thin answers");
        let w = a.work_sample.unwrap();
        assert!(w.ai_detected && !w.ai_allowed);
        assert_eq!(w.evaluation.len(), 0);
        assert!(a.screening.is_none() && a.interview.is_none());
        // Another organization's candidate never arrives.
        assert!(
            core.hr()
                .hr_candidate_assessment("c9")
                .unwrap()
                .scores
                .is_none()
        );
        // Nothing was drafted: a sync sends nothing back.
        assert_eq!(core.sync().unwrap().pushed, 0);

        // A manager neither asks for them nor sees the device's copy.
        fake.0.lock().unwrap().role = "manager".into();
        fake.0.lock().unwrap().reads.clear();
        core.sync().unwrap();
        let reads = fake.0.lock().unwrap().reads.clone();
        assert!(!reads.iter().any(|p| p.contains("hr_authenticity_scores")));
        assert!(
            core.hr()
                .hr_candidate_assessment("c1")
                .unwrap()
                .scores
                .is_none()
        );
        let org_id = fake.0.lock().unwrap().orgs[0].0.clone();
        assert_eq!(
            core.db()
                .records(Kind::Authenticity, &org_id)
                .unwrap()
                .len(),
            0
        );
    }

    #[test]
    fn applications_arrive_through_their_posting_and_only_their_status_moves() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        core.sync().unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let other = Uuid::new_v4().to_string();
        let (a1, a2, a3) = (
            Uuid::new_v4().to_string(),
            Uuid::new_v4().to_string(),
            Uuid::new_v4().to_string(),
        );
        {
            let mut s = fake.0.lock().unwrap();
            let rows = s.tables.entry("candidate_applications".into()).or_default();
            for (id, status, at, o) in [
                (&a1, "submitted", "2026-11-20T10:00:00Z", &org),
                (&a2, "withdrawn", "2026-11-21T10:00:00Z", &org),
                (&a3, "submitted", "2026-11-22T10:00:00Z", &other),
            ] {
                rows.insert(
                    id.clone(),
                    json!({"id": id, "candidate_id": "c1", "job_posting_id": "p1",
                           "status": status, "cover_letter": "Dear Maple",
                           "submitted_resume": "Ten years of bread", "ai_match_score": 82,
                           "ai_suggestions": ["Name the ovens"], "applied_at": at,
                           "sync_revision": 10,
                           "organization_id": o,
                           "hr_job_postings": {"organization_id": o, "title": "Baker"},
                           "candidate_profiles": {"name": "Ada", "email": "ada@example.ca",
                                                  "headline": "Baker", "location": "Ottawa"}}),
                );
            }
        }
        core.sync().unwrap();
        let reads = fake.0.lock().unwrap().reads.clone();
        let asked = reads
            .iter()
            .find(|p| p.starts_with("/rest/v1/candidate_applications"))
            .unwrap();
        assert!(asked.contains("hr_job_postings!inner(organization_id,title)"));
        assert!(asked.contains(&format!("hr_job_postings.organization_id=eq.{org}")));
        // Newest first; another organization's never arrives.
        let apps = core.hr().hr_applications().unwrap();
        assert_eq!(
            apps.iter().map(|a| a.id.as_str()).collect::<Vec<_>>(),
            [a2.as_str(), a1.as_str()]
        );
        assert_eq!(apps[1].posting_title.as_deref(), Some("Baker"));
        assert_eq!(apps[1].match_score, Some(82));

        // The employer never withdraws, and never moves a withdrawn one.
        assert!(matches!(
            core.hr().hr_set_application_status(&a1, "withdrawn"),
            Err(CoreError::InvalidHr(c)) if c == "bad_status"
        ));
        assert!(matches!(
            core.hr().hr_set_application_status(&a2, "interview"),
            Err(CoreError::InvalidHr(c)) if c == "application_withdrawn"
        ));
        assert!(matches!(
            core.hr().hr_set_application_status(&a3, "interview"),
            Err(CoreError::InvalidHr(c)) if c == "not_found"
        ));
        // Offline: drafted here, shown at once, pending.
        core.hr()
            .hr_set_application_status(&a1, "interview")
            .unwrap();
        let moved = core
            .hr()
            .hr_applications()
            .unwrap()
            .into_iter()
            .find(|a| a.id == a1)
            .unwrap();
        assert_eq!(moved.status, "interview");
        assert!(moved.sync.pending);
        // The sync patches the status alone; the résumé stays the candidate's.
        assert_eq!(core.sync().unwrap().pushed, 1);
        let s = fake.0.lock().unwrap();
        let row = &s.tables["candidate_applications"][&a1];
        assert_eq!(row["status"], json!("interview"));
        assert_eq!(row["submitted_resume"], json!("Ten years of bread"));
        drop(s);
        assert!(!core.hr().hr_applications().unwrap()[1].sync.pending);

        // A reader sees the inbox but cannot move anyone.
        fake.0.lock().unwrap().role = "viewer".into();
        core.sync().unwrap();
        assert!(matches!(
            core.hr().hr_set_application_status(&a1, "hired"),
            Err(CoreError::InvalidHr(c)) if c == "not_allowed"
        ));
    }

    #[test]
    fn an_application_status_receipt_replays_after_a_lost_response() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let application = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("candidate_applications".into())
            .or_default()
            .insert(
                application.clone(),
                json!({"id": application, "candidate_id": "c1", "job_posting_id": "p1",
                       "status": "submitted", "submitted_resume": "Ten years",
                       "applied_at": "2026-11-20T10:00:00Z", "sync_revision": 10,
                       "organization_id": org,
                       "hr_job_postings": {"organization_id": org, "title": "Baker"},
                       "candidate_profiles": {"name": "Ada"}}),
            );
        core.sync().unwrap();
        core.hr()
            .hr_set_application_status(&application, "interview")
            .unwrap();

        fake.0.lock().unwrap().drop_status_sync_response = true;
        assert!(matches!(core.sync(), Err(CoreError::Offline)));
        assert_eq!(
            fake.0.lock().unwrap().tables["candidate_applications"][&application]["status"],
            json!("interview")
        );
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let row = &s.tables["candidate_applications"][&application];
        assert_eq!(row["sync_revision"], json!(11));
        assert_eq!(s.status_sync_ops.len(), 1);
        drop(s);
        let stored = core
            .db()
            .record(Kind::Application, &org, &application)
            .unwrap()
            .unwrap();
        assert_eq!(stored["sync_revision"], json!(11));
        assert!(!core.hr().hr_applications().unwrap()[0].sync.pending);
    }

    #[test]
    fn a_legacy_application_cache_keeps_one_exact_retry_identity() {
        let fake = Fake::default();
        fake.0.lock().unwrap().omit_app_revision = true;
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let application = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("candidate_applications".into())
            .or_default()
            .insert(
                application.clone(),
                json!({"id": application, "candidate_id": "c1", "job_posting_id": "p1",
                       "status": "submitted", "submitted_resume": "Ten years",
                       "applied_at": "2026-11-20T10:00:00Z", "sync_revision": 10,
                       "organization_id": org,
                       "hr_job_postings": {"organization_id": org, "title": "Baker"},
                       "candidate_profiles": {"name": "Ada"}}),
            );
        core.sync().unwrap();
        assert!(
            core.db()
                .record(Kind::Application, &org, &application)
                .unwrap()
                .unwrap()
                .get("sync_revision")
                .is_none()
        );
        fake.0.lock().unwrap().omit_app_revision = false;
        core.hr()
            .hr_set_application_status(&application, "interview")
            .unwrap();
        fake.0.lock().unwrap().drop_status_sync_response = true;
        assert!(matches!(core.sync(), Err(CoreError::Offline)));
        let based = core
            .db()
            .record(Kind::Application, &org, &application)
            .unwrap()
            .unwrap();
        assert_eq!(based["sync_revision"], json!(10));

        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(s.status_sync_ops.len(), 1);
        assert_eq!(
            s.tables["candidate_applications"][&application]["sync_revision"],
            json!(11)
        );
        drop(s);
        let stored = core
            .db()
            .record(Kind::Application, &org, &application)
            .unwrap()
            .unwrap();
        assert_eq!(stored["sync_revision"], json!(11));
    }

    #[test]
    fn a_stale_application_status_write_conflicts_without_overwriting() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let application = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("candidate_applications".into())
            .or_default()
            .insert(
                application.clone(),
                json!({"id": application, "candidate_id": "c1", "job_posting_id": "p1",
                       "status": "submitted", "submitted_resume": "Ten years",
                       "applied_at": "2026-11-20T10:00:00Z", "sync_revision": 10,
                       "organization_id": org,
                       "hr_job_postings": {"organization_id": org, "title": "Baker"},
                       "candidate_profiles": {"name": "Ada"}}),
            );
        core.sync().unwrap();
        core.hr()
            .hr_set_application_status(&application, "interview")
            .unwrap();
        core.sync().unwrap();

        // Another employer admits a newer decision before this device's next edit.
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("candidate_applications")
                .and_then(|rows| rows.get_mut(&application))
                .unwrap();
            row["status"] = json!("offered");
            row["sync_revision"] = json!(12);
        }
        core.hr()
            .hr_set_application_status(&application, "hired")
            .unwrap();
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let row = &s.tables["candidate_applications"][&application];
        assert_eq!(row["status"], json!("offered"));
        assert_eq!(row["sync_revision"], json!(12));
        drop(s);
        let local = core.hr().hr_applications().unwrap();
        let row = local.iter().find(|a| a.id == application).unwrap();
        assert_eq!(row.sync.error.as_deref(), Some("sync_conflict"));
    }

    #[test]
    fn analytics_reads_the_devices_copy_and_needs_its_module() {
        use crate::hr_more::HrFieldValue;
        let v = |k: &str, x: &str| HrFieldValue {
            key: k.into(),
            value: x.into(),
        };
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let ada = core.hr().hr_save_person(person("Ada")).unwrap();
        core.hr()
            .hr_save_record(
                "expiry",
                "",
                Some(&ada),
                &[
                    v("name", "First aid"),
                    v("kind", "certification"),
                    v("expiry_date", "2026-10-01"),
                ],
            )
            .unwrap();
        core.hr()
            .hr_save_record(
                "leave",
                "",
                Some(&ada),
                &[v("leave_type", "Parental"), v("is_protected", "true")],
            )
            .unwrap();
        // Offline, before any sync.
        let a = core.hr().hr_analytics("2026-11-22").unwrap();
        assert_eq!(a.active, 1);
        assert_eq!(a.certifications.expired, 1);
        assert_eq!(a.attention_total, 1);
        assert_eq!(a.attention[0].person_name.as_deref(), Some("Ada"));
        assert_eq!(a.on_leave.len(), 1);
        assert!(a.on_leave[0].protected);
        assert!(matches!(
            core.hr().hr_analytics("22/11/2026"),
            Err(CoreError::InvalidHr(c)) if c == "bad_date"
        ));
        core.sync().unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        core.db()
            .replace_memberships(&[HrMembership {
                organization_id: org,
                organization_name: "Maple".into(),
                role: HrRole::Consultant,
                granted_modules: vec!["cases".into()],
                access_expires_at: None,
            }])
            .unwrap();
        assert!(matches!(
            core.hr().hr_analytics("2026-11-22"),
            Err(CoreError::InvalidHr(c)) if c == "not_allowed"
        ));
    }

    #[test]
    fn schema_kinds_save_for_a_person_and_money_stays_decimal() {
        use crate::hr_more::HrFieldValue;
        let v = |k: &str, x: &str| HrFieldValue {
            key: k.into(),
            value: x.into(),
        };
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let ada = core.hr().hr_save_person(person("Ada")).unwrap();
        assert!(matches!(
            core.hr().hr_save_record("leave", "", Some(&ada), &[]),
            Err(CoreError::InvalidHr(c)) if c == "missing_answers"
        ));
        core.hr()
            .hr_save_record(
                "leave",
                "",
                Some(&ada),
                &[
                    v("leave_type", "Parental"),
                    v("is_protected", "true"),
                    v("start_date", "2026-12-01"),
                ],
            )
            .unwrap();
        core.hr()
            .hr_save_record(
                "compensation",
                "",
                Some(&ada),
                &[v("base_salary", "62400.5")],
            )
            .unwrap();
        let note = core
            .hr()
            .hr_save_record(
                "employee_note",
                "",
                Some(&ada),
                &[v("body", "Asked for a quieter desk.")],
            )
            .unwrap();
        assert!(matches!(
            core.hr().hr_save_record("employee_note", &note, Some(&ada), &[v("body", "x")]),
            Err(CoreError::InvalidHr(c)) if c == "not_allowed"
        ));
        assert!(matches!(
            core.hr().hr_save_record(
                "job_posting",
                "",
                None,
                &[
                    v("title", "Baker"),
                    v("department", "Operations"),
                    v("location", "Toronto"),
                    v("type", "full_time"),
                    v("description", "Bake."),
                    v("work_sample_scenario", "Bake."),
                    v("salary_min", "90000"),
                    v("salary_max", "80000"),
                ],
            ),
            Err(CoreError::InvalidHr(c)) if c == "bad_number"
        ));
        assert_eq!(core.sync().unwrap().pushed, 4);
        {
            let s = fake.0.lock().unwrap();
            let leave = s.tables["hr_leaves"].values().next().unwrap();
            assert_eq!(leave["employee_id"], json!(ada));
            assert_eq!(leave["is_protected"], json!(true));
            let pay = s.tables["hr_compensation_records"].values().next().unwrap();
            assert_eq!(pay["base_salary"], json!("62400.50"));
        }
        let leaves = core.hr().hr_records("leave", Some(&ada)).unwrap();
        assert_eq!(leaves.len(), 1);
        assert!(
            leaves[0]
                .values
                .iter()
                .any(|x| x.key == "start_date" && x.value == "2026-12-01")
        );
        assert_eq!(
            core.hr()
                .hr_records("leave", Some("someone-else"))
                .unwrap()
                .len(),
            0
        );
        let pay = core.hr().hr_records("compensation", None).unwrap();
        assert!(
            pay[0]
                .values
                .iter()
                .any(|x| x.key == "base_salary" && x.value == "62400.50")
        );
    }

    #[test]
    fn a_stale_organization_write_conflicts_without_overwriting() {
        use crate::hr_settings::HrOrganization;
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("organizations".into())
            .or_default()
            .insert(
                org.clone(),
                json!({"id": org, "name": "Maple", "plan": "growth", "subscription_status": "active",
                       "default_jurisdiction": "Ontario", "default_language": "EN",
                       "jurisdictions": ["Ontario"], "enabled_modules": {},
                       "policy_review_days": 90, "signing_reminder_days": 3, "sync_revision": 1}),
            );
        core.sync().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("organizations")
                .and_then(|rows| rows.get_mut(&org))
                .unwrap();
            row["website"] = json!("https://server.example");
            row["sync_revision"] = json!(99);
        }
        let current = core.hr().hr_organization().unwrap();
        core.hr()
            .hr_save_organization(HrOrganization {
                website: Some("https://stale.example".into()),
                ..current
            })
            .unwrap();
        core.sync().unwrap();

        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["organizations"][&org]["website"],
            json!("https://server.example")
        );
        assert_eq!(s.tables["organizations"][&org]["sync_revision"], json!(99));
        assert!(s.row_sync_ops.values().all(|(facts, _)| {
            !facts.contains("\"plan\"") && !facts.contains("\"subscription_status\"")
        }));
        drop(s);
        assert_eq!(
            core.hr().hr_organization().unwrap().sync_error.as_deref(),
            Some("sync_conflict")
        );
    }

    #[test]
    fn a_capped_hr_invitation_page_still_lists_every_invitation() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let target = format!("00000000-0000-4000-8000-{:012x}", 500);
        {
            let mut server = fake.0.lock().unwrap();
            let rows = server
                .tables
                .entry("organization_invitations".into())
                .or_default();
            for index in 0..=500 {
                let id = format!("00000000-0000-4000-8000-{index:012x}");
                rows.insert(
                    id.clone(),
                    json!({
                        "id": id,
                        "organization_id": org,
                        "email": format!("invitee-{index}@example.ca"),
                        "role": "member",
                        "status": "pending",
                        "expires_at": "2027-01-02T00:00:00Z",
                        "created_at": format!("2026-12-19T00:{:02}:{:02}Z", index / 60, index % 60),
                    }),
                );
            }
        }

        let invitations = core.hr().hr_invitations().unwrap();

        assert_eq!(invitations.len(), 501);
        assert!(invitations.iter().any(|row| row.id == target));
        assert_eq!(
            invitations.first().map(|row| row.id.as_str()),
            Some(target.as_str())
        );
        let terminal = format!("id=gt.{target}");
        assert!(
            fake.0.lock().unwrap().reads.iter().any(|path| path
                .starts_with("/rest/v1/organization_invitations?")
                && path.contains(&terminal)),
            "the terminal empty-page read is required"
        );
    }

    #[test]
    fn malformed_hr_invitation_evidence_fails_closed() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("organization_invitations".into())
            .or_default()
            .insert(
                "bad".into(),
                json!({"id": "not-a-uuid", "organization_id": org, "email": "bad@example.ca",
                       "role": "member", "status": "pending", "expires_at": "2027-01-02T00:00:00Z",
                       "created_at": "2026-12-19T00:00:00Z"}),
            );

        let Err(CoreError::Server(failure)) = core.hr().hr_invitations() else {
            panic!("malformed HR invitation evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[test]
    fn duplicated_hr_invitation_evidence_fails_closed() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let duplicated = "00000000-0000-4000-8000-0000000000d1";
        {
            let mut server = fake.0.lock().unwrap();
            let rows = server
                .tables
                .entry("organization_invitations".into())
                .or_default();
            for key in ["a", "b"] {
                rows.insert(
                    key.into(),
                    json!({"id": duplicated, "organization_id": org, "email": format!("{key}@example.ca"),
                           "role": "member", "status": "pending", "expires_at": "2027-01-02T00:00:00Z",
                           "created_at": "2026-12-19T00:00:00Z"}),
                );
            }
        }

        let Err(CoreError::Server(failure)) = core.hr().hr_invitations() else {
            panic!("duplicated HR invitation evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[test]
    fn settings_sync_by_patch_and_the_team_cannot_lock_itself_out() {
        use crate::hr_settings::HrOrganization;
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("organizations".into())
            .or_default()
            .insert(
                org.clone(),
                json!({"id": org, "name": "Maple", "plan": "growth", "subscription_status": "active",
                       "default_jurisdiction": "Ontario", "default_language": "EN",
                       "jurisdictions": ["Ontario"], "enabled_modules": {"hiring": false},
                       "policy_review_days": 90, "signing_reminder_days": 3}),
            );
        core.sync().unwrap();
        let o = core.hr().hr_organization().unwrap();
        assert_eq!(
            (o.plan.as_str(), o.modules_off.clone()),
            ("growth", vec!["hiring".to_owned()])
        );
        assert!(matches!(
            core.hr().hr_save_organization(HrOrganization { policy_review_days: 10, ..o.clone() }),
            Err(CoreError::InvalidHr(c)) if c == "bad_number"
        ));
        core.hr()
            .hr_save_organization(HrOrganization {
                name: "Maple Bakery".into(),
                jurisdictions: vec!["Ontario".into(), "Quebec".into()],
                modules_off: vec![],
                plan: "pro".into(),
                ..o
            })
            .unwrap();
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            let row = &s.tables["organizations"][&org];
            assert_eq!(row["name"], json!("Maple Bakery"));
            // Billing is the server's: never sent.
            assert_eq!(row["plan"], json!("growth"));
            assert_eq!(row["enabled_modules"]["hiring"], json!(true));
        }

        // The team: a non-owner admin cannot touch an owner, nobody changes
        // their own membership.
        fake.0.lock().unwrap().role = "admin".into();
        core.sync().unwrap();
        let team = core.hr().hr_team().unwrap();
        assert!(
            team.iter()
                .find(|m| m.email == "owner@example.ca")
                .unwrap()
                .me
        );
        assert!(matches!(
            core.hr().hr_set_member_role("11111111-1111-4111-8111-111111111111", "viewer"),
            Err(CoreError::InvalidHr(c)) if c == "not_yourself"
        ));
        assert!(matches!(
            core.hr().hr_remove_member("22222222-2222-4222-8222-222222222222"),
            Err(CoreError::InvalidHr(c)) if c == "not_allowed"
        ));
        assert!(matches!(
            core.hr().hr_invite("new@example.ca", "owner", &[], None),
            Err(CoreError::InvalidHr(c)) if c == "not_allowed"
        ));
        core.hr()
            .hr_set_member_role("33333333-3333-4333-8333-333333333333", "manager")
            .unwrap();
        assert!(
            core.hr()
                .hr_invite(
                    "Consultant@Example.ca",
                    "consultant",
                    &["cases".to_owned()],
                    None
                )
                .unwrap()
        );
        let inv = core.hr().hr_invitations().unwrap();
        assert_eq!(inv[0].email, "consultant@example.ca");
        core.hr().hr_revoke_invitation(&inv[0].id).unwrap();
        assert_eq!(core.hr().hr_invitations().unwrap().len(), 0);

        assert!(
            core.hr()
                .hr_billing_portal()
                .unwrap()
                .starts_with("https://billing.stripe.com")
        );
        assert!(
            core.hr()
                .hr_billing_checkout("pro", "annual")
                .unwrap()
                .starts_with("https://")
        );
        assert!(matches!(
            core.hr().hr_billing_checkout("enterprise", "annual"),
            Err(CoreError::InvalidHr(c)) if c == "bad_plan"
        ));
    }

    #[test]
    fn memory_is_confirmed_and_forgotten_with_its_audit_and_the_export_carries_it_all() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let (f1, f2) = (Uuid::new_v4().to_string(), Uuid::new_v4().to_string());
        {
            let mut s = fake.0.lock().unwrap();
            let t = s
                .tables
                .entry("hr_advisor_memory_facts".into())
                .or_default();
            t.insert(f1.clone(), json!({"id": f1, "organization_id": org, "scope": "person", "entity_id": "p1",
                "category": "employment", "statement_en": "Prefers mornings", "statement_fr": "Préfère le matin",
                "confidence": "inferred", "status": "proposed", "source_type": "chat",
                "learned_at": "2026-11-20T00:00:00Z", "sensitive": false, "forgotten_at": null}));
            t.insert(
                f2.clone(),
                json!({"id": f2, "organization_id": org, "scope": "case", "entity_id": "c1",
                "category": "matter", "statement_en": "Under review", "statement_fr": "En révision",
                "confidence": "confirmed", "source_type": "manual", "sensitive": true,
                "legal_hold_placed_at": "2026-11-01T00:00:00Z", "forgotten_at": null}),
            );
        }
        core.sync().unwrap();
        let facts = core.hr().hr_memory_facts(None, None, "fr").unwrap();
        assert_eq!(facts.len(), 2);
        // Inferred facts first: they wait on a person.
        assert!(!facts[0].confirmed);
        assert_eq!(facts[0].statement, "Préfère le matin");
        assert_eq!(
            core.hr()
                .hr_memory_facts(Some("person"), Some("p1"), "en")
                .unwrap()
                .len(),
            1
        );

        core.hr().hr_confirm_memory(&f1).unwrap();
        assert!(
            matches!(core.hr().hr_forget_memory(&f2), Err(CoreError::InvalidHr(c)) if c == "legal_hold")
        );
        core.hr()
            .hr_correct_memory(&f1, "Prefers early shifts")
            .unwrap();
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            let row = &s.tables["hr_advisor_memory_facts"][&f1];
            assert_eq!(row["confidence"], json!("confirmed"));
            assert_eq!(row["statement_en"], json!("Prefers early shifts"));
            assert_eq!(s.tables["hr_advisor_memory_audit"].len(), 2);
            assert!(s.row_sync_ops.values().all(|(facts, _)| {
                !facts.contains("\"source_type\"") && !facts.contains("\"legal_hold_placed_at\"")
            }));
        }
        core.hr().hr_forget_memory(&f1).unwrap();
        // Gone from the Advisor's view at once, before it is sent.
        assert_eq!(
            core.hr()
                .hr_memory_facts(Some("person"), None, "en")
                .unwrap()
                .len(),
            0
        );

        core.hr().hr_save_person(person("Ada")).unwrap();
        let export: Value = serde_json::from_str(&core.hr().hr_export().unwrap()).unwrap();
        assert_eq!(export["format"], json!("dutiva-hr-export@1"));
        assert_eq!(export["records"]["person"].as_array().unwrap().len(), 1);
        assert!(export["records"]["memory_fact"].is_array());
        assert!(export["records"].get("law_update").is_none());

        let t = core
            .hr()
            .hr_support_request(
                "privacy",
                "Delete our data",
                "Please delete the organization.",
                "fr",
            )
            .unwrap();
        assert_eq!(t.reference, "DUT-1234");
        assert!(matches!(
            core.hr().hr_support_request("gossip", "x", "y", "en"),
            Err(CoreError::InvalidHr(c)) if c == "bad_category"
        ));
    }

    #[test]
    fn a_stale_memory_fact_write_conflicts_without_overwriting() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        let org = fake.0.lock().unwrap().orgs[0].0.clone();
        let id = Uuid::new_v4().to_string();
        {
            let mut s = fake.0.lock().unwrap();
            s.tables
                .entry("hr_advisor_memory_facts".into())
                .or_default()
                .insert(
                    id.clone(),
                    json!({"id": id, "organization_id": org, "scope": "person", "entity_id": "p1",
                        "category": "employment", "statement_en": "Prefers mornings",
                        "statement_fr": "Préfère le matin", "confidence": "inferred",
                        "status": "proposed", "source_type": "chat", "learned_at": "2026-11-20T00:00:00Z",
                        "sensitive": false, "advisor_usable": true, "forgotten_at": null,
                        "sync_revision": 1}),
                );
        }
        core.sync().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("hr_advisor_memory_facts")
                .and_then(|rows| rows.get_mut(&id))
                .unwrap();
            row["statement_en"] = json!("Server correction");
            row["sync_revision"] = json!(99);
        }
        core.hr().hr_confirm_memory(&id).unwrap();
        core.sync().unwrap();

        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["hr_advisor_memory_facts"][&id]["statement_en"],
            json!("Server correction")
        );
        assert_eq!(
            s.tables["hr_advisor_memory_facts"][&id]["confidence"],
            json!("inferred")
        );
        assert_eq!(
            s.tables["hr_advisor_memory_facts"][&id]["sync_revision"],
            json!(99)
        );
        drop(s);
        let row = core
            .hr()
            .hr_memory_facts(Some("person"), Some("p1"), "en")
            .unwrap()
            .into_iter()
            .find(|row| row.id == id)
            .unwrap();
        assert_eq!(row.sync_error.as_deref(), Some("sync_conflict"));
    }

    #[test]
    fn deleting_the_personal_account_is_refused_for_the_last_owner_then_wipes_the_device() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        core.hr().hr_save_person(person("Ada")).unwrap();
        fake.0.lock().unwrap().delete_account_refusal = Some("last_owner".into());
        assert!(matches!(
            core.hr().hr_delete_account(),
            Err(CoreError::InvalidHr(c)) if c == "last_owner"
        ));
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("owner@example.ca")
        );
        assert_eq!(core.hr().hr_people().unwrap().len(), 1);

        core.hr().hr_delete_account().unwrap();
        assert_eq!(core.signed_in_email().unwrap(), None);
        assert_eq!(core.hr().hr_people().unwrap().len(), 0);
    }

    #[test]
    fn an_incomplete_personal_erasure_wipes_the_device_without_claiming_success() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        core.hr().hr_save_person(person("Ada")).unwrap();
        fake.0.lock().unwrap().delete_account_refusal = Some("delete_incomplete".into());
        assert!(matches!(
            core.hr().hr_delete_account(),
            Err(CoreError::Rejected(why)) if why == "delete_incomplete"
        ));
        assert_eq!(core.signed_in_email().unwrap(), None);
        assert_eq!(core.hr().hr_people().unwrap().len(), 0);
    }

    #[test]
    fn signing_out_wipes_the_organizations_records() {
        let fake = Fake::default();
        let core = core(&fake);
        core.hr().hr_create_organization("Maple", None).unwrap();
        core.hr().hr_save_person(person("Ada")).unwrap();
        core.sign_out().unwrap();
        assert_eq!(core.hr().hr_memberships().unwrap().len(), 0);
        assert_eq!(core.hr().hr_people().unwrap().len(), 0);
    }

    fn person(name: &str) -> HrPerson {
        HrPerson {
            name: name.into(),
            jurisdiction: "Ontario".into(),
            status: "active".into(),
            ..HrPerson::default()
        }
    }

    #[test]
    fn a_person_needs_a_name_and_real_dates() {
        assert!(
            matches!(clean_person(person("  ")), Err(CoreError::InvalidHr(c)) if c == "blank_name")
        );
        let mut p = person("Ada");
        p.start_date = Some("2026-02-30".into());
        assert!(matches!(clean_person(p), Err(CoreError::InvalidHr(c)) if c == "bad_date"));
        let mut p = person("Ada");
        p.start_date = Some("2026-03-01".into());
        p.termination_date = Some("2026-02-01".into());
        assert!(
            matches!(clean_person(p), Err(CoreError::InvalidHr(c)) if c == "ends_before_start")
        );
        let mut p = person("Ada");
        p.email = Some("ada@".into());
        assert!(matches!(clean_person(p), Err(CoreError::InvalidHr(c)) if c == "bad_email"));
        let mut p = person(" Ada ");
        p.title = Some("   ".into());
        let p = clean_person(p).unwrap();
        assert_eq!((p.name.as_str(), p.title), ("Ada", None));
    }

    #[test]
    fn a_case_takes_only_the_servers_words() {
        let c = HrCase {
            title: "Leave request".into(),
            case_type: "Accommodation".into(),
            jurisdiction: "Quebec".into(),
            status: "open".into(),
            ..HrCase::default()
        };
        assert!(clean_case(c.clone()).is_ok());
        let bad = HrCase {
            case_type: "Gossip".into(),
            ..c.clone()
        };
        assert!(matches!(clean_case(bad), Err(CoreError::InvalidHr(x)) if x == "bad_case_type"));
        let bad = HrCase {
            jurisdiction: "Mars".into(),
            ..c
        };
        assert!(matches!(clean_case(bad), Err(CoreError::InvalidHr(x)) if x == "bad_jurisdiction"));
    }

    #[test]
    fn memberships_skip_unknown_roles() {
        let rows = json!([
            {"organization_id": "o1", "role": "owner", "granted_modules": [], "organizations": {"name": "Acme"}},
            {"organization_id": "o2", "role": "emperor"},
            {"organization_id": "o3", "role": "consultant", "granted_modules": ["cases"]}
        ]);
        let m = parse_memberships(&rows).unwrap();
        assert_eq!(m.len(), 2);
        assert_eq!(m[0].organization_name, "Acme");
        assert!(m[0].writes());
        assert_eq!(m[1].modules(), vec![HrModule::Cases]);
    }
    #[cfg(feature = "agent")]
    mod assistant {
        use super::*;
        use crate::agent::{HR_MOVE_DUE, HR_POLICY_TASK, HR_RENEWAL_TASK, HR_REVIEW_TASK};
        use crate::hr_compliance::{HrPolicy, HrTask};
        use crate::hr_more::HrFieldValue;

        fn v(k: &str, x: &str) -> HrFieldValue {
            HrFieldValue {
                key: k.into(),
                value: x.into(),
            }
        }

        fn at(day: &str) -> time::OffsetDateTime {
            time::OffsetDateTime::parse(
                &format!("{day}T12:00:00Z"),
                &time::format_description::well_known::Rfc3339,
            )
            .unwrap()
        }

        /// An organization with one of each thing the Advisor watches, as
        /// of 2026-12-01.
        fn seeded(fake: &Fake) -> Core {
            let core = core(fake);
            core.hr().hr_create_organization("Maple", None).unwrap();
            // The assistant's organization ceiling is a server authority
            // cache: a newly created organization must be synced before
            // its explicit empty ceiling is available offline.
            core.sync().unwrap();
            let ada = core.hr().hr_save_person(person("Ada")).unwrap();
            core.hr()
                .hr_save_record(
                    "expiry",
                    "",
                    Some(&ada),
                    &[
                        v("name", "First aid"),
                        v("kind", "certification"),
                        v("expiry_date", "2026-12-20"),
                    ],
                )
                .unwrap();
            // Far off: nothing yet.
            core.hr()
                .hr_save_record(
                    "expiry",
                    "",
                    Some(&ada),
                    &[
                        v("name", "Forklift"),
                        v("kind", "certification"),
                        v("expiry_date", "2027-06-01"),
                    ],
                )
                .unwrap();
            core.hr()
                .hr_save_record(
                    "review",
                    "",
                    Some(&ada),
                    &[
                        v("review_date", "2026-06-10"),
                        v("next_review_date", "2026-12-10"),
                    ],
                )
                .unwrap();
            core.hr()
                .hr_save_policy(HrPolicy {
                    name: "Leave".into(),
                    status: "up_to_date".into(),
                    last_reviewed: Some("2026-01-15".into()),
                    ..HrPolicy::default()
                })
                .unwrap();
            core.hr()
                .hr_save_policy(HrPolicy {
                    name: "Harassment".into(),
                    status: "up_to_date".into(),
                    last_reviewed: Some("2026-11-01".into()),
                    ..HrPolicy::default()
                })
                .unwrap();
            core.hr()
                .hr_save_task(HrTask {
                    title: "Post the ESA poster".into(),
                    category: "general".into(),
                    priority: "medium".into(),
                    status: "open".into(),
                    due_date: Some("2026-11-20".into()),
                    ..HrTask::default()
                })
                .unwrap();
            core
        }

        #[test]
        fn a_new_persons_first_weeks_are_one_suggestion_of_several_tasks() {
            use crate::agent::{HR_ONBOARDING, HR_TASK_STEP};
            let fake = Fake::default();
            let core = seeded(&fake);
            core.hr()
                .hr_save_person(HrPerson {
                    start_date: Some("2026-12-07".into()),
                    probation_end_date: Some("2027-03-07".into()),
                    ..person("Bea")
                })
                .unwrap();
            // Long gone: nothing for them.
            core.hr()
                .hr_save_person(HrPerson {
                    start_date: Some("2026-09-01".into()),
                    ..person("Cy")
                })
                .unwrap();
            core.agent_set_level("prepare").unwrap();
            core.agent_run_at(at("2026-12-01")).unwrap();
            let ps = core.agent_proposals_at(at("2026-12-01")).unwrap();
            let group: Vec<_> = ps.iter().filter(|p| p.action == HR_ONBOARDING).collect();
            assert_eq!(group.len(), 1);
            let g = group[0];
            assert_eq!((g.kind.as_str(), g.origin.as_str()), ("record", "look"));
            assert_eq!(g.args, ["Bea", "2026-12-07", "4"]);
            assert_eq!(g.steps.len(), 4);
            assert!(g.steps.iter().all(|s| s.action == HR_TASK_STEP));
            assert_eq!(g.steps[0].args, ["Prepare Bea's first day", "2026-12-06"]);
            assert_eq!(g.steps[3].args, ["Probation review: Bea", "2027-03-07"]);
            // Approved: four tasks at once; undone: the untouched cancelled.
            let before = core.hr().hr_tasks().unwrap().len();
            assert_eq!(
                core.agent_approve_at(&g.id, at("2026-12-01"))
                    .unwrap()
                    .state,
                "done"
            );
            let tasks = core.hr().hr_tasks().unwrap();
            assert_eq!(tasks.len(), before + 4);
            let mut started = tasks
                .iter()
                .find(|t| t.title == "30-day check-in with Bea")
                .unwrap()
                .clone();
            started.status = "in_progress".into();
            core.hr().hr_save_task(started).unwrap();
            let log = core.agent_log(10).unwrap();
            assert!(log[0].undoable);
            core.agent_undo(&log[0].id).unwrap();
            let tasks = core.hr().hr_tasks().unwrap();
            let bea: Vec<_> = tasks.iter().filter(|t| t.title.contains("Bea")).collect();
            assert_eq!(bea.iter().filter(|t| t.status == "cancelled").count(), 3);
            assert_eq!(bea.iter().filter(|t| t.status == "in_progress").count(), 1);
            // Not made again.
            assert_eq!(core.agent_run_at(at("2026-12-02")).unwrap().proposed, 0);
        }

        #[test]
        fn fewer_like_this_stops_a_kind_until_asked_again() {
            let fake = Fake::default();
            let core = seeded(&fake);
            core.agent_set_level("prepare").unwrap();
            core.agent_run_at(at("2026-12-01")).unwrap();
            let now = at("2026-12-01");
            let moved = core
                .agent_proposals_at(now)
                .unwrap()
                .into_iter()
                .find(|p| p.action == HR_MOVE_DUE)
                .unwrap();
            let s = core.agent_mute(&moved.id).unwrap();
            assert_eq!(s.muted.len(), 1);
            assert_eq!(s.muted[0].action, HR_MOVE_DUE);
            assert_eq!(s.muted[0].args, moved.args);
            assert_eq!(core.agent_log(10).unwrap()[0].state, "declined");
            // Another late task: not suggested, even when asked.
            core.hr()
                .hr_save_task(HrTask {
                    title: "File the report".into(),
                    category: "general".into(),
                    priority: "medium".into(),
                    status: "open".into(),
                    due_date: Some("2026-11-25".into()),
                    ..HrTask::default()
                })
                .unwrap();
            core.agent_run_at(now).unwrap();
            core.agent_ask_at(now).unwrap();
            assert!(
                core.agent_proposals_at(now)
                    .unwrap()
                    .iter()
                    .all(|p| p.action != HR_MOVE_DUE)
            );
            // Asked again: the new one comes; the declined one stays declined.
            assert_eq!(core.agent_unmute(HR_MOVE_DUE).unwrap().muted.len(), 0);
            core.agent_run_at(now).unwrap();
            let late: Vec<_> = core
                .agent_proposals_at(now)
                .unwrap()
                .into_iter()
                .filter(|p| p.action == HR_MOVE_DUE)
                .collect();
            assert_eq!(late.len(), 1);
            assert_eq!(late[0].args[0], "File the report");
        }

        #[test]
        fn the_weekly_look_prepares_on_its_day_once_even_when_only_asked() {
            let fake = Fake::default();
            let core = seeded(&fake);
            core.agent_set_level("suggest").unwrap();
            assert!(core.agent_set_weekly(Some(8)).is_err());
            // 2026-12-01 is a Tuesday.
            core.agent_set_weekly(Some(3)).unwrap();
            assert_eq!(core.agent_run_at(at("2026-12-01")).unwrap().proposed, 0);
            core.agent_set_weekly(Some(2)).unwrap();
            let run = core.agent_run_at(at("2026-12-01")).unwrap();
            assert_eq!((run.proposed, run.done), (4, 0));
            let ps = core.agent_proposals_at(at("2026-12-01")).unwrap();
            assert!(ps.iter().all(|p| p.origin == "weekly"));
            let s = core.agent_settings().unwrap();
            assert_eq!(
                (s.weekly_day, s.weekly_last.as_deref(), s.weekly_found),
                (Some(2), Some("2026-12-01"), 4)
            );
            // Once a day.
            assert_eq!(core.agent_run_at(at("2026-12-01")).unwrap().proposed, 0);
            // Paused, the day passes quietly.
            core.agent_set_paused(true).unwrap();
            assert_eq!(core.agent_run_at(at("2026-12-08")).unwrap().proposed, 0);
            assert_eq!(
                core.agent_settings().unwrap().weekly_last.as_deref(),
                Some("2026-12-01")
            );
        }

        #[test]
        fn later_puts_a_suggestion_out_of_sight_and_brings_it_back() {
            let fake = Fake::default();
            let core = seeded(&fake);
            core.agent_set_level("suggest").unwrap();
            let now = at("2026-12-01");
            core.agent_ask_at(now).unwrap();
            let ps = core.agent_proposals_at(now).unwrap();
            assert!(ps.iter().all(|p| p.origin == "asked"));
            let p = ps[0].clone();
            assert!(matches!(
                core.agent_later_at(&p.id, 31, now),
                Err(CoreError::Rejected(c)) if c == "out_of_range"
            ));
            let later = core.agent_later_at(&p.id, 0, now).unwrap();
            assert_eq!(later.later_until.as_deref(), Some("2026-12-04T12:00:00Z"));
            assert_eq!(later.expires_at, "2026-12-11T12:00:00Z");
            assert!(
                core.agent_proposals_at(now)
                    .unwrap()
                    .iter()
                    .all(|x| x.id != p.id)
            );
            // Not made again meanwhile, and not in the log.
            core.agent_ask_at(now).unwrap();
            assert_eq!(core.agent_proposals_at(now).unwrap().len(), ps.len() - 1);
            assert_eq!(core.agent_log(10).unwrap().len(), 0);
            // Back on its day.
            assert!(
                core.agent_proposals_at(at("2026-12-04"))
                    .unwrap()
                    .iter()
                    .any(|x| x.id == p.id)
            );
        }

        #[test]
        fn the_advisor_prepares_tasks_and_never_files_one_alone() {
            let fake = Fake::default();
            let core = seeded(&fake);
            core.agent_set_level("prepare").unwrap();
            // `record` can never be allowed to act.
            assert!(core.agent_set_act("record", true).is_err());
            let run = core.agent_run_at(at("2026-12-01")).unwrap();
            assert_eq!((run.proposed, run.done), (4, 0));
            let mut actions: Vec<&str> = Vec::new();
            let ps = core.agent_proposals_at(at("2026-12-01")).unwrap();
            for p in &ps {
                assert_eq!(p.kind, "record");
                actions.push(match p.action.as_str() {
                    HR_RENEWAL_TASK => "renew",
                    HR_POLICY_TASK => "policy",
                    HR_REVIEW_TASK => "review",
                    HR_MOVE_DUE => "move",
                    other => panic!("{other}"),
                });
            }
            actions.sort_unstable();
            assert_eq!(actions, ["move", "policy", "renew", "review"]);
            let policy = ps.iter().find(|p| p.action == HR_POLICY_TASK).unwrap();
            // Reviewed ten months ago, past the default 90 days; the other
            // a month ago is not.
            assert_eq!(policy.args[0], "Leave");
            assert_eq!(policy.args[1], "overdue");
            // Nothing was written until a person approves.
            assert_eq!(core.hr().hr_tasks().unwrap().len(), 1);
            // A second look proposes nothing new.
            assert_eq!(core.agent_run_at(at("2026-12-01")).unwrap().proposed, 0);
        }

        #[test]
        fn an_approved_task_is_written_once_and_undone_by_cancelling_it() {
            let fake = Fake::default();
            let core = seeded(&fake);
            core.agent_set_level("prepare").unwrap();
            core.agent_run_at(at("2026-12-01")).unwrap();
            let renew = core
                .agent_proposals_at(at("2026-12-01"))
                .unwrap()
                .into_iter()
                .find(|p| p.action == HR_RENEWAL_TASK)
                .unwrap();
            assert_eq!(renew.args, ["First aid", "Ada", "2026-12-20"]);
            let done = core.agent_approve_at(&renew.id, at("2026-12-01")).unwrap();
            assert_eq!(done.state, "done");
            assert!(done.undoable);
            let t = core
                .hr()
                .hr_tasks()
                .unwrap()
                .into_iter()
                .find(|t| t.category == "renewal")
                .unwrap();
            assert_eq!(t.title, "Renew First aid (Ada)");
            assert_eq!(t.due_date.as_deref(), Some("2026-12-20"));
            assert_eq!(t.status, "open");
            assert!(t.sync.pending);
            let undone = core.agent_undo(&renew.id).unwrap();
            assert_eq!(undone.state, "undone");
            let id = t.id;
            let t = core
                .hr()
                .hr_tasks()
                .unwrap()
                .into_iter()
                .find(|t| t.id == id)
                .unwrap();
            assert_eq!(t.status, "cancelled");
            // Undone is never proposed again.
            assert_eq!(core.agent_run_at(at("2026-12-02")).unwrap().proposed, 0);
        }

        #[test]
        fn a_task_already_there_is_not_proposed_and_a_touched_one_stays() {
            let fake = Fake::default();
            let core = seeded(&fake);
            core.hr()
                .hr_save_task(HrTask {
                    title: "Performance review: Ada".into(),
                    category: "review".into(),
                    priority: "medium".into(),
                    status: "in_progress".into(),
                    ..HrTask::default()
                })
                .unwrap();
            core.agent_set_level("prepare").unwrap();
            core.agent_run_at(at("2026-12-01")).unwrap();
            let ps = core.agent_proposals_at(at("2026-12-01")).unwrap();
            assert!(ps.iter().all(|p| p.action != HR_REVIEW_TASK));
            // The overdue poster: moved, then marked done by hand, so the
            // move can't be taken back.
            let mv = ps.iter().find(|p| p.action == HR_MOVE_DUE).unwrap();
            assert_eq!(mv.args[1..], ["2026-11-20", "2026-12-08"]);
            core.agent_approve_at(&mv.id, at("2026-12-01")).unwrap();
            let mut poster = core
                .hr()
                .hr_tasks()
                .unwrap()
                .into_iter()
                .find(|t| t.title == "Post the ESA poster")
                .unwrap();
            assert_eq!(poster.due_date.as_deref(), Some("2026-12-08"));
            poster.status = "completed".into();
            core.hr().hr_save_task(poster).unwrap();
            assert!(matches!(
                core.agent_undo(&mv.id),
                Err(CoreError::Rejected(c)) if c == "cannot_undo"
            ));
        }

        #[test]
        fn the_tasks_are_written_in_the_organizations_language() {
            use crate::hr_settings::HrOrganization;
            let fake = Fake::default();
            let core = seeded(&fake);
            let org = core.hr().hr_organization().unwrap();
            core.hr()
                .hr_save_organization(HrOrganization {
                    default_language: "FR".into(),
                    ..org
                })
                .unwrap();
            core.agent_set_level("prepare").unwrap();
            core.agent_run_at(at("2026-12-01")).unwrap();
            let review = core
                .agent_proposals_at(at("2026-12-01"))
                .unwrap()
                .into_iter()
                .find(|p| p.action == HR_REVIEW_TASK)
                .unwrap();
            core.agent_approve_at(&review.id, at("2026-12-01")).unwrap();
            assert!(
                core.hr()
                    .hr_tasks()
                    .unwrap()
                    .iter()
                    .any(|t| t.title == "Évaluation du rendement : Ada")
            );
        }

        #[test]
        fn the_advisors_actions_join_the_queue_and_settle_from_either_side() {
            use crate::hr_actions::HR_ADVISOR_ACTION;
            let fake = Fake::default();
            let core = core(&fake);
            core.hr().hr_create_organization("Maple", None).unwrap();
            core.sync().unwrap();
            let propose = |title: &str| {
                fake.0.lock().unwrap().advisor_extra = Some(json!({
                    "route": {"responseMode": "hr", "actionsAllowed": true},
                    "proposedActions": [
                        {"toolId": "tasks.create", "summary": "Add a task",
                         "params": {"title": title}},
                        // Reads stay on their card.
                        {"toolId": "tasks.list", "summary": "List tasks", "params": {}}
                    ]
                }));
            };
            // Off: the card only.
            core.agent_set_level("off").unwrap();
            propose("Post the poster");
            core.hr().hr_advisor_send(None, "Add a task", "en").unwrap();
            assert_eq!(core.agent_proposals().unwrap().len(), 0);
            core.agent_set_level("suggest").unwrap();
            let r = core.hr().hr_advisor_send(None, "Add a task", "en").unwrap();
            let ps = core.agent_proposals().unwrap();
            assert_eq!(ps.len(), 1);
            assert_eq!(
                (ps[0].kind.as_str(), ps[0].action.as_str()),
                ("record", HR_ADVISOR_ACTION)
            );
            // Confirmed on its card: done in the queue too.
            core.hr()
                .hr_run_action("tasks.create", &r.actions[0].params, "en", "2026-11-23")
                .unwrap();
            assert_eq!(core.agent_proposals().unwrap().len(), 0);
            assert_eq!(core.agent_log(10).unwrap()[0].state, "done");
            // Another, approved from the queue: the same write.
            propose("Order the first-aid kit");
            core.hr()
                .hr_advisor_send(None, "And the kit", "en")
                .unwrap();
            let p = core.agent_proposals().unwrap().remove(0);
            assert_eq!(core.agent_approve(&p.id).unwrap().state, "done");
            assert!(
                core.hr()
                    .hr_tasks()
                    .unwrap()
                    .iter()
                    .any(|t| t.title == "Order the first-aid kit")
            );
        }

        #[test]
        fn an_advisor_proposal_keeps_its_origin_after_workspace_switching() {
            let fake = Fake::default();
            let core = core(&fake);
            core.hr().hr_create_organization("Maple", None).unwrap();
            core.sync().unwrap();
            let maple = core
                .hr()
                .hr_active_membership()
                .unwrap()
                .unwrap()
                .organization_id;
            let zinc = Uuid::new_v4().to_string();
            fake.0
                .lock()
                .unwrap()
                .orgs
                .push((zinc.clone(), "Zinc".into()));
            core.hr().hr_door().unwrap();
            let propose = |title: &str| {
                fake.0.lock().unwrap().advisor_extra = Some(json!({
                    "route": {"responseMode": "hr", "actionsAllowed": true},
                    "proposedActions": [
                        {"toolId": "tasks.create", "summary": "Add a task",
                         "params": {"title": title}}
                    ]
                }));
                core.hr()
                    .hr_advisor_send(None, "Add a task", "en")
                    .unwrap()
                    .actions[0]
                    .params
                    .clone()
            };
            let first = propose("Maple first");
            let altered = propose("Maple second");
            core.hr().set_hr_active_organization(&zinc).unwrap();

            core.hr()
                .hr_run_action("tasks.create", &first, "en", "2026-11-23")
                .unwrap();
            let mut wire: Value = serde_json::from_str(&altered).unwrap();
            wire["__serverOrganizationId"] = json!(zinc);
            assert!(matches!(
                core.hr()
                    .hr_run_action("tasks.create", &wire.to_string(), "en", "2026-11-23"),
                Err(CoreError::Rejected(c)) if c == "not_found"
            ));

            let fake = fake.0.lock().unwrap();
            let rows = &fake.tables["compliance_tasks"];
            assert!(
                rows.values()
                    .any(|row| row["organization_id"] == maple && row["title"] == "Maple first")
            );
            assert!(!rows.values().any(|row| row["title"] == "Maple second"));
        }

        #[test]
        fn a_declined_advisor_proposal_withdraws_its_server_identity() {
            let fake = Fake::default();
            let core = core(&fake);
            core.hr().hr_create_organization("Maple", None).unwrap();
            core.sync().unwrap();
            fake.0.lock().unwrap().advisor_extra = Some(json!({
                "route": {"responseMode": "hr", "actionsAllowed": true},
                "proposedActions": [
                    {"toolId": "tasks.create", "summary": "Add a task",
                     "params": {"title": "Post the poster"}}
                ]
            }));
            core.agent_set_level("suggest").unwrap();
            core.hr().hr_advisor_send(None, "Add a task", "en").unwrap();
            let proposal = core.agent_proposals().unwrap().remove(0);

            core.agent_decline(&proposal.id).unwrap();

            let fake = fake.0.lock().unwrap();
            assert_eq!(fake.agent_withdrawals.len(), 1);
            assert!(
                !fake
                    .tables
                    .get("compliance_tasks")
                    .is_some_and(|rows| rows.values().any(|row| row["title"] == "Post the poster"))
            );
        }

        #[test]
        fn an_answers_writes_are_one_plan_run_in_order_and_undone() {
            use crate::hr_actions::{HR_ADVISOR_ACTION, HR_ADVISOR_PLAN};
            let fake = Fake::default();
            let core = core(&fake);
            core.hr().hr_create_organization("Maple", None).unwrap();
            core.sync().unwrap();
            core.hr()
                .hr_save_task(HrTask {
                    title: "Prepare payroll".into(),
                    category: "general".into(),
                    priority: "medium".into(),
                    status: "open".into(),
                    ..HrTask::default()
                })
                .unwrap();
            core.sync().unwrap();
            fake.0.lock().unwrap().advisor_extra = Some(json!({
                "route": {"responseMode": "hr", "actionsAllowed": true},
                "proposedActions": [
                    {"toolId": "tasks.complete", "summary": "Mark payroll preparation done",
                     "params": {"title": "Prepare payroll"}},
                    {"toolId": "tasks.create", "summary": "Add Bea's welcome task",
                     "params": {"title": "Welcome Bea", "dueDate": "2026-12-07"}}
                ]
            }));
            core.agent_set_level("prepare").unwrap();
            let r = core
                .hr()
                .hr_advisor_send(None, "Onboard Bea next Monday", "en")
                .unwrap();
            assert_eq!(r.actions.len(), 2);
            let ps = core.agent_proposals().unwrap();
            assert_eq!(ps.len(), 1);
            let plan = &ps[0];
            assert_eq!(
                (
                    plan.kind.as_str(),
                    plan.action.as_str(),
                    plan.origin.as_str()
                ),
                ("record", HR_ADVISOR_PLAN, "chat")
            );
            assert_eq!(plan.args, ["2"]);
            assert_eq!(plan.steps.len(), 2);
            assert!(plan.steps.iter().all(|s| s.action == HR_ADVISOR_ACTION));
            assert_eq!(plan.steps[1].args, ["Add Bea's welcome task"]);

            let done = core.agent_approve(&plan.id).unwrap();
            assert_eq!(done.state, "done");
            assert!(done.undoable);
            let tasks = core.hr().hr_tasks().unwrap();
            assert_eq!(
                tasks
                    .iter()
                    .find(|t| t.title == "Prepare payroll")
                    .unwrap()
                    .status,
                "completed"
            );
            let welcome = tasks.iter().find(|t| t.title == "Welcome Bea").unwrap();
            assert_eq!(welcome.status, "open");
            assert_eq!(welcome.due_date.as_deref(), Some("2026-12-07"));

            let back = core.agent_undo(&done.id).unwrap();
            assert_eq!(back.state, "undone");
            let tasks = core.hr().hr_tasks().unwrap();
            assert_eq!(
                tasks
                    .iter()
                    .find(|t| t.title == "Prepare payroll")
                    .unwrap()
                    .status,
                "open"
            );
            assert_eq!(
                tasks
                    .iter()
                    .find(|t| t.title == "Welcome Bea")
                    .unwrap()
                    .status,
                "cancelled"
            );
        }

        #[test]
        fn a_plan_stops_at_the_first_refusal_and_undoes_only_what_ran() {
            use crate::hr_actions::HR_ADVISOR_PLAN;
            let fake = Fake::default();
            let core = core(&fake);
            core.hr().hr_create_organization("Maple", None).unwrap();
            core.sync().unwrap();
            let gone = core
                .hr()
                .hr_save_task(HrTask {
                    title: "No such task".into(),
                    category: "general".into(),
                    priority: "medium".into(),
                    status: "open".into(),
                    ..HrTask::default()
                })
                .unwrap();
            core.sync().unwrap();
            fake.0.lock().unwrap().advisor_extra = Some(json!({
                "route": {"responseMode": "hr", "actionsAllowed": true},
                "proposedActions": [
                    {"toolId": "tasks.create", "summary": "Add the first task",
                     "params": {"title": "First task"}},
                    {"toolId": "tasks.complete", "summary": "Finish a task gone by approval",
                     "params": {"title": "No such task"}},
                    {"toolId": "tasks.create", "summary": "Add the third task",
                     "params": {"title": "Third task"}}
                ]
            }));
            core.agent_set_level("prepare").unwrap();
            core.hr()
                .hr_advisor_send(None, "Do these together", "en")
                .unwrap();
            fake.0
                .lock()
                .unwrap()
                .tables
                .get_mut("compliance_tasks")
                .unwrap()
                .remove(&gone);
            let plan = core.agent_proposals().unwrap().remove(0);
            assert_eq!(plan.action, HR_ADVISOR_PLAN);
            assert_eq!(plan.steps.len(), 3);

            let done = core.agent_approve(&plan.id).unwrap();
            assert_eq!(done.state, "done");
            assert!(done.undoable);
            let tasks = core.hr().hr_tasks().unwrap();
            assert_eq!(
                tasks
                    .iter()
                    .find(|t| t.title == "First task")
                    .unwrap()
                    .status,
                "open"
            );
            assert!(!tasks.iter().any(|t| t.title == "Third task"));

            core.agent_undo(&done.id).unwrap();
            assert_eq!(
                core.hr()
                    .hr_tasks()
                    .unwrap()
                    .iter()
                    .find(|t| t.title == "First task")
                    .unwrap()
                    .status,
                "cancelled"
            );
        }

        #[test]
        fn a_partial_plan_keeps_external_facts_and_undoes_only_reversible_steps() {
            use crate::hr_actions::HR_ADVISOR_PLAN;
            let fake = Fake::default();
            let core = core(&fake);
            core.hr().hr_create_organization("Maple", None).unwrap();
            let org = core
                .hr()
                .hr_active_membership()
                .unwrap()
                .unwrap()
                .organization_id;
            fake.0
                .lock()
                .unwrap()
                .tables
                .entry("hr_generated_documents".into())
                .or_default()
                .insert(
                    "22222222-2222-4222-8222-222222222222".into(),
                    json!({"id":"22222222-2222-4222-8222-222222222222","organization_id":org,"ref":"DOC-1","title_en":"Offer","title_fr":"Offre","status":"approved","signature_status":"not_sent","current_version":1}),
                );
            let gone = core
                .hr()
                .hr_save_task(HrTask {
                    title: "Gone before approval".into(),
                    category: "general".into(),
                    priority: "medium".into(),
                    status: "open".into(),
                    ..HrTask::default()
                })
                .unwrap();
            core.sync().unwrap();
            fake.0.lock().unwrap().advisor_extra = Some(json!({
                "route": {"responseMode": "hr", "actionsAllowed": true},
                "proposedActions": [
                    {"toolId": "documents.send_for_signature", "summary": "Send the offer",
                     "params": {"title": "Offer", "name": "Ada Lovelace", "email": "ada@example.ca"}},
                    {"toolId": "tasks.create", "summary": "Add the filing task",
                     "params": {"title": "File the signed offer"}},
                    {"toolId": "tasks.complete", "summary": "Finish a missing task",
                     "params": {"title": "Gone before approval"}},
                    {"toolId": "tasks.create", "summary": "Add a step that must not run",
                     "params": {"title": "Never reached"}}
                ]
            }));
            core.agent_set_level("prepare").unwrap();
            core.hr()
                .hr_advisor_send(None, "Send the offer and file it", "en")
                .unwrap();
            fake.0
                .lock()
                .unwrap()
                .tables
                .get_mut("compliance_tasks")
                .unwrap()
                .remove(&gone);
            let plan = core.agent_proposals().unwrap().remove(0);
            assert_eq!(plan.action, HR_ADVISOR_PLAN);

            let done = core.agent_approve(&plan.id).unwrap();
            assert_eq!(done.state, "done");
            assert!(done.undoable);
            {
                let server = fake.0.lock().unwrap();
                let doc = &server.tables["hr_generated_documents"]["22222222-2222-4222-8222-222222222222"];
                assert_eq!(doc["signature_status"], json!("sent"));
                let tasks = &server.tables["compliance_tasks"];
                assert!(
                    tasks
                        .values()
                        .any(|row| row["title"] == "File the signed offer")
                );
                assert!(!tasks.values().any(|row| row["title"] == "Never reached"));
            }

            core.agent_undo(&done.id).unwrap();
            let tasks = core.hr().hr_tasks().unwrap();
            assert_eq!(
                tasks
                    .iter()
                    .find(|t| t.title == "File the signed offer")
                    .unwrap()
                    .status,
                "cancelled"
            );
            let server = fake.0.lock().unwrap();
            let doc =
                &server.tables["hr_generated_documents"]["22222222-2222-4222-8222-222222222222"];
            assert_eq!(
                doc["signature_status"],
                json!("sent"),
                "the external signature request is evidence, not a reversible task write"
            );
        }

        #[allow(clippy::too_many_lines)] // the crash-recovery drill keeps each state transition explicit
        #[test]
        fn a_lost_signature_response_recovers_without_a_second_external_effect() {
            let fake = Fake::default();
            let core = core(&fake);
            core.hr().hr_create_organization("Maple", None).unwrap();
            let org = core
                .hr()
                .hr_active_membership()
                .unwrap()
                .unwrap()
                .organization_id;
            fake.0
                .lock()
                .unwrap()
                .tables
                .entry("hr_generated_documents".into())
                .or_default()
                .insert(
                    "22222222-2222-4222-8222-222222222222".into(),
                    json!({"id":"22222222-2222-4222-8222-222222222222","organization_id":org,"ref":"DOC-1","title_en":"Offer","title_fr":"Offre","status":"approved","signature_status":"not_sent","current_version":1}),
                );
            core.sync().unwrap();
            fake.0.lock().unwrap().advisor_extra = Some(json!({
                "route": {"responseMode": "hr", "actionsAllowed": true},
                "proposedActions": [
                    {"toolId": "documents.send_for_signature", "summary": "Send the offer",
                     "params": {"title": "Offer", "name": "Ada Lovelace", "email": "ada@example.ca"}},
                    {"toolId": "tasks.create", "summary": "Add the filing task",
                     "params": {"title": "File the signed offer"}}
                ]
            }));
            core.agent_set_level("prepare").unwrap();
            core.hr()
                .hr_advisor_send(None, "Send the offer and file it", "en")
                .unwrap();
            let plan = core.agent_proposals().unwrap().remove(0);
            let signature_proposal = {
                let server = fake.0.lock().unwrap();
                server
                    .agent_actions
                    .iter()
                    .find(|(_, (tool, _, _))| tool == "documents.send_for_signature")
                    .map(|(id, _)| id.clone())
                    .unwrap()
            };
            fake.0.lock().unwrap().drop_signature_response_for = Some(signature_proposal);

            assert!(matches!(
                core.agent_approve(&plan.id),
                Err(CoreError::Offline)
            ));
            assert!(
                core.agent_proposals()
                    .unwrap()
                    .iter()
                    .any(|p| p.id == plan.id),
                "an uncertain execution stays pending for recovery"
            );
            let attempted: bool = core
                .db()
                .conn
                .query_row(
                    "SELECT apply_attempted_at IS NOT NULL FROM agent_proposals WHERE id = ?1",
                    [plan.id.as_str()],
                    |row| row.get(0),
                )
                .unwrap();
            assert!(attempted, "the approval attempt is durable across a crash");
            {
                let server = fake.0.lock().unwrap();
                let doc = &server.tables["hr_generated_documents"]["22222222-2222-4222-8222-222222222222"];
                assert_eq!(doc["signature_status"], json!("sent"));
                assert_eq!(server.signature_send_effects, 1);
                assert!(
                    !server
                        .tables
                        .get("compliance_tasks")
                        .into_iter()
                        .flat_map(|rows| rows.values())
                        .any(|row| row["title"] == "File the signed offer")
                );
            }

            assert!(
                matches!(
                    core.agent_decline(&plan.id),
                    Err(CoreError::Rejected(refusal)) if refusal == "not_pending"
                ),
                "a decline must not hide an uncertain executing server proposal"
            );
            assert!(
                core.agent_proposals()
                    .unwrap()
                    .iter()
                    .any(|p| p.id == plan.id),
                "the refused decline leaves the proposal pending for recovery"
            );
            core.agent_set_level("suggest").unwrap();
            assert!(
                core.agent_proposals()
                    .unwrap()
                    .iter()
                    .any(|p| p.id == plan.id),
                "leaving prepare must not withdraw an uncertain execution"
            );
            core.agent_set_level("prepare").unwrap();
            assert!(
                matches!(
                    core.agent_later(&plan.id, 1),
                    Err(CoreError::Rejected(refusal)) if refusal == "execution_uncertain"
                ),
                "Later must not hide an uncertain execution"
            );
            core.db()
                .conn
                .execute(
                    "UPDATE agent_proposals SET expires_at = '2000-01-01T00:00:00Z' WHERE id = ?1",
                    [plan.id.as_str()],
                )
                .unwrap();

            let done = core.agent_approve(&plan.id).unwrap();
            assert_eq!(done.state, "done");
            let server = fake.0.lock().unwrap();
            assert_eq!(
                server.signature_send_effects, 1,
                "exact recovery reconciles the envelope instead of sending again"
            );
            assert!(
                server.tables["compliance_tasks"]
                    .values()
                    .any(|row| row["title"] == "File the signed offer")
            );
        }

        #[test]
        fn an_execution_in_progress_answer_stays_pending_for_exact_retry() {
            let fake = Fake::default();
            let core = core(&fake);
            core.hr().hr_create_organization("Maple", None).unwrap();
            core.sync().unwrap();
            fake.0.lock().unwrap().advisor_extra = Some(json!({
                "route": {"responseMode": "hr", "actionsAllowed": true},
                "proposedActions": [
                    {"toolId": "tasks.create", "summary": "Add a task",
                     "params": {"title": "Post the poster"}}
                ]
            }));
            core.agent_set_level("prepare").unwrap();
            core.hr().hr_advisor_send(None, "Add a task", "en").unwrap();
            let proposal = core.agent_proposals().unwrap().remove(0);
            let server_proposal = fake
                .0
                .lock()
                .unwrap()
                .agent_actions
                .keys()
                .next()
                .cloned()
                .unwrap();
            fake.0.lock().unwrap().hold_execution_for = Some(server_proposal.clone());

            assert!(
                matches!(
                    core.agent_approve(&proposal.id),
                    Err(CoreError::Server(state)) if state == "execution_in_progress"
                ),
                "an in-progress execution is uncertain, not a terminal refusal"
            );
            assert!(
                core.agent_proposals()
                    .unwrap()
                    .iter()
                    .any(|p| p.id == proposal.id),
                "the proposal remains pending for exact retry"
            );

            fake.0.lock().unwrap().hold_execution_for = None;
            let done = core.agent_approve(&proposal.id).unwrap();
            assert_eq!(done.state, "done");
            assert!(
                fake.0.lock().unwrap().tables["compliance_tasks"]
                    .values()
                    .any(|row| row["title"] == "Post the poster")
            );
        }

        #[test]
        fn revoked_membership_erases_cached_rows_queued_writes_and_proposals() {
            let fake = Fake::default();
            let core = seeded(&fake);
            let org = core
                .hr()
                .hr_active_membership()
                .unwrap()
                .unwrap()
                .organization_id;
            core.agent_set_level("prepare").unwrap();
            core.agent_run_at(at("2026-12-01")).unwrap();
            let proposals_before: i64 = core
                .db()
                .conn
                .query_row(
                    "SELECT COUNT(*) FROM agent_proposals WHERE organization_id = ?1",
                    [&org],
                    |row| row.get(0),
                )
                .unwrap();
            assert!(proposals_before > 0);
            assert_ne!(core.db().records(Kind::Task, &org).unwrap().len(), 0);
            assert_eq!(
                core.db()
                    .conn
                    .execute(
                        "INSERT INTO agent_proposals
                           (id, kind, action, dedupe, state, created_at, expires_at, decided_at, organization_id)
                         SELECT 'revocation-log', kind, action, dedupe || '-log', 'done',
                                created_at, expires_at, created_at, organization_id
                         FROM agent_proposals WHERE organization_id = ?1 LIMIT 1",
                        [&org],
                    )
                    .unwrap(),
                1
            );
            assert_ne!(core.agent_log(10).unwrap().len(), 0);

            fake.0.lock().unwrap().orgs.clear();
            core.sync().unwrap();

            assert_eq!(core.hr().hr_memberships().unwrap().len(), 0);
            assert_eq!(core.db().records(Kind::Task, &org).unwrap().len(), 0);
            assert_eq!(core.hr().hr_tasks().unwrap().len(), 0);
            let proposals_after: i64 = core
                .db()
                .conn
                .query_row(
                    "SELECT COUNT(*) FROM agent_proposals WHERE organization_id = ?1",
                    [&org],
                    |row| row.get(0),
                )
                .unwrap();
            assert_eq!(proposals_after, 0);
            assert_eq!(core.agent_log(10).unwrap().len(), 0);
            assert!(
                fake.0
                    .lock()
                    .unwrap()
                    .tables
                    .get("compliance_tasks")
                    .is_none_or(std::collections::BTreeMap::is_empty),
                "a queued write must not reach the server after membership revocation"
            );
        }

        #[test]
        fn the_organizations_ceiling_lowers_every_members_assistant() {
            use crate::agent::AgentCap;
            use crate::hr_actions::HR_ADVISOR_ACTION;
            let cap = |kind: &str, level: &str| AgentCap {
                kind: kind.into(),
                level: level.into(),
            };
            let fake = Fake::default();
            let core = core(&fake);
            core.hr().hr_create_organization("Maple", None).unwrap();
            core.sync().unwrap();
            core.agent_set_level("prepare").unwrap();
            // A record the advisor proposed waits in the queue.
            fake.0.lock().unwrap().advisor_extra = Some(json!({
                "route": {"responseMode": "hr", "actionsAllowed": true},
                "proposedActions": [{"toolId": "tasks.create", "summary": "Add a task",
                                     "params": {"title": "Post the poster"}}]
            }));
            core.hr().hr_advisor_send(None, "Add a task", "en").unwrap();
            let waiting = core.agent_proposals().unwrap().remove(0);
            core.agent_set_act("organize", true).unwrap();

            // Unknown names are refused; a level at the kind's own ceiling
            // changes nothing and is not kept.
            assert!(
                core.hr()
                    .hr_set_agent_ceiling(&[cap("spend", "off")])
                    .is_err()
            );
            assert!(
                core.hr()
                    .hr_set_agent_ceiling(&[cap("send", "always")])
                    .is_err()
            );
            let set = core
                .hr()
                .hr_set_agent_ceiling(&[
                    cap("record", "off"),
                    cap("organize", "prepare"),
                    cap("money", "prepare"),
                ])
                .unwrap();
            assert_eq!(set, vec![cap("organize", "prepare"), cap("record", "off")]);
            assert_eq!(core.agent_settings().unwrap().org_caps, set);

            // Off: withdrawn, not approvable, not proposed again.
            assert_eq!(core.agent_proposals().unwrap().len(), 0);
            assert!(matches!(
                core.agent_approve(&waiting.id),
                Err(CoreError::Rejected(c)) if c == "org_ceiling"
            ));
            core.hr().hr_advisor_send(None, "Add a task", "en").unwrap();
            assert!(
                core.agent_proposals()
                    .unwrap()
                    .iter()
                    .all(|p| p.action != HR_ADVISOR_ACTION)
            );
            // Lowered below acting: the person's choice stays, the effect stops.
            assert_eq!(
                core.agent_effective("organize").unwrap(),
                crate::agent::Level::Prepare
            );
            assert!(matches!(
                core.agent_set_act("draft", false).map(|s| s.act),
                Ok(a) if a == vec!["organize".to_owned()]
            ));
            assert!(matches!(
                core.agent_set_act("organize", true),
                Err(CoreError::Rejected(c)) if c == "org_ceiling"
            ));
            assert_eq!(
                core.agent_effective("record").unwrap(),
                crate::agent::Level::Off
            );
            // Synced with the organization's settings.
            core.sync().unwrap();
            assert_eq!(core.hr().hr_agent_ceiling().unwrap(), set);
            let org = fake.0.lock().unwrap().orgs[0].0.clone();
            assert_eq!(
                fake.0.lock().unwrap().tables["organizations"][&org]["agent_ceiling"],
                json!({"organize": "prepare", "record": "off"})
            );
            // Lifted: back to the person's own choices.
            core.hr().hr_set_agent_ceiling(&[]).unwrap();
            assert_eq!(
                core.agent_effective("organize").unwrap(),
                crate::agent::Level::Act
            );
        }

        #[test]
        fn a_consultant_outside_compliance_gets_no_proposals() {
            let fake = Fake::default();
            let core = seeded(&fake);
            core.sync().unwrap();
            let org = fake.0.lock().unwrap().orgs[0].0.clone();
            core.db()
                .replace_memberships(&[HrMembership {
                    organization_id: org,
                    organization_name: "Maple".into(),
                    role: HrRole::Consultant,
                    granted_modules: vec!["cases".into()],
                    access_expires_at: None,
                }])
                .unwrap();
            core.agent_set_level("prepare").unwrap();
            assert_eq!(core.agent_run_at(at("2026-12-01")).unwrap().proposed, 0);
        }
    }
}

//! Dutiva HR's product surface (ADR-0031): organization, records, documents,
//! hiring, analytics, compliance, support, Advisor, and shared
//! account/sync/assistant services. It adapts the owned `dutiva_core::HrCore`;
//! no rule lives here.

use crate::api::core::{
    AgentCap, AgentProposal, AgentRun, AgentSettings, Failure, FailureKind, SyncResult,
};
use flutter_rust_bridge::frb;
use std::path::Path;

/// Dutiva HR: an estimate of statutory termination pay in lieu of notice
/// (ADR-0019). Severance is separate; common-law notice may be higher.
#[derive(Debug, Clone)]
pub struct HrTerminationPay {
    pub weeks: u32,
    pub weekly_wage: String,
    pub pay: String,
}

/// Dutiva HR: an estimate of one week's statutory overtime pay.
#[derive(Debug, Clone)]
pub struct HrOvertimePay {
    pub hours: String,
    pub threshold: String,
    pub rate: String,
    pub pay: String,
}

#[cfg(feature = "hr")]
pub(crate) fn hr_termination(p: dutiva_core::hr::TerminationPay) -> HrTerminationPay {
    HrTerminationPay {
        weeks: p.weeks,
        weekly_wage: p.weekly_wage,
        pay: p.pay,
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_overtime(p: dutiva_core::hr::OvertimePay) -> HrOvertimePay {
    HrOvertimePay {
        hours: p.hours,
        threshold: p.threshold,
        rate: p.rate,
        pay: p.pay,
    }
}

// ── statutory estimates (HR, ADR-0019): pure rules, no store ──────

// ------------------------------------------------- Dutiva HR's workspace
// ADR-0020: the member's organizations, the door, and the organization's
// records. Plain structs mirroring `dutiva_core::hr_work`; no rule here.

/// One organization the member belongs to.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrMembership {
    /// The organization's id.
    pub organization_id: String,
    /// The organization's name.
    pub organization_name: String,
    /// The member's role (`owner`, `admin`, `manager`, `professional`,
    /// `member`, `consultant`, `viewer`).
    pub role: String,
    /// `granted_modules` as the server holds it.
    pub granted_modules: Vec<String>,
    /// When the member's access ends (RFC 3339), if it does.
    pub access_expires_at: Option<String>,
    /// Whether this member may change the organization's records.
    pub writes: bool,
    /// The HR modules this member may open, in the navigation's order.
    pub modules: Vec<String>,
}

/// Where the door leaves the member: in their organizations, or with
/// none yet (they create one).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDoor {
    /// Signed in, in no organization yet.
    pub needs_organization: bool,
    /// The organizations they belong to.
    pub memberships: Vec<HrMembership>,
}

/// A person on the team.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct HrPerson {
    /// The person's id (empty for a new one).
    pub id: String,
    /// The person's name.
    pub name: String,
    /// The person's job title.
    pub title: Option<String>,
    /// The person's work email.
    pub email: Option<String>,
    /// A phone number.
    pub phone: Option<String>,
    /// Their department.
    pub department: Option<String>,
    /// `full_time`, `part_time`, `contract` or `intern`.
    pub employment_type: Option<String>,
    /// The jurisdiction whose rules apply (`Ontario`, `Quebec`…).
    pub jurisdiction: String,
    /// `YYYY-MM-DD`.
    pub start_date: Option<String>,
    /// When probation ends (`YYYY-MM-DD`).
    pub probation_end_date: Option<String>,
    /// When employment ended (`YYYY-MM-DD`).
    pub termination_date: Option<String>,
    /// `active`, `on_leave` or `terminated`.
    pub status: String,
    /// Who they report to (a person's id).
    pub manager_id: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

/// A case.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct HrCase {
    /// The case's id (empty for a new one).
    pub id: String,
    /// The case's title.
    pub title: String,
    /// `Termination`, `Performance`, `Accommodation` or `Onboarding`.
    pub case_type: String,
    /// The person the case is about, if any.
    pub employee_id: Option<String>,
    /// The jurisdiction whose rules apply.
    pub jurisdiction: String,
    /// `open`, `in_review` or `resolved`.
    pub status: String,
    /// When it is due (`YYYY-MM-DD`).
    pub due_date: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

/// A note on a case.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrCaseNote {
    /// The note's id.
    pub id: String,
    /// The case it belongs to.
    pub case_id: String,
    /// The note.
    pub body: String,
    /// Who wrote it (a user id).
    pub created_by: Option<String>,
    /// When it was written (RFC 3339).
    pub created_at: Option<String>,
    /// Not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "hr")]
pub(crate) fn hr_membership(m: dutiva_core::hr_work::HrMembership) -> HrMembership {
    HrMembership {
        writes: m.writes(),
        modules: m
            .modules()
            .into_iter()
            .map(|x| x.code().to_owned())
            .collect(),
        role: m.role.code().to_owned(),
        organization_id: m.organization_id,
        organization_name: m.organization_name,
        granted_modules: m.granted_modules,
        access_expires_at: m.access_expires_at,
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_door(d: dutiva_core::hr_work::HrDoor) -> HrDoor {
    match d {
        dutiva_core::hr_work::HrDoor::Member(m) => HrDoor {
            needs_organization: false,
            memberships: m.into_iter().map(hr_membership).collect(),
        },
        dutiva_core::hr_work::HrDoor::NeedsOrganization => HrDoor {
            needs_organization: true,
            memberships: Vec::new(),
        },
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_person_out(p: dutiva_core::hr_work::HrPerson) -> HrPerson {
    HrPerson {
        id: p.id,
        name: p.name,
        title: p.title,
        email: p.email,
        phone: p.phone,
        department: p.department,
        employment_type: p.employment_type,
        jurisdiction: p.jurisdiction,
        start_date: p.start_date,
        probation_end_date: p.probation_end_date,
        termination_date: p.termination_date,
        status: p.status,
        manager_id: p.manager_id,
        created_at: p.created_at,
        pending_sync: p.sync.pending,
        sync_error: p.sync.error,
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_person_in(p: HrPerson) -> dutiva_core::hr_work::HrPerson {
    dutiva_core::hr_work::HrPerson {
        id: p.id,
        name: p.name,
        title: p.title,
        email: p.email,
        phone: p.phone,
        department: p.department,
        employment_type: p.employment_type,
        jurisdiction: p.jurisdiction,
        start_date: p.start_date,
        probation_end_date: p.probation_end_date,
        termination_date: p.termination_date,
        status: p.status,
        manager_id: p.manager_id,
        created_at: p.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_case_out(c: dutiva_core::hr_work::HrCase) -> HrCase {
    HrCase {
        id: c.id,
        title: c.title,
        case_type: c.case_type,
        employee_id: c.employee_id,
        jurisdiction: c.jurisdiction,
        status: c.status,
        due_date: c.due_date,
        created_at: c.created_at,
        pending_sync: c.sync.pending,
        sync_error: c.sync.error,
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_case_in(c: HrCase) -> dutiva_core::hr_work::HrCase {
    dutiva_core::hr_work::HrCase {
        id: c.id,
        title: c.title,
        case_type: c.case_type,
        employee_id: c.employee_id,
        jurisdiction: c.jurisdiction,
        status: c.status,
        due_date: c.due_date,
        created_at: c.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_note_out(n: dutiva_core::hr_work::HrCaseNote) -> HrCaseNote {
    HrCaseNote {
        id: n.id,
        case_id: n.case_id,
        body: n.body,
        created_by: n.created_by,
        created_at: n.created_at,
        pending_sync: n.sync.pending,
        sync_error: n.sync.error,
    }
}

// ------------------------------------------- HR tasks, policies, compliance

/// A task.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct HrTask {
    /// The task's id (empty for a new one).
    pub id: String,
    /// What to do.
    pub title: String,
    /// More about it.
    pub description: Option<String>,
    /// The jurisdiction it concerns.
    pub jurisdiction: Option<String>,
    /// `general`, `document`, `onboarding`, `policy`, `law_update`, `renewal`, `signature` or `review`.
    pub category: String,
    /// `low`, `medium`, `high` or `critical`.
    pub priority: String,
    /// `open`, `in_progress`, `blocked`, `completed` or `cancelled`.
    pub status: String,
    /// When it is due (`YYYY-MM-DD`).
    pub due_date: Option<String>,
    /// When it was completed (RFC 3339).
    pub completed_at: Option<String>,
    /// What made it, if anything did; read only.
    pub linked_kind: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

/// A policy.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct HrPolicy {
    /// The policy's id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// `up_to_date`, `needs_review` or `missing`.
    pub status: String,
    /// When it was last reviewed (`YYYY-MM-DD`).
    pub last_reviewed: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

/// A compliance finding.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct HrFinding {
    /// The finding's id (empty for a new one).
    pub id: String,
    /// What was found.
    pub title: String,
    /// More about it.
    pub description: Option<String>,
    /// What to do about it.
    pub recommendation: Option<String>,
    /// `info`, `low`, `medium`, `high` or `critical`.
    pub severity: String,
    /// The area it falls in.
    pub category: String,
    /// `open`, `accepted`, `in_progress`, `resolved` or `dismissed`.
    pub status: String,
    /// When it was resolved or dismissed (RFC 3339).
    pub resolved_at: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

/// A recurring legal obligation.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct HrObligation {
    /// The obligation's id (empty for a new one).
    pub id: String,
    /// What is owed.
    pub title: String,
    /// The area it falls in.
    pub area: Option<String>,
    /// The jurisdiction it comes from.
    pub jurisdiction: Option<String>,
    /// When it is next due (`YYYY-MM-DD`).
    pub due_on: Option<String>,
    /// How often it comes back, in words.
    pub recurrence: Option<String>,
    /// Who owns it, by name.
    pub owner_name: Option<String>,
    /// `ok`, `in_progress` or `needs_evidence`.
    pub status: String,
    /// The evidence, in words.
    pub evidence: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "hr")]
pub(crate) fn hr_task_out(x: dutiva_core::hr_compliance::HrTask) -> HrTask {
    HrTask {
        id: x.id,
        title: x.title,
        description: x.description,
        jurisdiction: x.jurisdiction,
        category: x.category,
        priority: x.priority,
        status: x.status,
        due_date: x.due_date,
        completed_at: x.completed_at,
        linked_kind: x.linked_kind,
        created_at: x.created_at,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}
#[cfg(feature = "hr")]
pub(crate) fn hr_task_in(x: HrTask) -> dutiva_core::hr_compliance::HrTask {
    dutiva_core::hr_compliance::HrTask {
        id: x.id,
        title: x.title,
        description: x.description,
        jurisdiction: x.jurisdiction,
        category: x.category,
        priority: x.priority,
        status: x.status,
        due_date: x.due_date,
        completed_at: x.completed_at,
        linked_kind: x.linked_kind,
        created_at: x.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_policy_out(x: dutiva_core::hr_compliance::HrPolicy) -> HrPolicy {
    HrPolicy {
        id: x.id,
        name: x.name,
        status: x.status,
        last_reviewed: x.last_reviewed,
        created_at: x.created_at,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}
#[cfg(feature = "hr")]
pub(crate) fn hr_policy_in(x: HrPolicy) -> dutiva_core::hr_compliance::HrPolicy {
    dutiva_core::hr_compliance::HrPolicy {
        id: x.id,
        name: x.name,
        status: x.status,
        last_reviewed: x.last_reviewed,
        created_at: x.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_finding_out(x: dutiva_core::hr_compliance::HrFinding) -> HrFinding {
    HrFinding {
        id: x.id,
        title: x.title,
        description: x.description,
        recommendation: x.recommendation,
        severity: x.severity,
        category: x.category,
        status: x.status,
        resolved_at: x.resolved_at,
        created_at: x.created_at,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}
#[cfg(feature = "hr")]
pub(crate) fn hr_finding_in(x: HrFinding) -> dutiva_core::hr_compliance::HrFinding {
    dutiva_core::hr_compliance::HrFinding {
        id: x.id,
        title: x.title,
        description: x.description,
        recommendation: x.recommendation,
        severity: x.severity,
        category: x.category,
        status: x.status,
        resolved_at: x.resolved_at,
        created_at: x.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_obligation_out(x: dutiva_core::hr_compliance::HrObligation) -> HrObligation {
    HrObligation {
        id: x.id,
        title: x.title,
        area: x.area,
        jurisdiction: x.jurisdiction,
        due_on: x.due_on,
        recurrence: x.recurrence,
        owner_name: x.owner_name,
        status: x.status,
        evidence: x.evidence,
        created_at: x.created_at,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}
#[cfg(feature = "hr")]
pub(crate) fn hr_obligation_in(x: HrObligation) -> dutiva_core::hr_compliance::HrObligation {
    dutiva_core::hr_compliance::HrObligation {
        id: x.id,
        title: x.title,
        area: x.area,
        jurisdiction: x.jurisdiction,
        due_on: x.due_on,
        recurrence: x.recurrence,
        owner_name: x.owner_name,
        status: x.status,
        evidence: x.evidence,
        created_at: x.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

// ------------------------------------------- The Advisor (ADR-0021)

// --------------------------------------- HR documents (ADR-0020, decision 8)

// ---------------------------------------- HR workflows and knowledge (ADR-0020)

// ------------------------------------------- HR schema-driven records (ADR-0020)

// ------------------------------------------------ HR settings (ADR-0020)

// ------------------------------------- HR export, support, memory (ADR-0020)

// ------------------------------------------------- HR analytics (ADR-0020)

/// One item that needs attention.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAttention {
    /// `task`, `case`, `obligation`, `certification` or `document`.
    pub kind: String,
    /// The record's id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// The person it concerns.
    pub person_id: Option<String>,
    /// That person's name.
    pub person_name: Option<String>,
    /// Its jurisdiction.
    pub jurisdiction: Option<String>,
    /// When it is due.
    pub due: String,
    /// Days until then; negative when overdue.
    pub days: i32,
    /// `overdue`, `due_soon` or `upcoming`.
    pub status: String,
}

/// An open case and its age.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAgedCase {
    /// The case's id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// Whole days open.
    pub days: i32,
}

/// A probation ending soon.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrMilestone {
    /// The person.
    pub person_id: String,
    /// Their name.
    pub name: String,
    /// Their title.
    pub title: Option<String>,
    /// Their jurisdiction.
    pub jurisdiction: String,
    /// When it ends.
    pub ends: String,
    /// Days left.
    pub days_left: i32,
    /// An open review task exists.
    pub review_task: bool,
}

/// Everything the analytics page shows.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAnalytics {
    /// The score now.
    pub score: Option<u32>,
    /// Held at the ceiling.
    pub capped: bool,
    /// The score's last six months.
    pub score_history: Vec<HrMonthPoint>,
    /// The change since the window's first month.
    pub score_delta: Option<i32>,
    /// The items shown, at most five.
    pub attention: Vec<HrAttention>,
    /// All items that need attention.
    pub attention_total: u32,
    /// People active or on leave.
    pub active: u32,
    /// By jurisdiction.
    pub headcount: Vec<HrCount>,
    /// The headcount's last six months.
    pub headcount_history: Vec<HrMonthPoint>,
    /// Open cases, oldest first.
    pub open_cases: Vec<HrAgedCase>,
    /// Their average age in days.
    pub case_average_days: i32,
    /// Certifications and training.
    pub certifications: HrExpiries,
    /// Documents.
    pub documents: HrExpiries,
    /// Anyone has a probation end date.
    pub has_probation_dates: bool,
    /// Probations ending within 30 days.
    pub milestones: Vec<HrMilestone>,
    /// Who is on leave now.
    pub on_leave: Vec<HrLeaveNow>,
    /// Turnover, in tenths of a percent.
    pub turnover_tenths: Option<u32>,
    /// Its change since last month, in tenths.
    pub turnover_delta_tenths: Option<i32>,
}

#[cfg(feature = "hr")]
fn hr_attention_out(x: dutiva_core::hr_analytics::HrAttention) -> HrAttention {
    HrAttention {
        kind: x.kind,
        id: x.id,
        title: x.title,
        person_id: x.person_id,
        person_name: x.person_name,
        jurisdiction: x.jurisdiction,
        due: x.due,
        days: i32::try_from(x.days).unwrap_or(i32::MAX),
        status: x.status,
    }
}

#[cfg(feature = "hr")]
fn hr_aged_case_out(x: dutiva_core::hr_analytics::HrAgedCase) -> HrAgedCase {
    HrAgedCase {
        id: x.id,
        title: x.title,
        days: i32::try_from(x.days).unwrap_or(i32::MAX),
    }
}

#[cfg(feature = "hr")]
fn hr_milestone_out(x: dutiva_core::hr_analytics::HrMilestone) -> HrMilestone {
    HrMilestone {
        person_id: x.person_id,
        name: x.name,
        title: x.title,
        jurisdiction: x.jurisdiction,
        ends: x.ends,
        days_left: i32::try_from(x.days_left).unwrap_or(i32::MAX),
        review_task: x.review_task,
    }
}

#[cfg(feature = "hr")]
pub(crate) fn hr_analytics_out(x: dutiva_core::hr_analytics::HrAnalytics) -> HrAnalytics {
    HrAnalytics {
        score: x.score,
        capped: x.capped,
        score_history: x.score_history,
        score_delta: x.score_delta.and_then(|v| i32::try_from(v).ok()),
        attention: x.attention.into_iter().map(hr_attention_out).collect(),
        attention_total: x.attention_total,
        active: x.active,
        headcount: x.headcount,
        headcount_history: x.headcount_history,
        open_cases: x.open_cases.into_iter().map(hr_aged_case_out).collect(),
        case_average_days: i32::try_from(x.case_average_days).unwrap_or(i32::MAX),
        certifications: x.certifications,
        documents: x.documents,
        has_probation_dates: x.has_probation_dates,
        milestones: x.milestones.into_iter().map(hr_milestone_out).collect(),
        on_leave: x.on_leave,
        turnover_tenths: x.turnover_tenths,
        turnover_delta_tenths: x.turnover_delta_tenths.and_then(|v| i32::try_from(v).ok()),
    }
}

pub use dutiva_types::hr::{
    HrActionItem, HrActionOutcome, HrAdvisorMessage, HrAdvisorReply, HrAdvisorThread,
    HrAdvisorTurn, HrAnswer, HrAssessment, HrAttachment, HrAuthenticity, HrChatLine, HrClaim,
    HrClosingOrganization, HrCount, HrDataLine, HrDeadline, HrDocBlock, HrDocContext, HrDocEvent,
    HrDocument, HrDocumentDetail, HrExpiries, HrExpiry, HrExportFile, HrFieldSpec, HrFieldValue,
    HrFlowAnswered, HrFlowDomain, HrFlowOption, HrFlowRun, HrFlowStep, HrFlowSummary,
    HrFormulaLine, HrGenericRecord, HrGuide, HrGuideBlock, HrGuideNote, HrGuideSection,
    HrGuideSummary, HrInterview, HrInvitation, HrLawUpdate, HrLeaveNow, HrMemoryFact,
    HrModelProvider, HrModelRoute, HrMonthPoint, HrNewDocument, HrNotification, HrOrganization,
    HrOwnModel, HrProposedAction, HrQuestionOption, HrRecordSpec, HrRendered, HrScore,
    HrScoreComponent, HrScoreSnapshot, HrScreening, HrSegment, HrSigner, HrSigningPackage, HrSkill,
    HrTeamMember, HrTemplateCategory, HrTemplateQuestion, HrTemplateSummary, HrTicket,
    HrWorkSample,
};

/// One month's value.
#[frb(mirror(HrMonthPoint))]
pub struct _HrMonthPoint {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The value that month.
    pub value: u32,
}

/// A count under a key.
#[frb(mirror(HrCount))]
pub struct _HrCount {
    /// The key (a jurisdiction).
    pub key: String,
    /// How many.
    pub value: u32,
}

/// One dated expiry.
#[frb(mirror(HrExpiry))]
pub struct _HrExpiry {
    /// The record's id.
    pub id: String,
    /// What expires.
    pub name: String,
    /// Whose it is.
    pub person_id: Option<String>,
    /// Their name.
    pub person_name: Option<String>,
    /// Their jurisdiction.
    pub jurisdiction: Option<String>,
    /// When it expires (`YYYY-MM-DD`).
    pub expiry: String,
    /// Already expired.
    pub expired: bool,
}

/// Expiries in their buckets, soonest first.
#[frb(mirror(HrExpiries))]
pub struct _HrExpiries {
    /// Whether any record of the kind exists at all.
    pub has_records: bool,
    /// Expired.
    pub expired: u32,
    /// Within 30 days.
    pub within_30: u32,
    /// 31 to 60 days.
    pub within_60: u32,
    /// 61 to 90 days.
    pub within_90: u32,
    /// All of them, soonest first.
    pub rows: Vec<HrExpiry>,
}

/// Someone on leave now.
#[frb(mirror(HrLeaveNow))]
pub struct _HrLeaveNow {
    /// The leave's id; `None` for someone marked on leave with no record.
    pub id: Option<String>,
    /// The person.
    pub person_id: String,
    /// Their name.
    pub name: String,
    /// The leave's type, if there is a record.
    pub leave_type: Option<String>,
    /// A protected leave.
    pub protected: bool,
    /// When they are expected back (`YYYY-MM-DD`), if known.
    pub returns: Option<String>,
    /// Back within 14 days.
    pub imminent: bool,
}

/// One month of the score, as the server recorded it.
#[frb(mirror(HrScoreSnapshot))]
pub struct _HrScoreSnapshot {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The score, 0 to 100.
    pub score: u32,
    /// The organization's headcount that month, if known.
    pub headcount: Option<u32>,
}

/// One part of the score.
#[frb(mirror(HrScoreComponent))]
pub struct _HrScoreComponent {
    /// `policies`, `tasks`, `findings` or `obligations`.
    pub key: String,
    /// How many are done.
    pub done: u32,
    /// How many count.
    pub total: u32,
    /// The share done, 0 to 100; `None` when nothing counts.
    pub pct: Option<u32>,
}

/// HR's compliance score, computed on the device.
#[frb(mirror(HrScore))]
pub struct _HrScore {
    /// 0 to 100; `None` when no component has anything yet.
    pub score: Option<u32>,
    /// Held at the critical ceiling by an open critical finding.
    pub capped: bool,
    /// Open critical findings.
    pub open_critical: u32,
    /// Its parts, in order.
    pub components: Vec<HrScoreComponent>,
}

/// One of the member's notifications (`hr_workspace_notifications`).
#[frb(mirror(HrNotification))]
pub struct _HrNotification {
    /// Its id.
    pub id: String,
    /// What happened (`signing_completed`, `signing_declined`…).
    pub kind: String,
    /// The title in English.
    pub title_en: String,
    /// The title in French.
    pub title_fr: String,
    /// More, in English.
    pub body_en: Option<String>,
    /// More, in French.
    pub body_fr: Option<String>,
    /// When it was read (RFC 3339), if it was.
    pub read_at: Option<String>,
    /// When it came (RFC 3339).
    pub created_at: Option<String>,
}

/// An action the Advisor proposes, for the member to confirm.
#[frb(mirror(HrProposedAction))]
pub struct _HrProposedAction {
    /// The tool (`tasks.create`, `documents.approve`…).
    pub tool: String,
    /// What the card asks, in the member's language.
    pub summary: String,
    /// Its params as the server sent them (a JSON object); checked again
    /// when it runs.
    pub params: String,
    /// It changes the workspace (else it only reads).
    pub writes: bool,
    /// This member's role may run it; when not, the card says so and
    /// offers no confirm.
    pub allowed: bool,
}

/// One record an action touched or found.
#[frb(mirror(HrActionItem))]
pub struct _HrActionItem {
    /// Its name (a document's is its reference, a dash and its title).
    pub title: String,
    /// More about it: a task's due date, a message's status code, a
    /// document's status code, a template's category, who a document
    /// waits on, a signer's name and address.
    pub detail: Option<String>,
}

/// What running an action did.
#[frb(mirror(HrActionOutcome))]
pub struct _HrActionOutcome {
    /// `done`; `already` (it was so, nothing changed); `none` (a read
    /// found nothing).
    pub status: String,
    /// The record it changed, if one.
    pub entity_id: Option<String>,
    /// How many records a read found.
    pub count: u32,
    /// What it touched, or the first records a read found.
    pub items: Vec<HrActionItem>,
}

/// A model provider the Advisor's routes may use.
#[frb(mirror(HrModelProvider))]
pub struct _HrModelProvider {
    /// Its id.
    pub id: String,
    /// Its name as shown.
    pub name: String,
    /// `local`, `openai`… as the server records it.
    pub kind: String,
    /// Its OpenAI-compatible address, if any.
    pub base_url: Option<String>,
    /// Its key is an edge-function secret (its name; never the key).
    pub secret_name: Option<String>,
    /// In use.
    pub active: bool,
    /// What it accepts: `text`, `image`, `document`.
    pub modalities: Vec<String>,
}

/// One of the server's model routes (`advisor_chat`…).
#[frb(mirror(HrModelRoute))]
pub struct _HrModelRoute {
    /// Its id.
    pub id: String,
    /// Which call resolves it (`advisor_chat`).
    pub route_key: String,
    /// What it does (`chat`…).
    pub operation: String,
    /// The provider it points at.
    pub provider_id: Option<String>,
    /// The model it asks for.
    pub model_name: String,
    /// In use.
    pub active: bool,
    /// What it accepts.
    pub modalities: Vec<String>,
}

/// The organization's settings.
#[frb(mirror(HrOrganization))]
pub struct _HrOrganization {
    /// Its id.
    pub id: String,
    /// Its name.
    pub name: String,
    /// Its legal name.
    pub legal_name: Option<String>,
    /// Its website.
    pub website: Option<String>,
    /// Its industry, in words.
    pub industry: Option<String>,
    /// The jurisdiction it mostly works under.
    pub default_jurisdiction: String,
    /// `EN`, `FR` or `BOTH`.
    pub default_language: String,
    /// Every jurisdiction it has people in.
    pub jurisdictions: Vec<String>,
    /// The HR modules it uses (a module not listed is on).
    pub modules_off: Vec<String>,
    /// Days between policy reviews (30 to 365).
    pub policy_review_days: u32,
    /// Days between signing reminders (1 to 14).
    pub signing_reminder_days: u32,
    /// `free`, `starter`, `growth` or `pro`: the server's.
    pub plan: String,
    /// The subscription's status: the server's.
    pub subscription_status: String,
    /// `monthly` or `annual`: the server's.
    pub billing_period: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

/// One member of the team.
#[frb(mirror(HrTeamMember))]
pub struct _HrTeamMember {
    /// The membership's id.
    pub member_id: String,
    /// Their account's id.
    pub user_id: String,
    /// Their email.
    pub email: String,
    /// Their name, if they gave one.
    pub display_name: String,
    /// Their role.
    pub role: String,
    /// `active`, `invited`, `suspended`…
    pub status: String,
    /// The modules a consultant or viewer may open (empty: all).
    pub granted_modules: Vec<String>,
    /// When their access ends (RFC 3339), if it does.
    pub access_expires_at: Option<String>,
    /// This is the signed-in member.
    pub me: bool,
}

/// An invitation not yet accepted.
#[frb(mirror(HrInvitation))]
pub struct _HrInvitation {
    /// Its id.
    pub id: String,
    /// Who it is for.
    pub email: String,
    /// The role it gives.
    pub role: String,
    /// When it expires (RFC 3339).
    pub expires_at: Option<String>,
}

/// The member's own model, as kept (the key never leaves the vault
/// through this view).
#[frb(mirror(HrOwnModel))]
pub struct _HrOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it, under its terms.
    pub cloud: bool,
}

/// One conversation with the Advisor.
#[frb(mirror(HrAdvisorThread))]
pub struct _HrAdvisorThread {
    /// Its id (`local-…` for one kept on this device).
    pub id: String,
    /// Its first words, as a title.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only (a `device` or `own` conversation).
    pub local: bool,
}

/// One message in a conversation.
#[frb(mirror(HrAdvisorMessage))]
pub struct _HrAdvisorMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
    /// The jurisdiction the server read for this reply, as shown when it
    /// came (Dutiva's server only).
    pub jurisdiction: Option<String>,
    /// The legal basis the server named for this reply.
    pub legal_basis: Vec<String>,
    /// The server's warnings and notices for this reply.
    pub notes: Vec<String>,
    /// The server said a professional should review this reply.
    pub professional_review: bool,
    /// The reply stopped before it was finished (the model's length
    /// limit, or it ends mid-sentence): the app offers to continue.
    pub cut_short: bool,
}

/// One line of a turn for a device model.
#[frb(mirror(HrChatLine))]
pub struct _HrChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A turn built for a model on this device.
#[frb(mirror(HrAdvisorTurn))]
pub struct _HrAdvisorTurn {
    /// `turn` (run the model on `lines`) or `crisis` (show the fixed
    /// reply and the 988 card; no model runs, nothing is kept).
    pub kind: String,
    /// A crisis turn about someone else: 911 first.
    pub others: bool,
    /// The fixed reply for a crisis turn, in the member's language.
    pub crisis_reply: Option<String>,
    /// The Advisor's rules, then the conversation, then the words.
    pub lines: Vec<HrChatLine>,
}

/// A file attached to the next Advisor message.
#[frb(mirror(HrAttachment))]
pub struct _HrAttachment {
    /// Its id, to remove it.
    pub id: String,
    /// `image` or `document`.
    pub kind: String,
    /// Its file name.
    pub name: String,
    /// Its size in bytes.
    pub size: u64,
    /// Its text was cut to fit.
    pub truncated: bool,
}

/// A support request's receipt.
#[frb(mirror(HrTicket))]
pub struct _HrTicket {
    /// Its reference, to quote.
    pub reference: String,
    /// Its status.
    pub status: String,
}

/// An organization its owner has asked to delete, still theirs to keep.
#[frb(mirror(HrClosingOrganization))]
pub struct _HrClosingOrganization {
    /// The organization's id.
    pub organization_id: String,
    /// Its name.
    pub name: String,
    /// When deletion was asked (RFC 3339).
    pub requested_at: String,
    /// When it is purged (RFC 3339); cancelling is possible until then.
    pub purge_after: String,
}

/// One dated item on the calendar.
#[frb(mirror(HrDeadline))]
pub struct _HrDeadline {
    /// `case` or `task`.
    pub kind: String,
    /// The record's id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// The day it is due (`YYYY-MM-DD`).
    pub date: String,
}

/// One `key: value` line of a free-form part.
#[frb(mirror(HrDataLine))]
pub struct _HrDataLine {
    /// The key, dotted for nesting (`criteria.0.score`).
    pub key: String,
    /// The value, as text.
    pub value: String,
}

/// A claim the screening weighed.
#[frb(mirror(HrClaim))]
pub struct _HrClaim {
    /// What the candidate claims.
    pub claim: String,
    /// What backs it.
    pub evidence: String,
    /// `high`, `medium` or `low`.
    pub confidence: String,
    /// An experience's specificity (`specific`, `moderate`, `generic`) or an
    /// outcome's contribution clarity (`clear`, `unclear`, `mixed`).
    pub quality: String,
    /// The figures an outcome names.
    pub metrics: Vec<String>,
    /// What is missing, if the screening says.
    pub missing: Option<String>,
}

/// A skill the screening looked for.
#[frb(mirror(HrSkill))]
pub struct _HrSkill {
    /// The skill.
    pub skill: String,
    /// Shown in the evidence.
    pub demonstrated: bool,
    /// What shows it.
    pub evidence: String,
    /// `expert`, `advanced`, `intermediate` or `beginner`.
    pub proficiency: String,
}

/// A candidate's evidence screening.
#[frb(mirror(HrScreening))]
pub struct _HrScreening {
    /// `high`, `medium`, `low` or `generic`.
    pub evidence_quality: String,
    /// `high`, `medium` or `low`.
    pub confidence: String,
    /// What the screening could not find.
    pub missing_info: Vec<String>,
    /// Relevant experience.
    pub experience: Vec<HrClaim>,
    /// Outcomes.
    pub outcomes: Vec<HrClaim>,
    /// Skills.
    pub skills: Vec<HrSkill>,
    /// The scope: team size.
    pub team_size: String,
    /// The scope: scale.
    pub scale: String,
    /// The scope: complexity.
    pub complexity: String,
    /// The scope's confidence.
    pub scope_confidence: String,
    /// `strong`, `moderate`, `flat` or `declining`.
    pub progression: String,
    /// What shows the trajectory.
    pub trajectory_evidence: String,
    /// What the candidate learned along it.
    pub learning: String,
    /// The trajectory's confidence.
    pub trajectory_confidence: String,
    /// The domain.
    pub domain: String,
    /// `expert`, `advanced`, `intermediate` or `beginner`.
    pub domain_level: String,
    /// What shows it.
    pub domain_evidence: String,
    /// The domain's confidence.
    pub domain_confidence: String,
}

/// A candidate's work sample.
#[frb(mirror(HrWorkSample))]
pub struct _HrWorkSample {
    /// `product_manager`, `sales`, `engineer`, `marketer` or `general`.
    pub assessment_type: String,
    /// The scenario set.
    pub scenario: String,
    /// What the candidate handed in.
    pub submission: String,
    /// AI help was allowed.
    pub ai_allowed: bool,
    /// AI use was detected.
    pub ai_detected: bool,
    /// How long it took, as written.
    pub time_taken: Option<String>,
    /// `pending`, `in_progress`, `completed` or `skipped`.
    pub status: String,
    /// Who evaluated it.
    pub evaluator: Option<String>,
    /// The evaluation, line by line.
    pub evaluation: Vec<HrDataLine>,
    /// When it was assigned (RFC 3339).
    pub assigned: Option<String>,
    /// When it was completed (RFC 3339).
    pub completed: Option<String>,
}

/// A candidate's defense interview (the latest).
#[frb(mirror(HrInterview))]
pub struct _HrInterview {
    /// `defend_work`, `technical_deep_dive` or `behavioral`.
    pub format: String,
    /// When (RFC 3339).
    pub scheduled: String,
    /// Who interviews.
    pub interviewers: Vec<String>,
    /// `scheduled`, `completed` or `cancelled`.
    pub status: String,
    /// The conversation, line by line.
    pub conversation: Vec<HrDataLine>,
    /// The assessment, line by line.
    pub assessment: Vec<HrDataLine>,
}

/// A candidate's five authenticity scores.
#[frb(mirror(HrAuthenticity))]
pub struct _HrAuthenticity {
    /// `high`, `medium`, `low` or `insufficient`.
    pub qualification: String,
    /// The same scale.
    pub evidence: String,
    /// The same scale.
    pub capability: String,
    /// The same scale.
    pub reasoning: String,
    /// The same scale.
    pub motivation: String,
    /// `high`, `medium` or `low`.
    pub overall: String,
    /// Why, line by line.
    pub explanations: Vec<HrDataLine>,
    /// When the scores last changed (RFC 3339).
    pub updated: Option<String>,
}

/// Everything assessed about one candidate; each part `None` until the
/// server has it.
#[frb(mirror(HrAssessment))]
pub struct _HrAssessment {
    /// The evidence screening.
    pub screening: Option<HrScreening>,
    /// The work sample.
    pub work_sample: Option<HrWorkSample>,
    /// The defense interview.
    pub interview: Option<HrInterview>,
    /// The authenticity scores.
    pub scores: Option<HrAuthenticity>,
}

/// One template, as the library lists it.
#[frb(mirror(HrTemplateSummary))]
pub struct _HrTemplateSummary {
    /// Its display id (`T01`…).
    pub tid: String,
    /// Its stable key.
    pub key: String,
    /// Its category's id.
    pub category: String,
    /// Its name, in the member's language.
    pub name: String,
    /// What it is for.
    pub description: String,
    /// The jurisdictions it covers (`ON`, `QC`, `FED`).
    pub jurisdictions: Vec<String>,
    /// `low`, `medium` or `high`.
    pub risk: String,
    /// A lawyer should review a document made from it.
    pub requires_lawyer_review: bool,
    /// About how long the questions take, in minutes.
    pub est_minutes: Option<u32>,
    /// Who it is about: `candidate`, `employee`, `org` or `external`.
    pub subject: Option<String>,
    /// It delivers English and French in one document.
    pub bilingual: bool,
    /// `required`, `applies`, `below` or `union`, for this organization.
    pub applicability: String,
    /// Why, in the member's language.
    pub applicability_reason: String,
}

/// A category of templates.
#[frb(mirror(HrTemplateCategory))]
pub struct _HrTemplateCategory {
    /// Its id.
    pub id: String,
    /// Its name, in the member's language.
    pub name: String,
    /// What it holds.
    pub description: String,
}

/// One choice of a question.
#[frb(mirror(HrQuestionOption))]
pub struct _HrQuestionOption {
    /// What is stored.
    pub value: String,
    /// What the member reads.
    pub label: String,
}

/// One question the wizard asks.
#[frb(mirror(HrTemplateQuestion))]
pub struct _HrTemplateQuestion {
    /// Its id (the merge field it fills).
    pub id: String,
    /// The section it sits in.
    pub section: String,
    /// The question.
    pub label: String,
    /// `text`, `textarea`, `date`, `number`, `select` or `radio`.
    pub kind: String,
    /// It must be answered.
    pub required: bool,
    /// A placeholder.
    pub placeholder: Option<String>,
    /// A hint under it.
    pub hint: Option<String>,
    /// The choices, for `select` and `radio`.
    pub options: Vec<HrQuestionOption>,
}

/// One answer to a question.
#[frb(mirror(HrAnswer))]
pub struct _HrAnswer {
    /// The question's id.
    pub id: String,
    /// The answer (an option's value, a date as `YYYY-MM-DD`).
    pub value: String,
}

/// A run of a block's words: plain, a filled merge field, or one not yet
/// filled (its name, spaced).
#[frb(mirror(HrSegment))]
pub struct _HrSegment {
    /// `text`, `filled` or `unfilled`.
    pub kind: String,
    /// The words.
    pub text: String,
}

/// One block of a document, ready to draw.
#[frb(mirror(HrDocBlock))]
pub struct _HrDocBlock {
    /// `title`, `meta`, `letterhead`, `address`, `para`, `clause`, `sig`,
    /// `ack`, `note` or `fill`.
    pub kind: String,
    /// The language it is in (`en` or `fr`).
    pub lang: String,
    /// A clause's number.
    pub n: Option<u32>,
    /// A clause's heading.
    pub heading: Option<String>,
    /// The words.
    pub segments: Vec<HrSegment>,
    /// The date line opposite a letterhead.
    pub date: Option<String>,
    /// The signature lines' roles.
    pub roles: Vec<String>,
    /// A note's tone: `info` or `risk`.
    pub tone: Option<String>,
    /// Ruled lines for a handwritten answer.
    pub lines: Option<u32>,
    /// `left` or `right`.
    pub align: Option<String>,
}

/// A filled template.
#[frb(mirror(HrRendered))]
pub struct _HrRendered {
    /// The blocks, in order.
    pub blocks: Vec<HrDocBlock>,
    /// Merge fields filled.
    pub filled: u32,
    /// Merge fields in all.
    pub total: u32,
}

/// What a document context is: where, how big, unionized.
#[frb(mirror(HrDocContext))]
pub struct _HrDocContext {
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// The document's language, `en` or `fr`.
    pub lang: String,
    /// Today, `YYYY-MM-DD`.
    pub today: String,
    /// The organization's name (fills `{{org}}`).
    pub org_name: String,
    /// The organization's headcount.
    pub headcount: u32,
    /// Under a collective agreement.
    pub unionized: bool,
}

/// A generated document (`hr_generated_documents`).
#[frb(mirror(HrDocument))]
pub struct _HrDocument {
    /// Its id.
    pub id: String,
    /// Its reference (`DOC-2026-1122-143005`).
    pub reference: String,
    /// Its title, in the member's language.
    pub title: String,
    /// The template it came from.
    pub template_tid: String,
    /// The person it is about, if any.
    pub employee_id: Option<String>,
    /// The case it belongs to, if any.
    pub case_id: Option<String>,
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// `en` or `fr`.
    pub language: String,
    /// `draft`, `approved`, `sent_for_signature`, `partially_signed`,
    /// `signed`, `archived`…
    pub status: String,
    /// The signature's status (`not_sent`, `sent`, `signed`, `declined`…).
    pub signature_status: String,
    /// `low`, `medium` or `high`.
    pub risk: String,
    /// The review the template asks for.
    pub review_status: String,
    /// The current version's number.
    pub current_version: u32,
    /// When it was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

/// One entry of a document's audit trail.
#[frb(mirror(HrDocEvent))]
pub struct _HrDocEvent {
    /// What happened (`document_created`, `review_approved`,
    /// `sent_for_signature`…).
    pub event: String,
    /// Who did it, as recorded.
    pub actor: String,
    /// More, as recorded.
    pub meta: Option<String>,
    /// When (RFC 3339).
    pub at: Option<String>,
}

/// One person asked to sign.
#[frb(mirror(HrSigner))]
pub struct _HrSigner {
    /// Their name.
    pub name: String,
    /// Their email.
    pub email: String,
    /// `employer`, `employee`, `manager`, `hr` or `external`.
    pub kind: String,
    /// Their place in the order (1 first).
    pub order: u32,
    /// `pending`, `sent`, `viewed`, `signed` or `declined`.
    pub status: String,
    /// When they signed (RFC 3339).
    pub signed_at: Option<String>,
}

/// A document opened: its record, its current content drawn, its trail
/// and who signs.
#[frb(mirror(HrDocumentDetail))]
pub struct _HrDocumentDetail {
    /// The document.
    pub document: HrDocument,
    /// Its current version, drawn.
    pub blocks: Vec<HrDocBlock>,
    /// Its audit trail, oldest first.
    pub events: Vec<HrDocEvent>,
    /// Who signs, in order.
    pub signers: Vec<HrSigner>,
}

/// A new document from a template.
#[frb(mirror(HrNewDocument))]
pub struct _HrNewDocument {
    /// The template.
    pub tid: String,
    /// The answers.
    pub answers: Vec<HrAnswer>,
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// `en` or `fr`.
    pub language: String,
    /// The person it is about.
    pub employee_id: Option<String>,
    /// The case it belongs to.
    pub case_id: Option<String>,
}

/// What a signing link opens.
#[frb(mirror(HrSigningPackage))]
pub struct _HrSigningPackage {
    /// The document's reference (`DOC-…`).
    pub reference: String,
    /// Its title, in the document's language.
    pub title: String,
    /// The document's language (`en` or `fr`).
    pub language: String,
    /// Its frozen content, drawn.
    pub blocks: Vec<HrDocBlock>,
    /// The person the link was sent to.
    pub signer_name: String,
    /// Their email.
    pub signer_email: String,
    /// Their part: `pending`, `viewed`, `signed` or `declined`.
    pub status: String,
    /// Whether they may sign now: their turn, and not yet done.
    pub can_sign: bool,
    /// The signer whose turn it is, when it is someone else's.
    pub waiting_name: Option<String>,
    /// Their email.
    pub waiting_email: Option<String>,
    /// Whether every signer has signed.
    pub document_signed: bool,
}

/// A file an export made, ready to share.
#[frb(mirror(HrExportFile))]
pub struct _HrExportFile {
    /// Its file name (`dutiva-offer-letter-20261122.pdf`).
    pub name: String,
    /// Its media type.
    pub mime: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
    /// The export's id, as the watermark gives it.
    pub export_id: String,
}

/// What a send gave back.
#[frb(mirror(HrAdvisorReply))]
pub struct _HrAdvisorReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card;
    /// nothing was sent or kept).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn).
    pub thread_id: Option<String>,
    /// The Advisor's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// A crisis turn about someone else being in danger: 911 first.
    pub others: bool,
    /// The server's response mode (`hr`, `escalation`, `supportive`), if
    /// it said.
    pub mode: Option<String>,
    /// The jurisdiction the server read, or its note when unknown.
    pub jurisdiction: Option<String>,
    /// The legal basis the server named, in the member's language.
    pub legal_basis: Vec<String>,
    /// The server's warnings and notices, in the member's language.
    pub notes: Vec<String>,
    /// The server says a professional should review this.
    pub professional_review: bool,
    /// Actions the server proposes this turn, for the member to confirm
    /// (`hr_actions`); never on a crisis turn or in support mode, never
    /// kept with the conversation.
    pub actions: Vec<HrProposedAction>,
    /// The reply stopped before it was finished: the app offers to
    /// continue.
    pub cut_short: bool,
}

/// One figure a formula ending shows.
#[frb(mirror(HrFormulaLine))]
pub struct _HrFormulaLine {
    /// What it is, in the member's language.
    pub label: String,
    /// The figure in words (weeks), or empty for an amount.
    pub value: String,
    /// An amount in dollars (decimal), for the app to format as money.
    pub amount: Option<String>,
}

/// A workflow, as the list shows it.
#[frb(mirror(HrFlowSummary))]
pub struct _HrFlowSummary {
    /// Its stable slug.
    pub slug: String,
    /// Its title.
    pub title: String,
    /// What it is for.
    pub summary: String,
    /// The jurisdictions it covers.
    pub jurisdictions: Vec<String>,
    /// About how long a run takes, in minutes.
    pub est_minutes: u32,
    /// It computes a figure (it takes numbers).
    pub calculator: bool,
}

/// One choice at a step.
#[frb(mirror(HrFlowOption))]
pub struct _HrFlowOption {
    /// Its id.
    pub id: String,
    /// What it says.
    pub label: String,
    /// Why one would pick it.
    pub detail: Option<String>,
}

/// One part of a score.
#[frb(mirror(HrFlowDomain))]
pub struct _HrFlowDomain {
    /// What it measures.
    pub domain: String,
    /// Points.
    pub total: u32,
    /// Points available.
    pub max: u32,
}

/// The step a run is at, ready to draw.
#[frb(mirror(HrFlowStep))]
pub struct _HrFlowStep {
    /// Its id.
    pub id: String,
    /// `choice`, `task`, `input`, `outcome`, `formula` or `result`.
    pub kind: String,
    /// Its title.
    pub title: String,
    /// What it is for.
    pub body: String,
    /// What goes wrong here.
    pub caution: Option<String>,
    /// The choices (`choice`).
    pub options: Vec<HrFlowOption>,
    /// What to do (`task`).
    pub points: Vec<String>,
    /// The field's label (`input`).
    pub label: Option<String>,
    /// The field's unit (`input`).
    pub unit: Option<String>,
    /// The field takes decimals (`input`).
    pub decimal: bool,
    /// `ok`, `caution` or `risk` (an ending).
    pub tone: Option<String>,
    /// The templates to make it official, in order (an ending).
    pub documents: Vec<String>,
    /// Why no document (an ending).
    pub no_document: Option<String>,
    /// The figures (`formula`).
    pub lines: Vec<HrFormulaLine>,
    /// The score, out of 100 (`result`).
    pub percent: Option<u32>,
    /// The score's parts (`result`).
    pub domains: Vec<HrFlowDomain>,
}

/// One answered step of a run.
#[frb(mirror(HrFlowAnswered))]
pub struct _HrFlowAnswered {
    /// The step's title.
    pub step: String,
    /// What was chosen or typed.
    pub answer: Option<String>,
}

/// A run, where it stands.
#[frb(mirror(HrFlowRun))]
pub struct _HrFlowRun {
    /// The run's id (on this device).
    pub id: String,
    /// The flow's slug.
    pub slug: String,
    /// The flow's title.
    pub title: String,
    /// The step it is at.
    pub step: HrFlowStep,
    /// How far, 0 to 100.
    pub progress: u32,
    /// There is a step to go back to.
    pub can_back: bool,
    /// It has ended.
    pub complete: bool,
    /// The path so far.
    pub answered: Vec<HrFlowAnswered>,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
}

/// A reference guide or knowledge article, as the list shows it.
#[frb(mirror(HrGuideSummary))]
pub struct _HrGuideSummary {
    /// Its slug (a guide) or id (an article).
    pub slug: String,
    /// Its title.
    pub title: String,
    /// What it covers.
    pub summary: String,
    /// Its tag.
    pub tag: String,
    /// The jurisdictions it covers.
    pub jurisdictions: Vec<String>,
    /// Minutes to read; none for a short article.
    pub reading_minutes: Option<u32>,
    /// A full guide (else a short article: its summary is all of it).
    pub guide: bool,
}

/// One paragraph, list, or "instead of this, say that" of a guide.
#[frb(mirror(HrGuideBlock))]
pub struct _HrGuideBlock {
    /// `p`, `list` or `contrast`.
    pub kind: String,
    /// A paragraph's words.
    pub text: Option<String>,
    /// A list's items.
    pub items: Vec<String>,
    /// What to do instead (`contrast`).
    pub instead: Option<String>,
    /// What not to do (`contrast`).
    pub not_this: Option<String>,
}

/// A section of a guide.
#[frb(mirror(HrGuideSection))]
pub struct _HrGuideSection {
    /// Its heading.
    pub heading: String,
    /// Its blocks, lists grouped.
    pub blocks: Vec<HrGuideBlock>,
}

/// A note for one jurisdiction.
#[frb(mirror(HrGuideNote))]
pub struct _HrGuideNote {
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// The note.
    pub text: String,
}

/// A guide opened.
#[frb(mirror(HrGuide))]
pub struct _HrGuide {
    /// Its summary.
    pub summary: HrGuideSummary,
    /// Its sections.
    pub sections: Vec<HrGuideSection>,
    /// Per-jurisdiction notes.
    pub notes: Vec<HrGuideNote>,
    /// Templates to use with it.
    pub related_templates: Vec<String>,
    /// Workflows to run with it.
    pub related_flows: Vec<String>,
}

/// A change in a law Dutiva watches (`law_updates`).
#[frb(mirror(HrLawUpdate))]
pub struct _HrLawUpdate {
    /// Its id.
    pub id: String,
    /// `Ontario`, `Quebec` or `Federal`.
    pub jurisdiction: String,
    /// The law.
    pub law_name: String,
    /// Where it is published.
    pub url: String,
    /// What changed, in the member's language where Dutiva wrote it.
    pub summary: Option<String>,
    /// The analysis was a machine's, not yet reviewed by a person.
    pub machine: bool,
    /// When Dutiva noticed it (RFC 3339).
    pub detected_at: Option<String>,
}

/// One field, as the app draws its form.
#[frb(mirror(HrFieldSpec))]
pub struct _HrFieldSpec {
    /// Its key (the server's column).
    pub key: String,
    /// `text`, `para`, `date`, `whole`, `money`, `choice`, `flag`, `lines`
    /// or `person`.
    pub kind: String,
    /// It must be filled.
    pub required: bool,
    /// The server's words, for `choice` (labels: `<kind>.<key>.<value>`).
    pub options: Vec<String>,
    /// The most characters, for words.
    pub max: Option<u32>,
}

/// One record kind, as the app draws it.
#[frb(mirror(HrRecordSpec))]
pub struct _HrRecordSpec {
    /// Its name (`leave`, `candidate`…).
    pub kind: String,
    /// The module it belongs to.
    pub module: String,
    /// It belongs to a person.
    pub of_person: bool,
    /// The field that titles it.
    pub title: String,
    /// It cannot be changed once saved.
    pub insert_only: bool,
    /// Its fields, in order.
    pub fields: Vec<HrFieldSpec>,
}

/// One field's value, as words (a flag `true`/`false`, lines one per line).
#[frb(mirror(HrFieldValue))]
pub struct _HrFieldValue {
    /// The field's key.
    pub key: String,
    /// Its value.
    pub value: String,
}

/// One record of a kind.
#[frb(mirror(HrGenericRecord))]
pub struct _HrGenericRecord {
    /// Its id.
    pub id: String,
    /// The person it belongs to, if its kind does.
    pub person_id: Option<String>,
    /// Its fields' values (blank ones left out).
    pub values: Vec<HrFieldValue>,
    /// When it was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

/// One fact the Advisor keeps.
#[frb(mirror(HrMemoryFact))]
pub struct _HrMemoryFact {
    /// Its id.
    pub id: String,
    /// `person`, `case` or `thread`.
    pub scope: String,
    /// The person's, case's or conversation's id.
    pub entity_id: String,
    /// Its category (`employment`, `compensation`, `matter`…).
    pub category: String,
    /// The fact, in the member's language.
    pub statement: String,
    /// A person confirmed it (else the Advisor inferred it).
    pub confirmed: bool,
    /// `proposed`, `needs_review`, `confirmed`…
    pub status: Option<String>,
    /// Where it came from (`chat`, `document`, `manual`…).
    pub source: String,
    /// When it was learned (RFC 3339).
    pub learned_at: Option<String>,
    /// It is sensitive.
    pub sensitive: bool,
    /// When a legal hold was placed on it (RFC 3339): held, it cannot be
    /// forgotten.
    pub legal_hold_since: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

// ------------------------------------------------- HR candidate assessments (ADR-0020)

/// One application to the organization's postings.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrApplication {
    /// The application's id.
    pub id: String,
    /// `submitted`, `under_review`, `shortlisted`, `interview`, `offered`,
    /// `hired`, `rejected` or `withdrawn`.
    pub status: String,
    /// When it was sent (RFC 3339).
    pub applied_at: String,
    /// The posting it answers.
    pub posting_id: String,
    /// The posting's title.
    pub posting_title: Option<String>,
    /// The applicant's name.
    pub candidate_name: Option<String>,
    /// The applicant's email.
    pub candidate_email: Option<String>,
    /// The applicant's headline.
    pub candidate_headline: Option<String>,
    /// Where the applicant is.
    pub candidate_location: Option<String>,
    /// The cover letter, if one was sent.
    pub cover_letter: Option<String>,
    /// The résumé as sent.
    pub resume: String,
    /// The server's match score (0 to 100), if any.
    pub match_score: Option<u32>,
    /// The server's suggestions sent with it.
    pub suggestions: Vec<String>,
    /// Its status change waits for the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "hr")]
pub(crate) fn hr_application_out(a: dutiva_core::hr_applications::HrApplication) -> HrApplication {
    HrApplication {
        id: a.id,
        status: a.status,
        applied_at: a.applied_at,
        posting_id: a.posting_id,
        posting_title: a.posting_title,
        candidate_name: a.candidate_name,
        candidate_email: a.candidate_email,
        candidate_headline: a.candidate_headline,
        candidate_location: a.candidate_location,
        cover_letter: a.cover_letter,
        resume: a.resume,
        match_score: a.match_score,
        suggestions: a.suggestions,
        pending_sync: a.sync.pending,
        sync_error: a.sync.error,
    }
}

// ------------------------------------------------- HR document exports (ADR-0020)

/// A stored copy of an exported document.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrStoredExport {
    /// Its id.
    pub id: String,
    /// The version exported.
    pub version: u32,
    /// Its size in bytes.
    pub size_bytes: Option<u32>,
    /// When.
    pub created_at: Option<String>,
}

#[cfg(feature = "hr")]
pub(crate) fn hr_stored_export_out(x: dutiva_core::hr_export::HrStoredExport) -> HrStoredExport {
    HrStoredExport {
        id: x.id,
        version: x.version,
        size_bytes: x.size_bytes.and_then(|v| u32::try_from(v).ok()),
        created_at: x.created_at,
    }
}

// ------------------------------------------------- HR public signing (ADR-0020)

// ------------------------------------------------- HR Advisor's proposed actions (ADR-0020)

// ------------------------------------------------- HR Advisor's attachments (ADR-0020)

// ------------------------------------------------- HR: where Dutiva's Advisor runs (staff, ADR-0020)

// ------------------------------------------------- HR: an organization's own deletion (ADR-0020)

// ------------------------------------------------- HR: the calendar (ADR-0020)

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

    /// Deletes the member's own HR/Careers account (online), then wipes
    /// this device. Organization-owned records stay with their organizations.
    /// `InvalidHr("last_owner")` while they are an open organization's last
    /// active owner.
    #[cfg(feature = "hr")]
    pub fn hr_delete_account(&self) -> Result<(), Failure> {
        Ok(self.0.hr_delete_account()?)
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

    /// Accepts the authoritative server row for one conflicted mutable record.
    pub fn hr_use_server_row(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_use_server_row(&kind, &id)?)
    }

    /// Reapplies one conflicted local change over the authoritative revision last read.
    pub fn hr_keep_local_row(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_keep_local_row(&kind, &id)?)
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

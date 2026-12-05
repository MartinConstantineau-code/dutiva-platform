//! Dutiva HR's tasks, policies and compliance (ADR-0020): the
//! organization's tasks (`compliance_tasks`), policies (`hr_policies`),
//! findings (`compliance_findings`) and obligations (`hr_obligations`),
//! cached and synced like every HR record (`hr_work`); the compliance
//! score's monthly history as the server recorded it; the member's own
//! notifications; and HR's part of the compliance score, computed here.
//!
//! The score is the HR project's formula v5 (`record-score-snapshots`,
//! `scoring.ts`): each component is the share done, the findings weighted
//! by severity (info 1, low 2, medium 3, high 5, critical 8), the score is
//! the plain average of the components that have anything, rounded half
//! up, and an open critical finding holds it at 69 at most. Only HR's four
//! components are here (policies, tasks, findings, obligations); the
//! server's snapshot still blends the other modules until Ops and Sentinel
//! take theirs (ADR-0019), so the two can differ.

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::hr_work::{HrSyncState, Kind, day, invalid, one_of, required, text};

/// Score formula version, as the server's `SCORE_FORMULA_VERSION`.
pub const HR_SCORE_FORMULA_VERSION: u32 = 5;
/// The most an organization scores while a critical finding is open.
pub const HR_CRITICAL_CEILING: u32 = 69;

const TASK_CATEGORIES: [&str; 8] = [
    "general",
    "document",
    "onboarding",
    "policy",
    "law_update",
    "renewal",
    "signature",
    "review",
];
const PRIORITIES: [&str; 4] = ["low", "medium", "high", "critical"];
const TASK_STATUSES: [&str; 5] = ["open", "in_progress", "blocked", "completed", "cancelled"];
const POLICY_STATUSES: [&str; 3] = ["up_to_date", "needs_review", "missing"];
const SEVERITIES: [&str; 5] = ["info", "low", "medium", "high", "critical"];
const FINDING_STATUSES: [&str; 5] = ["open", "accepted", "in_progress", "resolved", "dismissed"];
const OBLIGATION_STATUSES: [&str; 3] = ["ok", "in_progress", "needs_evidence"];

/// A task (`compliance_tasks`).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrTask {
    /// The task's id (empty for a new one).
    pub id: String,
    /// What to do.
    pub title: String,
    /// More about it.
    pub description: Option<String>,
    /// The jurisdiction it concerns, if any.
    pub jurisdiction: Option<String>,
    /// `general`, `document`, `onboarding`, `policy`, `law_update`,
    /// `renewal`, `signature` or `review`.
    pub category: String,
    /// `low`, `medium`, `high` or `critical`.
    pub priority: String,
    /// `open`, `in_progress`, `blocked`, `completed` or `cancelled`.
    pub status: String,
    /// When it is due (`YYYY-MM-DD`).
    pub due_date: Option<String>,
    /// When it was completed (RFC 3339); the core stamps it.
    pub completed_at: Option<String>,
    /// What made it (`metadata.kind`: a policy review, a signing…), if
    /// anything did; read only.
    pub linked_kind: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Whether it waits for the server, or was refused.
    pub sync: HrSyncState,
}

/// A policy (`hr_policies`).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct HrPolicy {
    /// The policy's id (empty for a new one).
    #[serde(default)]
    pub id: String,
    /// Its name.
    pub name: String,
    /// `up_to_date`, `needs_review` or `missing`.
    #[serde(default = "up_to_date")]
    pub status: String,
    /// When it was last reviewed (`YYYY-MM-DD`).
    #[serde(default)]
    pub last_reviewed: Option<String>,
    /// When the record was made (RFC 3339).
    #[serde(default)]
    pub created_at: Option<String>,
    /// Whether it waits for the server, or was refused.
    #[serde(skip)]
    pub sync: HrSyncState,
}

/// A compliance finding (`compliance_findings`).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct HrFinding {
    /// The finding's id (empty for a new one).
    #[serde(default)]
    pub id: String,
    /// What was found.
    pub title: String,
    /// More about it.
    #[serde(default)]
    pub description: Option<String>,
    /// What to do about it.
    #[serde(default)]
    pub recommendation: Option<String>,
    /// `info`, `low`, `medium`, `high` or `critical`.
    #[serde(default = "medium")]
    pub severity: String,
    /// The area it falls in.
    #[serde(default = "general")]
    pub category: String,
    /// `open`, `accepted`, `in_progress`, `resolved` or `dismissed`.
    #[serde(default = "open")]
    pub status: String,
    /// When it was resolved or dismissed (RFC 3339); the core stamps it.
    #[serde(default)]
    pub resolved_at: Option<String>,
    /// When the record was made (RFC 3339).
    #[serde(default)]
    pub created_at: Option<String>,
    /// Whether it waits for the server, or was refused.
    #[serde(skip)]
    pub sync: HrSyncState,
}

/// A recurring legal obligation (`hr_obligations`).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct HrObligation {
    /// The obligation's id (empty for a new one).
    #[serde(default)]
    pub id: String,
    /// What is owed.
    pub title: String,
    /// The area it falls in.
    #[serde(default)]
    pub area: Option<String>,
    /// The jurisdiction it comes from.
    #[serde(default)]
    pub jurisdiction: Option<String>,
    /// When it is next due (`YYYY-MM-DD`).
    #[serde(default)]
    pub due_on: Option<String>,
    /// How often it comes back, in words.
    #[serde(default)]
    pub recurrence: Option<String>,
    /// Who owns it, by name.
    #[serde(default)]
    pub owner_name: Option<String>,
    /// `ok`, `in_progress` or `needs_evidence`.
    #[serde(default = "needs_evidence")]
    pub status: String,
    /// The evidence, in words.
    #[serde(default)]
    pub evidence: Option<String>,
    /// When the record was made (RFC 3339).
    #[serde(default)]
    pub created_at: Option<String>,
    /// Whether it waits for the server, or was refused.
    #[serde(skip)]
    pub sync: HrSyncState,
}

/// One month of the score, as the server recorded it.
#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
pub struct HrScoreSnapshot {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The score, 0 to 100.
    pub score: u32,
    /// The organization's headcount that month, if known.
    #[serde(default)]
    pub headcount: Option<u32>,
}

/// One part of the score.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrScoreComponent {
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
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrScore {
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
#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
pub struct HrNotification {
    /// Its id.
    pub id: String,
    /// What happened (`signing_completed`, `signing_declined`…).
    pub kind: String,
    /// The title in English.
    pub title_en: String,
    /// The title in French.
    pub title_fr: String,
    /// More, in English.
    #[serde(default)]
    pub body_en: Option<String>,
    /// More, in French.
    #[serde(default)]
    pub body_fr: Option<String>,
    /// When it was read (RFC 3339), if it was.
    #[serde(default)]
    pub read_at: Option<String>,
    /// When it came (RFC 3339).
    #[serde(default)]
    pub created_at: Option<String>,
}

fn up_to_date() -> String {
    "up_to_date".into()
}
fn medium() -> String {
    "medium".into()
}
fn general() -> String {
    "general".into()
}
fn open() -> String {
    "open".into()
}
fn needs_evidence() -> String {
    "needs_evidence".into()
}

#[derive(Deserialize)]
struct TaskRow {
    #[serde(default)]
    id: String,
    title: String,
    #[serde(default)]
    description: Option<String>,
    #[serde(default)]
    jurisdiction: Option<String>,
    #[serde(default = "general")]
    category: String,
    #[serde(default = "medium")]
    priority: String,
    #[serde(default = "open")]
    status: String,
    #[serde(default)]
    due_at: Option<String>,
    #[serde(default)]
    completed_at: Option<String>,
    #[serde(default)]
    metadata: Option<Value>,
    #[serde(default)]
    created_at: Option<String>,
}

impl From<TaskRow> for HrTask {
    fn from(r: TaskRow) -> Self {
        Self {
            linked_kind: r
                .metadata
                .as_ref()
                .and_then(|m| m.get("kind"))
                .and_then(Value::as_str)
                .map(str::to_owned),
            due_date: r.due_at.map(|d| d.chars().take(10).collect()),
            id: r.id,
            title: r.title,
            description: r.description,
            jurisdiction: r.jurisdiction,
            category: r.category,
            priority: r.priority,
            status: r.status,
            completed_at: r.completed_at,
            created_at: r.created_at,
            sync: HrSyncState::default(),
        }
    }
}

fn severity_weight(severity: &str) -> u32 {
    match severity {
        "info" => 1,
        "low" => 2,
        "high" => 5,
        "critical" => 8,
        _ => 3,
    }
}

/// `part / whole` as a percentage, rounded half up (JavaScript's
/// `Math.round` on a positive number).
fn pct(part: u32, whole: u32) -> Option<u32> {
    (whole > 0).then(|| (200 * part + whole) / (2 * whole))
}

fn component(key: &str, done: u32, total: u32) -> HrScoreComponent {
    HrScoreComponent {
        key: key.into(),
        done,
        total,
        pct: pct(done, total),
    }
}

fn closed(status: &str) -> bool {
    matches!(status, "resolved" | "dismissed")
}

fn count(n: usize) -> u32 {
    u32::try_from(n).unwrap_or(u32::MAX)
}

/// HR's compliance score from its four components (formula v5).
#[must_use]
pub fn hr_score(
    policies: &[HrPolicy],
    tasks: &[HrTask],
    findings: &[HrFinding],
    obligations: &[HrObligation],
) -> HrScore {
    // v3 scope: a task counts when something made it (not a hand-added
    // to-do), and a cancelled one is neither done nor pending.
    let tasks: Vec<_> = tasks
        .iter()
        .filter(|t| (t.category != "general" || t.linked_kind.is_some()) && t.status != "cancelled")
        .collect();
    let weighted_total: u32 = findings.iter().map(|f| severity_weight(&f.severity)).sum();
    let weighted_done: u32 = findings
        .iter()
        .filter(|f| closed(&f.status))
        .map(|f| severity_weight(&f.severity))
        .sum();
    let components = vec![
        component(
            "policies",
            count(policies.iter().filter(|p| p.status == "up_to_date").count()),
            count(policies.len()),
        ),
        component(
            "tasks",
            count(tasks.iter().filter(|t| t.status == "completed").count()),
            count(tasks.len()),
        ),
        HrScoreComponent {
            key: "findings".into(),
            done: count(findings.iter().filter(|f| closed(&f.status)).count()),
            total: count(findings.len()),
            pct: pct(weighted_done, weighted_total),
        },
        component(
            "obligations",
            count(obligations.iter().filter(|o| o.status == "ok").count()),
            count(obligations.len()),
        ),
    ];
    let present: Vec<u32> = components.iter().filter_map(|c| c.pct).collect();
    let blended = (!present.is_empty()).then(|| {
        let n = count(present.len());
        (2 * present.iter().sum::<u32>() + n) / (2 * n)
    });
    let open_critical = count(
        findings
            .iter()
            .filter(|f| !closed(&f.status) && f.severity == "critical")
            .count(),
    );
    let capped = blended.is_some_and(|s| open_critical > 0 && s > HR_CRITICAL_CEILING);
    HrScore {
        score: if capped {
            Some(HR_CRITICAL_CEILING)
        } else {
            blended
        },
        capped,
        open_critical,
        components,
    }
}

fn stamp_when(done: bool, before: Option<&str>, was_done: bool) -> Option<String> {
    match (done, was_done) {
        (true, true) => before
            .map(str::to_owned)
            .or_else(|| Some(crate::api::now_rfc3339())),
        (true, false) => Some(crate::api::now_rfc3339()),
        (false, _) => None,
    }
}

impl Core {
    fn hr_list<T>(
        &self,
        kind: Kind,
        read: impl Fn(Value) -> Option<T>,
        set: impl Fn(&mut T, HrSyncState),
    ) -> Result<Vec<T>> {
        let Some(m) = self.hr_reader(kind)? else {
            return Ok(Vec::new());
        };
        Ok(self
            .db()
            .records(kind, &m.organization_id)?
            .into_iter()
            .filter_map(|(v, s)| {
                read(v).map(|mut t| {
                    set(&mut t, s);
                    t
                })
            })
            .collect())
    }

    /// The tasks: unfinished ones first by due date (undated last), then
    /// completed and cancelled ones (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_tasks(&self) -> Result<Vec<HrTask>> {
        let mut tasks = self.hr_list(
            Kind::Task,
            |v| serde_json::from_value::<TaskRow>(v).ok().map(HrTask::from),
            |t, s| t.sync = s,
        )?;
        tasks.sort_by(|a, b| {
            let done =
                |t: &HrTask| u8::from(matches!(t.status.as_str(), "completed" | "cancelled"));
            done(a)
                .cmp(&done(b))
                .then_with(|| match (&a.due_date, &b.due_date) {
                    (Some(x), Some(y)) => x.cmp(y),
                    (Some(_), None) => std::cmp::Ordering::Less,
                    (None, Some(_)) => std::cmp::Ordering::Greater,
                    (None, None) => std::cmp::Ordering::Equal,
                })
                .then_with(|| b.created_at.cmp(&a.created_at))
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(tasks)
    }

    /// One task by id, when it is in the member's active organization.
    #[cfg(feature = "agent")]
    pub(crate) fn hr_task_by_id(&self, id: &str) -> Result<Option<HrTask>> {
        Ok(self.hr_tasks()?.into_iter().find(|t| t.id == id))
    }

    /// Adds (empty id) or changes a task; queued. Completing it stamps
    /// `completed_at`; reopening clears it. Any member who may open
    /// Compliance writes tasks (`is_org_member`). Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_title`, `too_long`, `bad_category`,
    /// `bad_priority`, `bad_status`, `bad_date`, `not_allowed`).
    pub fn hr_save_task(&self, task: HrTask) -> Result<String> {
        let m = self.hr_writer(Kind::Task)?;
        let org = &m.organization_id;
        let id = self.hr_id(Kind::Task, org, &task.id)?;
        let before = self
            .db()
            .record(Kind::Task, org, &id)?
            .and_then(|v| serde_json::from_value::<TaskRow>(v).ok());
        let status = one_of(&task.status, &TASK_STATUSES, "bad_status")?;
        let completed_at = stamp_when(
            status == "completed",
            before.as_ref().and_then(|b| b.completed_at.as_deref()),
            before.as_ref().is_some_and(|b| b.status == "completed"),
        );
        let fields = json!({
            "title": required(&task.title, 200, "blank_title")?,
            "description": text(task.description, 4000, "too_long")?,
            "jurisdiction": text(task.jurisdiction, 60, "too_long")?,
            "category": one_of(&task.category, &TASK_CATEGORIES, "bad_category")?,
            "priority": one_of(&task.priority, &PRIORITIES, "bad_priority")?,
            "status": status,
            "due_at": day(task.due_date)?,
            "completed_at": completed_at,
        });
        self.hr_put(Kind::Task, org, &id, fields)?;
        Ok(id)
    }

    /// The policies, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_policies(&self) -> Result<Vec<HrPolicy>> {
        let mut policies = self.hr_list(
            Kind::Policy,
            |v| serde_json::from_value::<HrPolicy>(v).ok(),
            |p, s| p.sync = s,
        )?;
        policies.sort_by(|a, b| {
            a.name
                .to_lowercase()
                .cmp(&b.name.to_lowercase())
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(policies)
    }

    /// Adds or changes a policy; queued. Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_name`, `bad_status`, `bad_date`, `not_allowed`).
    pub fn hr_save_policy(&self, policy: HrPolicy) -> Result<String> {
        let m = self.hr_writer(Kind::Policy)?;
        let id = self.hr_id(Kind::Policy, &m.organization_id, &policy.id)?;
        let fields = json!({
            "name": required(&policy.name, 200, "blank_name")?,
            "status": one_of(&policy.status, &POLICY_STATUSES, "bad_status")?,
            "last_reviewed": day(policy.last_reviewed)?,
        });
        self.hr_put(Kind::Policy, &m.organization_id, &id, fields)?;
        Ok(id)
    }

    /// The findings: open ones first, most severe first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_findings(&self) -> Result<Vec<HrFinding>> {
        let mut findings = self.hr_list(
            Kind::Finding,
            |v| serde_json::from_value::<HrFinding>(v).ok(),
            |f, s| f.sync = s,
        )?;
        findings.sort_by(|a, b| {
            u8::from(closed(&a.status))
                .cmp(&u8::from(closed(&b.status)))
                .then_with(|| severity_weight(&b.severity).cmp(&severity_weight(&a.severity)))
                .then_with(|| b.created_at.cmp(&a.created_at))
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(findings)
    }

    /// Adds or changes a finding; queued. Resolving or dismissing it stamps
    /// `resolved_at`. Any member who may open Compliance writes findings.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_title`, `bad_severity`, `bad_status`,
    /// `too_long`, `not_allowed`).
    pub fn hr_save_finding(&self, finding: HrFinding) -> Result<String> {
        let m = self.hr_writer(Kind::Finding)?;
        let org = &m.organization_id;
        let id = self.hr_id(Kind::Finding, org, &finding.id)?;
        let before = self
            .db()
            .record(Kind::Finding, org, &id)?
            .and_then(|v| serde_json::from_value::<HrFinding>(v).ok());
        let status = one_of(&finding.status, &FINDING_STATUSES, "bad_status")?;
        let resolved_at = stamp_when(
            closed(&status),
            before.as_ref().and_then(|b| b.resolved_at.as_deref()),
            before.as_ref().is_some_and(|b| closed(&b.status)),
        );
        let fields = json!({
            "title": required(&finding.title, 200, "blank_title")?,
            "description": text(finding.description, 4000, "too_long")?,
            "recommendation": text(finding.recommendation, 4000, "too_long")?,
            "severity": one_of(&finding.severity, &SEVERITIES, "bad_severity")?,
            "category": required(&finding.category, 60, "too_long")?,
            "status": status,
            "resolved_at": resolved_at,
        });
        self.hr_put(Kind::Finding, org, &id, fields)?;
        Ok(id)
    }

    /// The obligations, by when they are next due (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_obligations(&self) -> Result<Vec<HrObligation>> {
        let mut obligations = self.hr_list(
            Kind::Obligation,
            |v| serde_json::from_value::<HrObligation>(v).ok(),
            |o, s| o.sync = s,
        )?;
        obligations.sort_by(|a, b| {
            match (&a.due_on, &b.due_on) {
                (Some(x), Some(y)) => x.cmp(y),
                (Some(_), None) => std::cmp::Ordering::Less,
                (None, Some(_)) => std::cmp::Ordering::Greater,
                (None, None) => std::cmp::Ordering::Equal,
            }
            .then_with(|| a.title.cmp(&b.title))
        });
        Ok(obligations)
    }

    /// Adds or changes an obligation; queued. Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_title`, `bad_status`, `bad_date`, `too_long`,
    /// `not_allowed`).
    pub fn hr_save_obligation(&self, o: HrObligation) -> Result<String> {
        let m = self.hr_writer(Kind::Obligation)?;
        let id = self.hr_id(Kind::Obligation, &m.organization_id, &o.id)?;
        let fields = json!({
            "title": required(&o.title, 200, "blank_title")?,
            "area": text(o.area, 120, "too_long")?,
            "jurisdiction": text(o.jurisdiction, 60, "too_long")?,
            "due_on": day(o.due_on)?,
            "recurrence": text(o.recurrence, 120, "too_long")?,
            "owner_name": text(o.owner_name, 200, "too_long")?,
            "status": one_of(&o.status, &OBLIGATION_STATUSES, "bad_status")?,
            "evidence": text(o.evidence, 4000, "too_long")?,
        });
        self.hr_put(Kind::Obligation, &m.organization_id, &id, fields)?;
        Ok(id)
    }

    /// HR's compliance score now, from the device's copy (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_compliance_score(&self) -> Result<HrScore> {
        Ok(hr_score(
            &self.hr_policies()?,
            &self.hr_tasks()?,
            &self.hr_findings()?,
            &self.hr_obligations()?,
        ))
    }

    /// The score by month as the server recorded it, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_score_history(&self) -> Result<Vec<HrScoreSnapshot>> {
        let mut months = self.hr_list(
            Kind::ScoreSnapshot,
            |v| serde_json::from_value::<HrScoreSnapshot>(v).ok(),
            |_, _| {},
        )?;
        months.sort_by(|a, b| b.month.cmp(&a.month));
        Ok(months)
    }

    /// The member's notifications, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_notifications(&self) -> Result<Vec<HrNotification>> {
        let mut all = self.hr_list(
            Kind::Notification,
            |v| serde_json::from_value::<HrNotification>(v).ok(),
            |_, _| {},
        )?;
        all.sort_by(|a, b| {
            b.created_at
                .cmp(&a.created_at)
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(all)
    }

    /// Marks one notification read (online), or every one when `id` is
    /// `None`; the device's copy follows.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`, `Rejected`; `InvalidHr`
    /// (`not_found`, `no_organization`).
    pub fn hr_mark_notifications_read(&self, which: Option<&str>) -> Result<()> {
        let id = which.map(str::to_owned);
        let m = self
            .hr_active_membership()?
            .ok_or_else(|| invalid("no_organization"))?;
        if let Some(id) = &id {
            Uuid::parse_str(id).map_err(|_| invalid("not_found"))?;
        }
        let mut session = self.fresh_session()?;
        let refused = self.with_renewal(&mut session, |t| {
            match &id {
                Some(id) => self.remote.rpc(
                    t,
                    "mark_hr_workspace_notification_read",
                    &json!({ "p_id": id }),
                ),
                None => self
                    .remote
                    .rpc(t, "mark_all_hr_workspace_notifications_read", &json!({})),
            }
            .map(|_| ())
        })?;
        if let Some(code) = refused {
            return Err(CoreError::Rejected(code));
        }
        let now = crate::api::now_rfc3339();
        let db = self.db();
        for (mut v, _) in db.records(Kind::Notification, &m.organization_id)? {
            let this = v.get("id").and_then(Value::as_str).map(str::to_owned);
            if id.is_none() || this == id {
                if v.get("read_at").is_none_or(Value::is_null) {
                    v["read_at"] = Value::String(now.clone());
                }
                if let Some(this) = this {
                    db.replace_body(Kind::Notification, &this, &v)?;
                }
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn task(category: &str, status: &str) -> HrTask {
        HrTask {
            category: category.into(),
            status: status.into(),
            ..HrTask::default()
        }
    }

    fn finding(severity: &str, status: &str) -> HrFinding {
        HrFinding {
            severity: severity.into(),
            status: status.into(),
            ..HrFinding::default()
        }
    }

    fn policy(status: &str) -> HrPolicy {
        HrPolicy {
            status: status.into(),
            ..HrPolicy::default()
        }
    }

    #[test]
    fn nothing_yet_has_no_score() {
        let s = hr_score(&[], &[], &[], &[]);
        assert_eq!(s.score, None);
        assert!(s.components.iter().all(|c| c.pct.is_none()));
    }

    #[test]
    fn the_score_averages_what_is_there_and_rounds_half_up() {
        // Policies 1 of 2 = 50; tasks 1 of 3 = 33.33 → 33; findings and
        // obligations empty. (50 + 33) / 2 = 41.5 → 42.
        let s = hr_score(
            &[policy("up_to_date"), policy("needs_review")],
            &[
                task("policy", "completed"),
                task("review", "open"),
                task("document", "blocked"),
                // Hand-added and cancelled tasks do not count.
                task("general", "open"),
                task("renewal", "cancelled"),
            ],
            &[],
            &[],
        );
        assert_eq!(s.components[0].pct, Some(50));
        assert_eq!((s.components[1].done, s.components[1].total), (1, 3));
        assert_eq!(s.components[1].pct, Some(33));
        assert_eq!(s.score, Some(42));
        assert!(!s.capped);
    }

    #[test]
    fn findings_weigh_by_severity_and_a_critical_one_caps_the_score() {
        // high resolved (5) + low open (2): 5 of 7 = 71.4 → 71.
        let s = hr_score(
            &[],
            &[],
            &[finding("high", "resolved"), finding("low", "open")],
            &[],
        );
        assert_eq!(s.components[2].pct, Some(71));
        // Everything else perfect, one critical open: capped at 69.
        let s = hr_score(
            &[policy("up_to_date")],
            &[task("policy", "completed")],
            &[finding("critical", "open"), finding("info", "dismissed")],
            &[HrObligation {
                status: "ok".into(),
                ..HrObligation::default()
            }],
        );
        assert_eq!(s.open_critical, 1);
        assert_eq!(s.score, Some(HR_CRITICAL_CEILING));
        assert!(s.capped);
    }

    #[test]
    fn a_linked_general_task_counts() {
        let mut t = task("general", "completed");
        t.linked_kind = Some("policy_review".into());
        let s = hr_score(&[], &[t], &[], &[]);
        assert_eq!(s.score, Some(100));
    }

    #[test]
    fn completion_is_stamped_once_and_cleared_on_reopening() {
        assert!(stamp_when(true, None, false).is_some());
        assert_eq!(
            stamp_when(true, Some("2026-01-01T00:00:00Z"), true).as_deref(),
            Some("2026-01-01T00:00:00Z")
        );
        assert_eq!(stamp_when(false, Some("x"), true), None);
    }
}

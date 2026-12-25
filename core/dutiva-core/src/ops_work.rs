//! Ops's work module (ADR-0023; `MODULES.md`, Work): tasks, plans and
//! their ordered steps, workflows and their runs, and the one approval
//! path, on `ops.rs`'s outbox.
//!
//! - A task runs `open → in_progress → done`, with `blocked` and
//!   `cancelled` beside; done and cancelled are final. Overdue is derived
//!   on read (due before now, still open), never stored. A source names
//!   both its kind and its row, or neither. Recurrence is an interval
//!   (`every` days, weeks, months or years) and an optional last day.
//! - A plan is `draft ⇄ proposed`; activating it is its own act, which
//!   dates and assigns each step as a task; then `completed`, and any plan
//!   may be `archived`, which is final. Steps keep unique positions;
//!   moving one renumbers the plan.
//! - Workflow runs are the server's: read here, never written. A member
//!   fires an active workflow by hand (`ops_start_workflow`, online): the
//!   server writes the run and a task per step.
//! - An approval starts `pending` and is decided once, `approved` or
//!   `rejected`, by a manager or above who isn't its requester
//!   (`approval_needs_manager`, `approval_not_own`, `approval_decided`:
//!   the server's own words for its rules).

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use time::OffsetDateTime;

use crate::api::now_rfc3339;
use crate::error::Result;
use crate::ops::{
    Kind, OpsCoreRef, OpsSyncState, day, day_opt, instant, invalid, one_of, one_of_or,
    ops_role_rank, optional_id, parse_instant, required, text,
};

pub use dutiva_types::ops::OpsWorkflowRun;

const TASK_STATUSES: [&str; 5] = ["open", "in_progress", "blocked", "done", "cancelled"];
const PRIORITIES: [&str; 4] = ["low", "normal", "high", "urgent"];
const SOURCES: [&str; 3] = ["plan_step", "workflow_run", "filing"];
const PLAN_STATUSES: [&str; 5] = ["draft", "proposed", "active", "completed", "archived"];
const UNITS: [&str; 4] = ["day", "week", "month", "year"];
/// What an approval may be about (`approvals.subject_type`).
pub const OPS_APPROVAL_SUBJECTS: [&str; 15] = [
    "crm_opportunities",
    "comms_drafts",
    "tasks",
    "plans",
    "workflows",
    "documents",
    "knowledge_entries",
    "finance_movements",
    "finance_deals",
    "finance_commitments",
    "finance_capital_calls",
    "finance_decisions",
    "gov_records",
    "gov_decisions",
    "gov_filings",
];

/// A task (`tasks`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsTask {
    /// Its id (empty for a new one).
    pub id: String,
    /// What to do.
    pub title: String,
    /// Who does it (a team member's id).
    pub assignee_member_id: Option<String>,
    /// When it is due (RFC 3339).
    pub due_at: Option<String>,
    /// `open`, `in_progress`, `blocked`, `done`, `cancelled`.
    pub status: String,
    /// `low`, `normal`, `high`, `urgent`.
    pub priority: String,
    /// Where it came from: `plan_step`, `workflow_run`, `filing`.
    pub source_type: Option<String>,
    /// The row it came from.
    pub source_id: Option<String>,
    /// It recurs every this many units (none: once).
    #[serde(skip)]
    pub recurrence_every: Option<u32>,
    /// `day`, `week`, `month`, `year`.
    #[serde(skip)]
    pub recurrence_unit: String,
    /// The last day it recurs (`YYYY-MM-DD`).
    #[serde(skip)]
    pub recurrence_until: Option<String>,
    /// Due before now and still open (derived on read, never stored).
    #[serde(skip)]
    pub overdue: bool,
    /// When it was made.
    pub created_at: Option<String>,
    /// Only the device's preview of a plan activation; read-only until the
    /// server-derived task replaces it.
    #[serde(skip)]
    pub activation_preview: bool,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

impl OpsTask {
    /// Whether it still waits on someone (`open`, `in_progress`, `blocked`).
    #[must_use]
    pub fn is_open(&self) -> bool {
        matches!(self.status.as_str(), "open" | "in_progress" | "blocked")
    }
}

/// A plan (`plans`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsPlan {
    /// Its id (empty for a new one).
    pub id: String,
    /// What it is.
    pub title: String,
    /// `draft`, `proposed`, `active`, `completed`, `archived`.
    pub status: String,
    /// `manual` or `helm`.
    pub origin: String,
    /// When it was activated.
    pub activated_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// One step of a plan (`plan_steps`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsPlanStep {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its plan.
    pub plan_id: String,
    /// Its place, from 1 (0 for a new step: after the last).
    pub position: u32,
    /// What to do.
    pub title: String,
    /// Days after the plan starts that it is due (0 to 3650).
    pub offset_days: u32,
    /// Who does it by default.
    pub default_assignee_member_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A workflow (`workflows`): steps that recur.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsWorkflow {
    /// Its id (empty for a new one).
    pub id: String,
    /// What it is.
    pub title: String,
    /// Its steps' titles, in order.
    #[serde(skip)]
    pub steps: Vec<String>,
    /// It recurs every this many units (none: by hand only).
    #[serde(skip)]
    pub recurrence_every: Option<u32>,
    /// `day`, `week`, `month`, `year`.
    #[serde(skip)]
    pub recurrence_unit: String,
    /// The last day it recurs.
    #[serde(skip)]
    pub recurrence_until: Option<String>,
    /// Whether it fires.
    pub active: bool,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// An approval (`approvals`): the one path for the whole app.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsApproval {
    /// Its id.
    pub id: String,
    /// The subject's table (`OPS_APPROVAL_SUBJECTS`).
    pub subject_type: String,
    /// The subject's id.
    pub subject_id: String,
    /// Who asked (a team member's id).
    pub requested_by_member_id: Option<String>,
    /// `pending`, `approved`, `rejected`.
    pub status: String,
    /// Who decided.
    pub decided_by_member_id: Option<String>,
    /// When.
    pub decided_at: Option<String>,
    /// The request's or the decision's note.
    pub note: String,
    /// When it was asked.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A recurrence as stored (`{"every", "unit", "until"}`), or null.
fn recurrence(every: Option<u32>, unit: &str, until: Option<&str>) -> Result<Value> {
    let Some(every) = every else {
        return Ok(Value::Null);
    };
    if !(1..=366).contains(&every) {
        return Err(invalid("bad_recurrence"));
    }
    let unit = one_of_or(unit, "week", &UNITS, "bad_recurrence")?;
    Ok(json!({ "every": every, "unit": unit, "until": day_opt(until)? }))
}

/// A stored recurrence's parts.
fn recurrence_of(v: &Value) -> (Option<u32>, String, Option<String>) {
    let r = &v["recurrence"];
    (
        r["every"].as_u64().and_then(|n| u32::try_from(n).ok()),
        r["unit"].as_str().unwrap_or_default().to_owned(),
        r["until"].as_str().map(str::to_owned),
    )
}

/// A task's move: open ones move among themselves or close; closed ones stay.
fn task_moves(from: &str, to: &str) -> bool {
    from == to || matches!(from, "open" | "in_progress" | "blocked")
}

/// A plan's move by a save (activating is its own act).
fn plan_moves(from: &str, to: &str) -> bool {
    from == to
        || matches!(
            (from, to),
            ("draft", "proposed")
                | ("proposed", "draft")
                | ("active", "completed")
                | ("draft" | "proposed" | "active" | "completed", "archived")
        )
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl OpsCoreRef<'_> {
    /// The tasks, with `overdue` as of now (offline): open ones by due
    /// date, then the closed.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_tasks(&self) -> Result<Vec<OpsTask>> {
        self.ops_tasks_at(OffsetDateTime::now_utc())
    }

    pub(crate) fn ops_tasks_at(&self, now: OffsetDateTime) -> Result<Vec<OpsTask>> {
        let mut out: Vec<OpsTask> = self
            .ops_rows(Kind::Task)?
            .into_iter()
            .filter_map(|(v, s)| {
                let mut t: OpsTask = serde_json::from_value(v.clone()).ok()?;
                (t.recurrence_every, t.recurrence_unit, t.recurrence_until) = recurrence_of(&v);
                t.activation_preview = v
                    .get(crate::ops::ACTIVATION_PREVIEW)
                    .and_then(Value::as_bool)
                    == Some(true);
                t.overdue = t.is_open()
                    && t.due_at
                        .as_deref()
                        .and_then(parse_instant)
                        .is_some_and(|d| d < now);
                t.sync = s;
                Some(t)
            })
            .collect();
        out.sort_by(|a, b| {
            b.is_open()
                .cmp(&a.is_open())
                .then_with(|| match (&a.due_at, &b.due_at) {
                    (Some(x), Some(y)) => x.cmp(y),
                    (Some(_), None) => std::cmp::Ordering::Less,
                    (None, Some(_)) => std::cmp::Ordering::Greater,
                    (None, None) => b.created_at.cmp(&a.created_at),
                })
        });
        Ok(out)
    }

    /// Saves a task (offline, queued). A new one is open, in progress or
    /// blocked; done and cancelled are final.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `immutable`, `blank_title`, `too_long`,
    /// `bad_status`, `bad_priority`, `bad_source`, `bad_recurrence`,
    /// `bad_date`, `bad_member`, `not_found`, `no_organization`).
    pub(crate) fn ops_save_task(&self, t: &OpsTask) -> Result<String> {
        self.ops_writes(Kind::Task)?;
        let status = one_of_or(&t.status, "open", &TASK_STATUSES, "bad_status")?;
        if t.id.trim().is_empty() {
            if !matches!(status.as_str(), "open" | "in_progress" | "blocked") {
                return Err(invalid("bad_status"));
            }
        } else {
            let before_body = self.ops_body(Kind::Task, &t.id)?;
            if before_body
                .get(crate::ops::ACTIVATION_PREVIEW)
                .and_then(Value::as_bool)
                == Some(true)
            {
                return Err(invalid("immutable"));
            }
            let before: OpsTask =
                serde_json::from_value(before_body).map_err(|_| invalid("not_found"))?;
            if !task_moves(&before.status, &status) {
                return Err(invalid("bad_status"));
            }
        }
        let source_type = t
            .source_type
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(|s| one_of(s, &SOURCES, "bad_source"))
            .transpose()?;
        let source_id = optional_id(t.source_id.as_deref()).map_err(|_| invalid("bad_source"))?;
        if source_type.is_some() == source_id.is_null() {
            return Err(invalid("bad_source"));
        }
        self.ops_save(
            Kind::Task,
            &t.id,
            json!({
                "title": required(&t.title, 300, "blank_title")?,
                "assignee_member_id": self.ops_member_ref(t.assignee_member_id.as_deref())?,
                "due_at": instant(t.due_at.as_deref())?,
                "status": status,
                "priority": one_of_or(&t.priority, "normal", &PRIORITIES, "bad_priority")?,
                "source_type": source_type, "source_id": source_id,
                "recurrence": recurrence(t.recurrence_every, &t.recurrence_unit,
                                         t.recurrence_until.as_deref())?,
            }),
        )
    }

    /// Moves a task to another status (offline, queued), as a save would.
    ///
    /// # Errors
    /// As [`Core::ops_save_task`].
    pub(crate) fn ops_set_task_status(&self, id: &str, status: &str) -> Result<()> {
        let mut t = self
            .ops_tasks()?
            .into_iter()
            .find(|t| t.id == id.trim())
            .ok_or_else(|| invalid("not_found"))?;
        status.clone_into(&mut t.status);
        self.ops_save_task(&t).map(|_| ())
    }

    /// The plans, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_plans(&self) -> Result<Vec<OpsPlan>> {
        let mut out = self.ops_list(Kind::Plan, |p: &mut OpsPlan, s| p.sync = s)?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Saves a plan (offline, queued): `draft ⇄ proposed`, `active →
    /// completed`, anything but archived to `archived`. Activating is
    /// [`Core::ops_activate_plan`].
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`,
    /// `bad_status`, `not_found`, `no_organization`).
    pub(crate) fn ops_save_plan(&self, p: &OpsPlan) -> Result<String> {
        self.ops_writes(Kind::Plan)?;
        let status = one_of_or(&p.status, "draft", &PLAN_STATUSES, "bad_status")?;
        let mut fields =
            json!({ "title": required(&p.title, 300, "blank_title")?, "status": status });
        if p.id.trim().is_empty() {
            if !matches!(status.as_str(), "draft" | "proposed") {
                return Err(invalid("bad_status"));
            }
            fields["origin"] = json!("manual");
        } else {
            let before: OpsPlan = self.ops_get(Kind::Plan, &p.id)?;
            if !plan_moves(&before.status, &status) {
                return Err(invalid("bad_status"));
            }
        }
        self.ops_save(Kind::Plan, &p.id, fields)
    }

    /// Activates a draft or proposed plan starting on `start`
    /// (`YYYY-MM-DD`): each step becomes a task, due `offset_days` after
    /// the start, assigned to its default, sourced to the step. Its id.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_status`, `no_steps`, `bad_date`,
    /// `not_found`).
    pub(crate) fn ops_activate_plan(&self, id: &str, start: &str) -> Result<Vec<String>> {
        self.ops_writes(Kind::Plan)?;
        let plan: OpsPlan = self.ops_get(Kind::Plan, id)?;
        if !matches!(plan.status.as_str(), "draft" | "proposed") {
            return Err(invalid("bad_status"));
        }
        let start = day(Some(start))?.ok_or_else(|| invalid("bad_date"))?;
        let steps = self.ops_plan_steps(&plan.id)?;
        if steps.is_empty() {
            return Err(invalid("no_steps"));
        }
        self.ops_save(
            Kind::Plan,
            &plan.id,
            json!({
                "status": "active",
                "activated_at": now_rfc3339(),
                "activation_start": crate::ops::day_text(start),
            }),
        )?;
        let org = self.ops_active()?.organization_id;
        let mut tasks = Vec::new();
        for s in steps {
            // These rows are only the offline preview of activation. The
            // server's plan trigger derives the authoritative tasks in the
            // same transaction as the status move; sending client copies
            // first could expose half of an activation or duplicate it.
            let id = uuid::Uuid::new_v4().to_string();
            let due = start + time::Duration::days(i64::from(s.offset_days));
            let now = now_rfc3339();
            self.db().ops_put_quiet(
                Kind::Task,
                &org,
                &id,
                &json!({
                    "id": id,
                    "organization_id": org,
                    "title": s.title,
                    "assignee_member_id": s.default_assignee_member_id,
                    "due_at": instant(Some(&crate::ops::day_text(due)))?,
                    "status": "open",
                    "priority": "normal",
                    "source_type": "plan_step",
                    "source_id": s.id,
                    crate::ops::ACTIVATION_PREVIEW: true,
                    "recurrence": Value::Null,
                    "links": [],
                    "created_at": now,
                    "updated_at": now,
                }),
            )?;
            tasks.push(id);
        }
        Ok(tasks)
    }

    /// A plan's steps, in order (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_plan_steps(&self, plan_id: &str) -> Result<Vec<OpsPlanStep>> {
        let mut out: Vec<OpsPlanStep> = self
            .ops_list(Kind::PlanStep, |p: &mut OpsPlanStep, s| p.sync = s)?
            .into_iter()
            .filter(|s| s.plan_id == plan_id.trim())
            .collect();
        out.sort_by_key(|s| s.position);
        Ok(out)
    }

    /// Saves a plan's step (offline, queued); a new one at position 0 goes
    /// after the last. Two steps never share a place.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_plan`, `blank_title`, `too_long`,
    /// `bad_position`, `bad_offset`, `bad_member`, `not_found`).
    pub(crate) fn ops_save_plan_step(&self, s: &OpsPlanStep) -> Result<String> {
        self.ops_writes(Kind::PlanStep)?;
        let plan = self.ops_ref_required(Kind::Plan, &s.plan_id, "no_plan")?;
        let others: Vec<OpsPlanStep> = self
            .ops_plan_steps(&plan)?
            .into_iter()
            .filter(|o| o.id != s.id.trim())
            .collect();
        let position = if s.position == 0 {
            others.iter().map(|o| o.position).max().unwrap_or(0) + 1
        } else {
            s.position
        };
        if others.iter().any(|o| o.position == position) {
            return Err(invalid("bad_position"));
        }
        if s.offset_days > 3650 {
            return Err(invalid("bad_offset"));
        }
        self.ops_save(
            Kind::PlanStep,
            &s.id,
            json!({
                "plan_id": plan, "position": position,
                "title": required(&s.title, 300, "blank_title")?,
                "offset_days": s.offset_days,
                "default_assignee_member_id":
                    self.ops_member_ref(s.default_assignee_member_id.as_deref())?,
            }),
        )
    }

    /// Moves a step to `position` (from 1; past the end is the end) and
    /// renumbers its plan 1, 2, 3… (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_position`, `not_found`).
    pub(crate) fn ops_move_plan_step(&self, id: &str, position: u32) -> Result<()> {
        self.ops_writes(Kind::PlanStep)?;
        let step: OpsPlanStep = self.ops_get(Kind::PlanStep, id)?;
        if position == 0 {
            return Err(invalid("bad_position"));
        }
        let mut steps: Vec<OpsPlanStep> = self
            .ops_plan_steps(&step.plan_id)?
            .into_iter()
            .filter(|s| s.id != step.id)
            .collect();
        let at = usize::try_from(position - 1)
            .unwrap_or(usize::MAX)
            .min(steps.len());
        steps.insert(at, step);
        for (i, s) in steps.into_iter().enumerate() {
            let want = u32::try_from(i + 1).unwrap_or(u32::MAX);
            if s.position != want {
                self.ops_save(Kind::PlanStep, &s.id, json!({ "position": want }))?;
            }
        }
        Ok(())
    }

    /// The workflows, by title (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_workflows(&self) -> Result<Vec<OpsWorkflow>> {
        let mut out: Vec<OpsWorkflow> = self
            .ops_rows(Kind::Workflow)?
            .into_iter()
            .filter_map(|(v, s)| {
                let mut w: OpsWorkflow = serde_json::from_value(v.clone()).ok()?;
                (w.recurrence_every, w.recurrence_unit, w.recurrence_until) = recurrence_of(&v);
                w.steps = v["steps"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(|x| x.as_str().or_else(|| x["title"].as_str()))
                    .map(str::to_owned)
                    .collect();
                w.sync = s;
                Some(w)
            })
            .collect();
        out.sort_by_key(|w| w.title.to_lowercase());
        Ok(out)
    }

    /// Saves a workflow (offline, queued): its steps in order, its
    /// recurrence, whether it fires.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`,
    /// `bad_recurrence`, `bad_date`, `not_found`).
    pub(crate) fn ops_save_workflow(&self, w: &OpsWorkflow) -> Result<String> {
        self.ops_writes(Kind::Workflow)?;
        let steps = w
            .steps
            .iter()
            .map(|s| required(s, 300, "blank_title").map(|t| json!({ "title": t })))
            .collect::<Result<Vec<_>>>()?;
        self.ops_save(
            Kind::Workflow,
            &w.id,
            json!({
                "title": required(&w.title, 300, "blank_title")?, "steps": steps,
                "recurrence": recurrence(w.recurrence_every, &w.recurrence_unit,
                                         w.recurrence_until.as_deref())?,
                "active": w.active,
            }),
        )
    }

    /// The workflows' latest runs, newest first, as the server wrote them.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_workflow_runs(&self) -> Result<Vec<OpsWorkflowRun>> {
        let mut out = self.ops_list(Kind::WorkflowRun, |_: &mut OpsWorkflowRun, _| {})?;
        out.sort_by(|a, b| b.fired_at.cmp(&a.fired_at));
        Ok(out)
    }

    /// Fires an active workflow by hand (online; Work's write;
    /// `ops_start_workflow`), about one linkable record or none: what waits
    /// is sent first, then the server writes the run and an open task per
    /// step, sourced to the run, which are read back. The run's id.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `not_found`, `workflow_paused`,
    /// `no_steps`, `bad_subject`); the remote's errors.
    pub(crate) fn ops_start_workflow(
        &self,
        workflow_id: &str,
        subject_type: Option<&str>,
        subject_id: Option<&str>,
    ) -> Result<String> {
        self.ops_writes(Kind::Task)?;
        let w = self
            .ops_workflows()?
            .into_iter()
            .find(|w| w.id == workflow_id.trim())
            .ok_or_else(|| invalid("not_found"))?;
        if !w.active {
            return Err(invalid("workflow_paused"));
        }
        if w.steps.is_empty() {
            return Err(invalid("no_steps"));
        }
        let subject_type = subject_type.map(str::trim).filter(|s| !s.is_empty());
        let subject_id = optional_id(subject_id).map_err(|_| invalid("bad_subject"))?;
        let subject_type = match (subject_type, &subject_id) {
            (None, Value::Null) => None,
            (Some(t), Value::String(_)) => {
                Some(one_of(t, &crate::ops_records::OPS_LINKABLE, "bad_subject")?)
            }
            _ => return Err(invalid("bad_subject")),
        };
        let mut session = self.fresh_session()?;
        self.ops_sync_now(&mut session)?;
        let answer = self.ops_rpc_in(
            &mut session,
            "ops_start_workflow",
            &json!({ "p_workflow": w.id, "p_subject_type": subject_type,
                     "p_subject_id": subject_id }),
        )?;
        self.ops_pull(&mut session, &[Kind::WorkflowRun, Kind::Task])?;
        Ok(answer["id"].as_str().unwrap_or_default().to_owned())
    }

    /// The approvals, pending first, then newest (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_approvals(&self) -> Result<Vec<OpsApproval>> {
        let mut out = self.ops_list(Kind::Approval, |a: &mut OpsApproval, s| a.sync = s)?;
        out.sort_by(|a, b| {
            (b.status == "pending")
                .cmp(&(a.status == "pending"))
                .then_with(|| b.created_at.cmp(&a.created_at))
        });
        Ok(out)
    }

    /// Asks for an approval of a record (offline, queued): pending, the
    /// member its requester. A subject the member reaches must be stored
    /// here. Its id.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `immutable`, `bad_subject`, `too_long`,
    /// `not_found`, `no_organization`).
    pub(crate) fn ops_request_approval(
        &self,
        subject_type: &str,
        subject_id: &str,
        note: &str,
    ) -> Result<String> {
        self.ops_writes(Kind::Approval)?;
        let subject_type = one_of(subject_type.trim(), &OPS_APPROVAL_SUBJECTS, "bad_subject")?;
        let subject = optional_id(Some(subject_id))?;
        let Value::String(subject) = subject else {
            return Err(invalid("not_found"));
        };
        let kind = Kind::ALL
            .into_iter()
            .find(|k| k.table() == subject_type)
            .ok_or_else(|| invalid("bad_subject"))?;
        if !self.ops_reaches(kind)? || !self.ops_exists(kind, &subject)? {
            return Err(invalid("not_found"));
        }
        if self.ops_is_activation_preview(kind, &subject)? {
            return Err(invalid("immutable"));
        }
        self.ops_save(
            Kind::Approval,
            "",
            json!({
                "subject_type": subject_type, "subject_id": subject, "status": "pending",
                "note": text(note, 2000)?,
                "requested_by_member_id": self.ops_my_member_id()?,
            }),
        )
    }

    /// Decides a pending approval, once (offline, queued): a manager or
    /// above who isn't its requester; stamped with who and when.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `approval_needs_manager`,
    /// `approval_not_own`, `approval_decided`, `too_long`, `not_found`).
    pub(crate) fn ops_decide_approval(&self, id: &str, approve: bool, note: &str) -> Result<()> {
        self.ops_writes(Kind::Approval)?;
        let a: OpsApproval = self.ops_get(Kind::Approval, id)?;
        if a.status != "pending" {
            return Err(invalid("approval_decided"));
        }
        let m = self.ops_active()?;
        if ops_role_rank(&m.role) < 50 {
            return Err(invalid("approval_needs_manager"));
        }
        let me = self.ops_my_member_id()?;
        if me.is_some() && a.requested_by_member_id == me {
            return Err(invalid("approval_not_own"));
        }
        let note = if note.trim().is_empty() {
            a.note.clone()
        } else {
            text(note, 2000)?
        };
        self.ops_save(
            Kind::Approval,
            &a.id,
            json!({
                "status": if approve { "approved" } else { "rejected" }, "note": note,
                "decided_by_member_id": me, "decided_at": now_rfc3339(),
            }),
        )
        .map(|_| ())
    }
}

// ── Helm's suggestions (ADR-0034) ────────────────────────────────────

/// Ops: a new due date, a week on, for one of the member's tasks past its own.
pub const OPS_MOVE_DUE: &str = "ops.move_due";
/// Ops: an approval waiting on the member (a manager or above who didn't
/// ask for it); approving opens it, the decision stays theirs.
pub const OPS_DECIDE_APPROVAL: &str = "ops.decide_approval";
/// How many days an approval waits before Helm brings it up.
pub const OPS_APPROVAL_DAYS: i64 = 2;

#[cfg(feature = "agent")]
#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl OpsCoreRef<'_> {
    /// Helm's proposals, from the organization's work on the device at
    /// `now`: each task of the member's (theirs, or no one's) open and past
    /// its due date, a new date a week on (`record`, undone while the task
    /// still has it); and each approval the member may decide that has
    /// waited [`OPS_APPROVAL_DAYS`] (`remind`: the decision is never made
    /// for them).
    pub(crate) fn ops_agent_candidates(
        &self,
        now: OffsetDateTime,
    ) -> Result<Vec<crate::agent::Candidate>> {
        use crate::agent::Candidate;
        let Some(m) = self.ops_active_membership()? else {
            return Ok(Vec::new());
        };
        let me = (!m.member_id.is_empty()).then(|| m.member_id.clone());
        let fmt = |t: OffsetDateTime| {
            t.format(&time::format_description::well_known::Rfc3339)
                .unwrap_or_default()
        };
        let to = fmt(now + time::Duration::days(7));
        let mut out = Vec::new();
        for t in self.ops_tasks()? {
            if !t.overdue || !t.is_open() || t.activation_preview {
                continue;
            }
            if t.assignee_member_id.is_some() && t.assignee_member_id != me {
                continue;
            }
            let from = t.due_at.clone().unwrap_or_default();
            out.push(Candidate {
                kind: "record",
                action: OPS_MOVE_DUE,
                dedupe: format!("ops.overdue:{}:{from}", t.id),
                subject: vec![t.id.clone()],
                args: vec![
                    t.title.clone(),
                    from.get(..10).unwrap_or_default().to_owned(),
                    to.get(..10).unwrap_or_default().to_owned(),
                ],
                payload: json!({ "task": t.id, "from": from, "to": to }),
                sources: vec![t.id.clone()],
            });
        }
        if crate::ops::ops_role_rank(&m.role) >= crate::ops::ops_role_rank("manager") {
            let waited = fmt(now - time::Duration::days(OPS_APPROVAL_DAYS));
            for a in self.ops_approvals()? {
                let created = a.created_at.clone().unwrap_or_default();
                if a.status != "pending"
                    || a.requested_by_member_id == me
                    || created.is_empty()
                    || created > waited
                {
                    continue;
                }
                out.push(Candidate {
                    kind: "remind",
                    action: OPS_DECIDE_APPROVAL,
                    dedupe: format!("ops.approval:{}", a.id),
                    subject: vec![a.id.clone()],
                    args: vec![
                        a.subject_type.clone(),
                        created.get(..10).unwrap_or_default().to_owned(),
                    ],
                    payload: json!({ "approval": a.id }),
                    sources: vec![a.id.clone()],
                });
            }
        }
        Ok(out)
    }

    fn ops_task_by_id(&self, id: &str) -> Result<Option<OpsTask>> {
        Ok(self.ops_tasks()?.into_iter().find(|t| t.id == id))
    }

    pub(crate) fn ops_agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        let s = |k: &str| payload[k].as_str().unwrap_or_default().to_owned();
        match action {
            OPS_MOVE_DUE => {
                let mut t = self
                    .ops_task_by_id(&s("task"))?
                    .filter(OpsTask::is_open)
                    .ok_or_else(|| crate::error::CoreError::Rejected("gone".into()))?;
                if t.due_at.as_deref().unwrap_or_default() != s("from") {
                    return Err(crate::error::CoreError::Rejected("changed".into()));
                }
                t.due_at = Some(s("to"));
                self.ops_save_task(&t)?;
                Ok(payload.clone())
            }
            OPS_DECIDE_APPROVAL => Ok(Value::Null),
            _ => Err(crate::error::CoreError::Rejected("unknown_action".into())),
        }
    }

    pub(crate) fn ops_agent_can_undo(&self, action: &str, undo: &Value) -> Result<bool> {
        if action != OPS_MOVE_DUE {
            return Ok(false);
        }
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        Ok(self
            .ops_task_by_id(&s("task"))?
            .is_some_and(|t| t.is_open() && t.due_at.as_deref() == Some(s("to").as_str())))
    }

    pub(crate) fn ops_agent_undo(&self, action: &str, undo: &Value) -> Result<()> {
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        let mut t = self
            .ops_task_by_id(&s("task"))?
            .filter(|_| action == OPS_MOVE_DUE)
            .ok_or_else(|| crate::error::CoreError::Rejected("cannot_undo".into()))?;
        t.due_at = Some(s("from"));
        self.ops_save_task(&t)?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ops::testkit::*;
    use serde_json::json;

    #[test]
    fn a_task_moves_as_work_does_and_overdue_is_derived() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let me = core.ops().ops_my_member_id().unwrap();
        let id = core
            .ops()
            .ops_save_task(&OpsTask {
                title: "Renew insurance".into(),
                assignee_member_id: me.clone(),
                due_at: Some("2020-01-01".into()),
                recurrence_every: Some(1),
                recurrence_unit: "year".into(),
                ..Default::default()
            })
            .unwrap();
        let t = core.ops().ops_tasks().unwrap().remove(0);
        assert!(t.overdue && t.is_open());
        assert_eq!(t.due_at.as_deref(), Some("2020-01-01T12:00:00Z"));
        assert_eq!(
            (t.recurrence_every, t.recurrence_unit.as_str()),
            (Some(1), "year")
        );
        assert_eq!(
            refused(core.ops().ops_save_task(&OpsTask {
                title: "x".into(),
                status: "done".into(),
                ..Default::default()
            })),
            "bad_status"
        );
        assert_eq!(
            refused(core.ops().ops_save_task(&OpsTask {
                title: "x".into(),
                source_type: Some("plan_step".into()),
                ..Default::default()
            })),
            "bad_source"
        );
        assert_eq!(
            refused(core.ops().ops_save_task(&OpsTask {
                title: "x".into(),
                recurrence_every: Some(0),
                ..Default::default()
            })),
            "bad_recurrence"
        );
        core.ops().ops_set_task_status(&id, "blocked").unwrap();
        core.ops().ops_set_task_status(&id, "done").unwrap();
        let t = core.ops().ops_tasks().unwrap().remove(0);
        assert!(!t.overdue, "a done task is never late");
        assert_eq!(
            refused(core.ops().ops_set_task_status(&id, "open")),
            "bad_status"
        );
        // Overdue is never stored.
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let row = &s.tables["tasks"][&id];
        assert!(row.get("overdue").is_none());
        assert_eq!(
            row["recurrence"],
            json!({"every": 1, "unit": "year", "until": null})
        );
    }

    #[test]
    fn a_refused_step_holds_activation_until_it_is_corrected() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let plan = core
            .ops()
            .ops_save_plan(&OpsPlan {
                title: "Year end".into(),
                ..Default::default()
            })
            .unwrap();
        let step = core
            .ops()
            .ops_save_plan_step(&OpsPlanStep {
                plan_id: plan.clone(),
                title: "Close the books".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops().ops_activate_plan(&plan, "2026-12-01").unwrap();
        fake.0.lock().unwrap().refuse = Some(("plan_steps".into(), "23514".into()));
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            assert_eq!(s.tables["plans"][&plan]["status"], json!("draft"));
        }
        assert_eq!(
            core.ops().ops_plan_steps(&plan).unwrap()[0]
                .sync
                .error
                .as_deref(),
            Some("bad_value")
        );
        assert!(
            core.ops().ops_plans().unwrap()[0].sync.pending,
            "the activation itself waits rather than half-landing"
        );
        fake.0.lock().unwrap().refuse = None;
        core.ops()
            .ops_save_plan_step(&OpsPlanStep {
                id: step.clone(),
                plan_id: plan.clone(),
                title: "Close the books".into(),
                ..Default::default()
            })
            .unwrap();
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(s.tables["plans"][&plan]["status"], json!("active"));
        assert_eq!(
            s.tables["tasks"]
                .values()
                .filter(|t| t["source_id"] == json!(step))
                .count(),
            1,
            "once every step lands, activation derives its tasks"
        );
    }

    #[test]
    fn a_deferred_activation_retries_exactly_after_a_lost_response() {
        for fail_after in [false, true] {
            let fake = Fake::default();
            let (core, _) = org(&fake);
            let plan = core
                .ops()
                .ops_save_plan(&OpsPlan {
                    title: "Year end".into(),
                    ..Default::default()
                })
                .unwrap();
            let step = core
                .ops()
                .ops_save_plan_step(&OpsPlanStep {
                    plan_id: plan.clone(),
                    title: "Close the books".into(),
                    ..Default::default()
                })
                .unwrap();
            core.ops().ops_activate_plan(&plan, "2026-12-01").unwrap();
            {
                let mut s = fake.0.lock().unwrap();
                s.row_sync_fail_call = Some(3); // plan insert, step insert, activation update
                s.row_sync_fail_after = fail_after;
            }
            assert!(matches!(core.sync(), Err(crate::error::CoreError::Offline)));
            assert!(
                core.ops().ops_plans().unwrap()[0].sync.pending,
                "the activation stays queued until its deferred phase is known"
            );
            {
                let s = fake.0.lock().unwrap();
                assert_eq!(
                    s.tables["plans"][&plan]["status"],
                    json!(if fail_after { "active" } else { "draft" })
                );
            }
            core.sync().unwrap();
            let s = fake.0.lock().unwrap();
            assert_eq!(s.tables["plans"][&plan]["status"], json!("active"));
            assert_eq!(
                s.tables["tasks"]
                    .values()
                    .filter(|t| t["source_id"] == json!(step))
                    .count(),
                1,
                "the exact retry never derives the activation twice"
            );
            drop(s);
            assert!(!core.ops().ops_plans().unwrap()[0].sync.pending);
        }
    }

    #[test]
    #[allow(clippy::too_many_lines)]
    fn a_plan_activates_into_dated_tasks_and_its_steps_keep_their_places() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let me = core.ops().ops_my_member_id().unwrap();
        let plan = core
            .ops()
            .ops_save_plan(&OpsPlan {
                title: "Onboard a client".into(),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_activate_plan(&plan, "2026-12-01")),
            "no_steps"
        );
        let step = |title: &str, offset: u32| OpsPlanStep {
            plan_id: plan.clone(),
            title: title.into(),
            offset_days: offset,
            default_assignee_member_id: me.clone(),
            ..Default::default()
        };
        let kick = core.ops().ops_save_plan_step(&step("Kick-off", 0)).unwrap();
        let collect = core
            .ops()
            .ops_save_plan_step(&step("Collect documents", 7))
            .unwrap();
        let review_step = core
            .ops()
            .ops_save_plan_step(&step("First review", 30))
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_save_plan_step(&OpsPlanStep {
                position: 2,
                ..step("Clash", 1)
            })),
            "bad_position"
        );
        assert_eq!(
            refused(core.ops().ops_save_plan_step(&step("Too far", 3651))),
            "bad_offset"
        );
        core.ops().ops_move_plan_step(&review_step, 1).unwrap();
        let order: Vec<_> = core
            .ops()
            .ops_plan_steps(&plan)
            .unwrap()
            .into_iter()
            .map(|s| (s.id, s.position))
            .collect();
        assert_eq!(
            order,
            vec![
                (review_step.clone(), 1),
                (kick.clone(), 2),
                (collect.clone(), 3)
            ]
        );
        // A save can't activate: the act dates and assigns the steps.
        assert_eq!(
            refused(core.ops().ops_save_plan(&OpsPlan {
                id: plan.clone(),
                title: "x".into(),
                status: "active".into(),
                ..Default::default()
            })),
            "bad_status"
        );
        let tasks = core.ops().ops_activate_plan(&plan, "2026-12-01").unwrap();
        assert_eq!(tasks.len(), 3);
        let all = core.ops().ops_tasks().unwrap();
        let review = all.iter().find(|t| t.title == "First review").unwrap();
        assert_eq!(review.due_at.as_deref(), Some("2026-12-31T12:00:00Z"));
        assert_eq!(review.source_type.as_deref(), Some("plan_step"));
        assert_eq!(review.source_id.as_deref(), Some(review_step.as_str()));
        assert_eq!(review.assignee_member_id, me);
        assert!(review.activation_preview);
        assert_eq!(
            refused(core.ops().ops_set_task_status(&review.id, "done")),
            "immutable",
            "a preview is evidence of activation, not a server task the client may write"
        );
        assert_eq!(
            refused(core.ops().ops_request_approval("tasks", &review.id, "")),
            "immutable",
            "a preview is not yet a record another row may point to"
        );
        assert_eq!(
            refused(core.ops().ops_delete_record("task", &review.id)),
            "immutable",
            "a preview is not deleted as if it were a server task"
        );
        let p = core.ops().ops_plans().unwrap().remove(0);
        assert_eq!(p.status, "active");
        assert!(p.activated_at.is_some());
        assert_eq!(
            refused(core.ops().ops_activate_plan(&plan, "2026-12-01")),
            "bad_status"
        );
        // Sent: new steps land past every other, then the order is set
        // through ops_move_plan_step, never by patching a place.
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            assert!(
                s.sent
                    .iter()
                    .any(|(t, r)| t == "plan_steps" && r["position"].as_i64() > Some(100_000))
            );
            let steps = &s.tables["plan_steps"];
            assert_eq!(steps[&review_step]["position"], json!(1));
            assert_eq!(steps[&kick]["position"], json!(2));
            assert_eq!(steps[&collect]["position"], json!(3));
            assert!(
                !s.sent
                    .iter()
                    .any(|(t, r)| t == "tasks" && r["source_type"] == json!("plan_step")),
                "activation tasks are derived by the server, never queued client copies"
            );
            assert_eq!(
                s.tables["tasks"]
                    .values()
                    .filter(|t| t["source_type"] == json!("plan_step"))
                    .count(),
                3,
                "the server's activation transaction derives them"
            );
        }
        let settled = core.ops().ops_tasks().unwrap();
        assert_eq!(settled.len(), 3);
        assert!(settled.iter().all(|task| !task.activation_preview));
        core.ops().ops_move_plan_step(&kick, 1).unwrap();
        // A new step at the end, offline, while the others move.
        let wrap = core.ops().ops_save_plan_step(&step("Wrap up", 40)).unwrap();
        fake.0.lock().unwrap().log.clear();
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let steps = &s.tables["plan_steps"];
        assert_eq!(steps[&kick]["position"], json!(1));
        assert_eq!(steps[&review_step]["position"], json!(2));
        assert_eq!(steps[&collect]["position"], json!(3));
        assert_eq!(steps[&wrap]["position"], json!(4));
        assert!(s.log.contains(&"rpc ops_move_plan_step".to_owned()));
        assert!(
            !s.patches
                .iter()
                .any(|(t, f)| t == "plan_steps" && f.get("position").is_some()),
            "a held step's place moves only through the RPC"
        );
        drop(s);
        assert_eq!(
            core.ops()
                .ops_plan_steps(&plan)
                .unwrap()
                .iter()
                .map(|s| s.position)
                .collect::<Vec<_>>(),
            vec![1, 2, 3, 4]
        );
        core.ops()
            .ops_save_plan(&OpsPlan {
                id: plan.clone(),
                title: "Onboard".into(),
                status: "archived".into(),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_save_plan(&OpsPlan {
                id: plan,
                title: "x".into(),
                status: "draft".into(),
                ..Default::default()
            })),
            "bad_status"
        );
    }

    #[test]
    fn an_approval_is_decided_once_by_a_manager_who_did_not_ask() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let task = core
            .ops()
            .ops_save_task(&OpsTask {
                title: "Sign the lease".into(),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_request_approval("payroll", &task, "")),
            "bad_subject"
        );
        assert_eq!(
            refused(core.ops().ops_request_approval(
                "tasks",
                &uuid::Uuid::new_v4().to_string(),
                ""
            )),
            "not_found"
        );
        let mine = core
            .ops()
            .ops_request_approval("tasks", &task, "Please sign off")
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_decide_approval(&mine, true, "")),
            "approval_not_own"
        );
        core.sync().unwrap();
        // Someone else's request arrives; a professional can't decide it.
        let theirs = uuid::Uuid::new_v4().to_string();
        let other = fake.0.lock().unwrap().add_member(&org, OTHER, "member");
        fake.0.lock().unwrap().tables.get_mut("approvals").unwrap().insert(
            theirs.clone(),
            json!({"id": theirs, "organization_id": org, "subject_type": "tasks", "subject_id": task,
                   "requested_by_member_id": other, "status": "pending", "note": "",
                   "created_at": "2026-11-23T10:00:00Z"}),
        );
        core.sync().unwrap();
        become_(&core, &fake, &org, "professional", &[], None);
        assert_eq!(
            refused(core.ops().ops_decide_approval(&theirs, true, "")),
            "approval_needs_manager"
        );
        become_(&core, &fake, &org, "manager", &[], None);
        let home = core.ops().ops_home("").unwrap();
        assert_eq!(home.approvals_waiting.len(), 1);
        assert_eq!(home.approvals_waiting[0].id, theirs);
        core.ops()
            .ops_decide_approval(&theirs, false, "Not this quarter")
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_decide_approval(&theirs, true, "")),
            "approval_decided"
        );
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let (_, fields) = s.patches.iter().rfind(|(t, _)| t == "approvals").unwrap();
        // Only what the member decides: the server stamps who and when.
        assert_eq!(
            fields,
            &json!({"status": "rejected", "note": "Not this quarter"})
        );
        assert_eq!(s.tables["approvals"][&theirs]["status"], json!("rejected"));
        let (_, sent) = s
            .sent
            .iter()
            .find(|(t, r)| t == "approvals" && r["id"] == json!(mine))
            .unwrap();
        assert!(
            sent.get("requested_by_member_id").is_none(),
            "the server stamps the requester"
        );
    }

    #[test]
    fn workflow_runs_are_the_servers_and_a_workflow_keeps_its_steps() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let w = core
            .ops()
            .ops_save_workflow(&OpsWorkflow {
                title: "Month-end".into(),
                steps: vec!["Reconcile".into(), "Report".into()],
                recurrence_every: Some(1),
                recurrence_unit: "month".into(),
                active: true,
                ..Default::default()
            })
            .unwrap();
        let run = uuid::Uuid::new_v4().to_string();
        core.sync().unwrap();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("workflow_runs".into())
            .or_default()
            .insert(
                run.clone(),
                json!({"id": run, "organization_id": org, "workflow_id": w, "status": "failed",
                   "error": "no assignee", "fired_at": "2026-11-01T06:00:00Z"}),
            );
        core.sync().unwrap();
        let runs = core.ops().ops_workflow_runs().unwrap();
        assert_eq!(
            (runs[0].status.as_str(), runs[0].error.as_deref()),
            ("failed", Some("no assignee"))
        );
        assert_eq!(
            refused(core.ops().ops_delete_record("workflow_run", &run)),
            "not_allowed"
        );
        let wf = core.ops().ops_workflows().unwrap().remove(0);
        assert_eq!(wf.steps, vec!["Reconcile", "Report"]);
        assert_eq!(wf.recurrence_unit, "month");
        // A workflow's deletion takes its runs, here as on the server.
        core.ops().ops_delete_record("workflow", &w).unwrap();
        assert_eq!(core.ops().ops_workflow_runs().unwrap().len(), 0);
    }

    #[test]
    fn a_member_fires_a_workflow_by_hand_and_the_server_writes_the_run() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let w = core
            .ops()
            .ops_save_workflow(&OpsWorkflow {
                title: "Close the month".into(),
                steps: vec!["Reconcile".into(), "Report".into()],
                active: true,
                ..Default::default()
            })
            .unwrap();
        let paused = core
            .ops()
            .ops_save_workflow(&OpsWorkflow {
                title: "Paused".into(),
                steps: vec!["x".into()],
                active: false,
                ..Default::default()
            })
            .unwrap();
        let task = core
            .ops()
            .ops_save_task(&OpsTask {
                title: "Year-end".into(),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_start_workflow(&paused, None, None)),
            "workflow_paused"
        );
        assert_eq!(
            refused(core.ops().ops_start_workflow(&w, Some("tasks"), None)),
            "bad_subject"
        );
        assert_eq!(
            refused(
                core.ops()
                    .ops_start_workflow(&w, Some("payroll"), Some(&task))
            ),
            "bad_subject"
        );
        assert_eq!(
            refused(
                core.ops()
                    .ops_start_workflow(&uuid::Uuid::new_v4().to_string(), None, None)
            ),
            "not_found"
        );
        // Offline-made, the workflow is sent first; the run and its tasks
        // come back.
        let run = core
            .ops()
            .ops_start_workflow(&w, Some("tasks"), Some(&task))
            .unwrap();
        let runs = core.ops().ops_workflow_runs().unwrap();
        let r = runs.iter().find(|r| r.id == run).unwrap();
        assert_eq!(
            (
                r.status.as_str(),
                r.subject_type.as_deref(),
                r.subject_id.as_deref(),
                r.created_by.as_deref()
            ),
            ("done", Some("tasks"), Some(task.as_str()), Some(USER))
        );
        let made: Vec<_> = core
            .ops()
            .ops_tasks()
            .unwrap()
            .into_iter()
            .filter(|t| t.source_id.as_deref() == Some(run.as_str()))
            .map(|t| (t.title, t.source_type))
            .collect();
        assert_eq!(made.len(), 2);
        assert!(
            made.iter()
                .all(|(_, s)| s.as_deref() == Some("workflow_run"))
        );
        assert!(
            fake.0.lock().unwrap().tables["workflows"].contains_key(&w),
            "sent before the start"
        );
        // A viewer fires nothing: refused before the call.
        become_(&core, &fake, &org, "viewer", &[], None);
        let before = fake.0.lock().unwrap().log.len();
        assert_eq!(
            refused(core.ops().ops_start_workflow(&w, None, None)),
            "not_allowed"
        );
        assert_eq!(fake.0.lock().unwrap().log.len(), before);
    }

    #[test]
    #[cfg(feature = "agent")]
    fn helm_moves_an_overdue_task_of_mine_and_takes_it_back() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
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
        let p = core.agent_proposals().unwrap().remove(0);
        assert_eq!(
            (p.kind.as_str(), p.action.as_str()),
            ("record", OPS_MOVE_DUE)
        );
        assert_eq!(p.args[..2], ["Renew insurance", "2020-01-01"]);
        assert!(core.agent_set_act("record", true).is_err());
        let done = core.agent_approve(&p.id).unwrap();
        assert!(done.undoable);
        let t = core
            .ops()
            .ops_tasks()
            .unwrap()
            .into_iter()
            .find(|t| t.title == "Renew insurance")
            .unwrap();
        assert!(!t.overdue);
        core.agent_undo(&p.id).unwrap();
        let t = core
            .ops()
            .ops_tasks()
            .unwrap()
            .into_iter()
            .find(|t| t.title == "Renew insurance")
            .unwrap();
        assert_eq!(t.due_at.as_deref(), Some("2020-01-01T12:00:00Z"));
    }

    #[test]
    #[cfg(feature = "agent")]
    fn helm_does_not_offer_activation_preview_tasks() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let me = core.ops().ops_my_member_id().unwrap();
        let id = uuid::Uuid::new_v4().to_string();
        core.db()
            .ops_put_quiet(
                Kind::Task,
                &org,
                &id,
                &json!({
                    "id": id,
                    "organization_id": org,
                    "title": "Preview",
                    "assignee_member_id": me,
                    "due_at": "2020-01-01T12:00:00Z",
                    "status": "open",
                    "priority": "normal",
                    "source_type": "plan_step",
                    "source_id": uuid::Uuid::new_v4().to_string(),
                    crate::ops::ACTIVATION_PREVIEW: true,
                    "created_at": "2020-01-01T12:00:00Z",
                }),
            )
            .unwrap();

        core.agent_set_level("prepare").unwrap();

        assert_eq!(core.agent_run().unwrap().proposed, 0);
    }

    #[test]
    fn organization_ceilings_arrive_with_ops_memberships() {
        let fake = Fake::default();
        let core = core(&fake);
        let orgs: Vec<String> = {
            let mut server = fake.0.lock().unwrap();
            (0usize..=1000)
                .map(|index| {
                    let org = format!("00000000-0000-4000-8000-{:012x}", index + 1);
                    server.orgs.insert(org.clone(), format!("Fixture {index}"));
                    server.add_member(&org, USER, "member");
                    org
                })
                .collect()
        };

        core.ops().ops_door().unwrap();

        let missing = orgs
            .iter()
            .filter(|org| {
                core.ops().set_ops_active_organization(org).unwrap();
                let caps = core.ops().ops_agent_ceiling().unwrap();
                caps.len() == crate::agent::KINDS.len() && caps.iter().all(|cap| cap.level == "off")
            })
            .count();
        assert_eq!(missing, 0, "capped ceiling evidence must not be incomplete");
        assert!(
            !fake
                .0
                .lock()
                .unwrap()
                .read_paths
                .iter()
                .any(|path| path.starts_with("/rest/v1/organizations?")),
            "the memberships RPC carries the ceiling; no capped dependent read remains"
        );
    }

    #[test]
    #[cfg(feature = "agent")]
    fn revoked_membership_erases_cached_rows_queued_writes_and_proposals() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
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
        assert_ne!(core.agent_proposals().unwrap().len(), 0);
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

        let member_id = core.ops().ops_my_member_id().unwrap().unwrap();
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("organization_members")
            .unwrap()
            .remove(&member_id);
        core.sync().unwrap();

        assert_eq!(core.ops().ops_memberships().unwrap().len(), 0);
        assert_eq!(core.ops().ops_tasks().unwrap().len(), 0);
        let cached: i64 = core
            .db()
            .conn
            .query_row(
                "SELECT COUNT(*) FROM ops_records WHERE organization_id = ?1",
                [&org],
                |row| row.get(0),
            )
            .unwrap();
        assert_eq!(cached, 0);
        assert_eq!(core.agent_proposals().unwrap().len(), 0);
        assert_eq!(core.agent_log(10).unwrap().len(), 0);
        assert!(
            fake.0
                .lock()
                .unwrap()
                .tables
                .get("tasks")
                .is_none_or(std::collections::BTreeMap::is_empty),
            "a queued write must not reach the server after membership revocation"
        );
    }

    #[test]
    #[cfg(feature = "agent")]
    fn the_organizations_ceiling_lowers_helm() {
        use crate::agent::AgentCap;
        let cap = |kind: &str, level: &str| AgentCap {
            kind: kind.into(),
            level: level.into(),
        };
        let fake = Fake::default();
        let (core, _) = org(&fake);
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
        let waiting = core.agent_proposals().unwrap().remove(0);

        assert!(
            core.ops()
                .ops_set_agent_ceiling(&[cap("spend", "off")])
                .is_err()
        );
        assert!(
            core.ops()
                .ops_set_agent_ceiling(&[cap("send", "always")])
                .is_err()
        );
        let set = core
            .ops()
            .ops_set_agent_ceiling(&[cap("record", "off"), cap("remind", "prepare")])
            .unwrap();
        assert_eq!(set, vec![cap("remind", "prepare"), cap("record", "off")]);
        assert_eq!(core.agent_settings().unwrap().org_caps, set);
        assert_eq!(core.agent_proposals().unwrap().len(), 0);
        assert!(matches!(
            core.agent_approve(&waiting.id),
            Err(crate::CoreError::Rejected(c)) if c == "org_ceiling"
        ));
        assert_eq!(core.agent_run().unwrap().proposed, 0);
        assert_eq!(
            core.agent_effective("record").unwrap(),
            crate::agent::Level::Off
        );
        assert_eq!(
            fake.0.lock().unwrap().patches.last().unwrap().1,
            json!({"agent_ceiling": {"record": "off", "remind": "prepare"}})
        );
        core.ops().ops_set_agent_ceiling(&[]).unwrap();
        assert_eq!(
            core.agent_effective("record").unwrap(),
            crate::agent::Level::Prepare
        );
    }
}

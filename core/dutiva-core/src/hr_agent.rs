//! HR's assistant sweep rules (ADR-0034): what the workspace proposes,
//! how applying it is checked again, and how it can be taken back.
//!
//! The shared scheme lives in `agent.rs`; these are only HR's candidates
//! and actions.

use serde_json::{Value, json};

use crate::agent::Candidate;
use crate::error::{CoreError, Result};
use crate::hr_work::HrCoreRef;

fn rejected(code: &str) -> CoreError {
    CoreError::Rejected(code.into())
}

/// HR: a task to renew a certification or document that expires soon.
pub const HR_RENEWAL_TASK: &str = "hr.renewal_task";
/// HR: a task to review a policy that is due for review.
pub const HR_POLICY_TASK: &str = "hr.policy_task";
/// HR: a task to hold a performance review that comes up soon.
pub const HR_REVIEW_TASK: &str = "hr.review_task";
/// HR: a new due date for a task past its own.
pub const HR_MOVE_DUE: &str = "hr.move_due";
/// HR: a new person's first weeks, as several tasks approved together.
pub const HR_ONBOARDING: &str = "hr.onboarding";
/// HR: one task of a grouped proposal (a step's words).
pub const HR_TASK_STEP: &str = "hr.task";
/// How many days before a start date HR proposes the first weeks.
pub const HR_ONBOARD_AHEAD: i64 = 14;
/// How many days after a start date it still does.
pub const HR_ONBOARD_SINCE: i64 = 7;
/// How many days ahead an expiry makes HR propose its renewal.
pub const HR_EXPIRY_DAYS: i64 = 30;
/// How many days ahead a review's next date makes HR propose its task.
pub const HR_REVIEW_DAYS: i64 = 14;
/// How many days a policy's review task is given.
pub const HR_POLICY_DUE_DAYS: i64 = 14;
/// How many days from today an overdue task's new date is.
pub const HR_MOVE_DAYS: i64 = 7;

fn ymd(d: time::Date) -> String {
    format!("{:04}-{:02}-{:02}", d.year(), u8::from(d.month()), d.day())
}

/// A task's words in the organization's language (`EN`, `FR` or `BOTH`):
/// the task is a record the whole team reads, so it is written once, in
/// their language, not the member's.
fn hr_words(language: &str, en: &str, fr: &str) -> String {
    match language {
        "FR" => fr.to_owned(),
        "BOTH" => format!("{en} / {fr}"),
        _ => en.to_owned(),
    }
}

fn hr_open(t: &crate::hr_compliance::HrTask) -> bool {
    !matches!(t.status.as_str(), "completed" | "cancelled")
}

fn hr_field(r: &crate::hr_more::HrGenericRecord, k: &str) -> String {
    r.values
        .iter()
        .find(|v| v.key == k)
        .map_or_else(String::new, |v| v.value.clone())
}

/// What HR's look reads once: the organization's language, today, the
/// people's names and the unfinished tasks' titles.
struct HrSweep {
    lang: String,
    today: time::Date,
    names: std::collections::BTreeMap<String, String>,
    titles: std::collections::BTreeSet<String>,
}

impl HrSweep {
    fn day(&self, n: i64) -> String {
        ymd(self.today + time::Duration::days(n))
    }

    fn words(&self, en: &str, fr: &str) -> String {
        hr_words(&self.lang, en, fr)
    }

    /// A task proposal, unless an unfinished task already has its title.
    #[allow(clippy::too_many_arguments)]
    fn task(
        &self,
        action: &'static str,
        dedupe: String,
        subject: &str,
        args: Vec<String>,
        title: &str,
        fields: (&str, &str, String),
        source: &str,
    ) -> Option<Candidate> {
        if self.titles.contains(&title.trim().to_lowercase()) {
            return None;
        }
        let (category, priority, due) = fields;
        Some(Candidate {
            kind: "record",
            action,
            dedupe,
            subject: vec![subject.to_owned()],
            args,
            payload: json!({
                "title": title.trim(), "category": category,
                "priority": priority, "due": due,
            }),
            sources: vec![source.to_owned()],
        })
    }

    fn person(&self, id: Option<&String>) -> String {
        id.and_then(|p| self.names.get(p))
            .cloned()
            .unwrap_or_default()
    }

    fn expiries(&self, records: &[crate::hr_more::HrGenericRecord]) -> Vec<Candidate> {
        let now = self.day(0);
        records
            .iter()
            .filter_map(|r| {
                let (name, ends) = (hr_field(r, "name"), hr_field(r, "expiry_date"));
                if ends.is_empty() || ends > self.day(HR_EXPIRY_DAYS) {
                    return None;
                }
                let person = self.person(r.person_id.as_ref());
                let what = if person.is_empty() {
                    name.clone()
                } else {
                    format!("{name} ({person})")
                };
                let title = self.words(&format!("Renew {what}"), &format!("Renouveler : {what}"));
                let priority = if ends <= self.day(7) {
                    "high"
                } else {
                    "medium"
                };
                let due = if ends < now {
                    now.clone()
                } else {
                    ends.clone()
                };
                self.task(
                    HR_RENEWAL_TASK,
                    format!("hr.expiry:{}:{ends}", r.id),
                    &r.id,
                    vec![name, person, ends],
                    &title,
                    ("renewal", priority, due),
                    &r.id,
                )
            })
            .collect()
    }

    fn policies(&self, policies: &[crate::hr_compliance::HrPolicy], every: u32) -> Vec<Candidate> {
        let every = i64::from(every.max(1));
        policies
            .iter()
            .filter_map(|p| {
                let last = p.last_reviewed.clone().unwrap_or_default();
                let why = match p.status.as_str() {
                    "needs_review" => "needs_review",
                    "missing" => "missing",
                    _ if last.is_empty() || last <= self.day(-every) => "overdue",
                    _ => return None,
                };
                let title = self.words(
                    &format!("Review the policy: {}", p.name),
                    &format!("Réviser la politique : {}", p.name),
                );
                let priority = if why == "missing" { "high" } else { "medium" };
                self.task(
                    HR_POLICY_TASK,
                    format!("hr.policy:{}:{why}:{last}", p.id),
                    &p.id,
                    vec![p.name.clone(), why.into(), last],
                    &title,
                    ("policy", priority, self.day(HR_POLICY_DUE_DAYS)),
                    &p.id,
                )
            })
            .collect()
    }

    /// Each person's latest review (records come newest first).
    fn reviews(&self, records: &[crate::hr_more::HrGenericRecord]) -> Vec<Candidate> {
        let now = self.day(0);
        let mut seen = std::collections::BTreeSet::new();
        records
            .iter()
            .filter_map(|r| {
                let pid = r.person_id.clone()?;
                if !seen.insert(pid.clone()) {
                    return None;
                }
                let next = hr_field(r, "next_review_date");
                if next.is_empty() || next > self.day(HR_REVIEW_DAYS) {
                    return None;
                }
                let person = self.person(Some(&pid));
                let title = self.words(
                    &format!("Performance review: {person}"),
                    &format!("Évaluation du rendement : {person}"),
                );
                let due = if next < now {
                    now.clone()
                } else {
                    next.clone()
                };
                self.task(
                    HR_REVIEW_TASK,
                    format!("hr.review:{pid}:{next}"),
                    &pid,
                    vec![person, next],
                    &title,
                    ("review", "medium", due),
                    &r.id,
                )
            })
            .collect()
    }

    /// A person starting soon (or just started), with no unfinished task
    /// in their name yet: their first weeks, as tasks approved together.
    fn onboarding(&self, people: &[crate::hr_work::HrPerson]) -> Vec<Candidate> {
        people
            .iter()
            .filter(|p| p.status == "active" && p.termination_date.is_none())
            .filter_map(|p| {
                let start = p.start_date.clone()?;
                let start = start.get(..10)?.to_owned();
                if start < self.day(-HR_ONBOARD_SINCE) || start > self.day(HR_ONBOARD_AHEAD) {
                    return None;
                }
                let name = p.name.trim();
                let low = name.to_lowercase();
                if name.is_empty() || self.titles.iter().any(|t| t.contains(&low)) {
                    return None;
                }
                let first = time::Date::parse(
                    &start,
                    time::macros::format_description!("[year]-[month]-[day]"),
                )
                .ok()?;
                let on = |n: i64| {
                    let d = ymd(first + time::Duration::days(n));
                    if d < self.day(0) { self.day(0) } else { d }
                };
                let mut steps = vec![
                    (
                        self.words(
                            &format!("Prepare {name}'s first day"),
                            &format!("Préparer la première journée de {name}"),
                        ),
                        "high",
                        on(-1),
                    ),
                    (
                        self.words(
                            &format!("Go over the policies with {name}"),
                            &format!("Passer en revue les politiques avec {name}"),
                        ),
                        "medium",
                        on(7),
                    ),
                    (
                        self.words(
                            &format!("30-day check-in with {name}"),
                            &format!("Rencontre des 30 jours avec {name}"),
                        ),
                        "medium",
                        on(30),
                    ),
                ];
                if let Some(end) = p.probation_end_date.as_deref().and_then(|d| d.get(..10)) {
                    steps.push((
                        self.words(
                            &format!("Probation review: {name}"),
                            &format!("Fin de la période d'essai : {name}"),
                        ),
                        "medium",
                        if end < self.day(0).as_str() {
                            self.day(0)
                        } else {
                            end.to_owned()
                        },
                    ));
                }
                Some(Candidate {
                    kind: "record",
                    action: HR_ONBOARDING,
                    dedupe: format!("hr.onboarding:{}:{start}", p.id),
                    subject: vec![p.id.clone()],
                    args: vec![name.to_owned(), start.clone(), steps.len().to_string()],
                    payload: json!({
                        "steps": steps.iter().map(|(title, priority, due)| json!({
                            "action": HR_TASK_STEP,
                            "args": [title, due],
                            "title": title, "category": "onboarding",
                            "priority": priority, "due": due,
                        })).collect::<Vec<_>>(),
                    }),
                    sources: vec![p.id.clone()],
                })
            })
            .collect()
    }

    fn overdue(&self, tasks: &[crate::hr_compliance::HrTask]) -> Vec<Candidate> {
        let now = self.day(0);
        let to = self.day(HR_MOVE_DAYS);
        tasks
            .iter()
            .filter(|t| hr_open(t))
            .filter_map(|t| {
                let due = t.due_date.clone().filter(|d| *d < now)?;
                Some(Candidate {
                    kind: "record",
                    action: HR_MOVE_DUE,
                    dedupe: format!("hr.overdue:{}:{due}", t.id),
                    subject: vec![t.id.clone()],
                    args: vec![t.title.clone(), due.clone(), to.clone()],
                    payload: json!({ "task": t.id, "from": due, "to": to }),
                    sources: vec![t.id.clone()],
                })
            })
            .collect()
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl HrCoreRef<'_> {
    /// HR's proposals, all `record` (a task or a due date the team sees),
    /// so none ever runs alone. From the organization's records on the
    /// device, as of `today`:
    ///
    /// - **An expiry.** A certification or document that expires within
    ///   [`HR_EXPIRY_DAYS`] (or has): a `renewal` task due that day.
    /// - **A policy due for review.** Marked `needs_review` or `missing`,
    ///   or last reviewed longer ago than the organization's
    ///   `policy_review_days`: a `policy` task due in
    ///   [`HR_POLICY_DUE_DAYS`].
    /// - **A review coming up.** A person's latest review names a next date
    ///   within [`HR_REVIEW_DAYS`]: a `review` task due that day.
    /// - **An overdue task.** An unfinished task past its due date: a new
    ///   date [`HR_MOVE_DAYS`] from today.
    ///
    /// Nothing is proposed that the member could not write, and no task is
    /// proposed while an unfinished one of the same title exists.
    pub(crate) fn hr_agent_candidates(&self, today: time::Date) -> Result<Vec<Candidate>> {
        use crate::hr_work::Kind;
        if self.hr_active_membership()?.is_none() || self.hr_writer(Kind::Task).is_err() {
            return Ok(Vec::new());
        }
        let org = self.hr_organization()?;
        let tasks = self.hr_tasks()?;
        let sweep = HrSweep {
            lang: org.default_language.clone(),
            today,
            names: self
                .hr_people()?
                .into_iter()
                .map(|p| (p.id, p.name))
                .collect(),
            titles: tasks
                .iter()
                .filter(|t| hr_open(t))
                .map(|t| t.title.trim().to_lowercase())
                .collect(),
        };
        let people = self.hr_people()?;
        let mut out = Vec::new();
        out.extend(sweep.onboarding(&people));
        out.extend(sweep.expiries(&self.hr_records("expiry", None)?));
        out.extend(sweep.policies(&self.hr_policies()?, org.policy_review_days));
        out.extend(sweep.reviews(&self.hr_records("review", None)?));
        out.extend(sweep.overdue(&tasks));
        Ok(out)
    }

    pub(crate) fn hr_agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        use crate::hr_compliance::HrTask;
        let s = |k: &str| payload[k].as_str().unwrap_or_default().to_owned();
        match action {
            HR_RENEWAL_TASK | HR_POLICY_TASK | HR_REVIEW_TASK => {
                let title = s("title");
                // Checked again: no unfinished task of that title since.
                if self
                    .hr_tasks()?
                    .iter()
                    .any(|t| hr_open(t) && t.title.trim().eq_ignore_ascii_case(title.trim()))
                {
                    return Err(rejected("changed"));
                }
                let id = self.hr_save_task(HrTask {
                    title,
                    category: s("category"),
                    priority: s("priority"),
                    status: "open".into(),
                    due_date: Some(s("due")),
                    ..HrTask::default()
                })?;
                Ok(json!({ "task": id }))
            }
            crate::hr_actions::HR_ADVISOR_ACTION => self.hr_advisor_agent_do(payload),
            crate::hr_actions::HR_ADVISOR_PLAN => self.hr_advisor_plan_do(payload),
            HR_ONBOARDING => {
                // Each step a task, those whose title an unfinished task
                // already has left out; all or nothing written here.
                let open: std::collections::BTreeSet<String> = self
                    .hr_tasks()?
                    .iter()
                    .filter(|t| hr_open(t))
                    .map(|t| t.title.trim().to_lowercase())
                    .collect();
                let steps = payload["steps"].as_array().cloned().unwrap_or_default();
                let fresh: Vec<&Value> = steps
                    .iter()
                    .filter(|st| {
                        !open.contains(
                            &st["title"]
                                .as_str()
                                .unwrap_or_default()
                                .trim()
                                .to_lowercase(),
                        )
                    })
                    .collect();
                if fresh.is_empty() {
                    return Err(rejected("changed"));
                }
                let mut made = Vec::new();
                for st in fresh {
                    let g = |k: &str| st[k].as_str().unwrap_or_default().to_owned();
                    made.push(self.hr_save_task(HrTask {
                        title: g("title"),
                        category: g("category"),
                        priority: g("priority"),
                        status: "open".into(),
                        due_date: Some(g("due")),
                        ..HrTask::default()
                    })?);
                }
                Ok(json!({ "tasks": made }))
            }
            HR_MOVE_DUE => {
                let (id, from, to) = (s("task"), s("from"), s("to"));
                let mut t = self
                    .hr_task_by_id(&id)?
                    .filter(|t| !matches!(t.status.as_str(), "completed" | "cancelled"))
                    .ok_or_else(|| rejected("gone"))?;
                if t.due_date.as_deref() != Some(from.as_str()) {
                    return Err(rejected("changed"));
                }
                t.due_date = Some(to.clone());
                self.hr_save_task(t)?;
                Ok(json!({ "task": id, "from": from, "to": to }))
            }
            _ => Err(rejected("unknown_action")),
        }
    }

    pub(crate) fn hr_agent_can_undo(&self, action: &str, undo: &Value) -> Result<bool> {
        if action == crate::hr_actions::HR_ADVISOR_PLAN {
            return self.hr_advisor_plan_can_undo(undo);
        }
        if action == HR_ONBOARDING {
            // While any of its tasks is still untouched.
            let tasks = self.hr_tasks()?;
            return Ok(undo["tasks"].as_array().is_some_and(|ids| {
                ids.iter()
                    .filter_map(Value::as_str)
                    .any(|id| tasks.iter().any(|t| t.id == id && t.status == "open"))
            }));
        }
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        let Some(t) = self.hr_task_by_id(&s("task"))? else {
            return Ok(false);
        };
        Ok(match action {
            // A task made and not yet touched: it is cancelled, never
            // deleted (the team may have seen it).
            HR_RENEWAL_TASK | HR_POLICY_TASK | HR_REVIEW_TASK => t.status == "open",
            HR_MOVE_DUE => {
                !matches!(t.status.as_str(), "completed" | "cancelled")
                    && t.due_date.as_deref() == Some(s("to").as_str())
            }
            _ => false,
        })
    }

    pub(crate) fn hr_agent_undo(&self, action: &str, undo: &Value) -> Result<()> {
        if action == crate::hr_actions::HR_ADVISOR_PLAN {
            return self.hr_advisor_plan_undo(undo);
        }
        if action == HR_ONBOARDING {
            // The untouched ones are cancelled; one already worked on stays.
            for id in undo["tasks"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(Value::as_str)
            {
                if let Some(mut t) = self.hr_task_by_id(id)?.filter(|t| t.status == "open") {
                    t.status = "cancelled".into();
                    self.hr_save_task(t)?;
                }
            }
            return Ok(());
        }
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        let mut t = self
            .hr_task_by_id(&s("task"))?
            .ok_or_else(|| rejected("cannot_undo"))?;
        match action {
            HR_RENEWAL_TASK | HR_POLICY_TASK | HR_REVIEW_TASK => t.status = "cancelled".into(),
            HR_MOVE_DUE => t.due_date = Some(s("from")),
            _ => return Err(rejected("cannot_undo")),
        }
        self.hr_save_task(t)?;
        Ok(())
    }
}

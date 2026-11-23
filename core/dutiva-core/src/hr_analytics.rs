//! Dutiva HR's analytics (ADR-0020, decision 1): every figure the web's
//! Analytics page shows for HR's own modules, computed on the device from
//! its copy, offline, the same way the web computes them (its
//! `aggregation.ts` and `cardRows.ts`).
//!
//! - **Score**: the compliance score now and its last six months (the
//!   server's monthly snapshots, then this month live), with the change
//!   since the window's first month.
//! - **Needs attention**: dated open tasks, open cases and obligations
//!   without evidence, expired certifications, and documents expired or
//!   due within 30 days; soonest first, five shown, all counted. Overdue
//!   is before today; due soon is within 14 days.
//! - **Headcount** by jurisdiction (active and on leave).
//! - **Open cases** by age: count, average and oldest, in days.
//! - **Expiries**: certifications and documents in four buckets (expired,
//!   30, 60, 90 days); later ones are left out, the cards look a quarter
//!   ahead.
//! - **Service milestones**: probations ending within 30 days, and whether
//!   a review task is open for each.
//! - **Leave**: current leaves, then anyone marked on leave without one.
//! - **Turnover**: separations over the last 365 days over the average
//!   headcount (the snapshots' months in that window, else today's), in
//!   tenths of a percent, and its change since last month; none without a
//!   termination date or a headcount. No rate is better than a made-up one.
//!
//! "Today" is the member's local day, passed in, so every figure is
//! repeatable. The other products' cards (communications, security,
//! operations, governance, revenue, specialists) are not HR's and are not
//! here; policy acknowledgments have no data source yet, on the web too.

use std::collections::{HashMap, HashSet};

use crate::api::Core;
use crate::error::Result;
use crate::hr_access::{HrModule, module_visible};
use crate::hr_compliance::{HrObligation, HrScoreSnapshot, HrTask};
use crate::hr_more::HrGenericRecord;
use crate::hr_work::{HrCase, HrPerson, Kind, invalid};

const WINDOW_MONTHS: usize = 6;
const ATTENTION_SHOWN: usize = 5;
const DUE_SOON_DAYS: i64 = 14;

/// One month's value.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrMonthPoint {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The value that month.
    pub value: u32,
}

/// One item that needs attention.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrAttention {
    /// `task`, `case`, `obligation`, `certification` or `document`.
    pub kind: String,
    /// The record's id.
    pub id: String,
    /// Its title (an expiry's name).
    pub title: String,
    /// The person it concerns, if any.
    pub person_id: Option<String>,
    /// That person's name.
    pub person_name: Option<String>,
    /// Its jurisdiction, if it has one.
    pub jurisdiction: Option<String>,
    /// When it is due (`YYYY-MM-DD`).
    pub due: String,
    /// Days until then; negative when overdue.
    pub days: i64,
    /// `overdue`, `due_soon` or `upcoming`.
    pub status: String,
}

/// A count under a key.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrCount {
    /// The key (a jurisdiction).
    pub key: String,
    /// How many.
    pub value: u32,
}

/// An open case and how long it has been open.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrAgedCase {
    /// The case's id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// Whole days open.
    pub days: i64,
}

/// One dated expiry.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrExpiry {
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrExpiries {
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

/// A probation ending soon.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrMilestone {
    /// The person.
    pub person_id: String,
    /// Their name.
    pub name: String,
    /// Their title, if any.
    pub title: Option<String>,
    /// Their jurisdiction.
    pub jurisdiction: String,
    /// When the probation ends (`YYYY-MM-DD`).
    pub ends: String,
    /// Days left.
    pub days_left: i64,
    /// An open review task exists for them.
    pub review_task: bool,
}

/// Someone on leave now.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrLeaveNow {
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

/// Everything the analytics page shows.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrAnalytics {
    /// The score now, if anything counts yet.
    pub score: Option<u32>,
    /// Held at the ceiling by an open critical finding.
    pub capped: bool,
    /// The score's last six months, this one last.
    pub score_history: Vec<HrMonthPoint>,
    /// The change since the window's first month (two months or more).
    pub score_delta: Option<i64>,
    /// The items shown, at most five.
    pub attention: Vec<HrAttention>,
    /// All the items that need attention.
    pub attention_total: u32,
    /// People active or on leave.
    pub active: u32,
    /// Them by jurisdiction, most first.
    pub headcount: Vec<HrCount>,
    /// The headcount's last six months, this one last.
    pub headcount_history: Vec<HrMonthPoint>,
    /// Open cases, oldest first.
    pub open_cases: Vec<HrAgedCase>,
    /// Their average age in days (rounded); 0 with none.
    pub case_average_days: i64,
    /// Certifications and training.
    pub certifications: HrExpiries,
    /// Documents (permits, licences).
    pub documents: HrExpiries,
    /// Whether anyone has a probation end date.
    pub has_probation_dates: bool,
    /// Probations ending within 30 days, soonest first.
    pub milestones: Vec<HrMilestone>,
    /// Who is on leave now, back soonest first.
    pub on_leave: Vec<HrLeaveNow>,
    /// Turnover over the last 365 days, in tenths of a percent.
    pub turnover_tenths: Option<u32>,
    /// Its change since the end of last month, in tenths.
    pub turnover_delta_tenths: Option<i64>,
}

/// A leave record as analytics reads it.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct LeaveRow {
    /// Its id.
    pub id: String,
    /// Whose.
    pub person_id: String,
    /// Its type.
    pub leave_type: String,
    /// Protected.
    pub protected: bool,
    /// Expected back.
    pub returns: Option<String>,
    /// When it ended, if it did.
    pub ended_on: Option<String>,
}

/// An expiry record as analytics reads it.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct ExpiryRow {
    /// Its id.
    pub id: String,
    /// Whose.
    pub person_id: Option<String>,
    /// What expires.
    pub name: String,
    /// `certification` or `document`.
    pub kind: String,
    /// When (`YYYY-MM-DD`).
    pub expiry: String,
}

/// What the figures are computed from.
#[derive(Clone, Debug, Default)]
pub struct Inputs {
    /// The score now and whether it is capped.
    pub score: (Option<u32>, bool),
    /// The server's monthly snapshots.
    pub snapshots: Vec<HrScoreSnapshot>,
    /// People.
    pub people: Vec<HrPerson>,
    /// Cases.
    pub cases: Vec<HrCase>,
    /// Tasks.
    pub tasks: Vec<HrTask>,
    /// People with an open probation review task.
    pub reviewed: HashSet<String>,
    /// Obligations.
    pub obligations: Vec<HrObligation>,
    /// Expiry records.
    pub expiries: Vec<ExpiryRow>,
    /// Leaves.
    pub leaves: Vec<LeaveRow>,
}

fn date(iso: &str) -> Option<time::Date> {
    let fmt = time::macros::format_description!("[year]-[month]-[day]");
    time::Date::parse(iso.get(..10)?, fmt).ok()
}

/// Whole days from `from` to `to`; `None` when either is not a date.
fn days(from: &str, to: &str) -> Option<i64> {
    Some((date(to)? - date(from)?).whole_days())
}

fn shift(iso: &str, by: i64) -> String {
    date(iso).map_or_else(
        || iso.to_owned(),
        |d| (d + time::Duration::days(by)).to_string(),
    )
}

fn count(n: usize) -> i64 {
    i64::try_from(n).unwrap_or(i64::MAX)
}

/// `n / d` rounded half up, for non-negative values.
fn round_div(n: i64, d: i64) -> i64 {
    debug_assert!(d > 0);
    (2 * n + d) / (2 * d)
}

/// The mean of the points in `(after, until]` as (sum, count).
fn mean_in(points: &[(String, u32)], after: &str, until: &str) -> Option<(i64, i64)> {
    let inside: Vec<i64> = points
        .iter()
        .filter(|(m, _)| m.as_str() > after && m.as_str() <= until)
        .map(|(_, v)| i64::from(*v))
        .collect();
    (!inside.is_empty()).then(|| (inside.iter().sum(), count(inside.len())))
}

/// Separations in `(end - 365, end]` over the mean headcount, in tenths.
fn turnover(terminations: &[&str], end: &str, mean: Option<(i64, i64)>) -> Option<i64> {
    let (sum, months) = mean?;
    if sum <= 0 {
        return None;
    }
    let start = shift(end, -365);
    let gone = terminations
        .iter()
        .filter(|d| **d > start.as_str() && **d <= end)
        .count();
    let gone = count(gone);
    Some(round_div(gone * 1000 * months, sum))
}

fn buckets(rows: Vec<HrExpiry>, today: &str, has_records: bool) -> HrExpiries {
    let mut out = HrExpiries {
        has_records,
        ..HrExpiries::default()
    };
    let mut rows: Vec<(i64, HrExpiry)> = rows
        .into_iter()
        .filter_map(|e| Some((days(today, &e.expiry)?, e)))
        .filter(|(d, _)| *d <= 90)
        .collect();
    rows.sort_by(|a, b| {
        a.1.expiry
            .cmp(&b.1.expiry)
            .then_with(|| a.1.id.cmp(&b.1.id))
    });
    for (d, mut e) in rows {
        match d {
            ..0 => out.expired += 1,
            0..=30 => out.within_30 += 1,
            31..=60 => out.within_60 += 1,
            _ => out.within_90 += 1,
        }
        e.expired = d < 0;
        out.rows.push(e);
    }
    out
}

/// Every figure, from `inputs`, as of `today` (`YYYY-MM-DD`).
#[must_use]
#[allow(clippy::too_many_lines)] // One page of figures, each a few lines.
pub fn hr_analytics_of(inputs: &Inputs, today: &str) -> HrAnalytics {
    let month = format!("{}-01", today.get(..7).unwrap_or(today));
    let mut snapshots = inputs.snapshots.clone();
    snapshots.sort_by(|a, b| a.month.cmp(&b.month));
    let past = || snapshots.iter().filter(|s| s.month < month);
    let names: HashMap<&str, &HrPerson> =
        inputs.people.iter().map(|p| (p.id.as_str(), p)).collect();
    let mut out = HrAnalytics {
        score: inputs.score.0,
        capped: inputs.score.1,
        ..HrAnalytics::default()
    };

    // The score's window.
    if let Some(now) = inputs.score.0 {
        let mut h: Vec<HrMonthPoint> = past()
            .map(|s| HrMonthPoint {
                month: s.month.clone(),
                value: s.score,
            })
            .collect();
        h.push(HrMonthPoint {
            month: month.clone(),
            value: now,
        });
        let h = h.split_off(h.len().saturating_sub(WINDOW_MONTHS));
        if h.len() >= 2 {
            out.score_delta = Some(i64::from(h[h.len() - 1].value) - i64::from(h[0].value));
        }
        out.score_history = h;
    }

    // Headcount.
    let active: Vec<&HrPerson> = inputs
        .people
        .iter()
        .filter(|p| p.status != "terminated")
        .collect();
    out.active = u32::try_from(active.len()).unwrap_or(u32::MAX);
    let mut by: HashMap<&str, u32> = HashMap::new();
    for p in &active {
        *by.entry(p.jurisdiction.as_str()).or_default() += 1;
    }
    let mut counts: Vec<HrCount> = by
        .into_iter()
        .map(|(k, v)| HrCount {
            key: k.to_owned(),
            value: v,
        })
        .collect();
    counts.sort_by(|a, b| b.value.cmp(&a.value).then_with(|| a.key.cmp(&b.key)));
    out.headcount = counts;
    let mut hc: Vec<(String, u32)> = past()
        .filter_map(|s| Some((s.month.clone(), s.headcount?)))
        .collect();
    hc.push((month.clone(), out.active));
    let hc = hc.split_off(hc.len().saturating_sub(WINDOW_MONTHS));
    out.headcount_history = hc
        .iter()
        .map(|(m, v)| HrMonthPoint {
            month: m.clone(),
            value: *v,
        })
        .collect();

    // Turnover.
    let terminations: Vec<&str> = inputs
        .people
        .iter()
        .filter_map(|p| p.termination_date.as_deref())
        .collect();
    if !terminations.is_empty() {
        let live = (out.active > 0).then(|| (i64::from(out.active), 1));
        let now = turnover(
            &terminations,
            today,
            mean_in(&hc, &shift(today, -365), today).or(live),
        );
        let prior_end = shift(&month, -1);
        let all: Vec<(String, u32)> = snapshots
            .iter()
            .filter_map(|s| Some((s.month.clone(), s.headcount?)))
            .collect();
        let prior = turnover(
            &terminations,
            &prior_end,
            mean_in(&all, &shift(&prior_end, -365), &prior_end),
        );
        out.turnover_tenths = now.and_then(|n| u32::try_from(n).ok());
        out.turnover_delta_tenths = now.zip(prior).map(|(n, p)| n - p);
    }

    // Open cases.
    let mut open: Vec<HrAgedCase> = inputs
        .cases
        .iter()
        .filter(|c| c.status != "resolved")
        .map(|c| HrAgedCase {
            id: c.id.clone(),
            title: c.title.clone(),
            days: c
                .created_at
                .as_deref()
                .and_then(|at| days(at, today))
                .unwrap_or(0)
                .max(0),
        })
        .collect();
    open.sort_by(|a, b| b.days.cmp(&a.days).then_with(|| a.id.cmp(&b.id)));
    if !open.is_empty() {
        let n = count(open.len());
        out.case_average_days = round_div(open.iter().map(|c| c.days).sum(), n);
    }
    out.open_cases = open;

    // Expiries.
    let expiry = |kind: &str| {
        let rows: Vec<HrExpiry> = inputs
            .expiries
            .iter()
            .filter(|e| e.kind == kind)
            .map(|e| {
                let p = e.person_id.as_deref().and_then(|id| names.get(id));
                HrExpiry {
                    id: e.id.clone(),
                    name: e.name.clone(),
                    person_id: e.person_id.clone(),
                    person_name: p.map(|p| p.name.clone()),
                    jurisdiction: p.map(|p| p.jurisdiction.clone()),
                    expiry: e.expiry.clone(),
                    expired: false,
                }
            })
            .collect();
        let any = !rows.is_empty();
        buckets(rows, today, any)
    };
    out.certifications = expiry("certification");
    out.documents = expiry("document");

    // Needs attention.
    let mut pool: Vec<(String, HrAttention)> = Vec::new();
    let mut add = |kind: &str, key: String, a: (String, String, Option<String>, Option<String>)| {
        let (id, due, title, jurisdiction) = (a.0, a.1, a.2.unwrap_or_default(), a.3);
        if let Some(d) = days(today, &due) {
            let status = match d {
                ..0 => "overdue",
                0..=DUE_SOON_DAYS => "due_soon",
                _ => "upcoming",
            };
            pool.push((
                key,
                HrAttention {
                    kind: kind.to_owned(),
                    id,
                    title,
                    person_id: None,
                    person_name: None,
                    jurisdiction,
                    due,
                    days: d,
                    status: status.to_owned(),
                },
            ));
        }
    };
    for t in &inputs.tasks {
        if let (false, Some(due)) = (
            matches!(t.status.as_str(), "completed" | "cancelled"),
            &t.due_date,
        ) {
            let a = (
                t.id.clone(),
                due.clone(),
                Some(t.title.clone()),
                t.jurisdiction.clone(),
            );
            add("task", format!("task-{}", t.id), a);
        }
    }
    for c in &inputs.cases {
        if let (true, Some(due)) = (c.status != "resolved", &c.due_date) {
            let a = (
                c.id.clone(),
                due.clone(),
                Some(c.title.clone()),
                Some(c.jurisdiction.clone()),
            );
            add("case", format!("case-{}", c.id), a);
        }
    }
    for o in &inputs.obligations {
        if let (true, Some(due)) = (o.status != "ok", &o.due_on) {
            let a = (
                o.id.clone(),
                due.clone(),
                Some(o.title.clone()),
                o.jurisdiction.clone(),
            );
            add("obligation", format!("obligation-{}", o.id), a);
        }
    }
    let mut people_of: Vec<(String, Option<String>, Option<String>)> = Vec::new();
    for (kind, ex, soon) in [
        ("certification", &out.certifications, false),
        ("document", &out.documents, true),
    ] {
        for e in &ex.rows {
            let d = days(today, &e.expiry).unwrap_or(0);
            if d < 0 || (soon && d <= 30) {
                people_of.push((e.id.clone(), e.person_id.clone(), e.person_name.clone()));
                let a = (
                    e.id.clone(),
                    e.expiry.clone(),
                    Some(e.name.clone()),
                    e.jurisdiction.clone(),
                );
                add(kind, e.id.clone(), a);
            }
        }
    }
    pool.sort_by(|a, b| a.1.due.cmp(&b.1.due).then_with(|| a.0.cmp(&b.0)));
    out.attention_total = u32::try_from(pool.len()).unwrap_or(u32::MAX);
    out.attention = pool
        .into_iter()
        .take(ATTENTION_SHOWN)
        .map(|(_, mut a)| {
            if let Some((_, pid, name)) = people_of.iter().find(|(id, _, _)| *id == a.id) {
                a.person_id.clone_from(pid);
                a.person_name.clone_from(name);
            }
            a
        })
        .collect();

    // Service milestones.
    out.has_probation_dates = inputs.people.iter().any(|p| p.probation_end_date.is_some());
    let mut ms: Vec<HrMilestone> = inputs
        .people
        .iter()
        .filter(|p| p.status != "terminated")
        .filter_map(|p| {
            let ends = p.probation_end_date.clone()?;
            let left = days(today, &ends)?;
            (0..=30).contains(&left).then(|| HrMilestone {
                person_id: p.id.clone(),
                name: p.name.clone(),
                title: p.title.clone(),
                jurisdiction: p.jurisdiction.clone(),
                ends,
                days_left: left,
                review_task: inputs.reviewed.contains(&p.id),
            })
        })
        .collect();
    ms.sort_by_key(|m| m.days_left);
    out.milestones = ms;

    // Leave.
    let current: Vec<&LeaveRow> = inputs
        .leaves
        .iter()
        .filter(|l| l.ended_on.is_none())
        .collect();
    let covered: HashSet<&str> = current.iter().map(|l| l.person_id.as_str()).collect();
    let mut leave: Vec<(String, HrLeaveNow)> = current
        .iter()
        .map(|l| {
            let back = l.returns.as_deref().and_then(|r| days(today, r));
            (
                l.returns.clone().unwrap_or_else(|| "9999-12-31".into()),
                HrLeaveNow {
                    id: Some(l.id.clone()),
                    person_id: l.person_id.clone(),
                    name: names
                        .get(l.person_id.as_str())
                        .map_or_else(|| l.person_id.clone(), |p| p.name.clone()),
                    leave_type: Some(l.leave_type.clone()),
                    protected: l.protected,
                    returns: l.returns.clone(),
                    imminent: back.is_some_and(|d| (0..=DUE_SOON_DAYS).contains(&d)),
                },
            )
        })
        .collect();
    leave.extend(
        active
            .iter()
            .filter(|p| p.status == "on_leave" && !covered.contains(p.id.as_str()))
            .map(|p| {
                (
                    "9999-12-31".to_owned(),
                    HrLeaveNow {
                        id: None,
                        person_id: p.id.clone(),
                        name: p.name.clone(),
                        leave_type: None,
                        protected: false,
                        returns: None,
                        imminent: false,
                    },
                )
            }),
    );
    leave.sort_by(|a, b| a.0.cmp(&b.0));
    out.on_leave = leave.into_iter().map(|(_, l)| l).collect();
    out
}

fn value<'a>(r: &'a HrGenericRecord, key: &str) -> Option<&'a str> {
    r.values
        .iter()
        .find(|v| v.key == key)
        .map(|v| v.value.as_str())
        .filter(|v| !v.is_empty())
}

impl Core {
    /// Every analytics figure for the active organization as of `today`
    /// (the member's local day, `YYYY-MM-DD`), from the device's copy
    /// (offline). A figure whose module the member may not open is empty.
    ///
    /// # Errors
    /// `InvalidHr`: `no_organization`, `not_allowed` (Analytics is not one
    /// of the member's modules), `bad_date`; a store failure.
    pub fn hr_analytics(&self, today: &str) -> Result<HrAnalytics> {
        let m = self.hr_active_pub()?;
        if !module_visible(m.role, &m.granted_modules, HrModule::Analytics) {
            return Err(invalid("not_allowed"));
        }
        if today.len() != 10 || date(today).is_none() {
            return Err(invalid("bad_date"));
        }
        let score = self.hr_compliance_score()?;
        let mut reviewed = HashSet::new();
        if let Some(m) = self.hr_reader(Kind::Task)? {
            for (t, _) in self.db().records(Kind::Task, &m.organization_id)? {
                let meta = &t["metadata"];
                let open = !matches!(t["status"].as_str(), Some("completed" | "cancelled"));
                if let (true, Some(id)) = (
                    open && meta["kind"] == "probation_review",
                    meta["employee_id"].as_str(),
                ) {
                    reviewed.insert(id.to_owned());
                }
            }
        }
        let expiries = self
            .hr_records("expiry", None)?
            .iter()
            .filter_map(|r| {
                Some(ExpiryRow {
                    id: r.id.clone(),
                    person_id: r.person_id.clone(),
                    name: value(r, "name").unwrap_or_default().to_owned(),
                    kind: value(r, "kind")?.to_owned(),
                    expiry: value(r, "expiry_date")?.to_owned(),
                })
            })
            .collect();
        let leaves = self
            .hr_records("leave", None)?
            .iter()
            .filter_map(|r| {
                Some(LeaveRow {
                    id: r.id.clone(),
                    person_id: r.person_id.clone()?,
                    leave_type: value(r, "leave_type").unwrap_or_default().to_owned(),
                    protected: value(r, "is_protected") == Some("true"),
                    returns: value(r, "expected_return_date").map(str::to_owned),
                    ended_on: value(r, "ended_on").map(str::to_owned),
                })
            })
            .collect();
        let inputs = Inputs {
            score: (score.score, score.capped),
            snapshots: self.hr_score_history()?,
            people: self.hr_people()?,
            cases: self.hr_cases()?,
            tasks: self.hr_tasks()?,
            reviewed,
            obligations: self.hr_obligations()?,
            expiries,
            leaves,
        };
        Ok(hr_analytics_of(&inputs, today))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn person(id: &str, j: &str, status: &str) -> HrPerson {
        HrPerson {
            id: id.into(),
            name: format!("P {id}"),
            jurisdiction: j.into(),
            status: status.into(),
            ..HrPerson::default()
        }
    }

    fn snap(month: &str, score: u32, headcount: Option<u32>) -> HrScoreSnapshot {
        HrScoreSnapshot {
            month: month.into(),
            score,
            headcount,
        }
    }

    const TODAY: &str = "2026-11-22";

    #[test]
    fn the_score_window_is_six_months_ending_live_with_its_change() {
        let i = Inputs {
            score: (Some(80), false),
            snapshots: (4..=11)
                .map(|m| snap(&format!("2026-{m:02}-01"), 60 + m, None))
                .collect(),
            ..Inputs::default()
        };
        let a = hr_analytics_of(&i, TODAY);
        // The stored November is replaced by the live score.
        let months: Vec<_> = a.score_history.iter().map(|p| p.month.as_str()).collect();
        assert_eq!(
            months,
            [
                "2026-06-01",
                "2026-07-01",
                "2026-08-01",
                "2026-09-01",
                "2026-10-01",
                "2026-11-01"
            ]
        );
        assert_eq!(a.score_history.last().unwrap().value, 80);
        assert_eq!(a.score_delta, Some(80 - 66));
        // Nothing counts yet: no window, no change.
        let a = hr_analytics_of(&Inputs::default(), TODAY);
        assert_eq!(a.score_history.len(), 0);
        assert_eq!(a.score_delta, None);
    }

    #[test]
    fn attention_is_soonest_first_five_shown_all_counted() {
        let task = |id: &str, due: &str, status: &str| HrTask {
            id: id.into(),
            title: id.into(),
            status: status.into(),
            due_date: Some(due.into()),
            ..HrTask::default()
        };
        let i = Inputs {
            people: vec![person("p1", "ON", "active")],
            tasks: vec![
                task("t1", "2026-12-20", "open"),
                task("t2", "2026-11-30", "open"),
                task("done", "2026-11-01", "completed"),
                task("gone", "2026-11-01", "cancelled"),
            ],
            cases: vec![HrCase {
                id: "c1".into(),
                title: "Late".into(),
                jurisdiction: "ON".into(),
                status: "open".into(),
                due_date: Some("2026-11-20".into()),
                ..HrCase::default()
            }],
            obligations: vec![
                HrObligation {
                    id: "o1".into(),
                    title: "Filing".into(),
                    status: "needs_evidence".into(),
                    due_on: Some("2026-11-25".into()),
                    ..HrObligation::default()
                },
                HrObligation {
                    id: "o2".into(),
                    title: "Done".into(),
                    status: "ok".into(),
                    due_on: Some("2026-11-23".into()),
                    ..HrObligation::default()
                },
            ],
            expiries: vec![
                ExpiryRow {
                    id: "e1".into(),
                    person_id: Some("p1".into()),
                    name: "First aid".into(),
                    kind: "certification".into(),
                    expiry: "2026-10-01".into(),
                },
                // A certification due soon is not an escalation; a document is.
                ExpiryRow {
                    id: "e2".into(),
                    person_id: Some("p1".into()),
                    name: "Forklift".into(),
                    kind: "certification".into(),
                    expiry: "2026-12-01".into(),
                },
                ExpiryRow {
                    id: "e3".into(),
                    person_id: Some("p1".into()),
                    name: "Work permit".into(),
                    kind: "document".into(),
                    expiry: "2026-12-10".into(),
                },
            ],
            ..Inputs::default()
        };
        let a = hr_analytics_of(&i, TODAY);
        assert_eq!(a.attention_total, 6);
        let ids: Vec<_> = a.attention.iter().map(|x| x.id.as_str()).collect();
        assert_eq!(ids, ["e1", "c1", "o1", "t2", "e3"]);
        assert_eq!(a.attention[0].status, "overdue");
        assert_eq!(a.attention[0].person_name.as_deref(), Some("P p1"));
        assert_eq!(a.attention[2].status, "due_soon");
        assert_eq!(a.attention[4].status, "upcoming");
        assert_eq!(a.attention[4].days, 18);
        // The buckets look a quarter ahead.
        assert_eq!(
            (a.certifications.expired, a.certifications.within_30),
            (1, 1)
        );
        assert!(a.certifications.rows[0].expired);
        assert_eq!(a.documents.within_30, 1);
        assert!(a.documents.has_records);
    }

    #[test]
    fn headcount_cases_milestones_and_leave() {
        let mut probation = person("p3", "QC", "active");
        probation.probation_end_date = Some("2026-12-01".into());
        let mut later = person("p4", "QC", "active");
        later.probation_end_date = Some("2027-03-01".into());
        let i = Inputs {
            people: vec![
                person("p1", "ON", "active"),
                person("p2", "ON", "on_leave"),
                probation,
                later,
                person("p5", "BC", "terminated"),
                person("p6", "BC", "on_leave"),
            ],
            reviewed: HashSet::from(["p3".to_owned()]),
            cases: vec![
                HrCase {
                    id: "a".into(),
                    status: "open".into(),
                    created_at: Some("2026-11-12T10:00:00Z".into()),
                    ..HrCase::default()
                },
                HrCase {
                    id: "b".into(),
                    status: "in_review".into(),
                    created_at: Some("2026-10-23T10:00:00Z".into()),
                    ..HrCase::default()
                },
                HrCase {
                    id: "c".into(),
                    status: "resolved".into(),
                    created_at: Some("2025-01-01T00:00:00Z".into()),
                    ..HrCase::default()
                },
            ],
            leaves: vec![LeaveRow {
                id: "l1".into(),
                person_id: "p2".into(),
                leave_type: "Parental".into(),
                protected: true,
                returns: Some("2026-12-01".into()),
                ended_on: None,
            }],
            ..Inputs::default()
        };
        let a = hr_analytics_of(&i, TODAY);
        assert_eq!(a.active, 5);
        let hc: Vec<_> = a
            .headcount
            .iter()
            .map(|c| (c.key.as_str(), c.value))
            .collect();
        assert_eq!(hc, [("ON", 2), ("QC", 2), ("BC", 1)]);
        assert_eq!(
            a.open_cases.iter().map(|c| c.days).collect::<Vec<_>>(),
            [30, 10]
        );
        assert_eq!(a.case_average_days, 20);
        assert!(a.has_probation_dates);
        assert_eq!(a.milestones.len(), 1);
        assert_eq!(
            (a.milestones[0].days_left, a.milestones[0].review_task),
            (9, true)
        );
        // The record first (back soonest), then the one with no record.
        assert_eq!(a.on_leave.len(), 2);
        assert!(a.on_leave[0].imminent && a.on_leave[0].protected);
        assert_eq!(a.on_leave[1].id, None);
        assert_eq!(a.on_leave[1].person_id, "p6");
    }

    #[test]
    fn turnover_needs_a_termination_and_a_headcount() {
        let mut gone = person("g", "ON", "terminated");
        gone.termination_date = Some("2026-11-05".into());
        let mut earlier = person("e", "ON", "terminated");
        earlier.termination_date = Some("2026-03-01".into());
        let i = Inputs {
            people: vec![
                person("a", "ON", "active"),
                person("b", "ON", "active"),
                person("c", "ON", "active"),
                gone,
                earlier,
            ],
            snapshots: vec![
                snap("2026-09-01", 70, Some(5)),
                snap("2026-10-01", 70, Some(4)),
            ],
            ..Inputs::default()
        };
        let a = hr_analytics_of(&i, TODAY);
        // Now: 2 gone over mean(5, 4, 3) = 4 → 50.0 %.
        assert_eq!(a.turnover_tenths, Some(500));
        // End of October: 1 gone over mean(5, 4) = 4.5 → 22.2 %.
        assert_eq!(a.turnover_delta_tenths, Some(500 - 222));
        // No termination date anywhere: no rate.
        let i = Inputs {
            people: vec![person("a", "ON", "active")],
            ..Inputs::default()
        };
        assert_eq!(hr_analytics_of(&i, TODAY).turnover_tenths, None);
    }
}

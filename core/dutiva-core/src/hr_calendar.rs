//! The calendar (ADR-0020, decision 1), as the web's builds it: the due
//! dates of the organization's open cases and open tasks, read from the
//! device's copy. A case is open until resolved; a task until completed
//! or cancelled. Nothing of its own is kept: the dates are the records'.

use crate::api::Core;
use crate::error::Result;

/// One dated item on the calendar.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDeadline {
    /// `case` or `task`.
    pub kind: String,
    /// The record's id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// The day it is due (`YYYY-MM-DD`).
    pub date: String,
}

/// The day of a due date, whether it came as a day or a time.
fn day(due: &str) -> Option<String> {
    let d = due.get(..10)?;
    let ok = d.len() == 10
        && d.chars().enumerate().all(|(i, c)| {
            if i == 4 || i == 7 {
                c == '-'
            } else {
                c.is_ascii_digit()
            }
        });
    ok.then(|| d.to_owned())
}

impl Core {
    /// The open cases' and tasks' due dates, soonest first (offline). Only
    /// what the member may open: a scope without cases shows no cases.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_deadlines(&self) -> Result<Vec<HrDeadline>> {
        let mut out = Vec::new();
        for c in self.hr_cases()? {
            if c.status == "resolved" {
                continue;
            }
            if let Some(date) = c.due_date.as_deref().and_then(day) {
                out.push(HrDeadline {
                    kind: "case".into(),
                    id: c.id,
                    title: c.title,
                    date,
                });
            }
        }
        for t in self.hr_tasks()? {
            if matches!(t.status.as_str(), "completed" | "cancelled") {
                continue;
            }
            if let Some(date) = t.due_date.as_deref().and_then(day) {
                out.push(HrDeadline {
                    kind: "task".into(),
                    id: t.id,
                    title: t.title,
                    date,
                });
            }
        }
        out.sort_by(|a, b| a.date.cmp(&b.date).then_with(|| a.title.cmp(&b.title)));
        Ok(out)
    }
}

#[cfg(test)]
mod tests {
    use super::day;

    #[test]
    fn a_due_date_is_its_day() {
        assert_eq!(day("2026-12-03").as_deref(), Some("2026-12-03"));
        assert_eq!(day("2026-12-03T15:00:00Z").as_deref(), Some("2026-12-03"));
        assert_eq!(day("soon"), None);
        assert_eq!(day("2026/12/03"), None);
    }
}

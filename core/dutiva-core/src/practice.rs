//! Guided exercises and paths (Wellness), from the server's catalogues
//! (`portal_exercises`, `portal_paths`, `portal_path_steps`) with the
//! member's own runs and enrolments (`portal_exercise_runs`,
//! `portal_path_enrollments`). Online only, as the catalogues are.
//!
//! The rules live here, not in the apps:
//! - the member chooses an exercise (or keeps one Mira suggested); a run
//!   starts `accepted` and ends `done` with the member's words, if any.
//!   Leaving an exercise records nothing more;
//! - one active path at a time; a step is checked when it happens, and a
//!   path whose every step is checked is finished, "yours to revisit".
//!   Only an active path changes. Nothing counts against the member:
//!   progress only accumulates, and leaving a path is never a failure.
//!   The day a path finished is kept (`finished_at`), so Story can name
//!   the moment it happened.
//!
//! The pauses (breathe, ground, soften) are not here: the app holds them,
//! and they are never stored.

use serde::Deserialize;
use serde_json::{Value, json};

use crate::api::Core;
use crate::error::{CoreError, Result};

/// A text in both languages, as the catalogues store it (`{en, fr}`).
#[derive(Debug, Clone, PartialEq, Eq, Default, Deserialize)]
pub struct Bilingual {
    /// English.
    #[serde(default)]
    pub en: String,
    /// French.
    #[serde(default)]
    pub fr: String,
}

/// Steps in both languages (`{"en": [...], "fr": [...]}`).
#[derive(Debug, Clone, PartialEq, Eq, Default, Deserialize)]
pub struct BilingualSteps {
    /// English steps.
    #[serde(default)]
    pub en: Vec<String>,
    /// French steps.
    #[serde(default)]
    pub fr: Vec<String>,
}

/// One guided exercise from the catalogue.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct Exercise {
    /// The catalogue's id.
    pub id: String,
    /// Stable name (`thought-record`).
    pub slug: String,
    /// Its title.
    pub title: Bilingual,
    /// What it is, in a line.
    pub summary: Bilingual,
    /// The steps, in order.
    pub steps: BilingualSteps,
    /// `cognitive`, `behavioral`, `sleep`, `grounding`, `reflective` or
    /// `relational`.
    pub category: String,
}

impl Exercise {
    /// Whether a step invites writing (the web's rule): a reflective kind
    /// of exercise, or a step that asks a question.
    #[must_use]
    pub fn wants_writing(&self, step: &str) -> bool {
        ["cognitive", "reflective", "relational", "behavioral"].contains(&self.category.as_str())
            || step.trim_end().ends_with('?')
    }
}

/// One step's answer, for the reflection a finished run keeps.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ExerciseAnswer {
    /// The step as shown.
    pub step: String,
    /// What the member wrote (blank is no answer).
    pub note: String,
}

/// The reflection a run keeps: each answered step with its note, then the
/// closing line, blank lines between (the web's `composeReflection`).
/// `None` when the member wrote nothing.
#[must_use]
pub fn compose_reflection(answers: &[ExerciseAnswer], closing: Option<&str>) -> Option<String> {
    let mut parts: Vec<String> = answers
        .iter()
        .filter(|a| !a.note.trim().is_empty())
        .map(|a| format!("{}\n{}", a.step.trim(), a.note.trim()))
        .collect();
    if let Some(c) = closing.map(str::trim).filter(|c| !c.is_empty()) {
        parts.push(c.to_owned());
    }
    (!parts.is_empty()).then(|| parts.join("\n\n"))
}

/// One step of a path.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct PathStep {
    /// 1-based, in order.
    pub position: u32,
    /// The step's title.
    pub title: Bilingual,
    /// What to do.
    pub body: Bilingual,
    /// An exercise it points to, if any.
    #[serde(default, rename = "exercise_slug")]
    pub exercise_slug: Option<String>,
}

/// A path: a few small steps at the member's own pace.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct GrowthPath {
    /// The catalogue's id.
    pub id: String,
    /// Stable name (`gentle-evenings`).
    pub slug: String,
    /// Its title.
    pub title: Bilingual,
    /// What it is, in a line.
    pub summary: Bilingual,
    /// `sleep`, `worry`, `energy`…
    pub theme: String,
    /// In order.
    #[serde(default)]
    pub steps: Vec<PathStep>,
}

/// The member on a path.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct PathEnrollment {
    /// The enrolment's id.
    pub id: String,
    /// The path.
    pub path_id: String,
    /// `active` or `finished` (`dropped` ones are not shown).
    pub status: String,
    /// The steps checked so far.
    #[serde(default)]
    pub done_positions: Vec<u32>,
    /// RFC 3339.
    pub started_at: String,
    /// RFC 3339, when the last step was checked; `None` while the path
    /// is active. The server writes it when a path finishes (and clears
    /// it when one reopens), and the read brings it back, so a finished
    /// path can be dated by its finish, never its start. A finished
    /// path with no finish date names no moment.
    #[serde(default)]
    pub finished_at: Option<String>,
}

/// The paths and where the member is on them.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PathsView {
    /// The catalogue, each with its steps.
    pub paths: Vec<GrowthPath>,
    /// The member's enrolments, dropped ones left out.
    pub enrollments: Vec<PathEnrollment>,
}

/// The checked steps after checking or unchecking one, and whether that
/// finishes the path.
#[must_use]
pub fn step_change(done: &[u32], position: u32, checked: bool, total: u32) -> (Vec<u32>, bool) {
    let mut next: Vec<u32> = done.iter().copied().filter(|p| *p != position).collect();
    if checked {
        next.push(position);
    }
    next.sort_unstable();
    next.dedup();
    let finished = total > 0 && (1..=total).all(|p| next.contains(&p));
    (next, finished)
}

fn now() -> String {
    time::OffsetDateTime::now_utc()
        .format(&time::format_description::well_known::Rfc3339)
        .unwrap_or_default()
}

impl Core {
    fn practice_product(&self) -> Result<()> {
        if self.remote.domain() == "wellness" {
            Ok(())
        } else {
            Err(CoreError::InvalidPractice)
        }
    }

    /// The guided-exercise catalogue.
    ///
    /// # Errors
    /// The online errors; [`CoreError::InvalidPractice`] without them.
    pub fn exercises(&self) -> Result<Vec<Exercise>> {
        self.practice_product()?;
        self.online_call(|t| self.remote.fetch_exercises(t))
    }

    /// Starts a run of an exercise the member chose (or Mira suggested
    /// and they accepted); returns the run's id.
    ///
    /// # Errors
    /// The online errors.
    pub fn start_exercise(&self, exercise_id: &str, proposed_by_mira: bool) -> Result<String> {
        self.practice_product()?;
        let by = if proposed_by_mira { "mira" } else { "member" };
        self.online_call(|t| {
            self.remote.insert_row(
                t,
                "portal_exercise_runs",
                &json!({ "exercise_id": exercise_id, "proposed_by": by, "status": "accepted" }),
            )
        })
    }

    /// Finishes a run, keeping what the member wrote (each answered step,
    /// then the closing line), or nothing.
    ///
    /// # Errors
    /// The online errors.
    pub fn finish_exercise(
        &self,
        run_id: &str,
        answers: &[ExerciseAnswer],
        closing: Option<&str>,
    ) -> Result<()> {
        self.practice_product()?;
        let reflection = compose_reflection(answers, closing);
        self.online_call(|t| {
            self.remote.update_row(
                t,
                "portal_exercise_runs",
                run_id,
                &json!({ "status": "done", "reflection": reflection, "completed_at": now() }),
            )
        })
    }

    /// The paths and the member's place on them.
    ///
    /// # Errors
    /// The online errors.
    pub fn paths(&self) -> Result<PathsView> {
        self.practice_product()?;
        let (mut paths, mut enrollments) = self.online_call(|t| self.remote.fetch_paths(t))?;
        for p in &mut paths {
            p.steps.sort_by_key(|s| s.position);
        }
        enrollments.retain(|e| e.status != "dropped");
        Ok(PathsView { paths, enrollments })
    }

    /// Starts a path; returns the enrolment's id. One active path at a time.
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] while a path is active; the online
    /// errors.
    pub fn start_path(&self, path_id: &str) -> Result<String> {
        let view = self.paths()?;
        if view.enrollments.iter().any(|e| e.status == "active") {
            return Err(CoreError::InvalidPractice);
        }
        self.online_call(|t| {
            self.remote
                .insert_row(t, "portal_path_enrollments", &json!({ "path_id": path_id }))
        })
    }

    /// Checks or unchecks a step of the active path. Checking the last one
    /// finishes the path.
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for a path that is not active or a
    /// step it does not have; the online errors.
    pub fn set_path_step(&self, enrollment_id: &str, position: u32, done: bool) -> Result<()> {
        let view = self.paths()?;
        let e = view
            .enrollments
            .iter()
            .find(|e| e.id == enrollment_id && e.status == "active")
            .ok_or(CoreError::InvalidPractice)?;
        let path = view
            .paths
            .iter()
            .find(|p| p.id == e.path_id)
            .ok_or(CoreError::InvalidPractice)?;
        if !path.steps.iter().any(|s| s.position == position) {
            return Err(CoreError::InvalidPractice);
        }
        let total = u32::try_from(path.steps.len()).unwrap_or(u32::MAX);
        let (next, finished) = step_change(&e.done_positions, position, done, total);
        let fields = if finished {
            json!({ "done_positions": next, "status": "finished", "finished_at": now(), "updated_at": now() })
        } else {
            json!({ "done_positions": next, "status": "active", "finished_at": Value::Null, "updated_at": now() })
        };
        self.online_call(|t| {
            self.remote
                .update_row(t, "portal_path_enrollments", enrollment_id, &fields)
        })
    }

    /// Leaves the active path. Nothing is lost or counted.
    ///
    /// # Errors
    /// The online errors.
    pub fn leave_path(&self, enrollment_id: &str) -> Result<()> {
        self.practice_product()?;
        self.online_call(|t| {
            self.remote.update_row(
                t,
                "portal_path_enrollments",
                enrollment_id,
                &json!({ "status": "dropped", "updated_at": now() }),
            )
        })
    }

    /// Runs one online call with a fresh token, renewing it once.
    pub(crate) fn online_call<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => call(&self.renew(&session)?.access_token),
            other => other,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_reflection_keeps_only_what_was_written() {
        let answers = [
            ExerciseAnswer {
                step: "What happened?".into(),
                note: " A long call. ".into(),
            },
            ExerciseAnswer {
                step: "What did you feel?".into(),
                note: "  ".into(),
            },
        ];
        assert_eq!(
            compose_reflection(&answers, Some(" Better. ")).as_deref(),
            Some("What happened?\nA long call.\n\nBetter.")
        );
        assert_eq!(compose_reflection(&answers[1..], None), None);
    }

    #[test]
    fn checking_every_step_finishes_a_path_and_unchecking_reopens_it() {
        assert_eq!(step_change(&[1, 2], 3, true, 4), (vec![1, 2, 3], false));
        assert_eq!(
            step_change(&[1, 2, 3], 4, true, 4),
            (vec![1, 2, 3, 4], true)
        );
        assert_eq!(
            step_change(&[1, 2, 3, 4], 2, false, 4),
            (vec![1, 3, 4], false)
        );
        // Checked twice is still once.
        assert_eq!(step_change(&[2], 2, true, 4), (vec![2], false));
        assert_eq!(step_change(&[], 1, true, 0), (vec![1], false));
    }

    #[test]
    fn a_finished_enrollment_keeps_its_finish_date() {
        let v = serde_json::json!({
            "id": "e1",
            "path_id": "p1",
            "status": "finished",
            "done_positions": [1, 2],
            "started_at": "2026-11-01T09:00:00Z",
            "finished_at": "2026-11-04T09:00:00Z",
        });
        let e: PathEnrollment = serde_json::from_value(v).unwrap();
        assert_eq!(e.finished_at.as_deref(), Some("2026-11-04T09:00:00Z"));
    }

    #[test]
    fn an_enrollment_without_a_finish_date_reads_as_none() {
        // A finished row read before its finish date was carried back
        // holds no date, and names no moment rather than borrowing its
        // start.
        let v = serde_json::json!({
            "id": "e1",
            "path_id": "p1",
            "status": "finished",
            "done_positions": [1, 2],
            "started_at": "2026-11-01T09:00:00Z",
        });
        let e: PathEnrollment = serde_json::from_value(v).unwrap();
        assert_eq!(e.finished_at, None);
    }

    #[test]
    fn writing_is_offered_for_reflective_work_and_questions() {
        let mut e = Exercise {
            id: "e".into(),
            slug: "wind-down".into(),
            title: Bilingual::default(),
            summary: Bilingual::default(),
            steps: BilingualSteps::default(),
            category: "sleep".into(),
        };
        assert!(!e.wants_writing("Lights low."));
        assert!(e.wants_writing("What is one slow thing?"));
        e.category = "reflective".into();
        assert!(e.wants_writing("Lights low."));
    }
}

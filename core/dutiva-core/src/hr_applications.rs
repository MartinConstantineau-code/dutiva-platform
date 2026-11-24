//! Dutiva HR's applications inbox (ADR-0026, build order step 0): the
//! applications candidates sent through the careers portal
//! (`candidate_applications`) to the organization's own postings.
//!
//! A sync reads them through their posting's organization
//! (`hr_job_postings!inner`), with the applicant's name, email, headline
//! and location (`candidate_profiles`, which the HR project lets an
//! organization read only for people who applied to it, migration 0166).
//! The device keeps a copy, so the inbox reads offline.
//!
//! The server lets an organization change only an application's status
//! (`guard_candidate_application_update`, migration 0165); every other
//! column is the candidate's. So the one change drafted here is a status,
//! patched alone. `withdrawn` is the candidate's word: the employer never
//! sets it, and a withdrawn application cannot be moved again. The
//! statuses and their rules are the ones the candidate's side shows, so
//! both sides describe an application the same way.

use serde::Deserialize;
use serde_json::{Value, json};

use crate::api::Core;
use crate::error::Result;
use crate::hr_work::{HrSyncState, Kind, invalid};

/// Every status an application can have, in the pipeline's order.
pub const APPLICATION_STATUSES: [&str; 8] = [
    "submitted",
    "under_review",
    "shortlisted",
    "interview",
    "offered",
    "hired",
    "rejected",
    "withdrawn",
];

/// The statuses an employer may move an application to (never
/// `withdrawn`, which only the candidate sets).
pub const EMPLOYER_APPLICATION_STATUSES: [&str; 7] = [
    "submitted",
    "under_review",
    "shortlisted",
    "interview",
    "offered",
    "hired",
    "rejected",
];

/// Whether an application in `status` is closed: the candidate can no
/// longer withdraw it.
#[must_use]
pub fn application_closed(status: &str) -> bool {
    matches!(status, "hired" | "rejected" | "withdrawn")
}

/// The statuses an employer may choose for an application now in
/// `status`: every employer status, or none for one the candidate
/// withdrew (or a status the core does not know).
#[must_use]
pub fn application_status_choices(status: &str) -> Vec<String> {
    if status == "withdrawn" || !APPLICATION_STATUSES.contains(&status) {
        return Vec::new();
    }
    EMPLOYER_APPLICATION_STATUSES
        .iter()
        .map(|s| (*s).to_owned())
        .collect()
}

/// One application to the organization's postings.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrApplication {
    /// The application's id.
    pub id: String,
    /// One of [`APPLICATION_STATUSES`].
    pub status: String,
    /// When it was sent (RFC 3339).
    pub applied_at: String,
    /// The posting it answers.
    pub posting_id: String,
    /// The posting's title, if the server sent it.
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
    /// The server's match score (0 to 100), if it scored one.
    pub match_score: Option<u32>,
    /// The server's suggestions to the candidate, as sent with it.
    pub suggestions: Vec<String>,
    /// Whether its change waits for the server, or was refused.
    pub sync: HrSyncState,
}

#[derive(Deserialize, Default)]
struct Posting {
    #[serde(default)]
    title: Option<String>,
}

#[derive(Deserialize, Default)]
struct Profile {
    #[serde(default)]
    name: Option<String>,
    #[serde(default)]
    email: Option<String>,
    #[serde(default)]
    headline: Option<String>,
    #[serde(default)]
    location: Option<String>,
}

#[derive(Deserialize)]
struct Row {
    id: String,
    #[serde(default)]
    status: String,
    #[serde(default)]
    applied_at: String,
    #[serde(default)]
    job_posting_id: String,
    #[serde(default)]
    cover_letter: Option<String>,
    #[serde(default)]
    submitted_resume: Option<String>,
    #[serde(default)]
    ai_match_score: Option<i64>,
    #[serde(default)]
    ai_suggestions: Option<Value>,
    #[serde(default)]
    hr_job_postings: Option<Posting>,
    #[serde(default)]
    candidate_profiles: Option<Profile>,
}

fn filled(v: Option<String>) -> Option<String> {
    v.map(|s| s.trim().to_owned()).filter(|s| !s.is_empty())
}

fn application(v: Value, sync: HrSyncState) -> Option<HrApplication> {
    let r: Row = serde_json::from_value(v).ok()?;
    let posting = r.hr_job_postings.unwrap_or_default();
    let who = r.candidate_profiles.unwrap_or_default();
    Some(HrApplication {
        id: r.id,
        status: r.status,
        applied_at: r.applied_at,
        posting_id: r.job_posting_id,
        posting_title: filled(posting.title),
        candidate_name: filled(who.name),
        candidate_email: filled(who.email),
        candidate_headline: filled(who.headline),
        candidate_location: filled(who.location),
        cover_letter: filled(r.cover_letter),
        resume: r.submitted_resume.unwrap_or_default(),
        match_score: r
            .ai_match_score
            .and_then(|n| u32::try_from(n.clamp(0, 100)).ok()),
        suggestions: r
            .ai_suggestions
            .and_then(|s| s.as_array().cloned())
            .unwrap_or_default()
            .into_iter()
            .filter_map(|s| s.as_str().map(|s| s.trim().to_owned()))
            .filter(|s| !s.is_empty())
            .collect(),
        sync,
    })
}

impl Core {
    /// The applications to the organization's postings, newest first, from
    /// the device's copy (offline). Empty for a member who may not open
    /// Hiring.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_applications(&self) -> Result<Vec<HrApplication>> {
        let Some(m) = self.hr_reader(Kind::Application)? else {
            return Ok(Vec::new());
        };
        let mut out: Vec<HrApplication> = self
            .db()
            .records(Kind::Application, &m.organization_id)?
            .into_iter()
            .filter_map(|(v, s)| application(v, s))
            .collect();
        out.sort_by(|a, b| b.applied_at.cmp(&a.applied_at).then(a.id.cmp(&b.id)));
        Ok(out)
    }

    /// Moves an application to `status`, drafted here and patched alone at
    /// the next sync; the server's guard decides.
    ///
    /// # Errors
    /// `InvalidHr("not_allowed")` for a member who may not change Hiring;
    /// `InvalidHr("not_found")` for an application not on this device;
    /// `InvalidHr("bad_status")` for a status the employer may not set;
    /// `InvalidHr("application_withdrawn")` for one the candidate withdrew.
    pub fn hr_set_application_status(&self, id: &str, status: &str) -> Result<()> {
        let m = self.hr_writer(Kind::Application)?;
        let row = self
            .db()
            .record(Kind::Application, &m.organization_id, id)?
            .ok_or_else(|| invalid("not_found"))?;
        let now = row["status"].as_str().unwrap_or_default();
        if now == "withdrawn" {
            return Err(invalid("application_withdrawn"));
        }
        if !EMPLOYER_APPLICATION_STATUSES.contains(&status) {
            return Err(invalid("bad_status"));
        }
        if now == status {
            return Ok(());
        }
        self.hr_put(
            Kind::Application,
            &m.organization_id,
            id,
            json!({ "status": status }),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_employer_never_withdraws_and_a_withdrawn_one_stays() {
        assert_eq!(application_status_choices("submitted").len(), 7);
        assert!(!application_status_choices("hired").contains(&"withdrawn".to_owned()));
        assert_eq!(
            application_status_choices("withdrawn"),
            Vec::<String>::new()
        );
        assert_eq!(application_status_choices("lost"), Vec::<String>::new());
        assert!(application_closed("rejected") && !application_closed("interview"));
    }

    #[test]
    fn a_row_reads_its_posting_and_applicant() {
        let v = json!({
            "id": "a1", "status": "submitted", "applied_at": "2026-11-20T10:00:00Z",
            "job_posting_id": "p1", "cover_letter": "  ", "submitted_resume": "Ten years",
            "ai_match_score": 140, "ai_suggestions": ["Lead with sales", 3, ""],
            "hr_job_postings": {"organization_id": "o", "title": "Baker"},
            "candidate_profiles": {"name": "Ada", "email": null, "headline": "", "location": "Ottawa"}
        });
        let a = application(v, HrSyncState::default()).unwrap();
        assert_eq!(a.posting_title.as_deref(), Some("Baker"));
        assert_eq!(a.candidate_name.as_deref(), Some("Ada"));
        assert!(a.candidate_email.is_none() && a.candidate_headline.is_none());
        assert!(a.cover_letter.is_none());
        assert_eq!(a.match_score, Some(100));
        assert_eq!(a.suggestions, ["Lead with sales"]);
        // A row the server sent without its applicant still reads.
        let bare = application(json!({"id": "a2"}), HrSyncState::default()).unwrap();
        assert!(bare.candidate_name.is_none() && bare.resume.is_empty());
    }
}

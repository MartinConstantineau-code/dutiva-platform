//! An application's statuses and their rules (ADR-0026, decision 4), the
//! same on both sides of an application: HR's inbox (`hr_applications`)
//! and the candidate's own list (`careers`), so the employer and the
//! candidate describe one application the same way. `withdrawn` is the
//! candidate's word, never the employer's; a closed application cannot
//! be withdrawn.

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

/// Whether the candidate may withdraw an application now in `status`: a
/// status the core knows that is not closed.
#[must_use]
pub fn application_may_withdraw(status: &str) -> bool {
    APPLICATION_STATUSES.contains(&status) && !application_closed(status)
}

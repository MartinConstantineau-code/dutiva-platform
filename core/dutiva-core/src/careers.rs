//! Dutiva Careers (ADR-0026): a candidate's own side of Dutiva Web. Their
//! profile (with the résumé, `candidate_profiles.resume_text`), their
//! applications (`candidate_applications`) and the public job board
//! (`public_job_postings`), on HR's project and HR's accounts, in a vault
//! of their own: nothing here reads or keeps an organization's records.
//!
//! Like HR's workspace, the device keeps a copy so the app opens and reads
//! offline, and a change is drafted here and sent through a per-row
//! revision outbox. The server's compare-and-write RPC owns admission and
//! row revisions; a durable operation receipt makes a lost response retry
//! exactly, and a refusal comes back to the row. Signing out wipes it.
//!
//! The rules are the web portal's, ported: what a profile needs and its
//! bounds (years of experience clamped to 0–60), that an application
//! answers an open posting once, with a résumé, and that only an
//! application not yet closed can be withdrawn (the statuses are
//! `application_status`'s, shared with HR's inbox). The board's filters,
//! facets, sort and salary floor are the web board's. Salaries stay
//! decimal text (rule 6).

use rusqlite::{OptionalExtension, params};
use rust_decimal::Decimal;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::{Core, load_session};
use crate::application_status::application_may_withdraw;
use crate::error::{CoreError, Result};
use crate::remote::Session;
use crate::store::Store;

pub use dutiva_types::careers::{CareersBoardFilter, CareersFacets, CareersPosting};

pub(crate) fn invalid(code: &str) -> CoreError {
    CoreError::InvalidCareers(code.to_owned())
}

/// `PostgREST`'s page size while a sync reads whole owned/public sets.
const SYNC_PAGE: usize = 1000;
/// Durable identity of this exact local mutation, never sent as row data.
const OP_ID: &str = "_op_id";
/// The authoritative row last read beside a conflicted local copy. It stays
/// device-local and is removed once the conflict is resolved.
const SERVER_BODY: &str = "_server_body";
/// Self-reported years of experience stop here (the web's bound: a full
/// career from about 16; anything past it is a typing slip).
pub const MAX_YEARS_EXPERIENCE: u32 = 60;
/// A résumé's text, at most.
pub const MAX_RESUME: usize = 50_000;
/// A cover letter's text, at most.
pub const MAX_COVER_LETTER: usize = 10_000;
/// The salary floors the board offers (the web's bands), in dollars a year.
pub const SALARY_BANDS: [u32; 4] = [50_000, 80_000, 100_000, 125_000];
/// Hours a year an hourly rate is read at, for the salary floor only.
const HOURS_A_YEAR: u32 = 2080;

// ------------------------------------------------------------------ kinds

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Kind {
    Profile,
    Application,
    Posting,
    /// The job-search agent's settings (`candidate_agent_settings`), one
    /// row keyed by the user.
    AgentSettings,
    /// A package the agent prepared (`candidate_external_applications`):
    /// the server's, only skipped from here.
    AgentApplication,
    /// A conversation with Claire on a `device` or `own` model: in the
    /// vault only, never sent or read from the server.
    ClaireLocal,
    /// A conversation with Claire on Dutiva's server, as last read.
    Claire,
}

impl Kind {
    const ALL: [Self; 7] = [
        Self::Profile,
        Self::Application,
        Self::Posting,
        Self::AgentSettings,
        Self::AgentApplication,
        Self::ClaireLocal,
        Self::Claire,
    ];

    pub(crate) fn code(self) -> &'static str {
        match self {
            Self::Profile => "profile",
            Self::Application => "application",
            Self::Posting => "posting",
            Self::AgentSettings => "agent_settings",
            Self::AgentApplication => "agent_application",
            Self::ClaireLocal => "claire_local",
            Self::Claire => "claire",
        }
    }

    pub(crate) fn table(self) -> &'static str {
        match self {
            Self::Profile => "candidate_profiles",
            Self::Application => "candidate_applications",
            Self::Posting => "public_job_postings",
            Self::AgentSettings => "candidate_agent_settings",
            Self::AgentApplication => "candidate_external_applications",
            Self::ClaireLocal | Self::Claire => "",
        }
    }
}

/// A record's sync state.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CareersSync {
    /// Changed on this device and not yet accepted by the server.
    pub pending: bool,
    /// The server's refusal code, if it refused the last change.
    pub error: Option<String>,
}

// ------------------------------------------------------------------ store

impl Store {
    pub(crate) fn careers_put(&self, kind: Kind, id: &str, body: &Value) -> Result<()> {
        let mut body = body.clone();
        body[OP_ID] = Value::String(Uuid::new_v4().to_string());
        self.conn.execute(
            "INSERT INTO careers_records (kind, id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, 1, 0, NULL)
             ON CONFLICT (kind, id) DO UPDATE SET
               body = excluded.body, revision = careers_records.revision + 1, error = NULL",
            params![kind.code(), id, body.to_string()],
        )?;
        Ok(())
    }

    pub(crate) fn careers_get(&self, kind: Kind, id: &str) -> Result<Option<Value>> {
        self.conn
            .query_row(
                "SELECT body FROM careers_records WHERE kind = ?1 AND id = ?2",
                params![kind.code(), id],
                |r| r.get::<_, String>(0),
            )
            .optional()?
            .map(|b| serde_json::from_str(&b).map_err(Into::into))
            .transpose()
    }

    pub(crate) fn careers_all(&self, kind: Kind) -> Result<Vec<(Value, CareersSync)>> {
        self.conn
            .prepare(
                "SELECT body, revision > sent AND error IS NULL, error FROM careers_records
                 WHERE kind = ?1",
            )?
            .query_map(params![kind.code()], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    CareersSync {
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

    fn careers_queued(&self) -> Result<Vec<(Kind, String, i64, Value)>> {
        let rows: Vec<(String, String, i64, String)> = self
            .conn
            .prepare(
                "SELECT kind, id, revision, body FROM careers_records
                 WHERE revision > sent AND error IS NULL ORDER BY rowid",
            )?
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))?
            .collect::<std::result::Result<_, _>>()?;
        rows.into_iter()
            .filter_map(|(kind, id, rev, body)| {
                let kind = Kind::ALL.into_iter().find(|k| k.code() == kind)?;
                Some(
                    serde_json::from_str(&body)
                        .map(|b| (kind, id, rev, b))
                        .map_err(Into::into),
                )
            })
            .collect()
    }

    fn careers_sent(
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
                    "SELECT body, revision FROM careers_records WHERE kind = ?1 AND id = ?2",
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
                    obj.remove(OP_ID);
                }
                tx.execute(
                    "UPDATE careers_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
                    params![kind.code(), id, body.to_string()],
                )?;
            }
        }
        if error.is_some_and(|code| !matches!(code, "sync_conflict" | "key_conflict")) {
            let current = tx
                .query_row(
                    "SELECT body FROM careers_records WHERE kind = ?1 AND id = ?2",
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
                    "UPDATE careers_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
                    params![kind.code(), id, body.to_string()],
                )?;
            }
        }
        tx.execute(
            "UPDATE careers_records SET sent = max(sent, ?3), error = ?4
             WHERE kind = ?1 AND id = ?2",
            params![kind.code(), id, revision, error],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Replaces the rows of `kind` with the server's, keeping every row
    /// still held on this device (queued or refused).
    pub(crate) fn careers_apply(&self, kind: Kind, rows: &[Value]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "DELETE FROM careers_records WHERE kind = ?1 AND revision <= sent AND error IS NULL",
            params![kind.code()],
        )?;
        for row in rows {
            let Some(id) = row.get("id").and_then(Value::as_str) else {
                continue;
            };
            tx.execute(
                "INSERT INTO careers_records (kind, id, body, revision, sent, error)
                 VALUES (?1, ?2, ?3, 0, 0, NULL)
                 ON CONFLICT (kind, id) DO NOTHING",
                params![kind.code(), id, row.to_string()],
            )?;
        }

        // A refused compare-write keeps the member's local row as the visible
        // copy. Keep the authoritative row beside it, device-local only, so an
        // explicit resolution can either rebase the local facts or accept the
        // server's row without another network read.
        let conflicted: Vec<(String, String)> = tx
            .prepare(
                "SELECT id, body FROM careers_records
                 WHERE kind = ?1 AND error IN ('sync_conflict', 'key_conflict')",
            )?
            .query_map(params![kind.code()], |r| Ok((r.get(0)?, r.get(1)?)))?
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
                "UPDATE careers_records SET body = ?3 WHERE kind = ?1 AND id = ?2",
                params![kind.code(), id, local.to_string()],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Finds the one conflicted singleton row when the caller cannot know
    /// its server-owned id; ordinary rows must name their id.
    fn careers_conflicted_row_id(&self, kind: Kind, id: &str) -> Result<Option<String>> {
        if !id.is_empty() {
            return Ok(Some(id.to_string()));
        }
        if kind != Kind::AgentSettings {
            return Ok(None);
        }
        self.conn
            .query_row(
                "SELECT id FROM careers_records
                 WHERE kind = ?1 AND error IN ('sync_conflict', 'key_conflict')
                 LIMIT 1",
                params![kind.code()],
                |r| r.get(0),
            )
            .optional()
            .map_err(Into::into)
    }

    /// Replaces a conflicted local row with the authoritative copy last read.
    /// Returns false when the row is missing, not conflicted, or the server
    /// state has not been read since the refusal.
    pub(crate) fn careers_use_server_row(&self, kind: Kind, id: &str) -> Result<bool> {
        let Some(row_id) = self.careers_conflicted_row_id(kind, id)? else {
            return Ok(false);
        };
        let current = self
            .conn
            .query_row(
                "SELECT body, error FROM careers_records WHERE kind = ?1 AND id = ?2",
                params![kind.code(), row_id],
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
                "UPDATE careers_records SET body = ?3, revision = 0, sent = 0, error = NULL
                 WHERE kind = ?1 AND id = ?2",
                params![kind.code(), row_id, server.to_string()],
            )?;
        } else {
            self.conn.execute(
                "DELETE FROM careers_records WHERE kind = ?1 AND id = ?2",
                params![kind.code(), row_id],
            )?;
        }
        Ok(true)
    }

    /// Requeues the conflicted local facts as a new deliberate mutation on
    /// top of the authoritative revision last read. Returns false under the
    /// same conditions as [`Store::careers_use_server_row`].
    pub(crate) fn careers_keep_local_row(&self, kind: Kind, id: &str) -> Result<bool> {
        let Some(row_id) = self.careers_conflicted_row_id(kind, id)? else {
            return Ok(false);
        };
        let current = self
            .conn
            .query_row(
                "SELECT body, revision, error FROM careers_records WHERE kind = ?1 AND id = ?2",
                params![kind.code(), row_id],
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
            obj.insert(OP_ID.into(), json!(Uuid::new_v4().to_string()));
        }
        self.conn.execute(
            "UPDATE careers_records SET body = ?3, revision = ?4, error = NULL
             WHERE kind = ?1 AND id = ?2",
            params![kind.code(), row_id, body.to_string(), revision + 1],
        )?;
        Ok(true)
    }
}

// ---------------------------------------------------------------- profile

/// The candidate's profile (`candidate_profiles`): who they are, and their
/// résumé as text.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CareersProfile {
    /// The profile's id (empty before the first save).
    pub id: String,
    /// Their name.
    pub name: String,
    /// The email employers reach them at.
    pub email: String,
    /// A phone number.
    pub phone: Option<String>,
    /// Where they are.
    pub location: String,
    /// A line under their name ("Pastry chef").
    pub headline: String,
    /// A few sentences about them.
    pub summary: String,
    /// Their résumé, as text.
    pub resume_text: String,
    /// A cover letter they reuse.
    pub cover_letter: Option<String>,
    /// Their `LinkedIn` address.
    pub linkedin: Option<String>,
    /// Their own site.
    pub website: Option<String>,
    /// Their current role.
    pub current_role: Option<String>,
    /// Years of experience, 0 to [`MAX_YEARS_EXPERIENCE`].
    pub years_experience: Option<u32>,
    /// `authorized`, `needs_sponsorship` or `unknown`.
    pub work_authorization: String,
    /// Whether its change waits for the server, or was refused.
    pub sync: CareersSync,
}

/// What `candidate_profiles.work_authorization` takes.
pub const WORK_AUTHORIZATIONS: [&str; 3] = ["authorized", "needs_sponsorship", "unknown"];

pub(crate) fn s(v: &Value, key: &str) -> String {
    v.get(key)
        .and_then(Value::as_str)
        .unwrap_or_default()
        .to_owned()
}

pub(crate) fn opt(v: &Value, key: &str) -> Option<String> {
    v.get(key)
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|x| !x.is_empty())
        .map(str::to_owned)
}

pub(crate) fn strings(v: &Value) -> Vec<String> {
    v.as_array().map_or_else(Vec::new, |a| {
        a.iter()
            .filter_map(|x| x.as_str().map(str::trim))
            .filter(|x| !x.is_empty())
            .map(str::to_owned)
            .collect()
    })
}

fn profile_of(v: &Value, sync: CareersSync) -> CareersProfile {
    CareersProfile {
        id: s(v, "id"),
        name: s(v, "name"),
        email: s(v, "email"),
        phone: opt(v, "phone"),
        location: s(v, "location"),
        headline: s(v, "headline"),
        summary: s(v, "summary"),
        resume_text: s(v, "resume_text"),
        cover_letter: opt(v, "cover_letter"),
        linkedin: opt(v, "linkedin"),
        website: opt(v, "website"),
        current_role: opt(v, "current_role"),
        years_experience: v["years_experience"].as_i64().map(clamp_years),
        work_authorization: opt(v, "work_authorization").unwrap_or_else(|| "unknown".into()),
        sync,
    }
}

/// Years of experience as the profile keeps them: whole years, 0 to
/// [`MAX_YEARS_EXPERIENCE`] (the web's `clampYearsExperience`).
#[must_use]
pub fn clamp_years(years: i64) -> u32 {
    u32::try_from(years.clamp(0, i64::from(MAX_YEARS_EXPERIENCE))).unwrap_or(0)
}

pub(crate) fn bounded(value: &str, max: usize) -> Result<String> {
    let v = value.trim();
    if v.chars().count() > max {
        return Err(invalid("too_long"));
    }
    Ok(v.to_owned())
}

pub(crate) fn bounded_opt(value: Option<String>, max: usize) -> Result<Option<String>> {
    value
        .map(|v| bounded(&v, max))
        .transpose()
        .map(|v| v.filter(|v| !v.is_empty()))
}

fn email_ok(e: &str) -> bool {
    e.split_once('@').is_some_and(|(a, b)| {
        !a.is_empty() && b.contains('.') && !b.starts_with('.') && !b.ends_with('.')
    }) && !e.contains(char::is_whitespace)
}

fn url(value: Option<String>) -> Result<Option<String>> {
    let Some(v) = bounded_opt(value, 300)? else {
        return Ok(None);
    };
    let lower = v.to_ascii_lowercase();
    let rest = lower
        .strip_prefix("https://")
        .or_else(|| lower.strip_prefix("http://"))
        .ok_or_else(|| invalid("bad_url"))?;
    if rest.is_empty() || rest.contains(char::is_whitespace) || !rest.contains('.') {
        return Err(invalid("bad_url"));
    }
    Ok(Some(v))
}

/// The profile as the core keeps it, or the rule it breaks.
///
/// # Errors
/// `InvalidCareers` (`blank_name`, `bad_email`, `bad_url`,
/// `bad_work_authorization`, `too_long`).
pub fn clean_profile(p: CareersProfile) -> Result<CareersProfile> {
    let name = bounded(&p.name, 120)?;
    if name.is_empty() {
        return Err(invalid("blank_name"));
    }
    let email = bounded(&p.email, 254)?;
    if !email_ok(&email) {
        return Err(invalid("bad_email"));
    }
    if !WORK_AUTHORIZATIONS.contains(&p.work_authorization.as_str()) {
        return Err(invalid("bad_work_authorization"));
    }
    Ok(CareersProfile {
        id: p.id,
        name,
        email,
        phone: bounded_opt(p.phone, 40)?,
        location: bounded(&p.location, 120)?,
        headline: bounded(&p.headline, 160)?,
        summary: bounded(&p.summary, 4000)?,
        resume_text: bounded(&p.resume_text, MAX_RESUME)?,
        cover_letter: bounded_opt(p.cover_letter, MAX_COVER_LETTER)?,
        linkedin: url(p.linkedin)?,
        website: url(p.website)?,
        current_role: bounded_opt(p.current_role, 120)?,
        years_experience: p.years_experience.map(|y| clamp_years(i64::from(y))),
        work_authorization: p.work_authorization,
        sync: CareersSync::default(),
    })
}

// ---------------------------------------------------------------- postings

fn decimal_text(v: &Value) -> Option<String> {
    match v {
        Value::String(x) => {
            crate::money::parse_decimal_exact(x.trim()).map(|d| d.normalize().to_string())
        }
        Value::Number(n) => {
            crate::money::parse_decimal_exact(&n.to_string()).map(|d| d.normalize().to_string())
        }
        _ => None,
    }
}

fn posting_of(v: &Value) -> CareersPosting {
    let (location, employment) = (s(v, "location"), s(v, "type"));
    CareersPosting {
        id: s(v, "id"),
        slug: s(v, "slug"),
        organization_name: s(v, "organization_name"),
        title: s(v, "title"),
        department: s(v, "department"),
        workplace: workplace(&location, &employment).to_owned(),
        location,
        employment,
        description: s(v, "description"),
        requirements: strings(&v["requirements"]),
        responsibilities: strings(&v["responsibilities"]),
        benefits: strings(&v["benefits"]),
        salary_min: decimal_text(&v["salary_min"]),
        salary_max: decimal_text(&v["salary_max"]),
        salary_period: if s(v, "salary_period") == "hour" {
            "hour".into()
        } else {
            "year".into()
        },
        employer_blurb: opt(v, "employer_blurb"),
        posted: opt(v, "posted_date"),
        closing: opt(v, "closing_date"),
    }
}

/// Folded for matching: accents dropped, lower case (the web's `matches`).
fn fold(text: &str) -> String {
    text.chars()
        .flat_map(char::to_lowercase)
        .map(|c| match c {
            'à' | 'á' | 'â' | 'ä' | 'ã' | 'å' => 'a',
            'ç' => 'c',
            'è' | 'é' | 'ê' | 'ë' => 'e',
            'ì' | 'í' | 'î' | 'ï' => 'i',
            'ñ' => 'n',
            'ò' | 'ó' | 'ô' | 'ö' | 'õ' => 'o',
            'ù' | 'ú' | 'û' | 'ü' => 'u',
            'ý' | 'ÿ' => 'y',
            c => c,
        })
        .collect()
}

/// Whether a posting is remote, hybrid or on site, from its location and
/// type (the web's `workplaceType`, English and French).
#[must_use]
pub fn workplace(location: &str, employment: &str) -> &'static str {
    let hay = fold(&format!("{location} {employment}"));
    if ["remote", "teletravail", "telework", "a distance"]
        .iter()
        .any(|w| hay.contains(w))
    {
        "remote"
    } else if hay.contains("hybrid") {
        "hybrid"
    } else {
        "onsite"
    }
}

/// A posting's salary ceiling a year, for the board's floor only: its
/// maximum, else its minimum, an hourly rate at 2,080 hours.
fn annual_ceiling(p: &CareersPosting) -> Option<Decimal> {
    let top = p.salary_max.as_ref().or(p.salary_min.as_ref())?;
    let top = crate::money::parse_decimal_exact(top)?;
    Some(if p.salary_period == "hour" {
        top * Decimal::from(HOURS_A_YEAR)
    } else {
        top
    })
}

/// The day an RFC 3339 time (or a bare date) falls on, `YYYY-MM-DD`.
fn day_of(at: &str) -> &str {
    at.get(..10).unwrap_or(at)
}

/// Whether a posting takes applications on `today` (`YYYY-MM-DD`): it is
/// on the board, and its closing day, if any, is not past.
#[must_use]
pub fn posting_open(p: &CareersPosting, today: &str) -> bool {
    p.closing.as_deref().is_none_or(|c| day_of(c) >= today)
}

fn relevance(p: &CareersPosting, q: &str) -> u32 {
    let has = |t: &str| fold(t).contains(q);
    [
        (p.title.as_str(), 4),
        (p.department.as_str(), 2),
        (p.organization_name.as_str(), 2),
        (p.location.as_str(), 1),
        (p.employment.as_str(), 1),
    ]
    .iter()
    .filter(|(t, _)| has(t))
    .map(|(_, w)| w)
    .sum()
}

/// The board's postings for `filter`, open on `today`, newest first or
/// by relevance (the web's `filterPostings`).
#[must_use]
pub fn filter_postings(
    postings: Vec<CareersPosting>,
    filter: &CareersBoardFilter,
    today: &str,
) -> Vec<CareersPosting> {
    let q = fold(filter.query.trim());
    let floor = Decimal::from(filter.salary_min);
    let mut out: Vec<CareersPosting> = postings
        .into_iter()
        .filter(|p| posting_open(p, today))
        .filter(|p| filter.location.is_empty() || p.location == filter.location)
        .filter(|p| filter.employer.is_empty() || p.organization_name == filter.employer)
        .filter(|p| filter.department.is_empty() || p.department == filter.department)
        .filter(|p| filter.workplace.is_empty() || p.workplace == filter.workplace)
        .filter(|p| filter.salary_min == 0 || annual_ceiling(p).is_some_and(|c| c >= floor))
        .filter(|p| {
            q.is_empty()
                || [
                    &p.title,
                    &p.department,
                    &p.location,
                    &p.organization_name,
                    &p.employment,
                ]
                .iter()
                .any(|t| fold(t).contains(&q))
        })
        .collect();
    let posted = |p: &CareersPosting| p.posted.clone().unwrap_or_default();
    if filter.sort == "relevance" && !q.is_empty() {
        out.sort_by(|a, b| {
            relevance(b, &q)
                .cmp(&relevance(a, &q))
                .then_with(|| posted(b).cmp(&posted(a)))
        });
    } else {
        out.sort_by_key(|p| std::cmp::Reverse(posted(p)));
    }
    out
}

/// The board's facets (the web's `boardFacets`), sorted with accents
/// folded so French names fall where a reader looks for them.
#[must_use]
pub fn board_facets(postings: &[CareersPosting]) -> CareersFacets {
    let uniq = |f: &dyn Fn(&CareersPosting) -> &str| {
        let mut v: Vec<String> = postings
            .iter()
            .map(|p| f(p).trim().to_owned())
            .filter(|x| !x.is_empty())
            .collect();
        v.sort_by(|a, b| fold(a).cmp(&fold(b)).then(a.cmp(b)));
        v.dedup();
        v
    };
    let ceilings: Vec<Decimal> = postings.iter().filter_map(annual_ceiling).collect();
    CareersFacets {
        locations: uniq(&|p| &p.location),
        employers: uniq(&|p| &p.organization_name),
        departments: uniq(&|p| &p.department),
        workplaces: ["remote", "hybrid", "onsite"]
            .into_iter()
            .filter(|w| postings.iter().any(|p| p.workplace == *w))
            .map(str::to_owned)
            .collect(),
        salary_bands: SALARY_BANDS
            .into_iter()
            .filter(|b| ceilings.iter().any(|c| *c >= Decimal::from(*b)))
            .collect(),
    }
}

// ------------------------------------------------------------ applications

/// One of the candidate's applications.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CareersApplication {
    /// The application's id.
    pub id: String,
    /// The posting it answers.
    pub posting_id: String,
    /// The posting's title, if it is still on the board.
    pub posting_title: Option<String>,
    /// The employer, if the posting is still on the board.
    pub organization_name: Option<String>,
    /// One of the application statuses (`application_status`).
    pub status: String,
    /// When it was sent (RFC 3339; empty until the server has it).
    pub applied_at: String,
    /// The cover letter sent with it.
    pub cover_letter: Option<String>,
    /// The résumé as sent.
    pub resume: String,
    /// The candidate may withdraw it now.
    pub may_withdraw: bool,
    /// Whether its change waits for the server, or was refused.
    pub sync: CareersSync,
}

// ------------------------------------------------------------------- core

/// Careers' product implementation context (ADR-0031). It borrows the shared
/// core but exposes only shared store/session/model services and Careers'
/// remote; it never dereferences to the whole crate-private core.
pub(crate) struct CareersCoreRef<'a> {
    core: &'a Core,
    pub(crate) remote: &'a dyn crate::remote::Remote,
}

impl<'a> CareersCoreRef<'a> {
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

    pub(crate) fn renew(&self, session: &Session) -> Result<Session> {
        self.core.renew(session)
    }

    pub(crate) fn sign_out(&self) -> Result<()> {
        self.core.sign_out()
    }

    pub(crate) fn sync_all(&self) -> Result<crate::api::SyncReport> {
        self.core.sync()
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

    pub(crate) fn agent_note(
        &self,
        kind: &str,
        action: &str,
        dedupe: &str,
        args: &[String],
    ) -> Result<()> {
        self.core.agent_note(kind, action, dedupe, args)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // product-context seam
impl Core {
    #[cfg(feature = "careers_core")]
    pub(crate) fn careers(&self) -> CareersCoreRef<'_> {
        CareersCoreRef::new(self)
    }
}

impl CareersCoreRef<'_> {
    pub(crate) fn careers_product(&self) -> Result<()> {
        if self.remote.domain() == "careers" {
            Ok(())
        } else {
            Err(invalid("not_careers"))
        }
    }

    pub(crate) fn careers_user(&self) -> Result<String> {
        load_session(&self.db())?
            .map(|s| s.user_id)
            .ok_or(CoreError::SignedOut)
    }

    /// The server revision currently held with a local row, if it has one.
    pub(crate) fn careers_server_revision(&self, kind: Kind, id: &str) -> Result<Option<i64>> {
        Ok(self
            .db()
            .careers_get(kind, id)?
            .and_then(|v| v.get("sync_revision").and_then(Value::as_i64)))
    }

    /// The candidate's profile, from the device's copy (offline); `None`
    /// before they make one.
    ///
    /// # Errors
    /// `InvalidCareers("not_careers")` outside Careers; a store failure.
    pub(crate) fn careers_profile(&self) -> Result<Option<CareersProfile>> {
        self.careers_product()?;
        Ok(self
            .db()
            .careers_all(Kind::Profile)?
            .into_iter()
            .next()
            .map(|(v, s)| profile_of(&v, s)))
    }

    /// Saves the candidate's profile on the device and queues it: their
    /// first, or a change to theirs. Returns its id.
    ///
    /// # Errors
    /// `SignedOut`; `InvalidCareers` (`blank_name`, `bad_email`, `bad_url`,
    /// `bad_work_authorization`, `too_long`).
    pub(crate) fn careers_save_profile(&self, profile: CareersProfile) -> Result<String> {
        self.careers_product()?;
        let user = self.careers_user()?;
        let p = clean_profile(profile)?;
        let existing = self.careers_profile()?;
        let id = existing
            .map(|e| e.id)
            .filter(|i| !i.is_empty())
            .unwrap_or_else(|| Uuid::new_v4().to_string());
        let mut body = self
            .db()
            .careers_get(Kind::Profile, &id)?
            .unwrap_or_else(|| json!({}));
        let fields = json!({
            "id": id, "user_id": user, "name": p.name, "email": p.email,
            "phone": p.phone, "location": p.location, "headline": p.headline,
            "summary": p.summary, "resume_text": p.resume_text,
            "cover_letter": p.cover_letter, "linkedin": p.linkedin,
            "website": p.website, "current_role": p.current_role,
            "years_experience": p.years_experience,
            "work_authorization": p.work_authorization,
        });
        if let (Some(base), Value::Object(over)) = (body.as_object_mut(), fields) {
            base.extend(over);
        }
        self.db().careers_put(Kind::Profile, &id, &body)?;
        Ok(id)
    }

    fn careers_postings(&self) -> Result<Vec<CareersPosting>> {
        Ok(self
            .db()
            .careers_all(Kind::Posting)?
            .into_iter()
            .map(|(v, _)| posting_of(&v))
            .collect())
    }

    /// The board for `filter`, as last read (offline): postings open on
    /// `today` (`YYYY-MM-DD`), newest first or by relevance.
    ///
    /// # Errors
    /// `InvalidCareers("not_careers")`; a store failure.
    pub(crate) fn careers_board(
        &self,
        filter: &CareersBoardFilter,
        today: &str,
    ) -> Result<Vec<CareersPosting>> {
        self.careers_product()?;
        Ok(filter_postings(self.careers_postings()?, filter, today))
    }

    /// The board's filter choices, from the postings open on `today`.
    ///
    /// # Errors
    /// As [`Core::careers_board`].
    pub(crate) fn careers_board_facets(&self, today: &str) -> Result<CareersFacets> {
        self.careers_product()?;
        let open: Vec<CareersPosting> = self
            .careers_postings()?
            .into_iter()
            .filter(|p| posting_open(p, today))
            .collect();
        Ok(board_facets(&open))
    }

    /// One posting, as last read, by its id or public slug; `None` once it
    /// has left the board.
    ///
    /// # Errors
    /// As [`Core::careers_board`].
    pub(crate) fn careers_posting(&self, id: &str) -> Result<Option<CareersPosting>> {
        self.careers_product()?;
        if let Some(v) = self.db().careers_get(Kind::Posting, id)? {
            return Ok(Some(posting_of(&v)));
        }
        Ok(self
            .db()
            .careers_all(Kind::Posting)?
            .into_iter()
            .map(|(v, _)| v)
            .find(|v| s(v, "slug") == id)
            .map(|v| posting_of(&v)))
    }

    /// The candidate's applications, newest first (offline). A new one
    /// reads as `submitted` until the server has it.
    ///
    /// # Errors
    /// As [`Core::careers_board`].
    pub(crate) fn careers_applications(&self) -> Result<Vec<CareersApplication>> {
        self.careers_product()?;
        // Read first: the store's lock is taken again for each posting.
        let rows = self.db().careers_all(Kind::Application)?;
        let mut out: Vec<CareersApplication> = rows
            .into_iter()
            .map(|(v, sync)| {
                let applied_posting = s(&v, "job_posting_id");
                let posting = self
                    .db()
                    .careers_get(Kind::Posting, &applied_posting)
                    .ok()
                    .flatten()
                    .or_else(|| {
                        self.db()
                            .careers_all(Kind::Posting)
                            .ok()?
                            .into_iter()
                            .map(|(p, _)| p)
                            .find(|p| s(p, "slug") == applied_posting)
                    })
                    .map(|p| posting_of(&p));
                let status = opt(&v, "status").unwrap_or_else(|| "submitted".into());
                CareersApplication {
                    id: s(&v, "id"),
                    posting_id: s(&v, "job_posting_id"),
                    posting_title: posting.as_ref().map(|p| p.title.clone()),
                    organization_name: posting.map(|p| p.organization_name),
                    may_withdraw: application_may_withdraw(&status),
                    status,
                    applied_at: s(&v, "applied_at"),
                    cover_letter: opt(&v, "cover_letter"),
                    resume: s(&v, "submitted_resume"),
                    sync,
                }
            })
            .collect();
        out.sort_by(|a, b| {
            // A draft not yet sent (no time) is the newest.
            let at = |x: &CareersApplication| {
                if x.applied_at.is_empty() {
                    "~".to_owned()
                } else {
                    x.applied_at.clone()
                }
            };
            at(b).cmp(&at(a)).then(a.id.cmp(&b.id))
        });
        Ok(out)
    }

    /// Applies to a posting open on `today`, with a cover letter if given
    /// and `resume` (empty: the profile's résumé). Drafted here and sent
    /// at the next sync. Returns the application's id.
    ///
    /// # Errors
    /// `InvalidCareers` (`no_profile`, `no_posting`, `posting_closed`,
    /// `already_applied`, `blank_resume`, `too_long`).
    pub(crate) fn careers_apply(
        &self,
        posting_id: &str,
        cover_letter: Option<String>,
        resume: &str,
        today: &str,
    ) -> Result<String> {
        self.careers_product()?;
        let profile = self
            .careers_profile()?
            .filter(|p| !p.id.is_empty())
            .ok_or_else(|| invalid("no_profile"))?;
        let posting = self
            .careers_posting(posting_id)?
            .ok_or_else(|| invalid("no_posting"))?;
        if !posting_open(&posting, today) {
            return Err(invalid("posting_closed"));
        }
        if self
            .db()
            .careers_all(Kind::Application)?
            .iter()
            .any(|(v, _)| {
                let applied = s(v, "job_posting_id");
                applied == posting.id || (!posting.slug.is_empty() && applied == posting.slug)
            })
        {
            return Err(invalid("already_applied"));
        }
        let resume = if resume.trim().is_empty() {
            profile.resume_text.clone()
        } else {
            bounded(resume, MAX_RESUME)?
        };
        if resume.trim().is_empty() {
            return Err(invalid("blank_resume"));
        }
        let cover_letter = bounded_opt(cover_letter, MAX_COVER_LETTER)?;
        let id = Uuid::new_v4().to_string();
        self.db().careers_put(
            Kind::Application,
            &id,
            &json!({
                "id": id, "candidate_id": profile.id, "job_posting_id": posting.id,
                "cover_letter": cover_letter, "submitted_resume": resume,
                "status": "submitted", "_new": true,
            }),
        )?;
        Ok(id)
    }

    /// Withdraws one of the candidate's applications, queued: the one
    /// change the server lets a candidate make to it.
    ///
    /// # Errors
    /// `InvalidCareers` (`not_found`, `application_closed`).
    pub(crate) fn careers_withdraw(&self, id: &str) -> Result<()> {
        self.careers_product()?;
        let mut body = self
            .db()
            .careers_get(Kind::Application, id)?
            .ok_or_else(|| invalid("not_found"))?;
        let status = opt(&body, "status").unwrap_or_else(|| "submitted".into());
        if !application_may_withdraw(&status) {
            return Err(invalid("application_closed"));
        }
        body["status"] = json!("withdrawn");
        self.db().careers_put(Kind::Application, id, &body)
    }

    fn careers_conflict_kind(kind: &str) -> Result<Kind> {
        match kind {
            "profile" => Ok(Kind::Profile),
            "application" => Ok(Kind::Application),
            "agent_settings" => Ok(Kind::AgentSettings),
            "agent_application" => Ok(Kind::AgentApplication),
            _ => Err(invalid("bad_kind")),
        }
    }

    /// Accepts the authoritative row last read for one conflicted candidate
    /// row, discarding this device's conflicting version. The server copy is
    /// read during the sync that reports the conflict; this method itself
    /// does not guess or overwrite server state.
    ///
    /// # Errors
    /// `InvalidCareers` (`bad_kind`, `not_conflicted`); a store failure.
    pub(crate) fn careers_use_server_row(&self, kind: &str, id: &str) -> Result<()> {
        self.careers_product()?;
        let kind = Self::careers_conflict_kind(kind)?;
        if self.db().careers_use_server_row(kind, id)? {
            Ok(())
        } else {
            Err(invalid("not_conflicted"))
        }
    }

    /// Reapplies this device's conflicted row as a new deliberate mutation
    /// on top of the authoritative revision last read. It mints a new
    /// operation id because the base revision is part of the exact mutation.
    ///
    /// # Errors
    /// `InvalidCareers` (`bad_kind`, `not_conflicted`); a store failure.
    pub(crate) fn careers_keep_local_row(&self, kind: &str, id: &str) -> Result<()> {
        self.careers_product()?;
        let kind = Self::careers_conflict_kind(kind)?;
        if self.db().careers_keep_local_row(kind, id)? {
            Ok(())
        } else {
            Err(invalid("not_conflicted"))
        }
    }

    pub(crate) fn careers_send(
        &self,
        session: &mut Session,
        send: impl Fn(&str) -> Result<()>,
    ) -> Result<Option<String>> {
        let outcome = match send(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                send(&session.access_token)
            }
            other => other,
        };
        match outcome {
            Ok(()) => Ok(None),
            Err(CoreError::Rejected(code)) => Ok(Some(code)),
            Err(e) => Err(e),
        }
    }

    /// Calls a `PostgREST` RPC, renewing an expired token once. `Err` inside
    /// the inner result is the server's refusal code, not a transport failure.
    pub(crate) fn careers_rpc(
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

    pub(crate) fn careers_read(&self, session: &mut Session, path: &str) -> Result<Vec<Value>> {
        let rows = match self.remote.get_rows(&session.access_token, path) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                self.remote.get_rows(&session.access_token, path)
            }
            other => other,
        }?;
        rows.as_array()
            .cloned()
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    /// Reads every row of an id-ordered query. Only an empty keyset page proves
    /// completion: the server may cap one response below the requested size.
    pub(crate) fn careers_read_all(&self, session: &mut Session, path: &str) -> Result<Vec<Value>> {
        let mut all = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after = String::new();
        loop {
            let keyset = if after.is_empty() {
                String::new()
            } else {
                format!("&id=gt.{after}")
            };
            let page = self.careers_read(session, &format!("{path}&limit={SYNC_PAGE}{keyset}"))?;
            if page.is_empty() {
                return Ok(all);
            }
            let mut next = None;
            for row in page {
                let id = row
                    .get("id")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                if id.is_empty() || !id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-') {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(id.to_owned()) {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                next = Some(id.to_owned());
                all.push(row);
            }
            after = next.ok_or_else(|| CoreError::Server("bad_response".into()))?;
        }
    }

    /// Careers' step of a sync: the queued changes (oldest first), then
    /// the candidate's profile and applications and the board.
    // One step per kind, in order: it reads best whole.
    #[allow(clippy::too_many_lines)]
    pub(crate) fn sync_careers(&self, session: &mut Session) -> Result<u32> {
        let mut pushed = 0;
        // Bound first: a guard in the `for` header would hold the store's
        // lock for the whole loop.
        let queued = self.db().careers_queued()?;
        for (kind, id, revision, body) in queued {
            if matches!(kind, Kind::Posting | Kind::ClaireLocal | Kind::Claire) {
                continue;
            }
            let base_revision = body.get("sync_revision").and_then(Value::as_i64);
            let operation_id = body.get(OP_ID).and_then(Value::as_str).map_or_else(
                || {
                    Uuid::new_v5(
                        &Uuid::NAMESPACE_URL,
                        format!("careers|{}|{id}|{revision}|{body}", kind.table()).as_bytes(),
                    )
                    .to_string()
                },
                str::to_owned,
            );
            let mut row = body.clone();
            if let Some(obj) = row.as_object_mut() {
                obj.retain(|k, _| {
                    !k.starts_with('_')
                        && k != "sync_revision"
                        && k != "created_at"
                        && k != "updated_at"
                });
            }
            // A status mutation is the only mutable fact on an application or
            // prepared package; server-read joined rows never become write data.
            if kind == Kind::AgentApplication
                || (kind == Kind::Application && base_revision.is_some())
            {
                row = json!({ "status": body["status"] });
            }
            let args = json!({
                "p_operation_id": operation_id,
                "p_table": kind.table(),
                "p_row_id": id,
                "p_base_revision": base_revision,
                "p_body": row,
                "p_deleted": false,
            });
            match self.careers_rpc(session, "candidate_row_sync_write", &args)? {
                Ok(result) => {
                    self.db().careers_sent(
                        kind,
                        &id,
                        revision,
                        None,
                        result.get("revision").and_then(Value::as_i64),
                    )?;
                    pushed += 1;
                }
                Err(code) => {
                    self.db()
                        .careers_sent(kind, &id, revision, Some(&code), None)?;
                }
            }
        }

        let user = Uuid::parse_str(&session.user_id).map_err(|_| CoreError::SignedOut)?;
        let profiles = self.careers_read(
            session,
            &format!(
                "/rest/v1/{}?select=id,user_id,name,email,phone,location,headline,summary,\
                 resume_text,cover_letter,linkedin,website,current_role,years_experience,\
                 work_authorization,sync_revision,created_at,updated_at&user_id=eq.{user}&limit=1",
                Kind::Profile.table()
            ),
        )?;
        self.db().careers_apply(Kind::Profile, &profiles)?;
        // Their own applications only: a candidate who is also an
        // organization member reads its applicants under RLS too.
        let mine = profiles
            .first()
            .and_then(|p| p["id"].as_str())
            .and_then(|i| Uuid::parse_str(i).ok());
        let applications = match mine {
            Some(profile) => self.careers_read_all(
                session,
                &format!(
                    "/rest/v1/{}?select=id,candidate_id,job_posting_id,status,cover_letter,\
                     submitted_resume,applied_at,sync_revision,updated_at&candidate_id=eq.{profile}\
                     &order=id.asc",
                    Kind::Application.table()
                ),
            )?,
            None => Vec::new(),
        };
        self.db().careers_apply(Kind::Application, &applications)?;
        let postings = self.careers_read_all(
            session,
            &format!(
                "/rest/v1/{}?select=id,slug,organization_name,title,department,location,type,\
                 description,requirements,responsibilities,benefits,salary_min::text,\
                 salary_max::text,salary_period,employer_blurb,status,posted_date,closing_date\
                 &order=id.asc",
                Kind::Posting.table()
            ),
        )?;
        self.db().careers_apply(Kind::Posting, &postings)?;
        // The agent: its settings (keyed by the user; the row's id is the
        // user's here) and the packages it prepared, with their postings.
        let mut settings = self.careers_read(
            session,
            &format!(
                "/rest/v1/{}?select=user_id,enabled,autonomy,keywords,locations,remote_ok,\
                 min_match_score,boards,daily_apply_cap,auto_submit_consented_at,\
                 auto_submit_consent_version,auto_submit_consented_cap,sync_revision,updated_at\
                 &user_id=eq.{user}&limit=1",
                Kind::AgentSettings.table()
            ),
        )?;
        for row in &mut settings {
            row["id"] = row["user_id"].clone();
        }
        self.db().careers_apply(Kind::AgentSettings, &settings)?;
        let packages = self.careers_read_all(
            session,
            &format!(
                "/rest/v1/{}?select=id,discovered_job_id,status,tailored_resume,cover_letter,\
                 match_score,channel,submitted_at,response,error,sync_revision,created_at,\
                 candidate_discovered_jobs(company,title,location,url,apply_url,source)\
                 &order=id.asc",
                Kind::AgentApplication.table()
            ),
        )?;
        self.db().careers_apply(Kind::AgentApplication, &packages)?;
        Ok(pushed)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn posting(id: &str, title: &str, location: &str, posted: &str) -> CareersPosting {
        CareersPosting {
            id: id.into(),
            title: title.into(),
            location: location.into(),
            organization_name: "Maple".into(),
            employment: "Full-time".into(),
            workplace: workplace(location, "Full-time").into(),
            posted: Some(posted.into()),
            salary_period: "year".into(),
            ..CareersPosting::default()
        }
    }

    #[test]
    fn years_are_clamped_and_a_profile_needs_a_name_and_an_email() {
        assert_eq!(clamp_years(-3), 0);
        assert_eq!(clamp_years(75), 60);
        let ok = CareersProfile {
            name: " Ada ".into(),
            email: "ada@example.ca".into(),
            work_authorization: "authorized".into(),
            years_experience: Some(90),
            linkedin: Some("https://linkedin.com/in/ada".into()),
            ..CareersProfile::default()
        };
        let p = clean_profile(ok.clone()).unwrap();
        assert_eq!((p.name.as_str(), p.years_experience), ("Ada", Some(60)));
        let bad = |f: &dyn Fn(&mut CareersProfile), code: &str| {
            let mut p = ok.clone();
            f(&mut p);
            assert!(matches!(clean_profile(p), Err(CoreError::InvalidCareers(c)) if c == code));
        };
        bad(&|p| p.name = "  ".into(), "blank_name");
        bad(&|p| p.email = "ada@".into(), "bad_email");
        bad(
            &|p| p.website = Some("javascript:alert(1)".into()),
            "bad_url",
        );
        bad(
            &|p| p.work_authorization = "maybe".into(),
            "bad_work_authorization",
        );
        bad(&|p| p.headline = "x".repeat(161), "too_long");
    }

    #[test]
    fn the_board_filters_folds_accents_and_ranks_like_the_web() {
        let mut a = posting("a", "Boulanger", "Montréal, QC", "2026-11-20T00:00:00Z");
        a.organization_name = "Érable".into();
        let mut b = posting("b", "Head baker", "Remote, Canada", "2026-11-22T00:00:00Z");
        b.salary_min = Some("30".into());
        b.salary_period = "hour".into();
        let mut c = posting("c", "Cashier", "Ottawa, ON", "2026-11-21T00:00:00Z");
        c.closing = Some("2026-11-01T00:00:00Z".into());
        c.department = "Baker support".into();
        let all = vec![a, b, c];
        let today = "2026-11-23";
        let ids = |f: &CareersBoardFilter| {
            filter_postings(all.clone(), f, today)
                .into_iter()
                .map(|p| p.id)
                .collect::<Vec<_>>()
        };
        // A closed posting never shows; newest first.
        assert_eq!(ids(&CareersBoardFilter::default()), ["b", "a"]);
        assert_eq!(
            ids(&CareersBoardFilter {
                query: "montreal".into(),
                ..Default::default()
            }),
            ["a"]
        );
        assert_eq!(
            ids(&CareersBoardFilter {
                workplace: "remote".into(),
                ..Default::default()
            }),
            ["b"]
        );
        // $30 an hour reaches $50,000 a year (2,080 hours); no salary never does.
        assert_eq!(
            ids(&CareersBoardFilter {
                salary_min: 50_000,
                ..Default::default()
            }),
            ["b"]
        );
        let facets = board_facets(&filter_postings(
            all.clone(),
            &CareersBoardFilter::default(),
            today,
        ));
        assert_eq!(facets.employers, ["Érable", "Maple"]);
        assert_eq!(facets.workplaces, ["remote", "onsite"]);
        assert_eq!(facets.salary_bands, [50_000]);
        assert!(posting_open(&all[0], today) && !posting_open(&all[2], today));
    }

    // ------------------------------------------------- against a fake server

    use std::collections::BTreeMap;
    use std::sync::{Arc, Mutex};

    use time::OffsetDateTime;

    const USER: &str = "6f1c1f9e-3b55-4d8a-9a52-0c7d1f0d4a11";

    /// HR's project, as far as Careers reaches it.
    #[derive(Default)]
    struct Server {
        tables: BTreeMap<String, BTreeMap<String, Value>>,
        reads: Vec<String>,
        /// Collection reads malformed into an object instead of an array, by table.
        object_reads: std::collections::BTreeSet<String>,
        refuse_insert: Option<String>,
        /// Every function call, by name, with its body.
        calls: Vec<(String, Value)>,
        /// The account-erasure endpoint's next refusal (`last_owner`…).
        delete_account_refusal: Option<String>,
        /// Operation receipts keyed by user and operation id: exact facts and result.
        sync_ops: BTreeMap<String, (String, Value)>,
        /// The fake server's monotonic row revision.
        next_sync_revision: i64,
        /// Committed row-sync writes, for exactly-once evidence.
        row_sync_writes: usize,
        /// Commit the write but lose its response once.
        drop_row_sync_response: bool,
    }

    #[derive(Clone, Default)]
    struct Fake(Arc<Mutex<Server>>);

    fn param<'a>(path: &'a str, key: &str) -> Option<&'a str> {
        path.split(['?', '&'])
            .find_map(|p| p.strip_prefix(&format!("{key}=eq.")))
    }

    impl crate::remote::Remote for Fake {
        fn domain(&self) -> &'static str {
            "careers"
        }
        fn request_code(&self, _: &str) -> Result<()> {
            Ok(())
        }
        fn verify_code(&self, email: &str, _: &str) -> Result<Session> {
            Ok(Session {
                access_token: "t".into(),
                refresh_token: "r".into(),
                expires_at: OffsetDateTime::now_utc().unix_timestamp() + 3600,
                user_id: USER.into(),
                email: email.into(),
            })
        }
        fn get_user(&self, _: &str) -> Result<crate::remote::AuthUser> {
            Err(CoreError::Offline)
        }
        fn refresh(&self, _: &str) -> Result<Session> {
            Err(CoreError::Offline)
        }
        fn record_cash(&self, _: &str, _: &crate::ledger::PendingCash) -> Result<()> {
            Err(CoreError::Offline)
        }
        fn fetch_accounts(&self, _: &str) -> Result<Vec<crate::ledger::ServerAccount>> {
            Err(CoreError::Offline)
        }
        fn fetch_cash_events(
            &self,
            _: &str,
            _: u32,
        ) -> Result<Vec<crate::ledger::ServerCashEvent>> {
            Err(CoreError::Offline)
        }
        #[cfg(feature = "memory")]
        fn push_memory(
            &self,
            _: &str,
            _: &crate::memory::MemoryOp,
        ) -> Result<Option<crate::memory::MemoryReceipt>> {
            panic!("Careers keeps no memory vault")
        }
        #[cfg(feature = "memory")]
        fn fetch_memory_changes(
            &self,
            _: &str,
            _since_seq: i64,
            _: u32,
        ) -> Result<crate::memory::MemoryPull> {
            panic!("Careers keeps no memory vault")
        }
        #[cfg(feature = "checkin")]
        fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
            panic!("no check-ins in Careers")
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
            panic!("no check-ins in Careers")
        }
        fn get_rows(&self, _: &str, path: &str) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            s.reads.push(path.to_owned());
            let table = path
                .trim_start_matches("/rest/v1/")
                .split('?')
                .next()
                .unwrap()
                .to_owned();
            if s.object_reads.contains(&table) {
                return Ok(json!({}));
            }
            let rows = s.tables.get(&table).cloned().unwrap_or_default();
            let limit = param(path, "limit")
                .and_then(|n| n.parse::<usize>().ok())
                .unwrap_or(usize::MAX);
            let keyset = path
                .split('&')
                .find_map(|p| p.strip_prefix("id=gt."))
                .unwrap_or_default();
            Ok(Value::Array(
                rows.into_values()
                    .filter(|r| param(path, "user_id").is_none_or(|u| r["user_id"] == u))
                    .filter(|r| param(path, "candidate_id").is_none_or(|c| r["candidate_id"] == c))
                    .filter(|r| keyset.is_empty() || r["id"].as_str().unwrap_or_default() > keyset)
                    .take(limit.min(500))
                    .collect(),
            ))
        }
        fn insert_member_row(&self, _: &str, table: &str, row: &Value) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            if let Some(code) = s.refuse_insert.clone() {
                return Err(CoreError::Rejected(code));
            }
            let id = row["id"].as_str().unwrap().to_owned();
            let rows = s.tables.entry(table.into()).or_default();
            if rows.contains_key(&id) {
                return Err(CoreError::Rejected("23505".into()));
            }
            let mut row = row.clone();
            row["status"] = json!("submitted");
            row["applied_at"] = json!("2026-11-23T15:00:00Z");
            rows.insert(id, row);
            Ok(())
        }
        fn upsert_member_row(&self, _: &str, table: &str, on: &str, row: &Value) -> Result<()> {
            assert!(matches!(on, "id" | "user_id"));
            assert!(row.get("_new").is_none(), "a device-only flag never leaves");
            let id = row[on].as_str().unwrap().to_owned();
            self.0
                .lock()
                .unwrap()
                .tables
                .entry(table.into())
                .or_default()
                .insert(id, row.clone());
            Ok(())
        }
        fn patch_rows(&self, _: &str, path: &str, fields: &Value) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            let table = path
                .trim_start_matches("/rest/v1/")
                .split('?')
                .next()
                .unwrap()
                .to_owned();
            let id = param(path, "id").unwrap().to_owned();
            let row = s
                .tables
                .get_mut(&table)
                .and_then(|t| t.get_mut(&id))
                .unwrap();
            for (k, v) in fields.as_object().unwrap() {
                row[k] = v.clone();
            }
            Ok(())
        }
        #[allow(clippy::too_many_lines)] // the fake server mirrors compare-and-write explicitly
        fn rpc(&self, _: &str, name: &str, args: &Value) -> Result<Value> {
            assert_eq!(name, "candidate_row_sync_write");
            let mut s = self.0.lock().unwrap();
            let table = args["p_table"].as_str().unwrap_or_default().to_owned();
            let row_id = args["p_row_id"].as_str().unwrap_or_default().to_owned();
            let op = args["p_operation_id"]
                .as_str()
                .unwrap_or_default()
                .to_owned();
            let receipt_key = format!("{USER}:{op}");
            let fingerprint = json!({
                "table": table,
                "row_id": row_id,
                "base_revision": args["p_base_revision"],
                "body": args["p_body"],
                "deleted": args["p_deleted"],
            })
            .to_string();
            if let Some((facts, result)) = s.sync_ops.get(&receipt_key) {
                if facts != &fingerprint {
                    return Err(CoreError::Rejected("key_conflict".into()));
                }
                return Ok(result.clone());
            }
            if let Some(code) = s.refuse_insert.clone()
                && table == "candidate_applications"
                && args["p_base_revision"].is_null()
            {
                return Err(CoreError::Rejected(code));
            }
            let base = args["p_base_revision"].as_i64();
            if args["p_deleted"].as_bool() == Some(true) {
                let rows = s.tables.entry(table.clone()).or_default();
                let old = rows.remove(&row_id);
                if let Some(old) = &old {
                    let current = old
                        .get("sync_revision")
                        .and_then(Value::as_i64)
                        .unwrap_or(0);
                    if base != Some(current) {
                        return Err(CoreError::Rejected("sync_conflict".into()));
                    }
                }
                if table == "candidate_profiles"
                    && let Some(applications) = s.tables.get_mut("candidate_applications")
                {
                    applications.retain(|_, r| r["candidate_id"] != json!(row_id));
                }
                let revision = old
                    .as_ref()
                    .and_then(|r| r.get("sync_revision"))
                    .and_then(Value::as_i64)
                    .unwrap_or(0);
                let result = json!({"result": "ok", "revision": revision, "table": table,
                                    "row_id": row_id, "deleted": true});
                s.sync_ops
                    .insert(receipt_key, (fingerprint, result.clone()));
                return Ok(result);
            }
            s.next_sync_revision += 1;
            let next_revision = s.next_sync_revision;
            let rows = s.tables.entry(table.clone()).or_default();
            let key = if table == "candidate_agent_settings" {
                USER.to_owned()
            } else {
                row_id.clone()
            };
            let existing = rows.get(&key).cloned();
            if let Some(old) = &existing {
                let current = old
                    .get("sync_revision")
                    .and_then(Value::as_i64)
                    .unwrap_or(0);
                if base != Some(current) {
                    return Err(CoreError::Rejected("sync_conflict".into()));
                }
            } else if base.is_some() || table == "candidate_external_applications" {
                return Err(CoreError::Rejected("sync_conflict".into()));
            }
            let revision = next_revision;
            let mut row = existing.unwrap_or_else(|| json!({}));
            if table == "candidate_applications" && base.is_some()
                || table == "candidate_external_applications"
            {
                row["status"] = args["p_body"]["status"].clone();
            } else {
                for (k, v) in args["p_body"].as_object().cloned().unwrap_or_default() {
                    row[k] = v;
                }
            }
            if table == "candidate_profiles" {
                row["id"] = json!(row_id);
                row["user_id"] = json!(USER);
            } else if table == "candidate_agent_settings" {
                row["user_id"] = json!(USER);
                if let Some(obj) = row.as_object_mut() {
                    obj.remove("id");
                }
            } else {
                row["id"] = json!(row_id);
            }
            if table == "candidate_applications" && row.get("applied_at").is_none() {
                row["status"] = json!(args["p_body"]["status"].as_str().unwrap_or("submitted"));
                row["applied_at"] = json!("2026-11-23T15:00:00Z");
            }
            row["sync_revision"] = json!(revision);
            rows.insert(key, row);
            s.row_sync_writes += 1;
            let result = json!({"result": "ok", "revision": revision, "table": table,
                                "row_id": row_id, "deleted": false});
            s.sync_ops
                .insert(receipt_key, (fingerprint, result.clone()));
            if s.drop_row_sync_response {
                s.drop_row_sync_response = false;
                return Err(CoreError::Offline);
            }
            Ok(result)
        }

        fn delete_rows(&self, _: &str, path: &str) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            let id = param(path, "id").unwrap().to_owned();
            s.tables.get_mut("candidate_profiles").unwrap().remove(&id);
            // Its applications go with it (ON DELETE CASCADE).
            if let Some(t) = s.tables.get_mut("candidate_applications") {
                t.retain(|_, r| r["candidate_id"] != json!(id));
            }
            Ok(())
        }
        fn call_function(&self, _: &str, name: &str, body: &Value) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            s.calls.push((name.to_owned(), body.clone()));
            if name == "delete-personal-account" {
                assert!(
                    body["operationId"]
                        .as_str()
                        .is_some_and(|id| !id.is_empty())
                );
                if let Some(code) = s.delete_account_refusal.take() {
                    return Err(CoreError::Rejected(code));
                }
                return Ok(json!({"deleted": true}));
            }
            Ok(
                match (name, body["kind"].as_str(), body["action"].as_str()) {
                    ("candidate-ai", Some("chat_thread_new"), _) => {
                        json!({"thread": {"id": "6f1c1f9e-0000-4000-8000-000000000001"}})
                    }
                    ("candidate-ai", Some("chat"), _) => json!({
                        "reply": "Lead with the ovens you ran.", "assistantId": "m2",
                        "suggests": ["Practise the answer"], "sources": [{"label": "Your profile"}]
                    }),
                    ("candidate-ai", Some("chat_threads"), _) => {
                        json!({"threads": [{"id": "t9", "title": "Salary", "created_at": "2026-11-20T00:00:00Z"}]})
                    }
                    ("candidate-ai", Some("chat_history"), _) => {
                        if body["threadId"] == json!("t9") {
                            json!({"turns": [
                                {"role": "user", "content": "What should I ask for?", "created_at": "2026-11-20T01:00:00Z"},
                                {"role": "assistant", "content": "A range.", "created_at": "2026-11-20T01:00:01Z"}
                            ]})
                        } else {
                            json!({"turns": []})
                        }
                    }
                    ("candidate-ai", None, _) => {
                        json!({"score": 77, "suggestions": ["Name the ovens"]})
                    }
                    ("candidate-job-agent", _, Some("scan")) => {
                        json!({"discovered": 3, "scored": 3, "prepared": 1, "submitted": 0, "errors": 0})
                    }
                    ("candidate-job-agent", _, Some("submit")) => {
                        if body["application_id"] == json!("6f1c1f9e-0000-4000-8000-0000000000bb") {
                            s.next_sync_revision += 1;
                            let revision = s.next_sync_revision;
                            if let Some(row) = s
                                .tables
                                .get_mut("candidate_external_applications")
                                .and_then(|rows| {
                                    rows.get_mut("6f1c1f9e-0000-4000-8000-0000000000bb")
                                })
                            {
                                row["status"] = json!("unconfirmed");
                                row["channel"] = json!("greenhouse_api");
                                row["error"] = json!("submission_outcome_unconfirmed");
                                row["sync_revision"] = json!(revision);
                            }
                            json!({"status": "unconfirmed", "channel": "greenhouse_api", "error": "submission_outcome_unconfirmed"})
                        } else {
                            json!({"status": "manual_required", "channel": "manual"})
                        }
                    }
                    other => panic!("unexpected call {other:?}"),
                },
            )
        }
    }

    fn core(fake: &Fake) -> Core {
        let core = Core::with_store(
            Store::open_in_memory(&[5; 32]).unwrap(),
            Box::new(fake.clone()),
        );
        core.verify_code("ada@example.ca", "123456").unwrap();
        core
    }

    fn me() -> CareersProfile {
        CareersProfile {
            name: "Ada Lovelace".into(),
            email: "ada@example.ca".into(),
            resume_text: "Ten years of sourdough.".into(),
            work_authorization: "authorized".into(),
            ..CareersProfile::default()
        }
    }

    fn seed_postings(fake: &Fake) {
        let mut s = fake.0.lock().unwrap();
        let t = s.tables.entry("public_job_postings".into()).or_default();
        t.insert(
            "p1".into(),
            json!({"id": "p1", "slug": "head-baker-p1", "title": "Head baker", "organization_name": "Maple",
                   "location": "Ottawa, ON", "type": "Full-time", "salary_min": "62000",
                   "salary_max": null, "salary_period": "year", "status": "active",
                   "posted_date": "2026-11-20T00:00:00Z", "closing_date": null,
                   "requirements": ["Sourdough"]}),
        );
        t.insert(
            "p2".into(),
            json!({"id": "p2", "title": "Cashier", "organization_name": "Maple",
                   "location": "Ottawa, ON", "type": "Part-time", "status": "active",
                   "posted_date": "2026-11-01T00:00:00Z",
                   "closing_date": "2026-11-10T00:00:00Z"}),
        );
    }

    #[test]
    fn capped_postings_sync_every_row() {
        let fake = Fake::default();
        {
            let mut s = fake.0.lock().unwrap();
            let rows = s.tables.entry("public_job_postings".into()).or_default();
            for index in 0..1001 {
                let id = format!("p{index:04}");
                rows.insert(
                    id.clone(),
                    json!({"id": id, "title": format!("Posting {index}"), "organization_name": "Maple",
                           "location": "Ottawa, ON", "type": "Full-time", "status": "active",
                           "posted_date": "2026-11-20T00:00:00Z", "closing_date": null}),
                );
            }
        }
        let core = core(&fake);
        core.sync().unwrap();
        assert_eq!(
            core.careers()
                .careers_board(&CareersBoardFilter::default(), "2026-11-23")
                .unwrap()
                .len(),
            1001
        );
    }

    #[test]
    fn capped_export_rows_copy_every_row() {
        let fake = Fake::default();
        {
            let mut s = fake.0.lock().unwrap();
            let profile = "aaaaaaaa-0000-4000-8000-000000000001";
            s.tables
                .entry("candidate_profiles".into())
                .or_default()
                .insert(
                    profile.into(),
                    json!({"id": profile, "user_id": USER, "name": "Ada"}),
                );
            let rows = s.tables.entry("candidate_applications".into()).or_default();
            for index in 0..501 {
                let id = format!("bbbbbbbb-0000-4000-8000-{index:012x}");
                rows.insert(
                    id.clone(),
                    json!({"id": id, "candidate_id": profile, "job_posting_id": "p0000", "status": "submitted"}),
                );
            }
        }
        let core = core(&fake);
        let out: Value = serde_json::from_str(&core.careers().careers_export().unwrap()).unwrap();
        assert_eq!(out["applications"].as_array().unwrap().len(), 501);
    }

    #[test]
    fn a_malformed_careers_collection_shape_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        seed_postings(&fake);
        let core = core(&fake);
        core.sync().unwrap();
        core.careers().careers_save_profile(me()).unwrap();
        let application = core
            .careers()
            .careers_apply("p1", None, "", "2026-11-23")
            .unwrap();
        core.sync().unwrap();
        assert!(
            core.careers()
                .careers_applications()
                .unwrap()
                .iter()
                .any(|row| row.id == application)
        );
        fake.0
            .lock()
            .unwrap()
            .object_reads
            .insert("candidate_applications".into());

        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("malformed collection shape did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert!(
            core.careers()
                .careers_applications()
                .unwrap()
                .iter()
                .any(|row| row.id == application)
        );
    }

    #[test]
    fn a_malformed_careers_paging_key_fails_closed() {
        let fake = Fake::default();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("public_job_postings".into())
            .or_default()
            .insert(
                "bad".into(),
                json!({"id": "bad+id", "title": "Malformed", "organization_name": "Maple",
                   "location": "Ottawa, ON", "type": "Full-time", "status": "active"}),
            );
        let core = core(&fake);
        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("malformed paging key did not fail closed")
        };
        assert_eq!(failure, "bad_response");
    }

    #[test]
    fn a_duplicated_careers_paging_key_fails_closed() {
        let fake = Fake::default();
        let mut rows = fake.0.lock().unwrap();
        let postings = rows.tables.entry("public_job_postings".into()).or_default();
        for key in ["a", "b"] {
            postings.insert(
                key.into(),
                json!({"id": "p0000", "title": format!("Duplicate {key}"), "organization_name": "Maple",
                       "location": "Ottawa, ON", "type": "Full-time", "status": "active"}),
            );
        }
        drop(rows);
        let core = core(&fake);
        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("duplicated paging key did not fail closed")
        };
        assert_eq!(failure, "bad_pagination");
    }

    #[test]
    fn a_candidate_applies_offline_and_the_sync_sends_it_once() {
        let fake = Fake::default();
        seed_postings(&fake);
        let core = core(&fake);
        // Before any profile: nothing to apply with.
        core.sync().unwrap();
        assert!(core.careers().careers_profile().unwrap().is_none());
        assert!(matches!(
            core.careers().careers_apply("p1", None, "", "2026-11-23"),
            Err(CoreError::InvalidCareers(c)) if c == "no_profile"
        ));
        let board = core
            .careers()
            .careers_board(&CareersBoardFilter::default(), "2026-11-23")
            .unwrap();
        assert_eq!(
            board.iter().map(|p| p.id.as_str()).collect::<Vec<_>>(),
            ["p1"]
        );
        assert_eq!(board[0].salary_min.as_deref(), Some("62000"));
        assert_eq!(
            core.careers()
                .careers_posting("head-baker-p1")
                .unwrap()
                .map(|p| p.id),
            Some("p1".into())
        );

        let profile = core.careers().careers_save_profile(me()).unwrap();
        // A closed posting and an unknown one refuse; the profile's
        // résumé goes when none is given.
        assert!(matches!(
            core.careers().careers_apply("p2", None, "", "2026-11-23"),
            Err(CoreError::InvalidCareers(c)) if c == "posting_closed"
        ));
        assert!(matches!(
            core.careers().careers_apply("nope", None, "", "2026-11-23"),
            Err(CoreError::InvalidCareers(c)) if c == "no_posting"
        ));
        let app = core
            .careers()
            .careers_apply("p1", Some("Dear Maple".into()), "", "2026-11-23")
            .unwrap();
        assert!(matches!(
            core.careers().careers_apply("p1", None, "", "2026-11-23"),
            Err(CoreError::InvalidCareers(c)) if c == "already_applied"
        ));
        assert!(matches!(
            core.careers()
                .careers_apply("head-baker-p1", None, "", "2026-11-23"),
            Err(CoreError::InvalidCareers(c)) if c == "already_applied"
        ));
        let mine = core.careers().careers_applications().unwrap();
        assert_eq!(mine[0].status, "submitted");
        assert!(mine[0].sync.pending && mine[0].may_withdraw);
        assert_eq!(mine[0].posting_title.as_deref(), Some("Head baker"));

        // The sync sends the profile, then the application, then reads back.
        assert_eq!(core.sync().unwrap().pushed, 2);
        {
            let s = fake.0.lock().unwrap();
            let row = &s.tables["candidate_applications"][&app];
            assert_eq!(row["candidate_id"], json!(profile));
            assert_eq!(row["submitted_resume"], json!("Ten years of sourdough."));
            assert!(row.get("_new").is_none());
            assert_eq!(
                s.tables["candidate_profiles"][&profile]["user_id"],
                json!(USER)
            );
            let asked = s
                .reads
                .iter()
                .rfind(|p| p.starts_with("/rest/v1/candidate_applications"))
                .unwrap();
            assert!(asked.contains(&format!("candidate_id=eq.{profile}")));
        }
        let mine = core.careers().careers_applications().unwrap();
        assert!(!mine[0].sync.pending);
        assert_eq!(mine[0].applied_at, "2026-11-23T15:00:00Z");
        // Nothing left to send.
        assert_eq!(core.sync().unwrap().pushed, 0);

        // Withdrawn: the status alone is patched, and it is then closed.
        core.careers().careers_withdraw(&app).unwrap();
        assert_eq!(core.sync().unwrap().pushed, 1);
        assert_eq!(
            fake.0.lock().unwrap().tables["candidate_applications"][&app]["status"],
            json!("withdrawn")
        );
        assert!(matches!(
            core.careers().careers_withdraw(&app),
            Err(CoreError::InvalidCareers(c)) if c == "application_closed"
        ));

        // Signing out wipes the candidate's copy.
        core.sign_out().unwrap();
        assert_eq!(core.db().careers_all(Kind::Profile).unwrap().len(), 0);
    }

    #[test]
    fn a_lost_row_sync_response_replays_the_same_admission() {
        let fake = Fake::default();
        let core = core(&fake);
        let profile = core.careers().careers_save_profile(me()).unwrap();
        fake.0.lock().unwrap().drop_row_sync_response = true;
        let first_outcome = core.sync();
        assert!(
            matches!(first_outcome, Err(CoreError::Offline)),
            "{first_outcome:?}"
        );
        let first_revision =
            fake.0.lock().unwrap().tables["candidate_profiles"][&profile]["sync_revision"]
                .as_i64()
                .unwrap();
        assert_eq!(fake.0.lock().unwrap().row_sync_writes, 1);

        assert_eq!(core.sync().unwrap().pushed, 1);
        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["candidate_profiles"][&profile]["sync_revision"].as_i64(),
            Some(first_revision)
        );
        assert_eq!(s.row_sync_writes, 1);
        drop(s);
        assert!(
            !core
                .careers()
                .careers_profile()
                .unwrap()
                .unwrap()
                .sync
                .pending
        );
    }

    #[test]
    fn an_admitted_revision_survives_a_newer_local_revision() {
        let store = Store::open_in_memory(&[7; 32]).unwrap();
        let id = Uuid::new_v4().to_string();
        store
            .careers_put(Kind::Profile, &id, &json!({"id": id, "headline": "first"}))
            .unwrap();
        store
            .careers_put(Kind::Profile, &id, &json!({"id": id, "headline": "second"}))
            .unwrap();
        let newer_operation =
            store.careers_get(Kind::Profile, &id).unwrap().unwrap()[OP_ID].clone();
        store
            .careers_sent(Kind::Profile, &id, 1, None, Some(7))
            .unwrap();
        let body = store.careers_get(Kind::Profile, &id).unwrap().unwrap();
        assert_eq!(body["sync_revision"], json!(7));
        assert_eq!(body[OP_ID], newer_operation);
    }

    #[test]
    fn a_stale_profile_write_conflicts_without_overwriting_the_server() {
        let fake = Fake::default();
        let core = core(&fake);
        let profile = core.careers().careers_save_profile(me()).unwrap();
        assert_eq!(core.sync().unwrap().pushed, 1);
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("candidate_profiles")
                .unwrap()
                .get_mut(&profile)
                .unwrap();
            row["headline"] = json!("Server newer headline");
            row["sync_revision"] = json!(row["sync_revision"].as_i64().unwrap() + 10);
        }
        let mut changed = core.careers().careers_profile().unwrap().unwrap();
        changed.headline = "Stale offline headline".into();
        core.careers().careers_save_profile(changed).unwrap();
        assert_eq!(core.sync().unwrap().pushed, 0);
        let local = core.careers().careers_profile().unwrap().unwrap();
        assert_eq!(local.sync.error.as_deref(), Some("sync_conflict"));
        assert!(!local.sync.pending);
        assert_eq!(
            fake.0.lock().unwrap().tables["candidate_profiles"][&profile]["headline"],
            json!("Server newer headline")
        );
    }

    fn conflicted_profile(core: &Core, fake: &Fake) -> String {
        let profile = core.careers().careers_save_profile(me()).unwrap();
        core.sync().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("candidate_profiles")
                .unwrap()
                .get_mut(&profile)
                .unwrap();
            row["headline"] = json!("Server newer headline");
            row["sync_revision"] = json!(row["sync_revision"].as_i64().unwrap() + 10);
        }
        let mut changed = core.careers().careers_profile().unwrap().unwrap();
        changed.headline = "Stale offline headline".into();
        core.careers().careers_save_profile(changed).unwrap();
        core.sync().unwrap();
        assert_eq!(
            core.careers()
                .careers_profile()
                .unwrap()
                .unwrap()
                .sync
                .error
                .as_deref(),
            Some("sync_conflict")
        );
        profile
    }

    #[test]
    fn a_conflicted_row_can_be_reapplied_over_the_read_server_revision() {
        let fake = Fake::default();
        let core = core(&fake);
        let profile = conflicted_profile(&core, &fake);

        let old_operation = core
            .db()
            .careers_get(Kind::Profile, &profile)
            .unwrap()
            .unwrap()[OP_ID]
            .as_str()
            .unwrap()
            .to_owned();
        core.careers()
            .careers_keep_local_row("profile", &profile)
            .unwrap();
        let row = core
            .db()
            .careers_get(Kind::Profile, &profile)
            .unwrap()
            .unwrap();
        assert_ne!(row[OP_ID].as_str().unwrap(), old_operation);
        assert!(row.get(SERVER_BODY).is_some());
        let local = core.careers().careers_profile().unwrap().unwrap();
        assert!(local.sync.pending);
        assert_eq!(local.sync.error, None);

        assert_eq!(core.sync().unwrap().pushed, 1);
        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["candidate_profiles"][&profile]["headline"],
            json!("Stale offline headline")
        );
        drop(s);
        let local = core.careers().careers_profile().unwrap().unwrap();
        assert!(!local.sync.pending);
        assert_eq!(local.sync.error, None);
        let row = core
            .db()
            .careers_get(Kind::Profile, &profile)
            .unwrap()
            .unwrap();
        assert!(row.get(OP_ID).is_none());
        assert!(row.get(SERVER_BODY).is_none());
    }

    #[test]
    fn a_conflicted_row_can_be_replaced_with_the_read_server_row() {
        let fake = Fake::default();
        let core = core(&fake);
        let profile = conflicted_profile(&core, &fake);

        core.careers()
            .careers_use_server_row("profile", &profile)
            .unwrap();
        let local = core.careers().careers_profile().unwrap().unwrap();
        assert_eq!(local.headline, "Server newer headline");
        assert!(!local.sync.pending);
        assert_eq!(local.sync.error, None);
        assert_eq!(core.sync().unwrap().pushed, 0);
        assert_eq!(
            fake.0.lock().unwrap().tables["candidate_profiles"][&profile]["headline"],
            json!("Server newer headline")
        );
    }

    #[test]
    fn accepting_a_server_delete_removes_the_conflicted_local_row() {
        let fake = Fake::default();
        let core = core(&fake);
        let profile = conflicted_profile(&core, &fake);
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("candidate_profiles")
            .unwrap()
            .remove(&profile);
        core.sync().unwrap();

        core.careers()
            .careers_use_server_row("profile", &profile)
            .unwrap();
        assert!(core.careers().careers_profile().unwrap().is_none());
        assert_eq!(core.sync().unwrap().pushed, 0);
    }

    #[test]
    fn a_conflict_shadow_never_leaves_in_an_export() {
        let fake = Fake::default();
        let core = core(&fake);
        conflicted_profile(&core, &fake);

        let out = core.careers().careers_export().unwrap();
        assert!(!out.contains(SERVER_BODY));
        assert!(!out.contains(OP_ID));
    }

    #[test]
    fn a_conflicted_agent_settings_singleton_resolves_without_naming_its_row_id() {
        use crate::careers_more::CareersAgentSettings;

        let fake = Fake::default();
        let core = core(&fake);
        core.careers()
            .careers_save_agent_settings(&CareersAgentSettings::default())
            .unwrap();
        core.sync().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("candidate_agent_settings")
                .unwrap()
                .get_mut(USER)
                .unwrap();
            row["min_match_score"] = json!(60);
            row["sync_revision"] = json!(row["sync_revision"].as_i64().unwrap() + 5);
        }
        core.careers()
            .careers_save_agent_settings(&CareersAgentSettings {
                min_match_score: 80,
                ..core.careers().careers_agent_settings().unwrap()
            })
            .unwrap();
        core.sync().unwrap();
        assert_eq!(
            core.careers()
                .careers_agent_settings()
                .unwrap()
                .sync
                .error
                .as_deref(),
            Some("sync_conflict")
        );

        core.careers()
            .careers_use_server_row("agent_settings", "")
            .unwrap();
        let settings = core.careers().careers_agent_settings().unwrap();
        assert_eq!(settings.min_match_score, 60);
        assert!(!settings.sync.pending);
        assert_eq!(settings.sync.error, None);
    }

    #[test]
    fn deleting_the_candidate_account_is_refused_for_the_last_owner_then_wipes_the_device() {
        let fake = Fake::default();
        let core = core(&fake);
        core.careers().careers_save_profile(me()).unwrap();
        fake.0.lock().unwrap().delete_account_refusal = Some("last_owner".into());
        assert!(matches!(
            core.careers().careers_delete_account(),
            Err(CoreError::InvalidCareers(c)) if c == "last_owner"
        ));
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("ada@example.ca")
        );
        assert_eq!(core.db().careers_all(Kind::Profile).unwrap().len(), 1);

        core.careers().careers_delete_account().unwrap();
        assert_eq!(core.signed_in_email().unwrap(), None);
        assert_eq!(core.db().careers_all(Kind::Profile).unwrap().len(), 0);
    }

    #[test]
    fn an_incomplete_candidate_erasure_wipes_the_device_without_claiming_success() {
        let fake = Fake::default();
        let core = core(&fake);
        core.careers().careers_save_profile(me()).unwrap();
        fake.0.lock().unwrap().delete_account_refusal = Some("delete_incomplete".into());
        assert!(matches!(
            core.careers().careers_delete_account(),
            Err(CoreError::Rejected(why)) if why == "delete_incomplete"
        ));
        assert_eq!(core.signed_in_email().unwrap(), None);
        assert_eq!(core.db().careers_all(Kind::Profile).unwrap().len(), 0);
    }

    #[test]
    fn a_refused_application_keeps_its_reason() {
        let fake = Fake::default();
        seed_postings(&fake);
        let core = core(&fake);
        core.sync().unwrap();
        core.careers().careers_save_profile(me()).unwrap();
        core.careers()
            .careers_apply("p1", None, "My own résumé", "2026-11-23")
            .unwrap();
        fake.0.lock().unwrap().refuse_insert = Some("42501".into());
        let report = core.sync().unwrap();
        assert_eq!(report.pushed, 1);
        let a = &core.careers().careers_applications().unwrap()[0];
        assert_eq!(a.sync.error.as_deref(), Some("42501"));
        assert_eq!(a.resume, "My own résumé");
    }

    #[test]
    fn claire_answers_from_the_server_and_a_crisis_never_leaves() {
        let fake = Fake::default();
        let core = core(&fake);
        // A crisis turn: the fixed reply, nothing sent.
        let r = core
            .careers()
            .careers_claire_send(None, "I want to kill myself", "en")
            .unwrap();
        assert_eq!(r.kind, "crisis");
        assert!(r.reply.contains("9‑8‑8"));
        assert_eq!(fake.0.lock().unwrap().calls.len(), 0);
        // An ordinary one: a new thread, then the turn, kept for offline.
        let r = core
            .careers()
            .careers_claire_send(None, "How do I stand out for a baker role?", "en")
            .unwrap();
        assert_eq!(r.reply, "Lead with the ovens you ran.");
        assert_eq!(r.suggests, ["Practise the answer"]);
        assert_eq!(r.sources[0].label, "Your profile");
        assert_eq!(r.sources[0].url, None);
        let thread = r.thread_id.unwrap();
        assert_eq!(
            core.careers()
                .careers_claire_messages(&thread)
                .unwrap()
                .len(),
            2
        );
        // The next turn reads the conversation for the crisis rule too.
        assert_eq!(
            core.careers()
                .careers_claire_send(Some(&thread), "I keep thinking about suicide", "en")
                .unwrap()
                .kind,
            "crisis"
        );
        // Reading the server's conversations again.
        core.careers().careers_claire_refresh().unwrap();
        let threads = core.careers().careers_claire_threads().unwrap();
        assert!(threads.iter().any(|t| t.id == "t9" && t.title == "Salary"));
        // A device model: the turn is built here, its answer kept here.
        core.careers().set_careers_claire_brain("device").unwrap();
        assert!(matches!(
            core.careers().careers_claire_send(None, "Hello", "en"),
            Err(CoreError::Rejected(c)) if c == "use_device"
        ));
        let turn = core
            .careers()
            .careers_claire_local_turn(None, "Hello", "fr")
            .unwrap();
        assert_eq!(turn.lines[0].role, "system");
        assert!(turn.lines[0].content.contains("Claire"));
        let kept = core
            .careers()
            .careers_claire_local_answer(None, "Hello", "<think>…</think>Bonjour.")
            .unwrap();
        assert_eq!(kept.reply, "Bonjour.");
        core.careers()
            .forget_careers_claire_thread(&kept.thread_id.unwrap())
            .unwrap();
    }

    #[test]
    fn the_agent_is_configured_here_and_runs_on_the_server() {
        let fake = Fake::default();
        let core = core(&fake);
        let a = crate::careers_more::CareersAgentSettings {
            enabled: true,
            boards: vec!["greenhouse:maple".into()],
            ..Default::default()
        };
        core.careers().careers_save_agent_settings(&a).unwrap();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("candidate_external_applications".into())
            .or_default()
            .insert(
                "6f1c1f9e-0000-4000-8000-0000000000aa".into(),
                json!({"id": "6f1c1f9e-0000-4000-8000-0000000000aa", "status": "needs_review",
                   "created_at": "2026-11-23T00:00:00Z",
                   "candidate_discovered_jobs": {"company": "Maple", "title": "Baker"}}),
            );
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            let row = &s.tables["candidate_agent_settings"][USER];
            assert_eq!(
                row["boards"],
                json!([{"ats": "greenhouse", "slug": "maple"}])
            );
            assert!(row.get("id").is_none(), "the table is keyed by user_id");
        }
        let settings = core.careers().careers_agent_settings().unwrap();
        assert!(settings.enabled && !settings.sync.pending);
        let pkg = core.careers().careers_agent_applications().unwrap();
        assert!(pkg[0].awaiting);
        assert_eq!(core.careers().careers_agent_scan().unwrap().prepared, 1);
        let id = pkg[0].id.clone();
        assert_eq!(
            core.careers().careers_agent_submit(&id).unwrap(),
            "manual_required"
        );
        assert!(matches!(
            core.careers().careers_agent_skip(&id),
            Err(CoreError::InvalidCareers(c)) if c == "application_closed"
        ));

        // A tool over the profile's résumé.
        assert!(matches!(
            core.careers().careers_tool("match-score", "Baker", "Bread", &[], "", "en"),
            Err(CoreError::InvalidCareers(c)) if c == "blank_resume"
        ));
        let t = core
            .careers()
            .careers_tool(
                "match-score",
                "Baker",
                "Bread",
                &["Sourdough".into()],
                "Ten years",
                "fr",
            )
            .unwrap();
        assert_eq!(t.score, Some(77));
        assert!(fake.0.lock().unwrap().calls.iter().any(|(name, body)| {
            name == "candidate-ai" && body["payload"]["language"] == json!("fr")
        }));
    }

    #[test]
    fn the_candidate_leaves_with_their_data_and_can_delete_it() {
        let fake = Fake::default();
        seed_postings(&fake);
        let core = core(&fake);
        core.sync().unwrap();
        let profile = core.careers().careers_save_profile(me()).unwrap();
        core.careers()
            .careers_apply("p1", None, "", "2026-11-23")
            .unwrap();
        core.sync().unwrap();
        let out: Value = serde_json::from_str(&core.careers().careers_export().unwrap()).unwrap();
        assert_eq!(out["profile"]["id"], json!(profile));
        assert_eq!(out["applications"].as_array().unwrap().len(), 1);
        assert!(!out.to_string().contains("_new"));
        core.careers().careers_delete_profile().unwrap();
        assert!(core.careers().careers_profile().unwrap().is_none());
        assert_eq!(core.careers().careers_applications().unwrap().len(), 0);
        let s = fake.0.lock().unwrap();
        assert_eq!(s.tables["candidate_profiles"].len(), 0);
        assert_eq!(s.tables["candidate_applications"].len(), 0);
    }

    #[test]
    fn a_salary_stays_decimal_text() {
        assert_eq!(decimal_text(&json!("65000.50")).as_deref(), Some("65000.5"));
        assert_eq!(decimal_text(&json!(72000)).as_deref(), Some("72000"));
        assert_eq!(decimal_text(&Value::Null), None);
    }

    #[test]
    #[cfg(feature = "agent")]
    fn auto_submit_runs_only_on_consent_within_its_limit_and_is_withdrawn() {
        use crate::careers_more::{
            AUTO_SUBMIT_CONSENT_VERSION, CAREERS_AUTO_SUBMIT_CONSENTED,
            CAREERS_AUTO_SUBMIT_WITHDRAWN, CareersAgentSettings,
        };
        let fake = Fake::default();
        let core = core(&fake);
        let refused = |r: Result<()>| match r {
            Err(CoreError::InvalidCareers(c)) => c,
            other => panic!("{other:?}"),
        };
        // Not without consent.
        assert_eq!(
            refused(
                core.careers()
                    .careers_save_agent_settings(&CareersAgentSettings {
                        autonomy: "auto_submit".into(),
                        ..Default::default()
                    })
            ),
            "consent_needed"
        );
        // Only to the words the app shows.
        assert_eq!(
            refused(core.careers().careers_consent_auto_submit("2020-01-01", 5)),
            "bad_consent"
        );
        core.careers()
            .careers_consent_auto_submit(AUTO_SUBMIT_CONSENT_VERSION, 5)
            .unwrap();
        let s = core.careers().careers_agent_settings().unwrap();
        assert_eq!((s.autonomy.as_str(), s.daily_apply_cap), ("auto_submit", 5));
        assert_eq!(s.auto_submit_consented_cap, Some(5));
        assert!(s.auto_submit_consented_at.is_some());
        core.sync().unwrap();
        {
            let st = fake.0.lock().unwrap();
            let row = &st.tables["candidate_agent_settings"][USER];
            assert_eq!(row["autonomy"], json!("auto_submit"));
            assert_eq!(
                row["auto_submit_consent_version"],
                json!(AUTO_SUBMIT_CONSENT_VERSION)
            );
            assert_eq!(row["auto_submit_consented_cap"], json!(5));
        }
        // Raising the limit asks again; lowering it doesn't.
        let more = CareersAgentSettings {
            daily_apply_cap: 10,
            ..core.careers().careers_agent_settings().unwrap()
        };
        assert_eq!(
            refused(core.careers().careers_save_agent_settings(&more)),
            "consent_needed"
        );
        core.careers()
            .careers_save_agent_settings(&CareersAgentSettings {
                daily_apply_cap: 3,
                ..more
            })
            .unwrap();
        assert_eq!(
            core.careers()
                .careers_agent_settings()
                .unwrap()
                .auto_submit_consented_cap,
            Some(5)
        );
        // Withdrawn: back to review, the consent gone, here and there.
        core.careers().careers_withdraw_auto_submit().unwrap();
        core.sync().unwrap();
        let s = core.careers().careers_agent_settings().unwrap();
        assert_eq!(s.autonomy, "review");
        assert_eq!(s.auto_submit_consented_at, None);
        assert_eq!(
            fake.0.lock().unwrap().tables["candidate_agent_settings"][USER]["auto_submit_consented_at"],
            Value::Null
        );
        let log: Vec<(String, Vec<String>)> = core
            .agent_log(10)
            .unwrap()
            .into_iter()
            .map(|p| (p.action, p.args))
            .collect();
        assert!(log.contains(&(CAREERS_AUTO_SUBMIT_CONSENTED.into(), vec!["5".into()])));
        assert!(log.iter().any(|(a, _)| a == CAREERS_AUTO_SUBMIT_WITHDRAWN));
    }

    #[test]
    fn an_uncertain_external_package_is_durable_and_closable() {
        let fake = Fake::default();
        let core = core(&fake);
        // An uncertain external outcome is not sendable again, but the
        // candidate can close the package rather than live with `queued`.
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("candidate_external_applications".into())
            .or_default()
            .insert(
                "6f1c1f9e-0000-4000-8000-0000000000bb".into(),
                json!({"id": "6f1c1f9e-0000-4000-8000-0000000000bb", "status": "needs_review", "sync_revision": 1,
                   "created_at": "2026-11-23T00:00:00Z",
                   "candidate_discovered_jobs": {"company": "Maple", "title": "Pastry cook"}}),
            );
        core.sync().unwrap();
        let waiting_uncertain = core
            .careers()
            .careers_agent_applications()
            .unwrap()
            .into_iter()
            .find(|p| p.id == "6f1c1f9e-0000-4000-8000-0000000000bb")
            .unwrap();
        assert_eq!(
            core.careers()
                .careers_agent_submit(&waiting_uncertain.id)
                .unwrap(),
            "unconfirmed"
        );
        core.sync().unwrap();
        let uncertain = core
            .careers()
            .careers_agent_applications()
            .unwrap()
            .into_iter()
            .find(|p| p.status == "unconfirmed")
            .unwrap();
        assert!(!uncertain.awaiting);
        core.careers().careers_agent_skip(&uncertain.id).unwrap();
        core.sync().unwrap();
        assert_eq!(
            fake.0.lock().unwrap().tables["candidate_external_applications"][&uncertain.id]["status"],
            json!("closed")
        );
    }

    #[test]
    #[cfg(feature = "agent")]
    fn a_package_waiting_is_a_suggestion_sent_or_skipped_by_the_candidate() {
        use crate::careers_more::CAREERS_SEND_PACKAGE;
        let fake = Fake::default();
        let core = core(&fake);
        for (id, title) in [
            ("6f1c1f9e-0000-4000-8000-0000000000aa", "Baker"),
            ("6f1c1f9e-0000-4000-8000-0000000000bb", "Pastry chef"),
        ] {
            fake.0
                .lock()
                .unwrap()
                .tables
                .entry("candidate_external_applications".into())
                .or_default()
                .insert(
                    id.into(),
                    json!({"id": id, "status": "needs_review", "match_score": 81,
                           "created_at": "2026-11-23T00:00:00Z",
                           "candidate_discovered_jobs": {"company": "Maple", "title": title}}),
                );
        }
        core.sync().unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 2);
        // `send` never runs alone.
        assert!(core.agent_set_act("send", true).is_err());
        let ps = core.agent_proposals().unwrap();
        assert!(
            ps.iter()
                .all(|p| p.kind == "send" && p.action == CAREERS_SEND_PACKAGE)
        );
        let baker = ps.iter().find(|p| p.args[0] == "Baker").unwrap();
        assert_eq!(baker.args, ["Baker", "Maple", "81"]);
        assert_eq!(core.agent_approve(&baker.id).unwrap().state, "done");
        let chef = ps.iter().find(|p| p.args[0] == "Pastry chef").unwrap();
        core.agent_decline(&chef.id).unwrap();
        let pkg = core.careers().careers_agent_applications().unwrap();
        let status = |t: &str| pkg.iter().find(|a| a.title == t).unwrap().status.clone();
        assert_eq!(status("Baker"), "manual_required");
        assert_eq!(status("Pastry chef"), "skipped");
    }
}

//! Ops's governance module (ADR-0023; `MODULES.md`, Governance): each
//! entity's corporate record (the minute book, its decisions, officers,
//! shareholders and filings), on `ops.rs`'s outbox.
//!
//! - A record is `draft → final → archived`; a final record never returns
//!   to draft. A record minutes what was decided; it never certifies.
//! - An officer's resignation is not before the appointment.
//! - A filing is `upcoming`, `due` or `overdue` until a member records it
//!   `filed`, with the day (a member's record, not a certification); filed
//!   is final.

use serde::{Deserialize, Serialize};
use serde_json::json;

#[cfg(test)]
use crate::api::Core;
use crate::error::Result;
use crate::ops::{
    Kind, OpsCoreRef, OpsSyncState, day, day_opt, day_text, invalid, one_of_or, optional_id,
    percent, required, shares, text, today,
};

/// A minute-book record (`gov_records`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsGovRecord {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity.
    pub entity_id: String,
    /// `minutes`, `resolution`, `register`, `filing`.
    pub kind: String,
    /// Its title.
    pub title: String,
    /// Its day (today when blank).
    pub record_date: Option<String>,
    /// The document that holds it.
    pub document_id: Option<String>,
    /// `draft`, `final`, `archived`.
    pub status: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A governance decision (`gov_decisions`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsGovDecision {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity.
    pub entity_id: String,
    /// What was decided.
    pub title: String,
    /// The day (today when blank).
    pub decided_at: Option<String>,
    /// The resolution in English.
    pub resolution_en: String,
    /// The resolution in French.
    pub resolution_fr: String,
    /// The record that minutes it.
    pub record_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A director or officer (`gov_officers`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsOfficer {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity.
    pub entity_id: String,
    /// The person or company (a party).
    pub party_id: String,
    /// `director` or `officer`.
    pub role: String,
    /// Their title.
    pub title: String,
    /// Appointed on.
    pub appointed_at: Option<String>,
    /// Resigned on.
    pub resigned_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A shareholding (`gov_shareholders`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsShareholder {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity.
    pub entity_id: String,
    /// The holder (a party).
    pub party_id: String,
    /// The class (`common` when blank).
    pub share_class: String,
    /// How many shares, exact (four places at most).
    pub share_count: String,
    /// The share of the entity (0 to 100).
    pub ownership_pct: Option<String>,
    /// As of (today when blank).
    pub as_of: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A filing (`gov_filings`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsFiling {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity.
    pub entity_id: String,
    /// What it is (an annual return, a T2…).
    pub kind: String,
    /// Where it is filed.
    pub jurisdiction: String,
    /// When it is due (`YYYY-MM-DD`).
    pub due_at: String,
    /// When a member recorded it filed.
    pub filed_at: Option<String>,
    /// `upcoming`, `due`, `filed`, `overdue`, as stored: the server's sweep
    /// moves it by date; a member records `filed` or takes it back.
    pub status: String,
    /// What to show, derived on read as of today (never stored): `filed`
    /// once recorded; else `overdue` past its day, `due` within
    /// [`FILING_DUE_DAYS`] days, `upcoming` beyond.
    #[serde(skip)]
    pub display_status: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A filing is `due` from this many days before its day (as Home's
/// horizon), `overdue` after it.
pub const FILING_DUE_DAYS: i64 = 30;

/// A filing's status to show on `today`, from its record and its day.
fn filing_display(f: &OpsFiling, today: time::Date) -> String {
    if f.status == "filed" {
        return "filed".into();
    }
    match day(Some(&f.due_at)).ok().flatten() {
        Some(d) if d < today => "overdue",
        Some(d) if d <= today + time::Duration::days(FILING_DUE_DAYS) => "due",
        _ => "upcoming",
    }
    .into()
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // transitional Core implementations
impl OpsCoreRef<'_> {
    fn ops_document_ref(&self, id: Option<&str>) -> Result<serde_json::Value> {
        if self.ops_reaches(Kind::Document)? {
            self.ops_ref(Kind::Document, id)
        } else {
            optional_id(id)
        }
    }

    /// The minute book, latest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_gov_records(&self) -> Result<Vec<OpsGovRecord>> {
        let mut out = self.ops_list(Kind::GovRecord, |r: &mut OpsGovRecord, s| r.sync = s)?;
        out.sort_by(|a, b| b.record_date.cmp(&a.record_date));
        Ok(out)
    }

    /// Saves a minute-book record (offline, queued): `draft → final →
    /// archived`; a final one never returns to draft.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `bad_kind`, `blank_title`,
    /// `too_long`, `bad_status`, `bad_date`, `not_found`).
    pub(crate) fn ops_save_gov_record(&self, r: &OpsGovRecord) -> Result<String> {
        self.ops_writes(Kind::GovRecord)?;
        let status = one_of_or(
            &r.status,
            "draft",
            &["draft", "final", "archived"],
            "bad_status",
        )?;
        if !r.id.trim().is_empty() {
            let before: OpsGovRecord = self.ops_get(Kind::GovRecord, &r.id)?;
            let moves = before.status == status
                || matches!(
                    (before.status.as_str(), status.as_str()),
                    ("draft", "final" | "archived") | ("final", "archived")
                );
            if !moves {
                return Err(invalid("bad_status"));
            }
        }
        self.ops_save(
            Kind::GovRecord,
            &r.id,
            json!({
                "entity_id": self.ops_ref_required(Kind::Entity, &r.entity_id, "no_entity")?,
                "kind": one_of_or(&r.kind, "", &["minutes", "resolution", "register", "filing"], "bad_kind")?,
                "title": required(&r.title, 300, "blank_title")?,
                "record_date": day_opt(r.record_date.as_deref())?.unwrap_or_else(|| day_text(today())),
                "document_id": self.ops_document_ref(r.document_id.as_deref())?,
                "status": status,
            }),
        )
    }

    /// The governance decisions, latest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_gov_decisions(&self) -> Result<Vec<OpsGovDecision>> {
        let mut out = self.ops_list(Kind::GovDecision, |d: &mut OpsGovDecision, s| d.sync = s)?;
        out.sort_by(|a, b| b.decided_at.cmp(&a.decided_at));
        Ok(out)
    }

    /// Saves a governance decision (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `blank_title`, `too_long`,
    /// `bad_date`, `not_found`).
    pub(crate) fn ops_save_gov_decision(&self, d: &OpsGovDecision) -> Result<String> {
        self.ops_writes(Kind::GovDecision)?;
        self.ops_save(
            Kind::GovDecision,
            &d.id,
            json!({
                "entity_id": self.ops_ref_required(Kind::Entity, &d.entity_id, "no_entity")?,
                "title": required(&d.title, 300, "blank_title")?,
                "decided_at": day_opt(d.decided_at.as_deref())?.unwrap_or_else(|| day_text(today())),
                "resolution_en": text(&d.resolution_en, 50000)?,
                "resolution_fr": text(&d.resolution_fr, 50000)?,
                "record_id": self.ops_ref(Kind::GovRecord, d.record_id.as_deref())?,
            }),
        )
    }

    /// The directors and officers (offline): serving ones first.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_officers(&self) -> Result<Vec<OpsOfficer>> {
        let mut out = self.ops_list(Kind::Officer, |o: &mut OpsOfficer, s| o.sync = s)?;
        out.sort_by(|a, b| {
            a.resigned_at
                .is_some()
                .cmp(&b.resigned_at.is_some())
                .then_with(|| a.appointed_at.cmp(&b.appointed_at))
        });
        Ok(out)
    }

    /// Saves a director or officer (offline, queued); a resignation is not
    /// before the appointment.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `no_party`, `bad_role`,
    /// `too_long`, `bad_date`, `ends_before_start`, `not_found`).
    pub(crate) fn ops_save_officer(&self, o: &OpsOfficer) -> Result<String> {
        self.ops_writes(Kind::Officer)?;
        let appointed = day(o.appointed_at.as_deref())?;
        let resigned = day(o.resigned_at.as_deref())?;
        if let (Some(a), Some(r)) = (appointed, resigned)
            && r < a
        {
            return Err(invalid("ends_before_start"));
        }
        self.ops_save(
            Kind::Officer,
            &o.id,
            json!({
                "entity_id": self.ops_ref_required(Kind::Entity, &o.entity_id, "no_entity")?,
                "party_id": self.ops_ref_required(Kind::Party, &o.party_id, "no_party")?,
                "role": one_of_or(&o.role, "", &["director", "officer"], "bad_role")?,
                "title": text(&o.title, 200)?,
                "appointed_at": appointed.map(day_text), "resigned_at": resigned.map(day_text),
            }),
        )
    }

    /// The shareholders, largest holding first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_shareholders(&self) -> Result<Vec<OpsShareholder>> {
        let mut out = self.ops_list(Kind::Shareholder, |h: &mut OpsShareholder, s| h.sync = s)?;
        out.sort_by(|a, b| {
            crate::ops::decimal(Some(&b.share_count))
                .cmp(&crate::ops::decimal(Some(&a.share_count)))
        });
        Ok(out)
    }

    /// Saves a shareholding (offline, queued); the count is exact.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `no_party`, `too_long`,
    /// `bad_number`, `bad_percent`, `bad_date`, `not_found`).
    pub(crate) fn ops_save_shareholder(&self, h: &OpsShareholder) -> Result<String> {
        self.ops_writes(Kind::Shareholder)?;
        let class = text(&h.share_class, 100)?;
        self.ops_save(
            Kind::Shareholder,
            &h.id,
            json!({
                "entity_id": self.ops_ref_required(Kind::Entity, &h.entity_id, "no_entity")?,
                "party_id": self.ops_ref_required(Kind::Party, &h.party_id, "no_party")?,
                "share_class": if class.is_empty() { "common".to_owned() } else { class },
                "share_count": shares(&h.share_count)?,
                "ownership_pct": percent(h.ownership_pct.as_deref())?,
                "as_of": day_opt(h.as_of.as_deref())?.unwrap_or_else(|| day_text(today())),
            }),
        )
    }

    /// The filings, by due day (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_filings(&self) -> Result<Vec<OpsFiling>> {
        let today = today();
        let mut out = self.ops_list(Kind::Filing, |f: &mut OpsFiling, s| f.sync = s)?;
        for f in &mut out {
            f.display_status = filing_display(f, today);
        }
        out.sort_by(|a, b| a.due_at.cmp(&b.due_at));
        Ok(out)
    }

    /// Saves a filing (offline, queued). A new one is `upcoming` (blank) or
    /// `filed` (on `filed_at`, today when blank); a held one keeps its
    /// status, which only the sweep moves by date
    /// ([`Core::ops_mark_filing_filed`] records it filed,
    /// [`Core::ops_unfile_filing`] takes that back); a filed one is edited
    /// only once taken back.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `bad_kind`, `too_long`,
    /// `bad_date`, `filing_status_by_sweep`, `already_filed`, `not_found`).
    pub(crate) fn ops_save_filing(&self, f: &OpsFiling) -> Result<String> {
        self.ops_writes(Kind::Filing)?;
        let asked = f.status.trim();
        let (status, filed_at) = if f.id.trim().is_empty() {
            match asked {
                "" | "upcoming" => ("upcoming".to_owned(), None),
                "filed" => (
                    "filed".to_owned(),
                    Some(day_opt(f.filed_at.as_deref())?.unwrap_or_else(|| day_text(today()))),
                ),
                _ => return Err(invalid("filing_status_by_sweep")),
            }
        } else {
            let before: OpsFiling = self.ops_get(Kind::Filing, &f.id)?;
            if before.status == "filed" {
                return Err(invalid("already_filed"));
            }
            if !asked.is_empty() && asked != before.status {
                return Err(invalid("filing_status_by_sweep"));
            }
            (before.status, None)
        };
        let due = day(Some(&f.due_at))?.ok_or_else(|| invalid("bad_date"))?;
        self.ops_save(
            Kind::Filing,
            &f.id,
            json!({
                "entity_id": self.ops_ref_required(Kind::Entity, &f.entity_id, "no_entity")?,
                "kind": required(&f.kind, 100, "bad_kind")?,
                "jurisdiction": text(&f.jurisdiction, 100)?,
                "due_at": day_text(due), "status": status, "filed_at": filed_at,
            }),
        )
    }

    /// Takes back a filing's filed mark (offline, queued): `upcoming` again,
    /// its filed day cleared; the sweep re-dates it on its next pass.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_status` when it isn't filed,
    /// `not_found`).
    pub(crate) fn ops_unfile_filing(&self, id: &str) -> Result<()> {
        self.ops_writes(Kind::Filing)?;
        let f: OpsFiling = self.ops_get(Kind::Filing, id)?;
        if f.status != "filed" {
            return Err(invalid("bad_status"));
        }
        self.ops_save(
            Kind::Filing,
            &f.id,
            json!({ "status": "upcoming", "filed_at": null }),
        )
        .map(|_| ())
    }

    /// Records a filing filed, on `on` (today when blank): a member's
    /// record that it was filed, not a certification. Final.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `already_filed`, `bad_date`,
    /// `not_found`).
    pub(crate) fn ops_mark_filing_filed(&self, id: &str, on: Option<&str>) -> Result<()> {
        self.ops_writes(Kind::Filing)?;
        let f: OpsFiling = self.ops_get(Kind::Filing, id)?;
        if f.status == "filed" {
            return Err(invalid("already_filed"));
        }
        let on = day_opt(on)?.unwrap_or_else(|| day_text(today()));
        self.ops_save(
            Kind::Filing,
            &f.id,
            json!({ "status": "filed", "filed_at": on }),
        )
        .map(|_| ())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ops::testkit::*;
    use crate::ops_finance::{OpsEntity, OpsParty};

    fn entity_and_party(core: &Core) -> (String, String) {
        let e = core
            .ops()
            .ops_save_entity(&OpsEntity {
                legal_name: "Maple Inc.".into(),
                ..Default::default()
            })
            .unwrap();
        let p = core
            .ops()
            .ops_save_party(&OpsParty {
                name: "Ada Lovelace".into(),
                party_type: "contact".into(),
                ..Default::default()
            })
            .unwrap();
        (e, p)
    }

    #[test]
    fn the_minute_book_moves_forward_and_officers_resign_after_appointment() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let (e, p) = entity_and_party(&core);
        assert_eq!(
            refused(core.ops().ops_save_gov_record(&OpsGovRecord {
                entity_id: e.clone(),
                title: "AGM".into(),
                ..Default::default()
            })),
            "bad_kind"
        );
        let r = core
            .ops()
            .ops_save_gov_record(&OpsGovRecord {
                entity_id: e.clone(),
                kind: "minutes".into(),
                title: "AGM 2026".into(),
                status: "final".into(),
                ..Default::default()
            })
            .unwrap();
        let mut rec = core.ops().ops_gov_records().unwrap().remove(0);
        assert!(rec.record_date.is_some());
        rec.status = "draft".into();
        assert_eq!(refused(core.ops().ops_save_gov_record(&rec)), "bad_status");
        core.ops()
            .ops_save_gov_decision(&OpsGovDecision {
                entity_id: e.clone(),
                title: "Elect the board".into(),
                resolution_en: "Resolved, that…".into(),
                resolution_fr: "Il est résolu que…".into(),
                record_id: Some(r.clone()),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            core.ops().ops_gov_decisions().unwrap()[0]
                .record_id
                .as_deref(),
            Some(r.as_str())
        );
        let officer = |appointed: &str, resigned: Option<&str>| OpsOfficer {
            entity_id: e.clone(),
            party_id: p.clone(),
            role: "director".into(),
            appointed_at: Some(appointed.into()),
            resigned_at: resigned.map(str::to_owned),
            ..Default::default()
        };
        assert_eq!(
            refused(
                core.ops()
                    .ops_save_officer(&officer("2026-05-01", Some("2026-04-30")))
            ),
            "ends_before_start"
        );
        assert_eq!(
            refused(core.ops().ops_save_officer(&OpsOfficer {
                role: "king".into(),
                ..officer("2026-05-01", None)
            })),
            "bad_role"
        );
        core.ops()
            .ops_save_officer(&officer("2026-05-01", None))
            .unwrap();
        core.ops()
            .ops_save_shareholder(&OpsShareholder {
                entity_id: e.clone(),
                party_id: p.clone(),
                share_count: "1 000,5".into(),
                ownership_pct: Some("12.5".into()),
                ..Default::default()
            })
            .unwrap();
        let h = core.ops().ops_shareholders().unwrap().remove(0);
        assert_eq!(
            (h.share_class.as_str(), h.share_count.as_str()),
            ("common", "1000.5000")
        );
        assert_eq!(h.ownership_pct.as_deref(), Some("12.50"));
        assert_eq!(
            refused(core.ops().ops_save_shareholder(&OpsShareholder {
                share_count: "-1".into(),
                ..h.clone()
            })),
            "bad_number"
        );
    }

    #[test]
    #[allow(clippy::too_many_lines)]
    fn a_filing_is_filed_by_a_members_record_and_shows_its_date() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let (e, _) = entity_and_party(&core);
        let on = |days: i64| day_text(today() + time::Duration::days(days));
        let filing = |kind: &str, due: &str| OpsFiling {
            entity_id: e.clone(),
            kind: kind.into(),
            jurisdiction: "CA-ON".into(),
            due_at: due.into(),
            ..Default::default()
        };
        assert_eq!(
            refused(core.ops().ops_save_filing(&filing("Annual return", ""))),
            "bad_date"
        );
        // A member files a new one upcoming or filed; the sweep moves the rest.
        for status in ["due", "overdue"] {
            assert_eq!(
                refused(core.ops().ops_save_filing(&OpsFiling {
                    status: status.into(),
                    ..filing("T2", &on(200))
                })),
                "filing_status_by_sweep"
            );
        }
        let soon = core
            .ops()
            .ops_save_filing(&filing("Annual return", &on(8)))
            .unwrap();
        let later = core.ops().ops_save_filing(&filing("T2", &on(200))).unwrap();
        let late = core
            .ops()
            .ops_save_filing(&filing("HST", &on(-23)))
            .unwrap();
        let filed = core
            .ops()
            .ops_save_filing(&OpsFiling {
                status: "filed".into(),
                ..filing("Payroll", &on(-40))
            })
            .unwrap();
        let by_id = |id: &str| {
            core.ops()
                .ops_filings()
                .unwrap()
                .into_iter()
                .find(|f| f.id == id)
                .unwrap()
        };
        // What shows is derived from the day, as of today; what is stored
        // stays until the sweep or a member's record moves it.
        for (id, shows) in [
            (&soon, "due"),
            (&later, "upcoming"),
            (&late, "overdue"),
            (&filed, "filed"),
        ] {
            assert_eq!(by_id(id).display_status, shows, "{id}");
        }
        assert_eq!(by_id(&late).status, "upcoming");
        assert_eq!(by_id(&filed).filed_at, Some(on(0)));
        // A held one keeps its status: a save never moves it.
        let mut f = by_id(&late);
        f.status = "overdue".into();
        assert_eq!(
            refused(core.ops().ops_save_filing(&f)),
            "filing_status_by_sweep"
        );
        f.status = String::new();
        f.jurisdiction = "CA".into();
        core.ops().ops_save_filing(&f).unwrap();
        assert_eq!(
            (
                by_id(&late).status.as_str(),
                by_id(&late).jurisdiction.as_str()
            ),
            ("upcoming", "CA")
        );
        let home = core.ops().ops_home("").unwrap();
        let due: Vec<_> = home.upcoming_filings.iter().map(|f| f.id.clone()).collect();
        assert_eq!(due, vec![late.clone(), soon.clone()]);
        core.ops()
            .ops_mark_filing_filed(&late, Some(&on(-1)))
            .unwrap();
        let f = by_id(&late);
        assert_eq!(
            (
                f.status.as_str(),
                f.display_status.as_str(),
                f.filed_at.clone()
            ),
            ("filed", "filed", Some(on(-1)))
        );
        assert_eq!(
            refused(core.ops().ops_mark_filing_filed(&late, None)),
            "already_filed"
        );
        assert_eq!(refused(core.ops().ops_save_filing(&f)), "already_filed");
        let home = core.ops().ops_home("").unwrap();
        assert_eq!(home.upcoming_filings.len(), 1);
        // Taken back, it is upcoming again until the sweep re-dates it.
        core.sync().unwrap();
        core.ops().ops_unfile_filing(&late).unwrap();
        let f = by_id(&late);
        assert_eq!(
            (f.status.as_str(), f.display_status.as_str(), f.filed_at),
            ("upcoming", "overdue", None)
        );
        assert_eq!(refused(core.ops().ops_unfile_filing(&late)), "bad_status");
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(s.tables["gov_filings"][&late]["status"], json!("upcoming"));
        assert!(s.tables["gov_filings"][&late]["filed_at"].is_null());
    }

    #[test]
    fn home_counts_the_members_own_work_from_stored_rows() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let me = core.ops().ops_my_member_id().unwrap();
        let other = fake.0.lock().unwrap().add_member(&org, OTHER, "member");
        core.ops().ops_door().unwrap();
        let task = |title: &str, due: &str, who: Option<String>| crate::ops_work::OpsTask {
            title: title.into(),
            due_at: Some(due.into()),
            assignee_member_id: who,
            ..Default::default()
        };
        // In Toronto, 9:00 on the 23rd: due later today, due earlier today
        // (still today), due yesterday (late), someone else's, a done one.
        core.ops()
            .ops_save_task(&task("Call Birch", "2026-11-23T20:00:00Z", me.clone()))
            .unwrap();
        core.ops()
            .ops_save_task(&task("Morning check", "2026-11-23T13:00:00Z", me.clone()))
            .unwrap();
        core.ops()
            .ops_save_task(&task("Send invoice", "2026-11-22T15:00:00Z", me.clone()))
            .unwrap();
        core.ops()
            .ops_save_task(&task("Not mine", "2026-11-22T15:00:00Z", Some(other)))
            .unwrap();
        let done = core
            .ops()
            .ops_save_task(&task("Done already", "2026-11-20", me.clone()))
            .unwrap();
        core.ops().ops_set_task_status(&done, "done").unwrap();
        let birch = core
            .ops()
            .ops_save_company(&crate::ops_relationships::OpsCompany {
                name: "Birch".into(),
                ..Default::default()
            })
            .unwrap();
        for (title, stage) in [("Open", "lead"), ("Won", "won")] {
            core.ops()
                .ops_save_opportunity(&crate::ops_relationships::OpsOpportunity {
                    company_id: birch.clone(),
                    title: title.into(),
                    stage: stage.into(),
                    ..Default::default()
                })
                .unwrap();
        }
        core.ops()
            .ops_save_document(&crate::ops_records::OpsDocument {
                title: "Lease".into(),
                ..Default::default()
            })
            .unwrap();
        let home = core.ops().ops_home("2026-11-23T09:00:00-05:00").unwrap();
        let titles =
            |v: &[crate::ops_work::OpsTask]| v.iter().map(|t| t.title.clone()).collect::<Vec<_>>();
        assert_eq!(
            titles(&home.tasks_due_today),
            vec!["Morning check", "Call Birch"]
        );
        assert_eq!(titles(&home.tasks_overdue), vec!["Send invoice"]);
        assert_eq!(home.open_opportunities.len(), 1);
        assert_eq!(home.recent_records[0].title, "Lease");
        assert_eq!(refused(core.ops().ops_home("tomorrow")), "bad_date");
    }
}

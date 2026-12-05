//! Ops's relationships module (ADR-0023; `MODULES.md`, Relationships):
//! companies, contacts, opportunities, activities, and correspondence
//! drafted and logged, on `ops.rs`'s outbox.
//!
//! - A contact's dedupe key is a normalized identity: the lower-cased
//!   email, else the name (case, accents and spacing folded) with its
//!   company; one unmerged contact per key. A merge points one contact at
//!   another and relinks its activities; it deletes no history.
//! - An opportunity runs `lead → qualified → proposal → won | lost`; won
//!   and lost never change again (`terminal_stage`; re-entry is a new
//!   opportunity), carry `closed_at`, and only a lost one has a reason.
//! - A comms draft is `draft ⇄ approved`, or `dismissed`; it is
//!   `sent_recorded` only by a member's mark that it went out, never by
//!   sending: the draft is handed to the person's own mail (`mailto:`).
//!   Recorded and dismissed drafts are final.

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use unicode_normalization::UnicodeNormalization;
use unicode_normalization::char::is_combining_mark;

#[cfg(test)]
use crate::api::Core;
use crate::api::now_rfc3339;
use crate::error::Result;
use crate::ops::{
    Kind, OpsCoreRef, OpsSign, OpsSyncState, day_opt, encode_mailto, instant, invalid, money_opt,
    one_of_or, ops_currency, optional_id, plausible_email, required, text,
};

const COMPANY_KINDS: [&str; 4] = ["prospect", "customer", "partner", "vendor"];
const STAGES: [&str; 5] = ["lead", "qualified", "proposal", "won", "lost"];
const ACTIVITY_KINDS: [&str; 4] = ["note", "call", "meeting", "email"];
const CHANNELS: [&str; 5] = ["email", "letter", "message", "call", "other"];

/// A company (`crm_companies`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsCompany {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// Its web domain.
    pub domain: String,
    /// `prospect`, `customer`, `partner`, `vendor`.
    pub kind: String,
    /// Notes in English.
    pub notes_en: String,
    /// Notes in French.
    pub notes_fr: String,
    /// When it was made (RFC 3339).
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A contact (`crm_contacts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsContact {
    /// Its id (empty for a new one).
    pub id: String,
    /// Their company.
    pub company_id: Option<String>,
    /// Their name.
    pub name: String,
    /// Their email.
    pub email: String,
    /// Their phone.
    pub phone: String,
    /// Their title.
    pub title: String,
    /// Their identity, made by the core (never typed).
    pub dedupe_key: String,
    /// The contact this one was merged into, if it was.
    pub merged_into_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// An opportunity (`crm_opportunities`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsOpportunity {
    /// Its id (empty for a new one).
    pub id: String,
    /// The company it is pursued with (required).
    pub company_id: String,
    /// What it is.
    pub title: String,
    /// `lead`, `qualified`, `proposal`, `won`, `lost`.
    pub stage: String,
    /// Its value, an exact decimal (`25000.00`), if known.
    pub value: Option<String>,
    /// The value's currency (ISO 4217).
    pub currency: String,
    /// When it is expected to close (`YYYY-MM-DD`).
    pub expected_close: Option<String>,
    /// Who owns it (a team member's id).
    pub owner_member_id: Option<String>,
    /// When it was won or lost (set by the core).
    pub closed_at: Option<String>,
    /// Why it was lost (only when lost).
    pub lost_reason: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// An activity (`crm_activities`): what happened, logged.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsActivity {
    /// Its id (empty for a new one).
    pub id: String,
    /// The contact it was with.
    pub contact_id: Option<String>,
    /// The company it was with.
    pub company_id: Option<String>,
    /// The opportunity it was about.
    pub opportunity_id: Option<String>,
    /// `note`, `call`, `meeting`, `email`.
    pub kind: String,
    /// What happened, in English.
    pub body_en: String,
    /// What happened, in French.
    pub body_fr: String,
    /// When it happened (RFC 3339; now when blank).
    pub occurred_at: Option<String>,
    /// Who logged it (the member, when blank).
    pub author_member_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A correspondence draft (`comms_drafts`): drafted here, sent by a person.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsCommsDraft {
    /// Its id (empty for a new one).
    pub id: String,
    /// `email`, `letter`, `message`, `call`, `other`.
    pub channel: String,
    /// Its subject.
    pub subject: String,
    /// Its words in English.
    pub body_en: String,
    /// Its words in French.
    pub body_fr: String,
    /// Who it is for: one email address, or blank (the person picks in
    /// their own mail).
    pub to_address: String,
    /// `draft`, `approved`, `sent_recorded`, `dismissed`.
    pub status: String,
    /// When a member recorded that it went out.
    pub recorded_at: Option<String>,
    /// Who drafted it.
    pub author_member_id: Option<String>,
    /// `manual` or `helm`.
    pub origin: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A logged correspondence (`comms_log`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsCommsLog {
    /// Its id (empty for a new one).
    pub id: String,
    /// `email`, `letter`, `message`, `call`, `other`.
    pub channel: String,
    /// `inbound` or `outbound`.
    pub direction: String,
    /// Who it was with.
    pub counterparty: String,
    /// When it happened (RFC 3339; now when blank).
    pub occurred_at: Option<String>,
    /// What it said, in English.
    pub summary_en: String,
    /// What it said, in French.
    pub summary_fr: String,
    /// Who logged it.
    pub logged_by_member_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A contact's identity: the lower-cased email when there is one, else
/// the name with case, accents, punctuation and spacing folded, then `|`
/// and the company's id. Never the display title.
#[must_use]
pub fn ops_dedupe_key(name: &str, email: &str, company_id: Option<&str>) -> String {
    let email = email.trim().to_lowercase();
    if !email.is_empty() {
        return email;
    }
    let folded: String = name
        .nfkd()
        .filter(|c| !is_combining_mark(*c))
        .flat_map(char::to_lowercase)
        .map(|c| if c.is_alphanumeric() { c } else { ' ' })
        .collect();
    let name = folded.split_whitespace().collect::<Vec<_>>().join(" ");
    let key = format!("{name}|{}", company_id.unwrap_or("").trim().to_lowercase());
    key.chars().take(500).collect()
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl OpsCoreRef<'_> {
    /// The organization's companies, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_companies(&self) -> Result<Vec<OpsCompany>> {
        let mut out = self.ops_list(Kind::Company, |c: &mut OpsCompany, s| c.sync = s)?;
        out.sort_by_key(|c| c.name.to_lowercase());
        Ok(out)
    }

    /// Saves a company (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_name`, `too_long`, `bad_kind`,
    /// `not_found`, `no_organization`).
    pub(crate) fn ops_save_company(&self, c: &OpsCompany) -> Result<String> {
        self.ops_writes(Kind::Company)?;
        self.ops_save(
            Kind::Company,
            &c.id,
            json!({
                "name": required(&c.name, 200, "blank_name")?,
                "domain": text(&c.domain, 253)?.to_lowercase(),
                "kind": one_of_or(&c.kind, "prospect", &COMPANY_KINDS, "bad_kind")?,
                "notes_en": text(&c.notes_en, 20000)?, "notes_fr": text(&c.notes_fr, 20000)?,
            }),
        )
    }

    /// The organization's contacts, by name (offline); merged ones are kept
    /// as history, not listed.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_contacts(&self) -> Result<Vec<OpsContact>> {
        let mut out: Vec<OpsContact> = self
            .ops_list(Kind::Contact, |c: &mut OpsContact, s| c.sync = s)?
            .into_iter()
            .filter(|c| c.merged_into_id.is_none())
            .collect();
        out.sort_by_key(|c| c.name.to_lowercase());
        Ok(out)
    }

    /// Saves a contact (offline, queued); its dedupe key is made here and
    /// another unmerged contact with the same one is refused.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_name`, `too_long`, `bad_email`,
    /// `duplicate`, `not_found`, `no_organization`).
    pub(crate) fn ops_save_contact(&self, c: &OpsContact) -> Result<String> {
        self.ops_writes(Kind::Contact)?;
        let name = required(&c.name, 200, "blank_name")?;
        let email = text(&c.email, 254)?.to_lowercase();
        if !email.is_empty() && !plausible_email(&email) {
            return Err(invalid("bad_email"));
        }
        let company = self.ops_ref(Kind::Company, c.company_id.as_deref())?;
        let key = ops_dedupe_key(&name, &email, company.as_str());
        let me = c.id.trim();
        if self
            .ops_contacts()?
            .iter()
            .any(|o| o.dedupe_key == key && o.id != me)
        {
            return Err(invalid("duplicate"));
        }
        self.ops_save(
            Kind::Contact,
            &c.id,
            json!({
                "company_id": company, "name": name, "email": email,
                "phone": text(&c.phone, 40)?, "title": text(&c.title, 200)?,
                "dedupe_key": key,
            }),
        )
    }

    /// Merges a contact into another (offline, queued): `from` points at
    /// `into` and its activities move there. Nothing is deleted.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_merge`, `not_found`).
    pub(crate) fn ops_merge_contact(&self, from: &str, into: &str) -> Result<()> {
        self.ops_writes(Kind::Contact)?;
        let a: OpsContact = self.ops_get(Kind::Contact, from)?;
        let b: OpsContact = self.ops_get(Kind::Contact, into)?;
        if a.id == b.id || a.merged_into_id.is_some() || b.merged_into_id.is_some() {
            return Err(invalid("bad_merge"));
        }
        for act in self.ops_activities()? {
            if act.contact_id.as_deref() == Some(a.id.as_str()) {
                self.ops_save(Kind::Activity, &act.id, json!({ "contact_id": b.id }))?;
            }
        }
        self.ops_save(Kind::Contact, &a.id, json!({ "merged_into_id": b.id }))
            .map(|_| ())
    }

    /// The organization's opportunities, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_opportunities(&self) -> Result<Vec<OpsOpportunity>> {
        let mut out = self.ops_list(Kind::Opportunity, |o: &mut OpsOpportunity, s| o.sync = s)?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Saves an opportunity (offline, queued). Its stage moves among
    /// `lead`, `qualified` and `proposal`, then to `won` or `lost`, which
    /// stay; `closed_at` is stamped on closing; a reason only when lost.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_company`, `blank_title`,
    /// `too_long`, `bad_stage`, `terminal_stage`, `bad_reason`,
    /// `bad_amount`, `bad_currency`, `bad_date`, `bad_member`,
    /// `not_found`, `no_organization`).
    pub(crate) fn ops_save_opportunity(&self, o: &OpsOpportunity) -> Result<String> {
        self.ops_writes(Kind::Opportunity)?;
        let company = self.ops_ref_required(Kind::Company, &o.company_id, "no_company")?;
        let stage = one_of_or(&o.stage, "lead", &STAGES, "bad_stage")?;
        let closing = matches!(stage.as_str(), "won" | "lost");
        let before: Option<OpsOpportunity> = if o.id.trim().is_empty() {
            None
        } else {
            Some(self.ops_get(Kind::Opportunity, &o.id)?)
        };
        let closed_at = match &before {
            Some(b) if matches!(b.stage.as_str(), "won" | "lost") => {
                if b.stage != stage {
                    return Err(invalid("terminal_stage"));
                }
                b.closed_at.clone()
            }
            _ => closing.then(now_rfc3339),
        };
        let reason = o
            .lost_reason
            .as_deref()
            .map(|r| text(r, 1000))
            .transpose()?
            .filter(|r| !r.is_empty());
        if reason.is_some() && stage != "lost" {
            return Err(invalid("bad_reason"));
        }
        self.ops_save(
            Kind::Opportunity,
            &o.id,
            json!({
                "company_id": company, "title": required(&o.title, 200, "blank_title")?,
                "stage": stage,
                "value": money_opt(o.value.as_deref(), OpsSign::NonNegative)?,
                "currency": ops_currency(&o.currency)?,
                "expected_close": day_opt(o.expected_close.as_deref())?,
                "owner_member_id": self.ops_member_ref(o.owner_member_id.as_deref())?,
                "closed_at": closed_at, "lost_reason": reason,
            }),
        )
    }

    /// The organization's activities, latest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_activities(&self) -> Result<Vec<OpsActivity>> {
        let mut out = self.ops_list(Kind::Activity, |a: &mut OpsActivity, s| a.sync = s)?;
        out.sort_by(|a, b| b.occurred_at.cmp(&a.occurred_at));
        Ok(out)
    }

    /// Logs an activity (offline, queued); its links must be stored here.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_kind`, `too_long`, `bad_date`,
    /// `bad_member`, `not_found`, `no_organization`).
    pub(crate) fn ops_save_activity(&self, a: &OpsActivity) -> Result<String> {
        self.ops_writes(Kind::Activity)?;
        let author = match a
            .author_member_id
            .as_deref()
            .filter(|v| !v.trim().is_empty())
        {
            Some(id) => self.ops_member_ref(Some(id))?,
            None => self.ops_my_member_id()?.map_or(Value::Null, Value::String),
        };
        self.ops_save(
            Kind::Activity,
            &a.id,
            json!({
                "contact_id": self.ops_ref(Kind::Contact, a.contact_id.as_deref())?,
                "company_id": self.ops_ref(Kind::Company, a.company_id.as_deref())?,
                "opportunity_id": self.ops_ref(Kind::Opportunity, a.opportunity_id.as_deref())?,
                "kind": one_of_or(&a.kind, "note", &ACTIVITY_KINDS, "bad_kind")?,
                "body_en": text(&a.body_en, 20000)?, "body_fr": text(&a.body_fr, 20000)?,
                "occurred_at": instant(a.occurred_at.as_deref())?.unwrap_or_else(now_rfc3339),
                "author_member_id": author,
            }),
        )
    }

    /// The organization's comms drafts, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_comms_drafts(&self) -> Result<Vec<OpsCommsDraft>> {
        let mut out = self.ops_list(Kind::CommsDraft, |d: &mut OpsCommsDraft, s| d.sync = s)?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Saves a comms draft (offline, queued): `draft ⇄ approved`, or
    /// `dismissed`. A recorded or dismissed draft is final; `sent_recorded`
    /// comes only from [`Core::ops_record_comms_sent`].
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_channel`, `bad_status`,
    /// `terminal_stage`, `bad_email`, `too_long`, `not_found`,
    /// `no_organization`).
    pub(crate) fn ops_save_comms_draft(&self, d: &OpsCommsDraft) -> Result<String> {
        self.ops_writes(Kind::CommsDraft)?;
        let status = one_of_or(
            &d.status,
            "draft",
            &["draft", "approved", "dismissed"],
            "bad_status",
        )?;
        let to = d.to_address.trim().to_lowercase();
        if !to.is_empty() && !plausible_email(&to) {
            return Err(invalid("bad_email"));
        }
        let mut fields = json!({
            "channel": one_of_or(&d.channel, "email", &CHANNELS, "bad_channel")?,
            "subject": text(&d.subject, 300)?,
            "to_address": to,
            "body_en": text(&d.body_en, 50000)?, "body_fr": text(&d.body_fr, 50000)?,
            "status": status,
        });
        if d.id.trim().is_empty() {
            fields["origin"] = json!("manual");
            fields["author_member_id"] =
                self.ops_my_member_id()?.map_or(Value::Null, Value::String);
        } else {
            let before: OpsCommsDraft = self.ops_get(Kind::CommsDraft, &d.id)?;
            if matches!(before.status.as_str(), "sent_recorded" | "dismissed") {
                return Err(invalid("terminal_stage"));
            }
        }
        self.ops_save(Kind::CommsDraft, &d.id, fields)
    }

    /// The `mailto:` that hands a draft to the member's own mail, to its
    /// `to_address` (blank: the person picks), in `lang`'s words (the other
    /// language's when those are blank). Ops never sends.
    ///
    /// # Errors
    /// `InvalidOps` (`not_found`, `no_organization`).
    pub(crate) fn ops_comms_mailto(&self, id: &str, lang: &str) -> Result<String> {
        let d: OpsCommsDraft = self.ops_get(Kind::CommsDraft, id)?;
        let to = d.to_address.trim();
        let (a, b) = if lang == "fr" {
            (&d.body_fr, &d.body_en)
        } else {
            (&d.body_en, &d.body_fr)
        };
        let body = if a.trim().is_empty() { b } else { a };
        Ok(format!(
            "mailto:{}?subject={}&body={}",
            encode_mailto(to).replace("%40", "@"),
            encode_mailto(&d.subject),
            encode_mailto(body),
        ))
    }

    /// Records that a draft went out, as the member attests (now, or the
    /// time given): `sent_recorded`, final.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `terminal_stage`, `bad_date`,
    /// `not_found`).
    pub(crate) fn ops_record_comms_sent(&self, id: &str, at: Option<&str>) -> Result<()> {
        self.ops_writes(Kind::CommsDraft)?;
        let d: OpsCommsDraft = self.ops_get(Kind::CommsDraft, id)?;
        if !matches!(d.status.as_str(), "draft" | "approved") {
            return Err(invalid("terminal_stage"));
        }
        let at = instant(at)?.unwrap_or_else(now_rfc3339);
        self.ops_save(
            Kind::CommsDraft,
            &d.id,
            json!({ "status": "sent_recorded", "recorded_at": at }),
        )
        .map(|_| ())
    }

    /// The organization's comms log, latest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_comms_log(&self) -> Result<Vec<OpsCommsLog>> {
        let mut out = self.ops_list(Kind::CommsLog, |l: &mut OpsCommsLog, s| l.sync = s)?;
        out.sort_by(|a, b| b.occurred_at.cmp(&a.occurred_at));
        Ok(out)
    }

    /// Logs a correspondence (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `bad_channel`, `bad_direction`,
    /// `too_long`, `bad_date`, `not_found`, `no_organization`).
    pub(crate) fn ops_save_comms_log(&self, l: &OpsCommsLog) -> Result<String> {
        self.ops_writes(Kind::CommsLog)?;
        let logged_by = match optional_id(l.logged_by_member_id.as_deref())? {
            Value::Null => self.ops_my_member_id()?.map_or(Value::Null, Value::String),
            v => self.ops_member_ref(v.as_str())?,
        };
        self.ops_save(
            Kind::CommsLog,
            &l.id,
            json!({
                "channel": one_of_or(&l.channel, "email", &CHANNELS, "bad_channel")?,
                "direction": one_of_or(&l.direction, "", &["inbound", "outbound"], "bad_direction")?,
                "counterparty": text(&l.counterparty, 300)?,
                "occurred_at": instant(l.occurred_at.as_deref())?.unwrap_or_else(now_rfc3339),
                "summary_en": text(&l.summary_en, 20000)?, "summary_fr": text(&l.summary_fr, 20000)?,
                "logged_by_member_id": logged_by,
            }),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ops::testkit::*;

    fn company(core: &Core, name: &str) -> String {
        core.ops()
            .ops_save_company(&OpsCompany {
                name: name.into(),
                ..Default::default()
            })
            .unwrap()
    }

    #[test]
    fn a_contact_is_kept_once_by_its_identity_and_merges_keep_history() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let birch = company(&core, "Birch");
        assert_eq!(
            ops_dedupe_key("Zoé  Tremblay!", "", Some(&birch)),
            format!("zoe tremblay|{birch}")
        );
        assert_eq!(
            ops_dedupe_key("Zoé", " Zoe@Birch.CA ", None),
            "zoe@birch.ca"
        );
        let zoe = core
            .ops()
            .ops_save_contact(&OpsContact {
                name: "Zoé Tremblay".into(),
                company_id: Some(birch.clone()),
                ..Default::default()
            })
            .unwrap();
        // The same person typed again, with other accents and spacing.
        assert_eq!(
            refused(core.ops().ops_save_contact(&OpsContact {
                name: "zoe   TREMBLAY".into(),
                company_id: Some(birch.clone()),
                ..Default::default()
            })),
            "duplicate"
        );
        assert_eq!(
            refused(core.ops().ops_save_contact(&OpsContact {
                name: "Sam".into(),
                email: "not-an-email".into(),
                ..Default::default()
            })),
            "bad_email"
        );
        assert_eq!(
            refused(core.ops().ops_save_contact(&OpsContact {
                name: "Sam".into(),
                company_id: Some(uuid::Uuid::new_v4().to_string()),
                ..Default::default()
            })),
            "not_found"
        );
        let other = core
            .ops()
            .ops_save_contact(&OpsContact {
                name: "Z. Tremblay".into(),
                email: "zoe@birch.ca".into(),
                ..Default::default()
            })
            .unwrap();
        let call = core
            .ops()
            .ops_save_activity(&OpsActivity {
                kind: "call".into(),
                contact_id: Some(other.clone()),
                body_en: "Called about renewal".into(),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_merge_contact(&zoe, &zoe)),
            "bad_merge"
        );
        core.ops().ops_merge_contact(&other, &zoe).unwrap();
        assert_eq!(core.ops().ops_contacts().unwrap().len(), 1);
        let act = core
            .ops()
            .ops_activities()
            .unwrap()
            .into_iter()
            .find(|a| a.id == call)
            .unwrap();
        assert_eq!(act.contact_id.as_deref(), Some(zoe.as_str()));
        assert_eq!(
            refused(core.ops().ops_merge_contact(&other, &zoe)),
            "bad_merge"
        );
        // Sent: the merge is a deferred update after the rows exist.
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["crm_contacts"][&other]["merged_into_id"],
            json!(zoe)
        );
        assert_eq!(
            s.tables["crm_contacts"][&zoe]["dedupe_key"],
            json!(format!("zoe tremblay|{birch}"))
        );
    }

    #[test]
    fn an_opportunity_closes_once_with_its_date_and_a_reason_only_when_lost() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let birch = company(&core, "Birch");
        assert_eq!(
            refused(core.ops().ops_save_opportunity(&OpsOpportunity {
                title: "Renewal".into(),
                ..Default::default()
            })),
            "no_company"
        );
        let new = |stage: &str, reason: Option<&str>| OpsOpportunity {
            company_id: birch.clone(),
            title: "Renewal".into(),
            stage: stage.into(),
            value: Some("25 000,00".into()),
            currency: "cad".into(),
            lost_reason: reason.map(str::to_owned),
            ..Default::default()
        };
        assert_eq!(
            refused(core.ops().ops_save_opportunity(&new("open", None))),
            "bad_stage"
        );
        assert_eq!(
            refused(core.ops().ops_save_opportunity(&new("lead", Some("price")))),
            "bad_reason"
        );
        let mut bad = new("lead", None);
        bad.value = Some("12.345".into());
        assert_eq!(refused(core.ops().ops_save_opportunity(&bad)), "bad_amount");
        bad.value = None;
        bad.currency = "dollars".into();
        assert_eq!(
            refused(core.ops().ops_save_opportunity(&bad)),
            "bad_currency"
        );
        bad.currency = String::new();
        bad.owner_member_id = Some(uuid::Uuid::new_v4().to_string());
        assert_eq!(refused(core.ops().ops_save_opportunity(&bad)), "bad_member");
        let id = core.ops().ops_save_opportunity(&new("lead", None)).unwrap();
        let o = core.ops().ops_opportunities().unwrap().remove(0);
        assert_eq!(
            (o.value.as_deref(), o.currency.as_str()),
            (Some("25000.00"), "CAD")
        );
        assert!(o.closed_at.is_none());
        let mut o = o;
        o.stage = "proposal".into();
        core.ops().ops_save_opportunity(&o).unwrap();
        o.stage = "lost".into();
        o.lost_reason = Some("Went with a rival".into());
        core.ops().ops_save_opportunity(&o).unwrap();
        let lost = core.ops().ops_opportunities().unwrap().remove(0);
        assert!(lost.closed_at.is_some());
        assert_eq!(lost.lost_reason.as_deref(), Some("Went with a rival"));
        let mut again = lost.clone();
        again.stage = "proposal".into();
        again.lost_reason = None;
        assert_eq!(
            refused(core.ops().ops_save_opportunity(&again)),
            "terminal_stage"
        );
        // Still lost: its title may be corrected, its date stays.
        let mut fix = lost.clone();
        fix.title = "Renewal 2027".into();
        core.ops().ops_save_opportunity(&fix).unwrap();
        assert_eq!(
            core.ops().ops_opportunities().unwrap()[0].closed_at,
            lost.closed_at
        );
        assert_eq!(id, lost.id);
    }

    #[test]
    fn a_draft_is_handed_to_mail_and_recorded_by_a_person() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let me = core.ops().ops_my_member_id().unwrap();
        assert_eq!(
            refused(core.ops().ops_save_comms_draft(&OpsCommsDraft {
                to_address: "zoe".into(),
                ..Default::default()
            })),
            "bad_email"
        );
        let id = core
            .ops()
            .ops_save_comms_draft(&OpsCommsDraft {
                subject: "Renewal & terms".into(),
                body_en: "Hello Zoé".into(),
                body_fr: "Bonjour Zoé".into(),
                to_address: " Zoe@Birch.ca ".into(),
                ..Default::default()
            })
            .unwrap();
        let d = core.ops().ops_comms_drafts().unwrap().remove(0);
        assert_eq!((d.status.as_str(), d.origin.as_str()), ("draft", "manual"));
        assert_eq!(d.author_member_id, me);
        assert_eq!(
            refused(core.ops().ops_save_comms_draft(&OpsCommsDraft {
                id: id.clone(),
                status: "sent_recorded".into(),
                ..Default::default()
            })),
            "bad_status"
        );
        assert_eq!(d.to_address, "zoe@birch.ca");
        assert_eq!(
            core.ops().ops_comms_mailto(&id, "fr").unwrap(),
            "mailto:zoe@birch.ca?subject=Renewal%20%26%20terms&body=Bonjour%20Zo%C3%A9"
        );
        // Blank, the person picks in their own mail.
        let mut open = d.clone();
        open.to_address = String::new();
        core.ops().ops_save_comms_draft(&open).unwrap();
        assert!(
            core.ops()
                .ops_comms_mailto(&id, "en")
                .unwrap()
                .starts_with("mailto:?subject=")
        );
        let before = fake.0.lock().unwrap().log.len();
        core.ops().ops_record_comms_sent(&id, None).unwrap();
        assert_eq!(
            fake.0.lock().unwrap().log.len(),
            before,
            "nothing transmits"
        );
        let d = core.ops().ops_comms_drafts().unwrap().remove(0);
        assert_eq!(d.status, "sent_recorded");
        assert!(d.recorded_at.is_some());
        assert_eq!(
            refused(core.ops().ops_record_comms_sent(&id, None)),
            "terminal_stage"
        );
        assert_eq!(
            refused(core.ops().ops_save_comms_draft(&OpsCommsDraft {
                id,
                subject: "edited".into(),
                ..Default::default()
            })),
            "terminal_stage"
        );
        assert_eq!(
            refused(core.ops().ops_save_comms_log(&OpsCommsLog {
                direction: "sideways".into(),
                ..Default::default()
            })),
            "bad_direction"
        );
        core.ops()
            .ops_save_comms_log(&OpsCommsLog {
                direction: "inbound".into(),
                counterparty: "Zoé".into(),
                occurred_at: Some("2026-11-20".into()),
                ..Default::default()
            })
            .unwrap();
        let l = core.ops().ops_comms_log().unwrap().remove(0);
        assert_eq!(l.occurred_at.as_deref(), Some("2026-11-20T12:00:00Z"));
        assert_eq!(l.logged_by_member_id, me);
    }
}

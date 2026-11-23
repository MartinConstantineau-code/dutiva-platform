//! The rest of Dutiva HR's records (ADR-0020, decision 1), each one plain
//! table the server keeps under RLS: a person's notes, leaves, onboarding
//! tasks, performance reviews and expiring certifications; hiring's
//! postings and candidates; wellbeing initiatives; the communications log;
//! compensation records.
//!
//! One schema per kind says its fields: their type, whether they are
//! required, their choices, their length, the person they belong to. The
//! core checks every save against it (the same rules the server's
//! constraints hold) and keeps the record like any other (`hr_work`); the
//! app draws one list and one form from the schema. Labels stay in the
//! strings catalogue, keyed `<kind>.<field>` and `<kind>.<field>.<value>`.
//! Money is decimal, read from the server as text, never a float.

use rust_decimal::Decimal;
use serde_json::{Map, Value};
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::error::Result;
use crate::hr_access::HrModule;
use crate::hr_work::{Kind, day, invalid};

/// What a field holds.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Field {
    /// One line of words.
    Text(usize),
    /// Paragraphs.
    Para(usize),
    /// `YYYY-MM-DD`.
    Date,
    /// A whole number, zero or more.
    Whole,
    /// Dollars, zero or more, to the cent.
    Money,
    /// One of the server's words.
    Choice(&'static [&'static str]),
    /// Yes or no.
    Flag,
    /// One line per item (a `text[]`).
    Lines,
    /// A person on the team (an `employees` id).
    Person,
}

/// One field of a kind.
#[derive(Debug, Clone, Copy)]
pub(crate) struct FieldSpec {
    pub(crate) key: &'static str,
    pub(crate) field: Field,
    pub(crate) required: bool,
}

const fn f(key: &'static str, field: Field, required: bool) -> FieldSpec {
    FieldSpec {
        key,
        field,
        required,
    }
}

/// One record kind.
#[derive(Debug, Clone, Copy)]
pub(crate) struct Spec {
    pub(crate) kind: &'static str,
    pub(crate) table: &'static str,
    pub(crate) module: HrModule,
    /// Belongs to a person (`employee_id`).
    pub(crate) of_person: bool,
    /// The server takes it once and never changes it.
    pub(crate) insert_only: bool,
    /// The field that titles it in a list.
    pub(crate) title: &'static str,
    /// The field it sorts by, newest first; else when it was made.
    pub(crate) sort: Option<&'static str>,
    pub(crate) fields: &'static [FieldSpec],
}

impl Spec {
    /// The columns a sync reads; money as text.
    pub(crate) fn columns(&self) -> String {
        let mut c = vec!["id".to_owned()];
        if self.of_person {
            c.push("employee_id".into());
        }
        for x in self.fields {
            c.push(if x.field == Field::Money {
                format!("{0}:{0}::text", x.key)
            } else {
                x.key.to_owned()
            });
        }
        c.push("created_at".into());
        c.join(",")
    }
}

/// Every kind this module keeps.
pub(crate) static SPECS: &[Spec] = &[
    Spec {
        kind: "employee_note",
        table: "hr_employee_notes",
        module: HrModule::Employees,
        of_person: true,
        insert_only: true,
        title: "body",
        sort: None,
        fields: &[f("body", Field::Para(10_000), true)],
    },
    Spec {
        kind: "leave",
        table: "hr_leaves",
        module: HrModule::Employees,
        of_person: true,
        insert_only: false,
        title: "leave_type",
        sort: Some("start_date"),
        fields: &[
            f("leave_type", Field::Text(120), true),
            f("is_protected", Field::Flag, false),
            f("start_date", Field::Date, false),
            f("expected_return_date", Field::Date, false),
            f("ended_on", Field::Date, false),
        ],
    },
    Spec {
        kind: "onboarding_task",
        table: "hr_onboarding_tasks",
        module: HrModule::Employees,
        of_person: true,
        insert_only: false,
        title: "title",
        sort: Some("due_date"),
        fields: &[
            f("title", Field::Text(200), true),
            f("due_date", Field::Date, false),
            f("completed", Field::Flag, false),
            f("assignee_employee_id", Field::Person, false),
            f("notes", Field::Para(4000), false),
        ],
    },
    Spec {
        kind: "review",
        table: "hr_performance_reviews",
        module: HrModule::Employees,
        of_person: true,
        insert_only: false,
        title: "review_date",
        sort: Some("review_date"),
        fields: &[
            f("review_date", Field::Date, true),
            f(
                "rating",
                Field::Choice(&["exceeds", "meets", "needs_improvement", "unrated"]),
                false,
            ),
            f("goals", Field::Para(4000), false),
            f("notes", Field::Para(4000), false),
            f("next_review_date", Field::Date, false),
        ],
    },
    Spec {
        kind: "expiry",
        table: "hr_expiry_records",
        module: HrModule::Employees,
        of_person: true,
        insert_only: false,
        title: "name",
        sort: Some("expiry_date"),
        fields: &[
            f("name", Field::Text(200), true),
            f("kind", Field::Choice(&["certification", "document"]), true),
            f("expiry_date", Field::Date, true),
        ],
    },
    Spec {
        kind: "compensation",
        table: "hr_compensation_records",
        module: HrModule::Compensation,
        of_person: true,
        insert_only: false,
        title: "base_salary",
        sort: Some("effective_date"),
        fields: &[
            f("base_salary", Field::Money, true),
            f("band", Field::Text(80), false),
            f("band_midpoint", Field::Money, false),
            f("effective_date", Field::Date, false),
            f("note", Field::Para(4000), false),
        ],
    },
    Spec {
        kind: "job_posting",
        table: "hr_job_postings",
        module: HrModule::Hiring,
        of_person: false,
        insert_only: false,
        title: "title",
        sort: None,
        fields: &[
            f("title", Field::Text(200), true),
            f("department", Field::Text(120), true),
            f("location", Field::Text(200), true),
            f("type", Field::Text(60), true),
            f(
                "status",
                Field::Choice(&["draft", "active", "closed"]),
                false,
            ),
            f("description", Field::Para(10_000), true),
            f("responsibilities", Field::Lines, false),
            f("requirements", Field::Lines, false),
            f("benefits", Field::Lines, false),
            f("work_sample_scenario", Field::Para(4000), true),
            f("salary_min", Field::Money, false),
            f("salary_max", Field::Money, false),
            f("salary_period", Field::Choice(&["year", "hour"]), false),
            f("closing_date", Field::Date, false),
        ],
    },
    Spec {
        kind: "candidate",
        table: "hr_candidates",
        module: HrModule::Hiring,
        of_person: false,
        insert_only: false,
        title: "name",
        sort: Some("applied_date"),
        fields: &[
            f("name", Field::Text(200), true),
            f("email", Field::Text(254), true),
            f("phone", Field::Text(40), false),
            f("location", Field::Text(200), true),
            f("position", Field::Text(200), true),
            f("current_role", Field::Text(200), true),
            f("years_experience", Field::Whole, true),
            f(
                "work_authorization",
                Field::Choice(&["authorized", "needs_sponsorship", "unknown"]),
                true,
            ),
            f(
                "status",
                Field::Choice(&[
                    "application",
                    "basic_qualified",
                    "evidence_qualified",
                    "work_sample",
                    "interview",
                    "hired",
                    "rejected",
                ]),
                false,
            ),
            f("resume", Field::Para(20_000), true),
            f("compensation_expectations", Field::Text(200), false),
            f("applied_date", Field::Date, false),
        ],
    },
    Spec {
        kind: "wellbeing",
        table: "hr_wellbeing_initiatives",
        module: HrModule::Wellbeing,
        of_person: false,
        insert_only: false,
        title: "name",
        sort: Some("review_date"),
        fields: &[
            f("name", Field::Text(200), true),
            f(
                "kind",
                Field::Choice(&[
                    "eap",
                    "training",
                    "policy",
                    "check_in",
                    "accommodation_support",
                    "other",
                ]),
                false,
            ),
            f(
                "status",
                Field::Choice(&["planned", "active", "paused", "retired"]),
                false,
            ),
            f("owner", Field::Text(200), false),
            f("review_date", Field::Date, false),
            f("note", Field::Para(4000), false),
        ],
    },
    Spec {
        kind: "communication",
        table: "hr_communications",
        module: HrModule::Communications,
        of_person: false,
        insert_only: false,
        title: "title",
        sort: Some("scheduled_for"),
        fields: &[
            f("title", Field::Text(200), true),
            f("audience", Field::Text(200), false),
            f(
                "channel",
                Field::Choice(&["email", "meeting", "intranet", "letter", "other"]),
                false,
            ),
            f(
                "status",
                Field::Choice(&["draft", "scheduled", "sent"]),
                false,
            ),
            f("scheduled_for", Field::Date, false),
            f("sent_on", Field::Date, false),
            f("template_tid", Field::Text(8), false),
            f("note", Field::Para(4000), false),
        ],
    },
];

pub(crate) fn spec(kind: &str) -> Result<(u8, &'static Spec)> {
    SPECS
        .iter()
        .enumerate()
        .find(|(_, s)| s.kind == kind)
        .and_then(|(i, s)| u8::try_from(i).ok().map(|i| (i, s)))
        .ok_or_else(|| invalid("no_kind"))
}

// ------------------------------------------------------------------ views

/// One field, as the app draws its form.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFieldSpec {
    /// Its key (the server's column).
    pub key: String,
    /// `text`, `para`, `date`, `whole`, `money`, `choice`, `flag`, `lines`
    /// or `person`.
    pub kind: String,
    /// It must be filled.
    pub required: bool,
    /// The server's words, for `choice` (labels: `<kind>.<key>.<value>`).
    pub options: Vec<String>,
    /// The most characters, for words.
    pub max: Option<u32>,
}

/// One record kind, as the app draws it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrRecordSpec {
    /// Its name (`leave`, `candidate`…).
    pub kind: String,
    /// The module it belongs to.
    pub module: String,
    /// It belongs to a person.
    pub of_person: bool,
    /// The field that titles it.
    pub title: String,
    /// It cannot be changed once saved.
    pub insert_only: bool,
    /// Its fields, in order.
    pub fields: Vec<HrFieldSpec>,
}

/// One field's value, as words (a flag `true`/`false`, lines one per line).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFieldValue {
    /// The field's key.
    pub key: String,
    /// Its value.
    pub value: String,
}

/// One record of a kind.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGenericRecord {
    /// Its id.
    pub id: String,
    /// The person it belongs to, if its kind does.
    pub person_id: Option<String>,
    /// Its fields' values (blank ones left out).
    pub values: Vec<HrFieldValue>,
    /// When it was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

fn kind_name(f: Field) -> (&'static str, Vec<String>, Option<u32>) {
    let n = |x: usize| u32::try_from(x).ok();
    match f {
        Field::Text(m) => ("text", Vec::new(), n(m)),
        Field::Para(m) => ("para", Vec::new(), n(m)),
        Field::Date => ("date", Vec::new(), None),
        Field::Whole => ("whole", Vec::new(), None),
        Field::Money => ("money", Vec::new(), None),
        Field::Choice(o) => ("choice", o.iter().map(|s| (*s).to_owned()).collect(), None),
        Field::Flag => ("flag", Vec::new(), None),
        Field::Lines => ("lines", Vec::new(), None),
        Field::Person => ("person", Vec::new(), None),
    }
}

/// Every record kind this module keeps, with its fields.
#[must_use]
pub fn hr_record_specs() -> Vec<HrRecordSpec> {
    SPECS
        .iter()
        .map(|s| HrRecordSpec {
            kind: s.kind.into(),
            module: s.module.code().into(),
            of_person: s.of_person,
            title: s.title.into(),
            insert_only: s.insert_only,
            fields: s
                .fields
                .iter()
                .map(|x| {
                    let (kind, options, max) = kind_name(x.field);
                    HrFieldSpec {
                        key: x.key.into(),
                        kind: kind.into(),
                        required: x.required,
                        options,
                        max,
                    }
                })
                .collect(),
        })
        .collect()
}

/// A stored value as words.
fn as_words(v: &Value, f: Field) -> Option<String> {
    match (v, f) {
        (Value::Bool(b), _) => Some(b.to_string()),
        (Value::Array(items), _) => Some(
            items
                .iter()
                .filter_map(Value::as_str)
                .collect::<Vec<_>>()
                .join("\n"),
        )
        .filter(|s| !s.is_empty()),
        (Value::String(s), Field::Date) => Some(s.chars().take(10).collect()),
        (Value::String(s), _) => Some(s.clone()).filter(|s| !s.is_empty()),
        (Value::Number(n), _) => Some(n.to_string()),
        _ => None,
    }
}

/// The member's words as the server stores them, checked.
fn checked(f: &FieldSpec, raw: Option<&str>) -> Result<Value> {
    let raw = raw.map(str::trim).filter(|s| !s.is_empty());
    let Some(v) = raw else {
        if f.required {
            return Err(invalid("missing_answers"));
        }
        return Ok(match f.field {
            Field::Flag => Value::Bool(false),
            Field::Lines => Value::Array(Vec::new()),
            _ => Value::Null,
        });
    };
    Ok(match f.field {
        Field::Text(max) | Field::Para(max) => {
            if v.chars().count() > max {
                return Err(invalid("too_long"));
            }
            if f.key == "email"
                && !v
                    .split_once('@')
                    .is_some_and(|(a, b)| !a.is_empty() && b.contains('.'))
            {
                return Err(invalid("bad_email"));
            }
            Value::String(v.to_owned())
        }
        Field::Date => Value::String(day(Some(v.to_owned()))?.unwrap_or_default()),
        Field::Whole => Value::from(v.parse::<u32>().map_err(|_| invalid("bad_number"))?),
        Field::Money => {
            let d: Decimal = v
                .replace([' ', ','], "")
                .parse()
                .map_err(|_| invalid("bad_number"))?;
            if d.is_sign_negative() || d.scale() > 2 {
                return Err(invalid("bad_number"));
            }
            let mut d = d;
            // Always to the cent, as the column is numeric(12,2).
            d.rescale(2);
            Value::String(d.to_string())
        }
        Field::Choice(options) => {
            if !options.contains(&v) {
                return Err(invalid("bad_status"));
            }
            Value::String(v.to_owned())
        }
        Field::Flag => Value::Bool(v == "true"),
        Field::Lines => Value::Array(
            v.lines()
                .map(str::trim)
                .filter(|l| !l.is_empty())
                .map(|l| Value::String(l.to_owned()))
                .collect(),
        ),
        Field::Person => Value::String(
            Uuid::parse_str(v)
                .map_err(|_| invalid("bad_person"))?
                .to_string(),
        ),
    })
}

impl Core {
    /// The records of `kind`, newest first (by its date where it has one),
    /// for one person when `person_id` is given (offline). Empty when the
    /// member may not open its module.
    ///
    /// # Errors
    /// `InvalidHr("no_kind")`; a store failure.
    pub fn hr_records(&self, kind: &str, person_id: Option<&str>) -> Result<Vec<HrGenericRecord>> {
        let (i, s) = spec(kind)?;
        let k = Kind::More(i);
        let Some(m) = self.hr_reader(k)? else {
            return Ok(Vec::new());
        };
        let mut out: Vec<(String, HrGenericRecord)> = self
            .db()
            .records(k, &m.organization_id)?
            .into_iter()
            .filter_map(|(v, sync)| {
                let id = v.get("id")?.as_str()?.to_owned();
                let person = v
                    .get("employee_id")
                    .and_then(Value::as_str)
                    .map(str::to_owned);
                if person_id.is_some() && person.as_deref() != person_id {
                    return None;
                }
                let values: Vec<HrFieldValue> = s
                    .fields
                    .iter()
                    .filter_map(|x| {
                        Some(HrFieldValue {
                            key: x.key.into(),
                            value: as_words(v.get(x.key)?, x.field)?,
                        })
                    })
                    .collect();
                let created = v
                    .get("created_at")
                    .and_then(Value::as_str)
                    .map(str::to_owned);
                let key = s
                    .sort
                    .and_then(|k| v.get(k).and_then(Value::as_str).map(str::to_owned))
                    .or_else(|| created.clone())
                    .unwrap_or_default();
                Some((
                    key,
                    HrGenericRecord {
                        id,
                        person_id: person,
                        values,
                        created_at: created,
                        pending_sync: sync.pending,
                        sync_error: sync.error,
                    },
                ))
            })
            .collect();
        out.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.id.cmp(&b.1.id)));
        Ok(out.into_iter().map(|(_, r)| r).collect())
    }

    /// Adds (empty id) or changes a record of `kind`, checked against its
    /// schema; queued. A kind the server never changes takes no edit.
    /// Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`no_kind`, `missing_answers`, `too_long`, `bad_date`,
    /// `bad_number`, `bad_status`, `bad_email`, `bad_person`,
    /// `not_found`, `not_allowed`).
    pub fn hr_save_record(
        &self,
        kind: &str,
        id: &str,
        person_id: Option<&str>,
        values: &[HrFieldValue],
    ) -> Result<String> {
        let (index, schema) = spec(kind)?;
        let k = Kind::More(index);
        let member = self.hr_writer(k)?;
        if schema.insert_only && !id.is_empty() {
            return Err(invalid("not_allowed"));
        }
        let id = self.hr_id(k, &member.organization_id, id)?;
        let mut fields = Map::new();
        if schema.of_person {
            let p = person_id.ok_or_else(|| invalid("bad_person"))?;
            if !self.hr_people()?.iter().any(|x| x.id == p) {
                return Err(invalid("bad_person"));
            }
            fields.insert("employee_id".into(), Value::String(p.to_owned()));
        }
        for x in schema.fields {
            let raw = values
                .iter()
                .find(|v| v.key == x.key)
                .map(|v| v.value.as_str());
            fields.insert(x.key.into(), checked(x, raw)?);
        }
        if schema.kind == "onboarding_task" {
            let done = fields.get("completed") == Some(&Value::Bool(true));
            let was = self
                .db()
                .record(k, &member.organization_id, &id)?
                .and_then(|v| v.get("completed_at").cloned())
                .filter(|v| !v.is_null());
            fields.insert(
                "completed_at".into(),
                if done {
                    was.unwrap_or_else(|| Value::String(now_rfc3339()))
                } else {
                    Value::Null
                },
            );
        }
        self.hr_put(k, &member.organization_id, &id, Value::Object(fields))?;
        Ok(id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_kind_reads_its_columns_and_titles_by_a_field() {
        for s in SPECS {
            assert!(s.fields.iter().any(|x| x.key == s.title), "{}", s.kind);
            assert!(s.columns().starts_with("id,"));
        }
        assert!(
            spec("compensation")
                .unwrap()
                .1
                .columns()
                .contains("base_salary:base_salary::text")
        );
        assert_eq!(hr_record_specs().len(), SPECS.len());
    }

    #[test]
    fn values_are_checked_as_the_server_would() {
        let money = f("base_salary", Field::Money, true);
        assert_eq!(
            checked(&money, Some("62 400.5")).unwrap(),
            Value::String("62400.50".into())
        );
        assert!(checked(&money, Some("-1")).is_err());
        assert!(checked(&money, Some("1.234")).is_err());
        assert!(checked(&money, None).is_err());
        let rating = f("rating", Field::Choice(&["meets"]), false);
        assert!(checked(&rating, Some("great")).is_err());
        assert_eq!(checked(&rating, None).unwrap(), Value::Null);
        let lines = f("requirements", Field::Lines, false);
        assert_eq!(
            checked(&lines, Some("First aid\n\n  Driver’s licence ")).unwrap(),
            serde_json::json!(["First aid", "Driver’s licence"])
        );
        let date = f("expiry_date", Field::Date, true);
        assert!(checked(&date, Some("2026-02-30")).is_err());
        assert_eq!(
            as_words(
                &Value::String("2026-12-01T00:00:00+00:00".into()),
                Field::Date
            )
            .as_deref(),
            Some("2026-12-01")
        );
    }
}

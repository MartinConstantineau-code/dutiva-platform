//! Dutiva HR's export, support and the Advisor's memory (ADR-0020).
//!
//! **Export** (decision 9, self-serve): everything the member may read in
//! the active organization, as the device holds it, in one JSON document:
//! the records of every kind, the documents with their versions, the
//! memory, and the Advisor conversations kept on this device (ADR-0018,
//! decision 6: the export carries them).
//!
//! **Support**: a request to Dutiva through `create-support-ticket`, its
//! reference back. Help is offered, never required.
//!
//! **Memory**: the facts the Advisor keeps about a person, a case or a
//! conversation (`hr_advisor_memory_facts`). A fact the Advisor proposed
//! stays inferred until an owner or admin confirms it (AGENTS.md rule 4);
//! confirming, correcting and forgetting each leave an audit line, as the
//! web's do; a fact under legal hold is not forgotten here.

use serde_json::{Map, Value, json};
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::error::{CoreError, Result};
use crate::hr_work::{Kind, invalid, required};

/// One fact the Advisor keeps.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrMemoryFact {
    /// Its id.
    pub id: String,
    /// `person`, `case` or `thread`.
    pub scope: String,
    /// The person's, case's or conversation's id.
    pub entity_id: String,
    /// Its category (`employment`, `compensation`, `matter`…).
    pub category: String,
    /// The fact, in the member's language.
    pub statement: String,
    /// A person confirmed it (else the Advisor inferred it).
    pub confirmed: bool,
    /// `proposed`, `needs_review`, `confirmed`…
    pub status: Option<String>,
    /// Where it came from (`chat`, `document`, `manual`…).
    pub source: String,
    /// When it was learned (RFC 3339).
    pub learned_at: Option<String>,
    /// It is sensitive.
    pub sensitive: bool,
    /// When a legal hold was placed on it (RFC 3339): held, it cannot be
    /// forgotten.
    pub legal_hold_since: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

/// A support request's receipt.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTicket {
    /// Its reference, to quote.
    pub reference: String,
    /// Its status.
    pub status: String,
}

fn s(v: &Value, k: &str) -> Option<String> {
    v.get(k).and_then(Value::as_str).map(str::to_owned)
}

const TICKET_CATEGORIES: [&str; 10] = [
    "account_access",
    "billing",
    "technical",
    "product_question",
    "privacy",
    "security",
    "accessibility",
    "complaint",
    "sales",
    "other",
];

impl Core {
    /// Everything the member may read in the active organization, as one
    /// JSON document (offline: the device's copy).
    ///
    /// # Errors
    /// `InvalidHr("no_organization")`; a store failure.
    pub fn hr_export(&self) -> Result<String> {
        let m = self
            .hr_active_membership()?
            .ok_or_else(|| invalid("no_organization"))?;
        let mut records = Map::new();
        for kind in Kind::exported() {
            if self.hr_reader(kind)?.is_none() {
                continue;
            }
            let rows: Vec<Value> = self
                .db()
                .records(kind, &m.organization_id)?
                .into_iter()
                .map(|(v, _)| v)
                .collect();
            if !rows.is_empty() {
                records.insert(kind.code().to_owned(), Value::Array(rows));
            }
        }
        let doc = json!({
            "format": "dutiva-hr-export@1",
            "exported_at": now_rfc3339(),
            "exported_by": self.signed_in_email()?,
            "organization": { "id": m.organization_id, "name": m.organization_name },
            "records": records,
        });
        Ok(serde_json::to_string_pretty(&doc)?)
    }

    /// Asks Dutiva for help (online). Returns the request's reference.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_title`, `blank_note`, `too_long`,
    /// `bad_category`); `Offline`, `Rejected("rate_limited")`, `Server`.
    pub fn hr_support_request(
        &self,
        category: &str,
        subject: &str,
        description: &str,
        lang: &str,
    ) -> Result<HrTicket> {
        if !TICKET_CATEGORIES.contains(&category) {
            return Err(invalid("bad_category"));
        }
        let subject = required(subject, 200, "blank_title")?;
        let description = required(description, 20_000, "blank_note")?;
        let workspace = self.hr_active_membership()?.map(|m| m.organization_id);
        let body = json!({
            "category": category, "subject": subject, "description": description,
            "language": if lang == "fr" { "fr" } else { "en" },
            "workspace_id": workspace, "preferred_response_method": "email",
        });
        let mut session = self.fresh_session()?;
        let answer = std::cell::RefCell::new(Value::Null);
        if let Some(code) = self.with_renewal(&mut session, |t| {
            *answer.borrow_mut() = self
                .remote
                .call_function(t, "create-support-ticket", &body)?;
            Ok(())
        })? {
            return Err(CoreError::Rejected(code));
        }
        let a = answer.into_inner();
        let data = a.get("data").cloned().unwrap_or(a);
        Ok(HrTicket {
            reference: s(&data, "public_reference")
                .or_else(|| s(&data, "id"))
                .ok_or_else(|| CoreError::Server("ticket_no_reference".into()))?,
            status: s(&data, "status").unwrap_or_else(|| "new".into()),
        })
    }

    /// The Advisor's facts, for one person, case or conversation when
    /// given; forgotten ones are gone (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_memory_facts(
        &self,
        scope: Option<&str>,
        entity_id: Option<&str>,
        lang: &str,
    ) -> Result<Vec<HrMemoryFact>> {
        let Some(m) = self.hr_reader(Kind::MemoryFact)? else {
            return Ok(Vec::new());
        };
        let mut facts: Vec<HrMemoryFact> = self
            .db()
            .records(Kind::MemoryFact, &m.organization_id)?
            .into_iter()
            .filter(|(v, _)| v.get("forgotten_at").is_none_or(Value::is_null))
            .filter(|(v, _)| scope.is_none_or(|x| s(v, "scope").as_deref() == Some(x)))
            .filter(|(v, _)| entity_id.is_none_or(|x| s(v, "entity_id").as_deref() == Some(x)))
            .filter_map(|(v, sync)| {
                Some(HrMemoryFact {
                    id: s(&v, "id")?,
                    scope: s(&v, "scope").unwrap_or_default(),
                    entity_id: s(&v, "entity_id").unwrap_or_default(),
                    category: s(&v, "category").unwrap_or_default(),
                    statement: if lang == "fr" {
                        s(&v, "statement_fr").or_else(|| s(&v, "statement_en"))
                    } else {
                        s(&v, "statement_en")
                    }
                    .unwrap_or_default(),
                    confirmed: s(&v, "confidence").as_deref() == Some("confirmed"),
                    status: s(&v, "status"),
                    source: s(&v, "source_type").unwrap_or_default(),
                    learned_at: s(&v, "learned_at"),
                    sensitive: v.get("sensitive").and_then(Value::as_bool).unwrap_or(false),
                    legal_hold_since: s(&v, "legal_hold_placed_at"),
                    pending_sync: sync.pending,
                    sync_error: sync.error,
                })
            })
            .collect();
        facts.sort_by(|a, b| {
            u8::from(a.confirmed)
                .cmp(&u8::from(b.confirmed))
                .then_with(|| b.learned_at.cmp(&a.learned_at))
        });
        Ok(facts)
    }

    fn memory_change(&self, id: &str, action: &str, fields: Value) -> Result<()> {
        let m = self.hr_writer(Kind::MemoryFact)?;
        let org = &m.organization_id;
        let fact = self
            .db()
            .record(Kind::MemoryFact, org, id)?
            .filter(|v| v.get("forgotten_at").is_none_or(Value::is_null))
            .ok_or_else(|| invalid("not_found"))?;
        if action == "forget"
            && fact
                .get("legal_hold_placed_at")
                .is_some_and(|x| !x.is_null())
        {
            return Err(invalid("legal_hold"));
        }
        let mut fields = fields;
        fields["updated_at"] = Value::String(now_rfc3339());
        self.hr_put(Kind::MemoryFact, org, id, fields.clone())?;
        let en = fields
            .get("statement_en")
            .and_then(Value::as_str)
            .map(str::to_owned)
            .or_else(|| s(&fact, "statement_en"))
            .unwrap_or_default();
        let fr = fields
            .get("statement_fr")
            .and_then(Value::as_str)
            .map(str::to_owned)
            .or_else(|| s(&fact, "statement_fr"))
            .unwrap_or_default();
        self.hr_put(
            Kind::MemoryAudit,
            org,
            &Uuid::new_v4().to_string(),
            json!({
                "fact_id": id, "actor_user_id": self.signed_in_user_id(), "action": action,
                "statement_en": en, "statement_fr": fr,
            }),
        )
    }

    /// Confirms a fact the Advisor inferred (queued).
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `not_allowed`).
    pub fn hr_confirm_memory(&self, id: &str) -> Result<()> {
        self.memory_change(
            id,
            "confirm",
            json!({ "confidence": "confirmed", "confirmed_at": now_rfc3339(), "status": "confirmed" }),
        )
    }

    /// Corrects a fact's words (queued); the same words in both languages,
    /// as the web corrects one.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_note`, `too_long`, `not_found`, `not_allowed`).
    pub fn hr_correct_memory(&self, id: &str, statement: &str) -> Result<()> {
        let words = required(statement, 2000, "blank_note")?;
        self.memory_change(
            id,
            "correct",
            json!({ "statement_en": words, "statement_fr": words }),
        )
    }

    /// Forgets a fact (queued): the Advisor no longer reads it.
    ///
    /// # Errors
    /// `InvalidHr` (`legal_hold`, `not_found`, `not_allowed`).
    pub fn hr_forget_memory(&self, id: &str) -> Result<()> {
        self.memory_change(
            id,
            "forget",
            json!({ "forgotten_at": now_rfc3339(), "status": "removed", "advisor_usable": false }),
        )
    }
}

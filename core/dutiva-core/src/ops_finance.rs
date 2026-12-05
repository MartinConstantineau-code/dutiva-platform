//! Ops's finance module (ADR-0023; `MODULES.md`, Finance): the capital
//! record (entities, parties, accounts and movements, holdings, deals,
//! commitments and capital calls, the decision journal), on `ops.rs`'s
//! outbox. A record of decisions and events, not a general ledger.
//!
//! - Every amount is an exact decimal beside its ISO 4217 currency
//!   ([`crate::ops::ops_money`], [`crate::ops::ops_currency`]); a movement
//!   is in its account's currency and a call in its commitment's
//!   (`wrong_currency`); a currency with rows in it doesn't change
//!   (`currency_fixed`).
//! - The holdings tree has no cycle (`entity_cycle`).
//! - A deal runs `sourcing → diligence → negotiation → agreement → closed
//!   | passed`; closed and passed are final (`terminal_stage`).
//! - A commitment's `called` is never set by hand: it is the sum of its
//!   received calls, computed here as the server's ledger keeps it, and a
//!   call that would pass `committed` is refused (`over_committed`). A
//!   call runs `scheduled → notified → received | cancelled`; received may
//!   be taken back; cancelled is final; `received_at` is set exactly when
//!   received.

use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

#[cfg(test)]
use crate::api::Core;
use crate::error::Result;
use crate::ops::{
    Kind, OpsCoreRef, OpsSign, OpsSyncState, day, day_opt, day_text, decimal, invalid, money_opt,
    one_of_or, ops_currency, ops_money, percent, plausible_email, required, shares, text, today,
};

pub use dutiva_types::ops::OpsAccountBalance;

const DEAL_STAGES: [&str; 6] = [
    "sourcing",
    "diligence",
    "negotiation",
    "agreement",
    "closed",
    "passed",
];
const CALL_STATUSES: [&str; 4] = ["scheduled", "notified", "received", "cancelled"];

/// An entity (`finance_entities`), reached by finance or governance.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsEntity {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its legal name.
    pub legal_name: String,
    /// `corp`, `trust`, `partnership`, `other`.
    pub legal_form: String,
    /// Where it is constituted.
    pub jurisdiction: String,
    /// The entity that holds it.
    pub parent_entity_id: Option<String>,
    /// How much of it the parent holds (0 to 100).
    pub ownership_pct: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A party (`finance_parties`): a counterparty, investor, lender or vendor.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsParty {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// `contact`, `company`, `investor`, `lender`, `vendor`.
    #[serde(rename = "type")]
    pub party_type: String,
    /// Who to reach there.
    pub contact_name: String,
    /// Their email.
    pub contact_email: String,
    /// Their phone.
    pub contact_phone: String,
    /// The CRM company it is (a soft link).
    pub crm_company_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// An account (`finance_accounts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsAccount {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity it belongs to.
    pub entity_id: String,
    /// Its name.
    pub name: String,
    /// `bank`, `credit`, `investment`, `cash`.
    pub kind: String,
    /// Its currency (ISO 4217).
    pub currency: String,
    /// Where it is held.
    pub institution: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A movement on an account (`finance_movements`): signed, in the
/// account's currency.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsMovement {
    /// Its id (empty for a new one).
    pub id: String,
    /// The account.
    pub account_id: String,
    /// The amount, an exact signed decimal (`-120.50`), never zero.
    pub amount: String,
    /// The account's currency (blank: the account's).
    pub currency: String,
    /// `deposit`, `withdrawal`, `transfer`, `fee`, `interest`,
    /// `contribution`, `distribution`, `other`.
    pub kind: String,
    /// The day it was booked (`YYYY-MM-DD`; today when blank).
    pub booked_at: Option<String>,
    /// A memo.
    pub memo: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A holding (`finance_holdings`): what an entity holds; its position's
/// amounts are exact decimals.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsHolding {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity holding it.
    pub entity_id: String,
    /// Who it is held in or with.
    pub party_id: Option<String>,
    /// `equity`, `debt`, `fund`, `property`, `other`.
    pub kind: String,
    /// How many units (four places at most).
    #[serde(skip)]
    pub quantity: Option<String>,
    /// What it cost, exact.
    #[serde(skip)]
    pub cost: Option<String>,
    /// What it is worth, exact, as of `as_of`.
    #[serde(skip)]
    pub value: Option<String>,
    /// The cost's and value's currency.
    #[serde(skip)]
    pub currency: String,
    /// The day the value was read.
    #[serde(skip)]
    pub as_of: Option<String>,
    /// The deal that produced it.
    pub source_deal_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A deal (`finance_deals`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsDeal {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity it is for.
    pub entity_id: String,
    /// What it is.
    pub title: String,
    /// `acquisition`, `investment`, `divestiture`, `financing`, `other`.
    pub kind: String,
    /// `sourcing`, `diligence`, `negotiation`, `agreement`, `closed`,
    /// `passed`.
    pub stage: String,
    /// The other side.
    pub counterparty_party_id: Option<String>,
    /// Its value, exact.
    pub value: Option<String>,
    /// The value's currency.
    pub currency: String,
    /// When it is meant to close.
    pub target_date: Option<String>,
    /// Who owns it.
    pub owner_member_id: Option<String>,
    /// Notes in English.
    pub notes_en: String,
    /// Notes in French.
    pub notes_fr: String,
    /// The holding its close produced.
    pub holding_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A commitment (`finance_commitments`): a party's promise of capital.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsCommitment {
    /// Its id (empty for a new one).
    pub id: String,
    /// The party committing.
    pub party_id: String,
    /// The entity committed to.
    pub entity_id: String,
    /// How much, exact.
    pub committed: String,
    /// How much has been received: the sum of its received calls, never
    /// typed.
    pub called: String,
    /// The currency.
    pub currency: String,
    /// The next call's day.
    pub next_call_date: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A capital call (`finance_capital_calls`), in its commitment's currency.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsCapitalCall {
    /// Its id (empty for a new one).
    pub id: String,
    /// The commitment called.
    pub commitment_id: String,
    /// `scheduled`, `notified`, `received`, `cancelled`.
    pub status: String,
    /// How much, exact, more than zero.
    pub amount: String,
    /// The commitment's currency (blank: the commitment's).
    pub currency: String,
    /// When it is due (`YYYY-MM-DD`).
    pub due_date: String,
    /// Its reference.
    pub reference: String,
    /// The day it was received (set exactly when received).
    pub received_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A decision journal entry (`finance_decisions`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsFinanceDecision {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity it concerns.
    pub entity_id: Option<String>,
    /// The deal it concerns.
    pub deal_id: Option<String>,
    /// What was decided.
    pub title: String,
    /// Why, in English.
    pub body_en: String,
    /// Why, in French.
    pub body_fr: String,
    /// The day it was decided (today when blank).
    pub decided_at: Option<String>,
    /// Who wrote it.
    pub author_member_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A call's move: cancelled is final; received may be taken back.
fn call_moves(from: &str, to: &str) -> bool {
    from == to || from != "cancelled"
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // transitional Core implementations
impl OpsCoreRef<'_> {
    /// The entities, by legal name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_entities(&self) -> Result<Vec<OpsEntity>> {
        let mut out = self.ops_list(Kind::Entity, |e: &mut OpsEntity, s| e.sync = s)?;
        out.sort_by_key(|e| e.legal_name.to_lowercase());
        Ok(out)
    }

    /// Saves an entity (offline, queued); its parent never makes a cycle.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_name`, `too_long`, `bad_kind`,
    /// `entity_cycle`, `bad_percent`, `not_found`).
    pub(crate) fn ops_save_entity(&self, e: &OpsEntity) -> Result<String> {
        self.ops_writes(Kind::Entity)?;
        let parent = self.ops_ref(Kind::Entity, e.parent_entity_id.as_deref())?;
        if let Value::String(p) = &parent {
            let me = e.id.trim();
            let all = self.ops_entities()?;
            let mut at = Some(p.clone());
            let mut hops = 0;
            while let Some(id) = at {
                if id == me || hops > all.len() {
                    return Err(invalid("entity_cycle"));
                }
                hops += 1;
                at = all
                    .iter()
                    .find(|x| x.id == id)
                    .and_then(|x| x.parent_entity_id.clone());
            }
        }
        self.ops_save(
            Kind::Entity,
            &e.id,
            json!({
                "legal_name": required(&e.legal_name, 300, "blank_name")?,
                "legal_form": one_of_or(&e.legal_form, "corp",
                    &["corp", "trust", "partnership", "other"], "bad_kind")?,
                "jurisdiction": text(&e.jurisdiction, 100)?,
                "parent_entity_id": parent,
                "ownership_pct": percent(e.ownership_pct.as_deref())?,
            }),
        )
    }

    /// The parties, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_parties(&self) -> Result<Vec<OpsParty>> {
        let mut out = self.ops_list(Kind::Party, |p: &mut OpsParty, s| p.sync = s)?;
        out.sort_by_key(|p| p.name.to_lowercase());
        Ok(out)
    }

    /// Saves a party (offline, queued). Its CRM company, when the member
    /// reaches relationships, must be stored here.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_name`, `too_long`, `bad_type`,
    /// `bad_email`, `not_found`).
    pub(crate) fn ops_save_party(&self, p: &OpsParty) -> Result<String> {
        self.ops_writes(Kind::Party)?;
        let email = text(&p.contact_email, 254)?.to_lowercase();
        if !email.is_empty() && !plausible_email(&email) {
            return Err(invalid("bad_email"));
        }
        let company = if self.ops_reaches(Kind::Company)? {
            self.ops_ref(Kind::Company, p.crm_company_id.as_deref())?
        } else {
            crate::ops::optional_id(p.crm_company_id.as_deref())?
        };
        self.ops_save(
            Kind::Party,
            &p.id,
            json!({
                "name": required(&p.name, 300, "blank_name")?,
                "type": one_of_or(&p.party_type, "company",
                    &["contact", "company", "investor", "lender", "vendor"], "bad_type")?,
                "contact_name": text(&p.contact_name, 200)?, "contact_email": email,
                "contact_phone": text(&p.contact_phone, 40)?, "crm_company_id": company,
            }),
        )
    }

    /// The accounts, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_accounts(&self) -> Result<Vec<OpsAccount>> {
        let mut out = self.ops_list(Kind::Account, |a: &mut OpsAccount, s| a.sync = s)?;
        out.sort_by_key(|a| a.name.to_lowercase());
        Ok(out)
    }

    /// Saves an account (offline, queued); its currency is fixed once it
    /// has movements.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `blank_name`, `too_long`,
    /// `bad_kind`, `bad_currency`, `currency_fixed`, `not_found`).
    pub(crate) fn ops_save_account(&self, a: &OpsAccount) -> Result<String> {
        self.ops_writes(Kind::Account)?;
        let entity = self.ops_ref_required(Kind::Entity, &a.entity_id, "no_entity")?;
        let currency = ops_currency(&a.currency)?;
        if !a.id.trim().is_empty() {
            let before: OpsAccount = self.ops_get(Kind::Account, &a.id)?;
            if before.currency != currency
                && self
                    .ops_movements()?
                    .iter()
                    .any(|m| m.account_id == before.id)
            {
                return Err(invalid("currency_fixed"));
            }
        }
        self.ops_save(
            Kind::Account,
            &a.id,
            json!({
                "entity_id": entity, "name": required(&a.name, 200, "blank_name")?,
                "kind": one_of_or(&a.kind, "bank", &["bank", "credit", "investment", "cash"], "bad_kind")?,
                "currency": currency, "institution": text(&a.institution, 200)?,
            }),
        )
    }

    /// The movements, latest booked first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_movements(&self) -> Result<Vec<OpsMovement>> {
        let mut out = self.ops_list(Kind::Movement, |m: &mut OpsMovement, s| m.sync = s)?;
        out.sort_by(|a, b| {
            b.booked_at
                .cmp(&a.booked_at)
                .then_with(|| b.created_at.cmp(&a.created_at))
        });
        Ok(out)
    }

    /// Books a movement (offline, queued): signed, never zero, in its
    /// account's currency.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_account`, `bad_amount`,
    /// `bad_currency`, `wrong_currency`, `bad_kind`, `bad_date`,
    /// `too_long`, `not_found`).
    pub(crate) fn ops_save_movement(&self, m: &OpsMovement) -> Result<String> {
        self.ops_writes(Kind::Movement)?;
        let account_id = self.ops_ref_required(Kind::Account, &m.account_id, "no_account")?;
        let account: OpsAccount = self.ops_get(Kind::Account, &account_id)?;
        let currency = if m.currency.trim().is_empty() {
            account.currency.clone()
        } else {
            ops_currency(&m.currency)?
        };
        if currency != account.currency {
            return Err(invalid("wrong_currency"));
        }
        self.ops_save(
            Kind::Movement,
            &m.id,
            json!({
                "account_id": account_id,
                "amount": ops_money(&m.amount, OpsSign::NonZero)?,
                "currency": currency,
                "kind": one_of_or(&m.kind, "other", &["deposit", "withdrawal", "transfer", "fee",
                    "interest", "contribution", "distribution", "other"], "bad_kind")?,
                "booked_at": day_opt(m.booked_at.as_deref())?.unwrap_or_else(|| day_text(today())),
                "memo": text(&m.memo, 1000)?,
            }),
        )
    }

    /// An account's balance: the exact sum of its stored movements, in its
    /// currency (offline). A record, not a ledger: what was booked here.
    ///
    /// # Errors
    /// `InvalidOps("not_found")`; a store failure.
    pub(crate) fn ops_account_balance(&self, account_id: &str) -> Result<String> {
        let a: OpsAccount = self.ops_get(Kind::Account, account_id)?;
        let sum: Decimal = self
            .ops_movements()?
            .iter()
            .filter(|m| m.account_id == a.id)
            .map(|m| decimal(Some(&m.amount)))
            .sum();
        Ok(crate::money::to_wire(sum))
    }

    /// Every account's balance at once (offline): the exact sum of each
    /// one's stored movements, in its currency, for each account the member
    /// reaches.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_account_balances(&self) -> Result<Vec<OpsAccountBalance>> {
        let movements = self.ops_movements()?;
        Ok(self
            .ops_accounts()?
            .into_iter()
            .map(|a| {
                let sum: Decimal = movements
                    .iter()
                    .filter(|m| m.account_id == a.id)
                    .map(|m| decimal(Some(&m.amount)))
                    .sum();
                OpsAccountBalance {
                    account_id: a.id,
                    balance: crate::money::to_wire(sum),
                    currency: a.currency,
                }
            })
            .collect())
    }

    /// The holdings (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_holdings(&self) -> Result<Vec<OpsHolding>> {
        Ok(self
            .ops_rows(Kind::Holding)?
            .into_iter()
            .filter_map(|(v, s)| {
                let mut h: OpsHolding = serde_json::from_value(v.clone()).ok()?;
                let p = &v["position"];
                let get = |k: &str| p[k].as_str().map(str::to_owned);
                h.quantity = get("quantity");
                h.cost = get("cost");
                h.value = get("value");
                h.currency = get("currency").unwrap_or_default();
                h.as_of = get("as_of");
                h.sync = s;
                Some(h)
            })
            .collect())
    }

    /// Saves a holding (offline, queued); its position's amounts exact.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `bad_kind`, `bad_number`,
    /// `bad_amount`, `bad_currency`, `bad_date`, `not_found`).
    pub(crate) fn ops_save_holding(&self, h: &OpsHolding) -> Result<String> {
        self.ops_writes(Kind::Holding)?;
        let quantity = h
            .quantity
            .as_deref()
            .filter(|q| !q.trim().is_empty())
            .map(shares)
            .transpose()?;
        self.ops_save(
            Kind::Holding,
            &h.id,
            json!({
                "entity_id": self.ops_ref_required(Kind::Entity, &h.entity_id, "no_entity")?,
                "party_id": self.ops_ref(Kind::Party, h.party_id.as_deref())?,
                "kind": one_of_or(&h.kind, "equity", &["equity", "debt", "fund", "property", "other"], "bad_kind")?,
                "position": {
                    "quantity": quantity,
                    "cost": money_opt(h.cost.as_deref(), OpsSign::NonNegative)?,
                    "value": money_opt(h.value.as_deref(), OpsSign::NonNegative)?,
                    "currency": ops_currency(&h.currency)?,
                    "as_of": day_opt(h.as_of.as_deref())?,
                },
                "source_deal_id": self.ops_ref(Kind::Deal, h.source_deal_id.as_deref())?,
            }),
        )
    }

    /// The deals, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_deals(&self) -> Result<Vec<OpsDeal>> {
        let mut out = self.ops_list(Kind::Deal, |d: &mut OpsDeal, s| d.sync = s)?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Saves a deal (offline, queued): its stage moves among the open ones
    /// or to `closed` or `passed`, which stay.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_entity`, `blank_title`,
    /// `too_long`, `bad_kind`, `bad_stage`, `terminal_stage`,
    /// `bad_amount`, `bad_currency`, `bad_date`, `bad_member`,
    /// `not_found`).
    pub(crate) fn ops_save_deal(&self, d: &OpsDeal) -> Result<String> {
        self.ops_writes(Kind::Deal)?;
        let stage = one_of_or(&d.stage, "sourcing", &DEAL_STAGES, "bad_stage")?;
        if !d.id.trim().is_empty() {
            let before: OpsDeal = self.ops_get(Kind::Deal, &d.id)?;
            if matches!(before.stage.as_str(), "closed" | "passed") && before.stage != stage {
                return Err(invalid("terminal_stage"));
            }
        }
        self.ops_save(
            Kind::Deal,
            &d.id,
            json!({
                "entity_id": self.ops_ref_required(Kind::Entity, &d.entity_id, "no_entity")?,
                "title": required(&d.title, 300, "blank_title")?,
                "kind": one_of_or(&d.kind, "investment", &["acquisition", "investment",
                    "divestiture", "financing", "other"], "bad_kind")?,
                "stage": stage,
                "counterparty_party_id": self.ops_ref(Kind::Party, d.counterparty_party_id.as_deref())?,
                "value": money_opt(d.value.as_deref(), OpsSign::NonNegative)?,
                "currency": ops_currency(&d.currency)?,
                "target_date": day_opt(d.target_date.as_deref())?,
                "owner_member_id": self.ops_member_ref(d.owner_member_id.as_deref())?,
                "notes_en": text(&d.notes_en, 20000)?, "notes_fr": text(&d.notes_fr, 20000)?,
                "holding_id": self.ops_ref(Kind::Holding, d.holding_id.as_deref())?,
            }),
        )
    }

    /// The commitments, each with `called` the exact sum of its received
    /// calls (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_commitments(&self) -> Result<Vec<OpsCommitment>> {
        let calls = self.ops_capital_calls()?;
        let mut out = self.ops_list(Kind::Commitment, |c: &mut OpsCommitment, s| c.sync = s)?;
        for c in &mut out {
            c.called = crate::money::to_wire(received(&calls, &c.id, ""));
        }
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Saves a commitment (offline, queued). `called` is never sent; the
    /// commitment can't drop below what has been received, nor change
    /// currency once called.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_party`, `no_entity`, `bad_amount`,
    /// `bad_currency`, `over_committed`, `currency_fixed`, `bad_date`,
    /// `not_found`).
    pub(crate) fn ops_save_commitment(&self, c: &OpsCommitment) -> Result<String> {
        self.ops_writes(Kind::Commitment)?;
        let committed = ops_money(&c.committed, OpsSign::NonNegative)?;
        let currency = ops_currency(&c.currency)?;
        if !c.id.trim().is_empty() {
            let before: OpsCommitment = self.ops_get(Kind::Commitment, &c.id)?;
            let calls = self.ops_capital_calls()?;
            if decimal(Some(&committed)) < received(&calls, &before.id, "") {
                return Err(invalid("over_committed"));
            }
            if before.currency != currency && calls.iter().any(|x| x.commitment_id == before.id) {
                return Err(invalid("currency_fixed"));
            }
        }
        self.ops_save(
            Kind::Commitment,
            &c.id,
            json!({
                "party_id": self.ops_ref_required(Kind::Party, &c.party_id, "no_party")?,
                "entity_id": self.ops_ref_required(Kind::Entity, &c.entity_id, "no_entity")?,
                "committed": committed, "currency": currency,
                "next_call_date": day_opt(c.next_call_date.as_deref())?,
            }),
        )
    }

    /// The capital calls, by due day (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_capital_calls(&self) -> Result<Vec<OpsCapitalCall>> {
        let mut out = self.ops_list(Kind::CapitalCall, |c: &mut OpsCapitalCall, s| c.sync = s)?;
        out.sort_by(|a, b| a.due_date.cmp(&b.due_date));
        Ok(out)
    }

    /// Saves a capital call (offline, queued) in its commitment's currency;
    /// received, it is dated and counts toward `called`, which may not pass
    /// `committed`.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `no_commitment`, `bad_status`,
    /// `bad_amount`, `bad_currency`, `wrong_currency`, `bad_date`,
    /// `over_committed`, `too_long`, `not_found`).
    pub(crate) fn ops_save_capital_call(&self, c: &OpsCapitalCall) -> Result<String> {
        self.ops_writes(Kind::CapitalCall)?;
        let commitment_id =
            self.ops_ref_required(Kind::Commitment, &c.commitment_id, "no_commitment")?;
        let commitment: OpsCommitment = self.ops_get(Kind::Commitment, &commitment_id)?;
        let status = one_of_or(&c.status, "scheduled", &CALL_STATUSES, "bad_status")?;
        let before: Option<OpsCapitalCall> = if c.id.trim().is_empty() {
            None
        } else {
            Some(self.ops_get(Kind::CapitalCall, &c.id)?)
        };
        match &before {
            Some(b) if !call_moves(&b.status, &status) => return Err(invalid("bad_status")),
            None if status == "cancelled" => return Err(invalid("bad_status")),
            _ => {}
        }
        let amount = ops_money(&c.amount, OpsSign::Positive)?;
        let currency = if c.currency.trim().is_empty() {
            commitment.currency.clone()
        } else {
            ops_currency(&c.currency)?
        };
        if currency != commitment.currency {
            return Err(invalid("wrong_currency"));
        }
        let due = day(Some(&c.due_date))?.ok_or_else(|| invalid("bad_date"))?;
        let received_at = if status == "received" {
            Some(
                day_opt(c.received_at.as_deref())?
                    .or_else(|| before.as_ref().and_then(|b| b.received_at.clone()))
                    .unwrap_or_else(|| day_text(today())),
            )
        } else {
            None
        };
        if status == "received" {
            let others = received(&self.ops_capital_calls()?, &commitment.id, c.id.trim());
            if others + decimal(Some(&amount)) > decimal(Some(&commitment.committed)) {
                return Err(invalid("over_committed"));
            }
        }
        self.ops_save(
            Kind::CapitalCall,
            &c.id,
            json!({
                "commitment_id": commitment_id, "status": status, "amount": amount,
                "currency": currency, "due_date": day_text(due),
                "reference": text(&c.reference, 200)?, "received_at": received_at,
            }),
        )
    }

    /// The decision journal, latest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_finance_decisions(&self) -> Result<Vec<OpsFinanceDecision>> {
        let mut out = self.ops_list(Kind::FinanceDecision, |d: &mut OpsFinanceDecision, s| {
            d.sync = s;
        })?;
        out.sort_by(|a, b| b.decided_at.cmp(&a.decided_at));
        Ok(out)
    }

    /// Writes a decision journal entry (offline, queued), in the member's
    /// own words.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`, `bad_date`,
    /// `not_found`).
    pub(crate) fn ops_save_finance_decision(&self, d: &OpsFinanceDecision) -> Result<String> {
        self.ops_writes(Kind::FinanceDecision)?;
        let author = match d
            .author_member_id
            .as_deref()
            .filter(|v| !v.trim().is_empty())
        {
            Some(id) => self.ops_member_ref(Some(id))?,
            None => self.ops_my_member_id()?.map_or(Value::Null, Value::String),
        };
        self.ops_save(
            Kind::FinanceDecision,
            &d.id,
            json!({
                "entity_id": self.ops_ref(Kind::Entity, d.entity_id.as_deref())?,
                "deal_id": self.ops_ref(Kind::Deal, d.deal_id.as_deref())?,
                "title": required(&d.title, 300, "blank_title")?,
                "body_en": text(&d.body_en, 20000)?, "body_fr": text(&d.body_fr, 20000)?,
                "decided_at": day_opt(d.decided_at.as_deref())?.unwrap_or_else(|| day_text(today())),
                "author_member_id": author,
            }),
        )
    }
}

/// The exact sum of a commitment's received calls, leaving one call out.
fn received(calls: &[OpsCapitalCall], commitment: &str, except: &str) -> Decimal {
    calls
        .iter()
        .filter(|c| c.commitment_id == commitment && c.status == "received" && c.id != except)
        .map(|c| decimal(Some(&c.amount)))
        .sum()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ops::testkit::*;

    fn entity(core: &Core, name: &str, parent: Option<&str>) -> String {
        core.ops()
            .ops_save_entity(&OpsEntity {
                legal_name: name.into(),
                parent_entity_id: parent.map(str::to_owned),
                ..Default::default()
            })
            .unwrap()
    }

    #[test]
    fn the_holdings_tree_has_no_cycle() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let top = entity(&core, "Maple Holdings", None);
        let mid = entity(&core, "Maple Ops", Some(&top));
        let low = entity(&core, "Maple West", Some(&mid));
        let mut t: OpsEntity = core
            .ops()
            .ops_entities()
            .unwrap()
            .into_iter()
            .find(|e| e.id == top)
            .unwrap();
        t.parent_entity_id = Some(low.clone());
        assert_eq!(refused(core.ops().ops_save_entity(&t)), "entity_cycle");
        t.parent_entity_id = Some(top.clone());
        assert_eq!(refused(core.ops().ops_save_entity(&t)), "entity_cycle");
        t.parent_entity_id = None;
        t.ownership_pct = Some("100.001".into());
        assert_eq!(refused(core.ops().ops_save_entity(&t)), "bad_percent");
        t.ownership_pct = Some("62,5".into());
        core.ops().ops_save_entity(&t).unwrap();
        assert_eq!(
            core.ops()
                .ops_entities()
                .unwrap()
                .into_iter()
                .find(|e| e.id == top)
                .unwrap()
                .ownership_pct
                .as_deref(),
            Some("62.50")
        );
        // Children before parents on the device; the parent link follows the rows.
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(
            s.tables["finance_entities"][&low]["parent_entity_id"],
            json!(mid)
        );
    }

    #[test]
    fn a_movement_is_in_its_accounts_currency_and_balances_are_exact() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let e = entity(&core, "Maple", None);
        assert_eq!(
            refused(core.ops().ops_save_account(&OpsAccount {
                name: "x".into(),
                ..Default::default()
            })),
            "no_entity"
        );
        let acct = core
            .ops()
            .ops_save_account(&OpsAccount {
                entity_id: e.clone(),
                name: "US operating".into(),
                currency: "USD".into(),
                ..Default::default()
            })
            .unwrap();
        let mv = |amount: &str, currency: &str| OpsMovement {
            account_id: acct.clone(),
            amount: amount.into(),
            currency: currency.into(),
            ..Default::default()
        };
        assert_eq!(
            refused(core.ops().ops_save_movement(&mv("10", "CAD"))),
            "wrong_currency"
        );
        assert_eq!(
            refused(core.ops().ops_save_movement(&mv("0", ""))),
            "bad_amount"
        );
        assert_eq!(
            refused(core.ops().ops_save_movement(&mv("10.005", ""))),
            "bad_amount"
        );
        assert_eq!(
            refused(core.ops().ops_save_movement(&mv("10", "usdollars"))),
            "bad_currency"
        );
        core.ops().ops_save_movement(&mv("0.10", "")).unwrap();
        core.ops().ops_save_movement(&mv("0.20", "usd")).unwrap();
        core.ops().ops_save_movement(&mv("-0.05", "")).unwrap();
        // Exact: 0.1 + 0.2 − 0.05 is 0.25, never 0.25000000000000006.
        assert_eq!(core.ops().ops_account_balance(&acct).unwrap(), "0.25");
        let m = core.ops().ops_movements().unwrap().remove(0);
        assert_eq!(m.currency, "USD");
        assert!(m.booked_at.is_some());
        let mut a: OpsAccount = core.ops().ops_accounts().unwrap().remove(0);
        a.currency = "CAD".into();
        assert_eq!(refused(core.ops().ops_save_account(&a)), "currency_fixed");
        // As a member, finance is read only.
        let org = core
            .ops()
            .ops_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        become_(&core, &fake, &org, "member", &[], None);
        assert_eq!(
            refused(core.ops().ops_save_movement(&mv("1", ""))),
            "not_allowed"
        );
        assert_eq!(core.ops().ops_movements().unwrap().len(), 3);
    }

    #[test]
    #[allow(clippy::too_many_lines)]
    fn called_follows_the_received_calls_and_never_passes_committed() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let e = entity(&core, "Maple Fund I", None);
        let p = core
            .ops()
            .ops_save_party(&OpsParty {
                name: "Birch Capital".into(),
                party_type: "investor".into(),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_save_party(&OpsParty {
                name: "x".into(),
                party_type: "friend".into(),
                ..Default::default()
            })),
            "bad_type"
        );
        let c = core
            .ops()
            .ops_save_commitment(&OpsCommitment {
                party_id: p.clone(),
                entity_id: e.clone(),
                committed: "100000.00".into(),
                called: "99999".into(), // never sent, never kept
                ..Default::default()
            })
            .unwrap();
        assert_eq!(core.ops().ops_commitments().unwrap()[0].called, "0.00");
        let call = |amount: &str, status: &str| OpsCapitalCall {
            commitment_id: c.clone(),
            amount: amount.into(),
            status: status.into(),
            due_date: "2026-12-15".into(),
            ..Default::default()
        };
        assert_eq!(
            refused(core.ops().ops_save_capital_call(&OpsCapitalCall {
                currency: "USD".into(),
                ..call("10", "")
            })),
            "wrong_currency"
        );
        assert_eq!(
            refused(core.ops().ops_save_capital_call(&OpsCapitalCall {
                due_date: String::new(),
                ..call("10", "")
            })),
            "bad_date"
        );
        let first = core
            .ops()
            .ops_save_capital_call(&call("60000", ""))
            .unwrap();
        let second = core
            .ops()
            .ops_save_capital_call(&call("40000.01", "notified"))
            .unwrap();
        let mut one = core
            .ops()
            .ops_capital_calls()
            .unwrap()
            .into_iter()
            .find(|x| x.id == first)
            .unwrap();
        one.status = "received".into();
        core.ops().ops_save_capital_call(&one).unwrap();
        let one = core
            .ops()
            .ops_capital_calls()
            .unwrap()
            .into_iter()
            .find(|x| x.id == first)
            .unwrap();
        assert!(one.received_at.is_some());
        assert_eq!(core.ops().ops_commitments().unwrap()[0].called, "60000.00");
        let mut two = core
            .ops()
            .ops_capital_calls()
            .unwrap()
            .into_iter()
            .find(|x| x.id == second)
            .unwrap();
        two.status = "received".into();
        assert_eq!(
            refused(core.ops().ops_save_capital_call(&two)),
            "over_committed"
        );
        // A commitment can't drop under what came in.
        let mut com = core.ops().ops_commitments().unwrap().remove(0);
        com.committed = "50000".into();
        assert_eq!(
            refused(core.ops().ops_save_commitment(&com)),
            "over_committed"
        );
        // Taken back, it comes off; cancelled, it is final.
        let mut back = one.clone();
        back.status = "notified".into();
        core.ops().ops_save_capital_call(&back).unwrap();
        assert_eq!(core.ops().ops_commitments().unwrap()[0].called, "0.00");
        assert!(
            core.ops()
                .ops_capital_calls()
                .unwrap()
                .iter()
                .find(|x| x.id == first)
                .unwrap()
                .received_at
                .is_none()
        );
        two.status = "cancelled".into();
        core.ops().ops_save_capital_call(&two).unwrap();
        two.status = "scheduled".into();
        assert_eq!(
            refused(core.ops().ops_save_capital_call(&two)),
            "bad_status"
        );
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let sent = s
            .sent
            .iter()
            .find(|(t, _)| t == "finance_commitments")
            .unwrap();
        assert!(sent.1.get("called").is_none(), "called is the server's");
    }

    #[test]
    fn a_deal_closes_once_and_a_holding_keeps_exact_amounts() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let e = entity(&core, "Maple", None);
        let deal = core
            .ops()
            .ops_save_deal(&OpsDeal {
                entity_id: e.clone(),
                title: "Buy Birch".into(),
                kind: "acquisition".into(),
                value: Some("2500000".into()),
                ..Default::default()
            })
            .unwrap();
        let mut d = core.ops().ops_deals().unwrap().remove(0);
        assert_eq!(
            (d.stage.as_str(), d.value.as_deref(), d.currency.as_str()),
            ("sourcing", Some("2500000.00"), "CAD")
        );
        d.stage = "closed".into();
        core.ops().ops_save_deal(&d).unwrap();
        d.stage = "negotiation".into();
        assert_eq!(refused(core.ops().ops_save_deal(&d)), "terminal_stage");
        let h = core
            .ops()
            .ops_save_holding(&OpsHolding {
                entity_id: e.clone(),
                quantity: Some("1000.5".into()),
                cost: Some("2500000".into()),
                value: Some("2600000.10".into()),
                as_of: Some("2026-11-23".into()),
                source_deal_id: Some(deal.clone()),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_save_holding(&OpsHolding {
                entity_id: e.clone(),
                quantity: Some("1.00001".into()),
                ..Default::default()
            })),
            "bad_number"
        );
        let held = core.ops().ops_holdings().unwrap().remove(0);
        assert_eq!(held.quantity.as_deref(), Some("1000.5000"));
        assert_eq!(held.value.as_deref(), Some("2600000.10"));
        assert_eq!(held.currency, "CAD");
        core.ops()
            .ops_save_finance_decision(&OpsFinanceDecision {
                deal_id: Some(deal.clone()),
                title: "Close at 2.5M".into(),
                ..Default::default()
            })
            .unwrap();
        assert!(
            core.ops().ops_finance_decisions().unwrap()[0]
                .decided_at
                .is_some()
        );
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let row = &s.tables["finance_holdings"][&h];
        assert_eq!(row["position"]["cost"], json!("2500000.00"));
        assert_eq!(row["source_deal_id"], json!(deal));
    }
}

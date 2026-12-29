//! Writing the Charter (Invest; phase 8 of `docs/archive/plans/invest-native.md`):
//! the draft, its ten articles, what each answer becomes, and what is
//! left before it can be signed. Ported from the Invest repo:
//! `src/data/charterTypes.ts` (the body), `charterRules.ts` (the empty
//! body, the clause compiler), `charterMath.ts` (runway, required return,
//! the risk read), `charterLint.ts` (CH1 to CH25), `rulesPack.ts`, and
//! the builder's `compiled.ts` and article edits
//! (`src/surfaces/charter/articles/`).
//!
//! The server stays the judge (AGENTS.md rule 3): `sign-charter` lints
//! the draft again against the live portfolio and refuses what isn't
//! ready. The lint here is the same code, so the holder sees what the
//! server will say before they sign.
//!
//! A draft is one row in `invest_charters` (`status = 'draft'`, one per
//! holder, owner RLS). Starting one needs the server: it is inserted, from
//! the Charter in force when there is one. Edits land on the device at
//! once (each through its own rule: clamps, defaults, the rehearsal's
//! stamp) and are sent with [`Core::save_charter_draft`], which the app
//! calls a moment after the last change; a sync and signing send it too,
//! so an edit made offline is never lost. Every number the holder types
//! is read as a decimal and converted once to the body's JSON number, the
//! web's plan format ("a plan, not a ledger"). A decimal that representation
//! cannot round-trip is refused rather than silently reshaped.

use std::collections::{BTreeMap, HashSet};
use std::str::FromStr;
use std::sync::OnceLock;

use regex::{Regex, RegexBuilder};
use rusqlite::OptionalExtension;
use rust_decimal::Decimal;
use rust_decimal::prelude::ToPrimitive;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use time::format_description::well_known::Rfc3339;
use time::macros::format_description;
use time::{Date, OffsetDateTime};
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::ledger::InvestCoreRef;
use crate::store::Store;

const DIRTY: &str = "charter.draft_dirty";
const DIRTY_OP: &str = "charter.draft_op";
const DISCARD_OP: &str = "charter.discard_op";
const START_REQUEST: &str = "charter.start_request";
const UNSENT_DRAFT: &str = "charter.unsent_draft";

/// The ten articles, in order.
pub const ARTICLES: [&str; 10] = ["a1", "a2", "a3", "a4", "a5", "a6", "a7", "a8", "a9", "a10"];
/// The rehearsal's drops, percent.
pub const REHEARSAL_LEVELS: [u32; 4] = [15, 25, 35, 50];
/// With no holdings yet, the rehearsal runs on a round number.
const FALLBACK_VALUE: f64 = 10_000.0;
const SLEEVES: [&str; 3] = ["core", "conviction", "speculation"];
const TIERS: [&str; 4] = ["t1", "t2", "t3", "t4"];
const ACCOUNTS: [&str; 5] = ["tfsa", "rrsp", "fhsa", "lira", "nonreg"];
const RISKS: [&str; 8] = [
    "market",
    "inflation",
    "cash_needed",
    "job_loss",
    "disability",
    "death",
    "concentration",
    "platform",
];
const DAY_MS: f64 = 86_400_000.0;

// ── the rules pack (rulesPack.ts) ─────────────────────────────────────

/// The Canada rules pack the Charter's tax figures come from.
pub struct RulesPack {
    /// Its version.
    pub version: &'static str,
    /// The tax year it is for.
    pub tax_year: i32,
    /// When it was retrieved.
    pub retrieved: &'static str,
    /// The TFSA's annual limit this year.
    pub tfsa_limit: f64,
    /// The RRSP's dollar limit this year.
    pub rrsp_limit: f64,
    /// The RRSP's share of earned income, percent.
    pub rrsp_pct: f64,
    /// The RRSP deadline for this year.
    pub rrsp_deadline: &'static str,
    /// The FHSA's annual and lifetime limits.
    pub fhsa_annual: f64,
    /// The FHSA's lifetime limit.
    pub fhsa_lifetime: f64,
    /// T1135: foreign property cost that must be reported.
    pub foreign_threshold: f64,
}

/// The pack in force (the Invest repo's `RULES_PACK`).
pub const RULES_PACK: RulesPack = RulesPack {
    version: "2026.1",
    tax_year: 2026,
    retrieved: "2026-11-07",
    tfsa_limit: 7000.0,
    rrsp_limit: 33810.0,
    rrsp_pct: 18.0,
    rrsp_deadline: "2027-03-01",
    fhsa_annual: 8000.0,
    fhsa_lifetime: 40000.0,
    foreign_threshold: 100_000.0,
};

// ── the body (charterTypes.ts) ────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Debt {
    id: String,
    name: String,
    rate_pct: f64,
    balance: f64,
}

impl Default for Debt {
    fn default() -> Self {
        Self {
            id: new_id(),
            name: String::new(),
            rate_pct: 0.0,
            balance: 0.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Insurance {
    life: bool,
    disability: bool,
    critical_illness: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Position {
    snapshot_date: Option<String>,
    take_home_monthly: Option<f64>,
    essential_spend_monthly: Option<f64>,
    other_income_monthly: Option<f64>,
    emergency_cash: Option<f64>,
    emergency_floor_months: Option<f64>,
    net_worth: Option<f64>,
    employment: Option<String>,
    debts: Vec<Debt>,
    debt_rate_threshold_pct: f64,
    insurance: Insurance,
    dependants: f64,
}

impl Default for Position {
    fn default() -> Self {
        Self {
            snapshot_date: None,
            take_home_monthly: None,
            essential_spend_monthly: None,
            other_income_monthly: None,
            emergency_cash: None,
            emergency_floor_months: None,
            net_worth: None,
            employment: None,
            debts: Vec::new(),
            debt_rate_threshold_pct: 8.0,
            insurance: Insurance::default(),
            dependants: 0.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Goal {
    id: String,
    name: String,
    target_real: Option<f64>,
    target_date: Option<String>,
    priority: Option<String>,
    flexibility: String,
    accounts: Vec<String>,
    assigned_balance: f64,
    monthly_contribution: f64,
    notes: String,
}

impl Default for Goal {
    fn default() -> Self {
        Self {
            id: new_id(),
            name: String::new(),
            target_real: None,
            target_date: None,
            priority: None,
            flexibility: "date_flexible".into(),
            accounts: Vec::new(),
            assigned_balance: 0.0,
            monthly_contribution: 0.0,
            notes: String::new(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Default, Serialize, Deserialize)]
#[serde(default)]
struct Scenario {
    low: f64,
    base: f64,
    high: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Rows {
    cash: Scenario,
    fixed_income: Scenario,
    equity: Scenario,
}

impl Default for Rows {
    fn default() -> Self {
        Self {
            cash: Scenario {
                low: 1.4,
                base: 2.4,
                high: 3.4,
            },
            fixed_income: Scenario {
                low: 2.4,
                base: 3.4,
                high: 4.4,
            },
            equity: Scenario {
                low: 4.6,
                base: 6.6,
                high: 8.6,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
struct Assumptions {
    rows: Rows,
    source: String,
    date: String,
}

impl Default for Assumptions {
    fn default() -> Self {
        Self {
            rows: Rows::default(),
            source: "FP Canada Projection Assumption Guidelines (starting values — check the current year)"
                .into(),
            date: String::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Rehearsal {
    date: Option<String>,
    portfolio_value: Option<f64>,
    answers: BTreeMap<String, String>,
    reason: String,
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Account {
    #[serde(rename = "type")]
    kind: String,
    held: bool,
    job: String,
    goal_ids: Vec<String>,
    room_available: Option<f64>,
    contributed_this_year: Option<f64>,
    foreign_cost: Option<f64>,
    t1135_reminder: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
struct Band {
    #[serde(rename = "type")]
    kind: String,
    width: f64,
}

impl Default for Band {
    fn default() -> Self {
        Self {
            kind: "abs".into(),
            width: 5.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct SleevePolicy {
    target_pct: f64,
    band: Band,
    reason: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
struct Sleeves {
    core: SleevePolicy,
    conviction: SleevePolicy,
    speculation: SleevePolicy,
}

impl Default for Sleeves {
    fn default() -> Self {
        let s = |pct: f64, kind: &str, width: f64| SleevePolicy {
            target_pct: pct,
            band: Band {
                kind: kind.into(),
                width,
            },
            reason: String::new(),
        };
        Self {
            core: s(65.0, "abs", 5.0),
            conviction: s(25.0, "abs", 5.0),
            speculation: s(10.0, "rel", 25.0),
        }
    }
}

impl Sleeves {
    fn get(&self, k: &str) -> &SleevePolicy {
        match k {
            "core" => &self.core,
            "conviction" => &self.conviction,
            _ => &self.speculation,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
struct AssetClasses {
    cash: f64,
    fixed_income: f64,
    canadian_equity: f64,
    us_equity: f64,
    intl_equity: f64,
    crypto: f64,
    other: f64,
}

impl Default for AssetClasses {
    fn default() -> Self {
        Self {
            cash: 5.0,
            fixed_income: 10.0,
            canadian_equity: 20.0,
            us_equity: 45.0,
            intl_equity: 10.0,
            crypto: 5.0,
            other: 5.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Theme {
    id: String,
    name: String,
    cap_pct: f64,
    symbols: Vec<String>,
    partial: BTreeMap<String, f64>,
    reason: String,
}

impl Default for Theme {
    fn default() -> Self {
        Self {
            id: new_id(),
            name: String::new(),
            cap_pct: 15.0,
            symbols: Vec::new(),
            partial: BTreeMap::new(),
            reason: String::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Allocation {
    sleeves: Sleeves,
    speculation_accounts: Vec<String>,
    asset_classes: AssetClasses,
    themes: Vec<Theme>,
    other_theme_cap_pct: f64,
}

impl Default for Allocation {
    fn default() -> Self {
        Self {
            sleeves: Sleeves::default(),
            speculation_accounts: vec!["tfsa".into(), "nonreg".into()],
            asset_classes: AssetClasses::default(),
            themes: Vec::new(),
            other_theme_cap_pct: 15.0,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct TierCaps {
    cost_cap_pct: f64,
    market_cap_pct: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
struct Tiers {
    t1: TierCaps,
    t2: TierCaps,
    t3: TierCaps,
    t4: TierCaps,
}

impl Default for Tiers {
    fn default() -> Self {
        let t = |c: f64, m: f64| TierCaps {
            cost_cap_pct: c,
            market_cap_pct: m,
        };
        Self {
            t1: t(10.0, 15.0),
            t2: t(6.0, 10.0),
            t3: t(3.0, 6.0),
            t4: t(1.5, 4.0),
        }
    }
}

impl Tiers {
    fn get(&self, k: &str) -> TierCaps {
        match k {
            "t1" => self.t1,
            "t2" => self.t2,
            "t3" => self.t3,
            _ => self.t4,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(default)]
struct LetRun {
    symbol: String,
    reason: String,
    until: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct TrimLadder {
    symbol: String,
    above_pct: f64,
    trim_to_pct: f64,
}

impl Default for TrimLadder {
    fn default() -> Self {
        Self {
            symbol: String::new(),
            above_pct: 15.0,
            trim_to_pct: 12.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
struct OwnClause {
    id: String,
    text: String,
    reason: String,
}

impl Default for OwnClause {
    fn default() -> Self {
        Self {
            id: new_id(),
            text: String::new(),
            reason: String::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct PositionRules {
    tiers: Tiers,
    let_run: Vec<LetRun>,
    trim_ladders: Vec<TrimLadder>,
    own_rules: Vec<OwnClause>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct CashFlow {
    amount: Option<f64>,
    frequency: String,
    source: String,
    waterfall: Vec<String>,
    deployment: String,
    windfall_months: f64,
    broker: String,
    order_type_rule: String,
}

impl Default for CashFlow {
    fn default() -> Self {
        Self {
            amount: None,
            frequency: "biweekly".into(),
            source: String::new(),
            waterfall: ["emergency", "debt", "fhsa", "rrsp", "tfsa", "nonreg"]
                .map(String::from)
                .to_vec(),
            deployment: "recurring".into(),
            windfall_months: 6.0,
            broker: String::new(),
            order_type_rule: String::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct PreCommitment {
    id: String,
    drawdown_pct: f64,
    my_words: String,
}

impl Default for PreCommitment {
    fn default() -> Self {
        Self {
            id: new_id(),
            drawdown_pct: 25.0,
            my_words: String::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(default)]
struct Override {
    id: String,
    at: String,
    what: String,
    reason: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Momentum {
    on: bool,
    days: f64,
    rise_pct: f64,
}

impl Default for Momentum {
    fn default() -> Self {
        Self {
            on: true,
            days: 5.0,
            rise_pct: 20.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
struct QuietHours {
    on: bool,
    from: String,
    to: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    tz: Option<String>,
}

impl Default for QuietHours {
    fn default() -> Self {
        Self {
            on: false,
            from: "23:00".into(),
            to: "07:00".into(),
            tz: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Guardrails {
    max_out_of_plan_per_month: Option<f64>,
    margin: bool,
    momentum: Momentum,
    headline_hours: Option<f64>,
    quiet_hours: QuietHours,
}

impl Default for Guardrails {
    fn default() -> Self {
        Self {
            max_out_of_plan_per_month: Some(2.0),
            margin: false,
            momentum: Momentum::default(),
            headline_hours: Some(24.0),
            quiet_hours: QuietHours::default(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Behaviour {
    precommitments: Vec<PreCommitment>,
    cooling_off_hours: f64,
    guardrails: Guardrails,
    overrides: Vec<Override>,
}

impl Default for Behaviour {
    fn default() -> Self {
        Self {
            precommitments: Vec::new(),
            cooling_off_hours: 48.0,
            guardrails: Guardrails::default(),
            overrides: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(default)]
struct RiskRow {
    id: String,
    covered: bool,
    note: String,
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(default)]
struct Playbooks {
    income_drop: String,
    windfall: String,
    goal_miss: String,
    life_event: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct CostsRisks {
    fee_budget_pct: Option<f64>,
    weighted_mer_pct: Option<f64>,
    fx_cost_pct: Option<f64>,
    risks: Vec<RiskRow>,
    playbooks: Playbooks,
}

impl Default for CostsRisks {
    fn default() -> Self {
        Self {
            fee_budget_pct: None,
            weighted_mer_pct: None,
            fx_cost_pct: None,
            risks: RISKS
                .iter()
                .map(|id| RiskRow {
                    id: (*id).into(),
                    covered: false,
                    note: String::new(),
                })
                .collect(),
            playbooks: Playbooks::default(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(default)]
struct Falsification {
    id: String,
    text: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Governance {
    annual_review: Option<String>,
    quarterly: bool,
    last_review_at: Option<String>,
    falsification: Vec<Falsification>,
    advisor_name: String,
}

impl Default for Governance {
    fn default() -> Self {
        Self {
            annual_review: None,
            quarterly: true,
            last_review_at: None,
            falsification: Vec::new(),
            advisor_name: String::new(),
        }
    }
}

/// The Charter's body, as the server keeps it (`invest_charters.body`).
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub(crate) struct Body {
    position: Position,
    goals: Vec<Goal>,
    assumptions: Assumptions,
    rehearsal: Rehearsal,
    accounts: Vec<Account>,
    placement_overrides: Vec<Value>,
    allocation: Allocation,
    positions: PositionRules,
    cash_flow: CashFlow,
    behaviour: Behaviour,
    costs_risks: CostsRisks,
    governance: Governance,
}

fn new_id() -> String {
    uuid::Uuid::new_v4().to_string()
}

fn ymd(d: Date) -> String {
    format!("{:04}-{:02}-{:02}", d.year(), u8::from(d.month()), d.day())
}

impl Body {
    /// A blank Charter with the spec's defaults (`emptyCharterBody`).
    pub(crate) fn empty(today: Date) -> Self {
        let mut b = Self::default();
        b.assumptions.date = ymd(today);
        b.governance.annual_review = Some(format!("{}-01-15", today.year() + 1));
        b.normalize();
        b
    }

    /// Reads a stored body, filling what it lacks (`normalizeBody`).
    pub(crate) fn read(raw: &Value) -> Option<Self> {
        if raw.is_null() || raw.as_object().is_some_and(serde_json::Map::is_empty) {
            return Some(Self::default().normalized());
        }
        serde_json::from_value::<Self>(raw.clone())
            .ok()
            .map(Self::normalized)
    }

    fn normalized(mut self) -> Self {
        self.normalize();
        self
    }

    /// Every account type once, in order, each with what was stored for it.
    fn normalize(&mut self) {
        let stored = std::mem::take(&mut self.accounts);
        self.accounts = ACCOUNTS
            .iter()
            .map(|t| {
                stored
                    .iter()
                    .find(|a| a.kind == *t)
                    .cloned()
                    .unwrap_or_else(|| Account {
                        kind: (*t).into(),
                        ..Account::default()
                    })
            })
            .collect();
        if self.costs_risks.risks.is_empty() {
            self.costs_risks.risks = CostsRisks::default().risks;
        }
    }

    pub(crate) fn to_value(&self) -> Value {
        serde_json::to_value(self).unwrap_or(Value::Null)
    }
}

// ── the math (charterMath.ts) ─────────────────────────────────────────

fn instant(s: &str) -> Option<OffsetDateTime> {
    let s = s.trim();
    OffsetDateTime::parse(s, &Rfc3339).ok().or_else(|| {
        Date::parse(s, format_description!("[year]-[month]-[day]"))
            .ok()
            .map(|d| d.midnight().assume_utc())
    })
}

#[allow(clippy::cast_precision_loss)] // milliseconds within any plan's horizon
fn ms(t: OffsetDateTime) -> f64 {
    (t.unix_timestamp_nanos() / 1_000_000) as f64
}

/// Years from now until a date; none without one.
fn years_until(iso: Option<&str>, now: OffsetDateTime) -> Option<f64> {
    let t = instant(iso?)?;
    Some((ms(t) - ms(now)) / (365.25 * DAY_MS))
}

fn runway(p: &Position) -> Option<f64> {
    match (p.emergency_cash, p.essential_spend_monthly) {
        (Some(cash), Some(spend)) if spend > 0.0 => Some(cash / spend),
        _ => None,
    }
}

fn per_month(frequency: &str) -> f64 {
    match frequency {
        "weekly" => 52.0 / 12.0,
        "biweekly" => 26.0 / 12.0,
        "semimonthly" => 2.0,
        _ => 1.0,
    }
}

fn monthly_contributions(c: &CashFlow) -> Option<f64> {
    c.amount.map(|a| a * per_month(&c.frequency))
}

fn savings_rate(b: &Body) -> Option<f64> {
    let monthly = monthly_contributions(&b.cash_flow)?;
    let pay = b.position.take_home_monthly.filter(|p| *p > 0.0)?;
    Some(monthly / pay * 100.0)
}

fn high_interest_debt(p: &Position) -> bool {
    p.debts
        .iter()
        .any(|d| d.balance > 0.0 && d.rate_pct > p.debt_rate_threshold_pct)
}

fn investable_share(investable: Option<f64>, net_worth: Option<f64>) -> Option<f64> {
    let (i, n) = (investable?, net_worth.filter(|n| *n > 0.0)?);
    Some((i / n * 100.0).min(100.0))
}

fn future_value(balance: f64, yearly: f64, r: f64, n: f64) -> f64 {
    if n <= 0.0 {
        return balance;
    }
    let g = (1.0 + r).powf(n);
    balance * g
        + if r.abs() < 1e-9 {
            yearly * n
        } else {
            yearly * (g - 1.0) / r
        }
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Required {
    Rate(f64),
    Funded,
    Unreachable,
    Unknown,
}

fn required_return(g: &Goal, now: OffsetDateTime) -> Required {
    let n = years_until(g.target_date.as_deref(), now);
    let (Some(target), Some(n)) = (g.target_real.filter(|t| *t > 0.0), n.filter(|n| *n > 0.0))
    else {
        return Required::Unknown;
    };
    let yearly = g.monthly_contribution * 12.0;
    let f = |r: f64| future_value(g.assigned_balance, yearly, r, n) - target;
    if f(0.0) >= 0.0 {
        return Required::Funded;
    }
    let (mut lo, mut hi) = (0.0_f64, 1.0_f64);
    if f(hi) < 0.0 {
        return Required::Unreachable;
    }
    for _ in 0..80 {
        let mid = f64::midpoint(lo, hi);
        if f(mid) >= 0.0 {
            hi = mid;
        } else {
            lo = mid;
        }
    }
    Required::Rate(hi * 100.0)
}

fn funded_ratio(g: &Goal, rate_pct: f64, now: OffsetDateTime) -> Option<f64> {
    let target = g.target_real.filter(|t| *t > 0.0)?;
    let n = years_until(g.target_date.as_deref(), now)?;
    if n <= 0.0 {
        return Some(g.assigned_balance / target);
    }
    let r = rate_pct / 100.0;
    let disc = (1.0 + r).powf(n);
    let yearly = g.monthly_contribution * 12.0;
    let pv = if r.abs() < 1e-9 {
        yearly * n
    } else {
        yearly * (1.0 - 1.0 / disc) / r
    };
    Some((g.assigned_balance + pv) / (target / disc))
}

struct Levers {
    add_monthly: f64,
    delay_months: Option<u32>,
    reduce_target: f64,
}

fn shortfall_levers(g: &Goal, rate_pct: f64, now: OffsetDateTime) -> Option<Levers> {
    let target = g.target_real?;
    let n = years_until(g.target_date.as_deref(), now).filter(|n| *n > 0.0)?;
    let r = rate_pct / 100.0;
    let yearly = g.monthly_contribution * 12.0;
    let gap = target - future_value(g.assigned_balance, yearly, r, n);
    if gap <= 0.0 {
        return None;
    }
    let growth = if r.abs() < 1e-9 {
        n
    } else {
        ((1.0 + r).powf(n) - 1.0) / r
    };
    let delay_months = (1..=600_u32)
        .find(|m| future_value(g.assigned_balance, yearly, r, n + f64::from(*m) / 12.0) >= target);
    Some(Levers {
        add_monthly: gap / growth / 12.0,
        delay_months,
        reduce_target: gap,
    })
}

/// A risk profile's equity range and its rehearsed drop.
fn profile_range(p: &str) -> (f64, f64, f64) {
    match p {
        "conservative" => (20.0, 40.0, 15.0),
        "balanced" => (40.0, 65.0, 25.0),
        "growth" => (65.0, 85.0, 35.0),
        _ => (85.0, 100.0, 50.0),
    }
}

/// The asset mix a goal sits in: the horizon glide. (cash, fixed, equity)
fn goal_mix(g: &Goal, profile: &str, now: OffsetDateTime) -> (f64, f64, f64) {
    let n = years_until(g.target_date.as_deref(), now).unwrap_or(10.0);
    let (lo, hi, _) = profile_range(profile);
    let full = f64::midpoint(lo, hi);
    if n < 2.0 {
        (60.0, 40.0, 0.0)
    } else if n < 5.0 {
        let equity = full.min(50.0);
        (10.0, 90.0 - equity, equity)
    } else {
        (5.0, 95.0 - full, full)
    }
}

fn blended(mix: (f64, f64, f64), a: &Assumptions, scenario: &str) -> f64 {
    let pick = |s: &Scenario| match scenario {
        "low" => s.low,
        "high" => s.high,
        _ => s.base,
    };
    (mix.0 * pick(&a.rows.cash) + mix.1 * pick(&a.rows.fixed_income) + mix.2 * pick(&a.rows.equity))
        / 100.0
}

fn tolerance(r: &Rehearsal) -> Option<f64> {
    if REHEARSAL_LEVELS
        .iter()
        .any(|l| !r.answers.contains_key(&l.to_string()))
    {
        return None;
    }
    let mut limit = 0;
    for l in REHEARSAL_LEVELS {
        match r.answers.get(&l.to_string()).map(String::as_str) {
            Some("add" | "hold") => limit = l,
            _ => break,
        }
    }
    Some(f64::from(limit))
}

struct Factor {
    id: &'static str,
    points: u32,
    max: u32,
}

fn capacity(b: &Body, investable: Option<f64>, now: OffsetDateTime) -> (u32, f64, Vec<Factor>) {
    let p = &b.position;
    let nearest = b
        .goals
        .iter()
        .filter(|g| g.priority.as_deref() == Some("essential"))
        .filter_map(|g| years_until(g.target_date.as_deref(), now))
        .fold(None, |m: Option<f64>, x| Some(m.map_or(x, |m| m.min(x))));
    let horizon = match nearest {
        None => 20,
        Some(n) if n >= 15.0 => 25,
        Some(n) if n >= 10.0 => 20,
        Some(n) if n >= 5.0 => 12,
        Some(n) if n >= 2.0 => 5,
        _ => 0,
    };
    let floor = p.emergency_floor_months.unwrap_or(0.0);
    let runway_pts = match runway(p) {
        Some(r) if r >= floor => 20,
        Some(r) if r >= floor / 2.0 => 10,
        _ => 0,
    };
    let income = match p.employment.as_deref() {
        Some("salaried") => 20,
        Some("hourly") => 14,
        Some("self_employed") => 8,
        Some("variable") => 6,
        _ => 0,
    };
    let dependants = if p.dependants <= 0.0 {
        10
    } else if (p.dependants - 1.0).abs() < f64::EPSILON {
        6
    } else {
        3
    };
    let debt = if high_interest_debt(p) { 0 } else { 15 };
    let share = match investable_share(investable, p.net_worth) {
        None => 5,
        Some(s) if s <= 25.0 => 10,
        Some(s) if s <= 50.0 => 7,
        Some(s) if s <= 75.0 => 4,
        _ => 2,
    };
    let factors = vec![
        Factor {
            id: "horizon",
            points: horizon,
            max: 25,
        },
        Factor {
            id: "runway",
            points: runway_pts,
            max: 20,
        },
        Factor {
            id: "income",
            points: income,
            max: 20,
        },
        Factor {
            id: "dependants",
            points: dependants,
            max: 10,
        },
        Factor {
            id: "debt",
            points: debt,
            max: 15,
        },
        Factor {
            id: "share",
            points: share,
            max: 10,
        },
    ];
    let score: u32 = factors.iter().map(|f| f.points).sum();
    let limit = match score {
        75.. => 50.0,
        55.. => 35.0,
        35.. => 25.0,
        _ => 15.0,
    };
    (score, limit, factors)
}

fn profile_for(drawdown: f64) -> &'static str {
    if drawdown >= 50.0 {
        "aggressive"
    } else if drawdown >= 35.0 {
        "growth"
    } else if drawdown >= 25.0 {
        "balanced"
    } else {
        "conservative"
    }
}

/// The highest required return among essential goals; infinite when one
/// is out of reach.
fn need(b: &Body, now: OffsetDateTime) -> Option<f64> {
    let mut max: Option<f64> = None;
    for g in b
        .goals
        .iter()
        .filter(|g| g.priority.as_deref() == Some("essential"))
    {
        match required_return(g, now) {
            Required::Unreachable => return Some(f64::INFINITY),
            Required::Rate(r) => max = Some(max.unwrap_or(0.0).max(r)),
            _ => {}
        }
    }
    max
}

struct RiskRead {
    tolerance: Option<f64>,
    capacity_pct: f64,
    capacity_score: u32,
    factors: Vec<Factor>,
    binding: Option<f64>,
    profile: Option<&'static str>,
    need: Option<f64>,
    profile_return: Option<f64>,
    mismatches: Vec<&'static str>,
}

fn risk_read(b: &Body, investable: Option<f64>, now: OffsetDateTime) -> RiskRead {
    let tol = tolerance(&b.rehearsal);
    let (score, cap, factors) = capacity(b, investable, now);
    let binding = tol.map(|t| t.min(cap));
    let profile = binding.map(profile_for);
    let need = need(b, now);
    let profile_return = profile.map(|p| {
        let (lo, hi, _) = profile_range(p);
        let equity = f64::midpoint(lo, hi);
        blended((5.0, 95.0 - equity, equity), &b.assumptions, "base")
    });
    let mut mismatches = Vec::new();
    if let (Some(n), Some(r)) = (need, profile_return)
        && n > r
    {
        mismatches.push("need_above");
    }
    if tol.is_some_and(|t| t > cap) {
        mismatches.push("tolerance_above");
    }
    if let Some(r) = profile_return
        && need.is_none_or(|n| n + 2.0 < r)
        && profile != Some("conservative")
    {
        mismatches.push("profile_above");
    }
    RiskRead {
        tolerance: tol,
        capacity_pct: cap,
        capacity_score: score,
        factors,
        binding,
        profile,
        need,
        profile_return,
        mismatches,
    }
}

fn equity_share(b: &Body) -> f64 {
    let a = &b.allocation.asset_classes;
    a.canadian_equity + a.us_equity + a.intl_equity + a.crypto + a.other
}

fn band_edges(b: &Body, s: &str) -> (f64, f64) {
    let p = b.allocation.sleeves.get(s);
    let half = if p.band.kind == "abs" {
        p.band.width
    } else {
        p.target_pct * p.band.width / 100.0
    };
    (
        (p.target_pct - half).max(0.0),
        (p.target_pct + half).min(100.0),
    )
}

// ── the clause compiler (compileClause) ───────────────────────────────

fn re(pattern: &str) -> Regex {
    RegexBuilder::new(pattern)
        .case_insensitive(true)
        .build()
        .unwrap_or_else(|e| panic!("bad charter pattern: {e}"))
}

macro_rules! pattern {
    ($name:ident, $src:expr) => {
        fn $name() -> &'static Regex {
            static R: OnceLock<Regex> = OnceLock::new();
            R.get_or_init(|| re($src))
        }
    };
}

pattern!(clause_reason, r"^(because|since|parce que|car|puisque)\b");
pattern!(
    clause_number,
    r"(-?\$?\s?\d[\d\s,]*(?:[.,]\d+)?)\s*(%|percent|pour\s?cent|\$|months?|mois|days?|jours?|trades?|op[ée]rations?|times|fois)?"
);
pattern!(
    clause_min,
    r"at least|minimum|\bmin\b|au moins|never .*(below|under)|not .*(below|under)|jamais .*(sous|moins)|pas .*(sous|moins)"
);

fn subjects() -> &'static [(Regex, &'static str)] {
    static S: OnceLock<Vec<(Regex, &'static str)>> = OnceLock::new();
    S.get_or_init(|| {
        [
            (r"sp[ée]culat", "sleeve:speculation"),
            (r"conviction", "sleeve:conviction"),
            (r"\bcore\b|\bnoyau\b|\bbase\b", "sleeve:core"),
            (r"emergenc|urgence|runway|coussin", "runway"),
            (
                r"\btrades?\b|op[ée]rations?|transactions?|overrides?|d[ée]rogations?",
                "trades",
            ),
            (r"\breview|r[ée]vision|revue", "review"),
            (r"\bth[eè]mes?\b|\bsector|secteur", "theme"),
            (r"\bcash\b|liquidit|encaisse", "cash"),
            (
                r"holding|position|stock|share|titre|placement|action|ticker|name",
                "position",
            ),
        ]
        .into_iter()
        .map(|(p, s)| (re(p), s))
        .collect()
    })
}

fn unit_of(subject: &str) -> &'static str {
    match subject {
        "runway" => "months",
        "trades" => "count",
        "review" => "days",
        _ => "pct",
    }
}

/// What a sentence compiles to: `rule`, `reason`, or what it is missing
/// (`text`, `number`, `subject`, `unit`).
#[derive(Debug, Clone, PartialEq)]
pub(crate) enum Clause {
    Rule,
    Reason,
    Missing(&'static str),
}

/// "No single holding above 12%" is a rule; "Because…" a reason;
/// "invest for the long term" doesn't compile (CH1).
pub(crate) fn compile_clause(text: &str) -> Clause {
    let s = text.trim();
    if s.is_empty() {
        return Clause::Missing("text");
    }
    if clause_reason().is_match(s) {
        return Clause::Reason;
    }
    let Some(num) = clause_number().captures(s) else {
        return Clause::Missing("number");
    };
    let Some(subject) = subjects()
        .iter()
        .find(|(r, _)| r.is_match(s))
        .map(|(_, x)| *x)
    else {
        return Clause::Missing("subject");
    };
    let raw = num.get(1).map_or("", |m| m.as_str());
    let word = num
        .get(2)
        .map_or(String::new(), |m| m.as_str().to_lowercase());
    let digits = raw.trim().trim_start_matches('$').trim();
    // Validation uses the same strict member-decimal conversion as the
    // numeric extraction paths; an ambiguous comma is never guessed here.
    let finite = crate::money::parse_member_decimal(digits).is_some();
    let unit = if word.contains('%') || word.starts_with("percent") || word.starts_with("pour") {
        Some("pct")
    } else if word == "$" || raw.contains('$') {
        Some("money")
    } else if word.starts_with("month") || word.starts_with("mois") {
        Some("months")
    } else if word.starts_with("day") || word.starts_with("jour") {
        Some("days")
    } else if word.starts_with("trade")
        || word.starts_with("op")
        || word == "times"
        || word == "fois"
    {
        Some("count")
    } else {
        None
    };
    let shown = unit.or((subject == "trades").then_some("count"));
    if shown != Some(unit_of(subject)) || !finite {
        return Clause::Missing("unit");
    }
    // Whether it is a floor or a ceiling is the server's to read
    // (`compileClause`'s `limit`); here it is enough that it compiles.
    let _ = clause_min().is_match(s);
    Clause::Rule
}

// ── the lint (charterLint.ts) ─────────────────────────────────────────

/// One thing left to do, or worth improving, before signing.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CharterFinding {
    /// `CH0` to `CH25`, or `REHEARSAL`. Never shown: the app words it.
    pub id: String,
    /// `error` (blocks signing) or `warn`.
    pub severity: String,
    /// The article it is fixed in, `a1` to `a10`.
    pub article: String,
    /// What it is about: a goal's name, an account, a sentence's start.
    pub subject: Option<String>,
    /// How many.
    pub count: Option<i64>,
}

/// A held holding's check-up: its role and the server's status.
type Bet = (Option<String>, Option<String>);

/// What the lint reads beyond the body.
pub(crate) struct LintContext {
    pub now: OffsetDateTime,
    /// What is invested, base currency.
    pub investable: Option<f64>,
    /// The whole portfolio, cash included.
    pub portfolio_value: Option<f64>,
    /// Held holdings with a check-up: (role, server status).
    pub bets: Vec<Bet>,
    /// Out-of-plan trades in the decision log, when each was logged.
    pub overrides: Vec<String>,
}

fn sleeve_of(role: Option<&str>) -> Option<&'static str> {
    match role? {
        "core" => Some("core"),
        "speculative" => Some("speculation"),
        _ => Some("conviction"),
    }
}

fn valid_tz(tz: &str) -> bool {
    static R: OnceLock<Regex> = OnceLock::new();
    R.get_or_init(|| re(r"^(UTC|[A-Za-z_]+(/[A-Za-z0-9_+\-]+)+)$"))
        .is_match(tz)
}

#[allow(clippy::too_many_lines, clippy::cast_possible_truncation)] // one rule after the other, as the web has it
pub(crate) fn lint(b: &Body, ctx: &LintContext) -> Vec<CharterFinding> {
    let now = ctx.now;
    let mut out = Vec::new();
    let mut add =
        |id: &str, severity: &str, article: &str, subject: Option<String>, count: Option<i64>| {
            out.push(CharterFinding {
                id: id.into(),
                severity: severity.into(),
                article: article.into(),
                subject,
                count,
            });
        };
    let p = &b.position;
    if p.take_home_monthly.is_none()
        || p.essential_spend_monthly.is_none()
        || p.emergency_cash.is_none()
        || p.emergency_floor_months.is_none()
        || p.employment.is_none()
    {
        add("CH2", "error", "a1", None, None);
    }
    if b.goals.is_empty() {
        add("CH2", "error", "a2", None, Some(0));
    }
    for g in &b.goals {
        if g.target_real.is_none_or(|t| t == 0.0)
            || g.target_date.as_deref().is_none_or(str::is_empty)
            || g.priority.is_none()
            || g.accounts.is_empty()
        {
            add(
                "CH2",
                "error",
                "a2",
                (!g.name.is_empty()).then(|| g.name.clone()),
                None,
            );
        }
    }
    let risk = risk_read(b, ctx.investable, now);
    if risk.tolerance.is_none() {
        add("REHEARSAL", "error", "a3", None, None);
    }
    for c in &b.positions.own_rules {
        let head: String = c.text.chars().take(40).collect();
        match compile_clause(&c.text) {
            Clause::Missing("unit") => add("CH3", "error", "a6", Some(head), None),
            Clause::Missing(m) if m != "text" => add("CH1", "error", "a6", Some(head), None),
            _ => {}
        }
    }
    let sleeves = &b.allocation.sleeves;
    let sleeves_without = SLEEVES
        .iter()
        .filter(|k| {
            let s = sleeves.get(k);
            s.target_pct > 0.0 && s.reason.trim().is_empty()
        })
        .count();
    let themes_without = b
        .allocation
        .themes
        .iter()
        .filter(|t| t.reason.trim().is_empty())
        .count();
    if sleeves_without + themes_without > 0 {
        add(
            "CH4",
            "warn",
            "a5",
            None,
            Some(i64::try_from(sleeves_without + themes_without).unwrap_or(i64::MAX)),
        );
    }
    let own_without = b
        .positions
        .own_rules
        .iter()
        .filter(|c| c.reason.trim().is_empty())
        .count();
    if own_without > 0 {
        add(
            "CH4",
            "warn",
            "a6",
            None,
            Some(i64::try_from(own_without).unwrap_or(i64::MAX)),
        );
    }
    let sum: f64 = SLEEVES.iter().map(|k| sleeves.get(k).target_pct).sum();
    if (sum - 100.0).abs() > 0.5 {
        add("CH3", "error", "a5", None, sum.round().to_i64());
    }
    if let (Some(r), Some(floor)) = (runway(p), p.emergency_floor_months)
        && r < floor
        && sleeves.speculation.target_pct > 0.0
    {
        add("CH5", "error", "a1", None, None);
    }
    if high_interest_debt(p) && sleeves.conviction.target_pct + sleeves.speculation.target_pct > 0.0
    {
        add("CH6", "warn", "a1", None, None);
    }
    if let Some(profile) = risk.profile {
        for g in b
            .goals
            .iter()
            .filter(|g| g.priority.as_deref() == Some("essential"))
        {
            let high = blended(goal_mix(g, profile, now), &b.assumptions, "high");
            match required_return(g, now) {
                Required::Unreachable => add("CH7", "error", "a2", Some(g.name.clone()), None),
                Required::Rate(r) if r > high => {
                    add("CH7", "error", "a2", Some(g.name.clone()), None);
                }
                _ => {}
            }
        }
        if equity_share(b) > profile_range(profile).1 + 0.5 {
            add("CH8", "error", "a5", None, None);
        }
    }
    let essential: HashSet<&str> = b
        .goals
        .iter()
        .filter(|g| g.priority.as_deref() == Some("essential"))
        .flat_map(|g| g.accounts.iter().map(String::as_str))
        .collect();
    if sleeves.speculation.target_pct > 0.0
        && b.allocation
            .speculation_accounts
            .iter()
            .any(|a| essential.contains(a.as_str()))
    {
        add("CH9", "error", "a5", None, None);
    }
    for a in b.accounts.iter().filter(|a| a.held) {
        if let (Some(room), Some(done)) = (a.room_available, a.contributed_this_year)
            && done > room
        {
            add("CH12", "error", "a4", Some(a.kind.clone()), None);
        }
        if a.kind == "nonreg"
            && a.foreign_cost.unwrap_or(0.0) > RULES_PACK.foreign_threshold
            && !a.t1135_reminder
        {
            add("CH13", "warn", "a4", None, None);
        }
    }
    for g in &b.goals {
        if g.accounts.iter().any(|a| a == "lira")
            && years_until(g.target_date.as_deref(), now).is_some_and(|n| n < 10.0)
        {
            add("CH16", "error", "a4", Some(g.name.clone()), None);
        }
    }
    let goal_sum: f64 = b.goals.iter().map(|g| g.monthly_contribution).sum();
    if let Some(planned) = monthly_contributions(&b.cash_flow)
        && goal_sum > 0.0
        && (planned - goal_sum).abs() > 25.0_f64.max(goal_sum * 0.05)
    {
        add("CH15", "warn", "a7", None, None);
    }
    if p.dependants > 0.0 && !p.insurance.life && !p.insurance.disability {
        add("CH17", "warn", "a1", None, None);
    }
    let year_ago = ms(now) - 365.0 * DAY_MS;
    let last_review = b
        .governance
        .last_review_at
        .as_deref()
        .and_then(instant)
        .map_or(0.0, ms);
    let recent: Vec<f64> = b
        .behaviour
        .overrides
        .iter()
        .map(|o| o.at.as_str())
        .chain(ctx.overrides.iter().map(String::as_str))
        .filter_map(instant)
        .map(ms)
        .filter(|t| *t > year_ago)
        .collect();
    if recent.len() >= 3 && !recent.iter().all(|t| *t < last_review) {
        add(
            "CH18",
            "warn",
            "a8",
            None,
            Some(i64::try_from(recent.len()).unwrap_or(i64::MAX)),
        );
    }
    let unchecked = ctx
        .bets
        .iter()
        .filter(|(role, status)| {
            matches!(
                sleeve_of(role.as_deref()),
                Some("conviction" | "speculation")
            ) && status.as_deref() != Some("healthy")
        })
        .count();
    if unchecked > 0 {
        add(
            "CH20",
            "error",
            "a6",
            None,
            Some(i64::try_from(unchecked).unwrap_or(i64::MAX)),
        );
    }
    if RULES_PACK.tax_year < now.year() {
        add("CH21", "warn", "a4", None, None);
    }
    if !b
        .governance
        .falsification
        .iter()
        .any(|f| !f.text.trim().is_empty())
    {
        add("CH22", "warn", "a10", None, None);
    }
    let r = &b.rehearsal;
    if let Some(date) = r.date.as_deref().and_then(instant) {
        let old = ms(now) - ms(date) > 365.0 * DAY_MS;
        let moved = match (r.portfolio_value.filter(|v| *v != 0.0), ctx.portfolio_value) {
            (Some(was), Some(today)) => ((today - was) / was).abs() >= 0.5,
            _ => false,
        };
        if old || moved {
            add("CH23", "warn", "a3", None, None);
        }
    }
    if b.behaviour
        .precommitments
        .iter()
        .any(|c| c.my_words.trim().is_empty())
    {
        add("CH4", "warn", "a8", None, Some(1));
    }
    let mo = &b.behaviour.guardrails.momentum;
    if mo.on && mo.days > 30.0 {
        add("CH24", "error", "a8", None, None);
    }
    if let Some(tz) = b.behaviour.guardrails.quiet_hours.tz.as_deref()
        && !tz.is_empty()
        && !valid_tz(tz)
    {
        add("CH25", "warn", "a8", Some(tz.into()), None);
    }
    out
}

// ── what each answer became (compiled.ts), as keys and values ─────────

pub use dutiva_types::invest::CompiledLine;

/// A number as decimal text with at most `places` decimals, no trailing
/// zeros (`6.6`, `65`).
pub(crate) fn num(n: f64, places: u32) -> String {
    let d = Decimal::from_f64_retain(n)
        .unwrap_or_default()
        .round_dp(places);
    d.normalize().to_string()
}

#[allow(clippy::too_many_lines)]
fn compiled(id: &str, b: &Body, investable: Option<f64>, now: OffsetDateTime) -> Vec<CompiledLine> {
    let mut out: Vec<CompiledLine> = Vec::new();
    let mut line = |kind: &str, key: &str, args: Vec<String>| {
        out.push(CompiledLine {
            kind: kind.into(),
            key: key.into(),
            args,
        });
    };
    let reason = |line: &mut dyn FnMut(&str, &str, Vec<String>), text: &str| {
        if !text.trim().is_empty() {
            line("reason", "reason", vec![text.trim().to_owned()]);
        }
    };
    let p = &b.position;
    match id {
        "a1" => {
            if let Some(r) = runway(p) {
                line("number", "runway", vec![num(r, 1)]);
            }
            if let Some(f) = p.emergency_floor_months {
                line("rule", "floor", vec![num(f, 1)]);
            }
            let high = p
                .debts
                .iter()
                .filter(|d| d.rate_pct > p.debt_rate_threshold_pct)
                .count();
            if high > 0 {
                line("rule", "high_debt", vec![high.to_string()]);
            }
            line("rule", "refresh", vec![]);
        }
        "a2" => {
            for g in b.goals.iter().filter(|g| !g.name.is_empty()) {
                line(
                    "number",
                    "goal",
                    vec![
                        g.name.clone(),
                        g.target_real.map_or_default(|t| num(t.round(), 0)),
                        g.target_date.clone().unwrap_or_default(),
                    ],
                );
                if g.monthly_contribution != 0.0 {
                    line(
                        "number",
                        "goal_monthly",
                        vec![g.name.clone(), num(g.monthly_contribution.round(), 0)],
                    );
                }
                reason(&mut line, &g.notes);
            }
            line(
                "number",
                "base_case",
                vec![num(b.assumptions.rows.equity.base, 1)],
            );
        }
        "a3" => {
            let r = risk_read(b, investable, now);
            if let Some(t) = r.tolerance {
                line("number", "tolerance", vec![num(t, 0)]);
            }
            line("number", "capacity", vec![num(r.capacity_pct, 0)]);
            if let (Some(pr), Some(bind)) = (r.profile, r.binding) {
                line("rule", "binding", vec![pr.into(), num(bind, 0)]);
            }
            reason(&mut line, &b.rehearsal.reason);
        }
        "a4" => {
            for a in b.accounts.iter().filter(|a| a.held) {
                if !a.job.is_empty() {
                    line("number", "account_job", vec![a.kind.clone(), a.job.clone()]);
                }
                if let Some(room) = a.room_available {
                    line(
                        "rule",
                        "account_room",
                        vec![a.kind.clone(), num(room.round(), 0)],
                    );
                }
            }
        }
        "a5" => {
            for s in SLEEVES {
                let (lo, hi) = band_edges(b, s);
                let x = b.allocation.sleeves.get(s);
                line("number", "sleeve", vec![s.into(), num(x.target_pct, 0)]);
                line(
                    "rule",
                    "sleeve_band",
                    vec![s.into(), num(lo, 1), num(hi, 1)],
                );
                reason(&mut line, &x.reason);
            }
            for t in b.allocation.themes.iter().filter(|t| !t.name.is_empty()) {
                line("rule", "theme_cap", vec![t.name.clone(), num(t.cap_pct, 0)]);
                reason(&mut line, &t.reason);
            }
        }
        "a6" => {
            for k in TIERS {
                let x = b.positions.tiers.get(k);
                line(
                    "rule",
                    "tier",
                    vec![
                        k.to_uppercase(),
                        num(x.cost_cap_pct, 1),
                        num(x.market_cap_pct, 1),
                    ],
                );
            }
            for lr in b.positions.let_run.iter().filter(|l| !l.symbol.is_empty()) {
                line("rule", "let_run", vec![lr.symbol.clone()]);
                reason(&mut line, &lr.reason);
            }
            for t in b
                .positions
                .trim_ladders
                .iter()
                .filter(|t| !t.symbol.is_empty())
            {
                line(
                    "rule",
                    "trim",
                    vec![t.symbol.clone(), num(t.above_pct, 0), num(t.trim_to_pct, 0)],
                );
            }
            for c in &b.positions.own_rules {
                match compile_clause(&c.text) {
                    Clause::Rule => line("rule", "text", vec![c.text.trim().to_owned()]),
                    Clause::Reason => reason(&mut line, &c.text),
                    Clause::Missing(_) => {}
                }
                reason(&mut line, &c.reason);
            }
        }
        "a7" => {
            if let Some(m) = monthly_contributions(&b.cash_flow) {
                line("number", "monthly_in", vec![num(m.round(), 0)]);
            }
            line("rule", "underweight_first", vec![]);
            if b.cash_flow.deployment == "split" {
                line(
                    "rule",
                    "windfall",
                    vec![num(b.cash_flow.windfall_months, 1)],
                );
            }
        }
        "a8" => {
            let mut pcs = b.behaviour.precommitments.clone();
            pcs.sort_by(|x, y| x.drawdown_pct.total_cmp(&y.drawdown_pct));
            for c in &pcs {
                line("rule", "precommit", vec![num(c.drawdown_pct, 0)]);
                reason(&mut line, &c.my_words);
            }
            line(
                "rule",
                "cooling_off",
                vec![num(b.behaviour.cooling_off_hours, 0)],
            );
            let g = &b.behaviour.guardrails;
            if let Some(n) = g.max_out_of_plan_per_month {
                line("rule", "max_out", vec![num(n, 0)]);
            }
            if g.momentum.on {
                line(
                    "rule",
                    "momentum",
                    vec![num(g.momentum.days, 0), num(g.momentum.rise_pct, 0)],
                );
            }
            if let Some(h) = g.headline_hours {
                line("rule", "headline", vec![num(h, 0)]);
            }
            if g.quiet_hours.on {
                line(
                    "rule",
                    "quiet",
                    vec![
                        g.quiet_hours.from.clone(),
                        g.quiet_hours.to.clone(),
                        g.quiet_hours
                            .tz
                            .clone()
                            .filter(|t| !t.is_empty())
                            .unwrap_or_else(|| "America/Toronto".into()),
                    ],
                );
            }
            if !g.margin {
                line("rule", "no_margin", vec![]);
            }
            line("rule", "overrides_review", vec![]);
        }
        "a9" => {
            if let Some(f) = b.costs_risks.fee_budget_pct {
                line("rule", "fee_budget", vec![num(f, 2)]);
            }
            for r in &b.costs_risks.risks {
                reason(&mut line, &r.note);
            }
            let pb = &b.costs_risks.playbooks;
            for t in [&pb.income_drop, &pb.windfall, &pb.goal_miss, &pb.life_event] {
                reason(&mut line, t);
            }
        }
        _ => {
            if let Some(d) = &b.governance.annual_review {
                line("rule", "annual_review", vec![d.clone()]);
            }
            for f in &b.governance.falsification {
                reason(&mut line, &f.text);
            }
        }
    }
    out
}

// ── what the screens get ──────────────────────────────────────────────

/// One article's state.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CharterArticleView {
    /// `a1` to `a10`.
    pub id: String,
    /// What blocks signing here.
    pub errors: u32,
    /// What is worth improving here.
    pub warns: u32,
    /// What its answers became.
    pub compiled: Vec<CompiledLine>,
}

/// One capacity factor's points.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CapacityFactorView {
    /// `horizon`, `runway`, `income`, `dependants`, `debt` or `share`.
    pub id: String,
    /// Its points.
    pub points: u32,
    /// Out of.
    pub max: u32,
}

/// The risk read (A3).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RiskReadView {
    /// The deepest drop rehearsed as held, percent; none until every
    /// level is answered.
    pub tolerance_pct: Option<String>,
    /// What the holder's situation can carry, percent.
    pub capacity_pct: String,
    /// Its score out of 100.
    pub capacity_score: u32,
    /// Each factor.
    pub factors: Vec<CapacityFactorView>,
    /// The lower of the two.
    pub binding_pct: Option<String>,
    /// `conservative`, `balanced`, `growth` or `aggressive`.
    pub profile: Option<String>,
    /// The highest return an essential goal needs, percent; none when no
    /// goal needs one or one is out of reach.
    pub need_pct: Option<String>,
    /// What the profile's long-run mix returns in the base case.
    pub profile_return_pct: Option<String>,
    /// `need_above`, `tolerance_above`, `profile_above`.
    pub mismatches: Vec<String>,
}

/// One rehearsal drop, in the holder's dollars.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RehearsalDropView {
    /// The drop, percent.
    pub level: u32,
    /// What is lost.
    pub loss: String,
    /// What is left.
    pub after: String,
    /// The loss in months of take-home pay; none without pay.
    pub months: Option<String>,
    /// The holder's answer: `add`, `hold`, `trim`, `sell`.
    pub answer: Option<String>,
}

/// A goal's math (A2).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GoalMathView {
    /// The goal.
    pub id: String,
    /// `rate`, `funded`, `unreachable` or `unknown`.
    pub required: String,
    /// The return it needs, percent (`rate`).
    pub required_pct: Option<String>,
    /// Funded at the base case, percent.
    pub funded_pct: Option<String>,
    /// The base case it is read at, percent.
    pub base_pct: String,
    /// Add this much a month…
    pub add_monthly: Option<String>,
    /// …or wait this many months (none: more than 600)…
    pub delay_months: Option<u32>,
    /// …or lower the target by this much.
    pub reduce_target: Option<String>,
}

/// An own rule's compile result (A6).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OwnRuleView {
    /// The rule.
    pub id: String,
    /// What it lacks: `number`, `unit` or `subject`; none when it compiles
    /// or is empty.
    pub missing: Option<String>,
}

/// The rules pack's figures (A4).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RulesPackView {
    /// Its version.
    pub version: String,
    /// When it was retrieved.
    pub retrieved: String,
    /// The TFSA's annual limit.
    pub tfsa_limit: String,
    /// The RRSP's share of earned income, percent.
    pub rrsp_pct: String,
    /// The RRSP's dollar limit.
    pub rrsp_limit: String,
    /// The RRSP deadline.
    pub rrsp_deadline: String,
    /// The FHSA's annual limit.
    pub fhsa_annual: String,
    /// The FHSA's lifetime limit.
    pub fhsa_lifetime: String,
    /// T1135's threshold.
    pub foreign_threshold: String,
}

/// Every figure the articles show under their fields.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CharterMathView {
    /// Months the emergency cash covers (A1).
    pub runway_months: Option<String>,
    /// Contributions over take-home pay, percent (A1).
    pub savings_rate_pct: Option<String>,
    /// Each goal (A2).
    pub goals: Vec<GoalMathView>,
    /// What the rehearsal is shown with (A3).
    pub rehearsal_value: String,
    /// False when there are no holdings yet and a round number stands in.
    pub rehearsal_has_value: bool,
    /// Each drop (A3).
    pub rehearsal: Vec<RehearsalDropView>,
    /// The speculation sleeve's money, and what a 70 % fall takes (A3).
    pub speculation_value: Option<String>,
    /// What a 70 % fall takes from it.
    pub speculation_loss: Option<String>,
    /// The risk read (A3).
    pub risk: RiskReadView,
    /// The equity share the asset classes add up to (A5).
    pub equity_pct: String,
    /// What the sleeves add up to, and whether it is off 100 (A5).
    pub sleeve_sum_pct: String,
    /// The sleeves don't add up to 100.
    pub sleeve_sum_off: bool,
    /// Planned contributions a month, and the goals' (A7).
    pub planned_monthly: Option<String>,
    /// What the goals' contributions add up to.
    pub goals_monthly: String,
    /// Fees today: the invested value, the yearly percent, its dollars
    /// and twenty years' drag (A9).
    pub fee_value: Option<String>,
    /// The yearly percent.
    pub fee_pct: Option<String>,
    /// Its dollars a year.
    pub fee_dollars: Option<String>,
    /// What twenty years of it cost.
    pub fee_drag: Option<String>,
    /// Fees today are over the budget.
    pub fee_over: bool,
    /// Each own rule (A6).
    pub own_rules: Vec<OwnRuleView>,
    /// The rules pack (A4).
    pub pack: RulesPackView,
}

/// The draft, as the builder shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CharterDraftView {
    /// Server id.
    pub id: String,
    /// The body, as JSON (the server's shape). The app reads its fields
    /// to fill the forms; every change goes through
    /// [`Core::edit_charter_draft`].
    pub body: String,
    /// Changed on this device and not sent yet.
    pub unsent: bool,
    /// The unsent copy can no longer be compare-written from the server's
    /// current draft state.
    pub conflicted: bool,
    /// The portfolio's base currency.
    pub currency: String,
    /// What is left, errors first.
    pub findings: Vec<CharterFinding>,
    /// Nothing blocks signing.
    pub ready: bool,
    /// The ten articles.
    pub articles: Vec<CharterArticleView>,
    /// The figures under the fields.
    pub math: CharterMathView,
    /// The articles that differ from the Charter in force (`a1` to
    /// `a10`); empty without one.
    pub changed: Vec<String>,
}

#[allow(clippy::too_many_lines)]
fn math_view(b: &Body, ctx: &LintContext) -> CharterMathView {
    let now = ctx.now;
    let risk = risk_read(b, ctx.investable, now);
    let value = ctx.portfolio_value.unwrap_or(FALLBACK_VALUE);
    let pay = b.position.take_home_monthly.filter(|p| *p > 0.0);
    let money = |n: f64| num(n.round(), 0);
    let profile = risk.profile.unwrap_or("balanced");
    let goals = b
        .goals
        .iter()
        .map(|g| {
            let base = blended(goal_mix(g, profile, now), &b.assumptions, "base");
            let r = required_return(g, now);
            let levers = shortfall_levers(g, base, now);
            GoalMathView {
                id: g.id.clone(),
                required: match r {
                    Required::Rate(_) => "rate",
                    Required::Funded => "funded",
                    Required::Unreachable => "unreachable",
                    Required::Unknown => "unknown",
                }
                .into(),
                required_pct: match r {
                    Required::Rate(x) => Some(num(x, 1)),
                    _ => None,
                },
                funded_pct: (r != Required::Unknown)
                    .then(|| funded_ratio(g, base, now).map(|x| num(x * 100.0, 0)))
                    .flatten(),
                base_pct: num(base, 1),
                add_monthly: levers.as_ref().map(|l| money(l.add_monthly)),
                delay_months: levers.as_ref().and_then(|l| l.delay_months),
                reduce_target: levers.as_ref().map(|l| money(l.reduce_target)),
            }
        })
        .collect();
    let rehearsal = REHEARSAL_LEVELS
        .iter()
        .map(|l| {
            let loss = value * f64::from(*l) / 100.0;
            RehearsalDropView {
                level: *l,
                loss: money(loss),
                after: money(value - loss),
                months: pay.map(|p| num(loss / p, 1)),
                answer: b.rehearsal.answers.get(&l.to_string()).cloned(),
            }
        })
        .collect();
    let spec_target = b.allocation.sleeves.speculation.target_pct;
    let spec = spec_target / 100.0 * ctx.investable.unwrap_or(value);
    let sum: f64 = SLEEVES
        .iter()
        .map(|k| b.allocation.sleeves.get(k).target_pct)
        .sum();
    let fees =
        b.costs_risks.weighted_mer_pct.unwrap_or(0.0) + b.costs_risks.fx_cost_pct.unwrap_or(0.0);
    let fee_value = ctx.investable.filter(|_| fees > 0.0);
    let growth = b.assumptions.rows.equity.base / 100.0;
    let drag = |v: f64| v * (1.0 + growth).powi(20) - v * (1.0 + growth - fees / 100.0).powi(20);
    CharterMathView {
        runway_months: runway(&b.position).map(|r| num(r, 1)),
        savings_rate_pct: savings_rate(b).map(|r| num(r, 1)),
        goals,
        rehearsal_value: money(value),
        rehearsal_has_value: ctx.portfolio_value.is_some(),
        rehearsal,
        speculation_value: (spec_target > 0.0).then(|| money(spec)),
        speculation_loss: (spec_target > 0.0).then(|| money(spec * 0.7)),
        risk: RiskReadView {
            tolerance_pct: risk.tolerance.map(|t| num(t, 0)),
            capacity_pct: num(risk.capacity_pct, 0),
            capacity_score: risk.capacity_score,
            factors: risk
                .factors
                .iter()
                .map(|f| CapacityFactorView {
                    id: f.id.into(),
                    points: f.points,
                    max: f.max,
                })
                .collect(),
            binding_pct: risk.binding.map(|x| num(x, 0)),
            profile: risk.profile.map(str::to_owned),
            need_pct: risk.need.filter(|n| n.is_finite()).map(|n| num(n, 1)),
            profile_return_pct: risk.profile_return.map(|x| num(x, 1)),
            mismatches: risk.mismatches.iter().map(|m| (*m).to_owned()).collect(),
        },
        equity_pct: num(equity_share(b), 0),
        sleeve_sum_pct: num(sum, 0),
        sleeve_sum_off: (sum - 100.0).abs() > 0.5,
        planned_monthly: monthly_contributions(&b.cash_flow).map(money),
        goals_monthly: money(b.goals.iter().map(|g| g.monthly_contribution).sum()),
        fee_value: fee_value.map(money),
        fee_pct: fee_value.map(|_| num(fees, 2)),
        fee_dollars: fee_value.map(|v| money(v * fees / 100.0)),
        fee_drag: fee_value.map(|v| money(drag(v))),
        fee_over: b
            .costs_risks
            .fee_budget_pct
            .is_some_and(|budget| fees > budget),
        own_rules: b
            .positions
            .own_rules
            .iter()
            .map(|c| OwnRuleView {
                id: c.id.clone(),
                missing: match compile_clause(&c.text) {
                    Clause::Missing(m) if m != "text" => Some(m.into()),
                    _ => None,
                },
            })
            .collect(),
        pack: RulesPackView {
            version: RULES_PACK.version.into(),
            retrieved: RULES_PACK.retrieved.into(),
            tfsa_limit: num(RULES_PACK.tfsa_limit, 0),
            rrsp_pct: num(RULES_PACK.rrsp_pct, 0),
            rrsp_limit: num(RULES_PACK.rrsp_limit, 0),
            rrsp_deadline: RULES_PACK.rrsp_deadline.into(),
            fhsa_annual: num(RULES_PACK.fhsa_annual, 0),
            fhsa_lifetime: num(RULES_PACK.fhsa_lifetime, 0),
            foreign_threshold: num(RULES_PACK.foreign_threshold, 0),
        },
    }
}

pub(crate) fn draft_view(
    id: &str,
    b: &Body,
    unsent: bool,
    currency: &str,
    ctx: &LintContext,
) -> CharterDraftView {
    let mut findings = lint(b, ctx);
    findings.sort_by_key(|f| u8::from(f.severity != "error"));
    let ready = !findings.iter().any(|f| f.severity == "error");
    let articles = ARTICLES
        .iter()
        .map(|a| {
            let count = |sev: &str| {
                u32::try_from(
                    findings
                        .iter()
                        .filter(|f| f.article == *a && f.severity == sev)
                        .count(),
                )
                .unwrap_or(u32::MAX)
            };
            CharterArticleView {
                id: (*a).into(),
                errors: count("error"),
                warns: count("warn"),
                compiled: compiled(a, b, ctx.investable, ctx.now),
            }
        })
        .collect();
    CharterDraftView {
        id: id.into(),
        body: b.to_value().to_string(),
        unsent,
        conflicted: false,
        currency: currency.into(),
        findings,
        ready,
        articles,
        math: math_view(b, ctx),
        changed: Vec::new(),
    }
}

/// The articles one body changed from another (`changedArticles`).
pub(crate) fn changed_articles(before: &Body, after: &Body) -> Vec<String> {
    let (a, b) = (before.to_value(), after.to_value());
    let keys: [&[&str]; 10] = [
        &["position"],
        &["goals", "assumptions"],
        &["rehearsal"],
        &["accounts", "placementOverrides"],
        &["allocation"],
        &["positions"],
        &["cashFlow"],
        &["behaviour"],
        &["costsRisks"],
        &["governance"],
    ];
    ARTICLES
        .iter()
        .zip(keys)
        .filter(|(_, ks)| ks.iter().any(|k| a.get(*k) != b.get(*k)))
        .map(|(id, _)| (*id).to_owned())
        .collect()
}

// ── edits, each with its rule ─────────────────────────────────────────

/// What kind of value a field takes, and its rule.
#[derive(Debug, Clone, Copy)]
enum Field {
    /// A number or nothing.
    NumOpt,
    /// A number; empty means the default.
    Num(f64),
    /// A number kept between two bounds; empty means the default.
    Clamp(f64, f64, f64),
    /// A whole number, zero or more.
    Count,
    /// A positive number; anything else leaves it.
    Positive,
    /// A number; anything else leaves it.
    Finite,
    /// Free text.
    Text,
    /// A symbol: upper case, trimmed.
    Symbol,
    /// `YYYY-MM-DD` or nothing.
    DateOpt,
    /// `HH:MM`.
    Time,
    /// A zone name (set by the app where the platform knows it).
    Tz,
    /// `true` or `false`.
    Bool,
    /// One of these.
    Choice(&'static [&'static str]),
    /// One of these, or nothing.
    ChoiceOpt(&'static [&'static str]),
    /// Some of these, comma-separated.
    Choices(&'static [&'static str]),
    /// Symbols, comma- or space-separated.
    Symbols,
    /// `MSFT:40, GOOG:20`: each symbol's share, percent.
    Partial,
    /// A rehearsal answer: stamps the day and the value it was shown.
    Answer,
}

const EMPLOYMENT: &[&str] = &["salaried", "hourly", "self_employed", "variable"];
const PRIORITY: &[&str] = &["essential", "important", "aspirational"];
const FLEX: &[&str] = &["fixed", "date_flexible", "amount_flexible"];
const ACCOUNT_LIST: &[&str] = &["tfsa", "rrsp", "fhsa", "lira", "nonreg"];
const BAND: &[&str] = &["abs", "rel"];
const FREQUENCY: &[&str] = &["weekly", "biweekly", "semimonthly", "monthly"];
const DEPLOYMENT: &[&str] = &["recurring", "lump_sum", "split"];

/// The field at a path whose list indexes read as `*`.
#[allow(clippy::too_many_lines)] // one line per field, as the body has them
fn field(shape: &str) -> Option<Field> {
    use Field::{
        Answer, Bool, Choice, ChoiceOpt, Choices, Clamp, Count, DateOpt, Finite, Num, NumOpt,
        Partial, Positive, Symbol, Symbols, Text, Time, Tz,
    };
    Some(match shape {
        "position.takeHomeMonthly"
        | "position.essentialSpendMonthly"
        | "position.otherIncomeMonthly"
        | "position.emergencyCash"
        | "position.emergencyFloorMonths"
        | "position.netWorth"
        | "goals.*.targetReal"
        | "accounts.*.roomAvailable"
        | "accounts.*.contributedThisYear"
        | "accounts.*.foreignCost"
        | "cashFlow.amount"
        | "behaviour.guardrails.maxOutOfPlanPerMonth"
        | "behaviour.guardrails.headlineHours"
        | "costsRisks.feeBudgetPct"
        | "costsRisks.weightedMerPct"
        | "costsRisks.fxCostPct" => NumOpt,
        "position.employment" => ChoiceOpt(EMPLOYMENT),
        "position.debts.*.ratePct"
        | "position.debts.*.balance"
        | "goals.*.assignedBalance"
        | "goals.*.monthlyContribution"
        | "allocation.sleeves.core.targetPct"
        | "allocation.sleeves.conviction.targetPct"
        | "allocation.sleeves.speculation.targetPct"
        | "allocation.assetClasses.cash"
        | "allocation.assetClasses.fixed_income"
        | "allocation.assetClasses.canadian_equity"
        | "allocation.assetClasses.us_equity"
        | "allocation.assetClasses.intl_equity"
        | "allocation.assetClasses.crypto"
        | "allocation.assetClasses.other" => Num(0.0),
        "position.debtRateThresholdPct" => Num(8.0),
        "position.dependants" => Count,
        "allocation.sleeves.core.band.width"
        | "allocation.sleeves.conviction.band.width"
        | "allocation.sleeves.speculation.band.width" => Num(5.0),
        "allocation.themes.*.capPct"
        | "allocation.otherThemeCapPct"
        | "positions.trimLadders.*.abovePct" => Num(15.0),
        "positions.trimLadders.*.trimToPct" => Num(12.0),
        "cashFlow.windfallMonths" => Num(6.0),
        "behaviour.precommitments.*.drawdownPct" => Num(25.0),
        "behaviour.guardrails.momentum.risePct" => Num(20.0),
        "behaviour.coolingOffHours" => Clamp(24.0, 72.0, 48.0),
        // The gate reads 30 days of closes: a wider window never resolves
        // (CH24).
        "behaviour.guardrails.momentum.days" => Clamp(0.0, 30.0, 5.0),
        "positions.tiers.t1.costCapPct"
        | "positions.tiers.t1.marketCapPct"
        | "positions.tiers.t2.costCapPct"
        | "positions.tiers.t2.marketCapPct"
        | "positions.tiers.t3.costCapPct"
        | "positions.tiers.t3.marketCapPct"
        | "positions.tiers.t4.costCapPct"
        | "positions.tiers.t4.marketCapPct" => Positive,
        "assumptions.rows.cash.low"
        | "assumptions.rows.cash.base"
        | "assumptions.rows.cash.high"
        | "assumptions.rows.fixedIncome.low"
        | "assumptions.rows.fixedIncome.base"
        | "assumptions.rows.fixedIncome.high"
        | "assumptions.rows.equity.low"
        | "assumptions.rows.equity.base"
        | "assumptions.rows.equity.high" => Finite,
        "position.debts.*.name"
        | "goals.*.name"
        | "goals.*.notes"
        | "assumptions.source"
        | "rehearsal.reason"
        | "accounts.*.job"
        | "allocation.sleeves.core.reason"
        | "allocation.sleeves.conviction.reason"
        | "allocation.sleeves.speculation.reason"
        | "allocation.themes.*.name"
        | "allocation.themes.*.reason"
        | "positions.letRun.*.reason"
        | "positions.ownRules.*.text"
        | "positions.ownRules.*.reason"
        | "cashFlow.source"
        | "cashFlow.broker"
        | "cashFlow.orderTypeRule"
        | "behaviour.precommitments.*.myWords"
        | "costsRisks.risks.*.note"
        | "costsRisks.playbooks.income_drop"
        | "costsRisks.playbooks.windfall"
        | "costsRisks.playbooks.goal_miss"
        | "costsRisks.playbooks.life_event"
        | "governance.falsification.*.text"
        | "governance.advisorName" => Text,
        "positions.letRun.*.symbol" | "positions.trimLadders.*.symbol" => Symbol,
        "goals.*.targetDate" | "positions.letRun.*.until" | "governance.annualReview" => DateOpt,
        "behaviour.guardrails.quietHours.from" | "behaviour.guardrails.quietHours.to" => Time,
        "behaviour.guardrails.quietHours.tz" => Tz,
        "position.insurance.life"
        | "position.insurance.disability"
        | "position.insurance.criticalIllness"
        | "accounts.*.held"
        | "accounts.*.t1135Reminder"
        | "behaviour.guardrails.margin"
        | "behaviour.guardrails.momentum.on"
        | "behaviour.guardrails.quietHours.on"
        | "costsRisks.risks.*.covered"
        | "governance.quarterly" => Bool,
        "goals.*.priority" => ChoiceOpt(PRIORITY),
        "goals.*.flexibility" => Choice(FLEX),
        "goals.*.accounts" | "allocation.speculationAccounts" => Choices(ACCOUNT_LIST),
        "allocation.sleeves.core.band.type"
        | "allocation.sleeves.conviction.band.type"
        | "allocation.sleeves.speculation.band.type" => Choice(BAND),
        "allocation.themes.*.symbols" => Symbols,
        "allocation.themes.*.partial" => Partial,
        "cashFlow.frequency" => Choice(FREQUENCY),
        "cashFlow.deployment" => Choice(DEPLOYMENT),
        "rehearsal.answers.*" => Answer,
        _ => return None,
    })
}

/// The lists a holder can add to and take from.
const LISTS: &[&str] = &[
    "position.debts",
    "goals",
    "allocation.themes",
    "positions.letRun",
    "positions.trimLadders",
    "positions.ownRules",
    "behaviour.precommitments",
    "governance.falsification",
];

/// A number the holder typed, read as a decimal: `1 234,50`, `1,234.50`,
/// `$500`, `12 %`. The one conversion to the body's number.
pub(crate) fn parse_number(text: &str) -> Option<f64> {
    let s = text.trim();
    let s = s.strip_suffix('%').unwrap_or(s).trim();
    let s = s
        .strip_prefix('$')
        .or_else(|| s.strip_suffix('$'))
        .unwrap_or(s)
        .trim();
    let exact = crate::money::parse_member_decimal(s)?;
    let n = exact.to_f64()?;
    // The Charter's legacy plan representation is a JSON number. Keep that
    // compatibility boundary fail-closed: a decimal binary JSON cannot carry
    // exactly is refused rather than silently reshaped.
    if !n.is_finite() || Decimal::from_str(&n.to_string()).ok()? != exact {
        return None;
    }
    Some(n)
}

fn bad(code: &str) -> CoreError {
    CoreError::Rejected(code.into())
}

fn shape_of(segments: &[&str]) -> String {
    segments
        .iter()
        .map(|s| if s.parse::<usize>().is_ok() { "*" } else { s })
        .collect::<Vec<_>>()
        .join(".")
}

fn slot<'a>(root: &'a mut Value, segments: &[&str]) -> Option<&'a mut Value> {
    segments.iter().try_fold(root, |v, seg| match v {
        Value::Array(a) => a.get_mut(seg.parse::<usize>().ok()?),
        Value::Object(o) => o.get_mut(*seg),
        _ => None,
    })
}

/// The value a field takes from what the holder typed or chose.
#[allow(clippy::too_many_lines)]
fn value_for(f: Field, text: &str, current: &Value) -> Result<Option<Value>> {
    let t = text.trim();
    let number = |v: f64| Value::from(v);
    Ok(Some(match f {
        Field::NumOpt => {
            if t.is_empty() {
                Value::Null
            } else {
                number(parse_number(t).ok_or_else(|| bad("bad_number"))?)
            }
        }
        Field::Num(default) => number(if t.is_empty() {
            default
        } else {
            parse_number(t).ok_or_else(|| bad("bad_number"))?
        }),
        Field::Clamp(lo, hi, default) => number(if t.is_empty() {
            default
        } else {
            parse_number(t)
                .ok_or_else(|| bad("bad_number"))?
                .clamp(lo, hi)
        }),
        Field::Count => number(if t.is_empty() {
            0.0
        } else {
            parse_number(t)
                .ok_or_else(|| bad("bad_number"))?
                .round()
                .max(0.0)
        }),
        Field::Positive => match parse_number(t) {
            Some(v) if v > 0.0 => number(v),
            _ => return Ok(None),
        },
        Field::Finite => match parse_number(t) {
            Some(v) => number(v),
            None => return Ok(None),
        },
        Field::Text => Value::from(text),
        Field::Symbol => Value::from(t.to_uppercase()),
        Field::DateOpt => {
            if t.is_empty() {
                Value::Null
            } else if Date::parse(t, format_description!("[year]-[month]-[day]")).is_ok() {
                Value::from(t)
            } else {
                return Err(bad("bad_date"));
            }
        }
        Field::Time => {
            let ok = t.len() == 5
                && t.as_bytes()[2] == b':'
                && t[..2].parse::<u8>().is_ok_and(|h| h < 24)
                && t[3..].parse::<u8>().is_ok_and(|m| m < 60);
            if !ok {
                return Err(bad("bad_time"));
            }
            Value::from(t)
        }
        Field::Tz => {
            if t.is_empty() {
                Value::Null
            } else {
                Value::from(t)
            }
        }
        Field::Bool => match t {
            "true" => Value::Bool(true),
            "false" => Value::Bool(false),
            _ => return Err(bad("bad_choice")),
        },
        Field::Choice(options) => {
            if !options.contains(&t) {
                return Err(bad("bad_choice"));
            }
            Value::from(t)
        }
        Field::ChoiceOpt(options) => {
            if t.is_empty() {
                Value::Null
            } else if options.contains(&t) {
                Value::from(t)
            } else {
                return Err(bad("bad_choice"));
            }
        }
        Field::Choices(options) => {
            let mut out: Vec<&str> = Vec::new();
            for c in t.split(',').map(str::trim).filter(|c| !c.is_empty()) {
                if !options.contains(&c) {
                    return Err(bad("bad_choice"));
                }
                if !out.contains(&c) {
                    out.push(c);
                }
            }
            json!(out)
        }
        Field::Symbols => json!(
            t.split(|c: char| c == ',' || c.is_whitespace())
                .map(|s| s.trim().to_uppercase())
                .filter(|s| !s.is_empty())
                .collect::<Vec<_>>()
        ),
        Field::Partial => {
            let mut out = serde_json::Map::new();
            for part in t.split(|c: char| c == ',' || c.is_whitespace()) {
                let mut it = part.split(':');
                let (Some(sym), Some(pct)) = (it.next(), it.next()) else {
                    continue;
                };
                if let Some(n) = parse_number(pct).filter(|n| *n > 0.0)
                    && !sym.trim().is_empty()
                {
                    out.insert(sym.trim().to_uppercase(), Value::from(n.min(100.0) / 100.0));
                }
            }
            Value::Object(out)
        }
        Field::Answer => {
            let _ = current;
            if !["add", "hold", "trim", "sell"].contains(&t) {
                return Err(bad("bad_choice"));
            }
            Value::from(t)
        }
    }))
}

/// Applies one edit to a body: `set` a field, `add` to or `remove` from
/// a list, move a waterfall step `up` or `down`.
#[allow(clippy::too_many_lines)]
pub(crate) fn apply_edit(
    b: &Body,
    op: &str,
    path: &str,
    value: &str,
    today: Date,
    portfolio_value: Option<f64>,
    zone: Option<&str>,
) -> Result<Body> {
    let mut root = b.to_value();
    let segments: Vec<&str> = path.split('.').filter(|s| !s.is_empty()).collect();
    let shape = shape_of(&segments);
    match op {
        "set" => {
            let f = field(&shape).ok_or_else(|| bad("unknown_field"))?;
            let (last, parent) = segments.split_last().ok_or_else(|| bad("unknown_field"))?;
            // The rehearsal's answers are keyed by their drop, not listed.
            if matches!(f, Field::Answer)
                && !REHEARSAL_LEVELS.iter().any(|l| l.to_string() == *last)
            {
                return Err(bad("unknown_field"));
            }
            let holder = slot(&mut root, parent).ok_or_else(|| bad("unknown_field"))?;
            let current = holder.get(*last).cloned().unwrap_or(Value::Null);
            let Some(next) = value_for(f, value, &current)? else {
                return Ok(b.clone());
            };
            match holder {
                Value::Object(o) => {
                    o.insert((*last).to_owned(), next);
                }
                _ => return Err(bad("unknown_field")),
            }
            if shape.starts_with("behaviour.guardrails.quietHours.")
                && shape != "behaviour.guardrails.quietHours.tz"
                && let Some(zone) = zone.filter(|z| valid_tz(z))
                && let Some(q) = root.pointer_mut("/behaviour/guardrails/quietHours")
                && (*last != "on" || value.trim() == "true")
            {
                q["tz"] = Value::from(zone);
            }
            if matches!(f, Field::Answer) {
                // The answer is kept with the day and the value it was
                // shown with (CH23 reads both).
                if let Some(r) = root.get_mut("rehearsal") {
                    r["date"] = Value::from(ymd(today));
                    r["portfolioValue"] =
                        Value::from(portfolio_value.unwrap_or(FALLBACK_VALUE).round());
                }
            }
        }
        "add" => {
            if !LISTS.contains(&shape.as_str()) {
                return Err(bad("unknown_list"));
            }
            let item = match shape.as_str() {
                "position.debts" => serde_json::to_value(Debt::default()),
                "goals" => serde_json::to_value(Goal::default()),
                "allocation.themes" => serde_json::to_value(Theme::default()),
                "positions.letRun" => serde_json::to_value(LetRun::default()),
                "positions.trimLadders" => serde_json::to_value(TrimLadder::default()),
                "positions.ownRules" => serde_json::to_value(OwnClause::default()),
                "behaviour.precommitments" => {
                    // The next level not used yet; the first one starts
                    // with the rehearsal's reason in the holder's words.
                    let used: Vec<f64> = b
                        .behaviour
                        .precommitments
                        .iter()
                        .map(|p| p.drawdown_pct)
                        .collect();
                    let next = [25.0, 35.0, 50.0, 15.0]
                        .into_iter()
                        .find(|x| !used.contains(x))
                        .unwrap_or(25.0);
                    serde_json::to_value(PreCommitment {
                        drawdown_pct: next,
                        my_words: if used.is_empty() {
                            b.rehearsal.reason.clone()
                        } else {
                            String::new()
                        },
                        ..PreCommitment::default()
                    })
                }
                _ => serde_json::to_value(Falsification {
                    id: new_id(),
                    text: String::new(),
                }),
            }
            .map_err(|_| bad("unknown_list"))?;
            slot(&mut root, &segments)
                .and_then(Value::as_array_mut)
                .ok_or_else(|| bad("unknown_list"))?
                .push(item);
        }
        "remove" => {
            let (at, parent) = segments.split_last().ok_or_else(|| bad("unknown_list"))?;
            if !LISTS.contains(&shape_of(parent).as_str()) {
                return Err(bad("unknown_list"));
            }
            let i: usize = at.parse().map_err(|_| bad("unknown_list"))?;
            let list = slot(&mut root, parent)
                .and_then(Value::as_array_mut)
                .ok_or_else(|| bad("unknown_list"))?;
            if i >= list.len() {
                return Err(bad("unknown_list"));
            }
            list.remove(i);
        }
        "up" | "down" => {
            let (at, parent) = segments.split_last().ok_or_else(|| bad("unknown_list"))?;
            if shape_of(parent) != "cashFlow.waterfall" {
                return Err(bad("unknown_list"));
            }
            let i: usize = at.parse().map_err(|_| bad("unknown_list"))?;
            let list = slot(&mut root, parent)
                .and_then(Value::as_array_mut)
                .ok_or_else(|| bad("unknown_list"))?;
            let j = if op == "up" {
                i.checked_sub(1)
            } else {
                Some(i + 1)
            };
            if let Some(j) = j.filter(|j| *j < list.len())
                && i < list.len()
            {
                list.swap(i, j);
            }
        }
        _ => return Err(bad("unknown_edit")),
    }
    Body::read(&root).ok_or_else(|| bad("unknown_field"))
}

// ── the store and the server ──────────────────────────────────────────

fn tx_meta_set(tx: &rusqlite::Transaction<'_>, key: &str, value: Option<&str>) -> Result<()> {
    match value {
        Some(v) => tx.execute(
            "INSERT INTO meta (key, value) VALUES (?1, ?2)
             ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            rusqlite::params![key, v],
        )?,
        None => tx.execute("DELETE FROM meta WHERE key = ?1", [key])?,
    };
    Ok(())
}

impl Store {
    fn draft_row(&self) -> Result<Option<(String, Value, Option<i64>)>> {
        Ok(self
            .stored_charters()?
            .charters
            .into_iter()
            .filter(|c| c.status == "draft")
            .max_by_key(|c| c.version)
            .map(|c| (c.id, c.body, c.sync_revision)))
    }

    fn write_unsent_edit(&mut self, id: &str, operation_id: &str, sidecar: &str) -> Result<()> {
        let tx = self.conn.transaction()?;
        tx_meta_set(&tx, DIRTY, Some(id))?;
        tx_meta_set(&tx, DIRTY_OP, Some(operation_id))?;
        tx_meta_set(&tx, DISCARD_OP, None)?;
        tx_meta_set(&tx, UNSENT_DRAFT, Some(sidecar))?;
        tx.commit()?;
        Ok(())
    }

    fn finish_draft_start(&mut self, id: &str, body: &Value, revision: i64) -> Result<()> {
        let tx = self.conn.transaction()?;
        tx_meta_set(&tx, START_REQUEST, None)?;
        tx.execute(
            "INSERT OR REPLACE INTO charters (id, version, status, body, stress_edit, sync_revision)
             VALUES (?1, 0, 'draft', ?2, 0, ?3)",
            rusqlite::params![id, body.to_string(), revision],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Finishes an admitted save unless the device has already read a newer
    /// server lifecycle state. Returns true when that newer state makes the
    /// response stale; nothing is overwritten or discarded in that case.
    fn complete_draft_save(
        &mut self,
        id: &str,
        body: &Value,
        revision: i64,
        clear_unsent: bool,
        sidecar_update: Option<&str>,
    ) -> Result<bool> {
        let tx = self.conn.transaction()?;
        let current = tx
            .query_row(
                "SELECT status, sync_revision FROM charters WHERE id = ?1",
                [id],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, Option<i64>>(1)?)),
            )
            .optional()?;
        let stale = match current {
            Some((status, current_revision)) if status == "draft" => {
                current_revision.is_none_or(|current| current > revision)
            }
            _ => true,
        };
        if stale {
            drop(tx);
            return Ok(true);
        }
        tx.execute(
            "UPDATE charters SET body = ?1, sync_revision = ?2
             WHERE id = ?3 AND status = 'draft'",
            rusqlite::params![body.to_string(), revision, id],
        )?;
        if clear_unsent {
            tx_meta_set(&tx, DIRTY, None)?;
            tx_meta_set(&tx, DIRTY_OP, None)?;
            tx_meta_set(&tx, UNSENT_DRAFT, None)?;
        } else if let Some(sidecar) = sidecar_update {
            tx_meta_set(&tx, UNSENT_DRAFT, Some(sidecar))?;
        }
        tx.commit()?;
        Ok(false)
    }

    fn finish_draft_discard(&mut self, id: Option<&str>) -> Result<()> {
        let tx = self.conn.transaction()?;
        if let Some(id) = id {
            tx.execute(
                "DELETE FROM charters WHERE id = ?1 AND status = 'draft'",
                [id],
            )?;
        }
        tx_meta_set(&tx, DIRTY, None)?;
        tx_meta_set(&tx, DIRTY_OP, None)?;
        tx_meta_set(&tx, DISCARD_OP, None)?;
        tx_meta_set(&tx, UNSENT_DRAFT, None)?;
        tx.commit()?;
        Ok(())
    }

    /// What the lint reads beyond the body: the invested value, the whole
    /// portfolio, held check-ups, logged overrides.
    fn lint_live(&self) -> Result<(Vec<Bet>, Vec<String>)> {
        let bets = self
            .conn
            .prepare(
                "SELECT c.intent, c.status FROM checkups c
                 WHERE EXISTS (SELECT 1 FROM positions p WHERE upper(p.symbol) = upper(c.symbol))",
            )?
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let overrides = self
            .conn
            .prepare("SELECT created_at FROM decisions WHERE kind = 'override'")?
            .query_map([], |r| r.get(0))?
            .collect::<std::result::Result<Vec<String>, _>>()?;
        Ok((bets, overrides))
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl InvestCoreRef<'_> {
    fn parse_unsent_copy(raw: &str) -> Result<(String, Value, Option<i64>)> {
        let value: Value =
            serde_json::from_str(raw).map_err(|_| CoreError::Store("bad_unsent_draft".into()))?;
        let id = value
            .get("id")
            .and_then(Value::as_str)
            .ok_or_else(|| CoreError::Store("bad_unsent_draft".into()))?
            .to_owned();
        let body = value
            .get("body")
            .cloned()
            .ok_or_else(|| CoreError::Store("bad_unsent_draft".into()))?;
        let base_revision = value.get("base_revision").and_then(Value::as_i64);
        Ok((id, body, base_revision))
    }

    fn unsent_copy_json(id: &str, body: &Value, base_revision: Option<i64>) -> String {
        json!({
            "id": id,
            "body": body,
            "base_revision": base_revision,
        })
        .to_string()
    }

    fn read_unsent_copy_in(db: &Store) -> Result<Option<(String, Value, Option<i64>)>> {
        db.meta_get(UNSENT_DRAFT)?
            .as_deref()
            .map(Self::parse_unsent_copy)
            .transpose()
    }

    fn write_unsent_copy_in(
        db: &Store,
        id: &str,
        body: &Value,
        base_revision: Option<i64>,
    ) -> Result<()> {
        db.meta_set(
            UNSENT_DRAFT,
            Some(&Self::unsent_copy_json(id, body, base_revision)),
        )
    }

    fn read_unsent_copy(&self) -> Result<Option<(String, Value, Option<i64>)>> {
        Self::read_unsent_copy_in(&self.db())
    }

    fn write_unsent_copy(&self, id: &str, body: &Value, base_revision: Option<i64>) -> Result<()> {
        Self::write_unsent_copy_in(&self.db(), id, body, base_revision)
    }

    /// The working draft body. While local edits are unsent their durable
    /// sidecar is authoritative: a sync may need the row itself for the
    /// server's newer draft or signed version with the same id.
    fn held_draft(&self) -> Result<Option<(String, Value, Option<i64>)>> {
        let dirty = self.db().meta_get(DIRTY)?;
        if let Some(dirty_id) = dirty
            && let Some((id, body, base_revision)) = self.read_unsent_copy()?
            && id == dirty_id
        {
            return Ok(Some((id, body, base_revision)));
        }
        self.db().draft_row()
    }

    fn draft_only(&self) -> Result<()> {
        if self.remote.domain() == "invest" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    fn lint_context(&self, now: OffsetDateTime) -> Result<(LintContext, String)> {
        let p = self.portfolio()?;
        let parse = |s: &Option<String>| s.as_deref().and_then(|v| v.parse::<f64>().ok());
        let (bets, overrides) = self.db().lint_live()?;
        Ok((
            LintContext {
                now,
                investable: parse(&p.holdings_value),
                portfolio_value: parse(&p.total),
                bets,
                overrides,
            },
            p.base_currency,
        ))
    }

    fn when(now: &str) -> Result<OffsetDateTime> {
        if now.is_empty() {
            Ok(OffsetDateTime::now_utc())
        } else {
            instant(now).ok_or(CoreError::InvalidMessage)
        }
    }

    /// Whether the held unsent copy still has the server draft state it was
    /// made on. This is computed from durable server truth, not from whether
    /// this device happened to observe a failed write.
    fn draft_conflicted(&self, id: &str, base_revision: Option<i64>) -> Result<bool> {
        let db = self.db();
        if db.meta_get(DIRTY)?.as_deref() != Some(id) {
            return Ok(false);
        }
        if base_revision.is_none() {
            // Without a base there is no compare-write authority at all.
            return Ok(true);
        }
        let row = db
            .stored_charters()?
            .charters
            .into_iter()
            .find(|c| c.id == id);
        Ok(match row {
            Some(c) if c.status == "draft" => c.sync_revision != base_revision,
            _ => true,
        })
    }

    fn view_of(
        &self,
        id: &str,
        body: &Body,
        now: OffsetDateTime,
        base_revision: Option<i64>,
    ) -> Result<CharterDraftView> {
        let (ctx, currency) = self.lint_context(now)?;
        let unsent = self.db().meta_get(DIRTY)?.as_deref() == Some(id);
        let conflicted = self.draft_conflicted(id, base_revision)?;
        let mut v = draft_view(id, body, unsent, &currency, &ctx);
        v.conflicted = conflicted;
        if let Some(in_force) = self.in_force_body()? {
            v.changed = changed_articles(&in_force, body);
        }
        Ok(v)
    }

    fn in_force_body(&self) -> Result<Option<Body>> {
        Ok(self
            .db()
            .stored_charters()?
            .charters
            .into_iter()
            .filter(|c| c.status == "signed" && (!c.stress_edit || c.confirmed_at.is_some()))
            .max_by_key(|c| c.version)
            .and_then(|c| Body::read(&c.body)))
    }

    /// The draft as of `now` (RFC 3339 with the holder's offset; the
    /// device's clock when empty); none when there is no draft.
    ///
    /// # Errors
    /// `InvalidMessage` for another product or a bad time; a store
    /// failure.
    pub(crate) fn charter_draft(&self, now: &str) -> Result<Option<CharterDraftView>> {
        self.draft_only()?;
        let now = Self::when(now)?;
        let Some((id, raw, base_revision)) = self.held_draft()? else {
            return Ok(None);
        };
        if let Some(b) = Body::read(&raw) {
            return self.view_of(&id, &b, now, base_revision).map(Some);
        }
        // A stored body that doesn't fit its shape: say so, never read it
        // as clean (CH0).
        let (ctx, currency) = self.lint_context(now)?;
        let mut v = draft_view(&id, &Body::empty(now.date()), false, &currency, &ctx);
        v.conflicted = self.draft_conflicted(&id, base_revision)?;
        v.body = raw.to_string();
        v.findings = vec![CharterFinding {
            id: "CH0".into(),
            severity: "error".into(),
            article: "a1".into(),
            subject: None,
            count: None,
        }];
        v.ready = false;
        Ok(Some(v))
    }

    /// Starts a draft on the server: from the Charter in force when there
    /// is one, else blank with the spec's defaults. A draft that already
    /// exists is returned as it is.
    ///
    /// # Errors
    /// The online errors; a store failure.
    pub(crate) fn start_charter_draft(&self, now: &str) -> Result<CharterDraftView> {
        self.draft_only()?;
        let at = Self::when(now)?;
        if let Some(v) = self.charter_draft(now)? {
            return Ok(v);
        }
        // Creation is a durable operation too: if its response is lost, the
        // retry must carry the same id and the same starting body, not mint a
        // second mutation or reshape the first one from newer state.
        let stored_request = self.db().meta_get(START_REQUEST)?;
        let request = if let Some(raw) = stored_request {
            serde_json::from_str::<Value>(&raw)
                .map_err(|_| CoreError::Store("bad_start_request".into()))?
        } else {
            let body = self
                .in_force_body()?
                .unwrap_or_else(|| Body::empty(at.date()));
            let request = json!({
                "operation_id": Uuid::new_v4().to_string(),
                "body": body.to_value(),
            });
            self.db()
                .meta_set(START_REQUEST, Some(&request.to_string()))?;
            request
        };
        let operation_id = request["operation_id"]
            .as_str()
            .ok_or_else(|| CoreError::Store("bad_start_request".into()))?
            .to_owned();
        let value = request
            .get("body")
            .cloned()
            .ok_or_else(|| CoreError::Store("bad_start_request".into()))?;
        let body =
            Body::read(&value).ok_or_else(|| CoreError::Store("bad_start_request".into()))?;
        let args = json!({
            "p_operation_id": operation_id,
            "p_draft_id": Value::Null,
            "p_base_revision": Value::Null,
            "p_body": value,
            "p_op": "upsert",
        });
        let row = self.charter_online(|token, _| {
            self.remote
                .rpc(token, "invest_charter_draft_sync_write", &args)
        });
        let row = match row {
            Ok(r) => r,
            // One draft per holder: one written elsewhere wins; read it. A
            // committed copy of this operation would have replayed exactly,
            // so this conflict means it was never admitted.
            Err(CoreError::Rejected(code)) if code == "sync_conflict" => {
                self.db().meta_set(START_REQUEST, None)?;
                self.sync()?;
                return self
                    .charter_draft(now)?
                    .ok_or_else(|| bad("draft_not_found"));
            }
            Err(e) => return Err(e),
        };
        let id = row
            .get("id")
            .and_then(Value::as_str)
            .ok_or_else(|| CoreError::Server("bad_response".into()))?
            .to_owned();
        let revision = row
            .get("revision")
            .and_then(Value::as_i64)
            .ok_or_else(|| CoreError::Server("bad_response".into()))?;
        self.db()
            .finish_draft_start(&id, &body.to_value(), revision)?;
        self.view_of(&id, &body, at, Some(revision))
    }

    /// One edit to the draft, on this device at once (`set` a field at
    /// `path`, `add` to or `remove` from a list, move a waterfall step
    /// `up` or `down`). Sent with [`Core::save_charter_draft`].
    ///
    /// # Errors
    /// `Rejected`: `no_draft`, `unknown_field`, `unknown_list`,
    /// `unknown_edit`, `bad_number`, `bad_date`, `bad_time`,
    /// `bad_choice`; a store failure.
    pub(crate) fn edit_charter_draft(
        &self,
        op: &str,
        path: &str,
        value: &str,
        now: &str,
    ) -> Result<CharterDraftView> {
        self.draft_only()?;
        let at = Self::when(now)?;
        let (id, raw, base_revision) = self.held_draft()?.ok_or_else(|| bad("no_draft"))?;
        let body = Body::read(&raw).ok_or_else(|| bad("unknown_field"))?;
        let total = self.portfolio()?.total.and_then(|t| t.parse::<f64>().ok());
        // Quiet hours keep the zone they were set in (A8.3): the device's.
        let zone = crate::member_zone::system_zone()
            .and_then(|z| z.iana_name().map(std::borrow::ToOwned::to_owned));
        let next = apply_edit(&body, op, path, value, at.date(), total, zone.as_deref())?;
        if next != body {
            // A further local edit is a new exact mutation. The id is durable
            // across uncertain sends, but never reused after the facts change.
            // The dirty marker, operation id and working copy commit together:
            // a crash cannot leave the marker without the facts it names.
            let operation_id = Uuid::new_v4().to_string();
            let sidecar = Self::unsent_copy_json(&id, &next.to_value(), base_revision);
            self.db().write_unsent_edit(&id, &operation_id, &sidecar)?;
        }
        self.view_of(&id, &next, at, base_revision)
    }

    /// Sends the draft's unsent changes to the server. Nothing to send is
    /// fine.
    ///
    /// # Errors
    /// The online errors; the changes stay on the device for the next
    /// try.
    pub(crate) fn save_charter_draft(&self) -> Result<()> {
        self.draft_only()?;
        let dirty = self.db().meta_get(DIRTY)?;
        let Some(id) = dirty else {
            return Ok(());
        };
        let Some((draft_id, raw, base_revision)) = self.held_draft()? else {
            // The unsent facts themselves are unavailable, so nothing may be
            // reconstructed or dropped silently. Explicit discard can still
            // clear the local conflict state.
            return Err(bad("sync_conflict"));
        };
        if draft_id != id {
            // The dirty marker and the held facts disagree. That inconsistency
            // is conflict evidence, never permission to drop the local work.
            return Err(bad("sync_conflict"));
        }
        let Some(base_revision) = base_revision else {
            // A pre-cutover cached row has no server ordering fact. Guessing
            // it would turn the first save into overwrite authority.
            return Err(bad("sync_conflict"));
        };
        let existing_op = self.db().meta_get(DIRTY_OP)?;
        let operation_id = if let Some(op) = existing_op {
            op
        } else {
            let op = Uuid::new_v4().to_string();
            self.db().meta_set(DIRTY_OP, Some(&op))?;
            op
        };
        let args = json!({
            "p_operation_id": operation_id,
            "p_draft_id": id,
            "p_base_revision": base_revision,
            "p_body": raw,
            "p_op": "upsert",
        });
        let result = self.charter_online(|token, _| {
            self.remote
                .rpc(token, "invest_charter_draft_sync_write", &args)
        })?;
        if result.get("id").and_then(Value::as_str) != Some(id.as_str()) {
            return Err(CoreError::Server("bad_response".into()));
        }
        let server_revision = result
            .get("revision")
            .and_then(Value::as_i64)
            .ok_or_else(|| CoreError::Server("bad_response".into()))?;
        let mut db = self.db();
        // The admitted revision is also the base of any newer local edit:
        // that edit was made on top of the facts this operation carried.
        // The row is server truth again only once admission succeeds:
        // exactly the body the server accepted, at the revision it returned.
        let clear_unsent = db.meta_get(DIRTY_OP)?.as_deref() == Some(operation_id.as_str());
        let sidecar_update = if clear_unsent {
            None
        } else if let Some((held_id, held_body, _)) = Self::read_unsent_copy_in(&db)?
            && held_id == id
        {
            Some(Self::unsent_copy_json(
                &held_id,
                &held_body,
                Some(server_revision),
            ))
        } else {
            None
        };
        if db.complete_draft_save(
            &id,
            &raw,
            server_revision,
            clear_unsent,
            sidecar_update.as_deref(),
        )? {
            // The mutation may have been admitted, but the device has already
            // read a newer server draft lifecycle. Reconciliation is no longer
            // exact, so the member's copy stays conflicted rather than being
            // rewritten backwards or discarded.
            return Err(bad("sync_conflict"));
        }
        Ok(())
    }

    /// Deletes the draft on the server; the Charter in force stays.
    ///
    /// # Errors
    /// `Rejected("no_draft")`; the online errors.
    pub(crate) fn discard_charter_draft(&self) -> Result<()> {
        self.draft_only()?;
        let dirty = self.db().meta_get(DIRTY)?;
        let Some((id, _, base_revision)) = self.held_draft()? else {
            if dirty.is_some() {
                return self.db().finish_draft_discard(None);
            }
            return Err(bad("no_draft"));
        };
        let Some(base_revision) = base_revision else {
            return Err(bad("sync_conflict"));
        };
        let existing_op = self.db().meta_get(DISCARD_OP)?;
        let operation_id = if let Some(op) = existing_op {
            op
        } else {
            let op = Uuid::new_v4().to_string();
            self.db().meta_set(DISCARD_OP, Some(&op))?;
            op
        };
        let args = json!({
            "p_operation_id": operation_id,
            "p_draft_id": id,
            "p_base_revision": base_revision,
            "p_body": json!({}),
            "p_op": "delete",
        });
        let sent = self.charter_online(|token, _| {
            self.remote
                .rpc(token, "invest_charter_draft_sync_write", &args)
                .map(|_| ())
        });
        if let Err(CoreError::Rejected(code)) = &sent
            && code == "sync_conflict"
        {
            // The compare-write may be refused because another device made a
            // newer draft, or because this draft was already signed/discarded
            // elsewhere. Only the second case makes local discard safe. Read
            // the server before dropping anything.
            let server = self.charter_online(|token, _| self.remote.fetch_charters(token))?;
            if server
                .charters
                .iter()
                .any(|c| c.id == id && c.status == "draft")
            {
                return Err(bad("sync_conflict"));
            }
        } else {
            sent?;
        }
        self.db().finish_draft_discard(Some(&id))
    }

    /// Accepts the server's current Charter draft state, dropping only this
    /// device's unsent working copy. The server is read first: uncertainty
    /// never discards the member's conflicted work.
    ///
    /// # Errors
    /// The online errors; a store failure; `Rejected("sync_conflict")` when
    /// a newer local edit arrived while the server was being read.
    pub(crate) fn accept_server_charter_draft(&self) -> Result<()> {
        self.draft_only()?;
        let operation_before_read = self.db().meta_get(DIRTY_OP)?;
        let server = self.charter_online(|token, _| self.remote.fetch_charters(token))?;
        let mut db = self.db();
        db.replace_charters(&server)?;
        if db.meta_get(DIRTY_OP)? != operation_before_read {
            // A newer local edit arrived while the server was being read.
            // It was not part of the member's choice and is never discarded.
            return Err(bad("sync_conflict"));
        }
        db.meta_set(DIRTY, None)?;
        db.meta_set(DIRTY_OP, None)?;
        db.meta_set(DISCARD_OP, None)?;
        db.meta_set(UNSENT_DRAFT, None)
    }

    /// The draft's unsent body, kept across a sync that read the server's
    /// copy over it (an edit made offline is never lost).
    pub(crate) fn unsent_draft(&self) -> Result<Option<(String, Value, Option<i64>)>> {
        let Some(id) = self.db().meta_get(DIRTY)? else {
            return Ok(None);
        };
        if let Some(held) = self.held_draft()?.filter(|(d, _, _)| *d == id) {
            self.write_unsent_copy(&held.0, &held.1, held.2)?;
            return Ok(Some(held));
        }
        Ok(self.read_unsent_copy()?.filter(|(d, _, _)| *d == id))
    }

    fn charter_online<T>(&self, call: impl Fn(&str, &str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token, &session.user_id) {
            Err(CoreError::SignedOut) => {
                let s = self.renew(&session)?;
                call(&s.access_token, &s.user_id)
            }
            other => other,
        }
    }
}

/// The articles' order, for an interview: `a1` to `a10`.
pub(crate) fn valid_article(a: &str) -> bool {
    ARTICLES.contains(&a)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn now() -> OffsetDateTime {
        instant("2026-11-22T12:00:00Z").unwrap()
    }

    fn ctx() -> LintContext {
        LintContext {
            now: now(),
            investable: Some(50_000.0),
            portfolio_value: Some(54_000.0),
            bets: Vec::new(),
            overrides: Vec::new(),
        }
    }

    fn ids(f: &[CharterFinding]) -> Vec<(String, String)> {
        f.iter()
            .map(|x| (x.id.clone(), x.article.clone()))
            .collect()
    }

    fn edit(b: &Body, op: &str, path: &str, value: &str) -> Body {
        apply_edit(
            b,
            op,
            path,
            value,
            now().date(),
            Some(54_000.0),
            Some("America/Vancouver"),
        )
        .unwrap()
    }

    fn ready_body() -> Body {
        let mut b = Body::empty(now().date());
        for (p, v) in [
            ("position.takeHomeMonthly", "5 000"),
            ("position.essentialSpendMonthly", "3000"),
            ("position.emergencyCash", "18000"),
            ("position.emergencyFloorMonths", "4"),
            ("position.employment", "salaried"),
            ("rehearsal.answers.15", "hold"),
            ("rehearsal.answers.25", "hold"),
            ("rehearsal.answers.35", "trim"),
            ("rehearsal.answers.50", "sell"),
            (
                "allocation.sleeves.core.reason",
                "Because it holds the plan.",
            ),
            (
                "allocation.sleeves.conviction.reason",
                "Because I've checked them.",
            ),
            (
                "allocation.sleeves.speculation.reason",
                "Because I can lose it.",
            ),
            ("allocation.speculationAccounts", "nonreg"),
            ("allocation.assetClasses.us_equity", "25"),
            ("allocation.assetClasses.fixed_income", "25"),
        ] {
            b = edit(&b, "set", p, v);
        }
        b = edit(&b, "add", "goals", "");
        for (p, v) in [
            ("goals.0.name", "House"),
            ("goals.0.targetReal", "60000"),
            ("goals.0.targetDate", "2036-06-01"),
            ("goals.0.priority", "essential"),
            ("goals.0.accounts", "fhsa,tfsa"),
            ("goals.0.assignedBalance", "20000"),
            ("goals.0.monthlyContribution", "300"),
        ] {
            b = edit(&b, "set", p, v);
        }
        b = edit(&b, "add", "governance.falsification", "");
        edit(
            &b,
            "set",
            "governance.falsification.0.text",
            "If the house fund falls behind two years running.",
        )
    }

    #[test]
    fn a_blank_charter_is_the_specs_and_reads_back_whole() {
        let b = Body::empty(now().date());
        let v = b.to_value();
        assert_eq!(v["allocation"]["sleeves"]["core"]["targetPct"], 65.0);
        assert_eq!(v["allocation"]["assetClasses"]["us_equity"], 45.0);
        assert_eq!(v["governance"]["annualReview"], "2027-01-15");
        assert_eq!(v["accounts"].as_array().unwrap().len(), 5);
        assert_eq!(v["accounts"][0]["type"], "tfsa");
        assert_eq!(v["costsRisks"]["risks"].as_array().unwrap().len(), 8);
        assert_eq!(Body::read(&v).unwrap(), b);
        // A body from before a field existed still reads, with defaults.
        let old = json!({ "position": { "takeHomeMonthly": 4000 }, "accounts": [{ "type": "rrsp", "held": true }] });
        let r = Body::read(&old).unwrap();
        assert_eq!(r.position.take_home_monthly, Some(4000.0));
        assert!(r.accounts[1].held);
        assert_eq!(r.behaviour.cooling_off_hours, 48.0);
        // A value that doesn't fit its shape doesn't read.
        assert!(Body::read(&json!({ "goals": "many" })).is_none());
    }

    #[test]
    fn a_blank_draft_is_not_ready_and_says_where() {
        let f = lint(&Body::empty(now().date()), &ctx());
        let got = ids(&f);
        assert!(got.contains(&("CH2".into(), "a1".into())));
        assert!(got.contains(&("CH2".into(), "a2".into())));
        assert!(got.contains(&("REHEARSAL".into(), "a3".into())));
        assert!(got.contains(&("CH22".into(), "a10".into())));
        assert!(f.iter().any(|x| x.severity == "error"));
    }

    #[test]
    fn a_filled_draft_is_ready_and_the_math_reads_it() {
        let b = ready_body();
        let f = lint(&b, &ctx());
        assert!(f.iter().all(|x| x.severity != "error"), "{:?}", ids(&f));
        let v = draft_view("d1", &b, false, "CAD", &ctx());
        assert!(v.ready);
        assert_eq!(v.math.runway_months.as_deref(), Some("6"));
        assert_eq!(v.math.risk.tolerance_pct.as_deref(), Some("25"));
        assert_eq!(v.math.risk.profile.as_deref(), Some("balanced"));
        assert_eq!(v.math.rehearsal[1].loss, "13500");
        assert_eq!(v.math.goals[0].required, "rate");
        let a5 = &v.articles[4];
        assert_eq!(a5.compiled[0].key, "sleeve");
        assert_eq!(a5.compiled[1].args, ["core", "60", "70"]);
    }

    #[test]
    fn the_web_s_rules_catch_what_they_catch() {
        let mut b = ready_body();
        // CH3: sleeves off 100; CH9: speculation where an essential goal's
        // money is; CH12: past the room.
        b = edit(&b, "set", "allocation.sleeves.core.targetPct", "70");
        b = edit(&b, "set", "allocation.speculationAccounts", "tfsa");
        b = edit(&b, "set", "accounts.0.held", "true");
        b = edit(&b, "set", "accounts.0.roomAvailable", "5000");
        b = edit(&b, "set", "accounts.0.contributedThisYear", "6000");
        let got = ids(&lint(&b, &ctx()));
        assert!(got.contains(&("CH3".into(), "a5".into())));
        assert!(got.contains(&("CH9".into(), "a5".into())));
        assert!(got.contains(&("CH12".into(), "a4".into())));
        // CH20: a conviction holding without a healthy check-up.
        let mut c = ctx();
        c.bets = vec![(Some("growth".into()), Some("drifting".into()))];
        assert!(ids(&lint(&ready_body(), &c)).contains(&("CH20".into(), "a6".into())));
    }

    #[test]
    fn clauses_compile_as_the_web_compiles_them() {
        assert_eq!(compile_clause("No single holding above 12%"), Clause::Rule);
        assert_eq!(compile_clause("Because I sleep better"), Clause::Reason);
        assert_eq!(
            compile_clause("Invest for the long term"),
            Clause::Missing("number")
        );
        assert_eq!(
            compile_clause("Keep 12 of them"),
            Clause::Missing("subject")
        );
        assert_eq!(
            compile_clause("No holding above 12 months"),
            Clause::Missing("unit")
        );
        assert_eq!(compile_clause("At most 2 trades a month"), Clause::Rule);
        assert_eq!(compile_clause("Au moins 6 mois de coussin"), Clause::Rule);
        assert_eq!(compile_clause(""), Clause::Missing("text"));
    }

    #[test]
    fn each_edit_keeps_its_rule() {
        let b = Body::empty(now().date());
        let b = edit(&b, "set", "behaviour.coolingOffHours", "200");
        assert_eq!(b.behaviour.cooling_off_hours, 72.0);
        let b = edit(&b, "set", "behaviour.guardrails.momentum.days", "45");
        assert_eq!(b.behaviour.guardrails.momentum.days, 30.0);
        let b = edit(&b, "set", "position.dependants", "2,6");
        assert_eq!(b.position.dependants, 3.0);
        let b = edit(&b, "set", "position.netWorth", "1 234,50");
        assert_eq!(b.position.net_worth, Some(1234.5));
        let b = edit(&b, "set", "position.netWorth", "");
        assert_eq!(b.position.net_worth, None);
        let b = edit(&b, "set", "positions.tiers.t1.costCapPct", "-3");
        assert_eq!(b.positions.tiers.t1.cost_cap_pct, 10.0);
        let b = edit(&b, "set", "rehearsal.answers.25", "hold");
        assert_eq!(b.rehearsal.date.as_deref(), Some("2026-11-22"));
        assert_eq!(b.rehearsal.portfolio_value, Some(54_000.0));
        let b = edit(&b, "add", "allocation.themes", "");
        let b = edit(
            &b,
            "set",
            "allocation.themes.0.partial",
            "msft:40, GOOG:150",
        );
        assert_eq!(b.allocation.themes[0].partial["MSFT"], 0.4);
        assert_eq!(b.allocation.themes[0].partial["GOOG"], 1.0);
        let b = edit(&b, "set", "rehearsal.reason", "I keep going.");
        let b = edit(&b, "add", "behaviour.precommitments", "");
        assert_eq!(b.behaviour.precommitments[0].my_words, "I keep going.");
        assert_eq!(b.behaviour.precommitments[0].drawdown_pct, 25.0);
        let b = edit(&b, "down", "cashFlow.waterfall.0", "");
        assert_eq!(b.cash_flow.waterfall[..2], ["debt", "emergency"]);
        let b = edit(&b, "remove", "allocation.themes.0", "");
        assert_eq!(b.allocation.themes, Vec::<Theme>::new());
        for (op, path, value, code) in [
            ("set", "position.secret", "1", "unknown_field"),
            ("set", "goals.0.name", "x", "unknown_field"),
            ("set", "position.employment", "astronaut", "bad_choice"),
            ("set", "position.netWorth", "lots", "bad_number"),
            ("set", "governance.annualReview", "next year", "bad_date"),
            ("add", "accounts", "", "unknown_list"),
            ("jump", "goals", "", "unknown_edit"),
        ] {
            assert!(
                matches!(
                    apply_edit(&b, op, path, value, now().date(), None, None),
                    Err(CoreError::Rejected(c)) if c == code
                ),
                "{op} {path}"
            );
        }
    }

    #[test]
    fn quiet_hours_keep_the_devices_zone_and_changes_are_named() {
        let b = Body::empty(now().date());
        let on = edit(&b, "set", "behaviour.guardrails.quietHours.on", "true");
        assert_eq!(
            on.behaviour.guardrails.quiet_hours.tz.as_deref(),
            Some("America/Vancouver")
        );
        let off = apply_edit(
            &b,
            "set",
            "behaviour.guardrails.quietHours.on",
            "false",
            now().date(),
            None,
            Some("Europe/Paris"),
        )
        .unwrap();
        assert_eq!(off.behaviour.guardrails.quiet_hours.tz, None);
        assert_eq!(changed_articles(&b, &on), ["a8"]);
        assert_eq!(changed_articles(&b, &b), Vec::<String>::new());
    }

    #[test]
    fn numbers_are_read_as_decimals() {
        assert_eq!(parse_number("1 234,50"), Some(1234.5));
        assert_eq!(parse_number("1,234.50"), Some(1234.5));
        assert_eq!(parse_number("$500"), Some(500.0));
        assert_eq!(parse_number("12 %"), Some(12.0));
        assert_eq!(parse_number("1,234"), None);
        assert_eq!(parse_number("1,23,4"), None);
        assert_eq!(parse_number("x"), None);
        assert_eq!(parse_number("150.123456789012"), Some(150.123_456_789_012));
        assert_eq!(parse_number("150.12345678901234567890123456"), None);
        assert!(parse_number("0.0000000000000000000000000001").is_some());
        assert_eq!(num(6.600_000_000_1, 1), "6.6");
        assert_eq!(num(65.0, 0), "65");
    }
}

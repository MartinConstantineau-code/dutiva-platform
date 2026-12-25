//! Invest's product surface (ADR-0031): steadying, the portfolio, check-ups,
//! trades, the Charter, headlines, Tally, and the shared account/sync/assistant
//! services. It adapts the owned `dutiva_core::InvestCore`; no rule lives here.

use crate::api::core::{
    AgentProposal, AgentRun, AgentSettings, AssistantEvent, AssistantReply, AssistantTurn,
    ChatLine, Failure, FailureKind, LocalProposal, Memory, NewMemory, OwnModel, SyncResult,
    assistant_event, memory,
};
use crate::frb_generated::StreamSink;
use dutiva_core::CashKind;
use flutter_rust_bridge::frb;
use std::path::Path;

/// The memory words carried in from another Dutiva app, or none when what
/// was pasted is not one carried item.
#[frb(sync)]
#[must_use]
pub fn carried_text(raw: String) -> Option<String> {
    dutiva_core::memory::carried_text(&raw)
}

/// Where a person's own model usually listens (Ollama, LM Studio, and the
/// common local ports), for "find it for me".
#[frb(sync)]
#[must_use]
pub fn own_model_suggestions() -> Vec<String> {
    dutiva_core::assistant::OWN_MODEL_SUGGESTIONS
        .iter()
        .map(|s| (*s).to_owned())
        .collect()
}

/// A model's address as the core would keep it, or why not.
#[frb(sync)]
pub fn own_model_address(url: String) -> Result<String, Failure> {
    Ok(dutiva_core::assistant::chat_base(&url)?.0)
}

/// Whether an address is a cloud provider's.
#[frb(sync)]
#[must_use]
pub fn own_model_is_cloud(url: String) -> bool {
    dutiva_core::assistant::chat_base(&url).is_ok_and(|(_, cloud)| cloud)
}

/// The core's version, for the app's "about" line.
#[frb(sync)]
#[must_use]
pub fn core_version() -> String {
    dutiva_core::version().to_owned()
}

/// Installs the shared model store's verified Blink embedding model bytes
/// for memory retrieval in this process. The model never leaves the device.
pub fn install_memory_embedding_model(
    tokenizer_bytes: Vec<u8>,
    model_bytes: Vec<u8>,
    config_bytes: Vec<u8>,
) -> Result<(), Failure> {
    Ok(dutiva_core::ai::install_embedding_model(
        &tokenizer_bytes,
        &model_bytes,
        &config_bytes,
    )?)
}

/// Whether memory retrieval's neural embedding model is installed here.
#[frb(sync)]
#[must_use]
pub fn memory_embedding_model_ready() -> bool {
    dutiva_core::ai::embedding_model_ready()
}

// ------------------------------------------------- Dutiva Invest

/// Deposit or withdrawal.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CashMove {
    /// Money in.
    Deposit,
    /// Money out.
    Withdrawal,
}

/// One account on the ledger screen.
#[derive(Debug, Clone)]
pub struct Account {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub currency: String,
    /// What the server last confirmed.
    pub synced_balance: String,
    /// Synced plus pending entries; shown as "after pending entries".
    pub projected_balance: String,
    pub pending_count: u32,
}

/// One member-owned row write the server definitively refused.
#[derive(Debug, Clone)]
pub struct RejectedRowWrite {
    /// Outbox order; also the dismissal key.
    pub seq: i64,
    /// Server table.
    pub table: String,
    /// Stable row id.
    pub row_id: String,
    /// Stable server refusal code.
    pub error: String,
}

/// Cash in one currency across every account. Currencies never mix.
#[derive(Debug, Clone)]
pub struct CashTotal {
    pub currency: String,
    pub synced: String,
    pub projected: String,
    pub pending_count: u32,
    pub accounts: u32,
}

/// One ledger line.
#[derive(Debug, Clone)]
pub struct Entry {
    pub id: String,
    pub kind: String,
    pub amount: String,
    pub currency: String,
    pub balance_after: Option<String>,
    pub note: Option<String>,
    pub created_at: String,
    /// `synced`, `pending` or `rejected`.
    pub state: String,
    pub error: Option<String>,
    /// Pending and never sent: the app may offer to cancel it.
    pub cancellable: bool,
}

/// One as a row shows it (Invest).
#[derive(Debug, Clone)]
pub struct Headline {
    pub id: String,
    /// Word for word.
    pub title: String,
    /// Set only for a link a browser may open (`http`, `https`).
    pub url: Option<String>,
    pub source: Option<String>,
    pub published_at: Option<String>,
    /// `event`, `news`, `view`, `move` or `filing`.
    pub kind: String,
    /// The instrument's chip; none for the general market.
    pub symbol: Option<String>,
    pub via_theme: Option<String>,
}

/// One day of headlines (Invest).
#[derive(Debug, Clone)]
pub struct NewsDay {
    /// `today`, `yesterday`, `earlier` or `undated`.
    pub when: String,
    /// `YYYY-MM-DD`, the holder's day; none when undated.
    pub day: Option<String>,
    pub rows: Vec<Headline>,
}

/// Headlines for Today or one holding (Invest).
#[derive(Debug, Clone)]
pub struct News {
    /// `owned`, `market` or `holding`.
    pub scope: String,
    /// Today draws none: `anxious` or `drop`.
    pub hidden: Option<String>,
    pub empty: bool,
    pub days: Vec<NewsDay>,
    pub more: u32,
    pub can_show_fewer: bool,
    /// A holding's price stories, folded last.
    pub price: Vec<Headline>,
    pub no_business: bool,
    pub paywalled_hidden: u32,
    pub paywalled_sources: Vec<String>,
    pub show_paywalled: bool,
    pub muted: Vec<String>,
    pub read_at: Option<String>,
}

#[cfg(feature = "invest")]
pub(crate) fn headline(h: dutiva_core::HeadlineView) -> Headline {
    Headline {
        id: h.id,
        title: h.title,
        url: h.url,
        source: h.source,
        published_at: h.published_at,
        kind: h.kind,
        symbol: h.symbol,
        via_theme: h.via_theme,
    }
}

/// One thing left before signing, or worth improving (Invest).
#[derive(Debug, Clone)]
pub struct CharterFinding {
    pub id: String,
    pub severity: String,
    pub article: String,
    pub subject: Option<String>,
    pub count: Option<u32>,
}

/// One line of what an article's answers became: a number the app
/// measures, a rule it checks, or a reason it shows back. The app words
/// `key` and fills it with `args` (decimal numbers, days, names).
#[frb(mirror(CompiledLine))]
pub struct _CompiledLine {
    /// `number`, `rule` or `reason`.
    pub kind: String,
    /// What it says, e.g. `runway`, `sleeve_band`, `reason`.
    pub key: String,
    /// What fills it, in order.
    pub args: Vec<String>,
}

/// One of the draft's ten articles (Invest).
#[derive(Debug, Clone)]
pub struct CharterArticle {
    pub id: String,
    pub errors: u32,
    pub warns: u32,
    pub compiled: Vec<CompiledLine>,
}

/// One capacity factor's points (Invest).
#[derive(Debug, Clone)]
pub struct CapacityFactor {
    pub id: String,
    pub points: u32,
    pub max: u32,
}

/// The risk read: tolerance, capacity, the binding level (Invest).
#[derive(Debug, Clone)]
pub struct RiskRead {
    pub tolerance_pct: Option<String>,
    pub capacity_pct: String,
    pub capacity_score: u32,
    pub factors: Vec<CapacityFactor>,
    pub binding_pct: Option<String>,
    pub profile: Option<String>,
    pub need_pct: Option<String>,
    pub profile_return_pct: Option<String>,
    pub mismatches: Vec<String>,
}

/// One rehearsal drop in the holder's dollars (Invest).
#[derive(Debug, Clone)]
pub struct RehearsalDrop {
    pub level: u32,
    pub loss: String,
    pub after: String,
    pub months: Option<String>,
    pub answer: Option<String>,
}

/// A goal's math: the return it needs and the levers (Invest).
#[derive(Debug, Clone)]
pub struct GoalMath {
    pub id: String,
    pub required: String,
    pub required_pct: Option<String>,
    pub funded_pct: Option<String>,
    pub base_pct: String,
    pub add_monthly: Option<String>,
    pub delay_months: Option<u32>,
    pub reduce_target: Option<String>,
}

/// An own rule's compile result (Invest).
#[derive(Debug, Clone)]
pub struct OwnRule {
    pub id: String,
    pub missing: Option<String>,
}

/// The rules pack's tax figures (Invest).
#[derive(Debug, Clone)]
pub struct RulesPack {
    pub version: String,
    pub retrieved: String,
    pub tfsa_limit: String,
    pub rrsp_pct: String,
    pub rrsp_limit: String,
    pub rrsp_deadline: String,
    pub fhsa_annual: String,
    pub fhsa_lifetime: String,
    pub foreign_threshold: String,
}

/// Every figure the articles show under their fields (Invest).
#[derive(Debug, Clone)]
pub struct CharterMath {
    pub runway_months: Option<String>,
    pub savings_rate_pct: Option<String>,
    pub goals: Vec<GoalMath>,
    pub rehearsal_value: String,
    pub rehearsal_has_value: bool,
    pub rehearsal: Vec<RehearsalDrop>,
    pub speculation_value: Option<String>,
    pub speculation_loss: Option<String>,
    pub risk: RiskRead,
    pub equity_pct: String,
    pub sleeve_sum_pct: String,
    pub sleeve_sum_off: bool,
    pub planned_monthly: Option<String>,
    pub goals_monthly: String,
    pub fee_value: Option<String>,
    pub fee_pct: Option<String>,
    pub fee_dollars: Option<String>,
    pub fee_drag: Option<String>,
    pub fee_over: bool,
    pub own_rules: Vec<OwnRule>,
    pub pack: RulesPack,
}

/// A Charter draft, as the builder shows it (Invest).
#[derive(Debug, Clone)]
pub struct CharterDraft {
    pub id: String,
    pub body: String,
    pub unsent: bool,
    /// The unsent copy can no longer be compare-written from the server's
    /// current draft state.
    pub conflicted: bool,
    pub currency: String,
    pub findings: Vec<CharterFinding>,
    pub ready: bool,
    pub articles: Vec<CharterArticle>,
    pub math: CharterMath,
    /// The articles that differ from the Charter in force.
    pub changed: Vec<String>,
}

#[cfg(feature = "invest")]
fn draft_charter_finding(v: dutiva_core::CharterFinding) -> CharterFinding {
    CharterFinding {
        id: v.id,
        severity: v.severity,
        article: v.article,
        subject: v.subject,
        count: v.count.and_then(|c| u32::try_from(c).ok()),
    }
}

#[cfg(feature = "invest")]
fn draft_charter_article(v: dutiva_core::CharterArticleView) -> CharterArticle {
    CharterArticle {
        id: v.id,
        errors: v.errors,
        warns: v.warns,
        compiled: v.compiled,
    }
}

#[cfg(feature = "invest")]
fn draft_capacity_factor(v: dutiva_core::CapacityFactorView) -> CapacityFactor {
    CapacityFactor {
        id: v.id,
        points: v.points,
        max: v.max,
    }
}

#[cfg(feature = "invest")]
fn draft_risk_read(v: dutiva_core::RiskReadView) -> RiskRead {
    RiskRead {
        tolerance_pct: v.tolerance_pct,
        capacity_pct: v.capacity_pct,
        capacity_score: v.capacity_score,
        factors: v.factors.into_iter().map(draft_capacity_factor).collect(),
        binding_pct: v.binding_pct,
        profile: v.profile,
        need_pct: v.need_pct,
        profile_return_pct: v.profile_return_pct,
        mismatches: v.mismatches,
    }
}

#[cfg(feature = "invest")]
fn draft_rehearsal_drop(v: dutiva_core::RehearsalDropView) -> RehearsalDrop {
    RehearsalDrop {
        level: v.level,
        loss: v.loss,
        after: v.after,
        months: v.months,
        answer: v.answer,
    }
}

#[cfg(feature = "invest")]
fn draft_goal_math(v: dutiva_core::GoalMathView) -> GoalMath {
    GoalMath {
        id: v.id,
        required: v.required,
        required_pct: v.required_pct,
        funded_pct: v.funded_pct,
        base_pct: v.base_pct,
        add_monthly: v.add_monthly,
        delay_months: v.delay_months,
        reduce_target: v.reduce_target,
    }
}

#[cfg(feature = "invest")]
fn draft_own_rule(v: dutiva_core::OwnRuleView) -> OwnRule {
    OwnRule {
        id: v.id,
        missing: v.missing,
    }
}

#[cfg(feature = "invest")]
fn draft_rules_pack(v: dutiva_core::RulesPackView) -> RulesPack {
    RulesPack {
        version: v.version,
        retrieved: v.retrieved,
        tfsa_limit: v.tfsa_limit,
        rrsp_pct: v.rrsp_pct,
        rrsp_limit: v.rrsp_limit,
        rrsp_deadline: v.rrsp_deadline,
        fhsa_annual: v.fhsa_annual,
        fhsa_lifetime: v.fhsa_lifetime,
        foreign_threshold: v.foreign_threshold,
    }
}

#[cfg(feature = "invest")]
fn draft_charter_math(v: dutiva_core::CharterMathView) -> CharterMath {
    CharterMath {
        runway_months: v.runway_months,
        savings_rate_pct: v.savings_rate_pct,
        goals: v.goals.into_iter().map(draft_goal_math).collect(),
        rehearsal_value: v.rehearsal_value,
        rehearsal_has_value: v.rehearsal_has_value,
        rehearsal: v.rehearsal.into_iter().map(draft_rehearsal_drop).collect(),
        speculation_value: v.speculation_value,
        speculation_loss: v.speculation_loss,
        risk: draft_risk_read(v.risk),
        equity_pct: v.equity_pct,
        sleeve_sum_pct: v.sleeve_sum_pct,
        sleeve_sum_off: v.sleeve_sum_off,
        planned_monthly: v.planned_monthly,
        goals_monthly: v.goals_monthly,
        fee_value: v.fee_value,
        fee_pct: v.fee_pct,
        fee_dollars: v.fee_dollars,
        fee_drag: v.fee_drag,
        fee_over: v.fee_over,
        own_rules: v.own_rules.into_iter().map(draft_own_rule).collect(),
        pack: draft_rules_pack(v.pack),
    }
}

#[cfg(feature = "invest")]
pub(crate) fn draft_charter_draft(v: dutiva_core::CharterDraftView) -> CharterDraft {
    CharterDraft {
        id: v.id,
        body: v.body,
        unsent: v.unsent,
        conflicted: v.conflicted,
        currency: v.currency,
        findings: v.findings.into_iter().map(draft_charter_finding).collect(),
        ready: v.ready,
        articles: v.articles.into_iter().map(draft_charter_article).collect(),
        math: draft_charter_math(v.math),
        changed: v.changed,
    }
}

/// One goal as the server last read it (Invest).
#[derive(Debug, Clone)]
pub struct CharterGoalRead {
    pub id: String,
    pub name: String,
    /// `on_track`, `drifting`, `broken` or `unscanned`.
    pub status: String,
    pub funded_pct: Option<String>,
    pub required_pct: Option<String>,
    pub base_pct: Option<String>,
}

/// A falsification test's answer at the annual review (Invest).
#[derive(Debug, Clone)]
pub struct ReviewAnswer {
    pub id: String,
    /// `held`, `failed` or `unclear`.
    pub result: String,
}

/// A drop line the holder set, and their words for it (Invest).
#[derive(Debug, Clone)]
pub struct DropLine {
    pub drawdown_pct: String,
    pub words: String,
}

/// One of the Charter's rules, as the server last read it (Invest).
#[derive(Debug, Clone)]
pub struct CharterRule {
    pub key: String,
    pub subject: Option<String>,
    /// `on_track`, `drifting`, `broken` or `unscanned`.
    pub status: String,
    pub now: Option<String>,
    pub limit: String,
    pub op: String,
}

/// One logged decision (Invest).
#[derive(Debug, Clone)]
pub struct CharterDecision {
    pub id: String,
    pub kind: String,
    pub what: String,
    pub why: String,
    pub expected: Option<String>,
    pub check_at: Option<String>,
    pub due: bool,
    pub outcome: Option<String>,
    pub note: Option<String>,
    pub created_at: String,
}

/// A risk edit waiting before it takes effect (Invest).
#[derive(Debug, Clone)]
pub struct CharterWaiting {
    pub id: String,
    pub version: i64,
    pub effective_at: Option<String>,
    pub can_confirm: bool,
    pub reason: Option<String>,
}

/// The Charter, as the screens show it (Invest).
#[derive(Debug, Clone)]
pub struct Charter {
    /// `none`, `draft`, `unscanned`, or the server's read: `in_policy`,
    /// `drifting`, `breach`, `stale`, `stress`.
    pub state: String,
    pub version: Option<i64>,
    pub signed_at: Option<String>,
    pub signed_name: Option<String>,
    pub stale: Option<String>,
    pub drawdown_pct: Option<String>,
    pub fired: Option<DropLine>,
    pub drop_lines: Vec<DropLine>,
    pub rules: Vec<CharterRule>,
    pub cooling_off_hours: Option<u32>,
    pub annual_review: Option<String>,
    pub review_due: bool,
    pub waiting: Option<CharterWaiting>,
    pub draft_id: Option<String>,
    pub needs_reason: bool,
    pub decisions: Vec<CharterDecision>,
    pub due: u32,
    pub goals: Vec<CharterGoalRead>,
    pub read_at: Option<String>,
}

#[cfg(feature = "invest")]
pub(crate) fn drop_line(l: dutiva_core::DropLineView) -> DropLine {
    DropLine {
        drawdown_pct: l.drawdown_pct,
        words: l.words,
    }
}

/// A change said in words (Invest): `up`, `down` or `flat` (under
/// 0.05 %), and its size in percent, one decimal, never signed.
#[derive(Debug, Clone)]
pub struct ValueChange {
    pub direction: String,
    pub pct: String,
}

#[cfg(feature = "invest")]
fn value_change(c: dutiva_core::Change) -> ValueChange {
    ValueChange {
        direction: c.direction,
        pct: c.pct,
    }
}

/// One holding, marked at the last price the device read (Invest).
/// Amounts are in the portfolio's base currency.
#[derive(Debug, Clone)]
pub struct Holding {
    pub id: String,
    pub account_id: String,
    pub account_name: String,
    pub symbol: String,
    /// The company or fund's name; the ticker when the feed has none.
    pub name: String,
    pub asset_class: String,
    pub quantity: String,
    /// None without an exchange rate.
    pub value: Option<String>,
    /// What was paid for the holding; none without an exchange rate.
    pub cost: Option<String>,
    /// Value less what was paid, signed.
    pub gain: Option<String>,
    pub gain_change: Option<ValueChange>,
    /// Share of the whole book, cash included, in percent.
    pub share_pct: Option<String>,
    /// The share the holder aims for.
    pub target_pct: Option<String>,
    /// `snapshot`, `last_price` or `avg_cost`.
    pub price_source: String,
}

#[cfg(feature = "invest")]
pub(crate) fn holding(h: dutiva_core::HoldingView) -> Holding {
    Holding {
        id: h.id,
        account_id: h.account_id,
        account_name: h.account_name,
        symbol: h.symbol,
        name: h.name,
        asset_class: h.asset_class,
        quantity: h.quantity,
        value: h.value,
        cost: h.cost,
        gain: h.gain,
        gain_change: h.gain_change.map(value_change),
        share_pct: h.share_pct,
        target_pct: h.target_pct,
        price_source: h.price_source,
    }
}

/// The book marked at the last prices (Invest): the total, holdings and
/// cash, what the holdings cost, and every holding in fixed ticker order.
#[derive(Debug, Clone)]
pub struct Portfolio {
    pub base_currency: String,
    /// None when any part has no exchange rate.
    pub total: Option<String>,
    pub holdings_value: Option<String>,
    pub cash: Option<String>,
    pub paid: Option<String>,
    pub vs_paid: Option<ValueChange>,
    pub holdings: Vec<Holding>,
    /// Symbols with no price, valued at what was paid.
    pub unpriced: Vec<String>,
    /// Currencies with no rate to the base currency.
    pub unconverted: Vec<String>,
    pub prices_at: Option<String>,
    /// None before the first sync.
    pub read_at: Option<String>,
}

#[cfg(feature = "invest")]
pub(crate) fn portfolio(p: dutiva_core::PortfolioView) -> Portfolio {
    Portfolio {
        base_currency: p.base_currency,
        total: p.total,
        holdings_value: p.holdings_value,
        cash: p.cash,
        paid: p.paid,
        vs_paid: p.vs_paid.map(value_change),
        holdings: p.holdings.into_iter().map(holding).collect(),
        unpriced: p.unpriced,
        unconverted: p.unconverted,
        prices_at: p.prices_at,
        read_at: p.read_at,
    }
}

/// One entry tranche in a server-computed call (Invest, ADR-0036).
#[derive(Debug, Clone)]
pub struct CallTranche {
    pub n: u32,
    pub level: Option<String>,
    pub basis: String,
    pub when: String,
    pub open: bool,
    pub amount_base: Option<String>,
    pub quantity: Option<String>,
}

/// Non-registered sell context kept with a call.
#[derive(Debug, Clone)]
pub struct CallTaxEstimate {
    pub quantity: Option<String>,
    pub estimated_gain_base: Option<String>,
    pub base_currency: String,
    pub estimated_gain_listing: Option<String>,
    pub listing_currency: String,
    pub superficial_loss_start: Option<String>,
    pub superficial_loss_end: Option<String>,
}

/// One call's exit lines.
#[derive(Debug, Clone)]
pub struct CallExit {
    pub trailing_line: Option<String>,
    pub reference_high: Option<String>,
    pub normal_drop_pct: Option<String>,
    pub trim_above_pct: Option<String>,
    pub trim_to_pct: Option<String>,
    pub let_run: bool,
    pub review_date: Option<String>,
    pub tax: Option<CallTaxEstimate>,
}

/// What sized a call.
#[derive(Debug, Clone)]
pub struct CallSize {
    pub budget_base: Option<String>,
    pub bound: String,
    pub tier: String,
    pub cost_cap_pct: Option<String>,
    pub market_cap_pct: Option<String>,
    pub sell_quantity: Option<String>,
}

/// Where the server would place a call.
#[derive(Debug, Clone)]
pub struct CallPlacement {
    pub account_id: Option<String>,
    pub account_type: Option<String>,
    pub rule: Option<String>,
    pub prefers: Option<String>,
    pub listing_currency: String,
    pub conversion: bool,
    pub orderable: bool,
}

/// Why the server stands where it does.
#[derive(Debug, Clone)]
pub struct CallReason {
    pub code: String,
    pub value: Option<String>,
    pub limit: Option<String>,
}

/// One live server-computed call.
#[derive(Debug, Clone)]
pub struct InvestCall {
    pub id: String,
    pub symbol: String,
    pub asset_class: String,
    pub stance: String,
    pub reasons: Vec<CallReason>,
    pub entry: Vec<CallTranche>,
    pub exit: Option<CallExit>,
    pub size: CallSize,
    pub placement: CallPlacement,
    pub defaults_used: bool,
    pub missing: Vec<String>,
    pub mark: Option<String>,
    pub mark_as_of: Option<String>,
    pub sleeve: Option<String>,
    pub benchmark_symbol: Option<String>,
    pub benchmark_mark: Option<String>,
    pub issued_at: String,
}

#[cfg(feature = "invest")]
fn invest_call(c: dutiva_core::InvestCallView) -> InvestCall {
    InvestCall {
        id: c.id,
        symbol: c.symbol,
        asset_class: c.asset_class,
        stance: c.stance,
        reasons: c
            .reasons
            .into_iter()
            .map(|r| CallReason {
                code: r.code,
                value: r.value,
                limit: r.limit,
            })
            .collect(),
        entry: c
            .entry
            .into_iter()
            .map(|t| CallTranche {
                n: t.n,
                level: t.level,
                basis: t.basis,
                when: t.when,
                open: t.open,
                amount_base: t.amount_base,
                quantity: t.quantity,
            })
            .collect(),
        exit: c.exit.map(|x| CallExit {
            trailing_line: x.trailing_line,
            reference_high: x.reference_high,
            normal_drop_pct: x.normal_drop_pct,
            trim_above_pct: x.trim_above_pct,
            trim_to_pct: x.trim_to_pct,
            let_run: x.let_run,
            review_date: x.review_date,
            tax: x.tax.map(|t| CallTaxEstimate {
                quantity: t.quantity,
                estimated_gain_base: t.estimated_gain_base,
                base_currency: t.base_currency,
                estimated_gain_listing: t.estimated_gain_listing,
                listing_currency: t.listing_currency,
                superficial_loss_start: t.superficial_loss_start,
                superficial_loss_end: t.superficial_loss_end,
            }),
        }),
        size: CallSize {
            budget_base: c.size.budget_base,
            bound: c.size.bound,
            tier: c.size.tier,
            cost_cap_pct: c.size.cost_cap_pct,
            market_cap_pct: c.size.market_cap_pct,
            sell_quantity: c.size.sell_quantity,
        },
        placement: CallPlacement {
            account_id: c.placement.account_id,
            account_type: c.placement.account_type,
            rule: c.placement.rule,
            prefers: c.placement.prefers,
            listing_currency: c.placement.listing_currency,
            conversion: c.placement.conversion,
            orderable: c.placement.orderable,
        },
        defaults_used: c.defaults_used,
        missing: c.missing,
        mark: c.mark,
        mark_as_of: c.mark_as_of,
        sleeve: c.sleeve,
        benchmark_symbol: c.benchmark_symbol,
        benchmark_mark: c.benchmark_mark,
        issued_at: c.issued_at,
    }
}

/// One call's measured result at a horizon.
#[derive(Debug, Clone)]
pub struct InvestCallScore {
    pub call_id: String,
    pub horizon_months: u32,
    pub symbol: String,
    pub asset_class: String,
    pub stance: String,
    pub reasons: Vec<String>,
    pub sleeve: Option<String>,
    pub benchmark_symbol: Option<String>,
    pub symbol_return_pct: Option<String>,
    pub benchmark_return_pct: Option<String>,
    pub excess_vs_benchmark_pct: Option<String>,
    pub excess_vs_doing_nothing_pct: Option<String>,
    pub measured_at: String,
}

#[cfg(feature = "invest")]
fn invest_score(s: dutiva_core::InvestCallScoreView) -> InvestCallScore {
    InvestCallScore {
        call_id: s.call_id,
        horizon_months: s.horizon_months,
        symbol: s.symbol,
        asset_class: s.asset_class,
        stance: s.stance,
        reasons: s.reasons,
        sleeve: s.sleeve,
        benchmark_symbol: s.benchmark_symbol,
        symbol_return_pct: s.symbol_return_pct,
        benchmark_return_pct: s.benchmark_return_pct,
        excess_vs_benchmark_pct: s.excess_vs_benchmark_pct,
        excess_vs_doing_nothing_pct: s.excess_vs_doing_nothing_pct,
        measured_at: s.measured_at,
    }
}

/// Invest's calls and their measured track record.
#[derive(Debug, Clone)]
pub struct InvestCalls {
    pub current: Vec<InvestCall>,
    pub scores: Vec<InvestCallScore>,
    /// The themes Tally researches.
    pub idea_themes: Vec<String>,
    /// Whether the holder edited the themes.
    pub idea_themes_customized: bool,
    /// The latest internal expectation-calibration report envelope as
    /// server-written JSON, or none when no usable report has been read.
    pub calibration_report_json: Option<String>,
    pub read_at: Option<String>,
}

#[cfg(feature = "invest")]
pub(crate) fn invest_calls(v: dutiva_core::InvestCallsView) -> InvestCalls {
    InvestCalls {
        current: v.current.into_iter().map(invest_call).collect(),
        scores: v.scores.into_iter().map(invest_score).collect(),
        idea_themes: v.idea_themes,
        idea_themes_customized: v.idea_themes_customized,
        calibration_report_json: v.calibration_report_json,
        read_at: v.read_at,
    }
}

pub use dutiva_types::invest::{
    CheckInput, CheckupReason, CompiledLine, DriverInput, GoalInput, HeldState, NewPastTrade,
    NewTrade, OvernightItem, RecordTrade, RecurringInput, RuleCondition, RuleConditionInput,
    RuleInput, StressLeg, TallySent, TopicInput, TradeBreak, TradeOutcome, TrendPoint,
};

// flutter_rust_bridge's mirrors compile-check these Invest records and let
// the product surface pass the core's own types.

/// One day on the trend.
#[frb(mirror(TrendPoint))]
pub struct _TrendPoint {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// The book's value that day, exact.
    pub value: String,
}

/// The whole book's value over the daily checks (Invest).
#[derive(Debug, Clone)]
pub struct ValueTrend {
    pub currency: Option<String>,
    pub latest: Option<String>,
    pub latest_day: Option<String>,
    /// The latest value against the one before.
    pub since_last: Option<ValueChange>,
    pub points: Vec<TrendPoint>,
    /// The first point against the last.
    pub over: Option<ValueChange>,
    /// The market index over the same days, said in words.
    pub index: Option<ValueChange>,
    pub index_symbol: String,
}

#[cfg(feature = "invest")]
pub(crate) fn value_trend(t: dutiva_core::ValueTrend) -> ValueTrend {
    ValueTrend {
        currency: t.currency,
        latest: t.latest,
        latest_day: t.latest_day,
        since_last: t.since_last.map(value_change),
        points: t.points,
        over: t.over.map(value_change),
        index: t.index.map(value_change),
        index_symbol: t.index_symbol,
    }
}

/// One thing that changed overnight, in the holder's language.
#[frb(mirror(OvernightItem))]
pub struct _OvernightItem {
    /// Server id.
    pub id: String,
    /// The server's words.
    pub text: String,
}

/// One holding under a "what if".
#[frb(mirror(StressLeg))]
pub struct _StressLeg {
    /// Ticker.
    pub symbol: String,
    /// The company or fund's name.
    pub name: String,
    /// Its value now, in the base currency.
    pub before: Option<String>,
    /// Its value under the shocks.
    pub after: Option<String>,
    /// After less before, signed.
    pub change: Option<String>,
}

/// A trade the holder drafts.
#[frb(mirror(NewTrade))]
pub struct _NewTrade {
    /// An active account.
    pub account_id: String,
    /// Ticker.
    pub symbol: String,
    /// As on the server.
    pub asset_class: String,
    /// `buy` or `sell`.
    pub side: String,
    /// Units.
    pub quantity: String,
    /// `paper` (practice) or `live` (real).
    pub mode: String,
    /// `market` or `limit`.
    pub order_type: String,
    /// Needed for a limit order.
    pub limit_price: Option<String>,
    /// The price the holder expects.
    pub requested_price: Option<String>,
    /// The holder's own words.
    pub note: Option<String>,
}

/// A trade already made elsewhere, recorded after the fact.
#[frb(mirror(NewPastTrade))]
pub struct _NewPastTrade {
    /// An active account.
    pub account_id: String,
    /// Ticker.
    pub symbol: String,
    /// As on the server.
    pub asset_class: String,
    /// `buy` or `sell`.
    pub side: String,
    /// Units.
    pub quantity: String,
    /// The price per unit it went through at.
    pub price: String,
    /// The day, `YYYY-MM-DD`, never in the future; today when none.
    pub filled_on: Option<String>,
}

/// What the holder sends with "I made this trade".
#[frb(mirror(RecordTrade))]
pub struct _RecordTrade {
    /// The price they got; the price asked when none.
    pub price: Option<String>,
    /// Their reason, for a trade outside the plan.
    pub reason: Option<String>,
    /// What they expect to happen (optional).
    pub expected: Option<String>,
    /// Their reason for going past a rule they set.
    pub glass_reason: Option<String>,
    /// The rules that reason is for (the outcome's `needs`).
    pub glass: Vec<String>,
}

/// One part of the Charter's answer: a way the trade is outside the plan,
/// or a rule it goes past (`PlanBreak`, the Invest repo's
/// `src/data/charterTypes.ts`). Each field is set only for the keys that
/// carry it.
#[frb(mirror(TradeBreak))]
pub struct _TradeBreak {
    /// `tier_cap`, `unchecked`, `drawdown_sell`, `monthly_limit`,
    /// `momentum`, `momentum_unknown`, `headline` or `quiet_hours`.
    pub key: String,
    /// The instrument.
    pub symbol: Option<String>,
    /// Its share of the portfolio after the trade (`tier_cap`).
    pub after_pct: Option<String>,
    /// The share the Charter allows new money to take it to (`tier_cap`).
    pub limit_pct: Option<String>,
    /// How far the portfolio is below its high (`drawdown_sell`).
    pub drawdown_pct: Option<String>,
    /// Out-of-plan trades passed this month, and the cap
    /// (`monthly_limit`).
    pub used: Option<u32>,
    /// The cap.
    pub limit: Option<u32>,
    /// The run's length in days (`momentum`, `momentum_unknown`).
    pub days: Option<u32>,
    /// How much it rose (`momentum`).
    pub rose_pct: Option<String>,
    /// How fresh the headline is (`headline`).
    pub hours: Option<u32>,
    /// Quiet hours, `HH:MM` (`quiet_hours`).
    pub from: Option<String>,
    /// Quiet hours' end.
    pub to: Option<String>,
}

/// How "I made this trade" went: the server's answer, in parts.
#[frb(mirror(TradeOutcome))]
pub struct _TradeOutcome {
    /// `done` (recorded; the book is read again), `cooling` (the wait has
    /// started, until `cooling_until`), `needs_reason` (outside the plan:
    /// say why), `reason_short` (fewer than `min_words`), `waiting` (the
    /// wait isn't over), `guardrail` (it goes past a rule the holder set:
    /// say why, for each of `needs`).
    pub kind: String,
    /// The end of the cooling-off.
    pub cooling_until: Option<String>,
    /// The fewest words a reason takes.
    pub min_words: u32,
    /// What the holder wrote in their Charter about these, to read again.
    pub words: Vec<String>,
    /// How it is outside the plan.
    pub breaks: Vec<TradeBreak>,
    /// The rules it goes past.
    pub glass: Vec<TradeBreak>,
    /// The rules still needing a reason.
    pub needs: Vec<String>,
}

/// A recurring contribution to add (no `id`) or change.
#[frb(mirror(RecurringInput))]
pub struct _RecurringInput {
    /// The one to change; none to add one.
    pub id: Option<String>,
    /// An active account.
    pub account_id: String,
    /// In the account's currency.
    pub amount: String,
    /// `weekly` or `monthly`.
    pub cadence: String,
    /// The first (or next) day, `YYYY-MM-DD`; unchanged when none, today
    /// for a new one. Its day of the month anchors the schedule.
    pub next_run_on: Option<String>,
    /// Paused when false.
    pub enabled: bool,
}

/// Why a check-up shows what it shows, as parts the app puts in words.
#[frb(mirror(CheckupReason))]
pub struct _CheckupReason {
    /// `none` (nothing to add), `waiting` (questions waiting, nothing
    /// checked yet), `ok_waiting` (nothing reached, but questions are
    /// waiting), `reached` (a check was reached) or `healing` (nothing
    /// reached now; it heals after more clean checks).
    pub kind: String,
    /// Questions waiting for an answer.
    pub waiting: u32,
    /// For `reached`: `break` or `drift`.
    pub bucket: Option<String>,
    /// For `reached`: `no`, or `unsure` (twice).
    pub answer: Option<String>,
    /// For `reached`: the question.
    pub question: Option<String>,
    /// For `healing`: clean checks still to come.
    pub heal_left: u32,
}

/// A goal as the holder writes it.
#[frb(mirror(GoalInput))]
pub struct _GoalInput {
    /// The goal being changed; `None` for a new one.
    pub id: Option<String>,
    /// The holder's name for it.
    pub title: String,
    /// What it measures: `book_value`, `cash_pct`, `max_weight_pct`,
    /// `unrealized_gain_pct`, `thesis_coverage` or `position_count`.
    pub metric: String,
    /// `gte` (at least) or `lte` (at most).
    pub op: String,
    /// The target, as typed.
    pub target: String,
    /// By when (`YYYY-MM-DD`), when there is a day.
    pub deadline: Option<String>,
}

/// A topic as the holder writes it.
#[frb(mirror(TopicInput))]
pub struct _TopicInput {
    /// The topic being changed; `None` for a new one.
    pub id: Option<String>,
    /// `economy`, `policy`, `sector`, `currency`, `geopolitical` or
    /// `company`.
    pub theme: String,
    /// `tailwind`, `headwind` or `monitor`.
    pub direction: String,
    /// The holdings it touches; none for the whole portfolio.
    pub symbols: Vec<String>,
    /// What to keep an eye on, in the holder's words.
    pub note: Option<String>,
}

/// One condition of an alert rule.
#[frb(mirror(RuleCondition))]
pub struct _RuleCondition {
    /// Its id within the rule (alerts follow it, so a renamed condition
    /// doesn't fire again).
    pub id: String,
    /// One of `RULE_METRICS`.
    pub metric: String,
    /// `lt` (below), `gt` (above) or `between`.
    pub op: String,
    /// The threshold, as a plain number (`5.5`, `-3`).
    pub value: String,
    /// The other end, for `between`.
    pub value2: Option<String>,
    /// What the alert says when it fires.
    pub title: String,
}

/// One condition as the holder writes it.
#[frb(mirror(RuleConditionInput))]
pub struct _RuleConditionInput {
    /// The condition being changed; `None` for a new one.
    pub id: Option<String>,
    /// One of `RULE_METRICS`.
    pub metric: String,
    /// `lt`, `gt` or `between`.
    pub op: String,
    /// The threshold, as typed (`5,5` reads as 5.5).
    pub value: String,
    /// The other end, for `between`.
    pub value2: Option<String>,
    /// What the alert says when it fires.
    pub title: String,
}

/// An alert rule as the holder writes it.
#[frb(mirror(RuleInput))]
pub struct _RuleInput {
    /// The rule being changed; `None` for a new one.
    pub id: Option<String>,
    /// The holder's name for it.
    pub name: String,
    /// `manual`, `daily`, `weekly` or `monthly`.
    pub cadence: String,
    /// Whether it runs.
    pub enabled: bool,
    /// Everything held and watched.
    pub watchlist: bool,
    /// Tickers it watches by name.
    pub symbols: Vec<String>,
    /// Its conditions, one to six.
    pub conditions: Vec<RuleConditionInput>,
}

/// A holding and the state of its check-up, for Today.
#[frb(mirror(HeldState))]
pub struct _HeldState {
    /// Ticker.
    pub symbol: String,
    /// As on the server.
    pub asset_class: String,
    /// Its check-up's shown status; `unscanned` without one.
    pub state: String,
    /// Its check-up, when there is one.
    pub checkup_id: Option<String>,
}

/// One thing that must go right, as the holder writes it.
#[frb(mirror(DriverInput))]
pub struct _DriverInput {
    /// The driver being kept; `None` for a new one.
    pub id: Option<String>,
    /// In the holder's words (240 characters at most).
    pub text: String,
    /// One of `DRIVER_CATEGORIES`.
    pub category: String,
    /// A milestone's date to check it by (`YYYY-MM-DD`).
    pub checkpoint_date: Option<String>,
}

/// A business check (a deal-breaker or an early warning) as the holder
/// writes it: the question asked, and how its condition is measured.
#[frb(mirror(CheckInput))]
pub struct _CheckInput {
    /// The check being changed; `None` for a new one.
    pub id: Option<String>,
    /// `break` (a deal-breaker) or `drift` (an early warning).
    pub bucket: String,
    /// The question (yes means the reason still holds).
    pub question: String,
    /// The condition in the holder's own words, when they give some.
    pub label: Option<String>,
    /// The driver it tests.
    pub driver_id: Option<String>,
    /// What it measures ("Gross margin").
    pub metric: Option<String>,
    /// One of `TRIGGER_OPERATORS`.
    pub operator: Option<String>,
    /// The level, as typed (a number, or a few words).
    pub threshold: Option<String>,
    /// Its unit ("%").
    pub unit: Option<String>,
    /// One of `TRIGGER_PERSISTENCE`.
    pub persistence: Option<String>,
    /// One of `TRIGGER_SOURCES`.
    pub source: Option<String>,
}

/// How sending a message went.
#[frb(mirror(TallySent))]
pub struct _TallySent {
    /// `reply` (Tally answered; the thread is read again) or `crisis`
    /// (the message carried a crisis signal: it was not sent, or the
    /// server answered with its fixed words).
    pub kind: String,
    /// The thread it landed in; none for a crisis turn kept on the
    /// device.
    pub thread_id: Option<String>,
    /// A crisis turn about someone else being hurt: 911 first.
    pub others: bool,
}

/// How one trade went through (Invest).
#[derive(Debug, Clone)]
pub struct TradeFill {
    pub quantity: String,
    pub price: String,
    pub filled_at: String,
}

/// One trade from draft to done (Invest).
#[derive(Debug, Clone)]
pub struct Trade {
    pub id: String,
    pub account_id: String,
    pub account_name: String,
    pub symbol: String,
    pub name: String,
    pub asset_class: String,
    /// `buy` or `sell`.
    pub side: String,
    pub quantity: String,
    /// `paper` (practice) or `live` (real).
    pub mode: String,
    /// `market` or `limit`.
    pub order_type: String,
    pub limit_price: Option<String>,
    pub requested_price: Option<String>,
    pub executed_price: Option<String>,
    pub executed_at: Option<String>,
    pub status: String,
    /// `waiting`, `approved`, `done` or `closed`.
    pub stage: String,
    pub created_at: String,
    pub ends_soon: bool,
    /// The quote's currency; none when unknown.
    pub currency: Option<String>,
    /// `alert`, `import`, `rebalance`, `note` or `you`.
    pub origin: String,
    pub strategy_name: Option<String>,
    pub rebalance_pct: Option<String>,
    pub note: Option<String>,
    pub cooling_until: Option<String>,
    /// Still cooling off: it can't be recorded yet.
    pub cooling: bool,
    pub reason: Option<String>,
    pub error: Option<String>,
    pub fills: Vec<TradeFill>,
    pub average_price: Option<String>,
}

/// One watched instrument (Invest).
#[derive(Debug, Clone)]
pub struct WatchItem {
    pub id: String,
    pub symbol: String,
    pub name: String,
    pub asset_class: String,
    pub price: Option<String>,
    pub currency: Option<String>,
    pub held: bool,
}

/// One recurring contribution (Invest).
#[derive(Debug, Clone)]
pub struct Recurring {
    pub id: String,
    pub account_id: String,
    pub account_name: String,
    pub amount: String,
    pub currency: String,
    /// `weekly` or `monthly`.
    pub cadence: String,
    pub next_run_on: String,
    pub enabled: bool,
}

/// One "what if" shock: a ticker or `ALL` moves by `pct` percent; with
/// `fx`, the base currency moves instead (Invest).
#[derive(Debug, Clone)]
pub struct StressShock {
    pub symbol: String,
    pub pct: String,
    pub fx: bool,
}

/// One saved "what if" (Invest).
#[derive(Debug, Clone)]
pub struct Scenario {
    pub id: String,
    pub name: String,
    pub shocks: Vec<StressShock>,
}

/// Everything the Trades screen shows (Invest).
#[derive(Debug, Clone)]
pub struct Trades {
    pub waiting: Vec<Trade>,
    pub approved: Vec<Trade>,
    pub done: Vec<Trade>,
    pub closed: Vec<Trade>,
    pub ending_soon: u32,
    pub watchlist: Vec<WatchItem>,
    pub recurring: Vec<Recurring>,
    pub scenarios: Vec<Scenario>,
    pub read_at: Option<String>,
}

/// The book under a "what if" (Invest).
#[derive(Debug, Clone)]
pub struct Stress {
    pub base_currency: String,
    pub before: Option<String>,
    pub after: Option<String>,
    pub change: Option<String>,
    pub change_pct: Option<String>,
    pub legs: Vec<StressLeg>,
}

#[cfg(feature = "invest")]
fn trade_of(o: dutiva_core::OrderView) -> Trade {
    Trade {
        id: o.id,
        account_id: o.account_id,
        account_name: o.account_name,
        symbol: o.symbol,
        name: o.name,
        asset_class: o.asset_class,
        side: o.side,
        quantity: o.quantity,
        mode: o.mode,
        order_type: o.order_type,
        limit_price: o.limit_price,
        requested_price: o.requested_price,
        executed_price: o.executed_price,
        executed_at: o.executed_at,
        status: o.status,
        stage: o.stage,
        created_at: o.created_at,
        ends_soon: o.ends_soon,
        currency: o.currency,
        origin: o.origin,
        strategy_name: o.strategy_name,
        rebalance_pct: o.rebalance_pct,
        note: o.note,
        cooling_until: o.cooling_until,
        cooling: o.cooling,
        reason: o.reason,
        error: o.error,
        fills: o
            .fills
            .into_iter()
            .map(|f| TradeFill {
                quantity: f.quantity,
                price: f.price,
                filled_at: f.filled_at,
            })
            .collect(),
        average_price: o.average_price,
    }
}

#[cfg(feature = "invest")]
fn shock_of(s: dutiva_core::Shock) -> StressShock {
    StressShock {
        symbol: s.symbol,
        pct: s.pct,
        fx: s.fx,
    }
}

#[cfg(feature = "invest")]
pub(crate) fn shocks_in(shocks: Vec<StressShock>) -> Vec<dutiva_core::Shock> {
    shocks
        .into_iter()
        .map(|s| dutiva_core::Shock {
            symbol: s.symbol,
            pct: s.pct,
            fx: s.fx,
        })
        .collect()
}

#[cfg(feature = "invest")]
pub(crate) fn trades_of(v: dutiva_core::TradesView) -> Trades {
    let list = |l: Vec<dutiva_core::OrderView>| l.into_iter().map(trade_of).collect();
    Trades {
        waiting: list(v.waiting),
        approved: list(v.approved),
        done: list(v.done),
        closed: list(v.closed),
        ending_soon: v.ending_soon,
        watchlist: v
            .watchlist
            .into_iter()
            .map(|w| WatchItem {
                id: w.id,
                symbol: w.symbol,
                name: w.name,
                asset_class: w.asset_class,
                price: w.price,
                currency: w.currency,
                held: w.held,
            })
            .collect(),
        recurring: v
            .recurring
            .into_iter()
            .map(|r| Recurring {
                id: r.id,
                account_id: r.account_id,
                account_name: r.account_name,
                amount: r.amount,
                currency: r.currency,
                cadence: r.cadence,
                next_run_on: r.next_run_on,
                enabled: r.enabled,
            })
            .collect(),
        scenarios: v
            .scenarios
            .into_iter()
            .map(|s| Scenario {
                id: s.id,
                name: s.name,
                shocks: s.shocks.into_iter().map(shock_of).collect(),
            })
            .collect(),
        read_at: v.read_at,
    }
}

#[cfg(feature = "invest")]
pub(crate) fn stress_of(s: dutiva_core::StressView) -> Stress {
    Stress {
        base_currency: s.base_currency,
        before: s.before,
        after: s.after,
        change: s.change,
        change_pct: s.change_pct,
        legs: s.legs,
    }
}

/// One business check on a check-up, scheduled (Invest): when it is next
/// asked and whether it was reached.
#[derive(Debug, Clone)]
pub struct BusinessCheck {
    pub id: String,
    /// `break` (a deal-breaker) or `drift` (an early warning).
    pub bucket: String,
    pub question: String,
    pub label: Option<String>,
    /// `yes`, `no` or `unsure`.
    pub answer: Option<String>,
    pub answered_at: Option<String>,
    pub fired_as: Option<String>,
    pub due_at: String,
    /// Waiting for an answer: never answered, or due.
    pub due: bool,
    /// The driver it tests.
    pub driver_id: Option<String>,
    /// What it measures, how it compares, the level and its unit.
    pub metric: Option<String>,
    pub operator: Option<String>,
    pub threshold: Option<String>,
    pub unit: Option<String>,
    /// How long it must last, and where it is reported.
    pub persistence: Option<String>,
    pub source: Option<String>,
    /// The condition in the holder's own words, to change it.
    pub own_label: Option<String>,
}

#[cfg(feature = "invest")]
fn business_check(c: dutiva_core::CheckView) -> BusinessCheck {
    BusinessCheck {
        id: c.id,
        bucket: c.bucket,
        question: c.question,
        label: c.label,
        answer: c.answer,
        answered_at: c.answered_at,
        fired_as: c.fired_as,
        due_at: c.due_at,
        due: c.due,
        driver_id: c.driver_id,
        metric: c.metric,
        operator: c.operator,
        threshold: c.threshold,
        unit: c.unit,
        persistence: c.persistence,
        source: c.source,
        own_label: c.own_label,
    }
}

/// One check-up: a holding's standing reason and its questions (Invest).
#[derive(Debug, Clone)]
pub struct Checkup {
    pub id: String,
    pub asset_class: String,
    pub symbol: String,
    pub thesis: String,
    pub intent: String,
    /// `healthy`, `drifting`, `broken`, `awaiting` or `unscanned`.
    pub shown: String,
    pub reason: CheckupReason,
    pub decide_by: Option<String>,
    pub checks: Vec<BusinessCheck>,
    pub held: bool,
    pub last_evaluated_at: Option<String>,
    /// The reason in the holder's own words, to change it.
    pub own_thesis: String,
    /// The kind of bet, when set.
    pub archetype: Option<String>,
    /// What must go right, in order.
    pub drivers: Vec<CheckupDriver>,
    /// The normal drop, percent, when set.
    pub drawdown_min: Option<u32>,
    pub drawdown_max: Option<u32>,
    /// The next review (`earnings`, `date`, `event`), its day, who gave
    /// the day (`market`, `holder`) and whether it is the market's guess.
    pub review_kind: Option<String>,
    pub review_date: Option<String>,
    pub review_from: Option<String>,
    pub review_estimate: bool,
    /// What the holder is not betting on.
    pub not_betting_on: Option<String>,
    /// What is left to finish and worth fixing (`L1`…`L19`).
    pub findings: Vec<ThesisFinding>,
}

/// One thing that must go right (Invest).
#[derive(Debug, Clone)]
pub struct CheckupDriver {
    pub id: String,
    /// In the reader's language when there is one.
    pub text: String,
    /// The holder's own words.
    pub own_text: String,
    pub category: String,
    pub checkpoint_date: Option<String>,
}

/// One thing a check-up still needs (`error`) or would do better with.
#[derive(Debug, Clone)]
pub struct ThesisFinding {
    pub id: String,
    pub error: bool,
    pub count: Option<u32>,
}

/// A kind of bet's starting points: its normal drop and usual role.
#[derive(Debug, Clone)]
pub struct ThesisArchetype {
    pub archetype: String,
    pub min_pct: u32,
    pub max_pct: u32,
    pub role: String,
}

/// One entry of a check-up's history, as parts (Invest).
#[derive(Debug, Clone)]
pub struct CheckupHistoryEntry {
    pub id: String,
    pub kind: String,
    pub created_at: String,
    pub saves: u32,
    pub fields: Vec<String>,
    pub intent: Option<String>,
    pub answer: Option<String>,
    pub question: Option<String>,
    pub reason: Option<String>,
    pub status_from: Option<String>,
    pub status_to: Option<String>,
    pub diffs: Vec<CheckupHistoryDiff>,
    pub marked: bool,
}

/// What an edit did to the checks or the drivers.
#[derive(Debug, Clone)]
pub struct CheckupHistoryDiff {
    pub field: String,
    pub added: Vec<String>,
    pub removed: Vec<String>,
    pub changed: Vec<String>,
}

#[cfg(feature = "invest")]
fn checkup(c: dutiva_core::CheckupView) -> Checkup {
    Checkup {
        id: c.id,
        asset_class: c.asset_class,
        symbol: c.symbol,
        thesis: c.thesis,
        intent: c.intent,
        shown: c.shown,
        reason: c.reason,
        decide_by: c.decide_by,
        checks: c.checks.into_iter().map(business_check).collect(),
        held: c.held,
        last_evaluated_at: c.last_evaluated_at,
        own_thesis: c.own_thesis,
        archetype: c.archetype,
        drivers: c
            .drivers
            .into_iter()
            .map(|d| CheckupDriver {
                id: d.id,
                text: d.text,
                own_text: d.own_text,
                category: d.category,
                checkpoint_date: d.checkpoint_date,
            })
            .collect(),
        drawdown_min: c.drawdown_min,
        drawdown_max: c.drawdown_max,
        review_kind: c.review_kind,
        review_date: c.review_date,
        review_from: c.review_from,
        review_estimate: c.review_estimate,
        not_betting_on: c.not_betting_on,
        findings: c
            .findings
            .into_iter()
            .map(|f| ThesisFinding {
                id: f.id,
                error: f.error,
                count: f.count,
            })
            .collect(),
    }
}

/// One goal, with the server's verdict (Invest).
#[derive(Debug, Clone)]
pub struct InvestGoal {
    pub id: String,
    pub title: String,
    pub metric: String,
    pub op: String,
    pub target: String,
    pub deadline: Option<String>,
    pub shown: String,
    pub observed: Option<String>,
}

/// One topic on the scan board (Invest).
#[derive(Debug, Clone)]
pub struct ScanTopic {
    pub id: String,
    pub theme: String,
    pub direction: String,
    pub symbols: Vec<String>,
    pub note: Option<String>,
    pub last_reviewed_at: Option<String>,
}

/// One alert not dismissed, in the holder's language (Invest).
#[derive(Debug, Clone)]
pub struct InvestAlert {
    pub id: String,
    pub symbol: Option<String>,
    pub text: String,
    /// `new` or `acknowledged`.
    pub status: String,
    pub created_at: String,
}

/// One of the holder's alert rules and its last run (Invest).
#[derive(Debug, Clone)]
pub struct AlertRule {
    pub id: String,
    pub name: String,
    pub enabled: bool,
    pub cadence: String,
    pub last_run_at: Option<String>,
    pub last_run_status: Option<String>,
    /// The conditions that fire an alert, in order.
    pub conditions: Vec<RuleCondition>,
    /// Everything held and watched.
    pub watchlist: bool,
    /// Tickers it watches by name, beside those.
    pub symbols: Vec<String>,
    /// False for a rule that also drafts orders (the web's to change).
    pub editable: bool,
}

/// A check-up to write (no `id`) or change (Invest).
#[derive(Debug, Clone)]
pub struct CheckupInput {
    pub id: Option<String>,
    pub asset_class: String,
    pub symbol: String,
    pub thesis: String,
    pub intent: String,
    /// Why it changes, when it is off track.
    pub reason: Option<String>,
    /// The kind of bet, what must go right, the normal drop (percent, as
    /// typed), the next review and what it isn't betting on.
    pub archetype: Option<String>,
    pub drivers: Vec<DriverInput>,
    pub drawdown_min: Option<String>,
    pub drawdown_max: Option<String>,
    pub review_kind: Option<String>,
    pub review_date: Option<String>,
    pub not_betting_on: Option<String>,
}

/// Everything Check-ups shows (Invest).
#[derive(Debug, Clone)]
pub struct Checkups {
    pub checkups: Vec<Checkup>,
    pub goals: Vec<InvestGoal>,
    pub topics: Vec<ScanTopic>,
    pub alerts: Vec<InvestAlert>,
    pub rules: Vec<AlertRule>,
    pub held: Vec<HeldState>,
    pub waiting: u32,
    pub read_at: Option<String>,
}

#[cfg(feature = "invest")]
pub(crate) fn checkups_of(v: dutiva_core::CheckupsView) -> Checkups {
    Checkups {
        checkups: v.checkups.into_iter().map(checkup).collect(),
        goals: v
            .goals
            .into_iter()
            .map(|g| InvestGoal {
                id: g.id,
                title: g.title,
                metric: g.metric,
                op: g.op,
                target: g.target,
                deadline: g.deadline,
                shown: g.shown,
                observed: g.observed,
            })
            .collect(),
        topics: v
            .topics
            .into_iter()
            .map(|t| ScanTopic {
                id: t.id,
                theme: t.theme,
                direction: t.direction,
                symbols: t.symbols,
                note: t.note,
                last_reviewed_at: t.last_reviewed_at,
            })
            .collect(),
        alerts: v
            .alerts
            .into_iter()
            .map(|a| InvestAlert {
                id: a.id,
                symbol: a.symbol,
                text: a.text,
                status: a.status,
                created_at: a.created_at,
            })
            .collect(),
        rules: v
            .rules
            .into_iter()
            .map(|r| AlertRule {
                id: r.id,
                name: r.name,
                enabled: r.enabled,
                cadence: r.cadence,
                last_run_at: r.last_run_at,
                last_run_status: r.last_run_status,
                conditions: r.conditions,
                watchlist: r.watchlist,
                symbols: r.symbols,
                editable: r.editable,
            })
            .collect(),
        held: v.held,
        waiting: v.waiting,
        read_at: v.read_at,
    }
}

/// Today, as Invest's steadying rules see it (ADR-0013): how the holder
/// feels about money today, whether to ask, and whether amounts are
/// hidden. On this device only; never synced.
#[derive(Debug, Clone)]
pub struct Steady {
    /// `YYYY-MM-DD`, the holder's own calendar day.
    pub day: String,
    /// `settled`, `uneasy`, `anxious` or `skipped`; none before an answer.
    pub feeling: Option<String>,
    /// Show the question on Today.
    pub ask: bool,
    /// Show states and percentages instead of amounts.
    pub amounts_hidden: bool,
    /// The holder chose to see amounts anyway, today only.
    pub amounts_shown_today: bool,
    /// The daily check-in is on (the default).
    pub checkin_on: bool,
    /// "Hide dollar amounts", every day.
    pub hide_amounts: bool,
}

#[cfg(feature = "invest")]
pub(crate) fn steady(v: dutiva_core::SteadyView) -> Steady {
    Steady {
        day: v.day,
        feeling: v.feeling,
        ask: v.ask,
        amounts_hidden: v.amounts_hidden,
        amounts_shown_today: v.amounts_shown_today,
        checkin_on: v.checkin_on,
        hide_amounts: v.hide_amounts,
    }
}

/// One conversation with Tally (Invest).
#[derive(Debug, Clone)]
pub struct TallyThread {
    pub id: String,
    pub title: String,
    pub updated_at: String,
    pub closed: bool,
    /// Kept on this device only: a device model's or the holder's own
    /// (ADR-0015).
    pub on_device: bool,
}

/// One message in a conversation, in the holder's language (Invest).
#[derive(Debug, Clone)]
pub struct TallyMessage {
    pub id: String,
    /// `user` or `assistant`.
    pub role: String,
    pub text: String,
    pub proposed: u32,
    pub warnings: Vec<String>,
    pub undone: bool,
    pub can_undo: bool,
    pub feedback: Option<String>,
    /// A crisis turn's fixed reply: show the 9-8-8 card with it.
    pub crisis: bool,
    pub created_at: String,
}

/// One proposal in the review inbox (Invest).
#[derive(Debug, Clone)]
pub struct TallySuggestion {
    pub id: String,
    pub kind: String,
    pub title: String,
    /// The server's JSON payload, for review-card evidence.
    pub payload: String,
    pub created_at: String,
}

/// Tally's tab (Invest).
#[derive(Debug, Clone)]
pub struct Tally {
    pub threads: Vec<TallyThread>,
    pub suggestions: Vec<TallySuggestion>,
    pub read_at: Option<String>,
}

/// The Invest product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct InvestCore(dutiva_core::InvestCore);

impl InvestCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        dutiva_core::InvestCore::restore_vault_snapshot(Path::new(&db_path), &bytes)
            .map_err(Into::into)
    }

    /// Opens Dutiva Invest: the holder's account, portfolio and assistant memory.
    pub fn open_invest(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<InvestCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::InvestCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(Self)
            .map_err(Into::into)
    }

    /// Invest's preview book: seeded local rows, nobody signed in, no network.
    #[cfg(feature = "preview")]
    pub fn preview() -> Result<InvestCore, Failure> {
        dutiva_core::InvestCore::open_preview()
            .map(Self)
            .map_err(Into::into)
    }

    /// Preview is out of release builds (ADR-0031).
    #[cfg(not(feature = "preview"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn preview() -> Result<InvestCore, Failure> {
        Err(Failure {
            kind: FailureKind::Server,
            code: "unsupported_product".to_owned(),
        })
    }

    /// How many changes the vault has taken since it opened.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
    }
    /// Starts a sign-in code for the candidate's email.
    pub fn request_code(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.request_code(&email)?)
    }
    /// Verifies the emailed sign-in code.
    pub fn verify_code(&self, email: String, code: String) -> Result<(), Failure> {
        Ok(self.0.verify_code(&email, &code)?)
    }
    /// Accepts the emailed sign-in link's landing URL.
    pub fn accept_link(&self, url: String) -> Result<(), Failure> {
        Ok(self.0.accept_link(&url)?)
    }
    /// The signed-in email, if there is one.
    pub fn signed_in_email(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.signed_in_email()?)
    }
    /// Signs out and wipes this product's copy.
    pub fn sign_out(&self) -> Result<(), Failure> {
        Ok(self.0.sign_out()?)
    }
    /// Sends queued changes and reads the candidate's records again.
    pub fn sync(&self) -> Result<SyncResult, Failure> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets how far the assistant may go.
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses or resumes the assistant.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// Runs the assistant's due sweep.
    pub fn agent_run(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now because the person asked.
    pub fn agent_ask(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_ask()?)
    }
    /// Proposals waiting for the person.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_proposals()?)
    }
    /// The assistant's recent log.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Approves a proposal.
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a proposal.
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Undoes a settled proposal where Invest can.
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Brings a proposal back later.
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// Mutes the kind of act a proposal belongs to.
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Unmutes one kind of act.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// Sets the assistant's weekly review day, or clears it.
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_weekly(day)?)
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memories(&self) -> Result<Vec<Memory>, Failure> {
        Ok(self.0.memories()?.into_iter().map(memory).collect())
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memory(&self, id: String) -> Result<Memory, Failure> {
        Ok(memory(self.0.memory(&id)?))
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn remember(&self, new: NewMemory) -> Result<String, Failure> {
        Ok(self.0.remember(&new)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn edit_memory(&self, id: String, text: String, kind: String) -> Result<(), Failure> {
        Ok(self.0.edit_memory(&id, &text, &kind)?)
    }
    /// The words to carry to another Dutiva app (a confirmed memory, not
    /// one kept on this device only).
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn carry_text(&self, id: String) -> Result<String, Failure> {
        Ok(self.0.carry_text(&id)?)
    }
    /// Keeps what the member carried in: `imported`, no assistant consent.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn keep_carried(
        &self,
        text: String,
        kind: String,
        device_only: bool,
    ) -> Result<String, Failure> {
        Ok(self.0.keep_carried(&text, &kind, device_only)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn confirm_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.confirm_memory(&id)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn decline_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.decline_memory(&id)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_memory_consent(&self, id: String, allow: bool) -> Result<(), Failure> {
        Ok(self.0.set_memory_consent(&id, allow)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn retry_memory_sync(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.retry_memory_sync(&id)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn revoke_all_memory_consent(&self) -> Result<(), Failure> {
        Ok(self.0.revoke_all_memory_consent()?)
    }
    /// Returns the memory's id afterwards: moving it to the device gives it a new one.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_memory_device_only(&self, id: String, device_only: bool) -> Result<String, Failure> {
        Ok(self.0.set_memory_device_only(&id, device_only)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn forget_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.forget_memory(&id)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memories_due_for_review(&self) -> Result<Vec<Memory>, Failure> {
        Ok(self
            .0
            .memories_due_for_review()?
            .into_iter()
            .map(memory)
            .collect())
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn answer_memory_review(&self, id: String, still_true: bool) -> Result<(), Failure> {
        Ok(self.0.answer_memory_review(&id, still_true)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_context(&self, limit: u32) -> Result<Vec<Memory>, Failure> {
        Ok(self
            .0
            .assistant_context(limit)?
            .into_iter()
            .map(memory)
            .collect())
    }
    /// Where the assistant thinks on this device: `dutiva`, `device` or
    /// `own`.
    ///
    /// # Errors
    /// A product without an assistant; a vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_brain(&self) -> Result<String, Failure> {
        Ok(self.0.assistant_brain()?)
    }
    /// Chooses where the assistant thinks.
    ///
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_assistant_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_assistant_brain(&brain)?)
    }
    /// The person's own model, if one is kept.
    ///
    /// # Errors
    /// A product without an assistant; a vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn own_model(&self) -> Result<Option<OwnModel>, Failure> {
        Ok(self.0.own_model()?)
    }
    /// Keeps the person's own model and key or token (`Some("")` forgets
    /// it, `None` keeps the one kept for the same address).
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`); `InvalidMessage` for an
    /// empty model name; a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_own_model(&url, &model, key)?)
    }
    /// Forgets the person's own model and its key; the conversations kept
    /// here go too when `forget_talks`.
    ///
    /// # Errors
    /// A vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn clear_own_model(&self, forget_talks: bool) -> Result<(), Failure> {
        Ok(self.0.clear_own_model(forget_talks)?)
    }
    /// The models an address serves.
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`, `needs_key`), `Offline`.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn own_model_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.own_model_probe(&url, key)?)
    }
    /// Builds a turn for a model on this device, after the crisis check;
    /// the person's words are filed (a crisis turn files the fixed reply,
    /// or nothing).
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`,
    /// `thread_not_found`, `dutiva_brain`); another product or language.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<AssistantTurn, Failure> {
        Ok(self.0.assistant_turn(thread_id.as_deref(), &text, &lang)?)
    }
    /// Files a device model's whole reply, kept on this device only.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`), `Server` (`local_empty`); a vault
    /// write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_answer(
        &self,
        thread_id: String,
        message_id: String,
        reply: String,
    ) -> Result<AssistantReply, Failure> {
        Ok(self.0.assistant_answer(&thread_id, &message_id, &reply)?)
    }
    /// A turn with the person's own model, streamed: `turn`, the reply's
    /// pieces as the model writes them, then `done` with the reply as
    /// filed. A crisis turn ends after `turn` and reaches no model.
    /// Cancelling the stream stops it; what arrived is filed.
    ///
    /// # Errors
    /// `Rejected` (`not_own_brain`, `empty_message`, `thread_not_found`,
    /// `needs_key`, `own_model_unreachable`, `own_model_missing`), `Server`.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_own_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        sink: StreamSink<AssistantEvent>,
        cancel_token: Option<String>,
    ) -> Result<(), Failure> {
        let _cancel_guard = dutiva_core::own_transport_cancel_guard(cancel_token);
        self.0
            .assistant_own_send(thread_id.as_deref(), &text, &lang, &mut |e| {
                sink.add(assistant_event(e)).is_ok()
            })?;
        Ok(())
    }
    /// Takes back the person's words (the model could not answer); returns
    /// them.
    ///
    /// # Errors
    /// `InvalidMessage` for words not in that thread; a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_take_back(
        &self,
        thread_id: String,
        message_id: String,
    ) -> Result<String, Failure> {
        Ok(self.0.assistant_take_back(&thread_id, &message_id)?)
    }
    /// What a local model proposed in one conversation, oldest first.
    ///
    /// # Errors
    /// A vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_proposals(&self, thread_id: String) -> Result<Vec<LocalProposal>, Failure> {
        Ok(self.0.assistant_proposals(&thread_id)?)
    }
    /// A one-off ask for a model on this device (`greeting`, `letter` on
    /// `today`): its lines, or none when there is nothing to ask.
    ///
    /// # Errors
    /// `InvalidMessage` for an unknown ask, language or day.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_ask(
        &self,
        kind: String,
        lang: String,
        today: String,
    ) -> Result<Vec<ChatLine>, Failure> {
        Ok(self.0.assistant_ask(&kind, &lang, &today)?)
    }
    /// Files a device model's answer to a one-off ask: the greeting's line,
    /// or the letter, kept.
    ///
    /// # Errors
    /// As `assistant_ask`; a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_asked(
        &self,
        kind: String,
        lang: String,
        today: String,
        reply: String,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.assistant_asked(&kind, &lang, &today, &reply)?)
    }
    /// A copy of everything the member owns, as JSON.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn export_data(&self) -> Result<String, Failure> {
        Ok(self.0.export_data()?)
    }
    /// Erases the account on the server, then forgets this device's copy.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn delete_account(&self) -> Result<(), Failure> {
        Ok(self.0.delete_account()?)
    }

    pub fn last_sync_at(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.last_sync_at()?)
    }

    /// Whether Dutiva cloud AI answers on this build.
    pub fn cloud_ai_on(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_on())
    }

    #[cfg(feature = "invest")]
    pub fn accounts(&self) -> Result<Vec<Account>, Failure> {
        Ok(self
            .0
            .accounts()?
            .into_iter()
            .map(|a| Account {
                id: a.id,
                name: a.name,
                kind: a.kind,
                currency: a.currency,
                synced_balance: a.synced_balance,
                projected_balance: a.projected_balance,
                pending_count: a.pending_count,
            })
            .collect())
    }
    #[cfg(feature = "invest")]
    pub fn entries(&self, account_id: String) -> Result<Vec<Entry>, Failure> {
        Ok(self
            .0
            .entries(&account_id)?
            .into_iter()
            .map(|e| Entry {
                id: e.id,
                kind: e.kind,
                amount: e.amount,
                currency: e.currency,
                balance_after: e.balance_after,
                note: e.note,
                created_at: e.created_at,
                state: e.state,
                error: e.error,
                cancellable: e.cancellable,
            })
            .collect())
    }
    #[cfg(feature = "invest")]
    pub fn record_cash(
        &self,
        account_id: String,
        kind: CashMove,
        amount: String,
        note: Option<String>,
    ) -> Result<String, Failure> {
        let kind = match kind {
            CashMove::Deposit => CashKind::Deposit,
            CashMove::Withdrawal => CashKind::Withdrawal,
        };
        Ok(self
            .0
            .record_cash(&account_id, kind, &amount, note.as_deref())?)
    }
    #[cfg(feature = "invest")]
    pub fn cash_totals(&self) -> Result<Vec<CashTotal>, Failure> {
        Ok(self
            .0
            .cash_totals()?
            .into_iter()
            .map(|t| CashTotal {
                currency: t.currency,
                synced: t.synced,
                projected: t.projected,
                pending_count: t.pending_count,
                accounts: t.accounts,
            })
            .collect())
    }
    /// Takes back an entry that has never left the device.
    #[cfg(feature = "invest")]
    pub fn cancel_pending(&self, op_id: String) -> Result<(), Failure> {
        Ok(self.0.cancel_pending(&op_id)?)
    }
    #[cfg(feature = "invest")]
    pub fn dismiss_rejected(&self, op_id: String) -> Result<(), Failure> {
        Ok(self.0.dismiss_rejected(&op_id)?)
    }
    /// Member-owned row writes the server definitively refused, oldest first.
    #[cfg(feature = "invest")]
    pub fn rejected_row_writes(&self) -> Result<Vec<RejectedRowWrite>, Failure> {
        Ok(self
            .0
            .rejected_row_writes()?
            .into_iter()
            .map(|r| RejectedRowWrite {
                seq: r.seq,
                table: r.table,
                row_id: r.row_id,
                error: r.error,
            })
            .collect())
    }
    /// Dismisses one refused row write after the member has seen it.
    #[cfg(feature = "invest")]
    pub fn dismiss_rejected_row_write(&self, seq: i64) -> Result<(), Failure> {
        Ok(self.0.dismiss_rejected_row_write(seq)?)
    }
    /// Today as the steadying rules see it, for `day` (`YYYY-MM-DD`).
    #[cfg(feature = "invest")]
    pub fn steady(&self, day: String) -> Result<Steady, Failure> {
        Ok(steady(self.0.steady(&day)?))
    }
    /// How the holder feels about money today: `settled`, `uneasy`, `anxious`,
    /// or `skipped`. Stays on this device.
    #[cfg(feature = "invest")]
    pub fn set_money_feeling(&self, day: String, feeling: String) -> Result<Steady, Failure> {
        Ok(steady(self.0.set_money_feeling(&day, &feeling)?))
    }
    /// "Show amounts anyway", for this day only.
    #[cfg(feature = "invest")]
    pub fn show_amounts_today(&self, day: String) -> Result<Steady, Failure> {
        Ok(steady(self.0.show_amounts_today(&day)?))
    }
    /// The daily check-in on or off, and "Hide dollar amounts".
    #[cfg(feature = "invest")]
    pub fn set_steady_settings(&self, checkin_on: bool, hide_amounts: bool) -> Result<(), Failure> {
        Ok(self.0.set_steady_settings(checkin_on, hide_amounts)?)
    }
    /// Deletes every money check-in on this device; the settings stay.
    #[cfg(feature = "invest")]
    pub fn forget_money_feelings(&self) -> Result<(), Failure> {
        Ok(self.0.forget_money_feelings()?)
    }
    /// The book marked at the last prices the device read.
    #[cfg(feature = "invest")]
    pub fn portfolio(&self) -> Result<Portfolio, Failure> {
        Ok(portfolio(self.0.portfolio()?))
    }
    /// Invest's server-computed calls and their measured track record
    /// (ADR-0036); empty where the server refuses the tier.
    #[cfg(feature = "invest")]
    pub fn invest_calls(&self) -> Result<InvestCalls, Failure> {
        Ok(invest_calls(self.0.invest_calls()?))
    }
    /// Asks Tally to research ideas now (internal tier only).
    #[cfg(feature = "invest")]
    pub fn request_invest_ideas(&self) -> Result<(), Failure> {
        Ok(self.0.request_invest_ideas()?)
    }
    /// Replaces the themes Tally researches (internal tier only).
    #[cfg(feature = "invest")]
    pub fn save_invest_idea_themes(&self, themes: Vec<String>) -> Result<(), Failure> {
        Ok(self.0.save_invest_idea_themes(&themes)?)
    }
    /// The whole book's value over the last `days` daily checks (2 to
    /// 400), with the market index over the same days.
    #[cfg(feature = "invest")]
    pub fn value_trend(&self, days: u32) -> Result<ValueTrend, Failure> {
        Ok(value_trend(self.0.value_trend(days)?))
    }
    /// What changed overnight, in `lang` (`en` or `fr`), at most five.
    #[cfg(feature = "invest")]
    pub fn overnight(&self, lang: String) -> Result<Vec<OvernightItem>, Failure> {
        Ok(self.0.overnight(&lang)?)
    }
    /// Everything Check-ups shows, in `lang`, as of `now` (RFC 3339;
    /// empty for the device's clock).
    ///
    /// # Errors
    /// Another product, a bad language or time; a store failure.
    #[cfg(feature = "invest")]
    pub fn checkups(&self, lang: String, now: String) -> Result<Checkups, Failure> {
        Ok(checkups_of(self.0.checkups(&lang, &now)?))
    }
    /// Answers one business check (`yes`, `no` or `unsure`) through the
    /// server; the check-up's new status.
    ///
    /// # Errors
    /// `Rejected` (`invalid_answer`, `check_not_found`), the online errors.
    #[cfg(feature = "invest")]
    pub fn answer_check(
        &self,
        thesis_id: String,
        check_id: String,
        answer: String,
    ) -> Result<String, Failure> {
        Ok(self.0.answer_check(&thesis_id, &check_id, &answer)?)
    }
    /// Adds a question (`break` or `drift`) to a check-up.
    ///
    /// # Errors
    /// `Rejected` (`check_question`, `check_bucket`, `check_max`), the
    /// online errors.
    #[cfg(feature = "invest")]
    pub fn add_check(
        &self,
        thesis_id: String,
        question: String,
        bucket: String,
    ) -> Result<(), Failure> {
        Ok(self.0.add_check(&thesis_id, &question, &bucket)?)
    }
    /// Removes a question; one that was reached needs a reason.
    ///
    /// # Errors
    /// `Rejected` (`rewrite_reason_required`, `check_not_found`), the
    /// online errors.
    #[cfg(feature = "invest")]
    pub fn remove_check(
        &self,
        thesis_id: String,
        check_id: String,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .remove_check(&thesis_id, &check_id, reason.as_deref())?)
    }
    /// Writes a check-up: a new one for a holding, or a change to its
    /// reason or role; its id. One that is off track needs a reason.
    ///
    /// # Errors
    /// `Rejected` (`checkup_text`, `invalid_intent`, `invalid_symbol`,
    /// `invalid_asset_class`, `checkup_exists`, `thesis_not_found`,
    /// `rewrite_reason_required`), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_checkup(&self, checkup: CheckupInput) -> Result<String, Failure> {
        Ok(self.0.save_checkup(&dutiva_core::CheckupInput {
            id: checkup.id,
            asset_class: checkup.asset_class,
            symbol: checkup.symbol,
            thesis: checkup.thesis,
            intent: checkup.intent,
            reason: checkup.reason,
            archetype: checkup.archetype,
            drivers: checkup.drivers,
            drawdown_min: checkup.drawdown_min,
            drawdown_max: checkup.drawdown_max,
            review_kind: checkup.review_kind,
            review_date: checkup.review_date,
            not_betting_on: checkup.not_betting_on,
        })?)
    }
    /// Writes a business check with how it is measured: a new one, or a
    /// change (a reached one loosened needs a reason).
    ///
    /// # Errors
    /// `Rejected` (`check_question`, `check_bucket`, `check_driver`,
    /// `check_operator`, `check_source`, `check_max`, `check_not_found`,
    /// `rewrite_reason_required`, …), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_check(
        &self,
        thesis_id: String,
        check: CheckInput,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.save_check(&thesis_id, &check, reason.as_deref())?)
    }
    /// A check-up's history in `lang`, newest first, days in `now`'s
    /// offset.
    ///
    /// # Errors
    /// `InvalidMessage`, `Rejected("thesis_not_found")`, a store failure.
    #[cfg(feature = "invest")]
    pub fn checkup_history(
        &self,
        thesis_id: String,
        lang: String,
        now: String,
    ) -> Result<Vec<CheckupHistoryEntry>, Failure> {
        Ok(self
            .0
            .checkup_history(&thesis_id, &lang, &now)?
            .into_iter()
            .map(|e| CheckupHistoryEntry {
                id: e.id,
                kind: e.kind,
                created_at: e.created_at,
                saves: e.saves,
                fields: e.fields,
                intent: e.intent,
                answer: e.answer,
                question: e.question,
                reason: e.reason,
                status_from: e.status_from,
                status_to: e.status_to,
                diffs: e
                    .diffs
                    .into_iter()
                    .map(|d| CheckupHistoryDiff {
                        field: d.field,
                        added: d.added,
                        removed: d.removed,
                        changed: d.changed,
                    })
                    .collect(),
                marked: e.marked,
            })
            .collect())
    }
    /// Every kind of bet with its starting points.
    #[cfg(feature = "invest")]
    pub fn thesis_archetypes(&self) -> Vec<ThesisArchetype> {
        self.0
            .thesis_archetypes()
            .into_iter()
            .map(|a| ThesisArchetype {
                archetype: a.archetype,
                min_pct: a.min_pct,
                max_pct: a.max_pct,
                role: a.role,
            })
            .collect()
    }
    /// Writes a goal; its id.
    ///
    /// # Errors
    /// `Rejected` (`goal_title`, `goal_metric`, `goal_op`, `goal_target`,
    /// `invalid_date`, `goal_not_found`), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_goal(&self, goal: GoalInput) -> Result<String, Failure> {
        Ok(self.0.save_goal(&goal)?)
    }
    /// Deletes a goal.
    ///
    /// # Errors
    /// `Rejected("goal_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn delete_goal(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_goal(&id)?)
    }
    /// Writes a topic; its id.
    ///
    /// # Errors
    /// `Rejected` (`topic_theme`, `topic_direction`, `invalid_symbol`,
    /// `topic_symbols`, `topic_note`, `topic_not_found`), the online
    /// errors.
    #[cfg(feature = "invest")]
    pub fn save_topic(&self, topic: TopicInput) -> Result<String, Failure> {
        Ok(self.0.save_topic(&topic)?)
    }
    /// Marks a topic as looked at today.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn review_topic(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.review_topic(&id)?)
    }
    /// Deletes a topic.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn delete_topic(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_topic(&id)?)
    }
    /// Deletes a check-up and its questions.
    ///
    /// # Errors
    /// `Rejected("thesis_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn delete_checkup(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_checkup(&id)?)
    }
    /// Writes an alert rule: a new one, or a change to an editable one.
    ///
    /// # Errors
    /// `Rejected` (`rule_name`, `invalid_cadence`, `rule_conditions`,
    /// `rule_metric`, `rule_op`, `rule_value`, `rule_title`,
    /// `invalid_symbol`, `rule_scope`, `rule_not_found`,
    /// `rule_not_editable`), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_rule(&self, rule: RuleInput) -> Result<(), Failure> {
        Ok(self.0.save_rule(&rule)?)
    }
    /// Turns an alert rule on or off.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn set_rule_enabled(&self, id: String, enabled: bool) -> Result<(), Failure> {
        Ok(self.0.set_rule_enabled(&id, enabled)?)
    }
    /// Deletes an alert rule.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn delete_rule(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_rule(&id)?)
    }
    /// Adds an account (`external` or `paper`, in `CAD` or `USD`); its id.
    ///
    /// # Errors
    /// `Rejected` (`account_name`, `invalid_kind`, `invalid_currency`),
    /// the online errors.
    #[cfg(feature = "invest")]
    pub fn add_account(
        &self,
        name: String,
        kind: String,
        currency: String,
    ) -> Result<String, Failure> {
        Ok(self.0.add_account(&name, &kind, &currency)?)
    }
    /// Renames an account.
    ///
    /// # Errors
    /// `Rejected("account_name")`, `AccountNotFound`, the online errors.
    #[cfg(feature = "invest")]
    pub fn rename_account(&self, id: String, name: String) -> Result<(), Failure> {
        Ok(self.0.rename_account(&id, &name)?)
    }
    /// An alert's triage: `new`, `acknowledged` or `dismissed`.
    ///
    /// # Errors
    /// `Rejected("invalid_status")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn set_alert_status(&self, id: String, status: String) -> Result<(), Failure> {
        Ok(self.0.set_alert_status(&id, &status)?)
    }
    /// Everything the Trades screen shows, as of `now` (RFC 3339; empty
    /// for the device's clock).
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    #[cfg(feature = "invest")]
    pub fn trades(&self, now: String) -> Result<Trades, Failure> {
        Ok(trades_of(self.0.trades(&now)?))
    }
    /// Drafts a trade for the holder to review; its id.
    ///
    /// # Errors
    /// `Rejected` (`invalid_side`, `invalid_quantity`, `invalid_price`,
    /// `invalid_symbol`, `limit_price_required`, `account_not_found`, …),
    /// the online errors.
    #[cfg(feature = "invest")]
    pub fn draft_trade(&self, trade: NewTrade) -> Result<String, Failure> {
        Ok(self.0.draft_trade(&trade)?)
    }
    /// Approves a draft for later.
    ///
    /// # Errors
    /// `Rejected` (`order_not_found`, `order_not_open`), the online errors.
    #[cfg(feature = "invest")]
    pub fn approve_trade(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.approve_trade(&id)?)
    }
    /// Cancels an open trade.
    ///
    /// # Errors
    /// `Rejected` (`order_not_found`, `order_not_open`), the online errors.
    #[cfg(feature = "invest")]
    pub fn cancel_trade(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.cancel_trade(&id)?)
    }
    /// "I made this trade", through the server and its Charter.
    ///
    /// # Errors
    /// `Rejected` (`order_not_open`, `invalid_price`, the server's own),
    /// the online errors.
    #[cfg(feature = "invest")]
    pub fn record_trade(&self, id: String, record: RecordTrade) -> Result<TradeOutcome, Failure> {
        Ok(self.0.record_trade(&id, &record)?)
    }
    /// Records a trade already made elsewhere.
    ///
    /// # Errors
    /// `Rejected` (as a draft, `invalid_date`, the server's own), the
    /// online errors.
    #[cfg(feature = "invest")]
    pub fn record_past_trade(&self, trade: NewPastTrade) -> Result<(), Failure> {
        Ok(self.0.record_past_trade(&trade)?)
    }
    /// A dividend paid on a holding.
    ///
    /// # Errors
    /// `InvalidAmount`; `Rejected` (`position_not_found`), the online
    /// errors.
    #[cfg(feature = "invest")]
    pub fn record_dividend(
        &self,
        account_id: String,
        symbol: String,
        amount: String,
    ) -> Result<(), Failure> {
        Ok(self.0.record_dividend(&account_id, &symbol, &amount)?)
    }
    /// A split on a holding: `ratio` new units for each one held.
    ///
    /// # Errors
    /// `Rejected` (`invalid_ratio`, `position_not_found`), the online
    /// errors.
    #[cfg(feature = "invest")]
    pub fn record_split(
        &self,
        account_id: String,
        symbol: String,
        ratio: String,
    ) -> Result<(), Failure> {
        Ok(self.0.record_split(&account_id, &symbol, &ratio)?)
    }
    /// Adds an instrument to the watchlist.
    ///
    /// # Errors
    /// `Rejected` (`invalid_symbol`, `already_watched`), the online errors.
    #[cfg(feature = "invest")]
    pub fn watch(&self, symbol: String, asset_class: String) -> Result<(), Failure> {
        Ok(self.0.watch(&symbol, &asset_class)?)
    }
    /// Takes an instrument off the watchlist.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn unwatch(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.unwatch(&id)?)
    }
    /// Adds or changes a recurring contribution.
    ///
    /// # Errors
    /// `InvalidAmount`; `Rejected` (`invalid_cadence`, `invalid_date`,
    /// `account_not_found`), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_recurring(&self, recurring: RecurringInput) -> Result<(), Failure> {
        Ok(self.0.save_recurring(&recurring)?)
    }
    /// Stops a recurring contribution.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn delete_recurring(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_recurring(&id)?)
    }
    /// The book under `shocks`, beside the book as it is.
    ///
    /// # Errors
    /// `Rejected("invalid_shock")`; a store failure.
    #[cfg(feature = "invest")]
    pub fn stress(&self, shocks: Vec<StressShock>) -> Result<Stress, Failure> {
        Ok(stress_of(self.0.stress(&shocks_in(shocks))?))
    }
    /// Keeps a "what if" by name.
    ///
    /// # Errors
    /// `Rejected` (`scenario_name`, `invalid_shock`), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_scenario(&self, name: String, shocks: Vec<StressShock>) -> Result<(), Failure> {
        Ok(self.0.save_scenario(&name, &shocks_in(shocks))?)
    }
    /// Forgets a saved "what if".
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn delete_scenario(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_scenario(&id)?)
    }
    /// This year's realized gains on sales, as CSV text, in the calendar
    /// year of `zone`: empty uses the device's current IANA zone, anything
    /// else must name an IANA zone — the member's explicit export-time
    /// choice. `now` supplies the instant (the current UTC instant when
    /// empty); its numeric offset does not override the export zone.
    ///
    /// # Errors
    /// A bad time or an unknown or unavailable time zone; a store failure.
    #[cfg(feature = "invest")]
    pub fn realized_csv(&self, now: String, zone: String) -> Result<String, Failure> {
        Ok(self.0.realized_csv(&now, &zone)?)
    }
    /// The Charter as of `now` (RFC 3339; empty for the device's clock).
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    #[cfg(feature = "invest")]
    pub fn charter(&self, now: String) -> Result<Charter, Failure> {
        let v = self.0.charter(&now)?;
        Ok(Charter {
            state: v.state,
            version: v.version,
            signed_at: v.signed_at,
            signed_name: v.signed_name,
            stale: v.stale,
            drawdown_pct: v.drawdown_pct,
            fired: v.fired.map(drop_line),
            drop_lines: v.drop_lines.into_iter().map(drop_line).collect(),
            rules: v
                .monitors
                .into_iter()
                .map(|m| CharterRule {
                    key: m.key,
                    subject: m.subject,
                    status: m.status,
                    now: m.now,
                    limit: m.limit,
                    op: m.op,
                })
                .collect(),
            cooling_off_hours: v.cooling_off_hours,
            annual_review: v.annual_review,
            review_due: v.review_due,
            waiting: v.waiting.map(|w| CharterWaiting {
                id: w.id,
                version: w.version,
                effective_at: w.effective_at,
                can_confirm: w.can_confirm,
                reason: w.reason,
            }),
            draft_id: v.draft_id,
            needs_reason: v.needs_reason,
            decisions: v
                .decisions
                .into_iter()
                .map(|d| CharterDecision {
                    id: d.id,
                    kind: d.kind,
                    what: d.what,
                    why: d.why,
                    expected: d.expected,
                    check_at: d.check_at,
                    due: d.due,
                    outcome: d.outcome,
                    note: d.note,
                    created_at: d.created_at,
                })
                .collect(),
            due: v.due,
            goals: v
                .goals
                .into_iter()
                .map(|g| CharterGoalRead {
                    id: g.id,
                    name: g.name,
                    status: g.status,
                    funded_pct: g.funded_pct,
                    required_pct: g.required_pct,
                    base_pct: g.base_pct,
                })
                .collect(),
            read_at: v.read_at,
        })
    }
    /// Signs the draft with the holder's name (a reason from version 2).
    ///
    /// # Errors
    /// `Rejected` (`draft_not_found`, `name_required`, `reason_required`,
    /// the server's own), the online errors.
    #[cfg(feature = "invest")]
    pub fn sign_charter(
        &self,
        draft_id: String,
        name: String,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.sign_charter(&draft_id, &name, reason.as_deref())?)
    }
    /// Signs the draft as the annual review: every test answered.
    ///
    /// # Errors
    /// `Rejected` (`review_incomplete`, `name_required`,
    /// `reason_required`, the server's own), the online errors.
    #[cfg(feature = "invest")]
    pub fn sign_charter_review(
        &self,
        draft_id: String,
        name: String,
        reason: Option<String>,
        answers: Vec<ReviewAnswer>,
    ) -> Result<(), Failure> {
        let answers: Vec<(String, String)> =
            answers.into_iter().map(|a| (a.id, a.result)).collect();
        Ok(self
            .0
            .sign_charter_review(&draft_id, &name, reason.as_deref(), &answers)?)
    }
    /// Confirms a risk edit once its wait is over.
    ///
    /// # Errors
    /// `Rejected` (`nothing_waiting`, `still_waiting`), the online errors.
    #[cfg(feature = "invest")]
    pub fn confirm_charter(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.confirm_charter(&id)?)
    }
    /// Drops a risk edit still waiting.
    ///
    /// # Errors
    /// `Rejected` (`nothing_waiting`), the online errors.
    #[cfg(feature = "invest")]
    pub fn withdraw_charter(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.withdraw_charter(&id)?)
    }
    /// How a logged decision went.
    ///
    /// # Errors
    /// `Rejected` (`bad_outcome`, `decision_not_due`, `decision_answered`),
    /// the online errors.
    #[cfg(feature = "invest")]
    pub fn answer_decision(
        &self,
        id: String,
        outcome: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.answer_decision(&id, &outcome, note.as_deref())?)
    }
    /// The draft as of `now` (RFC 3339 with the holder's offset; empty for
    /// the device's clock); none when there is no draft.
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    #[cfg(feature = "invest")]
    pub fn charter_draft(&self, now: String) -> Result<Option<CharterDraft>, Failure> {
        Ok(self.0.charter_draft(&now)?.map(draft_charter_draft))
    }
    /// Starts a draft on the server, from the Charter in force or blank.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn start_charter_draft(&self, now: String) -> Result<CharterDraft, Failure> {
        Ok(draft_charter_draft(self.0.start_charter_draft(&now)?))
    }
    /// One edit to the draft, on this device at once: `set`, `add`,
    /// `remove`, `up`, `down`.
    ///
    /// # Errors
    /// `Rejected` (`no_draft`, `unknown_field`, `bad_number`, ...).
    #[cfg(feature = "invest")]
    pub fn edit_charter_draft(
        &self,
        op: String,
        path: String,
        value: String,
        now: String,
    ) -> Result<CharterDraft, Failure> {
        Ok(draft_charter_draft(
            self.0.edit_charter_draft(&op, &path, &value, &now)?,
        ))
    }
    /// Sends the draft's unsent changes.
    ///
    /// # Errors
    /// The online errors; the changes stay for the next try.
    #[cfg(feature = "invest")]
    pub fn save_charter_draft(&self) -> Result<(), Failure> {
        Ok(self.0.save_charter_draft()?)
    }
    /// Deletes the draft; the Charter in force stays.
    ///
    /// # Errors
    /// `Rejected` (`no_draft`), the online errors.
    #[cfg(feature = "invest")]
    pub fn discard_charter_draft(&self) -> Result<(), Failure> {
        Ok(self.0.discard_charter_draft()?)
    }
    /// Accepts the server's current draft state, dropping this device's
    /// unsent working copy only after the server has been read.
    ///
    /// # Errors
    /// The online errors; a store failure; `Rejected("sync_conflict")` when
    /// a newer local edit arrived while the server was being read.
    #[cfg(feature = "invest")]
    pub fn accept_server_charter_draft(&self) -> Result<(), Failure> {
        Ok(self.0.accept_server_charter_draft()?)
    }
    /// Tally interviews the holder on one article of the draft.
    ///
    /// # Errors
    /// `Rejected` (`unknown_article`, `interview_on_server`, `no_draft`)
    /// and `tally_send`'s.
    #[cfg(feature = "invest")]
    pub fn tally_interview(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        article: String,
    ) -> Result<TallySent, Failure> {
        Ok(self
            .0
            .tally_interview(thread_id.as_deref(), &text, &lang, &article)?)
    }
    /// Headlines for Today (`symbol` empty) or one holding, as of `now`
    /// (RFC 3339 with the holder's offset; empty for the device's clock).
    /// `expanded` shows a holding's rows past the first ones.
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    #[cfg(feature = "invest")]
    pub fn news(&self, symbol: String, now: String, expanded: bool) -> Result<News, Failure> {
        let v = self.0.news(&symbol, &now, expanded)?;
        Ok(News {
            scope: v.scope,
            hidden: v.hidden,
            empty: v.empty,
            days: v
                .days
                .into_iter()
                .map(|d| NewsDay {
                    when: d.when,
                    day: d.day,
                    rows: d.rows.into_iter().map(headline).collect(),
                })
                .collect(),
            more: v.more,
            can_show_fewer: v.can_show_fewer,
            price: v.price.into_iter().map(headline).collect(),
            no_business: v.no_business,
            paywalled_hidden: v.paywalled_hidden,
            paywalled_sources: v.paywalled_sources,
            show_paywalled: v.show_paywalled,
            muted: v.muted,
            read_at: v.read_at,
        })
    }
    /// Hides a publisher's headlines (through the server).
    ///
    /// # Errors
    /// `Rejected` (`source_required`), the online errors.
    #[cfg(feature = "invest")]
    pub fn mute_news_source(&self, source: String) -> Result<(), Failure> {
        Ok(self.0.mute_news_source(&source)?)
    }
    /// Shows a muted publisher's headlines again (through the server).
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn unmute_news_source(&self, source: String) -> Result<(), Failure> {
        Ok(self.0.unmute_news_source(&source)?)
    }
    /// Shows or hides hard-paywalled sources, on this device only.
    ///
    /// # Errors
    /// Another product; a store failure.
    #[cfg(feature = "invest")]
    pub fn set_show_paywalled(&self, show: bool) -> Result<(), Failure> {
        Ok(self.0.set_show_paywalled(show)?)
    }
    /// Tally's tab in `lang`: conversations and the review inbox.
    ///
    /// # Errors
    /// Another product or language; a store failure.
    #[cfg(feature = "invest")]
    pub fn tally(&self, lang: String) -> Result<Tally, Failure> {
        let v = self.0.tally(&lang)?;
        Ok(Tally {
            threads: v
                .threads
                .into_iter()
                .map(|t| TallyThread {
                    id: t.id,
                    title: t.title,
                    updated_at: t.updated_at,
                    closed: t.closed,
                    on_device: t.on_device,
                })
                .collect(),
            suggestions: v
                .suggestions
                .into_iter()
                .map(|s| TallySuggestion {
                    id: s.id,
                    kind: s.kind,
                    title: s.title,
                    payload: s.payload,
                    created_at: s.created_at,
                })
                .collect(),
            read_at: v.read_at,
        })
    }
    /// One conversation's messages, oldest first, in `lang`.
    ///
    /// # Errors
    /// Another product or language; a store failure.
    #[cfg(feature = "invest")]
    pub fn tally_messages(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<TallyMessage>, Failure> {
        Ok(self
            .0
            .tally_messages(&thread_id, &lang)?
            .into_iter()
            .map(|m| TallyMessage {
                id: m.id,
                role: m.role,
                text: m.text,
                proposed: m.proposed,
                warnings: m.warnings,
                undone: m.undone,
                can_undo: m.can_undo,
                feedback: m.feedback,
                crisis: m.crisis,
                created_at: m.created_at,
            })
            .collect())
    }
    /// Sends a message to Tally, asked in `lang`; a crisis turn is never
    /// sent. It goes where Tally thinks (`assistant_brain`).
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`, `device_brain`,
    /// `thread_on_device`, `no_own_model`, `needs_key`, the server's own),
    /// the online errors.
    #[cfg(feature = "invest")]
    pub fn tally_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<TallySent, Failure> {
        Ok(self.0.tally_send(thread_id.as_deref(), &text, &lang)?)
    }
    /// The person's say on one proposal: keeping a fact writes the memory;
    /// keeping a symbol only marks it (the app watches it).
    ///
    /// # Errors
    /// `Rejected` (`proposal_not_found`, `proposal_settled`); a memory's
    /// refusals.
    #[cfg(feature = "invest")]
    pub fn settle_assistant_proposal(
        &self,
        message_id: String,
        index: u32,
        keep: bool,
    ) -> Result<(), Failure> {
        Ok(self.0.settle_assistant_proposal(&message_id, index, keep)?)
    }
    /// Forgets one conversation kept on this device.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`); a vault write.
    #[cfg(feature = "invest")]
    pub fn forget_assistant_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_assistant_thread(&thread_id)?)
    }
    /// `helpful`, `incorrect`, `unclear` or `risky` on one answer.
    ///
    /// # Errors
    /// `Rejected` (`unknown_reaction`, `message_not_found`), the online
    /// errors.
    #[cfg(feature = "invest")]
    pub fn tally_react(
        &self,
        thread_id: String,
        message_id: String,
        event: String,
    ) -> Result<(), Failure> {
        Ok(self.0.tally_react(&thread_id, &message_id, &event)?)
    }
    /// Takes back the proposals one answer filed.
    ///
    /// # Errors
    /// `Rejected` (`already_undone`), the online errors.
    #[cfg(feature = "invest")]
    pub fn tally_undo(&self, thread_id: String, message_id: String) -> Result<(), Failure> {
        Ok(self.0.tally_undo(&thread_id, &message_id)?)
    }
    /// Accepts a proposal from the review inbox.
    ///
    /// # Errors
    /// `Rejected` (`suggestion_not_found`, the server's own), the online
    /// errors.
    #[cfg(feature = "invest")]
    pub fn accept_suggestion(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.accept_suggestion(&id)?)
    }
    /// Dismisses a proposal.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn dismiss_suggestion(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.dismiss_suggestion(&id)?)
    }
    /// Whether Tally can answer now.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn tally_available(&self) -> Result<bool, Failure> {
        Ok(self.0.tally_available()?)
    }

    /// Words in a reason, as the server counts them.
    #[frb(sync)]
    #[must_use]
    pub fn reason_words(&self, text: String) -> u32 {
        self.0.reason_words(&text)
    }
}

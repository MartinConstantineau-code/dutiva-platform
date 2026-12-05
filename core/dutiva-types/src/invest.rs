//! Invest facade records shared by `dutiva-core` and its binding adapters.
//!
//! These types carry data only. Invest's rules stay in `dutiva-core`; the
//! adapters mirror these records with compile-checked remote-type support.

/// One day on the trend.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TrendPoint {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// The book's value that day, exact.
    pub value: String,
}

/// One thing that changed overnight, in the holder's language.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OvernightItem {
    /// Server id.
    pub id: String,
    /// The server's words.
    pub text: String,
}

/// One holding under a "what if".
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StressLeg {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewTrade {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewPastTrade {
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct RecordTrade {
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct TradeBreak {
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct TradeOutcome {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RecurringInput {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckupReason {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GoalInput {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TopicInput {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RuleCondition {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RuleConditionInput {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RuleInput {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HeldState {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DriverInput {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckInput {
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TallySent {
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

/// One line of what an article's answers became: a number the app
/// measures, a rule it checks, or a reason it shows back. The app words
/// `key` and fills it with `args` (decimal numbers, days, names).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CompiledLine {
    /// `number`, `rule` or `reason`.
    pub kind: String,
    /// What it says, e.g. `runway`, `sleeve_band`, `reason`.
    pub key: String,
    /// What fills it, in order.
    pub args: Vec<String>,
}

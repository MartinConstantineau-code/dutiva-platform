//! Check-ups as the device sees them (Invest; phase 2 of
//! `docs/plans/invest-native.md`): one standing reason per holding, the
//! business checks the holder answers, goals, topics, the holder's alert
//! rules with their last run, and the alerts waiting to be looked at.
//!
//! Every verdict is the server's (AGENTS.md rule 3): a check-up's status,
//! a goal's, an alert's firing and a rule's run are read as they are. What
//! the device works out is only what the web app's screens work out from
//! those rows, ported so every client says the same thing:
//! - when each business check is next asked, and whether it has been
//!   reached (`checkResult` in the Invest repo's `src/data/checks.ts`):
//!   answering again within a day is a correction, "2 quarters in a row"
//!   needs two "no" at least 60 days apart, two "not sure" in a row reach
//!   it as an early warning, "not sure" asks again in 14 days;
//! - which status a check-up shows (`shownThesisStatus`,
//!   `src/surfaces/intelligence/attention.ts`): a warning with no reason
//!   to give reads "Not checked yet", and a check-up never evaluated that
//!   has questions is waiting for the holder's answers;
//! - the reason behind it (`thesisReason`, `src/i18n/verdict.ts`), as
//!   parts the app puts in words. An unanswered check never reads as fine
//!   (D15): an on-track check-up with questions waiting says so.
//!
//! Not ported: the check-up spec's lint ("To finish"), which needs the
//! whole of `thesisSpec.ts`; a check-up that would not pass it reads as
//! waiting or not checked yet here, never as on track.
//!
//! Writes go straight to the server and land on the device only once it
//! has answered: an answer through `answer-check` (the server evaluates
//! again and says the new status), the questions through `save-checks`
//! (removing one that was reached needs a reason), and an alert's triage.
//! The holder's own check-ups and alert rules are written to their tables
//! as the web app writes them, under their row rules: the server's guard
//! keeps every verdict (a new check-up is "Not checked yet" until the
//! daily check), and changing one that is off track is a rewrite, so it
//! needs a reason, kept in its history. A rule's conditions are the
//! server's rule model (`src/data/rules.ts`): seven measures, below,
//! above or between, each one firing an alert. None of these takes an
//! operation id on the server, so none is queued offline: the holder
//! writes again once connected.

use std::collections::HashMap;

use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Map, Value, json};
use time::format_description::well_known::Rfc3339;
use time::macros::format_description;
use time::{Date, Duration, OffsetDateTime, Time};

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::store::Store;

/// A quarter: results come out about every three months.
const CHECK_CADENCE_DAYS: i64 = 91;
/// "Not sure yet" asks again sooner.
const CHECK_UNSURE_DAYS: i64 = 14;
/// Asked monthly when the check watches a monthly figure.
const MONTHLY_DAYS: i64 = 30;
/// An answer changed within this window replaces the one before it.
const CORRECTION_HOURS: i64 = 24;
/// Two readings count as two quarters only this far apart.
const QUARTER_GAP_DAYS: i64 = 60;
/// A reached deal-breaker starts a decision of this many days (D17).
const DECIDE_DAYS: i64 = 14;
/// Clean evaluations in a row before a warning heals.
const HEAL_EVALS: u32 = 2;
/// The server keeps at most this many questions per check-up.
pub const MAX_CHECKS: usize = 8;
/// The longest question the server keeps.
pub const QUESTION_MAX: usize = 200;
/// Answers the device reads (the web reads as many).
pub(crate) const ANSWERS_KEPT: u32 = 2000;
/// Alerts the device keeps, newest first.
pub(crate) const ALERTS_KEPT: u32 = 50;
/// Rule runs the device keeps, newest first.
pub(crate) const RUNS_KEPT: u32 = 100;

const READ_AT: &str = "checkups.read_at";

/// The columns a check-up is read with, and comes back with once written.
pub(crate) const CHECKUP_SELECT: &str = "select=id,asset_class,symbol,thesis,thesis_fr,intent,\
     checks,status,eval_detail,last_evaluated_at,reaffirmed_at,broken_since,next_review,\
     archetype,drivers,expected_drawdown,not_betting_on,break_rules,drift_rules";
/// The columns a goal comes back with once written (numbers as text).
pub(crate) const GOAL_SELECT: &str = "select=id,title,metric,op,target::text,deadline,status,\
     observed:eval_detail-%3E%3Eobserved,last_evaluated_at";
/// The columns a topic is read with, and comes back with.
pub(crate) const TOPIC_SELECT: &str = "select=id,theme,direction,symbols,note,last_reviewed_at";
/// The columns a check-up's history is read with.
pub(crate) const EVENT_SELECT: &str = "select=id,thesis_id,kind,detail,created_at";
/// History events the device keeps, newest first.
pub(crate) const EVENTS_KEPT: u32 = 500;
/// History events shown for one check-up, as the web shows.
const HISTORY_SHOWN: usize = 25;
/// The longest goal name the server keeps.
pub const GOAL_TITLE_MAX: usize = 200;
/// The longest topic note the app keeps.
pub const TOPIC_NOTE_MAX: usize = 200;
const GOAL_METRICS: &[&str] = &[
    "book_value",
    "cash_pct",
    "max_weight_pct",
    "unrealized_gain_pct",
    "thesis_coverage",
    "position_count",
];
const TOPIC_THEMES: &[&str] = &[
    "economy",
    "policy",
    "sector",
    "currency",
    "geopolitical",
    "company",
];
const TOPIC_DIRECTIONS: &[&str] = &["tailwind", "headwind", "monitor"];
/// The columns an alert rule is read with, and comes back with.
pub(crate) const RULE_SELECT: &str = "select=id,name,enabled,cadence,rules,scope";
/// The longest reason the server keeps (`accept-suggestion`'s cap).
pub const THESIS_MAX: usize = 4000;
/// The longest rewrite reason the server keeps.
pub const REWRITE_REASON_MAX: usize = 500;
/// The longest rule name the server keeps.
pub const RULE_NAME_MAX: usize = 200;
/// The longest condition title the server keeps.
pub const RULE_TITLE_MAX: usize = 120;
/// The most conditions one rule holds.
pub const RULE_CONDITIONS_MAX: usize = 6;
/// The most tickers one rule watches by name.
pub const RULE_SYMBOLS_MAX: usize = 50;
/// The largest threshold a condition takes, either way.
const RULE_VALUE_MAX: f64 = 1e12;
/// The longest ticker the device sends.
pub(crate) const SYMBOL_MAX: usize = 32;
const ASSET_CLASSES: &[&str] = &["equity", "etf", "crypto", "bond", "cash", "other"];
const INTENTS: &[&str] = &["core", "growth", "income", "speculative", "hedge"];
/// What a condition measures (`RuleMetric`): today's move, the price
/// against its 50-day average (both in percent), the price in its own
/// currency, the holding's value, its share of the book, its gain since
/// bought (percent), and the cash across accounts.
pub const RULE_METRICS: &[&str] = &[
    "day_change_pct",
    "vs_ma50",
    "price",
    "value_floor",
    "weight_pct",
    "unrealized_gain_pct",
    "cash_above",
];
/// Measures of the whole book: which holdings a rule watches doesn't
/// matter to them.
const BOOK_METRICS: &[&str] = &["cash_above"];
const RULE_OPS: &[&str] = &["lt", "gt", "between"];
const CADENCES: &[&str] = &["manual", "daily", "weekly", "monthly"];

// ── what the server sends ─────────────────────────────────────────────

/// One check-up (`invest_theses`).
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ServerCheckup {
    /// Server id.
    pub id: String,
    /// As on the server.
    pub asset_class: String,
    /// Ticker.
    pub symbol: String,
    /// The holder's reason, in their words.
    pub thesis: String,
    /// Its French, when there is one.
    pub thesis_fr: Option<String>,
    /// `core`, `growth`, `income`, `speculative` or `hedge`.
    pub intent: String,
    /// The business checks, as stored (`BusinessCheck[]`).
    #[serde(default)]
    pub checks: Value,
    /// The server's verdict: `healthy`, `drifting`, `broken`, `unscanned`.
    pub status: String,
    /// The server's last evaluation (`checks`, `improvedEvals`).
    pub eval_detail: Option<Value>,
    /// RFC 3339.
    pub last_evaluated_at: Option<String>,
    /// RFC 3339.
    pub reaffirmed_at: Option<String>,
    /// When it went off track (RFC 3339).
    pub broken_since: Option<String>,
    /// `{kind, date}`: when it is next reviewed.
    pub next_review: Option<Value>,
    /// The kind of bet (`compounder`, …), when set.
    #[serde(default)]
    pub archetype: Option<String>,
    /// What must go right (`ThesisDriver[]`).
    #[serde(default)]
    pub drivers: Value,
    /// `{minPct, maxPct}`: the drop that counts as normal.
    #[serde(default)]
    pub expected_drawdown: Option<Value>,
    /// What the holder is not betting on.
    #[serde(default)]
    pub not_betting_on: Option<String>,
    /// Price rules left from before the business checks (they belong in
    /// alert rules; the lint says so).
    #[serde(default)]
    pub break_rules: Value,
    /// The same, as early warnings.
    #[serde(default)]
    pub drift_rules: Value,
}

/// One entry of a check-up's history (`invest_thesis_events`), written by
/// the server's trigger.
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ServerThesisEvent {
    /// Server id.
    pub id: String,
    /// The check-up.
    pub thesis_id: String,
    /// `filed`, `edited`, `rewritten`, `reaffirmed`, `evaluated`,
    /// `deleted` or `answered`.
    pub kind: String,
    /// What moved, as the trigger wrote it.
    #[serde(default)]
    pub detail: Value,
    /// RFC 3339.
    pub created_at: String,
}

/// One answer to a business check (`invest_check_answers`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerCheckAnswer {
    /// Server id.
    pub id: String,
    /// The check-up.
    pub thesis_id: String,
    /// The check, within it.
    pub check_id: String,
    /// `yes`, `no` or `unsure`.
    pub answer: String,
    /// RFC 3339.
    pub created_at: String,
}

/// One goal (`invest_goals`); numbers as text.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerGoal {
    /// Server id.
    pub id: String,
    /// The holder's words.
    pub title: String,
    /// What it measures.
    pub metric: String,
    /// `gte` or `lte`.
    pub op: String,
    /// The target.
    pub target: String,
    /// `YYYY-MM-DD`.
    pub deadline: Option<String>,
    /// The server's verdict.
    pub status: String,
    /// The value the server saw at its last evaluation.
    pub observed: Option<String>,
    /// RFC 3339.
    pub last_evaluated_at: Option<String>,
}

/// One topic on the scan board (`invest_scan_items`).
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ServerTopic {
    /// Server id.
    pub id: String,
    /// `economy`, `policy`, `sector`, `currency`, `geopolitical`, `company`.
    pub theme: String,
    /// `tailwind`, `headwind` or `monitor`.
    pub direction: String,
    /// The symbols it touches.
    #[serde(default)]
    pub symbols: Value,
    /// The holder's words.
    pub note: Option<String>,
    /// RFC 3339.
    pub last_reviewed_at: Option<String>,
}

/// One alert waiting to be looked at (`invest_signals`, kind `alert`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerAlert {
    /// Server id.
    pub id: String,
    /// Ticker, when it is about one.
    pub symbol: Option<String>,
    /// English title.
    pub title: String,
    /// English text.
    pub body: Option<String>,
    /// French title.
    pub title_fr: Option<String>,
    /// French text.
    pub body_fr: Option<String>,
    /// `new` or `acknowledged`.
    pub status: String,
    /// RFC 3339.
    pub created_at: String,
}

/// One of the holder's alert rules (`invest_strategies`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerRule {
    /// Server id.
    pub id: String,
    /// The holder's name for it.
    pub name: String,
    /// Whether it runs.
    pub enabled: bool,
    /// `manual`, `daily`, `weekly` or `monthly`.
    pub cadence: String,
    /// Its conditions, as stored (`StrategyRule[]`).
    #[serde(default)]
    pub rules: Value,
    /// What it watches (`{watchlist, symbols}`).
    #[serde(default)]
    pub scope: Value,
}

/// One run of a rule (`invest_bot_runs`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerRun {
    /// Server id.
    pub id: String,
    /// The rule it ran.
    pub strategy_id: Option<String>,
    /// `ok`, `partial` or `failed`.
    pub status: String,
    /// RFC 3339.
    pub created_at: String,
}

/// Everything one sync reads for the check-ups.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct ServerCheckups {
    /// Every check-up.
    pub checkups: Vec<ServerCheckup>,
    /// Their answers, newest first.
    pub answers: Vec<ServerCheckAnswer>,
    /// Every goal.
    pub goals: Vec<ServerGoal>,
    /// Every topic.
    pub topics: Vec<ServerTopic>,
    /// Alerts not dismissed, newest first.
    pub alerts: Vec<ServerAlert>,
    /// Every rule.
    pub rules: Vec<ServerRule>,
    /// Their runs, newest first.
    pub runs: Vec<ServerRun>,
    /// The check-ups' history, newest first.
    pub events: Vec<ServerThesisEvent>,
}

// ── what the screens read ─────────────────────────────────────────────

/// One business check, scheduled.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckView {
    /// Its id within the check-up.
    pub id: String,
    /// `break` (a deal-breaker) or `drift` (an early warning).
    pub bucket: String,
    /// The question, in the reader's language when there is one.
    pub question: String,
    /// The condition it watches, when it names one.
    pub label: Option<String>,
    /// The latest answer: `yes`, `no`, `unsure`.
    pub answer: Option<String>,
    /// RFC 3339.
    pub answered_at: Option<String>,
    /// The bucket it reached, when it did.
    pub fired_as: Option<String>,
    /// When it is next asked (RFC 3339).
    pub due_at: String,
    /// Waiting for an answer: never answered, or due.
    pub due: bool,
    /// The driver it tests.
    pub driver_id: Option<String>,
    /// What it measures.
    pub metric: Option<String>,
    /// How it compares (`<`, `<=`, `>`, `>=`, `=`).
    pub operator: Option<String>,
    /// The level, as text.
    pub threshold: Option<String>,
    /// Its unit.
    pub unit: Option<String>,
    /// How long it must last.
    pub persistence: Option<String>,
    /// Where it is reported.
    pub source: Option<String>,
    /// The condition in the holder's own words (not the reader's
    /// language), to change it.
    pub own_label: Option<String>,
}

/// One thing that must go right.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DriverView {
    /// Its id (checks name it).
    pub id: String,
    /// In the reader's language when there is one.
    pub text: String,
    /// The holder's own words, to change it.
    pub own_text: String,
    /// One of the categories (`growth`, …).
    pub category: String,
    /// A milestone's date to check it by (`YYYY-MM-DD`).
    pub checkpoint_date: Option<String>,
}

/// One entry of a check-up's history, as parts the app puts in words.
/// Saves of the same thing in a row, the same day, are one entry.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HistoryEntry {
    /// The newest event's id.
    pub id: String,
    /// `filed`, `edited`, `rewritten`, `reaffirmed`, `evaluated`,
    /// `deleted` or `answered`.
    pub kind: String,
    /// The newest event's time (RFC 3339).
    pub created_at: String,
    /// How many saves it stands for.
    pub saves: u32,
    /// The parts that moved (`thesis`, `intent`, `archetype`, `checks`,
    /// `drivers`, `expectedDrawdown`, `nextReview`, `notBettingOn`, …).
    pub fields: Vec<String>,
    /// The role it was filed with.
    pub intent: Option<String>,
    /// The answer given (`yes`, `no`, `unsure`).
    pub answer: Option<String>,
    /// The question answered.
    pub question: Option<String>,
    /// Why it was rewritten.
    pub reason: Option<String>,
    /// The status before, when it moved.
    pub status_from: Option<String>,
    /// The status after, when it moved.
    pub status_to: Option<String>,
    /// What was added, removed or changed in the checks and the drivers.
    pub diffs: Vec<HistoryDiff>,
    /// A status change, an answer, a rewrite, a review or a deletion:
    /// shown at full strength; a routine edit stays quiet.
    pub marked: bool,
}

/// What an edit did to a list: the names added, removed and changed, in
/// the reader's language.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HistoryDiff {
    /// `checks` or `drivers`.
    pub field: String,
    /// Names added.
    pub added: Vec<String>,
    /// Names removed.
    pub removed: Vec<String>,
    /// Names changed.
    pub changed: Vec<String>,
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

/// One check-up as its screen shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckupView {
    /// Server id.
    pub id: String,
    /// As on the server.
    pub asset_class: String,
    /// Ticker.
    pub symbol: String,
    /// The holder's reason, in the reader's language when there is one.
    pub thesis: String,
    /// `core`, `growth`, `income`, `speculative` or `hedge`.
    pub intent: String,
    /// What to show: `healthy`, `drifting`, `broken`, `awaiting` or
    /// `unscanned`.
    pub shown: String,
    /// Why.
    pub reason: CheckupReason,
    /// For a reached deal-breaker: the day to decide by (`YYYY-MM-DD`).
    pub decide_by: Option<String>,
    /// Its business checks, in order.
    pub checks: Vec<CheckView>,
    /// Whether the holder holds it now.
    pub held: bool,
    /// RFC 3339.
    pub last_evaluated_at: Option<String>,
    /// The reason in the holder's own words (not the reader's language),
    /// to change it.
    pub own_thesis: String,
    /// The kind of bet, when set.
    pub archetype: Option<String>,
    /// What must go right, in order.
    pub drivers: Vec<DriverView>,
    /// The normal drop's low end, percent, when set.
    pub drawdown_min: Option<u32>,
    /// Its high end.
    pub drawdown_max: Option<u32>,
    /// The next review: `earnings`, `date` or `event`, when set.
    pub review_kind: Option<String>,
    /// Its day (`YYYY-MM-DD`), when it has one.
    pub review_date: Option<String>,
    /// The market gave that day (`market`) or the holder did (`holder`).
    pub review_from: Option<String>,
    /// The market's day is the company's expected one, not yet confirmed.
    pub review_estimate: bool,
    /// What the holder is not betting on.
    pub not_betting_on: Option<String>,
    /// What is left to finish (errors) and worth fixing (warnings), in
    /// the lint's order ([`crate::thesis_spec::lint`]).
    pub findings: Vec<crate::thesis_spec::LintFinding>,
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

/// One goal as its screen shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GoalView {
    /// Server id.
    pub id: String,
    /// The holder's words.
    pub title: String,
    /// `book_value`, `cash_pct`, `max_weight_pct`, `unrealized_gain_pct`,
    /// `thesis_coverage` or `position_count`.
    pub metric: String,
    /// `gte` or `lte`.
    pub op: String,
    /// The target, as stored.
    pub target: String,
    /// `YYYY-MM-DD`.
    pub deadline: Option<String>,
    /// What to show: `on_track`, `behind`, `achieved`, `missed` or
    /// `unscanned` (never evaluated, or nothing observed).
    pub shown: String,
    /// What the server saw.
    pub observed: Option<String>,
}

/// One topic.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TopicView {
    /// Server id.
    pub id: String,
    /// Its theme.
    pub theme: String,
    /// `tailwind`, `headwind` or `monitor`.
    pub direction: String,
    /// The symbols it touches.
    pub symbols: Vec<String>,
    /// The holder's words.
    pub note: Option<String>,
    /// RFC 3339.
    pub last_reviewed_at: Option<String>,
}

/// One alert.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AlertView {
    /// Server id.
    pub id: String,
    /// Ticker, when it is about one.
    pub symbol: Option<String>,
    /// What it says, in the reader's language when there is one.
    pub text: String,
    /// `new` or `acknowledged`.
    pub status: String,
    /// RFC 3339.
    pub created_at: String,
}

/// One alert rule and its last run.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RuleView {
    /// Server id.
    pub id: String,
    /// The holder's name for it.
    pub name: String,
    /// Whether it runs.
    pub enabled: bool,
    /// `manual`, `daily`, `weekly` or `monthly`.
    pub cadence: String,
    /// RFC 3339.
    pub last_run_at: Option<String>,
    /// `ok`, `partial` or `failed`.
    pub last_run_status: Option<String>,
    /// The conditions that fire an alert, in order.
    pub conditions: Vec<RuleCondition>,
    /// Everything held and watched.
    pub watchlist: bool,
    /// Tickers it watches by name, beside those.
    pub symbols: Vec<String>,
    /// Whether the app can change its conditions: false for a rule that
    /// also drafts orders (made on the web), which can still be turned on
    /// or off and deleted.
    pub editable: bool,
}

/// One condition of an alert rule.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RuleCondition {
    /// Its id within the rule (alerts follow it, so a renamed condition
    /// doesn't fire again).
    pub id: String,
    /// One of [`RULE_METRICS`].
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

/// A check-up as the holder writes it.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct CheckupInput {
    /// The check-up being changed; `None` for a new one.
    pub id: Option<String>,
    /// As on the server (a new one only; a check-up's holding stays).
    pub asset_class: String,
    /// Ticker (a new one only).
    pub symbol: String,
    /// Why the holder owns it, in their words.
    pub thesis: String,
    /// `core`, `growth`, `income`, `speculative` or `hedge`.
    pub intent: String,
    /// Why it changes, when it is off track (kept in its history).
    pub reason: Option<String>,
    /// The kind of bet; `None` leaves it unset.
    pub archetype: Option<String>,
    /// What must go right, in order (four at most).
    pub drivers: Vec<crate::thesis_spec::DriverInput>,
    /// The normal drop's low end, percent, as typed (both blank: none).
    pub drawdown_min: Option<String>,
    /// Its high end.
    pub drawdown_max: Option<String>,
    /// The next review: `earnings`, `date` or `event`; `None` for none.
    pub review_kind: Option<String>,
    /// Its day (`YYYY-MM-DD`), when it has one.
    pub review_date: Option<String>,
    /// What the holder is not betting on (600 characters at most).
    pub not_betting_on: Option<String>,
}

/// One condition as the holder writes it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RuleConditionInput {
    /// The condition being changed; `None` for a new one.
    pub id: Option<String>,
    /// One of [`RULE_METRICS`].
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

/// Everything Check-ups shows.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckupsView {
    /// Check-ups, the ones needing a look first.
    pub checkups: Vec<CheckupView>,
    /// Goals, oldest first.
    pub goals: Vec<GoalView>,
    /// Topics, oldest first.
    pub topics: Vec<TopicView>,
    /// Alerts not dismissed, newest first.
    pub alerts: Vec<AlertView>,
    /// Alert rules, oldest first.
    pub rules: Vec<RuleView>,
    /// Every holding by its check-up's state, in the same order.
    pub held: Vec<HeldState>,
    /// Business checks waiting for an answer, across check-ups.
    pub waiting: u32,
    /// When the device last read them (RFC 3339).
    pub read_at: Option<String>,
}

// ── the rules ─────────────────────────────────────────────────────────

/// An instant: RFC 3339, or a bare day at midnight UTC (as the web's
/// `Date.parse` reads one).
pub(crate) fn instant(s: &str) -> Option<OffsetDateTime> {
    if let Ok(t) = OffsetDateTime::parse(s, &Rfc3339) {
        return Some(t);
    }
    // Postgres writes `2026-11-20 10:00:00+00` when not asked for ISO.
    if let Ok(t) = OffsetDateTime::parse(&s.replacen(' ', "T", 1), &Rfc3339) {
        return Some(t);
    }
    let day = s.get(..10)?;
    Date::parse(day, format_description!("[year]-[month]-[day]"))
        .ok()
        .map(|d| d.with_time(Time::MIDNIGHT).assume_utc())
}

fn iso(t: OffsetDateTime) -> String {
    t.format(&Rfc3339).unwrap_or_default()
}

fn day_of(t: OffsetDateTime) -> String {
    t.date()
        .format(format_description!("[year]-[month]-[day]"))
        .unwrap_or_default()
}

fn text(v: &Value, key: &str) -> Option<String> {
    v.get(key)
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}

/// An answer, as the rules read it.
struct Answer {
    value: String,
    at: OffsetDateTime,
    created_at: String,
}

/// Answers for one check, newest first; a correction (answered again
/// within a day) replaces the one it corrects.
fn answers_for<'a>(check_id: &str, all: &'a [ServerCheckAnswer]) -> Vec<Answer> {
    let mut mine: Vec<&'a ServerCheckAnswer> =
        all.iter().filter(|a| a.check_id == check_id).collect();
    mine.sort_by(|a, b| b.created_at.cmp(&a.created_at));
    let mut kept: Vec<Answer> = Vec::new();
    for a in mine {
        let Some(at) = instant(&a.created_at) else {
            continue;
        };
        if let Some(newer) = kept.last()
            && newer.at - at < Duration::hours(CORRECTION_HOURS)
        {
            continue;
        }
        kept.push(Answer {
            value: a.answer.clone(),
            at,
            created_at: a.created_at.clone(),
        });
    }
    kept
}

/// One check's latest answer, whether it was reached, and when it is next
/// asked (`checkResult`).
#[allow(clippy::too_many_lines)]
fn check_result(
    check: &Value,
    answers: &[ServerCheckAnswer],
    earnings_on: Option<&str>,
    lang: &str,
    now: OffsetDateTime,
) -> Option<CheckView> {
    let id = text(check, "id")?;
    let bucket = text(check, "bucket")?;
    let english = text(check, "question")?;
    let question = if lang == "fr" {
        text(check, "questionFr").unwrap_or(english)
    } else {
        english
    };
    let label = if lang == "fr" {
        text(check, "labelFr").or_else(|| text(check, "label"))
    } else {
        text(check, "label")
    };
    let mine = answers_for(&id, answers);
    let latest = mine.first();
    // Two quarters in a row needs two "no" at least a quarter apart; any
    // other persistence reaches on one.
    let needs =
        if check.get("persistence").and_then(Value::as_str) == Some("2_consecutive_quarters") {
            2
        } else {
            1
        };
    let run = &mine[..needs.min(mine.len())];
    let apart = needs == 1
        || (run.len() == needs
            && run[0].at - run[needs - 1].at >= Duration::days(QUARTER_GAP_DAYS));
    let fired_as = if run.len() == needs && apart && run.iter().all(|a| a.value == "no") {
        Some(bucket.clone())
    } else if latest.is_some_and(|a| a.value == "unsure")
        && mine.get(1).is_some_and(|a| a.value == "unsure")
    {
        Some("drift".to_owned())
    } else {
        None
    };
    let check_on = check.get("checkOn").and_then(Value::as_str);
    let added = text(check, "addedAt")
        .and_then(|s| instant(&s))
        .unwrap_or(now);
    let from = latest.map_or(added, |a| a.at);
    let cadence = check.get("cadenceDays").and_then(Value::as_i64).unwrap_or(
        if check_on == Some("monthly") {
            MONTHLY_DAYS
        } else {
            CHECK_CADENCE_DAYS
        },
    );
    let days = if latest.is_some_and(|a| a.value == "unsure") {
        CHECK_UNSURE_DAYS
    } else {
        cadence
    };
    let mut next = if latest.is_some() {
        from + Duration::days(days)
    } else {
        from
    };
    // Asked on results (D29): an answer given before the next report is
    // asked again the day after it, or on cadence if that comes first.
    if check_on == Some("earnings")
        && let Some(results) = earnings_on.and_then(instant).map(|d| d + Duration::days(1))
        && let Some(l) = latest
        && l.at < results - Duration::days(1)
    {
        next = next.min(results);
    }
    // A dated check is asked on its date, then on cadence.
    let dated = if check_on == Some("date") {
        text(check, "checkOnDate").and_then(|s| instant(&s))
    } else {
        None
    };
    let due_at = match dated {
        Some(d) if latest.is_none_or(|l| l.at < d) => d,
        _ => next,
    };
    Some(CheckView {
        id,
        bucket,
        question,
        label,
        answer: latest.map(|a| a.value.clone()),
        answered_at: latest.map(|a| a.created_at.clone()),
        fired_as,
        due: latest.is_none() || due_at <= now,
        due_at: iso(due_at),
        driver_id: text(check, "driverId"),
        metric: text(check, "metric"),
        operator: text(check, "operator"),
        threshold: crate::thesis_spec::threshold_text(check),
        unit: text(check, "unit"),
        persistence: text(check, "persistence"),
        source: text(check, "source"),
        own_label: text(check, "label"),
    })
}

/// The reason behind a check-up's status (`baseThesisReason`, checks
/// only: the price rules moved to alert rules and are empty here).
fn reason(c: &ServerCheckup, checks: &[CheckView], waiting: u32) -> CheckupReason {
    let mut r = CheckupReason {
        kind: "none".into(),
        waiting,
        bucket: None,
        answer: None,
        question: None,
        heal_left: 0,
    };
    if c.last_evaluated_at.is_none() || c.status == "unscanned" {
        if waiting > 0 {
            r.kind = "waiting".into();
        }
        return r;
    }
    if c.status == "healthy" {
        if waiting > 0 {
            r.kind = "ok_waiting".into();
        }
        return r;
    }
    // A warning: the server's own reading of the checks says why.
    let want = if c.status == "broken" {
        "break"
    } else {
        "drift"
    };
    let stored: Vec<&Value> = c
        .eval_detail
        .as_ref()
        .and_then(|d| d.get("checks"))
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter(|x| x.get("firedAs").and_then(Value::as_str).is_some())
        .collect();
    let lead = stored
        .iter()
        .find(|x| x.get("firedAs").and_then(Value::as_str) == Some(want))
        .or_else(|| stored.first());
    if let Some(lead) = lead {
        let id = lead.get("checkId").and_then(Value::as_str).unwrap_or("");
        if let Some(check) = checks.iter().find(|k| k.id == id) {
            r.kind = "reached".into();
            r.bucket = lead
                .get("firedAs")
                .and_then(Value::as_str)
                .map(str::to_owned);
            r.answer = Some(
                if lead.get("answer").and_then(Value::as_str) == Some("no") {
                    "no"
                } else {
                    "unsure"
                }
                .to_owned(),
            );
            r.question = Some(check.question.clone());
            return r;
        }
    }
    let improved = c
        .eval_detail
        .as_ref()
        .and_then(|d| d.get("improvedEvals"))
        .and_then(Value::as_u64)
        .map_or(0, |n| u32::try_from(n).unwrap_or(u32::MAX));
    if improved > 0 && !checks.is_empty() {
        r.kind = "healing".into();
        r.heal_left = HEAL_EVALS.saturating_sub(improved).max(1);
    }
    r
}

/// What a check-up shows (`shownThesisStatus`): a reached deal-breaker
/// or warning it can explain, ready or not; then "Not ready" while the
/// spec's lint finds an error (D17); then waiting for the holder's
/// answers when only they can score it.
fn shown(
    c: &ServerCheckup,
    reason: &CheckupReason,
    has_checks: bool,
    findings: &[crate::thesis_spec::LintFinding],
) -> String {
    let warning = c.status == "drifting" || c.status == "broken";
    if warning && c.last_evaluated_at.is_some() && reason.kind != "none" {
        return c.status.clone();
    }
    if crate::thesis_spec::has_errors(findings) {
        return "not_ready".into();
    }
    let price_rules = c.break_rules.as_array().is_some_and(|a| !a.is_empty())
        || c.drift_rules.as_array().is_some_and(|a| !a.is_empty());
    if c.last_evaluated_at.is_none() && has_checks && !price_rules {
        return "awaiting".into();
    }
    if c.last_evaluated_at.is_none() || warning {
        return "unscanned".into();
    }
    c.status.clone()
}

/// The order Check-ups and Today list states in: what needs a look
/// first, on track last.
fn rank(state: &str) -> u8 {
    match state {
        "broken" => 0,
        "drifting" => 1,
        "not_ready" => 2,
        "awaiting" => 3,
        "unscanned" => 4,
        _ => 5,
    }
}

/// A driver in the reader's language (`driverText`).
fn driver_view(d: &Value, lang: &str) -> Option<DriverView> {
    let own = text(d, "text")?;
    let shown = if lang == "fr" {
        text(d, "textFr").unwrap_or_else(|| own.clone())
    } else {
        own.clone()
    };
    Some(DriverView {
        id: text(d, "id").unwrap_or_default(),
        text: shown,
        own_text: own,
        category: text(d, "category").unwrap_or_else(|| "growth".into()),
        checkpoint_date: text(d, "checkpointDate").map(|s| s.chars().take(10).collect()),
    })
}

fn checkup_view(
    c: &ServerCheckup,
    answers: &[ServerCheckAnswer],
    held: bool,
    lang: &str,
    now: OffsetDateTime,
) -> CheckupView {
    let earnings = c
        .next_review
        .as_ref()
        .filter(|r| r.get("kind").and_then(Value::as_str) == Some("earnings"))
        .and_then(|r| text(r, "date"));
    let mine: Vec<ServerCheckAnswer> = answers
        .iter()
        .filter(|a| a.thesis_id == c.id)
        .cloned()
        .collect();
    let checks: Vec<CheckView> = c
        .checks
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|k| check_result(k, &mine, earnings.as_deref(), lang, now))
        .collect();
    let waiting = u32::try_from(checks.iter().filter(|k| k.due).count()).unwrap_or(u32::MAX);
    let reason = reason(c, &checks, waiting);
    let findings = crate::thesis_spec::lint(c, now);
    let shown = shown(c, &reason, !checks.is_empty(), &findings);
    let decide_by = (c.status == "broken" && reason.kind != "none")
        .then(|| c.broken_since.as_deref().and_then(instant))
        .flatten()
        .map(|t| day_of(t + Duration::days(DECIDE_DAYS)));
    let review = c.next_review.as_ref().filter(|r| r.is_object());
    let thesis = if lang == "fr" {
        c.thesis_fr
            .clone()
            .filter(|t| !t.trim().is_empty())
            .unwrap_or_else(|| c.thesis.clone())
    } else {
        c.thesis.clone()
    };
    CheckupView {
        id: c.id.clone(),
        asset_class: c.asset_class.clone(),
        symbol: c.symbol.clone(),
        thesis,
        intent: c.intent.clone(),
        shown,
        reason,
        decide_by,
        checks,
        held,
        last_evaluated_at: c.last_evaluated_at.clone(),
        own_thesis: c.thesis.clone(),
        archetype: c.archetype.clone().filter(|a| !a.trim().is_empty()),
        drivers: c
            .drivers
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|d| driver_view(d, lang))
            .collect(),
        drawdown_min: crate::thesis_spec::drawdown_of(c).map(|d| d.0),
        drawdown_max: crate::thesis_spec::drawdown_of(c).map(|d| d.1),
        review_kind: review.and_then(|r| text(r, "kind")),
        review_date: review
            .and_then(|r| text(r, "date"))
            .map(|s| s.chars().take(10).collect()),
        review_from: review.and_then(|r| text(r, "dateFrom")),
        review_estimate: review
            .and_then(|r| r.get("estimate"))
            .and_then(Value::as_bool)
            .unwrap_or(false),
        not_betting_on: c.not_betting_on.clone().filter(|s| !s.trim().is_empty()),
        findings,
    }
}

/// A new question's place in the stored list: what the server keeps.
fn checked_question(question: &str, bucket: &str) -> Result<String> {
    let q = question.trim();
    if q.is_empty() || q.chars().count() > QUESTION_MAX {
        return Err(CoreError::Rejected("check_question".into()));
    }
    if bucket != "break" && bucket != "drift" {
        return Err(CoreError::Rejected("check_bucket".into()));
    }
    Ok(q.to_owned())
}

/// A ticker as the server keys it: upper case, bounded, nothing but its
/// own marks.
pub(crate) fn checked_symbol(input: &str) -> Result<String> {
    let s = input.trim().to_uppercase();
    let ok = !s.is_empty()
        && s.len() <= SYMBOL_MAX
        && s.chars()
            .all(|c| c.is_ascii_alphanumeric() || ".-^=:/".contains(c));
    if ok {
        Ok(s)
    } else {
        Err(CoreError::Rejected("invalid_symbol".into()))
    }
}

pub(crate) fn checked_class(input: &str) -> Result<&str> {
    ASSET_CLASSES
        .iter()
        .find(|c| **c == input)
        .copied()
        .ok_or_else(|| CoreError::Rejected("invalid_asset_class".into()))
}

fn checked_thesis(thesis: &str) -> Result<String> {
    let t = thesis.trim();
    if t.is_empty() || t.chars().count() > THESIS_MAX {
        return Err(CoreError::Rejected("checkup_text".into()));
    }
    Ok(t.to_owned())
}

fn checked_intent(intent: &str) -> Result<&str> {
    INTENTS
        .iter()
        .find(|i| **i == intent)
        .copied()
        .ok_or_else(|| CoreError::Rejected("invalid_intent".into()))
}

/// A threshold as typed, read as Trades reads a number (a `.` or a lone
/// `,` as the decimal mark, spaces between thousands), but signed (`−3`)
/// and with a `%` allowed: a finite number within bounds.
fn typed_threshold(input: &str) -> Option<f64> {
    let s: String = input
        .chars()
        .filter(|c| !c.is_whitespace() && !matches!(c, '\u{a0}' | '\u{202f}' | '%'))
        .map(|c| if c == '\u{2212}' { '-' } else { c })
        .collect();
    let s = if s.contains('.') {
        s.replace(',', "")
    } else {
        s.replace(',', ".")
    };
    if s.is_empty() || s.chars().filter(|c| *c == '.').count() > 1 {
        return None;
    }
    let ok = s
        .char_indices()
        .all(|(i, c)| c.is_ascii_digit() || c == '.' || (c == '-' && i == 0));
    let v: f64 = if ok { s.parse().ok()? } else { return None };
    (v.is_finite() && v.abs() <= RULE_VALUE_MAX).then_some(v)
}

/// A threshold as the web stores it: a whole number stays whole.
#[allow(clippy::cast_possible_truncation, clippy::float_cmp)]
pub(crate) fn number_json(v: f64) -> Value {
    if v.fract() == 0.0 && v.abs() < 9e15 {
        json!(v as i64)
    } else {
        json!(v)
    }
}

/// A stored threshold as plain text (`150`, `5.5`, `-3`).
#[allow(clippy::cast_possible_truncation, clippy::float_cmp)]
fn number_text(v: &Value) -> Option<String> {
    let n = v.as_f64()?;
    Some(if n.fract() == 0.0 && n.abs() < 9e15 {
        format!("{}", n as i64)
    } else {
        format!("{n}")
    })
}

/// A rule's conditions the app shows, and whether it can change them: a
/// rule that drafts orders (or holds anything but alert conditions the
/// device reads) stays the web's to edit.
fn conditions_of(rules: &Value) -> (Vec<RuleCondition>, bool) {
    let mut out = Vec::new();
    let mut editable = true;
    for r in rules.as_array().map_or(&[][..], Vec::as_slice) {
        let signal = r.get("type").and_then(Value::as_str) == Some("signal");
        let metric = text(r, "metric").filter(|m| RULE_METRICS.contains(&m.as_str()));
        let op = text(r, "op").filter(|o| RULE_OPS.contains(&o.as_str()));
        let value = r.get("value").and_then(number_text);
        match (signal, metric, op, value) {
            (true, Some(metric), Some(op), Some(value)) => out.push(RuleCondition {
                id: text(r, "id")
                    .or_else(|| text(r, "title"))
                    .unwrap_or_default(),
                value2: if op == "between" {
                    r.get("value2").and_then(number_text)
                } else {
                    None
                },
                metric,
                op,
                value,
                title: text(r, "title").unwrap_or_default(),
            }),
            _ => editable = false,
        }
    }
    let editable = editable && !out.is_empty();
    (out, editable)
}

fn scope_of(scope: &Value) -> (bool, Vec<String>) {
    let watchlist = scope
        .get("watchlist")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let symbols = scope
        .get("symbols")
        .and_then(Value::as_array)
        .map_or_else(Vec::new, |a| {
            a.iter()
                .filter_map(|s| s.as_str().map(str::to_uppercase))
                .collect()
        });
    (watchlist, symbols)
}

/// The rule's conditions as the server keeps them. A condition the holder
/// changed keeps its id and anything else it carried; a new one is an
/// alert with its own id (`withRuleId`, `sanitizeRules`).
fn rules_json(input: &[RuleConditionInput], before: &Value) -> Result<Value> {
    if input.is_empty() || input.len() > RULE_CONDITIONS_MAX {
        return Err(CoreError::Rejected("rule_conditions".into()));
    }
    let prior = before.as_array().map_or(&[][..], Vec::as_slice);
    let mut out = Vec::with_capacity(input.len());
    for c in input {
        if !RULE_METRICS.contains(&c.metric.as_str()) {
            return Err(CoreError::Rejected("rule_metric".into()));
        }
        if !RULE_OPS.contains(&c.op.as_str()) {
            return Err(CoreError::Rejected("rule_op".into()));
        }
        let value =
            typed_threshold(&c.value).ok_or_else(|| CoreError::Rejected("rule_value".into()))?;
        let value2 = if c.op == "between" {
            Some(
                c.value2
                    .as_deref()
                    .and_then(typed_threshold)
                    .ok_or_else(|| CoreError::Rejected("rule_value".into()))?,
            )
        } else {
            None
        };
        let title = c.title.trim();
        if title.is_empty() || title.chars().count() > RULE_TITLE_MAX {
            return Err(CoreError::Rejected("rule_title".into()));
        }
        let kept = c.id.as_deref().and_then(|id| {
            prior
                .iter()
                .find(|r| r.get("id").and_then(Value::as_str) == Some(id))
        });
        let mut r = kept.cloned().unwrap_or_else(|| {
            json!({
                "id": uuid::Uuid::new_v4().to_string(),
                "type": "signal",
                "severity": "alert",
            })
        });
        r["metric"] = json!(c.metric);
        r["op"] = json!(c.op);
        r["value"] = number_json(value);
        r["title"] = json!(title);
        if let Some(o) = r.as_object_mut() {
            match value2 {
                Some(v2) => {
                    o.insert("value2".into(), number_json(v2));
                }
                None => {
                    o.remove("value2");
                }
            }
        }
        out.push(r);
    }
    Ok(Value::Array(out))
}

/// What a rule watches as the server keeps it, anything else the scope
/// carried kept.
fn scope_json(r: &RuleInput, before: &Value) -> Result<Value> {
    let mut symbols: Vec<String> = Vec::new();
    for s in &r.symbols {
        if s.trim().is_empty() {
            continue;
        }
        let s = checked_symbol(s)?;
        if !symbols.contains(&s) {
            symbols.push(s);
        }
    }
    if symbols.len() > RULE_SYMBOLS_MAX {
        return Err(CoreError::Rejected("rule_scope".into()));
    }
    let whole_book = r
        .conditions
        .iter()
        .all(|c| BOOK_METRICS.contains(&c.metric.as_str()));
    if !r.watchlist && symbols.is_empty() && !whole_book {
        return Err(CoreError::Rejected("rule_scope".into()));
    }
    let mut scope = before.as_object().cloned().unwrap_or_default();
    scope.insert("watchlist".into(), json!(r.watchlist));
    scope.insert("symbols".into(), json!(symbols));
    Ok(Value::Object(scope))
}

fn parsed<T: serde::de::DeserializeOwned>(row: Value) -> Result<T> {
    serde_json::from_value(row).map_err(|_| CoreError::Server("bad_answer".into()))
}

// ── a check-up's history ──────────────────────────────────────────────

/// The lists an edit's diff reads: the checks and the drivers.
const DIFFED: &[&str] = &["checks", "drivers"];

fn status_moved(e: &ServerThesisEvent) -> Option<(String, String)> {
    let st = e.detail.get("status")?;
    let to = text(st, "to")?;
    let from = text(st, "from").unwrap_or_else(|| "unscanned".into());
    (from != to).then_some((from, to))
}

fn listed(v: Option<&Value>) -> Option<Vec<Value>> {
    v.and_then(Value::as_array).cloned()
}

/// A list item's name in the reader's language: a check's condition,
/// else its question; a driver's words.
fn item_name(field: &str, o: &Value, lang: &str) -> String {
    let fr = lang == "fr";
    if field == "checks" {
        let label = if fr {
            text(o, "labelFr").or_else(|| text(o, "label"))
        } else {
            text(o, "label")
        };
        let question = if fr {
            text(o, "questionFr").or_else(|| text(o, "question"))
        } else {
            text(o, "question")
        };
        label.or(question).unwrap_or_default()
    } else if fr {
        text(o, "textFr")
            .or_else(|| text(o, "text"))
            .unwrap_or_default()
    } else {
        text(o, "text").unwrap_or_default()
    }
}

fn diff(field: &str, before: &[Value], after: &[Value], lang: &str) -> Option<HistoryDiff> {
    let id = |o: &Value| text(o, "id").unwrap_or_default();
    let was: HashMap<String, &Value> = before.iter().map(|o| (id(o), o)).collect();
    let now: Vec<String> = after.iter().map(id).collect();
    let names = |list: Vec<&Value>| -> Vec<String> {
        list.into_iter()
            .map(|o| item_name(field, o, lang))
            .collect()
    };
    let added = names(after.iter().filter(|o| !was.contains_key(&id(o))).collect());
    let removed = names(before.iter().filter(|o| !now.contains(&id(o))).collect());
    let changed = names(
        after
            .iter()
            .filter(|o| was.get(&id(o)).is_some_and(|b| *b != *o))
            .collect(),
    );
    (!added.is_empty() || !removed.is_empty() || !changed.is_empty()).then(|| HistoryDiff {
        field: field.into(),
        added,
        removed,
        changed,
    })
}

/// The history as the web reads it (`ThesisHistory`): newest first,
/// saves of the same parts in a row on one day merged, and each edit to
/// the checks or the drivers said as what was added, removed or changed
/// (the event keeps the list before; the one after is the next event's
/// "before", or today's).
#[allow(clippy::too_many_lines)]
fn history_entries(
    c: &ServerCheckup,
    events: &[ServerThesisEvent],
    lang: &str,
    offset: time::UtcOffset,
) -> Vec<HistoryEntry> {
    struct Row {
        e: ServerThesisEvent,
        n: u32,
        day: Option<Date>,
        span: HashMap<&'static str, (Vec<Value>, Vec<Value>)>,
    }
    let mut after: HashMap<&'static str, Option<Vec<Value>>> = HashMap::new();
    after.insert("checks", listed(Some(&c.checks)));
    after.insert("drivers", listed(Some(&c.drivers)));
    let fields_of = |e: &ServerThesisEvent| -> Vec<String> {
        e.detail
            .get("fields")
            .and_then(Value::as_array)
            .map_or_else(Vec::new, |a| {
                a.iter()
                    .filter_map(|f| f.as_str().map(str::to_owned))
                    .collect()
            })
    };
    let mut rows: Vec<Row> = Vec::new();
    for e in events {
        let fields = fields_of(e);
        let mut span = HashMap::new();
        for f in DIFFED {
            let before = listed(e.detail.get("prev").and_then(|p| p.get(*f)));
            if fields.iter().any(|x| x == f)
                && let Some(before) = before
            {
                if let Some(Some(now)) = after.get(f) {
                    span.insert(*f, (before.clone(), now.clone()));
                }
                after.insert(f, Some(before));
            }
        }
        let day = instant(&e.created_at).map(|t| t.to_offset(offset).date());
        let mut sorted = fields.clone();
        sorted.sort();
        let same = rows.last().is_some_and(|last| {
            let mut theirs = fields_of(&last.e);
            theirs.sort();
            e.kind == "edited"
                && last.e.kind == "edited"
                && last.day == day
                && status_moved(e).is_none()
                && status_moved(&last.e).is_none()
                && theirs == sorted
        });
        if same {
            let last = rows.last_mut().expect("a row to merge into");
            last.n += 1;
            for f in DIFFED {
                if let (Some(mine), Some(theirs)) = (span.get(f), last.span.get(f)) {
                    let merged = (mine.0.clone(), theirs.1.clone());
                    last.span.insert(f, merged);
                }
            }
        } else {
            rows.push(Row {
                e: e.clone(),
                n: 1,
                day,
                span,
            });
        }
    }
    rows.into_iter()
        .map(|r| {
            let d = &r.e.detail;
            let moved = status_moved(&r.e);
            let mut fields: Vec<String> = Vec::new();
            for f in fields_of(&r.e) {
                if !fields.contains(&f) {
                    fields.push(f);
                }
            }
            let diffs = DIFFED
                .iter()
                .filter_map(|f| {
                    r.span
                        .get(f)
                        .and_then(|(before, after)| diff(f, before, after, lang))
                })
                .collect();
            let marked = moved.is_some()
                || matches!(
                    r.e.kind.as_str(),
                    "answered" | "rewritten" | "reaffirmed" | "deleted"
                );
            HistoryEntry {
                id: r.e.id.clone(),
                kind: r.e.kind.clone(),
                created_at: r.e.created_at.clone(),
                saves: r.n,
                fields,
                intent: text(d, "intent"),
                answer: text(d, "answer"),
                question: text(d, "question"),
                reason: text(d, "reason"),
                status_from: moved.as_ref().map(|m| m.0.clone()),
                status_to: moved.map(|m| m.1),
                diffs,
                marked,
            }
        })
        .collect()
}

// ── the store ─────────────────────────────────────────────────────────

/// One check-up's row, every column of it.
fn insert_checkup(conn: &rusqlite::Connection, x: &ServerCheckup, seq: i64) -> Result<()> {
    let list = |v: &Value| {
        if v.is_array() {
            json_text(v)
        } else {
            "[]".to_owned()
        }
    };
    conn.execute(
        "INSERT OR REPLACE INTO checkups (id, asset_class, symbol, thesis, thesis_fr, intent,
           checks, status, eval_detail, last_evaluated_at, reaffirmed_at, broken_since,
           next_review, archetype, drivers, expected_drawdown, not_betting_on, break_rules,
           drift_rules, seq)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17,
           ?18, ?19, ?20)",
        params![
            x.id,
            x.asset_class,
            x.symbol,
            x.thesis,
            x.thesis_fr,
            x.intent,
            list(&x.checks),
            x.status,
            x.eval_detail.as_ref().map(json_text),
            x.last_evaluated_at,
            x.reaffirmed_at,
            x.broken_since,
            x.next_review
                .as_ref()
                .filter(|v| !v.is_null())
                .map(json_text),
            x.archetype,
            list(&x.drivers),
            x.expected_drawdown
                .as_ref()
                .filter(|v| !v.is_null())
                .map(json_text),
            x.not_betting_on,
            list(&x.break_rules),
            list(&x.drift_rules),
            seq,
        ],
    )?;
    Ok(())
}

fn now_iso() -> String {
    iso(OffsetDateTime::now_utc())
}

fn json_text(v: &Value) -> String {
    v.to_string()
}

fn json_of(s: Option<String>) -> Option<Value> {
    s.and_then(|s| serde_json::from_str(&s).ok())
}

impl Store {
    /// Replaces the device's copy of the check-ups with what the server
    /// sent, in one step.
    #[allow(clippy::too_many_lines)]
    pub(crate) fn replace_checkups(&mut self, s: &ServerCheckups) -> Result<()> {
        let tx = self.conn.transaction()?;
        tx.execute_batch(
            "DELETE FROM checkups; DELETE FROM check_answers; DELETE FROM goals;
             DELETE FROM topics; DELETE FROM alerts; DELETE FROM alert_rules;
             DELETE FROM rule_runs; DELETE FROM checkup_events;",
        )?;
        {
            for (i, x) in s.checkups.iter().enumerate() {
                insert_checkup(&tx, x, i64::try_from(i).unwrap_or(i64::MAX))?;
            }
            let mut ins = tx.prepare(
                "INSERT OR REPLACE INTO checkup_events (id, thesis_id, kind, detail, created_at)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
            )?;
            for x in &s.events {
                ins.execute(params![
                    x.id,
                    x.thesis_id,
                    x.kind,
                    json_text(&x.detail),
                    x.created_at
                ])?;
            }
            let mut ins = tx.prepare(
                "INSERT OR REPLACE INTO check_answers (id, thesis_id, check_id, answer, created_at)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
            )?;
            for x in &s.answers {
                ins.execute(params![
                    x.id,
                    x.thesis_id,
                    x.check_id,
                    x.answer,
                    x.created_at
                ])?;
            }
            let mut ins = tx.prepare(
                "INSERT INTO goals (id, title, metric, op, target, deadline, status, observed,
                   last_evaluated_at, seq)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
            )?;
            for (i, x) in s.goals.iter().enumerate() {
                ins.execute(params![
                    x.id,
                    x.title,
                    x.metric,
                    x.op,
                    x.target,
                    x.deadline,
                    x.status,
                    x.observed,
                    x.last_evaluated_at,
                    i64::try_from(i).unwrap_or(i64::MAX),
                ])?;
            }
            let mut ins = tx.prepare(
                "INSERT INTO topics (id, theme, direction, symbols, note, last_reviewed_at, seq)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            )?;
            for (i, x) in s.topics.iter().enumerate() {
                ins.execute(params![
                    x.id,
                    x.theme,
                    x.direction,
                    json_text(&x.symbols),
                    x.note,
                    x.last_reviewed_at,
                    i64::try_from(i).unwrap_or(i64::MAX),
                ])?;
            }
            let mut ins = tx.prepare(
                "INSERT INTO alerts (id, symbol, title, body, title_fr, body_fr, status, created_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            )?;
            for x in &s.alerts {
                ins.execute(params![
                    x.id,
                    x.symbol,
                    x.title,
                    x.body,
                    x.title_fr,
                    x.body_fr,
                    x.status,
                    x.created_at
                ])?;
            }
            let mut ins = tx.prepare(
                "INSERT INTO alert_rules (id, name, enabled, cadence, rules, scope, seq)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            )?;
            for (i, x) in s.rules.iter().enumerate() {
                ins.execute(params![
                    x.id,
                    x.name,
                    x.enabled,
                    x.cadence,
                    json_text(&x.rules),
                    json_text(&x.scope),
                    i64::try_from(i).unwrap_or(i64::MAX),
                ])?;
            }
            let mut ins = tx.prepare(
                "INSERT INTO rule_runs (id, strategy_id, status, created_at)
                 VALUES (?1, ?2, ?3, ?4)",
            )?;
            for x in &s.runs {
                ins.execute(params![x.id, x.strategy_id, x.status, x.created_at])?;
            }
        }
        tx.execute(
            "INSERT INTO meta (key, value) VALUES (?1, ?2)
             ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![READ_AT, now_iso()],
        )?;
        tx.commit()?;
        Ok(())
    }

    fn stored_checkups(&self) -> Result<Vec<ServerCheckup>> {
        let list = || Value::Array(Vec::new());
        let rows = self
            .conn
            .prepare(
                "SELECT id, asset_class, symbol, thesis, thesis_fr, intent, checks, status,
                   eval_detail, last_evaluated_at, reaffirmed_at, broken_since, next_review,
                   archetype, drivers, expected_drawdown, not_betting_on, break_rules,
                   drift_rules
                 FROM checkups ORDER BY seq",
            )?
            .query_map([], |r| {
                Ok(ServerCheckup {
                    id: r.get(0)?,
                    asset_class: r.get(1)?,
                    symbol: r.get(2)?,
                    thesis: r.get(3)?,
                    thesis_fr: r.get(4)?,
                    intent: r.get(5)?,
                    checks: json_of(r.get(6)?).unwrap_or_else(list),
                    status: r.get(7)?,
                    eval_detail: json_of(r.get(8)?),
                    last_evaluated_at: r.get(9)?,
                    reaffirmed_at: r.get(10)?,
                    broken_since: r.get(11)?,
                    next_review: json_of(r.get(12)?),
                    archetype: r.get(13)?,
                    drivers: json_of(r.get(14)?).unwrap_or_else(list),
                    expected_drawdown: json_of(r.get(15)?),
                    not_betting_on: r.get(16)?,
                    break_rules: json_of(r.get(17)?).unwrap_or_else(list),
                    drift_rules: json_of(r.get(18)?).unwrap_or_else(list),
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    fn stored_checkup(&self, id: &str) -> Result<Option<ServerCheckup>> {
        Ok(self.stored_checkups()?.into_iter().find(|c| c.id == id))
    }

    fn stored_answers(&self) -> Result<Vec<ServerCheckAnswer>> {
        let rows = self
            .conn
            .prepare(
                "SELECT id, thesis_id, check_id, answer, created_at FROM check_answers
                 ORDER BY created_at DESC",
            )?
            .query_map([], |r| {
                Ok(ServerCheckAnswer {
                    id: r.get(0)?,
                    thesis_id: r.get(1)?,
                    check_id: r.get(2)?,
                    answer: r.get(3)?,
                    created_at: r.get(4)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    /// The server took an answer: keep it, with the status it gave.
    fn answered(&self, thesis_id: &str, check_id: &str, answer: &str, status: &str) -> Result<()> {
        let at = now_iso();
        self.conn.execute(
            "INSERT INTO check_answers (id, thesis_id, check_id, answer, created_at)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            params![
                format!("local-{thesis_id}-{check_id}-{at}"),
                thesis_id,
                check_id,
                answer,
                at
            ],
        )?;
        self.set_checkup_status(thesis_id, status)
    }

    /// A status the server gave: it was just evaluated.
    fn set_checkup_status(&self, id: &str, status: &str) -> Result<()> {
        self.conn.execute(
            "UPDATE checkups SET status = ?2,
               last_evaluated_at = CASE WHEN ?2 = 'unscanned' THEN last_evaluated_at ELSE ?3 END
             WHERE id = ?1",
            params![id, status, now_iso()],
        )?;
        Ok(())
    }

    fn set_checks(&self, id: &str, checks: &Value, status: &str) -> Result<()> {
        self.conn.execute(
            "UPDATE checkups SET checks = ?2 WHERE id = ?1",
            params![id, json_text(checks)],
        )?;
        self.set_checkup_status(id, status)
    }

    /// A check-up the server just wrote, kept where it was (a new one
    /// last).
    fn put_checkup(&self, x: &ServerCheckup) -> Result<()> {
        let seq: i64 = self.conn.query_row(
            "SELECT COALESCE((SELECT seq FROM checkups WHERE id = ?1),
                             (SELECT COALESCE(MAX(seq), -1) + 1 FROM checkups))",
            params![x.id],
            |r| r.get(0),
        )?;
        insert_checkup(&self.conn, x, seq)
    }

    /// A check-up deleted on the server, with its answers.
    fn drop_checkup(&self, id: &str) -> Result<()> {
        self.conn
            .execute("DELETE FROM checkups WHERE id = ?1", params![id])?;
        self.conn.execute(
            "DELETE FROM check_answers WHERE thesis_id = ?1",
            params![id],
        )?;
        Ok(())
    }

    /// The check-up kept for a holding, if there is one.
    fn checkup_for(&self, asset_class: &str, symbol: &str) -> Result<Option<String>> {
        Ok(self
            .conn
            .query_row(
                "SELECT id FROM checkups WHERE asset_class = ?1 AND symbol = ?2",
                params![asset_class, symbol],
                |r| r.get(0),
            )
            .optional()?)
    }

    /// An alert rule the server just wrote, kept where it was.
    fn put_rule(&self, x: &ServerRule) -> Result<()> {
        self.conn.execute(
            "INSERT OR REPLACE INTO alert_rules (id, name, enabled, cadence, rules, scope, seq)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6,
               COALESCE((SELECT seq FROM alert_rules WHERE id = ?1),
                        (SELECT COALESCE(MAX(seq), -1) + 1 FROM alert_rules)))",
            params![
                x.id,
                x.name,
                x.enabled,
                x.cadence,
                json_text(&x.rules),
                json_text(&x.scope)
            ],
        )?;
        Ok(())
    }

    fn drop_rule(&self, id: &str) -> Result<()> {
        self.conn
            .execute("DELETE FROM alert_rules WHERE id = ?1", params![id])?;
        Ok(())
    }

    /// A kept rule's conditions and scope, as stored.
    fn stored_rule(&self, id: &str) -> Result<Option<(Value, Value)>> {
        Ok(self
            .conn
            .query_row(
                "SELECT rules, scope FROM alert_rules WHERE id = ?1",
                params![id],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)),
            )
            .optional()?
            .map(|(rules, scope)| {
                (
                    json_of(Some(rules)).unwrap_or(Value::Array(Vec::new())),
                    json_of(Some(scope)).unwrap_or(Value::Object(serde_json::Map::new())),
                )
            }))
    }

    /// A goal the server just wrote, kept where it was.
    fn put_goal(&self, x: &ServerGoal) -> Result<()> {
        self.conn.execute(
            "INSERT OR REPLACE INTO goals (id, title, metric, op, target, deadline, status,
               observed, last_evaluated_at, seq)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9,
               COALESCE((SELECT seq FROM goals WHERE id = ?1),
                        (SELECT COALESCE(MAX(seq), -1) + 1 FROM goals)))",
            params![
                x.id,
                x.title,
                x.metric,
                x.op,
                x.target,
                x.deadline,
                x.status,
                x.observed,
                x.last_evaluated_at
            ],
        )?;
        Ok(())
    }

    fn stored_goal(&self, id: &str) -> Result<Option<ServerGoal>> {
        Ok(self
            .conn
            .query_row(
                "SELECT id, title, metric, op, target, deadline, status, observed,
                   last_evaluated_at FROM goals WHERE id = ?1",
                params![id],
                |r| {
                    Ok(ServerGoal {
                        id: r.get(0)?,
                        title: r.get(1)?,
                        metric: r.get(2)?,
                        op: r.get(3)?,
                        target: r.get(4)?,
                        deadline: r.get(5)?,
                        status: r.get(6)?,
                        observed: r.get(7)?,
                        last_evaluated_at: r.get(8)?,
                    })
                },
            )
            .optional()?)
    }

    /// A topic the server just wrote, kept where it was.
    fn put_topic(&self, x: &ServerTopic) -> Result<()> {
        self.conn.execute(
            "INSERT OR REPLACE INTO topics (id, theme, direction, symbols, note,
               last_reviewed_at, seq)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6,
               COALESCE((SELECT seq FROM topics WHERE id = ?1),
                        (SELECT COALESCE(MAX(seq), -1) + 1 FROM topics)))",
            params![
                x.id,
                x.theme,
                x.direction,
                json_text(&x.symbols),
                x.note,
                x.last_reviewed_at
            ],
        )?;
        Ok(())
    }

    fn has_row(&self, table: &str, id: &str) -> Result<bool> {
        Ok(self
            .conn
            .query_row(
                &format!("SELECT 1 FROM {table} WHERE id = ?1"),
                params![id],
                |_| Ok(()),
            )
            .optional()?
            .is_some())
    }

    fn drop_from(&self, table: &str, id: &str) -> Result<()> {
        self.conn
            .execute(&format!("DELETE FROM {table} WHERE id = ?1"), params![id])?;
        Ok(())
    }

    /// One check-up's history, newest first, as many as are shown.
    fn events_for(&self, thesis_id: &str) -> Result<Vec<ServerThesisEvent>> {
        let rows = self
            .conn
            .prepare(
                "SELECT id, thesis_id, kind, detail, created_at FROM checkup_events
                 WHERE thesis_id = ?1 ORDER BY created_at DESC, id DESC LIMIT ?2",
            )?
            .query_map(
                params![thesis_id, i64::try_from(HISTORY_SHOWN).unwrap_or(25)],
                |r| {
                    Ok(ServerThesisEvent {
                        id: r.get(0)?,
                        thesis_id: r.get(1)?,
                        kind: r.get(2)?,
                        detail: json_of(r.get(3)?).unwrap_or(Value::Null),
                        created_at: r.get(4)?,
                    })
                },
            )?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    fn set_alert_status(&self, id: &str, status: &str) -> Result<()> {
        if status == "dismissed" {
            self.conn
                .execute("DELETE FROM alerts WHERE id = ?1", params![id])?;
        } else {
            self.conn.execute(
                "UPDATE alerts SET status = ?2 WHERE id = ?1",
                params![id, status],
            )?;
        }
        Ok(())
    }

    #[allow(clippy::too_many_lines)]
    fn checkups_view(&self, lang: &str, now: OffsetDateTime) -> Result<CheckupsView> {
        let french = lang == "fr";
        let answers = self.stored_answers()?;
        // What is held now (the portfolio's copy), oldest first.
        let held: Vec<(String, String)> = self
            .conn
            .prepare("SELECT DISTINCT asset_class, symbol FROM positions ORDER BY rowid")?
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let mut checkups: Vec<CheckupView> = self
            .stored_checkups()?
            .iter()
            .map(|c| {
                let is_held = held
                    .iter()
                    .any(|(a, s)| *a == c.asset_class && *s == c.symbol);
                checkup_view(c, &answers, is_held, lang, now)
            })
            .collect();
        checkups.sort_by(|a, b| {
            rank(&a.shown)
                .cmp(&rank(&b.shown))
                .then_with(|| a.symbol.cmp(&b.symbol))
        });
        let mut held_states: Vec<HeldState> = held
            .iter()
            .map(|(asset_class, symbol)| {
                let c = checkups
                    .iter()
                    .find(|c| c.asset_class == *asset_class && c.symbol == *symbol);
                HeldState {
                    symbol: symbol.clone(),
                    asset_class: asset_class.clone(),
                    state: c.map_or_else(|| "unscanned".to_owned(), |c| c.shown.clone()),
                    checkup_id: c.map(|c| c.id.clone()),
                }
            })
            .collect();
        held_states.sort_by(|a, b| {
            rank(&a.state)
                .cmp(&rank(&b.state))
                .then_with(|| a.symbol.cmp(&b.symbol))
        });
        let goals = self
            .conn
            .prepare(
                "SELECT id, title, metric, op, target, deadline, status, observed,
                   last_evaluated_at FROM goals ORDER BY seq",
            )?
            .query_map([], |r| {
                let status: String = r.get(6)?;
                let observed: Option<String> = r.get(7)?;
                let evaluated: Option<String> = r.get(8)?;
                let shown = if evaluated.is_none() || status == "unscanned" || observed.is_none() {
                    "unscanned".to_owned()
                } else {
                    status
                };
                Ok(GoalView {
                    id: r.get(0)?,
                    title: r.get(1)?,
                    metric: r.get(2)?,
                    op: r.get(3)?,
                    target: r.get(4)?,
                    deadline: r.get(5)?,
                    shown,
                    observed,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let topics = self
            .conn
            .prepare(
                "SELECT id, theme, direction, symbols, note, last_reviewed_at FROM topics
                 ORDER BY seq",
            )?
            .query_map([], |r| {
                let symbols = json_of(r.get(3)?)
                    .and_then(|v| v.as_array().cloned())
                    .unwrap_or_default()
                    .iter()
                    .filter_map(|s| s.as_str().map(str::to_owned))
                    .collect();
                Ok(TopicView {
                    id: r.get(0)?,
                    theme: r.get(1)?,
                    direction: r.get(2)?,
                    symbols,
                    note: r.get(4)?,
                    last_reviewed_at: r.get(5)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let alerts = self
            .conn
            .prepare(
                "SELECT id, symbol, title, body, title_fr, body_fr, status, created_at
                 FROM alerts ORDER BY created_at DESC, id",
            )?
            .query_map([], |r| {
                let title: String = r.get(2)?;
                let body: Option<String> = r.get(3)?;
                let title_fr: Option<String> = r.get(4)?;
                let body_fr: Option<String> = r.get(5)?;
                let english = body.filter(|b| !b.trim().is_empty()).unwrap_or(title);
                let text = if french {
                    body_fr
                        .or(title_fr)
                        .filter(|t| !t.trim().is_empty())
                        .unwrap_or(english)
                } else {
                    english
                };
                Ok(AlertView {
                    id: r.get(0)?,
                    symbol: r.get(1)?,
                    text,
                    status: r.get(6)?,
                    created_at: r.get(7)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let mut last_runs: HashMap<String, (String, String)> = HashMap::new();
        for (strategy, status, at) in self
            .conn
            .prepare(
                "SELECT strategy_id, status, created_at FROM rule_runs
                 WHERE strategy_id IS NOT NULL ORDER BY created_at DESC",
            )?
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                ))
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?
        {
            last_runs.entry(strategy).or_insert((status, at));
        }
        let rules = self
            .conn
            .prepare(
                "SELECT id, name, enabled, cadence, rules, scope FROM alert_rules ORDER BY seq",
            )?
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, bool>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, String>(5)?,
                ))
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?
            .into_iter()
            .map(|(id, name, enabled, cadence, rules, scope)| {
                let run = last_runs.get(&id);
                let (conditions, editable) =
                    conditions_of(&json_of(Some(rules)).unwrap_or(Value::Null));
                let (watchlist, symbols) = scope_of(&json_of(Some(scope)).unwrap_or(Value::Null));
                RuleView {
                    last_run_at: run.map(|r| r.1.clone()),
                    last_run_status: run.map(|r| r.0.clone()),
                    id,
                    name,
                    enabled,
                    cadence,
                    conditions,
                    watchlist,
                    symbols,
                    editable,
                }
            })
            .collect();
        let waiting = checkups
            .iter()
            .map(|c| c.reason.waiting)
            .fold(0u32, u32::saturating_add);
        let read_at = self.meta_get(READ_AT)?;
        Ok(CheckupsView {
            checkups,
            goals,
            topics,
            alerts,
            rules,
            held: held_states,
            waiting,
            read_at,
        })
    }
}

// ── the core's calls ──────────────────────────────────────────────────

fn check_lang(lang: &str) -> Result<&str> {
    match lang {
        "en" | "fr" => Ok(lang),
        _ => Err(CoreError::InvalidMessage),
    }
}

fn check_status(s: &str) -> Result<String> {
    match s {
        "healthy" | "drifting" | "broken" | "unscanned" => Ok(s.to_owned()),
        _ => Err(CoreError::Server("bad_status".into())),
    }
}

impl Core {
    fn invest_only(&self) -> Result<()> {
        if self.remote.domain() == "invest" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    /// Runs `call` with a fresh access token, renewing it once if the
    /// server says it expired.
    fn checkups_online<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => call(&self.renew(&session)?.access_token),
            other => other,
        }
    }

    /// Reads the check-ups whole and replaces the device's copy (a step
    /// of Invest's sync). A failed read keeps the last copy.
    pub(crate) fn read_checkups(&self, session: &crate::remote::Session) -> Result<()> {
        let s = self.remote.fetch_checkups(&session.access_token)?;
        self.db().replace_checkups(&s)
    }

    /// Everything Check-ups shows, in `lang` (`en` or `fr`), as of `now`
    /// (RFC 3339; the device's clock when empty): check-ups with their
    /// questions scheduled, goals, topics, alerts, rules, and every
    /// holding by its check-up's state.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language, a bad time
    /// or another product; a store failure.
    pub fn checkups(&self, lang: &str, now: &str) -> Result<CheckupsView> {
        self.invest_only()?;
        let lang = check_lang(lang)?;
        let now = if now.is_empty() {
            OffsetDateTime::now_utc()
        } else {
            instant(now).ok_or(CoreError::InvalidMessage)?
        };
        self.db().checkups_view(lang, now)
    }

    /// Answers one business check (`yes`, `no` or `unsure`; "not sure" is
    /// a fine answer). The server keeps it and evaluates the check-up
    /// again; its new status comes back and is kept.
    ///
    /// # Errors
    /// `Rejected`: `invalid_answer`, `check_not_found`, `thesis_not_found`;
    /// the online errors (an answer is never queued: no operation id).
    pub fn answer_check(&self, thesis_id: &str, check_id: &str, answer: &str) -> Result<String> {
        self.invest_only()?;
        if !matches!(answer, "yes" | "no" | "unsure") {
            return Err(CoreError::Rejected("invalid_answer".into()));
        }
        let c = self
            .db()
            .stored_checkup(thesis_id)?
            .ok_or_else(|| CoreError::Rejected("thesis_not_found".into()))?;
        let known = c.checks.as_array().is_some_and(|a| {
            a.iter()
                .any(|k| k.get("id").and_then(Value::as_str) == Some(check_id))
        });
        if !known {
            return Err(CoreError::Rejected("check_not_found".into()));
        }
        let status = self.checkups_online(|token| {
            self.remote.answer_check(token, thesis_id, check_id, answer)
        })?;
        let status = check_status(&status)?;
        self.db().answered(thesis_id, check_id, answer, &status)?;
        Ok(status)
    }

    /// Adds a question to a check-up: `break` (a deal-breaker) or `drift`
    /// (an early warning), in the holder's words.
    ///
    /// # Errors
    /// `Rejected`: `check_question` (blank or over 200 characters),
    /// `check_bucket`, `check_max` (eight already), `thesis_not_found`;
    /// the online errors.
    pub fn add_check(&self, thesis_id: &str, question: &str, bucket: &str) -> Result<()> {
        self.invest_only()?;
        let question = checked_question(question, bucket)?;
        let c = self
            .db()
            .stored_checkup(thesis_id)?
            .ok_or_else(|| CoreError::Rejected("thesis_not_found".into()))?;
        let mut checks = c.checks.as_array().cloned().unwrap_or_default();
        if checks.len() >= MAX_CHECKS {
            return Err(CoreError::Rejected("check_max".into()));
        }
        checks.push(json!({ "bucket": bucket, "question": question }));
        self.save_checks(thesis_id, &Value::Array(checks), None)
    }

    /// Writes a business check with how its condition is measured (D17
    /// §5.2): a new one, or a change to one (its id, start day and
    /// answers stay). Changing one that was reached in a way that loosens
    /// it needs `reason` (the server says so: `rewrite_reason_required`).
    ///
    /// # Errors
    /// `Rejected`: `check_question`, `check_bucket`, `check_label`,
    /// `check_driver` (not one of its drivers), `check_metric`,
    /// `check_operator`, `check_threshold`, `check_unit`,
    /// `check_persistence`, `check_source`, `check_max`,
    /// `check_not_found`, `thesis_not_found`, `rewrite_reason_required`;
    /// the online errors.
    pub fn save_check(
        &self,
        thesis_id: &str,
        check: &crate::thesis_spec::CheckInput,
        reason: Option<&str>,
    ) -> Result<()> {
        self.invest_only()?;
        let c = self
            .db()
            .stored_checkup(thesis_id)?
            .ok_or_else(|| CoreError::Rejected("thesis_not_found".into()))?;
        let mut checks = c.checks.as_array().cloned().unwrap_or_default();
        let driver_ids: Vec<String> = c
            .drivers
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|d| text(d, "id"))
            .collect();
        if let Some(id) = &check.id {
            let i = checks
                .iter()
                .position(|k| k.get("id").and_then(Value::as_str) == Some(id))
                .ok_or_else(|| CoreError::Rejected("check_not_found".into()))?;
            checks[i] = crate::thesis_spec::check_json(check, Some(&checks[i]), &driver_ids)?;
        } else {
            if checks.len() >= MAX_CHECKS {
                return Err(CoreError::Rejected("check_max".into()));
            }
            checks.push(crate::thesis_spec::check_json(check, None, &driver_ids)?);
        }
        let reason = reason.map(str::trim).filter(|r| !r.is_empty());
        self.save_checks(thesis_id, &Value::Array(checks), reason)
    }

    /// Removes a question. Removing one that was reached loosens the
    /// check-up: the server then asks for the reason (`reason`, kept in
    /// the check-up's history), and refuses without one.
    ///
    /// # Errors
    /// `Rejected`: `rewrite_reason_required` (reached; say why),
    /// `check_not_found`, `thesis_not_found`; the online errors.
    pub fn remove_check(
        &self,
        thesis_id: &str,
        check_id: &str,
        reason: Option<&str>,
    ) -> Result<()> {
        self.invest_only()?;
        let c = self
            .db()
            .stored_checkup(thesis_id)?
            .ok_or_else(|| CoreError::Rejected("thesis_not_found".into()))?;
        let checks = c.checks.as_array().cloned().unwrap_or_default();
        let kept: Vec<Value> = checks
            .iter()
            .filter(|k| k.get("id").and_then(Value::as_str) != Some(check_id))
            .cloned()
            .collect();
        if kept.len() == checks.len() {
            return Err(CoreError::Rejected("check_not_found".into()));
        }
        let reason = reason.map(str::trim).filter(|r| !r.is_empty());
        self.save_checks(thesis_id, &Value::Array(kept), reason)
    }

    fn save_checks(&self, thesis_id: &str, checks: &Value, reason: Option<&str>) -> Result<()> {
        let (saved, status) = self
            .checkups_online(|token| self.remote.save_checks(token, thesis_id, checks, reason))?;
        let status = check_status(&status)?;
        self.db().set_checks(thesis_id, &saved, &status)
    }

    /// Triage of one alert: `acknowledged` (seen) or `dismissed` (gone
    /// from the list), or `new` again. The alert's firing stays the
    /// server's.
    ///
    /// # Errors
    /// `Rejected("invalid_status")` for another word; the online errors.
    pub fn set_alert_status(&self, id: &str, status: &str) -> Result<()> {
        self.invest_only()?;
        if !matches!(status, "new" | "acknowledged" | "dismissed") {
            return Err(CoreError::Rejected("invalid_status".into()));
        }
        self.checkups_online(|token| self.remote.set_signal_status(token, id, status))?;
        self.db().set_alert_status(id, status)
    }

    /// Runs `call` with a fresh access token and the holder's id, renewing
    /// the token once if the server says it expired.
    fn own_online<T>(&self, call: impl Fn(&str, &str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token, &session.user_id) {
            Err(CoreError::SignedOut) => {
                let s = self.renew(&session)?;
                call(&s.access_token, &s.user_id)
            }
            other => other,
        }
    }

    /// Writes a check-up: a new one for a holding (or a ticker the holder
    /// watches), or a change to it. Its reason and role, and the
    /// structure the thesis principles ask for (D17): the kind of bet,
    /// what must go right, the drop that counts as normal, the next
    /// review and what it isn't betting on. A new one reads "Not checked
    /// yet" (or "Not ready", while something is left to finish) until
    /// the daily check looks at it; its questions are added after.
    /// Changing one that is off track is a rewrite: it needs `reason`,
    /// kept in its history. Nothing changed sends nothing. Its id comes
    /// back.
    ///
    /// # Errors
    /// `Rejected`: `checkup_text` (blank or over 4,000 characters),
    /// `invalid_intent`, `invalid_archetype`, `drivers_max`,
    /// `driver_text`, `driver_category`, `drawdown_range`,
    /// `review_kind`, `invalid_date`, `not_betting_text`,
    /// `invalid_symbol`, `invalid_asset_class`, `checkup_exists` (that
    /// holding has one), `thesis_not_found`, `rewrite_reason_required`;
    /// the online errors.
    #[allow(clippy::too_many_lines)]
    pub fn save_checkup(&self, c: &CheckupInput) -> Result<String> {
        use crate::thesis_spec as spec;
        self.invest_only()?;
        let thesis = checked_thesis(&c.thesis)?;
        let intent = checked_intent(&c.intent)?;
        let archetype = match c
            .archetype
            .as_deref()
            .map(str::trim)
            .filter(|a| !a.is_empty())
        {
            Some(a) if spec::ARCHETYPES.contains(&a) => Some(a.to_owned()),
            Some(_) => return Err(CoreError::Rejected("invalid_archetype".into())),
            None => None,
        };
        let not_betting = c
            .not_betting_on
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned);
        if not_betting
            .as_ref()
            .is_some_and(|s| s.chars().count() > spec::NOT_BETTING_MAX)
        {
            return Err(CoreError::Rejected("not_betting_text".into()));
        }
        let drawdown = spec::drawdown_json(c.drawdown_min.as_deref(), c.drawdown_max.as_deref())?;
        let before = match &c.id {
            Some(id) => Some(
                self.db()
                    .stored_checkup(id)?
                    .ok_or_else(|| CoreError::Rejected("thesis_not_found".into()))?,
            ),
            None => None,
        };
        let drivers = spec::drivers_json(
            &c.drivers,
            before.as_ref().map_or(&Value::Null, |b| &b.drivers),
        )?;
        let review = spec::review_json(
            c.review_kind.as_deref(),
            c.review_date.as_deref(),
            before.as_ref().and_then(|b| b.next_review.as_ref()),
        )?;
        // Every part as the table keeps it.
        let parts = [
            ("thesis", json!(thesis)),
            ("intent", json!(intent)),
            ("archetype", archetype.map_or(Value::Null, Value::from)),
            ("drivers", drivers),
            ("expected_drawdown", drawdown),
            ("next_review", review),
            (
                "not_betting_on",
                not_betting.map_or(Value::Null, Value::from),
            ),
        ];
        let row = if let Some(before) = before {
            let id = before.id.clone();
            let now_held = |k: &str| -> Value {
                match k {
                    "thesis" => json!(before.thesis),
                    "intent" => json!(before.intent),
                    "archetype" => before.archetype.clone().map_or(Value::Null, Value::from),
                    "drivers" => before.drivers.clone(),
                    "expected_drawdown" => before.expected_drawdown.clone().unwrap_or(Value::Null),
                    "next_review" => before.next_review.clone().unwrap_or(Value::Null),
                    _ => before
                        .not_betting_on
                        .clone()
                        .map_or(Value::Null, Value::from),
                }
            };
            let empty_list = |v: &Value| v.is_null() || v.as_array().is_some_and(Vec::is_empty);
            let mut row = Map::new();
            for (k, v) in parts {
                let held = now_held(k);
                let same = held == v || (k == "drivers" && empty_list(&held) && empty_list(&v));
                if !same {
                    row.insert(k.to_owned(), v);
                }
            }
            if row.is_empty() {
                return Ok(id);
            }
            if before.status == "broken" {
                let reason: String = c
                    .reason
                    .as_deref()
                    .map(str::trim)
                    .filter(|r| !r.is_empty())
                    .ok_or_else(|| CoreError::Rejected("rewrite_reason_required".into()))?
                    .chars()
                    .take(REWRITE_REASON_MAX)
                    .collect();
                row.insert(
                    "last_rewrite".into(),
                    json!({ "reason": reason, "at": now_iso() }),
                );
            }
            row.insert("id".into(), json!(id));
            let row = Value::Object(row);
            self.own_online(|token, _| {
                self.remote
                    .put_invest_row(token, "invest_theses", CHECKUP_SELECT, &row)
            })?
        } else {
            let symbol = checked_symbol(&c.symbol)?;
            let class = checked_class(&c.asset_class)?;
            if self.db().checkup_for(class, &symbol)?.is_some() {
                return Err(CoreError::Rejected("checkup_exists".into()));
            }
            let mut row = Map::new();
            row.insert("asset_class".into(), json!(class));
            row.insert("symbol".into(), json!(symbol));
            for (k, v) in parts {
                if !v.is_null() {
                    row.insert(k.to_owned(), v);
                }
            }
            self.own_online(|token, user| {
                let mut row = row.clone();
                row.insert("user_id".into(), json!(user));
                self.remote.put_invest_row(
                    token,
                    "invest_theses",
                    CHECKUP_SELECT,
                    &Value::Object(row),
                )
            })
            .map_err(|e| match e {
                // The table keeps one check-up per holding.
                CoreError::Rejected(code) if code == "23505" => {
                    CoreError::Rejected("checkup_exists".into())
                }
                e => e,
            })?
        };
        let saved: ServerCheckup = parsed(row)?;
        check_status(&saved.status)?;
        self.db().put_checkup(&saved)?;
        Ok(saved.id)
    }

    /// Deletes a check-up and its questions. Its history stays on the
    /// server.
    ///
    /// # Errors
    /// `Rejected("thesis_not_found")`; the online errors.
    pub fn delete_checkup(&self, id: &str) -> Result<()> {
        self.invest_only()?;
        if self.db().stored_checkup(id)?.is_none() {
            return Err(CoreError::Rejected("thesis_not_found".into()));
        }
        self.own_online(|token, _| self.remote.delete_invest_row(token, "invest_theses", id))?;
        self.db().drop_checkup(id)
    }

    /// Writes an alert rule: a new one, or a change to one the app can
    /// change ([`RuleView::editable`]). Each condition fires an alert
    /// when its measure is below, above or between its thresholds, on
    /// the holdings it watches; the server runs it on its cadence.
    ///
    /// # Errors
    /// `Rejected`: `rule_name` (blank or over 200 characters),
    /// `invalid_cadence`, `rule_conditions` (none, or over six),
    /// `rule_metric`, `rule_op`, `rule_value`, `rule_title` (blank or
    /// over 120 characters), `invalid_symbol`, `rule_scope` (nothing to
    /// watch, or over 50 tickers), `rule_not_found`,
    /// `rule_not_editable`; the online errors.
    pub fn save_rule(&self, r: &RuleInput) -> Result<()> {
        self.invest_only()?;
        let name = r.name.trim();
        if name.is_empty() || name.chars().count() > RULE_NAME_MAX {
            return Err(CoreError::Rejected("rule_name".into()));
        }
        if !CADENCES.contains(&r.cadence.as_str()) {
            return Err(CoreError::Rejected("invalid_cadence".into()));
        }
        let (rules_before, scope_before) = match &r.id {
            Some(id) => {
                let (rules, scope) = self
                    .db()
                    .stored_rule(id)?
                    .ok_or_else(|| CoreError::Rejected("rule_not_found".into()))?;
                if !conditions_of(&rules).1 {
                    return Err(CoreError::Rejected("rule_not_editable".into()));
                }
                (rules, scope)
            }
            None => (
                Value::Array(Vec::new()),
                Value::Object(serde_json::Map::new()),
            ),
        };
        let rules = rules_json(&r.conditions, &rules_before)?;
        let scope = scope_json(r, &scope_before)?;
        let row = self.own_online(|token, user| {
            let mut row = json!({
                "name": name,
                "cadence": r.cadence,
                "enabled": r.enabled,
                "rules": rules,
                "scope": scope,
            });
            match &r.id {
                Some(id) => row["id"] = json!(id),
                None => row["user_id"] = json!(user),
            }
            self.remote
                .put_invest_row(token, "invest_strategies", RULE_SELECT, &row)
        })?;
        let saved: ServerRule = parsed(row)?;
        self.db().put_rule(&saved)
    }

    /// Turns an alert rule on or off; any rule, the web's too.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`; the online errors.
    pub fn set_rule_enabled(&self, id: &str, enabled: bool) -> Result<()> {
        self.invest_only()?;
        if self.db().stored_rule(id)?.is_none() {
            return Err(CoreError::Rejected("rule_not_found".into()));
        }
        let row = self.own_online(|token, _| {
            self.remote.put_invest_row(
                token,
                "invest_strategies",
                RULE_SELECT,
                &json!({ "id": id, "enabled": enabled }),
            )
        })?;
        let saved: ServerRule = parsed(row)?;
        self.db().put_rule(&saved)
    }

    /// Deletes an alert rule. The alerts it already raised stay.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`; the online errors.
    pub fn delete_rule(&self, id: &str) -> Result<()> {
        self.invest_only()?;
        if self.db().stored_rule(id)?.is_none() {
            return Err(CoreError::Rejected("rule_not_found".into()));
        }
        self.own_online(|token, _| {
            self.remote
                .delete_invest_row(token, "invest_strategies", id)
        })?;
        self.db().drop_rule(id)
    }

    /// A check-up's history (the server's log of every change, answer
    /// and status move), newest first, in `lang`: up to 25 entries, saves
    /// of the same parts in a row on one day merged. Days follow `now`'s
    /// offset (RFC 3339; UTC when empty).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language, a bad time
    /// or another product; `Rejected("thesis_not_found")`; a store
    /// failure.
    pub fn checkup_history(
        &self,
        thesis_id: &str,
        lang: &str,
        now: &str,
    ) -> Result<Vec<HistoryEntry>> {
        self.invest_only()?;
        let lang = check_lang(lang)?;
        let offset = if now.is_empty() {
            time::UtcOffset::UTC
        } else {
            OffsetDateTime::parse(now, &Rfc3339)
                .map_err(|_| CoreError::InvalidMessage)?
                .offset()
        };
        let db = self.db();
        let c = db
            .stored_checkup(thesis_id)?
            .ok_or_else(|| CoreError::Rejected("thesis_not_found".into()))?;
        let events = db.events_for(thesis_id)?;
        Ok(history_entries(&c, &events, lang, offset))
    }

    /// Every kind of bet with the drop that is normal for it and the role
    /// it usually plays: starting points the holder tunes (§4).
    #[must_use]
    pub fn thesis_archetypes(&self) -> Vec<crate::thesis_spec::ArchetypeDefault> {
        crate::thesis_spec::archetype_defaults()
    }

    /// Writes a goal: a target for the whole portfolio, at least or at
    /// most, by a day or not. A new one, or one whose measure, target or
    /// day changes, reads "Not checked yet" until the daily check
    /// measures it; a new name alone keeps its status.
    ///
    /// # Errors
    /// `Rejected`: `goal_title` (blank or over 200 characters),
    /// `goal_metric`, `goal_op`, `goal_target`, `invalid_date`,
    /// `goal_not_found`; the online errors.
    pub fn save_goal(&self, g: &GoalInput) -> Result<String> {
        self.invest_only()?;
        let title = g.title.trim();
        if title.is_empty() || title.chars().count() > GOAL_TITLE_MAX {
            return Err(CoreError::Rejected("goal_title".into()));
        }
        if !GOAL_METRICS.contains(&g.metric.as_str()) {
            return Err(CoreError::Rejected("goal_metric".into()));
        }
        if g.op != "gte" && g.op != "lte" {
            return Err(CoreError::Rejected("goal_op".into()));
        }
        let target =
            typed_threshold(&g.target).ok_or_else(|| CoreError::Rejected("goal_target".into()))?;
        let deadline = crate::thesis_spec::checked_day(g.deadline.as_deref())?;
        let mut row = json!({
            "title": title,
            "metric": g.metric,
            "op": g.op,
            "target": number_json(target),
            "deadline": deadline,
        });
        if let Some(id) = &g.id {
            let before = self
                .db()
                .stored_goal(id)?
                .ok_or_else(|| CoreError::Rejected("goal_not_found".into()))?;
            let same_target = before
                .target
                .trim()
                .parse::<f64>()
                .is_ok_and(|t| (t - target).abs() < 1e-9);
            let measured_same = before.metric == g.metric
                && before.op == g.op
                && same_target
                && before.deadline.as_deref().map(|d| d.get(..10).unwrap_or(d))
                    == deadline.as_deref();
            if measured_same && before.title == title {
                return Ok(id.clone());
            }
            if !measured_same {
                // New criteria: the standing verdict no longer holds.
                row["status"] = json!("unscanned");
            }
            row["id"] = json!(id);
        }
        let saved = self.own_online(|token, user| {
            let mut row = row.clone();
            if g.id.is_none() {
                row["user_id"] = json!(user);
            }
            self.remote
                .put_invest_row(token, "invest_goals", GOAL_SELECT, &row)
        })?;
        let saved: ServerGoal = parsed(saved)?;
        self.db().put_goal(&saved)?;
        Ok(saved.id)
    }

    /// Deletes a goal.
    ///
    /// # Errors
    /// `Rejected("goal_not_found")`; the online errors.
    pub fn delete_goal(&self, id: &str) -> Result<()> {
        self.invest_only()?;
        if !self.db().has_row("goals", id)? {
            return Err(CoreError::Rejected("goal_not_found".into()));
        }
        self.own_online(|token, _| self.remote.delete_invest_row(token, "invest_goals", id))?;
        self.db().drop_from("goals", id)
    }

    /// Writes a topic: something outside the holdings that could move
    /// them, what it could do, and which holdings it touches (none: the
    /// whole portfolio). Writing it counts as looking at it.
    ///
    /// # Errors
    /// `Rejected`: `topic_theme`, `topic_direction`, `invalid_symbol`,
    /// `topic_symbols` (over 50), `topic_note` (over 200 characters),
    /// `topic_not_found`; the online errors.
    pub fn save_topic(&self, t: &TopicInput) -> Result<String> {
        self.invest_only()?;
        if !TOPIC_THEMES.contains(&t.theme.as_str()) {
            return Err(CoreError::Rejected("topic_theme".into()));
        }
        if !TOPIC_DIRECTIONS.contains(&t.direction.as_str()) {
            return Err(CoreError::Rejected("topic_direction".into()));
        }
        let mut symbols: Vec<String> = Vec::new();
        for raw in &t.symbols {
            if raw.trim().is_empty() {
                continue;
            }
            let s = checked_symbol(raw)?;
            if !symbols.contains(&s) {
                symbols.push(s);
            }
        }
        if symbols.len() > RULE_SYMBOLS_MAX {
            return Err(CoreError::Rejected("topic_symbols".into()));
        }
        let note = t
            .note
            .as_deref()
            .map(str::trim)
            .filter(|n| !n.is_empty())
            .map(str::to_owned);
        if note
            .as_ref()
            .is_some_and(|n| n.chars().count() > TOPIC_NOTE_MAX)
        {
            return Err(CoreError::Rejected("topic_note".into()));
        }
        if let Some(id) = &t.id
            && !self.db().has_row("topics", id)?
        {
            return Err(CoreError::Rejected("topic_not_found".into()));
        }
        let saved = self.own_online(|token, user| {
            let mut row = json!({
                "theme": t.theme,
                "direction": t.direction,
                "symbols": symbols,
                "note": note,
                "last_reviewed_at": now_iso(),
            });
            match &t.id {
                Some(id) => row["id"] = json!(id),
                None => row["user_id"] = json!(user),
            }
            self.remote
                .put_invest_row(token, "invest_scan_items", TOPIC_SELECT, &row)
        })?;
        let saved: ServerTopic = parsed(saved)?;
        self.db().put_topic(&saved)?;
        Ok(saved.id)
    }

    /// Marks a topic as looked at today.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`; the online errors.
    pub fn review_topic(&self, id: &str) -> Result<()> {
        self.invest_only()?;
        if !self.db().has_row("topics", id)? {
            return Err(CoreError::Rejected("topic_not_found".into()));
        }
        let saved = self.own_online(|token, _| {
            self.remote.put_invest_row(
                token,
                "invest_scan_items",
                TOPIC_SELECT,
                &json!({ "id": id, "last_reviewed_at": now_iso() }),
            )
        })?;
        let saved: ServerTopic = parsed(saved)?;
        self.db().put_topic(&saved)
    }

    /// Deletes a topic.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`; the online errors.
    pub fn delete_topic(&self, id: &str) -> Result<()> {
        self.invest_only()?;
        if !self.db().has_row("topics", id)? {
            return Err(CoreError::Rejected("topic_not_found".into()));
        }
        self.own_online(|token, _| {
            self.remote
                .delete_invest_row(token, "invest_scan_items", id)
        })?;
        self.db().drop_from("topics", id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(s: &str) -> OffsetDateTime {
        instant(s).unwrap()
    }

    fn answer(check: &str, a: &str, when: &str) -> ServerCheckAnswer {
        ServerCheckAnswer {
            id: format!("{check}-{when}"),
            thesis_id: "t1".into(),
            check_id: check.into(),
            answer: a.into(),
            created_at: when.into(),
        }
    }

    fn check(persistence: Option<&str>) -> Value {
        let mut c = json!({
            "id": "c1", "bucket": "break", "addedAt": "2026-01-01T00:00:00Z",
            "question": "Do its managers still expect growth?",
            "questionFr": "Ses dirigeants prévoient-ils encore de la croissance?",
        });
        if let Some(p) = persistence {
            c["persistence"] = json!(p);
        }
        c
    }

    #[test]
    fn a_new_question_is_due_at_once_and_yes_asks_again_in_a_quarter() {
        let now = at("2026-11-20T12:00:00Z");
        let r = check_result(&check(None), &[], None, "en", now).unwrap();
        assert!(r.due && r.answer.is_none() && r.fired_as.is_none());
        let a = [answer("c1", "yes", "2026-11-01T00:00:00Z")];
        let r = check_result(&check(None), &a, None, "fr", now).unwrap();
        assert!(!r.due);
        assert_eq!(r.due_at, "2027-01-31T00:00:00Z");
        assert!(r.question.starts_with("Ses dirigeants"));
    }

    #[test]
    fn not_sure_asks_again_in_two_weeks_and_twice_is_an_early_warning() {
        let now = at("2026-11-20T12:00:00Z");
        let a = [answer("c1", "unsure", "2026-11-10T00:00:00Z")];
        let r = check_result(&check(None), &a, None, "en", now).unwrap();
        assert_eq!(r.due_at, "2026-11-24T00:00:00Z");
        assert!(r.fired_as.is_none());
        let a = [
            answer("c1", "unsure", "2026-11-10T00:00:00Z"),
            answer("c1", "unsure", "2026-10-20T00:00:00Z"),
        ];
        let r = check_result(&check(None), &a, None, "en", now).unwrap();
        assert_eq!(r.fired_as.as_deref(), Some("drift"));
    }

    #[test]
    fn a_correction_within_a_day_is_one_answer_and_two_quarters_need_sixty_days() {
        let now = at("2026-11-20T12:00:00Z");
        let two = check(Some("2_consecutive_quarters"));
        // Two taps an hour apart: one reading, not two quarters.
        let a = [
            answer("c1", "no", "2026-11-10T01:00:00Z"),
            answer("c1", "no", "2026-11-10T00:00:00Z"),
        ];
        assert!(
            check_result(&two, &a, None, "en", now)
                .unwrap()
                .fired_as
                .is_none()
        );
        // Two "no" a quarter apart reach it.
        let a = [
            answer("c1", "no", "2026-11-10T00:00:00Z"),
            answer("c1", "no", "2026-08-10T00:00:00Z"),
        ];
        assert_eq!(
            check_result(&two, &a, None, "en", now)
                .unwrap()
                .fired_as
                .as_deref(),
            Some("break")
        );
        // One "no" reaches a single-event check in its own bucket.
        let a = [answer("c1", "no", "2026-11-10T00:00:00Z")];
        assert_eq!(
            check_result(&check(None), &a, None, "en", now)
                .unwrap()
                .fired_as
                .as_deref(),
            Some("break")
        );
    }

    #[test]
    fn asked_on_results_it_comes_back_the_day_after_the_next_report() {
        let now = at("2026-11-20T12:00:00Z");
        let mut c = check(None);
        c["checkOn"] = json!("earnings");
        let a = [answer("c1", "yes", "2026-11-01T00:00:00Z")];
        let r = check_result(&c, &a, Some("2026-12-05"), "en", now).unwrap();
        assert_eq!(r.due_at, "2026-12-06T00:00:00Z");
    }

    fn server_checkup(status: &str, evaluated: bool) -> ServerCheckup {
        ServerCheckup {
            id: "t1".into(),
            asset_class: "equity".into(),
            symbol: "SHOP.TO".into(),
            thesis: "I own it because merchants keep moving online.".into(),
            thesis_fr: None,
            intent: "growth".into(),
            checks: json!([check(None)]),
            status: status.into(),
            eval_detail: None,
            last_evaluated_at: evaluated.then(|| "2026-11-19T06:00:00Z".into()),
            reaffirmed_at: None,
            broken_since: None,
            next_review: None,
            archetype: None,
            drivers: serde_json::Value::Null,
            expected_drawdown: None,
            not_betting_on: None,
            break_rules: serde_json::Value::Null,
            drift_rules: serde_json::Value::Null,
        }
    }

    /// The same check-up, finished as the thesis principles ask: its
    /// kind, two drivers, a deal-breaker and two warnings tied to them,
    /// each measured, a normal drop and the next review.
    fn finished(mut c: ServerCheckup) -> ServerCheckup {
        let trigger = |id: &str, bucket: &str, driver: &str| {
            let mut k = check(None);
            k["id"] = json!(id);
            k["bucket"] = json!(bucket);
            k["driverId"] = json!(driver);
            k["metric"] = json!("Revenue growth");
            k["operator"] = json!("<");
            k["threshold"] = json!(10);
            k["source"] = json!("earnings_release");
            k
        };
        c.archetype = Some("compounder".into());
        c.drivers = json!([
            { "id": "d1", "text": "Merchants keep moving online", "category": "growth" },
            { "id": "d2", "text": "Take rate holds", "category": "quality" },
        ]);
        c.checks = json!([
            trigger("c1", "break", "d1"),
            trigger("c2", "drift", "d2"),
            trigger("c3", "drift", "d1"),
        ]);
        c.expected_drawdown = Some(json!({ "minPct": 20, "maxPct": 35 }));
        c.next_review = Some(json!({ "kind": "earnings" }));
        c
    }

    #[test]
    fn an_unanswered_check_never_reads_as_fine() {
        let now = at("2026-11-20T12:00:00Z");
        // Never evaluated, questions waiting: waiting for the holder.
        let v = checkup_view(
            &finished(server_checkup("unscanned", false)),
            &[],
            true,
            "en",
            now,
        );
        assert_eq!(v.shown, "awaiting");
        assert_eq!(v.reason.kind, "waiting");
        // On track on the server, but questions are due: it says so.
        let v = checkup_view(
            &finished(server_checkup("healthy", true)),
            &[],
            true,
            "en",
            now,
        );
        assert_eq!(v.shown, "healthy");
        assert_eq!(
            (v.reason.kind.as_str(), v.reason.waiting),
            ("ok_waiting", 3)
        );
        // A warning with nothing to explain it reads "not checked yet".
        let v = checkup_view(
            &finished(server_checkup("drifting", true)),
            &[],
            true,
            "en",
            now,
        );
        assert_eq!(v.shown, "unscanned");
    }

    #[test]
    fn a_check_up_with_something_left_to_finish_is_not_ready() {
        let now = at("2026-11-20T12:00:00Z");
        // Waiting for answers, on track or a bare warning: not ready
        // while the spec has an error, and it lists what is left.
        for status in ["unscanned", "healthy", "drifting"] {
            let v = checkup_view(
                &server_checkup(status, status != "unscanned"),
                &[],
                true,
                "en",
                now,
            );
            assert_eq!(v.shown, "not_ready", "{status}");
            let ids: Vec<&str> = v.findings.iter().map(|f| f.id.as_str()).collect();
            assert_eq!(ids, ["L1", "L2", "L3", "L5", "L7", "L8", "L18"]);
        }
        // A reached deal-breaker it can explain shows, ready or not.
        let mut c = server_checkup("broken", true);
        c.eval_detail = Some(json!({ "checks": [
            { "checkId": "c1", "answer": "no", "firedAs": "break", "dueAt": "x" }
        ]}));
        let a = [answer("c1", "no", "2026-11-18T00:00:00Z")];
        assert_eq!(checkup_view(&c, &a, true, "en", now).shown, "broken");
        // Price rules left over: the holder's answers can't score it alone.
        let mut c = finished(server_checkup("unscanned", false));
        assert_eq!(checkup_view(&c, &[], true, "en", now).shown, "awaiting");
        c.break_rules = json!([{ "metric": "price" }]);
        assert_eq!(checkup_view(&c, &[], true, "en", now).shown, "not_ready");
        // Its structure, in the reader's language where there is some.
        let mut c = finished(server_checkup("healthy", true));
        c.drivers[0]["textFr"] = json!("Les marchands passent en ligne");
        c.drivers[0]["checkpointDate"] = json!("2027-03-31T00:00:00Z");
        c.next_review = Some(
            json!({ "kind": "earnings", "date": "2027-02-10", "dateFrom": "market", "estimate": true }),
        );
        let v = checkup_view(&c, &[], true, "fr", now);
        assert_eq!(v.drivers[0].text, "Les marchands passent en ligne");
        assert_eq!(v.drivers[0].own_text, "Merchants keep moving online");
        assert_eq!(v.drivers[0].checkpoint_date.as_deref(), Some("2027-03-31"));
        assert_eq!((v.drawdown_min, v.drawdown_max), (Some(20), Some(35)));
        assert_eq!(
            (
                v.review_kind.as_deref(),
                v.review_date.as_deref(),
                v.review_from.as_deref(),
                v.review_estimate
            ),
            (Some("earnings"), Some("2027-02-10"), Some("market"), true)
        );
        assert_eq!(v.checks[0].metric.as_deref(), Some("Revenue growth"));
        assert_eq!(v.checks[0].threshold.as_deref(), Some("10"));
        assert_eq!(v.checks[0].driver_id.as_deref(), Some("d1"));
    }

    #[test]
    fn the_history_merges_saves_and_says_what_moved() {
        let utc = time::UtcOffset::UTC;
        let mut c = finished(server_checkup("healthy", true));
        c.checks[0]["label"] = json!("Revenue growth below 10%");
        let ev = |id: &str, kind: &str, at: &str, detail: Value| ServerThesisEvent {
            id: id.into(),
            thesis_id: "t1".into(),
            kind: kind.into(),
            detail,
            created_at: at.into(),
        };
        let before_c1 = c.checks[0].clone();
        let mut old_c1 = before_c1.clone();
        old_c1["threshold"] = json!(8);
        let checks_now: Vec<Value> = c.checks.as_array().unwrap().clone();
        let checks_before: Vec<Value> = vec![old_c1.clone(), checks_now[1].clone()];
        let checks_oldest: Vec<Value> = vec![old_c1.clone()];
        let events = [
            ev(
                "e5",
                "evaluated",
                "2026-11-20T06:00:00Z",
                json!({ "status": { "from": "unscanned", "to": "healthy" } }),
            ),
            ev(
                "e4",
                "edited",
                "2026-11-19T16:00:00Z",
                json!({ "fields": ["checks"], "prev": { "checks": checks_before } }),
            ),
            ev(
                "e3",
                "edited",
                "2026-11-19T15:00:00Z",
                json!({ "fields": ["checks"], "prev": { "checks": checks_oldest } }),
            ),
            ev(
                "e2",
                "answered",
                "2026-11-18T12:00:00Z",
                json!({ "checkId": "c1", "answer": "yes", "question": "Do its managers still expect growth?" }),
            ),
            ev(
                "e1",
                "filed",
                "2026-11-01T12:00:00Z",
                json!({ "intent": "growth" }),
            ),
        ];
        let h = history_entries(&c, &events, "en", utc);
        let kinds: Vec<(&str, u32, bool)> = h
            .iter()
            .map(|e| (e.kind.as_str(), e.saves, e.marked))
            .collect();
        assert_eq!(
            kinds,
            [
                ("evaluated", 1, true),
                ("edited", 2, false),
                ("answered", 1, true),
                ("filed", 1, false)
            ]
        );
        assert_eq!(
            (h[0].status_from.as_deref(), h[0].status_to.as_deref()),
            (Some("unscanned"), Some("healthy"))
        );
        // Two saves on one day: from before the first to after the last.
        let d = &h[1].diffs[0];
        assert_eq!(d.field, "checks");
        assert_eq!(
            d.added,
            [
                "Do its managers still expect growth?",
                "Do its managers still expect growth?"
            ]
        );
        assert_eq!(d.changed, ["Revenue growth below 10%"]);
        assert_eq!(d.removed, Vec::<String>::new());
        assert_eq!(
            h[2].question.as_deref(),
            Some("Do its managers still expect growth?")
        );
        assert_eq!(h[3].intent.as_deref(), Some("growth"));
        // Where the day ends between them, they are two entries.
        let east = time::UtcOffset::from_hms(8, 30, 0).unwrap();
        assert_eq!(history_entries(&c, &events, "en", east).len(), 5);
    }

    #[test]
    fn a_reached_deal_breaker_says_which_question_and_the_day_to_decide_by() {
        let now = at("2026-11-20T12:00:00Z");
        let mut c = server_checkup("broken", true);
        c.broken_since = Some("2026-11-19T06:00:00Z".into());
        c.eval_detail = Some(json!({ "checks": [
            { "checkId": "c1", "answer": "no", "firedAs": "break", "dueAt": "x" }
        ]}));
        let a = [answer("c1", "no", "2026-11-18T00:00:00Z")];
        let v = checkup_view(&c, &a, true, "en", now);
        assert_eq!(v.shown, "broken");
        assert_eq!(v.reason.kind, "reached");
        assert_eq!(v.reason.bucket.as_deref(), Some("break"));
        assert_eq!(v.reason.answer.as_deref(), Some("no"));
        assert_eq!(v.decide_by.as_deref(), Some("2026-12-03"));
        // Nothing reached now, one clean check so far: it heals after one more.
        c.eval_detail = Some(json!({ "checks": [], "improvedEvals": 1 }));
        let v = checkup_view(&c, &a, true, "en", now);
        assert_eq!(
            (v.shown.as_str(), v.reason.kind.as_str()),
            ("broken", "healing")
        );
        assert_eq!(v.reason.heal_left, 1);
    }

    #[test]
    fn a_new_question_must_be_askable() {
        assert!(checked_question("  ", "break").is_err());
        assert!(checked_question(&"x".repeat(201), "drift").is_err());
        assert!(checked_question("Still growing?", "sideways").is_err());
        assert_eq!(
            checked_question(" Still growing? ", "drift").unwrap(),
            "Still growing?"
        );
    }

    #[test]
    fn a_threshold_reads_as_typed_in_either_language() {
        assert_eq!(typed_threshold("150"), Some(150.0));
        assert_eq!(typed_threshold("-5"), Some(-5.0));
        assert_eq!(typed_threshold("\u{2212}5"), Some(-5.0));
        assert_eq!(typed_threshold("1\u{202f}234,5"), Some(1234.5));
        assert_eq!(typed_threshold("12 %"), Some(12.0));
        assert_eq!(typed_threshold("1,234.5"), Some(1234.5));
        assert_eq!(typed_threshold("$20"), None);
        assert_eq!(typed_threshold("1.2.3"), None);
        assert_eq!(typed_threshold("5-"), None);
        assert_eq!(typed_threshold(""), None);
        assert_eq!(typed_threshold("1e3"), None);
        assert_eq!(typed_threshold("2000000000000"), None);
        // Stored as the web stores them, shown back plainly.
        assert_eq!(number_json(150.0), json!(150));
        assert_eq!(number_json(5.5), json!(5.5));
        assert_eq!(number_text(&json!(150)).as_deref(), Some("150"));
        assert_eq!(number_text(&json!(150.0)).as_deref(), Some("150"));
        assert_eq!(number_text(&json!(-0.25)).as_deref(), Some("-0.25"));
        assert_eq!(number_text(&json!("150")), None);
    }

    #[test]
    fn a_rule_the_app_cannot_read_whole_stays_the_web_s() {
        let (c, editable) = conditions_of(&json!([
            { "id": "a", "type": "signal", "severity": "insight", "metric": "vs_ma50",
              "op": "between", "value": -2, "value2": 2, "title": "Near its average" },
        ]));
        assert!(editable);
        assert_eq!(c[0].value2.as_deref(), Some("2"));
        // An order draft, an unknown measure, or nothing at all.
        for rules in [
            json!([{ "type": "order_proposal", "metric": "price", "op": "gt", "value": 1, "title": "x" }]),
            json!([{ "type": "signal", "metric": "pe_ratio", "op": "gt", "value": 1, "title": "x" }]),
            json!([]),
            json!(null),
        ] {
            assert!(!conditions_of(&rules).1, "{rules}");
        }
    }
}

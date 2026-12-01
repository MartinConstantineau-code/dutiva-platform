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
use serde_json::{Value, json};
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
     checks,status,eval_detail,last_evaluated_at,reaffirmed_at,broken_since,next_review";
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
fn instant(s: &str) -> Option<OffsetDateTime> {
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

/// What a check-up shows (`shownThesisStatus`, without the spec's lint).
fn shown(c: &ServerCheckup, reason: &CheckupReason, has_checks: bool) -> String {
    let warning = c.status == "drifting" || c.status == "broken";
    if warning && c.last_evaluated_at.is_some() && reason.kind != "none" {
        return c.status.clone();
    }
    if c.last_evaluated_at.is_none() && has_checks {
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
        "awaiting" => 2,
        "unscanned" => 3,
        _ => 4,
    }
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
    let shown = shown(c, &reason, !checks.is_empty());
    let decide_by = (c.status == "broken" && reason.kind != "none")
        .then(|| c.broken_since.as_deref().and_then(instant))
        .flatten()
        .map(|t| day_of(t + Duration::days(DECIDE_DAYS)));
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
fn number_json(v: f64) -> Value {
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

// ── the store ─────────────────────────────────────────────────────────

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
             DELETE FROM rule_runs;",
        )?;
        {
            let mut ins = tx.prepare(
                "INSERT INTO checkups (id, asset_class, symbol, thesis, thesis_fr, intent, checks,
                   status, eval_detail, last_evaluated_at, reaffirmed_at, broken_since,
                   next_review, seq)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)",
            )?;
            for (i, x) in s.checkups.iter().enumerate() {
                ins.execute(params![
                    x.id,
                    x.asset_class,
                    x.symbol,
                    x.thesis,
                    x.thesis_fr,
                    x.intent,
                    json_text(&x.checks),
                    x.status,
                    x.eval_detail.as_ref().map(json_text),
                    x.last_evaluated_at,
                    x.reaffirmed_at,
                    x.broken_since,
                    x.next_review.as_ref().map(json_text),
                    i64::try_from(i).unwrap_or(i64::MAX),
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
        let rows = self
            .conn
            .prepare(
                "SELECT id, asset_class, symbol, thesis, thesis_fr, intent, checks, status,
                   eval_detail, last_evaluated_at, reaffirmed_at, broken_since, next_review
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
                    checks: json_of(r.get(6)?).unwrap_or(Value::Array(Vec::new())),
                    status: r.get(7)?,
                    eval_detail: json_of(r.get(8)?),
                    last_evaluated_at: r.get(9)?,
                    reaffirmed_at: r.get(10)?,
                    broken_since: r.get(11)?,
                    next_review: json_of(r.get(12)?),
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
        self.conn.execute(
            "INSERT OR REPLACE INTO checkups (id, asset_class, symbol, thesis, thesis_fr, intent,
               checks, status, eval_detail, last_evaluated_at, reaffirmed_at, broken_since,
               next_review, seq)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13,
               COALESCE((SELECT seq FROM checkups WHERE id = ?1),
                        (SELECT COALESCE(MAX(seq), -1) + 1 FROM checkups)))",
            params![
                x.id,
                x.asset_class,
                x.symbol,
                x.thesis,
                x.thesis_fr,
                x.intent,
                json_text(&x.checks),
                x.status,
                x.eval_detail.as_ref().map(json_text),
                x.last_evaluated_at,
                x.reaffirmed_at,
                x.broken_since,
                x.next_review.as_ref().map(json_text),
            ],
        )?;
        Ok(())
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
    /// watches), or a change to its reason or role. A new one reads "Not
    /// checked yet" until the daily check looks at it; its questions are
    /// added after. Changing one that is off track is a rewrite: it needs
    /// `reason`, kept in its history. Its id comes back.
    ///
    /// # Errors
    /// `Rejected`: `checkup_text` (blank or over 4,000 characters),
    /// `invalid_intent`, `invalid_symbol`, `invalid_asset_class`,
    /// `checkup_exists` (that holding has one), `thesis_not_found`,
    /// `rewrite_reason_required`; the online errors.
    pub fn save_checkup(&self, c: &CheckupInput) -> Result<String> {
        self.invest_only()?;
        let thesis = checked_thesis(&c.thesis)?;
        let intent = checked_intent(&c.intent)?;
        let row = if let Some(id) = &c.id {
            let before = self
                .db()
                .stored_checkup(id)?
                .ok_or_else(|| CoreError::Rejected("thesis_not_found".into()))?;
            if before.thesis == thesis && before.intent == intent {
                return Ok(id.clone());
            }
            let mut row = json!({ "id": id, "thesis": thesis, "intent": intent });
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
                row["last_rewrite"] = json!({ "reason": reason, "at": now_iso() });
            }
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
            self.own_online(|token, user| {
                self.remote.put_invest_row(
                    token,
                    "invest_theses",
                    CHECKUP_SELECT,
                    &json!({
                        "user_id": user,
                        "asset_class": class,
                        "symbol": symbol,
                        "thesis": thesis,
                        "intent": intent,
                    }),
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
        }
    }

    #[test]
    fn an_unanswered_check_never_reads_as_fine() {
        let now = at("2026-11-20T12:00:00Z");
        // Never evaluated, questions waiting: waiting for the holder.
        let v = checkup_view(&server_checkup("unscanned", false), &[], true, "en", now);
        assert_eq!(v.shown, "awaiting");
        assert_eq!(v.reason.kind, "waiting");
        // On track on the server, but a question is due: it says so.
        let v = checkup_view(&server_checkup("healthy", true), &[], true, "en", now);
        assert_eq!(v.shown, "healthy");
        assert_eq!(
            (v.reason.kind.as_str(), v.reason.waiting),
            ("ok_waiting", 1)
        );
        // A warning with nothing to explain it reads "not checked yet".
        let v = checkup_view(&server_checkup("drifting", true), &[], true, "en", now);
        assert_eq!(v.shown, "unscanned");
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

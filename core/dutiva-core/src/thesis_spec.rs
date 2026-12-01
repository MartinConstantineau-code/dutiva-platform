//! A check-up's structure as the investment thesis principles ask for it
//! (Invest repo `docs/THESIS-PRINCIPLES.md`, D17), ported from
//! `src/data/thesisSpec.ts` so the app and the web give one answer to "is
//! this check-up ready?": the kind of bet and its starting points, what
//! must go right (drivers), the drop that counts as normal, the next
//! review, and the lint that lists what is left to finish.
//!
//! The lint returns rule ids and counts, never words; the app says them
//! (`InvestThesis` in `dutiva_l10n`). An error-level finding makes a
//! check-up "Not ready" (`not_ready`) unless a deal-breaker or warning it
//! can explain has been reached.

use std::sync::LazyLock;

use regex::Regex;
use serde_json::{Map, Value, json};
use time::OffsetDateTime;

use crate::checkups::{ServerCheckup, instant};
use crate::error::{CoreError, Result};

/// The kinds of bet (`Archetype`).
pub const ARCHETYPES: &[&str] = &[
    "compounder",
    "cyclical",
    "priced_for_perfection",
    "milestone",
    "cash_option",
    "crypto_network",
    "index",
];

/// What a driver is about (`DriverCategory`).
pub const DRIVER_CATEGORIES: &[&str] = &[
    "growth",
    "quality",
    "durability",
    "balance_sheet",
    "execution",
    "external",
];

/// How a trigger compares (`TriggerOperator`).
pub const TRIGGER_OPERATORS: &[&str] = &["<", "<=", ">", ">=", "="];

/// How long a trigger's condition must last (`TriggerPersistence`).
pub const TRIGGER_PERSISTENCE: &[&str] = &[
    "single_event",
    "1_quarter",
    "2_consecutive_quarters",
    "3_months",
];

/// Where a trigger's figure is reported (`TriggerSource`).
pub const TRIGGER_SOURCES: &[&str] = &[
    "earnings_release",
    "earnings_guidance",
    "filing",
    "company_announcement",
    "on_chain",
    "etf_flows",
    "news",
];

/// When the next review is: the next results report, a date, an event.
pub const REVIEW_KINDS: &[&str] = &["earnings", "date", "event"];

/// The most drivers a check-up holds.
pub const DRIVERS_MAX: usize = 4;
/// The longest driver the server keeps.
pub const DRIVER_TEXT_MAX: usize = 240;
/// The longest "not betting on" the server keeps.
pub const NOT_BETTING_MAX: usize = 600;
/// The longest trigger measure, unit and level the server keeps.
pub const METRIC_MAX: usize = 120;
/// The longest unit.
pub const UNIT_MAX: usize = 24;
/// The longest level, when it isn't a number.
pub const THRESHOLD_MAX: usize = 40;

/// A kind of bet's starting points (§4): the drop that is normal for it
/// and the role it usually plays. The holder tunes them.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ArchetypeDefault {
    /// One of [`ARCHETYPES`].
    pub archetype: String,
    /// The normal drop's low end, percent.
    pub min_pct: u32,
    /// Its high end, percent.
    pub max_pct: u32,
    /// `core`, `growth` or `speculative`.
    pub role: String,
}

/// Every kind of bet with its starting points, in order.
#[must_use]
pub fn archetype_defaults() -> Vec<ArchetypeDefault> {
    [
        ("compounder", 20, 35, "core"),
        ("cyclical", 30, 50, "growth"),
        ("priced_for_perfection", 40, 60, "growth"),
        ("milestone", 50, 80, "speculative"),
        ("cash_option", 50, 80, "speculative"),
        ("crypto_network", 60, 85, "speculative"),
        ("index", 20, 35, "core"),
    ]
    .into_iter()
    .map(|(a, min, max, role)| ArchetypeDefault {
        archetype: a.into(),
        min_pct: min,
        max_pct: max,
        role: role.into(),
    })
    .collect()
}

/// One thing the check-up still needs, or would do better with.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LintFinding {
    /// The rule (`L1`…`L19`), which the app says in words.
    pub id: String,
    /// An error keeps the check-up from being checked; a warning is
    /// worth fixing.
    pub error: bool,
    /// How many things it counts (drivers, triggers, words), for the
    /// sentence.
    pub count: Option<u32>,
}

/// The stock's own price, market value or valuation as what a trigger
/// measures (D24); a price inside the business is a business fact.
static PRICE_WORDS: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"(?i)\b(share price|stock price|price target|target price|market cap(?:itali[sz]ation)?|valuation|p/e|forward p/e|price[- ]to[- ](?:earnings|sales|book)|cours de l'action|cours boursier|capitalisation boursière)\b",
    )
    .expect("a valid pattern")
});

/// A measure that is the price itself ("Price", "Le cours").
static PRICE_ITSELF: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"(?i)^(?:the |its |le |son )?(?:price|prix|cours)\b").expect("a valid pattern")
});

/// …unless it is the price of something ("price of copper").
static PRICE_OF: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"(?i)^\s+(?:of|de|du|des|d')\b").expect("a valid pattern"));

/// Vague words that need a number beside them.
static VAGUE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"(?i)\b(significant(?:ly)?|strong(?:ly)?|slows?|slowing|weak(?:ens|ening)?|meaningful(?:ly)?|substantial(?:ly)?)\b",
    )
    .expect("a valid pattern")
});

fn text(v: &Value, key: &str) -> Option<String> {
    v.get(key)
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}

fn count(n: usize) -> u32 {
    u32::try_from(n).unwrap_or(u32::MAX)
}

/// What a trigger is judged on: what it measures, else its words.
fn trigger_text(c: &Value) -> String {
    ["metric", "label", "question"]
        .iter()
        .filter_map(|k| text(c, k))
        .collect::<Vec<_>>()
        .join(" ")
}

fn price_itself(s: &str) -> bool {
    PRICE_ITSELF
        .find(s)
        .is_some_and(|m| !PRICE_OF.is_match(&s[m.end()..]))
}

fn price_trigger(c: &Value) -> bool {
    PRICE_WORDS.is_match(&trigger_text(c))
        || ["metric", "label"]
            .iter()
            .filter_map(|k| text(c, k))
            .any(|s| price_itself(&s))
}

/// A stored level as text: a number plainly, or the words kept.
pub(crate) fn threshold_text(c: &Value) -> Option<String> {
    match c.get("threshold")? {
        Value::Number(n) => n.as_f64().map(|f| {
            if f.fract() == 0.0 && f.abs() < 9e15 {
                #[allow(clippy::cast_possible_truncation)]
                let whole = f as i64;
                whole.to_string()
            } else {
                f.to_string()
            }
        }),
        Value::String(s) if !s.trim().is_empty() => Some(s.trim().to_owned()),
        _ => None,
    }
}

/// The lint (`lintThesis`), in its order: what the check-up still needs
/// (errors) and what would make it better (warnings), as of `now`.
#[must_use]
#[allow(clippy::too_many_lines)]
pub fn lint(x: &ServerCheckup, now: OffsetDateTime) -> Vec<LintFinding> {
    let mut out = Vec::new();
    let mut push = |id: &str, error: bool, n: Option<usize>| {
        out.push(LintFinding {
            id: id.into(),
            error,
            count: n.map(count),
        });
    };
    let empty = Vec::new();
    let drivers = x.drivers.as_array().unwrap_or(&empty);
    let checks = x.checks.as_array().unwrap_or(&empty);
    let bucket = |c: &&Value, b: &str| c.get("bucket").and_then(Value::as_str) == Some(b);
    let breaks = checks.iter().filter(|c| bucket(c, "break")).count();
    let drifts = checks.iter().filter(|c| bucket(c, "drift")).count();

    if x.archetype.as_deref().is_none_or(|a| a.trim().is_empty()) || x.intent.trim().is_empty() {
        push("L1", true, None);
    }
    let n = x.thesis.split_whitespace().count();
    if !(60..=120).contains(&n) {
        push("L2", false, Some(n));
    }
    if !(2..=4).contains(&drivers.len()) {
        push("L3", true, Some(drivers.len()));
    }
    let driver_ids: Vec<String> = drivers.iter().filter_map(|d| text(d, "id")).collect();
    let unlinked = drivers
        .iter()
        .filter(|d| {
            let id = text(d, "id");
            !checks
                .iter()
                .any(|c| id.is_some() && text(c, "driverId") == id)
        })
        .count();
    let orphans = checks
        .iter()
        .filter(|c| text(c, "driverId").is_none_or(|id| !driver_ids.contains(&id)))
        .count();
    if !drivers.is_empty() && unlinked + orphans > 0 {
        push("L4", true, Some(unlinked + orphans));
    }
    let incomplete = checks
        .iter()
        .filter(|c| {
            text(c, "metric").is_none()
                || text(c, "operator").is_none()
                || threshold_text(c).is_none()
                || text(c, "source").is_none()
        })
        .count();
    if incomplete > 0 {
        push("L5", true, Some(incomplete));
    }
    let rules = |v: &Value| v.as_array().map_or(0, Vec::len);
    let priced = rules(&x.break_rules)
        + rules(&x.drift_rules)
        + checks.iter().filter(|c| price_trigger(c)).count();
    if priced > 0 {
        push("L6", true, Some(priced));
    }
    if !(1..=3).contains(&breaks) || !(2..=5).contains(&drifts) {
        push("L7", true, None);
    }
    if drawdown_of(x).is_none() {
        push("L8", true, None);
    }
    // A milestone bet needs a milestone dated (D23).
    if x.archetype.as_deref() == Some("milestone")
        && !drivers.is_empty()
        && !drivers.iter().any(|d| text(d, "checkpointDate").is_some())
    {
        push("L9", true, None);
    }
    if x.archetype.as_deref() == Some("cash_option")
        && x.not_betting_on
            .as_deref()
            .is_none_or(|s| s.trim().is_empty())
    {
        push("L13", true, None);
    }
    let review = x.next_review.as_ref().filter(|r| r.is_object());
    let ahead = review
        .and_then(|r| text(r, "date"))
        .and_then(|d| instant(&d))
        .is_some_and(|d| d > now);
    let dated = review.and_then(|r| text(r, "date")).is_some();
    let by_date = review.and_then(|r| text(r, "kind")).as_deref() == Some("date");
    if review.is_none() || (by_date && !ahead) || (dated && !ahead) {
        push("L18", false, None);
    }
    let vague = checks
        .iter()
        .filter(|c| {
            let t = trigger_text(c);
            let level = threshold_text(c).unwrap_or_default();
            VAGUE.is_match(&t) && !format!("{t} {level}").chars().any(|ch| ch.is_ascii_digit())
        })
        .count();
    if vague > 0 {
        push("L19", false, Some(vague));
    }
    out
}

/// Whether any finding keeps the check-up from being checked.
#[must_use]
pub fn has_errors(findings: &[LintFinding]) -> bool {
    findings.iter().any(|f| f.error)
}

/// The normal drop as stored, when it is a valid range.
pub(crate) fn drawdown_of(x: &ServerCheckup) -> Option<(u32, u32)> {
    let d = x.expected_drawdown.as_ref()?;
    let min = d.get("minPct").and_then(Value::as_f64)?;
    let max = d.get("maxPct").and_then(Value::as_f64)?;
    if !min.is_finite() || !max.is_finite() || min < 0.0 || max > 100.0 || min > max {
        return None;
    }
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
    Some((min.round() as u32, max.round() as u32))
}

// ── what the holder writes ────────────────────────────────────────────

/// One thing that must go right, as the holder writes it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DriverInput {
    /// The driver being kept; `None` for a new one.
    pub id: Option<String>,
    /// In the holder's words (240 characters at most).
    pub text: String,
    /// One of [`DRIVER_CATEGORIES`].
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
    /// One of [`TRIGGER_OPERATORS`].
    pub operator: Option<String>,
    /// The level, as typed (a number, or a few words).
    pub threshold: Option<String>,
    /// Its unit ("%").
    pub unit: Option<String>,
    /// One of [`TRIGGER_PERSISTENCE`].
    pub persistence: Option<String>,
    /// One of [`TRIGGER_SOURCES`].
    pub source: Option<String>,
}

fn rejected(code: &str) -> CoreError {
    CoreError::Rejected(code.into())
}

fn bounded(v: Option<&str>, max: usize, code: &str) -> Result<Option<String>> {
    match v.map(str::trim).filter(|s| !s.is_empty()) {
        Some(s) if s.chars().count() > max => Err(rejected(code)),
        Some(s) => Ok(Some(s.to_owned())),
        None => Ok(None),
    }
}

fn one_of(v: Option<&str>, set: &[&str], code: &str) -> Result<Option<String>> {
    match v.map(str::trim).filter(|s| !s.is_empty()) {
        Some(s) if set.contains(&s) => Ok(Some(s.to_owned())),
        Some(_) => Err(rejected(code)),
        None => Ok(None),
    }
}

/// A calendar day as `YYYY-MM-DD`.
pub(crate) fn checked_day(v: Option<&str>) -> Result<Option<String>> {
    match v.map(str::trim).filter(|s| !s.is_empty()) {
        Some(s) => {
            let f = time::macros::format_description!("[year]-[month]-[day]");
            time::Date::parse(s, &f)
                .map(|d| Some(d.to_string()))
                .map_err(|_| rejected("invalid_date"))
        }
        None => Ok(None),
    }
}

/// The drivers as the server keeps them (`normalizeDrivers`): one kept
/// keeps its id and anything else it carried, its French only while its
/// words stay the same; a new one gets an id.
pub(crate) fn drivers_json(input: &[DriverInput], before: &Value) -> Result<Value> {
    if input.len() > DRIVERS_MAX {
        return Err(rejected("drivers_max"));
    }
    let prior = before.as_array().map_or(&[][..], Vec::as_slice);
    let mut out = Vec::with_capacity(input.len());
    for d in input {
        let words = bounded(Some(&d.text), DRIVER_TEXT_MAX, "driver_text")?
            .ok_or_else(|| rejected("driver_text"))?;
        let category = one_of(Some(&d.category), DRIVER_CATEGORIES, "driver_category")?
            .unwrap_or_else(|| "growth".into());
        let date = checked_day(d.checkpoint_date.as_deref())?;
        let kept =
            d.id.as_deref()
                .and_then(|id| prior.iter().find(|p| text(p, "id").as_deref() == Some(id)));
        let mut o: Map<String, Value> =
            kept.and_then(|k| k.as_object().cloned())
                .unwrap_or_else(|| {
                    let mut m = Map::new();
                    m.insert("id".into(), json!(uuid::Uuid::new_v4().to_string()));
                    m
                });
        if o.get("text").and_then(Value::as_str).map(str::trim) != Some(words.as_str()) {
            o.remove("textFr");
        }
        o.insert("text".into(), json!(words));
        o.insert("category".into(), json!(category));
        match date {
            Some(day) => o.insert("checkpointDate".into(), json!(day)),
            None => o.remove("checkpointDate"),
        };
        out.push(Value::Object(o));
    }
    Ok(Value::Array(out))
}

/// The normal drop as stored: both ends blank is none; otherwise two
/// whole percents, low to high.
pub(crate) fn drawdown_json(min: Option<&str>, max: Option<&str>) -> Result<Value> {
    let read = |v: Option<&str>| -> Result<Option<u32>> {
        match v.map(str::trim).filter(|s| !s.is_empty()) {
            Some(s) => s
                .trim_end_matches('%')
                .trim()
                .parse::<u32>()
                .map(Some)
                .map_err(|_| rejected("drawdown_range")),
            None => Ok(None),
        }
    };
    match (read(min)?, read(max)?) {
        (None, None) => Ok(Value::Null),
        (Some(lo), Some(hi)) if lo <= hi && hi <= 100 => Ok(json!({ "minPct": lo, "maxPct": hi })),
        _ => Err(rejected("drawdown_range")),
    }
}

/// The next review as stored. A results date the market gave stays the
/// market's while the holder leaves it as it was; one set here is the
/// holder's (D29). A note it carried stays while its kind does.
pub(crate) fn review_json(
    kind: Option<&str>,
    date: Option<&str>,
    before: Option<&Value>,
) -> Result<Value> {
    let Some(kind) = one_of(kind, REVIEW_KINDS, "review_kind")? else {
        return Ok(Value::Null);
    };
    let date = checked_day(date)?;
    let before = before.filter(|b| b.is_object());
    let same_kind = before.and_then(|b| text(b, "kind")).as_deref() == Some(kind.as_str());
    let mut o = Map::new();
    o.insert("kind".into(), json!(kind));
    if let Some(day) = &date {
        o.insert("date".into(), json!(day));
    }
    if same_kind && let Some(note) = before.and_then(|b| text(b, "note")) {
        o.insert("note".into(), json!(note));
    }
    if let Some(day) = &date
        && kind == "earnings"
    {
        let market = same_kind
            && before.and_then(|b| text(b, "dateFrom")).as_deref() == Some("market")
            && before
                .and_then(|b| text(b, "date"))
                .is_some_and(|d| d.get(..10) == Some(day.as_str()));
        if market {
            o.insert("dateFrom".into(), json!("market"));
            if before
                .and_then(|b| b.get("estimate"))
                .and_then(Value::as_bool)
                == Some(true)
            {
                o.insert("estimate".into(), json!(true));
            }
        } else {
            o.insert("dateFrom".into(), json!("holder"));
        }
    }
    Ok(Value::Object(o))
}

/// A check as the server keeps it (`normalizeChecks`): one changed keeps
/// its id, start day and anything else it carried; a cleared field goes.
pub(crate) fn check_json(
    c: &CheckInput,
    before: Option<&Value>,
    driver_ids: &[String],
) -> Result<Value> {
    let question = bounded(
        Some(&c.question),
        crate::checkups::QUESTION_MAX,
        "check_question",
    )?
    .ok_or_else(|| rejected("check_question"))?;
    if c.bucket != "break" && c.bucket != "drift" {
        return Err(rejected("check_bucket"));
    }
    let label = bounded(
        c.label.as_deref(),
        crate::checkups::QUESTION_MAX,
        "check_label",
    )?;
    let driver = bounded(c.driver_id.as_deref(), 64, "check_driver")?;
    if driver.as_ref().is_some_and(|d| !driver_ids.contains(d)) {
        return Err(rejected("check_driver"));
    }
    let metric = bounded(c.metric.as_deref(), METRIC_MAX, "check_metric")?;
    let operator = one_of(c.operator.as_deref(), TRIGGER_OPERATORS, "check_operator")?;
    let level = bounded(c.threshold.as_deref(), THRESHOLD_MAX, "check_threshold")?;
    let unit = bounded(c.unit.as_deref(), UNIT_MAX, "check_unit")?;
    let persistence = one_of(
        c.persistence.as_deref(),
        TRIGGER_PERSISTENCE,
        "check_persistence",
    )?;
    let source = one_of(c.source.as_deref(), TRIGGER_SOURCES, "check_source")?;
    let mut o: Map<String, Value> = before
        .and_then(|b| b.as_object().cloned())
        .unwrap_or_default();
    if o.get("question").and_then(Value::as_str).map(str::trim) != Some(question.as_str()) {
        o.remove("questionFr");
    }
    if o.get("label").and_then(Value::as_str).map(str::trim) != label.as_deref() {
        o.remove("labelFr");
    }
    o.insert("bucket".into(), json!(c.bucket));
    o.insert("question".into(), json!(question));
    // A level that reads as a number is kept as one.
    let level = level.map(|l| {
        let plain = l.replace(',', ".");
        plain
            .parse::<f64>()
            .ok()
            .filter(|f| f.is_finite())
            .map_or_else(|| json!(l), crate::checkups::number_json)
    });
    for (k, v) in [
        ("label", label.map(Value::from)),
        ("driverId", driver.map(Value::from)),
        ("metric", metric.map(Value::from)),
        ("operator", operator.map(Value::from)),
        ("threshold", level),
        ("unit", unit.map(Value::from)),
        ("persistence", persistence.map(Value::from)),
        ("source", source.map(Value::from)),
    ] {
        match v {
            Some(v) => o.insert(k.into(), v),
            None => o.remove(k),
        };
    }
    // A new one is asked after each results report, as the web's are.
    o.entry("checkOn").or_insert_with(|| json!("earnings"));
    Ok(Value::Object(o))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn checkup() -> ServerCheckup {
        ServerCheckup {
            id: "t1".into(),
            asset_class: "equity".into(),
            symbol: "ASML".into(),
            thesis: "word ".repeat(70),
            thesis_fr: None,
            intent: "core".into(),
            checks: json!([
                { "id": "c1", "bucket": "break", "question": "Margin holds?", "driverId": "d1",
                  "metric": "Gross margin", "operator": "<", "threshold": 47, "source": "earnings_release" },
                { "id": "c2", "bucket": "drift", "question": "Orders grow?", "driverId": "d2",
                  "metric": "Bookings", "operator": "<", "threshold": "flat", "source": "earnings_release" },
                { "id": "c3", "bucket": "drift", "question": "Still the only supplier?", "driverId": "d1",
                  "metric": "Rivals shipping EUV", "operator": ">", "threshold": 0, "source": "news" },
            ]),
            status: "unscanned".into(),
            eval_detail: None,
            last_evaluated_at: None,
            reaffirmed_at: None,
            broken_since: None,
            next_review: Some(json!({ "kind": "earnings" })),
            archetype: Some("compounder".into()),
            drivers: json!([
                { "id": "d1", "text": "The only EUV supplier", "category": "durability" },
                { "id": "d2", "text": "Chip makers keep spending", "category": "growth" },
            ]),
            expected_drawdown: Some(json!({ "minPct": 20, "maxPct": 35 })),
            not_betting_on: None,
            break_rules: json!([]),
            drift_rules: json!([]),
        }
    }

    fn ids(x: &ServerCheckup) -> Vec<String> {
        let now = instant("2026-12-01T12:00:00Z").unwrap();
        lint(x, now).into_iter().map(|f| f.id).collect()
    }

    #[test]
    fn a_complete_check_up_is_ready() {
        assert_eq!(ids(&checkup()), Vec::<String>::new());
    }

    #[test]
    fn each_rule_names_what_is_missing() {
        let now = instant("2026-12-01T12:00:00Z").unwrap();
        let mut x = checkup();
        x.archetype = None;
        x.thesis = "Too short.".into();
        x.drivers = json!([{ "id": "d1", "text": "One", "category": "growth" }]);
        x.expected_drawdown = Some(json!({ "minPct": 40, "maxPct": 30 }));
        x.next_review = None;
        let f = lint(&x, now);
        let got: Vec<(&str, bool, Option<u32>)> = f
            .iter()
            .map(|f| (f.id.as_str(), f.error, f.count))
            .collect();
        // L4: the driver d2 the checks name is gone (1 orphan).
        assert_eq!(
            got,
            [
                ("L1", true, None),
                ("L2", false, Some(2)),
                ("L3", true, Some(1)),
                ("L4", true, Some(1)),
                ("L8", true, None),
                ("L18", false, None),
            ]
        );
        assert!(has_errors(&f));
    }

    #[test]
    fn triggers_need_their_measure_and_never_the_price() {
        let mut x = checkup();
        x.checks[0]["source"] = Value::Null;
        x.checks[1]["metric"] = json!("Share price");
        x.checks[2]["metric"] = json!("Price");
        x.break_rules = json!([{ "metric": "price" }]);
        assert_eq!(ids(&x), ["L5", "L6"]);
        // "The price of copper" is a business fact.
        x.checks[2]["metric"] = json!("The price of copper");
        x.checks[1]["metric"] = json!("Prix des puces");
        x.break_rules = json!([]);
        assert_eq!(ids(&x), ["L5"]);
    }

    #[test]
    fn deal_breakers_warnings_milestones_and_vague_words() {
        let mut x = checkup();
        x.checks[1]["bucket"] = json!("break");
        x.archetype = Some("milestone".into());
        x.checks[0]["metric"] = json!("Margin slows");
        x.checks[0]["threshold"] = json!("a lot");
        assert_eq!(ids(&x), ["L7", "L9", "L19"]);
        x.drivers[0]["checkpointDate"] = json!("2027-03-31");
        x.archetype = Some("cash_option".into());
        assert_eq!(ids(&x), ["L7", "L13", "L19"]);
        x.not_betting_on = Some("China".into());
        x.checks[0]["threshold"] = json!(5);
        assert_eq!(ids(&x), ["L7"]);
    }

    #[test]
    fn the_next_review_is_ahead() {
        let mut x = checkup();
        x.next_review = Some(json!({ "kind": "date" }));
        assert_eq!(ids(&x), ["L18"]);
        x.next_review = Some(json!({ "kind": "date", "date": "2026-11-30" }));
        assert_eq!(ids(&x), ["L18"]);
        x.next_review = Some(json!({ "kind": "earnings", "date": "2026-11-30" }));
        assert_eq!(ids(&x), ["L18"]);
        x.next_review = Some(json!({ "kind": "event", "date": "2027-01-15" }));
        assert_eq!(ids(&x), Vec::<String>::new());
    }

    #[test]
    fn written_parts_keep_what_they_carried() {
        let before =
            json!([{ "id": "d1", "text": "Old", "textFr": "Vieux", "category": "growth", "x": 1 }]);
        let next = drivers_json(
            &[
                DriverInput {
                    id: Some("d1".into()),
                    text: "Old".into(),
                    category: "quality".into(),
                    checkpoint_date: Some("2027-01-31".into()),
                },
                DriverInput {
                    id: None,
                    text: " New ".into(),
                    category: "external".into(),
                    checkpoint_date: None,
                },
            ],
            &before,
        )
        .unwrap();
        assert_eq!(next[0]["textFr"], "Vieux");
        assert_eq!(next[0]["x"], 1);
        assert_eq!(next[0]["category"], "quality");
        assert_eq!(next[1]["text"], "New");
        assert!(next[1]["id"].as_str().is_some_and(|s| s.len() == 36));
        let renamed = drivers_json(
            &[DriverInput {
                id: Some("d1".into()),
                text: "Renamed".into(),
                category: "growth".into(),
                checkpoint_date: None,
            }],
            &before,
        )
        .unwrap();
        assert!(renamed[0].get("textFr").is_none());
        assert!(matches!(
            drivers_json(&vec![renamed_input(); 5], &before),
            Err(CoreError::Rejected(c)) if c == "drivers_max"
        ));

        assert_eq!(drawdown_json(None, Some(" ")).unwrap(), Value::Null);
        assert_eq!(
            drawdown_json(Some("20"), Some("35%")).unwrap(),
            json!({ "minPct": 20, "maxPct": 35 })
        );
        for (lo, hi) in [("40", "30"), ("10", "120"), ("x", "2"), ("5", "")] {
            assert!(drawdown_json(Some(lo), Some(hi)).is_err(), "{lo}–{hi}");
        }

        let market = json!({ "kind": "earnings", "date": "2027-01-28", "dateFrom": "market", "estimate": true, "note": "Q4" });
        assert_eq!(
            review_json(Some("earnings"), Some("2027-01-28"), Some(&market)).unwrap(),
            market
        );
        assert_eq!(
            review_json(Some("earnings"), Some("2027-01-29"), Some(&market)).unwrap(),
            json!({ "kind": "earnings", "date": "2027-01-29", "note": "Q4", "dateFrom": "holder" })
        );
        assert_eq!(
            review_json(Some("event"), None, Some(&market)).unwrap(),
            json!({ "kind": "event" })
        );
        assert!(review_json(Some("soon"), None, None).is_err());
        assert!(review_json(Some("date"), Some("31/12/2026"), None).is_err());
    }

    fn renamed_input() -> DriverInput {
        DriverInput {
            id: None,
            text: "x".into(),
            category: "growth".into(),
            checkpoint_date: None,
        }
    }

    #[test]
    fn a_check_keeps_its_id_and_drops_what_was_cleared() {
        let before = json!({
            "id": "c1", "bucket": "break", "question": "Margin holds?", "questionFr": "Marge?",
            "addedAt": "2026-01-01T00:00:00Z", "label": "Margin", "unit": "%", "checkOn": "monthly",
        });
        let input = CheckInput {
            id: Some("c1".into()),
            bucket: "drift".into(),
            question: "Margin holds?".into(),
            label: None,
            driver_id: Some("d1".into()),
            metric: Some("Gross margin".into()),
            operator: Some("<".into()),
            threshold: Some("47,5".into()),
            unit: None,
            persistence: Some("2_consecutive_quarters".into()),
            source: Some("earnings_release".into()),
        };
        let c = check_json(&input, Some(&before), &["d1".into()]).unwrap();
        assert_eq!(
            c,
            json!({
                "id": "c1", "bucket": "drift", "question": "Margin holds?", "questionFr": "Marge?",
                "addedAt": "2026-01-01T00:00:00Z", "checkOn": "monthly", "driverId": "d1",
                "metric": "Gross margin", "operator": "<", "threshold": 47.5,
                "persistence": "2_consecutive_quarters", "source": "earnings_release",
            })
        );
        let new = check_json(
            &CheckInput {
                id: None,
                threshold: Some("flat".into()),
                ..input.clone()
            },
            None,
            &["d1".into()],
        )
        .unwrap();
        assert_eq!(new["checkOn"], "earnings");
        assert_eq!(new["threshold"], "flat");
        for (bad, code) in [
            (
                CheckInput {
                    driver_id: Some("d9".into()),
                    ..input.clone()
                },
                "check_driver",
            ),
            (
                CheckInput {
                    operator: Some("~".into()),
                    ..input.clone()
                },
                "check_operator",
            ),
            (
                CheckInput {
                    source: Some("rumour".into()),
                    ..input.clone()
                },
                "check_source",
            ),
            (
                CheckInput {
                    question: " ".into(),
                    ..input.clone()
                },
                "check_question",
            ),
        ] {
            assert!(
                matches!(check_json(&bad, None, &["d1".into()]), Err(CoreError::Rejected(c)) if c == code),
                "{code}"
            );
        }
    }
}

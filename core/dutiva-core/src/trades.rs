//! Trades as the device sees them (Invest; phase 3 of
//! `docs/archive/plans/invest-native.md`): every order from draft to done and how
//! it went through, the watchlist, recurring contributions, and "what if
//! prices moved?".
//!
//! Only the holder makes a trade, at their broker; the app records it.
//! Every settlement is the server's (AGENTS.md rule 3): recording a trade
//! (`execute-order`), a past one (`import-fill`), a dividend
//! (`record-dividend`) and a split (`record-split`) all go to `invest-bot`,
//! which moves the positions and the cash, and a sync then reads the book
//! again. So is the Charter's out-of-plan gate (D34): a trade the Charter
//! flags comes back asking for the holder's reason, then for the end of
//! the cooling-off; the device says what the server said and never decides
//! it.
//!
//! What the device works out is only what the web app's Trades page works
//! out from the rows (the Invest repo's `src/surfaces/trades/Trades.tsx`,
//! `src/data/freshness.ts`): which group each order sits in, a draft
//! older than seven days ending soon, where it came from, the average
//! price of its fills. "What if prices moved?" replays shocks on the
//! device's copy of the book (`replayStress`, `src/data/stressTest.ts`),
//! through the portfolio's own marking. The year's realized gains on sales
//! export as the web's CSV.
//!
//! Drafts, approvals and cancels still go straight to the server: they can
//! move a verdict-bearing order, so they stay online. The watchlist,
//! recurring contributions and saved scenarios are member-owned rows in the
//! generic row replication layer (`row_sync.rs`): they land in this store
//! and its outbox in one transaction, then sync pushes them with the same
//! client-generated id. Orders' verdicts remain the server's.

use std::collections::HashMap;

use rusqlite::{Connection, OptionalExtension, params};
use rust_decimal::{Decimal, RoundingStrategy};
use serde::Deserialize;
use serde_json::{Value, json};
use time::format_description::well_known::Rfc3339;
use time::macros::format_description;
use time::{Date, Duration, OffsetDateTime, UtcOffset};
use uuid::Uuid;

use crate::api::{load_session, now_rfc3339};
use crate::checkups::{checked_class, checked_symbol};
use crate::error::{CoreError, Result};
use crate::ledger::InvestCoreRef;
use crate::money::{parse_cash_amount, to_wire};
use crate::portfolio::Shocks;
use crate::row_sync::RejectedRowWrite;
use crate::store::Store;

/// Orders the device reads, newest first (the web reads as many).
pub(crate) const ORDERS_KEPT: u32 = 500;
/// Fills the device reads, newest first.
pub(crate) const FILLS_KEPT: u32 = 2000;
pub use dutiva_types::invest::{
    NewPastTrade, NewTrade, RecordTrade, RecurringInput, StressLeg, TradeBreak, TradeOutcome,
};

/// A draft older than this ends soon (`DRAFT_EXPIRY_DAYS`).
const DRAFT_EXPIRY_DAYS: i64 = 7;
/// The fewest words a reason for an out-of-plan trade takes
/// (`OVERRIDE_MIN_WORDS`); the server's answer says it too.
pub const REASON_MIN_WORDS: u32 = 20;
/// The longest scenario name.
const SCENARIO_NAME_MAX: usize = 80;
/// The most shocks one scenario holds.
const SHOCKS_MAX: usize = 20;
/// The largest quantity, price or ratio the device sends.
const MAX_NUMBER: i64 = 1_000_000_000_000;

const READ_AT: &str = "trades.read_at";

// ── what the server sends ─────────────────────────────────────────────

/// One order (`invest_orders`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerOrder {
    /// Server id.
    pub id: String,
    /// The account it is for.
    pub account_id: String,
    /// As on the server.
    pub asset_class: String,
    /// Ticker.
    pub symbol: String,
    /// `buy` or `sell`.
    pub side: String,
    /// Units, exact.
    pub quantity: String,
    /// `paper` (practice) or `live` (real).
    pub mode: String,
    /// `market` or `limit`.
    pub order_type: String,
    /// The limit, for a limit order.
    pub limit_price: Option<String>,
    /// `draft`, `queued`, `executed`, `cancelled`, `failed` or `expired`.
    pub status: String,
    /// The alert that drafted it.
    pub signal_id: Option<String>,
    /// The alert rule that drafted it.
    pub strategy_id: Option<String>,
    /// The price asked.
    pub requested_price: Option<String>,
    /// The price it went through at.
    pub executed_price: Option<String>,
    /// When it went through.
    pub executed_at: Option<String>,
    /// `import`, `rebalance → N%`, or the holder's own words.
    pub note: Option<String>,
    /// The step that failed (`step:code`), on a failed order.
    pub error: Option<String>,
    /// The end of its cooling-off, once an out-of-plan wait started.
    pub cooling_until: Option<String>,
    /// The holder's reason for going outside the plan.
    pub override_reason: Option<String>,
    /// When it was drafted.
    pub created_at: String,
}

/// How an order went through (`invest_order_fills`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerFill {
    /// Server id.
    pub id: String,
    /// Its order; none once the order was deleted.
    pub order_id: Option<String>,
    /// The account.
    pub account_id: Option<String>,
    /// As on the server.
    pub asset_class: Option<String>,
    /// Ticker.
    pub symbol: Option<String>,
    /// `buy` or `sell`.
    pub side: Option<String>,
    /// Units.
    pub quantity: String,
    /// The price per unit.
    pub price: String,
    /// The execution-time quote currency for `price` and `avg_cost_at_fill`;
    /// none only on rows written before the server preserved it.
    pub currency: Option<String>,
    /// What each unit had cost before this fill (a sale's gain counts
    /// against it).
    pub avg_cost_at_fill: Option<String>,
    /// When it went through.
    pub filled_at: String,
}

/// One watched instrument (`invest_watchlist`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerWatch {
    /// Server id.
    pub id: String,
    /// As on the server.
    pub asset_class: String,
    /// Ticker.
    pub symbol: String,
    /// When it was added.
    pub created_at: String,
}

/// One recurring contribution (`invest_recurring_contributions`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerRecurring {
    /// Server id.
    pub id: String,
    /// The account it pays into.
    pub account_id: String,
    /// In the account's currency.
    pub amount: String,
    /// `weekly` or `monthly`.
    pub cadence: String,
    /// The next day it is recorded, `YYYY-MM-DD`.
    pub next_run_on: String,
    /// Paused when false.
    pub enabled: bool,
}

/// One saved "what if" (`invest_stress_scenarios`).
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ServerScenario {
    /// Server id.
    pub id: String,
    /// The holder's name for it.
    pub name: String,
    /// `[{ match, pct, kind? }]`, as the web writes them.
    pub shocks: Value,
}

/// Everything one read brings.
#[derive(Debug, Clone, PartialEq, Default, Deserialize)]
pub struct ServerTrades {
    /// Newest first.
    pub orders: Vec<ServerOrder>,
    /// Newest first.
    pub fills: Vec<ServerFill>,
    /// Oldest first.
    pub watchlist: Vec<ServerWatch>,
    /// Oldest first.
    pub recurring: Vec<ServerRecurring>,
    /// Oldest first.
    pub scenarios: Vec<ServerScenario>,
}

// ── what the screens get ──────────────────────────────────────────────

/// How one order went through.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FillView {
    /// Units.
    pub quantity: String,
    /// The price per unit.
    pub price: String,
    /// RFC 3339.
    pub filled_at: String,
}

/// One order, as the Trades screen shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OrderView {
    /// Server id.
    pub id: String,
    /// The account.
    pub account_id: String,
    /// Its name; empty when the device has not read it.
    pub account_name: String,
    /// Ticker.
    pub symbol: String,
    /// The company or fund's name; the ticker when the feed has none.
    pub name: String,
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
    /// The limit, for a limit order.
    pub limit_price: Option<String>,
    /// The price asked.
    pub requested_price: Option<String>,
    /// The price it went through at.
    pub executed_price: Option<String>,
    /// When it went through.
    pub executed_at: Option<String>,
    /// As on the server.
    pub status: String,
    /// `waiting` (a draft, for the holder's OK), `approved` (queued),
    /// `done` or `closed` (cancelled, failed or expired).
    pub stage: String,
    /// When it was drafted.
    pub created_at: String,
    /// A draft older than seven days: it ends soon.
    pub ends_soon: bool,
    /// The quote's currency, from the price feed; none when unknown
    /// (never guessed).
    pub currency: Option<String>,
    /// `alert`, `import`, `rebalance`, `note` or `you`.
    pub origin: String,
    /// The alert rule's name, for `alert`, when the device has it.
    pub strategy_name: Option<String>,
    /// The share it moves back toward, for `rebalance`.
    pub rebalance_pct: Option<String>,
    /// The holder's own words, for `note`.
    pub note: Option<String>,
    /// The end of its cooling-off, once an out-of-plan wait started.
    pub cooling_until: Option<String>,
    /// Still cooling off as of now: it can't be recorded yet.
    pub cooling: bool,
    /// The holder's reason for going outside the plan.
    pub reason: Option<String>,
    /// The failed step, on a failed order.
    pub error: Option<String>,
    /// How it went through, oldest first.
    pub fills: Vec<FillView>,
    /// The average price over its fills.
    pub average_price: Option<String>,
}

/// One watched instrument.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WatchView {
    /// Server id.
    pub id: String,
    /// Ticker.
    pub symbol: String,
    /// The company or fund's name; the ticker when the feed has none.
    pub name: String,
    /// As on the server.
    pub asset_class: String,
    /// The last price the device read.
    pub price: Option<String>,
    /// That price's currency.
    pub currency: Option<String>,
    /// Held in an active account too.
    pub held: bool,
}

/// One recurring contribution.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RecurringView {
    /// Server id.
    pub id: String,
    /// The account.
    pub account_id: String,
    /// Its name.
    pub account_name: String,
    /// Two decimals.
    pub amount: String,
    /// The account's currency.
    pub currency: String,
    /// `weekly` or `monthly`.
    pub cadence: String,
    /// `YYYY-MM-DD`.
    pub next_run_on: String,
    /// Paused when false.
    pub enabled: bool,
}

/// One shock: `symbol` (a ticker, or `ALL` for every holding) moves by
/// `pct` percent; with `fx`, the base currency moves instead.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Shock {
    /// A ticker, or `ALL`.
    pub symbol: String,
    /// Percent points, signed (`-20`).
    pub pct: String,
    /// A base-currency move rather than a price move.
    pub fx: bool,
}

/// One saved "what if".
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ScenarioView {
    /// Server id.
    pub id: String,
    /// The holder's name for it.
    pub name: String,
    /// Its shocks.
    pub shocks: Vec<Shock>,
}

/// Everything the Trades screen shows.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TradesView {
    /// Drafts waiting for the holder's OK, newest first.
    pub waiting: Vec<OrderView>,
    /// Approved, not done yet.
    pub approved: Vec<OrderView>,
    /// Done.
    pub done: Vec<OrderView>,
    /// Cancelled, failed or expired.
    pub closed: Vec<OrderView>,
    /// Drafts that end soon.
    pub ending_soon: u32,
    /// Oldest first.
    pub watchlist: Vec<WatchView>,
    /// Oldest first.
    pub recurring: Vec<RecurringView>,
    /// Oldest first.
    pub scenarios: Vec<ScenarioView>,
    /// When this device last read the trades; none before the first
    /// sync.
    pub read_at: Option<String>,
}

/// The book under a "what if".
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StressView {
    /// Every amount below is in this currency.
    pub base_currency: String,
    /// The whole book now, cash included; none when any part has no rate.
    pub before: Option<String>,
    /// The whole book under the shocks.
    pub after: Option<String>,
    /// After less before, signed.
    pub change: Option<String>,
    /// That change against the book now, percent, one decimal, signed.
    pub change_pct: Option<String>,
    /// Each holding, in the portfolio's order.
    pub legs: Vec<StressLeg>,
}

// ── rules ─────────────────────────────────────────────────────────────

/// Words in a reason, as the server counts them (`wordCount`).
#[must_use]
pub fn reason_words(text: &str) -> u32 {
    u32::try_from(text.split_whitespace().count()).unwrap_or(u32::MAX)
}

fn instant(s: &str) -> Option<OffsetDateTime> {
    OffsetDateTime::parse(s.trim(), &Rfc3339).ok().or_else(|| {
        // PostgREST writes `2026-11-20T10:00:00+00:00` and sometimes a
        // fraction; both parse as RFC 3339. A bare date is midnight UTC.
        day(s).map(|d| d.midnight().assume_utc())
    })
}

fn day(s: &str) -> Option<Date> {
    Date::parse(s.trim(), format_description!("[year]-[month]-[day]")).ok()
}

fn iso(t: OffsetDateTime) -> String {
    t.format(&Rfc3339).unwrap_or_default()
}

fn dec(s: &str) -> Option<Decimal> {
    crate::money::parse_decimal_exact(s.trim())
}

/// A number the holder typed: positive, through the shared strict
/// member-decimal conversion. Ambiguous grouping is never guessed.
fn typed_number(input: &str) -> Option<Decimal> {
    let s = crate::money::normalize_member_number(input, true)?;
    let v = crate::money::parse_decimal_exact(&s)?;
    (v > Decimal::ZERO && v <= Decimal::from(MAX_NUMBER)).then(|| v.normalize())
}

fn checked_number(input: &str, code: &str) -> Result<String> {
    typed_number(input)
        .map(|v| v.to_string())
        .ok_or_else(|| CoreError::Rejected(code.into()))
}

fn checked_side(side: &str) -> Result<&str> {
    match side {
        "buy" | "sell" => Ok(side),
        _ => Err(CoreError::Rejected("invalid_side".into())),
    }
}

fn money(v: Decimal) -> String {
    to_wire(v.round_dp_with_strategy(2, RoundingStrategy::MidpointAwayFromZero))
}

fn signed_pct(v: Decimal) -> String {
    let mut r = v.round_dp_with_strategy(1, RoundingStrategy::MidpointAwayFromZero);
    r.rescale(1);
    r.to_string()
}

/// Where an order came from (`tradeOrigin`, `TradeDrawer.tsx`).
fn origin(o: &ServerOrder) -> (&'static str, Option<String>, Option<String>) {
    if o.strategy_id.is_some() || o.signal_id.is_some() {
        return ("alert", None, None);
    }
    let note = o.note.as_deref().map_or_default(str::trim);
    if note == "import" {
        return ("import", None, None);
    }
    if let Some(pct) = note
        .strip_prefix("rebalance → ")
        .and_then(|r| r.strip_suffix('%'))
        .filter(|p| dec(p).is_some())
    {
        return ("rebalance", Some(pct.to_string()), None);
    }
    if note.is_empty() {
        ("you", None, None)
    } else {
        ("note", None, Some(note.to_string()))
    }
}

fn stage(status: &str) -> &'static str {
    match status {
        "draft" => "waiting",
        "queued" => "approved",
        "executed" => "done",
        _ => "closed",
    }
}

fn shocks_of(v: &Value) -> Vec<Shock> {
    v.as_array().map_or_default(|a| {
        a.iter()
            .filter_map(|s| {
                let symbol = s.get("match")?.as_str()?.to_string();
                let pct = s.get("pct")?;
                let pct = pct
                    .as_str()
                    .and_then(dec)
                    .or_else(|| crate::money::parse_decimal_exact(&pct.to_string()))?;
                let fx = s.get("kind").and_then(Value::as_str) == Some("fx");
                Some(Shock {
                    symbol,
                    pct: pct.normalize().to_string(),
                    fx,
                })
            })
            .collect()
    })
}

fn checked_shocks(shocks: &[Shock]) -> Result<Shocks> {
    if shocks.is_empty() || shocks.len() > SHOCKS_MAX {
        return Err(CoreError::Rejected("invalid_shock".into()));
    }
    let mut out = Vec::with_capacity(shocks.len());
    for s in shocks {
        let symbol = if s.symbol.trim().eq_ignore_ascii_case("ALL") {
            "ALL".to_string()
        } else {
            checked_symbol(&s.symbol).map_err(|_| CoreError::Rejected("invalid_shock".into()))?
        };
        let raw = s.pct.trim().trim_end_matches('%').trim();
        let pct = crate::money::parse_member_decimal(raw)
            .filter(|p| p.abs() <= Decimal::from(1000))
            .ok_or_else(|| CoreError::Rejected("invalid_shock".into()))?;
        out.push((symbol, pct, s.fx));
    }
    Ok(Shocks(out))
}

fn break_of(v: &Value) -> TradeBreak {
    let text = |k: &str| {
        v.get(k).and_then(|x| {
            x.as_str()
                .map(str::to_owned)
                .or_else(|| x.as_f64().map(|f| f.to_string()))
        })
    };
    let num = |k: &str| {
        v.get(k)
            .and_then(Value::as_f64)
            .filter(|f| *f >= 0.0)
            .and_then(|f| {
                #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
                let n = f.round() as u64;
                u32::try_from(n).ok()
            })
    };
    let pct = |k: &str| {
        v.get(k)
            .and_then(|x| crate::money::parse_decimal_exact(&x.to_string()))
            .map(signed_pct)
    };
    TradeBreak {
        key: text("key").unwrap_or_default(),
        symbol: v.get("symbol").and_then(Value::as_str).map(str::to_owned),
        after_pct: pct("afterPct"),
        limit_pct: pct("limitPct"),
        drawdown_pct: pct("drawdownPct"),
        used: num("used"),
        limit: num("limit"),
        days: num("days"),
        rose_pct: pct("rosePct"),
        hours: num("hours"),
        from: v.get("from").and_then(Value::as_str).map(str::to_owned),
        to: v.get("to").and_then(Value::as_str).map(str::to_owned),
    }
}

fn strings(v: Option<&Value>) -> Vec<String> {
    v.and_then(Value::as_array).map_or_default(|a| {
        a.iter()
            .filter_map(Value::as_str)
            .map(str::to_owned)
            .collect()
    })
}

/// The Charter's refusal (`charter_*`, 409) as an outcome; none for any
/// other answer.
fn charter_outcome(body: &Value) -> Option<TradeOutcome> {
    let code = body.get("error").and_then(Value::as_str)?;
    let kind = match code {
        "charter_out_of_plan" => "needs_reason",
        "charter_reason_short" => "reason_short",
        "charter_cooling" => "waiting",
        c if c.starts_with("charter_guardrail_") => "guardrail",
        _ => return None,
    };
    let list = |k: &str| {
        body.get(k)
            .and_then(Value::as_array)
            .map_or_default(|a| a.iter().map(break_of).collect())
    };
    Some(TradeOutcome {
        kind: kind.into(),
        cooling_until: body
            .get("coolingUntil")
            .and_then(Value::as_str)
            .map(str::to_owned),
        min_words: body
            .get("minWords")
            .and_then(Value::as_u64)
            .and_then(|n| u32::try_from(n).ok())
            .unwrap_or(REASON_MIN_WORDS),
        words: strings(body.get("words")),
        breaks: list("breaks"),
        glass: list("glass"),
        needs: strings(body.get("needs")),
    })
}

/// The server's refusal code for a 4xx answer.
fn refusal(body: &Value) -> CoreError {
    CoreError::Rejected(
        body.get("error")
            .and_then(Value::as_str)
            .unwrap_or("unknown")
            .to_owned(),
    )
}

/// One timestamp in the export RPC's contracted UTC RFC 3339 shape. The
/// shared loose `instant` helper also accepts bare dates for other server
/// rows; a financial export must not silently turn that malformed shape into
/// midnight UTC.
fn export_instant(s: &str) -> Option<OffsetDateTime> {
    let parsed = OffsetDateTime::parse(s, &Rfc3339).ok()?;
    (parsed.offset() == UtcOffset::UTC).then_some(parsed)
}

/// The year's realized gains on sales as the web's CSV
/// (`PortfolioTools.tsx`, `exportCsv`): sells only, each against what a
/// unit had cost before it, in the holder's IANA calendar year.
/// The export's calendar zone: empty chooses the device's zone; anything
/// else must name a valid IANA zone. The choice is explicit at export time —
/// it is never stored, so it is never member data the vault must hold.
fn export_zone(zone: &str) -> Result<jiff::tz::TimeZone> {
    let name = zone.trim();
    if name.is_empty() {
        return crate::member_zone::system_zone().ok_or(CoreError::InvalidMessage);
    }
    jiff::tz::TimeZone::get(name).map_err(|_| CoreError::InvalidMessage)
}

fn realized_csv(fills: &[ServerFill], year: i32, zone: &jiff::tz::TimeZone) -> Result<String> {
    let mut rows = vec![
        "order_id,quantity,price,avg_cost_at_fill,realized_pnl,filled_at,currency".to_string(),
    ];
    let mut sells: Vec<&ServerFill> = fills
        .iter()
        .filter(|f| f.side.as_deref() == Some("sell") && f.avg_cost_at_fill.is_some())
        .collect();
    sells.sort_by(|a, b| a.filled_at.cmp(&b.filled_at).then_with(|| a.id.cmp(&b.id)));
    for f in sells {
        let filled = export_instant(&f.filled_at)
            .ok_or_else(|| CoreError::Server("bad_realized_fill".into()))?;
        if crate::member_zone::year_at_unix_nanos(filled.unix_timestamp_nanos(), zone) != Some(year)
        {
            continue;
        }
        let avg_text = f.avg_cost_at_fill.as_deref().unwrap_or_default();
        let currency = f
            .currency
            .as_deref()
            .map(str::trim)
            .filter(|c| !c.is_empty())
            .ok_or_else(|| CoreError::Server("bad_realized_fill".into()))?;
        let quantity =
            dec(&f.quantity).ok_or_else(|| CoreError::Server("bad_realized_fill".into()))?;
        let price = dec(&f.price).ok_or_else(|| CoreError::Server("bad_realized_fill".into()))?;
        let avg = dec(avg_text).ok_or_else(|| CoreError::Server("bad_realized_fill".into()))?;
        if quantity <= Decimal::ZERO || price < Decimal::ZERO || avg < Decimal::ZERO {
            return Err(CoreError::Server("bad_realized_fill".into()));
        }
        let pnl = price
            .checked_sub(avg)
            .and_then(|difference| difference.checked_mul(quantity))
            .map(money)
            .ok_or_else(|| CoreError::Server("bad_realized_fill".into()))?;
        rows.push(
            [
                f.order_id.as_deref().unwrap_or_default(),
                f.quantity.trim(),
                f.price.trim(),
                avg_text.trim(),
                &pnl,
                &f.filled_at,
                currency,
            ]
            .map(csv_field)
            .join(","),
        );
    }
    let mut csv = rows.join("\r\n");
    csv.push_str("\r\n");
    Ok(csv)
}

fn csv_field(value: &str) -> String {
    if value.contains([',', '"', '\r', '\n']) {
        format!("\"{}\"", value.replace('"', "\"\""))
    } else {
        value.to_owned()
    }
}

// ── the device's copy ─────────────────────────────────────────────────

fn put_order(conn: &Connection, o: &ServerOrder) -> Result<()> {
    conn.execute(
        "INSERT OR REPLACE INTO orders (id, account_id, asset_class, symbol, side, quantity, mode,
           order_type, limit_price, status, signal_id, strategy_id, requested_price,
           executed_price, executed_at, note, error, cooling_until, override_reason, created_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17,
           ?18, ?19, ?20)",
        params![
            o.id,
            o.account_id,
            o.asset_class,
            o.symbol,
            o.side,
            o.quantity,
            o.mode,
            o.order_type,
            o.limit_price,
            o.status,
            o.signal_id,
            o.strategy_id,
            o.requested_price,
            o.executed_price,
            o.executed_at,
            o.note,
            o.error,
            o.cooling_until,
            o.override_reason,
            o.created_at
        ],
    )?;
    Ok(())
}

fn put_watch(conn: &Connection, w: &ServerWatch) -> Result<()> {
    conn.execute(
        "INSERT OR REPLACE INTO watchlist (id, asset_class, symbol, created_at)
         VALUES (?1, ?2, ?3, ?4)",
        params![w.id, w.asset_class, w.symbol, w.created_at],
    )?;
    Ok(())
}

fn put_recurring(conn: &Connection, r: &ServerRecurring, seq: i64) -> Result<()> {
    conn.execute(
        "INSERT INTO recurring (id, account_id, amount, cadence, next_run_on, enabled, seq)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
         ON CONFLICT (id) DO UPDATE SET account_id = excluded.account_id,
           amount = excluded.amount, cadence = excluded.cadence,
           next_run_on = excluded.next_run_on, enabled = excluded.enabled",
        params![
            r.id,
            r.account_id,
            r.amount,
            r.cadence,
            r.next_run_on,
            r.enabled,
            seq
        ],
    )?;
    Ok(())
}

fn put_scenario(conn: &Connection, s: &ServerScenario, seq: i64) -> Result<()> {
    conn.execute(
        "INSERT INTO scenarios (id, name, shocks, seq) VALUES (?1, ?2, ?3, ?4)
         ON CONFLICT (id) DO UPDATE SET name = excluded.name, shocks = excluded.shocks",
        params![s.id, s.name, s.shocks.to_string(), seq],
    )?;
    Ok(())
}

fn next_seq(conn: &Connection, table: &str) -> Result<i64> {
    Ok(conn.query_row(
        &format!("SELECT COALESCE(MAX(seq), -1) + 1 FROM {table}"),
        [],
        |r| r.get(0),
    )?)
}

/// What the views look things up in.
struct Lookups {
    accounts: HashMap<String, (String, String, bool)>,
    names: HashMap<String, String>,
    prices: HashMap<String, (String, Option<String>)>,
    held: Vec<String>,
    rules: HashMap<String, String>,
}

impl Store {
    /// Replaces the device's copy of the trades with what the server sent,
    /// in one step. A number that doesn't parse keeps the last copy.
    pub(crate) fn replace_trades(&mut self, s: &ServerTrades) -> Result<()> {
        let numbers = s
            .orders
            .iter()
            .flat_map(|o| {
                [
                    Some(&o.quantity),
                    o.limit_price.as_ref(),
                    o.requested_price.as_ref(),
                    o.executed_price.as_ref(),
                ]
            })
            .chain(s.fills.iter().flat_map(|f| {
                [
                    Some(&f.quantity),
                    Some(&f.price),
                    f.avg_cost_at_fill.as_ref(),
                ]
            }))
            .chain(s.recurring.iter().map(|r| Some(&r.amount)))
            .flatten();
        for n in numbers {
            crate::money::parse_server_decimal(n)?;
        }
        let tx = self.conn.transaction()?;
        tx.execute_batch(
            "DELETE FROM orders; DELETE FROM order_fills; DELETE FROM watchlist;
             DELETE FROM recurring; DELETE FROM scenarios;",
        )?;
        for o in &s.orders {
            put_order(&tx, o)?;
        }
        {
            let mut ins = tx.prepare(
                "INSERT OR REPLACE INTO order_fills (id, order_id, account_id, asset_class, symbol,
                   side, quantity, price, currency, avg_cost_at_fill, filled_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
            )?;
            for f in s.fills.iter().take(FILLS_KEPT as usize) {
                ins.execute(params![
                    f.id,
                    f.order_id,
                    f.account_id,
                    f.asset_class,
                    f.symbol,
                    f.side,
                    f.quantity,
                    f.price,
                    f.currency,
                    f.avg_cost_at_fill,
                    f.filled_at
                ])?;
            }
        }
        for w in &s.watchlist {
            put_watch(&tx, w)?;
        }
        for (i, r) in s.recurring.iter().enumerate() {
            put_recurring(&tx, r, i64::try_from(i).unwrap_or(i64::MAX))?;
        }
        for (i, x) in s.scenarios.iter().enumerate() {
            put_scenario(&tx, x, i64::try_from(i).unwrap_or(i64::MAX))?;
        }
        tx.execute(
            "INSERT INTO meta (key, value) VALUES (?1, ?2)
             ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![READ_AT, iso(OffsetDateTime::now_utc())],
        )?;
        tx.commit()?;
        Ok(())
    }

    fn lookups(&self) -> Result<Lookups> {
        let mut accounts = HashMap::new();
        let mut stmt = self
            .conn
            .prepare("SELECT id, name, base_currency, status FROM accounts")?;
        for row in stmt.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, String>(3)? == "active",
            ))
        })? {
            let (id, name, ccy, active) = row?;
            accounts.insert(id, (name, ccy, active));
        }
        // The holder's own mark wins over the feed's, as in the portfolio.
        let mut names = HashMap::new();
        let mut prices = HashMap::new();
        let mut stmt = self.conn.prepare(
            "SELECT asset_class, symbol, price, currency, quote_name FROM price_marks
             ORDER BY (source = 'manual'), rowid",
        )?;
        for row in stmt.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, Option<String>>(3)?,
                r.get::<_, Option<String>>(4)?,
            ))
        })? {
            let (class, symbol, price, ccy, name) = row?;
            let key = format!("{class}:{}", symbol.to_uppercase());
            if let Some(n) = name.filter(|n| !n.trim().is_empty()) {
                names.insert(symbol.to_uppercase(), n);
            }
            prices.insert(key, (price, ccy.filter(|c| !c.is_empty())));
        }
        let held = self
            .conn
            .prepare(
                "SELECT p.asset_class || ':' || UPPER(p.symbol) FROM positions p
                 JOIN accounts a ON a.id = p.account_id WHERE a.status = 'active'",
            )?
            .query_map([], |r| r.get(0))?
            .collect::<std::result::Result<Vec<String>, _>>()?;
        let rules = self
            .conn
            .prepare("SELECT id, name FROM alert_rules")?
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?
            .collect::<std::result::Result<HashMap<String, String>, _>>()?;
        Ok(Lookups {
            accounts,
            names,
            prices,
            held,
            rules,
        })
    }

    pub(crate) fn stored_order(&self, id: &str) -> Result<Option<ServerOrder>> {
        Ok(self.orders_where("WHERE id = ?1", params![id])?.pop())
    }

    fn orders_where(&self, filter: &str, args: impl rusqlite::Params) -> Result<Vec<ServerOrder>> {
        let mut stmt = self.conn.prepare(&format!(
            "SELECT id, account_id, asset_class, symbol, side, quantity, mode, order_type,
               limit_price, status, signal_id, strategy_id, requested_price, executed_price,
               executed_at, note, error, cooling_until, override_reason, created_at
             FROM orders {filter} ORDER BY created_at DESC, id"
        ))?;
        let rows = stmt
            .query_map(args, |r| {
                Ok(ServerOrder {
                    id: r.get(0)?,
                    account_id: r.get(1)?,
                    asset_class: r.get(2)?,
                    symbol: r.get(3)?,
                    side: r.get(4)?,
                    quantity: r.get(5)?,
                    mode: r.get(6)?,
                    order_type: r.get(7)?,
                    limit_price: r.get(8)?,
                    status: r.get(9)?,
                    signal_id: r.get(10)?,
                    strategy_id: r.get(11)?,
                    requested_price: r.get(12)?,
                    executed_price: r.get(13)?,
                    executed_at: r.get(14)?,
                    note: r.get(15)?,
                    error: r.get(16)?,
                    cooling_until: r.get(17)?,
                    override_reason: r.get(18)?,
                    created_at: r.get(19)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    fn fills(&self) -> Result<Vec<ServerFill>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, order_id, account_id, asset_class, symbol, side, quantity, price,
               currency, avg_cost_at_fill, filled_at FROM order_fills ORDER BY filled_at, id",
        )?;
        let rows = stmt
            .query_map([], |r| {
                Ok(ServerFill {
                    id: r.get(0)?,
                    order_id: r.get(1)?,
                    account_id: r.get(2)?,
                    asset_class: r.get(3)?,
                    symbol: r.get(4)?,
                    side: r.get(5)?,
                    quantity: r.get(6)?,
                    price: r.get(7)?,
                    currency: r.get(8)?,
                    avg_cost_at_fill: r.get(9)?,
                    filled_at: r.get(10)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    #[allow(clippy::too_many_lines)]
    pub(crate) fn trades_view(&self, now: OffsetDateTime) -> Result<TradesView> {
        let l = self.lookups()?;
        let fills = self.fills()?;
        let mut by_order: HashMap<&str, Vec<&ServerFill>> = HashMap::new();
        for f in &fills {
            if let Some(o) = f.order_id.as_deref() {
                by_order.entry(o).or_default().push(f);
            }
        }
        let name_of = |symbol: &str| {
            l.names
                .get(&symbol.to_uppercase())
                .cloned()
                .unwrap_or_else(|| symbol.to_string())
        };
        let mut view = TradesView {
            waiting: Vec::new(),
            approved: Vec::new(),
            done: Vec::new(),
            closed: Vec::new(),
            ending_soon: 0,
            watchlist: Vec::new(),
            recurring: Vec::new(),
            scenarios: Vec::new(),
            read_at: self.meta_get(READ_AT)?,
        };
        for o in self.orders_where("", [])? {
            let own = by_order.get(o.id.as_str()).cloned().unwrap_or_default();
            let mut qty = Decimal::ZERO;
            let mut cost = Decimal::ZERO;
            let mut ok = !own.is_empty();
            for f in &own {
                match (dec(&f.quantity), dec(&f.price)) {
                    (Some(q), Some(p)) => {
                        qty += q;
                        cost += q * p;
                    }
                    _ => ok = false,
                }
            }
            let average_price = (ok && qty > Decimal::ZERO)
                .then(|| cost.checked_div(qty))
                .flatten()
                .map(|v| v.round_dp(6).normalize().to_string());
            let ends_soon = o.status == "draft"
                && instant(&o.created_at)
                    .is_some_and(|t| now - t > Duration::days(DRAFT_EXPIRY_DAYS));
            let cooling = o
                .cooling_until
                .as_deref()
                .and_then(instant)
                .is_some_and(|t| t > now)
                && matches!(o.status.as_str(), "draft" | "queued");
            let (from, rebalance_pct, note) = origin(&o);
            let currency = l
                .prices
                .get(&format!("{}:{}", o.asset_class, o.symbol.to_uppercase()))
                .and_then(|(_, c)| c.clone());
            let stage = stage(&o.status);
            let v = OrderView {
                account_name: l
                    .accounts
                    .get(&o.account_id)
                    .map_or_default(|a| a.0.clone()),
                name: name_of(&o.symbol),
                stage: stage.into(),
                ends_soon,
                currency,
                origin: from.into(),
                strategy_name: o.strategy_id.as_ref().and_then(|s| l.rules.get(s).cloned()),
                rebalance_pct,
                note,
                cooling,
                reason: o.override_reason.clone(),
                fills: own
                    .iter()
                    .map(|f| FillView {
                        quantity: f.quantity.trim().to_string(),
                        price: f.price.trim().to_string(),
                        filled_at: f.filled_at.clone(),
                    })
                    .collect(),
                average_price,
                id: o.id,
                account_id: o.account_id,
                symbol: o.symbol,
                asset_class: o.asset_class,
                side: o.side,
                quantity: o.quantity.trim().to_string(),
                mode: o.mode,
                order_type: o.order_type,
                limit_price: o.limit_price,
                requested_price: o.requested_price,
                executed_price: o.executed_price,
                executed_at: o.executed_at,
                status: o.status,
                created_at: o.created_at,
                cooling_until: o.cooling_until,
                error: o.error,
            };
            if v.ends_soon {
                view.ending_soon += 1;
            }
            match stage {
                "waiting" => view.waiting.push(v),
                "approved" => view.approved.push(v),
                "done" => view.done.push(v),
                _ => view.closed.push(v),
            }
        }
        let mut stmt = self
            .conn
            .prepare("SELECT id, asset_class, symbol FROM watchlist ORDER BY created_at, id")?;
        for row in stmt.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
            ))
        })? {
            let (id, class, symbol) = row?;
            let key = format!("{class}:{}", symbol.to_uppercase());
            let price = l.prices.get(&key);
            view.watchlist.push(WatchView {
                id,
                name: name_of(&symbol),
                held: l.held.contains(&key),
                price: price.map(|p| p.0.clone()),
                currency: price.and_then(|p| p.1.clone()),
                symbol,
                asset_class: class,
            });
        }
        let mut stmt = self.conn.prepare(
            "SELECT id, account_id, amount, cadence, next_run_on, enabled FROM recurring
             ORDER BY seq",
        )?;
        for row in stmt.query_map([], |r| {
            Ok(ServerRecurring {
                id: r.get(0)?,
                account_id: r.get(1)?,
                amount: r.get(2)?,
                cadence: r.get(3)?,
                next_run_on: r.get(4)?,
                enabled: r.get(5)?,
            })
        })? {
            let r = row?;
            let account = l.accounts.get(&r.account_id);
            view.recurring.push(RecurringView {
                account_name: account.map_or_default(|a| a.0.clone()),
                currency: account.map_or_default(|a| a.1.clone()),
                amount: dec(&r.amount).map(money).unwrap_or(r.amount),
                id: r.id,
                account_id: r.account_id,
                cadence: r.cadence,
                next_run_on: r.next_run_on,
                enabled: r.enabled,
            });
        }
        let mut stmt = self
            .conn
            .prepare("SELECT id, name, shocks FROM scenarios ORDER BY seq")?;
        for row in stmt.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
            ))
        })? {
            let (id, name, shocks) = row?;
            view.scenarios.push(ScenarioView {
                id,
                name,
                shocks: shocks_of(&serde_json::from_str(&shocks).unwrap_or(Value::Null)),
            });
        }
        Ok(view)
    }

    /// The book under `shocks` beside the book as it is.
    pub(crate) fn stress_view(&self, shocks: &Shocks) -> Result<StressView> {
        let before = self.portfolio_under(&Shocks::default())?;
        let after = self.portfolio_under(shocks)?;
        let total = |v: &Option<String>| v.as_deref().and_then(dec);
        let (b, a) = (total(&before.total), total(&after.total));
        let change = b.zip(a).map(|(b, a)| a - b);
        let change_pct = b
            .zip(change)
            .filter(|(b, _)| *b > Decimal::ZERO)
            .and_then(|(b, c)| c.checked_div(b))
            .map(|r| signed_pct(r * Decimal::ONE_HUNDRED));
        let legs = before
            .holdings
            .iter()
            .map(|h| {
                let shocked = after.holdings.iter().find(|x| x.id == h.id);
                let hb = h.value.as_deref().and_then(dec);
                let ha = shocked.and_then(|x| x.value.as_deref()).and_then(dec);
                StressLeg {
                    symbol: h.symbol.clone(),
                    name: h.name.clone(),
                    before: hb.map(money),
                    after: ha.map(money),
                    change: hb.zip(ha).map(|(b, a)| money(a - b)),
                }
            })
            .collect();
        Ok(StressView {
            base_currency: before.base_currency,
            before: b.map(money),
            after: a.map(money),
            change: change.map(money),
            change_pct,
            legs,
        })
    }

    fn account_active(&self, id: &str) -> Result<bool> {
        Ok(self
            .conn
            .query_row(
                "SELECT status FROM accounts WHERE id = ?1",
                params![id],
                |r| r.get::<_, String>(0),
            )
            .optional()?
            .is_some_and(|s| s == "active"))
    }

    fn holds(&self, account_id: &str, symbol: &str) -> Result<bool> {
        Ok(self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM positions WHERE account_id = ?1
               AND UPPER(symbol) = UPPER(?2))",
            params![account_id, symbol],
            |r| r.get(0),
        )?)
    }

    fn watching(&self, class: &str, symbol: &str) -> Result<bool> {
        Ok(self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM watchlist WHERE asset_class = ?1
               AND UPPER(symbol) = UPPER(?2))",
            params![class, symbol],
            |r| r.get(0),
        )?)
    }

    fn set_order_row_status(&self, id: &str, status: &str) -> Result<()> {
        self.conn.execute(
            "UPDATE orders SET status = ?2 WHERE id = ?1",
            params![id, status],
        )?;
        Ok(())
    }

    fn cooling_started(&self, id: &str, until: &str, reason: Option<&str>) -> Result<()> {
        self.conn.execute(
            "UPDATE orders SET cooling_until = ?2, override_reason = COALESCE(?3, override_reason)
             WHERE id = ?1",
            params![id, until, reason],
        )?;
        Ok(())
    }
}

fn parsed<T: for<'de> Deserialize<'de>>(v: Value) -> Result<T> {
    serde_json::from_value(v).map_err(|_| CoreError::Server("bad_response".into()))
}

/// A reason as the server takes it: trimmed, empty is none.
fn words(s: Option<&String>) -> Option<String> {
    s.map(|r| r.trim().to_string()).filter(|r| !r.is_empty())
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl InvestCoreRef<'_> {
    fn trades_only(&self) -> Result<()> {
        if self.remote.domain() == "invest" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    /// Runs `call` with a fresh access token, renewing it once if the
    /// server says it expired; also hands over the signed-in user's id.
    fn trades_online<T>(&self, call: impl Fn(&str, &str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token, &session.user_id) {
            Err(CoreError::SignedOut) => {
                let s = self.renew(&session)?;
                call(&s.access_token, &s.user_id)
            }
            other => other,
        }
    }

    /// Row writes the server definitively refused, oldest first.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn rejected_row_writes(&self) -> Result<Vec<RejectedRowWrite>> {
        self.db().rejected_row_writes()
    }

    /// Dismisses one refused row write after the member has seen it.
    ///
    /// # Errors
    /// `Rejected("row_write_not_found")` when it is not waiting for dismissal;
    /// a store failure.
    pub(crate) fn dismiss_rejected_row_write(&self, seq: i64) -> Result<()> {
        if self.db().dismiss_rejected_row_write(seq)? {
            Ok(())
        } else {
            Err(CoreError::Rejected("row_write_not_found".into()))
        }
    }

    /// Pushes member-owned row writes to the server's atomic admission RPC.
    /// The server's admission order is the conflict order; no device clock is
    /// compared. Verdict-producing operations never use this path. Returns
    /// confirmed pushes and definitive rejections.
    pub(crate) fn push_row_sync(&self, session: &mut crate::remote::Session) -> Result<(u32, u32)> {
        if self.remote.domain() != "invest" {
            return Ok((0, 0));
        }
        let ops = self.db().pending_row_ops()?;
        let mut pushed = 0;
        let mut rejected = 0;
        for op in ops {
            let body: Value = serde_json::from_str(&op.body)
                .map_err(|_| CoreError::Server("bad_row_outbox".into()))?;
            self.db().row_op_attempted(op.seq)?;
            let sent = self.row_online(session, |token| {
                self.remote
                    .write_sync_row(token, &op.op_id, &op.table, &op.row_id, &op.op, &body)
            });
            match sent {
                Ok(()) => {
                    self.db().row_op_done(op.seq)?;
                    pushed += 1;
                }
                Err(CoreError::Rejected(code)) => {
                    self.db().row_op_rejected(op.seq, &code)?;
                    rejected += 1;
                }
                Err(e) => return Err(e),
            }
        }
        Ok((pushed, rejected))
    }

    fn row_online<T>(
        &self,
        session: &mut crate::remote::Session,
        call: impl Fn(&str) -> Result<T>,
    ) -> Result<T> {
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                call(&session.access_token)
            }
            other => other,
        }
    }

    /// Reads the trades whole and replaces the device's copy (a step of
    /// Invest's sync). A failed read keeps the last copy.
    pub(crate) fn read_trades(&self, session: &crate::remote::Session) -> Result<()> {
        let s = self.remote.fetch_trades(&session.access_token)?;
        self.db().replace_trades(&s)
    }

    /// After a settlement: the book, its cash and the trades read again.
    /// The trade is already the server's, so a failed read only waits for
    /// the next sync.
    fn settled(&self) {
        let _ = self.sync();
    }

    /// Everything the Trades screen shows, as of `now` (RFC 3339; the
    /// device's clock when empty).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a bad time or another product; a
    /// store failure.
    pub(crate) fn trades(&self, now: &str) -> Result<TradesView> {
        self.trades_only()?;
        let now = if now.is_empty() {
            OffsetDateTime::now_utc()
        } else {
            instant(now).ok_or(CoreError::InvalidMessage)?
        };
        self.db().trades_view(now)
    }

    /// Drafts a trade for the holder to review: nothing happens until they
    /// record it as made. Its id.
    ///
    /// # Errors
    /// `Rejected`: `invalid_side`, `invalid_quantity`, `invalid_price`,
    /// `invalid_mode`, `invalid_order_type`, `limit_price_required`,
    /// `invalid_symbol`, `invalid_asset_class`, `account_not_found`; the
    /// online errors.
    pub(crate) fn draft_trade(&self, t: &NewTrade) -> Result<String> {
        self.trades_only()?;
        let symbol = checked_symbol(&t.symbol)?;
        let class = checked_class(&t.asset_class)?;
        let side = checked_side(&t.side)?;
        let quantity = checked_number(&t.quantity, "invalid_quantity")?;
        if !matches!(t.mode.as_str(), "paper" | "live") {
            return Err(CoreError::Rejected("invalid_mode".into()));
        }
        let limit = match t.order_type.as_str() {
            "market" => None,
            "limit" => Some(checked_number(
                t.limit_price
                    .as_deref()
                    .ok_or_else(|| CoreError::Rejected("limit_price_required".into()))?,
                "invalid_price",
            )?),
            _ => return Err(CoreError::Rejected("invalid_order_type".into())),
        };
        let requested = t
            .requested_price
            .as_deref()
            .filter(|p| !p.trim().is_empty())
            .map(|p| checked_number(p, "invalid_price"))
            .transpose()?;
        if !self.db().account_active(&t.account_id)? {
            return Err(CoreError::Rejected("account_not_found".into()));
        }
        let note = words(t.note.as_ref());
        let row = self.trades_online(|token, user| {
            self.remote.put_trade_row(
                token,
                "invest_orders",
                &json!({
                    "user_id": user,
                    "account_id": t.account_id,
                    "asset_class": class,
                    "symbol": symbol,
                    "side": side,
                    "quantity": quantity,
                    "mode": t.mode,
                    "order_type": t.order_type,
                    "status": "draft",
                    "limit_price": limit,
                    "requested_price": requested,
                    "note": note,
                }),
            )
        })?;
        let o: ServerOrder = parsed(stringify_numbers(row))?;
        put_order(&self.db().conn, &o)?;
        Ok(o.id)
    }

    /// Approves a draft for later: it waits, approved, until the holder
    /// records it as made or cancels it.
    ///
    /// # Errors
    /// `Rejected`: `order_not_found`, `order_not_open`; the online errors.
    pub(crate) fn approve_trade(&self, id: &str) -> Result<()> {
        self.move_order(id, "queued")
    }

    /// Cancels an open trade.
    ///
    /// # Errors
    /// `Rejected`: `order_not_found`, `order_not_open`; the online errors.
    pub(crate) fn cancel_trade(&self, id: &str) -> Result<()> {
        self.move_order(id, "cancelled")
    }

    fn move_order(&self, id: &str, status: &str) -> Result<()> {
        self.trades_only()?;
        let o = self
            .db()
            .stored_order(id)?
            .ok_or_else(|| CoreError::Rejected("order_not_found".into()))?;
        if !matches!(o.status.as_str(), "draft" | "queued") {
            return Err(CoreError::Rejected("order_not_open".into()));
        }
        let moved =
            self.trades_online(|token, _| self.remote.set_order_status(token, id, status))?;
        if !moved {
            return Err(CoreError::Rejected("order_not_open".into()));
        }
        self.db().set_order_row_status(id, status)
    }

    /// "I made this trade": the holder made it at their broker, and the
    /// server records it (`execute-order`), at `price` or the price asked.
    /// A trade the Charter flags comes back asking for a reason, then for
    /// the end of the cooling-off; once done, the book is read again.
    ///
    /// # Errors
    /// `Rejected`: `order_not_found`, `order_not_open`, `invalid_price`,
    /// and the server's own (`fill_price_required`, `insufficient_cash`,
    /// `insufficient_position`, …); the online errors.
    pub(crate) fn record_trade(&self, id: &str, r: &RecordTrade) -> Result<TradeOutcome> {
        self.trades_only()?;
        let o = self
            .db()
            .stored_order(id)?
            .ok_or_else(|| CoreError::Rejected("order_not_found".into()))?;
        if !matches!(o.status.as_str(), "draft" | "queued") {
            return Err(CoreError::Rejected("order_not_open".into()));
        }
        let price = r
            .price
            .as_deref()
            .filter(|p| !p.trim().is_empty())
            .map(|p| checked_number(p, "invalid_price"))
            .transpose()?;
        let reason = words(r.reason.as_ref());
        let mut body = json!({
            "action": "execute-order",
            "orderId": id,
            "fillPrice": price,
            "quantity": Value::Null,
        });
        if let Some(reason) = &reason {
            body["reason"] = json!(reason);
        }
        if let Some(expected) = words(r.expected.as_ref()) {
            body["expected"] = json!(expected);
        }
        if let Some(glass) = words(r.glass_reason.as_ref()) {
            let map: serde_json::Map<String, Value> =
                r.glass.iter().map(|k| (k.clone(), json!(glass))).collect();
            body["glass"] = Value::Object(map);
        }
        let (status, answer) =
            self.trades_online(|token, _| self.remote.invest_bot(token, &body))?;
        if (200..300).contains(&status) {
            if answer.get("status").and_then(Value::as_str) == Some("cooling") {
                let until = answer
                    .get("coolingUntil")
                    .and_then(Value::as_str)
                    .map(str::to_owned);
                if let Some(u) = &until {
                    self.db().cooling_started(id, u, reason.as_deref())?;
                }
                return Ok(TradeOutcome {
                    kind: "cooling".into(),
                    cooling_until: until,
                    min_words: REASON_MIN_WORDS,
                    ..TradeOutcome::default()
                });
            }
            self.settled();
            return Ok(TradeOutcome {
                kind: "done".into(),
                min_words: REASON_MIN_WORDS,
                ..TradeOutcome::default()
            });
        }
        if let Some(outcome) = charter_outcome(&answer) {
            return Ok(outcome);
        }
        Err(refusal(&answer))
    }

    /// Records a trade already made elsewhere (`import-fill`): filed as a
    /// draft, then filled at `price` on its day. The Charter's gate is
    /// not asked: it was not a decision made now.
    ///
    /// # Errors
    /// `Rejected`: as [`Self::draft_trade`], `invalid_price`,
    /// `invalid_date` (a bad or future day), and the server's own; the
    /// online errors.
    pub(crate) fn record_past_trade(&self, t: &NewPastTrade) -> Result<()> {
        self.trades_only()?;
        let price = checked_number(&t.price, "invalid_price")?;
        let filled_at = match t.filled_on.as_deref().filter(|d| !d.trim().is_empty()) {
            None => None,
            Some(d) => {
                let d = day(d).ok_or_else(|| CoreError::Rejected("invalid_date".into()))?;
                if d > OffsetDateTime::now_utc().date() {
                    return Err(CoreError::Rejected("invalid_date".into()));
                }
                Some(d.to_string())
            }
        };
        let id = self.draft_trade(&NewTrade {
            account_id: t.account_id.clone(),
            symbol: t.symbol.clone(),
            asset_class: t.asset_class.clone(),
            side: t.side.clone(),
            quantity: t.quantity.clone(),
            mode: "live".into(),
            order_type: "market".into(),
            limit_price: None,
            requested_price: Some(price.clone()),
            note: Some("import".into()),
        })?;
        let quantity = checked_number(&t.quantity, "invalid_quantity")?;
        let body = json!({
            "action": "import-fill",
            "orderId": id,
            "price": price,
            "quantity": quantity,
            "filledAt": filled_at,
        });
        let answer = self.trades_online(|token, _| self.remote.invest_bot(token, &body));
        match answer {
            Ok((s, _)) if (200..300).contains(&s) => {
                self.settled();
                Ok(())
            }
            other => {
                // The fill didn't land: the draft it was filed as goes too,
                // so a refused past trade leaves nothing behind.
                let _ = self.cancel_trade(&id);
                match other {
                    Ok((_, body)) => Err(refusal(&body)),
                    Err(e) => Err(e),
                }
            }
        }
    }

    /// A dividend paid on a holding (`record-dividend`), into its
    /// account's cash.
    ///
    /// # Errors
    /// [`CoreError::InvalidAmount`]; `Rejected`: `position_not_found` and
    /// the server's own; the online errors.
    pub(crate) fn record_dividend(
        &self,
        account_id: &str,
        symbol: &str,
        amount: &str,
    ) -> Result<()> {
        self.trades_only()?;
        let amount = to_wire(parse_cash_amount(amount)?);
        let symbol = checked_symbol(symbol)?;
        if !self.db().holds(account_id, &symbol)? {
            return Err(CoreError::Rejected("position_not_found".into()));
        }
        // No op id: the entry fields and recording day are its retry
        // identity on the server. Minting one here made a retry after a
        // lost response a second dividend.
        let body = json!({
            "action": "record-dividend",
            "accountId": account_id,
            "symbol": symbol,
            "amount": amount,
        });
        self.bot_settles(&body)
    }

    /// A split on a holding (`record-split`): `ratio` new units for each
    /// one held (`2` for 2-for-1, `0.1` for a 1-for-10 reverse split).
    ///
    /// # Errors
    /// `Rejected`: `invalid_ratio`, `position_not_found` and the server's
    /// own; the online errors.
    pub(crate) fn record_split(&self, account_id: &str, symbol: &str, ratio: &str) -> Result<()> {
        self.trades_only()?;
        let ratio = checked_number(ratio, "invalid_ratio")?;
        let symbol = checked_symbol(symbol)?;
        if !self.db().holds(account_id, &symbol)? {
            return Err(CoreError::Rejected("position_not_found".into()));
        }
        let body = json!({
            "action": "record-split",
            "accountId": account_id,
            "symbol": symbol,
            "ratio": ratio,
        });
        self.bot_settles(&body)
    }

    fn bot_settles(&self, body: &Value) -> Result<()> {
        let (status, answer) =
            self.trades_online(|token, _| self.remote.invest_bot(token, body))?;
        if (200..300).contains(&status) {
            self.settled();
            Ok(())
        } else {
            Err(refusal(&answer))
        }
    }

    /// Adds an instrument to the watchlist.
    ///
    /// # Errors
    /// `Rejected`: `invalid_symbol`, `invalid_asset_class`,
    /// `already_watched`; a store failure or `SignedOut`.
    pub(crate) fn watch(&self, symbol: &str, asset_class: &str) -> Result<()> {
        self.trades_only()?;
        let symbol = checked_symbol(symbol)?;
        let class = checked_class(asset_class)?;
        if self.db().watching(class, &symbol)? {
            return Err(CoreError::Rejected("already_watched".into()));
        }
        let mut db = self.db();
        let user = load_session(&db)?.ok_or(CoreError::SignedOut)?.user_id;
        let id = Uuid::new_v4().to_string();
        let stamp = now_rfc3339();
        let local = ServerWatch {
            id: id.clone(),
            asset_class: class.to_string(),
            symbol: symbol.clone(),
            created_at: stamp.clone(),
        };
        let body = json!({
            "id": id,
            "user_id": user,
            "asset_class": class,
            "symbol": symbol,
            "created_at": stamp,
            "updated_at": stamp,
        });
        let tx = db.conn.transaction()?;
        put_watch(&tx, &local)?;
        crate::row_sync::enqueue(&tx, "invest_watchlist", &local.id, "upsert", &body, &stamp)?;
        tx.commit()?;
        Ok(())
    }

    /// Takes an instrument off the watchlist.
    ///
    /// # Errors
    /// A store failure or `SignedOut`.
    pub(crate) fn unwatch(&self, id: &str) -> Result<()> {
        self.trades_only()?;
        let stamp = now_rfc3339();
        let mut db = self.db();
        let tx = db.conn.transaction()?;
        tx.execute("DELETE FROM watchlist WHERE id = ?1", params![id])?;
        crate::row_sync::enqueue(&tx, "invest_watchlist", id, "delete", &json!({}), &stamp)?;
        tx.commit()?;
        Ok(())
    }

    /// Adds a recurring contribution, or changes one. Changing the amount
    /// or pausing it never moves the next day (a same-day double
    /// contribution); a new day re-anchors the schedule.
    ///
    /// # Errors
    /// [`CoreError::InvalidAmount`]; `Rejected`: `invalid_cadence`,
    /// `invalid_date`, `account_not_found`, `recurring_not_found`; a store failure
    /// or `SignedOut`.
    pub(crate) fn save_recurring(&self, r: &RecurringInput) -> Result<()> {
        self.trades_only()?;
        let amount = to_wire(parse_cash_amount(&r.amount)?);
        if !matches!(r.cadence.as_str(), "weekly" | "monthly") {
            return Err(CoreError::Rejected("invalid_cadence".into()));
        }
        let next = r
            .next_run_on
            .as_deref()
            .filter(|d| !d.trim().is_empty())
            .map(|d| day(d).ok_or_else(|| CoreError::Rejected("invalid_date".into())))
            .transpose()?;
        if !self.db().account_active(&r.account_id)? {
            return Err(CoreError::Rejected("account_not_found".into()));
        }
        let id = r.id.clone().unwrap_or_else(|| Uuid::new_v4().to_string());
        let stamp = now_rfc3339();
        let mut db = self.db();
        let user = load_session(&db)?.ok_or(CoreError::SignedOut)?.user_id;
        let mut row = json!({
            "id": id,
            "user_id": user,
            "account_id": r.account_id,
            "amount": amount,
            "cadence": r.cadence,
            "enabled": r.enabled,
            "updated_at": stamp,
        });
        let next = next.or_else(|| r.id.is_none().then(|| OffsetDateTime::now_utc().date()));
        if let Some(d) = next {
            row["next_run_on"] = json!(d.to_string());
            row["anchor_day"] = json!(d.day());
        }
        let stored_next = if row.get("next_run_on").is_none() && r.id.is_some() {
            db.conn
                .query_row(
                    "SELECT next_run_on FROM recurring WHERE id = ?1",
                    params![id],
                    |row| row.get(0),
                )
                .optional()?
        } else {
            None
        };
        let next_on = row
            .get("next_run_on")
            .and_then(Value::as_str)
            .map(str::to_owned)
            .or(stored_next)
            .ok_or_else(|| CoreError::Rejected("recurring_not_found".into()))?;
        if row.get("next_run_on").is_none() {
            let d = day(&next_on).ok_or_else(|| CoreError::Rejected("invalid_date".into()))?;
            row["next_run_on"] = json!(next_on.clone());
            row["anchor_day"] = json!(d.day());
        }
        let local = ServerRecurring {
            id: id.clone(),
            account_id: r.account_id.clone(),
            amount,
            cadence: r.cadence.clone(),
            next_run_on: next_on,
            enabled: r.enabled,
        };
        let tx = db.conn.transaction()?;
        let seq = if r.id.is_some() {
            match tx
                .query_row(
                    "SELECT seq FROM recurring WHERE id = ?1",
                    params![id],
                    |row| row.get(0),
                )
                .optional()?
            {
                Some(seq) => seq,
                None => next_seq(&tx, "recurring")?,
            }
        } else {
            next_seq(&tx, "recurring")?
        };
        put_recurring(&tx, &local, seq)?;
        crate::row_sync::enqueue(
            &tx,
            "invest_recurring_contributions",
            &id,
            "upsert",
            &row,
            &stamp,
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Stops a recurring contribution.
    ///
    /// # Errors
    /// A store failure or `SignedOut`.
    pub(crate) fn delete_recurring(&self, id: &str) -> Result<()> {
        self.trades_only()?;
        let stamp = now_rfc3339();
        let mut db = self.db();
        let tx = db.conn.transaction()?;
        tx.execute("DELETE FROM recurring WHERE id = ?1", params![id])?;
        crate::row_sync::enqueue(
            &tx,
            "invest_recurring_contributions",
            id,
            "delete",
            &json!({}),
            &stamp,
        )?;
        tx.commit()?;
        Ok(())
    }

    /// "What if prices moved?": the book under `shocks`, on the device's
    /// copy, beside the book as it is. Nothing is sent or kept.
    ///
    /// # Errors
    /// `Rejected("invalid_shock")`: none, more than twenty, a bad ticker
    /// or a move past ±1000 %; a store failure.
    pub(crate) fn stress(&self, shocks: &[Shock]) -> Result<StressView> {
        self.trades_only()?;
        let shocks = checked_shocks(shocks)?;
        self.db().stress_view(&shocks)
    }

    /// Keeps a "what if" by name, to run again.
    ///
    /// # Errors
    /// `Rejected`: `scenario_name` (blank or over 80 characters),
    /// `invalid_shock`; a store failure or `SignedOut`.
    pub(crate) fn save_scenario(&self, name: &str, shocks: &[Shock]) -> Result<()> {
        self.trades_only()?;
        let name = name.trim();
        if name.is_empty() || name.chars().count() > SCENARIO_NAME_MAX {
            return Err(CoreError::Rejected("scenario_name".into()));
        }
        let checked = checked_shocks(shocks)?;
        let wire: Vec<Value> = checked
            .0
            .iter()
            .map(|(m, p, fx)| {
                json!({ "match": m, "pct": p.to_string(), "kind": if *fx { "fx" } else { "price" } })
            })
            .collect();
        let id = Uuid::new_v4().to_string();
        let stamp = now_rfc3339();
        let mut db = self.db();
        let user = load_session(&db)?.ok_or(CoreError::SignedOut)?.user_id;
        let row = json!({
            "id": id,
            "user_id": user,
            "name": name,
            "shocks": wire.clone(),
            "updated_at": stamp,
        });
        let saved = ServerScenario {
            id: id.clone(),
            name: name.to_owned(),
            shocks: Value::Array(wire),
        };
        let tx = db.conn.transaction()?;
        let seq = next_seq(&tx, "scenarios")?;
        put_scenario(&tx, &saved, seq)?;
        crate::row_sync::enqueue(&tx, "invest_stress_scenarios", &id, "upsert", &row, &stamp)?;
        tx.commit()?;
        Ok(())
    }

    /// Forgets a saved "what if".
    ///
    /// # Errors
    /// A store failure or `SignedOut`.
    pub(crate) fn delete_scenario(&self, id: &str) -> Result<()> {
        self.trades_only()?;
        let stamp = now_rfc3339();
        let mut db = self.db();
        let tx = db.conn.transaction()?;
        tx.execute("DELETE FROM scenarios WHERE id = ?1", params![id])?;
        crate::row_sync::enqueue(
            &tx,
            "invest_stress_scenarios",
            id,
            "delete",
            &json!({}),
            &stamp,
        )?;
        tx.commit()?;
        Ok(())
    }

    /// This year's realized gains on sales as CSV text (the web's
    /// `realized-pnl-<year>.csv`), in the holder's IANA calendar year. `zone`
    /// chooses the calendar rules: empty uses the device's zone, anything
    /// else must name an IANA zone — the member's explicit export-time
    /// choice, because the right tax-year zone is the member's call, never
    /// the tool's guess. Refusing to guess is safer than silently exporting
    /// the wrong tax year.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a bad time, an unknown or
    /// unavailable time zone; a store failure.
    pub(crate) fn realized_csv(&self, now: &str, zone: &str) -> Result<String> {
        self.trades_only()?;
        let now = if now.is_empty() {
            OffsetDateTime::now_utc()
        } else {
            OffsetDateTime::parse(now.trim(), &Rfc3339).map_err(|_| CoreError::InvalidMessage)?
        };
        let zone = export_zone(zone)?;
        let year = crate::member_zone::year_at_unix_nanos(now.unix_timestamp_nanos(), &zone)
            .ok_or(CoreError::InvalidMessage)?;
        // Only the explicitly seeded preview may export local sample rows.
        #[cfg(feature = "preview")]
        if self.db().meta_get("invest.preview")?.as_deref() == Some("1") {
            return realized_csv(&self.db().fills()?, year, &zone);
        }
        let (start, end) =
            crate::member_zone::year_bounds(year, &zone).ok_or(CoreError::InvalidMessage)?;
        let fills =
            self.trades_online(|token, _| self.remote.fetch_realized_fills(token, &start, &end))?;
        for f in &fills {
            if Uuid::parse_str(&f.id).is_err()
                || f.order_id
                    .as_deref()
                    .is_some_and(|id| Uuid::parse_str(id).is_err())
                || dec(&f.quantity).is_none()
                || dec(&f.price).is_none()
                || f.avg_cost_at_fill.as_deref().and_then(dec).is_none()
                || f.currency
                    .as_deref()
                    .map(str::trim)
                    .is_none_or(str::is_empty)
                || export_instant(&f.filled_at).is_none()
            {
                return Err(CoreError::Server("bad_realized_fill".into()));
            }
        }
        realized_csv(&fills, year, &zone)
    }
}

/// A row the server answered with, its numbers as text (a `PostgREST`
/// representation sends `numeric` as a JSON number).
pub(crate) fn stringify_numbers(mut v: Value) -> Value {
    if let Some(o) = v.as_object_mut() {
        for (k, x) in o.iter_mut() {
            if x.is_number() && k != "anchor_day" {
                *x = Value::String(x.to_string());
            }
        }
    }
    v
}

// ── Tally's suggestions (ADR-0034) ───────────────────────────────────

/// Invest: a reminder to answer a check-up's questions that are due.
pub const INVEST_ANSWER_CHECKS: &str = "invest.answer_checks";
/// Invest: a reminder to say how an out-of-plan decision went.
pub const INVEST_LOOK_BACK: &str = "invest.look_back";
/// Invest: cancel a draft order that is about to end.
pub const INVEST_CANCEL_DRAFT: &str = "invest.cancel_draft";
/// Invest: a draft sale that brings a holding back under the Charter's
/// limit, for the holder to review.
pub const INVEST_REBALANCE_DRAFT: &str = "invest.rebalance_draft";

#[cfg(all(feature = "agent", feature = "checkups", feature = "charter"))]
#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl InvestCoreRef<'_> {
    /// Tally's proposals (ADR-0034), from the book on the device at `now`.
    /// Nothing here places a trade: a sale is only ever a draft order, which
    /// the holder approves and makes at their broker.
    ///
    /// - **Questions due** on a check-up: a reminder to answer them
    ///   (`remind`; approving opens Check-ups).
    /// - **A decision to look back on** ("how did it go?"): a reminder
    ///   (`remind`).
    /// - **A draft ending** (older than seven days): cancel it (`money`).
    /// - **The Charter in breach** on a position above its limit: a draft
    ///   sale of what brings it back to the limit, from the account that
    ///   holds the most of it (`money`). Whole units, but for crypto.
    #[allow(clippy::too_many_lines)]
    pub(crate) fn invest_agent_candidates(
        &self,
        now: OffsetDateTime,
    ) -> Result<Vec<crate::agent::Candidate>> {
        use crate::agent::Candidate;
        self.trades_only()?;
        let at = now.format(&Rfc3339).unwrap_or_default();
        let mut out = Vec::new();

        for c in self.checkups("en", &at)?.checkups {
            let due: Vec<&crate::checkups::CheckView> = c.checks.iter().filter(|k| k.due).collect();
            let Some(latest) = due.iter().map(|k| k.due_at.as_str()).max() else {
                continue;
            };
            out.push(Candidate {
                kind: "remind",
                action: INVEST_ANSWER_CHECKS,
                dedupe: format!("invest.checks:{}:{latest}", c.id),
                subject: vec![c.id.clone()],
                args: vec![c.symbol.clone(), due.len().to_string()],
                payload: json!({ "checkup": c.id }),
                sources: vec![c.id.clone()],
            });
        }

        let charter = self.charter(&at)?;
        for d in charter.decisions.iter().filter(|d| d.due) {
            out.push(Candidate {
                kind: "remind",
                action: INVEST_LOOK_BACK,
                dedupe: format!("invest.decision:{}", d.id),
                subject: vec![d.id.clone()],
                args: vec![d.what.clone(), d.check_at.clone().unwrap_or_default()],
                payload: json!({ "decision": d.id }),
                sources: vec![d.id.clone()],
            });
        }

        let trades = self.trades(&at)?;
        for o in trades.waiting.iter().filter(|o| o.ends_soon) {
            out.push(Candidate {
                kind: "money",
                action: INVEST_CANCEL_DRAFT,
                dedupe: format!("invest.draft:{}", o.id),
                subject: vec![o.id.clone()],
                args: vec![
                    o.side.clone(),
                    o.quantity.clone(),
                    o.symbol.clone(),
                    o.created_at.get(..10).unwrap_or_default().to_owned(),
                ],
                payload: json!({ "order": o.id }),
                sources: vec![o.id.clone()],
            });
        }

        if charter.state == "breach" {
            let book = self.portfolio()?;
            let mode = [
                &trades.waiting,
                &trades.approved,
                &trades.done,
                &trades.closed,
            ]
            .into_iter()
            .flatten()
            .max_by(|a, b| a.created_at.cmp(&b.created_at))
            .map_or("paper", |o| o.mode.as_str())
            .to_owned();
            for m in charter
                .monitors
                .iter()
                .filter(|m| m.key == "position" && m.status == "broken" && m.op == "above")
            {
                let Some(symbol) = m.subject.as_deref() else {
                    continue;
                };
                let (Some(share), Some(limit)) = (
                    m.now.as_deref().and_then(dec),
                    crate::money::parse_decimal_exact(&m.limit),
                ) else {
                    continue;
                };
                if share <= limit || share.is_zero() {
                    continue;
                }
                let Some(h) = book
                    .holdings
                    .iter()
                    .filter(|h| h.symbol == symbol)
                    .filter_map(|h| Some((h, dec(&h.quantity)?)))
                    .max_by(|a, b| a.1.cmp(&b.1))
                else {
                    continue;
                };
                let places = if h.0.asset_class == "crypto" { 4 } else { 0 };
                let qty = (h.1 * (share - limit) / share)
                    .round_dp_with_strategy(places, RoundingStrategy::ToZero)
                    .min(h.1)
                    .normalize();
                if qty <= Decimal::ZERO {
                    continue;
                }
                out.push(Candidate {
                    kind: "money",
                    action: INVEST_REBALANCE_DRAFT,
                    dedupe: format!(
                        "invest.rebalance:{symbol}:{}:{}",
                        m.limit,
                        charter.version.unwrap_or_default()
                    ),
                    subject: vec![h.0.id.clone()],
                    args: vec![
                        symbol.to_owned(),
                        qty.to_string(),
                        share.normalize().to_string(),
                        limit.normalize().to_string(),
                        h.0.account_name.clone(),
                        mode.clone(),
                    ],
                    payload: json!({
                        "account": h.0.account_id, "symbol": symbol,
                        "class": h.0.asset_class, "quantity": qty.to_string(),
                        "mode": mode,
                        "note": format!(
                            "Prepared by Tally: {symbol} was {}% of your portfolio, above your Charter's {}%.",
                            share.normalize(),
                            limit.normalize()
                        ),
                    }),
                    sources: vec![h.0.id.clone()],
                });
            }
        }
        Ok(out)
    }

    pub(crate) fn invest_agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        let s = |k: &str| payload[k].as_str().unwrap_or_default().to_owned();
        match action {
            // A reminder: the app opens what it is about.
            INVEST_ANSWER_CHECKS | INVEST_LOOK_BACK => Ok(Value::Null),
            INVEST_CANCEL_DRAFT => {
                self.cancel_trade(&s("order"))?;
                Ok(Value::Null)
            }
            INVEST_REBALANCE_DRAFT => {
                let id = self.draft_trade(&NewTrade {
                    account_id: s("account"),
                    symbol: s("symbol"),
                    asset_class: s("class"),
                    side: "sell".into(),
                    quantity: s("quantity"),
                    mode: s("mode"),
                    order_type: "market".into(),
                    limit_price: None,
                    requested_price: None,
                    note: Some(s("note")),
                })?;
                Ok(json!({ "order": id }))
            }
            _ => Err(CoreError::Rejected("unknown_action".into())),
        }
    }

    pub(crate) fn invest_agent_can_undo(&self, action: &str, undo: &Value) -> Result<bool> {
        if action != INVEST_REBALANCE_DRAFT {
            return Ok(false);
        }
        let id = undo["order"].as_str().unwrap_or_default();
        Ok(self.trades("")?.waiting.iter().any(|o| o.id == id))
    }

    pub(crate) fn invest_agent_undo(&self, action: &str, undo: &Value) -> Result<()> {
        if action != INVEST_REBALANCE_DRAFT {
            return Err(CoreError::Rejected("cannot_undo".into()));
        }
        self.cancel_trade(undo["order"].as_str().unwrap_or_default())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::str::FromStr;
    fn order(id: &str, status: &str, created: &str) -> ServerOrder {
        ServerOrder {
            id: id.into(),
            account_id: "acc".into(),
            asset_class: "etf".into(),
            symbol: "XEQT".into(),
            side: "buy".into(),
            quantity: "10".into(),
            mode: "live".into(),
            order_type: "market".into(),
            limit_price: None,
            status: status.into(),
            signal_id: None,
            strategy_id: None,
            requested_price: Some("30.00".into()),
            executed_price: None,
            executed_at: None,
            note: None,
            error: None,
            cooling_until: None,
            override_reason: None,
            created_at: created.into(),
        }
    }

    fn fill(
        id: &str,
        order: &str,
        side: &str,
        qty: &str,
        price: &str,
        avg: &str,
        at: &str,
    ) -> ServerFill {
        ServerFill {
            id: id.into(),
            order_id: Some(order.into()),
            account_id: Some("acc".into()),
            asset_class: Some("etf".into()),
            symbol: Some("XEQT".into()),
            side: Some(side.into()),
            quantity: qty.into(),
            price: price.into(),
            currency: Some("CAD".into()),
            avg_cost_at_fill: Some(avg.into()),
            filled_at: at.into(),
        }
    }

    #[test]
    fn ambiguous_shock_commas_are_never_reinterpreted() {
        for pct in ["1,234", "1,23,4"] {
            let result = checked_shocks(&[Shock {
                symbol: "XEQT".into(),
                pct: pct.into(),
                fx: false,
            }]);
            assert!(
                matches!(result, Err(CoreError::Rejected(ref code)) if code == "invalid_shock"),
                "accepted {pct:?}: {result:?}"
            );
        }
        let valid = checked_shocks(&[Shock {
            symbol: "XEQT".into(),
            pct: "-12,5%".into(),
            fx: false,
        }])
        .unwrap();
        assert_eq!(valid.0[0].1.to_string(), "-12.5");
    }

    fn at(s: &str) -> OffsetDateTime {
        instant(s).unwrap()
    }

    #[test]
    fn orders_sit_in_their_group_and_an_old_draft_ends_soon() {
        let mut store = Store::open_in_memory(&[7; 32]).unwrap();
        let mut done = order("o3", "executed", "2026-11-01T10:00:00Z");
        done.note = Some("rebalance → 25%".into());
        let mut alert = order("o2", "draft", "2026-11-19T10:00:00Z");
        alert.strategy_id = Some("r1".into());
        store
            .replace_trades(&ServerTrades {
                orders: vec![
                    order("o1", "draft", "2026-11-01T10:00:00Z"),
                    alert,
                    done,
                    order("o4", "queued", "2026-11-18T10:00:00Z"),
                    order("o5", "expired", "2026-10-01T10:00:00Z"),
                ],
                fills: vec![
                    fill("f1", "o3", "buy", "4", "30", "0", "2026-11-02T10:00:00Z"),
                    fill("f2", "o3", "buy", "6", "35", "0", "2026-11-02T10:05:00Z"),
                ],
                ..ServerTrades::default()
            })
            .unwrap();
        let v = store.trades_view(at("2026-11-20T10:00:00Z")).unwrap();
        assert_eq!(
            v.waiting.iter().map(|o| o.id.as_str()).collect::<Vec<_>>(),
            ["o2", "o1"]
        );
        assert_eq!(v.ending_soon, 1);
        assert!(v.waiting[1].ends_soon && !v.waiting[0].ends_soon);
        assert_eq!(v.waiting[0].origin, "alert");
        assert_eq!(v.approved[0].id, "o4");
        assert_eq!(v.done[0].origin, "rebalance");
        assert_eq!(v.done[0].rebalance_pct.as_deref(), Some("25"));
        // (4 × 30 + 6 × 35) / 10
        assert_eq!(v.done[0].average_price.as_deref(), Some("33"));
        assert_eq!(v.closed[0].stage, "closed");
        // No feed: the name is the ticker and the currency is unknown.
        assert_eq!(v.done[0].name, "XEQT");
        assert_eq!(v.done[0].currency, None);
    }

    #[test]
    fn a_bad_number_keeps_the_last_copy() {
        let mut store = Store::open_in_memory(&[7; 32]).unwrap();
        let good = ServerTrades {
            orders: vec![order("o1", "draft", "2026-11-19T10:00:00Z")],
            ..ServerTrades::default()
        };
        store.replace_trades(&good).unwrap();
        let mut bad = good.clone();
        bad.orders[0].quantity = "ten".into();
        assert!(store.replace_trades(&bad).is_err());
        let v = store.trades_view(at("2026-11-20T10:00:00Z")).unwrap();
        assert_eq!(v.waiting[0].quantity, "10");
    }

    #[test]
    fn csv_fields_escape_delimiters_and_quotes() {
        assert_eq!(csv_field("plain"), "plain");
        assert_eq!(csv_field("a,b"), "\"a,b\"");
        assert_eq!(csv_field("a\"b"), "\"a\"\"b\"");
        assert_eq!(csv_field("a\nb"), "\"a\nb\"");
    }

    #[test]
    fn the_csv_has_this_years_sales_only_in_the_holders_year() {
        let fills = vec![
            fill("f1", "o1", "sell", "2", "40", "30", "2026-03-01T10:00:00Z"),
            // A buy carries its basis too; it is never a gain.
            fill("f2", "o2", "buy", "5", "40", "30", "2026-03-02T10:00:00Z"),
            // New Year's Eve in Toronto is already next year in UTC.
            fill(
                "f3",
                "o3",
                "sell",
                "1",
                "10",
                "12.5",
                "2027-01-01T03:00:00Z",
            ),
            fill("f4", "o4", "sell", "1", "10", "5", "2025-06-01T10:00:00Z"),
        ];
        let zone = jiff::tz::TimeZone::get("America/Toronto").unwrap();
        let csv = realized_csv(&fills, 2026, &zone).unwrap();
        assert_eq!(
            csv,
            "order_id,quantity,price,avg_cost_at_fill,realized_pnl,filled_at,currency\r\n\
             o1,2,40,30,20.00,2026-03-01T10:00:00Z,CAD\r\n\
             o3,1,10,12.5,-2.50,2027-01-01T03:00:00Z,CAD\r\n"
        );
    }

    #[test]
    fn the_csv_carries_every_fill_across_the_count_matrix() {
        // Issue #4's count matrix: 0, 1, 500, 1000 and 2001 in-year sales each
        // render exactly once, in filled_at order, with exact decimal text on
        // the first and last rows. Buys and out-of-year sales never count.
        let zone = jiff::tz::TimeZone::get("America/Toronto").unwrap();
        for count in [0usize, 1, 500, 1000, 2001] {
            let mut fills: Vec<ServerFill> = (0..count)
                .map(|i| {
                    fill(
                        &format!("f{i:05}"),
                        &format!("o{i:05}"),
                        "sell",
                        "1.50000000",
                        "10.25",
                        "9.75",
                        &format!(
                            "2026-01-{:02}T{:02}:{:02}:00Z",
                            2 + i / 1440,
                            (i / 60) % 24,
                            i % 60
                        ),
                    )
                })
                .collect();
            fills.push(fill(
                "fb",
                "ob",
                "buy",
                "1",
                "10",
                "9",
                "2026-03-01T10:00:00Z",
            ));
            fills.push(fill(
                "fo",
                "oo",
                "sell",
                "1",
                "10",
                "9",
                "2024-03-01T10:00:00Z",
            ));
            let csv = realized_csv(&fills, 2026, &zone).unwrap();
            let rows: Vec<&str> = csv.trim_end_matches("\r\n").split("\r\n").collect();
            assert_eq!(
                rows.len(),
                count + 1,
                "count {count}: the header plus every in-year sale"
            );
            if count == 0 {
                continue;
            }
            assert_eq!(
                rows[1], "o00000,1.50000000,10.25,9.75,0.75,2026-01-02T00:00:00Z,CAD",
                "count {count} first row"
            );
            let last = count - 1;
            assert_eq!(
                rows[count],
                format!(
                    "o{last:05},1.50000000,10.25,9.75,0.75,2026-01-{:02}T{:02}:{:02}:00Z,CAD",
                    2 + last / 1440,
                    (last / 60) % 24,
                    last % 60
                ),
                "count {count} last row"
            );
        }
    }

    #[test]
    fn the_csv_year_boundary_follows_iana_dst_rules() {
        // Sydney is UTC+11 on New Year's Day but UTC+10 in June. A fixed
        // current winter offset would put this sale in the wrong tax year.
        let fills = vec![
            fill("f1", "o1", "sell", "1", "10", "8", "2025-12-31T13:30:00Z"),
            fill(
                "f2",
                "o2",
                "sell",
                "1",
                "10",
                "8",
                "2025-12-31T12:59:59.999999999Z",
            ),
        ];
        let zone = jiff::tz::TimeZone::get("Australia/Sydney").unwrap();
        let csv = realized_csv(&fills, 2026, &zone).unwrap();
        assert!(csv.contains("\no1,"), "{csv}");
        assert!(!csv.contains("\no2,"), "{csv}");
    }

    #[test]
    fn the_csv_year_boundary_follows_date_line_zones() {
        let fills = vec![
            // Exactly the first local instant of 2026 in Kiritimati (UTC+14).
            fill("f1", "o1", "sell", "1", "10", "8", "2025-12-31T10:00:00Z"),
            // One nanosecond before that local midnight is still 2025.
            fill(
                "f2",
                "o2",
                "sell",
                "1",
                "10",
                "8",
                "2025-12-31T09:59:59.999999999Z",
            ),
            // Exactly the first local instant of 2026 in Pago Pago (UTC-11).
            fill("f3", "o3", "sell", "1", "10", "8", "2026-01-01T11:00:00Z"),
            // One nanosecond before that local midnight is still 2025.
            fill(
                "f4",
                "o4",
                "sell",
                "1",
                "10",
                "8",
                "2026-01-01T10:59:59.999999999Z",
            ),
        ];
        let kiritimati = jiff::tz::TimeZone::get("Pacific/Kiritimati").unwrap();
        let csv = realized_csv(&fills, 2026, &kiritimati).unwrap();
        assert!(csv.contains("\no1,"), "{csv}");
        assert!(!csv.contains("\no2,"), "{csv}");
        assert!(csv.contains("\no3,"), "{csv}");
        assert!(csv.contains("\no4,"), "{csv}");

        let pago_pago = jiff::tz::TimeZone::get("Pacific/Pago_Pago").unwrap();
        let csv = realized_csv(&fills, 2026, &pago_pago).unwrap();
        assert!(!csv.contains("\no1,"), "{csv}");
        assert!(!csv.contains("\no2,"), "{csv}");
        assert!(csv.contains("\no3,"), "{csv}");
        assert!(!csv.contains("\no4,"), "{csv}");
    }

    #[test]
    fn the_csv_year_end_follows_date_line_zones() {
        let fills = vec![
            // The last local nanosecond of 2026 in Kiritimati.
            fill(
                "f1",
                "o1",
                "sell",
                "1",
                "10",
                "8",
                "2026-12-31T09:59:59.999999999Z",
            ),
            // The first local instant of 2027 there.
            fill("f2", "o2", "sell", "1", "10", "8", "2026-12-31T10:00:00Z"),
            // The last local nanosecond of 2026 in Pago Pago.
            fill(
                "f3",
                "o3",
                "sell",
                "1",
                "10",
                "8",
                "2027-01-01T10:59:59.999999999Z",
            ),
            // The first local instant of 2027 there.
            fill("f4", "o4", "sell", "1", "10", "8", "2027-01-01T11:00:00Z"),
        ];
        let kiritimati = jiff::tz::TimeZone::get("Pacific/Kiritimati").unwrap();
        let csv = realized_csv(&fills, 2026, &kiritimati).unwrap();
        assert!(csv.contains("\no1,"), "{csv}");
        assert!(!csv.contains("\no2,"), "{csv}");
        assert!(!csv.contains("\no3,"), "{csv}");
        assert!(!csv.contains("\no4,"), "{csv}");

        let pago_pago = jiff::tz::TimeZone::get("Pacific/Pago_Pago").unwrap();
        let csv = realized_csv(&fills, 2026, &pago_pago).unwrap();
        assert!(csv.contains("\no1,"), "{csv}");
        assert!(csv.contains("\no2,"), "{csv}");
        assert!(csv.contains("\no3,"), "{csv}");
        assert!(!csv.contains("\no4,"), "{csv}");
    }

    #[test]
    fn an_unrepresentable_export_gain_is_not_a_blank_cell() {
        let fills = vec![fill(
            "f1",
            "o1",
            "sell",
            "79228162514264337593543950335",
            "3",
            "1",
            "2026-03-01T10:00:00Z",
        )];
        let zone = jiff::tz::TimeZone::get("America/Toronto").unwrap();
        let error = realized_csv(&fills, 2026, &zone).unwrap_err();
        assert!(matches!(
            error,
            CoreError::Server(ref code) if code == "bad_realized_fill"
        ));
    }

    #[test]
    fn an_exactly_representable_maximum_export_gain_still_exports() {
        let fills = vec![fill(
            "f1",
            "o1",
            "sell",
            "79228162514264337593543950335",
            "2",
            "1",
            "2026-03-01T10:00:00Z",
        )];
        let zone = jiff::tz::TimeZone::get("America/Toronto").unwrap();
        let csv = realized_csv(&fills, 2026, &zone).unwrap();
        assert!(csv.contains("\no1,"), "{csv}");
        assert!(!csv.contains(",,"), "{csv}");
    }

    #[test]
    fn a_bare_or_non_utc_export_date_is_not_accepted_as_a_timestamp() {
        for at in ["2026-03-01", "2026-03-01T10:00:00+01:00"] {
            let fills = vec![fill("f1", "o1", "sell", "1", "3", "1", at)];
            let zone = jiff::tz::TimeZone::get("America/Toronto").unwrap();
            let error = realized_csv(&fills, 2026, &zone).unwrap_err();
            assert!(
                matches!(
                    error,
                    CoreError::Server(ref code) if code == "bad_realized_fill"
                ),
                "accepted {at:?}"
            );
        }
    }

    #[test]
    fn negative_or_zero_export_quantities_and_negative_amounts_are_refused() {
        for (quantity, price, avg) in [
            ("0", "3", "1"),
            ("-1", "3", "1"),
            ("1", "-3", "1"),
            ("1", "3", "-1"),
        ] {
            let fills = vec![fill(
                "f1",
                "o1",
                "sell",
                quantity,
                price,
                avg,
                "2026-03-01T10:00:00Z",
            )];
            let zone = jiff::tz::TimeZone::get("America/Toronto").unwrap();
            assert!(
                realized_csv(&fills, 2026, &zone).is_err(),
                "accepted quantity={quantity} price={price} avg={avg}"
            );
        }
    }

    #[test]
    fn the_charters_answer_reads_as_an_outcome() {
        let body = json!({
            "error": "charter_out_of_plan",
            "breaks": [{ "key": "tier_cap", "symbol": "XEQT", "limitPct": 10, "afterPct": 14.25 }],
            "glass": [],
            "needs": [],
            "words": ["I only add to a holding up to 10 %."],
            "minWords": 20,
            "coolingUntil": null,
        });
        let o = charter_outcome(&body).unwrap();
        assert_eq!(o.kind, "needs_reason");
        assert_eq!(o.breaks[0].key, "tier_cap");
        assert_eq!(o.breaks[0].after_pct.as_deref(), Some("14.3"));
        assert_eq!(o.breaks[0].limit_pct.as_deref(), Some("10.0"));
        assert_eq!(o.words.len(), 1);
        let glass = json!({
            "error": "charter_guardrail_quiet_hours",
            "glass": [{ "key": "quiet_hours", "from": "22:00", "to": "07:00" }],
            "needs": ["quiet_hours"],
        });
        let g = charter_outcome(&glass).unwrap();
        assert_eq!(
            (g.kind.as_str(), g.needs[0].as_str()),
            ("guardrail", "quiet_hours")
        );
        assert_eq!(g.glass[0].from.as_deref(), Some("22:00"));
        assert!(charter_outcome(&json!({ "error": "insufficient_cash" })).is_none());
        assert_eq!(reason_words("  one two\tthree \n four "), 4);
    }

    #[test]
    fn money_rounds_half_away_from_zero_and_typed_numbers_stay_in_bounds() {
        let d = |s: &str| Decimal::from_str(s).unwrap();
        // Cents, half away from zero, on both sides of zero.
        assert_eq!(money(d("2.345")), "2.35");
        assert_eq!(money(d("-2.345")), "-2.35");
        assert_eq!(money(d("0.004")), "0.00");
        // Percentages keep one decimal, even when it is zero.
        assert_eq!(signed_pct(d("14.25")), "14.3");
        assert_eq!(signed_pct(d("-0.05")), "-0.1");
        assert_eq!(signed_pct(d("7")), "7.0");
        // French input: the narrow no-break space formatMoney writes.
        assert_eq!(
            typed_number("1\u{202f}234,50").map(|v| v.to_string()),
            Some("1234.5".into())
        );
        // The ceiling is allowed, one cent past it is not.
        assert!(typed_number("1000000000000").is_some());
        assert_eq!(typed_number("1000000000000.01"), None);
        assert_eq!(typed_number("0.12345678901234567890123456789"), None);
        assert_eq!(typed_number("0.12345678901234567890123456780"), None);
        assert_eq!(
            typed_number("0.1234567890123456789012345678").map(|v| v.to_string()),
            Some("0.1234567890123456789012345678".into())
        );
        assert_eq!(dec("150.123456789012345678901234567"), None);
        assert_eq!(typed_number(""), None);
        assert_eq!(typed_number("abc"), None);
        assert!(matches!(
            checked_number("0", "invalid_quantity"),
            Err(CoreError::Rejected(c)) if c == "invalid_quantity"
        ));
        // A symbol is bounded and upper-cased; nothing but its own marks.
        assert!(checked_symbol(&"A".repeat(crate::checkups::SYMBOL_MAX)).is_ok());
        assert!(checked_symbol(&"A".repeat(crate::checkups::SYMBOL_MAX + 1)).is_err());
        assert!(checked_symbol("  ").is_err());
        assert!(checked_symbol("brk.b").is_ok_and(|s| s == "BRK.B"));
    }

    #[test]
    fn typed_numbers_take_either_decimal_mark_and_never_zero() {
        assert_eq!(
            typed_number("1 234,5").map(|d| d.to_string()),
            Some("1234.5".into())
        );
        assert_eq!(
            typed_number("1,234.50").map(|d| d.to_string()),
            Some("1234.5".into())
        );
        for bad in ["1,234", "1,2.50", "1 2 3", "1,23,456.78"] {
            assert_eq!(typed_number(bad), None, "accepted {bad:?}");
        }
        assert_eq!(
            typed_number("1 234").map(|d| d.to_string()),
            Some("1234".into())
        );
        assert_eq!(
            typed_number("0,123").map(|d| d.to_string()),
            Some("0.123".into())
        );
        assert_eq!(typed_number("0"), None);
        assert_eq!(typed_number("-3"), None);
        assert!(checked_symbol("shop.to").is_ok_and(|s| s == "SHOP.TO"));
        assert!(checked_symbol("<b>").is_err());
    }
}

#[cfg(all(
    test,
    feature = "agent",
    feature = "checkups",
    feature = "charter",
    any(feature = "shelf", feature = "preview")
))]
mod assistant {
    use super::*;
    use crate::api::Core;
    use crate::charter::{ServerCharter, ServerCharters, ServerDecision};
    use crate::checkups::{ServerCheckup, ServerCheckups};
    use crate::ledger::ServerAccount;
    use crate::portfolio::{ServerPortfolio, ServerPosition, ServerPriceMark};

    fn order(id: &str, status: &str, created: &str) -> ServerOrder {
        ServerOrder {
            id: id.into(),
            account_id: "acc".into(),
            asset_class: "etf".into(),
            symbol: "XEQT".into(),
            side: "buy".into(),
            quantity: "10".into(),
            mode: "live".into(),
            order_type: "market".into(),
            limit_price: None,
            status: status.into(),
            signal_id: None,
            strategy_id: None,
            requested_price: None,
            executed_price: None,
            executed_at: None,
            note: None,
            error: None,
            cooling_until: None,
            override_reason: None,
            created_at: created.into(),
        }
    }

    /// A book on the device as of 2026-11-20: one check-up with a question
    /// never answered, a decision due, a draft from the start of the month,
    /// and a Charter in breach on SHOP.TO at 14.1 % against 10 %.
    #[allow(clippy::too_many_lines)]
    fn book(state: &str) -> Core {
        let mut store = Store::open_in_memory(&[7; 32]).unwrap();
        store
            .replace_server_rows(
                &[ServerAccount {
                    id: "acc".into(),
                    name: "TFSA".into(),
                    kind: "external".into(),
                    base_currency: "CAD".into(),
                    cash_balance: "1000.00".into(),
                    status: "active".into(),
                }],
                &[],
            )
            .unwrap();
        store
            .replace_portfolio(&ServerPortfolio {
                positions: vec![ServerPosition {
                    id: "h1".into(),
                    account_id: "acc".into(),
                    asset_class: "equity".into(),
                    symbol: "SHOP.TO".into(),
                    quantity: "37".into(),
                    avg_cost: "100".into(),
                    currency: "CAD".into(),
                    target_weight_pct: None,
                    last_price: None,
                }],
                prices: vec![ServerPriceMark {
                    asset_class: "equity".into(),
                    symbol: "SHOP.TO".into(),
                    source: "yahoo".into(),
                    price: "150".into(),
                    currency: Some("CAD".into()),
                    quote_name: Some("Shopify".into()),
                    as_of: "2026-11-20T07:45:00Z".into(),
                }],
                ..ServerPortfolio::default()
            })
            .unwrap();
        store
            .replace_checkups(&ServerCheckups {
                checkups: vec![ServerCheckup {
                    id: "t1".into(),
                    asset_class: "equity".into(),
                    symbol: "SHOP.TO".into(),
                    thesis: "Merchants keep choosing it.".into(),
                    thesis_fr: None,
                    intent: "growth".into(),
                    checks: json!([{
                        "id": "c1", "bucket": "break", "addedAt": "2026-11-01T00:00:00Z",
                        "question": "Is merchant growth still positive?",
                    }]),
                    status: "unscanned".into(),
                    eval_detail: None,
                    last_evaluated_at: None,
                    reaffirmed_at: None,
                    broken_since: None,
                    next_review: None,
                    archetype: None,
                    drivers: serde_json::Value::Null,
                    expected_drawdown: None,
                    not_betting_on: None,
                    break_rules: serde_json::Value::Null,
                    drift_rules: serde_json::Value::Null,
                }],
                ..ServerCheckups::default()
            })
            .unwrap();
        store
            .replace_charters(&ServerCharters {
                charters: vec![ServerCharter {
                    id: "ch1".into(),
                    version: 1,
                    status: "signed".into(),
                    body: json!({ "behaviour": { "coolingOffHours": 48 } }),
                    change_reason: None,
                    signed_at: Some("2026-01-10T10:00:00Z".into()),
                    signed_name: Some("Sam".into()),
                    stress_edit: false,
                    effective_at: None,
                    confirmed_at: None,
                    eval_state: Some(state.into()),
                    eval_detail: Some(json!({
                        "state": state,
                        "monitors": [
                            { "key": "position", "ref": "SHOP.TO", "status": "broken",
                              "op": "above", "limit": 10, "now": 14.1 },
                        ],
                    })),
                    last_evaluated_at: Some("2026-11-20T06:00:00Z".into()),
                    sync_revision: Some(1),
                }],
                decisions: vec![ServerDecision {
                    id: "d1".into(),
                    kind: "override".into(),
                    what: "buy 10 SHOP.TO".into(),
                    why: "Earnings".into(),
                    expected: None,
                    check_at: Some("2026-11-15".into()),
                    outcome: None,
                    outcome_note: None,
                    created_at: "2026-08-17T10:00:00Z".into(),
                }],
            })
            .unwrap();
        store
            .replace_trades(&ServerTrades {
                orders: vec![order("o1", "draft", "2026-11-01T10:00:00Z")],
                ..ServerTrades::default()
            })
            .unwrap();
        Core::with_store(store, Box::new(crate::offline::Offline("invest")))
    }

    #[test]
    fn tally_reminds_cancels_and_drafts_a_sale_but_never_trades() {
        let core = book("breach");
        core.agent_set_level("prepare").unwrap();
        let run = core.agent_run().unwrap();
        assert_eq!((run.proposed, run.done), (4, 0));
        let ps = core.agent_proposals().unwrap();
        let by = |a: &str| ps.iter().find(|p| p.action == a).unwrap();
        assert_eq!(by(INVEST_ANSWER_CHECKS).args, ["SHOP.TO", "1"]);
        assert_eq!(by(INVEST_ANSWER_CHECKS).kind, "remind");
        assert_eq!(by(INVEST_LOOK_BACK).args, ["buy 10 SHOP.TO", "2026-11-15"]);
        assert_eq!(
            by(INVEST_CANCEL_DRAFT).args,
            ["buy", "10", "XEQT", "2026-11-01"]
        );
        let sale = by(INVEST_REBALANCE_DRAFT);
        assert_eq!(sale.kind, "money");
        // 37 × (14.1 − 10) / 14.1 = 10.76…, whole units down: 10. The
        // holder's own mode, from their last order.
        assert_eq!(sale.args, ["SHOP.TO", "10", "14.1", "10", "TFSA", "live"]);
        // `money` and `remind` here can't run alone: nothing was done.
        assert!(core.agent_set_act("money", true).is_err());
        // A reminder approved is done (the app opens Check-ups).
        let r = core.agent_approve(&by(INVEST_ANSWER_CHECKS).id).unwrap();
        assert_eq!(r.state, "done");
        // A draft sale needs the server: offline, it stays waiting.
        let r = core.agent_approve(&sale.id);
        assert!(
            matches!(r, Err(CoreError::Offline | CoreError::SignedOut)),
            "{r:?}"
        );
        assert_eq!(
            core.agent_proposals()
                .unwrap()
                .iter()
                .filter(|p| p.id == sale.id)
                .count(),
            1
        );
    }

    #[test]
    fn no_sale_is_drafted_unless_the_charter_is_in_breach() {
        let core = book("drifting");
        core.agent_set_level("prepare").unwrap();
        core.agent_run().unwrap();
        assert!(
            core.agent_proposals()
                .unwrap()
                .iter()
                .all(|p| p.action != INVEST_REBALANCE_DRAFT)
        );
    }
}

#[cfg(test)]
mod row_sync_tests {
    use super::*;

    use crate::remote::{AuthUser, Session};
    use crate::store::Store;
    use std::collections::HashSet;
    use std::sync::{Arc, Mutex};

    const SERVER_STAMP: &str = "server-admission";

    #[derive(Clone, Default)]
    struct RowFake {
        rows: Arc<Mutex<HashMap<(String, String), Value>>>,
        tombs: Arc<Mutex<HashMap<(String, String), String>>>,
        operations: Arc<Mutex<HashSet<String>>>,
        upserts: Arc<Mutex<Vec<(String, String)>>>,
        deletes: Arc<Mutex<Vec<(String, String)>>>,
        realized_fills: Arc<Mutex<Vec<ServerFill>>>,
        realized_tokens: Arc<Mutex<Vec<String>>>,
        realized_offline: Arc<Mutex<bool>>,
        refreshes: Arc<Mutex<u32>>,
        refresh_fails: Arc<Mutex<bool>>,
        fail_next_upsert: Arc<Mutex<Option<CoreError>>>,
        drop_next_response: Arc<Mutex<bool>>,
    }

    impl crate::remote::Remote for RowFake {
        fn request_code(&self, _: &str) -> Result<()> {
            Ok(())
        }

        fn verify_code(&self, _: &str, _: &str) -> Result<Session> {
            Err(CoreError::Rejected("bad_code".into()))
        }

        fn get_user(&self, _: &str) -> Result<AuthUser> {
            Ok(AuthUser {
                id: "user".into(),
                email: "member@example.com".into(),
            })
        }

        fn refresh(&self, _: &str) -> Result<Session> {
            *self.refreshes.lock().unwrap() += 1;
            if *self.refresh_fails.lock().unwrap() {
                return Err(CoreError::SignedOut);
            }
            Ok(Session {
                access_token: "rotated".into(),
                refresh_token: "next-refresh".into(),
                expires_at: OffsetDateTime::now_utc().unix_timestamp() + 3600,
                user_id: "user".into(),
                email: "member@example.com".into(),
            })
        }

        fn record_cash(&self, _: &str, _: &crate::ledger::PendingCash) -> Result<()> {
            Ok(())
        }

        fn fetch_accounts(&self, _: &str) -> Result<Vec<crate::ledger::ServerAccount>> {
            Ok(Vec::new())
        }

        fn fetch_cash_events(
            &self,
            _: &str,
            _: u32,
        ) -> Result<Vec<crate::ledger::ServerCashEvent>> {
            Ok(Vec::new())
        }

        #[cfg(feature = "memory")]
        fn push_memory(
            &self,
            _: &str,
            _: &crate::memory::MemoryOp,
        ) -> Result<Option<crate::memory::MemoryReceipt>> {
            Ok(None)
        }

        #[cfg(feature = "memory")]
        fn fetch_memory_changes(
            &self,
            _: &str,
            _since_seq: i64,
            _: u32,
        ) -> Result<crate::memory::MemoryPull> {
            Ok(crate::memory::MemoryPull {
                epoch: 0,
                rows: Vec::new(),
            })
        }

        #[cfg(feature = "checkin")]
        fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
            Ok(0)
        }

        #[cfg(feature = "checkin")]
        fn fetch_checkins(
            &self,
            _: &str,
            _: u32,
            _: &[String],
        ) -> Result<(
            Vec<crate::checkin::ServerCheckin>,
            Vec<crate::checkin::ServerCheckinState>,
        )> {
            Ok((Vec::new(), Vec::new()))
        }

        fn fetch_realized_fills(&self, token: &str, _: &str, _: &str) -> Result<Vec<ServerFill>> {
            self.realized_tokens.lock().unwrap().push(token.into());
            if *self.realized_offline.lock().unwrap() {
                return Err(CoreError::Offline);
            }
            Ok(self.realized_fills.lock().unwrap().clone())
        }

        fn write_sync_row(
            &self,
            _: &str,
            operation_id: &str,
            table: &str,
            row_id: &str,
            op: &str,
            body: &Value,
        ) -> Result<()> {
            if op == "upsert"
                && let Some(e) = self.fail_next_upsert.lock().unwrap().take()
            {
                return Err(e);
            }
            if !self
                .operations
                .lock()
                .unwrap()
                .insert(operation_id.to_owned())
            {
                return Ok(());
            }
            if op == "upsert" {
                self.upserts
                    .lock()
                    .unwrap()
                    .push((table.to_owned(), row_id.to_owned()));
                let mut stored = body.clone();
                stored["updated_at"] = json!(SERVER_STAMP);
                self.rows
                    .lock()
                    .unwrap()
                    .insert((table.to_owned(), row_id.to_owned()), stored);
                self.tombs
                    .lock()
                    .unwrap()
                    .remove(&(table.to_owned(), row_id.to_owned()));
            } else {
                self.deletes
                    .lock()
                    .unwrap()
                    .push((table.to_owned(), row_id.to_owned()));
                self.rows
                    .lock()
                    .unwrap()
                    .remove(&(table.to_owned(), row_id.to_owned()));
                self.tombs
                    .lock()
                    .unwrap()
                    .insert((table.to_owned(), row_id.to_owned()), SERVER_STAMP.into());
            }
            if std::mem::take(&mut *self.drop_next_response.lock().unwrap()) {
                return Err(CoreError::Offline);
            }
            Ok(())
        }
    }

    fn row_core() -> (crate::Core, RowFake, Session) {
        let session = Session {
            access_token: "access".into(),
            refresh_token: "refresh".into(),
            expires_at: OffsetDateTime::now_utc().unix_timestamp() + 3600,
            user_id: "user".into(),
            email: "member@example.com".into(),
        };
        let store = Store::open_in_memory(&[7; 32]).unwrap();
        store
            .meta_set("session", Some(&serde_json::to_string(&session).unwrap()))
            .unwrap();
        let fake = RowFake::default();
        (
            crate::Core::with_store(store, Box::new(fake.clone())),
            fake,
            session,
        )
    }

    fn only_row_op(core: &crate::Core) -> crate::row_sync::RowOp {
        let ops = core.db().pending_row_ops().unwrap();
        assert_eq!(ops.len(), 1);
        ops[0].clone()
    }

    fn export_fill() -> ServerFill {
        ServerFill {
            id: "10000000-0000-4000-8000-000000000001".into(),
            order_id: Some("10000000-0000-4000-8000-000000000002".into()),
            account_id: Some("10000000-0000-4000-8000-000000000003".into()),
            asset_class: Some("etf".into()),
            symbol: Some("XEQT".into()),
            side: Some("sell".into()),
            quantity: "1".into(),
            price: "3".into(),
            currency: Some("USD".into()),
            avg_cost_at_fill: Some("1".into()),
            filled_at: "2026-03-01T10:00:00Z".into(),
        }
    }

    #[test]
    fn the_export_zone_override_chooses_the_calendar_year() {
        // One sale exactly at the year boundary: in Toronto it is still 2026,
        // in Kiritimati already 2027. The member's explicit zone choice at
        // export time decides — the tool never guesses.
        let boundary = ServerFill {
            id: "10000000-0000-4000-8000-000000000001".into(),
            order_id: Some("10000000-0000-4000-8000-000000000002".into()),
            account_id: Some("10000000-0000-4000-8000-000000000003".into()),
            asset_class: Some("etf".into()),
            symbol: Some("XEQT".into()),
            side: Some("sell".into()),
            quantity: "1".into(),
            price: "3".into(),
            currency: Some("USD".into()),
            avg_cost_at_fill: Some("1".into()),
            // 2027-01-01T04:00:00Z is 23:00 on 2026-12-31 in Toronto
            // (still 2026) but 18:00 on 2027-01-01 in Kiritimati (2027).
            filled_at: "2027-01-01T04:00:00Z".into(),
        };
        let (core, fake, _session) = row_core();
        *fake.realized_fills.lock().unwrap() = vec![boundary];
        let toronto = core
            .invest()
            .realized_csv("2026-06-01T12:00:00Z", "America/Toronto")
            .unwrap();
        assert!(
            toronto
                .lines()
                .any(|row| row.starts_with("10000000-0000-4000-8000-000000000002,")),
            "Toronto keeps the 2026 sale in the 2026 export: {toronto}"
        );
        // In Kiritimati the same instant is already 2027, so the 2026 export
        // (the year of `now` in that zone) carries no sale row.
        let (core2, fake2, _session2) = row_core();
        *fake2.realized_fills.lock().unwrap() = vec![ServerFill {
            filled_at: "2027-01-01T04:00:00Z".into(),
            ..export_fill()
        }];
        let kiritimati = core2
            .invest()
            .realized_csv("2026-06-01T12:00:00Z", "Pacific/Kiritimati")
            .unwrap();
        assert!(
            !kiritimati
                .lines()
                .any(|row| row.starts_with("10000000-0000-4000-8000-000000000002,")),
            "Kiritimati puts the sale in 2027, outside the export: {kiritimati}"
        );
    }

    #[test]
    fn an_unknown_export_zone_fails_closed_before_rows_are_read() {
        let (core, fake, _session) = row_core();
        *fake.realized_fills.lock().unwrap() = vec![export_fill()];
        let error = core
            .invest()
            .realized_csv("2026-06-01T12:00:00Z", "Mars/Olympus_Mons")
            .unwrap_err();
        assert!(matches!(error, CoreError::InvalidMessage));
        assert!(
            fake.realized_tokens.lock().unwrap().is_empty(),
            "no server read happened for a bad zone"
        );
    }

    #[test]
    fn whitespace_only_export_zone_falls_back_to_the_device_zone() {
        let (core, fake, _session) = row_core();
        *fake.realized_fills.lock().unwrap() = vec![export_fill()];
        let csv = core
            .invest()
            .realized_csv("2026-06-01T12:00:00Z", "  ")
            .unwrap();
        assert!(
            csv.lines()
                .any(|row| row.starts_with("10000000-0000-4000-8000-000000000002,")),
            "{csv}"
        );
    }

    fn expire_saved_session(core: &crate::Core, mut session: Session) {
        session.expires_at = OffsetDateTime::now_utc().unix_timestamp() - 1;
        core.db()
            .meta_set("session", Some(&serde_json::to_string(&session).unwrap()))
            .unwrap();
    }

    #[test]
    fn an_expired_export_token_is_renewed_before_rows_are_read() {
        let (core, fake, session) = row_core();
        expire_saved_session(&core, session);
        *fake.realized_fills.lock().unwrap() = vec![export_fill()];
        let csv = core
            .invest()
            .realized_csv("2026-06-01T12:00:00Z", "")
            .unwrap();
        assert!(
            csv.lines().any(|row| row
                == "10000000-0000-4000-8000-000000000002,1,3,1,2.00,2026-03-01T10:00:00Z,USD"),
            "{csv}"
        );
        assert_eq!(*fake.refreshes.lock().unwrap(), 1);
        assert_eq!(fake.realized_tokens.lock().unwrap().as_slice(), ["rotated"]);
    }

    #[test]
    fn an_offline_export_answer_shares_no_partial_csv() {
        let (core, fake, _session) = row_core();
        *fake.realized_offline.lock().unwrap() = true;
        *fake.realized_fills.lock().unwrap() = vec![export_fill()];
        let error = core
            .invest()
            .realized_csv("2026-06-01T12:00:00Z", "")
            .unwrap_err();
        assert!(matches!(error, CoreError::Offline));
    }

    #[test]
    fn a_failed_export_token_renewal_shares_no_partial_csv() {
        let (core, fake, session) = row_core();
        expire_saved_session(&core, session);
        *fake.refresh_fails.lock().unwrap() = true;
        *fake.realized_fills.lock().unwrap() = vec![export_fill()];
        let error = core
            .invest()
            .realized_csv("2026-06-01T12:00:00Z", "")
            .unwrap_err();
        assert!(matches!(error, CoreError::SignedOut));
        assert!(fake.realized_tokens.lock().unwrap().is_empty());
    }

    #[test]
    fn malformed_server_realized_fills_fail_closed_before_csv() {
        let (core, fake, _session) = row_core();
        let fill = |quantity: &str, at: &str| ServerFill {
            id: "10000000-0000-4000-8000-000000000001".into(),
            order_id: Some("10000000-0000-4000-8000-000000000002".into()),
            account_id: Some("10000000-0000-4000-8000-000000000003".into()),
            asset_class: Some("etf".into()),
            symbol: Some("XEQT".into()),
            side: Some("sell".into()),
            quantity: quantity.into(),
            price: "3".into(),
            currency: Some("USD".into()),
            avg_cost_at_fill: Some("1".into()),
            filled_at: at.into(),
        };
        let mut missing_currency = fill("1", "2026-03-01T10:00:00Z");
        missing_currency.currency = None;
        let mut blank_currency = fill("1", "2026-03-01T10:00:00Z");
        blank_currency.currency = Some("  ".into());
        for bad in [
            fill("79228162514264337593543950335", "2026-03-01T10:00:00Z"),
            fill("1", "2026-03-01"),
            fill("-1", "2026-03-01T10:00:00Z"),
            missing_currency,
            blank_currency,
        ] {
            *fake.realized_fills.lock().unwrap() = vec![bad];
            let error = core
                .invest()
                .realized_csv("2026-06-01T12:00:00Z", "")
                .unwrap_err();
            assert!(matches!(
                error,
                CoreError::Server(ref failure_code) if failure_code == "bad_realized_fill"
            ));
        }
    }

    #[test]
    fn a_watch_is_local_first_and_pushes_with_the_same_id() {
        let (core, fake, mut session) = row_core();
        core.invest().watch("xeqt", "etf").unwrap();
        assert!(core.db().watching("etf", "XEQT").unwrap());
        let op = only_row_op(&core);
        assert_eq!(op.table, "invest_watchlist");
        assert_eq!(op.op, "upsert");

        let (pushed, _) = core.invest().push_row_sync(&mut session).unwrap();
        assert_eq!(pushed, 1);
        assert_eq!(core.db().pending_row_ops().unwrap(), Vec::new());
        let row = fake
            .rows
            .lock()
            .unwrap()
            .get(&("invest_watchlist".into(), op.row_id.clone()))
            .cloned()
            .unwrap();
        assert_eq!(row["symbol"], "XEQT");
        assert_eq!(row["updated_at"], SERVER_STAMP);
    }

    #[test]
    fn an_unwatch_is_local_first_and_leaves_a_tombstone() {
        let (core, fake, mut session) = row_core();
        core.invest().watch("XEQT", "etf").unwrap();
        let id = only_row_op(&core).row_id;
        core.invest().push_row_sync(&mut session).unwrap();

        core.invest().unwatch(&id).unwrap();
        assert!(!core.db().watching("etf", "XEQT").unwrap());
        let op = only_row_op(&core);
        assert_eq!(op.op, "delete");

        let (pushed, _) = core.invest().push_row_sync(&mut session).unwrap();
        assert_eq!(pushed, 1);
        assert!(
            !fake
                .rows
                .lock()
                .unwrap()
                .contains_key(&("invest_watchlist".into(), id.clone()))
        );
        assert_eq!(
            fake.tombs
                .lock()
                .unwrap()
                .get(&("invest_watchlist".into(), id))
                .cloned(),
            Some(SERVER_STAMP.into())
        );
    }

    #[test]
    fn server_rows_are_never_compared_with_the_device_clock() {
        let (core, fake, mut session) = row_core();
        core.invest().watch("XEQT", "etf").unwrap();
        let op = only_row_op(&core);
        fake.rows.lock().unwrap().insert(
            ("invest_watchlist".into(), op.row_id.clone()),
            json!({
                "id": op.row_id,
                "asset_class": "etf",
                "symbol": "XEQT",
                "updated_at": "2999-01-01T00:00:00Z",
            }),
        );

        let (pushed, _) = core.invest().push_row_sync(&mut session).unwrap();
        assert_eq!(pushed, 1);
        assert_eq!(core.db().pending_row_ops().unwrap(), Vec::new());
        assert_eq!(fake.upserts.lock().unwrap().len(), 1);
    }
    #[test]
    fn ordered_writes_to_one_row_all_go_even_with_one_stamp() {
        let (core, fake, mut session) = row_core();
        let stamp = "2026-12-06T10:00:00Z";
        for symbol in ["XEQT", "XEQT.TO"] {
            crate::row_sync::enqueue(
                &core.db().conn,
                "invest_watchlist",
                "row-1",
                "upsert",
                &json!({
                    "id": "row-1",
                    "user_id": "user",
                    "asset_class": "etf",
                    "symbol": symbol,
                    "updated_at": stamp,
                }),
                stamp,
            )
            .unwrap();
        }

        let (pushed, _) = core.invest().push_row_sync(&mut session).unwrap();
        assert_eq!(pushed, 2);
        assert_eq!(fake.upserts.lock().unwrap().len(), 2);
        assert_eq!(
            fake.rows
                .lock()
                .unwrap()
                .get(&("invest_watchlist".into(), "row-1".into()))
                .cloned()
                .unwrap()["symbol"],
            "XEQT.TO"
        );
    }

    #[test]
    fn server_tombstones_are_never_compared_with_the_device_clock() {
        let (core, fake, mut session) = row_core();
        core.invest().watch("XEQT", "etf").unwrap();
        let op = only_row_op(&core);
        fake.tombs.lock().unwrap().insert(
            ("invest_watchlist".into(), op.row_id.clone()),
            "2999-01-01T00:00:00Z".into(),
        );

        let (pushed, _) = core.invest().push_row_sync(&mut session).unwrap();
        assert_eq!(pushed, 1);
        assert_eq!(fake.upserts.lock().unwrap().len(), 1);
        assert_eq!(core.db().pending_row_ops().unwrap(), Vec::new());
    }

    #[test]
    fn a_lost_response_retries_the_same_operation_without_applying_twice() {
        let (core, fake, mut session) = row_core();
        core.invest().watch("XEQT", "etf").unwrap();
        *fake.drop_next_response.lock().unwrap() = true;

        assert!(matches!(
            core.invest().push_row_sync(&mut session),
            Err(CoreError::Offline)
        ));
        assert_eq!(core.db().pending_row_ops().unwrap().len(), 1);
        assert_eq!(fake.upserts.lock().unwrap().len(), 1);

        let (pushed, _) = core.invest().push_row_sync(&mut session).unwrap();
        assert_eq!(pushed, 1);
        assert_eq!(fake.upserts.lock().unwrap().len(), 1);
        assert_eq!(core.db().pending_row_ops().unwrap(), Vec::new());
    }

    #[test]
    fn a_refusal_stays_but_does_not_block_an_independent_row() {
        let (core, fake, mut session) = row_core();
        core.invest().watch("XEQT", "etf").unwrap();
        core.invest().watch("VFV", "etf").unwrap();
        *fake.fail_next_upsert.lock().unwrap() = Some(CoreError::Rejected("forbidden".into()));

        let (pushed, rejected) = core.invest().push_row_sync(&mut session).unwrap();
        assert_eq!((pushed, rejected), (1, 1));
        assert_eq!(core.db().pending_row_ops().unwrap(), Vec::new());
        let left: Vec<(String, String)> = core
            .db()
            .conn
            .prepare("SELECT state, error FROM row_outbox")
            .unwrap()
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))
            .unwrap()
            .map(|r| r.unwrap())
            .collect();
        assert_eq!(left, [("rejected".into(), "forbidden".into())]);
        assert_eq!(fake.rows.lock().unwrap().len(), 1);
        let refused = core.invest().rejected_row_writes().unwrap();
        assert_eq!(refused.len(), 1);
        assert_eq!(refused[0].error, "forbidden");
        core.invest()
            .dismiss_rejected_row_write(refused[0].seq)
            .unwrap();
        assert_eq!(core.invest().rejected_row_writes().unwrap(), Vec::new());
    }

    #[test]
    fn a_scenario_is_local_first_and_carries_its_whole_row() {
        let (core, fake, mut session) = row_core();
        core.invest()
            .save_scenario(
                "Oil up",
                &[Shock {
                    symbol: "XEG".into(),
                    pct: "10".into(),
                    fx: false,
                }],
            )
            .unwrap();
        let op = only_row_op(&core);
        assert_eq!(op.table, "invest_stress_scenarios");

        let (pushed, _) = core.invest().push_row_sync(&mut session).unwrap();
        assert_eq!(pushed, 1);
        let row = fake
            .rows
            .lock()
            .unwrap()
            .get(&("invest_stress_scenarios".into(), op.row_id))
            .cloned()
            .unwrap();
        assert_eq!(row["name"], "Oil up");
        assert_eq!(row["shocks"][0]["match"], "XEG");
        assert_eq!(row["shocks"][0]["kind"], "price");
    }
    #[test]
    fn a_scenario_keeps_member_decimal_precision_on_the_wire() {
        let (core, fake, mut session) = row_core();
        let pct = "10.123456789012345678901234567";
        core.invest()
            .save_scenario(
                "Exact shock",
                &[Shock {
                    symbol: "XEG".into(),
                    pct: pct.into(),
                    fx: false,
                }],
            )
            .unwrap();
        let op = only_row_op(&core);
        core.invest().push_row_sync(&mut session).unwrap();
        let row = fake
            .rows
            .lock()
            .unwrap()
            .get(&("invest_stress_scenarios".into(), op.row_id))
            .cloned()
            .unwrap();
        assert_eq!(row["shocks"][0]["pct"], serde_json::json!(pct));
    }

    #[test]
    fn a_recurring_contribution_is_local_first_and_replays_whole() {
        let (core, fake, mut session) = row_core();
        {
            let mut db = core.db();
            db.replace_server_rows(
                &[crate::ledger::ServerAccount {
                    id: "acc".into(),
                    name: "TFSA".into(),
                    kind: "external".into(),
                    base_currency: "CAD".into(),
                    cash_balance: "0.00".into(),
                    status: "active".into(),
                }],
                &[],
            )
            .unwrap();
        }
        core.invest()
            .save_recurring(&RecurringInput {
                id: None,
                account_id: "acc".into(),
                amount: "100.00".into(),
                cadence: "monthly".into(),
                next_run_on: Some("2026-12-15".into()),
                enabled: true,
            })
            .unwrap();
        let op = only_row_op(&core);
        assert_eq!(op.table, "invest_recurring_contributions");
        let body: Value = serde_json::from_str(&op.body).unwrap();
        assert_eq!(body["next_run_on"], "2026-12-15");
        assert_eq!(body["anchor_day"], 15);

        let (pushed, _) = core.invest().push_row_sync(&mut session).unwrap();
        assert_eq!(pushed, 1);
        let row = fake
            .rows
            .lock()
            .unwrap()
            .get(&("invest_recurring_contributions".into(), op.row_id.clone()))
            .cloned()
            .unwrap();
        assert_eq!(row["amount"], "100.00");
        assert_eq!(row["cadence"], "monthly");

        core.invest()
            .save_recurring(&RecurringInput {
                id: Some(op.row_id.clone()),
                account_id: "acc".into(),
                amount: "125.00".into(),
                cadence: "monthly".into(),
                next_run_on: None,
                enabled: false,
            })
            .unwrap();
        let op = only_row_op(&core);
        let body: Value = serde_json::from_str(&op.body).unwrap();
        assert_eq!(body["next_run_on"], "2026-12-15");
        assert_eq!(body["anchor_day"], 15);
        assert_eq!(body["enabled"], false);
    }
}

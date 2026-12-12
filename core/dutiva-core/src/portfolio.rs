//! The portfolio as the device sees it (Invest; phase 1 of
//! `docs/plans/invest-native.md`): holdings marked at the last prices, the
//! server's daily value of the whole book and its trend, the market index
//! over the same days, and what changed overnight.
//!
//! The rules are the web app's (`markBook` in the Invest repo's
//! `src/data/bookkeeping.ts`), ported so every client marks the book the
//! same way:
//! - a holding is priced by its feed price, else its last recorded price,
//!   else what was paid for it (the holder's own mark wins over the feed's
//!   for the same instrument);
//! - a feed price is in the feed's currency, not the holding's;
//! - every conversion runs through one path: the stored rate, or the
//!   inverse of the opposite one. With no rate there is no converted
//!   amount and no total: the book never adds a guess;
//! - cash and holdings in archived accounts are left out;
//! - "what was paid" is said only when every holding's cost converts;
//! - holdings keep fixed ticker order: market moves never rearrange them
//!   (ADR-0038).
//!
//! The device never writes a verdict: the daily value of the book
//! (`invest_book_snapshots`) and the overnight insights (`invest_signals`)
//! are the server's, read as they are. Changes are said in percent with
//! one decimal, and anything under 0.05 % reads as no change (D20, D21 in
//! the Invest repo's `docs/EXPERIENCE.md`).

use std::collections::HashMap;
use std::str::FromStr;

use rusqlite::{OptionalExtension, params};
use rust_decimal::{Decimal, RoundingStrategy};
use serde::Deserialize;
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;

use crate::error::Result;
use crate::ledger::InvestCoreRef;
use crate::money::{parse_server_decimal, to_wire};
use crate::store::Store;

pub use dutiva_types::invest::{OvernightItem, TrendPoint};

/// The market index the trend is compared with, in words (D21).
pub const INDEX_SYMBOL: &str = "XEQT.TO";

/// Daily values and index closes the device keeps (over a year of
/// trading days).
pub(crate) const MARKS_KEPT: u32 = 400;

/// What changed overnight: at most five, never a feed.
pub(crate) const OVERNIGHT_KEPT: u32 = 5;

const READ_AT: &str = "portfolio.read_at";

/// The base currency when there is no active account.
const DEFAULT_BASE: &str = "CAD";

// ── what the server sends ─────────────────────────────────────────────

/// One holding (`invest_positions`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerPosition {
    /// Server id.
    pub id: String,
    /// The account it sits in.
    pub account_id: String,
    /// `equity`, `etf`, `crypto`, `bond`, `cash` or `other`.
    pub asset_class: String,
    /// Ticker.
    pub symbol: String,
    /// Units held, exact.
    pub quantity: String,
    /// Average cost per unit, in `currency`.
    pub avg_cost: String,
    /// The holding's own currency.
    pub currency: String,
    /// The share the holder aims for, in percent.
    pub target_weight_pct: Option<String>,
    /// The last price recorded on the holding (a fill), in `currency`.
    pub last_price: Option<String>,
}

/// One price (`invest_market_snapshots`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerPriceMark {
    /// As on the holding.
    pub asset_class: String,
    /// Ticker.
    pub symbol: String,
    /// The feed's name, or `manual` for the holder's own mark.
    pub source: String,
    /// Price per unit.
    pub price: String,
    /// The feed's quote currency (`fundamentals->>currency`), when it said.
    pub currency: Option<String>,
    /// The company or fund's name.
    pub quote_name: Option<String>,
    /// RFC 3339.
    pub as_of: String,
}

/// One exchange rate (`fx_rates`): one `from` buys `rate` of `to`.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerFxRate {
    /// ISO code.
    pub from_ccy: String,
    /// ISO code.
    pub to_ccy: String,
    /// Exact.
    pub rate: String,
    /// RFC 3339.
    pub as_of: String,
}

/// The whole book's value on one day (`invest_book_snapshots`, no account).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerBookMark {
    /// `YYYY-MM-DD`.
    pub mark_date: String,
    /// Exact.
    pub value: String,
    /// ISO code.
    pub currency: String,
}

/// The market index's close on one day (`invest_benchmark_marks`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerIndexMark {
    /// `YYYY-MM-DD`.
    pub mark_date: String,
    /// Exact.
    pub close: String,
}

/// One new insight from the daily check (`invest_signals`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerInsight {
    /// Server id.
    pub id: String,
    /// English title.
    pub title: String,
    /// English text.
    pub body: Option<String>,
    /// French title.
    pub title_fr: Option<String>,
    /// French text.
    pub body_fr: Option<String>,
    /// RFC 3339.
    pub created_at: String,
}

/// Everything one sync reads for the portfolio.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ServerPortfolio {
    /// Every holding.
    pub positions: Vec<ServerPosition>,
    /// Prices for the symbols held.
    pub prices: Vec<ServerPriceMark>,
    /// Every stored rate.
    pub fx: Vec<ServerFxRate>,
    /// The whole book's daily values, oldest first.
    pub book: Vec<ServerBookMark>,
    /// [`INDEX_SYMBOL`]'s closes, oldest first.
    pub index: Vec<ServerIndexMark>,
    /// New insights, newest first.
    pub overnight: Vec<ServerInsight>,
}

// ── what the screens read ─────────────────────────────────────────────

/// A change said in words: which way, and by how much.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Change {
    /// `up`, `down` or `flat` (under 0.05 %).
    pub direction: String,
    /// The size of the change in percent, one decimal, never signed.
    pub pct: String,
}

/// One holding, marked.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HoldingView {
    /// Server id.
    pub id: String,
    /// The account it sits in.
    pub account_id: String,
    /// That account's name.
    pub account_name: String,
    /// Ticker.
    pub symbol: String,
    /// The company or fund's name; the ticker when the feed has none.
    pub name: String,
    /// As on the server.
    pub asset_class: String,
    /// Units held, exact.
    pub quantity: String,
    /// What it is worth in the base currency, two decimals; none without
    /// a rate.
    pub value: Option<String>,
    /// What was paid for it in the base currency, two decimals; none without
    /// a rate.
    pub cost: Option<String>,
    /// Value less what was paid, signed, in the base currency.
    pub gain: Option<String>,
    /// The gain against what was paid.
    pub gain_change: Option<Change>,
    /// Its share of the whole book (cash included), percent, one decimal.
    pub share_pct: Option<String>,
    /// The share the holder aims for, as they set it.
    pub target_pct: Option<String>,
    /// Where the price came from: `snapshot`, `last_price` or `avg_cost`.
    pub price_source: String,
}

/// The book, marked.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PortfolioView {
    /// Every amount below is in this currency.
    pub base_currency: String,
    /// Holdings plus cash; none when any part has no rate.
    pub total: Option<String>,
    /// Holdings alone.
    pub holdings_value: Option<String>,
    /// Cash across active accounts.
    pub cash: Option<String>,
    /// What the holdings cost, when every cost converts.
    pub paid: Option<String>,
    /// The holdings against what was paid.
    pub vs_paid: Option<Change>,
    /// Alphabetical by ticker, so market moves never rearrange the list.
    pub holdings: Vec<HoldingView>,
    /// Symbols with no price at all, valued at what was paid.
    pub unpriced: Vec<String>,
    /// Currencies with no rate to the base currency.
    pub unconverted: Vec<String>,
    /// The newest price used, RFC 3339.
    pub prices_at: Option<String>,
    /// When this device last read the portfolio; none before the first
    /// sync.
    pub read_at: Option<String>,
}

/// The whole book's value over the daily checks.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ValueTrend {
    /// The latest value's currency; none before the first daily check.
    pub currency: Option<String>,
    /// The latest daily value.
    pub latest: Option<String>,
    /// Its day.
    pub latest_day: Option<String>,
    /// The latest value against the one before (Today, D20).
    pub since_last: Option<Change>,
    /// The last days asked for, oldest first.
    pub points: Vec<TrendPoint>,
    /// The first point against the last.
    pub over: Option<Change>,
    /// The market index over the same days.
    pub index: Option<Change>,
    /// Which index.
    pub index_symbol: String,
}

// ── the rules ─────────────────────────────────────────────────────────

fn dec(s: &str) -> Option<Decimal> {
    Decimal::from_str(s.trim()).ok()
}

fn money(v: Decimal) -> String {
    to_wire(v.round_dp_with_strategy(2, RoundingStrategy::MidpointAwayFromZero))
}

fn pct(v: Decimal) -> String {
    let mut r = v.round_dp_with_strategy(1, RoundingStrategy::MidpointAwayFromZero);
    r.rescale(1);
    r.to_string()
}

/// `to` against `from`, in words; none when `from` is zero.
fn change(from: Decimal, to: Decimal) -> Option<Change> {
    if from.is_zero() {
        return None;
    }
    let p = to
        .checked_sub(from)?
        .checked_div(from)?
        .checked_mul(Decimal::ONE_HUNDRED)?;
    let direction = if p.abs() < Decimal::new(5, 2) {
        "flat"
    } else if p.is_sign_positive() {
        "up"
    } else {
        "down"
    };
    Some(Change {
        direction: direction.into(),
        pct: pct(p.abs()),
    })
}

/// The one conversion path: a stored rate, else the inverse of the
/// opposite one. A zero, negative or malformed rate is no rate.
struct Rates(HashMap<(String, String), Decimal>);

impl Rates {
    fn rate(&self, from: &str, to: &str) -> Option<Decimal> {
        if from == to {
            return Some(Decimal::ONE);
        }
        if let Some(r) = self.0.get(&(from.into(), to.into())) {
            return Some(*r);
        }
        let inverse = self.0.get(&(to.into(), from.into()))?;
        Decimal::ONE.checked_div(*inverse)
    }

    fn convert(&self, amount: Decimal, from: &str, to: &str) -> Option<Decimal> {
        amount.checked_mul(self.rate(from, to)?)
    }
}

struct Account {
    id: String,
    name: String,
    base_currency: String,
    cash: String,
    active: bool,
}

/// Adds `part` to a running total; a missing part makes the total
/// unknown. False when the part was missing.
fn add_to(total: &mut Option<Decimal>, part: Option<Decimal>) -> bool {
    if let Some(v) = part {
        *total = total.and_then(|t| t.checked_add(v));
        true
    } else {
        *total = None;
        false
    }
}

/// The price row each instrument is marked by: the holder's own mark
/// wins over a feed's for the same instrument.
fn price_index(prices: &[ServerPriceMark]) -> HashMap<(&str, &str), &ServerPriceMark> {
    let mut by_key: HashMap<(&str, &str), &ServerPriceMark> = HashMap::new();
    for p in prices {
        let key = (p.asset_class.as_str(), p.symbol.as_str());
        let keep_manual = by_key
            .get(&key)
            .is_some_and(|prev| prev.source == "manual" && p.source != "manual");
        if !keep_manual {
            by_key.insert(key, p);
        }
    }
    by_key
}

/// A holding's price, the currency it is in, and where it came from: the
/// feed's price (in the feed's currency), else the last recorded price,
/// else what was paid.
fn price_of<'a>(
    p: &'a ServerPosition,
    snap: Option<(&'a ServerPriceMark, Decimal)>,
    avg: Decimal,
) -> (Decimal, &'a str, &'static str) {
    if let Some((s, price)) = snap {
        let ccy = s
            .currency
            .as_deref()
            .filter(|c| !c.is_empty())
            .unwrap_or(&p.currency);
        return (price, ccy, "snapshot");
    }
    let last = p
        .last_price
        .as_deref()
        .and_then(dec)
        .filter(|v| *v > Decimal::ZERO);
    if let Some(price) = last {
        (price, &p.currency, "last_price")
    } else {
        (avg, &p.currency, "avg_cost")
    }
}

/// One holding as the screens show it, before its share is known.
fn holding_view(
    p: &ServerPosition,
    account_name: &str,
    quote_name: Option<&str>,
    value: Option<Decimal>,
    cost: Option<Decimal>,
    source: &str,
) -> HoldingView {
    let gain = value.zip(cost).and_then(|(v, c)| v.checked_sub(c));
    let gain_change = value
        .zip(cost)
        .filter(|(_, c)| *c > Decimal::ZERO)
        .and_then(|(v, c)| change(c, v));
    let name = quote_name
        .filter(|n| !n.trim().is_empty())
        .unwrap_or(&p.symbol)
        .to_string();
    HoldingView {
        id: p.id.clone(),
        account_id: p.account_id.clone(),
        account_name: account_name.to_string(),
        symbol: p.symbol.clone(),
        name,
        asset_class: p.asset_class.clone(),
        quantity: p.quantity.trim().to_string(),
        value: value.map(money),
        cost: cost.map(money),
        gain: gain.map(money),
        gain_change,
        share_pct: None,
        target_pct: p.target_weight_pct.clone(),
        price_source: source.into(),
    }
}

/// "What if prices moved?" shocks (the Invest repo's
/// `src/data/stressTest.ts`, `replayStress`): each `(match, pct, fx)` moves
/// every holding whose symbol matches (`ALL` matches every one) by `pct`
/// percent; an `fx` shock is a move of the base currency, so a foreign
/// holding is divided by `1 + pct/100`, and foreign cash takes the `ALL`
/// one. Shocks on the same holding add up. None: the book as it is.
#[derive(Debug, Clone, Default)]
pub(crate) struct Shocks(pub(crate) Vec<(String, Decimal, bool)>);

impl Shocks {
    fn pct(&self, symbol: &str, fx: bool) -> Decimal {
        self.0
            .iter()
            .filter(|(m, _, k)| *k == fx && (m == "ALL" || m.eq_ignore_ascii_case(symbol)))
            .fold(Decimal::ZERO, |t, (_, p, _)| t + *p)
    }

    fn all_fx(&self) -> Decimal {
        self.0
            .iter()
            .filter(|(m, _, k)| *k && m == "ALL")
            .fold(Decimal::ZERO, |t, (_, p, _)| t + *p)
    }

    /// `1 + pct/100`, floored at zero: a shock can wipe a value out but
    /// never flip its sign.
    fn factor(pct: Decimal) -> Decimal {
        if pct <= -Decimal::ONE_HUNDRED {
            return Decimal::ZERO;
        }
        Decimal::ONE + pct / Decimal::ONE_HUNDRED
    }

    /// A foreign leg under a base-currency move; none for a -100 % move,
    /// which has no finite answer.
    fn fx_divide(value: Decimal, pct: Decimal) -> Option<Decimal> {
        if pct.is_zero() {
            return Some(value);
        }
        let f = Self::factor(pct);
        if f.is_zero() {
            None
        } else {
            value.checked_div(f)
        }
    }
}

/// Marks the book from the device's copy of the server's rows, under
/// `shocks` (none for the book as it is).
#[allow(clippy::too_many_lines)]
fn mark_book(
    accounts: &[Account],
    positions: &[ServerPosition],
    prices: &[ServerPriceMark],
    rates: &Rates,
    shocks: &Shocks,
) -> PortfolioView {
    let base = accounts
        .iter()
        .find(|a| a.active)
        .map_or(DEFAULT_BASE, |a| a.base_currency.as_str())
        .to_string();
    let mut unconverted: Vec<String> = Vec::new();
    let mut missing = |ccy: &str| {
        if !unconverted.iter().any(|c| c == ccy) {
            unconverted.push(ccy.to_string());
        }
    };

    let mut cash = Some(Decimal::ZERO);
    for a in accounts.iter().filter(|a| a.active) {
        let leg = dec(&a.cash)
            .and_then(|c| rates.convert(c, &a.base_currency, &base))
            .and_then(|v| {
                if a.base_currency == base {
                    Some(v)
                } else {
                    Shocks::fx_divide(v, shocks.all_fx())
                }
            });
        if !add_to(&mut cash, leg) {
            missing(&a.base_currency);
        }
    }

    let by_key = price_index(prices);
    let mut unpriced = Vec::new();
    let mut prices_at: Option<String> = None;
    let mut holdings_value = Some(Decimal::ZERO);
    let mut paid = Some(Decimal::ZERO);
    let mut rows: Vec<(HoldingView, Option<Decimal>)> = Vec::new();
    for p in positions {
        let Some(account) = accounts.iter().find(|a| a.id == p.account_id && a.active) else {
            continue;
        };
        let (Some(qty), Some(avg)) = (dec(&p.quantity), dec(&p.avg_cost)) else {
            continue;
        };
        let snap = by_key
            .get(&(p.asset_class.as_str(), p.symbol.as_str()))
            .and_then(|s| dec(&s.price).map(|price| (*s, price)));
        let (mark, mark_ccy, source) = price_of(p, snap, avg);
        let mark = mark * Shocks::factor(shocks.pct(&p.symbol, false));
        if let Some((s, _)) = snap
            && prices_at.as_deref().is_none_or(|at| s.as_of.as_str() > at)
        {
            prices_at = Some(s.as_of.clone());
        }
        if source == "avg_cost" {
            unpriced.push(p.symbol.clone());
        }
        let value = qty
            .checked_mul(mark)
            .and_then(|v| rates.convert(v, mark_ccy, &base))
            .and_then(|v| {
                if mark_ccy == base {
                    Some(v)
                } else {
                    Shocks::fx_divide(v, shocks.pct(&p.symbol, true))
                }
            });
        let cost = qty
            .checked_mul(avg)
            .and_then(|v| rates.convert(v, &p.currency, &base));
        if !add_to(&mut holdings_value, value) {
            missing(mark_ccy);
        }
        if !add_to(&mut paid, cost) {
            missing(&p.currency);
        }
        let quote_name = snap.and_then(|(s, _)| s.quote_name.as_deref());
        rows.push((
            holding_view(p, &account.name, quote_name, value, cost, source),
            value,
        ));
    }

    let total = holdings_value.zip(cash).and_then(|(h, c)| h.checked_add(c));
    if let Some(t) = total.filter(|t| *t > Decimal::ZERO) {
        for (h, v) in &mut rows {
            h.share_pct = v
                .and_then(|v| v.checked_div(t))
                .and_then(|s| s.checked_mul(Decimal::ONE_HUNDRED))
                .map(pct);
        }
    }
    unpriced.sort();
    unconverted.sort();

    // Alphabetical by ticker: consistent sorting whose order never moves
    // with market fluctuations. Repeated tickers stay grouped by account.
    rows.sort_by(|(a, _), (b, _)| {
        a.symbol
            .cmp(&b.symbol)
            .then_with(|| a.account_name.cmp(&b.account_name))
            .then_with(|| a.id.cmp(&b.id))
    });

    let paid = paid.filter(|_| !rows.is_empty());
    let vs_paid = paid
        .zip(holdings_value)
        .filter(|(p, _)| *p > Decimal::ZERO)
        .and_then(|(p, h)| change(p, h));
    PortfolioView {
        base_currency: base,
        total: total.map(money),
        holdings_value: holdings_value.map(money),
        cash: cash.map(money),
        paid: paid.map(money),
        vs_paid,
        holdings: rows.into_iter().map(|(h, _)| h).collect(),
        unpriced,
        unconverted,
        prices_at,
        read_at: None,
    }
}

fn now() -> String {
    OffsetDateTime::now_utc()
        .format(&Rfc3339)
        .unwrap_or_default()
}

impl Store {
    /// Replaces the device's copy of the portfolio with what the server
    /// sent, in one step.
    pub(crate) fn replace_portfolio(&mut self, p: &ServerPortfolio) -> Result<()> {
        // A number that is not a number fails the whole read: the old copy
        // stays.
        for v in p
            .positions
            .iter()
            .flat_map(|x| {
                [Some(&x.quantity), Some(&x.avg_cost), x.last_price.as_ref()]
                    .into_iter()
                    .flatten()
            })
            .chain(p.prices.iter().map(|x| &x.price))
            .chain(p.fx.iter().map(|x| &x.rate))
            .chain(p.book.iter().map(|x| &x.value))
            .chain(p.index.iter().map(|x| &x.close))
        {
            parse_server_decimal(v)?;
        }
        let tx = self.conn.transaction()?;
        tx.execute_batch(
            "DELETE FROM positions; DELETE FROM price_marks; DELETE FROM fx_rates;
             DELETE FROM book_marks; DELETE FROM index_marks; DELETE FROM overnight;",
        )?;
        {
            let mut ins = tx.prepare(
                "INSERT INTO positions (id, account_id, asset_class, symbol, quantity, avg_cost,
                   currency, target_weight_pct, last_price)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
            )?;
            for x in &p.positions {
                ins.execute(params![
                    x.id,
                    x.account_id,
                    x.asset_class,
                    x.symbol,
                    x.quantity,
                    x.avg_cost,
                    x.currency,
                    x.target_weight_pct,
                    x.last_price
                ])?;
            }
            let mut ins = tx.prepare(
                "INSERT OR REPLACE INTO price_marks
                   (asset_class, symbol, source, price, currency, quote_name, as_of)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            )?;
            for x in &p.prices {
                ins.execute(params![
                    x.asset_class,
                    x.symbol,
                    x.source,
                    x.price,
                    x.currency,
                    x.quote_name,
                    x.as_of
                ])?;
            }
            let mut ins = tx.prepare(
                "INSERT OR REPLACE INTO fx_rates (from_ccy, to_ccy, rate, as_of)
                 VALUES (?1, ?2, ?3, ?4)",
            )?;
            for x in &p.fx {
                ins.execute(params![x.from_ccy, x.to_ccy, x.rate, x.as_of])?;
            }
            let mut ins = tx.prepare(
                "INSERT OR REPLACE INTO book_marks (mark_date, value, currency)
                 VALUES (?1, ?2, ?3)",
            )?;
            for x in &p.book {
                ins.execute(params![x.mark_date, x.value, x.currency])?;
            }
            let mut ins = tx.prepare(
                "INSERT OR REPLACE INTO index_marks (symbol, mark_date, close)
                 VALUES (?1, ?2, ?3)",
            )?;
            for x in &p.index {
                ins.execute(params![INDEX_SYMBOL, x.mark_date, x.close])?;
            }
            let mut ins = tx.prepare(
                "INSERT OR REPLACE INTO overnight (id, title, body, title_fr, body_fr, created_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            )?;
            for x in p.overnight.iter().take(OVERNIGHT_KEPT as usize) {
                ins.execute(params![
                    x.id,
                    x.title,
                    x.body,
                    x.title_fr,
                    x.body_fr,
                    x.created_at
                ])?;
            }
        }
        tx.execute(
            "INSERT INTO meta (key, value) VALUES (?1, ?2)
             ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![READ_AT, now()],
        )?;
        tx.commit()?;
        Ok(())
    }

    fn portfolio(&self) -> Result<PortfolioView> {
        let mut view = self.portfolio_under(&Shocks::default())?;
        view.read_at = self.meta_get(READ_AT)?;
        Ok(view)
    }

    /// The book marked under `shocks`, from the device's copy.
    pub(crate) fn portfolio_under(&self, shocks: &Shocks) -> Result<PortfolioView> {
        let accounts = self
            .conn
            .prepare(
                "SELECT id, name, base_currency, cash_balance, status FROM accounts ORDER BY rowid",
            )?
            .query_map([], |r| {
                Ok(Account {
                    id: r.get(0)?,
                    name: r.get(1)?,
                    base_currency: r.get(2)?,
                    cash: r.get(3)?,
                    active: r.get::<_, String>(4)? == "active",
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let positions = self
            .conn
            .prepare(
                "SELECT id, account_id, asset_class, symbol, quantity, avg_cost, currency,
                   target_weight_pct, last_price FROM positions ORDER BY rowid",
            )?
            .query_map([], |r| {
                Ok(ServerPosition {
                    id: r.get(0)?,
                    account_id: r.get(1)?,
                    asset_class: r.get(2)?,
                    symbol: r.get(3)?,
                    quantity: r.get(4)?,
                    avg_cost: r.get(5)?,
                    currency: r.get(6)?,
                    target_weight_pct: r.get(7)?,
                    last_price: r.get(8)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let prices = self
            .conn
            .prepare(
                "SELECT asset_class, symbol, source, price, currency, quote_name, as_of
                 FROM price_marks ORDER BY rowid",
            )?
            .query_map([], |r| {
                Ok(ServerPriceMark {
                    asset_class: r.get(0)?,
                    symbol: r.get(1)?,
                    source: r.get(2)?,
                    price: r.get(3)?,
                    currency: r.get(4)?,
                    quote_name: r.get(5)?,
                    as_of: r.get(6)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let mut rates = HashMap::new();
        let mut stmt = self
            .conn
            .prepare("SELECT from_ccy, to_ccy, rate FROM fx_rates")?;
        let rows = stmt.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
            ))
        })?;
        for row in rows {
            let (from, to, rate) = row?;
            if let Some(r) = dec(&rate).filter(|r| *r > Decimal::ZERO) {
                rates.insert((from, to), r);
            }
        }
        Ok(mark_book(
            &accounts,
            &positions,
            &prices,
            &Rates(rates),
            shocks,
        ))
    }

    fn value_trend(&self, days: u32) -> Result<ValueTrend> {
        let days = days.clamp(2, MARKS_KEPT);
        let mut points: Vec<(TrendPoint, String)> = self
            .conn
            .prepare(
                "SELECT mark_date, value, currency FROM book_marks
                 ORDER BY mark_date DESC LIMIT ?1",
            )?
            .query_map([days], |r| {
                Ok((
                    TrendPoint {
                        day: r.get(0)?,
                        value: r.get(1)?,
                    },
                    r.get::<_, String>(2)?,
                ))
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        points.reverse();
        let value = |p: &TrendPoint| dec(&p.value);
        let last = points.last();
        let since_last = match points.as_slice() {
            [.., (a, _), (b, _)] => value(a).zip(value(b)).and_then(|(a, b)| change(a, b)),
            _ => None,
        };
        let over = match points.as_slice() {
            [(a, _), .., (b, _)] => value(a).zip(value(b)).and_then(|(a, b)| change(a, b)),
            _ => None,
        };
        // The index over the same days, never a second line (D21). Both
        // endpoint days must have a mark: the first available row inside a
        // shorter history is a different period, not a partial answer.
        let index = match points.as_slice() {
            [(first, _), .., (last, _)] => {
                let (a, b) = {
                    let mut stmt = self.conn.prepare(
                        "SELECT close FROM index_marks
                         WHERE symbol = ?1 AND mark_date = ?2",
                    )?;
                    let a = stmt
                        .query_row(params![INDEX_SYMBOL, first.day], |r| r.get::<_, String>(0))
                        .optional()?;
                    let b = stmt
                        .query_row(params![INDEX_SYMBOL, last.day], |r| r.get::<_, String>(0))
                        .optional()?;
                    (a, b)
                };
                match (a, b) {
                    (Some(a), Some(b)) => dec(&a).zip(dec(&b)).and_then(|(a, b)| change(a, b)),
                    _ => None,
                }
            }
            _ => None,
        };
        Ok(ValueTrend {
            currency: last.map(|(_, c)| c.clone()),
            latest: last.map(|(p, _)| p.value.clone()),
            latest_day: last.map(|(p, _)| p.day.clone()),
            since_last,
            over,
            index,
            index_symbol: INDEX_SYMBOL.into(),
            points: points.into_iter().map(|(p, _)| p).collect(),
        })
    }

    fn overnight(&self, lang: &str) -> Result<Vec<OvernightItem>> {
        let french = lang == "fr";
        let rows = self
            .conn
            .prepare(
                "SELECT id, title, body, title_fr, body_fr FROM overnight
                 ORDER BY created_at DESC, id LIMIT ?1",
            )?
            .query_map([OVERNIGHT_KEPT], |r| {
                let id: String = r.get(0)?;
                let title: String = r.get(1)?;
                let body: Option<String> = r.get(2)?;
                let title_fr: Option<String> = r.get(3)?;
                let body_fr: Option<String> = r.get(4)?;
                let english = body.filter(|b| !b.trim().is_empty()).unwrap_or(title);
                let text = if french {
                    body_fr
                        .or(title_fr)
                        .filter(|t| !t.trim().is_empty())
                        .unwrap_or(english)
                } else {
                    english
                };
                Ok(OvernightItem { id, text })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl InvestCoreRef<'_> {
    /// Reads the portfolio whole and replaces the device's copy (a step
    /// of Invest's sync). A failed read keeps the last copy.
    pub(crate) fn read_portfolio(&self, session: &crate::remote::Session) -> Result<()> {
        let portfolio = self
            .remote
            .fetch_portfolio(&session.access_token, MARKS_KEPT)?;
        self.db().replace_portfolio(&portfolio)
    }

    /// The book marked at the last prices the device read: the total,
    /// holdings and cash, what the holdings cost, and every holding.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn portfolio(&self) -> Result<PortfolioView> {
        self.db().portfolio()
    }

    /// The whole book's value over the last `days` daily checks (2 to
    /// 400), the latest against the one before, and the market index over
    /// the same days.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn value_trend(&self, days: u32) -> Result<ValueTrend> {
        self.db().value_trend(days)
    }

    /// What changed overnight, in `lang` (`en` or `fr`): the daily check's
    /// new insights, at most five.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn overnight(&self, lang: &str) -> Result<Vec<OvernightItem>> {
        self.db().overnight(lang)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ledger::{ServerAccount, ServerCashEvent};

    fn account(id: &str, name: &str, ccy: &str, cash: &str, status: &str) -> ServerAccount {
        ServerAccount {
            id: id.into(),
            name: name.into(),
            kind: "external".into(),
            base_currency: ccy.into(),
            cash_balance: cash.into(),
            status: status.into(),
        }
    }

    fn position(
        id: &str,
        acct: &str,
        symbol: &str,
        qty: &str,
        cost: &str,
        ccy: &str,
    ) -> ServerPosition {
        ServerPosition {
            id: id.into(),
            account_id: acct.into(),
            asset_class: "etf".into(),
            symbol: symbol.into(),
            quantity: qty.into(),
            avg_cost: cost.into(),
            currency: ccy.into(),
            target_weight_pct: None,
            last_price: None,
        }
    }

    fn price(symbol: &str, source: &str, price: &str, ccy: Option<&str>) -> ServerPriceMark {
        ServerPriceMark {
            asset_class: "etf".into(),
            symbol: symbol.into(),
            source: source.into(),
            price: price.into(),
            currency: ccy.map(Into::into),
            quote_name: Some(format!("{symbol} fund")),
            as_of: "2026-11-20T12:00:00Z".into(),
        }
    }

    fn fx(from: &str, to: &str, rate: &str) -> ServerFxRate {
        ServerFxRate {
            from_ccy: from.into(),
            to_ccy: to.into(),
            rate: rate.into(),
            as_of: "2026-11-20T12:00:00Z".into(),
        }
    }

    fn store(accounts: &[ServerAccount], p: &ServerPortfolio) -> Store {
        let mut s = Store::open_in_memory(&[6; 32]).unwrap();
        s.replace_server_rows(accounts, &[] as &[ServerCashEvent])
            .unwrap();
        s.replace_portfolio(p).unwrap();
        s
    }

    #[test]
    fn a_holding_is_priced_by_the_feed_then_its_last_price_then_what_was_paid() {
        let mut held = position("p3", "a1", "C", "4", "10", "CAD");
        held.last_price = Some("12".into());
        let p = ServerPortfolio {
            positions: vec![
                position("p1", "a1", "A", "10", "20", "CAD"),
                position("p2", "a1", "B", "5", "30", "CAD"),
                held,
            ],
            prices: vec![price("A", "yahoo", "25", Some("CAD"))],
            ..ServerPortfolio::default()
        };
        let s = store(&[account("a1", "TFSA", "CAD", "100", "active")], &p);
        let v = s.portfolio().unwrap();
        let by = |sym: &str| v.holdings.iter().find(|h| h.symbol == sym).unwrap();
        assert_eq!(by("A").value.as_deref(), Some("250.00"));
        assert_eq!(by("A").cost.as_deref(), Some("200.00"));
        assert_eq!(by("A").price_source, "snapshot");
        assert_eq!(by("A").name, "A fund");
        assert_eq!(by("C").value.as_deref(), Some("48.00"));
        assert_eq!(by("C").cost.as_deref(), Some("40.00"));
        assert_eq!(by("C").price_source, "last_price");
        assert_eq!(by("B").value.as_deref(), Some("150.00"));
        assert_eq!(by("B").price_source, "avg_cost");
        assert_eq!(by("B").name, "B");
        assert_eq!(v.unpriced, vec!["B".to_string()]);
        // 250 + 150 + 48 held, 100 cash.
        assert_eq!(v.holdings_value.as_deref(), Some("448.00"));
        assert_eq!(v.cash.as_deref(), Some("100.00"));
        assert_eq!(v.total.as_deref(), Some("548.00"));
        // Paid 200 + 150 + 40 = 390; 448 is up 14.9 %.
        assert_eq!(v.paid.as_deref(), Some("390.00"));
        let vs = v.vs_paid.unwrap();
        assert_eq!((vs.direction.as_str(), vs.pct.as_str()), ("up", "14.9"));
        // Alphabetical even though values differ: 250 of 548 is 45.6 %.
        assert_eq!(v.holdings[0].symbol, "A");
        assert_eq!(v.holdings[0].share_pct.as_deref(), Some("45.6"));
        assert_eq!(v.holdings[0].gain.as_deref(), Some("50.00"));
        let g = v.holdings[0].gain_change.clone().unwrap();
        assert_eq!((g.direction.as_str(), g.pct.as_str()), ("up", "25.0"));
        assert!(v.read_at.is_some() && s.meta_get(READ_AT).unwrap().is_some());
    }

    #[test]
    fn market_moves_do_not_rearrange_the_holdings() {
        let positions = vec![
            position("p2", "a1", "B", "5", "30", "CAD"),
            position("p1", "a1", "A", "10", "20", "CAD"),
        ];
        let first = ServerPortfolio {
            positions: positions.clone(),
            prices: vec![price("A", "yahoo", "25", Some("CAD"))],
            ..ServerPortfolio::default()
        };
        let mut s = store(&[account("a1", "TFSA", "CAD", "0", "active")], &first);
        assert_eq!(
            s.portfolio()
                .unwrap()
                .holdings
                .iter()
                .map(|h| h.symbol.as_str())
                .collect::<Vec<_>>(),
            vec!["A", "B"]
        );

        // B is now worth far more than A. The order still does not move.
        let later = ServerPortfolio {
            positions,
            prices: vec![
                price("A", "yahoo", "5", Some("CAD")),
                price("B", "yahoo", "100", Some("CAD")),
            ],
            ..ServerPortfolio::default()
        };
        s.replace_portfolio(&later).unwrap();
        assert_eq!(
            s.portfolio()
                .unwrap()
                .holdings
                .iter()
                .map(|h| h.symbol.as_str())
                .collect::<Vec<_>>(),
            vec!["A", "B"]
        );
    }

    #[test]
    fn the_holders_own_mark_wins_and_a_feed_price_is_in_the_feeds_currency() {
        let p = ServerPortfolio {
            positions: vec![
                position("p1", "a1", "A", "2", "10", "CAD"),
                position("p2", "a1", "BTC", "1", "50000", "CAD"),
            ],
            prices: vec![
                price("A", "manual", "11", None),
                price("A", "yahoo", "99", None),
                price("BTC", "coingecko", "60000", Some("USD")),
            ],
            // Only the opposite rate is stored: CAD→USD 0.8, so USD→CAD 1.25.
            fx: vec![fx("CAD", "USD", "0.8")],
            ..ServerPortfolio::default()
        };
        let s = store(&[account("a1", "TFSA", "CAD", "0", "active")], &p);
        let v = s.portfolio().unwrap();
        let by = |sym: &str| v.holdings.iter().find(|h| h.symbol == sym).unwrap();
        assert_eq!(by("A").value.as_deref(), Some("22.00"));
        assert_eq!(by("BTC").value.as_deref(), Some("75000.00"));
        assert_eq!(v.unconverted.len(), 0);
    }

    #[test]
    fn with_no_rate_there_is_no_total_and_the_currency_is_named() {
        let p = ServerPortfolio {
            positions: vec![
                position("p1", "a1", "A", "2", "10", "CAD"),
                position("p2", "a1", "SPY", "1", "500", "USD"),
            ],
            // A zero rate is no rate.
            fx: vec![fx("USD", "CAD", "0")],
            ..ServerPortfolio::default()
        };
        let s = store(&[account("a1", "TFSA", "CAD", "5", "active")], &p);
        let v = s.portfolio().unwrap();
        assert_eq!(v.total, None);
        assert_eq!(v.holdings_value, None);
        assert_eq!(v.paid, None);
        assert_eq!(v.vs_paid, None);
        assert_eq!(v.cash.as_deref(), Some("5.00"));
        assert_eq!(v.unconverted, vec!["USD".to_string()]);
        let spy = v.holdings.iter().find(|h| h.symbol == "SPY").unwrap();
        assert_eq!((spy.value.clone(), spy.share_pct.clone()), (None, None));
        // The holding with no value goes last.
        assert_eq!(v.holdings.last().unwrap().symbol, "SPY");
    }

    #[test]
    fn archived_accounts_are_left_out_and_the_first_active_one_sets_the_currency() {
        let p = ServerPortfolio {
            positions: vec![
                position("p1", "old", "A", "1", "10", "USD"),
                position("p2", "a1", "B", "1", "10", "USD"),
            ],
            ..ServerPortfolio::default()
        };
        let s = store(
            &[
                account("old", "Old", "CAD", "999", "archived"),
                account("a1", "US", "USD", "1", "active"),
            ],
            &p,
        );
        let v = s.portfolio().unwrap();
        assert_eq!(v.base_currency, "USD");
        assert_eq!(v.holdings.len(), 1);
        assert_eq!(v.total.as_deref(), Some("11.00"));
        assert_eq!(v.holdings[0].account_name, "US");
    }

    #[test]
    fn nothing_held_says_no_paid_line_and_an_empty_book_is_zero() {
        let s = store(
            &[account("a1", "TFSA", "CAD", "0", "active")],
            &ServerPortfolio::default(),
        );
        let v = s.portfolio().unwrap();
        assert_eq!(v.total.as_deref(), Some("0.00"));
        assert_eq!((v.paid, v.vs_paid), (None, None));
        assert_eq!(v.holdings.len(), 0);
    }

    fn mark(day: &str, value: &str) -> ServerBookMark {
        ServerBookMark {
            mark_date: day.into(),
            value: value.into(),
            currency: "CAD".into(),
        }
    }

    fn close(day: &str, v: &str) -> ServerIndexMark {
        ServerIndexMark {
            mark_date: day.into(),
            close: v.into(),
        }
    }

    #[test]
    fn the_trend_says_the_change_since_the_last_check_and_the_index_over_the_same_days() {
        let p = ServerPortfolio {
            book: vec![
                mark("2026-11-16", "1000"),
                mark("2026-11-17", "1100"),
                mark("2026-11-18", "1050"),
                mark("2026-11-19", "1200"),
                // Under 0.05 %: no change.
                mark("2026-11-20", "1200.40"),
            ],
            index: vec![
                close("2026-11-10", "1"),
                close("2026-11-17", "40"),
                close("2026-11-20", "38"),
            ],
            ..ServerPortfolio::default()
        };
        let s = store(&[], &p);
        let t = s.value_trend(4).unwrap();
        assert_eq!(t.points.len(), 4);
        assert_eq!(t.points[0].day, "2026-11-17");
        assert_eq!(t.latest.as_deref(), Some("1200.40"));
        assert_eq!(t.latest_day.as_deref(), Some("2026-11-20"));
        assert_eq!(t.currency.as_deref(), Some("CAD"));
        assert_eq!(t.since_last.unwrap().direction, "flat");
        let over = t.over.unwrap();
        assert_eq!((over.direction.as_str(), over.pct.as_str()), ("up", "9.1"));
        // From the 17th, not the index's oldest close.
        let index = t.index.unwrap();
        assert_eq!(
            (index.direction.as_str(), index.pct.as_str()),
            ("down", "5.0")
        );

        let one = store(
            &[],
            &ServerPortfolio {
                book: vec![mark("2026-11-20", "5")],
                ..ServerPortfolio::default()
            },
        );
        let t = one.value_trend(30).unwrap();
        assert_eq!(t.points.len(), 1);
        assert_eq!((t.since_last, t.over, t.index), (None, None, None));
        let none = store(&[], &ServerPortfolio::default())
            .value_trend(30)
            .unwrap();
        assert_eq!((none.latest, none.currency), (None, None));
    }

    #[test]
    fn the_index_is_absent_when_its_history_does_not_cover_the_same_days() {
        let p = ServerPortfolio {
            book: vec![mark("2026-11-17", "1000"), mark("2026-11-20", "1100")],
            index: vec![close("2026-11-20", "38")],
            ..ServerPortfolio::default()
        };
        assert_eq!(store(&[], &p).value_trend(30).unwrap().index, None);

        let p = ServerPortfolio {
            index: vec![close("2026-11-17", "40")],
            ..p
        };
        assert_eq!(store(&[], &p).value_trend(30).unwrap().index, None);
    }

    #[test]
    fn overnight_is_five_at_most_in_the_holders_language() {
        let insight = |id: &str, at: &str, fr: Option<&str>| ServerInsight {
            id: id.into(),
            title: format!("title {id}"),
            body: Some(format!("body {id}")),
            title_fr: None,
            body_fr: fr.map(Into::into),
            created_at: at.into(),
        };
        let p =
            ServerPortfolio {
                // Newest first, as the server sends them.
                overnight: [insight("fr", "2026-11-20T09:00:00Z", Some("texte"))]
                    .into_iter()
                    .chain((0..7).rev().map(|i| {
                        insight(&format!("s{i}"), &format!("2026-11-20T0{i}:00:00Z"), None)
                    }))
                    .collect(),
                ..ServerPortfolio::default()
            };
        let s = store(&[], &p);
        let en = s.overnight("en").unwrap();
        assert_eq!(en.len(), OVERNIGHT_KEPT as usize);
        let fr = s.overnight("fr").unwrap();
        assert_eq!(fr[0].text, "texte");
        assert_eq!(en.iter().find(|i| i.id == "fr").unwrap().text, "body fr");
        // No French: the English words, never nothing.
        assert!(fr.iter().skip(1).all(|i| i.text.starts_with("body ")));
    }

    #[test]
    fn a_bad_number_keeps_the_last_copy_and_a_new_read_replaces_it_whole() {
        let mut s = store(
            &[account("a1", "TFSA", "CAD", "0", "active")],
            &ServerPortfolio {
                positions: vec![position("p1", "a1", "A", "1", "10", "CAD")],
                ..ServerPortfolio::default()
            },
        );
        let bad = ServerPortfolio {
            positions: vec![position("p2", "a1", "B", "lots", "10", "CAD")],
            ..ServerPortfolio::default()
        };
        assert!(s.replace_portfolio(&bad).is_err());
        assert_eq!(s.portfolio().unwrap().holdings[0].symbol, "A");
        s.replace_portfolio(&ServerPortfolio::default()).unwrap();
        assert_eq!(s.portfolio().unwrap().holdings.len(), 0);
        // Sign-out wipes it with everything else.
        s.replace_portfolio(&ServerPortfolio {
            book: vec![mark("2026-11-20", "1")],
            ..ServerPortfolio::default()
        })
        .unwrap();
        s.wipe().unwrap();
        assert_eq!(s.value_trend(30).unwrap().points.len(), 0);
        assert!(s.portfolio().unwrap().read_at.is_none());
    }
}

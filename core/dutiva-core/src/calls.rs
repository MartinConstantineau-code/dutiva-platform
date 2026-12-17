//! Invest's calls as the device sees them (ADR-0036): the server's stance
//! on each symbol, its levels and reasons, and the track record. The core
//! reads and stores them; it never computes one.

use rusqlite::params;
use serde_json::Value;
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;

use crate::error::{CoreError, Result};
use crate::ledger::InvestCoreRef;
use crate::store::Store;

const READ_AT: &str = "calls.read_at";
const IDEA_THEMES: &str = "calls.idea_themes";
const IDEA_THEMES_CUSTOMIZED: &str = "calls.idea_themes_customized";
const CALIBRATION_REPORT: &str = "calls.expectation_calibration_report";

fn now() -> String {
    OffsetDateTime::now_utc()
        .format(&Rfc3339)
        .unwrap_or_default()
}

fn text(v: Option<&Value>) -> Option<String> {
    v.and_then(|x| {
        x.as_str()
            .map(str::to_owned)
            .or_else(|| x.as_f64().map(|n| n.to_string()))
            .or_else(|| x.as_i64().map(|n| n.to_string()))
    })
}

fn arr<'a>(v: &'a Value, key: &str) -> Vec<&'a Value> {
    v.get(key)
        .and_then(Value::as_array)
        .map_or_else(Vec::new, |a| a.iter().collect())
}

/// One entry tranche in the server's call.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallTrancheView {
    /// The n.
    pub n: u32,
    /// The level.
    pub level: Option<String>,
    /// The basis.
    pub basis: String,
    /// The when.
    pub when: String,
    /// The open.
    pub open: bool,
    /// The amount base.
    pub amount_base: Option<String>,
    /// The quantity.
    pub quantity: Option<String>,
}

/// Non-registered sell context the server kept with the call.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallTaxEstimateView {
    /// The quantity.
    pub quantity: Option<String>,
    /// Estimated gain base.
    pub estimated_gain_base: Option<String>,
    /// The base currency.
    pub base_currency: String,
    /// Estimated gain listing.
    pub estimated_gain_listing: Option<String>,
    /// The listing currency.
    pub listing_currency: String,
    /// Superficial loss window start.
    pub superficial_loss_start: Option<String>,
    /// Superficial loss window end.
    pub superficial_loss_end: Option<String>,
}

/// One call's exit lines.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallExitView {
    /// The trailing line.
    pub trailing_line: Option<String>,
    /// The reference high.
    pub reference_high: Option<String>,
    /// The normal drop pct.
    pub normal_drop_pct: Option<String>,
    /// The trim above pct.
    pub trim_above_pct: Option<String>,
    /// The trim to pct.
    pub trim_to_pct: Option<String>,
    /// The let run.
    pub let_run: bool,
    /// The review date.
    pub review_date: Option<String>,
    /// Non-registered tax context; null for registered accounts.
    pub tax: Option<CallTaxEstimateView>,
}

/// What sized the call.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallSizeView {
    /// The budget base.
    pub budget_base: Option<String>,
    /// The bound.
    pub bound: String,
    /// The tier.
    pub tier: String,
    /// The cost cap pct.
    pub cost_cap_pct: Option<String>,
    /// The market cap pct.
    pub market_cap_pct: Option<String>,
    /// The sell quantity.
    pub sell_quantity: Option<String>,
}

/// Where the server would place it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallPlacementView {
    /// The account id.
    pub account_id: Option<String>,
    /// The account type.
    pub account_type: Option<String>,
    /// The rule.
    pub rule: Option<String>,
    /// The prefers.
    pub prefers: Option<String>,
    /// The listing currency.
    pub listing_currency: String,
    /// The conversion.
    pub conversion: bool,
    /// The orderable.
    pub orderable: bool,
}

/// Why the server stands where it does.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallReasonView {
    /// The code.
    pub code: String,
    /// The value.
    pub value: Option<String>,
    /// The limit.
    pub limit: Option<String>,
}

/// One live call.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InvestCallView {
    /// The id.
    pub id: String,
    /// The symbol.
    pub symbol: String,
    /// The asset class.
    pub asset_class: String,
    /// The stance.
    pub stance: String,
    /// The reasons.
    pub reasons: Vec<CallReasonView>,
    /// The entry.
    pub entry: Vec<CallTrancheView>,
    /// The exit.
    pub exit: Option<CallExitView>,
    /// The size.
    pub size: CallSizeView,
    /// The placement.
    pub placement: CallPlacementView,
    /// The defaults used.
    pub defaults_used: bool,
    /// The missing.
    pub missing: Vec<String>,
    /// The mark.
    pub mark: Option<String>,
    /// The mark as of.
    pub mark_as_of: Option<String>,
    /// The sleeve.
    pub sleeve: Option<String>,
    /// The benchmark symbol.
    pub benchmark_symbol: Option<String>,
    /// The benchmark mark.
    pub benchmark_mark: Option<String>,
    /// The issued at.
    pub issued_at: String,
}

/// One scorecard measurement.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InvestCallScoreView {
    /// The call id.
    pub call_id: String,
    /// The horizon months.
    pub horizon_months: u32,
    /// The symbol.
    pub symbol: String,
    /// The asset class.
    pub asset_class: String,
    /// The stance.
    pub stance: String,
    /// The server's reason codes kept with the measured call.
    pub reasons: Vec<String>,
    /// The sleeve.
    pub sleeve: Option<String>,
    /// The benchmark symbol.
    pub benchmark_symbol: Option<String>,
    /// The symbol return pct.
    pub symbol_return_pct: Option<String>,
    /// The benchmark return pct.
    pub benchmark_return_pct: Option<String>,
    /// The excess vs benchmark pct.
    pub excess_vs_benchmark_pct: Option<String>,
    /// The excess vs doing nothing pct.
    pub excess_vs_doing_nothing_pct: Option<String>,
    /// The measured at.
    pub measured_at: String,
}

/// The calls surface.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct InvestCallsView {
    /// The current.
    pub current: Vec<InvestCallView>,
    /// The scores.
    pub scores: Vec<InvestCallScoreView>,
    /// The themes Tally researches; the server's defaults until the
    /// holder edits them.
    pub idea_themes: Vec<String>,
    /// Whether the themes are the holder's own list.
    pub idea_themes_customized: bool,
    /// The latest internal expectation-calibration report envelope, as
    /// server-written JSON. It is opaque measurement evidence, never a rule
    /// the device recomputes.
    pub calibration_report_json: Option<String>,
    /// The read at.
    pub read_at: Option<String>,
}

fn tranche_view(x: &Value) -> CallTrancheView {
    CallTrancheView {
        n: u32::try_from(x.get("n").and_then(Value::as_u64).unwrap_or_default())
            .unwrap_or_default(),
        level: text(x.get("level")),
        basis: x
            .get("basis")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .into(),
        when: x
            .get("when")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .into(),
        open: x.get("open").and_then(Value::as_bool).unwrap_or(false),
        amount_base: text(x.get("amountBase")),
        quantity: text(x.get("quantity")),
    }
}

fn tax_view(x: Option<&Value>) -> Option<CallTaxEstimateView> {
    let x = x?;
    if !x.is_object() {
        return None;
    }
    let window = x.get("superficialLossWindow");
    Some(CallTaxEstimateView {
        quantity: text(x.get("quantity")),
        estimated_gain_base: text(x.get("estimatedGainBase")),
        base_currency: x
            .get("baseCurrency")
            .and_then(Value::as_str)
            .unwrap_or("CAD")
            .into(),
        estimated_gain_listing: text(x.get("estimatedGainListing")),
        listing_currency: x
            .get("listingCurrency")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .into(),
        superficial_loss_start: window.and_then(|w| text(w.get("start"))),
        superficial_loss_end: window.and_then(|w| text(w.get("end"))),
    })
}

fn exit_view(x: &Value) -> CallExitView {
    CallExitView {
        trailing_line: text(x.get("trailingLine")),
        reference_high: text(x.get("referenceHigh")),
        normal_drop_pct: text(x.get("normalDropPct")),
        trim_above_pct: text(x.get("trimAbovePct")),
        trim_to_pct: text(x.get("trimToPct")),
        let_run: x.get("letRun").and_then(Value::as_bool).unwrap_or(false),
        review_date: text(x.get("reviewDate")),
        tax: tax_view(x.get("tax")),
    }
}

fn reason_view(x: &Value) -> CallReasonView {
    CallReasonView {
        code: x
            .get("code")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .into(),
        value: text(x.get("value")),
        limit: text(x.get("limit")),
    }
}

fn size_view(size: &Value) -> CallSizeView {
    CallSizeView {
        budget_base: text(size.get("budgetBase")),
        bound: size
            .get("bound")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .into(),
        tier: size
            .get("tier")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .into(),
        cost_cap_pct: text(size.get("costCapPct")),
        market_cap_pct: text(size.get("marketCapPct")),
        sell_quantity: text(size.get("sellQuantity")),
    }
}

fn placement_view(placement: &Value) -> CallPlacementView {
    CallPlacementView {
        account_id: text(placement.get("accountId")),
        account_type: text(placement.get("accountType")),
        rule: text(placement.get("rule")),
        prefers: text(placement.get("prefers")),
        listing_currency: placement
            .get("listingCurrency")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .into(),
        conversion: placement
            .get("conversion")
            .and_then(Value::as_bool)
            .unwrap_or(false),
        orderable: placement
            .get("orderable")
            .and_then(Value::as_bool)
            .unwrap_or(false),
    }
}

fn empty_object() -> Value {
    Value::Object(serde_json::Map::new())
}

fn calibration_report_json(value: &Value) -> Option<String> {
    let object = value.as_object()?;
    let explicit_error = object
        .get("error")
        .and_then(Value::as_str)
        .is_some_and(|code| matches!(code, "read_failed" | "invalid_report"));
    let valid_envelope = ["asOf", "reportVersion", "generatedAt"].iter().all(|key| {
        object
            .get(*key)
            .and_then(Value::as_str)
            .is_some_and(|s| !s.is_empty())
    });
    let research_report = valid_envelope
        && object
            .get("report")
            .and_then(Value::as_object)
            .is_some_and(|report| {
                report.get("activation").and_then(Value::as_str) == Some("research_only")
            });
    (explicit_error || research_report).then(|| serde_json::to_string(value).unwrap_or_default())
}

fn call_view(v: &Value) -> Option<InvestCallView> {
    let size = v.get("size").cloned().unwrap_or_else(empty_object);
    let placement = v.get("placement").cloned().unwrap_or_else(empty_object);
    Some(InvestCallView {
        id: v.get("id")?.as_str()?.into(),
        symbol: v.get("symbol")?.as_str()?.into(),
        asset_class: v.get("asset_class")?.as_str()?.into(),
        stance: v.get("stance")?.as_str()?.into(),
        reasons: arr(v, "reasons").into_iter().map(reason_view).collect(),
        entry: arr(v, "entry").into_iter().map(tranche_view).collect(),
        exit: v.get("exit").filter(|x| !x.is_null()).map(exit_view),
        size: size_view(&size),
        placement: placement_view(&placement),
        defaults_used: v
            .get("defaults_used")
            .and_then(Value::as_bool)
            .unwrap_or(false),
        missing: arr(v, "missing")
            .into_iter()
            .filter_map(|x| x.as_str().map(str::to_owned))
            .collect(),
        mark: text(v.get("mark")),
        mark_as_of: text(v.get("mark_as_of")),
        sleeve: text(v.get("sleeve")),
        benchmark_symbol: text(v.get("benchmark_symbol")),
        benchmark_mark: text(v.get("benchmark_mark")),
        issued_at: v.get("issued_at")?.as_str()?.into(),
    })
}

fn score_view(v: &Value) -> Option<InvestCallScoreView> {
    Some(InvestCallScoreView {
        call_id: v.get("call_id")?.as_str()?.into(),
        horizon_months: u32::try_from(v.get("horizon_months")?.as_u64()?).ok()?,
        symbol: v.get("symbol")?.as_str()?.into(),
        asset_class: v.get("asset_class")?.as_str()?.into(),
        stance: v.get("stance")?.as_str()?.into(),
        reasons: arr(v, "reasons")
            .into_iter()
            .filter_map(|x| x.as_str().map(str::to_owned))
            .collect(),
        sleeve: text(v.get("sleeve")),
        benchmark_symbol: text(v.get("benchmark_symbol")),
        symbol_return_pct: text(v.get("symbol_return_pct")),
        benchmark_return_pct: text(v.get("benchmark_return_pct")),
        excess_vs_benchmark_pct: text(v.get("excess_vs_benchmark_pct")),
        excess_vs_doing_nothing_pct: text(v.get("excess_vs_doing_nothing_pct")),
        measured_at: v.get("measured_at")?.as_str()?.into(),
    })
}

impl Store {
    fn replace_calls(&mut self, calls: &[Value], scores: &[Value]) -> Result<()> {
        let tx = self.conn.transaction()?;
        tx.execute_batch("DELETE FROM invest_calls; DELETE FROM invest_call_scores;")?;
        for v in calls {
            let Some(c) = call_view(v) else { continue };
            tx.execute(
                "INSERT INTO invest_calls VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17)",
                params![
                    c.id,
                    c.symbol,
                    c.asset_class,
                    c.stance,
                    serde_json::to_string(v.get("reasons").unwrap_or(&Value::Null)).unwrap_or_default(),
                    serde_json::to_string(v.get("entry").unwrap_or(&Value::Null)).unwrap_or_default(),
                    v.get("exit").map(serde_json::to_string).transpose().unwrap_or_default(),
                    serde_json::to_string(v.get("size").unwrap_or(&Value::Null)).unwrap_or_default(),
                    serde_json::to_string(v.get("placement").unwrap_or(&Value::Null)).unwrap_or_default(),
                    c.defaults_used,
                    serde_json::to_string(v.get("missing").unwrap_or(&Value::Null)).unwrap_or_default(),
                    c.mark,
                    c.mark_as_of,
                    c.sleeve,
                    c.benchmark_symbol,
                    c.benchmark_mark,
                    c.issued_at
                ],
            )?;
        }
        for v in scores {
            let Some(s) = score_view(v) else { continue };
            tx.execute(
                "INSERT OR REPLACE INTO invest_call_scores VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13)",
                params![
                    s.call_id,
                    s.horizon_months,
                    s.symbol,
                    s.asset_class,
                    s.stance,
                    serde_json::to_string(&s.reasons).unwrap_or_default(),
                    s.sleeve,
                    s.benchmark_symbol,
                    s.symbol_return_pct,
                    s.benchmark_return_pct,
                    s.excess_vs_benchmark_pct,
                    s.excess_vs_doing_nothing_pct,
                    s.measured_at
                ],
            )?;
        }
        tx.execute(
            "INSERT INTO meta (key, value) VALUES (?1, ?2)
             ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![READ_AT, now()],
        )?;
        tx.commit()?;
        Ok(())
    }

    fn stored_calls(&self) -> Result<Vec<InvestCallView>> {
        let rows = self
            .conn
            .prepare(
                "SELECT reasons,entry,exit_plan,size,placement,defaults_used,missing,id,symbol,asset_class,stance,mark,mark_as_of,sleeve,benchmark_symbol,benchmark_mark,issued_at
                 FROM invest_calls ORDER BY issued_at DESC, id",
            )?
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, Option<String>>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, bool>(5)?,
                    r.get::<_, String>(6)?,
                    r.get::<_, String>(7)?,
                    r.get::<_, String>(8)?,
                    r.get::<_, String>(9)?,
                    r.get::<_, String>(10)?,
                    r.get::<_, Option<String>>(11)?,
                    r.get::<_, Option<String>>(12)?,
                    r.get::<_, Option<String>>(13)?,
                    r.get::<_, Option<String>>(14)?,
                    r.get::<_, Option<String>>(15)?,
                    r.get::<_, String>(16)?,
                ))
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows
            .into_iter()
            .filter_map(
                |(
                    reasons,
                    entry,
                    exit,
                    size,
                    placement,
                    defaults,
                    missing,
                    id,
                    symbol,
                    class,
                    stance,
                    mark,
                    asof,
                    sleeve,
                    bsym,
                    bmark,
                    issued,
                )| {
                    let v = serde_json::json!({
                        "id": id, "symbol": symbol, "asset_class": class, "stance": stance,
                        "reasons": serde_json::from_str::<Value>(&reasons).ok()?,
                        "entry": serde_json::from_str::<Value>(&entry).ok()?,
                        "exit": exit.and_then(|x| serde_json::from_str::<Value>(&x).ok()),
                        "size": serde_json::from_str::<Value>(&size).ok()?,
                        "placement": serde_json::from_str::<Value>(&placement).ok()?,
                        "defaults_used": defaults,
                        "missing": serde_json::from_str::<Value>(&missing).ok()?,
                        "mark": mark, "mark_as_of": asof, "sleeve": sleeve,
                        "benchmark_symbol": bsym, "benchmark_mark": bmark, "issued_at": issued,
                    });
                    call_view(&v)
                },
            )
            .collect())
    }

    fn stored_scores(&self) -> Result<Vec<InvestCallScoreView>> {
        self.conn
            .prepare("SELECT * FROM invest_call_scores ORDER BY measured_at DESC, symbol, horizon_months")?
            .query_map([], |r| {
                Ok(InvestCallScoreView {
                    call_id: r.get(0)?,
                    horizon_months: r.get(1)?,
                    symbol: r.get(2)?,
                    asset_class: r.get(3)?,
                    stance: r.get(4)?,
                    reasons: serde_json::from_str::<Vec<String>>(&r.get::<_, String>(5)?)
                        .unwrap_or_default(),
                    sleeve: r.get(6)?,
                    benchmark_symbol: r.get(7)?,
                    symbol_return_pct: r.get(8)?,
                    benchmark_return_pct: r.get(9)?,
                    excess_vs_benchmark_pct: r.get(10)?,
                    excess_vs_doing_nothing_pct: r.get(11)?,
                    measured_at: r.get(12)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()
            .map_err(Into::into)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl InvestCoreRef<'_> {
    /// Reads Invest's calls through `invest-ai`; a failed read keeps the
    /// device's last copy. The server refuses external holders itself.
    pub(crate) fn read_invest_calls(&self, session: &crate::remote::Session) -> Result<()> {
        let body = serde_json::json!({ "action": "calls" });
        let (status, answer) = self.remote.invest_ai(&session.access_token, &body)?;
        if status == 403 {
            self.db().replace_calls(&[], &[])?;
            self.db().meta_set(IDEA_THEMES, None)?;
            self.db().meta_set(IDEA_THEMES_CUSTOMIZED, None)?;
            self.db().meta_set(CALIBRATION_REPORT, None)?;
            return Ok(());
        }
        if !(200..=299).contains(&status) {
            return Err(CoreError::Rejected(
                answer
                    .get("error")
                    .and_then(Value::as_str)
                    .unwrap_or("read_failed")
                    .into(),
            ));
        }
        let empty = Vec::new();
        let calls = answer
            .get("calls")
            .and_then(Value::as_array)
            .unwrap_or(&empty);
        let scores = answer
            .get("scores")
            .and_then(Value::as_array)
            .unwrap_or(&empty);
        self.db().replace_calls(calls, scores)?;
        let themes = answer
            .get("ideaThemes")
            .and_then(Value::as_array)
            .map_or_default(|xs| xs.iter().filter_map(Value::as_str).collect::<Vec<_>>());
        self.db().meta_set(
            IDEA_THEMES,
            Some(&serde_json::to_string(&themes).unwrap_or_default()),
        )?;
        self.db().meta_set(
            IDEA_THEMES_CUSTOMIZED,
            Some(
                if answer
                    .get("ideaThemesCustomized")
                    .and_then(Value::as_bool)
                    .unwrap_or(false)
                {
                    "1"
                } else {
                    "0"
                },
            ),
        )?;
        let calibration = answer
            .get("calibrationReport")
            .and_then(calibration_report_json);
        self.db()
            .meta_set(CALIBRATION_REPORT, calibration.as_deref())?;
        Ok(())
    }

    /// This week's live calls and the measured track record.
    pub(crate) fn invest_calls(&self) -> Result<InvestCallsView> {
        let db = self.db();
        Ok(InvestCallsView {
            current: db.stored_calls()?,
            scores: db.stored_scores()?,
            idea_themes: db
                .meta_get(IDEA_THEMES)?
                .and_then(|raw| serde_json::from_str::<Vec<String>>(&raw).ok())
                .unwrap_or_default(),
            idea_themes_customized: db.meta_get(IDEA_THEMES_CUSTOMIZED)?.as_deref() == Some("1"),
            calibration_report_json: db.meta_get(CALIBRATION_REPORT)?,
            read_at: db.meta_get(READ_AT)?,
        })
    }

    /// Asks Tally to research ideas now; the answer lands in the review
    /// inbox after the next sync.
    pub(crate) fn request_invest_ideas(&self) -> Result<()> {
        self.ai_ok(&serde_json::json!({ "action": "ideas" }))?;
        let _ = self.sync();
        Ok(())
    }

    /// Replaces the themes Tally researches. The list is the holder's;
    /// the server validates and stores it.
    pub(crate) fn save_invest_idea_themes(&self, themes: &[String]) -> Result<()> {
        let answer =
            self.ai_ok(&serde_json::json!({ "action": "idea-themes", "themes": themes }))?;
        let saved = answer
            .get("themes")
            .and_then(Value::as_array)
            .map_or_default(|xs| xs.iter().filter_map(Value::as_str).collect::<Vec<_>>());
        self.db().meta_set(
            IDEA_THEMES,
            Some(&serde_json::to_string(&saved).unwrap_or_default()),
        )?;
        self.db().meta_set(IDEA_THEMES_CUSTOMIZED, Some("1"))?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::*;

    #[test]
    fn stored_call_round_trips_the_server_shape() {
        let mut store = Store::open_in_memory(&[7; 32]).unwrap();
        let call = json!({
            "id": "c1", "symbol": "XEQT.TO", "asset_class": "etf", "stance": "add",
            "reasons": [{"code":"entry_open","value":"31.20"}],
            "entry": [{"n":1,"level":"31.20","basis":"close","when":"now","open":true,"amountBase":"500.00","quantity":"16"}],
            "exit": {"trailingLine":"24.00","referenceHigh":"32.00","normalDropPct":"25","trimAbovePct":"30","trimToPct":"25","letRun":false,"reviewDate":"2026-12-15","tax":{"quantity":10,"estimatedGainBase":"-250.00","baseCurrency":"CAD","estimatedGainListing":"-180.00","listingCurrency":"USD","superficialLossWindow":{"start":"2026-11-01","end":"2026-12-31"}}},
            "size": {"budgetBase":"500.00","bound":"cash","tier":"t1","costCapPct":"10","marketCapPct":"12","sellQuantity":null},
            "placement": {"accountId":"a1","accountType":"tfsa","rule":"PL-2","prefers":"tfsa","listingCurrency":"CAD","conversion":false,"orderable":true},
            "defaults_used": true, "missing": [], "mark": "31.20", "mark_as_of": "2026-12-01",
            "sleeve": "core", "benchmark_symbol": "XEQT.TO", "benchmark_mark": "31.20",
            "issued_at": "2026-12-01T08:00:00Z"
        });
        let score_row = json!({
            "call_id":"c1","horizon_months":1,"symbol":"XEQT.TO","asset_class":"etf","stance":"add",
            "sleeve":"core","benchmark_symbol":"XEQT.TO","symbol_return_pct":"2.0",
            "benchmark_return_pct":"1.0","excess_vs_benchmark_pct":"1.0",
            "excess_vs_doing_nothing_pct":"2.0","measured_at":"2026-12-31T08:00:00Z"
        });
        store
            .replace_calls(
                std::slice::from_ref(&call),
                std::slice::from_ref(&score_row),
            )
            .unwrap();
        let calls = store.stored_calls().unwrap();
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].entry[0].quantity.as_deref(), Some("16"));
        assert_eq!(
            calls[0].exit.as_ref().unwrap().trailing_line.as_deref(),
            Some("24.00")
        );
        assert_eq!(
            calls[0]
                .exit
                .as_ref()
                .unwrap()
                .tax
                .as_ref()
                .unwrap()
                .superficial_loss_end
                .as_deref(),
            Some("2026-12-31")
        );
        assert!(calls[0].placement.orderable);
        let scores = store.stored_scores().unwrap();
        assert_eq!(scores[0].excess_vs_benchmark_pct.as_deref(), Some("1.0"));
        assert!(store.meta_get(READ_AT).unwrap().is_some());
    }

    #[test]
    fn malformed_rows_are_left_out() {
        let mut store = Store::open_in_memory(&[8; 32]).unwrap();
        store
            .replace_calls(&[json!({"id":"bad"})], &[json!({"call_id":"bad"})])
            .unwrap();
        assert_eq!(store.stored_calls().unwrap().len(), 0);
        assert_eq!(store.stored_scores().unwrap().len(), 0);
    }

    #[test]
    fn calibration_report_transport_keeps_only_research_or_explicit_errors() {
        let report = json!({
            "asOf":"2026-12-16",
            "reportVersion":"expectation_calibration_report_v1",
            "generatedAt":"2026-12-16T12:00:00Z",
            "report":{"reportVersion":"expectation_calibration_report_v1","generatedAt":"2026-12-16T12:00:00Z","activation":"research_only","coverage":[],"buckets":[]}
        });
        let kept = calibration_report_json(&report).unwrap();
        assert_eq!(serde_json::from_str::<Value>(&kept).unwrap(), report);
        assert_eq!(
            calibration_report_json(&json!({"error":"read_failed"})).as_deref(),
            Some("{\"error\":\"read_failed\"}")
        );
        assert_eq!(
            calibration_report_json(&json!({"report":{"activation":"active_gate"}})),
            None
        );
        assert_eq!(calibration_report_json(&json!({"error":"other"})), None);
        assert_eq!(
            calibration_report_json(&json!({"report":{"activation":"research_only"}})),
            None
        );
        assert_eq!(calibration_report_json(&json!(null)), None);
    }
}

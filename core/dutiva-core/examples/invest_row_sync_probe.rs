//! Local Invest row-sync end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Invest facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/invest/supabase/tests/row_sync_client_postgrest.py`.

use dutiva_core::{CoreError, InvestCore};
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let mode = args.next().unwrap_or_else(|| "row-sync".into());
    let core = InvestCore::open(Path::new(&db), &[9u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;
    if mode == "trades-cap" {
        let watch_target = args.next().ok_or("watch target missing")?;
        let recurring_target = args.next().ok_or("recurring target missing")?;
        let scenario_target = args.next().ok_or("scenario target missing")?;
        core.sync()?;
        let view = core.trades("")?;
        println!(
            "{}",
            serde_json::json!({
                "watchlist_rows": view.watchlist.len(),
                "watch_target_present": view.watchlist.iter().any(|row| row.id == watch_target),
                "recurring_rows": view.recurring.len(),
                "recurring_target_present": view.recurring.iter().any(|row| row.id == recurring_target),
                "scenario_rows": view.scenarios.len(),
                "scenario_target_present": view.scenarios.iter().any(|row| row.id == scenario_target),
            })
        );
        return Ok(());
    }
    if mode == "checkups-cap" {
        let checkup_target = args.next().ok_or("checkup target missing")?;
        let goal_target = args.next().ok_or("goal target missing")?;
        let topic_target = args.next().ok_or("topic target missing")?;
        let rule_target = args.next().ok_or("rule target missing")?;
        core.sync()?;
        let view = core.checkups("en", "")?;
        println!(
            "{}",
            serde_json::json!({
                "checkup_rows": view.checkups.len(),
                "checkup_target_present": view.checkups.iter().any(|row| row.id == checkup_target),
                "goal_rows": view.goals.len(),
                "goal_target_present": view.goals.iter().any(|row| row.id == goal_target),
                "topic_rows": view.topics.len(),
                "topic_target_present": view.topics.iter().any(|row| row.id == topic_target),
                "rule_rows": view.rules.len(),
                "rule_target_present": view.rules.iter().any(|row| row.id == rule_target),
            })
        );
        return Ok(());
    }
    if mode == "positions-cap" {
        let target = args.next().ok_or("position target missing")?;
        core.sync()?;
        let view = core.portfolio()?;
        println!(
            "{}",
            serde_json::json!({
                "position_rows": view.holdings.len(),
                "target_present": view.holdings.iter().any(|row| row.id == target),
            })
        );
        return Ok(());
    }
    if mode != "row-sync" {
        return Err(format!("unknown probe mode {mode}").into());
    }
    core.watch("VFV.TO", "etf")?;
    let first = core.sync();
    if !matches!(first, Err(CoreError::Offline)) {
        return Err(format!(
            "first sync after the dropped committed response was {first:?}, not offline"
        )
        .into());
    }
    let pushed = core.sync()?;
    let after_push = core.trades("")?;
    let row = after_push
        .watchlist
        .iter()
        .find(|row| row.symbol == "VFV.TO")
        .ok_or("synced watch row missing")?;
    let row_id = row.id.clone();
    core.unwatch(&row_id)?;
    let deleted = core.sync()?;
    let after_delete = core.trades("")?;
    if after_delete.watchlist.iter().any(|row| row.id == row_id) {
        return Err("deleted watch row survived resync".into());
    }
    println!(
        "{}",
        serde_json::json!({
            "pushed": pushed.pushed,
            "rejected": pushed.rejected,
            "delete_pushed": deleted.pushed,
            "delete_rejected": deleted.rejected,
            "retried_after_lost_response": true,
            "row_id": row_id,
        })
    );
    Ok(())
}

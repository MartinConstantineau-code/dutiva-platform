//! Local Invest row-sync end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Invest facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/invest/supabase/tests/row_sync_client_postgrest.py`.

use dutiva_core::{CoreError, InvestCore};
use std::error::Error;
use std::path::Path;

fn trades_cap(
    core: &InvestCore,
    mut args: impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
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
    Ok(())
}

fn checkups_cap(
    core: &InvestCore,
    mut args: impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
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
    Ok(())
}

fn accounts_cap(
    core: &InvestCore,
    mut args: impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let account_target = args.next().ok_or("account target missing")?;
    let charter_target = args.next().ok_or("charter target missing")?;
    let mute_target = args.next().ok_or("mute target missing")?;
    core.sync()?;
    let accounts = core.accounts()?;
    let charter = core.charter("")?;
    let news = core.news("", "", true)?;
    println!(
        "{}",
        serde_json::json!({
            "account_rows": accounts.len(),
            "account_target_present": accounts.iter().any(|row| row.id == account_target),
            "charter_target_present": charter.draft_id.as_deref() == Some(charter_target.as_str()),
            "charter_draft_id": charter.draft_id,
            "mute_rows": news.muted.len(),
            "mute_target_present": news.muted.iter().any(|source| source == &mute_target),
        })
    );
    Ok(())
}

fn thread_cap(
    core: &InvestCore,
    mut args: impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let thread_id = args.next().ok_or("thread id missing")?;
    let target = args.next().ok_or("message target missing")?;
    core.tally_send(Some(&thread_id), "ping", "en")?;
    let messages = core.tally_messages(&thread_id, "en")?;
    println!(
        "{}",
        serde_json::json!({
            "message_rows": messages.len(),
            "target_present": messages.iter().any(|row| row.id == target),
        })
    );
    Ok(())
}

fn prices_cap(
    core: &InvestCore,
    mut args: impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let target = args.next().ok_or("price target symbol missing")?;
    core.sync()?;
    let view = core.portfolio()?;
    let holding = view
        .holdings
        .iter()
        .find(|row| row.symbol == target)
        .ok_or("price target holding missing")?;
    println!(
        "{}",
        serde_json::json!({
            "snapshot_priced_rows": view.holdings.iter().filter(|row| row.price_source == "snapshot").count(),
            "unpriced_rows": view.unpriced.len(),
            "target_unpriced": view.unpriced.iter().any(|symbol| symbol == &target),
            "target_price_source": holding.price_source,
        })
    );
    Ok(())
}

fn positions_cap(
    core: &InvestCore,
    mut args: impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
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
    Ok(())
}

fn news_url_cap(
    core: &InvestCore,
    mut args: impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let target_symbol = args.next().ok_or("headline target symbol missing")?;
    let target = args.next().ok_or("headline target missing")?;
    let decoy = args.next().ok_or("headline decoy missing")?;
    core.sync()?;
    let news = core.news(&target_symbol, "", true)?;
    let rows: Vec<_> = news
        .days
        .iter()
        .flat_map(|day| day.rows.iter())
        .chain(news.price.iter())
        .collect();
    println!(
        "{}",
        serde_json::json!({
            "headline_rows": rows.len(),
            "target_present": rows.iter().any(|row| row.id == target),
            "decoy_present": rows.iter().any(|row| row.id == decoy),
        })
    );
    Ok(())
}

fn row_sync(core: &InvestCore) -> Result<(), Box<dyn Error>> {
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

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let mode = args.next().unwrap_or_else(|| "row-sync".into());
    let core = InvestCore::open(Path::new(&db), &[9u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;
    match mode.as_str() {
        "trades-cap" => trades_cap(&core, args),
        "checkups-cap" => checkups_cap(&core, args),
        "accounts-cap" => accounts_cap(&core, args),
        "thread-cap" => thread_cap(&core, args),
        "prices-cap" => prices_cap(&core, args),
        "news-url-cap" => news_url_cap(&core, args),
        "positions-cap" => positions_cap(&core, args),
        "row-sync" => row_sync(&core),
        _ => Err(format!("unknown probe mode {mode}").into()),
    }
}

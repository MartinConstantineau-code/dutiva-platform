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
    let core = InvestCore::open(Path::new(&db), &[9u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;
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

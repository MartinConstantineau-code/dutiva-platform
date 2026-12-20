//! Local Invest export end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Invest facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/invest/supabase/tests/row_sync_postgrest.py` and reports how many
//! server-side internal-tier rows reached the exported member copy.

use dutiva_core::InvestCore;
use std::error::Error;
use std::path::Path;

fn array_len(document: &serde_json::Value, key: &str) -> usize {
    document
        .get(key)
        .and_then(serde_json::Value::as_array)
        .map_or(usize::MAX, Vec::len)
}

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let core = InvestCore::open(Path::new(&db), &[9u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;
    let exported = core.export_data()?;
    let document: serde_json::Value = serde_json::from_str(&exported)?;
    let idea_cards = document
        .get("agent_suggestions")
        .and_then(serde_json::Value::as_array)
        .map_or(usize::MAX, |rows| {
            rows.iter()
                .filter(|row| row.get("kind") == Some(&serde_json::json!("idea")))
                .count()
        });
    println!(
        "{}",
        serde_json::json!({
            "sync": document.get("sync"),
            "invest_calls": array_len(&document, "invest_calls"),
            "invest_call_scores": array_len(&document, "invest_call_scores"),
            "invest_idea_themes": array_len(&document, "invest_idea_themes"),
            "idea_cards": idea_cards,
        })
    );
    Ok(())
}

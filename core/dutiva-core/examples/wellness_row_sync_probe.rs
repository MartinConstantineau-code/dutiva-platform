//! Local Wellness journal row-sync end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Wellness facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/wellness/supabase/tests/member_row_sync_postgrest.py`.

use dutiva_core::{CoreError, WellnessCore};
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let mode = args.next().unwrap_or_else(|| "write".to_owned());
    let core = WellnessCore::open(Path::new(&db), &[7u8; 32], &base, "anon-test-key")?;
    match mode.as_str() {
        "write" => {
            core.verify_code(&email, "123456")?;
            let body = "real public core journal round trip";
            let entry_id = core.add_journal_entry(body)?;
            let first = core.sync();
            if !matches!(first, Err(CoreError::Offline)) {
                return Err(format!(
                    "first sync after the dropped committed response was {first:?}, not offline"
                )
                .into());
            }
            core.sync()?;
            let entries = core.journal_entries()?;
            let row = entries
                .iter()
                .find(|row| row.id == entry_id)
                .ok_or("synced journal row missing")?;
            if row.body != body || row.pending_sync {
                return Err(format!(
                    "synced journal row state was wrong: body={:?} pending={}",
                    row.body, row.pending_sync
                )
                .into());
            }
            println!(
                "{}",
                serde_json::json!({
                    "entry_id": entry_id,
                    "retried_after_lost_response": true,
                    "synced_body": row.body.clone(),
                    "pending_after_retry": row.pending_sync,
                })
            );
        }
        "delete" => {
            let entry_id = args.next().ok_or("entry id missing")?;
            core.delete_journal_entry(&entry_id)?;
            core.sync()?;
            if core.journal_entries()?.iter().any(|row| row.id == entry_id) {
                return Err("deleted journal row survived resync".into());
            }
            println!(
                "{}",
                serde_json::json!({
                    "deleted_entry_id": entry_id,
                    "absent_after_delete_sync": true,
                })
            );
        }
        "stage" => {
            core.verify_code(&email, "123456")?;
            let body = args.next().ok_or("journal body missing")?;
            let entry_id = core.add_journal_entry(&body)?;
            let row = core
                .journal_entries()?
                .into_iter()
                .find(|row| row.id == entry_id)
                .ok_or("staged journal row missing")?;
            if !row.pending_sync {
                return Err("staged journal row was already synced".into());
            }
            println!(
                "{}",
                serde_json::json!({
                    "entry_id": entry_id,
                    "staged_body": row.body.clone(),
                    "pending_after_stage": row.pending_sync,
                })
            );
        }
        "pull" => {
            core.sync()?;
            let entries = core
                .journal_entries()?
                .iter()
                .map(|row| {
                    serde_json::json!({
                        "id": row.id.clone(),
                        "body": row.body.clone(),
                        "pending_sync": row.pending_sync,
                    })
                })
                .collect::<Vec<_>>();
            println!("{}", serde_json::json!({ "entries": entries }));
        }
        other => return Err(format!("unknown probe mode {other}").into()),
    }
    Ok(())
}

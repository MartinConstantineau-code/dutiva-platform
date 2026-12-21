//! Local Wellness journal row-sync end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Wellness facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/wellness/supabase/tests/member_row_sync_postgrest.py`.

use dutiva_core::{CoreError, WellnessCore};
use std::error::Error;
use std::path::Path;

fn row_state(
    core: &WellnessCore,
    entry_id: &str,
    missing: &str,
) -> Result<(String, bool), Box<dyn Error>> {
    let row = core
        .journal_entries()?
        .into_iter()
        .find(|row| row.id == entry_id)
        .ok_or_else(|| missing.to_owned())?;
    Ok((row.body, row.pending_sync))
}

fn write_mode(core: &WellnessCore, email: &str) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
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
    let (row_body, pending_sync) = row_state(core, &entry_id, "synced journal row missing")?;
    if row_body != body || pending_sync {
        return Err(format!(
            "synced journal row state was wrong: body={row_body:?} pending={pending_sync}"
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "entry_id": entry_id,
            "retried_after_lost_response": true,
            "synced_body": row_body,
            "pending_after_retry": pending_sync,
        })
    );
    Ok(())
}

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let mode = args.next().unwrap_or_else(|| "write".to_owned());
    let core = WellnessCore::open(Path::new(&db), &[7u8; 32], &base, "anon-test-key")?;
    match mode.as_str() {
        "write" => write_mode(&core, &email)?,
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
            let (row_body, pending_sync) =
                row_state(&core, &entry_id, "staged journal row missing")?;
            if !pending_sync {
                return Err("staged journal row was already synced".into());
            }
            println!(
                "{}",
                serde_json::json!({
                    "entry_id": entry_id,
                    "staged_body": row_body,
                    "pending_after_stage": pending_sync,
                })
            );
        }
        "stage-edit" => {
            let entry_id = args.next().ok_or("entry id missing")?;
            let body = args.next().ok_or("journal body missing")?;
            core.edit_journal_entry(&entry_id, &body)?;
            let (row_body, pending_sync) =
                row_state(&core, &entry_id, "edited journal row missing")?;
            if row_body != body || !pending_sync {
                return Err(format!(
                    "edited journal row state was wrong: body={row_body:?} pending={pending_sync}"
                )
                .into());
            }
            println!(
                "{}",
                serde_json::json!({
                    "edited_entry_id": entry_id,
                    "staged_body": row_body,
                    "pending_after_edit": pending_sync,
                })
            );
        }
        "pull" => {
            if core.signed_in_email()?.is_none() {
                core.verify_code(&email, "123456")?;
            }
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

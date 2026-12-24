//! Local Wellness conversation paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Wellness facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/wellness/supabase/tests/conversation_paging_postgrest.py`.

use dutiva_core::WellnessCore;
use dutiva_core::remote::Remote;
use dutiva_core::supabase::Supabase;
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let access_token = args.next().ok_or("access token missing")?;
    let mira_thread = args.next().ok_or("Mira thread missing")?;
    let mira_target = args.next().ok_or("Mira target missing")?;
    let mira_oldest = args.next().ok_or("Mira oldest row missing")?;
    let note_thread = args.next().ok_or("note thread missing")?;
    let note_target = args.next().ok_or("note target missing")?;
    let note_oldest = args.next().ok_or("note oldest row missing")?;
    let core = WellnessCore::open(Path::new(&db), &[9u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;
    // Hosted inference is off in a production-shaped binary, so the public
    // Mira facade legitimately reads device-local conversations here. The
    // paging correction itself is in the public remote transport surface;
    // exercise that surface directly against the authenticated fixture. The
    // 50-row page shape below mirrors the facade's public truncation.
    let remote = Supabase::wellness(&base, "anon-test-key");
    let mira_page = remote.mira_messages(&access_token, &mira_thread, 51, None)?;
    let mira_visible = &mira_page[..mira_page.len().min(50)];
    let mira_first = mira_visible.last().ok_or("Mira first page empty")?;
    let mira_before = format!("{}|{}", mira_first.created_at, mira_first.id);
    let mira_older = remote.mira_messages(&access_token, &mira_thread, 51, Some(&mira_before))?;

    let notes = core.note_thread(&note_thread, None)?;
    let note_first = notes.messages.first().ok_or("note first page empty")?;
    let note_before = format!("{}|{}", note_first.created_at, note_first.id);
    let note_older = core.note_thread(&note_thread, Some(&note_before))?;

    println!(
        "{}",
        serde_json::json!({
            "mira_rows": mira_visible.len(),
            "mira_target_present": mira_visible.iter().any(|row| row.id == mira_target),
            "mira_has_more": mira_page.len() > 50,
            "mira_older_rows": mira_older.len(),
            "mira_oldest_present": mira_older.iter().any(|row| row.id == mira_oldest),
            "mira_older_has_more": mira_older.len() > 50,
            "note_rows": notes.messages.len(),
            "note_target_present": notes.messages.iter().any(|row| row.id == note_target),
            "note_has_more": notes.has_more,
            "note_older_rows": note_older.messages.len(),
            "note_oldest_present": note_older.messages.iter().any(|row| row.id == note_oldest),
            "note_older_has_more": note_older.has_more,
        })
    );
    Ok(())
}

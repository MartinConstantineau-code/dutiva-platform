//! Wellness notes-inbox preview paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Wellness facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/wellness/supabase/tests/inbox_preview_paging_postgrest.py`.

use dutiva_core::WellnessCore;
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let _access_token = args.next().ok_or("access token missing")?;
    let target_thread = args.next().ok_or("target thread missing")?;
    let _target_at = args.next().ok_or("target timestamp missing")?;
    let core = WellnessCore::open(Path::new(&db), &[9u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;

    let inbox = core.notes()?;
    let target = inbox
        .threads
        .iter()
        .find(|thread| thread.id == target_thread);

    println!(
        "{}",
        serde_json::json!({
            "thread_count": inbox.threads.len(),
            "target_thread_present": target.is_some(),
            "target_last_at": target.and_then(|thread| thread.last_at.as_deref()),
            "target_last_from_them": target.is_some_and(|thread| thread.last_from_them),
        })
    );
    Ok(())
}

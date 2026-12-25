//! Wellness blocked-member paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Wellness facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/wellness/supabase/tests/blocked_members_paging_postgrest.py`.

use dutiva_core::WellnessCore;
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let _access_token = args.next().ok_or("access token missing")?;
    let target = args.next().ok_or("target blocked member missing")?;
    let core = WellnessCore::open(Path::new(&db), &[10u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;

    let inbox = core.notes()?;
    let target_row = inbox.blocked.iter().find(|member| member.key == target);

    println!(
        "{}",
        serde_json::json!({
            "blocked_count": inbox.blocked.len(),
            "target_present": target_row.is_some(),
            "target_handle": target_row.and_then(|member| member.handle.as_deref()),
        })
    );
    Ok(())
}

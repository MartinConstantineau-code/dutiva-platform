//! Wellness shared-checkin paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Wellness facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/wellness/supabase/tests/shared_checkins_paging_postgrest.py`.

use dutiva_core::WellnessCore;
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let _access_token = args.next().ok_or("access token missing")?;
    let oldest = args.next().ok_or("oldest shared check-in missing")?;
    let newest = args.next().ok_or("newest shared check-in missing")?;
    let core = WellnessCore::open(Path::new(&db), &[10u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;

    let rows = core.shared_checkins()?;

    println!(
        "{}",
        serde_json::json!({
            "checkin_count": rows.len(),
            "oldest_present": rows.iter().any(|row| row.id == oldest),
            "newest_first": rows.first().is_some_and(|row| row.id == newest),
            "boundary_holds": rows.iter().any(|row| row.id == oldest && row.held)
                && rows.iter().any(|row| row.id == newest && row.held),
        })
    );
    Ok(())
}

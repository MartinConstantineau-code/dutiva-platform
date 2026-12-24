//! Local HR paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public HR facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/hr/supabase/tests/hr_careers_paging_postgrest.py`.

use dutiva_core::HrCore;
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let target = args.next().ok_or("employee target missing")?;
    let invitation_target = args.next().ok_or("invitation target missing")?;
    let law_target = args.next().ok_or("law target missing")?;
    let core = HrCore::open(Path::new(&db), &[9u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;
    core.sync()?;
    let people = core.hr_people()?;
    let invitations = core.hr_invitations()?;
    let laws = core.hr_law_updates("en")?;
    println!(
        "{}",
        serde_json::json!({
            "people_rows": people.len(),
            "target_present": people.iter().any(|row| row.id == target),
            "invitation_rows": invitations.len(),
            "invitation_target_present": invitations.iter().any(|row| row.id == invitation_target),
            "law_rows": laws.len(),
            "law_target_present": laws.iter().any(|row| row.id == law_target),
        })
    );
    Ok(())
}

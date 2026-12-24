//! Local Ops paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Ops facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/ops/supabase/tests/ops_paging_postgrest.py`.

use dutiva_core::OpsCore;
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let target = args.next().ok_or("notification target missing")?;
    let invitation_target = args.next().ok_or("invitation target missing")?;
    let core = OpsCore::open(Path::new(&db), &[9u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;
    core.sync()?;
    let notifications = core.ops_notifications()?;
    let invitations = core.ops_invitations()?;
    println!(
        "{}",
        serde_json::json!({
            "notification_rows": notifications.len(),
            "target_present": notifications.iter().any(|row| row.id == target),
            "invitation_rows": invitations.len(),
            "invitation_target_present": invitations.iter().any(|row| row.id == invitation_target),
        })
    );
    Ok(())
}

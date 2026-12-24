//! Local Press paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Press facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/press/supabase/tests/press_paging_postgrest.py`.

use dutiva_core::PressCore;
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let target = args.next().ok_or("mention target missing")?;
    let invitation_target = args.next().ok_or("invitation target missing")?;
    let suggestion_target = args.next().ok_or("suggestion target missing")?;
    let core = PressCore::open(Path::new(&db), &[9u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;
    core.press_door()?;
    core.sync()?;
    let mentions = core.press_mentions()?;
    let invitations = core.press_invitations()?;
    let suggestions = core.press_suggestions()?;
    println!(
        "{}",
        serde_json::json!({
            "mention_rows": mentions.len(),
            "target_present": mentions.iter().any(|row| row.id == target),
            "invitation_rows": invitations.len(),
            "invitation_target_present": invitations.iter().any(|row| row.id == invitation_target),
            "suggestion_rows": suggestions.len(),
            "suggestion_target_present": suggestions.iter().any(|row| row.id == suggestion_target),
        })
    );
    Ok(())
}

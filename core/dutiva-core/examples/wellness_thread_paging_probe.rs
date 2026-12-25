//! Wellness thread paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Wellness facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/wellness/supabase/tests/thread_paging_postgrest.py`.

use dutiva_core::WellnessCore;
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let _access_token = args.next().ok_or("access token missing")?;
    let parent = args.next().ok_or("parent post missing")?;
    let oldest = args.next().ok_or("oldest reply missing")?;
    let newest = args.next().ok_or("newest reply missing")?;
    let core = WellnessCore::open(Path::new(&db), &[11u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;

    let (_, replies) = core.thread(&parent)?;

    println!(
        "{}",
        serde_json::json!({
            "reply_count": replies.len(),
            "oldest_present": replies.iter().any(|post| post.id == oldest),
            "oldest_first": replies.first().is_some_and(|post| post.id == oldest),
            "newest_last": replies.last().is_some_and(|post| post.id == newest),
        })
    );
    Ok(())
}

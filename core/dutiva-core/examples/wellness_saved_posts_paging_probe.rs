//! Wellness saved-post paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Wellness facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/wellness/supabase/tests/saved_posts_paging_postgrest.py`.

use dutiva_core::WellnessCore;
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let _access_token = args.next().ok_or("access token missing")?;
    let oldest = args.next().ok_or("oldest saved post missing")?;
    let newest = args.next().ok_or("newest saved post missing")?;
    let core = WellnessCore::open(Path::new(&db), &[10u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;

    let posts = core.saved_posts()?;

    println!(
        "{}",
        serde_json::json!({
            "post_count": posts.len(),
            "oldest_present": posts.iter().any(|post| post.id == oldest),
            "newest_first": posts.first().is_some_and(|post| post.id == newest),
            "every_saved": posts.iter().all(|post| post.saved),
        })
    );
    Ok(())
}

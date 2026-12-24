//! Wellness Following feed paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Wellness facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/wellness/supabase/tests/feed_paging_postgrest.py`.

use dutiva_core::WellnessCore;
use dutiva_core::moments::FeedItem;
use std::collections::HashSet;
use std::error::Error;
use std::path::Path;

fn posts(items: Vec<FeedItem>) -> Vec<dutiva_core::community::Post> {
    items
        .into_iter()
        .filter_map(|item| match item {
            FeedItem::Post(post) => Some(post.post),
            _ => None,
        })
        .collect()
}

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let _access_token = args.next().ok_or("access token missing")?;
    let mode = args.next().ok_or("cursor mode missing")?;
    let core = WellnessCore::open(Path::new(&db), &[11u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;

    let first = posts(core.following_feed_page("2026-12-20", None)?);
    let last = first.last().ok_or("first page is empty")?;
    let published = last
        .published_at
        .as_deref()
        .ok_or("last feed post has no published_at")?;
    let before = if mode == "composite" {
        format!("{published}|{}", last.id)
    } else if mode == "legacy" {
        published.to_owned()
    } else {
        return Err(format!("unknown cursor mode {mode}").into());
    };
    let second = posts(core.following_feed_page("2026-12-20", Some(&before))?);
    let first_ids: HashSet<&str> = first.iter().map(|post| post.id.as_str()).collect();
    let second_ids: HashSet<&str> = second.iter().map(|post| post.id.as_str()).collect();
    let overlap = first_ids.intersection(&second_ids).count();
    let distinct: HashSet<&str> = first_ids.union(&second_ids).copied().collect();

    println!(
        "{}",
        serde_json::json!({
            "first_count": first.len(),
            "second_count": second.len(),
            "overlap_count": overlap,
            "distinct_count": distinct.len(),
            "complete": distinct.len() == 31,
            "cursor_mode": mode,
        })
    );
    Ok(())
}

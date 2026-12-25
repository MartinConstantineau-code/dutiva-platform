//! Local Careers paging end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Careers facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/hr/supabase/tests/hr_careers_paging_postgrest.py`.

use dutiva_core::CareersCore;
use dutiva_core::careers::CareersBoardFilter;
use std::error::Error;
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let posting_target = args.next().ok_or("posting target missing")?;
    let application_target = args.next().ok_or("application target missing")?;
    let core = CareersCore::open(Path::new(&db), &[9u8; 32], &base, "anon-test-key")?;
    core.verify_code(&email, "123456")?;
    core.sync()?;
    let board = core.careers_board(&CareersBoardFilter::default(), "2026-12-24")?;
    let export: serde_json::Value = serde_json::from_str(&core.careers_export()?)?;
    let applications = export["applications"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    println!(
        "{}",
        serde_json::json!({
            "posting_rows": board.len(),
            "posting_target_present": board.iter().any(|row| row.id == posting_target),
            "application_rows": applications.len(),
            "application_target_present": applications.iter().any(|row| row["id"] == application_target),
        })
    );
    Ok(())
}

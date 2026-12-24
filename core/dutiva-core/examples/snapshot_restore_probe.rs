//! Native vault snapshot restore probe for disposable filesystem drills.
//!
//! Validation tooling, not a client API. It invokes the real shared restore
//! implementation once with deterministic synthetic bytes so a harness can
//! observe the target directory on filesystems it controls.

use std::path::Path;
use std::process;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() != 3 {
        eprintln!("usage: snapshot-restore-probe DB_PATH BYTE_LEN");
        process::exit(64);
    }
    let len: usize = args[2].parse().unwrap_or_else(|_| {
        eprintln!("BYTE_LEN must be a nonnegative integer");
        process::exit(64);
    });
    let bytes: Vec<u8> = (0..len)
        .map(|i| u8::try_from((i * 31 + 7) % 251).unwrap_or(0))
        .collect();
    match dutiva_core::CareersCore::restore_vault_snapshot(Path::new(&args[1]), &bytes) {
        Ok(()) => println!("ok"),
        Err(error) => {
            println!("error:{error:?}");
            process::exit(2);
        }
    }
}

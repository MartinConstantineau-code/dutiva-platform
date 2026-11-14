//! June's engine must never reach a release build (ADR-0004): a release
//! `libdutiva_bridge.so` carries no `ptts`, `xn` or `dutiva_speech` code.
//!
//! Run by hand (needs a linker and `nm`, or it falls back to a raw scan):
//!
//! ```sh
//! cargo test -p dutiva_bridge --release -- --ignored
//! ```
//!
//! The test builds the crate's release cdylib itself, then scans its
//! symbol table — `nm`/`llvm-nm`/`readelf` when one is on PATH, else the
//! raw bytes — for the engine crates' names. `tool/check_voice_builds.dart`
//! guards the settings that could turn the features on; this test proves
//! the artifact.

use std::path::PathBuf;
use std::process::Command;

fn target_dir() -> PathBuf {
    if let Ok(dir) = std::env::var("CARGO_TARGET_DIR") {
        return PathBuf::from(dir);
    }
    // The workspace root is two levels up from this crate's manifest.
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../../target")
        .canonicalize()
        .unwrap_or_else(|_| PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../target"))
}

/// The symbol-bearing text of the built library: the binutils output
/// when a reader exists, else the whole file (symbol names live in
/// `.symtab` even in a release build, alongside read-only strings).
fn symbol_text(lib: &std::path::Path) -> String {
    for tool in ["nm", "llvm-nm", "readelf"] {
        let args: &[&str] = match tool {
            "readelf" => &["-sW"],
            _ => &["-a"],
        };
        if let Ok(out) = Command::new(tool).args(args).arg(lib).output()
            && out.status.success()
        {
            return String::from_utf8_lossy(&out.stdout).into_owned();
        }
    }
    String::from_utf8_lossy(&std::fs::read(lib).expect("read the built library")).into_owned()
}

#[test]
#[ignore = "builds a release library; run by hand in WSL or CI (tool/check_voice_builds.dart guards the settings)"]
fn release_lib_has_no_voice_symbols() {
    let status = Command::new("cargo")
        .args(["build", "--release", "-p", "dutiva_bridge"])
        .status()
        .expect("run cargo build --release -p dutiva_bridge");
    assert!(status.success(), "the release bridge build failed");

    let lib = [
        "libdutiva_bridge.so",
        "libdutiva_bridge.dylib",
        "dutiva_bridge.dll",
    ]
    .iter()
    .map(|name| target_dir().join("release").join(name))
    .find(|p| p.exists())
    .expect("the release cdylib for this platform");

    // `xn`'s bare name is too short to scan for; its crates and the
    // engine's own names are distinctive enough that a hit is real.
    let text = symbol_text(&lib);
    for needle in ["ptts", "xn_gemm", "dutiva_speech", "pocket_tts"] {
        assert!(
            !text.contains(needle),
            "release {} names `{needle}` — the engine leaked into a build \
             without local-voice (see tool/check_voice_builds.dart)",
            lib.display(),
        );
    }
}

#!/usr/bin/env bash
# Builds June's browser engine (bindings/june-web: dutiva-speech's
# WebEngine, ADR-0004 and ADR-0008) into apps/<app>/web/june/vendor/,
# where the June worker (web/june/worker.js) loads it. Run before
# `flutter build web`; the folder is git-ignored.
#
#   tool/build_web_june.sh wellness
#
# Two builds of the same code, as Kyutai's own browser build ships:
# with Relaxed SIMD (`june_bg.wasm`, Chrome, Edge, Firefox) and with
# plain SIMD only (`june_simd_bg.wasm`, Safari and so every browser on
# iOS); the worker picks one. One thread, no shared memory: the engine
# runs alone in its worker, and the page needs no isolation for it.
#
# Runs on Linux (WSL here), on stable Rust with the wasm32-unknown-unknown
# target, clang (the core's SQLCipher, which dutiva-core's `voice`
# feature still pulls in), and wasm-bindgen-cli at the version Cargo.lock
# pins. No wasm-opt: Binaryen before 124 aborts on this module (Kyutai's
# build notes), and Rust's own LTO at -O3 is what was measured.
set -euo pipefail

app="${1:?usage: tool/build_web_june.sh <wellness>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/apps/$app/web/june/vendor"
target="${CARGO_TARGET_DIR:-$root/target}"

pinned="$(grep -A1 '^name = "wasm-bindgen"$' "$root/Cargo.lock" | sed -n 's/^version = "\(.*\)"/\1/p')"
have="$(wasm-bindgen --version | awk '{print $2}')"
if [[ "$pinned" != "$have" ]]; then
  echo "build_web_june: wasm-bindgen-cli is $have; Cargo.lock pins $pinned" >&2
  exit 1
fi

# The symbols stay in for wasm-bindgen (it reads the features section);
# the release profile's `strip` would drop it.
export CARGO_PROFILE_RELEASE_STRIP=false
build() { # <rustflags> <target dir>
  RUSTFLAGS="$1 --cfg getrandom_backend=\"wasm_js\"" CARGO_TARGET_DIR="$2" \
    cargo build --release --target wasm32-unknown-unknown -p dutiva-june-web \
    --manifest-path "$root/Cargo.toml"
}
build "-C target-feature=+simd128,+relaxed-simd" "$target/june-relaxed"
build "-C target-feature=+simd128" "$target/june-simd"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
wasm-bindgen --target web --out-dir "$work/relaxed" --out-name june \
  "$target/june-relaxed/wasm32-unknown-unknown/release/dutiva_june_web.wasm"
wasm-bindgen --target web --out-dir "$work/simd" --out-name june \
  "$target/june-simd/wasm32-unknown-unknown/release/dutiva_june_web.wasm"
# One glue for both: the same code exports the same names.
if ! cmp -s "$work/relaxed/june.js" "$work/simd/june.js"; then
  echo "build_web_june: the two builds' glue differs" >&2
  exit 1
fi

rm -rf "$out"
mkdir -p "$out"
cp "$work/relaxed/june.js" "$work/relaxed/june_bg.wasm" "$out/"
cp "$work/simd/june_bg.wasm" "$out/june_simd_bg.wasm"
echo "build_web_june: wrote $out ($(du -sh "$out" | cut -f1))"

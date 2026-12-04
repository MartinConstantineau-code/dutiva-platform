#!/usr/bin/env bash
# Builds the Flutter bridge (and so dutiva-core) for an app's web build
# (ADR-0008), as flutter_rust_bridge's `build-web` does: nightly Rust with
# shared memory and threads (frb runs each call on a pool of workers that
# share one Wasm memory), then wasm-bindgen into the app's web/pkg/, where
# the bridge's Dart side loads `pkg/dutiva_bridge.js`.
#
#   tool/build_web_core.sh hr                  # release
#   tool/build_web_core.sh hr --dev            # debug, faster to build
#
# Runs on Linux (WSL here). Needs: rustup's nightly with rust-src and the
# wasm32-unknown-unknown target, and wasm-bindgen-cli at the version
# Cargo.lock pins for wasm-bindgen. Device builds and every test stay on
# stable; only this build uses nightly.
set -euo pipefail

app="${1:?usage: tool/build_web_core.sh <app> [--dev]}"
profile=release
[[ "${2:-}" == "--dev" ]] && profile=debug

root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/apps/$app/web/pkg"
target="${CARGO_TARGET_DIR:-$root/target}"

pinned="$(grep -A1 '^name = "wasm-bindgen"$' "$root/Cargo.lock" | sed -n 's/^version = "\(.*\)"/\1/p')"
have="$(wasm-bindgen --version | awk '{print $2}')"
if [[ "$pinned" != "$have" ]]; then
  echo "build_web_core: wasm-bindgen-cli is $have; Cargo.lock pins $pinned" >&2
  echo "  cargo install wasm-bindgen-cli --version $pinned --locked" >&2
  exit 1
fi

flags=(--target wasm32-unknown-unknown -p dutiva_bridge -Z build-std=std,panic_abort)
[[ "$profile" == release ]] && flags+=(--release)

# Every app is an ADR-0031 typed-stub product build: its product methods
# are real, the other products are typed stubs. `core-everything` is
# transitional while the adapter's conversion helpers and ungrouped
# product-level free functions remain. `preview` stays in debug builds only
# (ADR-0031): Invest and Wellness's `--dart-define` preview entry points use
# it; release builds leave it out.
case "$app" in
  invest|wellness|hr|careers|press|ops|sentinel|library)
    product_features="$app,core-everything"
    if [[ "$profile" == debug && ( "$app" == invest || "$app" == wellness ) ]]; then
      product_features="$app,preview,core-everything"
    fi
    ;;
  *) echo "build_web_core: unknown app $app" >&2; exit 1 ;;
esac
flags+=(--no-default-features --features "$product_features")

# Shared memory for frb's worker pool; the C code (SQLCipher) is built to
# match, or the link refuses to mix shared and unshared memory.
# Current Rust no longer makes the memory shared from `+atomics` alone:
# the linker is told, the memory is imported (so each worker gets the
# same one), and the thread-local storage symbols wasm-bindgen's thread
# setup calls are exported.
link=(--shared-memory --import-memory --max-memory=4294967296
  --export=__wasm_init_tls --export=__tls_size --export=__tls_align --export=__tls_base)
RUSTFLAGS="-C target-feature=+atomics,+bulk-memory,+mutable-globals"
for a in "${link[@]}"; do RUSTFLAGS+=" -C link-arg=$a"; done
export RUSTFLAGS
export CFLAGS_wasm32_unknown_unknown="-matomics -mbulk-memory -ftls-model=local-exec"
# wasm-bindgen reads the features section; the release profile's `strip`
# would drop it before the glue can tell which wasm conventions apply.
export CARGO_PROFILE_RELEASE_STRIP=false
(cd "$root" && cargo +nightly build "${flags[@]}")

mkdir -p "$out"
wasm-bindgen --target no-modules --out-dir "$out" --out-name dutiva_bridge \
  "$target/wasm32-unknown-unknown/$profile/dutiva_bridge.wasm"

# Release only: Binaryen's optimizer (C++; `cargo install wasm-opt
# --locked`) after Rust's own LTO, for speed first (-O3), with the
# features the shared-memory build uses. About 8% off the raw size.
if [[ "$profile" == release ]] && command -v wasm-opt >/dev/null; then
  wasm-opt -O3 --enable-threads --enable-bulk-memory --enable-mutable-globals \
    --enable-sign-ext --enable-nontrapping-float-to-int --enable-reference-types \
    --enable-multivalue "$out/dutiva_bridge_bg.wasm" -o "$out/dutiva_bridge_bg.wasm"
fi
echo "build_web_core: wrote $out ($(wc -c <"$out/dutiva_bridge_bg.wasm") bytes)"

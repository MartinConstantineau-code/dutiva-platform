#!/usr/bin/env bash
# Proves each product's umbrella core feature composes on its own
# (ADR-0031): no hidden dependency on another product's module.
set -euo pipefail

check_target() {
  local label="$1"
  shift
  for feature in store,sync invest wellness hr careers press ops sentinel library preview all-products; do
    echo "== dutiva-core/$label: $feature"
    cargo check -q -p dutiva-core "$@" --no-default-features --features "$feature"
  done
}

check_target native

# Library is the bridge's first typed-stub product build (ADR-0031).
# `core-everything` is transitional while the adapter's conversion helpers
# are still monolithic; the check proves the product feature graph and the
# stubbed surface keep compiling.
echo "== dutiva_bridge/native: library typed stubs"
cargo check -q -p dutiva_bridge --no-default-features --features library,core-everything
cargo test -q -p dutiva_bridge --no-default-features --features library,core-everything \
  --lib product_surface

if rustup target list --installed 2>/dev/null | grep -q wasm32-unknown-unknown; then
  check_target wasm --target wasm32-unknown-unknown
  echo "== dutiva_bridge/wasm: library typed stubs"
  cargo check -q -p dutiva_bridge --target wasm32-unknown-unknown \
    --no-default-features --features library,core-everything
fi

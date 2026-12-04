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
if rustup target list --installed 2>/dev/null | grep -q wasm32-unknown-unknown; then
  check_target wasm --target wasm32-unknown-unknown
fi

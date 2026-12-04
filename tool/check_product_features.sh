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

# Every app is a typed-stub product build (ADR-0031). `core-everything`
# is transitional while the adapter's conversion helpers and ungrouped
# product-level free functions remain; these checks prove the product feature
# graph and the stubbed surface keep compiling. `preview` stays in debug builds only; Invest and
# Wellness's debug entry points are checked separately below.
bridge_features() {
  echo "$1,core-everything"
}

python3 tool/check_product_surface.py

# Android, iOS and desktop read the same per-app native properties. Keep
# those properties present and pointed at the right product before compiling.
for product in invest wellness hr careers press ops sentinel library; do
  props="apps/$product/cargokit.properties"
  for build_type in debug profile release; do
    grep -q "^dutivaBridgeCargoFlags.${build_type}=--no-default-features --features .*\b${product}\b" "$props" \
      || { echo "missing $product $build_type cargo flags in $props" >&2; exit 1; }
  done
done

for product in invest wellness hr careers press ops sentinel library; do
  features="$(bridge_features "$product")"
  echo "== dutiva_bridge/native: $product typed stubs"
  cargo check -q -p dutiva_bridge --no-default-features --features "$features"
done
cargo test -q -p dutiva_bridge --no-default-features --features library,core-everything \
  --lib product_surface

echo "== dutiva_bridge/native: invest and wellness debug previews"
cargo check -q -p dutiva_bridge --no-default-features --features invest,preview,core-everything
cargo check -q -p dutiva_bridge --no-default-features --features wellness,preview,core-everything

if rustup target list --installed 2>/dev/null | grep -q wasm32-unknown-unknown; then
  check_target wasm --target wasm32-unknown-unknown
  for product in invest wellness hr careers press ops sentinel library; do
    features="$(bridge_features "$product")"
    echo "== dutiva_bridge/wasm: $product typed stubs"
    cargo check -q -p dutiva_bridge --target wasm32-unknown-unknown \
      --no-default-features --features "$features"
  done
fi

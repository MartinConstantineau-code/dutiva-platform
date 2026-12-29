#!/usr/bin/env bash
# Proves each product's umbrella core feature composes on its own
# (ADR-0031): no hidden dependency on another product's module. Économie's
# approved UniFFI deferral means its shard checks core/Flutter composition
# without inventing an unused native adapter surface.
#
#   tool/check_product_features.sh           # shared checks plus every product
#   tool/check_product_features.sh shared    # foundation/preview/aggregate checks
#   tool/check_product_features.sh invest    # one product shard
#   tool/check_product_features.sh invest,wellness
#
# DUTIVA_PRODUCT_FEATURE_SHARDS is the same comma-separated shard list when no
# argument is passed; the scoped pre-push hook uses it to avoid unrelated
# product compilation while still failing open to the full list.
set -euo pipefail

products=(invest wellness hr careers press ops sentinel library economie)
raw="${1:-${DUTIVA_PRODUCT_FEATURE_SHARDS:-all}}"
raw="${raw//[[:space:]]/}"

usage() {
  echo "usage: tool/check_product_features.sh [all|shared|PRODUCT[,PRODUCT...]]" >&2
  echo "products: ${products[*]}" >&2
  exit 64
}

shards=()
if [[ "$raw" == "all" ]]; then
  shards=(shared "${products[@]}")
else
  [[ -n "$raw" ]] || usage
  IFS=',' read -r -a requested <<<"$raw"
  for item in "${requested[@]}"; do
    case "$item" in
      shared|invest|wellness|hr|careers|press|ops|sentinel|library|economie) ;;
      *) usage ;;
    esac
  done
  if [[ ",$raw," == *",shared,"* ]]; then
    shards+=(shared)
  fi
  for product in "${products[@]}"; do
    if [[ ",$raw," == *",$product,"* ]]; then
      shards+=("$product")
    fi
  done
fi

check_core_shared() {
  local label="$1"
  shift
  for feature in store,sync preview all-products; do
    echo "== dutiva-core/$label: $feature"
    cargo check -q -p dutiva-core "$@" --no-default-features --features "$feature"
  done
}

check_core_product() {
  local label="$1" product="$2"
  shift 2
  echo "== dutiva-core/$label: $product"
  cargo check -q -p dutiva-core "$@" --no-default-features --features "$product"
}

shared_static_checks() {
  python3 tool/check_product_surface.py
  python3 tool/check_native_product_flags.py
  python3 tool/test_native_product_flags.py
  python3 tool/remote_feature_parity_test.py
}

product_script_check() {
  local product="$1"
  # Android, iOS and desktop read the same per-app native properties. Keep
  # those properties present and pointed at the right product before compiling.
  grep -q -- "--rust-features ${product}" "tool/gen_${product}_bridge.sh" \
    || { echo "tool/gen_${product}_bridge.sh no longer builds the $product feature" >&2; exit 1; }
}

check_invest_binding_surface() {
  local invest_binding="bindings/uniffi/kotlin-invest/ca/dutiva/core/dutiva_uniffi.kt"
  grep -q 'class InvestCore' "$invest_binding" \
    || { echo "Invest's generated UniFFI binding is missing InvestCore" >&2; exit 1; }
  for object in WellnessCore HrCore CareersCore PressCore OpsCore SentinelCore LibraryCore; do
    ! grep -q "class $object" "$invest_binding" \
      || { echo "Invest's generated UniFFI binding contains $object" >&2; exit 1; }
  done
  ! grep -q 'interface SpeechChunkListener' "$invest_binding" \
    || { echo "Invest's generated UniFFI binding contains Wellness's speech stream listener" >&2; exit 1; }
  grep -q 'bindings/uniffi/kotlin-invest' apps/invest-wear/app/build.gradle.kts \
    || { echo "Invest Wear no longer compiles its product binding" >&2; exit 1; }
}

wasm_available() {
  rustup target list --installed 2>/dev/null | grep -q wasm32-unknown-unknown
}

check_shared_shard() {
  check_core_shared native

  echo "== dutiva-uniffi/native: committed all-products bindings"
  cargo check -q -p dutiva-uniffi

  if wasm_available; then
    check_core_shared wasm --target wasm32-unknown-unknown
  fi
}

check_product_shard() {
  local product="$1"

  product_script_check "$product"
  check_core_product native "$product"

  # Every app is a product build (ADR-0031): these checks prove the product
  # feature graph and the generated surface compile without another product's
  # conversion helpers. `preview` stays in debug builds only; Invest and
  # Wellness's debug entry points are checked separately below.
  echo "== dutiva_bridge/native: $product"
  cargo check -q -p dutiva_bridge --no-default-features --features "$product"

  if [[ "$product" == invest || "$product" == wellness ]]; then
    echo "== dutiva_bridge/native: $product debug preview"
    cargo check -q -p dutiva_bridge --no-default-features --features "$product,preview"
  fi

  if [[ "$product" == library ]]; then
    cargo test -q -p dutiva_bridge --no-default-features --features library \
      --lib product_surface
  fi

  if [[ "$product" != economie ]]; then
    echo "== dutiva-uniffi/native: $product"
    cargo check -q -p dutiva-uniffi --no-default-features --features "$product,preview"
  else
    echo "== dutiva-uniffi/native: economie deferred (no native companion surface)"
  fi

  if [[ "$product" == invest ]]; then
    check_invest_binding_surface
  fi

  if wasm_available; then
    check_core_product wasm "$product" --target wasm32-unknown-unknown
    echo "== dutiva_bridge/wasm: $product"
    cargo check -q -p dutiva_bridge --target wasm32-unknown-unknown \
      --no-default-features --features "$product"
  fi
}

shared_static_checks

for shard in "${shards[@]}"; do
  if [[ "$shard" == shared ]]; then
    echo "== product feature shard: shared"
    check_shared_shard
  else
    echo "== product feature shard: $shard"
    check_product_shard "$shard"
  fi
done

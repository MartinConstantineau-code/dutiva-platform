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

# Every app is a product build (ADR-0031): these checks prove the product
# feature graph and the generated surface compile without another product's
# conversion helpers. `preview` stays in debug builds only; Invest and
# Wellness's debug entry points are checked separately below.
bridge_features() {
  echo "$1"
}

python3 tool/check_product_surface.py
python3 tool/check_native_product_flags.py
python3 tool/test_native_product_flags.py
python3 tool/remote_feature_parity_test.py

# Android, iOS and desktop read the same per-app native properties. Keep
# those properties present and pointed at the right product before compiling.
for product in invest wellness hr careers press ops sentinel library; do
  grep -q -- "--rust-features ${product}" "tool/gen_${product}_bridge.sh" \
    || { echo "tool/gen_${product}_bridge.sh no longer builds the $product feature" >&2; exit 1; }
done

for product in invest wellness hr careers press ops sentinel library; do
  features="$(bridge_features "$product")"
  echo "== dutiva_bridge/native: $product"
  cargo check -q -p dutiva_bridge --no-default-features --features "$features"
done
cargo test -q -p dutiva_bridge --no-default-features --features library \
  --lib product_surface

echo "== dutiva_bridge/native: invest and wellness debug previews"
cargo check -q -p dutiva_bridge --no-default-features --features invest,preview
cargo check -q -p dutiva_bridge --no-default-features --features wellness,preview

for product in invest wellness hr careers press ops sentinel library; do
  echo "== dutiva-uniffi/native: $product"
  cargo check -q -p dutiva-uniffi --no-default-features --features "$product,preview"
done
echo "== dutiva-uniffi/native: committed all-products bindings"
cargo check -q -p dutiva-uniffi

invest_binding="bindings/uniffi/kotlin-invest/ca/dutiva/core/dutiva_uniffi.kt"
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

if rustup target list --installed 2>/dev/null | grep -q wasm32-unknown-unknown; then
  check_target wasm --target wasm32-unknown-unknown
  for product in invest wellness hr careers press ops sentinel library; do
    features="$(bridge_features "$product")"
    echo "== dutiva_bridge/wasm: $product"
    cargo check -q -p dutiva_bridge --target wasm32-unknown-unknown \
      --no-default-features --features "$features"
  done
fi

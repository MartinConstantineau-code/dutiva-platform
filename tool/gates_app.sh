#!/usr/bin/env bash
# Product-scoped app gate: proves this app's Rust bridge composition and runs
# only its own Flutter member gate. `--browser` adds that app's compiled
# browser evidence without building the other seven apps; `--linux` adds the
# real Linux runtime drill for the products that have one.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

product="${1:?usage: tool/gates_app.sh <product> [--browser] [--linux]}"
shift
browser=false
linux=false
while (($#)); do
  case "$1" in
    --browser) browser=true ;;
    --linux) linux=true ;;
    *) echo "gates_app: unknown option $1" >&2; exit 64 ;;
  esac
  shift
done

case "$product" in
  invest|wellness|hr|careers|press|ops|sentinel|library|economie) ;;
  *) echo "gates_app: unknown product $product" >&2; exit 64 ;;
esac

step() { printf '\n== %s\n' "$*"; }
run() { step "$*"; "$@"; }

run cargo check -q -p dutiva_bridge --no-default-features --features "$product"
if [[ "$product" == invest || "$product" == wellness ]]; then
  run cargo check -q -p dutiva_bridge --no-default-features --features "$product,preview"
fi
if rustup target list --installed 2>/dev/null | grep -q wasm32-unknown-unknown; then
  run cargo check -q -p dutiva_bridge --target wasm32-unknown-unknown \
    --no-default-features --features "$product"
fi

bash tool/gates_member.sh "apps/$product"

if $browser; then
  case "$product" in
    library) run bash tool/library_browser_matrix.sh ;;
    invest) run bash tool/invest_browser_preview_matrix.sh ;;
  esac
  run bash tool/cross_product_browser_recovery_matrix.sh --apps "$product"
fi

if $linux; then
  case "$product" in
    invest|wellness) run bash tool/linux_native_runtime.sh --apps "$product" ;;
    *) echo "gates_app: no Linux runtime drill is defined for $product" >&2; exit 64 ;;
  esac
fi

step "$product app gate passed"

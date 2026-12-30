#!/usr/bin/env bash
# Builds the selected products' current release-WASM browser shells (all nine by default)
# with synthetic unreachable-loopback Supabase configuration, then runs the cross-product confirmed
# browser-vault recovery matrix in Chromium, Firefox and WebKit. The builds
# are deliberate: a green run is evidence for this tree, not stale artifacts.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

apps=(careers economie hr invest library ops press sentinel wellness)
while (($#)); do
  case "$1" in
    --apps)
      (($# >= 2)) || { echo "cross_product_browser_recovery_matrix: --apps needs a value" >&2; exit 64; }
      IFS=, read -ra apps <<<"$2"
      ((${#apps[@]})) || { echo "cross_product_browser_recovery_matrix: --apps needs a product" >&2; exit 64; }
      shift 2
      ;;
    *) echo "cross_product_browser_recovery_matrix: unknown option $1" >&2; exit 64 ;;
  esac
done

for app in "${apps[@]}"; do
  case "$app" in
    careers|economie|hr|invest|library|ops|press|sentinel|wellness) ;;
    *) echo "cross_product_browser_recovery_matrix: unsupported app $app" >&2; exit 64 ;;
  esac
done
export DUTIVA_BROWSER_PRODUCTS="$(IFS=,; echo "${apps[*]}")"

python3 - <<'PY'
from importlib.metadata import version
parts = tuple(int(piece) for piece in version('playwright').split('.')[:3])
if parts < (1, 66, 1):
    raise SystemExit('cross-product browser recovery matrix: Python Playwright 1.66.1 or newer is required')
PY


for app in "${apps[@]}"; do
  bash tool/build_web_core.sh "$app"
  (
    cd "apps/$app"
    flutter build web --release --wasm --no-web-resources-cdn --base-href /app/ \
      --dart-define=SUPABASE_URL=http://127.0.0.1:1 \
      --dart-define=SUPABASE_ANON_KEY=browser-matrix-anon-key
  )
done

python3 tool/test_cross_product_browser_recovery.py

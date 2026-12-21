#!/usr/bin/env bash
# Builds every product's current release-WASM browser shell with synthetic unreachable-loopback
# Supabase configuration, then runs the cross-product confirmed
# browser-vault recovery matrix in Chromium, Firefox and WebKit. The builds
# are deliberate: a green run is evidence for this tree, not stale artifacts.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

python3 - <<'PY'
from importlib.metadata import version
parts = tuple(int(piece) for piece in version('playwright').split('.')[:3])
if parts < (1, 66, 1):
    raise SystemExit('cross-product browser recovery matrix: Python Playwright 1.66.1 or newer is required')
PY

for app in careers hr invest library ops press sentinel wellness; do
  bash tool/build_web_core.sh "$app"
  (
    cd "apps/$app"
    flutter build web --release --wasm --no-web-resources-cdn --base-href /app/ \
      --dart-define=SUPABASE_URL=http://127.0.0.1:1 \
      --dart-define=SUPABASE_ANON_KEY=browser-matrix-anon-key
  )
done

python3 tool/test_cross_product_browser_recovery.py

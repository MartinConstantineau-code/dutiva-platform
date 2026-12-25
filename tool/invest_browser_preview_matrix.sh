#!/usr/bin/env bash
# Builds Invest's exact debug-only preview browser artifact from current
# source, then runs its real Chromium/Firefox/WebKit matrix for copyable-text
# accessibility and the realized-export date-line boundary. The preview core
# feature is intentionally absent from release builds, so this is browser-engine
# evidence for preview-accessible behavior, not release or production evidence.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

python3 - <<'PY'
from importlib.metadata import version
parts = tuple(int(piece) for piece in version('playwright').split('.')[:3])
if parts < (1, 66, 1):
    raise SystemExit('invest browser preview matrix: Python Playwright 1.66.1 or newer is required')
PY

bash tool/build_web_core.sh invest --dev
(
  cd apps/invest
  flutter build web --debug --wasm --no-web-resources-cdn \
    --dart-define=DUTIVA_PREVIEW=true \
    --dart-define=DUTIVA_PREVIEW_NOW=2027-01-15T12:00:00 \
    --base-href /app/
)
python3 apps/invest/test/browser_copyable_text.py

#!/usr/bin/env bash
# Builds Library's exact production-shaped release-WASM browser artifact from
# current source, then runs its real Chromium/Firefox/WebKit matrix. The build
# steps are deliberate: the matrix refuses a stale non-checked-in web core, so
# a green run is evidence for this tree rather than for an old artifact.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

python3 - <<'PY'
from importlib.metadata import version
parts = tuple(int(piece) for piece in version('playwright').split('.')[:3])
if parts < (1, 66, 1):
    raise SystemExit('library browser matrix: Python Playwright 1.66.1 or newer is required')
PY

bash tool/build_web_core.sh library
(
  cd apps/library
  flutter build web --release --wasm --no-web-resources-cdn --base-href /app/
)
python3 apps/library/test/browser_app_matrix.py

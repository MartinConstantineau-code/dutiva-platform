#!/usr/bin/env bash
# Builds Invest's signed-in release-WASM browser artifact from current source,
# then runs its real Chromium/Firefox/WebKit matrix against disposable
# loopback PostgreSQL/PostgREST infrastructure. The fixture proves the
# authenticated browser export path and browser-zone behavior; it is not a
# Supabase project, production deployment, production migration or member-data
# test.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

python3 - <<'PY'
from importlib.metadata import version
parts = tuple(int(piece) for piece in version('playwright').split('.')[:3])
if parts < (1, 66, 1):
    raise SystemExit('invest signed browser export matrix: Python Playwright 1.66.1 or newer is required')
PY

port_file="$(mktemp)"
python3 - "$port_file" <<'PY' &
import pathlib
import socket
import sys
import time

sock = socket.socket()
sock.bind(('127.0.0.1', 0))
sock.listen()
pathlib.Path(sys.argv[1]).write_text(str(sock.getsockname()[1]))
time.sleep(3600)
PY
holder=$!
cleanup() {
  if [[ -n "${holder:-}" ]]; then kill "$holder" 2>/dev/null || true; fi
  rm -f "$port_file"
}
trap cleanup EXIT
for _ in $(seq 1 50); do
  [[ -s "$port_file" ]] && break
  sleep 0.1
done
port="$(cat "$port_file")"
if [[ -z "$port" ]]; then
  echo "invest signed browser export matrix: could not reserve a loopback port" >&2
  exit 1
fi

bash tool/build_web_core.sh invest
(
  cd apps/invest
  flutter build web --release --wasm --no-web-resources-cdn \
    --dart-define=SUPABASE_URL="http://127.0.0.1:${port}" \
    --dart-define=SUPABASE_ANON_KEY=fixture-anon-key \
    --base-href /app/
)
kill "$holder"
wait "$holder" 2>/dev/null || true
holder=""
DUTIVA_INVEST_BROWSER_PORT="$port" python3 apps/invest/test/browser_signed_export.py

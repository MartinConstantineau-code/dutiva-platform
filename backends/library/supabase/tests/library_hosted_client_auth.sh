#!/usr/bin/env bash
# Runs Library's core sign-in code and hosted device-registration flow against
# the disposable local Supabase stack. The anon key stays in the child process
# environment and is never printed.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
PROJECT="$ROOT/backends/library"
CLI="${SUPABASE_CLI:-/home/ubuntu/toolchain/supabase-cli/node_modules/@supabase/cli-linux-x64/bin/supabase}"
export PATH="/home/ubuntu/.nvm/versions/node/v24.22.3/bin:$PATH"

started=0
if ! (cd "$PROJECT" && "$CLI" status -o json >/dev/null 2>&1); then
  (cd "$PROJECT" && "$CLI" start >/dev/null)
  started=1
fi
cleanup() {
  if [[ "$started" == 1 ]]; then
    (cd "$PROJECT" && "$CLI" stop >/dev/null) || true
  fi
}
trap cleanup EXIT

(cd "$PROJECT" && "$CLI" db reset --yes >/dev/null)

status_json="$(cd "$PROJECT" && "$CLI" status -o json)"
api_url="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["API_URL"])' <<<"$status_json")"
anon_key="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["ANON_KEY"])' <<<"$status_json")"
mailpit_url="$(python3 -c 'import json,sys; print(json.load(sys.stdin).get("MAILPIT_URL", "http://127.0.0.1:54324"))' <<<"$status_json")"

cd "$ROOT"
env \
  LIBRARY_AUTH_API_URL="$api_url" \
  LIBRARY_AUTH_ANON_KEY="$anon_key" \
  LIBRARY_AUTH_MAILPIT_URL="$mailpit_url" \
  cargo test -q -p dutiva-core --no-default-features --features library \
    library_hosted_sign_in_code_against_local_supabase -- --ignored --nocapture

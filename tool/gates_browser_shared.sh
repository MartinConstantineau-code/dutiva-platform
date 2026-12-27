#!/usr/bin/env bash
# Shared non-product browser/filesystem gates. Product-shaped compiled browser
# shells are separate scripts so CI and product work can run only the relevant
# product shard; this script keeps the genuinely shared or already lightweight
# browser contracts together.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

step() { printf '\n== %s\n' "$*"; }
run() { step "$*"; "$@"; }

run flutter pub get
run python3 packages/dutiva_files/tool/filesystem_test.py
chrome="${CHROME_EXECUTABLE:-}"
if [[ -z "$chrome" ]]; then
  for candidate in google-chrome chromium chromium-browser; do
    if command -v "$candidate" >/dev/null 2>&1; then
      chrome="$(command -v "$candidate")"
      break
    fi
  done
fi
if [[ -z "$chrome" ]]; then
  echo "Chrome is required for packages/dutiva_voice/test/browser_speech_test.dart" >&2
  exit 1
fi
step "packages/dutiva_voice: browser speech tests (real Chrome)"
(
  cd packages/dutiva_voice
  CHROME_EXECUTABLE="$chrome" flutter test --platform chrome test/browser_speech_test.dart
)
run env CHROME_BIN="$chrome" python3 apps/invest/test/browser_vault.py
run python3 apps/invest/test/browser_vault_matrix.py
run env CHROME_BIN="$chrome" python3 tool/test_cross_product_browser_isolation.py

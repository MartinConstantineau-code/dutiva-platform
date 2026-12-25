#!/usr/bin/env bash
# Runs AGENTS.md's "Before committing" gates, in order, and stops at the
# first that fails. The same list CI's `gates-*` jobs run, so a push that
# passes here passes there.
#
#   tool/gates.sh            # everything (minutes: the Flutter tests dominate)
#   tool/gates.sh --quick    # Rust fmt/clippy/test, the generated-file checks and docs
#   tool/gates.sh --rust     # the Rust workspace only
#   tool/gates.sh --dart     # the Dart gates only
#
# Runs on Linux (WSL here): the Rust tests do not link on a Windows host
# (README, Machine setup). The local-voice and shelf_jxl gates run only
# when their inputs are present (June's pinned tree; tool/fetch_libjxl.sh),
# as AGENTS.md asks whenever that code moved.
#
# The pre-push hook (.githooks/pre-push) runs `--quick`; turn it on once
# per clone with `git config core.hooksPath .githooks`.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

mode="${1:-all}"
rust=false
dart=false
quick=false
case "$mode" in
  all) rust=true; dart=true ;;
  --quick) rust=true; dart=true; quick=true ;;
  --rust) rust=true ;;
  --dart) dart=true ;;
  *) echo "usage: tool/gates.sh [--quick|--rust|--dart]" >&2; exit 64 ;;
esac

step() { printf '\n== %s\n' "$*"; }
run() { step "$*"; "$@"; }

# Every Dart app and package with its own pubspec (the workspace's members).
dart_members() {
  sed -n 's/^  - //p' pubspec.yaml
}

if $rust; then
  run cargo fmt --all --check
  run cargo clippy --all-targets -- -D warnings
  run cargo test
  if ! $quick; then
    run python3 tool/vault_snapshot_blockdevice_test.py
  fi
  run tool/check_product_features.sh
  # Known vulnerabilities, banned crates and where crates come from (deny.toml).
  # Dependency security is a required gate: a missing checker is a failed
  # environment, never a silent pass.
  if ! command -v cargo-deny >/dev/null; then
    echo "missing: cargo-deny (cargo install --locked cargo-deny)" >&2
    exit 1
  fi
  run cargo deny --workspace check advisories bans sources
  # The core in the browser (ADR-0008).
  if rustup target list --installed 2>/dev/null | grep -q wasm32-unknown-unknown; then
    run cargo clippy -p dutiva-core --target wasm32-unknown-unknown --features preview -- -D warnings
  else
    step "skipped: wasm32 clippy (rustup target add wasm32-unknown-unknown)"
  fi
  # Library's JPEG XL (ADR-0029), when libjxl's source is fetched.
  if [[ -d third_party/libjxl ]]; then
    run cargo clippy -p dutiva-jxl -p dutiva-core --features dutiva-core/shelf_jxl --all-targets -- -D warnings
    run cargo test -p dutiva-jxl -p dutiva-core --features dutiva-core/shelf_jxl
  else
    step "skipped: shelf_jxl (run tool/fetch_libjxl.sh when shelf or dutiva-jxl moved)"
  fi
  if ! $quick; then
    run cargo clippy -p dutiva-speech --features local-voice,dutiva-core/wellness --all-targets -- -D warnings
    run cargo test -p dutiva-speech --features local-voice,dutiva-core/wellness
  fi
fi

if $dart; then
  run dart run tool/check_docs.dart
  # The acceptance snapshot is historical; check its independent index identities
  # without requiring current ADR lines to remain frozen.
  run python3 tool/check_acceptance_index.py --matrix-only
  run python3 tool/test_acceptance_index.py
  run python3 tool/backend_edge_config_test.py
  run python3 tool/sentinel_config_test.py
  run python3 tool/press_ops_migration_contract_test.py
  run python3 tool/hr_migration_contract_test.py
  run python3 tool/invest_migration_contract_test.py
  run python3 tool/wellness_migration_contract_test.py
  run python3 tool/library_migration_contract_test.py
  run python3 tool/migration_contract_scanner_test.py
  run python3 tool/request_envelope_contract_test.py
  run python3 tool/sentinel_migration_contract_test.py
  run python3 tool/check_cross_product_isolation.py
  run python3 tool/cross_product_isolation_test.py
  run python3 tool/check_backend_project_isolation.py
  run python3 tool/backend_project_isolation_test.py
  run python3 backends/hr/scripts/check_legacy_boundary.py
  run python3 backends/hr/scripts/check_legacy_boundary_test.py
  run python3 tool/ci_static_contracts_test.py
  run python3 tool/test_deploy_immutability.py
  run python3 -m unittest tool/test_vercel_deploy.py
  run python3 tool/test_invest_app_links.py
  run dart run tool/check_assistant.dart
  run python3 tool/check_copyable_text.py
  run python3 tool/check_copyable_text_test.py
  run dart run tool/check_wording.dart
  run dart run tool/gen_tokens.dart --check
  run dart run tool/gen_mira.dart --check
  run dart run tool/gen_strings.dart --check
  run dart run tool/gen_pronunciation.dart --check
  run dart run tool/gen_crisis.dart --check
  run dart run tool/fr_review.dart --check
  run dart run tool/check_pwa.dart
  run dart run tool/check_voice_builds.dart
  run dart run tool/frb_pool.dart --check
  if ! $quick; then
    run flutter pub get
    for member in $(dart_members); do
      step "$member: format, analyze, test"
      (
        cd "$member"
        dirs=(lib)
        [[ -d test ]] && dirs+=(test)
        dart format --set-exit-if-changed "${dirs[@]}"
        flutter analyze
        if [[ -d test ]]; then flutter test; fi
      )
    done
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
    run bash tool/library_browser_matrix.sh
    run bash tool/invest_browser_preview_matrix.sh
    run bash tool/cross_product_browser_recovery_matrix.sh
    run bash tool/linux_native_runtime.sh
  fi
fi

step "all gates passed"

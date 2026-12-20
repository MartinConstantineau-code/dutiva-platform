#!/usr/bin/env bash
# ADR-0037 validation entry point. Local fixture success is not release approval.
set -euo pipefail
tool=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
case "${1:-local}" in
  python)
    python - <<'PYDEP'
try:
    import cryptography
except ImportError:
    raise SystemExit('missing: cryptography==51.0.1 (python3 -m pip install --user cryptography==51.0.1)')
if cryptography.__version__ != '51.0.1':
    raise SystemExit('cryptography must be exactly 51.0.1 for the pinned Sentinel enrollment lab')
PYDEP
    python -W error::ResourceWarning -m unittest discover -s "$tool" -p 'sentinel_*_test.py' -v
    ;;
  node)
    node --test "$tool/sentinel_command_contract.test.mjs" \
      "$tool/sentinel_receipt_contract.test.mjs" \
      "$tool/sentinel_integration_contract.test.mjs" \
      "$tool/sentinel_package_contract.test.mjs" \
      "$tool/sentinel_update_contract.test.mjs" \
      "$tool/sentinel_health_contract.test.mjs" \
      "$tool/sentinel_backend_candidate/managed_enrollment_proof.test.mjs" \
      "$tool/sentinel_backend_candidate/managed_enrollment_renewal_proof.test.mjs" \
      "$tool/sentinel_backend_candidate/managed_enrollment_rotation_proof.test.mjs" \
      "$tool/sentinel_backend_candidate/managed_enrollment_service.test.mjs"
    ;;
  rust)
    tmp=$(mktemp -d)
    trap 'rm -rf -- "$tmp"' EXIT
    rustc --edition=2024 --test "$tool/../core/dutiva-core/src/sentinel_management.rs" -o "$tmp/tests"
    "$tmp/tests"
    ;;
  native)
    # Required mode rejects any skip, not just assertion failures.
    cd "$tool"
    python - <<'PY'
import unittest
from sentinel_linux_firewall_lab import NativeLab
result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(NativeLab))
if not result.wasSuccessful() or result.skipped or result.testsRun != 18:
    raise SystemExit('Native firewall gate did not execute and pass all eighteen tests')
PY
    ;;
  local)
    bash "$tool/sentinel_validate.sh" python
    bash "$tool/sentinel_validate.sh" node
    python "$tool/sentinel_linux_firewall_lab.py"
    echo 'Fixture run only: Rust, strict native gate, PostgreSQL and Deno must be validated separately.'
    ;;
  *) echo 'Usage: bash tool/sentinel_validate.sh {local|python|node|rust|native}' >&2; exit 2 ;;
esac

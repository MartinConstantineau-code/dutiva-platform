#!/usr/bin/env bash
# Runs a gate only when tool/gate_scope.py says the changed files can affect
# it. A skip is a successful no-op so CI keeps the independent job visible
# without paying its build cost.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

kind="${1:?usage: tool/run_scoped.sh <member|browser|linux|backend> <name> <command> [args...]}"
name="${2:?usage: tool/run_scoped.sh <member|browser|linux|backend> <name> <command> [args...]}"
shift 2
(($#)) || { echo "run_scoped: missing command" >&2; exit 64; }

set +e
python3 tool/gate_scope.py "$kind" "$name"
scope_rc=$?
set -e
case "$scope_rc" in
  0) exec "$@" ;;
  1) exit 0 ;;
  *)
    echo "run_scoped: scope resolver failed ($scope_rc); running fail-open" >&2
    exec "$@"
    ;;
esac

#!/usr/bin/env bash
# Stages the generated Swift (bindings/uniffi/swift) into this package and
# runs its tests against the host build of the core.
#
#   cargo build -p dutiva-uniffi
#   DUTIVA_LIB_DIR=<cargo target>/debug bindings/uniffi/swift-check/run.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
gen="$here/../swift"
mkdir -p "$here/Sources/DutivaCore"
cp "$gen/DutivaCoreFFI.h" "$here/Sources/DutivaCoreFFI/include/DutivaCoreFFI.h"
cp "$gen/DutivaCore.swift" "$here/Sources/DutivaCore/DutivaCore.swift"
cd "$here"
swift test "$@"

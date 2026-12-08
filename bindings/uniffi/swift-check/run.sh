#!/usr/bin/env bash
# Stages the generated Swift (bindings/uniffi/swift, and the design tokens
# from packages/dutiva_design/native) into this package and runs its tests
# against the host build of the core.
#
#   cargo build -p dutiva-uniffi
#   DUTIVA_LIB_DIR=<cargo target>/debug bindings/uniffi/swift-check/run.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
gen="$here/../swift"
if [[ -n "${DUTIVA_LIB_DIR:-}" ]]; then
  export DUTIVA_LIB_DIR="$(cd "$DUTIVA_LIB_DIR" && pwd)"
fi
mkdir -p "$here/Sources/DutivaCore"
cp "$gen/DutivaCoreFFI.h" "$here/Sources/DutivaCoreFFI/include/DutivaCoreFFI.h"
cp "$gen/DutivaCore.swift" "$here/Sources/DutivaCore/DutivaCore.swift"
design="$here/../../../packages/dutiva_design/native"
mkdir -p "$here/Sources/DutivaDesign" "$here/Sources/WellnessDesign"
cp "$design/swift/DutivaTokens.swift" "$here/Sources/DutivaDesign/DutivaTokens.swift"
cp "$design/wellness/swift/WellnessTokens.swift" "$here/Sources/WellnessDesign/WellnessTokens.swift"
cd "$here"
swift test "$@"

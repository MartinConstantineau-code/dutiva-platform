#!/usr/bin/env bash
# Runs the ordinary Dart format/analyze/test gate for one workspace member.
# This is the unit CI shards by app/package; tool/gates.sh remains the full
# platform sweep for shared or release validation.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

member="${1:?usage: tool/gates_member.sh <workspace-member>}"
if ! grep -qx "  - $member" pubspec.yaml; then
  echo "gates_member: $member is not a pub workspace member" >&2
  exit 64
fi

step() { printf '\n== %s\n' "$*"; }

step "flutter pub get (workspace resolution)"
flutter pub get

step "$member: format, analyze, test"
cd "$root/$member"
dirs=(lib)
[[ -d test ]] && dirs+=(test)
dart format --set-exit-if-changed "${dirs[@]}"
flutter analyze
if [[ -d test ]]; then
  flutter test
fi

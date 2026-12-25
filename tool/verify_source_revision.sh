#!/usr/bin/env bash
# Verifies that a deployment input is exactly one committed git revision.
# Prints that revision on stdout; anything else is a failure on stderr.
set -euo pipefail

if (($# != 2)); then
  echo "verify_source_revision: usage: verify_source_revision.sh <name> <path>" >&2
  exit 64
fi

name="$1"
path="$2"

if [[ ! -d "$path" ]] || ! git -C "$path" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "verify_source_revision: $name is not a git worktree: $path" >&2
  exit 1
fi

head="$(git -C "$path" rev-parse HEAD)"
if ! [[ "$head" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]; then
  echo "verify_source_revision: $name has no immutable commit revision" >&2
  exit 1
fi

if [[ -n "$(git -C "$path" status --porcelain)" ]]; then
  echo "verify_source_revision: $name is dirty; production inputs must be committed exactly" >&2
  exit 1
fi

printf '%s\n' "$head"

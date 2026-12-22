#!/usr/bin/env bash
# Fetches exactly one reviewed commit object for a deployment input. The pin's
# length selects the repository object format (SHA-1 or SHA-256); no mutable
# branch, tag or uncommitted worktree is an input.
set -euo pipefail

if (($# != 4)); then
  echo "checkout_pinned_source: usage: checkout_pinned_source.sh <name> <commit> <url> <directory>" >&2
  exit 64
fi

name="$1"
sha="$2"
url="$3"
dir="$4"

if ! [[ "$sha" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]; then
  echo "checkout_pinned_source: missing or invalid pinned commit for $name" >&2
  exit 1
fi
format=sha1
if ((${#sha} == 64)); then
  format=sha256
fi
if [[ -e "$dir" ]]; then
  echo "checkout_pinned_source: $dir already exists; refusing reused deployment input state" >&2
  exit 1
fi

mkdir -p "$(dirname "$dir")"
git init -q --object-format="$format" "$dir"
git -C "$dir" fetch --depth 1 "$url" "$sha"
git -C "$dir" checkout -q --detach FETCH_HEAD
actual="$(git -C "$dir" rev-parse HEAD)"
if [[ "$actual" != "$sha" ]]; then
  echo "checkout_pinned_source: $name fetched $actual instead of the pinned commit" >&2
  exit 1
fi
if [[ "$(git -C "$dir" cat-file -t "$sha")" != commit ]]; then
  echo "checkout_pinned_source: $name pin is not a commit" >&2
  exit 1
fi
printf '%s\n' "$actual"

#!/usr/bin/env bash
# Scoped pre-push entrypoint. Git supplies one pushed ref per stdin line:
# <local ref> <local sha> <remote ref> <remote sha>. Rust's workspace gate is
# the dominant quick-hook cost, so it runs only when the pushed files can
# affect it. Product-specific bridge inputs further limit feature-composition
# validation to the affected product shard. Rust-free static/generated/docs
# gates still run every push; unresolved revision input fails open to the full
# --quick sweep.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

zero=0000000000000000000000000000000000000000
tmp="$(mktemp)"
trap 'rm -f -- "$tmp"' EXIT
unknown=false
seen=false

while read -r _local_ref local_sha _remote_ref remote_sha; do
  seen=true
  # A deletion has no new tree to validate.
  [[ "$local_sha" == "$zero" ]] && continue
  if [[ "$remote_sha" != "$zero" ]]; then
    if ! git diff --name-only "$remote_sha" "$local_sha" >>"$tmp" 2>/dev/null; then
      unknown=true
    fi
    continue
  fi

  base=""
  for candidate in origin/main main; do
    if base="$(git merge-base "$candidate" "$local_sha" 2>/dev/null)" && [[ -n "$base" ]]; then
      break
    fi
    base=""
  done
  if [[ -n "$base" ]]; then
    if ! git diff --name-only "$base" "$local_sha" >>"$tmp" 2>/dev/null; then
      unknown=true
    fi
  else
    unknown=true
  fi
done

run_gate() {
  if [[ "${DUTIVA_PRE_PUSH_DRY_RUN:-}" == 1 ]]; then
    printf '%s\n' "$*"
  else
    exec "$@"
  fi
}

if ! $seen || $unknown; then
  echo "pre-push: cannot scope pushed files; running full quick gates"
  rm -f -- "$tmp"
  trap - EXIT
  run_gate tool/gates.sh --quick
  exit 0
fi

# An empty push normally never reaches the hook. Treat one as no Rust input
# rather than skipping the static contract surface.
export DUTIVA_GATE_SCOPE_FILES_FILE="$tmp"
set +e
python3 tool/gate_scope.py rust workspace
scope_rc=$?
set -e
case "$scope_rc" in
  0) mode=--quick ;;
  1) mode=--quick-static ;;
  *)
    echo "pre-push: scope resolver failed ($scope_rc); running full quick gates" >&2
    mode=--quick
    ;;
esac

# Product-specific bridge inputs only need that product's feature-composition
# shard. Shared core/workspace inputs resolve every product conservatively;
# resolver errors leave the variable unset, which means the full sweep.
if [[ "$mode" == --quick ]]; then
  products=(invest wellness hr careers press ops sentinel library economie)
  affected_products=()
  product_scope_failed=false
  for product in "${products[@]}"; do
    set +e
    python3 tool/gate_scope.py rust-product "$product" >/dev/null
    product_rc=$?
    set -e
    case "$product_rc" in
      0) affected_products+=("$product") ;;
      1) ;;
      *) product_scope_failed=true ;;
    esac
  done
  if ! $product_scope_failed && ((${#affected_products[@]} > 0)) && ((${#affected_products[@]} < ${#products[@]})); then
    export DUTIVA_PRODUCT_FEATURE_SHARDS="$(IFS=,; echo "${affected_products[*]}")"
    echo "pre-push: Rust feature shards: $DUTIVA_PRODUCT_FEATURE_SHARDS"
  fi
fi

rm -f -- "$tmp"
trap - EXIT
run_gate tool/gates.sh "$mode"

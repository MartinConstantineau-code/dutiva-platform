#!/usr/bin/env bash
# Product-scoped Supabase backend operations for the consolidated backends.
# This script is deliberately narrow: it inventories remote edge functions
# and migration-ledger names, and deploys edge functions from the matching
# product directory. It never pushes database migrations and never uses
# --prune, so it cannot delete a remote function or mutate a product schema.
#
#   SUPABASE_ACCESS_TOKEN=... tool/backend_deploy.sh inventory [product|all]
#   SUPABASE_ACCESS_TOKEN=... tool/backend_deploy.sh deploy-functions <product|all> [function ...]
#
# Products: hr invest wellness press ops sentinel. The access token stays in
# the environment; do not write it to this repository. Function deployment
# uses Supabase's server-side bundler (--use-api), so no Docker daemon or
# GitLab runner is needed.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"

product_ref() {
  case "$1" in
    hr) echo khtwpxnvziiyplaflwru ;;
    invest) echo agzqfnalvgzlyhclwllm ;;
    wellness) echo oxvlggxlovwcdrzfgmcm ;;
    press) echo eaiznmniqpqajmxjipnm ;;
    ops) echo gihgqwxcrpvnlabnhfdx ;;
    sentinel) echo jtvclevrecfdfsszodyl ;;
    *) return 1 ;;
  esac
}

products=(hr invest wellness press ops sentinel)
mode="${1:-}"
target="${2:-all}"
if [[ "$mode" == deploy-functions ]]; then
  target="${2:?name a product or all}"
  shift 2
  functions=("$@")
else
  functions=()
fi

if [[ "$mode" != inventory && "$mode" != deploy-functions ]]; then
  echo "Usage: tool/backend_deploy.sh {inventory [product|all]|deploy-functions <product|all> [function ...]}" >&2
  exit 64
fi

case "$target" in
  all) selected=("${products[@]}") ;;
  *)
    ref="$(product_ref "$target" 2>/dev/null)" || {
      echo "backend_deploy: unknown product $target" >&2
      exit 64
    }
    selected=("$target")
    ;;
esac

: "${SUPABASE_ACCESS_TOKEN:?set SUPABASE_ACCESS_TOKEN in the environment}"
export SUPABASE_ACCESS_TOKEN

inventory_one() {
  local product="$1" ref
  ref="$(product_ref "$product")"
  echo "== $product ($ref) functions =="
  npx -y supabase functions list --remote="$ref" --workdir "$root/backends/$product" --output-format json
  echo "== $product ($ref) migration ledger =="
  npx -y supabase migration list --remote="$ref" --workdir "$root/backends/$product" --output-format json
}

deploy_one() {
  local product="$1" ref
  shift
  ref="$(product_ref "$product")"
  echo "== deploying $product functions to $ref =="
  local import_map=()
  if [[ -f "$root/backends/$product/supabase/functions/deno.json" ]]; then
    import_map=(--import-map "$root/backends/$product/supabase/functions/deno.json")
  fi
  npx -y supabase functions deploy "$@" --remote="$ref" --workdir "$root/backends/$product" --use-api --yes "${import_map[@]}"
}

case "$mode" in
  inventory)
    status=0
    for product in "${selected[@]}"; do
      inventory_one "$product" || status=1
    done
    exit "$status"
    ;;
  deploy-functions)
    for product in "${selected[@]}"; do deploy_one "$product" "${functions[@]}"; done
    ;;
  *)
    echo "Usage: tool/backend_deploy.sh {inventory [product|all]|deploy-functions <product|all> [function ...]}" >&2
    exit 64
    ;;
esac

#!/usr/bin/env bash
# Assembles and deploys every web surface from the one Vercel project
# (ADR-0027): the site on dutiva.ca, HR's React build for the routes it
# keeps there, each Flutter web app on its own subdomain at /app, and
# wellness. and invest.dutiva.ca whole: their app at /app and their
# product's React site everywhere else (amended 2026-11-28; they had
# projects of their own until then), with Invest's daily sweep.
# deploy/vercel.dart writes the routing; deploy/middleware.js and
# deploy/sw.js ship beside it.
#
#   tool/deploy_web.sh [--build hr,careers,press,ops,sentinel,library,wellness,invest|all]
#                      [--react <HR React repo>] [--no-react-build] [--no-react]
#                      [--sites wellness,invest|all] [--wellness-site <repo>]
#                      [--invest-site <repo>]
#                      [--site <dir>] [--test-hosts] [--no-deploy] [--prod]
#                      [--allow-incomplete-web] [--vault-passkey-preview]
#
# --build       the Flutter apps to build first (base /app/). Every app with
#               a build in apps/<app>/build/web is deployed either way:
#               one deploy carries every app.
# --react       HR's React repo (default ../dutiva-hr), built with
#               `npm run build` unless --no-react-build; --no-react leaves
#               its routes out.
# --sites       the products' React sites to build first (`npm run build`
#               in their repos, default ../wellness and ../invest beside this
#               one). A hosted app's site ships from its repo's dist/ either
#               way, its app's old copy (dist/app) left out.
# --site        the static site's directory, with public/ and vercel.json
#               (default site/).
# --test-hosts  a preview whose host rules answer the `x-dutiva-host`
#               request header instead (a preview has one address). Never
#               with --prod.
# --no-deploy   assemble only (build/deploy, ignored by Git).
# --prod        deploy to production; without it, a preview.
# --allow-incomplete-web
#               let a preview carry a build without its device-model
#               runtime files, with a warning. Never with --prod.
# --vault-passkey-preview
#               build Invest with ADR-0032's passkey-sealed vault preview.
#               Invest must be rebuilt in the same run. Never with --prod.
#
# For each app built, the script first prepares the browser assets itself:
# the core bridge is rebuilt, and Wellness/Invest have their pinned model
# runtimes refreshed. A production deploy never ships a build with those
# runtime files missing; --allow-incomplete-web is for previews only.
# From Windows PowerShell, run tool\deploy_web.ps1 with the same options: it
# reports this script's real exit code.
# Needs: Flutter, Node (for the React build), VERCEL_TOKEN for the
# documented Vercel REST API deployment, and for each server-backed app
# its public Supabase address and publishable key in <APP>_SUPABASE_URL and <APP>_SUPABASE_ANON_KEY
# (HR uses HR_*; Press, Ops, Sentinel, Wellness and Invest use their own
# names). Invest's React site may take its public key in its JWT form,
# INVEST_SITE_ANON_KEY (it falls back to INVEST_SUPABASE_ANON_KEY). A
# publishable key is public; never a service or secret key. Library has no backend yet,
# but its testing build runs the real core and keeps files on the device
# (ADR-0028, decision 1), so it ships its core.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
all_apps=(hr careers press ops sentinel library wellness invest)
hosted_apps=(wellness invest)
build=()
sites=()
wellness_site="$root/../wellness"
invest_site="$root/../invest"
react="$root/../dutiva-hr"
react_build=1
site="$root/site"
test_hosts=
deploy=1
prod=
allow_incomplete=
vault_passkey_preview=

while (($#)); do
  case "$1" in
    --build)
      [[ "$2" == all ]] && build=("${all_apps[@]}") || IFS=, read -ra build <<<"$2"
      shift 2 ;;
    --react) react="$2"; shift 2 ;;
    --sites)
      [[ "$2" == all ]] && sites=("${hosted_apps[@]}") || IFS=, read -ra sites <<<"$2"
      shift 2 ;;
    --wellness-site) wellness_site="$2"; shift 2 ;;
    --invest-site) invest_site="$2"; shift 2 ;;
    --no-react-build) react_build=; shift ;;
    --no-react) react=; shift ;;
    --site) site="$2"; shift 2 ;;
    --test-hosts) test_hosts=1; shift ;;
    --no-deploy) deploy=; shift ;;
    --prod) prod=1; shift ;;
    --allow-incomplete-web) allow_incomplete=1; shift ;;
    --vault-passkey-preview) vault_passkey_preview=1; shift ;;
    *) echo "deploy_web: unknown option $1" >&2; exit 64 ;;
  esac
done
[[ -n "$prod" && -n "$test_hosts" ]] && { echo "deploy_web: --test-hosts is for a preview only" >&2; exit 64; }
[[ -n "$prod" && -n "$allow_incomplete" ]] && {
  echo "deploy_web: --allow-incomplete-web is for a preview only" >&2; exit 64; }
[[ -n "$prod" && -n "$vault_passkey_preview" ]] && {
  echo "deploy_web: --vault-passkey-preview is for a preview only" >&2; exit 64; }
if [[ -n "$vault_passkey_preview" && " ${build[*]} " != *" invest "* ]]; then
  echo "deploy_web: --vault-passkey-preview needs Invest rebuilt in the same run (--build invest or all)" >&2
  exit 64
fi
[[ -f "$site/public/index.html" && -f "$site/vercel.json" ]] || {
  echo "deploy_web: $site has no public/index.html and vercel.json" >&2; exit 1; }

# Production inputs are exact committed revisions, never whatever mutable
# worktree happened to be beside this one. The helper is separate so the
# contract is executable evidence rather than a comment.
require_source_revision() {
  bash "$root/tool/verify_source_revision.sh" "$1" "$2"
}

input_revision_status() {
  local path="$1" head dirty
  if [[ -d "$path" ]] && git -C "$path" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    head="$(git -C "$path" rev-parse HEAD)"
    dirty=0
    [[ -z "$(git -C "$path" status --porcelain)" ]] || dirty=1
    printf '%s %s\n' "$head" "$dirty"
  else
    printf 'unversioned 1\n'
  fi
}

platform_revision="$(git -C "$root" rev-parse HEAD)"
if [[ -n "$prod" ]]; then
  require_source_revision dutiva-platform "$root" >/dev/null
fi
react_revision=not-included
wellness_site_revision=not-included
invest_site_revision=not-included

needs_project() {
  local prefix="$1"
  local url_var="${prefix}_SUPABASE_URL" key_var="${prefix}_SUPABASE_ANON_KEY"
  : "${!url_var:?set $url_var}" "${!key_var:?set $key_var}"
}

app_defines() {
  local prefix="$1" url_var="${1}_SUPABASE_URL" key_var="${1}_SUPABASE_ANON_KEY"
  needs_project "$prefix"
  defines=(--dart-define=SUPABASE_URL="${!url_var}" --dart-define=SUPABASE_ANON_KEY="${!key_var}")
}

needs_hr_project() {
  needs_project HR
}

# The files a complete browser build carries. The first three are never
# optional; the rest are an app's device-model runtime. These paths are
# copied verbatim by flutter build web, so checking them in build/web
# proves the deploy does not silently ship a partial app.
web_asset_files() {
  local app="$1"
  cat <<'FILES'
main.dart.wasm
pkg/dutiva_bridge.js
pkg/dutiva_bridge_bg.wasm
FILES
  case "$app" in
    wellness)
      cat <<'FILES'
ear/vendor/transformers.min.js
ear/vendor/ort-wasm-simd-threaded.mjs
ear/vendor/ort-wasm-simd-threaded.wasm
ear/vendor/VERSIONS.txt
ear/vendor/LICENSE-transformers.txt
mind/worker.js
mind/vendor/litertlm.js
mind/vendor/VERSIONS.txt
mind/vendor/LICENSE-litert-lm.txt
mind/vendor/litertlm_wasm_internal.js
mind/vendor/litertlm_wasm_internal.wasm
mind/vendor/litertlm_wasm_asyncify_internal.js
mind/vendor/litertlm_wasm_asyncify_internal.wasm
mind/vendor/litertlm_wasm_compat_internal.js
mind/vendor/litertlm_wasm_compat_internal.wasm
mind/vendor/litertlm_wasm_compat_asyncify_internal.js
mind/vendor/litertlm_wasm_compat_asyncify_internal.wasm
june/vendor/june.js
june/vendor/june_bg.wasm
june/vendor/june_simd_bg.wasm
FILES
      ;;
    invest)
      cat <<'FILES'
mind/worker.js
mind/vendor/litertlm.js
mind/vendor/VERSIONS.txt
mind/vendor/LICENSE-litert-lm.txt
mind/vendor/litertlm_wasm_internal.js
mind/vendor/litertlm_wasm_internal.wasm
mind/vendor/litertlm_wasm_asyncify_internal.js
mind/vendor/litertlm_wasm_asyncify_internal.wasm
mind/vendor/litertlm_wasm_compat_internal.js
mind/vendor/litertlm_wasm_compat_internal.wasm
mind/vendor/litertlm_wasm_compat_asyncify_internal.js
mind/vendor/litertlm_wasm_compat_asyncify_internal.wasm
FILES
      ;;
  esac
}

validate_web_assets() {
  local app="$1" base="$2" f
  local missing_required=() missing_optional=()
  while IFS= read -r f; do
    [[ -s "$base/$f" ]] && continue
    case "$f" in
      main.dart.wasm|pkg/*) missing_required+=("$f") ;;
      *) missing_optional+=("$f") ;;
    esac
  done < <(web_asset_files "$app")

  if ((${#missing_required[@]})); then
    echo "deploy_web: $app's browser build is missing required core files:" >&2
    printf '  %s\n' "${missing_required[@]}" >&2
    echo "  build it with tool/deploy_web.sh --build $app" >&2
    exit 1
  fi
  if ((${#missing_optional[@]})); then
    if [[ -n "$allow_incomplete" ]]; then
      echo "deploy_web: warning: $app's browser build is missing device-model files:" >&2
      printf '  %s\n' "${missing_optional[@]}" >&2
    else
      echo "deploy_web: $app's browser build is missing device-model files:" >&2
      printf '  %s\n' "${missing_optional[@]}" >&2
      echo "  build it with tool/deploy_web.sh --build $app; production never uses --allow-incomplete-web" >&2
      exit 1
    fi
  fi

  # June's voice files are optional as one set: the app may honestly say
  # she is not offered here, but a partial set is only a broken build.
  if [[ "$app" == wellness ]]; then
    local present=0 voice_file
    for voice_file in june/files/config.json june/files/tokenizer.json june/files/june-pocket.safetensors; do
      [[ -s "$base/$voice_file" ]] && present=$((present + 1))
    done
    if ((present != 0 && present != 3)); then
      echo "deploy_web: wellness has only $present of June's 3 browser voice files; install or remove the set" >&2
      exit 1
    fi
  fi
}

web_assets_complete() {
  local app="$1" base="$2" f
  while IFS= read -r f; do
    [[ -s "$base/$f" ]] || return 1
  done < <(web_asset_files "$app")
}

validate_invest_app_links() {
  local base="$1" problem= missing= asset_placeholder=0 aasa_placeholder=0 asset_mixed=0 aasa_mixed=0
  local assetlinks="$base/.well-known/assetlinks.json"
  local aasa="$base/.well-known/apple-app-site-association"
  local analysis asset_json aasa_json asset_android asset_invest aasa_invest asset_identity aasa_identity
  [[ -s "$assetlinks" ]] || { problem+="assetlinks.json missing; "; missing=1; }
  [[ -s "$aasa" ]] || { problem+="apple-app-site-association missing; "; missing=1; }
  if [[ -z "$missing" ]]; then
    analysis=$(python3 "$root/tool/invest_app_links.py" "$assetlinks" "$aasa")
    asset_json=$(printf '%s\n' "$analysis" | sed -n 's/^asset_json=//p')
    aasa_json=$(printf '%s\n' "$analysis" | sed -n 's/^aasa_json=//p')
    asset_android=$(printf '%s\n' "$analysis" | sed -n 's/^asset_android=//p')
    asset_invest=$(printf '%s\n' "$analysis" | sed -n 's/^asset_invest=//p')
    aasa_invest=$(printf '%s\n' "$analysis" | sed -n 's/^aasa_invest=//p')
    asset_identity=$(printf '%s\n' "$analysis" | sed -n 's/^asset_identity=//p')
    aasa_identity=$(printf '%s\n' "$analysis" | sed -n 's/^aasa_identity=//p')

    [[ "$asset_json" == ok ]] || problem+="assetlinks.json is not valid JSON; "
    [[ "$aasa_json" == ok ]] || problem+="apple-app-site-association is not valid JSON; "
    [[ "$asset_android" == yes ]] || problem+="assetlinks.json has no android_app target; "
    [[ "$asset_invest" == yes ]] || problem+="assetlinks.json has no ca.dutiva.invest target; "
    [[ "$aasa_invest" == yes ]] || problem+="apple-app-site-association has no ca.dutiva.dutivaInvest appID; "

    [[ "$asset_identity" == placeholder ]] && asset_placeholder=1
    [[ "$aasa_identity" == placeholder ]] && aasa_placeholder=1
    [[ "$asset_identity" == mixed ]] && asset_mixed=1
    [[ "$aasa_identity" == mixed ]] && aasa_mixed=1

    if ((asset_placeholder && aasa_placeholder)); then
      if [[ -z "$problem" ]]; then
        echo "deploy_web: warning: Invest native app-link verification deferred; both .well-known files carry the committed placeholders" >&2
        return 0
      fi
    elif ((asset_placeholder || aasa_placeholder)); then
      problem+="partial Invest app-link migration: exactly one file still has a placeholder; "
    fi
    if ((asset_mixed || aasa_mixed)); then
      problem+="an Invest app-link placeholder remains beside a release identifier; "
    fi
    if [[ "$asset_json" == ok && "$asset_identity" == invalid ]]; then
      problem+="assetlinks.json has no SHA-256 release signing fingerprint; "
    fi
    if [[ "$aasa_json" == ok && "$aasa_identity" == invalid ]]; then
      problem+="apple-app-site-association has no Apple Team ID; "
    fi
  fi
  [[ -z "$problem" ]] && return 0
  if [[ -n "$prod" ]]; then
    echo "deploy_web: Invest app-link verification is not production-ready: $problem" >&2
    exit 1
  fi
  echo "deploy_web: warning: Invest app-link verification is not production-ready: $problem" >&2
}

web_assets_sha256() {
  local app="$1" base="$2" f
  (
    cd "$base"
    while IFS= read -r f; do sha256sum "$f"; done < <(web_asset_files "$app")
    if [[ "$app" == wellness ]]; then
      for f in june/files/config.json june/files/tokenizer.json june/files/june-pocket.safetensors; do
        if [[ -f "$f" ]]; then sha256sum "$f"; fi
      done
    fi
  ) | sha256sum | awk '{print $1}'
}

marker_path() { echo "$root/apps/$1/build/web-deploy.env"; }

write_web_deploy_marker() {
  local app="$1" marker complete asset_sha clean passkey_preview
  marker="$(marker_path "$app")"
  if web_assets_complete "$app" "$root/apps/$app/build/web"; then
    complete=1
    asset_sha="$(web_assets_sha256 "$app" "$root/apps/$app/build/web")"
  else
    complete=0
    asset_sha=incomplete
  fi
  clean=1
  [[ -z "$(git -C "$root" status --porcelain)" ]] || clean=0
  passkey_preview=0
  [[ "$app" == invest && -n "$vault_passkey_preview" ]] && passkey_preview=1
  {
    printf 'head=%s\n' "$(git -C "$root" rev-parse HEAD)"
    printf 'worktree_clean=%s\n' "$clean"
    printf 'asset_sha256=%s\n' "$asset_sha"
    printf 'complete=%s\n' "$complete"
    printf 'vault_passkey_preview=%s\n' "$passkey_preview"
    printf 'built_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } >"$marker"
}

marker_value() { sed -n "s/^$2=//p" "$1" | head -1; }

validate_web_deploy_marker() {
  local app="$1" marker recorded_head recorded_complete recorded_clean recorded_sha actual_sha recorded_passkey_preview
  marker="$(marker_path "$app")"
  [[ -f "$marker" ]] || {
    echo "deploy_web: $app has no hardened build marker; build it with tool/deploy_web.sh --build $app" >&2
    exit 1
  }
  recorded_head="$(marker_value "$marker" head)"
  [[ "$recorded_head" == "$(git -C "$root" rev-parse HEAD)" ]] || {
    echo "deploy_web: $app's browser build is from $recorded_head, not the checked-out revision; rebuild it" >&2
    exit 1
  }
  recorded_clean="$(marker_value "$marker" worktree_clean)"
  if [[ "$recorded_clean" != 1 && -n "$prod" ]]; then
    echo "deploy_web: $app's browser build came from a dirty worktree; production deploys build committed source only" >&2
    exit 1
  fi
  recorded_complete="$(marker_value "$marker" complete)"
  if [[ "$recorded_complete" != 1 && -z "$allow_incomplete" ]]; then
    echo "deploy_web: $app's browser build was allowed to be incomplete; rebuild it without --allow-incomplete-web" >&2
    exit 1
  fi
  if [[ "$recorded_complete" == 1 ]]; then
    recorded_sha="$(marker_value "$marker" asset_sha256)"
    actual_sha="$(web_assets_sha256 "$app" "$root/apps/$app/build/web")"
    [[ "$recorded_sha" == "$actual_sha" ]] || {
      echo "deploy_web: $app's browser files changed after the hardened build; rebuild it" >&2
      exit 1
    }
  fi
  recorded_passkey_preview="$(marker_value "$marker" vault_passkey_preview)"
  recorded_passkey_preview="${recorded_passkey_preview:-0}"
  if [[ "$recorded_passkey_preview" == 1 && -z "$vault_passkey_preview" ]]; then
    echo "deploy_web: $app's browser build has the passkey-vault preview flag; rebuild it or pass --vault-passkey-preview" >&2
    exit 1
  fi
  if [[ -n "$vault_passkey_preview" && "$app" == invest && "$recorded_passkey_preview" != 1 ]]; then
    echo "deploy_web: Invest's browser build lacks the passkey-vault preview flag; rebuild it with --vault-passkey-preview" >&2
    exit 1
  fi
}

source_tree_sha256() {
  local base="$1"
  (
    cd "$base"
    find . -type f -print | LC_ALL=C sort | while IFS= read -r f; do sha256sum "$f"; done
  ) | sha256sum | awk '{print $1}'
}

source_marker_path() {
  local label="$1" repo="$2" key
  key="$(printf '%s' "$repo" | sha256sum | awk '{print $1}')"
  echo "$root/build/deploy-inputs/$label-$key.env"
}

write_source_build_marker() {
  local label="$1" repo="$2" dist="$2/dist" marker clean
  marker="$(source_marker_path "$label" "$repo")"
  mkdir -p "$(dirname "$marker")"
  clean=1
  [[ -z "$(git -C "$repo" status --porcelain)" ]] || clean=0
  {
    printf 'head=%s
' "$(git -C "$repo" rev-parse HEAD)"
    printf 'worktree_clean=%s
' "$clean"
    printf 'asset_sha256=%s
' "$(source_tree_sha256 "$dist")"
    printf 'built_utc=%s
' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } >"$marker"
}

validate_source_build_marker() {
  local label="$1" repo="$2" marker recorded_head recorded_clean recorded_sha actual_sha
  marker="$(source_marker_path "$label" "$repo")"
  [[ -f "$marker" ]] || {
    echo "deploy_web: $label has no hardened source-build marker; build it in this run" >&2
    exit 1
  }
  recorded_head="$(marker_value "$marker" head)"
  [[ "$recorded_head" == "$(git -C "$repo" rev-parse HEAD)" ]] || {
    echo "deploy_web: $label's build is from $recorded_head, not the checked-out revision; rebuild it" >&2
    exit 1
  }
  recorded_clean="$(marker_value "$marker" worktree_clean)"
  if [[ "$recorded_clean" != 1 && -n "$prod" ]]; then
    echo "deploy_web: $label's build came from a dirty worktree; production deploys committed source only" >&2
    exit 1
  fi
  recorded_sha="$(marker_value "$marker" asset_sha256)"
  actual_sha="$(source_tree_sha256 "$repo/dist")"
  [[ "$recorded_sha" == "$actual_sha" ]] || {
    echo "deploy_web: $label's files changed after the hardened build; rebuild it" >&2
    exit 1
  }
  if [[ -n "$prod" ]]; then
    require_source_revision "$label" "$repo" >/dev/null
  fi
}

prepare_web_assets() {
  local app="$1"
  bash "$root/tool/build_web_core.sh" "$app"
  [[ -z "$allow_incomplete" ]] || return 0
  case "$app" in
    wellness)
      bash "$root/tool/fetch_web_ear.sh" "$app"
      bash "$root/tool/fetch_web_gemma.sh" "$app"
      bash "$root/tool/build_web_june.sh" "$app"
      ;;
    invest)
      bash "$root/tool/fetch_web_gemma.sh" "$app"
      ;;
  esac
}

# 1. The Flutter apps asked for.
for app in "${build[@]}"; do
  [[ " ${all_apps[*]} " == *" $app "* ]] || { echo "deploy_web: unknown app $app" >&2; exit 64; }
  defines=()
  shell=()
  case "$app" in
    hr|careers) app_defines HR ;;
    press) app_defines PRESS ;;
    ops) app_defines OPS ;;
    sentinel) app_defines SENTINEL ;;
    wellness) app_defines WELLNESS ;;
    invest)
      app_defines INVEST
      [[ -z "$vault_passkey_preview" ]] || defines+=(--dart-define=DUTIVA_VAULT_PASSKEY_PREVIEW=true)
      ;;
  esac
  prepare_web_assets "$app"
  # The base path is /app/; Git Bash would rewrite it into a Windows path.
  (cd "$root/apps/$app" && MSYS_NO_PATHCONV=1 flutter build web --release --wasm \
    --no-web-resources-cdn --base-href /app/ "${defines[@]}")
  (cd "$root" && dart run tool/web_shell.dart "$app" "${shell[@]}")
  validate_web_assets "$app" "$root/apps/$app/build/web"
  write_web_deploy_marker "$app"
done

# 2. HR's React build, for the shell routes it keeps on dutiva.ca.
if [[ -n "$react" ]]; then
  [[ -f "$react/vercel.json" && -f "$react/package.json" ]] || {
    echo "deploy_web: $react is not HR's React repo" >&2; exit 1; }
  react_revision="$(input_revision_status "$react")"
  if [[ -n "$prod" ]]; then
    react_revision="$(require_source_revision hr-react "$react") 0"
  fi
  if [[ -n "$react_build" ]]; then
    needs_hr_project
    (cd "$react" && VITE_SUPABASE_URL="$HR_SUPABASE_URL" VITE_SUPABASE_ANON_KEY="$HR_SUPABASE_ANON_KEY" \
      npm run build)
    rm -rf "$react/dist-ssr" # the prerender's own input; never served
    write_source_build_marker hr-react "$react"
  fi
  [[ -f "$react/dist/index.html" ]] || { echo "deploy_web: no React build in $react/dist" >&2; exit 1; }
fi

# 2b. The products' React sites asked for, from their own repos.
site_repo() { case "$1" in wellness) echo "$wellness_site" ;; invest) echo "$invest_site" ;; esac; }
for app in "${sites[@]}"; do
  [[ " ${hosted_apps[*]} " == *" $app "* ]] || { echo "deploy_web: $app has no React site here" >&2; exit 64; }
  repo="$(site_repo "$app")"
  [[ -f "$repo/package.json" ]] || { echo "deploy_web: $repo is not $app's repo" >&2; exit 1; }
  revision="$(input_revision_status "$repo")"
  if [[ -n "$prod" ]]; then
    revision="$(require_source_revision "$app-site" "$repo") 0"
  fi
  case "$app" in
    wellness)
      needs_project WELLNESS
      (cd "$repo" && VITE_SUPABASE_URL="$WELLNESS_SUPABASE_URL" \
        VITE_SUPABASE_ANON_KEY="$WELLNESS_SUPABASE_ANON_KEY" \
        VITE_SITE_URL=https://wellness.dutiva.ca npm run build) ;;
    invest)
      needs_project INVEST
      (cd "$repo" && VITE_SUPABASE_URL="$INVEST_SUPABASE_URL" \
        VITE_SUPABASE_ANON_KEY="${INVEST_SITE_ANON_KEY:-$INVEST_SUPABASE_ANON_KEY}" npm run build) ;;
  esac
  write_source_build_marker "$app-site" "$repo"
  case "$app" in
    wellness) wellness_site_revision="$revision" ;;
    invest) invest_site_revision="$revision" ;;
  esac
done

# 3. The output: build/deploy (ignored by Git), linked to the project.
stage="$root/build/deploy"
rm -rf "$stage"
mkdir -p "$stage/public" "$stage/.vercel"
printf '{"projectId":"prj_0hIKwqAVVhrI5CLaEJG7xfbl3NTk","orgId":"team_afBTqkBrwmfxefjgfgv06Axc","projectName":"dutiva-website"}\n' \
  >"$stage/.vercel/project.json"
pub="$stage/public"

if [[ -n "$react" ]]; then
  validate_source_build_marker hr-react "$react"
  d="$react/dist"
  cp -r "$d/assets" "$d/brand" "$pub/"
  for f in bootstrap-auth.js bootstrap-theme.js favicon.ico site.webmanifest; do
    [[ -f "$d/$f" ]] && cp "$d/$f" "$pub/"
  done
  # Its prerendered pages (contact, status, the jurisdiction tool, the job
  # board) are not copied: the site builds its own (ADR-0027, Amended
  # 2026-11-26). Only its shell stays, for /sign, the demo, the job board's
  # postings and the workspace confirmation.
  mkdir -p "$pub/_web"
  cp "$d/index.html" "$pub/_web/index.html" # the shell for the routes with no page
fi
# The site over the React build's root files where both have one.
cp -r "$site/public/." "$pub/"
cp "$root/deploy/sw.js" "$pub/sw.js"

apps=()
for app in "${all_apps[@]}"; do
  web="$root/apps/$app/build/web"
  [[ -f "$web/index.html" ]] || continue
  grep -q '<base href="/app/">' "$web/index.html" || {
    echo "deploy_web: $web was not built with --base-href /app/; build it again (--build $app)" >&2
    exit 1
  }
  validate_web_assets "$app" "$web"
  validate_web_deploy_marker "$app"
  cp -r "$web" "$pub/_$app"
  # Never shipped: source maps and type declarations.
  rm -f "$pub/_$app/flutter.js.map" "$pub/_$app/pkg/"*.d.ts
  if [[ " ${hosted_apps[*]} " == *" $app "* ]]; then
    site_path="$(site_repo "$app")"
    d="$site_path/dist"
    [[ -f "$d/index.html" ]] || {
      echo "deploy_web: no React site for $app in $d; build it (--sites $app)" >&2; exit 1; }
    validate_source_build_marker "$app-site" "$site_path"
    revision="$(input_revision_status "$site_path")"
    [[ -z "$prod" ]] || revision="$(require_source_revision "$app-site" "$site_path") 0"
    case "$app" in
      wellness)
        [[ "$wellness_site_revision" != not-included ]] || wellness_site_revision="$revision" ;;
      invest)
        [[ "$invest_site_revision" != not-included ]] || invest_site_revision="$revision" ;;
    esac
    cp -r "$d" "$pub/_${app}_site"
    rm -rf "$pub/_${app}_site/app" # the app's old copy; /app is the build above
    [[ "$app" != invest ]] || validate_invest_app_links "$pub/_${app}_site"
  fi
  apps+=("$app")
done

# The staged output must still mean the revisions recorded here. A source
# tree changed or dirtied during a long build is not immutable input.
production_input_stable() {
  local label="$1" path="$2" recorded="$3" expected actual
  [[ -n "$prod" && "$recorded" != not-included ]] || return 0
  expected="${recorded%% *}"
  actual="$(require_source_revision "$label" "$path")"
  [[ "$actual" == "$expected" ]] || {
    echo "deploy_web: $label changed from $expected to $actual while assembling; start again" >&2
    exit 1
  }
}

if [[ -n "$prod" ]]; then
  actual_platform="$(require_source_revision dutiva-platform "$root")"
  [[ "$actual_platform" == "$platform_revision" ]] || {
    echo "deploy_web: dutiva-platform changed from $platform_revision to $actual_platform while assembling; start again" >&2
    exit 1
  }
  [[ -z "$react" ]] || production_input_stable hr-react "$react" "$react_revision"
  [[ "$wellness_site_revision" == not-included ]] ||
    production_input_stable wellness-site "$wellness_site" "$wellness_site_revision"
  [[ "$invest_site_revision" == not-included ]] ||
    production_input_stable invest-site "$invest_site" "$invest_site_revision"
fi

{
  printf 'dutiva_platform=%s\n' "$platform_revision"
  printf 'hr_react=%s\n' "${react_revision%% *}"
  printf 'wellness_site=%s\n' "${wellness_site_revision%% *}"
  printf 'invest_site=%s\n' "${invest_site_revision%% *}"
  printf 'assembled_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} >"$stage/source-revisions.env"

cp "$root/deploy/middleware.js" "$stage/middleware.js"
# The project's functions: Invest's daily sweep (its cron is in vercel.json).
cp -r "$root/deploy/api" "$stage/api"
# middleware.js is an ES module: said so, Vercel bundles it as one instead
# of compiling it to CommonJS. No dependencies, no install, no build.
printf '{\n  "private": true,\n  "type": "module"\n}\n' >"$stage/package.json"
# The shared model store (ADR-0030), answered on models.dutiva.ca.
cp -r "$root/deploy/models" "$pub/_models"
gen=(--site "$site" --out "$stage/vercel.json" --apps "$(IFS=,; echo "${apps[*]}")")
[[ -n "$react" ]] && gen+=(--react "$react")
if [[ -n "$test_hosts" ]]; then
  gen+=(--test-hosts)
  sed -i 's/^const TEST_HOSTS = false$/const TEST_HOSTS = true/' "$stage/middleware.js"
fi
(cd "$root" && dart run deploy/vercel.dart "${gen[@]}")

echo "deploy_web: $(du -sh "$pub" | cut -f1) in $stage (apps: ${apps[*]:-none})"
for app in "${apps[@]}"; do echo "  _$app: $(du -sh "$pub/_$app" | cut -f1)"; done

[[ -n "$deploy" ]] || exit 0
vercel_args=()
[[ -z "$prod" ]] || vercel_args+=(--prod)
# Deployment itself must be reproducible too: no unpinned CLI resolution or
# interactive local CLI state. The stdlib-only uploader sends every staged
# file under its SHA-1 through Vercel's documented REST API and waits for a
# terminal deployment state before the smoke check below may run.
python3 "$root/tool/vercel_deploy.py" "$stage" "${vercel_args[@]}"
# Production smoke is part of the deployment, not a separate memory: the
# anonymous checks prove routing, headers, CORS and app-link metadata on the
# canonical hosts. Authenticated product journeys still need their own run.
[[ -z "$prod" ]] || python3 "$root/tool/live_smoke.py"

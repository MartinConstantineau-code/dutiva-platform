#!/usr/bin/env bash
# Assembles a preview from dutiva-platform only: the committed static site,
# configured Flutter web builds, model store and API functions. No legacy
# product repository is an input. Production cutover is intentionally blocked
# until missing public routes and app-link verification have been reconciled.
# See docs/wiki/Build-and-Toolchain.md and docs/wiki/Roadmap.md.
#   tool/deploy_web.sh [--build hr,careers,press,ops,sentinel,library,wellness,invest|all]
#                      [--test-hosts] [--no-deploy]
#                      [--allow-incomplete-web] [--vault-passkey-preview]
# --no-deploy assembles build/deploy locally. --test-hosts enables host-header
# testing on a preview. Browser build provenance and core assets are checked.
# Needs Flutter, Dart, Rust and configured public product service keys.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
all_apps=(hr careers press ops sentinel library wellness invest)
build=()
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
    --no-react) shift ;; # compatibility with earlier preview commands
    --react|--sites|--wellness-site|--invest-site|--no-react-build|--site)
      echo "deploy_web: retired source option $1; use the platform repository only" >&2; exit 64 ;;
    --test-hosts) test_hosts=1; shift ;;
    --no-deploy) deploy=; shift ;;
    --prod) prod=1; shift ;;
    --allow-incomplete-web) allow_incomplete=1; shift ;;
    --vault-passkey-preview) vault_passkey_preview=1; shift ;;
    *) echo "deploy_web: unknown option $1" >&2; exit 64 ;;
  esac
done
if [[ -n "$prod" ]]; then
  echo "deploy_web: production cutover is blocked pending replacement/retirement of legacy public routes and verification; see docs/wiki/Roadmap.md" >&2
  exit 64
fi
if [[ -n "$vault_passkey_preview" && " ${build[*]} " != *" invest "* ]]; then
  echo "deploy_web: --vault-passkey-preview needs Invest rebuilt in the same run (--build invest or all)" >&2
  exit 64
fi
[[ -f "$site/public/index.html" && -f "$site/vercel.json" ]] || {
  echo "deploy_web: $site has no public/index.html and vercel.json" >&2; exit 1; }

platform_revision="$(git -C "$root" rev-parse HEAD)"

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

# 3. The output: build/deploy (ignored by Git), linked to the project.
stage="$root/build/deploy"
rm -rf "$stage"
mkdir -p "$stage/public" "$stage/.vercel"
printf '{"projectId":"prj_0hIKwqAVVhrI5CLaEJG7xfbl3NTk","orgId":"team_afBTqkBrwmfxefjgfgv06Axc","projectName":"dutiva-website"}\n' \
  >"$stage/.vercel/project.json"
pub="$stage/public"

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
  apps+=("$app")
done

{
  printf 'dutiva_platform=%s\n' "$platform_revision"
  printf 'deployment_scope=platform-only-preview\n'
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
if [[ -n "$test_hosts" ]]; then
  gen+=(--test-hosts)
  sed -i 's/^const TEST_HOSTS = false$/const TEST_HOSTS = true/' "$stage/middleware.js"
fi
(cd "$root" && dart run deploy/vercel.dart "${gen[@]}")

echo "deploy_web: $(du -sh "$pub" | cut -f1) in $stage (apps: ${apps[*]:-none})"
for app in "${apps[@]}"; do echo "  _$app: $(du -sh "$pub/_$app" | cut -f1)"; done

[[ -n "$deploy" ]] || exit 0
# Deployment itself must be reproducible too: no unpinned CLI resolution or
# interactive local CLI state. The stdlib-only uploader sends every staged
# file under its SHA-1 through Vercel's documented REST API and waits for a
# terminal deployment state before the smoke check below may run.
python3 "$root/tool/vercel_deploy.py" "$stage"

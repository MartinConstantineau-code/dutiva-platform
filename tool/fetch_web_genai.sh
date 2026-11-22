#!/usr/bin/env bash
# Fetches the browser's Gemma runtime (ADR-0015) into
# apps/<app>/web/genai/vendor/, pinned: MediaPipe's GenAI tasks, which run
# a web `.litertlm` model on WebGPU. Run before `flutter build web` (the
# folder is git-ignored; each WebAssembly file is about 26 MB). The page
# loads it only when the member chose Gemma in the browser.
#
#   tool/fetch_web_genai.sh invest
#
# Two of the package's three builds: the SIMD one every WebGPU browser
# runs, and the no-SIMD fallback the loader picks otherwise; the "module"
# build is never asked for. From npm (`npm pack` checks the tarball's
# integrity); nothing runs at install time. Needs node/npm and tar.
set -euo pipefail

GENAI=0.10.30

app="${1:?usage: tool/fetch_web_genai.sh <invest>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/apps/$app/web/genai/vendor"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cd "$work"
npm pack --silent "@mediapipe/tasks-genai@$GENAI" >/dev/null
tar xzf "mediapipe-tasks-genai-$GENAI.tgz" \
  package/genai_bundle.mjs \
  package/wasm/genai_wasm_internal.js \
  package/wasm/genai_wasm_internal.wasm \
  package/wasm/genai_wasm_nosimd_internal.js \
  package/wasm/genai_wasm_nosimd_internal.wasm

rm -rf "$out"
mkdir -p "$out/wasm"
cp package/genai_bundle.mjs "$out/"
cp package/wasm/* "$out/wasm/"
echo "$GENAI" > "$out/VERSION"
echo "fetch_web_genai: @mediapipe/tasks-genai $GENAI -> apps/$app/web/genai/vendor"

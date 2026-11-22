#!/usr/bin/env bash
# Installs Gemma 4's browser runtime into an app's web/mind/ (Wellness's
# Mira, ADR-0016; Invest's Tally, ADR-0015): the shared worker
# (packages/dutiva_device_ai/web/gemma_worker.js, as mind/worker.js) and,
# pinned, Google's LiteRT-LM for the web and the loader it depends on,
# bundled into one classic script for the worker (mind/vendor/). Run
# before `flutter build web` (both are git-ignored in the apps).
#
#   tool/fetch_web_gemma.sh wellness
#   tool/fetch_web_gemma.sh invest
#
# Why these: LiteRT-LM is the runtime phones already run Gemma 4 on
# (litertlm-android), here on WebGPU; MediaPipe's LLM API, which Invest
# first used, is in maintenance only. Its loader starts the WebAssembly
# through `importScripts`, which a module worker can't call, so the
# package is bundled (esbuild) into a classic script that sets
# `self.LiteRTLM`. Its four WebAssembly builds come as they are: the
# loader picks one by what the browser has (Relaxed SIMD, JSPI). Both
# packages come from npm (`npm pack` checks each tarball's integrity),
# and nothing runs at install time. Needs node/npm and tar.
set -euo pipefail

LITERTLM=0.19.0
WASM_UTILS=2.6.0
ESBUILD=0.28.2

app="${1:?usage: tool/fetch_web_gemma.sh <wellness|invest>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/apps/$app/web/mind/vendor"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cd "$work"
npm pack --silent "@litert-lm/core@$LITERTLM" >/dev/null
npm pack --silent "@litertjs/wasm-utils@$WASM_UTILS" >/dev/null
mkdir -p node_modules/@litert-lm/core node_modules/@litertjs/wasm-utils
tar xzf "litert-lm-core-$LITERTLM.tgz" -C node_modules/@litert-lm/core --strip-components=1
tar xzf "litertjs-wasm-utils-$WASM_UTILS.tgz" -C node_modules/@litertjs/wasm-utils --strip-components=1

printf "import * as LiteRTLM from '@litert-lm/core';\nself.LiteRTLM = LiteRTLM;\n" >entry.js
npx --yes "esbuild@$ESBUILD" entry.js --bundle --format=iife --platform=browser \
  --target=es2022 --minify --legal-comments=eof --outfile=litertlm.js --log-level=warning

rm -rf "$out"
mkdir -p "$out"
cp litertlm.js "$out/"
cp "$root/packages/dutiva_device_ai/web/gemma_worker.js" "$out/../worker.js"
cp node_modules/@litert-lm/core/wasm/*.js node_modules/@litert-lm/core/wasm/*.wasm "$out/"
cp node_modules/@litert-lm/core/LICENSE "$out/LICENSE-litert-lm.txt" 2>/dev/null ||
  printf 'Apache-2.0: https://github.com/google-ai-edge/LiteRT-LM\n' >"$out/LICENSE-litert-lm.txt"
printf 'LiteRT-LM %s and @litertjs/wasm-utils %s (Apache-2.0), bundled with esbuild %s\n' \
  "$LITERTLM" "$WASM_UTILS" "$ESBUILD" >"$out/VERSIONS.txt"
echo "fetch_web_gemma: wrote $out ($(du -sh "$out" | cut -f1))"

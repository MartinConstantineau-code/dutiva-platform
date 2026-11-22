#!/usr/bin/env bash
# Fetches the runtime of Mira's mind in the browser (ADR-0016's web
# parity: apps/<app>/web/mind/worker.js) into apps/<app>/web/mind/vendor/,
# pinned: Google's LiteRT-LM for the web and the loader it depends on,
# bundled into one classic script for the worker. Run before
# `flutter build web` (the folder is git-ignored).
#
#   tool/fetch_web_mind.sh wellness
#
# Why these: LiteRT-LM is the runtime the phone already runs Gemma 4 on
# (litertlm-android), here on WebGPU. Its loader starts the WebAssembly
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

app="${1:?usage: tool/fetch_web_mind.sh <wellness>}"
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
cp node_modules/@litert-lm/core/wasm/*.js node_modules/@litert-lm/core/wasm/*.wasm "$out/"
cp node_modules/@litert-lm/core/LICENSE "$out/LICENSE-litert-lm.txt" 2>/dev/null ||
  printf 'Apache-2.0: https://github.com/google-ai-edge/LiteRT-LM\n' >"$out/LICENSE-litert-lm.txt"
printf 'LiteRT-LM %s and @litertjs/wasm-utils %s (Apache-2.0), bundled with esbuild %s\n' \
  "$LITERTLM" "$WASM_UTILS" "$ESBUILD" >"$out/VERSIONS.txt"
echo "fetch_web_mind: wrote $out ($(du -sh "$out" | cut -f1))"

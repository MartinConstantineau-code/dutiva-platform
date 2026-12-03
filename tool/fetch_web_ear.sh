#!/usr/bin/env bash
# Fetches the runtime of the browser's on-device ear (apps/wellness/web/ear,
# worker.js) into apps/<app>/web/ear/vendor/, pinned: Transformers.js and
# the ONNX Runtime Web build it was released with. Run before
# `flutter build web` (the folder is git-ignored; 14 MB of it is one
# WebAssembly file).
#
#   tool/fetch_web_ear.sh wellness
#
# Why these: Transformers.js runs the speech models (Moonshine for
# English, Whisper for French) in a worker; its bundle needs ONNX
# Runtime's WebAssembly CPU build next to it (the plain one, 14 MB; the
# worker runs it on one thread). Both come from npm
# (`npm pack` checks each tarball's integrity), and nothing runs at
# install time. Needs node/npm and tar.
set -euo pipefail

TRANSFORMERS=4.3.2
# The runtime build Transformers.js $TRANSFORMERS names in its bundle
# (`versions.web`); a new Transformers.js names its own.
ORT=1.31.0-dev.20260914-8d85527a0

app="${1:?usage: tool/fetch_web_ear.sh <wellness>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/apps/$app/web/ear/vendor"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cd "$work"
npm pack --silent "@huggingface/transformers@$TRANSFORMERS" >/dev/null
npm pack --silent "onnxruntime-web@$ORT" >/dev/null
mkdir t o
tar xzf "huggingface-transformers-$TRANSFORMERS.tgz" -C t package/dist/transformers.min.js package/LICENSE
tar xzf "onnxruntime-web-$ORT.tgz" -C o \
  package/dist/ort-wasm-simd-threaded.mjs \
  package/dist/ort-wasm-simd-threaded.wasm

if ! grep -q "$ORT" t/package/dist/transformers.min.js; then
  echo "fetch_web_ear: Transformers.js $TRANSFORMERS does not name ONNX Runtime $ORT" >&2
  exit 1
fi

rm -rf "$out"
mkdir -p "$out"
cp t/package/dist/transformers.min.js "$out/"
cp t/package/LICENSE "$out/LICENSE-transformers.txt"
cp o/package/dist/ort-wasm-simd-threaded.mjs o/package/dist/ort-wasm-simd-threaded.wasm "$out/"
printf 'Transformers.js %s (Apache-2.0), ONNX Runtime Web %s (MIT)\n' "$TRANSFORMERS" "$ORT" >"$out/VERSIONS.txt"
echo "fetch_web_ear: wrote $out ($(du -sh "$out" | cut -f1))"

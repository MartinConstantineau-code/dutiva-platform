#!/usr/bin/env bash
# Fetches libjxl's source, pinned, into third_party/libjxl (git-ignored),
# for builds with the core's `shelf_jxl` feature (ADR-0029, step 3):
# `core/dutiva-jxl` builds it with cmake. Run once before such a build.
#
#   tool/fetch_libjxl.sh
#
# Why this way: libjxl is BSD-3-Clause, but the Rust crates that wrap or
# build it (jpegxl-rs, jpegxl-sys, jpegxl-src) carry GPL-3.0 code, which
# ADR-0029 (decision 10) rules out; the founder chose a pinned fetch of
# libjxl itself (2026-11-24). Only the three libraries libjxl's encoder
# needs are fetched (highway, brotli, skcms), shallow: about 150 MB on
# disk, most of it brotli's test data and git's objects.
# git checks every object against the pinned commit, and the submodules
# are the commits that commit names. Needs git.
set -euo pipefail

TAG=v0.13.0
COMMIT=5a7da83447212fe4900fc29ce97430b881caa67e

root="$(cd "$(dirname "$0")/.." && pwd)"
out="${DUTIVA_LIBJXL_DIR:-$root/third_party/libjxl}"

if [ -d "$out/.git" ] && [ "$(git -C "$out" rev-parse HEAD)" = "$COMMIT" ] \
  && [ -f "$out/third_party/highway/CMakeLists.txt" ]; then
  echo "fetch_libjxl: $TAG already in $out"
  exit 0
fi

rm -rf "$out"
mkdir -p "$(dirname "$out")"
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$TAG" \
  https://github.com/libjxl/libjxl "$out"
got="$(git -C "$out" rev-parse HEAD)"
if [ "$got" != "$COMMIT" ]; then
  echo "fetch_libjxl: $TAG is $got, expected $COMMIT; not using it" >&2
  rm -rf "$out"
  exit 1
fi
git -C "$out" submodule --quiet update --init --depth 1 \
  third_party/highway third_party/brotli third_party/skcms
echo "fetch_libjxl: $TAG ($COMMIT) in $out"

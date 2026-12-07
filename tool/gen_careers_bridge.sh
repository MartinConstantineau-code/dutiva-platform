#!/usr/bin/env bash
# Regenerates Careers' product flutter_rust_bridge surface (ADR-0031).
# The shared data types are canonicalized afterward: shared and still-overlapping types
# keep the monolithic Dart type identity during the product migration.
set -euo pipefail

cd "$(dirname "$0")/.."
(
  cd packages/dutiva_bridge
  flutter_rust_bridge_codegen generate \
    --rust-input crate::api::careers \
    --rust-features careers \
    --rust-root rust/ \
    --dart-output lib/src/rust_careers \
    --rust-output rust/src/frb_generated_careers.rs \
    --dart-entrypoint-class-name RustLibCareers \
    --type-64bit-int \
    --no-add-mod-to-lib
)
dart run tool/frb_pool.dart
python3 tool/frb_careers_types.py
cargo fmt --all
(
  cd packages/dutiva_bridge
  dart format lib/src/rust_careers lib/careers.dart
)

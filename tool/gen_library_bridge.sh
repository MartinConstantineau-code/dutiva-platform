#!/usr/bin/env bash
# Regenerates Library's product flutter_rust_bridge surface (ADR-0031).
# The shared data types are canonicalized afterward: shared assistant types
# keep the monolithic Dart type identity while shelf types are Library
# product types.
set -euo pipefail

cd "$(dirname "$0")/.."
(
  cd packages/dutiva_bridge
  flutter_rust_bridge_codegen generate \
    --rust-input crate::api::library \
    --rust-features library \
    --rust-root rust/ \
    --dart-output lib/src/rust_library \
    --rust-output rust/src/frb_generated_library.rs \
    --dart-entrypoint-class-name RustLibLibrary \
    --type-64bit-int \
    --no-add-mod-to-lib
)
dart run tool/frb_pool.dart
python3 tool/frb_library_types.py
cargo fmt --all
(
  cd packages/dutiva_bridge
  dart format lib/src/rust_library lib/library.dart
)

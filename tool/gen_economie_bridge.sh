#!/usr/bin/env bash
# Regenerates Économie's product flutter_rust_bridge surface (ADR-0031).
# Économie is a new product surface, not a monolithic migration surface, so
# its generated bridge records stay product-local.
set -euo pipefail

cd "$(dirname "$0")/.."
(
  cd packages/dutiva_bridge
  flutter_rust_bridge_codegen generate \
    --rust-input crate::api::economie \
    --rust-features economie \
    --rust-root rust/ \
    --dart-output lib/src/rust_economie \
    --rust-output rust/src/frb_generated_economie.rs \
    --dart-entrypoint-class-name RustLibEconomie \
    --type-64bit-int \
    --no-add-mod-to-lib
)
dart run tool/frb_pool.dart
cargo fmt --all
(
  cd packages/dutiva_bridge
  dart format lib/src/rust_economie lib/economie.dart
)

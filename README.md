# dutiva-platform

The native Dutiva platform: one Rust core, thin clients for every device.
The decision behind it is [ADR-0001](docs/adr/0001-native-platform.md).

```
core/dutiva-core/     Rust: store, memory, sync, domain rules (no UI, no platform SDK)
bindings/flutter/     flutter_rust_bridge adapter (Flutter apps)        — next
bindings/uniffi/      UniFFI adapter (Swift / Kotlin native clients)    — next
packages/dutiva_design/  Flutter: semantic tokens, two themes, components
packages/dutiva_l10n/    Flutter: every user-facing string as an en/fr pair
apps/invest/          Dutiva Invest — Flutter (iOS, Android, Linux)     — first product
apps/wellness/        Dutiva Wellness — Flutter                         — later
apps/*-watch, *-xr    Native clients (watchOS, Wear OS, visionOS, Android XR) — when wanted
docs/adr/             Architecture decision records
```

Backends stay in the product repos (`dutiva-canada/invest`,
`dutiva-canada/wellness`): Supabase migrations, RLS and edge functions.

## Toolchain

Always the latest stable release of each tool. Verified 2026-11-08:

| Tool | Version |
|---|---|
| Rust | 1.99.1 (edition 2024) |
| Flutter / Dart | 3.47.9 / 3.13.7 |
| Android SDK command-line tools | latest (Android CLI 1.1) |
| Java (Gradle) | Corretto 25 LTS |

Linux builds run in WSL Ubuntu; iOS, watchOS and visionOS builds need
macOS (a hosted runner).

## Commands

```bash
cargo test                     # core tests
cargo clippy --all-targets     # core lints (pedantic)
flutter pub get                # resolve the Dart workspace
flutter analyze                # Dart lints, every app and package
flutter test                   # run from an app or package folder
cd apps/invest && flutter run  # run Invest on a connected device
```

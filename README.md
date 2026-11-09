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
| Android SDK (`C:\Users\Marti\src\android-sdk`) | platform 37.2, build-tools 37.0.0, platform-tools 37.0.1, command-line tools 23.0 |
| Android NDK / CMake | 30.0.16248370 / 4.1.2 |
| cargo-ndk | 4.1.2 (Rust targets: aarch64, x86_64, armv7 Android) |
| Java (Gradle) | Corretto 25 LTS |

Linux builds run in WSL Ubuntu; iOS, watchOS and visionOS builds need
macOS (a hosted runner).

## Device targets

The Android build is also the Googlebook OS and Chromebook build: it
ships arm64-v8a **and** x86_64 (Intel laptops), never requires a
touchscreen, and runs in resizable windows. Every screen is designed
adaptive (phone, tablet, laptop window) and works with keyboard, mouse
and trackpad. Watches and headsets get native clients over UniFFI
(ADR-0001, section 6).

```bash
cargo ndk -t arm64-v8a -t x86_64 -t armeabi-v7a build --release -p dutiva-core
cd apps/invest && flutter build apk --release
```

## Commands

```bash
cargo test                     # core tests
cargo clippy --all-targets     # core lints (pedantic)
flutter pub get                # resolve the Dart workspace
flutter analyze                # Dart lints, every app and package
flutter test                   # run from an app or package folder
cd apps/invest && flutter run  # run Invest on a connected device
```

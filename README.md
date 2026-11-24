# dutiva-platform

The native Dutiva platform: one Rust core, thin clients for every device.
The decision behind it is [ADR-0001](docs/adr/0001-native-platform.md);
how it is built is in the [engineering wiki](docs/wiki/Home.md).

```
core/dutiva-core/            Rust: encrypted store, ledger, sync, Supabase client (no UI, no platform SDK)
core/dutiva-sqlcipher/       Builds SQLCipher with libtomcrypt (no OpenSSL) for every target
packages/dutiva_bridge/      Flutter plugin over the core: rust/ (flutter_rust_bridge adapter),
                             lib/src/rust/ (generated Dart), cargokit/ (builds Rust per platform)
packages/dutiva_carry/       Carrying one memory between Dutiva apps through the share sheet (ADR-0002)
packages/dutiva_design/      Tokens from one JSON source (tokens/), generated for Flutter,
                             Kotlin and Swift; the two designed themes
packages/dutiva_web/         What an app needs only in the browser: the vault, the browser bar, the install offer (ADR-0008)
packages/dutiva_l10n/        Every user-facing string as an en/fr pair; money and date
                             formats; Invest's and Wellness's ported catalogues (invest.dart, wellness.dart);
                             native/ (generated Android and Apple string resources)
apps/invest/                 Dutiva Invest — Flutter (iOS, Android, Googlebook OS, Linux)
apps/invest-wear/            Dutiva Invest for Wear OS — Kotlin + Compose over UniFFI (:app),
                             and the Kotlin bindings run on the JVM (:core-check)
apps/wellness/               Dutiva Wellness — Flutter (iOS, Android, Googlebook OS, Linux): its own account and vault
bindings/uniffi/             UniFFI adapter for native clients (watchOS, visionOS, Wear OS,
                             Android XR): src/ (Rust), kotlin/ and swift/ (generated),
                             swift-check/ (the Swift bindings and design tokens run under Swift Testing),
                             bindgen/ (the host-only generator)
docs/adr/                    Architecture decision records
docs/specs/                  Specs and their schema drafts (memory-record.md)
docs/wiki/                   Engineering wiki: how each part works (start at Home.md)
tool/                        Repo scripts: check_docs.dart (wiki and parity drift guard),
                             gen_tokens.dart (design tokens for every client),
                             gen_strings.dart (en/fr string resources for native clients),
                             gen_pronunciation.dart (the core's pronunciation data, exported for the server)
```

Backends stay in the product repos (`dutiva-canada/invest`,
`dutiva-canada/wellness`): Supabase migrations, RLS and edge functions.

## Toolchain

Always the latest stable release of each tool. Verified 2026-11-09; Flutter and Dart 2026-11-19:

| Tool | Version |
|---|---|
| Rust | 1.99.1 (edition 2024) |
| Flutter / Dart | 3.50.1 / 3.14.0 |
| flutter_rust_bridge (crate, Dart, codegen) | 2.13.0, pinned together |
| Android SDK (`C:\Users\Marti\src\android-sdk`) | platform 37.2, build-tools 37.0.0, platform-tools 37.0.1, command-line tools 23.0 |
| Android NDK / CMake | 30.0.16248370 / 4.1.2 |
| cargo-ndk | 4.1.2 (Rust targets: aarch64, x86_64, armv7 Android) |
| Java (Gradle) | Corretto 25 LTS |
| SQLCipher | 4.19.0 (SQLite 3.53.4) with libtomcrypt 1.18.2, via rusqlite 0.41 |
| UniFFI | 0.32.2 |
| Gradle / Android Gradle plugin / Kotlin | 9.9.0 / 9.5.1 / 2.4.21 |
| Compose for Wear OS / JNA | 1.7.1 / 5.19.1 |
| Swift (Linux checks; Apple builds use Xcode's) | 6.4.2 |

## Machine setup

- **Windows:** turn on Developer Mode (Settings → System → For
  developers). Flutter needs it to build any app with plugins. Android
  builds need nothing else: the encrypted store compiles from C with the
  NDK alone (about 4 minutes per ABI the first time), from any shell or
  Android Studio.
- **Rust tests** run on Linux (WSL or CI). Windows is not a product target,
  and its host build doesn't link libtomcrypt's Windows random source in
  the right order.
- **Linux builds:** WSL Ubuntu with `clang cmake ninja-build pkg-config
  libgtk-3-dev libsecret-1-dev`, Flutter and Rust. The keyring must have a
  login collection (`gnome-keyring-daemon --login`), as a desktop session
  provides; without one the app waits at "Waiting for this device's key
  store".
- **iOS, watchOS, visionOS:** macOS (a hosted runner).

## Configuration

The apps never contain server addresses or keys. Pass them at build time:

```bash
flutter run --dart-define=SUPABASE_URL=https://<project>.supabase.co --dart-define=SUPABASE_ANON_KEY=<anon key>
```

## Device targets

The Android build is also the Googlebook OS and Chromebook build: it
ships arm64-v8a **and** x86_64 (Intel laptops), never requires a
touchscreen, and runs in resizable windows. Every screen is adaptive
(phone, tablet, laptop window: two panes from 840 px) and works with
keyboard, mouse and trackpad. Watches and headsets get native clients over
UniFFI (ADR-0001, section 6).

## Commands

```bash
cargo test -p dutiva-core --all-features               # core tests (all features: includes the preview book)
cargo clippy --workspace --all-features --all-targets -- -D warnings
flutter pub get                                        # resolve the Dart workspace
flutter analyze apps packages/dutiva_design packages/dutiva_l10n packages/dutiva_bridge packages/dutiva_carry
cd apps/invest && flutter test                         # app tests (and apps/wellness)
dart run tool/check_docs.dart                          # docs: links, index, binding parity
dart run tool/gen_tokens.dart                          # after editing packages/dutiva_design/tokens (--check verifies)
dart run tool/gen_strings.dart                         # after changing a string a native client uses (--check verifies)
dart run tool/gen_pronunciation.dart                   # after editing core/dutiva-core/src/data/pronunciation.json: the server's export (--check verifies)
dart run tool/fr_review.dart                           # after changing a string: the French review list (--check verifies)
dart run tool/check_pwa.dart                           # each app's web/ is still an installable, offline web app (ADR-0008); every staged PNG is a real PNG
cd apps/invest && flutter run --dart-define=DUTIVA_PREVIEW=true   # the app on the preview book, no server
cd packages/dutiva_bridge && flutter_rust_bridge_codegen generate && cd ../.. && dart run tool/frb_pool.dart && cargo fmt --all && (cd packages/dutiva_bridge && dart format lib)   # after changing rust/src/api

# Native clients (UniFFI). After changing bindings/uniffi/src, regenerate both languages:
cargo build -p dutiva-uniffi
cargo run -p dutiva-uniffi-bindgen -- generate --library target/debug/libdutiva_uniffi.so --language kotlin --out-dir bindings/uniffi/kotlin
cargo run -p dutiva-uniffi-bindgen -- generate --library target/debug/libdutiva_uniffi.so --language swift --out-dir bindings/uniffi/swift
cd apps/invest-wear && DUTIVA_LIB_DIR=../../target/debug ./gradlew :core-check:test   # Kotlin on the JVM
DUTIVA_LIB_DIR=target/debug bindings/uniffi/swift-check/run.sh                          # Swift (Linux or macOS)
cd apps/invest-wear && ./gradlew :app:assembleDebug       # Wear OS APK (Android SDK + cargo-ndk; builds the core per ABI)
```

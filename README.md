# dutiva-platform

The native Dutiva platform: one Rust core, thin clients for every device.
The decision behind it is [ADR-0001](docs/adr/0001-native-platform.md).

```
core/dutiva-core/            Rust: encrypted store, ledger, sync, Supabase client (no UI, no platform SDK)
packages/dutiva_bridge/      Flutter plugin over the core: rust/ (flutter_rust_bridge adapter),
                             lib/src/rust/ (generated Dart), cargokit/ (builds Rust per platform)
packages/dutiva_design/      Flutter: semantic tokens, two designed themes
packages/dutiva_l10n/        Flutter: every user-facing string as an en/fr pair
apps/invest/                 Dutiva Invest — Flutter (iOS, Android, Googlebook OS, Linux)
apps/wellness/               Dutiva Wellness — later
bindings/uniffi/             UniFFI adapter for native watch / XR clients — when wanted
tools/                       Machine setup scripts
docs/adr/                    Architecture decision records
```

Backends stay in the product repos (`dutiva-canada/invest`,
`dutiva-canada/wellness`): Supabase migrations, RLS and edge functions.

## Toolchain

Always the latest stable release of each tool. Verified 2026-11-09:

| Tool | Version |
|---|---|
| Rust | 1.99.1 (edition 2024) |
| Flutter / Dart | 3.47.9 / 3.13.7 |
| flutter_rust_bridge (crate, Dart, codegen) | 2.13.0, pinned together |
| Android SDK (`C:\Users\Marti\src\android-sdk`) | platform 37.2, build-tools 37.0.0, platform-tools 37.0.1, command-line tools 23.0 |
| Android NDK / CMake | 30.0.16248370 / 4.1.2 |
| cargo-ndk | 4.1.2 (Rust targets: aarch64, x86_64, armv7 Android) |
| Java (Gradle) | Corretto 25 LTS |
| SQLCipher | 4.19.0 (SQLite 3.53.4), via rusqlite 0.41 |

## Machine setup

- **Windows:** turn on Developer Mode (Settings → System → For
  developers). Flutter needs it to build any app with plugins.
- **Windows, Android builds:** run `tools\setup-windows.ps1` once. SQLCipher
  builds OpenSSL from source per Android ABI; the script gives Git's Perl
  the modules that build needs. Known limit (ADR-0001, spike results):
  the OpenSSL build currently works when cargo runs from **Git Bash**, not
  from a plain Windows shell or Android Studio. The first build per ABI
  takes about 45 minutes; later builds reuse it.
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
cargo test -p dutiva-core                              # core tests
cargo clippy -p dutiva-core --all-targets -- -D warnings
flutter pub get                                        # resolve the Dart workspace
flutter analyze apps packages/dutiva_design packages/dutiva_l10n packages/dutiva_bridge
cd apps/invest && flutter test                         # app tests
cd packages/dutiva_bridge && flutter_rust_bridge_codegen generate   # after changing rust/src/api
```

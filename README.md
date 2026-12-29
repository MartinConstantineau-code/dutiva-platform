# dutiva-platform

The native Dutiva platform: one Rust core, thin clients for every device.
The decision behind it is [ADR-0043](docs/adr/0043-platform-public-surface.md);
how it is built is in the [engineering wiki](docs/wiki/Home.md); the
documentation areas and their truth types are mapped in
[docs/README.md](docs/README.md).

```
core/dutiva-core/            Rust: encrypted store, ledger, sync, Supabase client (no UI, no platform SDK)
core/dutiva-sqlcipher/       Builds SQLCipher with libtomcrypt (no OpenSSL) for every target
packages/dutiva_bridge/      Flutter plugin over the core: rust/ (flutter_rust_bridge adapter),
                             lib/src/rust/ (generated Dart), cargokit/ (builds Rust per platform)
packages/dutiva_carry/       Carrying one memory between Dutiva apps through the share sheet (ADR-0046)
packages/dutiva_files/       Owner-only exact file and directory primitives for sensitive native artifacts
packages/dutiva_vault/       Confirmed native encrypted-vault recovery: fail-closed quarantine and reboot
packages/dutiva_design/      Tokens from one JSON source (tokens/), generated for Flutter,
                             Kotlin and Swift; the two designed themes
packages/dutiva_web/         What an app needs only in the browser: the vault, the browser bar, the install offer (ADR-0043)
packages/dutiva_l10n/        Every user-facing string as an en/fr pair; money and date
                             formats; Invest's and Wellness's ported catalogues (invest.dart, wellness.dart);
                             native/ (generated Android and Apple string resources)
apps/invest/                 Dutiva Invest — Flutter (iOS, Android, Googlebook OS, Linux)
apps/invest-wear/            Dutiva Invest for Wear OS — Kotlin + Compose over UniFFI (:app),
                             and the Kotlin bindings run on the JVM (:core-check)
apps/wellness/               Dutiva Wellness — Flutter (iOS, Android, Googlebook OS, Linux): its own account and vault
apps/hr/                     Dutiva HR (ADR-0051) — Flutter, phone first; served in the browser today
apps/careers/                Dutiva Careers (ADR-0051): the candidate's app, on HR's project — Flutter, in the browser today
apps/library/                Dutiva Library (ADR-0055): a private, encrypted vault for a person's own files — local/testing by default, compile-time hosted sync capable, with no hosted project yet
apps/ops/                    Dutiva Ops (ADR-0053) — Flutter; backend source in backends/ops
apps/press/                  Dutiva Press (ADR-0052) — Flutter; its backend lives in backends/press
apps/sentinel/               Dutiva Sentinel (ADR-0054) — Flutter; backend source in backends/sentinel
apps/kindbudget/             Transitional standalone KindBudget Android source imported from GitHub;
                             consolidation input, not yet a core-native product app
apps/nova/                   Transitional Nova web/PWA and Android assistant source imported from GitHub;
                             the user-facing assistant consolidation input, not yet core-native
apps/genai/                  Standalone GenAI reference/prototype source imported from GitHub;
                             extraction/reference only under Nova-first consolidation
apps/imported-personal-sources.json  Exact source commits, file/byte counts and unmerged draft-pull-request
                             heads for those three imported personal app implementations
packages/dutiva_access/      Sensory and access settings, the same in every app (ADR-0044)
packages/dutiva_device_ai/   A model on this device for an app's assistant and the shared pinned public model store (ADR-0047)
packages/dutiva_mira/        Mira, Wellness's illustrated guide: her figure, office and rig, drawn in code
packages/dutiva_voice/       Mira's ear and voice (ADR-0047); the rules stay in the core
core/dutiva-speech/          Rust: the on-device voice engine (June, ADR-0047), feature `local-voice` only
core/dutiva-jxl/             Rust: libjxl's encoder for Library's JPEG XL (ADR-0055); outside default builds
bindings/june-web/           June's engine for the browser (ADR-0047)
site/                        dutiva.ca, the static marketing site (ADR-0043; its own README)
deploy/                      The one Vercel project's routing and headers (vercel.dart, middleware.js, ADR-0043)
                             and models.dutiva.ca, the shared model store's origin (ADR-0047)
bindings/uniffi/             UniFFI adapter for native clients (watchOS, visionOS, Wear OS,
                             Android XR): src/ (Rust), kotlin/ and swift/ (generated),
                             swift-check/ (the Swift bindings and design tokens run under Swift Testing),
                             bindgen/ (the host-only generator)
docs/                       Documentation map and documentation-system rules (README.md)
docs/adr/                    Architecture decision records (README.md indexes them)
docs/specs/                  Durable specs and their schema drafts (memory-record.md)
docs/architecture/           Living target/explanatory architecture and adoption state
docs/plans/                  Active execution/research plans (README.md indexes them)
docs/operations/             Operator procedures and machine-readable operational data
docs/validation/             Dated validation and production evidence (README.md and register.json index it)
docs/archive/                Superseded decisions, completed plans, obsolete drafts and decision inputs
docs/wiki/                   Engineering wiki: how each part works (start at Home.md)
tool/                        Repo scripts: gates.sh (every check below, the same CI runs),
                             check_docs.dart (wiki and parity drift guard),
                             gen_tokens.dart (design tokens for every client),
                             gen_strings.dart (en/fr string resources for native clients),
                             gen_pronunciation.dart (the core's pronunciation data, exported for the server)
```

Backend source lives in [`backends/`](backends/README.md) by product,
preserving database/authorization isolation and the existing HR/Careers
compatibility exception. The source-consolidation cutover is complete; that
does not mean the backend-neutral migration is complete. ADR-0045 governs
the target and ADR-0048 governs cost. The product repositories remain
historical backend evidence and frontend/content inputs. `docs/devin/` holds
reusable session orientation; `docs/devin/archive/` contains historical task
briefs. Backend target architecture lives in
[`docs/architecture/backend/`](docs/architecture/backend/README.md), migration
plans in [`docs/plans/`](docs/plans/README.md), and operator procedures in
[`docs/operations/`](docs/operations/README.md); none is current operational
truth until implemented and verified.

## Toolchain

Always the latest stable release of each tool. Verified 2026-11-27:

| Tool | Version |
|---|---|
| Rust | 1.100.1 (edition 2024) |
| Flutter / Dart | 3.50.3 / 3.14.3 |
| flutter_rust_bridge (crate, Dart, codegen) | 2.13.0, pinned together |
| Android SDK | platform 37.2, build-tools 37.0.0, platform-tools 37.0.1, command-line tools 23.0 |
| Android NDK / CMake | 30.0.16248370 / 4.1.2 |
| cargo-ndk | 4.1.2 (Rust targets: aarch64, x86_64, armv7 Android) |
| Java (Gradle) | Corretto 25 LTS |
| SQLCipher | 4.20.0 (SQLite 3.54.1) with libtomcrypt 1.18.2, via rusqlite 0.41; the browser's through sqlite-wasm-rs 0.6, the same version |
| UniFFI | 0.32.2 |
| Gradle / Android Gradle plugin / Kotlin | 9.9.0 / 9.5.1 / 2.4.21 |
| Compose for Wear OS / JNA | 1.7.1 / 5.19.1 |
| Swift (Linux checks; Apple builds use Xcode's) | 6.4.2 |
| Xcode / CocoaPods (iOS) | 26.6 / 1.17.0 |
| Node.js (edge and transport contract tests) | 22.16.0 |
| Python Playwright (browser vault and transport regressions) | 1.66.1 (verified 2026-12-20); CI image `mcr.microsoft.com/playwright/python:v1.66.1-noble` |
| Python cryptography (Sentinel managed-enrollment lab proofs) | 51.0.1 (verified 2026-12-20) |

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
  libgtk-3-dev libsecret-1-dev`, Flutter, Rust, Chrome and cargo-deny
  (`cargo install --locked cargo-deny`). The keyring must have a login
  collection (`gnome-keyring-daemon --login`), as a desktop session provides;
  without one the app waits at "Waiting for this device's key store".
- **Sentinel Python validation:** `python3 -m pip install --user
  cryptography==51.0.1`. Python's standard library has no Ed25519 signer; the
  pinned library backs the disposable managed-enrollment key-custody proof
  tests.
- **iOS:** macOS with Xcode and CocoaPods. The full gates also use
  Homebrew's LLVM (Apple clang has no wasm target); cargo-deny is required on
  every gate host. watchOS and visionOS still need their own checks.

## Configuration

The apps never contain server addresses or keys. Pass them at build time:

```bash
flutter run --dart-define=SUPABASE_URL=https://<project>.supabase.co --dart-define=SUPABASE_ANON_KEY=<anon key>
```

## Release signing (Android)

Release builds of every phone app and the Wear app are signed with
the upload key, never committed. Make it once with the JDK's `keytool`:

```bash
keytool -genkeypair -v -keystore ~/keys/dutiva-upload.jks -keyalg RSA -keysize 4096 -validity 10000 -alias upload
```

Then give it to the build in `apps/<app>/android/key.properties`
(`apps/invest-wear/key.properties` for the watch; ignored by Git) or, on a build machine, as `DUTIVA_UPLOAD_STORE_FILE`,
`DUTIVA_UPLOAD_STORE_PASSWORD`, `DUTIVA_UPLOAD_KEY_ALIAS` and
`DUTIVA_UPLOAD_KEY_PASSWORD`:

```properties
storeFile=/home/you/keys/dutiva-upload.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

Keep the keystore and its passwords backed up outside the repo; with
Play App Signing, Google keeps the app's signing key and this one only
uploads. Without a key a release build fails. For a deliberate local
release-mode smoke build only, set `DUTIVA_ALLOW_DEBUG_RELEASE=true`; the
build then signs with the debug key and says so, and Play refuses it.
Nothing of an app is backed up or carried to a
new phone by Android (`data_extraction_rules.xml`): the vault's key never
leaves the Keystore, so a new phone signs in and syncs.

## Device targets

The Android build is also the Googlebook OS and Chromebook build: it
ships arm64-v8a **and** x86_64 (Intel laptops), never requires a
touchscreen, and runs in resizable windows. Every screen is adaptive
(phone, tablet, laptop window: two panes from 840 px) and works with
keyboard, mouse and trackpad. Watches and headsets get native clients over
UniFFI (ADR-0043).

## Commands

Use the narrowest product gate for ordinary work; each app and backend
validates independently instead of paying the whole platform cost:

```bash
tool/gates_app.sh invest                       # one app: product bridge composition + its Flutter gate
tool/gates_app.sh invest --browser             # add only Invest's compiled browser evidence
tool/gates_backend.sh invest deno              # one backend's Deno check/tests
tool/gates_backend.sh invest vitest            # one backend's Vitest contracts
tool/gates_backend.sh invest sql               # one backend against disposable PostgreSQL
tool/gates_member.sh apps/invest               # one Flutter workspace member
tool/check_product_features.sh invest          # one product's Rust feature-composition shard
```

`tool/gates.sh` remains the full platform sweep for broad shared-core,
cross-product, build-system, deployment or release validation (`--quick`
for the Rust workspace, the generated files and the docs; `--quick-static`
for the static/generated/docs contracts that do not execute Rust; `--rust` or
`--dart` for one side). `tool/check_product_features.sh` defaults to the
full shared-plus-product sweep and accepts `shared`, one product, or a
comma-separated product shard list. The pre-push hook runs the scoped quick
gate, in WSL when pushed from Windows: Rust-free static/generated/docs
contracts every time, plus the Rust workspace only when pushed files can
affect it. A product-specific bridge input further limits the feature-composition
part to that product; shared core or workspace input remains a conservative
full sweep. Turn it on once per clone with `git config core.hooksPath .githooks`.

```bash
cargo test -p dutiva-core --all-features               # core tests (all features: includes the preview book)
cargo clippy --workspace --all-features --all-targets -- -D warnings
flutter pub get                                        # resolve the Dart workspace
flutter analyze apps packages/dutiva_design packages/dutiva_l10n packages/dutiva_bridge packages/dutiva_carry
cd apps/invest && flutter test                         # app tests (and apps/wellness)
dart run tool/check_docs.dart                          # docs: links, index, binding parity and documentation-system structure
python3 tool/gen_validation_index.py --check             # validation evidence index/register are current
dart run tool/check_assistant.dart                     # the assistant: shared pieces and words in every app
dart run tool/gen_tokens.dart                          # after editing packages/dutiva_design/tokens (--check verifies)
dart run tool/gen_strings.dart                         # after changing a string a native client uses (--check verifies)
dart run tool/gen_pronunciation.dart                   # after editing core/dutiva-core/src/data/pronunciation.json: the server's export (--check verifies)
dart run tool/fr_review.dart                           # after changing a string: the French review list (--check verifies)
dart run tool/check_pwa.dart                           # each app's web/ is still an installable, offline web app (ADR-0043); every staged PNG is a real PNG
cd apps/invest && flutter run --dart-define=DUTIVA_PREVIEW=true   # the app on the preview book, no server
cd packages/dutiva_bridge && flutter_rust_bridge_codegen generate && cd ../.. && dart run tool/frb_pool.dart && cargo fmt --all && (cd packages/dutiva_bridge && dart format lib)   # after changing rust/src/api/core.rs
./tool/gen_library_bridge.sh   # after changing rust/src/api/library.rs: Library's product surface (ADR-0043)
./tool/gen_careers_bridge.sh   # after changing rust/src/api/careers.rs: Careers' product surface (ADR-0043)
./tool/gen_press_bridge.sh   # after changing rust/src/api/press.rs: Press' product surface (ADR-0043)
./tool/gen_sentinel_bridge.sh   # after changing rust/src/api/sentinel.rs: Sentinel's product surface (ADR-0043)
./tool/gen_ops_bridge.sh   # after changing rust/src/api/ops.rs: Ops' product surface (ADR-0043)
./tool/gen_invest_bridge.sh   # after changing rust/src/api/invest.rs: Invest's product surface (ADR-0043)
./tool/gen_wellness_bridge.sh   # after changing rust/src/api/wellness.rs: Wellness' product surface (ADR-0043)

# Native clients (UniFFI). After changing bindings/uniffi/src, regenerate both languages:
cargo build -p dutiva-uniffi
cargo run -p dutiva-uniffi-bindgen -- generate --library target/debug/libdutiva_uniffi.so --language kotlin --out-dir bindings/uniffi/kotlin
cargo run -p dutiva-uniffi-bindgen -- generate --library target/debug/libdutiva_uniffi.so --language swift --out-dir bindings/uniffi/swift
cargo build -p dutiva-uniffi --no-default-features --features invest,preview   # Invest Wear's product-only binding
cargo run -p dutiva-uniffi-bindgen -- generate --library target/debug/libdutiva_uniffi.so --language kotlin --out-dir bindings/uniffi/kotlin-invest
cargo build -p dutiva-uniffi   # restore the all-products host library before the Kotlin/Swift checks
cd apps/invest-wear && DUTIVA_LIB_DIR=../../target/debug ./gradlew :core-check:test   # Kotlin on the JVM
DUTIVA_LIB_DIR=target/debug bindings/uniffi/swift-check/run.sh                          # Swift (Linux or macOS)
cd apps/invest-wear && ./gradlew :app:assembleDebug       # Wear OS APK (Android SDK + cargo-ndk; builds the core per ABI)
```

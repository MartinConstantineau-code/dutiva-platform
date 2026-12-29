# dutiva-platform

Dutiva is a family of apps for personal life and organizational work. The apps share a foundation, but each product has its own purpose and information boundaries.

**Start with [Understanding Dutiva](docs/README.md)** to explore the products, privacy, artificial intelligence, accessibility and development status in plain language. Each subject leads to its technical details. [Lire en français (version à réviser)](docs/fr/README.md).

## More technical details

The native Dutiva platform: one Rust core, thin clients for every device.
The decision behind it is [ADR-0043](docs/adr/0043-platform-public-surface.md);
how it is built is in the [engineering wiki](docs/wiki/Home.md); the
documentation areas and their truth types are mapped in
[docs/README.md](docs/README.md).

For the source tree, shared packages, product identifiers and bindings, use
[the repository layout](docs/wiki/Architecture.md#repository-layout). That
is the maintained implementation map; this README keeps setup, signing
and command instructions for contributors.


Backend source lives in [`backends/`](backends/README.md) by product,
preserving database/authorization isolation and the existing HR/Careers
compatibility exception. The source-consolidation cutover is complete; that
does not mean the backend-neutral migration is complete. ADR-0045 governs
the target and ADR-0048 governs cost. This is the only maintained product repository. Other Dutiva repositories are retired and must not be required for builds, documentation or decisions. Missing public routes are tracked in the [roadmap](docs/wiki/Roadmap.md#known-gaps). [AGENTS.md](AGENTS.md#session-orientation-and-finish-report) holds reusable session orientation; [backend conventions](backends/README.md#supabase-compatibility-backend-conventions) are maintained with backend ownership. The [old session index](docs/devin/README.md) preserves links and historical task briefs. Backend target architecture lives in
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

For the current hosted compatibility configuration, supply the product’s service URL and public anonymous key at build time. Do not embed privileged server keys. Archive can use its own local vault or supported portable pairing; Santé also has a separately documented own-server configuration. See [build modes](docs/wiki/Testing.md#build-and-test-modes) for the actual startup requirements:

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

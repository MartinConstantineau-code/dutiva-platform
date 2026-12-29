# Wear OS

A watch version of Investissement demonstrates the shared foundation on another device. The documented build shows preview data and has not yet been run on a watch or emulator. See [Investissement](Invest-App.md).

## More technical details

Back to [Home](Home.md). Dutiva Invest for Wear OS (`apps/invest-wear`):
a native Kotlin client with Compose for Wear OS over the Rust core
through UniFFI. It is the proof that the core works beyond Flutter
(ADR-0043).

## Status

- **Built:** debug and release APKs.
- **Not run yet** on a watch or an emulator. The Wear OS 7 emulator
  did not boot on the development laptop while it was short of memory.
- **It shows the core's preview book.** Watch sign-in, and sync through
  the paired phone, come with the watch product work.

## Gradle projects

`settings.gradle.kts` defines two projects:

| Project | What it is | Needs |
|---|---|---|
| `:core-check` | The generated Kotlin bindings, run on the JVM against the host build of the core. | A JDK and Rust. Runs on CI and WSL. |
| `:app` | The Wear OS app. | The Android SDK. Included only when `ANDROID_HOME` or `local.properties` points at one. |

Versions are in `gradle/libs.versions.toml`: Gradle 9.9.0, Android Gradle
plugin 9.5.1 (it compiles Kotlin itself; only the Compose compiler plugin
is applied), Kotlin 2.4.21, Compose for Wear OS 1.7.1, JNA 5.19.1.

## The app (`:app`)

- **Ids:** application id and namespace `ca.dutiva.invest.wear`.
- **SDK levels:** compile SDK 37.2 (current androidx releases require
  37), target 37, minimum 33 (Wear OS 4 and later).
- **Manifest:** `android.hardware.type.watch` and standalone (it runs
  without a phone app); `allowBackup` off.
- **ABIs:** arm64-v8a and armeabi-v7a for watches, x86_64 for the
  emulator.
- **Release builds** shrink with R8 (`isMinifyEnabled`).
  `proguard-rules.pro` keeps what JNA and the generated bindings load
  by reflection.
- **The bindings** are the same generated Kotlin `:core-check` runs:
  `bindings/uniffi/kotlin` is added as a source directory.
- **The design tokens** come the same way: the generated
  `packages/dutiva_design/native/kotlin` is a source directory, and the
  app builds its Wear Material 3 colour scheme from `DutivaTokens.dark`
  (watch faces are dark).
- **JNA** comes in as its Android archive (`@aar`), which carries its
  own per-ABI `libjnidispatch.so`.

### How the core gets in

The `cargoNdk` task runs before `preBuild`:

```
cargo ndk -t arm64-v8a -t armeabi-v7a -t x86_64 -P 33 -o build/rustJniLibs build -p dutiva-uniffi --release
```

It writes `libdutiva_uniffi.so` per ABI into `build/rustJniLibs`, which
is a `jniLibs` directory. The `.so` sizes are 3.8 MB (arm64-v8a), 3.1 MB
(armeabi-v7a) and 4.1 MB (x86_64); the release APK with all three is
13.9 MB. The first build of each ABI compiles SQLCipher from C and takes
a few minutes.

### Code

| File | What it holds |
|---|---|
| `BookViewModel.kt` | One `DutivaCore.preview()` for the app's life, closed in `onCleared`. Every core call runs on `Dispatchers.IO`. Exposes `BookState` (totals, accounts, entries per account, an error string) as a `StateFlow`. |
| `MainActivity.kt` | `SwipeDismissableNavHost` with two screens. |
| `Money.kt` | Money formatting from the core's exact text, the same rules as `dutiva_l10n`: never a bare `$` (`CA$1,234.50`, `1 234,50 $ CA`). |
| (no `res/`) | Every string comes from `packages/dutiva_l10n/native/android/invest`, generated from the shared catalogue by `tool/gen_strings.dart` and added as a resource directory in `app/build.gradle.kts` ([Internationalization](Internationalization.md#native-clients)). |

**Home** shows cash per currency (with the projected figure when entries
are pending), each account as a card, a note that this is the preview
book, and the core's version.

**Account** is quick capture on the wrist:

- the balance, with the projected one when entries are pending;
- deposit 20 and deposit 50, withdraw 20;
- pending entries, with **Cancel entry** while one can still be taken
  back;
- the five most recent synced entries.

`Overdraft` and `AlreadySent` get their own message, in the phone app's
words; any other failure gets a generic one. The account count is a
plural (`R.plurals.accounts_count`).

`MoneyTest.kt` mirrors `dutiva_l10n`'s format tests: Canadian dollars in
both languages never bare, US dollars and other currencies, and exact
decimals never rounded through a double.

## The binding checks

`:core-check` (`CoreFromKotlinTest.kt`, 14 tests) runs the real core from
Kotlin on the JVM. The test JVM gets `jna.library.path` from
`DUTIVA_LIB_DIR` and `--enable-native-access=ALL-UNNAMED`, which Java 25
wants for JNA.

The Swift twin is `bindings/uniffi/swift-check`: the same six cases under
Swift Testing, on Linux with Swift 6.4.2. An Apple build (watchOS,
visionOS) would link the `staticlib` and needs macOS; it has not been
run.

## Commands

```bash
cargo build -p dutiva-uniffi
cd apps/invest-wear && DUTIVA_LIB_DIR=../../target/debug ./gradlew :core-check:test   # Kotlin on the JVM
cd apps/invest-wear && ./gradlew :app:testDebugUnitTest                              # MoneyTest
cd apps/invest-wear && ./gradlew :app:assembleDebug                                  # the APK (builds the core per ABI)
DUTIVA_LIB_DIR=target/debug bindings/uniffi/swift-check/run.sh                         # Swift
```

Point `DUTIVA_LIB_DIR` at wherever Cargo put `libdutiva_uniffi`: when
`CARGO_TARGET_DIR` is set, that directory's `debug/`.

### Today on the watch

Phase 6 of the native Invest plan. The home list opens with Today,
from the same core: in drop mode (the server's `stress`), the plan
first, with the line crossed and the holder's own words; the
portfolio's value and its change since the last check; and how many
trades wait for an OK. Then cash and each account, as before. The
words are generated from the catalogue (`tool/gen_strings.dart`'s
Invest set). Its Kotlin compiles (`:app:compileDebugKotlin`); not yet
seen on a watch.

## What comes next for the watch

- **A run** on a Wear OS emulator or a watch, recorded in the ADR.
- **Sign-in and sync through the paired phone** (the Wear Data Layer),
  falling back to a direct sync, both on the same core protocol.
- **Tiles and complications** for a glance at the balance.

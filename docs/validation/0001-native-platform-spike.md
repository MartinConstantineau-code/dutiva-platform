# Validation: ADR-0001 native-platform spike and implementation evidence

**Status:** Living validation record. Implementation evidence is separated
from architectural decisions in [ADR-0001](../archive/adr/0001-native-platform.md).
**Started:** 2026-11-09
**Scope:** technical validation for the shared Rust core, Flutter clients,
native bindings, encrypted store, synchronization, device builds and
platform-specific constraints.

This document preserves measurements, implementation findings, emulator
limits, resolved defects and verification gaps. Emulator results are not
physical-device evidence. Debug and release measurements are identified
where the original evidence identifies them. Implemented functionality is
not treated as validated functionality unless a verification result says
so.

## Spike results (2026-11-09)

The Invest cash ledger, end to end, as far as this machine allowed.

**Built and verified**

- `dutiva-core`: fixed-precision money, a SQLCipher store (raw 256-bit
  key; a wrong key does not open it; no plaintext on disk), the ledger
  (server rows and the member's pending entries kept apart), an outbox
  with idempotency keys, and the sync engine against Supabase (GoTrue
  email codes, PostgREST reads with numerics cast to text, `invest-bot`
  writes). 20 unit tests, including a lost response retried without a
  double post, a refused entry kept with its reason without blocking
  the queue, offline stopping the queue in order, a token renewed
  mid-sync, and a different person signing in starting from nothing.
  Clippy pedantic clean. The watch build (`--no-default-features`)
  compiles.
- Server: `record-cash` accepts an `opId`; migration `0026` posts each op
  once per holder. Verified on PostgreSQL 18 (replay, overdraft,
  cross-holder refusal, key scope, guards, no client grant, re-run).
  Applied to the INVEST project on 2026-11-09 (recorded as `0026`) and
  merged to Invest `main` (`d5d0d4e`).
- `dutiva_bridge` (flutter_rust_bridge 2.13 + cargokit) and the Invest
  app: email-code sign-in, an adaptive ledger (one pane on phones, two
  from 840 px), the record form, pending and refused states, sync on
  launch, resume, pull and after each entry, en/fr, both themes.
- **Android native libraries** for arm64-v8a (3.9 MB), armeabi-v7a
  (3.2 MB) and x86_64 (4.2 MB), cross-compiled from a plain Windows shell:
  the core, SQLCipher with libtomcrypt, and rustls. They depend only on
  Android's `libc`, `libm`, `libdl` and `liblog`.
- **Linux release build, end to end:** Flutter UI → bridge → core with
  SQLCipher. First measured with OpenSSL: bundle 36 MB (Flutter engine
  17 MB, Rust core with SQLCipher, OpenSSL and rustls 9.1 MB, Dart code
  5.9 MB); with libtomcrypt in place of OpenSSL, 31 MB and 4.6 MB. It
  launches,
  stores its key in the system keyring and opens the encrypted book.
  WSL timings (software rendering, a fresh keyring) are not
  representative and are not recorded as results.

**Found**

1. **SQLCipher's vendored OpenSSL was the costliest part of the stack, so
   it is gone.** It built from source per target (about 45 minutes per
   Android ABI here) and needed a Unix-style Perl and shell, so on Windows
   it built only from Git Bash, never from Android Studio or Gradle.
   **Decided 2026-11-09: SQLCipher with libtomcrypt.** `core/dutiva-sqlcipher`
   compiles SQLCipher 4.19 and libtomcrypt 1.18.2 (from `sqlcipher-src`)
   into one static library that rusqlite links in place of a system
   `sqlcipher`; pkg-config is switched off repo-wide so a system copy
   can never be picked up. The libtomcrypt configuration mirrors
   `sqlite-wasm-rs`'s SQLCipher build minus its WebAssembly-only parts,
   and keeps the OS random source (`/dev/urandom`, `CryptGenRandom`) with
   no clock fallback, so a failed random source fails the open. A test
   checks `PRAGMA cipher_provider` is `libtomcrypt`. Result: Android
   builds from a plain Windows shell in about 4 minutes per ABI, with no
   Perl, and the libraries are less than half the size. The format is the
   one SQLCipher's WebAssembly build uses, so it also serves the future
   web app.
2. **Windows needs Developer Mode** for any Flutter app with plugins.
3. **Linux needs a keyring with a login collection.** Without one the
   key store waits; the app now says what it is waiting for.
4. `sync` is reserved in Dart; the binding is `sync_()`. Error types
   cross the bridge as a plain enum plus a code, so no second code
   generator (freezed) is needed.

**The second binding surface (2a), 2026-11-10.** The same core, reached
from Kotlin and Swift with no Flutter involved:

- `bindings/uniffi` (UniFFI 0.32.2) exposes the bridge's surface (one
  object, plain records, one error enum) over `dutiva-core` built with
  only `store`, `sync` and `preview`: the watch slice of section 6, with
  no memory engine or on-device AI. The generated Kotlin and Swift are
  committed beside it; the generator is its own host-only crate so its
  CLI never reaches a device build.
- `Core::open_preview` (feature `preview`): an encrypted in-memory book
  seeded with two sample accounts and an always-offline backend. Every
  local rule runs for real. It serves SwiftUI and Compose previews,
  demos, and the binding checks below.
- **Kotlin, run:** 33 JUnit tests on JVM 25 (Gradle 9.9, JNA 5.19)
  against the Linux build of the core: the preview book's rules,
  refusals as typed exceptions (`DutivaException.Overdraft`…), French
  amounts and exact decimals, an encrypted file that refuses a wrong
  key, and 64 entries recorded from 8 threads on one core.
- **Swift, run:** the same 6 checks under Swift Testing with Swift 6.4.2
  on Linux, through the generated Swift and C header as SwiftPM modules.
  An Apple build (watchOS, visionOS) links the same sources against the
  `staticlib`; it needs macOS and was not run here.
- **Wear OS, built:** `apps/invest-wear`, Kotlin with Compose for Wear OS
  1.7 (AGP 9.5, compile SDK 37.2, min SDK 33), opens the preview book and
  shows cash per currency, each account, quick deposits and withdrawals,
  pending entries with cancel, and recent history, in en/fr. Gradle
  builds the core for arm64-v8a (3.8 MB), armeabi-v7a (3.1 MB) and
  x86_64 (4.1 MB) through cargo-ndk; the release APK with all three is
  13.9 MB (R8 on). It has run on a Wear OS 5 emulator (below), but not on
  a physical watch, and it has no sign-in or phone-companion sync: those
  come with the watch product work.
- Found: current androidx releases require compile SDK 37; Java 25
  wants `--enable-native-access` for JNA; on Android, `kotlin.test` needs
  its JUnit 5 adapter named; UniFFI's generated Swift module map names
  Darwin, so the Linux check carries its own.

**On Android, 2026-11-10.** The Flutter app ran on the Android 17
emulator (API 37.2, x86_64, 16 KB memory pages), built on Windows once
Developer Mode was on.

- The x86_64 release APK is 24.8 MB. A cold start to the first screen
  took 3.2 s on a heavily loaded laptop; that is an emulator figure, not
  a phone one.
- **Normal build:** it opens the sign-in screen and creates `invest.db`
  in the app's private files, readable only by the app. The first bytes
  are random, not the `SQLite format 3` header, and neither the database
  nor its write-ahead log holds any plain SQL text. The database key is
  stored wrapped by `flutter_secure_storage`, whose wrapping key comes
  from the Android Keystore; it is never stored raw.
- **Preview build** (`--dart-define=DUTIVA_PREVIEW=true`): it opens the
  sample book. Recording a deposit, the pending state and projected
  balance, and cancelling through the confirm dialog all worked on the
  device.
- **Two bugs** showed up only on the device, and both are now fixed and
  covered by tests:
  - The keyboard covered the record sheet. The sheet read the keyboard
    height from the screen's context instead of its own.
  - The phone's account page still offered Sync in preview.
- **Emulator setup:** this emulator image needed software rendering
  (`-gpu swiftshader_indirect`) and three-button navigation. Gesture
  navigation crashed SurfaceFlinger's region sampling, and `screencap`
  failed the same way, so screenshots were taken from the emulator host
  side. Its UWB service also crash-loops. None of this involves the app.

**Wellness on Android, 2026-12-06.** The same Android 17 emulator image
(API 37, x86_64, Google Play, GMS core 26.11.36) booted and ran the
configured Wellness debug build once three-button navigation was selected
with `cmd overlay enable-exclusive --category
com.android.internal.systemui.navbar.threebutton`. Before that switch the
image's gesture-navigation region sampling repeatedly crashed
SurfaceFlinger and took the package service down with it. The x86_64
split debug APK installed, cold-started in 8.9 s, and drew the member
sign-in screen; debug memory was 386 MB PSS / 490 MB RSS, with the
notification permission still undecided until the reminders switch asks
for it. Firebase client dart-defines were not available, so native
reminders stayed hidden and no live push registration or delivery was
validated. These are emulator figures and a sign-in-surface check, not
physical-phone or push evidence.

The Wear OS 7 signed emulator image did not boot far enough to run the
watch app. It never reached adb in two tries of 10 minutes or more on a
memory-constrained laptop, and again did not reach adb after nine
minutes on 2026-12-06 with about 20 GB free. That is an emulator-image
limit, not evidence against the app: a Wear OS 5 emulator (API 34,
x86_64) booted normally on the same machine, installed the debug APK,
and cold-started the preview in 3.5 s. The app drew the portfolio,
cash and account rows, scrolled without a crash, and measured 88 MB
PSS / 207 MB RSS in the debug build. These are emulator figures, not a
physical watch's.

## Implementation history from ADR-0001 action items

Completed work, with its original dates and evidence references:

1. [x] Create the `dutiva-platform` repo and move ADR-0001 there
   (2026-11-08).
2. [x] Prove the second binding surface (2026-11-10: Kotlin and Swift
   run, Wear OS APK built; see the spike results above). The same core
   call ran from a UniFFI-generated Kotlin test, so native watch and XR
   clients were validated before they were needed.
3. [x] Specify the memory record and its sync rules as a schema and
   migration draft, mapping the existing `invest_memories` and Mira memory
   rows onto it (2026-11-10: `docs/specs/memory-record.md` and its drafts
   in `docs/specs/memory/`). The product backends now carry the
   implementations: Wellness's `20261120000000_portal_memory_items` and
   Invest's `0030_invest_memory_vault`. It refines ADR-0001 section 4:
   `source` names the author only, `scope` splits from a consent column,
   and a delete erases the content at once and keeps a tombstone.
4. [x] Port the design tokens and the en/fr catalogues into
   `dutiva_design` and `dutiva_l10n` (2026-11-10, for Invest: tokens in
   one JSON source generating Dart and Kotlin; the shared common, status,
   error and vocabulary catalogues; for Wellness, its own token file and
   its shared catalogue, the same day; on 2026-11-11, Android and Apple
   string resources generated from the catalogue for native clients, and
   Swift token output for both products. See the wiki's Design system and
   Internationalization pages).
5. [x] Add APNs/FCM to `portal-notify` alongside web push (2026-11-28:
   Wellness's `portal_device_tokens` migration is applied and
   `portal-notify` carries fixed-text APNs and FCM send paths beside web
   push. Wellness's Android/iOS token registration is implemented in the
   platform; the native channels still need founder-set secrets, Android
   Firebase configuration, iOS signing/provisioning and live device
   verification before a device can receive one).
6. [x] AI gateway: add spend caps and per-route cost telemetry; add a
   `routingPrefs` entry and test for each new aggregator before its row
   exists (implemented in the Wellness and Invest backends: priced
   telemetry, usage/spend ceilings, cloud-off tests, and OpenRouter
   `provider.data_collection: "deny"` routing-pref tests. Provider rows
   remain disabled; live activation, budget values and alerting remain
   rollout verification).
7. [x] Write ADR-0002 (shared identity and cross-domain memory):
   [ADR-0002](../archive/adr/0002-identity-and-cross-domain-memory.md), accepted
   2026-11-10.

## Outstanding validation requirements

- Finish the original spike criteria across Android, Linux and iOS:
  end-to-end offline deposit sync plus measured cold start, binary size,
  memory and bridge ergonomics, with device and build type recorded.
- Run the Wear OS app on a physical watch or the signed Wear OS 7
  emulator image.
- Build and validate iOS, Apple Watch and headset clients on macOS.
- Run a live sync against the Invest project with a signed-in holder.
- Measure cold start and memory on real hardware, distinguishing debug
  and release builds.
- Configure Android Firebase, Apple/Firebase secrets and iOS signing or
  provisioning, then verify live push registration and delivery.
- Verify live provider activation, budget values and alerting before any
  cloud inference rollout.
- Complete the Quebec Law 25 privacy impact assessment for the cloud
  rung and legal review before enabling cloud inference for members.
- Update product consent notices to name the aggregator before provider
  activation.

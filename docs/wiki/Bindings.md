# Bindings

Dutiva uses adapters so apps written for different devices can call the same underlying product rules. The adapters translate requests and results rather than making separate business decisions. See [the shared core](Core.md).

## More technical details

## Contents

- [The parity rule](#the-parity-rule)
- [Shared types](#shared-types)
- [Flutter: `packages/dutiva_bridge`](#flutter-packagesdutiva_bridge)
- [Native: `bindings/uniffi`](#native-bindingsuniffi)
- [How each binding is checked](#how-each-binding-is-checked)

Back to [Home](Home.md). Two adapters expose the same core: one for the
Flutter apps, one for native Swift and Kotlin clients. Neither holds a
rule; each converts types and errors. Product facades still delegate
internally to the crate-private `dutiva_core::Core` implementation seam
during ADR-0043. In Flutter and UniFFI, every product uses a product object
over its owned core facade; the monolithic object is retired. Shared
generated types remain while implementation ownership moves off `Core`.
Stateless product helpers may be free functions in their owning product
surface; in UniFFI they are feature-gated globals because UniFFI has no
product namespaces.

## The parity rule

A change to a product facade's public API lands in **both** adapters in the
same commit, with both sets of generated code regenerated
([`AGENTS.md`](../../AGENTS.md), Two binding surfaces). Neither adapter
holds a rule. Browser-only vault snapshot/change/restore calls are the one
exception: no UniFFI client runs in a browser, so they are Flutter-only
([ADR-0043](../adr/0043-platform-public-surface.md)). Économie is the second,
conditional exception: its approved slice-one decision explicitly defers
UniFFI unless a real native companion surface enters scope, so Batch 2 has a
Flutter surface only rather than a speculative unused native surface.

| Product | Flutter object | Kotlin / Swift object |
|---|---|---|
| Invest | `RustLibInvest` / `InvestCore` | `InvestCore` |
| Wellness | `RustLibWellness` / `WellnessCore` | `WellnessCore` |
| HR | `RustLibHr` / `HrCore` | `HrCore` |
| Careers | `RustLibCareers` / `CareersCore` | `CareersCore` |
| Press | `RustLibPress` / `PressCore` | `PressCore` |
| Ops | `RustLibOps` / `OpsCore` | `OpsCore` |
| Sentinel | `RustLibSentinel` / `SentinelCore` | `SentinelCore` |
| Library | `RustLibLibrary` / `LibraryCore` | `LibraryCore` |
| Économie | `RustLibEconomie` / `EconomieCore` | deferred: no native companion surface |

Both adapters take vault keys as bytes and refuse anything but 32 of them
with `StoreLocked`.

## Shared types

Both adapters expose the same conceptual records. Exact-shape shared and
product facade records live in the data-only `core/dutiva-types` crate and
are mirrored compile-checked by the adapters; records whose sync or FFI shape
is intentionally narrowed stay in the owning product adapter. Amounts stay
strings. Shared failure, sync, memory, assistant-autonomy and
local-assistant records keep one Dart type identity through the shared
generated codec surface so packages such as `dutiva_assistant` can work
with any product core.

Errors differ in shape, not in content:

| Core | Flutter: `Failure { kind, code }` (thrown) | UniFFI: `DutivaError` (`DutivaException` in Kotlin) |
|---|---|---|
| `InvalidAmount` | `FailureKind.invalidAmount` | `InvalidAmount` |
| `Overdraft` | `overdraft` | `Overdraft` |
| `AccountNotFound` | `accountNotFound` | `AccountNotFound` |
| `AlreadySent` | `alreadySent` | `AlreadySent` |
| `InvalidMemory` | `invalidMemory` | `InvalidMemory` |
| `MemoryNotFound` | `memoryNotFound` | `MemoryNotFound` |
| `InvalidCheckin` | `invalidCheckin` | `InvalidCheckin` |
| `InvalidMessage` | `invalidMessage` | `InvalidMessage` |
| `InvalidGuide` | `invalidGuide` | `InvalidGuide` |
| `InvalidPractice` | `invalidPractice` | `InvalidPractice` |
| `InvalidPost` | `invalidPost` | `InvalidPost` |
| `StoreLocked` | `storeLocked` | `StoreLocked` |
| `SignedOut` | `signedOut` | `SignedOut` |
| `Offline` | `offline` | `Offline` |
| `InvalidSpeech(code)` | `invalidSpeech`, `code` set | `InvalidSpeech { code }` |
| `InvalidPhoto(code)` | `invalidPhoto`, `code` set | `InvalidPhoto { code }` |
| `InvalidHr(code)` | `invalidHr`, `code` set | `InvalidHr { code }` |
| `InvalidPress(code)` | `invalidPress`, `code` set | `InvalidPress { code }` |
| `InvalidOps(code)` | `invalidOps`, `code` set | `InvalidOps { code }` |
| `InvalidSentinel(code)` | `invalidSentinel`, `code` set | `InvalidSentinel { code }` |
| `InvalidEconomie(code)` | `invalidEconomie`, `code` set | deferred with Économie's UniFFI surface |
| `Rejected(code)` | `rejected`, `code` set | `Rejected { code }` |
| `Server(code)` | `server`, `code` set | `Server { code }` |
| `Store(code)` | `store`, `code` set | `Store { code }` |
| `LocalVoice(code)` | `localVoice`, `code` set | `LocalVoice { code }` |

`LocalVoice`'s `code` is the engine's [`SpeechError::code`]
(`missing_asset`, `asset_hash`, `unknown_voice`, `safety`,
`unsupported_lang`, `too_long`, `nothing_to_say`, `busy`, `cancelled`,
`bad_tune`, `model`) — a built-without-`local-voice` `LocalVoice.load`
always fails `missing_asset`, so every client compiles and degrades
honestly.

`FailureKind` is a plain enum so Dart gets a plain enum, with no extra
code generator.

## Flutter: `packages/dutiva_bridge`

- **`rust/`** is the adapter crate `dutiva_bridge` (`cdylib` and
  `staticlib`). `src/api/core.rs` is now only the shared data/codec surface:
  failure, sync, memory, assistant-autonomy and local-assistant records plus
  the hidden data-only seam that keeps those generated Dart types identical
  across product surfaces. It exposes no product behavior. Every product has
  a product adapter module (`src/api/<product>.rs`), whose opaque product
  object adapts the owned core facade. Wellness's voice, lipsync, guide-link
  and crisis helpers live in the sibling `src/api/wellness_voice.rs`; only
  Wellness's product codegen uses that module. The product scripts generate
  only those surfaces into `lib/src/rust_<product>/`. Exact-shape facade
  records are flutter_rust_bridge mirrors of `dutiva-types`, so no
  field-by-field conversion glue lives for them. Product-owned records are
  product types in their own generated modules; only the genuinely shared
  records canonicalize to `lib/src/rust/api/core.dart` through
  `tool/frb_<product>_types.py`. Économie is a new product-only surface, so
  its generated bridge records stay product-local rather than joining the
  transitional monolithic migration codec. Library and Économie use
  `--type-64bit-int`: Library's product-owned file sizes and offsets are
  bounded far below the web integer range, and Économie's timestamps and
  minor units are exact `i64` values, so Dart sees plain `int` rather than
  `PlatformInt64`/`BigInt`.
- **`lib/src/rust/`** is generated by flutter_rust_bridge 2.13.0. Never
  edit it by hand. The crate, the Dart package and the codegen are
  pinned to the same version, because they must match.
- **`cargokit/`** builds the Rust crate during `flutter build`: Gradle on
  Android, CMake on Linux, a CocoaPods script phase on iOS. It is
  vendored from upstream cargokit, with one change of ours:
  `run_build_tool.cmd` exits with the build tool's code (upstream ended
  on an `If` and returned 0), so on Windows a failed Rust build fails
  the Android build instead of packaging the last library it had.
- **Use:** every app calls its own entry point once at start and then opens
  its product object: `RustLibLibrary`/`LibraryCore.openLibrary(...)`,
  `RustLibCareers`/`CareersCore.openCareers(...)`,
  `RustLibPress`/`PressCore.openPress(...)`,
  `RustLibSentinel`/`SentinelCore.openSentinel(...)`,
  `RustLibOps`/`OpsCore.openOps(...)`,
  `RustLibInvest`/`InvestCore.openInvest(...)`,
  `RustLibWellness`/`WellnessCore.openWellness(...)`,
  `RustLibHr`/`HrCore.openHr(...)`, and
  `RustLibEconomie`/`EconomieCore.open(...)`. Every call runs off the UI thread and
  returns a `Future`. The shared `lib/src/rust/` generated surface is type
  glue, not an application surface.

Regenerate after changing `rust/src/api`:

```bash
cd packages/dutiva_bridge && flutter_rust_bridge_codegen generate && cargo fmt --all && dart format lib
```

Run `cargo fmt` after the codegen: the generated `frb_generated.rs` is
not formatted. Run `dart format lib` too: the generator writes Dart at
width 80, and the repo's format check is at 100.

## Native: `bindings/uniffi`

- **`src/lib.rs`** is the adapter crate `dutiva-uniffi` (library name
  `dutiva_uniffi`), written with UniFFI 0.32.2 proc-macros. It builds a
  `cdylib` (Android, Wear OS, Android XR, the JVM check), a `staticlib`
  (Apple platforms link it into the app) and an `rlib` for the
  generator.
- **Every implemented product surface is on its owned product object.** The crate has
  one Cargo feature per product; a native client names only its product plus
  `preview` when it opens a seeded offline book. Product-owned foreign
  callbacks stay behind their product feature too: Wellness's speech-stream
  listener is not part of Invest Wear's generated surface. The committed
  Kotlin/Swift sources remain the explicit `all-products,preview` check
  surface, and the crate's default features match that check surface.
  Économie is deliberately absent until the approved native-companion
  precondition exists; do not add a speculative UniFFI object merely for
  adapter symmetry.
- **Library's facade records, Wellness's extracted exact-shape records, HR's
  extracted exact-shape records, Careers', Press', Sentinel's, Ops' and
  Invest's exact-shape facade records, the shared assistant-autonomy records and the
  local/own-assistant records, the shared memory input and Invest’s compiled Charter lines come from `core/dutiva-types`.** UniFFI's
  remote-record mirrors compile-check their shapes and pass the shared
  records straight through, so no shelf/own, Wellness exact-shape,
  exact-shape HR/Careers/Press/Sentinel/Ops/Invest, agent, memory-input,
  compiled-line or local-assistant field-by-field conversion glue remains in the adapter. `AssistantEvent`
  and `MiraEvent` are exceptions by design: each core enum is flattened
  into its FFI streaming record. The generated integer types are the facade's
  unsigned widths (`ULong`/`UInt64` for file sizes, offsets and stream
  times), matching the core rather than the old adapter's clamped signed
  copies.
- **`uniffi.toml`:** Kotlin package `ca.dutiva.core`; Swift module
  `DutivaCore` with the C module `DutivaCoreFFI`.
- **Generated sources are committed:** `kotlin/ca/dutiva/core/dutiva_uniffi.kt`,
  and `swift/DutivaCore.swift`, `DutivaCoreFFI.h`, `DutivaCoreFFI.modulemap`.
- **`bindgen/`** is a host-only crate (`dutiva-uniffi-bindgen`, binary
  `uniffi-bindgen`) that runs the generator. It never ships.
- **On Kotlin**, the bindings load the library through JNA 5.19 (the
  `@aar` artifact on Android). Objects hold native memory; call
  `close()` when done (the Wear view model does so in `onCleared`).

Regenerate after changing `bindings/uniffi/src`:

```bash
cargo build -p dutiva-uniffi
cargo run -p dutiva-uniffi-bindgen -- generate --library target/debug/libdutiva_uniffi.so --language kotlin --out-dir bindings/uniffi/kotlin
cargo run -p dutiva-uniffi-bindgen -- generate --library target/debug/libdutiva_uniffi.so --language swift --out-dir bindings/uniffi/swift
```

Invest Wear also commits its product-only Kotlin binding. Regenerate it after
the all-products binding, then rebuild the default library so host checks link
the all-products surface again:

```bash
cargo build -p dutiva-uniffi --no-default-features --features invest,preview
cargo run -p dutiva-uniffi-bindgen -- generate --library target/debug/libdutiva_uniffi.so --language kotlin --out-dir bindings/uniffi/kotlin-invest
cargo build -p dutiva-uniffi
```

The library path is the Linux one; on macOS it is `libdutiva_uniffi.dylib`.
Invest Wear's product-only Kotlin surface is generated separately after a
product-feature build:

```bash
cargo build -p dutiva-uniffi --no-default-features --features invest,preview
cargo run -p dutiva-uniffi-bindgen -- generate --library target/debug/libdutiva_uniffi.so --language kotlin --out-dir bindings/uniffi/kotlin-invest
```

That product build overwrites the same host library path, so rebuild the
default features before regenerating or running the all-products check
surface.

## How each binding is checked

| Binding | Check | Where |
|---|---|---|
| Dart | 35 app tests over a fake `CorePort`; the app on Android and Linux over the real core | `apps/invest/test`, [Invest app](Invest-App.md); 16 more in `apps/wellness/test`, [Wellness app](Wellness-App.md) |
| Kotlin | 33 JUnit 5 tests on the JVM against the real core, the preview book and the Wellness preview vault (its check-in, field guide, Mira's lips, the crisis rule, the speaking plan, exact speech and the exact lip line, the assistant's later, fewer-like-this, unmute, weekly-day and HR-ceiling calls, and the refusals of Mira, practices and the community included) | `apps/invest-wear/core-check` |
| Swift | 33 Swift Testing tests on Linux against the real core (the crisis rule, the speaking plan, exact speech, an exact lip line of one and two sentences, and the assistant's later, fewer-like-this, unmute, weekly-day and HR-ceiling calls included) | `bindings/uniffi/swift-check` (which also runs the 6 design token tests, [Design system](Design-System.md)) |

The Kotlin and Swift checks cover the same ground: every local rule on
the preview book, typed errors, French amounts and exact decimals, an
encrypted file on disk that needs its key, one core shared across many
threads or tasks, and the version. See [Testing](Testing.md) for how to
run them.

**Mira's streamed reply** crosses each binding its own way, with the
same events: the Flutter bridge returns a `Stream<MiraEvent>` (a
`StreamSink` in Rust; cancelling the stream stops reading), and UniFFI
takes a `MiraListener` the client implements (`on_event` returns false
to stop). `MiraEvent` is one record with a plain `kind` enum, so no
language needs a sealed-class generator; its `safety` flag is the
server's mark of a safety reply, which the client passes to the call's
`reply_delta`.

**The crisis rule** crosses both bindings as free functions and plain
data (feature `safety`, ADR-0047): `crisis_signal(text)` →
`CrisisSignal` (`self_harm`, `others`), `crisis_window()` (the thread
window, held in the data — 4 today), `thread_crisis(recent)` and
`think_source(signal, device_ok, online)` → `ThinkSource` (`crisis`,
`device`, `server`, `offline`), the seam a later device model enters
through. Neither adapter holds a pattern; the rule is the core's
alone, and `tool/gen_crisis.dart --check` keeps the server's export in
step.

**Mira's lips** cross both bindings as `LipsyncLine`, an object whose
calls are all synchronous (`#[frb(sync)]` in the bridge), so a frame
callback can read `frame(wall)` without awaiting. `LipsyncFrame` is a
flat record of numbers and flags.

**Exact speech** crosses both bindings as a pull, the same in each,
since the bridge's stream sinks have no UniFFI twin: `SpeechStream`,
an object (`push_bytes`, `push_line`, `push_wav`, `finish`,
`next_part`, `is_over`), yields `SpeechPart` records (`index`,
`voice`, `track` as JSON, `pcm` bytes, `sample_rate`, and `skew`, the
decoder's padding the core measured). The method is `finish`, not
`close`: Kotlin's objects are `AutoCloseable`, and `close` frees them.
In the Flutter bridge `next_part` is the one call of `SpeechStream`
that is not sync (it returns a `Future`): measuring a part's skew and
copying up to a minute of PCM stay off the UI isolate. The generated
own-model stream calls (including `synthesizeWithPermitStream` and the
browser-own assistant sends) carry browser stream cancellation to the worker
transport as generated per-call tokens, so one cancelled stream does not abort
another concurrent stream; native stream closure reaches Rust directly, and
UniFFI's listener returning false stops the read. UniFFI calls
are all blocking, so a Kotlin or Swift client calls `next_part` off its
main thread; the surface is the same. A part's `track` and `index` go
back to `LipsyncLine.add_part(track, at, index)` on an exact line
(`LipsyncLine.exact`, `set_complete`, `frame_heard`). The speaking
plan crosses as records and a plain enum: `SpeakFacts`, `SpeakPlan`,
`SpeakSource` (`Recorded`, `Local`, `Server`, `Platform`, `Captions`),
with `voice_speak_plan`, `voice_line_source`, `voices_match`,
`voice_recipe_problems`, `voice_pack_voice` and `lipsync_line_key`.
`SpeakFacts` carries the call's `lang` and the device's measured
`LocalFacts` — free memory, 64-bit ABI, power saver, thermal state,
warm-up speed, and `cpu_dotprod_fp16` (the CPU the engine's kernels are
compiled for) — the core calls `local_voice_ok` itself (a caller's
`true` cannot pass the check), and `local` is English-only
(`june-pocket@1`).

The device engine crosses as `LocalVoice` — an opaque object
(`load` → `warmup` / `speak`) plus `LocalVoiceAssets` (paths and the
voice id; the recipe's hashes are compiled into `dutiva-speech`'s
`approved.rs`, so the app cannot supply the list it is checked
against). `LocalVoice` exists in every generated binding whether or
not `local-voice` was on: built without it, `load` fails the typed
`LocalVoice { code: "missing_asset" }` error, so a watch build
compiles and refuses honestly. Two more methods sit beside `speak`:
`fits(sentence)` — whether the line would run, asked before the model
(the app's route demotion), and `dispose` — the deterministic release
callers must make; the RustOpaque/GC path is only the backstop.

`LocalVoice` also carries `tune` (the founder's ending knobs) and
`cancel`. `tune` applies only in builds with the `voice-tuning` Cargo
feature — Wellness debug passes `--features local-voice,voice-tuning`
via `dutivaBridgeCargoFlags.debug`; every other build answers `Ok` and
changes nothing, so the tuning surface never ships in a release. Its
values are validated (`Ending::checked`: no NaN, no negative span,
bounded ranges) and a bad value returns `bad_tune` rather than
panicking in the sample math. `cancel` ends the running chunk and every
sentence still queued on the lock — the engine compares each `speak`'s
issue epoch against the cancellation `Generation`.

A community room crosses as `CommunitySpace`, not `Space`, so it never
collides with the design system's spacing scale in the Flutter apps.

The generated Swift module map imports Darwin, so the Linux check ships
its own (`swift-check/Sources/DutivaCoreFFI/include/module.modulemap`)
and `swift-check/run.sh` copies the generated sources in, with the
generated design tokens as two more modules (`DutivaDesign`,
`WellnessDesign`).

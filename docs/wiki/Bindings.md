# Bindings

Back to [Home](Home.md). Two adapters expose the same core: one for the
Flutter apps, one for native Swift and Kotlin clients. Neither holds a
rule; each converts types and errors. Most of the surface still calls the
monolithic `dutiva_core::Core`. In Flutter, Library, Careers, Press, Sentinel and Ops use
product objects over the owned `dutiva_core::LibraryCore`,
`dutiva_core::CareersCore`, `dutiva_core::PressCore` and
`dutiva_core::SentinelCore` and `dutiva_core::OpsCore` facades (ADR-0031).
In UniFFI, Library, Careers, Press, Sentinel and Ops have product objects. Careers'
stateless résumé helpers remain free functions.

## The parity rule

A change to the core's public API lands in **both** adapters in the same
commit, with both sets of generated code regenerated
([`AGENTS.md`](../../AGENTS.md), Two binding surfaces).
`tool/check_docs.dart` fails if a public `Core` method is missing from
either adapter ([Testing](Testing.md)).

| Core (`api.rs`) | Flutter (`DutivaCore` in Dart) | UniFFI (`DutivaCore` in Kotlin / Swift) |
|---|---|---|
| `open_supabase` | `DutivaCore.open(dbPath:, key:, supabaseUrl:, anonKey:)` | `DutivaCore.open(dbPath, key, supabaseUrl, anonKey)`; the key is `ByteArray` in Kotlin, `Data` in Swift |
| `open_preview` | `DutivaCore.preview()` | `DutivaCore.preview()` |
| `open_wellness` | `DutivaCore.openWellness(dbPath:, key:, supabaseUrl:, anonKey:)` | `DutivaCore.openWellness(dbPath, key, supabaseUrl, anonKey)` |
| `open_wellness_preview` | `DutivaCore.wellnessPreview()` | `DutivaCore.wellnessPreview()` |
| `request_code` | `requestCode(email:)` | `requestCode(email)` |
| `verify_code` | `verifyCode(email:, code:)` | `verifyCode(email, code)` |
| `signed_in_email` | `signedInEmail()` | `signedInEmail()` |
| `sign_out` | `signOut()` | `signOut()` |
| `accounts` | `accounts()` | `accounts()` |
| `entries` | `entries(accountId:)` | `entries(accountId)` |
| `record_cash` | `recordCash(accountId:, kind:, amount:, note:)` | `recordCash(accountId, kind, amount, note)` |
| `cash_totals` | `cashTotals()` | `cashTotals()` |
| `cancel_pending` | `cancelPending(opId:)` | `cancelPending(opId)` |
| `dismiss_rejected` | `dismissRejected(opId:)` | `dismissRejected(opId)` |
| `last_sync_at` | `lastSyncAt()` | `lastSyncAt()` |
| `sync` | `sync_()` (`sync` is reserved in Dart) | `sync()` |
| `memories`, `memory` | `memories()`, `memory(id:)` | `memories()`, `memory(id)` |
| `remember` | `remember(new: NewMemory(...))` | `remember(NewMemory(...))` |
| `edit_memory` | `editMemory(id:, text:, kind:)` | `editMemory(id, text, kind)` |
| `confirm_memory`, `decline_memory` | `confirmMemory(id:)`, `declineMemory(id:)` | `confirmMemory(id)`, `declineMemory(id)` |
| `set_memory_consent`, `revoke_all_memory_consent` | `setMemoryConsent(id:, allow:)`, `revokeAllMemoryConsent()` | `setMemoryConsent(id, allow)`, `revokeAllMemoryConsent()` |
| `set_memory_device_only` | `setMemoryDeviceOnly(id:, deviceOnly:)` | `setMemoryDeviceOnly(id, deviceOnly)` |
| `forget_memory` | `forgetMemory(id:)` | `forgetMemory(id)` |
| `memories_due_for_review`, `answer_memory_review` | `memoriesDueForReview()`, `answerMemoryReview(id:, stillTrue:)` | `memoriesDueForReview()`, `answerMemoryReview(id, stillTrue)` |
| `assistant_context` | `assistantContext(limit:)` | `assistantContext(limit)` |
| `dutiva_core::version` | `coreVersion()` (synchronous) | `coreVersion()` |

Both adapters take the key as bytes and refuse anything but 32 of them
with `StoreLocked`.

## Shared types

Both adapters define the same plain data:

- **`Account`**, **`CashTotal`**, **`Entry`**, **`SyncResult`**: the
  core's views with the same fields ([Core](Core.md#ledger-views)).
  Amounts stay strings.
- **`Memory`** and **`NewMemory`**: the core's `MemoryView` and
  `NewMemory` ([Core](Core.md#memory)).
- **`CashMove`**: `Deposit`, `Withdrawal` (the core's `CashKind`).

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
  `staticlib`). `src/api/core.rs` is the monolithic compatibility surface;
  `DutivaCore` is an opaque handle (`#[frb(opaque)]`). Library, Careers,
  Press, Sentinel, Ops, Invest and Wellness also have product adapter
  modules (`src/api/<product>.rs`), whose opaque product objects adapt the
  owned core facades. Wellness's voice, lipsync, guide-link and crisis
  helpers live in the sibling `src/api/wellness_voice.rs`; only Wellness's
  product codegen uses that module now. The product scripts generate only
  those surfaces into `lib/src/rust_<product>/`. Library's
  shelf/own records are flutter_rust_bridge mirrors of the facade's own
  Rust records, so no field-by-field conversion glue lives in that adapter.
  Shared assistant-autonomy, local-assistant, bridge and still-overlapping
  product types keep the monolithic Dart type identity through
  `tool/frb_<product>_types.py`; a hidden data-only codec seam keeps those
  records in the monolithic generated types without exposing product
  behavior. Those product surfaces also keep the monolith's
  `PlatformInt64` shape. Shelf and already-extracted product types are
  product types in their own generated modules. Library alone uses
  `--type-64bit-int`: its product-owned file sizes and offsets are bounded
  far below the web integer range, so Dart sees plain `int` rather than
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
- **Use:** the monolithic compatibility app calls `RustLib.init()` once at
  start, then `DutivaCore.open(...)` or `DutivaCore.preview()`. Product apps
  use their own entry points: `RustLibLibrary`/`LibraryCore.openLibrary(...)`,
  `RustLibCareers`/`CareersCore.openCareers(...)`,
  `RustLibPress`/`PressCore.openPress(...)`,
  `RustLibSentinel`/`SentinelCore.openSentinel(...)`,
  `RustLibOps`/`OpsCore.openOps(...)`,
  `RustLibInvest`/`InvestCore.openInvest(...)`, and
  `RustLibWellness`/`WellnessCore.openWellness(...)`. Every call runs off
  the UI thread and returns a `Future`.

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
- **It is still the monolithic native slice** for HR and the shared
  account/sync/assistant base while ADR-0031 moves product by product.
  Library's, Careers', Press', Sentinel's, Ops', Invest's and Wellness's
  product surfaces are only on their owned product objects. The crate itself
  still depends on `all-products` and `preview`.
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

The library path is the Linux one; on macOS it is `libdutiva_uniffi.dylib`.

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
data (feature `safety`, ADR-0005): `crisis_signal(text)` →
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
copying up to a minute of PCM stay off the UI isolate. UniFFI calls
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

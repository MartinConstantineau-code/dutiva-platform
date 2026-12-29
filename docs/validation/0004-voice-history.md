# Historical decision and validation record: ADR-0004

Preserved from [the round 3 baseline](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/4e1712f3100c9c5b3196462fc0167bf7f845920d/docs/adr/0004-voice-sources.md). [ADR-0004](../archive/adr/0004-voice-sources.md) distinguishes the proposed architecture from individually approved amendments. This record retains the exact original decision history, research, build details and gates, with relative ADR links adjusted for this directory.

# ADR-0004: Where Mira's voice comes from: one contract for every source

**Status:** Proposed (implemented in `hear-june`); the listening test ran 2026-11-21 and chose Pocket TTS ([below](#amendment-2026-11-21-the-listening-test-and-june-on-every-phone))
**Date:** 2026-11-12
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva app that speaks; first Dutiva Wellness
(Mira's face and voice, releases C1 and C2).
**Amends:** [ADR-0003](../archive/adr/0003-voice-processing.md), decision 2 (the
speaking order) and its rule "No audio is written to disk"
([its amendment](../archive/adr/0003-voice-processing.md#amendment-2026-11-12-voice-packs-on-the-device)).
**Plan:** [Mira's face, and a video call](../plans/mira-avatar.md),
[Ready for June on the device](../plans/mira-avatar.md#ready-for-june-on-the-device).

It sets what C2 builds, so that a June running on the member's own
device later plugs in without a rewrite. The core's half is built
(2026-11-12, both bindings; [Mira's voice](../wiki/Voice.md)): the
sources, the plan and the safety rule, voices as data, speech parts,
the WAV reader and the pull stream with its wire format and fixtures,
the exact line, and pronunciation as data. The app's half is built
too (2026-11-12): Wellness asks `speak_plan` and `line_source`, the PCM
player in `dutiva_voice` reports the heard time, the recorded pack has
its place and index in the app (no line recorded yet), and the pace is
learned from the platform voice alone (action item 2). The server's
speak action and the recordings are not built. Amended 2026-11-13 (the
C2 review): a safety reply is known by the server's mark, carried
through the core onto each sentence ([below](#amendment-2026-11-13-the-servers-safety-mark));
the pack's voice is reported only with an approved recipe for it; and
`speak_route` is gone.

## Current reading

This ADR remains Proposed except for individually approved amendments. Preserve one voice per call, safe recorded/platform/caption sources for crisis replies and model integrity. Android store-delivered assets remain per app; downloaded public speech models follow [ADR-0030](../archive/adr/0030-shared-model-store.md). The browser voice amendment supersedes the earlier browser exclusion. [ADR-0014](../archive/adr/0014-wellness-own-voice.md) governs member-owned speech. Server safety marks must not remove the local crisis path; release evidence and licensing gates remain open where recorded.

The dated text below preserves the original rationale and decision history; explicitly superseded statements are not independent requirements.

## Context

ADR-0003 set the speaking order: a voice on the device, else Dutiva's
own service, else no speaking. The avatar plan adds June, a cloned voice
served by `portal-voice` from a host in Canada, and a pack of recorded
lines, and proposed: recorded line, June, device voice, captions. The
founder has since asked that the architecture be ready for June to run
on the member's own device one day.

What the code has today (C1, not yet committed):

- **The route is two booleans.** `voice::speak_route(device_voice,
  server)` returns `"device"`, `"server"` or nothing. It says where the
  sound comes from, not which voice. "Device" means the platform's
  speech; a June running on the device would also be "device".
- **The lips are already source-agnostic.** `lipsync.rs` reads a speech
  track (version 1: words, phones, level, accents, onset; `est` marks an
  estimate), builds the mouth curves, and runs a multi-part `Line`
  (`Line::new`, `add_part`, `set_complete`) from any clock. The parser
  ignores unknown keys and refuses a `v` other than 1. Only
  `DeviceClock` and `LipsyncLine` (`device()` for the platform voice,
  `silent()` for captions) are tied to the estimated paths.
- **The server path is one blob.** `Core::synthesize` posts to
  `portal-voice?action=speak` and returns the body as it comes (at most
  20 MB): no parts, no track. Nothing plays it yet.
- **The core's features.** `voice` is a default feature and pulls in
  `mira` and `lipsync`, and the UniFFI adapter, which serves Wear OS, enables
  it. An `ai = ["memory"]` feature ("on-device inference") exists and is
  unused.
- **Models (researched 2026-11-12).** Chatterbox, June's planned model,
  is retired: its README says it is no longer maintained (August 2026).
  On a CPU it is far too slow to speak live; live, it needs a GPU.
  Small models now clone a voice
  from a clip on a CPU: Kyutai Pocket TTS (about 100M parameters,
  English and French among others), NeuTTS Nano and Air. Their phone
  speeds are few and mostly self-reported. Models that clone from a clip
  give no phone timings; models that predict durations (Kokoro, Matcha,
  VITS) do, but have fixed voices.
- **The listening test is underway** (2026-11-12, outside the repo):
  Chatterbox clips are made (40, English and French; about 14 times
  slower than real time on a 12-core desktop CPU with no GPU, so on a
  CPU it could pre-render the pack but not speak live; every clip
  carries Resemble's Perth watermark; the French used the English
  reference clip); Pocket TTS clips are made (40, English and French;
  about 2.4 times faster than real time on the same CPU); NeuTTS waits on the founder accepting Neuphonic's terms for its
  gated weights. Speed has been measured only on that desktop, under
  WSL. No model is chosen, and nobody has listened blind yet.
- **June's clip** (Kyutai's voice donations, `3973_enhanced.wav`) is
  CC0: commercial use and cloning allowed, no attribution. It is also
  subject to Kyutai's Acceptable Use Policy, which could not be found
  published (2026-11-12), so its exact terms are unknown, and to the
  donor's right to withdraw. Kyutai's Privacy Policy treats every user
  of the dataset as an independent controller of the donor's voice
  data, so shipping the clip or an embedding of it would make Dutiva
  one under the GDPR (CC0 waives copyright, not data-protection rights).
  This is a reading of the documents, not legal advice.

Forces:

- **Privacy.** A voice on the device sends nothing. The server receives
  Mira's reply text, not the member's audio, but it is still a
  processor.
- **Sound.** Members should hear one Mira. Two engines, or a recording
  and a live voice, may not sound like the same person.
- **Portability (AGENTS.md rule 2).** No model runtime, platform SDK,
  crypto or download code in `dutiva-core`; heavy things behind a
  feature that watches leave out.
- **Two binding surfaces.** Every new type lands in the Flutter bridge
  and UniFFI together.

## Decision

1. **Who speaks is separate from where it runs.** A voice is data: an
   id and version (`june@1`) defined by a recipe (the clip's SHA-256,
   the model and its version, the settings, the seed, and the listening
   result that approved it). The server, the recorded pack and any later
   device engine each say which voice they speak. A core rule,
   `voices_match`, compares them.
2. **The speaking order** (replacing ADR-0003 decision 2), by stable
   names, the same in both bindings, as a `SpeakSource`:
   1. **`recorded`**: the line is in the app's pack, in the call's voice;
   2. **`local`**: the call's voice, running on this device, when the
      core says this device may (chosen 2026-11-13 — the first
      amendment names Pocket TTS; `june-pocket@1` is English-only, so
      French calls plan as if the engine were absent);
   3. **`server`**: the call's voice from the product's own
      `portal-voice`;
   4. **`platform`**: the platform's own voice that needs no network
      (today's `"device"`);
   5. **`captions`**: always; it is the floor.

   The principle: **the same voice, on the device before the server.**
   The platform voice comes after June because it is a different voice.
3. **One voice per call.** The voice chosen when the call starts is the
   voice for the call. A line that fails finishes in captions; Mira
   does not change voice mid-call. The engine may change (device to
   server) only between lines, and only between builds that passed a
   same-speaker listening test together. The one exception is a safety
   reply (decision 4): it plays from the recording, or the platform
   voice reads it, whatever the call's voice.
4. **Safety replies are never spoken by a generated voice.** They play
   from the recorded pack on every route; neither the server nor a
   device engine (June or any cloned voice) ever synthesizes them. With
   no recording in the call's language, the platform voice reads the
   fixed text; never June or another cloned voice.
5. **One contract for exact sources.** Every source but the platform
   voice and captions hands over speech parts: one per sentence, each a version 1
   track plus PCM, its sample rate, and the voice (`SpeechPart { index,
   voice, track, pcm, sample_rate }`). New track keys are optional and
   ignored by older readers: `voice`, and a timing kind (`timing:
   "model"` or `"listened"`) beside the existing `est`. A breaking change
   is version 2. Parts cross both bindings as a pull (`next_part()`),
   since the Flutter bridge's stream sinks have no UniFFI twin. One exact
   line (`LipsyncLine::exact`, with `add_part` and `set_complete`) and
   one PCM player in `dutiva_voice` that reports the heard time serve
   every exact source; neither is named for the server. The platform
   voice keeps the estimated path.
6. **The rules live in the core; engines do not.** `speak_plan`,
   `line_source`, `voices_match`, the WAV reader, the track and the
   curves, and later the device check and the voice manifest's verdicts,
   are pure core rules under `voice`. A model runtime, signature and
   hash checks, downloads and calibration go in a separate crate,
   `core/dutiva-speech`, feature `local-voice`, which depends on
   `dutiva-core` and never the reverse; hardware accelerators stay in
   platform plugins. The `ai` feature is not used for this. Wear OS never
   builds it.
7. **Pronunciation is core data.** The lexicon, respellings and `say_as`
   are bilingual data owned by the core and exported to the server by a
   generator with `--check`. No espeak-ng (GPLv3) in the product, on the
   server or on a device.
8. **ADR-0003's "No audio is written to disk", amended.** It covers the
   member's audio and every synthesized line: neither is ever written to
   disk, logs, crash reports or analytics, and synthesized lines are not
   cached. The product's own voice assets are not member audio: the
   bundled recorded pack, and a downloaded voice (clip or conditioning)
   or model, may be stored in the app's private data.

Decisions 3, 4, 7 and 8 are the defaults put to the founder on
2026-11-12, with no objection; the ADR as a whole is still proposed.

## Amendment (2026-11-13): the server's safety mark

Decision 4 needs to know which reply is a safety reply. C2 first
recognized one by matching the caption against the pack's safety keys
in the app; a safety reply with no recording in the call's language,
worded otherwise, or split into sentences, was then an ordinary line
and could reach June on the server. The contract is now:

- **The server marks it.** `mira-chat`'s `delta` and `replace` events
  carry an optional `"safety": true`; absent means not marked, and
  nothing else changes. The core's parser reads it (`MiraEvent`'s
  `safety`, both bindings).
- **The core carries it.** The call (`reply_delta(turn, text, safety)`)
  keeps the mark for the rest of the reply, and every sentence said
  from it on is a `speak` action with `safety: true`.
- **The core decides.** The app asks `line_source` with that flag for
  each sentence: the recording if the sentence is in an approved pack,
  else the platform voice, else captions; never `server` or `local`.
  The app builds no plan of its own.
- **Server work, required before June.** When this amendment was
  written, `mira-chat` sent no such mark. It has since been built
  (Wellness repo, `04c36a5`, 2026-11-13). The mark is on every `delta`
  of a crisis turn, on the appended crisis route, and on a safety
  `replace` ([Mira's voice](../wiki/Voice.md#safety-replies-the-servers-mark)).
  It must be deployed before, or with, any release that speaks in
  June's voice, on the device or from `portal-voice`.

Also from that review: the recorded pack's voice is reported only when
the core's recipe check passes (`pack_voice`: an approved recipe for
that voice), so a pack with no recipe plays nothing; and a part's
caption indices are its own sentence's, placed on the line by the
sentence starts `next_sentence` gives.

## Amendment (2026-11-13): the engines, after the listening test

The founder's choice, after the blind listening kit (Chatterbox, Pocket
TTS, NeuTTS):

1. **On the device, first: Pocket TTS (Kyutai).** The `local` source
   stops being only reserved: it is the first engine to build, in
   `core/dutiva-speech` behind the `local-voice` feature, natively on
   Android and iOS. On this test machine's CPU it ran about 2.4 times
   faster than real time on one compute thread, in about 1.1 GB.
   **Runtime chosen 2026-11-13:** Gradium's `xn-ptts`, pinned to the
   exact revision Kyutai's own pocket-tts 4.0.1 Rust CLI uses, `xn
   0.2.11` — MIT or Apache-2.0. Its `hub` downloader stays off: the app
   never downloads at runtime. **Weights ship unencrypted in app-private
   storage**, installed per app and checked by SHA-256 against the
   recipe the engine compiles in (`approved.rs`): an altered file — or
   an altered manifest beside it — fails before the model loads. The
   community runtimes (Candle, ONNX Runtime, LiteRT) stay unchosen for
   the same reasons, now behind the pinned one. Pocket's weights are
   CC BY 4.0: the credit line is in `docs/NOTICES.md`.
2. **On a server, when one exists: Chatterbox.** It stays the `server`
   source's engine. Live, it needs a GPU; it is unmaintained (archived,
   MIT) and watermarks its output (Perth).
3. **Two engines are two voices until a listening test says otherwise.**
   Pocket's June and Chatterbox's June get separate voice ids (each its
   own recipe). Decision 3 holds: a call keeps one voice; device and
   server may serve the same call only after a same-speaker listening
   test passes for the pair.
4. **No clipped endings.** Pocket stops a few 80 ms frames after it
   predicts the end of speech (3 in the kit); two French clips stopped
   mid-sound. The engine asks for more frames after the end, cuts at
   the last real sound, then a short fade and silence; the player
   already plays a line's tail in full before the mic opens. The frame
   count and cut are set by listening
   (`Downloads/june-french-and-endings`, 2026-11-13).
5. **English ships first; French later, on the same foundation.**
   Copying June's English sample gives French with an English accent,
   in every engine tested, and French must sound native. So June ships
   in English only. French keeps the platform voice and captions until a
   native French voice is chosen from the open sets (the founder's
   direction, 2026-11-13: an open voice, not a recording). Nothing in
   the foundation is English-only: voices, packs, facts and plans are
   per language (`SpeakFacts` per language; a pack's lines carry their
   language), the device engine takes a voice per language, and French
   needs only its voice, its approved recipe, French phones for the
   lips and its pronunciation entries.

## Amendment (2026-11-14): the CPU pins belong to `local-voice` builds only

The second review found the ARMv8.2 pins had leaked into every Android
build: a `.cargo/config.toml` target section (which cargo-ndk reads —
it deliberately sets no `CARGO_ENCODED_RUSTFLAGS`) and an unconditional
block in cargokit's `android_environment.dart` together compiled the
whole core for ARMv8.2 in the Wear and Invest builds too. Cortex-A53
watches (Snapdragon Wear 4100, W5) — and budget A53-only phones — lack
dotprod and fp16; on them the app would die with an illegal-instruction
error. Cortex-A53 first shipped in 2012 and is still sold; "every phone
since ~2019" is not a guarantee.

Now: no Android target section exists anywhere in `.cargo/config.toml`.
cargokit emits `-C target-feature=+dotprod,+fp16` (arm64) and
`-C target-cpu=x86-64-v2` (x86_64) only when the build carries
`--features local-voice` — Wellness debug today, through the
`dutivaBridgeCargoFlags.debug` Gradle property. `build_tool`'s unit test
(`android_environment_test.dart`) and `bin/print_android_env.dart`
prove the release builds of Wear and Invest get no `target-feature` or
`target-cpu`. 16 KB page alignment and `--hash-style=both` stay on
every 64-bit Android target; `strip=symbols` is release-only, since
debug builds need names in native crash backtraces.

**Open shipping decision (must close before June reaches release):**
`+dotprod,+fp16` is not in ARMv8.0's baseline, so a *release* build
compiled that way cannot run on every arm64 phone. Before June ships,
pick one: **(a)** dispatch at run time — detect the features and load
matching kernels, the way `xn` already does per-compile; **(b)** set a
minimum CPU, refuse `local` below it through the device facts
(`local_voice_ok`), and ship the core at the plain baseline — accepting
slower kernels for the model; or **(c)** another documented strategy
that keeps every shipped binary compatible with the CPUs it claims to
support.

**Evidence for the open decision** (2026-11-14, `voice-hardening`;
kernel code quoted at `xn-ptts` `7efa269`, `xn = 0.2.11`,
`xn-gemm-* = 0.20.2`):

- *What already dispatches at run time.* The f16 GEMM picks its
  kernel per call — `xn-gemm-f16/src/gemm.rs`:
  `if gemm_common::feature_detected!("fp16") { neonfp16::gemm_basic }
  else { neon::gemm_basic }` — where `feature_detected!` is
  `std::arch::is_aarch64_feature_detected!` and each microkernel
  carries `#[target_feature(enable = "neon,fp16")]`. The SME2 path is
  detected the same way (`xn/src/quantized/kai.rs`: `getauxval` with
  `AT_HWCAP2`/`HWCAP2_SME2` on Linux and Android, `sysctlbyname` on
  Apple). A plain-baseline build loses none of this.
- *What is compile-time only.* `xn::quantized`'s dot product kernels
  select by `cfg`, with no run-time branch — `xn/src/quantized/neon.rs`:
  `#[cfg(all(target_arch = "aarch64", target_feature = "dotprod"))]`
  on `vdotq_s32` (inline `sdot`; the stable intrinsic is still
  nightly-only), the same on `sdot` in `repack.rs`, and
  `xn::with_dotprod()` answers `cfg!(target_feature = "dotprod")`.
  `half`'s fp16 conversions gate the same way. With the pins on,
  those functions emit the instructions unconditionally; on a CPU
  without them the first quantized matmul faults.
- *Where the pinned instructions land.* The Wellness debug
  `libdutiva_bridge.so` (arm64, `local-voice`, cargokit's
  `+dotprod,+fp16`), `llvm-objdump -d`: **85** `sdot`/`udot` and
  **21** FP16 instructions. Every one sits in an `xn`
  (`quantized::k_quants`, `repack`, `neon`), `xn_gemm_common`
  (`vfmaq_laneq_f16`), `half`, or `ptts` symbol — **none** in
  `dutiva_core`, `dutiva_speech`, `std`, or any other crate. The
  engine's dependency cone is already a clean cut: a baseline core
  plus a separately pinned engine library is mechanically possible.
- *The guard, whatever is chosen.* `LocalFacts.cpuDotprodFp16` now
  reports whether the build's pinned features exist on the device —
  arm64 reads `asimddp`+`asimdhp` on every core's line in
  `/proc/cpuinfo` (the same kernel table `getauxval(AT_HWCAP)`
  reports; `android.system.Os` exposes no `getauxval`), x86_64 checks
  the v2 flag set — and `local_voice_ok` refuses `local` without
  them. Under (a) the build may drop the pins and the fact reports
  true everywhere the model runs; under (b) or (c) it is the line
  that keeps an old CPU from ever loading the engine.

**Recommendation, not a decision:** (c) — split the engine into its
own pinned artifact (or a minimum-CPU release flavour for the feature
that needs it) — keeps June's speed where the hardware allows it and
never raises the baseline for the rest of the app; (b) alone makes
every member's model slower to keep one binary. The disassembly shows
(c) costs a build change, not an `xn` fork; deciding it is the
founder's.

## Amendment (2026-11-14): how June's files reach a phone

**Status of this amendment:** accepted 2026-11-21 (the founder: "Yes,
build it"), built the same day on Android with the differences listed
[at the end](#amendment-2026-11-21-june-ships-on-android). Debug builds
still take the files by USB.

It narrows the first engines amendment's "the app never downloads at
runtime", and reverses the order in the plan's
[Model delivery](../plans/mira-avatar.md#model-delivery-later) (its own
host first, the stores later).

1. **The engine never downloads.** `xn`'s `hub` downloader stays off,
   and neither `dutiva-core` nor `dutiva-speech` holds any download code.
   The engine reads a folder it is given, as it does today.
2. **The files come only from the store that installed the app.**
   - On Android, they arrive as an on-demand pack through Google Play's
     own delivery (Play Asset Delivery, or its AI packs; which one is
     settled when it's built).
   - On iOS, Apple's equivalent applies later (iOS is not started).
   - They never come from Hugging Face, another third-party host, or an
     address the server sends.
   - The store's library sits in a platform plugin (AGENTS.md rule 2),
     which hands the engine the folder.
3. **The check is unchanged.** Every delivered file is checked by
   SHA-256 against the recipe the engine compiles in (`approved.rs`),
   before the model loads. A pack that fails is never used: the plan
   never picks `local` for it, and the app may remove it and ask the
   store again.
4. **Not inside the app.** June's files are not in the app's own
   download, so members who never turn her on don't carry them. The
   recorded pack stays bundled: it is small, and it gives the first call
   a voice before any download.
5. **Model and voice are separate packs,** as the plan already says. A
   French voice, or a retake of June, then doesn't download the model
   again.
6. **The member chooses; off by default.**
   - Mira's voice is offered only on a device that qualifies
     (`local_voice_ok`, with the facts as measured). It is offered in
     Settings, and once at the first call.
   - The offer shows the download size, uses Wi-Fi only by default, and
     comes with Remove, which deletes the packs.
   - The choices are:
     - Mira's voice on this device;
     - the phone's own voice;
     - captions only;
     - later, once one exists, Mira's voice from Dutiva's server,
       labelled as sending her reply text to the server.
   - The words are bilingual `Msg`s. Pocket's credit is on the Licences
     screen.
   - The choice stays on the device. Nothing about it is sent to
     Dutiva's servers.
   - This closes open question 5's first half, once accepted.
7. **Where no store delivers, June isn't offered in a release.** That
   means the Linux desktop and installs from outside Play.
   - Debug builds keep the USB copy for development.
   - Dutiva's own HTTPS download is left for later, under its own
     amendment: a signed manifest, a resumable download, the hash
     check, and an atomic swap into a versioned folder. The request
     would carry no member identity.
8. **Per product (ADR-0002).** The packs belong to the Wellness app.
   No other Dutiva app shares, reads or links them. Uninstalling
   Wellness removes them.

Still to settle when this is built:
- the measured size of each pack, against Play's limits for on-demand
  packs and the download ceiling (open question 5);
- whether a member on mobile data can choose to download anyway.

## Amendment (2026-11-14, second review): the engine's own gate, and one voice per call stands

The review found a sentence could pass the app's char gate and still
fail `model` mid-call: `session_default` primed the KV budget for
`MAX_FIT_TOKENS` (200 text tokens), so a ~170-token line under
`MAX_SPEAK_CHARS` (2,000 chars) ran out of room once its frames were
counted. Two pieces close it:

- **A larger primed budget.** The session is built with
  `session(opts, seq_budget)` sized for 1,000 text tokens —
  `PROMPT_SEQ_HEADROOM + 1,000 + frame_budget(1,000, 12.5)` = **5,704
  slots**, ~270 MB of KV at ~48 KB a slot on the 31M checkpoint
  (measured `prompt_len` 126 → room 5,578, `max_tokens_for` 1,074).
  The device-facts policy already requires 2 GB free before the engine
  loads; 1,000 tokens covers the whole char gate at the tokenizer's
  densest real input (~2 chars a token — repeated short words run 5).
- **`fits`: the engine's own pre-check.** `LocalVoice.fits(sentence)`
  (both bindings) answers whether `speak` would accept the line —
  `refuse`'s gates plus `prompt_len + tokens + frame_budget ≤
  seq_budget` on the same prepared text `speak` tokenizes
  (`prompt_len` is recovered exactly at load: `stream_tokens` reports
  it through `SeqBudgetExceeded.needed` before any generation). Asked
  before the model runs, it keeps a too-long line from ever becoming a
  mid-call `model` failure.

**Decision 3 stands, unchanged** (the founder, 2026-11-14): one voice
per call — a call in June's voice never switches to the platform voice,
not even for a sentence `fits` refuses. A refused line ends in
captions, like any line June can't say; the member reads it instead of
hearing a second voice. (The review's draft had demoted the refused
line to the platform voice; the founder ruled that out before it
shipped. Measured over the listening set and a sample of real
replies — every English reply at ~0.3 tokens a character — `fits`
refuses essentially never; the larger budget is the real fix.)

## Options considered

### Option A: Server first, hard-coded (the plan as first written)

`speak_route` keeps its shape with a third value; June is the server.

- **Pros:** least work for C2.
- **Cons:** "device" keeps meaning two things; a June on the device
  needs another reversal of the order; the server's WAV blob becomes the
  contract, so a device engine must imitate a server; the pack cannot be
  checked against the live voice.

### Option B: A typed source with a reserved device slot, one exact contract (chosen)

- **Pros:** a later device engine is a new crate and one source going
  live, with no change to the lips, the player, the route's shape or the
  server; pack and live voice can be checked to match; the privacy order
  is kept.
- **Cons:** C2 carries a few more types through both bindings (the
  source, parts, the exact line); `local` waited for its engine, which
  the first amendment now names.

### Option C: Build June on the device now

- **Pros:** no server, nothing leaves the device, Linux gets a voice.
- **Cons:** no model has been heard as June; phone speeds are unproven;
  lips would be estimated; downloads, licences and device checks all
  land at once.

## Trade-off analysis

Option A is cheapest for C2 and most expensive later: what it leaves
implicit (what "device" means, what the server sends) is what a device
engine would have to undo. Option C pays for everything before anyone
has chosen June's model. Option B costs a handful of core types now, and
leaves every heavy piece (runtime, download, calibration, training)
behind a crate and a feature.

## Consequences

- **The listening test comes before C2's server.** Chatterbox, Pocket
  TTS and NeuTTS on June's clip, English and French, blind, with native
  Quebec French listeners, and speed measured on a CPU host in Canada. If a
  CPU-class model passes, the GPU host and the French question may both
  change.
- **`speak_route` is replaced** by `speak_plan` and `line_source`. The
  app moved, and it is gone from the core and both bindings
  (2026-11-13).
- **`Core::synthesize` becomes a stream of parts,** decoded by the core
  (a new WAV reader; `voice::wav` only writes uploads today). The server
  is held to shared fixtures beside `lipsync_curves.json` and
  `lipsync_warm.json`.
- **The recorded pack** goes in a voice-assets place bundled with the
  app, not in `packages/dutiva_mira`, and names the voice that recorded
  it. CI fails if it differs from the server's voice.
- **The learned pace** belongs to the platform voice only, and is
  written back only when that voice spoke (today `mira_speaker.dart`
  writes it after any line that was not silent).
- **French lips need French phones** in the phone table, on every route.
- **Each product keeps its own copy** of any voice asset (ADR-0002); no
  shared container, cache or identifier between apps.
- **The donor's clip needs care:** a recurring check that the donor has
  not withdrawn, a way to retire a voice version, and a privacy review
  of holding a donor's voice data.
- **The disclosure stays visible** whichever source speaks, and never
  depends on a watermark.

## Rules for code (binding once accepted)

- Every source but the platform voice and captions delivers speech
  parts (track version 1 plus PCM); nothing downstream branches on
  where a part came from.
- The route is a core rule returning a `SpeakSource`; apps report facts
  and never choose.
- A voice id travels with every part and with the pack's index.
- Safety replies are never sent to June's synthesizer or any cloned
  voice, on the server or the device; only the platform voice may read
  one, when no recording exists. A reply is a safety reply by the
  server's mark (`"safety": true`), carried by the core onto each of its
  sentences; no app decides it.
- No model runtime, crypto, download or platform SDK in `dutiva-core`.
- Member audio and synthesized lines are never written to disk; voice
  assets are product files, checked before use.
- A device voice's files reach a release build only through the store
  that installed the app, each checked against the compiled-in recipe
  before use ([amendment of 2026-11-14](#amendment-2026-11-14-how-junes-files-reach-a-phone)).

## Open questions

1. The listening test's result: June's model, the host (GPU or CPU),
   French.
2. French: June across languages, a separate consented voice in both
   languages, or the platform voice until then.
3. A watermark on Mira's synthetic voice, or the disclosure alone.
4. June's clip: what Kyutai's Acceptable Use Policy says (it could not
   be found published on 2026-11-12. The founder asked unmute@kyutai.org
   on 2026-11-14 for the policy, how a donor's withdrawal reaches
   dataset users, and what the donor agreed to, cloning included; no
   reply yet. June doesn't ship before the answer; the privacy review's
   draft is [privacy-june-voice](../drafts/privacy-june-voice.md)), how often to check for a withdrawal, and the GDPR
   review; whether a donor's general consent fits Mira's role in a
   wellness app (nothing forbids it; the donor never specifically agreed
   to it); and confirm by listening the bundle's claim that the clip
   opens with the donor's consent to cloning.
5. Later: a device June on by default when the device qualifies, or
   opt-in (proposed: opt-in, by the store's delivery, in the
   [amendment of 2026-11-14](#amendment-2026-11-14-how-junes-files-reach-a-phone));
   a download ceiling; for iOS, a Wellness-only app group for
   its own downloader extension (written into ADR-0002), or none.

## Action items

1. A test that a version 1 track with unknown keys parses unchanged.
2. The learned pace written back only for the platform voice (built
   2026-11-12: `mira_speaker.dart`, tested in `mira_speaker_test.dart`).
3. The listening test, before C2's server.
4. In C2: `SpeakSource`, `speak_plan`, `line_source`; `SpeechPart` and
   the pull stream; `LipsyncLine::exact`; the PCM player; the voice
   recipe and `voices_match`; the fixtures; pronunciation as data; the
   pack's new place; French phones if French ships. Both bindings, the
   wiki (Voice, Core, Bindings) and `tool/check_docs.dart` in step.
5. `core/dutiva-speech` exists behind `local-voice` (2026-11-…, branch
   `june-on-device`): `PocketEngine` — Kyutai's Pocket TTS
   (`english_2026-10`, `xn-ptts` pinned to the pocket-tts 4.0.1 CLI's
   revision `7efa269`, `xn = 0.2.11`), hash-checked assets in app-private
   storage, `june-pocket@1` the voice, safety refused before the model
   runs, `en` only, the ending cut at the last real sound after extra
   EOS frames, a v1 track on the written sentence. The device check
   (`LocalFacts`, `local_voice_ok`) and `local` in `speak_plan` are in
   the core; both bindings expose them.

## Amendment (2026-11-21): the listening test, and June on every phone

- **The listening test.** The founder heard June's three lines
  (greeting, presence line, the 9-8-8 care line) in English and French
  from Pocket TTS and NeuTTS, blind: each pair labelled A and B, the
  order shuffled per pair, the key kept off the device he listened on.
  His answer: "Mostly A". A was Pocket TTS in all six pairs (the
  shuffle landed that way by chance, about 1 in 64; he did not know
  it). **Pocket TTS is June's engine**, `june-pocket@1` the approved
  voice, as the first engines amendment already assumed. The clips came
  from the earlier run (`clips_2t`, two threads, about 2.4 times faster
  than real time on a 12-core desktop CPU).
- **June runs on every member's phone, not on a server** (the founder,
  2026-11-21: "it needs to run locally on everybody's phone"). The
  speaking order keeps `server` for later, but no voice server is built
  for June: `local` is her source. Where a phone doesn't qualify
  (`local_voice_ok`), a call speaks with the phone's own voice, a
  woman's ([Voice](../wiki/Voice.md)), or in captions.
- **What this leaves open:** the founder's acceptance of
  [how June's files reach a phone](#amendment-2026-11-14-how-junes-files-reach-a-phone)
  (store-delivered packs, off by default, the member turns her on);
  the engine in release builds (today debug only,
  `tool/check_voice_builds.dart`); French (`june-pocket@1` is planned
  English-only, though the French clips used the same voice); and iOS
  (not started). The browser can't run her live on a phone today: a
  model this size on one WebAssembly thread is slower than real time,
  so the web app keeps the phone's own voice.

## Amendment (2026-11-21): June ships on Android

Built from the delivery amendment above, as the founder asked:

- **The packs.** `june_model` (config, weights, tokenizer) and
  `june_voice` (her voice state), on-demand Play asset packs in the
  Wellness app (`apps/wellness/android/june_*`). `tool/june_packs.dart`
  fills them from a `tool/pocket_voice` set, refusing any file whose
  SHA-256 isn't `approved.rs`'s; the folders are git-ignored, and
  without them the app builds with no packs.
- **The plugin.** `JunePacks.kt` in `dutiva_voice` (Play Asset Delivery
  2.3.0) asks Play for both packs and reports one state (`unavailable`,
  `absent`, `downloading`, `wifi`, `confirm`, `failed`, `ready` with each
  file's path); Play's own dialog lets the member allow mobile data. No
  download code is in the core or `dutiva-speech`.
- **The app.** "Mira & your data" shows "Mira's own voice" where Play can
  deliver the packs (or a debug install is present): the size, Wi-Fi
  first, progress, Remove after a confirm. When her files land she
  loads; the screen then says what the core decided.
- **Release builds don't carry the engine yet.** Measured the same day
  on an arm64 release build of the bridge with `local-voice`, symbols
  kept: of 337 dot-product and FP16 instructions, most sit in the
  engine's kernels (`xn::quantized`), but `serde_json`, the core's day
  arithmetic (`days::tenths`), `provider_note` and the JPEG/WebP
  decoders carry some too. The CPU pins (`+dotprod,+fp16`) apply to the
  whole library, so a phone without those instructions (Cortex-A53
  class) would crash on its first JSON read, before any CPU check. The
  engine needs its own native library, loaded only after the check
  passes, before release builds may carry it; until then
  `tool/check_voice_builds.dart` keeps it debug-only, and the packs and
  the screen wait inert (no files, no packs, no offer).

Where this differs from the delivery amendment:

- **The offer** shows wherever Play delivers, not only on a phone that
  qualifies: the device check needs the warm-up speed, measured only
  once the engine has loaded, so the core decides after the download. A
  phone that doesn't pass is told why and offered Remove.
- **Not yet built:** the offer at the first call, a captions-only choice
  on this screen (voice replies already turn speaking off), Pocket's
  credit on a Licences screen, and an iOS delivery.


## Amendment (2026-11-22): June in the browser

The founder asked (2026-11-22) that the web app have what the phone has
(ADR-0008, full parity). June now speaks in the browser too:

- **The same engine and rules.** `dutiva-speech` gains `WebEngine`
  (feature `web-voice`): `ptts`'s single-thread loop over the same model
  calls, since a browser has no threads to spawn for its `Synth`. The
  same seed per sentence, end-of-speech rule, ending, track and checks
  (`part.rs`, shared with the device engine), and the same budget gate
  (`gate.rs`). A test speaks the same sentences through both engines:
  the same length and track, every sample within 8 steps of 32,767 (the
  device decodes frames in batches, the browser one at a time, and the
  sums round differently).
- **A third adapter, for one engine.** `bindings/june-web` carries
  `WebEngine` to a worker through `wasm-bindgen`
  (`tool/build_web_june.sh`: a Relaxed SIMD build and a plain SIMD one
  for Safari, 6.3 MB each, one thread). It holds no rule. The Flutter
  bridge never carries the engine, so `check_voice_builds` still holds.
- **Her files.** The weights come from Kyutai on Hugging Face at the
  pinned revision. The shipped file differs only in one tensor's name
  (`flow_lm.bos_before_voice`, renamed by `tool/pocket_voice`), so the
  browser renames it as the weights load, and `approved.rs` gains the
  upstream file's SHA-256 (`upstream_weights_sha256`), written by
  `tool/pocket_voice` like the rest. Her own three files (config,
  tokenizer, voice state, about 760 KB) are served by the web app
  (`tool/june_web.dart`, hash-checked). The browser keeps all four in
  its cache (`june-voice`), downloaded once on the member's say from the
  same "Mira's own voice" screen. The engine checks every file before it
  loads, as on a phone.
- **The core decides, as on a phone.** The browser reports what it can:
  half the memory it says the device has (2 GB where it doesn't say), a
  64-bit build, no CPU pins (plain WebAssembly SIMD, checked before the
  engine loads), no power saving or heat. The warm-up's speed decides
  the rest. Measured in Chrome on the founder's laptop (2026-11-22): a
  10 s load, the warm-up at 1.31 times real time (the rule needs 1.2),
  a sentence of 3.6 s made in 2.1 s (1.72). A slower device speaks
  with the browser's voice, and the screen says why.
- **`fits` answers at once.** The speaker asks before every line, on the
  page's thread, while the worker may be speaking. So the page keeps a
  gate of its own: the engine's code, her tokenizer, and the numbers
  the worker's engine reported.
- **Open:** a threaded build for slower devices (the page is already
  cross-origin isolated for the core's own worker pool); WebGPU needs
  `q8` GGUF weights, which aren't the approved file.

## Validation repair (2026-12-16): browser voice regression executes

The browser player/capability regression existed but was not executable release
evidence. Focused default-platform discovery returned `No tests ran` / `No
tests were found` (exit `79`) because the file is `@TestOn('browser')`; the
normal package suite passed its `28` VM tests without loading that file. The
full gates also had no real-Chrome command (`browser_voice_gate_present=false`).

Running the file in real Chrome exposed two defects. First it failed before
capability evaluation because the test touched the speech singleton before
initializing Flutter's test binding. After that test correction it failed
again on a stale expectation: Chrome now truthfully reports the model-backed
on-device ear for English (`onDeviceEar=true`) while still never offering the
platform recognizer that sends audio away.

The regression now initializes the test binding, asserts the current
privacy/capability boundary (platform recognizer refused; English on-device ear
reported; unsupported German not reported), and keeps the four Web Audio
queue/cancellation tests. `tool/gates.sh` runs it in real Chrome during the
full gates and fails when no Chrome executable is available; the toolchain
documentation names that requirement. Evidence here used Chrome for Testing
`156.0.8078.47`: all `5/5` browser checks passed.

This proves browser capability reporting and Web Audio queue/callback behaviour
with silence-level PCM. It does not prove audible output, microphone capture,
real speech-model execution, browser voices, Firefox/WebKit/mobile-browser
compatibility, or production deployment.

## Security repair (2026-12-16): server transcription input is bounded

`portal-voice`'s transcription route previously read the member-controlled
request body with `arrayBuffer()` before any size boundary. A disposable
handler reproduction sent a tiny body with `content-length` one byte over 25
MiB and observed `status=200` with one upstream transcription call, proving a
large or falsely declared body could be copied into edge-function memory and
forwarded before refusal.

The route now enforces a hard 25 MiB transport ceiling twice: from a numeric
`content-length` when present, and again while streaming so a missing or false
length cannot bypass it. Over-limit input returns 413 `audio_too_large` before
any upstream call. This is not a recording-duration policy; it is an outer
memory/cost boundary. At 48 kHz, 16-bit mono it still covers more than four
minutes of audio, far beyond the short dictated phrases the member client sends.

Regression evidence: the same reproduction now returns
`{"status":413,"upstream":0,"body":"{\"error\":\"audio_too_large\"}"}`.
Focused Wellness Deno evidence passes `portal-voice` 5/5 suites (16 steps),
including declared-over-limit refusal, boundary acceptance, and a streamed
26 MiB body both without a content length and with a false small one, plus a
real loopback HTTP request whose 26 MiB stream never reached the upstream
fixture. The full Wellness backend Deno suite passes 32/32 suites (46 steps),
and every Wellness edge entrypoint type-checks through the canonical
`wellness-deno` contract. This does not activate a hosted speech provider and
does not prove upstream/provider production integration.

## Security repair (2026-12-16): speech-provider transport fails closed

`portal-voice` previously trusted the legacy transcription and plain-speech
provider base URLs as raw configuration. A disposable reproduction configured
`http://stt.example` and `http://tts.example`; both routes returned
`status=200` and made one upstream call, so a misconfigured non-loopback
plaintext address could receive member audio or generated text. The exact-
speech URL check also accepted credentials, query strings, fragments and
surrounding whitespace rather than treating them as configuration errors.

Provider base URLs now share one fail-closed rule: they must parse exactly,
use HTTPS outside loopback, and carry no credentials, query string or
fragment; plaintext HTTP is allowed only on loopback for local development
and disposable validation. Invalid configuration is unconfigured, never
contacted, and not advertised by `action=status`. A valid HTTPS base path
keeps its prefix and loses only trailing slashes. The same reproduction now
returns `status=503` with zero upstream calls for both plaintext routes.

A second reproduced status defect is fixed in the same boundary: with valid
HTTPS URLs but no keys, `action=status` returned
`{"stt":true,"tts":true,"voices":{}}` even though both routes would refuse.
It now reports both false unless the valid URL and its key are both present.

A third consistency defect was reproduced from the pre-fix source copy:
`mira-chat` attempted legacy permit issuance even for plaintext
`http://tts.example` (`status=403`, `issued=1` with a synthetic null RPC
result; a real successful RPC would have created the permit). Permit issuance
now uses the same validated provider base as consumption and returns
`status=503`, `issued=0` before any database issuance call.

Regression evidence: `portal-voice` passes 6/6 Deno suites (21 steps),
including plaintext non-loopback STT/TTS refusal before upstream, credential,
query, fragment, malformed and whitespace-padded rejection, loopback
compatibility, exact base-path normalization, honest missing-key status, and
the exact-speech URL boundary. `mira-chat` voice-permit tests pass 3/3,
including no issuance for the invalid legacy provider. The canonical Wellness
backend contract passes 34/34 tests (51 steps), and every Wellness edge
entrypoint type-checks. This does not activate a hosted speech provider and does not prove upstream/provider
production integration.

## Security repair (2026-12-16): voice request and upstream bodies are bounded

`portal-voice` had two further memory/copying boundaries after the first
transcription-input repair. A generated-speech request was parsed with
`req.json()` regardless of size even though the useful envelope is a
2,000-character-maximum text plus small routing fields. A disposable
reproduction sent 65,621 bytes of valid JSON with a large irrelevant padding
field and observed `{"status":200,"upstream":1,"bytes":65621}`. The same
reproduction now returns `{"status":413,"upstream":0,"bytes":65621}`.

The transcription upstream response was likewise parsed with `res.json()`
without a byte ceiling or malformed-JSON handling. A pre-fix source-copy
reproduction returned a valid transcription JSON document over one MiB and
observed `{"status":200,"bytes":1048587,"error":null}`. The current handler
returns `{"status":502,"bytes":34,"error":"stt upstream too large"}`. This is
not a transcript-length product policy; it is an outer edge-memory boundary
for a text-only response, and malformed JSON is now a controlled 502 upstream
failure rather than an unhandled edge exception.

The generated-speech envelope is capped at 16 KiB, enough for the
2,000-character cap in four-byte UTF-8 plus permit, language, voice and
format fields. Both request-side ceilings use the declared numeric length
when present and a streaming counter otherwise; neither a missing nor a false
small length can bypass the cap. The transcription response is capped at
1 MiB by the same rule. Exact-ceiling valid input remains accepted.

Regression evidence: focused `portal-voice` Deno validation passes 7/7
suites (27 steps), including declared-over-limit refusal before upstream,
exact-ceiling request acceptance, false-small-length streamed refusal,
declared and streamed over-limit transcription-response refusal, malformed
upstream JSON, and the real loopback HTTP transcription-input boundary. This
does not activate a hosted speech provider and does not prove upstream or
production-provider integration.

## Security repair (2026-12-16): Mira request envelopes are bounded

`mira-chat` parsed each member-controlled request with `req.json()` before
checking the fields inside it. The endpoint already capped message text,
client context, image count and per-image characters, but none of those caps
bounded the outer JSON document. A disposable pre-fix reproduction sent a
valid 17 MiB envelope containing ordinary chat fields plus irrelevant
padding; parsing reached normal turn logic and returned
`{"status":503,"bytes":17825832,"body":"{\"error\":\"cloud_off\"}"}` in the
synthetic no-provider fixture, proving the oversized envelope was accepted as
input rather than refused at the transport boundary.

`mira-chat` now shares Wellness's bounded body reader with `portal-voice`.
The outer envelope is capped at 16 MiB, a transport memory ceiling chosen to
leave room for three member images just under their existing
4,000,000-character data-URL cap plus bounded text, context and routing
fields. The declared numeric length is enforced when present and the streamed
byte count is enforced regardless, so neither an explicit over-limit length
nor a false small length can pass. Over-limit input is 413
`request_too_large` before turn limiting, provider resolution or upstream
model work. A valid envelope exactly at the ceiling still follows the
ordinary turn path. Malformed JSON, JSON null and JSON arrays normalize to
the endpoint's existing empty-object validation instead of throwing during
property access; they do not bypass validation or authorization.

Regression evidence: focused Wellness Deno validation passes 11/11 files
(27 `portal-voice` steps plus the four `mira-chat` envelope cases): declared
over-limit refusal before the turn limiter, exact-ceiling acceptance,
false-small streamed-length refusal, and malformed/non-object ordinary
validation. This is an edge-memory boundary only; it does not activate a
hosted model or prove production-provider integration.

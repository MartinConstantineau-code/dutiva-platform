# Plan: Mira's face, and a video call, in the native Wellness app

**Status:** implemented_in_part. Three decisions answered by the founder
(2026-11-12): (1) a native port, no web view; (2) her voice is June, behind
`portal-voice`
on a host in Canada (the GPU is reopened by the listening test); (3) she
appears in the voice call, on Mira's tab, and in a new video call. C1 is
built and reviewed in the repository, and not yet watched on a device;
the player's clock moved from C1 to C2. C2's core half and app half
are built in the repository (2026-11-12, not yet heard on a device): the
voice sources now consolidated in [ADR-0047](../adr/0047-ai-speech-autonomy.md),
the PCM player, the app on the plan, and the recorded pack's place; its
server and recordings are not (see [Ready for June on the
device](#ready-for-june-on-the-device)). The listening test is underway
(2026-11-12), when June's model was not yet chosen. Later selection and release gates are explained below.
**Next review:** Before device release, activation of any speech service, or relying on donor/recording approvals; use the current AI decision and Voice page.
**Source:** the Mira handoff bundle (`mira-handoff.zip`, built
2026-11-12): its brief (`CLAUDE.md`), `docs/avatar-guide.md`,
`docs/voice-guide.md`, `avatar/` (the figure), `voice/engine/`
(`voice-engine.js`, the runtime), `voice/studio/` (the speech studio and
server, Python), `voice/packs/` and `voice/shared/VOICE-SOURCES.md`. Its
engine checks pass here (`node voice/tests/engine_unit.js`, 46 of 46).

## How to read this plan

This is the dated delivery history and remaining work for Mira’s illustrated face and video call. Earlier host and model proposals below are not current approvals: the November 21 decision selected local June (Pocket TTS), not a June voice server. Use [current voice behavior](../wiki/Voice.md), [the binding AI decision](../adr/0047-ai-speech-autonomy.md) and [the preserved decision history](../validation/0004-voice-history.md) before acting on the old questions. Donor review, recordings, release eligibility and real-device evidence remain separate.

## More technical details

## What the bundle is

An illustrated Mira, drawn in code and animated every frame, who talks
with lips that follow her voice. Two systems meet at one contract:

- **The figure** (`avatar/`): three Python generators draw the still
  shapes (face, room); `rig.js` moves her: seven expressions, seven
  gestures, two seated poses, four camera views, breath, blinks, a jaw
  and fifteen mouth shapes (visemes).
- **The voice** (`voice/`): a studio that turns text into speech plus a
  **speech track** (JSON, version 1: words, phones, a loudness envelope,
  accents, all timed in ms), and a runtime that plays the sound and says,
  from the audio clock, what the mouth should be doing at every instant.
  Any voice that comes with a track drives any figure; the studio can
  make a track for any recording by listening to it (12 ms typical
  error).

What comes over: the figure, the speech track, the mouth curves, the
clock rule, the speaking fallbacks, and June's recordings. What does not:
the page shell, its settings panel, its conversation layer (intent
checks, the three approaches, quick replies, the prototype's own Claude
call), and its English-only script. Mira's replies keep coming from
Wellness's server, as today.

## Decided

1. **Native, no web view** ([ADR-0043](../adr/0043-platform-public-surface.md)).
   The rig is arithmetic that produces paths; the guide's tables are its
   whole specification. Flutter draws her with a `CustomPainter`; the
   rules (the track, the mouth curves, where to speak) go in the core.
2. **June's voice, live, from a host in Canada**, through
   `portal-voice`; her recorded lines are bundled, and a June on the
   device is reserved (`local`, ADR-0047). This speaking order is now consolidated in
   [ADR-0047](../adr/0047-ai-speech-autonomy.md). The founder
   chose a GPU host; the listening test may show a CPU host is enough.
3. **Three places:** her face beside the voice call's strip; a small
   figure on Mira's tab who listens and thinks while a reply is written;
   and a **video call**, Mira full-screen with captions. A video call is
   the voice call with her figure in front: the same `Call` machine, the
   same turns in the thread.

Defaults put to the founder on 2026-11-12 for C2, with no objection (now
consolidated in ADR-0047): one voice per call, and a line that fails finishes in
captions; no espeak-ng in the product; a safety reply with no recording
in the call's language is read by the platform voice, never by June or
another cloned voice; the product's own voice packs may be kept on the device
under the consolidated voice-source rules.

## Rules carried over (from the brief, in this repo's terms)

- **The disclosure stays visible wherever she appears,** in the
  product's own words (`Software, not a therapist — for emergencies call
  or text 9-8-8.`, already in `dutiva_l10n`), not the prototype's.
- **Her safety replies are never written by a model at run time and never
  sent to the voice server.** They are fixed, bilingual and recorded in
  the app; the server marks a safety reply on `mira-chat`'s stream
  (`"safety": true` on its `delta` and `replace` events), which the
  core carries onto each sentence (the speech contract now consolidated in ADR-0047); which line it
  is comes later (question 4).
- **Lips follow the audio clock, never a timer.** The mouth is read from
  the time of the sound reaching the listener, every frame.
- **Sound starts only from the member's tap** (ADR-0047: the call
  is already started by a tap).
- **The member's camera is never opened.** A video call means Mira on
  video, not the member.
- **Mira and her room are original artwork.** No third-party character
  art.
- **Nothing is stored** beyond what ADR-0047 allows: the
  member's audio and synthesized lines never; the product's own voice
  packs may be.

## Architecture

| Piece | Where | What |
|---|---|---|
| Speech track and mouth curves | `core/dutiva-core/src/lipsync.rs` (feature `lipsync`, in `voice`), both adapters | Read and check a track (version 1); `build_curves` ported from `voice-engine.js` and checked number for number against the bundle's `fixtures/curves.json`; the pose, spoken characters, accent and level at a time; an estimated track for the platform voice from the spelling, timed by its word starts (`DeviceClock`). Built in C1. |
| Where to speak | `voice.rs` | C1: `speak_route` (a device voice, else the server). C2: `SpeakSource`, `speak_plan` and `line_source`, in the order of [ADR-0047](../adr/0047-ai-speech-autonomy.md): `recorded`, `local` (reserved), `server`, `platform`, `captions`. |
| The figure | new `packages/dutiva_mira` | `MiraFigure` (painter and rig: expressions, gestures, poses, views, breath, blinks, visemes), driven by a `MiraController` and the core's pose. Still shapes generated once by `tool/gen_mira.dart` (a Dart port of the three Python generators, with `--check`), never hand-edited. Her palette in `dutiva_design` tokens (`mira.*`), a day room and an evening room for the two themes. Reduced motion: she holds still and only the mouth moves (and she blinks): her hands start no gesture while she speaks, and a wave asked for is no wave; a gesture the app asks for (an expression's own, such as thinking's hand at her chin) lands at once. Built in C1. |
| Sound with a clock | `packages/dutiva_voice` | C1: the platform voice reports word starts (`onRangeStart`). C2: one PCM player for every exact source, taking speech parts (PCM and a sample rate, never a URL), reporting the heard position from `AudioTrack` timestamps minus the route's output delay, so Bluetooth earbuds stay in sync. |
| Recorded lines | a voice-assets place bundled with the app, not `dutiva_mira` (C2) | June's pack for the lines the app says itself: the greeting and her safety replies, in English and French, re-recorded from the `Msg` catalogue (the prototype's 44 lines are not the product's). Its index names the voice that recorded it. |
| The app | `apps/wellness` | Her face beside `CallStrip`; the figure on Mira's tab; `VideoCallScreen` (phone upright, sideways, tablet and laptop layouts; captions with spoken words dark and the rest light; a screen-reader live region gets each whole line once); `CallController` gains the video mode and sends each sentence to a `MiraSpeaker`. Built in C1, on the platform voice. |
| The server | the Wellness repo, not here | `portal-voice?action=speak` sends speech parts (a track plus WAV, one per sentence), in the voice the listening test picks, on a host in Canada, behind the member's sign-in. The studio, the takes, the server and the prototype page move there. |

**TypeScript.** With the native port, no JavaScript ships in this repo.
If the Wellness web app takes Mira too, `voice-engine.js` and the
browser tests move there as TypeScript (permission given 2026-11-12).

## Releases

- **C1, the figure, with the platform voice.** `lipsync.rs`,
  `dutiva_mira`, her face in the voice call, the figure on Mira's tab,
  and the video call, speaking with the platform voice and estimated
  lips in both languages. Needs no server. Built and reviewed, not yet
  committed. Still to do: a frame-rate check on an older Android phone,
  and a call watched on a device. The player's clock moved to C2.
- **C2, June.** The core's half is built (2026-11-12): ADR-0047's
  sources and plan, speech parts and their stream, the exact line, and
  pronunciation as data ([Mira's voice](../wiki/Voice.md)). The app's
  half is built too (2026-11-12): the PCM player and its heard clock,
  the app on ADR-0047's sources with lips from the player's clock, and
  the recorded pack's place and index. Reviewed and fixed 2026-11-13:
  the safety mark through the core, parts placed on their own
  sentences, the player's drain and heard time, a failed line's note,
  the pack's recipe check. Still to do: the listening test first; then
  her recorded lines (bundled) with an approved recipe, deploying
  `mira-chat`'s safety mark (built in the Wellness repo, `04c36a5`;
  required before June: [Mira's
  voice](../wiki/Voice.md#safety-replies-the-servers-mark)), and the
  streaming `portal-voice` (Wellness repo and the host). Ends with the brief's
  targets measured on a phone: first sound within 1.5 s of the member
  finishing, mouth within 45 ms of the sound.

## Ready for June on the device

Added 2026-11-12, after the founder asked that the architecture be
ready for the future: June may one day run on the member's own device
(Android phones and tablets, arm64-v8a and x86_64; iOS; Chromebooks and
Linux laptops; not Wear OS). At the time of this note, nothing here was built. This dated section says
what C2 was intended to do so that a June on the device later plugs in, instead of
forcing a rewrite. The decisions are
[ADR-0047](../adr/0047-ai-speech-autonomy.md).

### Two findings that change C2 before it starts

1. **Chatterbox is retired.** Its README says it is retired research and
   no longer maintained (August 2026). The code is archived (MIT). C2 as
   first written would put June on an unmaintained 0.5B model. It still
   works; nobody will fix it.
2. **Small models can now copy a voice from a clip.** "June on the
   phone" no longer has to mean training a small model on her voice.
   Kyutai Pocket TTS (about 100M parameters, weights CC-BY-4.0, gated,
   from the same lab as June's donation project) clones from a WAV clip,
   speaks English and French among others, and its model card reports
   about 6 times faster than real time on 2 laptop cores. NeuTTS Nano
   and Air (Neuphonic) also clone from a few seconds.

So one short listening test, run **before C2's server is built**,
answers three questions at once: which model is June, whether her server
needs a GPU, and whether she can speak French. If a CPU-class model
passes, the C2 server and a later June on the device can be the same
model.

### The voice-source contract

Every way Mira speaks meets one of three contracts. The lips, the
captions and the clock do not care which source is behind them.

| Contract | Sources | What it hands over | Lips |
|---|---|---|---|
| **Exact** | a recorded line, June on the server, June on the device (later) | Speech parts: one per sentence, each a speech track (version 1) plus PCM and its sample rate, and the voice that made it (`june@1`) | From the track's phones, timed by the player's audio clock |
| **Estimated** | the platform voice (Android or iOS speech) | Start, word starts and end, from the voice's callbacks | `estimate_track`, timed by `DeviceClock` (C1, unchanged) |
| **Silent** | captions only | Nothing | `estimate_track` on the wall clock at reading pace (`LipsyncLine::silent`, C1); captions revealed as it goes |

Rules of the exact contract (all C2, none built):

- **One unit, a speech part.** `SpeechPart { index, voice, track, pcm,
  sample_rate }` in the core. Base64 and WAV are how parts travel from
  `portal-voice`; the core decodes them into parts. A local engine would
  emit parts directly. Nothing downstream can tell where a part came
  from.
- **The track stays version 1.** New keys are optional and ignored by
  older readers: `voice` (`june@1`) and a timing kind. `est: true` still
  means estimated; `timing: "model"` (the voice's own durations) or
  `"listened"` (a forced aligner) say how exact phones were timed. A
  breaking change is version 2, which `parse_track` already refuses.
- **One line type for all exact sources.** `LipsyncLine::exact(caption,
  lang)`, `add_part(track, at)`, `set_complete()`, over the multi-part
  `Line` the core already has (`Line::new`, `add_part`, `set_complete`).
  Named by kind, never by source: there is no "server line".
- **One player for all exact sources.** A player in `dutiva_voice` that
  takes PCM and a sample rate and reports the heard position (Android
  `AudioTrack` timestamps minus the output delay; iOS player time plus
  output latency). It never takes a URL or a server blob.
- **Parts cross both bindings as a pull.** A stream object with
  `next_part()` works the same in the Flutter bridge and in UniFFI; the
  bridge's stream sinks have no UniFFI twin.

### Where to speak, with a slot for June on the device

The route stops mixing up *which voice* with *where it runs*. C1's
`speak_route(device_voice, server)` (now gone) said only "device" or
"server", and "device" meant the platform voice.

| Order | Source (stable name) | When | Lips |
|---|---|---|---|
| 1 | `recorded` | The caption is in the pack (`line_key`) and the pack is in the call's voice (a safety line: in any call) | Exact |
| 2 | `local` (reserved, never chosen until an engine ships) | The voice pack is installed, the language matches, and the core's check says this device may | Exact or estimated, by timing kind |
| 3 | `server` | `portal-voice` has the call's voice for the language | Exact |
| 4 | `platform` | The device has a voice for the language that needs no network | Estimated |
| 5 | `captions` | Always | Silent |

- **Per call, then per line.** `speak_plan(facts)` gives the call's
  ordered sources; `line_source(plan, caption, pack)` picks per line.
  Both are core rules in both bindings. `speak_route` is gone
  (2026-11-13), now that `voice.dart` asks the plan.
- **`local` is reserved now.** Adding a variant later breaks every
  exhaustive switch in the generated Dart, Kotlin and Swift; reserving
  it costs one arm that is never produced.
- **The same voice on the device before the server.** Where both can
  speak as `june@1`, the device wins: Mira's reply text then leaves the
  device for nothing. This is ADR-0047's privacy reason, kept.
- **One voice per call.** A line that fails (no sound before the
  server's deadline, a part not ready in time) finishes in captions;
  Mira does not switch voice mid-call. Switching engine (device to
  server) happens only between lines, and only between builds that
  passed the same-speaker listening test together. The one exception is
  a safety reply: it plays from the recording, or the platform voice
  reads it, whatever the call's voice.
- **Safety lines are never a generated voice.** They play from the recording,
  on any route; with no recording in the language, the platform voice
  reads the fixed text. A reply is one by the server's mark on the
  stream, kept by the call for the rest of the reply.
- **The disclosure stays visible on every source.** A more human voice
  makes it matter more, not less.

### What C1 already gives us

| Already source-agnostic | Where |
|---|---|
| The speech track, its parser and checks (`parse_track` ignores unknown keys and refuses `v` other than 1; a missing `v` passes) | `lipsync.rs`, `track_from_value` |
| The mouth curves, `build_curves`, `sample_curve`, `MouthRig` | `lipsync.rs` |
| The multi-part `Line` with an exact flag, and its frame rule (any track, any clock) | `lipsync.rs`, `Line` |
| Onset and padding correction on raw PCM (`align_skew`, `onset_skew`) | `lipsync.rs` |
| Caption helpers: `spoken_form`, `say_as`, `to_caption`, `reveal_index`, `line_key`, `fit_caption` | `lipsync.rs` |
| An estimated track from text alone (`estimate_track`) | `lipsync.rs` |
| Sentences to speak, and a call that says "speak" without naming a voice (`CallEffect::Speak`) | `voice.rs`, `call.rs` |

Still tied to the platform voice or captions: `DeviceClock`, `LipsyncLine` (only
`device()` and `silent()`), `CorePort.newLipsyncLine`, `MiraSpeaker` (a
`Voice?`), and the callback-only `Voice` interface. That is right for
the platform voice; C2 adds the exact path beside it.

### What C2 must do differently

Each item is cheap now and costly after the server ships.

| Change | Phase | Why now |
|---|---|---|
| **The listening test** (below) picks June's model | Before C2's server | The model decides the host (GPU or not), French, and whether the server and a device can share one model. |
| **ADR-0047**: who speaks apart from where it runs; the order; one voice per call; the exact contract; the voice-source amendments | Consolidated and accepted 2026-12-29 | Without it, "server before device" gets written down and a June on the device needs another reversal. |
| A test that a version 1 track with unknown keys (`voice`, `timing`) parses unchanged | C1, not done | The code ignores them today (`track_from_value`), but nothing pins it. The server will rely on it. |
| The learned pace written back only when the platform voice spoke, keyed by language and platform voice | C2, built (keyed by language) | `mira_speaker.dart` writes it whenever the line was not silent (`if (!silent) _pace.k = ...`). An exact source would overwrite the platform voice's pace. |
| `SpeakSource` (`recorded`, `local`, `server`, `platform`, `captions`), `SpeakFacts`, `speak_plan`, `line_source`, in both bindings | C2 | One caller today (`core_port.dart`). Stable names stop "device" meaning two things. |
| `SpeechPart`, a WAV reader in the core (`voice::wav` only writes uploads), and a pull stream of parts replacing the 20 MB body of `Core::synthesize` | C2 | If C2 is built around "WAV bytes from `portal-voice`", a local engine has to pretend to be a server. |
| `LipsyncLine::exact`, `add_part`, `set_complete` in both bindings, with the Kotlin and Swift checks | C2 | Pack, server and a later device all feed the same line. |
| The PCM player with a heard-time clock, taking parts, not URLs | C2 | Moved from C1; designed around PCM, it serves every exact source. |
| The voice as data: `june@1` is a recipe (clip SHA-256, model and version, settings, seed, the listening result that approved it), in the stream, the pack index and optionally the track; `voices_match` in the core | C2 | A pack and a live voice can be checked to match, CI fails when they differ, and a device can name the voice it runs. |
| Conformance fixtures beside `lipsync_curves.json` and `lipsync_warm.json`: tracks and stream lines the server must produce and the core must accept (`track_problems`, a parse round trip) | C2 | The server's Python track builder and any later Rust or on-device builder are held to the same files. |
| Pronunciation as core-owned, bilingual data (lexicon, respellings, `say_as`), exported to the server by a generator with `--check`, like `gen_tokens` and `gen_strings` | C2 | The server and a device then say "Mira", 9-8-8 and money the same way. `say_as` holds two pairs per language today. |
| No espeak-ng (GPLv3) anywhere in June's pipeline, server included | C2 | On a server it is a use question; inside a shipped app it is a distribution problem. |
| French IPA in the phone table (ʁ, y, ø, œ, ɑ̃, ɔ̃, ɛ̃) with tests | C2, if French June ships in C2 | Unknown symbols map to a zero-weight shape, so French phones do not move the mouth. This blocks French June on any host. |
| The recorded pack in a voice-assets place bundled with the app, its index naming its voice | C2 | The figure package stays free of audio; the pack becomes the same kind of asset as a later voice download. |

### Deferred, and what would start each

| Deferred | Starts when |
|---|---|
| A separate crate, `core/dutiva-speech`, feature `local-voice`, that runs a model and emits `SpeechPart`s. Never inside `dutiva-core`, not under the unused `ai = ["memory"]` feature. Most likely over sherpa-onnx's C API (Apache-2.0; Pocket TTS, Kokoro, Matcha, VITS; Android arm64 and x86_64, iOS, Linux). Not `ort` while it is a release candidate, unless an exception to the latest-stable rule is written down. | The listening test picks a model that runs on a CPU, and a device measurement shows it fast enough. |
| The `local` source going live, and the core's `local_voice_ok(facts)` (memory, ABI, thermal state, power saver, the pack installed, the language, and a speed check measured once on the device, kept on the device) | The crate exists. |
| Voice-pack delivery (below) | The crate exists. |
| Hardware acceleration (Core ML, QNN, LiteRT, ExecuTorch); Android's NNAPI is deprecated from Android 15 | The CPU is not enough on a target class. |
| Track assembly in Rust (durations to phones, pause edges, inserted pauses, level, accents), ported from the studio and proven on the fixtures | The chosen device model reports durations. |
| A small aligner on the device, for exact lips from a model that gives no timings | One small enough appears; until then such a model drives estimated lips with real onsets. |
| Training or distilling a small June | Zero-shot small models fail the listening test, or exact lips on the device become a must. |

**First device target:** Chromebooks and Linux laptops. They have the
fastest CPUs among our targets, and Linux has no speaking route today
([Mira's voice](mira-voice.md)). Flagship phones next, after
measurement. Mid-range and older phones stay on the server. Published
phone speeds are few and mostly self-reported.

### The listening test

| | |
|---|---|
| Voices | June's clip (`3973_enhanced.wav`) in Chatterbox, Pocket TTS, and NeuTTS Nano or Air |
| Text | About 20 fixed English and 20 fixed French sentences, with the hard words: Mira, 9-8-8, money, dates |
| Listeners | Blind: "same person as the clip?" and a naturalness score; native Quebec and Canadian French listeners for French |
| Measured | Speed on a 4-vCPU machine in Canada and on a Chromebook; first sound |
| Settles | June's model, the host, French, and whether the server and a device can share one model |

Where it stands (2026-11-12; the kit is kept outside the repo):

- **Chatterbox:** done, 40 clips in English and French, about 14 times
  slower than real time on a 12-core CPU with no GPU: enough to
  pre-render the pack, not to speak live in a call. Every clip carries Resemble's Perth watermark.
  The French used the English reference clip.
- **Pocket TTS:** done, 40 clips in English and French, about 2.4 times
  faster than real time on the same CPU.
- **NeuTTS:** done (2026-11-13), 40 clips; English about 20 times and
  French about 8 times slower than real time on the CPU, Perth
  watermark, and it reads symbols literally ("9-8-8" as "nine dash
  eight dash eight").
- **Model, chosen 2026-11-13 by the founder:** Pocket TTS on the
  device first, Chatterbox on a server when one exists
  ([archived ADR-0004, amendment of 2026-11-13](../archive/adr/0004-voice-sources.md#amendment-2026-11-13-the-engines-after-the-listening-test)).
  Endings must never be clipped (set by ear,
  `Downloads/june-french-and-endings`). June ships in English first;
  French follows on the same per-language foundation once a native
  French open voice is chosen.

So far, speed has been measured only on a 12-core desktop under WSL.
The Canada host, a Chromebook and first sound are not measured yet.

### Model delivery (later)

Proposed 2026-11-14: the store's own delivery first, opt-in, and
Dutiva's own host later
([archived ADR-0004 amendment](../archive/adr/0004-voice-sources.md#amendment-2026-11-14-how-junes-files-reach-a-phone)).
If it is accepted, it replaces the order below.

- **Never in the app itself.** Packs are tens to hundreds of MB
  (estimates; to be measured).
- **Model and voice download separately,** so a French voice or a
  retake of June does not download the model again.
- **One plain path everywhere first:** HTTPS from Wellness's own host in
  Canada, a signed manifest (model, voice, version, SHA-256, size,
  licence, credit, languages, sample rate, timing kind), a resumable
  download, a hash check, an atomic swap into a versioned folder in the
  app's private data, the previous version kept. The request carries no
  member identity. Signature, hash and file work live in `dutiva-speech`
  or the plugin; the core only reads the manifest and gives verdicts.
- **Store transports later, optional:** Play's AI packs, and iOS
  Background Assets (an app group between Wellness and its own
  downloader extension, or a plain background download with none).
- **Per product (ADR-0046).** Each app downloads and keeps its own copy.
  No shared container, cache or identifier between Dutiva apps.
- **Who chooses:** on by default when the device qualifies, or opt-in
  from Settings (question 8). The download size, Wi-Fi only, and Remove
  are shown either way, as bilingual `Msg`s, with any licence credit on
  the Licences screen.

### Risks

| Risk | What contains it |
|---|---|
| Chatterbox is unmaintained; C2 built on it inherits that | The listening test before the server |
| June sounds like different people on the server, on the device and in the pack | The voice as a recipe with a version; `voices_match`; one voice per call; a CI check on the pack; a same-speaker test for every new build. Only listening catches what is left. |
| Lips get worse on the device: zero-shot cloners give no phone timings, and the studio's aligner is far too large for a phone | The timing kind on the track makes it explicit and testable; estimated lips with real onsets are the floor |
| Phones too slow, or too hot over a long call | The core's device check, measured on the device; the server stays the main path; Chromebooks and laptops first |
| French June is unproven, and French phones give no mouth shape today | French phones in C2; the listening test; question 1, option (b) |
| Licences: Pocket TTS weights CC-BY-4.0, gated, with a consent clause; NeuTTS's own terms; espeak-ng GPLv3 inside an app; `ort` still a release candidate | Credit in the app; no espeak-ng in the product; legal review before a device build |
| June's clip: CC0, but under Kyutai's Acceptable Use Policy, which could not be found published; the donor may withdraw; shipping it would likely make Dutiva a GDPR controller of a donor's voice data | A recurring withdrawal check; a manifest can retire a voice version; a privacy review (question 2) |
| A watermark: Chatterbox adds Resemble's Perth (seen on every clip), and NeuTTS adds one; the Pocket TTS and Kokoro cards mention none | The disclosure never depends on a watermark; the founder decides whether one is required |
| Archived ADR-0003 said "No audio is written to disk"; a voice clip is audio | [Amended in archived ADR-0003](../archive/adr/0003-voice-processing.md#amendment-2026-11-12-voice-packs-on-the-device): member audio and synthesized lines, never; the product's own voice assets, allowed |
| Two binding surfaces: every new type lands in both, with the Kotlin and Swift checks | Keep the C2 surface to what the list above needs; nothing for the device until the crate exists |

## Questions for you

These are the questions as recorded during the November design work. Do not
reopen answered questions or treat the former host proposal as authority.
See the reading note above for the later decision and remaining gates.

1. **French.** Bilingual is a non-negotiable, and June's donor is
   anonymous and cannot be asked for French. Options: (a) June speaks
   French through a model that clones across languages (Pocket TTS,
   Chatterbox Multilingual; the listening test answers it); (b) a
   separate voice, recorded with written consent in both languages; (c)
   French members hear the platform voice, with estimated lips, until
   (a) or (b) exists. C1 does (c). I propose choosing after the test.
   Whichever is chosen, French lips need French phones, the pack exists
   in both languages, and the hedges stay equal. A French voice is a
   separate build (`june-fr@1`, or another name) with no change to the
   architecture.
2. **The listening test and June's clip.** I need: your acceptance of
   Neuphonic's terms, so NeuTTS can join the test; then your blind
   listen. The clip's terms are read: CC0, commercial use and cloning
   allowed, no attribution; but it is subject to Kyutai's Acceptable Use
   Policy, which could not be found published (2026-11-12), so its exact
   terms are unknown (asked of unmute@kyutai.org on 2026-11-14, no reply
   yet; June doesn't ship before the answer); the
   donor may withdraw (so a recurring check is needed); and Kyutai's
   Privacy Policy treats every user of the dataset as an independent
   controller of the donor's voice data, so shipping the clip or an
   embedding of it would make Dutiva one under the GDPR (CC0 waives
   copyright, not data-protection rights). This is a reading of the
   documents, not legal advice. Open too: whether a donor's general
   consent fits Mira's role in a wellness app (nothing forbids it; the
   donor never specifically agreed to it); and confirm by listening the
   bundle's claim that the clip opens with the donor's consent to
   cloning. I propose a privacy review of that before C2 ships.
3. **The host.** Provider, region in Canada and cost are yours; GPU or
   CPU follows from the test. If Pocket TTS wins: accept its terms
   (credit in the app, gated weights, the consent clause).
4. **What the server sends with each reply.** For her face to match her
   words, Mira's reply needs an expression (neutral, smile, joy, empathy,
   thinking, calm, listening), and her fixed safety replies need a line
   id so the app plays its recording. That is a change to the Wellness
   repo's Mira function. Its first part, required before June, is
   built (`04c36a5`, 2026-11-13): the `"safety": true` mark on a safety
   reply's `delta` and `replace` events, which the core already reads.
   The expression and the line id are not. Until they land, the app takes her expression
   from the call's phase (listening, thinking, speaking calmly). I need:
   yes to asking for that change.
5. **Where exactly on Mira's tab.** C1 puts a small figure at the top of
   the empty thread and in the app bar once the thread has turns,
   listening while the member types and thinking while she writes; the
   video call starts from a second button beside the voice call's. I
   need: yes, or another place.
6. **ADR-0047.** The same voice on the device before the server, June
   (server) before the platform voice, and `local` reserved now. I
   propose accepting it.
7. **A watermark** on Mira's synthetic voice, or the visible disclosure
   alone.
8. **Later, for a device June:** on by default when the device
   qualifies, or opt-in from Settings; a size ceiling; and, for iOS, a
   Wellness-only app group written into ADR-0046, or a plain download
   with none.

## What stays out

The member's camera; call recording; the prototype's settings (pose,
face, hands, voice picker), its approaches and its quick replies; the
breathing ring (Wellness has its own practices); 3D; Invest.

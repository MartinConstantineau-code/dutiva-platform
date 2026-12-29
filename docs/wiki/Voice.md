# Mira's voice

Mira can support spoken interaction in Santé. Listening converts your speech into words; speaking turns her reply into audio. These may use different services. Listening starts when you initiate it. Depending on the supported route and your settings, audio may be processed on your device, by Dutiva’s service or by an explicitly chosen provider. A speech recognizer may receive your audio before the text-based safety check can recognize a crisis. See [where speech goes](#where-speech-goes).

Local June speech is the selected direction, not a released donated-voice promise. A configured server speech route receives reply text to turn into audio; the authorization permit holds a digest rather than the text. The [donor review](../drafts/privacy-june-voice.md) and release evidence remain separate gates. Investissement has no voice. See [Memory and AI](Memory-and-AI.md).

## More technical details

## Contents

- [Where speech goes](#where-speech-goes)
  - [Generated-speech authorization](#generated-speech-authorization)
  - [June on the device](#june-on-the-device)
- [The pieces](#the-pieces)
- [Exact speech: the wire format](#exact-speech-the-wire-format)
- [The player](#the-player)
- [The recorded pack](#the-recorded-pack)
- [Safety replies: the server's mark](#safety-replies-the-servers-mark)
- [Exact lines in the app](#exact-lines-in-the-app)
- [How she says words](#how-she-says-words)
- [Dictation](#dictation)
  - [The ear in a browser](#the-ear-in-a-browser)
- [Read aloud and voice replies](#read-aloud-and-voice-replies)
- [The call](#the-call)
- [Platforms](#platforms)
- [Testing](#testing)

Back to [Home](Home.md). Talking with Mira in Wellness: dictation into
the app's writing fields, her replies read aloud, the voice call, and
the video call (her illustrated figure, lip-synced; [the
plan](../plans/mira-avatar.md), release C1).
[ADR-0047](../adr/0047-ai-speech-autonomy.md) controls where speech is processed and consolidates the speaking contract and approved amendments. The [earlier voice delivery notes](../plans/mira-voice.md) preserve historical decisions and outstanding verification. The founder's
November 21 decision selected local June (Pocket TTS), not deployment
of a June voice server. The server speak interface is implemented but
reserved; native release eligibility, donor permission, recordings and
real-device evidence remain distinct gates. See the preserved
[decision and validation history](../validation/0004-voice-history.md).
Invest has no voice.

## Where speech goes

The core decides, and every app asks it (`voice_listen_route`;
`voice_speak_plan` and `voice_line_source` for speaking):

| Listening, in order | When |
|---|---|
| `device` | The device recognizes the language on the device (Android 12 and later, `createOnDeviceSpeechRecognizer`; in a browser, a speech model in a worker, [below](#the-ear-in-a-browser)). If it cannot start before hearing anything, the app moves to Dutiva's service when that is set up. |
| `server` | Dutiva's own speech service, through Wellness's `portal-voice` (`?action=transcribe&lang=`, a 16 kHz mono WAV). Audio is relayed, never stored. |
| `platform` | The platform's own recognizer, which may send audio to Google or Apple: only when the member has said yes to "Let Mira use services outside Canada" (`cloud_ai_consent`). |
| none | No mic is shown anywhere. |

A `server` transcription body has a hard 25 MiB transport ceiling,
checked from `content-length` when present and again while streaming so
a missing or false length cannot bypass it. Larger input is refused with
413 `audio_too_large` before any upstream call. That ceiling is an
edge-function memory/cost boundary, not the product's recording-length
policy; a dictated phrase is far shorter. A generated-speech JSON envelope
is likewise capped at 16 KiB (enough for the 2,000-character text cap in
UTF-8 plus its small routing fields) and answered 413 `request_too_large`;
larger padding cannot consume edge memory before authorization. A
transcription upstream's JSON is capped at 1 MiB and must parse: oversize or
malformed JSON is a 502 upstream failure, never an unhandled edge exception.

Every `portal-voice` provider base URL — transcription, legacy speech and
the exact-speech engine — must parse exactly, use HTTPS outside loopback,
and carry no credentials, query string or fragment. Plaintext HTTP is
accepted only on loopback for local development and disposable validation.
An invalid base URL is treated as unconfigured, is not advertised by
`action=status`, and is never contacted. Status likewise does not
advertise transcription or legacy speech without its configured key. Permit
issuance uses the same validated provider configuration as consumption, so
an unusable provider produces no permit.

Speaking follows [ADR-0047](../adr/0047-ai-speech-autonomy.md).
Wellness reports facts for the call's language (`SpeakFacts`, built in
`Speech`: the recorded pack's voice when the pack has the language, the
device has a player and the core's recipe check passes
(`voice_pack_voice`: an approved recipe for that voice; none, as the
index ships, means no pack); the voice `portal-voice` speaks the language
in (empty until the service is configured with its voice-engine host and
secrets), asked only when the service says it speaks (`VoiceCaps.tts`)
and the device has a player; a platform voice that needs no network) and the core
gives the call's plan
(`speak_plan`): one voice for the call, and sources by stable names in
the order `recorded` (a line in the app's pack, in the call's voice),
`local` (June on the device: `june-pocket@1`, Pocket TTS; only when installed and the device check passes), `server`
(reserved compatible product source through `portal-voice`, not an
activated June deployment), `platform` (today's `device`),
`captions`. A call in June's voice never falls back to the platform
voice: a line that fails finishes in captions. Per line, `line_source`
picks the first source that can say it; a safety reply plays from the
recording in any call, else the platform voice reads it, else
captions, never a generated voice. A sentence is a safety reply's when
the server marked its reply so
([below](#safety-replies-the-servers-mark)). Without June, as today, her ordinary
lines are the platform voice's, a safety reply in the pack plays from
the recording, and without a platform voice there is no "Read aloud"
and no voice call. The video call still runs wherever there is a way to
listen: with no voice her greeting and replies show as captions alone,
revealed word by word on the clock, her lips moving to a guessed track.
"Read aloud" and voice replies use the platform voice only, so they
show only where the plan speaks with it. C1's `voice_speak_route` is
gone from the core and both bindings: nothing asked it.

| Source | When the plan has it | Lips |
|---|---|---|
| `recorded` | The pack is in the call's voice (`voices_match`) and its recipe is approved; per line, only lines whose key is in the pack. Safety replies: whenever there is such a pack. | Exact |
| `local` | June on the device (`core/dutiva-speech`, behind `local-voice`): chosen only when the voice `june-pocket@1` is installed and the device check (`voice_local_ok`) passes. No server fallback in that call — two engines are two voices. Safety replies: never. | Exact |
| `server` | `portal-voice` has a configured exact-speech voice for the language now (`voices` in its status; independent of the legacy plain-audio `tts` capability), and its voice is the call's. Never for a safety reply. | Exact |
| `platform` | No June: the device has a voice that needs no network. Safety replies: whenever it has one. | Estimated |
| `captions` | Always, last. | Silent |

Nothing is recorded or kept. The member starts every listening; the
microphone is asked for the first time they tap a mic, never at launch.

### Generated-speech authorization

`portal-voice`'s speak routes fail closed without a server-issued,
one-use permit. `mira-chat` first records the exact final non-safety
text as a service-only trusted digest (`portal_voice_trusted_texts`).
Safety, crisis and guard-intervened model text never enter that trust
store; the explicitly fixed server answers used for a legal limit or a
shape-reshaped light turn may, because they are server-authored text
rather than safety fallbacks.
a persisted chat reply's trusted identity is its message id, while an
unpersisted greeting, letter or check-in reflection returns a separate
short-lived `speechTextId`. The member client never supplies text, a
safety classification or a voice to the permit issuer. It names only
that trusted identity and route; `mira-chat` chooses the configured
voice and computes the provider-configuration revision.

The permit (`portal_voice_permits`) binds the member, exact SHA-256
text digest, language, route (`parts` or legacy audio), voice, provider
configuration revision, consent generation, expiry and one-use state.
The tables and RPCs are service-role-only. `portal-voice` recomputes
the digests from the exact bytes and configuration it would dispatch,
consumes the permit atomically once, and rechecks expiry, entitlement,
consent generation and the same exact binding before every sentence of
multipart speech. A replay, altered text, wrong voice/language/route,
changed provider configuration, withdrawal or expired permit is
refused. The digest artifacts never carry text or audio; housekeeping
and erasure remove their metadata.

This is an authorization boundary, not activation of a June voice
server. The native core exposes the two halves separately:
`voice_permit` asks `mira-chat` for the permit bound to a trusted text
identity, then `synthesize_with_permit` sends the exact generated bytes
(markdown included), the permit id and the server-chosen voice to
`portal-voice`. The client never transforms those bytes first:
`portal-voice` checks the raw digest, then applies the shared
spoken-form and sentence pipeline before synthesis. The compatibility
`synthesize` call still sends no permit and fails closed rather than
treating caller-supplied text as trusted. A persisted chat reply's
message id is the native client's trusted identity; untrusted fixed or
device-authored words (the video-call greeting, for example) stay in
captions unless they are recorded or spoken by the platform voice.
Speech-specific consent mapping and any separate
member/device-authored-text policy remain founder/privacy decisions;
transcription is a separate route.

### June on the device

**How her files reach a member's phone** (since 2026-11-21): two
on-demand Google Play asset packs, `june_model` and `june_voice`
(`apps/wellness/android/june_*`, filled by `tool/june_packs.dart`, which
refuses any file that isn't `approved.rs`'s). `JunePacks.kt` in
`dutiva_voice` asks Play for them and reports one state through
`DeviceSpeech.junePacks` / `fetchJune` / `confirmJune` / `removeJune` and
the `junePack` event. The member turns her on in "Mira & your data" →
"Mira's own voice" (`june_setup.dart`): the size, Wi-Fi first (Play's
own dialog allows mobile data), progress, Remove after a confirm. When
the packs are ready, `JuneVoice.located()` hands the engine their paths
(a debug install in `files/june-voice/` still works), `Speech.juneChanged`
loads her, and the screen says what the core decided (`juneSpeaks`):
her voice, getting ready, or "this phone can't run her voice smoothly
right now". **Release builds don't carry the engine yet:** its CPU pins
reach the whole bridge library (measured 2026-11-21: `serde_json` and the
core's day arithmetic among them), so the engine needs a library of its
own, loaded after the CPU check, first (implementation evidence dated 2026-11-21; ADR-0047).

**June in the browser** (since 2026-11-22, within the voice direction now consolidated in ADR-0047): the same engine and rules in a worker. `dutiva-speech`'s
`WebEngine` (feature `web-voice`) is `ptts`'s single-thread loop over
the same model calls, stepped a few frames at a time; it shares the
ending, track and checks (`part.rs`) and the budget gate (`gate.rs`)
with the device engine, and a test holds the two to the same audio
within rounding. `bindings/june-web` carries it through `wasm-bindgen`
(`tool/build_web_june.sh` → `web/june/vendor/`, a Relaxed SIMD build and
a plain SIMD one). `web/june/worker.js` downloads her files once into the
browser's cache (Kyutai's weights from Hugging Face at the pinned
revision, renamed as they load; her three own files from the app,
`tool/june_web.dart`), loads her and speaks. `web/june/page.js`
(`window.dutivaJune`) is the page's half, with a gate of its own so
`fits` answers at once. In Dart, `dutiva_voice`'s `BrowserJune` backs
`DeviceSpeech.junePacks` / `fetchJune` / `removeJune` and `deviceFacts`
in a browser, and `JuneWebVoice` (`june_voice.dart`) is the
`LocalVoicePort`. The same "Mira's own voice" screen offers her, in its
web words (`WellnessJune.…Web`). Measured on the founder's laptop: the
warm-up at 1.31 times real time, a sentence at 1.72.

`apps/wellness/lib/june_voice.dart` holds the app half: `LocalVoicePort`
(the seam tests fake: `speak` → `SpeechPart`s, `cancel`, `tune`), the
real `JuneVoice` (verifies the four files, asks `DeviceSpeech` for
device facts, loads `LocalVoice` through the bridge, warms it once,
and reports `LocalFacts`), and `SpeechDevice.june()`, which returns the
loaded engine and its facts — or nothing when the files, the facts or
the load fail, so the core's plan simply has no local voice.
`Speech` loads June once per session, in the background: load plus
warm-up can take minutes on a slow device, so the route lookup never
waits — until her facts land, `SpeakFacts` reports `localVoice: ''`,
and when they do, the stored plans are re-asked with them. The plan
switches only between calls, never inside one (a call keeps the
speaker its plan gave it). Facts are re-read between calls, the same
way (`refreshLocalFacts`, on resume and at each call's end): a device
that turns on power saver loses `local` at the next call and regains
it when it turns off; the warm-up speed keeps the value the load
measured — only the device's answers are re-read. The OS's memory
pressure (`DeviceSpeech.onMemoryPressure`, Android's `onTrimMemory` —
on Android 14+ it effectively means the app went to the background)
drops the ~1 GB engine through `releaseLocal`: the stored plans lose
her at once, and the `LocalVoice` is `dispose`d deterministically —
at once between calls, or at the call's end while a speaker still
holds it — rather than waiting on the Dart GC finalizer. She never
reloads while the app is in the background (another ~1 GB under the
low-memory killer is how pressure kills); the reload runs on resume or
before the next call. A load in flight when the release lands is a
stale epoch: its result is disposed, never installed, so two engines
are never live at once; a device whose facts no longer pass never
returns.
A call in the background holds the floor for nobody: `CallController`
pauses it (a `speak` already queued ends unfinished without
generating, generation stops through `stop()`, and an open mic closes)
and resumes the mic the machine still wanted when the app returns —
the interrupted line is not returned to. When the plan says `local`, `MiraSpeaker`
hands each sentence to `LocalVoicePort.speak` and plays the returned
`SpeechPart`s through the same player and lip path as a server line; a
failed line finishes in captions, never the server (two engines are
two voices). Sentences reach the engine through a serial queue in the
speaker — at most one `speak` outstanding, in issue order (the
binding's mutex is not FIFO, so ordering cannot rest on it): sentence
n+1's call starts when n's returns — one call at a time, in order. On
a fast device that can run several sentences ahead of the one playing;
generation starts when the previous `speak` returns, not when its
playback begins. `cancel` runs on stop or dispose and ends the turn's
queue, not only the running chunk: it bumps the engine's cancellation
epoch, so a `speak` issued before — however long it waited on the
lock — returns `cancelled` before the model runs. A stopped turn never
leaks into the next: the speaker's queue stamps each call with its
turn epoch and refuses it once `stop` has moved on, while a `say`
after `stop` simply starts a fresh turn. A safety line is refused by the engine even if a broken plan
ever sent one. The engine's warm-up speed excludes the closing pad
(`SpeakOutcome::speed()`), so a slow phone can't pass the device check
on silence.

Endings (`core/dutiva-speech/src/ending.rs`): the generated tail is cut
at `end + FADE_MS` and faded there — the last consonant keeps its full
level (the earlier fade sat on real sound). `track.rs` spreads the
line's words over the sound without the closing pad, each written word
weighted by its spoken form through `reps` (`24/7` is many more
syllables than characters), anchored to the last spoken word's end —
each phone moves with the word its span holds, so a said-longer word
drags its sounds with it. `LocalVoice.tune` adjusts `framesAfterEos`,
sound level, fade and pad on a live engine for the founder's listening
board (You → "June voice (debug)", debug builds only). The method sits
behind the `voice-tuning` Cargo feature — a release build without it
is a no-op — and every value is checked (`bad_tune` on a NaN, a
negative span or an out-of-range number), never panicking in the
sample math. `tool/install_june.dart` puts the asset set on a device —
see [Build and toolchain](Build-and-Toolchain.md).

`local_voice_ok` also requires `cpu_dotprod_fp16`: the engine's
quantized kernels are compiled for arm64 dotprod/FP16 (the x86-64-v2
baseline on x86), so a device without them is refused before the model
loads — the app reports the fact and the core decides. On Android the
check runs on the ABI the process itself runs
(`Build.SUPPORTED_ABIS[0]`), so an x86_64 Chromebook or emulator that
also lists arm64 translation is judged on its x86 flags. The flags
come from `/proc/cpuinfo` — the online cores, not the kernel's
AT_HWCAP set, which is the right list: only online cores can be
scheduled, and the engine could land on any of them, so every online
core's `Features`/`flags` line must carry `asimddp`+`asimdhp` (arm64)
or the x86-64-v2 set (`ssse3`, `sse4_1`, `sse4_2`, `popcnt`, `cx16`,
`lahf_lm`, and SSE3 as `pni` or `sse3`).

The session is primed with a 5,704-slot KV budget — room for 1,000
text tokens (~270 MB at ~48 KB a slot on the 31M checkpoint; measured
`prompt_len` 126, room 5,578, max 1,074 tokens) — so the whole
`MAX_SPEAK_CHARS` char gate fits at real token density. Before the
model runs, `LocalVoicePort.fits` answers whether a line would speak:
`refuse`'s gates and the session's own `prompt_len + tokens +
frame_budget ≤ seq_budget` check on the prepared text — asked through
the `FitGate` the binding holds beside the engine's lock (its own
tokenizer twin and the session's fixed numbers), so it never waits on
a running `speak`. A line `fits` refuses ends in captions, like any
line June can't say — one voice per call, never the platform voice
mid-call (the founder's 2026-11-14 decision); a line that *fails*
finishes in captions too (two engines are two voices). Cancel is
checked once per yielded stream chunk (`SpeechStream`
is a chunk `Iterator` — `ptts` offers no hook inside prefill or per
frame, and adding one is out of reach of the pinned revision).
Measured in WSL on this host **in a release build** against the
cancelled sentence's own profile: prefill + first chunk 511 ms, 204
steady chunks median 37 ms, max 196 ms; a cancel mid-run returned
`cancelled` 220 ms later (~1.1 max chunks; the bound is the in-flight
chunk plus worker handoff). A debug build inflates the same machine
to ~6 s prefill, chunks to ~30 s and an ~11 s cancel — the test's doc
says to run it `--release`, and debug figures read like a regression
that isn't there.

Measured on an x86_64 emulator (`google_apis_ps16k`): model resident
≈ 1 GB native heap, warm-up speed ≈ 0.03–0.06 audio-seconds per
generation second — far under real time, so `local_voice_ok`
correctly declines the device and a call would stay on the server
there. Time from `speak` to the first played sample (x86-64-v2, the
five listening sentences, in order): 69 s, 51 s, 136 s, 57 s, 64 s —
nearly all generation; the player starts as soon as the part lands.
Rebuilt once with `target-cpu=x86-64-v3` on the same emulator (the
host has AVX2): warm-up ≈ 0.05 and the same-sentence first-sound
46 s vs 51 s — within the run-to-run band, so the deficit is the
emulator's translation, not the missing ISA level. Release-profile
`libdutiva_bridge.so` (stripped): arm64 6.1 MB without local-voice,
10.5 MB with; x86_64 6.9 MB / 12.1 MB. The 18 M checkpoint
(`english_18m_2026-10`) cannot load in the pinned engine — its mimi
decoder is asymmetric (`decoder_seanet`, its own transformer), which
`ptts`'s flat `MimiConfig` has no fields for — and in the same
Python harness on this host it runs 4.66× real time vs the shipped
config's 2.26×, so even if it loaded it would land ≈ 0.1× on this
emulator. arm64 device numbers remain the real test.

## The pieces

| Piece | Where | What it does |
|---|---|---|
| The rules | `core/dutiva-core/src/voice.rs` | The listening route and the speaking plan; `spoken_text` (a reply as said aloud: headings, list markers, emphasis, code marks and link targets go) and `next_sentence` (a finished sentence at the front of a streaming reply), both kept in `lipsync.rs` and re-exported here; `wav`; and `voice_caps`, `transcribe`, `synthesize` on the `Core` ([Core](Core-Wellness.md#miras-voice)). |
| The call | `core/dutiva-core/src/call.rs` | The voice call as a state machine with no audio in it: the app reports what happened (`greet`, `heard`, `ear_ended`, `reply_delta` with the server's safety mark, `speech_ended`, `tap`...) and does the actions it gets back (`open_mic`, `send`, `speak` with its `safety`, `keep_awake`...). Its greeting phase (`greeting`) is the video call's opening. Both bindings expose it as `VoiceCall`. |
| Her lips | `core/dutiva-core/src/lipsync.rs` (feature `lipsync`) | `LipsyncLine`: one sentence on her mouth, on the device voice (an estimated track run at the voice's learned pace), silent (captions at reading pace), or exact (`exact`: speech parts' tracks on the player's heard clock, `frame_heard`, each part placed on its own sentence of the line, `place_part`; Wellness's recorded and server lines); the mouth and how far the caption has got, per drawn frame ([Core](Core-Wellness.md#miras-voice)). |
| Exact speech | `core/dutiva-core/src/speech.rs` (feature `voice`) | What every exact source (a recorded line, June on the server, later on the device) hands over: `SpeechPart`s, one per sentence (a version 1 track, 16-bit mono PCM, its sample rate, the voice), read from WAV (`read_wav`) and pulled from a `SpeechStream` fed `portal-voice`'s NDJSON answer or parts made on the device. Voices as data: `june@1` and its recipe (`recipe_problems`, `pack_voice`); `voices_match`. The wire format and its fixtures are below. |
| How she says words | `core/dutiva-core/src/pronounce.rs`, `src/data/pronunciation.json` | `say_as`, respellings and a lexicon, in both languages; exported for the server ([below](#how-she-says-words)). |
| The device | `packages/dutiva_voice` | `DeviceEar` (Android's recognizer), `ServerEar` (the microphone through `record`, a `Vad` to find the end of the phrase, then `transcribe`; a recorder that refuses 16 kHz, as a phone's browser may, is opened at 48 or 44.1 kHz and brought to 16 kHz by `Resampler`; a failure keeps what the platform said in `EarFailed.detail`, which the app offers under "Details" to copy and send, since the mic fails on devices we can't see. Only a microphone that can't start is `unavailable` (the mic stops being offered); a heard phrase the service didn't transcribe is `transcribe`, and one refused for want of cloud AI access is `invite-only` (ADR-0049): both keep the mic), `FallbackEar`, `DeviceVoice` (Android's `TextToSpeech`, local voices only, a Canadian voice first) and `DevicePlayer` (the PCM player, [below](#the-player)). `Voice.say(text, lang, onStart, onWord, onEnd)`: `onWord` reports each word's start from Android's `onRangeStart`. One channel, `ca.dutiva/voice`; `caps` says whether the device has a player. **In a browser** (ADR-0043) there is no channel: `src/browser_speech_web.dart` answers instead. `caps` reports a voice only when the browser has an on-device one for the language (`localService`, so her words never go to a third party's speech service), and one that can be Mira's: she is a woman, so `herVoice` (`dutiva_voice`) ranks a voice known by its name to be a woman's first ("Zira", "Samantha", "… Female"), then one whose name doesn't say, a Canadian one first within each, and never one known to be a man's ("David", "Thomas"): with only those, her words show as captions and a player wherever Web Audio exists; the browser's recognizer is never offered (it sends audio away); the ear on the device is a speech model instead ([below](#the-ear-in-a-browser)). `DeviceVoice` is `speechSynthesis`, word starts from its `boundary` events; `DevicePlayer` is Web Audio, one player for the page, lines in the order they were opened and heard time from the audio clock. Until 2026-11-21 the browser answered nothing, so every web call was captions only and the server's voice was never asked for. |
| Her figure | `packages/dutiva_mira` | `MiraFigure` (a widget whose painters draw through `MiraArtPainter`, driven by the rig: expressions, gestures, poses, views, breath, blinks, the mouth) and `MiraController`; her still art is generated by `tool/gen_mira.dart`. |
| The app | `apps/wellness/lib/voice.dart` | `Speech` (per language: the listening route, the facts and the core's speaking plan, the ear, the platform voice and the player they give, what is being read aloud), `MicButton`, `CallController` (the machine, the ear, her voice and Mira's conversation joined; she speaks through a `MiraSpeaker`), `CallControls` and `CallStrip`. |
| Her voice with her lips | `apps/wellness/lib/mira_speaker.dart` | `MiraSpeaker`: each sentence's source from the core (`line_source`), and a `LipsyncLine` for it: the platform voice's start, words and end, or a recorded or server line's parts through the player and its heard time, or captions; the line's frames go to every figure and the captions. A line ends when its sound does (her lips may stop first); an exact line that fails finishes in captions ([below](#exact-lines-in-the-app)). |
| Her recorded lines | `apps/wellness/assets/voice/`, `lib/voice_pack.dart` | The pack, bundled with the app ([below](#the-recorded-pack)); `VoicePack` reads its index. |
| Her figures and the video call | `apps/wellness/lib/mira_figure.dart`, `video_call_screen.dart` | `CallFigure` (her face on the strip, her figure in the video call), `TabFigure` (on Mira's tab), and `VideoCallScreen` (phone upright, sideways, tablet and laptop layouts). |
| The words | `package:dutiva_l10n/wellness.dart` (`WellnessVoice`) | The web's `voice_*` and `call_*` strings; where the web speaks of the browser or "her window", the app's own words, marked [FR self-authored]. |

## Exact speech: the wire format

`portal-voice?action=speak` answers `application/x-ndjson` for
`format:"parts"` after the permit check above (the June server itself
remains reserved; the core reads this format today, `speech.rs`). One
JSON object per line; each may carry `"v": 1` (another version is
refused); keys the core does not know are ignored.

| Line | Shape | Rules |
|---|---|---|
| A part, one per sentence | `{"v":1,"index":0,"voice":"june@1","track":{...},"wav":"<base64>"}` | `index` counts the text's sentences from 0, as `next_sentence` finds them, in order; `voice` is the call's (and the track's, if it names one); `track` is version 1, its `text` the sentence and its caption indices within that sentence (the core moves them to where the sentence starts in the line, `sentence_starts`), optionally `voice` and `timing` (`model` or `listened`); `wav` is standard base64 of a WAV of 16-bit PCM mono at 8 to 48 kHz, a minute at most. |
| The end, once, last | `{"v":1,"end":true,"parts":2}` | The number of parts sent. Without it the stream was cut short (`truncated`). |
| An error, instead of the rest | `{"v":1,"error":"voice_timeout"}` | A stable code (lower-case letters, digits, `_`); it arrives as `Server(code)` after the parts before it. |

Everything else is refused as `InvalidSpeech` with a code (`wav`,
`encoding`, `rate`, `base64`, `part`, `order`, `voice`, `truncated`).
The server is held to fixtures beside the lip fixtures:
`core/dutiva-core/src/fixtures/speech_tracks.json` (tracks it must
produce, a version 1 track with unknown keys, the stream's expected
parts, and lines the core refuses with their codes),
`speech_stream.ndjson` (two parts and the end line) and
`speech_line.json` (those two parts placed on the one line "Hello
there. Take your time.": where each sentence starts, each part's words
on the line, and the caption revealed in order). `part_line`,
`end_line` and `error_line` in the core write each line.

## The player

`DevicePlayer` (`packages/dutiva_voice`) plays speech parts: 16-bit
little-endian mono PCM and its sample rate (8 to 48 kHz), never a URL
or a file. `open(onStart, onEnd)` starts a line, heard after every line
opened before it; `add(pcm, rate)` queues a part; `complete()` says no
more will come; `cancel()` ends one line; `stop()` ends them all.
`heard` is the seconds of the line that have reached the listener (0
until then, never more than what was given), which an exact line's lips
are drawn from (`frame_heard`).

On Android it is one `AudioTrack` in streaming mode per line (a new one
when a part's rate changes; usage media, content speech), written on a
thread of its own. Every 20 ms the plugin reports `playing` (line, ms):
the track's `getTimestamp` (the frame presented at the output, run on
to now, never past the playback head, so a stale timestamp cannot run
ahead while the track waits for a part), else its playback head less
the output latency where Android tells it (`getLatency`, less the
track's own buffer), else the head. A line's track, rate, frames
written and the time of tracks already played (a part at another rate)
change together under the line's lock, and a report reads them
together, so the heard time never counts a finished track twice.
Between reports the app runs the heard time on by at most 100 ms. At a
line's end (or a change of rate) the track is drained: until its
timestamp says the last frame was heard, or, with no timestamp, until
the playback head has passed the last frame and then the known output
latency; at most the time still to play, that latency and 2 s.
`played` (line, finished) ends a line once. Outside Android and the
browser, `caps` reports no player, so the app reports no pack and no June.
Nothing it plays is written anywhere.

`packages/dutiva_voice/test/browser_speech_test.dart` is part of the full
gates and runs five checks in real Chrome: browser capabilities refuse the
platform recognizer while allowing the model-backed on-device ear for
English, ordered playback, cancellation, stop and invalid input. It uses
silence-level PCM: it proves the browser queue/callback behaviour, not
audible output, phone microphones, browser voices or the real speech model.

Audio focus is held only while a line is open (`FocusLedger`, pure
Kotlin, JVM-tested): the first utterance or player line asks for
`AUDIOFOCUS_GAIN_TRANSIENT`, concurrent lines don't re-ask, and the
last line's end — or a stop — gives it back, so the member's podcast
or music resumes between her sentences rather than after the engine
dies. A refused request opens no line. On `AUDIOFOCUS_LOSS` and
`LOSS_TRANSIENT` every sound stops (a phone call, another app's media);
`LOSS_TRANSIENT_CAN_DUCK` keeps playing — since Android 8 the system
ducks her under a chime itself. Focus lost mid-line clears the open
set, and a stale completion callback from a pre-loss sound can never
release the focus a newer sound holds. The ledger's callers are three
threads (main, the TTS binder, the player writer), so its methods are
`synchronized` — confining to main was rejected: `opened` needs its
answer synchronously and the section is a few integer writes.

## The recorded pack

The pack is the product's own asset, bundled with Wellness at
`apps/wellness/assets/voice/` (not in `packages/dutiva_mira`), read by
`VoicePack` (`lib/voice_pack.dart`). Its `index.json` (version 1) names
the voice that recorded it (`voice`, `june@1`), its recipe once one is
approved (`recipe`, a `VoiceRecipe`; `null` until then), and its lines:
each with `key` (the caption it says, as the catalogue writes it; the
core matches keys by `line_key`), `lang`, `safety` (one of her fixed
safety replies), `track` (a version 1 speech track) and `audio` (a WAV
of 16-bit mono PCM, relative to the folder; a subfolder is also listed
under the app's pubspec assets). The core reads the WAV and checks the
voice (`SpeechStream.push_wav`).

No line is recorded yet: the index ships with `lines: []`, so the app
reports no pack. The prototype's 44 English lines (`june.json` and an
mp3) are not in this repo, and are not the product's lines anyway: the
greeting and her safety replies are to be recorded in both languages
from the `Msg` catalogue once the listening test approves June
([the plan](../plans/mira-avatar.md)). The index's `safety` flag says
which lines are her fixed safety replies; it is data for the recording
work, not how a reply is known to be one (the server's mark, below).
The app reports the pack's voice only when the core's recipe check
passes (`voice_pack_voice(voice, recipe)`: the recipe parses, names the
pack's voice, is sound and is approved); the index ships with
`recipe: null`, so the pack reports no voice and plays nothing, even
once lines are added, until a recipe is approved. A caption is matched
to a pack line by the core's `line_key` (`lipsync_line_key`), never by
the app's own spacing rule.

## Safety replies: the server's mark

A safety reply is never given to June or any generated voice (ADR-0047). Which reply is one is the server's to say, and the mark
travels with the reply:

1. **The wire.** `mira-chat`'s `delta` and `replace` events may carry
   `"safety": true`: `{"type":"delta","text":"...","safety":true}`. Only
   `true` counts; absent (or anything else) is not a mark, and the reply
   is handled as before. The core's parser reads it into `MiraEvent`'s
   `safety` (both bindings).
2. **The call.** The app passes it to `reply_delta(turn, text, safety)`.
   The call keeps the mark for the rest of the reply: every sentence
   said from the marked piece on, including words that were waiting for
   the sentence to end, comes out as `speak` with `safety: true`, however
   the server words or splits the reply. Her greeting is never one.
3. **The line.** The speaker asks `line_source` with `is_safety` from
   the `speak` action, for every sentence of the reply: the recording
   when the sentence is in an approved pack (any call's voice), else the
   platform voice, else captions; never the server or a device engine.
   The app builds no plan of its own for it.

**The server's half.** `mira-chat`'s `safetyMark`
(`supabase/functions/mira-chat/safety.ts`) marks the stream:
`"safety": true` on every `delta` of a crisis turn (`detectCrisis` on
the member's words, decided before the model answers) and on the final
`replace` when the reply is a safety reply (`stream.ts`). Every model
chat reply finishes with one `replace` carrying the exact persisted
bytes; progressive `delta`s render and feed sentence-at-a-time
device/platform speech. In an exact product-server call,
`restart`/`replace` rewrite the buffered reply
before it is spoken, because the permit must bind the final filed
artifact. In unbuffered device/platform speech the call keeps its
existing sentence-at-a-time behavior.

The same `detectCrisis` also runs in the core now (`safety.rs`,
ADR-0047), a pure rule over `src/data/crisis.json` whose
recall set is checked against the server's answers. The app asks it
before the network, so a crisis turn never waits; online, the server's
mark above still wins. `tool/gen_crisis.dart` exports the data for the
server to load in its own round. A crisis turn the vault held unsent
([Core](Core-Wellness.md#mira)) streams through the same `send_turn` on its
resend, so its reply carries the mark the same way — and the app
re-runs the local check on the resend too.

## Exact lines in the app

A `recorded` line's parts come from the pack (`recordedSpeech`: its
track and WAV into a `SpeechStream` in the pack's voice); a `server`
line's from `portal-voice` (`serverSpeech`: the exact generated bytes
under a one-use permit in the call's voice; the answer's wire chunks feed
a `SpeechStream` as they arrive, so the first sentence need not wait for
the last one to synthesize, and the stream is then pulled).
Stopping the speaker, disposing it, or failing an exact line cancels its
`SpeechParts`: a server stream's subscription is cancelled, which closes the
native stream and, in a browser, signals the worker transport's generic
`request` kind so the fetch aborts rather than downloading speech nobody will
hear. The speaker pulls parts as they are ready (`next_part`, asynchronous:
the core measures each off the UI isolate; one pull at a time per
line), gives them to the player, and adds each to the exact line once
the line is heard, at its start on the line's heard clock (the parts
before it) plus its `skew`, with its `index`, so the core places it on
its own sentence.
Platform lines go to the platform voice's own queue behind each other;
an exact line goes to the player at its turn, so the two never sound
at once.

One voice per call: a line that fails finishes in captions (its sound
stops, and the rest of its caption runs silently; what was said stays
said), never in another voice. Its end then reports the failure
(`finished: false`), so the call stops the rest of that reply and shows
its note, "Her voice couldn't play" (`no-voice`), once the mic reopens;
the next reply asks `line_source` again. A line fails when:

- nothing is heard within 3 s of its turn (`soundDeadline`), which
  covers the server's time to answer;
- the player has played all it was given and the next part has not
  come within 0.8 s (`partGrace`);
- its parts cannot be had: the core refuses one (`invalid_speech`), the
  server stops with an error or cannot be reached, the pack has no file
  for it, or the player ends it unheard.

The platform voice's pace is learned only from a line it spoke, per
language, and is left alone by an exact or silent line under the voice
direction consolidated in ADR-0047.

## How she says words

Pronunciation is the core's data, in English and French
(`core/dutiva-core/src/data/pronunciation.json`, `pronounce.rs`):
**say as** (written forms said in words, such as `9-8-8`: every voice
is given the said form, captions keep the written one), **respellings**
(words a generated voice gets wrong, spelled as said, given to June
only) and a **lexicon** (words with their sounds in IPA, for a track
builder). `dart run tool/gen_pronunciation.dart` writes the export the
server reads, per language (`core/dutiva-core/export/pronunciation.json`;
`--check` fails when it is out of date). No espeak-ng anywhere: it is
GPLv3, and the lexicon is written by hand. The French entries are
self-authored, and "Mira" (`Meera`, `ˈmiːɹə`; French as written,
`miʁa`) awaits the founder's ear.

## Dictation

A mic sits in the check-in note, the journal page and Mira's composer.
What is heard joins what was written; tapping again stops. A blocked
microphone, silence and an unreachable service each say so in a line.
In a browser the phrase is recognized on the device once the model is
there ([The ear in a browser](#the-ear-in-a-browser)).

### The ear in a browser

Since 2026-11-21 the web app listens on the device, phones first: a
small speech model runs in a worker (`apps/wellness/web/ear/worker.js`,
Transformers.js 4.3.2 on ONNX Runtime Web's plain CPU build, WebAssembly
with SIMD on one thread: with two or four, loading Whisper stalled for
good in Chrome).

| Language | Model | Download, once |
|---|---|---|
| English | Moonshine tiny (`onnx-community/moonshine-tiny-ONNX`, 27M parameters, 8-bit) | about 28 MB |
| French | Whisper tiny (`onnx-community/whisper-tiny`, 39M parameters, 8-bit) | about 41 MB |

Measured in Chrome on a laptop, warm, under the live site's headers
(2026-11-21): a 4-second English phrase in 0.24 s, a 6-second French one
in 1.5 s, each word for word; switching language reloads the model in
about 1 s. Whisper base heard the French as well but took 3.8 s (a
phone is two to three times slower), and French Moonshine
(`moonshine-tiny-fr-ONNX`) stopped after the first word. Not yet timed
on a phone.

- **What goes where:** the microphone and the voice detector are
  `ServerEar`'s; the finished phrase (16 kHz floats) goes to the worker,
  never to a server. Only the model files are fetched, from Hugging
  Face, and kept in the browser's cache (`transformers-cache`). One model
  is in memory at a time.
- **The rule, `LocalFirst` (`dutiva_voice`):** a model already on the
  device hears the phrase. The first time, the model downloads as the
  mic opens and the phrase goes to Dutiva's service meanwhile; if the
  service can't take it (down, or invite-only), the phrase waits for the
  model. A model that fails falls back to the service. A browser asking
  to save data (`navigator.connection.saveData`) downloads only when
  nothing else could listen.
- **What the member sees:** a ring around the mic while the model
  downloads, and once a visit `WellnessVoice.preparing` ("a one-time
  download. After that, what you say is recognized on the device").
- **Who gets it:** `caps` reports `onDeviceEar` for English and French
  where the browser has WebAssembly, module workers and the Cache API,
  and reports at least 2 GB of memory (or none); the core's route is
  then `device` (`modelEar` in `dutiva_voice`, through
  `SpeechDevice.ear`).
- **Serving it:** the runtime (`ear/vendor/`, 15 MB, git-ignored) comes
  from `tool/fetch_web_ear.sh wellness` (pinned versions, `npm pack`
  checks integrity, nothing runs at install) before `flutter build web`.
  The service worker leaves `ear/` to the browser's HTTP cache, never
  precached (so a new build of the app doesn't fetch it again); Transformers.js's own `blob:` copy of the runtime is off
  (`useWasmCache = false`), since the site runs only its own scripts.

## Read aloud and voice replies

"Read aloud" under each of her replies reads it with the device's
voice; tapping again stops. "Voice replies" on You (this device, off
until turned on) reads each new reply as it arrives.

## The call

From the phone in Mira's app bar. The strip takes the composer's place
until the member ends the call, and keeps the screen on while it lasts
(`wakelock_plus`, during calls only). Her face sits beside the strip's
title, and the 9-8-8 notice under its controls; "See Mira" opens the
same call as the video call.

The **video call** starts from the camera button beside the phone (it
needs only a way to listen). She is full screen, with the call's title,
"your camera stays off", the 9-8-8 notice and Back above her, and her
caption and the controls below (beside her when sideways or wide). It
opens with her greeting: the screen stays on from the start, the mic
opens once she has said it, and a tap cuts it short (never while
muted). Back returns to the strip and the call goes on; End ends it. The
member's camera is never opened.

With no voice on the device the strip is titled "Call in captions" and
says she replies in captions. Each time the mic opens the line reads
"Opening the mic…" until the ear reports `EarReady` (any permission
prompt answered, the recognizer started), and only then "Listening".
An engine that failed to start is asked again on the next call and
when the app returns to the foreground.

- **Open mic** (the default): she listens; a pause of 2.2 s sends what
  was heard as a normal message in the conversation.
- **Tap-to-talk:** tap the call, talk, tap again to send.
- **She speaks after the reply is final** when June is the product
  server's voice: a permit binds the whole final reply and its trusted
  message id, so the call buffers the streamed words and speaks the
  whole reply once `done` arrives rather than authorizing an unverified
  prefix. Member-owned `own@1` speech, recordings and platform voices
  are outside that product-server permit boundary and keep their
  existing per-sentence behavior. The conversation shows the reply as
  it streams. Tapping while she speaks interrupts her; the mic opens
  again when she finishes.
- **Mute** stops listening at once; nothing heard is kept.
- **Notes:** a blocked mic, silence twice, an unreachable service, no
  reply within 75 s, or a voice that would not play. Tapping the call
  tries again.
- **Ending** stops listening, speaking and the reply, lets the screen
  sleep again, and puts back what the member had written before.

## Platforms

Android today, and the browser (its own ear, [above](#the-ear-in-a-browser),
and June, [above](#june-on-the-device)).
Elsewhere `DeviceSpeech.caps` reports nothing, so the app offers
Dutiva's service where it is set up, or no voice at all. iOS
(`SFSpeechRecognizer` with on-device recognition, `AVSpeechSynthesizer`)
waits for a Mac.

## Testing

The routes, the speaking plan and its safety rule, the safety mark (on
the wire and through the call), spoken text, sentences and where they
start, WAV in and out, speech parts and the stream (against the
fixtures, the two-sentence line included), voice ids and recipes (the
pack's recipe check), pronunciation, the call machine (its greeting
included) and her lips (the exact line included) are Rust tests in
`dutiva-core`; the call's first turn, its greeting and a lip line run
from Kotlin and Swift against the real core, and also the speaking
plan, the safety mark on a call, the recipe check, the fixture stream
and exact lines of one and two sentences (the Swift ones written
against the generated API, not yet run). `dutiva_voice` tests the voice detector, the fallback, `LocalFirst`
(`local_first_test.dart`) and the
channel (`onWord` and the player included). `dutiva_mira` tests the rig against goldens
recorded from the prototype, and the figure at phone and laptop sizes,
both rooms, under reduced motion. The Wellness widget tests drive
dictation, read aloud, voice replies, a call and the video call over a
scripted ear, voice, player, speech parts and lip line
(`test/fake_speech.dart`; June's voice through the fake core's server
voice), `test/mira_speaker_test.dart` the speaker on its own (each
source, the deadlines and the failure they report, the safety rule
with and without a recording, and the pace), and
`test/voice_pack_test.dart` the pack's index over a tiny fixture, at
phone and laptop sizes, in English and French, light and dark
([Testing](Testing.md)).

# Plan: Mira's voice in the native Wellness app

**Status:** implemented_in_part. Decisions answered by the founder
(2026-11-11), each as proposed: (1) on the device, then Dutiva's own speech
service, the
platform's cloud recognizer only with "services outside Canada" on,
otherwise no voice; (2) two releases, A then B; (3) in a call she
speaks sentence by sentence as the reply streams; (4) the screen stays
on during a call, and only then; (5) Wellness only for now. Both
releases built on Android (2026-11-12, [Mira's voice](../wiki/Voice.md));
not yet checked on a device; the service's voice is not played, and iOS
waits for a Mac.
**Next review:** Before claiming real-device or iOS support, or activating an external speech path; the current AI decision and Voice page control.
**Source:** the web app's voice, as its own wiki describes it
(`docs/wiki/Voice.md` in the Wellness repo, built 2026-10-23 to 10-30),
its `src/lib/speech.ts`, `useCallSession.ts`, `CallOverlay.tsx`,
`MicButton.tsx`, and the `portal-voice` edge function.

## How to read this plan

This is the earlier voice-port plan, retained as a supporting delivery reference rather than an independent current execution track. It describes the intended listening, reading and call experience and records the November decisions. Use [current voice behavior](../wiki/Voice.md) and [ADR-0047](../adr/0047-ai-speech-autonomy.md) for subsequent amendments and limits; historical service plans do not authorize activation.

## More technical details

## What the web has, and what this plan brings over

The web's voice is not a separate system. It is the ordinary
conversation with Mira, with speech at both ends:

| Piece | On the web | Native, in this plan |
|---|---|---|
| **Dictation** | A mic button beside the check-in note, a journal page and Mira's composer. Speech lands in the field; the member reads it and saves. Voice never submits on its own. | Same, in the same three places. |
| **Read aloud** | A speaker button on each Mira reply. | Same. |
| **Voice replies** | A toggle in the composer: each new reply is spoken once. | Same. |
| **A voice call** | A call strip docked in Mira's panel: listening, thinking, speaking, listening. Open mic by default, tap-to-talk for noisy rooms, mute, end. Tapping the call interrupts her. Every turn is a normal message in the thread. | Same, in the Mira tab, with the platform's own feel. |
| **Where the speech is processed** | The browser's recognizer and voices first; otherwise `portal-voice` relays to Dutiva's own speech-to-text (`judge.dutiva.ca`). Audio is relayed, never stored. Text-to-speech on the server is not configured. | **The device first, on the device only** (decision 1), then `portal-voice`. |

What stays out, as on the web: video, a face or avatar (since planned
in [Mira's face](mira-avatar.md)), the member's camera, call recording (the transcript in the thread is the only
record), a wake word or a call that starts by itself, speaker
selection, and more than two people.

## Decisions for you

The requests below are the original November proposals; the decisions were answered on November 11 as recorded above. Do not reopen them as current unanswered questions. Subsequent amendments in ADR-0047 and the current Voice page control.

1. **Where the member's voice is processed.** A phone's built-in
   recognizer often sends audio to Google or Apple. That is a disclosure
   outside Canada, of health-adjacent words, under Law 25. The web's
   Chrome recognizer does this today. I propose a stricter rule for the
   native app:
   - **On the device only, by default.** Android 13 and later can
     recognize speech on the device; iOS can too, where it has the
     language. The voices that speak replies are on-device on both.
   - **Otherwise `portal-voice`,** Dutiva's own speech-to-text, when the
     server has it configured (it does today for listening, not for
     speaking).
   - **The platform's cloud recognizer only with "Let Mira use services
     outside Canada" on** (Your data). It is already off by default.
   - **Otherwise no voice,** and no dead buttons: the controls are absent,
     as on the web.

   **I need:** yes to this order, or a different one. It goes into a
   short ADR-0047 so it holds for every Dutiva app.

2. **Two releases or one.** I propose:
   - **A: dictation, read aloud and voice replies.** Smaller, useful on
     its own, and it proves the speech layer on real devices.
   - **B: the call,** on top of A.

   **I need:** two releases, or both together.

3. **Speaking while she thinks.** The native core already receives
   Mira's reply as it streams; the web waits for the whole reply. In a
   call, the native app could start speaking at the end of her first
   sentence, which cuts the silence after each turn by seconds. The words
   and the record are the same either way. I propose it for release B,
   behind the rule that a sentence is spoken only once it is complete.
   **I need:** yes, or keep the web's whole-reply wait.

4. **Keeping the screen on during a call.** The system would otherwise
   lock the phone mid-call, which locks the app (app lock) and ends the
   call. I propose keeping the screen awake while a call is live, and
   only then (one small, current plugin, `wakelock_plus`). **I need:**
   yes or no.

5. **Invest.** This plan is Wellness only. The speech layer goes in a
   shared package so Invest (Tally) could use it later; nothing in Invest
   changes now. **I need:** confirmation that Invest stays out.

## The shape of it

Following the platform's rules (`AGENTS.md`): the core holds the rules,
a shared package holds the device's ears and voice, and each app draws
its own screens.

### 1. The core (`dutiva-core`, both bindings)

- **`mira::spoken_text(markdown) -> String`**: the web's `plainText`,
  so she reads the words and never the markers ("asterisk asterisk").
  Headings, list markers, bold, italics, code and link targets go; the
  words stay. Every spoken path passes through it.
- **`call.rs`**: the call as a state machine, with no audio in it. It
  takes events (heard words, a final phrase, silence, a reply streaming
  or arrived, speech started or ended, a tap, mute, quiet mode, an ear
  or voice failure, a tick of the clock). It answers with the call's
  state and what the app must do next (open or close the mic, send this
  turn, speak this, stop speaking, show this note). This is the web's
  `useCallSession`, ported so its rules are tested once and shared:
  - the turn order: listening, thinking, speaking, listening;
  - the silence watchdog (about 2.2 s after the last heard word), and an
    unfinished phrase still counting as the turn;
  - every wait bounded: a reply missing after the deadline is a
    `no-reply` note (the web uses 30 s, above its model timeout);
  - two kinds of note: about the member's ear (`denied`, `no-speech`,
    `unavailable`), which park the call until a tap, and about her turn
    (`no-reply`, `no-voice`), shown once the mic has reopened;
  - a member's interruption (a tap, ending the call) is never a note;
  - mute is true silence: a phrase caught as the mute lands is dropped,
    never sent;
  - a failure followed by its "ended" signal does not reopen the mic,
    so a broken recognizer cannot loop;
  - with decision 3, the sentence boundaries she may start speaking at.
- **Voice over `portal-voice`** (on the `Remote` trait, like Mira's
  other calls): `voice_caps() -> { stt, tts }`,
  `transcribe(wav, lang) -> String`, `synthesize(text, lang) -> bytes`
  (for when the server gains a voice). Each is bounded, and none is
  stored.
- **`media::wav(pcm16, sample_rate) -> bytes`**: the web's `blobToWav`;
  Dutiva's speech-to-text rejects anything else.
- **Tests:** the state machine against the web's 30 call tests, ported
  one by one; `spoken_text` against the web's examples; the voice calls
  against the fake server. Both bindings, and the Swift and Kotlin
  checks, so a watch could drive a call later.

### 2. A shared package, `packages/dutiva_voice`

The device's ear and voice behind two small Dart interfaces, as
`dutiva_carry` is for the share sheet:

- **`Ear`**: listen for one phrase, report heard words as they come and
  the final phrase, and fail with `denied`, `no-speech` or `unavailable`.
  Two implementations:
  - the platform's recognizer, on-device only unless consent allows
    otherwise (`speech_to_text`);
  - record and send to `portal-voice` (`record` for the microphone, the
    core's `wav` and `transcribe`), with the web's voice detection for
    open mic: speech starts at three times an adaptive noise floor,
    ends after about 0.9 s of silence, and anything under 250 ms is
    dropped.
- **`Voice`**: speak a text and say whether it finished or was cut
  short; stop. The platform's on-device voices (`flutter_tts`), `en-CA`
  and `fr-CA`, choosing a local voice; `portal-voice` when the server
  has one.
- **Capabilities, once per session:** what this device can do, under
  the consent rule. The apps show a control only where it works.
- **Fakes** for widget tests: an ear that hears a script, a voice that
  finishes or is interrupted on cue.

Plugins, each at its current stable when added, with why: speech
recognition (`speech_to_text`), on-device voices (`flutter_tts`), the
microphone for the server path (`record`), and decision 4's
`wakelock_plus`. Before adding each, check its platforms and that it
offers on-device recognition and local voices; replace any that does
not.

### 3. The Wellness app

- **Dictation:** a mic button beside the check-in note, the journal page
  and Mira's composer. Tap to talk, a pause or a tap ends it, the words
  land in the field, and the member saves or sends. A denied microphone
  gets one honest line, never a dead button.
- **Read aloud:** a speaker on each of Mira's replies; tapping again
  stops.
- **Voice replies:** a toggle by the composer; each new reply is spoken
  once.
- **The call (release B):** "Start a voice call" in the Mira tab opens a
  call strip at the top of the conversation. The thread keeps showing
  turns as they land, and the composer stays live, as on the web. The
  strip has:
  - a presence chip, the one place to tap: interrupt her, take a turn
    in tap-to-talk, retry a parked mic;
  - the state line ("Listening…", "Mira's thinking…", "Mira's
    speaking"), read to screen readers as it changes;
  - what she heard of this turn;
  - open mic or tap-to-talk, mute, and end call.

  Native feel: haptics on start, end and each turn; Enter and Space tap
  and Escape ends on a keyboard; the system's audio focus (other apps'
  sound pauses during the call and resumes after); a Bluetooth headset
  works as any call app's does. Leaving the Mira tab or the app ends the
  call, as closing the web's panel does.
- **Half-duplex in v1:** the mic is closed while she speaks, so her
  voice through the speaker never becomes a false turn; tapping her
  interrupts. Voice barge-in (the web's echo-cancelled path) waits until
  it can be tested on real phones.
- **The record:** each turn is a normal message, with the same consent,
  search, export and erasure as a typed one. Proposals she makes
  mid-call wait in the thread; nothing asks the member to decide while
  talking.

### 4. Words

The web's `voice_*` and `call_*` strings (about 30), ported to
`WellnessMira` with their French, plus a few native-only ones
(`[FR self-authored]`, so they join the French review list). Both
products' copy rules apply.

### 5. Platforms

| Platform | Listening | Speaking | Notes |
|---|---|---|---|
| Android 13+ | On the device | On the device | The first target; tested on the emulator and a real phone |
| Android 8 to 12 | `portal-voice`, or the cloud recognizer with consent | On the device | On-device recognition is not offered before 13 |
| iOS | On the device, where the language is installed | On the device | Prepared (`NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription`); built and tested only once there is a Mac |
| Chromebooks and Googlebook | As Android | As Android | Keyboard shortcuts matter here |
| Linux | `portal-voice` only | None until the server has a voice | No speech plugin covers Linux; controls appear only where they work |

Android also needs `RECORD_AUDIO` and a `<queries>` entry for the
recognition service in the manifest. The permission is asked the first
time the member taps a mic, never at launch.

## The order of work

1. **ADR-0047,** on where voice is processed, and the
   decisions above recorded.
2. **Core:** `spoken_text`, `wav`, the voice calls, `call.rs` with the
   web's tests ported; both bindings; the Swift and Kotlin checks.
3. **`dutiva_voice`:** the interfaces, the platform and server
   implementations, capabilities, fakes.
4. **Release A:** dictation in three places, read aloud, voice replies;
   strings; widget tests at phone and laptop sizes, both languages, both
   themes; the emulator with the host microphone.
5. **Release B:** the call strip over `call.rs`; streaming speech if
   decision 3 is yes; the wake lock if decision 4 is yes; widget tests
   driving whole calls with the fakes; the emulator.
6. **Docs:** a Voice page in the wiki, and the Core, Bindings, Wellness
   app, Testing and Roadmap pages; the French review list regenerates.
7. **On a real phone,** before calling either release done: on-device
   recognition in English and French, the voices, a Bluetooth headset,
   another app's music pausing and resuming, the screen staying on, the
   app lock on return.

Each release is its own commit (or a few), with every check in
`AGENTS.md` passing.

## Risks, and what I would do about each

| Risk | What to do |
|---|---|
| **On-device recognition is missing** (older Android, no language pack, the emulator) | Capabilities say so, the server path takes over where configured, otherwise the controls are absent. The emulator may not have it; the real-phone pass is required. |
| **Android's recognizer beeps** each time it starts listening, which an open-mic call does every turn | Use the on-device recognizer's quiet start where the system allows it. Otherwise default calls to tap-to-talk on Android and say why. Decide on a real phone. |
| **French Canadian voices vary** by device | Pick a local `fr-CA` voice, else `fr-FR`, else the system default, and say in the strip which language she speaks. |
| **Her voice re-triggers the mic** through the speaker | Half-duplex in v1; barge-in only after testing echo cancellation on real phones. |
| **Battery and heat** during long calls | No continuous recording outside a turn; the wake lock only while a call is live; nothing runs when the tab is left. |
| **Law 25 and the stores' privacy labels** | ADR-0047, and one line for the privacy notices ("speech is processed on your device, or by Dutiva's own service; never stored") reviewed with the separate-accounts draft. The stores' privacy labels updated to match. |
| **A crisis said aloud** | The same as typed: each turn goes through `mira-chat`, whose guards and 9-8-8 handling apply. The call strip keeps the standing disclaimer in view. |

## Rough size

Between the two releases, about the size of the journal and record work,
plus the real-phone pass:
- the core state machine and its ported tests are the largest piece;
- the speech package is next;
- the screens are mostly the web's, redrawn.

## What I need from you

Historical request retained for context; these five answers were recorded in the status above. Remaining release and device evidence is a separate obligation.

Your answers to decisions 1 to 5. With them, I write ADR-0047 and start
on step 2.

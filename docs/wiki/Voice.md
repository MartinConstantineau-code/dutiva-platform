# Mira's voice

Back to [Home](Home.md). Talking with Mira in Wellness: dictation into
the app's writing fields, her replies read aloud, and the voice call.
[ADR-0003](../adr/0003-voice-processing.md) decides where speech is
processed; [the plan](../plans/mira-voice.md) holds the founder's five
decisions. Invest has no voice.

## Where speech goes

The core decides, and every app asks it (`voice_listen_route`,
`voice_speak_route`):

| Listening, in order | When |
|---|---|
| `device` | The device recognizes the language on the device (Android 12 and later, `createOnDeviceSpeechRecognizer`). If it cannot start before hearing anything, the app moves to Dutiva's service when that is set up. |
| `server` | Dutiva's own speech service, through Wellness's `portal-voice` (`?action=transcribe&lang=`, a 16 kHz mono WAV). Audio is relayed, never stored. |
| `platform` | The platform's own recognizer, which may send audio to Google or Apple: only when the member has said yes to "Let Mira use services outside Canada" (`cloud_ai_consent`). |
| none | No mic is shown anywhere. |

Speaking uses a voice installed on the device, never one that needs the
network (`device`). The service's voice (`portal-voice?action=speak`,
`synthesize`) is in the core but not played yet: the service has no
voice configured, so without a device voice there is no "Read aloud"
and no call.

Nothing is recorded or kept. The member starts every listening; the
microphone is asked for the first time they tap a mic, never at launch.

## The pieces

| Piece | Where | What it does |
|---|---|---|
| The rules | `core/dutiva-core/src/voice.rs` | The two routes; `spoken_text` (a reply as said aloud: headings, list markers, emphasis, code marks and link targets go); `next_sentence` (a finished sentence at the front of a streaming reply); `wav`; and `voice_caps`, `transcribe`, `synthesize` on the `Core` ([Core](Core.md#miras-voice)). |
| The call | `core/dutiva-core/src/call.rs` | The voice call as a state machine with no audio in it: the app reports what happened (`heard`, `ear_ended`, `reply_delta`, `speech_ended`, `tap`...) and does the actions it gets back (`open_mic`, `send`, `speak`, `keep_awake`...). Both bindings expose it as `VoiceCall`. |
| The device | `packages/dutiva_voice` | `DeviceEar` (Android's recognizer), `ServerEar` (the microphone through `record`, a `Vad` to find the end of the phrase, then `transcribe`), `FallbackEar`, and `DeviceVoice` (Android's `TextToSpeech`, local voices only, a Canadian voice first). One channel, `ca.dutiva/voice`. |
| The app | `apps/wellness/lib/voice.dart` | `Speech` (the routes per language, the ear and voice they give, what is being read aloud), `MicButton`, `CallController` (the machine, the ear, her voice and Mira's conversation joined) and `CallStrip`. |
| The words | `package:dutiva_l10n/wellness.dart` (`WellnessVoice`) | The web's `voice_*` and `call_*` strings; where the web speaks of the browser or "her window", the app's own words, marked [FR self-authored]. |

## Dictation

A mic sits in the check-in note, the journal page and Mira's composer.
What is heard joins what was written; tapping again stops. A blocked
microphone, silence and an unreachable service each say so in a line.

## Read aloud and voice replies

"Read aloud" under each of her replies reads it with the device's
voice; tapping again stops. "Voice replies" on You (this device, off
until turned on) reads each new reply as it arrives.

## The call

From the phone in Mira's app bar. The strip takes the composer's place
until the member ends the call, and keeps the screen on while it lasts
(`wakelock_plus`, during calls only).

- **Open mic** (the default): she listens; a pause of 2.2 s sends what
  was heard as a normal message in the conversation.
- **Tap-to-talk:** tap the call, talk, tap again to send.
- **She speaks sentence by sentence** as her reply streams, and the
  conversation shows the reply as usual. Tapping while she speaks
  interrupts her; the mic opens again when she finishes.
- **Mute** stops listening at once; nothing heard is kept.
- **Notes:** a blocked mic, silence twice, an unreachable service, no
  reply within 75 s, or a voice that would not play. Tapping the call
  tries again.
- **Ending** stops listening, speaking and the reply, lets the screen
  sleep again, and puts back what the member had written before.

## Platforms

Android today. Elsewhere `DeviceSpeech.caps` reports nothing, so the app
offers Dutiva's service where it is set up, or no voice at all. iOS
(`SFSpeechRecognizer` with on-device recognition, `AVSpeechSynthesizer`)
waits for a Mac.

## Testing

The routes, spoken text, sentences, WAV and the call machine are Rust
tests in `dutiva-core`; the call's first turn runs from Kotlin and Swift
against the real core. `dutiva_voice` tests the voice detector, the
fallback and the channel. The Wellness widget tests drive dictation,
read aloud, voice replies and a call over a scripted ear and voice
(`test/fake_speech.dart`) at phone and laptop sizes, in English and
French, light and dark ([Testing](Testing.md)).

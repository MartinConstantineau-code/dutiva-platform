# dutiva_voice

Mira's ear and voice on the device, as
[ADR-0003](../../docs/adr/0003-voice-processing.md) decides. The rules
are the core's: which route to use (`voice_listen_route`,
`voice_speak_route`), what is said aloud (`voice_spoken_text`), and the
voice call (`VoiceCall`). This package only listens and speaks.

```dart
// Listening, after the core chose the route.
final ear = switch (route) {
  'device' => FallbackEar(DeviceEar(onDevice: true), ServerEar(core.transcribe)),
  'server' => ServerEar(core.transcribe),
  'platform' => DeviceEar(onDevice: false), // only with the member's consent
  _ => null, // no mic is shown
};
await ear?.open('fr', (event) { /* Heard, EarEnded, EarFailed */ });

// Speaking: a voice installed on the device, never a network one.
await DeviceVoice().say(core.spokenText(reply), 'fr', onEnd: (finished) {});
```

- **`DeviceEar`** is Android's recognizer: on the device (API 31+), or
  the platform's own, which may send audio away and so needs consent.
- **`ServerEar`** records 16-bit mono PCM at 16 kHz with `record`, finds
  the end of the phrase with `Vad`, and hands the phrase to the
  product's own speech service. Nothing is written to disk.
- **`FallbackEar`** moves from the first ear to the second only when the
  first cannot listen before it heard anything; a refused microphone is
  the member's answer and is never moved past.
- **`DeviceVoice`** uses only voices that need no network.

The microphone is asked for the first time the member taps a mic, never
at launch. Android only for now; elsewhere `DeviceSpeech.caps` reports
nothing, so the app offers the server ear or no mic at all.

# dutiva_voice

Mira's ear, voice and player on the device, as
[ADR-0003](../../docs/archive/adr/0003-voice-processing.md) and
[ADR-0004](../../docs/archive/adr/0004-voice-sources.md) decide. The rules are
the core's: where to listen (`voice_listen_route`), where to speak
(`voice_speak_plan`, `voice_line_source`), what is said aloud
(`voice_spoken_text`), and the voice call (`VoiceCall`). This package
only listens, speaks and plays.

```dart
// Listening, after the core chose the route.
final ear = switch (route) {
  'device' => FallbackEar(DeviceEar(onDevice: true), ServerEar(core.transcribe)),
  'server' => ServerEar(core.transcribe),
  'platform' => DeviceEar(onDevice: false), // only with the member's consent
  _ => null, // no mic is shown
};
await ear?.open('fr', (event) { /* EarReady, Heard, EarEnded, EarFailed */ });

// Speaking: a voice installed on the device, never a network one.
await DeviceVoice().say(core.spokenText(reply), 'fr', onEnd: (finished) {});

// Speaking with Mira's lips: the core's `LipsyncLine` says what the voice
// is given, and is told when the voice starts, reaches a word, and ends.
// `now()` is seconds on the app's one Stopwatch, read as each call arrives.
await DeviceVoice().say(
  line.spokenForm(),
  'fr',
  onStart: () => line.onVoiceStart(wall: now()),
  onWord: (start) => line.onWord(spokenIndex: start, wall: now()), // UTF-16, into the text given
  onEnd: (finished) => line.onVoiceEnd(wall: now(), finished: finished),
);

// Exact speech (a recorded line, June from the server): the core's speech
// parts, PCM and a sample rate, through the player; her lips follow the
// heard time. Only where `caps` says the device has a player.
final out = DevicePlayer().open(onStart: () {}, onEnd: (finished) {});
out.add(part.pcm, part.sampleRate); // one per part, in order
out.complete(); // no more parts: it ends once they have been heard
final frame = exactLine.frameHeard(heard: out.heard); // each drawn frame
```

- **`DeviceEar`** is Android's recognizer: on the device (API 31+), or
  the platform's own, which may send audio away and so needs consent.
- **`ServerEar`** records 16-bit mono PCM at 16 kHz with `record`, finds
  the end of the phrase with `Vad`, and hands the phrase to the
  product's own speech service. Nothing is written to disk.
- **`FallbackEar`** moves from the first ear to the second only when the
  first cannot listen before it heard anything; a refused microphone is
  the member's answer and is never moved past.
- **`DeviceVoice`** uses only voices that need no network. Where the
  engine can tell (Android 8, API 26, and up, through `onRangeStart`),
  `onWord` gets the start of each word as the voice reaches it, a UTF-16
  index into the text it was given; the app times it on arrival. Before
  API 26, or with an engine that sends no ranges, no word comes, and the
  core times the lips by pace alone.
- **`DevicePlayer`** plays speech parts: 16-bit little-endian mono PCM
  and its sample rate (8 to 48 kHz), never a URL. A line's parts play
  one after another, lines in the order they were opened; `heard` is the
  seconds of the line that have reached the listener (Android's
  `AudioTrack` in streaming mode: its timestamps, else its playback head
  less the output latency where Android tells it; reported every 20 ms
  and run on between reports by at most 100 ms). `cancel` ends one line,
  `stop` every line, unfinished. `DeviceCaps.player` says whether the
  device has one: Android does; elsewhere there is none.

The microphone is asked for the first time the member taps a mic, never
at launch. Android only for now; elsewhere `DeviceSpeech.caps` reports
nothing, so the app offers the server ear or no mic at all, and plays no
exact speech. Nothing here writes audio anywhere.

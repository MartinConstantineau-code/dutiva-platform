// June on the device (ADR-0004's local voice): the checked files in
// app-private storage, loaded through the bridge's LocalVoice once per
// run, her warm-up measured, and the device's facts for the core's
// speak_plan — the app reports, the core decides.
//
// Nothing synthesized is stored, logged or cached: a part lives in
// memory until the player has played it. The files arrive through Google
// Play's on-demand packs (the member turns her on, june_setup.dart), or
// through tool/install_june.dart in debug builds; the engine hash-checks
// them against approved.rs before it loads.

import 'dart:io';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

/// What the speaker needs of the on-device engine — fakeable in tests.
abstract interface class LocalVoicePort {
  /// One sentence in, one part out. The binding runs generation off the
  /// UI isolate; [safety] is the server's mark (a marked line is refused
  /// before the model runs).
  Future<SpeechPart> speak({
    required String sentence,
    required String lang,
    required int index,
    required bool safety,
  });

  /// Ends the running line (its next chunk fails cancelled).
  void cancel();

  /// Whether the sentence fits the session's primed KV budget — the
  /// engine's own check (token count plus the frames it may generate,
  /// against the prompt's headroom reserve), answered outside the
  /// engine's lock so it never waits on a running line. `false` ends
  /// the line in captions, like any line June can't say — asked up
  /// front, never a mid-call `model` failure.
  bool fits(String sentence);

  /// Frees the engine (~1 GB loaded) at once, not when the GC gets to
  /// it. Called only once no speaker holds the port.
  void dispose();

  /// Listening-test tuning — the debug screen changes the ending's
  /// numbers without rebuilding.
  void tune({
    required int framesAfterEos,
    required int soundLevel,
    required double fadeMs,
    required double padMs,
  });
}

/// A loaded local engine and the facts the plan reports.
typedef LoadedLocal = (LocalVoicePort port, LocalFacts facts);

/// The facts the plan reports from the device's answers: [device] plus
/// the warm-up speed measured at load (not re-measured between calls).
LocalFacts localFactsOf(DeviceFacts device, double warmupSpeed) => LocalFacts(
  freeMemMb: device.freeMemMb,
  abi64: device.abi64,
  powerSaver: device.powerSaver,
  thermal: device.thermal,
  warmupSpeed: warmupSpeed,
  cpuDotprodFp16: device.cpuDotprodFp16,
);

/// June installed on this device, voice and measurements.
class JuneVoice implements LocalVoicePort {
  JuneVoice._(this._voice, this.facts);

  final LocalVoice _voice;

  /// The facts the plan reports: the device's, plus the warm-up speed
  /// measured once when she loaded.
  final LocalFacts facts;

  /// The voice files the engine's `approved.rs` expects, under the app's
  /// private files dir.
  static const files = [
    'config.json',
    'model.safetensors',
    'tokenizer.json',
    'june-pocket.safetensors',
  ];

  /// Where `install_june` put her, if it did.
  static Future<Directory> dir() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/june-voice');

  /// Where each of her four files is: Play's packs once delivered, else
  /// a debug install; null when she is not on the device (hashes are the
  /// engine's check at load — this only says she is worth asking for).
  static Future<Map<String, String>?> located() async {
    final packs = await DeviceSpeech.instance.junePacks();
    if (packs.ready) return packs.paths;
    // A browser has her files from its own download, or not at all.
    if (kIsWeb) return null;
    final d = await dir();
    final out = <String, String>{};
    for (final f in files) {
      final file = File('${d.path}/$f');
      if (!await file.exists()) return null;
      out[f] = file.path;
    }
    return out;
  }

  /// Whether she is on the device at all.
  static Future<bool> installed() async => await located() != null;

  /// Loads her and runs the one warm-up of the run; null when she is not
  /// installed, the device reports no facts, or the engine refuses.
  static Future<LoadedLocal?> tryLoad() async {
    if (browserJune case final web?) return JuneWebVoice.tryLoad(web);
    try {
      final at = await located();
      if (at == null) return null;
      final device = await DeviceSpeech.instance.deviceFacts();
      // The facts are read before the engine ever loads: a CPU without
      // the pinned instructions runs no model — its kernels would
      // fault, and the plan's own check refuses it anyway.
      if (device == null || !device.cpuDotprodFp16) return null;
      final voice = await LocalVoice.load(
        assets: LocalVoiceAssets(
          voiceId: 'june-pocket@1',
          config: at['config.json']!,
          weights: at['model.safetensors']!,
          tokenizer: at['tokenizer.json']!,
          voice: at['june-pocket.safetensors']!,
        ),
      );
      final speed = await voice.warmup();
      final facts = localFactsOf(device, speed);
      return (JuneVoice._(voice, facts), facts);
    } on Object {
      return null; // no engine, no facts, refused assets: the plan hears ''
    }
  }

  @override
  Future<SpeechPart> speak({
    required String sentence,
    required String lang,
    required int index,
    required bool safety,
  }) => _voice.speak(sentence: sentence, lang: lang, index: index, safety: safety);

  @override
  void cancel() => _voice.cancel();

  @override
  bool fits(String sentence) => _voice.fits(sentence: sentence);

  /// The binding's `RustOpaque.dispose` drops the Arc — the Rust object
  /// (the loaded model and its KV buffers) frees at once, in caller
  /// order, instead of whenever the GC finalizer runs.
  @override
  void dispose() => _voice.dispose();

  @override
  void tune({
    required int framesAfterEos,
    required int soundLevel,
    required double fadeMs,
    required double padMs,
  }) => _voice.tune(
    framesAfterEos: framesAfterEos,
    soundLevel: soundLevel,
    fadeMs: fadeMs,
    padMs: padMs,
  );
}

/// June in a browser (ADR-0004, the web's parity): the same engine and
/// rules as on a device, built for WebAssembly and run in a worker
/// (`dutiva_voice`'s [BrowserJune]). The warm-up's speed is measured the
/// same way, and the core's plan decides from it, as on a phone.
class JuneWebVoice implements LocalVoicePort {
  JuneWebVoice._(this._june, this.facts);

  final BrowserJune _june;

  /// The facts the plan reports: the browser's, plus the warm-up speed.
  final LocalFacts facts;

  /// Loads her where her files are in this browser; null otherwise, or
  /// when the engine refuses them.
  static Future<LoadedLocal?> tryLoad(BrowserJune june) async {
    try {
      if (!(await june.state()).ready) return null;
      final speed = await june.load();
      if (speed == null) return null;
      final facts = localFactsOf(june.facts(), speed);
      return (JuneWebVoice._(june, facts), facts);
    } on Object {
      return null;
    }
  }

  @override
  Future<SpeechPart> speak({
    required String sentence,
    required String lang,
    required int index,
    required bool safety,
  }) async {
    final p = await _june.speak(sentence: sentence, lang: lang, index: index, safety: safety);
    return SpeechPart(
      index: p.index,
      voice: p.voice,
      track: p.track,
      pcm: p.pcm,
      sampleRate: p.sampleRate,
      skew: p.skew,
    );
  }

  @override
  void cancel() => _june.stop();

  @override
  bool fits(String sentence) => _june.fits(sentence);

  @override
  void dispose() => _june.dispose();

  /// The listening-test tuning is a device debug build's; a browser
  /// speaks the approved ending.
  @override
  void tune({
    required int framesAfterEos,
    required int soundLevel,
    required double fadeMs,
    required double padMs,
  }) {}
}

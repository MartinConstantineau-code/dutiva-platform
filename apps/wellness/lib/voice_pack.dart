// Mira's recorded lines (ADR-0004, decision 8): the product's own voice
// pack, bundled with the app under `assets/voice/`, outside the figure's
// package. Its index names the voice that recorded it (`june@1`, whose
// recipe it carries once the listening test approves one) and, per line,
// its language, its key (the caption it says; the core matches keys by
// `line_key`), whether it is one of her fixed safety replies, its speech
// track (version 1) and its audio (a WAV of 16-bit mono PCM, which the
// core reads). This file only reads the index and fetches a line's bytes;
// whether the pack's voice may be reported (an approved recipe for it,
// `pack_voice`), whether a line plays and how (`line_source`,
// `SpeechStream`), and how a caption matches a line (`line_key`) are the
// core's.
//
// Nothing here is member audio: the pack is a product file, kept in the
// app's own assets, never shared with another Dutiva app (ADR-0002).

import 'dart:convert';

import 'package:flutter/services.dart';

/// Where the pack's index sits in the app's assets.
const voicePackIndex = 'assets/voice/index.json';

/// One recorded line.
class PackLine {
  const PackLine({
    required this.key,
    required this.lang,
    required this.track,
    required this.audio,
    this.safety = false,
  });

  /// The caption it says, as the catalogue writes it.
  final String key;

  /// `en` or `fr`.
  final String lang;

  /// One of her fixed safety replies: never given to a generated voice.
  final bool safety;

  /// Its speech track (version 1), as JSON.
  final String track;

  /// Its WAV file, relative to the index.
  final String audio;
}

/// The app's recorded pack: its voice and its lines.
class VoicePack {
  VoicePack({
    this.voice = '',
    this.recipe,
    this.lines = const [],
    Future<Uint8List> Function(String path)? load,
  }) : _load = load ?? _none;

  /// No pack: no line is recorded.
  static final empty = VoicePack();

  /// The voice that recorded it (`june@1`); empty when none.
  final String voice;

  /// Its voice's recipe as JSON, once one is approved; null until then.
  final String? recipe;

  final List<PackLine> lines;
  final Future<Uint8List> Function(String path) _load;

  static Future<Uint8List> _none(String path) => Future.error(StateError('no pack'));

  /// Reads an index ([json]); [load] fetches a line's audio by its path
  /// relative to the index. An index that cannot be read is no pack.
  static VoicePack parse(String json, {Future<Uint8List> Function(String path)? load}) {
    try {
      final m = jsonDecode(json) as Map<String, Object?>;
      if ((m['v'] ?? 1) != 1) return empty;
      final lines = <PackLine>[];
      for (final l in (m['lines'] as List<Object?>? ?? const [])) {
        final e = l! as Map<String, Object?>;
        final key = e['key'];
        final lang = e['lang'];
        final audio = e['audio'];
        final track = e['track'];
        if (key is! String || lang is! String || audio is! String || track is! Map) continue;
        lines.add(
          PackLine(
            key: key,
            lang: lang,
            safety: e['safety'] == true,
            track: jsonEncode(track),
            audio: audio,
          ),
        );
      }
      final recipe = m['recipe'];
      return VoicePack(
        voice: m['voice'] as String? ?? '',
        recipe: recipe is Map ? jsonEncode(recipe) : null,
        lines: lines,
        load: load,
      );
    } on Object {
      return empty;
    }
  }

  /// The pack bundled with the app ([voicePackIndex]); no pack when it is
  /// missing or cannot be read.
  static Future<VoicePack> load(AssetBundle bundle) async {
    try {
      final index = await bundle.loadString(voicePackIndex, cache: false);
      const base = 'assets/voice/';
      return parse(
        index,
        load: (path) async => (await bundle.load('$base$path')).buffer.asUint8List(),
      );
    } on Object {
      return empty;
    }
  }

  /// The voice the pack names where it has lines in [lang]; else empty.
  /// The app reports it only through the core's recipe check
  /// (`CorePort.voicePackVoice`).
  String voiceFor(String lang) => lines.any((l) => l.lang == lang) ? voice : '';

  /// The keys of its lines in [lang] (the core's `pack_keys`).
  List<String> keys(String lang) => [
    for (final l in lines)
      if (l.lang == lang) l.key,
  ];

  /// The keys of its safety replies in [lang].
  List<String> safetyKeys(String lang) => [
    for (final l in lines)
      if (l.lang == lang && l.safety) l.key,
  ];

  /// The line whose key is [caption]'s by [key] (the core's `line_key`).
  /// The core decides that a caption is in the pack; this only finds its
  /// file, and a line it cannot find finishes in captions.
  PackLine? line(String lang, String caption, {required String Function(String) key}) {
    final want = key(caption);
    for (final l in lines) {
      if (l.lang == lang && key(l.key) == want) return l;
    }
    return null;
  }

  /// A line's WAV file.
  Future<Uint8List> audio(PackLine line) => _load(line.audio);
}

// A model on this device for Tally (ADR-0015): the platform's own (Gemini
// Nano through AICore, Apple Foundation Models) or a downloaded Gemma.
// The engines are the app's platform plugins, never the core's
// (ADR-0005): the core builds the turn (`tallyLocalTurn`: Tally's rules,
// the portfolio's context, the conversation; a crisis turn has none) and
// files the reply (`tallyLocalAnswer`); an engine only runs the model in
// between.

import 'package:dutiva_bridge/dutiva_bridge.dart';

/// One way to run a model on this device.
abstract interface class TallyDeviceEngine {
  /// Its name for the settings screen (`Gemini Nano`, `Gemma`…).
  String get name;

  /// Whether it can answer on this device now.
  Future<bool> available();

  /// The model's reply to [lines] (`system` first, the holder's words
  /// last).
  Future<String> answer(List<ChatLine> lines);
}

/// The engines this build carries, best first. None yet: the platform
/// plugins land in the plan's next phase (docs/plans/invest-tally-local.md).
List<TallyDeviceEngine> deviceEngines() => const [];

/// The first engine that can answer here, if any.
Future<TallyDeviceEngine?> firstAvailable(List<TallyDeviceEngine> engines) async {
  for (final e in engines) {
    if (await e.available()) return e;
  }
  return null;
}

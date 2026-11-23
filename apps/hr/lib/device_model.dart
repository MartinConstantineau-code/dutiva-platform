// A model on this device for the Advisor (ADR-0021): the platform's own
// (Gemini Nano, Apple's, Chrome's built-in model) first, then Gemma,
// downloaded once on the member's say with its size shown first. The
// engines are the `dutiva_device_ai` package's (ADR-0018, decision 3),
// never the core's: the core builds the turn (`advisorLocalTurn`: the
// Advisor's rules, the conversation, the words; a crisis turn has none)
// and files the reply (`advisorLocalAnswer`). As Invest's Tally does.

import 'package:dutiva_device_ai/dutiva_device_ai.dart' as ai;

import 'core_port.dart';

/// One way to run a model on this device.
abstract interface class DeviceEngine {
  /// Its name for the screen.
  String get name;

  /// Whether it can answer on this device now.
  Future<bool> available();

  /// The model's reply to [lines] (`system` first, the words last).
  Future<String> answer(List<HrChatLine> lines, {required String lang});
}

({String system, String prompt}) _flat(List<HrChatLine> lines) =>
    ai.flatten([for (final l in lines) (role: l.role, content: l.content)]);

/// The platform's own model.
class BuiltInEngine implements DeviceEngine {
  const BuiltInEngine();

  @override
  String get name => 'built-in';

  @override
  Future<bool> available() async => (await ai.deviceAiStatus()).builtIn == 'available';

  @override
  Future<String> answer(List<HrChatLine> lines, {required String lang}) {
    final f = _flat(lines);
    return ai.askBuiltIn(system: f.system, prompt: f.prompt, lang: lang);
  }
}

/// Gemma, once its file is on this device.
class GemmaEngine implements DeviceEngine {
  const GemmaEngine([this.model = ai.GemmaModel.gemma4E2B]);
  final ai.GemmaModel model;

  @override
  String get name => model.name;

  @override
  Future<bool> available() async => (await ai.deviceAiStatus()).gemma && await ai.gemmaReady(model);

  @override
  Future<String> answer(List<HrChatLine> lines, {required String lang}) {
    final f = _flat(lines);
    return ai.askGemma(model, system: f.system, prompt: f.prompt);
  }
}

/// What this device can do, for the settings screen and the chat.
abstract interface class DeviceModels {
  /// The first engine that can answer here, if any.
  Future<DeviceEngine?> ready();
  Future<ai.DeviceAiStatus> status();
  ai.GemmaModel get gemma;
  Future<bool> gemmaReady();
  Future<void> prepareBuiltIn();

  /// Progress 0 to 1.
  Stream<double> downloadGemma();
  Future<void> removeGemma();
}

/// The real one, over `dutiva_device_ai`.
class PlatformDeviceModels implements DeviceModels {
  const PlatformDeviceModels();

  static const _engines = <DeviceEngine>[BuiltInEngine(), GemmaEngine()];

  @override
  Future<DeviceEngine?> ready() async {
    for (final e in _engines) {
      if (await e.available()) return e;
    }
    return null;
  }

  @override
  ai.GemmaModel get gemma => ai.GemmaModel.gemma4E2B;
  @override
  Future<ai.DeviceAiStatus> status() => ai.deviceAiStatus();
  @override
  Future<bool> gemmaReady() => ai.gemmaReady(gemma);
  @override
  Future<void> prepareBuiltIn() => ai.prepareBuiltIn();
  @override
  Stream<double> downloadGemma() => ai.downloadGemma(gemma);
  @override
  Future<void> removeGemma() => ai.removeGemma(gemma);
}

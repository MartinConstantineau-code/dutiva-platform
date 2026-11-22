// A model on this device for Tally (ADR-0015): the platform's own (Gemini
// Nano through AICore, Apple Foundation Models, Chrome's built-in model)
// first, then Gemma, downloaded once. The engines are the
// `dutiva_device_ai` package's platform code, never the core's (ADR-0005):
// the core builds the turn (`tallyLocalTurn`: Tally's rules, the
// portfolio's context, the conversation; a crisis turn has none) and files
// the reply (`tallyLocalAnswer`); an engine only runs the model between.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' as ai;

/// One way to run a model on this device.
abstract interface class TallyDeviceEngine {
  /// Its name for the settings screen (`Gemini Nano`, `Gemma 4 E2B`…).
  String get name;

  /// Whether it can answer on this device now.
  Future<bool> available();

  /// The model's reply to [lines] (`system` first, the holder's words
  /// last), in [lang].
  Future<String> answer(List<ChatLine> lines, {required String lang});
}

/// The first engine that can answer here, if any.
Future<TallyDeviceEngine?> firstAvailable(List<TallyDeviceEngine> engines) async {
  for (final e in engines) {
    if (await e.available()) return e;
  }
  return null;
}

({String system, String prompt}) _flat(List<ChatLine> lines) =>
    ai.flatten([for (final l in lines) (role: l.role, content: l.content)]);

/// The platform's own model.
class BuiltInEngine implements TallyDeviceEngine {
  const BuiltInEngine();

  @override
  String get name => 'built-in';

  @override
  Future<bool> available() async => (await ai.deviceAiStatus()).builtIn == 'available';

  @override
  Future<String> answer(List<ChatLine> lines, {required String lang}) {
    final f = _flat(lines);
    return ai.askBuiltIn(system: f.system, prompt: f.prompt, lang: lang);
  }
}

/// Gemma, once its file is on this device.
class GemmaEngine implements TallyDeviceEngine {
  const GemmaEngine([this.model = ai.GemmaModel.gemma4E2B]);
  final ai.GemmaModel model;

  @override
  String get name => model.name;

  @override
  Future<bool> available() async => (await ai.deviceAiStatus()).gemma && await ai.gemmaReady(model);

  @override
  Future<String> answer(List<ChatLine> lines, {required String lang}) {
    final f = _flat(lines);
    return ai.askGemma(model, system: f.system, prompt: f.prompt);
  }
}

/// The engines this build carries, the platform's own first.
const deviceEngines = <TallyDeviceEngine>[BuiltInEngine(), GemmaEngine()];

/// Setting up a model on this device, for the settings screen: what the
/// device has, fetching the platform's model, Gemma's download.
abstract interface class DeviceSetup {
  ai.GemmaModel get gemma;
  Future<ai.DeviceAiStatus> status();
  Future<bool> gemmaReady();
  Future<void> prepareBuiltIn();

  /// Progress 0 to 1. [token]: the holder's own Hugging Face access token.
  Stream<double> downloadGemma({String? token});
  Future<void> removeGemma();
}

/// The real one, over `dutiva_device_ai`.
class PlatformDeviceSetup implements DeviceSetup {
  const PlatformDeviceSetup([this.gemma = ai.GemmaModel.gemma4E2B]);

  @override
  final ai.GemmaModel gemma;
  @override
  Future<ai.DeviceAiStatus> status() => ai.deviceAiStatus();
  @override
  Future<bool> gemmaReady() => ai.gemmaReady(gemma);
  @override
  Future<void> prepareBuiltIn() => ai.prepareBuiltIn();
  @override
  Stream<double> downloadGemma({String? token}) => ai.downloadGemma(gemma, token: token);
  @override
  Future<void> removeGemma() => ai.removeGemma(gemma);
}

/// A device with no model at all (tests, previews).
class NoDeviceSetup implements DeviceSetup {
  const NoDeviceSetup();

  @override
  ai.GemmaModel get gemma => ai.GemmaModel.gemma4E2B;
  @override
  Future<ai.DeviceAiStatus> status() async => ai.DeviceAiStatus.none;
  @override
  Future<bool> gemmaReady() async => false;
  @override
  Future<void> prepareBuiltIn() async {}
  @override
  Stream<double> downloadGemma({String? token}) => const Stream.empty();
  @override
  Future<void> removeGemma() async {}
}

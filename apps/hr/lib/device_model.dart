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

  /// The same answer, piece by piece as the model writes it.
  Stream<String> stream(List<HrChatLine> lines, {required String lang});
}

/// The device's model, whichever answers here: the platform's own when it
/// is available, else Gemma once its file is here (`dutiva_device_ai`
/// decides, as for Mira and Tally).
class DeviceAiEngine implements DeviceEngine {
  const DeviceAiEngine(this._ai, this.name);
  final ai.DeviceAi _ai;

  @override
  final String name;

  @override
  Future<bool> available() => _ai.ready();

  @override
  Future<String> answer(List<HrChatLine> lines, {required String lang}) =>
      stream(lines, lang: lang).join();

  @override
  Stream<String> stream(List<HrChatLine> lines, {required String lang}) =>
      _ai.reply([for (final l in lines) (role: l.role, content: l.content)], lang: lang);
}

/// What this device can do, for the settings screen and the chat.
abstract interface class DeviceModels implements ai.DeviceSetupPort {
  /// The first engine that can answer here, if any.
  Future<DeviceEngine?> ready();
  @override
  Future<ai.DeviceAiStatus> status();
  @override
  ai.GemmaModel get gemma;
  @override
  Future<bool> gemmaReady();
  @override
  Future<void> prepareBuiltIn();

  /// Progress 0 to 1.
  @override
  Stream<double> downloadGemma();
  Future<void> removeGemma();
}

/// The real one, over `dutiva_device_ai`.
class PlatformDeviceModels implements DeviceModels {
  const PlatformDeviceModels([this._ai = const ai.PlatformDeviceAi()]);
  final ai.DeviceAi _ai;

  @override
  Future<DeviceEngine?> ready() async {
    if (!await _ai.ready()) return null;
    final s = await _ai.status();
    return DeviceAiEngine(_ai, s.builtIn == 'available' ? 'built-in' : gemma.name);
  }

  @override
  ai.GemmaModel get gemma => ai.GemmaModel.gemma4E2B;
  @override
  Future<ai.DeviceAiStatus> status() => _ai.status();
  @override
  Future<bool> gemmaReady() async => (await _ai.gemmaState()).ready;
  @override
  Future<void> prepareBuiltIn() => _ai.prepareBuiltIn();

  @override
  Stream<double> downloadGemma() async* {
    final first = await _ai.downloadGemma();
    var s = first;
    if (s.moving) {
      await for (final next in _ai.gemmaUpdates) {
        s = next;
        if (s.total > 0) yield s.done / s.total;
        if (!s.moving) break;
      }
    }
    if (!s.ready) throw StateError(s.why ?? s.state);
    yield 1;
  }

  @override
  Future<void> removeGemma() => _ai.removeGemma();

  /// Readies the model that will answer (the setup card calls it on
  /// opening and on coming back).
  Future<void> warmUp() => _ai.warmUp();
}

/// The warm-up for [m] when it is this device's own (none in tests).
Future<void> Function()? warmUpOf(DeviceModels m) => m is PlatformDeviceModels ? m.warmUp : null;

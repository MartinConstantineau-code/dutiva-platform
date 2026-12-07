// What an app holds: one model on this device, faked in tests. The
// platform's own model first, Gemma as the fallback (ADR-0018 amended,
// 2026-11-22). It holds no rule: the core builds every turn (after its
// crisis check) and files the whole reply.

import 'dart:async';

import 'package:flutter/services.dart' show PlatformException;

import 'device_ai_io.dart' if (dart.library.js_interop) 'device_ai_web.dart' as platform;
import 'device_ai_types.dart';
import 'embedding_models.dart';
import 'quick_reply.dart';

/// An address the app names for Gemma's files instead of Hugging Face
/// (none: Hugging Face). The file is checked by its hash either way.
void setGemmaMirror(String? mirror) => platform.setGemmaMirror(mirror);

/// A model on this device, as an app's assistant uses it.
abstract interface class DeviceAi {
  /// What this device can run now.
  Future<DeviceAiStatus> status();

  /// Has the platform fetch its own model.
  Future<void> prepareBuiltIn();

  /// Where Gemma's file stands; [gemmaUpdates] while it moves.
  Future<GemmaState> gemmaState();
  Stream<GemmaState> get gemmaUpdates;

  /// Starts Gemma's download; [token]: the person's own Hugging Face
  /// access, sent only to Hugging Face.
  Future<GemmaState> downloadGemma({bool wifiOnly = true, String? token});

  /// Stops a download, or removes Gemma's file.
  Future<GemmaState> removeGemma();

  /// The person's shared-store switch (ADR-0030), on by default; and
  /// turning it on or off: off, this app neither offers its model files
  /// nor reads a peer's.
  Future<bool> modelsSharing();
  Future<GemmaState> setModelsSharing(bool on);

  /// Memory retrieval's embedding model package (ADR-0030).
  EmbeddingModels get embeddings;

  /// Gemma's size here, shown before the download.
  int get gemmaBytes;

  /// Whether the download can wait for Wi-Fi here.
  bool get wifiChoice;

  /// Whether a model here can answer now.
  Future<bool> ready();

  /// The reply to [lines] as the engine writes it: the platform's model
  /// when it is available, else Gemma once it is here. Cancelling the
  /// subscription stops it there. An error `device_unavailable` when no
  /// model can answer.
  Stream<String> reply(List<DeviceLine> lines, {required String lang, double temperature = 0.7});
}

/// The device's own, over the platform's code.
class PlatformDeviceAi implements DeviceAi {
  const PlatformDeviceAi();

  @override
  Future<DeviceAiStatus> status() => platform.deviceAiStatus();
  @override
  Future<void> prepareBuiltIn() => platform.prepareBuiltIn();
  @override
  Future<GemmaState> gemmaState() => platform.gemmaState();
  @override
  Stream<GemmaState> get gemmaUpdates => platform.gemmaUpdates;
  @override
  Future<GemmaState> downloadGemma({bool wifiOnly = true, String? token}) =>
      platform.downloadGemma(wifiOnly: wifiOnly, token: token);
  @override
  Future<GemmaState> removeGemma() => platform.removeGemma();
  @override
  Future<bool> modelsSharing() => platform.modelsSharing();
  @override
  Future<GemmaState> setModelsSharing(bool on) => platform.setModelsSharing(on);
  @override
  EmbeddingModels get embeddings => embeddingModels();
  @override
  int get gemmaBytes => platform.gemmaBytes(GemmaModel.gemma4E2B);
  @override
  bool get wifiChoice => platform.gemmaWifiChoice;

  Future<String?> _engine() async {
    final s = await status();
    if (s.builtIn == 'available') return 'builtIn';
    if (s.gemma && (await gemmaState()).ready) return 'gemma';
    return null;
  }

  @override
  Future<bool> ready() async => await _engine() != null;

  /// Readies the model that will answer, before the first turn: on
  /// opening an assistant and on coming back to the app.
  Future<void> warmUp() => platform.warmUp();

  @override
  Stream<String> reply(
    List<DeviceLine> lines, {
    required String lang,
    double temperature = 0.7,
  }) async* {
    // A greeting, a thank-you or a goodbye needs no model: answered at
    // once, and filed by the core like any reply.
    final quick = quickReply(lines, lang);
    if (quick != null) {
      yield quick;
      return;
    }
    switch (await _engine()) {
      case 'builtIn':
        var said = false;
        try {
          await for (final piece in platform.streamBuiltIn(lines, lang: lang)) {
            said = true;
            yield piece;
          }
        } on PlatformException catch (e) {
          // The platform's model ran out of its daily share (AICore's
          // quota): Gemma answers instead when its file is here.
          if (!said && e.code == 'quota' && (await gemmaState()).ready) {
            yield* platform.streamGemma(lines, temperature: temperature);
            return;
          }
          throw StateError(switch (e.code) {
            'background' => 'device_background',
            'quota' => 'device_quota',
            'busy' => 'device_busy',
            _ => 'device_unavailable',
          });
        }
      case 'gemma':
        yield* platform.streamGemma(lines, temperature: temperature);
      default:
        throw StateError('device_unavailable');
    }
  }
}

/// Readies a device's model when it is the platform's; a stand-in in
/// tests has nothing to warm.
extension DeviceAiWarmUp on DeviceAi {
  Future<void> warmUp() async {
    final self = this;
    if (self is PlatformDeviceAi) await self.warmUp();
  }
}

/// A device with no model at all (tests, previews, a desktop build).
class NoDeviceAi implements DeviceAi {
  const NoDeviceAi();

  @override
  Future<DeviceAiStatus> status() async => DeviceAiStatus.none;
  @override
  Future<void> prepareBuiltIn() async {}
  @override
  Future<GemmaState> gemmaState() async => GemmaState.unsupported;
  @override
  Stream<GemmaState> get gemmaUpdates => const Stream.empty();
  @override
  Future<GemmaState> downloadGemma({bool wifiOnly = true, String? token}) async =>
      GemmaState.unsupported;
  @override
  Future<GemmaState> removeGemma() async => GemmaState.unsupported;
  @override
  Future<bool> modelsSharing() async => true;
  @override
  Future<GemmaState> setModelsSharing(bool on) async => GemmaState.unsupported;
  @override
  EmbeddingModels get embeddings => const UnsupportedEmbeddingModels();
  @override
  int get gemmaBytes => GemmaModel.gemma4E2B.deviceBytes;
  @override
  bool get wifiChoice => false;
  @override
  Future<bool> ready() async => false;
  @override
  Stream<String> reply(List<DeviceLine> lines, {required String lang, double temperature = 0.7}) =>
      Stream.error(StateError('device_unavailable'));
}

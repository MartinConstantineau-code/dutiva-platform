// A phone or desktop: the platform code answers over a method channel
// and streams a turn's words over an event channel (Android: ML Kit and
// LiteRT-LM; iOS: Foundation Models). A platform without it (a desktop
// build) has no model on the device.

import 'dart:async';

import 'package:flutter/services.dart';

import 'device_ai_types.dart';
import 'model_store.dart';

const _channel = MethodChannel('dutiva_device_ai');
const _generate = EventChannel('dutiva_device_ai/generate');

/// This app's shared store on a desktop build (ADR-0030); null on
/// Android (its plugin holds the store) and iOS (none until the App
/// Group). A desktop has no model plugin yet: the store is what a
/// desktop model's download will check first, and it keeps the
/// sharing flag meanwhile.
ModelStore? _store;
ModelStore get _models => _store ??= modelStore();

String? _mirror;
final _updates = StreamController<GemmaState>.broadcast();
var _listening = false;

/// An address the app names for Gemma's files instead of Hugging Face
/// (none: Hugging Face).
void setGemmaMirror(String? mirror) => _mirror = mirror;

/// Whether the download can wait for Wi-Fi here (a phone can; a browser
/// can't tell).
const gemmaWifiChoice = true;

/// Gemma's file size here.
int gemmaBytes(GemmaModel m) => m.deviceBytes;

Future<T?> _call<T>(String method, [Object? args]) async {
  try {
    return await _channel.invokeMethod<T>(method, args);
  } on MissingPluginException {
    return null;
  }
}

/// What this device can run now.
Future<DeviceAiStatus> deviceAiStatus() async {
  try {
    final m = await _channel.invokeMapMethod<String, Object?>('status');
    if (m == null) return DeviceAiStatus.none;
    return DeviceAiStatus(
      builtIn: m['builtIn'] as String? ?? 'unavailable',
      builtInName: m['builtInName'] as String? ?? '',
      gemma: m['gemma'] as bool? ?? false,
    );
  } on MissingPluginException {
    return DeviceAiStatus.none;
  } on PlatformException {
    return DeviceAiStatus.none;
  }
}

/// Has the platform fetch its own model (Gemini Nano); done when ready.
Future<void> prepareBuiltIn() => _channel.invokeMethod<void>('prepareBuiltIn');

/// Readies the platform's model before the first turn (Android: AICore's
/// `warmup`; iOS: Apple's `prewarm`); quiet when there is none.
Future<void> warmUp() async {
  try {
    await _channel.invokeMethod<void>('warmUp');
  } on MissingPluginException {
    // A desktop build: no model to warm.
  } on PlatformException {
    // Nothing to warm.
  }
}

/// Gemma's download and its check, as they move.
Stream<GemmaState> get gemmaUpdates {
  if (!_listening) {
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'gemmaState') _updates.add(GemmaState.from(call.arguments));
    });
  }
  return _updates.stream;
}

/// Where Gemma's file stands.
Future<GemmaState> gemmaState() async {
  try {
    return GemmaState.from(await _call<Object>('gemmaState'));
  } on PlatformException {
    return GemmaState.unsupported;
  }
}

/// Starts Gemma's download (on Wi-Fi only unless [wifiOnly] is false);
/// its progress comes on [gemmaUpdates]. [token]: the person's own
/// Hugging Face access, sent only to Hugging Face.
Future<GemmaState> downloadGemma({bool wifiOnly = true, String? token}) async {
  gemmaUpdates; // listening before the first update
  return GemmaState.from(
    await _call<Object>('downloadGemma', {'wifiOnly': wifiOnly, 'token': token, 'mirror': _mirror}),
  );
}

/// Stops a download, or removes Gemma's file, and frees the engine. The
/// state's `keptBy` names the installed apps still listing the file, if
/// it stays on the device for them.
Future<GemmaState> removeGemma() async => GemmaState.from(await _call<Object>('removeGemma'));

/// The person's shared-store switch (ADR-0030), on by default.
Future<bool> modelsSharing() async =>
    (await _call<Map>('modelsSharing'))?['sharing'] as bool? ?? _models.sharing;

/// Turns the shared store on or off for this app: off, it neither
/// offers its files nor reads a peer's.
Future<GemmaState> setModelsSharing(bool on) async {
  final s = await _call<Object>('setModelsSharing', {'on': on});
  if (s == null) {
    // A platform without the plugin (a desktop): the flag is its store's.
    _models.sharing = on;
    return GemmaState.from({'state': 'unsupported', 'sharing': on});
  }
  return GemmaState.from(s);
}

Stream<String> _turn(Map<String, Object?> args) =>
    _generate.receiveBroadcastStream(args).map((e) => e as String);

/// The platform's own model's reply, as it comes: the turn flattened
/// (`system`, `prompt`) for a model that takes one string, and its lines
/// (`history`, `words`) for one that keeps a session between turns.
Stream<String> streamBuiltIn(List<DeviceLine> lines, {required String lang}) {
  final f = flatten(lines);
  final talk = lines.where((l) => l.role != 'system').toList();
  return _turn({
    'engine': 'builtIn',
    'system': f.system,
    'prompt': f.prompt,
    'history': [
      for (final l in talk.take(talk.isEmpty ? 0 : talk.length - 1))
        {'role': l.role, 'content': l.content},
    ],
    'words': talk.isEmpty ? '' : talk.last.content,
    'lang': lang,
  });
}

/// Gemma's reply, as it comes: the earlier turns go as the conversation,
/// LiteRT-LM applies the model's own chat format.
Stream<String> streamGemma(List<DeviceLine> lines, {double temperature = 0.7}) {
  final system = lines.where((l) => l.role == 'system').map((l) => l.content).join('\n\n');
  final talk = lines.where((l) => l.role != 'system').toList();
  return _turn({
    'engine': 'gemma',
    'system': system,
    'history': [
      for (final l in talk.take(talk.isEmpty ? 0 : talk.length - 1))
        {'role': l.role, 'content': l.content},
    ],
    'prompt': talk.isEmpty ? '' : talk.last.content,
    'temperature': temperature,
  });
}

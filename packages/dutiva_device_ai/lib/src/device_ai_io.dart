// A phone or desktop: the platform code answers over a method channel
// (Android: ML Kit and LiteRT-LM; iOS: Foundation Models). A platform
// without it (a desktop build) has no model on the device.
//
// Gemma's file is downloaded here, in Dart, into app-private storage:
// `<app support>/models/<file>`, written as `.part` and renamed once whole;
// a broken download resumes where it stopped (an HTTP range request).

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'device_ai_types.dart';

const _channel = MethodChannel('dutiva_device_ai');

String? _mirror;

/// An address the app names for Gemma's files instead of Hugging Face
/// (none: Hugging Face).
void setGemmaMirror(String? mirror) => _mirror = mirror;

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

/// The platform's own model's reply.
Future<String> askBuiltIn({
  required String system,
  required String prompt,
  required String lang,
}) async =>
    await _channel.invokeMethod<String>('askBuiltIn', {
      'system': system,
      'prompt': prompt,
      'lang': lang,
    }) ??
    '';

Future<File> _file(GemmaModel m) async {
  final dir = Directory('${(await getApplicationSupportDirectory()).path}/models');
  await dir.create(recursive: true);
  return File('${dir.path}/${m.deviceFile}');
}

/// Whether [m]'s file is on this device, whole.
Future<bool> gemmaReady(GemmaModel m) async => (await _file(m)).exists();

/// Downloads [m]'s file, resuming a broken download. Progress is 0 to 1.
/// [token]: the member's own Hugging Face access token, for a gated build;
/// sent only to Hugging Face.
Stream<double> downloadGemma(GemmaModel m, {String? token}) async* {
  final whole = await _file(m);
  if (await whole.exists()) {
    yield 1;
    return;
  }
  final part = File('${whole.path}.part');
  var have = await part.exists() ? await part.length() : 0;
  final url = m.source(m.deviceFile, mirror: _mirror);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    final req = await client.getUrl(url);
    if (have > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
    if (token != null && token.isNotEmpty && url.host == 'huggingface.co') {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    final resp = await req.close();
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw const HttpException('needs_access');
    }
    if (resp.statusCode != 200 && resp.statusCode != 206) {
      throw HttpException('http_${resp.statusCode}');
    }
    if (resp.statusCode == 200) have = 0; // the server sent it all again
    final total = resp.contentLength < 0 ? m.deviceBytes : have + resp.contentLength;
    final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    var got = have;
    var shown = -1;
    try {
      await for (final chunk in resp) {
        sink.add(chunk);
        got += chunk.length;
        final p = (got * 100 ~/ total).clamp(0, 100);
        if (p != shown) {
          shown = p;
          yield p / 100;
        }
      }
    } finally {
      await sink.close();
    }
    await part.rename(whole.path);
    yield 1;
  } finally {
    client.close(force: true);
  }
}

/// Removes [m]'s file (and a broken download) from this device.
Future<void> removeGemma(GemmaModel m) async {
  final f = await _file(m);
  for (final x in [f, File('${f.path}.part')]) {
    if (await x.exists()) await x.delete();
  }
  try {
    await _channel.invokeMethod<void>('releaseGemma');
  } on MissingPluginException {
    // No engine was ever opened here.
  }
}

/// Gemma's reply, run on this device.
Future<String> askGemma(GemmaModel m, {required String system, required String prompt}) async =>
    await _channel.invokeMethod<String>('askGemma', {
      'path': (await _file(m)).path,
      'system': system,
      'prompt': prompt,
    }) ??
    '';

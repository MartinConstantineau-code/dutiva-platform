// The browser: the page's `dutivaDeviceAi` (the app's web/device_ai.js)
// runs Chrome's built-in model, or Gemma on WebGPU in the worker it shares
// with Wellness (LiteRT-LM). A page without it has no model here.

import 'dart:async';
import 'dart:js_interop';

import 'device_ai_types.dart';

@JS('dutivaDeviceAi')
external _Ai? get _ai;

extension type _Ai(JSObject _) implements JSObject {
  external JSPromise<JSString> builtInStatus();
  external JSPromise<JSAny?> prepareBuiltIn();
  external JSPromise<JSString> askBuiltIn(JSString system, JSString prompt, JSString lang);
  external JSBoolean gemmaSupported();
  external JSPromise<JSBoolean> gemmaReady(JSString url);
  external JSPromise<JSAny?> downloadGemma(
    JSString url,
    JSString? token,
    JSNumber total,
    JSFunction onProgress,
  );
  external JSPromise<JSAny?> removeGemma(JSString url);
  external JSPromise<JSString> askGemma(JSString url, JSString system, JSString prompt);
}

_Ai _need() => _ai ?? (throw StateError('unavailable'));

String? _mirror;

/// An address the app names for Gemma's files instead of Hugging Face
/// (none: Hugging Face).
void setGemmaMirror(String? mirror) => _mirror = mirror;

/// Where this page downloads [m] from.
String _url(GemmaModel m) => m.source(m.webFile, mirror: _mirror).toString();

/// What this browser can run now.
Future<DeviceAiStatus> deviceAiStatus() async {
  final ai = _ai;
  if (ai == null) return DeviceAiStatus.none;
  final builtIn = (await ai.builtInStatus().toDart).toDart;
  return DeviceAiStatus(
    builtIn: builtIn,
    builtInName: builtIn == 'unavailable' ? '' : 'Chrome',
    gemma: ai.gemmaSupported().toDart,
  );
}

/// Has Chrome fetch its model.
Future<void> prepareBuiltIn() => _need().prepareBuiltIn().toDart;

/// Chrome's model's reply.
Future<String> askBuiltIn({
  required String system,
  required String prompt,
  required String lang,
}) async => (await _need().askBuiltIn(system.toJS, prompt.toJS, lang.toJS).toDart).toDart;

/// Whether [m]'s file is in this browser's cache.
Future<bool> gemmaReady(GemmaModel m) async {
  final ai = _ai;
  return ai != null && (await ai.gemmaReady(_url(m).toJS).toDart).toDart;
}

/// Downloads [m]'s web file into this site's cache. Progress is 0 to 1.
Stream<double> downloadGemma(GemmaModel m, {String? token}) {
  final out = StreamController<double>();
  _need()
      .downloadGemma(
        _url(m).toJS,
        token?.toJS,
        m.webBytes.toJS,
        ((JSNumber p) => out.add(p.toDartDouble)).toJS,
      )
      .toDart
      .then(
        (_) {
          out.add(1);
          return out.close();
        },
        onError: (Object e) {
          out.addError(e);
          return out.close();
        },
      );
  return out.stream;
}

/// Removes [m]'s file from this browser.
Future<void> removeGemma(GemmaModel m) async {
  await _ai?.removeGemma(_url(m).toJS).toDart;
}

/// Gemma's reply, run in this browser (LiteRT-LM applies the model's own
/// chat format).
Future<String> askGemma(GemmaModel m, {required String system, required String prompt}) async =>
    (await _need().askGemma(_url(m).toJS, system.toJS, prompt.toJS).toDart).toDart;

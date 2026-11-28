// The browser: the page's `dutivaDeviceAi` (the app's web/device_ai.js,
// copied from this package's web/) runs Chrome's built-in model, or Gemma
// on WebGPU in its worker (LiteRT-LM). A page without it has no model
// here. Each turn's words come as they are written.

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'device_ai_types.dart';

@JS('dutivaDeviceAi')
external _Ai? get _ai;

extension type _Ai(JSObject _) implements JSObject {
  external JSPromise<JSString> builtInStatus();
  external JSPromise<JSAny?> warmUp();
  external JSPromise<JSAny?> prepareBuiltIn();
  external _Turn streamBuiltIn(JSString lines, JSString lang, JSFunction onPiece);
  external JSBoolean gemmaSupported();
  external JSPromise<JSAny?> gemmaState();
  external JSPromise<JSAny?> downloadGemma(JSString url, JSString? token);
  external JSPromise<JSAny?> removeGemma();
  external void onGemmaUpdate(JSFunction f);
  external _Turn streamGemma(JSString lines, JSNumber temperature, JSFunction onPiece);
  external JSPromise<JSBoolean> modelsSharing();
  external JSPromise<JSAny?> setModelsSharing(JSBoolean on);
}

extension type _Turn(JSObject _) implements JSObject {
  external JSPromise<JSAny?> get done;
  external void cancel();
}

_Ai _need() => _ai ?? (throw StateError('unavailable'));

String? _mirror;
StreamController<GemmaState>? _updates;

/// An address the app names for Gemma's files instead of Hugging Face
/// (none: Hugging Face).
void setGemmaMirror(String? mirror) => _mirror = mirror;

/// A browser can't tell Wi-Fi from mobile data.
const gemmaWifiChoice = false;

/// Gemma's file size here.
int gemmaBytes(GemmaModel m) => m.webBytes;

String _url() =>
    GemmaModel.gemma4E2B.source(GemmaModel.gemma4E2B.webFile, mirror: _mirror).toString();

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

/// Readies the model that answers here before the first turn; quiet when
/// there is none.
Future<void> warmUp() async {
  final ai = _ai;
  if (ai == null) return;
  try {
    await ai.warmUp().toDart;
  } on Object {
    // Nothing to warm.
  }
}

/// Has Chrome fetch its model.
Future<void> prepareBuiltIn() => _need().prepareBuiltIn().toDart;

/// Gemma's download and its check, as they move.
Stream<GemmaState> get gemmaUpdates {
  var u = _updates;
  if (u == null) {
    u = _updates = StreamController<GemmaState>.broadcast();
    _ai?.onGemmaUpdate(((JSAny? s) => u!.add(GemmaState.from(s.dartify()))).toJS);
  }
  return u.stream;
}

/// Where Gemma's file stands in this browser.
Future<GemmaState> gemmaState() async {
  final ai = _ai;
  if (ai == null) return GemmaState.unsupported;
  return GemmaState.from((await ai.gemmaState().toDart).dartify());
}

/// Starts Gemma's download into this site's private storage; its progress
/// comes on [gemmaUpdates]. [token]: the person's own Hugging Face access.
Future<GemmaState> downloadGemma({bool wifiOnly = true, String? token}) async {
  final ai = _ai;
  if (ai == null) return GemmaState.unsupported;
  gemmaUpdates; // listening before the first update
  return GemmaState.from((await ai.downloadGemma(_url().toJS, token?.toJS).toDart).dartify());
}

/// Stops a download, or removes Gemma's file from this browser.
Future<GemmaState> removeGemma() async {
  final ai = _ai;
  if (ai == null) return GemmaState.unsupported;
  return GemmaState.from((await ai.removeGemma().toDart).dartify());
}

/// The person's shared-store switch (ADR-0030), kept in this origin's
/// own storage by `device_ai.js` and asked of the models.dutiva.ca frame.
Future<bool> modelsSharing() async {
  final ai = _ai;
  if (ai == null) return true;
  return (await ai.modelsSharing().toDart).toDart;
}

Future<GemmaState> setModelsSharing(bool on) async {
  final ai = _ai;
  if (ai == null) return GemmaState.unsupported;
  return GemmaState.from((await ai.setModelsSharing(on.toJS).toDart).dartify());
}

Stream<String> _stream(_Turn Function(JSFunction onPiece) start) {
  late final StreamController<String> out;
  _Turn? turn;
  out = StreamController<String>(
    onListen: () {
      turn = start(((JSString p) => out.add(p.toDart)).toJS);
      turn!.done.toDart.then(
        (_) => out.close(),
        onError: (Object e) {
          out.addError(e);
          return out.close();
        },
      );
    },
    onCancel: () => turn?.cancel(),
  );
  return out.stream;
}

/// A turn's lines as JSON, `system` first, the person's words last: the
/// page keeps the session that read them and, next turn, sends only what
/// is new.
String _json(List<DeviceLine> lines) => jsonEncode([
  for (final l in lines) {'role': l.role, 'content': l.content},
]);

/// Chrome's model's reply, as it comes.
Stream<String> streamBuiltIn(List<DeviceLine> lines, {required String lang}) =>
    _stream((on) => _need().streamBuiltIn(_json(lines).toJS, lang.toJS, on));

/// Gemma's reply, as it comes.
Stream<String> streamGemma(List<DeviceLine> lines, {double temperature = 0.7}) =>
    _stream((on) => _need().streamGemma(_json(lines).toJS, temperature.toJS, on));

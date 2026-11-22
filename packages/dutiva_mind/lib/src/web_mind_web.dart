// Mira's mind in a browser (ADR-0016's web parity): Gemma 4 in a worker on
// WebGPU, through the web app's `mind/page.js` (`window.dutivaMind`). The
// core asks it at the phone's own address; the service worker answers.

import 'dart:async';
import 'dart:js_interop';

import '../../dutiva_mind.dart';

@JS('dutivaMind')
external _Page? get _page;

extension type _Page(JSObject _) implements JSObject {
  external JSPromise<JSAny?> state();
  external JSPromise<JSAny?> download();
  external JSPromise<JSAny?> remove();
  external bool controlled();
  external void onUpdate(JSFunction f);
}

class _WebMind implements WebMind {
  _WebMind(this._p) {
    _p.onUpdate(((JSAny? s) => _updates.add(PhoneMindState.from(s.dartify()))).toJS);
  }

  final _Page _p;
  final _updates = StreamController<PhoneMindState>.broadcast();

  @override
  Stream<PhoneMindState> get updates => _updates.stream;

  @override
  Future<PhoneMindState> state() async => PhoneMindState.from((await _p.state().toDart).dartify());

  @override
  Future<PhoneMindState> download() async =>
      PhoneMindState.from((await _p.download().toDart).dartify());

  @override
  Future<PhoneMindState> remove() async =>
      PhoneMindState.from((await _p.remove().toDart).dartify());

  @override
  bool get answers => _p.controlled();
}

_WebMind? _mind;

/// The browser's model, when the web app carries its page.
WebMind? get webMind {
  final p = _page;
  if (p == null) return null;
  return _mind ??= _WebMind(p);
}

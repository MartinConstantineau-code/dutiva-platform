// June in a browser (ADR-0004, the web's parity with the phone): her
// files (downloaded once, kept in the browser's cache) and her engine (a
// worker running dutiva-speech's web engine), through the web app's
// `june/page.js` (`window.dutivaJune`). The page keeps the engine's own
// gate on this thread, so `fits` answers at once.

import 'dart:async';
import 'dart:js_interop';

import '../dutiva_voice.dart';

@JS('dutivaJune')
external _Page? get _page;

extension type _Page(JSObject _) implements JSObject {
  external JSPromise<JSAny?> state();
  external JSPromise<JSAny?> fetch();
  external JSPromise<JSAny?> remove();
  external JSPromise<JSAny?> load();
  external JSPromise<JSAny?> speak(String sentence, String lang, int index, bool safety);
  external void stop();
  external bool fits(String sentence);
  external void dispose();
  external void onUpdate(JSFunction f);
}

extension type _Loaded(JSObject _) implements JSObject {
  external num get speed;
}

extension type _Part(JSObject _) implements JSObject {
  external int get index;
  external String get voice;
  external String get track;
  external JSUint8Array get pcm;
  external int get sampleRate;
  external num get skew;
}

@JS('navigator')
external _Navigator get _navigator;

extension type _Navigator(JSObject _) implements JSObject {
  external num? get deviceMemory;
}

JunePacks _packs(JSAny? raw) => JunePacks.from(raw.dartify());

class _BrowserJune implements BrowserJune {
  _BrowserJune(this._p) {
    _p.onUpdate(((JSAny? s) => _updates.add(_packs(s))).toJS);
  }

  final _Page _p;
  final _updates = StreamController<JunePacks>.broadcast();

  @override
  Stream<JunePacks> get updates => _updates.stream;

  @override
  Future<JunePacks> state() async => _packs(await _p.state().toDart);

  @override
  Future<JunePacks> fetch() async => _packs(await _p.fetch().toDart);

  @override
  Future<JunePacks> remove() async => _packs(await _p.remove().toDart);

  @override
  Future<double?> load() async {
    final r = await _p.load().toDart;
    return r == null ? null : (r as _Loaded).speed.toDouble();
  }

  @override
  Future<BrowserJunePart> speak({
    required String sentence,
    required String lang,
    required int index,
    required bool safety,
  }) async {
    final p = (await _p.speak(sentence, lang, index, safety).toDart)! as _Part;
    return (
      index: p.index,
      voice: p.voice,
      track: p.track,
      pcm: p.pcm.toDart,
      sampleRate: p.sampleRate,
      skew: p.skew.toDouble(),
    );
  }

  @override
  void stop() => _p.stop();

  @override
  bool fits(String sentence) => _p.fits(sentence);

  @override
  void dispose() => _p.dispose();

  @override
  DeviceFacts facts() {
    // A browser says how much memory the device has (rounded, and capped
    // at 8 GB by Chrome), never how much is free: half of it is counted
    // as free, and 2 GB where the browser doesn't say. The engine's
    // build pins no CPU instructions here (plain WebAssembly SIMD, which
    // the worker checks before it loads), the browser reports no power
    // saving or heat, and the warm-up's speed decides the rest.
    final gb = _navigator.deviceMemory?.toDouble();
    return DeviceFacts(
      freeMemMb: gb == null ? 2048 : (gb * 1024 / 2).round(),
      abi64: true,
      powerSaver: false,
      thermal: -1,
      cpuDotprodFp16: true,
    );
  }
}

_BrowserJune? _june;

/// June in this browser, when the web app carries her page.
BrowserJune? get browserJune {
  final p = _page;
  if (p == null) return null;
  return _june ??= _BrowserJune(p);
}

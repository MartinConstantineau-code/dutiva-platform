// index.html carries two theme-color metas, the first for a light system
// scheme, the second for a dark one. With the theme following the system
// each keeps its own background; with light or dark chosen in the app, both
// carry that theme's, so the bar matches whatever the system says.

import 'dart:js_interop';

import 'package:material_ui/material_ui.dart';

@JS('document')
external _Document get _document;

extension type _Document(JSObject _) implements JSObject {
  external _Nodes querySelectorAll(String selectors);
}

extension type _Nodes(JSObject _) implements JSObject {
  external int get length;
  external _Element item(int index);
}

extension type _Element(JSObject _) implements JSObject {
  external void setAttribute(String name, String value);
}

String? _painted;

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// Paints the browser's bar for [mode] (once per change).
void paintBrowserBar(ThemeMode mode, {required Color light, required Color dark}) {
  final (first, second) = switch (mode) {
    ThemeMode.system => (_hex(light), _hex(dark)),
    ThemeMode.light => (_hex(light), _hex(light)),
    ThemeMode.dark => (_hex(dark), _hex(dark)),
  };
  final key = '$first $second';
  if (key == _painted) return;
  try {
    final metas = _document.querySelectorAll('meta[name="theme-color"]');
    if (metas.length < 2) return;
    metas.item(0).setAttribute('content', first);
    metas.item(1).setAttribute('content', second);
    _painted = key;
  } on Object catch (e) {
    debugPrint('dutiva_web: browser bar not painted: ${e.runtimeType}');
  }
}

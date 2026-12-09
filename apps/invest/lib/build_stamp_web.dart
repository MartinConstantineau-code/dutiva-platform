// The web build carries its stamp in a meta of the page that started it
// (tool/web_shell.dart fills `dutiva-build` with a hash of every built
// file). Reading it back tells this running copy what it is; fetching the
// page fresh tells it what the server now serves. When the two differ the
// deploy moved on and a quiet line offers the reload — the holder never
// has to ask whether production is deployed.

import 'dart:js_interop';

@JS('document')
external _Document get _document;

@JS('window')
external _Window get _window;

@JS('fetch')
external JSPromise<_Response> _fetch(String url);

extension type _Document(JSObject _) implements JSObject {
  external _Element? querySelector(String selector);
}

extension type _Element(JSObject _) implements JSObject {
  external String? getAttribute(String name);
}

extension type _Window(JSObject _) implements JSObject {
  external _Location get location;
}

extension type _Location(JSObject _) implements JSObject {
  external String get href;
  external void reload();
}

extension type _Response(JSObject _) implements JSObject {
  external JSPromise<JSString> text();
}

String? _stampIn(String html) {
  const marker = 'name="dutiva-build" content="';
  final at = html.indexOf(marker);
  if (at < 0) return null;
  final start = at + marker.length;
  final end = html.indexOf('"', start);
  if (end <= start) return null;
  final stamp = html.substring(start, end);
  return stamp == 'dev' ? null : stamp;
}

/// This build's own stamp, from the meta of the page that started it.
String? ownBuildStamp() {
  final meta = _document.querySelector('meta[name="dutiva-build"]');
  final stamp = meta?.getAttribute('content');
  return stamp == null || stamp == 'dev' ? null : stamp;
}

/// The stamp the server now serves: the app's own page, fetched past any
/// cache. Null when the fetch fails — no line is worse than a wrong one.
Future<String?> serverBuildStamp() async {
  try {
    final base = _window.location.href.split('?').first.split('#').first;
    final response = await _fetch('$base?stamp-check=${DateTime.now().millisecondsSinceEpoch}')
        .toDart;
    final html = (await response.text().toDart).toDart;
    return _stampIn(html);
  } on Object {
    return null;
  }
}

/// Reloads the page so the server's newer build runs.
void reloadForUpdate() => _window.location.reload();

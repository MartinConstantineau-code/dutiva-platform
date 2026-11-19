import 'dart:js_interop';

@JS('history')
external _History get _history;

@JS('location')
external _Location get _location;

extension type _History(JSObject _) implements JSObject {
  external void replaceState(JSAny? data, String unused, String url);
}

extension type _Location(JSObject _) implements JSObject {
  external String get pathname;
}

@JS('caches')
external _CacheStorage? get _caches;

extension type _CacheStorage(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> has(String name);
  external JSPromise<_Cache> open(String name);
  external JSPromise<JSBoolean> delete(String name);
}

extension type _Cache(JSObject _) implements JSObject {
  external JSPromise<JSArray<_Response>> matchAll();
}

extension type _Response(JSObject _) implements JSObject {
  external JSPromise<JSString> text();
}

/// Where the app's offline shell keeps text shared into it (a POST to the
/// manifest's share target, so it never sits in an address): one entry.
const _box = 'dutiva-carry';

/// Takes what the share target left, once: the box is emptied as it is
/// read. Null when nothing waits (or the browser has no caches).
Future<String?> takeSharedFromShell() async {
  final caches = _caches;
  if (caches == null) return null;
  try {
    if (!(await caches.has(_box).toDart).toDart) return null;
    final kept = (await (await caches.open(_box).toDart).matchAll().toDart).toDart;
    final text = kept.isEmpty ? null : (await kept.last.text().toDart).toDart.trim();
    await caches.delete(_box).toDart;
    return text == null || text.isEmpty ? null : text;
  } on Object {
    return null;
  }
}

/// Drops the shared text from the address bar, keeping the page.
void clearAddressQuery() => _history.replaceState(null, '', _location.pathname);

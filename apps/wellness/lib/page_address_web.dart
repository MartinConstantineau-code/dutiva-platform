// The browser's address bar and page: see page_address.dart.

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
  external void reload();
}

/// Drops the query from the address bar, keeping the page: a reload never
/// offers the same link again.
void clearPageQuery() => _history.replaceState(null, '', _location.pathname);

/// Reloads the page, so the core opens afresh.
void reloadPage() => _location.reload();

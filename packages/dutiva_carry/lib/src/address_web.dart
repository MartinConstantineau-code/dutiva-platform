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

/// Drops the shared text from the address bar, keeping the page.
void clearAddressQuery() => _history.replaceState(null, '', _location.pathname);

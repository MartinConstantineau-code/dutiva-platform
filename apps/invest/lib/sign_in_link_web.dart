// The sign-in email's link lands back on this build (the code request
// names /app): its fragment carries the session. It is read once, then
// dropped from the address bar so the tokens do not sit in history or a
// screenshot.

import 'dart:js_interop';

@JS('window')
external _Window get _window;

extension type _Window(JSObject _) implements JSObject {
  external _History get history;
}

extension type _History(JSObject _) implements JSObject {
  external void replaceState(JSAny? data, JSString unused, JSString url);
}

/// The page's address when it carries a sign-in session in the fragment.
String? signInLink() {
  final url = Uri.base;
  return url.fragment.contains('access_token=') ? url.toString() : null;
}

/// Removes the sign-in fragment from the address bar.
void dropSignInLink() {
  final clean = Uri.base.removeFragment().toString();
  _window.history.replaceState(null, ''.toJS, clean.toJS);
}

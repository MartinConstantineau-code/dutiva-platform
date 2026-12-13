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

/// The page's address when an emailed link landed here: a session in the
/// fragment, or the auth server's word that the link was refused.
String? signInLink() {
  final f = Uri.base.fragment;
  return f.contains('access_token=') || f.contains('error_code=') || f.contains('error=')
      ? Uri.base.toString()
      : null;
}

/// Removes the sign-in fragment from the address bar.
void dropSignInLink() {
  final clean = Uri.base.removeFragment().toString();
  _window.history.replaceState(null, ''.toJS, clean.toJS);
}

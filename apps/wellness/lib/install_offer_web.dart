// The browser's install offer (web/install.js), for the app to show where
// the member looks for settings, not hidden in the browser's menus.

import 'dart:js_interop';

import 'package:flutter/foundation.dart';

@JS('dutivaInstall')
external _Install? get _install;

extension type _Install(JSObject _) implements JSObject {
  external bool installed();
  external bool available();
  external JSPromise<JSString> prompt();
  external void listen(JSFunction f);
}

/// The browser's install offer.
class InstallOffer extends ChangeNotifier {
  InstallOffer() {
    _install?.listen(notifyListeners.toJS);
  }

  /// Running as the installed app, in its own window.
  bool get installed => _install?.installed() ?? false;

  /// The browser can show its install prompt now.
  bool get available => _install?.available() ?? false;

  /// Shows the browser's prompt; true when the member installed.
  Future<bool> prompt() async {
    final install = _install;
    if (install == null) return false;
    return (await install.prompt().toDart).toDart == 'accepted';
  }
}

// A device app is already installed: nothing to offer.

import 'package:flutter/foundation.dart';

/// The browser's install offer: never on a device.
class InstallOffer extends ChangeNotifier {
  /// Running as an installed app in its own window.
  bool get installed => true;

  /// The browser can show its install prompt now.
  bool get available => false;

  /// Shows the browser's prompt; true when the member installed.
  Future<bool> prompt() async => false;
}

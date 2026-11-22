// On a device the emailed link does not arrive in an address bar: the
// system opens the app with it (App Links, Universal Links), and
// incoming_links.dart hands it to the core.

/// Nothing to read on a device.
String? signInLink() => null;

/// Nothing to drop on a device.
void dropSignInLink() {}

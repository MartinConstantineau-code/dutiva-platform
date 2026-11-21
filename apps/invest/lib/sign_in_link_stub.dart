// A device never opens with a browser sign-in link: an emailed link is
// accepted where it lands, which is the web build.

/// Never called on a device.
String? signInLink() => null;

/// Never called on a device.
void dropSignInLink() {}

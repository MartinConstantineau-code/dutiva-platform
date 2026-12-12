/// Non-web builds read no sign-in link from a browser address.
String? signInLink() => null;

/// Nothing to remove outside the browser.
void dropSignInLink() {}

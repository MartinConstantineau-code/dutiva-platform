// The sign-in email's link in the browser (ADR-0008): the page it lands
// on hands the address to the core, whose fragment carries the session.
// On a device, the stub: the emailed code is entered by hand there.
export 'sign_in_link_stub.dart' if (dart.library.js_interop) 'sign_in_link_web.dart';

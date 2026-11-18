// The real core in the browser (ADR-0008): its vault kept between visits.
// On a device the core opens a file and the keychain holds its key; this
// is the web's counterpart, and only the web build uses it.
export 'web_core_stub.dart' if (dart.library.js_interop) 'web_core_web.dart';

// Clearing what a share target left in the web app's address (ADR-0008).
// Nothing to clear on a device.
export 'address_stub.dart' if (dart.library.js_interop) 'address_web.dart';

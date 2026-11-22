// June in a browser (ADR-0004, the web's parity): her files and her
// engine through the web app's `june/page.js`. Nothing here on a device,
// where Play's packs and the bridge's engine do the same.
export 'browser_june_stub.dart' if (dart.library.js_interop) 'browser_june_web.dart';

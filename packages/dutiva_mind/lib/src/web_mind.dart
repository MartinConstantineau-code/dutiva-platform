// Mira's mind in a browser (ADR-0016's web parity): the web app's
// `mind/page.js`. Nothing here on a device, where the plugin does the same.
export 'web_mind_stub.dart' if (dart.library.js_interop) 'web_mind_web.dart';

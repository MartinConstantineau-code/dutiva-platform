// The browser's bar in the app's own theme (ADR-0008): index.html's
// theme-color follows the system's scheme before the app starts; once it
// runs, a theme chosen in You (light or dark) paints the bar too. Nothing
// to paint on a device: its system bars follow the theme already.
export 'browser_bar_stub.dart' if (dart.library.js_interop) 'browser_bar_web.dart';

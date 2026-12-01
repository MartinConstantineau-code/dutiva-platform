// The browser's bar in the app's own theme (ADR-0008): index.html's
// theme-color follows the system's scheme before the app starts; once it
// runs, a theme the member chose (light or dark) paints the bar too, and the
// page's background, so the strip a phone's browser shows under the page
// matches the app's bottom bar. Nothing to paint on a device: its system
// bars follow the theme already.
export 'src/browser_bar_stub.dart' if (dart.library.js_interop) 'src/browser_bar_web.dart';

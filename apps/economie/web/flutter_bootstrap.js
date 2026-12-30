// Starts the app on Flutter's default for the build: `flutter build web
// --wasm` gives skwasm (the faster renderer, drawing on its own thread)
// where the browser has WasmGC, and the JavaScript build on CanvasKit
// where it doesn't.
//
// The same as Wellness's (docs/wiki/Wellness-App.md has the measures).
//
// No serviceWorkerSettings: the app's own offline shell (sw.js) is
// registered by boot.js; Flutter's is deprecated.
{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load();

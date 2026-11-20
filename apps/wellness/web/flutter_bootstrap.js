// Starts the app on Flutter's default for the build: `flutter build web
// --wasm` gives skwasm (the faster renderer, drawing on its own thread)
// where the browser has WasmGC, and the JavaScript build on CanvasKit
// where it doesn't.
//
// From 2026-11-18 to 2026-11-19 this forced CanvasKit: Flutter 3.47.9's
// skwasm corrupted its memory drawing Mira's figure. Flutter 3.50.1
// fixed it: a minute of her animating, with and without a GPU, gave no
// error, and skwasm held about 60 frames a second where CanvasKit
// dropped frames on every tab switch (docs/wiki/Wellness-App.md).
//
// No serviceWorkerSettings: the app's own offline shell (sw.js) is
// registered by boot.js; Flutter's is deprecated.
{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load();

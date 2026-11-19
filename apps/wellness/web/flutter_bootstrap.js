// Starts the app on the CanvasKit renderer (the dart2js build that
// `flutter build web --wasm` ships beside the skwasm one).
//
// Why not skwasm: in Flutter 3.47.9's web engine, drawing Mira's figure
// under skwasm corrupts the renderer's memory ("memory access out of
// bounds" in skwasm.wasm, then a hang), in Chrome with or without a GPU;
// CanvasKit draws the same screens cleanly (docs/wiki/Wellness-App.md,
// Running it). Back to skwasm, the faster renderer, once that's fixed:
// drop the `renderer` line, restore the skwasm preloads in index.html.
//
// No serviceWorkerSettings: the app's own offline shell (sw.js) is
// registered by boot.js; Flutter's is deprecated.
{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load({
  config: { renderer: 'canvaskit' },
});

// The browser's side of Mira's voice (ADR-0008, parity): the web build has
// no platform channel, so the device's caps, voice and player come from
// the browser instead. Nothing here on a device.
export 'browser_speech_stub.dart' if (dart.library.js_interop) 'browser_speech_web.dart';

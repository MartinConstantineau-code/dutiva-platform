/// A model on this device for an app's assistant
/// ([ADR-0015](../../../docs/adr/0015-invest-tally-own-and-device-models.md)).
///
/// Two kinds, each a thin wrapper over the platform's own API:
/// - **built in:** Gemini Nano through ML Kit's Prompt API on Android,
///   Apple Foundation Models on iOS 26, Chrome's built-in model (the
///   Prompt API) in a desktop browser. Nothing to download from us; the
///   platform may fetch its model the first time.
/// - **Gemma:** a file downloaded once on the member's say ([GemmaModel]),
///   from Hugging Face (public, Apache-2.0), the member's own Hugging Face
///   access, or a mirror the app names; run by LiteRT-LM on Android and,
///   in the browser, by LiteRT-LM for the web on WebGPU, in a worker
///   shared with Wellness (`web/gemma_worker.js`).
///
/// The package holds no rule: the app's core builds the turn (rules,
/// context, a crisis turn never reaches here) and files the reply.
library;

export 'src/device_ai_types.dart';
export 'src/device_ai_io.dart' if (dart.library.js_interop) 'src/device_ai_web.dart';

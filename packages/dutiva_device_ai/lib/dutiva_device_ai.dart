/// A model on this device for an app's assistant
/// ([ADR-0018](../../../docs/archive/adr/0018-one-ai-pattern.md), amended
/// 2026-11-22): the only package that runs models on a device.
///
/// - **The platform's model first:** Gemini Nano through ML Kit's Prompt
///   API on Android, Apple Foundation Models on iOS 26, Chrome's built-in
///   model (the Prompt API) in a desktop browser. Nothing to download from
///   us; the platform may fetch its model the first time.
/// - **Gemma 4 as the fallback**, on Android and in the browser only:
///   one file pinned by revision and SHA-256 (ADR-0016), downloaded on the
///   person's say with its size shown first, checked before use, freed
///   when idle, removable; run by LiteRT-LM (on WebGPU in the browser's
///   worker, `web/gemma_worker.js`). No Gemma on iOS.
///
/// A hand-off, never a server: the app's core builds the turn (rules,
/// context, history, after its crisis check), [DeviceAi.reply] streams the
/// engine's words as it writes them, and the core files the whole reply.
/// [WhereItThinks] is the one "Where [assistant] thinks" screen, in each
/// product's words. The package holds no rule but one: a message that is
/// only a greeting, a thank-you or a goodbye gets [quickReply]'s words at
/// once, with no model (the core has made its crisis check by then).
library;

export 'src/device_ai.dart';
export 'src/device_ai_types.dart';
export 'src/device_setup.dart';
export 'src/embedding_models.dart';
export 'src/model_store.dart';
export 'src/quick_reply.dart';
export 'src/where_it_thinks.dart';

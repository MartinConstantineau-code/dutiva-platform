// On a device the platform channel answers; there is no browser here.

import '../dutiva_voice.dart';

/// The browser's caps for [lang]; null outside a browser.
Future<DeviceCaps>? browserCaps(String lang) => null;

/// The browser's own voice; null outside a browser.
Voice? get browserVoice => null;

/// The browser's player; null outside a browser.
Player? get browserPlayer => null;

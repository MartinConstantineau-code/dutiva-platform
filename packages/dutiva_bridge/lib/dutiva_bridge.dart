/// The Flutter binding over `dutiva-core`.
///
/// Call [RustLib.init] once at startup, then open a [DutivaCore].
library;

export 'src/rust/api/core.dart';
export 'src/rust/api/wellness_voice.dart';
export 'src/rust/frb_generated.dart' show RustLib;

// A 64-bit integer is an `int` on a device and a `BigInt` in the browser;
// this makes one from an `int` on either (Library's file sizes).
export 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64, PlatformInt64Util;

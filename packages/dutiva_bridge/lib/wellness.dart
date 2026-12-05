/// Wellness's product binding over `dutiva-core` (ADR-0031).
///
/// Call [RustLibWellness.init] once at startup, then open a [WellnessCore].
library;

export 'src/rust_wellness/api/core.dart';
export 'src/rust_wellness/api/wellness.dart';
export 'src/rust_wellness/api/wellness_voice.dart';
export 'src/rust_wellness/frb_generated.dart' show RustLibWellness;

export 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64, PlatformInt64Util;

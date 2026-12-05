/// Dutiva HR's product binding over `dutiva-core` (ADR-0031).
///
/// Call [RustLibHr.init] once at startup, then open a [HrCore].
library;

export 'src/rust_hr/api/hr.dart';
export 'src/rust_hr/api/core.dart';
export 'src/rust_hr/frb_generated.dart' show RustLibHr;

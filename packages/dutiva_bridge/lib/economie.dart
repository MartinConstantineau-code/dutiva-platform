/// Économie's product binding over `dutiva-core` (ADR-0031).
///
/// Call [RustLibEconomie.init] once at startup, then open an [EconomieCore].
library;

export 'src/rust_economie/api/economie.dart';
export 'src/rust_economie/api/core.dart' show Failure, FailureKind;
export 'src/rust_economie/frb_generated.dart' show RustLibEconomie;

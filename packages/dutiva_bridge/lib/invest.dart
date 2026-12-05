/// Invest's product binding over `dutiva-core` (ADR-0031).
///
/// Call [RustLibInvest.init] once at startup, then open an [InvestCore].
library;

export 'src/rust_invest/api/core.dart';
export 'src/rust_invest/api/invest.dart';
export 'src/rust_invest/frb_generated.dart' show RustLibInvest;

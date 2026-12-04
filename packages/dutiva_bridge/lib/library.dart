/// Library's product binding over `dutiva-core` (ADR-0031).
///
/// Call [RustLibLibrary.init] once at startup, then open a [LibraryCore].
library;

export 'src/rust_library/api/core.dart'
    show AgentProposal, AgentRun, AgentSettings, AgentStep, Failure, FailureKind;
export 'src/rust_library/api/library.dart';
export 'src/rust_library/frb_generated.dart' show RustLibLibrary;

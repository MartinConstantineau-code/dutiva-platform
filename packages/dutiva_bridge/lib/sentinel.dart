/// Sentinel's product binding over `dutiva-core` (ADR-0031).
///
/// Call [RustLibSentinel.init] once at startup, then open a [SentinelCore].
library;

export 'src/rust_sentinel/api/sentinel.dart';
export 'src/rust_sentinel/api/core.dart'
    show
        AgentCap,
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        Failure,
        FailureKind,
        SyncResult;
export 'src/rust_sentinel/frb_generated.dart' show RustLibSentinel;

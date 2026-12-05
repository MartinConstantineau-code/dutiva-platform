/// Ops's product binding over `dutiva-core` (ADR-0031).
///
/// Call [RustLibOps.init] once at startup, then open a [OpsCore].
library;

export 'src/rust_ops/api/ops.dart';
export 'src/rust_ops/api/core.dart'
    show
        AgentCap,
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        Failure,
        FailureKind,
        SyncResult;
export 'src/rust_ops/frb_generated.dart' show RustLibOps;

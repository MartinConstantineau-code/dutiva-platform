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
        SentinelAddressProof,
        SentinelAsset,
        SentinelAttachment,
        SentinelAttestation,
        SentinelChallenge,
        SentinelCheck,
        SentinelCheckParams,
        SentinelChatLine,
        SentinelControl,
        SentinelDoor,
        SentinelFinding,
        SentinelFindingEvent,
        SentinelGate,
        SentinelImport,
        SentinelIntelItem,
        SentinelInvite,
        SentinelMembership,
        SentinelMemory,
        SentinelOwnModel,
        SentinelPostureMark,
        SentinelProbeRun,
        SentinelRiskAccept,
        SentinelScope,
        SentinelStackItem,
        SentinelSuggestion,
        SentinelSweepRun,
        SentinelTeamMember,
        SentinelVerification,
        SentinelVerifyOutcome,
        SentinelVigilMessage,
        SentinelVigilReply,
        SentinelVigilThread,
        SentinelVigilTurn,
        SentinelWatchItem,
        SentinelWatchSummary,
        SyncResult;
export 'src/rust_sentinel/frb_generated.dart' show RustLibSentinel;

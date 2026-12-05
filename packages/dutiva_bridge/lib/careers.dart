/// Careers' product binding over `dutiva-core` (ADR-0031).
///
/// Call [RustLibCareers.init] once at startup, then open a [CareersCore].
library;

export 'src/rust_careers/api/careers.dart';
export 'src/rust_careers/api/core.dart'
    show
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        CareersAgentApplication,
        CareersAgentScan,
        CareersAgentSettings,
        CareersApplication,
        CareersBoardFilter,
        CareersChatLine,
        CareersClaireMessage,
        CareersClaireReply,
        CareersClaireThread,
        CareersClaireTurn,
        CareersFacets,
        CareersOwnModel,
        CareersPosting,
        CareersProfile,
        CareersResumeFields,
        CareersToolResult,
        Failure,
        FailureKind,
        SyncResult;
export 'src/rust_careers/frb_generated.dart' show RustLibCareers;

/// Press's product binding over `dutiva-core` (ADR-0031).
///
/// Call [RustLibPress.init] once at startup, then open a [PressCore].
library;

export 'src/rust_press/api/press.dart';
export 'src/rust_press/api/core.dart'
    show
        AgentCap,
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        Failure,
        FailureKind,
        PressAsset,
        PressAttachment,
        PressBrief,
        PressCalendarItem,
        PressChatLine,
        PressCampaign,
        PressContact,
        PressContent,
        PressDeskCounts,
        PressDeskRun,
        PressDoor,
        PressDraft,
        PressFeed,
        PressGeoPrompt,
        PressKeyword,
        PressLinkMeta,
        PressList,
        PressListMember,
        PressMembership,
        PressMention,
        PressOutlet,
        PressOwnModel,
        PressPaigeAction,
        PressPaigeMessage,
        PressPaigeReply,
        PressPaigeThread,
        PressPaigeTurn,
        PressPitch,
        PressRelease,
        PressReport,
        PressReportOutlet,
        PressSuggestion,
        SyncResult;
export 'src/rust_press/frb_generated.dart' show RustLibPress;

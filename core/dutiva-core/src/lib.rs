//! `dutiva-core` — the one library behind every Dutiva app and device.
//!
//! The core owns everything that must behave the same everywhere: the
//! encrypted local store, the memory engine, offline-first sync, and the
//! domain rules the client and server must compute identically. User
//! interfaces stay thin and call into it through a binding crate:
//! Flutter apps through `flutter_rust_bridge`, native Swift and Kotlin
//! apps (watchOS, Wear OS, visionOS, Android XR) through `UniFFI`.
//!
//! Nothing here depends on a UI toolkit, a platform SDK or a binding
//! generator; that is what keeps every device class reachable.

#[cfg(any(feature = "journal", feature = "invest"))]
pub mod account;
#[cfg(feature = "agent")]
pub mod agent;
#[cfg(feature = "ai")]
pub mod ai;
#[cfg(feature = "voice")]
pub mod call;
mod error;
#[cfg(any(
    feature = "mira",
    feature = "tally",
    feature = "voice",
    feature = "hr_workspace",
    feature = "press_workspace",
    feature = "ops_workspace",
    feature = "sentinel_workspace",
    feature = "careers_core",
    feature = "shelf_own",
    feature = "shelf",
    feature = "economie"
))]
pub(crate) mod host;
#[cfg(feature = "lipsync")]
pub mod lipsync;
#[cfg(any(
    feature = "journal",
    feature = "trades",
    feature = "mira",
    feature = "economie"
))]
pub(crate) mod member_zone;
pub mod money;

/// Whether Dutiva's cloud AI answers. Off since 2026-11-28 (the founder);
/// the core's own tests run with it on so server paths stay covered.
#[allow(dead_code)] // feature-dependent product surfaces use this build fact
pub(crate) const CLOUD_AI: bool = cfg!(test);

/// Exact source of the browser own-endpoint transport worker. Hidden because
/// it is transport startup infrastructure for binding workers, not product API.
#[doc(hidden)]
pub const OWN_TRANSPORT_WORKER_JS: &str = include_str!("own_transport_worker.js");

#[cfg(all(feature = "checkin", feature = "sync"))]
pub mod checkin;
#[cfg(all(feature = "habits", feature = "sync"))]
pub mod days;
#[cfg(feature = "economie")]
pub mod economie;
#[cfg(feature = "economie")]
pub mod economie_activity;
#[cfg(feature = "economie")]
pub mod economie_ai;
#[cfg(feature = "economie")]
pub mod economie_backup;
#[cfg(feature = "economie")]
pub mod economie_facade;
#[cfg(all(feature = "guide", feature = "sync"))]
pub mod guide;
#[cfg(all(feature = "habits", feature = "sync"))]
pub mod habits;
#[cfg(feature = "journal")]
pub mod journal;
#[cfg(feature = "store")]
pub mod ledger;
#[cfg(feature = "journal")]
pub mod record;
#[cfg(feature = "trades")]
pub mod row_sync;
#[cfg(feature = "store")]
pub mod store;

#[cfg(feature = "sync")]
pub mod api;
#[cfg(any(feature = "hr_workspace", feature = "careers_core"))]
pub mod application_status;
#[cfg(any(feature = "mira", feature = "tally"))]
pub mod assistant;
#[cfg(any(
    feature = "mira",
    feature = "tally",
    feature = "voice",
    feature = "hr_workspace",
    feature = "press_workspace",
    feature = "ops_workspace",
    feature = "sentinel_workspace",
    feature = "careers_core"
))]
pub(crate) mod brain;
#[cfg(all(feature = "portfolio", feature = "tally"))]
pub mod calls;
#[cfg(feature = "careers_core")]
pub mod careers;
#[cfg(feature = "careers_core")]
pub mod careers_claire;
#[cfg(feature = "careers_core")]
pub mod careers_facade;
#[cfg(feature = "careers_core")]
pub mod careers_more;
#[cfg(feature = "resume")]
pub mod careers_resume;
#[cfg(feature = "charter")]
pub mod charter;
#[cfg(feature = "charter")]
pub mod charter_draft;
#[cfg(feature = "checkups")]
pub mod checkups;
#[cfg(feature = "community")]
pub mod community;
#[cfg(any(feature = "hr_workspace", feature = "resume", feature = "shelf"))]
mod doc_text;
#[cfg(feature = "hr_rules")]
pub mod hr;
#[cfg(feature = "hr_rules")]
pub mod hr_access;
#[cfg(feature = "hr_workspace")]
pub mod hr_actions;
#[cfg(feature = "hr_workspace")]
pub mod hr_advisor;
#[cfg(all(feature = "hr_workspace", feature = "agent"))]
pub mod hr_agent;
#[cfg(feature = "hr_workspace")]
pub mod hr_analytics;
#[cfg(feature = "hr_workspace")]
pub mod hr_applications;
#[cfg(feature = "hr_workspace")]
pub mod hr_attach;
#[cfg(feature = "hr_workspace")]
pub mod hr_calendar;
#[cfg(feature = "hr_workspace")]
pub mod hr_care;
#[cfg(feature = "hr_workspace")]
pub mod hr_close;
#[cfg(feature = "hr_workspace")]
pub mod hr_compliance;
#[cfg(feature = "hr_workspace")]
pub mod hr_documents;
#[cfg(feature = "hr_workspace")]
pub mod hr_docx;
#[cfg(feature = "hr_workspace")]
pub mod hr_export;
#[cfg(feature = "hr_workspace")]
pub mod hr_facade;
#[cfg(feature = "hr_workspace")]
pub mod hr_flows;
#[cfg(feature = "hr_workspace")]
pub mod hr_hiring;
#[cfg(feature = "hr_workspace")]
pub mod hr_models;
#[cfg(feature = "hr_workspace")]
pub mod hr_more;
#[cfg(feature = "hr_workspace")]
pub mod hr_settings;
#[cfg(feature = "hr_workspace")]
pub mod hr_sign;
#[cfg(feature = "hr_workspace")]
pub mod hr_work;
#[cfg(any(feature = "sync", feature = "economie"))]
mod http;
#[cfg(feature = "shelf")]
pub mod portable;
#[cfg(feature = "sync")]
#[doc(hidden)]
pub use http::{OwnTransportCancelGuard, own_transport_cancel_guard};
#[cfg(feature = "invest")]
pub mod invest_facade;
#[cfg(feature = "practice")]
pub mod library;
#[cfg(feature = "live")]
pub mod live;
#[cfg(feature = "photo")]
pub mod media;
#[cfg(all(feature = "memory", feature = "sync"))]
pub mod memory;
#[cfg(feature = "mira")]
pub mod mira;
#[cfg(any(
    feature = "mira",
    feature = "tally",
    feature = "voice",
    feature = "hr_workspace",
    feature = "press_workspace",
    feature = "ops_workspace",
    feature = "sentinel_workspace",
    feature = "careers_core",
    feature = "economie"
))]
pub(crate) mod model_api;
#[cfg(all(feature = "community", feature = "journal"))]
pub mod moments;
#[cfg(feature = "news")]
pub mod news;
#[cfg(feature = "community")]
pub mod notes;
#[cfg(any(all(test, feature = "sync"), feature = "preview", feature = "shelf"))]
mod offline;
#[cfg(feature = "ops_workspace")]
pub mod ops;
#[cfg(feature = "ops_workspace")]
pub mod ops_facade;
#[cfg(feature = "ops_workspace")]
pub mod ops_finance;
#[cfg(feature = "ops_workspace")]
pub mod ops_governance;
#[cfg(feature = "ops_workspace")]
pub mod ops_helm;
#[cfg(feature = "ops_workspace")]
pub mod ops_records;
#[cfg(feature = "ops_workspace")]
pub mod ops_relationships;
#[cfg(feature = "ops_workspace")]
pub mod ops_work;
#[cfg(feature = "voice")]
pub mod own_voice;
#[cfg(feature = "portfolio")]
pub mod portfolio;
#[cfg(feature = "practice")]
pub mod practice;
#[cfg(feature = "press_workspace")]
pub mod press;
#[cfg(feature = "press_workspace")]
pub mod press_desk;
#[cfg(feature = "press_workspace")]
pub mod press_facade;
#[cfg(feature = "press_workspace")]
pub mod press_ops;
#[cfg(feature = "press_workspace")]
pub mod press_paige;
#[cfg(feature = "preview")]
mod preview;
#[cfg(feature = "lipsync")]
pub mod pronounce;
#[cfg(feature = "reminders")]
pub mod reminders;
#[cfg(feature = "sync")]
pub mod remote;
#[cfg(feature = "safety")]
pub mod safety;
#[cfg(feature = "sentinel_workspace")]
pub mod sentinel;
#[cfg(feature = "sentinel_workspace")]
pub mod sentinel_book;
#[cfg(feature = "sentinel_workspace")]
pub mod sentinel_facade;
#[cfg(feature = "sentinel_workspace")]
pub mod sentinel_management;
#[cfg(all(test, feature = "sentinel_workspace"))]
mod sentinel_tests;
#[cfg(feature = "sentinel_workspace")]
pub mod sentinel_vigil;
#[cfg(feature = "shelf")]
pub mod shelf;
#[cfg(feature = "shelf_own")]
pub mod shelf_backup;
#[cfg(feature = "shelf")]
pub mod shelf_crypt;
#[cfg(feature = "shelf")]
pub(crate) mod shelf_hosted;
#[cfg(feature = "shelf")]
pub(crate) mod shelf_key;
#[cfg(feature = "shelf")]
pub mod shelf_media;
#[cfg(feature = "shelf_own")]
pub mod shelf_own;
#[cfg(feature = "shelf")]
pub mod shelf_pack;
#[cfg(feature = "shelf")]
pub(crate) mod shelf_record;
#[cfg(feature = "shelf_own")]
pub(crate) mod shelf_s3;
#[cfg(feature = "shelf")]
pub(crate) mod shelf_seal;
#[cfg(feature = "shelf")]
pub mod shelf_transform;
#[cfg(any(feature = "sync", feature = "economie"))]
pub mod snapshot;
#[cfg(feature = "voice")]
pub mod speech;
#[cfg(all(feature = "steady", feature = "sync"))]
pub mod steady;
#[cfg(feature = "sync")]
pub mod supabase;
#[cfg(feature = "tally")]
pub mod tally;
#[cfg(feature = "checkups")]
pub mod thesis_spec;
#[cfg(feature = "community")]
pub mod topics;
#[cfg(feature = "trades")]
pub mod trades;
#[cfg(feature = "voice")]
pub mod voice;
#[cfg(all(
    feature = "sync",
    any(
        feature = "checkin",
        feature = "mira",
        feature = "guide",
        feature = "practice",
        feature = "community",
        feature = "photo",
        feature = "live",
        feature = "habits",
        feature = "journal",
        feature = "voice",
        feature = "reminders"
    )
))]
pub(crate) mod wellness_work;

#[cfg(feature = "wellness")]
pub mod wellness_facade;

// Linked for its C library (SQLCipher, built by its build script), not
// for any Rust item: named here so Cargo counts it as used.
#[cfg(all(feature = "store", not(target_arch = "wasm32")))]
use dutiva_sqlcipher as _;

pub use error::{CoreError, Result};

#[cfg(any(feature = "mira", feature = "tally"))]
pub use assistant::{
    AssistantEvent, AssistantReply, AssistantTurn, ChatLine, LocalProposal, OwnModel,
};

#[cfg(feature = "sync")]
pub use api::{Core, SyncReport};
#[cfg(all(feature = "portfolio", feature = "tally"))]
pub use calls::{
    CallExitView, CallPlacementView, CallReasonView, CallSizeView, CallTrancheView,
    InvestCallScoreView, InvestCallView, InvestCallsView,
};
#[cfg(feature = "careers_core")]
pub use careers_facade::CareersCore;
#[cfg(feature = "charter")]
pub use charter::{
    CharterView, DecisionView, DropLineView, GoalReadView, MonitorView, WaitingView,
};
#[cfg(feature = "charter")]
pub use charter_draft::{
    CapacityFactorView, CharterArticleView, CharterDraftView, CharterFinding, CharterMathView,
    CompiledLine, GoalMathView, OwnRuleView, RehearsalDropView, RiskReadView, RulesPackView,
};
#[cfg(all(feature = "checkin", feature = "sync"))]
pub use checkin::CheckinView;
#[cfg(feature = "checkups")]
pub use checkups::{
    AlertView, CheckView, CheckupInput, CheckupReason, CheckupView, CheckupsView, DriverView,
    GoalInput, GoalView, HeldState, HistoryDiff, HistoryEntry, RuleCondition, RuleConditionInput,
    RuleInput, RuleView, TopicInput, TopicView,
};
#[cfg(all(feature = "guide", feature = "sync"))]
pub use guide::{GuideLine, GuideView};
#[cfg(feature = "hr_workspace")]
pub use hr_facade::HrCore;
#[cfg(feature = "invest")]
pub use invest_facade::InvestCore;
#[cfg(feature = "store")]
pub use ledger::{AccountView, CashKind, CashTotal, EntryView};
#[cfg(all(feature = "memory", feature = "sync"))]
pub use memory::{MemoryView, NewMemory};
#[cfg(feature = "mira")]
pub use mira::{MiraEvent, MiraMessage, MiraPage, MiraProposal};
#[cfg(feature = "news")]
pub use news::{HeadlineView, NewsDayView, NewsView};
#[cfg(feature = "ops_workspace")]
pub use ops_facade::OpsCore;
#[cfg(feature = "voice")]
pub use own_voice::{OWN_VOICE, OwnVoice};
#[cfg(feature = "portfolio")]
pub use portfolio::{Change, HoldingView, OvernightItem, PortfolioView, TrendPoint, ValueTrend};
#[cfg(feature = "press_workspace")]
pub use press_facade::PressCore;
#[cfg(feature = "safety")]
pub use safety::{
    CrisisSignal, ThinkSource, crisis_signal, crisis_window, think_source, thread_crisis,
};
#[cfg(feature = "sentinel_workspace")]
pub use sentinel_facade::SentinelCore;
#[cfg(feature = "shelf")]
pub use shelf::LibraryCore;
#[cfg(all(feature = "steady", feature = "sync"))]
pub use steady::SteadyView;
#[cfg(feature = "tally")]
pub use tally::{MessageView, SuggestionView, TallySent, TallyView, ThreadView};
#[cfg(feature = "checkups")]
pub use thesis_spec::{ArchetypeDefault, CheckInput, DriverInput, LintFinding};
#[cfg(feature = "trades")]
pub use trades::{
    FillView, NewPastTrade, NewTrade, OrderView, RecurringInput, RecurringView, ScenarioView,
    Shock, StressLeg, StressView, TradeOutcome, TradesView, WatchView,
};
#[cfg(feature = "wellness")]
pub use wellness_facade::WellnessCore;

/// The core's version, as built. Every app shows it in its "about" view
/// and every sync request carries it, so the server can refuse a client
/// whose data rules are older than the rows it would write.
#[must_use]
pub const fn version() -> &'static str {
    env!("CARGO_PKG_VERSION")
}

#[cfg(test)]
mod tests {
    use super::version;

    #[test]
    fn version_matches_the_manifest() {
        assert_eq!(version(), env!("CARGO_PKG_VERSION"));
    }
}

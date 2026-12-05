//! The Dart face of `dutiva-core`. Every function here runs off the UI
//! thread (flutter_rust_bridge's default), so a network sync never blocks
//! a frame. Types are plain data; errors are a closed enum the app turns
//! into en/fr copy.
//!
//! Behavior now lives in the per-product modules; this transitional module
//! carries shared adapter records and the hidden codec seam whose Dart type
//! identity product surfaces still share. A shared record's shape changes here
//! and in every product surface in the same commit.

// In a product build some shared conversion helpers are intentionally
// unreferenced while the codec seam keeps their generated Dart identity. The
// monolithic `all-products` build keeps the warning because there an unused
// helper is real dead code.
#![cfg_attr(not(feature = "all-products"), allow(dead_code))]

use flutter_rust_bridge::frb;

use dutiva_core::CoreError;

/// Keeps the shared adapter record codecs in the transitional monolithic
/// glue while product surfaces still share their Dart type identity. This is
/// data-only: the monolith no longer exposes Invest or Wellness behavior.
#[doc(hidden)]
pub struct PersonalTypeCodecSeam {
    pub account: Option<Account>,
    pub agent_cap: Option<AgentCap>,
    pub agent_proposal: Option<AgentProposal>,
    pub agent_run: Option<AgentRun>,
    pub agent_settings: Option<AgentSettings>,
    pub agent_step: Option<AgentStep>,
    pub alert_rule: Option<AlertRule>,
    pub assistant_event: Option<AssistantEvent>,
    pub assistant_reply: Option<AssistantReply>,
    pub assistant_turn: Option<AssistantTurn>,
    pub business_check: Option<BusinessCheck>,
    pub call_exit: Option<CallExit>,
    pub call_placement: Option<CallPlacement>,
    pub call_reason: Option<CallReason>,
    pub call_size: Option<CallSize>,
    pub call_tax_estimate: Option<CallTaxEstimate>,
    pub call_tranche: Option<CallTranche>,
    pub capacity_factor: Option<CapacityFactor>,
    pub cash_move: Option<CashMove>,
    pub cash_total: Option<CashTotal>,
    pub charter: Option<Charter>,
    pub charter_article: Option<CharterArticle>,
    pub charter_decision: Option<CharterDecision>,
    pub charter_draft: Option<CharterDraft>,
    pub charter_finding: Option<CharterFinding>,
    pub charter_goal_read: Option<CharterGoalRead>,
    pub charter_math: Option<CharterMath>,
    pub charter_rule: Option<CharterRule>,
    pub charter_waiting: Option<CharterWaiting>,
    pub chat_line: Option<ChatLine>,
    pub check_input: Option<CheckInput>,
    pub checkup: Option<Checkup>,
    pub checkup_driver: Option<CheckupDriver>,
    pub checkup_history_diff: Option<CheckupHistoryDiff>,
    pub checkup_history_entry: Option<CheckupHistoryEntry>,
    pub checkup_input: Option<CheckupInput>,
    pub checkup_reason: Option<CheckupReason>,
    pub checkups: Option<Checkups>,
    pub compiled_line: Option<CompiledLine>,
    pub driver_input: Option<DriverInput>,
    pub drop_line: Option<DropLine>,
    pub entry: Option<Entry>,
    pub failure: Option<Failure>,
    pub failure_kind: Option<FailureKind>,
    pub goal_input: Option<GoalInput>,
    pub goal_math: Option<GoalMath>,
    pub headline: Option<Headline>,
    pub held_state: Option<HeldState>,
    pub holding: Option<Holding>,
    pub invest_alert: Option<InvestAlert>,
    pub invest_call: Option<InvestCall>,
    pub invest_call_score: Option<InvestCallScore>,
    pub invest_calls: Option<InvestCalls>,
    pub invest_goal: Option<InvestGoal>,
    pub local_proposal: Option<LocalProposal>,
    pub memory: Option<Memory>,
    pub new_memory: Option<NewMemory>,
    pub new_past_trade: Option<NewPastTrade>,
    pub new_trade: Option<NewTrade>,
    pub news: Option<News>,
    pub news_day: Option<NewsDay>,
    pub overnight_item: Option<OvernightItem>,
    pub own_model: Option<OwnModel>,
    pub own_rule: Option<OwnRule>,
    pub portfolio: Option<Portfolio>,
    pub record_trade: Option<RecordTrade>,
    pub recurring: Option<Recurring>,
    pub recurring_input: Option<RecurringInput>,
    pub rehearsal_drop: Option<RehearsalDrop>,
    pub review_answer: Option<ReviewAnswer>,
    pub risk_read: Option<RiskRead>,
    pub rule_condition: Option<RuleCondition>,
    pub rule_condition_input: Option<RuleConditionInput>,
    pub rule_input: Option<RuleInput>,
    pub rules_pack: Option<RulesPack>,
    pub scan_topic: Option<ScanTopic>,
    pub scenario: Option<Scenario>,
    pub steady: Option<Steady>,
    pub stress: Option<Stress>,
    pub stress_leg: Option<StressLeg>,
    pub stress_shock: Option<StressShock>,
    pub sync_result: Option<SyncResult>,
    pub tally: Option<Tally>,
    pub tally_message: Option<TallyMessage>,
    pub tally_sent: Option<TallySent>,
    pub tally_suggestion: Option<TallySuggestion>,
    pub tally_thread: Option<TallyThread>,
    pub thesis_archetype: Option<ThesisArchetype>,
    pub thesis_finding: Option<ThesisFinding>,
    pub topic_input: Option<TopicInput>,
    pub trade: Option<Trade>,
    pub trade_break: Option<TradeBreak>,
    pub trade_fill: Option<TradeFill>,
    pub trade_outcome: Option<TradeOutcome>,
    pub trades: Option<Trades>,
    pub trend_point: Option<TrendPoint>,
    pub value_change: Option<ValueChange>,
    pub value_trend: Option<ValueTrend>,
    pub watch_item: Option<WatchItem>,
    pub bi_text: Option<BiText>,
    pub blocked_member: Option<BlockedMember>,
    pub checkin: Option<Checkin>,
    pub community_me: Option<CommunityMe>,
    pub community_post: Option<CommunityPost>,
    pub community_profile: Option<CommunityProfile>,
    pub community_pulse: Option<CommunityPulse>,
    pub community_room_pulse: Option<CommunityRoomPulse>,
    pub community_space: Option<CommunitySpace>,
    pub community_thread: Option<CommunityThread>,
    pub community_topic: Option<CommunityTopic>,
    pub day_card: Option<DayCard>,
    pub exercise: Option<Exercise>,
    pub exercise_answer: Option<ExerciseAnswer>,
    pub exercise_run: Option<ExerciseRun>,
    pub feed_item_view: Option<FeedItemView>,
    pub gentle_checks: Option<GentleChecks>,
    pub glance: Option<Glance>,
    pub glance_day: Option<GlanceDay>,
    pub growth_path: Option<GrowthPath>,
    pub guide: Option<Guide>,
    pub guide_line: Option<GuideLine>,
    pub guide_version: Option<GuideVersion>,
    pub habit: Option<Habit>,
    pub habit_item: Option<HabitItem>,
    pub habit_keep: Option<HabitKeep>,
    pub journal_entry: Option<JournalEntry>,
    pub journey_privacy: Option<JourneyPrivacy>,
    pub knowledge_source: Option<KnowledgeSource>,
    pub knowledge_topic: Option<KnowledgeTopic>,
    pub letter: Option<Letter>,
    pub library_read: Option<LibraryRead>,
    pub link_candidate: Option<LinkCandidate>,
    pub live_event: Option<LiveEvent>,
    pub milestone_view: Option<MilestoneView>,
    pub mira_event: Option<MiraEvent>,
    pub mira_event_kind: Option<MiraEventKind>,
    pub mira_feedback: Option<MiraFeedback>,
    pub mira_message: Option<MiraMessage>,
    pub mira_page: Option<MiraPage>,
    pub mira_proposal: Option<MiraProposal>,
    pub mira_retry: Option<MiraRetry>,
    pub mira_source: Option<MiraSource>,
    pub mira_thread_summary: Option<MiraThreadSummary>,
    pub mira_unsent: Option<MiraUnsent>,
    pub note_line: Option<NoteLine>,
    pub note_message: Option<NoteMessage>,
    pub note_request: Option<NoteRequest>,
    pub note_request_outcome: Option<NoteRequestOutcome>,
    pub note_thread: Option<NoteThread>,
    pub note_thread_view: Option<NoteThreadView>,
    pub notes_inbox: Option<NotesInbox>,
    pub own_speech_part: Option<OwnSpeechPart>,
    pub own_voice: Option<OwnVoice>,
    pub path_enrollment: Option<PathEnrollment>,
    pub path_step: Option<PathStep>,
    pub paths: Option<Paths>,
    pub post_outcome: Option<PostOutcome>,
    pub private_moment_view: Option<PrivateMomentView>,
    pub provider_note: Option<ProviderNote>,
    pub ranked_post: Option<RankedPost>,
    pub record_item: Option<RecordItem>,
    pub record_line: Option<RecordLine>,
    pub reminder_prefs: Option<ReminderPrefs>,
    pub review_appraisal: Option<ReviewAppraisal>,
    pub review_desk: Option<ReviewDesk>,
    pub review_evidence: Option<ReviewEvidence>,
    pub review_source: Option<ReviewSource>,
    pub review_topic: Option<ReviewTopic>,
    pub shared_checkin: Option<SharedCheckin>,
    pub topic_view: Option<TopicView>,
}

#[doc(hidden)]
pub fn personal_type_codec_seam() -> Option<PersonalTypeCodecSeam> {
    None
}

/// What kind of failure. A plain enum, so Dart gets a plain enum (no
/// extra code generator); each kind maps to one message in the app.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FailureKind {
    /// Not a positive amount with at most two decimals.
    InvalidAmount,
    /// A withdrawal larger than the balance, pending entries included.
    Overdraft,
    /// The account is not on this device.
    AccountNotFound,
    /// The entry may already be on the server; it can't be cancelled.
    AlreadySent,
    /// A memory that breaks the record's rules (blank, too long, a bad
    /// kind or date, or a change its state does not allow).
    InvalidMemory,
    /// The memory is not on this device, or it was deleted.
    MemoryNotFound,
    /// A check-in that breaks its rules (a bad day, a mood or energy
    /// outside 1 to 5, or nothing said).
    InvalidCheckin,
    /// A message to Mira that cannot be sent (empty, too long, an unknown
    /// language), or a proposal that is no longer pending.
    InvalidMessage,
    /// A field-guide change that breaks its rules (a kind the section does
    /// not take, blank words, sharing the hard-day card, a line that is gone).
    InvalidGuide,
    /// An exercise or path change the rules refuse (a second active path,
    /// a step the path does not have).
    InvalidPractice,
    /// A community post or report the rules refuse (empty or too long, an
    /// unknown report reason).
    InvalidPost,
    /// A topic key outside the fixed list, or a bad source.
    InvalidTopic,
    /// A photo refused before it leaves the device; `code` is `type` or `size`.
    InvalidPhoto,
    /// Speech from an exact source refused; `code` says how (`wav`,
    /// `encoding`, `rate`, `base64`, `part`, `order`, `voice`, `truncated`).
    InvalidSpeech,
    /// An HR change its rules refuse; `code` names the rule
    /// (`blank_name`, `bad_date`, `not_allowed`, `no_organization`…).
    InvalidHr,
    /// A candidate's change the Careers rules refuse; `code` names the
    /// rule (`no_profile`, `posting_closed`, `already_applied`…).
    InvalidCareers,
    /// A Library change its rules refuse; `code` names the rule
    /// (`too_large`, `unreadable`, `name_taken`, `not_deleted`…).
    InvalidShelf,
    /// A Press change its rules refuse; `code` names the rule.
    InvalidPress,
    /// A Sentinel change its rules refuse; `code` names the rule
    /// (`bad_identifier`, `admin_only`, `no_organization`…).
    InvalidSentinel,
    /// An Ops change its rules refuse; `code` names the rule.
    InvalidOps,
    /// The database key did not open the file.
    StoreLocked,
    /// Sign in again; nothing on the device is lost.
    SignedOut,
    /// No connection; queued entries stay queued.
    Offline,
    /// The server refused; `code` says why.
    Rejected,
    /// The server failed; worth retrying later.
    Server,
    /// A local database failure.
    Store,
    /// The on-device voice engine refused; `code` says how
    /// (`unsupported_lang`, `safety`, `nothing_to_say`, `too_long`,
    /// `missing_asset`, `asset_hash`, `busy`, `cancelled`, `model`).
    LocalVoice,
}

/// Why a call failed: thrown as an exception in Dart.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Failure {
    pub kind: FailureKind,
    /// The server's stable code (`overdraft`, `otp_expired`…), or empty.
    pub code: String,
}

impl Failure {
    pub(crate) fn of(kind: FailureKind) -> Self {
        Self {
            kind,
            code: String::new(),
        }
    }
}

#[cfg(not(feature = "all-products"))]
pub(crate) fn unsupported_product<T>() -> Result<T, Failure> {
    Err(Failure {
        kind: FailureKind::Server,
        code: "unsupported_product".to_owned(),
    })
}

impl From<CoreError> for Failure {
    fn from(e: CoreError) -> Self {
        match e {
            CoreError::InvalidAmount => Self::of(FailureKind::InvalidAmount),
            CoreError::Overdraft => Self::of(FailureKind::Overdraft),
            CoreError::AccountNotFound => Self::of(FailureKind::AccountNotFound),
            CoreError::AlreadySent => Self::of(FailureKind::AlreadySent),
            CoreError::InvalidMemory => Self::of(FailureKind::InvalidMemory),
            CoreError::MemoryNotFound => Self::of(FailureKind::MemoryNotFound),
            CoreError::InvalidCheckin => Self::of(FailureKind::InvalidCheckin),
            CoreError::InvalidMessage => Self::of(FailureKind::InvalidMessage),
            CoreError::InvalidGuide => Self::of(FailureKind::InvalidGuide),
            CoreError::InvalidPractice => Self::of(FailureKind::InvalidPractice),
            CoreError::InvalidPost => Self::of(FailureKind::InvalidPost),
            CoreError::InvalidTopic => Self::of(FailureKind::InvalidTopic),
            CoreError::InvalidPhoto(code) => Self {
                kind: FailureKind::InvalidPhoto,
                code,
            },
            CoreError::InvalidSpeech(code) => Self {
                kind: FailureKind::InvalidSpeech,
                code,
            },
            CoreError::InvalidHr(code) => Self {
                kind: FailureKind::InvalidHr,
                code,
            },
            CoreError::InvalidCareers(code) => Self {
                kind: FailureKind::InvalidCareers,
                code,
            },
            CoreError::InvalidShelf(code) => Self {
                kind: FailureKind::InvalidShelf,
                code,
            },
            CoreError::InvalidPress(code) => Self {
                kind: FailureKind::InvalidPress,
                code,
            },
            CoreError::InvalidOps(code) => Self {
                kind: FailureKind::InvalidOps,
                code,
            },
            CoreError::InvalidSentinel(code) => Self {
                kind: FailureKind::InvalidSentinel,
                code,
            },
            CoreError::StoreLocked => Self::of(FailureKind::StoreLocked),
            CoreError::SignedOut => Self::of(FailureKind::SignedOut),
            CoreError::Offline => Self::of(FailureKind::Offline),
            CoreError::Rejected(code) => Self {
                kind: FailureKind::Rejected,
                code,
            },
            CoreError::Server(code) => Self {
                kind: FailureKind::Server,
                code,
            },
            CoreError::Store(code) => Self {
                kind: FailureKind::Store,
                code,
            },
        }
    }
}

/// Deposit or withdrawal.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CashMove {
    /// Money in.
    Deposit,
    /// Money out.
    Withdrawal,
}

/// One account on the ledger screen.
#[derive(Debug, Clone)]
pub struct Account {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub currency: String,
    /// What the server last confirmed.
    pub synced_balance: String,
    /// Synced plus pending entries; shown as "after pending entries".
    pub projected_balance: String,
    pub pending_count: u32,
}

/// Cash in one currency across every account. Currencies never mix.
#[derive(Debug, Clone)]
pub struct CashTotal {
    pub currency: String,
    pub synced: String,
    pub projected: String,
    pub pending_count: u32,
    pub accounts: u32,
}

/// One ledger line.
#[derive(Debug, Clone)]
pub struct Entry {
    pub id: String,
    pub kind: String,
    pub amount: String,
    pub currency: String,
    pub balance_after: Option<String>,
    pub note: Option<String>,
    pub created_at: String,
    /// `synced`, `pending` or `rejected`.
    pub state: String,
    pub error: Option<String>,
    /// Pending and never sent: the app may offer to cancel it.
    pub cancellable: bool,
}

/// What kind of [`MiraEvent`]: a plain enum, so every language gets one.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MiraEventKind {
    /// The member's message is stored (`message_id`).
    Member,
    /// More of the reply (`text`): append it.
    Delta,
    /// Mira is looking something up (`tools`).
    Busy,
    /// Throw away what streamed so far.
    Restart,
    /// The reply is `text` instead.
    Replace,
    /// The reply is complete and stored (`message_id`, `proposals`).
    Done,
}

/// One event while Mira answers. Fields beyond `kind` are filled as the
/// kind says.
#[derive(Debug, Clone)]
pub struct MiraEvent {
    pub kind: MiraEventKind,
    pub text: String,
    pub message_id: Option<String>,
    pub tools: Vec<String>,
    pub proposals: Vec<MiraProposal>,
    /// A `delta` or `replace` the server marked part of a safety reply
    /// (ADR-0004, decision 4): pass it to the call's `reply_delta`.
    pub safety: bool,
}

pub use dutiva_types::wellness::{
    BlockedMember, CommunityMe, CommunityTopic, DayCard, ExerciseAnswer, GentleChecks, GlanceDay,
    GuideLine, GuideVersion, Habit, JournalEntry, Letter, LinkCandidate, MilestoneView,
    MiraMessage, MiraPage, MiraProposal, MiraSource, MiraThreadSummary, MiraUnsent, NoteMessage,
    NoteRequest, NoteThread, NoteThreadView, NotesInbox, OwnVoice, PathEnrollment, RecordItem,
    RecordLine, TopicView,
};

// flutter_rust_bridge's mirrors compile-check these shared Wellness records
// and let the monolithic surface pass the core's own types.

/// Something Mira proposed. Only `memory` proposals can be kept natively
/// for now; the others wait for their screens.
#[frb(mirror(MiraProposal))]
pub struct _MiraProposal {
    /// Its place in the reply's list, for keeping or declining it.
    pub index: u32,
    /// `memory`, `guide_line`, `exercise`, `screening` or `path`.
    pub kind: String,
    /// The proposed words (a memory or a guide line).
    pub content: Option<String>,
    /// For a guide line: the section (`s1`..`s9`, never `s6`).
    pub guide_section: Option<String>,
    /// For a guide line: its kind (`sign`, `move`, `reason`, `note`).
    pub guide_kind: Option<String>,
    /// For an exercise: its slug in the catalogue.
    pub exercise_slug: Option<String>,
    /// For a path: its slug in the catalogue.
    pub path_slug: Option<String>,
    /// `pending`, `accepted` or `declined`.
    pub status: String,
    /// For a kept memory: `account` or `device`.
    pub scope: Option<String>,
}

/// One message in the conversation.
#[frb(mirror(MiraMessage))]
pub struct _MiraMessage {
    /// The server's id.
    pub id: String,
    /// `member` or `mira`.
    pub role: String,
    /// The words, as stored (Mira's are the guarded, final text).
    pub content: String,
    /// RFC 3339.
    pub created_at: String,
    /// What Mira proposed in this reply, with the member's answer.
    pub proposals: Vec<MiraProposal>,
    /// Photos the member's message carried (the server keeps the count,
    /// never the photos).
    pub image_count: u32,
    /// The knowledge a knowledge-backed reply named at its end — only a
    /// `mira` message carries them, whatever a member's `meta` holds.
    pub sources: Vec<MiraSource>,
}

/// One knowledge entry a reply cited (`meta.sources`): what the reply
/// drew on, so the member can read it too. A member read opens the
/// library, a topic its Knowledge Centre page, and a corpus source the
/// original it names.
#[frb(mirror(MiraSource))]
pub struct _MiraSource {
    /// The read's, chunk's or topic page's slug.
    pub slug: String,
    /// Its title, shown to the member.
    pub title: String,
    /// `member`, `corpus` or `topic` — anything else is dropped.
    pub kind: String,
    /// Who published it (corpus sources); the wire's `sourceLabel`.
    pub source_label: Option<String>,
    /// Where the original lives (corpus sources); `sourceUrl`.
    pub source_url: Option<String>,
}

/// A page of the conversation, oldest first.
#[frb(mirror(MiraPage))]
pub struct _MiraPage {
    /// The messages, oldest first.
    pub messages: Vec<MiraMessage>,
    /// Earlier messages exist: ask again with `before` = the first one's time.
    pub has_more: bool,
}

/// A crisis turn the device still holds unsent (ADR-0005, decision 3):
/// written before the send is tried, cleared when the turn lands or the
/// member removes it. One per thread, in the encrypted vault, so a
/// restart loses neither the member's words nor the route it took.
#[frb(mirror(MiraUnsent))]
pub struct _MiraUnsent {
    /// The thread the turn belongs to — empty when the member wrote it
    /// before any thread could be had (Mira opened offline); the next
    /// [`Core::mira_thread`] moves it onto the real one.
    pub thread_id: String,
    /// The member's words, trimmed (may be empty when photos carry it).
    pub text: String,
    /// `en` or `fr`.
    pub lang: String,
    /// The photos as picked, at most [`MAX_PHOTOS`].
    pub photos: Vec<Vec<u8>>,
    /// The crisis flags the device's rule found in the words.
    pub self_harm: bool,
    /// Harm-to-others flag.
    pub others: bool,
    /// When it was held (RFC 3339).
    pub held_at: String,
    /// Held longer than [`UNSENT_MAX_AGE_SECS`]: it no longer sends by
    /// itself — the bubble offers "Send now" and "Remove" instead.
    pub stale: bool,
}

/// One line as the guide shows it.
#[frb(mirror(GuideLine))]
pub struct _GuideLine {
    /// The device's id, kept by the server.
    pub id: String,
    /// `s1`..`s9`.
    pub section: String,
    /// `sign`, `move`, `reason`, `note` or `letter`.
    pub kind: String,
    /// The member's words.
    pub body: String,
    /// For a day-modes line: `full`, `steady` or `low`.
    pub mode: Option<String>,
    /// `member`, or `mira_proposed` for a line the member took from Mira.
    pub source: String,
    /// Not affirmed for [`STILL_TRUE_DAYS`]: ask "Still true?".
    pub still_true_due: bool,
    /// Saved here; the server does not have this version yet.
    pub pending_sync: bool,
    /// What it points at: `practice`, `exercise`, `path`, `read`, `habit`
    /// or `record`, with [`GuideLine::link_ref`].
    pub link_type: Option<String>,
    /// The linked thing's id or slug.
    pub link_ref: Option<String>,
    /// For a move in s5: the sign it answers (a live sign only).
    pub pair_id: Option<String>,
    /// "In my provider notes" (s9, s5 and s8 lines only).
    pub provider_include: bool,
}

/// One earlier version of the guide.
#[frb(mirror(GuideVersion))]
pub struct _GuideVersion {
    /// Its id.
    pub id: String,
    /// When it was kept (RFC 3339).
    pub created_at: String,
    /// `restore` for a version made by bringing one back; else none.
    pub reason: Option<String>,
    /// How many lines it holds.
    pub line_count: u32,
}

/// One step's answer, for the reflection a finished run keeps.
#[frb(mirror(ExerciseAnswer))]
pub struct _ExerciseAnswer {
    /// The step as shown.
    pub step: String,
    /// What the member wrote (blank is no answer).
    pub note: String,
}

/// The member on a path.
#[frb(mirror(PathEnrollment))]
pub struct _PathEnrollment {
    /// The enrolment's id.
    pub id: String,
    /// The path.
    pub path_id: String,
    /// `active` or `finished` (`dropped` ones are not shown).
    pub status: String,
    /// The steps checked so far.
    pub done_positions: Vec<u32>,
    /// RFC 3339.
    pub started_at: String,
    /// RFC 3339, when the last step was checked; `None` while the path
    /// is active. The server writes it when a path finishes (and clears
    /// it when one reopens), and the read brings it back, so a finished
    /// path can be dated by its finish, never its start. A finished
    /// path with no finish date names no moment.
    pub finished_at: Option<String>,
}

/// The member's own provider, as the settings screen shows it.
#[frb(mirror(OwnVoice))]
pub struct _OwnVoice {
    /// The API's base, as kept (`https://openrouter.ai/api/v1`).
    pub url: String,
    /// Its host, for the screen's plain words ("goes to openrouter.ai").
    pub host: String,
    /// A key is kept (never shown again).
    pub has_key: bool,
    /// The speaking model (`openai/gpt-4o-mini-tts`).
    pub tts_model: String,
    /// The voice's name at that provider (`alloy`).
    pub voice: String,
    /// The listening model (`openai/whisper-1`).
    pub stt_model: String,
    /// Her voice is the member's provider.
    pub speak: bool,
    /// Her ears are the member's provider.
    pub listen: bool,
}

/// One conversation, for the list of them.
#[frb(mirror(MiraThreadSummary))]
pub struct _MiraThreadSummary {
    /// The server's id.
    pub id: String,
    /// Its title, when it has one of its own (not the default).
    pub title: Option<String>,
    /// Its newest message as plain text, at most about 60 characters.
    pub preview: Option<String>,
    /// Who wrote that message (`member` or `mira`).
    pub preview_role: Option<String>,
    /// That message carried a photo.
    pub has_photo: bool,
    /// When it was last active (RFC 3339).
    pub last_at: String,
}

/// The member's place in the community.
#[frb(mirror(CommunityMe))]
pub struct _CommunityMe {
    /// Their handle, if they chose one.
    pub handle: Option<String>,
    /// `active`, `held` or `rejected`.
    pub handle_status: Option<String>,
    /// `new`, `established` or `restricted`.
    pub tier: String,
    /// Posting is paused until this time (RFC 3339).
    pub muted_until: Option<String>,
    /// The account cannot post.
    pub suspended: bool,
    /// The rooms they joined.
    pub joined: Vec<String>,
}

/// One topic in the server's fixed, moderated list (ADR-0009). The
/// member picks theirs in Story; the pick itself never leaves the
/// device.
#[frb(mirror(CommunityTopic))]
pub struct _CommunityTopic {
    /// Stable key (`sleep`, `grief`…).
    pub key: String,
    /// Its name, English.
    pub name_en: String,
    /// Its name, French.
    pub name_fr: String,
    /// Its place in the list.
    pub position: i64,
}

/// A request to write, as the member may see it.
#[frb(mirror(NoteRequest))]
pub struct _NoteRequest {
    /// The request's id.
    pub id: String,
    /// Who asked.
    pub sender_handle: String,
    /// Why they are reaching out.
    pub body: String,
    /// `pending` (incoming), or `rejected` / `expired` (the member's own).
    pub status: String,
    /// When it was sent (RFC 3339).
    pub created_at: String,
    /// A photo with it, if any.
    pub media_path: Option<String>,
}

/// A thread in the inbox.
#[frb(mirror(NoteThread))]
pub struct _NoteThread {
    /// The thread's id.
    pub id: String,
    /// The other member's handle.
    pub other_handle: String,
    /// The newest message's time, if any.
    pub last_at: Option<String>,
    /// The newest message is from the other member (the app compares it
    /// with when the member last looked).
    pub last_from_them: bool,
}

/// Someone the member blocked.
#[frb(mirror(BlockedMember))]
pub struct _BlockedMember {
    /// Opaque: what `unblock` takes. Not shown.
    pub key: String,
    /// Their handle, if known.
    pub handle: Option<String>,
}

/// The notes inbox.
#[frb(mirror(NotesInbox))]
pub struct _NotesInbox {
    /// Requests waiting for the member's answer.
    pub incoming: Vec<NoteRequest>,
    /// The member's own requests that were refused or expired.
    pub sent: Vec<NoteRequest>,
    /// Conversations, newest first.
    pub threads: Vec<NoteThread>,
    /// People the member blocked.
    pub blocked: Vec<BlockedMember>,
}

/// One note in a thread.
#[frb(mirror(NoteMessage))]
pub struct _NoteMessage {
    /// The note's id.
    pub id: String,
    /// Its author's handle.
    pub handle_text: String,
    /// The words.
    pub body: String,
    /// `published`, or the member's own `held`, `removed`, `rejected`…
    pub status: String,
    /// Why, for the member's own unpublished note.
    pub status_reason: Option<String>,
    /// The member wrote it.
    pub mine: bool,
    /// RFC 3339.
    pub created_at: String,
    /// A photo with it, if any.
    pub media_path: Option<String>,
}

/// A thread opened: the other member and the notes, oldest first.
#[frb(mirror(NoteThreadView))]
pub struct _NoteThreadView {
    /// The other member's handle.
    pub other_handle: String,
    /// The member blocked them.
    pub blocked: bool,
    /// The notes, oldest first.
    pub messages: Vec<NoteMessage>,
    /// Older notes exist (ask with `before` = the first one's time).
    pub has_more: bool,
}

/// This week's Sunday letter.
#[frb(mirror(Letter))]
pub struct _Letter {
    /// `2026-W45`.
    pub week_key: String,
    /// Mira's words.
    pub body: String,
    /// The language it was written in.
    pub lang: String,
}

/// One habit, as the day shows it.
#[frb(mirror(Habit))]
pub struct _Habit {
    /// The device's id, kept by the server.
    pub id: String,
    /// Its name.
    pub name: String,
    /// Its low-battery version, if the member gave one.
    pub small_version: Option<String>,
    /// Ticked on the day asked for.
    pub done: bool,
    /// Saved here; the server does not have this version yet.
    pub pending_sync: bool,
}

/// One day of the week strip.
#[frb(mirror(GlanceDay))]
pub struct _GlanceDay {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// The day's mood, if a check-in gave one.
    pub mood: Option<u8>,
}

/// One past day, for "Your days".
#[frb(mirror(DayCard))]
pub struct _DayCard {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// Its mood, if given.
    pub mood: Option<u8>,
    /// Its energy, if given.
    pub energy: Option<u8>,
    /// Its note, if written.
    pub note: Option<String>,
    /// Its day mode, if picked.
    pub day_mode: Option<String>,
    /// The habits kept that day, by name.
    pub kept: Vec<String>,
    /// The journal entries written that day (the member's own day), newest
    /// first.
    pub entries: Vec<JournalEntry>,
}

/// One journal entry (the journal module writes them).
#[frb(mirror(JournalEntry))]
pub struct _JournalEntry {
    /// The device's id, kept by the server.
    pub id: String,
    /// The member's words.
    pub body: String,
    /// Mira may read it.
    pub shared_with_mira: bool,
    /// RFC 3339.
    pub created_at: String,
    /// Saved here; the server does not have this version yet.
    pub pending_sync: bool,
}

/// One item on the record.
#[frb(mirror(RecordItem))]
pub struct _RecordItem {
    /// The device's id, kept by the server.
    pub id: String,
    /// One of the record kinds (`KINDS` in `dutiva-core`).
    pub kind: String,
    /// Its name.
    pub title: String,
    /// The member's note, if any.
    pub note: Option<String>,
    /// `YYYY-MM-DD`, if given.
    pub occurred_on: Option<String>,
    /// Mira may read it.
    pub mira_shared: bool,
    /// RFC 3339.
    pub created_at: String,
    /// Saved here; the server does not have this version yet.
    pub pending_sync: bool,
}

/// A milestone the member marked in Story.
#[frb(mirror(MilestoneView))]
pub struct _MilestoneView {
    /// The device's id.
    pub id: String,
    /// The member's words ("Back at work, three days a week").
    pub text: String,
    /// The day they chose, `YYYY-MM-DD`.
    pub day: String,
    /// RFC 3339.
    pub created_at: String,
    /// The post it became, once shared — set by the core when the
    /// member shares it themselves.
    pub shared_post_id: Option<String>,
}

/// One topic the member is working on.
#[frb(mirror(TopicView))]
pub struct _TopicView {
    /// A key from the server's fixed list (`sleep`, `grief`…).
    pub key: String,
    /// `member` or `mira` (a suggestion they confirmed).
    pub source: String,
    /// RFC 3339.
    pub created_at: String,
}

/// Gentle checks on a line being written (the web's FG1, FG4 and FG7):
/// offers only, each dismissible, none blocking a save.
#[frb(mirror(GentleChecks))]
pub struct _GentleChecks {
    /// FG1: more than 20 words in a line that is not a note or a letter.
    pub too_long: bool,
    /// FG4: the line with its grading words put more kindly, if it has any.
    pub kinder: Option<String>,
    /// FG7: it names a diagnosis or a medicine, which belongs in the
    /// member's record with its own sharing switch.
    pub names_label: bool,
    /// FG3: a move that needs a good day to start (an hour, a workout, the
    /// whole house); a low-battery version could help.
    pub needs_full_day: bool,
}

/// One item of Your record, as the provider notes list it.
#[frb(mirror(RecordLine))]
pub struct _RecordLine {
    /// `condition`, `medication`, `provider`, `treatment` or `event`.
    pub kind: String,
    /// Its name.
    pub title: String,
    /// `YYYY-MM-DD`, if given.
    pub occurred_on: Option<String>,
    /// The member's note, if any.
    pub note: Option<String>,
}

/// FG5's suggestion: a move that names something it could link to.
#[frb(mirror(LinkCandidate))]
pub struct _LinkCandidate {
    /// `habit`, `exercise` or `practice`.
    pub link_type: String,
    /// The habit's id, the exercise's slug or the pause's id.
    pub link_ref: String,
    /// What it is called (a habit's name, an exercise's title; a pause's id).
    pub label: String,
}

/// What `mira_retry_unsent` did.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MiraRetry {
    /// The send ran to its end; the hold is cleared.
    Sent,
    /// The member stopped the stream; the hold stays.
    Stopped,
    /// The newest page already held the words (a lost response): the
    /// hold cleared without a second send.
    AlreadySent,
    /// Past the age limit and not forced: it waits for the member.
    Stale,
    /// Nothing is held for the thread.
    NotHeld,
}

#[cfg(feature = "wellness")]
pub(crate) fn mira_event(e: dutiva_core::MiraEvent) -> MiraEvent {
    use dutiva_core::MiraEvent as E;
    let mut out = MiraEvent {
        kind: MiraEventKind::Restart,
        text: String::new(),
        message_id: None,
        tools: Vec::new(),
        proposals: Vec::new(),
        safety: false,
    };
    match e {
        E::Member { message_id } => {
            out.kind = MiraEventKind::Member;
            out.message_id = Some(message_id);
        }
        E::Delta { text, safety } => {
            out.kind = MiraEventKind::Delta;
            out.text = text;
            out.safety = safety;
        }
        E::Busy { tools } => {
            out.kind = MiraEventKind::Busy;
            out.tools = tools;
        }
        E::Restart => {}
        E::Replace { text, safety } => {
            out.kind = MiraEventKind::Replace;
            out.text = text;
            out.safety = safety;
        }
        E::Done {
            message_id,
            proposals,
        } => {
            out.kind = MiraEventKind::Done;
            out.message_id = Some(message_id);
            out.proposals = proposals;
        }
    }
    out
}

/// The field guide: every live line in order, and the sections Mira may
/// read (never `s6`).
#[derive(Debug, Clone)]
pub struct Guide {
    pub lines: Vec<GuideLine>,
    pub shared: Vec<String>,
}

#[cfg(feature = "wellness")]
pub(crate) fn guide_view(g: dutiva_core::GuideView) -> Guide {
    Guide {
        lines: g.lines,
        shared: g.shared,
    }
}

/// A guided exercise from the catalogue, in both languages.
#[derive(Debug, Clone)]
pub struct Exercise {
    pub id: String,
    pub slug: String,
    pub title_en: String,
    pub title_fr: String,
    pub summary_en: String,
    pub summary_fr: String,
    pub steps_en: Vec<String>,
    pub steps_fr: Vec<String>,
    pub category: String,
    /// Each step's writing field, as the core's rule offers it (English steps).
    pub writing_en: Vec<bool>,
    /// Each step's writing field (French steps).
    pub writing_fr: Vec<bool>,
}

#[cfg(feature = "wellness")]
pub(crate) fn exercise(e: dutiva_core::practice::Exercise) -> Exercise {
    let writing = |steps: &[String]| steps.iter().map(|s| e.wants_writing(s)).collect();
    Exercise {
        writing_en: writing(&e.steps.en),
        writing_fr: writing(&e.steps.fr),
        id: e.id,
        slug: e.slug,
        title_en: e.title.en,
        title_fr: e.title.fr,
        summary_en: e.summary.en,
        summary_fr: e.summary.fr,
        steps_en: e.steps.en,
        steps_fr: e.steps.fr,
        category: e.category,
    }
}

/// A run Mira suggested and the member started.
#[derive(Debug, Clone)]
pub struct ExerciseRun {
    pub run_id: String,
    pub exercise: Exercise,
}

/// One step of a path.
#[derive(Debug, Clone)]
pub struct PathStep {
    pub position: u32,
    pub title_en: String,
    pub title_fr: String,
    pub body_en: String,
    pub body_fr: String,
    pub exercise_slug: Option<String>,
}

/// A path in the catalogue.
#[derive(Debug, Clone)]
pub struct GrowthPath {
    pub id: String,
    pub slug: String,
    pub title_en: String,
    pub title_fr: String,
    pub summary_en: String,
    pub summary_fr: String,
    pub theme: String,
    pub steps: Vec<PathStep>,
}

/// The paths and the member's place on them.
#[derive(Debug, Clone)]
pub struct Paths {
    pub paths: Vec<GrowthPath>,
    pub enrollments: Vec<PathEnrollment>,
}

#[cfg(feature = "wellness")]
pub(crate) fn paths_view(v: dutiva_core::practice::PathsView) -> Paths {
    Paths {
        paths: v
            .paths
            .into_iter()
            .map(|p| GrowthPath {
                id: p.id,
                slug: p.slug,
                title_en: p.title.en,
                title_fr: p.title.fr,
                summary_en: p.summary.en,
                summary_fr: p.summary.fr,
                theme: p.theme,
                steps: p
                    .steps
                    .into_iter()
                    .map(|s| PathStep {
                        position: s.position,
                        title_en: s.title.en,
                        title_fr: s.title.fr,
                        body_en: s.body.en,
                        body_fr: s.body.fr,
                        exercise_slug: s.exercise_slug,
                    })
                    .collect(),
            })
            .collect(),
        enrollments: v.enrollments,
    }
}

/// A room.
#[derive(Debug, Clone)]
pub struct CommunitySpace {
    pub id: String,
    pub slug: String,
    pub kind: String,
    pub name_en: String,
    pub name_fr: String,
    pub desc_en: Option<String>,
    pub desc_fr: Option<String>,
    pub prompt_en: Option<String>,
    pub prompt_fr: Option<String>,
    pub is_public: bool,
}

/// A post or a reply. `mine` marks the member's own; no author id leaves
/// the core.
#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, Clone)]
pub struct CommunityPost {
    pub id: String,
    pub space_id: String,
    pub parent_id: Option<String>,
    pub handle_text: String,
    pub body: String,
    pub status: String,
    pub status_reason: Option<String>,
    pub is_bot: bool,
    pub is_prompt: bool,
    pub pinned: bool,
    pub mine: bool,
    /// The member may edit it (the core's rule).
    pub editable: bool,
    pub created_at: String,
    pub published_at: Option<String>,
    pub edited_at: Option<String>,
    /// A photo with it (`photo_url` shows it).
    pub media_path: Option<String>,
    /// The judge's topic labels, from the server's fixed list.
    pub topics: Vec<String>,
    /// About self-harm or suicide: never in For you, under the cover in
    /// rooms.
    pub hard_topic: bool,
    /// `post` or `milestone` — a shared milestone's own card style.
    pub kind: String,
    /// The date the member chose for a shared milestone, `YYYY-MM-DD`.
    pub milestone_on: Option<String>,
    /// The member holds it.
    pub held: bool,
    /// The member saved it to the private shelf.
    pub saved: bool,
    /// How many held it — only ever on the member's own post.
    pub hold_count: Option<i64>,
}

#[cfg(feature = "wellness")]
pub(crate) fn community_space(s: dutiva_core::community::Space) -> CommunitySpace {
    CommunitySpace {
        id: s.id,
        slug: s.slug,
        kind: s.kind,
        name_en: s.name_en,
        name_fr: s.name_fr,
        desc_en: s.desc_en,
        desc_fr: s.desc_fr,
        prompt_en: s.prompt_en,
        prompt_fr: s.prompt_fr,
        is_public: s.is_public,
    }
}

#[cfg(feature = "wellness")]
pub(crate) fn community_post(p: dutiva_core::community::Post) -> CommunityPost {
    CommunityPost {
        id: p.id,
        space_id: p.space_id,
        parent_id: p.parent_id,
        handle_text: p.handle_text,
        body: p.body,
        status: p.status,
        status_reason: p.status_reason,
        is_bot: p.is_bot,
        is_prompt: p.is_prompt,
        pinned: p.pinned,
        mine: p.mine,
        editable: p.editable,
        created_at: p.created_at,
        published_at: p.published_at,
        edited_at: p.edited_at,
        media_path: p.media_path,
        topics: p.topics,
        hard_topic: p.hard_topic,
        kind: p.kind,
        milestone_on: p.milestone_on,
        held: p.held,
        saved: p.saved,
        hold_count: p.hold_count,
    }
}

/// One circle in today's shared check-in row.
#[derive(Debug, Clone)]
pub struct SharedCheckin {
    pub id: String,
    pub handle_text: String,
    pub mood: String,
    pub line: Option<String>,
    pub status: String,
    pub created_at: String,
    pub published_at: Option<String>,
    /// The member's own circle.
    pub mine: bool,
    /// Already opened today, kept on this device only.
    pub opened: bool,
    /// The member holds it.
    pub held: bool,
}

/// A handle's profile: only what the member chose to show. No counts,
/// dates, trust or follower lists.
#[derive(Debug, Clone)]
pub struct CommunityProfile {
    pub handle: String,
    pub about: String,
    pub following: bool,
    pub mine: bool,
    pub milestones: Vec<CommunityPost>,
    pub posts: Vec<CommunityPost>,
}

#[cfg(feature = "wellness")]
pub(crate) fn shared_checkin(c: dutiva_core::community::SharedCheckin) -> SharedCheckin {
    SharedCheckin {
        id: c.id,
        handle_text: c.handle_text,
        mood: c.mood,
        line: c.line,
        status: c.status,
        created_at: c.created_at,
        published_at: c.published_at,
        mine: c.mine,
        opened: c.opened,
        held: c.held,
    }
}

#[cfg(feature = "wellness")]
pub(crate) fn community_profile(p: dutiva_core::community::Profile) -> CommunityProfile {
    CommunityProfile {
        handle: p.handle,
        about: p.about,
        following: p.following,
        mine: p.mine,
        milestones: p.milestones.into_iter().map(community_post).collect(),
        posts: p.posts.into_iter().map(community_post).collect(),
    }
}

/// A post as For you shows it, with why it's here.
#[derive(Debug, Clone)]
pub struct RankedPost {
    pub post: CommunityPost,
    /// The first overlapping topic — "Because you follow sleep".
    pub reason: Option<String>,
}

#[cfg(feature = "wellness")]
pub(crate) fn private_moment(m: dutiva_core::moments::PrivateMoment) -> PrivateMomentView {
    use dutiva_core::moments::PrivateMoment as M;
    let mut v = PrivateMomentView {
        kind: String::new(),
        checkin_done: false,
        days_ago: 0,
        day: None,
        milestone_id: None,
        text: None,
        habits: vec![],
    };
    match m {
        M::CheckinToday { done } => {
            v.kind = "checkin_today".into();
            v.checkin_done = done;
        }
        M::WeekAgo { days, day } => {
            v.kind = "week_ago".into();
            v.days_ago = days;
            v.day = Some(day);
        }
        M::MilestoneShare { id, text, day } => {
            v.kind = "milestone_share".into();
            v.milestone_id = Some(id);
            v.text = Some(text);
            v.day = Some(day);
        }
        M::MiraLine { line } => {
            v.kind = "mira_line".into();
            v.text = Some(line);
        }
        M::Habits { open } => {
            v.kind = "habits".into();
            v.habits = open
                .into_iter()
                .map(|(id, name, small_version)| HabitItem {
                    id,
                    name,
                    small_version,
                })
                .collect();
        }
    }
    v
}

#[cfg(feature = "wellness")]
pub(crate) fn feed_item(i: dutiva_core::moments::FeedItem) -> FeedItemView {
    use dutiva_core::moments::FeedItem as F;
    match i {
        F::Post(r) => FeedItemView {
            kind: "post".into(),
            post: Some(community_post(r.post)),
            reason: r.reason,
            moment: None,
        },
        F::Moment(m) => FeedItemView {
            kind: "moment".into(),
            post: None,
            reason: None,
            moment: Some(private_moment(m)),
        },
        F::CheckinLink => FeedItemView {
            kind: "checkin_link".into(),
            post: None,
            reason: None,
            moment: None,
        },
    }
}

/// One of today's small kindnesses in a Habits moment.
#[derive(Debug, Clone)]
pub struct HabitItem {
    pub id: String,
    pub name: String,
    pub small_version: Option<String>,
}

/// A private moment in the feed, flat: `kind` says which
/// (`checkin_today`, `week_ago`, `milestone_share`, `mira_line`,
/// `habits`); only its fields are set.
#[derive(Debug, Clone)]
pub struct PrivateMomentView {
    pub kind: String,
    /// `checkin_today`: the check-in is done.
    pub checkin_done: bool,
    /// `week_ago`: 7, 30 or 365.
    pub days_ago: i64,
    /// `week_ago`/`milestone_share`: the day, `YYYY-MM-DD`.
    pub day: Option<String>,
    /// `milestone_share`: the vault milestone's id.
    pub milestone_id: Option<String>,
    /// `milestone_share`/`mira_line`: the words.
    pub text: Option<String>,
    /// `habits`: the unticked kindnesses.
    pub habits: Vec<HabitItem>,
}

/// The feed, whole: a ranked post, a private moment, or the check-in
/// link. `kind` is `post`, `moment` or `checkin_link`.
#[derive(Debug, Clone)]
pub struct FeedItemView {
    pub kind: String,
    pub post: Option<CommunityPost>,
    /// `post`: the first overlapping topic ("Because you follow sleep").
    pub reason: Option<String>,
    pub moment: Option<PrivateMomentView>,
}

/// A thread: its first post and its replies, oldest first.
#[derive(Debug, Clone)]
pub struct CommunityThread {
    pub first: CommunityPost,
    pub replies: Vec<CommunityPost>,
}

/// What the server decided about a post. `crisis`: show support (9-8-8).
#[derive(Debug, Clone)]
pub struct PostOutcome {
    pub status: String,
    pub post_id: Option<String>,
    pub reason: Option<String>,
    pub crisis: bool,
}

/// What the server said about a request to write.
#[derive(Debug, Clone)]
pub struct NoteRequestOutcome {
    pub status: String,
    pub reason: Option<String>,
    pub crisis: bool,
}

/// One read on the library's shelf.
#[derive(Debug, Clone)]
pub struct LibraryRead {
    pub slug: String,
    pub title: String,
    pub body: String,
    pub source_label: Option<String>,
    pub source_url: Option<String>,
    pub theme: Option<String>,
    pub exercise_slug: Option<String>,
    /// Reading time (200 words a minute, at least one).
    pub minutes: u32,
}

/// A source a Knowledge Centre topic is written from.
#[derive(Debug, Clone)]
pub struct KnowledgeSource {
    pub title: String,
    pub author: Option<String>,
    pub publisher: Option<String>,
    pub url: Option<String>,
    pub lang: Option<String>,
    pub used_for_en: String,
    pub used_for_fr: String,
    pub published_en: Option<String>,
    pub published_fr: Option<String>,
    pub jurisdiction_en: Option<String>,
    pub jurisdiction_fr: Option<String>,
    pub limits_en: Option<String>,
    pub limits_fr: Option<String>,
}

/// A Knowledge Centre topic.
#[derive(Debug, Clone)]
pub struct KnowledgeTopic {
    pub slug: String,
    pub area: String,
    pub title_en: String,
    pub title_fr: String,
    pub summary_en: String,
    pub summary_fr: String,
    pub body_en: String,
    pub body_fr: String,
    pub sureness_en: String,
    pub sureness_fr: String,
    pub differences_en: Option<String>,
    pub differences_fr: Option<String>,
    pub read_slug: Option<String>,
    pub draft: bool,
    pub sources: Vec<KnowledgeSource>,
}

#[cfg(feature = "wellness")]
pub(crate) fn knowledge_topic(t: dutiva_core::library::KnowledgeTopic) -> KnowledgeTopic {
    let split = |b: Option<dutiva_core::practice::Bilingual>| match b {
        Some(b) => (Some(b.en), Some(b.fr)),
        None => (None, None),
    };
    let (differences_en, differences_fr) = split(t.differences);
    KnowledgeTopic {
        slug: t.slug,
        area: t.area,
        title_en: t.title.en,
        title_fr: t.title.fr,
        summary_en: t.summary.en,
        summary_fr: t.summary.fr,
        body_en: t.body.en,
        body_fr: t.body.fr,
        sureness_en: t.sureness.en,
        sureness_fr: t.sureness.fr,
        differences_en,
        differences_fr,
        read_slug: t.read_slug,
        draft: t.draft,
        sources: t
            .sources
            .into_iter()
            .map(|s| {
                let (published_en, published_fr) = split(s.published);
                let (jurisdiction_en, jurisdiction_fr) = split(s.jurisdiction);
                let (limits_en, limits_fr) = split(s.limits);
                KnowledgeSource {
                    title: s.title,
                    author: s.author,
                    publisher: s.publisher,
                    url: s.url,
                    lang: s.lang,
                    used_for_en: s.used_for.en,
                    used_for_fr: s.used_for.fr,
                    published_en,
                    published_fr,
                    jurisdiction_en,
                    jurisdiction_fr,
                    limits_en,
                    limits_fr,
                }
            })
            .collect(),
    }
}

/// What a live watch reports.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LiveEvent {
    Live,
    Changed,
    Ended,
}

#[cfg(feature = "wellness")]
pub(crate) fn live_event(e: dutiva_core::live::LiveEvent) -> LiveEvent {
    match e {
        dutiva_core::live::LiveEvent::Live => LiveEvent::Live,
        dutiva_core::live::LiveEvent::Changed => LiveEvent::Changed,
        dutiva_core::live::LiveEvent::Ended => LiveEvent::Ended,
    }
}

/// One joined room's newest post, for the pulse.
#[derive(Debug, Clone)]
pub struct CommunityRoomPulse {
    pub space: CommunitySpace,
    pub post: CommunityPost,
}

/// The community on Today.
#[derive(Debug, Clone)]
pub struct CommunityPulse {
    pub square: Option<CommunitySpace>,
    pub posts: Vec<CommunityPost>,
    pub week_count: u32,
    pub rooms: Vec<CommunityRoomPulse>,
}

/// One sentence in the member's own voice: its lip track (JSON, version 1)
/// and its WAV.
#[derive(Debug, Clone)]
pub struct OwnSpeechPart {
    pub track: String,
    pub wav: Vec<u8>,
}

/// The member's answer on one of Mira's replies.
#[derive(Debug, Clone)]
pub struct MiraFeedback {
    pub message_id: String,
    /// `helpful` or `unhelpful`.
    pub signal: String,
}

/// A habit kept in the glance's window, with how many days.
#[derive(Debug, Clone)]
pub struct HabitKeep {
    pub name: String,
    pub days: u32,
}

/// The last seven days, counting today: only what was done.
#[derive(Debug, Clone)]
pub struct Glance {
    pub week: Vec<GlanceDay>,
    pub checkins: u32,
    /// Tenths: 34 is 3.4.
    pub mood_avg_tenths: Option<u32>,
    pub energy_avg_tenths: Option<u32>,
    pub habit_keeps: Vec<HabitKeep>,
    pub keeps: u32,
    pub empty: bool,
    pub low_days: u32,
    pub low_kept: u32,
}

/// Which parts of the journey Mira may read (S7): one switch per part.
#[derive(Debug, Clone)]
pub struct JourneyPrivacy {
    /// The twelve-week mood chart: the member's check-ins.
    pub mood_chart: bool,
    /// The milestone timeline: the moments from Your record.
    pub milestones: bool,
    /// The journal pages.
    pub journal: bool,
    /// The patterns Mira noticed: her pattern memories.
    pub patterns: bool,
}

#[cfg(feature = "wellness")]
pub(crate) fn journey_privacy(p: dutiva_core::account::JourneyPrivacy) -> JourneyPrivacy {
    JourneyPrivacy {
        mood_chart: p.mood_chart,
        milestones: p.milestones,
        journal: p.journal,
        patterns: p.patterns,
    }
}

/// A check-in note in the provider notes.
#[derive(Debug, Clone)]
pub struct NoteLine {
    pub day: String,
    pub note: String,
}

/// What the provider notes hold: the member's words and counts.
#[derive(Debug, Clone)]
pub struct ProviderNote {
    pub days: u32,
    pub checkins: u32,
    pub mood_avg_tenths: Option<u32>,
    pub energy_avg_tenths: Option<u32>,
    pub guide_lines: Vec<String>,
    pub notes: Vec<NoteLine>,
    pub habits: Vec<HabitKeep>,
    /// Everything on Your record, by kind.
    pub record: Vec<RecordLine>,
}

/// One text in both languages.
#[derive(Debug, Clone)]
pub struct BiText {
    pub en: String,
    pub fr: String,
}

#[cfg(feature = "wellness")]
fn bi_text(b: dutiva_core::practice::Bilingual) -> BiText {
    BiText { en: b.en, fr: b.fr }
}

/// A passage a draft rests on.
#[derive(Debug, Clone)]
pub struct ReviewEvidence {
    pub quote: String,
    pub line: Option<u32>,
    pub supports: String,
}

/// A source's appraisal on the review desk.
#[derive(Debug, Clone)]
pub struct ReviewAppraisal {
    pub source_key: String,
    pub source_title: String,
    pub source_url: Option<String>,
    pub license: Option<String>,
    pub source_type: String,
    pub published: BiText,
    pub jurisdiction: BiText,
    pub strengths: BiText,
    pub limits: BiText,
    pub not_for: BiText,
    pub approved: bool,
    pub evidence: Vec<ReviewEvidence>,
    pub flags: Vec<String>,
    pub review_note: Option<String>,
}

/// A source a topic cites, on the desk.
#[derive(Debug, Clone)]
pub struct ReviewSource {
    pub key: String,
    pub title: String,
    pub license: Option<String>,
    pub approved: bool,
}

/// A topic on the review desk.
#[derive(Debug, Clone)]
pub struct ReviewTopic {
    pub slug: String,
    pub area: String,
    pub title: BiText,
    pub summary: BiText,
    pub body: BiText,
    pub sureness: BiText,
    pub differences: Option<BiText>,
    pub published: bool,
    pub evidence: Vec<ReviewEvidence>,
    pub flags: Vec<String>,
    pub review_note: Option<String>,
    pub sources: Vec<ReviewSource>,
}

/// The review desk.
#[derive(Debug, Clone)]
pub struct ReviewDesk {
    pub appraisals: Vec<ReviewAppraisal>,
    pub topics: Vec<ReviewTopic>,
}

#[cfg(feature = "wellness")]
fn review_evidence(e: Vec<dutiva_core::library::Evidence>) -> Vec<ReviewEvidence> {
    e.into_iter()
        .map(|e| ReviewEvidence {
            quote: e.quote,
            line: e.line,
            supports: e.supports,
        })
        .collect()
}

#[cfg(feature = "wellness")]
pub(crate) fn review_desk(d: dutiva_core::library::ReviewDesk) -> ReviewDesk {
    ReviewDesk {
        appraisals: d
            .appraisals
            .into_iter()
            .map(|a| ReviewAppraisal {
                source_key: a.source_key,
                source_title: a.source_title,
                source_url: a.source_url,
                license: a.license,
                source_type: a.source_type,
                published: bi_text(a.published),
                jurisdiction: bi_text(a.jurisdiction),
                strengths: bi_text(a.strengths),
                limits: bi_text(a.limits),
                not_for: bi_text(a.not_for),
                approved: a.approved,
                evidence: review_evidence(a.evidence),
                flags: a.flags,
                review_note: a.review_note,
            })
            .collect(),
        topics: d
            .topics
            .into_iter()
            .map(|t| ReviewTopic {
                slug: t.slug,
                area: t.area,
                title: bi_text(t.title),
                summary: bi_text(t.summary),
                body: bi_text(t.body),
                sureness: bi_text(t.sureness),
                differences: t.differences.map(bi_text),
                published: t.published,
                evidence: review_evidence(t.evidence),
                flags: t.flags,
                review_note: t.review_note,
                sources: t
                    .sources
                    .into_iter()
                    .map(|s| ReviewSource {
                        key: s.key,
                        title: s.title,
                        license: s.license,
                        approved: s.approved,
                    })
                    .collect(),
            })
            .collect(),
    }
}

/// The member's reminder settings (Wellness): one quiet daily push at
/// `time_local` (`HH:MM`) on `days` (Monday 1 … Sunday 64; 127 is every
/// day), paused through `quiet_until` (`YYYY-MM-DD`) when set.
#[derive(Debug, Clone)]
pub struct ReminderPrefs {
    pub checkin: bool,
    pub habits: bool,
    pub time_local: String,
    pub days: u8,
    pub quiet_until: Option<String>,
}

/// One day's check-in (Wellness): how the member is arriving, in their
/// own words. Mood and energy are 1 to 5; the app shows words, never the
/// number.
#[derive(Debug, Clone)]
pub struct Checkin {
    /// `YYYY-MM-DD`, the member's own calendar day.
    pub day: String,
    pub mood: Option<u8>,
    pub energy: Option<u8>,
    /// 1 (quiet) to 5 (too much); the app shows words, never the number.
    pub sensory_load: Option<u8>,
    /// Mira may read this check-in ("Mira may read"); false is "Just me".
    pub mira_reads: bool,
    pub note: Option<String>,
    /// `full`, `steady` or `low`, when the member picked one.
    pub day_mode: Option<String>,
    /// Saved here; the server does not have this version yet.
    pub pending_sync: bool,
    /// The server refused this version, with its code; saving again retries.
    pub refused: Option<String>,
}

#[cfg(feature = "wellness")]
pub(crate) fn checkin(c: dutiva_core::CheckinView) -> Checkin {
    Checkin {
        day: c.day,
        mood: c.mood,
        energy: c.energy,
        sensory_load: c.sensory_load,
        mira_reads: c.mira_reads,
        note: c.note,
        day_mode: c.day_mode,
        pending_sync: c.pending_sync,
        refused: c.refused,
    }
}

/// Today, as Invest's steadying rules see it (ADR-0013): how the holder
/// feels about money today, whether to ask, and whether amounts are
/// hidden. On this device only; never synced.
#[derive(Debug, Clone)]
pub struct Steady {
    /// `YYYY-MM-DD`, the holder's own calendar day.
    pub day: String,
    /// `settled`, `uneasy`, `anxious` or `skipped`; none before an answer.
    pub feeling: Option<String>,
    /// Show the question on Today.
    pub ask: bool,
    /// Show states and percentages instead of amounts.
    pub amounts_hidden: bool,
    /// The holder chose to see amounts anyway, today only.
    pub amounts_shown_today: bool,
    /// The daily check-in is on (the default).
    pub checkin_on: bool,
    /// "Hide dollar amounts", every day.
    pub hide_amounts: bool,
}

#[cfg(feature = "invest")]
pub(crate) fn steady(v: dutiva_core::SteadyView) -> Steady {
    Steady {
        day: v.day,
        feeling: v.feeling,
        ask: v.ask,
        amounts_hidden: v.amounts_hidden,
        amounts_shown_today: v.amounts_shown_today,
        checkin_on: v.checkin_on,
        hide_amounts: v.hide_amounts,
    }
}

/// A change said in words (Invest): `up`, `down` or `flat` (under
/// 0.05 %), and its size in percent, one decimal, never signed.
#[derive(Debug, Clone)]
pub struct ValueChange {
    pub direction: String,
    pub pct: String,
}

#[cfg(feature = "invest")]
fn value_change(c: dutiva_core::Change) -> ValueChange {
    ValueChange {
        direction: c.direction,
        pct: c.pct,
    }
}

/// One holding, marked at the last price the device read (Invest).
/// Amounts are in the portfolio's base currency.
#[derive(Debug, Clone)]
pub struct Holding {
    pub id: String,
    pub account_id: String,
    pub account_name: String,
    pub symbol: String,
    /// The company or fund's name; the ticker when the feed has none.
    pub name: String,
    pub asset_class: String,
    pub quantity: String,
    /// None without an exchange rate.
    pub value: Option<String>,
    /// Value less what was paid, signed.
    pub gain: Option<String>,
    pub gain_change: Option<ValueChange>,
    /// Share of the whole book, cash included, in percent.
    pub share_pct: Option<String>,
    /// The share the holder aims for.
    pub target_pct: Option<String>,
    /// `snapshot`, `last_price` or `avg_cost`.
    pub price_source: String,
}

#[cfg(feature = "invest")]
pub(crate) fn holding(h: dutiva_core::HoldingView) -> Holding {
    Holding {
        id: h.id,
        account_id: h.account_id,
        account_name: h.account_name,
        symbol: h.symbol,
        name: h.name,
        asset_class: h.asset_class,
        quantity: h.quantity,
        value: h.value,
        gain: h.gain,
        gain_change: h.gain_change.map(value_change),
        share_pct: h.share_pct,
        target_pct: h.target_pct,
        price_source: h.price_source,
    }
}

/// The book marked at the last prices (Invest): the total, holdings and
/// cash, what the holdings cost, and every holding, biggest share first.
#[derive(Debug, Clone)]
pub struct Portfolio {
    pub base_currency: String,
    /// None when any part has no exchange rate.
    pub total: Option<String>,
    pub holdings_value: Option<String>,
    pub cash: Option<String>,
    pub paid: Option<String>,
    pub vs_paid: Option<ValueChange>,
    pub holdings: Vec<Holding>,
    /// Symbols with no price, valued at what was paid.
    pub unpriced: Vec<String>,
    /// Currencies with no rate to the base currency.
    pub unconverted: Vec<String>,
    pub prices_at: Option<String>,
    /// None before the first sync.
    pub read_at: Option<String>,
}

#[cfg(feature = "invest")]
pub(crate) fn portfolio(p: dutiva_core::PortfolioView) -> Portfolio {
    Portfolio {
        base_currency: p.base_currency,
        total: p.total,
        holdings_value: p.holdings_value,
        cash: p.cash,
        paid: p.paid,
        vs_paid: p.vs_paid.map(value_change),
        holdings: p.holdings.into_iter().map(holding).collect(),
        unpriced: p.unpriced,
        unconverted: p.unconverted,
        prices_at: p.prices_at,
        read_at: p.read_at,
    }
}

/// One entry tranche in a server-computed call (Invest, ADR-0036).
#[derive(Debug, Clone)]
pub struct CallTranche {
    pub n: u32,
    pub level: Option<String>,
    pub basis: String,
    pub when: String,
    pub open: bool,
    pub amount_base: Option<String>,
    pub quantity: Option<String>,
}

/// Non-registered sell context kept with a call.
#[derive(Debug, Clone)]
pub struct CallTaxEstimate {
    pub quantity: Option<String>,
    pub estimated_gain_base: Option<String>,
    pub base_currency: String,
    pub estimated_gain_listing: Option<String>,
    pub listing_currency: String,
    pub superficial_loss_start: Option<String>,
    pub superficial_loss_end: Option<String>,
}

/// One call's exit lines.
#[derive(Debug, Clone)]
pub struct CallExit {
    pub trailing_line: Option<String>,
    pub reference_high: Option<String>,
    pub normal_drop_pct: Option<String>,
    pub trim_above_pct: Option<String>,
    pub trim_to_pct: Option<String>,
    pub let_run: bool,
    pub review_date: Option<String>,
    pub tax: Option<CallTaxEstimate>,
}

/// What sized a call.
#[derive(Debug, Clone)]
pub struct CallSize {
    pub budget_base: Option<String>,
    pub bound: String,
    pub tier: String,
    pub cost_cap_pct: Option<String>,
    pub market_cap_pct: Option<String>,
    pub sell_quantity: Option<String>,
}

/// Where the server would place a call.
#[derive(Debug, Clone)]
pub struct CallPlacement {
    pub account_id: Option<String>,
    pub account_type: Option<String>,
    pub rule: Option<String>,
    pub prefers: Option<String>,
    pub listing_currency: String,
    pub conversion: bool,
    pub orderable: bool,
}

/// Why the server stands where it does.
#[derive(Debug, Clone)]
pub struct CallReason {
    pub code: String,
    pub value: Option<String>,
    pub limit: Option<String>,
}

/// One live server-computed call.
#[derive(Debug, Clone)]
pub struct InvestCall {
    pub id: String,
    pub symbol: String,
    pub asset_class: String,
    pub stance: String,
    pub reasons: Vec<CallReason>,
    pub entry: Vec<CallTranche>,
    pub exit: Option<CallExit>,
    pub size: CallSize,
    pub placement: CallPlacement,
    pub defaults_used: bool,
    pub missing: Vec<String>,
    pub mark: Option<String>,
    pub mark_as_of: Option<String>,
    pub sleeve: Option<String>,
    pub benchmark_symbol: Option<String>,
    pub benchmark_mark: Option<String>,
    pub issued_at: String,
}

#[cfg(feature = "invest")]
fn invest_call(c: dutiva_core::InvestCallView) -> InvestCall {
    InvestCall {
        id: c.id,
        symbol: c.symbol,
        asset_class: c.asset_class,
        stance: c.stance,
        reasons: c
            .reasons
            .into_iter()
            .map(|r| CallReason {
                code: r.code,
                value: r.value,
                limit: r.limit,
            })
            .collect(),
        entry: c
            .entry
            .into_iter()
            .map(|t| CallTranche {
                n: t.n,
                level: t.level,
                basis: t.basis,
                when: t.when,
                open: t.open,
                amount_base: t.amount_base,
                quantity: t.quantity,
            })
            .collect(),
        exit: c.exit.map(|x| CallExit {
            trailing_line: x.trailing_line,
            reference_high: x.reference_high,
            normal_drop_pct: x.normal_drop_pct,
            trim_above_pct: x.trim_above_pct,
            trim_to_pct: x.trim_to_pct,
            let_run: x.let_run,
            review_date: x.review_date,
            tax: x.tax.map(|t| CallTaxEstimate {
                quantity: t.quantity,
                estimated_gain_base: t.estimated_gain_base,
                base_currency: t.base_currency,
                estimated_gain_listing: t.estimated_gain_listing,
                listing_currency: t.listing_currency,
                superficial_loss_start: t.superficial_loss_start,
                superficial_loss_end: t.superficial_loss_end,
            }),
        }),
        size: CallSize {
            budget_base: c.size.budget_base,
            bound: c.size.bound,
            tier: c.size.tier,
            cost_cap_pct: c.size.cost_cap_pct,
            market_cap_pct: c.size.market_cap_pct,
            sell_quantity: c.size.sell_quantity,
        },
        placement: CallPlacement {
            account_id: c.placement.account_id,
            account_type: c.placement.account_type,
            rule: c.placement.rule,
            prefers: c.placement.prefers,
            listing_currency: c.placement.listing_currency,
            conversion: c.placement.conversion,
            orderable: c.placement.orderable,
        },
        defaults_used: c.defaults_used,
        missing: c.missing,
        mark: c.mark,
        mark_as_of: c.mark_as_of,
        sleeve: c.sleeve,
        benchmark_symbol: c.benchmark_symbol,
        benchmark_mark: c.benchmark_mark,
        issued_at: c.issued_at,
    }
}

/// One call's measured result at a horizon.
#[derive(Debug, Clone)]
pub struct InvestCallScore {
    pub call_id: String,
    pub horizon_months: u32,
    pub symbol: String,
    pub asset_class: String,
    pub stance: String,
    pub reasons: Vec<String>,
    pub sleeve: Option<String>,
    pub benchmark_symbol: Option<String>,
    pub symbol_return_pct: Option<String>,
    pub benchmark_return_pct: Option<String>,
    pub excess_vs_benchmark_pct: Option<String>,
    pub excess_vs_doing_nothing_pct: Option<String>,
    pub measured_at: String,
}

#[cfg(feature = "invest")]
fn invest_score(s: dutiva_core::InvestCallScoreView) -> InvestCallScore {
    InvestCallScore {
        call_id: s.call_id,
        horizon_months: s.horizon_months,
        symbol: s.symbol,
        asset_class: s.asset_class,
        stance: s.stance,
        reasons: s.reasons,
        sleeve: s.sleeve,
        benchmark_symbol: s.benchmark_symbol,
        symbol_return_pct: s.symbol_return_pct,
        benchmark_return_pct: s.benchmark_return_pct,
        excess_vs_benchmark_pct: s.excess_vs_benchmark_pct,
        excess_vs_doing_nothing_pct: s.excess_vs_doing_nothing_pct,
        measured_at: s.measured_at,
    }
}

/// Invest's calls and their measured track record.
#[derive(Debug, Clone)]
pub struct InvestCalls {
    pub current: Vec<InvestCall>,
    pub scores: Vec<InvestCallScore>,
    /// The themes Tally researches.
    pub idea_themes: Vec<String>,
    /// Whether the holder edited the themes.
    pub idea_themes_customized: bool,
    pub read_at: Option<String>,
}

#[cfg(feature = "invest")]
pub(crate) fn invest_calls(v: dutiva_core::InvestCallsView) -> InvestCalls {
    InvestCalls {
        current: v.current.into_iter().map(invest_call).collect(),
        scores: v.scores.into_iter().map(invest_score).collect(),
        idea_themes: v.idea_themes,
        idea_themes_customized: v.idea_themes_customized,
        read_at: v.read_at,
    }
}

pub use dutiva_types::invest::{
    CheckInput, CheckupReason, CompiledLine, DriverInput, GoalInput, HeldState, NewPastTrade,
    NewTrade, OvernightItem, RecordTrade, RecurringInput, RuleCondition, RuleConditionInput,
    RuleInput, StressLeg, TallySent, TopicInput, TradeBreak, TradeOutcome, TrendPoint,
};

// flutter_rust_bridge's mirrors compile-check these shared Invest records
// and let the monolithic surface pass the core's own types.

/// One day on the trend.
#[frb(mirror(TrendPoint))]
pub struct _TrendPoint {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// The book's value that day, exact.
    pub value: String,
}

/// One thing that changed overnight, in the holder's language.
#[frb(mirror(OvernightItem))]
pub struct _OvernightItem {
    /// Server id.
    pub id: String,
    /// The server's words.
    pub text: String,
}

/// One holding under a "what if".
#[frb(mirror(StressLeg))]
pub struct _StressLeg {
    /// Ticker.
    pub symbol: String,
    /// The company or fund's name.
    pub name: String,
    /// Its value now, in the base currency.
    pub before: Option<String>,
    /// Its value under the shocks.
    pub after: Option<String>,
    /// After less before, signed.
    pub change: Option<String>,
}

/// A trade the holder drafts.
#[frb(mirror(NewTrade))]
pub struct _NewTrade {
    /// An active account.
    pub account_id: String,
    /// Ticker.
    pub symbol: String,
    /// As on the server.
    pub asset_class: String,
    /// `buy` or `sell`.
    pub side: String,
    /// Units.
    pub quantity: String,
    /// `paper` (practice) or `live` (real).
    pub mode: String,
    /// `market` or `limit`.
    pub order_type: String,
    /// Needed for a limit order.
    pub limit_price: Option<String>,
    /// The price the holder expects.
    pub requested_price: Option<String>,
    /// The holder's own words.
    pub note: Option<String>,
}

/// A trade already made elsewhere, recorded after the fact.
#[frb(mirror(NewPastTrade))]
pub struct _NewPastTrade {
    /// An active account.
    pub account_id: String,
    /// Ticker.
    pub symbol: String,
    /// As on the server.
    pub asset_class: String,
    /// `buy` or `sell`.
    pub side: String,
    /// Units.
    pub quantity: String,
    /// The price per unit it went through at.
    pub price: String,
    /// The day, `YYYY-MM-DD`, never in the future; today when none.
    pub filled_on: Option<String>,
}

/// What the holder sends with "I made this trade".
#[frb(mirror(RecordTrade))]
pub struct _RecordTrade {
    /// The price they got; the price asked when none.
    pub price: Option<String>,
    /// Their reason, for a trade outside the plan.
    pub reason: Option<String>,
    /// What they expect to happen (optional).
    pub expected: Option<String>,
    /// Their reason for going past a rule they set.
    pub glass_reason: Option<String>,
    /// The rules that reason is for (the outcome's `needs`).
    pub glass: Vec<String>,
}

/// One part of the Charter's answer: a way the trade is outside the plan,
/// or a rule it goes past (`PlanBreak`, the Invest repo's
/// `src/data/charterTypes.ts`). Each field is set only for the keys that
/// carry it.
#[frb(mirror(TradeBreak))]
pub struct _TradeBreak {
    /// `tier_cap`, `unchecked`, `drawdown_sell`, `monthly_limit`,
    /// `momentum`, `momentum_unknown`, `headline` or `quiet_hours`.
    pub key: String,
    /// The instrument.
    pub symbol: Option<String>,
    /// Its share of the portfolio after the trade (`tier_cap`).
    pub after_pct: Option<String>,
    /// The share the Charter allows new money to take it to (`tier_cap`).
    pub limit_pct: Option<String>,
    /// How far the portfolio is below its high (`drawdown_sell`).
    pub drawdown_pct: Option<String>,
    /// Out-of-plan trades passed this month, and the cap
    /// (`monthly_limit`).
    pub used: Option<u32>,
    /// The cap.
    pub limit: Option<u32>,
    /// The run's length in days (`momentum`, `momentum_unknown`).
    pub days: Option<u32>,
    /// How much it rose (`momentum`).
    pub rose_pct: Option<String>,
    /// How fresh the headline is (`headline`).
    pub hours: Option<u32>,
    /// Quiet hours, `HH:MM` (`quiet_hours`).
    pub from: Option<String>,
    /// Quiet hours' end.
    pub to: Option<String>,
}

/// How "I made this trade" went: the server's answer, in parts.
#[frb(mirror(TradeOutcome))]
pub struct _TradeOutcome {
    /// `done` (recorded; the book is read again), `cooling` (the wait has
    /// started, until `cooling_until`), `needs_reason` (outside the plan:
    /// say why), `reason_short` (fewer than `min_words`), `waiting` (the
    /// wait isn't over), `guardrail` (it goes past a rule the holder set:
    /// say why, for each of `needs`).
    pub kind: String,
    /// The end of the cooling-off.
    pub cooling_until: Option<String>,
    /// The fewest words a reason takes.
    pub min_words: u32,
    /// What the holder wrote in their Charter about these, to read again.
    pub words: Vec<String>,
    /// How it is outside the plan.
    pub breaks: Vec<TradeBreak>,
    /// The rules it goes past.
    pub glass: Vec<TradeBreak>,
    /// The rules still needing a reason.
    pub needs: Vec<String>,
}

/// A recurring contribution to add (no `id`) or change.
#[frb(mirror(RecurringInput))]
pub struct _RecurringInput {
    /// The one to change; none to add one.
    pub id: Option<String>,
    /// An active account.
    pub account_id: String,
    /// In the account's currency.
    pub amount: String,
    /// `weekly` or `monthly`.
    pub cadence: String,
    /// The first (or next) day, `YYYY-MM-DD`; unchanged when none, today
    /// for a new one. Its day of the month anchors the schedule.
    pub next_run_on: Option<String>,
    /// Paused when false.
    pub enabled: bool,
}

/// Why a check-up shows what it shows, as parts the app puts in words.
#[frb(mirror(CheckupReason))]
pub struct _CheckupReason {
    /// `none` (nothing to add), `waiting` (questions waiting, nothing
    /// checked yet), `ok_waiting` (nothing reached, but questions are
    /// waiting), `reached` (a check was reached) or `healing` (nothing
    /// reached now; it heals after more clean checks).
    pub kind: String,
    /// Questions waiting for an answer.
    pub waiting: u32,
    /// For `reached`: `break` or `drift`.
    pub bucket: Option<String>,
    /// For `reached`: `no`, or `unsure` (twice).
    pub answer: Option<String>,
    /// For `reached`: the question.
    pub question: Option<String>,
    /// For `healing`: clean checks still to come.
    pub heal_left: u32,
}

/// A goal as the holder writes it.
#[frb(mirror(GoalInput))]
pub struct _GoalInput {
    /// The goal being changed; `None` for a new one.
    pub id: Option<String>,
    /// The holder's name for it.
    pub title: String,
    /// What it measures: `book_value`, `cash_pct`, `max_weight_pct`,
    /// `unrealized_gain_pct`, `thesis_coverage` or `position_count`.
    pub metric: String,
    /// `gte` (at least) or `lte` (at most).
    pub op: String,
    /// The target, as typed.
    pub target: String,
    /// By when (`YYYY-MM-DD`), when there is a day.
    pub deadline: Option<String>,
}

/// A topic as the holder writes it.
#[frb(mirror(TopicInput))]
pub struct _TopicInput {
    /// The topic being changed; `None` for a new one.
    pub id: Option<String>,
    /// `economy`, `policy`, `sector`, `currency`, `geopolitical` or
    /// `company`.
    pub theme: String,
    /// `tailwind`, `headwind` or `monitor`.
    pub direction: String,
    /// The holdings it touches; none for the whole portfolio.
    pub symbols: Vec<String>,
    /// What to keep an eye on, in the holder's words.
    pub note: Option<String>,
}

/// One condition of an alert rule.
#[frb(mirror(RuleCondition))]
pub struct _RuleCondition {
    /// Its id within the rule (alerts follow it, so a renamed condition
    /// doesn't fire again).
    pub id: String,
    /// One of `RULE_METRICS`.
    pub metric: String,
    /// `lt` (below), `gt` (above) or `between`.
    pub op: String,
    /// The threshold, as a plain number (`5.5`, `-3`).
    pub value: String,
    /// The other end, for `between`.
    pub value2: Option<String>,
    /// What the alert says when it fires.
    pub title: String,
}

/// One condition as the holder writes it.
#[frb(mirror(RuleConditionInput))]
pub struct _RuleConditionInput {
    /// The condition being changed; `None` for a new one.
    pub id: Option<String>,
    /// One of `RULE_METRICS`.
    pub metric: String,
    /// `lt`, `gt` or `between`.
    pub op: String,
    /// The threshold, as typed (`5,5` reads as 5.5).
    pub value: String,
    /// The other end, for `between`.
    pub value2: Option<String>,
    /// What the alert says when it fires.
    pub title: String,
}

/// An alert rule as the holder writes it.
#[frb(mirror(RuleInput))]
pub struct _RuleInput {
    /// The rule being changed; `None` for a new one.
    pub id: Option<String>,
    /// The holder's name for it.
    pub name: String,
    /// `manual`, `daily`, `weekly` or `monthly`.
    pub cadence: String,
    /// Whether it runs.
    pub enabled: bool,
    /// Everything held and watched.
    pub watchlist: bool,
    /// Tickers it watches by name.
    pub symbols: Vec<String>,
    /// Its conditions, one to six.
    pub conditions: Vec<RuleConditionInput>,
}

/// A holding and the state of its check-up, for Today.
#[frb(mirror(HeldState))]
pub struct _HeldState {
    /// Ticker.
    pub symbol: String,
    /// As on the server.
    pub asset_class: String,
    /// Its check-up's shown status; `unscanned` without one.
    pub state: String,
    /// Its check-up, when there is one.
    pub checkup_id: Option<String>,
}

/// One thing that must go right, as the holder writes it.
#[frb(mirror(DriverInput))]
pub struct _DriverInput {
    /// The driver being kept; `None` for a new one.
    pub id: Option<String>,
    /// In the holder's words (240 characters at most).
    pub text: String,
    /// One of `DRIVER_CATEGORIES`.
    pub category: String,
    /// A milestone's date to check it by (`YYYY-MM-DD`).
    pub checkpoint_date: Option<String>,
}

/// A business check (a deal-breaker or an early warning) as the holder
/// writes it: the question asked, and how its condition is measured.
#[frb(mirror(CheckInput))]
pub struct _CheckInput {
    /// The check being changed; `None` for a new one.
    pub id: Option<String>,
    /// `break` (a deal-breaker) or `drift` (an early warning).
    pub bucket: String,
    /// The question (yes means the reason still holds).
    pub question: String,
    /// The condition in the holder's own words, when they give some.
    pub label: Option<String>,
    /// The driver it tests.
    pub driver_id: Option<String>,
    /// What it measures ("Gross margin").
    pub metric: Option<String>,
    /// One of `TRIGGER_OPERATORS`.
    pub operator: Option<String>,
    /// The level, as typed (a number, or a few words).
    pub threshold: Option<String>,
    /// Its unit ("%").
    pub unit: Option<String>,
    /// One of `TRIGGER_PERSISTENCE`.
    pub persistence: Option<String>,
    /// One of `TRIGGER_SOURCES`.
    pub source: Option<String>,
}

/// How sending a message went.
#[frb(mirror(TallySent))]
pub struct _TallySent {
    /// `reply` (Tally answered; the thread is read again) or `crisis`
    /// (the message carried a crisis signal: it was not sent, or the
    /// server answered with its fixed words).
    pub kind: String,
    /// The thread it landed in; none for a crisis turn kept on the
    /// device.
    pub thread_id: Option<String>,
    /// A crisis turn about someone else being hurt: 911 first.
    pub others: bool,
}

/// The whole book's value over the daily checks (Invest).
#[derive(Debug, Clone)]
pub struct ValueTrend {
    pub currency: Option<String>,
    pub latest: Option<String>,
    pub latest_day: Option<String>,
    /// The latest value against the one before.
    pub since_last: Option<ValueChange>,
    pub points: Vec<TrendPoint>,
    /// The first point against the last.
    pub over: Option<ValueChange>,
    /// The market index over the same days, said in words.
    pub index: Option<ValueChange>,
    pub index_symbol: String,
}

#[cfg(feature = "invest")]
pub(crate) fn value_trend(t: dutiva_core::ValueTrend) -> ValueTrend {
    ValueTrend {
        currency: t.currency,
        latest: t.latest,
        latest_day: t.latest_day,
        since_last: t.since_last.map(value_change),
        points: t.points,
        over: t.over.map(value_change),
        index: t.index.map(value_change),
        index_symbol: t.index_symbol,
    }
}

/// One headline, as a row shows it (Invest).
#[derive(Debug, Clone)]
pub struct Headline {
    pub id: String,
    /// Word for word.
    pub title: String,
    /// Set only for a link a browser may open (`http`, `https`).
    pub url: Option<String>,
    pub source: Option<String>,
    pub published_at: Option<String>,
    /// `event`, `news`, `view`, `move` or `filing`.
    pub kind: String,
    /// The instrument's chip; none for the general market.
    pub symbol: Option<String>,
    pub via_theme: Option<String>,
}

/// One day of headlines (Invest).
#[derive(Debug, Clone)]
pub struct NewsDay {
    /// `today`, `yesterday`, `earlier` or `undated`.
    pub when: String,
    /// `YYYY-MM-DD`, the holder's day; none when undated.
    pub day: Option<String>,
    pub rows: Vec<Headline>,
}

/// Headlines for Today or one holding (Invest).
#[derive(Debug, Clone)]
pub struct News {
    /// `owned`, `market` or `holding`.
    pub scope: String,
    /// Today draws none: `anxious` or `drop`.
    pub hidden: Option<String>,
    pub empty: bool,
    pub days: Vec<NewsDay>,
    pub more: u32,
    pub can_show_fewer: bool,
    /// A holding's price stories, folded last.
    pub price: Vec<Headline>,
    pub no_business: bool,
    pub paywalled_hidden: u32,
    pub paywalled_sources: Vec<String>,
    pub show_paywalled: bool,
    pub muted: Vec<String>,
    pub read_at: Option<String>,
}

#[cfg(feature = "invest")]
pub(crate) fn headline(h: dutiva_core::HeadlineView) -> Headline {
    Headline {
        id: h.id,
        title: h.title,
        url: h.url,
        source: h.source,
        published_at: h.published_at,
        kind: h.kind,
        symbol: h.symbol,
        via_theme: h.via_theme,
    }
}

/// One thing left before signing, or worth improving (Invest).
#[derive(Debug, Clone)]
pub struct CharterFinding {
    pub id: String,
    pub severity: String,
    pub article: String,
    pub subject: Option<String>,
    pub count: Option<u32>,
}

/// One line of what an article's answers became: a number the app
/// measures, a rule it checks, or a reason it shows back. The app words
/// `key` and fills it with `args` (decimal numbers, days, names).
#[frb(mirror(CompiledLine))]
pub struct _CompiledLine {
    /// `number`, `rule` or `reason`.
    pub kind: String,
    /// What it says, e.g. `runway`, `sleeve_band`, `reason`.
    pub key: String,
    /// What fills it, in order.
    pub args: Vec<String>,
}

/// One of the draft's ten articles (Invest).
#[derive(Debug, Clone)]
pub struct CharterArticle {
    pub id: String,
    pub errors: u32,
    pub warns: u32,
    pub compiled: Vec<CompiledLine>,
}

/// One capacity factor's points (Invest).
#[derive(Debug, Clone)]
pub struct CapacityFactor {
    pub id: String,
    pub points: u32,
    pub max: u32,
}

/// The risk read: tolerance, capacity, the binding level (Invest).
#[derive(Debug, Clone)]
pub struct RiskRead {
    pub tolerance_pct: Option<String>,
    pub capacity_pct: String,
    pub capacity_score: u32,
    pub factors: Vec<CapacityFactor>,
    pub binding_pct: Option<String>,
    pub profile: Option<String>,
    pub need_pct: Option<String>,
    pub profile_return_pct: Option<String>,
    pub mismatches: Vec<String>,
}

/// One rehearsal drop in the holder's dollars (Invest).
#[derive(Debug, Clone)]
pub struct RehearsalDrop {
    pub level: u32,
    pub loss: String,
    pub after: String,
    pub months: Option<String>,
    pub answer: Option<String>,
}

/// A goal's math: the return it needs and the levers (Invest).
#[derive(Debug, Clone)]
pub struct GoalMath {
    pub id: String,
    pub required: String,
    pub required_pct: Option<String>,
    pub funded_pct: Option<String>,
    pub base_pct: String,
    pub add_monthly: Option<String>,
    pub delay_months: Option<u32>,
    pub reduce_target: Option<String>,
}

/// An own rule's compile result (Invest).
#[derive(Debug, Clone)]
pub struct OwnRule {
    pub id: String,
    pub missing: Option<String>,
}

/// The rules pack's tax figures (Invest).
#[derive(Debug, Clone)]
pub struct RulesPack {
    pub version: String,
    pub retrieved: String,
    pub tfsa_limit: String,
    pub rrsp_pct: String,
    pub rrsp_limit: String,
    pub rrsp_deadline: String,
    pub fhsa_annual: String,
    pub fhsa_lifetime: String,
    pub foreign_threshold: String,
}

/// Every figure the articles show under their fields (Invest).
#[derive(Debug, Clone)]
pub struct CharterMath {
    pub runway_months: Option<String>,
    pub savings_rate_pct: Option<String>,
    pub goals: Vec<GoalMath>,
    pub rehearsal_value: String,
    pub rehearsal_has_value: bool,
    pub rehearsal: Vec<RehearsalDrop>,
    pub speculation_value: Option<String>,
    pub speculation_loss: Option<String>,
    pub risk: RiskRead,
    pub equity_pct: String,
    pub sleeve_sum_pct: String,
    pub sleeve_sum_off: bool,
    pub planned_monthly: Option<String>,
    pub goals_monthly: String,
    pub fee_value: Option<String>,
    pub fee_pct: Option<String>,
    pub fee_dollars: Option<String>,
    pub fee_drag: Option<String>,
    pub fee_over: bool,
    pub own_rules: Vec<OwnRule>,
    pub pack: RulesPack,
}

/// A Charter draft, as the builder shows it (Invest).
#[derive(Debug, Clone)]
pub struct CharterDraft {
    pub id: String,
    pub body: String,
    pub unsent: bool,
    pub currency: String,
    pub findings: Vec<CharterFinding>,
    pub ready: bool,
    pub articles: Vec<CharterArticle>,
    pub math: CharterMath,
    /// The articles that differ from the Charter in force.
    pub changed: Vec<String>,
}

#[cfg(feature = "invest")]
fn draft_charter_finding(v: dutiva_core::CharterFinding) -> CharterFinding {
    CharterFinding {
        id: v.id,
        severity: v.severity,
        article: v.article,
        subject: v.subject,
        count: v.count.and_then(|c| u32::try_from(c).ok()),
    }
}

#[cfg(feature = "invest")]
fn draft_charter_article(v: dutiva_core::CharterArticleView) -> CharterArticle {
    CharterArticle {
        id: v.id,
        errors: v.errors,
        warns: v.warns,
        compiled: v.compiled,
    }
}

#[cfg(feature = "invest")]
fn draft_capacity_factor(v: dutiva_core::CapacityFactorView) -> CapacityFactor {
    CapacityFactor {
        id: v.id,
        points: v.points,
        max: v.max,
    }
}

#[cfg(feature = "invest")]
fn draft_risk_read(v: dutiva_core::RiskReadView) -> RiskRead {
    RiskRead {
        tolerance_pct: v.tolerance_pct,
        capacity_pct: v.capacity_pct,
        capacity_score: v.capacity_score,
        factors: v.factors.into_iter().map(draft_capacity_factor).collect(),
        binding_pct: v.binding_pct,
        profile: v.profile,
        need_pct: v.need_pct,
        profile_return_pct: v.profile_return_pct,
        mismatches: v.mismatches,
    }
}

#[cfg(feature = "invest")]
fn draft_rehearsal_drop(v: dutiva_core::RehearsalDropView) -> RehearsalDrop {
    RehearsalDrop {
        level: v.level,
        loss: v.loss,
        after: v.after,
        months: v.months,
        answer: v.answer,
    }
}

#[cfg(feature = "invest")]
fn draft_goal_math(v: dutiva_core::GoalMathView) -> GoalMath {
    GoalMath {
        id: v.id,
        required: v.required,
        required_pct: v.required_pct,
        funded_pct: v.funded_pct,
        base_pct: v.base_pct,
        add_monthly: v.add_monthly,
        delay_months: v.delay_months,
        reduce_target: v.reduce_target,
    }
}

#[cfg(feature = "invest")]
fn draft_own_rule(v: dutiva_core::OwnRuleView) -> OwnRule {
    OwnRule {
        id: v.id,
        missing: v.missing,
    }
}

#[cfg(feature = "invest")]
fn draft_rules_pack(v: dutiva_core::RulesPackView) -> RulesPack {
    RulesPack {
        version: v.version,
        retrieved: v.retrieved,
        tfsa_limit: v.tfsa_limit,
        rrsp_pct: v.rrsp_pct,
        rrsp_limit: v.rrsp_limit,
        rrsp_deadline: v.rrsp_deadline,
        fhsa_annual: v.fhsa_annual,
        fhsa_lifetime: v.fhsa_lifetime,
        foreign_threshold: v.foreign_threshold,
    }
}

#[cfg(feature = "invest")]
fn draft_charter_math(v: dutiva_core::CharterMathView) -> CharterMath {
    CharterMath {
        runway_months: v.runway_months,
        savings_rate_pct: v.savings_rate_pct,
        goals: v.goals.into_iter().map(draft_goal_math).collect(),
        rehearsal_value: v.rehearsal_value,
        rehearsal_has_value: v.rehearsal_has_value,
        rehearsal: v.rehearsal.into_iter().map(draft_rehearsal_drop).collect(),
        speculation_value: v.speculation_value,
        speculation_loss: v.speculation_loss,
        risk: draft_risk_read(v.risk),
        equity_pct: v.equity_pct,
        sleeve_sum_pct: v.sleeve_sum_pct,
        sleeve_sum_off: v.sleeve_sum_off,
        planned_monthly: v.planned_monthly,
        goals_monthly: v.goals_monthly,
        fee_value: v.fee_value,
        fee_pct: v.fee_pct,
        fee_dollars: v.fee_dollars,
        fee_drag: v.fee_drag,
        fee_over: v.fee_over,
        own_rules: v.own_rules.into_iter().map(draft_own_rule).collect(),
        pack: draft_rules_pack(v.pack),
    }
}

#[cfg(feature = "invest")]
pub(crate) fn draft_charter_draft(v: dutiva_core::CharterDraftView) -> CharterDraft {
    CharterDraft {
        id: v.id,
        body: v.body,
        unsent: v.unsent,
        currency: v.currency,
        findings: v.findings.into_iter().map(draft_charter_finding).collect(),
        ready: v.ready,
        articles: v.articles.into_iter().map(draft_charter_article).collect(),
        math: draft_charter_math(v.math),
        changed: v.changed,
    }
}

/// One goal as the server last read it (Invest).
#[derive(Debug, Clone)]
pub struct CharterGoalRead {
    pub id: String,
    pub name: String,
    /// `on_track`, `drifting`, `broken` or `unscanned`.
    pub status: String,
    pub funded_pct: Option<String>,
    pub required_pct: Option<String>,
    pub base_pct: Option<String>,
}

/// A falsification test's answer at the annual review (Invest).
#[derive(Debug, Clone)]
pub struct ReviewAnswer {
    pub id: String,
    /// `held`, `failed` or `unclear`.
    pub result: String,
}

/// A drop line the holder set, and their words for it (Invest).
#[derive(Debug, Clone)]
pub struct DropLine {
    pub drawdown_pct: String,
    pub words: String,
}

/// One of the Charter's rules, as the server last read it (Invest).
#[derive(Debug, Clone)]
pub struct CharterRule {
    pub key: String,
    pub subject: Option<String>,
    /// `on_track`, `drifting`, `broken` or `unscanned`.
    pub status: String,
    pub now: Option<String>,
    pub limit: String,
    pub op: String,
}

/// One logged decision (Invest).
#[derive(Debug, Clone)]
pub struct CharterDecision {
    pub id: String,
    pub kind: String,
    pub what: String,
    pub why: String,
    pub expected: Option<String>,
    pub check_at: Option<String>,
    pub due: bool,
    pub outcome: Option<String>,
    pub note: Option<String>,
    pub created_at: String,
}

/// A risk edit waiting before it takes effect (Invest).
#[derive(Debug, Clone)]
pub struct CharterWaiting {
    pub id: String,
    pub version: i64,
    pub effective_at: Option<String>,
    pub can_confirm: bool,
    pub reason: Option<String>,
}

/// The Charter, as the screens show it (Invest).
#[derive(Debug, Clone)]
pub struct Charter {
    /// `none`, `draft`, `unscanned`, or the server's read: `in_policy`,
    /// `drifting`, `breach`, `stale`, `stress`.
    pub state: String,
    pub version: Option<i64>,
    pub signed_at: Option<String>,
    pub signed_name: Option<String>,
    pub stale: Option<String>,
    pub drawdown_pct: Option<String>,
    pub fired: Option<DropLine>,
    pub drop_lines: Vec<DropLine>,
    pub rules: Vec<CharterRule>,
    pub cooling_off_hours: Option<u32>,
    pub annual_review: Option<String>,
    pub review_due: bool,
    pub waiting: Option<CharterWaiting>,
    pub draft_id: Option<String>,
    pub needs_reason: bool,
    pub decisions: Vec<CharterDecision>,
    pub due: u32,
    pub goals: Vec<CharterGoalRead>,
    pub read_at: Option<String>,
}

#[cfg(feature = "invest")]
pub(crate) fn drop_line(l: dutiva_core::DropLineView) -> DropLine {
    DropLine {
        drawdown_pct: l.drawdown_pct,
        words: l.words,
    }
}

/// One conversation with Tally (Invest).
#[derive(Debug, Clone)]
pub struct TallyThread {
    pub id: String,
    pub title: String,
    pub updated_at: String,
    pub closed: bool,
    /// Kept on this device only: a device model's or the holder's own
    /// (ADR-0015).
    pub on_device: bool,
}

pub use dutiva_types::memory::NewMemory;

pub use dutiva_types::assistant::{
    AssistantReply, AssistantTurn, ChatLine, LocalProposal, OwnModel,
};

// flutter_rust_bridge's mirrors compile-check these shared local-assistant
// records and let the monolithic surface pass the core's own types.

/// The person's own model (ADR-0018): never the key itself.
#[frb(mirror(OwnModel))]
pub struct _OwnModel {
    pub url: String,
    pub model: String,
    pub has_key: bool,
    /// A cloud provider: what the person types goes to it.
    pub cloud: bool,
}

/// One line of a turn for a model on this device.
#[frb(mirror(ChatLine))]
pub struct _ChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    pub content: String,
}

/// Something a local model proposed with a reply (ADR-0018).
#[frb(mirror(LocalProposal))]
pub struct _LocalProposal {
    pub message_id: String,
    pub index: u32,
    /// `memory` or `watch`.
    pub kind: String,
    /// The fact, or the symbol.
    pub value: String,
    /// `open`, `kept` or `dismissed`.
    pub state: String,
}

/// A turn built for a model on this device (ADR-0018).
#[frb(mirror(AssistantTurn))]
pub struct _AssistantTurn {
    /// `turn` (run the model on `lines`) or `crisis` (no model runs).
    pub kind: String,
    /// A crisis turn about someone else: 911 first.
    pub others: bool,
    /// Where the person's words were filed; none for a crisis turn that
    /// keeps nothing.
    pub thread_id: Option<String>,
    pub message_id: Option<String>,
    /// A crisis turn's fixed reply, as filed.
    pub reply_id: Option<String>,
    pub lines: Vec<ChatLine>,
    pub safety_reply: Option<String>,
}

/// A local model's reply, as filed.
#[frb(mirror(AssistantReply))]
pub struct _AssistantReply {
    pub thread_id: String,
    pub message_id: String,
    pub text: String,
    pub proposals: Vec<LocalProposal>,
}

/// What a streamed turn with the person's own model reports, in order:
/// `turn` (with `turn`; a crisis turn ends there), `piece` (more of the
/// reply, in `text`), `done` (with `reply`, as filed).
#[derive(Debug, Clone)]
pub struct AssistantEvent {
    pub kind: String,
    pub text: String,
    pub turn: Option<AssistantTurn>,
    pub reply: Option<AssistantReply>,
}

#[cfg(any(feature = "invest", feature = "wellness"))]
pub(crate) fn assistant_event(e: dutiva_core::AssistantEvent) -> AssistantEvent {
    let (kind, text, turn, reply) = match e {
        dutiva_core::AssistantEvent::Turn(t) => ("turn", String::new(), Some(t), None),
        dutiva_core::AssistantEvent::Piece(p) => ("piece", p, None, None),
        dutiva_core::AssistantEvent::Done(r) => ("done", String::new(), None, Some(r)),
    };
    AssistantEvent {
        kind: kind.to_owned(),
        text,
        turn,
        reply,
    }
}

/// One message in a conversation, in the holder's language (Invest).
#[derive(Debug, Clone)]
pub struct TallyMessage {
    pub id: String,
    /// `user` or `assistant`.
    pub role: String,
    pub text: String,
    pub proposed: u32,
    pub warnings: Vec<String>,
    pub undone: bool,
    pub can_undo: bool,
    pub feedback: Option<String>,
    /// A crisis turn's fixed reply: show the 9-8-8 card with it.
    pub crisis: bool,
    pub created_at: String,
}

/// One proposal in the review inbox (Invest).
#[derive(Debug, Clone)]
pub struct TallySuggestion {
    pub id: String,
    pub kind: String,
    pub title: String,
    /// The server's JSON payload, for review-card evidence.
    pub payload: String,
    pub created_at: String,
}

/// Tally's tab (Invest).
#[derive(Debug, Clone)]
pub struct Tally {
    pub threads: Vec<TallyThread>,
    pub suggestions: Vec<TallySuggestion>,
    pub read_at: Option<String>,
}

/// How one trade went through (Invest).
#[derive(Debug, Clone)]
pub struct TradeFill {
    pub quantity: String,
    pub price: String,
    pub filled_at: String,
}

/// One trade from draft to done (Invest).
#[derive(Debug, Clone)]
pub struct Trade {
    pub id: String,
    pub account_id: String,
    pub account_name: String,
    pub symbol: String,
    pub name: String,
    pub asset_class: String,
    /// `buy` or `sell`.
    pub side: String,
    pub quantity: String,
    /// `paper` (practice) or `live` (real).
    pub mode: String,
    /// `market` or `limit`.
    pub order_type: String,
    pub limit_price: Option<String>,
    pub requested_price: Option<String>,
    pub executed_price: Option<String>,
    pub executed_at: Option<String>,
    pub status: String,
    /// `waiting`, `approved`, `done` or `closed`.
    pub stage: String,
    pub created_at: String,
    pub ends_soon: bool,
    /// The quote's currency; none when unknown.
    pub currency: Option<String>,
    /// `alert`, `import`, `rebalance`, `note` or `you`.
    pub origin: String,
    pub strategy_name: Option<String>,
    pub rebalance_pct: Option<String>,
    pub note: Option<String>,
    pub cooling_until: Option<String>,
    /// Still cooling off: it can't be recorded yet.
    pub cooling: bool,
    pub reason: Option<String>,
    pub error: Option<String>,
    pub fills: Vec<TradeFill>,
    pub average_price: Option<String>,
}

/// One watched instrument (Invest).
#[derive(Debug, Clone)]
pub struct WatchItem {
    pub id: String,
    pub symbol: String,
    pub name: String,
    pub asset_class: String,
    pub price: Option<String>,
    pub currency: Option<String>,
    pub held: bool,
}

/// One recurring contribution (Invest).
#[derive(Debug, Clone)]
pub struct Recurring {
    pub id: String,
    pub account_id: String,
    pub account_name: String,
    pub amount: String,
    pub currency: String,
    /// `weekly` or `monthly`.
    pub cadence: String,
    pub next_run_on: String,
    pub enabled: bool,
}

/// One "what if" shock: a ticker or `ALL` moves by `pct` percent; with
/// `fx`, the base currency moves instead (Invest).
#[derive(Debug, Clone)]
pub struct StressShock {
    pub symbol: String,
    pub pct: String,
    pub fx: bool,
}

/// One saved "what if" (Invest).
#[derive(Debug, Clone)]
pub struct Scenario {
    pub id: String,
    pub name: String,
    pub shocks: Vec<StressShock>,
}

/// Everything the Trades screen shows (Invest).
#[derive(Debug, Clone)]
pub struct Trades {
    pub waiting: Vec<Trade>,
    pub approved: Vec<Trade>,
    pub done: Vec<Trade>,
    pub closed: Vec<Trade>,
    pub ending_soon: u32,
    pub watchlist: Vec<WatchItem>,
    pub recurring: Vec<Recurring>,
    pub scenarios: Vec<Scenario>,
    pub read_at: Option<String>,
}

/// The book under a "what if" (Invest).
#[derive(Debug, Clone)]
pub struct Stress {
    pub base_currency: String,
    pub before: Option<String>,
    pub after: Option<String>,
    pub change: Option<String>,
    pub change_pct: Option<String>,
    pub legs: Vec<StressLeg>,
}

#[cfg(feature = "invest")]
fn trade_of(o: dutiva_core::OrderView) -> Trade {
    Trade {
        id: o.id,
        account_id: o.account_id,
        account_name: o.account_name,
        symbol: o.symbol,
        name: o.name,
        asset_class: o.asset_class,
        side: o.side,
        quantity: o.quantity,
        mode: o.mode,
        order_type: o.order_type,
        limit_price: o.limit_price,
        requested_price: o.requested_price,
        executed_price: o.executed_price,
        executed_at: o.executed_at,
        status: o.status,
        stage: o.stage,
        created_at: o.created_at,
        ends_soon: o.ends_soon,
        currency: o.currency,
        origin: o.origin,
        strategy_name: o.strategy_name,
        rebalance_pct: o.rebalance_pct,
        note: o.note,
        cooling_until: o.cooling_until,
        cooling: o.cooling,
        reason: o.reason,
        error: o.error,
        fills: o
            .fills
            .into_iter()
            .map(|f| TradeFill {
                quantity: f.quantity,
                price: f.price,
                filled_at: f.filled_at,
            })
            .collect(),
        average_price: o.average_price,
    }
}

#[cfg(feature = "invest")]
fn shock_of(s: dutiva_core::Shock) -> StressShock {
    StressShock {
        symbol: s.symbol,
        pct: s.pct,
        fx: s.fx,
    }
}

#[cfg(feature = "invest")]
pub(crate) fn shocks_in(shocks: Vec<StressShock>) -> Vec<dutiva_core::Shock> {
    shocks
        .into_iter()
        .map(|s| dutiva_core::Shock {
            symbol: s.symbol,
            pct: s.pct,
            fx: s.fx,
        })
        .collect()
}

#[cfg(feature = "invest")]
pub(crate) fn trades_of(v: dutiva_core::TradesView) -> Trades {
    let list = |l: Vec<dutiva_core::OrderView>| l.into_iter().map(trade_of).collect();
    Trades {
        waiting: list(v.waiting),
        approved: list(v.approved),
        done: list(v.done),
        closed: list(v.closed),
        ending_soon: v.ending_soon,
        watchlist: v
            .watchlist
            .into_iter()
            .map(|w| WatchItem {
                id: w.id,
                symbol: w.symbol,
                name: w.name,
                asset_class: w.asset_class,
                price: w.price,
                currency: w.currency,
                held: w.held,
            })
            .collect(),
        recurring: v
            .recurring
            .into_iter()
            .map(|r| Recurring {
                id: r.id,
                account_id: r.account_id,
                account_name: r.account_name,
                amount: r.amount,
                currency: r.currency,
                cadence: r.cadence,
                next_run_on: r.next_run_on,
                enabled: r.enabled,
            })
            .collect(),
        scenarios: v
            .scenarios
            .into_iter()
            .map(|s| Scenario {
                id: s.id,
                name: s.name,
                shocks: s.shocks.into_iter().map(shock_of).collect(),
            })
            .collect(),
        read_at: v.read_at,
    }
}

#[cfg(feature = "invest")]
pub(crate) fn stress_of(s: dutiva_core::StressView) -> Stress {
    Stress {
        base_currency: s.base_currency,
        before: s.before,
        after: s.after,
        change: s.change,
        change_pct: s.change_pct,
        legs: s.legs,
    }
}

/// One business check on a check-up, scheduled (Invest): when it is next
/// asked and whether it was reached.
#[derive(Debug, Clone)]
pub struct BusinessCheck {
    pub id: String,
    /// `break` (a deal-breaker) or `drift` (an early warning).
    pub bucket: String,
    pub question: String,
    pub label: Option<String>,
    /// `yes`, `no` or `unsure`.
    pub answer: Option<String>,
    pub answered_at: Option<String>,
    pub fired_as: Option<String>,
    pub due_at: String,
    /// Waiting for an answer: never answered, or due.
    pub due: bool,
    /// The driver it tests.
    pub driver_id: Option<String>,
    /// What it measures, how it compares, the level and its unit.
    pub metric: Option<String>,
    pub operator: Option<String>,
    pub threshold: Option<String>,
    pub unit: Option<String>,
    /// How long it must last, and where it is reported.
    pub persistence: Option<String>,
    pub source: Option<String>,
    /// The condition in the holder's own words, to change it.
    pub own_label: Option<String>,
}

#[cfg(feature = "invest")]
fn business_check(c: dutiva_core::CheckView) -> BusinessCheck {
    BusinessCheck {
        id: c.id,
        bucket: c.bucket,
        question: c.question,
        label: c.label,
        answer: c.answer,
        answered_at: c.answered_at,
        fired_as: c.fired_as,
        due_at: c.due_at,
        due: c.due,
        driver_id: c.driver_id,
        metric: c.metric,
        operator: c.operator,
        threshold: c.threshold,
        unit: c.unit,
        persistence: c.persistence,
        source: c.source,
        own_label: c.own_label,
    }
}

/// One check-up: a holding's standing reason and its questions (Invest).
#[derive(Debug, Clone)]
pub struct Checkup {
    pub id: String,
    pub asset_class: String,
    pub symbol: String,
    pub thesis: String,
    pub intent: String,
    /// `healthy`, `drifting`, `broken`, `awaiting` or `unscanned`.
    pub shown: String,
    pub reason: CheckupReason,
    pub decide_by: Option<String>,
    pub checks: Vec<BusinessCheck>,
    pub held: bool,
    pub last_evaluated_at: Option<String>,
    /// The reason in the holder's own words, to change it.
    pub own_thesis: String,
    /// The kind of bet, when set.
    pub archetype: Option<String>,
    /// What must go right, in order.
    pub drivers: Vec<CheckupDriver>,
    /// The normal drop, percent, when set.
    pub drawdown_min: Option<u32>,
    pub drawdown_max: Option<u32>,
    /// The next review (`earnings`, `date`, `event`), its day, who gave
    /// the day (`market`, `holder`) and whether it is the market's guess.
    pub review_kind: Option<String>,
    pub review_date: Option<String>,
    pub review_from: Option<String>,
    pub review_estimate: bool,
    /// What the holder is not betting on.
    pub not_betting_on: Option<String>,
    /// What is left to finish and worth fixing (`L1`…`L19`).
    pub findings: Vec<ThesisFinding>,
}

/// One thing that must go right (Invest).
#[derive(Debug, Clone)]
pub struct CheckupDriver {
    pub id: String,
    /// In the reader's language when there is one.
    pub text: String,
    /// The holder's own words.
    pub own_text: String,
    pub category: String,
    pub checkpoint_date: Option<String>,
}

/// One thing a check-up still needs (`error`) or would do better with.
#[derive(Debug, Clone)]
pub struct ThesisFinding {
    pub id: String,
    pub error: bool,
    pub count: Option<u32>,
}

/// A kind of bet's starting points: its normal drop and usual role.
#[derive(Debug, Clone)]
pub struct ThesisArchetype {
    pub archetype: String,
    pub min_pct: u32,
    pub max_pct: u32,
    pub role: String,
}

/// One entry of a check-up's history, as parts (Invest).
#[derive(Debug, Clone)]
pub struct CheckupHistoryEntry {
    pub id: String,
    pub kind: String,
    pub created_at: String,
    pub saves: u32,
    pub fields: Vec<String>,
    pub intent: Option<String>,
    pub answer: Option<String>,
    pub question: Option<String>,
    pub reason: Option<String>,
    pub status_from: Option<String>,
    pub status_to: Option<String>,
    pub diffs: Vec<CheckupHistoryDiff>,
    pub marked: bool,
}

/// What an edit did to the checks or the drivers.
#[derive(Debug, Clone)]
pub struct CheckupHistoryDiff {
    pub field: String,
    pub added: Vec<String>,
    pub removed: Vec<String>,
    pub changed: Vec<String>,
}

#[cfg(feature = "invest")]
fn checkup(c: dutiva_core::CheckupView) -> Checkup {
    Checkup {
        id: c.id,
        asset_class: c.asset_class,
        symbol: c.symbol,
        thesis: c.thesis,
        intent: c.intent,
        shown: c.shown,
        reason: c.reason,
        decide_by: c.decide_by,
        checks: c.checks.into_iter().map(business_check).collect(),
        held: c.held,
        last_evaluated_at: c.last_evaluated_at,
        own_thesis: c.own_thesis,
        archetype: c.archetype,
        drivers: c
            .drivers
            .into_iter()
            .map(|d| CheckupDriver {
                id: d.id,
                text: d.text,
                own_text: d.own_text,
                category: d.category,
                checkpoint_date: d.checkpoint_date,
            })
            .collect(),
        drawdown_min: c.drawdown_min,
        drawdown_max: c.drawdown_max,
        review_kind: c.review_kind,
        review_date: c.review_date,
        review_from: c.review_from,
        review_estimate: c.review_estimate,
        not_betting_on: c.not_betting_on,
        findings: c
            .findings
            .into_iter()
            .map(|f| ThesisFinding {
                id: f.id,
                error: f.error,
                count: f.count,
            })
            .collect(),
    }
}

/// One goal, with the server's verdict (Invest).
#[derive(Debug, Clone)]
pub struct InvestGoal {
    pub id: String,
    pub title: String,
    pub metric: String,
    pub op: String,
    pub target: String,
    pub deadline: Option<String>,
    pub shown: String,
    pub observed: Option<String>,
}

/// One topic on the scan board (Invest).
#[derive(Debug, Clone)]
pub struct ScanTopic {
    pub id: String,
    pub theme: String,
    pub direction: String,
    pub symbols: Vec<String>,
    pub note: Option<String>,
    pub last_reviewed_at: Option<String>,
}

/// One alert not dismissed, in the holder's language (Invest).
#[derive(Debug, Clone)]
pub struct InvestAlert {
    pub id: String,
    pub symbol: Option<String>,
    pub text: String,
    /// `new` or `acknowledged`.
    pub status: String,
    pub created_at: String,
}

/// One of the holder's alert rules and its last run (Invest).
#[derive(Debug, Clone)]
pub struct AlertRule {
    pub id: String,
    pub name: String,
    pub enabled: bool,
    pub cadence: String,
    pub last_run_at: Option<String>,
    pub last_run_status: Option<String>,
    /// The conditions that fire an alert, in order.
    pub conditions: Vec<RuleCondition>,
    /// Everything held and watched.
    pub watchlist: bool,
    /// Tickers it watches by name, beside those.
    pub symbols: Vec<String>,
    /// False for a rule that also drafts orders (the web's to change).
    pub editable: bool,
}

/// A check-up to write (no `id`) or change (Invest).
#[derive(Debug, Clone)]
pub struct CheckupInput {
    pub id: Option<String>,
    pub asset_class: String,
    pub symbol: String,
    pub thesis: String,
    pub intent: String,
    /// Why it changes, when it is off track.
    pub reason: Option<String>,
    /// The kind of bet, what must go right, the normal drop (percent, as
    /// typed), the next review and what it isn't betting on.
    pub archetype: Option<String>,
    pub drivers: Vec<DriverInput>,
    pub drawdown_min: Option<String>,
    pub drawdown_max: Option<String>,
    pub review_kind: Option<String>,
    pub review_date: Option<String>,
    pub not_betting_on: Option<String>,
}

/// Everything Check-ups shows (Invest).
#[derive(Debug, Clone)]
pub struct Checkups {
    pub checkups: Vec<Checkup>,
    pub goals: Vec<InvestGoal>,
    pub topics: Vec<ScanTopic>,
    pub alerts: Vec<InvestAlert>,
    pub rules: Vec<AlertRule>,
    pub held: Vec<HeldState>,
    pub waiting: u32,
    pub read_at: Option<String>,
}

#[cfg(feature = "invest")]
pub(crate) fn checkups_of(v: dutiva_core::CheckupsView) -> Checkups {
    Checkups {
        checkups: v.checkups.into_iter().map(checkup).collect(),
        goals: v
            .goals
            .into_iter()
            .map(|g| InvestGoal {
                id: g.id,
                title: g.title,
                metric: g.metric,
                op: g.op,
                target: g.target,
                deadline: g.deadline,
                shown: g.shown,
                observed: g.observed,
            })
            .collect(),
        topics: v
            .topics
            .into_iter()
            .map(|t| ScanTopic {
                id: t.id,
                theme: t.theme,
                direction: t.direction,
                symbols: t.symbols,
                note: t.note,
                last_reviewed_at: t.last_reviewed_at,
            })
            .collect(),
        alerts: v
            .alerts
            .into_iter()
            .map(|a| InvestAlert {
                id: a.id,
                symbol: a.symbol,
                text: a.text,
                status: a.status,
                created_at: a.created_at,
            })
            .collect(),
        rules: v
            .rules
            .into_iter()
            .map(|r| AlertRule {
                id: r.id,
                name: r.name,
                enabled: r.enabled,
                cadence: r.cadence,
                last_run_at: r.last_run_at,
                last_run_status: r.last_run_status,
                conditions: r.conditions,
                watchlist: r.watchlist,
                symbols: r.symbols,
                editable: r.editable,
            })
            .collect(),
        held: v.held,
        waiting: v.waiting,
        read_at: v.read_at,
    }
}

/// One memory (docs/specs/memory-record.md). Tombstones are never shown.
#[derive(Debug, Clone)]
pub struct Memory {
    pub id: String,
    /// fact, preference, goal, plan, philosophy, pattern or event.
    pub kind: String,
    pub subject_kind: Option<String>,
    pub subject_ref: Option<String>,
    pub text: String,
    /// `member_entered`, `model_proposed` or `imported`.
    pub source: String,
    pub device_only: bool,
    pub assistant_may_read: bool,
    /// False for a draft the model proposed.
    pub confirmed: bool,
    pub review_at: Option<String>,
    pub expires_at: Option<String>,
    pub created_at: String,
    pub pending_sync: bool,
}

/// A memory the member writes, or carries in from another Dutiva app.
#[frb(mirror(NewMemory))]
pub struct _NewMemory {
    /// The memory, 1 to 4,000 characters.
    pub text: String,
    /// One of `KINDS` in `dutiva-core`.
    pub kind: String,
    /// What it is about; set both or neither.
    pub subject_kind: Option<String>,
    /// The thing itself.
    pub subject_ref: Option<String>,
    /// Keep it on this device only.
    pub device_only: bool,
    /// Let the assistant read it. Ignored for a carried copy.
    pub assistant_may_read: bool,
    /// When to ask again (RFC 3339).
    pub review_at: Option<String>,
    /// When it lapses (RFC 3339).
    pub expires_at: Option<String>,
    /// Carried from another Dutiva app or an export (ADR-0002): stored as
    /// `imported`, with no provenance and no assistant consent.
    pub imported: bool,
}

#[cfg(any(feature = "invest", feature = "wellness"))]
pub(crate) fn memory(m: dutiva_core::MemoryView) -> Memory {
    Memory {
        id: m.id,
        kind: m.kind,
        subject_kind: m.subject_kind,
        subject_ref: m.subject_ref,
        text: m.text,
        source: m.source,
        device_only: m.device_only,
        assistant_may_read: m.assistant_may_read,
        confirmed: m.confirmed,
        review_at: m.review_at,
        expires_at: m.expires_at,
        created_at: m.created_at,
        pending_sync: m.pending_sync,
    }
}

/// What a sync did.
#[derive(Debug, Clone)]
pub struct SyncResult {
    pub pushed: u32,
    pub rejected: u32,
    pub accounts: u32,
    pub events: u32,
}

// ── How much the assistant may do (ADR-0034; agent.rs) ───────────────

pub use dutiva_core::agent::{AgentCap, AgentProposal, AgentRun, AgentSettings, AgentStep};

// flutter_rust_bridge's mirrors compile-check these shared assistant
// records and let every product surface pass the facade's own types.

/// The person's choices, as the settings screen shows them.
#[frb(mirror(AgentSettings))]
pub struct _AgentSettings {
    /// `off`, `suggest` or `prepare`.
    pub level: String,
    /// Whether the person has chosen (the first-use question is asked once).
    pub chosen: bool,
    /// Paused: no runs and nothing acts on its own until turned back on.
    pub paused: bool,
    /// The kinds allowed to run on their own, in `KINDS` order.
    pub act: Vec<String>,
    /// How many actions of one kind may run on their own in a day.
    pub daily_max: u32,
    /// The kinds the organization lowers, for the screen to say so (none
    /// outside an organization).
    pub org_caps: Vec<AgentCap>,
    /// The kinds of suggestion the person asked for fewer of ("Fewer like
    /// this"): each its action and the words of the one they said it on,
    /// for the screen to name it.
    pub muted: Vec<AgentStep>,
    /// The weekly look's day, 1 (Monday) to 7, if the person set one: on
    /// that day the assistant looks as if asked, even at `suggest`.
    pub weekly_day: Option<u32>,
    /// The last weekly look's day (`YYYY-MM-DD`).
    pub weekly_last: Option<String>,
    /// How many suggestions the last weekly look made.
    pub weekly_found: u32,
}

/// How far an organization lets one kind of action go for its members:
/// `off`, `suggest`, `prepare` or `act`. Only a kind it lowers below the
/// kind's own `ceiling` is listed.
#[frb(mirror(AgentCap))]
pub struct _AgentCap {
    /// One of `KINDS`.
    pub kind: String,
    /// The most it may do.
    pub level: String,
}

/// One proposal, pending or decided.
#[frb(mirror(AgentProposal))]
pub struct _AgentProposal {
    /// Its id.
    pub id: String,
    /// One of `KINDS`.
    pub kind: String,
    /// What it does, a code the app words (`shelf.trash_duplicate`).
    pub action: String,
    /// The ids it touches.
    pub subject: Vec<String>,
    /// The names the app words it with, in the action's order.
    pub args: Vec<String>,
    /// What it was made from (the ids it read).
    pub sources: Vec<String>,
    /// `pending`, `done`, `declined`, `expired`, `withdrawn`, `undone` or
    /// `failed`.
    pub state: String,
    /// `person` or `rule`, once decided by one.
    pub decided_by: Option<String>,
    /// Why applying or undoing it failed, a code.
    pub error: Option<String>,
    /// When it was made.
    pub created_at: String,
    /// When it expires unless decided.
    pub expires_at: String,
    /// When it was decided.
    pub decided_at: Option<String>,
    /// Done and can still be taken back.
    pub undoable: bool,
    /// How it was made, for "Why this?": `look` (a look the person didn't
    /// ask for), `asked` ("Look now"), `weekly` (the weekly look) or `chat`
    /// (offered in a conversation).
    pub origin: String,
    /// Put off by the person ("Later") until this time; it waits out of
    /// sight until then.
    pub later_until: Option<String>,
    /// The steps of a grouped proposal, applied together; empty for one
    /// action.
    pub steps: Vec<AgentStep>,
}

/// One step of a grouped proposal, worded by the app as an action of its
/// own (`hr.task`: a task's title and due day).
#[frb(mirror(AgentStep))]
pub struct _AgentStep {
    /// What the step does, a code the app words.
    pub action: String,
    /// The names the app words it with.
    pub args: Vec<String>,
}

/// What one run did.
#[frb(mirror(AgentRun))]
pub struct _AgentRun {
    /// Proposals made and left for the person.
    pub proposed: u32,
    /// Proposals made and applied by the rule.
    pub done: u32,
    /// Pending proposals that expired.
    pub expired: u32,
}

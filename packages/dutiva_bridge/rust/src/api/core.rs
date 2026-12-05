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
    pub agent_cap: Option<AgentCap>,
    pub agent_proposal: Option<AgentProposal>,
    pub agent_run: Option<AgentRun>,
    pub agent_settings: Option<AgentSettings>,
    pub agent_step: Option<AgentStep>,
    pub assistant_event: Option<AssistantEvent>,
    pub assistant_reply: Option<AssistantReply>,
    pub assistant_turn: Option<AssistantTurn>,
    pub chat_line: Option<ChatLine>,
    pub failure: Option<Failure>,
    pub failure_kind: Option<FailureKind>,
    pub local_proposal: Option<LocalProposal>,
    pub memory: Option<Memory>,
    pub new_memory: Option<NewMemory>,
    pub own_model: Option<OwnModel>,
    pub steady: Option<Steady>,
    pub sync_result: Option<SyncResult>,
    pub tally: Option<Tally>,
    pub tally_message: Option<TallyMessage>,
    pub tally_suggestion: Option<TallySuggestion>,
    pub tally_thread: Option<TallyThread>,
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

// flutter_rust_bridge's mirrors compile-check these shared Invest records
// and let the monolithic surface pass the core's own types.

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

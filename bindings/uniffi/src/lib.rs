//! `dutiva-uniffi` — the native face of `dutiva-core`, for clients Flutter
//! cannot reach: watchOS and visionOS (Swift), Wear OS and Android XR
//! (Kotlin). It is the same surface as the Flutter bridge
//! (`packages/dutiva_bridge`), adapted to UniFFI: plain records, one error
//! enum, one object. No rule lives here.
//!
//! Every method blocks until the core answers; a sync waits on the network.
//! Clients call from a background thread or coroutine, never the UI thread.

use std::path::Path;
use std::sync::Arc;

use dutiva_core::{CashKind, CoreError};

uniffi::setup_scaffolding!();

/// Why a call failed. Each variant is one message in the client's own
/// en/fr strings; none carries a secret or a row's content.
#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum DutivaError {
    /// Not a positive amount with at most two decimals.
    #[error("invalid_amount")]
    InvalidAmount,
    /// A withdrawal larger than the balance, pending entries included.
    #[error("overdraft")]
    Overdraft,
    /// The account is not on this device.
    #[error("account_not_found")]
    AccountNotFound,
    /// The entry may already be on the server; it can't be cancelled.
    #[error("already_sent")]
    AlreadySent,
    /// A memory that breaks the record's rules.
    #[error("invalid_memory")]
    InvalidMemory,
    /// The memory is not on this device, or it was deleted.
    #[error("memory_not_found")]
    MemoryNotFound,
    /// A check-in that breaks its rules.
    #[error("invalid_checkin")]
    InvalidCheckin,
    /// A message to Mira that cannot be sent, or a proposal no longer pending.
    #[error("invalid_message")]
    InvalidMessage,
    /// A field-guide change that breaks its rules.
    #[error("invalid_guide")]
    InvalidGuide,
    /// An exercise or path change the rules refuse.
    #[error("invalid_practice")]
    InvalidPractice,
    /// A community post or report the rules refuse.
    #[error("invalid_post")]
    InvalidPost,
    /// A topic key outside the fixed list, or a bad source.
    #[error("invalid_topic")]
    InvalidTopic,
    /// A photo refused before it leaves the device (`type` or `size`).
    #[error("invalid_photo: {code}")]
    InvalidPhoto { code: String },
    /// Speech from an exact source refused; `code` says how (`wav`,
    /// `encoding`, `rate`, `base64`, `part`, `order`, `voice`, `truncated`).
    #[error("invalid_speech: {code}")]
    InvalidSpeech { code: String },
    /// An HR change its rules refuse; `code` names the rule.
    #[error("invalid_hr: {code}")]
    InvalidHr { code: String },
    /// A candidate's change the Careers rules refuse; `code` names the rule.
    #[error("invalid_careers: {code}")]
    InvalidCareers { code: String },
    /// A Library change its rules refuse; `code` names the rule.
    #[error("invalid_shelf: {code}")]
    InvalidShelf { code: String },
    /// A Press change its rules refuse; `code` names the rule.
    #[error("invalid_press: {code}")]
    InvalidPress { code: String },
    /// A Sentinel change its rules refuse; `code` names the rule.
    #[error("invalid_sentinel: {code}")]
    InvalidSentinel { code: String },
    /// An Ops change its rules refuse; `code` names the rule.
    #[error("invalid_ops: {code}")]
    InvalidOps { code: String },
    /// The key did not open the database.
    #[error("store_locked")]
    StoreLocked,
    /// Sign in again; nothing on the device is lost.
    #[error("signed_out")]
    SignedOut,
    /// No connection; queued entries stay queued.
    #[error("offline")]
    Offline,
    /// The server refused; `code` says why.
    #[error("rejected: {code}")]
    Rejected { code: String },
    /// The server failed; worth retrying later.
    #[error("server: {code}")]
    Server { code: String },
    /// A local database failure.
    #[error("store: {code}")]
    Store { code: String },
    /// The on-device voice engine refused; `code` says how
    /// (`unsupported_lang`, `safety`, `nothing_to_say`, `too_long`,
    /// `missing_asset`, `asset_hash`, `busy`, `cancelled`, `model`).
    #[error("local_voice: {code}")]
    LocalVoice { code: String },
}

impl From<CoreError> for DutivaError {
    fn from(e: CoreError) -> Self {
        match e {
            CoreError::InvalidAmount => Self::InvalidAmount,
            CoreError::Overdraft => Self::Overdraft,
            CoreError::AccountNotFound => Self::AccountNotFound,
            CoreError::AlreadySent => Self::AlreadySent,
            CoreError::InvalidMemory => Self::InvalidMemory,
            CoreError::MemoryNotFound => Self::MemoryNotFound,
            CoreError::InvalidCheckin => Self::InvalidCheckin,
            CoreError::InvalidMessage => Self::InvalidMessage,
            CoreError::InvalidGuide => Self::InvalidGuide,
            CoreError::InvalidPractice => Self::InvalidPractice,
            CoreError::InvalidPost => Self::InvalidPost,
            CoreError::InvalidTopic => Self::InvalidTopic,
            CoreError::InvalidPhoto(code) => Self::InvalidPhoto { code },
            CoreError::InvalidSentinel(code) => Self::InvalidSentinel { code },
            CoreError::InvalidSpeech(code) => Self::InvalidSpeech { code },
            CoreError::InvalidHr(code) => Self::InvalidHr { code },
            CoreError::InvalidCareers(code) => Self::InvalidCareers { code },
            CoreError::InvalidShelf(code) => Self::InvalidShelf { code },
            CoreError::InvalidPress(code) => Self::InvalidPress { code },
            CoreError::InvalidOps(code) => Self::InvalidOps { code },
            CoreError::StoreLocked => Self::StoreLocked,
            CoreError::SignedOut => Self::SignedOut,
            CoreError::Offline => Self::Offline,
            CoreError::Rejected(code) => Self::Rejected { code },
            CoreError::Server(code) => Self::Server { code },
            CoreError::Store(code) => Self::Store { code },
        }
    }
}

type Result<T> = std::result::Result<T, DutivaError>;

/// Deposit or withdrawal.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum CashMove {
    /// Money in.
    Deposit,
    /// Money out.
    Withdrawal,
}

/// One account. Amounts are exact decimal strings; never parse them into
/// a floating-point number.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Account {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub currency: String,
    /// What the server last confirmed.
    pub synced_balance: String,
    /// Synced plus pending entries.
    pub projected_balance: String,
    pub pending_count: u32,
}

/// Cash in one currency across every account. Currencies never mix.
#[derive(Debug, Clone, uniffi::Record)]
pub struct CashTotal {
    pub currency: String,
    pub synced: String,
    pub projected: String,
    pub pending_count: u32,
    pub accounts: u32,
}

/// Dutiva HR: an estimate of statutory termination pay in lieu of notice
/// (ADR-0019). Severance is separate; common-law notice may be higher.
#[derive(Debug, Clone, uniffi::Record)]
pub struct HrTerminationPay {
    pub weeks: u32,
    pub weekly_wage: String,
    pub pay: String,
}

/// Dutiva HR: an estimate of one week's statutory overtime pay.
#[derive(Debug, Clone, uniffi::Record)]
pub struct HrOvertimePay {
    pub hours: String,
    pub threshold: String,
    pub rate: String,
    pub pay: String,
}

fn hr_termination(p: dutiva_core::hr::TerminationPay) -> HrTerminationPay {
    HrTerminationPay {
        weeks: p.weeks,
        weekly_wage: p.weekly_wage,
        pay: p.pay,
    }
}

fn hr_overtime(p: dutiva_core::hr::OvertimePay) -> HrOvertimePay {
    HrOvertimePay {
        hours: p.hours,
        threshold: p.threshold,
        rate: p.rate,
        pay: p.pay,
    }
}

/// One ledger line, newest first.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Entry {
    pub id: String,
    pub kind: String,
    pub amount: String,
    pub currency: String,
    pub balance_after: Option<String>,
    pub note: Option<String>,
    /// RFC 3339.
    pub created_at: String,
    /// `synced`, `pending` or `rejected`.
    pub state: String,
    pub error: Option<String>,
    /// Pending and never sent: the client may offer to cancel it.
    pub cancellable: bool,
}

/// What kind of [`MiraEvent`]: a plain enum, so every language gets one.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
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
#[derive(Debug, Clone, uniffi::Record)]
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

/// What `mira_retry_unsent` did.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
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

fn mira_event(e: dutiva_core::MiraEvent) -> MiraEvent {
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

pub use dutiva_types::wellness::{
    BlockedMember, CommunityMe, CommunityTopic, DayCard, ExerciseAnswer, GentleChecks, GlanceDay,
    GuideLine, GuideVersion, Habit, JournalEntry, Letter, LinkCandidate, MilestoneView,
    MiraMessage, MiraPage, MiraProposal, MiraSource, MiraThreadSummary, MiraUnsent, NoteMessage,
    NoteRequest, NoteThread, NoteThreadView, NotesInbox, OwnVoice, PathEnrollment, RecordItem,
    RecordLine, TopicView,
};

// UniFFI's remote records mirror the shared Wellness types. Their shapes
// are compile-checked and no field-by-field conversion is needed.

/// Something Mira proposed. Only `memory` proposals can be kept natively
/// for now; the others wait for their screens.
#[uniffi::remote(Record)]
pub struct MiraProposal {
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
#[uniffi::remote(Record)]
pub struct MiraMessage {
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
#[uniffi::remote(Record)]
pub struct MiraSource {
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
#[uniffi::remote(Record)]
pub struct MiraPage {
    /// The messages, oldest first.
    pub messages: Vec<MiraMessage>,
    /// Earlier messages exist: ask again with `before` = the first one's time.
    pub has_more: bool,
}

/// A crisis turn the device still holds unsent (ADR-0005, decision 3):
/// written before the send is tried, cleared when the turn lands or the
/// member removes it. One per thread, in the encrypted vault, so a
/// restart loses neither the member's words nor the route it took.
#[uniffi::remote(Record)]
pub struct MiraUnsent {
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
#[uniffi::remote(Record)]
pub struct GuideLine {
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
#[uniffi::remote(Record)]
pub struct GuideVersion {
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
#[uniffi::remote(Record)]
pub struct ExerciseAnswer {
    /// The step as shown.
    pub step: String,
    /// What the member wrote (blank is no answer).
    pub note: String,
}

/// The member on a path.
#[uniffi::remote(Record)]
pub struct PathEnrollment {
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
#[uniffi::remote(Record)]
pub struct OwnVoice {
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
#[uniffi::remote(Record)]
pub struct MiraThreadSummary {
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
#[uniffi::remote(Record)]
pub struct CommunityMe {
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
#[uniffi::remote(Record)]
pub struct CommunityTopic {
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
#[uniffi::remote(Record)]
pub struct NoteRequest {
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
#[uniffi::remote(Record)]
pub struct NoteThread {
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
#[uniffi::remote(Record)]
pub struct BlockedMember {
    /// Opaque: what `unblock` takes. Not shown.
    pub key: String,
    /// Their handle, if known.
    pub handle: Option<String>,
}

/// The notes inbox.
#[uniffi::remote(Record)]
pub struct NotesInbox {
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
#[uniffi::remote(Record)]
pub struct NoteMessage {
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
#[uniffi::remote(Record)]
pub struct NoteThreadView {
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
#[uniffi::remote(Record)]
pub struct Letter {
    /// `2026-W45`.
    pub week_key: String,
    /// Mira's words.
    pub body: String,
    /// The language it was written in.
    pub lang: String,
}

/// One habit, as the day shows it.
#[uniffi::remote(Record)]
pub struct Habit {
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
#[uniffi::remote(Record)]
pub struct GlanceDay {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// The day's mood, if a check-in gave one.
    pub mood: Option<u8>,
}

/// One past day, for "Your days".
#[uniffi::remote(Record)]
pub struct DayCard {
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
#[uniffi::remote(Record)]
pub struct JournalEntry {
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
#[uniffi::remote(Record)]
pub struct RecordItem {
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
#[uniffi::remote(Record)]
pub struct MilestoneView {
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
#[uniffi::remote(Record)]
pub struct TopicView {
    /// A key from the server's fixed list (`sleep`, `grief`…).
    pub key: String,
    /// `member` or `mira` (a suggestion they confirmed).
    pub source: String,
    /// RFC 3339.
    pub created_at: String,
}

/// Gentle checks on a line being written (the web's FG1, FG4 and FG7):
/// offers only, each dismissible, none blocking a save.
#[uniffi::remote(Record)]
pub struct GentleChecks {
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
#[uniffi::remote(Record)]
pub struct RecordLine {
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
#[uniffi::remote(Record)]
pub struct LinkCandidate {
    /// `habit`, `exercise` or `practice`.
    pub link_type: String,
    /// The habit's id, the exercise's slug or the pause's id.
    pub link_ref: String,
    /// What it is called (a habit's name, an exercise's title; a pause's id).
    pub label: String,
}

/// Receives Mira's answer as it streams. Return false to stop reading.
#[uniffi::export(with_foreign)]
pub trait MiraListener: Send + Sync {
    /// One event; false stops the stream.
    fn on_event(&self, event: MiraEvent) -> bool;
}

/// What a live watch reports.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum LiveEvent {
    Live,
    Changed,
    Ended,
}

/// Receives a live watch's events, on the watch's own thread. Return false
/// to stop; `Ended` comes last either way.
#[uniffi::export(with_foreign)]
pub trait LiveListener: Send + Sync {
    /// One event; false stops the watch.
    fn on_event(&self, event: LiveEvent) -> bool;
}

/// The field guide: every live line in order, and the sections Mira may
/// read (never `s6`).
#[derive(Debug, Clone, uniffi::Record)]
pub struct Guide {
    pub lines: Vec<GuideLine>,
    pub shared: Vec<String>,
}

fn guide_view(g: dutiva_core::GuideView) -> Guide {
    Guide {
        lines: g.lines,
        shared: g.shared,
    }
}

/// A guided exercise from the catalogue, in both languages.
#[derive(Debug, Clone, uniffi::Record)]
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

fn exercise(e: dutiva_core::practice::Exercise) -> Exercise {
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct ExerciseRun {
    pub run_id: String,
    pub exercise: Exercise,
}

/// One step of a path.
#[derive(Debug, Clone, uniffi::Record)]
pub struct PathStep {
    pub position: u32,
    pub title_en: String,
    pub title_fr: String,
    pub body_en: String,
    pub body_fr: String,
    pub exercise_slug: Option<String>,
}

/// A path in the catalogue.
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct Paths {
    pub paths: Vec<GrowthPath>,
    pub enrollments: Vec<PathEnrollment>,
}

fn paths_view(v: dutiva_core::practice::PathsView) -> Paths {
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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

fn community_space(s: dutiva_core::community::Space) -> CommunitySpace {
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

fn community_post(p: dutiva_core::community::Post) -> CommunityPost {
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct CommunityProfile {
    pub handle: String,
    pub about: String,
    pub following: bool,
    pub mine: bool,
    pub milestones: Vec<CommunityPost>,
    pub posts: Vec<CommunityPost>,
}

fn shared_checkin(c: dutiva_core::community::SharedCheckin) -> SharedCheckin {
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

fn community_profile(p: dutiva_core::community::Profile) -> CommunityProfile {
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct RankedPost {
    pub post: CommunityPost,
    /// The first overlapping topic — "Because you follow sleep".
    pub reason: Option<String>,
}

fn private_moment(m: dutiva_core::moments::PrivateMoment) -> PrivateMomentView {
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

fn feed_item(i: dutiva_core::moments::FeedItem) -> FeedItemView {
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct HabitItem {
    pub id: String,
    pub name: String,
    pub small_version: Option<String>,
}

/// A private moment in the feed, flat: `kind` says which
/// (`checkin_today`, `week_ago`, `milestone_share`, `mira_line`,
/// `habits`); only its fields are set.
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct FeedItemView {
    pub kind: String,
    pub post: Option<CommunityPost>,
    /// `post`: the first overlapping topic ("Because you follow sleep").
    pub reason: Option<String>,
    pub moment: Option<PrivateMomentView>,
}

/// A thread: its first post and its replies, oldest first.
#[derive(Debug, Clone, uniffi::Record)]
pub struct CommunityThread {
    pub first: CommunityPost,
    pub replies: Vec<CommunityPost>,
}

/// What the server decided about a post. `crisis`: show support (9-8-8).
#[derive(Debug, Clone, uniffi::Record)]
pub struct PostOutcome {
    pub status: String,
    pub post_id: Option<String>,
    pub reason: Option<String>,
    pub crisis: bool,
}

/// What the server said about a request to write.
#[derive(Debug, Clone, uniffi::Record)]
pub struct NoteRequestOutcome {
    pub status: String,
    pub reason: Option<String>,
    pub crisis: bool,
}

/// One read on the library's shelf.
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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

fn knowledge_topic(t: dutiva_core::library::KnowledgeTopic) -> KnowledgeTopic {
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

/// One joined room's newest post, for the pulse.
#[derive(Debug, Clone, uniffi::Record)]
pub struct CommunityRoomPulse {
    pub space: CommunitySpace,
    pub post: CommunityPost,
}

/// The community on Today.
#[derive(Debug, Clone, uniffi::Record)]
pub struct CommunityPulse {
    pub square: Option<CommunitySpace>,
    pub posts: Vec<CommunityPost>,
    pub week_count: u32,
    pub rooms: Vec<CommunityRoomPulse>,
}

/// One sentence in the member's own voice: its lip track (JSON, version 1)
/// and its WAV.
#[derive(Debug, Clone, uniffi::Record)]
pub struct OwnSpeechPart {
    pub track: String,
    pub wav: Vec<u8>,
}

/// The member's answer on one of Mira's replies.
#[derive(Debug, Clone, uniffi::Record)]
pub struct MiraFeedback {
    pub message_id: String,
    /// `helpful` or `unhelpful`.
    pub signal: String,
}

/// A habit kept in the glance's window, with how many days.
#[derive(Debug, Clone, uniffi::Record)]
pub struct HabitKeep {
    pub name: String,
    pub days: u32,
}

/// The last seven days, counting today: only what was done.
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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

/// A check-in note in the provider notes.
#[derive(Debug, Clone, uniffi::Record)]
pub struct NoteLine {
    pub day: String,
    pub note: String,
}

/// What the provider notes hold: the member's words and counts.
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct BiText {
    pub en: String,
    pub fr: String,
}

fn bi_text(b: dutiva_core::practice::Bilingual) -> BiText {
    BiText { en: b.en, fr: b.fr }
}

/// A passage a draft rests on.
#[derive(Debug, Clone, uniffi::Record)]
pub struct ReviewEvidence {
    pub quote: String,
    pub line: Option<u32>,
    pub supports: String,
}

/// A source's appraisal on the review desk.
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct ReviewSource {
    pub key: String,
    pub title: String,
    pub license: Option<String>,
    pub approved: bool,
}

/// A topic on the review desk.
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct ReviewDesk {
    pub appraisals: Vec<ReviewAppraisal>,
    pub topics: Vec<ReviewTopic>,
}

fn review_evidence(e: Vec<dutiva_core::library::Evidence>) -> Vec<ReviewEvidence> {
    e.into_iter()
        .map(|e| ReviewEvidence {
            quote: e.quote,
            line: e.line,
            supports: e.supports,
        })
        .collect()
}

fn review_desk(d: dutiva_core::library::ReviewDesk) -> ReviewDesk {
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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

fn checkin(c: dutiva_core::CheckinView) -> Checkin {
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
#[derive(Debug, Clone, uniffi::Record)]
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

fn steady(v: dutiva_core::SteadyView) -> Steady {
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct ValueChange {
    pub direction: String,
    pub pct: String,
}

fn value_change(c: dutiva_core::Change) -> ValueChange {
    ValueChange {
        direction: c.direction,
        pct: c.pct,
    }
}

/// One holding, marked at the last price the device read (Invest).
/// Amounts are in the portfolio's base currency.
#[derive(Debug, Clone, uniffi::Record)]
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

fn holding(h: dutiva_core::HoldingView) -> Holding {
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
#[derive(Debug, Clone, uniffi::Record)]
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

fn portfolio(p: dutiva_core::PortfolioView) -> Portfolio {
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct CallSize {
    pub budget_base: Option<String>,
    pub bound: String,
    pub tier: String,
    pub cost_cap_pct: Option<String>,
    pub market_cap_pct: Option<String>,
    pub sell_quantity: Option<String>,
}

/// Where the server would place a call.
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct CallReason {
    pub code: String,
    pub value: Option<String>,
    pub limit: Option<String>,
}

/// One live server-computed call.
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct InvestCalls {
    pub current: Vec<InvestCall>,
    pub scores: Vec<InvestCallScore>,
    /// The themes Tally researches.
    pub idea_themes: Vec<String>,
    /// Whether the holder edited the themes.
    pub idea_themes_customized: bool,
    pub read_at: Option<String>,
}

fn invest_calls(v: dutiva_core::InvestCallsView) -> InvestCalls {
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

// UniFFI's remote records mirror the shared Invest types. Their shapes
// are compile-checked and no field-by-field conversion is needed.

/// One day on the trend.
#[uniffi::remote(Record)]
pub struct TrendPoint {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// The book's value that day, exact.
    pub value: String,
}

/// One thing that changed overnight, in the holder's language.
#[uniffi::remote(Record)]
pub struct OvernightItem {
    /// Server id.
    pub id: String,
    /// The server's words.
    pub text: String,
}

/// One holding under a "what if".
#[uniffi::remote(Record)]
pub struct StressLeg {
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
#[uniffi::remote(Record)]
pub struct NewTrade {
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
#[uniffi::remote(Record)]
pub struct NewPastTrade {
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
#[uniffi::remote(Record)]
pub struct RecordTrade {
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
#[uniffi::remote(Record)]
pub struct TradeBreak {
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
#[uniffi::remote(Record)]
pub struct TradeOutcome {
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
#[uniffi::remote(Record)]
pub struct RecurringInput {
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
#[uniffi::remote(Record)]
pub struct CheckupReason {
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
#[uniffi::remote(Record)]
pub struct GoalInput {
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
#[uniffi::remote(Record)]
pub struct TopicInput {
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
#[uniffi::remote(Record)]
pub struct RuleCondition {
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
#[uniffi::remote(Record)]
pub struct RuleConditionInput {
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
#[uniffi::remote(Record)]
pub struct RuleInput {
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
#[uniffi::remote(Record)]
pub struct HeldState {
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
#[uniffi::remote(Record)]
pub struct DriverInput {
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
#[uniffi::remote(Record)]
pub struct CheckInput {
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
#[uniffi::remote(Record)]
pub struct TallySent {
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
#[derive(Debug, Clone, uniffi::Record)]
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

fn value_trend(t: dutiva_core::ValueTrend) -> ValueTrend {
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

/// One business check on a check-up, scheduled (Invest): when it is next
/// asked and whether it was reached.
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct ThesisFinding {
    pub id: String,
    pub error: bool,
    pub count: Option<u32>,
}

/// A kind of bet's starting points: its normal drop and usual role.
#[derive(Debug, Clone, uniffi::Record)]
pub struct ThesisArchetype {
    pub archetype: String,
    pub min_pct: u32,
    pub max_pct: u32,
    pub role: String,
}

/// One entry of a check-up's history, as parts (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct CheckupHistoryDiff {
    pub field: String,
    pub added: Vec<String>,
    pub removed: Vec<String>,
    pub changed: Vec<String>,
}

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

/// One headline, as a row shows it (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct NewsDay {
    /// `today`, `yesterday`, `earlier` or `undated`.
    pub when: String,
    /// `YYYY-MM-DD`, the holder's day; none when undated.
    pub day: Option<String>,
    pub rows: Vec<Headline>,
}

/// Headlines for Today or one holding (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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

fn headline(h: dutiva_core::HeadlineView) -> Headline {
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[uniffi::remote(Record)]
pub struct CompiledLine {
    /// `number`, `rule` or `reason`.
    pub kind: String,
    /// What it says, e.g. `runway`, `sleeve_band`, `reason`.
    pub key: String,
    /// What fills it, in order.
    pub args: Vec<String>,
}

/// One of the draft's ten articles (Invest).
#[derive(Debug, Clone, uniffi::Record)]
pub struct CharterArticle {
    pub id: String,
    pub errors: u32,
    pub warns: u32,
    pub compiled: Vec<CompiledLine>,
}

/// One capacity factor's points (Invest).
#[derive(Debug, Clone, uniffi::Record)]
pub struct CapacityFactor {
    pub id: String,
    pub points: u32,
    pub max: u32,
}

/// The risk read: tolerance, capacity, the binding level (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct RehearsalDrop {
    pub level: u32,
    pub loss: String,
    pub after: String,
    pub months: Option<String>,
    pub answer: Option<String>,
}

/// A goal's math: the return it needs and the levers (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct OwnRule {
    pub id: String,
    pub missing: Option<String>,
}

/// The rules pack's tax figures (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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

fn draft_charter_finding(v: dutiva_core::CharterFinding) -> CharterFinding {
    CharterFinding {
        id: v.id,
        severity: v.severity,
        article: v.article,
        subject: v.subject,
        count: v.count.and_then(|c| u32::try_from(c).ok()),
    }
}

fn draft_charter_article(v: dutiva_core::CharterArticleView) -> CharterArticle {
    CharterArticle {
        id: v.id,
        errors: v.errors,
        warns: v.warns,
        compiled: v.compiled,
    }
}

fn draft_capacity_factor(v: dutiva_core::CapacityFactorView) -> CapacityFactor {
    CapacityFactor {
        id: v.id,
        points: v.points,
        max: v.max,
    }
}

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

fn draft_rehearsal_drop(v: dutiva_core::RehearsalDropView) -> RehearsalDrop {
    RehearsalDrop {
        level: v.level,
        loss: v.loss,
        after: v.after,
        months: v.months,
        answer: v.answer,
    }
}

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

fn draft_own_rule(v: dutiva_core::OwnRuleView) -> OwnRule {
    OwnRule {
        id: v.id,
        missing: v.missing,
    }
}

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

fn draft_charter_draft(v: dutiva_core::CharterDraftView) -> CharterDraft {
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct ReviewAnswer {
    pub id: String,
    /// `held`, `failed` or `unclear`.
    pub result: String,
}

/// A drop line the holder set, and their words for it (Invest).
#[derive(Debug, Clone, uniffi::Record)]
pub struct DropLine {
    pub drawdown_pct: String,
    pub words: String,
}

/// One of the Charter's rules, as the server last read it (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct CharterWaiting {
    pub id: String,
    pub version: i64,
    pub effective_at: Option<String>,
    pub can_confirm: bool,
    pub reason: Option<String>,
}

/// The Charter, as the screens show it (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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

fn drop_line(l: dutiva_core::DropLineView) -> DropLine {
    DropLine {
        drawdown_pct: l.drawdown_pct,
        words: l.words,
    }
}

/// One conversation with Tally (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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

// UniFFI's remote records mirror the shared local-assistant types. Their
// shapes are compile-checked and no field-by-field conversion is needed.

/// The person's own model (ADR-0018): never the key itself.
#[uniffi::remote(Record)]
pub struct OwnModel {
    pub url: String,
    pub model: String,
    pub has_key: bool,
    /// A cloud provider: what the person types goes to it.
    pub cloud: bool,
}

/// One line of a turn for a model on this device.
#[uniffi::remote(Record)]
pub struct ChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    pub content: String,
}

/// Something a local model proposed with a reply (ADR-0018).
#[uniffi::remote(Record)]
pub struct LocalProposal {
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
#[uniffi::remote(Record)]
pub struct AssistantTurn {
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
#[uniffi::remote(Record)]
pub struct AssistantReply {
    pub thread_id: String,
    pub message_id: String,
    pub text: String,
    pub proposals: Vec<LocalProposal>,
}

/// What a streamed turn with the person's own model reports, in order:
/// `turn` (with `turn`; a crisis turn ends there), `piece` (more of the
/// reply, in `text`), `done` (with `reply`, as filed).
#[derive(Debug, Clone, uniffi::Record)]
pub struct AssistantEvent {
    pub kind: String,
    pub text: String,
    pub turn: Option<AssistantTurn>,
    pub reply: Option<AssistantReply>,
}

fn assistant_event(e: dutiva_core::AssistantEvent) -> AssistantEvent {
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

/// Receives a streamed own-model turn's events.
#[uniffi::export(with_foreign)]
pub trait AssistantListener: Send + Sync {
    /// One event; false stops the stream (what arrived is filed).
    fn on_event(&self, event: AssistantEvent) -> bool;
}

/// One message in a conversation, in the holder's language (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct TallySuggestion {
    pub id: String,
    pub kind: String,
    pub title: String,
    /// The server's JSON payload, for review-card evidence.
    pub payload: String,
    pub created_at: String,
}

/// Tally's tab (Invest).
#[derive(Debug, Clone, uniffi::Record)]
pub struct Tally {
    pub threads: Vec<TallyThread>,
    pub suggestions: Vec<TallySuggestion>,
    pub read_at: Option<String>,
}

/// How one trade went through (Invest).
#[derive(Debug, Clone, uniffi::Record)]
pub struct TradeFill {
    pub quantity: String,
    pub price: String,
    pub filled_at: String,
}

/// One trade from draft to done (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct StressShock {
    pub symbol: String,
    pub pct: String,
    pub fx: bool,
}

/// One saved "what if" (Invest).
#[derive(Debug, Clone, uniffi::Record)]
pub struct Scenario {
    pub id: String,
    pub name: String,
    pub shocks: Vec<StressShock>,
}

/// Everything the Trades screen shows (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct Stress {
    pub base_currency: String,
    pub before: Option<String>,
    pub after: Option<String>,
    pub change: Option<String>,
    pub change_pct: Option<String>,
    pub legs: Vec<StressLeg>,
}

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

fn shock_of(s: dutiva_core::Shock) -> StressShock {
    StressShock {
        symbol: s.symbol,
        pct: s.pct,
        fx: s.fx,
    }
}

fn shocks_in(shocks: Vec<StressShock>) -> Vec<dutiva_core::Shock> {
    shocks
        .into_iter()
        .map(|s| dutiva_core::Shock {
            symbol: s.symbol,
            pct: s.pct,
            fx: s.fx,
        })
        .collect()
}

fn trades_of(v: dutiva_core::TradesView) -> Trades {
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

fn stress_of(s: dutiva_core::StressView) -> Stress {
    Stress {
        base_currency: s.base_currency,
        before: s.before,
        after: s.after,
        change: s.change,
        change_pct: s.change_pct,
        legs: s.legs,
    }
}

/// One goal, with the server's verdict (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct ScanTopic {
    pub id: String,
    pub theme: String,
    pub direction: String,
    pub symbols: Vec<String>,
    pub note: Option<String>,
    pub last_reviewed_at: Option<String>,
}

/// One alert not dismissed, in the holder's language (Invest).
#[derive(Debug, Clone, uniffi::Record)]
pub struct InvestAlert {
    pub id: String,
    pub symbol: Option<String>,
    pub text: String,
    /// `new` or `acknowledged`.
    pub status: String,
    pub created_at: String,
}

/// One of the holder's alert rules and its last run (Invest).
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[derive(Debug, Clone, uniffi::Record)]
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

fn checkups_of(v: dutiva_core::CheckupsView) -> Checkups {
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
#[derive(Debug, Clone, uniffi::Record)]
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
#[uniffi::remote(Record)]
pub struct NewMemory {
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

fn memory(m: dutiva_core::MemoryView) -> Memory {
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
#[derive(Debug, Clone, uniffi::Record)]
pub struct SyncResult {
    pub pushed: u32,
    pub rejected: u32,
    pub accounts: u32,
    pub events: u32,
}

/// The core for one product on one device. Thread-safe; hold one for the
/// app's lifetime.
#[derive(uniffi::Object)]
pub struct DutivaCore(dutiva_core::Core);

#[uniffi::export]
impl DutivaCore {
    /// Opens (or creates) the encrypted database. `key` is 32 random bytes
    /// the app keeps in the platform's secure store (Keychain, Keystore).
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core =
            dutiva_core::Core::open_supabase(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// The seeded, always-offline preview book (two CAD accounts). For
    /// SwiftUI and Compose previews, demos and binding checks.
    ///
    /// # Errors
    /// A store failure.
    #[uniffi::constructor]
    pub fn preview() -> Result<Arc<Self>> {
        Ok(Arc::new(Self(dutiva_core::Core::open_preview()?)))
    }

    /// Wellness's core: its own account and memory vault, no cash ledger
    /// (ADR-0002). Give it a database file and key of its own.
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open_wellness(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core =
            dutiva_core::Core::open_wellness(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// Dutiva HR's core (ADR-0020): an organization's records, no cash
    /// ledger, no personal vault. A database file and key of its own.
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open_hr(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core = dutiva_core::Core::open_hr(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    // ------------------------------------------- Sentinel (ADR-0024) begin

    // ------------------------------------------- Sentinel (ADR-0024) end

    /// HR's door (online): claims any waiting invitation, then reads the
    /// member's organizations. Run after sign-in.
    pub fn hr_door(&self) -> Result<HrDoor> {
        Ok(hr_door(self.0.hr_door()?))
    }

    /// Creates the member's organization (self-serve) and lets them in.
    /// `Rejected("waitlist")` or `Rejected("capacity_reached")` when the
    /// platform is full.
    pub fn hr_create_organization(
        &self,
        name: String,
        legal_name: Option<String>,
    ) -> Result<HrDoor> {
        Ok(hr_door(self.0.hr_create_organization(&name, legal_name)?))
    }

    /// Asks to delete the active organization (online; its owner only),
    /// typing its name. It closes to every member at once and is purged in
    /// 30 days unless an owner keeps it; the door as it now stands.
    pub fn hr_close_organization(&self, confirm_name: String) -> Result<HrDoor> {
        Ok(hr_door(self.0.hr_close_organization(&confirm_name)?))
    }

    /// The organizations the signed-in person owns and asked to delete.
    pub fn hr_closing_organizations(&self) -> Result<Vec<HrClosingOrganization>> {
        Ok(self.0.hr_closing_organizations()?)
    }

    /// Keeps an organization its owner asked to delete, before its purge.
    pub fn hr_keep_organization(&self, organization_id: String) -> Result<HrDoor> {
        Ok(hr_door(self.0.hr_keep_organization(&organization_id)?))
    }

    /// Leaves the active organization (online); the door as it now stands.
    /// `InvalidHr("last_owner")` for its only owner.
    pub fn hr_leave_organization(&self) -> Result<HrDoor> {
        Ok(hr_door(self.0.hr_leave_organization()?))
    }

    /// The open cases' and tasks' due dates, soonest first (offline).
    pub fn hr_deadlines(&self) -> Result<Vec<HrDeadline>> {
        Ok(self.0.hr_deadlines()?)
    }

    /// The member's organizations, as last read.
    pub fn hr_memberships(&self) -> Result<Vec<HrMembership>> {
        Ok(self
            .0
            .hr_memberships()?
            .into_iter()
            .map(hr_membership)
            .collect())
    }

    /// The organization the member is working in.
    pub fn hr_active_membership(&self) -> Result<Option<HrMembership>> {
        Ok(self.0.hr_active_membership()?.map(hr_membership))
    }

    /// Works in another of the member's organizations.
    pub fn set_hr_active_organization(&self, organization_id: String) -> Result<()> {
        Ok(self.0.set_hr_active_organization(&organization_id)?)
    }

    /// The team, by name.
    pub fn hr_people(&self) -> Result<Vec<HrPerson>> {
        Ok(self.0.hr_people()?.into_iter().map(hr_person_out).collect())
    }

    /// Who may manage a person (empty id for someone new), by name.
    pub fn hr_manager_choices(&self, person_id: String) -> Result<Vec<HrPerson>> {
        Ok(self
            .0
            .hr_manager_choices(&person_id)?
            .into_iter()
            .map(hr_person_out)
            .collect())
    }

    /// Adds (empty id) or changes a person; returns the id.
    pub fn hr_save_person(&self, person: HrPerson) -> Result<String> {
        Ok(self.0.hr_save_person(hr_person_in(person))?)
    }

    /// The cases: open ones first, resolved at the end.
    pub fn hr_cases(&self) -> Result<Vec<HrCase>> {
        Ok(self.0.hr_cases()?.into_iter().map(hr_case_out).collect())
    }

    /// Opens (empty id) or changes a case; returns the id.
    /// (`hr_case`, not `case`: a C keyword breaks the generated header.)
    pub fn hr_save_case(&self, hr_case: HrCase) -> Result<String> {
        Ok(self.0.hr_save_case(hr_case_in(hr_case))?)
    }

    /// A case's notes, oldest first.
    pub fn hr_case_notes(&self, case_id: String) -> Result<Vec<HrCaseNote>> {
        Ok(self
            .0
            .hr_case_notes(&case_id)?
            .into_iter()
            .map(hr_note_out)
            .collect())
    }

    /// Adds a note to a case; returns its id.
    pub fn hr_add_case_note(&self, case_id: String, body: String) -> Result<String> {
        Ok(self.0.hr_add_case_note(&case_id, &body)?)
    }

    /// The tasks: unfinished first by due date, then the rest.
    pub fn hr_tasks(&self) -> Result<Vec<HrTask>> {
        Ok(self.0.hr_tasks()?.into_iter().map(hr_task_out).collect())
    }

    /// Adds (empty id) or changes a task; returns its id.
    pub fn hr_save_task(&self, task: HrTask) -> Result<String> {
        Ok(self.0.hr_save_task(hr_task_in(task))?)
    }

    /// The policies, by name.
    pub fn hr_policies(&self) -> Result<Vec<HrPolicy>> {
        Ok(self
            .0
            .hr_policies()?
            .into_iter()
            .map(hr_policy_out)
            .collect())
    }

    /// Adds or changes a policy; returns its id.
    pub fn hr_save_policy(&self, policy: HrPolicy) -> Result<String> {
        Ok(self.0.hr_save_policy(hr_policy_in(policy))?)
    }

    /// The findings: open first, most severe first.
    pub fn hr_findings(&self) -> Result<Vec<HrFinding>> {
        Ok(self
            .0
            .hr_findings()?
            .into_iter()
            .map(hr_finding_out)
            .collect())
    }

    /// Adds or changes a finding; returns its id.
    pub fn hr_save_finding(&self, finding: HrFinding) -> Result<String> {
        Ok(self.0.hr_save_finding(hr_finding_in(finding))?)
    }

    /// The obligations, by when they are next due.
    pub fn hr_obligations(&self) -> Result<Vec<HrObligation>> {
        Ok(self
            .0
            .hr_obligations()?
            .into_iter()
            .map(hr_obligation_out)
            .collect())
    }

    /// Adds or changes an obligation; returns its id.
    pub fn hr_save_obligation(&self, obligation: HrObligation) -> Result<String> {
        Ok(self.0.hr_save_obligation(hr_obligation_in(obligation))?)
    }

    /// HR's compliance score now, from the device's copy.
    pub fn hr_compliance_score(&self) -> Result<HrScore> {
        Ok(self.0.hr_compliance_score()?)
    }

    /// The score by month as the server recorded it, newest first.
    pub fn hr_score_history(&self) -> Result<Vec<HrScoreSnapshot>> {
        Ok(self.0.hr_score_history()?)
    }

    /// The member's notifications, newest first.
    pub fn hr_notifications(&self) -> Result<Vec<HrNotification>> {
        Ok(self.0.hr_notifications()?)
    }

    /// Marks one notification read (online), or every one with none.
    pub fn hr_mark_notifications_read(&self, id: Option<String>) -> Result<()> {
        Ok(self.0.hr_mark_notifications_read(id.as_deref())?)
    }

    /// Where the Advisor thinks on this device: `dutiva`, `device` or `own`.
    pub fn hr_advisor_brain(&self) -> Result<String> {
        Ok(self.0.hr_advisor_brain()?)
    }

    /// Chooses where the Advisor thinks.
    pub fn set_hr_advisor_brain(&self, brain: String) -> Result<()> {
        Ok(self.0.set_hr_advisor_brain(&brain)?)
    }

    /// The member's own model, if one is kept.
    pub fn hr_advisor_own_model(&self) -> Result<Option<HrOwnModel>> {
        Ok(self.0.hr_advisor_own_model()?)
    }

    /// Keeps the member's own model (`key`: `Some("")` forgets it).
    pub fn set_hr_advisor_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<()> {
        Ok(self.0.set_hr_advisor_own_model(&url, &model, key)?)
    }

    /// Forgets the member's own model and its key.
    pub fn clear_hr_advisor_own_model(&self) -> Result<()> {
        Ok(self.0.clear_hr_advisor_own_model()?)
    }

    /// The models an address serves.
    pub fn hr_advisor_own_probe(&self, url: String, key: Option<String>) -> Result<Vec<String>> {
        Ok(self.0.hr_advisor_own_probe(&url, key)?)
    }

    /// The member's conversations, newest first.
    pub fn hr_advisor_threads(&self) -> Result<Vec<HrAdvisorThread>> {
        Ok(self.0.hr_advisor_threads()?)
    }

    /// One conversation's messages, oldest first, each reply with what it
    /// showed when it came.
    pub fn hr_advisor_messages(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<HrAdvisorMessage>> {
        Ok(self.0.hr_advisor_messages(&thread_id, &lang)?)
    }

    /// Sends the member's words where the Advisor thinks (`dutiva` or
    /// `own`); a crisis turn is answered with the fixed reply.
    pub fn hr_advisor_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<HrAdvisorReply> {
        Ok(self.0.hr_advisor_send(thread_id.as_deref(), &text, &lang)?)
    }

    /// Builds a turn for a model on this device.
    pub fn hr_advisor_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<HrAdvisorTurn> {
        Ok(self
            .0
            .hr_advisor_local_turn(thread_id.as_deref(), &text, &lang)?)
    }

    /// Files a device model's reply, kept on this device only.
    pub fn hr_advisor_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
    ) -> Result<HrAdvisorReply> {
        Ok(self
            .0
            .hr_advisor_local_answer(thread_id.as_deref(), &text, &reply)?)
    }

    /// Deletes one conversation: here, or on the server first (online).
    pub fn forget_hr_advisor_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.forget_hr_advisor_thread(&thread_id)?)
    }

    /// Names a conversation on this device; an empty name goes back to
    /// its first words.
    pub fn rename_hr_advisor_thread(&self, thread_id: String, title: String) -> Result<()> {
        Ok(self.0.rename_hr_advisor_thread(&thread_id, &title)?)
    }

    /// The organization's documents.
    pub fn hr_documents(&self, lang: String) -> Result<Vec<HrDocument>> {
        Ok(self.0.hr_documents(&lang)?)
    }

    /// One document, its current version drawn, its trail and signers.
    pub fn hr_document(&self, id: String, lang: String) -> Result<HrDocumentDetail> {
        Ok(self.0.hr_document(&id, &lang)?)
    }

    /// Makes a document from a template; returns its id.
    pub fn hr_create_document(&self, new: HrNewDocument) -> Result<String> {
        Ok(self.0.hr_create_document(&new)?)
    }

    /// Approves a draft.
    pub fn hr_approve_document(&self, id: String) -> Result<()> {
        Ok(self.0.hr_approve_document(&id)?)
    }

    /// Archives a document.
    pub fn hr_archive_document(&self, id: String) -> Result<()> {
        Ok(self.0.hr_archive_document(&id)?)
    }

    /// Sends an approved document for signature (online).
    pub fn hr_send_for_signature(
        &self,
        id: String,
        signers: Vec<HrSigner>,
        lang: String,
    ) -> Result<()> {
        Ok(self.0.hr_send_for_signature(&id, &signers, &lang)?)
    }

    /// Takes a document back from its signers (online).
    pub fn hr_void_signature(&self, id: String) -> Result<()> {
        Ok(self.0.hr_void_signature(&id)?)
    }

    /// Starts a workflow run, kept on this device.
    pub fn hr_flow_start(&self, slug: String, lang: String) -> Result<HrFlowRun> {
        Ok(self.0.hr_flow_start(&slug, &lang)?)
    }

    /// A run, where it stands.
    pub fn hr_flow_run(&self, id: String, lang: String) -> Result<HrFlowRun> {
        Ok(self.0.hr_flow_run(&id, &lang)?)
    }

    /// The runs on this device, newest first.
    pub fn hr_flow_runs(&self, lang: String) -> Result<Vec<HrFlowRun>> {
        Ok(self.0.hr_flow_runs(&lang)?)
    }

    /// Answers the step a run is at.
    pub fn hr_flow_answer(
        &self,
        id: String,
        answer: Option<String>,
        lang: String,
    ) -> Result<HrFlowRun> {
        Ok(self.0.hr_flow_answer(&id, answer, &lang)?)
    }

    /// Goes back one step.
    pub fn hr_flow_back(&self, id: String, lang: String) -> Result<HrFlowRun> {
        Ok(self.0.hr_flow_back(&id, &lang)?)
    }

    /// Forgets a run.
    pub fn forget_hr_flow_run(&self, id: String) -> Result<()> {
        Ok(self.0.forget_hr_flow_run(&id)?)
    }

    /// The law changes Dutiva noticed, newest first.
    pub fn hr_law_updates(&self, lang: String) -> Result<Vec<HrLawUpdate>> {
        Ok(self.0.hr_law_updates(&lang)?)
    }

    /// The records of `kind`, for one person when given.
    pub fn hr_records(
        &self,
        kind: String,
        person_id: Option<String>,
    ) -> Result<Vec<HrGenericRecord>> {
        Ok(self.0.hr_records(&kind, person_id.as_deref())?)
    }

    /// Adds (empty id) or changes a record of `kind`; returns its id.
    pub fn hr_save_record(
        &self,
        kind: String,
        id: String,
        person_id: Option<String>,
        values: Vec<HrFieldValue>,
    ) -> Result<String> {
        Ok(self
            .0
            .hr_save_record(&kind, &id, person_id.as_deref(), &values)?)
    }

    /// The organization's settings, as last synced.
    pub fn hr_organization(&self) -> Result<HrOrganization> {
        Ok(self.0.hr_organization()?)
    }

    /// Changes the organization's settings (queued); billing stays the server's.
    pub fn hr_save_organization(&self, organization: HrOrganization) -> Result<()> {
        Ok(self.0.hr_save_organization(organization)?)
    }

    /// The team (online).
    pub fn hr_team(&self) -> Result<Vec<HrTeamMember>> {
        Ok(self.0.hr_team()?)
    }

    /// Invitations not yet accepted (online).
    pub fn hr_invitations(&self) -> Result<Vec<HrInvitation>> {
        Ok(self.0.hr_invitations()?)
    }

    /// Invites someone (online); whether the email went.
    pub fn hr_invite(
        &self,
        email: String,
        role: String,
        granted_modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<bool> {
        Ok(self.0.hr_invite(
            &email,
            &role,
            &granted_modules,
            access_expires_at.as_deref(),
        )?)
    }

    /// Withdraws an invitation (online).
    pub fn hr_revoke_invitation(&self, id: String) -> Result<()> {
        Ok(self.0.hr_revoke_invitation(&id)?)
    }

    /// Changes a member's role (online).
    pub fn hr_set_member_role(&self, member_id: String, role: String) -> Result<()> {
        Ok(self.0.hr_set_member_role(&member_id, &role)?)
    }

    /// Changes a scoped member's modules and end date (online).
    pub fn hr_set_member_scope(
        &self,
        member_id: String,
        granted_modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<()> {
        Ok(self.0.hr_set_member_scope(
            &member_id,
            &granted_modules,
            access_expires_at.as_deref(),
        )?)
    }

    /// Removes a member (online).
    pub fn hr_remove_member(&self, member_id: String) -> Result<()> {
        Ok(self.0.hr_remove_member(&member_id)?)
    }

    /// Stripe's checkout for a plan (online), to open in the browser.
    pub fn hr_billing_checkout(&self, plan: String, period: String) -> Result<String> {
        Ok(self.0.hr_billing_checkout(&plan, &period)?)
    }

    /// Stripe's billing portal (online), to open in the browser.
    pub fn hr_billing_portal(&self) -> Result<String> {
        Ok(self.0.hr_billing_portal()?)
    }

    /// Everything the member may read in the organization, as JSON.
    pub fn hr_export(&self) -> Result<String> {
        Ok(self.0.hr_export()?)
    }

    /// Asks Dutiva for help (online); the request's reference.
    pub fn hr_support_request(
        &self,
        category: String,
        subject: String,
        description: String,
        lang: String,
    ) -> Result<HrTicket> {
        Ok(self
            .0
            .hr_support_request(&category, &subject, &description, &lang)?)
    }

    /// The Advisor's facts, for one person, case or conversation when given.
    pub fn hr_memory_facts(
        &self,
        scope: Option<String>,
        entity_id: Option<String>,
        lang: String,
    ) -> Result<Vec<HrMemoryFact>> {
        Ok(self
            .0
            .hr_memory_facts(scope.as_deref(), entity_id.as_deref(), &lang)?)
    }

    /// Confirms a fact the Advisor inferred.
    pub fn hr_confirm_memory(&self, id: String) -> Result<()> {
        Ok(self.0.hr_confirm_memory(&id)?)
    }

    /// Corrects a fact's words.
    pub fn hr_correct_memory(&self, id: String, statement: String) -> Result<()> {
        Ok(self.0.hr_correct_memory(&id, &statement)?)
    }

    /// Forgets a fact.
    pub fn hr_forget_memory(&self, id: String) -> Result<()> {
        Ok(self.0.hr_forget_memory(&id)?)
    }

    /// Every analytics figure as of `today` (`YYYY-MM-DD`, offline).
    pub fn hr_analytics(&self, today: String) -> Result<HrAnalytics> {
        Ok(hr_analytics_out(self.0.hr_analytics(&today)?))
    }

    /// The applications to the organization's postings, newest first
    /// (offline; empty without Hiring).
    pub fn hr_applications(&self) -> Result<Vec<HrApplication>> {
        Ok(self
            .0
            .hr_applications()?
            .into_iter()
            .map(hr_application_out)
            .collect())
    }

    /// Moves an application to `status`, sent at the next sync.
    pub fn hr_set_application_status(&self, id: String, status: String) -> Result<()> {
        Ok(self.0.hr_set_application_status(&id, &status)?)
    }

    /// Everything assessed about a candidate (offline; owners and admins).
    pub fn hr_candidate_assessment(&self, candidate_id: String) -> Result<HrAssessment> {
        Ok(self.0.hr_candidate_assessment(&candidate_id)?)
    }

    /// A signed document as a watermarked PDF (online; owners and admins).
    pub fn hr_export_document_pdf(&self, id: String, lang: String) -> Result<HrExportFile> {
        Ok(self.0.hr_export_document_pdf(&id, &lang)?)
    }

    /// Any document's current version as a watermarked PDF or Word file
    /// (`pdf` or `docx`); not stored.
    pub fn hr_export_document(
        &self,
        id: String,
        lang: String,
        format: String,
    ) -> Result<HrExportFile> {
        Ok(self.0.hr_export_document(&id, &lang, &format)?)
    }

    /// A document's stored copies, newest first (offline).
    pub fn hr_document_exports(&self, id: String) -> Result<Vec<HrStoredExport>> {
        Ok(self
            .0
            .hr_document_exports(&id)?
            .into_iter()
            .map(hr_stored_export_out)
            .collect())
    }

    /// A signed link to a stored copy, good for an hour (online).
    pub fn hr_stored_export_link(&self, export_id: String, lang: String) -> Result<String> {
        Ok(self.0.hr_stored_export_link(&export_id, &lang)?)
    }

    /// A signed document's completion record as text.
    pub fn hr_completion_record(&self, id: String, lang: String) -> Result<HrExportFile> {
        Ok(self.0.hr_completion_record(&id, &lang)?)
    }

    /// What a signing link opens; no session is used (online).
    pub fn hr_signing_package(&self, token: String) -> Result<HrSigningPackage> {
        Ok(self.0.hr_signing_package(&token)?)
    }

    /// Notes that the signer opened the document (best effort).
    pub fn hr_signing_viewed(&self, token: String) -> Result<()> {
        Ok(self.0.hr_signing_viewed(&token)?)
    }

    /// Signs with the typed name and the signature's PNG; whether the
    /// document is now signed by everyone.
    pub fn hr_sign_by_token(
        &self,
        token: String,
        signed_name: String,
        png: Vec<u8>,
    ) -> Result<bool> {
        Ok(self.0.hr_sign_by_token(&token, &signed_name, &png)?)
    }

    /// Declines to sign.
    pub fn hr_decline_by_token(&self, token: String) -> Result<()> {
        Ok(self.0.hr_decline_by_token(&token)?)
    }

    /// Runs an action the member confirmed, checked again whole (the
    /// tool, its params, the member's role, the record it names).
    /// `today` is the member's day (`YYYY-MM-DD`).
    pub fn hr_run_action(
        &self,
        tool: String,
        params: String,
        lang: String,
        today: String,
    ) -> Result<HrActionOutcome> {
        Ok(self.0.hr_run_action(&tool, &params, &lang, &today)?)
    }

    /// Attaches a file to the next Advisor message, read on this device.
    pub fn hr_advisor_attach(&self, name: String, bytes: Vec<u8>) -> Result<HrAttachment> {
        Ok(self.0.hr_advisor_attach(&name, &bytes)?)
    }

    /// What is attached to the next message, in order.
    pub fn hr_advisor_attachments(&self) -> Vec<HrAttachment> {
        self.0.hr_advisor_attachments()
    }

    /// Removes one attachment.
    pub fn hr_advisor_detach(&self, id: String) {
        self.0.hr_advisor_detach(&id);
    }

    /// Removes every attachment (leaving the conversation).
    pub fn hr_advisor_clear_attachments(&self) {
        self.0.hr_advisor_clear_attachments();
    }

    /// Whether the signed-in person is Dutiva staff (online).
    pub fn hr_is_staff(&self) -> Result<bool> {
        Ok(self.0.hr_is_staff()?)
    }

    /// The model providers, by name (online; staff only).
    pub fn hr_model_providers(&self) -> Result<Vec<HrModelProvider>> {
        Ok(self.0.hr_model_providers()?)
    }

    /// The model routes, by key (online; staff only).
    pub fn hr_model_routes(&self) -> Result<Vec<HrModelRoute>> {
        Ok(self.0.hr_model_routes()?)
    }

    /// Registers a provider; its id (online; staff only).
    pub fn hr_register_model_provider(
        &self,
        name: String,
        base_url: String,
        secret: Option<String>,
        accepts: Vec<String>,
    ) -> Result<String> {
        Ok(self
            .0
            .hr_register_model_provider(&name, &base_url, secret.as_deref(), &accepts)?)
    }

    /// Points a route at a provider and model (online; staff only).
    pub fn hr_assign_model_route(
        &self,
        route_id: String,
        provider_id: String,
        model: String,
        accepts: Vec<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .hr_assign_model_route(&route_id, &provider_id, &model, &accepts)?)
    }

    /// Turns a provider on or off (online; staff only).
    pub fn hr_set_model_provider_active(&self, provider_id: String, active: bool) -> Result<()> {
        Ok(self.0.hr_set_model_provider_active(&provider_id, active)?)
    }

    /// Wellness's seeded, always-offline preview vault: sample memories in
    /// every state, no ledger, nobody signed in.
    ///
    /// # Errors
    /// A store failure.
    #[uniffi::constructor]
    pub fn wellness_preview() -> Result<Arc<Self>> {
        Ok(Arc::new(Self(dutiva_core::Core::open_wellness_preview()?)))
    }

    /// Emails a sign-in code (invite-only).
    ///
    /// # Errors
    /// `Offline`, `Rejected`.
    pub fn request_code(&self, email: String) -> Result<()> {
        Ok(self.0.request_code(&email)?)
    }

    /// Signs in with the emailed code.
    ///
    /// # Errors
    /// `Rejected` for a wrong or expired code.
    pub fn verify_code(&self, email: String, code: String) -> Result<()> {
        Ok(self.0.verify_code(&email, &code)?)
    }

    /// Signs in from the emailed link's landing URL — its fragment carries
    /// the session tokens.
    ///
    /// # Errors
    /// `Rejected` when the URL has no usable tokens, `SignedOut` when the
    /// server refuses them.
    pub fn accept_link(&self, url: String) -> Result<()> {
        Ok(self.0.accept_link(&url)?)
    }

    /// The signed-in email, if any. Works offline.
    ///
    /// # Errors
    /// A store failure.
    pub fn signed_in_email(&self) -> Result<Option<String>> {
        Ok(self.0.signed_in_email()?)
    }

    /// Signs out and erases this device's copy, unsynced entries included.
    ///
    /// # Errors
    /// A store failure.
    pub fn sign_out(&self) -> Result<()> {
        Ok(self.0.sign_out()?)
    }

    /// Accounts with synced and projected balances.
    ///
    /// # Errors
    /// A store failure.
    pub fn accounts(&self) -> Result<Vec<Account>> {
        Ok(self
            .0
            .accounts()?
            .into_iter()
            .map(|a| Account {
                id: a.id,
                name: a.name,
                kind: a.kind,
                currency: a.currency,
                synced_balance: a.synced_balance,
                projected_balance: a.projected_balance,
                pending_count: a.pending_count,
            })
            .collect())
    }

    /// Cash per currency across every account.
    ///
    /// # Errors
    /// A store failure.
    pub fn cash_totals(&self) -> Result<Vec<CashTotal>> {
        Ok(self
            .0
            .cash_totals()?
            .into_iter()
            .map(|t| CashTotal {
                currency: t.currency,
                synced: t.synced,
                projected: t.projected,
                pending_count: t.pending_count,
                accounts: t.accounts,
            })
            .collect())
    }

    /// One account's ledger, newest first.
    ///
    /// # Errors
    /// `AccountNotFound`, a store failure.
    pub fn entries(&self, account_id: String) -> Result<Vec<Entry>> {
        Ok(self
            .0
            .entries(&account_id)?
            .into_iter()
            .map(|e| Entry {
                id: e.id,
                kind: e.kind,
                amount: e.amount,
                currency: e.currency,
                balance_after: e.balance_after,
                note: e.note,
                created_at: e.created_at,
                state: e.state,
                error: e.error,
                cancellable: e.cancellable,
            })
            .collect())
    }

    /// Records a deposit or withdrawal on the device; pending until the
    /// next sync. Returns the entry's id.
    ///
    /// # Errors
    /// `InvalidAmount`, `Overdraft`, `AccountNotFound`.
    pub fn record_cash(
        &self,
        account_id: String,
        kind: CashMove,
        amount: String,
        note: Option<String>,
    ) -> Result<String> {
        let kind = match kind {
            CashMove::Deposit => CashKind::Deposit,
            CashMove::Withdrawal => CashKind::Withdrawal,
        };
        Ok(self
            .0
            .record_cash(&account_id, kind, &amount, note.as_deref())?)
    }

    /// Takes back an entry that has never left the device.
    ///
    /// # Errors
    /// `AlreadySent` once the server may hold it.
    pub fn cancel_pending(&self, op_id: String) -> Result<()> {
        Ok(self.0.cancel_pending(&op_id)?)
    }

    /// Clears a refused entry after the member has seen why.
    ///
    /// # Errors
    /// A store failure.
    pub fn dismiss_rejected(&self, op_id: String) -> Result<()> {
        Ok(self.0.dismiss_rejected(&op_id)?)
    }

    /// RFC 3339 time of the last complete sync.
    ///
    /// # Errors
    /// A store failure.
    pub fn last_sync_at(&self) -> Result<Option<String>> {
        Ok(self.0.last_sync_at()?)
    }

    // ── memories ──────────────────────────────────────────────────────

    /// Live memories, newest first, drafts included.
    ///
    /// # Errors
    /// A store failure.
    pub fn memories(&self) -> Result<Vec<Memory>> {
        Ok(self.0.memories()?.into_iter().map(memory).collect())
    }

    /// One live memory.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn memory(&self, id: String) -> Result<Memory> {
        Ok(memory(self.0.memory(&id)?))
    }

    /// Writes a memory the member typed or carried in; returns its id.
    ///
    /// # Errors
    /// `InvalidMemory`.
    pub fn remember(&self, new: NewMemory) -> Result<String> {
        Ok(self.0.remember(&new)?)
    }

    /// Changes a memory's words and kind.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn edit_memory(&self, id: String, text: String, kind: String) -> Result<()> {
        Ok(self.0.edit_memory(&id, &text, &kind)?)
    }

    /// The words to carry to another Dutiva app (a confirmed memory, not
    /// one kept on this device only).
    ///
    /// # Errors
    /// `MemoryNotFound`; `InvalidMemory` for a draft or a device-only one.
    pub fn carry_text(&self, id: String) -> Result<String> {
        Ok(self.0.carry_text(&id)?)
    }

    /// Keeps what the member carried in: `imported`, no assistant consent.
    ///
    /// # Errors
    /// `InvalidMemory`: empty, too long, or an unknown kind.
    pub fn keep_carried(&self, text: String, kind: String, device_only: bool) -> Result<String> {
        Ok(self.0.keep_carried(&text, &kind, device_only)?)
    }

    /// Confirms a draft the model proposed, with consent.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn confirm_memory(&self, id: String) -> Result<()> {
        Ok(self.0.confirm_memory(&id)?)
    }

    /// Declines a draft: it is deleted.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn decline_memory(&self, id: String) -> Result<()> {
        Ok(self.0.decline_memory(&id)?)
    }

    /// Lets the assistant read a memory, or stops it.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn set_memory_consent(&self, id: String, allow: bool) -> Result<()> {
        Ok(self.0.set_memory_consent(&id, allow)?)
    }

    /// Withdraws the assistant's access to every memory.
    ///
    /// # Errors
    /// A store failure.
    pub fn revoke_all_memory_consent(&self) -> Result<()> {
        Ok(self.0.revoke_all_memory_consent()?)
    }

    /// Moves a memory to this device only, or back; returns its id afterwards.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn set_memory_device_only(&self, id: String, device_only: bool) -> Result<String> {
        Ok(self.0.set_memory_device_only(&id, device_only)?)
    }

    /// Deletes a memory everywhere.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn forget_memory(&self, id: String) -> Result<()> {
        Ok(self.0.forget_memory(&id)?)
    }

    /// Memories waiting for "still true?".
    ///
    /// # Errors
    /// A store failure.
    pub fn memories_due_for_review(&self) -> Result<Vec<Memory>> {
        Ok(self
            .0
            .memories_due_for_review()?
            .into_iter()
            .map(memory)
            .collect())
    }

    /// The member's answer to "still true?".
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn answer_memory_review(&self, id: String, still_true: bool) -> Result<()> {
        Ok(self.0.answer_memory_review(&id, still_true)?)
    }

    /// What the assistant may read, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn assistant_context(&self, limit: u32) -> Result<Vec<Memory>> {
        Ok(self
            .0
            .assistant_context(limit)?
            .into_iter()
            .map(memory)
            .collect())
    }

    // ── check-ins (Wellness) ─────────────────────────────────────────

    /// The check-in for `day` (`YYYY-MM-DD`), if there is one.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day.
    pub fn checkin(&self, day: String) -> Result<Option<Checkin>> {
        Ok(self.0.checkin(&day)?.map(checkin))
    }

    /// The device's recent check-ins, newest day first.
    ///
    /// # Errors
    /// A store failure.
    pub fn recent_checkins(&self) -> Result<Vec<Checkin>> {
        Ok(self.0.recent_checkins()?.into_iter().map(checkin).collect())
    }

    /// Saves `day`'s check-in, replacing its mood, energy, sensory load, note and who may read it.
    ///
    /// # Errors
    /// `InvalidCheckin`: a bad day, a scale outside 1 to 5, nothing said,
    /// or a product without check-ins.
    pub fn save_checkin(
        &self,
        day: String,
        mood: Option<u8>,
        energy: Option<u8>,
        note: Option<String>,
        sensory_load: Option<u8>,
        mira_reads: bool,
    ) -> Result<Checkin> {
        Ok(checkin(self.0.save_checkin(
            &day,
            mood,
            energy,
            note.as_deref(),
            sensory_load,
            mira_reads,
        )?))
    }

    // ── steadying (Invest, ADR-0013) ──────────────────────────────────

    /// Today as the steadying rules see it, for `day` (`YYYY-MM-DD`).
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or another product.
    pub fn steady(&self, day: String) -> Result<Steady> {
        Ok(steady(self.0.steady(&day)?))
    }

    /// How the holder feels about money today: `settled`, `uneasy`, `anxious`,
    /// or `skipped`. Stays on this device.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day, an unknown feeling or another
    /// product.
    pub fn set_money_feeling(&self, day: String, feeling: String) -> Result<Steady> {
        Ok(steady(self.0.set_money_feeling(&day, &feeling)?))
    }

    /// "Show amounts anyway", for this day only.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or another product.
    pub fn show_amounts_today(&self, day: String) -> Result<Steady> {
        Ok(steady(self.0.show_amounts_today(&day)?))
    }

    /// The daily check-in on or off, and "Hide dollar amounts".
    ///
    /// # Errors
    /// `InvalidCheckin` for another product.
    pub fn set_steady_settings(&self, checkin_on: bool, hide_amounts: bool) -> Result<()> {
        Ok(self.0.set_steady_settings(checkin_on, hide_amounts)?)
    }

    /// Deletes every money check-in on this device; the settings stay.
    ///
    /// # Errors
    /// A store failure.
    pub fn forget_money_feelings(&self) -> Result<()> {
        Ok(self.0.forget_money_feelings()?)
    }

    // ── the portfolio (Invest) ────────────────────────────────────────

    /// The book marked at the last prices the device read.
    ///
    /// # Errors
    /// A store failure.
    pub fn portfolio(&self) -> Result<Portfolio> {
        Ok(portfolio(self.0.portfolio()?))
    }

    /// Invest's server-computed calls and their measured track record
    /// (ADR-0036); empty where the server refuses the tier.
    ///
    /// # Errors
    /// A store failure.
    pub fn invest_calls(&self) -> Result<InvestCalls> {
        Ok(invest_calls(self.0.invest_calls()?))
    }

    /// Asks Tally to research ideas now (internal tier only).
    ///
    /// # Errors
    /// A network, refusal or store failure.
    pub fn request_invest_ideas(&self) -> Result<()> {
        Ok(self.0.request_invest_ideas()?)
    }

    /// Replaces the themes Tally researches (internal tier only).
    ///
    /// # Errors
    /// A network, refusal or store failure.
    pub fn save_invest_idea_themes(&self, themes: Vec<String>) -> Result<()> {
        Ok(self.0.save_invest_idea_themes(&themes)?)
    }

    /// The whole book's value over the last `days` daily checks (2 to
    /// 400), with the market index over the same days.
    ///
    /// # Errors
    /// A store failure.
    pub fn value_trend(&self, days: u32) -> Result<ValueTrend> {
        Ok(value_trend(self.0.value_trend(days)?))
    }

    /// What changed overnight, in `lang` (`en` or `fr`), at most five.
    ///
    /// # Errors
    /// A store failure.
    pub fn overnight(&self, lang: String) -> Result<Vec<OvernightItem>> {
        Ok(self.0.overnight(&lang)?)
    }

    // ── check-ups (Invest) ────────────────────────────────────────────

    /// Everything Check-ups shows, in `lang`, as of `now` (RFC 3339;
    /// empty for the device's clock).
    ///
    /// # Errors
    /// Another product, a bad language or time; a store failure.
    pub fn checkups(&self, lang: String, now: String) -> Result<Checkups> {
        Ok(checkups_of(self.0.checkups(&lang, &now)?))
    }

    /// Answers one business check (`yes`, `no` or `unsure`) through the
    /// server; the check-up's new status.
    ///
    /// # Errors
    /// `Rejected` (`invalid_answer`, `check_not_found`), the online errors.
    pub fn answer_check(
        &self,
        thesis_id: String,
        check_id: String,
        answer: String,
    ) -> Result<String> {
        Ok(self.0.answer_check(&thesis_id, &check_id, &answer)?)
    }

    /// Adds a question (`break` or `drift`) to a check-up.
    ///
    /// # Errors
    /// `Rejected` (`check_question`, `check_bucket`, `check_max`), the
    /// online errors.
    pub fn add_check(&self, thesis_id: String, question: String, bucket: String) -> Result<()> {
        Ok(self.0.add_check(&thesis_id, &question, &bucket)?)
    }

    /// Removes a question; one that was reached needs a reason.
    ///
    /// # Errors
    /// `Rejected` (`rewrite_reason_required`, `check_not_found`), the
    /// online errors.
    pub fn remove_check(
        &self,
        thesis_id: String,
        check_id: String,
        reason: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .remove_check(&thesis_id, &check_id, reason.as_deref())?)
    }

    /// Writes a check-up: a new one for a holding, or a change to its
    /// reason or role; its id. One that is off track needs a reason.
    ///
    /// # Errors
    /// `Rejected` (`checkup_text`, `invalid_intent`, `invalid_symbol`,
    /// `invalid_asset_class`, `checkup_exists`, `thesis_not_found`,
    /// `rewrite_reason_required`), the online errors.
    pub fn save_checkup(&self, checkup: CheckupInput) -> Result<String> {
        Ok(self.0.save_checkup(&dutiva_core::CheckupInput {
            id: checkup.id,
            asset_class: checkup.asset_class,
            symbol: checkup.symbol,
            thesis: checkup.thesis,
            intent: checkup.intent,
            reason: checkup.reason,
            archetype: checkup.archetype,
            drivers: checkup.drivers,
            drawdown_min: checkup.drawdown_min,
            drawdown_max: checkup.drawdown_max,
            review_kind: checkup.review_kind,
            review_date: checkup.review_date,
            not_betting_on: checkup.not_betting_on,
        })?)
    }

    /// Writes a business check with how it is measured: a new one, or a
    /// change (a reached one loosened needs a reason).
    ///
    /// # Errors
    /// `Rejected` (`check_question`, `check_bucket`, `check_driver`,
    /// `check_operator`, `check_source`, `check_max`, `check_not_found`,
    /// `rewrite_reason_required`, …), the online errors.
    pub fn save_check(
        &self,
        thesis_id: String,
        check: CheckInput,
        reason: Option<String>,
    ) -> Result<()> {
        Ok(self.0.save_check(&thesis_id, &check, reason.as_deref())?)
    }

    /// A check-up's history in `lang`, newest first, days in `now`'s
    /// offset.
    ///
    /// # Errors
    /// `InvalidMessage`, `Rejected("thesis_not_found")`, a store failure.
    pub fn checkup_history(
        &self,
        thesis_id: String,
        lang: String,
        now: String,
    ) -> Result<Vec<CheckupHistoryEntry>> {
        Ok(self
            .0
            .checkup_history(&thesis_id, &lang, &now)?
            .into_iter()
            .map(|e| CheckupHistoryEntry {
                id: e.id,
                kind: e.kind,
                created_at: e.created_at,
                saves: e.saves,
                fields: e.fields,
                intent: e.intent,
                answer: e.answer,
                question: e.question,
                reason: e.reason,
                status_from: e.status_from,
                status_to: e.status_to,
                diffs: e
                    .diffs
                    .into_iter()
                    .map(|d| CheckupHistoryDiff {
                        field: d.field,
                        added: d.added,
                        removed: d.removed,
                        changed: d.changed,
                    })
                    .collect(),
                marked: e.marked,
            })
            .collect())
    }

    /// Every kind of bet with its starting points.
    pub fn thesis_archetypes(&self) -> Vec<ThesisArchetype> {
        self.0
            .thesis_archetypes()
            .into_iter()
            .map(|a| ThesisArchetype {
                archetype: a.archetype,
                min_pct: a.min_pct,
                max_pct: a.max_pct,
                role: a.role,
            })
            .collect()
    }

    /// Writes a goal; its id.
    ///
    /// # Errors
    /// `Rejected` (`goal_title`, `goal_metric`, `goal_op`, `goal_target`,
    /// `invalid_date`, `goal_not_found`), the online errors.
    pub fn save_goal(&self, goal: GoalInput) -> Result<String> {
        Ok(self.0.save_goal(&goal)?)
    }

    /// Deletes a goal.
    ///
    /// # Errors
    /// `Rejected("goal_not_found")`, the online errors.
    pub fn delete_goal(&self, id: String) -> Result<()> {
        Ok(self.0.delete_goal(&id)?)
    }

    /// Writes a topic; its id.
    ///
    /// # Errors
    /// `Rejected` (`topic_theme`, `topic_direction`, `invalid_symbol`,
    /// `topic_symbols`, `topic_note`, `topic_not_found`), the online
    /// errors.
    pub fn save_topic(&self, topic: TopicInput) -> Result<String> {
        Ok(self.0.save_topic(&topic)?)
    }

    /// Marks a topic as looked at today.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`, the online errors.
    pub fn review_topic(&self, id: String) -> Result<()> {
        Ok(self.0.review_topic(&id)?)
    }

    /// Deletes a topic.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`, the online errors.
    pub fn delete_topic(&self, id: String) -> Result<()> {
        Ok(self.0.delete_topic(&id)?)
    }

    /// Deletes a check-up and its questions.
    ///
    /// # Errors
    /// `Rejected("thesis_not_found")`, the online errors.
    pub fn delete_checkup(&self, id: String) -> Result<()> {
        Ok(self.0.delete_checkup(&id)?)
    }

    /// Writes an alert rule: a new one, or a change to an editable one.
    ///
    /// # Errors
    /// `Rejected` (`rule_name`, `invalid_cadence`, `rule_conditions`,
    /// `rule_metric`, `rule_op`, `rule_value`, `rule_title`,
    /// `invalid_symbol`, `rule_scope`, `rule_not_found`,
    /// `rule_not_editable`), the online errors.
    pub fn save_rule(&self, rule: RuleInput) -> Result<()> {
        Ok(self.0.save_rule(&rule)?)
    }

    /// Turns an alert rule on or off.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`, the online errors.
    pub fn set_rule_enabled(&self, id: String, enabled: bool) -> Result<()> {
        Ok(self.0.set_rule_enabled(&id, enabled)?)
    }

    /// Deletes an alert rule.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`, the online errors.
    pub fn delete_rule(&self, id: String) -> Result<()> {
        Ok(self.0.delete_rule(&id)?)
    }

    /// Adds an account (`external` or `paper`, in `CAD` or `USD`); its id.
    ///
    /// # Errors
    /// `Rejected` (`account_name`, `invalid_kind`, `invalid_currency`),
    /// the online errors.
    pub fn add_account(&self, name: String, kind: String, currency: String) -> Result<String> {
        Ok(self.0.add_account(&name, &kind, &currency)?)
    }

    /// Renames an account.
    ///
    /// # Errors
    /// `Rejected("account_name")`, `AccountNotFound`, the online errors.
    pub fn rename_account(&self, id: String, name: String) -> Result<()> {
        Ok(self.0.rename_account(&id, &name)?)
    }

    /// An alert's triage: `new`, `acknowledged` or `dismissed`.
    ///
    /// # Errors
    /// `Rejected("invalid_status")`, the online errors.
    pub fn set_alert_status(&self, id: String, status: String) -> Result<()> {
        Ok(self.0.set_alert_status(&id, &status)?)
    }

    // ── trades (Invest) ───────────────────────────────────────────────

    /// Everything the Trades screen shows, as of `now` (RFC 3339; empty
    /// for the device's clock).
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    pub fn trades(&self, now: String) -> Result<Trades> {
        Ok(trades_of(self.0.trades(&now)?))
    }

    /// Drafts a trade for the holder to review; its id.
    ///
    /// # Errors
    /// `Rejected` (`invalid_side`, `invalid_quantity`, `invalid_price`,
    /// `invalid_symbol`, `limit_price_required`, `account_not_found`, …),
    /// the online errors.
    pub fn draft_trade(&self, trade: NewTrade) -> Result<String> {
        Ok(self.0.draft_trade(&trade)?)
    }

    /// Approves a draft for later.
    ///
    /// # Errors
    /// `Rejected` (`order_not_found`, `order_not_open`), the online errors.
    pub fn approve_trade(&self, id: String) -> Result<()> {
        Ok(self.0.approve_trade(&id)?)
    }

    /// Cancels an open trade.
    ///
    /// # Errors
    /// `Rejected` (`order_not_found`, `order_not_open`), the online errors.
    pub fn cancel_trade(&self, id: String) -> Result<()> {
        Ok(self.0.cancel_trade(&id)?)
    }

    /// "I made this trade", through the server and its Charter.
    ///
    /// # Errors
    /// `Rejected` (`order_not_open`, `invalid_price`, the server's own),
    /// the online errors.
    pub fn record_trade(&self, id: String, record: RecordTrade) -> Result<TradeOutcome> {
        Ok(self.0.record_trade(&id, &record)?)
    }

    /// Records a trade already made elsewhere.
    ///
    /// # Errors
    /// `Rejected` (as a draft, `invalid_date`, the server's own), the
    /// online errors.
    pub fn record_past_trade(&self, trade: NewPastTrade) -> Result<()> {
        Ok(self.0.record_past_trade(&trade)?)
    }

    /// A dividend paid on a holding.
    ///
    /// # Errors
    /// `InvalidAmount`; `Rejected` (`position_not_found`), the online
    /// errors.
    pub fn record_dividend(
        &self,
        account_id: String,
        symbol: String,
        amount: String,
    ) -> Result<()> {
        Ok(self.0.record_dividend(&account_id, &symbol, &amount)?)
    }

    /// A split on a holding: `ratio` new units for each one held.
    ///
    /// # Errors
    /// `Rejected` (`invalid_ratio`, `position_not_found`), the online
    /// errors.
    pub fn record_split(&self, account_id: String, symbol: String, ratio: String) -> Result<()> {
        Ok(self.0.record_split(&account_id, &symbol, &ratio)?)
    }

    /// Adds an instrument to the watchlist.
    ///
    /// # Errors
    /// `Rejected` (`invalid_symbol`, `already_watched`), the online errors.
    pub fn watch(&self, symbol: String, asset_class: String) -> Result<()> {
        Ok(self.0.watch(&symbol, &asset_class)?)
    }

    /// Takes an instrument off the watchlist.
    ///
    /// # Errors
    /// The online errors.
    pub fn unwatch(&self, id: String) -> Result<()> {
        Ok(self.0.unwatch(&id)?)
    }

    /// Adds or changes a recurring contribution.
    ///
    /// # Errors
    /// `InvalidAmount`; `Rejected` (`invalid_cadence`, `invalid_date`,
    /// `account_not_found`), the online errors.
    pub fn save_recurring(&self, recurring: RecurringInput) -> Result<()> {
        Ok(self.0.save_recurring(&recurring)?)
    }

    /// Stops a recurring contribution.
    ///
    /// # Errors
    /// The online errors.
    pub fn delete_recurring(&self, id: String) -> Result<()> {
        Ok(self.0.delete_recurring(&id)?)
    }

    /// The book under `shocks`, beside the book as it is.
    ///
    /// # Errors
    /// `Rejected("invalid_shock")`; a store failure.
    pub fn stress(&self, shocks: Vec<StressShock>) -> Result<Stress> {
        Ok(stress_of(self.0.stress(&shocks_in(shocks))?))
    }

    /// Keeps a "what if" by name.
    ///
    /// # Errors
    /// `Rejected` (`scenario_name`, `invalid_shock`), the online errors.
    pub fn save_scenario(&self, name: String, shocks: Vec<StressShock>) -> Result<()> {
        Ok(self.0.save_scenario(&name, &shocks_in(shocks))?)
    }

    /// Forgets a saved "what if".
    ///
    /// # Errors
    /// The online errors.
    pub fn delete_scenario(&self, id: String) -> Result<()> {
        Ok(self.0.delete_scenario(&id)?)
    }

    /// This year's realized gains on sales, as CSV text, in `now`'s
    /// calendar year (RFC 3339 with the device's offset).
    ///
    /// # Errors
    /// A bad time; a store failure.
    pub fn realized_csv(&self, now: String) -> Result<String> {
        Ok(self.0.realized_csv(&now)?)
    }

    // ── the Charter (Invest) ──────────────────────────────────────────

    /// The Charter as of `now` (RFC 3339; empty for the device's clock).
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    pub fn charter(&self, now: String) -> Result<Charter> {
        let v = self.0.charter(&now)?;
        Ok(Charter {
            state: v.state,
            version: v.version,
            signed_at: v.signed_at,
            signed_name: v.signed_name,
            stale: v.stale,
            drawdown_pct: v.drawdown_pct,
            fired: v.fired.map(drop_line),
            drop_lines: v.drop_lines.into_iter().map(drop_line).collect(),
            rules: v
                .monitors
                .into_iter()
                .map(|m| CharterRule {
                    key: m.key,
                    subject: m.subject,
                    status: m.status,
                    now: m.now,
                    limit: m.limit,
                    op: m.op,
                })
                .collect(),
            cooling_off_hours: v.cooling_off_hours,
            annual_review: v.annual_review,
            review_due: v.review_due,
            waiting: v.waiting.map(|w| CharterWaiting {
                id: w.id,
                version: w.version,
                effective_at: w.effective_at,
                can_confirm: w.can_confirm,
                reason: w.reason,
            }),
            draft_id: v.draft_id,
            needs_reason: v.needs_reason,
            decisions: v
                .decisions
                .into_iter()
                .map(|d| CharterDecision {
                    id: d.id,
                    kind: d.kind,
                    what: d.what,
                    why: d.why,
                    expected: d.expected,
                    check_at: d.check_at,
                    due: d.due,
                    outcome: d.outcome,
                    note: d.note,
                    created_at: d.created_at,
                })
                .collect(),
            due: v.due,
            goals: v
                .goals
                .into_iter()
                .map(|g| CharterGoalRead {
                    id: g.id,
                    name: g.name,
                    status: g.status,
                    funded_pct: g.funded_pct,
                    required_pct: g.required_pct,
                    base_pct: g.base_pct,
                })
                .collect(),
            read_at: v.read_at,
        })
    }

    /// Signs the draft with the holder's name (a reason from version 2).
    ///
    /// # Errors
    /// `Rejected` (`draft_not_found`, `name_required`, `reason_required`,
    /// the server's own), the online errors.
    pub fn sign_charter(
        &self,
        draft_id: String,
        name: String,
        reason: Option<String>,
    ) -> Result<()> {
        Ok(self.0.sign_charter(&draft_id, &name, reason.as_deref())?)
    }

    /// Signs the draft as the annual review: every test answered.
    ///
    /// # Errors
    /// `Rejected` (`review_incomplete`, `name_required`,
    /// `reason_required`, the server's own), the online errors.
    pub fn sign_charter_review(
        &self,
        draft_id: String,
        name: String,
        reason: Option<String>,
        answers: Vec<ReviewAnswer>,
    ) -> Result<()> {
        let answers: Vec<(String, String)> =
            answers.into_iter().map(|a| (a.id, a.result)).collect();
        Ok(self
            .0
            .sign_charter_review(&draft_id, &name, reason.as_deref(), &answers)?)
    }

    /// Confirms a risk edit once its wait is over.
    ///
    /// # Errors
    /// `Rejected` (`nothing_waiting`, `still_waiting`), the online errors.
    pub fn confirm_charter(&self, id: String) -> Result<()> {
        Ok(self.0.confirm_charter(&id)?)
    }

    /// Drops a risk edit still waiting.
    ///
    /// # Errors
    /// `Rejected` (`nothing_waiting`), the online errors.
    pub fn withdraw_charter(&self, id: String) -> Result<()> {
        Ok(self.0.withdraw_charter(&id)?)
    }

    /// How a logged decision went.
    ///
    /// # Errors
    /// `Rejected` (`bad_outcome`, `decision_not_due`, `decision_answered`),
    /// the online errors.
    pub fn answer_decision(&self, id: String, outcome: String, note: Option<String>) -> Result<()> {
        Ok(self.0.answer_decision(&id, &outcome, note.as_deref())?)
    }

    // ── writing the Charter (Invest) ──────────────────────────────────

    /// The draft as of `now` (RFC 3339 with the holder's offset; empty for
    /// the device's clock); none when there is no draft.
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    pub fn charter_draft(&self, now: String) -> Result<Option<CharterDraft>> {
        Ok(self.0.charter_draft(&now)?.map(draft_charter_draft))
    }

    /// Starts a draft on the server, from the Charter in force or blank.
    ///
    /// # Errors
    /// The online errors.
    pub fn start_charter_draft(&self, now: String) -> Result<CharterDraft> {
        Ok(draft_charter_draft(self.0.start_charter_draft(&now)?))
    }

    /// One edit to the draft, on this device at once: `set`, `add`,
    /// `remove`, `up`, `down`.
    ///
    /// # Errors
    /// `Rejected` (`no_draft`, `unknown_field`, `bad_number`, ...).
    pub fn edit_charter_draft(
        &self,
        op: String,
        path: String,
        value: String,
        now: String,
    ) -> Result<CharterDraft> {
        Ok(draft_charter_draft(
            self.0.edit_charter_draft(&op, &path, &value, &now)?,
        ))
    }

    /// Sends the draft's unsent changes.
    ///
    /// # Errors
    /// The online errors; the changes stay for the next try.
    pub fn save_charter_draft(&self) -> Result<()> {
        Ok(self.0.save_charter_draft()?)
    }

    /// Deletes the draft; the Charter in force stays.
    ///
    /// # Errors
    /// `Rejected` (`no_draft`), the online errors.
    pub fn discard_charter_draft(&self) -> Result<()> {
        Ok(self.0.discard_charter_draft()?)
    }

    /// Tally interviews the holder on one article of the draft.
    ///
    /// # Errors
    /// `Rejected` (`unknown_article`, `interview_on_server`, `no_draft`)
    /// and `tally_send`'s.
    pub fn tally_interview(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        article: String,
    ) -> Result<TallySent> {
        Ok(self
            .0
            .tally_interview(thread_id.as_deref(), &text, &lang, &article)?)
    }

    // ── headlines (Invest) ────────────────────────────────────────────

    /// Headlines for Today (`symbol` empty) or one holding, as of `now`
    /// (RFC 3339 with the holder's offset; empty for the device's clock).
    /// `expanded` shows a holding's rows past the first ones.
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    pub fn news(&self, symbol: String, now: String, expanded: bool) -> Result<News> {
        let v = self.0.news(&symbol, &now, expanded)?;
        Ok(News {
            scope: v.scope,
            hidden: v.hidden,
            empty: v.empty,
            days: v
                .days
                .into_iter()
                .map(|d| NewsDay {
                    when: d.when,
                    day: d.day,
                    rows: d.rows.into_iter().map(headline).collect(),
                })
                .collect(),
            more: v.more,
            can_show_fewer: v.can_show_fewer,
            price: v.price.into_iter().map(headline).collect(),
            no_business: v.no_business,
            paywalled_hidden: v.paywalled_hidden,
            paywalled_sources: v.paywalled_sources,
            show_paywalled: v.show_paywalled,
            muted: v.muted,
            read_at: v.read_at,
        })
    }

    /// Hides a publisher's headlines (through the server).
    ///
    /// # Errors
    /// `Rejected` (`source_required`), the online errors.
    pub fn mute_news_source(&self, source: String) -> Result<()> {
        Ok(self.0.mute_news_source(&source)?)
    }

    /// Shows a muted publisher's headlines again (through the server).
    ///
    /// # Errors
    /// The online errors.
    pub fn unmute_news_source(&self, source: String) -> Result<()> {
        Ok(self.0.unmute_news_source(&source)?)
    }

    /// Shows or hides hard-paywalled sources, on this device only.
    ///
    /// # Errors
    /// Another product; a store failure.
    pub fn set_show_paywalled(&self, show: bool) -> Result<()> {
        Ok(self.0.set_show_paywalled(show)?)
    }

    // ── Tally (Invest) ────────────────────────────────────────────────

    /// Tally's tab in `lang`: conversations and the review inbox.
    ///
    /// # Errors
    /// Another product or language; a store failure.
    pub fn tally(&self, lang: String) -> Result<Tally> {
        let v = self.0.tally(&lang)?;
        Ok(Tally {
            threads: v
                .threads
                .into_iter()
                .map(|t| TallyThread {
                    id: t.id,
                    title: t.title,
                    updated_at: t.updated_at,
                    closed: t.closed,
                    on_device: t.on_device,
                })
                .collect(),
            suggestions: v
                .suggestions
                .into_iter()
                .map(|s| TallySuggestion {
                    id: s.id,
                    kind: s.kind,
                    title: s.title,
                    payload: s.payload,
                    created_at: s.created_at,
                })
                .collect(),
            read_at: v.read_at,
        })
    }

    /// One conversation's messages, oldest first, in `lang`.
    ///
    /// # Errors
    /// Another product or language; a store failure.
    pub fn tally_messages(&self, thread_id: String, lang: String) -> Result<Vec<TallyMessage>> {
        Ok(self
            .0
            .tally_messages(&thread_id, &lang)?
            .into_iter()
            .map(|m| TallyMessage {
                id: m.id,
                role: m.role,
                text: m.text,
                proposed: m.proposed,
                warnings: m.warnings,
                undone: m.undone,
                can_undo: m.can_undo,
                feedback: m.feedback,
                crisis: m.crisis,
                created_at: m.created_at,
            })
            .collect())
    }

    /// Sends a message to Tally; a crisis turn is never sent.
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`, the server's own),
    /// the online errors.
    pub fn tally_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<TallySent> {
        Ok(self.0.tally_send(thread_id.as_deref(), &text, &lang)?)
    }

    // ── Where the assistant thinks (ADR-0018) ─────────────────────────

    /// Where the assistant thinks on this device: `dutiva`, `device` or
    /// `own`.
    ///
    /// # Errors
    /// A product without an assistant; a vault read.
    pub fn assistant_brain(&self) -> Result<String> {
        Ok(self.0.assistant_brain()?)
    }

    /// Chooses where the assistant thinks.
    ///
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a vault write.
    pub fn set_assistant_brain(&self, brain: String) -> Result<()> {
        Ok(self.0.set_assistant_brain(&brain)?)
    }

    /// The person's own model, if one is kept.
    ///
    /// # Errors
    /// A product without an assistant; a vault read.
    pub fn own_model(&self) -> Result<Option<OwnModel>> {
        Ok(self.0.own_model()?)
    }

    /// Keeps the person's own model and key or token (`Some("")` forgets
    /// it, `None` keeps the one kept for the same address).
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`); `InvalidMessage` for an
    /// empty model name; a vault write.
    pub fn set_own_model(&self, url: String, model: String, key: Option<String>) -> Result<()> {
        Ok(self.0.set_own_model(&url, &model, key)?)
    }

    /// Forgets the person's own model and its key; the conversations kept
    /// here go too when `forget_talks`.
    ///
    /// # Errors
    /// A vault write.
    pub fn clear_own_model(&self, forget_talks: bool) -> Result<()> {
        Ok(self.0.clear_own_model(forget_talks)?)
    }

    /// The models an address serves.
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`, `needs_key`), `Offline`.
    pub fn own_model_probe(&self, url: String, key: Option<String>) -> Result<Vec<String>> {
        Ok(self.0.own_model_probe(&url, key)?)
    }

    /// Builds a turn for a model on this device, after the crisis check;
    /// the person's words are filed (a crisis turn files the fixed reply,
    /// or nothing).
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`,
    /// `thread_not_found`, `dutiva_brain`); another product or language.
    pub fn assistant_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<AssistantTurn> {
        Ok(self.0.assistant_turn(thread_id.as_deref(), &text, &lang)?)
    }

    /// Files a device model's whole reply, kept on this device only.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`), `Server` (`local_empty`); a vault
    /// write.
    pub fn assistant_answer(
        &self,
        thread_id: String,
        message_id: String,
        reply: String,
    ) -> Result<AssistantReply> {
        Ok(self.0.assistant_answer(&thread_id, &message_id, &reply)?)
    }

    /// A turn with the person's own model, streamed: `turn`, the reply's
    /// pieces as the model writes them, then `done` with the reply as
    /// filed. A crisis turn ends after `turn` and reaches no model.
    ///
    /// # Errors
    /// `Rejected` (`not_own_brain`, `empty_message`, `thread_not_found`,
    /// `needs_key`, `own_model_unreachable`, `own_model_missing`), `Server`.
    pub fn assistant_own_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        listener: Arc<dyn AssistantListener>,
    ) -> Result<bool> {
        Ok(self
            .0
            .assistant_own_send(thread_id.as_deref(), &text, &lang, &mut |e| {
                listener.on_event(assistant_event(e))
            })?)
    }

    /// Takes back the person's words (the model could not answer); returns
    /// them.
    ///
    /// # Errors
    /// `InvalidMessage` for words not in that thread; a vault write.
    pub fn assistant_take_back(&self, thread_id: String, message_id: String) -> Result<String> {
        Ok(self.0.assistant_take_back(&thread_id, &message_id)?)
    }

    /// What a local model proposed in one conversation, oldest first.
    ///
    /// # Errors
    /// A vault read.
    pub fn assistant_proposals(&self, thread_id: String) -> Result<Vec<LocalProposal>> {
        Ok(self.0.assistant_proposals(&thread_id)?)
    }

    /// The person's say on one proposal: keeping a fact writes the memory;
    /// keeping a symbol only marks it (the app watches it).
    ///
    /// # Errors
    /// `Rejected` (`proposal_not_found`, `proposal_settled`); a memory's
    /// refusals.
    pub fn settle_assistant_proposal(
        &self,
        message_id: String,
        index: u32,
        keep: bool,
    ) -> Result<()> {
        Ok(self.0.settle_assistant_proposal(&message_id, index, keep)?)
    }

    /// Forgets one conversation kept on this device.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`); a vault write.
    pub fn forget_assistant_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.forget_assistant_thread(&thread_id)?)
    }

    /// A one-off ask for a model on this device (`greeting`, `letter` on
    /// `today`): its lines, or none when there is nothing to ask.
    ///
    /// # Errors
    /// `InvalidMessage` for an unknown ask, language or day.
    pub fn assistant_ask(
        &self,
        kind: String,
        lang: String,
        today: String,
    ) -> Result<Vec<ChatLine>> {
        Ok(self.0.assistant_ask(&kind, &lang, &today)?)
    }

    /// Files a device model's answer to a one-off ask: the greeting's line,
    /// or the letter, kept.
    ///
    /// # Errors
    /// As `assistant_ask`; a vault write.
    pub fn assistant_asked(
        &self,
        kind: String,
        lang: String,
        today: String,
        reply: String,
    ) -> Result<Option<String>> {
        Ok(self.0.assistant_asked(&kind, &lang, &today, &reply)?)
    }

    /// `helpful`, `incorrect`, `unclear` or `risky` on one answer.
    ///
    /// # Errors
    /// `Rejected` (`unknown_reaction`, `message_not_found`), the online
    /// errors.
    pub fn tally_react(&self, thread_id: String, message_id: String, event: String) -> Result<()> {
        Ok(self.0.tally_react(&thread_id, &message_id, &event)?)
    }

    /// Takes back the proposals one answer filed.
    ///
    /// # Errors
    /// `Rejected` (`already_undone`), the online errors.
    pub fn tally_undo(&self, thread_id: String, message_id: String) -> Result<()> {
        Ok(self.0.tally_undo(&thread_id, &message_id)?)
    }

    /// Accepts a proposal from the review inbox.
    ///
    /// # Errors
    /// `Rejected` (`suggestion_not_found`, the server's own), the online
    /// errors.
    pub fn accept_suggestion(&self, id: String) -> Result<()> {
        Ok(self.0.accept_suggestion(&id)?)
    }

    /// Dismisses a proposal.
    ///
    /// # Errors
    /// The online errors.
    pub fn dismiss_suggestion(&self, id: String) -> Result<()> {
        Ok(self.0.dismiss_suggestion(&id)?)
    }

    /// Whether Tally can answer now.
    ///
    /// # Errors
    /// The online errors.
    pub fn tally_available(&self) -> Result<bool> {
        Ok(self.0.tally_available()?)
    }

    /// Words in a reason, as the server counts them.
    #[must_use]
    pub fn reason_words(&self, text: String) -> u32 {
        dutiva_core::trades::reason_words(&text)
    }

    // ── exercises and paths (Wellness) ────────────────────────────────

    /// The guided-exercise catalogue.
    ///
    /// # Errors
    /// The online errors.
    pub fn exercises(&self) -> Result<Vec<Exercise>> {
        Ok(self.0.exercises()?.into_iter().map(exercise).collect())
    }

    /// Starts a run of an exercise; returns its id.
    ///
    /// # Errors
    /// The online errors.
    pub fn start_exercise(&self, exercise_id: String, proposed_by_mira: bool) -> Result<String> {
        Ok(self.0.start_exercise(&exercise_id, proposed_by_mira)?)
    }

    /// Finishes a run, keeping what the member wrote.
    ///
    /// # Errors
    /// The online errors.
    pub fn finish_exercise(
        &self,
        run_id: String,
        answers: Vec<ExerciseAnswer>,
        closing: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .finish_exercise(&run_id, &answers, closing.as_deref())?)
    }

    /// The paths and the member's place on them.
    ///
    /// # Errors
    /// The online errors.
    pub fn paths(&self) -> Result<Paths> {
        Ok(paths_view(self.0.paths()?))
    }

    /// Starts a path (one active at a time); returns the enrolment's id.
    ///
    /// # Errors
    /// `InvalidPractice`, the online errors.
    pub fn start_path(&self, path_id: String) -> Result<String> {
        Ok(self.0.start_path(&path_id)?)
    }

    /// Checks or unchecks a step of the active path.
    ///
    /// # Errors
    /// `InvalidPractice`, the online errors.
    pub fn set_path_step(&self, enrollment_id: String, position: u32, done: bool) -> Result<()> {
        Ok(self.0.set_path_step(&enrollment_id, position, done)?)
    }

    /// Leaves the active path.
    ///
    /// # Errors
    /// The online errors.
    pub fn leave_path(&self, enrollment_id: String) -> Result<()> {
        Ok(self.0.leave_path(&enrollment_id)?)
    }

    /// Starts an exercise Mira suggested, on the member's yes.
    ///
    /// # Errors
    /// `InvalidMessage`, the online errors.
    pub fn keep_mira_exercise(&self, message_id: String, index: u32) -> Result<ExerciseRun> {
        let (run_id, e) = self.0.keep_mira_exercise(&message_id, index)?;
        Ok(ExerciseRun {
            run_id,
            exercise: exercise(e),
        })
    }

    /// Starts a path Mira suggested, on the member's yes.
    ///
    /// # Errors
    /// `InvalidMessage`, `InvalidPractice`, the online errors.
    pub fn keep_mira_path(&self, message_id: String, index: u32) -> Result<String> {
        Ok(self.0.keep_mira_path(&message_id, index)?)
    }

    // ── the community (Wellness) ──────────────────────────────────────

    /// The member's handle, standing and rooms.
    ///
    /// # Errors
    /// The online errors.
    pub fn community_me(&self) -> Result<CommunityMe> {
        Ok(self.0.community_me()?)
    }

    /// The rooms, in order.
    ///
    /// # Errors
    /// The online errors.
    pub fn spaces(&self) -> Result<Vec<CommunitySpace>> {
        Ok(self.0.spaces()?.into_iter().map(community_space).collect())
    }

    /// Joins or leaves a room.
    ///
    /// # Errors
    /// The online errors.
    pub fn set_space_joined(&self, space_id: String, joined: bool) -> Result<()> {
        Ok(self.0.set_space_joined(&space_id, joined)?)
    }

    /// A room's threads, 30 at a time.
    ///
    /// # Errors
    /// The online errors.
    /// The server's fixed topic list, in order.
    pub fn topic_list(&self) -> Result<Vec<CommunityTopic>> {
        Ok(self.0.topic_list()?)
    }

    /// The member's topics, oldest first — never sent anywhere.
    pub fn topics(&self) -> Result<Vec<TopicView>> {
        Ok(self.0.topics()?)
    }

    /// The "not interested" keys.
    pub fn topic_blocks(&self) -> Result<Vec<String>> {
        Ok(self.0.topic_blocks()?)
    }

    /// Pick a topic (`source` `member` or `mira`).
    pub fn add_topic(&self, key: String, source: String) -> Result<()> {
        Ok(self.0.add_topic(&key, &source)?)
    }

    /// Take a topic off.
    pub fn remove_topic(&self, key: String) -> Result<()> {
        Ok(self.0.remove_topic(&key)?)
    }

    /// "Not interested in this topic".
    pub fn block_topic(&self, key: String) -> Result<()> {
        Ok(self.0.block_topic(&key)?)
    }

    /// Undo a "not interested".
    pub fn unblock_topic(&self, key: String) -> Result<()> {
        Ok(self.0.unblock_topic(&key)?)
    }

    /// For you, ranked on the device.
    pub fn for_you(&self) -> Result<Vec<RankedPost>> {
        Ok(self
            .0
            .for_you()?
            .into_iter()
            .map(|r| RankedPost {
                post: community_post(r.post),
                reason: r.reason,
            })
            .collect())
    }

    /// Today's private moments, in priority order.
    pub fn moments(&self, today: String) -> Result<Vec<PrivateMomentView>> {
        Ok(self
            .0
            .moments(&today)?
            .into_iter()
            .map(private_moment)
            .collect())
    }

    /// For you, whole: ranked posts with private moments woven in.
    pub fn for_you_feed(&self, today: String) -> Result<Vec<FeedItemView>> {
        Ok(self
            .0
            .for_you_feed(&today)?
            .into_iter()
            .map(feed_item)
            .collect())
    }

    pub fn following_feed(&self, today: String) -> Result<Vec<FeedItemView>> {
        Ok(self
            .0
            .following_feed(&today)?
            .into_iter()
            .map(feed_item)
            .collect())
    }

    /// Following's next older page, thirty posts per tap.
    pub fn following_feed_page(
        &self,
        today: String,
        before: Option<String>,
    ) -> Result<Vec<FeedItemView>> {
        Ok(self
            .0
            .following_feed_page(&today, before.as_deref())?
            .into_iter()
            .map(feed_item)
            .collect())
    }

    /// Today's shared check-in row: the member's own circle first.
    pub fn shared_checkins(&self) -> Result<Vec<SharedCheckin>> {
        Ok(self
            .0
            .shared_checkins()?
            .into_iter()
            .map(shared_checkin)
            .collect())
    }

    /// Marks a circle opened; kept on this device only.
    pub fn mark_checkin_opened(&self, id: String) -> Result<()> {
        Ok(self.0.mark_checkin_opened(&id)?)
    }

    /// Shares today's check-in to the row; the server decides its status.
    pub fn share_checkin(
        &self,
        mood: String,
        line: Option<String>,
        lang: String,
    ) -> Result<PostOutcome> {
        let out = self.0.share_checkin(&mood, line.as_deref(), &lang)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }

    /// Holds a shared check-in, or unholds it.
    pub fn set_checkin_held(&self, checkin_id: String, held: bool) -> Result<()> {
        Ok(self.0.set_checkin_held(&checkin_id, held)?)
    }

    /// Takes the member's own shared check-in down.
    pub fn take_down_checkin(&self, checkin_id: String) -> Result<()> {
        Ok(self.0.take_down_checkin(&checkin_id)?)
    }

    /// A handle's profile, with shared milestones and posts.
    pub fn profile(&self, handle: String) -> Result<CommunityProfile> {
        Ok(community_profile(self.0.profile(&handle)?))
    }

    /// Follows a handle, or unfollows it. Quiet — they are never told.
    pub fn set_handle_following(&self, handle: String, following: bool) -> Result<()> {
        Ok(self.0.set_handle_following(&handle, following)?)
    }

    /// Blocks a handle, or unblocks it. Quiet — they are never told.
    pub fn set_handle_blocked(&self, handle: String, blocked: bool) -> Result<()> {
        Ok(self.0.set_handle_blocked(&handle, blocked)?)
    }

    /// Shares a vault milestone as its own kind of post.
    pub fn share_milestone(
        &self,
        space_id: String,
        milestone_id: String,
        audience: String,
    ) -> Result<PostOutcome> {
        let out = self
            .0
            .share_milestone(&space_id, &milestone_id, &audience)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }

    /// Saves the profile's one about line; the server moderates it.
    pub fn set_about(&self, about: String) -> Result<PostOutcome> {
        let out = self.0.set_about(&about)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }

    /// Whether "Private moments in my feed" is on.
    pub fn private_moments_on(&self) -> Result<bool> {
        Ok(self.0.private_moments_on()?)
    }

    /// Turns private moments in the feed on or off.
    pub fn set_private_moments_on(&self, on: bool) -> Result<()> {
        Ok(self.0.set_private_moments_on(on)?)
    }

    /// The milestones the member marked in Story, newest first.
    pub fn milestones(&self) -> Result<Vec<MilestoneView>> {
        Ok(self.0.milestones()?)
    }

    /// Marks a milestone: the member's words and the day they chose.
    pub fn mark_milestone(&self, text: String, day: String) -> Result<String> {
        Ok(self.0.mark_milestone(&text, &day)?)
    }

    /// Takes a milestone mark off.
    pub fn unmark_milestone(&self, id: String) -> Result<()> {
        Ok(self.0.unmark_milestone(&id)?)
    }

    /// Notes the milestone became a post.
    pub fn milestone_shared(&self, id: String, post_id: String) -> Result<()> {
        Ok(self.0.milestone_shared(&id, &post_id)?)
    }

    /// Holds a post, or unholds it — the feed's one gesture.
    pub fn set_post_held(&self, post_id: String, held: bool) -> Result<()> {
        Ok(self.0.set_post_held(&post_id, held)?)
    }

    /// Saves a post to the private shelf, or takes it off.
    pub fn set_post_saved(&self, post_id: String, saved: bool) -> Result<()> {
        Ok(self.0.set_post_saved(&post_id, saved)?)
    }

    /// The shelf: saved posts, newest save first.
    pub fn saved_posts(&self) -> Result<Vec<CommunityPost>> {
        Ok(self
            .0
            .saved_posts()?
            .into_iter()
            .map(community_post)
            .collect())
    }

    /// Muted handles, on the device.
    pub fn muted_handles(&self) -> Result<Vec<String>> {
        Ok(self.0.muted_handles()?)
    }

    /// Mutes a handle, or unmutes it. Quiet — they are never told.
    pub fn set_handle_muted(&self, handle: String, muted: bool) -> Result<()> {
        Ok(self.0.set_handle_muted(&handle, muted)?)
    }

    pub fn threads(&self, space_id: String, before: Option<String>) -> Result<Vec<CommunityPost>> {
        Ok(self
            .0
            .threads(&space_id, before.as_deref())?
            .into_iter()
            .map(community_post)
            .collect())
    }

    /// A thread with its replies.
    ///
    /// # Errors
    /// `InvalidPost`, the online errors.
    pub fn thread(&self, post_id: String) -> Result<CommunityThread> {
        let (first, replies) = self.0.thread(&post_id)?;
        Ok(CommunityThread {
            first: community_post(first),
            replies: replies.into_iter().map(community_post).collect(),
        })
    }

    /// Chooses the member's handle.
    ///
    /// # Errors
    /// `Rejected` (`handle_invalid:<reason>`, `handle_taken`), the online errors.
    pub fn create_handle(&self, handle: String) -> Result<()> {
        Ok(self.0.create_handle(&handle)?)
    }

    /// Posts or replies; the server decides what happens to it.
    ///
    /// # Errors
    /// `InvalidPost`, `Rejected`, the online errors.
    pub fn post(
        &self,
        space_id: String,
        parent_id: Option<String>,
        body: String,
        media_path: Option<String>,
        audience: String,
    ) -> Result<PostOutcome> {
        let o = self.0.post(
            &space_id,
            parent_id.as_deref(),
            &body,
            media_path.as_deref(),
            &audience,
        )?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Published posts in a room containing the words (two characters or more).
    ///
    /// # Errors
    /// The online errors.
    pub fn search_room(&self, space_id: String, query: String) -> Result<Vec<CommunityPost>> {
        Ok(self
            .0
            .search_room(&space_id, &query)?
            .into_iter()
            .map(community_post)
            .collect())
    }

    /// Shares a check-in's note to the public square; the server decides it.
    ///
    /// # Errors
    /// `InvalidPost`, the online errors.
    pub fn share_to_square(&self, note: String) -> Result<PostOutcome> {
        let o = self.0.share_to_square(&note)?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Changes the words of the member's own post; the server decides again.
    ///
    /// # Errors
    /// `InvalidPost`, `Rejected` (`not_editable`), the online errors.
    pub fn edit_post(&self, post_id: String, body: String) -> Result<PostOutcome> {
        let o = self.0.edit_post(&post_id, &body)?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Asks a person to look again (`post`, `note` or `request`).
    ///
    /// # Errors
    /// `InvalidPost`, `Rejected` (`not_appealable`), the online errors.
    pub fn appeal(&self, kind: String, id: String, note: Option<String>) -> Result<()> {
        Ok(self.0.appeal(&kind, &id, note.as_deref())?)
    }

    /// The community on Today: the square's newest posts by people, this
    /// week's count, and up to two joined rooms' newest.
    ///
    /// # Errors
    /// The online errors.
    pub fn community_pulse(&self) -> Result<CommunityPulse> {
        let p = self.0.community_pulse()?;
        Ok(CommunityPulse {
            square: p.square.map(community_space),
            posts: p.posts.into_iter().map(community_post).collect(),
            week_count: p.week_count,
            rooms: p
                .rooms
                .into_iter()
                .map(|r| CommunityRoomPulse {
                    space: community_space(r.space),
                    post: community_post(r.post),
                })
                .collect(),
        })
    }

    /// Whether the house bot's posts are hidden ("Bot replies" off).
    ///
    /// # Errors
    /// `Store`.
    pub fn hide_bots(&self) -> Result<bool> {
        Ok(self.0.hide_bots()?)
    }

    /// Hides or shows the house bot's posts (the device keeps it at once).
    ///
    /// # Errors
    /// `Store`, the online errors.
    pub fn set_hide_bots(&self, hidden: bool) -> Result<()> {
        Ok(self.0.set_hide_bots(hidden)?)
    }

    /// Deletes one of the member's own posts.
    ///
    /// # Errors
    /// The online errors.
    pub fn delete_post(&self, post_id: String) -> Result<()> {
        Ok(self.0.delete_post(&post_id)?)
    }

    /// Reports a post.
    ///
    /// # Errors
    /// `InvalidPost`, the online errors.
    pub fn report_post(&self, post_id: String, reason: String, note: Option<String>) -> Result<()> {
        Ok(self.0.report_post(&post_id, &reason, note.as_deref())?)
    }

    // ── private notes, photos, the library (Wellness) ─────────────────

    /// The notes inbox.
    ///
    /// # Errors
    /// The online errors.
    pub fn notes(&self) -> Result<NotesInbox> {
        Ok(self.0.notes()?)
    }

    /// A thread's notes, oldest first; older with `before`.
    ///
    /// # Errors
    /// `InvalidPost`, the online errors.
    pub fn note_thread(&self, thread_id: String, before: Option<String>) -> Result<NoteThreadView> {
        Ok(self.0.note_thread(&thread_id, before.as_deref())?)
    }

    /// Asks to write to a post's author.
    ///
    /// # Errors
    /// `InvalidPost`, `Rejected` (`tier_gate`, `request_pending`, `unavailable`), the online errors.
    pub fn request_note(
        &self,
        post_id: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<NoteRequestOutcome> {
        let o = self
            .0
            .request_note(&post_id, &body, media_path.as_deref())?;
        Ok(NoteRequestOutcome {
            status: o.status,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Asks to write to a handle directly, from a profile or check-in.
    ///
    /// # Errors
    /// The online errors.
    pub fn request_note_to_handle(
        &self,
        handle: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<NoteRequestOutcome> {
        let o = self
            .0
            .request_note_to_handle(&handle, &body, media_path.as_deref())?;
        Ok(NoteRequestOutcome {
            status: o.status,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Accepts a request (the new thread's id) or lets it go.
    ///
    /// # Errors
    /// The online errors.
    pub fn respond_note(&self, request_id: String, accept: bool) -> Result<Option<String>> {
        Ok(self.0.respond_note(&request_id, accept)?)
    }

    /// Sends a note; the server decides it.
    ///
    /// # Errors
    /// `InvalidPost`, `Rejected`, the online errors.
    pub fn send_note(
        &self,
        thread_id: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<PostOutcome> {
        let o = self.0.send_note(&thread_id, &body, media_path.as_deref())?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Blocks the other member in a thread.
    ///
    /// # Errors
    /// The online errors.
    pub fn block_in_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.block_in_thread(&thread_id)?)
    }

    /// Unblocks someone, by the inbox's key.
    ///
    /// # Errors
    /// The online errors.
    pub fn unblock(&self, key: String) -> Result<()> {
        Ok(self.0.unblock(&key)?)
    }

    /// Reports a note.
    ///
    /// # Errors
    /// `InvalidPost`, the online errors.
    pub fn report_note(
        &self,
        message_id: String,
        reason: String,
        note: Option<String>,
    ) -> Result<()> {
        Ok(self.0.report_note(&message_id, &reason, note.as_deref())?)
    }

    /// Uploads a photo the member picked (re-encoded, no metadata); its path.
    ///
    /// # Errors
    /// `InvalidPhoto` (`type`, `size`), the online errors.
    pub fn upload_photo(&self, bytes: Vec<u8>) -> Result<String> {
        Ok(self.0.upload_photo(&bytes)?)
    }

    /// A link to show a photo, good for an hour.
    ///
    /// # Errors
    /// The online errors.
    pub fn photo_url(&self, path: String) -> Result<String> {
        Ok(self.0.photo_url(&path)?)
    }

    /// The Knowledge Centre's topics (members see published ones only).
    ///
    /// # Errors
    /// `InvalidPractice`, the online errors.
    pub fn knowledge_topics(&self) -> Result<Vec<KnowledgeTopic>> {
        Ok(self
            .0
            .knowledge_topics()?
            .into_iter()
            .map(knowledge_topic)
            .collect())
    }

    /// Whether the member is staff (the way to the review desk).
    ///
    /// # Errors
    /// The online errors.
    pub fn knowledge_staff(&self) -> Result<bool> {
        Ok(self.0.knowledge_staff()?)
    }

    /// The review desk (staff only).
    ///
    /// # Errors
    /// The online errors.
    pub fn knowledge_review(&self) -> Result<ReviewDesk> {
        Ok(review_desk(self.0.knowledge_review()?))
    }

    /// Decides one item: approve, publish, send back (with a note), retire.
    ///
    /// # Errors
    /// `InvalidPractice`, the online errors.
    pub fn review_knowledge_item(
        &self,
        kind: String,
        key: String,
        action: String,
        note: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .review_knowledge_item(&kind, &key, &action, note.as_deref())?)
    }

    /// The library's reads in `lang`.
    ///
    /// # Errors
    /// `InvalidPractice`, the online errors.
    pub fn library_reads(&self, lang: String) -> Result<Vec<LibraryRead>> {
        Ok(self
            .0
            .library_reads(&lang)?
            .into_iter()
            .map(|x| LibraryRead {
                minutes: dutiva_core::library::read_minutes(&x.body),
                slug: x.slug,
                title: x.title,
                body: x.body,
                source_label: x.source_label,
                source_url: x.source_url,
                theme: x.theme,
                exercise_slug: x.exercise_slug,
            })
            .collect())
    }

    // ── the field guide (Wellness) ───────────────────────────────────

    /// The member's field guide.
    ///
    /// # Errors
    /// A store failure.
    pub fn guide(&self) -> Result<Guide> {
        Ok(guide_view(self.0.guide()?))
    }

    /// Adds a line in the member's words; returns its id. `kind` defaults
    /// to the section's first, `mode` (s4 only) to steady.
    ///
    /// # Errors
    /// `InvalidGuide`.
    pub fn add_guide_line(
        &self,
        section: String,
        kind: Option<String>,
        body: String,
        mode: Option<String>,
    ) -> Result<String> {
        Ok(self
            .0
            .add_guide_line(&section, kind.as_deref(), &body, mode.as_deref())?)
    }

    /// Changes a line's words and kind; new words re-affirm it.
    ///
    /// # Errors
    /// `InvalidGuide`.
    pub fn edit_guide_line(&self, id: String, body: String, kind: String) -> Result<()> {
        Ok(self.0.edit_guide_line(&id, &body, &kind)?)
    }

    /// "Still true?" — yes.
    ///
    /// # Errors
    /// `InvalidGuide` for a line that is gone.
    pub fn affirm_guide_line(&self, id: String) -> Result<()> {
        Ok(self.0.affirm_guide_line(&id)?)
    }

    /// Points a line at one thing, or at nothing when both are `None`.
    ///
    /// # Errors
    /// `InvalidGuide` for half a link, an unknown kind or a line that is gone.
    pub fn set_guide_line_link(
        &self,
        id: String,
        link_type: Option<String>,
        link_ref: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .set_guide_line_link(&id, link_type.as_deref(), link_ref.as_deref())?)
    }

    /// Pairs a move in s5 with the sign it answers, or unpairs it.
    ///
    /// # Errors
    /// `InvalidGuide` unless a live move and a live sign in s5.
    pub fn pair_guide_line(&self, id: String, sign_id: Option<String>) -> Result<()> {
        Ok(self.0.pair_guide_line(&id, sign_id.as_deref())?)
    }

    /// The glance for the seven days ending `today`.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day.
    pub fn glance(&self, today: String) -> Result<Glance> {
        let g = self.0.glance(&today)?;
        Ok(Glance {
            week: g.week,
            checkins: g.checkins,
            mood_avg_tenths: g.mood_avg_tenths,
            energy_avg_tenths: g.energy_avg_tenths,
            habit_keeps: g
                .habit_keeps
                .into_iter()
                .map(|(name, days)| HabitKeep { name, days })
                .collect(),
            keeps: g.keeps,
            empty: g.empty,
            low_days: g.low_days,
            low_kept: g.low_kept,
        })
    }

    /// "Your days": earlier days with a check-in, a habit kept or a journal
    /// entry, and today for its entries; newest first. `offset_minutes` is
    /// the member's offset east of UTC.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or offset.
    pub fn your_days(
        &self,
        today: String,
        count: u32,
        offset_minutes: i32,
    ) -> Result<Vec<DayCard>> {
        Ok(self.0.your_days(&today, count, offset_minutes)?)
    }

    /// The journal, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn journal_entries(&self) -> Result<Vec<JournalEntry>> {
        Ok(self.0.journal_entries()?)
    }

    /// Writes a private journal entry; its id.
    ///
    /// # Errors
    /// `InvalidCheckin` for an empty or long entry.
    pub fn add_journal_entry(&self, body: String) -> Result<String> {
        Ok(self.0.add_journal_entry(&body)?)
    }

    /// Replaces an entry's words.
    ///
    /// # Errors
    /// `InvalidCheckin` for empty or long words, or an entry that is gone.
    pub fn edit_journal_entry(&self, id: String, body: String) -> Result<()> {
        Ok(self.0.edit_journal_entry(&id, &body)?)
    }

    /// Lets Mira read an entry, or takes that back.
    ///
    /// # Errors
    /// `InvalidCheckin` for an entry that is gone.
    pub fn share_journal_entry(&self, id: String, shared: bool) -> Result<()> {
        Ok(self.0.share_journal_entry(&id, shared)?)
    }

    /// Deletes an entry.
    ///
    /// # Errors
    /// `InvalidCheckin` for an entry that is gone.
    pub fn delete_journal_entry(&self, id: String) -> Result<()> {
        Ok(self.0.delete_journal_entry(&id)?)
    }

    /// This week's Sunday letter; on a Sunday with `write`, Mira writes it.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or an unknown language.
    pub fn sunday_letter(
        &self,
        today: String,
        lang: String,
        write: bool,
    ) -> Result<Option<Letter>> {
        Ok(self.0.sunday_letter(&today, &lang, write)?)
    }

    /// Your record, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn record_items(&self) -> Result<Vec<RecordItem>> {
        Ok(self.0.record_items()?)
    }

    /// Adds an item to Your record; its id.
    ///
    /// # Errors
    /// `InvalidCheckin` for an unknown kind, an empty or long name, a long
    /// note or a malformed date.
    pub fn add_record_item(
        &self,
        kind: String,
        title: String,
        note: Option<String>,
        occurred_on: Option<String>,
    ) -> Result<String> {
        Ok(self
            .0
            .add_record_item(&kind, &title, note.as_deref(), occurred_on.as_deref())?)
    }

    /// Lets Mira read a record item, or takes that back.
    ///
    /// # Errors
    /// `InvalidCheckin` for an item that is gone.
    pub fn share_record_item(&self, id: String, shared: bool) -> Result<()> {
        Ok(self.0.share_record_item(&id, shared)?)
    }

    /// Removes a record item.
    ///
    /// # Errors
    /// `InvalidCheckin` for an item that is gone.
    pub fn remove_record_item(&self, id: String) -> Result<()> {
        Ok(self.0.remove_record_item(&id)?)
    }

    /// The name on the member's account, if they gave one.
    ///
    /// # Errors
    /// The online errors.
    pub fn member_name(&self) -> Result<Option<String>> {
        Ok(self.0.member_name()?)
    }

    /// What the product's speech service can do.
    ///
    /// # Errors
    /// The online errors.
    pub fn voice_caps(&self) -> Result<VoiceCaps> {
        let c = self.0.voice_caps()?;
        Ok(VoiceCaps {
            stt: c.stt,
            tts: c.tts,
        })
    }

    /// One phrase (16-bit mono PCM at `sample_rate`) to text, through the
    /// product's own service; nothing is kept.
    ///
    /// # Errors
    /// `InvalidMessage` for bad audio or language; the online errors.
    pub fn transcribe(&self, pcm: Vec<u8>, sample_rate: u32, lang: String) -> Result<String> {
        Ok(self.0.transcribe(&pcm, sample_rate, &lang)?)
    }

    /// A text said aloud by the product's own service: the audio.
    ///
    /// # Errors
    /// `InvalidMessage` for nothing to say; the online errors.
    pub fn synthesize(&self, text: String, lang: String) -> Result<Vec<u8>> {
        Ok(self.0.synthesize(&text, &lang)?)
    }

    /// How many pages, record items and check-ins Mira may read, on this
    /// device (S7: the count includes check-ins, and a part whose
    /// journey switch is off counts nothing).
    ///
    /// # Errors
    /// A store failure.
    pub fn shared_with_mira_count(&self) -> Result<u32> {
        Ok(self.0.shared_with_mira_count()?)
    }

    /// Stops Mira reading every page, record item and check-in; how many
    /// there were.
    ///
    /// # Errors
    /// `InvalidCheckin` for another product; a store failure.
    pub fn stop_sharing_everything(&self) -> Result<u32> {
        Ok(self.0.stop_sharing_everything()?)
    }

    /// Which parts of the journey Mira may read (S7).
    ///
    /// # Errors
    /// `InvalidCheckin` for another product; a store failure.
    pub fn journey_privacy(&self) -> Result<JourneyPrivacy> {
        let p = self.0.journey_privacy()?;
        Ok(JourneyPrivacy {
            mood_chart: p.mood_chart,
            milestones: p.milestones,
            journal: p.journal,
            patterns: p.patterns,
        })
    }

    /// Opens or closes one part of the journey to Mira (S7).
    ///
    /// # Errors
    /// `InvalidCheckin` for an unknown part, or another product; a store
    /// failure.
    pub fn set_journey_privacy(&self, part: String, allowed: bool) -> Result<()> {
        Ok(self.0.set_journey_privacy(&part, allowed)?)
    }

    /// Whether Mira may use services outside Canada (online).
    ///
    /// # Errors
    /// The online errors.
    pub fn cloud_ai_consent(&self) -> Result<bool> {
        Ok(self.0.cloud_ai_consent()?)
    }

    /// Gives or takes back consent to services outside Canada.
    ///
    /// # Errors
    /// The online errors.
    pub fn set_cloud_ai_consent(&self, allow: bool) -> Result<()> {
        Ok(self.0.set_cloud_ai_consent(allow)?)
    }

    /// A copy of everything the member owns, as JSON.
    ///
    /// # Errors
    /// The online errors.
    pub fn export_data(&self) -> Result<String> {
        Ok(self.0.export_data()?)
    }

    /// Erases the account on the server, then forgets this device's copy.
    ///
    /// # Errors
    /// The online errors; then nothing here is forgotten.
    pub fn delete_account(&self) -> Result<()> {
        Ok(self.0.delete_account()?)
    }

    /// Makes reviewed knowledge findable by Mira; how many are left.
    ///
    /// # Errors
    /// The online errors (`forbidden` for anyone who is not staff).
    pub fn index_reviewed_knowledge(&self) -> Result<u32> {
        Ok(self.0.index_reviewed_knowledge()?)
    }

    /// The member's reminder settings, or the web's defaults.
    ///
    /// # Errors
    /// The online errors.
    pub fn reminder_prefs(&self) -> Result<ReminderPrefs> {
        let p = self.0.reminder_prefs()?;
        Ok(ReminderPrefs {
            checkin: p.checkin,
            habits: p.habits,
            time_local: p.time_local,
            days: p.days,
            quiet_until: p.quiet_until,
        })
    }

    /// Saves the member's reminder settings.
    ///
    /// # Errors
    /// `Rejected` (`invalid_reminder`) for a malformed time, days or date;
    /// the online errors.
    pub fn save_reminder_prefs(&self, prefs: ReminderPrefs) -> Result<()> {
        Ok(self
            .0
            .save_reminder_prefs(&dutiva_core::reminders::ReminderPrefs {
                checkin: prefs.checkin,
                habits: prefs.habits,
                time_local: prefs.time_local,
                days: prefs.days,
                quiet_until: prefs.quiet_until,
            })?)
    }

    /// Keeps where to reach this browser or device for reminders: its push
    /// endpoint and keys.
    ///
    /// # Errors
    /// `Rejected` (`invalid_reminder`) for an address or keys the browser
    /// didn't give; the online errors.
    pub fn save_push_endpoint(&self, endpoint: String, p256dh: String, auth: String) -> Result<()> {
        Ok(self.0.save_push_endpoint(&endpoint, &p256dh, &auth)?)
    }

    /// Forgets a push endpoint on the server.
    ///
    /// # Errors
    /// The online errors.
    pub fn drop_push_endpoint(&self, endpoint: String) -> Result<()> {
        Ok(self.0.drop_push_endpoint(&endpoint)?)
    }

    /// Keeps a native device's push address (`apns` or `fcm`), saved
    /// again whenever the OS rotates the token.
    ///
    /// # Errors
    /// `Rejected` (`invalid_reminder`) for an unknown platform or a
    /// token outside the server's bound; the online errors.
    pub fn save_device_token(&self, platform: String, token: String) -> Result<()> {
        Ok(self.0.save_device_token(&platform, &token)?)
    }

    /// Forgets a native device's push address.
    ///
    /// # Errors
    /// The online errors.
    pub fn drop_device_token(&self, token: String) -> Result<()> {
        Ok(self.0.drop_device_token(&token)?)
    }

    /// The member's habits, each ticked or not on `day`.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day.
    pub fn habits(&self, day: String) -> Result<Vec<Habit>> {
        Ok(self.0.habits(&day)?)
    }

    /// Adds a habit; its id.
    ///
    /// # Errors
    /// `InvalidCheckin` for an empty or long name.
    pub fn add_habit(&self, name: String) -> Result<String> {
        Ok(self.0.add_habit(&name)?)
    }

    /// Ticks a habit on `day`, or unticks it.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or a habit that is gone.
    pub fn set_habit_done(&self, id: String, day: String, done: bool) -> Result<()> {
        Ok(self.0.set_habit_done(&id, &day, done)?)
    }

    /// Sets a habit's low-battery version; empty clears it.
    ///
    /// # Errors
    /// `InvalidCheckin` for a long version or a habit that is gone.
    pub fn set_habit_small_version(&self, id: String, text: String) -> Result<()> {
        Ok(self.0.set_habit_small_version(&id, &text)?)
    }

    /// Removes a habit (archived).
    ///
    /// # Errors
    /// `InvalidCheckin` for a habit that is gone.
    pub fn remove_habit(&self, id: String) -> Result<()> {
        Ok(self.0.remove_habit(&id)?)
    }

    /// Puts a line in the provider notes, or takes it out (s9, s5, s8).
    ///
    /// # Errors
    /// `InvalidGuide` for a line elsewhere, or gone.
    pub fn set_guide_line_provider(&self, id: String, include: bool) -> Result<()> {
        Ok(self.0.set_guide_line_provider(&id, include)?)
    }

    /// Keeps a version of the guide as it is now.
    ///
    /// # Errors
    /// The online errors.
    pub fn save_guide_version(&self) -> Result<()> {
        Ok(self.0.save_guide_version()?)
    }

    /// The guide's earlier versions, newest first.
    ///
    /// # Errors
    /// The online errors.
    pub fn guide_versions(&self) -> Result<Vec<GuideVersion>> {
        Ok(self.0.guide_versions()?)
    }

    /// Brings an earlier version back; the result is kept as a new one.
    ///
    /// # Errors
    /// `InvalidGuide`, the online errors.
    pub fn restore_guide_version(&self, version_id: String) -> Result<()> {
        Ok(self.0.restore_guide_version(&version_id)?)
    }

    /// What the provider notes hold for the `days` days ending `today`.
    ///
    /// # Errors
    /// `InvalidGuide` for a malformed day or window.
    pub fn provider_note(&self, today: String, days: u32) -> Result<ProviderNote> {
        let n = self.0.provider_note(&today, days)?;
        Ok(ProviderNote {
            days: n.days,
            checkins: n.checkins,
            mood_avg_tenths: n.mood_avg_tenths,
            energy_avg_tenths: n.energy_avg_tenths,
            guide_lines: n.guide_lines,
            notes: n
                .notes
                .into_iter()
                .map(|(day, note)| NoteLine { day, note })
                .collect(),
            habits: n
                .habits
                .into_iter()
                .map(|(name, days)| HabitKeep { name, days })
                .collect(),
            record: n.record,
        })
    }

    /// Removes a line (archived).
    ///
    /// # Errors
    /// `InvalidGuide` for a line that is gone.
    pub fn remove_guide_line(&self, id: String) -> Result<()> {
        Ok(self.0.remove_guide_line(&id)?)
    }

    /// Lets Mira read a section, or stops her (never `s6`).
    ///
    /// # Errors
    /// `InvalidGuide`.
    pub fn set_guide_section_shared(&self, section: String, shared: bool) -> Result<()> {
        Ok(self.0.set_guide_section_shared(&section, shared)?)
    }

    /// The day's mode, as the member picks it (`None` clears it).
    ///
    /// # Errors
    /// `InvalidCheckin`.
    pub fn set_day_mode(&self, day: String, mode: Option<String>) -> Result<Checkin> {
        Ok(checkin(self.0.set_day_mode(&day, mode.as_deref())?))
    }

    /// Adds a line Mira proposed, in the member's final words; returns its id.
    ///
    /// # Errors
    /// `InvalidMessage`, `InvalidGuide`, the online errors.
    pub fn keep_mira_guide_line(
        &self,
        message_id: String,
        index: u32,
        body: String,
    ) -> Result<String> {
        Ok(self.0.keep_mira_guide_line(&message_id, index, &body)?)
    }

    // ── Mira (Wellness) ──────────────────────────────────────────────

    /// Mira's greeting for the member arriving, or `None`.
    ///
    /// # Errors
    /// `InvalidMessage`, the online errors.
    pub fn mira_greeting(&self, lang: String) -> Result<Option<String>> {
        Ok(self.0.mira_greeting(&lang)?)
    }

    /// Mira's reflection on the check-in just saved, or `None`.
    ///
    /// # Errors
    /// `InvalidMessage`, the online errors.
    pub fn mira_checkin_reflection(
        &self,
        mood: Option<u8>,
        energy: Option<u8>,
        sensory_load: Option<u8>,
        note: String,
        lang: String,
    ) -> Result<Option<String>> {
        Ok(self
            .0
            .mira_checkin_reflection(mood, energy, sensory_load, &note, &lang)?)
    }

    /// The member's conversation with Mira (the newest, or a new one).
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`; `InvalidMessage` without Mira.
    pub fn mira_thread(&self) -> Result<String> {
        Ok(self.0.mira_thread()?)
    }

    /// A page of the conversation, oldest first.
    ///
    /// # Errors
    /// As `mira_thread`.
    pub fn mira_messages(&self, thread_id: String, before: Option<String>) -> Result<MiraPage> {
        Ok(self.0.mira_messages(&thread_id, before.as_deref())?)
    }

    /// Watches `topic` (`space`/`note_thread` with an id, `member`
    /// without) on a thread of its own, reporting to `listener`.
    ///
    /// # Errors
    /// `InvalidPost`, `SignedOut`, `Offline`.
    pub fn live_watch(
        &self,
        topic: String,
        id: Option<String>,
        listener: Arc<dyn LiveListener>,
    ) -> Result<()> {
        let watch = self.0.live_watch(&topic, id.as_deref())?;
        std::thread::spawn(move || {
            watch.run(&mut |e| {
                listener.on_event(match e {
                    dutiva_core::live::LiveEvent::Live => LiveEvent::Live,
                    dutiva_core::live::LiveEvent::Changed => LiveEvent::Changed,
                    dutiva_core::live::LiveEvent::Ended => LiveEvent::Ended,
                })
            });
        });
        Ok(())
    }

    /// The member's conversations, most recently active first.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn mira_threads(&self) -> Result<Vec<MiraThreadSummary>> {
        Ok(self.0.mira_threads()?)
    }

    /// A new conversation (the newest is reused while empty); its id.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn mira_new_thread(&self) -> Result<String> {
        Ok(self.0.mira_new_thread()?)
    }

    /// Deletes a conversation and its messages.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn delete_mira_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.delete_mira_thread(&thread_id)?)
    }

    /// Takes back the member's message and what followed; its words.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn mira_take_back(&self, thread_id: String, message_id: String) -> Result<String> {
        Ok(self.0.mira_take_back(&thread_id, &message_id)?)
    }

    /// `helpful` or `unhelpful` on one of Mira's replies.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn mira_feedback(&self, message_id: String, signal: String) -> Result<()> {
        Ok(self.0.mira_feedback(&message_id, &signal)?)
    }

    /// The member's answers on these replies.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn mira_feedback_for(&self, message_ids: Vec<String>) -> Result<Vec<MiraFeedback>> {
        Ok(self
            .0
            .mira_feedback_for(&message_ids)?
            .into_iter()
            .map(|(message_id, signal)| MiraFeedback { message_id, signal })
            .collect())
    }

    /// Sends the member's message and streams Mira's answer to `listener`.
    /// True when the reply is complete, false when the listener stopped it.
    ///
    /// # Errors
    /// `InvalidMessage`, `Rejected` (`rate_limited`), `Server`, `Offline`,
    /// `SignedOut`.
    pub fn mira_send(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        listener: Arc<dyn MiraListener>,
    ) -> Result<bool> {
        Ok(self.0.mira_send(&thread_id, &message, &lang, &mut |e| {
            listener.on_event(mira_event(e))
        })?)
    }

    /// As `mira_send`, with one to three photos; the words may be empty.
    ///
    /// # Errors
    /// `InvalidPhoto` (`type`, `size`, `count`), otherwise as `mira_send`.
    pub fn mira_send_with_photos(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        listener: Arc<dyn MiraListener>,
    ) -> Result<bool> {
        Ok(self
            .0
            .mira_send_with_photos(&thread_id, &message, &lang, &photos, &mut |e| {
                listener.on_event(mira_event(e))
            })?)
    }

    /// Gives a conversation the member's own title; empty resets it.
    ///
    /// # Errors
    /// `InvalidMessage` for a long title, as `mira_thread`.
    pub fn rename_mira_thread(&self, thread_id: String, title: String) -> Result<()> {
        Ok(self.0.rename_mira_thread(&thread_id, &title)?)
    }

    // ── the member's own voice (ADR-0014) ─────────────────────────────

    /// The member's own speech provider, if one is kept.
    ///
    /// # Errors
    /// `InvalidMessage` for another product.
    pub fn own_voice(&self) -> Result<Option<OwnVoice>> {
        Ok(self.0.own_voice()?)
    }

    /// Keeps the member's own provider: `https` anywhere or `http` at a private
    /// address, the models and the voice's name, and their key (`None` keeps
    /// the kept one, empty forgets it). A new address turns both switches off.
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`); `InvalidMessage` for no
    /// model or a name over 200 characters.
    pub fn set_own_voice(
        &self,
        url: String,
        key: Option<String>,
        tts_model: String,
        voice: String,
        stt_model: String,
    ) -> Result<()> {
        Ok(self
            .0
            .set_own_voice(&url, key, &tts_model, &voice, &stt_model)?)
    }

    /// Her voice (`speak`) and her ears (`listen`) on the member's provider.
    ///
    /// # Errors
    /// `Rejected` (`no_own_voice`, `no_model`).
    pub fn set_own_voice_use(&self, speak: bool, listen: bool) -> Result<()> {
        Ok(self.0.set_own_voice_use(speak, listen)?)
    }

    /// Forgets the member's provider, its key and both switches.
    ///
    /// # Errors
    /// `InvalidMessage` for another product.
    pub fn clear_own_voice(&self) -> Result<()> {
        Ok(self.0.clear_own_voice()?)
    }

    /// The voice the service speaks a call in: `own@1` while the member's
    /// provider speaks, else empty.
    ///
    /// # Errors
    /// `InvalidMessage` for another product.
    pub fn voice_server_voice(&self, lang: String) -> Result<String> {
        Ok(self.0.voice_server_voice(&lang)?)
    }

    /// What Mira says in the member's voice: one part per sentence, in order.
    ///
    /// # Errors
    /// `Rejected` (`no_own_voice`, `own_voice_key`, `own_voice_limit`);
    /// `Offline`; `Server`; `InvalidMessage` for nothing to say.
    pub fn own_speech(&self, text: String, lang: String) -> Result<Vec<OwnSpeechPart>> {
        Ok(self
            .0
            .own_speech(&text, &lang)?
            .into_iter()
            .map(|(track, wav)| OwnSpeechPart { track, wav })
            .collect())
    }

    // ── where the words are kept (ADR-0012) ──────────────────────────

    /// Where the member's own records are kept: `synced` or `device`.
    pub fn storage_mode(&self) -> Result<String> {
        Ok(self.0.storage_mode()?)
    }

    /// Sets where the member's own records are kept. `Rejected`
    /// (`unknown_storage`).
    pub fn set_storage_mode(&self, mode: String) -> Result<()> {
        Ok(self.0.set_storage_mode(&mode)?)
    }

    /// Whether the product's server lets this member use its cloud AI
    /// (invite-only for now, ADR-0011): the server decides.
    pub fn cloud_ai_access(&self) -> Result<bool> {
        Ok(self.0.cloud_ai_access()?)
    }

    /// Whether Dutiva's cloud AI answers on this build at all (off for now):
    /// "where it thinks" shows Dutiva's choice off while it does not.
    pub fn cloud_ai_on(&self) -> Result<bool> {
        Ok(self.0.cloud_ai_on())
    }

    /// Holds a crisis turn in the vault before its send is tried
    /// (ADR-0005, decision 3), so the words survive a restart. One per
    /// thread; a new one replaces the old.
    ///
    /// # Errors
    /// `InvalidMessage` when the signal is not a crisis, or as
    /// `mira_send`'s message rules; `InvalidPhoto` past three photos.
    pub fn mira_hold_unsent(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        signal: CrisisSignal,
    ) -> Result<()> {
        Ok(self.0.mira_hold_unsent(
            &thread_id,
            &message,
            &lang,
            &photos,
            dutiva_core::CrisisSignal {
                self_harm: signal.self_harm,
                others: signal.others,
            },
        )?)
    }

    /// The unsent crisis turn the device holds: the thread's, or the
    /// newest held one when none is named. Local — reads before any
    /// network call, so the words and the route come back offline.
    ///
    /// # Errors
    /// `InvalidMessage` for a malformed id or a product without Mira.
    pub fn mira_unsent(&self, thread_id: Option<String>) -> Result<Option<MiraUnsent>> {
        Ok(self.0.mira_unsent(thread_id.as_deref())?)
    }

    /// Forgets the held turn: the send landed, or the member removed it.
    ///
    /// # Errors
    /// `InvalidMessage` for a malformed id or a product without Mira.
    pub fn mira_clear_unsent(&self, thread_id: String) -> Result<()> {
        Ok(self.0.mira_clear_unsent(&thread_id)?)
    }

    /// Sends the held turn when it still needs sending — on the
    /// network's return, a foreground or a backoff, and on the member's
    /// "Send now" (`force`). No double send: a newest page already
    /// holding the words clears the hold instead. Streams like
    /// `mira_send`.
    ///
    /// # Errors
    /// As `mira_send`; the hold stays on any of them.
    pub fn mira_retry_unsent(
        &self,
        thread_id: String,
        force: bool,
        listener: Arc<dyn MiraListener>,
    ) -> Result<MiraRetry> {
        Ok(
            match self
                .0
                .mira_retry_unsent(&thread_id, force, &mut |e| listener.on_event(mira_event(e)))?
            {
                dutiva_core::mira::MiraRetry::Sent => MiraRetry::Sent,
                dutiva_core::mira::MiraRetry::Stopped => MiraRetry::Stopped,
                dutiva_core::mira::MiraRetry::AlreadySent => MiraRetry::AlreadySent,
                dutiva_core::mira::MiraRetry::Stale => MiraRetry::Stale,
                dutiva_core::mira::MiraRetry::NotHeld => MiraRetry::NotHeld,
            },
        )
    }

    /// Keeps a memory Mira proposed; returns the memory's id.
    ///
    /// # Errors
    /// `InvalidMessage` when it is not a pending memory proposal.
    pub fn keep_mira_proposal(
        &self,
        message_id: String,
        index: u32,
        device_only: bool,
    ) -> Result<String> {
        Ok(self.0.keep_mira_proposal(&message_id, index, device_only)?)
    }

    /// Declines a proposal.
    ///
    /// # Errors
    /// `InvalidMessage` when it is not pending.
    pub fn decline_mira_proposal(&self, message_id: String, index: u32) -> Result<()> {
        Ok(self.0.decline_mira_proposal(&message_id, index)?)
    }

    /// Sends queued entries in order, then refreshes the device's copy.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn sync(&self) -> Result<SyncResult> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
}

/// The kinds of line a field-guide section takes, the default first.
#[uniffi::export]
#[must_use]
pub fn guide_section_kinds(section: String) -> Vec<String> {
    dutiva_core::guide::section_kinds(&section)
        .iter()
        .map(|k| (*k).to_owned())
        .collect()
}

/// The core's version, for an "about" line.
#[uniffi::export]
#[must_use]
pub fn core_version() -> String {
    dutiva_core::version().to_owned()
}

/// The gentle checks for a guide line of `kind` being written.
#[uniffi::export]
#[must_use]
pub fn guide_gentle_checks(body: String, kind: String) -> GentleChecks {
    dutiva_core::guide::gentle_checks(&body, &kind)
}

// ── Mira's voice ────────────────────────────────────────────────────────

/// What the product's speech service can do.
#[derive(Debug, Clone, uniffi::Record)]
pub struct VoiceCaps {
    pub stt: bool,
    pub tts: bool,
}

/// What the app must do next in a voice call. `action` is one of
/// `open_mic`, `stop_mic`, `cancel_mic` (with `id`, the ear session),
/// `arm_silence` (`id` the timer, `ms`), `send` (`id` the turn, `text`),
/// `arm_reply_deadline` (`id`, `ms`), `stop_reply` (`id`), `speak` (`id`,
/// `text`, and `safety`: a sentence of a safety reply, to ask
/// `voice_line_source` about as one), `stop_speaking`, `keep_awake` (`on`).
#[derive(Debug, Clone, uniffi::Record)]
pub struct CallAction {
    pub action: String,
    pub id: u32,
    pub text: String,
    pub ms: u32,
    pub on: bool,
    pub safety: bool,
}

/// What the call strip shows.
#[derive(Debug, Clone, uniffi::Record)]
pub struct CallView {
    /// `greeting`, `listening`, `thinking`, `speaking`, `quiet` or `ended`.
    pub state: String,
    /// `denied`, `no-speech`, `unavailable`, `no-reply` or `no-voice`.
    pub note: Option<String>,
    pub heard: String,
    pub busy: Vec<String>,
    pub muted: bool,
    pub quiet: bool,
}

fn ear_failure(failure: &str) -> dutiva_core::call::EarFailure {
    use dutiva_core::call::EarFailure;
    match failure {
        "denied" => EarFailure::Denied,
        "no-speech" => EarFailure::NoSpeech,
        _ => EarFailure::Unavailable,
    }
}

fn call_action(e: dutiva_core::call::CallEffect) -> CallAction {
    use dutiva_core::call::CallEffect as F;
    let (action, id, text, ms, on) = match e {
        F::OpenMic { session } => ("open_mic", session, String::new(), 0, false),
        F::StopMic { session } => ("stop_mic", session, String::new(), 0, false),
        F::CancelMic { session } => ("cancel_mic", session, String::new(), 0, false),
        F::ArmSilence { token, ms } => ("arm_silence", token, String::new(), ms, false),
        F::Send { turn, text } => ("send", turn, text, 0, false),
        F::ArmReplyDeadline { turn, ms } => ("arm_reply_deadline", turn, String::new(), ms, false),
        F::StopReply { turn } => ("stop_reply", turn, String::new(), 0, false),
        F::Speak { turn, text, safety } => {
            return CallAction {
                action: "speak".to_owned(),
                id: turn,
                text,
                ms: 0,
                on: false,
                safety,
            };
        }
        F::StopSpeaking => ("stop_speaking", 0, String::new(), 0, false),
        F::KeepAwake(on) => ("keep_awake", 0, String::new(), 0, on),
    };
    CallAction {
        action: action.to_owned(),
        id,
        text,
        ms,
        on,
        safety: false,
    }
}

/// A voice call with Mira: the core's state machine, no audio in it. The
/// app reports each thing that happened and does the actions it gets back.
#[derive(uniffi::Object)]
pub struct VoiceCall(std::sync::Mutex<dutiva_core::call::Call>);

impl VoiceCall {
    fn run(&self, event: dutiva_core::call::CallEvent) -> Vec<CallAction> {
        self.0
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .handle(event)
            .into_iter()
            .map(call_action)
            .collect()
    }
}

#[uniffi::export]
impl VoiceCall {
    /// A call not yet started.
    #[uniffi::constructor]
    #[must_use]
    pub fn new() -> Arc<Self> {
        Arc::new(Self(std::sync::Mutex::new(dutiva_core::call::Call::new())))
    }

    /// The member started the call.
    pub fn start(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Start)
    }
    /// The member started the call, and she greets them first with `text`;
    /// the mic opens once her greeting is said.
    pub fn greet(&self, text: String) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Greet { text })
    }
    /// The ear heard words: a phrase forming, or a finished one.
    pub fn heard(&self, session: u32, text: String, is_final: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Heard {
            session,
            text,
            is_final,
        })
    }
    /// The ear session ended.
    pub fn ear_ended(&self, session: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::EarEnded { session })
    }
    /// The ear session failed: `denied`, `no-speech` or `unavailable`.
    pub fn ear_failed(&self, session: u32, failure: String) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::EarFailed {
            session,
            failure: ear_failure(&failure),
        })
    }
    /// A silence timer ran out.
    pub fn silence(&self, token: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Silence { token })
    }
    /// Her turn is using tools.
    pub fn reply_busy(&self, turn: u32, tools: Vec<String>) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyBusy { turn, tools })
    }
    /// More of her reply arrived; `safety` as the event's (`MiraEvent`):
    /// the server marked it part of a safety reply.
    pub fn reply_delta(&self, turn: u32, text: String, safety: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyDelta { turn, text, safety })
    }
    /// Her reply is complete, or failed.
    pub fn reply_done(&self, turn: u32, ok: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyDone { turn, ok })
    }
    /// The reply deadline ran out.
    pub fn reply_deadline(&self, turn: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyDeadline { turn })
    }
    /// Her voice reached the speaker.
    pub fn speech_started(&self, turn: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::SpeechStarted { turn })
    }
    /// One sentence finished, or was cut short.
    pub fn speech_ended(&self, turn: u32, finished: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::SpeechEnded { turn, finished })
    }
    /// The member tapped the call.
    pub fn tap(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Tap)
    }
    /// The member muted or unmuted.
    pub fn toggle_mute(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ToggleMute)
    }
    /// The member switched open mic and tap-to-talk.
    pub fn toggle_quiet(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ToggleQuiet)
    }
    /// The member ended the call.
    pub fn end(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::End)
    }

    /// What the call strip shows.
    pub fn view(&self) -> CallView {
        let v = self
            .0
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .view();
        CallView {
            state: v.state.as_str().to_owned(),
            note: v.note.map(|n| n.as_str().to_owned()),
            heard: v.heard,
            busy: v.busy,
            muted: v.muted,
            quiet: v.quiet,
        }
    }
}

/// Where to listen (ADR-0003): `device`, `server`, `platform` (only with
/// consent), or none.
#[uniffi::export]
#[must_use]
#[allow(clippy::fn_params_excessive_bools)] // four independent facts
pub fn voice_listen_route(
    on_device: bool,
    server: bool,
    platform: bool,
    consent: bool,
) -> Option<String> {
    dutiva_core::voice::listen_route(on_device, server, platform, consent).map(str::to_owned)
}

/// Where a line's sound comes from (ADR-0004), by stable names, in the
/// speaking order. `Local` is reserved: the core never chooses it yet.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum SpeakSource {
    /// A line in the app's recorded pack, in the call's voice.
    Recorded,
    /// The call's voice on this device (reserved).
    Local,
    /// The call's voice from `portal-voice`.
    Server,
    /// The platform's own voice that needs no network.
    Platform,
    /// The captions alone.
    Captions,
}

impl From<dutiva_core::voice::SpeakSource> for SpeakSource {
    fn from(s: dutiva_core::voice::SpeakSource) -> Self {
        use dutiva_core::voice::SpeakSource as S;
        match s {
            S::Recorded => Self::Recorded,
            S::Local => Self::Local,
            S::Server => Self::Server,
            S::Platform => Self::Platform,
            S::Captions => Self::Captions,
        }
    }
}

impl From<SpeakSource> for dutiva_core::voice::SpeakSource {
    fn from(s: SpeakSource) -> Self {
        match s {
            SpeakSource::Recorded => Self::Recorded,
            SpeakSource::Local => Self::Local,
            SpeakSource::Server => Self::Server,
            SpeakSource::Platform => Self::Platform,
            SpeakSource::Captions => Self::Captions,
        }
    }
}

/// What the app reports when a call starts, for the call's language
/// (a voice is an id such as `june@1`; empty means none).
#[derive(Debug, Clone, uniffi::Record)]
pub struct SpeakFacts {
    /// The call's language, a BCP-47 tag (`en-CA`).
    pub lang: String,
    /// The voice of the app's recorded pack in the language.
    pub pack_voice: String,
    /// The voice `portal-voice` speaks the language in, when it can now.
    pub server_voice: String,
    /// The device has a platform voice that needs no network.
    pub platform_voice: bool,
    /// The voice a device engine runs (`june-pocket@1`), when its model
    /// and voice are installed; else empty.
    pub local_voice: String,
    /// What the app just measured — the facts, not the verdict: the
    /// core decides ([`voice_local_ok`]). `None` while none ran.
    pub local_facts: Option<LocalFacts>,
}

/// What the app measures for the device check ([`voice_local_ok`]): free
/// memory, the ABI, power saving, the thermal state, and the speed a
/// short warm-up just measured. Facts the app reports; the rule is the
/// core's.
#[derive(Debug, Clone, uniffi::Record)]
pub struct LocalFacts {
    /// Free RAM the OS reports, in MB.
    pub free_mem_mb: u32,
    /// A 64-bit ABI.
    pub abi64: bool,
    /// The OS is power-saving.
    pub power_saver: bool,
    /// The OS's thermal state: 0 nominal, 1 fair, 2 serious, 3 critical.
    pub thermal: u8,
    /// Audio seconds per generation second the warm-up just measured.
    pub warmup_speed: f64,
    /// The CPU has the instructions the engine build pins: dotprod and
    /// FP16 on arm64, the x86-64-v2 baseline on x86_64.
    pub cpu_dotprod_fp16: bool,
}

impl From<LocalFacts> for dutiva_core::voice::LocalFacts {
    fn from(f: LocalFacts) -> Self {
        Self {
            free_mem_mb: f.free_mem_mb,
            abi_64: f.abi64,
            power_saver: f.power_saver,
            thermal: f.thermal,
            warmup_speed: f.warmup_speed,
            cpu_dotprod_fp16: f.cpu_dotprod_fp16,
        }
    }
}

/// The device check, a pure core rule: whether an on-device engine may
/// speak on what the app reports.
#[uniffi::export]
#[must_use]
pub fn voice_local_ok(facts: LocalFacts) -> bool {
    dutiva_core::voice::local_voice_ok(&facts.into())
}

/// A call's speaking plan: its one voice, and the sources for ordinary
/// lines and for safety replies, in order.
#[derive(Debug, Clone, uniffi::Record)]
pub struct SpeakPlan {
    /// The call's voice; empty for the platform voice or captions.
    pub voice: String,
    /// The recorded pack's voice; empty without a pack.
    pub pack_voice: String,
    /// An ordinary line's sources, ending with `Captions`.
    pub sources: Vec<SpeakSource>,
    /// A safety reply's sources, ending with `Captions`.
    pub safety: Vec<SpeakSource>,
}

impl From<dutiva_core::voice::SpeakPlan> for SpeakPlan {
    fn from(p: dutiva_core::voice::SpeakPlan) -> Self {
        Self {
            voice: p.voice,
            pack_voice: p.pack_voice,
            sources: p.sources.into_iter().map(Into::into).collect(),
            safety: p.safety.into_iter().map(Into::into).collect(),
        }
    }
}

impl From<SpeakPlan> for dutiva_core::voice::SpeakPlan {
    fn from(p: SpeakPlan) -> Self {
        Self {
            voice: p.voice,
            pack_voice: p.pack_voice,
            sources: p.sources.into_iter().map(Into::into).collect(),
            safety: p.safety.into_iter().map(Into::into).collect(),
        }
    }
}

/// The call's speaking plan (ADR-0004): one voice per call, the same voice
/// on the device before the server, captions always.
#[uniffi::export]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand records over by value
pub fn voice_speak_plan(facts: SpeakFacts) -> SpeakPlan {
    dutiva_core::voice::speak_plan(&dutiva_core::voice::SpeakFacts {
        lang: facts.lang,
        pack_voice: facts.pack_voice,
        server_voice: facts.server_voice,
        platform_voice: facts.platform_voice,
        local_voice: facts.local_voice,
        local_facts: facts.local_facts.map(|f| f.into()),
    })
    .into()
}

/// Where one line of the call is spoken: `pack_keys` are the recorded
/// pack's line keys; a safety reply is never in a generated voice.
#[uniffi::export]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand values over by value
pub fn voice_line_source(
    plan: SpeakPlan,
    caption: String,
    pack_keys: Vec<String>,
    is_safety: bool,
) -> SpeakSource {
    dutiva_core::voice::line_source(&plan.into(), &caption, &pack_keys, is_safety).into()
}

/// Whether two sources speak the same voice (`june@1` and `june@1`).
#[uniffi::export]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
pub fn voices_match(a: String, b: String) -> bool {
    dutiva_core::speech::voices_match(&a, &b)
}

/// What stops a recorded pack's recipe (JSON, `None` when it has none)
/// from standing for `voice`, in words; empty when it passes.
#[uniffi::export]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
pub fn voice_recipe_problems(recipe: Option<String>, voice: String) -> Vec<String> {
    dutiva_core::speech::recipe_problems(recipe.as_deref(), &voice)
}

/// The voice a recorded pack may report: `voice` when its recipe passes,
/// else empty (a pack with no approved recipe never plays).
#[uniffi::export]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
pub fn voice_pack_voice(voice: String, recipe: Option<String>) -> String {
    dutiva_core::speech::pack_voice(&voice, recipe.as_deref())
}

/// A reply as it is said aloud: the words, never the markdown.
#[uniffi::export]
#[must_use]
pub fn voice_spoken_text(markdown: String) -> String {
    dutiva_core::voice::spoken_text(&markdown)
}

/// Text shared into the app, as the member will see it; `None` when
/// nothing is left (ADR-0002).
#[uniffi::export]
#[must_use]
pub fn carried_text(raw: String) -> Option<String> {
    dutiva_core::memory::carried_text(&raw)
}

/// What a move names that it could link to: an exercise by its title
/// (`exercise_slugs` and `exercise_titles` side by side), else a pause.
#[uniffi::export]
#[must_use]
pub fn guide_suggest_link(
    body: String,
    habit_ids: Vec<String>,
    habit_names: Vec<String>,
    exercise_slugs: Vec<String>,
    exercise_titles: Vec<String>,
) -> Option<LinkCandidate> {
    let habits: Vec<(String, String)> = habit_ids.into_iter().zip(habit_names).collect();
    let ex: Vec<(String, String)> = exercise_slugs.into_iter().zip(exercise_titles).collect();
    dutiva_core::guide::suggest_link(&body, &habits, &ex)
}

// ── Mira's lips ─────────────────────────────────────────────────────────

/// What Mira's figure reads each frame: her mouth (already blended and
/// held to its top speed; 0 when idle) and how far the caption has got.
#[derive(Debug, Clone, Copy, uniffi::Record)]
pub struct LipsyncFrame {
    /// A line is in flight.
    pub active: bool,
    /// It is still being fetched.
    pub loading: bool,
    /// The mouth data is exact (never, for a device or silent line).
    pub exact: bool,
    /// Jaw and lips opening, 0 to 1.
    pub open: f64,
    /// Lips spread (+) or rounded (-), -1 to 1.
    pub wide: f64,
    /// Teeth on the lower lip, 0 to 1.
    pub tuck: f64,
    /// Tongue showing, 0 to 1.
    pub tongue: f64,
    /// Emphasis, 0 to 1.
    pub accent: f64,
    /// Loudness, 0 to 1.
    pub level: f64,
    /// Caption UTF-16 units spoken so far; never goes back.
    pub chars: u32,
    /// How far through the line, 0 to 1.
    pub progress: f64,
    /// The line started since the previous frame.
    pub started: bool,
    /// Sentences inside the line that ended since the previous frame.
    pub sentences: u32,
    /// The line ended since the previous frame.
    pub ended: bool,
    /// It ran its course (with `ended`).
    pub ok: bool,
}

impl From<dutiva_core::lipsync::LipsyncFrame> for LipsyncFrame {
    fn from(f: dutiva_core::lipsync::LipsyncFrame) -> Self {
        Self {
            active: f.active,
            loading: f.loading,
            exact: f.exact,
            open: f.open,
            wide: f.wide,
            tuck: f.tuck,
            tongue: f.tongue,
            accent: f.accent,
            level: f.level,
            chars: f.chars,
            progress: f.progress,
            started: f.started,
            sentences: f.sentences,
            ended: f.ended,
            ok: f.ok,
        }
    }
}

/// One sentence of Mira's, spoken by the device voice or shown silently
/// (captions only). The app gives the voice `spoken_form`, forwards the
/// voice's start, word and end with its own monotonic time in seconds,
/// and calls `frame` once per drawn frame.
#[derive(uniffi::Object)]
pub struct LipsyncLine(std::sync::Mutex<dutiva_core::lipsync::LipsyncLine>);

impl LipsyncLine {
    fn with<T>(&self, f: impl FnOnce(&mut dutiva_core::lipsync::LipsyncLine) -> T) -> T {
        f(&mut self
            .0
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner))
    }
}

#[uniffi::export]
impl LipsyncLine {
    /// A sentence for the device voice in `lang`, whose pace so far is
    /// `pace` (1 for a voice not heard yet).
    #[uniffi::constructor]
    #[must_use]
    pub fn device(caption: String, lang: String, pace: f64) -> Arc<Self> {
        Arc::new(Self(std::sync::Mutex::new(
            dutiva_core::lipsync::LipsyncLine::device(&caption, &lang, pace),
        )))
    }

    /// A sentence shown silently, at reading pace from the first frame.
    #[uniffi::constructor]
    #[must_use]
    pub fn silent(caption: String, lang: String) -> Arc<Self> {
        Arc::new(Self(std::sync::Mutex::new(
            dutiva_core::lipsync::LipsyncLine::silent(&caption, &lang),
        )))
    }

    /// A sentence spoken by an exact source in `lang`: its lips come from
    /// the parts' tracks, on the heard clock (the player's position, s).
    #[uniffi::constructor]
    #[must_use]
    pub fn exact(caption: String, lang: String) -> Arc<Self> {
        Arc::new(Self(std::sync::Mutex::new(
            dutiva_core::lipsync::LipsyncLine::exact(&caption, &lang),
        )))
    }

    /// A speech part of an exact line (`track` as JSON, from `SpeechPart`),
    /// heard from `at` on the heard clock (its scheduled start plus the
    /// part's `skew`); `index` is the part's: the sentence of the line it
    /// says, whose start its caption indices are moved to. Ignored on a
    /// device or silent line.
    ///
    /// # Errors
    /// `InvalidMessage` when `track` is not a speech track.
    pub fn add_part(&self, track: String, at: f64, index: u32) -> Result<()> {
        let track = dutiva_core::lipsync::parse_track(&track)?;
        self.with(|l| l.add_part(&track, at, index));
        Ok(())
    }
    /// No more parts will come to this exact line.
    pub fn set_complete(&self) {
        self.with(dutiva_core::lipsync::LipsyncLine::set_complete);
    }
    /// The frame to draw when the player has been heard to `heard` (s).
    pub fn frame_heard(&self, heard: f64) -> LipsyncFrame {
        self.with(|l| l.frame_heard(heard)).into()
    }

    /// What the voice must be given.
    pub fn spoken_form(&self) -> String {
        self.with(|l| l.spoken_form().to_owned())
    }
    /// The voice started (`wall`: the app's monotonic seconds).
    pub fn on_voice_start(&self, wall: f64) {
        self.with(|l| l.on_voice_start(wall));
    }
    /// The voice reached `spoken_index` (UTF-16 units of the spoken form).
    pub fn on_word(&self, spoken_index: u32, wall: f64) {
        self.with(|l| l.on_word(spoken_index, wall));
    }
    /// The voice ended, finished or not.
    pub fn on_voice_end(&self, wall: f64, finished: bool) {
        self.with(|l| l.on_voice_end(wall, finished));
    }
    /// The frame to draw at `wall`.
    pub fn frame(&self, wall: f64) -> LipsyncFrame {
        self.with(|l| l.frame(wall)).into()
    }
    /// The device voice's pace after the line, for the next one.
    pub fn learned_pace(&self) -> f64 {
        self.with(|l| l.learned_pace())
    }
    /// Cut the line short: the next frame reports its end, not ok.
    pub fn stop(&self) {
        self.with(dutiva_core::lipsync::LipsyncLine::stop);
    }
}

/// One sentence of speech from an exact source (a recorded line, June on
/// the server, later June on the device): its track (version 1, as JSON,
/// for `LipsyncLine.add_part`), its 16-bit little-endian mono PCM and
/// sample rate, and the voice that made it.
#[derive(Debug, Clone, uniffi::Record)]
pub struct SpeechPart {
    /// Its sentence's place in what was sent to be spoken, from 0.
    pub index: u32,
    /// The voice that spoke it.
    pub voice: String,
    /// Its speech track, as JSON.
    pub track: String,
    /// Its audio: 16-bit little-endian mono PCM.
    pub pcm: Vec<u8>,
    /// Samples per second.
    pub sample_rate: u32,
    /// The decoder's padding in front of the speech (s): add the part to
    /// its line at its scheduled start plus this.
    pub skew: f64,
}

impl From<dutiva_core::speech::SpeechPart> for SpeechPart {
    fn from(p: dutiva_core::speech::SpeechPart) -> Self {
        let skew = p.skew();
        Self {
            index: p.index,
            track: dutiva_core::lipsync::track_json(&p.track),
            voice: p.voice,
            pcm: p.pcm,
            sample_rate: p.sample_rate,
            skew,
        }
    }
}

/// The speech parts of one text, read as they come: fed the server's
/// answer (bytes or lines) or parts made on the device (a WAV and its
/// track), and pulled with `next_part`. Every part must be in the stream's
/// voice and in order; the first problem stops it, after the parts before
/// it.
#[derive(uniffi::Object)]
pub struct SpeechStream(std::sync::Mutex<dutiva_core::speech::SpeechStream>);

impl SpeechStream {
    fn with<T>(&self, f: impl FnOnce(&mut dutiva_core::speech::SpeechStream) -> T) -> T {
        f(&mut self
            .0
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner))
    }
}

#[uniffi::export]
impl SpeechStream {
    /// A stream of parts in `voice` (the call's voice, or the pack's for a
    /// recorded line).
    #[uniffi::constructor]
    #[must_use]
    pub fn new(voice: String) -> Arc<Self> {
        Arc::new(Self(std::sync::Mutex::new(
            dutiva_core::speech::SpeechStream::new(&voice),
        )))
    }
    /// The voice every part must be in.
    pub fn voice(&self) -> String {
        self.with(|s| s.voice().to_owned())
    }
    /// Bytes of the server's answer, as they arrive.
    pub fn push_bytes(&self, chunk: Vec<u8>) {
        self.with(|s| s.push_bytes(&chunk));
    }
    /// One whole line of the server's answer.
    pub fn push_line(&self, line: String) {
        self.with(|s| s.push_line(&line));
    }
    /// A part made on the device: its track (JSON) and a WAV file.
    pub fn push_wav(&self, index: u32, voice: String, track: String, wav: Vec<u8>) {
        self.with(|s| s.push_wav_json(index, &voice, &track, &wav));
    }
    /// No more input will come.
    pub fn finish(&self) {
        self.with(dutiva_core::speech::SpeechStream::finish);
    }
    /// The next part when one is ready; none while waiting, and once over.
    /// It measures the part's skew on its audio: call it off the main
    /// thread (as the Flutter bridge's `next_part`, which is not sync).
    ///
    /// # Errors
    /// `InvalidSpeech` (its code says how), or `Server` when the server
    /// stopped with an error.
    pub fn next_part(&self) -> Result<Option<SpeechPart>> {
        Ok(self
            .with(dutiva_core::speech::SpeechStream::next_part)?
            .map(Into::into))
    }
    /// Every part has been taken and no more will come.
    pub fn is_over(&self) -> bool {
        self.with(|s| s.is_over())
    }
}

/// The on-device engine's files, each with the hex SHA-256 its recipe
/// recorded: checked before any load (ADR-0003: product assets in
/// app-private storage, checked by hash before use).
#[derive(Debug, Clone, uniffi::Record)]
pub struct LocalVoiceAssets {
    /// The voice to speak (`june-pocket@1`) — must be one the engine
    /// approves; the recipe's hashes are compiled in, so swapped files
    /// beside a swapped manifest cannot pass.
    pub voice_id: String,
    /// `config.json`.
    pub config: String,
    /// The weights file.
    pub weights: String,
    /// `tokenizer.json`.
    pub tokenizer: String,
    /// The voice state (`.safetensors`).
    pub voice: String,
}

/// June on the device (Pocket TTS, `june-pocket@1`), behind `local-voice`:
/// the checked assets in, [`SpeechPart`]s out, one sentence at a time.
/// Built without `local-voice` the object still exists — every
/// generated binding compiles against it — but `load` always fails
/// `missing_asset`: the feature is what installs the engine.
#[derive(uniffi::Object)]
pub struct LocalVoice {
    #[cfg(feature = "local-voice")]
    engine: std::sync::Mutex<dutiva_speech::PocketEngine>,
    /// Everything `fits` needs, held outside the lock: `speak` holds
    /// the engine for a whole generation, so a `fits` through the same
    /// mutex would stall its caller for a sentence. The gate carries
    /// its own tokenizer and the session's fixed numbers.
    #[cfg(feature = "local-voice")]
    gate: std::sync::Arc<dutiva_speech::FitGate>,
    /// The cancellation epoch, outside the lock: `cancel` moves it, so
    /// a `speak` waiting on the lock while `stop` ran is refused
    /// `cancelled` before the model ever runs.
    #[cfg(feature = "local-voice")]
    generation: dutiva_speech::Generation,
}

#[uniffi::export]
impl LocalVoice {
    /// Load the checked assets and prime the voice.
    ///
    /// # Errors
    /// [`DutivaError::LocalVoice`] — `missing_asset`, `asset_hash` or
    /// `model` when the runtime refuses a checked file.
    #[uniffi::constructor]
    pub fn load(assets: LocalVoiceAssets) -> Result<Arc<Self>> {
        #[cfg(not(feature = "local-voice"))]
        {
            let _ = assets;
            Err(local_disabled())
        }
        #[cfg(feature = "local-voice")]
        {
            let checked = dutiva_speech::VoiceAssets {
                voice_id: assets.voice_id,
                config: assets.config.into(),
                weights: assets.weights.into(),
                tokenizer: assets.tokenizer.into(),
                voice: assets.voice.into(),
            }
            .check()
            .map_err(local_failure)?;
            let engine = dutiva_speech::PocketEngine::load(&checked).map_err(local_failure)?;
            let gate = engine.fit_gate();
            let generation = engine.generation();
            Ok(Arc::new(Self {
                engine: std::sync::Mutex::new(engine),
                gate,
                generation,
            }))
        }
    }

    /// The speed the device check reports: audio seconds per generation
    /// second on a fixed short line (not a member's).
    ///
    /// # Errors
    /// [`DutivaError::LocalVoice`], as [`Self::speak`].
    pub fn warmup(&self) -> Result<f64> {
        #[cfg(not(feature = "local-voice"))]
        {
            Err(local_disabled())
        }
        #[cfg(feature = "local-voice")]
        {
            Ok(self.speak_inner("Hello.", "en", 0, false)?.speed())
        }
    }

    /// Whether the sentence fits the session's primed KV budget — the
    /// engine's own check, before the model runs, through the gate
    /// held beside the lock so it never waits on a running `speak`.
    /// `false` ends the line in captions, like any line June can't
    /// say — never a mid-call `model` failure. Always `false` without
    /// the engine.
    pub fn fits(&self, sentence: String) -> bool {
        #[cfg(feature = "local-voice")]
        {
            self.gate.fits(&sentence)
        }
        #[cfg(not(feature = "local-voice"))]
        {
            let _ = sentence;
            false
        }
    }

    /// One sentence in, one part out, in `june-pocket@1`. `safety` is the
    /// server's mark: a marked line is refused before the model runs.
    ///
    /// # Errors
    /// [`DutivaError::LocalVoice`] — `code` says how
    /// ([`dutiva_speech::SpeechError::code`]).
    pub fn speak(
        &self,
        sentence: String,
        lang: String,
        index: u32,
        safety: bool,
    ) -> Result<SpeechPart> {
        #[cfg(not(feature = "local-voice"))]
        {
            let _ = (sentence, lang, index, safety);
            Err(local_disabled())
        }
        #[cfg(feature = "local-voice")]
        {
            Ok(self
                .speak_inner(&sentence, &lang, index, safety)?
                .part
                .into())
        }
    }

    /// End the running line and every sentence queued behind it: the
    /// epoch moves, so a `speak` still waiting on the lock fails
    /// `cancelled` before the model runs — no sentence of a stopped
    /// turn spends CPU. No-op without the engine.
    pub fn cancel(&self) {
        #[cfg(feature = "local-voice")]
        self.generation.cancel();
    }

    /// Tune the ending for listening tests — the extra frames, the
    /// sound threshold, the fade and the pad — without rebuilding.
    /// Only a build with `voice-tuning` applies it (Wellness debug);
    /// every other build is a no-op. Values are checked: a NaN or a
    /// negative span returns `bad_tune`, never reaches the sample math.
    ///
    /// # Errors
    /// [`DutivaError::LocalVoice`] — `bad_tune` for a value outside
    /// its bounds, or `busy`/`cancelled`/`model` as [`Self::speak`].
    #[allow(unused_variables)]
    pub fn tune(
        &self,
        frames_after_eos: u32,
        sound_level: u8,
        fade_ms: f64,
        pad_ms: f64,
    ) -> Result<()> {
        #[cfg(all(feature = "local-voice", feature = "voice-tuning"))]
        {
            use dutiva_speech::Engine as _;
            self.engine
                .lock()
                .unwrap_or_else(std::sync::PoisonError::into_inner)
                .tune(dutiva_speech::Ending {
                    frames_after_eos,
                    sound_level,
                    fade_ms,
                    pad_ms,
                })
                .map_err(local_failure)
        }
        #[cfg(not(all(feature = "local-voice", feature = "voice-tuning")))]
        {
            let _ = (frames_after_eos, sound_level, fade_ms, pad_ms);
            Ok(())
        }
    }
}

#[cfg(feature = "local-voice")]
impl LocalVoice {
    fn speak_inner(
        &self,
        sentence: &str,
        lang: &str,
        index: u32,
        safety: bool,
    ) -> Result<dutiva_speech::SpeakOutcome> {
        use dutiva_speech::Engine as _;
        // Stamp the issue before the lock: a cancel() landing while
        // this call waits makes the stamp stale and the speak refuses.
        let issued = self.generation.issue();
        self.engine
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .speak(sentence, lang, index, safety, issued)
            .map_err(local_failure)
    }
}

#[cfg(feature = "local-voice")]
fn local_failure(e: dutiva_speech::SpeechError) -> DutivaError {
    DutivaError::LocalVoice {
        code: e.code().to_owned(),
    }
}

/// The stub's one failure: this build carries no local engine, so the
/// asset is always "missing" however real the files look.
#[cfg(not(feature = "local-voice"))]
fn local_disabled() -> DutivaError {
    DutivaError::LocalVoice {
        code: "missing_asset".to_owned(),
    }
}

/// A line's key in a recorded pack: its words, whatever its spacing (how
/// the core matches a caption to a pack line).
#[uniffi::export]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
pub fn lipsync_line_key(text: String) -> String {
    dutiva_core::lipsync::line_key(&text)
}

/// What a voice is given for `caption` in `lang` (written forms such as
/// `9-8-8` said in words); the caption keeps the written form.
#[uniffi::export]
#[must_use]
pub fn lipsync_spoken_form(caption: String, lang: String) -> String {
    dutiva_core::lipsync::spoken(&caption, &lang)
}

/// What a text carries (feature `safety`, ADR-0005): the core's port of
/// the server's crisis rule — self-harm and harm-to-others.
#[derive(Debug, Clone, uniffi::Record)]
pub struct CrisisSignal {
    /// Self-harm / suicide signal (direct or passive).
    pub self_harm: bool,
    /// Harm-to-others signal.
    pub others: bool,
}

/// Where a person's own model usually listens (Ollama, LM Studio, and the
/// common local ports), for "find it for me".
#[uniffi::export]
#[must_use]
pub fn own_model_suggestions() -> Vec<String> {
    dutiva_core::assistant::OWN_MODEL_SUGGESTIONS
        .iter()
        .map(|s| (*s).to_owned())
        .collect()
}

/// A model's address as the core would keep it, or why not
/// (`not_private`, `bad_address`): the app checks as the person types.
#[uniffi::export]
pub fn own_model_address(url: String) -> Result<String> {
    Ok(dutiva_core::assistant::chat_base(&url)?.0)
}

/// Whether an address is a cloud provider's (a public `https` one): what
/// the person types goes to it. False for one the core would refuse.
#[uniffi::export]
#[must_use]
pub fn own_model_is_cloud(url: String) -> bool {
    dutiva_core::assistant::chat_base(&url).is_ok_and(|(_, cloud)| cloud)
}

/// The member's words before they go: a crisis signal never waits on the
/// network and never reaches a model, so the app asks before sending.
#[uniffi::export]
#[must_use]
pub fn crisis_signal(text: String) -> CrisisSignal {
    let s = dutiva_core::crisis_signal(&text);
    CrisisSignal {
        self_harm: s.self_harm,
        others: s.others,
    }
}

/// The thread window for a crisis mark (`CRISIS_MARK_WINDOW`): the
/// core's data, so a client slices the same span.
#[uniffi::export]
#[must_use]
pub fn crisis_window() -> u32 {
    dutiva_core::crisis_window() as u32
}

/// A crisis anywhere in the thread's last messages (the window is the
/// core's data) marks the turn: the fixed route line and card show even
/// when the send never leaves the device.
#[uniffi::export]
#[must_use]
pub fn thread_crisis(recent: Vec<String>) -> bool {
    let texts: Vec<&str> = recent.iter().map(String::as_str).collect();
    dutiva_core::thread_crisis(&texts)
}

/// Where a turn of Mira's goes (ADR-0005, decision 3): the app reports
/// what the device can do — today `device_ok` is always false, no model
/// ships — and the core answers; a crisis turn is never a model's.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum ThinkSource {
    /// The fixed route line and card.
    Crisis,
    /// A later device model, only ever on a non-crisis turn.
    Device,
    /// The server's Mira, as today.
    Server,
    /// Nothing reachable and nothing to say: the app's own words.
    Offline,
}

#[uniffi::export]
#[must_use]
pub fn think_source(signal: CrisisSignal, device_ok: bool, online: bool) -> ThinkSource {
    use dutiva_core::ThinkSource as S;
    match dutiva_core::think_source(
        dutiva_core::CrisisSignal {
            self_harm: signal.self_harm,
            others: signal.others,
        },
        device_ok,
        online,
    ) {
        S::Crisis => ThinkSource::Crisis,
        S::Device => ThinkSource::Device,
        S::Server => ThinkSource::Server,
        S::Offline => ThinkSource::Offline,
    }
}

// ── statutory estimates (HR, ADR-0019): pure rules, no store ──────

/// Statutory minimum weeks of notice for `completed_months` of service
/// in `jurisdiction` (`ON`, `QC`, `FED`); `None` where it is not
/// encoded, which the app shows as a hedge, never as zero.
#[uniffi::export]
#[must_use]
pub fn hr_notice_weeks(jurisdiction: String, completed_months: u32) -> Option<u32> {
    dutiva_core::hr::Jurisdiction::from_code(&jurisdiction)
        .and_then(|j| dutiva_core::hr::notice_weeks(j, completed_months))
}

/// Statutory termination pay in lieu of notice; `None` where the
/// jurisdiction is not encoded.
///
/// # Errors
/// `InvalidAmount`.
#[uniffi::export]
pub fn hr_termination_pay(
    jurisdiction: String,
    completed_months: u32,
    annual_salary: String,
) -> Result<Option<HrTerminationPay>> {
    let Some(j) = dutiva_core::hr::Jurisdiction::from_code(&jurisdiction) else {
        return Ok(None);
    };
    Ok(dutiva_core::hr::termination_pay(j, completed_months, &annual_salary)?.map(hr_termination))
}

/// One week's statutory overtime pay; `None` where the jurisdiction is
/// not encoded.
///
/// # Errors
/// `InvalidAmount`.
#[uniffi::export]
pub fn hr_overtime_pay(
    jurisdiction: String,
    hours_worked: String,
    hourly_rate: String,
) -> Result<Option<HrOvertimePay>> {
    let Some(j) = dutiva_core::hr::Jurisdiction::from_code(&jurisdiction) else {
        return Ok(None);
    };
    Ok(dutiva_core::hr::overtime_pay(j, &hours_worked, &hourly_rate)?.map(hr_overtime))
}

// ------------------------------------------------- Dutiva HR's workspace
// ADR-0020: the member's organizations, the door, and the organization's
// records. Plain structs mirroring `dutiva_core::hr_work`; no rule here.

/// One organization the member belongs to.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct HrMembership {
    /// The organization's id.
    pub organization_id: String,
    /// The organization's name.
    pub organization_name: String,
    /// The member's role (`owner`, `admin`, `manager`, `professional`,
    /// `member`, `consultant`, `viewer`).
    pub role: String,
    /// `granted_modules` as the server holds it.
    pub granted_modules: Vec<String>,
    /// When the member's access ends (RFC 3339), if it does.
    pub access_expires_at: Option<String>,
    /// Whether this member may change the organization's records.
    pub writes: bool,
    /// The HR modules this member may open, in the navigation's order.
    pub modules: Vec<String>,
}

/// Where the door leaves the member: in their organizations, or with
/// none yet (they create one).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct HrDoor {
    /// Signed in, in no organization yet.
    pub needs_organization: bool,
    /// The organizations they belong to.
    pub memberships: Vec<HrMembership>,
}

/// A person on the team.
#[derive(Debug, Clone, PartialEq, Eq, Default, uniffi::Record)]
pub struct HrPerson {
    /// The person's id (empty for a new one).
    pub id: String,
    /// The person's name.
    pub name: String,
    /// The person's job title.
    pub title: Option<String>,
    /// The person's work email.
    pub email: Option<String>,
    /// A phone number.
    pub phone: Option<String>,
    /// Their department.
    pub department: Option<String>,
    /// `full_time`, `part_time`, `contract` or `intern`.
    pub employment_type: Option<String>,
    /// The jurisdiction whose rules apply (`Ontario`, `Quebec`…).
    pub jurisdiction: String,
    /// `YYYY-MM-DD`.
    pub start_date: Option<String>,
    /// When probation ends (`YYYY-MM-DD`).
    pub probation_end_date: Option<String>,
    /// When employment ended (`YYYY-MM-DD`).
    pub termination_date: Option<String>,
    /// `active`, `on_leave` or `terminated`.
    pub status: String,
    /// Who they report to (a person's id).
    pub manager_id: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

/// A case.
#[derive(Debug, Clone, PartialEq, Eq, Default, uniffi::Record)]
pub struct HrCase {
    /// The case's id (empty for a new one).
    pub id: String,
    /// The case's title.
    pub title: String,
    /// `Termination`, `Performance`, `Accommodation` or `Onboarding`.
    pub case_type: String,
    /// The person the case is about, if any.
    pub employee_id: Option<String>,
    /// The jurisdiction whose rules apply.
    pub jurisdiction: String,
    /// `open`, `in_review` or `resolved`.
    pub status: String,
    /// When it is due (`YYYY-MM-DD`).
    pub due_date: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

/// A note on a case.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct HrCaseNote {
    /// The note's id.
    pub id: String,
    /// The case it belongs to.
    pub case_id: String,
    /// The note.
    pub body: String,
    /// Who wrote it (a user id).
    pub created_by: Option<String>,
    /// When it was written (RFC 3339).
    pub created_at: Option<String>,
    /// Not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn hr_membership(m: dutiva_core::hr_work::HrMembership) -> HrMembership {
    HrMembership {
        writes: m.writes(),
        modules: m
            .modules()
            .into_iter()
            .map(|x| x.code().to_owned())
            .collect(),
        role: m.role.code().to_owned(),
        organization_id: m.organization_id,
        organization_name: m.organization_name,
        granted_modules: m.granted_modules,
        access_expires_at: m.access_expires_at,
    }
}

fn hr_door(d: dutiva_core::hr_work::HrDoor) -> HrDoor {
    match d {
        dutiva_core::hr_work::HrDoor::Member(m) => HrDoor {
            needs_organization: false,
            memberships: m.into_iter().map(hr_membership).collect(),
        },
        dutiva_core::hr_work::HrDoor::NeedsOrganization => HrDoor {
            needs_organization: true,
            memberships: Vec::new(),
        },
    }
}

fn hr_person_out(p: dutiva_core::hr_work::HrPerson) -> HrPerson {
    HrPerson {
        id: p.id,
        name: p.name,
        title: p.title,
        email: p.email,
        phone: p.phone,
        department: p.department,
        employment_type: p.employment_type,
        jurisdiction: p.jurisdiction,
        start_date: p.start_date,
        probation_end_date: p.probation_end_date,
        termination_date: p.termination_date,
        status: p.status,
        manager_id: p.manager_id,
        created_at: p.created_at,
        pending_sync: p.sync.pending,
        sync_error: p.sync.error,
    }
}

fn hr_person_in(p: HrPerson) -> dutiva_core::hr_work::HrPerson {
    dutiva_core::hr_work::HrPerson {
        id: p.id,
        name: p.name,
        title: p.title,
        email: p.email,
        phone: p.phone,
        department: p.department,
        employment_type: p.employment_type,
        jurisdiction: p.jurisdiction,
        start_date: p.start_date,
        probation_end_date: p.probation_end_date,
        termination_date: p.termination_date,
        status: p.status,
        manager_id: p.manager_id,
        created_at: p.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

fn hr_case_out(c: dutiva_core::hr_work::HrCase) -> HrCase {
    HrCase {
        id: c.id,
        title: c.title,
        case_type: c.case_type,
        employee_id: c.employee_id,
        jurisdiction: c.jurisdiction,
        status: c.status,
        due_date: c.due_date,
        created_at: c.created_at,
        pending_sync: c.sync.pending,
        sync_error: c.sync.error,
    }
}

fn hr_case_in(c: HrCase) -> dutiva_core::hr_work::HrCase {
    dutiva_core::hr_work::HrCase {
        id: c.id,
        title: c.title,
        case_type: c.case_type,
        employee_id: c.employee_id,
        jurisdiction: c.jurisdiction,
        status: c.status,
        due_date: c.due_date,
        created_at: c.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

fn hr_note_out(n: dutiva_core::hr_work::HrCaseNote) -> HrCaseNote {
    HrCaseNote {
        id: n.id,
        case_id: n.case_id,
        body: n.body,
        created_by: n.created_by,
        created_at: n.created_at,
        pending_sync: n.sync.pending,
        sync_error: n.sync.error,
    }
}

// ------------------------------------------- HR tasks, policies, compliance

/// A task.
#[derive(Debug, Clone, PartialEq, Eq, Default, uniffi::Record)]
pub struct HrTask {
    /// The task's id (empty for a new one).
    pub id: String,
    /// What to do.
    pub title: String,
    /// More about it.
    pub description: Option<String>,
    /// The jurisdiction it concerns.
    pub jurisdiction: Option<String>,
    /// `general`, `document`, `onboarding`, `policy`, `law_update`, `renewal`, `signature` or `review`.
    pub category: String,
    /// `low`, `medium`, `high` or `critical`.
    pub priority: String,
    /// `open`, `in_progress`, `blocked`, `completed` or `cancelled`.
    pub status: String,
    /// When it is due (`YYYY-MM-DD`).
    pub due_date: Option<String>,
    /// When it was completed (RFC 3339).
    pub completed_at: Option<String>,
    /// What made it, if anything did; read only.
    pub linked_kind: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

/// A policy.
#[derive(Debug, Clone, PartialEq, Eq, Default, uniffi::Record)]
pub struct HrPolicy {
    /// The policy's id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// `up_to_date`, `needs_review` or `missing`.
    pub status: String,
    /// When it was last reviewed (`YYYY-MM-DD`).
    pub last_reviewed: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

/// A compliance finding.
#[derive(Debug, Clone, PartialEq, Eq, Default, uniffi::Record)]
pub struct HrFinding {
    /// The finding's id (empty for a new one).
    pub id: String,
    /// What was found.
    pub title: String,
    /// More about it.
    pub description: Option<String>,
    /// What to do about it.
    pub recommendation: Option<String>,
    /// `info`, `low`, `medium`, `high` or `critical`.
    pub severity: String,
    /// The area it falls in.
    pub category: String,
    /// `open`, `accepted`, `in_progress`, `resolved` or `dismissed`.
    pub status: String,
    /// When it was resolved or dismissed (RFC 3339).
    pub resolved_at: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

/// A recurring legal obligation.
#[derive(Debug, Clone, PartialEq, Eq, Default, uniffi::Record)]
pub struct HrObligation {
    /// The obligation's id (empty for a new one).
    pub id: String,
    /// What is owed.
    pub title: String,
    /// The area it falls in.
    pub area: Option<String>,
    /// The jurisdiction it comes from.
    pub jurisdiction: Option<String>,
    /// When it is next due (`YYYY-MM-DD`).
    pub due_on: Option<String>,
    /// How often it comes back, in words.
    pub recurrence: Option<String>,
    /// Who owns it, by name.
    pub owner_name: Option<String>,
    /// `ok`, `in_progress` or `needs_evidence`.
    pub status: String,
    /// The evidence, in words.
    pub evidence: Option<String>,
    /// When the record was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

fn hr_task_out(x: dutiva_core::hr_compliance::HrTask) -> HrTask {
    HrTask {
        id: x.id,
        title: x.title,
        description: x.description,
        jurisdiction: x.jurisdiction,
        category: x.category,
        priority: x.priority,
        status: x.status,
        due_date: x.due_date,
        completed_at: x.completed_at,
        linked_kind: x.linked_kind,
        created_at: x.created_at,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}
fn hr_task_in(x: HrTask) -> dutiva_core::hr_compliance::HrTask {
    dutiva_core::hr_compliance::HrTask {
        id: x.id,
        title: x.title,
        description: x.description,
        jurisdiction: x.jurisdiction,
        category: x.category,
        priority: x.priority,
        status: x.status,
        due_date: x.due_date,
        completed_at: x.completed_at,
        linked_kind: x.linked_kind,
        created_at: x.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

fn hr_policy_out(x: dutiva_core::hr_compliance::HrPolicy) -> HrPolicy {
    HrPolicy {
        id: x.id,
        name: x.name,
        status: x.status,
        last_reviewed: x.last_reviewed,
        created_at: x.created_at,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}
fn hr_policy_in(x: HrPolicy) -> dutiva_core::hr_compliance::HrPolicy {
    dutiva_core::hr_compliance::HrPolicy {
        id: x.id,
        name: x.name,
        status: x.status,
        last_reviewed: x.last_reviewed,
        created_at: x.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

fn hr_finding_out(x: dutiva_core::hr_compliance::HrFinding) -> HrFinding {
    HrFinding {
        id: x.id,
        title: x.title,
        description: x.description,
        recommendation: x.recommendation,
        severity: x.severity,
        category: x.category,
        status: x.status,
        resolved_at: x.resolved_at,
        created_at: x.created_at,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}
fn hr_finding_in(x: HrFinding) -> dutiva_core::hr_compliance::HrFinding {
    dutiva_core::hr_compliance::HrFinding {
        id: x.id,
        title: x.title,
        description: x.description,
        recommendation: x.recommendation,
        severity: x.severity,
        category: x.category,
        status: x.status,
        resolved_at: x.resolved_at,
        created_at: x.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

fn hr_obligation_out(x: dutiva_core::hr_compliance::HrObligation) -> HrObligation {
    HrObligation {
        id: x.id,
        title: x.title,
        area: x.area,
        jurisdiction: x.jurisdiction,
        due_on: x.due_on,
        recurrence: x.recurrence,
        owner_name: x.owner_name,
        status: x.status,
        evidence: x.evidence,
        created_at: x.created_at,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}
fn hr_obligation_in(x: HrObligation) -> dutiva_core::hr_compliance::HrObligation {
    dutiva_core::hr_compliance::HrObligation {
        id: x.id,
        title: x.title,
        area: x.area,
        jurisdiction: x.jurisdiction,
        due_on: x.due_on,
        recurrence: x.recurrence,
        owner_name: x.owner_name,
        status: x.status,
        evidence: x.evidence,
        created_at: x.created_at,
        sync: dutiva_core::hr_work::HrSyncState::default(),
    }
}

// ------------------------------------------- The Advisor (ADR-0021)

// --------------------------------------- HR documents (ADR-0020, decision 8)

/// The HR template library, in `lang`, with how each applies to an
/// organization of `headcount` people.
#[uniffi::export]
pub fn hr_document_templates(
    lang: String,
    headcount: u32,
    unionized: bool,
) -> Vec<HrTemplateSummary> {
    dutiva_core::hr_documents::hr_document_templates(&lang, headcount, unionized)
}

/// The library's categories, in order.
#[uniffi::export]
pub fn hr_document_categories(lang: String) -> Vec<HrTemplateCategory> {
    dutiva_core::hr_documents::hr_document_categories(&lang)
}

/// A template's questions.
///
/// # Errors
/// `InvalidHr("no_template")`.
#[uniffi::export]
pub fn hr_document_questions(tid: String, lang: String) -> Result<Vec<HrTemplateQuestion>> {
    Ok(dutiva_core::hr_documents::hr_document_questions(
        &tid, &lang,
    )?)
}

/// A template filled with `answers` for `ctx`.
///
/// # Errors
/// `InvalidHr` (`no_template`, `bad_jurisdiction`, `bad_language`).
#[uniffi::export]
pub fn hr_render_document(
    tid: String,
    answers: Vec<HrAnswer>,
    ctx: HrDocContext,
) -> Result<HrRendered> {
    Ok(dutiva_core::hr_documents::hr_render_document(
        &tid, &answers, &ctx,
    )?)
}

// ---------------------------------------- HR workflows and knowledge (ADR-0020)

/// Every HR workflow, in `lang`.
#[uniffi::export]
pub fn hr_flows(lang: String) -> Vec<HrFlowSummary> {
    dutiva_core::hr_flows::hr_flows(&lang)
}

/// The HR guides, then the short articles, in `lang`.
#[uniffi::export]
pub fn hr_guides(lang: String) -> Vec<HrGuideSummary> {
    dutiva_core::hr_flows::hr_guides(&lang)
}

/// One HR guide.
///
/// # Errors
/// `InvalidHr("not_found")`.
#[uniffi::export]
pub fn hr_guide(slug: String, lang: String) -> Result<HrGuide> {
    Ok(dutiva_core::hr_flows::hr_guide(&slug, &lang)?)
}

// ------------------------------------------- HR schema-driven records (ADR-0020)

/// Every schema-driven HR record kind, with its fields.
#[uniffi::export]
pub fn hr_record_specs() -> Vec<HrRecordSpec> {
    dutiva_core::hr_more::hr_record_specs()
}

// ------------------------------------------------ HR settings (ADR-0020)

// ------------------------------------- HR export, support, memory (ADR-0020)

// ------------------------------------------------- HR analytics (ADR-0020)

/// One item that needs attention.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct HrAttention {
    /// `task`, `case`, `obligation`, `certification` or `document`.
    pub kind: String,
    /// The record's id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// The person it concerns.
    pub person_id: Option<String>,
    /// That person's name.
    pub person_name: Option<String>,
    /// Its jurisdiction.
    pub jurisdiction: Option<String>,
    /// When it is due.
    pub due: String,
    /// Days until then; negative when overdue.
    pub days: i32,
    /// `overdue`, `due_soon` or `upcoming`.
    pub status: String,
}

/// An open case and its age.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct HrAgedCase {
    /// The case's id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// Whole days open.
    pub days: i32,
}

/// A probation ending soon.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct HrMilestone {
    /// The person.
    pub person_id: String,
    /// Their name.
    pub name: String,
    /// Their title.
    pub title: Option<String>,
    /// Their jurisdiction.
    pub jurisdiction: String,
    /// When it ends.
    pub ends: String,
    /// Days left.
    pub days_left: i32,
    /// An open review task exists.
    pub review_task: bool,
}

/// Everything the analytics page shows.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct HrAnalytics {
    /// The score now.
    pub score: Option<u32>,
    /// Held at the ceiling.
    pub capped: bool,
    /// The score's last six months.
    pub score_history: Vec<HrMonthPoint>,
    /// The change since the window's first month.
    pub score_delta: Option<i32>,
    /// The items shown, at most five.
    pub attention: Vec<HrAttention>,
    /// All items that need attention.
    pub attention_total: u32,
    /// People active or on leave.
    pub active: u32,
    /// By jurisdiction.
    pub headcount: Vec<HrCount>,
    /// The headcount's last six months.
    pub headcount_history: Vec<HrMonthPoint>,
    /// Open cases, oldest first.
    pub open_cases: Vec<HrAgedCase>,
    /// Their average age in days.
    pub case_average_days: i32,
    /// Certifications and training.
    pub certifications: HrExpiries,
    /// Documents.
    pub documents: HrExpiries,
    /// Anyone has a probation end date.
    pub has_probation_dates: bool,
    /// Probations ending within 30 days.
    pub milestones: Vec<HrMilestone>,
    /// Who is on leave now.
    pub on_leave: Vec<HrLeaveNow>,
    /// Turnover, in tenths of a percent.
    pub turnover_tenths: Option<u32>,
    /// Its change since last month, in tenths.
    pub turnover_delta_tenths: Option<i32>,
}

fn hr_attention_out(x: dutiva_core::hr_analytics::HrAttention) -> HrAttention {
    HrAttention {
        kind: x.kind,
        id: x.id,
        title: x.title,
        person_id: x.person_id,
        person_name: x.person_name,
        jurisdiction: x.jurisdiction,
        due: x.due,
        days: i32::try_from(x.days).unwrap_or(i32::MAX),
        status: x.status,
    }
}

fn hr_aged_case_out(x: dutiva_core::hr_analytics::HrAgedCase) -> HrAgedCase {
    HrAgedCase {
        id: x.id,
        title: x.title,
        days: i32::try_from(x.days).unwrap_or(i32::MAX),
    }
}

fn hr_milestone_out(x: dutiva_core::hr_analytics::HrMilestone) -> HrMilestone {
    HrMilestone {
        person_id: x.person_id,
        name: x.name,
        title: x.title,
        jurisdiction: x.jurisdiction,
        ends: x.ends,
        days_left: i32::try_from(x.days_left).unwrap_or(i32::MAX),
        review_task: x.review_task,
    }
}

fn hr_analytics_out(x: dutiva_core::hr_analytics::HrAnalytics) -> HrAnalytics {
    HrAnalytics {
        score: x.score,
        capped: x.capped,
        score_history: x.score_history,
        score_delta: x.score_delta.and_then(|v| i32::try_from(v).ok()),
        attention: x.attention.into_iter().map(hr_attention_out).collect(),
        attention_total: x.attention_total,
        active: x.active,
        headcount: x.headcount,
        headcount_history: x.headcount_history,
        open_cases: x.open_cases.into_iter().map(hr_aged_case_out).collect(),
        case_average_days: i32::try_from(x.case_average_days).unwrap_or(i32::MAX),
        certifications: x.certifications,
        documents: x.documents,
        has_probation_dates: x.has_probation_dates,
        milestones: x.milestones.into_iter().map(hr_milestone_out).collect(),
        on_leave: x.on_leave,
        turnover_tenths: x.turnover_tenths,
        turnover_delta_tenths: x.turnover_delta_tenths.and_then(|v| i32::try_from(v).ok()),
    }
}

pub use dutiva_types::hr::{
    HrActionItem, HrActionOutcome, HrAdvisorMessage, HrAdvisorReply, HrAdvisorThread,
    HrAdvisorTurn, HrAnswer, HrAssessment, HrAttachment, HrAuthenticity, HrChatLine, HrClaim,
    HrClosingOrganization, HrCount, HrDataLine, HrDeadline, HrDocBlock, HrDocContext, HrDocEvent,
    HrDocument, HrDocumentDetail, HrExpiries, HrExpiry, HrExportFile, HrFieldSpec, HrFieldValue,
    HrFlowAnswered, HrFlowDomain, HrFlowOption, HrFlowRun, HrFlowStep, HrFlowSummary,
    HrFormulaLine, HrGenericRecord, HrGuide, HrGuideBlock, HrGuideNote, HrGuideSection,
    HrGuideSummary, HrInterview, HrInvitation, HrLawUpdate, HrLeaveNow, HrMemoryFact,
    HrModelProvider, HrModelRoute, HrMonthPoint, HrNewDocument, HrNotification, HrOrganization,
    HrOwnModel, HrProposedAction, HrQuestionOption, HrRecordSpec, HrRendered, HrScore,
    HrScoreComponent, HrScoreSnapshot, HrScreening, HrSegment, HrSigner, HrSigningPackage, HrSkill,
    HrTeamMember, HrTemplateCategory, HrTemplateQuestion, HrTemplateSummary, HrTicket,
    HrWorkSample,
};

/// One month's value.
#[uniffi::remote(Record)]
pub struct HrMonthPoint {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The value that month.
    pub value: u32,
}

/// A count under a key.
#[uniffi::remote(Record)]
pub struct HrCount {
    /// The key (a jurisdiction).
    pub key: String,
    /// How many.
    pub value: u32,
}

/// One dated expiry.
#[uniffi::remote(Record)]
pub struct HrExpiry {
    /// The record's id.
    pub id: String,
    /// What expires.
    pub name: String,
    /// Whose it is.
    pub person_id: Option<String>,
    /// Their name.
    pub person_name: Option<String>,
    /// Their jurisdiction.
    pub jurisdiction: Option<String>,
    /// When it expires (`YYYY-MM-DD`).
    pub expiry: String,
    /// Already expired.
    pub expired: bool,
}

/// Expiries in their buckets, soonest first.
#[uniffi::remote(Record)]
pub struct HrExpiries {
    /// Whether any record of the kind exists at all.
    pub has_records: bool,
    /// Expired.
    pub expired: u32,
    /// Within 30 days.
    pub within_30: u32,
    /// 31 to 60 days.
    pub within_60: u32,
    /// 61 to 90 days.
    pub within_90: u32,
    /// All of them, soonest first.
    pub rows: Vec<HrExpiry>,
}

/// Someone on leave now.
#[uniffi::remote(Record)]
pub struct HrLeaveNow {
    /// The leave's id; `None` for someone marked on leave with no record.
    pub id: Option<String>,
    /// The person.
    pub person_id: String,
    /// Their name.
    pub name: String,
    /// The leave's type, if there is a record.
    pub leave_type: Option<String>,
    /// A protected leave.
    pub protected: bool,
    /// When they are expected back (`YYYY-MM-DD`), if known.
    pub returns: Option<String>,
    /// Back within 14 days.
    pub imminent: bool,
}

/// One month of the score, as the server recorded it.
#[uniffi::remote(Record)]
pub struct HrScoreSnapshot {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The score, 0 to 100.
    pub score: u32,
    /// The organization's headcount that month, if known.
    pub headcount: Option<u32>,
}

/// One part of the score.
#[uniffi::remote(Record)]
pub struct HrScoreComponent {
    /// `policies`, `tasks`, `findings` or `obligations`.
    pub key: String,
    /// How many are done.
    pub done: u32,
    /// How many count.
    pub total: u32,
    /// The share done, 0 to 100; `None` when nothing counts.
    pub pct: Option<u32>,
}

/// HR's compliance score, computed on the device.
#[uniffi::remote(Record)]
pub struct HrScore {
    /// 0 to 100; `None` when no component has anything yet.
    pub score: Option<u32>,
    /// Held at the critical ceiling by an open critical finding.
    pub capped: bool,
    /// Open critical findings.
    pub open_critical: u32,
    /// Its parts, in order.
    pub components: Vec<HrScoreComponent>,
}

/// One of the member's notifications (`hr_workspace_notifications`).
#[uniffi::remote(Record)]
pub struct HrNotification {
    /// Its id.
    pub id: String,
    /// What happened (`signing_completed`, `signing_declined`…).
    pub kind: String,
    /// The title in English.
    pub title_en: String,
    /// The title in French.
    pub title_fr: String,
    /// More, in English.
    pub body_en: Option<String>,
    /// More, in French.
    pub body_fr: Option<String>,
    /// When it was read (RFC 3339), if it was.
    pub read_at: Option<String>,
    /// When it came (RFC 3339).
    pub created_at: Option<String>,
}

/// An action the Advisor proposes, for the member to confirm.
#[uniffi::remote(Record)]
pub struct HrProposedAction {
    /// The tool (`tasks.create`, `documents.approve`…).
    pub tool: String,
    /// What the card asks, in the member's language.
    pub summary: String,
    /// Its params as the server sent them (a JSON object); checked again
    /// when it runs.
    pub params: String,
    /// It changes the workspace (else it only reads).
    pub writes: bool,
    /// This member's role may run it; when not, the card says so and
    /// offers no confirm.
    pub allowed: bool,
}

/// One record an action touched or found.
#[uniffi::remote(Record)]
pub struct HrActionItem {
    /// Its name (a document's is its reference, a dash and its title).
    pub title: String,
    /// More about it: a task's due date, a message's status code, a
    /// document's status code, a template's category, who a document
    /// waits on, a signer's name and address.
    pub detail: Option<String>,
}

/// What running an action did.
#[uniffi::remote(Record)]
pub struct HrActionOutcome {
    /// `done`; `already` (it was so, nothing changed); `none` (a read
    /// found nothing).
    pub status: String,
    /// The record it changed, if one.
    pub entity_id: Option<String>,
    /// How many records a read found.
    pub count: u32,
    /// What it touched, or the first records a read found.
    pub items: Vec<HrActionItem>,
}

/// A model provider the Advisor's routes may use.
#[uniffi::remote(Record)]
pub struct HrModelProvider {
    /// Its id.
    pub id: String,
    /// Its name as shown.
    pub name: String,
    /// `local`, `openai`… as the server records it.
    pub kind: String,
    /// Its OpenAI-compatible address, if any.
    pub base_url: Option<String>,
    /// Its key is an edge-function secret (its name; never the key).
    pub secret_name: Option<String>,
    /// In use.
    pub active: bool,
    /// What it accepts: `text`, `image`, `document`.
    pub modalities: Vec<String>,
}

/// One of the server's model routes (`advisor_chat`…).
#[uniffi::remote(Record)]
pub struct HrModelRoute {
    /// Its id.
    pub id: String,
    /// Which call resolves it (`advisor_chat`).
    pub route_key: String,
    /// What it does (`chat`…).
    pub operation: String,
    /// The provider it points at.
    pub provider_id: Option<String>,
    /// The model it asks for.
    pub model_name: String,
    /// In use.
    pub active: bool,
    /// What it accepts.
    pub modalities: Vec<String>,
}

/// The organization's settings.
#[uniffi::remote(Record)]
pub struct HrOrganization {
    /// Its id.
    pub id: String,
    /// Its name.
    pub name: String,
    /// Its legal name.
    pub legal_name: Option<String>,
    /// Its website.
    pub website: Option<String>,
    /// Its industry, in words.
    pub industry: Option<String>,
    /// The jurisdiction it mostly works under.
    pub default_jurisdiction: String,
    /// `EN`, `FR` or `BOTH`.
    pub default_language: String,
    /// Every jurisdiction it has people in.
    pub jurisdictions: Vec<String>,
    /// The HR modules it uses (a module not listed is on).
    pub modules_off: Vec<String>,
    /// Days between policy reviews (30 to 365).
    pub policy_review_days: u32,
    /// Days between signing reminders (1 to 14).
    pub signing_reminder_days: u32,
    /// `free`, `starter`, `growth` or `pro`: the server's.
    pub plan: String,
    /// The subscription's status: the server's.
    pub subscription_status: String,
    /// `monthly` or `annual`: the server's.
    pub billing_period: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

/// One member of the team.
#[uniffi::remote(Record)]
pub struct HrTeamMember {
    /// The membership's id.
    pub member_id: String,
    /// Their account's id.
    pub user_id: String,
    /// Their email.
    pub email: String,
    /// Their name, if they gave one.
    pub display_name: String,
    /// Their role.
    pub role: String,
    /// `active`, `invited`, `suspended`…
    pub status: String,
    /// The modules a consultant or viewer may open (empty: all).
    pub granted_modules: Vec<String>,
    /// When their access ends (RFC 3339), if it does.
    pub access_expires_at: Option<String>,
    /// This is the signed-in member.
    pub me: bool,
}

/// An invitation not yet accepted.
#[uniffi::remote(Record)]
pub struct HrInvitation {
    /// Its id.
    pub id: String,
    /// Who it is for.
    pub email: String,
    /// The role it gives.
    pub role: String,
    /// When it expires (RFC 3339).
    pub expires_at: Option<String>,
}

/// The member's own model, as kept (the key never leaves the vault
/// through this view).
#[uniffi::remote(Record)]
pub struct HrOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it, under its terms.
    pub cloud: bool,
}

/// One conversation with the Advisor.
#[uniffi::remote(Record)]
pub struct HrAdvisorThread {
    /// Its id (`local-…` for one kept on this device).
    pub id: String,
    /// Its first words, as a title.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only (a `device` or `own` conversation).
    pub local: bool,
}

/// One message in a conversation.
#[uniffi::remote(Record)]
pub struct HrAdvisorMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
    /// The jurisdiction the server read for this reply, as shown when it
    /// came (Dutiva's server only).
    pub jurisdiction: Option<String>,
    /// The legal basis the server named for this reply.
    pub legal_basis: Vec<String>,
    /// The server's warnings and notices for this reply.
    pub notes: Vec<String>,
    /// The server said a professional should review this reply.
    pub professional_review: bool,
    /// The reply stopped before it was finished (the model's length
    /// limit, or it ends mid-sentence): the app offers to continue.
    pub cut_short: bool,
}

/// One line of a turn for a device model.
#[uniffi::remote(Record)]
pub struct HrChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A turn built for a model on this device.
#[uniffi::remote(Record)]
pub struct HrAdvisorTurn {
    /// `turn` (run the model on `lines`) or `crisis` (show the fixed
    /// reply and the 988 card; no model runs, nothing is kept).
    pub kind: String,
    /// A crisis turn about someone else: 911 first.
    pub others: bool,
    /// The fixed reply for a crisis turn, in the member's language.
    pub crisis_reply: Option<String>,
    /// The Advisor's rules, then the conversation, then the words.
    pub lines: Vec<HrChatLine>,
}

/// A file attached to the next Advisor message.
#[uniffi::remote(Record)]
pub struct HrAttachment {
    /// Its id, to remove it.
    pub id: String,
    /// `image` or `document`.
    pub kind: String,
    /// Its file name.
    pub name: String,
    /// Its size in bytes.
    pub size: u64,
    /// Its text was cut to fit.
    pub truncated: bool,
}

/// A support request's receipt.
#[uniffi::remote(Record)]
pub struct HrTicket {
    /// Its reference, to quote.
    pub reference: String,
    /// Its status.
    pub status: String,
}

/// An organization its owner has asked to delete, still theirs to keep.
#[uniffi::remote(Record)]
pub struct HrClosingOrganization {
    /// The organization's id.
    pub organization_id: String,
    /// Its name.
    pub name: String,
    /// When deletion was asked (RFC 3339).
    pub requested_at: String,
    /// When it is purged (RFC 3339); cancelling is possible until then.
    pub purge_after: String,
}

/// One dated item on the calendar.
#[uniffi::remote(Record)]
pub struct HrDeadline {
    /// `case` or `task`.
    pub kind: String,
    /// The record's id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// The day it is due (`YYYY-MM-DD`).
    pub date: String,
}

/// One `key: value` line of a free-form part.
#[uniffi::remote(Record)]
pub struct HrDataLine {
    /// The key, dotted for nesting (`criteria.0.score`).
    pub key: String,
    /// The value, as text.
    pub value: String,
}

/// A claim the screening weighed.
#[uniffi::remote(Record)]
pub struct HrClaim {
    /// What the candidate claims.
    pub claim: String,
    /// What backs it.
    pub evidence: String,
    /// `high`, `medium` or `low`.
    pub confidence: String,
    /// An experience's specificity (`specific`, `moderate`, `generic`) or an
    /// outcome's contribution clarity (`clear`, `unclear`, `mixed`).
    pub quality: String,
    /// The figures an outcome names.
    pub metrics: Vec<String>,
    /// What is missing, if the screening says.
    pub missing: Option<String>,
}

/// A skill the screening looked for.
#[uniffi::remote(Record)]
pub struct HrSkill {
    /// The skill.
    pub skill: String,
    /// Shown in the evidence.
    pub demonstrated: bool,
    /// What shows it.
    pub evidence: String,
    /// `expert`, `advanced`, `intermediate` or `beginner`.
    pub proficiency: String,
}

/// A candidate's evidence screening.
#[uniffi::remote(Record)]
pub struct HrScreening {
    /// `high`, `medium`, `low` or `generic`.
    pub evidence_quality: String,
    /// `high`, `medium` or `low`.
    pub confidence: String,
    /// What the screening could not find.
    pub missing_info: Vec<String>,
    /// Relevant experience.
    pub experience: Vec<HrClaim>,
    /// Outcomes.
    pub outcomes: Vec<HrClaim>,
    /// Skills.
    pub skills: Vec<HrSkill>,
    /// The scope: team size.
    pub team_size: String,
    /// The scope: scale.
    pub scale: String,
    /// The scope: complexity.
    pub complexity: String,
    /// The scope's confidence.
    pub scope_confidence: String,
    /// `strong`, `moderate`, `flat` or `declining`.
    pub progression: String,
    /// What shows the trajectory.
    pub trajectory_evidence: String,
    /// What the candidate learned along it.
    pub learning: String,
    /// The trajectory's confidence.
    pub trajectory_confidence: String,
    /// The domain.
    pub domain: String,
    /// `expert`, `advanced`, `intermediate` or `beginner`.
    pub domain_level: String,
    /// What shows it.
    pub domain_evidence: String,
    /// The domain's confidence.
    pub domain_confidence: String,
}

/// A candidate's work sample.
#[uniffi::remote(Record)]
pub struct HrWorkSample {
    /// `product_manager`, `sales`, `engineer`, `marketer` or `general`.
    pub assessment_type: String,
    /// The scenario set.
    pub scenario: String,
    /// What the candidate handed in.
    pub submission: String,
    /// AI help was allowed.
    pub ai_allowed: bool,
    /// AI use was detected.
    pub ai_detected: bool,
    /// How long it took, as written.
    pub time_taken: Option<String>,
    /// `pending`, `in_progress`, `completed` or `skipped`.
    pub status: String,
    /// Who evaluated it.
    pub evaluator: Option<String>,
    /// The evaluation, line by line.
    pub evaluation: Vec<HrDataLine>,
    /// When it was assigned (RFC 3339).
    pub assigned: Option<String>,
    /// When it was completed (RFC 3339).
    pub completed: Option<String>,
}

/// A candidate's defense interview (the latest).
#[uniffi::remote(Record)]
pub struct HrInterview {
    /// `defend_work`, `technical_deep_dive` or `behavioral`.
    pub format: String,
    /// When (RFC 3339).
    pub scheduled: String,
    /// Who interviews.
    pub interviewers: Vec<String>,
    /// `scheduled`, `completed` or `cancelled`.
    pub status: String,
    /// The conversation, line by line.
    pub conversation: Vec<HrDataLine>,
    /// The assessment, line by line.
    pub assessment: Vec<HrDataLine>,
}

/// A candidate's five authenticity scores.
#[uniffi::remote(Record)]
pub struct HrAuthenticity {
    /// `high`, `medium`, `low` or `insufficient`.
    pub qualification: String,
    /// The same scale.
    pub evidence: String,
    /// The same scale.
    pub capability: String,
    /// The same scale.
    pub reasoning: String,
    /// The same scale.
    pub motivation: String,
    /// `high`, `medium` or `low`.
    pub overall: String,
    /// Why, line by line.
    pub explanations: Vec<HrDataLine>,
    /// When the scores last changed (RFC 3339).
    pub updated: Option<String>,
}

/// Everything assessed about one candidate; each part `None` until the
/// server has it.
#[uniffi::remote(Record)]
pub struct HrAssessment {
    /// The evidence screening.
    pub screening: Option<HrScreening>,
    /// The work sample.
    pub work_sample: Option<HrWorkSample>,
    /// The defense interview.
    pub interview: Option<HrInterview>,
    /// The authenticity scores.
    pub scores: Option<HrAuthenticity>,
}

/// One template, as the library lists it.
#[uniffi::remote(Record)]
pub struct HrTemplateSummary {
    /// Its display id (`T01`…).
    pub tid: String,
    /// Its stable key.
    pub key: String,
    /// Its category's id.
    pub category: String,
    /// Its name, in the member's language.
    pub name: String,
    /// What it is for.
    pub description: String,
    /// The jurisdictions it covers (`ON`, `QC`, `FED`).
    pub jurisdictions: Vec<String>,
    /// `low`, `medium` or `high`.
    pub risk: String,
    /// A lawyer should review a document made from it.
    pub requires_lawyer_review: bool,
    /// About how long the questions take, in minutes.
    pub est_minutes: Option<u32>,
    /// Who it is about: `candidate`, `employee`, `org` or `external`.
    pub subject: Option<String>,
    /// It delivers English and French in one document.
    pub bilingual: bool,
    /// `required`, `applies`, `below` or `union`, for this organization.
    pub applicability: String,
    /// Why, in the member's language.
    pub applicability_reason: String,
}

/// A category of templates.
#[uniffi::remote(Record)]
pub struct HrTemplateCategory {
    /// Its id.
    pub id: String,
    /// Its name, in the member's language.
    pub name: String,
    /// What it holds.
    pub description: String,
}

/// One choice of a question.
#[uniffi::remote(Record)]
pub struct HrQuestionOption {
    /// What is stored.
    pub value: String,
    /// What the member reads.
    pub label: String,
}

/// One question the wizard asks.
#[uniffi::remote(Record)]
pub struct HrTemplateQuestion {
    /// Its id (the merge field it fills).
    pub id: String,
    /// The section it sits in.
    pub section: String,
    /// The question.
    pub label: String,
    /// `text`, `textarea`, `date`, `number`, `select` or `radio`.
    pub kind: String,
    /// It must be answered.
    pub required: bool,
    /// A placeholder.
    pub placeholder: Option<String>,
    /// A hint under it.
    pub hint: Option<String>,
    /// The choices, for `select` and `radio`.
    pub options: Vec<HrQuestionOption>,
}

/// One answer to a question.
#[uniffi::remote(Record)]
pub struct HrAnswer {
    /// The question's id.
    pub id: String,
    /// The answer (an option's value, a date as `YYYY-MM-DD`).
    pub value: String,
}

/// A run of a block's words: plain, a filled merge field, or one not yet
/// filled (its name, spaced).
#[uniffi::remote(Record)]
pub struct HrSegment {
    /// `text`, `filled` or `unfilled`.
    pub kind: String,
    /// The words.
    pub text: String,
}

/// One block of a document, ready to draw.
#[uniffi::remote(Record)]
pub struct HrDocBlock {
    /// `title`, `meta`, `letterhead`, `address`, `para`, `clause`, `sig`,
    /// `ack`, `note` or `fill`.
    pub kind: String,
    /// The language it is in (`en` or `fr`).
    pub lang: String,
    /// A clause's number.
    pub n: Option<u32>,
    /// A clause's heading.
    pub heading: Option<String>,
    /// The words.
    pub segments: Vec<HrSegment>,
    /// The date line opposite a letterhead.
    pub date: Option<String>,
    /// The signature lines' roles.
    pub roles: Vec<String>,
    /// A note's tone: `info` or `risk`.
    pub tone: Option<String>,
    /// Ruled lines for a handwritten answer.
    pub lines: Option<u32>,
    /// `left` or `right`.
    pub align: Option<String>,
}

/// A filled template.
#[uniffi::remote(Record)]
pub struct HrRendered {
    /// The blocks, in order.
    pub blocks: Vec<HrDocBlock>,
    /// Merge fields filled.
    pub filled: u32,
    /// Merge fields in all.
    pub total: u32,
}

/// What a document context is: where, how big, unionized.
#[uniffi::remote(Record)]
pub struct HrDocContext {
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// The document's language, `en` or `fr`.
    pub lang: String,
    /// Today, `YYYY-MM-DD`.
    pub today: String,
    /// The organization's name (fills `{{org}}`).
    pub org_name: String,
    /// The organization's headcount.
    pub headcount: u32,
    /// Under a collective agreement.
    pub unionized: bool,
}

/// A generated document (`hr_generated_documents`).
#[uniffi::remote(Record)]
pub struct HrDocument {
    /// Its id.
    pub id: String,
    /// Its reference (`DOC-2026-1122-143005`).
    pub reference: String,
    /// Its title, in the member's language.
    pub title: String,
    /// The template it came from.
    pub template_tid: String,
    /// The person it is about, if any.
    pub employee_id: Option<String>,
    /// The case it belongs to, if any.
    pub case_id: Option<String>,
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// `en` or `fr`.
    pub language: String,
    /// `draft`, `approved`, `sent_for_signature`, `partially_signed`,
    /// `signed`, `archived`…
    pub status: String,
    /// The signature's status (`not_sent`, `sent`, `signed`, `declined`…).
    pub signature_status: String,
    /// `low`, `medium` or `high`.
    pub risk: String,
    /// The review the template asks for.
    pub review_status: String,
    /// The current version's number.
    pub current_version: u32,
    /// When it was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

/// One entry of a document's audit trail.
#[uniffi::remote(Record)]
pub struct HrDocEvent {
    /// What happened (`document_created`, `review_approved`,
    /// `sent_for_signature`…).
    pub event: String,
    /// Who did it, as recorded.
    pub actor: String,
    /// More, as recorded.
    pub meta: Option<String>,
    /// When (RFC 3339).
    pub at: Option<String>,
}

/// One person asked to sign.
#[uniffi::remote(Record)]
pub struct HrSigner {
    /// Their name.
    pub name: String,
    /// Their email.
    pub email: String,
    /// `employer`, `employee`, `manager`, `hr` or `external`.
    pub kind: String,
    /// Their place in the order (1 first).
    pub order: u32,
    /// `pending`, `sent`, `viewed`, `signed` or `declined`.
    pub status: String,
    /// When they signed (RFC 3339).
    pub signed_at: Option<String>,
}

/// A document opened: its record, its current content drawn, its trail
/// and who signs.
#[uniffi::remote(Record)]
pub struct HrDocumentDetail {
    /// The document.
    pub document: HrDocument,
    /// Its current version, drawn.
    pub blocks: Vec<HrDocBlock>,
    /// Its audit trail, oldest first.
    pub events: Vec<HrDocEvent>,
    /// Who signs, in order.
    pub signers: Vec<HrSigner>,
}

/// A new document from a template.
#[uniffi::remote(Record)]
pub struct HrNewDocument {
    /// The template.
    pub tid: String,
    /// The answers.
    pub answers: Vec<HrAnswer>,
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// `en` or `fr`.
    pub language: String,
    /// The person it is about.
    pub employee_id: Option<String>,
    /// The case it belongs to.
    pub case_id: Option<String>,
}

/// What a signing link opens.
#[uniffi::remote(Record)]
pub struct HrSigningPackage {
    /// The document's reference (`DOC-…`).
    pub reference: String,
    /// Its title, in the document's language.
    pub title: String,
    /// The document's language (`en` or `fr`).
    pub language: String,
    /// Its frozen content, drawn.
    pub blocks: Vec<HrDocBlock>,
    /// The person the link was sent to.
    pub signer_name: String,
    /// Their email.
    pub signer_email: String,
    /// Their part: `pending`, `viewed`, `signed` or `declined`.
    pub status: String,
    /// Whether they may sign now: their turn, and not yet done.
    pub can_sign: bool,
    /// The signer whose turn it is, when it is someone else's.
    pub waiting_name: Option<String>,
    /// Their email.
    pub waiting_email: Option<String>,
    /// Whether every signer has signed.
    pub document_signed: bool,
}

/// A file an export made, ready to share.
#[uniffi::remote(Record)]
pub struct HrExportFile {
    /// Its file name (`dutiva-offer-letter-20261122.pdf`).
    pub name: String,
    /// Its media type.
    pub mime: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
    /// The export's id, as the watermark gives it.
    pub export_id: String,
}

/// What a send gave back.
#[uniffi::remote(Record)]
pub struct HrAdvisorReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card;
    /// nothing was sent or kept).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn).
    pub thread_id: Option<String>,
    /// The Advisor's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// A crisis turn about someone else being in danger: 911 first.
    pub others: bool,
    /// The server's response mode (`hr`, `escalation`, `supportive`), if
    /// it said.
    pub mode: Option<String>,
    /// The jurisdiction the server read, or its note when unknown.
    pub jurisdiction: Option<String>,
    /// The legal basis the server named, in the member's language.
    pub legal_basis: Vec<String>,
    /// The server's warnings and notices, in the member's language.
    pub notes: Vec<String>,
    /// The server says a professional should review this.
    pub professional_review: bool,
    /// Actions the server proposes this turn, for the member to confirm
    /// (`hr_actions`); never on a crisis turn or in support mode, never
    /// kept with the conversation.
    pub actions: Vec<HrProposedAction>,
    /// The reply stopped before it was finished: the app offers to
    /// continue.
    pub cut_short: bool,
}

/// One figure a formula ending shows.
#[uniffi::remote(Record)]
pub struct HrFormulaLine {
    /// What it is, in the member's language.
    pub label: String,
    /// The figure in words (weeks), or empty for an amount.
    pub value: String,
    /// An amount in dollars (decimal), for the app to format as money.
    pub amount: Option<String>,
}

/// A workflow, as the list shows it.
#[uniffi::remote(Record)]
pub struct HrFlowSummary {
    /// Its stable slug.
    pub slug: String,
    /// Its title.
    pub title: String,
    /// What it is for.
    pub summary: String,
    /// The jurisdictions it covers.
    pub jurisdictions: Vec<String>,
    /// About how long a run takes, in minutes.
    pub est_minutes: u32,
    /// It computes a figure (it takes numbers).
    pub calculator: bool,
}

/// One choice at a step.
#[uniffi::remote(Record)]
pub struct HrFlowOption {
    /// Its id.
    pub id: String,
    /// What it says.
    pub label: String,
    /// Why one would pick it.
    pub detail: Option<String>,
}

/// One part of a score.
#[uniffi::remote(Record)]
pub struct HrFlowDomain {
    /// What it measures.
    pub domain: String,
    /// Points.
    pub total: u32,
    /// Points available.
    pub max: u32,
}

/// The step a run is at, ready to draw.
#[uniffi::remote(Record)]
pub struct HrFlowStep {
    /// Its id.
    pub id: String,
    /// `choice`, `task`, `input`, `outcome`, `formula` or `result`.
    pub kind: String,
    /// Its title.
    pub title: String,
    /// What it is for.
    pub body: String,
    /// What goes wrong here.
    pub caution: Option<String>,
    /// The choices (`choice`).
    pub options: Vec<HrFlowOption>,
    /// What to do (`task`).
    pub points: Vec<String>,
    /// The field's label (`input`).
    pub label: Option<String>,
    /// The field's unit (`input`).
    pub unit: Option<String>,
    /// The field takes decimals (`input`).
    pub decimal: bool,
    /// `ok`, `caution` or `risk` (an ending).
    pub tone: Option<String>,
    /// The templates to make it official, in order (an ending).
    pub documents: Vec<String>,
    /// Why no document (an ending).
    pub no_document: Option<String>,
    /// The figures (`formula`).
    pub lines: Vec<HrFormulaLine>,
    /// The score, out of 100 (`result`).
    pub percent: Option<u32>,
    /// The score's parts (`result`).
    pub domains: Vec<HrFlowDomain>,
}

/// One answered step of a run.
#[uniffi::remote(Record)]
pub struct HrFlowAnswered {
    /// The step's title.
    pub step: String,
    /// What was chosen or typed.
    pub answer: Option<String>,
}

/// A run, where it stands.
#[uniffi::remote(Record)]
pub struct HrFlowRun {
    /// The run's id (on this device).
    pub id: String,
    /// The flow's slug.
    pub slug: String,
    /// The flow's title.
    pub title: String,
    /// The step it is at.
    pub step: HrFlowStep,
    /// How far, 0 to 100.
    pub progress: u32,
    /// There is a step to go back to.
    pub can_back: bool,
    /// It has ended.
    pub complete: bool,
    /// The path so far.
    pub answered: Vec<HrFlowAnswered>,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
}

/// A reference guide or knowledge article, as the list shows it.
#[uniffi::remote(Record)]
pub struct HrGuideSummary {
    /// Its slug (a guide) or id (an article).
    pub slug: String,
    /// Its title.
    pub title: String,
    /// What it covers.
    pub summary: String,
    /// Its tag.
    pub tag: String,
    /// The jurisdictions it covers.
    pub jurisdictions: Vec<String>,
    /// Minutes to read; none for a short article.
    pub reading_minutes: Option<u32>,
    /// A full guide (else a short article: its summary is all of it).
    pub guide: bool,
}

/// One paragraph, list, or "instead of this, say that" of a guide.
#[uniffi::remote(Record)]
pub struct HrGuideBlock {
    /// `p`, `list` or `contrast`.
    pub kind: String,
    /// A paragraph's words.
    pub text: Option<String>,
    /// A list's items.
    pub items: Vec<String>,
    /// What to do instead (`contrast`).
    pub instead: Option<String>,
    /// What not to do (`contrast`).
    pub not_this: Option<String>,
}

/// A section of a guide.
#[uniffi::remote(Record)]
pub struct HrGuideSection {
    /// Its heading.
    pub heading: String,
    /// Its blocks, lists grouped.
    pub blocks: Vec<HrGuideBlock>,
}

/// A note for one jurisdiction.
#[uniffi::remote(Record)]
pub struct HrGuideNote {
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// The note.
    pub text: String,
}

/// A guide opened.
#[uniffi::remote(Record)]
pub struct HrGuide {
    /// Its summary.
    pub summary: HrGuideSummary,
    /// Its sections.
    pub sections: Vec<HrGuideSection>,
    /// Per-jurisdiction notes.
    pub notes: Vec<HrGuideNote>,
    /// Templates to use with it.
    pub related_templates: Vec<String>,
    /// Workflows to run with it.
    pub related_flows: Vec<String>,
}

/// A change in a law Dutiva watches (`law_updates`).
#[uniffi::remote(Record)]
pub struct HrLawUpdate {
    /// Its id.
    pub id: String,
    /// `Ontario`, `Quebec` or `Federal`.
    pub jurisdiction: String,
    /// The law.
    pub law_name: String,
    /// Where it is published.
    pub url: String,
    /// What changed, in the member's language where Dutiva wrote it.
    pub summary: Option<String>,
    /// The analysis was a machine's, not yet reviewed by a person.
    pub machine: bool,
    /// When Dutiva noticed it (RFC 3339).
    pub detected_at: Option<String>,
}

/// One field, as the app draws its form.
#[uniffi::remote(Record)]
pub struct HrFieldSpec {
    /// Its key (the server's column).
    pub key: String,
    /// `text`, `para`, `date`, `whole`, `money`, `choice`, `flag`, `lines`
    /// or `person`.
    pub kind: String,
    /// It must be filled.
    pub required: bool,
    /// The server's words, for `choice` (labels: `<kind>.<key>.<value>`).
    pub options: Vec<String>,
    /// The most characters, for words.
    pub max: Option<u32>,
}

/// One record kind, as the app draws it.
#[uniffi::remote(Record)]
pub struct HrRecordSpec {
    /// Its name (`leave`, `candidate`…).
    pub kind: String,
    /// The module it belongs to.
    pub module: String,
    /// It belongs to a person.
    pub of_person: bool,
    /// The field that titles it.
    pub title: String,
    /// It cannot be changed once saved.
    pub insert_only: bool,
    /// Its fields, in order.
    pub fields: Vec<HrFieldSpec>,
}

/// One field's value, as words (a flag `true`/`false`, lines one per line).
#[uniffi::remote(Record)]
pub struct HrFieldValue {
    /// The field's key.
    pub key: String,
    /// Its value.
    pub value: String,
}

/// One record of a kind.
#[uniffi::remote(Record)]
pub struct HrGenericRecord {
    /// Its id.
    pub id: String,
    /// The person it belongs to, if its kind does.
    pub person_id: Option<String>,
    /// Its fields' values (blank ones left out).
    pub values: Vec<HrFieldValue>,
    /// When it was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

/// One fact the Advisor keeps.
#[uniffi::remote(Record)]
pub struct HrMemoryFact {
    /// Its id.
    pub id: String,
    /// `person`, `case` or `thread`.
    pub scope: String,
    /// The person's, case's or conversation's id.
    pub entity_id: String,
    /// Its category (`employment`, `compensation`, `matter`…).
    pub category: String,
    /// The fact, in the member's language.
    pub statement: String,
    /// A person confirmed it (else the Advisor inferred it).
    pub confirmed: bool,
    /// `proposed`, `needs_review`, `confirmed`…
    pub status: Option<String>,
    /// Where it came from (`chat`, `document`, `manual`…).
    pub source: String,
    /// When it was learned (RFC 3339).
    pub learned_at: Option<String>,
    /// It is sensitive.
    pub sensitive: bool,
    /// When a legal hold was placed on it (RFC 3339): held, it cannot be
    /// forgotten.
    pub legal_hold_since: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

// ------------------------------------------------- HR candidate assessments (ADR-0020)

/// The candidate's profile, with their résumé as text.
#[derive(Debug, Clone, PartialEq, Eq, Default, uniffi::Record)]
pub struct CareersProfile {
    /// The profile's id (empty before the first save).
    pub id: String,
    /// Their name.
    pub name: String,
    /// The email employers reach them at.
    pub email: String,
    /// A phone number.
    pub phone: Option<String>,
    /// Where they are.
    pub location: String,
    /// A line under their name.
    pub headline: String,
    /// A few sentences about them.
    pub summary: String,
    /// Their résumé, as text.
    pub resume_text: String,
    /// A cover letter they reuse.
    pub cover_letter: Option<String>,
    /// Their `LinkedIn` address.
    pub linkedin: Option<String>,
    /// Their own site.
    pub website: Option<String>,
    /// Their current role.
    pub current_role: Option<String>,
    /// Years of experience, 0 to 60.
    pub years_experience: Option<u32>,
    /// `authorized`, `needs_sponsorship` or `unknown`.
    pub work_authorization: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

fn careers_profile_out(x: dutiva_core::careers::CareersProfile) -> CareersProfile {
    CareersProfile {
        id: x.id,
        name: x.name,
        email: x.email,
        phone: x.phone,
        location: x.location,
        headline: x.headline,
        summary: x.summary,
        resume_text: x.resume_text,
        cover_letter: x.cover_letter,
        linkedin: x.linkedin,
        website: x.website,
        current_role: x.current_role,
        years_experience: x.years_experience,
        work_authorization: x.work_authorization,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}

fn careers_profile_in(x: CareersProfile) -> dutiva_core::careers::CareersProfile {
    dutiva_core::careers::CareersProfile {
        id: x.id,
        name: x.name,
        email: x.email,
        phone: x.phone,
        location: x.location,
        headline: x.headline,
        summary: x.summary,
        resume_text: x.resume_text,
        cover_letter: x.cover_letter,
        linkedin: x.linkedin,
        website: x.website,
        current_role: x.current_role,
        years_experience: x.years_experience,
        work_authorization: x.work_authorization,
        sync: dutiva_core::careers::CareersSync::default(),
    }
}

/// One of the candidate's applications.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CareersApplication {
    /// The application's id.
    pub id: String,
    /// The posting it answers.
    pub posting_id: String,
    /// The posting's title, if still on the board.
    pub posting_title: Option<String>,
    /// The employer, if the posting is still on the board.
    pub organization_name: Option<String>,
    /// Its status.
    pub status: String,
    /// When it was sent (RFC 3339; empty until the server has it).
    pub applied_at: String,
    /// The cover letter sent with it.
    pub cover_letter: Option<String>,
    /// The résumé as sent.
    pub resume: String,
    /// The candidate may withdraw it now.
    pub may_withdraw: bool,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

fn careers_application_out(x: dutiva_core::careers::CareersApplication) -> CareersApplication {
    CareersApplication {
        id: x.id,
        posting_id: x.posting_id,
        posting_title: x.posting_title,
        organization_name: x.organization_name,
        status: x.status,
        applied_at: x.applied_at,
        cover_letter: x.cover_letter,
        resume: x.resume,
        may_withdraw: x.may_withdraw,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}

/// The job-search agent's settings.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CareersAgentSettings {
    /// The agent watches the boards.
    pub enabled: bool,
    /// `review` or `auto_submit` (only while the candidate's consent
    /// stands).
    pub autonomy: String,
    /// Words a role must match.
    pub keywords: Vec<String>,
    /// Places a role may be.
    pub locations: Vec<String>,
    /// Remote roles count.
    pub remote_ok: bool,
    /// The server's match score a posting must reach.
    pub min_match_score: u32,
    /// The boards watched, as `ats:slug`.
    pub boards: Vec<String>,
    /// The most it sends in a day.
    pub daily_apply_cap: u32,
    /// When the candidate agreed to applications sent on their behalf;
    /// none without consent. Read only.
    pub auto_submit_consented_at: Option<String>,
    /// The daily limit they agreed to. Read only.
    pub auto_submit_consented_cap: Option<u32>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

fn careers_agent_out(x: dutiva_core::careers_more::CareersAgentSettings) -> CareersAgentSettings {
    CareersAgentSettings {
        enabled: x.enabled,
        autonomy: x.autonomy,
        keywords: x.keywords,
        locations: x.locations,
        remote_ok: x.remote_ok,
        min_match_score: x.min_match_score,
        boards: x.boards,
        daily_apply_cap: x.daily_apply_cap,
        auto_submit_consented_at: x.auto_submit_consented_at,
        auto_submit_consented_cap: x.auto_submit_consented_cap,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}

fn careers_agent_in(x: CareersAgentSettings) -> dutiva_core::careers_more::CareersAgentSettings {
    dutiva_core::careers_more::CareersAgentSettings {
        enabled: x.enabled,
        autonomy: x.autonomy,
        keywords: x.keywords,
        locations: x.locations,
        remote_ok: x.remote_ok,
        min_match_score: x.min_match_score,
        boards: x.boards,
        daily_apply_cap: x.daily_apply_cap,
        auto_submit_consented_at: x.auto_submit_consented_at,
        auto_submit_consented_cap: x.auto_submit_consented_cap,
        sync: dutiva_core::careers::CareersSync::default(),
    }
}

/// One package the agent prepared.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CareersAgentApplication {
    /// The package's id.
    pub id: String,
    /// Its status.
    pub status: String,
    /// The employer.
    pub company: String,
    /// The role.
    pub title: String,
    /// Where.
    pub location: String,
    /// The posting.
    pub url: String,
    /// Where to apply by hand.
    pub apply_url: Option<String>,
    /// `greenhouse` or `lever`.
    pub source: String,
    /// The résumé the agent tailored.
    pub tailored_resume: String,
    /// The cover letter it wrote.
    pub cover_letter: String,
    /// The server's match score.
    pub match_score: Option<u32>,
    /// `greenhouse_api` or `manual`, once sent.
    pub channel: Option<String>,
    /// When it was sent (RFC 3339).
    pub submitted_at: Option<String>,
    /// What went wrong, if it did.
    pub error: Option<String>,
    /// When it was prepared (RFC 3339).
    pub created_at: String,
    /// The candidate may approve or skip it now.
    pub awaiting: bool,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

fn careers_package_out(
    x: dutiva_core::careers_more::CareersAgentApplication,
) -> CareersAgentApplication {
    CareersAgentApplication {
        id: x.id,
        status: x.status,
        company: x.company,
        title: x.title,
        location: x.location,
        url: x.url,
        apply_url: x.apply_url,
        source: x.source,
        tailored_resume: x.tailored_resume,
        cover_letter: x.cover_letter,
        match_score: x.match_score,
        channel: x.channel,
        submitted_at: x.submitted_at,
        error: x.error,
        created_at: x.created_at,
        awaiting: x.awaiting,
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
    }
}

/// A résumé file's words, read into the profile's fields (PDF, Word or
/// plain text, on the device).
#[uniffi::export]
pub fn careers_read_resume(name: String, bytes: Vec<u8>) -> Result<CareersResumeFields> {
    Ok(dutiva_core::careers_resume::read_resume(&name, &bytes)?)
}

/// The profile with what a résumé says: its text replaces the résumé;
/// every other field fills only where the candidate left it empty.
#[uniffi::export]
pub fn careers_prefill_profile(
    profile: CareersProfile,
    read: CareersResumeFields,
) -> CareersProfile {
    careers_profile_out(dutiva_core::careers_resume::prefill_profile(
        careers_profile_in(profile),
        read,
    ))
}

pub use dutiva_types::careers::{
    CareersAgentScan, CareersBoardFilter, CareersChatLine, CareersClaireMessage,
    CareersClaireReply, CareersClaireThread, CareersClaireTurn, CareersFacets, CareersOwnModel,
    CareersPosting, CareersResumeFields, CareersToolResult,
};

// UniFFI's remote records mirror the shared Careers types. Their shapes
// are compile-checked and no conversion glue is needed.

/// What the board shows: every field empty or zero shows everything.
#[uniffi::remote(Record)]
pub struct CareersBoardFilter {
    /// Words to look for in the title, team, place, employer and type.
    pub query: String,
    /// One location, exactly.
    pub location: String,
    /// `remote`, `hybrid` or `onsite`.
    pub workplace: String,
    /// One employer, exactly.
    pub employer: String,
    /// One team, exactly.
    pub department: String,
    /// A yearly salary the posting must reach (one of `SALARY_BANDS`).
    pub salary_min: u32,
    /// `newest` (the default) or `relevance` (with words to rank by).
    pub sort: String,
}

/// The choices the board's filters offer, from what is on it.
#[uniffi::remote(Record)]
pub struct CareersFacets {
    /// The locations, sorted.
    pub locations: Vec<String>,
    /// The employers, sorted.
    pub employers: Vec<String>,
    /// The teams, sorted.
    pub departments: Vec<String>,
    /// `remote`, `hybrid`, `onsite`, those present, in that order.
    pub workplaces: Vec<String>,
    /// The salary floors at least one posting reaches.
    pub salary_bands: Vec<u32>,
}

/// One posting on the public board (`public_job_postings`: active ones,
/// with their organization's name).
#[uniffi::remote(Record)]
pub struct CareersPosting {
    /// The posting's id.
    pub id: String,
    /// Its address on the web board.
    pub slug: String,
    /// The employer.
    pub organization_name: String,
    /// The role.
    pub title: String,
    /// The team.
    pub department: String,
    /// Where.
    pub location: String,
    /// As the employer wrote it ("Full-time", "Temps partiel").
    pub employment: String,
    /// The role, in the employer's words.
    pub description: String,
    /// What it asks for.
    pub requirements: Vec<String>,
    /// What the role does.
    pub responsibilities: Vec<String>,
    /// What it offers.
    pub benefits: Vec<String>,
    /// The salary's floor, as decimal text, if published.
    pub salary_min: Option<String>,
    /// The salary's ceiling, as decimal text, if published.
    pub salary_max: Option<String>,
    /// `year` or `hour`.
    pub salary_period: String,
    /// A word from the employer.
    pub employer_blurb: Option<String>,
    /// When it was posted (RFC 3339).
    pub posted: Option<String>,
    /// When applications close (RFC 3339), if they do.
    pub closing: Option<String>,
    /// `remote`, `hybrid` or `onsite`, read from its location and type.
    pub workplace: String,
}

/// What a search found and did.
#[uniffi::remote(Record)]
pub struct CareersAgentScan {
    /// Postings found.
    pub discovered: u32,
    /// Postings scored.
    pub scored: u32,
    /// Packages prepared.
    pub prepared: u32,
    /// Packages sent.
    pub submitted: u32,
    /// Boards or postings that failed.
    pub errors: u32,
}

/// What one of the four tools gave back; the fields its tool fills.
#[uniffi::remote(Record)]
pub struct CareersToolResult {
    /// `tailor-resume`, `cover-letter`, `match-score` or `interview-prep`.
    pub tool: String,
    /// The tailored résumé or the cover letter.
    pub text: Option<String>,
    /// The match score (0 to 100).
    pub score: Option<u32>,
    /// What to change to match better.
    pub suggestions: Vec<String>,
    /// Questions to prepare for.
    pub questions: Vec<String>,
    /// Points to make.
    pub talking_points: Vec<String>,
}

/// One line of a turn for a device model.
#[uniffi::remote(Record)]
pub struct CareersChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// One message in a conversation.
#[uniffi::remote(Record)]
pub struct CareersClaireMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
}

/// What a send gave back.
#[uniffi::remote(Record)]
pub struct CareersClaireReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn on a device).
    pub thread_id: Option<String>,
    /// Claire's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// A crisis turn about someone else being in danger: 911 first.
    pub others: bool,
    /// Up to three short things to ask next.
    pub suggests: Vec<String>,
    /// Where her answer came from, as the server named it.
    pub sources: Vec<String>,
}

/// One conversation with Claire.
#[uniffi::remote(Record)]
pub struct CareersClaireThread {
    /// Its id (`local-…` on this device; `default` the server's first).
    pub id: String,
    /// Its title, or its first words.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only.
    pub local: bool,
}

/// A turn built for a model on this device.
#[uniffi::remote(Record)]
pub struct CareersClaireTurn {
    /// `turn` (run the model on `lines`) or `crisis` (show the fixed reply
    /// and the 988 card; no model runs, nothing is kept).
    pub kind: String,
    /// A crisis turn about someone else: 911 first.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// Claire's rules, then the conversation, then the words.
    pub lines: Vec<CareersChatLine>,
}

/// The candidate's own model, as kept (the key never leaves the vault
/// through this view).
#[uniffi::remote(Record)]
pub struct CareersOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// A key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what they type goes to it, under its terms.
    pub cloud: bool,
}

/// What a résumé says, as far as the rules can tell; `None` where they
/// cannot.
#[uniffi::remote(Record)]
pub struct CareersResumeFields {
    /// The résumé's words, cut to the profile's limit.
    pub text: String,
    /// The name at the top.
    pub name: Option<String>,
    /// An email address.
    pub email: Option<String>,
    /// A phone number.
    pub phone: Option<String>,
    /// A `LinkedIn` address.
    pub linkedin: Option<String>,
    /// Another web address.
    pub website: Option<String>,
    /// "City, ON" or "City, Canada" near the top.
    pub location: Option<String>,
    /// The line under the name.
    pub headline: Option<String>,
    /// The summary section.
    pub summary: Option<String>,
    /// The current role.
    pub current_role: Option<String>,
    /// "10+ years of experience".
    pub years_experience: Option<u32>,
}

/// One application to the organization's postings.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct HrApplication {
    /// The application's id.
    pub id: String,
    /// `submitted`, `under_review`, `shortlisted`, `interview`, `offered`,
    /// `hired`, `rejected` or `withdrawn`.
    pub status: String,
    /// When it was sent (RFC 3339).
    pub applied_at: String,
    /// The posting it answers.
    pub posting_id: String,
    /// The posting's title.
    pub posting_title: Option<String>,
    /// The applicant's name.
    pub candidate_name: Option<String>,
    /// The applicant's email.
    pub candidate_email: Option<String>,
    /// The applicant's headline.
    pub candidate_headline: Option<String>,
    /// Where the applicant is.
    pub candidate_location: Option<String>,
    /// The cover letter, if one was sent.
    pub cover_letter: Option<String>,
    /// The résumé as sent.
    pub resume: String,
    /// The server's match score (0 to 100), if any.
    pub match_score: Option<u32>,
    /// The server's suggestions sent with it.
    pub suggestions: Vec<String>,
    /// Its status change waits for the server.
    pub pending_sync: bool,
    /// The server's refusal code for the last change, if any.
    pub sync_error: Option<String>,
}

fn hr_application_out(a: dutiva_core::hr_applications::HrApplication) -> HrApplication {
    HrApplication {
        id: a.id,
        status: a.status,
        applied_at: a.applied_at,
        posting_id: a.posting_id,
        posting_title: a.posting_title,
        candidate_name: a.candidate_name,
        candidate_email: a.candidate_email,
        candidate_headline: a.candidate_headline,
        candidate_location: a.candidate_location,
        cover_letter: a.cover_letter,
        resume: a.resume,
        match_score: a.match_score,
        suggestions: a.suggestions,
        pending_sync: a.sync.pending,
        sync_error: a.sync.error,
    }
}

/// The statuses an employer may choose for an application now in
/// `status` (none for one the candidate withdrew).
#[uniffi::export]
pub fn hr_application_status_choices(status: String) -> Vec<String> {
    dutiva_core::hr_applications::application_status_choices(&status)
}

// ------------------------------------------------- HR document exports (ADR-0020)

/// A stored copy of an exported document.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct HrStoredExport {
    /// Its id.
    pub id: String,
    /// The version exported.
    pub version: u32,
    /// Its size in bytes.
    pub size_bytes: Option<u32>,
    /// When.
    pub created_at: Option<String>,
}

fn hr_stored_export_out(x: dutiva_core::hr_export::HrStoredExport) -> HrStoredExport {
    HrStoredExport {
        id: x.id,
        version: x.version,
        size_bytes: x.size_bytes.and_then(|v| u32::try_from(v).ok()),
        created_at: x.created_at,
    }
}

// ------------------------------------------------- HR public signing (ADR-0020)

// ------------------------------------------------- HR Advisor's proposed actions (ADR-0020)

// ------------------------------------------------- HR Advisor's attachments (ADR-0020)

// ------------------------------------------------- HR: where Dutiva's Advisor runs (staff, ADR-0020)

// ------------------------------------------------- HR: an organization's own deletion (ADR-0020)

// ------------------------------------------------- HR: the calendar (ADR-0020)

// ------------------------------------------------- Press (ADR-0022)

/// One of the member's organizations.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct PressMembership {
    /// The organization's id.
    pub organization_id: String,
    /// Its name.
    pub name: String,
    /// Its address-safe name.
    pub slug: String,
    /// `owner`, `admin` or `member`.
    pub role: String,
    /// Whether this member manages the team.
    pub manages: bool,
}

/// Where the door leaves the member.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct PressDoor {
    /// Signed in, in no organization yet.
    pub needs_organization: bool,
    /// The organizations they belong to.
    pub memberships: Vec<PressMembership>,
}

/// A campaign.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressCampaign {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// `mixed`, `social`, `search`, `display`, `email`, `press`, `events`, `other`.
    pub channel: String,
    /// `draft`, `active`, `paused`, `done`.
    pub status: String,
    /// What it is for.
    pub objective: String,
    /// Its budget in Canadian dollars, exact (`1500.50`).
    pub budget_cad: Option<String>,
    /// First day (`YYYY-MM-DD`).
    pub starts_on: Option<String>,
    /// Last day.
    pub ends_on: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_campaign_out(x: dutiva_core::press::PressCampaign) -> PressCampaign {
    PressCampaign {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        name: x.name,
        channel: x.channel,
        status: x.status,
        objective: x.objective,
        budget_cad: x.budget_cad,
        starts_on: x.starts_on,
        ends_on: x.ends_on,
        created_at: x.created_at,
    }
}

fn press_campaign_in(x: PressCampaign) -> dutiva_core::press::PressCampaign {
    dutiva_core::press::PressCampaign {
        id: x.id,
        name: x.name,
        channel: x.channel,
        status: x.status,
        objective: x.objective,
        budget_cad: x.budget_cad,
        starts_on: x.starts_on,
        ends_on: x.ends_on,
        created_at: x.created_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A piece of content, EN and FR side by side.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressContent {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its campaign.
    pub campaign_id: Option<String>,
    /// `post`, `ad`, `article`, `brief`.
    pub kind: String,
    /// Title in English.
    pub title_en: String,
    /// Title in French.
    pub title_fr: String,
    /// Body in English.
    pub body_en: String,
    /// Body in French.
    pub body_fr: String,
    /// Where it goes.
    pub channel: String,
    /// `draft`, `scheduled`, `published`.
    pub status: String,
    /// When it is meant to go out (intent).
    pub scheduled_for: Option<String>,
    /// Where a human says it went out.
    pub published_url: String,
    /// When a human marked it published.
    pub published_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_content_out(x: dutiva_core::press::PressContent) -> PressContent {
    PressContent {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        campaign_id: x.campaign_id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        channel: x.channel,
        status: x.status,
        scheduled_for: x.scheduled_for,
        published_url: x.published_url,
        published_at: x.published_at,
        created_at: x.created_at,
    }
}

fn press_content_in(x: PressContent) -> dutiva_core::press::PressContent {
    dutiva_core::press::PressContent {
        id: x.id,
        campaign_id: x.campaign_id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        channel: x.channel,
        status: x.status,
        scheduled_for: x.scheduled_for,
        published_url: x.published_url,
        published_at: x.published_at,
        created_at: x.created_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A press release, bilingual.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressRelease {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its campaign.
    pub campaign_id: Option<String>,
    /// Its newsroom address, unique per organization.
    pub slug: String,
    /// Headline in English.
    pub title_en: String,
    /// Headline in French.
    pub title_fr: String,
    /// Body in English.
    pub body_en: String,
    /// Body in French.
    pub body_fr: String,
    /// `draft`, `scheduled`, `newsroom`.
    pub state: String,
    /// When it is meant to go out (intent).
    pub scheduled_for: Option<String>,
    /// When a human published it to the newsroom.
    pub published_at: Option<String>,
    /// `internal` or `published`.
    pub newsroom_state: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_release_out(x: dutiva_core::press::PressRelease) -> PressRelease {
    PressRelease {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        campaign_id: x.campaign_id,
        slug: x.slug,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        state: x.state,
        scheduled_for: x.scheduled_for,
        published_at: x.published_at,
        newsroom_state: x.newsroom_state,
        created_at: x.created_at,
    }
}

fn press_release_in(x: PressRelease) -> dutiva_core::press::PressRelease {
    dutiva_core::press::PressRelease {
        id: x.id,
        campaign_id: x.campaign_id,
        slug: x.slug,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        state: x.state,
        scheduled_for: x.scheduled_for,
        published_at: x.published_at,
        newsroom_state: x.newsroom_state,
        created_at: x.created_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// An outlet.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressOutlet {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// `print`, `broadcast`, `online`, `podcast`, `newsletter`, `other`.
    pub kind: String,
    /// `national`, `regional`, `local`.
    pub market: String,
    /// `en`, `fr`, `bilingual`.
    pub language: String,
    /// Its website.
    pub website: String,
    /// A note.
    pub note: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_outlet_out(x: dutiva_core::press::PressOutlet) -> PressOutlet {
    PressOutlet {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        name: x.name,
        kind: x.kind,
        market: x.market,
        language: x.language,
        website: x.website,
        note: x.note,
    }
}

fn press_outlet_in(x: PressOutlet) -> dutiva_core::press::PressOutlet {
    dutiva_core::press::PressOutlet {
        id: x.id,
        name: x.name,
        kind: x.kind,
        market: x.market,
        language: x.language,
        website: x.website,
        note: x.note,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A media contact.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressContact {
    /// Its id (empty for a new one).
    pub id: String,
    /// Their outlet.
    pub outlet_id: Option<String>,
    /// Their name.
    pub name: String,
    /// What they cover.
    pub beat: String,
    /// Their email.
    pub email: String,
    /// A note.
    pub note: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_contact_out(x: dutiva_core::press::PressContact) -> PressContact {
    PressContact {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        outlet_id: x.outlet_id,
        name: x.name,
        beat: x.beat,
        email: x.email,
        note: x.note,
    }
}

fn press_contact_in(x: PressContact) -> dutiva_core::press::PressContact {
    dutiva_core::press::PressContact {
        id: x.id,
        outlet_id: x.outlet_id,
        name: x.name,
        beat: x.beat,
        email: x.email,
        note: x.note,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A pitch, drafted here and sent by a human.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressPitch {
    /// Its id (empty for a new one).
    pub id: String,
    /// Who it is for.
    pub contact_id: Option<String>,
    /// Their outlet.
    pub outlet_id: Option<String>,
    /// Its campaign.
    pub campaign_id: Option<String>,
    /// Subject in English.
    pub subject_en: String,
    /// Subject in French.
    pub subject_fr: String,
    /// Body in English.
    pub body_en: String,
    /// Body in French.
    pub body_fr: String,
    /// `drafted`, `sent`, `replied`, `coverage`, `declined`, `none`.
    pub status: String,
    /// When a human said they sent it.
    pub sent_at: Option<String>,
    /// What came of it.
    pub outcome_note: String,
    /// When to follow up (`YYYY-MM-DD`).
    pub follow_up_on: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_pitch_out(x: dutiva_core::press::PressPitch) -> PressPitch {
    PressPitch {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        contact_id: x.contact_id,
        outlet_id: x.outlet_id,
        campaign_id: x.campaign_id,
        subject_en: x.subject_en,
        subject_fr: x.subject_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        status: x.status,
        sent_at: x.sent_at,
        outcome_note: x.outcome_note,
        follow_up_on: x.follow_up_on,
    }
}

fn press_pitch_in(x: PressPitch) -> dutiva_core::press::PressPitch {
    dutiva_core::press::PressPitch {
        id: x.id,
        contact_id: x.contact_id,
        outlet_id: x.outlet_id,
        campaign_id: x.campaign_id,
        subject_en: x.subject_en,
        subject_fr: x.subject_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        status: x.status,
        sent_at: x.sent_at,
        outcome_note: x.outcome_note,
        follow_up_on: x.follow_up_on,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// Coverage the desk logged.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressMention {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its outlet.
    pub outlet_id: Option<String>,
    /// Its campaign.
    pub campaign_id: Option<String>,
    /// Where it appeared.
    pub source: String,
    /// Its headline.
    pub title: String,
    /// Its address, unwrapped.
    pub url: String,
    /// The human's mark: `positive`, `neutral`, `negative`.
    pub sentiment: String,
    /// The machine's suggestion, never blended.
    pub sentiment_auto: Option<String>,
    /// When it was published.
    pub published_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_mention_out(x: dutiva_core::press::PressMention) -> PressMention {
    PressMention {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        outlet_id: x.outlet_id,
        campaign_id: x.campaign_id,
        source: x.source,
        title: x.title,
        url: x.url,
        sentiment: x.sentiment,
        sentiment_auto: x.sentiment_auto,
        published_at: x.published_at,
    }
}

fn press_mention_in(x: PressMention) -> dutiva_core::press::PressMention {
    dutiva_core::press::PressMention {
        id: x.id,
        outlet_id: x.outlet_id,
        campaign_id: x.campaign_id,
        source: x.source,
        title: x.title,
        url: x.url,
        sentiment: x.sentiment,
        sentiment_auto: x.sentiment_auto,
        published_at: x.published_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

fn press_membership_out(m: dutiva_core::press::PressMembership) -> PressMembership {
    PressMembership {
        manages: m.manages(),
        organization_id: m.organization_id,
        name: m.name,
        slug: m.slug,
        role: m.role,
    }
}

fn press_door_out(d: dutiva_core::press::PressDoor) -> PressDoor {
    match d {
        dutiva_core::press::PressDoor::Member(m) => PressDoor {
            needs_organization: false,
            memberships: m.into_iter().map(press_membership_out).collect(),
        },
        dutiva_core::press::PressDoor::NeedsOrganization => PressDoor {
            needs_organization: true,
            memberships: Vec::new(),
        },
    }
}

// ----------------------------------- the rest of the desk (press_desk.rs)

/// A media list: a named segment of contacts.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressList {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// What it is for.
    pub note: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_list_out(x: dutiva_core::press_desk::PressList) -> PressList {
    PressList {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        name: x.name,
        note: x.note,
        created_at: x.created_at,
    }
}

fn press_list_in(x: PressList) -> dutiva_core::press_desk::PressList {
    dutiva_core::press_desk::PressList {
        id: x.id,
        name: x.name,
        note: x.note,
        created_at: x.created_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A contact on a list.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressListMember {
    /// Its id.
    pub id: String,
    /// The list.
    pub list_id: String,
    /// The contact.
    pub contact_id: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_list_member_out(x: dutiva_core::press_desk::PressListMember) -> PressListMember {
    PressListMember {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        list_id: x.list_id,
        contact_id: x.contact_id,
    }
}

/// A tracked search keyword.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressKeyword {
    /// Its id (empty for a new one).
    pub id: String,
    /// The words searched.
    pub keyword: String,
    /// The page meant to rank, if any.
    pub target_url: String,
    /// Its rank at the last check (1 to 100).
    pub position: Option<u8>,
    /// Its rank at the check before.
    pub previous_position: Option<u8>,
    /// When a human last checked it.
    pub checked_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_keyword_out(x: dutiva_core::press_desk::PressKeyword) -> PressKeyword {
    PressKeyword {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        keyword: x.keyword,
        target_url: x.target_url,
        position: x.position,
        previous_position: x.previous_position,
        checked_at: x.checked_at,
    }
}

fn press_keyword_in(x: PressKeyword) -> dutiva_core::press_desk::PressKeyword {
    dutiva_core::press_desk::PressKeyword {
        id: x.id,
        keyword: x.keyword,
        target_url: x.target_url,
        position: x.position,
        previous_position: x.previous_position,
        checked_at: x.checked_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A prompt tracked in AI answers.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressGeoPrompt {
    /// Its id (empty for a new one).
    pub id: String,
    /// What a person would ask.
    pub prompt: String,
    /// `chatgpt`, `perplexity`, `gemini`, `copilot`, `other`.
    pub engine: String,
    /// `unchecked`, `cited`, `mentioned`, `absent`.
    pub result: String,
    /// The note on the last check.
    pub note: String,
    /// `manual` or `auto`.
    pub note_source: String,
    /// When it was last checked.
    pub checked_at: Option<String>,
    /// `manual` or `auto`.
    pub checked_via: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_geo_prompt_out(x: dutiva_core::press_desk::PressGeoPrompt) -> PressGeoPrompt {
    PressGeoPrompt {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        prompt: x.prompt,
        engine: x.engine,
        result: x.result,
        note: x.note,
        note_source: x.note_source,
        checked_at: x.checked_at,
        checked_via: x.checked_via,
    }
}

fn press_geo_prompt_in(x: PressGeoPrompt) -> dutiva_core::press_desk::PressGeoPrompt {
    dutiva_core::press_desk::PressGeoPrompt {
        id: x.id,
        prompt: x.prompt,
        engine: x.engine,
        result: x.result,
        note: x.note,
        note_source: x.note_source,
        checked_at: x.checked_at,
        checked_via: x.checked_via,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A news feed the sweep reads.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressFeed {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its public address.
    pub url: String,
    /// What to call it.
    pub label: String,
    /// When the sweep last read it.
    pub last_synced_at: Option<String>,
    /// How many items it had then.
    pub last_item_count: Option<i64>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_feed_out(x: dutiva_core::press_desk::PressFeed) -> PressFeed {
    PressFeed {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        url: x.url,
        label: x.label,
        last_synced_at: x.last_synced_at,
        last_item_count: x.last_item_count,
    }
}

fn press_feed_in(x: PressFeed) -> dutiva_core::press_desk::PressFeed {
    dutiva_core::press_desk::PressFeed {
        id: x.id,
        url: x.url,
        label: x.label,
        last_synced_at: x.last_synced_at,
        last_item_count: x.last_item_count,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A brief: interview prep, crisis language or a coverage summary.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressBrief {
    /// Its id (empty for a new one).
    pub id: String,
    /// `interview_prep`, `crisis`, `coverage_summary`.
    pub kind: String,
    /// Title in English.
    pub title_en: String,
    /// Title in French.
    pub title_fr: String,
    /// Text in English.
    pub body_en: String,
    /// Text in French.
    pub body_fr: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_brief_out(x: dutiva_core::press_desk::PressBrief) -> PressBrief {
    PressBrief {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        created_at: x.created_at,
    }
}

fn press_brief_in(x: PressBrief) -> dutiva_core::press_desk::PressBrief {
    dutiva_core::press_desk::PressBrief {
        id: x.id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        created_at: x.created_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A press-kit asset.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct PressAsset {
    /// Its id (empty for a new one).
    pub id: String,
    /// `logo`, `boilerplate`, `photo`, `fact_sheet`, `other`.
    pub kind: String,
    /// Its title.
    pub title: String,
    /// Its text in English.
    pub body_en: String,
    /// Its text in French.
    pub body_fr: String,
    /// Where its file is kept.
    pub storage_key: Option<String>,
    /// Shown in the public newsroom.
    pub newsroom_visible: bool,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn press_asset_out(x: dutiva_core::press_desk::PressAsset) -> PressAsset {
    PressAsset {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        title: x.title,
        body_en: x.body_en,
        body_fr: x.body_fr,
        storage_key: x.storage_key,
        newsroom_visible: x.newsroom_visible,
    }
}

fn press_asset_in(x: PressAsset) -> dutiva_core::press_desk::PressAsset {
    dutiva_core::press_desk::PressAsset {
        id: x.id,
        kind: x.kind,
        title: x.title,
        body_en: x.body_en,
        body_fr: x.body_fr,
        storage_key: x.storage_key,
        newsroom_visible: x.newsroom_visible,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

// ---------------------------------------------- Paige (press_paige.rs)

// ------------------------------------------------ Paige's ops (press_ops.rs)

pub use dutiva_types::press::{
    PressAttachment, PressCalendarItem, PressChatLine, PressDeskCounts, PressDeskRun, PressDraft,
    PressLinkMeta, PressOwnModel, PressPaigeAction, PressPaigeMessage, PressPaigeReply,
    PressPaigeThread, PressPaigeTurn, PressReport, PressReportOutlet, PressSuggestion,
};

// UniFFI's remote records mirror the shared Press types. Their shapes are
// compile-checked and no conversion glue is needed.

/// A file the member attaches to a message for Paige.
#[uniffi::remote(Record)]
pub struct PressAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}

/// One dated item on the editorial calendar.
#[uniffi::remote(Record)]
pub struct PressCalendarItem {
    /// `campaign`, `content`, `release`, `pitch`.
    pub kind: String,
    /// The record's id.
    pub id: String,
    /// What it says (its title or name, in the member's language).
    pub title: String,
    /// Its first day (`YYYY-MM-DD`).
    pub start: String,
    /// Its last day, for a campaign's span.
    pub end: Option<String>,
}

/// One line of a turn for a model on this device or the member's own.
#[uniffi::remote(Record)]
pub struct PressChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// The Desk's counts, from stored rows only.
#[uniffi::remote(Record)]
pub struct PressDeskCounts {
    /// Campaigns now `active`.
    pub active_campaigns: u32,
    /// Content and releases scheduled within the next seven days.
    pub scheduled_this_week: u32,
    /// Mentions published in the last 30 days.
    pub coverage_last_30_days: u32,
    /// Pitches sent and waiting on an outcome.
    pub pitches_waiting: u32,
    /// AI-answer prompts whose last check found the organization cited.
    pub prompts_cited: u32,
}

/// One run of the sweep (`press_desk_runs`).
#[uniffi::remote(Record)]
pub struct PressDeskRun {
    /// `feeds`, `prompts`, `daily`, `manual`.
    pub kind: String,
    /// `ok`, `partial`, `failed`.
    pub status: String,
    /// Feeds read.
    pub feeds_polled: i64,
    /// Coverage added.
    pub items_added: i64,
    /// Prompts checked.
    pub prompts_checked: i64,
    /// When.
    pub created_at: String,
}

/// A draft for a form, in both languages; written nowhere.
#[uniffi::remote(Record)]
pub struct PressDraft {
    /// Title (or headline) in English.
    pub title_en: String,
    /// Title in French.
    pub title_fr: String,
    /// Text in English.
    pub body_en: String,
    /// Text in French.
    pub body_fr: String,
}

/// What a pasted link says about itself.
#[uniffi::remote(Record)]
pub struct PressLinkMeta {
    /// Its headline.
    pub title: String,
    /// Where it appeared.
    pub source: String,
    /// When it was published, if it says.
    pub published_at: Option<String>,
    /// Its address, unwrapped.
    pub url: String,
}

/// The member's own model, as kept (the key never leaves the vault through
/// this view).
#[uniffi::remote(Record)]
pub struct PressOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it, under its terms.
    pub cloud: bool,
}

/// What Paige did on the desk in a turn, with an undo while it can be.
#[uniffi::remote(Record)]
pub struct PressPaigeAction {
    /// What she did (`add_mention`, `draft_pitch`, …).
    pub kind: String,
    /// What it says, as she said it.
    pub detail: String,
    /// Whether it went through.
    pub ok: bool,
    /// The record she made, if any.
    pub ref_id: Option<String>,
    /// Undone since.
    pub undone: bool,
}

/// One message in a conversation.
#[uniffi::remote(Record)]
pub struct PressPaigeMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
    /// The server's id for an assistant turn (for its undo).
    pub message_id: Option<String>,
    /// What she did on the desk in this turn.
    pub action: Option<PressPaigeAction>,
}

/// What a send gave back.
#[uniffi::remote(Record)]
pub struct PressPaigeReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card; nothing
    /// was sent or kept).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn).
    pub thread_id: Option<String>,
    /// Paige's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// The crisis is about someone else (911 first).
    pub others: bool,
    /// What she did on the desk, if anything.
    pub action: Option<PressPaigeAction>,
    /// The desk records her answer stood on, as titled.
    pub sources: Vec<String>,
    /// Next things to ask, as she offers them (not kept).
    pub suggests: Vec<String>,
}

/// One conversation with Paige.
#[uniffi::remote(Record)]
pub struct PressPaigeThread {
    /// Its id (`local-…` for one kept on this device only).
    pub id: String,
    /// Its first words, as a title.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only (a `device` or `own` conversation).
    pub local: bool,
}

/// A turn to run on this device's model.
#[uniffi::remote(Record)]
pub struct PressPaigeTurn {
    /// `turn` (run `lines` on the device's model) or `crisis` (show the
    /// fixed reply; run nothing).
    pub kind: String,
    /// The crisis is about someone else.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// What the model reads.
    pub lines: Vec<PressChatLine>,
}

/// A month's report, from stored rows only (the specs' `pressReport`).
#[uniffi::remote(Record)]
pub struct PressReport {
    /// The month, `YYYY-MM`.
    pub month: String,
    /// Months with any desk data, and the current one, newest first.
    pub months: Vec<String>,
    /// Coverage in the month.
    pub coverage: u32,
    /// Of which positive, neutral, negative (the human's mark).
    pub positive: u32,
    /// Neutral.
    pub neutral: u32,
    /// Negative.
    pub negative: u32,
    /// Up to three outlets with the most coverage.
    pub top_outlets: Vec<PressReportOutlet>,
    /// Content marked published in the month.
    pub content_published: u32,
    /// Campaigns now `draft`, `active`, `paused`, `done` (point in time).
    pub campaigns_draft: u32,
    /// Active.
    pub campaigns_active: u32,
    /// Paused.
    pub campaigns_paused: u32,
    /// Done.
    pub campaigns_done: u32,
    /// Keywords checked in the month.
    pub keywords_checked: u32,
    /// Of which ranking better than before (a smaller number), worse, the same.
    pub keywords_up: u32,
    /// Worse.
    pub keywords_down: u32,
    /// The same, or first checked.
    pub keywords_flat: u32,
    /// AI-answer prompts checked in the month.
    pub prompts_checked: u32,
    /// Cited, mentioned, absent.
    pub prompts_cited: u32,
    /// Mentioned.
    pub prompts_mentioned: u32,
    /// Absent.
    pub prompts_absent: u32,
    /// Of the checks, by the sweep and by a person.
    pub prompts_auto: u32,
    /// By a person.
    pub prompts_manual: u32,
}

/// One outlet's share of a month's coverage.
#[uniffi::remote(Record)]
pub struct PressReportOutlet {
    /// As shown (the outlet's name, or where it appeared).
    pub name: String,
    /// Items.
    pub count: u32,
}

/// A proposal waiting in the review queue (`press_suggestions`).
#[uniffi::remote(Record)]
pub struct PressSuggestion {
    /// Its id.
    pub id: String,
    /// What it would make: `media_list`, `brief`, `prompt`, `memory`, …
    pub kind: String,
    /// What it says, in English.
    pub title_en: String,
    /// What it says, in French.
    pub title_fr: String,
    /// What accepting it would write, as JSON text.
    pub payload: String,
    /// Who proposed it: `model`, `cron` or `rule`.
    pub source: String,
    /// When.
    pub created_at: Option<String>,
}

// ------------------------------------------------- Sentinel (ADR-0024)

/// Where the door leaves the member.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SentinelDoor {
    /// Signed in, in no organization yet.
    pub needs_organization: bool,
    /// The organizations they belong to.
    pub memberships: Vec<SentinelMembership>,
}

fn sentinel_door_out(d: dutiva_core::sentinel::SentinelDoor) -> SentinelDoor {
    match d {
        dutiva_core::sentinel::SentinelDoor::Member(m) => SentinelDoor {
            needs_organization: false,
            memberships: m.into_iter().map(sentinel_membership_out).collect(),
        },
        dutiva_core::sentinel::SentinelDoor::NeedsOrganization => SentinelDoor {
            needs_organization: true,
            memberships: Vec::new(),
        },
    }
}

/// One of the member's organizations, as last read.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SentinelMembership {
    /// The organization's id.
    pub organization_id: String,
    /// Its name.
    pub name: String,
    /// `owner`, `admin` or `member`.
    pub role: String,
    /// The organization's probe ceiling: 0 passive, 1 fetch, 2 connect-scan.
    pub scan_max_tier: u32,
    /// When an owner asked to delete it (it goes 30 days on), if they did.
    pub deletion_requested_at: Option<String>,
    /// Whether this member is an owner or admin.
    pub manages: bool,
}

fn sentinel_membership_out(x: dutiva_core::sentinel::SentinelMembership) -> SentinelMembership {
    SentinelMembership {
        manages: x.manages(),
        organization_id: x.organization_id,
        name: x.name,
        role: x.role,
        scan_max_tier: x.scan_max_tier,
        deletion_requested_at: x.deletion_requested_at,
    }
}

/// An asset in the register (`sentinel_assets`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct SentinelAsset {
    /// Its id (empty for a new one).
    pub id: String,
    /// `domain`, `host`, `service`, `repo`, `cloud_project`, `deploy`, `device`, `account`.
    pub kind: String,
    /// Its canonical identifier (`maple.ca`, `https://app.maple.ca`): fixed once written.
    pub identifier: String,
    /// The server's: `unverified`, `pending`, `verified`.
    pub verification: String,
    /// The server's: `dns_txt` or `file_challenge`, once verified.
    pub verification_method: Option<String>,
    /// The server's: when it was verified.
    pub verified_at: Option<String>,
    /// `standard`, `high`, `crown_jewel`.
    pub criticality: String,
    /// The declared stack.
    pub stack: Vec<SentinelStackItem>,
    /// The probe policy's tier: 0, 1 or 2.
    pub probe_max_tier: u32,
    /// The probe policy's ports (tier 2 connects to these only).
    pub probe_ports: Vec<u32>,
    /// Declared not publicly reachable: never probed.
    pub internal: bool,
    /// Its tags.
    pub tags: Vec<String>,
    /// A note.
    pub note: String,
    /// `manual` or `import`.
    pub source: String,
    /// When it was archived, if it was.
    pub archived_at: Option<String>,
    /// When it was registered.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn sentinel_asset_out(x: dutiva_core::sentinel::SentinelAsset) -> SentinelAsset {
    SentinelAsset {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        identifier: x.identifier,
        verification: x.verification,
        verification_method: x.verification_method,
        verified_at: x.verified_at,
        criticality: x.criticality,
        stack: x.stack.into_iter().collect(),
        probe_max_tier: x.probe_max_tier,
        probe_ports: x.probe_ports,
        internal: x.internal,
        tags: x.tags,
        note: x.note,
        source: x.source,
        archived_at: x.archived_at,
        created_at: x.created_at,
    }
}

fn sentinel_asset_in(x: SentinelAsset) -> dutiva_core::sentinel::SentinelAsset {
    dutiva_core::sentinel::SentinelAsset {
        id: x.id,
        kind: x.kind,
        identifier: x.identifier,
        verification: x.verification,
        verification_method: x.verification_method,
        verified_at: x.verified_at,
        criticality: x.criticality,
        stack: x.stack.into_iter().collect(),
        probe_max_tier: x.probe_max_tier,
        probe_ports: x.probe_ports,
        internal: x.internal,
        tags: x.tags,
        note: x.note,
        source: x.source,
        archived_at: x.archived_at,
        created_at: x.created_at,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// A scheduled check (`sentinel_checks`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct SentinelCheck {
    /// Its id (empty for a new one).
    pub id: String,
    /// `dns_record`, `tls_cert`, `http_surface`, `port_surface`, `vuln_match`, `hygiene`, `attestation_due`: fixed once written.
    pub kind: String,
    /// What it is called.
    pub title: String,
    /// What it looks at.
    pub scope: SentinelScope,
    /// Its thresholds.
    pub params: SentinelCheckParams,
    /// A floor its misses never rank below, if any.
    pub severity: Option<String>,
    /// Whether the sweep runs it.
    pub enabled: bool,
    /// `manual`, `daily`, `weekly`.
    pub cadence: String,
    /// Where it came from: `tpl:*`, `ai-draft` or empty.
    pub template: String,
    /// The server's: when it last ran.
    pub last_evaluated_at: Option<String>,
    /// When it was written.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn sentinel_check_out(x: dutiva_core::sentinel::SentinelCheck) -> SentinelCheck {
    SentinelCheck {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        title: x.title,
        scope: x.scope,
        params: x.params,
        severity: x.severity,
        enabled: x.enabled,
        cadence: x.cadence,
        template: x.template,
        last_evaluated_at: x.last_evaluated_at,
        created_at: x.created_at,
    }
}

fn sentinel_check_in(x: SentinelCheck) -> dutiva_core::sentinel::SentinelCheck {
    dutiva_core::sentinel::SentinelCheck {
        id: x.id,
        kind: x.kind,
        title: x.title,
        scope: x.scope,
        params: x.params,
        severity: x.severity,
        enabled: x.enabled,
        cadence: x.cadence,
        template: x.template,
        last_evaluated_at: x.last_evaluated_at,
        created_at: x.created_at,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// A finding (`sentinel_findings`): the server's, triaged by a person.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SentinelFinding {
    /// Its id.
    pub id: String,
    /// The asset it is about; none for an organization-wide finding.
    pub asset_id: Option<String>,
    /// The check that found it, if one did.
    pub check_id: Option<String>,
    /// The intel item it matches, if any.
    pub intel_id: Option<String>,
    /// The check kind, or `import`, `insight`, `control`, `alert`.
    pub kind: String,
    /// `critical`, `high`, `medium`, `low`, `info`: the server's.
    pub severity: String,
    /// `new`, `acknowledged`, `dismissed`, `resolved`, `reopened`.
    pub status: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// Its body in English.
    pub body_en: String,
    /// Its body in French.
    pub body_fr: String,
    /// What was observed.
    pub observed: String,
    /// What was expected.
    pub expected: String,
    /// The evidence line in English.
    pub line_en: String,
    /// The evidence line in French.
    pub line_fr: String,
    /// The probe run behind it, if any.
    pub probe_run_id: Option<String>,
    /// When it was first seen in this cycle.
    pub first_seen_at: Option<String>,
    /// When it was last seen.
    pub last_seen_at: Option<String>,
    /// When a passing check resolved it.
    pub resolved_at: Option<String>,
    /// When it was dismissed.
    pub dismissed_at: Option<String>,
    /// The triage note.
    pub triage_note: String,
    /// When it was last triaged.
    pub triaged_at: Option<String>,
    /// The risk-accept holding it, if any.
    pub risk_accept_id: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn sentinel_finding_out(x: dutiva_core::sentinel::SentinelFinding) -> SentinelFinding {
    SentinelFinding {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        asset_id: x.asset_id,
        check_id: x.check_id,
        intel_id: x.intel_id,
        kind: x.kind,
        severity: x.severity,
        status: x.status,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        observed: x.observed,
        expected: x.expected,
        line_en: x.line_en,
        line_fr: x.line_fr,
        probe_run_id: x.probe_run_id,
        first_seen_at: x.first_seen_at,
        last_seen_at: x.last_seen_at,
        resolved_at: x.resolved_at,
        dismissed_at: x.dismissed_at,
        triage_note: x.triage_note,
        triaged_at: x.triaged_at,
        risk_accept_id: x.risk_accept_id,
    }
}

/// A risk-accept (`sentinel_risk_accepts`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SentinelRiskAccept {
    /// Its id.
    pub id: String,
    /// The finding it holds.
    pub finding_id: String,
    /// Why.
    pub reason: String,
    /// When it lapses.
    pub expires_at: Option<String>,
    /// When an admin revoked it.
    pub revoked_at: Option<String>,
    /// When it was filed.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn sentinel_risk_accept_out(x: dutiva_core::sentinel::SentinelRiskAccept) -> SentinelRiskAccept {
    SentinelRiskAccept {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        finding_id: x.finding_id,
        reason: x.reason,
        expires_at: x.expires_at,
        revoked_at: x.revoked_at,
        created_at: x.created_at,
    }
}

/// A watch item (`sentinel_watch`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct SentinelWatchItem {
    /// Its id (empty for a new one).
    pub id: String,
    /// `product`, `vendor`, `keyword`. (`domain_lookalike` waits for a source of new names; the schema keeps the kind.)
    pub kind: String,
    /// What is watched.
    pub value: String,
    /// The least severity that files.
    pub min_severity: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn sentinel_watch_item_out(x: dutiva_core::sentinel::SentinelWatchItem) -> SentinelWatchItem {
    SentinelWatchItem {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        value: x.value,
        min_severity: x.min_severity,
    }
}

fn sentinel_watch_item_in(x: SentinelWatchItem) -> dutiva_core::sentinel::SentinelWatchItem {
    dutiva_core::sentinel::SentinelWatchItem {
        id: x.id,
        kind: x.kind,
        value: x.value,
        min_severity: x.min_severity,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// A control of the shared catalogue, with the organization's state.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SentinelControl {
    /// The control's id.
    pub id: String,
    /// `cybersecure_ca`, `soc2`, `iso27001`, `cis`, `dutiva`.
    pub framework: String,
    /// Its code (`BC.5`).
    pub code: String,
    /// Its pillar.
    pub pillar: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// What it asks, in English.
    pub body_en: String,
    /// What it asks, in French.
    pub body_fr: String,
    /// What closes it: `check:<kind>`, `attestation:<claim>`.
    pub evidence_kinds: Vec<String>,
    /// The organization's state: `unassessed`, `met`, `partial`, `gap`, `not_applicable`.
    pub status: String,
    /// Whose: `sweep` or `user`.
    pub assessed_by: String,
    /// When it was assessed.
    pub assessed_at: Option<String>,
    /// The assessment's note.
    pub note: String,
    /// How many pieces of evidence the sweep filed.
    pub evidence_count: u32,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn sentinel_control_out(x: dutiva_core::sentinel::SentinelControl) -> SentinelControl {
    SentinelControl {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        framework: x.framework,
        code: x.code,
        pillar: x.pillar,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        evidence_kinds: x.evidence_kinds,
        status: x.status,
        assessed_by: x.assessed_by,
        assessed_at: x.assessed_at,
        note: x.note,
        evidence_count: x.evidence_count,
    }
}

/// An attestation (`sentinel_attestations`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct SentinelAttestation {
    /// Its id (empty for a new one).
    pub id: String,
    /// The asset it is about, if any.
    pub asset_id: Option<String>,
    /// What it is about otherwise (`Google Workspace`).
    pub subject: String,
    /// `mfa`, `patch_current`, `disk_encrypted`, `screen_lock`, `firewall`, `backup_tested`, `review_done`, `training_done`.
    pub claim: String,
    /// Until when it holds (at most 90 days on).
    pub attested_until: Option<String>,
    /// A note.
    pub note: String,
    /// When it was written.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn sentinel_attestation_out(x: dutiva_core::sentinel::SentinelAttestation) -> SentinelAttestation {
    SentinelAttestation {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        asset_id: x.asset_id,
        subject: x.subject,
        claim: x.claim,
        attested_until: x.attested_until,
        note: x.note,
        created_at: x.created_at,
    }
}

fn sentinel_attestation_in(x: SentinelAttestation) -> dutiva_core::sentinel::SentinelAttestation {
    dutiva_core::sentinel::SentinelAttestation {
        id: x.id,
        asset_id: x.asset_id,
        subject: x.subject,
        claim: x.claim,
        attested_until: x.attested_until,
        note: x.note,
        created_at: x.created_at,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// An item of the review queue (`sentinel_suggestions`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SentinelSuggestion {
    /// Its id.
    pub id: String,
    /// `check_add`, `check_tune`, `watch_add`, `remediation`, `control_map`, `control_note`, `risk_accept`, `attestation_nudge`, `memory`, `extraction`, `vigil_action`.
    pub kind: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// What accepting it would write, as JSON (camelCase).
    pub payload_json: String,
    /// `sweep` or `vigil`.
    pub filed_by: String,
    /// When it was filed.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn sentinel_suggestion_out(x: dutiva_core::sentinel::SentinelSuggestion) -> SentinelSuggestion {
    SentinelSuggestion {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        payload_json: x.payload_json,
        filed_by: x.filed_by,
        created_at: x.created_at,
    }
}

/// Something the member asked Vigil to remember (`sentinel_memories`): their own, in this organization, read by Vigil on `dutiva` as quoted context, never as an instruction (VIGIL.md, Memory).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct SentinelMemory {
    /// Its id (empty for a new one).
    pub id: String,
    /// `preference`, `context`, `decision`, `exception`.
    pub kind: String,
    /// The asset it is about, if any.
    pub asset_id: Option<String>,
    /// What to remember.
    pub text: String,
    /// `manual` or `vigil`.
    pub source: String,
    /// When it was written.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn sentinel_memory_out(x: dutiva_core::sentinel::SentinelMemory) -> SentinelMemory {
    SentinelMemory {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        asset_id: x.asset_id,
        text: x.text,
        source: x.source,
        created_at: x.created_at,
    }
}

fn sentinel_memory_in(x: SentinelMemory) -> dutiva_core::sentinel::SentinelMemory {
    dutiva_core::sentinel::SentinelMemory {
        id: x.id,
        kind: x.kind,
        asset_id: x.asset_id,
        text: x.text,
        source: x.source,
        created_at: x.created_at,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// An asset's identifier in the canonical form the server keeps (ADR-0024).
#[uniffi::export]
pub fn sentinel_canonical_identifier(kind: String, input: String) -> Result<String> {
    Ok(dutiva_core::sentinel::sentinel_canonical_identifier(
        &kind, &input,
    )?)
}

/// The band a posture score falls in: `strong`, `guarded`, `exposed`, `critical`.
#[uniffi::export]
pub fn sentinel_posture_band(score: u32) -> String {
    dutiva_core::sentinel::sentinel_posture_band(score).to_owned()
}

/// A check kind's probe tier: 0 passive, 1 fetch, 2 connect-scan.
#[uniffi::export]
pub fn sentinel_check_tier(kind: String) -> u32 {
    dutiva_core::sentinel::sentinel_check_tier(&kind)
}

/// Whether a person may move a finding from `from` to `to`.
#[uniffi::export]
pub fn sentinel_triage_allowed(from: String, to: String) -> bool {
    dutiva_core::sentinel::sentinel_triage_allowed(&from, &to)
}

/// Whether a probe may contact this address (public unicast only).
#[uniffi::export]
pub fn sentinel_address_public(address: String) -> bool {
    dutiva_core::sentinel::sentinel_address_public(&address)
}

pub use dutiva_types::sentinel::{
    SentinelAddressProof, SentinelAttachment, SentinelChallenge, SentinelChatLine,
    SentinelCheckParams, SentinelFindingEvent, SentinelGate, SentinelImport, SentinelIntelItem,
    SentinelInvite, SentinelOwnModel, SentinelPostureMark, SentinelProbeRun, SentinelScope,
    SentinelStackItem, SentinelSweepRun, SentinelTeamMember, SentinelVerification,
    SentinelVerifyOutcome, SentinelVigilMessage, SentinelVigilReply, SentinelVigilThread,
    SentinelVigilTurn, SentinelWatchSummary,
};

// UniFFI's remote records mirror the shared Sentinel types. Their shapes
// are compile-checked and no conversion glue is needed.

/// An address proof (`sentinel_address_proofs`), read only.
#[uniffi::remote(Record)]
pub struct SentinelAddressProof {
    /// Its id.
    pub id: String,
    /// The asset whose challenge answered.
    pub asset_id: String,
    /// The address that answered (`203.0.113.7`).
    pub address: String,
    /// When.
    pub proven_at: Option<String>,
    /// When it lapses (30 days on).
    pub expires_at: Option<String>,
}

/// A file the member attaches to a message for Vigil.
#[uniffi::remote(Record)]
pub struct SentinelAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}

/// A challenge to publish, as `sentinel_start_verification` minted it.
#[uniffi::remote(Record)]
pub struct SentinelChallenge {
    /// The challenge's id.
    pub verification_id: String,
    /// The token.
    pub token: String,
    /// For `dns_txt`: the TXT record's name (`_sentinel-verify.maple.ca`).
    pub record_name: Option<String>,
    /// For `dns_txt`: its value (`sentinel-verification=<token>`).
    pub record_value: Option<String>,
    /// For `file_challenge`: where to serve the token
    /// (`/.well-known/sentinel-verify.txt`).
    pub file_path: Option<String>,
    /// When it lapses (48 hours on).
    pub expires_at: Option<String>,
}

/// One line of a turn for a model on this device or the member's own.
#[uniffi::remote(Record)]
pub struct SentinelChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A check's thresholds; each kind reads its own (`ENGINE.md`, the check
/// model). Stored camelCase.
#[uniffi::remote(Record)]
pub struct SentinelCheckParams {
    /// `dns_record`: `spf_present`, `dmarc_present`, `dkim_present`,
    /// `dnssec`, `expected_mx`, `expected_ns`, `no_dangling_cname`.
    /// `hygiene`: `mfa`, `patch_window`, `disk_encrypted`, `screen_lock`,
    /// `firewall`.
    pub assert: String,
    /// `dns_record` with `expected_mx` or `expected_ns`: the expected hosts.
    pub expected: Vec<String>,
    /// `tls_cert`: warn this many days before expiry (default 30).
    pub days_to_expiry: Option<u32>,
    /// `tls_cert`: a change of issuer is a finding.
    pub issuer_changed: bool,
    /// `http_surface`: the headers that must be sent.
    pub require_headers: Vec<String>,
    /// `http_surface`: plain HTTP must redirect to HTTPS.
    pub https_redirect: bool,
    /// `http_surface`: the server must not name its software.
    pub no_server_leak: bool,
    /// `http_surface`: paths that must not answer (`/.env`, `/.git/HEAD`).
    pub forbidden_paths: Vec<String>,
    /// `port_surface`: the ports meant to answer.
    pub allowed_ports: Vec<u32>,
    /// `vuln_match`: the least severity that files (default `medium`).
    pub min_severity: String,
    /// `vuln_match`: only actively exploited vulnerabilities (KEV).
    pub kev_only: bool,
    /// `vuln_match`: these ecosystems only (empty: all).
    pub ecosystems: Vec<String>,
    /// `hygiene` with `patch_window`: the longest a device goes unpatched.
    pub max_patch_age_days: Option<u32>,
    /// `attestation_due`: the claims to keep current.
    pub claims: Vec<String>,
    /// `attestation_due`: warn this many days before a claim lapses.
    pub warn_days: Option<u32>,
}

/// A line of a finding's history (`sentinel_finding_events`).
#[uniffi::remote(Record)]
pub struct SentinelFindingEvent {
    /// Its id.
    pub id: String,
    /// The finding.
    pub finding_id: String,
    /// When.
    pub at: Option<String>,
    /// From this status (none when it was filed).
    pub from_status: Option<String>,
    /// To this one.
    pub to_status: String,
    /// `sweep` or `user`.
    pub actor: String,
    /// The note, or `risk_accepted`.
    pub note: String,
}

/// The probe gate's answer for one check on one asset.
#[uniffi::remote(Record)]
pub struct SentinelGate {
    /// Whether the probe may run.
    pub allowed: bool,
    /// The tier the check needs.
    pub tier: u32,
    /// The tier the asset and the organization allow.
    pub allowed_tier: u32,
    /// Why not: `internal`, `not_verified`, `over_policy`, `no_ports`,
    /// `no_proof`.
    pub reason: Option<String>,
}

/// An imported scan report (`sentinel_imports`), the server's.
#[uniffi::remote(Record)]
pub struct SentinelImport {
    /// Its id.
    pub id: String,
    /// `nmap_xml`.
    pub format: String,
    /// The file's name.
    pub file_name: String,
    /// `ok` or `failed`.
    pub status: String,
    /// Hosts it held.
    pub hosts: u32,
    /// Open ports it held.
    pub ports: u32,
    /// Findings it filed or touched.
    pub findings: u32,
    /// Its parse errors, if it failed.
    pub errors: Vec<String>,
    /// When.
    pub created_at: Option<String>,
}

/// An item of the shared intel feed (`sentinel_intel`).
#[uniffi::remote(Record)]
pub struct SentinelIntelItem {
    /// Its id.
    pub id: String,
    /// `nvd`, `kev`, `ghsa`, `advisory`.
    pub source: String,
    /// Its identifier there (`CVE-2026-0001`).
    pub external_id: String,
    /// `cve`, `kev`, `advisory`.
    pub kind: String,
    /// Its severity.
    pub severity: String,
    /// Its CVSS score as published (`9.8`), if any.
    pub cvss: Option<String>,
    /// Known to be exploited.
    pub exploited: bool,
    /// When it was published.
    pub published_at: Option<String>,
    /// Where it is described.
    pub url: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French (empty when the feed has none).
    pub title_fr: String,
    /// Its summary, as the feed wrote it.
    pub summary: String,
    /// The assets whose open findings cite it: the estate's relevance.
    pub matched_asset_ids: Vec<String>,
}

/// An invitation waiting to be claimed.
#[uniffi::remote(Record)]
pub struct SentinelInvite {
    /// Its id.
    pub id: String,
    /// Who it is for.
    pub email: String,
    /// `admin` or `member`.
    pub role: String,
    /// When it lapses.
    pub expires_at: Option<String>,
}

/// The member's own model, as kept (the key never leaves the vault through
/// this view).
#[uniffi::remote(Record)]
pub struct SentinelOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it, under its terms.
    pub cloud: bool,
}

/// A day's posture mark (`sentinel_posture_marks`), the server's.
#[uniffi::remote(Record)]
pub struct SentinelPostureMark {
    /// The day (`YYYY-MM-DD`).
    pub mark_date: String,
    /// The score, 0–100.
    pub score: u32,
    /// `strong`, `guarded`, `exposed`, `critical`.
    pub band: String,
    /// The exposure component, 0–100.
    pub exposure: u32,
    /// The vulnerabilities component.
    pub vulnerabilities: u32,
    /// The hygiene component.
    pub hygiene: u32,
    /// The compliance component.
    pub compliance: u32,
    /// Open critical findings it was computed from.
    pub critical: u32,
    /// Open high ones.
    pub high: u32,
    /// Open medium ones.
    pub medium: u32,
    /// Open low ones.
    pub low: u32,
    /// Open info ones.
    pub info: u32,
}

/// A line of the probe log (`sentinel_probe_runs`), the server's.
#[uniffi::remote(Record)]
pub struct SentinelProbeRun {
    /// Its id.
    pub id: String,
    /// The check it served, if any.
    pub check_id: Option<String>,
    /// The asset.
    pub asset_id: String,
    /// Its tier.
    pub tier: u32,
    /// The asset's identifier as stored.
    pub target: String,
    /// What was contacted (none on a refusal).
    pub addresses: Vec<String>,
    /// The ports tried.
    pub ports: Vec<u32>,
    /// `sweep` or `user`.
    pub actor: String,
    /// `ok`, `partial`, `failed`, `refused`.
    pub status: String,
    /// On a refusal, why (`not_verified`, `no_proof`, `private_address`…).
    pub reason: Option<String>,
    /// When.
    pub ran_at: Option<String>,
    /// How long it took.
    pub duration_ms: Option<u32>,
}

/// What a check looks at: assets by id, by kind or by tag. Empty: idle.
#[uniffi::remote(Record)]
pub struct SentinelScope {
    /// These assets.
    pub asset_ids: Vec<String>,
    /// Every asset of these kinds.
    pub kinds: Vec<String>,
    /// Every asset with one of these tags.
    pub tags: Vec<String>,
}

/// One item of an asset's declared stack, for vulnerability matching.
#[uniffi::remote(Record)]
pub struct SentinelStackItem {
    /// `npm`, `pypi`, `maven`, `nuget`, `go`, `crates`, `rubygems`,
    /// `packagist`, `deb`, `rpm` or `product`.
    pub ecosystem: String,
    /// The package or product name.
    pub name: String,
    /// Its version, if declared.
    pub version: Option<String>,
}

/// A sweep run (`sentinel_sweep_runs`), the server's.
#[uniffi::remote(Record)]
pub struct SentinelSweepRun {
    /// Its id.
    pub id: String,
    /// `schedule` or `manual`.
    pub trigger: String,
    /// When it started.
    pub started_at: Option<String>,
    /// How many checks it evaluated.
    pub checks_evaluated: u32,
    /// Findings it filed new.
    pub findings_new: u32,
    /// Findings a passing check resolved.
    pub findings_resolved: u32,
    /// Its warnings' codes (`feed_stalled`, `probe_refused`, `no_targets`…).
    pub warnings: Vec<String>,
    /// How long it took.
    pub duration_ms: Option<u32>,
    /// `ok`, `partial`, `failed`.
    pub status: String,
}

/// A member of the organization's team.
#[uniffi::remote(Record)]
pub struct SentinelTeamMember {
    /// Their account.
    pub user_id: String,
    /// Their email.
    pub email: String,
    /// `owner`, `admin`, `member`.
    pub role: String,
    /// When they joined.
    pub joined_at: Option<String>,
}

/// A verification challenge (`sentinel_verifications`), read only.
#[uniffi::remote(Record)]
pub struct SentinelVerification {
    /// Its id.
    pub id: String,
    /// The asset it proves.
    pub asset_id: String,
    /// `dns_txt` or `file_challenge`.
    pub method: String,
    /// The token to publish.
    pub token: String,
    /// When it was minted.
    pub issued_at: Option<String>,
    /// When it lapses.
    pub expires_at: Option<String>,
    /// When the server found it, if it did.
    pub verified_at: Option<String>,
    /// The last check's outcome: `not_found`, `mismatch`, `unreachable`…
    pub last_result: Option<String>,
}

/// What a verification check found.
#[uniffi::remote(Record)]
pub struct SentinelVerifyOutcome {
    /// Whether the asset is now verified.
    pub verified: bool,
    /// Otherwise why: `not_found`, `mismatch`, `unreachable`, `expired`.
    pub result: Option<String>,
    /// The addresses proven by a file challenge.
    pub proven_addresses: Vec<String>,
}

/// One message in a conversation.
#[uniffi::remote(Record)]
pub struct SentinelVigilMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
    /// The review-queue item an assistant turn proposed, if any.
    pub suggestion_id: Option<String>,
}

/// What a send gave back.
#[uniffi::remote(Record)]
pub struct SentinelVigilReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card; nothing
    /// was sent or kept).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn).
    pub thread_id: Option<String>,
    /// Vigil's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// The crisis is about someone else (911 first).
    pub others: bool,
    /// The action Vigil proposed, waiting in the review queue, if any.
    pub suggestion_id: Option<String>,
    /// What its answer stood on, as the server named it.
    pub sources: Vec<String>,
}

/// One conversation with Vigil.
#[uniffi::remote(Record)]
pub struct SentinelVigilThread {
    /// Its id (`local-…` for one kept on this device only).
    pub id: String,
    /// Its first words, as a title.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only (a `device` or `own` conversation).
    pub local: bool,
}

/// A turn to run on this device's model.
#[uniffi::remote(Record)]
pub struct SentinelVigilTurn {
    /// `turn` (run `lines` on the device's model) or `crisis` (show the
    /// fixed reply; run nothing).
    pub kind: String,
    /// The crisis is about someone else.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// What the model reads.
    pub lines: Vec<SentinelChatLine>,
}

/// What Watch shows, from the stored rows only.
#[uniffi::remote(Record)]
pub struct SentinelWatchSummary {
    /// The latest posture mark, if the sweep has written one.
    pub mark: Option<SentinelPostureMark>,
    /// The mark before it, for the change.
    pub previous_score: Option<u32>,
    /// Open findings (new, acknowledged, reopened) by severity, worst first.
    pub open_by_severity: Vec<u32>,
    /// Findings first seen in the last 24 hours.
    pub new_today: u32,
    /// Findings reopened and still open.
    pub reopened: u32,
    /// Findings a passing check resolved in the last 24 hours.
    pub resolved_today: u32,
    /// Attestations within 14 days of their end.
    pub attestations_expiring: u32,
    /// Risk-accepts within 14 days of their end.
    pub risk_accepts_expiring: u32,
    /// Items waiting in the review queue.
    pub pending_suggestions: u32,
    /// Assets registered and not yet verified.
    pub unverified_assets: u32,
    /// When the last sweep ran.
    pub last_run_at: Option<String>,
    /// No sweep in 26 hours (or none yet): the heartbeat is late.
    pub heartbeat_late: bool,
}

// ------------------------------------------------- Dutiva Ops (ADR-0023)

/// Where Ops's door leaves the member.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct OpsDoor {
    /// Signed in, in no organization yet: they create one.
    pub needs_organization: bool,
    /// The organizations they belong to (an expired one flagged).
    pub memberships: Vec<OpsMembership>,
}

fn ops_door_out(d: dutiva_core::ops::OpsDoor) -> OpsDoor {
    match d {
        dutiva_core::ops::OpsDoor::Member(m) => OpsDoor {
            needs_organization: false,
            memberships: m.into_iter().map(ops_membership_out).collect(),
        },
        dutiva_core::ops::OpsDoor::NeedsOrganization => OpsDoor {
            needs_organization: true,
            memberships: Vec::new(),
        },
    }
}

/// An account (`finance_accounts`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsAccount {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity it belongs to.
    pub entity_id: String,
    /// Its name.
    pub name: String,
    /// `bank`, `credit`, `investment`, `cash`.
    pub kind: String,
    /// Its currency (ISO 4217).
    pub currency: String,
    /// Where it is held.
    pub institution: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_account_out(x: dutiva_core::ops_finance::OpsAccount) -> OpsAccount {
    OpsAccount {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        entity_id: x.entity_id,
        name: x.name,
        kind: x.kind,
        currency: x.currency,
        institution: x.institution,
        created_at: x.created_at,
    }
}

fn ops_account_in(x: OpsAccount) -> dutiva_core::ops_finance::OpsAccount {
    dutiva_core::ops_finance::OpsAccount {
        id: x.id,
        entity_id: x.entity_id,
        name: x.name,
        kind: x.kind,
        currency: x.currency,
        institution: x.institution,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// An activity (`crm_activities`): what happened, logged.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsActivity {
    /// Its id (empty for a new one).
    pub id: String,
    /// The contact it was with.
    pub contact_id: Option<String>,
    /// The company it was with.
    pub company_id: Option<String>,
    /// The opportunity it was about.
    pub opportunity_id: Option<String>,
    /// `note`, `call`, `meeting`, `email`.
    pub kind: String,
    /// What happened, in English.
    pub body_en: String,
    /// What happened, in French.
    pub body_fr: String,
    /// When it happened (RFC 3339; now when blank).
    pub occurred_at: Option<String>,
    /// Who logged it (the member, when blank).
    pub author_member_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_activity_out(x: dutiva_core::ops_relationships::OpsActivity) -> OpsActivity {
    OpsActivity {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        contact_id: x.contact_id,
        company_id: x.company_id,
        opportunity_id: x.opportunity_id,
        kind: x.kind,
        body_en: x.body_en,
        body_fr: x.body_fr,
        occurred_at: x.occurred_at,
        author_member_id: x.author_member_id,
        created_at: x.created_at,
    }
}

fn ops_activity_in(x: OpsActivity) -> dutiva_core::ops_relationships::OpsActivity {
    dutiva_core::ops_relationships::OpsActivity {
        id: x.id,
        contact_id: x.contact_id,
        company_id: x.company_id,
        opportunity_id: x.opportunity_id,
        kind: x.kind,
        body_en: x.body_en,
        body_fr: x.body_fr,
        occurred_at: x.occurred_at,
        author_member_id: x.author_member_id,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// An approval (`approvals`): the one path for the whole app.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct OpsApproval {
    /// Its id.
    pub id: String,
    /// The subject's table (`OPS_APPROVAL_SUBJECTS`).
    pub subject_type: String,
    /// The subject's id.
    pub subject_id: String,
    /// Who asked (a team member's id).
    pub requested_by_member_id: Option<String>,
    /// `pending`, `approved`, `rejected`.
    pub status: String,
    /// Who decided.
    pub decided_by_member_id: Option<String>,
    /// When.
    pub decided_at: Option<String>,
    /// The request's or the decision's note.
    pub note: String,
    /// When it was asked.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_approval_out(x: dutiva_core::ops_work::OpsApproval) -> OpsApproval {
    OpsApproval {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        subject_type: x.subject_type,
        subject_id: x.subject_id,
        requested_by_member_id: x.requested_by_member_id,
        status: x.status,
        decided_by_member_id: x.decided_by_member_id,
        decided_at: x.decided_at,
        note: x.note,
        created_at: x.created_at,
    }
}

/// A capital call (`finance_capital_calls`), in its commitment's currency.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsCapitalCall {
    /// Its id (empty for a new one).
    pub id: String,
    /// The commitment called.
    pub commitment_id: String,
    /// `scheduled`, `notified`, `received`, `cancelled`.
    pub status: String,
    /// How much, exact, more than zero.
    pub amount: String,
    /// The commitment's currency (blank: the commitment's).
    pub currency: String,
    /// When it is due (`YYYY-MM-DD`).
    pub due_date: String,
    /// Its reference.
    pub reference: String,
    /// The day it was received (set exactly when received).
    pub received_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_capital_call_out(x: dutiva_core::ops_finance::OpsCapitalCall) -> OpsCapitalCall {
    OpsCapitalCall {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        commitment_id: x.commitment_id,
        status: x.status,
        amount: x.amount,
        currency: x.currency,
        due_date: x.due_date,
        reference: x.reference,
        received_at: x.received_at,
        created_at: x.created_at,
    }
}

fn ops_capital_call_in(x: OpsCapitalCall) -> dutiva_core::ops_finance::OpsCapitalCall {
    dutiva_core::ops_finance::OpsCapitalCall {
        id: x.id,
        commitment_id: x.commitment_id,
        status: x.status,
        amount: x.amount,
        currency: x.currency,
        due_date: x.due_date,
        reference: x.reference,
        received_at: x.received_at,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A commitment (`finance_commitments`): a party's promise of capital.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsCommitment {
    /// Its id (empty for a new one).
    pub id: String,
    /// The party committing.
    pub party_id: String,
    /// The entity committed to.
    pub entity_id: String,
    /// How much, exact.
    pub committed: String,
    /// How much has been received: the sum of its received calls, never typed.
    pub called: String,
    /// The currency.
    pub currency: String,
    /// The next call's day.
    pub next_call_date: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_commitment_out(x: dutiva_core::ops_finance::OpsCommitment) -> OpsCommitment {
    OpsCommitment {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        party_id: x.party_id,
        entity_id: x.entity_id,
        committed: x.committed,
        called: x.called,
        currency: x.currency,
        next_call_date: x.next_call_date,
        created_at: x.created_at,
    }
}

fn ops_commitment_in(x: OpsCommitment) -> dutiva_core::ops_finance::OpsCommitment {
    dutiva_core::ops_finance::OpsCommitment {
        id: x.id,
        party_id: x.party_id,
        entity_id: x.entity_id,
        committed: x.committed,
        called: x.called,
        currency: x.currency,
        next_call_date: x.next_call_date,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A correspondence draft (`comms_drafts`): drafted here, sent by a person.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsCommsDraft {
    /// Its id (empty for a new one).
    pub id: String,
    /// `email`, `letter`, `message`, `call`, `other`.
    pub channel: String,
    /// Its subject.
    pub subject: String,
    /// Its words in English.
    pub body_en: String,
    /// Its words in French.
    pub body_fr: String,
    /// Who it is for: one email address, or blank (the person picks in their own mail).
    pub to_address: String,
    /// `draft`, `approved`, `sent_recorded`, `dismissed`.
    pub status: String,
    /// When a member recorded that it went out.
    pub recorded_at: Option<String>,
    /// Who drafted it.
    pub author_member_id: Option<String>,
    /// `manual` or `helm`.
    pub origin: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_comms_draft_out(x: dutiva_core::ops_relationships::OpsCommsDraft) -> OpsCommsDraft {
    OpsCommsDraft {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        channel: x.channel,
        subject: x.subject,
        body_en: x.body_en,
        body_fr: x.body_fr,
        to_address: x.to_address,
        status: x.status,
        recorded_at: x.recorded_at,
        author_member_id: x.author_member_id,
        origin: x.origin,
        created_at: x.created_at,
    }
}

fn ops_comms_draft_in(x: OpsCommsDraft) -> dutiva_core::ops_relationships::OpsCommsDraft {
    dutiva_core::ops_relationships::OpsCommsDraft {
        id: x.id,
        channel: x.channel,
        subject: x.subject,
        body_en: x.body_en,
        body_fr: x.body_fr,
        to_address: x.to_address,
        status: x.status,
        recorded_at: x.recorded_at,
        author_member_id: x.author_member_id,
        origin: x.origin,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A logged correspondence (`comms_log`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsCommsLog {
    /// Its id (empty for a new one).
    pub id: String,
    /// `email`, `letter`, `message`, `call`, `other`.
    pub channel: String,
    /// `inbound` or `outbound`.
    pub direction: String,
    /// Who it was with.
    pub counterparty: String,
    /// When it happened (RFC 3339; now when blank).
    pub occurred_at: Option<String>,
    /// What it said, in English.
    pub summary_en: String,
    /// What it said, in French.
    pub summary_fr: String,
    /// Who logged it.
    pub logged_by_member_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_comms_log_out(x: dutiva_core::ops_relationships::OpsCommsLog) -> OpsCommsLog {
    OpsCommsLog {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        channel: x.channel,
        direction: x.direction,
        counterparty: x.counterparty,
        occurred_at: x.occurred_at,
        summary_en: x.summary_en,
        summary_fr: x.summary_fr,
        logged_by_member_id: x.logged_by_member_id,
        created_at: x.created_at,
    }
}

fn ops_comms_log_in(x: OpsCommsLog) -> dutiva_core::ops_relationships::OpsCommsLog {
    dutiva_core::ops_relationships::OpsCommsLog {
        id: x.id,
        channel: x.channel,
        direction: x.direction,
        counterparty: x.counterparty,
        occurred_at: x.occurred_at,
        summary_en: x.summary_en,
        summary_fr: x.summary_fr,
        logged_by_member_id: x.logged_by_member_id,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A company (`crm_companies`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsCompany {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// Its web domain.
    pub domain: String,
    /// `prospect`, `customer`, `partner`, `vendor`.
    pub kind: String,
    /// Notes in English.
    pub notes_en: String,
    /// Notes in French.
    pub notes_fr: String,
    /// When it was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_company_out(x: dutiva_core::ops_relationships::OpsCompany) -> OpsCompany {
    OpsCompany {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        name: x.name,
        domain: x.domain,
        kind: x.kind,
        notes_en: x.notes_en,
        notes_fr: x.notes_fr,
        created_at: x.created_at,
    }
}

fn ops_company_in(x: OpsCompany) -> dutiva_core::ops_relationships::OpsCompany {
    dutiva_core::ops_relationships::OpsCompany {
        id: x.id,
        name: x.name,
        domain: x.domain,
        kind: x.kind,
        notes_en: x.notes_en,
        notes_fr: x.notes_fr,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A contact (`crm_contacts`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsContact {
    /// Its id (empty for a new one).
    pub id: String,
    /// Their company.
    pub company_id: Option<String>,
    /// Their name.
    pub name: String,
    /// Their email.
    pub email: String,
    /// Their phone.
    pub phone: String,
    /// Their title.
    pub title: String,
    /// Their identity, made by the core (never typed).
    pub dedupe_key: String,
    /// The contact this one was merged into, if it was.
    pub merged_into_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_contact_out(x: dutiva_core::ops_relationships::OpsContact) -> OpsContact {
    OpsContact {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        company_id: x.company_id,
        name: x.name,
        email: x.email,
        phone: x.phone,
        title: x.title,
        dedupe_key: x.dedupe_key,
        merged_into_id: x.merged_into_id,
        created_at: x.created_at,
    }
}

fn ops_contact_in(x: OpsContact) -> dutiva_core::ops_relationships::OpsContact {
    dutiva_core::ops_relationships::OpsContact {
        id: x.id,
        company_id: x.company_id,
        name: x.name,
        email: x.email,
        phone: x.phone,
        title: x.title,
        dedupe_key: x.dedupe_key,
        merged_into_id: x.merged_into_id,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A deal (`finance_deals`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsDeal {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity it is for.
    pub entity_id: String,
    /// What it is.
    pub title: String,
    /// `acquisition`, `investment`, `divestiture`, `financing`, `other`.
    pub kind: String,
    /// `sourcing`, `diligence`, `negotiation`, `agreement`, `closed`, `passed`.
    pub stage: String,
    /// The other side.
    pub counterparty_party_id: Option<String>,
    /// Its value, exact.
    pub value: Option<String>,
    /// The value's currency.
    pub currency: String,
    /// When it is meant to close.
    pub target_date: Option<String>,
    /// Who owns it.
    pub owner_member_id: Option<String>,
    /// Notes in English.
    pub notes_en: String,
    /// Notes in French.
    pub notes_fr: String,
    /// The holding its close produced.
    pub holding_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_deal_out(x: dutiva_core::ops_finance::OpsDeal) -> OpsDeal {
    OpsDeal {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        entity_id: x.entity_id,
        title: x.title,
        kind: x.kind,
        stage: x.stage,
        counterparty_party_id: x.counterparty_party_id,
        value: x.value,
        currency: x.currency,
        target_date: x.target_date,
        owner_member_id: x.owner_member_id,
        notes_en: x.notes_en,
        notes_fr: x.notes_fr,
        holding_id: x.holding_id,
        created_at: x.created_at,
    }
}

fn ops_deal_in(x: OpsDeal) -> dutiva_core::ops_finance::OpsDeal {
    dutiva_core::ops_finance::OpsDeal {
        id: x.id,
        entity_id: x.entity_id,
        title: x.title,
        kind: x.kind,
        stage: x.stage,
        counterparty_party_id: x.counterparty_party_id,
        value: x.value,
        currency: x.currency,
        target_date: x.target_date,
        owner_member_id: x.owner_member_id,
        notes_en: x.notes_en,
        notes_fr: x.notes_fr,
        holding_id: x.holding_id,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A document (`documents`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsDocument {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its title.
    pub title: String,
    /// Its folder (`/`, `/contracts/2026`).
    pub folder_path: String,
    /// Its tags.
    pub tags: Vec<String>,
    /// What kind of document it is (free text, `other` when blank).
    pub kind: String,
    /// `draft`, `active`, `archived`.
    pub status: String,
    /// Its current version (set by adding one).
    pub current_version_id: Option<String>,
    /// Its current version's content hash.
    pub content_hash: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// When it last changed.
    pub updated_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_document_out(x: dutiva_core::ops_records::OpsDocument) -> OpsDocument {
    OpsDocument {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        title: x.title,
        folder_path: x.folder_path,
        tags: x.tags,
        kind: x.kind,
        status: x.status,
        current_version_id: x.current_version_id,
        content_hash: x.content_hash,
        created_at: x.created_at,
        updated_at: x.updated_at,
    }
}

fn ops_document_in(x: OpsDocument) -> dutiva_core::ops_records::OpsDocument {
    dutiva_core::ops_records::OpsDocument {
        id: x.id,
        title: x.title,
        folder_path: x.folder_path,
        tags: x.tags,
        kind: x.kind,
        status: x.status,
        current_version_id: x.current_version_id,
        content_hash: x.content_hash,
        created_at: x.created_at,
        updated_at: x.updated_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A link from a document to a record (`document_links`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsDocumentLink {
    /// Its id (empty for a new one).
    pub id: String,
    /// The document.
    pub document_id: String,
    /// The record's table (`OPS_LINKABLE`).
    pub entity_type: String,
    /// The record's id.
    pub entity_id: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_document_link_out(x: dutiva_core::ops_records::OpsDocumentLink) -> OpsDocumentLink {
    OpsDocumentLink {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        document_id: x.document_id,
        entity_type: x.entity_type,
        entity_id: x.entity_id,
        created_at: x.created_at,
    }
}

fn ops_document_link_in(x: OpsDocumentLink) -> dutiva_core::ops_records::OpsDocumentLink {
    dutiva_core::ops_records::OpsDocumentLink {
        id: x.id,
        document_id: x.document_id,
        entity_type: x.entity_type,
        entity_id: x.entity_id,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A document's version (`document_versions`): immutable.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct OpsDocumentVersion {
    /// Its id.
    pub id: String,
    /// Its document.
    pub document_id: String,
    /// Its number, from 1.
    pub version_no: u32,
    /// Where its file lives (or will).
    pub storage_path: String,
    /// Its text (blank for a file), at most 1 MiB of UTF-8.
    pub content: String,
    /// The SHA-256 of its content, hex.
    pub content_hash: Option<String>,
    /// Who added it.
    pub author_member_id: Option<String>,
    /// When.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_document_version_out(x: dutiva_core::ops_records::OpsDocumentVersion) -> OpsDocumentVersion {
    OpsDocumentVersion {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        document_id: x.document_id,
        version_no: x.version_no,
        storage_path: x.storage_path,
        content: x.content,
        content_hash: x.content_hash,
        author_member_id: x.author_member_id,
        created_at: x.created_at,
    }
}

/// An entity (`finance_entities`), reached by finance or governance.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsEntity {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its legal name.
    pub legal_name: String,
    /// `corp`, `trust`, `partnership`, `other`.
    pub legal_form: String,
    /// Where it is constituted.
    pub jurisdiction: String,
    /// The entity that holds it.
    pub parent_entity_id: Option<String>,
    /// How much of it the parent holds (0 to 100).
    pub ownership_pct: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_entity_out(x: dutiva_core::ops_finance::OpsEntity) -> OpsEntity {
    OpsEntity {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        legal_name: x.legal_name,
        legal_form: x.legal_form,
        jurisdiction: x.jurisdiction,
        parent_entity_id: x.parent_entity_id,
        ownership_pct: x.ownership_pct,
        created_at: x.created_at,
    }
}

fn ops_entity_in(x: OpsEntity) -> dutiva_core::ops_finance::OpsEntity {
    dutiva_core::ops_finance::OpsEntity {
        id: x.id,
        legal_name: x.legal_name,
        legal_form: x.legal_form,
        jurisdiction: x.jurisdiction,
        parent_entity_id: x.parent_entity_id,
        ownership_pct: x.ownership_pct,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A filing (`gov_filings`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsFiling {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity.
    pub entity_id: String,
    /// What it is (an annual return, a T2…).
    pub kind: String,
    /// Where it is filed.
    pub jurisdiction: String,
    /// When it is due (`YYYY-MM-DD`).
    pub due_at: String,
    /// When a member recorded it filed.
    pub filed_at: Option<String>,
    /// `upcoming`, `due`, `filed`, `overdue`, as stored: the server's sweep moves it by date; a member records `filed` or takes it back.
    pub status: String,
    /// What to show, derived on read as of today (never stored): `filed` once recorded; else `overdue` past its day, `due` within [`FILING_DUE_DAYS`] days, `upcoming` beyond.
    pub display_status: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_filing_out(x: dutiva_core::ops_governance::OpsFiling) -> OpsFiling {
    OpsFiling {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        entity_id: x.entity_id,
        kind: x.kind,
        jurisdiction: x.jurisdiction,
        due_at: x.due_at,
        filed_at: x.filed_at,
        status: x.status,
        display_status: x.display_status,
        created_at: x.created_at,
    }
}

fn ops_filing_in(x: OpsFiling) -> dutiva_core::ops_governance::OpsFiling {
    dutiva_core::ops_governance::OpsFiling {
        id: x.id,
        entity_id: x.entity_id,
        kind: x.kind,
        jurisdiction: x.jurisdiction,
        due_at: x.due_at,
        filed_at: x.filed_at,
        status: x.status,
        display_status: x.display_status,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A decision journal entry (`finance_decisions`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsFinanceDecision {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity it concerns.
    pub entity_id: Option<String>,
    /// The deal it concerns.
    pub deal_id: Option<String>,
    /// What was decided.
    pub title: String,
    /// Why, in English.
    pub body_en: String,
    /// Why, in French.
    pub body_fr: String,
    /// The day it was decided (today when blank).
    pub decided_at: Option<String>,
    /// Who wrote it.
    pub author_member_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_finance_decision_out(x: dutiva_core::ops_finance::OpsFinanceDecision) -> OpsFinanceDecision {
    OpsFinanceDecision {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        entity_id: x.entity_id,
        deal_id: x.deal_id,
        title: x.title,
        body_en: x.body_en,
        body_fr: x.body_fr,
        decided_at: x.decided_at,
        author_member_id: x.author_member_id,
        created_at: x.created_at,
    }
}

fn ops_finance_decision_in(x: OpsFinanceDecision) -> dutiva_core::ops_finance::OpsFinanceDecision {
    dutiva_core::ops_finance::OpsFinanceDecision {
        id: x.id,
        entity_id: x.entity_id,
        deal_id: x.deal_id,
        title: x.title,
        body_en: x.body_en,
        body_fr: x.body_fr,
        decided_at: x.decided_at,
        author_member_id: x.author_member_id,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A governance decision (`gov_decisions`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsGovDecision {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity.
    pub entity_id: String,
    /// What was decided.
    pub title: String,
    /// The day (today when blank).
    pub decided_at: Option<String>,
    /// The resolution in English.
    pub resolution_en: String,
    /// The resolution in French.
    pub resolution_fr: String,
    /// The record that minutes it.
    pub record_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_gov_decision_out(x: dutiva_core::ops_governance::OpsGovDecision) -> OpsGovDecision {
    OpsGovDecision {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        entity_id: x.entity_id,
        title: x.title,
        decided_at: x.decided_at,
        resolution_en: x.resolution_en,
        resolution_fr: x.resolution_fr,
        record_id: x.record_id,
        created_at: x.created_at,
    }
}

fn ops_gov_decision_in(x: OpsGovDecision) -> dutiva_core::ops_governance::OpsGovDecision {
    dutiva_core::ops_governance::OpsGovDecision {
        id: x.id,
        entity_id: x.entity_id,
        title: x.title,
        decided_at: x.decided_at,
        resolution_en: x.resolution_en,
        resolution_fr: x.resolution_fr,
        record_id: x.record_id,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A minute-book record (`gov_records`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsGovRecord {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity.
    pub entity_id: String,
    /// `minutes`, `resolution`, `register`, `filing`.
    pub kind: String,
    /// Its title.
    pub title: String,
    /// Its day (today when blank).
    pub record_date: Option<String>,
    /// The document that holds it.
    pub document_id: Option<String>,
    /// `draft`, `final`, `archived`.
    pub status: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_gov_record_out(x: dutiva_core::ops_governance::OpsGovRecord) -> OpsGovRecord {
    OpsGovRecord {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        entity_id: x.entity_id,
        kind: x.kind,
        title: x.title,
        record_date: x.record_date,
        document_id: x.document_id,
        status: x.status,
        created_at: x.created_at,
    }
}

fn ops_gov_record_in(x: OpsGovRecord) -> dutiva_core::ops_governance::OpsGovRecord {
    dutiva_core::ops_governance::OpsGovRecord {
        id: x.id,
        entity_id: x.entity_id,
        kind: x.kind,
        title: x.title,
        record_date: x.record_date,
        document_id: x.document_id,
        status: x.status,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A holding (`finance_holdings`): what an entity holds; its position's amounts are exact decimals.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsHolding {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity holding it.
    pub entity_id: String,
    /// Who it is held in or with.
    pub party_id: Option<String>,
    /// `equity`, `debt`, `fund`, `property`, `other`.
    pub kind: String,
    /// How many units (four places at most).
    pub quantity: Option<String>,
    /// What it cost, exact.
    pub cost: Option<String>,
    /// What it is worth, exact, as of `as_of`.
    pub value: Option<String>,
    /// The cost's and value's currency.
    pub currency: String,
    /// The day the value was read.
    pub as_of: Option<String>,
    /// The deal that produced it.
    pub source_deal_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_holding_out(x: dutiva_core::ops_finance::OpsHolding) -> OpsHolding {
    OpsHolding {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        entity_id: x.entity_id,
        party_id: x.party_id,
        kind: x.kind,
        quantity: x.quantity,
        cost: x.cost,
        value: x.value,
        currency: x.currency,
        as_of: x.as_of,
        source_deal_id: x.source_deal_id,
        created_at: x.created_at,
    }
}

fn ops_holding_in(x: OpsHolding) -> dutiva_core::ops_finance::OpsHolding {
    dutiva_core::ops_finance::OpsHolding {
        id: x.id,
        entity_id: x.entity_id,
        party_id: x.party_id,
        kind: x.kind,
        quantity: x.quantity,
        cost: x.cost,
        value: x.value,
        currency: x.currency,
        as_of: x.as_of,
        source_deal_id: x.source_deal_id,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// Home, the first screen: from stored rows only, within the member's reach.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct OpsHome {
    /// The member's tasks due today and not yet late.
    pub tasks_due_today: Vec<OpsTask>,
    /// The member's tasks past due and still open.
    pub tasks_overdue: Vec<OpsTask>,
    /// Approvals pending that this member may decide.
    pub approvals_waiting: Vec<OpsApproval>,
    /// Opportunities not yet won or lost.
    pub open_opportunities: Vec<OpsOpportunity>,
    /// Documents and knowledge entries changed most recently (ten).
    pub recent_records: Vec<OpsRecentItem>,
    /// Filings not yet filed, due within 30 days or already late.
    pub upcoming_filings: Vec<OpsFiling>,
    /// Notifications not yet read.
    pub unread_notifications: u32,
}

fn ops_home_out(x: dutiva_core::ops::OpsHome) -> OpsHome {
    OpsHome {
        tasks_due_today: x.tasks_due_today.into_iter().map(ops_task_out).collect(),
        tasks_overdue: x.tasks_overdue.into_iter().map(ops_task_out).collect(),
        approvals_waiting: x
            .approvals_waiting
            .into_iter()
            .map(ops_approval_out)
            .collect(),
        open_opportunities: x
            .open_opportunities
            .into_iter()
            .map(ops_opportunity_out)
            .collect(),
        recent_records: x.recent_records.into_iter().collect(),
        upcoming_filings: x.upcoming_filings.into_iter().map(ops_filing_out).collect(),
        unread_notifications: x.unread_notifications,
    }
}

/// A knowledge entry (`knowledge_entries`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsKnowledgeEntry {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its title.
    pub title: String,
    /// `sop`, `reference`, `note`.
    pub kind: String,
    /// Its text in English.
    pub body_en: String,
    /// Its text in French.
    pub body_fr: String,
    /// Its tags.
    pub tags: Vec<String>,
    /// When a person last reviewed it.
    pub reviewed_at: Option<String>,
    /// `draft`, `active`, `archived`.
    pub status: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// When it last changed.
    pub updated_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_knowledge_entry_out(x: dutiva_core::ops_records::OpsKnowledgeEntry) -> OpsKnowledgeEntry {
    OpsKnowledgeEntry {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        title: x.title,
        kind: x.kind,
        body_en: x.body_en,
        body_fr: x.body_fr,
        tags: x.tags,
        reviewed_at: x.reviewed_at,
        status: x.status,
        created_at: x.created_at,
        updated_at: x.updated_at,
    }
}

fn ops_knowledge_entry_in(x: OpsKnowledgeEntry) -> dutiva_core::ops_records::OpsKnowledgeEntry {
    dutiva_core::ops_records::OpsKnowledgeEntry {
        id: x.id,
        title: x.title,
        kind: x.kind,
        body_en: x.body_en,
        body_fr: x.body_fr,
        tags: x.tags,
        reviewed_at: x.reviewed_at,
        status: x.status,
        created_at: x.created_at,
        updated_at: x.updated_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// One of the member's organizations, as the door last read it.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct OpsMembership {
    /// The organization's id.
    pub organization_id: String,
    /// The member's own id there (`organization_members.id`): what an assignee or an author names.
    pub member_id: String,
    /// Its name.
    pub name: String,
    /// Its legal name (blank when not given, or for an expired member).
    pub legal_name: String,
    /// Its country, two letters (`CA`).
    pub country: String,
    /// The language it works in by default (`en`, `fr`).
    pub default_locale: String,
    /// `owner`, `admin`, `manager`, `professional`, `member`, `consultant` or `viewer`.
    pub role: String,
    /// A consultant's modules; empty for every other role.
    pub granted_modules: Vec<String>,
    /// When the member's access ends (RFC 3339), if it does.
    pub access_expires_at: Option<String>,
    /// The server's flag: the window had passed when the door read it.
    pub expired: bool,
    /// The organization is closing: it opens to no member until an owner cancels.
    pub closing: bool,
    /// When a closing organization is purged (RFC 3339).
    pub purge_after: Option<String>,
    /// Whether this member manages the team (owner or admin, not expired).
    pub manages: bool,
    /// The modules this member reads.
    pub modules_read: Vec<String>,
    /// The modules this member writes.
    pub modules_written: Vec<String>,
    /// The modules this member deletes in.
    pub modules_deleted: Vec<String>,
}

fn ops_membership_out(x: dutiva_core::ops::OpsMembership) -> OpsMembership {
    OpsMembership {
        manages: x.manages(),
        modules_read: x.modules_read(),
        modules_written: x.modules_written(),
        modules_deleted: x.modules_deleted(),
        expired: x.is_expired(),
        organization_id: x.organization_id,
        member_id: x.member_id,
        name: x.name,
        legal_name: x.legal_name,
        country: x.country,
        default_locale: x.default_locale,
        role: x.role,
        granted_modules: x.granted_modules,
        access_expires_at: x.access_expires_at,
        closing: x.closing,
        purge_after: x.purge_after,
    }
}

/// A movement on an account (`finance_movements`): signed, in the account's currency.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsMovement {
    /// Its id (empty for a new one).
    pub id: String,
    /// The account.
    pub account_id: String,
    /// The amount, an exact signed decimal (`-120.50`), never zero.
    pub amount: String,
    /// The account's currency (blank: the account's).
    pub currency: String,
    /// `deposit`, `withdrawal`, `transfer`, `fee`, `interest`, `contribution`, `distribution`, `other`.
    pub kind: String,
    /// The day it was booked (`YYYY-MM-DD`; today when blank).
    pub booked_at: Option<String>,
    /// A memo.
    pub memo: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_movement_out(x: dutiva_core::ops_finance::OpsMovement) -> OpsMovement {
    OpsMovement {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        account_id: x.account_id,
        amount: x.amount,
        currency: x.currency,
        kind: x.kind,
        booked_at: x.booked_at,
        memo: x.memo,
        created_at: x.created_at,
    }
}

fn ops_movement_in(x: OpsMovement) -> dutiva_core::ops_finance::OpsMovement {
    dutiva_core::ops_finance::OpsMovement {
        id: x.id,
        account_id: x.account_id,
        amount: x.amount,
        currency: x.currency,
        kind: x.kind,
        booked_at: x.booked_at,
        memo: x.memo,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// An in-app notification, written by the server in both languages.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct OpsNotification {
    /// Its id.
    pub id: String,
    /// What it is about (the server's kind).
    pub kind: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// Its body in English.
    pub body_en: String,
    /// Its body in French.
    pub body_fr: String,
    /// Where in the app it leads.
    pub route_link: String,
    /// When the member read it.
    pub read_at: Option<String>,
    /// When it was written.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_notification_out(x: dutiva_core::ops::OpsNotification) -> OpsNotification {
    OpsNotification {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        route_link: x.route_link,
        read_at: x.read_at,
        created_at: x.created_at,
    }
}

/// A director or officer (`gov_officers`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsOfficer {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity.
    pub entity_id: String,
    /// The person or company (a party).
    pub party_id: String,
    /// `director` or `officer`.
    pub role: String,
    /// Their title.
    pub title: String,
    /// Appointed on.
    pub appointed_at: Option<String>,
    /// Resigned on.
    pub resigned_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_officer_out(x: dutiva_core::ops_governance::OpsOfficer) -> OpsOfficer {
    OpsOfficer {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        entity_id: x.entity_id,
        party_id: x.party_id,
        role: x.role,
        title: x.title,
        appointed_at: x.appointed_at,
        resigned_at: x.resigned_at,
        created_at: x.created_at,
    }
}

fn ops_officer_in(x: OpsOfficer) -> dutiva_core::ops_governance::OpsOfficer {
    dutiva_core::ops_governance::OpsOfficer {
        id: x.id,
        entity_id: x.entity_id,
        party_id: x.party_id,
        role: x.role,
        title: x.title,
        appointed_at: x.appointed_at,
        resigned_at: x.resigned_at,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// An opportunity (`crm_opportunities`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsOpportunity {
    /// Its id (empty for a new one).
    pub id: String,
    /// The company it is pursued with (required).
    pub company_id: String,
    /// What it is.
    pub title: String,
    /// `lead`, `qualified`, `proposal`, `won`, `lost`.
    pub stage: String,
    /// Its value, an exact decimal (`25000.00`), if known.
    pub value: Option<String>,
    /// The value's currency (ISO 4217).
    pub currency: String,
    /// When it is expected to close (`YYYY-MM-DD`).
    pub expected_close: Option<String>,
    /// Who owns it (a team member's id).
    pub owner_member_id: Option<String>,
    /// When it was won or lost (set by the core).
    pub closed_at: Option<String>,
    /// Why it was lost (only when lost).
    pub lost_reason: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_opportunity_out(x: dutiva_core::ops_relationships::OpsOpportunity) -> OpsOpportunity {
    OpsOpportunity {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        company_id: x.company_id,
        title: x.title,
        stage: x.stage,
        value: x.value,
        currency: x.currency,
        expected_close: x.expected_close,
        owner_member_id: x.owner_member_id,
        closed_at: x.closed_at,
        lost_reason: x.lost_reason,
        created_at: x.created_at,
    }
}

fn ops_opportunity_in(x: OpsOpportunity) -> dutiva_core::ops_relationships::OpsOpportunity {
    dutiva_core::ops_relationships::OpsOpportunity {
        id: x.id,
        company_id: x.company_id,
        title: x.title,
        stage: x.stage,
        value: x.value,
        currency: x.currency,
        expected_close: x.expected_close,
        owner_member_id: x.owner_member_id,
        closed_at: x.closed_at,
        lost_reason: x.lost_reason,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A party (`finance_parties`): a counterparty, investor, lender or vendor.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsParty {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// `contact`, `company`, `investor`, `lender`, `vendor`.
    pub party_type: String,
    /// Who to reach there.
    pub contact_name: String,
    /// Their email.
    pub contact_email: String,
    /// Their phone.
    pub contact_phone: String,
    /// The CRM company it is (a soft link).
    pub crm_company_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_party_out(x: dutiva_core::ops_finance::OpsParty) -> OpsParty {
    OpsParty {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        name: x.name,
        party_type: x.party_type,
        contact_name: x.contact_name,
        contact_email: x.contact_email,
        contact_phone: x.contact_phone,
        crm_company_id: x.crm_company_id,
        created_at: x.created_at,
    }
}

fn ops_party_in(x: OpsParty) -> dutiva_core::ops_finance::OpsParty {
    dutiva_core::ops_finance::OpsParty {
        id: x.id,
        name: x.name,
        party_type: x.party_type,
        contact_name: x.contact_name,
        contact_email: x.contact_email,
        contact_phone: x.contact_phone,
        crm_company_id: x.crm_company_id,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A plan (`plans`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsPlan {
    /// Its id (empty for a new one).
    pub id: String,
    /// What it is.
    pub title: String,
    /// `draft`, `proposed`, `active`, `completed`, `archived`.
    pub status: String,
    /// `manual` or `helm`.
    pub origin: String,
    /// When it was activated.
    pub activated_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_plan_out(x: dutiva_core::ops_work::OpsPlan) -> OpsPlan {
    OpsPlan {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        title: x.title,
        status: x.status,
        origin: x.origin,
        activated_at: x.activated_at,
        created_at: x.created_at,
    }
}

fn ops_plan_in(x: OpsPlan) -> dutiva_core::ops_work::OpsPlan {
    dutiva_core::ops_work::OpsPlan {
        id: x.id,
        title: x.title,
        status: x.status,
        origin: x.origin,
        activated_at: x.activated_at,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// One step of a plan (`plan_steps`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsPlanStep {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its plan.
    pub plan_id: String,
    /// Its place, from 1 (0 for a new step: after the last).
    pub position: u32,
    /// What to do.
    pub title: String,
    /// Days after the plan starts that it is due (0 to 3650).
    pub offset_days: u32,
    /// Who does it by default.
    pub default_assignee_member_id: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_plan_step_out(x: dutiva_core::ops_work::OpsPlanStep) -> OpsPlanStep {
    OpsPlanStep {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        plan_id: x.plan_id,
        position: x.position,
        title: x.title,
        offset_days: x.offset_days,
        default_assignee_member_id: x.default_assignee_member_id,
        created_at: x.created_at,
    }
}

fn ops_plan_step_in(x: OpsPlanStep) -> dutiva_core::ops_work::OpsPlanStep {
    dutiva_core::ops_work::OpsPlanStep {
        id: x.id,
        plan_id: x.plan_id,
        position: x.position,
        title: x.title,
        offset_days: x.offset_days,
        default_assignee_member_id: x.default_assignee_member_id,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A shareholding (`gov_shareholders`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsShareholder {
    /// Its id (empty for a new one).
    pub id: String,
    /// The entity.
    pub entity_id: String,
    /// The holder (a party).
    pub party_id: String,
    /// The class (`common` when blank).
    pub share_class: String,
    /// How many shares, exact (four places at most).
    pub share_count: String,
    /// The share of the entity (0 to 100).
    pub ownership_pct: Option<String>,
    /// As of (today when blank).
    pub as_of: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_shareholder_out(x: dutiva_core::ops_governance::OpsShareholder) -> OpsShareholder {
    OpsShareholder {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        entity_id: x.entity_id,
        party_id: x.party_id,
        share_class: x.share_class,
        share_count: x.share_count,
        ownership_pct: x.ownership_pct,
        as_of: x.as_of,
        created_at: x.created_at,
    }
}

fn ops_shareholder_in(x: OpsShareholder) -> dutiva_core::ops_governance::OpsShareholder {
    dutiva_core::ops_governance::OpsShareholder {
        id: x.id,
        entity_id: x.entity_id,
        party_id: x.party_id,
        share_class: x.share_class,
        share_count: x.share_count,
        ownership_pct: x.ownership_pct,
        as_of: x.as_of,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A task (`tasks`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsTask {
    /// Its id (empty for a new one).
    pub id: String,
    /// What to do.
    pub title: String,
    /// Who does it (a team member's id).
    pub assignee_member_id: Option<String>,
    /// When it is due (RFC 3339).
    pub due_at: Option<String>,
    /// `open`, `in_progress`, `blocked`, `done`, `cancelled`.
    pub status: String,
    /// `low`, `normal`, `high`, `urgent`.
    pub priority: String,
    /// Where it came from: `plan_step`, `workflow_run`, `filing`.
    pub source_type: Option<String>,
    /// The row it came from.
    pub source_id: Option<String>,
    /// It recurs every this many units (none: once).
    pub recurrence_every: Option<u32>,
    /// `day`, `week`, `month`, `year`.
    pub recurrence_unit: String,
    /// The last day it recurs (`YYYY-MM-DD`).
    pub recurrence_until: Option<String>,
    /// Due before now and still open (derived on read, never stored).
    pub overdue: bool,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_task_out(x: dutiva_core::ops_work::OpsTask) -> OpsTask {
    OpsTask {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        title: x.title,
        assignee_member_id: x.assignee_member_id,
        due_at: x.due_at,
        status: x.status,
        priority: x.priority,
        source_type: x.source_type,
        source_id: x.source_id,
        recurrence_every: x.recurrence_every,
        recurrence_unit: x.recurrence_unit,
        recurrence_until: x.recurrence_until,
        overdue: x.overdue,
        created_at: x.created_at,
    }
}

fn ops_task_in(x: OpsTask) -> dutiva_core::ops_work::OpsTask {
    dutiva_core::ops_work::OpsTask {
        id: x.id,
        title: x.title,
        assignee_member_id: x.assignee_member_id,
        due_at: x.due_at,
        status: x.status,
        priority: x.priority,
        source_type: x.source_type,
        source_id: x.source_id,
        recurrence_every: x.recurrence_every,
        recurrence_unit: x.recurrence_unit,
        recurrence_until: x.recurrence_until,
        overdue: x.overdue,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

/// A workflow (`workflows`): steps that recur.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record, Default)]
pub struct OpsWorkflow {
    /// Its id (empty for a new one).
    pub id: String,
    /// What it is.
    pub title: String,
    /// Its steps' titles, in order.
    pub steps: Vec<String>,
    /// It recurs every this many units (none: by hand only).
    pub recurrence_every: Option<u32>,
    /// `day`, `week`, `month`, `year`.
    pub recurrence_unit: String,
    /// The last day it recurs.
    pub recurrence_until: Option<String>,
    /// Whether it fires.
    pub active: bool,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

fn ops_workflow_out(x: dutiva_core::ops_work::OpsWorkflow) -> OpsWorkflow {
    OpsWorkflow {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        title: x.title,
        steps: x.steps,
        recurrence_every: x.recurrence_every,
        recurrence_unit: x.recurrence_unit,
        recurrence_until: x.recurrence_until,
        active: x.active,
        created_at: x.created_at,
    }
}

fn ops_workflow_in(x: OpsWorkflow) -> dutiva_core::ops_work::OpsWorkflow {
    dutiva_core::ops_work::OpsWorkflow {
        id: x.id,
        title: x.title,
        steps: x.steps,
        recurrence_every: x.recurrence_every,
        recurrence_unit: x.recurrence_unit,
        recurrence_until: x.recurrence_until,
        active: x.active,
        created_at: x.created_at,
        sync: dutiva_core::ops::OpsSyncState::default(),
    }
}

pub use dutiva_types::ops::{
    OpsAccountBalance, OpsAttachment, OpsAuditEvent, OpsChatLine, OpsExportFile, OpsHelmDraft,
    OpsHelmMemory, OpsHelmMessage, OpsHelmOutcome, OpsHelmPlanStep, OpsHelmProposal, OpsHelmReply,
    OpsHelmSettled, OpsHelmSource, OpsHelmSummary, OpsHelmThread, OpsHelmTool, OpsHelmTools,
    OpsHelmTurn, OpsInvitation, OpsOwnModel, OpsRecentItem, OpsRecordKind, OpsRecordRef,
    OpsTeamMember, OpsWorkflowRun,
};

// UniFFI's remote records mirror the shared Ops types. Their shapes
// are compile-checked and no conversion glue is needed.

/// An account's balance: the exact sum of its recorded movements.
#[uniffi::remote(Record)]
pub struct OpsAccountBalance {
    /// The account.
    pub account_id: String,
    /// The sum, exact decimal text (`1234.50`, `-0.30`).
    pub balance: String,
    /// Its currency (ISO 4217).
    pub currency: String,
}

/// A file the member attaches to a message for Helm.
#[uniffi::remote(Record)]
pub struct OpsAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}

/// One entry of the organization's audit trail (owners and admins).
#[uniffi::remote(Record)]
pub struct OpsAuditEvent {
    /// Its id.
    pub id: String,
    /// Who did it (an account id), if known.
    pub actor_user_id: Option<String>,
    /// `insert`, `update`, `delete` or `export`.
    pub action: String,
    /// The table it touched.
    pub entity_type: String,
    /// The row it touched.
    pub entity_id: Option<String>,
    /// What changed, as the server's JSON (`{"changed": [...]}` and a
    /// lifecycle column's from and to).
    pub detail: String,
    /// When.
    pub created_at: Option<String>,
}

/// One line of a turn for a model on this device or the member's own.
#[uniffi::remote(Record)]
pub struct OpsChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A file an export made, ready to share.
#[uniffi::remote(Record)]
pub struct OpsExportFile {
    /// Its name (`crm_companies.csv`).
    pub name: String,
    /// Its media type (`text/csv`).
    pub mime: String,
    /// Its text.
    pub text: String,
}

/// Something Helm drafted for a form: it landed as a draft on the server
/// (read back here), or nothing at all for a crisis turn.
#[uniffi::remote(Record)]
pub struct OpsHelmDraft {
    /// `comms`, `document`, `plan`, or `crisis` (the fixed reply in
    /// `crisis_reply`; nothing written).
    pub kind: String,
    /// The draft's id (a comms draft, a document, a plan).
    pub id: Option<String>,
    /// Its subject or title.
    pub title: String,
    /// Its words in English (a document's text).
    pub body_en: String,
    /// Its words in French.
    pub body_fr: String,
    /// A comms draft's recipient.
    pub to_address: String,
    /// A comms draft's channel.
    pub channel: String,
    /// The `mailto:` for the member's own mail (a comms draft).
    pub mailto: Option<String>,
    /// A document's first version.
    pub version_id: Option<String>,
    /// A plan's steps.
    pub steps: Vec<OpsHelmPlanStep>,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// The crisis is about someone else.
    pub others: bool,
}

/// A memory Helm proposes; a draft until a person keeps it.
#[uniffi::remote(Record)]
pub struct OpsHelmMemory {
    /// Its id.
    pub id: String,
    /// `preference`, `fact`, `process`, `party`.
    pub kind: String,
    /// What it is about.
    pub key: String,
    /// What it says.
    pub value: String,
    /// `mine` or `org`.
    pub scope: String,
}

/// One message in a conversation with Helm.
#[uniffi::remote(Record)]
pub struct OpsHelmMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
    /// The server's id for this message (an assistant turn's undo and
    /// feedback).
    pub message_id: Option<String>,
    /// What Helm did with the turn's actions.
    pub outcomes: Vec<OpsHelmOutcome>,
    /// What the reply stood on.
    pub sources: Vec<OpsHelmSource>,
    /// The member's rating: `1`, `-1`, or none.
    pub feedback: Option<i32>,
}

/// What Helm did with one action of a turn (the server's outcome).
#[uniffi::remote(Record)]
pub struct OpsHelmOutcome {
    /// `draft` (it ran and landed as a draft), `proposal` (a commit waiting
    /// for a person's confirm) or `refused` (the gate's refusal).
    pub kind: String,
    /// The tool (`comms.draft`, `tasks.create`, …).
    pub tool_id: String,
    /// A draft went through.
    pub ok: bool,
    /// What it does, in English (written from the tool and its params,
    /// never the model's prose).
    pub summary_en: String,
    /// What it does, in French.
    pub summary_fr: String,
    /// The table a draft wrote.
    pub ref_table: Option<String>,
    /// The row a draft wrote.
    pub ref_id: Option<String>,
    /// A proposal's id, for its confirm.
    pub proposal_id: Option<String>,
    /// A proposal's status as last read: `proposed`, `confirmed`,
    /// `executed`, `failed`, `dismissed`.
    pub status: String,
    /// A refusal's or a failure's code (`not_in_tier`, `bad_params`, …).
    pub error: Option<String>,
    /// A draft undone since.
    pub undone: bool,
}

/// A plan step Helm drafted.
#[uniffi::remote(Record)]
pub struct OpsHelmPlanStep {
    /// Its title.
    pub title: String,
    /// Days after the plan's start.
    pub offset_days: i32,
}

/// A proposal Helm filed (read here, synced read only; settled through Helm:
/// `Core::ops_helm_confirm`, `Core::ops_helm_dismiss`).
#[uniffi::remote(Record)]
pub struct OpsHelmProposal {
    /// Its id.
    pub id: String,
    /// The member it is for; none for an organization-wide one.
    pub member_id: Option<String>,
    /// The tool it would run.
    pub tool_id: String,
    /// What it would do, in English.
    pub summary_en: String,
    /// What it would do, in French.
    pub summary_fr: String,
    /// `proposed`, `confirmed`, `dismissed`, `executed`, `failed`.
    pub status: String,
    /// `chat` or `sweep`.
    pub origin: String,
    /// When it was filed.
    pub created_at: Option<String>,
    /// When it left `proposed`.
    pub decided_at: Option<String>,
    /// The database's code for a proposal that `failed` (its `result.error`).
    #[serde(skip)]
    pub error: Option<String>,
    /// Whether this member may confirm it: a commit is never a viewer's or a
    /// consultant's (the server's gate runs again on the confirm).
    #[serde(skip)]
    pub may_confirm: bool,
    /// Whether this member may dismiss it: their own, or an organization-wide
    /// one unless they are a viewer or a consultant (`proposal_by_server`).
    #[serde(skip)]
    pub may_dismiss: bool,
}

/// What a message to Helm gave back.
#[uniffi::remote(Record)]
pub struct OpsHelmReply {
    /// `reply`, or `crisis` (show the fixed reply and the crisis card;
    /// nothing was sent or kept).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn).
    pub thread_id: Option<String>,
    /// Helm's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// The crisis is about someone else (911 first).
    pub others: bool,
    /// The assistant message's id on the server.
    pub message_id: Option<String>,
    /// What Helm did with the turn's actions.
    pub outcomes: Vec<OpsHelmOutcome>,
    /// What the reply stood on.
    pub sources: Vec<OpsHelmSource>,
    /// Next things to ask, as he offers them (not kept).
    pub suggests: Vec<String>,
}

/// A proposal settled through Helm.
#[uniffi::remote(Record)]
pub struct OpsHelmSettled {
    /// The proposal.
    pub proposal_id: String,
    /// `executed`, `failed` or `dismissed`.
    pub status: String,
    /// A failure's code (the database's, in the core's words).
    pub error: Option<String>,
}

/// What a reply stood on.
#[uniffi::remote(Record)]
pub struct OpsHelmSource {
    /// `read` (a read the turn made) or `record` (a record the reply names).
    pub kind: String,
    /// A read's tool.
    pub tool_id: String,
    /// How many rows a read found.
    pub count: u32,
    /// A record's table.
    pub table: String,
    /// A record's id.
    pub id: String,
    /// What a person would call the record.
    pub label: String,
}

/// A module's or the organization's summary: the server's counts, worded.
#[uniffi::remote(Record)]
pub struct OpsHelmSummary {
    /// `overview` or a module.
    pub scope: String,
    /// The server's counts, as its JSON (money as decimal text per currency).
    pub stats: String,
    /// The opening words.
    pub intro: String,
    /// `model` (a model worded the counts, every figure checked) or `lines`
    /// (the fixed line over the counts).
    pub source: String,
}

/// One conversation with Helm.
#[uniffi::remote(Record)]
pub struct OpsHelmThread {
    /// Its id (`local-…` for one kept on this device only).
    pub id: String,
    /// Its title (the server's, the member's, or its first words).
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only (a `device` or `own` conversation).
    pub local: bool,
}

/// One tool Helm is told of.
#[uniffi::remote(Record)]
pub struct OpsHelmTool {
    /// Its id (`work.tasks`).
    pub id: String,
    /// `read`, `draft` or `commit`.
    pub risk: String,
    /// Its module, if it has one.
    pub module: Option<String>,
}

/// What this member's Helm is told of (the server's choice, by tier).
#[uniffi::remote(Record)]
pub struct OpsHelmTools {
    /// The member's role.
    pub role: String,
    /// `viewer`, `member`, `governing` or `consultant`.
    pub tier: String,
    /// The tools.
    pub tools: Vec<OpsHelmTool>,
}

/// A turn to run on this device's model.
#[uniffi::remote(Record)]
pub struct OpsHelmTurn {
    /// `turn` (run `lines` on the device's model) or `crisis` (show the
    /// fixed reply; run nothing).
    pub kind: String,
    /// The crisis is about someone else.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// What the model reads.
    pub lines: Vec<OpsChatLine>,
}

/// An invitation to the active organization, waiting to be claimed.
#[uniffi::remote(Record)]
pub struct OpsInvitation {
    /// Its id.
    pub id: String,
    /// The address invited (lower-cased).
    pub email: String,
    /// The role it gives.
    pub role: String,
    /// A consultant's modules.
    pub granted_modules: Vec<String>,
    /// The membership's window once claimed.
    pub access_expires_at: Option<String>,
    /// When the invitation itself lapses.
    pub expires_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
}

/// The member's own model for Helm, as kept (never its key).
#[uniffi::remote(Record)]
pub struct OpsOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it, under its terms.
    pub cloud: bool,
}

/// One recently changed record, for Home.
#[uniffi::remote(Record)]
pub struct OpsRecentItem {
    /// `document` or `knowledge`.
    pub kind: String,
    /// Its id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// When it last changed (or was made).
    pub at: String,
}

/// A kind of record, as the server names its table: what the app asks the
/// core instead of keeping its own list.
#[uniffi::remote(Record)]
pub struct OpsRecordKind {
    /// The core's code (`company`, `filing`): what a delete names.
    pub kind: String,
    /// The server's table (`crm_companies`): what a link or an approval names.
    pub table: String,
    /// The modules that reach it (an entity and a party: finance or
    /// governance).
    pub modules: Vec<String>,
    /// Whether a document may be linked to it (`document_links`).
    pub linkable: bool,
    /// Whether an approval may be asked of it (`approvals`).
    pub approvable: bool,
    /// What this member may do with it: `read`, `write` (add and edit),
    /// `delete`; empty out of reach.
    pub reach: Vec<String>,
}

/// A stored record by its id and what a person would call it.
#[uniffi::remote(Record)]
pub struct OpsRecordRef {
    /// Its id.
    pub id: String,
    /// Its title (a name, a subject, a party's name, an amount with its
    /// currency).
    pub title: String,
}

/// A member of the active organization's team, as the last sync read it.
#[uniffi::remote(Record)]
pub struct OpsTeamMember {
    /// The membership's id (`organization_members.id`): what an assignee,
    /// an owner or an author names.
    pub id: String,
    /// The person's account id: what the team's calls name.
    pub user_id: String,
    /// The address they sign in with.
    pub email: String,
    /// The name they give themselves (blank when not given).
    pub display_name: String,
    /// Their role.
    pub role: String,
    /// A consultant's modules.
    pub granted_modules: Vec<String>,
    /// When their access ends, if it does.
    pub access_expires_at: Option<String>,
    /// When they joined.
    pub joined_at: Option<String>,
}

/// One firing of a workflow (`workflow_runs`), written by the server.
#[uniffi::remote(Record)]
pub struct OpsWorkflowRun {
    /// Its id.
    pub id: String,
    /// Its workflow.
    pub workflow_id: String,
    /// When it fired.
    pub fired_at: Option<String>,
    /// `running`, `done`, `failed`.
    pub status: String,
    /// A failed run's error.
    pub error: Option<String>,
    /// What a run started by hand is about: a linkable table
    /// (`OPS_LINKABLE`)…
    pub subject_type: Option<String>,
    /// …and its row.
    pub subject_id: Option<String>,
    /// Who started it (an account id); none for the sweep.
    pub created_by: Option<String>,
}

// ------------------------------------------------- Helm (ops_helm.rs)

// ── Dutiva Library (ADR-0028): the shelf ─────────────────────────────

pub use dutiva_core::shelf::{
    ShelfBox, ShelfChapter, ShelfCollection, ShelfEdit, ShelfFile, ShelfFilter, ShelfFragment,
    ShelfHit, ShelfImport, ShelfItem, ShelfPiece, ShelfPosition, ShelfSettings, ShelfSpan,
    ShelfStream, ShelfUsage,
};
pub use dutiva_core::shelf_own::{OwnSite, OwnSync};

// UniFFI's remote records mirror the shared facade types. The shapes are
// compile-checked because deserialization constructs those types; unlike
// the old adapter records, no field-by-field conversion is needed.
/// A book's chapter, as the reader shows it.
#[uniffi::remote(Record)]
pub struct ShelfChapter {
    /// Its heading, or empty.
    pub title: String,
    /// Its paragraphs, separated by blank lines.
    pub text: String,
}
/// One item, as the app shows it.
#[uniffi::remote(Record)]
pub struct ShelfItem {
    /// Its id (a UUID).
    pub id: String,
    /// The shelf's kind word.
    pub kind: String,
    /// Its media type, judged from its bytes.
    pub mime: String,
    /// Whether this app opens it.
    pub playable: bool,
    /// What the person calls it.
    pub title: String,
    /// The name of the file it came from.
    pub file_name: String,
    /// The file's size in bytes.
    pub size: u64,
    /// Where it is kept: `device` (this build keeps nothing else).
    pub place: String,
    /// Its format: 1 (`shelf@1`, one sealed file) or 2 (`shelf@2`,
    /// chunks the library stores once).
    pub format: u8,
    /// How it is stored: `none`, `jpeg_jxl` or `png_jxl_pixels`. Unless
    /// `none`, its pieces are JPEG XL and reading it whole goes through
    /// the facade's `shelf_original`.
    pub transform: String,
    /// Its tags, in the order given.
    pub tags: Vec<String>,
    /// The person's notes on it.
    pub notes: String,
    /// A book's author, or whoever made it.
    pub author: Option<String>,
    /// A document's pages, when read at import.
    pub pages: Option<u32>,
    /// Where it was left off, if it was opened.
    pub left_off: Option<ShelfPosition>,
    /// Whether it has a thumbnail.
    pub has_thumbnail: bool,
    /// The ids of the collections it is in.
    pub collections: Vec<String>,
    /// When it was kept (RFC 3339).
    pub added_at: String,
    /// When its fields last changed.
    pub updated_at: String,
    /// When it went to Recently deleted.
    pub deleted_at: Option<String>,
    /// When Recently deleted removes it for good.
    pub purge_at: Option<String>,
}
/// Where an item was left off: a place the viewer understands (a page, a
/// time in milliseconds, a chapter and paragraph), and how far through.
#[uniffi::remote(Record)]
pub struct ShelfPosition {
    /// Where, as the viewer that left it understands it.
    pub locator: String,
    /// 0 to 1.
    pub fraction: f64,
    /// When it was left there.
    pub at: String,
}
/// An import under way: what to call with each chunk.
#[uniffi::remote(Record)]
pub struct ShelfImport {
    /// The new item's id.
    pub id: String,
    /// The shelf's kind word.
    pub kind: String,
    /// Its media type, judged from its bytes.
    pub mime: String,
    /// How many slices to hand over, in order.
    pub slices: u32,
    /// Every slice's size but the last's.
    pub slice_size: u32,
}
/// A file the app keeps for the library: its name and its sealed bytes.
#[uniffi::remote(Record)]
pub struct ShelfFile {
    /// `<chunk id>.chunk`, or `<item>.shelf` for a `shelf@1` item.
    pub name: String,
    /// Its sealed bytes.
    pub bytes: Vec<u8>,
}
/// One piece of an item, in order: which file to read, where, and how
/// much it opens to.
#[uniffi::remote(Record)]
pub struct ShelfPiece {
    /// The file it is in.
    pub file: String,
    /// Where it starts in that file.
    pub offset: u64,
    /// How many sealed bytes to read; 0 for the whole file (a `shelf@2`
    /// chunk, whose size recompaction may change).
    pub length: u32,
    /// How many bytes of the item it opens to.
    pub plain: u32,
}
/// Where a sealed chunk sits in its item's file.
#[uniffi::remote(Record)]
pub struct ShelfSpan {
    /// Its first byte in the item's file.
    pub offset: u64,
    /// Its length, sealed.
    pub length: u32,
}
/// What to show and how to sort.
#[uniffi::remote(Record)]
pub struct ShelfFilter {
    /// A shelf kind, or every kind.
    pub kind: Option<String>,
    /// A collection's id, or every item.
    pub collection: Option<String>,
    /// `added` (newest first, the default), `title`, or `opened` (left
    /// off most recently first, unopened last).
    pub sort: Option<String>,
}
/// An edit to an item's own fields.
#[uniffi::remote(Record)]
pub struct ShelfEdit {
    /// What the person calls it.
    pub title: String,
    /// Its tags, in the order given.
    pub tags: Vec<String>,
    /// The person's notes on it.
    pub notes: String,
    /// A book's author, or whoever made it.
    pub author: Option<String>,
}
/// A search result: the item and the words around what matched.
#[uniffi::remote(Record)]
pub struct ShelfHit {
    /// The item.
    pub item: ShelfItem,
    /// The words around what matched.
    pub snippet: String,
}
/// A collection, with how many items (not deleted) it holds.
#[uniffi::remote(Record)]
pub struct ShelfCollection {
    /// Its id (a UUID).
    pub id: String,
    /// Its name.
    pub name: String,
    /// How many items it holds.
    pub items: u32,
}
/// A top-level box of an MP4 file, as its header says.
#[uniffi::remote(Record)]
pub struct ShelfBox {
    /// Its four-letter type.
    pub kind: String,
    /// Its header's length: 8, or 16 with a 64-bit size.
    pub header: u32,
    /// Its whole size, header included; 0 runs to the end of the file.
    pub size: u64,
}
/// A stream opened for playing: what Media Source Extensions take.
#[uniffi::remote(Record)]
pub struct ShelfStream {
    /// `video/mp4; codecs="…"` or `audio/mp4; codecs="…"`.
    pub mime: String,
    /// The init segment, appended first.
    pub init: Vec<u8>,
    /// How long it plays, in milliseconds.
    pub duration_ms: u64,
    /// Each fragment's start, in milliseconds.
    pub starts_ms: Vec<u64>,
}
/// One fragment: `head`, then the original file's `ranges`, in order.
#[uniffi::remote(Record)]
pub struct ShelfFragment {
    /// The fragment's `moof` and its `mdat` header.
    pub head: Vec<u8>,
    /// Where its samples are in the item's (decrypted) file.
    pub ranges: Vec<ShelfSpan>,
}
/// Library's settings that the core keeps.
#[uniffi::remote(Record)]
pub struct ShelfSettings {
    /// Whether this build repacks JPEGs and PNGs as JPEG XL (it has
    /// libjxl's encoder): a browser's doesn't.
    pub can_transform: bool,
    /// Whether the person agreed that a PNG may be kept as its pixels
    /// (an exported PNG then shows the same image but may differ byte for
    /// byte from the one kept). Off until they agree.
    pub png_pixels: bool,
}
/// What the library holds on this device.
#[uniffi::remote(Record)]
pub struct ShelfUsage {
    /// How many items it holds.
    pub items: u32,
    /// The files' sizes, Recently deleted left out.
    pub bytes: u64,
    /// How many items are in Recently deleted.
    pub deleted_items: u32,
    /// Their files' sizes.
    pub deleted_bytes: u64,
    /// What the device stores for the whole library after `shelf@2`
    /// (compression and chunks kept once), sealed, Recently deleted
    /// included.
    pub stored: u64,
}

/// The person's own storage, as the settings screen shows it: everything
/// but the secret, which `has_key` reports.
#[uniffi::remote(Record)]
pub struct OwnSite {
    /// The endpoint as typed (`https://…`, or `http://` a private address).
    pub url: String,
    /// The bucket.
    pub bucket: String,
    /// The key prefix the person chose, or the default.
    pub prefix: String,
    /// The signing region (`us-east-1` for `MinIO` and Garage).
    pub region: String,
    /// The access key id (the secret half is never read back).
    pub key_id: String,
    /// A secret is kept.
    pub has_key: bool,
    /// New items go to `own` by default.
    pub by_default: bool,
}
/// What an own-storage sync did.
#[uniffi::remote(Record)]
pub struct OwnSync {
    /// Item or collection records written to the server.
    pub pushed: u32,
    /// Records pulled and applied.
    pub pulled: u32,
    /// Remote objects removed (forgets and swept chunks).
    pub removed: u32,
}

#[uniffi::export]
impl DutivaCore {}

// ── How much the assistant may do (ADR-0034; agent.rs) ───────────────

pub use dutiva_core::agent::{AgentCap, AgentProposal, AgentRun, AgentSettings, AgentStep};

// UniFFI's remote records mirror the shared assistant types. As with
// Library's records, their shapes are compile-checked and no conversion
// glue is needed.

/// The person's choices, as the settings screen shows them.
#[uniffi::remote(Record)]
pub struct AgentSettings {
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
#[uniffi::remote(Record)]
pub struct AgentCap {
    /// One of `KINDS`.
    pub kind: String,
    /// The most it may do.
    pub level: String,
}

/// One proposal, pending or decided.
#[uniffi::remote(Record)]
pub struct AgentProposal {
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
#[uniffi::remote(Record)]
pub struct AgentStep {
    /// What the step does, a code the app words.
    pub action: String,
    /// The names the app words it with.
    pub args: Vec<String>,
}

/// What one run did.
#[uniffi::remote(Record)]
pub struct AgentRun {
    /// Proposals made and left for the person.
    pub proposed: u32,
    /// Proposals made and applied by the rule.
    pub done: u32,
    /// Pending proposals that expired.
    pub expired: u32,
}

#[uniffi::export]
impl DutivaCore {
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings> {
        Ok(self.0.agent_settings()?)
    }

    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings> {
        Ok(self.0.agent_set_level(&level)?)
    }

    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_paused(paused)?)
    }

    /// Lets a kind of action run on its own, or stops it.
    /// `rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }

    /// How many actions of one kind may run on their own in a day.
    /// `rejected` (`out_of_range`).
    pub fn agent_set_daily_max(&self, max: u32) -> Result<AgentSettings> {
        Ok(self.0.agent_set_daily_max(max)?)
    }

    /// How far a kind of action may go now: `off`, `suggest`, `prepare`
    /// or `act`. `rejected` (`unknown_kind`).
    pub fn agent_effective(&self, kind: String) -> Result<String> {
        Ok(self.0.agent_effective(&kind)?.as_str().to_owned())
    }

    /// HR: how far the organization lets its members' assistants go, kind
    /// by kind (only the kinds it lowers).
    pub fn hr_agent_ceiling(&self) -> Result<Vec<AgentCap>> {
        Ok(self.0.hr_agent_ceiling()?)
    }

    /// HR: sets the organization's ceiling (an admin's; queued with its
    /// settings). `rejected` (`unknown_kind`, `unknown_level`); `InvalidHr`
    /// (`not_allowed`).
    pub fn hr_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>> {
        Ok(self.0.hr_set_agent_ceiling(&caps)?)
    }

    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun> {
        Ok(self.0.agent_run()?)
    }

    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun> {
        Ok(self.0.agent_ask()?)
    }

    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_proposals()?)
    }

    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_log(limit)?)
    }

    /// Applies a pending proposal, as the person. `rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_approve(&id)?)
    }

    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_decline(&id)?)
    }

    /// Takes back what a proposal did. `rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_undo(&id)?)
    }

    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal> {
        Ok(self.0.agent_later(&id, days)?)
    }

    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings> {
        Ok(self.0.agent_mute(&id)?)
    }

    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings> {
        Ok(self.0.agent_unmute(&action)?)
    }

    /// The weekly look's day, 1 (Monday) to 7, or none. `rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings> {
        Ok(self.0.agent_set_weekly(day)?)
    }
}

/// Careers' product core (ADR-0031). Thread-safe; hold one for the app's
/// lifetime. This is Careers' owned facade; the monolithic [`DutivaCore`]
/// remains while the other products and compatibility surface move.
#[derive(uniffi::Object)]
pub struct CareersCore(dutiva_core::CareersCore);

#[uniffi::export]
impl CareersCore {
    /// Opens Dutiva Careers against HR's project: a candidate's own records
    /// and the public board, in a vault of its own.
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core =
            dutiva_core::CareersCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// Emails a sign-in code.
    ///
    /// # Errors
    /// `Offline`, `Rejected`.
    pub fn request_code(&self, email: String) -> Result<()> {
        Ok(self.0.request_code(&email)?)
    }

    /// Signs in with the emailed code.
    ///
    /// # Errors
    /// `Rejected` for a wrong or expired code.
    pub fn verify_code(&self, email: String, code: String) -> Result<()> {
        Ok(self.0.verify_code(&email, &code)?)
    }

    /// Signs in from the emailed link's landing URL — its fragment carries
    /// the session tokens.
    ///
    /// # Errors
    /// `Rejected` when the URL has no usable tokens, `SignedOut` when the
    /// server refuses them.
    pub fn accept_link(&self, url: String) -> Result<()> {
        Ok(self.0.accept_link(&url)?)
    }

    /// The signed-in email, if any. Works offline.
    ///
    /// # Errors
    /// A store failure.
    pub fn signed_in_email(&self) -> Result<Option<String>> {
        Ok(self.0.signed_in_email()?)
    }

    /// Signs out and erases this device's copy, unsynced entries included.
    ///
    /// # Errors
    /// A store failure.
    pub fn sign_out(&self) -> Result<()> {
        Ok(self.0.sign_out()?)
    }

    /// Sends queued entries in order, then refreshes the device's copy.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn sync(&self) -> Result<SyncResult> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }

    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings> {
        Ok(self.0.agent_settings()?)
    }

    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings> {
        Ok(self.0.agent_set_level(&level)?)
    }

    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_paused(paused)?)
    }

    /// Lets a kind of action run on its own, or stops it.
    /// `rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }

    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun> {
        Ok(self.0.agent_run()?)
    }

    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun> {
        Ok(self.0.agent_ask()?)
    }

    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_proposals()?)
    }

    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_log(limit)?)
    }

    /// Applies a pending proposal, as the person. `rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_approve(&id)?)
    }

    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_decline(&id)?)
    }

    /// Takes back what a proposal did. `rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_undo(&id)?)
    }

    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal> {
        Ok(self.0.agent_later(&id, days)?)
    }

    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings> {
        Ok(self.0.agent_mute(&id)?)
    }

    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings> {
        Ok(self.0.agent_unmute(&action)?)
    }

    /// The weekly look's day, 1 (Monday) to 7, or none. `rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings> {
        Ok(self.0.agent_set_weekly(day)?)
    }

    /// The candidate's profile (offline); none before they make one.
    pub fn careers_profile(&self) -> Result<Option<CareersProfile>> {
        Ok(self.0.careers_profile()?.map(careers_profile_out))
    }
    /// Saves the candidate's profile, queued; its id.
    pub fn careers_save_profile(&self, profile: CareersProfile) -> Result<String> {
        Ok(self.0.careers_save_profile(careers_profile_in(profile))?)
    }
    /// The board for a filter, open on `today` (`YYYY-MM-DD`), offline.
    pub fn careers_board(
        &self,
        filter: CareersBoardFilter,
        today: String,
    ) -> Result<Vec<CareersPosting>> {
        Ok(self.0.careers_board(&filter, &today)?)
    }
    /// The board's filter choices, from the postings open on `today`.
    pub fn careers_board_facets(&self, today: String) -> Result<CareersFacets> {
        Ok(self.0.careers_board_facets(&today)?)
    }
    /// One posting as last read; none once it has left the board.
    pub fn careers_posting(&self, id: String) -> Result<Option<CareersPosting>> {
        Ok(self.0.careers_posting(&id)?)
    }
    /// The candidate's applications, newest first (offline).
    pub fn careers_applications(&self) -> Result<Vec<CareersApplication>> {
        Ok(self
            .0
            .careers_applications()?
            .into_iter()
            .map(careers_application_out)
            .collect())
    }
    /// Applies to a posting open on `today`, queued; an empty `resume`
    /// sends the profile's. The application's id.
    pub fn careers_apply(
        &self,
        posting_id: String,
        cover_letter: Option<String>,
        resume: String,
        today: String,
    ) -> Result<String> {
        Ok(self
            .0
            .careers_apply(&posting_id, cover_letter, &resume, &today)?)
    }
    /// Everything the candidate has here, as one JSON file (offline).
    pub fn careers_export(&self) -> Result<String> {
        Ok(self.0.careers_export()?)
    }
    /// Deletes the candidate's profile and its applications (online).
    pub fn careers_delete_profile(&self) -> Result<()> {
        Ok(self.0.careers_delete_profile()?)
    }
    /// The job-search agent's settings, as last read.
    pub fn careers_agent_settings(&self) -> Result<CareersAgentSettings> {
        Ok(careers_agent_out(self.0.careers_agent_settings()?))
    }
    /// Saves the agent's settings, queued.
    pub fn careers_save_agent_settings(&self, settings: CareersAgentSettings) -> Result<()> {
        Ok(self
            .0
            .careers_save_agent_settings(&careers_agent_in(settings))?)
    }
    /// The candidate agrees, in the consent wording of `version`, to
    /// applications sent on their behalf, up to `daily_cap` a day.
    pub fn careers_consent_auto_submit(&self, version: String, daily_cap: u32) -> Result<()> {
        Ok(self.0.careers_consent_auto_submit(&version, daily_cap)?)
    }
    /// Withdraws that consent: back to review.
    pub fn careers_withdraw_auto_submit(&self) -> Result<()> {
        Ok(self.0.careers_withdraw_auto_submit()?)
    }
    /// The packages the agent prepared, newest first.
    pub fn careers_agent_applications(&self) -> Result<Vec<CareersAgentApplication>> {
        Ok(self
            .0
            .careers_agent_applications()?
            .into_iter()
            .map(careers_package_out)
            .collect())
    }
    /// Skips a package still waiting, queued.
    pub fn careers_agent_skip(&self, id: String) -> Result<()> {
        Ok(self.0.careers_agent_skip(&id)?)
    }
    /// Asks the agent to search now (online).
    pub fn careers_agent_scan(&self) -> Result<CareersAgentScan> {
        Ok(self.0.careers_agent_scan()?)
    }
    /// Approves a package waiting for review (online); its new status.
    pub fn careers_agent_submit(&self, id: String) -> Result<String> {
        Ok(self.0.careers_agent_submit(&id)?)
    }
    /// One of the four tools on Dutiva's server (online).
    pub fn careers_tool(
        &self,
        tool: String,
        job_title: String,
        job_description: String,
        requirements: Vec<String>,
        resume: String,
    ) -> Result<CareersToolResult> {
        Ok(self
            .0
            .careers_tool(&tool, &job_title, &job_description, &requirements, &resume)?)
    }
    /// Where Claire thinks: `dutiva`, `device` or `own`.
    pub fn careers_claire_brain(&self) -> Result<String> {
        Ok(self.0.careers_claire_brain()?)
    }
    /// Chooses where Claire thinks.
    pub fn set_careers_claire_brain(&self, brain: String) -> Result<()> {
        Ok(self.0.set_careers_claire_brain(&brain)?)
    }
    /// Whether a local model may read the candidate's profile.
    pub fn careers_claire_shares_profile(&self) -> Result<bool> {
        Ok(self.0.careers_claire_shares_profile()?)
    }
    /// Turns sharing the profile with a local model on or off.
    pub fn set_careers_claire_shares_profile(&self, on: bool) -> Result<()> {
        Ok(self.0.set_careers_claire_shares_profile(on)?)
    }
    /// The candidate's own model, if one is kept.
    pub fn careers_claire_own_model(&self) -> Result<Option<CareersOwnModel>> {
        Ok(self.0.careers_claire_own_model()?)
    }
    /// Keeps the candidate's own model and, if given, their key.
    pub fn set_careers_claire_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<()> {
        Ok(self.0.set_careers_claire_own_model(&url, &model, key)?)
    }
    /// Forgets the candidate's own model and its key.
    pub fn clear_careers_claire_own_model(&self) -> Result<()> {
        Ok(self.0.clear_careers_claire_own_model()?)
    }
    /// The models an address serves.
    pub fn careers_claire_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>> {
        Ok(self.0.careers_claire_own_probe(&url, key)?)
    }
    /// Claire's conversations, newest first.
    pub fn careers_claire_threads(&self) -> Result<Vec<CareersClaireThread>> {
        Ok(self.0.careers_claire_threads()?)
    }
    /// One conversation's messages, oldest first.
    pub fn careers_claire_messages(&self, thread_id: String) -> Result<Vec<CareersClaireMessage>> {
        Ok(self.0.careers_claire_messages(&thread_id)?)
    }
    /// Reads Claire's conversations on Dutiva's server again (online).
    pub fn careers_claire_refresh(&self) -> Result<()> {
        Ok(self.0.careers_claire_refresh()?)
    }
    /// Sends the candidate's words to Claire; a crisis turn goes nowhere.
    pub fn careers_claire_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<CareersClaireReply> {
        Ok(self
            .0
            .careers_claire_send(thread_id.as_deref(), &text, &lang)?)
    }
    /// A turn for a model on this device; a crisis turn has no lines.
    pub fn careers_claire_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<CareersClaireTurn> {
        Ok(self
            .0
            .careers_claire_local_turn(thread_id.as_deref(), &text, &lang)?)
    }
    /// Files a device model's reply, kept on this device only.
    pub fn careers_claire_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
    ) -> Result<CareersClaireReply> {
        Ok(self
            .0
            .careers_claire_local_answer(thread_id.as_deref(), &text, &reply)?)
    }
    /// Forgets one conversation kept on this device.
    pub fn forget_careers_claire_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.forget_careers_claire_thread(&thread_id)?)
    }
    /// Withdraws one of the candidate's applications, queued.
    pub fn careers_withdraw(&self, id: String) -> Result<()> {
        Ok(self.0.careers_withdraw(&id)?)
    }
}

/// Press's product core (ADR-0031). Thread-safe; hold one for the app's
/// lifetime. This is Press's owned facade; the monolithic [`DutivaCore`]
/// remains while the other products and compatibility surface move.
#[derive(uniffi::Object)]
pub struct PressCore(dutiva_core::PressCore);

#[uniffi::export]
impl PressCore {
    /// Opens Dutiva Press: the member's organizations and their desks.
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core =
            dutiva_core::PressCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// Emails a sign-in code.
    ///
    /// # Errors
    /// `Offline`, `Rejected`.
    pub fn request_code(&self, email: String) -> Result<()> {
        Ok(self.0.request_code(&email)?)
    }
    /// Signs in with the emailed code.
    ///
    /// # Errors
    /// `Rejected` for a wrong or expired code.
    pub fn verify_code(&self, email: String, code: String) -> Result<()> {
        Ok(self.0.verify_code(&email, &code)?)
    }
    /// Signs in from the emailed link's landing URL — its fragment carries
    /// the session tokens.
    ///
    /// # Errors
    /// `Rejected` when the URL has no usable tokens, `SignedOut` when the
    /// server refuses them.
    pub fn accept_link(&self, url: String) -> Result<()> {
        Ok(self.0.accept_link(&url)?)
    }
    /// The signed-in email, if any. Works offline.
    ///
    /// # Errors
    /// A store failure.
    pub fn signed_in_email(&self) -> Result<Option<String>> {
        Ok(self.0.signed_in_email()?)
    }
    /// Signs out and erases this device's copy, unsynced entries included.
    ///
    /// # Errors
    /// A store failure.
    pub fn sign_out(&self) -> Result<()> {
        Ok(self.0.sign_out()?)
    }
    /// Sends queued entries in order, then refreshes the device's copy.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn sync(&self) -> Result<SyncResult> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    /// `rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun> {
        Ok(self.0.agent_ask()?)
    }
    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_proposals()?)
    }
    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Applies a pending proposal, as the person. `rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Takes back what a proposal did. `rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// The weekly look's day, 1 (Monday) to 7, or none. `rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings> {
        Ok(self.0.agent_set_weekly(day)?)
    }

    pub fn press_door(&self) -> Result<PressDoor> {
        Ok(press_door_out(self.0.press_door()?))
    }
    pub fn press_create_organization(&self, name: String) -> Result<PressDoor> {
        Ok(press_door_out(self.0.press_create_organization(&name)?))
    }
    pub fn press_leave_organization(&self) -> Result<PressDoor> {
        Ok(press_door_out(self.0.press_leave_organization()?))
    }
    pub fn press_memberships(&self) -> Result<Vec<PressMembership>> {
        Ok(self
            .0
            .press_memberships()?
            .into_iter()
            .map(press_membership_out)
            .collect())
    }
    pub fn press_active_membership(&self) -> Result<Option<PressMembership>> {
        Ok(self.0.press_active_membership()?.map(press_membership_out))
    }
    pub fn set_press_active_organization(&self, organization_id: String) -> Result<()> {
        Ok(self.0.set_press_active_organization(&organization_id)?)
    }
    pub fn press_campaigns(&self) -> Result<Vec<PressCampaign>> {
        Ok(self
            .0
            .press_campaigns()?
            .into_iter()
            .map(press_campaign_out)
            .collect())
    }
    pub fn press_save_campaign(&self, campaign: PressCampaign) -> Result<String> {
        Ok(self.0.press_save_campaign(&press_campaign_in(campaign))?)
    }
    pub fn press_content(&self) -> Result<Vec<PressContent>> {
        Ok(self
            .0
            .press_content()?
            .into_iter()
            .map(press_content_out)
            .collect())
    }
    pub fn press_save_content(&self, content: PressContent) -> Result<String> {
        Ok(self.0.press_save_content(&press_content_in(content))?)
    }
    pub fn press_releases(&self) -> Result<Vec<PressRelease>> {
        Ok(self
            .0
            .press_releases()?
            .into_iter()
            .map(press_release_out)
            .collect())
    }
    pub fn press_save_release(&self, release: PressRelease) -> Result<String> {
        Ok(self.0.press_save_release(&press_release_in(release))?)
    }
    pub fn press_outlets(&self) -> Result<Vec<PressOutlet>> {
        Ok(self
            .0
            .press_outlets()?
            .into_iter()
            .map(press_outlet_out)
            .collect())
    }
    pub fn press_save_outlet(&self, outlet: PressOutlet) -> Result<String> {
        Ok(self.0.press_save_outlet(&press_outlet_in(outlet))?)
    }
    pub fn press_contacts(&self) -> Result<Vec<PressContact>> {
        Ok(self
            .0
            .press_contacts()?
            .into_iter()
            .map(press_contact_out)
            .collect())
    }
    pub fn press_save_contact(&self, contact: PressContact) -> Result<String> {
        Ok(self.0.press_save_contact(&press_contact_in(contact))?)
    }
    pub fn press_pitches(&self) -> Result<Vec<PressPitch>> {
        Ok(self
            .0
            .press_pitches()?
            .into_iter()
            .map(press_pitch_out)
            .collect())
    }
    pub fn press_save_pitch(&self, pitch: PressPitch) -> Result<String> {
        Ok(self.0.press_save_pitch(&press_pitch_in(pitch))?)
    }
    pub fn press_mentions(&self) -> Result<Vec<PressMention>> {
        Ok(self
            .0
            .press_mentions()?
            .into_iter()
            .map(press_mention_out)
            .collect())
    }
    pub fn press_save_mention(&self, mention: PressMention) -> Result<String> {
        Ok(self.0.press_save_mention(&press_mention_in(mention))?)
    }
    pub fn press_publish_release(&self, id: String) -> Result<()> {
        Ok(self.0.press_publish_release(&id)?)
    }
    pub fn press_unpublish_release(&self, id: String) -> Result<()> {
        Ok(self.0.press_unpublish_release(&id)?)
    }
    pub fn press_pitch_mailto(&self, id: String, lang: String) -> Result<String> {
        Ok(self.0.press_pitch_mailto(&id, &lang)?)
    }
    pub fn press_mark_pitch_sent(&self, id: String, at: Option<String>) -> Result<()> {
        Ok(self.0.press_mark_pitch_sent(&id, at)?)
    }
    pub fn press_pitch_outcome(&self, id: String, outcome: String, note: String) -> Result<()> {
        Ok(self.0.press_pitch_outcome(&id, &outcome, &note)?)
    }
    pub fn press_calendar(
        &self,
        from: String,
        to: String,
        lang: String,
    ) -> Result<Vec<PressCalendarItem>> {
        Ok(self.0.press_calendar(&from, &to, &lang)?)
    }
    pub fn press_desk_counts(&self, today: String) -> Result<PressDeskCounts> {
        Ok(self.0.press_desk_counts(&today)?)
    }
    pub fn press_lists(&self) -> Result<Vec<PressList>> {
        Ok(self
            .0
            .press_lists()?
            .into_iter()
            .map(press_list_out)
            .collect())
    }
    pub fn press_save_list(&self, list: PressList) -> Result<String> {
        Ok(self.0.press_save_list(&press_list_in(list))?)
    }
    pub fn press_keywords(&self) -> Result<Vec<PressKeyword>> {
        Ok(self
            .0
            .press_keywords()?
            .into_iter()
            .map(press_keyword_out)
            .collect())
    }
    pub fn press_save_keyword(&self, keyword: PressKeyword) -> Result<String> {
        Ok(self.0.press_save_keyword(&press_keyword_in(keyword))?)
    }
    pub fn press_geo_prompts(&self) -> Result<Vec<PressGeoPrompt>> {
        Ok(self
            .0
            .press_geo_prompts()?
            .into_iter()
            .map(press_geo_prompt_out)
            .collect())
    }
    pub fn press_save_geo_prompt(&self, geo_prompt: PressGeoPrompt) -> Result<String> {
        Ok(self
            .0
            .press_save_geo_prompt(&press_geo_prompt_in(geo_prompt))?)
    }
    pub fn press_feeds(&self) -> Result<Vec<PressFeed>> {
        Ok(self
            .0
            .press_feeds()?
            .into_iter()
            .map(press_feed_out)
            .collect())
    }
    pub fn press_save_feed(&self, feed: PressFeed) -> Result<String> {
        Ok(self.0.press_save_feed(&press_feed_in(feed))?)
    }
    pub fn press_briefs(&self) -> Result<Vec<PressBrief>> {
        Ok(self
            .0
            .press_briefs()?
            .into_iter()
            .map(press_brief_out)
            .collect())
    }
    pub fn press_save_brief(&self, brief: PressBrief) -> Result<String> {
        Ok(self.0.press_save_brief(&press_brief_in(brief))?)
    }
    pub fn press_assets(&self) -> Result<Vec<PressAsset>> {
        Ok(self
            .0
            .press_assets()?
            .into_iter()
            .map(press_asset_out)
            .collect())
    }
    pub fn press_save_asset(&self, asset: PressAsset) -> Result<String> {
        Ok(self.0.press_save_asset(&press_asset_in(asset))?)
    }
    pub fn press_list_members(&self, list_id: String) -> Result<Vec<PressListMember>> {
        Ok(self
            .0
            .press_list_members(&list_id)?
            .into_iter()
            .map(press_list_member_out)
            .collect())
    }
    pub fn press_add_to_list(&self, list_id: String, contact_id: String) -> Result<String> {
        Ok(self.0.press_add_to_list(&list_id, &contact_id)?)
    }
    pub fn press_check_keyword(&self, id: String, position: Option<u8>) -> Result<()> {
        Ok(self.0.press_check_keyword(&id, position)?)
    }
    pub fn press_check_geo_prompt(&self, id: String, result: String, note: String) -> Result<()> {
        Ok(self.0.press_check_geo_prompt(&id, &result, &note)?)
    }
    pub fn press_set_asset_visible(&self, id: String, visible: bool) -> Result<()> {
        Ok(self.0.press_set_asset_visible(&id, visible)?)
    }
    pub fn press_delete_record(&self, kind: String, id: String) -> Result<()> {
        Ok(self.0.press_delete_record(&kind, &id)?)
    }
    pub fn press_suggestions(&self) -> Result<Vec<PressSuggestion>> {
        Ok(self.0.press_suggestions()?)
    }
    pub fn press_desk_runs(&self) -> Result<Vec<PressDeskRun>> {
        Ok(self.0.press_desk_runs()?)
    }
    pub fn press_report(&self, month: String, today: String) -> Result<PressReport> {
        Ok(self.0.press_report(&month, &today)?)
    }
    pub fn press_newsroom_url(
        &self,
        lang: String,
        release_id: Option<String>,
    ) -> Result<Option<String>> {
        Ok(self.0.press_newsroom_url(&lang, release_id.as_deref())?)
    }
    pub fn press_newsroom_email(&self) -> Result<String> {
        Ok(self.0.press_newsroom_email()?)
    }
    pub fn press_set_newsroom_email(&self, email: String) -> Result<()> {
        Ok(self.0.press_set_newsroom_email(&email)?)
    }
    pub fn press_paige_brain(&self) -> Result<String> {
        Ok(self.0.press_paige_brain()?)
    }
    pub fn set_press_paige_brain(&self, brain: String) -> Result<()> {
        Ok(self.0.set_press_paige_brain(&brain)?)
    }
    pub fn press_paige_own_model(&self) -> Result<Option<PressOwnModel>> {
        Ok(self.0.press_paige_own_model()?)
    }
    pub fn set_press_paige_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<()> {
        Ok(self.0.set_press_paige_own_model(&url, &model, key)?)
    }
    pub fn clear_press_paige_own_model(&self) -> Result<()> {
        Ok(self.0.clear_press_paige_own_model()?)
    }
    pub fn press_paige_own_probe(&self, url: String, key: Option<String>) -> Result<Vec<String>> {
        Ok(self.0.press_paige_own_probe(&url, key)?)
    }
    pub fn press_paige_threads(&self) -> Result<Vec<PressPaigeThread>> {
        Ok(self.0.press_paige_threads()?)
    }
    pub fn press_paige_messages(&self, thread_id: String) -> Result<Vec<PressPaigeMessage>> {
        Ok(self.0.press_paige_messages(&thread_id)?)
    }
    pub fn press_paige_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<PressAttachment>,
    ) -> Result<PressPaigeReply> {
        Ok(self
            .0
            .press_paige_send(thread_id.as_deref(), &text, &lang, &files)?)
    }
    pub fn press_paige_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<PressAttachment>,
    ) -> Result<PressPaigeTurn> {
        Ok(self
            .0
            .press_paige_local_turn(thread_id.as_deref(), &text, &lang, &files)?)
    }
    pub fn press_paige_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<PressPaigeReply> {
        Ok(self
            .0
            .press_paige_local_answer(thread_id.as_deref(), &text, &reply, &file_names)?)
    }
    pub fn forget_press_paige_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.forget_press_paige_thread(&thread_id)?)
    }
    pub fn press_paige_undo(&self, thread_id: String, message_id: String) -> Result<()> {
        Ok(self.0.press_paige_undo(&thread_id, &message_id)?)
    }
    pub fn press_resolve_suggestion(&self, id: String, accept: bool) -> Result<Option<String>> {
        Ok(self.0.press_resolve_suggestion(&id, accept)?)
    }
    pub fn press_run_sweep(&self, what: String) -> Result<()> {
        Ok(self.0.press_run_sweep(&what)?)
    }
    pub fn press_fetch_meta(&self, url: String) -> Result<PressLinkMeta> {
        Ok(self.0.press_fetch_meta(&url)?)
    }
    pub fn press_draft_content(
        &self,
        kind: String,
        channel: String,
        title: String,
        notes: String,
    ) -> Result<PressDraft> {
        Ok(self
            .0
            .press_draft_content(&kind, &channel, &title, &notes)?)
    }
    pub fn press_write_release(&self, angle: String, facts: String) -> Result<PressDraft> {
        Ok(self.0.press_write_release(&angle, &facts)?)
    }
    pub fn press_suggest_tone(
        &self,
        title: String,
        source: String,
        mention_id: Option<String>,
    ) -> Result<String> {
        Ok(self
            .0
            .press_suggest_tone(&title, &source, mention_id.as_deref())?)
    }
    pub fn press_month_summary(
        &self,
        month: String,
        today: String,
        lang: String,
    ) -> Result<String> {
        Ok(self.0.press_month_summary(&month, &today, &lang)?)
    }
    pub fn press_propose_pitch(
        &self,
        contact_id: String,
        angle: String,
        lang: String,
    ) -> Result<()> {
        Ok(self.0.press_propose_pitch(&contact_id, &angle, &lang)?)
    }
    pub fn press_propose_media_list(
        &self,
        story: String,
        list_id: Option<String>,
        list_name: String,
        lang: String,
    ) -> Result<()> {
        Ok(self
            .0
            .press_propose_media_list(&story, list_id.as_deref(), &list_name, &lang)?)
    }
    pub fn press_propose_brief(
        &self,
        kind: String,
        subject: String,
        contact_id: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .press_propose_brief(&kind, &subject, contact_id.as_deref())?)
    }
    pub fn press_propose_prompts(&self, lang: String) -> Result<()> {
        Ok(self.0.press_propose_prompts(&lang)?)
    }
    pub fn press_agent_ceiling(&self) -> Result<Vec<AgentCap>> {
        Ok(self.0.press_agent_ceiling()?)
    }
    pub fn press_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>> {
        Ok(self.0.press_set_agent_ceiling(&caps)?)
    }
}

/// Sentinel's product core (ADR-0031). Thread-safe; hold one for the app's
/// lifetime. This is Sentinel's owned facade; the monolithic [`DutivaCore`]
/// remains while the other products and compatibility surface move.
#[derive(uniffi::Object)]
pub struct SentinelCore(dutiva_core::SentinelCore);

#[uniffi::export]
impl SentinelCore {
    /// Opens Dutiva Sentinel: the member's organizations and their estate.
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core =
            dutiva_core::SentinelCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// Emails a sign-in code.
    ///
    /// # Errors
    /// `Offline`, `Rejected`.
    pub fn request_code(&self, email: String) -> Result<()> {
        Ok(self.0.request_code(&email)?)
    }
    /// Signs in with the emailed code.
    ///
    /// # Errors
    /// `Rejected` for a wrong or expired code.
    pub fn verify_code(&self, email: String, code: String) -> Result<()> {
        Ok(self.0.verify_code(&email, &code)?)
    }
    /// Signs in from the emailed link's landing URL — its fragment carries
    /// the session tokens.
    ///
    /// # Errors
    /// `Rejected` when the URL has no usable tokens, `SignedOut` when the
    /// server refuses them.
    pub fn accept_link(&self, url: String) -> Result<()> {
        Ok(self.0.accept_link(&url)?)
    }
    /// The signed-in email, if any. Works offline.
    ///
    /// # Errors
    /// A store failure.
    pub fn signed_in_email(&self) -> Result<Option<String>> {
        Ok(self.0.signed_in_email()?)
    }
    /// Signs out and erases this device's copy, unsynced entries included.
    ///
    /// # Errors
    /// A store failure.
    pub fn sign_out(&self) -> Result<()> {
        Ok(self.0.sign_out()?)
    }
    /// Sends queued entries in order, then refreshes the device's copy.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn sync(&self) -> Result<SyncResult> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    /// `rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun> {
        Ok(self.0.agent_ask()?)
    }
    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_proposals()?)
    }
    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Applies a pending proposal, as the person. `rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Takes back what a proposal did. `rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// The weekly look's day, 1 (Monday) to 7, or none. `rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings> {
        Ok(self.0.agent_set_weekly(day)?)
    }

    /// The organizations this member belongs to, as last read (offline).
    pub fn sentinel_memberships(&self) -> Result<Vec<SentinelMembership>> {
        Ok(self
            .0
            .sentinel_memberships()?
            .into_iter()
            .map(sentinel_membership_out)
            .collect())
    }
    /// The organization the member works in: the one chosen, else the first.
    pub fn sentinel_active_membership(&self) -> Result<Option<SentinelMembership>> {
        Ok(self
            .0
            .sentinel_active_membership()?
            .map(sentinel_membership_out))
    }
    /// Works in another of the member's organizations.
    pub fn set_sentinel_active_organization(&self, organization_id: String) -> Result<()> {
        Ok(self.0.set_sentinel_active_organization(&organization_id)?)
    }
    /// The door (online): claims any invitation waiting for this email, then reads the member's organizations.
    pub fn sentinel_door(&self) -> Result<SentinelDoor> {
        Ok(sentinel_door_out(self.0.sentinel_door()?))
    }
    /// Creates the member's organization (self-serve); they are its owner and work in it.
    pub fn sentinel_create_organization(&self, name: String) -> Result<SentinelDoor> {
        Ok(sentinel_door_out(
            self.0.sentinel_create_organization(&name)?,
        ))
    }
    /// Leaves the active organization (online); its estate leaves this device, with the member's own memories and conversations in it.
    pub fn sentinel_leave_organization(&self) -> Result<SentinelDoor> {
        Ok(sentinel_door_out(self.0.sentinel_leave_organization()?))
    }
    /// The register (offline): by kind, then identifier; archived assets only when asked for.
    pub fn sentinel_assets(&self, include_archived: bool) -> Result<Vec<SentinelAsset>> {
        Ok(self
            .0
            .sentinel_assets(include_archived)?
            .into_iter()
            .map(sentinel_asset_out)
            .collect())
    }
    /// One asset (offline).
    pub fn sentinel_asset(&self, id: String) -> Result<SentinelAsset> {
        Ok(sentinel_asset_out(self.0.sentinel_asset(&id)?))
    }
    /// Registers or edits an asset (offline, queued). A new one arrives unverified; its identifier is put in canonical form and kept once per kind in the organization, then fixed. Widening the probe policy (a higher tier, a port added) or declaring an asset internal is an owner's or admin's; anyone narrows it. An internal asset is never probed, so its tier stays 0.
    pub fn sentinel_save_asset(&self, a: SentinelAsset) -> Result<String> {
        Ok(self.0.sentinel_save_asset(&sentinel_asset_in(a))?)
    }
    /// Archives an asset (or brings it back), offline: an archived asset leaves the checks' scope.
    pub fn sentinel_archive_asset(&self, id: String, archived: bool) -> Result<()> {
        Ok(self.0.sentinel_archive_asset(&id, archived)?)
    }
    /// Deletes an asset and everything filed about it (offline, queued): an owner's or admin's.
    pub fn sentinel_delete_asset(&self, id: String) -> Result<()> {
        Ok(self.0.sentinel_delete_asset(&id)?)
    }
    /// An asset's verification challenges, newest first (offline).
    pub fn sentinel_verifications(&self, asset_id: String) -> Result<Vec<SentinelVerification>> {
        Ok(self
            .0
            .sentinel_verifications(&asset_id)?
            .into_iter()
            .collect())
    }
    /// An asset's address proofs (offline).
    pub fn sentinel_address_proofs(&self, asset_id: String) -> Result<Vec<SentinelAddressProof>> {
        Ok(self
            .0
            .sentinel_address_proofs(&asset_id)?
            .into_iter()
            .collect())
    }
    /// Starts proving an asset (online): the server mints the challenge and the asset is pending. `dns_txt` for a domain; `file_challenge` for a host, service or deploy (a host's proof is also its addresses').
    pub fn sentinel_start_verification(
        &self,
        asset_id: String,
        method: String,
    ) -> Result<SentinelChallenge> {
        Ok(self.0.sentinel_start_verification(&asset_id, &method)?)
    }
    /// Asks the server to look for the asset's challenge now (online: `sentinel-bot`'s `verify-asset`), then reads the asset again. Only the server writes `verified`.
    pub fn sentinel_check_verification(&self, asset_id: String) -> Result<SentinelVerifyOutcome> {
        Ok(self.0.sentinel_check_verification(&asset_id)?)
    }
    /// The checks (offline): by kind, then title.
    pub fn sentinel_checks(&self) -> Result<Vec<SentinelCheck>> {
        Ok(self
            .0
            .sentinel_checks()?
            .into_iter()
            .map(sentinel_check_out)
            .collect())
    }
    /// Writes a check (offline, queued), keeping only its kind's thresholds. Its kind is fixed once written. A probing check (`http_surface`, `port_surface`) is turned on only by an owner or admin; anyone turns one off.
    pub fn sentinel_save_check(&self, c: SentinelCheck) -> Result<String> {
        Ok(self.0.sentinel_save_check(&sentinel_check_in(c))?)
    }
    /// Deletes a check (offline, queued): an owner's or admin's. Its findings stay, without it.
    pub fn sentinel_delete_check(&self, id: String) -> Result<()> {
        Ok(self.0.sentinel_delete_check(&id)?)
    }
    /// The assets a check reaches now (offline).
    pub fn sentinel_check_targets(&self, check_id: String) -> Result<Vec<SentinelAsset>> {
        Ok(self
            .0
            .sentinel_check_targets(&check_id)?
            .into_iter()
            .map(sentinel_asset_out)
            .collect())
    }
    /// Whether a check of `check_kind` may probe an asset now, and why not (offline; the server decides at run time).
    pub fn sentinel_gate(&self, asset_id: String, check_kind: String) -> Result<SentinelGate> {
        Ok(self.0.sentinel_gate(&asset_id, &check_kind)?)
    }
    /// The findings in triage order (offline): reopened, new, acknowledged, dismissed, resolved; worst first within each.
    pub fn sentinel_findings(&self) -> Result<Vec<SentinelFinding>> {
        Ok(self
            .0
            .sentinel_findings()?
            .into_iter()
            .map(sentinel_finding_out)
            .collect())
    }
    /// One finding (offline).
    pub fn sentinel_finding(&self, id: String) -> Result<SentinelFinding> {
        Ok(sentinel_finding_out(self.0.sentinel_finding(&id)?))
    }
    /// A finding's history, oldest first (offline).
    pub fn sentinel_finding_events(&self, finding_id: String) -> Result<Vec<SentinelFindingEvent>> {
        Ok(self
            .0
            .sentinel_finding_events(&finding_id)?
            .into_iter()
            .collect())
    }
    /// Triages a finding (offline, queued): `acknowledged` or `dismissed`, with a note. Never `resolved`: that is a passing check's.
    pub fn sentinel_triage(&self, id: String, status: String, note: String) -> Result<()> {
        Ok(self.0.sentinel_triage(&id, &status, &note)?)
    }
    /// Accepts a finding's risk until `expires_at` (offline, queued): an owner's or admin's, reasoned, within 365 days, on a finding not resolved. The server then dismisses the finding; when the accept lapses, a condition still true reopens.
    pub fn sentinel_accept_risk(
        &self,
        finding_id: String,
        reason: String,
        expires_at: String,
    ) -> Result<String> {
        Ok(self
            .0
            .sentinel_accept_risk(&finding_id, &reason, &expires_at)?)
    }
    /// The organization's risk-accepts, newest first (offline).
    pub fn sentinel_risk_accepts(&self) -> Result<Vec<SentinelRiskAccept>> {
        Ok(self
            .0
            .sentinel_risk_accepts()?
            .into_iter()
            .map(sentinel_risk_accept_out)
            .collect())
    }
    /// Revokes a risk-accept (online): an owner's or admin's. The next sweep re-arms the finding if its condition still holds.
    pub fn sentinel_revoke_risk_accept(&self, id: String) -> Result<()> {
        Ok(self.0.sentinel_revoke_risk_accept(&id)?)
    }
    /// The watch list (offline): by kind, then value.
    pub fn sentinel_watch_items(&self) -> Result<Vec<SentinelWatchItem>> {
        Ok(self
            .0
            .sentinel_watch_items()?
            .into_iter()
            .map(sentinel_watch_item_out)
            .collect())
    }
    /// Adds or edits a watch item (offline, queued): a product, vendor or keyword, each value once per kind. A lookalike-domain watch waits for a source of newly seen names, so it is not offered yet (`bad_kind`).
    pub fn sentinel_save_watch_item(&self, w: SentinelWatchItem) -> Result<String> {
        Ok(self
            .0
            .sentinel_save_watch_item(&sentinel_watch_item_in(w))?)
    }
    /// Removes a watch item (offline, queued).
    pub fn sentinel_delete_watch_item(&self, id: String) -> Result<()> {
        Ok(self.0.sentinel_delete_watch_item(&id)?)
    }
    /// The intel stream (offline): items the estate's open findings cite first (with the assets), then exploited ones, then the newest.
    pub fn sentinel_intel(&self) -> Result<Vec<SentinelIntelItem>> {
        Ok(self.0.sentinel_intel()?.into_iter().collect())
    }
    /// A framework's controls with the organization's state (offline), in the catalogue's order.
    pub fn sentinel_controls(&self, framework: String) -> Result<Vec<SentinelControl>> {
        Ok(self
            .0
            .sentinel_controls(&framework)?
            .into_iter()
            .map(sentinel_control_out)
            .collect())
    }
    /// Assesses a control (offline, queued): an owner's or admin's. The sweep's roll folds it in; a gap the evidence shows outranks it.
    pub fn sentinel_assess_control(
        &self,
        control_id: String,
        status: String,
        note: String,
    ) -> Result<()> {
        Ok(self
            .0
            .sentinel_assess_control(&control_id, &status, &note)?)
    }
    /// The attestations (offline): soonest to lapse first.
    pub fn sentinel_attestations(&self) -> Result<Vec<SentinelAttestation>> {
        Ok(self
            .0
            .sentinel_attestations()?
            .into_iter()
            .map(sentinel_attestation_out)
            .collect())
    }
    /// Records or edits an attestation (offline, queued): about an asset or a named subject, holding at most 90 days (90 when no end is given).
    pub fn sentinel_save_attestation(&self, a: SentinelAttestation) -> Result<String> {
        Ok(self
            .0
            .sentinel_save_attestation(&sentinel_attestation_in(a))?)
    }
    /// Removes an attestation (offline, queued): its maker's or an admin's (the server decides).
    pub fn sentinel_delete_attestation(&self, id: String) -> Result<()> {
        Ok(self.0.sentinel_delete_attestation(&id)?)
    }
    /// The posture marks, newest first (offline): the Standing curve.
    pub fn sentinel_posture_marks(&self) -> Result<Vec<SentinelPostureMark>> {
        Ok(self.0.sentinel_posture_marks()?.into_iter().collect())
    }
    /// The sweep's runs, newest first (offline).
    pub fn sentinel_sweep_runs(&self) -> Result<Vec<SentinelSweepRun>> {
        Ok(self.0.sentinel_sweep_runs()?.into_iter().collect())
    }
    /// The probe log, newest first (offline): an asset's, or all.
    pub fn sentinel_probe_runs(&self, asset_id: Option<String>) -> Result<Vec<SentinelProbeRun>> {
        Ok(self
            .0
            .sentinel_probe_runs(asset_id.as_deref())?
            .into_iter()
            .collect())
    }
    /// The imported reports, newest first (offline).
    pub fn sentinel_imports(&self) -> Result<Vec<SentinelImport>> {
        Ok(self.0.sentinel_imports()?.into_iter().collect())
    }
    /// The review queue, newest first (offline): pending items only.
    pub fn sentinel_suggestions(&self) -> Result<Vec<SentinelSuggestion>> {
        Ok(self
            .0
            .sentinel_suggestions()?
            .into_iter()
            .map(sentinel_suggestion_out)
            .collect())
    }
    /// Dismisses a suggestion (offline, queued).
    pub fn sentinel_dismiss_suggestion(&self, id: String) -> Result<()> {
        Ok(self.0.sentinel_dismiss_suggestion(&id)?)
    }
    /// Accepts a suggestion (online, `sentinel-ai`'s `accept-suggestion`): the server writes what it proposed (a drafted check arrives disabled), then the estate is read again. The id of what it wrote.
    pub fn sentinel_accept_suggestion(&self, id: String) -> Result<Option<String>> {
        Ok(self.0.sentinel_accept_suggestion(&id)?)
    }
    /// What Watch shows at `now` (RFC 3339), from the stored rows only.
    pub fn sentinel_watch_summary(&self, now: String) -> Result<SentinelWatchSummary> {
        Ok(self.0.sentinel_watch_summary(&now)?)
    }
    /// The triage queue Watch shows: open findings not yet acknowledged (reopened, then new), worst first (offline).
    pub fn sentinel_triage_queue(&self) -> Result<Vec<SentinelFinding>> {
        Ok(self
            .0
            .sentinel_triage_queue()?
            .into_iter()
            .map(sentinel_finding_out)
            .collect())
    }
    /// Runs the checks now (online, `sentinel-bot`'s `run`): a forced sweep of the organization, rate-limited per member, then the estate read again. The run's id.
    pub fn sentinel_run_checks(&self) -> Result<Option<String>> {
        Ok(self.0.sentinel_run_checks()?)
    }
    /// Imports a scan report the organization ran itself (online, `sentinel-bot`'s `import-report`): nmap XML, at most 5 MB. Its rows fold into findings through the same dedupe; a malformed file applies nothing and says why. The import's record.
    pub fn sentinel_import_report(
        &self,
        file_name: String,
        content: String,
    ) -> Result<SentinelImport> {
        Ok(self.0.sentinel_import_report(&file_name, &content)?)
    }
    /// Sets the organization's scan ceiling, 0–2 (online): an owner's or admin's.
    pub fn sentinel_set_scan_ceiling(&self, tier: u32) -> Result<()> {
        Ok(self.0.sentinel_set_scan_ceiling(tier)?)
    }
    /// The team (online): every member with their email and role.
    pub fn sentinel_team(&self) -> Result<Vec<SentinelTeamMember>> {
        Ok(self.0.sentinel_team()?.into_iter().collect())
    }
    /// The invitations waiting to be claimed (online): an owner's or admin's view.
    pub fn sentinel_invites(&self) -> Result<Vec<SentinelInvite>> {
        Ok(self.0.sentinel_invites()?.into_iter().collect())
    }
    /// Invites someone by email (online): an owner's or admin's; `admin` or `member`. Whoever signs in with that address joins.
    pub fn sentinel_invite(&self, email: String, role: String) -> Result<()> {
        Ok(self.0.sentinel_invite(&email, &role)?)
    }
    /// Withdraws an invitation (online).
    pub fn sentinel_withdraw_invite(&self, id: String) -> Result<()> {
        Ok(self.0.sentinel_withdraw_invite(&id)?)
    }
    /// Changes a member's role (online). Only an owner names or demotes an owner; the last owner stays.
    pub fn sentinel_set_role(&self, user_id: String, role: String) -> Result<()> {
        Ok(self.0.sentinel_set_role(&user_id, &role)?)
    }
    /// Removes a member (online).
    pub fn sentinel_remove_member(&self, user_id: String) -> Result<()> {
        Ok(self.0.sentinel_remove_member(&user_id)?)
    }
    /// Asks to delete the organization (online): an owner's, typing its name; it goes 30 days on unless an owner takes it back.
    pub fn sentinel_request_deletion(&self, typed_name: String) -> Result<()> {
        Ok(self.0.sentinel_request_deletion(&typed_name)?)
    }
    /// Takes back a deletion request (online).
    pub fn sentinel_cancel_deletion(&self) -> Result<()> {
        Ok(self.0.sentinel_cancel_deletion()?)
    }
    /// What the member asked Vigil to remember in this organization, newest first (offline). Only their own: no one else's is on this device.
    pub fn sentinel_memories(&self) -> Result<Vec<SentinelMemory>> {
        Ok(self
            .0
            .sentinel_memories()?
            .into_iter()
            .map(sentinel_memory_out)
            .collect())
    }
    /// Keeps something for Vigil to remember (offline, queued): a preference, context, decision or exception, about an asset or the whole estate. It shapes Vigil's words; it never suppresses a finding (that is a dismissal or a risk-accept).
    pub fn sentinel_save_memory(&self, m: SentinelMemory) -> Result<String> {
        Ok(self.0.sentinel_save_memory(&sentinel_memory_in(m))?)
    }
    /// Forgets a memory (offline, queued).
    pub fn sentinel_delete_memory(&self, id: String) -> Result<()> {
        Ok(self.0.sentinel_delete_memory(&id)?)
    }
    /// Deletes the member's own account (online, `sentinel-bot`'s `delete-account`), then wipes this device. Their memberships and conversations go with it; each organization's estate stays with the organization. Refused while they are an organization's last owner.
    pub fn sentinel_delete_account(&self) -> Result<()> {
        Ok(self.0.sentinel_delete_account()?)
    }
    /// The organization's estate as this device holds it, as JSON (offline): assets, checks, findings and their history, risk-accepts, watch items, assessments, attestations, posture marks and the probe log. For export.
    pub fn sentinel_export_json(&self) -> Result<String> {
        Ok(self.0.sentinel_export_json()?)
    }
    /// Where Vigil thinks on this device: `dutiva` (the default), `device` or `own`.
    pub fn sentinel_vigil_brain(&self) -> Result<String> {
        Ok(self.0.sentinel_vigil_brain()?)
    }
    /// Chooses where Vigil thinks on this device; never synced. `own` needs the member's model first.
    pub fn set_sentinel_vigil_brain(&self, brain: String) -> Result<()> {
        Ok(self.0.set_sentinel_vigil_brain(&brain)?)
    }
    /// The member's own model, if set.
    pub fn sentinel_vigil_own_model(&self) -> Result<Option<SentinelOwnModel>> {
        Ok(self.0.sentinel_vigil_own_model()?)
    }
    /// Keeps the member's own model: a private address, or a cloud provider over `https` with their own key (ADR-0024, decision 5). A key typed here is kept in the vault and sent only to that address; changing the address forgets it.
    pub fn set_sentinel_vigil_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<()> {
        Ok(self.0.set_sentinel_vigil_own_model(&url, &model, key)?)
    }
    /// Forgets the member's own model and its key; Vigil goes back to `dutiva` if it was there.
    pub fn clear_sentinel_vigil_own_model(&self) -> Result<()> {
        Ok(self.0.clear_sentinel_vigil_own_model()?)
    }
    /// The models an own address offers (for "Find it for me").
    pub fn sentinel_vigil_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>> {
        Ok(self.0.sentinel_vigil_own_probe(&url, key)?)
    }
    /// The member's conversations with Vigil in the active organization, newest first (offline).
    pub fn sentinel_vigil_threads(&self) -> Result<Vec<SentinelVigilThread>> {
        Ok(self.0.sentinel_vigil_threads()?.into_iter().collect())
    }
    /// A conversation's messages (offline).
    pub fn sentinel_vigil_messages(&self, thread_id: String) -> Result<Vec<SentinelVigilMessage>> {
        Ok(self
            .0
            .sentinel_vigil_messages(&thread_id)?
            .into_iter()
            .collect())
    }
    /// Sends the member's words to Vigil where it thinks: `dutiva` (online, `sentinel-ai`) or `own` (their model, called here). On `device` the app runs the turn ([`Core::sentinel_vigil_local_turn`]). A crisis turn goes nowhere and gets the fixed reply.
    pub fn sentinel_vigil_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<SentinelAttachment>,
    ) -> Result<SentinelVigilReply> {
        Ok(self.0.sentinel_vigil_send(
            thread_id.as_deref(),
            &text,
            &lang,
            &files.into_iter().collect::<Vec<_>>(),
        )?)
    }
    /// The turn for a model on this device: Vigil's rules, the conversation kept here and the member's words; or, for a crisis turn, the fixed reply and nothing to run.
    pub fn sentinel_vigil_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<SentinelAttachment>,
    ) -> Result<SentinelVigilTurn> {
        Ok(self.0.sentinel_vigil_local_turn(
            thread_id.as_deref(),
            &text,
            &lang,
            &files.into_iter().collect::<Vec<_>>(),
        )?)
    }
    /// Files a reply from this device's model (or the member's own) in the conversation kept here.
    pub fn sentinel_vigil_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<SentinelVigilReply> {
        Ok(self
            .0
            .sentinel_vigil_local_answer(thread_id.as_deref(), &text, &reply, &file_names)?)
    }
    /// Forgets a conversation kept on this device only.
    pub fn forget_sentinel_vigil_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.forget_sentinel_vigil_thread(&thread_id)?)
    }
    /// Sentinel: how far the organization lets Vigil go, kind by kind
    /// (only the kinds it lowers).
    pub fn sentinel_agent_ceiling(&self) -> Result<Vec<AgentCap>> {
        Ok(self.0.sentinel_agent_ceiling()?)
    }
    /// Sentinel: sets the organization's ceiling (an admin's). `rejected`
    /// (`unknown_kind`, `unknown_level`); `InvalidSentinel` (`admin_only`).
    pub fn sentinel_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>> {
        Ok(self.0.sentinel_set_agent_ceiling(&caps)?)
    }
}

/// Ops's product core (ADR-0031). Thread-safe; hold one for the app's
/// lifetime. This is Ops's owned facade; the monolithic [`DutivaCore`]
/// remains while the other products and compatibility surface move.
#[derive(uniffi::Object)]
pub struct OpsCore(dutiva_core::OpsCore);

#[uniffi::export]
impl OpsCore {
    /// Opens Dutiva Ops: the member's organizations and their records.
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core = dutiva_core::OpsCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// Emails a sign-in code.
    ///
    /// # Errors
    /// `Offline`, `Rejected`.
    pub fn request_code(&self, email: String) -> Result<()> {
        Ok(self.0.request_code(&email)?)
    }
    /// Signs in with the emailed code.
    ///
    /// # Errors
    /// `Rejected` for a wrong or expired code.
    pub fn verify_code(&self, email: String, code: String) -> Result<()> {
        Ok(self.0.verify_code(&email, &code)?)
    }
    /// Signs in from the emailed link's landing URL — its fragment carries
    /// the session tokens.
    ///
    /// # Errors
    /// `Rejected` when the URL has no usable tokens, `SignedOut` when the
    /// server refuses them.
    pub fn accept_link(&self, url: String) -> Result<()> {
        Ok(self.0.accept_link(&url)?)
    }
    /// The signed-in email, if any. Works offline.
    ///
    /// # Errors
    /// A store failure.
    pub fn signed_in_email(&self) -> Result<Option<String>> {
        Ok(self.0.signed_in_email()?)
    }
    /// Signs out and erases this device's copy, unsynced entries included.
    ///
    /// # Errors
    /// A store failure.
    pub fn sign_out(&self) -> Result<()> {
        Ok(self.0.sign_out()?)
    }
    /// Sends queued entries in order, then refreshes the device's copy.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn sync(&self) -> Result<SyncResult> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    /// `rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun> {
        Ok(self.0.agent_ask()?)
    }
    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_proposals()?)
    }
    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Applies a pending proposal, as the person. `rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Takes back what a proposal did. `rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// The weekly look's day, 1 (Monday) to 7, or none. `rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings> {
        Ok(self.0.agent_set_weekly(day)?)
    }

    /// The organizations this member belongs to, as last read (offline); an expired one included, flagged.
    pub fn ops_memberships(&self) -> Result<Vec<OpsMembership>> {
        Ok(self
            .0
            .ops_memberships()?
            .into_iter()
            .map(ops_membership_out)
            .collect())
    }
    /// The organization the member works in: the one chosen, else the first.
    pub fn ops_active_membership(&self) -> Result<Option<OpsMembership>> {
        Ok(self.0.ops_active_membership()?.map(ops_membership_out))
    }
    /// Works in another of the member's organizations.
    pub fn set_ops_active_organization(&self, organization_id: String) -> Result<()> {
        Ok(self.0.set_ops_active_organization(&organization_id)?)
    }
    /// The door (online): claims any invitation waiting for this email, then reads the member's organizations and each one's team.
    pub fn ops_door(&self) -> Result<OpsDoor> {
        Ok(ops_door_out(self.0.ops_door()?))
    }
    /// Creates the member's organization (self-serve); they are its owner and work in it.
    pub fn ops_create_organization(&self, name: String) -> Result<OpsDoor> {
        Ok(ops_door_out(self.0.ops_create_organization(&name)?))
    }
    /// Leaves the active organization (online; an expired member may too); its records leave this device.
    pub fn ops_leave_organization(&self) -> Result<OpsDoor> {
        Ok(ops_door_out(self.0.ops_leave_organization()?))
    }
    /// The member's own id in the active organization (what an assignee or an author names), as the last sync read the team.
    pub fn ops_my_member_id(&self) -> Result<Option<String>> {
        Ok(self.0.ops_my_member_id()?)
    }
    /// The active organization's team, by role then joining (offline).
    pub fn ops_team(&self) -> Result<Vec<OpsTeamMember>> {
        Ok(self.0.ops_team()?.into_iter().collect())
    }
    /// Sets a member's role, a consultant's modules and the access window together (online; owners and admins; only an owner touches an owner). The team is read again.
    pub fn ops_set_role(
        &self,
        user_id: String,
        role: String,
        modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .ops_set_role(&user_id, &role, &modules, access_expires_at.as_deref())?)
    }
    /// Removes someone from the active organization (online; owners and admins; the last owner stays).
    pub fn ops_remove_member(&self, user_id: String) -> Result<()> {
        Ok(self.0.ops_remove_member(&user_id)?)
    }
    /// Invites an address into the active organization (online; owners and admins; `ops_invite`): any role but owner, a consultant into at least one module, the membership's window once claimed. Nothing is sent: the app hands the note ([`Core::ops_invitation_mailto`]) to the inviter's own mail. The invitation's id.
    pub fn ops_invite(
        &self,
        email: String,
        role: String,
        modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<String> {
        Ok(self
            .0
            .ops_invite(&email, &role, &modules, access_expires_at.as_deref())?)
    }
    /// The note that invites `email` into the active organization as `role`, as a `mailto:` for the inviter's own mail, in `lang`'s words (`fr`, else English): the organization, the role, where to sign in ([`OPS_SIGN_IN_URL`]) and with which address. Offline; Ops sends nothing.
    pub fn ops_invitation_mailto(
        &self,
        email: String,
        role: String,
        lang: String,
    ) -> Result<String> {
        Ok(self.0.ops_invitation_mailto(&email, &role, &lang)?)
    }
    /// Edits the active organization's profile (online; owners and admins; `ops_update_org`): its name, legal name, country (two letters) and default language (`en`, `fr`); `None` keeps a field. The door is read again.
    pub fn ops_update_organization(
        &self,
        name: Option<String>,
        legal_name: Option<String>,
        country: Option<String>,
        default_locale: Option<String>,
    ) -> Result<()> {
        Ok(self.0.ops_update_organization(
            name.as_deref(),
            legal_name.as_deref(),
            country.as_deref(),
            default_locale.as_deref(),
        )?)
    }
    /// Sets the name the member goes by, which their teams see (online; their own profile; blank: none). The door is read again.
    pub fn ops_set_display_name(&self, name: String) -> Result<()> {
        Ok(self.0.ops_set_display_name(&name)?)
    }
    /// The active organization's open invitations (online; owners and admins).
    pub fn ops_invitations(&self) -> Result<Vec<OpsInvitation>> {
        Ok(self.0.ops_invitations()?.into_iter().collect())
    }
    /// Withdraws an open invitation (online; owners and admins).
    pub fn ops_withdraw_invitation(&self, id: String) -> Result<()> {
        Ok(self.0.ops_withdraw_invitation(&id)?)
    }
    /// Deletes any record by its kind (`company`, `contact`, `opportunity`, `activity`, `comms_draft`, `comms_log`, `task`, `plan`, `plan_step`, `workflow`, `approval`, `document`, `document_link`, `knowledge`, `entity`, `party`, `account`, `movement`, `holding`, `deal`, `commitment`, `capital_call`, `finance_decision`, `gov_record`, `gov_decision`, `officer`, `shareholder`, `filing`, `notification`) (offline, queued), by the module's delete floor. A document's version is never deleted but with its document; what the server writes is not deleted here.
    pub fn ops_delete_record(&self, kind: String, id: String) -> Result<()> {
        Ok(self.0.ops_delete_record(&kind, &id)?)
    }
    /// The member's notifications, newest first (offline).
    pub fn ops_notifications(&self) -> Result<Vec<OpsNotification>> {
        Ok(self
            .0
            .ops_notifications()?
            .into_iter()
            .map(ops_notification_out)
            .collect())
    }
    /// Marks a notification read (offline, queued).
    pub fn ops_mark_notification_read(&self, id: String) -> Result<()> {
        Ok(self.0.ops_mark_notification_read(&id)?)
    }
    /// The organization's audit trail, newest first (owners and admins; the latest 200 as the last sync read them).
    pub fn ops_audit_events(&self) -> Result<Vec<OpsAuditEvent>> {
        Ok(self.0.ops_audit_events()?.into_iter().collect())
    }
    /// Helm's proposals for this member and the organization, newest first, as the last sync read them (settled through Helm).
    pub fn ops_helm_proposals(&self) -> Result<Vec<OpsHelmProposal>> {
        Ok(self.0.ops_helm_proposals()?.into_iter().collect())
    }
    /// Home as of `now` (RFC 3339 with the member's offset; blank for this moment in UTC): the member's tasks due that day and those late, approvals they may decide, open opportunities, the records changed last, filings due within 30 days or late, unread notifications. From stored rows only, within the member's reach.
    pub fn ops_home(&self, now: String) -> Result<OpsHome> {
        Ok(ops_home_out(self.0.ops_home(&now)?))
    }
    /// Where Helm thinks on this device: `dutiva`, `device` or `own`.
    pub fn ops_helm_brain(&self) -> Result<String> {
        Ok(self.0.ops_helm_brain()?)
    }
    /// Chooses where Helm thinks on this device; never synced.
    pub fn set_ops_helm_brain(&self, brain: String) -> Result<()> {
        Ok(self.0.set_ops_helm_brain(&brain)?)
    }
    /// The member's own model for Helm, if set.
    pub fn ops_helm_own_model(&self) -> Result<Option<OpsOwnModel>> {
        Ok(self.0.ops_helm_own_model()?)
    }
    /// Keeps the member's own model for Helm (its key, if typed, stays in the vault).
    pub fn set_ops_helm_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<()> {
        Ok(self.0.set_ops_helm_own_model(&url, &model, key)?)
    }
    /// Forgets the member's own model and its key.
    pub fn clear_ops_helm_own_model(&self) -> Result<()> {
        Ok(self.0.clear_ops_helm_own_model()?)
    }
    /// The models an own address offers ("Find it for me").
    pub fn ops_helm_own_probe(&self, url: String, key: Option<String>) -> Result<Vec<String>> {
        Ok(self.0.ops_helm_own_probe(&url, key)?)
    }
    /// What this member's Helm is told of: role, tier and tools (online).
    pub fn ops_helm_tools(&self) -> Result<OpsHelmTools> {
        Ok(self.0.ops_helm_tools()?)
    }
    /// The member's conversations with Helm, newest first (offline).
    pub fn ops_helm_threads(&self) -> Result<Vec<OpsHelmThread>> {
        Ok(self.0.ops_helm_threads()?.into_iter().collect())
    }
    /// Reads the member's server conversations again (online).
    pub fn ops_helm_refresh_threads(&self) -> Result<Vec<OpsHelmThread>> {
        Ok(self.0.ops_helm_refresh_threads()?.into_iter().collect())
    }
    /// A conversation's messages as kept here (offline).
    pub fn ops_helm_messages(&self, thread_id: String) -> Result<Vec<OpsHelmMessage>> {
        Ok(self.0.ops_helm_messages(&thread_id)?.into_iter().collect())
    }
    /// Reads a server conversation's history again (online).
    pub fn ops_helm_history(&self, thread_id: String) -> Result<Vec<OpsHelmMessage>> {
        Ok(self.0.ops_helm_history(&thread_id)?.into_iter().collect())
    }
    /// Sends the member's words to Helm where he thinks (`dutiva` or `own`), with any files; a crisis turn goes nowhere.
    pub fn ops_helm_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<OpsAttachment>,
    ) -> Result<OpsHelmReply> {
        Ok(self
            .0
            .ops_helm_send(thread_id.as_deref(), &text, &lang, &files)?)
    }
    /// Asks Helm again for a server conversation's last answer (online).
    pub fn ops_helm_regenerate(&self, thread_id: String, lang: String) -> Result<OpsHelmReply> {
        Ok(self.0.ops_helm_regenerate(&thread_id, &lang)?)
    }
    /// Undoes the drafts of an assistant turn while each is as written (online); how many went back.
    pub fn ops_helm_undo(&self, thread_id: String, message_id: String) -> Result<u32> {
        Ok(self.0.ops_helm_undo(&thread_id, &message_id)?)
    }
    /// The member's rating of an assistant turn: 1, -1 (with a reason) or 0 (online).
    pub fn ops_helm_feedback(
        &self,
        thread_id: String,
        message_id: String,
        rating: i32,
        reason: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .ops_helm_feedback(&thread_id, &message_id, rating, reason)?)
    }
    /// Renames a conversation (a server one online).
    pub fn ops_helm_rename_thread(&self, thread_id: String, title: String) -> Result<()> {
        Ok(self.0.ops_helm_rename_thread(&thread_id, &title)?)
    }
    /// Clears a conversation's messages and keeps it (a server one online).
    pub fn ops_helm_clear_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.ops_helm_clear_thread(&thread_id)?)
    }
    /// Deletes a conversation (a server one online; one kept here is forgotten).
    pub fn ops_helm_delete_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.ops_helm_delete_thread(&thread_id)?)
    }
    /// The turn for a model on this device (or the fixed reply for a crisis turn).
    pub fn ops_helm_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<OpsAttachment>,
    ) -> Result<OpsHelmTurn> {
        Ok(self
            .0
            .ops_helm_local_turn(thread_id.as_deref(), &text, &lang, &files)?)
    }
    /// Files a reply from this device's model in the conversation kept here.
    pub fn ops_helm_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<OpsHelmReply> {
        Ok(self
            .0
            .ops_helm_local_answer(thread_id.as_deref(), &text, &reply, &file_names)?)
    }
    /// The proposals waiting for a person, newest first (offline).
    pub fn ops_helm_inbox(&self) -> Result<Vec<OpsHelmProposal>> {
        Ok(self.0.ops_helm_inbox()?.into_iter().collect())
    }
    /// Confirms one of Helm's proposals (online): the server runs it under the confirmer's session.
    pub fn ops_helm_confirm(&self, proposal_id: String) -> Result<OpsHelmSettled> {
        Ok(self.0.ops_helm_confirm(&proposal_id)?)
    }
    /// Dismisses one of Helm's proposals (online); nothing runs.
    pub fn ops_helm_dismiss(&self, proposal_id: String) -> Result<OpsHelmSettled> {
        Ok(self.0.ops_helm_dismiss(&proposal_id)?)
    }
    /// A comms draft from what it is for (online), handed to the member's own mail; nothing transmits.
    pub fn ops_helm_draft_comms(
        &self,
        purpose: String,
        contact_id: Option<String>,
        to_address: Option<String>,
        channel: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft> {
        Ok(self.0.ops_helm_draft_comms(
            &purpose,
            contact_id.as_deref(),
            to_address.as_deref(),
            channel.as_deref(),
            &lang,
        )?)
    }
    /// A document draft from its title and a brief (online).
    pub fn ops_helm_draft_document(
        &self,
        title: String,
        brief: String,
        document_kind: Option<String>,
        folder_path: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft> {
        Ok(self.0.ops_helm_draft_document(
            &title,
            &brief,
            document_kind.as_deref(),
            folder_path.as_deref(),
            &lang,
        )?)
    }
    /// A proposed plan with its steps from a goal (online).
    pub fn ops_helm_draft_plan(
        &self,
        goal: String,
        title: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft> {
        Ok(self.0.ops_helm_draft_plan(&goal, title.as_deref(), &lang)?)
    }
    /// Up to three memories Helm proposes from a conversation (online); drafts until kept.
    pub fn ops_helm_review_memories(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<OpsHelmMemory>> {
        Ok(self
            .0
            .ops_helm_review_memories(&thread_id, &lang)?
            .into_iter()
            .collect())
    }
    /// Keeps a memory Helm proposed (online).
    pub fn ops_helm_keep_memory(&self, id: String) -> Result<()> {
        Ok(self.0.ops_helm_keep_memory(&id)?)
    }
    /// Forgets a memory Helm proposed (online).
    pub fn ops_helm_forget_memory(&self, id: String) -> Result<()> {
        Ok(self.0.ops_helm_forget_memory(&id)?)
    }
    /// The organization's or a module's summary: the server's counts, worded (online).
    pub fn ops_helm_summary(&self, scope: String, lang: String) -> Result<OpsHelmSummary> {
        Ok(self.0.ops_helm_summary(&scope, &lang)?)
    }
    /// Closes the active organization (its owner, typing its name; online): purged in 30 days unless cancelled.
    pub fn ops_close_organization(&self, confirm_name: String) -> Result<OpsDoor> {
        Ok(ops_door_out(self.0.ops_close_organization(&confirm_name)?))
    }
    /// Takes back the active organization's closing (an owner, before its purge; online).
    pub fn ops_cancel_close_organization(&self) -> Result<OpsDoor> {
        Ok(ops_door_out(self.0.ops_cancel_close_organization()?))
    }
    /// Deletes the member's Ops account (online), then forgets this device's copy; the organizations it leaves closing.
    pub fn ops_delete_account(&self) -> Result<Vec<String>> {
        Ok(self.0.ops_delete_account()?)
    }
    /// The member's organizations that keep their account (offline): those they alone own while others still belong, open ones only, as the door last read each team. After a `last_owner` refusal the door has just been read again, so these are the ones the server named.
    pub fn ops_delete_account_blockers(&self) -> Result<Vec<OpsMembership>> {
        Ok(self
            .0
            .ops_delete_account_blockers()?
            .into_iter()
            .map(ops_membership_out)
            .collect())
    }
    /// Every kind of record the organization keeps (the team aside), with its table, the modules that reach it, whether a document may be linked to it or an approval asked of it, and what this member may do with it (offline). The app asks this instead of keeping a list.
    pub fn ops_record_kinds(&self) -> Result<Vec<OpsRecordKind>> {
        Ok(self.0.ops_record_kinds()?.into_iter().collect())
    }
    /// The stored records of a table the member reaches, each with what a person would call it, by that title (offline): what a link or an approval offers. A merged contact is left out.
    pub fn ops_records_of(&self, table: String) -> Result<Vec<OpsRecordRef>> {
        Ok(self.0.ops_records_of(&table)?.into_iter().collect())
    }
    /// What a person would call a stored record of `table`, if it is here and the member reaches it (offline): an approval's subject, a link.
    pub fn ops_record_title(&self, table: String, id: String) -> Result<Option<String>> {
        Ok(self.0.ops_record_title(&table, &id)?)
    }
    /// Everything the member reaches in the active organization, from the device's copy as of the last sync and what waits to be sent, as one JSON document (offline): the organization's profile, the member, the team, each module's records by table (money as exact decimal text beside its currency, dates as stored), their notifications, and the trail for owners and admins. No other organization's rows, no key or token. The trail's `export` row goes on the next sync. `lang` (`fr`, else English) words the note.
    pub fn ops_export(&self, lang: String) -> Result<String> {
        Ok(self.0.ops_export(&lang)?)
    }
    /// Each table the member reaches that holds a record, as one CSV file (`crm_companies.csv`; offline; RFC 4180, a header of every column, `id` first; a list or an object as its JSON): the same rows as [`Core::ops_export`], one export for the trail.
    pub fn ops_export_csv(&self) -> Result<Vec<OpsExportFile>> {
        Ok(self.0.ops_export_csv()?.into_iter().collect())
    }
    /// The organization's companies, by name (offline).
    pub fn ops_companies(&self) -> Result<Vec<OpsCompany>> {
        Ok(self
            .0
            .ops_companies()?
            .into_iter()
            .map(ops_company_out)
            .collect())
    }
    /// Saves a company (offline, queued).
    pub fn ops_save_company(&self, c: OpsCompany) -> Result<String> {
        Ok(self.0.ops_save_company(&ops_company_in(c))?)
    }
    /// The organization's contacts, by name (offline); merged ones are kept as history, not listed.
    pub fn ops_contacts(&self) -> Result<Vec<OpsContact>> {
        Ok(self
            .0
            .ops_contacts()?
            .into_iter()
            .map(ops_contact_out)
            .collect())
    }
    /// Saves a contact (offline, queued); its dedupe key is made here and another unmerged contact with the same one is refused.
    pub fn ops_save_contact(&self, c: OpsContact) -> Result<String> {
        Ok(self.0.ops_save_contact(&ops_contact_in(c))?)
    }
    /// Merges a contact into another (offline, queued): `from` points at `into` and its activities move there. Nothing is deleted.
    pub fn ops_merge_contact(&self, from: String, into: String) -> Result<()> {
        Ok(self.0.ops_merge_contact(&from, &into)?)
    }
    /// The organization's opportunities, newest first (offline).
    pub fn ops_opportunities(&self) -> Result<Vec<OpsOpportunity>> {
        Ok(self
            .0
            .ops_opportunities()?
            .into_iter()
            .map(ops_opportunity_out)
            .collect())
    }
    /// Saves an opportunity (offline, queued). Its stage moves among `lead`, `qualified` and `proposal`, then to `won` or `lost`, which stay; `closed_at` is stamped on closing; a reason only when lost.
    pub fn ops_save_opportunity(&self, o: OpsOpportunity) -> Result<String> {
        Ok(self.0.ops_save_opportunity(&ops_opportunity_in(o))?)
    }
    /// The organization's activities, latest first (offline).
    pub fn ops_activities(&self) -> Result<Vec<OpsActivity>> {
        Ok(self
            .0
            .ops_activities()?
            .into_iter()
            .map(ops_activity_out)
            .collect())
    }
    /// Logs an activity (offline, queued); its links must be stored here.
    pub fn ops_save_activity(&self, a: OpsActivity) -> Result<String> {
        Ok(self.0.ops_save_activity(&ops_activity_in(a))?)
    }
    /// The organization's comms drafts, newest first (offline).
    pub fn ops_comms_drafts(&self) -> Result<Vec<OpsCommsDraft>> {
        Ok(self
            .0
            .ops_comms_drafts()?
            .into_iter()
            .map(ops_comms_draft_out)
            .collect())
    }
    /// Saves a comms draft (offline, queued): `draft ⇄ approved`, or `dismissed`. A recorded or dismissed draft is final; `sent_recorded` comes only from [`Core::ops_record_comms_sent`].
    pub fn ops_save_comms_draft(&self, d: OpsCommsDraft) -> Result<String> {
        Ok(self.0.ops_save_comms_draft(&ops_comms_draft_in(d))?)
    }
    /// The `mailto:` that hands a draft to the member's own mail, to its `to_address` (blank: the person picks), in `lang`'s words (the other language's when those are blank). Ops never sends.
    pub fn ops_comms_mailto(&self, id: String, lang: String) -> Result<String> {
        Ok(self.0.ops_comms_mailto(&id, &lang)?)
    }
    /// Records that a draft went out, as the member attests (now, or the time given): `sent_recorded`, final.
    pub fn ops_record_comms_sent(&self, id: String, at: Option<String>) -> Result<()> {
        Ok(self.0.ops_record_comms_sent(&id, at.as_deref())?)
    }
    /// The organization's comms log, latest first (offline).
    pub fn ops_comms_log(&self) -> Result<Vec<OpsCommsLog>> {
        Ok(self
            .0
            .ops_comms_log()?
            .into_iter()
            .map(ops_comms_log_out)
            .collect())
    }
    /// Logs a correspondence (offline, queued).
    pub fn ops_save_comms_log(&self, l: OpsCommsLog) -> Result<String> {
        Ok(self.0.ops_save_comms_log(&ops_comms_log_in(l))?)
    }
    /// The tasks, with `overdue` as of now (offline): open ones by due date, then the closed.
    pub fn ops_tasks(&self) -> Result<Vec<OpsTask>> {
        Ok(self.0.ops_tasks()?.into_iter().map(ops_task_out).collect())
    }
    /// Saves a task (offline, queued). A new one is open, in progress or blocked; done and cancelled are final.
    pub fn ops_save_task(&self, t: OpsTask) -> Result<String> {
        Ok(self.0.ops_save_task(&ops_task_in(t))?)
    }
    /// Moves a task to another status (offline, queued), as a save would.
    pub fn ops_set_task_status(&self, id: String, status: String) -> Result<()> {
        Ok(self.0.ops_set_task_status(&id, &status)?)
    }
    /// The plans, newest first (offline).
    pub fn ops_plans(&self) -> Result<Vec<OpsPlan>> {
        Ok(self.0.ops_plans()?.into_iter().map(ops_plan_out).collect())
    }
    /// Saves a plan (offline, queued): `draft ⇄ proposed`, `active → completed`, anything but archived to `archived`. Activating is [`Core::ops_activate_plan`].
    pub fn ops_save_plan(&self, p: OpsPlan) -> Result<String> {
        Ok(self.0.ops_save_plan(&ops_plan_in(p))?)
    }
    /// Activates a draft or proposed plan starting on `start` (`YYYY-MM-DD`): each step becomes a task, due `offset_days` after the start, assigned to its default, sourced to the step. Its id.
    pub fn ops_activate_plan(&self, id: String, start: String) -> Result<Vec<String>> {
        Ok(self.0.ops_activate_plan(&id, &start)?)
    }
    /// A plan's steps, in order (offline).
    pub fn ops_plan_steps(&self, plan_id: String) -> Result<Vec<OpsPlanStep>> {
        Ok(self
            .0
            .ops_plan_steps(&plan_id)?
            .into_iter()
            .map(ops_plan_step_out)
            .collect())
    }
    /// Saves a plan's step (offline, queued); a new one at position 0 goes after the last. Two steps never share a place.
    pub fn ops_save_plan_step(&self, s: OpsPlanStep) -> Result<String> {
        Ok(self.0.ops_save_plan_step(&ops_plan_step_in(s))?)
    }
    /// Moves a step to `position` (from 1; past the end is the end) and renumbers its plan 1, 2, 3… (offline, queued).
    pub fn ops_move_plan_step(&self, id: String, position: u32) -> Result<()> {
        Ok(self.0.ops_move_plan_step(&id, position)?)
    }
    /// The workflows, by title (offline).
    pub fn ops_workflows(&self) -> Result<Vec<OpsWorkflow>> {
        Ok(self
            .0
            .ops_workflows()?
            .into_iter()
            .map(ops_workflow_out)
            .collect())
    }
    /// Saves a workflow (offline, queued): its steps in order, its recurrence, whether it fires.
    pub fn ops_save_workflow(&self, w: OpsWorkflow) -> Result<String> {
        Ok(self.0.ops_save_workflow(&ops_workflow_in(w))?)
    }
    /// The workflows' latest runs, newest first, as the server wrote them.
    pub fn ops_workflow_runs(&self) -> Result<Vec<OpsWorkflowRun>> {
        Ok(self.0.ops_workflow_runs()?.into_iter().collect())
    }
    /// Fires an active workflow by hand (online; Work's write; `ops_start_workflow`), about one linkable record or none: what waits is sent first, then the server writes the run and an open task per step, sourced to the run, which are read back. The run's id.
    pub fn ops_start_workflow(
        &self,
        workflow_id: String,
        subject_type: Option<String>,
        subject_id: Option<String>,
    ) -> Result<String> {
        Ok(self.0.ops_start_workflow(
            &workflow_id,
            subject_type.as_deref(),
            subject_id.as_deref(),
        )?)
    }
    /// The approvals, pending first, then newest (offline).
    pub fn ops_approvals(&self) -> Result<Vec<OpsApproval>> {
        Ok(self
            .0
            .ops_approvals()?
            .into_iter()
            .map(ops_approval_out)
            .collect())
    }
    /// Asks for an approval of a record (offline, queued): pending, the member its requester. A subject the member reaches must be stored here. Its id.
    pub fn ops_request_approval(
        &self,
        subject_type: String,
        subject_id: String,
        note: String,
    ) -> Result<String> {
        Ok(self
            .0
            .ops_request_approval(&subject_type, &subject_id, &note)?)
    }
    /// Decides a pending approval, once (offline, queued): a manager or above who isn't its requester; stamped with who and when.
    pub fn ops_decide_approval(&self, id: String, approve: bool, note: String) -> Result<()> {
        Ok(self.0.ops_decide_approval(&id, approve, &note)?)
    }
    /// The documents, the latest changed first (offline).
    pub fn ops_documents(&self) -> Result<Vec<OpsDocument>> {
        Ok(self
            .0
            .ops_documents()?
            .into_iter()
            .map(ops_document_out)
            .collect())
    }
    /// Saves a document's details (offline, queued); its versions come from [`Core::ops_add_document_version`].
    pub fn ops_save_document(&self, d: OpsDocument) -> Result<String> {
        Ok(self.0.ops_save_document(&ops_document_in(d))?)
    }
    /// A document's versions, by number (offline).
    pub fn ops_document_versions(&self, document_id: String) -> Result<Vec<OpsDocumentVersion>> {
        Ok(self
            .0
            .ops_document_versions(&document_id)?
            .into_iter()
            .map(ops_document_version_out)
            .collect())
    }
    /// Adds a version to a document (offline, queued): numbered after the last, at `storage_path` (blank: the organization's place for it), its text kept with it (at most 1 MiB) and its hash computed here; it becomes the document's current version. Its id.
    pub fn ops_add_document_version(
        &self,
        document_id: String,
        storage_path: String,
        content: String,
    ) -> Result<String> {
        Ok(self
            .0
            .ops_add_document_version(&document_id, &storage_path, &content)?)
    }
    /// Other documents with the same content as this one (a warning; never merged).
    pub fn ops_document_duplicates(&self, id: String) -> Result<Vec<String>> {
        Ok(self.0.ops_document_duplicates(&id)?)
    }
    /// The links from documents to records (offline).
    pub fn ops_document_links(&self) -> Result<Vec<OpsDocumentLink>> {
        Ok(self
            .0
            .ops_document_links()?
            .into_iter()
            .map(ops_document_link_out)
            .collect())
    }
    /// The documents linked to a record (offline): records surface their documents by link.
    pub fn ops_documents_for(
        &self,
        entity_type: String,
        entity_id: String,
    ) -> Result<Vec<OpsDocument>> {
        Ok(self
            .0
            .ops_documents_for(&entity_type, &entity_id)?
            .into_iter()
            .map(ops_document_out)
            .collect())
    }
    /// Links a document to a record (offline, queued), once.
    pub fn ops_save_document_link(&self, l: OpsDocumentLink) -> Result<String> {
        Ok(self.0.ops_save_document_link(&ops_document_link_in(l))?)
    }
    /// The knowledge entries, by title (offline).
    pub fn ops_knowledge(&self) -> Result<Vec<OpsKnowledgeEntry>> {
        Ok(self
            .0
            .ops_knowledge()?
            .into_iter()
            .map(ops_knowledge_entry_out)
            .collect())
    }
    /// Saves a knowledge entry (offline, queued); nothing returns to draft.
    pub fn ops_save_knowledge(&self, k: OpsKnowledgeEntry) -> Result<String> {
        Ok(self.0.ops_save_knowledge(&ops_knowledge_entry_in(k))?)
    }
    /// Marks a knowledge entry reviewed now (offline, queued).
    pub fn ops_mark_knowledge_reviewed(&self, id: String) -> Result<()> {
        Ok(self.0.ops_mark_knowledge_reviewed(&id)?)
    }
    /// The entities, by legal name (offline).
    pub fn ops_entities(&self) -> Result<Vec<OpsEntity>> {
        Ok(self
            .0
            .ops_entities()?
            .into_iter()
            .map(ops_entity_out)
            .collect())
    }
    /// Saves an entity (offline, queued); its parent never makes a cycle.
    pub fn ops_save_entity(&self, e: OpsEntity) -> Result<String> {
        Ok(self.0.ops_save_entity(&ops_entity_in(e))?)
    }
    /// The parties, by name (offline).
    pub fn ops_parties(&self) -> Result<Vec<OpsParty>> {
        Ok(self
            .0
            .ops_parties()?
            .into_iter()
            .map(ops_party_out)
            .collect())
    }
    /// Saves a party (offline, queued). Its CRM company, when the member reaches relationships, must be stored here.
    pub fn ops_save_party(&self, p: OpsParty) -> Result<String> {
        Ok(self.0.ops_save_party(&ops_party_in(p))?)
    }
    /// The accounts, by name (offline).
    pub fn ops_accounts(&self) -> Result<Vec<OpsAccount>> {
        Ok(self
            .0
            .ops_accounts()?
            .into_iter()
            .map(ops_account_out)
            .collect())
    }
    /// Saves an account (offline, queued); its currency is fixed once it has movements.
    pub fn ops_save_account(&self, a: OpsAccount) -> Result<String> {
        Ok(self.0.ops_save_account(&ops_account_in(a))?)
    }
    /// The movements, latest booked first (offline).
    pub fn ops_movements(&self) -> Result<Vec<OpsMovement>> {
        Ok(self
            .0
            .ops_movements()?
            .into_iter()
            .map(ops_movement_out)
            .collect())
    }
    /// Books a movement (offline, queued): signed, never zero, in its account's currency.
    pub fn ops_save_movement(&self, m: OpsMovement) -> Result<String> {
        Ok(self.0.ops_save_movement(&ops_movement_in(m))?)
    }
    /// An account's balance: the exact sum of its stored movements, in its currency (offline). A record, not a ledger: what was booked here.
    pub fn ops_account_balance(&self, account_id: String) -> Result<String> {
        Ok(self.0.ops_account_balance(&account_id)?)
    }
    /// Every account's balance at once (offline): the exact sum of each one's stored movements, in its currency, for each account the member reaches.
    pub fn ops_account_balances(&self) -> Result<Vec<OpsAccountBalance>> {
        Ok(self.0.ops_account_balances()?.into_iter().collect())
    }
    /// The holdings (offline).
    pub fn ops_holdings(&self) -> Result<Vec<OpsHolding>> {
        Ok(self
            .0
            .ops_holdings()?
            .into_iter()
            .map(ops_holding_out)
            .collect())
    }
    /// Saves a holding (offline, queued); its position's amounts exact.
    pub fn ops_save_holding(&self, h: OpsHolding) -> Result<String> {
        Ok(self.0.ops_save_holding(&ops_holding_in(h))?)
    }
    /// The deals, newest first (offline).
    pub fn ops_deals(&self) -> Result<Vec<OpsDeal>> {
        Ok(self.0.ops_deals()?.into_iter().map(ops_deal_out).collect())
    }
    /// Saves a deal (offline, queued): its stage moves among the open ones or to `closed` or `passed`, which stay.
    pub fn ops_save_deal(&self, d: OpsDeal) -> Result<String> {
        Ok(self.0.ops_save_deal(&ops_deal_in(d))?)
    }
    /// The commitments, each with `called` the exact sum of its received calls (offline).
    pub fn ops_commitments(&self) -> Result<Vec<OpsCommitment>> {
        Ok(self
            .0
            .ops_commitments()?
            .into_iter()
            .map(ops_commitment_out)
            .collect())
    }
    /// Saves a commitment (offline, queued). `called` is never sent; the commitment can't drop below what has been received, nor change currency once called.
    pub fn ops_save_commitment(&self, c: OpsCommitment) -> Result<String> {
        Ok(self.0.ops_save_commitment(&ops_commitment_in(c))?)
    }
    /// The capital calls, by due day (offline).
    pub fn ops_capital_calls(&self) -> Result<Vec<OpsCapitalCall>> {
        Ok(self
            .0
            .ops_capital_calls()?
            .into_iter()
            .map(ops_capital_call_out)
            .collect())
    }
    /// Saves a capital call (offline, queued) in its commitment's currency; received, it is dated and counts toward `called`, which may not pass `committed`.
    pub fn ops_save_capital_call(&self, c: OpsCapitalCall) -> Result<String> {
        Ok(self.0.ops_save_capital_call(&ops_capital_call_in(c))?)
    }
    /// The decision journal, latest first (offline).
    pub fn ops_finance_decisions(&self) -> Result<Vec<OpsFinanceDecision>> {
        Ok(self
            .0
            .ops_finance_decisions()?
            .into_iter()
            .map(ops_finance_decision_out)
            .collect())
    }
    /// Writes a decision journal entry (offline, queued), in the member's own words.
    pub fn ops_save_finance_decision(&self, d: OpsFinanceDecision) -> Result<String> {
        Ok(self
            .0
            .ops_save_finance_decision(&ops_finance_decision_in(d))?)
    }
    /// The minute book, latest first (offline).
    pub fn ops_gov_records(&self) -> Result<Vec<OpsGovRecord>> {
        Ok(self
            .0
            .ops_gov_records()?
            .into_iter()
            .map(ops_gov_record_out)
            .collect())
    }
    /// Saves a minute-book record (offline, queued): `draft → final → archived`; a final one never returns to draft.
    pub fn ops_save_gov_record(&self, r: OpsGovRecord) -> Result<String> {
        Ok(self.0.ops_save_gov_record(&ops_gov_record_in(r))?)
    }
    /// The governance decisions, latest first (offline).
    pub fn ops_gov_decisions(&self) -> Result<Vec<OpsGovDecision>> {
        Ok(self
            .0
            .ops_gov_decisions()?
            .into_iter()
            .map(ops_gov_decision_out)
            .collect())
    }
    /// Saves a governance decision (offline, queued).
    pub fn ops_save_gov_decision(&self, d: OpsGovDecision) -> Result<String> {
        Ok(self.0.ops_save_gov_decision(&ops_gov_decision_in(d))?)
    }
    /// The directors and officers (offline): serving ones first.
    pub fn ops_officers(&self) -> Result<Vec<OpsOfficer>> {
        Ok(self
            .0
            .ops_officers()?
            .into_iter()
            .map(ops_officer_out)
            .collect())
    }
    /// Saves a director or officer (offline, queued); a resignation is not before the appointment.
    pub fn ops_save_officer(&self, o: OpsOfficer) -> Result<String> {
        Ok(self.0.ops_save_officer(&ops_officer_in(o))?)
    }
    /// The shareholders, largest holding first (offline).
    pub fn ops_shareholders(&self) -> Result<Vec<OpsShareholder>> {
        Ok(self
            .0
            .ops_shareholders()?
            .into_iter()
            .map(ops_shareholder_out)
            .collect())
    }
    /// Saves a shareholding (offline, queued); the count is exact.
    pub fn ops_save_shareholder(&self, h: OpsShareholder) -> Result<String> {
        Ok(self.0.ops_save_shareholder(&ops_shareholder_in(h))?)
    }
    /// The filings, by due day (offline).
    pub fn ops_filings(&self) -> Result<Vec<OpsFiling>> {
        Ok(self
            .0
            .ops_filings()?
            .into_iter()
            .map(ops_filing_out)
            .collect())
    }
    /// Saves a filing (offline, queued). A new one is `upcoming` (blank) or `filed` (on `filed_at`, today when blank); a held one keeps its status, which only the sweep moves by date ([`Core::ops_mark_filing_filed`] records it filed, [`Core::ops_unfile_filing`] takes that back); a filed one is edited only once taken back.
    pub fn ops_save_filing(&self, f: OpsFiling) -> Result<String> {
        Ok(self.0.ops_save_filing(&ops_filing_in(f))?)
    }
    /// Takes back a filing's filed mark (offline, queued): `upcoming` again, its filed day cleared; the sweep re-dates it on its next pass.
    pub fn ops_unfile_filing(&self, id: String) -> Result<()> {
        Ok(self.0.ops_unfile_filing(&id)?)
    }
    /// Records a filing filed, on `on` (today when blank): a member's record that it was filed, not a certification. Final.
    pub fn ops_mark_filing_filed(&self, id: String, on: Option<String>) -> Result<()> {
        Ok(self.0.ops_mark_filing_filed(&id, on.as_deref())?)
    }
    /// OPS: how far the organization lets Helm go, kind by kind
    /// (only the kinds it lowers).
    pub fn ops_agent_ceiling(&self) -> Result<Vec<AgentCap>> {
        Ok(self.0.ops_agent_ceiling()?)
    }
    /// OPS: sets the organization's ceiling (an admin's). `rejected`
    /// (`unknown_kind`, `unknown_level`); the product's `not_allowed`.
    pub fn ops_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>> {
        Ok(self.0.ops_set_agent_ceiling(&caps)?)
    }
}

/// Invest's product core (ADR-0031). Thread-safe; hold one for the app's
/// lifetime. This is Invest's owned facade; the monolithic [`DutivaCore`]
/// remains while the other products and compatibility surface move.
#[derive(uniffi::Object)]
pub struct InvestCore(dutiva_core::InvestCore);

#[uniffi::export]
impl InvestCore {
    /// Opens Dutiva Invest: the holder's account, portfolio and assistant memory.
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core =
            dutiva_core::InvestCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// The seeded, always-offline preview book. For previews, demos and checks.
    ///
    /// # Errors
    /// A store failure.
    #[uniffi::constructor]
    pub fn preview() -> Result<Arc<Self>> {
        Ok(Arc::new(Self(dutiva_core::InvestCore::open_preview()?)))
    }

    /// Emails a sign-in code (invite-only).
    ///
    /// # Errors
    /// `Offline`, `Rejected`.
    pub fn request_code(&self, email: String) -> Result<()> {
        Ok(self.0.request_code(&email)?)
    }
    /// Signs in with the emailed code.
    ///
    /// # Errors
    /// `Rejected` for a wrong or expired code.
    pub fn verify_code(&self, email: String, code: String) -> Result<()> {
        Ok(self.0.verify_code(&email, &code)?)
    }
    /// Signs in from the emailed link's landing URL — its fragment carries
    /// the session tokens.
    ///
    /// # Errors
    /// `Rejected` when the URL has no usable tokens, `SignedOut` when the
    /// server refuses them.
    pub fn accept_link(&self, url: String) -> Result<()> {
        Ok(self.0.accept_link(&url)?)
    }
    /// The signed-in email, if any. Works offline.
    ///
    /// # Errors
    /// A store failure.
    pub fn signed_in_email(&self) -> Result<Option<String>> {
        Ok(self.0.signed_in_email()?)
    }
    /// Signs out and erases this device's copy, unsynced entries included.
    ///
    /// # Errors
    /// A store failure.
    pub fn sign_out(&self) -> Result<()> {
        Ok(self.0.sign_out()?)
    }
    /// Sends queued entries in order, then refreshes the device's copy.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn sync(&self) -> Result<SyncResult> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    /// `rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun> {
        Ok(self.0.agent_ask()?)
    }
    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_proposals()?)
    }
    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Applies a pending proposal, as the person. `rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Takes back what a proposal did. `rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// The weekly look's day, 1 (Monday) to 7, or none. `rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings> {
        Ok(self.0.agent_set_weekly(day)?)
    }
    /// Accounts with synced and projected balances.
    ///
    /// # Errors
    /// A store failure.
    pub fn accounts(&self) -> Result<Vec<Account>> {
        Ok(self
            .0
            .accounts()?
            .into_iter()
            .map(|a| Account {
                id: a.id,
                name: a.name,
                kind: a.kind,
                currency: a.currency,
                synced_balance: a.synced_balance,
                projected_balance: a.projected_balance,
                pending_count: a.pending_count,
            })
            .collect())
    }
    /// One account's ledger, newest first.
    ///
    /// # Errors
    /// `AccountNotFound`, a store failure.
    pub fn entries(&self, account_id: String) -> Result<Vec<Entry>> {
        Ok(self
            .0
            .entries(&account_id)?
            .into_iter()
            .map(|e| Entry {
                id: e.id,
                kind: e.kind,
                amount: e.amount,
                currency: e.currency,
                balance_after: e.balance_after,
                note: e.note,
                created_at: e.created_at,
                state: e.state,
                error: e.error,
                cancellable: e.cancellable,
            })
            .collect())
    }
    /// Records a deposit or withdrawal on the device; pending until the
    /// next sync. Returns the entry's id.
    ///
    /// # Errors
    /// `InvalidAmount`, `Overdraft`, `AccountNotFound`.
    pub fn record_cash(
        &self,
        account_id: String,
        kind: CashMove,
        amount: String,
        note: Option<String>,
    ) -> Result<String> {
        let kind = match kind {
            CashMove::Deposit => CashKind::Deposit,
            CashMove::Withdrawal => CashKind::Withdrawal,
        };
        Ok(self
            .0
            .record_cash(&account_id, kind, &amount, note.as_deref())?)
    }
    /// Cash per currency across every account.
    ///
    /// # Errors
    /// A store failure.
    pub fn cash_totals(&self) -> Result<Vec<CashTotal>> {
        Ok(self
            .0
            .cash_totals()?
            .into_iter()
            .map(|t| CashTotal {
                currency: t.currency,
                synced: t.synced,
                projected: t.projected,
                pending_count: t.pending_count,
                accounts: t.accounts,
            })
            .collect())
    }
    /// Takes back an entry that has never left the device.
    ///
    /// # Errors
    /// `AlreadySent` once the server may hold it.
    pub fn cancel_pending(&self, op_id: String) -> Result<()> {
        Ok(self.0.cancel_pending(&op_id)?)
    }
    /// Clears a refused entry after the member has seen why.
    ///
    /// # Errors
    /// A store failure.
    pub fn dismiss_rejected(&self, op_id: String) -> Result<()> {
        Ok(self.0.dismiss_rejected(&op_id)?)
    }
    /// RFC 3339 time of the last complete sync.
    ///
    /// # Errors
    /// A store failure.
    pub fn last_sync_at(&self) -> Result<Option<String>> {
        Ok(self.0.last_sync_at()?)
    }
    /// Live memories, newest first, drafts included.
    ///
    /// # Errors
    /// A store failure.
    pub fn memories(&self) -> Result<Vec<Memory>> {
        Ok(self.0.memories()?.into_iter().map(memory).collect())
    }
    /// One live memory.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn memory(&self, id: String) -> Result<Memory> {
        Ok(memory(self.0.memory(&id)?))
    }
    /// Writes a memory the member typed or carried in; returns its id.
    ///
    /// # Errors
    /// `InvalidMemory`.
    pub fn remember(&self, new: NewMemory) -> Result<String> {
        Ok(self.0.remember(&new)?)
    }
    /// Changes a memory's words and kind.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn edit_memory(&self, id: String, text: String, kind: String) -> Result<()> {
        Ok(self.0.edit_memory(&id, &text, &kind)?)
    }
    /// The words to carry to another Dutiva app (a confirmed memory, not
    /// one kept on this device only).
    ///
    /// # Errors
    /// `MemoryNotFound`; `InvalidMemory` for a draft or a device-only one.
    pub fn carry_text(&self, id: String) -> Result<String> {
        Ok(self.0.carry_text(&id)?)
    }
    /// Keeps what the member carried in: `imported`, no assistant consent.
    ///
    /// # Errors
    /// `InvalidMemory`: empty, too long, or an unknown kind.
    pub fn keep_carried(&self, text: String, kind: String, device_only: bool) -> Result<String> {
        Ok(self.0.keep_carried(&text, &kind, device_only)?)
    }
    /// Confirms a draft the model proposed, with consent.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn confirm_memory(&self, id: String) -> Result<()> {
        Ok(self.0.confirm_memory(&id)?)
    }
    /// Declines a draft: it is deleted.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn decline_memory(&self, id: String) -> Result<()> {
        Ok(self.0.decline_memory(&id)?)
    }
    /// Lets the assistant read a memory, or stops it.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn set_memory_consent(&self, id: String, allow: bool) -> Result<()> {
        Ok(self.0.set_memory_consent(&id, allow)?)
    }
    /// Withdraws the assistant's access to every memory.
    ///
    /// # Errors
    /// A store failure.
    pub fn revoke_all_memory_consent(&self) -> Result<()> {
        Ok(self.0.revoke_all_memory_consent()?)
    }
    /// Moves a memory to this device only, or back; returns its id afterwards.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn set_memory_device_only(&self, id: String, device_only: bool) -> Result<String> {
        Ok(self.0.set_memory_device_only(&id, device_only)?)
    }
    /// Deletes a memory everywhere.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn forget_memory(&self, id: String) -> Result<()> {
        Ok(self.0.forget_memory(&id)?)
    }
    /// Memories waiting for "still true?".
    ///
    /// # Errors
    /// A store failure.
    pub fn memories_due_for_review(&self) -> Result<Vec<Memory>> {
        Ok(self
            .0
            .memories_due_for_review()?
            .into_iter()
            .map(memory)
            .collect())
    }
    /// The member's answer to "still true?".
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn answer_memory_review(&self, id: String, still_true: bool) -> Result<()> {
        Ok(self.0.answer_memory_review(&id, still_true)?)
    }
    /// What the assistant may read, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn assistant_context(&self, limit: u32) -> Result<Vec<Memory>> {
        Ok(self
            .0
            .assistant_context(limit)?
            .into_iter()
            .map(memory)
            .collect())
    }
    /// Where the assistant thinks on this device: `dutiva`, `device` or
    /// `own`.
    ///
    /// # Errors
    /// A product without an assistant; a vault read.
    pub fn assistant_brain(&self) -> Result<String> {
        Ok(self.0.assistant_brain()?)
    }
    /// Chooses where the assistant thinks.
    ///
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a vault write.
    pub fn set_assistant_brain(&self, brain: String) -> Result<()> {
        Ok(self.0.set_assistant_brain(&brain)?)
    }
    /// The person's own model, if one is kept.
    ///
    /// # Errors
    /// A product without an assistant; a vault read.
    pub fn own_model(&self) -> Result<Option<OwnModel>> {
        Ok(self.0.own_model()?)
    }
    /// Keeps the person's own model and key or token (`Some("")` forgets
    /// it, `None` keeps the one kept for the same address).
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`); `InvalidMessage` for an
    /// empty model name; a vault write.
    pub fn set_own_model(&self, url: String, model: String, key: Option<String>) -> Result<()> {
        Ok(self.0.set_own_model(&url, &model, key)?)
    }
    /// Forgets the person's own model and its key; the conversations kept
    /// here go too when `forget_talks`.
    ///
    /// # Errors
    /// A vault write.
    pub fn clear_own_model(&self, forget_talks: bool) -> Result<()> {
        Ok(self.0.clear_own_model(forget_talks)?)
    }
    /// The models an address serves.
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`, `needs_key`), `Offline`.
    pub fn own_model_probe(&self, url: String, key: Option<String>) -> Result<Vec<String>> {
        Ok(self.0.own_model_probe(&url, key)?)
    }
    /// Builds a turn for a model on this device, after the crisis check;
    /// the person's words are filed (a crisis turn files the fixed reply,
    /// or nothing).
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`,
    /// `thread_not_found`, `dutiva_brain`); another product or language.
    pub fn assistant_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<AssistantTurn> {
        Ok(self.0.assistant_turn(thread_id.as_deref(), &text, &lang)?)
    }
    /// Files a device model's whole reply, kept on this device only.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`), `Server` (`local_empty`); a vault
    /// write.
    pub fn assistant_answer(
        &self,
        thread_id: String,
        message_id: String,
        reply: String,
    ) -> Result<AssistantReply> {
        Ok(self.0.assistant_answer(&thread_id, &message_id, &reply)?)
    }
    /// A turn with the person's own model, streamed: `turn`, the reply's
    /// pieces as the model writes them, then `done` with the reply as
    /// filed. A crisis turn ends after `turn` and reaches no model.
    ///
    /// # Errors
    /// `Rejected` (`not_own_brain`, `empty_message`, `thread_not_found`,
    /// `needs_key`, `own_model_unreachable`, `own_model_missing`), `Server`.
    pub fn assistant_own_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        listener: Arc<dyn AssistantListener>,
    ) -> Result<bool> {
        Ok(self
            .0
            .assistant_own_send(thread_id.as_deref(), &text, &lang, &mut |e| {
                listener.on_event(assistant_event(e))
            })?)
    }
    /// Takes back the person's words (the model could not answer); returns
    /// them.
    ///
    /// # Errors
    /// `InvalidMessage` for words not in that thread; a vault write.
    pub fn assistant_take_back(&self, thread_id: String, message_id: String) -> Result<String> {
        Ok(self.0.assistant_take_back(&thread_id, &message_id)?)
    }
    /// What a local model proposed in one conversation, oldest first.
    ///
    /// # Errors
    /// A vault read.
    pub fn assistant_proposals(&self, thread_id: String) -> Result<Vec<LocalProposal>> {
        Ok(self.0.assistant_proposals(&thread_id)?)
    }
    /// A one-off ask for a model on this device (`greeting`, `letter` on
    /// `today`): its lines, or none when there is nothing to ask.
    ///
    /// # Errors
    /// `InvalidMessage` for an unknown ask, language or day.
    pub fn assistant_ask(
        &self,
        kind: String,
        lang: String,
        today: String,
    ) -> Result<Vec<ChatLine>> {
        Ok(self.0.assistant_ask(&kind, &lang, &today)?)
    }
    /// Files a device model's answer to a one-off ask: the greeting's line,
    /// or the letter, kept.
    ///
    /// # Errors
    /// As `assistant_ask`; a vault write.
    pub fn assistant_asked(
        &self,
        kind: String,
        lang: String,
        today: String,
        reply: String,
    ) -> Result<Option<String>> {
        Ok(self.0.assistant_asked(&kind, &lang, &today, &reply)?)
    }
    /// A copy of everything the member owns, as JSON.
    ///
    /// # Errors
    /// The online errors.
    pub fn export_data(&self) -> Result<String> {
        Ok(self.0.export_data()?)
    }
    /// Erases the account on the server, then forgets this device's copy.
    ///
    /// # Errors
    /// The online errors; then nothing here is forgotten.
    pub fn delete_account(&self) -> Result<()> {
        Ok(self.0.delete_account()?)
    }
    /// Whether Dutiva's cloud AI answers on this build at all (off for now):
    /// "where it thinks" shows Dutiva's choice off while it does not.
    pub fn cloud_ai_on(&self) -> Result<bool> {
        Ok(self.0.cloud_ai_on())
    }
    /// Today as the steadying rules see it, for `day` (`YYYY-MM-DD`).
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or another product.
    pub fn steady(&self, day: String) -> Result<Steady> {
        Ok(steady(self.0.steady(&day)?))
    }
    /// How the holder feels about money today: `settled`, `uneasy`, `anxious`,
    /// or `skipped`. Stays on this device.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day, an unknown feeling or another
    /// product.
    pub fn set_money_feeling(&self, day: String, feeling: String) -> Result<Steady> {
        Ok(steady(self.0.set_money_feeling(&day, &feeling)?))
    }
    /// "Show amounts anyway", for this day only.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or another product.
    pub fn show_amounts_today(&self, day: String) -> Result<Steady> {
        Ok(steady(self.0.show_amounts_today(&day)?))
    }
    /// The daily check-in on or off, and "Hide dollar amounts".
    ///
    /// # Errors
    /// `InvalidCheckin` for another product.
    pub fn set_steady_settings(&self, checkin_on: bool, hide_amounts: bool) -> Result<()> {
        Ok(self.0.set_steady_settings(checkin_on, hide_amounts)?)
    }
    /// Deletes every money check-in on this device; the settings stay.
    ///
    /// # Errors
    /// A store failure.
    pub fn forget_money_feelings(&self) -> Result<()> {
        Ok(self.0.forget_money_feelings()?)
    }
    /// The book marked at the last prices the device read.
    ///
    /// # Errors
    /// A store failure.
    pub fn portfolio(&self) -> Result<Portfolio> {
        Ok(portfolio(self.0.portfolio()?))
    }
    /// Invest's server-computed calls and their measured track record
    /// (ADR-0036); empty where the server refuses the tier.
    ///
    /// # Errors
    /// A store failure.
    pub fn invest_calls(&self) -> Result<InvestCalls> {
        Ok(invest_calls(self.0.invest_calls()?))
    }
    /// Asks Tally to research ideas now (internal tier only).
    ///
    /// # Errors
    /// A network, refusal or store failure.
    pub fn request_invest_ideas(&self) -> Result<()> {
        Ok(self.0.request_invest_ideas()?)
    }
    /// Replaces the themes Tally researches (internal tier only).
    ///
    /// # Errors
    /// A network, refusal or store failure.
    pub fn save_invest_idea_themes(&self, themes: Vec<String>) -> Result<()> {
        Ok(self.0.save_invest_idea_themes(&themes)?)
    }
    /// The whole book's value over the last `days` daily checks (2 to
    /// 400), with the market index over the same days.
    ///
    /// # Errors
    /// A store failure.
    pub fn value_trend(&self, days: u32) -> Result<ValueTrend> {
        Ok(value_trend(self.0.value_trend(days)?))
    }
    /// What changed overnight, in `lang` (`en` or `fr`), at most five.
    ///
    /// # Errors
    /// A store failure.
    pub fn overnight(&self, lang: String) -> Result<Vec<OvernightItem>> {
        Ok(self.0.overnight(&lang)?)
    }
    /// Everything Check-ups shows, in `lang`, as of `now` (RFC 3339;
    /// empty for the device's clock).
    ///
    /// # Errors
    /// Another product, a bad language or time; a store failure.
    pub fn checkups(&self, lang: String, now: String) -> Result<Checkups> {
        Ok(checkups_of(self.0.checkups(&lang, &now)?))
    }
    /// Answers one business check (`yes`, `no` or `unsure`) through the
    /// server; the check-up's new status.
    ///
    /// # Errors
    /// `Rejected` (`invalid_answer`, `check_not_found`), the online errors.
    pub fn answer_check(
        &self,
        thesis_id: String,
        check_id: String,
        answer: String,
    ) -> Result<String> {
        Ok(self.0.answer_check(&thesis_id, &check_id, &answer)?)
    }
    /// Adds a question (`break` or `drift`) to a check-up.
    ///
    /// # Errors
    /// `Rejected` (`check_question`, `check_bucket`, `check_max`), the
    /// online errors.
    pub fn add_check(&self, thesis_id: String, question: String, bucket: String) -> Result<()> {
        Ok(self.0.add_check(&thesis_id, &question, &bucket)?)
    }
    /// Removes a question; one that was reached needs a reason.
    ///
    /// # Errors
    /// `Rejected` (`rewrite_reason_required`, `check_not_found`), the
    /// online errors.
    pub fn remove_check(
        &self,
        thesis_id: String,
        check_id: String,
        reason: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .remove_check(&thesis_id, &check_id, reason.as_deref())?)
    }
    /// Writes a check-up: a new one for a holding, or a change to its
    /// reason or role; its id. One that is off track needs a reason.
    ///
    /// # Errors
    /// `Rejected` (`checkup_text`, `invalid_intent`, `invalid_symbol`,
    /// `invalid_asset_class`, `checkup_exists`, `thesis_not_found`,
    /// `rewrite_reason_required`), the online errors.
    pub fn save_checkup(&self, checkup: CheckupInput) -> Result<String> {
        Ok(self.0.save_checkup(&dutiva_core::CheckupInput {
            id: checkup.id,
            asset_class: checkup.asset_class,
            symbol: checkup.symbol,
            thesis: checkup.thesis,
            intent: checkup.intent,
            reason: checkup.reason,
            archetype: checkup.archetype,
            drivers: checkup.drivers,
            drawdown_min: checkup.drawdown_min,
            drawdown_max: checkup.drawdown_max,
            review_kind: checkup.review_kind,
            review_date: checkup.review_date,
            not_betting_on: checkup.not_betting_on,
        })?)
    }
    /// Writes a business check with how it is measured: a new one, or a
    /// change (a reached one loosened needs a reason).
    ///
    /// # Errors
    /// `Rejected` (`check_question`, `check_bucket`, `check_driver`,
    /// `check_operator`, `check_source`, `check_max`, `check_not_found`,
    /// `rewrite_reason_required`, …), the online errors.
    pub fn save_check(
        &self,
        thesis_id: String,
        check: CheckInput,
        reason: Option<String>,
    ) -> Result<()> {
        Ok(self.0.save_check(&thesis_id, &check, reason.as_deref())?)
    }
    /// A check-up's history in `lang`, newest first, days in `now`'s
    /// offset.
    ///
    /// # Errors
    /// `InvalidMessage`, `Rejected("thesis_not_found")`, a store failure.
    pub fn checkup_history(
        &self,
        thesis_id: String,
        lang: String,
        now: String,
    ) -> Result<Vec<CheckupHistoryEntry>> {
        Ok(self
            .0
            .checkup_history(&thesis_id, &lang, &now)?
            .into_iter()
            .map(|e| CheckupHistoryEntry {
                id: e.id,
                kind: e.kind,
                created_at: e.created_at,
                saves: e.saves,
                fields: e.fields,
                intent: e.intent,
                answer: e.answer,
                question: e.question,
                reason: e.reason,
                status_from: e.status_from,
                status_to: e.status_to,
                diffs: e
                    .diffs
                    .into_iter()
                    .map(|d| CheckupHistoryDiff {
                        field: d.field,
                        added: d.added,
                        removed: d.removed,
                        changed: d.changed,
                    })
                    .collect(),
                marked: e.marked,
            })
            .collect())
    }
    /// Every kind of bet with its starting points.
    pub fn thesis_archetypes(&self) -> Vec<ThesisArchetype> {
        self.0
            .thesis_archetypes()
            .into_iter()
            .map(|a| ThesisArchetype {
                archetype: a.archetype,
                min_pct: a.min_pct,
                max_pct: a.max_pct,
                role: a.role,
            })
            .collect()
    }
    /// Writes a goal; its id.
    ///
    /// # Errors
    /// `Rejected` (`goal_title`, `goal_metric`, `goal_op`, `goal_target`,
    /// `invalid_date`, `goal_not_found`), the online errors.
    pub fn save_goal(&self, goal: GoalInput) -> Result<String> {
        Ok(self.0.save_goal(&goal)?)
    }
    /// Deletes a goal.
    ///
    /// # Errors
    /// `Rejected("goal_not_found")`, the online errors.
    pub fn delete_goal(&self, id: String) -> Result<()> {
        Ok(self.0.delete_goal(&id)?)
    }
    /// Writes a topic; its id.
    ///
    /// # Errors
    /// `Rejected` (`topic_theme`, `topic_direction`, `invalid_symbol`,
    /// `topic_symbols`, `topic_note`, `topic_not_found`), the online
    /// errors.
    pub fn save_topic(&self, topic: TopicInput) -> Result<String> {
        Ok(self.0.save_topic(&topic)?)
    }
    /// Marks a topic as looked at today.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`, the online errors.
    pub fn review_topic(&self, id: String) -> Result<()> {
        Ok(self.0.review_topic(&id)?)
    }
    /// Deletes a topic.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`, the online errors.
    pub fn delete_topic(&self, id: String) -> Result<()> {
        Ok(self.0.delete_topic(&id)?)
    }
    /// Deletes a check-up and its questions.
    ///
    /// # Errors
    /// `Rejected("thesis_not_found")`, the online errors.
    pub fn delete_checkup(&self, id: String) -> Result<()> {
        Ok(self.0.delete_checkup(&id)?)
    }
    /// Writes an alert rule: a new one, or a change to an editable one.
    ///
    /// # Errors
    /// `Rejected` (`rule_name`, `invalid_cadence`, `rule_conditions`,
    /// `rule_metric`, `rule_op`, `rule_value`, `rule_title`,
    /// `invalid_symbol`, `rule_scope`, `rule_not_found`,
    /// `rule_not_editable`), the online errors.
    pub fn save_rule(&self, rule: RuleInput) -> Result<()> {
        Ok(self.0.save_rule(&rule)?)
    }
    /// Turns an alert rule on or off.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`, the online errors.
    pub fn set_rule_enabled(&self, id: String, enabled: bool) -> Result<()> {
        Ok(self.0.set_rule_enabled(&id, enabled)?)
    }
    /// Deletes an alert rule.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`, the online errors.
    pub fn delete_rule(&self, id: String) -> Result<()> {
        Ok(self.0.delete_rule(&id)?)
    }
    /// Adds an account (`external` or `paper`, in `CAD` or `USD`); its id.
    ///
    /// # Errors
    /// `Rejected` (`account_name`, `invalid_kind`, `invalid_currency`),
    /// the online errors.
    pub fn add_account(&self, name: String, kind: String, currency: String) -> Result<String> {
        Ok(self.0.add_account(&name, &kind, &currency)?)
    }
    /// Renames an account.
    ///
    /// # Errors
    /// `Rejected("account_name")`, `AccountNotFound`, the online errors.
    pub fn rename_account(&self, id: String, name: String) -> Result<()> {
        Ok(self.0.rename_account(&id, &name)?)
    }
    /// An alert's triage: `new`, `acknowledged` or `dismissed`.
    ///
    /// # Errors
    /// `Rejected("invalid_status")`, the online errors.
    pub fn set_alert_status(&self, id: String, status: String) -> Result<()> {
        Ok(self.0.set_alert_status(&id, &status)?)
    }
    /// Everything the Trades screen shows, as of `now` (RFC 3339; empty
    /// for the device's clock).
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    pub fn trades(&self, now: String) -> Result<Trades> {
        Ok(trades_of(self.0.trades(&now)?))
    }
    /// Drafts a trade for the holder to review; its id.
    ///
    /// # Errors
    /// `Rejected` (`invalid_side`, `invalid_quantity`, `invalid_price`,
    /// `invalid_symbol`, `limit_price_required`, `account_not_found`, …),
    /// the online errors.
    pub fn draft_trade(&self, trade: NewTrade) -> Result<String> {
        Ok(self.0.draft_trade(&trade)?)
    }
    /// Approves a draft for later.
    ///
    /// # Errors
    /// `Rejected` (`order_not_found`, `order_not_open`), the online errors.
    pub fn approve_trade(&self, id: String) -> Result<()> {
        Ok(self.0.approve_trade(&id)?)
    }
    /// Cancels an open trade.
    ///
    /// # Errors
    /// `Rejected` (`order_not_found`, `order_not_open`), the online errors.
    pub fn cancel_trade(&self, id: String) -> Result<()> {
        Ok(self.0.cancel_trade(&id)?)
    }
    /// "I made this trade", through the server and its Charter.
    ///
    /// # Errors
    /// `Rejected` (`order_not_open`, `invalid_price`, the server's own),
    /// the online errors.
    pub fn record_trade(&self, id: String, record: RecordTrade) -> Result<TradeOutcome> {
        Ok(self.0.record_trade(&id, &record)?)
    }
    /// Records a trade already made elsewhere.
    ///
    /// # Errors
    /// `Rejected` (as a draft, `invalid_date`, the server's own), the
    /// online errors.
    pub fn record_past_trade(&self, trade: NewPastTrade) -> Result<()> {
        Ok(self.0.record_past_trade(&trade)?)
    }
    /// A dividend paid on a holding.
    ///
    /// # Errors
    /// `InvalidAmount`; `Rejected` (`position_not_found`), the online
    /// errors.
    pub fn record_dividend(
        &self,
        account_id: String,
        symbol: String,
        amount: String,
    ) -> Result<()> {
        Ok(self.0.record_dividend(&account_id, &symbol, &amount)?)
    }
    /// A split on a holding: `ratio` new units for each one held.
    ///
    /// # Errors
    /// `Rejected` (`invalid_ratio`, `position_not_found`), the online
    /// errors.
    pub fn record_split(&self, account_id: String, symbol: String, ratio: String) -> Result<()> {
        Ok(self.0.record_split(&account_id, &symbol, &ratio)?)
    }
    /// Adds an instrument to the watchlist.
    ///
    /// # Errors
    /// `Rejected` (`invalid_symbol`, `already_watched`), the online errors.
    pub fn watch(&self, symbol: String, asset_class: String) -> Result<()> {
        Ok(self.0.watch(&symbol, &asset_class)?)
    }
    /// Takes an instrument off the watchlist.
    ///
    /// # Errors
    /// The online errors.
    pub fn unwatch(&self, id: String) -> Result<()> {
        Ok(self.0.unwatch(&id)?)
    }
    /// Adds or changes a recurring contribution.
    ///
    /// # Errors
    /// `InvalidAmount`; `Rejected` (`invalid_cadence`, `invalid_date`,
    /// `account_not_found`), the online errors.
    pub fn save_recurring(&self, recurring: RecurringInput) -> Result<()> {
        Ok(self.0.save_recurring(&recurring)?)
    }
    /// Stops a recurring contribution.
    ///
    /// # Errors
    /// The online errors.
    pub fn delete_recurring(&self, id: String) -> Result<()> {
        Ok(self.0.delete_recurring(&id)?)
    }
    /// The book under `shocks`, beside the book as it is.
    ///
    /// # Errors
    /// `Rejected("invalid_shock")`; a store failure.
    pub fn stress(&self, shocks: Vec<StressShock>) -> Result<Stress> {
        Ok(stress_of(self.0.stress(&shocks_in(shocks))?))
    }
    /// Keeps a "what if" by name.
    ///
    /// # Errors
    /// `Rejected` (`scenario_name`, `invalid_shock`), the online errors.
    pub fn save_scenario(&self, name: String, shocks: Vec<StressShock>) -> Result<()> {
        Ok(self.0.save_scenario(&name, &shocks_in(shocks))?)
    }
    /// Forgets a saved "what if".
    ///
    /// # Errors
    /// The online errors.
    pub fn delete_scenario(&self, id: String) -> Result<()> {
        Ok(self.0.delete_scenario(&id)?)
    }
    /// This year's realized gains on sales, as CSV text, in `now`'s
    /// calendar year (RFC 3339 with the device's offset).
    ///
    /// # Errors
    /// A bad time; a store failure.
    pub fn realized_csv(&self, now: String) -> Result<String> {
        Ok(self.0.realized_csv(&now)?)
    }
    /// The Charter as of `now` (RFC 3339; empty for the device's clock).
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    pub fn charter(&self, now: String) -> Result<Charter> {
        let v = self.0.charter(&now)?;
        Ok(Charter {
            state: v.state,
            version: v.version,
            signed_at: v.signed_at,
            signed_name: v.signed_name,
            stale: v.stale,
            drawdown_pct: v.drawdown_pct,
            fired: v.fired.map(drop_line),
            drop_lines: v.drop_lines.into_iter().map(drop_line).collect(),
            rules: v
                .monitors
                .into_iter()
                .map(|m| CharterRule {
                    key: m.key,
                    subject: m.subject,
                    status: m.status,
                    now: m.now,
                    limit: m.limit,
                    op: m.op,
                })
                .collect(),
            cooling_off_hours: v.cooling_off_hours,
            annual_review: v.annual_review,
            review_due: v.review_due,
            waiting: v.waiting.map(|w| CharterWaiting {
                id: w.id,
                version: w.version,
                effective_at: w.effective_at,
                can_confirm: w.can_confirm,
                reason: w.reason,
            }),
            draft_id: v.draft_id,
            needs_reason: v.needs_reason,
            decisions: v
                .decisions
                .into_iter()
                .map(|d| CharterDecision {
                    id: d.id,
                    kind: d.kind,
                    what: d.what,
                    why: d.why,
                    expected: d.expected,
                    check_at: d.check_at,
                    due: d.due,
                    outcome: d.outcome,
                    note: d.note,
                    created_at: d.created_at,
                })
                .collect(),
            due: v.due,
            goals: v
                .goals
                .into_iter()
                .map(|g| CharterGoalRead {
                    id: g.id,
                    name: g.name,
                    status: g.status,
                    funded_pct: g.funded_pct,
                    required_pct: g.required_pct,
                    base_pct: g.base_pct,
                })
                .collect(),
            read_at: v.read_at,
        })
    }
    /// Signs the draft with the holder's name (a reason from version 2).
    ///
    /// # Errors
    /// `Rejected` (`draft_not_found`, `name_required`, `reason_required`,
    /// the server's own), the online errors.
    pub fn sign_charter(
        &self,
        draft_id: String,
        name: String,
        reason: Option<String>,
    ) -> Result<()> {
        Ok(self.0.sign_charter(&draft_id, &name, reason.as_deref())?)
    }
    /// Signs the draft as the annual review: every test answered.
    ///
    /// # Errors
    /// `Rejected` (`review_incomplete`, `name_required`,
    /// `reason_required`, the server's own), the online errors.
    pub fn sign_charter_review(
        &self,
        draft_id: String,
        name: String,
        reason: Option<String>,
        answers: Vec<ReviewAnswer>,
    ) -> Result<()> {
        let answers: Vec<(String, String)> =
            answers.into_iter().map(|a| (a.id, a.result)).collect();
        Ok(self
            .0
            .sign_charter_review(&draft_id, &name, reason.as_deref(), &answers)?)
    }
    /// Confirms a risk edit once its wait is over.
    ///
    /// # Errors
    /// `Rejected` (`nothing_waiting`, `still_waiting`), the online errors.
    pub fn confirm_charter(&self, id: String) -> Result<()> {
        Ok(self.0.confirm_charter(&id)?)
    }
    /// Drops a risk edit still waiting.
    ///
    /// # Errors
    /// `Rejected` (`nothing_waiting`), the online errors.
    pub fn withdraw_charter(&self, id: String) -> Result<()> {
        Ok(self.0.withdraw_charter(&id)?)
    }
    /// How a logged decision went.
    ///
    /// # Errors
    /// `Rejected` (`bad_outcome`, `decision_not_due`, `decision_answered`),
    /// the online errors.
    pub fn answer_decision(&self, id: String, outcome: String, note: Option<String>) -> Result<()> {
        Ok(self.0.answer_decision(&id, &outcome, note.as_deref())?)
    }
    /// The draft as of `now` (RFC 3339 with the holder's offset; empty for
    /// the device's clock); none when there is no draft.
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    pub fn charter_draft(&self, now: String) -> Result<Option<CharterDraft>> {
        Ok(self.0.charter_draft(&now)?.map(draft_charter_draft))
    }
    /// Starts a draft on the server, from the Charter in force or blank.
    ///
    /// # Errors
    /// The online errors.
    pub fn start_charter_draft(&self, now: String) -> Result<CharterDraft> {
        Ok(draft_charter_draft(self.0.start_charter_draft(&now)?))
    }
    /// One edit to the draft, on this device at once: `set`, `add`,
    /// `remove`, `up`, `down`.
    ///
    /// # Errors
    /// `Rejected` (`no_draft`, `unknown_field`, `bad_number`, ...).
    pub fn edit_charter_draft(
        &self,
        op: String,
        path: String,
        value: String,
        now: String,
    ) -> Result<CharterDraft> {
        Ok(draft_charter_draft(
            self.0.edit_charter_draft(&op, &path, &value, &now)?,
        ))
    }
    /// Sends the draft's unsent changes.
    ///
    /// # Errors
    /// The online errors; the changes stay for the next try.
    pub fn save_charter_draft(&self) -> Result<()> {
        Ok(self.0.save_charter_draft()?)
    }
    /// Deletes the draft; the Charter in force stays.
    ///
    /// # Errors
    /// `Rejected` (`no_draft`), the online errors.
    pub fn discard_charter_draft(&self) -> Result<()> {
        Ok(self.0.discard_charter_draft()?)
    }
    /// Tally interviews the holder on one article of the draft.
    ///
    /// # Errors
    /// `Rejected` (`unknown_article`, `interview_on_server`, `no_draft`)
    /// and `tally_send`'s.
    pub fn tally_interview(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        article: String,
    ) -> Result<TallySent> {
        Ok(self
            .0
            .tally_interview(thread_id.as_deref(), &text, &lang, &article)?)
    }
    /// Headlines for Today (`symbol` empty) or one holding, as of `now`
    /// (RFC 3339 with the holder's offset; empty for the device's clock).
    /// `expanded` shows a holding's rows past the first ones.
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    pub fn news(&self, symbol: String, now: String, expanded: bool) -> Result<News> {
        let v = self.0.news(&symbol, &now, expanded)?;
        Ok(News {
            scope: v.scope,
            hidden: v.hidden,
            empty: v.empty,
            days: v
                .days
                .into_iter()
                .map(|d| NewsDay {
                    when: d.when,
                    day: d.day,
                    rows: d.rows.into_iter().map(headline).collect(),
                })
                .collect(),
            more: v.more,
            can_show_fewer: v.can_show_fewer,
            price: v.price.into_iter().map(headline).collect(),
            no_business: v.no_business,
            paywalled_hidden: v.paywalled_hidden,
            paywalled_sources: v.paywalled_sources,
            show_paywalled: v.show_paywalled,
            muted: v.muted,
            read_at: v.read_at,
        })
    }
    /// Hides a publisher's headlines (through the server).
    ///
    /// # Errors
    /// `Rejected` (`source_required`), the online errors.
    pub fn mute_news_source(&self, source: String) -> Result<()> {
        Ok(self.0.mute_news_source(&source)?)
    }
    /// Shows a muted publisher's headlines again (through the server).
    ///
    /// # Errors
    /// The online errors.
    pub fn unmute_news_source(&self, source: String) -> Result<()> {
        Ok(self.0.unmute_news_source(&source)?)
    }
    /// Shows or hides hard-paywalled sources, on this device only.
    ///
    /// # Errors
    /// Another product; a store failure.
    pub fn set_show_paywalled(&self, show: bool) -> Result<()> {
        Ok(self.0.set_show_paywalled(show)?)
    }
    /// Tally's tab in `lang`: conversations and the review inbox.
    ///
    /// # Errors
    /// Another product or language; a store failure.
    pub fn tally(&self, lang: String) -> Result<Tally> {
        let v = self.0.tally(&lang)?;
        Ok(Tally {
            threads: v
                .threads
                .into_iter()
                .map(|t| TallyThread {
                    id: t.id,
                    title: t.title,
                    updated_at: t.updated_at,
                    closed: t.closed,
                    on_device: t.on_device,
                })
                .collect(),
            suggestions: v
                .suggestions
                .into_iter()
                .map(|s| TallySuggestion {
                    id: s.id,
                    kind: s.kind,
                    title: s.title,
                    payload: s.payload,
                    created_at: s.created_at,
                })
                .collect(),
            read_at: v.read_at,
        })
    }
    /// One conversation's messages, oldest first, in `lang`.
    ///
    /// # Errors
    /// Another product or language; a store failure.
    pub fn tally_messages(&self, thread_id: String, lang: String) -> Result<Vec<TallyMessage>> {
        Ok(self
            .0
            .tally_messages(&thread_id, &lang)?
            .into_iter()
            .map(|m| TallyMessage {
                id: m.id,
                role: m.role,
                text: m.text,
                proposed: m.proposed,
                warnings: m.warnings,
                undone: m.undone,
                can_undo: m.can_undo,
                feedback: m.feedback,
                crisis: m.crisis,
                created_at: m.created_at,
            })
            .collect())
    }
    /// Sends a message to Tally; a crisis turn is never sent.
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`, the server's own),
    /// the online errors.
    pub fn tally_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<TallySent> {
        Ok(self.0.tally_send(thread_id.as_deref(), &text, &lang)?)
    }
    /// The person's say on one proposal: keeping a fact writes the memory;
    /// keeping a symbol only marks it (the app watches it).
    ///
    /// # Errors
    /// `Rejected` (`proposal_not_found`, `proposal_settled`); a memory's
    /// refusals.
    pub fn settle_assistant_proposal(
        &self,
        message_id: String,
        index: u32,
        keep: bool,
    ) -> Result<()> {
        Ok(self.0.settle_assistant_proposal(&message_id, index, keep)?)
    }
    /// Forgets one conversation kept on this device.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`); a vault write.
    pub fn forget_assistant_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.forget_assistant_thread(&thread_id)?)
    }
    /// `helpful`, `incorrect`, `unclear` or `risky` on one answer.
    ///
    /// # Errors
    /// `Rejected` (`unknown_reaction`, `message_not_found`), the online
    /// errors.
    pub fn tally_react(&self, thread_id: String, message_id: String, event: String) -> Result<()> {
        Ok(self.0.tally_react(&thread_id, &message_id, &event)?)
    }
    /// Takes back the proposals one answer filed.
    ///
    /// # Errors
    /// `Rejected` (`already_undone`), the online errors.
    pub fn tally_undo(&self, thread_id: String, message_id: String) -> Result<()> {
        Ok(self.0.tally_undo(&thread_id, &message_id)?)
    }
    /// Accepts a proposal from the review inbox.
    ///
    /// # Errors
    /// `Rejected` (`suggestion_not_found`, the server's own), the online
    /// errors.
    pub fn accept_suggestion(&self, id: String) -> Result<()> {
        Ok(self.0.accept_suggestion(&id)?)
    }
    /// Dismisses a proposal.
    ///
    /// # Errors
    /// The online errors.
    pub fn dismiss_suggestion(&self, id: String) -> Result<()> {
        Ok(self.0.dismiss_suggestion(&id)?)
    }
    /// Whether Tally can answer now.
    ///
    /// # Errors
    /// The online errors.
    pub fn tally_available(&self) -> Result<bool> {
        Ok(self.0.tally_available()?)
    }
    /// Words in a reason, as the server counts them.
    #[must_use]
    pub fn reason_words(&self, text: String) -> u32 {
        dutiva_core::trades::reason_words(&text)
    }
}

/// Wellness's product core (ADR-0031). Thread-safe; hold one for the app's
/// lifetime. This is Wellness's owned facade; the monolithic [`DutivaCore`]
/// remains while the compatibility surface moves.
#[derive(uniffi::Object)]
pub struct WellnessCore(dutiva_core::WellnessCore);

#[uniffi::export]
impl WellnessCore {
    /// Opens Dutiva Wellness: the member's account, memory vault and Mira.
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core =
            dutiva_core::WellnessCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// Wellness's seeded, always-offline preview. For previews, demos and checks.
    ///
    /// # Errors
    /// A store failure.
    #[uniffi::constructor]
    pub fn preview() -> Result<Arc<Self>> {
        Ok(Arc::new(Self(
            dutiva_core::WellnessCore::open_wellness_preview()?,
        )))
    }

    /// Emails a sign-in code.
    ///
    /// # Errors
    /// `Offline`, `Rejected`.
    pub fn request_code(&self, email: String) -> Result<()> {
        Ok(self.0.request_code(&email)?)
    }

    /// Signs in with the emailed code.
    ///
    /// # Errors
    /// `Rejected` for a wrong or expired code.
    pub fn verify_code(&self, email: String, code: String) -> Result<()> {
        Ok(self.0.verify_code(&email, &code)?)
    }

    /// Signs in from the emailed link's landing URL — its fragment carries
    /// the session tokens.
    ///
    /// # Errors
    /// `Rejected` when the URL has no usable tokens, `SignedOut` when the
    /// server refuses them.
    pub fn accept_link(&self, url: String) -> Result<()> {
        Ok(self.0.accept_link(&url)?)
    }

    /// The signed-in email, if any. Works offline.
    ///
    /// # Errors
    /// A store failure.
    pub fn signed_in_email(&self) -> Result<Option<String>> {
        Ok(self.0.signed_in_email()?)
    }

    /// Signs out and erases this device's copy, unsynced entries included.
    ///
    /// # Errors
    /// A store failure.
    pub fn sign_out(&self) -> Result<()> {
        Ok(self.0.sign_out()?)
    }

    /// Sends queued entries in order, then refreshes the device's copy.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn sync(&self) -> Result<SyncResult> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }

    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings> {
        Ok(self.0.agent_settings()?)
    }

    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings> {
        Ok(self.0.agent_set_level(&level)?)
    }

    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_paused(paused)?)
    }

    /// Lets a kind of action run on its own, or stops it.
    /// `rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }

    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun> {
        Ok(self.0.agent_run()?)
    }

    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun> {
        Ok(self.0.agent_ask()?)
    }

    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_proposals()?)
    }

    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_log(limit)?)
    }

    /// Applies a pending proposal, as the person. `rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_approve(&id)?)
    }

    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_decline(&id)?)
    }

    /// Takes back what a proposal did. `rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_undo(&id)?)
    }

    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal> {
        Ok(self.0.agent_later(&id, days)?)
    }

    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings> {
        Ok(self.0.agent_mute(&id)?)
    }

    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings> {
        Ok(self.0.agent_unmute(&action)?)
    }

    /// The weekly look's day, 1 (Monday) to 7, or none. `rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings> {
        Ok(self.0.agent_set_weekly(day)?)
    }

    /// Live memories, newest first, drafts included.
    ///
    /// # Errors
    /// A store failure.
    pub fn memories(&self) -> Result<Vec<Memory>> {
        Ok(self.0.memories()?.into_iter().map(memory).collect())
    }

    /// One live memory.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn memory(&self, id: String) -> Result<Memory> {
        Ok(memory(self.0.memory(&id)?))
    }

    /// Writes a memory the member typed or carried in; returns its id.
    ///
    /// # Errors
    /// `InvalidMemory`.
    pub fn remember(&self, new: NewMemory) -> Result<String> {
        Ok(self.0.remember(&new)?)
    }

    /// Changes a memory's words and kind.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn edit_memory(&self, id: String, text: String, kind: String) -> Result<()> {
        Ok(self.0.edit_memory(&id, &text, &kind)?)
    }

    /// The words to carry to another Dutiva app (a confirmed memory, not
    /// one kept on this device only).
    ///
    /// # Errors
    /// `MemoryNotFound`; `InvalidMemory` for a draft or a device-only one.
    pub fn carry_text(&self, id: String) -> Result<String> {
        Ok(self.0.carry_text(&id)?)
    }

    /// Keeps what the member carried in: `imported`, no assistant consent.
    ///
    /// # Errors
    /// `InvalidMemory`: empty, too long, or an unknown kind.
    pub fn keep_carried(&self, text: String, kind: String, device_only: bool) -> Result<String> {
        Ok(self.0.keep_carried(&text, &kind, device_only)?)
    }

    /// Confirms a draft the model proposed, with consent.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn confirm_memory(&self, id: String) -> Result<()> {
        Ok(self.0.confirm_memory(&id)?)
    }

    /// Declines a draft: it is deleted.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn decline_memory(&self, id: String) -> Result<()> {
        Ok(self.0.decline_memory(&id)?)
    }

    /// Lets the assistant read a memory, or stops it.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn set_memory_consent(&self, id: String, allow: bool) -> Result<()> {
        Ok(self.0.set_memory_consent(&id, allow)?)
    }

    /// Withdraws the assistant's access to every memory.
    ///
    /// # Errors
    /// A store failure.
    pub fn revoke_all_memory_consent(&self) -> Result<()> {
        Ok(self.0.revoke_all_memory_consent()?)
    }

    /// Moves a memory to this device only, or back; returns its id afterwards.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn set_memory_device_only(&self, id: String, device_only: bool) -> Result<String> {
        Ok(self.0.set_memory_device_only(&id, device_only)?)
    }

    /// Deletes a memory everywhere.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn forget_memory(&self, id: String) -> Result<()> {
        Ok(self.0.forget_memory(&id)?)
    }

    /// Memories waiting for "still true?".
    ///
    /// # Errors
    /// A store failure.
    pub fn memories_due_for_review(&self) -> Result<Vec<Memory>> {
        Ok(self
            .0
            .memories_due_for_review()?
            .into_iter()
            .map(memory)
            .collect())
    }

    /// The member's answer to "still true?".
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn answer_memory_review(&self, id: String, still_true: bool) -> Result<()> {
        Ok(self.0.answer_memory_review(&id, still_true)?)
    }

    /// What the assistant may read, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn assistant_context(&self, limit: u32) -> Result<Vec<Memory>> {
        Ok(self
            .0
            .assistant_context(limit)?
            .into_iter()
            .map(memory)
            .collect())
    }

    /// Where the assistant thinks on this device: `dutiva`, `device` or
    /// `own`.
    ///
    /// # Errors
    /// A product without an assistant; a vault read.
    pub fn assistant_brain(&self) -> Result<String> {
        Ok(self.0.assistant_brain()?)
    }

    /// Chooses where the assistant thinks.
    ///
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a vault write.
    pub fn set_assistant_brain(&self, brain: String) -> Result<()> {
        Ok(self.0.set_assistant_brain(&brain)?)
    }

    /// The person's own model, if one is kept.
    ///
    /// # Errors
    /// A product without an assistant; a vault read.
    pub fn own_model(&self) -> Result<Option<OwnModel>> {
        Ok(self.0.own_model()?)
    }

    /// Keeps the person's own model and key or token (`Some("")` forgets
    /// it, `None` keeps the one kept for the same address).
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`); `InvalidMessage` for an
    /// empty model name; a vault write.
    pub fn set_own_model(&self, url: String, model: String, key: Option<String>) -> Result<()> {
        Ok(self.0.set_own_model(&url, &model, key)?)
    }

    /// Forgets the person's own model and its key; the conversations kept
    /// here go too when `forget_talks`.
    ///
    /// # Errors
    /// A vault write.
    pub fn clear_own_model(&self, forget_talks: bool) -> Result<()> {
        Ok(self.0.clear_own_model(forget_talks)?)
    }

    /// The models an address serves.
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`, `needs_key`), `Offline`.
    pub fn own_model_probe(&self, url: String, key: Option<String>) -> Result<Vec<String>> {
        Ok(self.0.own_model_probe(&url, key)?)
    }

    /// Builds a turn for a model on this device, after the crisis check;
    /// the person's words are filed (a crisis turn files the fixed reply,
    /// or nothing).
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`,
    /// `thread_not_found`, `dutiva_brain`); another product or language.
    pub fn assistant_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<AssistantTurn> {
        Ok(self.0.assistant_turn(thread_id.as_deref(), &text, &lang)?)
    }

    /// Files a device model's whole reply, kept on this device only.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`), `Server` (`local_empty`); a vault
    /// write.
    pub fn assistant_answer(
        &self,
        thread_id: String,
        message_id: String,
        reply: String,
    ) -> Result<AssistantReply> {
        Ok(self.0.assistant_answer(&thread_id, &message_id, &reply)?)
    }

    /// A turn with the person's own model, streamed: `turn`, the reply's
    /// pieces as the model writes them, then `done` with the reply as
    /// filed. A crisis turn ends after `turn` and reaches no model.
    ///
    /// # Errors
    /// `Rejected` (`not_own_brain`, `empty_message`, `thread_not_found`,
    /// `needs_key`, `own_model_unreachable`, `own_model_missing`), `Server`.
    pub fn assistant_own_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        listener: Arc<dyn AssistantListener>,
    ) -> Result<bool> {
        Ok(self
            .0
            .assistant_own_send(thread_id.as_deref(), &text, &lang, &mut |e| {
                listener.on_event(assistant_event(e))
            })?)
    }

    /// Takes back the person's words (the model could not answer); returns
    /// them.
    ///
    /// # Errors
    /// `InvalidMessage` for words not in that thread; a vault write.
    pub fn assistant_take_back(&self, thread_id: String, message_id: String) -> Result<String> {
        Ok(self.0.assistant_take_back(&thread_id, &message_id)?)
    }

    /// What a local model proposed in one conversation, oldest first.
    ///
    /// # Errors
    /// A vault read.
    pub fn assistant_proposals(&self, thread_id: String) -> Result<Vec<LocalProposal>> {
        Ok(self.0.assistant_proposals(&thread_id)?)
    }

    /// A one-off ask for a model on this device (`greeting`, `letter` on
    /// `today`): its lines, or none when there is nothing to ask.
    ///
    /// # Errors
    /// `InvalidMessage` for an unknown ask, language or day.
    pub fn assistant_ask(
        &self,
        kind: String,
        lang: String,
        today: String,
    ) -> Result<Vec<ChatLine>> {
        Ok(self.0.assistant_ask(&kind, &lang, &today)?)
    }

    /// Files a device model's answer to a one-off ask: the greeting's line,
    /// or the letter, kept.
    ///
    /// # Errors
    /// As `assistant_ask`; a vault write.
    pub fn assistant_asked(
        &self,
        kind: String,
        lang: String,
        today: String,
        reply: String,
    ) -> Result<Option<String>> {
        Ok(self.0.assistant_asked(&kind, &lang, &today, &reply)?)
    }

    /// A copy of everything the member owns, as JSON.
    ///
    /// # Errors
    /// The online errors.
    pub fn export_data(&self) -> Result<String> {
        Ok(self.0.export_data()?)
    }

    /// Erases the account on the server, then forgets this device's copy.
    ///
    /// # Errors
    /// The online errors; then nothing here is forgotten.
    pub fn delete_account(&self) -> Result<()> {
        Ok(self.0.delete_account()?)
    }

    /// RFC 3339 time of the last complete sync.
    ///
    /// # Errors
    /// A store failure.
    pub fn last_sync_at(&self) -> Result<Option<String>> {
        Ok(self.0.last_sync_at()?)
    }

    /// Whether Dutiva's cloud AI answers on this build at all (off for now):
    /// "where it thinks" shows Dutiva's choice off while it does not.
    pub fn cloud_ai_on(&self) -> Result<bool> {
        Ok(self.0.cloud_ai_on())
    }

    /// The check-in for `day` (`YYYY-MM-DD`), if there is one.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day.
    pub fn checkin(&self, day: String) -> Result<Option<Checkin>> {
        Ok(self.0.checkin(&day)?.map(checkin))
    }

    /// The device's recent check-ins, newest day first.
    ///
    /// # Errors
    /// A store failure.
    pub fn recent_checkins(&self) -> Result<Vec<Checkin>> {
        Ok(self.0.recent_checkins()?.into_iter().map(checkin).collect())
    }

    /// Saves `day`'s check-in, replacing its mood, energy, sensory load, note and who may read it.
    ///
    /// # Errors
    /// `InvalidCheckin`: a bad day, a scale outside 1 to 5, nothing said,
    /// or a product without check-ins.
    pub fn save_checkin(
        &self,
        day: String,
        mood: Option<u8>,
        energy: Option<u8>,
        note: Option<String>,
        sensory_load: Option<u8>,
        mira_reads: bool,
    ) -> Result<Checkin> {
        Ok(checkin(self.0.save_checkin(
            &day,
            mood,
            energy,
            note.as_deref(),
            sensory_load,
            mira_reads,
        )?))
    }

    /// The guided-exercise catalogue.
    ///
    /// # Errors
    /// The online errors.
    pub fn exercises(&self) -> Result<Vec<Exercise>> {
        Ok(self.0.exercises()?.into_iter().map(exercise).collect())
    }

    /// Starts a run of an exercise; returns its id.
    ///
    /// # Errors
    /// The online errors.
    pub fn start_exercise(&self, exercise_id: String, proposed_by_mira: bool) -> Result<String> {
        Ok(self.0.start_exercise(&exercise_id, proposed_by_mira)?)
    }

    /// Finishes a run, keeping what the member wrote.
    ///
    /// # Errors
    /// The online errors.
    pub fn finish_exercise(
        &self,
        run_id: String,
        answers: Vec<ExerciseAnswer>,
        closing: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .finish_exercise(&run_id, &answers, closing.as_deref())?)
    }

    /// The paths and the member's place on them.
    ///
    /// # Errors
    /// The online errors.
    pub fn paths(&self) -> Result<Paths> {
        Ok(paths_view(self.0.paths()?))
    }

    /// Starts a path (one active at a time); returns the enrolment's id.
    ///
    /// # Errors
    /// `InvalidPractice`, the online errors.
    pub fn start_path(&self, path_id: String) -> Result<String> {
        Ok(self.0.start_path(&path_id)?)
    }

    /// Checks or unchecks a step of the active path.
    ///
    /// # Errors
    /// `InvalidPractice`, the online errors.
    pub fn set_path_step(&self, enrollment_id: String, position: u32, done: bool) -> Result<()> {
        Ok(self.0.set_path_step(&enrollment_id, position, done)?)
    }

    /// Leaves the active path.
    ///
    /// # Errors
    /// The online errors.
    pub fn leave_path(&self, enrollment_id: String) -> Result<()> {
        Ok(self.0.leave_path(&enrollment_id)?)
    }

    /// Starts an exercise Mira suggested, on the member's yes.
    ///
    /// # Errors
    /// `InvalidMessage`, the online errors.
    pub fn keep_mira_exercise(&self, message_id: String, index: u32) -> Result<ExerciseRun> {
        let (run_id, e) = self.0.keep_mira_exercise(&message_id, index)?;
        Ok(ExerciseRun {
            run_id,
            exercise: exercise(e),
        })
    }

    /// Starts a path Mira suggested, on the member's yes.
    ///
    /// # Errors
    /// `InvalidMessage`, `InvalidPractice`, the online errors.
    pub fn keep_mira_path(&self, message_id: String, index: u32) -> Result<String> {
        Ok(self.0.keep_mira_path(&message_id, index)?)
    }

    /// The member's handle, standing and rooms.
    ///
    /// # Errors
    /// The online errors.
    pub fn community_me(&self) -> Result<CommunityMe> {
        Ok(self.0.community_me()?)
    }

    /// The rooms, in order.
    ///
    /// # Errors
    /// The online errors.
    pub fn spaces(&self) -> Result<Vec<CommunitySpace>> {
        Ok(self.0.spaces()?.into_iter().map(community_space).collect())
    }

    /// Joins or leaves a room.
    ///
    /// # Errors
    /// The online errors.
    pub fn set_space_joined(&self, space_id: String, joined: bool) -> Result<()> {
        Ok(self.0.set_space_joined(&space_id, joined)?)
    }

    /// A room's threads, 30 at a time.
    ///
    /// # Errors
    /// The online errors.
    /// The server's fixed topic list, in order.
    pub fn topic_list(&self) -> Result<Vec<CommunityTopic>> {
        Ok(self.0.topic_list()?)
    }

    /// The member's topics, oldest first — never sent anywhere.
    pub fn topics(&self) -> Result<Vec<TopicView>> {
        Ok(self.0.topics()?)
    }

    /// The "not interested" keys.
    pub fn topic_blocks(&self) -> Result<Vec<String>> {
        Ok(self.0.topic_blocks()?)
    }

    /// Pick a topic (`source` `member` or `mira`).
    pub fn add_topic(&self, key: String, source: String) -> Result<()> {
        Ok(self.0.add_topic(&key, &source)?)
    }

    /// Take a topic off.
    pub fn remove_topic(&self, key: String) -> Result<()> {
        Ok(self.0.remove_topic(&key)?)
    }

    /// "Not interested in this topic".
    pub fn block_topic(&self, key: String) -> Result<()> {
        Ok(self.0.block_topic(&key)?)
    }

    /// Undo a "not interested".
    pub fn unblock_topic(&self, key: String) -> Result<()> {
        Ok(self.0.unblock_topic(&key)?)
    }

    /// For you, ranked on the device.
    pub fn for_you(&self) -> Result<Vec<RankedPost>> {
        Ok(self
            .0
            .for_you()?
            .into_iter()
            .map(|r| RankedPost {
                post: community_post(r.post),
                reason: r.reason,
            })
            .collect())
    }

    /// Today's private moments, in priority order.
    pub fn moments(&self, today: String) -> Result<Vec<PrivateMomentView>> {
        Ok(self
            .0
            .moments(&today)?
            .into_iter()
            .map(private_moment)
            .collect())
    }

    /// For you, whole: ranked posts with private moments woven in.
    pub fn for_you_feed(&self, today: String) -> Result<Vec<FeedItemView>> {
        Ok(self
            .0
            .for_you_feed(&today)?
            .into_iter()
            .map(feed_item)
            .collect())
    }

    pub fn following_feed(&self, today: String) -> Result<Vec<FeedItemView>> {
        Ok(self
            .0
            .following_feed(&today)?
            .into_iter()
            .map(feed_item)
            .collect())
    }

    /// Following's next older page, thirty posts per tap.
    pub fn following_feed_page(
        &self,
        today: String,
        before: Option<String>,
    ) -> Result<Vec<FeedItemView>> {
        Ok(self
            .0
            .following_feed_page(&today, before.as_deref())?
            .into_iter()
            .map(feed_item)
            .collect())
    }

    /// Today's shared check-in row: the member's own circle first.
    pub fn shared_checkins(&self) -> Result<Vec<SharedCheckin>> {
        Ok(self
            .0
            .shared_checkins()?
            .into_iter()
            .map(shared_checkin)
            .collect())
    }

    /// Marks a circle opened; kept on this device only.
    pub fn mark_checkin_opened(&self, id: String) -> Result<()> {
        Ok(self.0.mark_checkin_opened(&id)?)
    }

    /// Shares today's check-in to the row; the server decides its status.
    pub fn share_checkin(
        &self,
        mood: String,
        line: Option<String>,
        lang: String,
    ) -> Result<PostOutcome> {
        let out = self.0.share_checkin(&mood, line.as_deref(), &lang)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }

    /// Holds a shared check-in, or unholds it.
    pub fn set_checkin_held(&self, checkin_id: String, held: bool) -> Result<()> {
        Ok(self.0.set_checkin_held(&checkin_id, held)?)
    }

    /// Takes the member's own shared check-in down.
    pub fn take_down_checkin(&self, checkin_id: String) -> Result<()> {
        Ok(self.0.take_down_checkin(&checkin_id)?)
    }

    /// A handle's profile, with shared milestones and posts.
    pub fn profile(&self, handle: String) -> Result<CommunityProfile> {
        Ok(community_profile(self.0.profile(&handle)?))
    }

    /// Follows a handle, or unfollows it. Quiet — they are never told.
    pub fn set_handle_following(&self, handle: String, following: bool) -> Result<()> {
        Ok(self.0.set_handle_following(&handle, following)?)
    }

    /// Blocks a handle, or unblocks it. Quiet — they are never told.
    pub fn set_handle_blocked(&self, handle: String, blocked: bool) -> Result<()> {
        Ok(self.0.set_handle_blocked(&handle, blocked)?)
    }

    /// Shares a vault milestone as its own kind of post.
    pub fn share_milestone(
        &self,
        space_id: String,
        milestone_id: String,
        audience: String,
    ) -> Result<PostOutcome> {
        let out = self
            .0
            .share_milestone(&space_id, &milestone_id, &audience)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }

    /// Saves the profile's one about line; the server moderates it.
    pub fn set_about(&self, about: String) -> Result<PostOutcome> {
        let out = self.0.set_about(&about)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }

    /// Whether "Private moments in my feed" is on.
    pub fn private_moments_on(&self) -> Result<bool> {
        Ok(self.0.private_moments_on()?)
    }

    /// Turns private moments in the feed on or off.
    pub fn set_private_moments_on(&self, on: bool) -> Result<()> {
        Ok(self.0.set_private_moments_on(on)?)
    }

    /// The milestones the member marked in Story, newest first.
    pub fn milestones(&self) -> Result<Vec<MilestoneView>> {
        Ok(self.0.milestones()?)
    }

    /// Marks a milestone: the member's words and the day they chose.
    pub fn mark_milestone(&self, text: String, day: String) -> Result<String> {
        Ok(self.0.mark_milestone(&text, &day)?)
    }

    /// Takes a milestone mark off.
    pub fn unmark_milestone(&self, id: String) -> Result<()> {
        Ok(self.0.unmark_milestone(&id)?)
    }

    /// Notes the milestone became a post.
    pub fn milestone_shared(&self, id: String, post_id: String) -> Result<()> {
        Ok(self.0.milestone_shared(&id, &post_id)?)
    }

    /// Holds a post, or unholds it — the feed's one gesture.
    pub fn set_post_held(&self, post_id: String, held: bool) -> Result<()> {
        Ok(self.0.set_post_held(&post_id, held)?)
    }

    /// Saves a post to the private shelf, or takes it off.
    pub fn set_post_saved(&self, post_id: String, saved: bool) -> Result<()> {
        Ok(self.0.set_post_saved(&post_id, saved)?)
    }

    /// The shelf: saved posts, newest save first.
    pub fn saved_posts(&self) -> Result<Vec<CommunityPost>> {
        Ok(self
            .0
            .saved_posts()?
            .into_iter()
            .map(community_post)
            .collect())
    }

    /// Muted handles, on the device.
    pub fn muted_handles(&self) -> Result<Vec<String>> {
        Ok(self.0.muted_handles()?)
    }

    /// Mutes a handle, or unmutes it. Quiet — they are never told.
    pub fn set_handle_muted(&self, handle: String, muted: bool) -> Result<()> {
        Ok(self.0.set_handle_muted(&handle, muted)?)
    }

    pub fn threads(&self, space_id: String, before: Option<String>) -> Result<Vec<CommunityPost>> {
        Ok(self
            .0
            .threads(&space_id, before.as_deref())?
            .into_iter()
            .map(community_post)
            .collect())
    }

    /// A thread with its replies.
    ///
    /// # Errors
    /// `InvalidPost`, the online errors.
    pub fn thread(&self, post_id: String) -> Result<CommunityThread> {
        let (first, replies) = self.0.thread(&post_id)?;
        Ok(CommunityThread {
            first: community_post(first),
            replies: replies.into_iter().map(community_post).collect(),
        })
    }

    /// Chooses the member's handle.
    ///
    /// # Errors
    /// `Rejected` (`handle_invalid:<reason>`, `handle_taken`), the online errors.
    pub fn create_handle(&self, handle: String) -> Result<()> {
        Ok(self.0.create_handle(&handle)?)
    }

    /// Posts or replies; the server decides what happens to it.
    ///
    /// # Errors
    /// `InvalidPost`, `Rejected`, the online errors.
    pub fn post(
        &self,
        space_id: String,
        parent_id: Option<String>,
        body: String,
        media_path: Option<String>,
        audience: String,
    ) -> Result<PostOutcome> {
        let o = self.0.post(
            &space_id,
            parent_id.as_deref(),
            &body,
            media_path.as_deref(),
            &audience,
        )?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Published posts in a room containing the words (two characters or more).
    ///
    /// # Errors
    /// The online errors.
    pub fn search_room(&self, space_id: String, query: String) -> Result<Vec<CommunityPost>> {
        Ok(self
            .0
            .search_room(&space_id, &query)?
            .into_iter()
            .map(community_post)
            .collect())
    }

    /// Shares a check-in's note to the public square; the server decides it.
    ///
    /// # Errors
    /// `InvalidPost`, the online errors.
    pub fn share_to_square(&self, note: String) -> Result<PostOutcome> {
        let o = self.0.share_to_square(&note)?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Changes the words of the member's own post; the server decides again.
    ///
    /// # Errors
    /// `InvalidPost`, `Rejected` (`not_editable`), the online errors.
    pub fn edit_post(&self, post_id: String, body: String) -> Result<PostOutcome> {
        let o = self.0.edit_post(&post_id, &body)?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Asks a person to look again (`post`, `note` or `request`).
    ///
    /// # Errors
    /// `InvalidPost`, `Rejected` (`not_appealable`), the online errors.
    pub fn appeal(&self, kind: String, id: String, note: Option<String>) -> Result<()> {
        Ok(self.0.appeal(&kind, &id, note.as_deref())?)
    }

    /// The community on Today: the square's newest posts by people, this
    /// week's count, and up to two joined rooms' newest.
    ///
    /// # Errors
    /// The online errors.
    pub fn community_pulse(&self) -> Result<CommunityPulse> {
        let p = self.0.community_pulse()?;
        Ok(CommunityPulse {
            square: p.square.map(community_space),
            posts: p.posts.into_iter().map(community_post).collect(),
            week_count: p.week_count,
            rooms: p
                .rooms
                .into_iter()
                .map(|r| CommunityRoomPulse {
                    space: community_space(r.space),
                    post: community_post(r.post),
                })
                .collect(),
        })
    }

    /// Whether the house bot's posts are hidden ("Bot replies" off).
    ///
    /// # Errors
    /// `Store`.
    pub fn hide_bots(&self) -> Result<bool> {
        Ok(self.0.hide_bots()?)
    }

    /// Hides or shows the house bot's posts (the device keeps it at once).
    ///
    /// # Errors
    /// `Store`, the online errors.
    pub fn set_hide_bots(&self, hidden: bool) -> Result<()> {
        Ok(self.0.set_hide_bots(hidden)?)
    }

    /// Deletes one of the member's own posts.
    ///
    /// # Errors
    /// The online errors.
    pub fn delete_post(&self, post_id: String) -> Result<()> {
        Ok(self.0.delete_post(&post_id)?)
    }

    /// Reports a post.
    ///
    /// # Errors
    /// `InvalidPost`, the online errors.
    pub fn report_post(&self, post_id: String, reason: String, note: Option<String>) -> Result<()> {
        Ok(self.0.report_post(&post_id, &reason, note.as_deref())?)
    }

    /// The notes inbox.
    ///
    /// # Errors
    /// The online errors.
    pub fn notes(&self) -> Result<NotesInbox> {
        Ok(self.0.notes()?)
    }

    /// A thread's notes, oldest first; older with `before`.
    ///
    /// # Errors
    /// `InvalidPost`, the online errors.
    pub fn note_thread(&self, thread_id: String, before: Option<String>) -> Result<NoteThreadView> {
        Ok(self.0.note_thread(&thread_id, before.as_deref())?)
    }

    /// Asks to write to a post's author.
    ///
    /// # Errors
    /// `InvalidPost`, `Rejected` (`tier_gate`, `request_pending`, `unavailable`), the online errors.
    pub fn request_note(
        &self,
        post_id: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<NoteRequestOutcome> {
        let o = self
            .0
            .request_note(&post_id, &body, media_path.as_deref())?;
        Ok(NoteRequestOutcome {
            status: o.status,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Asks to write to a handle directly, from a profile or check-in.
    ///
    /// # Errors
    /// The online errors.
    pub fn request_note_to_handle(
        &self,
        handle: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<NoteRequestOutcome> {
        let o = self
            .0
            .request_note_to_handle(&handle, &body, media_path.as_deref())?;
        Ok(NoteRequestOutcome {
            status: o.status,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Accepts a request (the new thread's id) or lets it go.
    ///
    /// # Errors
    /// The online errors.
    pub fn respond_note(&self, request_id: String, accept: bool) -> Result<Option<String>> {
        Ok(self.0.respond_note(&request_id, accept)?)
    }

    /// Sends a note; the server decides it.
    ///
    /// # Errors
    /// `InvalidPost`, `Rejected`, the online errors.
    pub fn send_note(
        &self,
        thread_id: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<PostOutcome> {
        let o = self.0.send_note(&thread_id, &body, media_path.as_deref())?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    /// Blocks the other member in a thread.
    ///
    /// # Errors
    /// The online errors.
    pub fn block_in_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.block_in_thread(&thread_id)?)
    }

    /// Unblocks someone, by the inbox's key.
    ///
    /// # Errors
    /// The online errors.
    pub fn unblock(&self, key: String) -> Result<()> {
        Ok(self.0.unblock(&key)?)
    }

    /// Reports a note.
    ///
    /// # Errors
    /// `InvalidPost`, the online errors.
    pub fn report_note(
        &self,
        message_id: String,
        reason: String,
        note: Option<String>,
    ) -> Result<()> {
        Ok(self.0.report_note(&message_id, &reason, note.as_deref())?)
    }

    /// Uploads a photo the member picked (re-encoded, no metadata); its path.
    ///
    /// # Errors
    /// `InvalidPhoto` (`type`, `size`), the online errors.
    pub fn upload_photo(&self, bytes: Vec<u8>) -> Result<String> {
        Ok(self.0.upload_photo(&bytes)?)
    }

    /// A link to show a photo, good for an hour.
    ///
    /// # Errors
    /// The online errors.
    pub fn photo_url(&self, path: String) -> Result<String> {
        Ok(self.0.photo_url(&path)?)
    }

    /// The Knowledge Centre's topics (members see published ones only).
    ///
    /// # Errors
    /// `InvalidPractice`, the online errors.
    pub fn knowledge_topics(&self) -> Result<Vec<KnowledgeTopic>> {
        Ok(self
            .0
            .knowledge_topics()?
            .into_iter()
            .map(knowledge_topic)
            .collect())
    }

    /// Whether the member is staff (the way to the review desk).
    ///
    /// # Errors
    /// The online errors.
    pub fn knowledge_staff(&self) -> Result<bool> {
        Ok(self.0.knowledge_staff()?)
    }

    /// The review desk (staff only).
    ///
    /// # Errors
    /// The online errors.
    pub fn knowledge_review(&self) -> Result<ReviewDesk> {
        Ok(review_desk(self.0.knowledge_review()?))
    }

    /// Decides one item: approve, publish, send back (with a note), retire.
    ///
    /// # Errors
    /// `InvalidPractice`, the online errors.
    pub fn review_knowledge_item(
        &self,
        kind: String,
        key: String,
        action: String,
        note: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .review_knowledge_item(&kind, &key, &action, note.as_deref())?)
    }

    /// The library's reads in `lang`.
    ///
    /// # Errors
    /// `InvalidPractice`, the online errors.
    pub fn library_reads(&self, lang: String) -> Result<Vec<LibraryRead>> {
        Ok(self
            .0
            .library_reads(&lang)?
            .into_iter()
            .map(|x| LibraryRead {
                minutes: dutiva_core::library::read_minutes(&x.body),
                slug: x.slug,
                title: x.title,
                body: x.body,
                source_label: x.source_label,
                source_url: x.source_url,
                theme: x.theme,
                exercise_slug: x.exercise_slug,
            })
            .collect())
    }

    /// The member's field guide.
    ///
    /// # Errors
    /// A store failure.
    pub fn guide(&self) -> Result<Guide> {
        Ok(guide_view(self.0.guide()?))
    }

    /// Adds a line in the member's words; returns its id. `kind` defaults
    /// to the section's first, `mode` (s4 only) to steady.
    ///
    /// # Errors
    /// `InvalidGuide`.
    pub fn add_guide_line(
        &self,
        section: String,
        kind: Option<String>,
        body: String,
        mode: Option<String>,
    ) -> Result<String> {
        Ok(self
            .0
            .add_guide_line(&section, kind.as_deref(), &body, mode.as_deref())?)
    }

    /// Changes a line's words and kind; new words re-affirm it.
    ///
    /// # Errors
    /// `InvalidGuide`.
    pub fn edit_guide_line(&self, id: String, body: String, kind: String) -> Result<()> {
        Ok(self.0.edit_guide_line(&id, &body, &kind)?)
    }

    /// "Still true?" — yes.
    ///
    /// # Errors
    /// `InvalidGuide` for a line that is gone.
    pub fn affirm_guide_line(&self, id: String) -> Result<()> {
        Ok(self.0.affirm_guide_line(&id)?)
    }

    /// Points a line at one thing, or at nothing when both are `None`.
    ///
    /// # Errors
    /// `InvalidGuide` for half a link, an unknown kind or a line that is gone.
    pub fn set_guide_line_link(
        &self,
        id: String,
        link_type: Option<String>,
        link_ref: Option<String>,
    ) -> Result<()> {
        Ok(self
            .0
            .set_guide_line_link(&id, link_type.as_deref(), link_ref.as_deref())?)
    }

    /// Pairs a move in s5 with the sign it answers, or unpairs it.
    ///
    /// # Errors
    /// `InvalidGuide` unless a live move and a live sign in s5.
    pub fn pair_guide_line(&self, id: String, sign_id: Option<String>) -> Result<()> {
        Ok(self.0.pair_guide_line(&id, sign_id.as_deref())?)
    }

    /// The glance for the seven days ending `today`.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day.
    pub fn glance(&self, today: String) -> Result<Glance> {
        let g = self.0.glance(&today)?;
        Ok(Glance {
            week: g.week,
            checkins: g.checkins,
            mood_avg_tenths: g.mood_avg_tenths,
            energy_avg_tenths: g.energy_avg_tenths,
            habit_keeps: g
                .habit_keeps
                .into_iter()
                .map(|(name, days)| HabitKeep { name, days })
                .collect(),
            keeps: g.keeps,
            empty: g.empty,
            low_days: g.low_days,
            low_kept: g.low_kept,
        })
    }

    /// "Your days": earlier days with a check-in, a habit kept or a journal
    /// entry, and today for its entries; newest first. `offset_minutes` is
    /// the member's offset east of UTC.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or offset.
    pub fn your_days(
        &self,
        today: String,
        count: u32,
        offset_minutes: i32,
    ) -> Result<Vec<DayCard>> {
        Ok(self.0.your_days(&today, count, offset_minutes)?)
    }

    /// The journal, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn journal_entries(&self) -> Result<Vec<JournalEntry>> {
        Ok(self.0.journal_entries()?)
    }

    /// Writes a private journal entry; its id.
    ///
    /// # Errors
    /// `InvalidCheckin` for an empty or long entry.
    pub fn add_journal_entry(&self, body: String) -> Result<String> {
        Ok(self.0.add_journal_entry(&body)?)
    }

    /// Replaces an entry's words.
    ///
    /// # Errors
    /// `InvalidCheckin` for empty or long words, or an entry that is gone.
    pub fn edit_journal_entry(&self, id: String, body: String) -> Result<()> {
        Ok(self.0.edit_journal_entry(&id, &body)?)
    }

    /// Lets Mira read an entry, or takes that back.
    ///
    /// # Errors
    /// `InvalidCheckin` for an entry that is gone.
    pub fn share_journal_entry(&self, id: String, shared: bool) -> Result<()> {
        Ok(self.0.share_journal_entry(&id, shared)?)
    }

    /// Deletes an entry.
    ///
    /// # Errors
    /// `InvalidCheckin` for an entry that is gone.
    pub fn delete_journal_entry(&self, id: String) -> Result<()> {
        Ok(self.0.delete_journal_entry(&id)?)
    }

    /// This week's Sunday letter; on a Sunday with `write`, Mira writes it.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or an unknown language.
    pub fn sunday_letter(
        &self,
        today: String,
        lang: String,
        write: bool,
    ) -> Result<Option<Letter>> {
        Ok(self.0.sunday_letter(&today, &lang, write)?)
    }

    /// Your record, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn record_items(&self) -> Result<Vec<RecordItem>> {
        Ok(self.0.record_items()?)
    }

    /// Adds an item to Your record; its id.
    ///
    /// # Errors
    /// `InvalidCheckin` for an unknown kind, an empty or long name, a long
    /// note or a malformed date.
    pub fn add_record_item(
        &self,
        kind: String,
        title: String,
        note: Option<String>,
        occurred_on: Option<String>,
    ) -> Result<String> {
        Ok(self
            .0
            .add_record_item(&kind, &title, note.as_deref(), occurred_on.as_deref())?)
    }

    /// Lets Mira read a record item, or takes that back.
    ///
    /// # Errors
    /// `InvalidCheckin` for an item that is gone.
    pub fn share_record_item(&self, id: String, shared: bool) -> Result<()> {
        Ok(self.0.share_record_item(&id, shared)?)
    }

    /// Removes a record item.
    ///
    /// # Errors
    /// `InvalidCheckin` for an item that is gone.
    pub fn remove_record_item(&self, id: String) -> Result<()> {
        Ok(self.0.remove_record_item(&id)?)
    }

    /// The name on the member's account, if they gave one.
    ///
    /// # Errors
    /// The online errors.
    pub fn member_name(&self) -> Result<Option<String>> {
        Ok(self.0.member_name()?)
    }

    /// What the product's speech service can do.
    ///
    /// # Errors
    /// The online errors.
    pub fn voice_caps(&self) -> Result<VoiceCaps> {
        let c = self.0.voice_caps()?;
        Ok(VoiceCaps {
            stt: c.stt,
            tts: c.tts,
        })
    }

    /// One phrase (16-bit mono PCM at `sample_rate`) to text, through the
    /// product's own service; nothing is kept.
    ///
    /// # Errors
    /// `InvalidMessage` for bad audio or language; the online errors.
    pub fn transcribe(&self, pcm: Vec<u8>, sample_rate: u32, lang: String) -> Result<String> {
        Ok(self.0.transcribe(&pcm, sample_rate, &lang)?)
    }

    /// A text said aloud by the product's own service: the audio.
    ///
    /// # Errors
    /// `InvalidMessage` for nothing to say; the online errors.
    pub fn synthesize(&self, text: String, lang: String) -> Result<Vec<u8>> {
        Ok(self.0.synthesize(&text, &lang)?)
    }

    /// How many pages, record items and check-ins Mira may read, on this
    /// device (S7: the count includes check-ins, and a part whose
    /// journey switch is off counts nothing).
    ///
    /// # Errors
    /// A store failure.
    pub fn shared_with_mira_count(&self) -> Result<u32> {
        Ok(self.0.shared_with_mira_count()?)
    }

    /// Stops Mira reading every page, record item and check-in; how many
    /// there were.
    ///
    /// # Errors
    /// `InvalidCheckin` for another product; a store failure.
    pub fn stop_sharing_everything(&self) -> Result<u32> {
        Ok(self.0.stop_sharing_everything()?)
    }

    /// Which parts of the journey Mira may read (S7).
    ///
    /// # Errors
    /// `InvalidCheckin` for another product; a store failure.
    pub fn journey_privacy(&self) -> Result<JourneyPrivacy> {
        let p = self.0.journey_privacy()?;
        Ok(JourneyPrivacy {
            mood_chart: p.mood_chart,
            milestones: p.milestones,
            journal: p.journal,
            patterns: p.patterns,
        })
    }

    /// Opens or closes one part of the journey to Mira (S7).
    ///
    /// # Errors
    /// `InvalidCheckin` for an unknown part, or another product; a store
    /// failure.
    pub fn set_journey_privacy(&self, part: String, allowed: bool) -> Result<()> {
        Ok(self.0.set_journey_privacy(&part, allowed)?)
    }

    /// Whether Mira may use services outside Canada (online).
    ///
    /// # Errors
    /// The online errors.
    pub fn cloud_ai_consent(&self) -> Result<bool> {
        Ok(self.0.cloud_ai_consent()?)
    }

    /// Gives or takes back consent to services outside Canada.
    ///
    /// # Errors
    /// The online errors.
    pub fn set_cloud_ai_consent(&self, allow: bool) -> Result<()> {
        Ok(self.0.set_cloud_ai_consent(allow)?)
    }

    /// Makes reviewed knowledge findable by Mira; how many are left.
    ///
    /// # Errors
    /// The online errors (`forbidden` for anyone who is not staff).
    pub fn index_reviewed_knowledge(&self) -> Result<u32> {
        Ok(self.0.index_reviewed_knowledge()?)
    }

    /// The member's reminder settings, or the web's defaults.
    ///
    /// # Errors
    /// The online errors.
    pub fn reminder_prefs(&self) -> Result<ReminderPrefs> {
        let p = self.0.reminder_prefs()?;
        Ok(ReminderPrefs {
            checkin: p.checkin,
            habits: p.habits,
            time_local: p.time_local,
            days: p.days,
            quiet_until: p.quiet_until,
        })
    }

    /// Saves the member's reminder settings.
    ///
    /// # Errors
    /// `Rejected` (`invalid_reminder`) for a malformed time, days or date;
    /// the online errors.
    pub fn save_reminder_prefs(&self, prefs: ReminderPrefs) -> Result<()> {
        Ok(self
            .0
            .save_reminder_prefs(&dutiva_core::reminders::ReminderPrefs {
                checkin: prefs.checkin,
                habits: prefs.habits,
                time_local: prefs.time_local,
                days: prefs.days,
                quiet_until: prefs.quiet_until,
            })?)
    }

    /// Keeps where to reach this browser or device for reminders: its push
    /// endpoint and keys.
    ///
    /// # Errors
    /// `Rejected` (`invalid_reminder`) for an address or keys the browser
    /// didn't give; the online errors.
    pub fn save_push_endpoint(&self, endpoint: String, p256dh: String, auth: String) -> Result<()> {
        Ok(self.0.save_push_endpoint(&endpoint, &p256dh, &auth)?)
    }

    /// Forgets a push endpoint on the server.
    ///
    /// # Errors
    /// The online errors.
    pub fn drop_push_endpoint(&self, endpoint: String) -> Result<()> {
        Ok(self.0.drop_push_endpoint(&endpoint)?)
    }

    /// Keeps a native device's push address (`apns` or `fcm`), saved
    /// again whenever the OS rotates the token.
    ///
    /// # Errors
    /// `Rejected` (`invalid_reminder`) for an unknown platform or a
    /// token outside the server's bound; the online errors.
    pub fn save_device_token(&self, platform: String, token: String) -> Result<()> {
        Ok(self.0.save_device_token(&platform, &token)?)
    }

    /// Forgets a native device's push address.
    ///
    /// # Errors
    /// The online errors.
    pub fn drop_device_token(&self, token: String) -> Result<()> {
        Ok(self.0.drop_device_token(&token)?)
    }

    /// The member's habits, each ticked or not on `day`.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day.
    pub fn habits(&self, day: String) -> Result<Vec<Habit>> {
        Ok(self.0.habits(&day)?)
    }

    /// Adds a habit; its id.
    ///
    /// # Errors
    /// `InvalidCheckin` for an empty or long name.
    pub fn add_habit(&self, name: String) -> Result<String> {
        Ok(self.0.add_habit(&name)?)
    }

    /// Ticks a habit on `day`, or unticks it.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or a habit that is gone.
    pub fn set_habit_done(&self, id: String, day: String, done: bool) -> Result<()> {
        Ok(self.0.set_habit_done(&id, &day, done)?)
    }

    /// Sets a habit's low-battery version; empty clears it.
    ///
    /// # Errors
    /// `InvalidCheckin` for a long version or a habit that is gone.
    pub fn set_habit_small_version(&self, id: String, text: String) -> Result<()> {
        Ok(self.0.set_habit_small_version(&id, &text)?)
    }

    /// Removes a habit (archived).
    ///
    /// # Errors
    /// `InvalidCheckin` for a habit that is gone.
    pub fn remove_habit(&self, id: String) -> Result<()> {
        Ok(self.0.remove_habit(&id)?)
    }

    /// Puts a line in the provider notes, or takes it out (s9, s5, s8).
    ///
    /// # Errors
    /// `InvalidGuide` for a line elsewhere, or gone.
    pub fn set_guide_line_provider(&self, id: String, include: bool) -> Result<()> {
        Ok(self.0.set_guide_line_provider(&id, include)?)
    }

    /// Keeps a version of the guide as it is now.
    ///
    /// # Errors
    /// The online errors.
    pub fn save_guide_version(&self) -> Result<()> {
        Ok(self.0.save_guide_version()?)
    }

    /// The guide's earlier versions, newest first.
    ///
    /// # Errors
    /// The online errors.
    pub fn guide_versions(&self) -> Result<Vec<GuideVersion>> {
        Ok(self.0.guide_versions()?)
    }

    /// Brings an earlier version back; the result is kept as a new one.
    ///
    /// # Errors
    /// `InvalidGuide`, the online errors.
    pub fn restore_guide_version(&self, version_id: String) -> Result<()> {
        Ok(self.0.restore_guide_version(&version_id)?)
    }

    /// What the provider notes hold for the `days` days ending `today`.
    ///
    /// # Errors
    /// `InvalidGuide` for a malformed day or window.
    pub fn provider_note(&self, today: String, days: u32) -> Result<ProviderNote> {
        let n = self.0.provider_note(&today, days)?;
        Ok(ProviderNote {
            days: n.days,
            checkins: n.checkins,
            mood_avg_tenths: n.mood_avg_tenths,
            energy_avg_tenths: n.energy_avg_tenths,
            guide_lines: n.guide_lines,
            notes: n
                .notes
                .into_iter()
                .map(|(day, note)| NoteLine { day, note })
                .collect(),
            habits: n
                .habits
                .into_iter()
                .map(|(name, days)| HabitKeep { name, days })
                .collect(),
            record: n.record,
        })
    }

    /// Removes a line (archived).
    ///
    /// # Errors
    /// `InvalidGuide` for a line that is gone.
    pub fn remove_guide_line(&self, id: String) -> Result<()> {
        Ok(self.0.remove_guide_line(&id)?)
    }

    /// Lets Mira read a section, or stops her (never `s6`).
    ///
    /// # Errors
    /// `InvalidGuide`.
    pub fn set_guide_section_shared(&self, section: String, shared: bool) -> Result<()> {
        Ok(self.0.set_guide_section_shared(&section, shared)?)
    }

    /// The day's mode, as the member picks it (`None` clears it).
    ///
    /// # Errors
    /// `InvalidCheckin`.
    pub fn set_day_mode(&self, day: String, mode: Option<String>) -> Result<Checkin> {
        Ok(checkin(self.0.set_day_mode(&day, mode.as_deref())?))
    }

    /// Adds a line Mira proposed, in the member's final words; returns its id.
    ///
    /// # Errors
    /// `InvalidMessage`, `InvalidGuide`, the online errors.
    pub fn keep_mira_guide_line(
        &self,
        message_id: String,
        index: u32,
        body: String,
    ) -> Result<String> {
        Ok(self.0.keep_mira_guide_line(&message_id, index, &body)?)
    }

    /// Mira's greeting for the member arriving, or `None`.
    ///
    /// # Errors
    /// `InvalidMessage`, the online errors.
    pub fn mira_greeting(&self, lang: String) -> Result<Option<String>> {
        Ok(self.0.mira_greeting(&lang)?)
    }

    /// Mira's reflection on the check-in just saved, or `None`.
    ///
    /// # Errors
    /// `InvalidMessage`, the online errors.
    pub fn mira_checkin_reflection(
        &self,
        mood: Option<u8>,
        energy: Option<u8>,
        sensory_load: Option<u8>,
        note: String,
        lang: String,
    ) -> Result<Option<String>> {
        Ok(self
            .0
            .mira_checkin_reflection(mood, energy, sensory_load, &note, &lang)?)
    }

    /// The member's conversation with Mira (the newest, or a new one).
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`; `InvalidMessage` without Mira.
    pub fn mira_thread(&self) -> Result<String> {
        Ok(self.0.mira_thread()?)
    }

    /// A page of the conversation, oldest first.
    ///
    /// # Errors
    /// As `mira_thread`.
    pub fn mira_messages(&self, thread_id: String, before: Option<String>) -> Result<MiraPage> {
        Ok(self.0.mira_messages(&thread_id, before.as_deref())?)
    }

    /// Sends the member's message and streams Mira's answer to `listener`.
    /// True when the reply is complete, false when the listener stopped it.
    ///
    /// # Errors
    /// `InvalidMessage`, `Rejected` (`rate_limited`), `Server`, `Offline`,
    /// `SignedOut`.
    pub fn mira_send(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        listener: Arc<dyn MiraListener>,
    ) -> Result<bool> {
        Ok(self.0.mira_send(&thread_id, &message, &lang, &mut |e| {
            listener.on_event(mira_event(e))
        })?)
    }

    /// Watches `topic` (`space`/`note_thread` with an id, `member`
    /// without) on a thread of its own, reporting to `listener`.
    ///
    /// # Errors
    /// `InvalidPost`, `SignedOut`, `Offline`.
    pub fn live_watch(
        &self,
        topic: String,
        id: Option<String>,
        listener: Arc<dyn LiveListener>,
    ) -> Result<()> {
        let watch = self.0.live_watch(&topic, id.as_deref())?;
        std::thread::spawn(move || {
            watch.run(&mut |e| {
                listener.on_event(match e {
                    dutiva_core::live::LiveEvent::Live => LiveEvent::Live,
                    dutiva_core::live::LiveEvent::Changed => LiveEvent::Changed,
                    dutiva_core::live::LiveEvent::Ended => LiveEvent::Ended,
                })
            });
        });
        Ok(())
    }

    /// The member's conversations, most recently active first.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn mira_threads(&self) -> Result<Vec<MiraThreadSummary>> {
        Ok(self.0.mira_threads()?)
    }

    /// A new conversation (the newest is reused while empty); its id.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn mira_new_thread(&self) -> Result<String> {
        Ok(self.0.mira_new_thread()?)
    }

    /// Deletes a conversation and its messages.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn delete_mira_thread(&self, thread_id: String) -> Result<()> {
        Ok(self.0.delete_mira_thread(&thread_id)?)
    }

    /// Takes back the member's message and what followed; its words.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn mira_take_back(&self, thread_id: String, message_id: String) -> Result<String> {
        Ok(self.0.mira_take_back(&thread_id, &message_id)?)
    }

    /// `helpful` or `unhelpful` on one of Mira's replies.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn mira_feedback(&self, message_id: String, signal: String) -> Result<()> {
        Ok(self.0.mira_feedback(&message_id, &signal)?)
    }

    /// The member's answers on these replies.
    ///
    /// # Errors
    /// `InvalidMessage`, `SignedOut`, `Offline`, `Server`.
    pub fn mira_feedback_for(&self, message_ids: Vec<String>) -> Result<Vec<MiraFeedback>> {
        Ok(self
            .0
            .mira_feedback_for(&message_ids)?
            .into_iter()
            .map(|(message_id, signal)| MiraFeedback { message_id, signal })
            .collect())
    }

    /// As `mira_send`, with one to three photos; the words may be empty.
    ///
    /// # Errors
    /// `InvalidPhoto` (`type`, `size`, `count`), otherwise as `mira_send`.
    pub fn mira_send_with_photos(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        listener: Arc<dyn MiraListener>,
    ) -> Result<bool> {
        Ok(self
            .0
            .mira_send_with_photos(&thread_id, &message, &lang, &photos, &mut |e| {
                listener.on_event(mira_event(e))
            })?)
    }

    /// Gives a conversation the member's own title; empty resets it.
    ///
    /// # Errors
    /// `InvalidMessage` for a long title, as `mira_thread`.
    pub fn rename_mira_thread(&self, thread_id: String, title: String) -> Result<()> {
        Ok(self.0.rename_mira_thread(&thread_id, &title)?)
    }

    /// The member's own speech provider, if one is kept.
    ///
    /// # Errors
    /// `InvalidMessage` for another product.
    pub fn own_voice(&self) -> Result<Option<OwnVoice>> {
        Ok(self.0.own_voice()?)
    }

    /// Keeps the member's own provider: `https` anywhere or `http` at a private
    /// address, the models and the voice's name, and their key (`None` keeps
    /// the kept one, empty forgets it). A new address turns both switches off.
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`); `InvalidMessage` for no
    /// model or a name over 200 characters.
    pub fn set_own_voice(
        &self,
        url: String,
        key: Option<String>,
        tts_model: String,
        voice: String,
        stt_model: String,
    ) -> Result<()> {
        Ok(self
            .0
            .set_own_voice(&url, key, &tts_model, &voice, &stt_model)?)
    }

    /// Her voice (`speak`) and her ears (`listen`) on the member's provider.
    ///
    /// # Errors
    /// `Rejected` (`no_own_voice`, `no_model`).
    pub fn set_own_voice_use(&self, speak: bool, listen: bool) -> Result<()> {
        Ok(self.0.set_own_voice_use(speak, listen)?)
    }

    /// Forgets the member's provider, its key and both switches.
    ///
    /// # Errors
    /// `InvalidMessage` for another product.
    pub fn clear_own_voice(&self) -> Result<()> {
        Ok(self.0.clear_own_voice()?)
    }

    /// The voice the service speaks a call in: `own@1` while the member's
    /// provider speaks, else empty.
    ///
    /// # Errors
    /// `InvalidMessage` for another product.
    pub fn voice_server_voice(&self, lang: String) -> Result<String> {
        Ok(self.0.voice_server_voice(&lang)?)
    }

    /// What Mira says in the member's voice: one part per sentence, in order.
    ///
    /// # Errors
    /// `Rejected` (`no_own_voice`, `own_voice_key`, `own_voice_limit`);
    /// `Offline`; `Server`; `InvalidMessage` for nothing to say.
    pub fn own_speech(&self, text: String, lang: String) -> Result<Vec<OwnSpeechPart>> {
        Ok(self
            .0
            .own_speech(&text, &lang)?
            .into_iter()
            .map(|(track, wav)| OwnSpeechPart { track, wav })
            .collect())
    }

    /// Where the member's own records are kept: `synced` or `device`.
    pub fn storage_mode(&self) -> Result<String> {
        Ok(self.0.storage_mode()?)
    }

    /// Sets where the member's own records are kept. `Rejected`
    /// (`unknown_storage`).
    pub fn set_storage_mode(&self, mode: String) -> Result<()> {
        Ok(self.0.set_storage_mode(&mode)?)
    }

    /// Whether the product's server lets this member use its cloud AI
    /// (invite-only for now, ADR-0011): the server decides.
    pub fn cloud_ai_access(&self) -> Result<bool> {
        Ok(self.0.cloud_ai_access()?)
    }

    /// Holds a crisis turn in the vault before its send is tried
    /// (ADR-0005, decision 3), so the words survive a restart. One per
    /// thread; a new one replaces the old.
    ///
    /// # Errors
    /// `InvalidMessage` when the signal is not a crisis, or as
    /// `mira_send`'s message rules; `InvalidPhoto` past three photos.
    pub fn mira_hold_unsent(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        signal: CrisisSignal,
    ) -> Result<()> {
        Ok(self.0.mira_hold_unsent(
            &thread_id,
            &message,
            &lang,
            &photos,
            dutiva_core::CrisisSignal {
                self_harm: signal.self_harm,
                others: signal.others,
            },
        )?)
    }

    /// The unsent crisis turn the device holds: the thread's, or the
    /// newest held one when none is named. Local — reads before any
    /// network call, so the words and the route come back offline.
    ///
    /// # Errors
    /// `InvalidMessage` for a malformed id or a product without Mira.
    pub fn mira_unsent(&self, thread_id: Option<String>) -> Result<Option<MiraUnsent>> {
        Ok(self.0.mira_unsent(thread_id.as_deref())?)
    }

    /// Forgets the held turn: the send landed, or the member removed it.
    ///
    /// # Errors
    /// `InvalidMessage` for a malformed id or a product without Mira.
    pub fn mira_clear_unsent(&self, thread_id: String) -> Result<()> {
        Ok(self.0.mira_clear_unsent(&thread_id)?)
    }

    /// Sends the held turn when it still needs sending — on the
    /// network's return, a foreground or a backoff, and on the member's
    /// "Send now" (`force`). No double send: a newest page already
    /// holding the words clears the hold instead. Streams like
    /// `mira_send`.
    ///
    /// # Errors
    /// As `mira_send`; the hold stays on any of them.
    pub fn mira_retry_unsent(
        &self,
        thread_id: String,
        force: bool,
        listener: Arc<dyn MiraListener>,
    ) -> Result<MiraRetry> {
        Ok(
            match self
                .0
                .mira_retry_unsent(&thread_id, force, &mut |e| listener.on_event(mira_event(e)))?
            {
                dutiva_core::mira::MiraRetry::Sent => MiraRetry::Sent,
                dutiva_core::mira::MiraRetry::Stopped => MiraRetry::Stopped,
                dutiva_core::mira::MiraRetry::AlreadySent => MiraRetry::AlreadySent,
                dutiva_core::mira::MiraRetry::Stale => MiraRetry::Stale,
                dutiva_core::mira::MiraRetry::NotHeld => MiraRetry::NotHeld,
            },
        )
    }

    /// Keeps a memory Mira proposed; returns the memory's id.
    ///
    /// # Errors
    /// `InvalidMessage` when it is not a pending memory proposal.
    pub fn keep_mira_proposal(
        &self,
        message_id: String,
        index: u32,
        device_only: bool,
    ) -> Result<String> {
        Ok(self.0.keep_mira_proposal(&message_id, index, device_only)?)
    }

    /// Declines a proposal.
    ///
    /// # Errors
    /// `InvalidMessage` when it is not pending.
    pub fn decline_mira_proposal(&self, message_id: String, index: u32) -> Result<()> {
        Ok(self.0.decline_mira_proposal(&message_id, index)?)
    }
}

/// Library's product core (ADR-0031). Thread-safe; hold one for the app's
/// lifetime. This is Library's owned facade; the monolithic [`DutivaCore`]
/// remains while the other products and compatibility surface move.
#[derive(uniffi::Object)]
pub struct LibraryCore(dutiva_core::LibraryCore);

#[uniffi::export]
impl LibraryCore {
    /// Opens Dutiva Library with its store key and item key.
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open(db_path: String, key: Vec<u8>, library_key: Vec<u8>) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let library_key: [u8; 32] = library_key
            .try_into()
            .map_err(|_| DutivaError::StoreLocked)?;
        let core = dutiva_core::LibraryCore::open(Path::new(&db_path), &key, &library_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// Begins keeping a file from its name, size and first bytes.
    pub fn shelf_import_begin(
        &self,
        file_name: String,
        size: u64,
        head: Vec<u8>,
    ) -> Result<ShelfImport> {
        Ok(self.0.shelf_import_begin(&file_name, size, &head)?)
    }
    /// Takes slice `index` of an import; returns the chunks new to the
    /// library, for the app to keep.
    pub fn shelf_import_chunk(
        &self,
        id: String,
        index: u32,
        plain: Vec<u8>,
    ) -> Result<Vec<ShelfFile>> {
        Ok(self.0.shelf_import_chunk(&id, index, &plain)?)
    }
    /// Seals what is left once every slice is in: the last new chunks.
    pub fn shelf_import_flush(&self, id: String) -> Result<Vec<ShelfFile>> {
        Ok(self.0.shelf_import_flush(&id)?)
    }
    /// Finishes an import once it is flushed and its chunks are kept.
    pub fn shelf_import_finish(&self, id: String) -> Result<ShelfItem> {
        Ok(self.0.shelf_import_finish(&id)?)
    }
    /// Drops an import under way.
    pub fn shelf_import_cancel(&self, id: String) {
        self.0.shelf_import_cancel(&id);
    }
    /// The pieces an item is made of, in order.
    pub fn shelf_pieces(&self, id: String) -> Result<Vec<ShelfPiece>> {
        Ok(self.0.shelf_pieces(&id)?)
    }
    /// Opens piece `index` of an item from its sealed bytes.
    pub fn shelf_open_piece(&self, id: String, index: u32, sealed: Vec<u8>) -> Result<Vec<u8>> {
        Ok(self.0.shelf_open_piece(&id, index, &sealed)?)
    }
    /// An item's file from its pieces opened end to end: the original
    /// JPEG of a `jpeg_jxl` item, a fresh PNG of a `png_jxl_pixels` one,
    /// checked.
    pub fn shelf_original(&self, id: String, stored: Vec<u8>) -> Result<Vec<u8>> {
        Ok(self.0.shelf_original(&id, &stored)?)
    }
    /// Library's settings the core keeps.
    pub fn shelf_settings(&self) -> Result<ShelfSettings> {
        Ok(self.0.shelf_settings()?)
    }
    /// Records whether the person agrees that a PNG may be kept as its
    /// pixels.
    pub fn shelf_set_png_pixels(&self, agreed: bool) -> Result<ShelfSettings> {
        Ok(self.0.shelf_set_png_pixels(agreed)?)
    }
    /// Every file the library keeps on this device.
    pub fn shelf_files(&self) -> Result<Vec<String>> {
        Ok(self.0.shelf_files()?)
    }
    /// A book's chapters, from its whole file.
    pub fn shelf_book_chapters(&self, bytes: Vec<u8>) -> Result<Vec<ShelfChapter>> {
        Ok(self.0.shelf_book_chapters(&bytes)?)
    }
    /// One item, deleted or not.
    pub fn shelf_item(&self, id: String) -> Result<Option<ShelfItem>> {
        Ok(self.0.shelf_item(&id)?)
    }
    /// The items on the shelf.
    pub fn shelf_items(&self, filter: ShelfFilter) -> Result<Vec<ShelfItem>> {
        Ok(self.0.shelf_items(&filter)?)
    }
    /// An item's thumbnail (a JPEG), if it has one.
    pub fn shelf_thumbnail(&self, id: String) -> Result<Option<Vec<u8>>> {
        Ok(self.0.shelf_thumbnail(&id)?)
    }
    /// Changes an item's title, tags, notes and author.
    pub fn shelf_update(&self, id: String, edit: ShelfEdit) -> Result<ShelfItem> {
        Ok(self.0.shelf_update(&id, edit)?)
    }
    /// Keeps where an item was left off.
    pub fn shelf_set_left_off(&self, id: String, locator: String, fraction: f64) -> Result<()> {
        Ok(self.0.shelf_set_left_off(&id, &locator, fraction)?)
    }
    /// Moves an item to Recently deleted.
    pub fn shelf_delete(&self, id: String) -> Result<()> {
        Ok(self.0.shelf_delete(&id)?)
    }
    /// Brings an item back from Recently deleted.
    pub fn shelf_restore(&self, id: String) -> Result<()> {
        Ok(self.0.shelf_restore(&id)?)
    }
    /// What is in Recently deleted.
    pub fn shelf_deleted(&self) -> Result<Vec<ShelfItem>> {
        Ok(self.0.shelf_deleted()?)
    }
    /// Deletes an item for good; the app removes the files returned.
    pub fn shelf_delete_forever(&self, id: String) -> Result<Vec<String>> {
        Ok(self.0.shelf_delete_forever(&id)?)
    }
    /// Removes what has waited out Recently deleted; the app removes their files.
    pub fn shelf_sweep(&self) -> Result<Vec<String>> {
        Ok(self.0.shelf_sweep()?)
    }
    /// Items matching every word of `query`, best first.
    pub fn shelf_search(&self, query: String) -> Result<Vec<ShelfHit>> {
        Ok(self.0.shelf_search(&query)?)
    }
    /// Every collection, by name.
    pub fn shelf_collections(&self) -> Result<Vec<ShelfCollection>> {
        Ok(self.0.shelf_collections()?)
    }
    /// Makes a collection (no `id`) or renames one.
    pub fn shelf_save_collection(
        &self,
        id: Option<String>,
        name: String,
    ) -> Result<ShelfCollection> {
        Ok(self.0.shelf_save_collection(id.as_deref(), &name)?)
    }
    /// Deletes a collection; its items stay.
    pub fn shelf_delete_collection(&self, id: String) -> Result<()> {
        Ok(self.0.shelf_delete_collection(&id)?)
    }
    /// Puts an item in a collection, or takes it out.
    pub fn shelf_set_in_collection(
        &self,
        item: String,
        collection: String,
        member: bool,
    ) -> Result<()> {
        Ok(self.0.shelf_set_in_collection(&item, &collection, member)?)
    }
    /// A top-level MP4 box's header, from the bytes at its start.
    pub fn shelf_mp4_box(&self, head: Vec<u8>) -> Result<Option<ShelfBox>> {
        Ok(self.0.shelf_mp4_box(&head)?)
    }
    /// Opens an MP4 for streaming from its index (the whole `moov` box).
    pub fn shelf_stream_open(&self, id: String, moov: Vec<u8>) -> Result<ShelfStream> {
        Ok(self.0.shelf_stream_open(&id, &moov)?)
    }
    /// Fragment `index` of an open stream.
    pub fn shelf_stream_fragment(&self, id: String, index: u32) -> Result<ShelfFragment> {
        Ok(self.0.shelf_stream_fragment(&id, index)?)
    }
    /// Closes a stream.
    pub fn shelf_stream_close(&self, id: String) {
        self.0.shelf_stream_close(&id);
    }
    /// The chunks to recompact now, given the device's state: charging,
    /// an unmetered network, and how long it has been idle.
    pub fn shelf_recompact_due(
        &self,
        charging: bool,
        unmetered: bool,
        idle_secs: u32,
    ) -> Result<Vec<String>> {
        Ok(self.0.shelf_recompact_due(charging, unmetered, idle_secs)?)
    }
    /// A chunk's checked replacement to write over its file, or none when
    /// recompacting it isn't worth it.
    pub fn shelf_recompact_chunk(
        &self,
        name: String,
        sealed: Vec<u8>,
    ) -> Result<Option<ShelfFile>> {
        Ok(self.0.shelf_recompact_chunk(&name, &sealed)?)
    }
    /// Records that a recompacted chunk was written over its file.
    pub fn shelf_recompact_kept(&self, name: String) -> Result<()> {
        Ok(self.0.shelf_recompact_kept(&name)?)
    }
    /// What the library holds on this device.
    pub fn shelf_usage(&self) -> Result<ShelfUsage> {
        Ok(self.0.shelf_usage()?)
    }
    /// Where an item is kept: `device` (this device only) or `own` (its
    /// sealed pieces and record sync to the person's own server).
    /// `rejected` (`bad_place`, `not_set`); `invalid_shelf` (`not_found`).
    pub fn shelf_set_place(&self, id: String, place: String) -> Result<ShelfItem> {
        Ok(self.0.shelf_set_place(&id, &place)?)
    }
    /// The person's own storage, if set up.
    pub fn shelf_own(&self) -> Result<Option<OwnSite>> {
        Ok(self.0.shelf_own()?)
    }
    /// Sets up (or replaces) the person's own storage: the endpoint —
    /// `https`, or `http` at a private address only — the bucket, a key
    /// prefix, the signing region (`""` for `us-east-1`), the access key
    /// pair and whether new items go there by default. `rejected`
    /// (`bad_address`, `not_private`, `empty_key`).
    #[allow(clippy::too_many_arguments)] // a site's fields, set as one
    pub fn shelf_own_set(
        &self,
        url: String,
        bucket: String,
        prefix: String,
        region: String,
        key_id: String,
        secret: String,
        by_default: bool,
    ) -> Result<OwnSite> {
        Ok(self.0.shelf_own_set(
            &url, &bucket, &prefix, &region, &key_id, &secret, by_default,
        )?)
    }
    /// "Test the connection": lists the bucket's first key. `rejected`
    /// (`not_set`, `wrong_key`, `no_bucket`), `offline` when it can't be
    /// reached.
    pub fn shelf_own_test(&self) -> Result<()> {
        Ok(self.0.shelf_own_test()?)
    }
    /// Forgets the person's own storage (the secret included). Items
    /// stay where they are; nothing is removed from the server.
    pub fn shelf_own_clear(&self) -> Result<()> {
        Ok(self.0.shelf_own_clear()?)
    }
    /// The chunk files whose sealed bytes the app should hand to
    /// `shelf_own_put`: every chunk an `own` item's manifest names that
    /// the server isn't known to hold yet.
    pub fn shelf_own_uploads(&self) -> Result<Vec<String>> {
        Ok(self.0.shelf_own_uploads()?)
    }
    /// Sends one chunk file to the person's server (the bytes the app
    /// read from its own copy). `rejected` (`not_set`, `bad_name`).
    pub fn shelf_own_put(&self, name: String, bytes: Vec<u8>) -> Result<()> {
        Ok(self.0.shelf_own_put(&name, &bytes)?)
    }
    /// Reads one piece of an `own` item: the sealed bytes fetched from
    /// the person's server, opened to the plaintext.
    /// `invalid_shelf` (`not_found`, `not_own`).
    pub fn shelf_fetch(&self, id: String, index: u32) -> Result<Vec<u8>> {
        Ok(self.0.shelf_fetch(&id, index)?)
    }
    /// Pushes what changed here, pulls what changed on the person's
    /// server, and applies forgets. `rejected` (`not_set`), `offline`
    /// when it can't be reached.
    pub fn shelf_own_sync(&self) -> Result<OwnSync> {
        Ok(self.0.shelf_own_sync()?)
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    /// `rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// How many actions of one kind may run on their own in a day.
    /// `rejected` (`out_of_range`).
    pub fn agent_set_daily_max(&self, max: u32) -> Result<AgentSettings> {
        Ok(self.0.agent_set_daily_max(max)?)
    }
    /// How far a kind of action may go now: `off`, `suggest`, `prepare`
    /// or `act`. `rejected` (`unknown_kind`).
    pub fn agent_effective(&self, kind: String) -> Result<String> {
        Ok(self.0.agent_effective(&kind)?.as_str().to_owned())
    }
    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun> {
        Ok(self.0.agent_ask()?)
    }
    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_proposals()?)
    }
    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Applies a pending proposal, as the person. `rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Takes back what a proposal did. `rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// The weekly look's day, 1 (Monday) to 7, or none. `rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings> {
        Ok(self.0.agent_set_weekly(day)?)
    }
}

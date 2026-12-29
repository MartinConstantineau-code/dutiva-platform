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
/// data-only: the monolith no longer exposes product behavior.
#[doc(hidden)]
pub struct PersonalTypeCodecSeam {
    #[cfg(feature = "assistant-shared")]
    pub agent_cap: Option<AgentCap>,
    #[cfg(feature = "assistant-shared")]
    pub agent_proposal: Option<AgentProposal>,
    #[cfg(feature = "assistant-shared")]
    pub agent_run: Option<AgentRun>,
    #[cfg(feature = "assistant-shared")]
    pub agent_settings: Option<AgentSettings>,
    #[cfg(feature = "assistant-shared")]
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
    pub sync_result: Option<SyncResult>,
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
    /// An Économie change its rules refuse; `code` names the exact validation,
    /// idempotency, calendar, recurrence, backup or ledger rule. Appended last
    /// so existing wire ordinals remain stable.
    #[cfg(feature = "economie")]
    InvalidEconomie,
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
            #[cfg(feature = "economie")]
            CoreError::InvalidEconomie(code) => Self {
                kind: FailureKind::InvalidEconomie,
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
    /// `synced`, `pending`, `rejected` or `held` (explicit reconciliation).
    pub sync_state: String,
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
        sync_state: m.sync_state,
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

#[cfg(feature = "assistant-shared")]
pub use dutiva_core::agent::{AgentCap, AgentProposal, AgentRun, AgentSettings, AgentStep};

// flutter_rust_bridge's mirrors compile-check these shared assistant
// records and let every product surface pass the facade's own types.

/// The person's choices, as the settings screen shows them.
#[cfg(feature = "assistant-shared")]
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
#[cfg(feature = "assistant-shared")]
#[frb(mirror(AgentCap))]
pub struct _AgentCap {
    /// One of `KINDS`.
    pub kind: String,
    /// The most it may do.
    pub level: String,
}

/// One proposal, pending or decided.
#[cfg(feature = "assistant-shared")]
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
#[cfg(feature = "assistant-shared")]
#[frb(mirror(AgentStep))]
pub struct _AgentStep {
    /// What the step does, a code the app words.
    pub action: String,
    /// The names the app words it with.
    pub args: Vec<String>,
}

/// What one run did.
#[cfg(feature = "assistant-shared")]
#[frb(mirror(AgentRun))]
pub struct _AgentRun {
    /// Proposals made and left for the person.
    pub proposed: u32,
    /// Proposals made and applied by the rule.
    pub done: u32,
    /// Pending proposals that expired.
    pub expired: u32,
}

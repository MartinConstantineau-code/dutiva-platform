//! The Dart face of `dutiva-core`. Every function here runs off the UI
//! thread (flutter_rust_bridge's default), so a network sync never blocks
//! a frame. Types are plain data; errors are a closed enum the app turns
//! into en/fr copy.
//!
//! Product methods are paired: the real method behind its product feature,
//! and a same-signature typed stub behind the complement. A new product
//! method needs both halves in the same commit; shared store/sync, Library
//! and agent methods stay unpaired in Library's first vertical slice.

// In a product build many conversion helpers are intentionally unreferenced:
// the generated surface still declares every product, but the other products'
// methods are typed stubs (ADR-0031). The monolithic `all-products` build keeps
// the warning because there an unused helper is real dead code.
#![cfg_attr(not(feature = "all-products"), allow(dead_code))]

use std::path::Path;

use flutter_rust_bridge::frb;

#[cfg(feature = "invest")]
use dutiva_core::CashKind;
use dutiva_core::CoreError;

use crate::frb_generated::StreamSink;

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
fn unsupported_product<T>() -> Result<T, Failure> {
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

/// Dutiva HR: an estimate of statutory termination pay in lieu of notice
/// (ADR-0019). Severance is separate; common-law notice may be higher.
#[derive(Debug, Clone)]
pub struct HrTerminationPay {
    pub weeks: u32,
    pub weekly_wage: String,
    pub pay: String,
}

/// Dutiva HR: an estimate of one week's statutory overtime pay.
#[derive(Debug, Clone)]
pub struct HrOvertimePay {
    pub hours: String,
    pub threshold: String,
    pub rate: String,
    pub pay: String,
}

#[cfg(feature = "hr")]
fn hr_termination(p: dutiva_core::hr::TerminationPay) -> HrTerminationPay {
    HrTerminationPay {
        weeks: p.weeks,
        weekly_wage: p.weekly_wage,
        pay: p.pay,
    }
}

#[cfg(feature = "hr")]
fn hr_overtime(p: dutiva_core::hr::OvertimePay) -> HrOvertimePay {
    HrOvertimePay {
        hours: p.hours,
        threshold: p.threshold,
        rate: p.rate,
        pay: p.pay,
    }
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

/// Something Mira proposed in a reply.
#[derive(Debug, Clone)]
pub struct MiraProposal {
    /// Its place in the reply, for keeping or declining it.
    pub index: u32,
    /// `memory`, `guide_line`, `exercise`, `screening` or `path`.
    pub kind: String,
    pub content: Option<String>,
    /// For a guide line: `s1`..`s9`, never `s6`.
    pub guide_section: Option<String>,
    /// For a guide line: `sign`, `move`, `reason` or `note`.
    pub guide_kind: Option<String>,
    /// For an exercise: its slug.
    pub exercise_slug: Option<String>,
    /// For a path: its slug.
    pub path_slug: Option<String>,
    /// `pending`, `accepted` or `declined`.
    pub status: String,
    /// For a kept memory: `account` or `device`.
    pub scope: Option<String>,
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

/// One message in the conversation.
#[derive(Debug, Clone)]
pub struct MiraMessage {
    pub id: String,
    /// `member` or `mira`.
    pub role: String,
    pub content: String,
    pub created_at: String,
    pub proposals: Vec<MiraProposal>,
    /// Photos the member's message carried (never the photos).
    pub image_count: u32,
    /// The knowledge a knowledge-backed reply named — only a `mira`
    /// message's.
    pub sources: Vec<MiraSource>,
}

/// One knowledge entry a reply cited: a member read (the library), a
/// topic (the Knowledge Centre) or a corpus source (its original).
#[derive(Debug, Clone)]
pub struct MiraSource {
    /// The read's, chunk's or topic page's slug.
    pub slug: String,
    /// Its title, shown to the member.
    pub title: String,
    /// `member`, `corpus` or `topic`.
    pub kind: String,
    /// Who published it (corpus sources).
    pub source_label: Option<String>,
    /// Where the original lives (corpus sources).
    pub source_url: Option<String>,
}

/// A page of the conversation, oldest first.
#[derive(Debug, Clone)]
pub struct MiraPage {
    pub messages: Vec<MiraMessage>,
    /// Earlier messages exist: ask with `before` = the first one's time.
    pub has_more: bool,
}

/// A crisis turn the device still holds unsent (ADR-0005, decision 3),
/// in the encrypted vault: it survives a restart and goes when the
/// network returns, until it is stale.
#[derive(Debug, Clone)]
pub struct MiraUnsent {
    /// The thread the turn belongs to.
    pub thread_id: String,
    /// The member's words, trimmed (may be empty when photos carry it).
    pub text: String,
    /// `en` or `fr`.
    pub lang: String,
    /// The photos as picked, at most three.
    pub photos: Vec<Vec<u8>>,
    /// The crisis flags the device's rule found in the words.
    pub self_harm: bool,
    /// Harm-to-others flag.
    pub others: bool,
    /// When it was held (RFC 3339).
    pub held_at: String,
    /// Past the core's age limit: it no longer sends by itself.
    pub stale: bool,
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
fn proposal(p: dutiva_core::MiraProposal) -> MiraProposal {
    MiraProposal {
        index: p.index,
        kind: p.kind,
        content: p.content,
        guide_section: p.guide_section,
        guide_kind: p.guide_kind,
        exercise_slug: p.exercise_slug,
        path_slug: p.path_slug,
        status: p.status,
        scope: p.scope,
    }
}

#[cfg(feature = "wellness")]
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
            out.proposals = proposals.into_iter().map(proposal).collect();
        }
    }
    out
}

#[cfg(feature = "wellness")]
fn mira_page(p: dutiva_core::MiraPage) -> MiraPage {
    MiraPage {
        messages: p
            .messages
            .into_iter()
            .map(|m| MiraMessage {
                id: m.id,
                role: m.role,
                content: m.content,
                created_at: m.created_at,
                image_count: m.image_count,
                proposals: m.proposals.into_iter().map(proposal).collect(),
                sources: m
                    .sources
                    .into_iter()
                    .map(|s| MiraSource {
                        slug: s.slug,
                        title: s.title,
                        kind: s.kind,
                        source_label: s.source_label,
                        source_url: s.source_url,
                    })
                    .collect(),
            })
            .collect(),
        has_more: p.has_more,
    }
}

/// One field-guide line.
#[derive(Debug, Clone)]
pub struct GuideLine {
    pub id: String,
    /// `s1`..`s9`.
    pub section: String,
    /// `sign`, `move`, `reason`, `note` or `letter`.
    pub kind: String,
    pub body: String,
    /// For a day-modes line (s4): `full`, `steady` or `low`.
    pub mode: Option<String>,
    /// `member`, or `mira_proposed` for a line taken from Mira.
    pub source: String,
    /// Not affirmed for 120 days: ask "Still true?".
    pub still_true_due: bool,
    pub pending_sync: bool,
    /// What it points at (`practice`, `exercise`, `path`, `read`, `habit`,
    /// `record`), with `link_ref`.
    pub link_type: Option<String>,
    pub link_ref: Option<String>,
    /// For a move in s5: the sign it answers.
    pub pair_id: Option<String>,
    /// In the provider notes (s9, s5, s8 lines).
    pub provider_include: bool,
}

/// The field guide: every live line in order, and the sections Mira may
/// read (never `s6`).
#[derive(Debug, Clone)]
pub struct Guide {
    pub lines: Vec<GuideLine>,
    pub shared: Vec<String>,
}

#[cfg(feature = "wellness")]
fn guide_view(g: dutiva_core::GuideView) -> Guide {
    Guide {
        lines: g
            .lines
            .into_iter()
            .map(|l| GuideLine {
                id: l.id,
                section: l.section,
                kind: l.kind,
                body: l.body,
                mode: l.mode,
                source: l.source,
                still_true_due: l.still_true_due,
                pending_sync: l.pending_sync,
                link_type: l.link_type,
                link_ref: l.link_ref,
                pair_id: l.pair_id,
                provider_include: l.provider_include,
            })
            .collect(),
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

/// One step's answer, for the reflection a finished run keeps.
#[derive(Debug, Clone)]
pub struct ExerciseAnswer {
    pub step: String,
    pub note: String,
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

/// The member on a path (`active` or `finished`).
#[derive(Debug, Clone)]
pub struct PathEnrollment {
    pub id: String,
    pub path_id: String,
    pub status: String,
    pub done_positions: Vec<u32>,
    pub started_at: String,
    pub finished_at: Option<String>,
}

/// The paths and the member's place on them.
#[derive(Debug, Clone)]
pub struct Paths {
    pub paths: Vec<GrowthPath>,
    pub enrollments: Vec<PathEnrollment>,
}

#[cfg(feature = "wellness")]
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
        enrollments: v
            .enrollments
            .into_iter()
            .map(|e| PathEnrollment {
                id: e.id,
                path_id: e.path_id,
                status: e.status,
                done_positions: e.done_positions,
                started_at: e.started_at,
                finished_at: e.finished_at,
            })
            .collect(),
    }
}

/// The member's handle, standing and rooms.
#[derive(Debug, Clone)]
pub struct CommunityMe {
    pub handle: Option<String>,
    pub handle_status: Option<String>,
    pub tier: String,
    pub muted_until: Option<String>,
    pub suspended: bool,
    pub joined: Vec<String>,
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

#[cfg(feature = "wellness")]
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

#[cfg(feature = "wellness")]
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

/// One topic in the server's fixed, moderated list (ADR-0009).
#[derive(Debug, Clone)]
pub struct CommunityTopic {
    pub key: String,
    pub name_en: String,
    pub name_fr: String,
    pub position: i64,
}

/// One topic the member is working on — in the vault on this device,
/// never sent.
#[derive(Debug, Clone)]
pub struct TopicView {
    pub key: String,
    /// `member` or `mira` (a suggestion they confirmed).
    pub source: String,
    pub created_at: String,
}

/// A post as For you shows it, with why it's here.
#[derive(Debug, Clone)]
pub struct RankedPost {
    pub post: CommunityPost,
    /// The first overlapping topic — "Because you follow sleep".
    pub reason: Option<String>,
}

#[cfg(feature = "wellness")]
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

#[cfg(feature = "wellness")]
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

/// A milestone the member marked in Story.
#[derive(Debug, Clone)]
pub struct MilestoneView {
    pub id: String,
    pub text: String,
    pub day: String,
    pub created_at: String,
    pub shared_post_id: Option<String>,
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

/// A request to write (incoming pending, or the member's own refused or
/// expired one).
#[derive(Debug, Clone)]
pub struct NoteRequest {
    pub id: String,
    pub sender_handle: String,
    pub body: String,
    pub status: String,
    pub created_at: String,
    pub media_path: Option<String>,
}

/// A conversation in the inbox.
#[derive(Debug, Clone)]
pub struct NoteThread {
    pub id: String,
    pub other_handle: String,
    pub last_at: Option<String>,
    pub last_from_them: bool,
}

/// Someone the member blocked; `key` is what unblocking takes.
#[derive(Debug, Clone)]
pub struct BlockedMember {
    pub key: String,
    pub handle: Option<String>,
}

/// The notes inbox.
#[derive(Debug, Clone)]
pub struct NotesInbox {
    pub incoming: Vec<NoteRequest>,
    pub sent: Vec<NoteRequest>,
    pub threads: Vec<NoteThread>,
    pub blocked: Vec<BlockedMember>,
}

/// One note in a thread.
#[derive(Debug, Clone)]
pub struct NoteMessage {
    pub id: String,
    pub handle_text: String,
    pub body: String,
    pub status: String,
    pub status_reason: Option<String>,
    pub mine: bool,
    pub created_at: String,
    pub media_path: Option<String>,
}

/// A thread opened.
#[derive(Debug, Clone)]
pub struct NoteThreadView {
    pub other_handle: String,
    pub blocked: bool,
    pub messages: Vec<NoteMessage>,
    pub has_more: bool,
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

#[cfg(feature = "wellness")]
fn note_request(r: dutiva_core::notes::NoteRequest) -> NoteRequest {
    NoteRequest {
        id: r.id,
        sender_handle: r.sender_handle,
        body: r.body,
        status: r.status,
        created_at: r.created_at,
        media_path: r.media_path,
    }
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

/// What a live watch reports.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LiveEvent {
    Live,
    Changed,
    Ended,
}

#[cfg(feature = "wellness")]
fn live_event(e: dutiva_core::live::LiveEvent) -> LiveEvent {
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

/// The member's own speech provider (ADR-0014): where it is, whether a
/// key is kept (never the key), the models, and the two switches.
#[derive(Debug, Clone)]
pub struct OwnVoice {
    pub url: String,
    /// The provider's host, for the screen's plain words.
    pub host: String,
    pub has_key: bool,
    pub tts_model: String,
    /// The voice's name at that provider.
    pub voice: String,
    pub stt_model: String,
    /// Her voice is the member's provider.
    pub speak: bool,
    /// Her ears are the member's provider.
    pub listen: bool,
}

#[cfg(feature = "wellness")]
impl From<dutiva_core::OwnVoice> for OwnVoice {
    fn from(o: dutiva_core::OwnVoice) -> Self {
        Self {
            url: o.url,
            host: o.host,
            has_key: o.has_key,
            tts_model: o.tts_model,
            voice: o.voice,
            stt_model: o.stt_model,
            speak: o.speak,
            listen: o.listen,
        }
    }
}

/// One sentence in the member's own voice: its lip track (JSON, version 1)
/// and its WAV.
#[derive(Debug, Clone)]
pub struct OwnSpeechPart {
    pub track: String,
    pub wav: Vec<u8>,
}

/// One of the member's conversations with Mira, for the list.
#[derive(Debug, Clone)]
pub struct MiraThreadSummary {
    pub id: String,
    /// Its own title, when it has one.
    pub title: Option<String>,
    /// Its newest message as one plain line.
    pub preview: Option<String>,
    /// `member` or `mira`.
    pub preview_role: Option<String>,
    pub has_photo: bool,
    pub last_at: String,
}

/// The member's answer on one of Mira's replies.
#[derive(Debug, Clone)]
pub struct MiraFeedback {
    pub message_id: String,
    /// `helpful` or `unhelpful`.
    pub signal: String,
}

/// One day of the glance's week.
#[derive(Debug, Clone)]
pub struct GlanceDay {
    pub day: String,
    pub mood: Option<u8>,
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

/// One past day, for "Your days".
#[derive(Debug, Clone)]
pub struct DayCard {
    pub day: String,
    pub mood: Option<u8>,
    pub energy: Option<u8>,
    pub note: Option<String>,
    pub day_mode: Option<String>,
    pub kept: Vec<String>,
    /// The journal entries written that day, newest first.
    pub entries: Vec<JournalEntry>,
}

/// One journal entry.
#[derive(Debug, Clone)]
pub struct JournalEntry {
    pub id: String,
    pub body: String,
    pub shared_with_mira: bool,
    pub created_at: String,
    pub pending_sync: bool,
}

#[cfg(feature = "wellness")]
fn journal_entry(e: dutiva_core::days::JournalEntry) -> JournalEntry {
    JournalEntry {
        id: e.id,
        body: e.body,
        shared_with_mira: e.shared_with_mira,
        created_at: e.created_at,
        pending_sync: e.pending_sync,
    }
}

/// This week's Sunday letter.
#[derive(Debug, Clone)]
pub struct Letter {
    /// `2026-W45`.
    pub week_key: String,
    pub body: String,
    pub lang: String,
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
fn journey_privacy(p: dutiva_core::account::JourneyPrivacy) -> JourneyPrivacy {
    JourneyPrivacy {
        mood_chart: p.mood_chart,
        milestones: p.milestones,
        journal: p.journal,
        patterns: p.patterns,
    }
}

/// One item on Your record.
#[derive(Debug, Clone)]
pub struct RecordItem {
    pub id: String,
    /// `condition`, `medication`, `provider`, `treatment` or `event`.
    pub kind: String,
    pub title: String,
    pub note: Option<String>,
    pub occurred_on: Option<String>,
    pub mira_shared: bool,
    pub created_at: String,
    pub pending_sync: bool,
}

/// One item of Your record, as the provider notes list it.
#[derive(Debug, Clone)]
pub struct RecordLine {
    pub kind: String,
    pub title: String,
    pub occurred_on: Option<String>,
    pub note: Option<String>,
}

/// One earlier version of the field guide.
#[derive(Debug, Clone)]
pub struct GuideVersion {
    pub id: String,
    pub created_at: String,
    /// `restore` for one made by bringing another back.
    pub reason: Option<String>,
    pub line_count: u32,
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
#[derive(Debug, Clone)]
pub struct ReminderPrefs {
    pub checkin: bool,
    pub habits: bool,
    pub time_local: String,
    pub days: u8,
    pub quiet_until: Option<String>,
}

/// One habit on a day (Wellness).
#[derive(Debug, Clone)]
pub struct Habit {
    pub id: String,
    pub name: String,
    /// Its low-battery version, if any.
    pub small_version: Option<String>,
    /// Ticked on the day asked for.
    pub done: bool,
    pub pending_sync: bool,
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
fn invest_calls(v: dutiva_core::InvestCallsView) -> InvestCalls {
    InvestCalls {
        current: v.current.into_iter().map(invest_call).collect(),
        scores: v.scores.into_iter().map(invest_score).collect(),
        idea_themes: v.idea_themes,
        idea_themes_customized: v.idea_themes_customized,
        read_at: v.read_at,
    }
}

/// One day on the trend: the server's value of the whole book.
#[derive(Debug, Clone)]
pub struct TrendPoint {
    pub day: String,
    pub value: String,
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
fn value_trend(t: dutiva_core::ValueTrend) -> ValueTrend {
    ValueTrend {
        currency: t.currency,
        latest: t.latest,
        latest_day: t.latest_day,
        since_last: t.since_last.map(value_change),
        points: t
            .points
            .into_iter()
            .map(|p| TrendPoint {
                day: p.day,
                value: p.value,
            })
            .collect(),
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
#[derive(Debug, Clone)]
pub struct CharterFinding {
    pub id: String,
    pub severity: String,
    pub article: String,
    pub subject: Option<String>,
    pub count: Option<u32>,
}

/// What one answer became: a number, a rule or a reason (Invest).
#[derive(Debug, Clone)]
pub struct CompiledLine {
    pub kind: String,
    pub key: String,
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
fn draft_compiled_line(v: dutiva_core::CompiledLine) -> CompiledLine {
    CompiledLine {
        kind: v.kind,
        key: v.key,
        args: v.args,
    }
}

#[cfg(feature = "invest")]
fn draft_charter_article(v: dutiva_core::CharterArticleView) -> CharterArticle {
    CharterArticle {
        id: v.id,
        errors: v.errors,
        warns: v.warns,
        compiled: v.compiled.into_iter().map(draft_compiled_line).collect(),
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
fn drop_line(l: dutiva_core::DropLineView) -> DropLine {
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

/// The person's own model (ADR-0018): never the key itself.
#[derive(Debug, Clone)]
pub struct OwnModel {
    pub url: String,
    pub model: String,
    pub has_key: bool,
    /// A cloud provider: what the person types goes to it.
    pub cloud: bool,
}

#[cfg(any(feature = "invest", feature = "wellness"))]
impl From<dutiva_core::OwnModel> for OwnModel {
    fn from(m: dutiva_core::OwnModel) -> Self {
        Self {
            url: m.url,
            model: m.model,
            has_key: m.has_key,
            cloud: m.cloud,
        }
    }
}

/// One line of a turn for a model on this device.
#[derive(Debug, Clone)]
pub struct ChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    pub content: String,
}

/// Something a local model proposed with a reply (ADR-0018).
#[derive(Debug, Clone)]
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

#[cfg(any(feature = "invest", feature = "wellness"))]
impl From<dutiva_core::LocalProposal> for LocalProposal {
    fn from(p: dutiva_core::LocalProposal) -> Self {
        Self {
            message_id: p.message_id,
            index: p.index,
            kind: p.kind,
            value: p.value,
            state: p.state,
        }
    }
}

/// A turn built for a model on this device (ADR-0018).
#[derive(Debug, Clone)]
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

#[cfg(any(feature = "invest", feature = "wellness"))]
impl From<dutiva_core::AssistantTurn> for AssistantTurn {
    fn from(t: dutiva_core::AssistantTurn) -> Self {
        Self {
            kind: t.kind,
            others: t.others,
            thread_id: t.thread_id,
            message_id: t.message_id,
            reply_id: t.reply_id,
            lines: t
                .lines
                .into_iter()
                .map(|l| ChatLine {
                    role: l.role,
                    content: l.content,
                })
                .collect(),
            safety_reply: t.safety_reply,
        }
    }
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
fn assistant_event(e: dutiva_core::AssistantEvent) -> AssistantEvent {
    let (kind, text, turn, reply) = match e {
        dutiva_core::AssistantEvent::Turn(t) => ("turn", String::new(), Some(t.into()), None),
        dutiva_core::AssistantEvent::Piece(p) => ("piece", p, None, None),
        dutiva_core::AssistantEvent::Done(r) => ("done", String::new(), None, Some(r.into())),
    };
    AssistantEvent {
        kind: kind.to_owned(),
        text,
        turn,
        reply,
    }
}

/// A local model's reply, as filed.
#[derive(Debug, Clone)]
pub struct AssistantReply {
    pub thread_id: String,
    pub message_id: String,
    pub text: String,
    pub proposals: Vec<LocalProposal>,
}

#[cfg(any(feature = "invest", feature = "wellness"))]
impl From<dutiva_core::AssistantReply> for AssistantReply {
    fn from(r: dutiva_core::AssistantReply) -> Self {
        Self {
            thread_id: r.thread_id,
            message_id: r.message_id,
            text: r.text,
            proposals: r.proposals.into_iter().map(LocalProposal::from).collect(),
        }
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

/// How sending a message went (Invest): `reply` or `crisis`.
#[derive(Debug, Clone)]
pub struct TallySent {
    pub kind: String,
    pub thread_id: Option<String>,
    /// A crisis about someone else being hurt: 911 first.
    pub others: bool,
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

/// One holding under a "what if" (Invest).
#[derive(Debug, Clone)]
pub struct StressLeg {
    pub symbol: String,
    pub name: String,
    pub before: Option<String>,
    pub after: Option<String>,
    pub change: Option<String>,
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

/// A trade the holder drafts (Invest).
#[derive(Debug, Clone)]
pub struct NewTrade {
    pub account_id: String,
    pub symbol: String,
    pub asset_class: String,
    pub side: String,
    pub quantity: String,
    pub mode: String,
    pub order_type: String,
    pub limit_price: Option<String>,
    pub requested_price: Option<String>,
    pub note: Option<String>,
}

/// A trade already made elsewhere (Invest).
#[derive(Debug, Clone)]
pub struct NewPastTrade {
    pub account_id: String,
    pub symbol: String,
    pub asset_class: String,
    pub side: String,
    pub quantity: String,
    pub price: String,
    /// `YYYY-MM-DD`; today when none.
    pub filled_on: Option<String>,
}

/// What "I made this trade" sends (Invest).
#[derive(Debug, Clone)]
pub struct RecordTrade {
    pub price: Option<String>,
    pub reason: Option<String>,
    pub expected: Option<String>,
    pub glass_reason: Option<String>,
    pub glass: Vec<String>,
}

/// One part of the Charter's answer (Invest).
#[derive(Debug, Clone)]
pub struct TradeBreak {
    pub key: String,
    pub symbol: Option<String>,
    pub after_pct: Option<String>,
    pub limit_pct: Option<String>,
    pub drawdown_pct: Option<String>,
    pub used: Option<u32>,
    pub limit: Option<u32>,
    pub days: Option<u32>,
    pub rose_pct: Option<String>,
    pub hours: Option<u32>,
    pub from: Option<String>,
    pub to: Option<String>,
}

/// How "I made this trade" went (Invest): `done`, `cooling`,
/// `needs_reason`, `reason_short`, `waiting` or `guardrail`.
#[derive(Debug, Clone)]
pub struct TradeOutcome {
    pub kind: String,
    pub cooling_until: Option<String>,
    pub min_words: u32,
    pub words: Vec<String>,
    pub breaks: Vec<TradeBreak>,
    pub glass: Vec<TradeBreak>,
    pub needs: Vec<String>,
}

/// A recurring contribution to add (no `id`) or change (Invest).
#[derive(Debug, Clone)]
pub struct RecurringInput {
    pub id: Option<String>,
    pub account_id: String,
    pub amount: String,
    pub cadence: String,
    pub next_run_on: Option<String>,
    pub enabled: bool,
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

#[cfg(feature = "invest")]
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

#[cfg(feature = "invest")]
fn break_of(b: dutiva_core::trades::TradeBreak) -> TradeBreak {
    TradeBreak {
        key: b.key,
        symbol: b.symbol,
        after_pct: b.after_pct,
        limit_pct: b.limit_pct,
        drawdown_pct: b.drawdown_pct,
        used: b.used,
        limit: b.limit,
        days: b.days,
        rose_pct: b.rose_pct,
        hours: b.hours,
        from: b.from,
        to: b.to,
    }
}

#[cfg(feature = "invest")]
fn outcome_of(o: dutiva_core::TradeOutcome) -> TradeOutcome {
    TradeOutcome {
        kind: o.kind,
        cooling_until: o.cooling_until,
        min_words: o.min_words,
        words: o.words,
        breaks: o.breaks.into_iter().map(break_of).collect(),
        glass: o.glass.into_iter().map(break_of).collect(),
        needs: o.needs,
    }
}

#[cfg(feature = "invest")]
fn stress_of(s: dutiva_core::StressView) -> Stress {
    Stress {
        base_currency: s.base_currency,
        before: s.before,
        after: s.after,
        change: s.change,
        change_pct: s.change_pct,
        legs: s
            .legs
            .into_iter()
            .map(|l| StressLeg {
                symbol: l.symbol,
                name: l.name,
                before: l.before,
                after: l.after,
                change: l.change,
            })
            .collect(),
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

/// Why a check-up shows what it shows, as parts the app puts in words.
#[derive(Debug, Clone)]
pub struct CheckupReason {
    /// `none`, `waiting`, `ok_waiting`, `reached` or `healing`.
    pub kind: String,
    pub waiting: u32,
    pub bucket: Option<String>,
    pub answer: Option<String>,
    pub question: Option<String>,
    pub heal_left: u32,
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

/// One thing that must go right, to write (no `id`) or keep.
#[derive(Debug, Clone)]
pub struct DriverInput {
    pub id: Option<String>,
    pub text: String,
    pub category: String,
    pub checkpoint_date: Option<String>,
}

/// A business check with how it is measured, to write (no `id`) or
/// change.
#[derive(Debug, Clone)]
pub struct CheckInput {
    pub id: Option<String>,
    pub bucket: String,
    pub question: String,
    pub label: Option<String>,
    pub driver_id: Option<String>,
    pub metric: Option<String>,
    pub operator: Option<String>,
    pub threshold: Option<String>,
    pub unit: Option<String>,
    pub persistence: Option<String>,
    pub source: Option<String>,
}

/// A goal to write (no `id`) or change (Invest).
#[derive(Debug, Clone)]
pub struct GoalInput {
    pub id: Option<String>,
    pub title: String,
    pub metric: String,
    pub op: String,
    pub target: String,
    pub deadline: Option<String>,
}

/// A topic to write (no `id`) or change (Invest).
#[derive(Debug, Clone)]
pub struct TopicInput {
    pub id: Option<String>,
    pub theme: String,
    pub direction: String,
    pub symbols: Vec<String>,
    pub note: Option<String>,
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
        reason: CheckupReason {
            kind: c.reason.kind,
            waiting: c.reason.waiting,
            bucket: c.reason.bucket,
            answer: c.reason.answer,
            question: c.reason.question,
            heal_left: c.reason.heal_left,
        },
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

#[cfg(feature = "invest")]
fn driver_inputs(d: Vec<DriverInput>) -> Vec<dutiva_core::DriverInput> {
    d.into_iter()
        .map(|d| dutiva_core::DriverInput {
            id: d.id,
            text: d.text,
            category: d.category,
            checkpoint_date: d.checkpoint_date,
        })
        .collect()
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

/// One condition of an alert rule (Invest): a measure below, above or
/// between its thresholds.
#[derive(Debug, Clone)]
pub struct RuleCondition {
    pub id: String,
    pub metric: String,
    /// `lt`, `gt` or `between`.
    pub op: String,
    pub value: String,
    pub value2: Option<String>,
    pub title: String,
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

/// One condition to write (no `id`) or change (Invest).
#[derive(Debug, Clone)]
pub struct RuleConditionInput {
    pub id: Option<String>,
    pub metric: String,
    pub op: String,
    pub value: String,
    pub value2: Option<String>,
    pub title: String,
}

/// An alert rule to write (no `id`) or change (Invest).
#[derive(Debug, Clone)]
pub struct RuleInput {
    pub id: Option<String>,
    pub name: String,
    pub cadence: String,
    pub enabled: bool,
    pub watchlist: bool,
    pub symbols: Vec<String>,
    pub conditions: Vec<RuleConditionInput>,
}

/// A holding and its check-up's state, for Today (Invest).
#[derive(Debug, Clone)]
pub struct HeldState {
    pub symbol: String,
    pub asset_class: String,
    pub state: String,
    pub checkup_id: Option<String>,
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
                conditions: r
                    .conditions
                    .into_iter()
                    .map(|c| RuleCondition {
                        id: c.id,
                        metric: c.metric,
                        op: c.op,
                        value: c.value,
                        value2: c.value2,
                        title: c.title,
                    })
                    .collect(),
                watchlist: r.watchlist,
                symbols: r.symbols,
                editable: r.editable,
            })
            .collect(),
        held: v
            .held
            .into_iter()
            .map(|h| HeldState {
                symbol: h.symbol,
                asset_class: h.asset_class,
                state: h.state,
                checkup_id: h.checkup_id,
            })
            .collect(),
        waiting: v.waiting,
        read_at: v.read_at,
    }
}

/// One thing the daily check found overnight, in the holder's language.
#[derive(Debug, Clone)]
pub struct OvernightItem {
    pub id: String,
    pub text: String,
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
#[derive(Debug, Clone)]
pub struct NewMemory {
    pub text: String,
    pub kind: String,
    pub subject_kind: Option<String>,
    pub subject_ref: Option<String>,
    pub device_only: bool,
    pub assistant_may_read: bool,
    pub review_at: Option<String>,
    pub expires_at: Option<String>,
    /// Carried in (ADR-0002): stored as `imported`, with no assistant consent.
    pub imported: bool,
}

#[cfg(any(feature = "invest", feature = "wellness"))]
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
#[derive(Debug, Clone)]
pub struct SyncResult {
    pub pushed: u32,
    pub rejected: u32,
    pub accounts: u32,
    pub events: u32,
}

/// The core for one product on one device. Held by the app for its lifetime.
#[frb(opaque)]
pub struct DutivaCore(dutiva_core::Core);

impl DutivaCore {
    /// Opens (or creates) the encrypted database. `key` is 32 random bytes
    /// the app keeps in the platform's secure store.
    #[cfg(feature = "invest")]
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::Core::open_supabase(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(DutivaCore)
            .map_err(Into::into)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        unsupported_product()
    }

    /// The seeded, always-offline preview book (two CAD accounts, nobody
    /// signed in). For demos and previews; nothing reaches a network.
    #[cfg(feature = "preview")]
    pub fn preview() -> Result<DutivaCore, Failure> {
        dutiva_core::Core::open_preview()
            .map(DutivaCore)
            .map_err(Into::into)
    }

    #[cfg(not(feature = "preview"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn preview() -> Result<DutivaCore, Failure> {
        unsupported_product()
    }

    /// Wellness's core: its own account and memory vault, no cash ledger
    /// (ADR-0002). Give it a database file and key of its own.
    #[cfg(feature = "wellness")]
    pub fn open_wellness(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::Core::open_wellness(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(DutivaCore)
            .map_err(Into::into)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn open_wellness(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        unsupported_product()
    }

    /// Dutiva HR's core (ADR-0020): an organization's records, no cash
    /// ledger, no personal vault. A database file and key of its own.
    #[cfg(feature = "hr")]
    pub fn open_hr(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::Core::open_hr(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(DutivaCore)
            .map_err(Into::into)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn open_hr(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        unsupported_product()
    }

    /// Opens Dutiva Press (ADR-0022): its organizations and their desks.
    #[cfg(feature = "press")]
    pub fn open_press(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::Core::open_press(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(DutivaCore)
            .map_err(Into::into)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn open_press(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        unsupported_product()
    }

    /// Opens Dutiva Ops (ADR-0023): its organizations and their records.
    #[cfg(feature = "ops")]
    pub fn open_ops(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::Core::open_ops(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(DutivaCore)
            .map_err(Into::into)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn open_ops(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        unsupported_product()
    }

    /// The organizations this member belongs to, as last read (offline); an expired one included, flagged.
    #[cfg(feature = "ops")]
    pub fn ops_memberships(&self) -> Result<Vec<OpsMembership>, Failure> {
        Ok(self
            .0
            .ops_memberships()?
            .into_iter()
            .map(ops_membership_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_memberships(&self) -> Result<Vec<OpsMembership>, Failure> {
        unsupported_product()
    }

    /// The organization the member works in: the one chosen, else the first.
    #[cfg(feature = "ops")]
    pub fn ops_active_membership(&self) -> Result<Option<OpsMembership>, Failure> {
        Ok(self.0.ops_active_membership()?.map(ops_membership_out))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_active_membership(&self) -> Result<Option<OpsMembership>, Failure> {
        unsupported_product()
    }

    /// Works in another of the member's organizations.
    #[cfg(feature = "ops")]
    pub fn set_ops_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_ops_active_organization(&organization_id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_ops_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The door (online): claims any invitation waiting for this email, then reads the member's organizations and each one's team.
    #[cfg(feature = "ops")]
    pub fn ops_door(&self) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_door()?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_door(&self) -> Result<OpsDoor, Failure> {
        unsupported_product()
    }

    /// Creates the member's organization (self-serve); they are its owner and work in it.
    #[cfg(feature = "ops")]
    pub fn ops_create_organization(&self, name: String) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_create_organization(&name)?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_create_organization(&self, name: String) -> Result<OpsDoor, Failure> {
        unsupported_product()
    }

    /// Leaves the active organization (online; an expired member may too); its records leave this device.
    #[cfg(feature = "ops")]
    pub fn ops_leave_organization(&self) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_leave_organization()?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_leave_organization(&self) -> Result<OpsDoor, Failure> {
        unsupported_product()
    }

    /// The member's own id in the active organization (what an assignee or an author names), as the last sync read the team.
    #[cfg(feature = "ops")]
    pub fn ops_my_member_id(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.ops_my_member_id()?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_my_member_id(&self) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// The active organization's team, by role then joining (offline).
    #[cfg(feature = "ops")]
    pub fn ops_team(&self) -> Result<Vec<OpsTeamMember>, Failure> {
        Ok(self
            .0
            .ops_team()?
            .into_iter()
            .map(ops_team_member_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_team(&self) -> Result<Vec<OpsTeamMember>, Failure> {
        unsupported_product()
    }

    /// Sets a member's role, a consultant's modules and the access window together (online; owners and admins; only an owner touches an owner). The team is read again.
    #[cfg(feature = "ops")]
    pub fn ops_set_role(
        &self,
        user_id: String,
        role: String,
        modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .ops_set_role(&user_id, &role, &modules, access_expires_at.as_deref())?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_set_role(
        &self,
        user_id: String,
        role: String,
        modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Removes someone from the active organization (online; owners and admins; the last owner stays).
    #[cfg(feature = "ops")]
    pub fn ops_remove_member(&self, user_id: String) -> Result<(), Failure> {
        Ok(self.0.ops_remove_member(&user_id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_remove_member(&self, user_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Invites an address into the active organization (online; owners and admins; `ops_invite`): any role but owner, a consultant into at least one module, the membership's window once claimed. Nothing is sent: the app hands the note ([`Core::ops_invitation_mailto`]) to the inviter's own mail. The invitation's id.
    #[cfg(feature = "ops")]
    pub fn ops_invite(
        &self,
        email: String,
        role: String,
        modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .ops_invite(&email, &role, &modules, access_expires_at.as_deref())?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_invite(
        &self,
        email: String,
        role: String,
        modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The note that invites `email` into the active organization as `role`, as a `mailto:` for the inviter's own mail, in `lang`'s words (`fr`, else English): the organization, the role, where to sign in ([`OPS_SIGN_IN_URL`]) and with which address. Offline; Ops sends nothing.
    #[cfg(feature = "ops")]
    pub fn ops_invitation_mailto(
        &self,
        email: String,
        role: String,
        lang: String,
    ) -> Result<String, Failure> {
        Ok(self.0.ops_invitation_mailto(&email, &role, &lang)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_invitation_mailto(
        &self,
        email: String,
        role: String,
        lang: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Edits the active organization's profile (online; owners and admins; `ops_update_org`): its name, legal name, country (two letters) and default language (`en`, `fr`); `None` keeps a field. The door is read again.
    #[cfg(feature = "ops")]
    pub fn ops_update_organization(
        &self,
        name: Option<String>,
        legal_name: Option<String>,
        country: Option<String>,
        default_locale: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.ops_update_organization(
            name.as_deref(),
            legal_name.as_deref(),
            country.as_deref(),
            default_locale.as_deref(),
        )?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_update_organization(
        &self,
        name: Option<String>,
        legal_name: Option<String>,
        country: Option<String>,
        default_locale: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Sets the name the member goes by, which their teams see (online; their own profile; blank: none). The door is read again.
    #[cfg(feature = "ops")]
    pub fn ops_set_display_name(&self, name: String) -> Result<(), Failure> {
        Ok(self.0.ops_set_display_name(&name)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_set_display_name(&self, name: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The active organization's open invitations (online; owners and admins).
    #[cfg(feature = "ops")]
    pub fn ops_invitations(&self) -> Result<Vec<OpsInvitation>, Failure> {
        Ok(self
            .0
            .ops_invitations()?
            .into_iter()
            .map(ops_invitation_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_invitations(&self) -> Result<Vec<OpsInvitation>, Failure> {
        unsupported_product()
    }

    /// Withdraws an open invitation (online; owners and admins).
    #[cfg(feature = "ops")]
    pub fn ops_withdraw_invitation(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_withdraw_invitation(&id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_withdraw_invitation(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes any record by its kind (`company`, `contact`, `opportunity`, `activity`, `comms_draft`, `comms_log`, `task`, `plan`, `plan_step`, `workflow`, `approval`, `document`, `document_link`, `knowledge`, `entity`, `party`, `account`, `movement`, `holding`, `deal`, `commitment`, `capital_call`, `finance_decision`, `gov_record`, `gov_decision`, `officer`, `shareholder`, `filing`, `notification`) (offline, queued), by the module's delete floor. A document's version is never deleted but with its document; what the server writes is not deleted here.
    #[cfg(feature = "ops")]
    pub fn ops_delete_record(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_delete_record(&kind, &id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_delete_record(&self, kind: String, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The member's notifications, newest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_notifications(&self) -> Result<Vec<OpsNotification>, Failure> {
        Ok(self
            .0
            .ops_notifications()?
            .into_iter()
            .map(ops_notification_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_notifications(&self) -> Result<Vec<OpsNotification>, Failure> {
        unsupported_product()
    }

    /// Marks a notification read (offline, queued).
    #[cfg(feature = "ops")]
    pub fn ops_mark_notification_read(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_mark_notification_read(&id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_mark_notification_read(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The organization's audit trail, newest first (owners and admins; the latest 200 as the last sync read them).
    #[cfg(feature = "ops")]
    pub fn ops_audit_events(&self) -> Result<Vec<OpsAuditEvent>, Failure> {
        Ok(self
            .0
            .ops_audit_events()?
            .into_iter()
            .map(ops_audit_event_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_audit_events(&self) -> Result<Vec<OpsAuditEvent>, Failure> {
        unsupported_product()
    }

    /// Helm's proposals for this member and the organization, newest first, as the last sync read them (settled through Helm).
    #[cfg(feature = "ops")]
    pub fn ops_helm_proposals(&self) -> Result<Vec<OpsHelmProposal>, Failure> {
        Ok(self
            .0
            .ops_helm_proposals()?
            .into_iter()
            .map(ops_helm_proposal_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_proposals(&self) -> Result<Vec<OpsHelmProposal>, Failure> {
        unsupported_product()
    }

    /// Home as of `now` (RFC 3339 with the member's offset; blank for this moment in UTC): the member's tasks due that day and those late, approvals they may decide, open opportunities, the records changed last, filings due within 30 days or late, unread notifications. From stored rows only, within the member's reach.
    #[cfg(feature = "ops")]
    pub fn ops_home(&self, now: String) -> Result<OpsHome, Failure> {
        Ok(ops_home_out(self.0.ops_home(&now)?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_home(&self, now: String) -> Result<OpsHome, Failure> {
        unsupported_product()
    }

    /// Where Helm thinks on this device: `dutiva`, `device` or `own`.
    #[cfg(feature = "ops")]
    pub fn ops_helm_brain(&self) -> Result<String, Failure> {
        Ok(self.0.ops_helm_brain()?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_brain(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Chooses where Helm thinks on this device; never synced.
    #[cfg(feature = "ops")]
    pub fn set_ops_helm_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_ops_helm_brain(&brain)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_ops_helm_brain(&self, brain: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The member's own model for Helm, if set.
    #[cfg(feature = "ops")]
    pub fn ops_helm_own_model(&self) -> Result<Option<OpsOwnModel>, Failure> {
        Ok(self.0.ops_helm_own_model()?.map(ops_own_model_out))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_own_model(&self) -> Result<Option<OpsOwnModel>, Failure> {
        unsupported_product()
    }

    /// Keeps the member's own model for Helm (its key, if typed, stays in the vault).
    #[cfg(feature = "ops")]
    pub fn set_ops_helm_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_ops_helm_own_model(&url, &model, key)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_ops_helm_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets the member's own model and its key.
    #[cfg(feature = "ops")]
    pub fn clear_ops_helm_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_ops_helm_own_model()?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn clear_ops_helm_own_model(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The models an own address offers ("Find it for me").
    #[cfg(feature = "ops")]
    pub fn ops_helm_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_helm_own_probe(&url, key)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// What this member's Helm is told of: role, tier and tools (online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_tools(&self) -> Result<OpsHelmTools, Failure> {
        Ok(ops_helm_tools_out(self.0.ops_helm_tools()?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_tools(&self) -> Result<OpsHelmTools, Failure> {
        unsupported_product()
    }

    /// The member's conversations with Helm, newest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_helm_threads(&self) -> Result<Vec<OpsHelmThread>, Failure> {
        Ok(self
            .0
            .ops_helm_threads()?
            .into_iter()
            .map(ops_helm_thread_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_threads(&self) -> Result<Vec<OpsHelmThread>, Failure> {
        unsupported_product()
    }

    /// Reads the member's server conversations again (online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_refresh_threads(&self) -> Result<Vec<OpsHelmThread>, Failure> {
        Ok(self
            .0
            .ops_helm_refresh_threads()?
            .into_iter()
            .map(ops_helm_thread_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_refresh_threads(&self) -> Result<Vec<OpsHelmThread>, Failure> {
        unsupported_product()
    }

    /// A conversation's messages as kept here (offline).
    #[cfg(feature = "ops")]
    pub fn ops_helm_messages(&self, thread_id: String) -> Result<Vec<OpsHelmMessage>, Failure> {
        Ok(self
            .0
            .ops_helm_messages(&thread_id)?
            .into_iter()
            .map(ops_helm_message_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_messages(&self, thread_id: String) -> Result<Vec<OpsHelmMessage>, Failure> {
        unsupported_product()
    }

    /// Reads a server conversation's history again (online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_history(&self, thread_id: String) -> Result<Vec<OpsHelmMessage>, Failure> {
        Ok(self
            .0
            .ops_helm_history(&thread_id)?
            .into_iter()
            .map(ops_helm_message_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_history(&self, thread_id: String) -> Result<Vec<OpsHelmMessage>, Failure> {
        unsupported_product()
    }

    /// Sends the member's words to Helm where he thinks (`dutiva` or `own`), with any files; a crisis turn goes nowhere.
    #[cfg(feature = "ops")]
    pub fn ops_helm_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<OpsAttachment>,
    ) -> Result<OpsHelmReply, Failure> {
        Ok(ops_helm_reply_out(self.0.ops_helm_send(
            thread_id.as_deref(),
            &text,
            &lang,
            &ops_attachments_in(files),
        )?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<OpsAttachment>,
    ) -> Result<OpsHelmReply, Failure> {
        unsupported_product()
    }

    /// Asks Helm again for a server conversation's last answer (online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_regenerate(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<OpsHelmReply, Failure> {
        Ok(ops_helm_reply_out(
            self.0.ops_helm_regenerate(&thread_id, &lang)?,
        ))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_regenerate(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<OpsHelmReply, Failure> {
        unsupported_product()
    }

    /// Undoes the drafts of an assistant turn while each is as written (online); how many went back.
    #[cfg(feature = "ops")]
    pub fn ops_helm_undo(&self, thread_id: String, message_id: String) -> Result<u32, Failure> {
        Ok(self.0.ops_helm_undo(&thread_id, &message_id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_undo(&self, thread_id: String, message_id: String) -> Result<u32, Failure> {
        unsupported_product()
    }

    /// The member's rating of an assistant turn: 1, -1 (with a reason) or 0 (online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_feedback(
        &self,
        thread_id: String,
        message_id: String,
        rating: i32,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .ops_helm_feedback(&thread_id, &message_id, rating, reason)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_feedback(
        &self,
        thread_id: String,
        message_id: String,
        rating: i32,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Renames a conversation (a server one online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_rename_thread(&self, thread_id: String, title: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_rename_thread(&thread_id, &title)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_rename_thread(&self, thread_id: String, title: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Clears a conversation's messages and keeps it (a server one online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_clear_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_clear_thread(&thread_id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_clear_thread(&self, thread_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes a conversation (a server one online; one kept here is forgotten).
    #[cfg(feature = "ops")]
    pub fn ops_helm_delete_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_delete_thread(&thread_id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_delete_thread(&self, thread_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The turn for a model on this device (or the fixed reply for a crisis turn).
    #[cfg(feature = "ops")]
    pub fn ops_helm_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<OpsAttachment>,
    ) -> Result<OpsHelmTurn, Failure> {
        Ok(ops_helm_turn_out(self.0.ops_helm_local_turn(
            thread_id.as_deref(),
            &text,
            &lang,
            &ops_attachments_in(files),
        )?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<OpsAttachment>,
    ) -> Result<OpsHelmTurn, Failure> {
        unsupported_product()
    }

    /// Files a reply from this device's model in the conversation kept here.
    #[cfg(feature = "ops")]
    pub fn ops_helm_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<OpsHelmReply, Failure> {
        Ok(ops_helm_reply_out(self.0.ops_helm_local_answer(
            thread_id.as_deref(),
            &text,
            &reply,
            &file_names,
        )?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<OpsHelmReply, Failure> {
        unsupported_product()
    }

    /// The proposals waiting for a person, newest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_helm_inbox(&self) -> Result<Vec<OpsHelmProposal>, Failure> {
        Ok(self
            .0
            .ops_helm_inbox()?
            .into_iter()
            .map(ops_helm_proposal_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_inbox(&self) -> Result<Vec<OpsHelmProposal>, Failure> {
        unsupported_product()
    }

    /// Confirms one of Helm's proposals (online): the server runs it under the confirmer's session.
    #[cfg(feature = "ops")]
    pub fn ops_helm_confirm(&self, proposal_id: String) -> Result<OpsHelmSettled, Failure> {
        Ok(ops_helm_settled_out(self.0.ops_helm_confirm(&proposal_id)?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_confirm(&self, proposal_id: String) -> Result<OpsHelmSettled, Failure> {
        unsupported_product()
    }

    /// Dismisses one of Helm's proposals (online); nothing runs.
    #[cfg(feature = "ops")]
    pub fn ops_helm_dismiss(&self, proposal_id: String) -> Result<OpsHelmSettled, Failure> {
        Ok(ops_helm_settled_out(self.0.ops_helm_dismiss(&proposal_id)?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_dismiss(&self, proposal_id: String) -> Result<OpsHelmSettled, Failure> {
        unsupported_product()
    }

    /// A comms draft from what it is for (online), handed to the member's own mail; nothing transmits.
    #[cfg(feature = "ops")]
    pub fn ops_helm_draft_comms(
        &self,
        purpose: String,
        contact_id: Option<String>,
        to_address: Option<String>,
        channel: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        Ok(ops_helm_draft_out(self.0.ops_helm_draft_comms(
            &purpose,
            contact_id.as_deref(),
            to_address.as_deref(),
            channel.as_deref(),
            &lang,
        )?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_draft_comms(
        &self,
        purpose: String,
        contact_id: Option<String>,
        to_address: Option<String>,
        channel: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        unsupported_product()
    }

    /// A document draft from its title and a brief (online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_draft_document(
        &self,
        title: String,
        brief: String,
        document_kind: Option<String>,
        folder_path: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        Ok(ops_helm_draft_out(self.0.ops_helm_draft_document(
            &title,
            &brief,
            document_kind.as_deref(),
            folder_path.as_deref(),
            &lang,
        )?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_draft_document(
        &self,
        title: String,
        brief: String,
        document_kind: Option<String>,
        folder_path: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        unsupported_product()
    }

    /// A proposed plan with its steps from a goal (online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_draft_plan(
        &self,
        goal: String,
        title: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        Ok(ops_helm_draft_out(self.0.ops_helm_draft_plan(
            &goal,
            title.as_deref(),
            &lang,
        )?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_draft_plan(
        &self,
        goal: String,
        title: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        unsupported_product()
    }

    /// Up to three memories Helm proposes from a conversation (online); drafts until kept.
    #[cfg(feature = "ops")]
    pub fn ops_helm_review_memories(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<OpsHelmMemory>, Failure> {
        Ok(self
            .0
            .ops_helm_review_memories(&thread_id, &lang)?
            .into_iter()
            .map(ops_helm_memory_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_review_memories(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<OpsHelmMemory>, Failure> {
        unsupported_product()
    }

    /// Keeps a memory Helm proposed (online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_keep_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_keep_memory(&id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_keep_memory(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets a memory Helm proposed (online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_forget_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_forget_memory(&id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_forget_memory(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The organization's or a module's summary: the server's counts, worded (online).
    #[cfg(feature = "ops")]
    pub fn ops_helm_summary(&self, scope: String, lang: String) -> Result<OpsHelmSummary, Failure> {
        Ok(ops_helm_summary_out(
            self.0.ops_helm_summary(&scope, &lang)?,
        ))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_helm_summary(&self, scope: String, lang: String) -> Result<OpsHelmSummary, Failure> {
        unsupported_product()
    }

    /// Closes the active organization (its owner, typing its name; online): purged in 30 days unless cancelled.
    #[cfg(feature = "ops")]
    pub fn ops_close_organization(&self, confirm_name: String) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_close_organization(&confirm_name)?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_close_organization(&self, confirm_name: String) -> Result<OpsDoor, Failure> {
        unsupported_product()
    }

    /// Takes back the active organization's closing (an owner, before its purge; online).
    #[cfg(feature = "ops")]
    pub fn ops_cancel_close_organization(&self) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_cancel_close_organization()?))
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_cancel_close_organization(&self) -> Result<OpsDoor, Failure> {
        unsupported_product()
    }

    /// Deletes the member's Ops account (online), then forgets this device's copy; the organizations it leaves closing.
    #[cfg(feature = "ops")]
    pub fn ops_delete_account(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_delete_account()?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_delete_account(&self) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// The member's organizations that keep their account (offline): those they alone own while others still belong, open ones only, as the door last read each team. After a `last_owner` refusal the door has just been read again, so these are the ones the server named.
    #[cfg(feature = "ops")]
    pub fn ops_delete_account_blockers(&self) -> Result<Vec<OpsMembership>, Failure> {
        Ok(self
            .0
            .ops_delete_account_blockers()?
            .into_iter()
            .map(ops_membership_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_delete_account_blockers(&self) -> Result<Vec<OpsMembership>, Failure> {
        unsupported_product()
    }

    /// Every kind of record the organization keeps (the team aside), with its table, the modules that reach it, whether a document may be linked to it or an approval asked of it, and what this member may do with it (offline). The app asks this instead of keeping a list.
    #[cfg(feature = "ops")]
    pub fn ops_record_kinds(&self) -> Result<Vec<OpsRecordKind>, Failure> {
        Ok(self
            .0
            .ops_record_kinds()?
            .into_iter()
            .map(ops_record_kind_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_record_kinds(&self) -> Result<Vec<OpsRecordKind>, Failure> {
        unsupported_product()
    }

    /// The stored records of a table the member reaches, each with what a person would call it, by that title (offline): what a link or an approval offers. A merged contact is left out.
    #[cfg(feature = "ops")]
    pub fn ops_records_of(&self, table: String) -> Result<Vec<OpsRecordRef>, Failure> {
        Ok(self
            .0
            .ops_records_of(&table)?
            .into_iter()
            .map(ops_record_ref_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_records_of(&self, table: String) -> Result<Vec<OpsRecordRef>, Failure> {
        unsupported_product()
    }

    /// What a person would call a stored record of `table`, if it is here and the member reaches it (offline): an approval's subject, a link.
    #[cfg(feature = "ops")]
    pub fn ops_record_title(&self, table: String, id: String) -> Result<Option<String>, Failure> {
        Ok(self.0.ops_record_title(&table, &id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_record_title(&self, table: String, id: String) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// Everything the member reaches in the active organization, from the device's copy as of the last sync and what waits to be sent, as one JSON document (offline): the organization's profile, the member, the team, each module's records by table (money as exact decimal text beside its currency, dates as stored), their notifications, and the trail for owners and admins. No other organization's rows, no key or token. The trail's `export` row goes on the next sync. `lang` (`fr`, else English) words the note.
    #[cfg(feature = "ops")]
    pub fn ops_export(&self, lang: String) -> Result<String, Failure> {
        Ok(self.0.ops_export(&lang)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_export(&self, lang: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Each table the member reaches that holds a record, as one CSV file (`crm_companies.csv`; offline; RFC 4180, a header of every column, `id` first; a list or an object as its JSON): the same rows as [`Core::ops_export`], one export for the trail.
    #[cfg(feature = "ops")]
    pub fn ops_export_csv(&self) -> Result<Vec<OpsExportFile>, Failure> {
        Ok(self
            .0
            .ops_export_csv()?
            .into_iter()
            .map(ops_export_file_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_export_csv(&self) -> Result<Vec<OpsExportFile>, Failure> {
        unsupported_product()
    }

    /// The organization's companies, by name (offline).
    #[cfg(feature = "ops")]
    pub fn ops_companies(&self) -> Result<Vec<OpsCompany>, Failure> {
        Ok(self
            .0
            .ops_companies()?
            .into_iter()
            .map(ops_company_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_companies(&self) -> Result<Vec<OpsCompany>, Failure> {
        unsupported_product()
    }

    /// Saves a company (offline, queued).
    #[cfg(feature = "ops")]
    pub fn ops_save_company(&self, c: OpsCompany) -> Result<String, Failure> {
        Ok(self.0.ops_save_company(&ops_company_in(c))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_company(&self, c: OpsCompany) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The organization's contacts, by name (offline); merged ones are kept as history, not listed.
    #[cfg(feature = "ops")]
    pub fn ops_contacts(&self) -> Result<Vec<OpsContact>, Failure> {
        Ok(self
            .0
            .ops_contacts()?
            .into_iter()
            .map(ops_contact_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_contacts(&self) -> Result<Vec<OpsContact>, Failure> {
        unsupported_product()
    }

    /// Saves a contact (offline, queued); its dedupe key is made here and another unmerged contact with the same one is refused.
    #[cfg(feature = "ops")]
    pub fn ops_save_contact(&self, c: OpsContact) -> Result<String, Failure> {
        Ok(self.0.ops_save_contact(&ops_contact_in(c))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_contact(&self, c: OpsContact) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Merges a contact into another (offline, queued): `from` points at `into` and its activities move there. Nothing is deleted.
    #[cfg(feature = "ops")]
    pub fn ops_merge_contact(&self, from: String, into: String) -> Result<(), Failure> {
        Ok(self.0.ops_merge_contact(&from, &into)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_merge_contact(&self, from: String, into: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The organization's opportunities, newest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_opportunities(&self) -> Result<Vec<OpsOpportunity>, Failure> {
        Ok(self
            .0
            .ops_opportunities()?
            .into_iter()
            .map(ops_opportunity_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_opportunities(&self) -> Result<Vec<OpsOpportunity>, Failure> {
        unsupported_product()
    }

    /// Saves an opportunity (offline, queued). Its stage moves among `lead`, `qualified` and `proposal`, then to `won` or `lost`, which stay; `closed_at` is stamped on closing; a reason only when lost.
    #[cfg(feature = "ops")]
    pub fn ops_save_opportunity(&self, o: OpsOpportunity) -> Result<String, Failure> {
        Ok(self.0.ops_save_opportunity(&ops_opportunity_in(o))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_opportunity(&self, o: OpsOpportunity) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The organization's activities, latest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_activities(&self) -> Result<Vec<OpsActivity>, Failure> {
        Ok(self
            .0
            .ops_activities()?
            .into_iter()
            .map(ops_activity_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_activities(&self) -> Result<Vec<OpsActivity>, Failure> {
        unsupported_product()
    }

    /// Logs an activity (offline, queued); its links must be stored here.
    #[cfg(feature = "ops")]
    pub fn ops_save_activity(&self, a: OpsActivity) -> Result<String, Failure> {
        Ok(self.0.ops_save_activity(&ops_activity_in(a))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_activity(&self, a: OpsActivity) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The organization's comms drafts, newest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_comms_drafts(&self) -> Result<Vec<OpsCommsDraft>, Failure> {
        Ok(self
            .0
            .ops_comms_drafts()?
            .into_iter()
            .map(ops_comms_draft_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_comms_drafts(&self) -> Result<Vec<OpsCommsDraft>, Failure> {
        unsupported_product()
    }

    /// Saves a comms draft (offline, queued): `draft ⇄ approved`, or `dismissed`. A recorded or dismissed draft is final; `sent_recorded` comes only from [`Core::ops_record_comms_sent`].
    #[cfg(feature = "ops")]
    pub fn ops_save_comms_draft(&self, d: OpsCommsDraft) -> Result<String, Failure> {
        Ok(self.0.ops_save_comms_draft(&ops_comms_draft_in(d))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_comms_draft(&self, d: OpsCommsDraft) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The `mailto:` that hands a draft to the member's own mail, to its `to_address` (blank: the person picks), in `lang`'s words (the other language's when those are blank). Ops never sends.
    #[cfg(feature = "ops")]
    pub fn ops_comms_mailto(&self, id: String, lang: String) -> Result<String, Failure> {
        Ok(self.0.ops_comms_mailto(&id, &lang)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_comms_mailto(&self, id: String, lang: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Records that a draft went out, as the member attests (now, or the time given): `sent_recorded`, final.
    #[cfg(feature = "ops")]
    pub fn ops_record_comms_sent(&self, id: String, at: Option<String>) -> Result<(), Failure> {
        Ok(self.0.ops_record_comms_sent(&id, at.as_deref())?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_record_comms_sent(&self, id: String, at: Option<String>) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The organization's comms log, latest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_comms_log(&self) -> Result<Vec<OpsCommsLog>, Failure> {
        Ok(self
            .0
            .ops_comms_log()?
            .into_iter()
            .map(ops_comms_log_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_comms_log(&self) -> Result<Vec<OpsCommsLog>, Failure> {
        unsupported_product()
    }

    /// Logs a correspondence (offline, queued).
    #[cfg(feature = "ops")]
    pub fn ops_save_comms_log(&self, l: OpsCommsLog) -> Result<String, Failure> {
        Ok(self.0.ops_save_comms_log(&ops_comms_log_in(l))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_comms_log(&self, l: OpsCommsLog) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The tasks, with `overdue` as of now (offline): open ones by due date, then the closed.
    #[cfg(feature = "ops")]
    pub fn ops_tasks(&self) -> Result<Vec<OpsTask>, Failure> {
        Ok(self.0.ops_tasks()?.into_iter().map(ops_task_out).collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_tasks(&self) -> Result<Vec<OpsTask>, Failure> {
        unsupported_product()
    }

    /// Saves a task (offline, queued). A new one is open, in progress or blocked; done and cancelled are final.
    #[cfg(feature = "ops")]
    pub fn ops_save_task(&self, t: OpsTask) -> Result<String, Failure> {
        Ok(self.0.ops_save_task(&ops_task_in(t))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_task(&self, t: OpsTask) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Moves a task to another status (offline, queued), as a save would.
    #[cfg(feature = "ops")]
    pub fn ops_set_task_status(&self, id: String, status: String) -> Result<(), Failure> {
        Ok(self.0.ops_set_task_status(&id, &status)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_set_task_status(&self, id: String, status: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The plans, newest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_plans(&self) -> Result<Vec<OpsPlan>, Failure> {
        Ok(self.0.ops_plans()?.into_iter().map(ops_plan_out).collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_plans(&self) -> Result<Vec<OpsPlan>, Failure> {
        unsupported_product()
    }

    /// Saves a plan (offline, queued): `draft ⇄ proposed`, `active → completed`, anything but archived to `archived`. Activating is [`Core::ops_activate_plan`].
    #[cfg(feature = "ops")]
    pub fn ops_save_plan(&self, p: OpsPlan) -> Result<String, Failure> {
        Ok(self.0.ops_save_plan(&ops_plan_in(p))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_plan(&self, p: OpsPlan) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Activates a draft or proposed plan starting on `start` (`YYYY-MM-DD`): each step becomes a task, due `offset_days` after the start, assigned to its default, sourced to the step. Its id.
    #[cfg(feature = "ops")]
    pub fn ops_activate_plan(&self, id: String, start: String) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_activate_plan(&id, &start)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_activate_plan(&self, id: String, start: String) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// A plan's steps, in order (offline).
    #[cfg(feature = "ops")]
    pub fn ops_plan_steps(&self, plan_id: String) -> Result<Vec<OpsPlanStep>, Failure> {
        Ok(self
            .0
            .ops_plan_steps(&plan_id)?
            .into_iter()
            .map(ops_plan_step_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_plan_steps(&self, plan_id: String) -> Result<Vec<OpsPlanStep>, Failure> {
        unsupported_product()
    }

    /// Saves a plan's step (offline, queued); a new one at position 0 goes after the last. Two steps never share a place.
    #[cfg(feature = "ops")]
    pub fn ops_save_plan_step(&self, s: OpsPlanStep) -> Result<String, Failure> {
        Ok(self.0.ops_save_plan_step(&ops_plan_step_in(s))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_plan_step(&self, s: OpsPlanStep) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Moves a step to `position` (from 1; past the end is the end) and renumbers its plan 1, 2, 3… (offline, queued).
    #[cfg(feature = "ops")]
    pub fn ops_move_plan_step(&self, id: String, position: u32) -> Result<(), Failure> {
        Ok(self.0.ops_move_plan_step(&id, position)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_move_plan_step(&self, id: String, position: u32) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The workflows, by title (offline).
    #[cfg(feature = "ops")]
    pub fn ops_workflows(&self) -> Result<Vec<OpsWorkflow>, Failure> {
        Ok(self
            .0
            .ops_workflows()?
            .into_iter()
            .map(ops_workflow_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_workflows(&self) -> Result<Vec<OpsWorkflow>, Failure> {
        unsupported_product()
    }

    /// Saves a workflow (offline, queued): its steps in order, its recurrence, whether it fires.
    #[cfg(feature = "ops")]
    pub fn ops_save_workflow(&self, w: OpsWorkflow) -> Result<String, Failure> {
        Ok(self.0.ops_save_workflow(&ops_workflow_in(w))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_workflow(&self, w: OpsWorkflow) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The workflows' latest runs, newest first, as the server wrote them.
    #[cfg(feature = "ops")]
    pub fn ops_workflow_runs(&self) -> Result<Vec<OpsWorkflowRun>, Failure> {
        Ok(self
            .0
            .ops_workflow_runs()?
            .into_iter()
            .map(ops_workflow_run_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_workflow_runs(&self) -> Result<Vec<OpsWorkflowRun>, Failure> {
        unsupported_product()
    }

    /// Fires an active workflow by hand (online; Work's write; `ops_start_workflow`), about one linkable record or none: what waits is sent first, then the server writes the run and an open task per step, sourced to the run, which are read back. The run's id.
    #[cfg(feature = "ops")]
    pub fn ops_start_workflow(
        &self,
        workflow_id: String,
        subject_type: Option<String>,
        subject_id: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self.0.ops_start_workflow(
            &workflow_id,
            subject_type.as_deref(),
            subject_id.as_deref(),
        )?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_start_workflow(
        &self,
        workflow_id: String,
        subject_type: Option<String>,
        subject_id: Option<String>,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The approvals, pending first, then newest (offline).
    #[cfg(feature = "ops")]
    pub fn ops_approvals(&self) -> Result<Vec<OpsApproval>, Failure> {
        Ok(self
            .0
            .ops_approvals()?
            .into_iter()
            .map(ops_approval_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_approvals(&self) -> Result<Vec<OpsApproval>, Failure> {
        unsupported_product()
    }

    /// Asks for an approval of a record (offline, queued): pending, the member its requester. A subject the member reaches must be stored here. Its id.
    #[cfg(feature = "ops")]
    pub fn ops_request_approval(
        &self,
        subject_type: String,
        subject_id: String,
        note: String,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .ops_request_approval(&subject_type, &subject_id, &note)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_request_approval(
        &self,
        subject_type: String,
        subject_id: String,
        note: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Decides a pending approval, once (offline, queued): a manager or above who isn't its requester; stamped with who and when.
    #[cfg(feature = "ops")]
    pub fn ops_decide_approval(
        &self,
        id: String,
        approve: bool,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self.0.ops_decide_approval(&id, approve, &note)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_decide_approval(
        &self,
        id: String,
        approve: bool,
        note: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The documents, the latest changed first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_documents(&self) -> Result<Vec<OpsDocument>, Failure> {
        Ok(self
            .0
            .ops_documents()?
            .into_iter()
            .map(ops_document_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_documents(&self) -> Result<Vec<OpsDocument>, Failure> {
        unsupported_product()
    }

    /// Saves a document's details (offline, queued); its versions come from [`Core::ops_add_document_version`].
    #[cfg(feature = "ops")]
    pub fn ops_save_document(&self, d: OpsDocument) -> Result<String, Failure> {
        Ok(self.0.ops_save_document(&ops_document_in(d))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_document(&self, d: OpsDocument) -> Result<String, Failure> {
        unsupported_product()
    }

    /// A document's versions, by number (offline).
    #[cfg(feature = "ops")]
    pub fn ops_document_versions(
        &self,
        document_id: String,
    ) -> Result<Vec<OpsDocumentVersion>, Failure> {
        Ok(self
            .0
            .ops_document_versions(&document_id)?
            .into_iter()
            .map(ops_document_version_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_document_versions(
        &self,
        document_id: String,
    ) -> Result<Vec<OpsDocumentVersion>, Failure> {
        unsupported_product()
    }

    /// Adds a version to a document (offline, queued): numbered after the last, at `storage_path` (blank: the organization's place for it), its text kept with it (at most 1 MiB) and its hash computed here; it becomes the document's current version. Its id.
    #[cfg(feature = "ops")]
    pub fn ops_add_document_version(
        &self,
        document_id: String,
        storage_path: String,
        content: String,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .ops_add_document_version(&document_id, &storage_path, &content)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_add_document_version(
        &self,
        document_id: String,
        storage_path: String,
        content: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Other documents with the same content as this one (a warning; never merged).
    #[cfg(feature = "ops")]
    pub fn ops_document_duplicates(&self, id: String) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_document_duplicates(&id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_document_duplicates(&self, id: String) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// The links from documents to records (offline).
    #[cfg(feature = "ops")]
    pub fn ops_document_links(&self) -> Result<Vec<OpsDocumentLink>, Failure> {
        Ok(self
            .0
            .ops_document_links()?
            .into_iter()
            .map(ops_document_link_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_document_links(&self) -> Result<Vec<OpsDocumentLink>, Failure> {
        unsupported_product()
    }

    /// The documents linked to a record (offline): records surface their documents by link.
    #[cfg(feature = "ops")]
    pub fn ops_documents_for(
        &self,
        entity_type: String,
        entity_id: String,
    ) -> Result<Vec<OpsDocument>, Failure> {
        Ok(self
            .0
            .ops_documents_for(&entity_type, &entity_id)?
            .into_iter()
            .map(ops_document_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_documents_for(
        &self,
        entity_type: String,
        entity_id: String,
    ) -> Result<Vec<OpsDocument>, Failure> {
        unsupported_product()
    }

    /// Links a document to a record (offline, queued), once.
    #[cfg(feature = "ops")]
    pub fn ops_save_document_link(&self, l: OpsDocumentLink) -> Result<String, Failure> {
        Ok(self.0.ops_save_document_link(&ops_document_link_in(l))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_document_link(&self, l: OpsDocumentLink) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The knowledge entries, by title (offline).
    #[cfg(feature = "ops")]
    pub fn ops_knowledge(&self) -> Result<Vec<OpsKnowledgeEntry>, Failure> {
        Ok(self
            .0
            .ops_knowledge()?
            .into_iter()
            .map(ops_knowledge_entry_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_knowledge(&self) -> Result<Vec<OpsKnowledgeEntry>, Failure> {
        unsupported_product()
    }

    /// Saves a knowledge entry (offline, queued); nothing returns to draft.
    #[cfg(feature = "ops")]
    pub fn ops_save_knowledge(&self, k: OpsKnowledgeEntry) -> Result<String, Failure> {
        Ok(self.0.ops_save_knowledge(&ops_knowledge_entry_in(k))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_knowledge(&self, k: OpsKnowledgeEntry) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Marks a knowledge entry reviewed now (offline, queued).
    #[cfg(feature = "ops")]
    pub fn ops_mark_knowledge_reviewed(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_mark_knowledge_reviewed(&id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_mark_knowledge_reviewed(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The entities, by legal name (offline).
    #[cfg(feature = "ops")]
    pub fn ops_entities(&self) -> Result<Vec<OpsEntity>, Failure> {
        Ok(self
            .0
            .ops_entities()?
            .into_iter()
            .map(ops_entity_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_entities(&self) -> Result<Vec<OpsEntity>, Failure> {
        unsupported_product()
    }

    /// Saves an entity (offline, queued); its parent never makes a cycle.
    #[cfg(feature = "ops")]
    pub fn ops_save_entity(&self, e: OpsEntity) -> Result<String, Failure> {
        Ok(self.0.ops_save_entity(&ops_entity_in(e))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_entity(&self, e: OpsEntity) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The parties, by name (offline).
    #[cfg(feature = "ops")]
    pub fn ops_parties(&self) -> Result<Vec<OpsParty>, Failure> {
        Ok(self
            .0
            .ops_parties()?
            .into_iter()
            .map(ops_party_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_parties(&self) -> Result<Vec<OpsParty>, Failure> {
        unsupported_product()
    }

    /// Saves a party (offline, queued). Its CRM company, when the member reaches relationships, must be stored here.
    #[cfg(feature = "ops")]
    pub fn ops_save_party(&self, p: OpsParty) -> Result<String, Failure> {
        Ok(self.0.ops_save_party(&ops_party_in(p))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_party(&self, p: OpsParty) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The accounts, by name (offline).
    #[cfg(feature = "ops")]
    pub fn ops_accounts(&self) -> Result<Vec<OpsAccount>, Failure> {
        Ok(self
            .0
            .ops_accounts()?
            .into_iter()
            .map(ops_account_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_accounts(&self) -> Result<Vec<OpsAccount>, Failure> {
        unsupported_product()
    }

    /// Saves an account (offline, queued); its currency is fixed once it has movements.
    #[cfg(feature = "ops")]
    pub fn ops_save_account(&self, a: OpsAccount) -> Result<String, Failure> {
        Ok(self.0.ops_save_account(&ops_account_in(a))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_account(&self, a: OpsAccount) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The movements, latest booked first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_movements(&self) -> Result<Vec<OpsMovement>, Failure> {
        Ok(self
            .0
            .ops_movements()?
            .into_iter()
            .map(ops_movement_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_movements(&self) -> Result<Vec<OpsMovement>, Failure> {
        unsupported_product()
    }

    /// Books a movement (offline, queued): signed, never zero, in its account's currency.
    #[cfg(feature = "ops")]
    pub fn ops_save_movement(&self, m: OpsMovement) -> Result<String, Failure> {
        Ok(self.0.ops_save_movement(&ops_movement_in(m))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_movement(&self, m: OpsMovement) -> Result<String, Failure> {
        unsupported_product()
    }

    /// An account's balance: the exact sum of its stored movements, in its currency (offline). A record, not a ledger: what was booked here.
    #[cfg(feature = "ops")]
    pub fn ops_account_balance(&self, account_id: String) -> Result<String, Failure> {
        Ok(self.0.ops_account_balance(&account_id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_account_balance(&self, account_id: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Every account's balance at once (offline): the exact sum of each one's stored movements, in its currency, for each account the member reaches.
    #[cfg(feature = "ops")]
    pub fn ops_account_balances(&self) -> Result<Vec<OpsAccountBalance>, Failure> {
        Ok(self
            .0
            .ops_account_balances()?
            .into_iter()
            .map(ops_account_balance_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_account_balances(&self) -> Result<Vec<OpsAccountBalance>, Failure> {
        unsupported_product()
    }

    /// The holdings (offline).
    #[cfg(feature = "ops")]
    pub fn ops_holdings(&self) -> Result<Vec<OpsHolding>, Failure> {
        Ok(self
            .0
            .ops_holdings()?
            .into_iter()
            .map(ops_holding_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_holdings(&self) -> Result<Vec<OpsHolding>, Failure> {
        unsupported_product()
    }

    /// Saves a holding (offline, queued); its position's amounts exact.
    #[cfg(feature = "ops")]
    pub fn ops_save_holding(&self, h: OpsHolding) -> Result<String, Failure> {
        Ok(self.0.ops_save_holding(&ops_holding_in(h))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_holding(&self, h: OpsHolding) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The deals, newest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_deals(&self) -> Result<Vec<OpsDeal>, Failure> {
        Ok(self.0.ops_deals()?.into_iter().map(ops_deal_out).collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_deals(&self) -> Result<Vec<OpsDeal>, Failure> {
        unsupported_product()
    }

    /// Saves a deal (offline, queued): its stage moves among the open ones or to `closed` or `passed`, which stay.
    #[cfg(feature = "ops")]
    pub fn ops_save_deal(&self, d: OpsDeal) -> Result<String, Failure> {
        Ok(self.0.ops_save_deal(&ops_deal_in(d))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_deal(&self, d: OpsDeal) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The commitments, each with `called` the exact sum of its received calls (offline).
    #[cfg(feature = "ops")]
    pub fn ops_commitments(&self) -> Result<Vec<OpsCommitment>, Failure> {
        Ok(self
            .0
            .ops_commitments()?
            .into_iter()
            .map(ops_commitment_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_commitments(&self) -> Result<Vec<OpsCommitment>, Failure> {
        unsupported_product()
    }

    /// Saves a commitment (offline, queued). `called` is never sent; the commitment can't drop below what has been received, nor change currency once called.
    #[cfg(feature = "ops")]
    pub fn ops_save_commitment(&self, c: OpsCommitment) -> Result<String, Failure> {
        Ok(self.0.ops_save_commitment(&ops_commitment_in(c))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_commitment(&self, c: OpsCommitment) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The capital calls, by due day (offline).
    #[cfg(feature = "ops")]
    pub fn ops_capital_calls(&self) -> Result<Vec<OpsCapitalCall>, Failure> {
        Ok(self
            .0
            .ops_capital_calls()?
            .into_iter()
            .map(ops_capital_call_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_capital_calls(&self) -> Result<Vec<OpsCapitalCall>, Failure> {
        unsupported_product()
    }

    /// Saves a capital call (offline, queued) in its commitment's currency; received, it is dated and counts toward `called`, which may not pass `committed`.
    #[cfg(feature = "ops")]
    pub fn ops_save_capital_call(&self, c: OpsCapitalCall) -> Result<String, Failure> {
        Ok(self.0.ops_save_capital_call(&ops_capital_call_in(c))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_capital_call(&self, c: OpsCapitalCall) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The decision journal, latest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_finance_decisions(&self) -> Result<Vec<OpsFinanceDecision>, Failure> {
        Ok(self
            .0
            .ops_finance_decisions()?
            .into_iter()
            .map(ops_finance_decision_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_finance_decisions(&self) -> Result<Vec<OpsFinanceDecision>, Failure> {
        unsupported_product()
    }

    /// Writes a decision journal entry (offline, queued), in the member's own words.
    #[cfg(feature = "ops")]
    pub fn ops_save_finance_decision(&self, d: OpsFinanceDecision) -> Result<String, Failure> {
        Ok(self
            .0
            .ops_save_finance_decision(&ops_finance_decision_in(d))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_finance_decision(&self, d: OpsFinanceDecision) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The minute book, latest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_gov_records(&self) -> Result<Vec<OpsGovRecord>, Failure> {
        Ok(self
            .0
            .ops_gov_records()?
            .into_iter()
            .map(ops_gov_record_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_gov_records(&self) -> Result<Vec<OpsGovRecord>, Failure> {
        unsupported_product()
    }

    /// Saves a minute-book record (offline, queued): `draft → final → archived`; a final one never returns to draft.
    #[cfg(feature = "ops")]
    pub fn ops_save_gov_record(&self, r: OpsGovRecord) -> Result<String, Failure> {
        Ok(self.0.ops_save_gov_record(&ops_gov_record_in(r))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_gov_record(&self, r: OpsGovRecord) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The governance decisions, latest first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_gov_decisions(&self) -> Result<Vec<OpsGovDecision>, Failure> {
        Ok(self
            .0
            .ops_gov_decisions()?
            .into_iter()
            .map(ops_gov_decision_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_gov_decisions(&self) -> Result<Vec<OpsGovDecision>, Failure> {
        unsupported_product()
    }

    /// Saves a governance decision (offline, queued).
    #[cfg(feature = "ops")]
    pub fn ops_save_gov_decision(&self, d: OpsGovDecision) -> Result<String, Failure> {
        Ok(self.0.ops_save_gov_decision(&ops_gov_decision_in(d))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_gov_decision(&self, d: OpsGovDecision) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The directors and officers (offline): serving ones first.
    #[cfg(feature = "ops")]
    pub fn ops_officers(&self) -> Result<Vec<OpsOfficer>, Failure> {
        Ok(self
            .0
            .ops_officers()?
            .into_iter()
            .map(ops_officer_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_officers(&self) -> Result<Vec<OpsOfficer>, Failure> {
        unsupported_product()
    }

    /// Saves a director or officer (offline, queued); a resignation is not before the appointment.
    #[cfg(feature = "ops")]
    pub fn ops_save_officer(&self, o: OpsOfficer) -> Result<String, Failure> {
        Ok(self.0.ops_save_officer(&ops_officer_in(o))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_officer(&self, o: OpsOfficer) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The shareholders, largest holding first (offline).
    #[cfg(feature = "ops")]
    pub fn ops_shareholders(&self) -> Result<Vec<OpsShareholder>, Failure> {
        Ok(self
            .0
            .ops_shareholders()?
            .into_iter()
            .map(ops_shareholder_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_shareholders(&self) -> Result<Vec<OpsShareholder>, Failure> {
        unsupported_product()
    }

    /// Saves a shareholding (offline, queued); the count is exact.
    #[cfg(feature = "ops")]
    pub fn ops_save_shareholder(&self, h: OpsShareholder) -> Result<String, Failure> {
        Ok(self.0.ops_save_shareholder(&ops_shareholder_in(h))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_shareholder(&self, h: OpsShareholder) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The filings, by due day (offline).
    #[cfg(feature = "ops")]
    pub fn ops_filings(&self) -> Result<Vec<OpsFiling>, Failure> {
        Ok(self
            .0
            .ops_filings()?
            .into_iter()
            .map(ops_filing_out)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_filings(&self) -> Result<Vec<OpsFiling>, Failure> {
        unsupported_product()
    }

    /// Saves a filing (offline, queued). A new one is `upcoming` (blank) or `filed` (on `filed_at`, today when blank); a held one keeps its status, which only the sweep moves by date ([`Core::ops_mark_filing_filed`] records it filed, [`Core::ops_unfile_filing`] takes that back); a filed one is edited only once taken back.
    #[cfg(feature = "ops")]
    pub fn ops_save_filing(&self, f: OpsFiling) -> Result<String, Failure> {
        Ok(self.0.ops_save_filing(&ops_filing_in(f))?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_save_filing(&self, f: OpsFiling) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Takes back a filing's filed mark (offline, queued): `upcoming` again, its filed day cleared; the sweep re-dates it on its next pass.
    #[cfg(feature = "ops")]
    pub fn ops_unfile_filing(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_unfile_filing(&id)?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_unfile_filing(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Records a filing filed, on `on` (today when blank): a member's record that it was filed, not a certification. Final.
    #[cfg(feature = "ops")]
    pub fn ops_mark_filing_filed(&self, id: String, on: Option<String>) -> Result<(), Failure> {
        Ok(self.0.ops_mark_filing_filed(&id, on.as_deref())?)
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_mark_filing_filed(&self, id: String, on: Option<String>) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Opens Dutiva Sentinel (ADR-0024): its organizations and their estates.
    #[cfg(feature = "sentinel")]
    pub fn open_sentinel(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::Core::open_sentinel(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(DutivaCore)
            .map_err(Into::into)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn open_sentinel(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        unsupported_product()
    }

    // ------------------------------------------- Sentinel (ADR-0024) begin

    /// The organizations this member belongs to, as last read (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_memberships(&self) -> Result<Vec<SentinelMembership>, Failure> {
        Ok(self
            .0
            .sentinel_memberships()?
            .into_iter()
            .map(sentinel_membership_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_memberships(&self) -> Result<Vec<SentinelMembership>, Failure> {
        unsupported_product()
    }

    /// The organization the member works in: the one chosen, else the first.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_active_membership(&self) -> Result<Option<SentinelMembership>, Failure> {
        Ok(self
            .0
            .sentinel_active_membership()?
            .map(sentinel_membership_out))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_active_membership(&self) -> Result<Option<SentinelMembership>, Failure> {
        unsupported_product()
    }

    /// Works in another of the member's organizations.
    #[cfg(feature = "sentinel")]
    pub fn set_sentinel_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_sentinel_active_organization(&organization_id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_sentinel_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The door (online): claims any invitation waiting for this email, then reads the member's organizations.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_door(&self) -> Result<SentinelDoor, Failure> {
        Ok(sentinel_door_out(self.0.sentinel_door()?))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_door(&self) -> Result<SentinelDoor, Failure> {
        unsupported_product()
    }

    /// Creates the member's organization (self-serve); they are its owner and work in it.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_create_organization(&self, name: String) -> Result<SentinelDoor, Failure> {
        Ok(sentinel_door_out(
            self.0.sentinel_create_organization(&name)?,
        ))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_create_organization(&self, name: String) -> Result<SentinelDoor, Failure> {
        unsupported_product()
    }

    /// Leaves the active organization (online); its estate leaves this device, with the member's own memories and conversations in it.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_leave_organization(&self) -> Result<SentinelDoor, Failure> {
        Ok(sentinel_door_out(self.0.sentinel_leave_organization()?))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_leave_organization(&self) -> Result<SentinelDoor, Failure> {
        unsupported_product()
    }

    /// The register (offline): by kind, then identifier; archived assets only when asked for.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_assets(&self, include_archived: bool) -> Result<Vec<SentinelAsset>, Failure> {
        Ok(self
            .0
            .sentinel_assets(include_archived)?
            .into_iter()
            .map(sentinel_asset_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_assets(&self, include_archived: bool) -> Result<Vec<SentinelAsset>, Failure> {
        unsupported_product()
    }

    /// One asset (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_asset(&self, id: String) -> Result<SentinelAsset, Failure> {
        Ok(sentinel_asset_out(self.0.sentinel_asset(&id)?))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_asset(&self, id: String) -> Result<SentinelAsset, Failure> {
        unsupported_product()
    }

    /// Registers or edits an asset (offline, queued). A new one arrives unverified; its identifier is put in canonical form and kept once per kind in the organization, then fixed. Widening the probe policy (a higher tier, a port added) or declaring an asset internal is an owner's or admin's; anyone narrows it. An internal asset is never probed, so its tier stays 0.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_save_asset(&self, a: SentinelAsset) -> Result<String, Failure> {
        Ok(self.0.sentinel_save_asset(&sentinel_asset_in(a))?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_save_asset(&self, a: SentinelAsset) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Archives an asset (or brings it back), offline: an archived asset leaves the checks' scope.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_archive_asset(&self, id: String, archived: bool) -> Result<(), Failure> {
        Ok(self.0.sentinel_archive_asset(&id, archived)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_archive_asset(&self, id: String, archived: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes an asset and everything filed about it (offline, queued): an owner's or admin's.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_delete_asset(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_asset(&id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_delete_asset(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// An asset's verification challenges, newest first (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_verifications(
        &self,
        asset_id: String,
    ) -> Result<Vec<SentinelVerification>, Failure> {
        Ok(self
            .0
            .sentinel_verifications(&asset_id)?
            .into_iter()
            .map(sentinel_verification_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_verifications(
        &self,
        asset_id: String,
    ) -> Result<Vec<SentinelVerification>, Failure> {
        unsupported_product()
    }

    /// An asset's address proofs (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_address_proofs(
        &self,
        asset_id: String,
    ) -> Result<Vec<SentinelAddressProof>, Failure> {
        Ok(self
            .0
            .sentinel_address_proofs(&asset_id)?
            .into_iter()
            .map(sentinel_address_proof_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_address_proofs(
        &self,
        asset_id: String,
    ) -> Result<Vec<SentinelAddressProof>, Failure> {
        unsupported_product()
    }

    /// Starts proving an asset (online): the server mints the challenge and the asset is pending. `dns_txt` for a domain; `file_challenge` for a host, service or deploy (a host's proof is also its addresses').
    #[cfg(feature = "sentinel")]
    pub fn sentinel_start_verification(
        &self,
        asset_id: String,
        method: String,
    ) -> Result<SentinelChallenge, Failure> {
        Ok(sentinel_challenge_out(
            self.0.sentinel_start_verification(&asset_id, &method)?,
        ))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_start_verification(
        &self,
        asset_id: String,
        method: String,
    ) -> Result<SentinelChallenge, Failure> {
        unsupported_product()
    }

    /// Asks the server to look for the asset's challenge now (online: `sentinel-bot`'s `verify-asset`), then reads the asset again. Only the server writes `verified`.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_check_verification(
        &self,
        asset_id: String,
    ) -> Result<SentinelVerifyOutcome, Failure> {
        Ok(sentinel_verify_outcome_out(
            self.0.sentinel_check_verification(&asset_id)?,
        ))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_check_verification(
        &self,
        asset_id: String,
    ) -> Result<SentinelVerifyOutcome, Failure> {
        unsupported_product()
    }

    /// The checks (offline): by kind, then title.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_checks(&self) -> Result<Vec<SentinelCheck>, Failure> {
        Ok(self
            .0
            .sentinel_checks()?
            .into_iter()
            .map(sentinel_check_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_checks(&self) -> Result<Vec<SentinelCheck>, Failure> {
        unsupported_product()
    }

    /// Writes a check (offline, queued), keeping only its kind's thresholds. Its kind is fixed once written. A probing check (`http_surface`, `port_surface`) is turned on only by an owner or admin; anyone turns one off.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_save_check(&self, c: SentinelCheck) -> Result<String, Failure> {
        Ok(self.0.sentinel_save_check(&sentinel_check_in(c))?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_save_check(&self, c: SentinelCheck) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Deletes a check (offline, queued): an owner's or admin's. Its findings stay, without it.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_delete_check(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_check(&id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_delete_check(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The assets a check reaches now (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_check_targets(&self, check_id: String) -> Result<Vec<SentinelAsset>, Failure> {
        Ok(self
            .0
            .sentinel_check_targets(&check_id)?
            .into_iter()
            .map(sentinel_asset_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_check_targets(&self, check_id: String) -> Result<Vec<SentinelAsset>, Failure> {
        unsupported_product()
    }

    /// Whether a check of `check_kind` may probe an asset now, and why not (offline; the server decides at run time).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_gate(
        &self,
        asset_id: String,
        check_kind: String,
    ) -> Result<SentinelGate, Failure> {
        Ok(sentinel_gate_out(
            self.0.sentinel_gate(&asset_id, &check_kind)?,
        ))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_gate(
        &self,
        asset_id: String,
        check_kind: String,
    ) -> Result<SentinelGate, Failure> {
        unsupported_product()
    }

    /// The findings in triage order (offline): reopened, new, acknowledged, dismissed, resolved; worst first within each.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_findings(&self) -> Result<Vec<SentinelFinding>, Failure> {
        Ok(self
            .0
            .sentinel_findings()?
            .into_iter()
            .map(sentinel_finding_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_findings(&self) -> Result<Vec<SentinelFinding>, Failure> {
        unsupported_product()
    }

    /// One finding (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_finding(&self, id: String) -> Result<SentinelFinding, Failure> {
        Ok(sentinel_finding_out(self.0.sentinel_finding(&id)?))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_finding(&self, id: String) -> Result<SentinelFinding, Failure> {
        unsupported_product()
    }

    /// A finding's history, oldest first (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_finding_events(
        &self,
        finding_id: String,
    ) -> Result<Vec<SentinelFindingEvent>, Failure> {
        Ok(self
            .0
            .sentinel_finding_events(&finding_id)?
            .into_iter()
            .map(sentinel_finding_event_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_finding_events(
        &self,
        finding_id: String,
    ) -> Result<Vec<SentinelFindingEvent>, Failure> {
        unsupported_product()
    }

    /// Triages a finding (offline, queued): `acknowledged` or `dismissed`, with a note. Never `resolved`: that is a passing check's.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_triage(&self, id: String, status: String, note: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_triage(&id, &status, &note)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_triage(&self, id: String, status: String, note: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Accepts a finding's risk until `expires_at` (offline, queued): an owner's or admin's, reasoned, within 365 days, on a finding not resolved. The server then dismisses the finding; when the accept lapses, a condition still true reopens.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_accept_risk(
        &self,
        finding_id: String,
        reason: String,
        expires_at: String,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .sentinel_accept_risk(&finding_id, &reason, &expires_at)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_accept_risk(
        &self,
        finding_id: String,
        reason: String,
        expires_at: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The organization's risk-accepts, newest first (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_risk_accepts(&self) -> Result<Vec<SentinelRiskAccept>, Failure> {
        Ok(self
            .0
            .sentinel_risk_accepts()?
            .into_iter()
            .map(sentinel_risk_accept_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_risk_accepts(&self) -> Result<Vec<SentinelRiskAccept>, Failure> {
        unsupported_product()
    }

    /// Revokes a risk-accept (online): an owner's or admin's. The next sweep re-arms the finding if its condition still holds.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_revoke_risk_accept(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_revoke_risk_accept(&id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_revoke_risk_accept(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The watch list (offline): by kind, then value.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_watch_items(&self) -> Result<Vec<SentinelWatchItem>, Failure> {
        Ok(self
            .0
            .sentinel_watch_items()?
            .into_iter()
            .map(sentinel_watch_item_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_watch_items(&self) -> Result<Vec<SentinelWatchItem>, Failure> {
        unsupported_product()
    }

    /// Adds or edits a watch item (offline, queued): a product, vendor or keyword, each value once per kind. A lookalike-domain watch waits for a source of newly seen names, so it is not offered yet (`bad_kind`).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_save_watch_item(&self, w: SentinelWatchItem) -> Result<String, Failure> {
        Ok(self
            .0
            .sentinel_save_watch_item(&sentinel_watch_item_in(w))?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_save_watch_item(&self, w: SentinelWatchItem) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Removes a watch item (offline, queued).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_delete_watch_item(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_watch_item(&id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_delete_watch_item(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The intel stream (offline): items the estate's open findings cite first (with the assets), then exploited ones, then the newest.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_intel(&self) -> Result<Vec<SentinelIntelItem>, Failure> {
        Ok(self
            .0
            .sentinel_intel()?
            .into_iter()
            .map(sentinel_intel_item_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_intel(&self) -> Result<Vec<SentinelIntelItem>, Failure> {
        unsupported_product()
    }

    /// A framework's controls with the organization's state (offline), in the catalogue's order.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_controls(&self, framework: String) -> Result<Vec<SentinelControl>, Failure> {
        Ok(self
            .0
            .sentinel_controls(&framework)?
            .into_iter()
            .map(sentinel_control_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_controls(&self, framework: String) -> Result<Vec<SentinelControl>, Failure> {
        unsupported_product()
    }

    /// Assesses a control (offline, queued): an owner's or admin's. The sweep's roll folds it in; a gap the evidence shows outranks it.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_assess_control(
        &self,
        control_id: String,
        status: String,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .sentinel_assess_control(&control_id, &status, &note)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_assess_control(
        &self,
        control_id: String,
        status: String,
        note: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The attestations (offline): soonest to lapse first.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_attestations(&self) -> Result<Vec<SentinelAttestation>, Failure> {
        Ok(self
            .0
            .sentinel_attestations()?
            .into_iter()
            .map(sentinel_attestation_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_attestations(&self) -> Result<Vec<SentinelAttestation>, Failure> {
        unsupported_product()
    }

    /// Records or edits an attestation (offline, queued): about an asset or a named subject, holding at most 90 days (90 when no end is given).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_save_attestation(&self, a: SentinelAttestation) -> Result<String, Failure> {
        Ok(self
            .0
            .sentinel_save_attestation(&sentinel_attestation_in(a))?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_save_attestation(&self, a: SentinelAttestation) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Removes an attestation (offline, queued): its maker's or an admin's (the server decides).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_delete_attestation(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_attestation(&id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_delete_attestation(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The posture marks, newest first (offline): the Standing curve.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_posture_marks(&self) -> Result<Vec<SentinelPostureMark>, Failure> {
        Ok(self
            .0
            .sentinel_posture_marks()?
            .into_iter()
            .map(sentinel_posture_mark_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_posture_marks(&self) -> Result<Vec<SentinelPostureMark>, Failure> {
        unsupported_product()
    }

    /// The sweep's runs, newest first (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_sweep_runs(&self) -> Result<Vec<SentinelSweepRun>, Failure> {
        Ok(self
            .0
            .sentinel_sweep_runs()?
            .into_iter()
            .map(sentinel_sweep_run_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_sweep_runs(&self) -> Result<Vec<SentinelSweepRun>, Failure> {
        unsupported_product()
    }

    /// The probe log, newest first (offline): an asset's, or all.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_probe_runs(
        &self,
        asset_id: Option<String>,
    ) -> Result<Vec<SentinelProbeRun>, Failure> {
        Ok(self
            .0
            .sentinel_probe_runs(asset_id.as_deref())?
            .into_iter()
            .map(sentinel_probe_run_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_probe_runs(
        &self,
        asset_id: Option<String>,
    ) -> Result<Vec<SentinelProbeRun>, Failure> {
        unsupported_product()
    }

    /// The imported reports, newest first (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_imports(&self) -> Result<Vec<SentinelImport>, Failure> {
        Ok(self
            .0
            .sentinel_imports()?
            .into_iter()
            .map(sentinel_import_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_imports(&self) -> Result<Vec<SentinelImport>, Failure> {
        unsupported_product()
    }

    /// The review queue, newest first (offline): pending items only.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_suggestions(&self) -> Result<Vec<SentinelSuggestion>, Failure> {
        Ok(self
            .0
            .sentinel_suggestions()?
            .into_iter()
            .map(sentinel_suggestion_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_suggestions(&self) -> Result<Vec<SentinelSuggestion>, Failure> {
        unsupported_product()
    }

    /// Dismisses a suggestion (offline, queued).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_dismiss_suggestion(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_dismiss_suggestion(&id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_dismiss_suggestion(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Accepts a suggestion (online, `sentinel-ai`'s `accept-suggestion`): the server writes what it proposed (a drafted check arrives disabled), then the estate is read again. The id of what it wrote.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_accept_suggestion(&self, id: String) -> Result<Option<String>, Failure> {
        Ok(self.0.sentinel_accept_suggestion(&id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_accept_suggestion(&self, id: String) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// What Watch shows at `now` (RFC 3339), from the stored rows only.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_watch_summary(&self, now: String) -> Result<SentinelWatchSummary, Failure> {
        Ok(sentinel_watch_summary_out(
            self.0.sentinel_watch_summary(&now)?,
        ))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_watch_summary(&self, now: String) -> Result<SentinelWatchSummary, Failure> {
        unsupported_product()
    }

    /// The triage queue Watch shows: open findings not yet acknowledged (reopened, then new), worst first (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_triage_queue(&self) -> Result<Vec<SentinelFinding>, Failure> {
        Ok(self
            .0
            .sentinel_triage_queue()?
            .into_iter()
            .map(sentinel_finding_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_triage_queue(&self) -> Result<Vec<SentinelFinding>, Failure> {
        unsupported_product()
    }

    /// Runs the checks now (online, `sentinel-bot`'s `run`): a forced sweep of the organization, rate-limited per member, then the estate read again. The run's id.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_run_checks(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.sentinel_run_checks()?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_run_checks(&self) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// Imports a scan report the organization ran itself (online, `sentinel-bot`'s `import-report`): nmap XML, at most 5 MB. Its rows fold into findings through the same dedupe; a malformed file applies nothing and says why. The import's record.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_import_report(
        &self,
        file_name: String,
        content: String,
    ) -> Result<SentinelImport, Failure> {
        Ok(sentinel_import_out(
            self.0.sentinel_import_report(&file_name, &content)?,
        ))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_import_report(
        &self,
        file_name: String,
        content: String,
    ) -> Result<SentinelImport, Failure> {
        unsupported_product()
    }

    /// Sets the organization's scan ceiling, 0–2 (online): an owner's or admin's.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_set_scan_ceiling(&self, tier: u32) -> Result<(), Failure> {
        Ok(self.0.sentinel_set_scan_ceiling(tier)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_set_scan_ceiling(&self, tier: u32) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The team (online): every member with their email and role.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_team(&self) -> Result<Vec<SentinelTeamMember>, Failure> {
        Ok(self
            .0
            .sentinel_team()?
            .into_iter()
            .map(sentinel_team_member_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_team(&self) -> Result<Vec<SentinelTeamMember>, Failure> {
        unsupported_product()
    }

    /// The invitations waiting to be claimed (online): an owner's or admin's view.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_invites(&self) -> Result<Vec<SentinelInvite>, Failure> {
        Ok(self
            .0
            .sentinel_invites()?
            .into_iter()
            .map(sentinel_invite_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_invites(&self) -> Result<Vec<SentinelInvite>, Failure> {
        unsupported_product()
    }

    /// Invites someone by email (online): an owner's or admin's; `admin` or `member`. Whoever signs in with that address joins.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_invite(&self, email: String, role: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_invite(&email, &role)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_invite(&self, email: String, role: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Withdraws an invitation (online).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_withdraw_invite(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_withdraw_invite(&id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_withdraw_invite(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Changes a member's role (online). Only an owner names or demotes an owner; the last owner stays.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_set_role(&self, user_id: String, role: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_set_role(&user_id, &role)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_set_role(&self, user_id: String, role: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Removes a member (online).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_remove_member(&self, user_id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_remove_member(&user_id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_remove_member(&self, user_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Asks to delete the organization (online): an owner's, typing its name; it goes 30 days on unless an owner takes it back.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_request_deletion(&self, typed_name: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_request_deletion(&typed_name)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_request_deletion(&self, typed_name: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Takes back a deletion request (online).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_cancel_deletion(&self) -> Result<(), Failure> {
        Ok(self.0.sentinel_cancel_deletion()?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_cancel_deletion(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// What the member asked Vigil to remember in this organization, newest first (offline). Only their own: no one else's is on this device.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_memories(&self) -> Result<Vec<SentinelMemory>, Failure> {
        Ok(self
            .0
            .sentinel_memories()?
            .into_iter()
            .map(sentinel_memory_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_memories(&self) -> Result<Vec<SentinelMemory>, Failure> {
        unsupported_product()
    }

    /// Keeps something for Vigil to remember (offline, queued): a preference, context, decision or exception, about an asset or the whole estate. It shapes Vigil's words; it never suppresses a finding (that is a dismissal or a risk-accept).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_save_memory(&self, m: SentinelMemory) -> Result<String, Failure> {
        Ok(self.0.sentinel_save_memory(&sentinel_memory_in(m))?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_save_memory(&self, m: SentinelMemory) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Forgets a memory (offline, queued).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_delete_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_memory(&id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_delete_memory(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes the member's own account (online, `sentinel-bot`'s `delete-account`), then wipes this device. Their memberships and conversations go with it; each organization's estate stays with the organization. Refused while they are an organization's last owner.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_delete_account(&self) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_account()?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_delete_account(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The organization's estate as this device holds it, as JSON (offline): assets, checks, findings and their history, risk-accepts, watch items, assessments, attestations, posture marks and the probe log. For export.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_export_json(&self) -> Result<String, Failure> {
        Ok(self.0.sentinel_export_json()?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_export_json(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Where Vigil thinks on this device: `dutiva` (the default), `device` or `own`.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_vigil_brain(&self) -> Result<String, Failure> {
        Ok(self.0.sentinel_vigil_brain()?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_vigil_brain(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Chooses where Vigil thinks on this device; never synced. `own` needs the member's model first.
    #[cfg(feature = "sentinel")]
    pub fn set_sentinel_vigil_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_sentinel_vigil_brain(&brain)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_sentinel_vigil_brain(&self, brain: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The member's own model, if set.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_vigil_own_model(&self) -> Result<Option<SentinelOwnModel>, Failure> {
        Ok(self
            .0
            .sentinel_vigil_own_model()?
            .map(sentinel_own_model_out))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_vigil_own_model(&self) -> Result<Option<SentinelOwnModel>, Failure> {
        unsupported_product()
    }

    /// Keeps the member's own model: a private address, or a cloud provider over `https` with their own key (ADR-0024, decision 5). A key typed here is kept in the vault and sent only to that address; changing the address forgets it.
    #[cfg(feature = "sentinel")]
    pub fn set_sentinel_vigil_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_sentinel_vigil_own_model(&url, &model, key)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_sentinel_vigil_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets the member's own model and its key; Vigil goes back to `dutiva` if it was there.
    #[cfg(feature = "sentinel")]
    pub fn clear_sentinel_vigil_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_sentinel_vigil_own_model()?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn clear_sentinel_vigil_own_model(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The models an own address offers (for "Find it for me").
    #[cfg(feature = "sentinel")]
    pub fn sentinel_vigil_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.sentinel_vigil_own_probe(&url, key)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_vigil_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// The member's conversations with Vigil in the active organization, newest first (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_vigil_threads(&self) -> Result<Vec<SentinelVigilThread>, Failure> {
        Ok(self
            .0
            .sentinel_vigil_threads()?
            .into_iter()
            .map(sentinel_vigil_thread_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_vigil_threads(&self) -> Result<Vec<SentinelVigilThread>, Failure> {
        unsupported_product()
    }

    /// A conversation's messages (offline).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_vigil_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<SentinelVigilMessage>, Failure> {
        Ok(self
            .0
            .sentinel_vigil_messages(&thread_id)?
            .into_iter()
            .map(sentinel_vigil_message_out)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_vigil_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<SentinelVigilMessage>, Failure> {
        unsupported_product()
    }

    /// Sends the member's words to Vigil where it thinks: `dutiva` (online, `sentinel-ai`) or `own` (their model, called here). On `device` the app runs the turn ([`Core::sentinel_vigil_local_turn`]). A crisis turn goes nowhere and gets the fixed reply.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_vigil_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<SentinelAttachment>,
    ) -> Result<SentinelVigilReply, Failure> {
        Ok(sentinel_vigil_reply_out(
            self.0.sentinel_vigil_send(
                thread_id.as_deref(),
                &text,
                &lang,
                &files
                    .into_iter()
                    .map(sentinel_attachment_in)
                    .collect::<Vec<_>>(),
            )?,
        ))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_vigil_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<SentinelAttachment>,
    ) -> Result<SentinelVigilReply, Failure> {
        unsupported_product()
    }

    /// The turn for a model on this device: Vigil's rules, the conversation kept here and the member's words; or, for a crisis turn, the fixed reply and nothing to run.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_vigil_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<SentinelAttachment>,
    ) -> Result<SentinelVigilTurn, Failure> {
        Ok(sentinel_vigil_turn_out(
            self.0.sentinel_vigil_local_turn(
                thread_id.as_deref(),
                &text,
                &lang,
                &files
                    .into_iter()
                    .map(sentinel_attachment_in)
                    .collect::<Vec<_>>(),
            )?,
        ))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_vigil_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<SentinelAttachment>,
    ) -> Result<SentinelVigilTurn, Failure> {
        unsupported_product()
    }

    /// Files a reply from this device's model (or the member's own) in the conversation kept here.
    #[cfg(feature = "sentinel")]
    pub fn sentinel_vigil_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<SentinelVigilReply, Failure> {
        Ok(sentinel_vigil_reply_out(
            self.0
                .sentinel_vigil_local_answer(thread_id.as_deref(), &text, &reply, &file_names)?,
        ))
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_vigil_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<SentinelVigilReply, Failure> {
        unsupported_product()
    }

    /// Forgets a conversation kept on this device only.
    #[cfg(feature = "sentinel")]
    pub fn forget_sentinel_vigil_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_sentinel_vigil_thread(&thread_id)?)
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn forget_sentinel_vigil_thread(&self, thread_id: String) -> Result<(), Failure> {
        unsupported_product()
    }
    // ------------------------------------------- Sentinel (ADR-0024) end

    /// Press's door (online): claims any waiting invitation, then reads the
    /// member's organizations. Run after sign-in.
    #[cfg(feature = "press")]
    pub fn press_door(&self) -> Result<PressDoor, Failure> {
        Ok(press_door_out(self.0.press_door()?))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_door(&self) -> Result<PressDoor, Failure> {
        unsupported_product()
    }

    /// Creates the member's organization's desk (self-serve); they own it.
    #[cfg(feature = "press")]
    pub fn press_create_organization(&self, name: String) -> Result<PressDoor, Failure> {
        Ok(press_door_out(self.0.press_create_organization(&name)?))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_create_organization(&self, name: String) -> Result<PressDoor, Failure> {
        unsupported_product()
    }

    /// Leaves the active organization (online); `last_owner` for its only owner.
    #[cfg(feature = "press")]
    pub fn press_leave_organization(&self) -> Result<PressDoor, Failure> {
        Ok(press_door_out(self.0.press_leave_organization()?))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_leave_organization(&self) -> Result<PressDoor, Failure> {
        unsupported_product()
    }

    /// The member's organizations, as last read.
    #[cfg(feature = "press")]
    pub fn press_memberships(&self) -> Result<Vec<PressMembership>, Failure> {
        Ok(self
            .0
            .press_memberships()?
            .into_iter()
            .map(press_membership_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_memberships(&self) -> Result<Vec<PressMembership>, Failure> {
        unsupported_product()
    }

    /// The organization the member works in.
    #[cfg(feature = "press")]
    pub fn press_active_membership(&self) -> Result<Option<PressMembership>, Failure> {
        Ok(self.0.press_active_membership()?.map(press_membership_out))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_active_membership(&self) -> Result<Option<PressMembership>, Failure> {
        unsupported_product()
    }

    /// Works in another of the member's organizations.
    #[cfg(feature = "press")]
    pub fn set_press_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_press_active_organization(&organization_id)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_press_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The desk's campaigns (offline).
    #[cfg(feature = "press")]
    pub fn press_campaigns(&self) -> Result<Vec<PressCampaign>, Failure> {
        Ok(self
            .0
            .press_campaigns()?
            .into_iter()
            .map(press_campaign_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_campaigns(&self) -> Result<Vec<PressCampaign>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_campaign(&self, campaign: PressCampaign) -> Result<String, Failure> {
        Ok(self.0.press_save_campaign(&press_campaign_in(campaign))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_campaign(&self, campaign: PressCampaign) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's content (offline).
    #[cfg(feature = "press")]
    pub fn press_content(&self) -> Result<Vec<PressContent>, Failure> {
        Ok(self
            .0
            .press_content()?
            .into_iter()
            .map(press_content_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_content(&self) -> Result<Vec<PressContent>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_content(&self, content: PressContent) -> Result<String, Failure> {
        Ok(self.0.press_save_content(&press_content_in(content))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_content(&self, content: PressContent) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's releases (offline).
    #[cfg(feature = "press")]
    pub fn press_releases(&self) -> Result<Vec<PressRelease>, Failure> {
        Ok(self
            .0
            .press_releases()?
            .into_iter()
            .map(press_release_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_releases(&self) -> Result<Vec<PressRelease>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_release(&self, release: PressRelease) -> Result<String, Failure> {
        Ok(self.0.press_save_release(&press_release_in(release))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_release(&self, release: PressRelease) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's outlets (offline).
    #[cfg(feature = "press")]
    pub fn press_outlets(&self) -> Result<Vec<PressOutlet>, Failure> {
        Ok(self
            .0
            .press_outlets()?
            .into_iter()
            .map(press_outlet_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_outlets(&self) -> Result<Vec<PressOutlet>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_outlet(&self, outlet: PressOutlet) -> Result<String, Failure> {
        Ok(self.0.press_save_outlet(&press_outlet_in(outlet))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_outlet(&self, outlet: PressOutlet) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's contacts (offline).
    #[cfg(feature = "press")]
    pub fn press_contacts(&self) -> Result<Vec<PressContact>, Failure> {
        Ok(self
            .0
            .press_contacts()?
            .into_iter()
            .map(press_contact_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_contacts(&self) -> Result<Vec<PressContact>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_contact(&self, contact: PressContact) -> Result<String, Failure> {
        Ok(self.0.press_save_contact(&press_contact_in(contact))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_contact(&self, contact: PressContact) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's pitches (offline).
    #[cfg(feature = "press")]
    pub fn press_pitches(&self) -> Result<Vec<PressPitch>, Failure> {
        Ok(self
            .0
            .press_pitches()?
            .into_iter()
            .map(press_pitch_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_pitches(&self) -> Result<Vec<PressPitch>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_pitch(&self, pitch: PressPitch) -> Result<String, Failure> {
        Ok(self.0.press_save_pitch(&press_pitch_in(pitch))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_pitch(&self, pitch: PressPitch) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's mentions (offline).
    #[cfg(feature = "press")]
    pub fn press_mentions(&self) -> Result<Vec<PressMention>, Failure> {
        Ok(self
            .0
            .press_mentions()?
            .into_iter()
            .map(press_mention_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_mentions(&self) -> Result<Vec<PressMention>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_mention(&self, mention: PressMention) -> Result<String, Failure> {
        Ok(self.0.press_save_mention(&press_mention_in(mention))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_mention(&self, mention: PressMention) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Publishes a release to the newsroom: the human act.
    #[cfg(feature = "press")]
    pub fn press_publish_release(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.press_publish_release(&id)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_publish_release(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Takes a release back out of the newsroom.
    #[cfg(feature = "press")]
    pub fn press_unpublish_release(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.press_unpublish_release(&id)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_unpublish_release(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The `mailto:` that hands a pitch to the member's own mail.
    #[cfg(feature = "press")]
    pub fn press_pitch_mailto(&self, id: String, lang: String) -> Result<String, Failure> {
        Ok(self.0.press_pitch_mailto(&id, &lang)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_pitch_mailto(&self, id: String, lang: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Marks a pitch sent, as the human says it was.
    #[cfg(feature = "press")]
    pub fn press_mark_pitch_sent(&self, id: String, at: Option<String>) -> Result<(), Failure> {
        Ok(self.0.press_mark_pitch_sent(&id, at)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_mark_pitch_sent(&self, id: String, at: Option<String>) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Records what came of a sent pitch.
    #[cfg(feature = "press")]
    pub fn press_pitch_outcome(
        &self,
        id: String,
        outcome: String,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self.0.press_pitch_outcome(&id, &outcome, &note)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_pitch_outcome(
        &self,
        id: String,
        outcome: String,
        note: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The editorial calendar between two days (offline).
    #[cfg(feature = "press")]
    pub fn press_calendar(
        &self,
        from: String,
        to: String,
        lang: String,
    ) -> Result<Vec<PressCalendarItem>, Failure> {
        Ok(self
            .0
            .press_calendar(&from, &to, &lang)?
            .into_iter()
            .map(press_calendar_item_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_calendar(
        &self,
        from: String,
        to: String,
        lang: String,
    ) -> Result<Vec<PressCalendarItem>, Failure> {
        unsupported_product()
    }

    /// The Desk's counts as of `today` (offline).
    #[cfg(feature = "press")]
    pub fn press_desk_counts(&self, today: String) -> Result<PressDeskCounts, Failure> {
        Ok(press_desk_counts_out(self.0.press_desk_counts(&today)?))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_desk_counts(&self, today: String) -> Result<PressDeskCounts, Failure> {
        unsupported_product()
    }

    /// The desk's lists (offline).
    #[cfg(feature = "press")]
    pub fn press_lists(&self) -> Result<Vec<PressList>, Failure> {
        Ok(self
            .0
            .press_lists()?
            .into_iter()
            .map(press_list_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_lists(&self) -> Result<Vec<PressList>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_list(&self, list: PressList) -> Result<String, Failure> {
        Ok(self.0.press_save_list(&press_list_in(list))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_list(&self, list: PressList) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's keywords (offline).
    #[cfg(feature = "press")]
    pub fn press_keywords(&self) -> Result<Vec<PressKeyword>, Failure> {
        Ok(self
            .0
            .press_keywords()?
            .into_iter()
            .map(press_keyword_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_keywords(&self) -> Result<Vec<PressKeyword>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_keyword(&self, keyword: PressKeyword) -> Result<String, Failure> {
        Ok(self.0.press_save_keyword(&press_keyword_in(keyword))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_keyword(&self, keyword: PressKeyword) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's geo prompts (offline).
    #[cfg(feature = "press")]
    pub fn press_geo_prompts(&self) -> Result<Vec<PressGeoPrompt>, Failure> {
        Ok(self
            .0
            .press_geo_prompts()?
            .into_iter()
            .map(press_geo_prompt_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_geo_prompts(&self) -> Result<Vec<PressGeoPrompt>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_geo_prompt(&self, geo_prompt: PressGeoPrompt) -> Result<String, Failure> {
        Ok(self
            .0
            .press_save_geo_prompt(&press_geo_prompt_in(geo_prompt))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_geo_prompt(&self, geo_prompt: PressGeoPrompt) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's feeds (offline).
    #[cfg(feature = "press")]
    pub fn press_feeds(&self) -> Result<Vec<PressFeed>, Failure> {
        Ok(self
            .0
            .press_feeds()?
            .into_iter()
            .map(press_feed_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_feeds(&self) -> Result<Vec<PressFeed>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_feed(&self, feed: PressFeed) -> Result<String, Failure> {
        Ok(self.0.press_save_feed(&press_feed_in(feed))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_feed(&self, feed: PressFeed) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's briefs (offline).
    #[cfg(feature = "press")]
    pub fn press_briefs(&self) -> Result<Vec<PressBrief>, Failure> {
        Ok(self
            .0
            .press_briefs()?
            .into_iter()
            .map(press_brief_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_briefs(&self) -> Result<Vec<PressBrief>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_brief(&self, brief: PressBrief) -> Result<String, Failure> {
        Ok(self.0.press_save_brief(&press_brief_in(brief))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_brief(&self, brief: PressBrief) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The desk's assets (offline).
    #[cfg(feature = "press")]
    pub fn press_assets(&self) -> Result<Vec<PressAsset>, Failure> {
        Ok(self
            .0
            .press_assets()?
            .into_iter()
            .map(press_asset_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_assets(&self) -> Result<Vec<PressAsset>, Failure> {
        unsupported_product()
    }

    /// Saves one (offline, queued); its id.
    #[cfg(feature = "press")]
    pub fn press_save_asset(&self, asset: PressAsset) -> Result<String, Failure> {
        Ok(self.0.press_save_asset(&press_asset_in(asset))?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_save_asset(&self, asset: PressAsset) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Who is on a list (offline).
    #[cfg(feature = "press")]
    pub fn press_list_members(&self, list_id: String) -> Result<Vec<PressListMember>, Failure> {
        Ok(self
            .0
            .press_list_members(&list_id)?
            .into_iter()
            .map(press_list_member_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_list_members(&self, list_id: String) -> Result<Vec<PressListMember>, Failure> {
        unsupported_product()
    }

    /// Puts a contact on a list, once (offline, queued).
    #[cfg(feature = "press")]
    pub fn press_add_to_list(
        &self,
        list_id: String,
        contact_id: String,
    ) -> Result<String, Failure> {
        Ok(self.0.press_add_to_list(&list_id, &contact_id)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_add_to_list(
        &self,
        list_id: String,
        contact_id: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Records a human's check of a keyword's rank (none: not in the first hundred).
    #[cfg(feature = "press")]
    pub fn press_check_keyword(&self, id: String, position: Option<u8>) -> Result<(), Failure> {
        Ok(self.0.press_check_keyword(&id, position)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_check_keyword(&self, id: String, position: Option<u8>) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Records a person's spot-check of an AI-answer prompt.
    #[cfg(feature = "press")]
    pub fn press_check_geo_prompt(
        &self,
        id: String,
        result: String,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self.0.press_check_geo_prompt(&id, &result, &note)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_check_geo_prompt(
        &self,
        id: String,
        result: String,
        note: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Shows a press-kit asset in the public newsroom, or takes it out: the human act.
    #[cfg(feature = "press")]
    pub fn press_set_asset_visible(&self, id: String, visible: bool) -> Result<(), Failure> {
        Ok(self.0.press_set_asset_visible(&id, visible)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_set_asset_visible(&self, id: String, visible: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes a record (offline, queued); what went out is kept.
    #[cfg(feature = "press")]
    pub fn press_delete_record(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.press_delete_record(&kind, &id)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_delete_record(&self, kind: String, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The review queue's pending proposals, as last synced (offline).
    #[cfg(feature = "press")]
    pub fn press_suggestions(&self) -> Result<Vec<PressSuggestion>, Failure> {
        Ok(self
            .0
            .press_suggestions()?
            .into_iter()
            .map(press_suggestion_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_suggestions(&self) -> Result<Vec<PressSuggestion>, Failure> {
        unsupported_product()
    }

    /// The sweep's latest runs, as last synced (offline).
    #[cfg(feature = "press")]
    pub fn press_desk_runs(&self) -> Result<Vec<PressDeskRun>, Failure> {
        Ok(self
            .0
            .press_desk_runs()?
            .into_iter()
            .map(press_desk_run_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_desk_runs(&self) -> Result<Vec<PressDeskRun>, Failure> {
        unsupported_product()
    }

    /// The month's report (`YYYY-MM`), from stored rows, as of the reader's `today`.
    #[cfg(feature = "press")]
    pub fn press_report(&self, month: String, today: String) -> Result<PressReport, Failure> {
        Ok(press_report_out(self.0.press_report(&month, &today)?))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_report(&self, month: String, today: String) -> Result<PressReport, Failure> {
        unsupported_product()
    }

    /// The public newsroom's address in `lang`, or a release's there (none
    /// for a release not in the newsroom).
    #[cfg(feature = "press")]
    pub fn press_newsroom_url(
        &self,
        lang: String,
        release_id: Option<String>,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.press_newsroom_url(&lang, release_id.as_deref())?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_newsroom_url(
        &self,
        lang: String,
        release_id: Option<String>,
    ) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// The newsroom's contact email, as last read; empty when none.
    #[cfg(feature = "press")]
    pub fn press_newsroom_email(&self) -> Result<String, Failure> {
        Ok(self.0.press_newsroom_email()?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_newsroom_email(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Sets the newsroom's contact email (online; owners and admins).
    #[cfg(feature = "press")]
    pub fn press_set_newsroom_email(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.press_set_newsroom_email(&email)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_set_newsroom_email(&self, email: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Where Paige thinks on this device: `dutiva`, `device` or `own`.
    #[cfg(feature = "press")]
    pub fn press_paige_brain(&self) -> Result<String, Failure> {
        Ok(self.0.press_paige_brain()?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_paige_brain(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Chooses where Paige thinks on this device; never synced.
    #[cfg(feature = "press")]
    pub fn set_press_paige_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_press_paige_brain(&brain)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_press_paige_brain(&self, brain: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The member's own model for Paige, if set.
    #[cfg(feature = "press")]
    pub fn press_paige_own_model(&self) -> Result<Option<PressOwnModel>, Failure> {
        Ok(self.0.press_paige_own_model()?.map(press_own_model_out))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_paige_own_model(&self) -> Result<Option<PressOwnModel>, Failure> {
        unsupported_product()
    }

    /// Keeps the member's own model (its key, if typed, stays in the vault).
    #[cfg(feature = "press")]
    pub fn set_press_paige_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_press_paige_own_model(&url, &model, key)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_press_paige_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets the member's own model and its key.
    #[cfg(feature = "press")]
    pub fn clear_press_paige_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_press_paige_own_model()?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn clear_press_paige_own_model(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The models an own address offers ("Find it for me").
    #[cfg(feature = "press")]
    pub fn press_paige_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.press_paige_own_probe(&url, key)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_paige_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// The member's conversations with Paige, newest first (offline).
    #[cfg(feature = "press")]
    pub fn press_paige_threads(&self) -> Result<Vec<PressPaigeThread>, Failure> {
        Ok(self
            .0
            .press_paige_threads()?
            .into_iter()
            .map(press_paige_thread_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_paige_threads(&self) -> Result<Vec<PressPaigeThread>, Failure> {
        unsupported_product()
    }

    /// A conversation's messages (offline).
    #[cfg(feature = "press")]
    pub fn press_paige_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<PressPaigeMessage>, Failure> {
        Ok(self
            .0
            .press_paige_messages(&thread_id)?
            .into_iter()
            .map(press_paige_message_out)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_paige_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<PressPaigeMessage>, Failure> {
        unsupported_product()
    }

    /// Sends the member's words to Paige where she thinks (`dutiva` or `own`).
    #[cfg(feature = "press")]
    pub fn press_paige_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<PressAttachment>,
    ) -> Result<PressPaigeReply, Failure> {
        Ok(press_paige_reply_out(self.0.press_paige_send(
            thread_id.as_deref(),
            &text,
            &lang,
            &attachments_in(files),
        )?))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_paige_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<PressAttachment>,
    ) -> Result<PressPaigeReply, Failure> {
        unsupported_product()
    }

    /// The turn for a model on this device (or the fixed reply for a crisis turn).
    #[cfg(feature = "press")]
    pub fn press_paige_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<PressAttachment>,
    ) -> Result<PressPaigeTurn, Failure> {
        Ok(press_paige_turn_out(self.0.press_paige_local_turn(
            thread_id.as_deref(),
            &text,
            &lang,
            &attachments_in(files),
        )?))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_paige_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<PressAttachment>,
    ) -> Result<PressPaigeTurn, Failure> {
        unsupported_product()
    }

    /// Files a reply from this device's model in the conversation kept here.
    #[cfg(feature = "press")]
    pub fn press_paige_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<PressPaigeReply, Failure> {
        Ok(press_paige_reply_out(self.0.press_paige_local_answer(
            thread_id.as_deref(),
            &text,
            &reply,
            &file_names,
        )?))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_paige_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<PressPaigeReply, Failure> {
        unsupported_product()
    }

    /// Forgets a conversation kept on this device only.
    #[cfg(feature = "press")]
    pub fn forget_press_paige_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_press_paige_thread(&thread_id)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn forget_press_paige_thread(&self, thread_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Undoes what Paige did in an assistant turn, while the server can (online).
    #[cfg(feature = "press")]
    pub fn press_paige_undo(&self, thread_id: String, message_id: String) -> Result<(), Failure> {
        Ok(self.0.press_paige_undo(&thread_id, &message_id)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_paige_undo(&self, thread_id: String, message_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Accepts or dismisses a review-queue proposal (online); a release for the
    /// newsroom comes back by id, for the person's own publish.
    #[cfg(feature = "press")]
    pub fn press_resolve_suggestion(
        &self,
        id: String,
        accept: bool,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.press_resolve_suggestion(&id, accept)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_resolve_suggestion(
        &self,
        id: String,
        accept: bool,
    ) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// Asks the sweep to run now: `sync-feeds` or `check-prompts` (online).
    #[cfg(feature = "press")]
    pub fn press_run_sweep(&self, what: String) -> Result<(), Failure> {
        Ok(self.0.press_run_sweep(&what)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_run_sweep(&self, what: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// What a pasted link says about itself (online; no model).
    #[cfg(feature = "press")]
    pub fn press_fetch_meta(&self, url: String) -> Result<PressLinkMeta, Failure> {
        let x = self.0.press_fetch_meta(&url)?;
        Ok(PressLinkMeta {
            title: x.title,
            source: x.source,
            published_at: x.published_at,
            url: x.url,
        })
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_fetch_meta(&self, url: String) -> Result<PressLinkMeta, Failure> {
        unsupported_product()
    }

    /// A content draft in both languages (online); it fills the form only.
    #[cfg(feature = "press")]
    pub fn press_draft_content(
        &self,
        kind: String,
        channel: String,
        title: String,
        notes: String,
    ) -> Result<PressDraft, Failure> {
        Ok(press_draft_out(
            self.0
                .press_draft_content(&kind, &channel, &title, &notes)?,
        ))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_draft_content(
        &self,
        kind: String,
        channel: String,
        title: String,
        notes: String,
    ) -> Result<PressDraft, Failure> {
        unsupported_product()
    }

    /// A release draft in both languages (online); it fills the form only.
    #[cfg(feature = "press")]
    pub fn press_write_release(&self, angle: String, facts: String) -> Result<PressDraft, Failure> {
        Ok(press_draft_out(self.0.press_write_release(&angle, &facts)?))
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_write_release(&self, angle: String, facts: String) -> Result<PressDraft, Failure> {
        unsupported_product()
    }

    /// The machine's tone for a headline: a suggestion, never the person's mark.
    #[cfg(feature = "press")]
    pub fn press_suggest_tone(
        &self,
        title: String,
        source: String,
        mention_id: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .press_suggest_tone(&title, &source, mention_id.as_deref())?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_suggest_tone(
        &self,
        title: String,
        source: String,
        mention_id: Option<String>,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The month's opening paragraph over the core's own numbers (online).
    #[cfg(feature = "press")]
    pub fn press_month_summary(
        &self,
        month: String,
        today: String,
        lang: String,
    ) -> Result<String, Failure> {
        Ok(self.0.press_month_summary(&month, &today, &lang)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_month_summary(
        &self,
        month: String,
        today: String,
        lang: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Asks Paige for a pitch to a contact, for the review queue (online).
    #[cfg(feature = "press")]
    pub fn press_propose_pitch(
        &self,
        contact_id: String,
        angle: String,
        lang: String,
    ) -> Result<(), Failure> {
        Ok(self.0.press_propose_pitch(&contact_id, &angle, &lang)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_propose_pitch(
        &self,
        contact_id: String,
        angle: String,
        lang: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Asks Paige which contacts suit a story, for the review queue (online).
    #[cfg(feature = "press")]
    pub fn press_propose_media_list(
        &self,
        story: String,
        list_id: Option<String>,
        list_name: String,
        lang: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .press_propose_media_list(&story, list_id.as_deref(), &list_name, &lang)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_propose_media_list(
        &self,
        story: String,
        list_id: Option<String>,
        list_name: String,
        lang: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Asks Paige for a brief (`interview_prep` or `crisis`), for the review queue (online).
    #[cfg(feature = "press")]
    pub fn press_propose_brief(
        &self,
        kind: String,
        subject: String,
        contact_id: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .press_propose_brief(&kind, &subject, contact_id.as_deref())?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_propose_brief(
        &self,
        kind: String,
        subject: String,
        contact_id: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Asks Paige for prompts worth tracking, for the review queue (online).
    #[cfg(feature = "press")]
    pub fn press_propose_prompts(&self, lang: String) -> Result<(), Failure> {
        Ok(self.0.press_propose_prompts(&lang)?)
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_propose_prompts(&self, lang: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Dutiva Careers' core (ADR-0026): a candidate's own profile, résumé
    /// and applications and the public board, on HR's project. A database
    /// file and key of its own, never the HR app's.
    #[cfg(feature = "careers")]
    pub fn open_careers(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::Core::open_careers(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(DutivaCore)
            .map_err(Into::into)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn open_careers(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        unsupported_product()
    }

    /// The candidate's profile (offline); none before they make one.
    #[cfg(feature = "careers")]
    pub fn careers_profile(&self) -> Result<Option<CareersProfile>, Failure> {
        Ok(self.0.careers_profile()?.map(careers_profile_out))
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_profile(&self) -> Result<Option<CareersProfile>, Failure> {
        unsupported_product()
    }

    /// Saves the candidate's profile, queued; its id.
    #[cfg(feature = "careers")]
    pub fn careers_save_profile(&self, profile: CareersProfile) -> Result<String, Failure> {
        Ok(self.0.careers_save_profile(careers_profile_in(profile))?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_save_profile(&self, profile: CareersProfile) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The board for a filter, open on `today` (`YYYY-MM-DD`), offline.
    #[cfg(feature = "careers")]
    pub fn careers_board(
        &self,
        filter: CareersBoardFilter,
        today: String,
    ) -> Result<Vec<CareersPosting>, Failure> {
        Ok(self
            .0
            .careers_board(&careers_filter_in(filter), &today)?
            .into_iter()
            .map(careers_posting_out)
            .collect())
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_board(
        &self,
        filter: CareersBoardFilter,
        today: String,
    ) -> Result<Vec<CareersPosting>, Failure> {
        unsupported_product()
    }

    /// The board's filter choices, from the postings open on `today`.
    #[cfg(feature = "careers")]
    pub fn careers_board_facets(&self, today: String) -> Result<CareersFacets, Failure> {
        Ok(careers_facets_out(self.0.careers_board_facets(&today)?))
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_board_facets(&self, today: String) -> Result<CareersFacets, Failure> {
        unsupported_product()
    }

    /// One posting as last read; none once it has left the board.
    #[cfg(feature = "careers")]
    pub fn careers_posting(&self, id: String) -> Result<Option<CareersPosting>, Failure> {
        Ok(self.0.careers_posting(&id)?.map(careers_posting_out))
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_posting(&self, id: String) -> Result<Option<CareersPosting>, Failure> {
        unsupported_product()
    }

    /// The candidate's applications, newest first (offline).
    #[cfg(feature = "careers")]
    pub fn careers_applications(&self) -> Result<Vec<CareersApplication>, Failure> {
        Ok(self
            .0
            .careers_applications()?
            .into_iter()
            .map(careers_application_out)
            .collect())
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_applications(&self) -> Result<Vec<CareersApplication>, Failure> {
        unsupported_product()
    }

    /// Applies to a posting open on `today`, queued; an empty `resume`
    /// sends the profile's. The application's id.
    #[cfg(feature = "careers")]
    pub fn careers_apply(
        &self,
        posting_id: String,
        cover_letter: Option<String>,
        resume: String,
        today: String,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .careers_apply(&posting_id, cover_letter, &resume, &today)?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_apply(
        &self,
        posting_id: String,
        cover_letter: Option<String>,
        resume: String,
        today: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Everything the candidate has here, as one JSON file (offline).
    #[cfg(feature = "careers")]
    pub fn careers_export(&self) -> Result<String, Failure> {
        Ok(self.0.careers_export()?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_export(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Deletes the candidate's profile and its applications (online).
    #[cfg(feature = "careers")]
    pub fn careers_delete_profile(&self) -> Result<(), Failure> {
        Ok(self.0.careers_delete_profile()?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_delete_profile(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The job-search agent's settings, as last read.
    #[cfg(feature = "careers")]
    pub fn careers_agent_settings(&self) -> Result<CareersAgentSettings, Failure> {
        Ok(careers_agent_out(self.0.careers_agent_settings()?))
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_agent_settings(&self) -> Result<CareersAgentSettings, Failure> {
        unsupported_product()
    }

    /// Saves the agent's settings, queued.
    #[cfg(feature = "careers")]
    pub fn careers_save_agent_settings(
        &self,
        settings: CareersAgentSettings,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .careers_save_agent_settings(&careers_agent_in(settings))?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_save_agent_settings(
        &self,
        settings: CareersAgentSettings,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The candidate agrees, in the consent wording of `version`, to
    /// applications sent on their behalf, up to `daily_cap` a day.
    #[cfg(feature = "careers")]
    pub fn careers_consent_auto_submit(
        &self,
        version: String,
        daily_cap: u32,
    ) -> Result<(), Failure> {
        Ok(self.0.careers_consent_auto_submit(&version, daily_cap)?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_consent_auto_submit(
        &self,
        version: String,
        daily_cap: u32,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Withdraws that consent: back to review.
    #[cfg(feature = "careers")]
    pub fn careers_withdraw_auto_submit(&self) -> Result<(), Failure> {
        Ok(self.0.careers_withdraw_auto_submit()?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_withdraw_auto_submit(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The packages the agent prepared, newest first.
    #[cfg(feature = "careers")]
    pub fn careers_agent_applications(&self) -> Result<Vec<CareersAgentApplication>, Failure> {
        Ok(self
            .0
            .careers_agent_applications()?
            .into_iter()
            .map(careers_package_out)
            .collect())
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_agent_applications(&self) -> Result<Vec<CareersAgentApplication>, Failure> {
        unsupported_product()
    }

    /// Skips a package still waiting, queued.
    #[cfg(feature = "careers")]
    pub fn careers_agent_skip(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.careers_agent_skip(&id)?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_agent_skip(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Asks the agent to search now (online).
    #[cfg(feature = "careers")]
    pub fn careers_agent_scan(&self) -> Result<CareersAgentScan, Failure> {
        Ok(careers_scan_out(self.0.careers_agent_scan()?))
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_agent_scan(&self) -> Result<CareersAgentScan, Failure> {
        unsupported_product()
    }

    /// Approves a package waiting for review (online); its new status.
    #[cfg(feature = "careers")]
    pub fn careers_agent_submit(&self, id: String) -> Result<String, Failure> {
        Ok(self.0.careers_agent_submit(&id)?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_agent_submit(&self, id: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// One of the four tools on Dutiva's server (online).
    #[cfg(feature = "careers")]
    pub fn careers_tool(
        &self,
        tool: String,
        job_title: String,
        job_description: String,
        requirements: Vec<String>,
        resume: String,
    ) -> Result<CareersToolResult, Failure> {
        Ok(careers_tool_out(self.0.careers_tool(
            &tool,
            &job_title,
            &job_description,
            &requirements,
            &resume,
        )?))
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_tool(
        &self,
        tool: String,
        job_title: String,
        job_description: String,
        requirements: Vec<String>,
        resume: String,
    ) -> Result<CareersToolResult, Failure> {
        unsupported_product()
    }

    /// Where Claire thinks: `dutiva`, `device` or `own`.
    #[cfg(feature = "careers")]
    pub fn careers_claire_brain(&self) -> Result<String, Failure> {
        Ok(self.0.careers_claire_brain()?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_claire_brain(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Chooses where Claire thinks.
    #[cfg(feature = "careers")]
    pub fn set_careers_claire_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_careers_claire_brain(&brain)?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_careers_claire_brain(&self, brain: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Whether a local model may read the candidate's profile.
    #[cfg(feature = "careers")]
    pub fn careers_claire_shares_profile(&self) -> Result<bool, Failure> {
        Ok(self.0.careers_claire_shares_profile()?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_claire_shares_profile(&self) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// Turns sharing the profile with a local model on or off.
    #[cfg(feature = "careers")]
    pub fn set_careers_claire_shares_profile(&self, on: bool) -> Result<(), Failure> {
        Ok(self.0.set_careers_claire_shares_profile(on)?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_careers_claire_shares_profile(&self, on: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The candidate's own model, if one is kept.
    #[cfg(feature = "careers")]
    pub fn careers_claire_own_model(&self) -> Result<Option<CareersOwnModel>, Failure> {
        Ok(self.0.careers_claire_own_model()?.map(careers_own_out))
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_claire_own_model(&self) -> Result<Option<CareersOwnModel>, Failure> {
        unsupported_product()
    }

    /// Keeps the candidate's own model and, if given, their key.
    #[cfg(feature = "careers")]
    pub fn set_careers_claire_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_careers_claire_own_model(&url, &model, key)?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_careers_claire_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets the candidate's own model and its key.
    #[cfg(feature = "careers")]
    pub fn clear_careers_claire_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_careers_claire_own_model()?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn clear_careers_claire_own_model(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The models an address serves.
    #[cfg(feature = "careers")]
    pub fn careers_claire_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.careers_claire_own_probe(&url, key)?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_claire_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// Claire's conversations, newest first.
    #[cfg(feature = "careers")]
    pub fn careers_claire_threads(&self) -> Result<Vec<CareersClaireThread>, Failure> {
        Ok(self
            .0
            .careers_claire_threads()?
            .into_iter()
            .map(careers_thread_out)
            .collect())
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_claire_threads(&self) -> Result<Vec<CareersClaireThread>, Failure> {
        unsupported_product()
    }

    /// One conversation's messages, oldest first.
    #[cfg(feature = "careers")]
    pub fn careers_claire_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<CareersClaireMessage>, Failure> {
        Ok(self
            .0
            .careers_claire_messages(&thread_id)?
            .into_iter()
            .map(careers_message_out)
            .collect())
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_claire_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<CareersClaireMessage>, Failure> {
        unsupported_product()
    }

    /// Reads Claire's conversations on Dutiva's server again (online).
    #[cfg(feature = "careers")]
    pub fn careers_claire_refresh(&self) -> Result<(), Failure> {
        Ok(self.0.careers_claire_refresh()?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_claire_refresh(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Sends the candidate's words to Claire; a crisis turn goes nowhere.
    #[cfg(feature = "careers")]
    pub fn careers_claire_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<CareersClaireReply, Failure> {
        Ok(careers_reply_out(self.0.careers_claire_send(
            thread_id.as_deref(),
            &text,
            &lang,
        )?))
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_claire_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<CareersClaireReply, Failure> {
        unsupported_product()
    }

    /// A turn for a model on this device; a crisis turn has no lines.
    #[cfg(feature = "careers")]
    pub fn careers_claire_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<CareersClaireTurn, Failure> {
        Ok(careers_turn_out(self.0.careers_claire_local_turn(
            thread_id.as_deref(),
            &text,
            &lang,
        )?))
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_claire_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<CareersClaireTurn, Failure> {
        unsupported_product()
    }

    /// Files a device model's reply, kept on this device only.
    #[cfg(feature = "careers")]
    pub fn careers_claire_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
    ) -> Result<CareersClaireReply, Failure> {
        Ok(careers_reply_out(self.0.careers_claire_local_answer(
            thread_id.as_deref(),
            &text,
            &reply,
        )?))
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_claire_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
    ) -> Result<CareersClaireReply, Failure> {
        unsupported_product()
    }

    /// Forgets one conversation kept on this device.
    #[cfg(feature = "careers")]
    pub fn forget_careers_claire_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_careers_claire_thread(&thread_id)?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn forget_careers_claire_thread(&self, thread_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Withdraws one of the candidate's applications, queued.
    #[cfg(feature = "careers")]
    pub fn careers_withdraw(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.careers_withdraw(&id)?)
    }

    #[cfg(not(feature = "careers"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn careers_withdraw(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// HR's door (online): claims any waiting invitation, then reads the
    /// member's organizations. Run after sign-in.
    #[cfg(feature = "hr")]
    pub fn hr_door(&self) -> Result<HrDoor, Failure> {
        Ok(hr_door(self.0.hr_door()?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_door(&self) -> Result<HrDoor, Failure> {
        unsupported_product()
    }

    /// Creates the member's organization (self-serve) and lets them in.
    /// `Rejected("waitlist")` or `Rejected("capacity_reached")` when the
    /// platform is full.
    #[cfg(feature = "hr")]
    pub fn hr_create_organization(
        &self,
        name: String,
        legal_name: Option<String>,
    ) -> Result<HrDoor, Failure> {
        Ok(hr_door(self.0.hr_create_organization(&name, legal_name)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_create_organization(
        &self,
        name: String,
        legal_name: Option<String>,
    ) -> Result<HrDoor, Failure> {
        unsupported_product()
    }

    /// Asks to delete the active organization (online; its owner only),
    /// typing its name. It closes to every member at once and is purged in
    /// 30 days unless an owner keeps it; the door as it now stands.
    #[cfg(feature = "hr")]
    pub fn hr_close_organization(&self, confirm_name: String) -> Result<HrDoor, Failure> {
        Ok(hr_door(self.0.hr_close_organization(&confirm_name)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_close_organization(&self, confirm_name: String) -> Result<HrDoor, Failure> {
        unsupported_product()
    }

    /// The organizations the signed-in person owns and asked to delete.
    #[cfg(feature = "hr")]
    pub fn hr_closing_organizations(&self) -> Result<Vec<HrClosingOrganization>, Failure> {
        Ok(self
            .0
            .hr_closing_organizations()?
            .into_iter()
            .map(hr_closing_organization_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_closing_organizations(&self) -> Result<Vec<HrClosingOrganization>, Failure> {
        unsupported_product()
    }

    /// Keeps an organization its owner asked to delete, before its purge.
    #[cfg(feature = "hr")]
    pub fn hr_keep_organization(&self, organization_id: String) -> Result<HrDoor, Failure> {
        Ok(hr_door(self.0.hr_keep_organization(&organization_id)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_keep_organization(&self, organization_id: String) -> Result<HrDoor, Failure> {
        unsupported_product()
    }

    /// Leaves the active organization (online); the door as it now stands.
    /// `InvalidHr("last_owner")` for its only owner.
    #[cfg(feature = "hr")]
    pub fn hr_leave_organization(&self) -> Result<HrDoor, Failure> {
        Ok(hr_door(self.0.hr_leave_organization()?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_leave_organization(&self) -> Result<HrDoor, Failure> {
        unsupported_product()
    }

    /// The open cases' and tasks' due dates, soonest first (offline).
    #[cfg(feature = "hr")]
    pub fn hr_deadlines(&self) -> Result<Vec<HrDeadline>, Failure> {
        Ok(self
            .0
            .hr_deadlines()?
            .into_iter()
            .map(hr_deadline_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_deadlines(&self) -> Result<Vec<HrDeadline>, Failure> {
        unsupported_product()
    }

    /// The member's organizations, as last read.
    #[cfg(feature = "hr")]
    pub fn hr_memberships(&self) -> Result<Vec<HrMembership>, Failure> {
        Ok(self
            .0
            .hr_memberships()?
            .into_iter()
            .map(hr_membership)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_memberships(&self) -> Result<Vec<HrMembership>, Failure> {
        unsupported_product()
    }

    /// The organization the member is working in.
    #[cfg(feature = "hr")]
    pub fn hr_active_membership(&self) -> Result<Option<HrMembership>, Failure> {
        Ok(self.0.hr_active_membership()?.map(hr_membership))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_active_membership(&self) -> Result<Option<HrMembership>, Failure> {
        unsupported_product()
    }

    /// Works in another of the member's organizations.
    #[cfg(feature = "hr")]
    pub fn set_hr_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_hr_active_organization(&organization_id)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_hr_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The team, by name.
    #[cfg(feature = "hr")]
    pub fn hr_people(&self) -> Result<Vec<HrPerson>, Failure> {
        Ok(self.0.hr_people()?.into_iter().map(hr_person_out).collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_people(&self) -> Result<Vec<HrPerson>, Failure> {
        unsupported_product()
    }

    /// Who may manage a person (empty id for someone new), by name.
    #[cfg(feature = "hr")]
    pub fn hr_manager_choices(&self, person_id: String) -> Result<Vec<HrPerson>, Failure> {
        Ok(self
            .0
            .hr_manager_choices(&person_id)?
            .into_iter()
            .map(hr_person_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_manager_choices(&self, person_id: String) -> Result<Vec<HrPerson>, Failure> {
        unsupported_product()
    }

    /// Adds (empty id) or changes a person; returns the id.
    #[cfg(feature = "hr")]
    pub fn hr_save_person(&self, person: HrPerson) -> Result<String, Failure> {
        Ok(self.0.hr_save_person(hr_person_in(person))?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_save_person(&self, person: HrPerson) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The cases: open ones first, resolved at the end.
    #[cfg(feature = "hr")]
    pub fn hr_cases(&self) -> Result<Vec<HrCase>, Failure> {
        Ok(self.0.hr_cases()?.into_iter().map(hr_case_out).collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_cases(&self) -> Result<Vec<HrCase>, Failure> {
        unsupported_product()
    }

    /// Opens (empty id) or changes a case; returns the id.
    #[cfg(feature = "hr")]
    pub fn hr_save_case(&self, case: HrCase) -> Result<String, Failure> {
        Ok(self.0.hr_save_case(hr_case_in(case))?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_save_case(&self, case: HrCase) -> Result<String, Failure> {
        unsupported_product()
    }

    /// A case's notes, oldest first.
    #[cfg(feature = "hr")]
    pub fn hr_case_notes(&self, case_id: String) -> Result<Vec<HrCaseNote>, Failure> {
        Ok(self
            .0
            .hr_case_notes(&case_id)?
            .into_iter()
            .map(hr_note_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_case_notes(&self, case_id: String) -> Result<Vec<HrCaseNote>, Failure> {
        unsupported_product()
    }

    /// Adds a note to a case; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_add_case_note(&self, case_id: String, body: String) -> Result<String, Failure> {
        Ok(self.0.hr_add_case_note(&case_id, &body)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_add_case_note(&self, case_id: String, body: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The tasks: unfinished first by due date, then the rest.
    #[cfg(feature = "hr")]
    pub fn hr_tasks(&self) -> Result<Vec<HrTask>, Failure> {
        Ok(self.0.hr_tasks()?.into_iter().map(hr_task_out).collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_tasks(&self) -> Result<Vec<HrTask>, Failure> {
        unsupported_product()
    }

    /// Adds (empty id) or changes a task; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_save_task(&self, task: HrTask) -> Result<String, Failure> {
        Ok(self.0.hr_save_task(hr_task_in(task))?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_save_task(&self, task: HrTask) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The policies, by name.
    #[cfg(feature = "hr")]
    pub fn hr_policies(&self) -> Result<Vec<HrPolicy>, Failure> {
        Ok(self
            .0
            .hr_policies()?
            .into_iter()
            .map(hr_policy_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_policies(&self) -> Result<Vec<HrPolicy>, Failure> {
        unsupported_product()
    }

    /// Adds or changes a policy; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_save_policy(&self, policy: HrPolicy) -> Result<String, Failure> {
        Ok(self.0.hr_save_policy(hr_policy_in(policy))?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_save_policy(&self, policy: HrPolicy) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The findings: open first, most severe first.
    #[cfg(feature = "hr")]
    pub fn hr_findings(&self) -> Result<Vec<HrFinding>, Failure> {
        Ok(self
            .0
            .hr_findings()?
            .into_iter()
            .map(hr_finding_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_findings(&self) -> Result<Vec<HrFinding>, Failure> {
        unsupported_product()
    }

    /// Adds or changes a finding; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_save_finding(&self, finding: HrFinding) -> Result<String, Failure> {
        Ok(self.0.hr_save_finding(hr_finding_in(finding))?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_save_finding(&self, finding: HrFinding) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The obligations, by when they are next due.
    #[cfg(feature = "hr")]
    pub fn hr_obligations(&self) -> Result<Vec<HrObligation>, Failure> {
        Ok(self
            .0
            .hr_obligations()?
            .into_iter()
            .map(hr_obligation_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_obligations(&self) -> Result<Vec<HrObligation>, Failure> {
        unsupported_product()
    }

    /// Adds or changes an obligation; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_save_obligation(&self, obligation: HrObligation) -> Result<String, Failure> {
        Ok(self.0.hr_save_obligation(hr_obligation_in(obligation))?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_save_obligation(&self, obligation: HrObligation) -> Result<String, Failure> {
        unsupported_product()
    }

    /// HR's compliance score now, from the device's copy.
    #[cfg(feature = "hr")]
    pub fn hr_compliance_score(&self) -> Result<HrScore, Failure> {
        Ok(hr_score_out(self.0.hr_compliance_score()?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_compliance_score(&self) -> Result<HrScore, Failure> {
        unsupported_product()
    }

    /// The score by month as the server recorded it, newest first.
    #[cfg(feature = "hr")]
    pub fn hr_score_history(&self) -> Result<Vec<HrScoreSnapshot>, Failure> {
        Ok(self
            .0
            .hr_score_history()?
            .into_iter()
            .map(hr_score_snapshot_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_score_history(&self) -> Result<Vec<HrScoreSnapshot>, Failure> {
        unsupported_product()
    }

    /// The member's notifications, newest first.
    #[cfg(feature = "hr")]
    pub fn hr_notifications(&self) -> Result<Vec<HrNotification>, Failure> {
        Ok(self
            .0
            .hr_notifications()?
            .into_iter()
            .map(hr_notification_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_notifications(&self) -> Result<Vec<HrNotification>, Failure> {
        unsupported_product()
    }

    /// Marks one notification read (online), or every one with none.
    #[cfg(feature = "hr")]
    pub fn hr_mark_notifications_read(&self, id: Option<String>) -> Result<(), Failure> {
        Ok(self.0.hr_mark_notifications_read(id.as_deref())?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_mark_notifications_read(&self, id: Option<String>) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Where the Advisor thinks on this device: `dutiva`, `device` or `own`.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_brain(&self) -> Result<String, Failure> {
        Ok(self.0.hr_advisor_brain()?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_brain(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Chooses where the Advisor thinks.
    #[cfg(feature = "hr")]
    pub fn set_hr_advisor_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_hr_advisor_brain(&brain)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_hr_advisor_brain(&self, brain: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The member's own model, if one is kept.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_own_model(&self) -> Result<Option<HrOwnModel>, Failure> {
        Ok(self.0.hr_advisor_own_model()?.map(hr_own_model_out))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_own_model(&self) -> Result<Option<HrOwnModel>, Failure> {
        unsupported_product()
    }

    /// Keeps the member's own model (`key`: `Some("")` forgets it).
    #[cfg(feature = "hr")]
    pub fn set_hr_advisor_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_hr_advisor_own_model(&url, &model, key)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_hr_advisor_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets the member's own model and its key.
    #[cfg(feature = "hr")]
    pub fn clear_hr_advisor_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_hr_advisor_own_model()?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn clear_hr_advisor_own_model(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The models an address serves.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.hr_advisor_own_probe(&url, key)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// The member's conversations, newest first.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_threads(&self) -> Result<Vec<HrAdvisorThread>, Failure> {
        Ok(self
            .0
            .hr_advisor_threads()?
            .into_iter()
            .map(hr_advisor_thread_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_threads(&self) -> Result<Vec<HrAdvisorThread>, Failure> {
        unsupported_product()
    }

    /// One conversation's messages, oldest first, each reply with what it
    /// showed when it came.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_messages(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<HrAdvisorMessage>, Failure> {
        Ok(self
            .0
            .hr_advisor_messages(&thread_id, &lang)?
            .into_iter()
            .map(hr_advisor_message_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_messages(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<HrAdvisorMessage>, Failure> {
        unsupported_product()
    }

    /// Sends the member's words where the Advisor thinks (`dutiva` or
    /// `own`); a crisis turn is answered with the fixed reply.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<HrAdvisorReply, Failure> {
        Ok(hr_advisor_reply_out(self.0.hr_advisor_send(
            thread_id.as_deref(),
            &text,
            &lang,
        )?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<HrAdvisorReply, Failure> {
        unsupported_product()
    }

    /// Builds a turn for a model on this device.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<HrAdvisorTurn, Failure> {
        Ok(hr_advisor_turn_out(self.0.hr_advisor_local_turn(
            thread_id.as_deref(),
            &text,
            &lang,
        )?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<HrAdvisorTurn, Failure> {
        unsupported_product()
    }

    /// Files a device model's reply, kept on this device only.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
    ) -> Result<HrAdvisorReply, Failure> {
        Ok(hr_advisor_reply_out(self.0.hr_advisor_local_answer(
            thread_id.as_deref(),
            &text,
            &reply,
        )?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
    ) -> Result<HrAdvisorReply, Failure> {
        unsupported_product()
    }

    /// Deletes one conversation: here, or on the server first (online).
    #[cfg(feature = "hr")]
    pub fn forget_hr_advisor_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_hr_advisor_thread(&thread_id)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn forget_hr_advisor_thread(&self, thread_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Names a conversation on this device; an empty name goes back to
    /// its first words.
    #[cfg(feature = "hr")]
    pub fn rename_hr_advisor_thread(
        &self,
        thread_id: String,
        title: String,
    ) -> Result<(), Failure> {
        Ok(self.0.rename_hr_advisor_thread(&thread_id, &title)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn rename_hr_advisor_thread(
        &self,
        thread_id: String,
        title: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The organization's documents.
    #[cfg(feature = "hr")]
    pub fn hr_documents(&self, lang: String) -> Result<Vec<HrDocument>, Failure> {
        Ok(self
            .0
            .hr_documents(&lang)?
            .into_iter()
            .map(hr_document_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_documents(&self, lang: String) -> Result<Vec<HrDocument>, Failure> {
        unsupported_product()
    }

    /// One document, its current version drawn, its trail and signers.
    #[cfg(feature = "hr")]
    pub fn hr_document(&self, id: String, lang: String) -> Result<HrDocumentDetail, Failure> {
        Ok(hr_document_detail_out(self.0.hr_document(&id, &lang)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_document(&self, id: String, lang: String) -> Result<HrDocumentDetail, Failure> {
        unsupported_product()
    }

    /// Makes a document from a template; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_create_document(&self, new: HrNewDocument) -> Result<String, Failure> {
        Ok(self.0.hr_create_document(&hr_new_document_in(new))?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_create_document(&self, new: HrNewDocument) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Approves a draft.
    #[cfg(feature = "hr")]
    pub fn hr_approve_document(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_approve_document(&id)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_approve_document(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Archives a document.
    #[cfg(feature = "hr")]
    pub fn hr_archive_document(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_archive_document(&id)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_archive_document(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Sends an approved document for signature (online).
    #[cfg(feature = "hr")]
    pub fn hr_send_for_signature(
        &self,
        id: String,
        signers: Vec<HrSigner>,
        lang: String,
    ) -> Result<(), Failure> {
        let signers: Vec<_> = signers.into_iter().map(hr_signer_in).collect();
        Ok(self.0.hr_send_for_signature(&id, &signers, &lang)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_send_for_signature(
        &self,
        id: String,
        signers: Vec<HrSigner>,
        lang: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Takes a document back from its signers (online).
    #[cfg(feature = "hr")]
    pub fn hr_void_signature(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_void_signature(&id)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_void_signature(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Starts a workflow run, kept on this device.
    #[cfg(feature = "hr")]
    pub fn hr_flow_start(&self, slug: String, lang: String) -> Result<HrFlowRun, Failure> {
        Ok(hr_flow_run_out(self.0.hr_flow_start(&slug, &lang)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_flow_start(&self, slug: String, lang: String) -> Result<HrFlowRun, Failure> {
        unsupported_product()
    }

    /// A run, where it stands.
    #[cfg(feature = "hr")]
    pub fn hr_flow_run(&self, id: String, lang: String) -> Result<HrFlowRun, Failure> {
        Ok(hr_flow_run_out(self.0.hr_flow_run(&id, &lang)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_flow_run(&self, id: String, lang: String) -> Result<HrFlowRun, Failure> {
        unsupported_product()
    }

    /// The runs on this device, newest first.
    #[cfg(feature = "hr")]
    pub fn hr_flow_runs(&self, lang: String) -> Result<Vec<HrFlowRun>, Failure> {
        Ok(self
            .0
            .hr_flow_runs(&lang)?
            .into_iter()
            .map(hr_flow_run_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_flow_runs(&self, lang: String) -> Result<Vec<HrFlowRun>, Failure> {
        unsupported_product()
    }

    /// Answers the step a run is at.
    #[cfg(feature = "hr")]
    pub fn hr_flow_answer(
        &self,
        id: String,
        answer: Option<String>,
        lang: String,
    ) -> Result<HrFlowRun, Failure> {
        Ok(hr_flow_run_out(self.0.hr_flow_answer(&id, answer, &lang)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_flow_answer(
        &self,
        id: String,
        answer: Option<String>,
        lang: String,
    ) -> Result<HrFlowRun, Failure> {
        unsupported_product()
    }

    /// Goes back one step.
    #[cfg(feature = "hr")]
    pub fn hr_flow_back(&self, id: String, lang: String) -> Result<HrFlowRun, Failure> {
        Ok(hr_flow_run_out(self.0.hr_flow_back(&id, &lang)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_flow_back(&self, id: String, lang: String) -> Result<HrFlowRun, Failure> {
        unsupported_product()
    }

    /// Forgets a run.
    #[cfg(feature = "hr")]
    pub fn forget_hr_flow_run(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.forget_hr_flow_run(&id)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn forget_hr_flow_run(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The law changes Dutiva noticed, newest first.
    #[cfg(feature = "hr")]
    pub fn hr_law_updates(&self, lang: String) -> Result<Vec<HrLawUpdate>, Failure> {
        Ok(self
            .0
            .hr_law_updates(&lang)?
            .into_iter()
            .map(hr_law_update_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_law_updates(&self, lang: String) -> Result<Vec<HrLawUpdate>, Failure> {
        unsupported_product()
    }

    /// The records of `kind`, for one person when given.
    #[cfg(feature = "hr")]
    pub fn hr_records(
        &self,
        kind: String,
        person_id: Option<String>,
    ) -> Result<Vec<HrGenericRecord>, Failure> {
        Ok(self
            .0
            .hr_records(&kind, person_id.as_deref())?
            .into_iter()
            .map(hr_generic_record_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_records(
        &self,
        kind: String,
        person_id: Option<String>,
    ) -> Result<Vec<HrGenericRecord>, Failure> {
        unsupported_product()
    }

    /// Adds (empty id) or changes a record of `kind`; returns its id.
    #[cfg(feature = "hr")]
    pub fn hr_save_record(
        &self,
        kind: String,
        id: String,
        person_id: Option<String>,
        values: Vec<HrFieldValue>,
    ) -> Result<String, Failure> {
        let values: Vec<_> = values.into_iter().map(hr_field_value_in).collect();
        Ok(self
            .0
            .hr_save_record(&kind, &id, person_id.as_deref(), &values)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_save_record(
        &self,
        kind: String,
        id: String,
        person_id: Option<String>,
        values: Vec<HrFieldValue>,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The organization's settings, as last synced.
    #[cfg(feature = "hr")]
    pub fn hr_organization(&self) -> Result<HrOrganization, Failure> {
        Ok(hr_organization_out(self.0.hr_organization()?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_organization(&self) -> Result<HrOrganization, Failure> {
        unsupported_product()
    }

    /// Changes the organization's settings (queued); billing stays the server's.
    #[cfg(feature = "hr")]
    pub fn hr_save_organization(&self, organization: HrOrganization) -> Result<(), Failure> {
        Ok(self
            .0
            .hr_save_organization(hr_organization_in(organization))?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_save_organization(&self, organization: HrOrganization) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The team (online).
    #[cfg(feature = "hr")]
    pub fn hr_team(&self) -> Result<Vec<HrTeamMember>, Failure> {
        Ok(self
            .0
            .hr_team()?
            .into_iter()
            .map(hr_team_member_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_team(&self) -> Result<Vec<HrTeamMember>, Failure> {
        unsupported_product()
    }

    /// Invitations not yet accepted (online).
    #[cfg(feature = "hr")]
    pub fn hr_invitations(&self) -> Result<Vec<HrInvitation>, Failure> {
        Ok(self
            .0
            .hr_invitations()?
            .into_iter()
            .map(hr_invitation_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_invitations(&self) -> Result<Vec<HrInvitation>, Failure> {
        unsupported_product()
    }

    /// Invites someone (online); whether the email went.
    #[cfg(feature = "hr")]
    pub fn hr_invite(
        &self,
        email: String,
        role: String,
        granted_modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<bool, Failure> {
        Ok(self.0.hr_invite(
            &email,
            &role,
            &granted_modules,
            access_expires_at.as_deref(),
        )?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_invite(
        &self,
        email: String,
        role: String,
        granted_modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// Withdraws an invitation (online).
    #[cfg(feature = "hr")]
    pub fn hr_revoke_invitation(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_revoke_invitation(&id)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_revoke_invitation(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Changes a member's role (online).
    #[cfg(feature = "hr")]
    pub fn hr_set_member_role(&self, member_id: String, role: String) -> Result<(), Failure> {
        Ok(self.0.hr_set_member_role(&member_id, &role)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_set_member_role(&self, member_id: String, role: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Changes a scoped member's modules and end date (online).
    #[cfg(feature = "hr")]
    pub fn hr_set_member_scope(
        &self,
        member_id: String,
        granted_modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.hr_set_member_scope(
            &member_id,
            &granted_modules,
            access_expires_at.as_deref(),
        )?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_set_member_scope(
        &self,
        member_id: String,
        granted_modules: Vec<String>,
        access_expires_at: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Removes a member (online).
    #[cfg(feature = "hr")]
    pub fn hr_remove_member(&self, member_id: String) -> Result<(), Failure> {
        Ok(self.0.hr_remove_member(&member_id)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_remove_member(&self, member_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Stripe's checkout for a plan (online), to open in the browser.
    #[cfg(feature = "hr")]
    pub fn hr_billing_checkout(&self, plan: String, period: String) -> Result<String, Failure> {
        Ok(self.0.hr_billing_checkout(&plan, &period)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_billing_checkout(&self, plan: String, period: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Stripe's billing portal (online), to open in the browser.
    #[cfg(feature = "hr")]
    pub fn hr_billing_portal(&self) -> Result<String, Failure> {
        Ok(self.0.hr_billing_portal()?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_billing_portal(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Everything the member may read in the organization, as JSON.
    #[cfg(feature = "hr")]
    pub fn hr_export(&self) -> Result<String, Failure> {
        Ok(self.0.hr_export()?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_export(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Asks Dutiva for help (online); the request's reference.
    #[cfg(feature = "hr")]
    pub fn hr_support_request(
        &self,
        category: String,
        subject: String,
        description: String,
        lang: String,
    ) -> Result<HrTicket, Failure> {
        Ok(hr_ticket_out(self.0.hr_support_request(
            &category,
            &subject,
            &description,
            &lang,
        )?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_support_request(
        &self,
        category: String,
        subject: String,
        description: String,
        lang: String,
    ) -> Result<HrTicket, Failure> {
        unsupported_product()
    }

    /// The Advisor's facts, for one person, case or conversation when given.
    #[cfg(feature = "hr")]
    pub fn hr_memory_facts(
        &self,
        scope: Option<String>,
        entity_id: Option<String>,
        lang: String,
    ) -> Result<Vec<HrMemoryFact>, Failure> {
        Ok(self
            .0
            .hr_memory_facts(scope.as_deref(), entity_id.as_deref(), &lang)?
            .into_iter()
            .map(hr_memory_fact_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_memory_facts(
        &self,
        scope: Option<String>,
        entity_id: Option<String>,
        lang: String,
    ) -> Result<Vec<HrMemoryFact>, Failure> {
        unsupported_product()
    }

    /// Confirms a fact the Advisor inferred.
    #[cfg(feature = "hr")]
    pub fn hr_confirm_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_confirm_memory(&id)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_confirm_memory(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Corrects a fact's words.
    #[cfg(feature = "hr")]
    pub fn hr_correct_memory(&self, id: String, statement: String) -> Result<(), Failure> {
        Ok(self.0.hr_correct_memory(&id, &statement)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_correct_memory(&self, id: String, statement: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets a fact.
    #[cfg(feature = "hr")]
    pub fn hr_forget_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.hr_forget_memory(&id)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_forget_memory(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Every analytics figure as of `today` (`YYYY-MM-DD`, offline).
    #[cfg(feature = "hr")]
    pub fn hr_analytics(&self, today: String) -> Result<HrAnalytics, Failure> {
        Ok(hr_analytics_out(self.0.hr_analytics(&today)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_analytics(&self, today: String) -> Result<HrAnalytics, Failure> {
        unsupported_product()
    }

    /// The applications to the organization's postings, newest first
    /// (offline; empty without Hiring).
    #[cfg(feature = "hr")]
    pub fn hr_applications(&self) -> Result<Vec<HrApplication>, Failure> {
        Ok(self
            .0
            .hr_applications()?
            .into_iter()
            .map(hr_application_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_applications(&self) -> Result<Vec<HrApplication>, Failure> {
        unsupported_product()
    }

    /// Moves an application to `status`, sent at the next sync.
    #[cfg(feature = "hr")]
    pub fn hr_set_application_status(&self, id: String, status: String) -> Result<(), Failure> {
        Ok(self.0.hr_set_application_status(&id, &status)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_set_application_status(&self, id: String, status: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Everything assessed about a candidate (offline; owners and admins).
    #[cfg(feature = "hr")]
    pub fn hr_candidate_assessment(&self, candidate_id: String) -> Result<HrAssessment, Failure> {
        Ok(hr_assessment_out(
            self.0.hr_candidate_assessment(&candidate_id)?,
        ))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_candidate_assessment(&self, candidate_id: String) -> Result<HrAssessment, Failure> {
        unsupported_product()
    }

    /// A signed document as a watermarked PDF (online; owners and admins).
    #[cfg(feature = "hr")]
    pub fn hr_export_document_pdf(
        &self,
        id: String,
        lang: String,
    ) -> Result<HrExportFile, Failure> {
        Ok(hr_export_file_out(
            self.0.hr_export_document_pdf(&id, &lang)?,
        ))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_export_document_pdf(
        &self,
        id: String,
        lang: String,
    ) -> Result<HrExportFile, Failure> {
        unsupported_product()
    }

    /// Any document's current version as a watermarked PDF or Word file
    /// (`pdf` or `docx`); not stored.
    #[cfg(feature = "hr")]
    pub fn hr_export_document(
        &self,
        id: String,
        lang: String,
        format: String,
    ) -> Result<HrExportFile, Failure> {
        Ok(hr_export_file_out(
            self.0.hr_export_document(&id, &lang, &format)?,
        ))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_export_document(
        &self,
        id: String,
        lang: String,
        format: String,
    ) -> Result<HrExportFile, Failure> {
        unsupported_product()
    }

    /// A document's stored copies, newest first (offline).
    #[cfg(feature = "hr")]
    pub fn hr_document_exports(&self, id: String) -> Result<Vec<HrStoredExport>, Failure> {
        Ok(self
            .0
            .hr_document_exports(&id)?
            .into_iter()
            .map(hr_stored_export_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_document_exports(&self, id: String) -> Result<Vec<HrStoredExport>, Failure> {
        unsupported_product()
    }

    /// A signed link to a stored copy, good for an hour (online).
    #[cfg(feature = "hr")]
    pub fn hr_stored_export_link(
        &self,
        export_id: String,
        lang: String,
    ) -> Result<String, Failure> {
        Ok(self.0.hr_stored_export_link(&export_id, &lang)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_stored_export_link(
        &self,
        export_id: String,
        lang: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// A signed document's completion record as text.
    #[cfg(feature = "hr")]
    pub fn hr_completion_record(&self, id: String, lang: String) -> Result<HrExportFile, Failure> {
        Ok(hr_export_file_out(self.0.hr_completion_record(&id, &lang)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_completion_record(&self, id: String, lang: String) -> Result<HrExportFile, Failure> {
        unsupported_product()
    }

    /// What a signing link opens; no session is used (online).
    #[cfg(feature = "hr")]
    pub fn hr_signing_package(&self, token: String) -> Result<HrSigningPackage, Failure> {
        Ok(hr_signing_package_out(self.0.hr_signing_package(&token)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_signing_package(&self, token: String) -> Result<HrSigningPackage, Failure> {
        unsupported_product()
    }

    /// Notes that the signer opened the document (best effort).
    #[cfg(feature = "hr")]
    pub fn hr_signing_viewed(&self, token: String) -> Result<(), Failure> {
        Ok(self.0.hr_signing_viewed(&token)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_signing_viewed(&self, token: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Signs with the typed name and the signature's PNG; whether the
    /// document is now signed by everyone.
    #[cfg(feature = "hr")]
    pub fn hr_sign_by_token(
        &self,
        token: String,
        signed_name: String,
        png: Vec<u8>,
    ) -> Result<bool, Failure> {
        Ok(self.0.hr_sign_by_token(&token, &signed_name, &png)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_sign_by_token(
        &self,
        token: String,
        signed_name: String,
        png: Vec<u8>,
    ) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// Declines to sign.
    #[cfg(feature = "hr")]
    pub fn hr_decline_by_token(&self, token: String) -> Result<(), Failure> {
        Ok(self.0.hr_decline_by_token(&token)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_decline_by_token(&self, token: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Runs an action the member confirmed, checked again whole (the
    /// tool, its params, the member's role, the record it names).
    /// `today` is the member's day (`YYYY-MM-DD`).
    #[cfg(feature = "hr")]
    pub fn hr_run_action(
        &self,
        tool: String,
        params: String,
        lang: String,
        today: String,
    ) -> Result<HrActionOutcome, Failure> {
        Ok(hr_action_outcome_out(
            self.0.hr_run_action(&tool, &params, &lang, &today)?,
        ))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_run_action(
        &self,
        tool: String,
        params: String,
        lang: String,
        today: String,
    ) -> Result<HrActionOutcome, Failure> {
        unsupported_product()
    }

    /// Attaches a file to the next Advisor message, read on this device.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_attach(&self, name: String, bytes: Vec<u8>) -> Result<HrAttachment, Failure> {
        Ok(hr_attachment_out(self.0.hr_advisor_attach(&name, &bytes)?))
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_attach(&self, name: String, bytes: Vec<u8>) -> Result<HrAttachment, Failure> {
        unsupported_product()
    }

    /// What is attached to the next message, in order.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_attachments(&self) -> Vec<HrAttachment> {
        self.0
            .hr_advisor_attachments()
            .into_iter()
            .map(hr_attachment_out)
            .collect()
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_attachments(&self) -> Vec<HrAttachment> {
        Vec::new()
    }

    /// Removes one attachment.
    #[cfg(feature = "hr")]
    pub fn hr_advisor_detach(&self, id: String) {
        self.0.hr_advisor_detach(&id);
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_detach(&self, id: String) {}

    /// Removes every attachment (leaving the conversation).
    #[cfg(feature = "hr")]
    pub fn hr_advisor_clear_attachments(&self) {
        self.0.hr_advisor_clear_attachments();
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_advisor_clear_attachments(&self) {}

    /// Whether the signed-in person is Dutiva staff (online).
    #[cfg(feature = "hr")]
    pub fn hr_is_staff(&self) -> Result<bool, Failure> {
        Ok(self.0.hr_is_staff()?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_is_staff(&self) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// The model providers, by name (online; staff only).
    #[cfg(feature = "hr")]
    pub fn hr_model_providers(&self) -> Result<Vec<HrModelProvider>, Failure> {
        Ok(self
            .0
            .hr_model_providers()?
            .into_iter()
            .map(hr_model_provider_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_model_providers(&self) -> Result<Vec<HrModelProvider>, Failure> {
        unsupported_product()
    }

    /// The model routes, by key (online; staff only).
    #[cfg(feature = "hr")]
    pub fn hr_model_routes(&self) -> Result<Vec<HrModelRoute>, Failure> {
        Ok(self
            .0
            .hr_model_routes()?
            .into_iter()
            .map(hr_model_route_out)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_model_routes(&self) -> Result<Vec<HrModelRoute>, Failure> {
        unsupported_product()
    }

    /// Registers a provider; its id (online; staff only).
    #[cfg(feature = "hr")]
    pub fn hr_register_model_provider(
        &self,
        name: String,
        base_url: String,
        secret: Option<String>,
        accepts: Vec<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .hr_register_model_provider(&name, &base_url, secret.as_deref(), &accepts)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_register_model_provider(
        &self,
        name: String,
        base_url: String,
        secret: Option<String>,
        accepts: Vec<String>,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Points a route at a provider and model (online; staff only).
    #[cfg(feature = "hr")]
    pub fn hr_assign_model_route(
        &self,
        route_id: String,
        provider_id: String,
        model: String,
        accepts: Vec<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .hr_assign_model_route(&route_id, &provider_id, &model, &accepts)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_assign_model_route(
        &self,
        route_id: String,
        provider_id: String,
        model: String,
        accepts: Vec<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Turns a provider on or off (online; staff only).
    #[cfg(feature = "hr")]
    pub fn hr_set_model_provider_active(
        &self,
        provider_id: String,
        active: bool,
    ) -> Result<(), Failure> {
        Ok(self.0.hr_set_model_provider_active(&provider_id, active)?)
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_set_model_provider_active(
        &self,
        provider_id: String,
        active: bool,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Puts a vault's saved bytes back at `db_path` before it is opened
    /// there (the browser, ADR-0008); never over a vault already there.
    /// The bytes stay encrypted: only the key that wrote them opens them.
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        Ok(dutiva_core::Core::restore_vault_snapshot(
            Path::new(&db_path),
            &bytes,
        )?)
    }

    /// The vault's bytes at rest, still encrypted, every change in them,
    /// for the browser to keep between visits (ADR-0008).
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
    }

    /// How many changes the vault has taken since it opened; a new
    /// snapshot is worth keeping when this moves.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    /// Wellness's seeded, always-offline preview vault: sample memories in
    /// every state, no ledger, nobody signed in.
    #[cfg(all(feature = "wellness", feature = "preview"))]
    pub fn wellness_preview() -> Result<DutivaCore, Failure> {
        dutiva_core::Core::open_wellness_preview()
            .map(DutivaCore)
            .map_err(Into::into)
    }

    #[cfg(not(all(feature = "wellness", feature = "preview")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn wellness_preview() -> Result<DutivaCore, Failure> {
        unsupported_product()
    }

    pub fn request_code(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.request_code(&email)?)
    }

    pub fn verify_code(&self, email: String, code: String) -> Result<(), Failure> {
        Ok(self.0.verify_code(&email, &code)?)
    }

    /// Signs in from the emailed link's landing URL — the browser build
    /// passes the page's address when it opens with session tokens in the
    /// fragment.
    pub fn accept_link(&self, url: String) -> Result<(), Failure> {
        Ok(self.0.accept_link(&url)?)
    }

    pub fn signed_in_email(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.signed_in_email()?)
    }

    pub fn sign_out(&self) -> Result<(), Failure> {
        Ok(self.0.sign_out()?)
    }

    #[cfg(feature = "invest")]
    pub fn accounts(&self) -> Result<Vec<Account>, Failure> {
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

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn accounts(&self) -> Result<Vec<Account>, Failure> {
        unsupported_product()
    }

    #[cfg(feature = "invest")]
    pub fn entries(&self, account_id: String) -> Result<Vec<Entry>, Failure> {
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

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn entries(&self, account_id: String) -> Result<Vec<Entry>, Failure> {
        unsupported_product()
    }

    #[cfg(feature = "invest")]
    pub fn record_cash(
        &self,
        account_id: String,
        kind: CashMove,
        amount: String,
        note: Option<String>,
    ) -> Result<String, Failure> {
        let kind = match kind {
            CashMove::Deposit => CashKind::Deposit,
            CashMove::Withdrawal => CashKind::Withdrawal,
        };
        Ok(self
            .0
            .record_cash(&account_id, kind, &amount, note.as_deref())?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn record_cash(
        &self,
        account_id: String,
        kind: CashMove,
        amount: String,
        note: Option<String>,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    #[cfg(feature = "invest")]
    pub fn cash_totals(&self) -> Result<Vec<CashTotal>, Failure> {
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

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn cash_totals(&self) -> Result<Vec<CashTotal>, Failure> {
        unsupported_product()
    }

    /// Takes back an entry that has never left the device.
    #[cfg(feature = "invest")]
    pub fn cancel_pending(&self, op_id: String) -> Result<(), Failure> {
        Ok(self.0.cancel_pending(&op_id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn cancel_pending(&self, op_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    #[cfg(feature = "invest")]
    pub fn dismiss_rejected(&self, op_id: String) -> Result<(), Failure> {
        Ok(self.0.dismiss_rejected(&op_id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn dismiss_rejected(&self, op_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    pub fn last_sync_at(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.last_sync_at()?)
    }

    // ── memories ──────────────────────────────────────────────────────

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memories(&self) -> Result<Vec<Memory>, Failure> {
        Ok(self.0.memories()?.into_iter().map(memory).collect())
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn memories(&self) -> Result<Vec<Memory>, Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memory(&self, id: String) -> Result<Memory, Failure> {
        Ok(memory(self.0.memory(&id)?))
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn memory(&self, id: String) -> Result<Memory, Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn remember(&self, new: NewMemory) -> Result<String, Failure> {
        Ok(self.0.remember(&dutiva_core::NewMemory {
            text: new.text,
            kind: new.kind,
            subject_kind: new.subject_kind,
            subject_ref: new.subject_ref,
            device_only: new.device_only,
            assistant_may_read: new.assistant_may_read,
            review_at: new.review_at,
            expires_at: new.expires_at,
            imported: new.imported,
        })?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn remember(&self, new: NewMemory) -> Result<String, Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn edit_memory(&self, id: String, text: String, kind: String) -> Result<(), Failure> {
        Ok(self.0.edit_memory(&id, &text, &kind)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn edit_memory(&self, id: String, text: String, kind: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The words to carry to another Dutiva app (a confirmed memory, not
    /// one kept on this device only).
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn carry_text(&self, id: String) -> Result<String, Failure> {
        Ok(self.0.carry_text(&id)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn carry_text(&self, id: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Keeps what the member carried in: `imported`, no assistant consent.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn keep_carried(
        &self,
        text: String,
        kind: String,
        device_only: bool,
    ) -> Result<String, Failure> {
        Ok(self.0.keep_carried(&text, &kind, device_only)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn keep_carried(
        &self,
        text: String,
        kind: String,
        device_only: bool,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn confirm_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.confirm_memory(&id)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn confirm_memory(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn decline_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.decline_memory(&id)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn decline_memory(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_memory_consent(&self, id: String, allow: bool) -> Result<(), Failure> {
        Ok(self.0.set_memory_consent(&id, allow)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_memory_consent(&self, id: String, allow: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn revoke_all_memory_consent(&self) -> Result<(), Failure> {
        Ok(self.0.revoke_all_memory_consent()?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn revoke_all_memory_consent(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Returns the memory's id afterwards: moving it to the device gives it a new one.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_memory_device_only(&self, id: String, device_only: bool) -> Result<String, Failure> {
        Ok(self.0.set_memory_device_only(&id, device_only)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_memory_device_only(&self, id: String, device_only: bool) -> Result<String, Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn forget_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.forget_memory(&id)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn forget_memory(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memories_due_for_review(&self) -> Result<Vec<Memory>, Failure> {
        Ok(self
            .0
            .memories_due_for_review()?
            .into_iter()
            .map(memory)
            .collect())
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn memories_due_for_review(&self) -> Result<Vec<Memory>, Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn answer_memory_review(&self, id: String, still_true: bool) -> Result<(), Failure> {
        Ok(self.0.answer_memory_review(&id, still_true)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn answer_memory_review(&self, id: String, still_true: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_context(&self, limit: u32) -> Result<Vec<Memory>, Failure> {
        Ok(self
            .0
            .assistant_context(limit)?
            .into_iter()
            .map(memory)
            .collect())
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn assistant_context(&self, limit: u32) -> Result<Vec<Memory>, Failure> {
        unsupported_product()
    }

    // ── check-ins (Wellness) ─────────────────────────────────────────

    /// The check-in for `day` (`YYYY-MM-DD`), if there is one.
    #[cfg(feature = "wellness")]
    pub fn checkin(&self, day: String) -> Result<Option<Checkin>, Failure> {
        Ok(self.0.checkin(&day)?.map(checkin))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn checkin(&self, day: String) -> Result<Option<Checkin>, Failure> {
        unsupported_product()
    }

    /// The device's recent check-ins, newest day first.
    #[cfg(feature = "wellness")]
    pub fn recent_checkins(&self) -> Result<Vec<Checkin>, Failure> {
        Ok(self.0.recent_checkins()?.into_iter().map(checkin).collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn recent_checkins(&self) -> Result<Vec<Checkin>, Failure> {
        unsupported_product()
    }

    /// Saves `day`'s check-in, replacing its mood, energy, sensory load, note and who may read it.
    #[cfg(feature = "wellness")]
    pub fn save_checkin(
        &self,
        day: String,
        mood: Option<u8>,
        energy: Option<u8>,
        note: Option<String>,
        sensory_load: Option<u8>,
        mira_reads: bool,
    ) -> Result<Checkin, Failure> {
        Ok(checkin(self.0.save_checkin(
            &day,
            mood,
            energy,
            note.as_deref(),
            sensory_load,
            mira_reads,
        )?))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_checkin(
        &self,
        day: String,
        mood: Option<u8>,
        energy: Option<u8>,
        note: Option<String>,
        sensory_load: Option<u8>,
        mira_reads: bool,
    ) -> Result<Checkin, Failure> {
        unsupported_product()
    }

    // ── steadying (Invest, ADR-0013) ──────────────────────────────────

    /// Today as the steadying rules see it, for `day` (`YYYY-MM-DD`).
    #[cfg(feature = "invest")]
    pub fn steady(&self, day: String) -> Result<Steady, Failure> {
        Ok(steady(self.0.steady(&day)?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn steady(&self, day: String) -> Result<Steady, Failure> {
        unsupported_product()
    }

    /// How the holder feels about money today: `settled`, `uneasy`, `anxious`,
    /// or `skipped`. Stays on this device.
    #[cfg(feature = "invest")]
    pub fn set_money_feeling(&self, day: String, feeling: String) -> Result<Steady, Failure> {
        Ok(steady(self.0.set_money_feeling(&day, &feeling)?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_money_feeling(&self, day: String, feeling: String) -> Result<Steady, Failure> {
        unsupported_product()
    }

    /// "Show amounts anyway", for this day only.
    #[cfg(feature = "invest")]
    pub fn show_amounts_today(&self, day: String) -> Result<Steady, Failure> {
        Ok(steady(self.0.show_amounts_today(&day)?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn show_amounts_today(&self, day: String) -> Result<Steady, Failure> {
        unsupported_product()
    }

    /// The daily check-in on or off, and "Hide dollar amounts".
    #[cfg(feature = "invest")]
    pub fn set_steady_settings(&self, checkin_on: bool, hide_amounts: bool) -> Result<(), Failure> {
        Ok(self.0.set_steady_settings(checkin_on, hide_amounts)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_steady_settings(&self, checkin_on: bool, hide_amounts: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes every money check-in on this device; the settings stay.
    #[cfg(feature = "invest")]
    pub fn forget_money_feelings(&self) -> Result<(), Failure> {
        Ok(self.0.forget_money_feelings()?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn forget_money_feelings(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    // ── the portfolio (Invest) ────────────────────────────────────────

    /// The book marked at the last prices the device read.
    #[cfg(feature = "invest")]
    pub fn portfolio(&self) -> Result<Portfolio, Failure> {
        Ok(portfolio(self.0.portfolio()?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn portfolio(&self) -> Result<Portfolio, Failure> {
        unsupported_product()
    }

    /// Invest's server-computed calls and their measured track record
    /// (ADR-0036); empty where the server refuses the tier.
    #[cfg(feature = "invest")]
    pub fn invest_calls(&self) -> Result<InvestCalls, Failure> {
        Ok(invest_calls(self.0.invest_calls()?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn invest_calls(&self) -> Result<InvestCalls, Failure> {
        unsupported_product()
    }

    /// Asks Tally to research ideas now (internal tier only).
    #[cfg(feature = "invest")]
    pub fn request_invest_ideas(&self) -> Result<(), Failure> {
        Ok(self.0.request_invest_ideas()?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn request_invest_ideas(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Replaces the themes Tally researches (internal tier only).
    #[cfg(feature = "invest")]
    pub fn save_invest_idea_themes(&self, themes: Vec<String>) -> Result<(), Failure> {
        Ok(self.0.save_invest_idea_themes(&themes)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_invest_idea_themes(&self, themes: Vec<String>) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The whole book's value over the last `days` daily checks (2 to
    /// 400), with the market index over the same days.
    #[cfg(feature = "invest")]
    pub fn value_trend(&self, days: u32) -> Result<ValueTrend, Failure> {
        Ok(value_trend(self.0.value_trend(days)?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn value_trend(&self, days: u32) -> Result<ValueTrend, Failure> {
        unsupported_product()
    }

    /// What changed overnight, in `lang` (`en` or `fr`), at most five.
    #[cfg(feature = "invest")]
    pub fn overnight(&self, lang: String) -> Result<Vec<OvernightItem>, Failure> {
        Ok(self
            .0
            .overnight(&lang)?
            .into_iter()
            .map(|i| OvernightItem {
                id: i.id,
                text: i.text,
            })
            .collect())
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn overnight(&self, lang: String) -> Result<Vec<OvernightItem>, Failure> {
        unsupported_product()
    }

    // ── check-ups (Invest) ────────────────────────────────────────────

    /// Everything Check-ups shows, in `lang`, as of `now` (RFC 3339;
    /// empty for the device's clock).
    ///
    /// # Errors
    /// Another product, a bad language or time; a store failure.
    #[cfg(feature = "invest")]
    pub fn checkups(&self, lang: String, now: String) -> Result<Checkups, Failure> {
        Ok(checkups_of(self.0.checkups(&lang, &now)?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn checkups(&self, lang: String, now: String) -> Result<Checkups, Failure> {
        unsupported_product()
    }

    /// Answers one business check (`yes`, `no` or `unsure`) through the
    /// server; the check-up's new status.
    ///
    /// # Errors
    /// `Rejected` (`invalid_answer`, `check_not_found`), the online errors.
    #[cfg(feature = "invest")]
    pub fn answer_check(
        &self,
        thesis_id: String,
        check_id: String,
        answer: String,
    ) -> Result<String, Failure> {
        Ok(self.0.answer_check(&thesis_id, &check_id, &answer)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn answer_check(
        &self,
        thesis_id: String,
        check_id: String,
        answer: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Adds a question (`break` or `drift`) to a check-up.
    ///
    /// # Errors
    /// `Rejected` (`check_question`, `check_bucket`, `check_max`), the
    /// online errors.
    #[cfg(feature = "invest")]
    pub fn add_check(
        &self,
        thesis_id: String,
        question: String,
        bucket: String,
    ) -> Result<(), Failure> {
        Ok(self.0.add_check(&thesis_id, &question, &bucket)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn add_check(
        &self,
        thesis_id: String,
        question: String,
        bucket: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Removes a question; one that was reached needs a reason.
    ///
    /// # Errors
    /// `Rejected` (`rewrite_reason_required`, `check_not_found`), the
    /// online errors.
    #[cfg(feature = "invest")]
    pub fn remove_check(
        &self,
        thesis_id: String,
        check_id: String,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .remove_check(&thesis_id, &check_id, reason.as_deref())?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn remove_check(
        &self,
        thesis_id: String,
        check_id: String,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Writes a check-up: a new one for a holding, or a change to its
    /// reason or role; its id. One that is off track needs a reason.
    ///
    /// # Errors
    /// `Rejected` (`checkup_text`, `invalid_intent`, `invalid_symbol`,
    /// `invalid_asset_class`, `checkup_exists`, `thesis_not_found`,
    /// `rewrite_reason_required`), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_checkup(&self, checkup: CheckupInput) -> Result<String, Failure> {
        Ok(self.0.save_checkup(&dutiva_core::CheckupInput {
            id: checkup.id,
            asset_class: checkup.asset_class,
            symbol: checkup.symbol,
            thesis: checkup.thesis,
            intent: checkup.intent,
            reason: checkup.reason,
            archetype: checkup.archetype,
            drivers: driver_inputs(checkup.drivers),
            drawdown_min: checkup.drawdown_min,
            drawdown_max: checkup.drawdown_max,
            review_kind: checkup.review_kind,
            review_date: checkup.review_date,
            not_betting_on: checkup.not_betting_on,
        })?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_checkup(&self, checkup: CheckupInput) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Writes a business check with how it is measured: a new one, or a
    /// change (a reached one loosened needs a reason).
    ///
    /// # Errors
    /// `Rejected` (`check_question`, `check_bucket`, `check_driver`,
    /// `check_operator`, `check_source`, `check_max`, `check_not_found`,
    /// `rewrite_reason_required`, …), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_check(
        &self,
        thesis_id: String,
        check: CheckInput,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.save_check(
            &thesis_id,
            &dutiva_core::CheckInput {
                id: check.id,
                bucket: check.bucket,
                question: check.question,
                label: check.label,
                driver_id: check.driver_id,
                metric: check.metric,
                operator: check.operator,
                threshold: check.threshold,
                unit: check.unit,
                persistence: check.persistence,
                source: check.source,
            },
            reason.as_deref(),
        )?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_check(
        &self,
        thesis_id: String,
        check: CheckInput,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// A check-up's history in `lang`, newest first, days in `now`'s
    /// offset.
    ///
    /// # Errors
    /// `InvalidMessage`, `Rejected("thesis_not_found")`, a store failure.
    #[cfg(feature = "invest")]
    pub fn checkup_history(
        &self,
        thesis_id: String,
        lang: String,
        now: String,
    ) -> Result<Vec<CheckupHistoryEntry>, Failure> {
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

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn checkup_history(
        &self,
        thesis_id: String,
        lang: String,
        now: String,
    ) -> Result<Vec<CheckupHistoryEntry>, Failure> {
        unsupported_product()
    }

    /// Every kind of bet with its starting points.
    #[cfg(feature = "invest")]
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

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn thesis_archetypes(&self) -> Vec<ThesisArchetype> {
        Vec::new()
    }

    /// Writes a goal; its id.
    ///
    /// # Errors
    /// `Rejected` (`goal_title`, `goal_metric`, `goal_op`, `goal_target`,
    /// `invalid_date`, `goal_not_found`), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_goal(&self, goal: GoalInput) -> Result<String, Failure> {
        Ok(self.0.save_goal(&dutiva_core::GoalInput {
            id: goal.id,
            title: goal.title,
            metric: goal.metric,
            op: goal.op,
            target: goal.target,
            deadline: goal.deadline,
        })?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_goal(&self, goal: GoalInput) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Deletes a goal.
    ///
    /// # Errors
    /// `Rejected("goal_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn delete_goal(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_goal(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn delete_goal(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Writes a topic; its id.
    ///
    /// # Errors
    /// `Rejected` (`topic_theme`, `topic_direction`, `invalid_symbol`,
    /// `topic_symbols`, `topic_note`, `topic_not_found`), the online
    /// errors.
    #[cfg(feature = "invest")]
    pub fn save_topic(&self, topic: TopicInput) -> Result<String, Failure> {
        Ok(self.0.save_topic(&dutiva_core::TopicInput {
            id: topic.id,
            theme: topic.theme,
            direction: topic.direction,
            symbols: topic.symbols,
            note: topic.note,
        })?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_topic(&self, topic: TopicInput) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Marks a topic as looked at today.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn review_topic(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.review_topic(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn review_topic(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes a topic.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn delete_topic(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_topic(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn delete_topic(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes a check-up and its questions.
    ///
    /// # Errors
    /// `Rejected("thesis_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn delete_checkup(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_checkup(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn delete_checkup(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Writes an alert rule: a new one, or a change to an editable one.
    ///
    /// # Errors
    /// `Rejected` (`rule_name`, `invalid_cadence`, `rule_conditions`,
    /// `rule_metric`, `rule_op`, `rule_value`, `rule_title`,
    /// `invalid_symbol`, `rule_scope`, `rule_not_found`,
    /// `rule_not_editable`), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_rule(&self, rule: RuleInput) -> Result<(), Failure> {
        Ok(self.0.save_rule(&dutiva_core::RuleInput {
            id: rule.id,
            name: rule.name,
            cadence: rule.cadence,
            enabled: rule.enabled,
            watchlist: rule.watchlist,
            symbols: rule.symbols,
            conditions: rule
                .conditions
                .into_iter()
                .map(|c| dutiva_core::RuleConditionInput {
                    id: c.id,
                    metric: c.metric,
                    op: c.op,
                    value: c.value,
                    value2: c.value2,
                    title: c.title,
                })
                .collect(),
        })?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_rule(&self, rule: RuleInput) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Turns an alert rule on or off.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn set_rule_enabled(&self, id: String, enabled: bool) -> Result<(), Failure> {
        Ok(self.0.set_rule_enabled(&id, enabled)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_rule_enabled(&self, id: String, enabled: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes an alert rule.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn delete_rule(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_rule(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn delete_rule(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Adds an account (`external` or `paper`, in `CAD` or `USD`); its id.
    ///
    /// # Errors
    /// `Rejected` (`account_name`, `invalid_kind`, `invalid_currency`),
    /// the online errors.
    #[cfg(feature = "invest")]
    pub fn add_account(
        &self,
        name: String,
        kind: String,
        currency: String,
    ) -> Result<String, Failure> {
        Ok(self.0.add_account(&name, &kind, &currency)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn add_account(
        &self,
        name: String,
        kind: String,
        currency: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Renames an account.
    ///
    /// # Errors
    /// `Rejected("account_name")`, `AccountNotFound`, the online errors.
    #[cfg(feature = "invest")]
    pub fn rename_account(&self, id: String, name: String) -> Result<(), Failure> {
        Ok(self.0.rename_account(&id, &name)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn rename_account(&self, id: String, name: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// An alert's triage: `new`, `acknowledged` or `dismissed`.
    ///
    /// # Errors
    /// `Rejected("invalid_status")`, the online errors.
    #[cfg(feature = "invest")]
    pub fn set_alert_status(&self, id: String, status: String) -> Result<(), Failure> {
        Ok(self.0.set_alert_status(&id, &status)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_alert_status(&self, id: String, status: String) -> Result<(), Failure> {
        unsupported_product()
    }

    // ── trades (Invest) ───────────────────────────────────────────────

    /// Everything the Trades screen shows, as of `now` (RFC 3339; empty
    /// for the device's clock).
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    #[cfg(feature = "invest")]
    pub fn trades(&self, now: String) -> Result<Trades, Failure> {
        Ok(trades_of(self.0.trades(&now)?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn trades(&self, now: String) -> Result<Trades, Failure> {
        unsupported_product()
    }

    /// Drafts a trade for the holder to review; its id.
    ///
    /// # Errors
    /// `Rejected` (`invalid_side`, `invalid_quantity`, `invalid_price`,
    /// `invalid_symbol`, `limit_price_required`, `account_not_found`, …),
    /// the online errors.
    #[cfg(feature = "invest")]
    pub fn draft_trade(&self, trade: NewTrade) -> Result<String, Failure> {
        Ok(self.0.draft_trade(&dutiva_core::NewTrade {
            account_id: trade.account_id,
            symbol: trade.symbol,
            asset_class: trade.asset_class,
            side: trade.side,
            quantity: trade.quantity,
            mode: trade.mode,
            order_type: trade.order_type,
            limit_price: trade.limit_price,
            requested_price: trade.requested_price,
            note: trade.note,
        })?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn draft_trade(&self, trade: NewTrade) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Approves a draft for later.
    ///
    /// # Errors
    /// `Rejected` (`order_not_found`, `order_not_open`), the online errors.
    #[cfg(feature = "invest")]
    pub fn approve_trade(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.approve_trade(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn approve_trade(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Cancels an open trade.
    ///
    /// # Errors
    /// `Rejected` (`order_not_found`, `order_not_open`), the online errors.
    #[cfg(feature = "invest")]
    pub fn cancel_trade(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.cancel_trade(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn cancel_trade(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// "I made this trade", through the server and its Charter.
    ///
    /// # Errors
    /// `Rejected` (`order_not_open`, `invalid_price`, the server's own),
    /// the online errors.
    #[cfg(feature = "invest")]
    pub fn record_trade(&self, id: String, record: RecordTrade) -> Result<TradeOutcome, Failure> {
        Ok(outcome_of(self.0.record_trade(
            &id,
            &dutiva_core::trades::RecordTrade {
                price: record.price,
                reason: record.reason,
                expected: record.expected,
                glass_reason: record.glass_reason,
                glass: record.glass,
            },
        )?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn record_trade(&self, id: String, record: RecordTrade) -> Result<TradeOutcome, Failure> {
        unsupported_product()
    }

    /// Records a trade already made elsewhere.
    ///
    /// # Errors
    /// `Rejected` (as a draft, `invalid_date`, the server's own), the
    /// online errors.
    #[cfg(feature = "invest")]
    pub fn record_past_trade(&self, trade: NewPastTrade) -> Result<(), Failure> {
        Ok(self.0.record_past_trade(&dutiva_core::NewPastTrade {
            account_id: trade.account_id,
            symbol: trade.symbol,
            asset_class: trade.asset_class,
            side: trade.side,
            quantity: trade.quantity,
            price: trade.price,
            filled_on: trade.filled_on,
        })?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn record_past_trade(&self, trade: NewPastTrade) -> Result<(), Failure> {
        unsupported_product()
    }

    /// A dividend paid on a holding.
    ///
    /// # Errors
    /// `InvalidAmount`; `Rejected` (`position_not_found`), the online
    /// errors.
    #[cfg(feature = "invest")]
    pub fn record_dividend(
        &self,
        account_id: String,
        symbol: String,
        amount: String,
    ) -> Result<(), Failure> {
        Ok(self.0.record_dividend(&account_id, &symbol, &amount)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn record_dividend(
        &self,
        account_id: String,
        symbol: String,
        amount: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// A split on a holding: `ratio` new units for each one held.
    ///
    /// # Errors
    /// `Rejected` (`invalid_ratio`, `position_not_found`), the online
    /// errors.
    #[cfg(feature = "invest")]
    pub fn record_split(
        &self,
        account_id: String,
        symbol: String,
        ratio: String,
    ) -> Result<(), Failure> {
        Ok(self.0.record_split(&account_id, &symbol, &ratio)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn record_split(
        &self,
        account_id: String,
        symbol: String,
        ratio: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Adds an instrument to the watchlist.
    ///
    /// # Errors
    /// `Rejected` (`invalid_symbol`, `already_watched`), the online errors.
    #[cfg(feature = "invest")]
    pub fn watch(&self, symbol: String, asset_class: String) -> Result<(), Failure> {
        Ok(self.0.watch(&symbol, &asset_class)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn watch(&self, symbol: String, asset_class: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Takes an instrument off the watchlist.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn unwatch(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.unwatch(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn unwatch(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Adds or changes a recurring contribution.
    ///
    /// # Errors
    /// `InvalidAmount`; `Rejected` (`invalid_cadence`, `invalid_date`,
    /// `account_not_found`), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_recurring(&self, recurring: RecurringInput) -> Result<(), Failure> {
        Ok(self.0.save_recurring(&dutiva_core::RecurringInput {
            id: recurring.id,
            account_id: recurring.account_id,
            amount: recurring.amount,
            cadence: recurring.cadence,
            next_run_on: recurring.next_run_on,
            enabled: recurring.enabled,
        })?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_recurring(&self, recurring: RecurringInput) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Stops a recurring contribution.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn delete_recurring(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_recurring(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn delete_recurring(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The book under `shocks`, beside the book as it is.
    ///
    /// # Errors
    /// `Rejected("invalid_shock")`; a store failure.
    #[cfg(feature = "invest")]
    pub fn stress(&self, shocks: Vec<StressShock>) -> Result<Stress, Failure> {
        Ok(stress_of(self.0.stress(&shocks_in(shocks))?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn stress(&self, shocks: Vec<StressShock>) -> Result<Stress, Failure> {
        unsupported_product()
    }

    /// Keeps a "what if" by name.
    ///
    /// # Errors
    /// `Rejected` (`scenario_name`, `invalid_shock`), the online errors.
    #[cfg(feature = "invest")]
    pub fn save_scenario(&self, name: String, shocks: Vec<StressShock>) -> Result<(), Failure> {
        Ok(self.0.save_scenario(&name, &shocks_in(shocks))?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_scenario(&self, name: String, shocks: Vec<StressShock>) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets a saved "what if".
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn delete_scenario(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_scenario(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn delete_scenario(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// This year's realized gains on sales, as CSV text, in `now`'s
    /// calendar year (RFC 3339 with the device's offset).
    ///
    /// # Errors
    /// A bad time; a store failure.
    #[cfg(feature = "invest")]
    pub fn realized_csv(&self, now: String) -> Result<String, Failure> {
        Ok(self.0.realized_csv(&now)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn realized_csv(&self, now: String) -> Result<String, Failure> {
        unsupported_product()
    }

    // ── the Charter (Invest) ──────────────────────────────────────────

    /// The Charter as of `now` (RFC 3339; empty for the device's clock).
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    #[cfg(feature = "invest")]
    pub fn charter(&self, now: String) -> Result<Charter, Failure> {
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

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn charter(&self, now: String) -> Result<Charter, Failure> {
        unsupported_product()
    }

    /// Signs the draft with the holder's name (a reason from version 2).
    ///
    /// # Errors
    /// `Rejected` (`draft_not_found`, `name_required`, `reason_required`,
    /// the server's own), the online errors.
    #[cfg(feature = "invest")]
    pub fn sign_charter(
        &self,
        draft_id: String,
        name: String,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.sign_charter(&draft_id, &name, reason.as_deref())?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sign_charter(
        &self,
        draft_id: String,
        name: String,
        reason: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Signs the draft as the annual review: every test answered.
    ///
    /// # Errors
    /// `Rejected` (`review_incomplete`, `name_required`,
    /// `reason_required`, the server's own), the online errors.
    #[cfg(feature = "invest")]
    pub fn sign_charter_review(
        &self,
        draft_id: String,
        name: String,
        reason: Option<String>,
        answers: Vec<ReviewAnswer>,
    ) -> Result<(), Failure> {
        let answers: Vec<(String, String)> =
            answers.into_iter().map(|a| (a.id, a.result)).collect();
        Ok(self
            .0
            .sign_charter_review(&draft_id, &name, reason.as_deref(), &answers)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sign_charter_review(
        &self,
        draft_id: String,
        name: String,
        reason: Option<String>,
        answers: Vec<ReviewAnswer>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Confirms a risk edit once its wait is over.
    ///
    /// # Errors
    /// `Rejected` (`nothing_waiting`, `still_waiting`), the online errors.
    #[cfg(feature = "invest")]
    pub fn confirm_charter(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.confirm_charter(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn confirm_charter(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Drops a risk edit still waiting.
    ///
    /// # Errors
    /// `Rejected` (`nothing_waiting`), the online errors.
    #[cfg(feature = "invest")]
    pub fn withdraw_charter(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.withdraw_charter(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn withdraw_charter(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// How a logged decision went.
    ///
    /// # Errors
    /// `Rejected` (`bad_outcome`, `decision_not_due`, `decision_answered`),
    /// the online errors.
    #[cfg(feature = "invest")]
    pub fn answer_decision(
        &self,
        id: String,
        outcome: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.answer_decision(&id, &outcome, note.as_deref())?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn answer_decision(
        &self,
        id: String,
        outcome: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    // ── writing the Charter (Invest) ──────────────────────────────────

    /// The draft as of `now` (RFC 3339 with the holder's offset; empty for
    /// the device's clock); none when there is no draft.
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    #[cfg(feature = "invest")]
    pub fn charter_draft(&self, now: String) -> Result<Option<CharterDraft>, Failure> {
        Ok(self.0.charter_draft(&now)?.map(draft_charter_draft))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn charter_draft(&self, now: String) -> Result<Option<CharterDraft>, Failure> {
        unsupported_product()
    }

    /// Starts a draft on the server, from the Charter in force or blank.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn start_charter_draft(&self, now: String) -> Result<CharterDraft, Failure> {
        Ok(draft_charter_draft(self.0.start_charter_draft(&now)?))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn start_charter_draft(&self, now: String) -> Result<CharterDraft, Failure> {
        unsupported_product()
    }

    /// One edit to the draft, on this device at once: `set`, `add`,
    /// `remove`, `up`, `down`.
    ///
    /// # Errors
    /// `Rejected` (`no_draft`, `unknown_field`, `bad_number`, ...).
    #[cfg(feature = "invest")]
    pub fn edit_charter_draft(
        &self,
        op: String,
        path: String,
        value: String,
        now: String,
    ) -> Result<CharterDraft, Failure> {
        Ok(draft_charter_draft(
            self.0.edit_charter_draft(&op, &path, &value, &now)?,
        ))
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn edit_charter_draft(
        &self,
        op: String,
        path: String,
        value: String,
        now: String,
    ) -> Result<CharterDraft, Failure> {
        unsupported_product()
    }

    /// Sends the draft's unsent changes.
    ///
    /// # Errors
    /// The online errors; the changes stay for the next try.
    #[cfg(feature = "invest")]
    pub fn save_charter_draft(&self) -> Result<(), Failure> {
        Ok(self.0.save_charter_draft()?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_charter_draft(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes the draft; the Charter in force stays.
    ///
    /// # Errors
    /// `Rejected` (`no_draft`), the online errors.
    #[cfg(feature = "invest")]
    pub fn discard_charter_draft(&self) -> Result<(), Failure> {
        Ok(self.0.discard_charter_draft()?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn discard_charter_draft(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Tally interviews the holder on one article of the draft.
    ///
    /// # Errors
    /// `Rejected` (`unknown_article`, `interview_on_server`, `no_draft`)
    /// and `tally_send`'s.
    #[cfg(feature = "invest")]
    pub fn tally_interview(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        article: String,
    ) -> Result<TallySent, Failure> {
        let s = self
            .0
            .tally_interview(thread_id.as_deref(), &text, &lang, &article)?;
        Ok(TallySent {
            kind: s.kind,
            thread_id: s.thread_id,
            others: s.others,
        })
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn tally_interview(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        article: String,
    ) -> Result<TallySent, Failure> {
        unsupported_product()
    }

    // ── headlines (Invest) ────────────────────────────────────────────

    /// Headlines for Today (`symbol` empty) or one holding, as of `now`
    /// (RFC 3339 with the holder's offset; empty for the device's clock).
    /// `expanded` shows a holding's rows past the first ones.
    ///
    /// # Errors
    /// Another product or a bad time; a store failure.
    #[cfg(feature = "invest")]
    pub fn news(&self, symbol: String, now: String, expanded: bool) -> Result<News, Failure> {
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

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn news(&self, symbol: String, now: String, expanded: bool) -> Result<News, Failure> {
        unsupported_product()
    }

    /// Hides a publisher's headlines (through the server).
    ///
    /// # Errors
    /// `Rejected` (`source_required`), the online errors.
    #[cfg(feature = "invest")]
    pub fn mute_news_source(&self, source: String) -> Result<(), Failure> {
        Ok(self.0.mute_news_source(&source)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mute_news_source(&self, source: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Shows a muted publisher's headlines again (through the server).
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn unmute_news_source(&self, source: String) -> Result<(), Failure> {
        Ok(self.0.unmute_news_source(&source)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn unmute_news_source(&self, source: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Shows or hides hard-paywalled sources, on this device only.
    ///
    /// # Errors
    /// Another product; a store failure.
    #[cfg(feature = "invest")]
    pub fn set_show_paywalled(&self, show: bool) -> Result<(), Failure> {
        Ok(self.0.set_show_paywalled(show)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_show_paywalled(&self, show: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    // ── Tally (Invest) ────────────────────────────────────────────────

    /// Tally's tab in `lang`: conversations and the review inbox.
    ///
    /// # Errors
    /// Another product or language; a store failure.
    #[cfg(feature = "invest")]
    pub fn tally(&self, lang: String) -> Result<Tally, Failure> {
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

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn tally(&self, lang: String) -> Result<Tally, Failure> {
        unsupported_product()
    }

    /// One conversation's messages, oldest first, in `lang`.
    ///
    /// # Errors
    /// Another product or language; a store failure.
    #[cfg(feature = "invest")]
    pub fn tally_messages(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<TallyMessage>, Failure> {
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

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn tally_messages(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<TallyMessage>, Failure> {
        unsupported_product()
    }

    /// Sends a message to Tally, asked in `lang`; a crisis turn is never
    /// sent. It goes where Tally thinks (`assistant_brain`).
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`, `device_brain`,
    /// `thread_on_device`, `no_own_model`, `needs_key`, the server's own),
    /// the online errors.
    #[cfg(feature = "invest")]
    pub fn tally_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<TallySent, Failure> {
        let s = self.0.tally_send(thread_id.as_deref(), &text, &lang)?;
        Ok(TallySent {
            kind: s.kind,
            thread_id: s.thread_id,
            others: s.others,
        })
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn tally_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<TallySent, Failure> {
        unsupported_product()
    }

    // ── Where the assistant thinks (ADR-0018) ─────────────────────────

    /// Where the assistant thinks on this device: `dutiva`, `device` or
    /// `own`.
    ///
    /// # Errors
    /// A product without an assistant; a vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_brain(&self) -> Result<String, Failure> {
        Ok(self.0.assistant_brain()?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn assistant_brain(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Chooses where the assistant thinks.
    ///
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_assistant_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_assistant_brain(&brain)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_assistant_brain(&self, brain: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The person's own model, if one is kept.
    ///
    /// # Errors
    /// A product without an assistant; a vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn own_model(&self) -> Result<Option<OwnModel>, Failure> {
        Ok(self.0.own_model()?.map(OwnModel::from))
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn own_model(&self) -> Result<Option<OwnModel>, Failure> {
        unsupported_product()
    }

    /// Keeps the person's own model and key or token (`Some("")` forgets
    /// it, `None` keeps the one kept for the same address).
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`); `InvalidMessage` for an
    /// empty model name; a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_own_model(&url, &model, key)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets the person's own model and its key; the conversations kept
    /// here go too when `forget_talks`.
    ///
    /// # Errors
    /// A vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn clear_own_model(&self, forget_talks: bool) -> Result<(), Failure> {
        Ok(self.0.clear_own_model(forget_talks)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn clear_own_model(&self, forget_talks: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The models an address serves.
    ///
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`, `needs_key`), `Offline`.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn own_model_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.own_model_probe(&url, key)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn own_model_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// Builds a turn for a model on this device, after the crisis check;
    /// the person's words are filed (a crisis turn files the fixed reply,
    /// or nothing).
    ///
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`,
    /// `thread_not_found`, `dutiva_brain`); another product or language.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<AssistantTurn, Failure> {
        Ok(self
            .0
            .assistant_turn(thread_id.as_deref(), &text, &lang)?
            .into())
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn assistant_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<AssistantTurn, Failure> {
        unsupported_product()
    }

    /// Files a device model's whole reply, kept on this device only.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`), `Server` (`local_empty`); a vault
    /// write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_answer(
        &self,
        thread_id: String,
        message_id: String,
        reply: String,
    ) -> Result<AssistantReply, Failure> {
        Ok(self
            .0
            .assistant_answer(&thread_id, &message_id, &reply)?
            .into())
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn assistant_answer(
        &self,
        thread_id: String,
        message_id: String,
        reply: String,
    ) -> Result<AssistantReply, Failure> {
        unsupported_product()
    }

    /// A turn with the person's own model, streamed: `turn`, the reply's
    /// pieces as the model writes them, then `done` with the reply as
    /// filed. A crisis turn ends after `turn` and reaches no model.
    /// Cancelling the stream stops it; what arrived is filed.
    ///
    /// # Errors
    /// `Rejected` (`not_own_brain`, `empty_message`, `thread_not_found`,
    /// `needs_key`, `own_model_unreachable`, `own_model_missing`), `Server`.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_own_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        sink: StreamSink<AssistantEvent>,
    ) -> Result<(), Failure> {
        self.0
            .assistant_own_send(thread_id.as_deref(), &text, &lang, &mut |e| {
                sink.add(assistant_event(e)).is_ok()
            })?;
        Ok(())
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn assistant_own_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        sink: StreamSink<AssistantEvent>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Takes back the person's words (the model could not answer); returns
    /// them.
    ///
    /// # Errors
    /// `InvalidMessage` for words not in that thread; a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_take_back(
        &self,
        thread_id: String,
        message_id: String,
    ) -> Result<String, Failure> {
        Ok(self.0.assistant_take_back(&thread_id, &message_id)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn assistant_take_back(
        &self,
        thread_id: String,
        message_id: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// What a local model proposed in one conversation, oldest first.
    ///
    /// # Errors
    /// A vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_proposals(&self, thread_id: String) -> Result<Vec<LocalProposal>, Failure> {
        Ok(self
            .0
            .assistant_proposals(&thread_id)?
            .into_iter()
            .map(LocalProposal::from)
            .collect())
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn assistant_proposals(&self, thread_id: String) -> Result<Vec<LocalProposal>, Failure> {
        unsupported_product()
    }

    /// The person's say on one proposal: keeping a fact writes the memory;
    /// keeping a symbol only marks it (the app watches it).
    ///
    /// # Errors
    /// `Rejected` (`proposal_not_found`, `proposal_settled`); a memory's
    /// refusals.
    #[cfg(feature = "invest")]
    pub fn settle_assistant_proposal(
        &self,
        message_id: String,
        index: u32,
        keep: bool,
    ) -> Result<(), Failure> {
        Ok(self.0.settle_assistant_proposal(&message_id, index, keep)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn settle_assistant_proposal(
        &self,
        message_id: String,
        index: u32,
        keep: bool,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets one conversation kept on this device.
    ///
    /// # Errors
    /// `Rejected` (`thread_not_found`); a vault write.
    #[cfg(feature = "invest")]
    pub fn forget_assistant_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_assistant_thread(&thread_id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn forget_assistant_thread(&self, thread_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// A one-off ask for a model on this device (`greeting`, `letter` on
    /// `today`): its lines, or none when there is nothing to ask.
    ///
    /// # Errors
    /// `InvalidMessage` for an unknown ask, language or day.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_ask(
        &self,
        kind: String,
        lang: String,
        today: String,
    ) -> Result<Vec<ChatLine>, Failure> {
        Ok(self
            .0
            .assistant_ask(&kind, &lang, &today)?
            .into_iter()
            .map(|l| ChatLine {
                role: l.role,
                content: l.content,
            })
            .collect())
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn assistant_ask(
        &self,
        kind: String,
        lang: String,
        today: String,
    ) -> Result<Vec<ChatLine>, Failure> {
        unsupported_product()
    }

    /// Files a device model's answer to a one-off ask: the greeting's line,
    /// or the letter, kept.
    ///
    /// # Errors
    /// As `assistant_ask`; a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_asked(
        &self,
        kind: String,
        lang: String,
        today: String,
        reply: String,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.assistant_asked(&kind, &lang, &today, &reply)?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn assistant_asked(
        &self,
        kind: String,
        lang: String,
        today: String,
        reply: String,
    ) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// `helpful`, `incorrect`, `unclear` or `risky` on one answer.
    ///
    /// # Errors
    /// `Rejected` (`unknown_reaction`, `message_not_found`), the online
    /// errors.
    #[cfg(feature = "invest")]
    pub fn tally_react(
        &self,
        thread_id: String,
        message_id: String,
        event: String,
    ) -> Result<(), Failure> {
        Ok(self.0.tally_react(&thread_id, &message_id, &event)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn tally_react(
        &self,
        thread_id: String,
        message_id: String,
        event: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Takes back the proposals one answer filed.
    ///
    /// # Errors
    /// `Rejected` (`already_undone`), the online errors.
    #[cfg(feature = "invest")]
    pub fn tally_undo(&self, thread_id: String, message_id: String) -> Result<(), Failure> {
        Ok(self.0.tally_undo(&thread_id, &message_id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn tally_undo(&self, thread_id: String, message_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Accepts a proposal from the review inbox.
    ///
    /// # Errors
    /// `Rejected` (`suggestion_not_found`, the server's own), the online
    /// errors.
    #[cfg(feature = "invest")]
    pub fn accept_suggestion(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.accept_suggestion(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn accept_suggestion(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Dismisses a proposal.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn dismiss_suggestion(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.dismiss_suggestion(&id)?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn dismiss_suggestion(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Whether Tally can answer now.
    ///
    /// # Errors
    /// The online errors.
    #[cfg(feature = "invest")]
    pub fn tally_available(&self) -> Result<bool, Failure> {
        Ok(self.0.tally_available()?)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn tally_available(&self) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// Words in a reason, as the server counts them.
    #[frb(sync)]
    #[must_use]
    #[cfg(feature = "invest")]
    pub fn reason_words(&self, text: String) -> u32 {
        dutiva_core::trades::reason_words(&text)
    }

    #[cfg(not(feature = "invest"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn reason_words(&self, text: String) -> u32 {
        0
    }

    // ── exercises and paths (Wellness) ────────────────────────────────

    /// The guided-exercise catalogue.
    #[cfg(feature = "wellness")]
    pub fn exercises(&self) -> Result<Vec<Exercise>, Failure> {
        Ok(self.0.exercises()?.into_iter().map(exercise).collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn exercises(&self) -> Result<Vec<Exercise>, Failure> {
        unsupported_product()
    }

    /// Starts a run of an exercise; returns its id.
    #[cfg(feature = "wellness")]
    pub fn start_exercise(
        &self,
        exercise_id: String,
        proposed_by_mira: bool,
    ) -> Result<String, Failure> {
        Ok(self.0.start_exercise(&exercise_id, proposed_by_mira)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn start_exercise(
        &self,
        exercise_id: String,
        proposed_by_mira: bool,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Finishes a run, keeping what the member wrote.
    #[cfg(feature = "wellness")]
    pub fn finish_exercise(
        &self,
        run_id: String,
        answers: Vec<ExerciseAnswer>,
        closing: Option<String>,
    ) -> Result<(), Failure> {
        let answers: Vec<_> = answers
            .into_iter()
            .map(|a| dutiva_core::practice::ExerciseAnswer {
                step: a.step,
                note: a.note,
            })
            .collect();
        Ok(self
            .0
            .finish_exercise(&run_id, &answers, closing.as_deref())?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn finish_exercise(
        &self,
        run_id: String,
        answers: Vec<ExerciseAnswer>,
        closing: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The paths and the member's place on them.
    #[cfg(feature = "wellness")]
    pub fn paths(&self) -> Result<Paths, Failure> {
        Ok(paths_view(self.0.paths()?))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn paths(&self) -> Result<Paths, Failure> {
        unsupported_product()
    }

    /// Starts a path (one active at a time); returns the enrolment's id.
    #[cfg(feature = "wellness")]
    pub fn start_path(&self, path_id: String) -> Result<String, Failure> {
        Ok(self.0.start_path(&path_id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn start_path(&self, path_id: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Checks or unchecks a step of the active path.
    #[cfg(feature = "wellness")]
    pub fn set_path_step(
        &self,
        enrollment_id: String,
        position: u32,
        done: bool,
    ) -> Result<(), Failure> {
        Ok(self.0.set_path_step(&enrollment_id, position, done)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_path_step(
        &self,
        enrollment_id: String,
        position: u32,
        done: bool,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Leaves the active path.
    #[cfg(feature = "wellness")]
    pub fn leave_path(&self, enrollment_id: String) -> Result<(), Failure> {
        Ok(self.0.leave_path(&enrollment_id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn leave_path(&self, enrollment_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Starts an exercise Mira suggested, on the member's yes.
    #[cfg(feature = "wellness")]
    pub fn keep_mira_exercise(
        &self,
        message_id: String,
        index: u32,
    ) -> Result<ExerciseRun, Failure> {
        let (run_id, e) = self.0.keep_mira_exercise(&message_id, index)?;
        Ok(ExerciseRun {
            run_id,
            exercise: exercise(e),
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn keep_mira_exercise(
        &self,
        message_id: String,
        index: u32,
    ) -> Result<ExerciseRun, Failure> {
        unsupported_product()
    }

    /// Starts a path Mira suggested, on the member's yes.
    #[cfg(feature = "wellness")]
    pub fn keep_mira_path(&self, message_id: String, index: u32) -> Result<String, Failure> {
        Ok(self.0.keep_mira_path(&message_id, index)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn keep_mira_path(&self, message_id: String, index: u32) -> Result<String, Failure> {
        unsupported_product()
    }

    // ── the community (Wellness) ──────────────────────────────────────

    /// The member's handle, standing and rooms.
    #[cfg(feature = "wellness")]
    pub fn community_me(&self) -> Result<CommunityMe, Failure> {
        let m = self.0.community_me()?;
        Ok(CommunityMe {
            handle: m.handle,
            handle_status: m.handle_status,
            tier: m.tier,
            muted_until: m.muted_until,
            suspended: m.suspended,
            joined: m.joined,
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn community_me(&self) -> Result<CommunityMe, Failure> {
        unsupported_product()
    }

    /// The rooms, in order.
    #[cfg(feature = "wellness")]
    pub fn spaces(&self) -> Result<Vec<CommunitySpace>, Failure> {
        Ok(self.0.spaces()?.into_iter().map(community_space).collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn spaces(&self) -> Result<Vec<CommunitySpace>, Failure> {
        unsupported_product()
    }

    /// Joins or leaves a room.
    #[cfg(feature = "wellness")]
    pub fn set_space_joined(&self, space_id: String, joined: bool) -> Result<(), Failure> {
        Ok(self.0.set_space_joined(&space_id, joined)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_space_joined(&self, space_id: String, joined: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// A room's threads, 30 at a time.
    /// The server's fixed topic list, in order.
    #[cfg(feature = "wellness")]
    pub fn topic_list(&self) -> Result<Vec<CommunityTopic>, Failure> {
        Ok(self
            .0
            .topic_list()?
            .into_iter()
            .map(|t| CommunityTopic {
                key: t.key,
                name_en: t.name_en,
                name_fr: t.name_fr,
                position: t.position,
            })
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn topic_list(&self) -> Result<Vec<CommunityTopic>, Failure> {
        unsupported_product()
    }

    /// The member's topics, oldest first — never sent anywhere.
    #[cfg(feature = "wellness")]
    pub fn topics(&self) -> Result<Vec<TopicView>, Failure> {
        Ok(self
            .0
            .topics()?
            .into_iter()
            .map(|t| TopicView {
                key: t.key,
                source: t.source,
                created_at: t.created_at,
            })
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn topics(&self) -> Result<Vec<TopicView>, Failure> {
        unsupported_product()
    }

    /// The "not interested" keys.
    #[cfg(feature = "wellness")]
    pub fn topic_blocks(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.topic_blocks()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn topic_blocks(&self) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// Pick a topic (`source` `member` or `mira`).
    #[cfg(feature = "wellness")]
    pub fn add_topic(&self, key: String, source: String) -> Result<(), Failure> {
        Ok(self.0.add_topic(&key, &source)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn add_topic(&self, key: String, source: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Take a topic off.
    #[cfg(feature = "wellness")]
    pub fn remove_topic(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.remove_topic(&key)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn remove_topic(&self, key: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// "Not interested in this topic".
    #[cfg(feature = "wellness")]
    pub fn block_topic(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.block_topic(&key)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn block_topic(&self, key: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Undo a "not interested".
    #[cfg(feature = "wellness")]
    pub fn unblock_topic(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.unblock_topic(&key)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn unblock_topic(&self, key: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// For you, ranked on the device.
    #[cfg(feature = "wellness")]
    pub fn for_you(&self) -> Result<Vec<RankedPost>, Failure> {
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

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn for_you(&self) -> Result<Vec<RankedPost>, Failure> {
        unsupported_product()
    }

    /// Today's private moments, in priority order.
    #[cfg(feature = "wellness")]
    pub fn moments(&self, today: String) -> Result<Vec<PrivateMomentView>, Failure> {
        Ok(self
            .0
            .moments(&today)?
            .into_iter()
            .map(private_moment)
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn moments(&self, today: String) -> Result<Vec<PrivateMomentView>, Failure> {
        unsupported_product()
    }

    /// For you, whole: ranked posts with private moments woven in.
    #[cfg(feature = "wellness")]
    pub fn for_you_feed(&self, today: String) -> Result<Vec<FeedItemView>, Failure> {
        Ok(self
            .0
            .for_you_feed(&today)?
            .into_iter()
            .map(feed_item)
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn for_you_feed(&self, today: String) -> Result<Vec<FeedItemView>, Failure> {
        unsupported_product()
    }

    #[cfg(feature = "wellness")]
    pub fn following_feed(&self, today: String) -> Result<Vec<FeedItemView>, Failure> {
        Ok(self
            .0
            .following_feed(&today)?
            .into_iter()
            .map(feed_item)
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn following_feed(&self, today: String) -> Result<Vec<FeedItemView>, Failure> {
        unsupported_product()
    }

    /// Following's next older page, thirty posts per tap.
    #[cfg(feature = "wellness")]
    pub fn following_feed_page(
        &self,
        today: String,
        before: Option<String>,
    ) -> Result<Vec<FeedItemView>, Failure> {
        Ok(self
            .0
            .following_feed_page(&today, before.as_deref())?
            .into_iter()
            .map(feed_item)
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn following_feed_page(
        &self,
        today: String,
        before: Option<String>,
    ) -> Result<Vec<FeedItemView>, Failure> {
        unsupported_product()
    }

    /// Today's shared check-in row: the member's own circle first.
    #[cfg(feature = "wellness")]
    pub fn shared_checkins(&self) -> Result<Vec<SharedCheckin>, Failure> {
        Ok(self
            .0
            .shared_checkins()?
            .into_iter()
            .map(shared_checkin)
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn shared_checkins(&self) -> Result<Vec<SharedCheckin>, Failure> {
        unsupported_product()
    }

    /// Marks a circle opened; kept on this device only.
    #[cfg(feature = "wellness")]
    pub fn mark_checkin_opened(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.mark_checkin_opened(&id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mark_checkin_opened(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Shares today's check-in to the row; the server decides its status.
    #[cfg(feature = "wellness")]
    pub fn share_checkin(
        &self,
        mood: String,
        line: Option<String>,
        lang: String,
    ) -> Result<PostOutcome, Failure> {
        let out = self.0.share_checkin(&mood, line.as_deref(), &lang)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn share_checkin(
        &self,
        mood: String,
        line: Option<String>,
        lang: String,
    ) -> Result<PostOutcome, Failure> {
        unsupported_product()
    }

    /// Holds a shared check-in, or unholds it.
    #[cfg(feature = "wellness")]
    pub fn set_checkin_held(&self, checkin_id: String, held: bool) -> Result<(), Failure> {
        Ok(self.0.set_checkin_held(&checkin_id, held)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_checkin_held(&self, checkin_id: String, held: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Takes the member's own shared check-in down.
    #[cfg(feature = "wellness")]
    pub fn take_down_checkin(&self, checkin_id: String) -> Result<(), Failure> {
        Ok(self.0.take_down_checkin(&checkin_id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn take_down_checkin(&self, checkin_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// A handle's profile, with shared milestones and posts.
    #[cfg(feature = "wellness")]
    pub fn profile(&self, handle: String) -> Result<CommunityProfile, Failure> {
        Ok(community_profile(self.0.profile(&handle)?))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn profile(&self, handle: String) -> Result<CommunityProfile, Failure> {
        unsupported_product()
    }

    /// Follows a handle, or unfollows it. Quiet — they are never told.
    #[cfg(feature = "wellness")]
    pub fn set_handle_following(&self, handle: String, following: bool) -> Result<(), Failure> {
        Ok(self.0.set_handle_following(&handle, following)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_handle_following(&self, handle: String, following: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Blocks a handle, or unblocks it. Quiet — they are never told.
    #[cfg(feature = "wellness")]
    pub fn set_handle_blocked(&self, handle: String, blocked: bool) -> Result<(), Failure> {
        Ok(self.0.set_handle_blocked(&handle, blocked)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_handle_blocked(&self, handle: String, blocked: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Shares a vault milestone as its own kind of post.
    #[cfg(feature = "wellness")]
    pub fn share_milestone(
        &self,
        space_id: String,
        milestone_id: String,
        audience: String,
    ) -> Result<PostOutcome, Failure> {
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

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn share_milestone(
        &self,
        space_id: String,
        milestone_id: String,
        audience: String,
    ) -> Result<PostOutcome, Failure> {
        unsupported_product()
    }

    /// Saves the profile's one about line; the server moderates it.
    #[cfg(feature = "wellness")]
    pub fn set_about(&self, about: String) -> Result<PostOutcome, Failure> {
        let out = self.0.set_about(&about)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_about(&self, about: String) -> Result<PostOutcome, Failure> {
        unsupported_product()
    }

    /// Whether "Private moments in my feed" is on.
    #[cfg(feature = "wellness")]
    pub fn private_moments_on(&self) -> Result<bool, Failure> {
        Ok(self.0.private_moments_on()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn private_moments_on(&self) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// Turns private moments in the feed on or off.
    #[cfg(feature = "wellness")]
    pub fn set_private_moments_on(&self, on: bool) -> Result<(), Failure> {
        Ok(self.0.set_private_moments_on(on)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_private_moments_on(&self, on: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The milestones the member marked in Story, newest first.
    #[cfg(feature = "wellness")]
    pub fn milestones(&self) -> Result<Vec<MilestoneView>, Failure> {
        Ok(self
            .0
            .milestones()?
            .into_iter()
            .map(|m| MilestoneView {
                id: m.id,
                text: m.text,
                day: m.day,
                created_at: m.created_at,
                shared_post_id: m.shared_post_id,
            })
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn milestones(&self) -> Result<Vec<MilestoneView>, Failure> {
        unsupported_product()
    }

    /// Marks a milestone: the member's words and the day they chose.
    #[cfg(feature = "wellness")]
    pub fn mark_milestone(&self, text: String, day: String) -> Result<String, Failure> {
        Ok(self.0.mark_milestone(&text, &day)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mark_milestone(&self, text: String, day: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Takes a milestone mark off.
    #[cfg(feature = "wellness")]
    pub fn unmark_milestone(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.unmark_milestone(&id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn unmark_milestone(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Notes the milestone became a post.
    #[cfg(feature = "wellness")]
    pub fn milestone_shared(&self, id: String, post_id: String) -> Result<(), Failure> {
        Ok(self.0.milestone_shared(&id, &post_id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn milestone_shared(&self, id: String, post_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Holds a post, or unholds it — the feed's one gesture.
    #[cfg(feature = "wellness")]
    pub fn set_post_held(&self, post_id: String, held: bool) -> Result<(), Failure> {
        Ok(self.0.set_post_held(&post_id, held)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_post_held(&self, post_id: String, held: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Saves a post to the private shelf, or takes it off.
    #[cfg(feature = "wellness")]
    pub fn set_post_saved(&self, post_id: String, saved: bool) -> Result<(), Failure> {
        Ok(self.0.set_post_saved(&post_id, saved)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_post_saved(&self, post_id: String, saved: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The shelf: saved posts, newest save first.
    #[cfg(feature = "wellness")]
    pub fn saved_posts(&self) -> Result<Vec<CommunityPost>, Failure> {
        Ok(self
            .0
            .saved_posts()?
            .into_iter()
            .map(community_post)
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn saved_posts(&self) -> Result<Vec<CommunityPost>, Failure> {
        unsupported_product()
    }

    /// Muted handles, on the device.
    #[cfg(feature = "wellness")]
    pub fn muted_handles(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.muted_handles()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn muted_handles(&self) -> Result<Vec<String>, Failure> {
        unsupported_product()
    }

    /// Mutes a handle, or unmutes it. Quiet — they are never told.
    #[cfg(feature = "wellness")]
    pub fn set_handle_muted(&self, handle: String, muted: bool) -> Result<(), Failure> {
        Ok(self.0.set_handle_muted(&handle, muted)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_handle_muted(&self, handle: String, muted: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    #[cfg(feature = "wellness")]
    pub fn threads(
        &self,
        space_id: String,
        before: Option<String>,
    ) -> Result<Vec<CommunityPost>, Failure> {
        Ok(self
            .0
            .threads(&space_id, before.as_deref())?
            .into_iter()
            .map(community_post)
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn threads(
        &self,
        space_id: String,
        before: Option<String>,
    ) -> Result<Vec<CommunityPost>, Failure> {
        unsupported_product()
    }

    /// A thread with its replies.
    #[cfg(feature = "wellness")]
    pub fn thread(&self, post_id: String) -> Result<CommunityThread, Failure> {
        let (first, replies) = self.0.thread(&post_id)?;
        Ok(CommunityThread {
            first: community_post(first),
            replies: replies.into_iter().map(community_post).collect(),
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn thread(&self, post_id: String) -> Result<CommunityThread, Failure> {
        unsupported_product()
    }

    /// Chooses the member's handle.
    #[cfg(feature = "wellness")]
    pub fn create_handle(&self, handle: String) -> Result<(), Failure> {
        Ok(self.0.create_handle(&handle)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn create_handle(&self, handle: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Posts or replies; the server decides what happens to it.
    #[cfg(feature = "wellness")]
    pub fn post(
        &self,
        space_id: String,
        parent_id: Option<String>,
        body: String,
        media_path: Option<String>,
        audience: String,
    ) -> Result<PostOutcome, Failure> {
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

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn post(
        &self,
        space_id: String,
        parent_id: Option<String>,
        body: String,
        media_path: Option<String>,
        audience: String,
    ) -> Result<PostOutcome, Failure> {
        unsupported_product()
    }

    /// Published posts in a room containing the words (two characters or more).
    #[cfg(feature = "wellness")]
    pub fn search_room(
        &self,
        space_id: String,
        query: String,
    ) -> Result<Vec<CommunityPost>, Failure> {
        Ok(self
            .0
            .search_room(&space_id, &query)?
            .into_iter()
            .map(community_post)
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn search_room(
        &self,
        space_id: String,
        query: String,
    ) -> Result<Vec<CommunityPost>, Failure> {
        unsupported_product()
    }

    /// Shares a check-in's note to the public square; the server decides it.
    #[cfg(feature = "wellness")]
    pub fn share_to_square(&self, note: String) -> Result<PostOutcome, Failure> {
        let o = self.0.share_to_square(&note)?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn share_to_square(&self, note: String) -> Result<PostOutcome, Failure> {
        unsupported_product()
    }

    /// Changes the words of the member's own post; the server decides again.
    #[cfg(feature = "wellness")]
    pub fn edit_post(&self, post_id: String, body: String) -> Result<PostOutcome, Failure> {
        let o = self.0.edit_post(&post_id, &body)?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn edit_post(&self, post_id: String, body: String) -> Result<PostOutcome, Failure> {
        unsupported_product()
    }

    /// Asks a person to look again (`post`, `note` or `request`).
    #[cfg(feature = "wellness")]
    pub fn appeal(&self, kind: String, id: String, note: Option<String>) -> Result<(), Failure> {
        Ok(self.0.appeal(&kind, &id, note.as_deref())?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn appeal(&self, kind: String, id: String, note: Option<String>) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The community on Today: the square's newest posts by people, this
    /// week's count, and up to two joined rooms' newest.
    #[cfg(feature = "wellness")]
    pub fn community_pulse(&self) -> Result<CommunityPulse, Failure> {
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

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn community_pulse(&self) -> Result<CommunityPulse, Failure> {
        unsupported_product()
    }

    /// Whether the house bot's posts are hidden ("Bot replies" off).
    #[cfg(feature = "wellness")]
    pub fn hide_bots(&self) -> Result<bool, Failure> {
        Ok(self.0.hide_bots()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hide_bots(&self) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// Hides or shows the house bot's posts (the device keeps it at once).
    #[cfg(feature = "wellness")]
    pub fn set_hide_bots(&self, hidden: bool) -> Result<(), Failure> {
        Ok(self.0.set_hide_bots(hidden)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_hide_bots(&self, hidden: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes one of the member's own posts.
    #[cfg(feature = "wellness")]
    pub fn delete_post(&self, post_id: String) -> Result<(), Failure> {
        Ok(self.0.delete_post(&post_id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn delete_post(&self, post_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Reports a post.
    #[cfg(feature = "wellness")]
    pub fn report_post(
        &self,
        post_id: String,
        reason: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.report_post(&post_id, &reason, note.as_deref())?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn report_post(
        &self,
        post_id: String,
        reason: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    // ── private notes, photos, the library (Wellness) ─────────────────

    /// The notes inbox.
    #[cfg(feature = "wellness")]
    pub fn notes(&self) -> Result<NotesInbox, Failure> {
        let n = self.0.notes()?;
        Ok(NotesInbox {
            incoming: n.incoming.into_iter().map(note_request).collect(),
            sent: n.sent.into_iter().map(note_request).collect(),
            threads: n
                .threads
                .into_iter()
                .map(|t| NoteThread {
                    id: t.id,
                    other_handle: t.other_handle,
                    last_at: t.last_at,
                    last_from_them: t.last_from_them,
                })
                .collect(),
            blocked: n
                .blocked
                .into_iter()
                .map(|b| BlockedMember {
                    key: b.key,
                    handle: b.handle,
                })
                .collect(),
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn notes(&self) -> Result<NotesInbox, Failure> {
        unsupported_product()
    }

    /// A thread's notes, oldest first; older with `before`.
    #[cfg(feature = "wellness")]
    pub fn note_thread(
        &self,
        thread_id: String,
        before: Option<String>,
    ) -> Result<NoteThreadView, Failure> {
        let v = self.0.note_thread(&thread_id, before.as_deref())?;
        Ok(NoteThreadView {
            other_handle: v.other_handle,
            blocked: v.blocked,
            has_more: v.has_more,
            messages: v
                .messages
                .into_iter()
                .map(|m| NoteMessage {
                    id: m.id,
                    handle_text: m.handle_text,
                    body: m.body,
                    status: m.status,
                    status_reason: m.status_reason,
                    mine: m.mine,
                    created_at: m.created_at,
                    media_path: m.media_path,
                })
                .collect(),
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn note_thread(
        &self,
        thread_id: String,
        before: Option<String>,
    ) -> Result<NoteThreadView, Failure> {
        unsupported_product()
    }

    /// Asks to write to a post's author.
    #[cfg(feature = "wellness")]
    pub fn request_note(
        &self,
        post_id: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<NoteRequestOutcome, Failure> {
        let o = self
            .0
            .request_note(&post_id, &body, media_path.as_deref())?;
        Ok(NoteRequestOutcome {
            status: o.status,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn request_note(
        &self,
        post_id: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<NoteRequestOutcome, Failure> {
        unsupported_product()
    }

    /// Asks to write to a handle directly, from a profile or check-in.
    #[cfg(feature = "wellness")]
    pub fn request_note_to_handle(
        &self,
        handle: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<NoteRequestOutcome, Failure> {
        let o = self
            .0
            .request_note_to_handle(&handle, &body, media_path.as_deref())?;
        Ok(NoteRequestOutcome {
            status: o.status,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn request_note_to_handle(
        &self,
        handle: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<NoteRequestOutcome, Failure> {
        unsupported_product()
    }

    /// Accepts a request (the new thread's id) or lets it go.
    #[cfg(feature = "wellness")]
    pub fn respond_note(
        &self,
        request_id: String,
        accept: bool,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.respond_note(&request_id, accept)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn respond_note(
        &self,
        request_id: String,
        accept: bool,
    ) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// Sends a note; the server decides it.
    #[cfg(feature = "wellness")]
    pub fn send_note(
        &self,
        thread_id: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<PostOutcome, Failure> {
        let o = self.0.send_note(&thread_id, &body, media_path.as_deref())?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn send_note(
        &self,
        thread_id: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<PostOutcome, Failure> {
        unsupported_product()
    }

    /// Blocks the other member in a thread.
    #[cfg(feature = "wellness")]
    pub fn block_in_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.block_in_thread(&thread_id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn block_in_thread(&self, thread_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Unblocks someone, by the inbox's key.
    #[cfg(feature = "wellness")]
    pub fn unblock(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.unblock(&key)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn unblock(&self, key: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Reports a note.
    #[cfg(feature = "wellness")]
    pub fn report_note(
        &self,
        message_id: String,
        reason: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.report_note(&message_id, &reason, note.as_deref())?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn report_note(
        &self,
        message_id: String,
        reason: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Uploads a photo the member picked (re-encoded, no metadata); its path.
    #[cfg(feature = "wellness")]
    pub fn upload_photo(&self, bytes: Vec<u8>) -> Result<String, Failure> {
        Ok(self.0.upload_photo(&bytes)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn upload_photo(&self, bytes: Vec<u8>) -> Result<String, Failure> {
        unsupported_product()
    }

    /// A link to show a photo, good for an hour.
    #[cfg(feature = "wellness")]
    pub fn photo_url(&self, path: String) -> Result<String, Failure> {
        Ok(self.0.photo_url(&path)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn photo_url(&self, path: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// The Knowledge Centre's topics (members see published ones only).
    #[cfg(feature = "wellness")]
    pub fn knowledge_topics(&self) -> Result<Vec<KnowledgeTopic>, Failure> {
        Ok(self
            .0
            .knowledge_topics()?
            .into_iter()
            .map(knowledge_topic)
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn knowledge_topics(&self) -> Result<Vec<KnowledgeTopic>, Failure> {
        unsupported_product()
    }

    /// Whether the member is staff (the way to the review desk).
    #[cfg(feature = "wellness")]
    pub fn knowledge_staff(&self) -> Result<bool, Failure> {
        Ok(self.0.knowledge_staff()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn knowledge_staff(&self) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// The review desk (staff only).
    #[cfg(feature = "wellness")]
    pub fn knowledge_review(&self) -> Result<ReviewDesk, Failure> {
        Ok(review_desk(self.0.knowledge_review()?))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn knowledge_review(&self) -> Result<ReviewDesk, Failure> {
        unsupported_product()
    }

    /// Decides one item: approve, publish, send back (with a note), retire.
    #[cfg(feature = "wellness")]
    pub fn review_knowledge_item(
        &self,
        kind: String,
        key: String,
        action: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .review_knowledge_item(&kind, &key, &action, note.as_deref())?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn review_knowledge_item(
        &self,
        kind: String,
        key: String,
        action: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The library's reads in `lang`.
    #[cfg(feature = "wellness")]
    pub fn library_reads(&self, lang: String) -> Result<Vec<LibraryRead>, Failure> {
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

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn library_reads(&self, lang: String) -> Result<Vec<LibraryRead>, Failure> {
        unsupported_product()
    }

    // ── the field guide (Wellness) ───────────────────────────────────

    /// The member's field guide.
    #[cfg(feature = "wellness")]
    pub fn guide(&self) -> Result<Guide, Failure> {
        Ok(guide_view(self.0.guide()?))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn guide(&self) -> Result<Guide, Failure> {
        unsupported_product()
    }

    /// Adds a line in the member's words; returns its id. `kind` defaults
    /// to the section's first, `mode` (s4 only) to steady.
    #[cfg(feature = "wellness")]
    pub fn add_guide_line(
        &self,
        section: String,
        kind: Option<String>,
        body: String,
        mode: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .add_guide_line(&section, kind.as_deref(), &body, mode.as_deref())?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn add_guide_line(
        &self,
        section: String,
        kind: Option<String>,
        body: String,
        mode: Option<String>,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Changes a line's words and kind; new words re-affirm it.
    #[cfg(feature = "wellness")]
    pub fn edit_guide_line(&self, id: String, body: String, kind: String) -> Result<(), Failure> {
        Ok(self.0.edit_guide_line(&id, &body, &kind)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn edit_guide_line(&self, id: String, body: String, kind: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// "Still true?" — yes.
    #[cfg(feature = "wellness")]
    pub fn affirm_guide_line(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.affirm_guide_line(&id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn affirm_guide_line(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Points a line at one thing, or at nothing when both are `None`.
    #[cfg(feature = "wellness")]
    pub fn set_guide_line_link(
        &self,
        id: String,
        link_type: Option<String>,
        link_ref: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .set_guide_line_link(&id, link_type.as_deref(), link_ref.as_deref())?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_guide_line_link(
        &self,
        id: String,
        link_type: Option<String>,
        link_ref: Option<String>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Pairs a move in s5 with the sign it answers, or unpairs it.
    #[cfg(feature = "wellness")]
    pub fn pair_guide_line(&self, id: String, sign_id: Option<String>) -> Result<(), Failure> {
        Ok(self.0.pair_guide_line(&id, sign_id.as_deref())?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn pair_guide_line(&self, id: String, sign_id: Option<String>) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The glance for the seven days ending `today`.
    #[cfg(feature = "wellness")]
    pub fn glance(&self, today: String) -> Result<Glance, Failure> {
        let g = self.0.glance(&today)?;
        Ok(Glance {
            week: g
                .week
                .into_iter()
                .map(|d| GlanceDay {
                    day: d.day,
                    mood: d.mood,
                })
                .collect(),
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

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn glance(&self, today: String) -> Result<Glance, Failure> {
        unsupported_product()
    }

    /// "Your days": earlier days with a check-in, a habit kept or a journal
    /// entry, and today for its entries; newest first. `offset_minutes` is
    /// the member's offset east of UTC.
    #[cfg(feature = "wellness")]
    pub fn your_days(
        &self,
        today: String,
        count: u32,
        offset_minutes: i32,
    ) -> Result<Vec<DayCard>, Failure> {
        Ok(self
            .0
            .your_days(&today, count, offset_minutes)?
            .into_iter()
            .map(|d| DayCard {
                day: d.day,
                mood: d.mood,
                energy: d.energy,
                note: d.note,
                day_mode: d.day_mode,
                kept: d.kept,
                entries: d.entries.into_iter().map(journal_entry).collect(),
            })
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn your_days(
        &self,
        today: String,
        count: u32,
        offset_minutes: i32,
    ) -> Result<Vec<DayCard>, Failure> {
        unsupported_product()
    }

    /// The journal, newest first.
    #[cfg(feature = "wellness")]
    pub fn journal_entries(&self) -> Result<Vec<JournalEntry>, Failure> {
        Ok(self
            .0
            .journal_entries()?
            .into_iter()
            .map(journal_entry)
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn journal_entries(&self) -> Result<Vec<JournalEntry>, Failure> {
        unsupported_product()
    }

    /// Writes a private journal entry; its id.
    #[cfg(feature = "wellness")]
    pub fn add_journal_entry(&self, body: String) -> Result<String, Failure> {
        Ok(self.0.add_journal_entry(&body)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn add_journal_entry(&self, body: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Replaces an entry's words.
    #[cfg(feature = "wellness")]
    pub fn edit_journal_entry(&self, id: String, body: String) -> Result<(), Failure> {
        Ok(self.0.edit_journal_entry(&id, &body)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn edit_journal_entry(&self, id: String, body: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Lets Mira read an entry, or takes that back.
    #[cfg(feature = "wellness")]
    pub fn share_journal_entry(&self, id: String, shared: bool) -> Result<(), Failure> {
        Ok(self.0.share_journal_entry(&id, shared)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn share_journal_entry(&self, id: String, shared: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Deletes an entry.
    #[cfg(feature = "wellness")]
    pub fn delete_journal_entry(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_journal_entry(&id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn delete_journal_entry(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// This week's Sunday letter; on a Sunday with `write`, Mira writes it.
    #[cfg(feature = "wellness")]
    pub fn sunday_letter(
        &self,
        today: String,
        lang: String,
        write: bool,
    ) -> Result<Option<Letter>, Failure> {
        Ok(self.0.sunday_letter(&today, &lang, write)?.map(|l| Letter {
            week_key: l.week_key,
            body: l.body,
            lang: l.lang,
        }))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sunday_letter(
        &self,
        today: String,
        lang: String,
        write: bool,
    ) -> Result<Option<Letter>, Failure> {
        unsupported_product()
    }

    /// Your record, newest first.
    #[cfg(feature = "wellness")]
    pub fn record_items(&self) -> Result<Vec<RecordItem>, Failure> {
        Ok(self
            .0
            .record_items()?
            .into_iter()
            .map(|i| RecordItem {
                id: i.id,
                kind: i.kind,
                title: i.title,
                note: i.note,
                occurred_on: i.occurred_on,
                mira_shared: i.mira_shared,
                created_at: i.created_at,
                pending_sync: i.pending_sync,
            })
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn record_items(&self) -> Result<Vec<RecordItem>, Failure> {
        unsupported_product()
    }

    /// Adds an item to Your record; its id.
    #[cfg(feature = "wellness")]
    pub fn add_record_item(
        &self,
        kind: String,
        title: String,
        note: Option<String>,
        occurred_on: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .add_record_item(&kind, &title, note.as_deref(), occurred_on.as_deref())?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn add_record_item(
        &self,
        kind: String,
        title: String,
        note: Option<String>,
        occurred_on: Option<String>,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Lets Mira read a record item, or takes that back.
    #[cfg(feature = "wellness")]
    pub fn share_record_item(&self, id: String, shared: bool) -> Result<(), Failure> {
        Ok(self.0.share_record_item(&id, shared)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn share_record_item(&self, id: String, shared: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Removes a record item.
    #[cfg(feature = "wellness")]
    pub fn remove_record_item(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.remove_record_item(&id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn remove_record_item(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The name on the member's account, if they gave one.
    #[cfg(feature = "wellness")]
    pub fn member_name(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.member_name()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn member_name(&self) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// What the product's speech service can do.
    #[cfg(feature = "wellness")]
    pub fn voice_caps(&self) -> Result<VoiceCaps, Failure> {
        let c = self.0.voice_caps()?;
        Ok(VoiceCaps {
            stt: c.stt,
            tts: c.tts,
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn voice_caps(&self) -> Result<VoiceCaps, Failure> {
        unsupported_product()
    }

    /// One phrase (16-bit mono PCM at `sample_rate`) to text, through the
    /// product's own service; nothing is kept.
    #[cfg(feature = "wellness")]
    pub fn transcribe(
        &self,
        pcm: Vec<u8>,
        sample_rate: u32,
        lang: String,
    ) -> Result<String, Failure> {
        Ok(self.0.transcribe(&pcm, sample_rate, &lang)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn transcribe(
        &self,
        pcm: Vec<u8>,
        sample_rate: u32,
        lang: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// A text said aloud by the product's own service: the audio.
    #[cfg(feature = "wellness")]
    pub fn synthesize(&self, text: String, lang: String) -> Result<Vec<u8>, Failure> {
        Ok(self.0.synthesize(&text, &lang)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn synthesize(&self, text: String, lang: String) -> Result<Vec<u8>, Failure> {
        unsupported_product()
    }

    /// How many pages, record items and check-ins Mira may read, on this
    /// device (S7: the count includes check-ins, and a part whose
    /// journey switch is off counts nothing).
    #[cfg(feature = "wellness")]
    pub fn shared_with_mira_count(&self) -> Result<u32, Failure> {
        Ok(self.0.shared_with_mira_count()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn shared_with_mira_count(&self) -> Result<u32, Failure> {
        unsupported_product()
    }

    /// Stops Mira reading every page, record item and check-in; how many
    /// there were.
    #[cfg(feature = "wellness")]
    pub fn stop_sharing_everything(&self) -> Result<u32, Failure> {
        Ok(self.0.stop_sharing_everything()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn stop_sharing_everything(&self) -> Result<u32, Failure> {
        unsupported_product()
    }

    /// Which parts of the journey Mira may read (S7).
    #[cfg(feature = "wellness")]
    pub fn journey_privacy(&self) -> Result<JourneyPrivacy, Failure> {
        Ok(journey_privacy(self.0.journey_privacy()?))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn journey_privacy(&self) -> Result<JourneyPrivacy, Failure> {
        unsupported_product()
    }

    /// Opens or closes one part of the journey to Mira (S7).
    #[cfg(feature = "wellness")]
    pub fn set_journey_privacy(&self, part: String, allowed: bool) -> Result<(), Failure> {
        Ok(self.0.set_journey_privacy(&part, allowed)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_journey_privacy(&self, part: String, allowed: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Whether Mira may use services outside Canada (online).
    #[cfg(feature = "wellness")]
    pub fn cloud_ai_consent(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_consent()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn cloud_ai_consent(&self) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// Gives or takes back consent to services outside Canada.
    #[cfg(feature = "wellness")]
    pub fn set_cloud_ai_consent(&self, allow: bool) -> Result<(), Failure> {
        Ok(self.0.set_cloud_ai_consent(allow)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_cloud_ai_consent(&self, allow: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// A copy of everything the member owns, as JSON.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn export_data(&self) -> Result<String, Failure> {
        Ok(self.0.export_data()?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn export_data(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Erases the account on the server, then forgets this device's copy.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn delete_account(&self) -> Result<(), Failure> {
        Ok(self.0.delete_account()?)
    }

    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn delete_account(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Makes reviewed knowledge findable by Mira; how many are left.
    #[cfg(feature = "wellness")]
    pub fn index_reviewed_knowledge(&self) -> Result<u32, Failure> {
        Ok(self.0.index_reviewed_knowledge()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn index_reviewed_knowledge(&self) -> Result<u32, Failure> {
        unsupported_product()
    }

    /// The member's reminder settings, or the web's defaults.
    #[cfg(feature = "wellness")]
    pub fn reminder_prefs(&self) -> Result<ReminderPrefs, Failure> {
        let p = self.0.reminder_prefs()?;
        Ok(ReminderPrefs {
            checkin: p.checkin,
            habits: p.habits,
            time_local: p.time_local,
            days: p.days,
            quiet_until: p.quiet_until,
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn reminder_prefs(&self) -> Result<ReminderPrefs, Failure> {
        unsupported_product()
    }

    /// Saves the member's reminder settings.
    #[cfg(feature = "wellness")]
    pub fn save_reminder_prefs(&self, prefs: ReminderPrefs) -> Result<(), Failure> {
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

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_reminder_prefs(&self, prefs: ReminderPrefs) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Keeps where to reach this browser or device for reminders: its push
    /// endpoint and keys.
    #[cfg(feature = "wellness")]
    pub fn save_push_endpoint(
        &self,
        endpoint: String,
        p256dh: String,
        auth: String,
    ) -> Result<(), Failure> {
        Ok(self.0.save_push_endpoint(&endpoint, &p256dh, &auth)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_push_endpoint(
        &self,
        endpoint: String,
        p256dh: String,
        auth: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets a push endpoint on the server.
    #[cfg(feature = "wellness")]
    pub fn drop_push_endpoint(&self, endpoint: String) -> Result<(), Failure> {
        Ok(self.0.drop_push_endpoint(&endpoint)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn drop_push_endpoint(&self, endpoint: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Keeps a native device's push address (`apns` or `fcm`), saved
    /// again whenever the OS rotates the token.
    #[cfg(feature = "wellness")]
    pub fn save_device_token(&self, platform: String, token: String) -> Result<(), Failure> {
        Ok(self.0.save_device_token(&platform, &token)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_device_token(&self, platform: String, token: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets a native device's push address.
    #[cfg(feature = "wellness")]
    pub fn drop_device_token(&self, token: String) -> Result<(), Failure> {
        Ok(self.0.drop_device_token(&token)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn drop_device_token(&self, token: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The member's habits, each ticked or not on `day`.
    #[cfg(feature = "wellness")]
    pub fn habits(&self, day: String) -> Result<Vec<Habit>, Failure> {
        Ok(self
            .0
            .habits(&day)?
            .into_iter()
            .map(|h| Habit {
                id: h.id,
                name: h.name,
                small_version: h.small_version,
                done: h.done,
                pending_sync: h.pending_sync,
            })
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn habits(&self, day: String) -> Result<Vec<Habit>, Failure> {
        unsupported_product()
    }

    /// Adds a habit; its id.
    #[cfg(feature = "wellness")]
    pub fn add_habit(&self, name: String) -> Result<String, Failure> {
        Ok(self.0.add_habit(&name)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn add_habit(&self, name: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Ticks a habit on `day`, or unticks it.
    #[cfg(feature = "wellness")]
    pub fn set_habit_done(&self, id: String, day: String, done: bool) -> Result<(), Failure> {
        Ok(self.0.set_habit_done(&id, &day, done)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_habit_done(&self, id: String, day: String, done: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Sets a habit's low-battery version; empty clears it.
    #[cfg(feature = "wellness")]
    pub fn set_habit_small_version(&self, id: String, text: String) -> Result<(), Failure> {
        Ok(self.0.set_habit_small_version(&id, &text)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_habit_small_version(&self, id: String, text: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Removes a habit (archived).
    #[cfg(feature = "wellness")]
    pub fn remove_habit(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.remove_habit(&id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn remove_habit(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Puts a line in the provider notes, or takes it out (s9, s5, s8).
    #[cfg(feature = "wellness")]
    pub fn set_guide_line_provider(&self, id: String, include: bool) -> Result<(), Failure> {
        Ok(self.0.set_guide_line_provider(&id, include)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_guide_line_provider(&self, id: String, include: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Keeps a version of the guide as it is now.
    #[cfg(feature = "wellness")]
    pub fn save_guide_version(&self) -> Result<(), Failure> {
        Ok(self.0.save_guide_version()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn save_guide_version(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The guide's earlier versions, newest first.
    #[cfg(feature = "wellness")]
    pub fn guide_versions(&self) -> Result<Vec<GuideVersion>, Failure> {
        Ok(self
            .0
            .guide_versions()?
            .into_iter()
            .map(|v| GuideVersion {
                id: v.id,
                created_at: v.created_at,
                reason: v.reason,
                line_count: v.line_count,
            })
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn guide_versions(&self) -> Result<Vec<GuideVersion>, Failure> {
        unsupported_product()
    }

    /// Brings an earlier version back; the result is kept as a new one.
    #[cfg(feature = "wellness")]
    pub fn restore_guide_version(&self, version_id: String) -> Result<(), Failure> {
        Ok(self.0.restore_guide_version(&version_id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn restore_guide_version(&self, version_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// What the provider notes hold for the `days` days ending `today`.
    #[cfg(feature = "wellness")]
    pub fn provider_note(&self, today: String, days: u32) -> Result<ProviderNote, Failure> {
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
            record: n
                .record
                .into_iter()
                .map(|l| RecordLine {
                    kind: l.kind,
                    title: l.title,
                    occurred_on: l.occurred_on,
                    note: l.note,
                })
                .collect(),
        })
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn provider_note(&self, today: String, days: u32) -> Result<ProviderNote, Failure> {
        unsupported_product()
    }

    /// Removes a line (archived).
    #[cfg(feature = "wellness")]
    pub fn remove_guide_line(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.remove_guide_line(&id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn remove_guide_line(&self, id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Lets Mira read a section, or stops her (never `s6`).
    #[cfg(feature = "wellness")]
    pub fn set_guide_section_shared(&self, section: String, shared: bool) -> Result<(), Failure> {
        Ok(self.0.set_guide_section_shared(&section, shared)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_guide_section_shared(&self, section: String, shared: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The day's mode, as the member picks it (`None` clears it).
    #[cfg(feature = "wellness")]
    pub fn set_day_mode(&self, day: String, mode: Option<String>) -> Result<Checkin, Failure> {
        Ok(checkin(self.0.set_day_mode(&day, mode.as_deref())?))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_day_mode(&self, day: String, mode: Option<String>) -> Result<Checkin, Failure> {
        unsupported_product()
    }

    /// Adds a line Mira proposed, in the member's final words; returns its id.
    #[cfg(feature = "wellness")]
    pub fn keep_mira_guide_line(
        &self,
        message_id: String,
        index: u32,
        body: String,
    ) -> Result<String, Failure> {
        Ok(self.0.keep_mira_guide_line(&message_id, index, &body)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn keep_mira_guide_line(
        &self,
        message_id: String,
        index: u32,
        body: String,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    // ── Mira (Wellness) ──────────────────────────────────────────────

    /// Mira's greeting for the member arriving, or `None`.
    #[cfg(feature = "wellness")]
    pub fn mira_greeting(&self, lang: String) -> Result<Option<String>, Failure> {
        Ok(self.0.mira_greeting(&lang)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_greeting(&self, lang: String) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// Mira's reflection on the check-in just saved, or `None`.
    #[cfg(feature = "wellness")]
    pub fn mira_checkin_reflection(
        &self,
        mood: Option<u8>,
        energy: Option<u8>,
        sensory_load: Option<u8>,
        note: String,
        lang: String,
    ) -> Result<Option<String>, Failure> {
        Ok(self
            .0
            .mira_checkin_reflection(mood, energy, sensory_load, &note, &lang)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_checkin_reflection(
        &self,
        mood: Option<u8>,
        energy: Option<u8>,
        sensory_load: Option<u8>,
        note: String,
        lang: String,
    ) -> Result<Option<String>, Failure> {
        unsupported_product()
    }

    /// The member's conversation with Mira (the newest, or a new one).
    #[cfg(feature = "wellness")]
    pub fn mira_thread(&self) -> Result<String, Failure> {
        Ok(self.0.mira_thread()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_thread(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// A page of the conversation, oldest first.
    #[cfg(feature = "wellness")]
    pub fn mira_messages(
        &self,
        thread_id: String,
        before: Option<String>,
    ) -> Result<MiraPage, Failure> {
        Ok(mira_page(
            self.0.mira_messages(&thread_id, before.as_deref())?,
        ))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_messages(
        &self,
        thread_id: String,
        before: Option<String>,
    ) -> Result<MiraPage, Failure> {
        unsupported_product()
    }

    /// Sends the member's message; Mira's answer arrives on the stream.
    /// Cancelling the stream stops reading (the server still saves the
    /// reply). A failure arrives as the stream's error.
    #[cfg(feature = "wellness")]
    pub fn mira_send(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        sink: StreamSink<MiraEvent>,
    ) -> Result<(), Failure> {
        self.0.mira_send(&thread_id, &message, &lang, &mut |e| {
            sink.add(mira_event(e)).is_ok()
        })?;
        Ok(())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_send(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        sink: StreamSink<MiraEvent>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Watches `topic` (`space`/`note_thread` with an id, `member`
    /// without): `live` when joined and with each heartbeat, `changed`
    /// when the screen should fetch again, `ended` last. The watch runs on
    /// its own thread; cancelling the stream stops it within a heartbeat.
    #[cfg(feature = "wellness")]
    pub fn live_watch(
        &self,
        topic: String,
        id: Option<String>,
        sink: StreamSink<LiveEvent>,
    ) -> Result<(), Failure> {
        let watch = self.0.live_watch(&topic, id.as_deref())?;
        // In the browser the watch runs here and ends at once (the core
        // has no socket there), so the screen polls (ADR-0008). A browser
        // has no threads to spawn: trying panicked the bridge's worker and
        // left every later call on it unanswered, Mira's sends among them
        // (2026-11-20).
        #[cfg(target_arch = "wasm32")]
        watch.run(&mut |e| sink.add(live_event(e)).is_ok());
        #[cfg(not(target_arch = "wasm32"))]
        std::thread::spawn(move || {
            watch.run(&mut |e| sink.add(live_event(e)).is_ok());
        });
        Ok(())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn live_watch(
        &self,
        topic: String,
        id: Option<String>,
        sink: StreamSink<LiveEvent>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The member's conversations, most recently active first.
    #[cfg(feature = "wellness")]
    pub fn mira_threads(&self) -> Result<Vec<MiraThreadSummary>, Failure> {
        Ok(self
            .0
            .mira_threads()?
            .into_iter()
            .map(|t| MiraThreadSummary {
                id: t.id,
                title: t.title,
                preview: t.preview,
                preview_role: t.preview_role,
                has_photo: t.has_photo,
                last_at: t.last_at,
            })
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_threads(&self) -> Result<Vec<MiraThreadSummary>, Failure> {
        unsupported_product()
    }

    /// A new conversation (the newest is reused while empty); its id.
    #[cfg(feature = "wellness")]
    pub fn mira_new_thread(&self) -> Result<String, Failure> {
        Ok(self.0.mira_new_thread()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_new_thread(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Deletes a conversation and its messages.
    #[cfg(feature = "wellness")]
    pub fn delete_mira_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.delete_mira_thread(&thread_id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn delete_mira_thread(&self, thread_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Takes back the member's message and what followed; its words.
    #[cfg(feature = "wellness")]
    pub fn mira_take_back(&self, thread_id: String, message_id: String) -> Result<String, Failure> {
        Ok(self.0.mira_take_back(&thread_id, &message_id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_take_back(&self, thread_id: String, message_id: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// `helpful` or `unhelpful` on one of Mira's replies.
    #[cfg(feature = "wellness")]
    pub fn mira_feedback(&self, message_id: String, signal: String) -> Result<(), Failure> {
        Ok(self.0.mira_feedback(&message_id, &signal)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_feedback(&self, message_id: String, signal: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The member's answers on these replies.
    #[cfg(feature = "wellness")]
    pub fn mira_feedback_for(
        &self,
        message_ids: Vec<String>,
    ) -> Result<Vec<MiraFeedback>, Failure> {
        Ok(self
            .0
            .mira_feedback_for(&message_ids)?
            .into_iter()
            .map(|(message_id, signal)| MiraFeedback { message_id, signal })
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_feedback_for(
        &self,
        message_ids: Vec<String>,
    ) -> Result<Vec<MiraFeedback>, Failure> {
        unsupported_product()
    }

    /// As `mira_send`, with one to three photos (re-encoded on the device,
    /// sent with this turn only); the words may be empty.
    #[cfg(feature = "wellness")]
    pub fn mira_send_with_photos(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        sink: StreamSink<MiraEvent>,
    ) -> Result<(), Failure> {
        self.0
            .mira_send_with_photos(&thread_id, &message, &lang, &photos, &mut |e| {
                sink.add(mira_event(e)).is_ok()
            })?;
        Ok(())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_send_with_photos(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        sink: StreamSink<MiraEvent>,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Gives a conversation the member's own title; empty resets it.
    #[cfg(feature = "wellness")]
    pub fn rename_mira_thread(&self, thread_id: String, title: String) -> Result<(), Failure> {
        Ok(self.0.rename_mira_thread(&thread_id, &title)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn rename_mira_thread(&self, thread_id: String, title: String) -> Result<(), Failure> {
        unsupported_product()
    }

    // ── the member's own voice (ADR-0014) ─────────────────────────────

    /// The member's own speech provider, if one is kept.
    #[cfg(feature = "wellness")]
    pub fn own_voice(&self) -> Result<Option<OwnVoice>, Failure> {
        Ok(self.0.own_voice()?.map(OwnVoice::from))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn own_voice(&self) -> Result<Option<OwnVoice>, Failure> {
        unsupported_product()
    }

    /// Keeps the member's own provider: `https` anywhere or `http` at a private
    /// address, the models and the voice's name, and their key (`None` keeps
    /// the kept one, empty forgets it). A new address turns both switches off.
    #[cfg(feature = "wellness")]
    pub fn set_own_voice(
        &self,
        url: String,
        key: Option<String>,
        tts_model: String,
        voice: String,
        stt_model: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .set_own_voice(&url, key, &tts_model, &voice, &stt_model)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_own_voice(
        &self,
        url: String,
        key: Option<String>,
        tts_model: String,
        voice: String,
        stt_model: String,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Her voice (`speak`) and her ears (`listen`) on the member's provider.
    #[cfg(feature = "wellness")]
    pub fn set_own_voice_use(&self, speak: bool, listen: bool) -> Result<(), Failure> {
        Ok(self.0.set_own_voice_use(speak, listen)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_own_voice_use(&self, speak: bool, listen: bool) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Forgets the member's provider, its key and both switches.
    #[cfg(feature = "wellness")]
    pub fn clear_own_voice(&self) -> Result<(), Failure> {
        Ok(self.0.clear_own_voice()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn clear_own_voice(&self) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The voice the service speaks a call in: `own@1` while the member's
    /// provider speaks, else empty.
    #[cfg(feature = "wellness")]
    pub fn voice_server_voice(&self, lang: String) -> Result<String, Failure> {
        Ok(self.0.voice_server_voice(&lang)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn voice_server_voice(&self, lang: String) -> Result<String, Failure> {
        unsupported_product()
    }

    /// What Mira says in the member's voice: one part per sentence, in order.
    #[cfg(feature = "wellness")]
    pub fn own_speech(&self, text: String, lang: String) -> Result<Vec<OwnSpeechPart>, Failure> {
        Ok(self
            .0
            .own_speech(&text, &lang)?
            .into_iter()
            .map(|(track, wav)| OwnSpeechPart { track, wav })
            .collect())
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn own_speech(&self, text: String, lang: String) -> Result<Vec<OwnSpeechPart>, Failure> {
        unsupported_product()
    }

    // ── where the words are kept (ADR-0012) ──────────────────────────

    /// Where the member's own records are kept: `synced` or `device`.
    #[cfg(feature = "wellness")]
    pub fn storage_mode(&self) -> Result<String, Failure> {
        Ok(self.0.storage_mode()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn storage_mode(&self) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Sets where the member's own records are kept. `Rejected`
    /// (`unknown_storage`).
    #[cfg(feature = "wellness")]
    pub fn set_storage_mode(&self, mode: String) -> Result<(), Failure> {
        Ok(self.0.set_storage_mode(&mode)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn set_storage_mode(&self, mode: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Whether the product's server lets this member use its cloud AI
    /// (invite-only for now, ADR-0011): the server decides.
    #[cfg(feature = "wellness")]
    pub fn cloud_ai_access(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_access()?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn cloud_ai_access(&self) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// Whether Dutiva's cloud AI answers on this build at all (off for now):
    /// "where it thinks" shows Dutiva's choice off while it does not.
    #[cfg(any(
        feature = "invest",
        feature = "wellness",
        feature = "hr",
        feature = "careers",
        feature = "press",
        feature = "ops",
        feature = "sentinel",
        feature = "library"
    ))]
    pub fn cloud_ai_on(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_on())
    }

    #[cfg(not(any(
        feature = "invest",
        feature = "wellness",
        feature = "hr",
        feature = "careers",
        feature = "press",
        feature = "ops",
        feature = "sentinel",
        feature = "library"
    )))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn cloud_ai_on(&self) -> Result<bool, Failure> {
        unsupported_product()
    }

    /// Holds a crisis turn in the vault before its send is tried
    /// (ADR-0005, decision 3), so the words survive a restart. One per
    /// thread; a new one replaces the old. `InvalidMessage` when the
    /// signal is not a crisis.
    #[cfg(feature = "wellness")]
    pub fn mira_hold_unsent(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        signal: CrisisSignal,
    ) -> Result<(), Failure> {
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

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_hold_unsent(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        signal: CrisisSignal,
    ) -> Result<(), Failure> {
        unsupported_product()
    }

    /// The unsent crisis turn the device holds: the thread's, or the
    /// newest held one when none is named. Local — reads before any
    /// network call, so the words and the route come back offline.
    #[cfg(feature = "wellness")]
    pub fn mira_unsent(&self, thread_id: Option<String>) -> Result<Option<MiraUnsent>, Failure> {
        Ok(self
            .0
            .mira_unsent(thread_id.as_deref())?
            .map(|u| MiraUnsent {
                thread_id: u.thread_id,
                text: u.text,
                lang: u.lang,
                photos: u.photos,
                self_harm: u.self_harm,
                others: u.others,
                held_at: u.held_at,
                stale: u.stale,
            }))
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_unsent(&self, thread_id: Option<String>) -> Result<Option<MiraUnsent>, Failure> {
        unsupported_product()
    }

    /// Forgets the held turn: the send landed, or the member removed it.
    #[cfg(feature = "wellness")]
    pub fn mira_clear_unsent(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.mira_clear_unsent(&thread_id)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_clear_unsent(&self, thread_id: String) -> Result<(), Failure> {
        unsupported_product()
    }

    /// Sends the held turn when it still needs sending — on the
    /// network's return, a foreground or a backoff, and on the member's
    /// "Send now" (`force`). No double send: a newest page already
    /// holding the words clears the hold instead. Streams like
    /// `mira_send`.
    #[cfg(feature = "wellness")]
    pub fn mira_retry_unsent(
        &self,
        thread_id: String,
        force: bool,
        sink: StreamSink<MiraEvent>,
    ) -> Result<MiraRetry, Failure> {
        Ok(
            match self
                .0
                .mira_retry_unsent(&thread_id, force, &mut |e| sink.add(mira_event(e)).is_ok())?
            {
                dutiva_core::mira::MiraRetry::Sent => MiraRetry::Sent,
                dutiva_core::mira::MiraRetry::Stopped => MiraRetry::Stopped,
                dutiva_core::mira::MiraRetry::AlreadySent => MiraRetry::AlreadySent,
                dutiva_core::mira::MiraRetry::Stale => MiraRetry::Stale,
                dutiva_core::mira::MiraRetry::NotHeld => MiraRetry::NotHeld,
            },
        )
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn mira_retry_unsent(
        &self,
        thread_id: String,
        force: bool,
        sink: StreamSink<MiraEvent>,
    ) -> Result<MiraRetry, Failure> {
        unsupported_product()
    }

    /// Keeps a memory Mira proposed; returns the memory's id.
    #[cfg(feature = "wellness")]
    pub fn keep_mira_proposal(
        &self,
        message_id: String,
        index: u32,
        device_only: bool,
    ) -> Result<String, Failure> {
        Ok(self.0.keep_mira_proposal(&message_id, index, device_only)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn keep_mira_proposal(
        &self,
        message_id: String,
        index: u32,
        device_only: bool,
    ) -> Result<String, Failure> {
        unsupported_product()
    }

    /// Declines a proposal.
    #[cfg(feature = "wellness")]
    pub fn decline_mira_proposal(&self, message_id: String, index: u32) -> Result<(), Failure> {
        Ok(self.0.decline_mira_proposal(&message_id, index)?)
    }

    #[cfg(not(feature = "wellness"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn decline_mira_proposal(&self, message_id: String, index: u32) -> Result<(), Failure> {
        unsupported_product()
    }

    pub fn sync(&self) -> Result<SyncResult, Failure> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
}

/// The kinds of line a field-guide section takes, the default first: the
/// core's rule, so the app offers only what the core accepts.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn guide_section_kinds(section: String) -> Vec<String> {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::guide::section_kinds(&section)
            .iter()
            .map(|k| (*k).to_owned())
            .collect()
    }
    #[cfg(not(feature = "wellness"))]
    {
        Vec::new()
    }
}

/// Where a person's own model usually listens (Ollama, LM Studio, and the
/// common local ports), for "find it for me".
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn own_model_suggestions() -> Vec<String> {
    #[cfg(any(feature = "invest", feature = "wellness"))]
    {
        dutiva_core::assistant::OWN_MODEL_SUGGESTIONS
            .iter()
            .map(|s| (*s).to_owned())
            .collect()
    }
    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    {
        Vec::new()
    }
}

/// A model's address as the core would keep it, or why not
/// (`not_private`, `bad_address`): the app checks as the person types.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn own_model_address(url: String) -> Result<String, Failure> {
    #[cfg(any(feature = "invest", feature = "wellness"))]
    {
        Ok(dutiva_core::assistant::chat_base(&url)?.0)
    }
    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    {
        unsupported_product()
    }
}

/// Whether an address is a cloud provider's (a public `https` one): what
/// the person types goes to it. False for one the core would refuse.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn own_model_is_cloud(url: String) -> bool {
    #[cfg(any(feature = "invest", feature = "wellness"))]
    {
        dutiva_core::assistant::chat_base(&url).is_ok_and(|(_, cloud)| cloud)
    }
    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    {
        false
    }
}

/// The core's version, for the app's "about" line.
#[frb(sync)]
#[must_use]
pub fn core_version() -> String {
    dutiva_core::version().to_owned()
}

#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Gentle checks on a guide line being written: offers only.
#[derive(Debug, Clone)]
pub struct GentleChecks {
    /// More than 20 words in a line that is not a note or a letter.
    pub too_long: bool,
    /// The line put more kindly, if it has grading words.
    pub kinder: Option<String>,
    /// It names a diagnosis or a medicine.
    pub names_label: bool,
    /// A move that needs a good day to start.
    pub needs_full_day: bool,
}

/// The gentle checks for a guide line of `kind` being written.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn guide_gentle_checks(body: String, kind: String) -> GentleChecks {
    #[cfg(feature = "wellness")]
    {
        let g = dutiva_core::guide::gentle_checks(&body, &kind);
        GentleChecks {
            too_long: g.too_long,
            kinder: g.kinder,
            names_label: g.names_label,
            needs_full_day: g.needs_full_day,
        }
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&kind);
        GentleChecks {
            too_long: false,
            kinder: None,
            names_label: false,
            needs_full_day: false,
        }
    }
}

/// FG5's suggestion for a guide line being written.
#[derive(Debug, Clone)]
pub struct LinkCandidate {
    /// `exercise` or `practice`.
    pub link_type: String,
    pub link_ref: String,
    pub label: String,
}

// ── Mira's voice ────────────────────────────────────────────────────────

/// What the product's speech service can do.
#[derive(Debug, Clone)]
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
#[derive(Debug, Clone)]
pub struct CallAction {
    pub action: String,
    pub id: u32,
    pub text: String,
    pub ms: u32,
    pub on: bool,
    pub safety: bool,
}

/// What the call strip shows.
#[derive(Debug, Clone)]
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

#[cfg(feature = "wellness")]
fn ear_failure(failure: &str) -> dutiva_core::call::EarFailure {
    use dutiva_core::call::EarFailure;
    match failure {
        "denied" => EarFailure::Denied,
        "no-speech" => EarFailure::NoSpeech,
        _ => EarFailure::Unavailable,
    }
}

#[cfg(feature = "wellness")]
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
#[frb(opaque)]
pub struct VoiceCall {
    #[cfg(feature = "wellness")]
    inner: std::sync::Mutex<dutiva_core::call::Call>,
}

#[cfg(feature = "wellness")]
impl VoiceCall {
    fn run(&self, event: dutiva_core::call::CallEvent) -> Vec<CallAction> {
        self.inner
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .handle(event)
            .into_iter()
            .map(call_action)
            .collect()
    }
}

#[cfg(feature = "wellness")]
impl VoiceCall {
    /// A call not yet started.
    #[frb(sync)]
    #[must_use]
    pub fn new() -> Self {
        Self {
            inner: std::sync::Mutex::new(dutiva_core::call::Call::new()),
        }
    }

    /// The member started the call.
    #[frb(sync)]
    pub fn start(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Start)
    }
    /// The member started the call, and she greets them first with `text`;
    /// the mic opens once her greeting is said.
    #[frb(sync)]
    pub fn greet(&self, text: String) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Greet { text })
    }
    /// The ear heard words: a phrase forming, or a finished one.
    #[frb(sync)]
    pub fn heard(&self, session: u32, text: String, is_final: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Heard {
            session,
            text,
            is_final,
        })
    }
    /// The ear session ended.
    #[frb(sync)]
    pub fn ear_ended(&self, session: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::EarEnded { session })
    }
    /// The ear session failed: `denied`, `no-speech` or `unavailable`.
    #[frb(sync)]
    pub fn ear_failed(&self, session: u32, failure: String) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::EarFailed {
            session,
            failure: ear_failure(&failure),
        })
    }
    /// A silence timer ran out.
    #[frb(sync)]
    pub fn silence(&self, token: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Silence { token })
    }
    /// Her turn is using tools.
    #[frb(sync)]
    pub fn reply_busy(&self, turn: u32, tools: Vec<String>) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyBusy { turn, tools })
    }
    /// More of her reply arrived; `safety` as the event's (`MiraEvent`):
    /// the server marked it part of a safety reply.
    #[frb(sync)]
    pub fn reply_delta(&self, turn: u32, text: String, safety: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyDelta { turn, text, safety })
    }
    /// Her reply is complete, or failed.
    #[frb(sync)]
    pub fn reply_done(&self, turn: u32, ok: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyDone { turn, ok })
    }
    /// The reply deadline ran out.
    #[frb(sync)]
    pub fn reply_deadline(&self, turn: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyDeadline { turn })
    }
    /// Her voice reached the speaker.
    #[frb(sync)]
    pub fn speech_started(&self, turn: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::SpeechStarted { turn })
    }
    /// One sentence finished, or was cut short.
    #[frb(sync)]
    pub fn speech_ended(&self, turn: u32, finished: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::SpeechEnded { turn, finished })
    }
    /// The member tapped the call.
    #[frb(sync)]
    pub fn tap(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Tap)
    }
    /// The member muted or unmuted.
    #[frb(sync)]
    pub fn toggle_mute(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ToggleMute)
    }
    /// The member switched open mic and tap-to-talk.
    #[frb(sync)]
    pub fn toggle_quiet(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ToggleQuiet)
    }
    /// The member ended the call.
    #[frb(sync)]
    pub fn end(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::End)
    }

    /// What the call strip shows.
    #[frb(sync)]
    pub fn view(&self) -> CallView {
        let v = self
            .inner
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

#[cfg(not(feature = "wellness"))]
impl VoiceCall {
    #[frb(sync)]
    #[must_use]
    pub fn new() -> Self {
        Self {}
    }

    #[frb(sync)]
    pub fn start(&self) -> Vec<CallAction> {
        Vec::new()
    }
    #[frb(sync)]
    pub fn greet(&self, text: String) -> Vec<CallAction> {
        let _ = text;
        Vec::new()
    }
    #[frb(sync)]
    pub fn heard(&self, session: u32, text: String, is_final: bool) -> Vec<CallAction> {
        let _ = (session, text, is_final);
        Vec::new()
    }
    #[frb(sync)]
    pub fn ear_ended(&self, session: u32) -> Vec<CallAction> {
        let _ = session;
        Vec::new()
    }
    #[frb(sync)]
    pub fn ear_failed(&self, session: u32, failure: String) -> Vec<CallAction> {
        let _ = (session, failure);
        Vec::new()
    }
    #[frb(sync)]
    pub fn silence(&self, token: u32) -> Vec<CallAction> {
        let _ = token;
        Vec::new()
    }
    #[frb(sync)]
    pub fn reply_busy(&self, turn: u32, tools: Vec<String>) -> Vec<CallAction> {
        let _ = (turn, tools);
        Vec::new()
    }
    #[frb(sync)]
    pub fn reply_delta(&self, turn: u32, text: String, safety: bool) -> Vec<CallAction> {
        let _ = (turn, text, safety);
        Vec::new()
    }
    #[frb(sync)]
    pub fn reply_done(&self, turn: u32, ok: bool) -> Vec<CallAction> {
        let _ = (turn, ok);
        Vec::new()
    }
    #[frb(sync)]
    pub fn reply_deadline(&self, turn: u32) -> Vec<CallAction> {
        let _ = turn;
        Vec::new()
    }
    #[frb(sync)]
    pub fn speech_started(&self, turn: u32) -> Vec<CallAction> {
        let _ = turn;
        Vec::new()
    }
    #[frb(sync)]
    pub fn speech_ended(&self, turn: u32, finished: bool) -> Vec<CallAction> {
        let _ = (turn, finished);
        Vec::new()
    }
    #[frb(sync)]
    pub fn tap(&self) -> Vec<CallAction> {
        Vec::new()
    }
    #[frb(sync)]
    pub fn toggle_mute(&self) -> Vec<CallAction> {
        Vec::new()
    }
    #[frb(sync)]
    pub fn toggle_quiet(&self) -> Vec<CallAction> {
        Vec::new()
    }
    #[frb(sync)]
    pub fn end(&self) -> Vec<CallAction> {
        Vec::new()
    }

    #[frb(sync)]
    pub fn view(&self) -> CallView {
        CallView {
            state: "ended".to_owned(),
            note: None,
            heard: String::new(),
            busy: Vec::new(),
            muted: false,
            quiet: false,
        }
    }
}

/// Where to listen (ADR-0003): `device`, `server`, `platform` (only with
/// consent), or none.
#[frb(sync)]
#[must_use]
#[allow(clippy::fn_params_excessive_bools)] // four independent facts
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_listen_route(
    on_device: bool,
    server: bool,
    platform: bool,
    consent: bool,
) -> Option<String> {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::voice::listen_route(on_device, server, platform, consent).map(str::to_owned)
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&server, &platform, &consent);
        None
    }
}

/// Where a line's sound comes from (ADR-0004), by stable names, in the
/// speaking order. `Local` is reserved: the core never chooses it yet.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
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

#[cfg(feature = "wellness")]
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

#[cfg(feature = "wellness")]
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
#[derive(Debug, Clone)]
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
#[derive(Debug, Clone)]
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

#[cfg(feature = "wellness")]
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
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_local_ok(facts: LocalFacts) -> bool {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::voice::local_voice_ok(&facts.into())
    }
    #[cfg(not(feature = "wellness"))]
    {
        false
    }
}

/// A call's speaking plan: its one voice, and the sources for ordinary
/// lines and for safety replies, in order.
#[derive(Debug, Clone)]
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

#[cfg(feature = "wellness")]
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

#[cfg(feature = "wellness")]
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
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand records over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_speak_plan(facts: SpeakFacts) -> SpeakPlan {
    #[cfg(feature = "wellness")]
    {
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
    #[cfg(not(feature = "wellness"))]
    {
        SpeakPlan {
            voice: String::new(),
            pack_voice: String::new(),
            sources: Vec::new(),
            safety: Vec::new(),
        }
    }
}

/// Where one line of the call is spoken: `pack_keys` are the recorded
/// pack's line keys; a safety reply is never in a generated voice.
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand values over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_line_source(
    plan: SpeakPlan,
    caption: String,
    pack_keys: Vec<String>,
    is_safety: bool,
) -> SpeakSource {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::voice::line_source(&plan.into(), &caption, &pack_keys, is_safety).into()
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&caption, &pack_keys, &is_safety);
        SpeakSource::Captions
    }
}

/// Whether two sources speak the same voice (`june@1` and `june@1`).
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voices_match(a: String, b: String) -> bool {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::speech::voices_match(&a, &b)
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&b);
        false
    }
}

/// What stops a recorded pack's recipe (JSON, `None` when it has none)
/// from standing for `voice`, in words; empty when it passes.
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_recipe_problems(recipe: Option<String>, voice: String) -> Vec<String> {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::speech::recipe_problems(recipe.as_deref(), &voice)
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&voice);
        Vec::new()
    }
}

/// The voice a recorded pack may report: `voice` when its recipe passes,
/// else empty (a pack with no approved recipe never plays).
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_pack_voice(voice: String, recipe: Option<String>) -> String {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::speech::pack_voice(&voice, recipe.as_deref())
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&recipe);
        String::new()
    }
}

/// The on-device engine's files, each with the hex SHA-256 its recipe
/// recorded: checked before any load (ADR-0003: product assets in
/// app-private storage, checked by hash before use).
#[derive(Debug, Clone)]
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
/// Generation runs off the UI thread; `speak` per sentence lets the app
/// pipeline generation ahead of playback, one call at a time.
/// Built without `local-voice` the object still exists — every app
/// compiles against it — but `load` always fails `missing_asset`: the
/// feature is what installs the engine.
#[frb(opaque)]
pub struct LocalVoice {
    #[cfg(feature = "local-voice")]
    engine: std::sync::Mutex<dutiva_speech::PocketEngine>,
    /// Everything `fits` needs, held outside the lock: `speak` holds
    /// the engine for a whole generation, and this method runs on
    /// Flutter's UI thread (`#[frb(sync)]`), so a `fits` through the
    /// engine's mutex would freeze the app for a sentence. The gate
    /// carries its own tokenizer and the session's fixed numbers.
    #[cfg(feature = "local-voice")]
    gate: std::sync::Arc<dutiva_speech::FitGate>,
    /// The cancellation epoch, outside the lock: `cancel` moves it, so
    /// a `speak` waiting on the lock while `stop` ran is refused
    /// `cancelled` before the model ever runs.
    #[cfg(feature = "local-voice")]
    generation: dutiva_speech::Generation,
}

impl LocalVoice {
    /// Load the checked assets and prime the voice.
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`] — `missing_asset`, `asset_hash` or
    /// `model` when the runtime refuses a checked file.
    pub fn load(assets: LocalVoiceAssets) -> Result<Self, Failure> {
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
            Ok(Self {
                engine: std::sync::Mutex::new(engine),
                gate,
                generation,
            })
        }
    }

    /// End the running line and every sentence queued behind it: the
    /// epoch moves, so a `speak` still waiting on the lock fails
    /// `cancelled` before the model runs — no sentence of a stopped
    /// turn spends CPU. No-op without the engine.
    #[cfg(feature = "local-voice")]
    pub fn cancel(&self) {
        self.generation.cancel();
    }

    /// No-op — this build carries no engine to cancel.
    #[cfg(not(feature = "local-voice"))]
    pub fn cancel(&self) {}

    /// Tune the ending for listening tests — the extra frames, the
    /// sound threshold, the fade and the pad — without rebuilding. The
    /// approved defaults are the engine's; `warmup` and `speak` use
    /// whatever was set last. Only a build with `voice-tuning` applies
    /// it (Wellness debug); every other build is a no-op. Values are
    /// checked: a NaN or a negative span returns `bad_tune`, never
    /// reaches the sample math.
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`] — `bad_tune` for a value outside its
    /// bounds, or `busy`/`cancelled`/`model` as [`Self::speak`].
    #[allow(unused_variables)]
    pub fn tune(
        &self,
        frames_after_eos: u32,
        sound_level: u8,
        fade_ms: f64,
        pad_ms: f64,
    ) -> Result<(), Failure> {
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

    /// The speed the device check reports: audio seconds per generation
    /// second on a fixed short line (not a member's).
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`], as [`Self::speak`].
    #[cfg(feature = "local-voice")]
    pub fn warmup(&self) -> Result<f64, Failure> {
        Ok(self.speak_inner("Hello.", "en", 0, false)?.speed())
    }

    /// The speed the device check reports — always `missing_asset`
    /// without the engine.
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`] — `missing_asset`.
    #[cfg(not(feature = "local-voice"))]
    pub fn warmup(&self) -> Result<f64, Failure> {
        Err(local_disabled())
    }

    /// Whether the sentence fits the session's primed KV budget — the
    /// engine's own check, before the model runs, through [`Self::gate`]
    /// so it never waits on a running `speak`. `false` ends the line
    /// in captions, like any line June can't say — never a mid-call
    /// `model` failure.
    #[cfg(feature = "local-voice")]
    #[frb(sync)]
    pub fn fits(&self, sentence: String) -> bool {
        self.gate.fits(&sentence)
    }

    /// No engine, nothing fits — always `false` in this build.
    #[cfg(not(feature = "local-voice"))]
    #[frb(sync)]
    pub fn fits(&self, sentence: String) -> bool {
        let _ = sentence;
        false
    }

    /// One sentence in, one part out, in `june-pocket@1`. `safety` is the
    /// server's mark: a marked line is refused before the model runs.
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`] — `code` says how
    /// ([`dutiva_speech::SpeechError::code`]).
    #[cfg(feature = "local-voice")]
    pub fn speak(
        &self,
        sentence: String,
        lang: String,
        index: u32,
        safety: bool,
    ) -> Result<SpeechPart, Failure> {
        Ok(self
            .speak_inner(&sentence, &lang, index, safety)?
            .part
            .into())
    }

    /// One sentence in — refused `missing_asset` without the engine.
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`] — `missing_asset`.
    #[cfg(not(feature = "local-voice"))]
    pub fn speak(
        &self,
        sentence: String,
        lang: String,
        index: u32,
        safety: bool,
    ) -> Result<SpeechPart, Failure> {
        let _ = (sentence, lang, index, safety);
        Err(local_disabled())
    }

    #[cfg(feature = "local-voice")]
    fn speak_inner(
        &self,
        sentence: &str,
        lang: &str,
        index: u32,
        safety: bool,
    ) -> Result<dutiva_speech::SpeakOutcome, Failure> {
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
fn local_failure(e: dutiva_speech::SpeechError) -> Failure {
    Failure {
        kind: FailureKind::LocalVoice,
        code: e.code().to_owned(),
    }
}

/// The stub's one failure: this build carries no local engine, so the
/// asset is always "missing" however real the files look.
#[cfg(not(feature = "local-voice"))]
fn local_disabled() -> Failure {
    Failure {
        kind: FailureKind::LocalVoice,
        code: "missing_asset".to_owned(),
    }
}

/// A reply as it is said aloud: the words, never the markdown.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_spoken_text(markdown: String) -> String {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::voice::spoken_text(&markdown)
    }
    #[cfg(not(feature = "wellness"))]
    {
        String::new()
    }
}

/// Text shared into the app, as the member will see it; `None` when
/// nothing is left (ADR-0002).
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn carried_text(raw: String) -> Option<String> {
    #[cfg(any(feature = "invest", feature = "wellness"))]
    {
        dutiva_core::memory::carried_text(&raw)
    }
    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    {
        None
    }
}

/// What a move names that it could link to: an exercise by its title
/// (`exercise_slugs` and `exercise_titles` side by side), else a pause.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn guide_suggest_link(
    body: String,
    habit_ids: Vec<String>,
    habit_names: Vec<String>,
    exercise_slugs: Vec<String>,
    exercise_titles: Vec<String>,
) -> Option<LinkCandidate> {
    #[cfg(feature = "wellness")]
    {
        let habits: Vec<(String, String)> = habit_ids.into_iter().zip(habit_names).collect();
        let ex: Vec<(String, String)> = exercise_slugs.into_iter().zip(exercise_titles).collect();
        dutiva_core::guide::suggest_link(&body, &habits, &ex).map(|c| LinkCandidate {
            link_type: c.link_type,
            link_ref: c.link_ref,
            label: c.label,
        })
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&habit_ids, &habit_names, &exercise_slugs, &exercise_titles);
        None
    }
}

// ── Mira's lips ─────────────────────────────────────────────────────────

/// What Mira's figure reads each frame: her mouth (already blended and
/// held to its top speed; 0 when idle) and how far the caption has got.
#[derive(Debug, Clone, Copy)]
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

#[cfg(feature = "wellness")]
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

#[cfg(not(feature = "wellness"))]
fn empty_lipsync_frame() -> LipsyncFrame {
    LipsyncFrame {
        active: false,
        loading: false,
        exact: false,
        open: 0.0,
        wide: 0.0,
        tuck: 0.0,
        tongue: 0.0,
        accent: 0.0,
        level: 0.0,
        chars: 0,
        progress: 0.0,
        started: false,
        sentences: 0,
        ended: false,
        ok: false,
    }
}

/// One sentence of Mira's, spoken by the device voice or shown silently
/// (captions only). The app gives the voice `spoken_form`, forwards the
/// voice's start, word and end with its own monotonic time in seconds,
/// and calls `frame` once per drawn frame. Every call is synchronous.
#[frb(opaque)]
pub struct LipsyncLine {
    #[cfg(feature = "wellness")]
    inner: std::sync::Mutex<dutiva_core::lipsync::LipsyncLine>,
}

#[cfg(feature = "wellness")]
impl LipsyncLine {
    fn with<T>(&self, f: impl FnOnce(&mut dutiva_core::lipsync::LipsyncLine) -> T) -> T {
        f(&mut self
            .inner
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner))
    }
}

#[cfg(feature = "wellness")]
impl LipsyncLine {
    /// A sentence for the device voice in `lang`, whose pace so far is
    /// `pace` (1 for a voice not heard yet).
    #[frb(sync)]
    #[must_use]
    pub fn device(caption: String, lang: String, pace: f64) -> Self {
        Self {
            inner: std::sync::Mutex::new(dutiva_core::lipsync::LipsyncLine::device(
                &caption, &lang, pace,
            )),
        }
    }

    /// A sentence shown silently, at reading pace from the first frame.
    #[frb(sync)]
    #[must_use]
    pub fn silent(caption: String, lang: String) -> Self {
        Self {
            inner: std::sync::Mutex::new(dutiva_core::lipsync::LipsyncLine::silent(
                &caption, &lang,
            )),
        }
    }

    /// A sentence spoken by an exact source in `lang`: its lips come from
    /// the parts' tracks, on the heard clock (the player's position, s).
    #[frb(sync)]
    #[must_use]
    pub fn exact(caption: String, lang: String) -> Self {
        Self {
            inner: std::sync::Mutex::new(dutiva_core::lipsync::LipsyncLine::exact(&caption, &lang)),
        }
    }

    /// A speech part of an exact line (`track` as JSON, from `SpeechPart`),
    /// heard from `at` on the heard clock (its scheduled start plus the
    /// part's `skew`); `index` is the part's: the sentence of the line it
    /// says, whose start its caption indices are moved to. Ignored on a
    /// device or silent line.
    ///
    /// # Errors
    /// `InvalidMessage` when `track` is not a speech track.
    #[frb(sync)]
    pub fn add_part(&self, track: String, at: f64, index: u32) -> Result<(), Failure> {
        let track = dutiva_core::lipsync::parse_track(&track)?;
        self.with(|l| l.add_part(&track, at, index));
        Ok(())
    }
    /// No more parts will come to this exact line.
    #[frb(sync)]
    pub fn set_complete(&self) {
        self.with(dutiva_core::lipsync::LipsyncLine::set_complete);
    }
    /// The frame to draw when the player has been heard to `heard` (s).
    #[frb(sync)]
    pub fn frame_heard(&self, heard: f64) -> LipsyncFrame {
        self.with(|l| l.frame_heard(heard)).into()
    }

    /// What the voice must be given.
    #[frb(sync)]
    pub fn spoken_form(&self) -> String {
        self.with(|l| l.spoken_form().to_owned())
    }
    /// The voice started (`wall`: the app's monotonic seconds).
    #[frb(sync)]
    pub fn on_voice_start(&self, wall: f64) {
        self.with(|l| l.on_voice_start(wall));
    }
    /// The voice reached `spoken_index` (UTF-16 units of the spoken form).
    #[frb(sync)]
    pub fn on_word(&self, spoken_index: u32, wall: f64) {
        self.with(|l| l.on_word(spoken_index, wall));
    }
    /// The voice ended, finished or not.
    #[frb(sync)]
    pub fn on_voice_end(&self, wall: f64, finished: bool) {
        self.with(|l| l.on_voice_end(wall, finished));
    }
    /// The frame to draw at `wall`.
    #[frb(sync)]
    pub fn frame(&self, wall: f64) -> LipsyncFrame {
        self.with(|l| l.frame(wall)).into()
    }
    /// The device voice's pace after the line, for the next one.
    #[frb(sync)]
    pub fn learned_pace(&self) -> f64 {
        self.with(|l| l.learned_pace())
    }
    /// Cut the line short: the next frame reports its end, not ok.
    #[frb(sync)]
    pub fn stop(&self) {
        self.with(dutiva_core::lipsync::LipsyncLine::stop);
    }
}

#[cfg(not(feature = "wellness"))]
impl LipsyncLine {
    #[frb(sync)]
    #[must_use]
    pub fn device(caption: String, lang: String, pace: f64) -> Self {
        let _ = (caption, lang, pace);
        Self {}
    }
    #[frb(sync)]
    #[must_use]
    pub fn silent(caption: String, lang: String) -> Self {
        let _ = (caption, lang);
        Self {}
    }
    #[frb(sync)]
    #[must_use]
    pub fn exact(caption: String, lang: String) -> Self {
        let _ = (caption, lang);
        Self {}
    }
    #[frb(sync)]
    pub fn add_part(&self, track: String, at: f64, index: u32) -> Result<(), Failure> {
        let _ = (track, at, index);
        unsupported_product()
    }
    #[frb(sync)]
    pub fn set_complete(&self) {}
    #[frb(sync)]
    pub fn frame_heard(&self, heard: f64) -> LipsyncFrame {
        let _ = heard;
        empty_lipsync_frame()
    }
    #[frb(sync)]
    pub fn spoken_form(&self) -> String {
        String::new()
    }
    #[frb(sync)]
    pub fn on_voice_start(&self, wall: f64) {
        let _ = wall;
    }
    #[frb(sync)]
    pub fn on_word(&self, spoken_index: u32, wall: f64) {
        let _ = (spoken_index, wall);
    }
    #[frb(sync)]
    pub fn on_voice_end(&self, wall: f64, finished: bool) {
        let _ = (wall, finished);
    }
    #[frb(sync)]
    pub fn frame(&self, wall: f64) -> LipsyncFrame {
        let _ = wall;
        empty_lipsync_frame()
    }
    #[frb(sync)]
    pub fn learned_pace(&self) -> f64 {
        1.0
    }
    #[frb(sync)]
    pub fn stop(&self) {}
}

/// One sentence of speech from an exact source (a recorded line, June on
/// the server, later June on the device): its track (version 1, as JSON,
/// for `LipsyncLine.add_part`), its 16-bit little-endian mono PCM and
/// sample rate, and the voice that made it.
#[derive(Debug, Clone)]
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

#[cfg(feature = "wellness")]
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
#[frb(opaque)]
pub struct SpeechStream {
    #[cfg(feature = "wellness")]
    inner: std::sync::Mutex<dutiva_core::speech::SpeechStream>,
}

#[cfg(feature = "wellness")]
impl SpeechStream {
    fn with<T>(&self, f: impl FnOnce(&mut dutiva_core::speech::SpeechStream) -> T) -> T {
        f(&mut self
            .inner
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner))
    }
}

#[cfg(feature = "wellness")]
impl SpeechStream {
    /// A stream of parts in `voice` (the call's voice, or the pack's for a
    /// recorded line).
    #[frb(sync)]
    #[must_use]
    pub fn new(voice: String) -> Self {
        Self {
            inner: std::sync::Mutex::new(dutiva_core::speech::SpeechStream::new(&voice)),
        }
    }
    /// The voice every part must be in.
    #[frb(sync)]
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
    #[frb(sync)]
    pub fn finish(&self) {
        self.with(dutiva_core::speech::SpeechStream::finish);
    }
    /// The next part when one is ready; none while waiting, and once over.
    /// Not a sync call: a part's skew is measured on its audio and its PCM
    /// copied off the UI isolate.
    ///
    /// # Errors
    /// `InvalidSpeech` (its code says how), or `Server` when the server
    /// stopped with an error.
    pub fn next_part(&self) -> Result<Option<SpeechPart>, Failure> {
        Ok(self
            .with(dutiva_core::speech::SpeechStream::next_part)?
            .map(Into::into))
    }
    /// Every part has been taken and no more will come.
    #[frb(sync)]
    pub fn is_over(&self) -> bool {
        self.with(|s| s.is_over())
    }
}

#[cfg(not(feature = "wellness"))]
impl SpeechStream {
    #[frb(sync)]
    #[must_use]
    pub fn new(voice: String) -> Self {
        let _ = voice;
        Self {}
    }
    #[frb(sync)]
    pub fn voice(&self) -> String {
        String::new()
    }
    pub fn push_bytes(&self, chunk: Vec<u8>) {
        let _ = chunk;
    }
    pub fn push_line(&self, line: String) {
        let _ = line;
    }
    pub fn push_wav(&self, index: u32, voice: String, track: String, wav: Vec<u8>) {
        let _ = (index, voice, track, wav);
    }
    #[frb(sync)]
    pub fn finish(&self) {}
    pub fn next_part(&self) -> Result<Option<SpeechPart>, Failure> {
        unsupported_product()
    }
    #[frb(sync)]
    pub fn is_over(&self) -> bool {
        true
    }
}

/// A line's key in a recorded pack: its words, whatever its spacing (how
/// the core matches a caption to a pack line).
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn lipsync_line_key(text: String) -> String {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::lipsync::line_key(&text)
    }
    #[cfg(not(feature = "wellness"))]
    {
        String::new()
    }
}

/// What a voice is given for `caption` in `lang` (written forms such as
/// `9-8-8` said in words); the caption keeps the written form.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn lipsync_spoken_form(caption: String, lang: String) -> String {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::lipsync::spoken(&caption, &lang)
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&lang);
        String::new()
    }
}

/// What a text carries (feature `safety`, ADR-0005): the core's port of
/// the server's crisis rule — self-harm and harm-to-others.
#[derive(Debug, Clone)]
pub struct CrisisSignal {
    /// Self-harm / suicide signal (direct or passive).
    pub self_harm: bool,
    /// Harm-to-others signal.
    pub others: bool,
}

/// The member's words before they go: a crisis signal never waits on the
/// network and never reaches a model, so the app asks before sending.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn crisis_signal(text: String) -> CrisisSignal {
    #[cfg(feature = "wellness")]
    {
        let s = dutiva_core::crisis_signal(&text);
        CrisisSignal {
            self_harm: s.self_harm,
            others: s.others,
        }
    }
    #[cfg(not(feature = "wellness"))]
    {
        CrisisSignal {
            self_harm: false,
            others: false,
        }
    }
}

/// The thread window for a crisis mark (`CRISIS_MARK_WINDOW`): the
/// core's data, so a client slices the same span.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn crisis_window() -> u32 {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::crisis_window() as u32
    }
    #[cfg(not(feature = "wellness"))]
    {
        0
    }
}

/// A crisis anywhere in the thread's last messages (the window is the
/// core's data) marks the turn: the fixed route line and card show even
/// when the send never leaves the device.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn thread_crisis(recent: Vec<String>) -> bool {
    #[cfg(feature = "wellness")]
    {
        let texts: Vec<&str> = recent.iter().map(String::as_str).collect();
        dutiva_core::thread_crisis(&texts)
    }
    #[cfg(not(feature = "wellness"))]
    {
        false
    }
}

/// Where a turn of Mira's goes (ADR-0005, decision 3): the app reports
/// what the device can do — today `device_ok` is always false, no model
/// ships — and the core answers; a crisis turn is never a model's.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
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

#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn think_source(signal: CrisisSignal, device_ok: bool, online: bool) -> ThinkSource {
    #[cfg(feature = "wellness")]
    {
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
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&device_ok, &online);
        ThinkSource::Offline
    }
}

#[cfg(all(test, feature = "local-voice"))]
mod fits_lock_tests {
    use super::{LocalVoice, LocalVoiceAssets};
    use std::sync::Arc;
    use std::sync::mpsc::channel;
    use std::time::{Duration, Instant};

    /// `fits` answers the queue's next-sentence question while the last
    /// line is still generating: it runs on Flutter's UI thread
    /// (`#[frb(sync)]`), and `speak` holds the engine's lock for the
    /// whole generation — a `fits` through the same lock would freeze
    /// the app for a sentence (an ANR past 5 s). The gate beside the
    /// engine answers without it. Opt in with
    /// `DUTIVA_POCKET_ASSETS=<dir>` and `--ignored`.
    #[test]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn fits_never_waits_on_the_engine_lock() {
        let dir = std::path::PathBuf::from(std::env::var("DUTIVA_POCKET_ASSETS").unwrap());
        let at = |name: &str| dir.join(name).to_string_lossy().into_owned();
        let voice = Arc::new(
            LocalVoice::load(LocalVoiceAssets {
                voice_id: "june-pocket@1".to_owned(),
                config: at("config.json"),
                weights: at("model.safetensors"),
                tokenizer: at("tokenizer.json"),
                voice: at("june-pocket.safetensors"),
            })
            .unwrap(),
        );
        // The lock held on another thread is the wait `speak_inner`
        // imposes — for far longer than the assertion allows.
        let (locked_tx, locked_rx) = channel::<()>();
        let (release_tx, release_rx) = channel::<()>();
        let holder = std::thread::spawn({
            let voice = Arc::clone(&voice);
            move || {
                let _guard = voice.engine.lock().unwrap();
                locked_tx.send(()).unwrap();
                // Held "forever" next to the assert, not literally: a
                // deadlock still fails on time, never hangs the run.
                let _ = release_rx.recv_timeout(Duration::from_secs(30));
            }
        });
        locked_rx.recv().unwrap();
        let at = Instant::now();
        assert!(voice.fits("Take a slow breath.".to_owned()));
        let took = at.elapsed();
        eprintln!("fits answered in {took:?} under the engine's lock");
        assert!(
            took < Duration::from_millis(500),
            "fits waited {took:?} — a running speak would hold it for a sentence"
        );
        drop(release_tx);
        holder.join().unwrap();
    }
}

// ── statutory estimates (HR, ADR-0019): pure rules, no store ──────

/// Statutory minimum weeks of notice for `completed_months` of service
/// in `jurisdiction` (`ON`, `QC`, `FED`); `None` where it is not
/// encoded, which the app shows as a hedge, never as zero.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_notice_weeks(jurisdiction: String, completed_months: u32) -> Option<u32> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr::Jurisdiction::from_code(&jurisdiction)
            .and_then(|j| dutiva_core::hr::notice_weeks(j, completed_months))
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&completed_months);
        None
    }
}

/// Statutory termination pay in lieu of notice; `None` where the
/// jurisdiction is not encoded.
///
/// # Errors
/// `InvalidAmount`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_termination_pay(
    jurisdiction: String,
    completed_months: u32,
    annual_salary: String,
) -> Result<Option<HrTerminationPay>, Failure> {
    #[cfg(feature = "hr")]
    {
        let Some(j) = dutiva_core::hr::Jurisdiction::from_code(&jurisdiction) else {
            return Ok(None);
        };
        Ok(
            dutiva_core::hr::termination_pay(j, completed_months, &annual_salary)?
                .map(hr_termination),
        )
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&completed_months, &annual_salary);
        unsupported_product()
    }
}

/// One week's statutory overtime pay; `None` where the jurisdiction is
/// not encoded.
///
/// # Errors
/// `InvalidAmount`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_overtime_pay(
    jurisdiction: String,
    hours_worked: String,
    hourly_rate: String,
) -> Result<Option<HrOvertimePay>, Failure> {
    #[cfg(feature = "hr")]
    {
        let Some(j) = dutiva_core::hr::Jurisdiction::from_code(&jurisdiction) else {
            return Ok(None);
        };
        Ok(dutiva_core::hr::overtime_pay(j, &hours_worked, &hourly_rate)?.map(hr_overtime))
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&hours_worked, &hourly_rate);
        unsupported_product()
    }
}

// ------------------------------------------------- Dutiva HR's workspace
// ADR-0020: the member's organizations, the door, and the organization's
// records. Plain structs mirroring `dutiva_core::hr_work`; no rule here.

/// One organization the member belongs to.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDoor {
    /// Signed in, in no organization yet.
    pub needs_organization: bool,
    /// The organizations they belong to.
    pub memberships: Vec<HrMembership>,
}

/// A person on the team.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

/// One month of the score, as the server recorded it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrScoreSnapshot {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The score, 0 to 100.
    pub score: u32,
    /// The headcount that month, if known.
    pub headcount: Option<u32>,
}

/// One part of the score.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrScoreComponent {
    /// `policies`, `tasks`, `findings` or `obligations`.
    pub key: String,
    /// How many are done.
    pub done: u32,
    /// How many count.
    pub total: u32,
    /// The share done, 0 to 100; none when nothing counts.
    pub pct: Option<u32>,
}

/// One of the member's notifications.
#[derive(Debug, Clone, PartialEq, Eq)]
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

/// HR's compliance score, computed on the device.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrScore {
    /// 0 to 100; none when no component has anything yet.
    pub score: Option<u32>,
    /// Held at the critical ceiling (69) by an open critical finding.
    pub capped: bool,
    /// Open critical findings.
    pub open_critical: u32,
    /// Its parts, in order.
    pub components: Vec<HrScoreComponent>,
}

#[cfg(feature = "hr")]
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
#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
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
#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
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
#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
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
#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
fn hr_score_snapshot_out(x: dutiva_core::hr_compliance::HrScoreSnapshot) -> HrScoreSnapshot {
    HrScoreSnapshot {
        month: x.month,
        score: x.score,
        headcount: x.headcount,
    }
}

#[cfg(feature = "hr")]
fn hr_score_component_out(x: dutiva_core::hr_compliance::HrScoreComponent) -> HrScoreComponent {
    HrScoreComponent {
        key: x.key,
        done: x.done,
        total: x.total,
        pct: x.pct,
    }
}

#[cfg(feature = "hr")]
fn hr_notification_out(x: dutiva_core::hr_compliance::HrNotification) -> HrNotification {
    HrNotification {
        id: x.id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        read_at: x.read_at,
        created_at: x.created_at,
    }
}

#[cfg(feature = "hr")]
fn hr_score_out(x: dutiva_core::hr_compliance::HrScore) -> HrScore {
    HrScore {
        score: x.score,
        capped: x.capped,
        open_critical: x.open_critical,
        components: x
            .components
            .into_iter()
            .map(hr_score_component_out)
            .collect(),
    }
}

// ------------------------------------------- The Advisor (ADR-0021)

/// The member's own model, as kept (the key never shows).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it.
    pub cloud: bool,
}

/// One conversation with the Advisor.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAdvisorThread {
    /// Its id (`local-…` for one kept on this device).
    pub id: String,
    /// Its first words, as a title.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only.
    pub local: bool,
}

/// One message in a conversation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAdvisorMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
    /// The jurisdiction the server read for this reply.
    pub jurisdiction: Option<String>,
    /// The legal basis the server named for this reply.
    pub legal_basis: Vec<String>,
    /// The server's warnings and notices for this reply.
    pub notes: Vec<String>,
    /// A professional should review this reply.
    pub professional_review: bool,
    /// The reply stopped before it was finished.
    pub cut_short: bool,
}

/// What a send gave back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAdvisorReply {
    /// `reply`, or `crisis` (the fixed reply and the 988 card; nothing sent or kept).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn).
    pub thread_id: Option<String>,
    /// The Advisor's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// A crisis turn about someone else: 911 first.
    pub others: bool,
    /// The server's response mode, if it said.
    pub mode: Option<String>,
    /// The jurisdiction the server read, or its note.
    pub jurisdiction: Option<String>,
    /// The legal basis the server named, in the member's language.
    pub legal_basis: Vec<String>,
    /// The server's warnings and notices, in the member's language.
    pub notes: Vec<String>,
    /// The server says a professional should review this.
    pub professional_review: bool,
    /// Actions the server proposes this turn, for the member to confirm.
    pub actions: Vec<HrProposedAction>,
    /// The reply stopped before it was finished.
    pub cut_short: bool,
}

/// One line of a turn for a device model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A turn built for a model on this device.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAdvisorTurn {
    /// `turn` (run the model on `lines`) or `crisis` (no model runs).
    pub kind: String,
    /// A crisis turn about someone else: 911 first.
    pub others: bool,
    /// The fixed reply for a crisis turn, in the member's language.
    pub crisis_reply: Option<String>,
    /// The Advisor's rules, then the conversation, then the words.
    pub lines: Vec<HrChatLine>,
}

#[cfg(feature = "hr")]
fn hr_own_model_out(x: dutiva_core::hr_advisor::HrOwnModel) -> HrOwnModel {
    HrOwnModel {
        url: x.url,
        model: x.model,
        has_key: x.has_key,
        cloud: x.cloud,
    }
}

#[cfg(feature = "hr")]
fn hr_advisor_thread_out(x: dutiva_core::hr_advisor::HrAdvisorThread) -> HrAdvisorThread {
    HrAdvisorThread {
        id: x.id,
        title: x.title,
        updated_at: x.updated_at,
        local: x.local,
    }
}

#[cfg(feature = "hr")]
fn hr_advisor_message_out(x: dutiva_core::hr_advisor::HrAdvisorMessage) -> HrAdvisorMessage {
    HrAdvisorMessage {
        role: x.role,
        content: x.content,
        at: x.at,
        jurisdiction: x.jurisdiction,
        legal_basis: x.legal_basis,
        notes: x.notes,
        professional_review: x.professional_review,
        cut_short: x.cut_short,
    }
}

#[cfg(feature = "hr")]
fn hr_advisor_reply_out(x: dutiva_core::hr_advisor::HrAdvisorReply) -> HrAdvisorReply {
    HrAdvisorReply {
        kind: x.kind,
        thread_id: x.thread_id,
        reply: x.reply,
        others: x.others,
        mode: x.mode,
        jurisdiction: x.jurisdiction,
        legal_basis: x.legal_basis,
        notes: x.notes,
        professional_review: x.professional_review,
        actions: x.actions.into_iter().map(hr_proposed_action_out).collect(),
        cut_short: x.cut_short,
    }
}

#[cfg(feature = "hr")]
fn hr_chat_line_out(x: dutiva_core::hr_advisor::HrChatLine) -> HrChatLine {
    HrChatLine {
        role: x.role,
        content: x.content,
    }
}

#[cfg(feature = "hr")]
fn hr_advisor_turn_out(x: dutiva_core::hr_advisor::HrAdvisorTurn) -> HrAdvisorTurn {
    HrAdvisorTurn {
        kind: x.kind,
        others: x.others,
        crisis_reply: x.crisis_reply,
        lines: x.lines.into_iter().map(hr_chat_line_out).collect(),
    }
}

// --------------------------------------- HR documents (ADR-0020, decision 8)

/// One template, as the library lists it.
#[derive(Debug, Clone, PartialEq, Eq)]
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
    /// The jurisdictions it covers.
    pub jurisdictions: Vec<String>,
    /// `low`, `medium` or `high`.
    pub risk: String,
    /// A lawyer should review a document made from it.
    pub requires_lawyer_review: bool,
    /// About how long the questions take.
    pub est_minutes: Option<u32>,
    /// Who it is about.
    pub subject: Option<String>,
    /// It delivers English and French in one document.
    pub bilingual: bool,
    /// `required`, `applies`, `below` or `union`.
    pub applicability: String,
    /// Why, in the member's language.
    pub applicability_reason: String,
}

/// A category of templates.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTemplateCategory {
    /// Its id.
    pub id: String,
    /// Its name.
    pub name: String,
    /// What it holds.
    pub description: String,
}

/// One choice of a question.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrQuestionOption {
    /// What is stored.
    pub value: String,
    /// What the member reads.
    pub label: String,
}

/// One question the wizard asks.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTemplateQuestion {
    /// Its id.
    pub id: String,
    /// Its section.
    pub section: String,
    /// The question.
    pub label: String,
    /// `text`, `textarea`, `date`, `number`, `select` or `radio`.
    pub kind: String,
    /// It must be answered.
    pub required: bool,
    /// A placeholder.
    pub placeholder: Option<String>,
    /// A hint.
    pub hint: Option<String>,
    /// The choices.
    pub options: Vec<HrQuestionOption>,
}

/// One answer to a question.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAnswer {
    /// The question's id.
    pub id: String,
    /// The answer.
    pub value: String,
}

/// A run of a block's words.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrSegment {
    /// `text`, `filled` or `unfilled`.
    pub kind: String,
    /// The words.
    pub text: String,
}

/// One block of a document, ready to draw.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDocBlock {
    /// The block type.
    pub kind: String,
    /// Its language.
    pub lang: String,
    /// A clause's number.
    pub n: Option<u32>,
    /// A clause's heading.
    pub heading: Option<String>,
    /// The words.
    pub segments: Vec<HrSegment>,
    /// The date line.
    pub date: Option<String>,
    /// Signature roles.
    pub roles: Vec<String>,
    /// A note's tone.
    pub tone: Option<String>,
    /// Ruled lines.
    pub lines: Option<u32>,
    /// `left` or `right`.
    pub align: Option<String>,
}

/// A filled template.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrRendered {
    /// The blocks.
    pub blocks: Vec<HrDocBlock>,
    /// Merge fields filled.
    pub filled: u32,
    /// Merge fields in all.
    pub total: u32,
}

/// Where, in what language, for whom a document is drawn.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDocContext {
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// `en` or `fr`.
    pub lang: String,
    /// Today, `YYYY-MM-DD`.
    pub today: String,
    /// The organization's name.
    pub org_name: String,
    /// Its headcount.
    pub headcount: u32,
    /// Under a collective agreement.
    pub unionized: bool,
}

/// A generated document.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDocument {
    /// Its id.
    pub id: String,
    /// Its reference.
    pub reference: String,
    /// Its title.
    pub title: String,
    /// Its template.
    pub template_tid: String,
    /// The person.
    pub employee_id: Option<String>,
    /// The case.
    pub case_id: Option<String>,
    /// Its jurisdiction.
    pub jurisdiction: String,
    /// Its language.
    pub language: String,
    /// Its status.
    pub status: String,
    /// Its signature's status.
    pub signature_status: String,
    /// Its risk.
    pub risk: String,
    /// The review asked for.
    pub review_status: String,
    /// The current version.
    pub current_version: u32,
    /// When it was made.
    pub created_at: Option<String>,
    /// Not yet on the server.
    pub pending_sync: bool,
    /// The server's refusal.
    pub sync_error: Option<String>,
}

/// One entry of a document's audit trail.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDocEvent {
    /// What happened.
    pub event: String,
    /// Who.
    pub actor: String,
    /// More.
    pub meta: Option<String>,
    /// When.
    pub at: Option<String>,
}

/// One person asked to sign.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrSigner {
    /// Their name.
    pub name: String,
    /// Their email.
    pub email: String,
    /// `employer`, `employee`, `manager`, `hr` or `external`.
    pub kind: String,
    /// Their place in the order.
    pub order: u32,
    /// Their status.
    pub status: String,
    /// When they signed.
    pub signed_at: Option<String>,
}

/// A document opened.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDocumentDetail {
    /// The document.
    pub document: HrDocument,
    /// Its current version, drawn.
    pub blocks: Vec<HrDocBlock>,
    /// Its audit trail.
    pub events: Vec<HrDocEvent>,
    /// Who signs.
    pub signers: Vec<HrSigner>,
}

/// A new document from a template.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrNewDocument {
    /// The template.
    pub tid: String,
    /// The answers.
    pub answers: Vec<HrAnswer>,
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// `en` or `fr`.
    pub language: String,
    /// The person.
    pub employee_id: Option<String>,
    /// The case.
    pub case_id: Option<String>,
}

#[cfg(feature = "hr")]
fn hr_template_summary_out(x: dutiva_core::hr_documents::HrTemplateSummary) -> HrTemplateSummary {
    HrTemplateSummary {
        tid: x.tid,
        key: x.key,
        category: x.category,
        name: x.name,
        description: x.description,
        jurisdictions: x.jurisdictions,
        risk: x.risk,
        requires_lawyer_review: x.requires_lawyer_review,
        est_minutes: x.est_minutes,
        subject: x.subject,
        bilingual: x.bilingual,
        applicability: x.applicability,
        applicability_reason: x.applicability_reason,
    }
}

#[cfg(feature = "hr")]
fn hr_template_category_out(
    x: dutiva_core::hr_documents::HrTemplateCategory,
) -> HrTemplateCategory {
    HrTemplateCategory {
        id: x.id,
        name: x.name,
        description: x.description,
    }
}

#[cfg(feature = "hr")]
fn hr_question_option_out(x: dutiva_core::hr_documents::HrQuestionOption) -> HrQuestionOption {
    HrQuestionOption {
        value: x.value,
        label: x.label,
    }
}

#[cfg(feature = "hr")]
fn hr_template_question_out(
    x: dutiva_core::hr_documents::HrTemplateQuestion,
) -> HrTemplateQuestion {
    HrTemplateQuestion {
        id: x.id,
        section: x.section,
        label: x.label,
        kind: x.kind,
        required: x.required,
        placeholder: x.placeholder,
        hint: x.hint,
        options: x.options.into_iter().map(hr_question_option_out).collect(),
    }
}

#[cfg(feature = "hr")]
fn hr_answer_in(x: HrAnswer) -> dutiva_core::hr_documents::HrAnswer {
    dutiva_core::hr_documents::HrAnswer {
        id: x.id,
        value: x.value,
    }
}

#[cfg(feature = "hr")]
fn hr_segment_out(x: dutiva_core::hr_documents::HrSegment) -> HrSegment {
    HrSegment {
        kind: x.kind,
        text: x.text,
    }
}

#[cfg(feature = "hr")]
fn hr_doc_block_out(x: dutiva_core::hr_documents::HrDocBlock) -> HrDocBlock {
    HrDocBlock {
        kind: x.kind,
        lang: x.lang,
        n: x.n,
        heading: x.heading,
        segments: x.segments.into_iter().map(hr_segment_out).collect(),
        date: x.date,
        roles: x.roles,
        tone: x.tone,
        lines: x.lines,
        align: x.align,
    }
}

#[cfg(feature = "hr")]
fn hr_rendered_out(x: dutiva_core::hr_documents::HrRendered) -> HrRendered {
    HrRendered {
        blocks: x.blocks.into_iter().map(hr_doc_block_out).collect(),
        filled: x.filled,
        total: x.total,
    }
}

#[cfg(feature = "hr")]
fn hr_doc_context_in(x: HrDocContext) -> dutiva_core::hr_documents::HrDocContext {
    dutiva_core::hr_documents::HrDocContext {
        jurisdiction: x.jurisdiction,
        lang: x.lang,
        today: x.today,
        org_name: x.org_name,
        headcount: x.headcount,
        unionized: x.unionized,
    }
}

#[cfg(feature = "hr")]
fn hr_document_out(x: dutiva_core::hr_documents::HrDocument) -> HrDocument {
    HrDocument {
        id: x.id,
        reference: x.reference,
        title: x.title,
        template_tid: x.template_tid,
        employee_id: x.employee_id,
        case_id: x.case_id,
        jurisdiction: x.jurisdiction,
        language: x.language,
        status: x.status,
        signature_status: x.signature_status,
        risk: x.risk,
        review_status: x.review_status,
        current_version: x.current_version,
        created_at: x.created_at,
        pending_sync: x.pending_sync,
        sync_error: x.sync_error,
    }
}

#[cfg(feature = "hr")]
fn hr_doc_event_out(x: dutiva_core::hr_documents::HrDocEvent) -> HrDocEvent {
    HrDocEvent {
        event: x.event,
        actor: x.actor,
        meta: x.meta,
        at: x.at,
    }
}

#[cfg(feature = "hr")]
fn hr_signer_out(x: dutiva_core::hr_documents::HrSigner) -> HrSigner {
    HrSigner {
        name: x.name,
        email: x.email,
        kind: x.kind,
        order: x.order,
        status: x.status,
        signed_at: x.signed_at,
    }
}

#[cfg(feature = "hr")]
fn hr_signer_in(x: HrSigner) -> dutiva_core::hr_documents::HrSigner {
    dutiva_core::hr_documents::HrSigner {
        name: x.name,
        email: x.email,
        kind: x.kind,
        order: x.order,
        status: x.status,
        signed_at: x.signed_at,
    }
}

#[cfg(feature = "hr")]
fn hr_document_detail_out(x: dutiva_core::hr_documents::HrDocumentDetail) -> HrDocumentDetail {
    HrDocumentDetail {
        document: hr_document_out(x.document),
        blocks: x.blocks.into_iter().map(hr_doc_block_out).collect(),
        events: x.events.into_iter().map(hr_doc_event_out).collect(),
        signers: x.signers.into_iter().map(hr_signer_out).collect(),
    }
}

#[cfg(feature = "hr")]
fn hr_new_document_in(x: HrNewDocument) -> dutiva_core::hr_documents::HrNewDocument {
    dutiva_core::hr_documents::HrNewDocument {
        tid: x.tid,
        answers: x.answers.into_iter().map(hr_answer_in).collect(),
        jurisdiction: x.jurisdiction,
        language: x.language,
        employee_id: x.employee_id,
        case_id: x.case_id,
    }
}

/// The HR template library, in `lang`, with how each applies to an
/// organization of `headcount` people.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_document_templates(
    lang: String,
    headcount: u32,
    unionized: bool,
) -> Vec<HrTemplateSummary> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_documents::hr_document_templates(&lang, headcount, unionized)
            .into_iter()
            .map(hr_template_summary_out)
            .collect()
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&headcount, &unionized);
        Vec::new()
    }
}

/// The library's categories, in order.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_document_categories(lang: String) -> Vec<HrTemplateCategory> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_documents::hr_document_categories(&lang)
            .into_iter()
            .map(hr_template_category_out)
            .collect()
    }
    #[cfg(not(feature = "hr"))]
    {
        Vec::new()
    }
}

/// A template's questions.
///
/// # Errors
/// `InvalidHr("no_template")`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_document_questions(
    tid: String,
    lang: String,
) -> Result<Vec<HrTemplateQuestion>, Failure> {
    #[cfg(feature = "hr")]
    {
        Ok(
            dutiva_core::hr_documents::hr_document_questions(&tid, &lang)?
                .into_iter()
                .map(hr_template_question_out)
                .collect(),
        )
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&lang);
        unsupported_product()
    }
}

/// A template filled with `answers` for `ctx`.
///
/// # Errors
/// `InvalidHr` (`no_template`, `bad_jurisdiction`, `bad_language`).
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_render_document(
    tid: String,
    answers: Vec<HrAnswer>,
    ctx: HrDocContext,
) -> Result<HrRendered, Failure> {
    #[cfg(feature = "hr")]
    {
        let answers: Vec<_> = answers.into_iter().map(hr_answer_in).collect();
        Ok(hr_rendered_out(
            dutiva_core::hr_documents::hr_render_document(&tid, &answers, &hr_doc_context_in(ctx))?,
        ))
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&answers, &ctx);
        unsupported_product()
    }
}

// ---------------------------------------- HR workflows and knowledge (ADR-0020)

/// A workflow, as the list shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowSummary {
    /// Its slug.
    pub slug: String,
    /// Its title.
    pub title: String,
    /// What it is for.
    pub summary: String,
    /// The jurisdictions it covers.
    pub jurisdictions: Vec<String>,
    /// Minutes a run takes.
    pub est_minutes: u32,
    /// It computes a figure.
    pub calculator: bool,
}

/// One choice at a step.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowOption {
    /// Its id.
    pub id: String,
    /// What it says.
    pub label: String,
    /// Why pick it.
    pub detail: Option<String>,
}

/// One part of a score.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowDomain {
    /// What it measures.
    pub domain: String,
    /// Points.
    pub total: u32,
    /// Points available.
    pub max: u32,
}

/// One figure a formula ending shows.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFormulaLine {
    /// What it is.
    pub label: String,
    /// The figure in words.
    pub value: String,
    /// An amount in dollars, to format as money.
    pub amount: Option<String>,
}

/// The step a run is at.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowStep {
    /// Its id.
    pub id: String,
    /// Its kind.
    pub kind: String,
    /// Its title.
    pub title: String,
    /// What it is for.
    pub body: String,
    /// What goes wrong here.
    pub caution: Option<String>,
    /// The choices.
    pub options: Vec<HrFlowOption>,
    /// What to do.
    pub points: Vec<String>,
    /// The field's label.
    pub label: Option<String>,
    /// The field's unit.
    pub unit: Option<String>,
    /// The field takes decimals.
    pub decimal: bool,
    /// An ending's tone.
    pub tone: Option<String>,
    /// Templates to make it official.
    pub documents: Vec<String>,
    /// Why no document.
    pub no_document: Option<String>,
    /// The figures.
    pub lines: Vec<HrFormulaLine>,
    /// The score.
    pub percent: Option<u32>,
    /// The score's parts.
    pub domains: Vec<HrFlowDomain>,
}

/// One answered step of a run.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowAnswered {
    /// The step's title.
    pub step: String,
    /// What was chosen or typed.
    pub answer: Option<String>,
}

/// A run, where it stands.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowRun {
    /// The run's id.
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
    /// When it changed.
    pub updated_at: Option<String>,
}

/// A guide or article, as the list shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuideSummary {
    /// Its slug or id.
    pub slug: String,
    /// Its title.
    pub title: String,
    /// What it covers.
    pub summary: String,
    /// Its tag.
    pub tag: String,
    /// Its jurisdictions.
    pub jurisdictions: Vec<String>,
    /// Minutes to read.
    pub reading_minutes: Option<u32>,
    /// A full guide.
    pub guide: bool,
}

/// A paragraph, list or contrast of a guide.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuideBlock {
    /// `p`, `list` or `contrast`.
    pub kind: String,
    /// A paragraph.
    pub text: Option<String>,
    /// A list's items.
    pub items: Vec<String>,
    /// What to do instead.
    pub instead: Option<String>,
    /// What not to do.
    pub not_this: Option<String>,
}

/// A section of a guide.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuideSection {
    /// Its heading.
    pub heading: String,
    /// Its blocks.
    pub blocks: Vec<HrGuideBlock>,
}

/// A note for one jurisdiction.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuideNote {
    /// The jurisdiction.
    pub jurisdiction: String,
    /// The note.
    pub text: String,
}

/// A guide opened.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuide {
    /// Its summary.
    pub summary: HrGuideSummary,
    /// Its sections.
    pub sections: Vec<HrGuideSection>,
    /// Per-jurisdiction notes.
    pub notes: Vec<HrGuideNote>,
    /// Templates.
    pub related_templates: Vec<String>,
    /// Workflows.
    pub related_flows: Vec<String>,
}

/// A change in a watched law.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrLawUpdate {
    /// Its id.
    pub id: String,
    /// The jurisdiction.
    pub jurisdiction: String,
    /// The law.
    pub law_name: String,
    /// Where it is published.
    pub url: String,
    /// What changed.
    pub summary: Option<String>,
    /// A machine's analysis, not yet reviewed.
    pub machine: bool,
    /// When noticed.
    pub detected_at: Option<String>,
}

#[cfg(feature = "hr")]
fn hr_flow_summary_out(x: dutiva_core::hr_flows::HrFlowSummary) -> HrFlowSummary {
    HrFlowSummary {
        slug: x.slug,
        title: x.title,
        summary: x.summary,
        jurisdictions: x.jurisdictions,
        est_minutes: x.est_minutes,
        calculator: x.calculator,
    }
}

#[cfg(feature = "hr")]
fn hr_flow_option_out(x: dutiva_core::hr_flows::HrFlowOption) -> HrFlowOption {
    HrFlowOption {
        id: x.id,
        label: x.label,
        detail: x.detail,
    }
}

#[cfg(feature = "hr")]
fn hr_flow_domain_out(x: dutiva_core::hr_flows::HrFlowDomain) -> HrFlowDomain {
    HrFlowDomain {
        domain: x.domain,
        total: x.total,
        max: x.max,
    }
}

#[cfg(feature = "hr")]
fn hr_formula_line_out(x: dutiva_core::hr_flows::HrFormulaLine) -> HrFormulaLine {
    HrFormulaLine {
        label: x.label,
        value: x.value,
        amount: x.amount,
    }
}

#[cfg(feature = "hr")]
fn hr_flow_step_out(x: dutiva_core::hr_flows::HrFlowStep) -> HrFlowStep {
    HrFlowStep {
        id: x.id,
        kind: x.kind,
        title: x.title,
        body: x.body,
        caution: x.caution,
        options: x.options.into_iter().map(hr_flow_option_out).collect(),
        points: x.points,
        label: x.label,
        unit: x.unit,
        decimal: x.decimal,
        tone: x.tone,
        documents: x.documents,
        no_document: x.no_document,
        lines: x.lines.into_iter().map(hr_formula_line_out).collect(),
        percent: x.percent,
        domains: x.domains.into_iter().map(hr_flow_domain_out).collect(),
    }
}

#[cfg(feature = "hr")]
fn hr_flow_answered_out(x: dutiva_core::hr_flows::HrFlowAnswered) -> HrFlowAnswered {
    HrFlowAnswered {
        step: x.step,
        answer: x.answer,
    }
}

#[cfg(feature = "hr")]
fn hr_flow_run_out(x: dutiva_core::hr_flows::HrFlowRun) -> HrFlowRun {
    HrFlowRun {
        id: x.id,
        slug: x.slug,
        title: x.title,
        step: hr_flow_step_out(x.step),
        progress: x.progress,
        can_back: x.can_back,
        complete: x.complete,
        answered: x.answered.into_iter().map(hr_flow_answered_out).collect(),
        updated_at: x.updated_at,
    }
}

#[cfg(feature = "hr")]
fn hr_guide_summary_out(x: dutiva_core::hr_flows::HrGuideSummary) -> HrGuideSummary {
    HrGuideSummary {
        slug: x.slug,
        title: x.title,
        summary: x.summary,
        tag: x.tag,
        jurisdictions: x.jurisdictions,
        reading_minutes: x.reading_minutes,
        guide: x.guide,
    }
}

#[cfg(feature = "hr")]
fn hr_guide_block_out(x: dutiva_core::hr_flows::HrGuideBlock) -> HrGuideBlock {
    HrGuideBlock {
        kind: x.kind,
        text: x.text,
        items: x.items,
        instead: x.instead,
        not_this: x.not_this,
    }
}

#[cfg(feature = "hr")]
fn hr_guide_section_out(x: dutiva_core::hr_flows::HrGuideSection) -> HrGuideSection {
    HrGuideSection {
        heading: x.heading,
        blocks: x.blocks.into_iter().map(hr_guide_block_out).collect(),
    }
}

#[cfg(feature = "hr")]
fn hr_guide_note_out(x: dutiva_core::hr_flows::HrGuideNote) -> HrGuideNote {
    HrGuideNote {
        jurisdiction: x.jurisdiction,
        text: x.text,
    }
}

#[cfg(feature = "hr")]
fn hr_guide_out(x: dutiva_core::hr_flows::HrGuide) -> HrGuide {
    HrGuide {
        summary: hr_guide_summary_out(x.summary),
        sections: x.sections.into_iter().map(hr_guide_section_out).collect(),
        notes: x.notes.into_iter().map(hr_guide_note_out).collect(),
        related_templates: x.related_templates,
        related_flows: x.related_flows,
    }
}

#[cfg(feature = "hr")]
fn hr_law_update_out(x: dutiva_core::hr_flows::HrLawUpdate) -> HrLawUpdate {
    HrLawUpdate {
        id: x.id,
        jurisdiction: x.jurisdiction,
        law_name: x.law_name,
        url: x.url,
        summary: x.summary,
        machine: x.machine,
        detected_at: x.detected_at,
    }
}

/// Every HR workflow, in `lang`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_flows(lang: String) -> Vec<HrFlowSummary> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_flows::hr_flows(&lang)
            .into_iter()
            .map(hr_flow_summary_out)
            .collect()
    }
    #[cfg(not(feature = "hr"))]
    {
        Vec::new()
    }
}

/// The HR guides, then the short articles, in `lang`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_guides(lang: String) -> Vec<HrGuideSummary> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_flows::hr_guides(&lang)
            .into_iter()
            .map(hr_guide_summary_out)
            .collect()
    }
    #[cfg(not(feature = "hr"))]
    {
        Vec::new()
    }
}

/// One HR guide.
///
/// # Errors
/// `InvalidHr("not_found")`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_guide(slug: String, lang: String) -> Result<HrGuide, Failure> {
    #[cfg(feature = "hr")]
    {
        Ok(hr_guide_out(dutiva_core::hr_flows::hr_guide(&slug, &lang)?))
    }
    #[cfg(not(feature = "hr"))]
    {
        let _ = (&lang);
        unsupported_product()
    }
}

// ------------------------------------------- HR schema-driven records (ADR-0020)

/// One field, as the app draws its form.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFieldSpec {
    /// Its key (the server's column).
    pub key: String,
    /// `text`, `para`, `date`, `whole`, `money`, `choice`, `flag`, `lines` or `person`.
    pub kind: String,
    /// It must be filled.
    pub required: bool,
    /// The server's words, for `choice`.
    pub options: Vec<String>,
    /// The most characters.
    pub max: Option<u32>,
}

/// One record kind, as the app draws it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrRecordSpec {
    /// Its name.
    pub kind: String,
    /// Its module.
    pub module: String,
    /// It belongs to a person.
    pub of_person: bool,
    /// The field that titles it.
    pub title: String,
    /// It cannot be changed once saved.
    pub insert_only: bool,
    /// Its fields.
    pub fields: Vec<HrFieldSpec>,
}

/// One field's value, as words.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFieldValue {
    /// The field's key.
    pub key: String,
    /// Its value.
    pub value: String,
}

/// One record of a kind.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGenericRecord {
    /// Its id.
    pub id: String,
    /// The person it belongs to.
    pub person_id: Option<String>,
    /// Its fields' values.
    pub values: Vec<HrFieldValue>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Not yet on the server.
    pub pending_sync: bool,
    /// The server's refusal.
    pub sync_error: Option<String>,
}

#[cfg(feature = "hr")]
fn hr_field_spec_out(x: dutiva_core::hr_more::HrFieldSpec) -> HrFieldSpec {
    HrFieldSpec {
        key: x.key,
        kind: x.kind,
        required: x.required,
        options: x.options,
        max: x.max,
    }
}

#[cfg(feature = "hr")]
fn hr_record_spec_out(x: dutiva_core::hr_more::HrRecordSpec) -> HrRecordSpec {
    HrRecordSpec {
        kind: x.kind,
        module: x.module,
        of_person: x.of_person,
        title: x.title,
        insert_only: x.insert_only,
        fields: x.fields.into_iter().map(hr_field_spec_out).collect(),
    }
}

#[cfg(feature = "hr")]
fn hr_field_value_out(x: dutiva_core::hr_more::HrFieldValue) -> HrFieldValue {
    HrFieldValue {
        key: x.key,
        value: x.value,
    }
}

#[cfg(feature = "hr")]
fn hr_field_value_in(x: HrFieldValue) -> dutiva_core::hr_more::HrFieldValue {
    dutiva_core::hr_more::HrFieldValue {
        key: x.key,
        value: x.value,
    }
}

#[cfg(feature = "hr")]
fn hr_generic_record_out(x: dutiva_core::hr_more::HrGenericRecord) -> HrGenericRecord {
    HrGenericRecord {
        id: x.id,
        person_id: x.person_id,
        values: x.values.into_iter().map(hr_field_value_out).collect(),
        created_at: x.created_at,
        pending_sync: x.pending_sync,
        sync_error: x.sync_error,
    }
}

/// Every schema-driven HR record kind, with its fields.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_record_specs() -> Vec<HrRecordSpec> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_more::hr_record_specs()
            .into_iter()
            .map(hr_record_spec_out)
            .collect()
    }
    #[cfg(not(feature = "hr"))]
    {
        Vec::new()
    }
}

// ------------------------------------------------ HR settings (ADR-0020)

/// The organization's settings.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrOrganization {
    /// Its id.
    pub id: String,
    /// Its name.
    pub name: String,
    /// Its legal name.
    pub legal_name: Option<String>,
    /// Its website.
    pub website: Option<String>,
    /// Its industry.
    pub industry: Option<String>,
    /// Its main jurisdiction.
    pub default_jurisdiction: String,
    /// `EN`, `FR` or `BOTH`.
    pub default_language: String,
    /// Every jurisdiction it has people in.
    pub jurisdictions: Vec<String>,
    /// The HR modules it does not use.
    pub modules_off: Vec<String>,
    /// Days between policy reviews.
    pub policy_review_days: u32,
    /// Days between signing reminders.
    pub signing_reminder_days: u32,
    /// Its plan: the server's.
    pub plan: String,
    /// Its subscription's status.
    pub subscription_status: String,
    /// `monthly` or `annual`.
    pub billing_period: String,
    /// Not yet on the server.
    pub pending_sync: bool,
    /// The server's refusal.
    pub sync_error: Option<String>,
}

/// One member of the team.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTeamMember {
    /// The membership's id.
    pub member_id: String,
    /// Their account's id.
    pub user_id: String,
    /// Their email.
    pub email: String,
    /// Their name.
    pub display_name: String,
    /// Their role.
    pub role: String,
    /// Their status.
    pub status: String,
    /// Modules a scoped member opens.
    pub granted_modules: Vec<String>,
    /// When their access ends.
    pub access_expires_at: Option<String>,
    /// The signed-in member.
    pub me: bool,
}

/// An invitation not yet accepted.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrInvitation {
    /// Its id.
    pub id: String,
    /// Who it is for.
    pub email: String,
    /// The role it gives.
    pub role: String,
    /// When it expires.
    pub expires_at: Option<String>,
}

#[cfg(feature = "hr")]
fn hr_organization_out(x: dutiva_core::hr_settings::HrOrganization) -> HrOrganization {
    HrOrganization {
        id: x.id,
        name: x.name,
        legal_name: x.legal_name,
        website: x.website,
        industry: x.industry,
        default_jurisdiction: x.default_jurisdiction,
        default_language: x.default_language,
        jurisdictions: x.jurisdictions,
        modules_off: x.modules_off,
        policy_review_days: x.policy_review_days,
        signing_reminder_days: x.signing_reminder_days,
        plan: x.plan,
        subscription_status: x.subscription_status,
        billing_period: x.billing_period,
        pending_sync: x.pending_sync,
        sync_error: x.sync_error,
    }
}

#[cfg(feature = "hr")]
fn hr_organization_in(x: HrOrganization) -> dutiva_core::hr_settings::HrOrganization {
    dutiva_core::hr_settings::HrOrganization {
        id: x.id,
        name: x.name,
        legal_name: x.legal_name,
        website: x.website,
        industry: x.industry,
        default_jurisdiction: x.default_jurisdiction,
        default_language: x.default_language,
        jurisdictions: x.jurisdictions,
        modules_off: x.modules_off,
        policy_review_days: x.policy_review_days,
        signing_reminder_days: x.signing_reminder_days,
        plan: x.plan,
        subscription_status: x.subscription_status,
        billing_period: x.billing_period,
        pending_sync: x.pending_sync,
        sync_error: x.sync_error,
    }
}

#[cfg(feature = "hr")]
fn hr_team_member_out(x: dutiva_core::hr_settings::HrTeamMember) -> HrTeamMember {
    HrTeamMember {
        member_id: x.member_id,
        user_id: x.user_id,
        email: x.email,
        display_name: x.display_name,
        role: x.role,
        status: x.status,
        granted_modules: x.granted_modules,
        access_expires_at: x.access_expires_at,
        me: x.me,
    }
}

#[cfg(feature = "hr")]
fn hr_invitation_out(x: dutiva_core::hr_settings::HrInvitation) -> HrInvitation {
    HrInvitation {
        id: x.id,
        email: x.email,
        role: x.role,
        expires_at: x.expires_at,
    }
}

// ------------------------------------- HR export, support, memory (ADR-0020)

/// One fact the Advisor keeps.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrMemoryFact {
    /// Its id.
    pub id: String,
    /// `person`, `case` or `thread`.
    pub scope: String,
    /// Whose.
    pub entity_id: String,
    /// Its category.
    pub category: String,
    /// The fact.
    pub statement: String,
    /// A person confirmed it.
    pub confirmed: bool,
    /// Its status.
    pub status: Option<String>,
    /// Where it came from.
    pub source: String,
    /// When it was learned.
    pub learned_at: Option<String>,
    /// It is sensitive.
    pub sensitive: bool,
    /// When a legal hold was placed on it.
    pub legal_hold_since: Option<String>,
    /// Not yet on the server.
    pub pending_sync: bool,
    /// The server's refusal.
    pub sync_error: Option<String>,
}

/// A support request's receipt.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTicket {
    /// Its reference.
    pub reference: String,
    /// Its status.
    pub status: String,
}

#[cfg(feature = "hr")]
fn hr_memory_fact_out(x: dutiva_core::hr_care::HrMemoryFact) -> HrMemoryFact {
    HrMemoryFact {
        id: x.id,
        scope: x.scope,
        entity_id: x.entity_id,
        category: x.category,
        statement: x.statement,
        confirmed: x.confirmed,
        status: x.status,
        source: x.source,
        learned_at: x.learned_at,
        sensitive: x.sensitive,
        legal_hold_since: x.legal_hold_since,
        pending_sync: x.pending_sync,
        sync_error: x.sync_error,
    }
}

#[cfg(feature = "hr")]
fn hr_ticket_out(x: dutiva_core::hr_care::HrTicket) -> HrTicket {
    HrTicket {
        reference: x.reference,
        status: x.status,
    }
}

// ------------------------------------------------- HR analytics (ADR-0020)

/// One month's value.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrMonthPoint {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The value that month.
    pub value: u32,
}

/// One item that needs attention.
#[derive(Debug, Clone, PartialEq, Eq)]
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

/// A count under a key.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrCount {
    /// The key.
    pub key: String,
    /// How many.
    pub value: u32,
}

/// An open case and its age.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAgedCase {
    /// The case's id.
    pub id: String,
    /// Its title.
    pub title: String,
    /// Whole days open.
    pub days: i32,
}

/// One dated expiry.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrExpiry {
    /// The record's id.
    pub id: String,
    /// What expires.
    pub name: String,
    /// Whose.
    pub person_id: Option<String>,
    /// Their name.
    pub person_name: Option<String>,
    /// Their jurisdiction.
    pub jurisdiction: Option<String>,
    /// When.
    pub expiry: String,
    /// Already expired.
    pub expired: bool,
}

/// Expiries in their buckets.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrExpiries {
    /// Any record of the kind exists.
    pub has_records: bool,
    /// Expired.
    pub expired: u32,
    /// Within 30 days.
    pub within_30: u32,
    /// 31 to 60 days.
    pub within_60: u32,
    /// 61 to 90 days.
    pub within_90: u32,
    /// Soonest first.
    pub rows: Vec<HrExpiry>,
}

/// A probation ending soon.
#[derive(Debug, Clone, PartialEq, Eq)]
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

/// Someone on leave now.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrLeaveNow {
    /// The leave's id; none without a record.
    pub id: Option<String>,
    /// The person.
    pub person_id: String,
    /// Their name.
    pub name: String,
    /// The leave's type.
    pub leave_type: Option<String>,
    /// A protected leave.
    pub protected: bool,
    /// Expected back.
    pub returns: Option<String>,
    /// Back within 14 days.
    pub imminent: bool,
}

/// Everything the analytics page shows.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "hr")]
fn hr_month_point_out(x: dutiva_core::hr_analytics::HrMonthPoint) -> HrMonthPoint {
    HrMonthPoint {
        month: x.month,
        value: x.value,
    }
}

#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
fn hr_count_out(x: dutiva_core::hr_analytics::HrCount) -> HrCount {
    HrCount {
        key: x.key,
        value: x.value,
    }
}

#[cfg(feature = "hr")]
fn hr_aged_case_out(x: dutiva_core::hr_analytics::HrAgedCase) -> HrAgedCase {
    HrAgedCase {
        id: x.id,
        title: x.title,
        days: i32::try_from(x.days).unwrap_or(i32::MAX),
    }
}

#[cfg(feature = "hr")]
fn hr_expiry_out(x: dutiva_core::hr_analytics::HrExpiry) -> HrExpiry {
    HrExpiry {
        id: x.id,
        name: x.name,
        person_id: x.person_id,
        person_name: x.person_name,
        jurisdiction: x.jurisdiction,
        expiry: x.expiry,
        expired: x.expired,
    }
}

#[cfg(feature = "hr")]
fn hr_expiries_out(x: dutiva_core::hr_analytics::HrExpiries) -> HrExpiries {
    HrExpiries {
        has_records: x.has_records,
        expired: x.expired,
        within_30: x.within_30,
        within_60: x.within_60,
        within_90: x.within_90,
        rows: x.rows.into_iter().map(hr_expiry_out).collect(),
    }
}

#[cfg(feature = "hr")]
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

#[cfg(feature = "hr")]
fn hr_leave_now_out(x: dutiva_core::hr_analytics::HrLeaveNow) -> HrLeaveNow {
    HrLeaveNow {
        id: x.id,
        person_id: x.person_id,
        name: x.name,
        leave_type: x.leave_type,
        protected: x.protected,
        returns: x.returns,
        imminent: x.imminent,
    }
}

#[cfg(feature = "hr")]
fn hr_analytics_out(x: dutiva_core::hr_analytics::HrAnalytics) -> HrAnalytics {
    HrAnalytics {
        score: x.score,
        capped: x.capped,
        score_history: x
            .score_history
            .into_iter()
            .map(hr_month_point_out)
            .collect(),
        score_delta: x.score_delta.and_then(|v| i32::try_from(v).ok()),
        attention: x.attention.into_iter().map(hr_attention_out).collect(),
        attention_total: x.attention_total,
        active: x.active,
        headcount: x.headcount.into_iter().map(hr_count_out).collect(),
        headcount_history: x
            .headcount_history
            .into_iter()
            .map(hr_month_point_out)
            .collect(),
        open_cases: x.open_cases.into_iter().map(hr_aged_case_out).collect(),
        case_average_days: i32::try_from(x.case_average_days).unwrap_or(i32::MAX),
        certifications: hr_expiries_out(x.certifications),
        documents: hr_expiries_out(x.documents),
        has_probation_dates: x.has_probation_dates,
        milestones: x.milestones.into_iter().map(hr_milestone_out).collect(),
        on_leave: x.on_leave.into_iter().map(hr_leave_now_out).collect(),
        turnover_tenths: x.turnover_tenths,
        turnover_delta_tenths: x.turnover_delta_tenths.and_then(|v| i32::try_from(v).ok()),
    }
}

// ------------------------------------------------- HR candidate assessments (ADR-0020)

/// One `key: value` line of a free-form part.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDataLine {
    /// The key, dotted for nesting.
    pub key: String,
    /// The value, as text.
    pub value: String,
}

/// A claim the screening weighed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrClaim {
    /// What the candidate claims.
    pub claim: String,
    /// What backs it.
    pub evidence: String,
    /// `high`, `medium` or `low`.
    pub confidence: String,
    /// Specificity, or contribution clarity.
    pub quality: String,
    /// The figures an outcome names.
    pub metrics: Vec<String>,
    /// What is missing.
    pub missing: Option<String>,
}

/// A skill the screening looked for.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrSkill {
    /// The skill.
    pub skill: String,
    /// Shown in the evidence.
    pub demonstrated: bool,
    /// What shows it.
    pub evidence: String,
    /// Its level.
    pub proficiency: String,
}

/// A candidate's evidence screening.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrScreening {
    /// The quality of the evidence.
    pub evidence_quality: String,
    /// The confidence.
    pub confidence: String,
    /// What could not be found.
    pub missing_info: Vec<String>,
    /// Relevant experience.
    pub experience: Vec<HrClaim>,
    /// Outcomes.
    pub outcomes: Vec<HrClaim>,
    /// Skills.
    pub skills: Vec<HrSkill>,
    /// Scope: team size.
    pub team_size: String,
    /// Scope: scale.
    pub scale: String,
    /// Scope: complexity.
    pub complexity: String,
    /// The scope's confidence.
    pub scope_confidence: String,
    /// The trajectory.
    pub progression: String,
    /// What shows it.
    pub trajectory_evidence: String,
    /// What was learned.
    pub learning: String,
    /// The trajectory's confidence.
    pub trajectory_confidence: String,
    /// The domain.
    pub domain: String,
    /// Its level.
    pub domain_level: String,
    /// What shows it.
    pub domain_evidence: String,
    /// The domain's confidence.
    pub domain_confidence: String,
}

/// A candidate's work sample.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrWorkSample {
    /// Its type.
    pub assessment_type: String,
    /// The scenario.
    pub scenario: String,
    /// What was handed in.
    pub submission: String,
    /// AI help was allowed.
    pub ai_allowed: bool,
    /// AI use was detected.
    pub ai_detected: bool,
    /// How long it took.
    pub time_taken: Option<String>,
    /// Its status.
    pub status: String,
    /// Who evaluated it.
    pub evaluator: Option<String>,
    /// The evaluation.
    pub evaluation: Vec<HrDataLine>,
    /// When assigned.
    pub assigned: Option<String>,
    /// When completed.
    pub completed: Option<String>,
}

/// A candidate's defense interview.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrInterview {
    /// Its format.
    pub format: String,
    /// When.
    pub scheduled: String,
    /// Who interviews.
    pub interviewers: Vec<String>,
    /// Its status.
    pub status: String,
    /// The conversation.
    pub conversation: Vec<HrDataLine>,
    /// The assessment.
    pub assessment: Vec<HrDataLine>,
}

/// A candidate's five authenticity scores.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAuthenticity {
    /// Qualification.
    pub qualification: String,
    /// Evidence.
    pub evidence: String,
    /// Capability.
    pub capability: String,
    /// Reasoning.
    pub reasoning: String,
    /// Motivation.
    pub motivation: String,
    /// Overall.
    pub overall: String,
    /// Why.
    pub explanations: Vec<HrDataLine>,
    /// When they last changed.
    pub updated: Option<String>,
}

/// The candidate's profile, with their résumé as text.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "careers")]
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

#[cfg(feature = "careers")]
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

/// One posting on the public board.
#[derive(Debug, Clone, PartialEq, Eq)]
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
    /// As the employer wrote it ("Full-time").
    pub employment: String,
    /// The role, in the employer's words.
    pub description: String,
    /// What it asks for.
    pub requirements: Vec<String>,
    /// What the role does.
    pub responsibilities: Vec<String>,
    /// What it offers.
    pub benefits: Vec<String>,
    /// The salary's floor, decimal text, if published.
    pub salary_min: Option<String>,
    /// The salary's ceiling, decimal text, if published.
    pub salary_max: Option<String>,
    /// `year` or `hour`.
    pub salary_period: String,
    /// A word from the employer.
    pub employer_blurb: Option<String>,
    /// When it was posted (RFC 3339).
    pub posted: Option<String>,
    /// When applications close (RFC 3339), if they do.
    pub closing: Option<String>,
    /// `remote`, `hybrid` or `onsite`.
    pub workplace: String,
}

#[cfg(feature = "careers")]
fn careers_posting_out(x: dutiva_core::careers::CareersPosting) -> CareersPosting {
    CareersPosting {
        id: x.id,
        slug: x.slug,
        organization_name: x.organization_name,
        title: x.title,
        department: x.department,
        location: x.location,
        employment: x.employment,
        description: x.description,
        requirements: x.requirements,
        responsibilities: x.responsibilities,
        benefits: x.benefits,
        salary_min: x.salary_min,
        salary_max: x.salary_max,
        salary_period: x.salary_period,
        employer_blurb: x.employer_blurb,
        posted: x.posted,
        closing: x.closing,
        workplace: x.workplace,
    }
}

/// What the board shows; every field empty or zero shows everything.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct CareersBoardFilter {
    /// Words to look for.
    pub query: String,
    /// One location, exactly.
    pub location: String,
    /// `remote`, `hybrid` or `onsite`.
    pub workplace: String,
    /// One employer, exactly.
    pub employer: String,
    /// One team, exactly.
    pub department: String,
    /// A yearly salary the posting must reach.
    pub salary_min: u32,
    /// `newest` or `relevance`.
    pub sort: String,
}

#[cfg(feature = "careers")]
fn careers_filter_in(x: CareersBoardFilter) -> dutiva_core::careers::CareersBoardFilter {
    dutiva_core::careers::CareersBoardFilter {
        query: x.query,
        location: x.location,
        workplace: x.workplace,
        employer: x.employer,
        department: x.department,
        salary_min: x.salary_min,
        sort: x.sort,
    }
}

/// The board's filter choices.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersFacets {
    /// The locations, sorted.
    pub locations: Vec<String>,
    /// The employers, sorted.
    pub employers: Vec<String>,
    /// The teams, sorted.
    pub departments: Vec<String>,
    /// `remote`, `hybrid`, `onsite`, those present.
    pub workplaces: Vec<String>,
    /// The salary floors at least one posting reaches.
    pub salary_bands: Vec<u32>,
}

#[cfg(feature = "careers")]
fn careers_facets_out(x: dutiva_core::careers::CareersFacets) -> CareersFacets {
    CareersFacets {
        locations: x.locations,
        employers: x.employers,
        departments: x.departments,
        workplaces: x.workplaces,
        salary_bands: x.salary_bands,
    }
}

/// One of the candidate's applications.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "careers")]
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

/// What a résumé says, as far as the rules can tell.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersResumeFields {
    /// The résumé's words.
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
    /// "City, ON" near the top.
    pub location: Option<String>,
    /// The line under the name.
    pub headline: Option<String>,
    /// The summary section.
    pub summary: Option<String>,
    /// The current role.
    pub current_role: Option<String>,
    /// Years of experience.
    pub years_experience: Option<u32>,
}

#[cfg(feature = "careers")]
fn careers_resume_out(x: dutiva_core::careers_resume::CareersResumeFields) -> CareersResumeFields {
    CareersResumeFields {
        text: x.text,
        name: x.name,
        email: x.email,
        phone: x.phone,
        linkedin: x.linkedin,
        website: x.website,
        location: x.location,
        headline: x.headline,
        summary: x.summary,
        current_role: x.current_role,
        years_experience: x.years_experience,
    }
}

#[cfg(feature = "careers")]
fn careers_resume_in(x: CareersResumeFields) -> dutiva_core::careers_resume::CareersResumeFields {
    dutiva_core::careers_resume::CareersResumeFields {
        text: x.text,
        name: x.name,
        email: x.email,
        phone: x.phone,
        linkedin: x.linkedin,
        website: x.website,
        location: x.location,
        headline: x.headline,
        summary: x.summary,
        current_role: x.current_role,
        years_experience: x.years_experience,
    }
}

/// The job-search agent's settings.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "careers")]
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

#[cfg(feature = "careers")]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "careers")]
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

/// What a search found and did.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "careers")]
fn careers_scan_out(x: dutiva_core::careers_more::CareersAgentScan) -> CareersAgentScan {
    CareersAgentScan {
        discovered: x.discovered,
        scored: x.scored,
        prepared: x.prepared,
        submitted: x.submitted,
        errors: x.errors,
    }
}

/// What one of the four tools gave back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersToolResult {
    /// The tool.
    pub tool: String,
    /// The tailored résumé or the cover letter.
    pub text: Option<String>,
    /// The match score.
    pub score: Option<u32>,
    /// What to change to match better.
    pub suggestions: Vec<String>,
    /// Questions to prepare for.
    pub questions: Vec<String>,
    /// Points to make.
    pub talking_points: Vec<String>,
}

#[cfg(feature = "careers")]
fn careers_tool_out(x: dutiva_core::careers_more::CareersToolResult) -> CareersToolResult {
    CareersToolResult {
        tool: x.tool,
        text: x.text,
        score: x.score,
        suggestions: x.suggestions,
        questions: x.questions,
        talking_points: x.talking_points,
    }
}

/// The candidate's own model, as kept.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// A key is kept for it.
    pub has_key: bool,
    /// A cloud provider.
    pub cloud: bool,
}

#[cfg(feature = "careers")]
fn careers_own_out(x: dutiva_core::careers_claire::CareersOwnModel) -> CareersOwnModel {
    CareersOwnModel {
        url: x.url,
        model: x.model,
        has_key: x.has_key,
        cloud: x.cloud,
    }
}

/// One conversation with Claire.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersClaireThread {
    /// Its id.
    pub id: String,
    /// Its title, or its first words.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only.
    pub local: bool,
}

#[cfg(feature = "careers")]
fn careers_thread_out(x: dutiva_core::careers_claire::CareersClaireThread) -> CareersClaireThread {
    CareersClaireThread {
        id: x.id,
        title: x.title,
        updated_at: x.updated_at,
        local: x.local,
    }
}

/// One message in a conversation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersClaireMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
}

#[cfg(feature = "careers")]
fn careers_message_out(
    x: dutiva_core::careers_claire::CareersClaireMessage,
) -> CareersClaireMessage {
    CareersClaireMessage {
        role: x.role,
        content: x.content,
        at: x.at,
    }
}

/// What a send gave back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersClaireReply {
    /// `reply` or `crisis`.
    pub kind: String,
    /// The conversation it went into.
    pub thread_id: Option<String>,
    /// Claire's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// Someone else is in danger: 911 first.
    pub others: bool,
    /// Up to three short things to ask next.
    pub suggests: Vec<String>,
    /// Where her answer came from.
    pub sources: Vec<String>,
}

#[cfg(feature = "careers")]
fn careers_reply_out(x: dutiva_core::careers_claire::CareersClaireReply) -> CareersClaireReply {
    CareersClaireReply {
        kind: x.kind,
        thread_id: x.thread_id,
        reply: x.reply,
        others: x.others,
        suggests: x.suggests,
        sources: x.sources,
    }
}

/// One line of a turn for a device model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

#[cfg(feature = "careers")]
fn careers_line_out(x: dutiva_core::careers_claire::CareersChatLine) -> CareersChatLine {
    CareersChatLine {
        role: x.role,
        content: x.content,
    }
}

/// A turn built for a model on this device.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersClaireTurn {
    /// `turn` or `crisis`.
    pub kind: String,
    /// Someone else is in danger: 911 first.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// Claire's rules, then the conversation, then the words.
    pub lines: Vec<CareersChatLine>,
}

#[cfg(feature = "careers")]
fn careers_turn_out(x: dutiva_core::careers_claire::CareersClaireTurn) -> CareersClaireTurn {
    CareersClaireTurn {
        kind: x.kind,
        others: x.others,
        crisis_reply: x.crisis_reply,
        lines: x.lines.into_iter().map(careers_line_out).collect(),
    }
}

/// A résumé file's words, read into the profile's fields (PDF, Word or
/// plain text, on the device).
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn careers_read_resume(name: String, bytes: Vec<u8>) -> Result<CareersResumeFields, Failure> {
    #[cfg(feature = "careers")]
    {
        Ok(careers_resume_out(
            dutiva_core::careers_resume::read_resume(&name, &bytes)?,
        ))
    }
    #[cfg(not(feature = "careers"))]
    {
        let _ = (&bytes);
        unsupported_product()
    }
}

/// The profile with what a résumé says: its text replaces the résumé;
/// every other field fills only where the candidate left it empty.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn careers_prefill_profile(
    profile: CareersProfile,
    read: CareersResumeFields,
) -> CareersProfile {
    #[cfg(feature = "careers")]
    {
        careers_profile_out(dutiva_core::careers_resume::prefill_profile(
            careers_profile_in(profile),
            careers_resume_in(read),
        ))
    }
    #[cfg(not(feature = "careers"))]
    {
        let _ = (&read);
        profile
    }
}

/// One application to the organization's postings.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "hr")]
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
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn hr_application_status_choices(status: String) -> Vec<String> {
    #[cfg(feature = "hr")]
    {
        dutiva_core::hr_applications::application_status_choices(&status)
    }
    #[cfg(not(feature = "hr"))]
    {
        Vec::new()
    }
}

/// Everything assessed about one candidate.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "hr")]
fn hr_data_line_out(x: dutiva_core::hr_hiring::HrDataLine) -> HrDataLine {
    HrDataLine {
        key: x.key,
        value: x.value,
    }
}

#[cfg(feature = "hr")]
fn hr_claim_out(x: dutiva_core::hr_hiring::HrClaim) -> HrClaim {
    HrClaim {
        claim: x.claim,
        evidence: x.evidence,
        confidence: x.confidence,
        quality: x.quality,
        metrics: x.metrics,
        missing: x.missing,
    }
}

#[cfg(feature = "hr")]
fn hr_skill_out(x: dutiva_core::hr_hiring::HrSkill) -> HrSkill {
    HrSkill {
        skill: x.skill,
        demonstrated: x.demonstrated,
        evidence: x.evidence,
        proficiency: x.proficiency,
    }
}

#[cfg(feature = "hr")]
fn hr_screening_out(x: dutiva_core::hr_hiring::HrScreening) -> HrScreening {
    HrScreening {
        evidence_quality: x.evidence_quality,
        confidence: x.confidence,
        missing_info: x.missing_info,
        experience: x.experience.into_iter().map(hr_claim_out).collect(),
        outcomes: x.outcomes.into_iter().map(hr_claim_out).collect(),
        skills: x.skills.into_iter().map(hr_skill_out).collect(),
        team_size: x.team_size,
        scale: x.scale,
        complexity: x.complexity,
        scope_confidence: x.scope_confidence,
        progression: x.progression,
        trajectory_evidence: x.trajectory_evidence,
        learning: x.learning,
        trajectory_confidence: x.trajectory_confidence,
        domain: x.domain,
        domain_level: x.domain_level,
        domain_evidence: x.domain_evidence,
        domain_confidence: x.domain_confidence,
    }
}

#[cfg(feature = "hr")]
fn hr_work_sample_out(x: dutiva_core::hr_hiring::HrWorkSample) -> HrWorkSample {
    HrWorkSample {
        assessment_type: x.assessment_type,
        scenario: x.scenario,
        submission: x.submission,
        ai_allowed: x.ai_allowed,
        ai_detected: x.ai_detected,
        time_taken: x.time_taken,
        status: x.status,
        evaluator: x.evaluator,
        evaluation: x.evaluation.into_iter().map(hr_data_line_out).collect(),
        assigned: x.assigned,
        completed: x.completed,
    }
}

#[cfg(feature = "hr")]
fn hr_interview_out(x: dutiva_core::hr_hiring::HrInterview) -> HrInterview {
    HrInterview {
        format: x.format,
        scheduled: x.scheduled,
        interviewers: x.interviewers,
        status: x.status,
        conversation: x.conversation.into_iter().map(hr_data_line_out).collect(),
        assessment: x.assessment.into_iter().map(hr_data_line_out).collect(),
    }
}

#[cfg(feature = "hr")]
fn hr_authenticity_out(x: dutiva_core::hr_hiring::HrAuthenticity) -> HrAuthenticity {
    HrAuthenticity {
        qualification: x.qualification,
        evidence: x.evidence,
        capability: x.capability,
        reasoning: x.reasoning,
        motivation: x.motivation,
        overall: x.overall,
        explanations: x.explanations.into_iter().map(hr_data_line_out).collect(),
        updated: x.updated,
    }
}

#[cfg(feature = "hr")]
fn hr_assessment_out(x: dutiva_core::hr_hiring::HrAssessment) -> HrAssessment {
    HrAssessment {
        screening: x.screening.map(hr_screening_out),
        work_sample: x.work_sample.map(hr_work_sample_out),
        interview: x.interview.map(hr_interview_out),
        scores: x.scores.map(hr_authenticity_out),
    }
}

// ------------------------------------------------- HR document exports (ADR-0020)

/// A file an export made, ready to share.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrExportFile {
    /// Its file name.
    pub name: String,
    /// Its media type.
    pub mime: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
    /// The export's id.
    pub export_id: String,
}

/// A stored copy of an exported document.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "hr")]
fn hr_export_file_out(x: dutiva_core::hr_export::HrExportFile) -> HrExportFile {
    HrExportFile {
        name: x.name,
        mime: x.mime,
        bytes: x.bytes,
        export_id: x.export_id,
    }
}

#[cfg(feature = "hr")]
fn hr_stored_export_out(x: dutiva_core::hr_export::HrStoredExport) -> HrStoredExport {
    HrStoredExport {
        id: x.id,
        version: x.version,
        size_bytes: x.size_bytes.and_then(|v| u32::try_from(v).ok()),
        created_at: x.created_at,
    }
}

// ------------------------------------------------- HR public signing (ADR-0020)
/// What a signing link opens.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrSigningPackage {
    /// The document's reference.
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
    /// Whether they may sign now.
    pub can_sign: bool,
    /// The signer whose turn it is, when it is someone else's.
    pub waiting_name: Option<String>,
    /// Their email.
    pub waiting_email: Option<String>,
    /// Whether every signer has signed.
    pub document_signed: bool,
}

#[cfg(feature = "hr")]
fn hr_signing_package_out(x: dutiva_core::hr_sign::HrSigningPackage) -> HrSigningPackage {
    HrSigningPackage {
        reference: x.reference,
        title: x.title,
        language: x.language,
        blocks: x.blocks.into_iter().map(hr_doc_block_out).collect(),
        signer_name: x.signer_name,
        signer_email: x.signer_email,
        status: x.status,
        can_sign: x.can_sign,
        waiting_name: x.waiting_name,
        waiting_email: x.waiting_email,
        document_signed: x.document_signed,
    }
}

// ------------------------------------------------- HR Advisor's proposed actions (ADR-0020)

/// An action the Advisor proposes, for the member to confirm.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrProposedAction {
    /// The tool (`tasks.create`, `documents.approve`…).
    pub tool: String,
    /// What the card asks, in the member's language.
    pub summary: String,
    /// Its params as the server sent them (a JSON object).
    pub params: String,
    /// It changes the workspace (else it only reads).
    pub writes: bool,
    /// This member's role may run it.
    pub allowed: bool,
}

#[cfg(feature = "hr")]
fn hr_proposed_action_out(x: dutiva_core::hr_actions::HrProposedAction) -> HrProposedAction {
    HrProposedAction {
        tool: x.tool,
        summary: x.summary,
        params: x.params,
        writes: x.writes,
        allowed: x.allowed,
    }
}

/// One record an action touched or found.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrActionItem {
    /// Its name.
    pub title: String,
    /// More about it (a date, a status code, a category, who it waits on).
    pub detail: Option<String>,
}

#[cfg(feature = "hr")]
fn hr_action_item_out(x: dutiva_core::hr_actions::HrActionItem) -> HrActionItem {
    HrActionItem {
        title: x.title,
        detail: x.detail,
    }
}

/// What running an action did.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrActionOutcome {
    /// `done`, `already` (nothing changed) or `none` (a read found nothing).
    pub status: String,
    /// The record it changed, if one.
    pub entity_id: Option<String>,
    /// How many records a read found.
    pub count: u32,
    /// What it touched, or the first records a read found.
    pub items: Vec<HrActionItem>,
}

#[cfg(feature = "hr")]
fn hr_action_outcome_out(x: dutiva_core::hr_actions::HrActionOutcome) -> HrActionOutcome {
    HrActionOutcome {
        status: x.status,
        entity_id: x.entity_id,
        count: x.count,
        items: x.items.into_iter().map(hr_action_item_out).collect(),
    }
}

// ------------------------------------------------- HR Advisor's attachments (ADR-0020)
/// A file attached to the next Advisor message.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "hr")]
fn hr_attachment_out(x: dutiva_core::hr_attach::HrAttachment) -> HrAttachment {
    HrAttachment {
        id: x.id,
        kind: x.kind,
        name: x.name,
        size: x.size,
        truncated: x.truncated,
    }
}

// ------------------------------------------------- HR: where Dutiva's Advisor runs (staff, ADR-0020)

/// A model provider the Advisor's routes may use.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrModelProvider {
    /// Its id.
    pub id: String,
    /// Its name as shown.
    pub name: String,
    /// `local`, `openai`… as the server records it.
    pub kind: String,
    /// Its OpenAI-compatible address, if any.
    pub base_url: Option<String>,
    /// The secret holding its key (its name; never the key).
    pub secret_name: Option<String>,
    /// In use.
    pub active: bool,
    /// What it accepts: `text`, `image`, `document`.
    pub modalities: Vec<String>,
}

#[cfg(feature = "hr")]
fn hr_model_provider_out(x: dutiva_core::hr_models::HrModelProvider) -> HrModelProvider {
    HrModelProvider {
        id: x.id,
        name: x.name,
        kind: x.kind,
        base_url: x.base_url,
        secret_name: x.secret_name,
        active: x.active,
        modalities: x.modalities,
    }
}

/// One of the server's model routes (`advisor_chat`…).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrModelRoute {
    /// Its id.
    pub id: String,
    /// Which call resolves it.
    pub route_key: String,
    /// What it does.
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

#[cfg(feature = "hr")]
fn hr_model_route_out(x: dutiva_core::hr_models::HrModelRoute) -> HrModelRoute {
    HrModelRoute {
        id: x.id,
        route_key: x.route_key,
        operation: x.operation,
        provider_id: x.provider_id,
        model_name: x.model_name,
        active: x.active,
        modalities: x.modalities,
    }
}

// ------------------------------------------------- HR: an organization's own deletion (ADR-0020)

/// An organization its owner asked to delete, still theirs to keep.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrClosingOrganization {
    /// The organization's id.
    pub organization_id: String,
    /// Its name.
    pub name: String,
    /// When deletion was asked (RFC 3339).
    pub requested_at: String,
    /// When it is purged (RFC 3339); it may be kept until then.
    pub purge_after: String,
}

#[cfg(feature = "hr")]
fn hr_closing_organization_out(
    x: dutiva_core::hr_close::HrClosingOrganization,
) -> HrClosingOrganization {
    HrClosingOrganization {
        organization_id: x.organization_id,
        name: x.name,
        requested_at: x.requested_at,
        purge_after: x.purge_after,
    }
}

// ------------------------------------------------- HR: the calendar (ADR-0020)

/// One dated item on the calendar.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "hr")]
fn hr_deadline_out(x: dutiva_core::hr_calendar::HrDeadline) -> HrDeadline {
    HrDeadline {
        kind: x.kind,
        id: x.id,
        title: x.title,
        date: x.date,
    }
}

// ------------------------------------------------- Press (ADR-0022)

/// One of the member's organizations.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressDoor {
    /// Signed in, in no organization yet.
    pub needs_organization: bool,
    /// The organizations they belong to.
    pub memberships: Vec<PressMembership>,
}

/// One dated item on the editorial calendar.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressCalendarItem {
    /// `campaign`, `content`, `release`, `pitch`.
    pub kind: String,
    /// The record's id.
    pub id: String,
    /// What it says.
    pub title: String,
    /// Its first day.
    pub start: String,
    /// A campaign's last day.
    pub end: Option<String>,
}

/// The Desk's counts.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressDeskCounts {
    /// Campaigns now active.
    pub active_campaigns: u32,
    /// Content and releases scheduled in the next seven days.
    pub scheduled_this_week: u32,
    /// Mentions in the last 30 days.
    pub coverage_last_30_days: u32,
    /// Pitches sent and waiting on an outcome.
    pub pitches_waiting: u32,
    /// AI-answer prompts whose last check found the organization cited.
    pub prompts_cited: u32,
}

/// A campaign.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
fn press_membership_out(m: dutiva_core::press::PressMembership) -> PressMembership {
    PressMembership {
        manages: m.manages(),
        organization_id: m.organization_id,
        name: m.name,
        slug: m.slug,
        role: m.role,
    }
}

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
fn press_calendar_item_out(x: dutiva_core::press::PressCalendarItem) -> PressCalendarItem {
    PressCalendarItem {
        kind: x.kind,
        id: x.id,
        title: x.title,
        start: x.start,
        end: x.end,
    }
}

#[cfg(feature = "press")]
fn press_desk_counts_out(x: dutiva_core::press::PressDeskCounts) -> PressDeskCounts {
    PressDeskCounts {
        active_campaigns: x.active_campaigns,
        scheduled_this_week: x.scheduled_this_week,
        coverage_last_30_days: x.coverage_last_30_days,
        pitches_waiting: x.pitches_waiting,
        prompts_cited: x.prompts_cited,
    }
}

// ----------------------------------- the rest of the desk (press_desk.rs)

/// A proposal waiting in the review queue.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressSuggestion {
    /// Its id.
    pub id: String,
    /// What it would make.
    pub kind: String,
    /// What it says, in English.
    pub title_en: String,
    /// What it says, in French.
    pub title_fr: String,
    /// What accepting it would write, as JSON text.
    pub payload: String,
    /// `model`, `cron` or `rule`.
    pub source: String,
    /// When.
    pub created_at: Option<String>,
}

#[cfg(feature = "press")]
fn press_suggestion_out(x: dutiva_core::press_desk::PressSuggestion) -> PressSuggestion {
    PressSuggestion {
        id: x.id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        payload: x.payload,
        source: x.source,
        created_at: x.created_at,
    }
}

/// One run of the sweep.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "press")]
fn press_desk_run_out(x: dutiva_core::press_desk::PressDeskRun) -> PressDeskRun {
    PressDeskRun {
        kind: x.kind,
        status: x.status,
        feeds_polled: x.feeds_polled,
        items_added: x.items_added,
        prompts_checked: x.prompts_checked,
        created_at: x.created_at,
    }
}

/// One outlet's share of a month's coverage.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressReportOutlet {
    /// As shown.
    pub name: String,
    /// Items.
    pub count: u32,
}

#[cfg(feature = "press")]
fn press_report_outlet_out(x: dutiva_core::press_desk::PressReportOutlet) -> PressReportOutlet {
    PressReportOutlet {
        name: x.name,
        count: x.count,
    }
}

/// A month's report, from stored rows only.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressReport {
    /// The month, `YYYY-MM`.
    pub month: String,
    /// Months with any desk data, and the current one, newest first.
    pub months: Vec<String>,
    /// Coverage in the month.
    pub coverage: u32,
    /// Positive.
    pub positive: u32,
    /// Neutral.
    pub neutral: u32,
    /// Negative.
    pub negative: u32,
    /// Up to three outlets with the most coverage.
    pub top_outlets: Vec<PressReportOutlet>,
    /// Content marked published in the month.
    pub content_published: u32,
    /// Campaigns now draft.
    pub campaigns_draft: u32,
    /// Active.
    pub campaigns_active: u32,
    /// Paused.
    pub campaigns_paused: u32,
    /// Done.
    pub campaigns_done: u32,
    /// Keywords checked in the month.
    pub keywords_checked: u32,
    /// Ranking better.
    pub keywords_up: u32,
    /// Worse.
    pub keywords_down: u32,
    /// The same, or first checked.
    pub keywords_flat: u32,
    /// AI-answer prompts checked in the month.
    pub prompts_checked: u32,
    /// Cited.
    pub prompts_cited: u32,
    /// Mentioned.
    pub prompts_mentioned: u32,
    /// Absent.
    pub prompts_absent: u32,
    /// Checked by the sweep.
    pub prompts_auto: u32,
    /// Checked by a person.
    pub prompts_manual: u32,
}

#[cfg(feature = "press")]
fn press_report_out(x: dutiva_core::press_desk::PressReport) -> PressReport {
    PressReport {
        month: x.month,
        months: x.months,
        coverage: x.coverage,
        positive: x.positive,
        neutral: x.neutral,
        negative: x.negative,
        top_outlets: x
            .top_outlets
            .into_iter()
            .map(press_report_outlet_out)
            .collect(),
        content_published: x.content_published,
        campaigns_draft: x.campaigns_draft,
        campaigns_active: x.campaigns_active,
        campaigns_paused: x.campaigns_paused,
        campaigns_done: x.campaigns_done,
        keywords_checked: x.keywords_checked,
        keywords_up: x.keywords_up,
        keywords_down: x.keywords_down,
        keywords_flat: x.keywords_flat,
        prompts_checked: x.prompts_checked,
        prompts_cited: x.prompts_cited,
        prompts_mentioned: x.prompts_mentioned,
        prompts_absent: x.prompts_absent,
        prompts_auto: x.prompts_auto,
        prompts_manual: x.prompts_manual,
    }
}

/// A media list: a named segment of contacts.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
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

#[cfg(feature = "press")]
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

/// The member's own model for Paige, as kept (never its key).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it.
    pub cloud: bool,
}

#[cfg(feature = "press")]
fn press_own_model_out(x: dutiva_core::press_paige::PressOwnModel) -> PressOwnModel {
    PressOwnModel {
        url: x.url,
        model: x.model,
        has_key: x.has_key,
        cloud: x.cloud,
    }
}

/// One conversation with Paige.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressPaigeThread {
    /// Its id (`local-…` for one kept on this device only).
    pub id: String,
    /// Its first words.
    pub title: String,
    /// When it last changed.
    pub updated_at: Option<String>,
    /// Kept on this device only.
    pub local: bool,
}

#[cfg(feature = "press")]
fn press_paige_thread_out(x: dutiva_core::press_paige::PressPaigeThread) -> PressPaigeThread {
    PressPaigeThread {
        id: x.id,
        title: x.title,
        updated_at: x.updated_at,
        local: x.local,
    }
}

/// What Paige did on the desk in a turn.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressPaigeAction {
    /// What she did.
    pub kind: String,
    /// What it says.
    pub detail: String,
    /// It went through.
    pub ok: bool,
    /// The record she made.
    pub ref_id: Option<String>,
    /// Undone since.
    pub undone: bool,
}

#[cfg(feature = "press")]
fn press_paige_action_out(x: dutiva_core::press_paige::PressPaigeAction) -> PressPaigeAction {
    PressPaigeAction {
        kind: x.kind,
        detail: x.detail,
        ok: x.ok,
        ref_id: x.ref_id,
        undone: x.undone,
    }
}

/// One message in a conversation with Paige.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressPaigeMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When.
    pub at: Option<String>,
    /// The server's id for an assistant turn.
    pub message_id: Option<String>,
    /// What she did on the desk in this turn.
    pub action: Option<PressPaigeAction>,
}

#[cfg(feature = "press")]
fn press_paige_message_out(x: dutiva_core::press_paige::PressPaigeMessage) -> PressPaigeMessage {
    PressPaigeMessage {
        role: x.role,
        content: x.content,
        at: x.at,
        message_id: x.message_id,
        action: x.action.map(press_paige_action_out),
    }
}

/// What a message to Paige gave back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressPaigeReply {
    /// `reply`, or `crisis` (the fixed reply and the 988 card; nothing sent).
    pub kind: String,
    /// The conversation it went into.
    pub thread_id: Option<String>,
    /// Paige's words.
    pub reply: String,
    /// The crisis is about someone else (911 first).
    pub others: bool,
    /// What she did on the desk.
    pub action: Option<PressPaigeAction>,
    /// The desk records her answer stood on.
    pub sources: Vec<String>,
    /// Next things to ask.
    pub suggests: Vec<String>,
}

#[cfg(feature = "press")]
fn press_paige_reply_out(x: dutiva_core::press_paige::PressPaigeReply) -> PressPaigeReply {
    PressPaigeReply {
        kind: x.kind,
        thread_id: x.thread_id,
        reply: x.reply,
        others: x.others,
        action: x.action.map(press_paige_action_out),
        sources: x.sources,
        suggests: x.suggests,
    }
}

/// One line of a turn for a model on this device.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

#[cfg(feature = "press")]
fn press_chat_line_out(x: dutiva_core::press_paige::PressChatLine) -> PressChatLine {
    PressChatLine {
        role: x.role,
        content: x.content,
    }
}

/// A turn to run on this device's model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressPaigeTurn {
    /// `turn` or `crisis` (run nothing).
    pub kind: String,
    /// The crisis is about someone else.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// What the model reads.
    pub lines: Vec<PressChatLine>,
}

#[cfg(feature = "press")]
fn press_paige_turn_out(x: dutiva_core::press_paige::PressPaigeTurn) -> PressPaigeTurn {
    PressPaigeTurn {
        kind: x.kind,
        others: x.others,
        crisis_reply: x.crisis_reply,
        lines: x.lines.into_iter().map(press_chat_line_out).collect(),
    }
}

// ------------------------------------------------ Paige's ops (press_ops.rs)

/// A draft for a form, in both languages; written nowhere.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "press")]
fn press_draft_out(x: dutiva_core::press_ops::PressDraft) -> PressDraft {
    PressDraft {
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
    }
}

/// What a pasted link says about itself.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

/// A file attached to a message for Paige.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}

#[cfg(feature = "press")]
fn attachments_in(files: Vec<PressAttachment>) -> Vec<dutiva_core::press_ops::PressAttachment> {
    files
        .into_iter()
        .map(|f| dutiva_core::press_ops::PressAttachment {
            name: f.name,
            bytes: f.bytes,
        })
        .collect()
}

// ------------------------------------------------- Sentinel (ADR-0024)

/// Where the door leaves the member.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelDoor {
    /// Signed in, in no organization yet.
    pub needs_organization: bool,
    /// The organizations they belong to.
    pub memberships: Vec<SentinelMembership>,
}

#[cfg(feature = "sentinel")]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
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

/// One item of an asset's declared stack, for vulnerability matching.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SentinelStackItem {
    /// `npm`, `pypi`, `maven`, `nuget`, `go`, `crates`, `rubygems`, `packagist`, `deb`, `rpm` or `product`.
    pub ecosystem: String,
    /// The package or product name.
    pub name: String,
    /// Its version, if declared.
    pub version: Option<String>,
}

#[cfg(feature = "sentinel")]
fn sentinel_stack_item_out(x: dutiva_core::sentinel::SentinelStackItem) -> SentinelStackItem {
    SentinelStackItem {
        ecosystem: x.ecosystem,
        name: x.name,
        version: x.version,
    }
}

#[cfg(feature = "sentinel")]
fn sentinel_stack_item_in(x: SentinelStackItem) -> dutiva_core::sentinel::SentinelStackItem {
    dutiva_core::sentinel::SentinelStackItem {
        ecosystem: x.ecosystem,
        name: x.name,
        version: x.version,
    }
}

/// An asset in the register (`sentinel_assets`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "sentinel")]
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
        stack: x.stack.into_iter().map(sentinel_stack_item_out).collect(),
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

#[cfg(feature = "sentinel")]
fn sentinel_asset_in(x: SentinelAsset) -> dutiva_core::sentinel::SentinelAsset {
    dutiva_core::sentinel::SentinelAsset {
        id: x.id,
        kind: x.kind,
        identifier: x.identifier,
        verification: x.verification,
        verification_method: x.verification_method,
        verified_at: x.verified_at,
        criticality: x.criticality,
        stack: x.stack.into_iter().map(sentinel_stack_item_in).collect(),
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

/// A verification challenge (`sentinel_verifications`), read only.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_verification_out(
    x: dutiva_core::sentinel::SentinelVerification,
) -> SentinelVerification {
    SentinelVerification {
        id: x.id,
        asset_id: x.asset_id,
        method: x.method,
        token: x.token,
        issued_at: x.issued_at,
        expires_at: x.expires_at,
        verified_at: x.verified_at,
        last_result: x.last_result,
    }
}

/// An address proof (`sentinel_address_proofs`), read only.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_address_proof_out(
    x: dutiva_core::sentinel::SentinelAddressProof,
) -> SentinelAddressProof {
    SentinelAddressProof {
        id: x.id,
        asset_id: x.asset_id,
        address: x.address,
        proven_at: x.proven_at,
        expires_at: x.expires_at,
    }
}

/// What a check looks at: assets by id, by kind or by tag. Empty: idle.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SentinelScope {
    /// These assets.
    pub asset_ids: Vec<String>,
    /// Every asset of these kinds.
    pub kinds: Vec<String>,
    /// Every asset with one of these tags.
    pub tags: Vec<String>,
}

#[cfg(feature = "sentinel")]
fn sentinel_scope_out(x: dutiva_core::sentinel::SentinelScope) -> SentinelScope {
    SentinelScope {
        asset_ids: x.asset_ids,
        kinds: x.kinds,
        tags: x.tags,
    }
}

#[cfg(feature = "sentinel")]
fn sentinel_scope_in(x: SentinelScope) -> dutiva_core::sentinel::SentinelScope {
    dutiva_core::sentinel::SentinelScope {
        asset_ids: x.asset_ids,
        kinds: x.kinds,
        tags: x.tags,
    }
}

/// A check's thresholds; each kind reads its own (`ENGINE.md`, the check model). Stored camelCase.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SentinelCheckParams {
    /// `dns_record`: `spf_present`, `dmarc_present`, `dkim_present`, `dnssec`, `expected_mx`, `expected_ns`, `no_dangling_cname`. `hygiene`: `mfa`, `patch_window`, `disk_encrypted`, `screen_lock`, `firewall`.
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

#[cfg(feature = "sentinel")]
fn sentinel_check_params_out(x: dutiva_core::sentinel::SentinelCheckParams) -> SentinelCheckParams {
    SentinelCheckParams {
        assert: x.assert,
        expected: x.expected,
        days_to_expiry: x.days_to_expiry,
        issuer_changed: x.issuer_changed,
        require_headers: x.require_headers,
        https_redirect: x.https_redirect,
        no_server_leak: x.no_server_leak,
        forbidden_paths: x.forbidden_paths,
        allowed_ports: x.allowed_ports,
        min_severity: x.min_severity,
        kev_only: x.kev_only,
        ecosystems: x.ecosystems,
        max_patch_age_days: x.max_patch_age_days,
        claims: x.claims,
        warn_days: x.warn_days,
    }
}

#[cfg(feature = "sentinel")]
fn sentinel_check_params_in(x: SentinelCheckParams) -> dutiva_core::sentinel::SentinelCheckParams {
    dutiva_core::sentinel::SentinelCheckParams {
        assert: x.assert,
        expected: x.expected,
        days_to_expiry: x.days_to_expiry,
        issuer_changed: x.issuer_changed,
        require_headers: x.require_headers,
        https_redirect: x.https_redirect,
        no_server_leak: x.no_server_leak,
        forbidden_paths: x.forbidden_paths,
        allowed_ports: x.allowed_ports,
        min_severity: x.min_severity,
        kev_only: x.kev_only,
        ecosystems: x.ecosystems,
        max_patch_age_days: x.max_patch_age_days,
        claims: x.claims,
        warn_days: x.warn_days,
    }
}

/// A scheduled check (`sentinel_checks`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "sentinel")]
fn sentinel_check_out(x: dutiva_core::sentinel::SentinelCheck) -> SentinelCheck {
    SentinelCheck {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        title: x.title,
        scope: sentinel_scope_out(x.scope),
        params: sentinel_check_params_out(x.params),
        severity: x.severity,
        enabled: x.enabled,
        cadence: x.cadence,
        template: x.template,
        last_evaluated_at: x.last_evaluated_at,
        created_at: x.created_at,
    }
}

#[cfg(feature = "sentinel")]
fn sentinel_check_in(x: SentinelCheck) -> dutiva_core::sentinel::SentinelCheck {
    dutiva_core::sentinel::SentinelCheck {
        id: x.id,
        kind: x.kind,
        title: x.title,
        scope: sentinel_scope_in(x.scope),
        params: sentinel_check_params_in(x.params),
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
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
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

/// A line of a finding's history (`sentinel_finding_events`).
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_finding_event_out(
    x: dutiva_core::sentinel::SentinelFindingEvent,
) -> SentinelFindingEvent {
    SentinelFindingEvent {
        id: x.id,
        finding_id: x.finding_id,
        at: x.at,
        from_status: x.from_status,
        to_status: x.to_status,
        actor: x.actor,
        note: x.note,
    }
}

/// A risk-accept (`sentinel_risk_accepts`).
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "sentinel")]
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

#[cfg(feature = "sentinel")]
fn sentinel_watch_item_in(x: SentinelWatchItem) -> dutiva_core::sentinel::SentinelWatchItem {
    dutiva_core::sentinel::SentinelWatchItem {
        id: x.id,
        kind: x.kind,
        value: x.value,
        min_severity: x.min_severity,
        sync: dutiva_core::sentinel::SentinelSyncState::default(),
    }
}

/// An item of the shared intel feed (`sentinel_intel`).
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_intel_item_out(x: dutiva_core::sentinel::SentinelIntelItem) -> SentinelIntelItem {
    SentinelIntelItem {
        id: x.id,
        source: x.source,
        external_id: x.external_id,
        kind: x.kind,
        severity: x.severity,
        cvss: x.cvss,
        exploited: x.exploited,
        published_at: x.published_at,
        url: x.url,
        title_en: x.title_en,
        title_fr: x.title_fr,
        summary: x.summary,
        matched_asset_ids: x.matched_asset_ids,
    }
}

/// A control of the shared catalogue, with the organization's state.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "sentinel")]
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

#[cfg(feature = "sentinel")]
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

/// A day's posture mark (`sentinel_posture_marks`), the server's.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_posture_mark_out(x: dutiva_core::sentinel::SentinelPostureMark) -> SentinelPostureMark {
    SentinelPostureMark {
        mark_date: x.mark_date,
        score: x.score,
        band: x.band,
        exposure: x.exposure,
        vulnerabilities: x.vulnerabilities,
        hygiene: x.hygiene,
        compliance: x.compliance,
        critical: x.critical,
        high: x.high,
        medium: x.medium,
        low: x.low,
        info: x.info,
    }
}

/// A sweep run (`sentinel_sweep_runs`), the server's.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_sweep_run_out(x: dutiva_core::sentinel::SentinelSweepRun) -> SentinelSweepRun {
    SentinelSweepRun {
        id: x.id,
        trigger: x.trigger,
        started_at: x.started_at,
        checks_evaluated: x.checks_evaluated,
        findings_new: x.findings_new,
        findings_resolved: x.findings_resolved,
        warnings: x.warnings,
        duration_ms: x.duration_ms,
        status: x.status,
    }
}

/// A line of the probe log (`sentinel_probe_runs`), the server's.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_probe_run_out(x: dutiva_core::sentinel::SentinelProbeRun) -> SentinelProbeRun {
    SentinelProbeRun {
        id: x.id,
        check_id: x.check_id,
        asset_id: x.asset_id,
        tier: x.tier,
        target: x.target,
        addresses: x.addresses,
        ports: x.ports,
        actor: x.actor,
        status: x.status,
        reason: x.reason,
        ran_at: x.ran_at,
        duration_ms: x.duration_ms,
    }
}

/// An imported scan report (`sentinel_imports`), the server's.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_import_out(x: dutiva_core::sentinel::SentinelImport) -> SentinelImport {
    SentinelImport {
        id: x.id,
        format: x.format,
        file_name: x.file_name,
        status: x.status,
        hosts: x.hosts,
        ports: x.ports,
        findings: x.findings,
        errors: x.errors,
        created_at: x.created_at,
    }
}

/// An item of the review queue (`sentinel_suggestions`).
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "sentinel")]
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

#[cfg(feature = "sentinel")]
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

/// The probe gate's answer for one check on one asset.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelGate {
    /// Whether the probe may run.
    pub allowed: bool,
    /// The tier the check needs.
    pub tier: u32,
    /// The tier the asset and the organization allow.
    pub allowed_tier: u32,
    /// Why not: `internal`, `not_verified`, `over_policy`, `no_ports`, `no_proof`.
    pub reason: Option<String>,
}

#[cfg(feature = "sentinel")]
fn sentinel_gate_out(x: dutiva_core::sentinel::SentinelGate) -> SentinelGate {
    SentinelGate {
        allowed: x.allowed,
        tier: x.tier,
        allowed_tier: x.allowed_tier,
        reason: x.reason,
    }
}

/// A challenge to publish, as `sentinel_start_verification` minted it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelChallenge {
    /// The challenge's id.
    pub verification_id: String,
    /// The token.
    pub token: String,
    /// For `dns_txt`: the TXT record's name (`_sentinel-verify.maple.ca`).
    pub record_name: Option<String>,
    /// For `dns_txt`: its value (`sentinel-verification=<token>`).
    pub record_value: Option<String>,
    /// For `file_challenge`: where to serve the token (`/.well-known/sentinel-verify.txt`).
    pub file_path: Option<String>,
    /// When it lapses (48 hours on).
    pub expires_at: Option<String>,
}

#[cfg(feature = "sentinel")]
fn sentinel_challenge_out(x: dutiva_core::sentinel_book::SentinelChallenge) -> SentinelChallenge {
    SentinelChallenge {
        verification_id: x.verification_id,
        token: x.token,
        record_name: x.record_name,
        record_value: x.record_value,
        file_path: x.file_path,
        expires_at: x.expires_at,
    }
}

/// What a verification check found.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelVerifyOutcome {
    /// Whether the asset is now verified.
    pub verified: bool,
    /// Otherwise why: `not_found`, `mismatch`, `unreachable`, `expired`.
    pub result: Option<String>,
    /// The addresses proven by a file challenge.
    pub proven_addresses: Vec<String>,
}

#[cfg(feature = "sentinel")]
fn sentinel_verify_outcome_out(
    x: dutiva_core::sentinel_book::SentinelVerifyOutcome,
) -> SentinelVerifyOutcome {
    SentinelVerifyOutcome {
        verified: x.verified,
        result: x.result,
        proven_addresses: x.proven_addresses,
    }
}

/// A member of the organization's team.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_team_member_out(
    x: dutiva_core::sentinel_book::SentinelTeamMember,
) -> SentinelTeamMember {
    SentinelTeamMember {
        user_id: x.user_id,
        email: x.email,
        role: x.role,
        joined_at: x.joined_at,
    }
}

/// An invitation waiting to be claimed.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_invite_out(x: dutiva_core::sentinel_book::SentinelInvite) -> SentinelInvite {
    SentinelInvite {
        id: x.id,
        email: x.email,
        role: x.role,
        expires_at: x.expires_at,
    }
}

/// What Watch shows, from the stored rows only.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_watch_summary_out(
    x: dutiva_core::sentinel_book::SentinelWatchSummary,
) -> SentinelWatchSummary {
    SentinelWatchSummary {
        mark: x.mark.map(sentinel_posture_mark_out),
        previous_score: x.previous_score,
        open_by_severity: x.open_by_severity,
        new_today: x.new_today,
        reopened: x.reopened,
        resolved_today: x.resolved_today,
        attestations_expiring: x.attestations_expiring,
        risk_accepts_expiring: x.risk_accepts_expiring,
        pending_suggestions: x.pending_suggestions,
        unverified_assets: x.unverified_assets,
        last_run_at: x.last_run_at,
        heartbeat_late: x.heartbeat_late,
    }
}

/// A file the member attaches to a message for Vigil.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SentinelAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}

#[cfg(feature = "sentinel")]
fn sentinel_attachment_in(
    x: SentinelAttachment,
) -> dutiva_core::sentinel_vigil::SentinelAttachment {
    dutiva_core::sentinel_vigil::SentinelAttachment {
        name: x.name,
        bytes: x.bytes,
    }
}

/// The member's own model, as kept (the key never leaves the vault through this view).
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_own_model_out(x: dutiva_core::sentinel_vigil::SentinelOwnModel) -> SentinelOwnModel {
    SentinelOwnModel {
        url: x.url,
        model: x.model,
        has_key: x.has_key,
        cloud: x.cloud,
    }
}

/// One conversation with Vigil.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_vigil_thread_out(
    x: dutiva_core::sentinel_vigil::SentinelVigilThread,
) -> SentinelVigilThread {
    SentinelVigilThread {
        id: x.id,
        title: x.title,
        updated_at: x.updated_at,
        local: x.local,
    }
}

/// One message in a conversation.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "sentinel")]
fn sentinel_vigil_message_out(
    x: dutiva_core::sentinel_vigil::SentinelVigilMessage,
) -> SentinelVigilMessage {
    SentinelVigilMessage {
        role: x.role,
        content: x.content,
        at: x.at,
        suggestion_id: x.suggestion_id,
    }
}

/// What a send gave back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelVigilReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card; nothing was sent or kept).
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

#[cfg(feature = "sentinel")]
fn sentinel_vigil_reply_out(
    x: dutiva_core::sentinel_vigil::SentinelVigilReply,
) -> SentinelVigilReply {
    SentinelVigilReply {
        kind: x.kind,
        thread_id: x.thread_id,
        reply: x.reply,
        others: x.others,
        suggestion_id: x.suggestion_id,
        sources: x.sources,
    }
}

/// One line of a turn for a model on this device or the member's own.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

#[cfg(feature = "sentinel")]
fn sentinel_chat_line_out(x: dutiva_core::sentinel_vigil::SentinelChatLine) -> SentinelChatLine {
    SentinelChatLine {
        role: x.role,
        content: x.content,
    }
}

/// A turn to run on this device's model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelVigilTurn {
    /// `turn` (run `lines` on the device's model) or `crisis` (show the fixed reply; run nothing).
    pub kind: String,
    /// The crisis is about someone else.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// What the model reads.
    pub lines: Vec<SentinelChatLine>,
}

#[cfg(feature = "sentinel")]
fn sentinel_vigil_turn_out(x: dutiva_core::sentinel_vigil::SentinelVigilTurn) -> SentinelVigilTurn {
    SentinelVigilTurn {
        kind: x.kind,
        others: x.others,
        crisis_reply: x.crisis_reply,
        lines: x.lines.into_iter().map(sentinel_chat_line_out).collect(),
    }
}

/// An asset's identifier in the canonical form the server keeps (ADR-0024).
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn sentinel_canonical_identifier(kind: String, input: String) -> Result<String, Failure> {
    #[cfg(feature = "sentinel")]
    {
        Ok(dutiva_core::sentinel::sentinel_canonical_identifier(
            &kind, &input,
        )?)
    }
    #[cfg(not(feature = "sentinel"))]
    {
        let _ = (&input);
        unsupported_product()
    }
}

/// The band a posture score falls in: `strong`, `guarded`, `exposed`, `critical`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn sentinel_posture_band(score: u32) -> String {
    #[cfg(feature = "sentinel")]
    {
        dutiva_core::sentinel::sentinel_posture_band(score).to_owned()
    }
    #[cfg(not(feature = "sentinel"))]
    {
        String::new()
    }
}

/// A check kind's probe tier: 0 passive, 1 fetch, 2 connect-scan.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn sentinel_check_tier(kind: String) -> u32 {
    #[cfg(feature = "sentinel")]
    {
        dutiva_core::sentinel::sentinel_check_tier(&kind)
    }
    #[cfg(not(feature = "sentinel"))]
    {
        0
    }
}

/// Whether a person may move a finding from `from` to `to`.
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn sentinel_triage_allowed(from: String, to: String) -> bool {
    #[cfg(feature = "sentinel")]
    {
        dutiva_core::sentinel::sentinel_triage_allowed(&from, &to)
    }
    #[cfg(not(feature = "sentinel"))]
    {
        let _ = (&to);
        false
    }
}

/// Whether a probe may contact this address (public unicast only).
#[frb(sync)]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn sentinel_address_public(address: String) -> bool {
    #[cfg(feature = "sentinel")]
    {
        dutiva_core::sentinel::sentinel_address_public(&address)
    }
    #[cfg(not(feature = "sentinel"))]
    {
        false
    }
}

// ------------------------------------------------- Dutiva Ops (ADR-0023)

/// Where Ops's door leaves the member.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsDoor {
    /// Signed in, in no organization yet: they create one.
    pub needs_organization: bool,
    /// The organizations they belong to (an expired one flagged).
    pub memberships: Vec<OpsMembership>,
}

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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

/// An account's balance: the exact sum of its recorded movements.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsAccountBalance {
    /// The account.
    pub account_id: String,
    /// The sum, exact decimal text (`1234.50`, `-0.30`).
    pub balance: String,
    /// Its currency (ISO 4217).
    pub currency: String,
}

#[cfg(feature = "ops")]
fn ops_account_balance_out(x: dutiva_core::ops_finance::OpsAccountBalance) -> OpsAccountBalance {
    OpsAccountBalance {
        account_id: x.account_id,
        balance: x.balance,
        currency: x.currency,
    }
}

/// An activity (`crm_activities`): what happened, logged.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "ops")]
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

/// One entry of the organization's audit trail (owners and admins).
#[derive(Debug, Clone, PartialEq, Eq)]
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
    /// What changed, as the server's JSON (`{"changed": [...]}` and a lifecycle column's from and to).
    pub detail: String,
    /// When.
    pub created_at: Option<String>,
}

#[cfg(feature = "ops")]
fn ops_audit_event_out(x: dutiva_core::ops::OpsAuditEvent) -> OpsAuditEvent {
    OpsAuditEvent {
        id: x.id,
        actor_user_id: x.actor_user_id,
        action: x.action,
        entity_type: x.entity_type,
        entity_id: x.entity_id,
        detail: x.detail,
        created_at: x.created_at,
    }
}

/// A capital call (`finance_capital_calls`), in its commitment's currency.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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

/// A file an export made, ready to share.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsExportFile {
    /// Its name (`crm_companies.csv`).
    pub name: String,
    /// Its media type (`text/csv`).
    pub mime: String,
    /// Its text.
    pub text: String,
}

#[cfg(feature = "ops")]
fn ops_export_file_out(x: dutiva_core::ops::OpsExportFile) -> OpsExportFile {
    OpsExportFile {
        name: x.name,
        mime: x.mime,
        text: x.text,
    }
}

/// A filing (`gov_filings`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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

/// A proposal Helm filed (synced read only; settled through Helm).
#[derive(Debug, Clone, PartialEq, Eq)]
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
    /// A failed proposal's code.
    pub error: Option<String>,
    /// Whether this member may confirm it.
    pub may_confirm: bool,
    /// Whether this member may dismiss it.
    pub may_dismiss: bool,
}

#[cfg(feature = "ops")]
fn ops_helm_proposal_out(x: dutiva_core::ops::OpsHelmProposal) -> OpsHelmProposal {
    OpsHelmProposal {
        decided_at: x.decided_at,
        error: x.error,
        may_confirm: x.may_confirm,
        may_dismiss: x.may_dismiss,
        id: x.id,
        member_id: x.member_id,
        tool_id: x.tool_id,
        summary_en: x.summary_en,
        summary_fr: x.summary_fr,
        status: x.status,
        origin: x.origin,
        created_at: x.created_at,
    }
}

/// A holding (`finance_holdings`): what an entity holds; its position's amounts are exact decimals.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "ops")]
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
        recent_records: x
            .recent_records
            .into_iter()
            .map(ops_recent_item_out)
            .collect(),
        upcoming_filings: x.upcoming_filings.into_iter().map(ops_filing_out).collect(),
        unread_notifications: x.unread_notifications,
    }
}

/// An invitation to the active organization, waiting to be claimed.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "ops")]
fn ops_invitation_out(x: dutiva_core::ops::OpsInvitation) -> OpsInvitation {
    OpsInvitation {
        id: x.id,
        email: x.email,
        role: x.role,
        granted_modules: x.granted_modules,
        access_expires_at: x.access_expires_at,
        expires_at: x.expires_at,
        created_at: x.created_at,
    }
}

/// A knowledge entry (`knowledge_entries`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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

/// One recently changed record, for Home.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "ops")]
fn ops_recent_item_out(x: dutiva_core::ops::OpsRecentItem) -> OpsRecentItem {
    OpsRecentItem {
        kind: x.kind,
        id: x.id,
        title: x.title,
        at: x.at,
    }
}

/// A kind of record, as the server names its table: what the app asks the core instead of keeping its own list.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsRecordKind {
    /// The core's code (`company`, `filing`): what a delete names.
    pub kind: String,
    /// The server's table (`crm_companies`): what a link or an approval names.
    pub table: String,
    /// The modules that reach it (an entity and a party: finance or governance).
    pub modules: Vec<String>,
    /// Whether a document may be linked to it (`document_links`).
    pub linkable: bool,
    /// Whether an approval may be asked of it (`approvals`).
    pub approvable: bool,
    /// What this member may do with it: `read`, `write` (add and edit), `delete`; empty out of reach.
    pub reach: Vec<String>,
}

#[cfg(feature = "ops")]
fn ops_record_kind_out(x: dutiva_core::ops::OpsRecordKind) -> OpsRecordKind {
    OpsRecordKind {
        kind: x.kind,
        table: x.table,
        modules: x.modules,
        linkable: x.linkable,
        approvable: x.approvable,
        reach: x.reach,
    }
}

/// A stored record by its id and what a person would call it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsRecordRef {
    /// Its id.
    pub id: String,
    /// Its title (a name, a subject, a party's name, an amount with its currency).
    pub title: String,
}

#[cfg(feature = "ops")]
fn ops_record_ref_out(x: dutiva_core::ops::OpsRecordRef) -> OpsRecordRef {
    OpsRecordRef {
        id: x.id,
        title: x.title,
    }
}

/// A shareholding (`gov_shareholders`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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

/// A member of the active organization's team, as the last sync read it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsTeamMember {
    /// The membership's id (`organization_members.id`): what an assignee, an owner or an author names.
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

#[cfg(feature = "ops")]
fn ops_team_member_out(x: dutiva_core::ops::OpsTeamMember) -> OpsTeamMember {
    OpsTeamMember {
        id: x.id,
        user_id: x.user_id,
        email: x.email,
        display_name: x.display_name,
        role: x.role,
        granted_modules: x.granted_modules,
        access_expires_at: x.access_expires_at,
        joined_at: x.joined_at,
    }
}

/// A workflow (`workflows`): steps that recur.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

#[cfg(feature = "ops")]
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

#[cfg(feature = "ops")]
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

/// One firing of a workflow (`workflow_runs`), written by the server.
#[derive(Debug, Clone, PartialEq, Eq)]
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
    /// What a run started by hand is about: a linkable table (`OPS_LINKABLE`)…
    pub subject_type: Option<String>,
    /// …and its row.
    pub subject_id: Option<String>,
    /// Who started it (an account id); none for the sweep.
    pub created_by: Option<String>,
}

#[cfg(feature = "ops")]
fn ops_workflow_run_out(x: dutiva_core::ops_work::OpsWorkflowRun) -> OpsWorkflowRun {
    OpsWorkflowRun {
        id: x.id,
        workflow_id: x.workflow_id,
        fired_at: x.fired_at,
        status: x.status,
        error: x.error,
        subject_type: x.subject_type,
        subject_id: x.subject_id,
        created_by: x.created_by,
    }
}

// ------------------------------------------------- Helm (ops_helm.rs)

/// A file attached to a message for Helm.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct OpsAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}

#[cfg(feature = "ops")]
fn ops_attachments_in(files: Vec<OpsAttachment>) -> Vec<dutiva_core::ops_helm::OpsAttachment> {
    files
        .into_iter()
        .map(|f| dutiva_core::ops_helm::OpsAttachment {
            name: f.name,
            bytes: f.bytes,
        })
        .collect()
}

/// The member's own model for Helm, as kept (never its key).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it.
    pub cloud: bool,
}

#[cfg(feature = "ops")]
fn ops_own_model_out(x: dutiva_core::ops_helm::OpsOwnModel) -> OpsOwnModel {
    OpsOwnModel {
        url: x.url,
        model: x.model,
        has_key: x.has_key,
        cloud: x.cloud,
    }
}

/// One conversation with Helm.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmThread {
    /// Its id (`local-…` for one kept on this device only).
    pub id: String,
    /// Its title.
    pub title: String,
    /// When it last changed.
    pub updated_at: Option<String>,
    /// Kept on this device only.
    pub local: bool,
}

#[cfg(feature = "ops")]
fn ops_helm_thread_out(x: dutiva_core::ops_helm::OpsHelmThread) -> OpsHelmThread {
    OpsHelmThread {
        id: x.id,
        title: x.title,
        updated_at: x.updated_at,
        local: x.local,
    }
}

/// What Helm did with one action of a turn: a draft, a proposal or a refusal.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmOutcome {
    /// `draft`, `proposal` or `refused`.
    pub kind: String,
    /// The tool.
    pub tool_id: String,
    /// A draft went through.
    pub ok: bool,
    /// What it does, in English (from the tool and its params).
    pub summary_en: String,
    /// What it does, in French.
    pub summary_fr: String,
    /// The table a draft wrote.
    pub ref_table: Option<String>,
    /// The row a draft wrote.
    pub ref_id: Option<String>,
    /// A proposal's id, for its confirm.
    pub proposal_id: Option<String>,
    /// A proposal's status as last read.
    pub status: String,
    /// A refusal's or a failure's code.
    pub error: Option<String>,
    /// A draft undone since.
    pub undone: bool,
}

#[cfg(feature = "ops")]
fn ops_helm_outcome_out(x: dutiva_core::ops_helm::OpsHelmOutcome) -> OpsHelmOutcome {
    OpsHelmOutcome {
        kind: x.kind,
        tool_id: x.tool_id,
        ok: x.ok,
        summary_en: x.summary_en,
        summary_fr: x.summary_fr,
        ref_table: x.ref_table,
        ref_id: x.ref_id,
        proposal_id: x.proposal_id,
        status: x.status,
        error: x.error,
        undone: x.undone,
    }
}

/// What a reply of Helm stood on.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmSource {
    /// `read` or `record`.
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

#[cfg(feature = "ops")]
fn ops_helm_source_out(x: dutiva_core::ops_helm::OpsHelmSource) -> OpsHelmSource {
    OpsHelmSource {
        kind: x.kind,
        tool_id: x.tool_id,
        count: x.count,
        table: x.table,
        id: x.id,
        label: x.label,
    }
}

/// One message in a conversation with Helm.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When.
    pub at: Option<String>,
    /// The server's id for this message.
    pub message_id: Option<String>,
    /// What Helm did with the turn's actions.
    pub outcomes: Vec<OpsHelmOutcome>,
    /// What the reply stood on.
    pub sources: Vec<OpsHelmSource>,
    /// The member's rating: 1, -1, or none.
    pub feedback: Option<i32>,
}

#[cfg(feature = "ops")]
fn ops_helm_message_out(x: dutiva_core::ops_helm::OpsHelmMessage) -> OpsHelmMessage {
    OpsHelmMessage {
        role: x.role,
        content: x.content,
        at: x.at,
        message_id: x.message_id,
        outcomes: x.outcomes.into_iter().map(ops_helm_outcome_out).collect(),
        sources: x.sources.into_iter().map(ops_helm_source_out).collect(),
        feedback: x.feedback,
    }
}

/// What a message to Helm gave back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmReply {
    /// `reply`, or `crisis` (the fixed reply and the crisis card; nothing sent).
    pub kind: String,
    /// The conversation it went into.
    pub thread_id: Option<String>,
    /// Helm's words.
    pub reply: String,
    /// The crisis is about someone else (911 first).
    pub others: bool,
    /// The assistant message's id on the server.
    pub message_id: Option<String>,
    /// What Helm did with the turn's actions.
    pub outcomes: Vec<OpsHelmOutcome>,
    /// What the reply stood on.
    pub sources: Vec<OpsHelmSource>,
    /// Next things to ask.
    pub suggests: Vec<String>,
}

#[cfg(feature = "ops")]
fn ops_helm_reply_out(x: dutiva_core::ops_helm::OpsHelmReply) -> OpsHelmReply {
    OpsHelmReply {
        kind: x.kind,
        thread_id: x.thread_id,
        reply: x.reply,
        others: x.others,
        message_id: x.message_id,
        outcomes: x.outcomes.into_iter().map(ops_helm_outcome_out).collect(),
        sources: x.sources.into_iter().map(ops_helm_source_out).collect(),
        suggests: x.suggests,
    }
}

/// One line of a turn for a model on this device.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

#[cfg(feature = "ops")]
fn ops_chat_line_out(x: dutiva_core::ops_helm::OpsChatLine) -> OpsChatLine {
    OpsChatLine {
        role: x.role,
        content: x.content,
    }
}

/// A turn to run on this device's model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmTurn {
    /// `turn` or `crisis` (run nothing).
    pub kind: String,
    /// The crisis is about someone else.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// What the model reads.
    pub lines: Vec<OpsChatLine>,
}

#[cfg(feature = "ops")]
fn ops_helm_turn_out(x: dutiva_core::ops_helm::OpsHelmTurn) -> OpsHelmTurn {
    OpsHelmTurn {
        kind: x.kind,
        others: x.others,
        crisis_reply: x.crisis_reply,
        lines: x.lines.into_iter().map(ops_chat_line_out).collect(),
    }
}

/// One tool Helm is told of.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmTool {
    /// Its id.
    pub id: String,
    /// `read`, `draft` or `commit`.
    pub risk: String,
    /// Its module.
    pub module: Option<String>,
}

#[cfg(feature = "ops")]
fn ops_helm_tool_out(x: dutiva_core::ops_helm::OpsHelmTool) -> OpsHelmTool {
    OpsHelmTool {
        id: x.id,
        risk: x.risk,
        module: x.module,
    }
}

/// What this member's Helm is told of (the server's choice, by tier).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmTools {
    /// The member's role.
    pub role: String,
    /// `viewer`, `member`, `governing` or `consultant`.
    pub tier: String,
    /// The tools.
    pub tools: Vec<OpsHelmTool>,
}

#[cfg(feature = "ops")]
fn ops_helm_tools_out(x: dutiva_core::ops_helm::OpsHelmTools) -> OpsHelmTools {
    OpsHelmTools {
        role: x.role,
        tier: x.tier,
        tools: x.tools.into_iter().map(ops_helm_tool_out).collect(),
    }
}

/// A proposal settled through Helm.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmSettled {
    /// The proposal.
    pub proposal_id: String,
    /// `executed`, `failed` or `dismissed`.
    pub status: String,
    /// A failure's code.
    pub error: Option<String>,
}

#[cfg(feature = "ops")]
fn ops_helm_settled_out(x: dutiva_core::ops_helm::OpsHelmSettled) -> OpsHelmSettled {
    OpsHelmSettled {
        proposal_id: x.proposal_id,
        status: x.status,
        error: x.error,
    }
}

/// A plan step Helm drafted.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmPlanStep {
    /// Its title.
    pub title: String,
    /// Days after the plan's start.
    pub offset_days: i32,
}

#[cfg(feature = "ops")]
fn ops_helm_plan_step_out(x: dutiva_core::ops_helm::OpsHelmPlanStep) -> OpsHelmPlanStep {
    OpsHelmPlanStep {
        title: x.title,
        offset_days: x.offset_days,
    }
}

/// Something Helm drafted for a form (or, for a crisis, nothing).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmDraft {
    /// `comms`, `document`, `plan` or `crisis`.
    pub kind: String,
    /// The draft's id.
    pub id: Option<String>,
    /// Its subject or title.
    pub title: String,
    /// Its words in English.
    pub body_en: String,
    /// Its words in French.
    pub body_fr: String,
    /// A comms draft's recipient.
    pub to_address: String,
    /// A comms draft's channel.
    pub channel: String,
    /// The `mailto:` for the member's own mail.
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

#[cfg(feature = "ops")]
fn ops_helm_draft_out(x: dutiva_core::ops_helm::OpsHelmDraft) -> OpsHelmDraft {
    OpsHelmDraft {
        kind: x.kind,
        id: x.id,
        title: x.title,
        body_en: x.body_en,
        body_fr: x.body_fr,
        to_address: x.to_address,
        channel: x.channel,
        mailto: x.mailto,
        version_id: x.version_id,
        steps: x.steps.into_iter().map(ops_helm_plan_step_out).collect(),
        crisis_reply: x.crisis_reply,
        others: x.others,
    }
}

/// A memory Helm proposes; a draft until a person keeps it.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "ops")]
fn ops_helm_memory_out(x: dutiva_core::ops_helm::OpsHelmMemory) -> OpsHelmMemory {
    OpsHelmMemory {
        id: x.id,
        kind: x.kind,
        key: x.key,
        value: x.value,
        scope: x.scope,
    }
}

/// A module's or the organization's summary: the server's counts, worded.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsHelmSummary {
    /// `overview` or a module.
    pub scope: String,
    /// The server's counts, as its JSON.
    pub stats: String,
    /// The opening words.
    pub intro: String,
    /// `model` or `lines`.
    pub source: String,
}

#[cfg(feature = "ops")]
fn ops_helm_summary_out(x: dutiva_core::ops_helm::OpsHelmSummary) -> OpsHelmSummary {
    OpsHelmSummary {
        scope: x.scope,
        stats: x.stats,
        intro: x.intro,
        source: x.source,
    }
}

// ── Dutiva Library (ADR-0028): the shelf ─────────────────────────────

/// One of Library's items.
#[derive(Debug, Clone, PartialEq)]
pub struct ShelfItem {
    /// Its id.
    pub id: String,
    /// `document`, `book`, `video`, `audio`, `image` or `other`.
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
    pub size: i64,
    /// Where it is kept: `device`.
    pub place: String,
    /// Its format: 1 (`shelf@1`) or 2 (`shelf@2`).
    pub format: u8,
    /// How it is stored: `none`, `jpeg_jxl` or `png_jxl_pixels`; unless
    /// `none`, read it whole through `shelf_original`.
    pub transform: String,
    /// Its tags.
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

/// Where an item was left off.
#[derive(Debug, Clone, PartialEq)]
pub struct ShelfPosition {
    /// Where, as the viewer that left it understands it.
    pub locator: String,
    /// How far through, 0 to 1.
    pub fraction: f64,
    /// When it was left there.
    pub at: String,
}

/// An import under way.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfImport {
    /// The new item's id.
    pub id: String,
    /// Its kind.
    pub kind: String,
    /// Its media type.
    pub mime: String,
    /// How many slices to hand over, in order.
    pub slices: u32,
    /// Every slice's size but the last's.
    pub slice_size: u32,
}

/// A file the app keeps for the library: its name and sealed bytes.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfFile {
    /// `<chunk id>.chunk`, or `<item>.shelf` for a `shelf@1` item.
    pub name: String,
    /// Its sealed bytes.
    pub bytes: Vec<u8>,
}

/// One piece of an item, in order.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfPiece {
    /// The file it is in.
    pub file: String,
    /// Where it starts in that file.
    pub offset: i64,
    /// How many sealed bytes to read; 0 for the whole file.
    pub length: u32,
    /// How many bytes of the item it opens to.
    pub plain: u32,
}

/// Where a sealed chunk sits in its item's file.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ShelfSpan {
    /// Its first byte.
    pub offset: i64,
    /// Its length, sealed.
    pub length: u32,
}

/// What to show and how to sort.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ShelfFilter {
    /// A kind, or every kind.
    pub kind: Option<String>,
    /// A collection's id, or every item.
    pub collection: Option<String>,
    /// `added` (the default), `title` or `opened`.
    pub sort: Option<String>,
}

/// An edit to an item's own fields.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfEdit {
    /// Its title.
    pub title: String,
    /// Its tags.
    pub tags: Vec<String>,
    /// The person's notes.
    pub notes: String,
    /// Its author.
    pub author: Option<String>,
}

/// A search result.
#[derive(Debug, Clone, PartialEq)]
pub struct ShelfHit {
    /// The item.
    pub item: ShelfItem,
    /// The words around what matched.
    pub snippet: String,
}

/// A collection.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfCollection {
    /// Its id.
    pub id: String,
    /// Its name.
    pub name: String,
    /// How many items it holds.
    pub items: u32,
}

/// Library's settings that the core keeps.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ShelfSettings {
    /// Whether this build repacks JPEGs and PNGs as JPEG XL.
    pub can_transform: bool,
    /// Whether the person agreed that a PNG may be kept as its pixels.
    pub png_pixels: bool,
}

#[cfg(feature = "library")]
impl From<dutiva_core::shelf::ShelfSettings> for ShelfSettings {
    fn from(x: dutiva_core::shelf::ShelfSettings) -> Self {
        Self {
            can_transform: x.can_transform,
            png_pixels: x.png_pixels,
        }
    }
}

/// What the library holds on this device.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ShelfUsage {
    /// Items kept.
    pub items: u32,
    /// Their files' sizes.
    pub bytes: i64,
    /// Items in Recently deleted.
    pub deleted_items: u32,
    /// Their files' sizes.
    pub deleted_bytes: i64,
    /// What the device stores for the library after `shelf@2`, sealed.
    pub stored: i64,
}

/// The person's own storage, as the settings screen shows it: everything
/// but the secret, which `has_key` reports.
#[derive(Debug, Clone, PartialEq, Eq)]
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

#[cfg(feature = "library")]
impl From<dutiva_core::shelf_own::OwnSite> for OwnSite {
    fn from(x: dutiva_core::shelf_own::OwnSite) -> Self {
        Self {
            url: x.url,
            bucket: x.bucket,
            prefix: x.prefix,
            region: x.region,
            key_id: x.key_id,
            has_key: x.has_key,
            by_default: x.by_default,
        }
    }
}

/// What `shelf_own_sync` did.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct OwnSync {
    /// Item or collection records written to the server.
    pub pushed: u32,
    /// Records pulled and applied.
    pub pulled: u32,
    /// Remote objects removed (forgets and swept chunks).
    pub removed: u32,
}

/// A book's chapter.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfChapter {
    /// Its heading, or empty.
    pub title: String,
    /// Its paragraphs, separated by blank lines.
    pub text: String,
}

/// A top-level MP4 box's header.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfBox {
    /// Its four-letter type.
    pub kind: String,
    /// Its header's length: 8, or 16 with a 64-bit size.
    pub header: u32,
    /// Its whole size; 0 runs to the end of the file.
    pub size: i64,
}

/// A stream opened for playing.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfStream {
    /// `video/mp4; codecs="…"` or `audio/mp4; codecs="…"`.
    pub mime: String,
    /// The init segment, appended first.
    pub init: Vec<u8>,
    /// How long it plays, in milliseconds.
    pub duration_ms: u32,
    /// Each fragment's start, in milliseconds.
    pub starts_ms: Vec<u32>,
}

/// One fragment: `head`, then the item's `ranges`, in order.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfFragment {
    /// The fragment's `moof` and its `mdat` header.
    pub head: Vec<u8>,
    /// Where its samples are in the item's decrypted file.
    pub ranges: Vec<ShelfSpan>,
}

#[cfg(feature = "library")]
pub(crate) fn shelf_files_out(files: Vec<dutiva_core::shelf::ShelfFile>) -> Vec<ShelfFile> {
    files
        .into_iter()
        .map(|f| ShelfFile {
            name: f.name,
            bytes: f.bytes,
        })
        .collect()
}

#[cfg(feature = "library")]
pub(crate) fn shelf_size(n: u64) -> i64 {
    i64::try_from(n).unwrap_or(i64::MAX)
}

/// Milliseconds: 49 days fit, far past any film.
#[cfg(feature = "library")]
pub(crate) fn shelf_ms(n: u64) -> u32 {
    u32::try_from(n).unwrap_or(u32::MAX)
}

#[cfg(feature = "library")]
pub(crate) fn shelf_item_out(x: dutiva_core::shelf::ShelfItem) -> ShelfItem {
    ShelfItem {
        id: x.id,
        kind: x.kind,
        mime: x.mime,
        playable: x.playable,
        title: x.title,
        file_name: x.file_name,
        size: shelf_size(x.size),
        place: x.place,
        format: x.format,
        transform: x.transform,
        tags: x.tags,
        notes: x.notes,
        author: x.author,
        pages: x.pages,
        left_off: x.left_off.map(|p| ShelfPosition {
            locator: p.locator,
            fraction: p.fraction,
            at: p.at,
        }),
        has_thumbnail: x.has_thumbnail,
        collections: x.collections,
        added_at: x.added_at,
        updated_at: x.updated_at,
        deleted_at: x.deleted_at,
        purge_at: x.purge_at,
    }
}

impl DutivaCore {
    /// Dutiva Library's core (ADR-0028) with no project yet: a testing
    /// build, every item kept on this device. `key` opens the store;
    /// `library_key` opens the items and is never written.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn open_library(
        db_path: String,
        key: Vec<u8>,
        library_key: Vec<u8>,
    ) -> Result<DutivaCore, Failure> {
        #[cfg(feature = "library")]
        {
            let key: [u8; 32] = key
                .try_into()
                .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
            let library_key: [u8; 32] = library_key
                .try_into()
                .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
            dutiva_core::Core::open_library(Path::new(&db_path), &key, &library_key)
                .map(DutivaCore)
                .map_err(Into::into)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Begins keeping a file from its name, size and first bytes.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_import_begin(
        &self,
        file_name: String,
        size: i64,
        head: Vec<u8>,
    ) -> Result<ShelfImport, Failure> {
        #[cfg(feature = "library")]
        {
            let size = u64::try_from(size).unwrap_or(0);
            let x = self.0.shelf_import_begin(&file_name, size, &head)?;
            Ok(ShelfImport {
                id: x.id,
                kind: x.kind,
                mime: x.mime,
                slices: x.slices,
                slice_size: x.slice_size,
            })
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Takes slice `index` of an import; returns the chunks new to the
    /// library, for the app to keep.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_import_chunk(
        &self,
        id: String,
        index: u32,
        plain: Vec<u8>,
    ) -> Result<Vec<ShelfFile>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(shelf_files_out(
                self.0.shelf_import_chunk(&id, index, &plain)?,
            ))
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Seals what is left once every slice is in: the last new chunks.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_import_flush(&self, id: String) -> Result<Vec<ShelfFile>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(shelf_files_out(self.0.shelf_import_flush(&id)?))
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Finishes an import once it is flushed and its chunks are kept.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_import_finish(&self, id: String) -> Result<ShelfItem, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(shelf_item_out(self.0.shelf_import_finish(&id)?))
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Drops an import under way.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_import_cancel(&self, id: String) {
        #[cfg(feature = "library")]
        {
            self.0.shelf_import_cancel(&id);
        }
        #[cfg(not(feature = "library"))]
        {}
    }

    /// The pieces an item is made of, in order.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_pieces(&self, id: String) -> Result<Vec<ShelfPiece>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self
                .0
                .shelf_pieces(&id)?
                .into_iter()
                .map(|p| ShelfPiece {
                    file: p.file,
                    offset: shelf_size(p.offset),
                    length: p.length,
                    plain: p.plain,
                })
                .collect())
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Opens piece `index` of an item from its sealed bytes.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_open_piece(
        &self,
        id: String,
        index: u32,
        sealed: Vec<u8>,
    ) -> Result<Vec<u8>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_open_piece(&id, index, &sealed)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// An item's file from its pieces opened end to end: the original
    /// JPEG of a `jpeg_jxl` item, a fresh PNG of a `png_jxl_pixels` one,
    /// checked.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_original(&self, id: String, stored: Vec<u8>) -> Result<Vec<u8>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_original(&id, &stored)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Library's settings the core keeps.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_settings(&self) -> Result<ShelfSettings, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_settings()?.into())
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Records whether the person agrees that a PNG may be kept as its
    /// pixels.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_set_png_pixels(&self, agreed: bool) -> Result<ShelfSettings, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_set_png_pixels(agreed)?.into())
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Every file the library keeps on this device.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_files(&self) -> Result<Vec<String>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_files()?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// A book's chapters, from its whole file.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_book_chapters(&self, bytes: Vec<u8>) -> Result<Vec<ShelfChapter>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self
                .0
                .shelf_book_chapters(&bytes)?
                .into_iter()
                .map(|c| ShelfChapter {
                    title: c.title,
                    text: c.text,
                })
                .collect())
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// One item, deleted or not.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_item(&self, id: String) -> Result<Option<ShelfItem>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_item(&id)?.map(shelf_item_out))
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// The items on the shelf.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_items(&self, filter: ShelfFilter) -> Result<Vec<ShelfItem>, Failure> {
        #[cfg(feature = "library")]
        {
            let filter = dutiva_core::shelf::ShelfFilter {
                kind: filter.kind,
                collection: filter.collection,
                sort: filter.sort,
            };
            Ok(self
                .0
                .shelf_items(&filter)?
                .into_iter()
                .map(shelf_item_out)
                .collect())
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// An item's thumbnail (a JPEG), if it has one.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_thumbnail(&self, id: String) -> Result<Option<Vec<u8>>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_thumbnail(&id)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Changes an item's title, tags, notes and author.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_update(&self, id: String, edit: ShelfEdit) -> Result<ShelfItem, Failure> {
        #[cfg(feature = "library")]
        {
            let edit = dutiva_core::shelf::ShelfEdit {
                title: edit.title,
                tags: edit.tags,
                notes: edit.notes,
                author: edit.author,
            };
            Ok(shelf_item_out(self.0.shelf_update(&id, edit)?))
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Keeps where an item was left off.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_set_left_off(
        &self,
        id: String,
        locator: String,
        fraction: f64,
    ) -> Result<(), Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_set_left_off(&id, &locator, fraction)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Moves an item to Recently deleted.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_delete(&self, id: String) -> Result<(), Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_delete(&id)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Brings an item back from Recently deleted.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_restore(&self, id: String) -> Result<(), Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_restore(&id)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// What is in Recently deleted.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_deleted(&self) -> Result<Vec<ShelfItem>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self
                .0
                .shelf_deleted()?
                .into_iter()
                .map(shelf_item_out)
                .collect())
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Deletes an item for good; the app removes the files returned.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_delete_forever(&self, id: String) -> Result<Vec<String>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_delete_forever(&id)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Removes what has waited out Recently deleted; the app removes their files.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_sweep(&self) -> Result<Vec<String>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_sweep()?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Items matching every word of `query`, best first.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_search(&self, query: String) -> Result<Vec<ShelfHit>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self
                .0
                .shelf_search(&query)?
                .into_iter()
                .map(|h| ShelfHit {
                    item: shelf_item_out(h.item),
                    snippet: h.snippet,
                })
                .collect())
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Every collection, by name.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_collections(&self) -> Result<Vec<ShelfCollection>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self
                .0
                .shelf_collections()?
                .into_iter()
                .map(|c| ShelfCollection {
                    id: c.id,
                    name: c.name,
                    items: c.items,
                })
                .collect())
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Makes a collection (no `id`) or renames one.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_save_collection(
        &self,
        id: Option<String>,
        name: String,
    ) -> Result<ShelfCollection, Failure> {
        #[cfg(feature = "library")]
        {
            let c = self.0.shelf_save_collection(id.as_deref(), &name)?;
            Ok(ShelfCollection {
                id: c.id,
                name: c.name,
                items: c.items,
            })
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Deletes a collection; its items stay.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_delete_collection(&self, id: String) -> Result<(), Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_delete_collection(&id)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Puts an item in a collection, or takes it out.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_set_in_collection(
        &self,
        item: String,
        collection: String,
        member: bool,
    ) -> Result<(), Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_set_in_collection(&item, &collection, member)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// A top-level MP4 box's header, from the bytes at its start.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_mp4_box(&self, head: Vec<u8>) -> Result<Option<ShelfBox>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_mp4_box(&head)?.map(|b| ShelfBox {
                kind: b.kind,
                header: b.header,
                size: shelf_size(b.size),
            }))
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Opens an MP4 for streaming from its index (the whole `moov` box).
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_stream_open(&self, id: String, moov: Vec<u8>) -> Result<ShelfStream, Failure> {
        #[cfg(feature = "library")]
        {
            let s = self.0.shelf_stream_open(&id, &moov)?;
            Ok(ShelfStream {
                mime: s.mime,
                init: s.init,
                duration_ms: shelf_ms(s.duration_ms),
                starts_ms: s.starts_ms.into_iter().map(shelf_ms).collect(),
            })
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Fragment `index` of an open stream.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_stream_fragment(&self, id: String, index: u32) -> Result<ShelfFragment, Failure> {
        #[cfg(feature = "library")]
        {
            let f = self.0.shelf_stream_fragment(&id, index)?;
            Ok(ShelfFragment {
                head: f.head,
                ranges: f
                    .ranges
                    .into_iter()
                    .map(|r| ShelfSpan {
                        offset: shelf_size(r.offset),
                        length: r.length,
                    })
                    .collect(),
            })
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Closes a stream.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_stream_close(&self, id: String) {
        #[cfg(feature = "library")]
        {
            self.0.shelf_stream_close(&id);
        }
        #[cfg(not(feature = "library"))]
        {}
    }

    /// The chunks to recompact now, given the device's state: charging,
    /// an unmetered network, and how long it has been idle.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_recompact_due(
        &self,
        charging: bool,
        unmetered: bool,
        idle_secs: u32,
    ) -> Result<Vec<String>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_recompact_due(charging, unmetered, idle_secs)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// A chunk's checked replacement to write over its file, or none when
    /// recompacting it isn't worth it.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_recompact_chunk(
        &self,
        name: String,
        sealed: Vec<u8>,
    ) -> Result<Option<ShelfFile>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self
                .0
                .shelf_recompact_chunk(&name, &sealed)?
                .map(|f| ShelfFile {
                    name: f.name,
                    bytes: f.bytes,
                }))
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Records that a recompacted chunk was written over its file.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_recompact_kept(&self, name: String) -> Result<(), Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_recompact_kept(&name)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// What the library holds on this device.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_usage(&self) -> Result<ShelfUsage, Failure> {
        #[cfg(feature = "library")]
        {
            let u = self.0.shelf_usage()?;
            Ok(ShelfUsage {
                items: u.items,
                bytes: shelf_size(u.bytes),
                deleted_items: u.deleted_items,
                deleted_bytes: shelf_size(u.deleted_bytes),
                stored: shelf_size(u.stored),
            })
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Where an item is kept: `device` (this device only) or `own` (its
    /// sealed pieces and record sync to the person's own server).
    /// `Rejected` (`bad_place`, `not_set`); `InvalidShelf` (`not_found`).
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_set_place(&self, id: String, place: String) -> Result<ShelfItem, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(shelf_item_out(self.0.shelf_set_place(&id, &place)?))
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// The person's own storage, if set up.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_own(&self) -> Result<Option<OwnSite>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_own()?.map(OwnSite::from))
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Sets up (or replaces) the person's own storage: the endpoint —
    /// `https`, or `http` at a private address only — the bucket, a key
    /// prefix, the signing region (`""` for `us-east-1`), the access key
    /// pair and whether new items go there by default. `Rejected`
    /// (`bad_address`, `not_private`, `empty_key`).
    #[allow(clippy::too_many_arguments)] // a site's fields, set as one
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_own_set(
        &self,
        url: String,
        bucket: String,
        prefix: String,
        region: String,
        key_id: String,
        secret: String,
        by_default: bool,
    ) -> Result<OwnSite, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self
                .0
                .shelf_own_set(
                    &url, &bucket, &prefix, &region, &key_id, &secret, by_default,
                )?
                .into())
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// "Test the connection": lists the bucket's first key. `Rejected`
    /// (`not_set`, `wrong_key`, `no_bucket`), `Offline` when it can't be
    /// reached.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_own_test(&self) -> Result<(), Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_own_test()?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Forgets the person's own storage (the secret included). Items
    /// stay where they are; nothing is removed from the server.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_own_clear(&self) -> Result<(), Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_own_clear()?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// The chunk files whose sealed bytes the app should hand to
    /// `shelf_own_put`: every chunk an `own` item's manifest names that
    /// the server isn't known to hold yet.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_own_uploads(&self) -> Result<Vec<String>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_own_uploads()?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Sends one chunk file to the person's server (the bytes the app
    /// read from its own copy). `Rejected` (`not_set`, `bad_name`).
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_own_put(&self, name: String, bytes: Vec<u8>) -> Result<(), Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_own_put(&name, &bytes)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Reads one piece of an `own` item: the sealed bytes fetched from
    /// the person's server, opened to the plaintext.
    /// `InvalidShelf` (`not_found`, `not_own`).
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_fetch(&self, id: String, index: u32) -> Result<Vec<u8>, Failure> {
        #[cfg(feature = "library")]
        {
            Ok(self.0.shelf_fetch(&id, index)?)
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }

    /// Pushes what changed here, pulls what changed on the person's
    /// server, and applies forgets. `Rejected` (`not_set`), `Offline`
    /// when it can't be reached.
    #[allow(unused_variables)] // the typed-stub half does not use every input
    pub fn shelf_own_sync(&self) -> Result<OwnSync, Failure> {
        #[cfg(feature = "library")]
        {
            let s = self.0.shelf_own_sync()?;
            Ok(OwnSync {
                pushed: s.pushed,
                pulled: s.pulled,
                removed: s.removed,
            })
        }
        #[cfg(not(feature = "library"))]
        {
            unsupported_product()
        }
    }
}

// ── How much the assistant may do (ADR-0034; agent.rs) ───────────────

/// The person's choices for this app's assistant.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentSettings {
    /// `off`, `suggest` or `prepare`.
    pub level: String,
    /// Whether the person has chosen (the first-use question is asked once).
    pub chosen: bool,
    /// Paused: no runs, and nothing acts on its own, until turned back on.
    pub paused: bool,
    /// The kinds of action allowed to run on their own.
    pub act: Vec<String>,
    /// How many actions of one kind may run on their own in a day.
    pub daily_max: u32,
    /// The kinds the organization lowers (none outside one).
    pub org_caps: Vec<AgentCap>,
    /// The kinds asked for fewer of ("Fewer like this"): each its action
    /// and the words of the one it was said on.
    pub muted: Vec<AgentStep>,
    /// The weekly look's day, 1 (Monday) to 7, if set.
    pub weekly_day: Option<u32>,
    /// The last weekly look's day (`YYYY-MM-DD`).
    pub weekly_last: Option<String>,
    /// How many suggestions the last weekly look made.
    pub weekly_found: u32,
}

/// How far an organization lets one kind of action go for its members.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentCap {
    /// The kind of action (`record`, `send`, ...).
    pub kind: String,
    /// The most it may do: `off`, `suggest`, `prepare` or `act`.
    pub level: String,
}

impl From<dutiva_core::agent::AgentCap> for AgentCap {
    fn from(x: dutiva_core::agent::AgentCap) -> Self {
        Self {
            kind: x.kind,
            level: x.level,
        }
    }
}

#[cfg(any(
    feature = "invest",
    feature = "wellness",
    feature = "hr",
    feature = "careers",
    feature = "press",
    feature = "ops",
    feature = "sentinel",
    feature = "library"
))]
#[cfg(any(
    feature = "invest",
    feature = "wellness",
    feature = "hr",
    feature = "careers",
    feature = "press",
    feature = "ops",
    feature = "sentinel",
    feature = "library"
))]
fn agent_cap_in(x: AgentCap) -> dutiva_core::agent::AgentCap {
    dutiva_core::agent::AgentCap {
        kind: x.kind,
        level: x.level,
    }
}

impl From<dutiva_core::agent::AgentSettings> for AgentSettings {
    fn from(x: dutiva_core::agent::AgentSettings) -> Self {
        Self {
            level: x.level,
            chosen: x.chosen,
            paused: x.paused,
            act: x.act,
            daily_max: x.daily_max,
            org_caps: x.org_caps.into_iter().map(Into::into).collect(),
            muted: x
                .muted
                .into_iter()
                .map(|s| AgentStep {
                    action: s.action,
                    args: s.args,
                })
                .collect(),
            weekly_day: x.weekly_day,
            weekly_last: x.weekly_last,
            weekly_found: x.weekly_found,
        }
    }
}

/// One proposal, pending or decided (the log).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentProposal {
    /// Its id.
    pub id: String,
    /// The kind of action (`organize`, `send`, ...).
    pub kind: String,
    /// What it does, a code the app words (`shelf.trash_duplicate`).
    pub action: String,
    /// The ids it touches.
    pub subject: Vec<String>,
    /// The names the app words it with, in the action's order.
    pub args: Vec<String>,
    /// What it was made from.
    pub sources: Vec<String>,
    /// `pending`, `done`, `declined`, `expired`, `withdrawn`, `undone` or
    /// `failed`.
    pub state: String,
    /// `person` or `rule`, once decided by one.
    pub decided_by: Option<String>,
    /// Why applying it failed, a code.
    pub error: Option<String>,
    /// When it was made.
    pub created_at: String,
    /// When it expires unless decided.
    pub expires_at: String,
    /// When it was decided.
    pub decided_at: Option<String>,
    /// Done and can still be taken back.
    pub undoable: bool,
    /// How it was made: `look`, `asked` ("Look now") or `chat`.
    pub origin: String,
    /// Put off ("Later") until this time.
    pub later_until: Option<String>,
    /// A grouped proposal's steps, applied together; empty for one action.
    pub steps: Vec<AgentStep>,
}

/// One step of a grouped proposal.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentStep {
    /// What the step does, a code the app words.
    pub action: String,
    /// The names the app words it with.
    pub args: Vec<String>,
}

impl From<dutiva_core::agent::AgentProposal> for AgentProposal {
    fn from(x: dutiva_core::agent::AgentProposal) -> Self {
        Self {
            id: x.id,
            kind: x.kind,
            action: x.action,
            subject: x.subject,
            args: x.args,
            sources: x.sources,
            state: x.state,
            decided_by: x.decided_by,
            error: x.error,
            created_at: x.created_at,
            expires_at: x.expires_at,
            decided_at: x.decided_at,
            undoable: x.undoable,
            origin: x.origin,
            later_until: x.later_until,
            steps: x
                .steps
                .into_iter()
                .map(|s| AgentStep {
                    action: s.action,
                    args: s.args,
                })
                .collect(),
        }
    }
}

/// What one run of the assistant did.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AgentRun {
    /// Proposals made and left for the person.
    pub proposed: u32,
    /// Proposals made and applied by the rule.
    pub done: u32,
    /// Pending proposals that expired.
    pub expired: u32,
}

impl DutivaCore {
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_settings()?.into())
    }

    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `Rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_level(&level)?.into())
    }

    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_paused(paused)?.into())
    }

    /// Lets a kind of action run on its own, or stops it.
    /// `Rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_act(&kind, on)?.into())
    }

    /// How many actions of one kind may run on their own in a day.
    /// `Rejected` (`out_of_range`).
    pub fn agent_set_daily_max(&self, max: u32) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_daily_max(max)?.into())
    }

    /// How far a kind of action may go now: `off`, `suggest`, `prepare`
    /// or `act`. `Rejected` (`unknown_kind`).
    pub fn agent_effective(&self, kind: String) -> Result<String, Failure> {
        Ok(self.0.agent_effective(&kind)?.as_str().to_owned())
    }

    /// HR: how far the organization lets its members' assistants go, kind
    /// by kind (only the kinds it lowers).
    #[cfg(feature = "hr")]
    pub fn hr_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self
            .0
            .hr_agent_ceiling()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        unsupported_product()
    }

    /// HR: sets the organization's ceiling (an admin's; queued with its
    /// settings). `Rejected` (`unknown_kind`, `unknown_level`); `InvalidHr`
    /// (`not_allowed`).
    #[cfg(feature = "hr")]
    pub fn hr_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        Ok(self
            .0
            .hr_set_agent_ceiling(&caps.into_iter().map(agent_cap_in).collect::<Vec<_>>())?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    #[cfg(not(feature = "hr"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn hr_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        unsupported_product()
    }

    /// OPS: how far the organization lets Helm go, kind by kind
    /// (only the kinds it lowers).
    #[cfg(feature = "ops")]
    pub fn ops_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self
            .0
            .ops_agent_ceiling()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        unsupported_product()
    }

    /// OPS: sets the organization's ceiling (an admin's). `rejected`
    /// (`unknown_kind`, `unknown_level`); the product's `not_allowed`.
    #[cfg(feature = "ops")]
    pub fn ops_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        Ok(self
            .0
            .ops_set_agent_ceiling(&caps.into_iter().map(agent_cap_in).collect::<Vec<_>>())?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    #[cfg(not(feature = "ops"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn ops_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        unsupported_product()
    }

    /// Press: how far the organization lets Paige go, kind by kind
    /// (only the kinds it lowers).
    #[cfg(feature = "press")]
    pub fn press_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self
            .0
            .press_agent_ceiling()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        unsupported_product()
    }

    /// Press: sets the organization's ceiling (an admin's). `rejected`
    /// (`unknown_kind`, `unknown_level`); the product's `not_allowed`.
    #[cfg(feature = "press")]
    pub fn press_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        Ok(self
            .0
            .press_set_agent_ceiling(&caps.into_iter().map(agent_cap_in).collect::<Vec<_>>())?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    #[cfg(not(feature = "press"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn press_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        unsupported_product()
    }

    /// Sentinel: how far the organization lets Vigil go, kind by kind
    /// (only the kinds it lowers).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self
            .0
            .sentinel_agent_ceiling()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        unsupported_product()
    }

    /// Sentinel: sets the organization's ceiling (an admin's). `rejected`
    /// (`unknown_kind`, `unknown_level`); `InvalidSentinel` (`admin_only`).
    #[cfg(feature = "sentinel")]
    pub fn sentinel_set_agent_ceiling(
        &self,
        caps: Vec<AgentCap>,
    ) -> Result<Vec<AgentCap>, Failure> {
        Ok(self
            .0
            .sentinel_set_agent_ceiling(&caps.into_iter().map(agent_cap_in).collect::<Vec<_>>())?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    #[cfg(not(feature = "sentinel"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn sentinel_set_agent_ceiling(
        &self,
        caps: Vec<AgentCap>,
    ) -> Result<Vec<AgentCap>, Failure> {
        unsupported_product()
    }

    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun, Failure> {
        let r = self.0.agent_run()?;
        Ok(AgentRun {
            proposed: r.proposed,
            done: r.done,
            expired: r.expired,
        })
    }

    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun, Failure> {
        let r = self.0.agent_ask()?;
        Ok(AgentRun {
            proposed: r.proposed,
            done: r.done,
            expired: r.expired,
        })
    }

    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self
            .0
            .agent_proposals()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self
            .0
            .agent_log(limit)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Applies a pending proposal, as the person. `Rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_approve(&id)?.into())
    }

    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `Rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_decline(&id)?.into())
    }

    /// Takes back what a proposal did. `Rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_undo(&id)?.into())
    }

    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `Rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_later(&id, days)?.into())
    }

    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `Rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_mute(&id)?.into())
    }

    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_unmute(&action)?.into())
    }

    /// The weekly look's day, 1 (Monday) to 7, or none. `Rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_weekly(day)?.into())
    }
}

#[cfg(all(test, feature = "library", not(feature = "invest")))]
mod product_surface_tests {
    use super::{DutivaCore, Failure, ShelfFilter};

    fn unsupported<T>(r: Result<T, Failure>) -> String {
        match r {
            Ok(_) => panic!("unsupported product method unexpectedly succeeded"),
            Err(e) => e.code,
        }
    }

    #[test]
    fn library_methods_are_real_and_other_products_are_stubbed() {
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-surface-{}-{}.db",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .expect("time")
                .as_nanos()
        ));
        let path_text = path.to_string_lossy().into_owned();
        let core = DutivaCore::open_library(path_text.clone(), vec![7; 32], vec![9; 32])
            .expect("open library core");

        assert!(
            core.shelf_items(ShelfFilter {
                kind: None,
                collection: None,
                sort: None,
            })
            .expect("read empty shelf")
            .is_empty()
        );
        let _ = core.agent_settings().expect("read assistant settings");

        let import = core
            .shelf_import_begin("hello.txt".to_owned(), 5, b"hello".to_vec())
            .expect("begin import");
        let _ = core
            .shelf_import_chunk(import.id.clone(), 0, b"hello".to_vec())
            .expect("import chunk");
        let _ = core
            .shelf_import_flush(import.id.clone())
            .expect("flush import");
        let item = core.shelf_import_finish(import.id).expect("finish import");
        assert!(core.shelf_item(item.id).expect("read item").is_some());

        assert_eq!(unsupported(core.memories()), "unsupported_product");
        assert_eq!(
            unsupported(DutivaCore::open(
                path_text.clone(),
                vec![7; 32],
                String::new(),
                String::new()
            )),
            "unsupported_product"
        );

        drop(core);
        let _ = std::fs::remove_file(path);
    }
}

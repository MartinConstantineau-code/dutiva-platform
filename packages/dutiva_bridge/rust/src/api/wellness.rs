//! Wellness's product surface (ADR-0031): check-ins, community, the
//! journey, guide, Mira, voice, reminders, habits, and the shared
//! account/sync/memory/assistant services. It adapts the owned
//! `dutiva_core::WellnessCore`; no rule lives here.

use crate::api::core::{
    AgentProposal, AgentRun, AgentSettings, AssistantEvent, AssistantReply, AssistantTurn,
    ChatLine, Failure, FailureKind, LocalProposal, Memory, NewMemory, OwnModel, SyncResult,
    assistant_event, memory,
};
use crate::api::wellness_voice::{CrisisSignal, VoiceCaps, VoicePermit};
use crate::frb_generated::StreamSink;
use flutter_rust_bridge::frb;
use std::path::Path;

/// Where a person's own model usually listens (Ollama, LM Studio, and the
/// common local ports), for "find it for me".
#[frb(sync)]
#[must_use]
pub fn own_model_suggestions() -> Vec<String> {
    dutiva_core::assistant::OWN_MODEL_SUGGESTIONS
        .iter()
        .map(|s| (*s).to_owned())
        .collect()
}

/// A model's address as the core would keep it, or why not.
#[frb(sync)]
pub fn own_model_address(url: String) -> Result<String, Failure> {
    Ok(dutiva_core::assistant::chat_base(&url)?.0)
}

/// Whether an address is a cloud provider's.
#[frb(sync)]
#[must_use]
pub fn own_model_is_cloud(url: String) -> bool {
    dutiva_core::assistant::chat_base(&url).is_ok_and(|(_, cloud)| cloud)
}

/// The core's version, for the app's "about" line.
#[frb(sync)]
#[must_use]
pub fn core_version() -> String {
    dutiva_core::version().to_owned()
}

/// Installs the shared model store's verified Blink embedding model bytes
/// for memory retrieval in this process. The model never leaves the device.
pub fn install_memory_embedding_model(
    tokenizer_bytes: Vec<u8>,
    model_bytes: Vec<u8>,
    config_bytes: Vec<u8>,
) -> Result<(), Failure> {
    Ok(dutiva_core::ai::install_embedding_model(
        &tokenizer_bytes,
        &model_bytes,
        &config_bytes,
    )?)
}

/// Whether memory retrieval's neural embedding model is installed here.
#[frb(sync)]
#[must_use]
pub fn memory_embedding_model_ready() -> bool {
    dutiva_core::ai::embedding_model_ready()
}

// ------------------------------------------------- Dutiva Wellness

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

/// A page of the conversation, oldest first; older with `before` (`created_at|id`, or a legacy bare timestamp).
#[frb(mirror(MiraPage))]
pub struct _MiraPage {
    /// The messages, oldest first.
    pub messages: Vec<MiraMessage>,
    /// Earlier messages exist: ask again with `before` = the first one's `created_at|id`.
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
    /// The server's durable refusal code for this version, when one exists.
    pub sync_error: Option<String>,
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
    /// Older notes exist (ask with `before` = the first one's `created_at|id`).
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
    /// The habit row itself is waiting here.
    pub habit_pending_sync: bool,
    /// The habit row's durable refusal transport code, when one exists.
    pub habit_sync_error: Option<String>,
    /// This day's tick row is waiting here.
    pub tick_pending_sync: bool,
    /// The tick row's durable refusal transport code, when one exists.
    pub tick_sync_error: Option<String>,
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
    /// The server's durable refusal code for this version, when one exists.
    pub sync_error: Option<String>,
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
    /// The server's durable refusal code for this version, when one exists.
    pub sync_error: Option<String>,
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

#[cfg(all(feature = "wellness", not(feature = "all-products")))]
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

#[cfg(all(feature = "wellness", not(feature = "all-products")))]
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
    /// The server refused this content version, with its code; saving again retries.
    pub refused: Option<String>,
    /// The server refused the day-mode version, with its code. Transport state,
    /// never member-facing copy.
    pub mode_refused: Option<String>,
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
        mode_refused: c.mode_refused,
    }
}

// flutter_rust_bridge's mirrors compile-check these shared Invest records
// and let the monolithic surface pass the core's own types.

/// The Wellness product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct WellnessCore(dutiva_core::WellnessCore);

impl WellnessCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        dutiva_core::WellnessCore::restore_vault_snapshot(Path::new(&db_path), &bytes)
            .map_err(Into::into)
    }

    /// Opens Dutiva Wellness: the member's account, memory vault and assistant memory.
    pub fn open_wellness(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<WellnessCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::WellnessCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(Self)
            .map_err(Into::into)
    }

    /// Wellness' preview book: seeded local rows, nobody signed in, no network.
    #[cfg(feature = "preview")]
    pub fn wellness_preview() -> Result<WellnessCore, Failure> {
        dutiva_core::WellnessCore::open_wellness_preview()
            .map(Self)
            .map_err(Into::into)
    }

    /// Preview is out of release builds (ADR-0031).
    #[cfg(not(feature = "preview"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn wellness_preview() -> Result<WellnessCore, Failure> {
        Err(Failure {
            kind: FailureKind::Server,
            code: "unsupported_product".to_owned(),
        })
    }

    /// How many changes the vault has taken since it opened.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
    }
    /// Starts a sign-in code for the member's email.
    pub fn request_code(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.request_code(&email)?)
    }
    /// Verifies the emailed sign-in code.
    pub fn verify_code(&self, email: String, code: String) -> Result<(), Failure> {
        Ok(self.0.verify_code(&email, &code)?)
    }
    /// Accepts the emailed sign-in link's landing URL.
    pub fn accept_link(&self, url: String) -> Result<(), Failure> {
        Ok(self.0.accept_link(&url)?)
    }
    /// The signed-in email, if there is one.
    pub fn signed_in_email(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.signed_in_email()?)
    }
    /// Signs out and wipes this product's copy.
    pub fn sign_out(&self) -> Result<(), Failure> {
        Ok(self.0.sign_out()?)
    }
    /// Sends queued changes and reads the member's records again.
    pub fn sync(&self) -> Result<SyncResult, Failure> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets how far the assistant may go.
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses or resumes the assistant.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// Runs the assistant's due sweep.
    pub fn agent_run(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now because the person asked.
    pub fn agent_ask(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_ask()?)
    }
    /// Proposals waiting for the person.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_proposals()?)
    }
    /// The assistant's recent log.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Approves a proposal.
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a proposal.
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Undoes a settled proposal where Wellness can.
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Brings a proposal back later.
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// Mutes the kind of act a proposal belongs to.
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Unmutes one kind of act.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// Sets the assistant's weekly review day, or clears it.
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_weekly(day)?)
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memories(&self) -> Result<Vec<Memory>, Failure> {
        Ok(self.0.memories()?.into_iter().map(memory).collect())
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memory(&self, id: String) -> Result<Memory, Failure> {
        Ok(memory(self.0.memory(&id)?))
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn remember(&self, new: NewMemory) -> Result<String, Failure> {
        Ok(self.0.remember(&new)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn edit_memory(&self, id: String, text: String, kind: String) -> Result<(), Failure> {
        Ok(self.0.edit_memory(&id, &text, &kind)?)
    }
    /// The words to carry to another Dutiva app (a confirmed memory, not
    /// one kept on this device only).
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn carry_text(&self, id: String) -> Result<String, Failure> {
        Ok(self.0.carry_text(&id)?)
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
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn confirm_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.confirm_memory(&id)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn decline_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.decline_memory(&id)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_memory_consent(&self, id: String, allow: bool) -> Result<(), Failure> {
        Ok(self.0.set_memory_consent(&id, allow)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn retry_memory_sync(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.retry_memory_sync(&id)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn revoke_all_memory_consent(&self) -> Result<(), Failure> {
        Ok(self.0.revoke_all_memory_consent()?)
    }
    /// Returns the memory's id afterwards: moving it to the device gives it a new one.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_memory_device_only(&self, id: String, device_only: bool) -> Result<String, Failure> {
        Ok(self.0.set_memory_device_only(&id, device_only)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn forget_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.forget_memory(&id)?)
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
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn answer_memory_review(&self, id: String, still_true: bool) -> Result<(), Failure> {
        Ok(self.0.answer_memory_review(&id, still_true)?)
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
    /// Where the assistant thinks on this device: `dutiva`, `device` or
    /// `own`.
    /// # Errors
    /// A product without an assistant; a vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_brain(&self) -> Result<String, Failure> {
        Ok(self.0.assistant_brain()?)
    }
    /// Chooses where the assistant thinks.
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_assistant_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_assistant_brain(&brain)?)
    }
    /// The person's own model, if one is kept.
    /// # Errors
    /// A product without an assistant; a vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn own_model(&self) -> Result<Option<OwnModel>, Failure> {
        Ok(self.0.own_model()?)
    }
    /// Keeps the person's own model and key or token (`Some("")` forgets
    /// it, `None` keeps the one kept for the same address).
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
    /// Forgets the person's own model and its key; the conversations kept
    /// here go too when `forget_talks`.
    /// # Errors
    /// A vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn clear_own_model(&self, forget_talks: bool) -> Result<(), Failure> {
        Ok(self.0.clear_own_model(forget_talks)?)
    }
    /// The models an address serves.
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
    /// Builds a turn for a model on this device, after the crisis check;
    /// the person's words are filed (a crisis turn files the fixed reply,
    /// or nothing).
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
        Ok(self.0.assistant_turn(thread_id.as_deref(), &text, &lang)?)
    }
    /// Files a device model's whole reply, kept on this device only.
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
        Ok(self.0.assistant_answer(&thread_id, &message_id, &reply)?)
    }
    /// A turn with the person's own model, streamed: `turn`, the reply's
    /// pieces as the model writes them, then `done` with the reply as
    /// filed. A crisis turn ends after `turn` and reaches no model.
    /// Cancelling the stream stops it; what arrived is filed.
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
        cancel_token: Option<String>,
    ) -> Result<(), Failure> {
        let _cancel_guard = dutiva_core::own_transport_cancel_guard(cancel_token);
        self.0
            .assistant_own_send(thread_id.as_deref(), &text, &lang, &mut |e| {
                sink.add(assistant_event(e)).is_ok()
            })?;
        Ok(())
    }
    /// Takes back the person's words (the model could not answer); returns
    /// them.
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
    /// What a local model proposed in one conversation, oldest first.
    /// # Errors
    /// A vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_proposals(&self, thread_id: String) -> Result<Vec<LocalProposal>, Failure> {
        Ok(self.0.assistant_proposals(&thread_id)?)
    }
    /// A one-off ask for a model on this device (`greeting`, `letter` on
    /// `today`): its lines, or none when there is nothing to ask.
    /// # Errors
    /// `InvalidMessage` for an unknown ask, language or day.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_ask(
        &self,
        kind: String,
        lang: String,
        today: String,
    ) -> Result<Vec<ChatLine>, Failure> {
        Ok(self.0.assistant_ask(&kind, &lang, &today)?)
    }
    /// Files a device model's answer to a one-off ask: the greeting's line,
    /// or the letter, kept.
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
    /// A copy of everything the member owns, as JSON.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn export_data(&self) -> Result<String, Failure> {
        Ok(self.0.export_data()?)
    }
    /// Erases the account on the server, then forgets this device's copy.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn delete_account(&self) -> Result<(), Failure> {
        Ok(self.0.delete_account()?)
    }

    pub fn last_sync_at(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.last_sync_at()?)
    }

    /// Whether Dutiva cloud AI answers on this build.
    pub fn cloud_ai_on(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_on())
    }

    /// The check-in for `day` (`YYYY-MM-DD`), if there is one.
    #[cfg(feature = "wellness")]
    pub fn checkin(&self, day: String) -> Result<Option<Checkin>, Failure> {
        Ok(self.0.checkin(&day)?.map(checkin))
    }
    /// The device's recent check-ins, newest day first.
    #[cfg(feature = "wellness")]
    pub fn recent_checkins(&self) -> Result<Vec<Checkin>, Failure> {
        Ok(self.0.recent_checkins()?.into_iter().map(checkin).collect())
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
    /// Accepts the authoritative check-in content copy last read after a conflict.
    #[cfg(feature = "wellness")]
    pub fn checkin_use_server_content(&self, day: String) -> Result<(), Failure> {
        Ok(self.0.checkin_use_server_content(&day)?)
    }
    /// Reapplies the conflicted local check-in content over the authoritative revision last read.
    #[cfg(feature = "wellness")]
    pub fn checkin_keep_local_content(&self, day: String) -> Result<(), Failure> {
        Ok(self.0.checkin_keep_local_content(&day)?)
    }
    /// The guided-exercise catalogue.
    #[cfg(feature = "wellness")]
    pub fn exercises(&self) -> Result<Vec<Exercise>, Failure> {
        Ok(self.0.exercises()?.into_iter().map(exercise).collect())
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
    /// Finishes a run, keeping what the member wrote.
    #[cfg(feature = "wellness")]
    pub fn finish_exercise(
        &self,
        run_id: String,
        answers: Vec<ExerciseAnswer>,
        closing: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .finish_exercise(&run_id, &answers, closing.as_deref())?)
    }
    /// The paths and the member's place on them.
    #[cfg(feature = "wellness")]
    pub fn paths(&self) -> Result<Paths, Failure> {
        Ok(paths_view(self.0.paths()?))
    }
    /// Starts a path (one active at a time); returns the enrolment's id.
    #[cfg(feature = "wellness")]
    pub fn start_path(&self, path_id: String) -> Result<String, Failure> {
        Ok(self.0.start_path(&path_id)?)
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
    /// Leaves the active path.
    #[cfg(feature = "wellness")]
    pub fn leave_path(&self, enrollment_id: String) -> Result<(), Failure> {
        Ok(self.0.leave_path(&enrollment_id)?)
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
    /// Starts a path Mira suggested, on the member's yes.
    #[cfg(feature = "wellness")]
    pub fn keep_mira_path(&self, message_id: String, index: u32) -> Result<String, Failure> {
        Ok(self.0.keep_mira_path(&message_id, index)?)
    }
    /// The member's handle, standing and rooms.
    #[cfg(feature = "wellness")]
    pub fn community_me(&self) -> Result<CommunityMe, Failure> {
        Ok(self.0.community_me()?)
    }
    /// The rooms, in order.
    #[cfg(feature = "wellness")]
    pub fn spaces(&self) -> Result<Vec<CommunitySpace>, Failure> {
        Ok(self.0.spaces()?.into_iter().map(community_space).collect())
    }
    /// Joins or leaves a room.
    #[cfg(feature = "wellness")]
    pub fn set_space_joined(&self, space_id: String, joined: bool) -> Result<(), Failure> {
        Ok(self.0.set_space_joined(&space_id, joined)?)
    }
    /// A room's threads, 30 at a time.
    /// The server's fixed topic list, in order.
    #[cfg(feature = "wellness")]
    pub fn topic_list(&self) -> Result<Vec<CommunityTopic>, Failure> {
        Ok(self.0.topic_list()?)
    }
    /// The member's topics, oldest first — never sent anywhere.
    #[cfg(feature = "wellness")]
    pub fn topics(&self) -> Result<Vec<TopicView>, Failure> {
        Ok(self.0.topics()?)
    }
    /// The "not interested" keys.
    #[cfg(feature = "wellness")]
    pub fn topic_blocks(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.topic_blocks()?)
    }
    /// Pick a topic (`source` `member` or `mira`).
    #[cfg(feature = "wellness")]
    pub fn add_topic(&self, key: String, source: String) -> Result<(), Failure> {
        Ok(self.0.add_topic(&key, &source)?)
    }
    /// Take a topic off.
    #[cfg(feature = "wellness")]
    pub fn remove_topic(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.remove_topic(&key)?)
    }
    /// "Not interested in this topic".
    #[cfg(feature = "wellness")]
    pub fn block_topic(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.block_topic(&key)?)
    }
    /// Undo a "not interested".
    #[cfg(feature = "wellness")]
    pub fn unblock_topic(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.unblock_topic(&key)?)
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
    #[cfg(feature = "wellness")]
    pub fn following_feed(&self, today: String) -> Result<Vec<FeedItemView>, Failure> {
        Ok(self
            .0
            .following_feed(&today)?
            .into_iter()
            .map(feed_item)
            .collect())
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
    /// Marks a circle opened; kept on this device only.
    #[cfg(feature = "wellness")]
    pub fn mark_checkin_opened(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.mark_checkin_opened(&id)?)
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
    /// Holds a shared check-in, or unholds it.
    #[cfg(feature = "wellness")]
    pub fn set_checkin_held(&self, checkin_id: String, held: bool) -> Result<(), Failure> {
        Ok(self.0.set_checkin_held(&checkin_id, held)?)
    }
    /// Takes the member's own shared check-in down.
    #[cfg(feature = "wellness")]
    pub fn take_down_checkin(&self, checkin_id: String) -> Result<(), Failure> {
        Ok(self.0.take_down_checkin(&checkin_id)?)
    }
    /// A handle's profile, with shared milestones and posts.
    #[cfg(feature = "wellness")]
    pub fn profile(&self, handle: String) -> Result<CommunityProfile, Failure> {
        Ok(community_profile(self.0.profile(&handle)?))
    }
    /// Follows a handle, or unfollows it. Quiet — they are never told.
    #[cfg(feature = "wellness")]
    pub fn set_handle_following(&self, handle: String, following: bool) -> Result<(), Failure> {
        Ok(self.0.set_handle_following(&handle, following)?)
    }
    /// Blocks a handle, or unblocks it. Quiet — they are never told.
    #[cfg(feature = "wellness")]
    pub fn set_handle_blocked(&self, handle: String, blocked: bool) -> Result<(), Failure> {
        Ok(self.0.set_handle_blocked(&handle, blocked)?)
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
    /// Whether "Private moments in my feed" is on.
    #[cfg(feature = "wellness")]
    pub fn private_moments_on(&self) -> Result<bool, Failure> {
        Ok(self.0.private_moments_on()?)
    }
    /// Turns private moments in the feed on or off.
    #[cfg(feature = "wellness")]
    pub fn set_private_moments_on(&self, on: bool) -> Result<(), Failure> {
        Ok(self.0.set_private_moments_on(on)?)
    }
    /// The milestones the member marked in Story, newest first.
    #[cfg(feature = "wellness")]
    pub fn milestones(&self) -> Result<Vec<MilestoneView>, Failure> {
        Ok(self.0.milestones()?)
    }
    /// Marks a milestone: the member's words and the day they chose.
    #[cfg(feature = "wellness")]
    pub fn mark_milestone(&self, text: String, day: String) -> Result<String, Failure> {
        Ok(self.0.mark_milestone(&text, &day)?)
    }
    /// Takes a milestone mark off.
    #[cfg(feature = "wellness")]
    pub fn unmark_milestone(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.unmark_milestone(&id)?)
    }
    /// Notes the milestone became a post.
    #[cfg(feature = "wellness")]
    pub fn milestone_shared(&self, id: String, post_id: String) -> Result<(), Failure> {
        Ok(self.0.milestone_shared(&id, &post_id)?)
    }
    /// Holds a post, or unholds it — the feed's one gesture.
    #[cfg(feature = "wellness")]
    pub fn set_post_held(&self, post_id: String, held: bool) -> Result<(), Failure> {
        Ok(self.0.set_post_held(&post_id, held)?)
    }
    /// Saves a post to the private shelf, or takes it off.
    #[cfg(feature = "wellness")]
    pub fn set_post_saved(&self, post_id: String, saved: bool) -> Result<(), Failure> {
        Ok(self.0.set_post_saved(&post_id, saved)?)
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
    /// Muted handles, on the device.
    #[cfg(feature = "wellness")]
    pub fn muted_handles(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.muted_handles()?)
    }
    /// Mutes a handle, or unmutes it. Quiet — they are never told.
    #[cfg(feature = "wellness")]
    pub fn set_handle_muted(&self, handle: String, muted: bool) -> Result<(), Failure> {
        Ok(self.0.set_handle_muted(&handle, muted)?)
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
    /// A thread with its replies.
    #[cfg(feature = "wellness")]
    pub fn thread(&self, post_id: String) -> Result<CommunityThread, Failure> {
        let (first, replies) = self.0.thread(&post_id)?;
        Ok(CommunityThread {
            first: community_post(first),
            replies: replies.into_iter().map(community_post).collect(),
        })
    }
    /// Chooses the member's handle.
    #[cfg(feature = "wellness")]
    pub fn create_handle(&self, handle: String) -> Result<(), Failure> {
        Ok(self.0.create_handle(&handle)?)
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
    /// Asks a person to look again (`post`, `note` or `request`).
    #[cfg(feature = "wellness")]
    pub fn appeal(&self, kind: String, id: String, note: Option<String>) -> Result<(), Failure> {
        Ok(self.0.appeal(&kind, &id, note.as_deref())?)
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
    /// Whether the house bot's posts are hidden ("Bot replies" off).
    #[cfg(feature = "wellness")]
    pub fn hide_bots(&self) -> Result<bool, Failure> {
        Ok(self.0.hide_bots()?)
    }
    /// Hides or shows the house bot's posts (the device keeps it at once).
    #[cfg(feature = "wellness")]
    pub fn set_hide_bots(&self, hidden: bool) -> Result<(), Failure> {
        Ok(self.0.set_hide_bots(hidden)?)
    }
    /// Deletes one of the member's own posts.
    #[cfg(feature = "wellness")]
    pub fn delete_post(&self, post_id: String) -> Result<(), Failure> {
        Ok(self.0.delete_post(&post_id)?)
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
    /// The notes inbox.
    #[cfg(feature = "wellness")]
    pub fn notes(&self) -> Result<NotesInbox, Failure> {
        Ok(self.0.notes()?)
    }
    /// A thread's notes, oldest first; older with `before` (`created_at|id`, or a legacy bare timestamp).
    #[cfg(feature = "wellness")]
    pub fn note_thread(
        &self,
        thread_id: String,
        before: Option<String>,
    ) -> Result<NoteThreadView, Failure> {
        Ok(self.0.note_thread(&thread_id, before.as_deref())?)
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
    /// Accepts a request (the new thread's id) or lets it go.
    #[cfg(feature = "wellness")]
    pub fn respond_note(
        &self,
        request_id: String,
        accept: bool,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.respond_note(&request_id, accept)?)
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
    /// Blocks the other member in a thread.
    #[cfg(feature = "wellness")]
    pub fn block_in_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.block_in_thread(&thread_id)?)
    }
    /// Unblocks someone, by the inbox's key.
    #[cfg(feature = "wellness")]
    pub fn unblock(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.unblock(&key)?)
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
    /// Uploads a photo the member picked (re-encoded, no metadata); its path.
    #[cfg(feature = "wellness")]
    pub fn upload_photo(&self, bytes: Vec<u8>) -> Result<String, Failure> {
        Ok(self.0.upload_photo(&bytes)?)
    }
    /// A link to show a photo, good for an hour.
    #[cfg(feature = "wellness")]
    pub fn photo_url(&self, path: String) -> Result<String, Failure> {
        Ok(self.0.photo_url(&path)?)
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
    /// Whether the member is staff (the way to the review desk).
    #[cfg(feature = "wellness")]
    pub fn knowledge_staff(&self) -> Result<bool, Failure> {
        Ok(self.0.knowledge_staff()?)
    }
    /// The review desk (staff only).
    #[cfg(feature = "wellness")]
    pub fn knowledge_review(&self) -> Result<ReviewDesk, Failure> {
        Ok(review_desk(self.0.knowledge_review()?))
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
    /// The member's field guide.
    #[cfg(feature = "wellness")]
    pub fn guide(&self) -> Result<Guide, Failure> {
        Ok(guide_view(self.0.guide()?))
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
    /// Changes a line's words and kind; new words re-affirm it.
    #[cfg(feature = "wellness")]
    pub fn edit_guide_line(&self, id: String, body: String, kind: String) -> Result<(), Failure> {
        Ok(self.0.edit_guide_line(&id, &body, &kind)?)
    }
    /// "Still true?" — yes.
    #[cfg(feature = "wellness")]
    pub fn affirm_guide_line(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.affirm_guide_line(&id)?)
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
    /// Pairs a move in s5 with the sign it answers, or unpairs it.
    #[cfg(feature = "wellness")]
    pub fn pair_guide_line(&self, id: String, sign_id: Option<String>) -> Result<(), Failure> {
        Ok(self.0.pair_guide_line(&id, sign_id.as_deref())?)
    }
    /// Accepts the authoritative guide copy last read after a compare-write conflict.
    #[cfg(feature = "wellness")]
    pub fn guide_use_server_line(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.guide_use_server_line(&id)?)
    }
    /// Reapplies the conflicted local guide mutation over the authoritative revision last read.
    #[cfg(feature = "wellness")]
    pub fn guide_keep_local_line(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.guide_keep_local_line(&id)?)
    }
    /// The glance for the seven days ending `today`.
    #[cfg(feature = "wellness")]
    pub fn glance(&self, today: String) -> Result<Glance, Failure> {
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
    /// entry, and today for its entries; newest first. Captured member-local
    /// days are immutable history. Legacy rows use the device's IANA calendar
    /// rules where available; `offset_minutes` is only the portable fallback
    /// east of UTC.
    #[cfg(feature = "wellness")]
    pub fn your_days(
        &self,
        today: String,
        count: u32,
        offset_minutes: i32,
    ) -> Result<Vec<DayCard>, Failure> {
        Ok(self.0.your_days(&today, count, offset_minutes)?)
    }
    /// The journal, newest first.
    #[cfg(feature = "wellness")]
    pub fn journal_entries(&self) -> Result<Vec<JournalEntry>, Failure> {
        Ok(self.0.journal_entries()?)
    }
    /// Writes a private journal entry; its id.
    #[cfg(feature = "wellness")]
    pub fn add_journal_entry(&self, body: String) -> Result<String, Failure> {
        Ok(self.0.add_journal_entry(&body)?)
    }
    /// Replaces an entry's words.
    #[cfg(feature = "wellness")]
    pub fn edit_journal_entry(&self, id: String, body: String) -> Result<(), Failure> {
        Ok(self.0.edit_journal_entry(&id, &body)?)
    }
    /// Lets Mira read an entry, or takes that back.
    #[cfg(feature = "wellness")]
    pub fn share_journal_entry(&self, id: String, shared: bool) -> Result<(), Failure> {
        Ok(self.0.share_journal_entry(&id, shared)?)
    }
    /// Deletes an entry.
    #[cfg(feature = "wellness")]
    pub fn delete_journal_entry(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_journal_entry(&id)?)
    }
    /// Accepts the authoritative journal copy last read for a conflicted entry.
    #[cfg(feature = "wellness")]
    pub fn journal_use_server_row(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.journal_use_server_row(&id)?)
    }
    /// Reapplies the conflicting local journal mutation over the read server revision.
    #[cfg(feature = "wellness")]
    pub fn journal_keep_local_row(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.journal_keep_local_row(&id)?)
    }
    /// This week's Sunday letter; on a Sunday with `write`, Mira writes it.
    #[cfg(feature = "wellness")]
    pub fn sunday_letter(
        &self,
        today: String,
        lang: String,
        write: bool,
    ) -> Result<Option<Letter>, Failure> {
        Ok(self.0.sunday_letter(&today, &lang, write)?)
    }
    /// Your record, newest first.
    #[cfg(feature = "wellness")]
    pub fn record_items(&self) -> Result<Vec<RecordItem>, Failure> {
        Ok(self.0.record_items()?)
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
    /// Lets Mira read a record item, or takes that back.
    #[cfg(feature = "wellness")]
    pub fn share_record_item(&self, id: String, shared: bool) -> Result<(), Failure> {
        Ok(self.0.share_record_item(&id, shared)?)
    }
    /// Removes a record item.
    #[cfg(feature = "wellness")]
    pub fn remove_record_item(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.remove_record_item(&id)?)
    }
    /// Accepts the authoritative record row last read after a compare-write conflict.
    #[cfg(feature = "wellness")]
    pub fn record_use_server_row(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.record_use_server_row(&id)?)
    }
    /// Reapplies the visible local record mutation over the authoritative revision last read.
    #[cfg(feature = "wellness")]
    pub fn record_keep_local_row(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.record_keep_local_row(&id)?)
    }
    /// The name on the member's account, if they gave one.
    #[cfg(feature = "wellness")]
    pub fn member_name(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.member_name()?)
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
    /// A text said aloud by the product's own service: the audio.
    #[cfg(feature = "wellness")]
    pub fn synthesize(&self, text: String, lang: String) -> Result<Vec<u8>, Failure> {
        Ok(self.0.synthesize(&text, &lang)?)
    }
    /// Issues a one-use permit for generated speech from a trusted generated
    /// text identity.
    #[cfg(feature = "wellness")]
    pub fn voice_permit(
        &self,
        trusted_text_id: String,
        route: String,
        lang: String,
    ) -> Result<VoicePermit, Failure> {
        let permit = self.0.voice_permit(&trusted_text_id, &route, &lang)?;
        Ok(VoicePermit {
            permit_id: permit.permit_id,
            route: permit.route,
            voice: permit.voice,
            lang: permit.lang,
            expires_in_seconds: permit.expires_in_seconds,
        })
    }
    /// Generated speech authorized by a one-use permit.
    #[cfg(feature = "wellness")]
    pub fn synthesize_with_permit(
        &self,
        text: String,
        lang: String,
        permit: VoicePermit,
    ) -> Result<Vec<u8>, Failure> {
        let permit = dutiva_core::voice::VoicePermit {
            permit_id: permit.permit_id,
            route: permit.route,
            voice: permit.voice,
            lang: permit.lang,
            expires_in_seconds: permit.expires_in_seconds,
        };
        Ok(self.0.synthesize_with_permit(&text, &lang, &permit)?)
    }
    /// Generated speech authorized by a one-use permit, streamed as the
    /// route's wire bytes. `false` when the stream is cancelled.
    #[cfg(feature = "wellness")]
    pub fn synthesize_with_permit_stream(
        &self,
        text: String,
        lang: String,
        permit: VoicePermit,
        sink: StreamSink<Vec<u8>>,
        cancel_token: Option<String>,
    ) -> Result<bool, Failure> {
        let _cancel_guard = dutiva_core::own_transport_cancel_guard(cancel_token);
        let permit = dutiva_core::voice::VoicePermit {
            permit_id: permit.permit_id,
            route: permit.route,
            voice: permit.voice,
            lang: permit.lang,
            expires_in_seconds: permit.expires_in_seconds,
        };
        Ok(self
            .0
            .synthesize_with_permit_stream(&text, &lang, &permit, &mut |chunk| {
                sink.add(chunk.to_vec()).is_ok()
            })?)
    }
    /// How many pages, record items and check-ins Mira may read, on this
    /// device (S7: the count includes check-ins, and a part whose
    /// journey switch is off counts nothing).
    #[cfg(feature = "wellness")]
    pub fn shared_with_mira_count(&self) -> Result<u32, Failure> {
        Ok(self.0.shared_with_mira_count()?)
    }
    /// Stops Mira reading every page, record item and check-in; how many
    /// there were.
    #[cfg(feature = "wellness")]
    pub fn stop_sharing_everything(&self) -> Result<u32, Failure> {
        Ok(self.0.stop_sharing_everything()?)
    }
    /// Which parts of the journey Mira may read (S7).
    #[cfg(feature = "wellness")]
    pub fn journey_privacy(&self) -> Result<JourneyPrivacy, Failure> {
        Ok(journey_privacy(self.0.journey_privacy()?))
    }
    /// Opens or closes one part of the journey to Mira (S7).
    #[cfg(feature = "wellness")]
    pub fn set_journey_privacy(&self, part: String, allowed: bool) -> Result<(), Failure> {
        Ok(self.0.set_journey_privacy(&part, allowed)?)
    }
    /// The server refusal currently held for one journey-consent part.
    #[cfg(feature = "wellness")]
    pub fn journey_sync_error(&self, part: String) -> Result<Option<String>, Failure> {
        Ok(self.0.journey_sync_error(&part)?)
    }
    /// Accepts the authoritative journey-consent choice last read after a conflict.
    #[cfg(feature = "wellness")]
    pub fn journey_use_server_part(&self, part: String) -> Result<(), Failure> {
        Ok(self.0.journey_use_server_part(&part)?)
    }
    /// Reapplies the conflicted local journey-consent choice as a new operation.
    #[cfg(feature = "wellness")]
    pub fn journey_keep_local_part(&self, part: String) -> Result<(), Failure> {
        Ok(self.0.journey_keep_local_part(&part)?)
    }
    /// Whether Mira may use services outside Canada (online).
    #[cfg(feature = "wellness")]
    pub fn cloud_ai_consent(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_consent()?)
    }
    /// Gives or takes back consent to services outside Canada.
    #[cfg(feature = "wellness")]
    pub fn set_cloud_ai_consent(&self, allow: bool) -> Result<(), Failure> {
        Ok(self.0.set_cloud_ai_consent(allow)?)
    }
    /// Makes reviewed knowledge findable by Mira; how many are left.
    #[cfg(feature = "wellness")]
    pub fn index_reviewed_knowledge(&self) -> Result<u32, Failure> {
        Ok(self.0.index_reviewed_knowledge()?)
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
    /// Forgets a push endpoint on the server.
    #[cfg(feature = "wellness")]
    pub fn drop_push_endpoint(&self, endpoint: String) -> Result<(), Failure> {
        Ok(self.0.drop_push_endpoint(&endpoint)?)
    }
    /// Keeps a native device's push address (`apns` or `fcm`), saved
    /// again whenever the OS rotates the token.
    #[cfg(feature = "wellness")]
    pub fn save_device_token(&self, platform: String, token: String) -> Result<(), Failure> {
        Ok(self.0.save_device_token(&platform, &token)?)
    }
    /// Forgets a native device's push address.
    #[cfg(feature = "wellness")]
    pub fn drop_device_token(&self, token: String) -> Result<(), Failure> {
        Ok(self.0.drop_device_token(&token)?)
    }
    /// The member's habits, each ticked or not on `day`.
    #[cfg(feature = "wellness")]
    pub fn habits(&self, day: String) -> Result<Vec<Habit>, Failure> {
        Ok(self.0.habits(&day)?)
    }
    /// Adds a habit; its id.
    #[cfg(feature = "wellness")]
    pub fn add_habit(&self, name: String) -> Result<String, Failure> {
        Ok(self.0.add_habit(&name)?)
    }
    /// Ticks a habit on `day`, or unticks it.
    #[cfg(feature = "wellness")]
    pub fn set_habit_done(&self, id: String, day: String, done: bool) -> Result<(), Failure> {
        Ok(self.0.set_habit_done(&id, &day, done)?)
    }
    /// Sets a habit's low-battery version; empty clears it.
    #[cfg(feature = "wellness")]
    pub fn set_habit_small_version(&self, id: String, text: String) -> Result<(), Failure> {
        Ok(self.0.set_habit_small_version(&id, &text)?)
    }
    /// Removes a habit (archived).
    #[cfg(feature = "wellness")]
    pub fn remove_habit(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.remove_habit(&id)?)
    }
    /// Accepts the authoritative habit copy last read for a conflicted row.
    #[cfg(feature = "wellness")]
    pub fn habit_use_server_row(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.habit_use_server_row(&id)?)
    }
    /// Reapplies the conflicting local habit mutation over the read server revision.
    #[cfg(feature = "wellness")]
    pub fn habit_keep_local_row(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.habit_keep_local_row(&id)?)
    }
    /// Accepts the authoritative tick state last read for a conflicted habit/day.
    #[cfg(feature = "wellness")]
    pub fn habit_tick_use_server(&self, id: String, day: String) -> Result<(), Failure> {
        Ok(self.0.habit_tick_use_server(&id, &day)?)
    }
    /// Reapplies the conflicting local tick over the read server state revision.
    #[cfg(feature = "wellness")]
    pub fn habit_tick_keep_local(&self, id: String, day: String) -> Result<(), Failure> {
        Ok(self.0.habit_tick_keep_local(&id, &day)?)
    }
    /// Puts a line in the provider notes, or takes it out (s9, s5, s8).
    #[cfg(feature = "wellness")]
    pub fn set_guide_line_provider(&self, id: String, include: bool) -> Result<(), Failure> {
        Ok(self.0.set_guide_line_provider(&id, include)?)
    }
    /// Keeps a version of the guide as it is now.
    #[cfg(feature = "wellness")]
    pub fn save_guide_version(&self) -> Result<(), Failure> {
        Ok(self.0.save_guide_version()?)
    }
    /// The guide's earlier versions, newest first.
    #[cfg(feature = "wellness")]
    pub fn guide_versions(&self) -> Result<Vec<GuideVersion>, Failure> {
        Ok(self.0.guide_versions()?)
    }
    /// Brings an earlier version back; the result is kept as a new one.
    #[cfg(feature = "wellness")]
    pub fn restore_guide_version(&self, version_id: String) -> Result<(), Failure> {
        Ok(self.0.restore_guide_version(&version_id)?)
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
            record: n.record,
        })
    }
    /// Removes a line (archived).
    #[cfg(feature = "wellness")]
    pub fn remove_guide_line(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.remove_guide_line(&id)?)
    }
    /// Lets Mira read a section, or stops her (never `s6`).
    #[cfg(feature = "wellness")]
    pub fn set_guide_section_shared(&self, section: String, shared: bool) -> Result<(), Failure> {
        Ok(self.0.set_guide_section_shared(&section, shared)?)
    }
    /// The day's mode, as the member picks it (`None` clears it).
    #[cfg(feature = "wellness")]
    pub fn set_day_mode(&self, day: String, mode: Option<String>) -> Result<Checkin, Failure> {
        Ok(checkin(self.0.set_day_mode(&day, mode.as_deref())?))
    }
    /// Accepts the authoritative day mode last read after a conflict, including a cleared mode.
    #[cfg(feature = "wellness")]
    pub fn checkin_use_server_mode(&self, day: String) -> Result<(), Failure> {
        Ok(self.0.checkin_use_server_mode(&day)?)
    }
    /// Reapplies the conflicted local day mode over the authoritative revision last read.
    #[cfg(feature = "wellness")]
    pub fn checkin_keep_local_mode(&self, day: String) -> Result<(), Failure> {
        Ok(self.0.checkin_keep_local_mode(&day)?)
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
    /// Mira's greeting for the member arriving, or `None`.
    #[cfg(feature = "wellness")]
    pub fn mira_greeting(&self, lang: String) -> Result<Option<String>, Failure> {
        Ok(self.0.mira_greeting(&lang)?)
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
    /// The member's conversation with Mira (the newest, or a new one).
    #[cfg(feature = "wellness")]
    pub fn mira_thread(&self) -> Result<String, Failure> {
        Ok(self.0.mira_thread()?)
    }
    /// A page of the conversation, oldest first; older with `before` (`created_at|id`, or a legacy bare timestamp).
    #[cfg(feature = "wellness")]
    pub fn mira_messages(
        &self,
        thread_id: String,
        before: Option<String>,
    ) -> Result<MiraPage, Failure> {
        Ok(self.0.mira_messages(&thread_id, before.as_deref())?)
    }
    /// Sends the member's message; Mira's answer arrives on the stream.
    /// Cancelling the stream stops reading (the server still saves the
    /// reply). A failure arrives as the stream's error.
    #[cfg(all(feature = "wellness", not(feature = "all-products")))]
    pub fn mira_send(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        sink: StreamSink<MiraEvent>,
        cancel_token: Option<String>,
    ) -> Result<(), Failure> {
        let _cancel_guard = dutiva_core::own_transport_cancel_guard(cancel_token);
        self.0.mira_send(&thread_id, &message, &lang, &mut |e| {
            sink.add(mira_event(e)).is_ok()
        })?;
        Ok(())
    }
    /// Watches `topic` (`space`/`note_thread` with an id, `member`
    /// without): `live` when joined and with each heartbeat, `changed`
    /// when the screen should fetch again, `ended` last. The watch runs on
    /// its own thread; cancelling the stream stops it within a heartbeat.
    #[cfg(all(feature = "wellness", not(feature = "all-products")))]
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
    /// The member's conversations, most recently active first.
    #[cfg(feature = "wellness")]
    pub fn mira_threads(&self) -> Result<Vec<MiraThreadSummary>, Failure> {
        Ok(self.0.mira_threads()?)
    }
    /// A new conversation (the newest is reused while empty); its id.
    #[cfg(feature = "wellness")]
    pub fn mira_new_thread(&self) -> Result<String, Failure> {
        Ok(self.0.mira_new_thread()?)
    }
    /// Deletes a conversation and its messages.
    #[cfg(feature = "wellness")]
    pub fn delete_mira_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.delete_mira_thread(&thread_id)?)
    }
    /// Takes back the member's message and what followed; its words.
    #[cfg(feature = "wellness")]
    pub fn mira_take_back(&self, thread_id: String, message_id: String) -> Result<String, Failure> {
        Ok(self.0.mira_take_back(&thread_id, &message_id)?)
    }
    /// `helpful` or `unhelpful` on one of Mira's replies.
    #[cfg(feature = "wellness")]
    pub fn mira_feedback(&self, message_id: String, signal: String) -> Result<(), Failure> {
        Ok(self.0.mira_feedback(&message_id, &signal)?)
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
    /// As `mira_send`, with one to three photos (re-encoded on the device,
    /// sent with this turn only); the words may be empty.
    #[cfg(all(feature = "wellness", not(feature = "all-products")))]
    pub fn mira_send_with_photos(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        sink: StreamSink<MiraEvent>,
        cancel_token: Option<String>,
    ) -> Result<(), Failure> {
        let _cancel_guard = dutiva_core::own_transport_cancel_guard(cancel_token);
        self.0
            .mira_send_with_photos(&thread_id, &message, &lang, &photos, &mut |e| {
                sink.add(mira_event(e)).is_ok()
            })?;
        Ok(())
    }
    /// Gives a conversation the member's own title; empty resets it.
    #[cfg(feature = "wellness")]
    pub fn rename_mira_thread(&self, thread_id: String, title: String) -> Result<(), Failure> {
        Ok(self.0.rename_mira_thread(&thread_id, &title)?)
    }
    /// The member's own speech provider, if one is kept.
    #[cfg(feature = "wellness")]
    pub fn own_voice(&self) -> Result<Option<OwnVoice>, Failure> {
        Ok(self.0.own_voice()?)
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
    /// Her voice (`speak`) and her ears (`listen`) on the member's provider.
    #[cfg(feature = "wellness")]
    pub fn set_own_voice_use(&self, speak: bool, listen: bool) -> Result<(), Failure> {
        Ok(self.0.set_own_voice_use(speak, listen)?)
    }
    /// Forgets the member's provider, its key and both switches.
    #[cfg(feature = "wellness")]
    pub fn clear_own_voice(&self) -> Result<(), Failure> {
        Ok(self.0.clear_own_voice()?)
    }
    /// The voice the service speaks a call in: `own@1` while the member's
    /// provider speaks, else empty.
    #[cfg(feature = "wellness")]
    pub fn voice_server_voice(&self, lang: String) -> Result<String, Failure> {
        Ok(self.0.voice_server_voice(&lang)?)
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
    /// Where the member's own records are kept: `synced` or `device`.
    #[cfg(feature = "wellness")]
    pub fn storage_mode(&self) -> Result<String, Failure> {
        Ok(self.0.storage_mode()?)
    }
    /// Sets where the member's own records are kept. `Rejected`
    /// (`unknown_storage`).
    #[cfg(feature = "wellness")]
    pub fn set_storage_mode(&self, mode: String) -> Result<(), Failure> {
        Ok(self.0.set_storage_mode(&mode)?)
    }
    /// Whether the product's server lets this member use its cloud AI
    /// (invite-only for now, ADR-0011): the server decides.
    #[cfg(feature = "wellness")]
    pub fn cloud_ai_access(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_access()?)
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
    /// The unsent crisis turn the device holds: the thread's, or the
    /// newest held one when none is named. Local — reads before any
    /// network call, so the words and the route come back offline.
    #[cfg(feature = "wellness")]
    pub fn mira_unsent(&self, thread_id: Option<String>) -> Result<Option<MiraUnsent>, Failure> {
        Ok(self.0.mira_unsent(thread_id.as_deref())?)
    }
    /// Forgets the held turn: the send landed, or the member removed it.
    #[cfg(feature = "wellness")]
    pub fn mira_clear_unsent(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.mira_clear_unsent(&thread_id)?)
    }
    /// Sends the held turn when it still needs sending — on the
    /// network's return, a foreground or a backoff, and on the member's
    /// "Send now" (`force`). No double send: a newest page already
    /// holding the words clears the hold instead. Streams like
    /// `mira_send`.
    #[cfg(all(feature = "wellness", not(feature = "all-products")))]
    pub fn mira_retry_unsent(
        &self,
        thread_id: String,
        force: bool,
        sink: StreamSink<MiraEvent>,
        cancel_token: Option<String>,
    ) -> Result<MiraRetry, Failure> {
        let _cancel_guard = dutiva_core::own_transport_cancel_guard(cancel_token);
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
    /// Declines a proposal.
    #[cfg(feature = "wellness")]
    pub fn decline_mira_proposal(&self, message_id: String, index: u32) -> Result<(), Failure> {
        Ok(self.0.decline_mira_proposal(&message_id, index)?)
    }
}

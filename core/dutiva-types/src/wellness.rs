//! Wellness facade records shared by `dutiva-core` and its binding adapters.
//!
//! These types carry data only. Wellness's rules stay in `dutiva-core`; the
//! adapters mirror these records with compile-checked remote-type support.

use serde::Deserialize;

fn pending_status() -> String {
    "pending".into()
}

/// Something Mira proposed. Only `memory` proposals can be kept natively
/// for now; the others wait for their screens.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct MiraProposal {
    /// Its place in the reply's list, for keeping or declining it.
    #[serde(skip)]
    pub index: u32,
    /// `memory`, `guide_line`, `exercise`, `screening` or `path`.
    pub kind: String,
    /// The proposed words (a memory or a guide line).
    #[serde(default)]
    pub content: Option<String>,
    /// For a guide line: the section (`s1`..`s9`, never `s6`).
    #[serde(default, rename = "guideSection")]
    pub guide_section: Option<String>,
    /// For a guide line: its kind (`sign`, `move`, `reason`, `note`).
    #[serde(default, rename = "guideKind")]
    pub guide_kind: Option<String>,
    /// For an exercise: its slug in the catalogue.
    #[serde(default, rename = "exerciseSlug")]
    pub exercise_slug: Option<String>,
    /// For a path: its slug in the catalogue.
    #[serde(default, rename = "pathSlug")]
    pub path_slug: Option<String>,
    /// `pending`, `accepted` or `declined`.
    #[serde(default = "pending_status")]
    pub status: String,
    /// For a kept memory: `account` or `device`.
    #[serde(default)]
    pub scope: Option<String>,
}

/// One message in the conversation.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct MiraSource {
    /// The read's, chunk's or topic page's slug.
    pub slug: String,
    /// Its title, shown to the member.
    pub title: String,
    /// `member`, `corpus` or `topic` — anything else is dropped.
    pub kind: String,
    /// Who published it (corpus sources); the wire's `sourceLabel`.
    #[serde(default, rename = "sourceLabel")]
    pub source_label: Option<String>,
    /// Where the original lives (corpus sources); `sourceUrl`.
    #[serde(default, rename = "sourceUrl")]
    pub source_url: Option<String>,
}

/// A page of the conversation, oldest first.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MiraUnsent {
    /// The thread the turn belongs to — empty when the member wrote it
    /// before any thread could be had (Mira opened offline); the next
    /// `Core::mira_thread` moves it onto the real one.
    pub thread_id: String,
    /// The member's words, trimmed (may be empty when photos carry it).
    pub text: String,
    /// `en` or `fr`.
    pub lang: String,
    /// The photos as picked, at most `MAX_PHOTOS`.
    pub photos: Vec<Vec<u8>>,
    /// The crisis flags the device's rule found in the words.
    pub self_harm: bool,
    /// Harm-to-others flag.
    pub others: bool,
    /// When it was held (RFC 3339).
    pub held_at: String,
    /// Held longer than `UNSENT_MAX_AGE_SECS`: it no longer sends by
    /// itself — the bubble offers "Send now" and "Remove" instead.
    pub stale: bool,
}

/// One conversation, for the list of them.
#[derive(Debug, Clone, PartialEq, Eq)]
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

/// The member's own provider, as the settings screen shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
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

/// One line as the guide shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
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
    /// Not affirmed for `STILL_TRUE_DAYS`: ask "Still true?".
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ExerciseAnswer {
    /// The step as shown.
    pub step: String,
    /// What the member wrote (blank is no answer).
    pub note: String,
}

/// The member on a path.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct PathEnrollment {
    /// The enrolment's id.
    pub id: String,
    /// The path.
    pub path_id: String,
    /// `active` or `finished` (`dropped` ones are not shown).
    pub status: String,
    /// The steps checked so far.
    #[serde(default)]
    pub done_positions: Vec<u32>,
    /// RFC 3339.
    pub started_at: String,
    /// RFC 3339, when the last step was checked; `None` while the path
    /// is active. The server writes it when a path finishes (and clears
    /// it when one reopens), and the read brings it back, so a finished
    /// path can be dated by its finish, never its start. A finished
    /// path with no finish date names no moment.
    #[serde(default)]
    pub finished_at: Option<String>,
}

/// The member's place in the community.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct CommunityTopic {
    /// Stable key (`sleep`, `grief`…).
    pub key: String,
    /// Its name, English.
    pub name_en: String,
    /// Its name, French.
    pub name_fr: String,
    /// Its place in the list.
    #[serde(default)]
    pub position: i64,
}

/// A request to write, as the member may see it.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BlockedMember {
    /// Opaque: what `unblock` takes. Not shown.
    pub key: String,
    /// Their handle, if known.
    pub handle: Option<String>,
}

/// The notes inbox.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Letter {
    /// `2026-W45`.
    pub week_key: String,
    /// Mira's words.
    pub body: String,
    /// The language it was written in.
    pub lang: String,
}

/// One habit, as the day shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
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

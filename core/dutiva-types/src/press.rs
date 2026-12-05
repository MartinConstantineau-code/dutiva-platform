//! Press facade records shared by `dutiva-core` and its binding adapters.
//!
//! These types carry data only. Press' rules stay in `dutiva-core`; the
//! adapters mirror these records with compile-checked remote-type support.

/// A file the member attaches to a message for Paige.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PressAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}
/// One dated item on the editorial calendar.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}
/// The Desk's counts, from stored rows only.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PressReportOutlet {
    /// As shown (the outlet's name, or where it appeared).
    pub name: String,
    /// Items.
    pub count: u32,
}
/// A proposal waiting in the review queue (`press_suggestions`).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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

//! Careers facade records shared by `dutiva-core` and its binding adapters.
//!
//! These types carry data only. Careers' rules stay in `dutiva-core`; the
//! adapters mirror these records with compile-checked remote-type support.

/// What the board shows: every field empty or zero shows everything.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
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

/// One source Claire's answer named.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CareersClaireSource {
    /// What it is, in plain words.
    pub label: String,
    /// Where it opens, when there is a link.
    pub url: Option<String>,
}

/// What a send gave back.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
    /// Where her answer came from, with its link when there is one.
    pub sources: Vec<CareersClaireSource>,
}

/// One conversation with Claire.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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

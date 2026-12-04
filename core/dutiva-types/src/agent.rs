//! Assistant facade records shared by `dutiva-core` and its binding adapters.

/// How far an organization lets one kind of action go for its members:
/// `off`, `suggest`, `prepare` or `act`. Only a kind it lowers below the
/// kind's own `ceiling` is listed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentCap {
    /// One of `KINDS`.
    pub kind: String,
    /// The most it may do.
    pub level: String,
}

/// The person's choices, as the settings screen shows them.
#[derive(Debug, Clone, PartialEq, Eq)]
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

/// One proposal, pending or decided.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentStep {
    /// What the step does, a code the app words.
    pub action: String,
    /// The names the app words it with.
    pub args: Vec<String>,
}

/// What one run did.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct AgentRun {
    /// Proposals made and left for the person.
    pub proposed: u32,
    /// Proposals made and applied by the rule.
    pub done: u32,
    /// Pending proposals that expired.
    pub expired: u32,
}

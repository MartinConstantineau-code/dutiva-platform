//! Ops facade records shared by `dutiva-core` and its binding adapters.
//!
//! These types carry data only. Ops' rules stay in `dutiva-core`; the
//! adapters mirror these records with compile-checked remote-type support.

use serde::{Deserialize, Serialize};

/// An account's balance: the exact sum of its recorded movements.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsAccountBalance {
    /// The account.
    pub account_id: String,
    /// The sum, exact decimal text (`1234.50`, `-0.30`).
    pub balance: String,
    /// Its currency (ISO 4217).
    pub currency: String,
}
/// A file the member attaches to a message for Helm.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}
/// One entry of the organization's audit trail (owners and admins).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpsChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}
/// A file an export made, ready to share.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsHelmPlanStep {
    /// Its title.
    pub title: String,
    /// Days after the plan's start.
    pub offset_days: i32,
}
/// A proposal Helm filed (read here, synced read only; settled through Helm:
/// [`Core::ops_helm_confirm`], [`Core::ops_helm_dismiss`]).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsHelmSettled {
    /// The proposal.
    pub proposal_id: String,
    /// `executed`, `failed` or `dismissed`.
    pub status: String,
    /// A failure's code (the database's, in the core's words).
    pub error: Option<String>,
}
/// What a reply stood on.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsHelmTool {
    /// Its id (`work.tasks`).
    pub id: String,
    /// `read`, `draft` or `commit`.
    pub risk: String,
    /// Its module, if it has one.
    pub module: Option<String>,
}
/// What this member's Helm is told of (the server's choice, by tier).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsHelmTools {
    /// The member's role.
    pub role: String,
    /// `viewer`, `member`, `governing` or `consultant`.
    pub tier: String,
    /// The tools.
    pub tools: Vec<OpsHelmTool>,
}
/// A turn to run on this device's model.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpsRecordRef {
    /// Its id.
    pub id: String,
    /// Its title (a name, a subject, a party's name, an amount with its
    /// currency).
    pub title: String,
}
/// A member of the active organization's team, as the last sync read it.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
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
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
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

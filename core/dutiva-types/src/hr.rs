//! Dutiva HR facade records shared by `dutiva-core` and its binding adapters.
//!
//! These types carry data only. HR's rules stay in `dutiva-core`; the adapters
//! mirror these records with compile-checked remote-type support.

use serde::Deserialize;

/// One month's value.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrMonthPoint {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The value that month.
    pub value: u32,
}

/// A count under a key.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrCount {
    /// The key (a jurisdiction).
    pub key: String,
    /// How many.
    pub value: u32,
}

/// One dated expiry.
#[derive(Clone, Debug, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, PartialEq, Eq)]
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
#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
pub struct HrScoreSnapshot {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The score, 0 to 100.
    pub score: u32,
    /// The organization's headcount that month, if known.
    #[serde(default)]
    pub headcount: Option<u32>,
}

/// One part of the score.
#[derive(Clone, Debug, PartialEq, Eq)]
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
#[derive(Clone, Debug, PartialEq, Eq)]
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
#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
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
    #[serde(default)]
    pub body_en: Option<String>,
    /// More, in French.
    #[serde(default)]
    pub body_fr: Option<String>,
    /// When it was read (RFC 3339), if it was.
    #[serde(default)]
    pub read_at: Option<String>,
    /// When it came (RFC 3339).
    #[serde(default)]
    pub created_at: Option<String>,
}

/// An action the Advisor proposes, for the member to confirm.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrActionItem {
    /// Its name (a document's is its reference, a dash and its title).
    pub title: String,
    /// More about it: a task's due date, a message's status code, a
    /// document's status code, a template's category, who a document
    /// waits on, a signer's name and address.
    pub detail: Option<String>,
}

/// What running an action did.
#[derive(Debug, Clone, PartialEq, Eq)]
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
    /// Its key is an edge-function secret (its name; never the key).
    pub secret_name: Option<String>,
    /// In use.
    pub active: bool,
    /// What it accepts: `text`, `image`, `document`.
    pub modalities: Vec<String>,
}

/// One of the server's model routes (`advisor_chat`…).
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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

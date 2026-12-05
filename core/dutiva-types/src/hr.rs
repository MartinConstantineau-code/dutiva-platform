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

/// A support request's receipt.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTicket {
    /// Its reference, to quote.
    pub reference: String,
    /// Its status.
    pub status: String,
}

/// An organization its owner has asked to delete, still theirs to keep.
#[derive(Debug, Clone, PartialEq, Eq)]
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

/// One `key: value` line of a free-form part.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrDataLine {
    /// The key, dotted for nesting (`criteria.0.score`).
    pub key: String,
    /// The value, as text.
    pub value: String,
}

/// A claim the screening weighed.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Clone, Debug, Default, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTemplateCategory {
    /// Its id.
    pub id: String,
    /// Its name, in the member's language.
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAnswer {
    /// The question's id.
    pub id: String,
    /// The answer (an option's value, a date as `YYYY-MM-DD`).
    pub value: String,
}

/// A run of a block's words: plain, a filled merge field, or one not yet
/// filled (its name, spaced).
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrRendered {
    /// The blocks, in order.
    pub blocks: Vec<HrDocBlock>,
    /// Merge fields filled.
    pub filled: u32,
    /// Merge fields in all.
    pub total: u32,
}

/// What a document context is: where, how big, unionized.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
    /// The person it is about.
    pub employee_id: Option<String>,
    /// The case it belongs to.
    pub case_id: Option<String>,
}

/// What a signing link opens.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq, Default)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFormulaLine {
    /// What it is, in the member's language.
    pub label: String,
    /// The figure in words (weeks), or empty for an amount.
    pub value: String,
    /// An amount in dollars (decimal), for the app to format as money.
    pub amount: Option<String>,
}

/// A workflow, as the list shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowOption {
    /// Its id.
    pub id: String,
    /// What it says.
    pub label: String,
    /// Why one would pick it.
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

/// The step a run is at, ready to draw.
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuideSection {
    /// Its heading.
    pub heading: String,
    /// Its blocks, lists grouped.
    pub blocks: Vec<HrGuideBlock>,
}

/// A note for one jurisdiction.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuideNote {
    /// `ON`, `QC` or `FED`.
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
    /// Templates to use with it.
    pub related_templates: Vec<String>,
    /// Workflows to run with it.
    pub related_flows: Vec<String>,
}

/// A change in a law Dutiva watches (`law_updates`).
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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
#[derive(Debug, Clone, PartialEq, Eq)]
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

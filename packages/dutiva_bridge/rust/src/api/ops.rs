//! Ops's product surface (ADR-0031): organization, records, relationships,
//! work, finance, governance, Helm, and shared account/sync/assistant
//! services. It adapts the owned `dutiva_core::OpsCore`; no rule lives here.

use crate::api::core::{
    AgentCap, AgentProposal, AgentRun, AgentSettings, Failure, FailureKind, SyncResult,
};
use flutter_rust_bridge::frb;
use std::path::Path;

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
pub(crate) fn ops_door_out(d: dutiva_core::ops::OpsDoor) -> OpsDoor {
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
pub(crate) fn ops_account_out(x: dutiva_core::ops_finance::OpsAccount) -> OpsAccount {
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
pub(crate) fn ops_account_in(x: OpsAccount) -> dutiva_core::ops_finance::OpsAccount {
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
pub(crate) fn ops_activity_out(x: dutiva_core::ops_relationships::OpsActivity) -> OpsActivity {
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
pub(crate) fn ops_activity_in(x: OpsActivity) -> dutiva_core::ops_relationships::OpsActivity {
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
pub(crate) fn ops_approval_out(x: dutiva_core::ops_work::OpsApproval) -> OpsApproval {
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
pub(crate) fn ops_capital_call_out(x: dutiva_core::ops_finance::OpsCapitalCall) -> OpsCapitalCall {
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
pub(crate) fn ops_capital_call_in(x: OpsCapitalCall) -> dutiva_core::ops_finance::OpsCapitalCall {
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
pub(crate) fn ops_commitment_out(x: dutiva_core::ops_finance::OpsCommitment) -> OpsCommitment {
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
pub(crate) fn ops_commitment_in(x: OpsCommitment) -> dutiva_core::ops_finance::OpsCommitment {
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
pub(crate) fn ops_comms_draft_out(
    x: dutiva_core::ops_relationships::OpsCommsDraft,
) -> OpsCommsDraft {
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
pub(crate) fn ops_comms_draft_in(
    x: OpsCommsDraft,
) -> dutiva_core::ops_relationships::OpsCommsDraft {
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
pub(crate) fn ops_comms_log_out(x: dutiva_core::ops_relationships::OpsCommsLog) -> OpsCommsLog {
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
pub(crate) fn ops_comms_log_in(x: OpsCommsLog) -> dutiva_core::ops_relationships::OpsCommsLog {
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
pub(crate) fn ops_company_out(x: dutiva_core::ops_relationships::OpsCompany) -> OpsCompany {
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
pub(crate) fn ops_company_in(x: OpsCompany) -> dutiva_core::ops_relationships::OpsCompany {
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
pub(crate) fn ops_contact_out(x: dutiva_core::ops_relationships::OpsContact) -> OpsContact {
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
pub(crate) fn ops_contact_in(x: OpsContact) -> dutiva_core::ops_relationships::OpsContact {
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
pub(crate) fn ops_deal_out(x: dutiva_core::ops_finance::OpsDeal) -> OpsDeal {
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
pub(crate) fn ops_deal_in(x: OpsDeal) -> dutiva_core::ops_finance::OpsDeal {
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
pub(crate) fn ops_document_out(x: dutiva_core::ops_records::OpsDocument) -> OpsDocument {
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
pub(crate) fn ops_document_in(x: OpsDocument) -> dutiva_core::ops_records::OpsDocument {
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
pub(crate) fn ops_document_link_out(
    x: dutiva_core::ops_records::OpsDocumentLink,
) -> OpsDocumentLink {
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
pub(crate) fn ops_document_link_in(
    x: OpsDocumentLink,
) -> dutiva_core::ops_records::OpsDocumentLink {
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
pub(crate) fn ops_document_version_out(
    x: dutiva_core::ops_records::OpsDocumentVersion,
) -> OpsDocumentVersion {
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
pub(crate) fn ops_entity_out(x: dutiva_core::ops_finance::OpsEntity) -> OpsEntity {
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
pub(crate) fn ops_entity_in(x: OpsEntity) -> dutiva_core::ops_finance::OpsEntity {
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
pub(crate) fn ops_filing_out(x: dutiva_core::ops_governance::OpsFiling) -> OpsFiling {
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
pub(crate) fn ops_filing_in(x: OpsFiling) -> dutiva_core::ops_governance::OpsFiling {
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
pub(crate) fn ops_finance_decision_out(
    x: dutiva_core::ops_finance::OpsFinanceDecision,
) -> OpsFinanceDecision {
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
pub(crate) fn ops_finance_decision_in(
    x: OpsFinanceDecision,
) -> dutiva_core::ops_finance::OpsFinanceDecision {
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
pub(crate) fn ops_gov_decision_out(
    x: dutiva_core::ops_governance::OpsGovDecision,
) -> OpsGovDecision {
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
pub(crate) fn ops_gov_decision_in(
    x: OpsGovDecision,
) -> dutiva_core::ops_governance::OpsGovDecision {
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
pub(crate) fn ops_gov_record_out(x: dutiva_core::ops_governance::OpsGovRecord) -> OpsGovRecord {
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
pub(crate) fn ops_gov_record_in(x: OpsGovRecord) -> dutiva_core::ops_governance::OpsGovRecord {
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
pub(crate) fn ops_holding_out(x: dutiva_core::ops_finance::OpsHolding) -> OpsHolding {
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
pub(crate) fn ops_holding_in(x: OpsHolding) -> dutiva_core::ops_finance::OpsHolding {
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
pub(crate) fn ops_home_out(x: dutiva_core::ops::OpsHome) -> OpsHome {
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
        recent_records: x.recent_records.into_iter().collect(),
        upcoming_filings: x.upcoming_filings.into_iter().map(ops_filing_out).collect(),
        unread_notifications: x.unread_notifications,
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
pub(crate) fn ops_knowledge_entry_out(
    x: dutiva_core::ops_records::OpsKnowledgeEntry,
) -> OpsKnowledgeEntry {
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
pub(crate) fn ops_knowledge_entry_in(
    x: OpsKnowledgeEntry,
) -> dutiva_core::ops_records::OpsKnowledgeEntry {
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
pub(crate) fn ops_membership_out(x: dutiva_core::ops::OpsMembership) -> OpsMembership {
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
pub(crate) fn ops_movement_out(x: dutiva_core::ops_finance::OpsMovement) -> OpsMovement {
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
pub(crate) fn ops_movement_in(x: OpsMovement) -> dutiva_core::ops_finance::OpsMovement {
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
pub(crate) fn ops_notification_out(x: dutiva_core::ops::OpsNotification) -> OpsNotification {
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
pub(crate) fn ops_officer_out(x: dutiva_core::ops_governance::OpsOfficer) -> OpsOfficer {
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
pub(crate) fn ops_officer_in(x: OpsOfficer) -> dutiva_core::ops_governance::OpsOfficer {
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
pub(crate) fn ops_opportunity_out(
    x: dutiva_core::ops_relationships::OpsOpportunity,
) -> OpsOpportunity {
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
pub(crate) fn ops_opportunity_in(
    x: OpsOpportunity,
) -> dutiva_core::ops_relationships::OpsOpportunity {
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
pub(crate) fn ops_party_out(x: dutiva_core::ops_finance::OpsParty) -> OpsParty {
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
pub(crate) fn ops_party_in(x: OpsParty) -> dutiva_core::ops_finance::OpsParty {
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
pub(crate) fn ops_plan_out(x: dutiva_core::ops_work::OpsPlan) -> OpsPlan {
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
pub(crate) fn ops_plan_in(x: OpsPlan) -> dutiva_core::ops_work::OpsPlan {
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
pub(crate) fn ops_plan_step_out(x: dutiva_core::ops_work::OpsPlanStep) -> OpsPlanStep {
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
pub(crate) fn ops_plan_step_in(x: OpsPlanStep) -> dutiva_core::ops_work::OpsPlanStep {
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
pub(crate) fn ops_shareholder_out(
    x: dutiva_core::ops_governance::OpsShareholder,
) -> OpsShareholder {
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
pub(crate) fn ops_shareholder_in(x: OpsShareholder) -> dutiva_core::ops_governance::OpsShareholder {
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
    /// Only the device's preview of a plan activation; read-only until the
    /// server-derived task replaces it.
    pub activation_preview: bool,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "ops")]
pub(crate) fn ops_task_out(x: dutiva_core::ops_work::OpsTask) -> OpsTask {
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
        activation_preview: x.activation_preview,
    }
}

#[cfg(feature = "ops")]
pub(crate) fn ops_task_in(x: OpsTask) -> dutiva_core::ops_work::OpsTask {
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
        activation_preview: x.activation_preview,
        sync: dutiva_core::ops::OpsSyncState::default(),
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
pub(crate) fn ops_workflow_out(x: dutiva_core::ops_work::OpsWorkflow) -> OpsWorkflow {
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
pub(crate) fn ops_workflow_in(x: OpsWorkflow) -> dutiva_core::ops_work::OpsWorkflow {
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

pub use dutiva_types::ops::{
    OpsAccountBalance, OpsAttachment, OpsAuditEvent, OpsChatLine, OpsExportFile, OpsHelmDraft,
    OpsHelmMemory, OpsHelmMessage, OpsHelmOutcome, OpsHelmPlanStep, OpsHelmProposal, OpsHelmReply,
    OpsHelmSettled, OpsHelmSource, OpsHelmSummary, OpsHelmThread, OpsHelmTool, OpsHelmTools,
    OpsHelmTurn, OpsInvitation, OpsOwnModel, OpsRecentItem, OpsRecordKind, OpsRecordRef,
    OpsTeamMember, OpsWorkflowRun,
};

// flutter_rust_bridge's mirrors compile-check these shared Ops records
// and let the monolithic surface pass the core's own types.

/// An account's balance: the exact sum of its recorded movements.
#[frb(mirror(OpsAccountBalance))]
pub struct _OpsAccountBalance {
    /// The account.
    pub account_id: String,
    /// The sum, exact decimal text (`1234.50`, `-0.30`).
    pub balance: String,
    /// Its currency (ISO 4217).
    pub currency: String,
}

/// A file the member attaches to a message for Helm.
#[frb(mirror(OpsAttachment))]
pub struct _OpsAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}

/// One entry of the organization's audit trail (owners and admins).
#[frb(mirror(OpsAuditEvent))]
pub struct _OpsAuditEvent {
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
#[frb(mirror(OpsChatLine))]
pub struct _OpsChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// A file an export made, ready to share.
#[frb(mirror(OpsExportFile))]
pub struct _OpsExportFile {
    /// Its name (`crm_companies.csv`).
    pub name: String,
    /// Its media type (`text/csv`).
    pub mime: String,
    /// Its text.
    pub text: String,
}

/// Something Helm drafted for a form: it landed as a draft on the server
/// (read back here), or nothing at all for a crisis turn.
#[frb(mirror(OpsHelmDraft))]
pub struct _OpsHelmDraft {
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
#[frb(mirror(OpsHelmMemory))]
pub struct _OpsHelmMemory {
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
#[frb(mirror(OpsHelmMessage))]
pub struct _OpsHelmMessage {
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
#[frb(mirror(OpsHelmOutcome))]
pub struct _OpsHelmOutcome {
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
#[frb(mirror(OpsHelmPlanStep))]
pub struct _OpsHelmPlanStep {
    /// Its title.
    pub title: String,
    /// Days after the plan's start.
    pub offset_days: i32,
}

/// A proposal Helm filed (read here, synced read only; settled through Helm:
/// `Core::ops_helm_confirm`, `Core::ops_helm_dismiss`).
#[frb(mirror(OpsHelmProposal))]
pub struct _OpsHelmProposal {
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
    pub error: Option<String>,
    /// Whether this member may confirm it: a commit is never a viewer's or a
    /// consultant's (the server's gate runs again on the confirm).
    pub may_confirm: bool,
    /// Whether this member may dismiss it: their own, or an organization-wide
    /// one unless they are a viewer or a consultant (`proposal_by_server`).
    pub may_dismiss: bool,
}

/// What a message to Helm gave back.
#[frb(mirror(OpsHelmReply))]
pub struct _OpsHelmReply {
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
#[frb(mirror(OpsHelmSettled))]
pub struct _OpsHelmSettled {
    /// The proposal.
    pub proposal_id: String,
    /// `executed`, `failed` or `dismissed`.
    pub status: String,
    /// A failure's code (the database's, in the core's words).
    pub error: Option<String>,
}

/// What a reply stood on.
#[frb(mirror(OpsHelmSource))]
pub struct _OpsHelmSource {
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
#[frb(mirror(OpsHelmSummary))]
pub struct _OpsHelmSummary {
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
#[frb(mirror(OpsHelmThread))]
pub struct _OpsHelmThread {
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
#[frb(mirror(OpsHelmTool))]
pub struct _OpsHelmTool {
    /// Its id (`work.tasks`).
    pub id: String,
    /// `read`, `draft` or `commit`.
    pub risk: String,
    /// Its module, if it has one.
    pub module: Option<String>,
}

/// What this member's Helm is told of (the server's choice, by tier).
#[frb(mirror(OpsHelmTools))]
pub struct _OpsHelmTools {
    /// The member's role.
    pub role: String,
    /// `viewer`, `member`, `governing` or `consultant`.
    pub tier: String,
    /// The tools.
    pub tools: Vec<OpsHelmTool>,
}

/// A turn to run on this device's model.
#[frb(mirror(OpsHelmTurn))]
pub struct _OpsHelmTurn {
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
#[frb(mirror(OpsInvitation))]
pub struct _OpsInvitation {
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
#[frb(mirror(OpsOwnModel))]
pub struct _OpsOwnModel {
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
#[frb(mirror(OpsRecentItem))]
pub struct _OpsRecentItem {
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
#[frb(mirror(OpsRecordKind))]
pub struct _OpsRecordKind {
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
#[frb(mirror(OpsRecordRef))]
pub struct _OpsRecordRef {
    /// Its id.
    pub id: String,
    /// Its title (a name, a subject, a party's name, an amount with its
    /// currency).
    pub title: String,
}

/// A member of the active organization's team, as the last sync read it.
#[frb(mirror(OpsTeamMember))]
pub struct _OpsTeamMember {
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
#[frb(mirror(OpsWorkflowRun))]
pub struct _OpsWorkflowRun {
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

// ------------------------------------------------- Helm (ops_helm.rs)

/// The Ops product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct OpsCore(dutiva_core::OpsCore);

impl OpsCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        dutiva_core::OpsCore::restore_vault_snapshot(Path::new(&db_path), &bytes)
            .map_err(Into::into)
    }

    /// Opens Dutiva Ops: the member's organizations and their records.
    pub fn open_ops(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<OpsCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::OpsCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(Self)
            .map_err(Into::into)
    }

    /// How many changes the vault has taken since it opened.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
    }
    /// Starts a sign-in code for the candidate's email.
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
    /// Sends queued changes and reads the candidate's records again.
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
    /// Undoes a settled proposal where Careers can.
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

    /// The organizations this member belongs to, as last read (offline); an expired one included, flagged.
    pub fn ops_memberships(&self) -> Result<Vec<OpsMembership>, Failure> {
        Ok(self
            .0
            .ops_memberships()?
            .into_iter()
            .map(ops_membership_out)
            .collect())
    }
    /// The organization the member works in: the one chosen, else the first.
    pub fn ops_active_membership(&self) -> Result<Option<OpsMembership>, Failure> {
        Ok(self.0.ops_active_membership()?.map(ops_membership_out))
    }
    /// Works in another of the member's organizations.
    pub fn set_ops_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_ops_active_organization(&organization_id)?)
    }
    /// The door (online): claims any invitation waiting for this email, then reads the member's organizations and each one's team.
    pub fn ops_door(&self) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_door()?))
    }
    /// Creates the member's organization (self-serve); they are its owner and work in it.
    pub fn ops_create_organization(&self, name: String) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_create_organization(&name)?))
    }
    /// Leaves the active organization (online; an expired member may too); its records leave this device.
    pub fn ops_leave_organization(&self) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_leave_organization()?))
    }
    /// The member's own id in the active organization (what an assignee or an author names), as the last sync read the team.
    pub fn ops_my_member_id(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.ops_my_member_id()?)
    }
    /// The active organization's team, by role then joining (offline).
    pub fn ops_team(&self) -> Result<Vec<OpsTeamMember>, Failure> {
        Ok(self.0.ops_team()?.into_iter().collect())
    }
    /// Sets a member's role, a consultant's modules and the access window together (online; owners and admins; only an owner touches an owner). The team is read again.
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
    /// Removes someone from the active organization (online; owners and admins; the last owner stays).
    pub fn ops_remove_member(&self, user_id: String) -> Result<(), Failure> {
        Ok(self.0.ops_remove_member(&user_id)?)
    }
    /// Invites an address into the active organization (online; owners and admins; `ops_invite`): any role but owner, a consultant into at least one module, the membership's window once claimed. Nothing is sent: the app hands the note ([`Core::ops_invitation_mailto`]) to the inviter's own mail. The invitation's id.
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
    /// The note that invites `email` into the active organization as `role`, as a `mailto:` for the inviter's own mail, in `lang`'s words (`fr`, else English): the organization, the role, where to sign in ([`OPS_SIGN_IN_URL`]) and with which address. Offline; Ops sends nothing.
    pub fn ops_invitation_mailto(
        &self,
        email: String,
        role: String,
        lang: String,
    ) -> Result<String, Failure> {
        Ok(self.0.ops_invitation_mailto(&email, &role, &lang)?)
    }
    /// Edits the active organization's profile (online; owners and admins; `ops_update_org`): its name, legal name, country (two letters) and default language (`en`, `fr`); `None` keeps a field. The door is read again.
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
    /// Sets the name the member goes by, which their teams see (online; their own profile; blank: none). The door is read again.
    pub fn ops_set_display_name(&self, name: String) -> Result<(), Failure> {
        Ok(self.0.ops_set_display_name(&name)?)
    }
    /// The active organization's open invitations (online; owners and admins).
    pub fn ops_invitations(&self) -> Result<Vec<OpsInvitation>, Failure> {
        Ok(self.0.ops_invitations()?.into_iter().collect())
    }
    /// Withdraws an open invitation (online; owners and admins).
    pub fn ops_withdraw_invitation(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_withdraw_invitation(&id)?)
    }
    /// Deletes any record by its kind (`company`, `contact`, `opportunity`, `activity`, `comms_draft`, `comms_log`, `task`, `plan`, `plan_step`, `workflow`, `approval`, `document`, `document_link`, `knowledge`, `entity`, `party`, `account`, `movement`, `holding`, `deal`, `commitment`, `capital_call`, `finance_decision`, `gov_record`, `gov_decision`, `officer`, `shareholder`, `filing`, `notification`) (offline, queued), by the module's delete floor. A document's version is never deleted but with its document; what the server writes is not deleted here.
    pub fn ops_delete_record(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_delete_record(&kind, &id)?)
    }
    /// Accepts the authoritative server copy for one conflicted mutable record, or the server's deletion of it.
    pub fn ops_use_server_row(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_use_server_row(&kind, &id)?)
    }
    /// Reapplies this device's conflicting mutation over the server revision read with the conflict, as a new operation. A conflicted deletion is reapplied as a deletion.
    pub fn ops_keep_local_row(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_keep_local_row(&kind, &id)?)
    }
    /// The member's notifications, newest first (offline).
    pub fn ops_notifications(&self) -> Result<Vec<OpsNotification>, Failure> {
        Ok(self
            .0
            .ops_notifications()?
            .into_iter()
            .map(ops_notification_out)
            .collect())
    }
    /// Marks a notification read (offline, queued).
    pub fn ops_mark_notification_read(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_mark_notification_read(&id)?)
    }
    /// The organization's audit trail, newest first (owners and admins; the latest 200 as the last sync read them).
    pub fn ops_audit_events(&self) -> Result<Vec<OpsAuditEvent>, Failure> {
        Ok(self.0.ops_audit_events()?.into_iter().collect())
    }
    /// Helm's proposals for this member and the organization, newest first, as the last sync read them (settled through Helm).
    pub fn ops_helm_proposals(&self) -> Result<Vec<OpsHelmProposal>, Failure> {
        Ok(self.0.ops_helm_proposals()?.into_iter().collect())
    }
    /// Home as of `now` (RFC 3339 with the member's offset; blank for this moment in UTC): the member's tasks due that day and those late, approvals they may decide, open opportunities, the records changed last, filings due within 30 days or late, unread notifications. From stored rows only, within the member's reach.
    pub fn ops_home(&self, now: String) -> Result<OpsHome, Failure> {
        Ok(ops_home_out(self.0.ops_home(&now)?))
    }
    /// Where Helm thinks on this device: `dutiva`, `device` or `own`.
    pub fn ops_helm_brain(&self) -> Result<String, Failure> {
        Ok(self.0.ops_helm_brain()?)
    }
    /// Chooses where Helm thinks on this device; never synced.
    pub fn set_ops_helm_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_ops_helm_brain(&brain)?)
    }
    /// The member's own model for Helm, if set.
    pub fn ops_helm_own_model(&self) -> Result<Option<OpsOwnModel>, Failure> {
        Ok(self.0.ops_helm_own_model()?)
    }
    /// Keeps the member's own model for Helm (its key, if typed, stays in the vault).
    pub fn set_ops_helm_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_ops_helm_own_model(&url, &model, key)?)
    }
    /// Forgets the member's own model and its key.
    pub fn clear_ops_helm_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_ops_helm_own_model()?)
    }
    /// The models an own address offers ("Find it for me").
    pub fn ops_helm_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_helm_own_probe(&url, key)?)
    }
    /// What this member's Helm is told of: role, tier and tools (online).
    pub fn ops_helm_tools(&self) -> Result<OpsHelmTools, Failure> {
        Ok(self.0.ops_helm_tools()?)
    }
    /// The member's conversations with Helm, newest first (offline).
    pub fn ops_helm_threads(&self) -> Result<Vec<OpsHelmThread>, Failure> {
        Ok(self.0.ops_helm_threads()?.into_iter().collect())
    }
    /// Reads the member's server conversations again (online).
    pub fn ops_helm_refresh_threads(&self) -> Result<Vec<OpsHelmThread>, Failure> {
        Ok(self.0.ops_helm_refresh_threads()?.into_iter().collect())
    }
    /// A conversation's messages as kept here (offline).
    pub fn ops_helm_messages(&self, thread_id: String) -> Result<Vec<OpsHelmMessage>, Failure> {
        Ok(self.0.ops_helm_messages(&thread_id)?.into_iter().collect())
    }
    /// Reads a server conversation's history again (online).
    pub fn ops_helm_history(&self, thread_id: String) -> Result<Vec<OpsHelmMessage>, Failure> {
        Ok(self.0.ops_helm_history(&thread_id)?.into_iter().collect())
    }
    /// Sends the member's words to Helm where he thinks (`dutiva` or `own`), with any files; a crisis turn goes nowhere.
    pub fn ops_helm_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<OpsAttachment>,
    ) -> Result<OpsHelmReply, Failure> {
        Ok(self
            .0
            .ops_helm_send(thread_id.as_deref(), &text, &lang, &files)?)
    }
    /// Asks Helm again for a server conversation's last answer (online).
    pub fn ops_helm_regenerate(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<OpsHelmReply, Failure> {
        Ok(self.0.ops_helm_regenerate(&thread_id, &lang)?)
    }
    /// Undoes the drafts of an assistant turn while each is as written (online); how many went back.
    pub fn ops_helm_undo(&self, thread_id: String, message_id: String) -> Result<u32, Failure> {
        Ok(self.0.ops_helm_undo(&thread_id, &message_id)?)
    }
    /// The member's rating of an assistant turn: 1, -1 (with a reason) or 0 (online).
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
    /// Renames a conversation (a server one online).
    pub fn ops_helm_rename_thread(&self, thread_id: String, title: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_rename_thread(&thread_id, &title)?)
    }
    /// Clears a conversation's messages and keeps it (a server one online).
    pub fn ops_helm_clear_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_clear_thread(&thread_id)?)
    }
    /// Deletes a conversation (a server one online; one kept here is forgotten).
    pub fn ops_helm_delete_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_delete_thread(&thread_id)?)
    }
    /// The turn for a model on this device (or the fixed reply for a crisis turn).
    pub fn ops_helm_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<OpsAttachment>,
    ) -> Result<OpsHelmTurn, Failure> {
        Ok(self
            .0
            .ops_helm_local_turn(thread_id.as_deref(), &text, &lang, &files)?)
    }
    /// Files a reply from this device's model in the conversation kept here.
    pub fn ops_helm_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<OpsHelmReply, Failure> {
        Ok(self
            .0
            .ops_helm_local_answer(thread_id.as_deref(), &text, &reply, &file_names)?)
    }
    /// The proposals waiting for a person, newest first (offline).
    pub fn ops_helm_inbox(&self) -> Result<Vec<OpsHelmProposal>, Failure> {
        Ok(self.0.ops_helm_inbox()?.into_iter().collect())
    }
    /// Confirms one of Helm's proposals (online): the server runs it under the confirmer's session.
    pub fn ops_helm_confirm(&self, proposal_id: String) -> Result<OpsHelmSettled, Failure> {
        Ok(self.0.ops_helm_confirm(&proposal_id)?)
    }
    /// Dismisses one of Helm's proposals (online); nothing runs.
    pub fn ops_helm_dismiss(&self, proposal_id: String) -> Result<OpsHelmSettled, Failure> {
        Ok(self.0.ops_helm_dismiss(&proposal_id)?)
    }
    /// A comms draft from what it is for (online), handed to the member's own mail; nothing transmits.
    pub fn ops_helm_draft_comms(
        &self,
        purpose: String,
        contact_id: Option<String>,
        to_address: Option<String>,
        channel: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        Ok(self.0.ops_helm_draft_comms(
            &purpose,
            contact_id.as_deref(),
            to_address.as_deref(),
            channel.as_deref(),
            &lang,
        )?)
    }
    /// A document draft from its title and a brief (online).
    pub fn ops_helm_draft_document(
        &self,
        title: String,
        brief: String,
        document_kind: Option<String>,
        folder_path: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        Ok(self.0.ops_helm_draft_document(
            &title,
            &brief,
            document_kind.as_deref(),
            folder_path.as_deref(),
            &lang,
        )?)
    }
    /// A proposed plan with its steps from a goal (online).
    pub fn ops_helm_draft_plan(
        &self,
        goal: String,
        title: Option<String>,
        lang: String,
    ) -> Result<OpsHelmDraft, Failure> {
        Ok(self.0.ops_helm_draft_plan(&goal, title.as_deref(), &lang)?)
    }
    /// Up to three memories Helm proposes from a conversation (online); drafts until kept.
    pub fn ops_helm_review_memories(
        &self,
        thread_id: String,
        lang: String,
    ) -> Result<Vec<OpsHelmMemory>, Failure> {
        Ok(self
            .0
            .ops_helm_review_memories(&thread_id, &lang)?
            .into_iter()
            .collect())
    }
    /// Keeps a memory Helm proposed (online).
    pub fn ops_helm_keep_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_keep_memory(&id)?)
    }
    /// Forgets a memory Helm proposed (online).
    pub fn ops_helm_forget_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_helm_forget_memory(&id)?)
    }
    /// The organization's or a module's summary: the server's counts, worded (online).
    pub fn ops_helm_summary(&self, scope: String, lang: String) -> Result<OpsHelmSummary, Failure> {
        Ok(self.0.ops_helm_summary(&scope, &lang)?)
    }
    /// Closes the active organization (its owner, typing its name; online): purged in 30 days unless cancelled.
    pub fn ops_close_organization(&self, confirm_name: String) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_close_organization(&confirm_name)?))
    }
    /// Takes back the active organization's closing (an owner, before its purge; online).
    pub fn ops_cancel_close_organization(&self) -> Result<OpsDoor, Failure> {
        Ok(ops_door_out(self.0.ops_cancel_close_organization()?))
    }
    /// Deletes the member's Ops account (online), then forgets this device's copy; the organizations it leaves closing.
    pub fn ops_delete_account(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_delete_account()?)
    }
    /// The member's organizations that keep their account (offline): those they alone own while others still belong, open ones only, as the door last read each team. After a `last_owner` refusal the door has just been read again, so these are the ones the server named.
    pub fn ops_delete_account_blockers(&self) -> Result<Vec<OpsMembership>, Failure> {
        Ok(self
            .0
            .ops_delete_account_blockers()?
            .into_iter()
            .map(ops_membership_out)
            .collect())
    }
    /// Every kind of record the organization keeps (the team aside), with its table, the modules that reach it, whether a document may be linked to it or an approval asked of it, and what this member may do with it (offline). The app asks this instead of keeping a list.
    pub fn ops_record_kinds(&self) -> Result<Vec<OpsRecordKind>, Failure> {
        Ok(self.0.ops_record_kinds()?.into_iter().collect())
    }
    /// The stored records of a table the member reaches, each with what a person would call it, by that title (offline): what a link or an approval offers. A merged contact is left out.
    pub fn ops_records_of(&self, table: String) -> Result<Vec<OpsRecordRef>, Failure> {
        Ok(self.0.ops_records_of(&table)?.into_iter().collect())
    }
    /// What a person would call a stored record of `table`, if it is here and the member reaches it (offline): an approval's subject, a link.
    pub fn ops_record_title(&self, table: String, id: String) -> Result<Option<String>, Failure> {
        Ok(self.0.ops_record_title(&table, &id)?)
    }
    /// Everything the member reaches in the active organization, from the device's copy as of the last sync and what waits to be sent, as one JSON document (offline): the organization's profile, the member, the team, each module's records by table (money as exact decimal text beside its currency, dates as stored), their notifications, and the trail for owners and admins. No other organization's rows, no key or token. The trail's `export` row goes on the next sync. `lang` (`fr`, else English) words the note.
    pub fn ops_export(&self, lang: String) -> Result<String, Failure> {
        Ok(self.0.ops_export(&lang)?)
    }
    /// Each table the member reaches that holds a record, as one CSV file (`crm_companies.csv`; offline; RFC 4180, a header of every column, `id` first; a list or an object as its JSON): the same rows as [`Core::ops_export`], one export for the trail.
    pub fn ops_export_csv(&self) -> Result<Vec<OpsExportFile>, Failure> {
        Ok(self.0.ops_export_csv()?.into_iter().collect())
    }
    /// The organization's companies, by name (offline).
    pub fn ops_companies(&self) -> Result<Vec<OpsCompany>, Failure> {
        Ok(self
            .0
            .ops_companies()?
            .into_iter()
            .map(ops_company_out)
            .collect())
    }
    /// Saves a company (offline, queued).
    pub fn ops_save_company(&self, c: OpsCompany) -> Result<String, Failure> {
        Ok(self.0.ops_save_company(&ops_company_in(c))?)
    }
    /// The organization's contacts, by name (offline); merged ones are kept as history, not listed.
    pub fn ops_contacts(&self) -> Result<Vec<OpsContact>, Failure> {
        Ok(self
            .0
            .ops_contacts()?
            .into_iter()
            .map(ops_contact_out)
            .collect())
    }
    /// Saves a contact (offline, queued); its dedupe key is made here and another unmerged contact with the same one is refused.
    pub fn ops_save_contact(&self, c: OpsContact) -> Result<String, Failure> {
        Ok(self.0.ops_save_contact(&ops_contact_in(c))?)
    }
    /// Merges a contact into another (offline, queued): `from` points at `into` and its activities move there. Nothing is deleted.
    pub fn ops_merge_contact(&self, from: String, into: String) -> Result<(), Failure> {
        Ok(self.0.ops_merge_contact(&from, &into)?)
    }
    /// The organization's opportunities, newest first (offline).
    pub fn ops_opportunities(&self) -> Result<Vec<OpsOpportunity>, Failure> {
        Ok(self
            .0
            .ops_opportunities()?
            .into_iter()
            .map(ops_opportunity_out)
            .collect())
    }
    /// Saves an opportunity (offline, queued). Its stage moves among `lead`, `qualified` and `proposal`, then to `won` or `lost`, which stay; `closed_at` is stamped on closing; a reason only when lost.
    pub fn ops_save_opportunity(&self, o: OpsOpportunity) -> Result<String, Failure> {
        Ok(self.0.ops_save_opportunity(&ops_opportunity_in(o))?)
    }
    /// The organization's activities, latest first (offline).
    pub fn ops_activities(&self) -> Result<Vec<OpsActivity>, Failure> {
        Ok(self
            .0
            .ops_activities()?
            .into_iter()
            .map(ops_activity_out)
            .collect())
    }
    /// Logs an activity (offline, queued); its links must be stored here.
    pub fn ops_save_activity(&self, a: OpsActivity) -> Result<String, Failure> {
        Ok(self.0.ops_save_activity(&ops_activity_in(a))?)
    }
    /// The organization's comms drafts, newest first (offline).
    pub fn ops_comms_drafts(&self) -> Result<Vec<OpsCommsDraft>, Failure> {
        Ok(self
            .0
            .ops_comms_drafts()?
            .into_iter()
            .map(ops_comms_draft_out)
            .collect())
    }
    /// Saves a comms draft (offline, queued): `draft ⇄ approved`, or `dismissed`. A recorded or dismissed draft is final; `sent_recorded` comes only from [`Core::ops_record_comms_sent`].
    pub fn ops_save_comms_draft(&self, d: OpsCommsDraft) -> Result<String, Failure> {
        Ok(self.0.ops_save_comms_draft(&ops_comms_draft_in(d))?)
    }
    /// The `mailto:` that hands a draft to the member's own mail, to its `to_address` (blank: the person picks), in `lang`'s words (the other language's when those are blank). Ops never sends.
    pub fn ops_comms_mailto(&self, id: String, lang: String) -> Result<String, Failure> {
        Ok(self.0.ops_comms_mailto(&id, &lang)?)
    }
    /// Records that a draft went out, as the member attests (now, or the time given): `sent_recorded`, final.
    pub fn ops_record_comms_sent(&self, id: String, at: Option<String>) -> Result<(), Failure> {
        Ok(self.0.ops_record_comms_sent(&id, at.as_deref())?)
    }
    /// The organization's comms log, latest first (offline).
    pub fn ops_comms_log(&self) -> Result<Vec<OpsCommsLog>, Failure> {
        Ok(self
            .0
            .ops_comms_log()?
            .into_iter()
            .map(ops_comms_log_out)
            .collect())
    }
    /// Logs a correspondence (offline, queued).
    pub fn ops_save_comms_log(&self, l: OpsCommsLog) -> Result<String, Failure> {
        Ok(self.0.ops_save_comms_log(&ops_comms_log_in(l))?)
    }
    /// The tasks, with `overdue` as of now (offline): open ones by due date, then the closed.
    pub fn ops_tasks(&self) -> Result<Vec<OpsTask>, Failure> {
        Ok(self.0.ops_tasks()?.into_iter().map(ops_task_out).collect())
    }
    /// Saves a task (offline, queued). A new one is open, in progress or blocked; done and cancelled are final.
    pub fn ops_save_task(&self, t: OpsTask) -> Result<String, Failure> {
        Ok(self.0.ops_save_task(&ops_task_in(t))?)
    }
    /// Moves a task to another status (offline, queued), as a save would.
    pub fn ops_set_task_status(&self, id: String, status: String) -> Result<(), Failure> {
        Ok(self.0.ops_set_task_status(&id, &status)?)
    }
    /// The plans, newest first (offline).
    pub fn ops_plans(&self) -> Result<Vec<OpsPlan>, Failure> {
        Ok(self.0.ops_plans()?.into_iter().map(ops_plan_out).collect())
    }
    /// Saves a plan (offline, queued): `draft ⇄ proposed`, `active → completed`, anything but archived to `archived`. Activating is [`Core::ops_activate_plan`].
    pub fn ops_save_plan(&self, p: OpsPlan) -> Result<String, Failure> {
        Ok(self.0.ops_save_plan(&ops_plan_in(p))?)
    }
    /// Activates a draft or proposed plan starting on `start` (`YYYY-MM-DD`): each step becomes a task, due `offset_days` after the start, assigned to its default, sourced to the step. Its id.
    pub fn ops_activate_plan(&self, id: String, start: String) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_activate_plan(&id, &start)?)
    }
    /// A plan's steps, in order (offline).
    pub fn ops_plan_steps(&self, plan_id: String) -> Result<Vec<OpsPlanStep>, Failure> {
        Ok(self
            .0
            .ops_plan_steps(&plan_id)?
            .into_iter()
            .map(ops_plan_step_out)
            .collect())
    }
    /// Saves a plan's step (offline, queued); a new one at position 0 goes after the last. Two steps never share a place.
    pub fn ops_save_plan_step(&self, s: OpsPlanStep) -> Result<String, Failure> {
        Ok(self.0.ops_save_plan_step(&ops_plan_step_in(s))?)
    }
    /// Moves a step to `position` (from 1; past the end is the end) and renumbers its plan 1, 2, 3… (offline, queued).
    pub fn ops_move_plan_step(&self, id: String, position: u32) -> Result<(), Failure> {
        Ok(self.0.ops_move_plan_step(&id, position)?)
    }
    /// The workflows, by title (offline).
    pub fn ops_workflows(&self) -> Result<Vec<OpsWorkflow>, Failure> {
        Ok(self
            .0
            .ops_workflows()?
            .into_iter()
            .map(ops_workflow_out)
            .collect())
    }
    /// Saves a workflow (offline, queued): its steps in order, its recurrence, whether it fires.
    pub fn ops_save_workflow(&self, w: OpsWorkflow) -> Result<String, Failure> {
        Ok(self.0.ops_save_workflow(&ops_workflow_in(w))?)
    }
    /// The workflows' latest runs, newest first, as the server wrote them.
    pub fn ops_workflow_runs(&self) -> Result<Vec<OpsWorkflowRun>, Failure> {
        Ok(self.0.ops_workflow_runs()?.into_iter().collect())
    }
    /// Fires an active workflow by hand (online; Work's write; `ops_start_workflow`), about one linkable record or none: what waits is sent first, then the server writes the run and an open task per step, sourced to the run, which are read back. The run's id.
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
    /// The approvals, pending first, then newest (offline).
    pub fn ops_approvals(&self) -> Result<Vec<OpsApproval>, Failure> {
        Ok(self
            .0
            .ops_approvals()?
            .into_iter()
            .map(ops_approval_out)
            .collect())
    }
    /// Asks for an approval of a record (offline, queued): pending, the member its requester. A subject the member reaches must be stored here. Its id.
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
    /// Decides a pending approval, once (offline, queued): a manager or above who isn't its requester; stamped with who and when.
    pub fn ops_decide_approval(
        &self,
        id: String,
        approve: bool,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self.0.ops_decide_approval(&id, approve, &note)?)
    }
    /// The documents, the latest changed first (offline).
    pub fn ops_documents(&self) -> Result<Vec<OpsDocument>, Failure> {
        Ok(self
            .0
            .ops_documents()?
            .into_iter()
            .map(ops_document_out)
            .collect())
    }
    /// Saves a document's details (offline, queued); its versions come from [`Core::ops_add_document_version`].
    pub fn ops_save_document(&self, d: OpsDocument) -> Result<String, Failure> {
        Ok(self.0.ops_save_document(&ops_document_in(d))?)
    }
    /// A document's versions, by number (offline).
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
    /// Adds a version to a document (offline, queued): numbered after the last, at `storage_path` (blank: the organization's place for it), its text kept with it (at most 1 MiB) and its hash computed here; it becomes the document's current version. Its id.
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
    /// Other documents with the same content as this one (a warning; never merged).
    pub fn ops_document_duplicates(&self, id: String) -> Result<Vec<String>, Failure> {
        Ok(self.0.ops_document_duplicates(&id)?)
    }
    /// The links from documents to records (offline).
    pub fn ops_document_links(&self) -> Result<Vec<OpsDocumentLink>, Failure> {
        Ok(self
            .0
            .ops_document_links()?
            .into_iter()
            .map(ops_document_link_out)
            .collect())
    }
    /// The documents linked to a record (offline): records surface their documents by link.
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
    /// Links a document to a record (offline, queued), once.
    pub fn ops_save_document_link(&self, l: OpsDocumentLink) -> Result<String, Failure> {
        Ok(self.0.ops_save_document_link(&ops_document_link_in(l))?)
    }
    /// The knowledge entries, by title (offline).
    pub fn ops_knowledge(&self) -> Result<Vec<OpsKnowledgeEntry>, Failure> {
        Ok(self
            .0
            .ops_knowledge()?
            .into_iter()
            .map(ops_knowledge_entry_out)
            .collect())
    }
    /// Saves a knowledge entry (offline, queued); nothing returns to draft.
    pub fn ops_save_knowledge(&self, k: OpsKnowledgeEntry) -> Result<String, Failure> {
        Ok(self.0.ops_save_knowledge(&ops_knowledge_entry_in(k))?)
    }
    /// Marks a knowledge entry reviewed now (offline, queued).
    pub fn ops_mark_knowledge_reviewed(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_mark_knowledge_reviewed(&id)?)
    }
    /// The entities, by legal name (offline).
    pub fn ops_entities(&self) -> Result<Vec<OpsEntity>, Failure> {
        Ok(self
            .0
            .ops_entities()?
            .into_iter()
            .map(ops_entity_out)
            .collect())
    }
    /// Saves an entity (offline, queued); its parent never makes a cycle.
    pub fn ops_save_entity(&self, e: OpsEntity) -> Result<String, Failure> {
        Ok(self.0.ops_save_entity(&ops_entity_in(e))?)
    }
    /// The parties, by name (offline).
    pub fn ops_parties(&self) -> Result<Vec<OpsParty>, Failure> {
        Ok(self
            .0
            .ops_parties()?
            .into_iter()
            .map(ops_party_out)
            .collect())
    }
    /// Saves a party (offline, queued). Its CRM company, when the member reaches relationships, must be stored here.
    pub fn ops_save_party(&self, p: OpsParty) -> Result<String, Failure> {
        Ok(self.0.ops_save_party(&ops_party_in(p))?)
    }
    /// The accounts, by name (offline).
    pub fn ops_accounts(&self) -> Result<Vec<OpsAccount>, Failure> {
        Ok(self
            .0
            .ops_accounts()?
            .into_iter()
            .map(ops_account_out)
            .collect())
    }
    /// Saves an account (offline, queued); its currency is fixed once it has movements.
    pub fn ops_save_account(&self, a: OpsAccount) -> Result<String, Failure> {
        Ok(self.0.ops_save_account(&ops_account_in(a))?)
    }
    /// The movements, latest booked first (offline).
    pub fn ops_movements(&self) -> Result<Vec<OpsMovement>, Failure> {
        Ok(self
            .0
            .ops_movements()?
            .into_iter()
            .map(ops_movement_out)
            .collect())
    }
    /// Books a movement (offline, queued): signed, never zero, in its account's currency.
    pub fn ops_save_movement(&self, m: OpsMovement) -> Result<String, Failure> {
        Ok(self.0.ops_save_movement(&ops_movement_in(m))?)
    }
    /// An account's balance: the exact sum of its stored movements, in its currency (offline). A record, not a ledger: what was booked here.
    pub fn ops_account_balance(&self, account_id: String) -> Result<String, Failure> {
        Ok(self.0.ops_account_balance(&account_id)?)
    }
    /// Every account's balance at once (offline): the exact sum of each one's stored movements, in its currency, for each account the member reaches.
    pub fn ops_account_balances(&self) -> Result<Vec<OpsAccountBalance>, Failure> {
        Ok(self.0.ops_account_balances()?.into_iter().collect())
    }
    /// The holdings (offline).
    pub fn ops_holdings(&self) -> Result<Vec<OpsHolding>, Failure> {
        Ok(self
            .0
            .ops_holdings()?
            .into_iter()
            .map(ops_holding_out)
            .collect())
    }
    /// Saves a holding (offline, queued); its position's amounts exact.
    pub fn ops_save_holding(&self, h: OpsHolding) -> Result<String, Failure> {
        Ok(self.0.ops_save_holding(&ops_holding_in(h))?)
    }
    /// The deals, newest first (offline).
    pub fn ops_deals(&self) -> Result<Vec<OpsDeal>, Failure> {
        Ok(self.0.ops_deals()?.into_iter().map(ops_deal_out).collect())
    }
    /// Saves a deal (offline, queued): its stage moves among the open ones or to `closed` or `passed`, which stay.
    pub fn ops_save_deal(&self, d: OpsDeal) -> Result<String, Failure> {
        Ok(self.0.ops_save_deal(&ops_deal_in(d))?)
    }
    /// The commitments, each with `called` the exact sum of its received calls (offline).
    pub fn ops_commitments(&self) -> Result<Vec<OpsCommitment>, Failure> {
        Ok(self
            .0
            .ops_commitments()?
            .into_iter()
            .map(ops_commitment_out)
            .collect())
    }
    /// Saves a commitment (offline, queued). `called` is never sent; the commitment can't drop below what has been received, nor change currency once called.
    pub fn ops_save_commitment(&self, c: OpsCommitment) -> Result<String, Failure> {
        Ok(self.0.ops_save_commitment(&ops_commitment_in(c))?)
    }
    /// The capital calls, by due day (offline).
    pub fn ops_capital_calls(&self) -> Result<Vec<OpsCapitalCall>, Failure> {
        Ok(self
            .0
            .ops_capital_calls()?
            .into_iter()
            .map(ops_capital_call_out)
            .collect())
    }
    /// Saves a capital call (offline, queued) in its commitment's currency; received, it is dated and counts toward `called`, which may not pass `committed`.
    pub fn ops_save_capital_call(&self, c: OpsCapitalCall) -> Result<String, Failure> {
        Ok(self.0.ops_save_capital_call(&ops_capital_call_in(c))?)
    }
    /// The decision journal, latest first (offline).
    pub fn ops_finance_decisions(&self) -> Result<Vec<OpsFinanceDecision>, Failure> {
        Ok(self
            .0
            .ops_finance_decisions()?
            .into_iter()
            .map(ops_finance_decision_out)
            .collect())
    }
    /// Writes a decision journal entry (offline, queued), in the member's own words.
    pub fn ops_save_finance_decision(&self, d: OpsFinanceDecision) -> Result<String, Failure> {
        Ok(self
            .0
            .ops_save_finance_decision(&ops_finance_decision_in(d))?)
    }
    /// The minute book, latest first (offline).
    pub fn ops_gov_records(&self) -> Result<Vec<OpsGovRecord>, Failure> {
        Ok(self
            .0
            .ops_gov_records()?
            .into_iter()
            .map(ops_gov_record_out)
            .collect())
    }
    /// Saves a minute-book record (offline, queued): `draft → final → archived`; a final one never returns to draft.
    pub fn ops_save_gov_record(&self, r: OpsGovRecord) -> Result<String, Failure> {
        Ok(self.0.ops_save_gov_record(&ops_gov_record_in(r))?)
    }
    /// The governance decisions, latest first (offline).
    pub fn ops_gov_decisions(&self) -> Result<Vec<OpsGovDecision>, Failure> {
        Ok(self
            .0
            .ops_gov_decisions()?
            .into_iter()
            .map(ops_gov_decision_out)
            .collect())
    }
    /// Saves a governance decision (offline, queued).
    pub fn ops_save_gov_decision(&self, d: OpsGovDecision) -> Result<String, Failure> {
        Ok(self.0.ops_save_gov_decision(&ops_gov_decision_in(d))?)
    }
    /// The directors and officers (offline): serving ones first.
    pub fn ops_officers(&self) -> Result<Vec<OpsOfficer>, Failure> {
        Ok(self
            .0
            .ops_officers()?
            .into_iter()
            .map(ops_officer_out)
            .collect())
    }
    /// Saves a director or officer (offline, queued); a resignation is not before the appointment.
    pub fn ops_save_officer(&self, o: OpsOfficer) -> Result<String, Failure> {
        Ok(self.0.ops_save_officer(&ops_officer_in(o))?)
    }
    /// The shareholders, largest holding first (offline).
    pub fn ops_shareholders(&self) -> Result<Vec<OpsShareholder>, Failure> {
        Ok(self
            .0
            .ops_shareholders()?
            .into_iter()
            .map(ops_shareholder_out)
            .collect())
    }
    /// Saves a shareholding (offline, queued); the count is exact.
    pub fn ops_save_shareholder(&self, h: OpsShareholder) -> Result<String, Failure> {
        Ok(self.0.ops_save_shareholder(&ops_shareholder_in(h))?)
    }
    /// The filings, by due day (offline).
    pub fn ops_filings(&self) -> Result<Vec<OpsFiling>, Failure> {
        Ok(self
            .0
            .ops_filings()?
            .into_iter()
            .map(ops_filing_out)
            .collect())
    }
    /// Saves a filing (offline, queued). A new one is `upcoming` (blank) or `filed` (on `filed_at`, today when blank); a held one keeps its status, which only the sweep moves by date ([`Core::ops_mark_filing_filed`] records it filed, [`Core::ops_unfile_filing`] takes that back); a filed one is edited only once taken back.
    pub fn ops_save_filing(&self, f: OpsFiling) -> Result<String, Failure> {
        Ok(self.0.ops_save_filing(&ops_filing_in(f))?)
    }
    /// Takes back a filing's filed mark (offline, queued): `upcoming` again, its filed day cleared; the sweep re-dates it on its next pass.
    pub fn ops_unfile_filing(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.ops_unfile_filing(&id)?)
    }
    /// Records a filing filed, on `on` (today when blank): a member's record that it was filed, not a certification. Final.
    pub fn ops_mark_filing_filed(&self, id: String, on: Option<String>) -> Result<(), Failure> {
        Ok(self.0.ops_mark_filing_filed(&id, on.as_deref())?)
    }
    /// (only the kinds it lowers).
    pub fn ops_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.ops_agent_ceiling()?)
    }
    /// (`unknown_kind`, `unknown_level`); the product's `not_allowed`.
    pub fn ops_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.ops_set_agent_ceiling(&caps)?)
    }
}

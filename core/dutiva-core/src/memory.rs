//! The memory record on the device: what the member keeps for themselves
//! and lets the assistant read. Spec: `docs/specs/memory-record.md`.
//!
//! The rules live here, not in the apps:
//! - the model proposes, the member confirms: a draft never reaches the
//!   assistant's context;
//! - consent is a column on the row, changed only by its own call;
//! - a delete erases the content at once and leaves a tombstone until the
//!   server has it, so the deletion reaches every device;
//! - a device-only memory never leaves the device;
//! - a memory crosses to another Dutiva app only when the member carries
//!   it, one at a time, as plain text (ADR-0002): only a confirmed memory
//!   that is not kept on this device only can be sent ([`crate::Core::carry_text`]),
//!   and what arrives is kept only by the receiving app's own
//!   confirmation, as `imported`, with no provenance and no assistant
//!   consent ([`crate::Core::keep_carried`]).
//!
//! Every change to a synced memory is queued in `memory_outbox` and sent in
//! order by [`crate::Core::sync`]; the server's changes come back through a
//! cursor and are merged here.

use rusqlite::{OptionalExtension, Transaction, params};
use serde::{Deserialize, Deserializer};
use serde_json::{Map, Value, json};
use time::format_description::well_known::Rfc3339;
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::store::Store;

/// The kinds a memory can be (spec section 2).
pub const KINDS: [&str; 7] = [
    "fact",
    "preference",
    "goal",
    "plan",
    "philosophy",
    "pattern",
    "event",
];

/// The longest memory, in characters.
const MAX_TEXT: usize = 4000;
/// The longest subject kind or reference, in characters.
const MAX_SUBJECT: usize = 64;
/// A memory confirmed as still true is asked about again after this long.
const REVIEW_AGAIN: Duration = Duration::days(90);
/// Kinds that go stale: confirmed without a review date, they are asked
/// about after [`REVIEW_AGAIN`] (spec, answered question 3).
const REVIEWED_KINDS: &[&str] = &["plan", "goal"];

/// The review date a confirmed memory gets when the member set none.
fn default_review(kind: Option<&str>, confirmed: OffsetDateTime) -> Option<String> {
    kind.filter(|k| REVIEWED_KINDS.contains(k))
        .map(|_| stamp(confirmed + REVIEW_AGAIN))
}
/// Changes pulled per request.
pub(crate) const PAGE: u32 = 500;

const CURSOR_SEQ: &str = "memory_cursor_seq";
const CONSENT_EPOCH: &str = "memory_consent_epoch";

/// One memory as a screen shows it. Tombstones are never shown.
// The flags are the record's own fields, each shown on its own.
#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize)]
pub struct MemoryView {
    /// Made by the device that created it.
    pub id: String,
    /// One of [`KINDS`].
    pub kind: String,
    /// What it is about, when it is about one thing (`symbol`, `goal`…).
    pub subject_kind: Option<String>,
    /// The thing itself (`AAPL`, a goal's id).
    pub subject_ref: Option<String>,
    /// The memory.
    pub text: String,
    /// `member_entered`, `model_proposed` or `imported`.
    pub source: String,
    /// Kept on this device only; never synced.
    pub device_only: bool,
    /// The member lets the assistant read it.
    pub assistant_may_read: bool,
    /// False for a draft the model proposed: the member has not confirmed it.
    pub confirmed: bool,
    /// When to ask again whether it is still true (RFC 3339).
    pub review_at: Option<String>,
    /// When it lapses (RFC 3339).
    pub expires_at: Option<String>,
    /// When it was first written (RFC 3339).
    pub created_at: String,
    /// A change to it has not reached the server yet.
    pub pending_sync: bool,
    /// `synced`, `pending`, `rejected` or `held` (a legacy operation that
    /// needs explicit reconciliation rather than automatic reauthorization).
    pub sync_state: String,
}

pub use dutiva_types::memory::NewMemory;

/// A queued change, as the sync engine sends it.
///
/// Positive authorization operations carry the server's account epoch and
/// memory revision observed when the member chose them. Withdrawal,
/// deletion and account revocation reduce access and need no positive
/// version, but every operation still carries its durable identity.
#[derive(Debug, Clone, PartialEq)]
pub enum MemoryOp {
    /// Insert the memory.
    Create {
        /// The memory.
        id: String,
        /// The fields the versioned create accepts.
        fields: Value,
        /// Durable idempotency identity.
        operation_id: String,
        /// The account consent epoch the device observed.
        expected_epoch: i64,
        /// Whether the member explicitly allowed assistant access.
        allow: bool,
    },
    /// Set only these fields.
    Patch {
        /// The memory.
        id: String,
        /// The changed fields.
        fields: Value,
        /// Durable idempotency identity.
        operation_id: String,
    },
    /// Confirm a draft, with or without consent.
    Confirm {
        /// The memory.
        id: String,
        /// Durable idempotency identity.
        operation_id: String,
        /// The account consent epoch the device observed.
        expected_epoch: i64,
        /// The memory revision this confirmation chains from.
        expected_revision: i64,
        /// Whether the member explicitly allowed assistant access.
        allow: bool,
    },
    /// Let the assistant read it, or stop it.
    Consent {
        /// The memory.
        id: String,
        /// Durable idempotency identity.
        operation_id: String,
        /// The account consent epoch the device observed.
        expected_epoch: i64,
        /// Present for a positive grant; withdrawal needs no version.
        expected_revision: Option<i64>,
        /// Allow or withdraw.
        allow: bool,
    },
    /// Make it a tombstone.
    Delete {
        /// The memory.
        id: String,
        /// Durable idempotency identity.
        operation_id: String,
    },
    /// Withdraw assistant access across the account in one server operation.
    RevokeAll {
        /// Durable idempotency identity.
        operation_id: String,
        /// Account epoch observed before the withdrawal; a successful
        /// receipt must be newer, or it is no proof the server withdrew.
        expected_epoch: i64,
    },
}

impl MemoryOp {
    /// The memory the op is about. Account-wide operations use a stable
    /// outbox-only key; they are never looked up as memory rows.
    #[must_use]
    pub fn id(&self) -> &str {
        match self {
            Self::Create { id, .. }
            | Self::Patch { id, .. }
            | Self::Confirm { id, .. }
            | Self::Consent { id, .. }
            | Self::Delete { id, .. } => id,
            Self::RevokeAll { .. } => "account",
        }
    }

    /// The durable operation identity sent to the server.
    #[must_use]
    pub fn operation_id(&self) -> &str {
        match self {
            Self::Create { operation_id, .. }
            | Self::Patch { operation_id, .. }
            | Self::Confirm { operation_id, .. }
            | Self::Consent { operation_id, .. }
            | Self::Delete { operation_id, .. }
            | Self::RevokeAll { operation_id, .. } => operation_id,
        }
    }

    fn name(&self) -> &'static str {
        match self {
            Self::Create { .. } => "create",
            Self::Patch { .. } => "patch",
            Self::Confirm { .. } => "confirm",
            Self::Consent { .. } => "consent",
            Self::Delete { .. } => "delete",
            Self::RevokeAll { .. } => "revoke_all",
        }
    }

    fn payload(&self) -> Value {
        match self {
            Self::Create { fields, allow, .. } => json!({ "fields": fields, "allow": allow }),
            Self::Patch { fields, .. } => fields.clone(),
            Self::Consent { allow, .. } | Self::Confirm { allow, .. } => {
                json!({ "allow": allow })
            }
            Self::Delete { .. } | Self::RevokeAll { .. } => json!({}),
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn from_row(
        id: String,
        op: &str,
        payload: &str,
        operation_id: String,
        expected_epoch: Option<i64>,
        expected_revision: Option<i64>,
    ) -> Result<Self> {
        let payload: Value =
            serde_json::from_str(payload).map_err(|_| CoreError::Store("bad_memory_op".into()))?;
        let missing_version = || CoreError::Store("bad_memory_op".into());
        Ok(match op {
            "create" => Self::Create {
                id,
                fields: payload
                    .get("fields")
                    .cloned()
                    .unwrap_or_else(|| payload.clone()),
                operation_id,
                expected_epoch: expected_epoch.ok_or_else(missing_version)?,
                allow: payload["allow"].as_bool().unwrap_or(false),
            },
            "patch" => Self::Patch {
                id,
                fields: payload,
                operation_id,
            },
            "confirm" => Self::Confirm {
                id,
                operation_id,
                expected_epoch: expected_epoch.ok_or_else(missing_version)?,
                expected_revision: expected_revision.ok_or_else(missing_version)?,
                allow: payload["allow"].as_bool().unwrap_or(false),
            },
            "consent" => {
                let allow = payload["allow"].as_bool().unwrap_or(false);
                Self::Consent {
                    id,
                    operation_id,
                    // A withdrawal reduces access and needs no positive
                    // authorization version. Legacy migrations carry none.
                    expected_epoch: if allow {
                        expected_epoch.ok_or_else(missing_version)?
                    } else {
                        expected_epoch.unwrap_or(0)
                    },
                    expected_revision,
                    allow,
                }
            }
            "delete" => Self::Delete { id, operation_id },
            "revoke_all" => Self::RevokeAll {
                operation_id,
                expected_epoch: expected_epoch.unwrap_or(0),
            },
            _ => return Err(CoreError::Store("bad_memory_op".into())),
        })
    }
}

/// A queued op with its place in the queue.
#[derive(Debug, Clone, PartialEq)]
pub struct PendingMemoryOp {
    /// Queue position.
    pub seq: i64,
    /// What to send.
    pub op: MemoryOp,
}

/// A memory row as the server's change feed returns it, tombstones included.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
pub struct ServerMemory {
    /// The memory.
    pub id: String,
    /// Null on a tombstone.
    pub kind: Option<String>,
    /// What it is about.
    pub subject_kind: Option<String>,
    /// The thing itself.
    pub subject_ref: Option<String>,
    /// Null on a tombstone.
    pub text: Option<String>,
    /// Who wrote it.
    pub source: String,
    /// Where it came from.
    #[serde(default = "empty_array")]
    pub provenance: Value,
    /// Consent, if given.
    pub assistant_consent_at: Option<String>,
    /// Confirmation, if given.
    pub confirmed_at: Option<String>,
    /// Review date.
    pub review_at: Option<String>,
    /// Expiry.
    pub expires_at: Option<String>,
    /// First written.
    pub created_at: String,
    /// The server's clock: the cursor.
    pub updated_at: String,
    /// Set on a tombstone.
    pub deleted_at: Option<String>,
    /// The server's monotonic consent revision for this memory.
    #[serde(default, deserialize_with = "de_i64_wire")]
    pub consent_revision: i64,
    /// The server's monotonic position in the account change feed.
    #[serde(default, deserialize_with = "de_i64_wire")]
    pub change_seq: i64,
}

fn de_i64_wire<'de, D>(deserializer: D) -> std::result::Result<i64, D::Error>
where
    D: Deserializer<'de>,
{
    match Value::deserialize(deserializer)? {
        Value::Number(n) => n
            .as_i64()
            .ok_or_else(|| serde::de::Error::custom("bad_version")),
        Value::String(s) => s
            .parse()
            .map_err(|_| serde::de::Error::custom("bad_version")),
        _ => Err(serde::de::Error::custom("bad_version")),
    }
}

/// One page of server memory changes plus the account consent epoch the
/// backend reported for this pull.
#[derive(Debug, Clone, PartialEq)]
pub struct MemoryPull {
    /// Product-local account consent epoch.
    pub epoch: i64,
    /// Rows after the cursor, tombstones included.
    pub rows: Vec<ServerMemory>,
}

/// The authorization state returned with an operation receipt.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
pub struct MemoryReceiptState {
    /// Account consent epoch.
    #[serde(deserialize_with = "de_i64_wire")]
    pub epoch: i64,
    /// Row consent revision.
    #[serde(deserialize_with = "de_i64_wire")]
    pub revision: i64,
    /// Server confirmation state.
    pub confirmed: bool,
    /// Server assistant consent state.
    pub consent: bool,
    /// Server tombstone state.
    pub deleted: bool,
    /// Position in the account change feed.
    #[serde(deserialize_with = "de_i64_wire")]
    pub change_seq: i64,
}

/// The server's atomic answer to a versioned memory operation.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
pub struct MemoryReceipt {
    /// Durable operation identity.
    pub operation_id: String,
    /// The memory, absent for an account-wide withdrawal.
    pub memory_id: Option<String>,
    /// `ok`, `already_confirmed`, `stale`, `denied`, `not_found` or
    /// `key_conflict`.
    pub result: String,
    /// Account consent epoch after the operation.
    #[serde(deserialize_with = "de_i64_wire")]
    pub epoch: i64,
    /// The row snapshot when one exists.
    pub state: Option<MemoryReceiptState>,
}

fn empty_array() -> Value {
    Value::Array(Vec::new())
}

// ── validation ───────────────────────────────────────────────────────────

fn check_text(text: &str) -> Result<String> {
    let t = text.trim();
    if t.is_empty() || t.chars().count() > MAX_TEXT {
        return Err(CoreError::InvalidMemory);
    }
    Ok(t.to_owned())
}

/// Text shared into the app (the share sheet takes text from any app), as
/// the member will see it: line endings made plain, control characters
/// dropped (tabs and new lines stay), trimmed. `None` when nothing is left.
/// Its length is checked only when it is kept, so the member sees all of
/// it first.
#[must_use]
pub fn carried_text(raw: &str) -> Option<String> {
    let text: String = raw
        .replace("\r\n", "\n")
        .replace('\r', "\n")
        .chars()
        .filter(|c| !c.is_control() || *c == '\n' || *c == '\t')
        .collect();
    let text = text.trim();
    (!text.is_empty()).then(|| text.to_owned())
}

fn check_kind(kind: &str) -> Result<&'static str> {
    KINDS
        .iter()
        .find(|k| **k == kind)
        .copied()
        .ok_or(CoreError::InvalidMemory)
}

fn check_subject(
    kind: Option<&str>,
    reference: Option<&str>,
) -> Result<(Option<String>, Option<String>)> {
    let clean = |s: Option<&str>| {
        s.map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned)
    };
    match (clean(kind), clean(reference)) {
        (None, None) => Ok((None, None)),
        (Some(k), Some(r))
            if k.chars().count() <= MAX_SUBJECT && r.chars().count() <= MAX_SUBJECT =>
        {
            Ok((Some(k), Some(r)))
        }
        _ => Err(CoreError::InvalidMemory),
    }
}

fn check_time(t: Option<&str>) -> Result<Option<String>> {
    match t.map(str::trim).filter(|t| !t.is_empty()) {
        None => Ok(None),
        Some(t) => OffsetDateTime::parse(t, &Rfc3339)
            .map(|_| Some(t.to_owned()))
            .map_err(|_| CoreError::InvalidMemory),
    }
}

fn parse_time(t: &str) -> Option<OffsetDateTime> {
    OffsetDateTime::parse(t, &Rfc3339).ok()
}

fn now() -> OffsetDateTime {
    OffsetDateTime::now_utc()
}

fn stamp(t: OffsetDateTime) -> String {
    t.format(&Rfc3339).unwrap_or_default()
}

/// True once `t` has passed. An unparseable time counts as not passed.
fn passed(t: Option<&str>, at: OffsetDateTime) -> bool {
    t.and_then(parse_time).is_some_and(|t| t <= at)
}

// ── the stored row ───────────────────────────────────────────────────────

/// The row as stored, for the rules to decide on.
#[derive(Debug, Clone)]
struct Row {
    id: String,
    domain: String,
    kind: Option<String>,
    subject_kind: Option<String>,
    subject_ref: Option<String>,
    text: Option<String>,
    source: String,
    scope: String,
    assistant_consent_at: Option<String>,
    confirmed_at: Option<String>,
    review_at: Option<String>,
    expires_at: Option<String>,
    created_at: String,
    updated_at: Option<String>,
    deleted_at: Option<String>,
    consent_revision: i64,
    change_seq: i64,
    embedding: Option<Vec<u8>>,
}

const COLUMNS: &str = "id, domain, kind, subject_kind, subject_ref, text, source, scope, \
     assistant_consent_at, confirmed_at, review_at, expires_at, created_at, updated_at, deleted_at, \
     consent_revision, change_seq";
const READ_COLUMNS: &str = "id, domain, kind, subject_kind, subject_ref, text, source, scope, \
     assistant_consent_at, confirmed_at, review_at, expires_at, created_at, updated_at, deleted_at, \
     consent_revision, change_seq, embedding";

impl Row {
    fn read(r: &rusqlite::Row<'_>) -> rusqlite::Result<Self> {
        Ok(Self {
            id: r.get(0)?,
            domain: r.get(1)?,
            kind: r.get(2)?,
            subject_kind: r.get(3)?,
            subject_ref: r.get(4)?,
            text: r.get(5)?,
            source: r.get(6)?,
            scope: r.get(7)?,
            assistant_consent_at: r.get(8)?,
            confirmed_at: r.get(9)?,
            review_at: r.get(10)?,
            expires_at: r.get(11)?,
            created_at: r.get(12)?,
            updated_at: r.get(13)?,
            deleted_at: r.get(14)?,
            consent_revision: r.get(15)?,
            change_seq: r.get(16)?,
            embedding: r.get(17)?,
        })
    }

    fn synced(&self) -> bool {
        self.scope == "synced"
    }

    fn live(&self) -> bool {
        self.deleted_at.is_none()
    }

    /// The member-controlled fields the versioned create accepts. The
    /// server derives owner, scope, confirmation, consent and timestamps;
    /// positive access is explicit in the operation rather than smuggled
    /// through the row payload.
    fn create_fields(&self) -> Value {
        json!({
            "kind": self.kind,
            "subject_kind": self.subject_kind,
            "subject_ref": self.subject_ref,
            "text": self.text,
            "source": self.source,
            "provenance": [],
            "review_at": self.review_at,
            "expires_at": self.expires_at,
        })
    }

    fn patch_fields(&self) -> Value {
        json!({
            "kind": self.kind,
            "subject_kind": self.subject_kind,
            "subject_ref": self.subject_ref,
            "text": self.text,
            "review_at": self.review_at,
            "expires_at": self.expires_at,
        })
    }

    fn view(self, pending_sync: bool, sync_state: String) -> MemoryView {
        MemoryView {
            id: self.id,
            kind: self.kind.unwrap_or_default(),
            subject_kind: self.subject_kind,
            subject_ref: self.subject_ref,
            text: self.text.unwrap_or_default(),
            source: self.source,
            device_only: self.scope == "device_only",
            assistant_may_read: self.assistant_consent_at.is_some(),
            confirmed: self.confirmed_at.is_some(),
            review_at: self.review_at,
            expires_at: self.expires_at,
            created_at: self.created_at,
            pending_sync,
            sync_state,
        }
    }
}

// ── the store's memory operations ────────────────────────────────────────

impl Store {
    fn memory_row(&self, id: &str) -> Result<Row> {
        self.conn
            .query_row(
                &format!("SELECT {READ_COLUMNS} FROM memories WHERE id = ?1"),
                [id],
                Row::read,
            )
            .optional()?
            .ok_or(CoreError::MemoryNotFound)
    }

    /// A live memory, or `MemoryNotFound`.
    fn live_row(&self, id: &str) -> Result<Row> {
        let row = self.memory_row(id)?;
        if row.live() {
            Ok(row)
        } else {
            Err(CoreError::MemoryNotFound)
        }
    }

    /// The row's reconciliation state for bindings and product UIs.
    /// Account-wide withdrawal counts toward every synced row while it is
    /// unresolved because no server receipt can be treated as row-local.
    fn memory_sync_state(&self, id: &str) -> Result<(bool, String)> {
        let (pending, rejected, held): (bool, bool, bool) = self.conn.query_row(
            "SELECT                EXISTS (SELECT 1 FROM memory_outbox WHERE state = 'pending'                  AND (memory_id = ?1 OR op = 'revoke_all')),                EXISTS (SELECT 1 FROM memory_outbox WHERE state = 'rejected'                  AND (memory_id = ?1 OR op = 'revoke_all')),                EXISTS (SELECT 1 FROM memory_outbox WHERE state = 'held' AND memory_id = ?1)",
            [id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )?;
        let state = if pending {
            "pending"
        } else if rejected {
            "rejected"
        } else if held {
            "held"
        } else {
            "synced"
        };
        Ok((pending, state.to_owned()))
    }

    fn memory_consent_epoch(&self) -> Result<i64> {
        Ok(self
            .meta_get(CONSENT_EPOCH)?
            .and_then(|v| v.parse().ok())
            .unwrap_or(0))
    }

    /// The revision a new positive operation chains from. Operations already
    /// pending on this device will execute first, so each one advances the
    /// expected server revision locally before the attempt is made.
    fn next_memory_revision(&self, row: &Row) -> Result<i64> {
        let pending: i64 = self.conn.query_row(
            "SELECT count(*) FROM memory_outbox WHERE memory_id = ?1 AND state = 'pending' \
             AND op IN ('confirm', 'consent', 'delete')",
            [&row.id],
            |r| r.get(0),
        )?;
        Ok(row.consent_revision + pending)
    }

    fn create_memory_op(&self, row: &Row) -> Result<MemoryOp> {
        Ok(MemoryOp::Create {
            id: row.id.clone(),
            fields: row.create_fields(),
            operation_id: Uuid::new_v4().to_string(),
            expected_epoch: self.memory_consent_epoch()?,
            allow: row.assistant_consent_at.is_some(),
        })
    }

    fn patch_memory_op(id: &str, fields: Value) -> MemoryOp {
        MemoryOp::Patch {
            id: id.to_owned(),
            fields,
            operation_id: Uuid::new_v4().to_string(),
        }
    }

    fn confirm_memory_op(&self, row: &Row, allow: bool) -> Result<MemoryOp> {
        Ok(MemoryOp::Confirm {
            id: row.id.clone(),
            operation_id: Uuid::new_v4().to_string(),
            expected_epoch: self.memory_consent_epoch()?,
            expected_revision: self.next_memory_revision(row)?,
            allow,
        })
    }

    fn consent_memory_op(&self, row: &Row, allow: bool) -> Result<MemoryOp> {
        Ok(MemoryOp::Consent {
            id: row.id.clone(),
            operation_id: Uuid::new_v4().to_string(),
            expected_epoch: self.memory_consent_epoch()?,
            expected_revision: allow.then(|| self.next_memory_revision(row)).transpose()?,
            allow,
        })
    }

    fn delete_memory_op(id: &str) -> MemoryOp {
        MemoryOp::Delete {
            id: id.to_owned(),
            operation_id: Uuid::new_v4().to_string(),
        }
    }

    fn revoke_all_memory_op(&self) -> Result<MemoryOp> {
        Ok(MemoryOp::RevokeAll {
            operation_id: Uuid::new_v4().to_string(),
            expected_epoch: self.memory_consent_epoch()?,
        })
    }

    fn queue(&self, op: &MemoryOp) -> Result<()> {
        let (epoch, revision) = match op {
            MemoryOp::Create { expected_epoch, .. }
            | MemoryOp::Confirm { expected_epoch, .. }
            | MemoryOp::Consent { expected_epoch, .. }
            | MemoryOp::RevokeAll { expected_epoch, .. } => (Some(*expected_epoch), None),
            _ => (None, None),
        };
        let revision = match op {
            MemoryOp::Confirm {
                expected_revision, ..
            } => Some(*expected_revision),
            MemoryOp::Consent {
                expected_revision, ..
            } => *expected_revision,
            _ => revision,
        };
        self.conn.execute(
            "INSERT INTO memory_outbox \
               (memory_id, op, payload, created_at, operation_id, expected_epoch, expected_revision) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![
                op.id(),
                op.name(),
                op.payload().to_string(),
                stamp(now()),
                op.operation_id(),
                epoch,
                revision
            ],
        )?;
        Ok(())
    }

    /// Live memories the member can see, newest first; drafts included,
    /// lapsed ones left out. A lapsed device-only memory is deleted here,
    /// since no server will do it.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn memories(&self) -> Result<Vec<MemoryView>> {
        let at = now();
        let rows = self.rows("deleted_at IS NULL ORDER BY created_at DESC, id")?;
        let mut out = Vec::with_capacity(rows.len());
        for row in rows {
            if passed(row.expires_at.as_deref(), at) {
                if !row.synced() {
                    self.conn
                        .execute("DELETE FROM memories WHERE id = ?1", [&row.id])?;
                }
                continue;
            }
            let (pending, state) = self.memory_sync_state(&row.id)?;
            out.push(row.view(pending, state));
        }
        Ok(out)
    }

    fn rows(&self, filter: &str) -> Result<Vec<Row>> {
        let mut stmt = self.conn.prepare(&format!(
            "SELECT {READ_COLUMNS} FROM memories WHERE {filter}"
        ))?;
        let rows = stmt
            .query_map([], Row::read)?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    /// One live memory.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub fn memory(&self, id: &str) -> Result<MemoryView> {
        let row = self.live_row(id)?;
        let (pending, state) = self.memory_sync_state(id)?;
        Ok(row.view(pending, state))
    }

    /// Writes a memory the member typed, or carried in (`imported`).
    /// It is confirmed by being written; a carried copy arrives with no
    /// assistant consent (ADR-0002).
    ///
    /// # Errors
    /// [`CoreError::InvalidMemory`] for blank or long text, an unknown kind,
    /// half a subject or a bad date.
    pub fn remember(&self, domain: &str, new: &NewMemory) -> Result<String> {
        let text = check_text(&new.text)?;
        let kind = check_kind(&new.kind)?;
        let (subject_kind, subject_ref) =
            check_subject(new.subject_kind.as_deref(), new.subject_ref.as_deref())?;
        let expires_at = check_time(new.expires_at.as_deref())?;
        let confirmed = now();
        let review_at =
            check_time(new.review_at.as_deref())?.or_else(|| default_review(Some(kind), confirmed));
        let at = stamp(confirmed);
        let row = Row {
            id: Uuid::new_v4().to_string(),
            domain: domain.to_owned(),
            kind: Some(kind.to_owned()),
            subject_kind,
            subject_ref,
            text: Some(text),
            source: if new.imported {
                "imported"
            } else {
                "member_entered"
            }
            .to_owned(),
            scope: if new.device_only {
                "device_only"
            } else {
                "synced"
            }
            .to_owned(),
            assistant_consent_at: (new.assistant_may_read && !new.imported && !new.device_only)
                .then(|| at.clone()),
            confirmed_at: Some(at.clone()),
            review_at,
            expires_at,
            created_at: at,
            updated_at: None,
            deleted_at: None,
            consent_revision: 0,
            change_seq: 0,
            embedding: None,
        };
        let tx = self.conn.unchecked_transaction()?;
        self.insert_row(&row)?;
        if row.synced() {
            let op = self.create_memory_op(&row)?;
            self.queue(&op)?;
        }
        tx.commit()?;
        Ok(row.id)
    }

    /// Writes a memory the model proposed and the member keeps now: hers
    /// (`model_proposed`), confirmed at once, with where she proposed it as
    /// its provenance. Synced and readable by the assistant, or on this
    /// device only and never read.
    ///
    /// # Errors
    /// [`CoreError::InvalidMemory`] for blank or long text.
    pub fn keep_proposed_memory(
        &self,
        domain: &str,
        text: &str,
        device_only: bool,
        provenance: &Value,
    ) -> Result<String> {
        let text = check_text(text)?;
        let at = stamp(now());
        let row = Row {
            id: Uuid::new_v4().to_string(),
            domain: domain.to_owned(),
            kind: Some("fact".to_owned()),
            subject_kind: None,
            subject_ref: None,
            text: Some(text),
            source: "model_proposed".to_owned(),
            scope: if device_only { "device_only" } else { "synced" }.to_owned(),
            assistant_consent_at: (!device_only).then(|| at.clone()),
            confirmed_at: Some(at.clone()),
            review_at: None,
            expires_at: None,
            created_at: at,
            updated_at: None,
            deleted_at: None,
            consent_revision: 0,
            change_seq: 0,
            embedding: None,
        };
        let tx = self.conn.unchecked_transaction()?;
        self.insert_row(&row)?;
        let provenance = if device_only {
            json!([])
        } else {
            provenance.clone()
        };
        self.conn.execute(
            "UPDATE memories SET provenance = ?2 WHERE id = ?1",
            params![row.id, provenance.to_string()],
        )?;
        if row.synced() {
            let mut op = self.create_memory_op(&row)?;
            if let MemoryOp::Create { fields, .. } = &mut op {
                fields["provenance"] = provenance;
            }
            self.queue(&op)?;
        }
        tx.commit()?;
        Ok(row.id)
    }

    fn insert_row(&self, r: &Row) -> Result<()> {
        self.conn.execute(
            &format!(
                "INSERT INTO memories ({COLUMNS}) \
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17)"
            ),
            params![
                r.id,
                r.domain,
                r.kind,
                r.subject_kind,
                r.subject_ref,
                r.text,
                r.source,
                r.scope,
                r.assistant_consent_at,
                r.confirmed_at,
                r.review_at,
                r.expires_at,
                r.created_at,
                r.updated_at,
                r.deleted_at,
                r.consent_revision,
                r.change_seq
            ],
        )?;
        Ok(())
    }

    /// Changes a memory's words and kind. Source and provenance stay.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`], [`CoreError::InvalidMemory`].
    pub fn edit_memory(&self, id: &str, text: &str, kind: &str) -> Result<()> {
        let row = self.live_row(id)?;
        let text = check_text(text)?;
        let kind = check_kind(kind)?;
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "UPDATE memories SET text = ?2, kind = ?3, embedding = NULL, embedding_model = NULL \
             WHERE id = ?1",
            params![id, text, kind],
        )?;
        if row.synced() {
            let op = Self::patch_memory_op(id, json!({ "text": text, "kind": kind }));
            self.queue(&op)?;
        }
        Ok(tx.commit()?)
    }

    /// Confirms a draft the model proposed, and lets the assistant read it
    /// in the same act. Confirming twice is fine. A pattern confirmed
    /// while the patterns journey switch is closed gains no consent:
    /// the member closed that part, and confirming is not reopening it.
    /// The server is told the same, in case its confirm grants consent
    /// on its side.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub fn confirm_memory(&self, id: &str) -> Result<()> {
        let row = self.live_row(id)?;
        if row.confirmed_at.is_some() {
            return Ok(());
        }
        let confirmed = now();
        // The server's confirm function sets the same review date; its
        // value replaces this one on the next pull.
        let review_at = row
            .review_at
            .clone()
            .or_else(|| default_review(row.kind.as_deref(), confirmed));
        #[cfg(feature = "journal")]
        let pattern_closed =
            row.kind.as_deref() == Some("pattern") && !self.journey_allowed("patterns")?;
        #[cfg(not(feature = "journal"))]
        let pattern_closed = false;
        let consent: Option<String> = (!pattern_closed).then(|| stamp(confirmed));
        // The local state and all queued operations must survive or roll
        // back together, including the closed-pattern consent withdrawal.
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "UPDATE memories SET confirmed_at = ?2, assistant_consent_at = ?3, review_at = ?4 \
             WHERE id = ?1",
            params![id, stamp(confirmed), consent, review_at],
        )?;
        if row.synced() {
            let op = self.confirm_memory_op(&row, !pattern_closed)?;
            self.queue(&op)?;
        }
        Ok(tx.commit()?)
    }

    /// Retries synchronization the member explicitly asks for after a held
    /// or refused operation. This never mints a positive grant from an old
    /// one: content and confirmation are reconciled with assistant access
    /// off, and restoring access remains a separate explicit consent act.
    /// A refused withdrawal or deletion is requeued under a fresh durable
    /// operation identity because the server has already durably refused
    /// the old one.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`]; [`CoreError::InvalidMemory`] for a
    /// device-only memory.
    pub fn retry_memory_sync(&self, id: &str) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        let row = self.live_row(id)?;
        if !row.synced() {
            return Err(CoreError::InvalidMemory);
        }
        let rejected_privacy: Vec<i64> = self
            .conn
            .prepare(
                "SELECT seq FROM memory_outbox WHERE memory_id = ?1 AND state = 'rejected'                    AND (op = 'delete' OR (op = 'consent'                      AND json_type(payload, '$.allow') = 'false')) ORDER BY seq",
            )?
            .query_map([id], |r| r.get(0))?
            .collect::<std::result::Result<_, _>>()?;
        for seq in rejected_privacy {
            self.conn.execute(
                "UPDATE memory_outbox SET state = 'pending', error = NULL, operation_id = ?2                  WHERE seq = ?1",
                params![seq, Uuid::new_v4().to_string()],
            )?;
        }
        if self.memory_needs_positive_reconciliation(id)? {
            self.conn.execute(
                "UPDATE memories SET assistant_consent_at = NULL WHERE id = ?1",
                [id],
            )?;
            let fresh = self.live_row(id)?;
            self.reconcile_memory(&fresh, false)?;
        }
        Ok(tx.commit()?)
    }

    /// Lets the assistant read a confirmed, synced memory, or stops it.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`]; [`CoreError::InvalidMemory`] for a
    /// draft, a device-only memory (which reaches the assistant only
    /// when the member shares it in a turn), or letting the assistant
    /// read a pattern while the patterns journey switch is closed.
    pub fn set_memory_consent(&self, id: &str, allow: bool) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        self.set_memory_consent_in_transaction(id, allow)?;
        Ok(tx.commit()?)
    }

    /// Whether an old or refused content/positive operation still needs an
    /// explicit reconciliation choice. Privacy-reducing rejected operations
    /// are never reconciliation material here: they stay protected instead.
    fn memory_needs_positive_reconciliation(&self, id: &str) -> Result<bool> {
        self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM memory_outbox WHERE memory_id = ?1 AND (               state = 'held' OR (state = 'rejected' AND (op IN ('create', 'patch', 'confirm')                  OR (op = 'consent' AND json_type(payload, '$.allow') = 'true')))))",
            [id],
            |r| r.get(0),
        )
        .map_err(Into::into)
    }

    /// Turns the member's fresh positive choice into new versioned work for
    /// a row whose legacy or refused operation was held. The old positive
    /// intent itself is never refreshed: its rows are removed and replaced
    /// by operations minted after the member acts again.
    fn reconcile_memory(&self, row: &Row, allow: bool) -> Result<()> {
        let create_waiting: bool = self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM memory_outbox WHERE memory_id = ?1              AND op = 'create' AND state IN ('held', 'rejected'))",
            [&row.id],
            |r| r.get(0),
        )?;
        let patch_waiting: bool = self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM memory_outbox WHERE memory_id = ?1              AND op = 'patch' AND state IN ('held', 'rejected'))",
            [&row.id],
            |r| r.get(0),
        )?;
        let confirm_waiting: bool = self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM memory_outbox WHERE memory_id = ?1              AND op = 'confirm' AND state IN ('held', 'rejected'))",
            [&row.id],
            |r| r.get(0),
        )?;
        self.conn.execute(
            "DELETE FROM memory_outbox WHERE memory_id = ?1 AND (               state = 'held' OR (state = 'rejected' AND (op IN ('create', 'patch', 'confirm')                  OR (op = 'consent' AND json_type(payload, '$.allow') = 'true'))))",
            [&row.id],
        )?;
        let server_row_known = row.updated_at.is_some() || row.change_seq > 0;
        if create_waiting && !server_row_known {
            let op = self.create_memory_op(row)?;
            self.queue(&op)?;
            return Ok(());
        }
        if create_waiting || patch_waiting {
            let op = Self::patch_memory_op(&row.id, row.patch_fields());
            self.queue(&op)?;
        }
        if confirm_waiting || create_waiting {
            let op = self.confirm_memory_op(row, allow)?;
            self.queue(&op)?;
        } else if allow {
            let op = self.consent_memory_op(row, true)?;
            self.queue(&op)?;
        }
        Ok(())
    }

    // The caller owns the SQLite transaction. This also lets global local
    // withdrawal commit all affected rows and sync operations together.
    fn set_memory_consent_in_transaction(&self, id: &str, allow: bool) -> Result<()> {
        let row = self.live_row(id)?;
        if row.confirmed_at.is_none() || !row.synced() {
            return Err(CoreError::InvalidMemory);
        }
        // A withdrawal without a server acknowledgement is unresolved.
        // Do not add a new grant behind it. An explicit withdrawal can
        // requeue a rejected withdrawal, but never a rejected grant.
        if allow {
            let unresolved: bool = self.conn.query_row(
                "SELECT EXISTS (SELECT 1 FROM memory_outbox \
                 WHERE state IN ('pending', 'rejected') AND \
                   ((memory_id = ?1 AND op = 'consent' \
                     AND json_type(payload, '$.allow') = 'false') OR op = 'revoke_all'))",
                [id],
                |r| r.get(0),
            )?;
            if unresolved {
                return Err(CoreError::InvalidMemory);
            }
        } else {
            // Retain the original ordering, but mint a fresh durable
            // identity: the server answers a replay of the refused identity
            // with that refusal forever.
            self.conn.execute(
                "UPDATE memory_outbox SET state = 'pending', error = NULL, operation_id = ?2 \
                 WHERE memory_id = ?1 AND state = 'rejected' AND op = 'consent' \
                 AND json_type(payload, '$.allow') = 'false'",
                params![id, Uuid::new_v4().to_string()],
            )?;
        }
        if allow && self.memory_needs_positive_reconciliation(id)? {
            self.conn.execute(
                "UPDATE memories SET assistant_consent_at = ?2 WHERE id = ?1",
                params![id, stamp(now())],
            )?;
            let fresh = self.live_row(id)?;
            return self.reconcile_memory(&fresh, true);
        }
        if row.assistant_consent_at.is_some() == allow {
            return Ok(());
        }
        #[cfg(feature = "journal")]
        if allow && row.kind.as_deref() == Some("pattern") && !self.journey_allowed("patterns")? {
            return Err(CoreError::InvalidMemory);
        }
        self.conn.execute(
            "UPDATE memories SET assistant_consent_at = ?2 WHERE id = ?1",
            params![id, allow.then(|| stamp(now()))],
        )?;
        let op = self.consent_memory_op(&row, allow)?;
        self.queue(&op)
    }

    /// The pattern memories Mira may read now: confirmed, live, with her
    /// consent. What closing the patterns switch withdraws.
    #[cfg(feature = "journal")]
    pub(crate) fn patterns_mira_may_read(&self) -> Result<Vec<String>> {
        Ok(self
            .rows(
                "deleted_at IS NULL AND kind = 'pattern' \
                 AND confirmed_at IS NOT NULL AND assistant_consent_at IS NOT NULL",
            )?
            .into_iter()
            .map(|r| r.id)
            .collect())
    }

    /// Withdraws the assistant's access to every memory at once.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn revoke_all_memory_consent(&self) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        // A repeated explicit withdrawal requeues the rejected account
        // operation in its original order under a fresh durable identity:
        // replaying the refused identity can only return that refusal.
        let requeued = self.conn.execute(
            "UPDATE memory_outbox SET state = 'pending', error = NULL, operation_id = ?1 \
             WHERE op = 'revoke_all' AND state = 'rejected'",
            [Uuid::new_v4().to_string()],
        )?;
        let pending: bool = self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM memory_outbox WHERE op = 'revoke_all' AND state = 'pending')",
            [],
            |r| r.get(0),
        )?;
        if requeued == 0 && !pending {
            let op = self.revoke_all_memory_op()?;
            self.queue(&op)?;
        }
        self.conn.execute(
            "UPDATE memories SET assistant_consent_at = NULL WHERE scope = 'synced'",
            [],
        )?;
        Ok(tx.commit()?)
    }

    /// Deletes a memory: gone from this device now, and from the server and
    /// every other device on the next sync. A memory the server never saw
    /// is simply removed.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub fn forget_memory(&self, id: &str) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        self.forget_memory_in_transaction(id, &tx)?;
        Ok(tx.commit()?)
    }

    fn forget_memory_in_transaction(&self, id: &str, tx: &Transaction<'_>) -> Result<()> {
        let row = self.live_row(id)?;
        if !row.synced() {
            tx.execute("DELETE FROM memories WHERE id = ?1", [id])?;
            return Ok(());
        }
        // Never sent: the server cannot hold it, so nothing needs telling.
        let untried_create: bool = tx
            .query_row(
                "SELECT 1 FROM memory_outbox WHERE memory_id = ?1 AND op = 'create' \
                 AND state = 'pending' AND attempts = 0",
                [id],
                |_| Ok(()),
            )
            .optional()?
            .is_some();
        tx.execute("DELETE FROM memory_outbox WHERE memory_id = ?1", [id])?;
        if untried_create && row.updated_at.is_none() {
            tx.execute("DELETE FROM memories WHERE id = ?1", [id])?;
        } else {
            tombstone(tx, id, &stamp(now()))?;
            let op = Self::delete_memory_op(id);
            self.queue(&op)?;
        }
        Ok(())
    }

    /// Declines a draft the model proposed: it is deleted.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`]; [`CoreError::InvalidMemory`] for a
    /// memory that is not a draft.
    pub fn decline_memory(&self, id: &str) -> Result<()> {
        if self.live_row(id)?.confirmed_at.is_some() {
            return Err(CoreError::InvalidMemory);
        }
        self.forget_memory(id)
    }

    /// Moves a memory to this device only, or back to syncing. Moving it to
    /// the device gives it a new id and deletes the server's copy, so the
    /// server's tombstone can never remove the device's. Returns the
    /// memory's id afterwards.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`]; [`CoreError::InvalidMemory`] for a draft.
    pub fn set_memory_device_only(&self, id: &str, device_only: bool) -> Result<String> {
        let row = self.live_row(id)?;
        if row.confirmed_at.is_none() {
            return Err(CoreError::InvalidMemory);
        }
        if device_only != row.synced() {
            return Ok(row.id);
        }
        let tx = self.conn.unchecked_transaction()?;
        if device_only {
            let copy = Row {
                id: Uuid::new_v4().to_string(),
                scope: "device_only".into(),
                assistant_consent_at: None,
                updated_at: None,
                consent_revision: 0,
                change_seq: 0,
                ..row
            };
            self.insert_row(&copy)?;
            self.forget_memory_in_transaction(id, &tx)?;
            tx.commit()?;
            Ok(copy.id)
        } else {
            tx.execute("UPDATE memories SET scope = 'synced' WHERE id = ?1", [id])?;
            let row = self.live_row(id)?;
            let op = self.create_memory_op(&row)?;
            self.queue(&op)?;
            tx.commit()?;
            Ok(row.id)
        }
    }

    /// Confirmed memories whose review date has passed: the app asks the
    /// member whether each is still true.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn memories_due_for_review(&self) -> Result<Vec<MemoryView>> {
        let at = now();
        Ok(self
            .memories()?
            .into_iter()
            .filter(|m| m.confirmed && passed(m.review_at.as_deref(), at))
            .collect())
    }

    /// The member's answer to "still true?": yes asks again in 90 days, no
    /// deletes it.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub fn answer_memory_review(&self, id: &str, still_true: bool) -> Result<()> {
        let row = self.live_row(id)?;
        if !still_true {
            return self.forget_memory(id);
        }
        let next = stamp(now() + REVIEW_AGAIN);
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "UPDATE memories SET review_at = ?2 WHERE id = ?1",
            params![id, next],
        )?;
        if row.synced() {
            let op = Self::patch_memory_op(id, json!({ "review_at": next }));
            self.queue(&op)?;
        }
        Ok(tx.commit()?)
    }

    /// What the assistant may read (spec section 5): confirmed, consented,
    /// synced, not lapsed and not waiting for review; the newest `limit`.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn assistant_context(&self, limit: u32) -> Result<Vec<MemoryView>> {
        let at = now();
        let rows = self.rows(
            "deleted_at IS NULL AND confirmed_at IS NOT NULL AND assistant_consent_at IS NOT NULL \
             AND scope = 'synced' ORDER BY coalesce(updated_at, created_at) DESC, id",
        )?;
        Ok(rows
            .into_iter()
            .filter(|r| !passed(r.expires_at.as_deref(), at) && !passed(r.review_at.as_deref(), at))
            .take(usize::try_from(limit).unwrap_or(usize::MAX))
            .map(|r| r.view(false, "synced".into()))
            .collect())
    }

    /// Recomputes derived memory vectors on this device. Nothing here is
    /// sent to the server; the vector and embedder version stay in the
    /// vault and are dropped with the memory.
    #[cfg(feature = "ai")]
    pub(crate) fn reembed_memories(&self, limit: u32) -> Result<u32> {
        // A zero vector is a cache miss, not an embedding: rows keep any
        // previous vector until the neural model is installed, and a row
        // with no vector keeps no vector. The next retrieval after
        // installation recomputes them under the new model version.
        if !crate::ai::embedding_model_ready() {
            return Ok(0);
        }
        let mut stmt = self.conn.prepare(
            "SELECT id, text FROM memories
              WHERE deleted_at IS NULL
                AND (embedding IS NULL OR embedding_model IS NOT ?1)
              ORDER BY coalesce(updated_at, created_at) DESC, id LIMIT ?2",
        )?;
        let rows = stmt
            .query_map(params![crate::ai::EMBEDDING_MODEL, limit], |r| {
                Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
            })?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        let n = u32::try_from(rows.len()).unwrap_or(u32::MAX);
        for (id, text) in rows {
            let vector = crate::ai::vector_bytes(&crate::ai::embed(&text));
            self.conn.execute(
                "UPDATE memories SET embedding = ?2, embedding_model = ?3 WHERE id = ?1",
                params![id, vector, crate::ai::EMBEDDING_MODEL],
            )?;
        }
        Ok(n)
    }

    /// What the assistant may read, ranked by similarity to this turn.
    /// Memories without a usable vector, or with no overlap, keep the
    /// newest-first order as their tie-break rather than disappearing.
    #[cfg(feature = "ai")]
    pub(crate) fn assistant_context_similar(
        &self,
        query: &str,
        limit: u32,
    ) -> Result<Vec<MemoryView>> {
        if query.trim().is_empty() || !crate::ai::embedding_model_ready() {
            return self.assistant_context(limit);
        }
        self.reembed_memories(100)?;
        let at = now();
        let rows = self.rows(
            "deleted_at IS NULL AND confirmed_at IS NOT NULL AND assistant_consent_at IS NOT NULL \
             AND scope = 'synced' ORDER BY coalesce(updated_at, created_at) DESC, id",
        )?;
        let query_vector = crate::ai::embed(query);
        let mut scored = Vec::new();
        for (position, row) in rows.into_iter().enumerate() {
            if passed(row.expires_at.as_deref(), at) || passed(row.review_at.as_deref(), at) {
                continue;
            }
            let score = row
                .embedding
                .as_deref()
                .and_then(crate::ai::vector_read)
                .map_or(0.0, |v| crate::ai::cosine(&query_vector, &v));
            let (pending, state) = self.memory_sync_state(&row.id)?;
            let view = row.view(pending, state);
            scored.push((score, position, view));
        }
        scored.sort_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        Ok(scored
            .into_iter()
            .take(usize::try_from(limit).unwrap_or(usize::MAX))
            .map(|(_, _, view)| view)
            .collect())
    }

    /// Similarity-ranked where the `ai` rung is present, newest-first
    /// where a small build leaves it out.
    #[cfg(not(feature = "ai"))]
    pub(crate) fn assistant_context_for_query(
        &self,
        query: &str,
        limit: u32,
    ) -> Result<Vec<MemoryView>> {
        let _ = query;
        self.assistant_context(limit)
    }

    /// Similarity-ranked retrieval for the assistant.
    #[cfg(feature = "ai")]
    pub(crate) fn assistant_context_for_query(
        &self,
        query: &str,
        limit: u32,
    ) -> Result<Vec<MemoryView>> {
        self.assistant_context_similar(query, limit)
    }

    // ── sync ──────────────────────────────────────────────────────────

    /// Queued memory changes, in the order the member made them.
    pub(crate) fn pending_memory_ops(&self) -> Result<Vec<PendingMemoryOp>> {
        let mut stmt = self.conn.prepare(
            "SELECT seq, memory_id, op, payload, operation_id, expected_epoch, expected_revision \
             FROM memory_outbox WHERE state = 'pending' ORDER BY seq",
        )?;
        let rows = stmt
            .query_map([], |r| {
                Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, Option<i64>>(5)?,
                    r.get::<_, Option<i64>>(6)?,
                ))
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        rows.into_iter()
            .map(
                |(seq, id, op, payload, operation_id, expected_epoch, expected_revision)| {
                    Ok(PendingMemoryOp {
                        seq,
                        op: MemoryOp::from_row(
                            id,
                            &op,
                            &payload,
                            operation_id,
                            expected_epoch,
                            expected_revision,
                        )?,
                    })
                },
            )
            .collect()
    }

    pub(crate) fn is_memory_op_pending(&self, seq: i64) -> Result<bool> {
        Ok(self
            .conn
            .query_row(
                "SELECT 1 FROM memory_outbox WHERE seq = ?1 AND state = 'pending'",
                [seq],
                |_| Ok(()),
            )
            .optional()?
            .is_some())
    }

    /// The server has the change. A delivered delete ends the tombstone.
    /// The receipt's acknowledged versions and the outbox acknowledgement
    /// land in the same durable transaction.
    pub(crate) fn memory_op_done(
        &self,
        op: &PendingMemoryOp,
        receipt: Option<&MemoryReceipt>,
    ) -> Result<()> {
        if let Some(receipt) = receipt {
            receipt_matches(op, receipt)?;
            if let MemoryOp::RevokeAll { expected_epoch, .. } = op.op
                && receipt.epoch <= expected_epoch
            {
                return Err(CoreError::Server("memory_receipt_mismatch".into()));
            }
        }
        let tx = self.conn.unchecked_transaction()?;
        if let Some(receipt) = receipt {
            upsert_meta_max(&tx, CONSENT_EPOCH, receipt.epoch)?;
            if let (Some(id), Some(state)) = (&receipt.memory_id, &receipt.state) {
                tx.execute(
                    "UPDATE memories SET consent_revision = max(consent_revision, ?2), \
                       change_seq = max(change_seq, ?3), \
                       confirmed_at = CASE WHEN ?4 AND confirmed_at IS NULL THEN ?1 ELSE confirmed_at END, \
                       assistant_consent_at = CASE \
                         WHEN ?5 THEN coalesce(assistant_consent_at, ?1) ELSE NULL END \
                     WHERE id = ?6",
                    params![
                        stamp(now()),
                        state.revision,
                        state.change_seq,
                        state.confirmed,
                        state.consent,
                        id
                    ],
                )?;
            }
        }
        tx.execute("DELETE FROM memory_outbox WHERE seq = ?1", [op.seq])?;
        if let MemoryOp::Delete { id, .. } = &op.op {
            tx.execute(
                "DELETE FROM memories WHERE id = ?1 AND deleted_at IS NOT NULL",
                [id],
            )?;
        } else if !matches!(op.op, MemoryOp::RevokeAll { .. }) {
            // A delayed receipt carries the server's state at the instant of
            // this operation, not the member's later queued intent. Lay the
            // operations still waiting behind it back over that snapshot.
            reapply_unsent(&tx, op.op.id())?;
        }
        Ok(tx.commit()?)
    }

    /// The server refused the change. `memory_deleted` means another device
    /// deleted it: the device drops the memory and everything queued for it.
    /// A refused positive grant is never left as local authorization; the
    /// member can make a fresh choice after reconciliation. Refused privacy
    /// operations stay suppressed locally and are never silently reversed.
    pub(crate) fn memory_op_rejected(
        &self,
        op: &PendingMemoryOp,
        code: &str,
        receipt: Option<&MemoryReceipt>,
    ) -> Result<()> {
        if code == "memory_deleted" {
            let id = op.op.id();
            let tx = self.conn.unchecked_transaction()?;
            tx.execute("DELETE FROM memory_outbox WHERE memory_id = ?1", [id])?;
            tx.execute("DELETE FROM memories WHERE id = ?1", [id])?;
            return Ok(tx.commit()?);
        }
        if let Some(receipt) = receipt {
            receipt_matches(op, receipt)?;
        }
        let tx = self.conn.unchecked_transaction()?;
        if let Some(receipt) = receipt {
            upsert_meta_max(&tx, CONSENT_EPOCH, receipt.epoch)?;
            if let (Some(id), Some(state)) = (&receipt.memory_id, &receipt.state) {
                tx.execute(
                    "UPDATE memories SET consent_revision = max(consent_revision, ?2), \
                       change_seq = max(change_seq, ?3) WHERE id = ?1",
                    params![id, state.revision, state.change_seq],
                )?;
            }
        }
        tx.execute(
            "UPDATE memory_outbox SET state = 'rejected', error = ?2, attempts = attempts + 1 \
             WHERE seq = ?1",
            params![op.seq, code],
        )?;
        match &op.op {
            MemoryOp::Create {
                id, allow: true, ..
            }
            | MemoryOp::Confirm {
                id, allow: true, ..
            }
            | MemoryOp::Consent {
                id, allow: true, ..
            } => {
                tx.execute(
                    "UPDATE memories SET assistant_consent_at = NULL WHERE id = ?1",
                    [id],
                )?;
            }
            MemoryOp::RevokeAll { .. } => {
                tx.execute(
                    "UPDATE memories SET assistant_consent_at = NULL WHERE scope = 'synced'",
                    [],
                )?;
            }
            _ => {}
        }
        Ok(tx.commit()?)
    }

    /// Puts back in the queue the changes an earlier core marked rejected
    /// when the project had no memory vault yet (`PostgREST`'s "no such
    /// table" or "no such function"): never a refusal of the change itself.
    pub(crate) fn requeue_vault_absent(&self) -> Result<()> {
        self.conn.execute(
            "UPDATE memory_outbox SET state = 'pending', error = NULL \
             WHERE state = 'rejected' AND error IN ('PGRST202', 'PGRST204', 'PGRST205', '42703', '42P01')",
            [],
        )?;
        Ok(())
    }

    pub(crate) fn memory_op_attempted(&self, op: &PendingMemoryOp) -> Result<()> {
        self.conn.execute(
            "UPDATE memory_outbox SET attempts = attempts + 1 WHERE seq = ?1",
            [op.seq],
        )?;
        Ok(())
    }

    /// The pull cursor: the last server change sequence applied.
    pub(crate) fn memory_cursor(&self) -> Result<i64> {
        Ok(self
            .meta_get(CURSOR_SEQ)?
            .and_then(|v| v.parse().ok())
            .unwrap_or(0))
    }

    /// Applies one page of the server's changes in one transaction, keeping
    /// every change this device has not sent yet, then moves the cursor.
    pub(crate) fn apply_memory_changes(
        &mut self,
        domain: &str,
        rows: &[ServerMemory],
        epoch: i64,
    ) -> Result<()> {
        let tx = self.conn.transaction()?;
        upsert_meta_max(&tx, CONSENT_EPOCH, epoch)?;
        for s in rows {
            if s.deleted_at.is_some() {
                tx.execute("DELETE FROM memory_outbox WHERE memory_id = ?1", [&s.id])?;
                tx.execute("DELETE FROM memories WHERE id = ?1", [&s.id])?;
                continue;
            }
            let (Some(text), Some(kind)) = (&s.text, &s.kind) else {
                return Err(CoreError::Server("bad_memory".into()));
            };
            check_kind(kind).map_err(|_| CoreError::Server("bad_memory".into()))?;
            let review_content = capture_review_content(&tx, &s.id)?;
            tx.execute(
                "INSERT INTO memories (id, kind, subject_kind, subject_ref, text, source, provenance, \
                   scope, assistant_consent_at, confirmed_at, review_at, expires_at, created_at, \
                   updated_at, deleted_at, consent_revision, change_seq, domain) \
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, 'synced', ?8, ?9, ?10, ?11, ?12, ?13, NULL, ?14, ?15, ?16) \
                 ON CONFLICT (id) DO UPDATE SET \
                   kind = excluded.kind, subject_kind = excluded.subject_kind, \
                   subject_ref = excluded.subject_ref, \
                   embedding = CASE WHEN memories.text = excluded.text THEN memories.embedding END, \
                   embedding_model = CASE WHEN memories.text = excluded.text \
                     THEN memories.embedding_model END, \
                   text = excluded.text, source = excluded.source, \
                   provenance = excluded.provenance, scope = 'synced', \
                   assistant_consent_at = excluded.assistant_consent_at, \
                   confirmed_at = excluded.confirmed_at, review_at = excluded.review_at, \
                   expires_at = excluded.expires_at, created_at = excluded.created_at, \
                   updated_at = excluded.updated_at, deleted_at = NULL, \
                   consent_revision = excluded.consent_revision, change_seq = excluded.change_seq",
                params![
                    s.id,
                    kind,
                    s.subject_kind,
                    s.subject_ref,
                    text,
                    s.source,
                    s.provenance.to_string(),
                    s.assistant_consent_at,
                    s.confirmed_at,
                    s.review_at,
                    s.expires_at,
                    s.created_at,
                    s.updated_at,
                    s.consent_revision,
                    s.change_seq,
                    domain
                ],
            )?;
            reapply_review_content(&tx, &s.id, review_content)?;
            // A content-only patch carries no positive authorization. Once
            // the server row itself is known, and no unreconciled create
            // still has to establish that row first, the patch may resume.
            tx.execute(
                "UPDATE memory_outbox SET state = 'pending'                  WHERE memory_id = ?1 AND op = 'patch' AND state = 'held'                    AND NOT EXISTS (SELECT 1 FROM memory_outbox AS older                      WHERE older.memory_id = ?1 AND older.op = 'create'                        AND older.state IN ('held', 'rejected'))",
                [&s.id],
            )?;
            reapply_unsent(&tx, &s.id)?;
            // A refusal is not confirmation of a privacy operation.
            // Keep the local denial/tombstone until it is reconciled.
            reapply_rejected_privacy(&tx, &s.id)?;
        }
        if let Some(last) = rows.last() {
            upsert_meta_max(&tx, CURSOR_SEQ, last.change_seq)?;
        }
        tx.commit()?;
        Ok(())
    }
}

/// A receipt is exact for the operation and row it answers. Anything less
/// is not a receipt and must never reconcile local state.
fn receipt_matches(op: &PendingMemoryOp, receipt: &MemoryReceipt) -> Result<()> {
    let operation_ok = receipt.operation_id == op.op.operation_id();
    let row_ok = if matches!(op.op, MemoryOp::RevokeAll { .. }) {
        receipt.memory_id.is_none()
    } else {
        receipt.memory_id.as_deref() == Some(op.op.id())
    };
    if operation_ok && row_ok {
        Ok(())
    } else {
        Err(CoreError::Server("memory_receipt_mismatch".into()))
    }
}

/// Monotonic integer metadata: a delayed receipt or pull may carry older
/// versions, and applying it must never move the device backwards.
fn upsert_meta_max(tx: &Transaction<'_>, key: &str, value: i64) -> Result<()> {
    tx.execute(
        "INSERT INTO meta (key, value) VALUES (?1, ?2) \
         ON CONFLICT (key) DO UPDATE SET value = CASE \
           WHEN CAST(meta.value AS INTEGER) >= CAST(excluded.value AS INTEGER) \
           THEN meta.value ELSE excluded.value END",
        params![key, value.to_string()],
    )?;
    Ok(())
}

/// Erases a memory's content in place, leaving the tombstone.
fn tombstone(tx: &Transaction<'_>, id: &str, at: &str) -> Result<()> {
    tx.execute(
        "UPDATE memories SET deleted_at = ?2, text = NULL, kind = NULL, subject_kind = NULL, \
           subject_ref = NULL, provenance = '[]', assistant_consent_at = NULL, confirmed_at = NULL, \
           review_at = NULL, expires_at = NULL, embedding = NULL, embedding_model = NULL \
         WHERE id = ?1",
        params![id, at],
    )?;
    Ok(())
}

/// Lays this device's unsent changes back over a row the server just sent,
/// in the order they were made, so a pull never undoes an edit still queued.
fn reapply_unsent(tx: &Transaction<'_>, id: &str) -> Result<()> {
    let mut stmt = tx.prepare(
        "SELECT op, payload, created_at, operation_id, expected_epoch, expected_revision \
         FROM memory_outbox WHERE memory_id = ?1 AND state = 'pending' ORDER BY seq",
    )?;
    let ops = stmt
        .query_map([id], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, String>(3)?,
                r.get::<_, Option<i64>>(4)?,
                r.get::<_, Option<i64>>(5)?,
            ))
        })?
        .collect::<std::result::Result<Vec<_>, _>>()?;
    for (op, payload, at, operation_id, expected_epoch, expected_revision) in ops {
        match MemoryOp::from_row(
            id.to_owned(),
            &op,
            &payload,
            operation_id,
            expected_epoch,
            expected_revision,
        )? {
            MemoryOp::Patch { fields, .. } => {
                let Value::Object(fields) = fields else {
                    continue;
                };
                apply_patch(tx, id, &fields)?;
            }
            MemoryOp::Confirm { allow, .. } => {
                // Match the server's one-way confirmation: when a pull
                // already contains a confirmed row, a queued confirmation
                // must not restore consent that another device withdrew.
                tx.execute(
                    "UPDATE memories SET confirmed_at = ?2, \
                       assistant_consent_at = CASE WHEN ?3 \
                         THEN coalesce(assistant_consent_at, ?2) ELSE NULL END \
                     WHERE id = ?1 AND confirmed_at IS NULL AND deleted_at IS NULL",
                    params![id, at, allow],
                )?;
            }
            MemoryOp::Consent { allow, .. } => {
                tx.execute(
                    "UPDATE memories SET assistant_consent_at = ?2 WHERE id = ?1",
                    params![id, allow.then_some(at)],
                )?;
            }
            MemoryOp::Delete { .. } => tombstone(tx, id, &at)?,
            // The server has the row now; a create has nothing left to say,
            // and account-wide withdrawal is overlaid after the row loop.
            MemoryOp::Create { .. } | MemoryOp::RevokeAll { .. } => {}
        }
    }
    // Account-wide withdrawal has no row key; while it is unresolved every
    // pulled row stays locally suppressed.
    tx.execute(
        "UPDATE memories SET assistant_consent_at = NULL \
         WHERE EXISTS (SELECT 1 FROM memory_outbox \
           WHERE op = 'revoke_all' AND state IN ('pending', 'rejected'))",
        [],
    )?;
    Ok(())
}

/// The member-facing content state to protect while a content or
/// confirmation operation waits for review.
struct ReviewContent {
    text: Option<String>,
    kind: Option<String>,
    subject_kind: Option<String>,
    subject_ref: Option<String>,
    source: String,
    provenance: String,
    confirmed_at: Option<String>,
    review_at: Option<String>,
    expires_at: Option<String>,
    positive_uncertain: bool,
}

/// Captures the member's current content before a pull replaces the row.
/// The server remains the authority for consent; when a create,
/// confirmation or positive grant is itself unresolved, authorization is
/// forced off rather than reconstructed from old intent.
fn capture_review_content(tx: &Transaction<'_>, id: &str) -> Result<Option<ReviewContent>> {
    let needs_content: bool = tx.query_row(
        "SELECT EXISTS (SELECT 1 FROM memory_outbox WHERE memory_id = ?1            AND state IN ('held', 'rejected') AND op IN ('create', 'patch', 'confirm'))",
        [id],
        |r| r.get(0),
    )?;
    if !needs_content {
        return Ok(None);
    }
    let content = tx
        .query_row(
            "SELECT text, kind, subject_kind, subject_ref, source, provenance,                confirmed_at, review_at, expires_at FROM memories WHERE id = ?1",
            [id],
            |r| {
                Ok((
                    r.get::<_, Option<String>>(0)?,
                    r.get::<_, Option<String>>(1)?,
                    r.get::<_, Option<String>>(2)?,
                    r.get::<_, Option<String>>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, String>(5)?,
                    r.get::<_, Option<String>>(6)?,
                    r.get::<_, Option<String>>(7)?,
                    r.get::<_, Option<String>>(8)?,
                ))
            },
        )
        .optional()?;
    let Some((
        text,
        kind,
        subject_kind,
        subject_ref,
        source,
        provenance,
        confirmed_at,
        review_at,
        expires_at,
    )) = content
    else {
        return Ok(None);
    };
    let positive_uncertain: bool = tx.query_row(
        "SELECT EXISTS (SELECT 1 FROM memory_outbox WHERE memory_id = ?1            AND state IN ('held', 'rejected') AND (op IN ('create', 'confirm')            OR (op = 'consent' AND json_type(payload, '$.allow') = 'true')))",
        [id],
        |r| r.get(0),
    )?;
    Ok(Some(ReviewContent {
        text,
        kind,
        subject_kind,
        subject_ref,
        source,
        provenance,
        confirmed_at,
        review_at,
        expires_at,
        positive_uncertain,
    }))
}

fn reapply_review_content(
    tx: &Transaction<'_>,
    id: &str,
    content: Option<ReviewContent>,
) -> Result<()> {
    let Some(content) = content else {
        return Ok(());
    };
    tx.execute(
        "UPDATE memories SET text = ?2, kind = ?3, subject_kind = ?4, subject_ref = ?5,            source = ?6, provenance = ?7, confirmed_at = ?8, review_at = ?9, expires_at = ?10,            assistant_consent_at = CASE WHEN ?11 THEN NULL ELSE assistant_consent_at END          WHERE id = ?1",
        params![
            id,
            content.text,
            content.kind,
            content.subject_kind,
            content.subject_ref,
            content.source,
            content.provenance,
            content.confirmed_at,
            content.review_at,
            content.expires_at,
            content.positive_uncertain
        ],
    )?;
    Ok(())
}

/// Rejected privacy operations must not be replayed to the server blindly,
/// but a pull must not silently reverse their local effect. Keep a failed
/// withdrawal suppressed and a failed deletion content-free. A server
/// tombstone still clears the row and all its operations in `apply_memory_changes`.
/// This conservative overlay is not a server-side revocation guarantee.
fn reapply_rejected_privacy(tx: &Transaction<'_>, id: &str) -> Result<()> {
    let deleted_at: Option<String> = tx
        .query_row(
            "SELECT created_at FROM memory_outbox WHERE memory_id = ?1 \
             AND state = 'rejected' AND op = 'delete' ORDER BY seq DESC LIMIT 1",
            [id],
            |r| r.get(0),
        )
        .optional()?;
    if let Some(at) = deleted_at {
        return tombstone(tx, id, &at);
    }
    tx.execute(
        "UPDATE memories SET assistant_consent_at = NULL WHERE id = ?1 \
         AND EXISTS (SELECT 1 FROM memory_outbox WHERE memory_id = ?1 \
           AND state = 'rejected' AND op = 'consent' \
           AND json_type(payload, '$.allow') = 'false')",
        [id],
    )?;
    Ok(())
}

/// The fields a patch may carry; anything else is ignored.
const PATCHABLE: [&str; 6] = [
    "text",
    "kind",
    "subject_kind",
    "subject_ref",
    "review_at",
    "expires_at",
];

fn apply_patch(tx: &Transaction<'_>, id: &str, fields: &Map<String, Value>) -> Result<()> {
    for (k, v) in fields {
        if !PATCHABLE.contains(&k.as_str()) {
            continue;
        }
        let value = v.as_str().map(str::to_owned);
        tx.execute(
            &format!("UPDATE memories SET {k} = ?2 WHERE id = ?1"),
            params![id, value],
        )?;
    }
    Ok(())
}

// ── the Core's memory calls ──────────────────────────────────────────────

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl crate::Core {
    /// Live memories, newest first, drafts included.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn memories(&self) -> Result<Vec<MemoryView>> {
        self.db().memories()
    }

    /// One live memory.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub(crate) fn memory(&self, id: &str) -> Result<MemoryView> {
        self.db().memory(id)
    }

    /// Writes a memory the member typed or carried in; returns its id.
    ///
    /// # Errors
    /// [`CoreError::InvalidMemory`].
    pub(crate) fn remember(&self, new: &NewMemory) -> Result<String> {
        self.db().remember(self.domain(), new)
    }

    /// Changes a memory's words and kind.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`], [`CoreError::InvalidMemory`].
    pub(crate) fn edit_memory(&self, id: &str, text: &str, kind: &str) -> Result<()> {
        self.db().edit_memory(id, text, kind)
    }

    /// The words to carry to another Dutiva app: the memory's text and
    /// nothing else (no id, kind, source or account). Only a confirmed
    /// memory can be sent, and never one kept on this device only, which
    /// was promised never to leave it (ADR-0002).
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`]; [`CoreError::InvalidMemory`] for a
    /// draft or a device-only memory.
    pub(crate) fn carry_text(&self, id: &str) -> Result<String> {
        let m = self.db().memory(id)?;
        if !m.confirmed || m.device_only {
            return Err(CoreError::InvalidMemory);
        }
        Ok(m.text)
    }

    /// Keeps what the member carried in, after they read it in full and
    /// said so: a new memory, confirmed by that act, `imported`, with no
    /// provenance and no assistant consent until they allow it here
    /// (ADR-0002). `kind` is theirs to pick; `device_only` keeps it here.
    ///
    /// # Errors
    /// [`CoreError::InvalidMemory`]: nothing left after cleaning, over
    /// 4,000 characters, or an unknown kind.
    pub(crate) fn keep_carried(&self, text: &str, kind: &str, device_only: bool) -> Result<String> {
        let text = carried_text(text).ok_or(CoreError::InvalidMemory)?;
        self.remember(&NewMemory {
            text,
            kind: kind.to_owned(),
            device_only,
            assistant_may_read: false,
            imported: true,
            ..NewMemory::default()
        })
    }

    /// Confirms a draft, with consent.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub(crate) fn confirm_memory(&self, id: &str) -> Result<()> {
        self.db().confirm_memory(id)
    }

    /// Declines a draft.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`], [`CoreError::InvalidMemory`].
    pub(crate) fn decline_memory(&self, id: &str) -> Result<()> {
        self.db().decline_memory(id)
    }

    /// Lets the assistant read a memory, or stops it.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`], [`CoreError::InvalidMemory`].
    pub(crate) fn set_memory_consent(&self, id: &str, allow: bool) -> Result<()> {
        self.db().set_memory_consent(id, allow)
    }

    pub(crate) fn retry_memory_sync(&self, id: &str) -> Result<()> {
        self.db().retry_memory_sync(id)
    }

    /// Withdraws the assistant's access to every memory.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn revoke_all_memory_consent(&self) -> Result<()> {
        self.db().revoke_all_memory_consent()
    }

    /// Moves a memory to this device only, or back; returns its id.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`], [`CoreError::InvalidMemory`].
    pub(crate) fn set_memory_device_only(&self, id: &str, device_only: bool) -> Result<String> {
        self.db().set_memory_device_only(id, device_only)
    }

    /// Deletes a memory everywhere.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub(crate) fn forget_memory(&self, id: &str) -> Result<()> {
        self.db().forget_memory(id)
    }

    /// Memories waiting for "still true?".
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn memories_due_for_review(&self) -> Result<Vec<MemoryView>> {
        self.db().memories_due_for_review()
    }

    /// The member's answer to "still true?".
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub(crate) fn answer_memory_review(&self, id: &str, still_true: bool) -> Result<()> {
        self.db().answer_memory_review(id, still_true)
    }

    /// What the assistant may read, newest first.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn assistant_context(&self, limit: u32) -> Result<Vec<MemoryView>> {
        self.db().assistant_context(limit)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn store() -> Store {
        Store::open_in_memory(&[4; 32]).unwrap()
    }

    fn typed(text: &str) -> NewMemory {
        NewMemory {
            text: text.into(),
            kind: "fact".into(),
            assistant_may_read: true,
            ..NewMemory::default()
        }
    }

    fn ops(s: &Store) -> Vec<&'static str> {
        s.pending_memory_ops()
            .unwrap()
            .iter()
            .map(|p| p.op.name())
            .collect()
    }

    fn server(id: &str, at: &str) -> ServerMemory {
        ServerMemory {
            id: id.into(),
            kind: Some("fact".into()),
            subject_kind: None,
            subject_ref: None,
            text: Some("From the server".into()),
            source: "model_proposed".into(),
            provenance: json!([]),
            assistant_consent_at: None,
            confirmed_at: None,
            review_at: None,
            expires_at: None,
            created_at: "2026-11-01T00:00:00Z".into(),
            updated_at: at.into(),
            deleted_at: None,
            consent_revision: 0,
            change_seq: 1,
        }
    }

    fn receipt(op: &MemoryOp, result: &str) -> MemoryReceipt {
        MemoryReceipt {
            operation_id: op.operation_id().into(),
            memory_id: Some(op.id().into()),
            result: result.into(),
            epoch: 0,
            state: Some(MemoryReceiptState {
                epoch: 0,
                revision: 0,
                confirmed: true,
                consent: true,
                deleted: false,
                change_seq: 1,
            }),
        }
    }

    #[test]
    fn a_receipt_does_not_erase_the_members_later_queued_withdrawal() {
        let s = store();
        let id = s
            .remember("invest", &typed("Queued before the answer"))
            .unwrap();
        s.set_memory_consent(&id, false).unwrap();
        let first = s.pending_memory_ops().unwrap().remove(0);
        let receipt = receipt(&first.op, "ok");
        s.memory_op_done(&first, Some(&receipt)).unwrap();
        assert!(!s.memory(&id).unwrap().assistant_may_read);
        assert_eq!(ops(&s), ["consent"]);
    }

    #[test]
    fn a_receipt_for_another_memory_never_reconciles_this_operation() {
        let s = store();
        let _id = s.remember("invest", &typed("Exact row")).unwrap();
        let first = s.pending_memory_ops().unwrap().remove(0);
        let mut wrong = receipt(&first.op, "ok");
        wrong.memory_id = Some("00000000-0000-0000-0000-000000000000".into());
        assert!(s.memory_op_done(&first, Some(&wrong)).is_err());
        assert_eq!(ops(&s), ["create"]);
    }

    #[test]
    fn a_held_legacy_create_is_replaced_only_by_a_fresh_member_choice() {
        let s = store();
        let id = s
            .remember("invest", &typed("Carry the words forward"))
            .unwrap();
        let first = s.pending_memory_ops().unwrap().remove(0);
        let MemoryOp::Create {
            operation_id: old_operation,
            ..
        } = &first.op
        else {
            panic!("remember queues a create");
        };
        let payload = first.op.payload().to_string();
        s.conn
            .execute("DELETE FROM memory_outbox WHERE seq = ?1", [first.seq])
            .unwrap();
        s.conn.execute(
            "INSERT INTO memory_outbox              (memory_id, op, payload, created_at, state, operation_id)              VALUES (?1, 'create', ?2, '2026-11-01T00:00:00Z', 'held', ?3)",
            params![id, payload, old_operation],
        ).unwrap();
        assert_eq!(s.memory(&id).unwrap().sync_state, "held");

        s.set_memory_consent(&id, true).unwrap();
        let fresh = s.pending_memory_ops().unwrap();
        assert_eq!(fresh.len(), 1);
        assert_ne!(fresh[0].op.operation_id(), old_operation);
        assert_eq!(fresh[0].op.name(), "create");
        assert_eq!(s.memory(&id).unwrap().sync_state, "pending");
    }

    #[test]
    fn sync_retry_reconciles_content_without_turning_old_intent_into_a_grant() {
        let s = store();
        let id = s
            .remember("invest", &typed("Content first, access separately"))
            .unwrap();
        let first = s.pending_memory_ops().unwrap().remove(0);
        let MemoryOp::Create {
            operation_id: old_operation,
            ..
        } = &first.op
        else {
            panic!("remember queues a create");
        };
        let payload = first.op.payload().to_string();
        s.conn
            .execute("DELETE FROM memory_outbox WHERE seq = ?1", [first.seq])
            .unwrap();
        s.conn.execute(
            "INSERT INTO memory_outbox              (memory_id, op, payload, created_at, state, operation_id)              VALUES (?1, 'create', ?2, '2026-11-01T00:00:00Z', 'held', ?3)",
            params![id, payload, old_operation],
        ).unwrap();

        s.retry_memory_sync(&id).unwrap();
        let fresh = s.pending_memory_ops().unwrap();
        assert_eq!(fresh.len(), 1);
        assert_ne!(fresh[0].op.operation_id(), old_operation);
        match &fresh[0].op {
            MemoryOp::Create { allow, .. } => assert!(!allow),
            other => panic!("expected a fresh create, got {other:?}"),
        }
        assert!(!s.memory(&id).unwrap().assistant_may_read);
        assert_eq!(s.memory(&id).unwrap().sync_state, "pending");

        s.set_memory_consent(&id, true).unwrap();
        assert_eq!(ops(&s), ["create", "consent"]);
        assert!(s.memory(&id).unwrap().assistant_may_read);
    }

    #[test]
    fn sync_retry_requeues_a_rejected_withdrawal_under_a_fresh_identity() {
        let s = store();
        let id = s.remember("invest", &typed("Retry withdrawal")).unwrap();
        let create = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_done(&create, None).unwrap();
        s.set_memory_consent(&id, false).unwrap();
        let withdrawal = s.pending_memory_ops().unwrap().remove(0);
        let old_operation = withdrawal.op.operation_id().to_owned();
        s.memory_op_rejected(&withdrawal, "fixture_refusal", None)
            .unwrap();
        s.retry_memory_sync(&id).unwrap();
        let pending = s.pending_memory_ops().unwrap();
        assert_eq!(pending.len(), 1);
        assert_eq!(pending[0].seq, withdrawal.seq);
        assert_ne!(pending[0].op.operation_id(), old_operation);
        assert!(!s.memory(&id).unwrap().assistant_may_read);
    }

    #[test]
    fn a_rejected_positive_grant_is_superseded_only_by_a_new_explicit_grant() {
        let s = store();
        let id = s.remember("invest", &typed("Choose again")).unwrap();
        s.conn.execute("DELETE FROM memory_outbox", []).unwrap();
        s.conn.execute(
            "UPDATE memories SET updated_at = '2026-11-01T00:00:00Z', change_seq = 1,                assistant_consent_at = NULL WHERE id = ?1",
            [&id],
        ).unwrap();
        s.conn.execute(
            r#"INSERT INTO memory_outbox
             (memory_id, op, payload, created_at, state, error, operation_id, expected_epoch, expected_revision)
             VALUES (?1, 'consent', '{"allow":true}', '2026-11-01T00:00:00Z',
               'rejected', 'stale', '00000000-0000-0000-0000-000000000001', 0, 0)"#,
            [&id],
        ).unwrap();
        assert_eq!(s.memory(&id).unwrap().sync_state, "rejected");

        s.set_memory_consent(&id, true).unwrap();
        let rows: Vec<(String, String)> = s
            .conn
            .prepare("SELECT op, state FROM memory_outbox ORDER BY seq")
            .unwrap()
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))
            .unwrap()
            .collect::<rusqlite::Result<Vec<_>>>()
            .unwrap();
        assert_eq!(rows, [("consent".to_string(), "pending".to_string())]);
        assert!(s.memory(&id).unwrap().assistant_may_read);
    }

    #[test]
    fn a_held_content_patch_resumes_only_after_its_server_row_is_known() {
        let mut s = store();
        let id = s.remember("invest", &typed("Patch after review")).unwrap();
        s.conn.execute("DELETE FROM memory_outbox", []).unwrap();
        s.conn
            .execute(
                r#"INSERT INTO memory_outbox
             (memory_id, op, payload, created_at, state, operation_id)
             VALUES (?1, 'patch', '{"text":"Patch after review"}',
               '2026-11-01T00:00:00Z', 'held', '00000000-0000-0000-0000-000000000002')"#,
                [&id],
            )
            .unwrap();
        s.apply_memory_changes("invest", &[server(&id, "2026-11-01T00:00:01Z")], 0)
            .unwrap();
        let state: String = s
            .conn
            .query_row(
                "SELECT state FROM memory_outbox WHERE memory_id = ?1",
                [&id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(state, "pending");
    }

    #[test]
    fn an_account_withdrawal_receipt_must_advance_the_observed_epoch() {
        let s = store();
        s.remember("invest", &typed("Account withdrawal proof"))
            .unwrap();
        s.revoke_all_memory_consent().unwrap();
        let op = s
            .pending_memory_ops()
            .unwrap()
            .into_iter()
            .find(|p| matches!(p.op, MemoryOp::RevokeAll { .. }))
            .unwrap();
        let receipt = MemoryReceipt {
            operation_id: op.op.operation_id().into(),
            memory_id: None,
            result: "ok".into(),
            epoch: 0,
            state: None,
        };
        assert!(s.memory_op_done(&op, Some(&receipt)).is_err());
        assert!(s.is_memory_op_pending(op.seq).unwrap());
        let advanced = MemoryReceipt {
            epoch: 1,
            ..receipt
        };
        s.memory_op_done(&op, Some(&advanced)).unwrap();
        assert!(!s.is_memory_op_pending(op.seq).unwrap());
    }

    #[test]
    fn what_the_member_types_is_confirmed_consented_and_queued() {
        let s = store();
        let id = s
            .remember("invest", &typed("  Prefers dividend payers  "))
            .unwrap();
        let m = s.memory(&id).unwrap();
        assert_eq!(m.text, "Prefers dividend payers");
        assert!(m.confirmed && m.assistant_may_read && !m.device_only && m.pending_sync);
        assert_eq!(m.source, "member_entered");
        assert_eq!(ops(&s), ["create"]);
        assert_eq!(s.assistant_context(15).unwrap().len(), 1);
    }

    #[cfg(feature = "ai")]
    #[test]
    fn assistant_context_falls_back_newest_first_until_blink_is_installed() {
        let s = store();
        s.remember("invest", &typed("I feel calmer when I walk after supper"))
            .unwrap();
        let newest = s
            .remember("invest", &typed("Quarterly revenue margin expanded"))
            .unwrap();

        let picked = s
            .assistant_context_similar("calm walk before bed", 15)
            .unwrap();
        assert_eq!(picked.first().map(|m| m.id.as_str()), Some(newest.as_str()));
        let embedded: i64 = s
            .conn
            .query_row(
                "SELECT count(*) FROM memories WHERE embedding IS NOT NULL",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(embedded, 0);
        assert_eq!(
            s.assistant_context_similar("zzzz qqqq", 15).unwrap().len(),
            2
        );
        for pending in s.pending_memory_ops().unwrap() {
            if let MemoryOp::Create { fields, .. } = pending.op {
                assert!(fields.get("embedding").is_none());
                assert!(fields.get("embedding_model").is_none());
            }
        }
    }

    #[test]
    fn bad_memories_are_refused() {
        let s = store();
        for bad in [
            typed("   "),
            typed(&"x".repeat(4001)),
            NewMemory {
                kind: "secret".into(),
                ..typed("ok")
            },
            NewMemory {
                subject_kind: Some("symbol".into()),
                ..typed("ok")
            },
            NewMemory {
                review_at: Some("next tuesday".into()),
                ..typed("ok")
            },
        ] {
            assert!(
                matches!(s.remember("invest", &bad), Err(CoreError::InvalidMemory)),
                "accepted {bad:?}"
            );
        }
        assert_eq!(s.memories().unwrap(), Vec::<MemoryView>::new());
    }

    #[test]
    fn a_device_only_memory_never_queues_and_never_reaches_the_assistant() {
        let s = store();
        let id = s
            .remember(
                "invest",
                &NewMemory {
                    device_only: true,
                    ..typed("Only here")
                },
            )
            .unwrap();
        let m = s.memory(&id).unwrap();
        assert!(m.device_only && !m.assistant_may_read);
        assert_eq!(ops(&s), Vec::<&str>::new());
        assert_eq!(s.assistant_context(15).unwrap(), Vec::<MemoryView>::new());
        assert!(matches!(
            s.set_memory_consent(&id, true),
            Err(CoreError::InvalidMemory)
        ));
        s.forget_memory(&id).unwrap();
        assert_eq!(s.memories().unwrap(), Vec::<MemoryView>::new());
        assert_eq!(ops(&s), Vec::<&str>::new());
    }

    #[test]
    fn a_carried_copy_arrives_with_no_assistant_consent() {
        let s = store();
        let id = s
            .remember(
                "invest",
                &NewMemory {
                    imported: true,
                    ..typed("Carried from another app")
                },
            )
            .unwrap();
        let m = s.memory(&id).unwrap();
        assert_eq!(m.source, "imported");
        assert!(m.confirmed && !m.assistant_may_read);
        assert_eq!(s.assistant_context(15).unwrap(), Vec::<MemoryView>::new());
        // What the server receives: a copy, not a link (ADR-0002 rules).
        let ops = s.pending_memory_ops().unwrap();
        let [
            PendingMemoryOp {
                op: MemoryOp::Create { fields, .. },
                ..
            },
        ] = ops.as_slice()
        else {
            panic!("expected one create, got {ops:?}");
        };
        assert_eq!(fields["source"], "imported");
        assert_eq!(fields["provenance"], json!([]));
        assert_eq!(fields["assistant_consent_at"], Value::Null);
    }

    #[test]
    fn plans_and_goals_are_reviewed_after_90_days_other_kinds_never() {
        let s = store();
        let in_days = |id: &str| {
            let at = s.memory(id).unwrap().review_at?;
            Some((parse_time(&at).unwrap() - now()).whole_days())
        };
        let with_kind = |kind: &str| NewMemory {
            kind: kind.into(),
            ..typed("A memory")
        };
        let plan = s.remember("invest", &with_kind("plan")).unwrap();
        let goal = s.remember("invest", &with_kind("goal")).unwrap();
        let fact = s.remember("invest", &with_kind("fact")).unwrap();
        assert!(matches!(in_days(&plan), Some(89..=90)));
        assert!(matches!(in_days(&goal), Some(89..=90)));
        assert_eq!(in_days(&fact), None);
        // A date the member set is kept.
        let own = s
            .remember(
                "invest",
                &NewMemory {
                    review_at: Some("2027-01-01T00:00:00Z".into()),
                    ..with_kind("plan")
                },
            )
            .unwrap();
        assert_eq!(
            s.memory(&own).unwrap().review_at.as_deref(),
            Some("2027-01-01T00:00:00Z")
        );
    }

    #[test]
    fn confirming_a_drafted_plan_sets_its_review() {
        let mut s = store();
        let plan = ServerMemory {
            kind: Some("plan".into()),
            ..server("p1", "2026-11-10T00:00:01Z")
        };
        s.apply_memory_changes("invest", &[plan, server("f1", "2026-11-10T00:00:02Z")], 0)
            .unwrap();
        s.confirm_memory("p1").unwrap();
        s.confirm_memory("f1").unwrap();
        assert!(s.memory("p1").unwrap().review_at.is_some());
        assert_eq!(s.memory("f1").unwrap().review_at, None);
    }

    #[test]
    fn a_draft_is_never_in_context_until_confirmed() {
        let mut s = store();
        s.apply_memory_changes("invest", &[server("d1", "2026-11-10T00:00:01Z")], 0)
            .unwrap();
        let d = s.memory("d1").unwrap();
        assert!(!d.confirmed && !d.assistant_may_read);
        assert_eq!(s.assistant_context(15).unwrap(), Vec::<MemoryView>::new());
        assert!(matches!(
            s.set_memory_consent("d1", true),
            Err(CoreError::InvalidMemory)
        ));
        s.confirm_memory("d1").unwrap();
        assert!(s.memory("d1").unwrap().assistant_may_read);
        assert_eq!(s.assistant_context(15).unwrap().len(), 1);
        assert_eq!(ops(&s), ["confirm"]);
        assert!(matches!(
            s.decline_memory("d1"),
            Err(CoreError::InvalidMemory)
        ));
    }

    #[cfg(feature = "journal")]
    #[test]
    fn confirming_a_pattern_while_its_switch_is_closed_gives_no_consent() {
        let mut s = store();
        let pattern = ServerMemory {
            kind: Some("pattern".into()),
            text: Some("Walks help me settle".into()),
            ..server("p1", "2026-11-10T00:00:01Z")
        };
        s.apply_memory_changes("invest", &[pattern], 0).unwrap();
        s.set_journey_gate("patterns", false).unwrap();
        s.confirm_memory("p1").unwrap();
        let m = s.memory("p1").unwrap();
        assert!(m.confirmed && !m.assistant_may_read);
        // Confirmation carries the member's explicit no-consent choice in
        // the same versioned operation, so no separate positive grant exists.
        assert_eq!(ops(&s), ["confirm"]);
        // And the per-memory switch refuses while the part is closed.
        assert!(matches!(
            s.set_memory_consent("p1", true),
            Err(CoreError::InvalidMemory)
        ));
        // Opening the part does not grant consent to a pattern confirmed
        // under it: the member never let Mira read this one.
        s.set_journey_gate("patterns", true).unwrap();
        assert!(!s.memory("p1").unwrap().assistant_may_read);
    }

    #[test]
    fn declining_a_draft_deletes_it_everywhere() {
        let mut s = store();
        s.apply_memory_changes("invest", &[server("d1", "2026-11-10T00:00:01Z")], 0)
            .unwrap();
        s.decline_memory("d1").unwrap();
        assert!(matches!(s.memory("d1"), Err(CoreError::MemoryNotFound)));
        assert_eq!(ops(&s), ["delete"]);
    }

    #[test]
    fn forgetting_an_unsent_memory_leaves_nothing_to_send() {
        let s = store();
        let id = s.remember("invest", &typed("Oops")).unwrap();
        s.edit_memory(&id, "Oops, fixed", "fact").unwrap();
        s.forget_memory(&id).unwrap();
        assert_eq!(ops(&s), Vec::<&str>::new());
        assert!(matches!(s.memory(&id), Err(CoreError::MemoryNotFound)));
    }

    #[test]
    fn forgetting_a_synced_memory_erases_it_and_queues_the_tombstone() {
        let mut s = store();
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                confirmed_at: Some("2026-11-01T00:00:00Z".into()),
                assistant_consent_at: Some("2026-11-01T00:00:00Z".into()),
                ..server("m1", "2026-11-10T00:00:01Z")
            }],
            0,
        )
        .unwrap();
        s.forget_memory("m1").unwrap();
        assert_eq!(s.memories().unwrap(), Vec::<MemoryView>::new());
        assert_eq!(s.assistant_context(15).unwrap(), Vec::<MemoryView>::new());
        let text: Option<String> = s
            .conn
            .query_row("SELECT text FROM memories WHERE id = 'm1'", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(text, None, "the content is gone at once");
        assert_eq!(ops(&s), ["delete"]);
        let op = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_done(&op, None).unwrap();
        let left: i64 = s
            .conn
            .query_row("SELECT count(*) FROM memories", [], |r| r.get(0))
            .unwrap();
        assert_eq!(left, 0, "the tombstone ends once the server has it");
    }

    #[test]
    fn a_pull_keeps_unsent_edits_and_consent() {
        let mut s = store();
        let confirmed = ServerMemory {
            confirmed_at: Some("2026-11-01T00:00:00Z".into()),
            assistant_consent_at: Some("2026-11-01T00:00:00Z".into()),
            ..server("m1", "2026-11-10T00:00:01Z")
        };
        s.apply_memory_changes("invest", std::slice::from_ref(&confirmed), 0)
            .unwrap();
        s.edit_memory("m1", "Edited here", "preference").unwrap();
        s.set_memory_consent("m1", false).unwrap();
        // Another device's older view of the row arrives before ours is sent.
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                updated_at: "2026-11-10T00:00:02Z".into(),
                ..confirmed
            }],
            0,
        )
        .unwrap();
        let m = s.memory("m1").unwrap();
        assert_eq!(
            (m.text.as_str(), m.kind.as_str()),
            ("Edited here", "preference")
        );
        assert!(
            !m.assistant_may_read,
            "a withdrawal is never undone by a pull"
        );
        assert_eq!(s.memory_cursor().unwrap(), 1);
    }

    #[test]
    fn rejected_withdrawal_still_suppresses_context_after_pull() {
        let mut s = store();
        let row = ServerMemory {
            confirmed_at: Some("2026-11-01T00:00:00Z".into()),
            assistant_consent_at: Some("2026-11-01T00:00:00Z".into()),
            ..server("m1", "2026-11-10T00:00:01Z")
        };
        s.apply_memory_changes("invest", std::slice::from_ref(&row), 0)
            .unwrap();
        s.set_memory_consent("m1", false).unwrap();
        let withdrawal = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_rejected(&withdrawal, "fixture_refusal", None)
            .unwrap();
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                updated_at: "2026-11-10T00:00:02Z".into(),
                ..row
            }],
            0,
        )
        .unwrap();
        assert!(!s.memory("m1").unwrap().assistant_may_read);
        assert_eq!(s.assistant_context(15).unwrap(), Vec::new());
        assert_eq!(s.pending_memory_ops().unwrap(), Vec::new());
        let state: String = s
            .conn
            .query_row(
                "SELECT state FROM memory_outbox WHERE seq = ?1",
                [withdrawal.seq],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(state, "rejected");
    }

    #[test]
    fn rejected_withdrawal_requires_explicit_retry_before_new_grant() {
        let s = store();
        let id = s.remember("invest", &typed("Synthetic")).unwrap();
        let create = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_done(&create, None).unwrap();
        s.set_memory_consent(&id, false).unwrap();
        let withdrawal = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_rejected(&withdrawal, "fixture_refusal", None)
            .unwrap();
        assert!(matches!(
            s.set_memory_consent(&id, true),
            Err(CoreError::InvalidMemory)
        ));
        assert_eq!(ops(&s), Vec::<&str>::new());
        s.set_memory_consent(&id, false).unwrap();
        let retried = s.pending_memory_ops().unwrap().remove(0);
        assert_eq!(retried.seq, withdrawal.seq);
        assert_ne!(retried.op.operation_id(), withdrawal.op.operation_id());
        assert!(!s.memory(&id).unwrap().assistant_may_read);
        assert!(matches!(
            s.set_memory_consent(&id, true),
            Err(CoreError::InvalidMemory)
        ));
        s.memory_op_done(&retried, None).unwrap();
        s.set_memory_consent(&id, true).unwrap();
        assert_eq!(ops(&s), ["consent"]);
    }

    #[test]
    fn local_revoke_all_stays_pending_even_if_a_withdrawal_was_rejected() {
        let s = store();
        let id = s.remember("invest", &typed("Synthetic")).unwrap();
        let create = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_done(&create, None).unwrap();
        s.set_memory_consent(&id, false).unwrap();
        let withdrawal = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_rejected(&withdrawal, "fixture_refusal", None)
            .unwrap();
        s.revoke_all_memory_consent().unwrap();
        let pending = s.pending_memory_ops().unwrap();
        assert_eq!(pending.len(), 1);
        assert!(matches!(pending[0].op, MemoryOp::RevokeAll { .. }));
        assert!(!s.memory(&id).unwrap().assistant_may_read);
    }

    #[test]
    fn rejected_deletion_does_not_restore_content_from_a_pull() {
        let mut s = store();
        let row = ServerMemory {
            confirmed_at: Some("2026-11-01T00:00:00Z".into()),
            assistant_consent_at: Some("2026-11-01T00:00:00Z".into()),
            ..server("m1", "2026-11-10T00:00:01Z")
        };
        s.apply_memory_changes("invest", std::slice::from_ref(&row), 0)
            .unwrap();
        s.forget_memory("m1").unwrap();
        let deletion = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_rejected(&deletion, "fixture_refusal", None)
            .unwrap();
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                updated_at: "2026-11-10T00:00:02Z".into(),
                ..row.clone()
            }],
            0,
        )
        .unwrap();
        assert!(matches!(s.memory("m1"), Err(CoreError::MemoryNotFound)));
        assert_eq!(s.assistant_context(15).unwrap(), Vec::new());
        assert_eq!(s.pending_memory_ops().unwrap(), Vec::new());
        let content_free: bool = s
            .conn
            .query_row(
                "SELECT deleted_at IS NOT NULL AND text IS NULL AND embedding IS NULL \
             FROM memories WHERE id = 'm1'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert!(content_free);
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                text: None,
                kind: None,
                deleted_at: Some("2026-11-10T00:00:03Z".into()),
                updated_at: "2026-11-10T00:00:03Z".into(),
                ..row
            }],
            0,
        )
        .unwrap();
        let remaining: i64 = s
            .conn
            .query_row(
                "SELECT count(*) FROM memory_outbox WHERE memory_id = 'm1'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(remaining, 0);
    }

    #[test]
    fn a_rejected_content_patch_still_preserves_member_words_after_a_pull() {
        let mut s = store();
        let row = ServerMemory {
            confirmed_at: Some("2026-11-01T00:00:00Z".into()),
            assistant_consent_at: Some("2026-11-01T00:00:00Z".into()),
            ..server("m1", "2026-11-10T00:00:01Z")
        };
        s.apply_memory_changes("invest", std::slice::from_ref(&row), 0)
            .unwrap();
        s.edit_memory("m1", "The member's current words", "preference")
            .unwrap();
        let patch = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_rejected(&patch, "fixture_refusal", None)
            .unwrap();

        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                text: Some("Older server words".into()),
                updated_at: "2026-11-10T00:00:02Z".into(),
                ..row
            }],
            0,
        )
        .unwrap();
        let memory = s.memory("m1").unwrap();
        assert_eq!(memory.text, "The member's current words");
        assert_eq!(memory.kind, "preference");
        assert_eq!(memory.sync_state, "rejected");
    }

    #[test]
    fn rejected_positive_consent_does_not_change_pulled_state() {
        let mut s = store();
        let row = ServerMemory {
            confirmed_at: Some("2026-11-01T00:00:00Z".into()),
            ..server("m1", "2026-11-10T00:00:01Z")
        };
        s.apply_memory_changes("invest", std::slice::from_ref(&row), 0)
            .unwrap();
        s.set_memory_consent("m1", true).unwrap();
        let grant = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_rejected(&grant, "fixture_refusal", None)
            .unwrap();
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                updated_at: "2026-11-10T00:00:02Z".into(),
                ..row
            }],
            0,
        )
        .unwrap();
        assert!(!s.memory("m1").unwrap().assistant_may_read);
        assert_eq!(s.assistant_context(15).unwrap(), Vec::new());
        assert_eq!(s.pending_memory_ops().unwrap(), Vec::new());
    }

    #[test]
    fn a_pending_confirmation_never_overrides_pulled_revocation() {
        let mut s = store();
        let draft = server("m1", "2026-11-10T00:00:01Z");
        s.apply_memory_changes("invest", std::slice::from_ref(&draft), 0)
            .unwrap();
        s.confirm_memory("m1").unwrap();
        assert!(s.memory("m1").unwrap().assistant_may_read);

        // A still-unconfirmed server row preserves the local confirmation.
        s.apply_memory_changes("invest", std::slice::from_ref(&draft), 0)
            .unwrap();
        assert!(s.memory("m1").unwrap().assistant_may_read);

        // The server confirms, then another device withdraws consent,
        // before our original confirmation leaves the outbox.
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                confirmed_at: Some("2026-11-10T00:00:02Z".into()),
                assistant_consent_at: None,
                updated_at: "2026-11-10T00:00:03Z".into(),
                ..draft
            }],
            0,
        )
        .unwrap();
        let memory = s.memory("m1").unwrap();
        assert!(memory.confirmed);
        assert!(!memory.assistant_may_read);
        assert_eq!(s.assistant_context(15).unwrap(), Vec::new());
        assert_eq!(ops(&s), ["confirm"]);
    }

    #[test]
    fn a_tombstone_from_the_server_removes_the_memory_and_its_queue() {
        let mut s = store();
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                confirmed_at: Some("2026-11-01T00:00:00Z".into()),
                ..server("m1", "2026-11-10T00:00:01Z")
            }],
            0,
        )
        .unwrap();
        s.edit_memory("m1", "Edited", "fact").unwrap();
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                text: None,
                kind: None,
                deleted_at: Some("2026-11-10T00:00:02Z".into()),
                ..server("m1", "2026-11-10T00:00:02Z")
            }],
            0,
        )
        .unwrap();
        assert!(matches!(s.memory("m1"), Err(CoreError::MemoryNotFound)));
        assert_eq!(ops(&s), Vec::<&str>::new());
    }

    #[test]
    fn moving_a_memory_to_the_device_gives_it_a_new_id() {
        let mut s = store();
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                confirmed_at: Some("2026-11-01T00:00:00Z".into()),
                assistant_consent_at: Some("2026-11-01T00:00:00Z".into()),
                ..server("m1", "2026-11-10T00:00:01Z")
            }],
            0,
        )
        .unwrap();
        let local = s.set_memory_device_only("m1", true).unwrap();
        assert_ne!(local, "m1");
        assert_eq!(ops(&s), ["delete"]);
        // The server's tombstone for m1 leaves the device copy alone.
        s.apply_memory_changes(
            "invest",
            &[ServerMemory {
                text: None,
                kind: None,
                deleted_at: Some("2026-11-10T00:00:02Z".into()),
                ..server("m1", "2026-11-10T00:00:02Z")
            }],
            0,
        )
        .unwrap();
        let m = s.memory(&local).unwrap();
        assert!(m.device_only && !m.assistant_may_read);
        assert_eq!(s.set_memory_device_only(&local, false).unwrap(), local);
        assert_eq!(ops(&s), ["create"]);
    }

    #[test]
    fn review_and_expiry_take_a_memory_out_of_context() {
        let s = store();
        let past = "2020-01-01T00:00:00Z";
        let due = s
            .remember(
                "invest",
                &NewMemory {
                    review_at: Some(past.into()),
                    ..typed("Due for review")
                },
            )
            .unwrap();
        s.remember(
            "invest",
            &NewMemory {
                expires_at: Some(past.into()),
                device_only: true,
                ..typed("Lapsed")
            },
        )
        .unwrap();
        s.remember("invest", &typed("Current")).unwrap();
        let ctx: Vec<_> = s
            .assistant_context(15)
            .unwrap()
            .into_iter()
            .map(|m| m.text)
            .collect();
        assert_eq!(ctx, ["Current"]);
        assert_eq!(s.memories_due_for_review().unwrap()[0].id, due);
        assert_eq!(
            s.memories().unwrap().len(),
            2,
            "the lapsed device memory is gone"
        );
        s.answer_memory_review(&due, true).unwrap();
        assert_eq!(
            s.memories_due_for_review().unwrap(),
            Vec::<MemoryView>::new()
        );
        assert_eq!(s.assistant_context(15).unwrap().len(), 2);
        s.answer_memory_review(&due, false).unwrap();
        assert!(matches!(s.memory(&due), Err(CoreError::MemoryNotFound)));
    }

    #[test]
    fn revoke_all_withdraws_every_consent() {
        let s = store();
        s.remember("invest", &typed("One")).unwrap();
        s.remember("invest", &typed("Two")).unwrap();
        s.revoke_all_memory_consent().unwrap();
        assert_eq!(s.assistant_context(15).unwrap(), Vec::<MemoryView>::new());
        assert!(s.memories().unwrap().iter().all(|m| !m.assistant_may_read));
    }

    #[test]
    fn failed_outbox_insert_rolls_back_confirmation() {
        let mut s = store();
        s.apply_memory_changes("invest", &[server("d1", "2026-11-10T00:00:01Z")], 0)
            .unwrap();
        s.conn
            .execute_batch(
                "CREATE TEMP TRIGGER fail_confirm BEFORE INSERT ON memory_outbox
             WHEN NEW.op = 'confirm' BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        assert!(s.confirm_memory("d1").is_err());
        let m = s.memory("d1").unwrap();
        assert!(!m.confirmed && !m.assistant_may_read);
        assert_eq!(ops(&s), Vec::<&str>::new());
        s.conn.execute_batch("DROP TRIGGER fail_confirm").unwrap();
        s.confirm_memory("d1").unwrap();
        assert!(s.memory("d1").unwrap().assistant_may_read);
        assert_eq!(ops(&s), ["confirm"]);
    }

    #[test]
    fn failed_outbox_insert_rolls_back_consent_change() {
        let s = store();
        let id = s.remember("invest", &typed("Fixture")).unwrap();
        s.conn
            .execute_batch(
                "CREATE TEMP TRIGGER fail_consent BEFORE INSERT ON memory_outbox
             WHEN NEW.op = 'consent' BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        assert!(s.set_memory_consent(&id, false).is_err());
        assert!(s.memory(&id).unwrap().assistant_may_read);
        assert_eq!(ops(&s), ["create"]);
        s.conn.execute_batch("DROP TRIGGER fail_consent").unwrap();
        s.set_memory_consent(&id, false).unwrap();
        assert!(!s.memory(&id).unwrap().assistant_may_read);
        assert_eq!(ops(&s), ["create", "consent"]);
    }

    #[test]
    fn failed_revoke_all_outbox_insert_rolls_back_local_withdrawal() {
        let s = store();
        s.remember("invest", &typed("One")).unwrap();
        s.remember("invest", &typed("Two")).unwrap();
        s.conn
            .execute_batch(
                "CREATE TEMP TRIGGER fail_second BEFORE INSERT ON memory_outbox
             WHEN NEW.op = 'revoke_all'
             BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        assert!(s.revoke_all_memory_consent().is_err());
        assert!(s.memories().unwrap().iter().all(|m| m.assistant_may_read));
        assert_eq!(ops(&s), ["create", "create"]);
        s.conn.execute_batch("DROP TRIGGER fail_second").unwrap();
        s.revoke_all_memory_consent().unwrap();
        assert!(s.memories().unwrap().iter().all(|m| !m.assistant_may_read));
        assert_eq!(ops(&s), ["create", "create", "revoke_all"]);
    }

    #[test]
    fn failed_create_outbox_rolls_back_new_memory_and_provenance() {
        let s = store();
        s.conn
            .execute_batch(
                "CREATE TEMP TRIGGER fail_create BEFORE INSERT ON memory_outbox
             WHEN NEW.op = 'create' BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        assert!(s.remember("invest", &typed("New fixture")).is_err());
        assert!(
            s.keep_proposed_memory("invest", "Draft fixture", false, &json!([]))
                .is_err()
        );
        assert_eq!(s.memories().unwrap(), Vec::new());
        assert_eq!(ops(&s), Vec::<&str>::new());
        s.conn.execute_batch("DROP TRIGGER fail_create").unwrap();
        assert!(s.remember("invest", &typed("Retry")).is_ok());
        assert_eq!(ops(&s), ["create"]);
    }

    #[test]
    fn failed_patch_outbox_preserves_text_and_review() {
        let s = store();
        let id = s.remember("invest", &typed("Original")).unwrap();
        let original = s.memory(&id).unwrap();
        s.conn
            .execute_batch(
                "CREATE TEMP TRIGGER fail_patch BEFORE INSERT ON memory_outbox
             WHEN NEW.op = 'patch' BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        assert!(s.edit_memory(&id, "Changed", "plan").is_err());
        assert!(s.answer_memory_review(&id, true).is_err());
        let after = s.memory(&id).unwrap();
        assert_eq!(after.text, original.text);
        assert_eq!(after.review_at, original.review_at);
        assert_eq!(ops(&s), ["create"]);
    }

    #[test]
    fn failed_device_only_move_does_not_leave_duplicate_or_change_scope() {
        let mut s = store();
        let row = ServerMemory {
            confirmed_at: Some("2026-11-10T00:00:01Z".into()),
            assistant_consent_at: Some("2026-11-10T00:00:01Z".into()),
            ..server("m1", "2026-11-10T00:00:01Z")
        };
        s.apply_memory_changes("invest", &[row], 0).unwrap();
        s.conn
            .execute_batch(
                "CREATE TEMP TRIGGER fail_delete BEFORE INSERT ON memory_outbox
             WHEN NEW.op = 'delete' BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        assert!(s.set_memory_device_only("m1", true).is_err());
        assert_eq!(s.memories().unwrap().len(), 1);
        assert!(!s.memory("m1").unwrap().device_only);
        assert_eq!(ops(&s), Vec::<&str>::new());
        s.conn.execute_batch("DROP TRIGGER fail_delete").unwrap();
        let local = s.set_memory_device_only("m1", true).unwrap();
        assert!(s.memory(&local).unwrap().device_only);
        assert_eq!(ops(&s), ["delete"]);
        s.conn
            .execute_batch(
                "CREATE TEMP TRIGGER fail_move_create BEFORE INSERT ON memory_outbox
             WHEN NEW.op = 'create' BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        assert!(s.set_memory_device_only(&local, false).is_err());
        assert!(s.memory(&local).unwrap().device_only);
        assert_eq!(ops(&s), ["delete"]);
    }

    #[test]
    fn the_server_says_another_device_deleted_it() {
        let s = store();
        let id = s.remember("invest", &typed("Doomed")).unwrap();
        let op = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_rejected(&op, "memory_deleted", None).unwrap();
        assert!(matches!(s.memory(&id), Err(CoreError::MemoryNotFound)));
        assert_eq!(ops(&s), Vec::<&str>::new());
    }

    #[test]
    fn failed_ack_cleanup_retains_pending_delete_and_tombstone() {
        let s = store();
        let id = s.remember("invest", &typed("Synthetic")).unwrap();
        let create = s.pending_memory_ops().unwrap().remove(0);
        s.memory_op_done(&create, None).unwrap();
        s.forget_memory(&id).unwrap();
        let delete = s.pending_memory_ops().unwrap().remove(0);
        s.conn
            .execute_batch(
                "CREATE TEMP TRIGGER fail_cleanup BEFORE DELETE ON memories
             BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        assert!(s.memory_op_done(&delete, None).is_err());
        assert_eq!(ops(&s), ["delete"]);
        let tombstone: bool = s
            .conn
            .query_row(
                "SELECT deleted_at IS NOT NULL AND text IS NULL FROM memories WHERE id = ?1",
                [&id],
                |r| r.get(0),
            )
            .unwrap();
        assert!(tombstone);
        s.conn.execute_batch("DROP TRIGGER fail_cleanup").unwrap();
        s.memory_op_done(&delete, None).unwrap();
        assert_eq!(ops(&s), Vec::<&str>::new());
        assert_eq!(s.memories().unwrap(), Vec::new());
    }

    #[test]
    fn failed_remote_tombstone_cleanup_retains_entire_outbox_for_retry() {
        let s = store();
        let id = s.remember("invest", &typed("Synthetic")).unwrap();
        s.edit_memory(&id, "Edited", "fact").unwrap();
        let op = s.pending_memory_ops().unwrap().remove(0);
        s.conn
            .execute_batch(
                "CREATE TEMP TRIGGER fail_cleanup BEFORE DELETE ON memories
             BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        assert!(s.memory_op_rejected(&op, "memory_deleted", None).is_err());
        assert_eq!(ops(&s), ["create", "patch"]);
        s.conn.execute_batch("DROP TRIGGER fail_cleanup").unwrap();
        s.memory_op_rejected(&op, "memory_deleted", None).unwrap();
        assert_eq!(ops(&s), Vec::<&str>::new());
        assert!(matches!(s.memory(&id), Err(CoreError::MemoryNotFound)));
    }

    #[test]
    fn sign_out_wipes_memories_too() {
        let s = store();
        s.remember("invest", &typed("Private")).unwrap();
        s.wipe().unwrap();
        assert_eq!(s.memories().unwrap(), Vec::<MemoryView>::new());
        assert_eq!(ops(&s), Vec::<&str>::new());
    }
}

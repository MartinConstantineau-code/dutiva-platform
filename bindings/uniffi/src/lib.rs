//! `dutiva-uniffi` — the native face of `dutiva-core`, for clients Flutter
//! cannot reach: watchOS and visionOS (Swift), Wear OS and Android XR
//! (Kotlin). It is the same surface as the Flutter bridge
//! (`packages/dutiva_bridge`), adapted to UniFFI: plain records, one error
//! enum, one object. No rule lives here.
//!
//! Every method blocks until the core answers; a sync waits on the network.
//! Clients call from a background thread or coroutine, never the UI thread.

use std::path::Path;
use std::sync::Arc;

use dutiva_core::{CashKind, CoreError};

uniffi::setup_scaffolding!();

/// Why a call failed. Each variant is one message in the client's own
/// en/fr strings; none carries a secret or a row's content.
#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum DutivaError {
    /// Not a positive amount with at most two decimals.
    #[error("invalid_amount")]
    InvalidAmount,
    /// A withdrawal larger than the balance, pending entries included.
    #[error("overdraft")]
    Overdraft,
    /// The account is not on this device.
    #[error("account_not_found")]
    AccountNotFound,
    /// The entry may already be on the server; it can't be cancelled.
    #[error("already_sent")]
    AlreadySent,
    /// A memory that breaks the record's rules.
    #[error("invalid_memory")]
    InvalidMemory,
    /// The memory is not on this device, or it was deleted.
    #[error("memory_not_found")]
    MemoryNotFound,
    /// A check-in that breaks its rules.
    #[error("invalid_checkin")]
    InvalidCheckin,
    /// A message to Mira that cannot be sent, or a proposal no longer pending.
    #[error("invalid_message")]
    InvalidMessage,
    /// A field-guide change that breaks its rules.
    #[error("invalid_guide")]
    InvalidGuide,
    /// The key did not open the database.
    #[error("store_locked")]
    StoreLocked,
    /// Sign in again; nothing on the device is lost.
    #[error("signed_out")]
    SignedOut,
    /// No connection; queued entries stay queued.
    #[error("offline")]
    Offline,
    /// The server refused; `code` says why.
    #[error("rejected: {code}")]
    Rejected { code: String },
    /// The server failed; worth retrying later.
    #[error("server: {code}")]
    Server { code: String },
    /// A local database failure.
    #[error("store: {code}")]
    Store { code: String },
}

impl From<CoreError> for DutivaError {
    fn from(e: CoreError) -> Self {
        match e {
            CoreError::InvalidAmount => Self::InvalidAmount,
            CoreError::Overdraft => Self::Overdraft,
            CoreError::AccountNotFound => Self::AccountNotFound,
            CoreError::AlreadySent => Self::AlreadySent,
            CoreError::InvalidMemory => Self::InvalidMemory,
            CoreError::MemoryNotFound => Self::MemoryNotFound,
            CoreError::InvalidCheckin => Self::InvalidCheckin,
            CoreError::InvalidMessage => Self::InvalidMessage,
            CoreError::InvalidGuide => Self::InvalidGuide,
            CoreError::StoreLocked => Self::StoreLocked,
            CoreError::SignedOut => Self::SignedOut,
            CoreError::Offline => Self::Offline,
            CoreError::Rejected(code) => Self::Rejected { code },
            CoreError::Server(code) => Self::Server { code },
            CoreError::Store(code) => Self::Store { code },
        }
    }
}

type Result<T> = std::result::Result<T, DutivaError>;

/// Deposit or withdrawal.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum CashMove {
    /// Money in.
    Deposit,
    /// Money out.
    Withdrawal,
}

/// One account. Amounts are exact decimal strings; never parse them into
/// a floating-point number.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Account {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub currency: String,
    /// What the server last confirmed.
    pub synced_balance: String,
    /// Synced plus pending entries.
    pub projected_balance: String,
    pub pending_count: u32,
}

/// Cash in one currency across every account. Currencies never mix.
#[derive(Debug, Clone, uniffi::Record)]
pub struct CashTotal {
    pub currency: String,
    pub synced: String,
    pub projected: String,
    pub pending_count: u32,
    pub accounts: u32,
}

/// One ledger line, newest first.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Entry {
    pub id: String,
    pub kind: String,
    pub amount: String,
    pub currency: String,
    pub balance_after: Option<String>,
    pub note: Option<String>,
    /// RFC 3339.
    pub created_at: String,
    /// `synced`, `pending` or `rejected`.
    pub state: String,
    pub error: Option<String>,
    /// Pending and never sent: the client may offer to cancel it.
    pub cancellable: bool,
}

/// What kind of [`MiraEvent`]: a plain enum, so every language gets one.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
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

/// Something Mira proposed in a reply.
#[derive(Debug, Clone, uniffi::Record)]
pub struct MiraProposal {
    /// Its place in the reply, for keeping or declining it.
    pub index: u32,
    /// `memory`, `guide_line`, `exercise`, `screening` or `path`.
    pub kind: String,
    pub content: Option<String>,
    /// For a guide line: `s1`..`s9`, never `s6`.
    pub guide_section: Option<String>,
    /// For a guide line: `sign`, `move`, `reason` or `note`.
    pub guide_kind: Option<String>,
    /// `pending`, `accepted` or `declined`.
    pub status: String,
    /// For a kept memory: `account` or `device`.
    pub scope: Option<String>,
}

/// One event while Mira answers. Fields beyond `kind` are filled as the
/// kind says.
#[derive(Debug, Clone, uniffi::Record)]
pub struct MiraEvent {
    pub kind: MiraEventKind,
    pub text: String,
    pub message_id: Option<String>,
    pub tools: Vec<String>,
    pub proposals: Vec<MiraProposal>,
}

/// One message in the conversation.
#[derive(Debug, Clone, uniffi::Record)]
pub struct MiraMessage {
    pub id: String,
    /// `member` or `mira`.
    pub role: String,
    pub content: String,
    pub created_at: String,
    pub proposals: Vec<MiraProposal>,
}

/// A page of the conversation, oldest first.
#[derive(Debug, Clone, uniffi::Record)]
pub struct MiraPage {
    pub messages: Vec<MiraMessage>,
    /// Earlier messages exist: ask with `before` = the first one's time.
    pub has_more: bool,
}

fn proposal(p: dutiva_core::MiraProposal) -> MiraProposal {
    MiraProposal {
        index: p.index,
        kind: p.kind,
        content: p.content,
        guide_section: p.guide_section,
        guide_kind: p.guide_kind,
        status: p.status,
        scope: p.scope,
    }
}

fn mira_event(e: dutiva_core::MiraEvent) -> MiraEvent {
    use dutiva_core::MiraEvent as E;
    let mut out = MiraEvent {
        kind: MiraEventKind::Restart,
        text: String::new(),
        message_id: None,
        tools: Vec::new(),
        proposals: Vec::new(),
    };
    match e {
        E::Member { message_id } => {
            out.kind = MiraEventKind::Member;
            out.message_id = Some(message_id);
        }
        E::Delta { text } => {
            out.kind = MiraEventKind::Delta;
            out.text = text;
        }
        E::Busy { tools } => {
            out.kind = MiraEventKind::Busy;
            out.tools = tools;
        }
        E::Restart => {}
        E::Replace { text } => {
            out.kind = MiraEventKind::Replace;
            out.text = text;
        }
        E::Done {
            message_id,
            proposals,
        } => {
            out.kind = MiraEventKind::Done;
            out.message_id = Some(message_id);
            out.proposals = proposals.into_iter().map(proposal).collect();
        }
    }
    out
}

fn mira_page(p: dutiva_core::MiraPage) -> MiraPage {
    MiraPage {
        messages: p
            .messages
            .into_iter()
            .map(|m| MiraMessage {
                id: m.id,
                role: m.role,
                content: m.content,
                created_at: m.created_at,
                proposals: m.proposals.into_iter().map(proposal).collect(),
            })
            .collect(),
        has_more: p.has_more,
    }
}

/// Receives Mira's answer as it streams. Return false to stop reading.
#[uniffi::export(with_foreign)]
pub trait MiraListener: Send + Sync {
    /// One event; false stops the stream.
    fn on_event(&self, event: MiraEvent) -> bool;
}

/// One field-guide line.
#[derive(Debug, Clone, uniffi::Record)]
pub struct GuideLine {
    pub id: String,
    /// `s1`..`s9`.
    pub section: String,
    /// `sign`, `move`, `reason`, `note` or `letter`.
    pub kind: String,
    pub body: String,
    /// For a day-modes line (s4): `full`, `steady` or `low`.
    pub mode: Option<String>,
    /// `member`, or `mira_proposed` for a line taken from Mira.
    pub source: String,
    /// Not affirmed for 120 days: ask "Still true?".
    pub still_true_due: bool,
    pub pending_sync: bool,
}

/// The field guide: every live line in order, and the sections Mira may
/// read (never `s6`).
#[derive(Debug, Clone, uniffi::Record)]
pub struct Guide {
    pub lines: Vec<GuideLine>,
    pub shared: Vec<String>,
}

fn guide_view(g: dutiva_core::GuideView) -> Guide {
    Guide {
        lines: g
            .lines
            .into_iter()
            .map(|l| GuideLine {
                id: l.id,
                section: l.section,
                kind: l.kind,
                body: l.body,
                mode: l.mode,
                source: l.source,
                still_true_due: l.still_true_due,
                pending_sync: l.pending_sync,
            })
            .collect(),
        shared: g.shared,
    }
}

/// One day's check-in (Wellness): how the member is arriving, in their
/// own words. Mood and energy are 1 to 5; the app shows words, never the
/// number.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Checkin {
    /// `YYYY-MM-DD`, the member's own calendar day.
    pub day: String,
    pub mood: Option<u8>,
    pub energy: Option<u8>,
    pub note: Option<String>,
    /// `full`, `steady` or `low`, when the member picked one.
    pub day_mode: Option<String>,
    /// Saved here; the server does not have this version yet.
    pub pending_sync: bool,
    /// The server refused this version, with its code; saving again retries.
    pub refused: Option<String>,
}

fn checkin(c: dutiva_core::CheckinView) -> Checkin {
    Checkin {
        day: c.day,
        mood: c.mood,
        energy: c.energy,
        note: c.note,
        day_mode: c.day_mode,
        pending_sync: c.pending_sync,
        refused: c.refused,
    }
}

/// One memory (docs/specs/memory-record.md). Tombstones are never shown.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Memory {
    pub id: String,
    /// fact, preference, goal, plan, philosophy, pattern or event.
    pub kind: String,
    pub subject_kind: Option<String>,
    pub subject_ref: Option<String>,
    pub text: String,
    /// `member_entered`, `model_proposed` or `imported`.
    pub source: String,
    pub device_only: bool,
    pub assistant_may_read: bool,
    /// False for a draft the model proposed.
    pub confirmed: bool,
    pub review_at: Option<String>,
    pub expires_at: Option<String>,
    pub created_at: String,
    pub pending_sync: bool,
}

/// A memory the member writes, or carries in from another Dutiva app.
#[derive(Debug, Clone, uniffi::Record)]
pub struct NewMemory {
    pub text: String,
    pub kind: String,
    pub subject_kind: Option<String>,
    pub subject_ref: Option<String>,
    pub device_only: bool,
    pub assistant_may_read: bool,
    pub review_at: Option<String>,
    pub expires_at: Option<String>,
    /// Carried in (ADR-0002): stored as `imported`, with no assistant consent.
    pub imported: bool,
}

fn memory(m: dutiva_core::MemoryView) -> Memory {
    Memory {
        id: m.id,
        kind: m.kind,
        subject_kind: m.subject_kind,
        subject_ref: m.subject_ref,
        text: m.text,
        source: m.source,
        device_only: m.device_only,
        assistant_may_read: m.assistant_may_read,
        confirmed: m.confirmed,
        review_at: m.review_at,
        expires_at: m.expires_at,
        created_at: m.created_at,
        pending_sync: m.pending_sync,
    }
}

/// What a sync did.
#[derive(Debug, Clone, uniffi::Record)]
pub struct SyncResult {
    pub pushed: u32,
    pub rejected: u32,
    pub accounts: u32,
    pub events: u32,
}

/// The core for one product on one device. Thread-safe; hold one for the
/// app's lifetime.
#[derive(uniffi::Object)]
pub struct DutivaCore(dutiva_core::Core);

#[uniffi::export]
impl DutivaCore {
    /// Opens (or creates) the encrypted database. `key` is 32 random bytes
    /// the app keeps in the platform's secure store (Keychain, Keystore).
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core =
            dutiva_core::Core::open_supabase(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// The seeded, always-offline preview book (two CAD accounts). For
    /// SwiftUI and Compose previews, demos and binding checks.
    ///
    /// # Errors
    /// A store failure.
    #[uniffi::constructor]
    pub fn preview() -> Result<Arc<Self>> {
        Ok(Arc::new(Self(dutiva_core::Core::open_preview()?)))
    }

    /// Wellness's core: its own account and memory vault, no cash ledger
    /// (ADR-0002). Give it a database file and key of its own.
    ///
    /// # Errors
    /// `StoreLocked` for a wrong or malformed key.
    #[uniffi::constructor]
    pub fn open_wellness(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<Arc<Self>> {
        let key: [u8; 32] = key.try_into().map_err(|_| DutivaError::StoreLocked)?;
        let core =
            dutiva_core::Core::open_wellness(Path::new(&db_path), &key, &supabase_url, &anon_key)?;
        Ok(Arc::new(Self(core)))
    }

    /// Wellness's seeded, always-offline preview vault: sample memories in
    /// every state, no ledger, nobody signed in.
    ///
    /// # Errors
    /// A store failure.
    #[uniffi::constructor]
    pub fn wellness_preview() -> Result<Arc<Self>> {
        Ok(Arc::new(Self(dutiva_core::Core::open_wellness_preview()?)))
    }

    /// Emails a sign-in code (invite-only).
    ///
    /// # Errors
    /// `Offline`, `Rejected`.
    pub fn request_code(&self, email: String) -> Result<()> {
        Ok(self.0.request_code(&email)?)
    }

    /// Signs in with the emailed code.
    ///
    /// # Errors
    /// `Rejected` for a wrong or expired code.
    pub fn verify_code(&self, email: String, code: String) -> Result<()> {
        Ok(self.0.verify_code(&email, &code)?)
    }

    /// The signed-in email, if any. Works offline.
    ///
    /// # Errors
    /// A store failure.
    pub fn signed_in_email(&self) -> Result<Option<String>> {
        Ok(self.0.signed_in_email()?)
    }

    /// Signs out and erases this device's copy, unsynced entries included.
    ///
    /// # Errors
    /// A store failure.
    pub fn sign_out(&self) -> Result<()> {
        Ok(self.0.sign_out()?)
    }

    /// Accounts with synced and projected balances.
    ///
    /// # Errors
    /// A store failure.
    pub fn accounts(&self) -> Result<Vec<Account>> {
        Ok(self
            .0
            .accounts()?
            .into_iter()
            .map(|a| Account {
                id: a.id,
                name: a.name,
                kind: a.kind,
                currency: a.currency,
                synced_balance: a.synced_balance,
                projected_balance: a.projected_balance,
                pending_count: a.pending_count,
            })
            .collect())
    }

    /// Cash per currency across every account.
    ///
    /// # Errors
    /// A store failure.
    pub fn cash_totals(&self) -> Result<Vec<CashTotal>> {
        Ok(self
            .0
            .cash_totals()?
            .into_iter()
            .map(|t| CashTotal {
                currency: t.currency,
                synced: t.synced,
                projected: t.projected,
                pending_count: t.pending_count,
                accounts: t.accounts,
            })
            .collect())
    }

    /// One account's ledger, newest first.
    ///
    /// # Errors
    /// `AccountNotFound`, a store failure.
    pub fn entries(&self, account_id: String) -> Result<Vec<Entry>> {
        Ok(self
            .0
            .entries(&account_id)?
            .into_iter()
            .map(|e| Entry {
                id: e.id,
                kind: e.kind,
                amount: e.amount,
                currency: e.currency,
                balance_after: e.balance_after,
                note: e.note,
                created_at: e.created_at,
                state: e.state,
                error: e.error,
                cancellable: e.cancellable,
            })
            .collect())
    }

    /// Records a deposit or withdrawal on the device; pending until the
    /// next sync. Returns the entry's id.
    ///
    /// # Errors
    /// `InvalidAmount`, `Overdraft`, `AccountNotFound`.
    pub fn record_cash(
        &self,
        account_id: String,
        kind: CashMove,
        amount: String,
        note: Option<String>,
    ) -> Result<String> {
        let kind = match kind {
            CashMove::Deposit => CashKind::Deposit,
            CashMove::Withdrawal => CashKind::Withdrawal,
        };
        Ok(self
            .0
            .record_cash(&account_id, kind, &amount, note.as_deref())?)
    }

    /// Takes back an entry that has never left the device.
    ///
    /// # Errors
    /// `AlreadySent` once the server may hold it.
    pub fn cancel_pending(&self, op_id: String) -> Result<()> {
        Ok(self.0.cancel_pending(&op_id)?)
    }

    /// Clears a refused entry after the member has seen why.
    ///
    /// # Errors
    /// A store failure.
    pub fn dismiss_rejected(&self, op_id: String) -> Result<()> {
        Ok(self.0.dismiss_rejected(&op_id)?)
    }

    /// RFC 3339 time of the last complete sync.
    ///
    /// # Errors
    /// A store failure.
    pub fn last_sync_at(&self) -> Result<Option<String>> {
        Ok(self.0.last_sync_at()?)
    }

    // ── memories ──────────────────────────────────────────────────────

    /// Live memories, newest first, drafts included.
    ///
    /// # Errors
    /// A store failure.
    pub fn memories(&self) -> Result<Vec<Memory>> {
        Ok(self.0.memories()?.into_iter().map(memory).collect())
    }

    /// One live memory.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn memory(&self, id: String) -> Result<Memory> {
        Ok(memory(self.0.memory(&id)?))
    }

    /// Writes a memory the member typed or carried in; returns its id.
    ///
    /// # Errors
    /// `InvalidMemory`.
    pub fn remember(&self, new: NewMemory) -> Result<String> {
        Ok(self.0.remember(&dutiva_core::NewMemory {
            text: new.text,
            kind: new.kind,
            subject_kind: new.subject_kind,
            subject_ref: new.subject_ref,
            device_only: new.device_only,
            assistant_may_read: new.assistant_may_read,
            review_at: new.review_at,
            expires_at: new.expires_at,
            imported: new.imported,
        })?)
    }

    /// Changes a memory's words and kind.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn edit_memory(&self, id: String, text: String, kind: String) -> Result<()> {
        Ok(self.0.edit_memory(&id, &text, &kind)?)
    }

    /// Confirms a draft the model proposed, with consent.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn confirm_memory(&self, id: String) -> Result<()> {
        Ok(self.0.confirm_memory(&id)?)
    }

    /// Declines a draft: it is deleted.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn decline_memory(&self, id: String) -> Result<()> {
        Ok(self.0.decline_memory(&id)?)
    }

    /// Lets the assistant read a memory, or stops it.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn set_memory_consent(&self, id: String, allow: bool) -> Result<()> {
        Ok(self.0.set_memory_consent(&id, allow)?)
    }

    /// Withdraws the assistant's access to every memory.
    ///
    /// # Errors
    /// A store failure.
    pub fn revoke_all_memory_consent(&self) -> Result<()> {
        Ok(self.0.revoke_all_memory_consent()?)
    }

    /// Moves a memory to this device only, or back; returns its id afterwards.
    ///
    /// # Errors
    /// `MemoryNotFound`, `InvalidMemory`.
    pub fn set_memory_device_only(&self, id: String, device_only: bool) -> Result<String> {
        Ok(self.0.set_memory_device_only(&id, device_only)?)
    }

    /// Deletes a memory everywhere.
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn forget_memory(&self, id: String) -> Result<()> {
        Ok(self.0.forget_memory(&id)?)
    }

    /// Memories waiting for "still true?".
    ///
    /// # Errors
    /// A store failure.
    pub fn memories_due_for_review(&self) -> Result<Vec<Memory>> {
        Ok(self
            .0
            .memories_due_for_review()?
            .into_iter()
            .map(memory)
            .collect())
    }

    /// The member's answer to "still true?".
    ///
    /// # Errors
    /// `MemoryNotFound`.
    pub fn answer_memory_review(&self, id: String, still_true: bool) -> Result<()> {
        Ok(self.0.answer_memory_review(&id, still_true)?)
    }

    /// What the assistant may read, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn assistant_context(&self, limit: u32) -> Result<Vec<Memory>> {
        Ok(self
            .0
            .assistant_context(limit)?
            .into_iter()
            .map(memory)
            .collect())
    }

    // ── check-ins (Wellness) ─────────────────────────────────────────

    /// The check-in for `day` (`YYYY-MM-DD`), if there is one.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day.
    pub fn checkin(&self, day: String) -> Result<Option<Checkin>> {
        Ok(self.0.checkin(&day)?.map(checkin))
    }

    /// The device's recent check-ins, newest day first.
    ///
    /// # Errors
    /// A store failure.
    pub fn recent_checkins(&self) -> Result<Vec<Checkin>> {
        Ok(self.0.recent_checkins()?.into_iter().map(checkin).collect())
    }

    /// Saves `day`'s check-in, replacing its mood, energy and note.
    ///
    /// # Errors
    /// `InvalidCheckin`: a bad day, a scale outside 1 to 5, nothing said,
    /// or a product without check-ins.
    pub fn save_checkin(
        &self,
        day: String,
        mood: Option<u8>,
        energy: Option<u8>,
        note: Option<String>,
    ) -> Result<Checkin> {
        Ok(checkin(self.0.save_checkin(
            &day,
            mood,
            energy,
            note.as_deref(),
        )?))
    }

    // ── the field guide (Wellness) ───────────────────────────────────

    /// The member's field guide.
    ///
    /// # Errors
    /// A store failure.
    pub fn guide(&self) -> Result<Guide> {
        Ok(guide_view(self.0.guide()?))
    }

    /// Adds a line in the member's words; returns its id. `kind` defaults
    /// to the section's first, `mode` (s4 only) to steady.
    ///
    /// # Errors
    /// `InvalidGuide`.
    pub fn add_guide_line(
        &self,
        section: String,
        kind: Option<String>,
        body: String,
        mode: Option<String>,
    ) -> Result<String> {
        Ok(self
            .0
            .add_guide_line(&section, kind.as_deref(), &body, mode.as_deref())?)
    }

    /// Changes a line's words and kind; new words re-affirm it.
    ///
    /// # Errors
    /// `InvalidGuide`.
    pub fn edit_guide_line(&self, id: String, body: String, kind: String) -> Result<()> {
        Ok(self.0.edit_guide_line(&id, &body, &kind)?)
    }

    /// "Still true?" — yes.
    ///
    /// # Errors
    /// `InvalidGuide` for a line that is gone.
    pub fn affirm_guide_line(&self, id: String) -> Result<()> {
        Ok(self.0.affirm_guide_line(&id)?)
    }

    /// Removes a line (archived).
    ///
    /// # Errors
    /// `InvalidGuide` for a line that is gone.
    pub fn remove_guide_line(&self, id: String) -> Result<()> {
        Ok(self.0.remove_guide_line(&id)?)
    }

    /// Lets Mira read a section, or stops her (never `s6`).
    ///
    /// # Errors
    /// `InvalidGuide`.
    pub fn set_guide_section_shared(&self, section: String, shared: bool) -> Result<()> {
        Ok(self.0.set_guide_section_shared(&section, shared)?)
    }

    /// The day's mode, as the member picks it (`None` clears it).
    ///
    /// # Errors
    /// `InvalidCheckin`.
    pub fn set_day_mode(&self, day: String, mode: Option<String>) -> Result<Checkin> {
        Ok(checkin(self.0.set_day_mode(&day, mode.as_deref())?))
    }

    /// Adds a line Mira proposed, in the member's final words; returns its id.
    ///
    /// # Errors
    /// `InvalidMessage`, `InvalidGuide`, the online errors.
    pub fn keep_mira_guide_line(
        &self,
        message_id: String,
        index: u32,
        body: String,
    ) -> Result<String> {
        Ok(self.0.keep_mira_guide_line(&message_id, index, &body)?)
    }

    // ── Mira (Wellness) ──────────────────────────────────────────────

    /// The member's conversation with Mira (the newest, or a new one).
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`; `InvalidMessage` without Mira.
    pub fn mira_thread(&self) -> Result<String> {
        Ok(self.0.mira_thread()?)
    }

    /// A page of the conversation, oldest first.
    ///
    /// # Errors
    /// As `mira_thread`.
    pub fn mira_messages(&self, thread_id: String, before: Option<String>) -> Result<MiraPage> {
        Ok(mira_page(
            self.0.mira_messages(&thread_id, before.as_deref())?,
        ))
    }

    /// Sends the member's message and streams Mira's answer to `listener`.
    /// True when the reply is complete, false when the listener stopped it.
    ///
    /// # Errors
    /// `InvalidMessage`, `Rejected` (`rate_limited`), `Server`, `Offline`,
    /// `SignedOut`.
    pub fn mira_send(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        listener: Arc<dyn MiraListener>,
    ) -> Result<bool> {
        Ok(self.0.mira_send(&thread_id, &message, &lang, &mut |e| {
            listener.on_event(mira_event(e))
        })?)
    }

    /// Keeps a memory Mira proposed; returns the memory's id.
    ///
    /// # Errors
    /// `InvalidMessage` when it is not a pending memory proposal.
    pub fn keep_mira_proposal(
        &self,
        message_id: String,
        index: u32,
        device_only: bool,
    ) -> Result<String> {
        Ok(self.0.keep_mira_proposal(&message_id, index, device_only)?)
    }

    /// Declines a proposal.
    ///
    /// # Errors
    /// `InvalidMessage` when it is not pending.
    pub fn decline_mira_proposal(&self, message_id: String, index: u32) -> Result<()> {
        Ok(self.0.decline_mira_proposal(&message_id, index)?)
    }

    /// Sends queued entries in order, then refreshes the device's copy.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn sync(&self) -> Result<SyncResult> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
}

/// The kinds of line a field-guide section takes, the default first.
#[uniffi::export]
#[must_use]
pub fn guide_section_kinds(section: String) -> Vec<String> {
    dutiva_core::guide::section_kinds(&section)
        .iter()
        .map(|k| (*k).to_owned())
        .collect()
}

/// The core's version, for an "about" line.
#[uniffi::export]
#[must_use]
pub fn core_version() -> String {
    dutiva_core::version().to_owned()
}

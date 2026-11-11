//! The Dart face of `dutiva-core`. Every function here runs off the UI
//! thread (flutter_rust_bridge's default), so a network sync never blocks
//! a frame. Types are plain data; errors are a closed enum the app turns
//! into en/fr copy.

use std::path::Path;

use flutter_rust_bridge::frb;

use dutiva_core::{CashKind, CoreError};

/// What kind of failure. A plain enum, so Dart gets a plain enum (no
/// extra code generator); each kind maps to one message in the app.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FailureKind {
    /// Not a positive amount with at most two decimals.
    InvalidAmount,
    /// A withdrawal larger than the balance, pending entries included.
    Overdraft,
    /// The account is not on this device.
    AccountNotFound,
    /// The entry may already be on the server; it can't be cancelled.
    AlreadySent,
    /// A memory that breaks the record's rules (blank, too long, a bad
    /// kind or date, or a change its state does not allow).
    InvalidMemory,
    /// The memory is not on this device, or it was deleted.
    MemoryNotFound,
    /// A check-in that breaks its rules (a bad day, a mood or energy
    /// outside 1 to 5, or nothing said).
    InvalidCheckin,
    /// The database key did not open the file.
    StoreLocked,
    /// Sign in again; nothing on the device is lost.
    SignedOut,
    /// No connection; queued entries stay queued.
    Offline,
    /// The server refused; `code` says why.
    Rejected,
    /// The server failed; worth retrying later.
    Server,
    /// A local database failure.
    Store,
}

/// Why a call failed: thrown as an exception in Dart.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Failure {
    pub kind: FailureKind,
    /// The server's stable code (`overdraft`, `otp_expired`…), or empty.
    pub code: String,
}

impl Failure {
    fn of(kind: FailureKind) -> Self {
        Self {
            kind,
            code: String::new(),
        }
    }
}

impl From<CoreError> for Failure {
    fn from(e: CoreError) -> Self {
        match e {
            CoreError::InvalidAmount => Self::of(FailureKind::InvalidAmount),
            CoreError::Overdraft => Self::of(FailureKind::Overdraft),
            CoreError::AccountNotFound => Self::of(FailureKind::AccountNotFound),
            CoreError::AlreadySent => Self::of(FailureKind::AlreadySent),
            CoreError::InvalidMemory => Self::of(FailureKind::InvalidMemory),
            CoreError::MemoryNotFound => Self::of(FailureKind::MemoryNotFound),
            CoreError::InvalidCheckin => Self::of(FailureKind::InvalidCheckin),
            CoreError::StoreLocked => Self::of(FailureKind::StoreLocked),
            CoreError::SignedOut => Self::of(FailureKind::SignedOut),
            CoreError::Offline => Self::of(FailureKind::Offline),
            CoreError::Rejected(code) => Self {
                kind: FailureKind::Rejected,
                code,
            },
            CoreError::Server(code) => Self {
                kind: FailureKind::Server,
                code,
            },
            CoreError::Store(code) => Self {
                kind: FailureKind::Store,
                code,
            },
        }
    }
}

/// Deposit or withdrawal.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CashMove {
    /// Money in.
    Deposit,
    /// Money out.
    Withdrawal,
}

/// One account on the ledger screen.
#[derive(Debug, Clone)]
pub struct Account {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub currency: String,
    /// What the server last confirmed.
    pub synced_balance: String,
    /// Synced plus pending entries; shown as "after pending entries".
    pub projected_balance: String,
    pub pending_count: u32,
}

/// Cash in one currency across every account. Currencies never mix.
#[derive(Debug, Clone)]
pub struct CashTotal {
    pub currency: String,
    pub synced: String,
    pub projected: String,
    pub pending_count: u32,
    pub accounts: u32,
}

/// One ledger line.
#[derive(Debug, Clone)]
pub struct Entry {
    pub id: String,
    pub kind: String,
    pub amount: String,
    pub currency: String,
    pub balance_after: Option<String>,
    pub note: Option<String>,
    pub created_at: String,
    /// `synced`, `pending` or `rejected`.
    pub state: String,
    pub error: Option<String>,
    /// Pending and never sent: the app may offer to cancel it.
    pub cancellable: bool,
}

/// One day's check-in (Wellness): how the member is arriving, in their
/// own words. Mood and energy are 1 to 5; the app shows words, never the
/// number.
#[derive(Debug, Clone)]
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
#[derive(Debug, Clone)]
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
#[derive(Debug, Clone)]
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
#[derive(Debug, Clone)]
pub struct SyncResult {
    pub pushed: u32,
    pub rejected: u32,
    pub accounts: u32,
    pub events: u32,
}

/// The core for one product on one device. Held by the app for its lifetime.
#[frb(opaque)]
pub struct DutivaCore(dutiva_core::Core);

impl DutivaCore {
    /// Opens (or creates) the encrypted database. `key` is 32 random bytes
    /// the app keeps in the platform's secure store.
    pub fn open(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::Core::open_supabase(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(DutivaCore)
            .map_err(Into::into)
    }

    /// The seeded, always-offline preview book (two CAD accounts, nobody
    /// signed in). For demos and previews; nothing reaches a network.
    pub fn preview() -> Result<DutivaCore, Failure> {
        dutiva_core::Core::open_preview()
            .map(DutivaCore)
            .map_err(Into::into)
    }

    /// Wellness's core: its own account and memory vault, no cash ledger
    /// (ADR-0002). Give it a database file and key of its own.
    pub fn open_wellness(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<DutivaCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::Core::open_wellness(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(DutivaCore)
            .map_err(Into::into)
    }

    /// Wellness's seeded, always-offline preview vault: sample memories in
    /// every state, no ledger, nobody signed in.
    pub fn wellness_preview() -> Result<DutivaCore, Failure> {
        dutiva_core::Core::open_wellness_preview()
            .map(DutivaCore)
            .map_err(Into::into)
    }

    pub fn request_code(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.request_code(&email)?)
    }

    pub fn verify_code(&self, email: String, code: String) -> Result<(), Failure> {
        Ok(self.0.verify_code(&email, &code)?)
    }

    pub fn signed_in_email(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.signed_in_email()?)
    }

    pub fn sign_out(&self) -> Result<(), Failure> {
        Ok(self.0.sign_out()?)
    }

    pub fn accounts(&self) -> Result<Vec<Account>, Failure> {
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

    pub fn entries(&self, account_id: String) -> Result<Vec<Entry>, Failure> {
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

    pub fn record_cash(
        &self,
        account_id: String,
        kind: CashMove,
        amount: String,
        note: Option<String>,
    ) -> Result<String, Failure> {
        let kind = match kind {
            CashMove::Deposit => CashKind::Deposit,
            CashMove::Withdrawal => CashKind::Withdrawal,
        };
        Ok(self
            .0
            .record_cash(&account_id, kind, &amount, note.as_deref())?)
    }

    pub fn cash_totals(&self) -> Result<Vec<CashTotal>, Failure> {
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

    /// Takes back an entry that has never left the device.
    pub fn cancel_pending(&self, op_id: String) -> Result<(), Failure> {
        Ok(self.0.cancel_pending(&op_id)?)
    }

    pub fn dismiss_rejected(&self, op_id: String) -> Result<(), Failure> {
        Ok(self.0.dismiss_rejected(&op_id)?)
    }

    pub fn last_sync_at(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.last_sync_at()?)
    }

    // ── memories ──────────────────────────────────────────────────────

    pub fn memories(&self) -> Result<Vec<Memory>, Failure> {
        Ok(self.0.memories()?.into_iter().map(memory).collect())
    }

    pub fn memory(&self, id: String) -> Result<Memory, Failure> {
        Ok(memory(self.0.memory(&id)?))
    }

    pub fn remember(&self, new: NewMemory) -> Result<String, Failure> {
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

    pub fn edit_memory(&self, id: String, text: String, kind: String) -> Result<(), Failure> {
        Ok(self.0.edit_memory(&id, &text, &kind)?)
    }

    pub fn confirm_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.confirm_memory(&id)?)
    }

    pub fn decline_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.decline_memory(&id)?)
    }

    pub fn set_memory_consent(&self, id: String, allow: bool) -> Result<(), Failure> {
        Ok(self.0.set_memory_consent(&id, allow)?)
    }

    pub fn revoke_all_memory_consent(&self) -> Result<(), Failure> {
        Ok(self.0.revoke_all_memory_consent()?)
    }

    /// Returns the memory's id afterwards: moving it to the device gives it a new one.
    pub fn set_memory_device_only(&self, id: String, device_only: bool) -> Result<String, Failure> {
        Ok(self.0.set_memory_device_only(&id, device_only)?)
    }

    pub fn forget_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.forget_memory(&id)?)
    }

    pub fn memories_due_for_review(&self) -> Result<Vec<Memory>, Failure> {
        Ok(self
            .0
            .memories_due_for_review()?
            .into_iter()
            .map(memory)
            .collect())
    }

    pub fn answer_memory_review(&self, id: String, still_true: bool) -> Result<(), Failure> {
        Ok(self.0.answer_memory_review(&id, still_true)?)
    }

    pub fn assistant_context(&self, limit: u32) -> Result<Vec<Memory>, Failure> {
        Ok(self
            .0
            .assistant_context(limit)?
            .into_iter()
            .map(memory)
            .collect())
    }

    // ── check-ins (Wellness) ─────────────────────────────────────────

    /// The check-in for `day` (`YYYY-MM-DD`), if there is one.
    pub fn checkin(&self, day: String) -> Result<Option<Checkin>, Failure> {
        Ok(self.0.checkin(&day)?.map(checkin))
    }

    /// The device's recent check-ins, newest day first.
    pub fn recent_checkins(&self) -> Result<Vec<Checkin>, Failure> {
        Ok(self.0.recent_checkins()?.into_iter().map(checkin).collect())
    }

    /// Saves `day`'s check-in, replacing its mood, energy and note.
    pub fn save_checkin(
        &self,
        day: String,
        mood: Option<u8>,
        energy: Option<u8>,
        note: Option<String>,
    ) -> Result<Checkin, Failure> {
        Ok(checkin(self.0.save_checkin(
            &day,
            mood,
            energy,
            note.as_deref(),
        )?))
    }

    pub fn sync(&self) -> Result<SyncResult, Failure> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
}

/// The core's version, for the app's "about" line.
#[frb(sync)]
#[must_use]
pub fn core_version() -> String {
    dutiva_core::version().to_owned()
}

#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

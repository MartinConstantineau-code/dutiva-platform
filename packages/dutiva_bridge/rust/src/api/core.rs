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

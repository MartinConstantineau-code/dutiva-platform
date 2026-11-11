//! What the core needs from a backend, as a trait: the sync engine is
//! tested against a fake, and the real implementation ([`crate::supabase`])
//! is the only code that speaks HTTP.

use serde::{Deserialize, Serialize};

use crate::error::Result;
use crate::ledger::{PendingCash, ServerAccount, ServerCashEvent};

/// A signed-in session. Stored only inside the encrypted database.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Session {
    /// Short-lived bearer token.
    pub access_token: String,
    /// Long-lived token that renews the access token.
    pub refresh_token: String,
    /// Unix seconds when the access token expires.
    pub expires_at: i64,
    /// The auth user id (rows are scoped to it by RLS on the server).
    pub user_id: String,
    /// The email the member signed in with.
    pub email: String,
}

/// The backend, as the core sees it.
///
/// Error contract: [`crate::CoreError::Offline`] for anything where the
/// request may or may not have arrived (the op is retried with the same
/// id); [`crate::CoreError::SignedOut`] for an expired or revoked token;
/// [`crate::CoreError::Rejected`] for a definitive refusal with a stable
/// code; [`crate::CoreError::Server`] for a server-side failure worth
/// retrying later.
pub trait Remote: Send + Sync {
    /// Which product's vault this backend holds: `invest` or `wellness`.
    /// Every memory written through it carries this domain, and only
    /// Invest's has a cash ledger.
    fn domain(&self) -> &'static str {
        "invest"
    }

    /// Emails a one-time sign-in code. Invite-only: unknown emails get none.
    ///
    /// # Errors
    /// See the trait's error contract.
    fn request_code(&self, email: &str) -> Result<()>;

    /// Exchanges the emailed code for a session.
    ///
    /// # Errors
    /// See the trait's error contract.
    fn verify_code(&self, email: &str, code: &str) -> Result<Session>;

    /// Renews a session.
    ///
    /// # Errors
    /// See the trait's error contract.
    fn refresh(&self, refresh_token: &str) -> Result<Session>;

    /// Posts one queued cash entry. The server applies each `op_id` once,
    /// so sending the same op again is safe.
    ///
    /// # Errors
    /// See the trait's error contract.
    fn record_cash(&self, access_token: &str, op: &PendingCash) -> Result<()>;

    /// The caller's accounts.
    ///
    /// # Errors
    /// See the trait's error contract.
    fn fetch_accounts(&self, access_token: &str) -> Result<Vec<ServerAccount>>;

    /// The caller's most recent cash events, newest first.
    ///
    /// # Errors
    /// See the trait's error contract.
    fn fetch_cash_events(&self, access_token: &str, limit: u32) -> Result<Vec<ServerCashEvent>>;

    /// Sends one queued memory change. Each op is idempotent on its own
    /// (docs/specs/memory-record.md, section 6), so a resend is safe.
    /// `Rejected("memory_deleted")` means the memory is a tombstone there.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "memory")]
    fn push_memory(&self, access_token: &str, op: &crate::memory::MemoryOp) -> Result<()>;

    /// The caller's memory changes after the cursor `(since_at, since_id)`,
    /// tombstones included, ordered by `(updated_at, id)`, at most `limit`.
    /// `None` starts from the beginning.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "memory")]
    fn fetch_memory_changes(
        &self,
        access_token: &str,
        since_at: Option<&str>,
        since_id: Option<&str>,
        limit: u32,
    ) -> Result<Vec<crate::memory::ServerMemory>>;

    /// Saves one day's check-in (Wellness), replacing its mood, energy and
    /// note and keeping its day mode. One row per member per day, so a
    /// resend is safe.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "checkin")]
    fn push_checkin(&self, access_token: &str, checkin: &crate::checkin::CheckinPush)
    -> Result<()>;

    /// The caller's latest check-ins, newest day first, at most `limit`.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "checkin")]
    fn fetch_checkins(
        &self,
        access_token: &str,
        limit: u32,
    ) -> Result<Vec<crate::checkin::ServerCheckin>>;
}

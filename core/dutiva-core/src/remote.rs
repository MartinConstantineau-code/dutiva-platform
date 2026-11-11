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

    /// Saves the day's mode only (`None` clears it), as the web's
    /// `setDayMode` does: the day's words are untouched.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "guide")]
    fn push_day_mode(&self, access_token: &str, day: &str, mode: Option<&str>) -> Result<()> {
        let _ = (access_token, day, mode);
        Err(crate::CoreError::Offline)
    }

    /// Saves one field-guide line (an upsert by id that writes only the
    /// columns the app edits).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "guide")]
    fn push_guide_line(
        &self,
        access_token: &str,
        line: &crate::guide::GuideLinePush,
    ) -> Result<()> {
        let _ = (access_token, line);
        Err(crate::CoreError::Offline)
    }

    /// Saves whether Mira may read a section.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "guide")]
    fn push_guide_section(
        &self,
        access_token: &str,
        section: &str,
        mira_shared_at: Option<&str>,
    ) -> Result<()> {
        let _ = (access_token, section, mira_shared_at);
        Err(crate::CoreError::Offline)
    }

    /// The member's live guide lines and section switches.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "guide")]
    fn fetch_guide(
        &self,
        access_token: &str,
    ) -> Result<(
        Vec<crate::guide::ServerGuideLine>,
        Vec<crate::guide::ServerGuideSection>,
    )> {
        let _ = access_token;
        Err(crate::CoreError::Offline)
    }

    /// The member's newest conversation with Mira, or a new one; its id.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "mira")]
    fn mira_thread(&self, access_token: &str) -> Result<String> {
        let _ = access_token;
        Err(crate::CoreError::Offline)
    }

    /// A thread's messages, newest first, at most `limit`, before the
    /// time `before` when given.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "mira")]
    fn mira_messages(
        &self,
        access_token: &str,
        thread_id: &str,
        limit: u32,
        before: Option<&str>,
    ) -> Result<Vec<crate::mira::ServerMiraMessage>> {
        let _ = (access_token, thread_id, limit, before);
        Err(crate::CoreError::Offline)
    }

    /// Sends one message and streams the reply to `on_event` (which
    /// returns false to stop). `report` learns the stored member message's
    /// id as soon as the server gives it, even if the send then fails.
    ///
    /// # Errors
    /// See the trait's error contract; `Rejected` codes `rate_limited`,
    /// `not_a_member`, `thread_not_found`; `Server` codes
    /// `mira_not_configured`, `mira_unavailable`, `mira_failed`.
    #[cfg(feature = "mira")]
    fn mira_send(
        &self,
        access_token: &str,
        thread_id: &str,
        message: &str,
        lang: &str,
        report: &mut crate::mira::SendReport,
        on_event: &mut dyn FnMut(crate::mira::MiraEvent) -> bool,
    ) -> Result<crate::mira::SendEnd> {
        let _ = (access_token, thread_id, message, lang, report, on_event);
        Err(crate::CoreError::Offline)
    }

    /// Deletes one of the member's messages (a turn that failed).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "mira")]
    fn mira_delete_message(&self, access_token: &str, message_id: &str) -> Result<()> {
        let _ = (access_token, message_id);
        Err(crate::CoreError::Offline)
    }

    /// A message's `meta` (its proposals and their answers).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "mira")]
    fn mira_message_meta(&self, access_token: &str, message_id: &str) -> Result<serde_json::Value> {
        let _ = (access_token, message_id);
        Err(crate::CoreError::Offline)
    }

    /// Replaces a message's `meta`.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "mira")]
    fn mira_set_meta(
        &self,
        access_token: &str,
        message_id: &str,
        meta: &serde_json::Value,
    ) -> Result<()> {
        let _ = (access_token, message_id, meta);
        Err(crate::CoreError::Offline)
    }
}

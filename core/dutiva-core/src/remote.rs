//! What the core needs from a backend, as a trait: the sync engine is
//! tested against a fake, and the real implementation ([`crate::supabase`])
//! is the only code that speaks HTTP.

use serde::{Deserialize, Serialize};

use crate::error::Result;
use crate::ledger::{PendingCash, ServerAccount, ServerCashEvent};

/// The `Server` code for a project that has no memory vault yet: its table
/// or functions are not there at all. A sync leaves memories queued on the
/// device and carries on, rather than failing every time (Sync, Memories).
#[cfg(feature = "memory")]
pub(crate) const VAULT_ABSENT: &str = "vault_absent";

/// Who an access token belongs to, as the auth server answers.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AuthUser {
    /// The auth user id (rows are scoped to it by RLS on the server).
    pub id: String,
    /// The email on the account.
    pub email: String,
}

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

/// A Library device row exactly as the backend transports it. Its label is
/// still ciphertext; only the product core opens it with the library key.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct LibraryDeviceRow {
    /// Client-generated device id.
    pub(crate) device_id: String,
    /// PostgreSQL `bytea` hex text as `PostgREST` returns it.
    pub(crate) label_ciphertext: String,
    /// Server registration time.
    pub(crate) registered_at: String,
    /// Server revocation time, when revoked.
    pub(crate) revoked_at: Option<String>,
}

/// One exact hosted Library write envelope. Its operation id, base revision
/// and ciphertext are durably chosen before the first network send.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedWrite {
    pub(crate) operation_id: String,
    pub(crate) target_kind: String,
    pub(crate) target_id: String,
    pub(crate) write_kind: String,
    pub(crate) base_revision: Option<u64>,
    pub(crate) ciphertext_base64: String,
    pub(crate) manifest_id: Option<String>,
}

/// The server's admission answer for [`LibraryHostedWrite`].
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedWriteOutcome {
    pub(crate) outcome: String,
    pub(crate) server_revision: Option<u64>,
}

/// One server-ordered hosted sync row. Its ciphertext remains opaque here.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedFeedRow {
    pub(crate) target_kind: String,
    pub(crate) target_id: String,
    pub(crate) record_version: u16,
    pub(crate) ciphertext_base64: String,
    pub(crate) tombstoned: bool,
    pub(crate) server_revision: u64,
    pub(crate) server_updated_at: String,
}

/// A hosted upload manifest opened under an exact operation id.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedManifest {
    pub(crate) manifest_id: String,
    pub(crate) state: String,
}

/// One chunk declaration in a hosted upload manifest.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedChunkDecl {
    pub(crate) chunk_id: String,
    pub(crate) sealed_bytes: u32,
}

/// The server's answer when signing one chunk upload.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedUploadSign {
    pub(crate) already_present: bool,
    pub(crate) url: Option<String>,
    pub(crate) sealed_bytes: u32,
}

/// The server's answer when signing one hosted rewrite-object upload.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedRewriteSign {
    pub(crate) url: String,
    pub(crate) object_key: String,
    pub(crate) declared_sealed_bytes: u32,
}

/// Exact cleanup evidence for one item before any object mutation is attempted.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedItemCleanupStatus {
    pub(crate) item_id: String,
    pub(crate) item_remaining: u64,
}

/// The server's answer after draining one batch of hosted object cleanup for
/// an item. `item_remaining` is exact durable evidence for that item, while
/// user-wide `remaining` is only operational backlog information.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedObjectCleanup {
    pub(crate) item_remaining: u64,
}

/// The server's answer when signing one chunk download.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedDownloadSign {
    pub(crate) url: String,
    pub(crate) sealed_bytes: u32,
}

/// One bounded page of hosted sync rows.
#[cfg(feature = "shelf")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedFeedPage {
    pub(crate) rows: Vec<LibraryHostedFeedRow>,
    pub(crate) cursor: u64,
    pub(crate) complete: bool,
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

    /// Whose session an access token is. A sign-in link's landing carries
    /// the tokens; asking the auth server who they belong to is what turns
    /// them into a session — an unreadable or expired one is refused.
    ///
    /// # Errors
    /// See the trait's error contract.
    fn get_user(&self, access_token: &str) -> Result<AuthUser>;

    /// Renews a session.
    ///
    /// # Errors
    /// See the trait's error contract.
    fn refresh(&self, refresh_token: &str) -> Result<Session>;

    /// Ends the current auth session server-side. Repeating it is safe: an
    /// already absent session is `SignedOut`, which the caller treats as the
    /// same terminal state before removing its local copy.
    ///
    /// # Errors
    /// See the trait's error contract. Backends without this primitive answer
    /// `Offline` rather than pretending revocation happened.
    fn sign_out(&self, access_token: &str) -> Result<()> {
        let _ = access_token;
        Err(crate::CoreError::Offline)
    }

    /// Registers Library's stable device id under ciphertext the client
    /// durably generated before the first send. Replaying the same pair is
    /// exact; the pair is opaque here and the server never sees its label.
    /// Implementations also make the member's self-serve account row before
    /// the device write, with duplicate provisioning treated as already done.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_register_device(
        &self,
        access_token: &str,
        user_id: &str,
        device_id: &str,
        label_ciphertext_base64: &str,
    ) -> Result<()> {
        let _ = (access_token, user_id, device_id, label_ciphertext_base64);
        Err(crate::CoreError::Offline)
    }

    /// Replaces one active Library device label with client-sealed ciphertext.
    /// The operation id and ciphertext are durable client state, so replaying
    /// them after an uncertain answer is exact; the server never sees the
    /// label. `device_id` is the active caller identity required by the edge.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_rename_device(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        target_device_id: &str,
        label_ciphertext_base64: &str,
    ) -> Result<()> {
        let _ = (
            access_token,
            device_id,
            operation_id,
            target_device_id,
            label_ciphertext_base64,
        );
        Err(crate::CoreError::Offline)
    }

    /// Revokes one Library device registration through exact retry.
    /// `device_id` is the active caller identity required by the edge. This is
    /// access control for the current registration only; it is not key
    /// replacement and carries no key material.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_revoke_device(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        target_device_id: &str,
    ) -> Result<()> {
        let _ = (access_token, device_id, operation_id, target_device_id);
        Err(crate::CoreError::Offline)
    }

    /// Reads one ascending device-id page of Library's registered devices for
    /// the signed-in member. The reference profile's visibility boundary is
    /// member-scoped RLS; a portable profile instead uses `device_id` to read
    /// the protocol export surface. Ciphertext labels stay opaque here.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_devices(
        &self,
        access_token: &str,
        device_id: Option<&str>,
        after_device_id: Option<&str>,
    ) -> Result<Vec<LibraryDeviceRow>> {
        let _ = (access_token, device_id, after_device_id);
        Err(crate::CoreError::Offline)
    }

    /// Reads the server-maintained hosted Library storage gauge for the
    /// signed-in member. As with inventory, `device_id` is required only by
    /// profiles whose metadata surface is device-bound. This is presentation
    /// evidence only; upload admission remains server-enforced.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_hosted_usage(
        &self,
        access_token: &str,
        device_id: Option<&str>,
    ) -> Result<dutiva_types::shelf::LibraryHostedUsage> {
        let _ = (access_token, device_id);
        Err(crate::CoreError::Offline)
    }

    /// Sends one exact hosted Library sync write.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_sync_write(
        &self,
        access_token: &str,
        device_id: &str,
        write: &LibraryHostedWrite,
    ) -> Result<LibraryHostedWriteOutcome> {
        let _ = (access_token, device_id, write);
        Err(crate::CoreError::Offline)
    }

    /// Opens or exactly retries one hosted upload manifest.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_open_upload(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        item_id: &str,
        expected_chunks: u32,
        total_sealed_bytes: u64,
    ) -> Result<LibraryHostedManifest> {
        let _ = (
            access_token,
            device_id,
            operation_id,
            item_id,
            expected_chunks,
            total_sealed_bytes,
        );
        Err(crate::CoreError::Offline)
    }

    /// Declares one deterministic batch of chunks in a hosted manifest.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_add_manifest_chunks(
        &self,
        access_token: &str,
        device_id: &str,
        manifest_id: &str,
        chunks: &[LibraryHostedChunkDecl],
    ) -> Result<u32> {
        let _ = (access_token, device_id, manifest_id, chunks);
        Err(crate::CoreError::Offline)
    }

    /// Signs one chunk upload, or reports hosted deduplication.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_sign_upload(
        &self,
        access_token: &str,
        device_id: &str,
        manifest_id: &str,
        chunk_id: &str,
    ) -> Result<LibraryHostedUploadSign> {
        let _ = (access_token, device_id, manifest_id, chunk_id);
        Err(crate::CoreError::Offline)
    }

    /// Completes one chunk after object evidence or deduplication.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_complete_chunk(
        &self,
        access_token: &str,
        device_id: &str,
        manifest_id: &str,
        chunk_id: &str,
    ) -> Result<u32> {
        let _ = (access_token, device_id, manifest_id, chunk_id);
        Err(crate::CoreError::Offline)
    }

    /// Signs one rewrite-specific object generation for a recompacted hosted
    /// chunk. `operation_id` is durable before first use, making this call
    /// exact-retry safe.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_sign_rewrite(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        chunk_id: &str,
        sealed_bytes: u32,
    ) -> Result<LibraryHostedRewriteSign> {
        let _ = (
            access_token,
            device_id,
            operation_id,
            chunk_id,
            sealed_bytes,
        );
        Err(crate::CoreError::Offline)
    }

    /// Completes one hosted rewrite after object evidence lands. Repeating the
    /// same operation id is exact retry, including after a lost completion
    /// answer.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_complete_rewrite(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        chunk_id: &str,
    ) -> Result<u32> {
        let _ = (access_token, device_id, operation_id, chunk_id);
        Err(crate::CoreError::Offline)
    }

    /// Commits one fully uploaded manifest. The call is idempotent.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_commit_upload(
        &self,
        access_token: &str,
        device_id: &str,
        manifest_id: &str,
    ) -> Result<()> {
        let _ = (access_token, device_id, manifest_id);
        Err(crate::CoreError::Offline)
    }

    /// Puts ciphertext bytes at one short-lived presigned object URL.
    ///
    /// # Errors
    /// `Offline` when the external effect is uncertain; `Server` for a
    /// definite object-service refusal.
    #[cfg(feature = "shelf")]
    fn library_put_object(&self, url: &str, bytes: &[u8]) -> Result<()> {
        let _ = (url, bytes);
        Err(crate::CoreError::Offline)
    }

    /// Reads exact cleanup evidence for a bounded batch of live items. This
    /// lets a device avoid one mutation-shaped endpoint call for every clean
    /// first admission pulled from another device.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_item_cleanup_status(
        &self,
        access_token: &str,
        device_id: &str,
        item_ids: &[String],
    ) -> Result<Vec<LibraryHostedItemCleanupStatus>> {
        let _ = (access_token, device_id, item_ids);
        Err(crate::CoreError::Offline)
    }

    /// Prepares and drains one batch of hosted object cleanup for a tombstoned
    /// or replacement-updated item. Object keys and deletion rows are
    /// deterministic server evidence,
    /// so a lost response is retried by repeating the same item-scoped call.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_delete_item_chunks(
        &self,
        access_token: &str,
        device_id: &str,
        item_id: &str,
    ) -> Result<LibraryHostedObjectCleanup> {
        let _ = (access_token, device_id, item_id);
        Err(crate::CoreError::Offline)
    }

    /// Signs one hosted ciphertext chunk download. Download signing is a
    /// read capability, not a mutation, so it needs no exact operation id.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_sign_download(
        &self,
        access_token: &str,
        device_id: &str,
        chunk_id: &str,
    ) -> Result<LibraryHostedDownloadSign> {
        let _ = (access_token, device_id, chunk_id);
        Err(crate::CoreError::Offline)
    }

    /// Gets ciphertext bytes at one short-lived presigned object URL. The
    /// response is bounded by Library's maximum sealed chunk size.
    ///
    /// # Errors
    /// `Offline` when the object read is uncertain; `Server` for a definite
    /// object-service refusal or an over-sized/malformed answer.
    #[cfg(feature = "shelf")]
    fn library_get_object(&self, url: &str) -> Result<Vec<u8>> {
        let _ = url;
        Err(crate::CoreError::Offline)
    }

    /// Admits or exactly resumes Library account erasure. `operation_id` is
    /// the stable bearer receipt credential after the auth session is gone.
    ///
    /// # Errors
    /// See the trait's error contract. `Server("erasure_incomplete")` is a
    /// post-commit cleanup failure, not uncertainty about whether erasure began.
    #[cfg(feature = "shelf")]
    fn library_erase_account(&self, access_token: &str, operation_id: &str) -> Result<bool> {
        let _ = (access_token, operation_id);
        Err(crate::CoreError::Offline)
    }

    /// Reads one bounded hosted Library sync page after `cursor`.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "shelf")]
    fn library_sync_feed(
        &self,
        access_token: &str,
        device_id: &str,
        cursor: u64,
        limit: u32,
    ) -> Result<LibraryHostedFeedPage> {
        let _ = (access_token, device_id, cursor, limit);
        Err(crate::CoreError::Offline)
    }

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

    /// Everything the portfolio reads (Invest): holdings, their prices,
    /// exchange rates, the whole book's daily values and the market
    /// index's closes (the last `marks` of each, oldest first), and the
    /// daily check's new insights (newest first).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "portfolio")]
    fn fetch_portfolio(
        &self,
        access_token: &str,
        marks: u32,
    ) -> Result<crate::portfolio::ServerPortfolio> {
        let _ = (access_token, marks);
        Ok(crate::portfolio::ServerPortfolio::default())
    }

    /// Everything the check-ups read (Invest): check-ups, their answers
    /// (newest first), goals, topics, alerts not dismissed (newest
    /// first), alert rules and their runs (newest first).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "checkups")]
    fn fetch_checkups(&self, access_token: &str) -> Result<crate::checkups::ServerCheckups> {
        let _ = access_token;
        Ok(crate::checkups::ServerCheckups::default())
    }

    /// `invest-bot` `answer-check`: keeps one answer and evaluates the
    /// check-up again; its new status.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "checkups")]
    fn answer_check(
        &self,
        access_token: &str,
        thesis_id: &str,
        check_id: &str,
        answer: &str,
    ) -> Result<String> {
        let _ = (access_token, thesis_id, check_id, answer);
        Err(crate::CoreError::Offline)
    }

    /// `invest-bot` `save-checks`: replaces a check-up's questions; the
    /// questions as the server kept them, and its status.
    /// `Rejected("rewrite_reason_required")` when a reached one loosens
    /// without a reason.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "checkups")]
    fn save_checks(
        &self,
        access_token: &str,
        thesis_id: &str,
        checks: &serde_json::Value,
        reason: Option<&str>,
    ) -> Result<(serde_json::Value, String)> {
        let _ = (access_token, thesis_id, checks, reason);
        Err(crate::CoreError::Offline)
    }

    /// An alert's triage (`invest_signals.status`).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "checkups")]
    fn set_signal_status(&self, access_token: &str, id: &str, status: &str) -> Result<()> {
        let _ = (access_token, id, status);
        Err(crate::CoreError::Offline)
    }

    /// Inserts one of the holder's own rows in an Invest table the holder
    /// writes directly under its row rules (`invest_accounts`,
    /// `invest_theses`, `invest_strategies`), or changes it when `row`
    /// carries its `id`; the row as the server kept it, its columns as
    /// `select` names them. The server's guards keep what is the server's
    /// (a balance, a verdict).
    ///
    /// # Errors
    /// See the trait's error contract; `Rejected("not_found")` when no
    /// row came back.
    #[cfg(feature = "portfolio")]
    fn put_invest_row(
        &self,
        access_token: &str,
        table: &str,
        select: &str,
        row: &serde_json::Value,
    ) -> Result<serde_json::Value> {
        let _ = (access_token, table, select, row);
        Err(crate::CoreError::Offline)
    }

    /// Deletes one of the holder's own rows in such a table.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "portfolio")]
    fn delete_invest_row(&self, access_token: &str, table: &str, id: &str) -> Result<()> {
        let _ = (access_token, table, id);
        Err(crate::CoreError::Offline)
    }

    /// Everything the trades read (Invest): orders (newest first), their
    /// fills (newest first), the watchlist, recurring contributions and
    /// saved scenarios.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "trades")]
    fn fetch_trades(&self, access_token: &str) -> Result<crate::trades::ServerTrades> {
        let _ = access_token;
        Ok(crate::trades::ServerTrades::default())
    }

    /// Complete date-scoped sales for an annual export; no cached fallback.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "trades")]
    fn fetch_realized_fills(
        &self,
        _access_token: &str,
        _start: &str,
        _end: &str,
    ) -> Result<Vec<crate::trades::ServerFill>> {
        Err(crate::error::CoreError::Offline)
    }

    /// Inserts one of the holder's own rows in a trades table
    /// (`invest_orders`, `invest_watchlist`,
    /// `invest_recurring_contributions`, `invest_stress_scenarios`), or
    /// replaces it when `row` carries its `id`; the row as the server
    /// kept it.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "trades")]
    fn put_trade_row(
        &self,
        access_token: &str,
        table: &str,
        row: &serde_json::Value,
    ) -> Result<serde_json::Value> {
        let _ = (access_token, table, row);
        Err(crate::CoreError::Offline)
    }

    /// Deletes one of the holder's own rows in a trades table.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "trades")]
    fn delete_trade_row(&self, access_token: &str, table: &str, id: &str) -> Result<()> {
        let _ = (access_token, table, id);
        Err(crate::CoreError::Offline)
    }

    /// Atomically admits one replicated row operation on the server. The
    /// operation id makes a retried send idempotent; the server's admission
    /// order is the conflict order.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "trades")]
    fn write_sync_row(
        &self,
        access_token: &str,
        operation_id: &str,
        table: &str,
        row_id: &str,
        op: &str,
        body: &serde_json::Value,
    ) -> Result<()> {
        let _ = (access_token, operation_id, table, row_id, op, body);
        Err(crate::CoreError::Offline)
    }

    /// Moves an open order (`draft` or `queued`) to `queued` or
    /// `cancelled`; false when it was no longer open.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "trades")]
    fn set_order_status(&self, access_token: &str, id: &str, status: &str) -> Result<bool> {
        let _ = (access_token, id, status);
        Err(crate::CoreError::Offline)
    }

    /// Tally's conversations (most recent first), their messages (newest
    /// first) and the pending review inbox (newest first).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "tally")]
    fn fetch_tally(&self, access_token: &str) -> Result<crate::tally::ServerTally> {
        let _ = access_token;
        Ok(crate::tally::ServerTally::default())
    }

    /// One conversation and its messages, oldest first.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "tally")]
    fn fetch_thread(
        &self,
        access_token: &str,
        thread_id: &str,
    ) -> Result<(
        Option<crate::tally::ServerThread>,
        Vec<crate::tally::ServerMessage>,
    )> {
        let _ = (access_token, thread_id);
        Err(crate::CoreError::Offline)
    }

    /// One `invest-ai` action, read whole like [`Remote::invest_bot`]; a
    /// chat turn may take up to two minutes.
    ///
    /// # Errors
    /// `SignedOut` for 401, and for a 403 whose body says the session is
    /// gone; `Server` for a 5xx; `Offline`. Any other 403 is returned with
    /// its body, as a 4xx refusal.
    #[cfg(feature = "tally")]
    fn invest_ai(
        &self,
        access_token: &str,
        body: &serde_json::Value,
    ) -> Result<(u16, serde_json::Value)> {
        let _ = (access_token, body);
        Err(crate::CoreError::Offline)
    }

    /// The Charter: every version (newest first) and the decision log
    /// (newest first).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "charter")]
    fn fetch_charters(&self, access_token: &str) -> Result<crate::charter::ServerCharters> {
        let _ = access_token;
        Ok(crate::charter::ServerCharters::default())
    }

    /// Headlines for these symbols and the general market (newest first,
    /// `news::HEADLINES_KEPT` at most) and the holder's muted sources.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "news")]
    fn fetch_news(
        &self,
        access_token: &str,
        symbols: &[String],
    ) -> Result<crate::news::ServerNews> {
        let _ = (access_token, symbols);
        Ok(crate::news::ServerNews::default())
    }

    /// Mutes a source for the holder (`invest_news_source_mutes`); one
    /// already muted stays as it is.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "news")]
    fn put_news_mute(&self, access_token: &str, user_id: &str, source: &str) -> Result<()> {
        let _ = (access_token, user_id, source);
        Err(crate::CoreError::Offline)
    }

    /// Unmutes a source for the holder.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "news")]
    fn delete_news_mute(&self, access_token: &str, user_id: &str, source: &str) -> Result<()> {
        let _ = (access_token, user_id, source);
        Err(crate::CoreError::Offline)
    }

    /// Dismisses a pending proposal (`agent_suggestions`).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "tally")]
    fn dismiss_suggestion(&self, access_token: &str, id: &str) -> Result<()> {
        let _ = (access_token, id);
        Err(crate::CoreError::Offline)
    }

    /// One `invest-bot` action whose answer the caller reads whole: the
    /// status and body of a 2xx or a 4xx (a refusal, with its details).
    ///
    /// # Errors
    /// `SignedOut` for 401, and for a 403 whose body says the session is
    /// gone; `Server` for a 5xx; `Offline`. Any other 403 is returned with
    /// its body, as a 4xx refusal.
    #[cfg(feature = "trades")]
    fn invest_bot(
        &self,
        access_token: &str,
        body: &serde_json::Value,
    ) -> Result<(u16, serde_json::Value)> {
        let _ = (access_token, body);
        Err(crate::CoreError::Offline)
    }

    /// Sends one queued memory change. Versioned operations return their
    /// atomic receipt; replaying the same durable operation identity is
    /// safe. A patch is field-for-field idempotent and has no receipt.
    /// `Server(VAULT_ABSENT)` means the project has no memory vault yet.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "memory")]
    fn push_memory(
        &self,
        access_token: &str,
        op: &crate::memory::MemoryOp,
    ) -> Result<Option<crate::memory::MemoryReceipt>>;

    /// The caller's memory changes after the server change sequence
    /// `since_seq`, tombstones included, ordered by that sequence, at most
    /// `limit`, with the account consent epoch the server reports.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "memory")]
    fn fetch_memory_changes(
        &self,
        access_token: &str,
        since_seq: i64,
        limit: u32,
    ) -> Result<crate::memory::MemoryPull>;

    /// The server's four journey-privacy switches (Wellness), when the
    /// member row is there. Missing columns/rows read as absent so a
    /// project not yet migrated does not invent consent state.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "journal")]
    fn fetch_journey_privacy(
        &self,
        access_token: &str,
    ) -> Result<Option<crate::account::ServerJourneyPrivacy>> {
        let _ = access_token;
        Ok(None)
    }

    /// Admits one journey-privacy switch revision (Wellness) under its
    /// durable operation identity.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "journal")]
    fn push_journey_privacy(
        &self,
        access_token: &str,
        part: &str,
        allowed: bool,
        operation_id: &str,
        base_revision: Option<i64>,
    ) -> Result<i64> {
        let _ = (access_token, part, allowed, operation_id, base_revision);
        Ok(0)
    }

    /// Saves one day's check-in (Wellness), replacing its mood, energy,
    /// sensory load and note and keeping its day mode. One row per member
    /// per day, so a resend is safe.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "checkin")]
    fn push_checkin(
        &self,
        access_token: &str,
        checkin: &crate::checkin::CheckinPush,
    ) -> Result<i64>;

    /// The caller's latest check-ins, newest day first, at most `limit`,
    /// plus every conflicted day named by the caller even when outside that
    /// window. The second list is synchronization evidence for explicit
    /// conflict resolution, not a widening of the ordinary retention window.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "checkin")]
    fn fetch_checkins(
        &self,
        access_token: &str,
        limit: u32,
        conflicted_days: &[String],
    ) -> Result<(
        Vec<crate::checkin::ServerCheckin>,
        Vec<crate::checkin::ServerCheckinState>,
    )>;

    /// Saves one habit (Wellness), as the device has it.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "habits")]
    fn push_habit(&self, access_token: &str, habit: &crate::habits::HabitPush) -> Result<i64> {
        let _ = (access_token, habit);
        Err(crate::CoreError::Offline)
    }

    /// Admits one habit tick revision, or takes it back. The server must
    /// recognize the durable operation identity before a resend is safe.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "habits")]
    fn push_habit_tick(
        &self,
        access_token: &str,
        tick: &crate::habits::HabitTickPush,
    ) -> Result<i64> {
        let _ = (access_token, tick);
        Err(crate::CoreError::Offline)
    }

    /// The member's live habits, their ticks since `since`, every conflicted
    /// habit row named by the caller, and every conflicted tick named by the
    /// caller even when outside that window. The targeted rows/states are
    /// synchronization evidence for explicit conflict resolution, never a
    /// widening of ordinary retention or a substitute for complete ordinary
    /// collection paging.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "habits")]
    fn fetch_habits(
        &self,
        access_token: &str,
        since: &str,
        conflicted_habits: &[String],
        conflicted_ticks: &[(String, String)],
    ) -> Result<(
        Vec<crate::habits::ServerHabit>,
        Vec<crate::habits::ServerHabitLog>,
    )> {
        let _ = (access_token, since, conflicted_habits, conflicted_ticks);
        Err(crate::CoreError::Offline)
    }

    /// Saves one journal entry (an upsert by id), then asks the server to
    /// index it for Mira or withdraw it when `embed` says so; a deleted
    /// entry is withdrawn, then dropped.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "journal")]
    fn push_journal_entry(
        &self,
        access_token: &str,
        entry: &crate::journal::JournalPush,
    ) -> Result<i64> {
        let _ = (access_token, entry);
        Err(crate::CoreError::Offline)
    }

    /// The member's journal entries.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "journal")]
    fn fetch_journal(&self, access_token: &str) -> Result<Vec<crate::journal::ServerJournalEntry>> {
        let _ = access_token;
        Err(crate::CoreError::Offline)
    }

    /// Saves one record item (an upsert by id); a removed one is dropped.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "journal")]
    fn push_record_item(
        &self,
        access_token: &str,
        item: &crate::record::RecordPush,
    ) -> Result<i64> {
        let _ = (access_token, item);
        Err(crate::CoreError::Offline)
    }

    /// The member's record.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "journal")]
    fn fetch_record(&self, access_token: &str) -> Result<Vec<crate::record::ServerRecordItem>> {
        let _ = access_token;
        Err(crate::CoreError::Offline)
    }

    /// The week's Sunday letter, if the server keeps one.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "journal")]
    fn fetch_letter(
        &self,
        access_token: &str,
        week_key: &str,
    ) -> Result<Option<crate::journal::ServerLetter>> {
        let _ = (access_token, week_key);
        Err(crate::CoreError::Offline)
    }

    /// Mira writes the week's letter (`mira-chat`, `kind: letter`); her
    /// words, guarded by the server. Nothing is stored by this call.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "journal")]
    fn write_letter(&self, access_token: &str, lang: &str) -> Result<String> {
        let _ = (access_token, lang);
        Err(crate::CoreError::Offline)
    }

    /// Keeps the week's letter (one per member and week).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "journal")]
    fn save_letter(&self, access_token: &str, letter: &crate::journal::ServerLetter) -> Result<()> {
        let _ = (access_token, letter);
        Err(crate::CoreError::Offline)
    }

    /// What the product's speech service can do: (speech to text, text to
    /// speech).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "voice")]
    fn voice_caps(&self, access_token: &str) -> Result<(bool, bool)> {
        let _ = access_token;
        Err(crate::CoreError::Offline)
    }

    /// The product speech service's capabilities and configured voices:
    /// (speech-to-text, text-to-speech, English voice, French voice).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "voice")]
    fn voice_status(&self, access_token: &str) -> Result<(bool, bool, String, String)> {
        let (stt, tts) = self.voice_caps(access_token)?;
        Ok((stt, tts, String::new(), String::new()))
    }

    /// One WAV phrase to text, through the product's own service. Nothing
    /// is stored.
    ///
    /// # Errors
    /// See the trait's error contract; `Server("voice_not_configured")`
    /// when the service has no ear.
    #[cfg(feature = "voice")]
    fn transcribe(&self, access_token: &str, wav: &[u8], lang: &str) -> Result<String> {
        let _ = (access_token, wav, lang);
        Err(crate::CoreError::Offline)
    }

    /// A text said aloud by the product's own service: the audio bytes.
    ///
    /// # Errors
    /// See the trait's error contract; `Server("voice_not_configured")`
    /// when the service has no voice.
    #[cfg(feature = "voice")]
    fn synthesize(&self, access_token: &str, text: &str, lang: &str) -> Result<Vec<u8>> {
        let _ = (access_token, text, lang);
        Err(crate::CoreError::Offline)
    }

    /// A text said aloud through a server-issued one-use permit, streamed
    /// as the permit route's wire bytes. `false` from `on_chunk` stops
    /// reading and returns `false`; `true` means the answer ended whole.
    ///
    /// # Errors
    /// See the trait's error contract; `Rejected("voice_permit_refused")`
    /// when the service refuses the permit.
    #[cfg(feature = "voice")]
    fn synthesize_with_permit_stream(
        &self,
        access_token: &str,
        text: &str,
        lang: &str,
        permit: &crate::voice::VoicePermit,
        on_chunk: &mut dyn FnMut(&[u8]) -> bool,
    ) -> Result<bool> {
        let _ = (access_token, text, lang, permit, on_chunk);
        Err(crate::CoreError::Offline)
    }

    /// A text said aloud through a server-issued one-use permit: the
    /// bytes of the permit route's wire format.
    ///
    /// # Errors
    /// See the trait's error contract; `Rejected("voice_permit_refused")`
    /// when the service refuses the permit.
    #[cfg(feature = "voice")]
    fn synthesize_with_permit(
        &self,
        access_token: &str,
        text: &str,
        lang: &str,
        permit: &crate::voice::VoicePermit,
    ) -> Result<Vec<u8>> {
        let mut out = Vec::new();
        let done =
            self.synthesize_with_permit_stream(access_token, text, lang, permit, &mut |chunk| {
                out.extend_from_slice(chunk);
                true
            })?;
        if done {
            Ok(out)
        } else {
            Err(crate::CoreError::Offline)
        }
    }

    /// Calls one of the product's edge functions as the member (POST);
    /// its JSON answer.
    ///
    /// # Errors
    /// See the trait's error contract; a refusal arrives as `Rejected`
    /// with the function's code (`forbidden`, `rate_limited`…).
    #[cfg(any(
        feature = "practice",
        feature = "journal",
        feature = "mira",
        feature = "invest",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn call_function(
        &self,
        access_token: &str,
        name: &str,
        body: &serde_json::Value,
    ) -> Result<serde_json::Value> {
        let _ = (access_token, name, body);
        Err(crate::CoreError::Offline)
    }

    /// Saves the day's mode only (`None` clears it), as the web's
    /// `setDayMode` does: the day's words are untouched.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "guide")]
    fn push_day_mode(
        &self,
        access_token: &str,
        day: &str,
        mode: Option<&str>,
        operation_id: &str,
        base_revision: Option<i64>,
    ) -> Result<i64> {
        let _ = (access_token, day, mode, operation_id, base_revision);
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
    ) -> Result<i64> {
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
        section: &crate::guide::GuideSectionPush,
    ) -> Result<i64> {
        let _ = (access_token, section);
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
        archived_ids: &[String],
    ) -> Result<(
        Vec<crate::guide::ServerGuideLine>,
        Vec<crate::guide::ServerGuideSection>,
    )> {
        let _ = (access_token, archived_ids);
        Err(crate::CoreError::Offline)
    }

    /// The guided-exercise catalogue.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "practice")]
    fn fetch_exercises(&self, access_token: &str) -> Result<Vec<crate::practice::Exercise>> {
        let _ = access_token;
        Err(crate::CoreError::Offline)
    }

    /// The paths with their steps, and the member's enrolments.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "practice")]
    fn fetch_paths(
        &self,
        access_token: &str,
    ) -> Result<(
        Vec<crate::practice::GrowthPath>,
        Vec<crate::practice::PathEnrollment>,
    )> {
        let _ = access_token;
        Err(crate::CoreError::Offline)
    }

    /// Inserts one of the member's rows (owner RLS) and returns its id.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(any(feature = "practice", feature = "community"))]
    fn insert_row(
        &self,
        access_token: &str,
        table: &str,
        row: &serde_json::Value,
    ) -> Result<String> {
        let _ = (access_token, table, row);
        Err(crate::CoreError::Offline)
    }

    /// Atomically checks or unchecks one step of an active growth path on
    /// the server.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "practice")]
    fn write_path_step(
        &self,
        access_token: &str,
        enrollment_id: &str,
        position: u32,
        done: bool,
    ) -> Result<()> {
        let _ = (access_token, enrollment_id, position, done);
        Err(crate::CoreError::Offline)
    }

    /// Updates one of the member's rows by id.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "practice")]
    fn update_row(
        &self,
        access_token: &str,
        table: &str,
        id: &str,
        fields: &serde_json::Value,
    ) -> Result<()> {
        let _ = (access_token, table, id, fields);
        Err(crate::CoreError::Offline)
    }

    /// The member's handle, standing and joined rooms.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn fetch_community_me(
        &self,
        access_token: &str,
        member_id: &str,
    ) -> Result<crate::community::CommunityMe> {
        let _ = (access_token, member_id);
        Err(crate::CoreError::Offline)
    }

    /// The rooms.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn fetch_spaces(&self, access_token: &str) -> Result<Vec<crate::community::Space>> {
        let _ = access_token;
        Err(crate::CoreError::Offline)
    }

    /// Joins or leaves a room.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn set_space_joined(&self, access_token: &str, space_id: &str, joined: bool) -> Result<()> {
        let _ = (access_token, space_id, joined);
        Err(crate::CoreError::Offline)
    }

    /// A room's threads (`parent` none: pinned first, newest; before a
    /// `published_at`), or a thread's replies (newest first).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn fetch_posts(
        &self,
        access_token: &str,
        space_id: &str,
        parent: Option<&str>,
        before: Option<&str>,
        limit: u32,
    ) -> Result<Vec<crate::community::Post>> {
        let _ = (access_token, space_id, parent, before, limit);
        Err(crate::CoreError::Offline)
    }

    /// Published posts in a room whose words contain `pattern` (an
    /// escaped `LIKE` middle), newest first.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn search_posts(
        &self,
        access_token: &str,
        space_id: &str,
        pattern: &str,
    ) -> Result<Vec<crate::community::Post>> {
        let _ = (access_token, space_id, pattern);
        Err(crate::CoreError::Offline)
    }

    /// The server's fixed, moderated topic list (active rows).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn fetch_topic_list(
        &self,
        access_token: &str,
    ) -> Result<Vec<crate::community::CommunityTopic>> {
        let _ = access_token;
        Err(crate::CoreError::Offline)
    }

    /// The For you pool: published posts in public spaces, joined spaces
    /// and from followed members, recent first, blocked authors out. The
    /// device ranks it; it is never ranked on the server.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn fetch_for_you_pool(
        &self,
        access_token: &str,
        before: Option<&str>,
        limit: u32,
    ) -> Result<Vec<crate::community::Post>> {
        let _ = (access_token, before, limit);
        Err(crate::CoreError::Offline)
    }

    /// The Following pool: the square, joined spaces and followed
    /// members in posting order, including followers-only posts only for
    /// their quiet followers. No ranking happens on the server.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn fetch_following_pool(
        &self,
        access_token: &str,
        before: Option<&str>,
        limit: u32,
    ) -> Result<Vec<crate::community::Post>> {
        self.fetch_for_you_pool(access_token, before, limit)
    }

    /// Calls one of the member's `PostgREST` functions; its JSON answer.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(any(
        feature = "practice",
        feature = "community",
        feature = "trades",
        feature = "news",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn rpc(
        &self,
        access_token: &str,
        name: &str,
        args: &serde_json::Value,
    ) -> Result<serde_json::Value> {
        let _ = (access_token, name, args);
        Err(crate::CoreError::Offline)
    }

    /// Calls one of the project's public `PostgREST` functions with its
    /// public key and no session (HR's signing links, whose token is the
    /// only key).
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "hr_workspace")]
    fn public_rpc(&self, name: &str, args: &serde_json::Value) -> Result<serde_json::Value> {
        let _ = (name, args);
        Err(crate::CoreError::Offline)
    }

    /// Changes fields on the member's rows matching a `PostgREST` path.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn patch_rows(&self, access_token: &str, path: &str, fields: &serde_json::Value) -> Result<()> {
        let _ = (access_token, path, fields);
        Err(crate::CoreError::Offline)
    }

    /// Deletes the member's rows matching a `PostgREST` path.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn delete_rows(&self, access_token: &str, path: &str) -> Result<()> {
        let _ = (access_token, path);
        Err(crate::CoreError::Offline)
    }

    /// Inserts or, on `on_conflict`, replaces one of the member's rows.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn upsert_member_row(
        &self,
        access_token: &str,
        table: &str,
        on_conflict: &str,
        row: &serde_json::Value,
    ) -> Result<()> {
        let _ = (access_token, table, on_conflict, row);
        Err(crate::CoreError::Offline)
    }

    /// The Realtime socket's address (`wss://…/realtime/v1/websocket?…`),
    /// where the server has one.
    #[cfg(feature = "live")]
    fn realtime_url(&self) -> Option<String> {
        None
    }

    /// Rows the member may read: a `PostgREST` path, the JSON array back.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "guide",
        feature = "journal",
        feature = "invest",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn get_rows(&self, access_token: &str, path: &str) -> Result<serde_json::Value> {
        let _ = (access_token, path);
        Err(crate::CoreError::Offline)
    }

    /// Inserts one of the member's own rows (owner RLS), nothing returned.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "guide",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn insert_member_row(
        &self,
        access_token: &str,
        table: &str,
        row: &serde_json::Value,
    ) -> Result<()> {
        let _ = (access_token, table, row);
        Err(crate::CoreError::Offline)
    }

    /// Removes the member's block on someone.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn unblock(&self, access_token: &str, blocked_id: &str) -> Result<()> {
        let _ = (access_token, blocked_id);
        Err(crate::CoreError::Offline)
    }

    /// Uploads a re-encoded photo to the private bucket at `path`.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "photo")]
    fn upload_photo(&self, access_token: &str, path: &str, jpeg: &[u8]) -> Result<()> {
        let _ = (access_token, path, jpeg);
        Err(crate::CoreError::Offline)
    }

    /// Stores a file in a private bucket at `path`, replacing one there.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "hr_workspace")]
    fn upload_object(
        &self,
        access_token: &str,
        bucket: &str,
        path: &str,
        content_type: &str,
        bytes: &[u8],
    ) -> Result<()> {
        let _ = (access_token, bucket, path, content_type, bytes);
        Err(crate::CoreError::Offline)
    }

    /// A signed link to a file in a private bucket, good for `seconds`.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "hr_workspace")]
    fn sign_object(
        &self,
        access_token: &str,
        bucket: &str,
        path: &str,
        seconds: u32,
    ) -> Result<String> {
        let _ = (access_token, bucket, path, seconds);
        Err(crate::CoreError::Offline)
    }

    /// A signed link to a photo, good for `seconds`.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "photo")]
    fn sign_photo(&self, access_token: &str, path: &str, seconds: u32) -> Result<String> {
        let _ = (access_token, path, seconds);
        Err(crate::CoreError::Offline)
    }

    /// One post, if the member may see it.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn fetch_post(
        &self,
        access_token: &str,
        post_id: &str,
    ) -> Result<Option<crate::community::Post>> {
        let _ = (access_token, post_id);
        Err(crate::CoreError::Offline)
    }

    /// One call to `community-submit`; its JSON answer.
    ///
    /// # Errors
    /// See the trait's error contract; a refusal arrives as `Rejected`
    /// with the server's code.
    #[cfg(feature = "community")]
    fn community_submit(
        &self,
        access_token: &str,
        body: &serde_json::Value,
    ) -> Result<serde_json::Value> {
        let _ = (access_token, body);
        Err(crate::CoreError::Offline)
    }

    /// Deletes one of the member's posts.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn delete_post(&self, access_token: &str, post_id: &str) -> Result<()> {
        let _ = (access_token, post_id);
        Err(crate::CoreError::Offline)
    }

    /// Reports a post.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "community")]
    fn report_post(
        &self,
        access_token: &str,
        post_id: &str,
        reason: &str,
        note: Option<&str>,
    ) -> Result<()> {
        let _ = (access_token, post_id, reason, note);
        Err(crate::CoreError::Offline)
    }

    /// Mira's one-line greeting for the member arriving (`mira-chat`,
    /// `kind: greeting`). Nothing is stored; the server guards the words.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "mira")]
    fn mira_greeting(&self, access_token: &str, lang: &str) -> Result<String> {
        let _ = (access_token, lang);
        Err(crate::CoreError::Offline)
    }

    /// Mira's reflection on a saved check-in (`mira-chat`, `kind:
    /// checkin_reflection`): one short guarded reflection from the
    /// check-in's mood, energy and sensory load (1 to 5) and its note.
    /// Nothing is stored; the server guards the words.
    ///
    /// # Errors
    /// See the trait's error contract.
    #[cfg(feature = "mira")]
    fn mira_checkin_reflection(
        &self,
        access_token: &str,
        mood: Option<u8>,
        energy: Option<u8>,
        sensory_load: Option<u8>,
        note: &str,
        lang: &str,
    ) -> Result<String> {
        let _ = (access_token, mood, energy, sensory_load, note, lang);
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
    #[allow(clippy::too_many_arguments)] // the turn's parts, sent as one request
    fn mira_send(
        &self,
        access_token: &str,
        thread_id: &str,
        message: &str,
        images: &[String],
        lang: &str,
        report: &mut crate::mira::SendReport,
        on_event: &mut dyn FnMut(crate::mira::MiraEvent) -> bool,
    ) -> Result<crate::mira::SendEnd> {
        let _ = (
            access_token,
            thread_id,
            message,
            images,
            lang,
            report,
            on_event,
        );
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

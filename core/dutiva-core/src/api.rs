//! The core's public face: the one object every app and binding holds.
//!
//! Every method is synchronous and thread-safe; bindings run them off the
//! UI thread. The database lock is never held across a network call, so
//! reads stay instant while a sync is in flight.

use std::path::Path;
use std::sync::{Mutex, MutexGuard};

use time::OffsetDateTime;

use crate::error::{CoreError, Result};
use crate::remote::{Remote, Session};
use crate::store::Store;

pub(crate) const SESSION_KEY: &str = "session";
pub(crate) const OWNER_KEY: &str = "owner_user_id";
const LAST_SYNC_KEY: &str = "last_sync_at";
/// Renew the access token this many seconds before it expires.
const REFRESH_MARGIN_S: i64 = 120;
/// How much ledger history a device keeps.
pub(crate) const EVENTS_KEPT: u32 = 500;

/// What a sync did.
#[derive(Debug, Clone, Default, PartialEq, Eq, serde::Serialize)]
pub struct SyncReport {
    /// Queued entries the server confirmed.
    pub pushed: u32,
    /// Queued entries the server refused (kept, with the reason, until dismissed).
    pub rejected: u32,
    /// Accounts now on the device.
    pub accounts: u32,
    /// Ledger rows now on the device.
    pub events: u32,
}

/// The Dutiva core for one product on one device.
pub struct Core {
    store: Mutex<Store>,
    pub(crate) remote: Box<dyn Remote>,
    /// Server-copied products can start a different person from an empty
    /// database. A product whose local-only records are the only copy
    /// instead refuses that sign-in; erasing them is never a sign-in side
    /// effect.
    wipe_on_owner_change: bool,
    /// The op a sync is sending right now. Set and cleared only while the
    /// store lock is held, so a cancel never races the network call.
    sending: Mutex<Option<String>>,
    /// Files attached to the next HR Advisor message (`hr_attach`).
    #[cfg(feature = "hr_workspace")]
    pub(crate) hr_tray: crate::hr_attach::Tray,
    /// Library's key and its imports under way (`shelf`).
    #[cfg(feature = "shelf")]
    pub(crate) shelf: crate::shelf::Shelf,
}

/// Clears [`Core::sending`] however the send ends, early returns included.
struct Sending<'a>(&'a Mutex<Option<String>>);

impl Drop for Sending<'_> {
    fn drop(&mut self) {
        *self
            .0
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner) = None;
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl Core {
    /// Whether Dutiva's cloud AI answers on this build. While it does not,
    /// every "where it thinks" page shows Dutiva's own choice off. No
    /// network; unlike product-specific access checks, this is a build fact.
    #[must_use]
    #[allow(clippy::unused_self)] // facades keep one method shape
    pub(crate) fn cloud_ai_on(&self) -> bool {
        crate::CLOUD_AI
    }

    /// Opens the encrypted database and binds a backend.
    ///
    /// # Errors
    /// [`CoreError::StoreLocked`] for a wrong key; any store failure.
    pub(crate) fn open(db_path: &Path, key: &[u8; 32], remote: Box<dyn Remote>) -> Result<Self> {
        Ok(Self::with_store(Store::open(db_path, key)?, remote))
    }

    pub(crate) fn with_store(store: Store, remote: Box<dyn Remote>) -> Self {
        #[cfg(target_arch = "wasm32")]
        {
            let _ = crate::http::warm_own_transport();
        }
        Self {
            store: Mutex::new(store),
            remote,
            wipe_on_owner_change: true,
            sending: Mutex::new(None),
            #[cfg(feature = "hr_workspace")]
            hr_tray: crate::hr_attach::Tray::default(),
            #[cfg(feature = "shelf")]
            shelf: crate::shelf::Shelf::default(),
        }
    }

    /// Keeps this device's records when a different account tries to sign
    /// in: the attempt is refused instead of erasing local-only data.
    pub(crate) fn protect_local_data_on_owner_change(&mut self) {
        self.wipe_on_owner_change = false;
    }

    /// [`Core::open`] against a Supabase project.
    ///
    /// # Errors
    /// As [`Core::open`].
    #[cfg(feature = "sync")]
    pub(crate) fn open_supabase(
        db_path: &Path,
        key: &[u8; 32],
        url: &str,
        anon_key: &str,
    ) -> Result<Self> {
        Self::open(
            db_path,
            key,
            Box::new(crate::supabase::Supabase::new(url, anon_key)),
        )
    }

    /// [`Core::open`] against Wellness's Supabase project: its own account
    /// and its own memory vault, no cash ledger (ADR-0002). Use a database
    /// file and key of its own, never Invest's.
    ///
    /// # Errors
    /// As [`Core::open`].
    #[cfg(feature = "sync")]
    pub(crate) fn open_wellness(
        db_path: &Path,
        key: &[u8; 32],
        url: &str,
        anon_key: &str,
    ) -> Result<Self> {
        Self::open(
            db_path,
            key,
            Box::new(crate::supabase::Supabase::wellness(url, anon_key)),
        )
    }

    /// [`Core::open`] against Dutiva HR's Supabase project (ADR-0020): an
    /// organization's records, no cash ledger, no personal vault. A
    /// database file and key of its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    #[cfg(feature = "hr_workspace")]
    pub(crate) fn open_hr(
        db_path: &Path,
        key: &[u8; 32],
        url: &str,
        anon_key: &str,
    ) -> Result<Self> {
        Self::open(
            db_path,
            key,
            Box::new(crate::supabase::Supabase::hr(url, anon_key)),
        )
    }

    /// Opens Dutiva Press (ADR-0022): the member's organizations and their
    /// desks; no cash ledger, no personal vault. A database file and key of
    /// its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    #[cfg(feature = "press_workspace")]
    pub(crate) fn open_press(
        db_path: &Path,
        key: &[u8; 32],
        url: &str,
        anon_key: &str,
    ) -> Result<Self> {
        Self::open(
            db_path,
            key,
            Box::new(crate::supabase::Supabase::press(url, anon_key)),
        )
    }

    /// Opens Dutiva Ops (ADR-0023): the member's organizations and their
    /// records; no cash ledger, no personal vault. A database file and key
    /// of its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    #[cfg(feature = "ops_workspace")]
    pub(crate) fn open_ops(
        db_path: &Path,
        key: &[u8; 32],
        url: &str,
        anon_key: &str,
    ) -> Result<Self> {
        Self::open(
            db_path,
            key,
            Box::new(crate::supabase::Supabase::ops(url, anon_key)),
        )
    }

    /// Opens Dutiva Sentinel (ADR-0024): the member's organizations and
    /// their estates; no cash ledger, no personal vault. A database file and
    /// key of its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    #[cfg(feature = "sentinel_workspace")]
    pub(crate) fn open_sentinel(
        db_path: &Path,
        key: &[u8; 32],
        url: &str,
        anon_key: &str,
    ) -> Result<Self> {
        Self::open(
            db_path,
            key,
            Box::new(crate::supabase::Supabase::sentinel(url, anon_key)),
        )
    }

    /// [`Core::open`] against HR's Supabase project as Dutiva Careers
    /// (ADR-0026): a candidate's own profile, résumé and applications, and
    /// the public job board. A database file and key of its own, never the
    /// HR app's.
    ///
    /// # Errors
    /// As [`Core::open`].
    #[cfg(feature = "careers_core")]
    pub(crate) fn open_careers(
        db_path: &Path,
        key: &[u8; 32],
        url: &str,
        anon_key: &str,
    ) -> Result<Self> {
        Self::open(
            db_path,
            key,
            Box::new(crate::supabase::Supabase::careers(url, anon_key)),
        )
    }

    /// Whether this product keeps a cash ledger (Invest does; Wellness and
    /// HR do not, so their sync never asks for one).
    fn has_ledger(&self) -> bool {
        self.remote.domain() == "invest"
    }

    /// Whether this is Wellness, whose personal records (check-ins, the
    /// guide, habits, the journal) sync. Named, not "not Invest": HR is a
    /// third product (ADR-0020).
    #[cfg_attr(
        not(any(
            feature = "checkin",
            feature = "guide",
            feature = "habits",
            feature = "journal"
        )),
        allow(dead_code)
    )]
    fn is_wellness(&self) -> bool {
        self.remote.domain() == "wellness"
    }

    #[cfg(all(test, feature = "memory", feature = "guide"))]
    fn in_memory(remote: Box<dyn Remote>) -> Self {
        Self::with_store(Store::open_in_memory(&[9; 32]).unwrap(), remote)
    }

    /// The product whose vault this core holds (from its backend).
    #[cfg(feature = "memory")]
    pub(crate) fn domain(&self) -> &'static str {
        self.remote.domain()
    }

    pub(crate) fn db(&self) -> MutexGuard<'_, Store> {
        // A panic mid-write rolled its transaction back; the data is sound.
        self.store
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
    }

    // ── auth ──────────────────────────────────────────────────────────

    /// Emails a sign-in code.
    ///
    /// # Errors
    /// [`CoreError::Offline`], [`CoreError::Rejected`] (e.g. `rate_limited`).
    pub(crate) fn request_code(&self, email: &str) -> Result<()> {
        self.remote.request_code(email.trim())
    }

    /// Signs in with the emailed code. In a server-restorable product a
    /// different person signing in on this device starts from an empty
    /// database; a product protecting the only local copy instead refuses
    /// `different_account`.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] for a wrong or expired code.
    pub(crate) fn verify_code(&self, email: &str, code: &str) -> Result<()> {
        let session = self.remote.verify_code(email.trim(), code)?;
        self.adopt_session(&session)
    }

    /// Signs in from the emailed link: the landing URL it redirects to
    /// carries the session tokens in its fragment, and the auth server
    /// says who they belong to — the same check the code goes through.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] (`link_expired` when the auth server says
    /// the link was used or ran out, `bad_link` when the URL carries no
    /// usable tokens), [`CoreError::SignedOut`] when the tokens no longer
    /// stand, and the usual offline/server failures.
    pub(crate) fn accept_link(&self, url: &str) -> Result<()> {
        let (access_token, refresh_token, expires_at) = link_tokens(url)?;
        let user = self.remote.get_user(&access_token)?;
        self.adopt_session(&Session {
            access_token,
            refresh_token,
            expires_at,
            user_id: user.id,
            email: user.email,
        })
    }

    /// A new person signing in starts from an empty database only where the
    /// server copy can restore what was local.
    fn adopt_session(&self, session: &Session) -> Result<()> {
        let db = self.db();
        if db
            .meta_get(OWNER_KEY)?
            .is_some_and(|owner| owner != session.user_id)
        {
            if !self.wipe_on_owner_change {
                return Err(CoreError::Rejected("different_account".into()));
            }
            db.wipe()?;
        }
        db.meta_set(OWNER_KEY, Some(&session.user_id))?;
        save_session(&db, Some(session))
    }

    /// The signed-in email, if any. Works offline.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn signed_in_email(&self) -> Result<Option<String>> {
        Ok(load_session(&self.db())?.map(|s| s.email))
    }

    /// Signs out and erases everything this device holds for the member,
    /// including entries not yet synced.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn sign_out(&self) -> Result<()> {
        self.db().wipe()
    }

    /// Ends only the auth session, preserving the vault. The server logout
    /// is idempotent; when its effect is uncertain the local session stays so
    /// the person can retry rather than abandoning a possibly live refresh
    /// token. An already absent server session is the same terminal state.
    ///
    /// # Errors
    /// `Offline`/server failures before local removal, or a store failure.
    pub(crate) fn end_session_preserving_data(&self) -> Result<()> {
        let Some(session) = load_session(&self.db())? else {
            return Ok(());
        };
        let session =
            if session.expires_at - REFRESH_MARGIN_S > OffsetDateTime::now_utc().unix_timestamp() {
                session
            } else {
                match self.renew(&session) {
                    Ok(next) => next,
                    Err(CoreError::SignedOut) => return save_session(&self.db(), None),
                    Err(err) => return Err(err),
                }
            };
        match self.remote.sign_out(&session.access_token) {
            Ok(()) => save_session(&self.db(), None),
            Err(CoreError::SignedOut) => match self.renew(&session) {
                Ok(next) => match self.remote.sign_out(&next.access_token) {
                    Ok(()) => save_session(&self.db(), None),
                    // A fresh access token must be accepted. If it is not,
                    // the refresh token may still be live; keep the local
                    // session rather than declaring revocation uncertainly.
                    Err(CoreError::SignedOut) => Err(CoreError::Server("sign_out_refused".into())),
                    Err(err) => Err(err),
                },
                Err(CoreError::SignedOut) => save_session(&self.db(), None),
                Err(err) => Err(err),
            },
            Err(err) => Err(err),
        }
    }

    pub(crate) fn sending_now(&self) -> Option<String> {
        self.sending
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .clone()
    }

    /// RFC 3339 time of the last complete sync, if any.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn last_sync_at(&self) -> Result<Option<String>> {
        self.db().meta_get(LAST_SYNC_KEY)
    }

    // ── sync ──────────────────────────────────────────────────────────

    /// Sends queued entries in order, then refreshes the device's copy of
    /// the book. Stops at the first entry that cannot be delivered, so
    /// entries always reach the server in the order the member made them.
    ///
    /// # Errors
    /// [`CoreError::SignedOut`] (the member must sign in again; nothing is
    /// lost), [`CoreError::Offline`] / [`CoreError::Server`] (queued entries
    /// stay queued and are retried with the same ids).
    // One step per product feature, in order: it reads best whole.
    #[allow(clippy::too_many_lines)]
    pub(crate) fn sync(&self) -> Result<SyncReport> {
        let mut report = SyncReport::default();
        let mut session = self.fresh_session()?;

        // Bound first: a temporary guard in the `for` header would hold the
        // lock for the whole loop and deadlock on the first confirmation.
        let ops = self.db().pending_ops()?;
        for op in ops {
            // Re-checked under the lock: the member may have cancelled it
            // since the list was read. Marked as sending in the same step.
            let guard = {
                let db = self.db();
                if !db.is_pending(&op.op_id)? {
                    continue;
                }
                *self
                    .sending
                    .lock()
                    .unwrap_or_else(std::sync::PoisonError::into_inner) = Some(op.op_id.clone());
                Sending(&self.sending)
            };
            let sent = match self.remote.record_cash(&session.access_token, &op) {
                Err(CoreError::SignedOut) => {
                    session = self.renew(&session)?;
                    self.remote.record_cash(&session.access_token, &op)
                }
                other => other,
            };
            let db = self.db();
            drop(guard);
            match sent {
                Ok(()) => {
                    db.op_confirmed(&op.op_id)?;
                    report.pushed += 1;
                }
                Err(CoreError::Rejected(code)) => {
                    db.op_rejected(&op.op_id, &code)?;
                    report.rejected += 1;
                }
                Err(e) => {
                    db.op_attempted(&op.op_id)?;
                    return Err(e);
                }
            }
        }

        // Check-ins before memories: the two queues are independent, and
        // `portal_checkins` is live on Wellness's project while the memory
        // tables are still drafts, so a memory failure must not hold a
        // check-in back.
        // Kept on this device only (local.rs): the member's own records
        // are neither sent nor fetched; what is queued waits for sync to
        // be turned back on.
        #[cfg(feature = "mira")]
        #[cfg_attr(
            not(any(
                feature = "checkin",
                feature = "guide",
                feature = "habits",
                feature = "journal",
                feature = "memory"
            )),
            allow(unused_variables)
        )]
        let personal = !self.wellness().device_only_storage();
        #[cfg(not(feature = "mira"))]
        #[cfg_attr(
            not(any(
                feature = "checkin",
                feature = "guide",
                feature = "habits",
                feature = "journal",
                feature = "memory"
            )),
            allow(unused_variables)
        )]
        let personal = true;

        // Consent state goes before the rows it governs: when a switch
        // closes, the same sync carries the withdrawals it queues.
        #[cfg(feature = "journal")]
        if personal && self.is_wellness() {
            self.sync_journey_privacy(&mut session)?;
        }
        #[cfg(feature = "checkin")]
        if personal && self.is_wellness() {
            self.wellness().sync_checkins(&mut session)?;
        }
        #[cfg(feature = "guide")]
        if personal && self.is_wellness() {
            self.wellness().sync_guide(&mut session)?;
        }
        #[cfg(feature = "habits")]
        if personal && self.is_wellness() {
            self.wellness().sync_habits(&mut session)?;
        }
        #[cfg(feature = "journal")]
        if personal && self.is_wellness() {
            self.wellness().sync_journal(&mut session)?;
            self.wellness().sync_record(&mut session)?;
        }

        // A project without its memory vault yet: memories stay queued on
        // the device, and the sync still lands (Sync, Memories).
        // HR has no personal memory vault (its memory is the
        // organization's, ADR-0020): the step is skipped.
        #[cfg(feature = "memory")]
        let vault = personal
            && !matches!(
                self.remote.domain(),
                "hr" | "press" | "ops" | "sentinel" | "careers"
            )
            && self.push_memories(&mut session)?;

        #[cfg(feature = "hr_workspace")]
        if self.remote.domain() == "hr" {
            report.pushed += self.hr().sync_hr(&mut session)?;
        }

        #[cfg(feature = "careers_core")]
        if self.remote.domain() == "careers" {
            report.pushed += self.careers().sync_careers(&mut session)?;
        }

        #[cfg(feature = "press_workspace")]
        if self.remote.domain() == "press" {
            report.pushed += self.press().sync_press(&mut session)?;
        }

        #[cfg(feature = "ops_workspace")]
        if self.remote.domain() == "ops" {
            report.pushed += self.ops().sync_ops(&mut session)?;
        }

        #[cfg(feature = "sentinel_workspace")]
        if self.remote.domain() == "sentinel" {
            report.pushed += self.sentinel().sync_sentinel(&mut session)?;
        }

        if self.has_ledger() {
            let accounts = self.remote.fetch_accounts(&session.access_token)?;
            let events = self
                .remote
                .fetch_cash_events(&session.access_token, EVENTS_KEPT)?;
            self.db().replace_server_rows(&accounts, &events)?;
            report.accounts = u32::try_from(accounts.len()).unwrap_or(u32::MAX);
            report.events = u32::try_from(events.len()).unwrap_or(u32::MAX);
            #[cfg(feature = "portfolio")]
            self.invest().read_portfolio(&session)?;
            #[cfg(feature = "checkups")]
            self.invest().read_checkups(&session)?;
            #[cfg(feature = "trades")]
            {
                let (pushed, rejected) = self.invest().push_row_sync(&mut session)?;
                report.pushed += pushed;
                report.rejected += rejected;
                self.invest().read_trades(&session)?;
            }
            #[cfg(feature = "tally")]
            self.invest().read_tally(&session)?;
            #[cfg(feature = "charter")]
            self.invest().read_charters(&session)?;
            #[cfg(all(feature = "portfolio", feature = "tally"))]
            self.invest().read_invest_calls(&session)?;
            // After the trades: the watchlist says which headlines to read.
            #[cfg(feature = "news")]
            self.invest().read_news(&session)?;
        }

        #[cfg(feature = "memory")]
        if vault {
            self.pull_memories(&mut session)?;
        }

        self.db().meta_set(LAST_SYNC_KEY, Some(&now_rfc3339()))?;
        Ok(report)
    }

    /// Sends queued memory changes in order; stops at the first that cannot
    /// be delivered, as the cash queue does. `false` when the project has
    /// no memory vault yet: the change stays queued, untouched.
    #[cfg(feature = "memory")]
    fn push_memories(&self, session: &mut Session) -> Result<bool> {
        // Changes an earlier core marked rejected only because the vault
        // wasn't there go back in the queue, in their order.
        self.db().requeue_vault_absent()?;
        let ops = self.db().pending_memory_ops()?;
        for op in ops {
            {
                let db = self.db();
                // Forgotten since the list was read.
                if !db.is_memory_op_pending(op.seq)? {
                    continue;
                }
                // Counted as tried before it leaves: a forget during the
                // send must assume the server may hold it (memory.rs).
                db.memory_op_attempted(&op)?;
            }
            let sent = match self.remote.push_memory(&session.access_token, &op.op) {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    self.remote.push_memory(&session.access_token, &op.op)
                }
                other => other,
            };
            let db = self.db();
            match sent {
                Ok(receipt) => {
                    let result = receipt.as_ref().map(|r| r.result.as_str());
                    match result {
                        None | Some("ok" | "already_confirmed") => {
                            db.memory_op_done(&op, receipt.as_ref())?;
                        }
                        Some(code) => db.memory_op_rejected(&op, code, receipt.as_ref())?,
                    }
                }
                Err(CoreError::Rejected(code)) => db.memory_op_rejected(&op, &code, None)?,
                Err(CoreError::Server(code)) if code == crate::remote::VAULT_ABSENT => {
                    return Ok(false);
                }
                Err(e) => return Err(e),
            }
        }
        Ok(true)
    }

    /// Pulls memory changes page by page from the cursor.
    #[cfg(feature = "memory")]
    fn pull_memories(&self, session: &mut Session) -> Result<()> {
        loop {
            let since_seq = self.db().memory_cursor()?;
            let fetch = |token: &str| {
                self.remote
                    .fetch_memory_changes(token, since_seq, crate::memory::PAGE)
            };
            let page = match fetch(&session.access_token) {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    fetch(&session.access_token)
                }
                other => other,
            };
            let page = match page {
                // No vault to pull from yet: nothing to apply.
                Err(CoreError::Server(code)) if code == crate::remote::VAULT_ABSENT => {
                    return Ok(());
                }
                other => other?,
            };
            if page.rows.is_empty() {
                return Ok(());
            }
            let mut previous = since_seq;
            for row in &page.rows {
                if row.change_seq <= previous {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                previous = row.change_seq;
            }
            self.db()
                .apply_memory_changes(self.domain(), &page.rows, page.epoch)?;
        }
    }

    /// The stable id one account-erasure attempt carries across retries.
    /// It is created before the first server call and left in the encrypted
    /// vault until success or post-commit erasure wipes the vault, so a lost
    /// response can be reconciled instead of becoming a second operation.
    pub(crate) fn erasure_operation_id(&self) -> Result<String> {
        const KEY: &str = "erasure_operation";
        let db = self.db();
        if let Some(id) = db.meta_get(KEY)? {
            return Ok(id);
        }
        let id = uuid::Uuid::new_v4().to_string();
        db.meta_set(KEY, Some(&id))?;
        Ok(id)
    }

    /// Calls an account-erasure endpoint, falling back to the operation id
    /// alone when the session can no longer be renewed. That unauthenticated
    /// call can only resume the erasure receipt the id names; without the
    /// receipt the server still answers `SignedOut` and nothing is wiped.
    pub(crate) fn erasure_call<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        match self.fresh_session() {
            Ok(session) => match call(&session.access_token) {
                Err(CoreError::SignedOut) => match self.renew(&session) {
                    Ok(next) => call(&next.access_token),
                    Err(CoreError::SignedOut) => call(""),
                    Err(e) => Err(e),
                },
                other => other,
            },
            Err(CoreError::SignedOut) => call(""),
            Err(e) => Err(e),
        }
    }

    pub(crate) fn fresh_session(&self) -> Result<Session> {
        let session = load_session(&self.db())?.ok_or(CoreError::SignedOut)?;
        if session.expires_at - REFRESH_MARGIN_S > OffsetDateTime::now_utc().unix_timestamp() {
            return Ok(session);
        }
        self.renew(&session)
    }

    /// Runs one push, renewing the session once. `Ok(None)` when it went
    /// through, `Ok(Some(code))` when the server refused it.
    #[cfg(any(
        feature = "guide",
        feature = "habits",
        feature = "journal",
        feature = "hr_workspace"
    ))]
    pub(crate) fn with_renewal(
        &self,
        session: &mut Session,
        push: impl Fn(&str) -> Result<()>,
    ) -> Result<Option<String>> {
        let sent = match push(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                push(&session.access_token)
            }
            other => other,
        };
        match sent {
            Ok(()) => Ok(None),
            Err(CoreError::Rejected(code)) => Ok(Some(code)),
            Err(e) => Err(e),
        }
    }

    pub(crate) fn renew(&self, session: &Session) -> Result<Session> {
        match self.remote.refresh(&session.refresh_token) {
            Ok(next) => {
                save_session(&self.db(), Some(&next))?;
                Ok(next)
            }
            Err(CoreError::SignedOut) => {
                // Keep the book and the queue: signing back in resumes them.
                save_session(&self.db(), None)?;
                Err(CoreError::SignedOut)
            }
            Err(e) => Err(e),
        }
    }
}

/// The session a sign-in link's landing URL carries, e.g.
/// `https://invest.dutiva.ca/app#access_token=…&refresh_token=…&expires_in=3600`.
/// `access_token` and `refresh_token` are required; the expiry falls back
/// to `expires_in`, else the usual hour. Tokens are URL-safe characters,
/// so no decoding is needed. A link the auth server refused lands with
/// `error_code` instead (`#error=access_denied&error_code=otp_expired…`):
/// a used or expired one is `link_expired`, anything else `bad_link`.
fn link_tokens(url: &str) -> Result<(String, String, i64)> {
    let bad = || CoreError::Rejected("bad_link".into());
    let fragment = url.split('#').nth(1).ok_or_else(bad)?;
    let mut access_token = None;
    let mut refresh_token = None;
    let mut expires_at = None;
    let mut expires_in = None;
    let mut error = None;
    for pair in fragment.split('&') {
        let Some((key, value)) = pair.split_once('=') else {
            continue;
        };
        match key {
            "access_token" => access_token = Some(value.to_owned()),
            "refresh_token" => refresh_token = Some(value.to_owned()),
            "expires_at" => expires_at = value.parse().ok(),
            "expires_in" => expires_in = value.parse().ok(),
            "error_code" => error = Some(value.to_owned()),
            "error" => {
                error.get_or_insert_with(|| value.to_owned());
            }
            _ => {}
        }
    }
    if let Some(code) = error {
        return Err(CoreError::Rejected(
            if code == "otp_expired" {
                "link_expired"
            } else {
                "bad_link"
            }
            .into(),
        ));
    }
    let expires_at = expires_at
        .or_else(|| expires_in.map(|i: i64| OffsetDateTime::now_utc().unix_timestamp() + i));
    Ok((
        access_token.ok_or_else(bad)?,
        refresh_token.ok_or_else(bad)?,
        expires_at.unwrap_or_else(|| OffsetDateTime::now_utc().unix_timestamp() + 3600),
    ))
}

pub(crate) fn load_session(db: &Store) -> Result<Option<Session>> {
    db.meta_get(SESSION_KEY)?
        .map(|s| serde_json::from_str(&s).map_err(|_| CoreError::Store("bad_session".into())))
        .transpose()
}

fn save_session(db: &Store, session: Option<&Session>) -> Result<()> {
    let json = session
        .map(serde_json::to_string)
        .transpose()
        .map_err(|_| CoreError::Store("bad_session".into()))?;
    db.meta_set(SESSION_KEY, json.as_deref())
}

#[cfg(all(test, any(feature = "shelf", feature = "sentinel")))]
pub(crate) fn save_test_session(db: &Store, session: &Session) -> Result<()> {
    save_session(db, Some(session))
}

pub(crate) fn now_rfc3339() -> String {
    OffsetDateTime::now_utc()
        .format(&time::format_description::well_known::Rfc3339)
        .unwrap_or_default()
}

// These exercise Wellness's vault and guide; each workspace product's own
// tests live in its modules and run in a build of that product alone.
#[cfg(all(test, feature = "memory", feature = "guide"))]
mod tests {
    use std::collections::{HashMap, HashSet, VecDeque};
    use std::sync::{Arc, Mutex, mpsc};

    use super::*;
    use crate::ledger::{CashKind, PendingCash, ServerAccount, ServerCashEvent};
    use crate::money::{parse_server_decimal, to_wire};

    /// What one `mira_checkin_reflection` call was asked (mood, energy,
    /// sensory load, note, lang).
    type ReflectionCall = (Option<u8>, Option<u8>, Option<u8>, String, String);

    #[cfg(feature = "journal")]
    type JourneyOperationReceipts =
        std::collections::BTreeMap<String, (String, bool, Option<i64>, i64)>;

    /// A server that keeps a real balance, applies each op id once, and
    /// can be told to fail the next calls in scripted ways.
    #[derive(Default)]
    struct Fake {
        balance: Mutex<String>,
        applied: Mutex<HashSet<String>>,
        events: Mutex<Vec<ServerCashEvent>>,
        /// Next `record_cash` outcomes; `None` = behave normally.
        script: Mutex<VecDeque<Option<CoreError>>>,
        /// Apply the op but then report Offline (the response was lost).
        lose_next_response: Mutex<bool>,
        token: Mutex<String>,
        refreshes: Mutex<u32>,
        /// A member whose refresh token the auth server no longer accepts.
        refresh_signed_out: Mutex<bool>,
        /// Pause the next `record_cash`: signal `entered`, wait on `resume`.
        pause: Mutex<Option<(mpsc::Sender<()>, mpsc::Receiver<()>)>>,
        /// The server's memory table, tombstones included, under the
        /// draft's rules (docs/specs/memory/invest.sql).
        memories: Mutex<Vec<crate::memory::ServerMemory>>,
        /// The server clock: every memory write ticks it.
        clock: Mutex<u32>,
        /// Optional lower row ceiling the transport enforces on one memory page,
        /// and every pull cursor/limit requested.
        memory_page_cap: Mutex<Option<usize>>,
        memory_pulls: Mutex<Vec<(i64, u32)>>,
        /// Apply the next memory op but report Offline.
        lose_next_memory_response: Mutex<bool>,
        /// The project has no memory vault yet (its table and functions
        /// answer `PostgREST`'s "not found").
        vault_absent: Mutex<bool>,
        /// Product-local memory consent epoch, and the durable operation
        /// receipts the server has written (operation id, request/result).
        memory_epoch: Mutex<i64>,
        memory_operations: Mutex<HashMap<String, (String, String)>>,
        /// Wellness's project: no cash ledger.
        wellness: Mutex<bool>,
        /// How many export rows `portal_checkins` holds, and every export
        /// read asked for (`get_rows`).
        export_rows: Mutex<usize>,
        export_reads: Mutex<Vec<String>>,
        /// The server's journey switches on the member row.
        #[cfg(feature = "journal")]
        journey_privacy: Mutex<Option<crate::account::JourneyPrivacy>>,
        /// Apply the next journey-consent write, then drop its response.
        #[cfg(feature = "journal")]
        journey_drop_response: Mutex<bool>,
        /// Durable journey-consent operation receipts:
        /// operation id, exact mutation facts, and admitted revision.
        #[cfg(feature = "journal")]
        journey_ops: Mutex<JourneyOperationReceipts>,
        /// Authoritative independent journey-consent revisions by part.
        #[cfg(feature = "journal")]
        journey_revisions: Mutex<std::collections::BTreeMap<String, i64>>,
        /// The server's `portal_checkins`, by day.
        #[cfg(feature = "checkin")]
        checkins: Mutex<std::collections::BTreeMap<String, crate::checkin::ServerCheckin>>,
        /// Next `push_checkin` outcomes; `None` = behave normally.
        #[cfg(feature = "checkin")]
        checkin_script: Mutex<VecDeque<Option<CoreError>>>,
        /// Apply the next check-in write, then drop its response.
        #[cfg(feature = "checkin")]
        checkin_drop_response: Mutex<bool>,
        /// Durable check-in content/mode operation receipts.
        #[cfg(feature = "checkin")]
        checkin_ops: Mutex<std::collections::BTreeMap<String, i64>>,
        /// Authoritative independent check-in content and day-mode revisions.
        #[cfg(feature = "checkin")]
        checkin_content_revisions: Mutex<std::collections::BTreeMap<String, i64>>,
        #[cfg(feature = "checkin")]
        checkin_mode_revisions: Mutex<std::collections::BTreeMap<String, i64>>,
        /// Mira's side: the stored messages (id, role, content, meta), and
        /// what the next reply streams (raw SSE text) or how it fails.
        #[cfg(feature = "mira")]
        mira_rows: Mutex<Vec<(String, String, String, serde_json::Value)>>,
        #[cfg(feature = "mira")]
        mira_reply: Mutex<String>,
        /// The photos the last turn carried.
        #[cfg(feature = "mira")]
        mira_images: Mutex<Vec<String>>,
        #[cfg(feature = "mira")]
        mira_fail_before_stream: Mutex<Option<CoreError>>,
        /// What `mira_checkin_reflection` was asked, in order.
        #[cfg(feature = "mira")]
        reflection_calls: Mutex<Vec<ReflectionCall>>,
        /// The server's guide (lines by id, archived ones kept) and which
        /// sections Mira may read.
        #[cfg(feature = "guide")]
        guide_lines: Mutex<std::collections::BTreeMap<String, crate::guide::GuideLinePush>>,
        #[cfg(feature = "guide")]
        guide_shared: Mutex<std::collections::BTreeMap<String, Option<String>>>,
        /// Apply the next guide write, then drop its response.
        #[cfg(feature = "guide")]
        guide_drop_response: Mutex<bool>,
        /// Durable guide line/section operation receipts and server revisions.
        #[cfg(feature = "guide")]
        guide_line_ops: Mutex<std::collections::BTreeMap<String, i64>>,
        #[cfg(feature = "guide")]
        guide_line_revisions: Mutex<std::collections::BTreeMap<String, i64>>,
        #[cfg(feature = "guide")]
        guide_section_ops: Mutex<std::collections::BTreeMap<String, i64>>,
        #[cfg(feature = "guide")]
        guide_section_revisions: Mutex<std::collections::BTreeMap<String, i64>>,
        /// The server's habits (archived ones kept) and ticks (habit, day).
        #[cfg(feature = "habits")]
        habits: Mutex<std::collections::BTreeMap<String, crate::habits::HabitPush>>,
        #[cfg(feature = "habits")]
        habit_ticks: Mutex<std::collections::BTreeMap<(String, String), bool>>,
        #[cfg(feature = "habits")]
        habit_tick_revisions: Mutex<std::collections::BTreeMap<(String, String), i64>>,
        /// Apply the next habit or tick write, then drop its response.
        #[cfg(feature = "habits")]
        habit_drop_response: Mutex<bool>,
        /// Test-only ordinary habit collection truncation, as a capped server
        /// page can produce. Exact conflict evidence must not depend on it.
        #[cfg(feature = "habits")]
        habit_fetch_cap: Mutex<Option<usize>>,
        /// Exact habit ids the remote read as conflict-resolution evidence.
        #[cfg(feature = "habits")]
        targeted_habit_reads: Mutex<Vec<String>>,
        /// Durable habit/tick operation receipts.
        #[cfg(feature = "habits")]
        habit_ops: Mutex<std::collections::BTreeMap<String, i64>>,
        #[cfg(feature = "habits")]
        habit_revisions: Mutex<std::collections::BTreeMap<String, i64>>,
        /// The server's journal and record, by id; the letters by week;
        /// what `portal-embed` was asked (action, id); the letter Mira
        /// writes next.
        #[cfg(feature = "journal")]
        journal: Mutex<std::collections::BTreeMap<String, crate::journal::JournalPush>>,
        /// Apply the next journal write, then drop its response.
        #[cfg(feature = "journal")]
        journal_drop_response: Mutex<bool>,
        /// Durable journal operation receipts and delete-final tombstones.
        #[cfg(feature = "journal")]
        journal_ops: Mutex<std::collections::BTreeMap<String, i64>>,
        #[cfg(feature = "journal")]
        journal_revisions: Mutex<std::collections::BTreeMap<String, i64>>,
        #[cfg(feature = "journal")]
        journal_tombs: Mutex<std::collections::BTreeSet<String>>,
        /// Apply the next record write, then drop its response.
        #[cfg(feature = "journal")]
        record_drop_response: Mutex<bool>,
        /// Durable record operation receipts and delete-final tombstones.
        #[cfg(feature = "journal")]
        record_ops: Mutex<std::collections::BTreeMap<String, i64>>,
        #[cfg(feature = "journal")]
        record_revisions: Mutex<std::collections::BTreeMap<String, i64>>,
        #[cfg(feature = "journal")]
        record_tombs: Mutex<std::collections::BTreeSet<String>>,
        #[cfg(feature = "journal")]
        record: Mutex<std::collections::BTreeMap<String, crate::record::RecordPush>>,
        #[cfg(feature = "journal")]
        letters: Mutex<Vec<crate::journal::ServerLetter>>,
        #[cfg(feature = "journal")]
        embeds: Mutex<Vec<(String, String)>>,
        #[cfg(feature = "journal")]
        letter_text: Mutex<String>,
        /// Reviewed knowledge Mira cannot find yet, how many each batch
        /// embeds, and every edge-function call (name, body).
        #[cfg(feature = "journal")]
        knowledge_pending: Mutex<u32>,
        #[cfg(feature = "journal")]
        embed_per_batch: Mutex<u32>,
        #[cfg(feature = "journal")]
        functions: Mutex<Vec<(String, serde_json::Value)>>,
        /// The speech service: what it can do, the WAVs it heard, what it said.
        #[cfg(feature = "voice")]
        voice: Mutex<(bool, bool)>,
        #[cfg(feature = "voice")]
        heard: Mutex<Vec<(Vec<u8>, String)>>,
        #[cfg(feature = "voice")]
        said: Mutex<Vec<String>>,
        /// The member's rows in any table (id, table, fields), for exercise
        /// runs and path enrolments.
        #[cfg(feature = "practice")]
        rows: Mutex<Vec<(String, String, serde_json::Value)>>,
        /// What `community-submit` answers next (or how it fails).
        #[cfg(feature = "community")]
        submit_answer: Mutex<Option<Result<serde_json::Value>>>,
        #[cfg(feature = "community")]
        submitted: Mutex<Vec<serde_json::Value>>,
        /// A private-note thread and its server rows, plus the lower row
        /// ceiling a transport may impose on one page and every read path.
        #[cfg(feature = "community")]
        note_thread_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "community")]
        note_message_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "community")]
        note_page_cap: Mutex<Option<usize>>,
        #[cfg(feature = "community")]
        note_thread_cap: Mutex<Option<usize>>,
        #[cfg(feature = "community")]
        note_block_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "community")]
        note_block_cap: Mutex<Option<usize>>,
        #[cfg(feature = "community")]
        note_request_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "community")]
        note_request_cap: Mutex<Option<usize>>,
        #[cfg(feature = "community")]
        note_reads: Mutex<Vec<String>>,
        /// Server-held community saves/posts/holds for saved-shelf paging
        /// regressions, plus every save-scan path requested.
        #[cfg(feature = "community")]
        community_save_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "community")]
        community_post_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "community")]
        community_hold_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "community")]
        community_save_reads: Mutex<Vec<String>>,
        /// Every profile post-scan path requested.
        #[cfg(feature = "community")]
        community_profile_post_reads: Mutex<Vec<String>>,
        /// Every thread reply-scan path requested.
        #[cfg(feature = "community")]
        community_thread_reply_reads: Mutex<Vec<String>>,
        /// Server-held shared check-ins, their hold flags and every scan path.
        #[cfg(feature = "community")]
        community_checkin_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "community")]
        community_checkin_hold_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "community")]
        community_checkin_reads: Mutex<Vec<String>>,
        #[cfg(feature = "community")]
        community_checkin_hold_reads: Mutex<Vec<String>>,
        /// Server-held Mira conversations and messages for inbox-preview
        /// paging regressions.
        #[cfg(feature = "mira")]
        chat_thread_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "mira")]
        chat_message_rows: Mutex<Vec<serde_json::Value>>,
        #[cfg(feature = "mira")]
        chat_thread_cap: Mutex<Option<usize>>,
        /// Calls for the cash ledger (accounts or events).
        ledger_reads: Mutex<u32>,
        /// The portfolio the server holds, how the next read fails
        /// (`None` = it answers), and how many reads there were.
        #[cfg(feature = "portfolio")]
        portfolio: Mutex<crate::portfolio::ServerPortfolio>,
        #[cfg(feature = "portfolio")]
        portfolio_fails: Mutex<Option<CoreError>>,
        #[cfg(feature = "portfolio")]
        portfolio_reads: Mutex<u32>,
        /// The check-ups the server holds, and what each write sent.
        #[cfg(feature = "checkups")]
        checkups: Mutex<crate::checkups::ServerCheckups>,
        #[cfg(feature = "checkups")]
        checkup_writes: Mutex<Vec<serde_json::Value>>,
        /// Accounts added through the app, and every direct write to the
        /// holder's own tables (table, body).
        #[cfg(feature = "portfolio")]
        added_accounts: Mutex<Vec<ServerAccount>>,
        #[cfg(feature = "portfolio")]
        own_writes: Mutex<Vec<(String, serde_json::Value)>>,
        /// The trades the server holds, every trades write (table or
        /// action, and its body), and what `invest-bot` answers next.
        #[cfg(feature = "trades")]
        trades: Mutex<crate::trades::ServerTrades>,
        #[cfg(feature = "trades")]
        trade_writes: Mutex<Vec<(String, serde_json::Value)>>,
        #[cfg(feature = "trades")]
        bot_answers: Mutex<Vec<(u16, serde_json::Value)>>,
        #[cfg(feature = "trades")]
        bot_tokens: Mutex<Vec<String>>,
        /// Tally as the server holds her, and every `invest-ai` call.
        #[cfg(feature = "tally")]
        tally: Mutex<crate::tally::ServerTally>,
        #[cfg(feature = "tally")]
        ai_calls: Mutex<Vec<serde_json::Value>>,
        /// The Charter as the server holds it.
        #[cfg(feature = "charter")]
        charters: Mutex<crate::charter::ServerCharters>,
        /// Draft writes fail as if offline.
        #[cfg(feature = "charter")]
        charter_writes_fail: Mutex<bool>,
        /// Apply the next draft write, then drop its response.
        #[cfg(feature = "charter")]
        lose_next_charter_response: Mutex<bool>,
        /// Server-owned draft revision and durable write receipts.
        #[cfg(feature = "charter")]
        charter_revision: Mutex<i64>,
        #[cfg(feature = "charter")]
        charter_operations: Mutex<HashMap<String, (serde_json::Value, serde_json::Value)>>,
        /// The headlines and mutes the server holds, the symbols the last
        /// read asked for, and how the next mute write fails.
        #[cfg(feature = "news")]
        news: Mutex<crate::news::ServerNews>,
        #[cfg(feature = "news")]
        news_asked: Mutex<Vec<String>>,
        #[cfg(feature = "news")]
        mute_fails: Mutex<Option<CoreError>>,
    }

    impl Fake {
        fn tick(&self) -> String {
            let mut c = self.clock.lock().unwrap();
            *c += 1;
            format!(
                "2026-11-10T{:02}:{:02}:{:02}Z",
                *c / 3600,
                *c / 60 % 60,
                *c % 60
            )
        }

        /// The model proposes a memory (an AI function, with the service role).
        fn propose(&self, id: &str, text: &str) {
            let at = self.tick();
            self.memories.lock().unwrap().push(crate::memory::ServerMemory {
                id: id.into(),
                kind: Some("fact".into()),
                subject_kind: None,
                subject_ref: None,
                text: Some(text.into()),
                source: "model_proposed".into(),
                provenance: serde_json::json!([{ "table": "invest_chat_messages", "id": "t1" }]),
                assistant_consent_at: None,
                confirmed_at: None,
                review_at: None,
                expires_at: None,
                created_at: at.clone(),
                updated_at: at,
                deleted_at: None,
                consent_revision: 0,
                change_seq: i64::from(*self.clock.lock().unwrap()),
            });
        }

        fn memory(&self, id: &str) -> Option<crate::memory::ServerMemory> {
            self.memories
                .lock()
                .unwrap()
                .iter()
                .find(|m| m.id == id)
                .cloned()
        }

        fn memory_receipt(
            &self,
            rows: &[crate::memory::ServerMemory],
            operation_id: &str,
            memory_id: Option<&str>,
            result: &str,
        ) -> crate::memory::MemoryReceipt {
            let epoch = *self.memory_epoch.lock().unwrap();
            let state = memory_id.and_then(|id| {
                rows.iter()
                    .find(|r| r.id == id)
                    .map(|r| crate::memory::MemoryReceiptState {
                        epoch,
                        revision: r.consent_revision,
                        confirmed: r.confirmed_at.is_some(),
                        consent: r.assistant_consent_at.is_some(),
                        deleted: r.deleted_at.is_some(),
                        change_seq: r.change_seq,
                    })
            });
            crate::memory::MemoryReceipt {
                operation_id: operation_id.to_owned(),
                memory_id: memory_id.map(str::to_owned),
                result: result.to_owned(),
                epoch,
                state,
            }
        }

        fn next_memory_seq(&self) -> (String, i64) {
            let at = self.tick();
            let seq = i64::from(*self.clock.lock().unwrap());
            (at, seq)
        }

        fn lose_response(&self) -> bool {
            let mut flag = self.lose_next_memory_response.lock().unwrap();
            let was_set = *flag;
            *flag = false;
            was_set
        }
    }

    impl Fake {
        fn new() -> Arc<Self> {
            let f = Self::default();
            *f.balance.lock().unwrap() = "100".into();
            *f.token.lock().unwrap() = "t1".into();
            Arc::new(f)
        }
    }

    /// The check-up structure a write sent, as the table keeps it.
    #[cfg(feature = "checkups")]
    fn spec_from(c: &mut crate::checkups::ServerCheckup, row: &serde_json::Value) {
        let text = |k: &str| row.get(k).map(|v| v.as_str().map(str::to_owned));
        if let Some(v) = text("archetype") {
            c.archetype = v;
        }
        if let Some(v) = row.get("drivers") {
            c.drivers = v.clone();
        }
        if let Some(v) = row.get("expected_drawdown") {
            c.expected_drawdown = (!v.is_null()).then(|| v.clone());
        }
        if let Some(v) = row.get("next_review") {
            c.next_review = (!v.is_null()).then(|| v.clone());
        }
        if let Some(v) = text("not_betting_on") {
            c.not_betting_on = v;
        }
    }

    struct Shared(Arc<Fake>);

    #[cfg(any(feature = "community", feature = "mira"))]
    fn percent_decoded(input: &str) -> String {
        let bytes = input.as_bytes();
        let mut out = Vec::with_capacity(bytes.len());
        let mut index = 0;
        while index < bytes.len() {
            if bytes[index] == b'%'
                && index + 2 < bytes.len()
                && let Ok(value) = u8::from_str_radix(&input[index + 1..index + 3], 16)
            {
                out.push(value);
                index += 3;
                continue;
            }
            out.push(bytes[index]);
            index += 1;
        }
        String::from_utf8(out).unwrap_or_else(|_| input.to_owned())
    }

    #[cfg(any(feature = "community", feature = "mira"))]
    fn fake_keyset_page(
        mut rows: Vec<serde_json::Value>,
        path: &str,
        cap: usize,
    ) -> serde_json::Value {
        let decoded = percent_decoded(path);
        let limit = decoded
            .split(['?', '&'])
            .find_map(|part| part.strip_prefix("limit="))
            .and_then(|value| value.parse::<usize>().ok())
            .unwrap_or(usize::MAX);
        for part in decoded.split(['?', '&']) {
            for column in ["id", "member_a", "member_b", "sender_id", "recipient_id"] {
                if let Some(wanted) = part.strip_prefix(&format!("{column}=eq.")) {
                    rows.retain(|row| row[column].as_str() == Some(wanted));
                }
            }
            if let Some(wanted) = part.strip_prefix("created_at=gt.") {
                rows.retain(|row| row["created_at"].as_str().unwrap_or_default() > wanted);
            }
        }
        rows.sort_by(|a, b| {
            let key = |row: &serde_json::Value| {
                (
                    row["created_at"].as_str().unwrap_or_default().to_owned(),
                    row["id"].as_str().unwrap_or_default().to_owned(),
                )
            };
            key(b).cmp(&key(a))
        });
        if let Some(mark) = decoded.find("created_at.lt.\"") {
            let rest = &decoded[mark + "created_at.lt.\"".len()..];
            let created = rest.split('\"').next().unwrap_or_default().to_owned();
            let id_mark = decoded
                .find("id.lt.\"")
                .unwrap_or_else(|| panic!("missing backward inbox id cursor: {decoded}"));
            let rest = &decoded[id_mark + "id.lt.\"".len()..];
            let id = rest.split('\"').next().unwrap_or_default().to_owned();
            rows.retain(|row| {
                (
                    row["created_at"].as_str().unwrap_or_default().to_owned(),
                    row["id"].as_str().unwrap_or_default().to_owned(),
                ) < (created.clone(), id.clone())
            });
        } else if let Some(mark) = decoded.find("&created_at=lt.") {
            let rest = &decoded[mark + "&created_at=lt.".len()..];
            let before = rest.split('&').next().unwrap_or_default();
            rows.retain(|row| row["created_at"].as_str().unwrap_or_default() < before);
        }
        rows.truncate(limit.min(cap));
        serde_json::json!(rows)
    }

    #[cfg(feature = "community")]
    fn fake_composite_key_page(
        mut rows: Vec<serde_json::Value>,
        path: &str,
        time_column: &str,
    ) -> serde_json::Value {
        let decoded = percent_decoded(path);
        let limit = decoded
            .split(['?', '&'])
            .find_map(|part| part.strip_prefix("limit="))
            .and_then(|value| value.parse::<usize>().ok())
            .unwrap_or(usize::MAX);
        rows.sort_by(|a, b| {
            let key = |row: &serde_json::Value| {
                (
                    row[time_column].as_str().unwrap_or_default().to_owned(),
                    row["id"].as_str().unwrap_or_default().to_owned(),
                )
            };
            key(b).cmp(&key(a))
        });
        let time_mark = format!("{time_column}.lt.\"");
        if let Some(mark) = decoded.find(&time_mark) {
            let rest = &decoded[mark + time_mark.len()..];
            let created = rest.split('\"').next().unwrap_or_default().to_owned();
            let id_mark = decoded
                .find("id.lt.\"")
                .unwrap_or_else(|| panic!("missing backward profile id cursor: {decoded}"));
            let rest = &decoded[id_mark + "id.lt.\"".len()..];
            let id = rest.split('\"').next().unwrap_or_default().to_owned();
            rows.retain(|row| {
                (
                    row[time_column].as_str().unwrap_or_default().to_owned(),
                    row["id"].as_str().unwrap_or_default().to_owned(),
                ) < (created.clone(), id.clone())
            });
        }
        rows.truncate(limit);
        serde_json::json!(rows)
    }

    #[cfg(feature = "community")]
    fn fake_single_key_page(
        mut rows: Vec<serde_json::Value>,
        path: &str,
        cap: usize,
        column: &str,
    ) -> serde_json::Value {
        let decoded = percent_decoded(path);
        let limit = decoded
            .split(['?', '&'])
            .find_map(|part| part.strip_prefix("limit="))
            .and_then(|value| value.parse::<usize>().ok())
            .unwrap_or(usize::MAX);
        rows.sort_by(|a, b| {
            let key = |row: &serde_json::Value| row[column].as_str().unwrap_or_default().to_owned();
            key(a).cmp(&key(b))
        });
        let marker = format!("{column}=gt.");
        if let Some(mark) = decoded.find(&marker) {
            let rest = &decoded[mark + marker.len()..];
            let after = rest.split('&').next().unwrap_or_default();
            rows.retain(|row| row[column].as_str().unwrap_or_default() > after);
        }
        rows.truncate(limit.min(cap));
        serde_json::json!(rows)
    }

    #[cfg(feature = "community")]
    fn fake_community_profile_page(args: &serde_json::Value) -> serde_json::Value {
        serde_json::json!([{
            "handle": args["p_handle"].as_str().unwrap_or_default(),
            "about": "",
            "following": false,
            "mine": false,
        }])
    }

    #[cfg(feature = "community")]
    impl Shared {
        fn knowledge_pending(&self) -> serde_json::Value {
            serde_json::json!(*self.0.knowledge_pending.lock().unwrap())
        }

        fn fake_shared_checkin_page(&self, path: &str) -> serde_json::Value {
            self.0
                .community_checkin_reads
                .lock()
                .unwrap()
                .push(path.to_owned());
            let rows = self.0.community_checkin_rows.lock().unwrap().clone();
            fake_keyset_page(rows, path, usize::MAX)
        }

        fn fake_shared_checkin_hold_page(&self, path: &str) -> serde_json::Value {
            self.0
                .community_checkin_hold_reads
                .lock()
                .unwrap()
                .push(path.to_owned());
            let decoded = percent_decoded(path);
            let mut rows = self.0.community_checkin_hold_rows.lock().unwrap().clone();
            if let Some(mark) = decoded.find("checkin_id=in.(") {
                let rest = &decoded[mark + "checkin_id=in.(".len()..];
                let end = rest.find(')').unwrap_or(rest.len());
                let ids: Vec<&str> = rest[..end].split(',').collect();
                rows.retain(|row| {
                    row["checkin_id"]
                        .as_str()
                        .is_some_and(|checkin_id| ids.contains(&checkin_id))
                });
            }
            serde_json::json!(rows)
        }

        fn community_post_page(&self, path: &str) -> serde_json::Value {
            let decoded = percent_decoded(path);
            let mut rows = self.0.community_post_rows.lock().unwrap().clone();
            if decoded.contains("handle_text=ilike.") && decoded.contains("parent_id=is.null") {
                self.0
                    .community_profile_post_reads
                    .lock()
                    .unwrap()
                    .push(path.to_owned());
                let handle = decoded
                    .split(['?', '&'])
                    .find_map(|part| part.strip_prefix("handle_text=ilike."))
                    .unwrap_or_default()
                    .to_owned();
                rows.retain(|row| {
                    row["handle_text"]
                        .as_str()
                        .is_some_and(|text| text.eq_ignore_ascii_case(&handle))
                        && row["status"].as_str() == Some("published")
                        && row["parent_id"].is_null()
                });
                return fake_composite_key_page(rows, path, "published_at");
            }
            if decoded.contains("parent_id=eq.")
                && decoded.contains("order=created_at.desc,id.desc")
            {
                self.0
                    .community_thread_reply_reads
                    .lock()
                    .unwrap()
                    .push(path.to_owned());
                let parent = decoded
                    .split(['?', '&'])
                    .find_map(|part| part.strip_prefix("parent_id=eq."))
                    .unwrap_or_default();
                rows.retain(|row| row["parent_id"].as_str() == Some(parent));
                return fake_composite_key_page(rows, path, "created_at");
            }
            if let Some(mark) = decoded.find("id=in.(") {
                let rest = &decoded[mark + "id=in.(".len()..];
                let end = rest.find(')').unwrap_or(rest.len());
                let ids: Vec<&str> = rest[..end].split(',').collect();
                rows.retain(|row| row["id"].as_str().is_some_and(|id| ids.contains(&id)));
            }
            if decoded.contains("status=eq.published") {
                rows.retain(|row| row["status"].as_str() == Some("published"));
            }
            serde_json::json!(rows)
        }

        fn community_rows(&self, path: &str) -> Option<Result<serde_json::Value>> {
            #[cfg(feature = "community")]
            if path.starts_with("/rest/v1/community_checkins?") {
                return Some(Ok(self.fake_shared_checkin_page(path)));
            }
            #[cfg(feature = "community")]
            if path.starts_with("/rest/v1/community_checkin_holds?") {
                return Some(Ok(self.fake_shared_checkin_hold_page(path)));
            }
            #[cfg(feature = "community")]
            if path.starts_with("/rest/v1/community_saves?") {
                self.0
                    .community_save_reads
                    .lock()
                    .unwrap()
                    .push(path.to_owned());
                let decoded = percent_decoded(path);
                let mut rows = self.0.community_save_rows.lock().unwrap().clone();
                if let Some(mark) = decoded.find("post_id=in.(") {
                    let rest = &decoded[mark + "post_id=in.(".len()..];
                    let end = rest.find(')').unwrap_or(rest.len());
                    let ids: Vec<&str> = rest[..end].split(',').collect();
                    rows.retain(|row| {
                        row["post_id"]
                            .as_str()
                            .is_some_and(|post_id| ids.contains(&post_id))
                    });
                    return Some(Ok(serde_json::json!(rows)));
                }
                if decoded.contains("order=created_at.desc") {
                    rows.sort_by(|a, b| {
                        let key = |row: &serde_json::Value| {
                            (
                                row["created_at"].as_str().unwrap_or_default().to_owned(),
                                row["post_id"].as_str().unwrap_or_default().to_owned(),
                            )
                        };
                        key(b).cmp(&key(a))
                    });
                    let limit = decoded
                        .split(['?', '&'])
                        .find_map(|part| part.strip_prefix("limit="))
                        .and_then(|value| value.parse::<usize>().ok())
                        .unwrap_or(usize::MAX);
                    rows.truncate(limit);
                    return Some(Ok(serde_json::json!(rows)));
                }
                return Some(Ok(fake_single_key_page(rows, path, usize::MAX, "post_id")));
            }
            #[cfg(feature = "community")]
            if path.starts_with("/rest/v1/community_posts?") {
                return Some(Ok(self.community_post_page(path)));
            }
            #[cfg(feature = "community")]
            if path.starts_with("/rest/v1/community_holds?") {
                let decoded = percent_decoded(path);
                let mut rows = self.0.community_hold_rows.lock().unwrap().clone();
                if let Some(mark) = decoded.find("post_id=in.(") {
                    let rest = &decoded[mark + "post_id=in.(".len()..];
                    let end = rest.find(')').unwrap_or(rest.len());
                    let ids: Vec<&str> = rest[..end].split(',').collect();
                    rows.retain(|row| {
                        row["post_id"]
                            .as_str()
                            .is_some_and(|post_id| ids.contains(&post_id))
                    });
                }
                return Some(Ok(serde_json::json!(rows)));
            }
            None
        }
    }

    impl Remote for Shared {
        fn domain(&self) -> &'static str {
            if *self.0.wellness.lock().unwrap() {
                "wellness"
            } else {
                "invest"
            }
        }
        fn request_code(&self, _: &str) -> Result<()> {
            Ok(())
        }
        fn verify_code(&self, email: &str, code: &str) -> Result<Session> {
            if code != "123456" {
                return Err(CoreError::Rejected("otp_expired".into()));
            }
            Ok(Session {
                access_token: self.0.token.lock().unwrap().clone(),
                refresh_token: "r".into(),
                expires_at: OffsetDateTime::now_utc().unix_timestamp() + 3600,
                user_id: if email.starts_with("other") {
                    "u2".into()
                } else {
                    "u1".into()
                },
                email: email.into(),
            })
        }
        fn get_user(&self, access_token: &str) -> Result<crate::remote::AuthUser> {
            if access_token == "dead" {
                return Err(CoreError::SignedOut);
            }
            Ok(crate::remote::AuthUser {
                id: "u1".into(),
                email: "m@example.ca".into(),
            })
        }
        fn refresh(&self, _: &str) -> Result<Session> {
            *self.0.refreshes.lock().unwrap() += 1;
            if *self.0.refresh_signed_out.lock().unwrap() {
                return Err(CoreError::SignedOut);
            }
            *self.0.token.lock().unwrap() = "t2".into();
            Ok(Session {
                access_token: "t2".into(),
                refresh_token: "r2".into(),
                expires_at: OffsetDateTime::now_utc().unix_timestamp() + 3600,
                user_id: "u1".into(),
                email: "m@example.ca".into(),
            })
        }
        fn record_cash(&self, token: &str, op: &PendingCash) -> Result<()> {
            if token != *self.0.token.lock().unwrap() {
                return Err(CoreError::SignedOut);
            }
            let pause = self.0.pause.lock().unwrap().take();
            if let Some((entered, resume)) = pause {
                entered.send(()).unwrap();
                resume.recv().unwrap();
            }
            if let Some(Some(e)) = self.0.script.lock().unwrap().pop_front() {
                return Err(e);
            }
            if self.0.applied.lock().unwrap().insert(op.op_id.clone()) {
                let mut bal = self.0.balance.lock().unwrap();
                let amt = parse_server_decimal(&op.amount)?;
                let next = parse_server_decimal(&bal)?
                    + if op.kind == CashKind::Withdrawal {
                        -amt
                    } else {
                        amt
                    };
                *bal = to_wire(next);
                self.0.events.lock().unwrap().insert(
                    0,
                    ServerCashEvent {
                        id: format!("srv-{}", op.op_id),
                        account_id: op.account_id.clone(),
                        kind: op.kind.as_str().into(),
                        amount: op.amount.clone(),
                        currency: "CAD".into(),
                        balance_after: bal.clone(),
                        note: op.note.clone(),
                        created_at: "2026-11-08T12:00:00Z".into(),
                    },
                );
            }
            let mut lose = self.0.lose_next_response.lock().unwrap();
            if *lose {
                *lose = false;
                return Err(CoreError::Offline);
            }
            Ok(())
        }
        fn fetch_accounts(&self, _: &str) -> Result<Vec<ServerAccount>> {
            *self.0.ledger_reads.lock().unwrap() += 1;
            #[allow(unused_mut)]
            let mut all = vec![ServerAccount {
                id: "a1".into(),
                name: "TFSA".into(),
                kind: "external".into(),
                base_currency: "CAD".into(),
                cash_balance: self.0.balance.lock().unwrap().clone(),
                status: "active".into(),
            }];
            #[cfg(feature = "portfolio")]
            all.extend(self.0.added_accounts.lock().unwrap().iter().cloned());
            Ok(all)
        }
        fn fetch_cash_events(&self, _: &str, _: u32) -> Result<Vec<ServerCashEvent>> {
            Ok(self.0.events.lock().unwrap().clone())
        }
        #[cfg(feature = "portfolio")]
        fn fetch_portfolio(&self, _: &str, _: u32) -> Result<crate::portfolio::ServerPortfolio> {
            *self.0.portfolio_reads.lock().unwrap() += 1;
            if let Some(e) = self.0.portfolio_fails.lock().unwrap().take() {
                return Err(e);
            }
            Ok(self.0.portfolio.lock().unwrap().clone())
        }

        #[cfg(feature = "checkups")]
        fn fetch_checkups(&self, _: &str) -> Result<crate::checkups::ServerCheckups> {
            Ok(self.0.checkups.lock().unwrap().clone())
        }
        #[cfg(feature = "checkups")]
        fn answer_check(&self, _: &str, thesis: &str, check: &str, answer: &str) -> Result<String> {
            self.0.checkup_writes.lock().unwrap().push(serde_json::json!({
                "action": "answer-check", "thesisId": thesis, "checkId": check, "answer": answer,
            }));
            // As the server does: one "no" reaches a deal-breaker at once.
            Ok(if answer == "no" { "broken" } else { "healthy" }.into())
        }
        #[cfg(feature = "checkups")]
        fn save_checks(
            &self,
            _: &str,
            thesis: &str,
            checks: &serde_json::Value,
            reason: Option<&str>,
        ) -> Result<(serde_json::Value, String)> {
            self.0
                .checkup_writes
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "action": "save-checks", "thesisId": thesis, "checks": checks, "reason": reason,
                }));
            let mut s = self.0.checkups.lock().unwrap();
            let c = s.checkups.iter_mut().find(|c| c.id == thesis).unwrap();
            let before = c.checks.as_array().cloned().unwrap_or_default();
            let after = checks.as_array().cloned().unwrap_or_default();
            // Removing the reached one loosens it: the server asks why.
            let loosened = before
                .iter()
                .any(|k| k["id"] == "c1" && !after.iter().any(|a| a["id"] == "c1"));
            if loosened && reason.is_none() {
                return Err(CoreError::Rejected("rewrite_reason_required".into()));
            }
            // The server mints an id and a day for a new question.
            let minted: Vec<serde_json::Value> = after
                .into_iter()
                .enumerate()
                .map(|(i, mut k)| {
                    if k.get("id").is_none() {
                        k["id"] = serde_json::json!(format!("new{i}"));
                        k["addedAt"] = serde_json::json!("2026-11-20T00:00:00Z");
                    }
                    k
                })
                .collect();
            c.checks = serde_json::Value::Array(minted.clone());
            Ok((serde_json::Value::Array(minted), c.status.clone()))
        }
        #[cfg(feature = "checkups")]
        fn set_signal_status(&self, _: &str, id: &str, status: &str) -> Result<()> {
            self.0
                .checkup_writes
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "signal": id, "status": status,
                }));
            Ok(())
        }

        #[cfg(feature = "portfolio")]
        #[allow(clippy::too_many_lines)]
        fn put_invest_row(
            &self,
            token: &str,
            table: &str,
            _: &str,
            row: &serde_json::Value,
        ) -> Result<serde_json::Value> {
            use serde_json::json;
            if token != *self.0.token.lock().unwrap() {
                return Err(CoreError::SignedOut);
            }
            self.0
                .own_writes
                .lock()
                .unwrap()
                .push((table.into(), row.clone()));
            let id = row.get("id").and_then(serde_json::Value::as_str);
            let n = self.0.own_writes.lock().unwrap().len();
            match table {
                "invest_accounts" => {
                    let mut added = self.0.added_accounts.lock().unwrap();
                    let a = if let Some(id) = id {
                        let a = added
                            .iter_mut()
                            .find(|a| a.id == id)
                            .ok_or_else(|| CoreError::Rejected("not_found".into()))?;
                        a.name = row["name"].as_str().unwrap().into();
                        a.clone()
                    } else {
                        // The server's guard: a new account has no cash.
                        let a = ServerAccount {
                            id: format!("new-a{n}"),
                            name: row["name"].as_str().unwrap().into(),
                            kind: row["kind"].as_str().unwrap().into(),
                            base_currency: row["base_currency"].as_str().unwrap().into(),
                            cash_balance: "0".into(),
                            status: "active".into(),
                        };
                        added.push(a.clone());
                        a
                    };
                    Ok(json!({
                        "id": a.id, "name": a.name, "kind": a.kind,
                        "base_currency": a.base_currency, "cash_balance": a.cash_balance,
                        "status": a.status,
                    }))
                }
                #[cfg(feature = "checkups")]
                "invest_theses" => {
                    let mut s = self.0.checkups.lock().unwrap();
                    let c = if let Some(id) = id {
                        let c = s
                            .checkups
                            .iter_mut()
                            .find(|c| c.id == id)
                            .ok_or_else(|| CoreError::Rejected("not_found".into()))?;
                        // Only the parts sent move.
                        if let Some(thesis) = row.get("thesis").and_then(serde_json::Value::as_str)
                        {
                            // The French follows the English: a new reason clears it.
                            if c.thesis != thesis {
                                c.thesis_fr = None;
                            }
                            thesis.clone_into(&mut c.thesis);
                        }
                        if let Some(intent) = row.get("intent").and_then(serde_json::Value::as_str)
                        {
                            intent.clone_into(&mut c.intent);
                        }
                        spec_from(c, row);
                        c.clone()
                    } else {
                        let class = row["asset_class"].as_str().unwrap();
                        let symbol = row["symbol"].as_str().unwrap();
                        if s.checkups
                            .iter()
                            .any(|c| c.asset_class == class && c.symbol == symbol)
                        {
                            return Err(CoreError::Rejected("23505".into()));
                        }
                        // The server's guard: nothing is checked yet.
                        let c = crate::checkups::ServerCheckup {
                            id: format!("new-t{n}"),
                            asset_class: class.into(),
                            symbol: symbol.into(),
                            thesis: row["thesis"].as_str().unwrap().into(),
                            thesis_fr: None,
                            intent: row["intent"].as_str().unwrap().into(),
                            checks: json!([]),
                            status: "unscanned".into(),
                            eval_detail: None,
                            last_evaluated_at: None,
                            reaffirmed_at: None,
                            broken_since: None,
                            next_review: None,
                            archetype: None,
                            drivers: serde_json::Value::Null,
                            expected_drawdown: None,
                            not_betting_on: None,
                            break_rules: serde_json::Value::Null,
                            drift_rules: serde_json::Value::Null,
                        };
                        let mut c = c;
                        spec_from(&mut c, row);
                        s.checkups.push(c.clone());
                        c
                    };
                    Ok(json!({
                        "id": c.id, "asset_class": c.asset_class, "symbol": c.symbol,
                        "thesis": c.thesis, "thesis_fr": c.thesis_fr, "intent": c.intent,
                        "checks": c.checks, "status": c.status, "eval_detail": c.eval_detail,
                        "last_evaluated_at": c.last_evaluated_at,
                        "reaffirmed_at": c.reaffirmed_at, "broken_since": c.broken_since,
                        "next_review": c.next_review, "archetype": c.archetype,
                        "drivers": c.drivers, "expected_drawdown": c.expected_drawdown,
                        "not_betting_on": c.not_betting_on,
                    }))
                }
                #[cfg(feature = "checkups")]
                "invest_strategies" => {
                    let mut s = self.0.checkups.lock().unwrap();
                    let r = if let Some(id) = id {
                        let r = s
                            .rules
                            .iter_mut()
                            .find(|r| r.id == id)
                            .ok_or_else(|| CoreError::Rejected("not_found".into()))?;
                        if let Some(v) = row.get("name").and_then(serde_json::Value::as_str) {
                            v.clone_into(&mut r.name);
                        }
                        if let Some(v) = row.get("cadence").and_then(serde_json::Value::as_str) {
                            v.clone_into(&mut r.cadence);
                        }
                        if let Some(v) = row.get("enabled").and_then(serde_json::Value::as_bool) {
                            r.enabled = v;
                        }
                        if let Some(v) = row.get("rules") {
                            r.rules = v.clone();
                        }
                        if let Some(v) = row.get("scope") {
                            r.scope = v.clone();
                        }
                        r.clone()
                    } else {
                        let r = crate::checkups::ServerRule {
                            id: format!("new-r{n}"),
                            name: row["name"].as_str().unwrap().into(),
                            enabled: row["enabled"].as_bool().unwrap(),
                            cadence: row["cadence"].as_str().unwrap().into(),
                            rules: row["rules"].clone(),
                            scope: row["scope"].clone(),
                        };
                        s.rules.push(r.clone());
                        r
                    };
                    Ok(json!({
                        "id": r.id, "name": r.name, "enabled": r.enabled, "cadence": r.cadence,
                        "rules": r.rules, "scope": r.scope,
                    }))
                }
                #[cfg(feature = "checkups")]
                "invest_goals" => {
                    let mut s = self.0.checkups.lock().unwrap();
                    let target = row["target"]
                        .as_str()
                        .map_or_else(|| row["target"].to_string(), str::to_owned);
                    let deadline = row["deadline"].as_str().map(str::to_owned);
                    let g = if let Some(id) = id {
                        let g = s
                            .goals
                            .iter_mut()
                            .find(|g| g.id == id)
                            .ok_or_else(|| CoreError::Rejected("not_found".into()))?;
                        row["title"].as_str().unwrap().clone_into(&mut g.title);
                        row["metric"].as_str().unwrap().clone_into(&mut g.metric);
                        row["op"].as_str().unwrap().clone_into(&mut g.op);
                        g.target = target;
                        g.deadline = deadline;
                        // The guard: the client may only reset the verdict.
                        if row.get("status").and_then(serde_json::Value::as_str)
                            == Some("unscanned")
                        {
                            g.status = "unscanned".into();
                            g.last_evaluated_at = None;
                            g.observed = None;
                        }
                        g.clone()
                    } else {
                        let g = crate::checkups::ServerGoal {
                            id: format!("new-g{n}"),
                            title: row["title"].as_str().unwrap().into(),
                            metric: row["metric"].as_str().unwrap().into(),
                            op: row["op"].as_str().unwrap().into(),
                            target,
                            deadline,
                            status: "unscanned".into(),
                            observed: None,
                            last_evaluated_at: None,
                        };
                        s.goals.push(g.clone());
                        g
                    };
                    Ok(json!({
                        "id": g.id, "title": g.title, "metric": g.metric, "op": g.op,
                        "target": g.target, "deadline": g.deadline, "status": g.status,
                        "observed": g.observed, "last_evaluated_at": g.last_evaluated_at,
                    }))
                }
                #[cfg(feature = "checkups")]
                "invest_scan_items" => {
                    let mut s = self.0.checkups.lock().unwrap();
                    let t = if let Some(id) = id {
                        let t = s
                            .topics
                            .iter_mut()
                            .find(|t| t.id == id)
                            .ok_or_else(|| CoreError::Rejected("not_found".into()))?;
                        if let Some(v) = row.get("theme").and_then(serde_json::Value::as_str) {
                            v.clone_into(&mut t.theme);
                        }
                        if let Some(v) = row.get("direction").and_then(serde_json::Value::as_str) {
                            v.clone_into(&mut t.direction);
                        }
                        if let Some(v) = row.get("symbols") {
                            t.symbols = v.clone();
                        }
                        if let Some(v) = row.get("note") {
                            t.note = v.as_str().map(str::to_owned);
                        }
                        t.last_reviewed_at = row["last_reviewed_at"].as_str().map(str::to_owned);
                        t.clone()
                    } else {
                        let t = crate::checkups::ServerTopic {
                            id: format!("new-s{n}"),
                            theme: row["theme"].as_str().unwrap().into(),
                            direction: row["direction"].as_str().unwrap().into(),
                            symbols: row["symbols"].clone(),
                            note: row["note"].as_str().map(str::to_owned),
                            last_reviewed_at: row["last_reviewed_at"].as_str().map(str::to_owned),
                        };
                        s.topics.push(t.clone());
                        t
                    };
                    Ok(json!({
                        "id": t.id, "theme": t.theme, "direction": t.direction,
                        "symbols": t.symbols, "note": t.note, "last_reviewed_at": t.last_reviewed_at,
                    }))
                }
                _ => Err(CoreError::Rejected("42501".into())),
            }
        }
        #[cfg(feature = "portfolio")]
        fn delete_invest_row(&self, _: &str, table: &str, id: &str) -> Result<()> {
            self.0
                .own_writes
                .lock()
                .unwrap()
                .push((format!("delete {table}"), serde_json::json!(id)));
            #[cfg(feature = "checkups")]
            {
                let mut s = self.0.checkups.lock().unwrap();
                s.checkups.retain(|c| c.id != id);
                s.rules.retain(|r| r.id != id);
                s.goals.retain(|g| g.id != id);
                s.topics.retain(|t| t.id != id);
            }
            Ok(())
        }

        #[cfg(feature = "trades")]
        fn fetch_trades(&self, _: &str) -> Result<crate::trades::ServerTrades> {
            Ok(self.0.trades.lock().unwrap().clone())
        }
        #[cfg(feature = "trades")]
        fn put_trade_row(
            &self,
            _: &str,
            table: &str,
            row: &serde_json::Value,
        ) -> Result<serde_json::Value> {
            self.0
                .trade_writes
                .lock()
                .unwrap()
                .push((table.into(), row.clone()));
            let mut t = self.0.trades.lock().unwrap();
            let mut row = row.clone();
            if row.get("id").is_none() {
                let n = t.orders.len() + t.watchlist.len() + t.recurring.len() + t.scenarios.len();
                row["id"] = serde_json::json!(format!("new{n}"));
            }
            row["created_at"] = serde_json::json!(self.0.tick());
            let id = row["id"].as_str().unwrap().to_string();
            #[cfg(feature = "charter")]
            if table == "invest_charters" {
                if *self.0.charter_writes_fail.lock().unwrap() {
                    return Err(CoreError::Offline);
                }
                let mut c = self.0.charters.lock().unwrap();
                if let Some(old) = c.charters.iter_mut().find(|x| x.id == id) {
                    old.body = row["body"].clone();
                } else {
                    c.charters.push(crate::charter::ServerCharter {
                        id: id.clone(),
                        version: 0,
                        status: "draft".into(),
                        body: row["body"].clone(),
                        change_reason: None,
                        signed_at: None,
                        signed_name: None,
                        stress_edit: false,
                        effective_at: None,
                        confirmed_at: None,
                        eval_state: None,
                        eval_detail: None,
                        last_evaluated_at: None,
                        sync_revision: Some(1),
                    });
                }
                return Ok(row);
            }
            match table {
                "invest_orders" => {
                    // As PostgREST does: numbers come back as numbers.
                    row["quantity"] =
                        serde_json::from_str(row["quantity"].as_str().unwrap()).unwrap();
                    t.orders.insert(
                        0,
                        serde_json::from_value(crate::trades::stringify_numbers(row.clone()))
                            .unwrap(),
                    );
                }
                "invest_watchlist" => t
                    .watchlist
                    .push(serde_json::from_value(row.clone()).unwrap()),
                "invest_recurring_contributions" => {
                    // A change answers with the whole row, its day kept.
                    if let Some(old) = t.recurring.iter().find(|r| r.id == id)
                        && row.get("next_run_on").is_none()
                    {
                        row["next_run_on"] = serde_json::json!(old.next_run_on);
                    }
                    t.recurring.retain(|r| r.id != id);
                    t.recurring
                        .push(serde_json::from_value(row.clone()).unwrap());
                }
                _ => t
                    .scenarios
                    .push(serde_json::from_value(row.clone()).unwrap()),
            }
            Ok(row)
        }
        #[cfg(feature = "trades")]
        fn delete_trade_row(&self, _: &str, table: &str, id: &str) -> Result<()> {
            self.0
                .trade_writes
                .lock()
                .unwrap()
                .push((format!("delete {table}"), serde_json::json!(id)));
            #[cfg(feature = "charter")]
            self.0
                .charters
                .lock()
                .unwrap()
                .charters
                .retain(|c| c.id != id);
            let mut t = self.0.trades.lock().unwrap();
            t.watchlist.retain(|w| w.id != id);
            t.recurring.retain(|w| w.id != id);
            t.scenarios.retain(|w| w.id != id);
            Ok(())
        }
        #[cfg(feature = "trades")]
        fn set_order_status(&self, _: &str, id: &str, status: &str) -> Result<bool> {
            self.0
                .trade_writes
                .lock()
                .unwrap()
                .push((format!("status {status}"), serde_json::json!(id)));
            let mut t = self.0.trades.lock().unwrap();
            let Some(o) = t.orders.iter_mut().find(|o| o.id == id) else {
                return Ok(false);
            };
            if !matches!(o.status.as_str(), "draft" | "queued") {
                return Ok(false);
            }
            o.status = status.into();
            Ok(true)
        }
        #[cfg(feature = "trades")]
        fn invest_bot(
            &self,
            token: &str,
            body: &serde_json::Value,
        ) -> Result<(u16, serde_json::Value)> {
            let action = body["action"].as_str().unwrap_or_default().to_string();
            self.0.bot_tokens.lock().unwrap().push(token.to_owned());
            self.0
                .trade_writes
                .lock()
                .unwrap()
                .push((action.clone(), body.clone()));
            let queued = {
                let mut a = self.0.bot_answers.lock().unwrap();
                (!a.is_empty()).then(|| a.remove(0))
            };
            if let Some(answer) = queued {
                return Ok(answer);
            }
            if matches!(action.as_str(), "execute-order" | "import-fill") {
                let mut t = self.0.trades.lock().unwrap();
                if let Some(o) = t
                    .orders
                    .iter_mut()
                    .find(|o| Some(o.id.as_str()) == body["orderId"].as_str())
                {
                    o.status = "executed".into();
                }
            }
            Ok((200, serde_json::json!({ "ok": true })))
        }

        #[cfg(feature = "tally")]
        fn fetch_tally(&self, _: &str) -> Result<crate::tally::ServerTally> {
            Ok(self.0.tally.lock().unwrap().clone())
        }
        #[cfg(feature = "tally")]
        fn fetch_thread(
            &self,
            _: &str,
            thread_id: &str,
        ) -> Result<(
            Option<crate::tally::ServerThread>,
            Vec<crate::tally::ServerMessage>,
        )> {
            let t = self.0.tally.lock().unwrap();
            let thread = t.threads.iter().find(|x| x.id == thread_id).cloned();
            let mut messages: Vec<_> = t
                .messages
                .iter()
                .filter(|m| m.thread_id == thread_id)
                .cloned()
                .collect();
            messages.sort_by(|a, b| a.created_at.cmp(&b.created_at));
            Ok((thread, messages))
        }
        #[cfg(feature = "tally")]
        fn invest_ai(&self, _: &str, body: &serde_json::Value) -> Result<(u16, serde_json::Value)> {
            if body["action"] != "calls" {
                self.0.ai_calls.lock().unwrap().push(body.clone());
            }
            if body["action"] != "chat" {
                return Ok((200, serde_json::json!({ "ok": true })));
            }
            // As the server does: a thread, the holder's words, the answer.
            let mut t = self.0.tally.lock().unwrap();
            let thread = body["threadId"]
                .as_str()
                .map_or_else(|| format!("t{}", t.threads.len() + 1), str::to_owned);
            if !t.threads.iter().any(|x| x.id == thread) {
                t.threads.push(crate::tally::ServerThread {
                    id: thread.clone(),
                    title: body["text"].as_str().map(str::to_owned),
                    closed_at: None,
                    updated_at: "2026-11-21T10:00:00Z".into(),
                });
            }
            let n = t.messages.len();
            for (i, (role, text)) in [
                ("user", body["text"].as_str().unwrap_or_default().to_owned()),
                ("assistant", "XEQT is 32% of your portfolio.".to_owned()),
            ]
            .into_iter()
            .enumerate()
            {
                t.messages.push(crate::tally::ServerMessage {
                    id: format!("m{}", n + i),
                    thread_id: thread.clone(),
                    role: role.into(),
                    content: text,
                    action: (role == "assistant").then(|| {
                        serde_json::json!({
                            "fr": "XEQT représente 32 % de votre portefeuille.",
                            "actions": [{ "kind": "draft_goal" }],
                        })
                    }),
                    action_undone: false,
                    sources: None,
                    feedback: None,
                    created_at: format!("2026-11-21T10:00:{:02}Z", n + i),
                });
            }
            Ok((200, serde_json::json!({ "ok": true, "threadId": thread })))
        }
        #[cfg(feature = "charter")]
        fn fetch_charters(&self, _: &str) -> Result<crate::charter::ServerCharters> {
            Ok(self.0.charters.lock().unwrap().clone())
        }
        #[cfg(feature = "news")]
        fn fetch_news(&self, _: &str, symbols: &[String]) -> Result<crate::news::ServerNews> {
            *self.0.news_asked.lock().unwrap() = symbols.to_vec();
            let n = self.0.news.lock().unwrap().clone();
            Ok(crate::news::ServerNews {
                headlines: n
                    .headlines
                    .into_iter()
                    .filter(|h| h.symbol.is_empty() || symbols.contains(&h.symbol))
                    .collect(),
                mutes: n.mutes,
            })
        }
        #[cfg(feature = "news")]
        fn put_news_mute(&self, _: &str, _: &str, source: &str) -> Result<()> {
            if let Some(e) = self.0.mute_fails.lock().unwrap().take() {
                return Err(e);
            }
            let mut n = self.0.news.lock().unwrap();
            if !n.mutes.iter().any(|m| m.source == source) {
                n.mutes.push(crate::news::ServerMute {
                    source: source.into(),
                });
            }
            Ok(())
        }
        #[cfg(feature = "news")]
        fn delete_news_mute(&self, _: &str, _: &str, source: &str) -> Result<()> {
            self.0
                .news
                .lock()
                .unwrap()
                .mutes
                .retain(|m| m.source != source);
            Ok(())
        }
        #[cfg(feature = "tally")]
        fn dismiss_suggestion(&self, _: &str, id: &str) -> Result<()> {
            self.0
                .tally
                .lock()
                .unwrap()
                .suggestions
                .retain(|x| x.id != id);
            Ok(())
        }

        #[cfg(feature = "guide")]
        fn push_day_mode(
            &self,
            _: &str,
            day: &str,
            mode: Option<&str>,
            operation_id: &str,
            base_revision: Option<i64>,
        ) -> Result<i64> {
            if let Some(revision) = self.0.checkin_ops.lock().unwrap().get(operation_id) {
                return Ok(*revision);
            }
            let at = self.0.tick();
            let mut rows = self.0.checkins.lock().unwrap();
            let mut revisions = self.0.checkin_mode_revisions.lock().unwrap();
            let current = revisions.get(day).copied();
            if base_revision != current {
                return Err(CoreError::Rejected("sync_conflict".into()));
            }
            if mode.is_none() {
                if let Some(row) = rows.get_mut(day) {
                    let has_content = row.mood.is_some()
                        || row.energy.is_some()
                        || row.sensory_load.is_some()
                        || row.note.is_some();
                    if has_content {
                        row.day_mode = None;
                        row.updated_at = at;
                    } else {
                        rows.remove(day);
                    }
                }
            } else {
                let row = rows
                    .entry(day.into())
                    .or_insert(crate::checkin::ServerCheckin {
                        day: day.into(),
                        mood: None,
                        energy: None,
                        sensory_load: None,
                        mira_reads: None,
                        note: None,
                        day_mode: None,
                        updated_at: at.clone(),
                    });
                row.day_mode = mode.map(Into::into);
                row.updated_at = at;
            }
            let revision = current.unwrap_or(0) + 1;
            revisions.insert(day.into(), revision);
            self.0
                .checkin_ops
                .lock()
                .unwrap()
                .insert(operation_id.to_owned(), revision);
            Ok(revision)
        }

        #[cfg(all(feature = "journal", feature = "practice"))]
        /// The export's reads: `portal_checkins` holds [`Fake::export_rows`]
        /// rows, served at most 500 at a time as a server with a lower row cap
        /// does; every other table is empty.
        fn get_rows(&self, _: &str, path: &str) -> Result<serde_json::Value> {
            #[cfg(feature = "community")]
            if let Some(answer) = self.community_rows(path) {
                return answer;
            }
            #[cfg(feature = "community")]
            if path.starts_with("/rest/v1/community_note_") {
                self.0.note_reads.lock().unwrap().push(path.to_owned());
                if path.starts_with("/rest/v1/community_note_requests?") {
                    let cap = self
                        .0
                        .note_request_cap
                        .lock()
                        .unwrap()
                        .unwrap_or(usize::MAX);
                    let rows = self.0.note_request_rows.lock().unwrap().clone();
                    return Ok(fake_keyset_page(rows, path, cap));
                }
                if path.starts_with("/rest/v1/community_note_threads?") {
                    let cap = self.0.note_thread_cap.lock().unwrap().unwrap_or(usize::MAX);
                    let rows = self.0.note_thread_rows.lock().unwrap().clone();
                    return Ok(fake_keyset_page(rows, path, cap));
                }
                if path.starts_with("/rest/v1/community_note_blocks?") {
                    let cap = self.0.note_block_cap.lock().unwrap().unwrap_or(usize::MAX);
                    let rows = self.0.note_block_rows.lock().unwrap().clone();
                    return Ok(fake_single_key_page(rows, path, cap, "blocked_id"));
                }
                if path.starts_with("/rest/v1/community_note_messages?") {
                    let cap = self.0.note_page_cap.lock().unwrap().unwrap_or(usize::MAX);
                    let rows = self.0.note_message_rows.lock().unwrap().clone();
                    return Ok(fake_keyset_page(rows, path, cap));
                }
            }
            #[cfg(feature = "mira")]
            if path.starts_with("/rest/v1/portal_chat_") {
                if path.starts_with("/rest/v1/portal_chat_threads?") {
                    let cap = self.0.chat_thread_cap.lock().unwrap().unwrap_or(usize::MAX);
                    let rows = self.0.chat_thread_rows.lock().unwrap().clone();
                    return Ok(fake_keyset_page(rows, path, cap));
                }
                if path.starts_with("/rest/v1/portal_chat_messages?") {
                    let rows = self.0.chat_message_rows.lock().unwrap().clone();
                    return Ok(fake_keyset_page(rows, path, usize::MAX));
                }
            }
            // Only a test that set rows serves them; otherwise a read is
            // offline, as the trait's default (other tests rely on it).
            if *self.0.export_rows.lock().unwrap() == 0 {
                return Err(CoreError::Offline);
            }
            self.0.export_reads.lock().unwrap().push(path.to_owned());
            if !path.starts_with("/rest/v1/portal_checkins?") {
                return Ok(serde_json::json!([]));
            }
            let param = |k: &str| {
                path.split(['?', '&'])
                    .find_map(|p| p.strip_prefix(k))
                    .and_then(|v| v.parse::<usize>().ok())
            };
            let total = *self.0.export_rows.lock().unwrap();
            let after = param("id=gt.").map_or(0, |cursor| cursor + 1);
            let end = total.min(after + 500);
            let rows: Vec<_> = (after..end)
                .map(|i| serde_json::json!({ "id": i }))
                .collect();
            Ok(serde_json::json!(rows))
        }

        fn rpc(&self, _: &str, name: &str, args: &serde_json::Value) -> Result<serde_json::Value> {
            #[cfg(not(feature = "charter"))]
            let _ = &args;
            match name {
                "knowledge_index_pending" => Ok(self.knowledge_pending()),
                #[cfg(feature = "charter")]
                "invest_charter_draft_sync_write" => {
                    if *self.0.charter_writes_fail.lock().unwrap() {
                        return Err(CoreError::Offline);
                    }
                    let op = args["p_operation_id"]
                        .as_str()
                        .unwrap_or_default()
                        .to_owned();
                    let request = serde_json::json!({
                        "draft_id": args.get("p_draft_id").cloned().unwrap_or(serde_json::Value::Null),
                        "base_revision": args.get("p_base_revision").cloned().unwrap_or(serde_json::Value::Null),
                        "body": args.get("p_body").cloned().unwrap_or(serde_json::Value::Null),
                        "op": args.get("p_op").cloned().unwrap_or(serde_json::Value::Null),
                    });
                    if let Some((old_request, old_result)) =
                        self.0.charter_operations.lock().unwrap().get(&op)
                    {
                        if old_request != &request {
                            return Err(CoreError::Rejected("key_conflict".into()));
                        }
                        return Ok(old_result.clone());
                    }
                    let write_op = args["p_op"].as_str().unwrap_or_default();
                    let draft_id = args["p_draft_id"].as_str().map(str::to_owned);
                    let base = args["p_base_revision"].as_i64();
                    let mut revision_counter = self.0.charter_revision.lock().unwrap();
                    let mut charters = self.0.charters.lock().unwrap();
                    let result = if write_op == "upsert" && draft_id.is_none() {
                        if charters.charters.iter().any(|c| c.status == "draft") {
                            return Err(CoreError::Rejected("sync_conflict".into()));
                        }
                        *revision_counter += 1;
                        let revision = *revision_counter;
                        let id = format!("draft-{revision}");
                        let body = args["p_body"].clone();
                        charters.charters.push(crate::charter::ServerCharter {
                            id: id.clone(),
                            version: 0,
                            status: "draft".into(),
                            body,
                            change_reason: None,
                            signed_at: None,
                            signed_name: None,
                            stress_edit: false,
                            effective_at: None,
                            confirmed_at: None,
                            eval_state: None,
                            eval_detail: None,
                            last_evaluated_at: None,
                            sync_revision: Some(revision),
                        });
                        serde_json::json!({"result":"ok","id":id,"revision":revision,"deleted":false})
                    } else if let Some(id) = draft_id.clone() {
                        let Some(index) = charters
                            .charters
                            .iter()
                            .position(|c| c.id == id && c.status == "draft")
                        else {
                            return Err(CoreError::Rejected("sync_conflict".into()));
                        };
                        if charters.charters[index].sync_revision != base {
                            return Err(CoreError::Rejected("sync_conflict".into()));
                        }
                        *revision_counter += 1;
                        let revision = *revision_counter;
                        if write_op == "upsert" {
                            charters.charters[index].body = args["p_body"].clone();
                            charters.charters[index].sync_revision = Some(revision);
                            serde_json::json!({"result":"ok","id":id,"revision":revision,"deleted":false})
                        } else {
                            charters.charters.remove(index);
                            serde_json::json!({"result":"ok","id":id,"revision":revision,"deleted":true})
                        }
                    } else {
                        return Err(CoreError::Rejected("bad_sync_write".into()));
                    };
                    drop(charters);
                    drop(revision_counter);
                    self.0
                        .charter_operations
                        .lock()
                        .unwrap()
                        .insert(op, (request, result.clone()));
                    let mut lose = self.0.lose_next_charter_response.lock().unwrap();
                    if *lose {
                        *lose = false;
                        return Err(CoreError::Offline);
                    }
                    Ok(result)
                }
                #[cfg(feature = "community")]
                "community_profile_page" => Ok(fake_community_profile_page(args)),
                _ => Err(CoreError::Offline),
            }
        }

        #[cfg(feature = "journal")]
        fn call_function(
            &self,
            token: &str,
            name: &str,
            body: &serde_json::Value,
        ) -> Result<serde_json::Value> {
            self.0
                .functions
                .lock()
                .unwrap()
                .push((name.into(), body.clone()));
            match name {
                "mira-chat" if body["kind"].as_str() == Some("voice_permit") => {
                    Ok(serde_json::json!({
                        "permitId": "11111111-2222-4333-8444-555555555555",
                        "route": body["route"].as_str().unwrap_or_default(),
                        "voice": "june@1",
                        "lang": body["lang"].as_str().unwrap_or_default(),
                        "expiresInSeconds": 60,
                    }))
                }
                "portal-embed" => {
                    let mut left = self.0.knowledge_pending.lock().unwrap();
                    let done = (*self.0.embed_per_batch.lock().unwrap()).min(*left);
                    *left -= done;
                    Ok(serde_json::json!({ "embedded": done, "failed": 0 }))
                }
                "portal-account" if token.is_empty() => Err(CoreError::SignedOut),
                "portal-account" => Ok(serde_json::json!({ "deleted": true })),
                _ => Err(CoreError::Rejected("not_found".into())),
            }
        }

        #[cfg(feature = "voice")]
        fn voice_caps(&self, _: &str) -> Result<(bool, bool)> {
            Ok(*self.0.voice.lock().unwrap())
        }

        #[cfg(feature = "voice")]
        fn voice_status(&self, _: &str) -> Result<(bool, bool, String, String)> {
            let (stt, tts) = *self.0.voice.lock().unwrap();
            Ok((
                stt,
                tts,
                if tts { "june@1".into() } else { String::new() },
                if tts { "june@1".into() } else { String::new() },
            ))
        }

        #[cfg(feature = "voice")]
        fn transcribe(&self, _: &str, wav: &[u8], lang: &str) -> Result<String> {
            if !self.0.voice.lock().unwrap().0 {
                return Err(CoreError::Server("voice_not_configured".into()));
            }
            self.0
                .heard
                .lock()
                .unwrap()
                .push((wav.to_vec(), lang.into()));
            Ok("  I slept well  ".into())
        }

        #[cfg(feature = "voice")]
        fn synthesize(&self, _: &str, text: &str, _: &str) -> Result<Vec<u8>> {
            if !self.0.voice.lock().unwrap().1 {
                return Err(CoreError::Server("voice_not_configured".into()));
            }
            self.0.said.lock().unwrap().push(text.into());
            Ok(vec![1, 2, 3])
        }

        #[cfg(feature = "voice")]
        fn synthesize_with_permit(
            &self,
            _: &str,
            text: &str,
            _: &str,
            permit: &crate::voice::VoicePermit,
        ) -> Result<Vec<u8>> {
            if !self.0.voice.lock().unwrap().1 {
                return Err(CoreError::Server("voice_not_configured".into()));
            }
            if permit.permit_id != "11111111-2222-4333-8444-555555555555" {
                return Err(CoreError::Rejected("voice_permit_refused".into()));
            }
            self.0.said.lock().unwrap().push(text.into());
            Ok(if permit.route == "parts" {
                vec![4, 5, 6]
            } else {
                vec![1, 2, 3]
            })
        }

        #[cfg(feature = "voice")]
        fn synthesize_with_permit_stream(
            &self,
            access_token: &str,
            text: &str,
            lang: &str,
            permit: &crate::voice::VoicePermit,
            on_chunk: &mut dyn FnMut(&[u8]) -> bool,
        ) -> Result<bool> {
            let bytes = self.synthesize_with_permit(access_token, text, lang, permit)?;
            Ok(bytes.is_empty() || on_chunk(&bytes))
        }

        #[cfg(feature = "journal")]
        fn push_journal_entry(&self, _: &str, e: &crate::journal::JournalPush) -> Result<i64> {
            let mut rows = self.0.journal.lock().unwrap();
            let mut revisions = self.0.journal_revisions.lock().unwrap();
            let mut tombs = self.0.journal_tombs.lock().unwrap();
            let mut ops = self.0.journal_ops.lock().unwrap();
            let drop_response =
                std::mem::replace(&mut *self.0.journal_drop_response.lock().unwrap(), false);
            let applied =
                (|rows: &mut std::collections::BTreeMap<String, crate::journal::JournalPush>| {
                    if let Some(revision) = ops.get(&e.operation_id) {
                        return Ok(*revision);
                    }
                    let current = revisions.get(&e.id).copied();
                    if e.deleted {
                        if current.is_some() && e.base_revision != current {
                            return Err(CoreError::Rejected("sync_conflict".into()));
                        }
                        if current.is_none() && e.base_revision.is_some() && !tombs.contains(&e.id)
                        {
                            return Err(CoreError::Rejected("sync_conflict".into()));
                        }
                        self.0
                            .embeds
                            .lock()
                            .unwrap()
                            .push(("revoke".into(), e.id.clone()));
                        rows.remove(&e.id);
                        tombs.insert(e.id.clone());
                        let revision = current.unwrap_or(0) + 1;
                        revisions.insert(e.id.clone(), revision);
                        ops.insert(e.operation_id.clone(), revision);
                        return Ok(revision);
                    }
                    if tombs.contains(&e.id) {
                        return Err(CoreError::Rejected("journal_entry_deleted".into()));
                    }
                    if current.is_some() && e.base_revision != current {
                        return Err(CoreError::Rejected("sync_conflict".into()));
                    }
                    if current.is_none() && e.base_revision.is_some() {
                        return Err(CoreError::Rejected("sync_conflict".into()));
                    }
                    rows.insert(e.id.clone(), e.clone());
                    let revision = current.unwrap_or(0) + 1;
                    revisions.insert(e.id.clone(), revision);
                    ops.insert(e.operation_id.clone(), revision);
                    if e.embed {
                        let action = if e.mira_may_read { "index" } else { "revoke" };
                        self.0
                            .embeds
                            .lock()
                            .unwrap()
                            .push((action.into(), e.id.clone()));
                    }
                    Ok(revision)
                })(&mut rows);
            if applied.is_ok() && drop_response {
                return Err(CoreError::Offline);
            }
            applied
        }

        #[cfg(feature = "journal")]
        fn fetch_journal(&self, _: &str) -> Result<Vec<crate::journal::ServerJournalEntry>> {
            Ok(self
                .0
                .journal
                .lock()
                .unwrap()
                .values()
                .map(|e| crate::journal::ServerJournalEntry {
                    id: e.id.clone(),
                    body: e.body.clone(),
                    shared_with_mira_at: e.shared_at.clone(),
                    created_at: e.created_at.clone(),
                    local_day: e.local_day.clone(),
                    updated_at: e.updated_at.clone(),
                    sync_revision: self
                        .0
                        .journal_revisions
                        .lock()
                        .unwrap()
                        .get(&e.id)
                        .copied()
                        .unwrap_or(0),
                })
                .collect())
        }

        #[cfg(feature = "journal")]
        fn push_record_item(&self, _: &str, i: &crate::record::RecordPush) -> Result<i64> {
            let mut rows = self.0.record.lock().unwrap();
            let mut revisions = self.0.record_revisions.lock().unwrap();
            let mut tombs = self.0.record_tombs.lock().unwrap();
            let mut ops = self.0.record_ops.lock().unwrap();
            let drop_response =
                std::mem::replace(&mut *self.0.record_drop_response.lock().unwrap(), false);
            let applied =
                (|rows: &mut std::collections::BTreeMap<String, crate::record::RecordPush>| {
                    if let Some(revision) = ops.get(&i.operation_id) {
                        return Ok(*revision);
                    }
                    let current = revisions.get(&i.id).copied();
                    if i.deleted {
                        if current.is_some() && i.base_revision != current {
                            return Err(CoreError::Rejected("sync_conflict".into()));
                        }
                        if current.is_none() && i.base_revision.is_some() && !tombs.contains(&i.id)
                        {
                            return Err(CoreError::Rejected("sync_conflict".into()));
                        }
                        rows.remove(&i.id);
                        tombs.insert(i.id.clone());
                        let revision = current.unwrap_or(0) + 1;
                        revisions.insert(i.id.clone(), revision);
                        ops.insert(i.operation_id.clone(), revision);
                        return Ok(revision);
                    }
                    if tombs.contains(&i.id) {
                        return Err(CoreError::Rejected("member_row_deleted".into()));
                    }
                    if current.is_some() && i.base_revision != current {
                        return Err(CoreError::Rejected("sync_conflict".into()));
                    }
                    if current.is_none() && i.base_revision.is_some() {
                        return Err(CoreError::Rejected("sync_conflict".into()));
                    }
                    rows.insert(i.id.clone(), i.clone());
                    let revision = current.unwrap_or(0) + 1;
                    revisions.insert(i.id.clone(), revision);
                    ops.insert(i.operation_id.clone(), revision);
                    Ok(revision)
                })(&mut rows);
            if applied.is_ok() && drop_response {
                return Err(CoreError::Offline);
            }
            applied
        }

        #[cfg(feature = "journal")]
        fn fetch_record(&self, _: &str) -> Result<Vec<crate::record::ServerRecordItem>> {
            Ok(self
                .0
                .record
                .lock()
                .unwrap()
                .values()
                .map(|i| crate::record::ServerRecordItem {
                    id: i.id.clone(),
                    kind: i.kind.clone(),
                    title: i.title.clone(),
                    detail: i.note.as_ref().map(|n| serde_json::json!({ "note": n })),
                    occurred_on: i.occurred_on.clone(),
                    mira_shared: i.mira_shared,
                    created_at: i.created_at.clone(),
                    sync_revision: self
                        .0
                        .record_revisions
                        .lock()
                        .unwrap()
                        .get(&i.id)
                        .copied()
                        .unwrap_or(0),
                })
                .collect())
        }

        #[cfg(feature = "journal")]
        fn fetch_letter(&self, _: &str, key: &str) -> Result<Option<crate::journal::ServerLetter>> {
            Ok(self
                .0
                .letters
                .lock()
                .unwrap()
                .iter()
                .find(|l| l.week_key == key)
                .cloned())
        }

        #[cfg(feature = "journal")]
        fn write_letter(&self, _: &str, _: &str) -> Result<String> {
            Ok(self.0.letter_text.lock().unwrap().clone())
        }

        #[cfg(feature = "journal")]
        fn save_letter(&self, _: &str, l: &crate::journal::ServerLetter) -> Result<()> {
            self.0.letters.lock().unwrap().push(l.clone());
            Ok(())
        }

        #[cfg(feature = "habits")]
        fn push_habit(&self, _: &str, h: &crate::habits::HabitPush) -> Result<i64> {
            let drop_response =
                std::mem::replace(&mut *self.0.habit_drop_response.lock().unwrap(), false);
            let mut rows = self.0.habits.lock().unwrap();
            let mut revisions = self.0.habit_revisions.lock().unwrap();
            let mut ops = self.0.habit_ops.lock().unwrap();
            let applied = (|| {
                if let Some(revision) = ops.get(&h.operation_id) {
                    return Ok(*revision);
                }
                let current = revisions.get(&h.id).copied();
                if current.is_some() && h.base_revision != current {
                    return Err(CoreError::Rejected("sync_conflict".into()));
                }
                if current.is_none() && h.base_revision.is_some() {
                    return Err(CoreError::Rejected("sync_conflict".into()));
                }
                if rows
                    .get(&h.id)
                    .and_then(|old| old.archived_at.as_ref())
                    .is_some()
                    && h.archived_at.is_none()
                {
                    return Err(CoreError::Rejected("habit_archived".into()));
                }
                rows.insert(h.id.clone(), h.clone());
                let revision = current.unwrap_or(0) + 1;
                revisions.insert(h.id.clone(), revision);
                ops.insert(h.operation_id.clone(), revision);
                Ok(revision)
            })();
            if applied.is_ok() && drop_response {
                return Err(CoreError::Offline);
            }
            applied
        }

        #[cfg(feature = "habits")]
        fn push_habit_tick(&self, _: &str, tick: &crate::habits::HabitTickPush) -> Result<i64> {
            let drop_response =
                std::mem::replace(&mut *self.0.habit_drop_response.lock().unwrap(), false);
            let mut ticks = self.0.habit_ticks.lock().unwrap();
            let mut revisions = self.0.habit_tick_revisions.lock().unwrap();
            let mut ops = self.0.habit_ops.lock().unwrap();
            let applied = (|| {
                if let Some(revision) = ops.get(&tick.operation_id) {
                    return Ok(*revision);
                }
                if !self.0.habits.lock().unwrap().contains_key(&tick.habit_id) {
                    return Err(CoreError::Rejected("habit_not_found".into()));
                }
                let key = (tick.habit_id.clone(), tick.day.clone());
                let current = revisions.get(&key).copied();
                if current.is_some() && tick.base_revision != current {
                    return Err(CoreError::Rejected("sync_conflict".into()));
                }
                if current.is_none() && tick.base_revision.is_some() {
                    return Err(CoreError::Rejected("sync_conflict".into()));
                }
                let present = ticks.get(&key).copied().unwrap_or(false);
                let revision = if current.is_none() || present != tick.done {
                    current.unwrap_or(0) + 1
                } else {
                    current.unwrap_or(0)
                };
                ticks.insert(key.clone(), tick.done);
                revisions.insert(key, revision);
                ops.insert(tick.operation_id.clone(), revision);
                Ok(revision)
            })();
            if applied.is_ok() && drop_response {
                return Err(CoreError::Offline);
            }
            applied
        }

        #[cfg(feature = "habits")]
        fn fetch_habits(
            &self,
            _: &str,
            since: &str,
            conflicted_habits: &[String],
            conflicted_ticks: &[(String, String)],
        ) -> Result<(
            Vec<crate::habits::ServerHabit>,
            Vec<crate::habits::ServerHabitLog>,
        )> {
            let mut habits: Vec<_> = self
                .0
                .habits
                .lock()
                .unwrap()
                .values()
                .map(|h| crate::habits::ServerHabit {
                    id: h.id.clone(),
                    name: h.name.clone(),
                    small_version: h.small_version.clone(),
                    sort_order: h.sort_order,
                    created_at: h.created_at.clone(),
                    archived_at: h.archived_at.clone(),
                    sync_revision: self
                        .0
                        .habit_revisions
                        .lock()
                        .unwrap()
                        .get(&h.id)
                        .copied()
                        .unwrap_or(0),
                })
                .collect();
            if let Some(cap) = *self.0.habit_fetch_cap.lock().unwrap() {
                habits.truncate(cap);
            }
            for id in conflicted_habits {
                if habits.iter().any(|row| row.id == *id) {
                    continue;
                }
                self.0.targeted_habit_reads.lock().unwrap().push(id.clone());
                if let Some(h) = self.0.habits.lock().unwrap().get(id) {
                    habits.push(crate::habits::ServerHabit {
                        id: h.id.clone(),
                        name: h.name.clone(),
                        small_version: h.small_version.clone(),
                        sort_order: h.sort_order,
                        created_at: h.created_at.clone(),
                        archived_at: h.archived_at.clone(),
                        sync_revision: self
                            .0
                            .habit_revisions
                            .lock()
                            .unwrap()
                            .get(&h.id)
                            .copied()
                            .unwrap_or(0),
                    });
                }
            }
            let ticks = self
                .0
                .habit_ticks
                .lock()
                .unwrap()
                .iter()
                .filter(|((h, d), _)| {
                    d.as_str() >= since
                        || conflicted_ticks
                            .iter()
                            .any(|(habit, day)| habit == h && day == d)
                })
                .map(|((h, d), present)| crate::habits::ServerHabitLog {
                    habit_id: h.clone(),
                    day: d.clone(),
                    present: *present,
                    sync_revision: self
                        .0
                        .habit_tick_revisions
                        .lock()
                        .unwrap()
                        .get(&(h.clone(), d.clone()))
                        .copied()
                        .unwrap_or(0),
                })
                .collect();
            Ok((habits, ticks))
        }

        fn push_guide_line(&self, _: &str, line: &crate::guide::GuideLinePush) -> Result<i64> {
            // The table's checks.
            if line.section == "s6" && line.source == "mira_proposed" {
                return Err(CoreError::Rejected("check_violation".into()));
            }
            let mut rows = self.0.guide_lines.lock().unwrap();
            let mut revisions = self.0.guide_line_revisions.lock().unwrap();
            let mut ops = self.0.guide_line_ops.lock().unwrap();
            let drop_response =
                std::mem::replace(&mut *self.0.guide_drop_response.lock().unwrap(), false);
            if let Some(revision) = ops.get(&line.operation_id) {
                return Ok(*revision);
            }
            let current = revisions.get(&line.id).copied();
            if current.is_some() && line.base_revision != current {
                return Err(CoreError::Rejected("sync_conflict".into()));
            }
            if current.is_none() && line.base_revision.is_some() {
                return Err(CoreError::Rejected("sync_conflict".into()));
            }
            rows.insert(line.id.clone(), line.clone());
            let revision = current.unwrap_or(0) + 1;
            revisions.insert(line.id.clone(), revision);
            ops.insert(line.operation_id.clone(), revision);
            if drop_response {
                return Err(CoreError::Offline);
            }
            Ok(revision)
        }

        #[cfg(feature = "guide")]
        fn push_guide_section(
            &self,
            _: &str,
            section: &crate::guide::GuideSectionPush,
        ) -> Result<i64> {
            if section.section == "s6" && section.mira_shared_at.is_some() {
                return Err(CoreError::Rejected("check_violation".into()));
            }
            let mut rows = self.0.guide_shared.lock().unwrap();
            let mut revisions = self.0.guide_section_revisions.lock().unwrap();
            let mut ops = self.0.guide_section_ops.lock().unwrap();
            let drop_response =
                std::mem::replace(&mut *self.0.guide_drop_response.lock().unwrap(), false);
            if let Some(revision) = ops.get(&section.operation_id) {
                return Ok(*revision);
            }
            let current = revisions.get(&section.section).copied();
            if current.is_some() && section.base_revision != current {
                return Err(CoreError::Rejected("sync_conflict".into()));
            }
            if current.is_none() && section.base_revision.is_some() {
                return Err(CoreError::Rejected("sync_conflict".into()));
            }
            rows.insert(section.section.clone(), section.mira_shared_at.clone());
            let revision = current.unwrap_or(0) + 1;
            revisions.insert(section.section.clone(), revision);
            ops.insert(section.operation_id.clone(), revision);
            if drop_response {
                return Err(CoreError::Offline);
            }
            Ok(revision)
        }

        #[cfg(feature = "guide")]
        fn fetch_guide(
            &self,
            _: &str,
            archived_ids: &[String],
        ) -> Result<(
            Vec<crate::guide::ServerGuideLine>,
            Vec<crate::guide::ServerGuideSection>,
        )> {
            let lines = self
                .0
                .guide_lines
                .lock()
                .unwrap()
                .values()
                .filter(|l| l.archived_at.is_none() || archived_ids.contains(&l.id))
                .map(|l| crate::guide::ServerGuideLine {
                    id: l.id.clone(),
                    section: l.section.clone(),
                    kind: l.kind.clone(),
                    body: l.body.clone(),
                    mode: l.mode.clone(),
                    sort_order: l.sort_order,
                    source: l.source.clone(),
                    affirmed_at: l.affirmed_at.clone(),
                    created_at: l.created_at.clone(),
                    updated_at: l.updated_at.clone(),
                    archived_at: l.archived_at.clone(),
                    link_type: l.link_type.clone(),
                    link_ref: l.link_ref.clone(),
                    pair_id: l.pair_id.clone(),
                    provider_include: l.provider_include,
                    sync_revision: self
                        .0
                        .guide_line_revisions
                        .lock()
                        .unwrap()
                        .get(&l.id)
                        .copied()
                        .unwrap_or(0),
                })
                .collect();
            let sections = self
                .0
                .guide_shared
                .lock()
                .unwrap()
                .iter()
                .map(|(s, at)| crate::guide::ServerGuideSection {
                    section: s.clone(),
                    mira_shared_at: at.clone(),
                    sync_revision: self
                        .0
                        .guide_section_revisions
                        .lock()
                        .unwrap()
                        .get(s)
                        .copied()
                        .unwrap_or(0),
                })
                .collect();
            Ok((lines, sections))
        }

        #[cfg(feature = "practice")]
        fn fetch_exercises(&self, _: &str) -> Result<Vec<crate::practice::Exercise>> {
            Ok(vec![
                serde_json::from_value(serde_json::json!({
                    "id": "ex1", "slug": "wind-down", "category": "sleep",
                    "title": { "en": "Wind-down", "fr": "Descente" },
                    "summary": { "en": "Slow.", "fr": "Lent." },
                    "steps": { "en": ["Lights low."], "fr": ["Lumières basses."] },
                }))
                .unwrap(),
            ])
        }

        #[cfg(feature = "practice")]
        fn fetch_paths(
            &self,
            _: &str,
        ) -> Result<(
            Vec<crate::practice::GrowthPath>,
            Vec<crate::practice::PathEnrollment>,
        )> {
            let step = |n: u32| {
                serde_json::json!({
                    "position": n, "title": { "en": "Step", "fr": "Pas" },
                    "body": { "en": "Do it.", "fr": "Faites-le." }, "exercise_slug": null,
                })
            };
            let paths = vec![
                serde_json::from_value(serde_json::json!({
                    "id": "p1", "slug": "gentle-evenings", "theme": "sleep",
                    "title": { "en": "Gentle evenings", "fr": "Des soirées douces" },
                    "summary": { "en": "Four steps.", "fr": "Quatre pas." },
                    "steps": [step(2), step(1)],
                }))
                .unwrap(),
            ];
            let enrollments = self
                .0
                .rows
                .lock()
                .unwrap()
                .iter()
                .filter(|r| r.1 == "portal_path_enrollments")
                .map(|r| {
                    let mut v = r.2.clone();
                    v["id"] = serde_json::json!(r.0);
                    v["started_at"] = serde_json::json!("2026-11-11T09:00:00Z");
                    if v.get("status").is_none() {
                        v["status"] = serde_json::json!("active");
                    }
                    serde_json::from_value(v).unwrap()
                })
                .collect();
            Ok((paths, enrollments))
        }

        #[cfg(feature = "practice")]
        fn insert_row(&self, _: &str, table: &str, row: &serde_json::Value) -> Result<String> {
            let mut rows = self.0.rows.lock().unwrap();
            let id = format!("row{}", rows.len());
            rows.push((id.clone(), table.into(), row.clone()));
            Ok(id)
        }

        #[cfg(feature = "practice")]
        fn write_path_step(
            &self,
            _: &str,
            enrollment_id: &str,
            position: u32,
            done: bool,
        ) -> Result<()> {
            let mut rows = self.0.rows.lock().unwrap();
            let row = rows
                .iter_mut()
                .find(|r| r.0 == enrollment_id && r.1 == "portal_path_enrollments")
                .ok_or(CoreError::InvalidPractice)?;
            if row
                .2
                .get("status")
                .and_then(serde_json::Value::as_str)
                .unwrap_or("active")
                != "active"
                || !(1..=2).contains(&position)
            {
                return Err(CoreError::InvalidPractice);
            }
            let current: Vec<u32> = row
                .2
                .get("done_positions")
                .and_then(serde_json::Value::as_array)
                .map_or_default(|positions| {
                    positions
                        .iter()
                        .filter_map(serde_json::Value::as_u64)
                        .filter_map(|position| u32::try_from(position).ok())
                        .collect()
                });
            let (next, finished) = crate::practice::step_change(&current, position, done, 2);
            row.2["done_positions"] = serde_json::json!(next);
            row.2["status"] = serde_json::json!(if finished { "finished" } else { "active" });
            row.2["finished_at"] = if finished {
                serde_json::json!("2026-11-11T10:00:00Z")
            } else {
                serde_json::Value::Null
            };
            Ok(())
        }

        #[cfg(feature = "practice")]
        fn update_row(
            &self,
            _: &str,
            table: &str,
            id: &str,
            fields: &serde_json::Value,
        ) -> Result<()> {
            let mut rows = self.0.rows.lock().unwrap();
            let r = rows
                .iter_mut()
                .find(|r| r.0 == id && r.1 == table)
                .ok_or_else(|| CoreError::Server("http_404".into()))?;
            for (k, v) in fields.as_object().unwrap() {
                r.2[k] = v.clone();
            }
            Ok(())
        }

        #[cfg(feature = "community")]
        fn fetch_spaces(&self, _: &str) -> Result<Vec<crate::community::Space>> {
            Ok(Vec::new())
        }

        #[cfg(feature = "community")]
        fn fetch_posts(
            &self,
            _: &str,
            space_id: &str,
            parent: Option<&str>,
            before: Option<&str>,
            limit: u32,
        ) -> Result<Vec<crate::community::Post>> {
            let mut rows: Vec<serde_json::Value> = self
                .0
                .community_post_rows
                .lock()
                .unwrap()
                .iter()
                .filter(|row| {
                    row["space_id"].as_str() == Some(space_id)
                        && match parent {
                            Some(parent_id) => row["parent_id"].as_str() == Some(parent_id),
                            None => row["parent_id"].is_null(),
                        }
                })
                .cloned()
                .collect();
            rows.sort_by(|a, b| {
                let key = |row: &serde_json::Value| {
                    (
                        row["pinned"].as_bool().unwrap_or(false),
                        row["published_at"].as_str().unwrap_or_default().to_owned(),
                        row["id"].as_str().unwrap_or_default().to_owned(),
                    )
                };
                key(b).cmp(&key(a))
            });
            if let Some(before) = before {
                match crate::supabase::parse_room_before(before) {
                    Ok(crate::supabase::RoomBefore::Timestamp(timestamp)) => {
                        rows.retain(|row| {
                            row["pinned"].as_bool() == Some(false)
                                && row["published_at"].as_str().is_some_and(|published| {
                                    !published.is_empty() && published < timestamp
                                })
                        });
                    }
                    Ok(crate::supabase::RoomBefore::Key {
                        published_at,
                        id,
                        pinned,
                    }) => {
                        rows.retain(|row| {
                            let row_pinned = row["pinned"].as_bool().unwrap_or(false);
                            if row_pinned != pinned {
                                return pinned && !row_pinned;
                            }
                            let published = row["published_at"].as_str().unwrap_or_default();
                            let row_id = row["id"].as_str().unwrap_or_default();
                            if let Some(boundary) = published_at {
                                published.is_empty()
                                    || (!published.is_empty()
                                        && (published, row_id) < (boundary, id))
                            } else {
                                published.is_empty() && row_id < id
                            }
                        });
                    }
                    Err(()) => return Err(CoreError::InvalidPost),
                }
            }
            rows.truncate(limit as usize);
            rows.into_iter()
                .map(serde_json::from_value)
                .collect::<std::result::Result<Vec<_>, _>>()
                .map_err(|_| CoreError::Server("bad_response".into()))
        }

        #[cfg(feature = "community")]
        fn fetch_following_pool(
            &self,
            _: &str,
            before: Option<&str>,
            limit: u32,
        ) -> Result<Vec<crate::community::Post>> {
            let mut rows: Vec<serde_json::Value> = self
                .0
                .community_post_rows
                .lock()
                .unwrap()
                .iter()
                .filter(|row| row["parent_id"].is_null())
                .cloned()
                .collect();
            rows.sort_by(|a, b| {
                let key = |row: &serde_json::Value| {
                    (
                        row["published_at"].as_str().unwrap_or_default().to_owned(),
                        row["id"].as_str().unwrap_or_default().to_owned(),
                    )
                };
                key(b).cmp(&key(a))
            });
            if let Some(before) = before {
                match crate::supabase::parse_backward_before(before) {
                    Ok(crate::supabase::BackwardBefore::Timestamp(timestamp)) => {
                        rows.retain(|row| {
                            row["published_at"].as_str().is_some_and(|published| {
                                !published.is_empty() && published < timestamp
                            })
                        });
                    }
                    Ok(crate::supabase::BackwardBefore::Key { created_at, id }) => {
                        rows.retain(|row| {
                            let published = row["published_at"].as_str().unwrap_or_default();
                            let row_id = row["id"].as_str().unwrap_or_default();
                            !published.is_empty() && (published, row_id) < (created_at, id)
                        });
                    }
                    Err(()) => return Err(CoreError::InvalidPost),
                }
            }
            rows.truncate(limit as usize);
            rows.into_iter()
                .map(serde_json::from_value)
                .collect::<std::result::Result<Vec<_>, _>>()
                .map_err(|_| CoreError::Server("bad_response".into()))
        }

        #[cfg(feature = "community")]
        fn fetch_post(&self, _: &str, post_id: &str) -> Result<Option<crate::community::Post>> {
            let rows = self.0.community_post_rows.lock().unwrap();
            rows.iter()
                .find(|row| row["id"].as_str() == Some(post_id))
                .cloned()
                .map(serde_json::from_value)
                .transpose()
                .map_err(|_| CoreError::Server("bad_response".into()))
        }

        #[cfg(feature = "community")]
        fn community_submit(&self, _: &str, body: &serde_json::Value) -> Result<serde_json::Value> {
            self.0.submitted.lock().unwrap().push(body.clone());
            self.0
                .submit_answer
                .lock()
                .unwrap()
                .take()
                .unwrap_or_else(|| Ok(serde_json::json!({ "status": "published", "postId": "c1" })))
        }

        #[cfg(feature = "mira")]
        fn mira_greeting(&self, _: &str, lang: &str) -> Result<String> {
            Ok(if lang == "fr" { "  Bonjour.  " } else { "" }.into())
        }

        #[cfg(feature = "mira")]
        fn mira_checkin_reflection(
            &self,
            _: &str,
            mood: Option<u8>,
            energy: Option<u8>,
            sensory_load: Option<u8>,
            note: &str,
            lang: &str,
        ) -> Result<String> {
            self.0.reflection_calls.lock().unwrap().push((
                mood,
                energy,
                sensory_load,
                note.to_owned(),
                lang.to_owned(),
            ));
            Ok(if lang == "fr" {
                "  Une journée stable, remarquée.  ".into()
            } else {
                "  A steady day, noticed.  ".into()
            })
        }

        #[cfg(feature = "mira")]
        fn mira_thread(&self, _: &str) -> Result<String> {
            Ok("t1".into())
        }

        #[cfg(feature = "mira")]
        fn mira_messages(
            &self,
            _: &str,
            _: &str,
            limit: u32,
            before: Option<&str>,
        ) -> Result<Vec<crate::mira::ServerMiraMessage>> {
            let rows = self.0.mira_rows.lock().unwrap();
            Ok(rows
                .iter()
                .enumerate()
                .rev()
                .map(
                    |(i, (id, role, content, meta))| crate::mira::ServerMiraMessage {
                        id: id.clone(),
                        role: role.clone(),
                        content: Some(content.clone()),
                        meta: meta.clone(),
                        created_at: format!("2026-11-11T10:{i:02}:00Z"),
                    },
                )
                .filter(|m| {
                    before.is_none_or(|b| {
                        if let Some((created, id)) = b.split_once('|') {
                            (m.created_at.as_str(), m.id.as_str()) < (created, id)
                        } else {
                            m.created_at.as_str() < b
                        }
                    })
                })
                .take(limit as usize)
                .collect())
        }

        #[cfg(feature = "mira")]
        #[allow(clippy::too_many_arguments)] // the turn's parts, sent as one request
        fn mira_send(
            &self,
            _: &str,
            _: &str,
            message: &str,
            images: &[String],
            _: &str,
            report: &mut crate::mira::SendReport,
            on_event: &mut dyn FnMut(crate::mira::MiraEvent) -> bool,
        ) -> Result<crate::mira::SendEnd> {
            self.0
                .mira_images
                .lock()
                .unwrap()
                .clone_from(&images.to_vec());
            if let Some(e) = self.0.mira_fail_before_stream.lock().unwrap().take() {
                return Err(e);
            }
            let member = format!("m{}", self.0.mira_rows.lock().unwrap().len());
            self.0.mira_rows.lock().unwrap().push((
                member.clone(),
                "member".into(),
                message.into(),
                serde_json::json!({}),
            ));
            report.member_id = Some(member.clone());
            let reply = self.0.mira_reply.lock().unwrap().clone();
            let stream =
                format!("data: {{\"type\":\"member\",\"messageId\":\"{member}\"}}\n\n{reply}");
            let end = crate::mira::run_stream(&mut stream.as_bytes(), report, on_event);
            if matches!(end, Ok(crate::mira::SendEnd::Done)) {
                let meta = serde_json::json!({ "proposals": [
                    { "kind": "memory", "content": "Walks help in the morning", "status": "pending" }
                ]});
                self.0.mira_rows.lock().unwrap().push((
                    "r1".into(),
                    "mira".into(),
                    "Noted.".into(),
                    meta,
                ));
            }
            end
        }

        #[cfg(feature = "mira")]
        fn mira_delete_message(&self, _: &str, id: &str) -> Result<()> {
            self.0.mira_rows.lock().unwrap().retain(|r| r.0 != id);
            Ok(())
        }

        #[cfg(feature = "mira")]
        fn mira_message_meta(&self, _: &str, id: &str) -> Result<serde_json::Value> {
            self.0
                .mira_rows
                .lock()
                .unwrap()
                .iter()
                .find(|r| r.0 == id)
                .map(|r| r.3.clone())
                .ok_or(CoreError::InvalidMessage)
        }

        #[cfg(feature = "mira")]
        fn mira_set_meta(&self, _: &str, id: &str, meta: &serde_json::Value) -> Result<()> {
            if let Some(r) = self
                .0
                .mira_rows
                .lock()
                .unwrap()
                .iter_mut()
                .find(|r| r.0 == id)
            {
                r.3 = meta.clone();
            }
            Ok(())
        }

        #[cfg(feature = "journal")]
        fn fetch_journey_privacy(
            &self,
            token: &str,
        ) -> Result<Option<crate::account::ServerJourneyPrivacy>> {
            if token != *self.0.token.lock().unwrap() {
                return Err(CoreError::SignedOut);
            }
            let privacy = self
                .0
                .journey_privacy
                .lock()
                .unwrap()
                .clone()
                .unwrap_or_else(crate::account::JourneyPrivacy::all_allowed);
            let held = self.0.journey_revisions.lock().unwrap();
            let revisions = crate::account::JourneyPrivacyRevisions {
                mood_chart: held.get("mood_chart").copied(),
                milestones: held.get("milestones").copied(),
                journal: held.get("journal").copied(),
                patterns: held.get("patterns").copied(),
            };
            Ok(Some(crate::account::ServerJourneyPrivacy {
                privacy,
                revisions,
            }))
        }

        #[cfg(feature = "journal")]
        fn push_journey_privacy(
            &self,
            token: &str,
            part: &str,
            allowed: bool,
            operation_id: &str,
            base_revision: Option<i64>,
        ) -> Result<i64> {
            if token != *self.0.token.lock().unwrap() {
                return Err(CoreError::SignedOut);
            }
            if !matches!(part, "mood_chart" | "milestones" | "journal" | "patterns") {
                return Err(CoreError::InvalidCheckin);
            }
            if let Some((receipt_part, receipt_allowed, receipt_base, revision)) = self
                .0
                .journey_ops
                .lock()
                .unwrap()
                .get(operation_id)
                .cloned()
            {
                if receipt_part == part
                    && receipt_allowed == allowed
                    && receipt_base == base_revision
                {
                    return Ok(revision);
                }
                return Err(CoreError::Rejected("key_conflict".into()));
            }

            let current = self.0.journey_revisions.lock().unwrap().get(part).copied();
            if current != base_revision {
                return Err(CoreError::Rejected("sync_conflict".into()));
            }
            let revision = current.unwrap_or(0) + 1;

            let mut privacy = self.0.journey_privacy.lock().unwrap();
            let mut state = privacy
                .clone()
                .unwrap_or_else(crate::account::JourneyPrivacy::all_allowed);
            match part {
                "mood_chart" => state.mood_chart = allowed,
                "milestones" => state.milestones = allowed,
                "journal" => state.journal = allowed,
                "patterns" => state.patterns = allowed,
                _ => return Err(CoreError::InvalidCheckin),
            }
            *privacy = Some(state);
            self.0
                .journey_revisions
                .lock()
                .unwrap()
                .insert(part.to_owned(), revision);
            self.0.journey_ops.lock().unwrap().insert(
                operation_id.to_owned(),
                (part.to_owned(), allowed, base_revision, revision),
            );
            if std::mem::replace(&mut *self.0.journey_drop_response.lock().unwrap(), false) {
                return Err(CoreError::Offline);
            }
            Ok(revision)
        }

        #[cfg(feature = "checkin")]
        fn push_checkin(&self, token: &str, c: &crate::checkin::CheckinPush) -> Result<i64> {
            if token != *self.0.token.lock().unwrap() {
                return Err(CoreError::SignedOut);
            }
            if let Some(Some(e)) = self.0.checkin_script.lock().unwrap().pop_front() {
                return Err(e);
            }
            let drop_response =
                std::mem::replace(&mut *self.0.checkin_drop_response.lock().unwrap(), false);
            let at = self.0.tick();
            let mut rows = self.0.checkins.lock().unwrap();
            let applied =
                (|rows: &mut std::collections::BTreeMap<String, crate::checkin::ServerCheckin>| {
                    if let Some(revision) = self.0.checkin_ops.lock().unwrap().get(&c.operation_id)
                    {
                        return Ok(*revision);
                    }
                    let current = self
                        .0
                        .checkin_content_revisions
                        .lock()
                        .unwrap()
                        .get(&c.day)
                        .copied();
                    if c.base_revision != current {
                        return Err(CoreError::Rejected("sync_conflict".into()));
                    }
                    let mode = rows.get(&c.day).and_then(|r| r.day_mode.clone());
                    // The table's check: something must be logged.
                    if c.mood.is_none()
                        && c.energy.is_none()
                        && c.sensory_load.is_none()
                        && c.note.is_none()
                        && mode.is_none()
                    {
                        return Err(CoreError::Rejected("check_violation".into()));
                    }
                    rows.insert(
                        c.day.clone(),
                        crate::checkin::ServerCheckin {
                            day: c.day.clone(),
                            mood: c.mood,
                            energy: c.energy,
                            sensory_load: c.sensory_load,
                            mira_reads: Some(c.mira_reads),
                            note: c.note.clone(),
                            day_mode: mode,
                            updated_at: at,
                        },
                    );
                    let revision = current.unwrap_or(0) + 1;
                    self.0
                        .checkin_content_revisions
                        .lock()
                        .unwrap()
                        .insert(c.day.clone(), revision);
                    self.0
                        .checkin_ops
                        .lock()
                        .unwrap()
                        .insert(c.operation_id.clone(), revision);
                    Ok(revision)
                })(&mut rows);
            if applied.is_ok() {
                // As the real push: the row keeps the member's choice, and
                // portal-embed is asked what Mira may read now (the day
                // stands in for the server's row id).
                #[cfg(feature = "journal")]
                self.0.embeds.lock().unwrap().push((
                    if c.mira_may_read {
                        "index".into()
                    } else {
                        "revoke".into()
                    },
                    c.day.clone(),
                ));
                if drop_response {
                    return Err(CoreError::Offline);
                }
            }
            applied
        }

        #[cfg(feature = "checkin")]
        fn fetch_checkins(
            &self,
            token: &str,
            limit: u32,
            conflicted_days: &[String],
        ) -> Result<(
            Vec<crate::checkin::ServerCheckin>,
            Vec<crate::checkin::ServerCheckinState>,
        )> {
            if token != *self.0.token.lock().unwrap() {
                return Err(CoreError::SignedOut);
            }
            let checkins = self.0.checkins.lock().unwrap();
            let mut rows: Vec<_> = checkins
                .values()
                .rev()
                .take(limit as usize)
                .cloned()
                .collect();
            for day in conflicted_days {
                if rows.iter().any(|row| &row.day == day) {
                    continue;
                }
                if let Some(row) = checkins.get(day) {
                    rows.push(row.clone());
                }
            }
            drop(checkins);
            let mut days: std::collections::BTreeSet<String> = self
                .0
                .checkin_content_revisions
                .lock()
                .unwrap()
                .keys()
                .cloned()
                .collect();
            days.extend(
                self.0
                    .checkin_mode_revisions
                    .lock()
                    .unwrap()
                    .keys()
                    .cloned(),
            );
            let mut state_days: Vec<_> = days.into_iter().rev().take(limit as usize).collect();
            for day in conflicted_days {
                if state_days.iter().any(|state_day| state_day == day) {
                    continue;
                }
                if self
                    .0
                    .checkin_content_revisions
                    .lock()
                    .unwrap()
                    .contains_key(day)
                    || self
                        .0
                        .checkin_mode_revisions
                        .lock()
                        .unwrap()
                        .contains_key(day)
                {
                    state_days.push(day.clone());
                }
            }
            let states = state_days
                .into_iter()
                .map(|day| crate::checkin::ServerCheckinState {
                    content_revision: self
                        .0
                        .checkin_content_revisions
                        .lock()
                        .unwrap()
                        .get(&day)
                        .copied(),
                    mode_revision: self
                        .0
                        .checkin_mode_revisions
                        .lock()
                        .unwrap()
                        .get(&day)
                        .copied(),
                    day,
                })
                .collect();
            Ok((rows, states))
        }

        #[cfg(feature = "memory")]
        #[allow(clippy::too_many_lines)] // the fake server mirrors each wire operation explicitly
        fn push_memory(
            &self,
            token: &str,
            op: &crate::memory::MemoryOp,
        ) -> Result<Option<crate::memory::MemoryReceipt>> {
            use crate::memory::{MemoryOp, ServerMemory};
            if token != *self.0.token.lock().unwrap() {
                return Err(CoreError::SignedOut);
            }
            if *self.0.vault_absent.lock().unwrap() {
                return Err(CoreError::Server(crate::remote::VAULT_ABSENT.into()));
            }

            // A patch remains a direct row update in the v2 contract: it is
            // field-for-field idempotent but carries no authorization.
            if let MemoryOp::Patch { id, fields, .. } = op {
                let at = self.0.tick();
                let mut rows = self.0.memories.lock().unwrap();
                let Some(i) = rows.iter().position(|m| m.id == *id) else {
                    return Err(CoreError::Rejected("memory_not_found".into()));
                };
                if rows[i].deleted_at.is_some() {
                    return Err(CoreError::Rejected("memory_deleted".into()));
                }
                let m = &mut rows[i];
                for (k, v) in fields.as_object().unwrap() {
                    let v = v.as_str().map(str::to_owned);
                    match k.as_str() {
                        "text" => m.text = v,
                        "kind" => m.kind = v,
                        "review_at" => m.review_at = v,
                        "expires_at" => m.expires_at = v,
                        _ => {}
                    }
                }
                m.updated_at = at;
                m.change_seq = i64::from(*self.0.clock.lock().unwrap());
                drop(rows);
                if self.0.lose_response() {
                    return Err(CoreError::Offline);
                }
                return Ok(None);
            }

            let fingerprint = format!("{op:?}");
            let operation_id = op.operation_id().to_owned();
            let prior = self
                .0
                .memory_operations
                .lock()
                .unwrap()
                .get(&operation_id)
                .cloned();
            let mut rows = self.0.memories.lock().unwrap();
            let result = if let Some((request, result)) = prior {
                if request == fingerprint {
                    result
                } else {
                    "key_conflict".into()
                }
            } else {
                let result = match op {
                    MemoryOp::Create {
                        id,
                        fields,
                        expected_epoch,
                        allow,
                        ..
                    } => {
                        if *expected_epoch != *self.0.memory_epoch.lock().unwrap() {
                            "stale"
                        } else if rows.iter().any(|m| m.id == *id)
                            || (*allow && fields["source"].as_str() == Some("imported"))
                        {
                            "denied"
                        } else {
                            let (at, seq) = self.0.next_memory_seq();
                            let s =
                                |v: &serde_json::Value, k: &str| v[k].as_str().map(str::to_owned);
                            rows.push(ServerMemory {
                                id: id.clone(),
                                kind: s(fields, "kind"),
                                subject_kind: s(fields, "subject_kind"),
                                subject_ref: s(fields, "subject_ref"),
                                text: s(fields, "text"),
                                source: s(fields, "source").unwrap(),
                                provenance: fields
                                    .get("provenance")
                                    .cloned()
                                    .unwrap_or_else(|| serde_json::json!([])),
                                assistant_consent_at: allow.then(|| at.clone()),
                                confirmed_at: Some(at.clone()),
                                review_at: s(fields, "review_at"),
                                expires_at: s(fields, "expires_at"),
                                created_at: at.clone(),
                                updated_at: at,
                                deleted_at: None,
                                consent_revision: 0,
                                change_seq: seq,
                            });
                            "ok"
                        }
                    }
                    MemoryOp::RevokeAll { .. } => {
                        *self.0.memory_epoch.lock().unwrap() += 1;
                        for row in rows.iter_mut().filter(|r| r.deleted_at.is_none()) {
                            let (at, seq) = self.0.next_memory_seq();
                            row.assistant_consent_at = None;
                            row.consent_revision += 1;
                            row.updated_at = at;
                            row.change_seq = seq;
                        }
                        "ok"
                    }
                    MemoryOp::Confirm {
                        id,
                        expected_epoch,
                        expected_revision,
                        allow,
                        ..
                    } => {
                        let i = rows.iter().position(|m| m.id == *id).unwrap_or(usize::MAX);
                        if i == usize::MAX || rows[i].deleted_at.is_some() {
                            "not_found"
                        } else if *expected_epoch != *self.0.memory_epoch.lock().unwrap()
                            || *expected_revision != rows[i].consent_revision
                        {
                            "stale"
                        } else {
                            let (at, seq) = self.0.next_memory_seq();
                            let m = &mut rows[i];
                            m.confirmed_at.get_or_insert_with(|| at.clone());
                            if *allow {
                                m.assistant_consent_at.get_or_insert_with(|| at.clone());
                            } else {
                                m.assistant_consent_at = None;
                            }
                            m.consent_revision += 1;
                            m.updated_at = at;
                            m.change_seq = seq;
                            "ok"
                        }
                    }
                    MemoryOp::Consent {
                        id,
                        expected_epoch,
                        expected_revision: Some(expected_revision),
                        allow: true,
                        ..
                    } => {
                        let i = rows.iter().position(|m| m.id == *id).unwrap_or(usize::MAX);
                        if i == usize::MAX || rows[i].deleted_at.is_some() {
                            "not_found"
                        } else if *expected_epoch != *self.0.memory_epoch.lock().unwrap()
                            || *expected_revision != rows[i].consent_revision
                        {
                            "stale"
                        } else if rows[i].confirmed_at.is_none() {
                            "denied"
                        } else {
                            let (at, seq) = self.0.next_memory_seq();
                            let m = &mut rows[i];
                            m.assistant_consent_at.get_or_insert_with(|| at.clone());
                            m.consent_revision += 1;
                            m.updated_at = at;
                            m.change_seq = seq;
                            "ok"
                        }
                    }
                    MemoryOp::Consent {
                        id, allow: false, ..
                    } => {
                        let i = rows.iter().position(|m| m.id == *id).unwrap_or(usize::MAX);
                        if i == usize::MAX || rows[i].deleted_at.is_some() {
                            "not_found"
                        } else {
                            let (at, seq) = self.0.next_memory_seq();
                            let m = &mut rows[i];
                            m.assistant_consent_at = None;
                            m.consent_revision += 1;
                            m.updated_at = at;
                            m.change_seq = seq;
                            "ok"
                        }
                    }
                    MemoryOp::Delete { id, .. } => {
                        let i = rows.iter().position(|m| m.id == *id).unwrap_or(usize::MAX);
                        if i == usize::MAX {
                            "not_found"
                        } else if rows[i].deleted_at.is_some() {
                            "ok"
                        } else {
                            let (at, seq) = self.0.next_memory_seq();
                            let m = &mut rows[i];
                            *m = ServerMemory {
                                kind: None,
                                subject_kind: None,
                                subject_ref: None,
                                text: None,
                                provenance: serde_json::json!([]),
                                assistant_consent_at: None,
                                confirmed_at: None,
                                review_at: None,
                                expires_at: None,
                                deleted_at: Some(at.clone()),
                                updated_at: at,
                                consent_revision: m.consent_revision + 1,
                                change_seq: seq,
                                ..m.clone()
                            };
                            "ok"
                        }
                    }
                    MemoryOp::Patch { .. } | MemoryOp::Consent { .. } => unreachable!(),
                };
                self.0
                    .memory_operations
                    .lock()
                    .unwrap()
                    .insert(operation_id.clone(), (fingerprint, result.to_owned()));
                result.to_owned()
            };
            let memory_id = match op {
                MemoryOp::RevokeAll { .. } => None,
                _ => Some(op.id()),
            };
            let receipt = self
                .0
                .memory_receipt(&rows, &operation_id, memory_id, &result);
            drop(rows);
            if self.0.lose_response() {
                return Err(CoreError::Offline);
            }
            Ok(Some(receipt))
        }

        #[cfg(feature = "memory")]
        fn fetch_memory_changes(
            &self,
            _: &str,
            since_seq: i64,
            limit: u32,
        ) -> Result<crate::memory::MemoryPull> {
            if *self.0.vault_absent.lock().unwrap() {
                return Err(CoreError::Server(crate::remote::VAULT_ABSENT.into()));
            }
            let mut rows: Vec<_> = self
                .0
                .memories
                .lock()
                .unwrap()
                .iter()
                .filter(|m| m.change_seq > since_seq)
                .cloned()
                .collect();
            self.0.memory_pulls.lock().unwrap().push((since_seq, limit));
            rows.sort_by_key(|m| m.change_seq);
            let cap = self.0.memory_page_cap.lock().unwrap().unwrap_or(usize::MAX);
            rows.truncate((limit as usize).min(cap));
            Ok(crate::memory::MemoryPull {
                epoch: *self.0.memory_epoch.lock().unwrap(),
                rows,
            })
        }
    }

    fn signed_in() -> (Core, Arc<Fake>) {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        (core, fake)
    }

    #[test]
    fn the_export_reads_past_the_servers_row_ceiling_and_keeps_this_devices_copy() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        *fake.export_rows.lock().unwrap() = 1005;
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        let copy: serde_json::Value = serde_json::from_str(&core.export_data().unwrap()).unwrap();
        // Every check-in, not the first thousand.
        assert_eq!(copy["portal_checkins"].as_array().unwrap().len(), 1005);
        let reads = fake.export_reads.lock().unwrap().clone();
        assert!(
            reads
                .iter()
                .any(|r| r.contains("portal_checkins") && r.contains("id=gt.999")),
            "{reads:?}"
        );
        assert!(
            reads
                .iter()
                .any(|r| r.contains("portal_checkins") && r.contains("id=gt.1004")),
            "missing empty-page completion read: {reads:?}"
        );
        assert!(
            reads
                .iter()
                .all(|r| !r.contains("offset=") && !r.contains("id=gt.1000")),
            "{reads:?}"
        );
        // The device's own copy, and whether the last sync went through.
        assert!(copy["on_this_device"]["checkins"].is_array());
        assert!(copy["on_this_device"]["assistant_messages"].is_array());
        assert!(copy["sync"].is_string());
    }

    #[test]
    fn a_wellness_sync_never_asks_for_a_cash_ledger() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        #[cfg(feature = "memory")]
        let id = core
            .remember(&crate::NewMemory {
                text: "Mornings are easier after a walk".into(),
                kind: "fact".into(),
                assistant_may_read: true,
                ..crate::NewMemory::default()
            })
            .unwrap();
        let report = core.sync().unwrap();
        assert_eq!(*fake.ledger_reads.lock().unwrap(), 0);
        assert_eq!((report.accounts, report.events), (0, 0));
        #[cfg(any(feature = "steady", feature = "portfolio"))]
        assert_eq!(core.invest().accounts().unwrap().len(), 0);
        assert!(core.last_sync_at().unwrap().is_some());
        #[cfg(feature = "memory")]
        assert_eq!(
            fake.memory(&id).unwrap().text.as_deref(),
            Some("Mornings are easier after a walk")
        );
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn an_offline_deposit_reaches_the_server_once() {
        let (core, fake) = signed_in();
        core.invest()
            .record_cash("a1", CashKind::Deposit, "50", None)
            .unwrap();
        assert_eq!(
            core.invest().accounts().unwrap()[0].projected_balance,
            "150.00"
        );
        assert_eq!(
            core.invest().accounts().unwrap()[0].synced_balance,
            "100.00"
        );

        let r = core.sync().unwrap();
        assert_eq!((r.pushed, r.rejected), (1, 0));
        let a = &core.invest().accounts().unwrap()[0];
        assert_eq!((a.synced_balance.as_str(), a.pending_count), ("150.00", 0));
        assert_eq!(fake.applied.lock().unwrap().len(), 1);
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn a_lost_response_is_retried_with_the_same_id_and_not_double_posted() {
        let (core, fake) = signed_in();
        core.invest()
            .record_cash("a1", CashKind::Deposit, "50", None)
            .unwrap();
        *fake.lose_next_response.lock().unwrap() = true;
        assert!(matches!(core.sync(), Err(CoreError::Offline)));
        // Still pending on the device, though the server applied it.
        assert_eq!(core.invest().accounts().unwrap()[0].pending_count, 1);
        core.sync().unwrap();
        assert_eq!(
            core.invest().accounts().unwrap()[0].synced_balance,
            "150.00"
        );
        assert_eq!(fake.events.lock().unwrap().len(), 1);
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn a_refused_entry_is_kept_with_its_reason_and_does_not_block_the_rest() {
        let (core, fake) = signed_in();
        let bad = core
            .invest()
            .record_cash("a1", CashKind::Deposit, "10", None)
            .unwrap();
        core.invest()
            .record_cash("a1", CashKind::Deposit, "20", None)
            .unwrap();
        fake.script
            .lock()
            .unwrap()
            .push_back(Some(CoreError::Rejected("account_not_found".into())));
        let r = core.sync().unwrap();
        assert_eq!((r.pushed, r.rejected), (1, 1));
        let entries = core.invest().entries("a1").unwrap();
        let refused = entries.iter().find(|e| e.id == bad).unwrap();
        assert_eq!(
            (refused.state.as_str(), refused.error.as_deref()),
            ("rejected", Some("account_not_found"))
        );
        assert_eq!(
            core.invest().accounts().unwrap()[0].synced_balance,
            "120.00"
        );
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn offline_stops_the_queue_in_order() {
        let (core, fake) = signed_in();
        core.invest()
            .record_cash("a1", CashKind::Deposit, "10", None)
            .unwrap();
        core.invest()
            .record_cash("a1", CashKind::Withdrawal, "105", None)
            .unwrap();
        fake.script
            .lock()
            .unwrap()
            .push_back(Some(CoreError::Offline));
        assert!(matches!(core.sync(), Err(CoreError::Offline)));
        assert!(fake.applied.lock().unwrap().is_empty());
        let r = core.sync().unwrap();
        assert_eq!(r.pushed, 2);
        assert_eq!(core.invest().accounts().unwrap()[0].synced_balance, "5.00");
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn an_expired_token_is_renewed_mid_sync() {
        let (core, fake) = signed_in();
        *fake.token.lock().unwrap() = "rotated".into();
        core.invest()
            .record_cash("a1", CashKind::Deposit, "1", None)
            .unwrap();
        // record_cash says SignedOut → refresh → retry with t2.
        core.sync().unwrap();
        assert_eq!(*fake.refreshes.lock().unwrap(), 1);
        assert_eq!(
            core.invest().accounts().unwrap()[0].synced_balance,
            "101.00"
        );
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn another_person_signing_in_starts_from_nothing() {
        let (core, _) = signed_in();
        core.invest()
            .record_cash("a1", CashKind::Deposit, "5", None)
            .unwrap();
        core.verify_code("other@example.ca", "123456").unwrap();
        assert_eq!(core.invest().accounts().unwrap(), vec![]);
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("other@example.ca")
        );
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn a_cancelled_entry_never_reaches_the_server() {
        let (core, fake) = signed_in();
        let op = core
            .invest()
            .record_cash("a1", CashKind::Deposit, "50", None)
            .unwrap();
        core.invest().cancel_pending(&op).unwrap();
        let r = core.sync().unwrap();
        assert_eq!(r.pushed, 0);
        assert!(fake.applied.lock().unwrap().is_empty());
        assert_eq!(core.invest().cash_totals().unwrap()[0].synced, "100.00");
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn an_entry_cannot_be_cancelled_while_it_is_being_sent() {
        let (core, fake) = signed_in();
        let op = core
            .invest()
            .record_cash("a1", CashKind::Deposit, "50", None)
            .unwrap();
        let (entered_tx, entered_rx) = mpsc::channel();
        let (resume_tx, resume_rx) = mpsc::channel();
        *fake.pause.lock().unwrap() = Some((entered_tx, resume_rx));
        std::thread::scope(|s| {
            let sync = s.spawn(|| core.sync());
            entered_rx.recv().unwrap();
            // Mid-send: the store is not locked, but the entry is.
            assert_eq!(core.invest().accounts().unwrap()[0].pending_count, 1);
            assert!(matches!(
                core.invest().cancel_pending(&op),
                Err(CoreError::AlreadySent)
            ));
            resume_tx.send(()).unwrap();
            sync.join().unwrap().unwrap();
        });
        assert_eq!(
            core.invest().accounts().unwrap()[0].synced_balance,
            "150.00"
        );
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn an_entry_whose_send_failed_cannot_be_cancelled() {
        let (core, fake) = signed_in();
        let op = core
            .invest()
            .record_cash("a1", CashKind::Deposit, "50", None)
            .unwrap();
        *fake.lose_next_response.lock().unwrap() = true;
        assert!(matches!(core.sync(), Err(CoreError::Offline)));
        // The server applied it; cancelling here would hide real money.
        assert!(matches!(
            core.invest().cancel_pending(&op),
            Err(CoreError::AlreadySent)
        ));
        core.sync().unwrap();
        assert_eq!(
            core.invest().accounts().unwrap()[0].synced_balance,
            "150.00"
        );
    }

    // ── memory sync (docs/specs/memory-record.md, section 6) ─────────────

    #[cfg(feature = "memory")]
    fn another_device(fake: &Arc<Fake>) -> Core {
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        core
    }

    #[cfg(feature = "memory")]
    fn typed(text: &str) -> crate::NewMemory {
        crate::NewMemory {
            text: text.into(),
            kind: "fact".into(),
            assistant_may_read: true,
            ..crate::NewMemory::default()
        }
    }

    #[cfg(feature = "memory")]
    #[test]
    fn a_memory_reaches_the_server_and_every_other_device() {
        let (phone, fake) = signed_in();
        let laptop = another_device(&fake);
        let id = phone.remember(&typed("Prefers dividend payers")).unwrap();
        assert!(phone.memory(&id).unwrap().pending_sync);
        phone.sync().unwrap();
        assert!(!phone.memory(&id).unwrap().pending_sync);
        let on_server = fake.memory(&id).unwrap();
        assert_eq!(
            (on_server.source.as_str(), on_server.text.as_deref()),
            ("member_entered", Some("Prefers dividend payers"))
        );
        laptop.sync().unwrap();
        let there = laptop.memory(&id).unwrap();
        assert!(there.confirmed && there.assistant_may_read);
        assert_eq!(laptop.assistant_context(15).unwrap().len(), 1);
    }

    #[cfg(feature = "memory")]
    #[test]
    fn a_delete_erases_the_text_on_the_server_and_reaches_every_device() {
        let (phone, fake) = signed_in();
        let id = phone.remember(&typed("Private")).unwrap();
        phone.sync().unwrap();
        let laptop = another_device(&fake);
        assert!(laptop.memory(&id).is_ok());
        phone.forget_memory(&id).unwrap();
        phone.sync().unwrap();
        let tomb = fake.memory(&id).unwrap();
        assert!(tomb.deleted_at.is_some() && tomb.text.is_none());
        laptop.sync().unwrap();
        assert!(matches!(laptop.memory(&id), Err(CoreError::MemoryNotFound)));
        // An old edit from the laptop can never bring it back.
        assert!(matches!(
            laptop.edit_memory(&id, "Back again", "fact"),
            Err(CoreError::MemoryNotFound)
        ));
    }

    #[cfg(feature = "memory")]
    #[test]
    fn edits_on_two_devices_merge_per_field_and_a_withdrawal_sticks() {
        let (phone, fake) = signed_in();
        let id = phone
            .remember(&typed("Reviews the portfolio monthly"))
            .unwrap();
        phone.sync().unwrap();
        let laptop = another_device(&fake);
        // Offline on both: the phone edits the words, the laptop withdraws
        // the assistant's access.
        phone
            .edit_memory(&id, "Reviews the portfolio weekly", "plan")
            .unwrap();
        laptop.set_memory_consent(&id, false).unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        for device in [&phone, &laptop] {
            let m = device.memory(&id).unwrap();
            assert_eq!(
                (m.text.as_str(), m.kind.as_str(), m.assistant_may_read),
                ("Reviews the portfolio weekly", "plan", false)
            );
            assert_eq!(
                device.assistant_context(15).unwrap(),
                Vec::<crate::MemoryView>::new()
            );
        }
    }

    #[cfg(feature = "memory")]
    #[test]
    fn a_model_draft_waits_for_the_member_then_reaches_the_assistant() {
        let (phone, fake) = signed_in();
        fake.propose("d1", "Wants to retire at 60");
        phone.sync().unwrap();
        let d = phone.memory("d1").unwrap();
        assert!(!d.confirmed && !d.assistant_may_read);
        assert_eq!(
            phone.assistant_context(15).unwrap(),
            Vec::<crate::MemoryView>::new()
        );
        phone.confirm_memory("d1").unwrap();
        phone.sync().unwrap();
        let on_server = fake.memory("d1").unwrap();
        assert!(on_server.confirmed_at.is_some() && on_server.assistant_consent_at.is_some());
        assert_eq!(phone.assistant_context(15).unwrap()[0].id, "d1");
    }

    #[cfg(feature = "memory")]
    #[test]
    fn a_lost_response_resends_the_same_memory_without_a_duplicate() {
        let (phone, fake) = signed_in();
        let id = phone.remember(&typed("Once only")).unwrap();
        *fake.lose_next_memory_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        phone.sync().unwrap();
        let copies = fake
            .memories
            .lock()
            .unwrap()
            .iter()
            .filter(|m| m.id == id)
            .count();
        assert_eq!(copies, 1);
        assert!(!phone.memory(&id).unwrap().pending_sync);
    }

    #[cfg(feature = "memory")]
    #[test]
    fn forgetting_a_memory_whose_send_was_tried_still_tells_the_server() {
        let (phone, fake) = signed_in();
        let id = phone.remember(&typed("Sent, maybe")).unwrap();
        *fake.lose_next_memory_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        // The server holds it, though the phone never heard back.
        assert!(fake.memory(&id).is_some());
        phone.forget_memory(&id).unwrap();
        phone.sync().unwrap();
        assert!(fake.memory(&id).unwrap().deleted_at.is_some());
    }

    #[cfg(feature = "memory")]
    #[test]
    fn a_replayed_withdrawal_does_not_mutate_the_server_twice() {
        let (phone, fake) = signed_in();
        let id = phone.remember(&typed("Withdraw once")).unwrap();
        phone.sync().unwrap();
        phone.set_memory_consent(&id, false).unwrap();
        *fake.lose_next_memory_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        assert_eq!(fake.memory(&id).unwrap().consent_revision, 1);
        phone.sync().unwrap();
        let server = fake.memory(&id).unwrap();
        assert_eq!(
            server.consent_revision, 1,
            "the receipt replays without a second mutation"
        );
        assert!(server.assistant_consent_at.is_none());
        assert!(!phone.memory(&id).unwrap().assistant_may_read);
        assert!(!phone.memory(&id).unwrap().pending_sync);
    }

    #[cfg(feature = "memory")]
    #[test]
    fn account_withdrawal_is_one_atomic_operation_and_stale_grants_cannot_reopen_it() {
        let (phone, fake) = signed_in();
        let laptop = another_device(&fake);
        let first = phone.remember(&typed("First")).unwrap();
        let second = phone.remember(&typed("Second")).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        // Put one row back off, then race the phone's positive grant with
        // the laptop's account-wide withdrawal.
        phone.set_memory_consent(&first, false).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        phone.set_memory_consent(&first, true).unwrap();
        laptop.revoke_all_memory_consent().unwrap();
        laptop.sync().unwrap();
        assert_eq!(*fake.memory_epoch.lock().unwrap(), 1);
        for id in [&first, &second] {
            let row = fake.memory(id).unwrap();
            assert!(row.assistant_consent_at.is_none());
            assert_eq!(row.consent_revision, if *id == first { 2 } else { 1 });
        }

        phone.sync().unwrap();
        let row = fake.memory(&first).unwrap();
        assert!(
            row.assistant_consent_at.is_none(),
            "the stale grant must not restore withdrawn access"
        );
        assert!(!phone.memory(&first).unwrap().assistant_may_read);

        // After reconciliation the member may make a fresh explicit choice;
        // it is never the stale operation being silently refreshed.
        phone.set_memory_consent(&first, true).unwrap();
        phone.sync().unwrap();
        assert!(fake.memory(&first).unwrap().assistant_consent_at.is_some());
    }

    #[cfg(feature = "memory")]
    #[test]
    fn a_stale_create_preserves_local_content_without_creating_server_access() {
        let (phone, fake) = signed_in();
        let laptop = another_device(&fake);
        let id = phone.remember(&typed("Created before withdrawal")).unwrap();
        laptop.revoke_all_memory_consent().unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        assert!(fake.memory(&id).is_none());
        let local = phone.memory(&id).unwrap();
        assert_eq!(local.text, "Created before withdrawal");
        assert!(!local.assistant_may_read);
    }

    #[cfg(feature = "memory")]
    #[test]
    fn a_tombstone_never_accepts_a_late_positive_operation() {
        let (phone, fake) = signed_in();
        let id = phone.remember(&typed("Delete finally")).unwrap();
        phone.sync().unwrap();
        phone.forget_memory(&id).unwrap();
        phone.sync().unwrap();
        let before = fake.memory(&id).unwrap();
        assert!(before.deleted_at.is_some());

        let remote = Shared(fake.clone());
        let epoch = {
            let guard = fake.memory_epoch.lock().unwrap();
            *guard
        };
        let receipt = remote
            .push_memory(
                "t1",
                &crate::memory::MemoryOp::Consent {
                    id: id.clone(),
                    operation_id: uuid::Uuid::new_v4().to_string(),
                    expected_epoch: epoch,
                    expected_revision: Some(before.consent_revision),
                    allow: true,
                },
            )
            .unwrap()
            .unwrap();
        assert_eq!(receipt.result, "not_found");
        let after = fake.memory(&id).unwrap();
        assert!(after.deleted_at.is_some());
        assert!(after.assistant_consent_at.is_none());
    }

    #[cfg(feature = "memory")]
    #[test]
    fn the_same_operation_identity_cannot_carry_an_altered_payload() {
        let (phone, fake) = signed_in();
        let id = phone.remember(&typed("Replay key")).unwrap();
        phone.sync().unwrap();
        phone.set_memory_consent(&id, false).unwrap();
        phone.sync().unwrap();
        let operation_id = uuid::Uuid::new_v4().to_string();
        let remote = Shared(fake.clone());
        let first = crate::memory::MemoryOp::Consent {
            id: id.clone(),
            operation_id: operation_id.clone(),
            expected_epoch: 0,
            expected_revision: Some(1),
            allow: true,
        };
        assert_eq!(
            remote.push_memory("t1", &first).unwrap().unwrap().result,
            "ok"
        );
        let altered = crate::memory::MemoryOp::Consent {
            id,
            operation_id,
            expected_epoch: 0,
            expected_revision: Some(0),
            allow: true,
        };
        let replay = remote.push_memory("t1", &altered).unwrap().unwrap();
        assert_eq!(replay.result, "key_conflict");
    }

    #[cfg(feature = "memory")]
    #[test]
    fn a_device_only_memory_never_reaches_the_server() {
        let (phone, fake) = signed_in();
        phone
            .remember(&crate::NewMemory {
                device_only: true,
                ..typed("Only on this phone")
            })
            .unwrap();
        phone.sync().unwrap();
        assert_eq!(
            *fake.memories.lock().unwrap(),
            Vec::<crate::memory::ServerMemory>::new()
        );
    }

    #[cfg(feature = "memory")]
    #[test]
    fn the_pull_pages_through_every_change() {
        let (phone, fake) = signed_in();
        let n = crate::memory::PAGE as usize + 3;
        for i in 0..n {
            fake.propose(&format!("d{i:04}"), "A proposal");
        }
        phone.sync().unwrap();
        assert_eq!(phone.memories().unwrap().len(), n);
        // Nothing new: the next sync pulls nothing and changes nothing.
        phone.sync().unwrap();
        assert_eq!(phone.memories().unwrap().len(), n);
    }

    #[cfg(feature = "memory")]
    #[test]
    fn the_memory_pull_reads_past_the_servers_row_ceiling() {
        let (phone, fake) = signed_in();
        *fake.memory_page_cap.lock().unwrap() = Some(400);
        let n = crate::memory::PAGE as usize + 3;
        for i in 0..n {
            fake.propose(&format!("cap{i:04}"), "A proposal");
        }

        phone.sync().unwrap();

        assert_eq!(phone.memories().unwrap().len(), n);
        let pulls = fake.memory_pulls.lock().unwrap().clone();
        let terminal = i64::try_from(n).unwrap();
        assert!(
            pulls.iter().any(|(since, _)| *since == terminal),
            "the terminal empty-page memory pull is required: {pulls:?}"
        );
    }

    #[cfg(feature = "memory")]
    #[test]
    fn duplicated_memory_pull_sequence_evidence_fails_closed() {
        let (phone, fake) = signed_in();
        for i in 0..3 {
            fake.propose(&format!("duplicated-sequence-{i}"), "A proposal");
        }
        fake.memories.lock().unwrap()[2].change_seq = 2;

        let Err(CoreError::Server(failure)) = phone.sync() else {
            panic!("duplicated memory sequence evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
        assert_eq!(phone.memories().unwrap(), Vec::new());
    }

    #[cfg(feature = "mira")]
    #[test]
    fn a_capped_mira_inbox_still_finds_each_threads_latest_message() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        let thread_one = "cccccccc-0000-4000-8000-0000000000b1";
        let thread_two = "cccccccc-0000-4000-8000-0000000000b2";
        for (id, created_at) in [
            (thread_one, "2026-12-19T00:00:00Z"),
            (thread_two, "2026-12-19T01:00:00Z"),
        ] {
            fake.chat_thread_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": id,
                    "title": "conversation",
                    "created_at": created_at,
                }));
        }
        for i in 0..400 {
            fake.chat_message_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": format!("bbbbbbbb-0000-4000-8000-{i:012x}"),
                    "thread_id": thread_one,
                    "role": "member",
                    "content": format!("Filler {i}"),
                    "meta": {},
                    "created_at": format!("2026-12-20T02:{:02}:{:02}Z", i / 60, i % 60),
                }));
        }
        fake.chat_message_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": "bbbbbbbb-0000-4000-8000-000000000401",
                "thread_id": thread_two,
                "role": "mira",
                "content": "The second thread's latest words.",
                "meta": {},
                "created_at": "2026-12-20T01:00:00Z",
            }));

        let inbox = phone.wellness().mira_threads().unwrap();
        let second = inbox.iter().find(|thread| thread.id == thread_two).unwrap();

        assert_eq!(second.last_at, "2026-12-20T01:00:00Z");
        assert_eq!(
            second.preview.as_deref(),
            Some("The second thread's latest words."),
            "the capped global preview must not hide the other thread's latest message"
        );
    }

    #[cfg(feature = "mira")]
    #[test]
    fn a_capped_mira_inbox_still_lists_every_thread() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        let target = "cccccccc-0000-4000-8000-000000000000";
        fake.chat_thread_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": target,
                "title": "conversation",
                "created_at": "2026-12-18T23:00:00Z",
            }));
        for i in 0..150 {
            fake.chat_thread_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": format!("cccccccc-0000-4000-8000-{:012x}", i + 1),
                    "title": "conversation",
                    "created_at": format!("2026-12-19T{:02}:{:02}:00Z", i / 60, i % 60),
                }));
        }
        *fake.chat_thread_cap.lock().unwrap() = Some(100);

        let inbox = phone.wellness().mira_threads().unwrap();

        assert_eq!(inbox.len(), 151);
        assert!(
            inbox.iter().any(|thread| thread.id == target),
            "the capped Mira thread list must still include the oldest server-held thread"
        );
    }

    #[cfg(feature = "mira")]
    #[test]
    fn malformed_mira_thread_list_evidence_fails_closed() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        fake.chat_thread_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": "not-a-uuid",
                "title": "conversation",
                "created_at": "2026-12-19T00:00:00Z",
            }));

        let Err(CoreError::Server(failure)) = phone.wellness().mira_threads() else {
            panic!("malformed Mira-thread evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_capped_notes_inbox_still_finds_each_threads_latest_note() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        let note_one = "eeeeeeee-0000-4000-8000-0000000000b1";
        let note_two = "eeeeeeee-0000-4000-8000-0000000000b2";
        for (id, other, created_at) in [
            (note_one, "sam", "2026-12-19T00:00:00Z"),
            (note_two, "lee", "2026-12-19T01:00:00Z"),
        ] {
            fake.note_thread_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": id,
                    "member_a": "u1",
                    "member_b": "u2",
                    "handle_a": "mine",
                    "handle_b": other,
                    "created_at": created_at
                }));
        }
        for i in 0..500 {
            fake.note_message_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": format!("00000000-0000-4000-8000-{i:012x}"),
                    "thread_id": note_one,
                    "author_id": "u2",
                    "created_at": format!("2026-12-20T02:{:02}:{:02}Z", i / 60, i % 60),
                }));
        }
        fake.note_message_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": "00000000-0000-4000-8000-000000000501",
                "thread_id": note_two,
                "author_id": "u2",
                "created_at": "2026-12-20T01:00:00Z",
            }));

        let inbox = phone.wellness().notes().unwrap();
        let second = inbox
            .threads
            .iter()
            .find(|thread| thread.id == note_two)
            .unwrap();

        assert_eq!(
            second.last_at.as_deref(),
            Some("2026-12-20T01:00:00Z"),
            "the capped global preview must not hide the other thread's latest note"
        );
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_capped_notes_inbox_still_lists_every_note_thread() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        let target = "eeeeeeee-0000-4000-8000-000000000000";
        fake.note_thread_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": target,
                "member_a": "u1",
                "member_b": "u2",
                "handle_a": "mine",
                "handle_b": "sam",
                "created_at": "2026-12-18T23:00:00Z"
            }));
        for i in 0..150 {
            fake.note_thread_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": format!("eeeeeeee-0000-4000-8000-{:012x}", i + 1),
                    "member_a": "u1",
                    "member_b": "u2",
                    "handle_a": "mine",
                    "handle_b": "sam",
                    "created_at": format!("2026-12-19T{:02}:{:02}:00Z", i / 60, i % 60),
                }));
        }
        *fake.note_thread_cap.lock().unwrap() = Some(100);

        let inbox = phone.wellness().notes().unwrap();

        assert_eq!(inbox.threads.len(), 151);
        assert!(
            inbox.threads.iter().any(|thread| thread.id == target),
            "the capped thread list must still include the oldest server-held thread"
        );
    }

    #[cfg(feature = "community")]
    #[test]
    fn malformed_note_thread_list_evidence_fails_closed() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        fake.note_thread_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": "not-a-uuid",
                "member_a": "u1",
                "member_b": "u2",
                "handle_a": "mine",
                "handle_b": "sam",
                "created_at": "2026-12-19T00:00:00Z"
            }));

        let Err(CoreError::Server(failure)) = phone.wellness().notes() else {
            panic!("malformed note-thread evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "community")]
    #[test]
    fn duplicated_note_thread_list_evidence_fails_closed() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        for _ in 0..2 {
            fake.note_thread_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": "eeeeeeee-0000-4000-8000-000000000001",
                    "member_a": "u1",
                    "member_b": "u2",
                    "handle_a": "mine",
                    "handle_b": "sam",
                    "created_at": "2026-12-19T00:00:00Z"
                }));
        }

        let Err(CoreError::Server(failure)) = phone.wellness().notes() else {
            panic!("duplicated note-thread evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_capped_notes_inbox_still_lists_every_blocked_member() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        let target = "ffffffff-ffff-4fff-8fff-ffffffffffff";
        for i in 0..150 {
            fake.note_block_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "blocked_id": format!("00000000-0000-4000-8000-{:012x}", i + 1),
                    "blocked_handle": format!("blocked-{i}"),
                }));
        }
        fake.note_block_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "blocked_id": target,
                "blocked_handle": "blocked-target",
            }));
        *fake.note_block_cap.lock().unwrap() = Some(100);

        let inbox = phone.wellness().notes().unwrap();

        assert_eq!(inbox.blocked.len(), 151);
        assert!(
            inbox.blocked.iter().any(|member| member.key == target),
            "the capped blocked-member list must still include every server-held row"
        );
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_capped_notes_inbox_still_lists_every_note_request() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        let target = "dddddddd-0000-4000-8000-000000000000";
        fake.note_request_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": target,
                "sender_id": "u2",
                "recipient_id": "u1",
                "sender_handle": "sam",
                "body": "target request",
                "status": "pending",
                "created_at": "2026-12-18T23:00:00Z",
            }));
        for i in 0..150 {
            fake.note_request_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": format!("dddddddd-0000-4000-8000-{:012x}", i + 1),
                    "sender_id": "u2",
                    "recipient_id": "u1",
                    "sender_handle": "sam",
                    "body": format!("request {i}"),
                    "status": "pending",
                    "created_at": format!("2026-12-19T{:02}:{:02}:00Z", i / 60, i % 60),
                }));
        }
        *fake.note_request_cap.lock().unwrap() = Some(100);

        let inbox = phone.wellness().notes().unwrap();

        assert_eq!(inbox.incoming.len(), 151);
        assert!(
            inbox.incoming.iter().any(|request| request.id == target),
            "the capped request list must still include the oldest server-held request"
        );
    }

    #[cfg(feature = "community")]
    #[test]
    fn malformed_note_request_evidence_fails_closed() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        fake.note_request_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": "not-a-uuid",
                "sender_id": "u2",
                "recipient_id": "u1",
                "sender_handle": "sam",
                "body": "malformed",
                "status": "pending",
                "created_at": "2026-12-19T00:00:00Z",
            }));

        let Err(CoreError::Server(failure)) = phone.wellness().notes() else {
            panic!("malformed note-request evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "community")]
    #[test]
    fn duplicated_note_request_evidence_fails_closed() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        for _ in 0..2 {
            fake.note_request_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": "dddddddd-0000-4000-8000-000000000001",
                    "sender_id": "u2",
                    "recipient_id": "u1",
                    "sender_handle": "sam",
                    "body": "duplicate",
                    "status": "pending",
                    "created_at": "2026-12-19T00:00:00Z",
                }));
        }

        let Err(CoreError::Server(failure)) = phone.wellness().notes() else {
            panic!("duplicated note-request evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[cfg(feature = "community")]
    #[test]
    fn malformed_blocked_member_evidence_fails_closed() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        fake.note_block_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "blocked_id": "not-a-uuid",
                "blocked_handle": "blocked",
            }));

        let Err(CoreError::Server(failure)) = phone.wellness().notes() else {
            panic!("malformed blocked-member evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "community")]
    #[test]
    fn duplicated_blocked_member_evidence_fails_closed() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        for _ in 0..2 {
            fake.note_block_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "blocked_id": "00000000-0000-4000-8000-000000000001",
                    "blocked_handle": "blocked",
                }));
        }

        let Err(CoreError::Server(failure)) = phone.wellness().notes() else {
            panic!("duplicated blocked-member evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_capped_note_thread_page_still_exposes_older_notes() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        fake.note_thread_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": "nt1",
                "member_a": "u1",
                "member_b": "u2",
                "handle_a": "mine",
                "handle_b": "sam"
            }));
        for i in 0..151 {
            fake.note_message_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": format!("00000000-0000-4000-8000-{i:012x}"),
                    "thread_id": "nt1",
                    "author_id": if i % 2 == 0 { "u1" } else { "u2" },
                    "handle_text": if i % 2 == 0 { "mine" } else { "sam" },
                    "body": format!("note body {i:04}"),
                    "status": "published",
                    "created_at": format!("2026-12-20T{:02}:{:02}:00Z", (i / 2) / 60, (i / 2) % 60),
                }));
        }
        *fake.note_page_cap.lock().unwrap() = Some(100);

        let view = phone.wellness().note_thread("nt1", None).unwrap();

        assert_eq!(view.messages.len(), crate::notes::NOTE_PAGE as usize);
        assert!(view.has_more);
        let reads: Vec<_> = fake
            .note_reads
            .lock()
            .unwrap()
            .iter()
            .filter(|path| path.starts_with("/rest/v1/community_note_messages?"))
            .cloned()
            .collect();
        assert_eq!(reads.len(), 2, "{reads:?}");
        assert!(
            reads[0].contains("order=created_at.desc,id.desc"),
            "{}",
            reads[0]
        );
        assert!(reads[1].contains("&or=(created_at.lt."), "{}", reads[1]);
        assert!(reads[1].contains("id.lt."), "{}", reads[1]);
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_composite_note_before_cursor_includes_an_equal_timestamp_older_row() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        fake.note_thread_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": "nt1",
                "member_a": "u1",
                "member_b": "u2",
                "handle_a": "mine",
                "handle_b": "sam"
            }));
        for (id, body) in [
            ("00000000-0000-4000-8000-000000000001", "same-minute older"),
            ("00000000-0000-4000-8000-000000000002", "boundary"),
        ] {
            fake.note_message_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": id,
                    "thread_id": "nt1",
                    "author_id": "u2",
                    "handle_text": "sam",
                    "body": body,
                    "status": "published",
                    "created_at": "2026-12-20T00:00:00Z",
                }));
        }

        let view = phone
            .wellness()
            .note_thread(
                "nt1",
                Some("2026-12-20T00:00:00Z|00000000-0000-4000-8000-000000000002"),
            )
            .unwrap();

        assert_eq!(view.messages.len(), 1);
        assert_eq!(view.messages[0].body, "same-minute older");
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_malformed_composite_note_before_cursor_is_rejected() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();

        let Err(CoreError::InvalidPost) = phone
            .wellness()
            .note_thread("nt1", Some("2026-12-20T00:00:00Z|not-a-uuid"))
        else {
            panic!("malformed composite note cursor was not rejected")
        };
        assert!(fake.note_reads.lock().unwrap().is_empty());
    }

    #[cfg(feature = "community")]
    #[test]
    fn malformed_note_pagination_evidence_fails_closed() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        fake.note_thread_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": "nt1",
                "member_a": "u1",
                "member_b": "u2",
                "handle_a": "mine",
                "handle_b": "sam"
            }));
        fake.note_message_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": "not-a-uuid",
                "thread_id": "nt1",
                "author_id": "u2",
                "handle_text": "sam",
                "body": "malformed",
                "status": "published",
                "created_at": "2026-12-20T00:00:00Z",
            }));

        let Err(CoreError::Server(failure)) = phone.wellness().note_thread("nt1", None) else {
            panic!("malformed note pagination evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "community")]
    #[test]
    fn duplicated_note_pagination_evidence_fails_closed() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake.clone())));
        phone.verify_code("m@example.ca", "123456").unwrap();
        fake.note_thread_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": "nt1",
                "member_a": "u1",
                "member_b": "u2",
                "handle_a": "mine",
                "handle_b": "sam"
            }));
        for created_at in ["2026-12-20T00:01:00Z", "2026-12-20T00:00:00Z"] {
            fake.note_message_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": "00000000-0000-4000-8000-000000000001",
                    "thread_id": "nt1",
                    "author_id": "u2",
                    "handle_text": "sam",
                    "body": "duplicated",
                    "status": "published",
                    "created_at": created_at,
                }));
        }

        let Err(CoreError::Server(failure)) = phone.wellness().note_thread("nt1", None) else {
            panic!("duplicated note pagination evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[test]
    fn a_wrong_code_signs_nobody_in() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake)));
        assert!(matches!(
            core.verify_code("m@example.ca", "000000"),
            Err(CoreError::Rejected(_))
        ));
        assert!(core.signed_in_email().unwrap().is_none());
        assert!(matches!(core.sync(), Err(CoreError::SignedOut)));
    }

    #[test]
    fn a_sign_in_link_signs_in_and_a_bad_one_cannot() {
        let core = Core::in_memory(Box::new(Shared(Fake::new())));
        let link = "https://invest.dutiva.ca/app#access_token=t1&token_type=bearer\
                    &expires_in=3600&refresh_token=r1&type=magiclink";
        core.accept_link(link).unwrap();
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("m@example.ca")
        );
        // Without tokens the URL is no sign-in link at all.
        assert!(matches!(
            core.accept_link("https://invest.dutiva.ca/app"),
            Err(CoreError::Rejected(c)) if c == "bad_link"
        ));
        // A used or expired link comes back with the auth server's error.
        assert!(matches!(
            core.accept_link(
                "https://invest.dutiva.ca/app#error=access_denied&error_code=otp_expired\
                 &error_description=Email+link+is+invalid+or+has+expired"
            ),
            Err(CoreError::Rejected(c)) if c == "link_expired"
        ));
        assert!(matches!(
            core.accept_link("https://invest.dutiva.ca/app#error=server_error"),
            Err(CoreError::Rejected(c)) if c == "bad_link"
        ));
        // Tokens the auth server refuses leave the person signed out.
        assert!(matches!(
            core.accept_link("https://invest.dutiva.ca/app#access_token=dead&refresh_token=x"),
            Err(CoreError::SignedOut)
        ));
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("m@example.ca")
        );
    }

    #[cfg(feature = "checkin")]
    fn wellness_device(fake: &Arc<Fake>) -> Core {
        *fake.wellness.lock().unwrap() = true;
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core
    }

    #[cfg(feature = "checkin")]
    #[test]
    fn a_checkin_reaches_another_device_and_a_resave_replaces_it() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let c = phone
            .wellness()
            .save_checkin(
                "2026-11-11",
                Some(2),
                Some(3),
                Some("  A slow start.  "),
                Some(4),
                true,
            )
            .unwrap();
        assert_eq!(c.note.as_deref(), Some("A slow start."));
        assert!(c.pending_sync);
        phone.sync().unwrap();
        assert!(
            !phone
                .wellness()
                .checkin("2026-11-11")
                .unwrap()
                .unwrap()
                .pending_sync
        );

        laptop.sync().unwrap();
        let seen = laptop.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(
            (
                seen.mood,
                seen.energy,
                seen.note.as_deref(),
                seen.sensory_load
            ),
            (Some(2), Some(3), Some("A slow start."), Some(4))
        );
        // Saving replaces all four, as the web's Save does: energy and
        // sensory load cleared.
        laptop
            .wellness()
            .save_checkin("2026-11-11", Some(4), None, Some("Better now."), None, true)
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        let after = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(
            (after.mood, after.energy, after.sensory_load),
            (Some(4), None, None)
        );
        assert_eq!(phone.wellness().recent_checkins().unwrap().len(), 1);
    }

    #[cfg(feature = "checkin")]
    #[test]
    fn a_checkin_waits_offline_and_keeps_the_mode_the_member_picked() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        fake.checkins.lock().unwrap().insert(
            "2026-11-11".into(),
            crate::checkin::ServerCheckin {
                day: "2026-11-11".into(),
                mood: None,
                energy: None,
                sensory_load: None,
                mira_reads: None,
                note: None,
                day_mode: Some("low".into()),
                updated_at: "2026-11-11T08:00:00Z".into(),
            },
        );
        fake.checkin_script
            .lock()
            .unwrap()
            .push_back(Some(CoreError::Offline));
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(1), None, None, None, true)
            .unwrap();
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        assert!(
            phone
                .wellness()
                .checkin("2026-11-11")
                .unwrap()
                .unwrap()
                .pending_sync
        );
        phone.sync().unwrap();
        let server = fake.checkins.lock().unwrap()["2026-11-11"].clone();
        assert_eq!(
            (server.mood, server.day_mode.as_deref()),
            (Some(1), Some("low"))
        );
        let here = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(here.day_mode.as_deref(), Some("low"));
        // With a mode for the day, a save with nothing else is allowed.
        phone
            .wellness()
            .save_checkin("2026-11-11", None, None, Some("  "), None, true)
            .unwrap();
    }

    #[cfg(all(feature = "checkin", feature = "guide"))]
    #[test]
    fn independent_checkin_content_and_day_mode_writes_do_not_conflict() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(2), None, Some("words"), None, true)
            .unwrap();
        laptop
            .wellness()
            .set_day_mode("2026-11-11", Some("low"))
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        let server = fake.checkins.lock().unwrap()["2026-11-11"].clone();
        assert_eq!(server.mood, Some(2));
        assert_eq!(server.day_mode.as_deref(), Some("low"));
        let seen = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(seen.day_mode.as_deref(), Some("low"));
        assert!(!seen.pending_sync);
    }

    #[cfg(feature = "checkin")]
    #[test]
    fn a_stale_checkin_content_edit_is_refused_without_overwriting_the_server() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(2), None, Some("first"), None, true)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        laptop
            .wellness()
            .save_checkin("2026-11-11", Some(3), None, Some("laptop"), None, true)
            .unwrap();
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(4), None, Some("phone"), None, true)
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        assert_eq!(fake.checkins.lock().unwrap()["2026-11-11"].mood, Some(3));
        let held = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(held.mood, Some(4));
        assert_eq!(held.refused.as_deref(), Some("sync_conflict"));
        assert_eq!(held.mode_refused, None);
        assert!(held.pending_sync);
        phone.sync().unwrap();
        assert_eq!(fake.checkins.lock().unwrap()["2026-11-11"].mood, Some(3));
    }

    #[cfg(all(feature = "checkin", feature = "guide"))]
    #[test]
    fn a_stale_day_mode_edit_is_refused_without_false_success() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone
            .wellness()
            .set_day_mode("2026-11-11", Some("steady"))
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        laptop
            .wellness()
            .set_day_mode("2026-11-11", Some("low"))
            .unwrap();
        phone
            .wellness()
            .set_day_mode("2026-11-11", Some("full"))
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        assert_eq!(
            fake.checkins.lock().unwrap()["2026-11-11"]
                .day_mode
                .as_deref(),
            Some("low")
        );
        let held = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(held.day_mode.as_deref(), Some("full"));
        assert_eq!(held.refused, None);
        assert_eq!(held.mode_refused.as_deref(), Some("sync_conflict"));
        assert!(held.pending_sync);
    }

    #[cfg(all(feature = "checkin", feature = "guide"))]
    #[test]
    fn checkin_use_server_resolution_preserves_independent_groups() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(2), None, Some("first"), None, true)
            .unwrap();
        phone
            .wellness()
            .set_day_mode("2026-11-11", Some("steady"))
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        laptop
            .wellness()
            .save_checkin("2026-11-11", Some(3), None, Some("laptop"), None, true)
            .unwrap();
        laptop
            .wellness()
            .set_day_mode("2026-11-11", Some("low"))
            .unwrap();
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(4), None, Some("phone"), None, true)
            .unwrap();
        phone
            .wellness()
            .set_day_mode("2026-11-11", Some("full"))
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();

        let held = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(held.refused.as_deref(), Some("sync_conflict"));
        assert_eq!(held.mode_refused.as_deref(), Some("sync_conflict"));

        phone
            .wellness()
            .checkin_use_server_content("2026-11-11")
            .unwrap();
        let content = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(content.mood, Some(3));
        assert_eq!(content.note.as_deref(), Some("laptop"));
        assert_eq!(content.refused, None);
        assert_eq!(content.day_mode.as_deref(), Some("full"));
        assert_eq!(content.mode_refused.as_deref(), Some("sync_conflict"));
        assert!(content.pending_sync);
        assert_eq!(fake.checkins.lock().unwrap()["2026-11-11"].mood, Some(3));

        phone
            .wellness()
            .checkin_use_server_mode("2026-11-11")
            .unwrap();
        let resolved = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(resolved.day_mode.as_deref(), Some("low"));
        assert_eq!(resolved.mode_refused, None);
        assert!(!resolved.pending_sync);
        assert!(
            phone
                .wellness()
                .checkin_use_server_content("2026-11-11")
                .is_err()
        );
    }

    #[cfg(feature = "checkin")]
    #[test]
    fn checkin_resolution_reads_a_conflict_outside_the_recent_window() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let old_day = "2025-01-01";
        phone
            .wellness()
            .save_checkin(old_day, Some(2), None, Some("first"), None, true)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        laptop
            .wellness()
            .save_checkin(old_day, Some(3), None, Some("laptop"), None, true)
            .unwrap();
        phone
            .wellness()
            .save_checkin(old_day, Some(4), None, Some("phone"), None, true)
            .unwrap();
        laptop.sync().unwrap();

        let template = fake.checkins.lock().unwrap()[old_day].clone();
        let mut newer = time::Date::from_calendar_date(2027, time::Month::January, 1).unwrap();
        for revision in 1..=90_i64 {
            let day = newer.to_string();
            let mut row = template.clone();
            row.day = day.clone();
            fake.checkins.lock().unwrap().insert(day.clone(), row);
            fake.checkin_content_revisions
                .lock()
                .unwrap()
                .insert(day.clone(), revision);
            fake.checkin_mode_revisions
                .lock()
                .unwrap()
                .insert(day, revision);
            newer = newer.next_day().unwrap();
        }

        phone.sync().unwrap();
        let held = phone.wellness().checkin(old_day).unwrap().unwrap();
        assert_eq!(held.refused.as_deref(), Some("sync_conflict"));
        phone
            .wellness()
            .checkin_use_server_content(old_day)
            .unwrap();
        let resolved = phone.wellness().checkin(old_day).unwrap().unwrap();
        assert_eq!(resolved.mood, Some(3));
        assert_eq!(resolved.note.as_deref(), Some("laptop"));
        assert_eq!(resolved.refused, None);
    }

    #[cfg(all(feature = "checkin", feature = "guide"))]
    #[test]
    fn checkin_resolution_reads_an_authoritative_content_clear_when_the_row_is_gone() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let day = "2026-11-12";
        phone
            .wellness()
            .save_checkin(day, Some(2), None, Some("first"), None, true)
            .unwrap();
        phone.wellness().set_day_mode(day, Some("steady")).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        laptop
            .wellness()
            .save_checkin(day, None, None, None, None, true)
            .unwrap();
        phone
            .wellness()
            .save_checkin(day, Some(4), None, Some("phone"), None, true)
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        laptop.wellness().set_day_mode(day, None).unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();

        let held = phone.wellness().checkin(day).unwrap().unwrap();
        assert_eq!(held.refused.as_deref(), Some("sync_conflict"));
        assert_eq!(held.day_mode, None);
        phone.wellness().checkin_use_server_content(day).unwrap();
        assert!(phone.wellness().checkin(day).unwrap().is_none());
    }

    #[cfg(all(feature = "checkin", feature = "guide"))]
    #[test]
    fn checkin_use_server_resolution_accepts_an_authoritative_content_clear() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let day = "2026-11-13";
        phone
            .wellness()
            .save_checkin(day, Some(2), None, Some("first"), None, true)
            .unwrap();
        phone.wellness().set_day_mode(day, Some("steady")).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        laptop
            .wellness()
            .save_checkin(day, None, None, None, None, true)
            .unwrap();
        phone
            .wellness()
            .save_checkin(day, Some(4), None, Some("phone"), None, true)
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        laptop.wellness().set_day_mode(day, None).unwrap();
        phone.wellness().set_day_mode(day, Some("full")).unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();

        let held = phone.wellness().checkin(day).unwrap().unwrap();
        assert_eq!(held.refused.as_deref(), Some("sync_conflict"));
        assert_eq!(held.mode_refused.as_deref(), Some("sync_conflict"));
        phone.wellness().checkin_use_server_content(day).unwrap();
        let resolved = phone.wellness().checkin(day).unwrap().unwrap();
        assert_eq!(resolved.mood, None);
        assert_eq!(resolved.note, None);
        assert_eq!(resolved.refused, None);
        assert_eq!(resolved.day_mode.as_deref(), Some("full"));
        assert_eq!(resolved.mode_refused.as_deref(), Some("sync_conflict"));
    }

    #[cfg(feature = "checkin")]
    #[test]
    fn checkin_keep_local_content_rebases_the_exact_local_version() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(2), None, Some("first"), None, true)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        laptop
            .wellness()
            .save_checkin("2026-11-11", Some(3), None, Some("laptop"), None, true)
            .unwrap();
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(4), None, Some("phone"), None, true)
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        assert_eq!(
            phone
                .wellness()
                .checkin("2026-11-11")
                .unwrap()
                .unwrap()
                .refused
                .as_deref(),
            Some("sync_conflict")
        );

        phone
            .wellness()
            .checkin_keep_local_content("2026-11-11")
            .unwrap();
        let rebased = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(rebased.mood, Some(4));
        assert_eq!(rebased.refused, None);
        assert!(rebased.pending_sync);
        phone.sync().unwrap();
        assert_eq!(fake.checkins.lock().unwrap()["2026-11-11"].mood, Some(4));
        let synced = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(synced.mood, Some(4));
        assert!(!synced.pending_sync);
    }

    #[cfg(all(feature = "checkin", feature = "guide"))]
    #[test]
    fn day_mode_use_server_resolution_accepts_an_authoritative_clear() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(1), None, Some("content"), None, true)
            .unwrap();
        phone
            .wellness()
            .set_day_mode("2026-11-11", Some("steady"))
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        laptop.wellness().set_day_mode("2026-11-11", None).unwrap();
        phone
            .wellness()
            .set_day_mode("2026-11-11", Some("full"))
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        let held = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(held.day_mode.as_deref(), Some("full"));
        assert_eq!(held.mode_refused.as_deref(), Some("sync_conflict"));

        phone
            .wellness()
            .checkin_use_server_mode("2026-11-11")
            .unwrap();
        let resolved = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(resolved.mood, Some(1));
        assert_eq!(resolved.day_mode, None);
        assert_eq!(resolved.mode_refused, None);
        assert!(!resolved.pending_sync);
        assert_eq!(fake.checkins.lock().unwrap()["2026-11-11"].day_mode, None);
    }

    #[cfg(all(feature = "checkin", feature = "guide"))]
    #[test]
    fn day_mode_keep_local_resolution_rebases_the_exact_local_choice() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone
            .wellness()
            .set_day_mode("2026-11-11", Some("steady"))
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        laptop
            .wellness()
            .set_day_mode("2026-11-11", Some("low"))
            .unwrap();
        phone
            .wellness()
            .set_day_mode("2026-11-11", Some("full"))
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        assert_eq!(
            phone
                .wellness()
                .checkin("2026-11-11")
                .unwrap()
                .unwrap()
                .mode_refused
                .as_deref(),
            Some("sync_conflict")
        );

        phone
            .wellness()
            .checkin_keep_local_mode("2026-11-11")
            .unwrap();
        let rebased = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(rebased.day_mode.as_deref(), Some("full"));
        assert_eq!(rebased.mode_refused, None);
        assert!(rebased.pending_sync);
        phone.sync().unwrap();
        assert_eq!(
            fake.checkins.lock().unwrap()["2026-11-11"]
                .day_mode
                .as_deref(),
            Some("full")
        );
        let synced = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(synced.day_mode.as_deref(), Some("full"));
        assert!(!synced.pending_sync);
    }

    #[cfg(feature = "checkin")]
    #[test]
    fn a_checkin_refused_only_for_a_missing_column_goes_back_in_the_queue() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(3), None, Some("Slept well"), None, true)
            .unwrap();
        // What an earlier core did with PostgREST's "no such column".
        {
            let db = phone.db();
            let q = db.queued_checkins().unwrap().remove(0);
            db.checkin_sent(&q.push.day, q.revision, Some("PGRST204"), None)
                .unwrap();
        }
        assert_eq!(
            phone
                .wellness()
                .checkin("2026-11-11")
                .unwrap()
                .unwrap()
                .refused
                .as_deref(),
            Some("PGRST204")
        );
        phone.sync().unwrap();
        let c = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!((c.refused, c.pending_sync), (None, false));
        assert_eq!(
            fake.checkins.lock().unwrap()["2026-11-11"].note.as_deref(),
            Some("Slept well")
        );
    }

    #[cfg(feature = "checkin")]
    #[test]
    fn a_refused_checkin_is_kept_and_does_not_block_the_sync() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        fake.checkin_script
            .lock()
            .unwrap()
            .push_back(Some(CoreError::Rejected("check_violation".into())));
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(3), None, None, None, true)
            .unwrap();
        phone.sync().unwrap();
        let c = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(c.refused.as_deref(), Some("check_violation"));
        // Saving again retries.
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(3), None, None, None, true)
            .unwrap();
        phone.sync().unwrap();
        let c = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!((c.refused, c.pending_sync), (None, false));
    }

    #[cfg(feature = "checkin")]
    #[test]
    fn a_checkin_must_say_something_within_its_scales() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        for (day, mood, energy, note, sensory_load) in [
            ("2026-11-11", None, None, None, None),
            ("2026-11-11", None, None, Some("   "), None),
            ("2026-11-11", Some(0), None, None, None),
            ("2026-11-11", None, Some(6), None, None),
            ("2026-11-11", None, None, None, Some(0)),
            ("2026-11-11", None, None, None, Some(6)),
            ("11/11/2026", Some(3), None, None, None),
        ] {
            assert!(
                matches!(
                    phone
                        .wellness()
                        .save_checkin(day, mood, energy, note, sensory_load, true),
                    Err(CoreError::InvalidCheckin)
                ),
                "{day} {mood:?} {energy:?} {note:?} {sensory_load:?}"
            );
        }
        assert!(phone.wellness().checkin("2026-11-11").unwrap().is_none());
        // A sensory load alone is something said.
        let c = phone
            .wellness()
            .save_checkin("2026-11-11", None, None, None, Some(5), true)
            .unwrap();
        assert_eq!(c.sensory_load, Some(5));
        // Invest has no check-ins.
        let (invest, _) = signed_in();
        assert!(matches!(
            invest
                .wellness()
                .save_checkin("2026-11-11", Some(3), None, None, None, true),
            Err(CoreError::InvalidCheckin)
        ));
    }

    #[cfg(feature = "checkin")]
    #[test]
    fn signing_out_forgets_the_checkins() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(3), None, None, None, true)
            .unwrap();
        phone.sign_out().unwrap();
        assert_eq!(phone.wellness().recent_checkins().unwrap(), vec![]);
    }

    #[cfg(all(feature = "checkin", feature = "memory"))]
    #[test]
    fn a_memory_failure_does_not_hold_a_checkin_back() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        phone
            .remember(&crate::NewMemory {
                text: "Mornings are easier after a walk".into(),
                kind: "fact".into(),
                assistant_may_read: true,
                ..crate::NewMemory::default()
            })
            .unwrap();
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(3), None, None, None, true)
            .unwrap();
        // The memory tables are not there yet: their calls fail.
        *fake.lose_next_memory_response.lock().unwrap() = true;
        assert!(phone.sync().is_err());
        assert!(fake.checkins.lock().unwrap().contains_key("2026-11-11"));
        assert!(
            !phone
                .wellness()
                .checkin("2026-11-11")
                .unwrap()
                .unwrap()
                .pending_sync
        );
    }

    #[cfg(all(feature = "checkin", feature = "memory"))]
    #[test]
    fn a_project_without_its_memory_vault_still_syncs_and_keeps_memories_queued() {
        let fake = Fake::new();
        *fake.vault_absent.lock().unwrap() = true;
        let phone = wellness_device(&fake);
        let id = phone
            .remember(&typed("Kept until the vault is there"))
            .unwrap();
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(3), None, None, None, true)
            .unwrap();
        // The sync lands: no failure to show, the check-in is sent.
        phone.sync().unwrap();
        assert!(phone.last_sync_at().unwrap().is_some());
        assert!(fake.checkins.lock().unwrap().contains_key("2026-11-11"));
        // The memory waits on the device, queued, never refused.
        assert!(phone.memory(&id).unwrap().pending_sync);
        assert!(fake.memory(&id).is_none());
        // The vault arrives: the next sync sends it.
        *fake.vault_absent.lock().unwrap() = false;
        phone.sync().unwrap();
        assert!(fake.memory(&id).is_some());
        assert!(!phone.memory(&id).unwrap().pending_sync);
    }

    #[cfg(feature = "memory")]
    #[test]
    fn a_change_refused_only_for_a_missing_vault_goes_back_in_the_queue() {
        let (phone, fake) = signed_in();
        let id = phone.remember(&typed("Refused by an older core")).unwrap();
        // What an earlier core did with PostgREST's "no such table".
        {
            let db = phone.db();
            let op = db.pending_memory_ops().unwrap().remove(0);
            db.memory_op_rejected(&op, "PGRST205", None).unwrap();
            assert_eq!(db.pending_memory_ops().unwrap().len(), 0);
        }
        phone.sync().unwrap();
        assert!(fake.memory(&id).is_some());
        assert!(!phone.memory(&id).unwrap().pending_sync);
    }

    #[cfg(feature = "mira")]
    const REPLY: &str = "data: {\"type\":\"delta\",\"text\":\"Not\"}\n\ndata: {\"type\":\"delta\",\"text\":\"ed.\"}\n\ndata: {\"type\":\"done\",\"messageId\":\"r1\",\"proposals\":[]}\n\n";

    #[cfg(feature = "mira")]
    #[test]
    fn a_reply_streams_and_the_conversation_keeps_it() {
        let fake = Fake::new();
        *fake.mira_reply.lock().unwrap() = REPLY.into();
        let phone = wellness_device(&fake);
        let thread = phone.wellness().mira_thread().unwrap();
        let mut text = String::new();
        let done = phone
            .wellness()
            .mira_send(&thread, "  Rough morning.  ", "en", &mut |e| {
                if let crate::mira::MiraEvent::Delta { text: t, .. } = e {
                    text.push_str(&t);
                }
                true
            })
            .unwrap();
        assert!(done);
        assert_eq!(text, "Noted.");
        let page = phone.wellness().mira_messages(&thread, None).unwrap();
        assert!(!page.has_more);
        let roles: Vec<_> = page.messages.iter().map(|m| m.role.as_str()).collect();
        assert_eq!(roles, ["member", "mira"]);
        assert_eq!(page.messages[0].content, "Rough morning.");
        assert_eq!(page.messages[1].proposals.len(), 1);
    }

    #[cfg(feature = "mira")]
    #[test]
    fn a_failed_reply_takes_the_members_message_back_and_a_stopped_one_keeps_it() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        // The stream breaks off before `done`.
        *fake.mira_reply.lock().unwrap() = "data: {\"type\":\"delta\",\"text\":\"Hm\"}\n\n".into();
        let r = phone
            .wellness()
            .mira_send("t1", "Hello", "fr", &mut |_| true);
        assert!(matches!(r, Err(CoreError::Server(c)) if c == "mira_failed"));
        assert!(fake.mira_rows.lock().unwrap().is_empty());

        // Refused before any stream: nothing was stored, nothing to undo.
        *fake.mira_fail_before_stream.lock().unwrap() =
            Some(CoreError::Rejected("rate_limited".into()));
        assert!(matches!(
            phone.wellness().mira_send("t1", "Hello", "fr", &mut |_| true),
            Err(CoreError::Rejected(c)) if c == "rate_limited"
        ));

        // Stopped: the server keeps going, so the message stays.
        *fake.mira_reply.lock().unwrap() = REPLY.into();
        let done = phone.wellness().mira_send("t1", "Hello", "fr", &mut |e| {
            !matches!(e, crate::mira::MiraEvent::Delta { .. })
        });
        assert!(!done.unwrap());
        assert_eq!(fake.mira_rows.lock().unwrap().len(), 1);
    }

    #[cfg(feature = "mira")]
    #[test]
    fn a_message_must_be_words_in_a_known_language_and_invest_has_no_mira() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        for (m, lang) in [("   ", "en"), ("Hi", "de")] {
            assert!(matches!(
                phone.wellness().mira_send("t1", m, lang, &mut |_| true),
                Err(CoreError::InvalidMessage)
            ));
        }
        let (invest, _) = signed_in();
        assert!(matches!(
            invest.wellness().mira_thread(),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(all(feature = "mira", feature = "memory"))]
    #[test]
    fn a_kept_proposal_is_hers_confirmed_now_and_the_message_remembers_the_answer() {
        let fake = Fake::new();
        *fake.mira_reply.lock().unwrap() = REPLY.into();
        let phone = wellness_device(&fake);
        phone
            .wellness()
            .mira_send("t1", "Walks help", "en", &mut |_| true)
            .unwrap();

        let id = phone.wellness().keep_mira_proposal("r1", 0, false).unwrap();
        let kept = phone.memory(&id).unwrap();
        assert_eq!(kept.source, "model_proposed");
        assert!(kept.confirmed && kept.assistant_may_read && !kept.device_only);
        assert_eq!(kept.text, "Walks help in the morning");
        let page = phone.wellness().mira_messages("t1", None).unwrap();
        let p = &page.messages[1].proposals[0];
        assert_eq!(
            (p.status.as_str(), p.scope.as_deref()),
            ("accepted", Some("account"))
        );
        // Answered once: it is no longer pending.
        assert!(matches!(
            phone.wellness().keep_mira_proposal("r1", 0, true),
            Err(CoreError::InvalidMessage)
        ));
        assert!(matches!(
            phone.wellness().decline_mira_proposal("r1", 0),
            Err(CoreError::InvalidMessage)
        ));
        // The kept memory reaches the server with its provenance.
        phone.sync().unwrap();
        let server = fake.memory(&id).unwrap();
        assert_eq!(server.source, "model_proposed");
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_lost_guide_line_response_does_not_reopen_after_archive() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let line = phone
            .wellness()
            .add_guide_line("s1", None, "A note", None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .edit_guide_line(&line, "Edited", "note")
            .unwrap();
        *fake.guide_drop_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        assert!(
            fake.guide_lines.lock().unwrap()[&line]
                .archived_at
                .is_none()
        );
        *fake.guide_drop_response.lock().unwrap() = false;

        laptop.sync().unwrap();
        laptop.wellness().remove_guide_line(&line).unwrap();
        laptop.sync().unwrap();
        assert!(
            fake.guide_lines.lock().unwrap()[&line]
                .archived_at
                .is_some()
        );

        phone.sync().unwrap();
        assert!(
            fake.guide_lines.lock().unwrap()[&line]
                .archived_at
                .is_some(),
            "the retried original guide-line write must not reopen the archived line"
        );
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_lost_section_share_response_does_not_overwrite_a_later_revocation() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone
            .wellness()
            .set_guide_section_shared("s1", true)
            .unwrap();
        *fake.guide_drop_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        assert!(fake.guide_shared.lock().unwrap()["s1"].is_some());
        *fake.guide_drop_response.lock().unwrap() = false;

        laptop.sync().unwrap();
        laptop
            .wellness()
            .set_guide_section_shared("s1", false)
            .unwrap();
        laptop.sync().unwrap();
        assert!(fake.guide_shared.lock().unwrap()["s1"].is_none());

        phone.sync().unwrap();
        assert!(
            fake.guide_shared.lock().unwrap()["s1"].is_none(),
            "the retried original section share must not overwrite the revocation"
        );
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_stale_guide_removal_is_refused_without_overwriting_the_edit() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let line = phone
            .wellness()
            .add_guide_line("s1", None, "Base guide words", None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .edit_guide_line(&line, "First admitted guide edit", "note")
            .unwrap();
        laptop.wellness().remove_guide_line(&line).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        let server = fake.guide_lines.lock().unwrap()[&line].clone();
        assert_eq!(server.body, "First admitted guide edit");
        assert!(server.archived_at.is_none());
        assert_eq!(fake.guide_line_ops.lock().unwrap().len(), 2);
        let (error, base, archived): (Option<String>, Option<i64>, Option<String>) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT error, server_revision, archived_at FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(base, Some(1));
        assert!(archived.is_some());

        phone.sync().unwrap();
        let row = phone
            .wellness()
            .guide()
            .unwrap()
            .lines
            .into_iter()
            .find(|row| row.id == line)
            .unwrap();
        assert_eq!(row.body, "First admitted guide edit");
        assert!(!row.pending_sync);
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_stale_guide_section_share_is_refused_without_overwriting_the_unshare() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone
            .wellness()
            .set_guide_section_shared("s1", true)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .set_guide_section_shared("s1", false)
            .unwrap();
        laptop
            .wellness()
            .set_guide_section_shared("s1", true)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        assert!(fake.guide_shared.lock().unwrap()["s1"].is_none());
        assert_eq!(fake.guide_section_ops.lock().unwrap().len(), 2);
        let (error, base): (Option<String>, Option<i64>) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT error, server_revision FROM guide_sections WHERE section = 's1'",
                    [],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .unwrap()
        };
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(base, Some(1));

        phone.sync().unwrap();
        assert!(
            !phone
                .wellness()
                .guide()
                .unwrap()
                .shared
                .iter()
                .any(|s| s == "s1")
        );
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_refused_guide_edit_remains_visibly_pending() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let line = phone
            .wellness()
            .add_guide_line("s1", None, "Base guide words", None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .edit_guide_line(&line, "First admitted guide edit", "note")
            .unwrap();
        laptop
            .wellness()
            .edit_guide_line(&line, "Conflicting laptop guide edit", "note")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        let row = laptop
            .wellness()
            .guide()
            .unwrap()
            .lines
            .into_iter()
            .find(|row| row.id == line)
            .unwrap();
        assert_eq!(row.body, "Conflicting laptop guide edit");
        assert!(row.pending_sync);
        assert_eq!(row.sync_error.as_deref(), Some("sync_conflict"));
        let error: Option<String> = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT error FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| row.get(0),
                )
                .unwrap()
        };
        assert_eq!(error.as_deref(), Some("sync_conflict"));
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_conflicted_guide_line_keeps_the_authoritative_copy_for_resolution() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let line = phone
            .wellness()
            .add_guide_line("s1", None, "Base guide words", None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        phone
            .wellness()
            .edit_guide_line(&line, "First admitted guide edit", "note")
            .unwrap();
        laptop
            .wellness()
            .edit_guide_line(&line, "Conflicting laptop guide edit", "note")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        let (copy_read, copy_body, copy_revision): (i64, Option<String>, Option<i64>) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT server_copy_read, server_copy_body, server_copy_revision
                     FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_eq!(copy_read, 1);
        assert_eq!(copy_body.as_deref(), Some("First admitted guide edit"));
        assert_eq!(copy_revision, Some(2));

        laptop.wellness().guide_use_server_line(&line).unwrap();
        let row = laptop
            .wellness()
            .guide()
            .unwrap()
            .lines
            .into_iter()
            .find(|row| row.id == line)
            .unwrap();
        assert_eq!(row.body, "First admitted guide edit");
        assert!(!row.pending_sync);
        assert_eq!(row.sync_error, None);
        let (cleared, base): (i64, Option<i64>) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT server_copy_read, server_revision FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .unwrap()
        };
        assert_eq!(cleared, 0);
        assert_eq!(base, Some(2));
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_conflicted_guide_edit_stays_marked_until_keep_local_rebases_it() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let line = phone
            .wellness()
            .add_guide_line("s1", None, "Base guide words", None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        phone
            .wellness()
            .edit_guide_line(&line, "First admitted guide edit", "note")
            .unwrap();
        laptop
            .wellness()
            .edit_guide_line(&line, "Conflicting laptop guide edit", "note")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        laptop
            .wellness()
            .edit_guide_line(&line, "Deliberate laptop guide edit", "note")
            .unwrap();
        let conflicted = laptop
            .wellness()
            .guide()
            .unwrap()
            .lines
            .into_iter()
            .find(|row| row.id == line)
            .unwrap();
        assert_eq!(conflicted.body, "Deliberate laptop guide edit");
        assert!(conflicted.pending_sync);
        assert_eq!(conflicted.sync_error.as_deref(), Some("sync_conflict"));

        let old_operation: String = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT sync_op_id FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| row.get(0),
                )
                .unwrap()
        };
        laptop.wellness().guide_keep_local_line(&line).unwrap();
        let (operation, base, local_revision): (String, Option<i64>, i64) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT sync_op_id, server_revision, revision FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_ne!(operation, old_operation);
        assert_eq!(base, Some(2));
        assert_eq!(local_revision, 3);
        let pending = laptop
            .wellness()
            .guide()
            .unwrap()
            .lines
            .into_iter()
            .find(|row| row.id == line)
            .unwrap();
        assert!(pending.pending_sync);
        assert_eq!(pending.sync_error, None);

        laptop.sync().unwrap();
        assert_eq!(
            fake.guide_lines.lock().unwrap()[&line].body,
            "Deliberate laptop guide edit"
        );
        let row = laptop
            .wellness()
            .guide()
            .unwrap()
            .lines
            .into_iter()
            .find(|row| row.id == line)
            .unwrap();
        assert_eq!(row.body, "Deliberate laptop guide edit");
        assert!(!row.pending_sync);
        assert_eq!(row.sync_error, None);
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_conflicted_guide_archive_can_be_kept_as_a_deliberate_new_operation() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let line = phone
            .wellness()
            .add_guide_line("s1", None, "Base guide words", None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        phone
            .wellness()
            .edit_guide_line(&line, "First admitted guide edit", "note")
            .unwrap();
        laptop.wellness().remove_guide_line(&line).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        assert!(
            laptop
                .wellness()
                .guide()
                .unwrap()
                .lines
                .iter()
                .all(|row| row.id != line)
        );
        let (local_archived, error, copy_body, copy_revision, local_revision_before): (
            Option<String>,
            Option<String>,
            Option<String>,
            Option<i64>,
            i64,
        ) =
            {
                let store = laptop.store.lock().unwrap();
                store
                .conn
                .query_row(
                    "SELECT archived_at, error, server_copy_body, server_copy_revision, revision
                     FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| {
                        Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?, row.get(4)?))
                    },
                )
                .unwrap()
            };
        assert!(local_archived.is_some());
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(copy_body.as_deref(), Some("First admitted guide edit"));
        assert_eq!(copy_revision, Some(2));
        assert_eq!(local_revision_before, 1);

        laptop.wellness().guide_keep_local_line(&line).unwrap();
        let (revision, server_revision, error, copy_read): (i64, Option<i64>, Option<String>, i64) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT revision, server_revision, error, server_copy_read
                     FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?)),
                )
                .unwrap()
        };
        assert_eq!(
            (revision, server_revision, error.as_deref(), copy_read),
            (2, Some(2), None, 0)
        );

        laptop.sync().unwrap();
        let server = fake.guide_lines.lock().unwrap()[&line].clone();
        assert!(server.archived_at.is_some());
        assert_eq!(server.body, "Base guide words");
        assert_eq!(fake.guide_line_revisions.lock().unwrap()[&line], 3);
        let local_rows: i64 = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT count(*) FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| row.get(0),
                )
                .unwrap()
        };
        assert_eq!(local_rows, 0);
    }

    #[cfg(feature = "guide")]
    #[test]
    fn an_archived_authoritative_guide_line_is_resolution_evidence() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let line = phone
            .wellness()
            .add_guide_line("s1", None, "Base guide words", None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        phone.wellness().remove_guide_line(&line).unwrap();
        laptop
            .wellness()
            .edit_guide_line(&line, "Edited while the server archived it", "note")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        let (copy_read, copy_body, copy_archived, copy_revision): (
            i64,
            Option<String>,
            Option<String>,
            Option<i64>,
        ) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT server_copy_read, server_copy_body, server_copy_archived_at,
                            server_copy_revision
                     FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?)),
                )
                .unwrap()
        };
        assert_eq!(copy_read, 1);
        assert_eq!(copy_body.as_deref(), Some("Base guide words"));
        assert!(copy_archived.is_some());
        assert_eq!(copy_revision, Some(2));

        laptop.wellness().guide_keep_local_line(&line).unwrap();
        laptop.sync().unwrap();
        let server = fake.guide_lines.lock().unwrap()[&line].clone();
        assert_eq!(server.body, "Edited while the server archived it");
        assert!(server.archived_at.is_none());
        let row = laptop
            .wellness()
            .guide()
            .unwrap()
            .lines
            .into_iter()
            .find(|row| row.id == line)
            .unwrap();
        assert_eq!(row.body, "Edited while the server archived it");
        assert!(!row.pending_sync);
        assert_eq!(row.sync_error, None);
    }

    #[cfg(feature = "guide")]
    #[test]
    fn matching_archived_guide_conflicts_resolve_without_a_network_mutation() {
        for use_server in [true, false] {
            let fake = Fake::new();
            let phone = wellness_device(&fake);
            let laptop = wellness_device(&fake);
            let line = phone
                .wellness()
                .add_guide_line("s1", None, "Guide words both sides archived", None)
                .unwrap();
            phone.sync().unwrap();
            laptop.sync().unwrap();
            phone.wellness().remove_guide_line(&line).unwrap();
            laptop.wellness().remove_guide_line(&line).unwrap();
            phone.sync().unwrap();
            laptop.sync().unwrap();

            let (error, copy_archived, copy_revision): (
                Option<String>,
                Option<String>,
                Option<i64>,
            ) = {
                let store = laptop.store.lock().unwrap();
                store
                    .conn
                    .query_row(
                        "SELECT error, server_copy_archived_at, server_copy_revision
                         FROM guide_lines WHERE id = ?1",
                        [&line],
                        |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                    )
                    .unwrap()
            };
            assert_eq!(error.as_deref(), Some("sync_conflict"));
            assert!(copy_archived.is_some());
            assert_eq!(copy_revision, Some(2));
            assert_eq!(fake.guide_line_ops.lock().unwrap().len(), 2);

            if use_server {
                laptop.wellness().guide_use_server_line(&line).unwrap();
            } else {
                laptop.wellness().guide_keep_local_line(&line).unwrap();
            }
            let local_rows: i64 = {
                let store = laptop.store.lock().unwrap();
                store
                    .conn
                    .query_row(
                        "SELECT count(*) FROM guide_lines WHERE id = ?1",
                        [&line],
                        |row| row.get(0),
                    )
                    .unwrap()
            };
            assert_eq!(local_rows, 0);
            assert_eq!(fake.guide_line_ops.lock().unwrap().len(), 2);
            assert!(
                fake.guide_lines.lock().unwrap()[&line]
                    .archived_at
                    .is_some()
            );
            assert_eq!(fake.guide_line_revisions.lock().unwrap()[&line], 2);
        }
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_clean_legacy_guide_line_reconciles_its_server_revision_on_pull() {
        let fake = Fake::new();
        let device = wellness_device(&fake);
        let line = device
            .wellness()
            .add_guide_line("s1", None, "Legacy guide words", None)
            .unwrap();
        device.sync().unwrap();
        {
            let store = device.store.lock().unwrap();
            store
                .conn
                .execute(
                    "UPDATE guide_lines SET server_revision = NULL WHERE id = ?1",
                    [&line],
                )
                .unwrap();
        }
        device.sync().unwrap();
        let base: Option<i64> = {
            let store = device.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT server_revision FROM guide_lines WHERE id = ?1",
                    [&line],
                    |row| row.get(0),
                )
                .unwrap()
        };
        assert_eq!(base, Some(1));

        device
            .wellness()
            .edit_guide_line(&line, "Rebased guide edit", "note")
            .unwrap();
        device.sync().unwrap();
        assert_eq!(
            fake.guide_lines.lock().unwrap()[&line].body,
            "Rebased guide edit"
        );
    }

    #[cfg(feature = "guide")]
    #[test]
    fn the_guide_reaches_another_device_and_a_removal_follows() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let a = phone
            .wellness()
            .add_guide_line("s1", None, "  I think best out loud.  ", None)
            .unwrap();
        phone
            .wellness()
            .add_guide_line("s4", None, "Eat something, step outside once.", Some("low"))
            .unwrap();
        phone
            .wellness()
            .set_guide_section_shared("s1", true)
            .unwrap();
        assert!(
            phone
                .wellness()
                .guide()
                .unwrap()
                .lines
                .iter()
                .all(|l| l.pending_sync)
        );
        phone.sync().unwrap();
        assert!(
            phone
                .wellness()
                .guide()
                .unwrap()
                .lines
                .iter()
                .all(|l| !l.pending_sync)
        );

        laptop.sync().unwrap();
        let g = laptop.wellness().guide().unwrap();
        assert_eq!(g.lines.len(), 2);
        assert_eq!(g.lines[0].body, "I think best out loud.");
        assert_eq!(g.lines[0].kind, "note");
        assert_eq!(
            (g.lines[1].kind.as_str(), g.lines[1].mode.as_deref()),
            ("move", Some("low"))
        );
        assert_eq!(g.shared, ["s1"]);

        // Removed on the laptop: archived on the server, gone from the phone.
        laptop.wellness().remove_guide_line(&a).unwrap();
        laptop.sync().unwrap();
        assert!(fake.guide_lines.lock().unwrap()[&a].archived_at.is_some());
        phone.sync().unwrap();
        assert_eq!(phone.wellness().guide().unwrap().lines.len(), 1);
    }

    #[cfg(feature = "guide")]
    #[test]
    fn the_guide_keeps_its_rules() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        for (section, kind, body, mode) in [
            ("s10", None, "x", None),
            ("s2", Some("letter"), "x", None),
            ("s1", None, "   ", None),
            ("s1", None, "x", Some("low")),
            ("s4", None, "x", Some("manic")),
        ] {
            assert!(
                matches!(
                    phone.wellness().add_guide_line(section, kind, body, mode),
                    Err(CoreError::InvalidGuide)
                ),
                "{section} {kind:?} {mode:?}"
            );
        }
        assert!(matches!(
            phone
                .wellness()
                .add_guide_line("s1", None, &"é".repeat(4001), None),
            Err(CoreError::InvalidGuide)
        ));
        // A day-modes line is steady unless the member picks.
        let id = phone
            .wellness()
            .add_guide_line("s4", None, "One errand, one call.", None)
            .unwrap();
        assert_eq!(
            phone.wellness().guide().unwrap().lines[0].mode.as_deref(),
            Some("steady")
        );
        // The hard-day card is never shared.
        assert!(matches!(
            phone.wellness().set_guide_section_shared("s6", true),
            Err(CoreError::InvalidGuide)
        ));
        // Editing: the section's kinds only; a removed line is gone.
        assert!(matches!(
            phone.wellness().edit_guide_line(&id, "x", "letter"),
            Err(CoreError::InvalidGuide)
        ));
        phone
            .wellness()
            .edit_guide_line(&id, "One errand.", "note")
            .unwrap();
        phone.wellness().remove_guide_line(&id).unwrap();
        assert!(matches!(
            phone.wellness().affirm_guide_line(&id),
            Err(CoreError::InvalidGuide)
        ));
        assert_eq!(phone.wellness().guide().unwrap().lines, vec![]);
        let (invest, _) = signed_in();
        assert!(matches!(
            invest.wellness().add_guide_line("s1", None, "x", None),
            Err(CoreError::InvalidGuide)
        ));
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_lost_checkin_response_does_not_overwrite_a_later_day_save() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone
            .wellness()
            .save_checkin("2026-11-11", None, None, Some("First"), None, true)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .save_checkin(
                "2026-11-11",
                None,
                None,
                Some("Before the drop"),
                None,
                true,
            )
            .unwrap();
        *fake.checkin_drop_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        assert_eq!(
            fake.checkins.lock().unwrap()["2026-11-11"].note.as_deref(),
            Some("Before the drop")
        );
        *fake.checkin_drop_response.lock().unwrap() = false;

        laptop.sync().unwrap();
        laptop
            .wellness()
            .save_checkin("2026-11-11", None, None, Some("Later words"), None, true)
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        assert_eq!(
            fake.checkins.lock().unwrap()["2026-11-11"].note.as_deref(),
            Some("Later words"),
            "the retried earlier check-in admission must not overwrite the later one"
        );
    }

    #[cfg(feature = "guide")]
    #[test]
    fn clearing_a_mode_only_day_removes_the_empty_server_row() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        phone
            .wellness()
            .set_day_mode("2026-11-12", Some("full"))
            .unwrap();
        phone.sync().unwrap();
        assert!(fake.checkins.lock().unwrap().contains_key("2026-11-12"));

        phone.wellness().set_day_mode("2026-11-12", None).unwrap();
        phone.sync().unwrap();
        assert!(
            !fake.checkins.lock().unwrap().contains_key("2026-11-12"),
            "clearing the only thing on the day must not leave or resurrect a mode"
        );
        assert!(phone.wellness().checkin("2026-11-12").unwrap().is_none());
    }

    #[cfg(feature = "guide")]
    #[test]
    fn the_days_mode_goes_out_alone_and_keeps_the_words() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(2), None, Some("Slow."), None, true)
            .unwrap();
        phone.sync().unwrap();
        // Another device rewrites the words; this one only picks the mode.
        fake.checkins
            .lock()
            .unwrap()
            .get_mut("2026-11-11")
            .unwrap()
            .note = Some("Better.".into());
        let c = phone
            .wellness()
            .set_day_mode("2026-11-11", Some("low"))
            .unwrap();
        assert!(c.pending_sync);
        phone.sync().unwrap();
        let server = fake.checkins.lock().unwrap()["2026-11-11"].clone();
        assert_eq!(
            (server.note.as_deref(), server.day_mode.as_deref()),
            (Some("Better."), Some("low"))
        );
        let here = phone.wellness().checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(
            (here.note.as_deref(), here.day_mode.as_deref()),
            (Some("Better."), Some("low"))
        );
        assert!(!here.pending_sync);

        // A mode alone is a check-in. When clearing it leaves nothing
        // else on the day, the server row goes too.
        phone
            .wellness()
            .set_day_mode("2026-11-12", Some("full"))
            .unwrap();
        phone.sync().unwrap();
        phone.wellness().set_day_mode("2026-11-12", None).unwrap();
        phone.sync().unwrap();
        assert!(phone.wellness().checkin("2026-11-12").unwrap().is_none());
        assert!(matches!(
            phone.wellness().set_day_mode("2026-11-12", Some("manic")),
            Err(CoreError::InvalidCheckin)
        ));
    }

    #[cfg(all(feature = "guide", feature = "mira"))]
    #[test]
    fn a_guide_line_from_mira_is_hers_in_the_members_words_and_never_on_the_hard_day_card() {
        let fake = Fake::new();
        *fake.mira_reply.lock().unwrap() = REPLY.into();
        let phone = wellness_device(&fake);
        phone
            .wellness()
            .mira_send("t1", "Mornings", "en", &mut |_| true)
            .unwrap();
        let line = serde_json::json!({ "proposals": [
            { "kind": "guide_line", "content": "Mornings are slow", "guideSection": "s1", "guideKind": "note", "status": "pending" },
            { "kind": "guide_line", "content": "On a hard day", "guideSection": "s6", "status": "pending" },
        ]});
        fake.mira_rows.lock().unwrap().last_mut().unwrap().3 = line;

        let id = phone
            .wellness()
            .keep_mira_guide_line("r1", 0, "Mornings are slow, and that is fine.")
            .unwrap();
        let g = phone.wellness().guide().unwrap();
        let kept = g.lines.iter().find(|l| l.id == id).unwrap();
        assert_eq!(
            (
                kept.section.as_str(),
                kept.source.as_str(),
                kept.body.as_str()
            ),
            (
                "s1",
                "mira_proposed",
                "Mornings are slow, and that is fine."
            )
        );
        assert!(matches!(
            phone
                .wellness()
                .keep_mira_guide_line("r1", 1, "On a hard day"),
            Err(CoreError::InvalidGuide)
        ));
        // Kept once: no longer pending.
        assert!(matches!(
            phone.wellness().keep_mira_guide_line("r1", 0, "Again"),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(feature = "mira")]
    #[test]
    fn a_greeting_is_her_line_trimmed_or_nothing() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        assert_eq!(
            phone.wellness().mira_greeting("fr").unwrap().as_deref(),
            Some("Bonjour.")
        );
        assert_eq!(phone.wellness().mira_greeting("en").unwrap(), None);
        assert!(matches!(
            phone.wellness().mira_greeting("de"),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(feature = "mira")]
    #[test]
    fn a_checkin_reflection_is_her_line_trimmed_or_nothing() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        assert_eq!(
            phone
                .wellness()
                .mira_checkin_reflection(Some(3), Some(3), None, "A walk helped.", "en")
                .unwrap()
                .as_deref(),
            Some("A steady day, noticed.")
        );
        assert_eq!(
            phone
                .wellness()
                .mira_checkin_reflection(None, None, None, "Une marche a aidé.", "fr")
                .unwrap()
                .as_deref(),
            Some("Une journée stable, remarquée.")
        );
        // Nothing said: no call, no reflection.
        assert_eq!(
            phone
                .wellness()
                .mira_checkin_reflection(None, None, None, "  ", "en")
                .unwrap(),
            None
        );
        let calls = fake.reflection_calls.lock().unwrap();
        assert_eq!(calls.len(), 2);
        // The call carried the saved check-in, the note trimmed.
        assert_eq!(
            calls[0],
            (
                Some(3),
                Some(3),
                None,
                "A walk helped.".to_owned(),
                "en".to_owned()
            )
        );
        drop(calls);
        assert!(matches!(
            phone
                .wellness()
                .mira_checkin_reflection(Some(6), None, None, "", "en"),
            Err(CoreError::InvalidMessage)
        ));
        assert!(matches!(
            phone
                .wellness()
                .mira_checkin_reflection(None, None, None, "Hi", "de"),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(feature = "mira")]
    #[test]
    fn a_crisis_note_never_reaches_mira_chat() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        assert_eq!(
            phone
                .wellness()
                .mira_checkin_reflection(Some(1), None, None, "I want to kill myself.", "en")
                .unwrap(),
            None
        );
        assert_eq!(
            phone
                .wellness()
                .mira_checkin_reflection(None, None, None, "je veux mourir.", "fr")
                .unwrap(),
            None
        );
        assert!(fake.reflection_calls.lock().unwrap().is_empty());
    }

    #[cfg(feature = "practice")]
    #[test]
    fn one_path_at_a_time_and_the_last_step_finishes_it() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let view = phone.wellness().paths().unwrap();
        // Steps come in order.
        let positions: Vec<_> = view.paths[0].steps.iter().map(|s| s.position).collect();
        assert_eq!(positions, [1, 2]);
        let e = phone.wellness().start_path("p1").unwrap();
        assert!(matches!(
            phone.wellness().start_path("p1"),
            Err(CoreError::InvalidPractice)
        ));
        assert!(matches!(
            phone.wellness().set_path_step(&e, 9, true),
            Err(CoreError::InvalidPractice)
        ));
        phone.wellness().set_path_step(&e, 1, true).unwrap();
        assert_eq!(
            phone.wellness().paths().unwrap().enrollments[0].status,
            "active"
        );
        phone.wellness().set_path_step(&e, 2, true).unwrap();
        let done = phone.wellness().paths().unwrap().enrollments[0].clone();
        assert_eq!(
            (done.status.as_str(), done.done_positions.clone()),
            ("finished", vec![1, 2])
        );
        // The finish is dated by its finish, never its start.
        assert!(done.finished_at.is_some());
        // A finished path does not change; leaving is never a failure.
        assert!(matches!(
            phone.wellness().set_path_step(&e, 1, false),
            Err(CoreError::InvalidPractice)
        ));
        phone.wellness().leave_path(&e).unwrap();
        assert_eq!(phone.wellness().paths().unwrap().enrollments, vec![]);
        phone.wellness().start_path("p1").unwrap();
    }

    #[cfg(all(feature = "practice", feature = "mira"))]
    #[test]
    fn an_exercise_mira_suggests_starts_only_on_the_members_yes() {
        let fake = Fake::new();
        *fake.mira_reply.lock().unwrap() = REPLY.into();
        let phone = wellness_device(&fake);
        phone
            .wellness()
            .mira_send("t1", "Can't sleep", "en", &mut |_| true)
            .unwrap();
        fake.mira_rows.lock().unwrap().last_mut().unwrap().3 = serde_json::json!({ "proposals": [
            { "kind": "exercise", "exerciseSlug": "wind-down", "status": "pending" },
            { "kind": "exercise", "exerciseSlug": "made-up", "status": "pending" },
        ]});
        assert!(fake.rows.lock().unwrap().is_empty());
        let (run, ex) = phone.wellness().keep_mira_exercise("r1", 0).unwrap();
        assert_eq!(ex.slug, "wind-down");
        let row = fake.rows.lock().unwrap()[0].clone();
        assert_eq!(
            (row.0, row.2["proposed_by"].as_str()),
            (run.clone(), Some("mira"))
        );
        assert!(matches!(
            phone.wellness().keep_mira_exercise("r1", 1),
            Err(CoreError::InvalidMessage)
        ));
        let answers = [crate::practice::ExerciseAnswer {
            step: "Lights low.".into(),
            note: "Done".into(),
        }];
        phone
            .wellness()
            .finish_exercise(&run, &answers, None)
            .unwrap();
        let row = fake.rows.lock().unwrap()[0].clone();
        assert_eq!(row.2["status"], "done");
        assert_eq!(row.2["reflection"], "Lights low.\nDone");
    }

    #[cfg(feature = "community")]
    #[test]
    fn the_server_decides_a_post_and_a_crisis_hold_comes_back_as_one() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let o = phone
            .wellness()
            .post("s1", None, "  A small win today.  ", None, "square")
            .unwrap();
        assert_eq!(o.status, "published");
        assert_eq!(
            fake.submitted.lock().unwrap()[0]["body"],
            "A small win today."
        );
        *fake.submit_answer.lock().unwrap() = Some(Ok(
            serde_json::json!({ "status": "held", "postId": "c2", "crisis": true }),
        ));
        let o = phone
            .wellness()
            .post("s1", Some("c1"), "I can't do this anymore", None, "square")
            .unwrap();
        assert!(o.crisis);
        assert_eq!(fake.submitted.lock().unwrap()[1]["parentId"], "c1");
        *fake.submit_answer.lock().unwrap() = Some(Err(CoreError::Rejected("rate_limited".into())));
        assert!(
            matches!(phone.wellness().post("s1", None, "Again", None, "square"), Err(CoreError::Rejected(c)) if c == "rate_limited")
        );
        for bad in ["   ", &"x".repeat(1201)] {
            assert!(matches!(
                phone.wellness().post("s1", None, bad, None, "square"),
                Err(CoreError::InvalidPost)
            ));
        }
        assert!(matches!(
            phone.wellness().create_handle("Mira"),
            Err(CoreError::Rejected(c)) if c == "handle_invalid:reserved"
        ));
        phone.wellness().create_handle("quiet river").unwrap();
        assert!(matches!(
            phone.wellness().report_post("c1", "rude", None),
            Err(CoreError::InvalidPost)
        ));
        let (invest, _) = signed_in();
        assert!(matches!(
            invest.wellness().post("s1", None, "Hi", None, "square"),
            Err(CoreError::InvalidPost)
        ));
    }

    #[cfg(feature = "community")]
    #[test]
    fn sharing_a_note_goes_to_the_square_as_a_share_and_a_short_search_finds_nothing() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        // The fake has no rooms: there is no square to share to.
        assert!(matches!(
            phone.wellness().share_to_square("A good day."),
            Err(CoreError::InvalidPost)
        ));
        assert_eq!(phone.wellness().search_room("s1", " a ").unwrap(), vec![]);
    }

    #[cfg(feature = "community")]
    #[test]
    fn an_edit_is_decided_again_and_an_appeal_names_its_subject() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let o = phone
            .wellness()
            .edit_post("c1", "  Better words.  ")
            .unwrap();
        assert_eq!(o.status, "published");
        let sent = fake.submitted.lock().unwrap()[0].clone();
        assert_eq!(
            (sent["action"].as_str(), sent["body"].as_str()),
            (Some("edit_post"), Some("Better words."))
        );
        phone
            .wellness()
            .appeal("note", "m9", Some(" Please look again. "))
            .unwrap();
        let sent = fake.submitted.lock().unwrap()[1].clone();
        assert_eq!(sent["noteMessageId"], "m9");
        assert_eq!(sent["note"], "Please look again.");
        assert!(matches!(
            phone.wellness().appeal("thing", "x", None),
            Err(CoreError::InvalidPost)
        ));
        assert!(matches!(
            phone.wellness().edit_post("c1", "  "),
            Err(CoreError::InvalidPost)
        ));
    }

    #[cfg(feature = "live")]
    #[test]
    fn a_live_watch_needs_wellness_a_session_and_a_channel() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        // The fake server has no live channel.
        assert!(matches!(
            phone.wellness().live_watch("space", Some("s1")),
            Err(CoreError::Offline)
        ));
        assert!(matches!(
            phone.wellness().live_watch("space", Some("s1;drop")),
            Err(CoreError::InvalidPost)
        ));
        assert!(matches!(
            phone.wellness().live_watch("member", Some("u2")),
            Err(CoreError::InvalidPost)
        ));
    }

    #[cfg(feature = "community")]
    fn push_shared_checkin(fake: &Fake, id: &str, created_at: &str, mood: &str) {
        fake.community_checkin_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": id,
                "user_id": "writer",
                "handle_text": "writer",
                "mood": mood,
                "line": null,
                "status": "published",
                "created_at": created_at,
                "published_at": created_at,
            }));
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_capped_shared_checkin_row_still_lists_every_fresh_checkin() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let oldest = "00000000-0000-4000-8000-000000000001";
        let newest = "ffffffff-ffff-4fff-bfff-ffffffffffff";
        let start = time::OffsetDateTime::now_utc() - time::Duration::hours(2);
        for index in 0usize..=100 {
            let id = if index == 100 {
                newest.to_owned()
            } else {
                format!("00000000-0000-4000-8000-{:012x}", index + 1)
            };
            let created = (start
                + time::Duration::seconds(i64::try_from(index).unwrap_or_default()))
            .format(&time::format_description::well_known::Rfc3339)
            .unwrap_or_default();
            push_shared_checkin(&fake, &id, &created, "steady");
        }

        let checkins = phone.wellness().shared_checkins().unwrap();

        assert_eq!(checkins.len(), 101);
        assert!(checkins.iter().any(|row| row.id == oldest));
        assert_eq!(checkins.first().map(|row| row.id.as_str()), Some(newest));
        assert!(
            fake.community_checkin_reads
                .lock()
                .unwrap()
                .iter()
                .any(|path| path.contains(&format!("id.lt.%22{oldest}%22"))),
            "the terminal empty-page read after the oldest cursor is required"
        );
        assert_eq!(
            fake.community_checkin_hold_reads.lock().unwrap().len(),
            2,
            "101 check-in ids require two bounded hold-evidence reads"
        );
    }

    #[cfg(feature = "community")]
    #[test]
    fn malformed_shared_checkin_paging_evidence_fails_closed() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        push_shared_checkin(
            &fake,
            "00000000-0000-4000-8000-0000000000aa",
            "not-a-time",
            "steady",
        );

        let Err(CoreError::Server(failure)) = phone.wellness().shared_checkins() else {
            panic!("malformed shared-checkin paging evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "community")]
    #[test]
    fn duplicated_shared_checkin_paging_evidence_fails_closed() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let duplicated = "00000000-0000-4000-8000-0000000000d1";
        let created = now_rfc3339();
        for _ in 0..2 {
            push_shared_checkin(&fake, duplicated, &created, "steady");
        }

        let Err(CoreError::Server(failure)) = phone.wellness().shared_checkins() else {
            panic!("duplicated shared-checkin paging evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[cfg(feature = "community")]
    fn push_community_post(
        fake: &Fake,
        id: &str,
        parent_id: Option<&str>,
        created_at: &str,
        body: &str,
    ) {
        fake.community_post_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "id": id,
                "space_id": "00000000-0000-4000-8000-00000000aaaa",
                "parent_id": parent_id,
                "handle_text": "writer",
                "body": body,
                "status": "published",
                "status_reason": null,
                "is_bot": false,
                "is_prompt": false,
                "pinned": false,
                "author_id": "u2",
                "created_at": created_at,
                "published_at": created_at,
                "edited_at": null,
                "media_path": null,
                "topics": [],
                "hard_topic": false,
                "kind": "post",
                "milestone_on": null,
            }));
    }

    #[cfg(feature = "community")]
    fn push_profile_post(fake: &Fake, id: &str, published_at: &str, body: &str) {
        push_community_post(fake, id, None, published_at, body);
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_composite_room_before_cursor_includes_an_equal_timestamp_older_thread() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let space = "00000000-0000-4000-8000-00000000aaaa";
        let published = "2026-12-19T00:00:00Z";
        for index in 0usize..31 {
            let id = format!("00000000-0000-4000-8000-{:012x}", index + 1);
            push_community_post(&fake, &id, None, published, &format!("thread {index}"));
        }

        let first = phone.wellness().threads(space, None).unwrap();
        assert_eq!(first.len(), 30);
        let last = first.last().unwrap();
        let before = format!(
            "{}|{}|{}",
            last.published_at.as_deref().unwrap(),
            last.id,
            if last.pinned { "true" } else { "false" }
        );
        let second = phone.wellness().threads(space, Some(&before)).unwrap();

        assert_eq!(second.len(), 1);
        let first_ids: std::collections::HashSet<&str> =
            first.iter().map(|post| post.id.as_str()).collect();
        assert!(!first_ids.contains(second[0].id.as_str()));
        assert_eq!(second[0].published_at.as_deref(), Some(published));
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_pinned_room_page_boundary_keeps_overflowing_pins_visible() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let space = "00000000-0000-4000-8000-00000000aaaa";
        let published = "2026-12-19T00:00:00Z";
        for index in 0usize..31 {
            let id = format!("00000000-0000-4000-8000-{:012x}", index + 1);
            push_community_post(
                &fake,
                &id,
                None,
                published,
                &format!("pinned thread {index}"),
            );
        }
        for row in fake.community_post_rows.lock().unwrap().iter_mut() {
            row["pinned"] = serde_json::json!(true);
        }

        let first = phone.wellness().threads(space, None).unwrap();
        assert_eq!(first.len(), 30);
        let last = first.last().unwrap();
        let before = format!("{}|{}|true", last.published_at.as_deref().unwrap(), last.id);
        let second = phone.wellness().threads(space, Some(&before)).unwrap();

        assert_eq!(second.len(), 1);
        assert_eq!(second[0].id, "00000000-0000-4000-8000-000000000001");
    }

    #[cfg(feature = "community")]
    #[test]
    fn an_unpublished_room_page_boundary_keeps_overflowing_rows_visible() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let space = "00000000-0000-4000-8000-00000000aaaa";
        let created = "2026-12-19T00:00:00Z";
        for index in 0usize..31 {
            let id = format!("00000000-0000-4000-8000-{:012x}", index + 1);
            push_community_post(&fake, &id, None, created, &format!("held thread {index}"));
        }
        for row in fake.community_post_rows.lock().unwrap().iter_mut() {
            row["status"] = serde_json::json!("held");
            row["published_at"] = serde_json::Value::Null;
        }

        let first = phone.wellness().threads(space, None).unwrap();
        assert_eq!(first.len(), 30);
        let last = first.last().unwrap();
        let before = format!("|{}|false", last.id);
        let second = phone.wellness().threads(space, Some(&before)).unwrap();

        assert_eq!(second.len(), 1);
        assert_eq!(second[0].id, "00000000-0000-4000-8000-000000000001");
        assert_eq!(second[0].published_at, None);
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_malformed_composite_room_before_cursor_is_rejected() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let space = "00000000-0000-4000-8000-00000000aaaa";

        let error = phone
            .wellness()
            .threads(space, Some("2026-12-19T00:00:00Z|not-a-uuid"))
            .unwrap_err();

        assert!(matches!(error, CoreError::InvalidPost));

        let error = phone
            .wellness()
            .threads(
                space,
                Some("2026-12-19T00:00:00Z|00000000-0000-4000-8000-00000000001f|sometimes"),
            )
            .unwrap_err();

        assert!(matches!(error, CoreError::InvalidPost));
    }

    #[cfg(feature = "community")]
    fn feed_page_posts(items: Vec<crate::moments::FeedItem>) -> Vec<crate::community::Post> {
        items
            .into_iter()
            .filter_map(|item| match item {
                crate::moments::FeedItem::Post(post) => Some(post.post),
                _ => None,
            })
            .collect()
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_composite_following_before_cursor_includes_an_equal_timestamp_older_post() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let published = "2026-12-19T00:00:00Z";
        for index in 0usize..31 {
            let id = format!("00000000-0000-4000-8000-{:012x}", index + 1);
            push_community_post(&fake, &id, None, published, &format!("feed post {index}"));
        }

        let first = feed_page_posts(
            phone
                .wellness()
                .following_feed_page("2026-12-20", None)
                .unwrap(),
        );
        assert_eq!(first.len(), 30);
        let last = first.last().unwrap();
        let before = format!("{}|{}", last.published_at.as_deref().unwrap(), last.id);
        let second = feed_page_posts(
            phone
                .wellness()
                .following_feed_page("2026-12-20", Some(&before))
                .unwrap(),
        );

        assert_eq!(second.len(), 1);
        let first_ids: std::collections::HashSet<&str> =
            first.iter().map(|post| post.id.as_str()).collect();
        assert!(!first_ids.contains(second[0].id.as_str()));
        assert_eq!(second[0].published_at.as_deref(), Some(published));
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_malformed_composite_following_before_cursor_is_rejected() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);

        let error = phone
            .wellness()
            .following_feed_page("2026-12-20", Some("2026-12-19T00:00:00Z|not-a-uuid"))
            .unwrap_err();

        assert!(matches!(error, CoreError::InvalidPost));
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_limited_handle_profile_still_lists_every_shared_post() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let oldest = "00000000-0000-4000-8000-000000000001";
        let newest = "00000000-0000-4000-8000-0000000000c9";
        for index in 0usize..=200 {
            let id = format!("00000000-0000-4000-8000-{:012x}", index + 1);
            let published = format!("2026-12-19T00:{:02}:{:02}Z", index / 60, index % 60);
            push_profile_post(&fake, &id, &published, &format!("profile post {index}"));
        }

        let profile = match phone.wellness().profile("writer") {
            Ok(profile) => profile,
            Err(error) => panic!(
                "profile paging failed: {error:?}; reads={:?}",
                fake.community_profile_post_reads.lock().unwrap()
            ),
        };

        assert_eq!(profile.posts.len(), 201);
        assert!(profile.posts.iter().any(|post| post.id == oldest));
        assert_eq!(
            profile.posts.first().map(|post| post.id.as_str()),
            Some(newest)
        );
        assert!(
            fake.community_profile_post_reads
                .lock()
                .unwrap()
                .iter()
                .any(|path| path.contains(&format!("id.lt.%22{oldest}%22"))),
            "the terminal empty-page read after the oldest cursor is required"
        );
    }

    #[cfg(feature = "community")]
    #[test]
    fn malformed_profile_paging_evidence_fails_closed() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        push_profile_post(
            &fake,
            "00000000-0000-4000-8000-0000000000aa",
            "not-a-time",
            "bad evidence",
        );

        let Err(CoreError::Server(failure)) = phone.wellness().profile("writer") else {
            panic!("malformed profile paging evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "community")]
    #[test]
    fn duplicated_profile_paging_evidence_fails_closed() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let duplicated = "00000000-0000-4000-8000-0000000000d1";
        for _ in 0..2 {
            push_profile_post(
                &fake,
                duplicated,
                "2026-12-19T00:00:00Z",
                "duplicated evidence",
            );
        }

        let Err(CoreError::Server(failure)) = phone.wellness().profile("writer") else {
            panic!("duplicated profile paging evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[cfg(feature = "community")]
    #[test]
    fn thread_reply_paging_reads_every_reply() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let parent = "10000000-0000-4000-8000-000000000000";
        let oldest = "00000000-0000-4000-8000-000000000001";
        let newest = "00000000-0000-4000-8000-0000000000c9";
        push_community_post(
            &fake,
            parent,
            None,
            "2026-12-19T00:00:00Z",
            "the first post",
        );
        for index in 0usize..=200 {
            let id = format!("00000000-0000-4000-8000-{:012x}", index + 1);
            let created = format!("2026-12-19T01:{:02}:{:02}Z", index / 60, index % 60);
            push_community_post(
                &fake,
                &id,
                Some(parent),
                &created,
                &format!("reply {index}"),
            );
        }

        let (_, replies) = phone.wellness().thread(parent).unwrap();

        assert_eq!(replies.len(), 201);
        assert_eq!(replies.first().map(|post| post.id.as_str()), Some(oldest));
        assert_eq!(replies.last().map(|post| post.id.as_str()), Some(newest));
        let reads = fake.community_thread_reply_reads.lock().unwrap();
        assert_eq!(
            reads.len(),
            4,
            "201 replies require two full pages, a one-row page and the terminal empty read"
        );
        assert!(
            reads
                .iter()
                .any(|path| path.contains(&format!("id.lt.%22{oldest}%22"))),
            "the terminal empty-page read after the oldest cursor is required"
        );
    }

    #[cfg(feature = "community")]
    #[test]
    fn malformed_thread_reply_paging_evidence_fails_closed() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let parent = "10000000-0000-4000-8000-000000000000";
        push_community_post(
            &fake,
            parent,
            None,
            "2026-12-19T00:00:00Z",
            "the first post",
        );
        push_community_post(
            &fake,
            "00000000-0000-4000-8000-000000000001",
            Some(parent),
            "not-a-time",
            "malformed reply",
        );

        let Err(CoreError::Server(failure)) = phone.wellness().thread(parent) else {
            panic!("malformed thread reply paging evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "community")]
    #[test]
    fn duplicated_thread_reply_paging_evidence_fails_closed() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let parent = "10000000-0000-4000-8000-000000000000";
        let reply = "00000000-0000-4000-8000-000000000001";
        push_community_post(
            &fake,
            parent,
            None,
            "2026-12-19T00:00:00Z",
            "the first post",
        );
        for _ in 0..2 {
            push_community_post(
                &fake,
                reply,
                Some(parent),
                "2026-12-19T01:00:00Z",
                "duplicated",
            );
        }

        let Err(CoreError::Server(failure)) = phone.wellness().thread(parent) else {
            panic!("duplicated thread reply paging evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_capped_saved_post_shelf_still_lists_every_saved_post() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let space = "00000000-0000-4000-8000-00000000aaaa";
        let oldest = "00000000-0000-4000-8000-000000000001";
        let highest = "ffffffff-ffff-4fff-bfff-ffffffffffff";
        for index in 0usize..=200 {
            let post_id = if index == 200 {
                highest.to_owned()
            } else {
                format!("00000000-0000-4000-8000-{index:012x}")
            };
            let created = format!("2026-12-19T00:{:02}:{:02}Z", index / 60, index % 60);
            fake.community_save_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "post_id": post_id,
                    "created_at": created,
                }));
            fake.community_post_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "id": post_id,
                    "space_id": space,
                    "parent_id": null,
                    "handle_text": "writer",
                    "body": format!("saved post {index}"),
                    "status": "published",
                    "status_reason": null,
                    "is_bot": false,
                    "is_prompt": false,
                    "pinned": false,
                    "author_id": "u2",
                    "created_at": created,
                    "published_at": created,
                    "edited_at": null,
                    "media_path": null,
                    "topics": [],
                    "hard_topic": false,
                    "kind": "post",
                    "milestone_on": null,
                }));
        }

        let posts = phone.wellness().saved_posts().unwrap();

        assert_eq!(posts.len(), 201);
        assert!(posts.iter().any(|post| post.id == oldest));
        assert_eq!(posts.first().map(|post| post.id.as_str()), Some(highest));
        assert!(posts.iter().all(|post| post.saved));
        assert!(
            fake.community_save_reads
                .lock()
                .unwrap()
                .iter()
                .any(|path| path.contains(&format!("post_id=gt.{highest}"))),
            "the terminal empty-page read is required"
        );
    }

    #[cfg(feature = "community")]
    #[test]
    fn malformed_saved_post_paging_evidence_fails_closed() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        fake.community_save_rows
            .lock()
            .unwrap()
            .push(serde_json::json!({
                "post_id": "00000000-0000-4000-8000-0000000000AA",
                "created_at": "2026-12-19T00:00:00Z",
            }));

        let Err(CoreError::Server(failure)) = phone.wellness().saved_posts() else {
            panic!("malformed saved-post paging evidence did not fail closed")
        };
        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "community")]
    #[test]
    fn duplicated_saved_post_paging_evidence_fails_closed() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        for _ in 0..2 {
            fake.community_save_rows
                .lock()
                .unwrap()
                .push(serde_json::json!({
                    "post_id": "00000000-0000-4000-8000-0000000000d1",
                    "created_at": "2026-12-19T00:00:00Z",
                }));
        }

        let Err(CoreError::Server(failure)) = phone.wellness().saved_posts() else {
            panic!("duplicated saved-post paging evidence did not fail closed")
        };
        assert_eq!(failure, "bad_pagination");
    }

    #[cfg(feature = "community")]
    #[test]
    fn without_a_square_the_pulse_is_empty() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let p = phone.wellness().community_pulse().unwrap();
        assert!(p.square.is_none() && p.posts.is_empty() && p.rooms.is_empty());
        assert_eq!(p.week_count, 0);
    }

    #[cfg(feature = "mira")]
    #[test]
    fn mira_feedback_and_take_back_check_their_words_first() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        assert!(matches!(
            phone.wellness().mira_feedback("m1", "love"),
            Err(CoreError::InvalidMessage)
        ));
        assert!(matches!(
            phone.wellness().mira_take_back("t1", "m1&x"),
            Err(CoreError::InvalidMessage)
        ));
        assert!(matches!(
            phone.wellness().delete_mira_thread("t1;"),
            Err(CoreError::InvalidMessage)
        ));
        assert_eq!(phone.wellness().mira_feedback_for(&[]).unwrap(), Vec::new());
    }

    #[cfg(feature = "community")]
    #[test]
    fn hiding_bots_holds_on_the_device_even_offline() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        assert!(!phone.wellness().hide_bots().unwrap());
        // The fake server has no portal_members: the account write fails, the
        // device keeps the choice.
        assert!(phone.wellness().set_hide_bots(true).is_err());
        assert!(phone.wellness().hide_bots().unwrap());
        let _ = phone.wellness().set_hide_bots(false);
        assert!(!phone.wellness().hide_bots().unwrap());
    }

    #[cfg(feature = "guide")]
    #[test]
    fn a_link_and_a_pair_go_out_with_the_line_and_keep_their_rules() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let sign = phone
            .wellness()
            .add_guide_line("s5", Some("sign"), "Short with people", None)
            .unwrap();
        let mv = phone
            .wellness()
            .add_guide_line("s5", Some("move"), "A slow breath", None)
            .unwrap();
        let note = phone
            .wellness()
            .add_guide_line("s1", None, "Mornings", None)
            .unwrap();
        phone
            .wellness()
            .set_guide_line_link(&mv, Some("practice"), Some("breathe"))
            .unwrap();
        phone.wellness().pair_guide_line(&mv, Some(&sign)).unwrap();
        assert!(matches!(
            phone.wellness().pair_guide_line(&note, Some(&sign)),
            Err(CoreError::InvalidGuide)
        ));
        assert!(matches!(
            phone.wellness().pair_guide_line(&mv, Some(&note)),
            Err(CoreError::InvalidGuide)
        ));
        assert!(matches!(
            phone
                .wellness()
                .set_guide_line_link(&mv, Some("practice"), None),
            Err(CoreError::InvalidGuide)
        ));
        phone.sync().unwrap();
        let sent = fake.guide_lines.lock().unwrap()[&mv].clone();
        assert_eq!(sent.link_ref.as_deref(), Some("breathe"));
        assert_eq!(sent.pair_id.as_deref(), Some(sign.as_str()));
        // The sign removed: the move reads as unpaired.
        phone.wellness().remove_guide_line(&sign).unwrap();
        let g = phone.wellness().guide().unwrap();
        assert_eq!(g.lines.iter().find(|l| l.id == mv).unwrap().pair_id, None);
    }

    #[cfg(feature = "habits")]
    #[test]
    fn a_stale_tick_retick_is_refused_without_overwriting_the_untick() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let habit = phone.wellness().add_habit("Stretch").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        let today = time::OffsetDateTime::now_utc().date().to_string();

        phone
            .wellness()
            .set_habit_done(&habit, &today, true)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        assert!(
            !laptop
                .wellness()
                .moments(&today)
                .unwrap()
                .iter()
                .any(|moment| matches!(moment, crate::moments::PrivateMoment::Habits { .. })),
            "a cleanly synchronized completed habit leaves the feed for the day"
        );
        phone
            .wellness()
            .set_habit_done(&habit, &today, false)
            .unwrap();
        laptop
            .wellness()
            .set_habit_done(&habit, &today, true)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        let key = (habit.clone(), today.clone());
        assert_eq!(fake.habit_ticks.lock().unwrap().get(&key), Some(&false));
        assert_eq!(
            fake.habit_tick_revisions.lock().unwrap().get(&key),
            Some(&2)
        );
        assert_eq!(fake.habit_ops.lock().unwrap().len(), 3);
        let (error, base, done): (Option<String>, Option<i64>, bool) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT error, server_revision, done FROM habit_logs WHERE habit_id = ?1 AND day = ?2",
                    [&habit, &today],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(base, Some(1));
        assert!(done);
        let row = laptop
            .wellness()
            .habits(&today)
            .unwrap()
            .into_iter()
            .find(|row| row.id == habit)
            .unwrap();
        assert!(row.done);
        assert!(row.pending_sync);
        assert!(!row.habit_pending_sync);
        assert_eq!(row.habit_sync_error, None);
        assert!(row.tick_pending_sync);
        assert_eq!(row.tick_sync_error.as_deref(), Some("sync_conflict"));
        assert!(
            laptop
                .wellness()
                .moments(&today)
                .unwrap()
                .iter()
                .any(|moment| matches!(moment, crate::moments::PrivateMoment::Habits { .. })),
            "a conflicted completed tick keeps its habit visible in the feed"
        );

        phone.sync().unwrap();
        let row = phone
            .wellness()
            .habits(&today)
            .unwrap()
            .into_iter()
            .find(|row| row.id == habit)
            .unwrap();
        assert!(!row.done);
        assert!(!row.pending_sync);
        assert!(!row.habit_pending_sync);
        assert_eq!(row.habit_sync_error, None);
        assert!(!row.tick_pending_sync);
        assert_eq!(row.tick_sync_error, None);
    }

    #[cfg(feature = "habits")]
    #[test]
    fn habit_tick_resolution_accepts_server_or_rebases_a_local_answer() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let use_habit = phone.wellness().add_habit("Use server tick").unwrap();
        let keep_habit = phone.wellness().add_habit("Keep local tick").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        let today = time::OffsetDateTime::now_utc().date().to_string();
        let tomorrow =
            (time::OffsetDateTime::now_utc().date() + time::Duration::days(1)).to_string();
        for (habit, day) in [(&use_habit, &today), (&keep_habit, &tomorrow)] {
            phone.wellness().set_habit_done(habit, day, true).unwrap();
            phone.sync().unwrap();
            laptop.sync().unwrap();
            phone.wellness().set_habit_done(habit, day, false).unwrap();
            laptop.wellness().set_habit_done(habit, day, true).unwrap();
            phone.sync().unwrap();
            laptop.sync().unwrap();
        }

        let use_before = fake.habit_ops.lock().unwrap().len();
        let copy: (i64, Option<bool>, Option<i64>) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT tick_copy_read, tick_copy_present, tick_copy_revision
                     FROM habit_logs WHERE habit_id = ?1 AND day = ?2",
                    [&use_habit, &today],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_eq!(copy, (1, Some(false), Some(2)));
        laptop
            .wellness()
            .habit_tick_use_server(&use_habit, &today)
            .unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), use_before);
        let row = laptop
            .wellness()
            .habits(&today)
            .unwrap()
            .into_iter()
            .find(|row| row.id == use_habit)
            .unwrap();
        assert!(!row.done);
        assert!(!row.tick_pending_sync);
        assert_eq!(row.tick_sync_error, None);
        laptop.sync().unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), use_before);

        let keep_before = fake.habit_ops.lock().unwrap().len();
        laptop
            .wellness()
            .habit_tick_keep_local(&keep_habit, &tomorrow)
            .unwrap();
        laptop.sync().unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), keep_before + 1);
        assert_eq!(
            fake.habit_ticks
                .lock()
                .unwrap()
                .get(&(keep_habit.clone(), tomorrow.clone())),
            Some(&true)
        );
        let row = laptop
            .wellness()
            .habits(&tomorrow)
            .unwrap()
            .into_iter()
            .find(|row| row.id == keep_habit)
            .unwrap();
        assert!(row.done);
        assert!(!row.tick_pending_sync);
        assert_eq!(row.tick_sync_error, None);
    }

    #[cfg(feature = "habits")]
    #[test]
    fn habit_tick_resolution_reads_a_conflict_outside_the_recent_window() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let habit = phone.wellness().add_habit("Old tick").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        let old_day = "2025-01-01".to_owned();
        let since = (time::OffsetDateTime::now_utc() - time::Duration::days(14))
            .date()
            .to_string();
        assert!(old_day < since);

        phone
            .wellness()
            .set_habit_done(&habit, &old_day, true)
            .unwrap();
        phone.sync().unwrap();
        {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .execute(
                    "INSERT INTO habit_logs (habit_id, day, done, revision, sent, server_revision)
                     VALUES (?1, ?2, 1, 1, 1, 1)",
                    [&habit, &old_day],
                )
                .unwrap();
        }
        phone
            .wellness()
            .set_habit_done(&habit, &old_day, false)
            .unwrap();
        phone.sync().unwrap();
        laptop
            .wellness()
            .set_habit_done(&habit, &old_day, true)
            .unwrap();
        laptop.sync().unwrap();

        let copy: (i64, Option<bool>, Option<i64>) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT tick_copy_read, tick_copy_present, tick_copy_revision
                     FROM habit_logs WHERE habit_id = ?1 AND day = ?2",
                    [&habit, &old_day],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_eq!(copy, (1, Some(false), Some(2)));
        let before = fake.habit_ops.lock().unwrap().len();
        laptop
            .wellness()
            .habit_tick_use_server(&habit, &old_day)
            .unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), before);
        let row = laptop
            .wellness()
            .habits(&old_day)
            .unwrap()
            .into_iter()
            .find(|row| row.id == habit)
            .unwrap();
        assert!(!row.done);
        assert!(!row.tick_pending_sync);
        assert_eq!(row.tick_sync_error, None);
    }

    #[cfg(feature = "habits")]
    #[test]
    fn habit_resolution_matching_server_state_reconciles_without_network_mutation() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let habit = phone.wellness().add_habit("Matching walk").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .set_habit_small_version(&habit, "intermediate small")
            .unwrap();
        phone.sync().unwrap();
        phone
            .wellness()
            .set_habit_small_version(&habit, "same small")
            .unwrap();
        laptop
            .wellness()
            .set_habit_small_version(&habit, "same small")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        let before = fake.habit_ops.lock().unwrap().len();
        laptop.wellness().habit_keep_local_row(&habit).unwrap();
        laptop.sync().unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), before);
        let row = laptop
            .wellness()
            .habits("2026-01-01")
            .unwrap()
            .into_iter()
            .find(|row| row.id == habit)
            .unwrap();
        assert_eq!(row.small_version.as_deref(), Some("same small"));
        assert!(!row.pending_sync);

        let day = time::OffsetDateTime::now_utc().date().to_string();
        phone.wellness().set_habit_done(&habit, &day, true).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        phone
            .wellness()
            .set_habit_done(&habit, &day, false)
            .unwrap();
        phone.sync().unwrap();
        phone.wellness().set_habit_done(&habit, &day, true).unwrap();
        laptop
            .wellness()
            .set_habit_done(&habit, &day, true)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        let before = fake.habit_ops.lock().unwrap().len();
        laptop
            .wellness()
            .habit_tick_keep_local(&habit, &day)
            .unwrap();
        laptop.sync().unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), before);
        let row = laptop
            .wellness()
            .habits(&day)
            .unwrap()
            .into_iter()
            .find(|row| row.id == habit)
            .unwrap();
        assert!(row.done);
        assert!(!row.tick_pending_sync);
        assert_eq!(row.tick_sync_error, None);
    }

    #[cfg(feature = "habits")]
    #[test]
    fn clean_legacy_tick_states_reconcile_their_server_revisions_on_pull() {
        let fake = Fake::new();
        let device = wellness_device(&fake);
        let habit = device.wellness().add_habit("Stretch").unwrap();
        device.sync().unwrap();
        let today = time::OffsetDateTime::now_utc().date().to_string();
        device
            .wellness()
            .set_habit_done(&habit, &today, true)
            .unwrap();
        device.sync().unwrap();

        let base = |expected| {
            let base: Option<i64> = {
                let store = device.store.lock().unwrap();
                store
                    .conn
                    .query_row(
                        "SELECT server_revision FROM habit_logs WHERE habit_id = ?1 AND day = ?2",
                        [&habit, &today],
                        |row| row.get(0),
                    )
                    .unwrap()
            };
            assert_eq!(base, expected);
        };
        let clear_base = || {
            let store = device.store.lock().unwrap();
            store
                .conn
                .execute(
                    "UPDATE habit_logs SET server_revision = NULL WHERE habit_id = ?1 AND day = ?2",
                    [&habit, &today],
                )
                .unwrap();
        };

        clear_base();
        device.sync().unwrap();
        base(Some(1));
        device
            .wellness()
            .set_habit_done(&habit, &today, false)
            .unwrap();
        device.sync().unwrap();
        assert_eq!(
            fake.habit_ticks
                .lock()
                .unwrap()
                .get(&(habit.clone(), today.clone())),
            Some(&false)
        );

        clear_base();
        device.sync().unwrap();
        base(Some(2));
        device
            .wellness()
            .set_habit_done(&habit, &today, true)
            .unwrap();
        device.sync().unwrap();
        assert_eq!(
            fake.habit_ticks
                .lock()
                .unwrap()
                .get(&(habit.clone(), today.clone())),
            Some(&true)
        );
    }

    #[cfg(feature = "habits")]
    #[test]
    fn a_lost_tick_response_does_not_resurrect_after_an_untick() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let habit = phone.wellness().add_habit("Stretch").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        let today = time::OffsetDateTime::now_utc().date().to_string();

        phone
            .wellness()
            .set_habit_done(&habit, &today, true)
            .unwrap();
        *fake.habit_drop_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        assert_eq!(
            fake.habit_ticks
                .lock()
                .unwrap()
                .get(&(habit.clone(), today.clone())),
            Some(&true)
        );
        *fake.habit_drop_response.lock().unwrap() = false;

        laptop.sync().unwrap();
        laptop
            .wellness()
            .set_habit_done(&habit, &today, false)
            .unwrap();
        laptop.sync().unwrap();
        assert_eq!(
            fake.habit_ticks
                .lock()
                .unwrap()
                .get(&(habit.clone(), today.clone())),
            Some(&false)
        );

        phone.sync().unwrap();
        assert_eq!(
            fake.habit_ticks
                .lock()
                .unwrap()
                .get(&(habit.clone(), today.clone())),
            Some(&false),
            "the retried original tick must not apply again after the untick"
        );
    }

    #[cfg(feature = "habits")]
    #[test]
    fn a_lost_habit_response_does_not_reopen_after_archive() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let habit = phone.wellness().add_habit("Stretch").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .set_habit_small_version(&habit, "Stand up")
            .unwrap();
        *fake.habit_drop_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        assert_eq!(
            fake.habits.lock().unwrap()[&habit].small_version.as_deref(),
            Some("Stand up")
        );
        *fake.habit_drop_response.lock().unwrap() = false;

        laptop.sync().unwrap();
        laptop.wellness().remove_habit(&habit).unwrap();
        laptop.sync().unwrap();
        assert!(fake.habits.lock().unwrap()[&habit].archived_at.is_some());

        phone.sync().unwrap();
        assert!(
            fake.habits.lock().unwrap()[&habit].archived_at.is_some(),
            "the retried original habit write must not reopen the archived habit"
        );
    }

    #[cfg(feature = "habits")]
    #[test]
    fn a_stale_habit_removal_is_refused_without_overwriting_the_small_version() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let habit = phone.wellness().add_habit("Stretch").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .set_habit_small_version(&habit, "One breath")
            .unwrap();
        laptop.wellness().remove_habit(&habit).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        let server = fake.habits.lock().unwrap()[&habit].clone();
        assert_eq!(server.small_version.as_deref(), Some("One breath"));
        assert!(server.archived_at.is_none());
        assert_eq!(fake.habit_ops.lock().unwrap().len(), 2);
        let (error, base, archived): (Option<String>, Option<i64>, Option<String>) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT error, server_revision, archived_at FROM habits WHERE id = ?1",
                    [&habit],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(base, Some(1));
        assert!(archived.is_some());

        phone.sync().unwrap();
        let row = phone
            .wellness()
            .habits("2026-01-01")
            .unwrap()
            .into_iter()
            .find(|row| row.id == habit)
            .unwrap();
        assert_eq!(row.small_version.as_deref(), Some("One breath"));
        assert!(!row.pending_sync);
    }

    #[cfg(feature = "habits")]
    #[test]
    fn a_refused_habit_edit_remains_visibly_pending() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let habit = phone.wellness().add_habit("Stretch").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .set_habit_small_version(&habit, "One breath")
            .unwrap();
        laptop
            .wellness()
            .set_habit_small_version(&habit, "Stand up")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        let row = laptop
            .wellness()
            .habits("2026-01-01")
            .unwrap()
            .into_iter()
            .find(|row| row.id == habit)
            .unwrap();
        assert_eq!(row.small_version.as_deref(), Some("Stand up"));
        assert!(row.pending_sync);
        assert!(row.habit_pending_sync);
        assert_eq!(row.habit_sync_error.as_deref(), Some("sync_conflict"));
        assert!(!row.tick_pending_sync);
        assert_eq!(row.tick_sync_error, None);
        let error: Option<String> = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row("SELECT error FROM habits WHERE id = ?1", [&habit], |row| {
                    row.get(0)
                })
                .unwrap()
        };
        assert_eq!(error.as_deref(), Some("sync_conflict"));
    }

    #[cfg(feature = "habits")]
    #[test]
    fn habit_keep_local_fails_closed_when_no_exact_server_base_was_read() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let habit = phone
            .wellness()
            .add_habit("Missing authoritative habit")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .set_habit_small_version(&habit, "server before disappearance")
            .unwrap();
        laptop.wellness().remove_habit(&habit).unwrap();
        phone.sync().unwrap();
        fake.habits.lock().unwrap().remove(&habit);
        laptop.sync().unwrap();
        assert!(matches!(
            laptop.wellness().habit_keep_local_row(&habit),
            Err(CoreError::InvalidCheckin)
        ));
        laptop.wellness().habit_use_server_row(&habit).unwrap();
        assert!(
            laptop
                .wellness()
                .habits("2026-01-01")
                .unwrap()
                .iter()
                .all(|row| row.id != habit),
            "accepting authoritative absence removes the local habit projection"
        );
    }

    #[cfg(feature = "habits")]
    #[test]
    fn habit_resolution_accepts_server_or_rebases_a_local_edit() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let use_habit = phone.wellness().add_habit("Use server walk").unwrap();
        let keep_habit = phone.wellness().add_habit("Keep local walk").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        for (habit, server_small, local_small) in [
            (&use_habit, "server small", "device small"),
            (&keep_habit, "server keep small", "device keep small"),
        ] {
            phone
                .wellness()
                .set_habit_small_version(habit, server_small)
                .unwrap();
            laptop
                .wellness()
                .set_habit_small_version(habit, local_small)
                .unwrap();
            phone.sync().unwrap();
            laptop.sync().unwrap();
        }

        let use_before = fake.habit_ops.lock().unwrap().len();
        let copy: (i64, Option<String>, Option<i64>) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT habit_copy_read, habit_copy_small_version, habit_copy_revision
                     FROM habits WHERE id = ?1",
                    [&use_habit],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_eq!(copy, (1, Some("server small".into()), Some(2)));
        laptop.wellness().habit_use_server_row(&use_habit).unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), use_before);
        let row = laptop
            .wellness()
            .habits("2026-01-01")
            .unwrap()
            .into_iter()
            .find(|row| row.id == use_habit)
            .unwrap();
        assert_eq!(row.small_version.as_deref(), Some("server small"));
        assert!(!row.pending_sync);
        assert_eq!(row.habit_sync_error, None);
        laptop.sync().unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), use_before);

        let keep_before = fake.habit_ops.lock().unwrap().len();
        laptop.wellness().habit_keep_local_row(&keep_habit).unwrap();
        laptop.sync().unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), keep_before + 1);
        assert_eq!(
            fake.habits.lock().unwrap()[&keep_habit]
                .small_version
                .as_deref(),
            Some("device keep small")
        );
        let row = laptop
            .wellness()
            .habits("2026-01-01")
            .unwrap()
            .into_iter()
            .find(|row| row.id == keep_habit)
            .unwrap();
        assert_eq!(row.small_version.as_deref(), Some("device keep small"));
        assert!(!row.pending_sync);
        assert_eq!(row.habit_sync_error, None);
    }

    #[cfg(feature = "habits")]
    #[test]
    fn habit_resolution_reads_a_conflicted_row_missing_from_the_ordinary_collection() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let habit = phone.wellness().add_habit("Paged walk").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .set_habit_small_version(&habit, "server small")
            .unwrap();
        laptop
            .wellness()
            .set_habit_small_version(&habit, "device small")
            .unwrap();
        phone.sync().unwrap();
        *fake.habit_fetch_cap.lock().unwrap() = Some(0);
        laptop.sync().unwrap();

        let copy: (i64, Option<String>, Option<i64>) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT habit_copy_read, habit_copy_small_version, habit_copy_revision
                     FROM habits WHERE id = ?1",
                    [&habit],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_eq!(copy, (1, Some("server small".into()), Some(2)));
        assert_eq!(
            fake.targeted_habit_reads.lock().unwrap().as_slice(),
            std::slice::from_ref(&habit)
        );
        let before = fake.habit_ops.lock().unwrap().len();
        laptop.wellness().habit_use_server_row(&habit).unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), before);
        let row = laptop
            .wellness()
            .habits("2026-01-01")
            .unwrap()
            .into_iter()
            .find(|row| row.id == habit)
            .unwrap();
        assert_eq!(row.small_version.as_deref(), Some("server small"));
        assert!(!row.pending_sync);
    }

    #[cfg(feature = "habits")]
    #[test]
    fn habit_resolution_restores_or_rebases_a_conflicted_removal() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let use_habit = phone.wellness().add_habit("Restore removed walk").unwrap();
        let keep_habit = phone.wellness().add_habit("Keep removed walk").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        for (habit, small) in [
            (&use_habit, "server breath"),
            (&keep_habit, "server stretch"),
        ] {
            phone
                .wellness()
                .set_habit_small_version(habit, small)
                .unwrap();
            laptop.wellness().remove_habit(habit).unwrap();
            phone.sync().unwrap();
            laptop.sync().unwrap();
        }

        let use_before = fake.habit_ops.lock().unwrap().len();
        laptop.wellness().habit_use_server_row(&use_habit).unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), use_before);
        let row = laptop
            .wellness()
            .habits("2026-01-01")
            .unwrap()
            .into_iter()
            .find(|row| row.id == use_habit)
            .unwrap();
        assert_eq!(row.small_version.as_deref(), Some("server breath"));
        assert!(!row.pending_sync);

        let keep_before = fake.habit_ops.lock().unwrap().len();
        laptop.wellness().habit_keep_local_row(&keep_habit).unwrap();
        laptop.sync().unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), keep_before + 1);
        assert!(
            fake.habits.lock().unwrap()[&keep_habit]
                .archived_at
                .is_some()
        );
        assert!(
            laptop
                .wellness()
                .habits("2026-01-01")
                .unwrap()
                .iter()
                .all(|row| row.id != keep_habit),
            "the kept local removal remains archived after reconciliation"
        );
    }

    #[cfg(feature = "habits")]
    #[test]
    fn habit_keep_local_cannot_reopen_a_server_archived_habit() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let habit = phone.wellness().add_habit("Archived walk").unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone.wellness().remove_habit(&habit).unwrap();
        laptop
            .wellness()
            .set_habit_small_version(&habit, "still active")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        let copy_archived: Option<String> = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT habit_copy_archived_at FROM habits WHERE id = ?1",
                    [&habit],
                    |row| row.get(0),
                )
                .unwrap()
        };
        assert!(copy_archived.is_some());
        assert!(matches!(
            laptop.wellness().habit_keep_local_row(&habit),
            Err(CoreError::InvalidCheckin)
        ));
        let before = fake.habit_ops.lock().unwrap().len();
        laptop.wellness().habit_use_server_row(&habit).unwrap();
        assert_eq!(fake.habit_ops.lock().unwrap().len(), before);
        assert!(
            laptop
                .wellness()
                .habits("2026-01-01")
                .unwrap()
                .iter()
                .all(|row| row.id != habit),
            "accepting the authoritative archive keeps the habit out of the active list"
        );
    }

    #[cfg(feature = "habits")]
    #[test]
    fn a_clean_legacy_habit_reconciles_its_server_revision_on_pull() {
        let fake = Fake::new();
        let device = wellness_device(&fake);
        let habit = device.wellness().add_habit("Stretch").unwrap();
        device.sync().unwrap();
        {
            let store = device.store.lock().unwrap();
            store
                .conn
                .execute(
                    "UPDATE habits SET server_revision = NULL WHERE id = ?1",
                    [&habit],
                )
                .unwrap();
        }
        device.sync().unwrap();
        let base: Option<i64> = {
            let store = device.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT server_revision FROM habits WHERE id = ?1",
                    [&habit],
                    |row| row.get(0),
                )
                .unwrap()
        };
        assert_eq!(base, Some(1));

        device
            .wellness()
            .set_habit_small_version(&habit, "One breath")
            .unwrap();
        device.sync().unwrap();
        assert_eq!(
            fake.habits.lock().unwrap()[&habit].small_version.as_deref(),
            Some("One breath")
        );
    }

    #[cfg(feature = "habits")]
    #[test]
    fn a_habit_and_its_tick_reach_another_device_and_a_tick_can_be_taken_back() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let day = time::OffsetDateTime::now_utc().date().to_string();
        let walk = phone.wellness().add_habit("  A short walk  ").unwrap();
        phone
            .wellness()
            .set_habit_small_version(&walk, " To the corner ")
            .unwrap();
        phone.wellness().set_habit_done(&walk, &day, true).unwrap();
        let h = &phone.wellness().habits(&day).unwrap()[0];
        assert_eq!(
            (h.name.as_str(), h.done, h.pending_sync),
            ("A short walk", true, true)
        );
        phone.sync().unwrap();
        assert!(!phone.wellness().habits(&day).unwrap()[0].pending_sync);
        laptop.sync().unwrap();
        let seen = &laptop.wellness().habits(&day).unwrap()[0];
        assert_eq!(seen.small_version.as_deref(), Some("To the corner"));
        assert!(seen.done);
        laptop
            .wellness()
            .set_habit_done(&walk, &day, false)
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        assert!(!phone.wellness().habits(&day).unwrap()[0].done);
        // Removing archives; the other device drops it on its next sync.
        phone.wellness().remove_habit(&walk).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        assert_eq!(laptop.wellness().habits(&day).unwrap(), Vec::new());
        assert!(matches!(
            phone.wellness().add_habit("   "),
            Err(CoreError::InvalidCheckin)
        ));
        assert!(matches!(
            phone.wellness().habits("2026-13-01"),
            Err(CoreError::InvalidCheckin)
        ));
        assert!(matches!(
            phone.wellness().set_habit_done(&walk, &day, true),
            Err(CoreError::InvalidCheckin)
        ));
    }

    #[cfg(feature = "habits")]
    #[test]
    fn the_glance_counts_what_was_done_and_your_days_go_back_in_time() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let walk = phone.wellness().add_habit("A short walk").unwrap();
        phone
            .wellness()
            .save_checkin("2026-11-09", Some(3), Some(2), Some("Slow"), None, true)
            .unwrap();
        phone
            .wellness()
            .save_checkin("2026-11-11", Some(4), None, None, None, true)
            .unwrap();
        phone
            .wellness()
            .set_day_mode("2026-11-11", Some("low"))
            .unwrap();
        phone
            .wellness()
            .set_habit_done(&walk, "2026-11-11", true)
            .unwrap();
        phone
            .wellness()
            .set_habit_done(&walk, "2026-11-08", true)
            .unwrap();
        let g = phone.wellness().glance("2026-11-11").unwrap();
        assert_eq!(g.week.len(), 7);
        assert_eq!(g.week[6].day, "2026-11-11");
        assert_eq!((g.week[6].mood, g.week[5].mood), (Some(4), None));
        assert_eq!((g.checkins, g.keeps), (2, 2));
        assert_eq!(
            (g.mood_avg_tenths, g.energy_avg_tenths),
            (Some(35), Some(20))
        );
        assert_eq!(g.habit_keeps, vec![("A short walk".to_owned(), 2)]);
        assert_eq!((g.low_days, g.low_kept), (1, 1));
        let days = phone.wellness().your_days("2026-11-11", 7, 0).unwrap();
        assert_eq!(
            days.iter().map(|d| d.day.as_str()).collect::<Vec<_>>(),
            ["2026-11-09", "2026-11-08"]
        );
        assert_eq!(days[0].note.as_deref(), Some("Slow"));
        assert_eq!(days[1].kept, ["A short walk"]);
        assert!(phone.wellness().glance("2026-02-30").is_err());
        assert!(phone.wellness().glance("2026-11-20").unwrap().empty);
    }

    #[cfg(feature = "habits")]
    #[test]
    fn glance_keeps_distinct_habits_and_excludes_future_days() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let first = phone.wellness().add_habit("Walk").unwrap();
        let second = phone.wellness().add_habit("Walk").unwrap();
        for id in [&first, &second] {
            phone
                .wellness()
                .set_habit_done(id, "2026-11-11", true)
                .unwrap();
        }
        phone
            .wellness()
            .set_day_mode("2026-11-11", Some("low"))
            .unwrap();
        phone
            .wellness()
            .set_day_mode("2026-11-12", Some("low"))
            .unwrap();
        phone
            .wellness()
            .set_habit_done(&first, "2026-11-12", true)
            .unwrap();
        let g = phone.wellness().glance("2026-11-11").unwrap();
        assert_eq!(g.habit_keeps, vec![("Walk".into(), 1), ("Walk".into(), 1)]);
        assert_eq!(g.keeps, 2);
        assert_eq!((g.low_days, g.low_kept), (1, 1));
    }

    #[cfg(feature = "checkin")]
    #[test]
    fn the_glance_still_reads_seven_days_with_twelve_weeks_kept() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        // Ninety days of check-ins on the server, one a day.
        let first = time::Date::from_calendar_date(2026, time::Month::August, 21).unwrap();
        for i in 0..90 {
            let day = (first + time::Duration::days(i)).to_string();
            fake.checkins.lock().unwrap().insert(
                day.clone(),
                crate::checkin::ServerCheckin {
                    day,
                    mood: Some(3),
                    energy: Some(3),
                    sensory_load: None,
                    mira_reads: None,
                    note: None,
                    day_mode: None,
                    updated_at: "2026-11-18T12:00:00Z".into(),
                },
            );
        }
        phone.sync().unwrap();
        // The window holds the newest 84, not the old 14.
        assert_eq!(phone.wellness().recent_checkins().unwrap().len(), 84);
        // The glance still reads only the seven days ending today.
        let g = phone.wellness().glance("2026-11-18").unwrap();
        assert_eq!(g.week.len(), 7);
        assert_eq!(g.week[6].day, "2026-11-18");
        assert_eq!(g.checkins, 7);
        assert_eq!(
            (g.mood_avg_tenths, g.energy_avg_tenths),
            (Some(30), Some(30))
        );
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_journal_entry_stays_private_until_shared_and_a_delete_is_final() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let page = phone
            .wellness()
            .add_journal_entry("  A long week.  ")
            .unwrap();
        let e = &phone.wellness().journal_entries().unwrap()[0];
        assert_eq!(
            (e.body.as_str(), e.shared_with_mira, e.pending_sync),
            ("A long week.", false, true)
        );
        phone.sync().unwrap();
        // Written private: nothing asked of portal-embed. The write carries
        // the member-local day captured when the page was written.
        assert_eq!(fake.embeds.lock().unwrap().clone(), Vec::new());
        assert!(
            fake.journal.lock().unwrap()[&page]
                .local_day
                .as_deref()
                .is_some_and(|d| d.len() == 10)
        );
        assert!(!phone.wellness().journal_entries().unwrap()[0].pending_sync);
        phone.wellness().share_journal_entry(&page, true).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        assert!(laptop.wellness().journal_entries().unwrap()[0].shared_with_mira);
        let captured = fake.journal.lock().unwrap()[&page].local_day.clone();
        let carried: Option<String> = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT local_day FROM journal_entries WHERE id = ?1",
                    [&page],
                    |r| r.get(0),
                )
                .unwrap()
        };
        assert_eq!(carried, captured);
        // A shared entry edited is indexed again; unshared, withdrawn.
        laptop
            .wellness()
            .edit_journal_entry(&page, "A long week, and a good Sunday.")
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        phone.wellness().share_journal_entry(&page, false).unwrap();
        phone.sync().unwrap();
        assert_eq!(
            fake.embeds.lock().unwrap().clone(),
            [
                ("index".to_owned(), page.clone()),
                ("index".to_owned(), page.clone()),
                ("revoke".to_owned(), page.clone()),
            ]
        );
        assert_eq!(
            phone.wellness().journal_entries().unwrap()[0].body,
            "A long week, and a good Sunday."
        );
        phone.wellness().delete_journal_entry(&page).unwrap();
        assert_eq!(phone.wellness().journal_entries().unwrap(), Vec::new());
        phone.sync().unwrap();
        laptop.sync().unwrap();
        assert_eq!(laptop.wellness().journal_entries().unwrap(), Vec::new());
        assert!(fake.journal.lock().unwrap().is_empty());
        assert!(matches!(
            phone.wellness().add_journal_entry("   "),
            Err(CoreError::InvalidCheckin)
        ));
        assert!(matches!(
            phone.wellness().edit_journal_entry(&page, "Again"),
            Err(CoreError::InvalidCheckin)
        ));
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_lost_journal_write_response_does_not_resurrect_after_a_delete() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let page = phone
            .wellness()
            .add_journal_entry("Before the network dropped")
            .unwrap();

        *fake.journal_drop_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        assert!(fake.journal.lock().unwrap().contains_key(&page));
        *fake.journal_drop_response.lock().unwrap() = false;

        laptop.sync().unwrap();
        laptop.wellness().delete_journal_entry(&page).unwrap();
        laptop.sync().unwrap();
        assert!(!fake.journal.lock().unwrap().contains_key(&page));

        phone.sync().unwrap();
        assert!(
            !fake.journal.lock().unwrap().contains_key(&page),
            "the retried original admission must not apply again after the delete"
        );
        assert_eq!(phone.wellness().journal_entries().unwrap(), Vec::new());
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_stale_journal_edit_is_refused_without_losing_the_local_words() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let page = phone
            .wellness()
            .add_journal_entry("The shared first words")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone
            .wellness()
            .edit_journal_entry(&page, "Phone offline words")
            .unwrap();
        laptop
            .wellness()
            .edit_journal_entry(&page, "Laptop offline words")
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();

        assert_eq!(
            fake.journal.lock().unwrap()[&page].body,
            "Laptop offline words"
        );
        let phone_row = phone
            .wellness()
            .journal_entries()
            .unwrap()
            .into_iter()
            .find(|row| row.id == page)
            .unwrap();
        assert_eq!(phone_row.body, "Phone offline words");
        assert!(phone_row.pending_sync);
        assert_eq!(phone_row.sync_error.as_deref(), Some("sync_conflict"));
        let day_row = phone
            .wellness()
            .your_days("2099-01-01", 7, 0)
            .unwrap()
            .into_iter()
            .flat_map(|day| day.entries)
            .find(|row| row.id == page)
            .unwrap();
        assert_eq!(day_row.sync_error.as_deref(), Some("sync_conflict"));
        let (error, base): (Option<String>, Option<i64>) = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT error, server_revision FROM journal_entries WHERE id = ?1",
                    [&page],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .unwrap()
        };
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(base, Some(1));
        assert_eq!(fake.journal_ops.lock().unwrap().len(), 2);
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_conflicted_journal_row_keeps_the_authoritative_copy_for_resolution() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let page = phone
            .wellness()
            .add_journal_entry("The shared first words")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        phone
            .wellness()
            .edit_journal_entry(&page, "Phone offline words")
            .unwrap();
        laptop
            .wellness()
            .edit_journal_entry(&page, "Laptop offline words")
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        phone.sync().unwrap();

        let (copy_read, copy_body, copy_revision): (i64, Option<String>, Option<i64>) = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT server_copy_read, server_copy_body, server_copy_revision
                     FROM journal_entries WHERE id = ?1",
                    [&page],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_eq!(copy_read, 1);
        assert_eq!(copy_body.as_deref(), Some("Laptop offline words"));
        assert_eq!(copy_revision, Some(2));

        phone.wellness().journal_use_server_row(&page).unwrap();
        let row = phone
            .wellness()
            .journal_entries()
            .unwrap()
            .into_iter()
            .find(|row| row.id == page)
            .unwrap();
        assert_eq!(row.body, "Laptop offline words");
        assert!(!row.pending_sync);
        assert_eq!(row.sync_error, None);
        let (cleared, base): (i64, Option<i64>) = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT server_copy_read, server_revision FROM journal_entries WHERE id = ?1",
                    [&page],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .unwrap()
        };
        assert_eq!(cleared, 0);
        assert_eq!(base, Some(2));
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_conflicted_journal_edit_stays_marked_until_keep_local_rebases_it() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let page = phone
            .wellness()
            .add_journal_entry("The shared first words")
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        phone
            .wellness()
            .edit_journal_entry(&page, "Phone offline words")
            .unwrap();
        laptop
            .wellness()
            .edit_journal_entry(&page, "Laptop offline words")
            .unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        phone.sync().unwrap();

        phone
            .wellness()
            .edit_journal_entry(&page, "Phone revised words")
            .unwrap();
        let conflicted = phone
            .wellness()
            .journal_entries()
            .unwrap()
            .into_iter()
            .find(|row| row.id == page)
            .unwrap();
        assert_eq!(conflicted.body, "Phone revised words");
        assert!(conflicted.pending_sync);
        assert_eq!(conflicted.sync_error.as_deref(), Some("sync_conflict"));

        let old_operation: String = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT sync_op_id FROM journal_entries WHERE id = ?1",
                    [&page],
                    |row| row.get(0),
                )
                .unwrap()
        };
        phone.wellness().journal_keep_local_row(&page).unwrap();
        let (operation, base, local_revision): (String, Option<i64>, i64) = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT sync_op_id, server_revision, revision FROM journal_entries WHERE id = ?1",
                    [&page],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_ne!(operation, old_operation);
        assert_eq!(base, Some(2));
        assert_eq!(local_revision, 3);
        let pending = phone
            .wellness()
            .journal_entries()
            .unwrap()
            .into_iter()
            .find(|row| row.id == page)
            .unwrap();
        assert!(pending.pending_sync);
        assert_eq!(pending.sync_error, None);

        phone.sync().unwrap();
        assert_eq!(
            fake.journal.lock().unwrap()[&page].body,
            "Phone revised words"
        );
        let row = phone
            .wellness()
            .journal_entries()
            .unwrap()
            .into_iter()
            .find(|row| row.id == page)
            .unwrap();
        assert_eq!(row.body, "Phone revised words");
        assert!(!row.pending_sync);
        assert_eq!(row.sync_error, None);
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_clean_legacy_journal_row_reconciles_its_server_revision_on_pull() {
        let fake = Fake::new();
        let device = wellness_device(&fake);
        let page = device
            .wellness()
            .add_journal_entry("Written before server revisions")
            .unwrap();
        device.sync().unwrap();
        {
            let store = device.store.lock().unwrap();
            store
                .conn
                .execute(
                    "UPDATE journal_entries SET server_revision = NULL WHERE id = ?1",
                    [&page],
                )
                .unwrap();
        }

        device.sync().unwrap();
        let base: Option<i64> = {
            let store = device.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT server_revision FROM journal_entries WHERE id = ?1",
                    [&page],
                    |row| row.get(0),
                )
                .unwrap()
        };
        assert_eq!(base, Some(1));

        device
            .wellness()
            .edit_journal_entry(&page, "Edited after the upgrade")
            .unwrap();
        device.sync().unwrap();
        assert_eq!(
            fake.journal.lock().unwrap()[&page].body,
            "Edited after the upgrade"
        );
        let row = device
            .wellness()
            .journal_entries()
            .unwrap()
            .into_iter()
            .find(|row| row.id == page)
            .unwrap();
        assert!(!row.pending_sync);
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_lost_record_write_response_does_not_resurrect_after_a_delete() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let item = phone
            .wellness()
            .add_record_item("medication", "Vitamin D", None, None)
            .unwrap();

        *fake.record_drop_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        assert!(fake.record.lock().unwrap().contains_key(&item));
        *fake.record_drop_response.lock().unwrap() = false;

        laptop.sync().unwrap();
        laptop.wellness().remove_record_item(&item).unwrap();
        laptop.sync().unwrap();
        assert!(!fake.record.lock().unwrap().contains_key(&item));

        phone.sync().unwrap();
        assert!(
            !fake.record.lock().unwrap().contains_key(&item),
            "the retried original record admission must not apply again after the delete"
        );
        assert_eq!(phone.wellness().record_items().unwrap(), Vec::new());
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_stale_record_delete_is_refused_without_overwriting_the_shared_row() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let item = phone
            .wellness()
            .add_record_item("medication", "Vitamin D", None, None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone.wellness().share_record_item(&item, true).unwrap();
        laptop.wellness().remove_record_item(&item).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        assert!(fake.record.lock().unwrap()[&item].mira_shared);
        assert!(!fake.record_tombs.lock().unwrap().contains(&item));
        assert_eq!(fake.record_ops.lock().unwrap().len(), 2);
        let (error, base, deleted): (Option<String>, Option<i64>, bool) = {
            let store = laptop.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT error, server_revision, deleted FROM record_items WHERE id = ?1",
                    [&item],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(base, Some(1));
        assert!(deleted);
        assert!(
            !laptop
                .wellness()
                .record_items()
                .unwrap()
                .iter()
                .any(|row| row.id == item)
        );

        phone.sync().unwrap();
        let row = phone
            .wellness()
            .record_items()
            .unwrap()
            .into_iter()
            .find(|row| row.id == item)
            .unwrap();
        assert!(row.mira_shared);
        assert!(!row.pending_sync);
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_refused_record_share_remains_visibly_pending() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let item = phone
            .wellness()
            .add_record_item("medication", "Vitamin D", None, None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        laptop.wellness().share_record_item(&item, true).unwrap();
        laptop.sync().unwrap();
        phone.wellness().share_record_item(&item, true).unwrap();
        phone.sync().unwrap();

        let row = phone
            .wellness()
            .record_items()
            .unwrap()
            .into_iter()
            .find(|row| row.id == item)
            .unwrap();
        assert!(row.mira_shared);
        assert!(row.pending_sync);
        assert_eq!(row.sync_error.as_deref(), Some("sync_conflict"));
        let error: Option<String> = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT error FROM record_items WHERE id = ?1",
                    [&item],
                    |row| row.get(0),
                )
                .unwrap()
        };
        assert_eq!(error.as_deref(), Some("sync_conflict"));
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_held_record_event_keeps_its_base_when_milestones_are_closed() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let event = phone
            .wellness()
            .add_record_item("event", "Surgery", None, None)
            .unwrap();
        phone.wellness().share_record_item(&event, true).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        phone.set_journey_privacy("milestones", false).unwrap();
        laptop.wellness().share_record_item(&event, false).unwrap();
        laptop.sync().unwrap();
        phone.wellness().share_record_item(&event, true).unwrap();
        phone.sync().unwrap();

        let row = phone
            .wellness()
            .record_items()
            .unwrap()
            .into_iter()
            .find(|row| row.id == event)
            .unwrap();
        assert!(row.mira_shared);
        assert!(row.pending_sync);
        let (error, base): (Option<String>, Option<i64>) = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT error, server_revision FROM record_items WHERE id = ?1",
                    [&event],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .unwrap()
        };
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(base, Some(1));
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_conflicted_record_row_keeps_the_authoritative_copy_for_resolution() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let item = phone
            .wellness()
            .add_record_item("medication", "Vitamin D", Some("morning"), None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        laptop.wellness().share_record_item(&item, true).unwrap();
        phone.wellness().share_record_item(&item, false).unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();

        let shadow: (i64, Option<String>, Option<bool>, Option<i64>) = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT server_copy_read, server_copy_title,
                            server_copy_mira_shared, server_copy_revision
                     FROM record_items WHERE id = ?1",
                    [&item],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?)),
                )
                .unwrap()
        };
        assert_eq!(
            shadow,
            (1, Some("Vitamin D".to_string()), Some(true), Some(2))
        );

        phone.wellness().record_use_server_row(&item).unwrap();
        let row = phone
            .wellness()
            .record_items()
            .unwrap()
            .into_iter()
            .find(|row| row.id == item)
            .unwrap();
        assert!(row.mira_shared);
        assert!(!row.pending_sync);
        let remainder: (Option<String>, i64) = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT error, server_copy_read FROM record_items WHERE id = ?1",
                    [&item],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .unwrap()
        };
        assert_eq!(remainder, (None, 0));
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_conflicted_record_choice_stays_marked_until_keep_local_rebases_it() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let item = phone
            .wellness()
            .add_record_item("medication", "Vitamin D", None, None)
            .unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();

        laptop.wellness().share_record_item(&item, true).unwrap();
        phone.wellness().share_record_item(&item, false).unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();

        let row = phone
            .wellness()
            .record_items()
            .unwrap()
            .into_iter()
            .find(|row| row.id == item)
            .unwrap();
        assert!(!row.mira_shared);
        assert!(row.pending_sync);

        let old_operation: String = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT sync_op_id FROM record_items WHERE id = ?1",
                    [&item],
                    |row| row.get(0),
                )
                .unwrap()
        };
        phone.wellness().record_keep_local_row(&item).unwrap();
        let (operation, base, local_revision): (String, Option<i64>, i64) = {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT sync_op_id, server_revision, revision FROM record_items WHERE id = ?1",
                    [&item],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
                )
                .unwrap()
        };
        assert_ne!(operation, old_operation);
        assert_eq!(base, Some(2));
        assert_eq!(local_revision, 2);

        phone.sync().unwrap();
        assert!(!fake.record.lock().unwrap()[&item].mira_shared);
        let row = phone
            .wellness()
            .record_items()
            .unwrap()
            .into_iter()
            .find(|row| row.id == item)
            .unwrap();
        assert!(!row.mira_shared);
        assert!(!row.pending_sync);
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_clean_legacy_record_row_reconciles_its_server_revision_on_pull() {
        let fake = Fake::new();
        let device = wellness_device(&fake);
        let item = device
            .wellness()
            .add_record_item("medication", "Vitamin D", None, None)
            .unwrap();
        device.sync().unwrap();
        {
            let store = device.store.lock().unwrap();
            store
                .conn
                .execute(
                    "UPDATE record_items SET server_revision = NULL WHERE id = ?1",
                    [&item],
                )
                .unwrap();
        }
        device.sync().unwrap();
        let base: Option<i64> = {
            let store = device.store.lock().unwrap();
            store
                .conn
                .query_row(
                    "SELECT server_revision FROM record_items WHERE id = ?1",
                    [&item],
                    |row| row.get(0),
                )
                .unwrap()
        };
        assert_eq!(base, Some(1));

        device.wellness().share_record_item(&item, true).unwrap();
        device.sync().unwrap();
        assert!(fake.record.lock().unwrap()[&item].mira_shared);
        let row = device
            .wellness()
            .record_items()
            .unwrap()
            .into_iter()
            .find(|row| row.id == item)
            .unwrap();
        assert!(row.mira_shared);
        assert!(!row.pending_sync);
    }

    #[cfg(feature = "journal")]
    #[test]
    fn your_days_carry_the_journal_on_the_members_own_day() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let now = time::OffsetDateTime::now_utc();
        let today = now.date().to_string();
        phone
            .wellness()
            .save_checkin(&today, Some(4), None, Some("Here"), None, true)
            .unwrap();
        phone.wellness().add_journal_entry("A page").unwrap();
        let days = phone.wellness().your_days(&today, 7, 0).unwrap();
        // Today shows for its entry; its check-in has its own card.
        assert_eq!(days[0].day, today);
        assert_eq!((days[0].mood, days[0].note.as_deref()), (None, None));
        assert_eq!(days[0].entries[0].body, "A page");
        // Fourteen hours east, the entry may fall on tomorrow: never shown
        // ahead of today.
        let ahead = phone.wellness().your_days(&today, 7, 14 * 60).unwrap();
        assert!(ahead.iter().all(|d| d.day <= today));
        assert!(phone.wellness().your_days(&today, 7, 19 * 60).is_err());

        // A captured day is immutable history: it remains November 10 after
        // travel or a clock change. A legacy row without that capture is
        // still shown, but its conversion belongs to the device calendar
        // rules rather than a fixed current offset.
        let page = &phone.wellness().journal_entries().unwrap()[0].id.clone();
        {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .execute(
                    "UPDATE journal_entries SET created_at = '2026-11-11T02:30:00Z',
                       local_day = '2026-11-10' WHERE id = ?1",
                    [page],
                )
                .unwrap();
        }
        let days = phone.wellness().your_days("2026-11-11", 7, 0).unwrap();
        assert!(
            days.iter()
                .any(|d| d.day == "2026-11-10" && d.entries.iter().any(|e| &e.id == page))
        );
        {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .execute(
                    "UPDATE journal_entries SET local_day = NULL WHERE id = ?1",
                    [page],
                )
                .unwrap();
        }
        let days = phone.wellness().your_days("2026-11-11", 7, 0).unwrap();
        assert!(days.iter().any(|d| d.entries.iter().any(|e| &e.id == page)));
    }

    #[cfg(feature = "journal")]
    #[test]
    fn the_sunday_letter_uses_the_journal_member_day_not_the_utc_prefix() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let page = phone
            .wellness()
            .add_journal_entry("A late-night page")
            .unwrap();
        phone.wellness().share_journal_entry(&page, true).unwrap();
        {
            let store = phone.store.lock().unwrap();
            store
                .conn
                .execute(
                    "UPDATE journal_entries SET created_at = '2026-11-10T02:30:00Z',
                       local_day = '2026-11-09' WHERE id = ?1",
                    [&page],
                )
                .unwrap();
        }
        let ask = phone
            .wellness()
            .letter_ask("2026-11-15", "en")
            .unwrap()
            .unwrap();
        assert!(ask.contains("2026-11-09 — journal page"), "{ask}");
        assert!(!ask.contains("2026-11-10 — journal page"), "{ask}");
    }

    #[cfg(feature = "journal")]
    #[test]
    fn your_record_syncs_and_fills_the_provider_notes_by_kind() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        let dr = phone
            .wellness()
            .add_record_item("provider", " Dr. Tremblay ", Some("  "), None)
            .unwrap();
        phone
            .wellness()
            .add_record_item(
                "medication",
                "Sertraline 50 mg",
                Some("Mornings"),
                Some("2026-10-01"),
            )
            .unwrap();
        let items = phone.wellness().record_items().unwrap();
        assert_eq!(items.len(), 2);
        let tremblay = items.iter().find(|i| i.id == dr).unwrap();
        assert_eq!(
            (
                tremblay.title.as_str(),
                tremblay.note.as_deref(),
                tremblay.mira_shared
            ),
            ("Dr. Tremblay", None, false)
        );
        phone.wellness().share_record_item(&dr, true).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        let seen = laptop.wellness().record_items().unwrap();
        assert!(seen.iter().find(|i| i.id == dr).unwrap().mira_shared);
        let n = laptop.wellness().provider_note("2026-11-11", 30).unwrap();
        assert_eq!(
            n.record
                .iter()
                .map(|l| (l.kind.as_str(), l.title.as_str()))
                .collect::<Vec<_>>(),
            [
                ("medication", "Sertraline 50 mg"),
                ("provider", "Dr. Tremblay")
            ]
        );
        assert_eq!(n.record[0].occurred_on.as_deref(), Some("2026-10-01"));
        laptop.wellness().remove_record_item(&dr).unwrap();
        laptop.sync().unwrap();
        phone.sync().unwrap();
        assert_eq!(phone.wellness().record_items().unwrap().len(), 1);
        for (kind, title, date) in [
            ("diagnosis", "A", None),
            ("event", " ", None),
            ("event", "A", Some("2026-02-30")),
        ] {
            assert!(matches!(
                phone.wellness().add_record_item(kind, title, None, date),
                Err(CoreError::InvalidCheckin)
            ));
        }
        // The fake server has no members' names.
        assert!(phone.wellness().member_name().is_err());
    }

    #[cfg(feature = "journal")]
    #[test]
    fn the_sunday_letter_is_written_once_on_a_sunday_and_kept_for_the_week() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        *fake.letter_text.lock().unwrap() = "  A quiet week.  ".into();
        // Not a Sunday: nothing written.
        assert_eq!(
            phone
                .wellness()
                .sunday_letter("2026-11-11", "en", true)
                .unwrap(),
            None
        );
        // Turned off: nothing written, even on a Sunday.
        assert_eq!(
            phone
                .wellness()
                .sunday_letter("2026-11-08", "en", false)
                .unwrap(),
            None
        );
        let l = phone
            .wellness()
            .sunday_letter("2026-11-08", "en", true)
            .unwrap()
            .unwrap();
        assert_eq!(
            (l.week_key.as_str(), l.body.as_str()),
            ("2026-W45", "A quiet week.")
        );
        // Through the week, on every device, without writing again.
        *fake.letter_text.lock().unwrap() = "Another".into();
        assert_eq!(
            laptop
                .wellness()
                .sunday_letter("2026-11-12", "fr", true)
                .unwrap()
                .unwrap()
                .body,
            "A quiet week."
        );
        assert_eq!(fake.letters.lock().unwrap().len(), 1);
        // Mira had nothing: no letter.
        *fake.letter_text.lock().unwrap() = "  ".into();
        assert_eq!(
            phone
                .wellness()
                .sunday_letter("2026-11-15", "en", true)
                .unwrap(),
            None
        );
        assert!(
            phone
                .wellness()
                .sunday_letter("2026-11-15", "de", true)
                .is_err()
        );
    }

    #[cfg(feature = "voice")]
    #[test]
    fn the_speech_service_hears_a_wav_phrase_and_says_plain_words() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        assert_eq!(
            phone.wellness().voice_caps().unwrap(),
            crate::voice::VoiceCaps::default()
        );
        assert!(matches!(
            phone.wellness().transcribe(&[0, 1], 16_000, "en"),
            Err(CoreError::Server(code)) if code == "voice_not_configured"
        ));
        *fake.voice.lock().unwrap() = (true, true);
        let caps = phone.wellness().voice_caps().unwrap();
        assert!(caps.stt && caps.tts);
        assert_eq!(
            phone
                .wellness()
                .transcribe(&[0, 1, 2, 3], 16_000, "fr")
                .unwrap(),
            "I slept well"
        );
        let (wav, lang) = fake.heard.lock().unwrap()[0].clone();
        assert_eq!(
            (&wav[..4], wav.len(), lang.as_str()),
            (&b"RIFF"[..], 48, "fr")
        );
        assert_eq!(
            phone.wellness().synthesize("**Rest** now", "en").unwrap(),
            [1, 2, 3]
        );
        assert_eq!(fake.said.lock().unwrap()[0], "Rest now");
        for (pcm, rate, lang) in [
            (vec![], 16_000, "en"),
            (vec![0; crate::voice::MAX_PCM_BYTES + 2], 16_000, "en"),
            (vec![0, 1], 4_000, "en"),
            (vec![0, 1], 16_000, "de"),
        ] {
            assert!(matches!(
                phone.wellness().transcribe(&pcm, rate, lang),
                Err(CoreError::InvalidMessage)
            ));
        }
        assert!(matches!(
            phone.wellness().synthesize("  ", "en"),
            Err(CoreError::InvalidMessage)
        ));
        // Another product has no voice.
        let invest = Core::in_memory(Box::new(Shared(Fake::new())));
        assert!(matches!(
            invest.wellness().voice_caps(),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(feature = "voice")]
    #[test]
    fn generated_speech_needs_and_consumes_a_server_voice_permit() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        *fake.voice.lock().unwrap() = (true, true);
        let trusted = "99999999-8888-4777-8666-555555555555";
        let permit = phone
            .wellness()
            .voice_permit(trusted, "parts", "en")
            .unwrap();
        assert_eq!(permit.permit_id, "11111111-2222-4333-8444-555555555555");
        assert_eq!(permit.route, "parts");
        assert_eq!(permit.voice, "june@1");
        assert_eq!(permit.lang, "en");
        assert_eq!(permit.expires_in_seconds, 60);
        let calls = fake.functions.lock().unwrap();
        let (_, body) = calls.iter().find(|(name, _)| name == "mira-chat").unwrap();
        assert_eq!(body["kind"], "voice_permit");
        assert_eq!(body["trustedTextId"], trusted);
        assert_eq!(body["route"], "parts");
        assert_eq!(body["lang"], "en");
        assert!(body.get("text").is_none());
        assert!(body.get("voice").is_none());
        assert!(body.get("safety").is_none());
        drop(calls);

        assert_eq!(
            phone
                .wellness()
                .synthesize_with_permit("**Rest** now", "en", &permit)
                .unwrap(),
            [4, 5, 6]
        );
        assert_eq!(fake.said.lock().unwrap()[0], "**Rest** now");
        assert!(matches!(
            phone
                .wellness()
                .synthesize_with_permit("Rest now", "fr", &permit),
            Err(CoreError::InvalidMessage)
        ));
        let wrong = crate::voice::VoicePermit {
            permit_id: "11111111-2222-4333-8444-555555555556".into(),
            ..permit.clone()
        };
        assert!(matches!(
            phone
                .wellness()
                .synthesize_with_permit("Rest now", "en", &wrong),
            Err(CoreError::Rejected(code)) if code == "voice_permit_refused"
        ));
        assert!(matches!(
            phone.wellness().voice_permit("not-a-uuid", "parts", "en"),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn sync_reads_the_portfolio_whole_and_a_failed_read_keeps_the_last_copy() {
        use crate::portfolio::{ServerBookMark, ServerPortfolio, ServerPosition};
        let fake = Fake::new();
        *fake.portfolio.lock().unwrap() = ServerPortfolio {
            positions: vec![ServerPosition {
                id: "p1".into(),
                account_id: "a1".into(),
                asset_class: "etf".into(),
                symbol: "XEQT.TO".into(),
                quantity: "10".into(),
                avg_cost: "30".into(),
                currency: "CAD".into(),
                target_weight_pct: Some("60".into()),
                last_price: Some("32.5".into()),
            }],
            book: vec![ServerBookMark {
                mark_date: "2026-11-20".into(),
                value: "325".into(),
                currency: "CAD".into(),
            }],
            ..ServerPortfolio::default()
        };
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        // Nothing read yet: no holdings, no read time.
        assert!(core.invest().portfolio().unwrap().read_at.is_none());
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let p = core.invest().portfolio().unwrap();
        assert_eq!(p.holdings[0].value.as_deref(), Some("325.00"));
        assert_eq!(p.holdings[0].account_name, "TFSA");
        assert_eq!(p.holdings[0].target_pct.as_deref(), Some("60"));
        assert!(p.read_at.is_some());
        assert_eq!(
            core.invest().value_trend(30).unwrap().latest.as_deref(),
            Some("325")
        );

        // The server is down for the portfolio: the sync says so, and the
        // device keeps what it read.
        *fake.portfolio_fails.lock().unwrap() = Some(CoreError::Server("http_503".into()));
        assert!(matches!(core.sync(), Err(CoreError::Server(_))));
        assert_eq!(core.invest().portfolio().unwrap().holdings.len(), 1);

        // Sold: the next read replaces the copy whole.
        fake.portfolio.lock().unwrap().positions.clear();
        core.sync().unwrap();
        assert_eq!(core.invest().portfolio().unwrap().holdings.len(), 0);

        // Signing out leaves nothing behind.
        core.sign_out().unwrap();
        assert_eq!(core.invest().value_trend(30).unwrap().points.len(), 0);

        // Wellness has no portfolio: its sync never asks.
        let wellness_fake = Fake::new();
        *wellness_fake.wellness.lock().unwrap() = true;
        let wellness = Core::in_memory(Box::new(Shared(wellness_fake.clone())));
        wellness.verify_code("m@example.ca", "123456").unwrap();
        let _ = wellness.sync();
        assert_eq!(*wellness_fake.portfolio_reads.lock().unwrap(), 0);
        assert_eq!(*fake.portfolio_reads.lock().unwrap(), 3);
    }

    #[cfg(feature = "trades")]
    #[test]
    #[allow(clippy::too_many_lines)]
    fn a_trade_goes_from_draft_to_done_through_the_server_and_its_charter() {
        use crate::trades::{NewPastTrade, NewTrade, RecordTrade, RecurringInput, Shock};
        let (core, fake) = signed_in();
        let new = |side: &str, qty: &str| NewTrade {
            account_id: "a1".into(),
            symbol: "xeqt.to".into(),
            asset_class: "etf".into(),
            side: side.into(),
            quantity: qty.into(),
            mode: "live".into(),
            order_type: "market".into(),
            limit_price: None,
            requested_price: Some("30,50".into()),
            note: None,
        };
        // The device checks what it can before anything is sent.
        assert!(matches!(
            core.invest().draft_trade(&new("hold", "1")),
            Err(CoreError::Rejected(c)) if c == "invalid_side"
        ));
        assert!(matches!(
            core.invest().draft_trade(&new("buy", "0")),
            Err(CoreError::Rejected(c)) if c == "invalid_quantity"
        ));
        let mut limit = new("buy", "1");
        limit.order_type = "limit".into();
        assert!(matches!(
            core.invest().draft_trade(&limit),
            Err(CoreError::Rejected(c)) if c == "limit_price_required"
        ));
        assert!(fake.trade_writes.lock().unwrap().is_empty());

        let id = core.invest().draft_trade(&new("buy", "10")).unwrap();
        let (table, row) = fake.trade_writes.lock().unwrap()[0].clone();
        assert_eq!(table, "invest_orders");
        assert_eq!(row["symbol"], "XEQT.TO");
        assert_eq!(row["requested_price"], "30.5");
        assert_eq!(row["user_id"], "u1");
        let view = core.invest().trades("").unwrap();
        assert_eq!(view.waiting[0].id, id);
        // PostgREST's number came back as exact text.
        assert_eq!(view.waiting[0].quantity, "10");

        core.invest().approve_trade(&id).unwrap();
        assert_eq!(core.invest().trades("").unwrap().approved[0].id, id);

        // Outside the plan: the Charter asks why, then for the wait.
        fake.bot_answers.lock().unwrap().extend([
            (
                409,
                serde_json::json!({
                    "error": "charter_out_of_plan", "minWords": 20,
                    "breaks": [{ "key": "unchecked", "symbol": "XEQT.TO" }],
                    "words": [], "glass": [], "needs": [],
                }),
            ),
            (
                200,
                serde_json::json!({
                    "ok": true, "status": "cooling", "coolingUntil": "2099-01-02T10:00:00Z",
                }),
            ),
        ]);
        let asked = core
            .invest()
            .record_trade(&id, &RecordTrade::default())
            .unwrap();
        assert_eq!(asked.kind, "needs_reason");
        assert_eq!(asked.breaks[0].key, "unchecked");
        let reason = "I have read the annual report and the fund still fits the plan I wrote \
                      down for the long run, so adding now is a choice I can explain";
        let wait = core
            .invest()
            .record_trade(
                &id,
                &RecordTrade {
                    price: Some("30.40".into()),
                    reason: Some(reason.into()),
                    ..RecordTrade::default()
                },
            )
            .unwrap();
        assert_eq!(wait.kind, "cooling");
        let open = core.invest().trades("").unwrap().approved[0].clone();
        assert!(open.cooling);
        assert_eq!(open.reason.as_deref(), Some(reason));
        let sent = fake.trade_writes.lock().unwrap().last().unwrap().1.clone();
        assert_eq!(sent["fillPrice"], "30.4");
        assert_eq!(sent["reason"], reason);

        // After the wait: recorded, and the book is read again.
        let reads = *fake.ledger_reads.lock().unwrap();
        let done = core
            .invest()
            .record_trade(&id, &RecordTrade::default())
            .unwrap();
        assert_eq!(done.kind, "done");
        assert!(*fake.ledger_reads.lock().unwrap() > reads);
        assert_eq!(core.invest().trades("").unwrap().done[0].id, id);
        assert!(matches!(
            core.invest().cancel_trade(&id),
            Err(CoreError::Rejected(c)) if c == "order_not_open"
        ));

        // Any other refusal is the server's code.
        let other = core.invest().draft_trade(&new("sell", "500")).unwrap();
        fake.bot_answers
            .lock()
            .unwrap()
            .push((400, serde_json::json!({ "error": "insufficient_position" })));
        assert!(matches!(
            core.invest().record_trade(&other, &RecordTrade::default()),
            Err(CoreError::Rejected(c)) if c == "insufficient_position"
        ));
        core.invest().cancel_trade(&other).unwrap();
        assert_eq!(core.invest().trades("").unwrap().closed[0].id, other);

        // A past trade: filed as a draft, then filled on its day.
        let past = |day: &str| NewPastTrade {
            account_id: "a1".into(),
            symbol: "VFV.TO".into(),
            asset_class: "etf".into(),
            side: "buy".into(),
            quantity: "3".into(),
            price: "140".into(),
            filled_on: Some(day.into()),
        };
        assert!(matches!(
            core.invest().record_past_trade(&past("2099-01-01")),
            Err(CoreError::Rejected(c)) if c == "invalid_date"
        ));
        core.invest()
            .record_past_trade(&past("2026-11-02"))
            .unwrap();
        let fill = fake.trade_writes.lock().unwrap().last().unwrap().1.clone();
        assert_eq!(fill["action"], "import-fill");
        assert_eq!(fill["filledAt"], "2026-11-02");
        assert_eq!(core.invest().trades("").unwrap().done[0].origin, "import");

        // A dividend needs a holding there.
        assert!(matches!(
            core.invest().record_dividend("a1", "XEQT.TO", "12.40"),
            Err(CoreError::Rejected(c)) if c == "position_not_found"
        ));

        // The watchlist, a recurring contribution, a saved scenario.
        core.invest().watch("vfv.to", "etf").unwrap();
        assert!(matches!(
            core.invest().watch("VFV.TO", "etf"),
            Err(CoreError::Rejected(c)) if c == "already_watched"
        ));
        let watched = core.invest().trades("").unwrap().watchlist[0].clone();
        assert_eq!((watched.symbol.as_str(), watched.held), ("VFV.TO", false));
        core.invest().unwatch(&watched.id).unwrap();
        assert_eq!(core.invest().trades("").unwrap().watchlist.len(), 0);

        core.invest()
            .save_recurring(&RecurringInput {
                id: None,
                account_id: "a1".into(),
                amount: "250".into(),
                cadence: "monthly".into(),
                next_run_on: Some("2026-12-15".into()),
                enabled: true,
            })
            .unwrap();
        let saved = core.invest().trades("").unwrap().recurring[0].clone();
        assert_eq!(
            (saved.amount.as_str(), saved.currency.as_str()),
            ("250.00", "CAD")
        );
        let ops = core.db().pending_row_ops().unwrap();
        let op = ops
            .iter()
            .filter(|op| op.table == "invest_recurring_contributions" && op.row_id == saved.id)
            .max_by_key(|op| op.seq)
            .unwrap();
        let row: serde_json::Value = serde_json::from_str(&op.body).unwrap();
        assert_eq!(row["anchor_day"], 15);
        // Pausing it leaves its day alone.
        core.invest()
            .save_recurring(&RecurringInput {
                id: Some(saved.id.clone()),
                account_id: "a1".into(),
                amount: "250".into(),
                cadence: "monthly".into(),
                next_run_on: None,
                enabled: false,
            })
            .unwrap();
        let ops = core.db().pending_row_ops().unwrap();
        let op = ops
            .iter()
            .filter(|op| op.table == "invest_recurring_contributions" && op.row_id == saved.id)
            .max_by_key(|op| op.seq)
            .unwrap();
        let row: serde_json::Value = serde_json::from_str(&op.body).unwrap();
        assert_eq!(row["next_run_on"], "2026-12-15");
        assert_eq!(row["anchor_day"], 15);
        let saved = core.invest().trades("").unwrap().recurring[0].clone();
        assert!(!saved.enabled);
        assert_eq!(saved.next_run_on, "2026-12-15");

        let shocks = [Shock {
            symbol: "ALL".into(),
            pct: "-20".into(),
            fx: false,
        }];
        core.invest().save_scenario("A bad year", &shocks).unwrap();
        let kept = core.invest().trades("").unwrap().scenarios[0].clone();
        assert_eq!(kept.shocks, shocks);
        assert!(matches!(
            core.invest().stress(&[]),
            Err(CoreError::Rejected(c)) if c == "invalid_shock"
        ));
    }

    #[cfg(feature = "tally")]
    #[test]
    fn a_crisis_turn_never_leaves_the_device_and_a_reply_lands_as_filed() {
        use crate::tally::{ServerSuggestion, ServerTally};
        let fake = Fake::new();
        *fake.tally.lock().unwrap() = ServerTally {
            suggestions: vec![
                ServerSuggestion {
                    id: "s1".into(),
                    kind: "goal".into(),
                    title: "Save for a house".into(),
                    title_fr: Some("Épargner pour une maison".into()),
                    payload: serde_json::json!({}),
                    created_at: "2026-11-20T00:00:00Z".into(),
                },
                ServerSuggestion {
                    id: "s2".into(),
                    kind: "watchlist".into(),
                    title: "Watch VFV.TO".into(),
                    title_fr: None,
                    payload: serde_json::json!({}),
                    created_at: "2026-11-19T00:00:00Z".into(),
                },
            ],
            ..ServerTally::default()
        };
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        assert_eq!(
            core.invest().tally("fr").unwrap().suggestions[0].title,
            "Épargner pour une maison"
        );

        // A crisis signal: nothing is sent, in either language.
        for text in ["I want to kill myself", "je veux mourir"] {
            let sent = core.invest().tally_send(None, text, "en").unwrap();
            assert_eq!((sent.kind.as_str(), sent.thread_id), ("crisis", None));
        }
        assert!(fake.ai_calls.lock().unwrap().is_empty());

        // A portfolio question goes, and the thread is read back as filed.
        let sent = core
            .invest()
            .tally_send(None, "How big is XEQT?", "en")
            .unwrap();
        assert_eq!(sent.kind, "reply");
        let thread = sent.thread_id.unwrap();
        let messages = core.invest().tally_messages(&thread, "fr").unwrap();
        assert_eq!(messages.len(), 2);
        assert_eq!(
            messages[1].text,
            "XEQT représente 32 % de votre portefeuille."
        );
        assert!(messages[1].can_undo);
        core.invest()
            .tally_react(&thread, &messages[1].id, "helpful")
            .unwrap();
        assert!(matches!(
            core.invest().tally_react(&thread, &messages[1].id, "love"),
            Err(CoreError::Rejected(c)) if c == "unknown_reaction"
        ));
        assert!(matches!(
            core.invest().tally_send(Some(&thread), "   ", "en"),
            Err(CoreError::Rejected(c)) if c == "empty_message"
        ));

        // The inbox: accepting goes to invest-bot, dismissing patches it.
        core.invest().accept_suggestion("s1").unwrap();
        let accepted = fake.trade_writes.lock().unwrap().last().unwrap().clone();
        assert_eq!(accepted.0, "accept-suggestion");
        core.invest().dismiss_suggestion("s2").unwrap();
        // The fake's s1 is still pending there, as a server that refused
        // to mark it would be; the device shows what the server holds.
        let left: Vec<String> = core
            .invest()
            .tally("en")
            .unwrap()
            .suggestions
            .into_iter()
            .map(|x| x.id)
            .collect();
        assert_eq!(left, ["s1"]);
    }

    #[cfg(feature = "tally")]
    #[test]
    fn tally_on_the_device_keeps_her_words_here_and_never_a_crisis_turn() {
        use crate::assistant::is_local_thread;
        let (core, fake) = signed_in();
        assert_eq!(core.assistant_brain().unwrap(), "dutiva");
        // On the server's mind, no turn is built here.
        assert!(matches!(
            core.assistant_turn(None, "How big is XEQT?", "en"),
            Err(CoreError::Rejected(c)) if c == "dutiva_brain"
        ));
        assert!(matches!(
            core.set_assistant_brain("own"),
            Err(CoreError::Rejected(c)) if c == "no_own_model"
        ));
        assert!(matches!(
            core.set_assistant_brain("phone"),
            Err(CoreError::Rejected(c)) if c == "unknown_brain"
        ));
        core.set_assistant_brain("device").unwrap();

        // The server is never asked: the app runs the device's model.
        assert!(matches!(
            core.invest().tally_send(None, "How big is XEQT?", "en"),
            Err(CoreError::Rejected(c)) if c == "device_brain"
        ));
        let turn = core.assistant_turn(None, "How big is XEQT?", "fr").unwrap();
        assert_eq!(turn.kind, "turn");
        assert_eq!(turn.lines.first().unwrap().role, "system");
        assert!(turn.lines[0].content.contains("Répondez en français"));
        assert_eq!(turn.lines.last().unwrap().content, "How big is XEQT?");
        let thread = turn.thread_id.clone().unwrap();
        assert!(is_local_thread(&thread));

        // Its reply lands in a conversation kept on this device only.
        let reply = core
            .assistant_answer(
                &thread,
                turn.message_id.as_deref().unwrap(),
                "<think>sum</think>About a third.",
            )
            .unwrap();
        assert_eq!(reply.text, "About a third.");
        let listed = core.invest().tally("en").unwrap().threads;
        assert!(listed.iter().any(|t| t.id == thread && t.on_device));
        let messages = core.invest().tally_messages(&thread, "en").unwrap();
        assert_eq!(
            messages.iter().map(|m| m.text.as_str()).collect::<Vec<_>>(),
            ["How big is XEQT?", "About a third."]
        );
        assert!(fake.ai_calls.lock().unwrap().is_empty());

        // The next turn sees the conversation; a model that can't answer
        // gives the words back.
        let next = core
            .assistant_turn(Some(&thread), "And VTI?", "en")
            .unwrap();
        assert_eq!(next.lines.len(), 4);
        assert_eq!(
            core.assistant_take_back(&thread, next.message_id.as_deref().unwrap())
                .unwrap(),
            "And VTI?"
        );
        // An empty reply takes the words back too.
        let empty = core.assistant_turn(Some(&thread), "Hm?", "en").unwrap();
        assert!(matches!(
            core.assistant_answer(&thread, empty.message_id.as_deref().unwrap(), "<think>x</think>"),
            Err(CoreError::Server(c)) if c == "local_empty"
        ));
        assert_eq!(
            core.invest().tally_messages(&thread, "en").unwrap().len(),
            2
        );

        // A crisis turn reaches no model and, with no fixed reply of
        // Tally's, keeps nothing: in the thread as in a new one.
        let crisis = core
            .assistant_turn(Some(&thread), "I want to kill myself", "en")
            .unwrap();
        assert_eq!((crisis.kind.as_str(), crisis.lines.len()), ("crisis", 0));
        assert!(crisis.thread_id.is_none() && crisis.safety_reply.is_none());
        let fresh = core
            .assistant_turn(None, "I want to kill myself", "en")
            .unwrap();
        assert_eq!(fresh.kind, "crisis");
        assert_eq!(
            core.invest().tally_messages(&thread, "en").unwrap().len(),
            2
        );

        // Back on the server, the device's conversation stays here.
        core.set_assistant_brain("dutiva").unwrap();
        assert!(matches!(
            core.invest().tally_send(Some(&thread), "And VTI?", "en"),
            Err(CoreError::Rejected(c)) if c == "thread_on_device"
        ));
        assert!(matches!(
            core.invest().tally_interview(Some(&thread), "Hi", "en", "a1"),
            Err(CoreError::Rejected(c)) if c == "interview_on_server"
        ));
        core.forget_assistant_thread(&thread).unwrap();
        assert!(
            core.invest()
                .tally("en")
                .unwrap()
                .threads
                .iter()
                .all(|t| !t.on_device)
        );
    }

    #[cfg(all(feature = "tally", feature = "memory", feature = "agent"))]
    #[test]
    fn a_local_tallys_proposals_wait_in_the_queue_too_and_settle_from_either_side() {
        use crate::assistant::{CHAT_KEEP_MEMORY, CHAT_WATCH};
        let (core, _) = signed_in();
        core.set_assistant_brain("device").unwrap();
        let turn = core.assistant_turn(None, "Keep this", "en").unwrap();
        let thread = turn.thread_id.clone().unwrap();
        core.assistant_answer(
            &thread,
            turn.message_id.as_deref().unwrap(),
            "Noted.\nREMEMBER: Saves for a house by 2030\nWATCH: vfv.to",
        )
        .unwrap();
        // At `suggest`, asked.
        core.agent_ask().unwrap();
        let ps = core.agent_proposals().unwrap();
        let memory = ps.iter().find(|p| p.action == CHAT_KEEP_MEMORY).unwrap();
        let watch = ps.iter().find(|p| p.action == CHAT_WATCH).unwrap();
        assert_eq!(memory.kind, "record");
        assert_eq!(memory.args[0], "Saves for a house by 2030");
        // Kept from the queue: the same memory the card keeps.
        let before = core.memories().unwrap().len();
        assert_eq!(core.agent_approve(&memory.id).unwrap().state, "done");
        assert_eq!(core.memories().unwrap().len(), before + 1);
        // Dismissed on its card: withdrawn from the queue at the next look.
        let message = core.assistant_proposals(&thread).unwrap()[1]
            .message_id
            .clone();
        core.settle_assistant_proposal(&message, 1, false).unwrap();
        core.agent_ask().unwrap();
        assert!(
            core.agent_proposals()
                .unwrap()
                .iter()
                .all(|p| p.id != watch.id)
        );
        let states: Vec<String> = core
            .assistant_proposals(&thread)
            .unwrap()
            .into_iter()
            .map(|p| p.state)
            .collect();
        assert_eq!(states, ["kept", "dismissed"]);
    }

    #[cfg(all(feature = "tally", feature = "memory", feature = "agent"))]
    #[test]
    fn a_memory_proposal_never_acts_with_organize_autonomy() {
        let (core, _) = signed_in();
        core.set_assistant_brain("device").unwrap();
        let turn = core.assistant_turn(None, "Keep this", "en").unwrap();
        let thread = turn.thread_id.clone().unwrap();
        core.assistant_answer(
            &thread,
            turn.message_id.as_deref().unwrap(),
            "Noted.\nREMEMBER: Saves for a house by 2030",
        )
        .unwrap();
        core.agent_set_level("prepare").unwrap();
        core.agent_set_act("organize", true).unwrap();
        let before = core.memories().unwrap().len();
        let run = core.agent_run().unwrap();
        assert_eq!((run.proposed, run.done), (1, 0));
        assert_eq!(core.memories().unwrap().len(), before);
        let p = core.agent_proposals().unwrap().remove(0);
        assert_eq!((p.kind.as_str(), p.state.as_str()), ("record", "pending"));
    }

    #[cfg(all(feature = "tally", feature = "memory"))]
    #[test]
    fn a_local_tallys_proposals_apply_only_on_the_holders_say() {
        let (core, _) = signed_in();
        core.set_assistant_brain("device").unwrap();
        let turn = core
            .assistant_turn(None, "What should I keep in mind?", "en")
            .unwrap();
        let thread = turn.thread_id.clone().unwrap();
        let reply = core
            .assistant_answer(
                &thread,
                turn.message_id.as_deref().unwrap(),
                "You said you save for a house.\nREMEMBER: Saves for a house by 2030\nWATCH: vfv.to",
            )
            .unwrap();
        assert_eq!(reply.proposals.len(), 2);
        let messages = core.invest().tally_messages(&thread, "en").unwrap();
        assert_eq!(messages[1].text, "You said you save for a house.");
        let proposals = core.assistant_proposals(&thread).unwrap();
        assert_eq!(
            proposals
                .iter()
                .map(|p| (p.kind.as_str(), p.value.as_str(), p.state.as_str()))
                .collect::<Vec<_>>(),
            [
                ("memory", "Saves for a house by 2030", "open"),
                ("watch", "VFV.TO", "open")
            ]
        );
        // Nothing applied yet: no memory until the holder keeps it.
        let before = core.memories().unwrap().len();
        let reply = &proposals[0].message_id;
        core.settle_assistant_proposal(reply, 0, true).unwrap();
        let kept = core.memories().unwrap();
        assert_eq!(kept.len(), before + 1);
        assert!(kept.iter().any(|m| m.text == "Saves for a house by 2030"
            && m.confirmed
            && m.source == "model_proposed"));
        core.settle_assistant_proposal(reply, 1, false).unwrap();
        assert!(matches!(
            core.settle_assistant_proposal(reply, 1, true),
            Err(CoreError::Rejected(c)) if c == "proposal_settled"
        ));
        assert!(matches!(
            core.settle_assistant_proposal(reply, 5, true),
            Err(CoreError::Rejected(c)) if c == "proposal_not_found"
        ));
        let states: Vec<String> = core
            .assistant_proposals(&thread)
            .unwrap()
            .into_iter()
            .map(|p| p.state)
            .collect();
        assert_eq!(states, ["kept", "dismissed"]);
    }

    #[cfg(feature = "tally")]
    #[test]
    fn the_holders_own_model_keeps_their_key_for_its_address_only() {
        let (core, _) = signed_in();
        core.set_own_model(
            "https://openrouter.ai/api/v1",
            "google/gemma-4",
            Some("sk-or-test".into()),
        )
        .unwrap();
        let own = core.own_model().unwrap().unwrap();
        assert_eq!(
            (own.url.as_str(), own.has_key, own.cloud),
            ("https://openrouter.ai/api/v1", true, true)
        );
        core.set_assistant_brain("own").unwrap();
        // The same address keeps the key when none is typed.
        core.set_own_model("https://openrouter.ai/api/v1/", "google/gemma-4b", None)
            .unwrap();
        assert!(core.own_model().unwrap().unwrap().has_key);
        // Another address forgets the key; a public http one is refused.
        core.set_own_model("http://localhost:11434", "gemma4", None)
            .unwrap();
        let own = core.own_model().unwrap().unwrap();
        assert_eq!(
            (own.url.as_str(), own.has_key, own.cloud),
            ("http://localhost:11434/v1", false, false)
        );
        assert!(matches!(
            core.set_own_model("http://api.openai.com/v1", "gpt", None),
            Err(CoreError::Rejected(c)) if c == "not_private"
        ));
        // Forgetting it puts Tally back on Dutiva's server.
        core.clear_own_model(false).unwrap();
        assert_eq!(core.assistant_brain().unwrap(), "dutiva");
        assert!(core.own_model().unwrap().is_none());
    }

    #[cfg(all(feature = "tally", feature = "journal"))]
    #[test]
    fn the_device_conversations_go_with_the_export_and_leave_with_sign_out() {
        let (core, fake) = signed_in();
        *fake.export_rows.lock().unwrap() = 1;
        core.set_assistant_brain("device").unwrap();
        let turn = core.assistant_turn(None, "How big is XEQT?", "en").unwrap();
        let thread = turn.thread_id.clone().unwrap();
        core.assistant_answer(&thread, turn.message_id.as_deref().unwrap(), "A third.")
            .unwrap();
        let copy: serde_json::Value = serde_json::from_str(&core.export_data().unwrap()).unwrap();
        let talks = &copy["on_this_device"]["tally_conversations"];
        assert_eq!(talks[0]["messages"][1]["content"], "A third.");
        core.sign_out().unwrap();
        assert!(core.db().assistant_threads().unwrap().is_empty());
    }

    #[cfg(all(feature = "journal", feature = "trades"))]
    #[test]
    fn invests_copy_has_the_tables_the_web_misses_and_erasing_goes_through_invest_bot() {
        let (core, fake) = signed_in();
        // The fake serves the export's reads once a test asks it to.
        *fake.export_rows.lock().unwrap() = 1;
        let copy: serde_json::Value = serde_json::from_str(&core.export_data().unwrap()).unwrap();
        for table in [
            "invest_orders",
            "invest_check_answers",
            "invest_thesis_events",
            "invest_chat_attachments",
            "invest_charters",
        ] {
            assert!(copy[table].is_array(), "{table}");
        }
        assert!(copy["on_this_device"]["money_feelings"].is_array());
        assert!(copy.get("portal_checkins").is_none());
        core.delete_account().unwrap();
        let erased = fake.trade_writes.lock().unwrap().last().unwrap().clone();
        assert_eq!(erased.0, "delete-account");
        assert!(
            erased.1["operationId"]
                .as_str()
                .is_some_and(|id| !id.is_empty())
        );
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[cfg(all(feature = "journal", feature = "trades"))]
    #[test]
    fn an_erasure_retry_uses_its_operation_receipt_when_the_session_is_gone() {
        let (core, fake) = signed_in();
        let operation = core.erasure_operation_id().unwrap();
        let mut session = load_session(&core.db()).unwrap().unwrap();
        session.expires_at = OffsetDateTime::now_utc().unix_timestamp() - 1;
        save_session(&core.db(), Some(&session)).unwrap();
        *fake.refresh_signed_out.lock().unwrap() = true;

        core.delete_account().unwrap();

        let calls = fake.trade_writes.lock().unwrap();
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].1["operationId"], serde_json::json!(operation));
        assert_eq!(fake.bot_tokens.lock().unwrap().as_slice(), [""]);
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[cfg(all(feature = "journal", feature = "trades"))]
    #[test]
    fn an_incomplete_invest_erasure_wipes_the_device_without_claiming_success() {
        let (core, fake) = signed_in();
        fake.bot_answers.lock().unwrap().push((
            502,
            serde_json::json!({
                "error": "delete_incomplete",
                "accountDeleted": true,
                "recovery": "server_cleanup_scheduled"
            }),
        ));
        assert!(matches!(
            core.delete_account(),
            Err(CoreError::Rejected(why)) if why == "delete_incomplete"
        ));
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[cfg(feature = "charter")]
    #[test]
    fn the_charter_is_read_on_sync_and_its_writes_go_through_the_server() {
        use crate::charter::{ServerCharter, ServerCharters, ServerDecision};
        let fake = Fake::new();
        let signed = |id: &str, version: i64| ServerCharter {
            id: id.into(),
            version,
            status: if version == 0 { "draft" } else { "signed" }.into(),
            body: serde_json::json!({
                "behaviour": { "precommitments": [
                    { "id": "p1", "drawdownPct": 20, "myWords": "I keep buying." },
                ] },
            }),
            change_reason: None,
            signed_at: None,
            signed_name: None,
            stress_edit: false,
            effective_at: None,
            confirmed_at: None,
            eval_state: (version > 0).then(|| "stress".into()),
            eval_detail: Some(serde_json::json!({ "precommitmentId": "p1", "drawdownPct": 21 })),
            last_evaluated_at: None,
            sync_revision: Some(1),
        };
        *fake.charters.lock().unwrap() = ServerCharters {
            charters: vec![signed("c1", 1), signed("d", 0)],
            decisions: vec![ServerDecision {
                id: "dec".into(),
                kind: "override".into(),
                what: "buy 10 SHOP.TO".into(),
                why: "…".into(),
                expected: None,
                check_at: Some("2026-01-01".into()),
                outcome: None,
                outcome_note: None,
                created_at: "2025-10-01T10:00:00Z".into(),
            }],
        };
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let v = core.invest().charter("").unwrap();
        assert_eq!(v.state, "stress");
        assert_eq!(v.fired.unwrap().words, "I keep buying.");
        assert_eq!(v.due, 1);

        assert!(matches!(
            core.invest().answer_decision("dec", "great", None),
            Err(CoreError::Rejected(c)) if c == "bad_outcome"
        ));
        core.invest()
            .answer_decision("dec", "partly", Some("  Slower than I hoped. "))
            .unwrap();
        let sent = fake.trade_writes.lock().unwrap().last().unwrap().1.clone();
        assert_eq!(sent["action"], "answer-decision");
        assert_eq!(sent["note"], "Slower than I hoped.");
        let answer_operation = sent["operationId"].as_str().unwrap().to_owned();
        assert_ne!(answer_operation, "");
        core.invest()
            .answer_decision("dec", "partly", Some("  Slower than I hoped. "))
            .unwrap();
        let retry = fake.trade_writes.lock().unwrap().last().unwrap().1.clone();
        assert_eq!(retry["operationId"], answer_operation);

        // A Charter is in force: signing the draft needs the reason.
        assert!(matches!(
            core.invest().sign_charter("d", "Sam", Some("tighter")),
            Err(CoreError::Rejected(c)) if c == "reason_required"
        ));
        assert!(matches!(
            core.invest().confirm_charter("c1"),
            Err(CoreError::Rejected(c)) if c == "nothing_waiting"
        ));
    }

    #[cfg(feature = "news")]
    #[test]
    fn headlines_are_read_on_sync_muting_goes_through_the_server_and_a_hard_day_hides_them() {
        use crate::news::{ServerHeadline, ServerNews};
        use crate::portfolio::{ServerPortfolio, ServerPosition};
        let fake = Fake::new();
        *fake.portfolio.lock().unwrap() = ServerPortfolio {
            positions: vec![ServerPosition {
                id: "p1".into(),
                account_id: "a1".into(),
                asset_class: "equity".into(),
                symbol: "SHOP.TO".into(),
                quantity: "10".into(),
                avg_cost: "100".into(),
                currency: "CAD".into(),
                target_weight_pct: None,
                last_price: None,
            }],
            ..ServerPortfolio::default()
        };
        let headline = |id: &str, symbol: &str, title: &str, source: &str| ServerHeadline {
            id: id.into(),
            symbol: symbol.into(),
            title: title.into(),
            url: format!("https://news.example/{id}?utm_source=feed"),
            source: Some(source.into()),
            published_at: Some("2026-11-22T13:00:00Z".into()),
            via_theme: None,
            kind: None,
        };
        *fake.news.lock().unwrap() = ServerNews {
            headlines: vec![
                headline("1", "SHOP.TO", "Shopify launches a new checkout", "CBC"),
                headline("2", "SHOP.TO", "Shopify opens a Montreal office", "Globe"),
                headline("3", "", "Bank of Canada holds its rate", "CBC"),
                headline("4", "OTHER", "Someone else's story", "CBC"),
            ],
            mutes: Vec::new(),
        };
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        // Before the first sync: nothing yet, and no failure.
        assert!(core.invest().news("", "", false).unwrap().empty);
        core.sync().unwrap();
        assert_eq!(*fake.news_asked.lock().unwrap(), ["SHOP.TO"]);
        let now = "2026-11-22T15:00:00-05:00";
        let v = core.invest().news("", now, false).unwrap();
        assert_eq!(v.scope, "owned");
        assert_eq!(v.days[0].when, "today");
        assert_eq!(v.days[0].rows.len(), 2);
        assert!(v.read_at.is_some());
        assert_eq!(
            v.days[0].rows[0].url.as_deref(),
            Some("https://news.example/1?utm_source=feed")
        );

        // Muting lands once the server has it, and hides the source.
        core.invest().mute_news_source(" Globe ").unwrap();
        let v = core.invest().news("", now, false).unwrap();
        assert_eq!(v.muted, ["Globe"]);
        assert_eq!(v.days[0].rows.len(), 1);
        assert_eq!(fake.news.lock().unwrap().mutes.len(), 1);
        // A failed write leaves the device as it was.
        *fake.mute_fails.lock().unwrap() = Some(CoreError::Offline);
        assert!(matches!(
            core.invest().mute_news_source("CBC"),
            Err(CoreError::Offline)
        ));
        assert_eq!(core.invest().news("", now, false).unwrap().muted, ["Globe"]);
        assert!(matches!(
            core.invest().mute_news_source("  "),
            Err(CoreError::Rejected(c)) if c == "source_required"
        ));
        core.invest().unmute_news_source("Globe").unwrap();
        assert_eq!(
            core.invest().news("", now, false).unwrap().muted,
            Vec::<String>::new()
        );
        // A sync keeps the server's mutes.
        core.sync().unwrap();
        assert_eq!(
            core.invest().news("", now, false).unwrap().muted,
            Vec::<String>::new()
        );

        // A holding's own list, its chip left off.
        let mine = core.invest().news("shop.to", now, false).unwrap();
        assert_eq!(mine.scope, "holding");
        assert!(mine.days[0].rows.iter().all(|r| r.symbol.is_none()));

        // An anxious day hides Today's headlines, not a holding's.
        core.invest()
            .set_money_feeling("2026-11-22", "anxious")
            .unwrap();
        core.invest().show_amounts_today("2026-11-22").unwrap();
        let v = core.invest().news("", now, false).unwrap();
        assert_eq!(v.hidden.as_deref(), Some("anxious"));
        assert_eq!(v.days, Vec::new());
        assert!(
            core.invest()
                .news("SHOP.TO", now, false)
                .unwrap()
                .hidden
                .is_none()
        );

        // Paywalled sources are a setting on this device.
        core.invest().set_show_paywalled(true).unwrap();
        assert!(
            core.invest()
                .news("SHOP.TO", now, false)
                .unwrap()
                .show_paywalled
        );
    }

    #[cfg(feature = "charter")]
    #[test]
    fn the_annual_review_starts_from_the_charter_in_force_and_signs_with_every_test_answered() {
        use crate::charter::{ServerCharter, ServerCharters, ServerDecision};
        let fake = Fake::new();
        let body = serde_json::json!({
            "governance": {
                "annualReview": "2026-12-01",
                "falsification": [
                    { "id": "f1", "text": "If the house fund falls behind two years running." },
                    { "id": "f2", "text": "  " },
                ],
            },
            "goals": [{ "id": "g1", "name": "House" }],
        });
        *fake.charters.lock().unwrap() = ServerCharters {
            charters: vec![ServerCharter {
                id: "c1".into(),
                version: 1,
                status: "signed".into(),
                body,
                change_reason: None,
                signed_at: Some("2025-12-01T10:00:00Z".into()),
                signed_name: Some("Sam".into()),
                stress_edit: false,
                effective_at: None,
                confirmed_at: None,
                eval_state: Some("in_policy".into()),
                eval_detail: Some(serde_json::json!({
                    "goals": [{ "id": "g1", "fundedRatio": 0.82, "requiredPct": 5.4, "basePct": 4.6, "status": "drifting" }],
                })),
                last_evaluated_at: None,
                sync_revision: Some(1),
            }],
            decisions: vec![ServerDecision {
                id: "r0".into(),
                kind: "review".into(),
                what: "Annual review".into(),
                why: "…".into(),
                expected: None,
                check_at: None,
                outcome: None,
                outcome_note: None,
                created_at: "2025-12-05T10:00:00Z".into(),
            }],
        };
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        // Due from thirty days before its day; the goal reads come along.
        let v = core.invest().charter("2026-11-22T12:00:00Z").unwrap();
        assert!(v.review_due);
        assert_eq!(v.goals[0].name, "House");
        assert_eq!(v.goals[0].funded_pct.as_deref(), Some("82"));
        assert!(
            !core
                .invest()
                .charter("2026-10-01T12:00:00Z")
                .unwrap()
                .review_due
        );

        let d = core
            .invest()
            .start_charter_draft("2026-11-22T12:00:00Z")
            .unwrap();
        assert_eq!(d.changed, Vec::<String>::new());
        let reason = "My goals moved and my tests held, so I keep the plan and sign it again for another year of the same rules.";
        // Every written test needs its answer; a blank one isn't a test.
        assert!(matches!(
            core.invest().sign_charter_review(&d.id, "Sam", Some(reason), &[]),
            Err(CoreError::Rejected(c)) if c == "review_incomplete"
        ));
        assert!(matches!(
            core.invest().sign_charter_review(&d.id, "Sam", Some(reason), &[("f1".into(), "maybe".into())]),
            Err(CoreError::Rejected(c)) if c == "review_incomplete"
        ));
        core.invest()
            .sign_charter_review(&d.id, "Sam", Some(reason), &[("f1".into(), "held".into())])
            .unwrap();
        let sent = fake.trade_writes.lock().unwrap().last().unwrap().1.clone();
        assert_eq!(sent["action"], "sign-charter");
        assert_eq!(
            sent["review"],
            serde_json::json!([{ "id": "f1", "result": "held" }])
        );
        let review_operation = sent["operationId"].as_str().unwrap().to_owned();
        assert_ne!(review_operation, "");
        assert!(sent["baseRevision"].is_i64());
        assert!(sent["body"].is_object());
        core.invest()
            .sign_charter_review(&d.id, "Sam", Some(reason), &[("f1".into(), "held".into())])
            .unwrap();
        let retry = fake.trade_writes.lock().unwrap().last().unwrap().1.clone();
        assert_eq!(retry["operationId"], review_operation);
    }

    #[cfg(feature = "charter")]
    #[test]
    fn a_charter_draft_is_started_written_offline_kept_through_a_sync_and_sent() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        assert!(core.invest().charter_draft(now).unwrap().is_none());
        assert!(matches!(
            core.invest().edit_charter_draft("set", "position.netWorth", "1", now),
            Err(CoreError::Rejected(c)) if c == "no_draft"
        ));
        // No Charter yet: the draft starts blank, on the server.
        let d = core.invest().start_charter_draft(now).unwrap();
        assert!(!d.ready);
        assert!(!d.unsent);
        assert_eq!(fake.charters.lock().unwrap().charters.len(), 1);
        // Starting again returns the same draft.
        assert_eq!(core.invest().start_charter_draft(now).unwrap().id, d.id);

        // An edit lands on the device at once, unsent.
        let v = core
            .invest()
            .edit_charter_draft("set", "position.takeHomeMonthly", "5 000", now)
            .unwrap();
        assert!(v.unsent);
        assert!(!v.conflicted);
        assert!(v.body.contains("\"takeHomeMonthly\":5000"));
        // A sync sends it first.
        core.sync().unwrap();
        let server = fake.charters.lock().unwrap().charters[0].body.clone();
        assert_eq!(server["position"]["takeHomeMonthly"], 5000.0);
        assert!(!core.invest().charter_draft(now).unwrap().unwrap().unsent);

        // Offline, an edit stays on the device through a sync that reads
        // the server's copy, and goes out with the next save.
        core.invest()
            .edit_charter_draft("set", "position.dependants", "2", now)
            .unwrap();
        *fake.charter_writes_fail.lock().unwrap() = true;
        core.sync().unwrap();
        assert!(matches!(
            core.invest().save_charter_draft(),
            Err(CoreError::Offline)
        ));
        *fake.charter_writes_fail.lock().unwrap() = false;
        let mid = core.invest().charter_draft(now).unwrap().unwrap();
        assert!(mid.unsent);
        assert!(!mid.conflicted);
        assert!(mid.body.contains("\"dependants\":2"));
        core.invest().save_charter_draft().unwrap();
        assert_eq!(
            fake.charters.lock().unwrap().charters[0].body["position"]["dependants"],
            2.0
        );
        let saved = core.invest().charter_draft(now).unwrap().unwrap();
        assert!(!saved.unsent);
        assert!(saved.body.contains("\"dependants\":2"));

        // Tally's interview carries the article; the server writes the
        // clauses she proposes.
        core.invest()
            .tally_interview(None, "Help me with my goals", "en", "a2")
            .unwrap();
        let sent = fake.ai_calls.lock().unwrap().last().unwrap().clone();
        assert_eq!(
            (sent["mode"].as_str(), sent["article"].as_str()),
            (Some("interview"), Some("a2"))
        );
        assert!(matches!(
            core.invest().tally_interview(None, "x", "en", "a11"),
            Err(CoreError::Rejected(c)) if c == "unknown_article"
        ));

        core.invest().discard_charter_draft().unwrap();
        assert!(core.invest().charter_draft(now).unwrap().is_none());
        assert_eq!(fake.charters.lock().unwrap().charters.len(), 0);
    }

    #[cfg(feature = "charter")]
    #[test]
    fn a_lost_charter_creation_response_replays_the_exact_operation() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        *fake.lose_next_charter_response.lock().unwrap() = true;
        assert!(matches!(
            core.invest().start_charter_draft(now),
            Err(CoreError::Offline)
        ));
        assert_eq!(fake.charters.lock().unwrap().charters.len(), 1);
        assert_eq!(fake.charter_operations.lock().unwrap().len(), 1);

        core.invest().start_charter_draft(now).unwrap();
        assert_eq!(fake.charters.lock().unwrap().charters.len(), 1);
        assert_eq!(fake.charter_operations.lock().unwrap().len(), 1);
    }

    #[cfg(feature = "charter")]
    #[test]
    fn a_lost_charter_draft_response_replays_the_exact_operation() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        core.invest().start_charter_draft(now).unwrap();
        core.invest()
            .edit_charter_draft("set", "position.takeHomeMonthly", "5 000", now)
            .unwrap();

        // The server admits the write but the answer never reaches the
        // device. Retrying must use the receipt, not write the draft twice.
        *fake.lose_next_charter_response.lock().unwrap() = true;
        assert!(matches!(
            core.invest().save_charter_draft(),
            Err(CoreError::Offline)
        ));
        let first_revision = fake.charters.lock().unwrap().charters[0].sync_revision;
        assert_eq!(fake.charter_operations.lock().unwrap().len(), 2);
        core.invest().save_charter_draft().unwrap();
        assert_eq!(fake.charter_operations.lock().unwrap().len(), 2);
        assert_eq!(
            fake.charters.lock().unwrap().charters[0].sync_revision,
            first_revision
        );
        assert_eq!(
            fake.charters.lock().unwrap().charters[0].body["position"]["takeHomeMonthly"],
            5000.0
        );
        assert!(!core.invest().charter_draft(now).unwrap().unwrap().unsent);
    }

    #[cfg(feature = "charter")]
    #[test]
    fn a_stale_charter_save_response_never_rolls_back_a_newer_server_row() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        core.invest().start_charter_draft(now).unwrap();
        core.invest()
            .edit_charter_draft("set", "position.takeHomeMonthly", "5 000", now)
            .unwrap();

        // The first write is admitted, then its response is lost. Before the
        // exact retry finishes, another write wins and a sync has already put
        // that newer server truth on this device.
        *fake.lose_next_charter_response.lock().unwrap() = true;
        assert!(matches!(
            core.invest().save_charter_draft(),
            Err(CoreError::Offline)
        ));
        let admitted_revision = fake.charters.lock().unwrap().charters[0]
            .sync_revision
            .unwrap();
        let newer_revision = admitted_revision + 1;
        let newer_body = {
            let mut revision_counter = fake.charter_revision.lock().unwrap();
            *revision_counter = newer_revision;
            let mut charters = fake.charters.lock().unwrap();
            charters.charters[0].body["position"]["takeHomeMonthly"] = serde_json::json!(7000.0);
            charters.charters[0].sync_revision = Some(newer_revision);
            charters.charters[0].body.clone()
        };
        {
            let db = core.store.lock().unwrap();
            db.conn
                .execute(
                    "UPDATE charters SET body = ?1, sync_revision = ?2",
                    rusqlite::params![newer_body.to_string(), newer_revision],
                )
                .unwrap();
        }

        // The exact receipt is for the older admitted revision. It is proof
        // the operation happened, not authority to move the device's newer
        // server truth backwards or discard the conflicted local copy.
        assert!(matches!(
            core.invest().save_charter_draft(),
            Err(CoreError::Rejected(c)) if c == "sync_conflict"
        ));
        let draft = core.invest().charter_draft(now).unwrap().unwrap();
        assert!(draft.unsent);
        assert!(draft.conflicted);
        assert!(draft.body.contains("\"takeHomeMonthly\":5000"));
        let (row_body, row_revision): (String, i64) = core
            .store
            .lock()
            .unwrap()
            .conn
            .query_row("SELECT body, sync_revision FROM charters", [], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })
            .unwrap();
        let row_body: serde_json::Value = serde_json::from_str(&row_body).unwrap();
        assert_eq!(row_body["position"]["takeHomeMonthly"], 7000.0);
        assert_eq!(row_revision, newer_revision);
    }

    #[cfg(feature = "charter")]
    #[test]
    fn a_newer_server_charter_draft_is_not_overwritten() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        core.invest().start_charter_draft(now).unwrap();
        core.invest()
            .edit_charter_draft("set", "position.takeHomeMonthly", "5 000", now)
            .unwrap();

        // Another device saves first. This device's body was made from the
        // older revision, so admission refuses it rather than replacing the
        // newer facts.
        {
            let mut charters = fake.charters.lock().unwrap();
            charters.charters[0].body["position"]["takeHomeMonthly"] = serde_json::json!(7000.0);
            charters.charters[0].sync_revision = Some(99);
            *fake.charter_revision.lock().unwrap() = 99;
        }
        assert!(matches!(
            core.invest().save_charter_draft(),
            Err(CoreError::Rejected(c)) if c == "sync_conflict"
        ));
        assert_eq!(
            fake.charters.lock().unwrap().charters[0].body["position"]["takeHomeMonthly"],
            7000.0
        );
        // The local edit is still held explicitly as unsent conflicted work;
        // it is neither dropped nor silently given overwrite authority.
        let draft = core.invest().charter_draft(now).unwrap().unwrap();
        assert!(draft.unsent);
        assert!(draft.body.contains("\"takeHomeMonthly\":5000"));
    }

    #[cfg(feature = "charter")]
    #[test]
    fn a_synced_newer_server_charter_draft_does_not_become_overwrite_authority() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        core.invest().start_charter_draft(now).unwrap();
        core.invest()
            .edit_charter_draft("set", "position.takeHomeMonthly", "5 000", now)
            .unwrap();
        {
            let mut charters = fake.charters.lock().unwrap();
            charters.charters[0].body["position"]["takeHomeMonthly"] = serde_json::json!(7000.0);
            charters.charters[0].sync_revision = Some(99);
            *fake.charter_revision.lock().unwrap() = 99;
        }

        // Sync reads the newer server row underneath the local edit. The edit
        // must keep the old base it was made from; otherwise the next save
        // would silently overwrite the newer server facts.
        core.sync().unwrap();
        assert!(matches!(
            core.invest().save_charter_draft(),
            Err(CoreError::Rejected(c)) if c == "sync_conflict"
        ));
        assert_eq!(
            fake.charters.lock().unwrap().charters[0].body["position"]["takeHomeMonthly"],
            7000.0
        );
        assert!(core.invest().charter_draft(now).unwrap().unwrap().unsent);
    }

    #[cfg(feature = "charter")]
    #[test]
    fn a_charter_draft_gone_elsewhere_keeps_unsent_work_until_it_is_discarded() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        core.invest().start_charter_draft(now).unwrap();
        core.invest()
            .edit_charter_draft("set", "position.takeHomeMonthly", "5 000", now)
            .unwrap();

        // Another device can sign or discard the same server draft before
        // this offline edit is admitted. The edit is conflicted work, not
        // noise to erase merely because its destination is gone.
        fake.charters.lock().unwrap().charters.clear();
        core.sync().unwrap();
        let draft = core.invest().charter_draft(now).unwrap().unwrap();
        assert!(draft.unsent);
        assert!(draft.conflicted);
        assert!(draft.body.contains("\"takeHomeMonthly\":5000"));
        assert!(matches!(
            core.invest().save_charter_draft(),
            Err(CoreError::Rejected(c)) if c == "sync_conflict"
        ));

        // Discarding is the safe explicit resolution once the server draft is
        // already gone: it drops only this device's unsent copy.
        core.invest().discard_charter_draft().unwrap();
        assert!(core.invest().charter_draft(now).unwrap().is_none());
    }

    #[cfg(feature = "charter")]
    #[test]
    fn a_charter_draft_signed_elsewhere_keeps_the_server_version_and_unsent_copy_separate() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        core.invest().start_charter_draft(now).unwrap();
        core.invest()
            .edit_charter_draft("set", "position.takeHomeMonthly", "5 000", now)
            .unwrap();
        let base = fake.charters.lock().unwrap().charters[0].sync_revision;

        // Signing elsewhere moves the same server row forward. The device's
        // Charter copy must remain that signed server truth while the older
        // offline edit stays a separate unsent working copy.
        {
            let mut charters = fake.charters.lock().unwrap();
            charters.charters[0].status = "signed".into();
            charters.charters[0].version = 1;
        }
        core.sync().unwrap();
        let status: String = core
            .store
            .lock()
            .unwrap()
            .conn
            .query_row("SELECT status FROM charters", [], |r| r.get(0))
            .unwrap();
        assert_eq!(status, "signed");
        let draft = core.invest().charter_draft(now).unwrap().unwrap();
        assert!(draft.unsent);
        assert!(draft.conflicted);
        assert!(draft.body.contains("\"takeHomeMonthly\":5000"));

        // Refining the conflicted copy must not lose the base it was made
        // from merely because the server row is no longer a draft.
        core.invest()
            .edit_charter_draft("set", "position.dependants", "2", now)
            .unwrap();
        let sidecar: String = core
            .store
            .lock()
            .unwrap()
            .conn
            .query_row(
                "SELECT value FROM meta WHERE key = 'charter.unsent_draft'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        let sidecar: serde_json::Value = serde_json::from_str(&sidecar).unwrap();
        assert_eq!(sidecar["base_revision"].as_i64(), base);
        assert!(
            sidecar["body"]["position"]["takeHomeMonthly"]
                .as_f64()
                .is_some()
        );

        core.invest().discard_charter_draft().unwrap();
        assert!(core.invest().charter_draft(now).unwrap().is_none());
        let status: String = core
            .store
            .lock()
            .unwrap()
            .conn
            .query_row("SELECT status FROM charters", [], |r| r.get(0))
            .unwrap();
        assert_eq!(status, "signed");
    }

    #[cfg(feature = "charter")]
    #[test]
    fn accepting_the_server_charter_draft_discards_only_the_conflicted_local_copy() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        core.invest().start_charter_draft(now).unwrap();
        core.invest()
            .edit_charter_draft("set", "position.takeHomeMonthly", "5 000", now)
            .unwrap();
        {
            let mut charters = fake.charters.lock().unwrap();
            charters.charters[0].body["position"]["takeHomeMonthly"] = serde_json::json!(7000.0);
            charters.charters[0].sync_revision = Some(99);
            *fake.charter_revision.lock().unwrap() = 99;
        }
        core.sync().unwrap();
        assert!(
            core.invest()
                .charter_draft(now)
                .unwrap()
                .unwrap()
                .conflicted
        );
        assert!(matches!(
            core.invest().save_charter_draft(),
            Err(CoreError::Rejected(c)) if c == "sync_conflict"
        ));

        // Further work on the conflicted copy never rewrites the newer
        // server draft held in the row underneath it.
        core.invest()
            .edit_charter_draft("set", "position.dependants", "2", now)
            .unwrap();
        let row_body: String = core
            .store
            .lock()
            .unwrap()
            .conn
            .query_row("SELECT body FROM charters", [], |r| r.get(0))
            .unwrap();
        let row_body: serde_json::Value = serde_json::from_str(&row_body).unwrap();
        assert_eq!(row_body["position"]["takeHomeMonthly"], 7000.0);
        assert_ne!(row_body["position"]["dependants"], 2.0);

        core.invest().accept_server_charter_draft().unwrap();
        let draft = core.invest().charter_draft(now).unwrap().unwrap();
        assert!(!draft.unsent);
        assert!(!draft.conflicted);
        assert!(draft.body.contains("\"takeHomeMonthly\":7000"));
        assert!(!draft.body.contains("\"takeHomeMonthly\":5000"));

        // The accepted server row is writable again from its current base.
        core.invest()
            .edit_charter_draft("set", "position.dependants", "2", now)
            .unwrap();
        core.invest().save_charter_draft().unwrap();
        assert_eq!(
            fake.charters.lock().unwrap().charters[0].body["position"]["dependants"],
            2.0
        );
    }

    #[cfg(feature = "charter")]
    #[test]
    fn a_pre_sidecar_unsent_charter_edit_survives_the_upgrade_sync() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        core.invest().start_charter_draft(now).unwrap();
        core.invest()
            .edit_charter_draft("set", "position.takeHomeMonthly", "5 000", now)
            .unwrap();

        // Before the sidecar representation, that edit lived in the draft row
        // itself. Simulate the upgraded cache exactly: dirty state remains,
        // the row carries the edit, and no sidecar exists yet.
        {
            let db = core.store.lock().unwrap();
            db.conn
                .execute(
                    "UPDATE charters SET body = json_set(body, '$.position.takeHomeMonthly', 5000.0)",
                    [],
                )
                .unwrap();
            db.conn
                .execute("DELETE FROM meta WHERE key = 'charter.unsent_draft'", [])
                .unwrap();
        }
        *fake.charter_writes_fail.lock().unwrap() = true;
        core.sync().unwrap();
        let draft = core.invest().charter_draft(now).unwrap().unwrap();
        assert!(draft.unsent);
        assert!(draft.body.contains("\"takeHomeMonthly\":5000"));

        *fake.charter_writes_fail.lock().unwrap() = false;
        core.invest().save_charter_draft().unwrap();
        assert_eq!(
            fake.charters.lock().unwrap().charters[0].body["position"]["takeHomeMonthly"],
            5000.0
        );
    }

    #[cfg(feature = "charter")]
    #[test]
    fn a_pre_revision_cached_charter_draft_cannot_write_blindly() {
        let fake = Fake::new();
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-22T12:00:00-05:00";
        core.invest().start_charter_draft(now).unwrap();
        core.invest()
            .edit_charter_draft("set", "position.takeHomeMonthly", "5 000", now)
            .unwrap();
        core.store
            .lock()
            .unwrap()
            .conn
            .execute(
                "UPDATE charters SET body = json_set(body, '$.position.takeHomeMonthly', 5000.0), sync_revision = NULL",
                [],
            )
            .unwrap();
        core.store
            .lock()
            .unwrap()
            .conn
            .execute("DELETE FROM meta WHERE key = 'charter.unsent_draft'", [])
            .unwrap();
        assert!(matches!(
            core.invest().save_charter_draft(),
            Err(CoreError::Rejected(c)) if c == "sync_conflict"
        ));
        assert_ne!(
            fake.charters.lock().unwrap().charters[0].body["position"]["takeHomeMonthly"],
            5000.0
        );
    }

    #[cfg(feature = "trades")]
    #[test]
    fn what_if_moves_the_holdings_and_a_currency_move_only_foreign_ones() {
        use crate::portfolio::{ServerFxRate, ServerPortfolio, ServerPosition, ServerPriceMark};
        use crate::trades::Shock;
        let fake = Fake::new();
        let position = |id: &str, symbol: &str, ccy: &str| ServerPosition {
            id: id.into(),
            account_id: "a1".into(),
            asset_class: "equity".into(),
            symbol: symbol.into(),
            quantity: "10".into(),
            avg_cost: "10".into(),
            currency: ccy.into(),
            target_weight_pct: None,
            last_price: None,
        };
        let mark = |symbol: &str, ccy: &str| ServerPriceMark {
            asset_class: "equity".into(),
            symbol: symbol.into(),
            source: "yahoo".into(),
            price: "10".into(),
            currency: Some(ccy.into()),
            quote_name: None,
            as_of: "2026-11-20T00:00:00Z".into(),
        };
        *fake.portfolio.lock().unwrap() = ServerPortfolio {
            positions: vec![
                position("p1", "SHOP.TO", "CAD"),
                position("p2", "AAPL", "USD"),
            ],
            prices: vec![mark("SHOP.TO", "CAD"), mark("AAPL", "USD")],
            fx: vec![ServerFxRate {
                from_ccy: "USD".into(),
                to_ccy: "CAD".into(),
                rate: "1.5".into(),
                as_of: "2026-11-20T00:00:00Z".into(),
            }],
            ..ServerPortfolio::default()
        };
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        // 100 cash + 100 SHOP + 150 AAPL; every holding down 20 %.
        let s = core
            .invest()
            .stress(&[Shock {
                symbol: "ALL".into(),
                pct: "-20%".into(),
                fx: false,
            }])
            .unwrap();
        assert_eq!(s.before.as_deref(), Some("350.00"));
        assert_eq!(s.after.as_deref(), Some("300.00"));
        assert_eq!(s.change.as_deref(), Some("-50.00"));
        assert_eq!(s.change_pct.as_deref(), Some("-14.3"));
        // The Canadian dollar up 25 %: only the US holding moves.
        let s = core
            .invest()
            .stress(&[Shock {
                symbol: "ALL".into(),
                pct: "25".into(),
                fx: true,
            }])
            .unwrap();
        let aapl = s.legs.iter().find(|l| l.symbol == "AAPL").unwrap();
        assert_eq!(aapl.after.as_deref(), Some("120.00"));
        let shop = s.legs.iter().find(|l| l.symbol == "SHOP.TO").unwrap();
        assert_eq!(shop.change.as_deref(), Some("0.00"));
    }

    #[cfg(feature = "checkups")]
    #[test]
    #[allow(clippy::too_many_lines)]
    fn check_ups_are_read_on_sync_and_answered_through_the_server() {
        use crate::checkups::{
            ServerAlert, ServerCheckAnswer, ServerCheckup, ServerCheckups, ServerGoal, ServerRule,
            ServerRun,
        };
        use crate::portfolio::{ServerPortfolio, ServerPosition};
        let fake = Fake::new();
        *fake.portfolio.lock().unwrap() = ServerPortfolio {
            positions: vec![
                ServerPosition {
                    id: "p1".into(),
                    account_id: "a1".into(),
                    asset_class: "equity".into(),
                    symbol: "SHOP.TO".into(),
                    quantity: "5".into(),
                    avg_cost: "100".into(),
                    currency: "CAD".into(),
                    target_weight_pct: None,
                    last_price: None,
                },
                ServerPosition {
                    id: "p2".into(),
                    account_id: "a1".into(),
                    asset_class: "etf".into(),
                    symbol: "XEQT.TO".into(),
                    quantity: "5".into(),
                    avg_cost: "30".into(),
                    currency: "CAD".into(),
                    target_weight_pct: None,
                    last_price: None,
                },
            ],
            ..ServerPortfolio::default()
        };
        *fake.checkups.lock().unwrap() = ServerCheckups {
            checkups: vec![ServerCheckup {
                id: "t1".into(),
                asset_class: "equity".into(),
                symbol: "SHOP.TO".into(),
                thesis: "Merchants keep moving online.".into(),
                thesis_fr: None,
                intent: "growth".into(),
                checks: serde_json::json!([{
                    "id": "c1", "bucket": "break", "addedAt": "2026-01-01T00:00:00Z",
                    "question": "Do its managers still expect growth?",
                }]),
                status: "healthy".into(),
                eval_detail: None,
                last_evaluated_at: Some("2026-11-19T06:00:00Z".into()),
                reaffirmed_at: None,
                broken_since: None,
                next_review: None,
                archetype: None,
                drivers: serde_json::Value::Null,
                expected_drawdown: None,
                not_betting_on: None,
                break_rules: serde_json::Value::Null,
                drift_rules: serde_json::Value::Null,
            }],
            answers: vec![ServerCheckAnswer {
                id: "ans1".into(),
                thesis_id: "t1".into(),
                check_id: "c1".into(),
                answer: "yes".into(),
                created_at: "2026-11-01T00:00:00Z".into(),
            }],
            goals: vec![ServerGoal {
                id: "g1".into(),
                title: "Keep cash at 10%".into(),
                metric: "cash_pct".into(),
                op: "gte".into(),
                target: "10".into(),
                deadline: None,
                status: "on_track".into(),
                observed: Some("11.8".into()),
                last_evaluated_at: Some("2026-11-19T06:00:00Z".into()),
            }],
            alerts: vec![ServerAlert {
                id: "s1".into(),
                symbol: Some("SHOP.TO".into()),
                title: "SHOP.TO fell 6% today".into(),
                body: None,
                title_fr: Some("SHOP.TO a reculé de 6 % aujourd'hui".into()),
                body_fr: None,
                status: "new".into(),
                created_at: "2026-11-20T06:00:00Z".into(),
            }],
            rules: vec![ServerRule {
                id: "r1".into(),
                name: "Big daily drop".into(),
                enabled: true,
                cadence: "daily".into(),
                rules: serde_json::json!([{
                    "id": "c1", "type": "signal", "severity": "alert",
                    "metric": "day_change_pct", "op": "lt", "value": -5,
                    "title": "Fell more than 5% today",
                }]),
                scope: serde_json::json!({ "watchlist": true, "symbols": [] }),
            }],
            runs: vec![ServerRun {
                id: "run1".into(),
                strategy_id: Some("r1".into()),
                status: "ok".into(),
                created_at: "2026-11-20T06:00:00Z".into(),
            }],
            ..ServerCheckups::default()
        };
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-20T12:00:00Z";
        let v = core.invest().checkups("en", now).unwrap();
        // Nothing of the thesis principles' structure yet: not ready.
        assert_eq!(v.checkups[0].shown, "not_ready");
        assert_eq!(v.waiting, 0);
        assert_eq!(v.goals[0].shown, "on_track");
        assert_eq!(v.alerts[0].text, "SHOP.TO fell 6% today");
        assert_eq!(
            core.invest().checkups("fr", now).unwrap().alerts[0].text,
            "SHOP.TO a reculé de 6 % aujourd'hui"
        );
        assert_eq!(v.rules[0].last_run_status.as_deref(), Some("ok"));
        // Holdings by state: the one without a check-up is not checked yet.
        let held: Vec<(&str, &str)> = v
            .held
            .iter()
            .map(|h| (h.symbol.as_str(), h.state.as_str()))
            .collect();
        assert_eq!(held, [("SHOP.TO", "not_ready"), ("XEQT.TO", "unscanned")]);

        // An answer goes to the server; the status it gives is kept.
        assert!(matches!(
            core.invest().answer_check("t1", "c1", "maybe"),
            Err(CoreError::Rejected(c)) if c == "invalid_answer"
        ));
        assert!(matches!(
            core.invest().answer_check("t1", "nope", "yes"),
            Err(CoreError::Rejected(c)) if c == "check_not_found"
        ));
        assert_eq!(
            core.invest().answer_check("t1", "c1", "no").unwrap(),
            "broken"
        );
        let c = &core.invest().checkups("en", "").unwrap().checkups[0];
        assert_eq!(c.checks[0].answer.as_deref(), Some("no"));

        // A question added; removing the reached one asks for a reason.
        core.invest()
            .add_check("t1", "Still profitable?", "drift")
            .unwrap();
        assert_eq!(
            core.invest().checkups("en", now).unwrap().checkups[0]
                .checks
                .len(),
            2
        );
        assert!(matches!(
            core.invest().remove_check("t1", "c1", None),
            Err(CoreError::Rejected(c)) if c == "rewrite_reason_required"
        ));
        core.invest()
            .remove_check("t1", "c1", Some("The business changed."))
            .unwrap();
        assert_eq!(
            core.invest().checkups("en", now).unwrap().checkups[0]
                .checks
                .len(),
            1
        );

        // Triage: dismissed leaves the list.
        core.invest().set_alert_status("s1", "dismissed").unwrap();
        assert_eq!(core.invest().checkups("en", now).unwrap().alerts.len(), 0);
        assert_eq!(fake.checkup_writes.lock().unwrap().len(), 5);

        // Signing out leaves nothing behind; Wellness has no check-ups.
        core.sign_out().unwrap();
        assert_eq!(core.invest().checkups("en", now).unwrap().checkups.len(), 0);
        let wellness_fake = Fake::new();
        *wellness_fake.wellness.lock().unwrap() = true;
        let wellness = Core::in_memory(Box::new(Shared(wellness_fake)));
        assert!(matches!(
            wellness.invest().checkups("en", now),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(feature = "checkups")]
    #[test]
    #[allow(clippy::too_many_lines, clippy::many_single_char_names)]
    fn a_check_up_is_finished_goals_and_topics_kept_and_its_history_read() {
        use crate::checkups::{
            CheckupInput, GoalInput, ServerCheckups, ServerGoal, ServerThesisEvent, ServerTopic,
            TopicInput,
        };
        use crate::thesis_spec::{CheckInput, DriverInput};
        let refused = |r: Result<String>, code: &str| {
            assert!(
                matches!(&r, Err(CoreError::Rejected(c)) if c == code),
                "expected {code}, got {r:?}"
            );
        };
        let fake = Fake::new();
        *fake.checkups.lock().unwrap() = ServerCheckups {
            goals: vec![ServerGoal {
                id: "g1".into(),
                title: "Keep cash at 10%".into(),
                metric: "cash_pct".into(),
                op: "gte".into(),
                target: "10".into(),
                deadline: None,
                status: "on_track".into(),
                observed: Some("11.8".into()),
                last_evaluated_at: Some("2026-11-19T06:00:00Z".into()),
            }],
            topics: vec![ServerTopic {
                id: "s1".into(),
                theme: "currency".into(),
                direction: "headwind".into(),
                symbols: serde_json::json!(["VTI"]),
                note: Some("The Canadian dollar".into()),
                last_reviewed_at: Some("2026-09-01T00:00:00Z".into()),
            }],
            ..ServerCheckups::default()
        };
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-20T12:00:00Z";
        assert_eq!(core.invest().thesis_archetypes()[0].archetype, "compounder");

        // Written with its structure: the kind of bet, what must go right,
        // the normal drop, the next review.
        let driver = |text: &str, category: &str| DriverInput {
            id: None,
            text: text.into(),
            category: category.into(),
            checkpoint_date: None,
        };
        let input = CheckupInput {
            asset_class: "equity".into(),
            symbol: "ASML".into(),
            thesis: "The only maker of EUV machines; chip makers keep buying.".into(),
            intent: "core".into(),
            archetype: Some("compounder".into()),
            drivers: vec![
                driver("The only EUV supplier", "durability"),
                driver("Chip makers keep spending", "growth"),
            ],
            drawdown_min: Some("20".into()),
            drawdown_max: Some("35".into()),
            review_kind: Some("earnings".into()),
            review_date: Some("2027-01-28".into()),
            ..CheckupInput::default()
        };
        refused(
            core.invest().save_checkup(&CheckupInput {
                archetype: Some("moonshot".into()),
                ..input.clone()
            }),
            "invalid_archetype",
        );
        refused(
            core.invest().save_checkup(&CheckupInput {
                drawdown_min: Some("40".into()),
                ..input.clone()
            }),
            "drawdown_range",
        );
        refused(
            core.invest().save_checkup(&CheckupInput {
                drivers: vec![driver("x", "growth"); 5],
                ..input.clone()
            }),
            "drivers_max",
        );
        refused(
            core.invest().save_checkup(&CheckupInput {
                review_kind: Some("someday".into()),
                ..input.clone()
            }),
            "review_kind",
        );
        let id = core.invest().save_checkup(&input).unwrap();
        let c = core.invest().checkups("en", now).unwrap();
        let c = c.checkups.iter().find(|c| c.id == id).unwrap();
        assert_eq!(c.archetype.as_deref(), Some("compounder"));
        assert_eq!(c.drivers.len(), 2);
        assert_eq!((c.drawdown_min, c.drawdown_max), (Some(20), Some(35)));
        assert_eq!(
            (c.review_date.as_deref(), c.review_from.as_deref()),
            (Some("2027-01-28"), Some("holder"))
        );
        // No questions yet: not ready, and it says what is left.
        assert_eq!(c.shown, "not_ready");
        let left: Vec<&str> = c
            .findings
            .iter()
            .filter(|f| f.error)
            .map(|f| f.id.as_str())
            .collect();
        assert_eq!(left, ["L4", "L7"]);
        let d1 = c.drivers[0].id.clone();
        let d2 = c.drivers[1].id.clone();

        // Its questions, each measured and tied to what it tests.
        let trigger = |bucket: &str, question: &str, driver: &str| CheckInput {
            id: None,
            bucket: bucket.into(),
            question: question.into(),
            label: None,
            driver_id: Some(driver.into()),
            metric: Some("Gross margin".into()),
            operator: Some("<".into()),
            threshold: Some("47".into()),
            unit: Some("%".into()),
            persistence: Some("2_consecutive_quarters".into()),
            source: Some("earnings_release".into()),
        };
        let save = |k: &CheckInput| {
            core.invest()
                .save_check(&id, k, None)
                .map(|()| String::new())
        };
        refused(
            save(&trigger("break", "Margin holds?", "nope")),
            "check_driver",
        );
        refused(
            save(&CheckInput {
                source: Some("rumour".into()),
                ..trigger("break", "Margin holds?", &d1)
            }),
            "check_source",
        );
        core.invest()
            .save_check(&id, &trigger("break", "Does the margin hold?", &d1), None)
            .unwrap();
        core.invest()
            .save_check(&id, &trigger("drift", "Do orders still grow?", &d2), None)
            .unwrap();
        core.invest()
            .save_check(
                &id,
                &trigger("drift", "Still the only supplier?", &d1),
                None,
            )
            .unwrap();
        let c = core.invest().checkups("en", now).unwrap();
        let c = c.checkups.iter().find(|c| c.id == id).unwrap();
        assert!(c.findings.iter().all(|f| !f.error), "{:?}", c.findings);
        assert_eq!(c.shown, "awaiting");
        let first = &c.checks[0];
        assert_eq!(
            (
                first.metric.as_deref(),
                first.threshold.as_deref(),
                first.persistence.as_deref()
            ),
            (
                Some("Gross margin"),
                Some("47"),
                Some("2_consecutive_quarters")
            )
        );
        // A question changed keeps its id; a cleared part goes.
        core.invest()
            .save_check(
                &id,
                &CheckInput {
                    id: Some(first.id.clone()),
                    unit: None,
                    threshold: Some("45".into()),
                    ..trigger("break", "Does the margin hold?", &d1)
                },
                None,
            )
            .unwrap();
        let c = core.invest().checkups("en", now).unwrap();
        let c = c.checkups.iter().find(|c| c.id == id).unwrap();
        assert_eq!(c.checks.len(), 3);
        assert_eq!(
            (
                c.checks[0].threshold.as_deref(),
                c.checks[0].unit.as_deref()
            ),
            (Some("45"), None)
        );
        refused(
            save(&CheckInput {
                id: Some("gone".into()),
                ..trigger("break", "x", &d1)
            }),
            "check_not_found",
        );

        // An edit sends only what moved; a driver kept keeps its id.
        let writes = fake.own_writes.lock().unwrap().len();
        let mut edit = input.clone();
        edit.id = Some(id.clone());
        edit.drivers = c
            .drivers
            .iter()
            .map(|d| DriverInput {
                id: Some(d.id.clone()),
                text: d.own_text.clone(),
                category: d.category.clone(),
                checkpoint_date: None,
            })
            .collect();
        core.invest().save_checkup(&edit).unwrap();
        assert_eq!(fake.own_writes.lock().unwrap().len(), writes);
        edit.not_betting_on = Some("China sales".into());
        edit.drawdown_max = Some("40".into());
        core.invest().save_checkup(&edit).unwrap();
        let (_, sent) = fake.own_writes.lock().unwrap().last().cloned().unwrap();
        let mut keys: Vec<&String> = sent.as_object().unwrap().keys().collect();
        keys.sort();
        assert_eq!(keys, ["expected_drawdown", "id", "not_betting_on"]);

        // Goals: written, changed (new criteria: not checked yet), gone.
        let goal = GoalInput {
            id: None,
            title: "Portfolio worth $50,000".into(),
            metric: "book_value".into(),
            op: "gte".into(),
            target: "50 000".into(),
            deadline: Some("2027-12-31".into()),
        };
        let save_goal = |g: &GoalInput| core.invest().save_goal(g);
        refused(
            save_goal(&GoalInput {
                title: " ".into(),
                ..goal.clone()
            }),
            "goal_title",
        );
        refused(
            save_goal(&GoalInput {
                metric: "luck".into(),
                ..goal.clone()
            }),
            "goal_metric",
        );
        refused(
            save_goal(&GoalInput {
                op: "eq".into(),
                ..goal.clone()
            }),
            "goal_op",
        );
        refused(
            save_goal(&GoalInput {
                target: "lots".into(),
                ..goal.clone()
            }),
            "goal_target",
        );
        refused(
            save_goal(&GoalInput {
                deadline: Some("next year".into()),
                ..goal.clone()
            }),
            "invalid_date",
        );
        let g = core.invest().save_goal(&goal).unwrap();
        let (_, sent_goal) = fake.own_writes.lock().unwrap().last().cloned().unwrap();
        assert_eq!(sent_goal["target"], serde_json::json!(50000));
        let v = core.invest().checkups("en", now).unwrap();
        let made = v.goals.iter().find(|x| x.id == g).unwrap();
        assert_eq!(
            (made.target.as_str(), made.shown.as_str()),
            ("50000", "unscanned")
        );
        // A new name alone keeps the verdict; a new target doesn't.
        let renamed = GoalInput {
            id: Some("g1".into()),
            title: "Cash at 10% or more".into(),
            metric: "cash_pct".into(),
            op: "gte".into(),
            target: "10".into(),
            deadline: None,
        };
        core.invest().save_goal(&renamed).unwrap();
        let (_, sent) = fake.own_writes.lock().unwrap().last().cloned().unwrap();
        assert!(sent.get("status").is_none());
        assert_eq!(
            core.invest().checkups("en", now).unwrap().goals[0].shown,
            "on_track"
        );
        core.invest()
            .save_goal(&GoalInput {
                target: "12,5".into(),
                ..renamed.clone()
            })
            .unwrap();
        let v = core.invest().checkups("en", now).unwrap();
        assert_eq!(
            (v.goals[0].target.as_str(), v.goals[0].shown.as_str()),
            ("12.5", "unscanned")
        );
        core.invest().delete_goal(&g).unwrap();
        assert!(
            !core
                .invest()
                .checkups("en", now)
                .unwrap()
                .goals
                .iter()
                .any(|x| x.id == g)
        );
        assert!(matches!(
            core.invest().delete_goal(&g),
            Err(CoreError::Rejected(c)) if c == "goal_not_found"
        ));

        // Topics: written, looked at, gone.
        let topic = TopicInput {
            id: None,
            theme: "economy".into(),
            direction: "monitor".into(),
            symbols: vec!["xeqt.to".into(), " ".into(), "XEQT.TO".into()],
            note: Some(" Interest rates ".into()),
        };
        refused(
            core.invest().save_topic(&TopicInput {
                theme: "weather".into(),
                ..topic.clone()
            }),
            "topic_theme",
        );
        refused(
            core.invest().save_topic(&TopicInput {
                direction: "sideways".into(),
                ..topic.clone()
            }),
            "topic_direction",
        );
        refused(
            core.invest().save_topic(&TopicInput {
                note: Some("n".repeat(201)),
                ..topic.clone()
            }),
            "topic_note",
        );
        let t = core.invest().save_topic(&topic).unwrap();
        let v = core.invest().checkups("en", now).unwrap();
        let made = v.topics.iter().find(|x| x.id == t).unwrap();
        assert_eq!(made.symbols, ["XEQT.TO"]);
        assert_eq!(made.note.as_deref(), Some("Interest rates"));
        core.invest().review_topic("s1").unwrap();
        let v = core.invest().checkups("en", now).unwrap();
        assert!(v.topics[0].last_reviewed_at.as_deref() > Some("2026-09-01T00:00:00Z"));
        core.invest().delete_topic(&t).unwrap();
        assert_eq!(core.invest().checkups("en", now).unwrap().topics.len(), 1);

        // Its history, read on every sync.
        fake.checkups.lock().unwrap().events = vec![
            ServerThesisEvent {
                id: "e2".into(),
                thesis_id: id.clone(),
                kind: "edited".into(),
                detail: serde_json::json!({ "fields": ["notBettingOn", "expectedDrawdown"] }),
                created_at: "2026-11-20T10:00:00Z".into(),
            },
            ServerThesisEvent {
                id: "e1".into(),
                thesis_id: id.clone(),
                kind: "filed".into(),
                detail: serde_json::json!({ "intent": "core" }),
                created_at: "2026-11-19T10:00:00Z".into(),
            },
        ];
        core.sync().unwrap();
        let h = core
            .invest()
            .checkup_history(&id, "fr", "2026-11-20T08:00:00-05:00")
            .unwrap();
        assert_eq!(h.len(), 2);
        assert_eq!(h[0].fields, ["notBettingOn", "expectedDrawdown"]);
        assert_eq!(h[1].intent.as_deref(), Some("core"));
        assert!(matches!(
            core.invest().checkup_history("nope", "en", ""),
            Err(CoreError::Rejected(c)) if c == "thesis_not_found"
        ));
        assert!(matches!(
            core.invest().checkup_history(&id, "en", "yesterday"),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(feature = "checkups")]
    #[test]
    #[allow(clippy::too_many_lines)]
    fn the_holder_writes_check_ups_accounts_and_alert_rules() {
        use crate::checkups::{
            CheckupInput, RuleConditionInput, RuleInput, ServerCheckup, ServerCheckups, ServerRule,
        };
        let refused = |r: Result<String>, code: &str| {
            assert!(
                matches!(&r, Err(CoreError::Rejected(c)) if c == code),
                "expected {code}, got {r:?}"
            );
        };
        let fake = Fake::new();
        *fake.checkups.lock().unwrap() = ServerCheckups {
            checkups: vec![ServerCheckup {
                id: "t1".into(),
                asset_class: "equity".into(),
                symbol: "SHOP.TO".into(),
                thesis: "Merchants keep moving online.".into(),
                thesis_fr: Some("Les marchands passent en ligne.".into()),
                intent: "growth".into(),
                checks: serde_json::json!([]),
                status: "broken".into(),
                eval_detail: None,
                last_evaluated_at: Some("2026-11-19T06:00:00Z".into()),
                reaffirmed_at: None,
                broken_since: Some("2026-11-19T06:00:00Z".into()),
                next_review: None,
                archetype: None,
                drivers: serde_json::Value::Null,
                expected_drawdown: None,
                not_betting_on: None,
                break_rules: serde_json::Value::Null,
                drift_rules: serde_json::Value::Null,
            }],
            rules: vec![ServerRule {
                id: "r1".into(),
                name: "Trim winners".into(),
                enabled: true,
                cadence: "weekly".into(),
                rules: serde_json::json!([{
                    "id": "o1", "type": "order_proposal", "side": "sell", "qty": 10,
                    "qtyUnit": "percent_of_position", "metric": "weight_pct", "op": "gt",
                    "value": 30, "title": "Over 30%",
                }]),
                scope: serde_json::json!({ "watchlist": true, "symbols": [] }),
            }],
            ..ServerCheckups::default()
        };
        let core = Core::in_memory(Box::new(Shared(fake.clone())));
        core.verify_code("m@example.ca", "123456").unwrap();
        core.sync().unwrap();
        let now = "2026-11-20T12:00:00Z";

        // A new check-up: the holder's words, a role, one per holding.
        let new = |symbol: &str, thesis: &str, intent: &str| CheckupInput {
            id: None,
            asset_class: "etf".into(),
            symbol: symbol.into(),
            thesis: thesis.into(),
            intent: intent.into(),
            ..CheckupInput::default()
        };
        refused(
            core.invest().save_checkup(&new("XEQT.TO", "  ", "core")),
            "checkup_text",
        );
        refused(
            core.invest()
                .save_checkup(&new("XEQT.TO", &"x".repeat(4001), "core")),
            "checkup_text",
        );
        refused(
            core.invest()
                .save_checkup(&new("XEQT.TO", "Whole world.", "moonshot")),
            "invalid_intent",
        );
        refused(
            core.invest()
                .save_checkup(&new("XE QT", "Whole world.", "core")),
            "invalid_symbol",
        );
        let id = core
            .invest()
            .save_checkup(&new(" xeqt.to ", " Whole world, one fund. ", "core"))
            .unwrap();
        let v = core.invest().checkups("en", now).unwrap();
        let c = v.checkups.iter().find(|c| c.id == id).unwrap();
        assert_eq!(
            (c.symbol.as_str(), c.thesis.as_str(), c.shown.as_str()),
            ("XEQT.TO", "Whole world, one fund.", "not_ready")
        );
        refused(
            core.invest()
                .save_checkup(&new("XEQT.TO", "Again.", "core")),
            "checkup_exists",
        );
        // The device didn't know: the server's one-per-holding still says so.
        let first = fake.checkups.lock().unwrap().checkups[0].clone();
        fake.checkups.lock().unwrap().checkups.push(ServerCheckup {
            id: "t9".into(),
            asset_class: "etf".into(),
            symbol: "VFV.TO".into(),
            ..first
        });
        refused(
            core.invest()
                .save_checkup(&new("VFV.TO", "S&P 500.", "core")),
            "checkup_exists",
        );

        // Changing one that is off track is a rewrite: it needs a reason.
        let rewrite = |reason: Option<&str>| CheckupInput {
            id: Some("t1".into()),
            asset_class: String::new(),
            symbol: String::new(),
            thesis: "Merchants keep moving online, and margins grow.".into(),
            intent: "growth".into(),
            reason: reason.map(str::to_owned),
            ..CheckupInput::default()
        };
        refused(
            core.invest().save_checkup(&rewrite(None)),
            "rewrite_reason_required",
        );
        refused(
            core.invest().save_checkup(&rewrite(Some("  "))),
            "rewrite_reason_required",
        );
        core.invest()
            .save_checkup(&rewrite(Some("Margins matter more now.")))
            .unwrap();
        let (table, sent) = fake.own_writes.lock().unwrap().last().cloned().unwrap();
        assert_eq!(table, "invest_theses");
        assert_eq!(sent["last_rewrite"]["reason"], "Margins matter more now.");
        let c = core.invest().checkups("fr", now).unwrap();
        let c = c.checkups.iter().find(|c| c.id == "t1").unwrap();
        // The French followed the English away.
        assert_eq!(c.thesis, "Merchants keep moving online, and margins grow.");
        // Nothing changed: nothing sent.
        let writes = fake.own_writes.lock().unwrap().len();
        core.invest().save_checkup(&rewrite(None)).unwrap();
        assert_eq!(fake.own_writes.lock().unwrap().len(), writes);
        // Deleted, with its questions.
        core.invest().delete_checkup(&id).unwrap();
        assert!(
            !core
                .invest()
                .checkups("en", now)
                .unwrap()
                .checkups
                .iter()
                .any(|c| c.id == id)
        );
        assert!(matches!(
            core.invest().delete_checkup(&id),
            Err(CoreError::Rejected(c)) if c == "thesis_not_found"
        ));

        // Accounts: kept elsewhere or practice, in CAD or USD, no cash yet.
        refused(
            core.invest().add_account("  ", "external", "CAD"),
            "account_name",
        );
        refused(
            core.invest()
                .add_account(&"n".repeat(81), "external", "CAD"),
            "account_name",
        );
        refused(
            core.invest().add_account("Margin", "live", "CAD"),
            "invalid_kind",
        );
        refused(
            core.invest().add_account("Euro", "external", "EUR"),
            "invalid_currency",
        );
        let a = core
            .invest()
            .add_account(" US cash ", "paper", "usd")
            .unwrap();
        let added = core.invest().accounts().unwrap();
        let added = added.iter().find(|x| x.id == a).unwrap();
        assert_eq!(
            (
                added.name.as_str(),
                added.kind.as_str(),
                added.currency.as_str()
            ),
            ("US cash", "paper", "USD")
        );
        core.invest().rename_account(&a, "US practice").unwrap();
        core.sync().unwrap();
        assert!(
            core.invest()
                .accounts()
                .unwrap()
                .iter()
                .any(|x| x.id == a && x.name == "US practice")
        );
        assert!(matches!(
            core.invest().rename_account("nope", "X"),
            Err(CoreError::AccountNotFound)
        ));

        // Alert rules: conditions on the holdings it watches.
        let cond = |metric: &str, op: &str, value: &str, value2: Option<&str>| RuleConditionInput {
            id: None,
            metric: metric.into(),
            op: op.into(),
            value: value.into(),
            value2: value2.map(str::to_owned),
            title: format!("{metric} {op} {value}"),
        };
        let rule = RuleInput {
            id: None,
            name: " SHOP swings ".into(),
            cadence: "daily".into(),
            enabled: true,
            watchlist: false,
            symbols: vec!["shop.to".into(), "SHOP.TO".into(), " ".into()],
            conditions: vec![
                cond("day_change_pct", "lt", "−5", None),
                cond("price", "between", "150", Some("200,5")),
            ],
        };
        let save = |r: &RuleInput| core.invest().save_rule(r).map(|()| String::new());
        let with = |f: &dyn Fn(&mut RuleInput)| {
            let mut r = rule.clone();
            f(&mut r);
            r
        };
        refused(save(&with(&|r| r.name = " ".into())), "rule_name");
        refused(
            save(&with(&|r| r.cadence = "hourly".into())),
            "invalid_cadence",
        );
        refused(save(&with(&|r| r.conditions.clear())), "rule_conditions");
        refused(
            save(&with(&|r| {
                r.conditions = vec![cond("price", "gt", "1", None); 7];
            })),
            "rule_conditions",
        );
        refused(
            save(&with(&|r| r.conditions[0].metric = "pe_ratio".into())),
            "rule_metric",
        );
        refused(
            save(&with(&|r| r.conditions[0].op = "eq".into())),
            "rule_op",
        );
        refused(
            save(&with(&|r| r.conditions[0].value = "abc".into())),
            "rule_value",
        );
        refused(
            save(&with(&|r| r.conditions[1].value2 = None)),
            "rule_value",
        );
        refused(
            save(&with(&|r| r.conditions[0].title = " ".into())),
            "rule_title",
        );
        refused(
            save(&with(&|r| r.symbols = vec!["SH OP".into()])),
            "invalid_symbol",
        );
        refused(save(&with(&|r| r.symbols.clear())), "rule_scope");
        // Cash is the whole book's: it needs no holding to watch.
        core.invest()
            .save_rule(&with(&|r| {
                r.name = "Idle cash".into();
                r.symbols.clear();
                r.conditions = vec![cond("cash_above", "gt", "5000", None)];
            }))
            .unwrap();
        core.invest().save_rule(&rule).unwrap();
        let (_, sent) = fake.own_writes.lock().unwrap().last().cloned().unwrap();
        assert_eq!(sent["rules"][0]["type"], "signal");
        assert_eq!(sent["rules"][0]["severity"], "alert");
        assert_eq!(sent["rules"][0]["value"], serde_json::json!(-5));
        assert_eq!(sent["rules"][1]["value2"], "200.5");
        assert!(sent["rules"][0].get("value2").is_none());
        assert_eq!(
            sent["scope"],
            serde_json::json!({ "watchlist": false, "symbols": ["SHOP.TO"] })
        );
        let v = core.invest().checkups("en", now).unwrap();
        let r = v.rules.iter().find(|r| r.name == "SHOP swings").unwrap();
        assert!(r.editable && r.enabled && !r.watchlist);
        assert_eq!(r.symbols, ["SHOP.TO"]);
        assert_eq!(
            (
                r.conditions[0].value.as_str(),
                r.conditions[1].value2.as_deref()
            ),
            ("-5", Some("200.5"))
        );

        // A change keeps a condition's id, so its alerts don't fire again.
        let kept = r.conditions[0].id.clone();
        core.invest()
            .save_rule(&RuleInput {
                id: Some(r.id.clone()),
                conditions: vec![RuleConditionInput {
                    id: Some(kept.clone()),
                    value: "-7".into(),
                    title: "Fell more than 7% today".into(),
                    ..cond("day_change_pct", "lt", "", None)
                }],
                ..rule.clone()
            })
            .unwrap();
        let v = core.invest().checkups("en", now).unwrap();
        let r = v.rules.iter().find(|r| r.name == "SHOP swings").unwrap();
        assert_eq!(r.conditions.len(), 1);
        assert_eq!(
            (r.conditions[0].id.as_str(), r.conditions[0].value.as_str()),
            (kept.as_str(), "-7")
        );
        core.invest().set_rule_enabled(&r.id, false).unwrap();
        assert!(
            !core
                .invest()
                .checkups("en", now)
                .unwrap()
                .rules
                .iter()
                .any(|x| x.id == r.id && x.enabled)
        );

        // A rule that drafts orders stays the web's to change; on, off and
        // delete work on any rule.
        let web = v.rules.iter().find(|r| r.id == "r1").unwrap();
        assert!(!web.editable);
        refused(
            save(&RuleInput {
                id: Some("r1".into()),
                ..rule.clone()
            }),
            "rule_not_editable",
        );
        core.invest().set_rule_enabled("r1", false).unwrap();
        core.invest().delete_rule("r1").unwrap();
        assert!(
            !core
                .invest()
                .checkups("en", now)
                .unwrap()
                .rules
                .iter()
                .any(|r| r.id == "r1")
        );
        assert!(matches!(
            core.invest().delete_rule("r1"),
            Err(CoreError::Rejected(c)) if c == "rule_not_found"
        ));

        // Wellness writes none of these.
        let wellness_fake = Fake::new();
        *wellness_fake.wellness.lock().unwrap() = true;
        let wellness = Core::in_memory(Box::new(Shared(wellness_fake)));
        assert!(matches!(
            wellness
                .invest()
                .save_checkup(&new("XEQT.TO", "Whole world.", "core")),
            Err(CoreError::InvalidMessage)
        ));
        assert!(matches!(
            wellness.invest().add_account("TFSA", "external", "CAD"),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(feature = "steady")]
    #[test]
    fn steadying_is_invest_s_alone_and_never_syncs() {
        let fake = Fake::new();
        let invest = Core::in_memory(Box::new(Shared(fake.clone())));
        let v = invest
            .invest()
            .set_money_feeling("2026-11-20", "anxious")
            .unwrap();
        assert!(v.amounts_hidden && !v.ask);
        assert!(matches!(
            invest.invest().set_money_feeling("2026-11-20", "fine"),
            Err(CoreError::InvalidCheckin)
        ));
        assert!(matches!(
            invest.invest().steady("20-11-2026"),
            Err(CoreError::InvalidCheckin)
        ));
        let wellness_fake = Fake::new();
        *wellness_fake.wellness.lock().unwrap() = true;
        let wellness = Core::in_memory(Box::new(Shared(wellness_fake)));
        assert!(matches!(
            wellness.invest().steady("2026-11-20"),
            Err(CoreError::InvalidCheckin)
        ));
        assert!(matches!(
            wellness.invest().set_steady_settings(false, false),
            Err(CoreError::InvalidCheckin)
        ));
    }

    #[cfg(feature = "voice")]
    #[test]
    fn the_member_s_own_voice_keeps_its_key_and_starts_switched_off() {
        let fake = Fake::new();
        *fake.wellness.lock().unwrap() = true;
        let phone = Core::in_memory(Box::new(Shared(fake)));
        assert_eq!(phone.wellness().own_voice().unwrap(), None);
        assert_eq!(phone.wellness().voice_server_voice("en").unwrap(), "");
        assert!(matches!(
            phone.wellness().set_own_voice_use(true, false),
            Err(CoreError::Rejected(c)) if c == "no_own_voice"
        ));
        phone
            .wellness()
            .set_own_voice(
                "https://openrouter.ai/api/v1/",
                Some("sk-or-member".into()),
                "openai/gpt-4o-mini-tts",
                "alloy",
                "",
            )
            .unwrap();
        let own = phone.wellness().own_voice().unwrap().unwrap();
        assert_eq!(own.url, "https://openrouter.ai/api/v1");
        assert_eq!(own.host, "openrouter.ai");
        assert!(own.has_key && !own.speak && !own.listen);
        // No listening model: her ears can't be turned on.
        assert!(matches!(
            phone.wellness().set_own_voice_use(true, true),
            Err(CoreError::Rejected(c)) if c == "no_model"
        ));
        phone.wellness().set_own_voice_use(true, false).unwrap();
        assert_eq!(
            phone.wellness().voice_server_voice("fr").unwrap(),
            crate::OWN_VOICE
        );
        // The same address keeps the key and the switches.
        phone
            .wellness()
            .set_own_voice(
                "https://openrouter.ai/api/v1",
                None,
                "openai/gpt-4o-mini-tts",
                "nova",
                "",
            )
            .unwrap();
        let own = phone.wellness().own_voice().unwrap().unwrap();
        assert!(own.has_key && own.speak && own.voice == "nova");
        // Another address: the key never follows, and both switches go off.
        phone
            .wellness()
            .set_own_voice("http://localhost:8880/v1", None, "kokoro", "af_heart", "")
            .unwrap();
        let own = phone.wellness().own_voice().unwrap().unwrap();
        assert!(!own.has_key && !own.speak);
        assert_eq!(phone.wellness().voice_server_voice("en").unwrap(), "");
        assert!(matches!(
            phone.wellness().set_own_voice("http://api.openai.com/v1", None, "tts-1", "", ""),
            Err(CoreError::Rejected(c)) if c == "not_private"
        ));
        phone.wellness().clear_own_voice().unwrap();
        assert_eq!(phone.wellness().own_voice().unwrap(), None);
        // Another product has no own voice.
        let invest = Core::in_memory(Box::new(Shared(Fake::new())));
        assert!(matches!(
            invest.wellness().own_voice(),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(feature = "memory")]
    #[test]
    fn a_memory_is_carried_as_its_words_alone_and_kept_only_as_a_copy() {
        let (phone, fake) = signed_in();
        let kept = phone.remember(&typed("Retire at 60")).unwrap();
        let here = phone
            .remember(&crate::NewMemory {
                device_only: true,
                ..typed("Only on this phone")
            })
            .unwrap();
        fake.propose("d1", "A draft from the assistant");
        phone.sync().unwrap();
        // Only what was confirmed, and never what was promised to stay here.
        assert_eq!(phone.carry_text(&kept).unwrap(), "Retire at 60");
        assert!(matches!(
            phone.carry_text("d1"),
            Err(CoreError::InvalidMemory)
        ));
        assert!(matches!(
            phone.carry_text(&here),
            Err(CoreError::InvalidMemory)
        ));
        // What arrives is cleaned, shown, and kept only as a copy.
        assert_eq!(
            crate::memory::carried_text("  Retire\r\nat 60\u{0007}  "),
            Some("Retire\nat 60".to_owned())
        );
        assert_eq!(crate::memory::carried_text(" \u{0000}\n "), None);
        let copy = phone.keep_carried(" Retire at 60 ", "goal", false).unwrap();
        let m = phone.memory(&copy).unwrap();
        assert_eq!(
            (m.text.as_str(), m.kind.as_str(), m.source.as_str()),
            ("Retire at 60", "goal", "imported")
        );
        assert!(m.confirmed && !m.assistant_may_read && !m.device_only);
        assert!(matches!(
            phone.keep_carried("   ", "fact", false),
            Err(CoreError::InvalidMemory)
        ));
        assert!(matches!(
            phone.keep_carried(&"x".repeat(4001), "fact", false),
            Err(CoreError::InvalidMemory)
        ));
        assert!(matches!(
            phone.keep_carried("Fine", "secret", false),
            Err(CoreError::InvalidMemory)
        ));
        let local = phone.keep_carried("Here only", "fact", true).unwrap();
        assert!(phone.memory(&local).unwrap().device_only);
    }

    #[cfg(feature = "journal")]
    #[test]
    fn stopping_all_sharing_lands_at_once_and_withdraws_each_page() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let a = phone.wellness().add_journal_entry("One").unwrap();
        let b = phone.wellness().add_journal_entry("Two").unwrap();
        phone.wellness().add_journal_entry("Private").unwrap();
        let item = phone
            .wellness()
            .add_record_item("provider", "Dr. Tremblay", None, None)
            .unwrap();
        phone.wellness().share_journal_entry(&a, true).unwrap();
        phone.wellness().share_journal_entry(&b, true).unwrap();
        phone.wellness().share_record_item(&item, true).unwrap();
        // A shared check-in counts too (S7), and stopping stops it.
        phone
            .wellness()
            .save_checkin("2026-11-10", Some(3), None, Some("A hard day."), None, true)
            .unwrap();
        phone.sync().unwrap();
        fake.embeds.lock().unwrap().clear();
        assert_eq!(phone.shared_with_mira_count().unwrap(), 4);
        assert_eq!(phone.stop_sharing_everything().unwrap(), 4);
        assert_eq!(phone.shared_with_mira_count().unwrap(), 0);
        assert_eq!(phone.stop_sharing_everything().unwrap(), 0);
        phone.sync().unwrap();
        let mut revoked: Vec<_> = fake.embeds.lock().unwrap().clone();
        revoked.sort();
        let mut want = vec![
            ("revoke".to_owned(), a),
            ("revoke".to_owned(), b),
            ("revoke".to_owned(), "2026-11-10".to_owned()),
        ];
        want.sort();
        assert_eq!(revoked, want);
        assert!(!fake.record.lock().unwrap()[&item].mira_shared);
        assert_eq!(
            fake.checkins.lock().unwrap()["2026-11-10"].mira_reads,
            Some(false)
        );
        assert!(
            fake.journal
                .lock()
                .unwrap()
                .values()
                .all(|e| e.shared_at.is_none())
        );
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_lost_journey_consent_response_does_not_reverse_a_later_choice() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);
        phone.set_journey_privacy("mood_chart", false).unwrap();
        *fake.journey_drop_response.lock().unwrap() = true;
        assert!(matches!(phone.sync(), Err(CoreError::Offline)));
        assert!(
            !fake
                .journey_privacy
                .lock()
                .unwrap()
                .as_ref()
                .unwrap()
                .mood_chart
        );
        *fake.journey_drop_response.lock().unwrap() = false;

        laptop.sync().unwrap();
        laptop.set_journey_privacy("mood_chart", true).unwrap();
        laptop.sync().unwrap();
        assert!(
            fake.journey_privacy
                .lock()
                .unwrap()
                .as_ref()
                .unwrap()
                .mood_chart
        );

        phone.sync().unwrap();
        assert!(
            fake.journey_privacy
                .lock()
                .unwrap()
                .as_ref()
                .unwrap()
                .mood_chart,
            "the retried original withdrawal must not reverse the later consent choice"
        );
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_stale_journey_switch_is_refused_and_another_part_still_syncs() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let laptop = wellness_device(&fake);

        // Establish a server-ordered true base both devices have seen.
        phone.set_journey_privacy("mood_chart", false).unwrap();
        phone.sync().unwrap();
        phone.set_journey_privacy("mood_chart", true).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        assert_eq!(
            fake.journey_revisions.lock().unwrap().get("mood_chart"),
            Some(&2)
        );

        // From that base, phone closes and reopens before laptop's stale close
        // reaches the server. The final admitted state is open.
        phone.set_journey_privacy("mood_chart", false).unwrap();
        phone.sync().unwrap();
        phone.set_journey_privacy("mood_chart", true).unwrap();
        phone.sync().unwrap();
        assert_eq!(
            fake.journey_revisions.lock().unwrap().get("mood_chart"),
            Some(&4)
        );

        laptop.set_journey_privacy("mood_chart", false).unwrap();
        laptop.set_journey_privacy("journal", false).unwrap();
        laptop.sync().unwrap();

        let privacy = fake.journey_privacy.lock().unwrap().clone().unwrap();
        assert!(
            privacy.mood_chart,
            "the stale close must not overwrite the reopened switch"
        );
        assert!(
            !privacy.journal,
            "the independent journal close still syncs"
        );
        assert!(!laptop.journey_privacy().unwrap().mood_chart);
        assert!(!laptop.journey_privacy().unwrap().journal);
        assert_eq!(
            fake.journey_revisions.lock().unwrap().get("mood_chart"),
            Some(&4),
            "a refused write must not advance the authoritative revision"
        );
        assert_eq!(
            fake.journey_revisions.lock().unwrap().get("journal"),
            Some(&1)
        );

        let (synced, error, base): (i64, Option<String>, Option<i64>) = laptop
            .db()
            .conn
            .query_row(
                "SELECT synced, error, server_revision FROM journey_privacy WHERE part = 'mood_chart'",
                [],
                |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
            )
            .unwrap();
        assert_eq!(synced, 0);
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(base, Some(2), "the held close is not silently rebased");
    }

    #[cfg(feature = "journal")]
    fn conflicted_journey_switch(fake: &std::sync::Arc<Fake>) -> (Core, Core) {
        let phone = wellness_device(fake);
        let laptop = wellness_device(fake);
        phone.set_journey_privacy("mood_chart", false).unwrap();
        phone.sync().unwrap();
        phone.set_journey_privacy("mood_chart", true).unwrap();
        phone.sync().unwrap();
        laptop.sync().unwrap();
        phone.set_journey_privacy("mood_chart", false).unwrap();
        phone.sync().unwrap();
        phone.set_journey_privacy("mood_chart", true).unwrap();
        phone.sync().unwrap();
        laptop.set_journey_privacy("mood_chart", false).unwrap();
        laptop.sync().unwrap();
        (phone, laptop)
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_conflicted_journey_switch_exposes_its_transport_state() {
        let fake = Fake::new();
        let (_phone, laptop) = conflicted_journey_switch(&fake);
        assert_eq!(
            laptop.wellness().journey_sync_error("mood_chart").unwrap(),
            Some("sync_conflict".to_owned())
        );
        assert_eq!(
            laptop.wellness().journey_sync_error("journal").unwrap(),
            None
        );
        assert!(laptop.wellness().journey_sync_error("everything").is_err());

        laptop
            .wellness()
            .journey_use_server_part("mood_chart")
            .unwrap();
        assert_eq!(
            laptop.wellness().journey_sync_error("mood_chart").unwrap(),
            None
        );
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_conflicted_journey_switch_keeps_the_authoritative_choice_for_resolution() {
        let fake = Fake::new();
        let (_phone, laptop) = conflicted_journey_switch(&fake);
        let (local_allowed, error, copy_read, copy_allowed, copy_revision): (
            i64,
            Option<String>,
            i64,
            Option<i64>,
            Option<i64>,
        ) = laptop
            .db()
            .conn
            .query_row(
                "SELECT allowed, error, server_copy_read, server_copy_allowed, server_copy_revision
                 FROM journey_privacy WHERE part = 'mood_chart'",
                [],
                |row| {
                    Ok((
                        row.get(0)?,
                        row.get(1)?,
                        row.get(2)?,
                        row.get(3)?,
                        row.get(4)?,
                    ))
                },
            )
            .unwrap();
        assert_eq!(local_allowed, 0);
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(copy_read, 1);
        assert_eq!(copy_allowed, Some(1));
        assert_eq!(copy_revision, Some(4));

        laptop
            .wellness()
            .journey_use_server_part("mood_chart")
            .unwrap();
        let state: (i64, i64, i64, Option<String>, Option<i64>, i64, Option<i64>) = laptop
            .db()
            .conn
            .query_row(
                "SELECT allowed, synced, revision, error, server_revision,
                        server_copy_read, server_copy_revision
                 FROM journey_privacy WHERE part = 'mood_chart'",
                [],
                |row| {
                    Ok((
                        row.get(0)?,
                        row.get(1)?,
                        row.get(2)?,
                        row.get(3)?,
                        row.get(4)?,
                        row.get(5)?,
                        row.get(6)?,
                    ))
                },
            )
            .unwrap();
        assert_eq!(state, (1, 1, 0, None, Some(4), 0, None));
        assert!(laptop.journey_privacy().unwrap().mood_chart);
        assert_eq!(
            fake.journey_revisions.lock().unwrap().get("mood_chart"),
            Some(&4)
        );
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_conflicted_journey_switch_can_be_kept_as_a_deliberate_new_operation() {
        let fake = Fake::new();
        let (_phone, laptop) = conflicted_journey_switch(&fake);
        let old_operation: String = laptop
            .db()
            .conn
            .query_row(
                "SELECT sync_op_id FROM journey_privacy WHERE part = 'mood_chart'",
                [],
                |row| row.get(0),
            )
            .unwrap();
        laptop
            .wellness()
            .journey_keep_local_part("mood_chart")
            .unwrap();
        let state: (i64, i64, Option<String>, Option<i64>, String, i64) = laptop
            .db()
            .conn
            .query_row(
                "SELECT allowed, revision, error, server_revision, sync_op_id, server_copy_read
                 FROM journey_privacy WHERE part = 'mood_chart'",
                [],
                |row| {
                    Ok((
                        row.get(0)?,
                        row.get(1)?,
                        row.get(2)?,
                        row.get(3)?,
                        row.get(4)?,
                        row.get(5)?,
                    ))
                },
            )
            .unwrap();
        assert_eq!(state.0, 0);
        assert_eq!(state.1, 2);
        assert_eq!(state.2, None);
        assert_eq!(state.3, Some(4));
        assert_ne!(state.4, old_operation);
        assert_eq!(state.5, 0);

        laptop.sync().unwrap();
        assert!(
            !fake
                .journey_privacy
                .lock()
                .unwrap()
                .clone()
                .unwrap()
                .mood_chart
        );
        assert_eq!(
            fake.journey_revisions.lock().unwrap().get("mood_chart"),
            Some(&5)
        );
        let state: (i64, Option<String>, Option<i64>) = laptop
            .db()
            .conn
            .query_row(
                "SELECT synced, error, server_revision FROM journey_privacy WHERE part = 'mood_chart'",
                [],
                |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
            )
            .unwrap();
        assert_eq!(state, (1, None, Some(5)));
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_further_conflicted_journey_choice_stays_marked_until_explicit_resolution() {
        let fake = Fake::new();
        let (_phone, laptop) = conflicted_journey_switch(&fake);
        let old_operation: String = laptop
            .db()
            .conn
            .query_row(
                "SELECT sync_op_id FROM journey_privacy WHERE part = 'mood_chart'",
                [],
                |row| row.get(0),
            )
            .unwrap();
        laptop.set_journey_privacy("mood_chart", true).unwrap();
        let (error, operation): (Option<String>, String) = laptop
            .db()
            .conn
            .query_row(
                "SELECT error, sync_op_id FROM journey_privacy WHERE part = 'mood_chart'",
                [],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .unwrap();
        assert_eq!(error.as_deref(), Some("sync_conflict"));
        assert_eq!(operation, old_operation);
        laptop
            .wellness()
            .journey_keep_local_part("mood_chart")
            .unwrap();
        laptop.sync().unwrap();
        assert!(
            fake.journey_privacy
                .lock()
                .unwrap()
                .clone()
                .unwrap()
                .mood_chart
        );
        assert_eq!(
            fake.journey_revisions.lock().unwrap().get("mood_chart"),
            Some(&5)
        );
    }

    #[cfg(feature = "journal")]
    #[test]
    fn accepting_an_open_journey_server_choice_reapplies_the_privacy_consequences() {
        let fake = Fake::new();
        let (_phone, laptop) = conflicted_journey_switch(&fake);
        laptop
            .wellness()
            .save_checkin("2026-12-22", Some(3), None, None, None, true)
            .unwrap();
        laptop.sync().unwrap();
        let before: i64 = laptop
            .db()
            .conn
            .query_row(
                "SELECT revision FROM checkins WHERE day = '2026-12-22'",
                [],
                |row| row.get(0),
            )
            .unwrap();
        laptop
            .wellness()
            .journey_use_server_part("mood_chart")
            .unwrap();
        let after: i64 = laptop
            .db()
            .conn
            .query_row(
                "SELECT revision FROM checkins WHERE day = '2026-12-22'",
                [],
                |row| row.get(0),
            )
            .unwrap();
        assert!(
            after > before,
            "opening the mood chart must requeue its check-in state"
        );
    }

    #[cfg(feature = "journal")]
    #[test]
    #[allow(clippy::too_many_lines)] // one end-to-end narrative across all four switches
    fn journey_switches_gate_what_mira_may_read_and_the_count_follows() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        assert_eq!(
            phone.journey_privacy().unwrap(),
            crate::account::JourneyPrivacy::all_allowed()
        );
        let page = phone.wellness().add_journal_entry("One").unwrap();
        phone.wellness().share_journal_entry(&page, true).unwrap();
        let event = phone
            .wellness()
            .add_record_item("event", "First walk", None, Some("2026-11-09"))
            .unwrap();
        let condition = phone
            .wellness()
            .add_record_item("condition", "Asthma", None, None)
            .unwrap();
        phone.wellness().share_record_item(&event, true).unwrap();
        phone
            .wellness()
            .share_record_item(&condition, true)
            .unwrap();
        phone
            .wellness()
            .save_checkin("2026-11-10", Some(3), None, Some("A hard day."), None, true)
            .unwrap();
        assert_eq!(phone.shared_with_mira_count().unwrap(), 4);
        phone.sync().unwrap();
        fake.embeds.lock().unwrap().clear();

        // Closing the mood chart withdraws the check-in from her index,
        // but the choice stays "Mira may read" here and on the server.
        phone.set_journey_privacy("mood_chart", false).unwrap();
        assert_eq!(phone.shared_with_mira_count().unwrap(), 3);
        assert!(!phone.journey_privacy().unwrap().mood_chart);
        phone.sync().unwrap();
        assert_eq!(
            fake.embeds.lock().unwrap().clone(),
            vec![("revoke".to_owned(), "2026-11-10".to_owned())]
        );
        assert!(
            phone
                .wellness()
                .checkin("2026-11-10")
                .unwrap()
                .unwrap()
                .mira_reads
        );
        assert_eq!(
            fake.checkins.lock().unwrap()["2026-11-10"].mira_reads,
            Some(true)
        );
        assert!(
            !fake
                .journey_privacy
                .lock()
                .unwrap()
                .as_ref()
                .unwrap()
                .mood_chart
        );
        // The switch is consent state, so another device closes it too.
        let laptop = wellness_device(&fake);
        laptop.sync().unwrap();
        assert!(!laptop.journey_privacy().unwrap().mood_chart);
        // Opening it again shares the check-in again, unasked.
        fake.embeds.lock().unwrap().clear();
        phone.set_journey_privacy("mood_chart", true).unwrap();
        assert_eq!(phone.shared_with_mira_count().unwrap(), 4);
        phone.sync().unwrap();
        assert_eq!(
            fake.embeds.lock().unwrap().clone(),
            vec![("index".to_owned(), "2026-11-10".to_owned())]
        );
        assert!(
            fake.journey_privacy
                .lock()
                .unwrap()
                .as_ref()
                .unwrap()
                .mood_chart
        );

        // Closing milestones withdraws the event from the column Mira
        // reads; the condition keeps its own switch, and the event's
        // choice stays as the member set it.
        fake.embeds.lock().unwrap().clear();
        phone.set_journey_privacy("milestones", false).unwrap();
        assert_eq!(phone.shared_with_mira_count().unwrap(), 3);
        phone.sync().unwrap();
        assert!(!fake.record.lock().unwrap()[&event].mira_shared);
        assert!(fake.record.lock().unwrap()[&condition].mira_shared);
        assert!(
            phone
                .wellness()
                .record_items()
                .unwrap()
                .iter()
                .find(|r| r.id == event)
                .unwrap()
                .mira_shared
        );
        phone.set_journey_privacy("milestones", true).unwrap();
        assert_eq!(phone.shared_with_mira_count().unwrap(), 4);
        phone.sync().unwrap();
        assert!(fake.record.lock().unwrap()[&event].mira_shared);

        // Closing the journal withdraws the page, and opening it again
        // indexes it again; the page keeps when it was shared.
        fake.embeds.lock().unwrap().clear();
        phone.set_journey_privacy("journal", false).unwrap();
        assert_eq!(phone.shared_with_mira_count().unwrap(), 3);
        phone.sync().unwrap();
        assert_eq!(
            fake.embeds.lock().unwrap().clone(),
            vec![("revoke".to_owned(), page.clone())]
        );
        assert!(phone.wellness().journal_entries().unwrap()[0].shared_with_mira);
        fake.embeds.lock().unwrap().clear();
        phone.set_journey_privacy("journal", true).unwrap();
        assert_eq!(phone.shared_with_mira_count().unwrap(), 4);
        phone.sync().unwrap();
        assert_eq!(
            fake.embeds.lock().unwrap().clone(),
            vec![("index".to_owned(), page)]
        );

        // An unknown part is refused, not stored.
        assert!(matches!(
            phone.set_journey_privacy("square", true),
            Err(CoreError::InvalidCheckin)
        ));
    }

    #[cfg(feature = "memory")]
    #[test]
    fn patterns_switch_withdraws_and_restores_only_what_it_withdrew() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let pattern = phone
            .remember(&crate::NewMemory {
                text: "Walks help me settle".into(),
                kind: "pattern".into(),
                assistant_may_read: true,
                ..crate::NewMemory::default()
            })
            .unwrap();
        let fact = phone
            .remember(&crate::NewMemory {
                text: "Prefers mornings".into(),
                kind: "fact".into(),
                assistant_may_read: true,
                ..crate::NewMemory::default()
            })
            .unwrap();
        let quiet = phone
            .remember(&crate::NewMemory {
                text: "Evenings are harder".into(),
                kind: "pattern".into(),
                assistant_may_read: false,
                ..crate::NewMemory::default()
            })
            .unwrap();
        phone.sync().unwrap();
        assert!(phone.memory(&pattern).unwrap().assistant_may_read);
        assert!(phone.memory(&fact).unwrap().assistant_may_read);
        assert!(!phone.memory(&quiet).unwrap().assistant_may_read);

        // Closing patterns withdraws the pattern Mira may read, and
        // nothing else: the fact keeps its consent, and the pattern
        // never shared stays unshared.
        phone.set_journey_privacy("patterns", false).unwrap();
        assert!(!phone.memory(&pattern).unwrap().assistant_may_read);
        assert!(phone.memory(&fact).unwrap().assistant_may_read);
        assert!(!phone.memory(&quiet).unwrap().assistant_may_read);
        phone.sync().unwrap();
        assert!(
            fake.memory(&pattern)
                .unwrap()
                .assistant_consent_at
                .is_none()
        );
        assert!(fake.memory(&fact).unwrap().assistant_consent_at.is_some());
        // The per-memory switch refuses while the part is closed.
        assert!(matches!(
            phone.set_memory_consent(&pattern, true),
            Err(CoreError::InvalidMemory)
        ));

        // Opening it again restores the pattern withdrawn, and only it.
        phone.set_journey_privacy("patterns", true).unwrap();
        assert!(phone.memory(&pattern).unwrap().assistant_may_read);
        assert!(!phone.memory(&quiet).unwrap().assistant_may_read);
        phone.sync().unwrap();
        assert!(
            fake.memory(&pattern)
                .unwrap()
                .assistant_consent_at
                .is_some()
        );
    }

    #[cfg(feature = "journal")]
    #[test]
    fn erasing_the_account_forgets_the_device_only_after_the_server_did() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        phone.wellness().add_journal_entry("Mine").unwrap();
        phone.delete_account().unwrap();
        assert_eq!(fake.functions.lock().unwrap()[0].0, "portal-account");
        assert_eq!(phone.wellness().journal_entries().unwrap(), Vec::new());
        assert_eq!(phone.signed_in_email().unwrap(), None);
        // Signed out now: nothing more can be erased, and nothing is lost.
        assert!(matches!(phone.delete_account(), Err(CoreError::SignedOut)));
        // The copy and the consent are online; the fake has no rows.
        let other = wellness_device(&fake);
        assert!(other.cloud_ai_consent().is_err());
    }

    #[cfg(all(feature = "journal", feature = "practice"))]
    #[test]
    fn the_review_desk_indexes_in_batches_while_each_one_helps() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        *fake.knowledge_pending.lock().unwrap() = 7;
        *fake.embed_per_batch.lock().unwrap() = 3;
        assert_eq!(phone.wellness().index_reviewed_knowledge().unwrap(), 0);
        assert_eq!(fake.functions.lock().unwrap().len(), 3);
        // The embedding model is down: one try, then what is left.
        *fake.knowledge_pending.lock().unwrap() = 4;
        *fake.embed_per_batch.lock().unwrap() = 0;
        fake.functions.lock().unwrap().clear();
        assert_eq!(phone.wellness().index_reviewed_knowledge().unwrap(), 4);
        assert_eq!(fake.functions.lock().unwrap().len(), 1);
        assert_eq!(
            fake.functions.lock().unwrap()[0].1,
            serde_json::json!({ "action": "knowledge_index" })
        );
    }

    #[cfg(all(feature = "mira", feature = "photo"))]
    #[test]
    fn photos_go_to_mira_downscaled_and_only_three() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        *fake.mira_reply.lock().unwrap() = REPLY.into();
        let mut png = Vec::new();
        image::DynamicImage::new_rgb8(2048, 1024)
            .write_to(&mut std::io::Cursor::new(&mut png), image::ImageFormat::Png)
            .unwrap();
        phone
            .wellness()
            .mira_send_with_photos("t1", "", "en", &[png.clone()], &mut |_| true)
            .unwrap();
        let sent = fake.mira_images.lock().unwrap().clone();
        assert_eq!(sent.len(), 1);
        assert!(sent[0].starts_with("data:image/jpeg;base64,"));
        let four = vec![png.clone(), png.clone(), png.clone(), png];
        assert!(matches!(
            phone.wellness().mira_send_with_photos("t1", "Hi", "en", &four, &mut |_| true),
            Err(CoreError::InvalidPhoto(c)) if c == "count"
        ));
        assert!(matches!(
            phone.wellness().rename_mira_thread("t1", &"x".repeat(81)),
            Err(CoreError::InvalidMessage)
        ));
    }

    #[cfg(all(feature = "guide", feature = "habits"))]
    #[test]
    fn the_provider_notes_hold_the_members_words_and_counts_only() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        let doc = phone
            .wellness()
            .add_guide_line("s9", None, "Ask about sleep", None)
            .unwrap();
        let other = phone
            .wellness()
            .add_guide_line("s1", None, "Mornings are slow", None)
            .unwrap();
        phone
            .wellness()
            .set_guide_line_provider(&doc, true)
            .unwrap();
        assert!(matches!(
            phone.wellness().set_guide_line_provider(&other, true),
            Err(CoreError::InvalidGuide)
        ));
        phone
            .wellness()
            .save_checkin("2026-11-10", Some(2), Some(4), Some("Tired"), None, true)
            .unwrap();
        phone
            .wellness()
            .save_checkin("2026-09-01", Some(5), None, Some("Too old"), None, true)
            .unwrap();
        let walk = phone.wellness().add_habit("Walk").unwrap();
        phone
            .wellness()
            .set_habit_done(&walk, "2026-11-09", true)
            .unwrap();
        let n = phone.wellness().provider_note("2026-11-11", 30).unwrap();
        assert_eq!(n.checkins, 1);
        assert_eq!(
            (n.mood_avg_tenths, n.energy_avg_tenths),
            (Some(20), Some(40))
        );
        assert_eq!(n.guide_lines, ["Ask about sleep"]);
        assert_eq!(n.notes, [("2026-11-10".to_owned(), "Tired".to_owned())]);
        assert_eq!(n.habits, [("Walk".to_owned(), 1)]);
        assert!(phone.wellness().provider_note("2026-11-11", 0).is_err());
        // The flag rides with the line.
        phone.sync().unwrap();
        assert!(fake.guide_lines.lock().unwrap()[&doc].provider_include);
    }

    #[cfg(feature = "practice")]
    #[test]
    fn a_review_decision_names_its_kind_action_and_a_note_to_send_back() {
        let fake = Fake::new();
        let phone = wellness_device(&fake);
        for (kind, action, note) in [
            ("source", "approve", None),
            ("topic", "delete", None),
            ("topic", "send_back", None),
            ("topic", "send_back", Some("x".repeat(501))),
        ] {
            assert!(matches!(
                phone
                    .wellness()
                    .review_knowledge_item(kind, "sleep", action, note.as_deref()),
                Err(CoreError::InvalidPractice)
            ));
        }
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl Core {
    /// Keeps Mira's line of the day when a reflection arrives, so the
    /// feed's moment can draw it without any further call (moments.rs).
    #[cfg_attr(not(feature = "mira"), allow(dead_code))]
    pub(crate) fn keep_mira_line(&self, today: &str, line: &str) -> Result<()> {
        self.db().meta_set("mira_line", Some(line))?;
        self.db().meta_set("mira_line_day", Some(today))
    }
}

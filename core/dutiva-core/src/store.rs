//! The encrypted on-device database.
//!
//! One `SQLCipher` file per signed-in product. The 32-byte key is generated
//! and held by the platform's secure store (Keychain, Keystore, libsecret);
//! the core never writes it anywhere.
//!
//! Two kinds of rows live here and never mix:
//! - **server rows** (`accounts`, `cash_events`): a copy of what the server
//!   holds, replaced wholesale on each sync. The client never edits them.
//! - **the outbox**: what the member did on this device that the server has
//!   not confirmed yet. Each entry carries the idempotency key the server
//!   uses to apply it exactly once.

use std::path::Path;
use std::sync::RwLock;

use rusqlite::{Connection, OptionalExtension, params};
#[cfg(feature = "economie")]
use sha2::Digest;

use crate::error::{CoreError, Result};

/// SQL generating one UUID-shaped unique identity per row. Sync callers
/// evaluate it once and store the result before the first server call;
/// retries never generate it again.
#[cfg(any(
    feature = "checkin",
    feature = "guide",
    feature = "habits",
    feature = "journal"
))]
pub(crate) const SQLITE_NEW_UUID: &str = "lower(
  substr(hex(randomblob(4)), 1, 8) || '-' ||
  substr(hex(randomblob(2)), 1, 4) || '-' ||
  substr(hex(randomblob(2)), 1, 4) || '-' ||
  substr(hex(randomblob(2)), 1, 4) || '-' ||
  substr(hex(randomblob(6)), 1, 12)
)";

/// Schema version this build writes. Derived from [`MIGRATIONS`]: adding a
/// migration is the only schema-version change.
const SCHEMA_VERSION: usize = MIGRATIONS.len();

const MIGRATIONS: &[&str] = &[
    // 1 — accounts, cash events, outbox, meta
    "
    CREATE TABLE accounts (
      id            TEXT PRIMARY KEY,
      name          TEXT NOT NULL,
      kind          TEXT NOT NULL,
      base_currency TEXT NOT NULL,
      cash_balance  TEXT NOT NULL,
      status        TEXT NOT NULL
    ) STRICT;
    CREATE TABLE cash_events (
      id            TEXT PRIMARY KEY,
      account_id    TEXT NOT NULL,
      kind          TEXT NOT NULL,
      amount        TEXT NOT NULL,
      currency      TEXT NOT NULL,
      balance_after TEXT NOT NULL,
      note          TEXT,
      created_at    TEXT NOT NULL
    ) STRICT;
    CREATE INDEX cash_events_by_account ON cash_events (account_id, created_at DESC);
    CREATE TABLE outbox (
      op_id      TEXT PRIMARY KEY,
      op         TEXT NOT NULL,
      account_id TEXT NOT NULL,
      cash_kind  TEXT NOT NULL,
      amount     TEXT NOT NULL,
      note       TEXT,
      created_at TEXT NOT NULL,
      state      TEXT NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'rejected')),
      error      TEXT,
      attempts   INTEGER NOT NULL DEFAULT 0
    ) STRICT;
    CREATE TABLE meta (
      key   TEXT PRIMARY KEY,
      value TEXT NOT NULL
    ) STRICT;
    ",
    // 2 — memories and their outbox (docs/specs/memory-record.md)
    include_str!("migrations/0002_memory.sql"),
    // 3 — the daily check-in (checkin.rs)
    include_str!("migrations/0003_checkin.sql"),
    // 4 — the field guide and the day's mode (guide.rs)
    include_str!("migrations/0004_guide.sql"),
    // 5 — the field guide's links and sign pairs
    include_str!("migrations/0005_guide_links.sql"),
    // 6 — habits
    include_str!("migrations/0006_habits.sql"),
    // 7 — a guide line in the provider notes
    include_str!("migrations/0007_guide_provider.sql"),
    // 8 — the journal, Your record and the Sunday letter
    include_str!("migrations/0008_journal.sql"),
    // 9 — a held crisis turn for Mira, one per thread (mira.rs)
    include_str!("migrations/0009_mira_unsent.sql"),
    // 10 — sensory load on the daily check-in (checkin.rs)
    include_str!("migrations/0010_checkin_sensory.sql"),
    // 11 — who may read a check-in (checkin.rs)
    include_str!("migrations/0011_checkin_visibility.sql"),
    // 12 — who can see your journey, per part (account.rs)
    include_str!("migrations/0012_journey_privacy.sql"),
    // 13 — Mira with the member's own model, kept here (local.rs)
    include_str!("migrations/0013_local_brain.sql"),
    // 14 — how the holder feels about money, on this device (steady.rs)
    include_str!("migrations/0014_steady.sql"),
    // 15 — the portfolio as the device last read it (portfolio.rs)
    include_str!("migrations/0015_portfolio.sql"),
    // 16 — check-ups as the device last read them (checkups.rs)
    include_str!("migrations/0016_checkups.sql"),
    // 17 — trades as the device last read them (trades.rs)
    include_str!("migrations/0017_trades.sql"),
    // 18 — Tally as the device last read her (tally.rs)
    include_str!("migrations/0018_tally.sql"),
    // 19 — the Charter as the device last read it (charter.rs)
    include_str!("migrations/0019_charter.sql"),
    // 20 — Tally's conversations on the device or the holder's own model
    // (tally_local.rs, now assistant.rs)
    include_str!("migrations/0020_tally_local.sql"),
    // 21 — headlines and muted sources as the device last read them
    // (news.rs)
    include_str!("migrations/0021_news.sql"),
    // 22 — one assistant on this device: Mira's and Tally's local
    // conversations in one pair of tables, the shared names (assistant.rs)
    include_str!("migrations/0022_assistant.sql"),
    // 23 — HR's organizations and records (hr_work.rs)
    include_str!("migrations/0023_hr.sql"),
    // 24 — Press's organizations and desk (press.rs)
    include_str!("migrations/0024_press.sql"),
    // 25 — Ops's organizations and records (ops.rs)
    include_str!("migrations/0025_ops.sql"),
    // 26 — Sentinel's organizations and estate (sentinel.rs)
    include_str!("migrations/0026_sentinel.sql"),
    // 27 — a candidate's own records and the job board (careers.rs)
    include_str!("migrations/0027_careers.sql"),
    // 28 — Library's items, collections and search (shelf.rs)
    include_str!("migrations/0028_shelf.sql"),
    // 29 — shelf@2: an item's manifest, and the chunks kept once (shelf.rs)
    include_str!("migrations/0029_shelf_pack.sql"),
    // 30 — shelf@2's transforms: how an item's stored stream was made
    // (shelf.rs, shelf_transform.rs)
    include_str!("migrations/0030_shelf_transform.sql"),
    // 31 — shelf@2's recompaction: which chunks it has tried (shelf.rs)
    include_str!("migrations/0031_shelf_recompact.sql"),
    // 32 — the `own` place: remote-held chunks, the mirror and the
    // forget queue (shelf_own.rs, ADR-0028 decision 14)
    include_str!("migrations/0032_shelf_own.sql"),
    // 33 — how much the assistant may do: its proposals and their log
    // (agent.rs, ADR-0034)
    include_str!("migrations/0033_agent.sql"),
    // 34 — a proposal put off ("Later") and its origin (agent.rs,
    // ADR-0034 amended)
    include_str!("migrations/0034_agent_later.sql"),
    // 35 — an alert rule's conditions and what it watches (checkups.rs)
    include_str!("migrations/0035_rule_conditions.sql"),
    // 36 — a check-up's structure and its history (checkups.rs,
    // thesis_spec.rs)
    include_str!("migrations/0036_checkup_spec.sql"),
    // 37 — Invest's calls and their track record (calls.rs, ADR-0036)
    include_str!("migrations/0037_invest_calls.sql"),
    // 38 — the member's topics, in the vault on the device (topics.rs,
    // ADR-0009)
    include_str!("migrations/0038_vault_topics.sql"),
    // 39 — milestones the member marked in Story (moments.rs, ADR-0009)
    include_str!("migrations/0039_vault_milestones.sql"),
    // 40 — generic member-owned row replication (row_sync.rs)
    include_str!("migrations/0040_row_sync.sql"),
    // 41 — bind organization proposals to the workspace in which they were filed.
    include_str!("migrations/0041_agent_organization.sql"),
    // 42 — versioned memory consent state and durable operation identities.
    include_str!("migrations/0042_memory_consent_v2.sql"),
    // 43 — the journey switches sync with the server (account.rs)
    include_str!("migrations/0043_journey_privacy_sync.sql"),
    // 44 — the chunks an `own` tomb is allowed to sweep (shelf_own.rs)
    include_str!("migrations/0044_shelf_own_tomb_chunks.sql"),
    // 45 — a pre-`own` collection's creation stamp is its sync stamp
    include_str!("migrations/0045_shelf_collection_stamps.sql"),
    // 46 — whether an `own` tomb has reached the mirror
    include_str!("migrations/0046_shelf_own_tomb_pushed.sql"),
    // 47 — a Press organization closing and its purge day (press.rs)
    include_str!("migrations/0047_press_org_closing.sql"),
    // 48 — Press's records keyed inside their organization (press.rs)
    include_str!("migrations/0048_press_records_org_key.sql"),
    // 49 — durable client operation identities for server-ordered row sync
    include_str!("migrations/0049_row_sync_operation_ids.sql"),
    // 50 — member-local journal days (journal.rs)
    include_str!("migrations/0050_journal_local_days.sql"),
    // 51 — durable client operation identities for journal sync
    include_str!("migrations/0051_journal_sync_operation_ids.sql"),
    // 52 — durable client operation identities for Your record sync
    include_str!("migrations/0052_record_sync_operation_ids.sql"),
    // 53 — durable client operation identities for habit and tick sync
    include_str!("migrations/0053_habit_sync_operation_ids.sql"),
    // 54 — durable client operation identities for check-in content and modes
    include_str!("migrations/0054_checkin_sync_operation_ids.sql"),
    // 55 — durable client operation identities for field-guide sync
    include_str!("migrations/0055_guide_sync_operation_ids.sql"),
    // 56 — durable client operation identities for journey-consent sync
    include_str!("migrations/0056_journey_sync_operation_ids.sql"),
    // 57 — server-owned revisions for Charter draft compare-writes
    include_str!("migrations/0057_charter_sync_revisions.sql"),
    // 58 — Charter unsent working copies are a meta sidecar, not row edits
    include_str!("migrations/0058_charter_unsent_sidecar.sql"),
    // 59 — durable approval-attempt markers for uncertain agent execution
    include_str!("migrations/0059_agent_apply_attempts.sql"),
    // 60 — durable hosted collection-sync state and exact operation envelopes
    include_str!("migrations/0060_library_hosted_collection_sync.sql"),
    // 61 — durable hosted object-upload sessions and per-chunk completion
    include_str!("migrations/0061_library_hosted_uploads.sql"),
    // 62 — durable hosted item metadata sync state
    include_str!("migrations/0062_library_hosted_item_sync.sql"),
    // 63 — durable hosted upload commit intent before first network use
    include_str!("migrations/0063_library_hosted_commit_intent.sql"),
    // 64 — durable hosted object-cleanup completion evidence
    include_str!("migrations/0064_library_hosted_object_cleanup.sql"),
    // 65 — pre-existing live hosted items have no replacement cleanup evidence
    include_str!("migrations/0065_library_replacement_cleanup.sql"),
    // 66 — durable hosted rewrite operation ids and replacement ciphertext
    include_str!("migrations/0066_library_hosted_rewrites.sql"),
    // 67 — retire clean pulled items' uncommitted duplicate upload sessions
    include_str!("migrations/0067_library_clean_upload_sessions.sql"),
    // 68 — Invest fills keep the execution-time currency the server preserved
    include_str!("migrations/0068_invest_fill_currency.sql"),
    // 69 — authoritative journal server revisions for conditional writes
    include_str!("migrations/0069_journal_server_revisions.sql"),
    // 70 — authoritative health-record server revisions for conditional writes
    include_str!("migrations/0070_record_server_revisions.sql"),
    // 71 — authoritative field-guide server revisions for conditional writes
    include_str!("migrations/0071_guide_server_revisions.sql"),
    // 72 — authoritative habit server revisions for conditional writes
    include_str!("migrations/0072_habit_server_revisions.sql"),
    // 73 — authoritative habit-tick state server revisions for conditional writes
    include_str!("migrations/0073_habit_tick_server_revisions.sql"),
    // 74 — independent server authority for check-in content and day modes
    include_str!("migrations/0074_checkin_server_revisions.sql"),
    // 75 — journey-consent server revisions (account.rs)
    include_str!("migrations/0075_journey_server_revisions.sql"),
    // 76 — conflicted journal rows keep authoritative resolution evidence
    include_str!("migrations/0076_journal_conflict_copies.sql"),
    // 77 — conflicted record rows keep authoritative resolution evidence
    include_str!("migrations/0077_record_conflict_copies.sql"),
    // 78 — conflicted guide lines keep authoritative resolution evidence
    include_str!("migrations/0078_guide_conflict_copies.sql"),
    // 79 — conflicted journey-consent switches keep authoritative resolution evidence
    include_str!("migrations/0079_journey_conflict_copies.sql"),
    // 80 — conflicted check-in content and day modes keep resolution evidence
    include_str!("migrations/0080_checkin_conflict_copies.sql"),
    // 81 — conflicted habit rows and tick rows keep resolution evidence
    include_str!("migrations/0081_habit_conflict_copies.sql"),
    // 82 — durable object-only Library backup publication jobs
    include_str!("migrations/0082_shelf_backup.sql"),
];

/// An open, unlocked database.
pub struct Store {
    pub(crate) conn: Connection,
    key: RwLock<[u8; 32]>,
    #[allow(dead_code)] // only product-scoped compositions branch on this today
    schema_mode: SchemaMode,
    #[cfg(feature = "economie")]
    schema_namespace: Option<String>,
    /// Non-member schema fixtures to restore after wipe; never member data.
    #[cfg(feature = "economie")]
    schema_wipe_seed_sql: Option<&'static str>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum SchemaMode {
    Legacy,
    #[cfg(feature = "economie")]
    Scoped,
}

/// One append-only migration in a composable product schema.
#[cfg(feature = "economie")]
pub(crate) struct ScopedMigration {
    /// One-based contiguous schema version.
    pub(crate) version: u32,
    /// Stable migration name for diagnostics.
    pub(crate) name: &'static str,
    /// SQL applied atomically with its migration-ledger row.
    pub(crate) sql: &'static str,
}

#[cfg(feature = "economie")]
const SCOPED_MIGRATION_TABLE: &str = "
CREATE TABLE IF NOT EXISTS dutiva_schema_migrations (
  namespace TEXT NOT NULL CHECK (length(namespace) BETWEEN 1 AND 40),
  version INTEGER NOT NULL CHECK (version > 0),
  checksum TEXT NOT NULL CHECK (length(checksum) BETWEEN 16 AND 128),
  applied_at_ms INTEGER NOT NULL CHECK (applied_at_ms > 0),
  PRIMARY KEY (namespace, version)
) STRICT;
";

const WIPE_BATCH: &str =
    "DELETE FROM accounts; DELETE FROM cash_events; DELETE FROM outbox; DELETE FROM meta;
DELETE FROM memories; DELETE FROM memory_outbox; DELETE FROM checkins;
DELETE FROM checkin_sync_states;
DELETE FROM guide_lines; DELETE FROM guide_sections;
DELETE FROM habits; DELETE FROM habit_logs;
DELETE FROM journal_entries; DELETE FROM record_items; DELETE FROM letters;
DELETE FROM journey_privacy_withdrawn; DELETE FROM journey_privacy;
DELETE FROM money_feelings;
DELETE FROM mira_unsent_photos; DELETE FROM mira_unsent;
DELETE FROM positions; DELETE FROM price_marks; DELETE FROM fx_rates;
DELETE FROM book_marks; DELETE FROM index_marks; DELETE FROM overnight;
DELETE FROM checkups; DELETE FROM check_answers; DELETE FROM goals;
DELETE FROM topics; DELETE FROM alerts; DELETE FROM alert_rules;
DELETE FROM rule_runs; DELETE FROM checkup_events; DELETE FROM orders; DELETE FROM order_fills;
DELETE FROM watchlist; DELETE FROM recurring; DELETE FROM scenarios;
DELETE FROM tally_threads; DELETE FROM tally_messages;
DELETE FROM tally_suggestions; DELETE FROM charters; DELETE FROM decisions;
DELETE FROM invest_calls; DELETE FROM invest_call_scores;
DELETE FROM assistant_threads; DELETE FROM assistant_messages;
DELETE FROM agent_proposals;
DELETE FROM vault_topic_blocks; DELETE FROM vault_topics; DELETE FROM vault_milestones;
DELETE FROM headlines; DELETE FROM news_mutes;
DELETE FROM hr_memberships; DELETE FROM hr_records;
DELETE FROM press_memberships; DELETE FROM press_records;
DELETE FROM ops_memberships; DELETE FROM ops_records;
DELETE FROM sentinel_memberships; DELETE FROM sentinel_records;
DELETE FROM careers_records; DELETE FROM row_outbox;
DELETE FROM shelf_backup_parts; DELETE FROM shelf_backup_jobs;
DELETE FROM shelf_hosted_rewrites; DELETE FROM shelf_hosted_upload_chunks;
DELETE FROM shelf_hosted_uploads; DELETE FROM shelf_hosted_items;
DELETE FROM shelf_hosted_collections; DELETE FROM shelf_hosted_cursor;
DELETE FROM shelf_own_items; DELETE FROM shelf_own_tombs;
DELETE FROM shelf_chunks; DELETE FROM shelf_members; DELETE FROM shelf_text;
DELETE FROM shelf_collections; DELETE FROM shelf_items;
INSERT INTO shelf_hosted_cursor (one, cursor) VALUES (1, 0);";

/// Make a native Unix vault and its SQLite sidecars owner-only before SQLite
/// opens them. Pre-creating a missing database avoids even a brief world-readable
/// first file; SQLite then gives a new WAL/SHM pair the database's mode. An
/// existing loose file is tightened before opening rather than left exposed.
#[cfg(all(unix, not(target_arch = "wasm32")))]
fn prepare_private_vault(path: &Path) -> Result<()> {
    use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};

    if !path
        .try_exists()
        .map_err(|e| CoreError::Store(e.kind().to_string()))?
    {
        let mut open = std::fs::OpenOptions::new();
        open.write(true).create_new(true).mode(0o600);
        match open.open(path) {
            Ok(file) => drop(file),
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
            Err(e) => return Err(CoreError::Store(e.kind().to_string())),
        }
    }

    for suffix in ["", "-wal", "-shm"] {
        let candidate = if suffix.is_empty() {
            path.to_path_buf()
        } else {
            let mut name = path.as_os_str().to_os_string();
            name.push(suffix);
            std::path::PathBuf::from(name)
        };
        let metadata = match std::fs::metadata(&candidate) {
            Ok(metadata) => metadata,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => continue,
            Err(e) => return Err(CoreError::Store(e.kind().to_string())),
        };
        if metadata.permissions().mode() & 0o777 != 0o600 {
            std::fs::set_permissions(&candidate, std::fs::Permissions::from_mode(0o600))
                .map_err(|e| CoreError::Store(e.kind().to_string()))?;
        }
    }
    Ok(())
}

impl Store {
    /// Opens (or creates) the database at `path` with a 32-byte key.
    ///
    /// # Errors
    /// [`CoreError::StoreLocked`] when the key does not open an existing file.
    pub fn open(path: &Path, key: &[u8; 32]) -> Result<Self> {
        #[cfg(all(unix, not(target_arch = "wasm32")))]
        prepare_private_vault(path)?;
        Self::init(Connection::open(path)?, key)
    }

    /// An encrypted in-memory database, for tests and previews.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn open_in_memory(key: &[u8; 32]) -> Result<Self> {
        Self::init(Connection::open_in_memory()?, key)
    }

    fn init(conn: Connection, key: &[u8; 32]) -> Result<Self> {
        // A raw key (x'…') skips SQLCipher's passphrase KDF: the key is
        // already 256 random bits from the platform's secure store.
        conn.execute_batch(&format!("PRAGMA key = \"x'{}'\";", hex(key)))?;
        // Touching the schema is what proves the key: a wrong key fails here.
        conn.query_row("SELECT count(*) FROM sqlite_master", [], |r| {
            r.get::<_, i64>(0)
        })
        .map_err(|_| CoreError::StoreLocked)?;
        conn.execute_batch(
            "PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON; PRAGMA secure_delete = ON;",
        )?;
        let mut store = Self {
            conn,
            key: RwLock::new(*key),
            schema_mode: SchemaMode::Legacy,
            #[cfg(feature = "economie")]
            schema_namespace: None,
            #[cfg(feature = "economie")]
            schema_wipe_seed_sql: None,
        };
        store.migrate()?;
        Ok(store)
    }

    /// Opens a composable product-scoped database, for products with no
    /// deployed legacy linear migration chain.
    #[cfg(feature = "economie")]
    pub(crate) fn open_scoped(
        path: &Path,
        key: &[u8; 32],
        namespace: &str,
        migrations: &[ScopedMigration],
        wipe_seed_sql: Option<&'static str>,
    ) -> Result<Self> {
        #[cfg(all(unix, not(target_arch = "wasm32")))]
        prepare_private_vault(path)?;
        Self::init_scoped(
            Connection::open(path)?,
            key,
            namespace,
            migrations,
            wipe_seed_sql,
        )
    }

    /// An encrypted in-memory product-scoped database, for tests.
    #[cfg(feature = "economie")]
    pub(crate) fn open_scoped_in_memory(
        key: &[u8; 32],
        namespace: &str,
        migrations: &[ScopedMigration],
        wipe_seed_sql: Option<&'static str>,
    ) -> Result<Self> {
        Self::init_scoped(
            Connection::open_in_memory()?,
            key,
            namespace,
            migrations,
            wipe_seed_sql,
        )
    }

    #[cfg(feature = "economie")]
    fn init_scoped(
        conn: Connection,
        key: &[u8; 32],
        namespace: &str,
        migrations: &[ScopedMigration],
        wipe_seed_sql: Option<&'static str>,
    ) -> Result<Self> {
        conn.execute_batch(&format!("PRAGMA key = \"x'{}'\";", hex(key)))?;
        conn.query_row("SELECT count(*) FROM sqlite_master", [], |r| {
            r.get::<_, i64>(0)
        })
        .map_err(|_| CoreError::StoreLocked)?;
        conn.execute_batch(
            "PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON; PRAGMA secure_delete = ON;",
        )?;
        let mut store = Self {
            conn,
            key: RwLock::new(*key),
            schema_mode: SchemaMode::Scoped,
            schema_namespace: Some(namespace.to_owned()),
            schema_wipe_seed_sql: wipe_seed_sql,
        };
        store.migrate_scoped(namespace, migrations)?;
        Ok(store)
    }

    #[cfg(feature = "economie")]
    fn migration_checksum(namespace: &str, migration: &ScopedMigration) -> String {
        let mut digest = sha2::Sha256::new();
        digest.update(namespace.as_bytes());
        digest.update([0]);
        digest.update(migration.version.to_be_bytes());
        digest.update(migration.name.as_bytes());
        digest.update([0]);
        digest.update(migration.sql.as_bytes());
        hex(&digest.finalize())
    }

    #[cfg(feature = "economie")]
    fn migrate_scoped(&mut self, namespace: &str, migrations: &[ScopedMigration]) -> Result<()> {
        let valid_namespace = !namespace.is_empty()
            && namespace.len() <= 40
            && namespace.bytes().enumerate().all(|(index, byte)| {
                byte.is_ascii_lowercase() || byte == b'_' || (index > 0 && byte.is_ascii_digit())
            });
        if !valid_namespace || migrations.is_empty() {
            return Err(CoreError::Store("invalid_scoped_schema".into()));
        }
        for (index, migration) in migrations.iter().enumerate() {
            if migration.version != u32::try_from(index + 1).unwrap_or(u32::MAX) {
                return Err(CoreError::Store("noncontiguous_scoped_schema".into()));
            }
        }

        self.conn.execute_batch(SCOPED_MIGRATION_TABLE)?;
        let applied: Vec<(i64, String)> = {
            let mut statement = self.conn.prepare(
                "SELECT version, checksum FROM dutiva_schema_migrations
                 WHERE namespace = ?1 ORDER BY version",
            )?;
            statement
                .query_map([namespace], |row| Ok((row.get(0)?, row.get(1)?)))
                .and_then(|rows| rows.collect::<std::result::Result<Vec<_>, _>>())?
        };
        if applied.len() > migrations.len() {
            return Err(CoreError::Store("schema_newer_than_app".into()));
        }
        for (index, (version, checksum)) in applied.iter().enumerate() {
            let migration = &migrations[index];
            if *version != i64::from(migration.version) {
                return Err(CoreError::Store("schema_inconsistent".into()));
            }
            if checksum != &Self::migration_checksum(namespace, migration) {
                return Err(CoreError::Store("schema_checksum_mismatch".into()));
            }
        }

        let now_ms = time::OffsetDateTime::now_utc().unix_timestamp() * 1000;
        let tx = self.conn.transaction()?;
        for migration in migrations.iter().skip(applied.len()) {
            tx.execute_batch(migration.sql)?;
            tx.execute(
                "INSERT INTO dutiva_schema_migrations
                   (namespace, version, checksum, applied_at_ms)
                 VALUES (?1, ?2, ?3, ?4)",
                params![
                    namespace,
                    migration.version,
                    Self::migration_checksum(namespace, migration),
                    now_ms.max(1)
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    fn migrate(&mut self) -> Result<()> {
        let current: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))?;
        let schema_version = i64::try_from(SCHEMA_VERSION)
            .map_err(|_| CoreError::Store("schema_version_overflow".into()))?;
        if current > schema_version {
            // Written by a newer app version: refuse rather than corrupt it.
            return Err(CoreError::Store("schema_newer_than_app".into()));
        }
        let tx = self.conn.transaction()?;
        for (i, sql) in MIGRATIONS
            .iter()
            .enumerate()
            .skip(usize::try_from(current).unwrap_or(0))
        {
            tx.execute_batch(sql)?;
            tx.pragma_update(
                None,
                "user_version",
                i64::try_from(i + 1).unwrap_or(i64::MAX),
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Changes the key this database is encrypted under. `SQLCipher` rewrites
    /// the file; the connection then uses the new key.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn rekey(&self, key: &[u8; 32]) -> Result<()> {
        self.conn
            .execute_batch(&format!("PRAGMA rekey = \"x'{}'\";", hex(key)))?;
        self.conn
            .query_row("SELECT count(*) FROM sqlite_master", [], |r| {
                r.get::<_, i64>(0)
            })
            .map_err(|_| CoreError::StoreLocked)?;
        *self
            .key
            .write()
            .unwrap_or_else(std::sync::PoisonError::into_inner) = *key;
        Ok(())
    }

    #[cfg(any(
        all(
            not(target_arch = "wasm32"),
            any(feature = "sync", feature = "economie")
        ),
        feature = "shelf_own"
    ))]
    pub(crate) fn key_copy(&self) -> [u8; 32] {
        *self
            .key
            .read()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
    }

    /// Reads a meta value.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn meta_get(&self, key: &str) -> Result<Option<String>> {
        Ok(self
            .conn
            .query_row("SELECT value FROM meta WHERE key = ?1", [key], |r| r.get(0))
            .optional()?)
    }

    /// Writes (or with `None`, deletes) a meta value.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn meta_set(&self, key: &str, value: Option<&str>) -> Result<()> {
        match value {
            Some(v) => self.conn.execute(
                "INSERT INTO meta (key, value) VALUES (?1, ?2)
                 ON CONFLICT (key) DO UPDATE SET value = excluded.value",
                params![key, v],
            )?,
            None => self
                .conn
                .execute("DELETE FROM meta WHERE key = ?1", [key])?,
        };
        Ok(())
    }

    /// Removes every row: used on sign-out so the next person on the device
    /// starts from nothing.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn wipe(&self) -> Result<()> {
        #[cfg(feature = "economie")]
        if self.schema_mode == SchemaMode::Scoped {
            return self.wipe_scoped();
        }
        self.conn.execute_batch(WIPE_BATCH)?;
        Ok(())
    }

    /// Removes this product namespace's member rows without forgetting which
    /// scoped schema version created the vault or touching another product's
    /// tables. Table names come from SQLite's own schema, never member input;
    /// migration-ledger rows are schema state, not member data.
    #[cfg(feature = "economie")]
    fn wipe_scoped(&self) -> Result<()> {
        let namespace = self
            .schema_namespace
            .as_deref()
            .ok_or_else(|| CoreError::Store("missing_scoped_schema_namespace".into()))?;
        let tables = {
            let mut statement = self.conn.prepare(
                "SELECT name FROM sqlite_master
                 WHERE type = 'table'
                   AND name NOT LIKE 'sqlite_%'
                   AND name <> 'dutiva_schema_migrations'
                   AND name LIKE ?1 || '\\_%' ESCAPE '\\'",
            )?;
            statement
                .query_map([namespace], |row| row.get::<_, String>(0))
                .and_then(|rows| rows.collect::<std::result::Result<Vec<_>, _>>())?
        };
        let tx = self.conn.unchecked_transaction()?;
        tx.execute_batch("PRAGMA defer_foreign_keys = ON")?;
        let identity_table = format!("{namespace}_vault_identity");
        let has_identity_table = tables.iter().any(|table| table == &identity_table);
        for table in tables {
            tx.execute_batch(&format!("DELETE FROM \"{}\"", table.replace('"', "\"\"")))?;
        }
        if has_identity_table {
            let now_ms = time::OffsetDateTime::now_utc().unix_timestamp().max(1) * 1000;
            tx.execute(
                &format!(
                    "INSERT INTO \"{}\" (singleton, vault_id, created_at_ms) VALUES (1, ?1, ?2)",
                    identity_table.replace('"', "\"\"")
                ),
                params![uuid::Uuid::new_v4().to_string(), now_ms],
            )?;
        }
        if let Some(seed_sql) = self.schema_wipe_seed_sql {
            tx.execute_batch(seed_sql)?;
        }
        tx.commit()?;

        Ok(())
    }
}

pub(crate) fn hex(bytes: &[u8]) -> String {
    use std::fmt::Write;
    bytes
        .iter()
        .fold(String::with_capacity(bytes.len() * 2), |mut s, b| {
            let _ = write!(s, "{b:02x}");
            s
        })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A vault at `version` with `old` run on it, then migrated.
    fn migrated_from(version: usize, old: &str) -> Store {
        let conn = Connection::open_in_memory().unwrap();
        for sql in &MIGRATIONS[..version] {
            conn.execute_batch(sql).unwrap();
        }
        conn.pragma_update(None, "user_version", i64::try_from(version).unwrap())
            .unwrap();
        conn.execute_batch(old).unwrap();
        let mut s = Store {
            conn,
            key: RwLock::new([0; 32]),
            schema_mode: SchemaMode::Legacy,
            #[cfg(feature = "economie")]
            schema_namespace: None,
            #[cfg(feature = "economie")]
            schema_wipe_seed_sql: None,
        };
        s.migrate().unwrap();
        s
    }

    fn migrated_from_21(old: &str) -> Store {
        migrated_from(21, old)
    }

    #[test]
    fn wipe_batch_names_every_product_table() {
        let s = Store::open_in_memory(&[0; 32]).unwrap();
        let mut statement = s
            .conn
            .prepare(
                "SELECT name FROM sqlite_master
                 WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
            )
            .unwrap();
        let tables = statement
            .query_map([], |row| row.get::<_, String>(0))
            .unwrap()
            .collect::<std::result::Result<Vec<_>, _>>()
            .unwrap();
        s.wipe().unwrap();
        let missing = tables
            .into_iter()
            // Deleting the FTS5 virtual table clears its shadow tables;
            // writing to those implementation tables directly is invalid.
            .filter(|table| !table.starts_with("shelf_text_"))
            .filter(|table| !WIPE_BATCH.contains(&format!("DELETE FROM {table};")))
            .collect::<Vec<_>>();
        assert_eq!(missing, Vec::<String>::new());
    }

    #[test]
    fn migration_41_preserves_and_leaves_legacy_proposals_unbound() {
        let s = migrated_from(
            40,
            "INSERT INTO agent_proposals
               (id, kind, action, dedupe, state, created_at, expires_at)
             VALUES
               ('p-old', 'record', 'press.server_suggestion', 'd1', 'pending',
                '2026-12-01T00:00:00Z', '2026-12-08T00:00:00Z');",
        );
        let kept: Option<String> = s
            .conn
            .query_row(
                "SELECT organization_id FROM agent_proposals WHERE id = 'p-old'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(kept, None);

        // An old client's insert still fits the additive schema. Its
        // proposal is unbound too, so the scope check must refuse it.
        s.conn
            .execute(
                "INSERT INTO agent_proposals
               (id, kind, action, dedupe, state, created_at, expires_at)
             VALUES
               ('p-old-client', 'record', 'press.server_suggestion', 'd2', 'pending',
                '2026-12-01T00:00:00Z', '2026-12-08T00:00:00Z')",
                [],
            )
            .unwrap();
        let legacy: Option<String> = s
            .conn
            .query_row(
                "SELECT organization_id FROM agent_proposals WHERE id = 'p-old-client'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(legacy, None);
    }

    #[test]
    fn migration_42_preserves_content_and_holds_legacy_positive_operations() {
        let s = migrated_from(
            41,
            r#"INSERT INTO memories
               (id, domain, kind, text, source, scope, assistant_consent_at,
                confirmed_at, created_at, updated_at)
             VALUES
               ('m-create', 'invest', 'fact', 'legacy create', 'member_entered', 'synced',
                '2026-11-01T00:00:00Z', '2026-11-01T00:00:00Z',
                '2026-11-01T00:00:00Z', NULL),
               ('m-positive', 'invest', 'fact', 'legacy positive', 'member_entered', 'synced',
                '2026-11-01T00:00:00Z', '2026-11-01T00:00:00Z',
                '2026-11-01T00:00:00Z', NULL),
               ('m-negative', 'invest', 'fact', 'legacy negative', 'member_entered', 'synced',
                NULL, '2026-11-01T00:00:00Z',
                '2026-11-01T00:00:00Z', NULL),
               ('m-delete', 'invest', 'fact', 'legacy delete', 'member_entered', 'synced',
                '2026-11-01T00:00:00Z', '2026-11-01T00:00:00Z',
                '2026-11-01T00:00:00Z', NULL),
               ('m-patch', 'invest', 'fact', 'legacy patch', 'member_entered', 'synced',
                NULL, '2026-11-01T00:00:00Z',
                '2026-11-01T00:00:00Z', NULL),
               ('m-rejected', 'invest', 'fact', 'legacy rejected', 'member_entered', 'synced',
                NULL, '2026-11-01T00:00:00Z',
                '2026-11-01T00:00:00Z', NULL);
             INSERT INTO memory_outbox (memory_id, op, payload, created_at, state, error)
             VALUES
               ('m-create', 'create', '{"text":"legacy create"}', '2026-11-01T00:00:01Z', 'pending', NULL),
               ('m-positive', 'consent', '{"allow":true}', '2026-11-01T00:00:02Z', 'pending', NULL),
               ('m-negative', 'consent', '{"allow":false}', '2026-11-01T00:00:03Z', 'pending', NULL),
               ('m-delete', 'delete', '{}', '2026-11-01T00:00:04Z', 'pending', NULL),
               ('m-patch', 'patch', '{"text":"changed"}', '2026-11-01T00:00:05Z', 'pending', NULL),
               ('m-rejected', 'confirm', '{}', '2026-11-01T00:00:06Z', 'rejected', 'offline');"#,
        );
        let rows: Vec<(String, String, String, Option<String>)> = s
            .conn
            .prepare("SELECT memory_id, op, state, operation_id FROM memory_outbox ORDER BY seq")
            .unwrap()
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))
            .unwrap()
            .map(std::result::Result::unwrap)
            .collect();
        assert_eq!(
            rows.iter()
                .map(|(id, op, state, _)| (id.as_str(), op.as_str(), state.as_str()))
                .collect::<Vec<_>>(),
            [
                ("m-create", "create", "held"),
                ("m-positive", "consent", "held"),
                ("m-negative", "consent", "pending"),
                ("m-delete", "delete", "pending"),
                ("m-patch", "patch", "held"),
                ("m-rejected", "confirm", "rejected"),
            ]
        );
        assert!(
            rows.iter().all(|(_, _, _, operation_id)| operation_id
                .as_deref()
                .is_some_and(|id| id.len() == 36)),
            "every legacy operation receives a durable unique identity"
        );
        let versions: (i64, i64) = s
            .conn
            .query_row(
                "SELECT consent_revision, change_seq FROM memories WHERE id = 'm-create'",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(versions, (0, 0));
    }

    #[test]
    fn wellnesss_local_mind_becomes_own_and_its_talks_move() {
        let s = migrated_from_21(
            "INSERT INTO meta VALUES ('mira_brain', 'local'),
               ('local_model_url', 'http://localhost:11434'),
               ('local_model_name', 'llama3.2'), ('local_model_token', 'tok');
             INSERT INTO local_mira_threads VALUES ('t1', NULL, '2026-11-01T00:00:00Z', '2026-11-02T00:00:00Z');
             INSERT INTO local_mira_messages VALUES
               ('m1', 't1', 'member', 'hey', '2026-11-01T00:00:00Z', 0, NULL),
               ('m2', 't1', 'mira', 'hi', '2026-11-01T00:00:01Z', 0, 'helpful');",
        );
        assert_eq!(
            s.meta_get("assistant_brain").unwrap().as_deref(),
            Some("own")
        );
        assert_eq!(
            s.meta_get("own_model_url").unwrap().as_deref(),
            Some("http://localhost:11434/v1")
        );
        assert_eq!(
            s.meta_get("own_model_name").unwrap().as_deref(),
            Some("llama3.2")
        );
        assert_eq!(s.meta_get("own_model_key").unwrap().as_deref(), Some("tok"));
        assert!(s.meta_get("mira_brain").unwrap().is_none());
        let rows: Vec<(String, String)> = s
            .conn
            .prepare("SELECT role, content FROM assistant_messages ORDER BY created_at")
            .unwrap()
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))
            .unwrap()
            .map(std::result::Result::unwrap)
            .collect();
        assert_eq!(
            rows,
            [
                ("user".into(), "hey".into()),
                ("assistant".into(), "hi".into())
            ]
        );
    }

    #[test]
    fn the_phones_old_mind_server_becomes_the_device_choice() {
        let s = migrated_from_21(
            "INSERT INTO meta VALUES ('mira_brain', 'local'),
               ('local_model_url', 'http://127.0.0.1:47321'),
               ('local_model_name', 'gemma-4-e2b'), ('local_model_token', 'tok');",
        );
        assert_eq!(
            s.meta_get("assistant_brain").unwrap().as_deref(),
            Some("device")
        );
        for gone in [
            "own_model_url",
            "own_model_name",
            "own_model_key",
            "local_model_url",
        ] {
            assert!(s.meta_get(gone).unwrap().is_none(), "{gone}");
        }
    }

    #[test]
    fn invests_device_talks_and_own_model_keep_their_place() {
        let s = migrated_from_21(
            "INSERT INTO meta VALUES ('tally_brain', 'own'),
               ('tally_own_url', 'https://openrouter.ai/api/v1'),
               ('tally_own_model', 'gemma'), ('tally_own_key', 'sk');
             INSERT INTO tally_local_threads VALUES ('local-1', 'XEQT', '2026-11-02T00:00:00Z');
             INSERT INTO tally_local_messages VALUES
               ('a', 'local-1', 'user', 'How big?', NULL, '2026-11-02T00:00:00Z'),
               ('b', 'local-1', 'assistant', 'A third.', '[{\"kind\":\"watch\"}]', '2026-11-02T00:00:01Z');",
        );
        assert_eq!(
            s.meta_get("assistant_brain").unwrap().as_deref(),
            Some("own")
        );
        assert_eq!(
            s.meta_get("own_model_url").unwrap().as_deref(),
            Some("https://openrouter.ai/api/v1")
        );
        let title: Option<String> = s
            .conn
            .query_row(
                "SELECT title FROM assistant_threads WHERE id = 'local-1'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(title.as_deref(), Some("XEQT"));
        let props: Option<String> = s
            .conn
            .query_row(
                "SELECT proposals FROM assistant_messages WHERE id = 'b'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert!(props.unwrap().contains("watch"));
    }

    #[test]
    fn a_wrong_key_does_not_open_the_file() {
        let dir = std::env::temp_dir().join(format!("dutiva-core-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("book.db");
        {
            let s = Store::open(&path, &[7; 32]).unwrap();
            s.meta_set("probe", Some("hello")).unwrap();
        }
        assert!(matches!(
            Store::open(&path, &[8; 32]),
            Err(CoreError::StoreLocked)
        ));
        let s = Store::open(&path, &[7; 32]).unwrap();
        assert_eq!(s.meta_get("probe").unwrap().as_deref(), Some("hello"));
        // The plaintext never reaches the disk.
        let raw = std::fs::read(&path).unwrap();
        assert!(!raw.windows(5).any(|w| w == b"hello"));
        assert!(!raw.starts_with(b"SQLite format 3"));
        drop(s);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[cfg(unix)]
    fn unix_mode(path: &Path) -> u32 {
        use std::os::unix::fs::PermissionsExt;
        std::fs::metadata(path).unwrap().permissions().mode() & 0o777
    }

    #[cfg(unix)]
    #[test]
    fn native_vault_files_are_owner_only_even_when_a_loose_file_exists() {
        use std::os::unix::fs::PermissionsExt;
        let dir = std::env::temp_dir().join(format!("dutiva-core-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("private.db");
        {
            let store = Store::open(&path, &[7; 32]).unwrap();
            assert_eq!(unix_mode(&path), 0o600);
            for ext in ["wal", "shm"] {
                let sidecar = dir.join(format!("private.db-{ext}"));
                assert!(sidecar.exists(), "missing live {ext} sidecar");
                assert_eq!(unix_mode(&sidecar), 0o600);
            }
            drop(store);
        }

        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o644)).unwrap();
        let store = Store::open(&path, &[7; 32]).unwrap();
        assert_eq!(unix_mode(&path), 0o600);
        for ext in ["wal", "shm"] {
            let sidecar = dir.join(format!("private.db-{ext}"));
            assert!(sidecar.exists(), "missing reopened {ext} sidecar");
            assert_eq!(unix_mode(&sidecar), 0o600);
        }
        drop(store);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn rekey_moves_the_file_to_the_new_key() {
        let dir = std::env::temp_dir().join(format!("dutiva-core-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("rekey.db");
        let old = [3; 32];
        let new = [4; 32];
        {
            let store = Store::open(&path, &old).unwrap();
            store
                .conn
                .execute_batch("CREATE TABLE t (v TEXT); INSERT INTO t VALUES ('kept');")
                .unwrap();
            store.rekey(&new).unwrap();

            // A crash immediately after rekeying can leave the live WAL
            // beside the database. That state, copied before the closing
            // checkpoint, must still open under only the new key.
            let crash = dir.join("crash.db");
            std::fs::copy(&path, &crash).unwrap();
            for ext in ["wal", "shm"] {
                let from = dir.join(format!("rekey.db-{ext}"));
                if from.exists() {
                    std::fs::copy(&from, dir.join(format!("crash.db-{ext}"))).unwrap();
                }
            }
            let copied = Store::open(&crash, &new).unwrap();
            let v: String = copied
                .conn
                .query_row("SELECT v FROM t", [], |r| r.get(0))
                .unwrap();
            assert_eq!(v, "kept");
        }
        assert!(matches!(
            Store::open(&path, &old),
            Err(CoreError::StoreLocked)
        ));
        let back = Store::open(&path, &new).unwrap();
        let v: String = back
            .conn
            .query_row("SELECT v FROM t", [], |r| r.get(0))
            .unwrap();
        assert_eq!(v, "kept");
        drop(back);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn the_cipher_is_sqlcipher_with_libtomcrypt() {
        let s = Store::open_in_memory(&[2; 32]).unwrap();
        let pragma = |p: &str| -> String {
            s.conn
                .query_row(&format!("PRAGMA {p}"), [], |r| r.get(0))
                .unwrap()
        };
        // No OpenSSL anywhere: the provider is the bundled libtomcrypt.
        assert_eq!(pragma("cipher_provider"), "libtomcrypt");
        assert!(pragma("cipher_version").starts_with("4."));
    }

    #[test]
    fn migration_45_stamps_a_pre_own_collection_from_its_creation() {
        let s = migrated_from(
            32,
            "INSERT INTO shelf_collections (id, name, created_at) \
             VALUES ('c', 'Books', '2026-11-01T10:00:00Z')",
        );
        let at: String = s
            .conn
            .query_row(
                "SELECT updated_at FROM shelf_collections WHERE id = 'c'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(at, "2026-11-01T10:00:00Z");
    }

    #[test]
    fn migration_48_scopes_press_records_to_their_organization() {
        let s = migrated_from(
            47,
            "INSERT INTO press_records
               (kind, id, organization_id, body, revision, sent)
             VALUES ('paige-thread', 'default', 'org-a', '{}', 0, 0)",
        );
        let kept: i64 = s
            .conn
            .query_row("SELECT count(*) FROM press_records", [], |r| r.get(0))
            .unwrap();
        assert_eq!(kept, 1);
        s.conn
            .execute(
                "INSERT INTO press_records
                   (kind, id, organization_id, body, revision, sent)
                 VALUES ('paige-thread', 'default', 'org-b', '{}', 0, 0)",
                [],
            )
            .unwrap();
        let both: i64 = s
            .conn
            .query_row("SELECT count(*) FROM press_records", [], |r| r.get(0))
            .unwrap();
        assert_eq!(both, 2);
    }

    #[test]
    fn migration_46_makes_an_existing_tomb_unsent_until_proven() {
        let s = migrated_from(
            45,
            "INSERT INTO shelf_own_tombs (id, at, chunks) \
             VALUES ('t', '2026-11-01T10:00:00Z', '[]')",
        );
        let pushed: i64 = s
            .conn
            .query_row(
                "SELECT pushed FROM shelf_own_tombs WHERE id = 't'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(pushed, 0);
    }

    #[test]
    fn migration_60_marks_existing_collections_dirty_without_sending_them() {
        let s = migrated_from(
            59,
            "INSERT INTO shelf_collections (id, name, created_at, updated_at)              VALUES ('c1', 'Letters', '2026-12-01T00:00:00Z', '2026-12-02T00:00:00Z')",
        );
        let row: (String, i64, i64, String) = s
            .conn
            .query_row(
                "SELECT name, dirty, deleted, local_stamp                  FROM shelf_hosted_collections WHERE id = 'c1'",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
            )
            .unwrap();
        assert_eq!(
            row,
            (
                "Letters".to_owned(),
                1,
                0,
                "2026-12-02T00:00:00Z".to_owned()
            )
        );
        let cursor: i64 = s
            .conn
            .query_row("SELECT cursor FROM shelf_hosted_cursor", [], |r| r.get(0))
            .unwrap();
        assert_eq!(cursor, 0);
    }

    #[test]
    fn migration_61_upload_evidence_survives_item_deletion() {
        let s = migrated_from(
            60,
            "INSERT INTO shelf_items                (id, kind, mime, playable, title, file_name, size, place, header, wrapped_key, added_at, updated_at)              VALUES                ('i1', 'document', 'text/plain', 0, 'T', 't.txt', 1, 'synced', x'00', x'00',                 '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z');",
        );
        s.conn
            .execute_batch(
                "INSERT INTO shelf_hosted_uploads                    (item_id, operation_id, expected_chunks, total_sealed_bytes)                  VALUES ('i1', '00000000-0000-4000-8000-000000000001', 1, 43);                  INSERT INTO shelf_hosted_upload_chunks                    (item_id, chunk_id, sealed_bytes)                  VALUES ('i1', 'aa', 43);",
            )
            .unwrap();
        s.conn
            .execute("DELETE FROM shelf_items WHERE id = 'i1'", [])
            .unwrap();
        let rows: (i64, i64) = s
            .conn
            .query_row(
                "SELECT                    (SELECT count(*) FROM shelf_hosted_uploads WHERE item_id = 'i1'),                    (SELECT count(*) FROM shelf_hosted_upload_chunks WHERE item_id = 'i1')",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(rows, (1, 1));
    }

    #[test]
    fn migration_62_marks_existing_synced_items_dirty_without_sending_them() {
        let s = migrated_from(
            61,
            "INSERT INTO shelf_items \
             (id, kind, mime, playable, title, file_name, size, place, header, wrapped_key, \
              added_at, updated_at, deleted_at) \
             VALUES \
             ('i1', 'document', 'text/plain', 0, 'T', 't.txt', 1, 'synced', x'00', x'00', \
              '2026-12-01T00:00:00Z', '2026-12-02T00:00:00Z', NULL), \
             ('i2', 'document', 'text/plain', 0, 'D', 'd.txt', 1, 'device', x'00', x'00', \
              '2026-12-01T00:00:00Z', '2026-12-02T00:00:00Z', NULL), \
             ('i3', 'document', 'text/plain', 0, 'T3', 't3.txt', 1, 'synced', x'00', x'00', \
              '2026-12-01T00:00:00Z', '2026-12-02T00:00:00Z', '2026-12-03T00:00:00Z');",
        );
        let row: (i64, i64, String) = s
            .conn
            .query_row(
                "SELECT dirty, deleted, local_stamp FROM shelf_hosted_items WHERE id = 'i1'",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .unwrap();
        assert_eq!(row, (1, 0, "2026-12-02T00:00:00Z".to_owned()));
        let device_rows: i64 = s
            .conn
            .query_row(
                "SELECT count(*) FROM shelf_hosted_items WHERE id = 'i2'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(device_rows, 0);
        let soft_deleted_mode: i64 = s
            .conn
            .query_row(
                "SELECT deleted FROM shelf_hosted_items WHERE id = 'i3'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(soft_deleted_mode, 0);
    }

    #[test]
    fn migration_63_keeps_prior_upload_evidence_and_defaults_commit_intent() {
        let s = migrated_from(
            62,
            "INSERT INTO shelf_hosted_uploads              (item_id, operation_id, expected_chunks, total_sealed_bytes)              VALUES ('i1', '00000000-0000-4000-8000-000000000001', 1, 43)",
        );
        let row: (String, i64, i64) = s
            .conn
            .query_row(
                "SELECT operation_id, committed, commit_started                  FROM shelf_hosted_uploads WHERE item_id = 'i1'",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .unwrap();
        assert_eq!(
            row,
            ("00000000-0000-4000-8000-000000000001".to_owned(), 0, 0)
        );
    }

    #[test]
    fn migration_64_defaults_hosted_object_cleanup_pending() {
        let s = migrated_from(
            63,
            "INSERT INTO shelf_hosted_items (id, dirty, deleted, local_stamp)              VALUES ('i1', 0, 1, '2026-12-01T00:00:00Z')",
        );
        let done: i64 = s
            .conn
            .query_row(
                "SELECT object_cleanup_done FROM shelf_hosted_items WHERE id = 'i1'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(done, 0);
    }

    #[test]
    fn migration_65_marks_existing_live_rows_without_replacement_evidence_complete() {
        let s = migrated_from(
            64,
            "INSERT INTO shelf_hosted_items (id, dirty, deleted, local_stamp, object_cleanup_done)              VALUES ('live', 0, 0, '2026-12-01T00:00:00Z', 0),              ('gone', 0, 1, '2026-12-01T00:00:00Z', 0)",
        );
        let rows: Vec<(String, i64)> = s
            .conn
            .prepare("SELECT id, object_cleanup_done FROM shelf_hosted_items ORDER BY id")
            .unwrap()
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))
            .unwrap()
            .collect::<rusqlite::Result<Vec<_>>>()
            .unwrap();
        assert_eq!(rows, vec![("gone".to_owned(), 0), ("live".to_owned(), 1)]);
    }

    #[test]
    fn migration_67_retires_clean_uncommitted_upload_sessions_without_commit_intent() {
        let s = migrated_from(
            66,
            "INSERT INTO shelf_hosted_items (id, dirty, deleted, local_stamp) VALUES
             ('clean', 0, 0, '2026-12-01T00:00:00Z'),
             ('dirty', 1, 0, '2026-12-01T00:00:00Z'),
             ('intent', 0, 0, '2026-12-01T00:00:00Z'),
             ('done', 0, 0, '2026-12-01T00:00:00Z');
             INSERT INTO shelf_hosted_uploads
             (item_id, operation_id, expected_chunks, total_sealed_bytes, committed, commit_started)
             VALUES
             ('clean', '00000000-0000-4000-8000-000000000001', 1, 43, 0, 0),
             ('dirty', '00000000-0000-4000-8000-000000000002', 1, 43, 0, 0),
             ('intent', '00000000-0000-4000-8000-000000000003', 1, 43, 0, 1),
             ('done', '00000000-0000-4000-8000-000000000004', 1, 43, 1, 1);
             INSERT INTO shelf_hosted_upload_chunks (item_id, chunk_id, sealed_bytes, completed) VALUES
             ('clean', 'aa', 43, 0), ('dirty', 'bb', 43, 0),
             ('intent', 'cc', 43, 0), ('done', 'dd', 43, 1)",
        );
        let rows: Vec<(String, i64, i64)> = s
            .conn
            .prepare(
                "SELECT item_id, committed, commit_started FROM shelf_hosted_uploads ORDER BY item_id",
            )
            .unwrap()
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
            .unwrap()
            .collect::<rusqlite::Result<Vec<_>>>()
            .unwrap();
        assert_eq!(
            rows,
            vec![
                ("dirty".to_owned(), 0, 0),
                ("done".to_owned(), 1, 1),
                ("intent".to_owned(), 0, 1),
            ]
        );
        let chunk_rows: Vec<String> = s
            .conn
            .prepare("SELECT item_id FROM shelf_hosted_upload_chunks ORDER BY item_id")
            .unwrap()
            .query_map([], |r| r.get(0))
            .unwrap()
            .collect::<rusqlite::Result<Vec<_>>>()
            .unwrap();
        assert_eq!(chunk_rows, vec!["dirty", "done", "intent"]);
    }

    #[test]
    fn migration_68_preserves_legacy_fill_currency_as_unknown() {
        let s = migrated_from(
            67,
            "INSERT INTO order_fills (id, quantity, price, filled_at) VALUES
             ('legacy-fill', '1', '25.10', '2026-03-01T10:00:00Z')",
        );
        let currency: Option<String> = s
            .conn
            .query_row(
                "SELECT currency FROM order_fills WHERE id = 'legacy-fill'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(currency, None);
    }

    #[test]
    fn migrated_vault_reopens_at_current_schema() {
        let path = std::env::temp_dir().join(format!(
            "dutiva-store-reopen-{}-{}.db",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        {
            let _first = Store::open(&path, &[1; 32]).unwrap();
        }
        let reopened = Store::open(&path, &[1; 32]).unwrap();
        let version: i64 = reopened
            .conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(version, i64::try_from(SCHEMA_VERSION).unwrap());
        drop(reopened);
        let _ = std::fs::remove_file(path);
    }

    #[test]
    fn migrations_are_idempotent() {
        let s = Store::open_in_memory(&[1; 32]).unwrap();
        let v: i64 = s
            .conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(v, i64::try_from(SCHEMA_VERSION).unwrap());
    }
}

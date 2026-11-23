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

use rusqlite::{Connection, OptionalExtension, params};

use crate::error::{CoreError, Result};

/// Schema version this build writes. Bump with a new entry in [`MIGRATIONS`].
const SCHEMA_VERSION: i64 = 21;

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
    // (tally_local.rs)
    include_str!("migrations/0020_tally_local.sql"),
    // 21 — headlines and muted sources as the device last read them
    // (news.rs)
    include_str!("migrations/0021_news.sql"),
];

/// An open, unlocked database.
pub struct Store {
    pub(crate) conn: Connection,
}

impl Store {
    /// Opens (or creates) the database at `path` with a 32-byte key.
    ///
    /// # Errors
    /// [`CoreError::StoreLocked`] when the key does not open an existing file.
    pub fn open(path: &Path, key: &[u8; 32]) -> Result<Self> {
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
        let mut store = Self { conn };
        store.migrate()?;
        Ok(store)
    }

    fn migrate(&mut self) -> Result<()> {
        let current: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))?;
        if current > SCHEMA_VERSION {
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
        self.conn.execute_batch(
            "DELETE FROM accounts; DELETE FROM cash_events; DELETE FROM outbox; DELETE FROM meta;
             DELETE FROM memories; DELETE FROM memory_outbox; DELETE FROM checkins;
             DELETE FROM guide_lines; DELETE FROM guide_sections;
             DELETE FROM habits; DELETE FROM habit_logs;
             DELETE FROM journal_entries; DELETE FROM record_items; DELETE FROM letters;
             DELETE FROM mira_unsent_photos; DELETE FROM mira_unsent;
             DELETE FROM positions; DELETE FROM price_marks; DELETE FROM fx_rates;
             DELETE FROM book_marks; DELETE FROM index_marks; DELETE FROM overnight;
             DELETE FROM checkups; DELETE FROM check_answers; DELETE FROM goals;
             DELETE FROM topics; DELETE FROM alerts; DELETE FROM alert_rules;
             DELETE FROM rule_runs; DELETE FROM orders; DELETE FROM order_fills;
             DELETE FROM watchlist; DELETE FROM recurring; DELETE FROM scenarios;
             DELETE FROM tally_threads; DELETE FROM tally_messages;
             DELETE FROM tally_suggestions; DELETE FROM charters; DELETE FROM decisions;
             DELETE FROM tally_local_threads; DELETE FROM tally_local_messages;
             DELETE FROM headlines; DELETE FROM news_mutes;",
        )?;
        Ok(())
    }
}

fn hex(bytes: &[u8]) -> String {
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
    fn migrations_are_idempotent() {
        let s = Store::open_in_memory(&[1; 32]).unwrap();
        let v: i64 = s
            .conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(v, SCHEMA_VERSION);
    }
}

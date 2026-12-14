//! The vault as bytes, for a platform that keeps the database somewhere
//! the core can't write to directly (ADR-0008). In the browser the core's
//! database lives in memory (sqlite-wasm-rs's memory VFS, shared by every
//! worker); the app saves these bytes in the site's own storage after a
//! change, and gives them back before opening on the next visit.
//!
//! The bytes are the file as it lies at rest: `SQLCipher`'s encrypted
//! pages, every commit included. Nothing here decrypts, and a snapshot
//! opens only with the key that wrote it. On a device the same calls read
//! and write the file on disk, which is what the tests check.

use std::path::Path;

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::store::Store;

impl Store {
    /// The database file's bytes, still encrypted, with everything
    /// committed in them (a write-ahead log is folded in first).
    ///
    /// # Errors
    /// [`CoreError::Store`] for an in-memory database, which has no file,
    /// or one that can't be read.
    pub fn at_rest(&self) -> Result<Vec<u8>> {
        let path = self
            .conn
            .path()
            .filter(|p| !p.is_empty())
            .ok_or_else(|| CoreError::Store("no_file".into()))?
            .to_owned();
        let (busy, frames, checkpointed): (i64, i64, i64) = self.conn.query_row(
            "PRAGMA wal_checkpoint(TRUNCATE)",
            [],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )?;
        if busy != 0 || frames != checkpointed {
            return Err(CoreError::Store("snapshot_checkpoint_busy".into()));
        }
        read_file(&path)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl Core {
    /// The vault's bytes at rest, for the app to keep (see the module).
    ///
    /// # Errors
    /// As [`Store::at_rest`].
    pub(crate) fn vault_snapshot(&self) -> Result<Vec<u8>> {
        self.db().at_rest()
    }

    /// How many changes the vault has taken since it opened: when this
    /// moves, a new snapshot is worth keeping. Cheap; no export.
    #[must_use]
    pub(crate) fn vault_changes(&self) -> u64 {
        self.db().conn.total_changes()
    }

    /// Puts a snapshot back at `db_path` before the vault is opened there.
    /// Never over a vault already there: the one in place wins.
    ///
    /// # Errors
    /// [`CoreError::Store`] when the bytes can't be written.
    pub(crate) fn restore_vault_snapshot(db_path: &Path, bytes: &[u8]) -> Result<()> {
        write_file_once(db_path, bytes)
    }
}

#[cfg(not(target_arch = "wasm32"))]
fn read_file(path: &str) -> Result<Vec<u8>> {
    std::fs::read(path).map_err(|e| CoreError::Store(e.kind().to_string()))
}

#[cfg(not(target_arch = "wasm32"))]
fn write_file_once(path: &Path, bytes: &[u8]) -> Result<()> {
    use std::io::Write;
    if path.try_exists().map_err(|e| CoreError::Store(e.kind().to_string()))? {
        return Ok(());
    }
    // Write beside the target, then publish with an atomic no-replace link.
    // A filesystem without hard-link support fails safely, without a partial vault.
    let temp = path.with_extension(format!("restore-{}.tmp", uuid::Uuid::new_v4()));
    let mut file = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&temp)
        .map_err(|e| CoreError::Store(e.kind().to_string()))?;
    let written = file.write_all(bytes).and_then(|()| file.sync_all());
    drop(file);
    let result = written.and_then(|()| match std::fs::hard_link(&temp, path) {
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => Ok(()),
        other => other,
    });
    let _ = std::fs::remove_file(&temp);
    result.map_err(|e| CoreError::Store(e.kind().to_string()))
}

/// The browser's database files live in the memory VFS, which every
/// worker shares; the core's store lock keeps them from touching it at
/// once.
#[cfg(target_arch = "wasm32")]
#[allow(unsafe_code)] // the one FFI lookup; see SAFETY
fn memvfs() -> Result<sqlite_wasm_rs::vfs::memvfs::MemVfsUtil> {
    // SAFETY: the memory VFS is installed by SQLite's own initialization;
    // every use goes through the core's store lock or happens before the
    // vault is open.
    unsafe { sqlite_wasm_rs::vfs::memvfs::MemVfsUtil::get() }
        .map_err(|e| CoreError::Store(e.to_string()))
}

#[cfg(target_arch = "wasm32")]
fn read_file(path: &str) -> Result<Vec<u8>> {
    use sqlite_wasm_rs::vfs::transfer::DbTransfer;
    memvfs()?
        .export_db(path)
        .map_err(|e| CoreError::Store(e.to_string()))
}

#[cfg(target_arch = "wasm32")]
fn write_file_once(path: &Path, bytes: &[u8]) -> Result<()> {
    use sqlite_wasm_rs::vfs::VfsFilesManager;
    use sqlite_wasm_rs::vfs::transfer::DbTransfer;
    let vfs = memvfs()?;
    let name = path
        .to_str()
        .ok_or_else(|| CoreError::Store("path".into()))?;
    if vfs.contains(name).unwrap_or(false) {
        return Ok(());
    }
    // Encrypted pages: imported as they are, header unread.
    vfs.import_db_unchecked(name, bytes)
        .map_err(|e| CoreError::Store(e.to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;

    const KEY: [u8; 32] = [7; 32];

    fn temp(name: &str) -> std::path::PathBuf {
        let dir =
            std::env::temp_dir().join(format!("dutiva-snapshot-{name}-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        dir.join("vault.db")
    }

    #[test]
    fn a_snapshot_is_the_file_at_rest_and_opens_only_with_its_key() {
        let path = temp("rest");
        let store = Store::open(&path, &KEY).unwrap();
        store
            .conn
            .execute_batch("CREATE TABLE t (v TEXT); INSERT INTO t VALUES ('kept');")
            .unwrap();
        let bytes = store.at_rest().unwrap();
        drop(store);
        // Encrypted: no SQLite header, and the words aren't in it.
        assert!(!bytes.starts_with(b"SQLite format 3"));
        assert!(!bytes.windows(4).any(|w| w == b"kept"));

        let again = temp("again");
        Core::restore_vault_snapshot(&again, &bytes).unwrap();
        let back = Store::open(&again, &KEY).unwrap();
        let v: String = back
            .conn
            .query_row("SELECT v FROM t", [], |r| r.get(0))
            .unwrap();
        assert_eq!(v, "kept");
        assert!(matches!(
            Store::open(&again, &[8; 32]),
            Err(CoreError::StoreLocked)
        ));
    }

    #[test]
    fn a_busy_wal_checkpoint_refuses_the_snapshot() {
        let path = temp("busy");
        let writer = Store::open(&path, &KEY).unwrap();
        writer.conn.execute_batch("CREATE TABLE t (v TEXT); INSERT INTO t VALUES ('a');").unwrap();
        let reader = Store::open(&path, &KEY).unwrap();
        reader.conn.execute_batch("BEGIN;").unwrap();
        let _: String = reader.conn.query_row("SELECT v FROM t", [], |r| r.get(0)).unwrap();
        writer.conn.execute_batch("INSERT INTO t VALUES ('b');").unwrap();
        writer.conn.busy_timeout(std::time::Duration::ZERO).unwrap();
        assert!(writer.at_rest().is_err());
        reader.conn.execute_batch("ROLLBACK;").unwrap();
        assert!(writer.at_rest().is_ok());
    }

    #[test]
    fn a_restore_never_writes_over_a_vault_already_there() {
        let path = temp("there");
        let store = Store::open(&path, &KEY).unwrap();
        store
            .conn
            .execute_batch("CREATE TABLE t (v TEXT); INSERT INTO t VALUES ('newer');")
            .unwrap();
        drop(store);
        Core::restore_vault_snapshot(&path, b"older bytes").unwrap();
        let back = Store::open(&path, &KEY).unwrap();
        let v: String = back
            .conn
            .query_row("SELECT v FROM t", [], |r| r.get(0))
            .unwrap();
        assert_eq!(v, "newer");
    }

    #[test]
    fn the_change_count_moves_with_each_write_and_never_on_a_read() {
        let core = Core::open_wellness(&temp("changes"), &KEY, "https://x", "anon").unwrap();
        let before = core.vault_changes();
        core.db()
            .conn
            .execute_batch("CREATE TABLE t (v TEXT); INSERT INTO t VALUES ('a');")
            .unwrap();
        let after = core.vault_changes();
        assert!(after > before);
        let _ = core.vault_snapshot().unwrap();
        assert_eq!(core.vault_changes(), after);
    }

    #[test]
    fn an_in_memory_vault_has_no_snapshot() {
        let store = Store::open_in_memory(&KEY).unwrap();
        assert!(matches!(store.at_rest(), Err(CoreError::Store(_))));
    }
}

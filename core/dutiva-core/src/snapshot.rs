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

#[cfg(feature = "sync")]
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
        #[cfg(target_arch = "wasm32")]
        {
            let (busy, frames, checkpointed): (i64, i64, i64) =
                self.conn
                    .query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |r| {
                        Ok((r.get(0)?, r.get(1)?, r.get(2)?))
                    })?;
            if busy != 0 || frames != checkpointed {
                return Err(CoreError::Store("snapshot_checkpoint_busy".into()));
            }
            read_file(&path)
        }
        #[cfg(not(target_arch = "wasm32"))]
        {
            let _ = path;
            backup_file(&self.conn, &self.key_copy())
        }
    }
}

/// SQLite's online backup API, encrypted under the same key. Unlike a file
/// copy after a checkpoint, it is a consistent committed snapshot while other
/// connections keep writing and checkpointing the WAL.
#[cfg(not(target_arch = "wasm32"))]
fn backup_file(conn: &rusqlite::Connection, key: &[u8; 32]) -> Result<Vec<u8>> {
    let temp = std::env::temp_dir().join(format!("dutiva-vault-copy-{}.db", uuid::Uuid::new_v4()));
    let mut open = std::fs::OpenOptions::new();
    open.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        open.mode(0o600);
    }
    let created = open
        .open(&temp)
        .map_err(|e| CoreError::Store(e.kind().to_string()));
    let result = created.and_then(|file| {
        drop(file);
        let backup_result = (|| -> rusqlite::Result<()> {
            let mut copy = rusqlite::Connection::open(&temp)?;
            copy.execute_batch(&format!("PRAGMA key = \"x'{}'\";", crate::store::hex(key)))?;
            {
                let backup = rusqlite::backup::Backup::new(conn, &mut copy)?;
                backup.run_to_completion(100, std::time::Duration::from_millis(1), None)?;
            }
            drop(copy);
            Ok(())
        })();
        backup_result?;
        std::fs::read(&temp).map_err(|e| CoreError::Store(e.kind().to_string()))
    });
    for suffix in ["", "-wal", "-shm"] {
        let path = if suffix.is_empty() {
            temp.clone()
        } else {
            std::path::PathBuf::from(format!("{}{suffix}", temp.display()))
        };
        let _ = std::fs::remove_file(path);
    }
    result
}

#[cfg(feature = "sync")]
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
pub(crate) fn write_file_once(path: &Path, bytes: &[u8]) -> Result<()> {
    use std::io::Write;
    if path
        .try_exists()
        .map_err(|e| CoreError::Store(e.kind().to_string()))?
    {
        return Ok(());
    }
    // Write beside the target, then publish with atomic no-replace placement.
    // Unsupported filesystems fail safely, without a partial vault.
    let temp = path.with_extension(format!("restore-{}.tmp", uuid::Uuid::new_v4()));
    let mut open = std::fs::OpenOptions::new();
    open.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        open.mode(0o600);
    }
    let mut file = open
        .open(&temp)
        .map_err(|e| CoreError::Store(e.kind().to_string()))?;
    let written = file.write_all(bytes).and_then(|()| file.sync_all());
    drop(file);
    let result = written
        .and_then(|()| publish_without_replacing(&temp, path))
        .and_then(|()| sync_parent(path));
    let _ = std::fs::remove_file(&temp);
    result.map_err(|e| CoreError::Store(e.kind().to_string()))
}

/// Publish the complete temporary file without replacing a vault that appeared
/// first. Hard links give that no-replace atomicity on desktop Unix. Android's
/// `SELinux` policy denies them in app-private storage, so there the kernel's
/// no-replace rename is the publication primitive instead.
#[cfg(all(not(target_arch = "wasm32"), not(target_os = "android")))]
fn publish_without_replacing(temp: &Path, path: &Path) -> std::io::Result<()> {
    match std::fs::hard_link(temp, path) {
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => Ok(()),
        other => other,
    }
}

/// Android's kernel supports `renameat2(RENAME_NOREPLACE)` even though its
/// `SELinux` policy forbids the hard-link publication used above. The operation
/// is atomic and fails rather than replacing a vault that won the race.
#[cfg(target_os = "android")]
fn publish_without_replacing(temp: &Path, path: &Path) -> std::io::Result<()> {
    match rustix::fs::renameat_with(
        rustix::fs::CWD,
        temp,
        rustix::fs::CWD,
        path,
        rustix::fs::RenameFlags::NOREPLACE,
    ) {
        Ok(()) => Ok(()),
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => Ok(()),
        Err(e) => Err(e.into()),
    }
}

/// Publish the directory entry before the temporary name is removed. On the
/// Unix platforms Dutiva's native vaults use, this makes the hard-linked
/// restoration durable across a power loss.
#[cfg(not(target_arch = "wasm32"))]
fn sync_parent(path: &Path) -> std::io::Result<()> {
    #[cfg(unix)]
    {
        std::fs::File::open(path.parent().unwrap_or_else(|| Path::new(".")))?.sync_all()
    }
    #[cfg(not(unix))]
    {
        let _ = path;
        Ok(())
    }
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
pub(crate) fn read_file(path: &str) -> Result<Vec<u8>> {
    use sqlite_wasm_rs::vfs::transfer::DbTransfer;
    memvfs()?
        .export_db(path)
        .map_err(|e| CoreError::Store(e.to_string()))
}

#[cfg(target_arch = "wasm32")]
pub(crate) fn write_file_once(path: &Path, bytes: &[u8]) -> Result<()> {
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

#[cfg(all(target_arch = "wasm32", feature = "shelf_own"))]
pub(crate) fn remove_file(path: &Path) -> Result<()> {
    use sqlite_wasm_rs::vfs::VfsFilesManager;
    let vfs = memvfs()?;
    let name = path
        .to_str()
        .ok_or_else(|| CoreError::Store("path".into()))?;
    for candidate in [
        name.to_string(),
        format!("{name}-wal"),
        format!("{name}-shm"),
    ] {
        if vfs.remove(&candidate).is_err() {
            return Err(CoreError::Store("memory_vfs_remove".into()));
        }
    }
    Ok(())
}

#[cfg(all(test, feature = "sync"))]
mod tests {
    use super::*;

    const KEY: [u8; 32] = [7; 32];

    struct TestDir(std::path::PathBuf);

    impl TestDir {
        fn new(name: &str) -> Self {
            let dir = std::env::temp_dir()
                .join(format!("dutiva-snapshot-{name}-{}", uuid::Uuid::new_v4()));
            std::fs::create_dir_all(&dir).unwrap();
            Self(dir)
        }

        fn path(&self) -> std::path::PathBuf {
            self.0.join("vault.db")
        }
    }

    impl Drop for TestDir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn a_snapshot_is_the_file_at_rest_and_opens_only_with_its_key() {
        let dir = TestDir::new("rest");
        let path = dir.path();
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

        let again_dir = TestDir::new("again");
        let again = again_dir.path();
        Core::restore_vault_snapshot(&again, &bytes).unwrap();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(
                std::fs::metadata(&again).unwrap().permissions().mode() & 0o777,
                0o600
            );
        }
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
    fn an_active_wal_reader_does_not_block_a_consistent_snapshot() {
        let dir = TestDir::new("busy");
        let path = dir.path();
        let writer = Store::open(&path, &KEY).unwrap();
        writer
            .conn
            .execute_batch("CREATE TABLE t (v TEXT); INSERT INTO t VALUES ('a');")
            .unwrap();
        let reader = Store::open(&path, &KEY).unwrap();
        reader.conn.execute_batch("BEGIN;").unwrap();
        let _: String = reader
            .conn
            .query_row("SELECT v FROM t", [], |r| r.get(0))
            .unwrap();
        writer
            .conn
            .execute_batch("INSERT INTO t VALUES ('b');")
            .unwrap();
        let bytes = writer.at_rest().unwrap();
        reader.conn.execute_batch("ROLLBACK;").unwrap();

        let copy_dir = TestDir::new("busy-copy");
        let copy = copy_dir.path();
        Core::restore_vault_snapshot(&copy, &bytes).unwrap();
        let check = Store::open(&copy, &KEY).unwrap();
        let count: i64 = check
            .conn
            .query_row("SELECT count(*) FROM t", [], |r| r.get(0))
            .unwrap();
        assert_eq!(count, 2);
    }

    #[test]
    fn snapshots_keep_transaction_invariants_while_writes_continue() {
        use std::sync::Arc;
        use std::sync::atomic::{AtomicBool, Ordering};

        let dir = TestDir::new("concurrent");
        let path = dir.path();
        let writer = Store::open(&path, &KEY).unwrap();
        writer
            .conn
            .execute_batch(
                "CREATE TABLE pair_a (id INTEGER PRIMARY KEY, pad BLOB);
                 CREATE TABLE pair_b (id INTEGER PRIMARY KEY, pad BLOB);",
            )
            .unwrap();
        let snapshots = Store::open(&path, &KEY).unwrap();
        let stop = Arc::new(AtomicBool::new(false));
        std::thread::scope(|scope| {
            let writing_stop = Arc::clone(&stop);
            let writing = scope.spawn(move || {
                let mut id = 0_i64;
                while !writing_stop.load(Ordering::Relaxed) && id < 600 {
                    id += 1;
                    let tx = writer.conn.unchecked_transaction().unwrap();
                    tx.execute(
                        "INSERT INTO pair_a (id, pad) VALUES (?1, zeroblob(2048))",
                        [id],
                    )
                    .unwrap();
                    tx.execute(
                        "INSERT INTO pair_b (id, pad) VALUES (?1, zeroblob(2048))",
                        [id],
                    )
                    .unwrap();
                    tx.commit().unwrap();
                }
            });

            for _ in 0..12 {
                let bytes = snapshots.at_rest().unwrap();
                let copy_dir = TestDir::new("concurrent-copy");
                let copy = copy_dir.path();
                Core::restore_vault_snapshot(&copy, &bytes).unwrap();
                let check = Store::open(&copy, &KEY).unwrap();
                let (a, b): (i64, i64) = check
                    .conn
                    .query_row(
                        "SELECT (SELECT count(*) FROM pair_a), (SELECT count(*) FROM pair_b)",
                        [],
                        |r| Ok((r.get(0)?, r.get(1)?)),
                    )
                    .unwrap();
                assert_eq!(a, b, "snapshot split one transaction's pair");
                let integrity: String = check
                    .conn
                    .query_row("PRAGMA integrity_check", [], |r| r.get(0))
                    .unwrap();
                assert_eq!(integrity, "ok");
            }
            stop.store(true, Ordering::Relaxed);
            writing.join().unwrap();
        });
    }

    #[test]
    fn a_restore_never_writes_over_a_vault_already_there() {
        let dir = TestDir::new("there");
        let path = dir.path();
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
        let dir = TestDir::new("changes");
        let core = Core::open_wellness(&dir.path(), &KEY, "https://x", "anon").unwrap();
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

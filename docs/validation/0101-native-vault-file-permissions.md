# Validation 0101: native SQLCipher vault file permissions

Date: 2026-12-19
Status: defect fixed in source; local regression validation only, no production deployment or merge

## Scope and reproduced defect

Issue #2 requires durable vault recovery without weakening local vault
confidentiality. After the restore-path permission fix in validation 0100, a
direct live-store probe reproduced the broader defect: a newly opened native
SQLCipher vault and its live SQLite sidecars were all `-rw-r--r--` under the
machine's normal `022` umask:

```text
-rw-r--r-- private.db       4096
-rw-r--r-- private.db-shm  32768
-rw-r--r-- private.db-wal 749872
```

The database and WAL are encrypted, but they remain sensitive ciphertext and
the engineering wiki requires native vault files to be readable only by the
app.

## Root cause and correction

`Store::open` delegated first file creation to SQLite/SQLCipher. Those files
therefore inherited the process umask. Tightening only snapshot restoration,
as validation 0100 did, did not protect the live database or its WAL/SHM
sidecars.

`Store::open` now prepares native Unix vault files before SQLite opens them:

1. a missing database is pre-created with mode `0600`, avoiding even a brief
   world-readable first file;
2. an existing loose database, WAL or SHM is tightened to `0600` before the
   vault opens;
3. SQLite then gives newly created WAL/SHM sidecars the database's owner-only
   mode.

The change does not affect the browser memory-VFS path or non-Unix ACLs.

## Regression evidence

- The new Unix regression
  `native_vault_files_are_owner_only_even_when_a_loose_file_exists` proves:
  - a new live database, WAL and SHM are all `0600`;
  - an existing database manually loosened to `0644` is tightened on reopen;
  - the reopened live WAL and SHM are also `0600`.
- Mutation sensitivity: removing only the `prepare_private_vault(path)?` call
  made the regression fail with left `420` (octal `0644`) versus right `384`
  (octal `0600`); the source was restored immediately and the focused test
  passed again (`/tmp/store-mode-mutation.log`).
- `cargo test -p dutiva-core store::tests --features careers`: 21/21 passed.
- Related snapshot-restore functionality did not regress:
  `python3 tool/vault_snapshot_blockdevice_test.py` passed 5/5
  (`/tmp/vault-blockdevice-0101.log`).
- Full-tree `tool/gates.sh` completed with `== all gates passed`
  (`/tmp/gates-0101.log`), including formatting, Clippy/feature matrices,
  cargo-deny, Rust tests, documentation validation, backend/static contracts,
  every app/package analysis/test, real-Chrome browser speech regression,
  generated checks, PWA/voice-build and binding-pool checks.

## Boundaries

This is Unix filesystem evidence in the local disposable test environment. It
is not Windows/macOS/iOS/Android physical-device evidence and does not prove
the privacy of platform secure-storage key custody, backups, screenshots or
browser OPFS/IndexedDB state. No production data, service, deployment or merge
was used.

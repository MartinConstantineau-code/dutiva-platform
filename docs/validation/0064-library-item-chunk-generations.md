# Validation 0064: Library item chunk generations

Date: 2026-12-18. This record covers one backend correctness boundary needed
before hosted item metadata sync: a committed manifest must remain usable when
one of its keyed chunks is ledgered as a valid recompacted generation whose
sealed byte length differs from the length declared before recompaction.

## Reproduced defect

`shelf_apply_sync_write` joined `shelf_manifest_chunks` to `shelf_chunks` on
both chunk id and exact `sealed_bytes`. ADR-0029 deduplicates by keyed chunk
id, not compression generation, and migration 20261217100000 already corrected
manifest commit to the same invariant. A reproduction fixture with manifest
length 300 and a valid rewrite-generation ledger length 333 was therefore
wrongly refused as `upload_incomplete`; the pre-fix disposable PostgreSQL run
failed at that assertion before any item row was admitted.

## Implemented correction

Migration `20261217110000_library_item_chunk_generations.sql` replaces the
sync-admission helper. Item admission now requires the chunk id to exist in the
ledger and not be entering deletion, but no longer requires one compression
generation's byte length to match the manifest declaration. Upload completion
and quota accounting remain byte-exact at object admission; the correction is
limited to identity of an already-ledgered chunk.

`library_sync_test.sql` now replays the complete migration chain through the
new migration and carries the positive recompacted-generation admission
regression. [Backend](../wiki/Backend-Library.md#librarys-local-hosted-ciphertext-path)
records the invariant.

## Evidence

Commands run locally on 2026-12-18:

- Pre-fix `bash tool/backend_checks_local.sh library-sql`: reproduced
  `upload_incomplete` at the recompacted-generation item admission regression.
- Post-fix `bash tool/backend_checks_local.sh library-sql`: passed, including
  the positive generation admission, exact-retry/conflict receipts, RLS and
  service-only execution checks, migration rollback, five-round quota race and
  concurrent sync-admission race.
- `python3 tool/library_migration_contract_test.py`: passed.
- `python3 tool/migration_contract_scanner_test.py`: passed.

Full `tool/gates.sh` passed after these changes, including workspace Rust
1004/1004 tests passed, six explicit external-input fixtures ignored/not counted,
native/wasm composition, JPEG XL/local-voice composition, Flutter apps,
real-Chrome browser speech, documentation, migration/static/generated checks
and CI contract checks. `cargo deny` remained the standing optional
unavailable-tool skip.

## Boundaries

This is a backend prerequisite only. Hosted item metadata client sync, object
download, deletion lifecycle, conflict-resolution product policy and production
deployment remain unimplemented. No production migration was applied and no
hosted resource exists.

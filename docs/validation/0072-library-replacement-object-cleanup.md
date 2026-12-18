# Validation 0072: Library replacement object cleanup

Date: 2026-12-18. This record covers ciphertext-object garbage collection when
an admitted hosted Library item record is replaced by a newer upsert whose
manifest no longer carries every prior opaque chunk reference. It is local
disposable-backend/object-store evidence only; it is not production deployment,
B2 behavior, public binary-replacement UX or release evidence.

## Reproduced defects and root causes

The focused pre-fix SQL regression failed with:

```text
FAIL replacement admission captures both removed chunk objects: got 0, want 2
```

The server correctly replaced the item's mutable `shelf_item_chunks` reference
set, but it did so without durable evidence of which references had stopped
belonging to the item. After the mutation committed there was no exact way to
distinguish removed ciphertext objects from current live content, so those
objects could leak forever. Treating every current reference as cleanup
evidence would have been the opposite defect: it could delete the live
replacement content.

A second focused pre-fix core regression failed with `left: 1, right: 0` when
asserting that a clean live item pulled by a second device made no cleanup
mutation call. Because `delete_item_chunks` both prepares and mutates cleanup,
one call per ordinary pulled live item could exhaust its fixed 120/hour abuse
ceiling even when the server held no replacement evidence.

## Correction

Backend migration `20261217140000_library_replacement_object_cleanup.sql`
now:

- captures, inside the same admission transaction that installs a replacement
  item upsert, exactly the prior chunk references absent from the replacement
  manifest;
- stores those opaque chunk/object rows in service-only
  `shelf_item_object_cleanup` before replacing the mutable reference set;
- generalizes `shelf_prepare_item_chunk_deletion` so live items drain only
  pre-captured replacement rows while tombstones still capture their current
  references before those references are removed;
- never captures a live item's current content as deletion evidence;
- preserves the existing live-reference, useful-upload, signed-PUT drain,
  rewrite-generation alignment and exact object-finish protections;
- adds service-only batched `shelf_item_object_cleanup_pending_many`, bounded
  to 200 distinct item ids, plus the fixed `cleanup_status` abuse ceiling of
  600 requests/hour.

The `library-storage` edge now exposes read-only `cleanup_status` for one to
200 distinct item UUIDs. It validates the member/device envelope, calls the
service-only RPC, requires exact one-row-per-requested-item coverage, rejects
duplicate/malformed rows and returns exact per-item `itemRemaining` evidence.
It never prepares or deletes objects.

Core store migration 65 records that pre-existing live hosted rows have no
recoverable replacement evidence; tombstones remain pending because their
cleanup evidence was already exact. A first hosted item admission cannot
replace server-side references and now starts locally complete. Applied item
updates and tombstones reset completion. The serialized metadata pass reads
batched exact status for clean live rows, calls mutation-shaped
`delete_item_chunks` only for tombstones or nonzero pending evidence, and
retries until the server returns exact `itemRemaining=0`. Live-item completion
keeps upload-session evidence because that evidence still proves possession of
the current objects; only tombstone completion consumes and removes it.
Completion is guarded by the exact clean local row revision/stamp/mode that
the server answer concerned.

No product facade public API changed, so the two binding surfaces did not
require regeneration.

## Regression evidence

Commands run locally on 2026-12-18:

- `bash tool/backend_checks_local.sh library-sql`: passed `LIBRARY PASSED`,
  `LIBRARY STORAGE PASSED`, `LIBRARY SYNC PASSED`,
  `LIBRARY EXPORT ERASURE PASSED`, `LIBRARY LIFECYCLE PASSED`,
  `LIBRARY RECOVERY KEY PASSED`, `LIBRARY SWEEP SCHEDULE PASSED`,
  `LIBRARY RECOMPACTION PASSED`, `LIBRARY MIGRATION ROLLBACK PASSED`,
  `LIBRARY QUOTA RACE PASSED` and `LIBRARY SYNC RACE PASSED`. Focused coverage
  proves replacement admission captures both removed chunks, never captures
  the retained replacement chunk, drains both objects through exact finish,
  is a no-op for a live item with no replacement evidence, rejects empty/null/
  over-limit status batches and grants the new RPC only to the service role.
- `cargo test -q -p dutiva-core --features library`: passed 213/213 runnable
  tests (5 pre-existing optional-input tests ignored, not counted). Coverage
  includes first-admission completion without a cleanup call, a pulled live
  item with zero evidence making no mutation-shaped cleanup call, nonzero
  exact evidence making exactly one cleanup call, live-item cleanup completion
  while preserving upload evidence, no repeated call after completion, and
  reopened cleanup after return/removal.
- `cargo clippy -q -p dutiva-core --features library --all-targets -- -D warnings`: passed.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check and
  69/69 tests.
- `bash tool/backend_checks_local.sh library-live`: passed. An independent
  disposable member's replacement admission ran through the real
  edge/PostgreSQL/object-server path: batched status returned exact
  `itemRemaining=1`, the removed object's bytes were deleted, the live
  replacement object's bytes and reference remained, and a following tombstone
  deleted that current object (`LIBRARY LIVE REPLACEMENT CLEANUP PASSED`).
- `bash tool/backend_checks_local.sh library-supabase`: passed the local
  Supabase migration/reset, auth, upload, second-device decrypt, export,
  erasure and hosted-object client checks. The real second-device core path
  exercised the batched status transport before download.
- `python3 tool/library_migration_contract_test.py`,
  `python3 tool/request_envelope_contract_test.py`,
  `python3 tool/ci_static_contracts_test.py` and
  `dart run tool/check_docs.dart`: passed.
- Full `tool/gates.sh`: passed on the implementation tree, ending
  `all gates passed`; after this evidence line was finalized,
  `dart run tool/check_docs.dart` and `git diff --check` were rerun.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- This is local validation only. There is no production project, production
  migration, deployed scheduler, deployed edge runtime, B2 bucket, Canada East
  object evidence or production smoke.
- The object server is S3-compatible disposable validation, not Backblaze B2
  behavior.
- The public core currently has no separate binary-content replacement UX;
  this slice closes the server/protocol and hosted-sync object-lifecycle
  defect for replacement admissions without inventing product policy or UX.
- Replacement references removed before migration 1400 cannot be reconstructed
  because the server never captured them. This is acceptable only because the
  backend remains pre-production/local; it is not a production data-repair
  claim.
- Hosted recompaction client orchestration, hosted sign-in/sync UI,
  recovery-envelope/second-device UX, device revocation/rename UX, safe
  sign-out, Auth-user deletion, erasure-receipt retention/purge and
  physical-device/browser evidence remain open.

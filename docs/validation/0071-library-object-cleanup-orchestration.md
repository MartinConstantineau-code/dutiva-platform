# Validation 0071: Library hosted object-cleanup orchestration

Date: 2026-12-18. This record covers exact client orchestration for ciphertext
object deletion after a hosted Library item tombstone is admitted. It is local
disposable-backend/object-store evidence only; it is not production deployment,
B2 behavior, retention UI or release evidence.

## Reproduced defects and root causes

The focused pre-fix core regression
`hosted_item_remove_after_committed_objects_still_leaves_cleanup_evidence`
failed with `left: []` and the item id on the right: the client pushed the
hosted tombstone but never called item object cleanup. Metadata sync therefore
made the hosted record disappear while leaving no exact client-driven path for
the ciphertext objects.

The backend also could not answer per-item completion honestly. `prepared=0`
meant both "nothing remains" and "the item's references were already removed
while cleanup is still waiting behind another upload"; the user-wide deletion
count mixed unrelated rows and could not identify this item's state.

While implementing the regression, disposable recompaction validation exposed a
second lifecycle defect: an already item-admitted committed manifest still
counted as independent useful upload evidence. After that item was tombstoned
and its references removed, the manifest could protect the object forever. The
correction treats admission as transferring the dependency to the item
reference.

The validation itself had a stale-migration defect: storage/erasure SQL files
and the live/recovery/scheduler validation chains still exercised superseded
function signatures because new migrations had not been included everywhere.
Those chains were corrected rather than treating the old green result as
evidence.

## Correction

Backend migration `20261217130000_library_item_object_cleanup.sql` now:

- captures a tombstoned item's opaque chunk/object list in service-only
  `shelf_item_object_cleanup` before deleting mutable `shelf_item_chunks`
  references;
- keeps captured rows pending behind live non-tombstoned item references or
  still-useful open/committed-unadmitted uploads, without treating other
  tombstoned items as circular protection;
- aligns the captured object key with the current ledger generation before
  queueing deletion;
- completes captured rows when the exact object key's deletion finishes;
- retires logically dead tombstoned references after a confirmed logical-object
  DELETE so two items sharing one deduplicated chunk cannot deadlock cleanup;
- preserves live references as a hard `chunk_referenced` boundary;
- corrects committed-upload protection so an item-admitted manifest is not
  independent object evidence;
- treats completed cleanup rows as history rather than permanent suppression:
  if the item later returns with the same plaintext chunk and is tombstoned
  again, capture reopens that chunk's cleanup instead of leaking the new object;
  a stale exact retry of the prior object finish cannot complete that reopened
  evidence merely because the deterministic object key is reused;
- exposes service-only `shelf_item_object_cleanup_pending`, and
  `delete_item_chunks` returns exact `itemRemaining` in addition to the batch
  and user-wide backlog counts.

Core store migration 64 adds durable local `object_cleanup_done` evidence. The
serialized hosted metadata pass now retries cleanup for clean admitted item
tombstones. It marks completion only when the server returns
`itemRemaining=0`; pending/protected rows are retried by a later pass rather
than reported complete. Completion also removes the consumed upload-session
rows because their manifest no longer proves object possession. A later return
to synced storage therefore uses a fresh upload session and reopens cleanup
correctly. No product facade public API changed, so the two binding surfaces
did not require regeneration.

## Regression evidence

Commands run locally on 2026-12-18:

- `cargo test -q -p dutiva-core --features library`: passed 209/209 runnable
  tests (5 pre-existing optional-input tests ignored, not counted). Coverage
  includes the reproduced missing orchestration call, pending retry until the
  server's per-item completion answer, no repeated call after completion,
  fresh upload evidence after completed cleanup, and cleanup reopening when an
  item returns to synced storage and is removed again.
- `cargo clippy -q -p dutiva-core --features library --all-targets -- -D warnings`: passed.
- `bash tool/backend_checks_local.sh library-sql`: passed, including
  `LIBRARY STORAGE PASSED`, `LIBRARY SYNC PASSED`, `LIBRARY LIFECYCLE PASSED`,
  `LIBRARY RECOMPACTION PASSED`, `LIBRARY MIGRATION ROLLBACK PASSED` and both
  race suites. SQL coverage includes protected-upload pending evidence, exact
  object-finish completion, lifecycle handoff from an expired protecting
  upload, shared tombstoned-item references, cleanup reopening after a returned item is removed again, stale-finish protection across deterministic object-key reuse, private table privileges,
  service-only function privileges and the corrected admitted-manifest
  handoff.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check and
  67/67 tests, including transport of `itemRemaining`.
- `bash tool/backend_checks_local.sh library-supabase`: passed
  `SUPABASE LOCAL DB RESET PASSED`, `SUPABASE LOCAL AUTH PASSED`,
  `LIBRARY SUPABASE DEVICE IDENTITIES PASSED`,
  `LIBRARY SUPABASE RECOVERY ENVELOPE PASSED`,
  `LIBRARY SUPABASE RESUMABLE UPLOAD PASSED`,
  `LIBRARY SUPABASE SECOND DEVICE DECRYPT PASSED`,
  `LIBRARY SUPABASE EXPORT PASSED`, `LIBRARY SUPABASE ERASURE PASSED`,
  `LIBRARY SUPABASE END TO END PASSED` and
  `LIBRARY HOSTED OBJECT CLIENT PASSED`. The hosted-object client used the real
  core against disposable local Supabase/edge/object services: first cleanup
  stayed pending inside the signed-PUT drain and hosted download was already
  logically refused; after only the disposable database clock evidence was
  advanced, the next serialized pass deleted the object and stored exact local
  completion.
- `bash tool/backend_checks_local.sh library-live`: passed; see command output
  recorded with the commit evidence.
- Static migration/request/CI contracts and `dart run tool/check_docs.dart`:
  passed before commit.
- Full `tool/gates.sh`: passed before commit, ending `all gates passed`.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- This is local validation only. There is no production project, production
  migration, deployed scheduler, deployed edge runtime, B2 bucket, Canada East
  object evidence or production smoke.
- VersityGW/local object evidence is S3-compatible validation, not Backblaze B2
  behavior. The signed-PUT drain was advanced only inside disposable database
  evidence after proving it blocked immediate deletion; production timing was
  not weakened.
- Replacement-upload garbage collection after an admitted item is updated was
  still open at this point and is closed in [Validation
  0072](0072-library-replacement-object-cleanup.md); hosted recompaction client orchestration, hosted sign-in/sync UI,
  recovery-envelope/second-device UX, device revocation/rename UX, safe
  sign-out, Auth-user deletion, erasure-receipt retention/purge and
  physical-device/browser evidence remain open.
- Concurrent same-name collection resolution and non-destructive item conflict
  UX remain founder/product decisions; this slice does not invent policy.

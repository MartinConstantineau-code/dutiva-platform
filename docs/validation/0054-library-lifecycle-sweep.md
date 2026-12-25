# Validation 0054: Library ciphertext-object lifecycle sweep

Date: 2026-12-17. This record covers the local lifecycle worker primitive for
expired Library uploads, 30-day Recently-deleted object cleanup, signed-PUT
drain-aware deletion, and completion of erasure object cleanup. It is not
production scheduler deployment, B2 behavior, client retention UI or release
evidence.

## Implemented boundary

`20261217070000_library_lifecycle.sql` adds service-only lifecycle preparation
and correction surfaces:

- expired open uploads are atomically marked `aborted` with `aborted_at`;
- deterministic ciphertext-object keys are queued even when no chunk ledger row
  exists, because a signed PUT may have landed while its completion response
  was lost;
- tombstoned items are eligible for retention object cleanup only after 30
  days;
- chunks referenced by another item or expected by another open upload are not
  queued for deletion;
- upload batches now refuse a chunk already present in the durable deletion
  outbox with `chunk_deleting`;
- `shelf_prepare_lifecycle` performs bounded preparation and truthfully reports
  whether more lifecycle work remains;
- `shelf_object_deletion_users` returns bounded keyset pages of user identities
  with durable object-deletion work;
- deletion rows carry `not_before`, and claims cannot lease them early.

Signed PUTs cannot be revoked. Before `library-storage` creates one,
`shelf_mark_chunk_sign` now records database-side issuance evidence under the
same per-user lifecycle lock used by upload, deletion and erasure preparation.
Ordinary chunk deletion, expired-upload cleanup and erasure derive each object's
`not_before` from the latest recorded signing plus 16 minutes: the 900-second
maximum URL life plus one minute of clock/transport skew margin. This is a
technical consistency boundary, not a new retention policy.

Erasure now queues the union of ledgered chunks and chunks expected by upload
manifests, including a never-completed upload chunk whose object may exist only
in the object store. `library-storage` returns an honest `202` with
`objects_pending` when rows remain rather than falsely reporting completion.
Exact retry continues after account/device rows are gone, and the receipt is
finished only when the outbox is empty.

`library-sweep` is an internal secret-authenticated edge function, not a member
endpoint. It validates a streamed request envelope before database work,
optionally prepares lifecycle work, reads a bounded deletion-user page, claims
leased outbox rows, verifies every row's canonical or rewrite-generation object key before mutation
(the latter shape was added by [Validation 0058](0058-library-recompaction.md)),
sends short-lived signed DELETEs, confirms rows only after 200/202/204/404, and
then finishes a pending erasure receipt. Object or database failure returns
retryable `sweep_incomplete` rather than hiding an uncertain external effect.
The function is `verify_jwt = false` because the gateway cannot authenticate an
internal scheduler as a member; the function checks its own secret before any
database or object-store work.

## Defects corrected while implementing

1. A focused regression reproduced the deduplication/open-upload race: direct
   final deletion of a tombstoned item could queue a deduplicated chunk while
   an open upload still expected that same chunk. Confirming the object
   deletion could then remove bytes underneath the open upload. The SQL fix
   serializes the decision under the existing per-user advisory lock, treats
   open-upload expectations as protection when preparing deletion, and refuses
   later upload batches that try to depend on bytes already entering deletion.
   Regression coverage proves that the tombstoned item reference is still
   removed while the shared chunk bytes remain available to the open upload.
2. A second regression reproduced that erasure queued only the three ledgered
   fixture chunks (`got 3, want 4`) and missed a never-ledgered upload chunk
   whose signed PUT could already have landed. Erasure now queues the union of
   ledgered and manifest-expected deterministic object keys.
3. Review then showed that deleting immediately was still insufficient: a
   non-revocable signed PUT issued before deletion could land afterwards and
   recreate an orphan. This applied to erasure, expired uploads and direct
   final deletion of recently uploaded chunks. Signing evidence is now recorded
   before URL issuance and delayed deletion rows cannot be claimed until that
   evidence drains.

## Regression evidence

Commands run locally on 2026-12-17:

- `bash tool/backend_checks_local.sh library-sql`: passed, including
  `LIBRARY EXPORT ERASURE PASSED` and `LIBRARY LIFECYCLE PASSED` plus migration
  rollback, quota race and sync race. Disposable PostgreSQL evidence covers the
  reproduced open-upload race, expired-upload abort exact retry, ledgered and
  never-ledgered orphan object keys, protection by another open upload,
  29-day versus 30-day retention boundaries, deduplicated item references,
  deletion-user keyset pagination, signed-PUT evidence recording/refusals,
  drain-aware ordinary deletion and erasure, durable outbox completion, member
  execution refusal and service-only lifecycle execution.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check and
  56/56 tests. Coverage includes signed upload evidence before URL issuance,
  refusal to sign a chunk entering deletion, sweep secret authentication before
  body/database/object work, bounded defaults, malformed input, lifecycle
  preparation, object deletion and erasure completion, pending erasure `202`,
  retryable object failure without premature confirmation, non-canonical
  object-key fail-closed behavior, and retryable erasure-finish failure.
- `bash tool/backend_checks_local.sh library-live`: passed
  `LIVE BACKEND POSTGREST PASSED`, `LIBRARY LIVE LIFECYCLE SWEEP PASSED`,
  `LIBRARY LIVE POSTGREST PASSED`, `LIBRARY LIVE EDGE OBJECT PASSED`,
  `LIBRARY LIVE SYNC PASSED`, `LIBRARY LIVE END TO END PASSED`,
  `LIBRARY LIVE EXPORT ERASURE PASSED` and `LIBRARY LIVE LIFECYCLE PASSED`.
  The live drill used disposable PostgreSQL/PostgREST, host-run edge modules
  and the pinned local object server. It inserted a 31-day tombstone with a
  ledgered object plus an expired upload whose object PUT had landed without a
  ledger row, invoked the sweep secret, and verified both ciphertext objects
  were absent. In the erasure drill, an already-signed PUT was deliberately
  executed after the database rows were erased; the first erasure response
  stayed `objects_pending`, and exact retry after the disposable clock boundary
  removed that recreated object and every other owner object.
- `bash tool/backend_checks_local.sh library-supabase`: passed
  `SUPABASE LOCAL DB RESET PASSED`, `SUPABASE LOCAL AUTH PASSED`,
  `LIBRARY SUPABASE DEVICE IDENTITIES PASSED`,
  `LIBRARY SUPABASE RESUMABLE UPLOAD PASSED`,
  `LIBRARY SUPABASE SECOND DEVICE DECRYPT PASSED`,
  `LIBRARY SUPABASE EXPORT PASSED`, `LIBRARY SUPABASE ERASURE PASSED` and
  `LIBRARY SUPABASE END TO END PASSED`.
- `python3 tool/library_migration_contract_test.py`,
  `python3 tool/backend_edge_config_test.py`,
  `python3 tool/request_envelope_contract_test.py` and
  `python3 tool/ci_static_contracts_test.py`: passed.
- GitLab CI lint for the updated pipeline: passed with no errors or warnings.
- `dart run tool/check_docs.dart`: passed, `check_docs: clean`.
- Full `tool/gates.sh`: passed, ending `all gates passed`.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- This is a local worker primitive only. There is no deployed scheduler,
  production Supabase project, production migration, B2 bucket, Canada East
  object evidence, deployed edge runtime evidence or production smoke.
- The sweep processes bounded pages per invocation and expects repeated
  scheduling. Backpressure/latency for very large libraries is not production
  proven.
- VersityGW/local object evidence is S3-compatible validation, not Backblaze
  B2 behavior.
- Signed-URL drain protection depends on the database signing evidence written
  before URL issuance. It does not retroactively describe URLs signed before
  this migration; no production Library deployment exists that could contain
  such URLs.
- At this stage a chunk referenced only by a committed upload whose ciphertext
  record was never synced still had no lifecycle. [Validation
  0070](0070-library-committed-upload-lifecycle.md) later closes that technical
  gap by enforcing the manifest's existing expiry and sweeping unreferenced
  committed-but-unadmitted objects. Whether the product should instead use a
  distinct founder-approved admission grace period remains unresolved.
- Erasure Auth-user deletion, erasure-receipt retention/purge, recompaction,
  metadata-byte allowance policy, client Recently-deleted UI and hosted
  second-device key transfer remain open.

# Validation 0070: Library committed-upload object lifecycle

Date: 2026-12-18. This record covers the local backend lifecycle for ciphertext
objects whose upload manifest committed but whose item metadata was never
admitted. It is not production scheduler deployment, B2 behavior, client
retention UI or release evidence.

## Reproduced defect and root cause

A disposable PostgreSQL regression inserted a committed, expired upload manifest
with one ledgered ciphertext chunk and no admitted item row. Before the fix,
`shelf_prepare_lifecycle(10, 10)` queued zero objects (`got 0, want 1`), so the
bytes could remain stored forever. The same committed manifest also remained
valid for item sync admission after its expiry.

The root cause was a missing lifecycle state transition. `expires_at` was
enforced while a manifest was open but ignored after commit; lifecycle sweeping
covered only open expired uploads and 30-day item tombstones; and the backend
had no durable evidence distinguishing a committed upload consumed by an
applied item upsert from one whose metadata operation never committed.

## Correction

Migration `20261217120000_library_committed_upload_lifecycle.sql` now:

- adds `item_admitted_at` to committed manifests and writes it in the same
  transaction as an applied item upsert, because chunk references alone cannot
  prove which manifest was consumed under within-library deduplication;
- refuses item upsert admission for a committed manifest whose existing
  24-hour `expires_at` has passed, returning the existing stable
  `upload_incomplete` refusal rather than inventing a new client-visible code;
- adds `orphan_cleaned_at` as durable lifecycle-preparation evidence for an
  expired committed manifest with no item-admission evidence;
- takes the same per-account row lock used by sync admission before deciding
  that no admission exists, so an admission which started before expiry cannot
  race cleanup preparation after it;
- queues unreferenced objects through the existing durable object-deletion
  outbox with signed-PUT drain timing;
- protects chunks referenced by items, open uploads, unexpired committed
  uploads, or expired committed uploads whose cleanup has not yet been
  prepared. When several expired unadmitted uploads share a chunk, earlier
  preparation yields to the unprepared upload and the last one queues the shared
  object, preventing both premature deletion and permanent mutual protection;
- preserves rewrite-generation behavior: superseded canonical duplicates are
  object-only cleanup (`delete_ledger=false`) and only the current generation
  may carry logical ledger deletion;
- includes expired committed uploads in bounded `shelf_prepare_lifecycle` work
  and `hasMore` as the separate `committedUploads` count.

This uses the manifest's existing upload-session expiry as the fail-closed
validity boundary. It does not create a separate retention period. Whether the
product should instead have a distinct founder-approved admission grace period
remains an unresolved product decision.

## Regression evidence

Commands run locally on 2026-12-18:

- `bash tool/backend_checks_local.sh library-sql`: passed, including
  `LIBRARY SYNC PASSED`, `LIBRARY LIFECYCLE PASSED`,
  `LIBRARY RECOMPACTION PASSED`, `LIBRARY MIGRATION ROLLBACK PASSED`,
  `LIBRARY QUOTA RACE PASSED` and `LIBRARY SYNC RACE PASSED`. Lifecycle evidence
  covers the reproduced leak, exact retry, durable cleanup marking, expired
  admission refusal, continued admission before expiry, exact admission marking,
  admitted-object protection, shared-expired-upload protection handoff, object
  deletion completion, service-only execution and member execution refusal.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check and
  67/67 tests.
- `bash tool/backend_checks_local.sh library-live`: passed
  `LIVE BACKEND POSTGREST PASSED`, `LIBRARY LIVE RECOVERY ENVELOPE PASSED`,
  `LIBRARY LIVE RECOMPACTION PASSED`, `LIBRARY LIVE LIFECYCLE SWEEP PASSED`,
  `LIBRARY LIVE POSTGREST PASSED`, `LIBRARY LIVE EDGE OBJECT PASSED`,
  `LIBRARY LIVE SYNC PASSED`, `LIBRARY LIVE END TO END PASSED`,
  `LIBRARY LIVE EXPORT ERASURE PASSED` and `LIBRARY LIVE LIFECYCLE PASSED`.
- `bash tool/backend_checks_local.sh library-supabase`: passed
  `SUPABASE LOCAL DB RESET PASSED`, `SUPABASE LOCAL AUTH PASSED`,
  `LIBRARY SUPABASE DEVICE IDENTITIES PASSED`,
  `LIBRARY SUPABASE RECOVERY ENVELOPE PASSED`,
  `LIBRARY SUPABASE RESUMABLE UPLOAD PASSED`,
  `LIBRARY SUPABASE SECOND DEVICE DECRYPT PASSED`,
  `LIBRARY SUPABASE EXPORT PASSED`, `LIBRARY SUPABASE ERASURE PASSED`,
  `LIBRARY SUPABASE END TO END PASSED` and
  `LIBRARY HOSTED OBJECT CLIENT PASSED`.
- `python3 tool/library_migration_contract_test.py`,
  `python3 tool/backend_edge_config_test.py`,
  `python3 tool/request_envelope_contract_test.py` and
  `python3 tool/ci_static_contracts_test.py`: passed.
- `dart run tool/check_docs.dart`: passed, `check_docs: clean`.
- Full `tool/gates.sh`: passed, ending `all gates passed`.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- This is local backend validation only. There is no production project,
  production migration, deployed scheduler, deployed edge runtime, B2 bucket,
  Canada East object evidence or production smoke.
- VersityGW/local object evidence is S3-compatible validation, not Backblaze B2
  behavior.
- Object deletion orchestration from the Library client was closed after this
  record in [Validation 0071](0071-library-object-cleanup-orchestration.md).
  Replacement-upload garbage collection after an admitted item is updated, hosted recompaction
  client orchestration, hosted sign-in/sync UI, device revocation/rename UX,
  recovery-envelope/second-device UX, safe sign-out and physical-device/browser
  evidence remain open.
- A distinct admission grace-period policy is not chosen here. If the founder
  wants committed objects to remain admissible beyond the existing 24-hour
  upload-session expiry, that is a product decision requiring an explicit
  migration and client copy, not an engineering assumption.

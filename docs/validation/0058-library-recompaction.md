# Validation 0058: Library hosted recompaction object generations

Date: 2026-12-17. This record covers the local hosted recompaction/overwrite
boundary in `backends/library`. It does not create a Supabase project, create a
B2 bucket, deploy functions, apply a production migration, or authorize launch.

## Release gap and reproduced defects

The first local storage slices enforced immutable canonical object keys and
treated a different sealed size for an existing chunk id as an upload conflict.
That was safe for first upload but could not implement ADR-0029 recompaction:
devices can hold several valid compression generations for the same plaintext
chunk id, while the hosted object must remain readable to another device. A
naive rewrite-in-place design would also be unsafe because signed PUT URLs are
non-revocable capabilities for up to 900 seconds.

Implementation exposed and corrected real defects before final evidence:

- the first rewrite-completion draft inserted a superseded-object deletion row,
  whose generic cancellation trigger immediately cancelled the rewrite being
  completed;
- the original `(user_id, chunk_id)` deletion-row key could not represent a
  superseded generation and a later current generation independently;
- the original canonical `shelf_chunks` object-key constraint still rejected a
  valid rewrite key during completion;
- PostgreSQL exception rollback meant a completion path could not both persist
  cancellation evidence and return a refusal in one statement; the endpoint now
  cancels explicitly after contradictory object evidence;
- direct test-row insertion allocates a server sync revision, so the first live
  proof's hard-coded revision expectation was stale and failed as a legitimate
  assertion rather than being weakened;
- review of the object-generation race exposed two further overwrite defects:
  different-sized first uploads could race the canonical object before either
  completed, and a canonical object left behind when the ledger moved to a
  rewrite generation could become an unaccounted duplicate after commit or
  manifest expiry.

## Implemented correction

Migration `20261217100000_library_recompaction.sql` now adds exact-retry rewrite
operations, rewrite-specific object keys
`owner/<user id>/chunks/<chunk id>/rewrite/<operation id>`, fixed rewrite rate
actions, object-key-keyed deletion rows, and guarded ledger switching. Signing
requires a live item reference and a strictly smaller declared ciphertext size.
Completion requires service-side object HEAD evidence of exact landed size,
then atomically changes the chunk ledger object key/size and queues only the
superseded object. Usage accounting continues through the existing signed byte
delta trigger.

The deletion outbox distinguishes object cleanup from logical chunk-ledger
deletion. A superseded generation never makes the current object look deleted;
a current-generation row can remove the ledger only when deletion conditions
still hold. Cancelled or expired rewrite rows survive account-row erasure only
until their rewrite-specific objects pass the 16-minute signed-PUT drain and
DELETE/404 evidence. `library-sweep` and erasure retry both drain those rows.
Ordinary uploads deduplicate an already-ledgered chunk id across valid
compression generations rather than overwriting it. Different-sized first
uploads cannot race the same canonical object across open manifests; same-size
writers may share it because chunk id and accounting length agree. Completion
or commit of a manifest deduplicated into a rewrite generation queues an
obsolete canonical first-upload duplicate for object-only cleanup after the
same signed-URL drain, as do expired-upload preparation, item deletion and
erasure.

## Regression evidence

Commands run locally on 2026-12-17:

- `bash tool/backend_checks_local.sh library-sql`: passed. The focused
  recompaction suite passed 53 assertions, including different-size first-upload race refusal, exact signing retry,
  operation conflict, fixed rate actions, no-reference refusal, invalid-size
  refusal, wrong-size cancellation, 16-minute cleanup drainage, expired-write
  cancellation, exact cleanup retry, completion usage reduction, superseded
  object deletion without ledger removal, current-object deletion pending,
  service-trigger object-key immutability, second-generation completion,
  cross-generation upload dedupe, independent multi-generation deletion rows,
  exact object finish retry, erasure cleanup, and authenticated/service-only
  permission refusals. Final markers included `LIBRARY RECOMPACTION PASSED`,
  `LIBRARY MIGRATION ROLLBACK PASSED`, `LIBRARY QUOTA RACE PASSED` and
  `LIBRARY SYNC RACE PASSED`.
- `bash tool/backend_checks_local.sh library-deno`: passed 67/67 Deno tests,
  including rewrite endpoint object-key validation, exact evidence, cancellation
  on contradictory object state, rewrite export keys, erasure rewrite drainage,
  sweep rewrite cleanup, cross-generation upload dedupe and existing-generation
  completion without canonical object evidence.
- `bash tool/backend_checks_local.sh library-live`: passed real disposable
  PostgreSQL/PostgREST/object-server evidence, including `LIBRARY LIVE
  RECOMPACTION PASSED`, lifecycle sweep, encrypted sync/download, export,
  erasure and final `LIBRARY LIVE END TO END PASSED`/`LIBRARY LIVE LIFECYCLE
  PASSED` markers. The live drill signed a rewrite, PUT 43 replacement bytes,
  completed it through the edge function, observed the rewrite object key and
  reduced exported byte total, deleted the old object through the sweep, and
  completed erasure without rewrite rows remaining.
- `bash tool/backend_checks_local.sh library-supabase`: passed `SUPABASE LOCAL
  DB RESET PASSED`, local GoTrue sign-in, upload, second-device decrypt, export,
  erasure and `LIBRARY SUPABASE END TO END PASSED` against `supabase start` plus
  the pinned S3-compatible object server.
- Full `tool/gates.sh` evidence is recorded in the merge-request validation
  comment for the containing commit; no skipped test was counted as passed.

## Boundaries and remaining release defects

- This proves local rewrite object semantics only. It does not implement the
  Library client's background recompaction orchestration or prove hosted B2.
- Production lifecycle rules, deployed scheduler execution, Canada-region
  placement, browser CORS against real B2, provider cost evidence and legal
  review remain founder/release work.
- Auth-user deletion, erasure-receipt retention/purge, hosted client sign-in
  and interactive hosted device transfer remain open.

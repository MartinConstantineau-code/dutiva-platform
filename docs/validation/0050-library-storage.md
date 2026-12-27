# Validation 0050: Library ciphertext object sessions

<!-- evidence-metadata
date: 2026-12-17
environment: disposable
result: passed
products: library
-->

Date: 2026-12-17. This record covers the local `library-storage` slice only.
It is not deployment, Backblaze B2, Canada-region, client integration or
release evidence.

## Implemented boundary

`backends/library/supabase/functions/library-storage` now provides a
member-JWT edge function for ciphertext chunk objects:

- resumable upload-session opening with exact `opId` retry reconciliation;
- bounded batch declaration of shelf@2 chunk ids and sealed byte counts;
- short-lived SigV4 presigned PUT/GET/DELETE object URLs without giving the
  member an object-store key;
- completion only after a server-side signed HEAD proves the landed object
  exists at exactly the declared sealed byte count;
- commit only after every declared chunk is ledgered at its exact size;
- fixed hourly per-member abuse ceilings stored in PostgreSQL;
- durable deletion outbox rows, stable lease continuation, signed DELETE,
  and ledger/usage removal only after object deletion or proof of absence;
- stable JSON refusal codes documented in the function README.

The endpoint never receives plaintext file metadata. Its object keys remain
`owner/<user id>/chunks/<chunk id>`. Database ledger writes use service-only
RPCs; direct member ledger writes remain refused by the schema/RLS foundation
in Validation 0049.

## Defects corrected while implementing

1. The initial rate-limit adapter collapsed database/RPC failure into
   `rate_limited`. The endpoint now propagates the exact limited response or
   maps the database failure truthfully.
2. The initial deletion lease was random per invocation, so a failure after
   leasing could make immediate retry wait for lease expiry. The lease token
   is now deterministic for the member/item deletion operation and the SQL
   claim intentionally permits the same token to continue its in-flight rows.
3. A deletion-receipt failure after the object DELETE would have been
   reported as an ordinary database failure. It now remains
   `deletion_incomplete`, because the external object effect is uncertain.
4. Direct rate claims for an authenticated-but-unprovisioned account were
   reproduced as a raw foreign-key failure (`23503`) instead of the stable
   account refusal. The rate RPC now fails as `account_required` before
   writing, and counters cap at the refusal boundary rather than risking
   integer overflow.
5. A committed-manifest completion retry was reproduced as able to re-ledger
   a chunk after confirmed deletion. Completion is now idempotent only while
   the exact chunk remains ledgered; otherwise the committed manifest is not
   a write path for resurrection.
6. Commit was reproduced as accepting a complete chunk count whose byte sum
   differed from the manifest's declared total. Commit now verifies the exact
   byte total as well as chunk count and landed sizes.
7. `hex` no longer assumes every `Uint8Array` starts at byte offset zero.
8. Upload signing initially reported every non-open manifest as expired,
   including committed/aborted states, and completion could not distinguish
   a missing manifest from an undeclared chunk before object I/O. Both now
   fail with their truthful stable codes before unnecessary object work.
9. The live harness initially accepted PostgreSQL's temporary bootstrap
   server as readiness; it now requires repeated readiness after the real
   restart.

## Regression evidence

Commands run locally on 2026-12-17:

- `bash tool/backend_checks_local.sh library-sql`: passed, including
  `LIBRARY PASSED`, `LIBRARY STORAGE PASSED`, migration rollback and quota
  race markers. The storage SQL suite covers exact open retry, malformed and
  conflicting batches, null/non-numeric byte counts, idempotent declaration,
  completion and commit ordering, exact chunk byte totals, resurrection
  prevention after deletion, deduplicated usage, tombstone-only deletion,
  lease exactness, same-lease continuation, usage release only after confirmed
  object deletion, exact support-table privileges, rate-ceiling overflow
  resistance, unprovisioned-account refusal, and authenticated execute refusal.
  Quota enforcement itself remains covered by the schema suite and its
  concurrent quota race; endpoint quota mapping is covered in Deno.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check and
  19/19 tests. SigV4 PUT/GET/HEAD/DELETE outputs match independent botocore
  vectors for fixed inputs; endpoint unit coverage includes auth, exact RPC
  arguments, no secret exposure in URLs, exact-size HEAD completion,
  incomplete objects, quota/refusal mapping, download deletion exclusion,
  deletion retries and rate/envelope limits.
- `bash tool/backend_checks_local.sh library-live`: passed
  `LIVE BACKEND POSTGREST PASSED`, `LIBRARY LIVE POSTGREST PASSED`, and
  `LIBRARY LIVE EDGE OBJECT PASSED` in disposable containers/processes. The
  run used real PostgreSQL 18 plus PostgREST, the real Supabase client adapter,
  the real edge handler over HTTP, and a loopback object service implementing
  the required SigV4-authenticated PUT/GET/HEAD/DELETE subset. It proved
  sign-in refusal, exact open retry/conflict, batch declaration, presigned
  upload, tampered-signature object refusal, exact-size completion, commit,
  signed download byte round-trip, durable deletion preparation/claim/finish, object
  deletion and remaining-count closure.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- The loopback object service is a local SigV4-validating compatibility
  harness, not Backblaze B2. There is still no B2 bucket, Canada East proof,
  provider egress-cost evidence or production object lifecycle configuration.
- No Supabase project exists and this slice did not use the Supabase CLI or
  `supabase start`; it used disposable PostgreSQL/PostgREST directly.
  `config.toml` intentionally uses the local placeholder `library-local`;
  the founder must create/reconcile the real Canada project before deployment.
- The upload signer does not cryptographically constrain uploaded object
  length. Exact size is enforced before ledgering and wrong-sized objects are
  not counted, but incomplete/orphan object garbage collection is not yet
  implemented. This remains a cost-hardening release blocker.
- Hosted recompaction/overwrite semantics are deliberately absent: an
  existing chunk with a different ledgered byte count is
  `chunk_size_conflict`.
- The deletion batch/ceiling path is correct for interruption and retry but
  has not been performance-tested at worst-case shelf@2 scale.
- Sync-change ingestion that creates item chunk references is the next
  backend slice. This storage slice only deletes chunks for an already
  tombstoned item whose references exist.
- The endpoint has not been bundled/deployed by Supabase, exercised through
  production CORS, integrated with the Flutter/Rust client, or tested on a
  browser/device matrix.
- Whether encrypted item/collection metadata bytes count toward the 5 GB
  allowance remains the product decision recorded in Validation 0049.

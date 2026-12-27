# Validation 0053: Library ciphertext export and account-data erasure

<!-- evidence-metadata
date: 2026-12-17
environment: disposable
result: passed
products: library
-->

Date: 2026-12-17. This record covers ADR-0028 step 5's local backend slice:
member ciphertext/object export and erasure of Library's product rows and
chunk objects. It is not production deployment, B2 behavior, Auth identity
deletion, client integration or release evidence.

## Implemented boundary

`20261217050000_library_export_erasure.sql` adds three service-only database
surfaces:

- `shelf_export_metadata` returns the fixed allowance, stored-byte usage,
  ciphertext device labels and the wrapped recovery-key ciphertext. Continuous
  canonical base64 is used for long bytea values; no plaintext title, file
  name, note, tag, search text, thumbnail, library key or pairing key exists
  in the result.
- `shelf_export_chunks` returns bounded opaque pages of chunk id, object key
  and sealed size. `library-storage` signs each page as short-lived GET URLs
  so the member can export the ciphertext objects without a B2 key.
- `shelf_begin_account_erasure` first queues every chunk object in the durable
  deletion outbox, then removes the member's Library database rows in one
  transaction. `shelf_finish_account_erasure` marks the minimal erasure receipt
  finished only when that outbox is empty.

`20261217060000_library_erasure_reprovision.sql` blocks direct or service
re-provisioning of the same auth identity while an erasure receipt exists,
including after object cleanup finishes. Auth-user deletion is still separate
release work; until then the receipt is the fail-closed lifecycle boundary.

`library-sync` now has an `export` action combining ciphertext sync rows with
that ciphertext-only account metadata. `library-storage` now has
`export_chunks` and `erase_account` actions. Erasure is exact-retry by
client-generated `operationId`; conflicting reuse returns
`operation_conflict`. External object DELETEs are confirmed one at a time
through the existing deletion outbox, so a crash or lost response does not
hide an uncertain effect.

## Defects corrected while implementing

1. The first endpoint shape rate-limited every erasure retry before checking
   the receipt. That could never work after the atomic row deletion because
   rate rows belong to the deleted account. Exact retries of an existing
   erasure receipt now skip new rate-window work; only a first erasure spends
   the fixed `erase_account` ceiling.
2. The first endpoint shape also required an active registered device on every
   retry, but erasure correctly removes device rows. A retry for an existing
   erasure receipt is now allowed through only the erasure path, where the
   operation id is checked again; all other storage actions still require an
   active device.
3. The direct live harness's earlier backend RPC fixture had created ledgered
   chunks without matching local object bytes. The fixture now supplies those
   object bytes before export validation, so export evidence does not depend
   on an intentionally inconsistent object ledger.
4. A regression reproduced that the erased member could directly insert a new
   `shelf_accounts` row while object cleanup was still pending. Because
   finishing required no account row, that self-provisioning race could make
   the erasure receipt impossible to finish. Account insertion is now blocked
   while the receipt is pending. Because Auth-user deletion is not yet
   implemented, insertion remains blocked after finishing too; otherwise the
   same identity could silently reverse the erasure lifecycle. Regressions
   prove both refusals and that the erased account stays absent.

## Regression evidence

Commands run locally on 2026-12-17:

- `bash tool/backend_checks_local.sh library-sql`: passed, including the new
  43-assertion export/erasure suite plus migration rollback, quota race and
  sync race. SQL evidence covers canonical ciphertext metadata export,
  paginated object export, exact erasure retry, conflicting operation ids,
  per-member isolation, service-only execution, member enumeration refusal,
  deletion-outbox completion and the minimal finished receipt.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check and
  46/46 tests, including signed export pages, malformed export rows, exact
  erasure retry after device/account rows are gone, conflicting erasure
  operation ids and retryable object-removal failure.
- `bash tool/backend_checks_local.sh library-live`: passed
  `LIVE BACKEND POSTGREST PASSED`, `LIBRARY LIVE POSTGREST PASSED`,
  `LIBRARY LIVE EDGE OBJECT PASSED`, `LIBRARY LIVE SYNC PASSED`,
  `LIBRARY LIVE END TO END PASSED` and
  `LIBRARY LIVE EXPORT ERASURE PASSED` in disposable PostgreSQL/PostgREST.
  The drill exported ciphertext rows/objects, erased the member's rows,
  retried erasure exactly, verified object deletion reached the object store
  and queried PostgreSQL to prove no product rows or deletion rows remained.
- `bash tool/backend_checks_local.sh library-supabase`: passed
  `SUPABASE LOCAL DB RESET PASSED`, `SUPABASE LOCAL AUTH PASSED`,
  `LIBRARY SUPABASE DEVICE IDENTITIES PASSED`,
  `LIBRARY SUPABASE RESUMABLE UPLOAD PASSED`,
  `LIBRARY SUPABASE SECOND DEVICE DECRYPT PASSED`,
  `LIBRARY SUPABASE EXPORT PASSED`,
  `LIBRARY SUPABASE ERASURE PASSED` and
  `LIBRARY SUPABASE END TO END PASSED` against `supabase start` and the pinned
  VersityGW object server. Previously signed GETs no longer returned objects
  after erasure, exact retry finished without new object deletes, a different
  operation id conflicted, service-side PostgREST checks found no product
  rows, and one finished erasure receipt remained.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- This is account-data erasure of Library product rows and chunk objects. It
  does not delete the Supabase Auth user identity or implement a production
  cleanup worker; those remain release prerequisites. Until Auth deletion is
  represented, the same auth identity cannot re-provision over the erasure
  receipt; a genuinely later signup must be a distinct auth identity.
- At the time of the original slice, object deletion was performed
  synchronously by the member call. Validation 0054 corrects that boundary:
  objects with live signed-PUT evidence are delayed so an in-flight
  non-revocable PUT cannot recreate them, and the internal sweep primitive
  performs later cleanup. Production scheduling and completion latency remain
  unproven.
- The finished erasure receipt intentionally retains the user id, operation
  id, object count, byte count and timestamps as minimal operational evidence.
  Its retention/purge period is still an unresolved privacy decision.
- Export is paginated endpoint evidence, not a single atomic snapshot or a
  Flutter/client export flow.
- No Supabase project, production migration, deployed edge function, B2
  bucket, Canada East object evidence, production CORS or deployment smoke
  exists. VersityGW remains local S3-compatible validation, not Backblaze B2.
- Recently-deleted retention sweeps, orphan object garbage collection,
  recompaction, metadata-byte allowance policy and hosted second-device key
  transfer remain open.

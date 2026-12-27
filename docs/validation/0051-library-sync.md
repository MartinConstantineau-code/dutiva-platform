# Validation 0051: Library ciphertext sync admission and feed

<!-- evidence-metadata
date: 2026-12-17
environment: disposable
result: passed
products: library
-->

Date: 2026-12-17. This record covers the local `library-sync` slice only.
It is not deployment, client integration, second-device key transfer, export,
erasure or release evidence.

## Implemented boundary

`backends/library/supabase/functions/library-sync` and migration
`20261217020000_library_sync.sql` now provide:

- member-JWT `write` admission for sealed item and collection records;
- exact `opId` retry reconciliation from durable sync-operation receipts;
- conditional writes through `baseRevision`, with durable `conflict` outcomes
  rather than blind overwrites;
- server-revision ordered writes, with per-member admission serialization held
  through commit so feed order cannot pass an uncommitted lower revision;
- canonical padded base64 ciphertext transport, including rejection of nonzero
  unused padding bits;
- item upserts bound to a committed upload manifest for the same item;
- atomic replacement of opaque item chunk references, with missing, wrong-sized
  or deleting chunks refused;
- delete tombstones that keep chunk references available to the object-deletion
  lifecycle;
- a unified item/collection feed ordered by the shared server revision sequence;
- feed paging capped at 50 rows and ordinarily 8 MiB of decoded ciphertext,
  with one oversize record still able to synchronize alone;
- truthful `complete` evidence across row-count and byte-budget paging;
- a bounded recursive keyset walk that reads at most one row beyond a page
  boundary rather than scanning every remaining change for the member;
- fixed hourly abuse ceilings of 300 writes and 600 feed reads per member.

The endpoint and database never receive plaintext titles, file names, notes,
tags, search text, thumbnails or keys. Server admission order is hosted
conflict authority because the server cannot inspect sealed `updated_at` fields
and does not trust device clocks. This is intentionally different from the
person-owned S3 route's sealed-timestamp merge rule; the two synchronization
routes do not currently mix for one item.

## Defects corrected while implementing

1. The first writer implementation used `INSERT ... ON CONFLICT`. PostgreSQL
   can run both before-insert and before-update trigger paths for an updated
   upsert, consuming two server revisions for one logical write. The writer now
   uses explicit insert/update branches under the member admission lock.
2. The internal ciphertext-validation helper had no explicit service-role
   execute grant even though the service-only sync writer calls it as a
   security-invoker helper. The grant and privilege regression are explicit.
3. Base64 strings with nonzero unused padding bits could decode to the same
   ciphertext while violating the one-canonical-transport contract. SQL and
   endpoint validation now reject them.
4. A row-count-only feed could have returned many large records in one
   response. The feed now has a decoded-byte budget and truthful continuation
   evidence; SQL regression proves an eighth 1 MiB record fits while a ninth
   waits for the next page.
5. The feed query was restructured so ciphertext is joined and base64-encoded
   only after the page keyset is selected, rather than encoding every large
   row merely to calculate the page boundary. A naive PL/pgSQL optimization
   was rejected because splitting key selection and ciphertext projection
   across statements could mix read snapshots; the final recursive walk keeps
   both in one statement while reading at most one key beyond the page
   boundary.
6. The first byte-budget predicate could straddle its own ceiling: two
   ordinary 7 MiB records would have been returned in one “8 MiB” page. The
   predicate now admits only a page whose cumulative bytes fit the ceiling,
   except that a first oversize record is returned alone; regression evidence
   covers both exact-fit and straddling shapes.
7. Endpoint review found three additional bounded-resource/exactness defects:
   authentication happened only after parsing a potentially 96 MiB body,
   payload fingerprinting copied a worst-case ciphertext through multiple large
   JSON/string forms, and a missing database `has_more` field could have been
   treated as completion. Authentication now precedes body work, the payload
   fingerprint hashes ciphertext bytes once before a small canonical envelope,
   rate limiting precedes that fingerprint work, malformed feed rows fail
   closed without inventing completion, and UUIDs are canonicalized before
   fingerprinting so a case-only retry cannot become a false operation
   conflict. SQL review also closed a null-comparison path that could have
   treated a null write kind as an upsert; exact null-shape regressions now
   fail before mutation.
8. Initial SQL assertions treated all `P0001` failures as equivalent. They now
   assert exact stable error messages for operation conflict, invalid writes,
   missing chunks, deleting chunks and missing accounts.
9. A live-test expectation initially treated the latest-row feed as complete
   history. That was test-authoring error, not a product defect: overwritten
   intermediate revisions are intentionally represented only by the newest row.

## Regression evidence

Commands run locally on 2026-12-17:

- `bash tool/backend_checks_local.sh library-sql`: passed, including
  `LIBRARY PASSED`, `LIBRARY STORAGE PASSED`, `LIBRARY SYNC PASSED`,
  migration rollback, quota race and `LIBRARY SYNC RACE PASSED`. The sync SQL
  suite has 59 assertions covering exact retry, payload mismatch, conditional
  conflict and retry, update/delete/restore ordering, collection sharing of the
  sequence, base64 exactness, feed ordering/paging/byte budget/completion,
  invalid/null shapes, missing chunks, deletion resurrection prevention,
  row-limit and oversize continuation evidence, unprovisioned accounts and
  exact function privileges.
- The concurrent sync race uses real overlapping PostgreSQL sessions. It proves
  a faster second writer cannot commit before a slower first writer, revisions
  commit in admission order, and overlapping retries of one operation produce
  one row, one receipt and the same revision evidence.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check, lint
  and 36/36 tests. Seventeen are sync endpoint tests covering authentication,
  request shape, exact RPC arguments and a fixed payload-fingerprint vector,
  applied/conflict outcomes, stable operation conflict, write/read failure
  separation, feed mapping, malformed row failure, rate limiting, canonical
  transport, deletion/collection manifest rules, bad JSON, oversized envelopes
  and method refusals.
- `bash tool/backend_checks_local.sh library-live`: passed
  `LIVE BACKEND POSTGREST PASSED`, `LIBRARY LIVE POSTGREST PASSED`,
  `LIBRARY LIVE EDGE OBJECT PASSED` and `LIBRARY LIVE SYNC PASSED` in
  disposable PostgreSQL 18/PostgREST with the real edge handlers over HTTP.
  The sync path proved bad-token refusal, exact write retry, payload-mismatch
  conflict, durable conditional conflict retry, delete tombstone admission,
  ordered feed rows, cursor closure and byte-identical ciphertext transport.
- `python3 tool/request_envelope_contract_test.py`: passed.
- `python3 tool/backend_edge_config_test.py`: passed.
- `python3 tool/ci_static_contracts_test.py`: passed.
- `python3 tool/library_migration_contract_test.py`: passed.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- The live sync ciphertext is synthetic opaque bytes, not a real shelf item or
  collection record produced/opened by the Rust core. End-to-end encrypted
  client synchronization remains unproven.
- No Rust/Flutter client integration, second-device identity, hosted key
  transfer, recovery-envelope endpoint, export, erasure orchestration or
  browser/device matrix exists yet.
- No Supabase project, deployment, production migration, production CORS or
  deployed edge-function evidence exists.
- The feed is latest-row forward synchronization, not immutable history. This
  is sufficient for state replication but not audit replay.
- The largest record path is bounded but not performance-proven. A 96 MiB
  request ceiling and worst-case large feed responses are still high-memory
  transport work; segmented record transport may be needed after measurement.
- Server-order hosted conflict authority and the own-storage route's
  sealed-timestamp merge remain separate synchronization semantics. They must
  not be mixed without an explicit architectural reconciliation.
- Recently-deleted retention sweeps, final hard deletion, orphan object
  garbage collection, recompaction, export/erasure and the metadata-byte
  allowance decision remain open.

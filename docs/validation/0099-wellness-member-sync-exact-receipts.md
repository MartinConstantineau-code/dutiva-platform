# Validation 0099: Wellness member-sync exact operation receipts

Date: 2026-12-19
Status: defect fixed in source; disposable PostgreSQL/PostgREST validation only, no production migration, deployment or merge

## Scope and reproduced defect

Issue #3 requires durable idempotent server-ordered writes. Wellness already
used durable operation receipts, but those receipts were keyed essentially by
member and operation UUID. The SQL contract even treated an altered payload
under the same operation id as a successful replay. That is not the same
operation: it can return false evidence that the changed mutation succeeded.

Before the fix, changing the journal regression to require `key_conflict` for
altered facts failed in the canonical disposable PostgreSQL suite with
`FAIL: altered retry error was missing` (`/tmp/wellness-sql-receipt-repro.log`).
The old implementation replayed the first receipt instead of refusing the
altered reuse.

## Implemented correction

Migration `20261219020000_member_sync_exact_receipts.sql` adds
`request_fingerprint` to `portal_member_sync_operations`. New receipts store a
SHA-256 digest of the exact mutation facts for:

- journal page upsert/delete;
- health-record item upsert/delete;
- habit upsert and habit tick/untick;
- check-in content and day-mode writes;
- guide-line and guide-section writes;
- journey-privacy consent switches.

Each server-ordered RPC now computes that fingerprint and replays a durable
receipt only when it matches exactly. Reusing the operation id for different
facts raises `key_conflict` before any row write. Receipts written before this
migration cannot be compared exactly; for migration compatibility they remain
replayable only when collection and row match, and reuse for another row is
still `key_conflict`.

The shared replay boundary also makes guide-line and guide-section operations
take the same per-member operation serialization lock before receipt lookup
that the other Wellness writers already used. Exact concurrent retries cannot
therefore race the lookup/insert pair into a duplicate-key error.

## Regression coverage

The canonical Wellness SQL tests now prove for every owning surface that an
exact retry replays without a second write while altered facts are refused as
`key_conflict`. Journal coverage additionally proves delete-operation
fingerprints and the documented pre-fingerprint migration compatibility
boundary. `member_row_sync_postgrest.py` proves at the authenticated PostgREST
transport that an altered reuse returns exact `key_conflict`, while the exact
retry afterwards still returns the original receipt.

## Evidence

- Pre-fix reproduction: `FAIL: altered retry error was missing` in
  `journal_server_sync.test.sql` (`/tmp/wellness-sql-receipt-repro.log`).
- Canonical SQL suite: `bash tool/backend_checks_local.sh wellness-sql` passed
  (`test:db passed`) with the exact-retry, altered-reuse and synchronized
  guide-section same-operation race assertions enabled.
- Mutation sensitivity: removing only the guide-section operation lock made
  the synchronized same-operation race fail with duplicate key
  `portal_member_sync_operations_pkey`; the migration was restored immediately
  (`/tmp/wellness-sql-guide-lock-mutation3.log`).
- Canonical PostgREST suite: `bash tool/backend_checks_local.sh wellness-postgrest`
  passed with `journal retry/key-conflict/device/delete races, legacy direct
  delete ordering, never-present delete ordering, and record delete race all
  server-ordered`.
- Static migration contracts: `python3 tool/wellness_migration_contract_test.py`
  and `python3 tool/migration_contract_scanner_test.py` passed.
- Full-tree `tool/gates.sh` passed after the migration, tests and wiki
  updates, ending in `== all gates passed` (`/tmp/gates-0099.log`).

## Boundaries

This is disposable loopback PostgreSQL/PostgREST evidence through the real
migration chain and authenticated HTTP transport. It is not a hosted Supabase
project proof, production migration rehearsal, deployment proof or physical
multi-device test. No production data, migration, deployment or merge was
used.

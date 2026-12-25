# Validation 0098: Wellness member-row PostgREST tombstone race

Date: 2026-12-19
Status: defect fixed in source; disposable PostgreSQL/PostgREST validation only, no production migration, deployment or merge

## Scope and reproduced defect

Issue #3 requires durable delete-plus-tombstone transactions, server-issued
ordering and concurrent-device evidence. Validation 0097 added concurrent
journal SQL evidence, but it had not exercised the authenticated PostgREST
transport used by clients. Closing that gap exposed a real defect rather than
merely adding evidence.

The first real PostgREST journal delete/update race failed with state
`1|1|1|10|7`: one live row remained while its tombstone and one delete receipt
also existed. The delete revision (10) was newer than the admitted update
revision (7), so the delete had won server admission order, yet the losing
upsert had still resurrected the row.

Root cause: PostgreSQL runs a `BEFORE INSERT` trigger before an
`INSERT ... ON CONFLICT` waits behind another transaction. The old tombstone
check could therefore pass before the upsert waited for the concurrent delete.
When the delete committed and the wait ended, PostgreSQL continued the upsert
without running that before-trigger check again. The same mechanism existed in
journal pages and health-record items.

## Implemented correction

Migration `20261219010000_member_row_sync_tombstone_race.sql` adds
after-write tombstone checks on both `portal_journal_entries` and
`portal_health_items`. The after-insert/update trigger runs after conflict
resolution. If a concurrent delete committed while the write waited, the check
sees the tombstone and raises inside the writing transaction, rolling back the
would-be resurrected row. The existing before-write checks remain the immediate
error path for an already-visible tombstone, and the after-write checks are
table triggers rather than RPC-only logic, so they also guard the legacy direct
write path for the existing-row conflict shape. The server-ordered journal and
record RPCs also take a per-member-row admission lock after exact receipt
replay and before writing. That second barrier covers the case where the row
has never reached the server: without it, a delete can be inside its
uncommitted tombstone write while a first upsert commits, leaving row plus
tombstone in no valid serial order.

## Regression coverage

`backends/wellness/supabase/tests/member_row_sync_postgrest.py` starts
loopback-only disposable `postgres:18` and `postgrest/postgrest:v14.1`
containers, applies `local_shims.sql` and the complete rewritten Wellness
migration chain, creates a real authenticated PostgREST caller and then proves:

1. two concurrent uses of the same journal operation return the same receipt
   and leave one row plus one durable receipt;
2. two clock-skewed competing journal edits leave two receipts, with the
   surviving row revision exactly equal to the greatest admitted revision;
3. a journal delete/update race leaves no live row, exactly one tombstone and
   one delete receipt, with the delete revision newer than any admitted update;
4. a delete racing the first upsert of a row not yet present on the server
   leaves no live row and exactly one tombstone in either valid serial order;
5. when the delete is the earlier serial operation, the late upsert is refused
   through PostgREST with the exact `journal_entry_deleted` or
   `member_row_deleted` error rather than an unrelated transport failure;
6. a legacy direct PostgREST merge-upsert racing a table DELETE leaves no live
   row and exactly one tombstone, proving the table-level after-write barrier
   without relying on the RPC admission lock;
7. the equivalent health-record delete/update race leaves the same final
   tombstone state through `portal_record_sync_write`.

The journal timing instrumentation comes from the existing test-only race
fixture; the health-record fixture adds the same kind of pause trigger only in
the disposable database. The timing widens races without changing write facts.
`tool/backend_checks_local.sh wellness-postgrest` is the canonical local entry
point.

## Evidence

- Pre-fix reproduction: the first authenticated PostgREST race failed with
  `delete/update PostgREST atomicity failed: 1|1|1|10|7`, the live-row /
  tombstone / delete-receipt / delete-revision / update-revision tuple described
  above.
- Mutation sensitivity: with only the journal after-write trigger removed, the
  legacy direct race failed with `legacy direct delete/upsert atomicity failed:
  1|1`; with only the journal row-admission lock removed, the never-present
  race failed with `never-present delete/create PostgREST ordering failed:
  1|1|1|17|18`. During root-cause isolation, before the row-admission lock
  existed, removing the health-record after-write trigger likewise failed with
  `record delete/update PostgREST atomicity failed: 1|1|1|15|12`. The migration
  was restored immediately after each rehearsal.
- Non-mutated direct harness run passed:
  `member-row sync PostgREST concurrency passed: journal retry/device/delete
  races, legacy direct delete ordering, never-present delete ordering, and
  record delete race all server-ordered`.
- Canonical mode: `bash tool/backend_checks_local.sh wellness-postgrest`
  passed.
- Canonical SQL suite: `bash tool/backend_checks_local.sh wellness-sql` passed,
  confirming that the migration chain and existing journal concurrency suite
  still apply in disposable PostgreSQL.
- Full-tree `tool/gates.sh` completed with `== all gates passed`
  (`/tmp/gates-0098.log`). Final validation-document wording was then rechecked
  with `dart run tool/check_docs.dart`.

## Boundaries

This is disposable loopback PostgreSQL/PostgREST evidence through the real
migration chain and authenticated HTTP transport. It is not a hosted Supabase
project proof, production migration rehearsal, deployment proof or physical
multi-device test. It does not alter the compatibility boundary for old clients:
legacy direct writes remain possible during cutover, but only updated clients
provide the complete lost-response and row-admission ordering contract. In
particular, the table trigger covers the legacy existing-row conflict shape;
it cannot put legacy writes inside the RPC's per-row admission lock for a row
that has never reached the server. No production data, migration, deployment
or merge was used.

# Validation 0136: Invest row-sync admission race

Date: 2026-12-20

## Scope

This validation covers Invest's generic member-row admission boundary for one
row shared by concurrent devices. The server owns conflict order. Exact retry
of one operation must reconcile without a second mutation, while independent
delete and upsert operations for the same member row must produce one state
that could have resulted from a serial server admission order.

## Reproduction and root cause

A new disposable PostgreSQL race first created a valid tombstone for a row
whose create had not reached the server. Timing-only test instrumentation then
paused an upsert after it had locked that tombstone for retirement. An
independent delete raced it.

Before the correction, canonical Invest SQL validation reproduced:

```text
ERROR:  delete/upsert race left an impossible row/tombstone state: row=1 tombstone=1
```

Review of that fix exposed another tombstone-boundary defect: the boundary
existed only inside the new RPC. A direct insert after an RPC delete could
resurrect the row without retiring the tombstone, and a direct delete of an
existing row wrote no tombstone. With the first admission lock in place but
before table triggers, the direct-insert regression reproduced
`row sync server-order tests failed: 1` in canonical Invest SQL validation.
The legacy compatibility review exposed one more original split-write
shape: the older client's tombstone upsert was a separate follow-up to its
row delete. Without a freshness guard that upsert could arrive after another
device restored the row and recreate deletion evidence beside it. Removing
the guard as a mutation reproduced `row sync server-order tests failed: 1`
in canonical Invest SQL validation. A valid uppercase UUID tombstone key
also reproduced `row sync server-order tests failed: 1` because admission
locking treated it as the same UUID while retirement later looked only for
the canonical text key. The existing-row legacy merge-upsert shape also
reproduced the known PostgreSQL `INSERT ... ON CONFLICT` ordering trap: its
`BEFORE INSERT` work did not rerun after waiting behind a
concurrent delete, producing

```text
ERROR:  legacy merge-upsert/delete race left an impossible row/tombstone state: row=1 tombstone=1
```

After write-complete retirement repaired that state, revision-sensitive
instrumentation reproduced the remaining inversion in the same shape. The
upsert allocated its server revision before waiting behind the delete, so the
surviving later upsert carried the lower revision:

```text
ERROR:  legacy merge-upsert/delete race inverted server revisions: row=38 tombstone=39
```

That state matches neither serial order:

- delete first, then upsert: row present, tombstone retired;
- upsert first, then delete: row absent, tombstone present.

The root cause was missing admission serialization in
`invest_row_sync_write`, together with tombstone logic existing only in that
RPC. Operations were serialized only by operation id for exact retry.
Independent operations for the same row could overlap. An upsert retires the
tombstone, while a delete removes any row and writes tombstone evidence. In
the never-present/previous-tombstone shape there is no existing row lock to
serialize the pair, so the upsert could commit its row after the delete had
already written or locked tombstone evidence, then the delete could recreate
that tombstone. Neither ordinary database row locking nor the operation-id
lock made the pair equivalent to one serial server admission order. Direct
legacy writes bypassed the RPC entirely and therefore could not even apply
that boundary once it was added only there. A write-only-before-insert
trigger was still insufficient for merge-upserts because PostgreSQL does not
rerun that trigger after the upsert waits behind a concurrent delete. A
legacy delete outside the advisory protocol could therefore invert the
allocation order of the surviving row and retired tombstone revisions.

## Implemented correction

Migration `0065_row_sync_admission_serialization.sql` replaces
`invest_row_sync_write` with the same exact-receipt implementation plus one
transaction-scoped advisory lock keyed by member, table and row. The lock is
taken only after exact-retry reconciliation and before any new mutation. A
retry whose receipt is already durable therefore still returns without being
treated as a new mutation. Independent operations for distinct rows can still
proceed independently.

The migration also preserves the legacy tombstone upsert path used by
cutover clients while closing direct deletion. Tombstone upserts join the
same row admission lock; when a later row write has already won, the late
legacy upsert becomes a successful no-op rather than recreating deletion
evidence beside the live row. Tombstone time and revision remain
server-stamped, tombstone identity is immutable across update, and a member
cannot erase the evidence directly.

It moves the row/tombstone pair into table-trigger enforced server behaviour
for all three replicated Invest tables:

- a `BEFORE INSERT` trigger takes the same member-row admission lock before
  speculative insertion and retires a superseded tombstone atomically; the
  row-stamp trigger independently reacquires that lock before sequence
  allocation so correctness does not depend on alphabetical trigger order;
- an `AFTER INSERT OR UPDATE` trigger retires a superseded tombstone again
  after the write completes, covering an `ON CONFLICT` upsert that waited
  behind a concurrent delete after its `BEFORE INSERT` work;
- a `BEFORE DELETE` trigger joins the same member-row admission protocol
  before the row mutation, so a legacy delete cannot wait outside it and
  invert revision allocation order;
- an `AFTER DELETE` trigger writes or refreshes the tombstone in the same
  write transaction; and
- the RPC uses that trigger-written revision for an existing-row delete and
  still writes tombstone evidence itself when deleting a row not yet present.

UPDATE acts on an existing row whose ordinary row lock already serializes
it against writes that have entered admission. INSERT and DELETE explicitly
share the advisory admission lock: INSERT is the never-present shape with no
such row lock, while DELETE must not sit outside the protocol and invert
server revision allocation order. A zero-row legacy DELETE still fires no row
trigger and therefore remains outside durable tombstone evidence.

The correction is at the server admission layer because the server owns
conflict order. No client clock or client ordering claim is involved.

## Regression evidence

The regression is deterministic integration evidence, not a mock:

- a mutation with the late-tombstone freshness guard removed failed as
  `row sync server-order tests failed: 1`;
- `row_sync_delete_upsert_race_setup.sql` creates the valid prior tombstones
  plus timing-only tombstone pause triggers and revision-capture
  instrumentation;
- two real independent PostgreSQL sessions then run the actual RPC, one upsert
  and one delete;
- a second race runs a legacy direct INSERT against an independent RPC delete
  for another never-present row;
- a third race runs a legacy direct merge-upsert against a legacy direct
  delete for an existing row, captures the retired tombstone revision, and
  requires the surviving upsert revision not to precede it;
- `row_sync_delete_upsert_race_verify.sql` requires exactly two durable
  operation receipts for the RPC pair, exactly one row-or-tombstone state for
  each pair, and revision evidence consistent with the surviving serial
  winner; and
- the timing trigger is dropped after verification.

`row_sync_server_order_test.sql` additionally verifies direct insert/update
server stamping and, across all three replicated tables, direct deletion of
existing rows writing tombstones and direct insertion retiring those
tombstones. Its watchlist case also verifies that a direct insert after an
RPC delete retires that tombstone. Separate assertions prove the legacy
delete-plus-tombstone-upsert sequence remains compatible, caller-supplied
tombstone stamps are replaced, a valid uppercase UUID key is stored in the
canonical row-key form and retired by a later row write, a late upsert cannot
recreate deletion evidence beside a live row, tombstone identity cannot be
rewritten, and the evidence cannot be erased directly.

Canonical `env PATH=... bash tool/backend_checks_local.sh invest-sql` failed
before the migration with the reproduced row-plus-tombstone error and passed
after it, including:

```text
applying 0065_row_sync_admission_serialization.sql
realized export regression passed
realized export cap/snapshot concurrency regression passed
row sync delete/upsert concurrency passed
check answer retry concurrency passed
atomic erasure concurrency passed
memory consent v2 concurrency passed
invite claim concurrency passed
charter confirm concurrency passed
test:rls passed
```

Related regression evidence passed:

- existing server-order, exact-retry, malformed-write atomicity,
  cross-tenant and access-gate SQL tests inside the same canonical suite;
- `cargo test -q -p dutiva-core --features invest row_sync`: 14/14;
- `python3 tool/invest_migration_contract_test.py`: 2/2; and
- `python3 tool/migration_contract_scanner_test.py`: 2/2.

`docs/wiki/Sync.md`, `docs/wiki/Backend.md` and
`docs/specs/generic-replication.md` were corrected in the same change. The
Backend page's stale last-writer-wins/device-stamp wording was replaced with
the actual server-ordered contract.

## PostgREST transport evidence

`backends/invest/supabase/tests/row_sync_postgrest.py` starts loopback-only
disposable `postgres:18` and `postgrest/postgrest:v14.1` containers, applies
`local_shims.sql` and the complete Invest migration chain, creates a real
authenticated caller, and proves the transport shape clients actually use:

1. two concurrent uses of one operation return the same receipt and leave one
   row plus one durable receipt;
2. altered reuse of that operation id is refused through HTTP with the exact
   `key_conflict` error, after which the exact retry still returns the first
   receipt;
3. competing device upserts leave two receipts and the surviving row revision
   equal to the greatest admitted revision;
4. a never-present row upsert/delete race stretched at tombstone retirement
   leaves no live row, exactly one tombstone, two receipts, and the later
   delete revision newer than the upsert receipt;
5. the exact legacy direct row-delete plus follow-up tombstone-upsert shape
   succeeds through PostgREST, caller stamps are replaced, direct tombstone
   deletion remains ineffective, and a restored row retires the evidence;
6. the late legacy tombstone upsert after that restore is also a successful
   HTTP no-op and cannot recreate row-plus-tombstone state;
7. a legacy direct insert after an RPC never-present delete retires the RPC's
   tombstone;
8. a newly written uppercase valid UUID tombstone key is canonicalized and
   retired by the row restore; and
9. a timed legacy direct delete/merge-upsert race through HTTP leaves the row
   without deletion evidence; and
10. the real public Invest facade signs in through the Supabase-shaped fixture,
    writes a watchlist row locally, has the first committed
    `invest_row_sync_write` response dropped before it reaches the caller,
    retries the same durable operation exactly once, reads the row back,
    deletes it locally, syncs the delete, and leaves exactly the server state
    `row=0 tombstone=1` with two durable receipts total (one upsert, one
    delete), one confirmed push and no rejection on each write.

Mutation sensitivity is transport-specific too: with only the late-tombstone
freshness guard removed, the harness failed with `RuntimeError: late legacy
tombstone follow-up recreated deletion evidence`; the migration was restored
immediately after the rehearsal. The non-mutated canonical command
`bash tool/backend_checks_local.sh invest-postgrest` passed with
`invest row-sync PostgREST concurrency passed: exact retry/key conflict,
device-order and never-present races, legacy direct delete/upsert
compatibility, late/uppercase tombstones, RPC-delete/direct-create,
merge/delete race, and real-core lost-response retry plus upsert/delete
round trip`.

After the lost-response probe, documentation and wiki corrections, the final
uncommitted tree passed the complete `tool/gates.sh` sequence and ended
`== all gates passed`. In that run the workspace Rust suite passed 1121/1121
counted tests with 10 pre-existing ignored tests, the Kotlin/UniFFI-facing
binary passed 17/17 counted tests with one ignored, documentation validation
was clean across 301 Markdown files, the browser speech regression passed in
real Chrome, and formatting, Clippy/feature matrices, cargo-deny, every
application/package analysis and test suite, backend static contracts,
generated token/string/pronunciation checks, PWA/voice-build and binding-pool
checks all passed in the same pass.

## Boundary

This is disposable PostgreSQL/PostgREST evidence with synthetic member and row
ids. It does not apply a production migration or touch production data. It
covers the server-ordered RPC admission path, the direct-write trigger
boundary for existing rows and direct inserts, and the current public core's
lost-response exact retry plus upsert/delete round trip. The loopback gateway adapts only Supabase's public
path shape and synthetic sign-in/session responses; bearer authorization,
RLS, the RPC, receipts, triggers and row reads still run in real PostgREST
and PostgreSQL. The empty `invest-ai` calls read is fixture-shaped because
that unrelated assistant edge service is outside this row-sync proof. A
legacy direct DELETE that matches no row still cannot leave tombstone evidence
because PostgreSQL fires no row trigger for a zero-row DELETE; older
direct-only clients therefore remain compatibility clients, while the current
outbox client is the server-ordered path proven above. Browser,
physical-device, hosted-Supabase/GoTrue, deployment and release evidence
remain open.

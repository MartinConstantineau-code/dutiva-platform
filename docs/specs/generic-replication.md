# Generic row replication

**Status:** implemented_in_part durable contract (as of 2026-12-26). It
governs the member-owned row replication paths that name it; it is not yet a
universal replication layer for every product write.

Working contract for the first generic offline-first replication layer.
[ADR-0045](../adr/0045-local-first-storage-backend.md) is the current
local-first storage/sync decision record; the generic row-level conflict
contract originally amended on 2026-12-06 is historical implementation
provenance. It is not the [memory-specific patch and consent contract](memory-record.md),
whose server-ordered field merge is separately recorded. Reconcile their
scope explicitly before unifying the two implementations.

## In plain language

This contract explains how selected records can be changed offline and later sent to a service without treating retries as new actions. It is only partly implemented; it is not the rule for every record. See [keeping information in sync](../wiki/Sync.md).

## More technical details

## Shape

- The core owns a generic, ordered outbox for member-owned row writes:
  upsert or delete, product table, row key, full row payload and write
  time.
- A write is applied to the encrypted device store and queued in one
  database transaction. The network is never in the write path.
- Client-generated row UUIDs make creates stable. Every outbox operation
  also carries its own durable UUID, so re-sending the same admission after
  a lost response is idempotent.
- A sync pushes the outbox in order through the server's atomic admission
  RPC, then reconciles whole small collections against the server.
  Server-owned rows and verdicts are not replicated this way; they remain
  server-authoritative reads or explicit server operations.
- The server's admission order is the conflict order. Device clocks are
  never compared and caller-supplied `updated_at` or revision values are
  never authority. The server assigns `updated_at` and a monotonically
  increasing `sync_revision`; deletes carry tombstones in the same atomic
  admission. This is a total server order, not a claim about when the
  member acted while offline.
- Whole-collection reconcile is intentional for the first port: these are
  small member-owned collections, and correctness matters more than
  cursor bookkeeping. A change-feed cursor can be added later without
  changing the write path.

## Backend contract

Each product project owns its own tables; nothing crosses projects. A
replicated table needs:

- member-scoped RLS (`auth.uid() = user_id`),
- server-stamped `updated_at` and `sync_revision` on mutable rows,
- insert/update/delete policies for the owner during client cutover, with
  triggers replacing caller-supplied time/revision authority and keeping
  the row/tombstone pair atomic; direct inserts take the same member-row
  admission lock before speculative insertion, direct deletes join the same
  admission protocol before mutation, and tombstone retirement is rechecked
  after INSERT/UPDATE completion because PostgreSQL does not rerun a BEFORE
  INSERT trigger after an ON CONFLICT upsert waits behind a delete,
- a per-product sync-tombstone ledger keyed by `(user_id, table, row_id)`,
  member-readable for reconciliation; legacy cutover tombstone upserts may
  remain member paths, but server triggers own time/revision, keep identity
  immutable, turn late upserts into no-ops after the row is restored, and
  direct tombstone deletion stays closed,
- an atomic admission RPC that writes the row delete and tombstone (or the
  upsert and tombstone retirement) in one database transaction,
- transaction-scoped admission serialization for independent operations on
  the same member row after exact-retry reconciliation and before mutation,
- a durable per-member operation receipt keyed by `(user_id, operation_id)`;
  direct receipt writes are not member-writable.

The first Invest migration adds `invest_sync_tombstones` and `updated_at`
where the member-owned rows lack it. The server-order migration adds
`sync_revision`, `invest_sync_operations` and `invest_row_sync_write`.
No service key or provider secret is involved.

## First coverage

Start with Invest's simple member-owned rows whose writes are plain row
upserts or deletes and therefore fit the generic server admission
operation:

- `invest_watchlist`,
- `invest_recurring_contributions`,
- `invest_stress_scenarios`.

Then extend the registry to check-ups, goals, scan topics and alert
rules. Orders, order execution, answers and other verdict-producing
operations remain explicit server operations until their server
idempotency contracts are designed; offline they may draft but do not
recompute or write verdicts.

## Failure rules

- `Offline` and `Server` leave the operation pending and retry with the
  same row id and same operation id.
- `Rejected(code)` is a definitive server refusal. The operation stays
  visible in the store with its code for product UI treatment; the product
  shows it and the member can dismiss that stored refusal. It does not
  block independent later row operations.
- Schema-absent answers mean the backend is behind the client; they are
  server gaps, not member-change refusals.

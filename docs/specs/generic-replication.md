# Generic row replication

Working contract for the first generic offline-first replication layer.
This implements [ADR-0001](../adr/0001-native-platform.md)'s generic
row-level conflict contract as amended on 2026-12-06. It is not the
[memory-specific patch and consent contract](memory-record.md), whose
server-ordered field merge is separately recorded. Reconcile their scope
explicitly before unifying the two implementations.

## Shape

- The core owns a generic, ordered outbox for member-owned row writes:
  upsert or delete, product table, row key, full row payload and write
  time.
- A write is applied to the encrypted device store and queued in one
  database transaction. The network is never in the write path.
- Client-generated UUIDs make creates idempotent. Re-sending an upsert or
  delete is safe.
- A sync pushes the outbox in order, then reconciles whole small
  collections against the server. Server-owned rows and verdicts are not
  replicated this way; they remain server-authoritative reads or explicit
  server operations.
- Every replicated mutable row carries `updated_at`, written when the
  member changes it. Deletes carry tombstones. The newer timestamp wins;
  on a tie the server row wins, matching Wellness's `deviceSync.ts`.
- Whole-collection reconcile is intentional for the first port: these are
  small member-owned collections, and correctness matters more than
  cursor bookkeeping. A change-feed cursor can be added later without
  changing the write path.

## Backend contract

Each product project owns its own tables; nothing crosses projects. A
replicated table needs:

- member-scoped RLS (`auth.uid() = user_id`),
- `updated_at timestamptz` on mutable rows,
- insert/update/delete policies for the owner,
- a per-product sync-tombstone ledger keyed by `(user_id, table, row_id)`.

The first Invest migration adds `invest_sync_tombstones` and `updated_at`
where the member-owned rows lack it. No service key or provider secret is
involved.

## First coverage

Start with Invest's simple member-owned rows whose writes are already
plain row writes and therefore can be made idempotent without a new
server operation:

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
  same row id.
- `Rejected(code)` is a definitive server refusal. The operation stays
  visible in the store with its code for product UI treatment; the product
  shows it and the member can dismiss that stored refusal. It does not
  block independent later row operations.
- Schema-absent answers mean the backend is behind the client; they are
  server gaps, not member-change refusals.

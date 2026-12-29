# Sync: Ops

Gestion preserves document versions and checks shared edits against service records. The reference explains how retries and competing changes are handled. See [keeping information in sync](Sync.md).

## More technical details

## Contents

- [Ops document versions](#ops-document-versions)
- [Ops collaborative rows](#ops-collaborative-rows)
- [Ops capped collection reads](#ops-capped-collection-reads)

## Ops document versions

An Ops document version is immutable, and the server owns its number: the
insert trigger serializes concurrent writers, renumbers the new row when
needed, rewrites only the canonical storage path to that number, and files
it as current in the same transaction. The row id remains the retry
identity. When a duplicate-key answer comes back, the core reads the row by
id and organization; it accepts the retry only when every client-written
field matches, allowing exactly the server-owned `version_no` increase and
its matching canonical path. Anything else is `key_conflict`. This prevents
both a false refusal after a lost response and a false acceptance of an
altered row.

## Ops collaborative rows

Ops's mutable collaborative rows use server-authoritative compare-and-write
admission rather than direct upsert, PATCH or DELETE. The covered tables are
the CRM, comms, task, plan, workflow, approval, document-link, knowledge,
finance, governance and notification rows listed in migration
`0016_ops_row_sync.sql`; immutable `document_versions`, server-written
workflow runs, memberships, audit rows and Helm proposals are outside that
mutable-row RPC.

- **The server owns ordering.** Migration 0016 adds a server-assigned
  monotonic `sync_revision` to every covered row. A trigger numbers each
  admission; caller-supplied revisions are never authority. A document
  version's nested current-version pointer update and the server RPC's
  position-only plan-step reordering are server-owned and do not consume the
  row's client-mutation revision.
- **Writes compare what the device read.** `ops_row_sync_write` admits one
  insert, update or delete in one database transaction. It proves module
  write/delete authorization, locks the operation receipt and row, compares
  the base `sync_revision`, applies the existing lifecycle and provenance
  triggers, and returns the new server revision. A stale or missing base is
  `sync_conflict`; an insert into an existing or deleted key is
  `key_conflict`.
- **Direct mutation is closed.** Authenticated INSERT, UPDATE and DELETE
  privileges and the old broad member policies are removed on the covered
  tables. Reads are unchanged. Server-defined RPCs and the service role keep
  their write paths; `ops_move_plan_step` remains the narrow server path for
  plan ordering.
- **A lost response retries exactly.** Each deliberate local mutation mints
  a hidden operation UUID. The server stores a durable receipt atomically
  with the write and replays it only when the operation id and a SHA-256
  fingerprint of the exact table, row, organization, base revision, action
  and payload match. Reusing the id with different facts is `key_conflict`.
  Deletes write tombstones, so a later insert cannot silently resurrect the
  key as a new row.
- **Deferred facts remain durable.** A new row first carries placeholders
  for references or lifecycle facts that depend on rows admitted later in
  the same sync. The core keeps that mutation queued with the first phase's
  server revision until the deferred compare-write lands, so a crash or lost
  response retries each phase exactly. Plan activation is still one server
  transaction: when the deferred active status is admitted, the server's
  plan trigger derives the missing step tasks with it.
- **Server facts stay server-owned.** Revision, timestamps, creator,
  attribution, approval decision stamps, document version pointers, capital
  ledger totals, task provenance/recurrence lineage, plan activation time
  and assistant provenance are rejected or preserved by the admission RPC.
  Approvals admit only `status` and `note` after creation; notifications are
  never inserted through the shared path and their owner may update only
  `read_at` or clear the row.

Acceptance writes the returned server revision into the raw local row. A
conflicted local mutation remains visible with `sync_conflict` rather than
silently overwriting the server row. The next server read keeps the
authoritative row beside it as hidden device-local evidence (`_server_body`);
a conflicted deletion is visible again while its intent stays in
`_conflict_delete`. Neither key is row data: they are stripped from sync
payloads and exports. The app's bilingual row actions ask first, then either
adopt Dutiva's version or reapply this device's change as a new operation
over the revision last read. When the server no longer has the row, a kept
write is reinserted and a kept delete resolves to that deletion rather than
retrying forever; deleting a parent hides its cascade descendants on the
device (`_cascade_deleted`) instead of discarding their unsent changes. They
are not synced independently while the parent delete waits. Once the delete
is admitted, the server read that follows decides each child: cascade-removed
rows leave the device, while one the server moved out of the cascade comes
back with its unsent change. Hidden children also come back if the delete is
refused without a conflict, the server copy is chosen, or a new parent edit
abandons the delete.
Operation receipts and delete tombstones are durable server evidence; their
retention/purge window is an unresolved founder privacy and data-minimization
decision.

## Ops capped collection reads

Ops organization collections are replacement-cache reads in ascending id
keyset pages. PostgREST may cap one response below the requested page size, so
only an explicit empty page proves completion. The response itself must be an
array; malformed collection shape fails closed as `bad_response`. UUID keys
are validated for every page, and malformed or duplicated cursor evidence
fails closed rather than silently truncating the organization's local copy.

# Sync: Press

Communication checks that a shared record is still at the version a person edited before accepting the edit. It does not silently overwrite a newer shared record. See [keeping information in sync](Sync.md).

## More technical details

## Contents

- [Press mutable desk rows](#press-mutable-desk-rows)

## Press mutable desk rows

Press's mutable desk tables (`press_campaigns` through `press_assets`,
excluding the server-written review queue and desk runs) use optimistic
server-authoritative admission rather than silent whole-row overwrite:

- **The server owns the revision.** Every row receives a monotonically
  increasing `sync_revision`; caller-supplied revisions are never
  authority. A server patch also advances the revision, so a client cannot
  treat only other members' writes as relevant.
- **Writes compare the base they read.** `press_row_sync_write` takes the
  base `sync_revision` in the same transaction as the row write. A new row
  has no base; an update or delete must match the server's current
  revision. A mismatch is `sync_conflict` and writes nothing.
- **Direct mutation is closed.** Members may still read the tables and
  insert a genuinely new row, but direct member UPDATE/DELETE privileges
  are revoked. A merge upsert needs UPDATE, so an old client cannot bypass
  the compare-and-write rule by omitting the revision. Inserts alone cannot
  overwrite a different row because the primary key remains protected.
- **A lost response retries exactly.** Each local mutation mints a hidden
  operation UUID. The RPC locks that operation, writes the row and its
  durable receipt in one transaction, and replays the receipt only when the
  operation id and a SHA-256 fingerprint of its exact mutation facts match;
  reusing the id with different facts is `key_conflict`. The UUID is stripped
  before row storage; it is never row data.
- **The device keeps conflict evidence.** After acceptance, the core
  records the returned server revision with the row. A conflicted local
  version stays visible with `sync_conflict` rather than being silently
  discarded or overwriting the newer server row. On the next read, the
  authoritative server row is kept beside it in device-local metadata
  (`_server_body`); conflicted deletion intent is kept separately
  (`_conflict_delete`) because the visible row is restored while the
  conflict waits. Neither key is row data: both are stripped before a
  sync payload and before export.
- **Resolution is explicit.** `press_use_server_row` replaces the visible
  row with that read server copy, or removes it when the server no longer
  has the row. `press_keep_local_row` rebases the local mutation on the
  read server revision and mints a new operation UUID; when the original
  mutation was a delete, it is reapplied as a delete rather than as a
  field write. Syncing again is not represented as resolving the conflict.
- **Dependent rows cannot be half-deleted.** Deleting a media list queues
  only the list: the database cascades its member rows in the same
  transaction when the delete is admitted. The members stay visible again
  if the list delete conflicts and the member chooses Dutiva's version.

Ordinary uncapped desk collections are read in keyset pages ordered by id
because PostgREST can cap one response below the client's requested page size;
only an empty page ends the read. The response itself must be an array, and
malformed collection shape or malformed/duplicated key evidence fails closed
rather than replacing the desk with partial history. Live disposable PostgREST
evidence covers exact replay, revision advance, `sync_conflict`, preservation
of the newer server row, and complete reads past a lower server row cap.

The server-written pending review queue is filtered and newest-first rather
than an ordinary ascending-id collection. It is read in backward composite
`created_at`/`id` keyset pages until an empty page proves completion; malformed
shape or malformed/duplicated key evidence fails closed before partial pages
can replace the local review queue. The sweep's explicitly latest-few desk
runs remain deliberately bounded, but even those filtered collection responses
must be arrays and otherwise fail closed.

# Sync: Sentinel

Contrôle preserves the identity of formal risk decisions and checks shared changes against the service. Repeating the same request is not permission to create another decision. See [keeping information in sync](Sync.md).

## More technical details

## Contents

- [Sentinel risk accepts](#sentinel-risk-accepts)
- [Sentinel mutable estate rows](#sentinel-mutable-estate-rows)

## Sentinel risk accepts

A formal Sentinel risk accept is immutable once filed, so its locally
minted row id is also its exact operation identity. The core sends it to
`sentinel_admit_risk_accept`; the server checks owner/admin authority,
locks the operation, writes the risk accept, its finding dismissal and a
durable receipt in one transaction, and returns the existing receipt for
an exact retry. Reusing the id with different facts is `key_conflict`.
Receipt lookup happens before expiry or resolution checks, so a late
retry still learns that the original operation succeeded. During client
cutover a legacy direct insert remains admitted by the existing row
security, but an insert trigger writes the same receipt, letting an
updated client reconcile that row exactly.

## Sentinel mutable estate rows

Sentinel's mutable estate tables (assets, checks, watch items, attestations,
control states, finding triage, suggestion dismissal and memories) use the
same optimistic server-authoritative admission shape as Press:

- **The server owns the revision.** Every row receives a monotonically
  increasing `sync_revision`; caller-supplied revisions are never authority.
  Server-written verification, assessment, triage and resolution patches
  advance it too.
- **Writes compare the base they read.** `sentinel_row_sync_write` locks the
  operation and row in one database transaction. A new row has no base; an
  update or delete must match the server's current revision. A mismatch is
  `sync_conflict` and writes nothing.
- **Direct mutation is closed.** Members may read and insert genuinely new
  rows, but direct member UPDATE/DELETE privileges are revoked. A merge
  upsert needs UPDATE, so an old client cannot bypass the base comparison.
- **The estate guards still apply.** The durable receipt writer is private
  and security-definer, while the exposed RPC is a security-invoker wrapper.
  Before writing a row, the private writer marks the transaction as a member
  write; `sentinel_trusted` then remains false, so identifier, verification,
  probe-policy, triage, suggestion and assessment guards cannot be bypassed.
  Control states still require owner/admin authority, asset/check deletion
  requires an admin, attestations their maker or an admin, and memories their
  writer.
- **A lost response retries exactly.** Each local mutation mints a hidden
  operation UUID. The RPC writes the row and durable receipt atomically and
  replays that receipt only when the operation id and a SHA-256 fingerprint
  of its exact table, row, base revision, payload and delete flag match; a
  re-used id with different facts is `key_conflict`. The operation id is
  never row data.
- **The device keeps conflict evidence.** Acceptance writes the returned
  server revision into the raw local row. A conflict stays visible with
  `sync_conflict` rather than silently overwriting the server row. The next
  server read keeps the authoritative row beside the local copy as hidden,
  device-local evidence. The member then chooses explicitly: use the server
  copy (which may remove a row the server no longer has) or try this device's
  change again as a new operation over the revision last read. A conflicted
  delete is reapplied as a delete. The hidden evidence never becomes row
  data, is not part of a legacy operation identity, and is stripped from
  exports.

Disposable PostgreSQL evidence covers exact replay, revision advancement,
stale-base conflict, guard preservation, role-specific deletion and memory
ownership; live disposable PostgREST evidence covers the same RPC path a
client uses.

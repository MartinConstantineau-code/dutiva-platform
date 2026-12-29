# Library synchronization alternatives evaluation

**Status:** draft reviewed evaluation (2026-12-27); it rejects dropping the
`DLS1` extraction for a generic sync library now, but does not reject every
reusable component inside a future endpoint implementation.
**Protocol:** [`DLS1`](../specs/library-sync-protocol.md)
**Pilot plan:** [Library pilot preparation](../plans/library-pilot.md)

The mission rule is to evaluate established synchronization libraries and
protocols before developing a custom solution. `DLS1` is not a new greenfield
sync model: it is the backend-neutral extraction of behavior already
implemented and tested in Library's disposable PostgreSQL/edge reference.
This evaluation asks whether an existing library can replace that endpoint
contract without weakening exact retry, compare-write admission, object
upload sessions, lifecycle evidence or ciphertext boundaries.

## Requirements used as the fit test

A replacement must provide or composably preserve:

1. durable exact-retry operation receipts and altered-payload conflicts;
2. compare-write admission with one server ordering authority and monotonic
   revisions;
3. truthful mixed item/collection paging and forward-sync tombstones;
4. committed upload manifests, exact object-size evidence, dedupe,
   recompaction generations and signed object capabilities;
5. durable object deletion, retention, rewrite drain and account-erasure
   completion evidence;
6. ciphertext-only content transport with explicit metadata minimization;
7. portable/self-hostable deployment without managed-database lock-in.

## Evaluated alternatives

| Alternative | Established behavior relevant to Library | Fit verdict |
|---|---|---|
| [CouchDB/PouchDB replication](https://docs.couchdb.org/en/stable/replication/protocol.html) | Mature document replication, revision trees, immediate revision conflicts and deterministic conflict winner/leaf conflict replication. | **Does not fit as the endpoint protocol.** Its distributed revision/conflict model is not one monotonic server admission order with durable exact-operation receipts. It also supplies no committed object-manifest, chunk dedupe, recompaction, signed object capability or lifecycle state machine. Some compare-write ideas are conceptually similar, but adopting it would change conflict semantics rather than extract Library's proven contract. |
| [Automerge sync](https://automerge.org/automerge/automerge/sync/index.html) | Mature CRDT document merge and stateful peer synchronization; two replicas can merge concurrent edits. | **Does not fit the required authority model.** CRDT merging avoids central conflict authority, while `DLS1` explicitly makes endpoint admission order the sync authority and requires durable conflict receipts. Automerge also does not supply object upload sessions, quota accounting, rewrite cancellation, deletion evidence or erasure orchestration. It remains a possible future collaborative-content technology, not the ordering endpoint. |
| [Electric Postgres sync](https://electric.ax/sync/postgres-sync) | Syncs Postgres row subsets (“shapes”) to local apps over a read-path shape log; self-hostable service architecture. | **Useful reference, not a replacement.** Electric's own [write guide](https://electric.ax/docs/sync/guides/writes.md) says it does read-path sync and does not provide write-path sync. Library's critical risk is exactly write admission, exact retry, object references and lifecycle transactions, so Electric cannot be the endpoint. It may inform future read fanout design, but adopting it would still leave the hard protocol unimplemented. |
| [PowerSync](https://docs.powersync.com/handling-writes/write-path/overview) | Local SQLite plus ordered upload queue; self-hosted sync service replicating source-database rows to clients. | **Reusable architecture reference, not a replacement.** PowerSync explicitly sends writes to the application's own write endpoint, which remains responsible for authentication, authorization and business logic. Its self-hosted service also introduces a separate bucket-storage database. The hard Library endpoint still has to be implemented, including object sessions and lifecycle evidence. It may be worth comparing client queue ergonomics later, but it does not remove the custom protocol core. |
| [Zero mutators](https://zero.rocicorp.dev/docs/mutators) | Client/server mutators, server push endpoint, Postgres transactions and logical replication to clients; closest conceptual match among the reviewed frameworks. | **Potentially useful implementation reference, but not a drop-in endpoint.** Zero supplies a framework around mutations and row replication, not Library's stable `DLS1` transport, object upload/recompaction state machines, signed object capabilities, provider lifecycle or erasure receipt behavior. Adopting it would be a large TypeScript/Postgres framework commitment and would still require most endpoint rules. Re-evaluate it if the first portable endpoint is implemented in TypeScript; do not adopt it before a focused spike proves those semantics can be preserved. |
| [Litestream](https://litestream.io/how-it-works/) and SQLite/WAL/file replication tools | Streaming SQLite WAL replication for disaster recovery/backup. | **Explicitly unfit for interactive sync.** It replicates database storage state to a replica destination; it is not multi-device compare-write synchronization and does not solve conflicts, receipts or object references. It also conflicts with Dutiva's rule not to synchronize live SQLite database files/WAL sidecars as product sync. Backup/export uses `DLB1` instead. |
| Generic object/file synchronization such as rclone-style mirroring | Useful file transfer and object-provider tooling. | **Not a synchronization endpoint.** Object storage can hold immutable ciphertext artifacts, but cannot provide transactional admission, exact retry, monotonic revisions, conflict receipts, tombstones, quota reservations or reference replacement. Library's existing mutable own-S3 mirror is not backup or full sync. |

## Verdict

No evaluated existing library can replace the `DLS1` endpoint contract without
either changing Library's conflict/order semantics or leaving the highest-risk
write/object lifecycle behavior unimplemented. The lowest-risk path is
therefore to extract and conformance-test the existing PostgreSQL/edge
semantics, then implement the smallest portable endpoint that preserves them.

This is not a justification for unnecessary custom infrastructure. The
portable endpoint should reuse boring, battle-tested primitives where they
fit:

- PostgreSQL transactions, unique constraints, sequences and row/advisory
  locks for atomic admission and receipts;
- ordinary HTTPS JSON transport and signed object-store capabilities;
- existing SQL/Deno reference tests as the conformance baseline;
- provider-neutral object storage only for immutable ciphertext objects.

PowerSync, Electric and especially Zero remain useful design references for
client queue ergonomics, read fanout and mutation endpoint structure. They
should be revisited only through focused spikes if they can reduce endpoint
code without weakening any `DLS1` conformance case.

## Evidence limits

This is a protocol-fit evaluation based on the linked official documentation,
not a production benchmark or security review of those projects. It does not
measure performance, operational cost, maturity of current releases or hosted
pricing. Those questions matter only if a later focused spike shows protocol
fit.

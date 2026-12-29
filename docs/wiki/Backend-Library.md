# Backend: Library

**Decision frame:** [ADR-0055](../adr/0055-library.md) is the current Library decision record. References below to archived ADR-0028/ADR-0029 describe historical implementation provenance or exact legacy format behavior, not independent current decision truth.

Archive’s server-side code is designed to work with encrypted information. This page describes local source and its safeguards, not a live hosted service. See [Archive](Library-App.md) for current availability and recovery limits.

## More technical details

## Contents

- [Library's local hosted ciphertext path](#librarys-local-hosted-ciphertext-path)

## Library's local hosted ciphertext path

Library's hosted `synced` backend is local source only. `library-sync`
registers ciphertext-labelled device ids exactly once, renames or revokes
those registrations through exact-retry device operations, stores wrapped
recovery-code envelopes once per `opId`, admits sealed item/collection writes
once per `opId`, exposes a server-revision feed, exports ciphertext rows plus
ciphertext-only account metadata, and requires an active registered `deviceId`
for those member actions. Revocation stops that current registration's active
access and remains visible in inventory/export, but it does not erase local
files, revoke the Supabase Auth session or change the shared library key; it is
not key-compromise remediation. A revoked id can never be registered again. The
core reconciles authoritative inventory after an active-device rejection,
retires only that local registration triplet, and lets the member finish setup
as a fresh client-generated replacement id under the unchanged key. Registration
treats authenticated revoked inventory before or after its network write as a
replacement boundary, never as evidence that the revoked id recovered; that is
continuity, not key rotation. `library-storage` requires the
same device identity before opening resumable chunk manifests, signing
per-chunk PUT/GET/DELETE object operations, exporting bounded chunk-object
pages, verifying landed sizes or committing deletion. Account erasure is the
one exception: with a verified member session it needs no device identity,
because the leave path must remain available when that device is missing,
revoked, incompatible or unable to open the library key. Neither endpoint receives
plaintext titles, file names, notes, search text, thumbnails, unwrapped
library keys, recovery codes or pairing keys. Registration is
inventory/enforcement, not the ADR-0028 invitation/check-code key transfer.
The committed Auth template sends one bilingual copied sign-in code rather
than a browser-only magic link, so the same activation path works in the web
app and future native shells; the compiled client verifies that code through
Supabase Auth before registration.

Before `library-storage` signs a chunk PUT, `shelf_mark_chunk_sign` records
database-side issuance evidence under the per-user lifecycle lock. The signed
URL is still non-revocable for up to 900 seconds, so deletion rows derived from
that chunk carry a `not_before` boundary 16 minutes after the latest recorded
signing (the extra minute is clock/transport skew margin). This applies to
ordinary chunk deletion, expired-upload cleanup and erasure; deletion workers
cannot claim a row early. Without that boundary, an in-flight PUT could recreate
an orphaned ciphertext object after it was deleted.

Hosted item object cleanup is exact per item rather than inferred from the
user-wide outbox. Replacement admission captures, in the same transaction that
installs the new item record, exactly which prior opaque chunk references are
not carried into the replacement. Tombstone preparation likewise captures a
tombstoned item's mutable references before deleting them. Both paths write
service-only `shelf_item_object_cleanup`; a live item's preparation uses only
pre-captured replacement rows and never captures its current content. Cleanup
rows stay pending behind a live item reference or a still-useful upload, object
DELETE completion marks the matching rows complete, and `delete_item_chunks`
returns the exact `itemRemaining` count beside its batch/backlog counts. A
confirmed DELETE can retire references belonging only to tombstoned items;
live references still block ledger deletion. Completed capture rows are history
rather than permanent suppression: when the item returns with the same
plaintext chunk and is tombstoned again, capture reopens, and a stale exact
retry of the prior finish cannot complete that new evidence just because
deterministic object-key reuse makes the key match. The core's serialized
metadata pass retries replacement/tombstone cleanup until that per-item count
reaches zero, then records local `object_cleanup_done` evidence. First item
admission cannot replace server-side references and starts complete; updates
and tombstones can. Tombstone completion also drops the consumed upload session
so a later return to synced storage must open a fresh manifest instead of
reusing one whose objects may be gone. Live-item completion keeps that upload
evidence because it still proves possession of the current objects. Before
calling the mutation-shaped cleanup endpoint for live rows pulled from another
device, the client reads bounded batched `cleanup_status` evidence (at most 200
items); an ordinary first admission with zero pending rows is marked complete
without spending one object-cleanup call per item.

Library account-data erasure is exact-retry by operation id: the database first
queues the union of ledgered chunks and chunks expected by upload manifests in
the durable deletion outbox and atomically removes the member's product rows.
The union is required because a signed PUT may have landed while its completion
response was lost. `library-storage` confirms due object DELETEs and cancelled
rewrite-generation cleanup, then returns an honest `202`/`objects_pending`
result while rows remain; it finishes the minimal erasure receipt only when the
object outbox and rewrite cleanup rows are empty. At that point the finish RPC
deletes the Supabase Auth user and marks the minimal receipt finished in one
database transaction; injected failure leaves both sides unfinished for retry.
The random operation id is then the bearer retry credential after the session
is gone: it can only finish or acknowledge the globally unique receipt it
names, a different signed-in member is forbidden, and it widens to no other
storage action. The finished receipt still blocks same-identity
re-provisioning even though the Auth user is gone. The native client's
self-serve flow treats only pre-commit refusal or uncertain network effect as
forget-nothing: once the server commits or accepts erasure it wipes and
fresh-key rekeys the device vault, persists that fresh key through the
platform key store, and deletes the external sealed chunk files, reporting
server- or device-incomplete cleanup without telling the person to erase a
second time. Retention/purge of that minimal erasure receipt remains the
separate unresolved decision.

Hosted recompaction is a server-admitted object-generation protocol, not an
overwrite. `sign_rewrite` requires a smaller declared ciphertext size and a
live item reference, then signs a rewrite-specific
`owner/<user id>/chunks/<chunk id>/rewrite/<operation id>` PUT. `complete_rewrite`
HEAD-verifies exact landed size before the database atomically switches the
chunk ledger key/size and queues only the superseded object. The object outbox
is keyed by object key rather than chunk id because several superseded
generations can exist for one logical chunk; only the current generation may
carry ledger deletion. Ordinary uploads deduplicate an already-hosted chunk id
across compression generations instead of overwriting it. Item metadata
admission likewise treats the keyed chunk id, not one generation's sealed byte
length, as chunk identity; migration
`20261217110000_library_item_chunk_generations.sql` corrected that boundary
after the defect was reproduced. Its deletion refusal is also
generation-specific: migration `20261219010000_library_generation_deletion.sql`
aligned admission with the storage path so a superseded generation's pending
cleanup cannot block the live rewrite generation, while deletion of the current
generation still refuses as `chunk_deleting`. Different-sized
first uploads cannot race the canonical object across open upload manifests;
same-length concurrent first uploads may share it because the plaintext chunk id
and accounting length agree. Obsolete canonical duplicates left by an upload
that raced a rewrite are object-only cleanup, never logical chunk deletion.
First-upload admission also reserves quota before a signed PUT exists. Under the
per-member database lock, an unledgered chunk declared in any still-open upload
reserves its sealed bytes once per plaintext chunk id; declaration and the final
pre-signing RPC fail with `quota_exceeded` when ledgered bytes plus those
reservations exceed the fixed decimal 5 GB allowance. Already-ledgered chunks
reserve nothing because hosted deduplication adds no bytes. A completing chunk
moves exactly from reservation into ledgered usage, exact retry of an already
admitted declaration inserts nothing, and committed or aborted uploads no longer
reserve unfinished bytes. Expired uploads that still have state `open` remain a
conservative reservation until the lifecycle worker aborts them; that can delay
reuse, never permit excess synced storage. RLS also lets the member read their
own `shelf_accounts.allowance_bytes` and server-maintained `shelf_usage` row;
the core uses that read only for current quota presentation and never as upload
authorization. That usage row separately measures `metadata_bytes`: the exact
sealed item/collection record ciphertext currently stored, backfilled for
pre-existing rows and maintained by row insert/update/delete triggers. The
measurement is physical stored ciphertext, so retained tombstone rows count
until erasure removes them. It is reported in the member export and usage read
but is not added to `stored_bytes`, does not consume the fixed allowance, and
does not decide the open product policy question about metadata charging.
The core client writes a hosted rewrite operation id and exact replacement
ciphertext into its encrypted vault before first network use. It creates a
rewrite only after a clean admitted item gives the server a live reference,
serializes it with hosted object/metadata sync, exact-retries the same
sign/PUT/complete operation after uncertainty, rotates only after definitive
terminal server evidence, and blocks object-upload declarations for that chunk
while the rewrite is pending. The app's byte carrier writes the replacement
file before reporting it kept; a missing file can be repaired from the durable
vault row during that retry.

`library-sweep` is the local internal lifecycle worker, not a member endpoint.
It is secret-authenticated, prepares bounded expired-open-upload, expired
committed-but-unadmitted-upload and 30-day Recently-deleted work, protects
chunks still used by items or open/still-useful committed uploads, refuses to
let new upload batches depend on chunks already entering deletion, drains
leased deletion rows through signed DELETEs, deletes drained cancelled rewrite
generations, and finishes pending erasure receipts. Item sync admission treats
the manifest's existing 24-hour `expires_at` as the end of its admission
validity; an applied upsert marks the exact manifest `item_admitted_at` in the
same transaction. An expired committed manifest without that evidence is marked
`orphan_cleaned_at` only after the per-account admission serialization point,
then its unreferenced objects enter the durable deletion outbox. This reuses
the existing upload-session expiry; it does not create a separate retention
policy. Migration
`20261217090000_library_sweep_schedule.sql`
installs a private pg_cron/pg_net caller scheduled every five minutes when the
extensions are available; it reads only Vault names `library-sweep-url` and
`library-sweep-secret`, fails closed without a request when they are missing
or malformed, and treats a queued request id only as queue evidence. Deployed
scheduling and production execution evidence remain open.

Loopback browser origins are never implicit production CORS origins; exact
additional origins come from `LIBRARY_WEB_ORIGINS`. Chunks use the keyed
ADR-0029 object path `owner/<user id>/chunks/<chunk id>` for first upload and
its rewrite-specific `.../rewrite/<operation id>` descendants for admitted
recompaction generations. Plaintext HTTP object endpoints are
accepted only for loopback disposable validation; production-shaped
configuration must be canonical HTTPS. `tool/backend_checks_local.sh
library-supabase` is the authoritative local end-to-end drill: `supabase
start`/`db reset`, real GoTrue sign-in, a pinned VersityGW S3-compatible
container for the app-level drill, two registered device identities, an
exact-retry wrapped recovery-envelope write, an interrupted/resumed ciphertext
upload, second-device download, exact shelf@2 decryption, ciphertext export and
row/object erasure. The real-core hosted-object client drill uses the
repository's disposable SigV4-validating flat object server instead, because
filesystem-backed emulation cannot represent both an object key and a second
object key beneath that key's textual prefix; S3/B2 object namespaces are flat.
It is not Supabase Storage, B2, edge-runtime deployment or production evidence.
`tool/backend_checks_local.sh library-conformance` additionally runs the
initial endpoint-neutral 26-case `DLS1` conformance subset against disposable
reference-local (24 pass/2 profile skips) and portable-local (26 pass)
profiles, writing JSON reports beneath `/tmp`. It is local protocol evidence
only; most adverse cases and real provider evidence remain open.

The portable PostgreSQL adapter now binds the accepted `DLP1` profile: an
operator bootstrap pairing or an active-device pairing is claimed by a new
device, which generates its own credential and sends only its hash. Credentials
are member/device-bound, expire after 180 days, rotate through exact-retry
operations, and revoke atomically with the device row. This is endpoint access
only; the Library key still moves only through the separate recovery or device
transfer ceremony.

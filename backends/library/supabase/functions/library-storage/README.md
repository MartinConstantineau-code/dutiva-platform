# `library-storage`

Library's ciphertext object-session edge function. This source is local-only: there is no Supabase
project, Backblaze B2 bucket, deployment or client integration yet.

The member never receives an object-store key. The reference function verifies the member JWT,
uses service-role database RPCs for ledger writes, and returns a short-lived SigV4 presigned URL
for one opaque chunk object. A portable backend binding may additionally resolve the bearer
credential to one device, in which case an object operation naming another device is
`device_credential_mismatch`. Chunks travel directly between the device and the S3-compatible store.

## Configuration

Required secrets/environment:

- `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`
- `LIBRARY_S3_ENDPOINT` — exactly `https://s3.ca-east-006.backblazeb2.com` for a non-loopback
  hosted store, or loopback HTTP only for a disposable local store; no userinfo, path, query or
  fragment. In the operator-controlled portable adapter only,
  `LIBRARY_S3_ALLOW_CONFIGURED_HTTPS_ENDPOINT=1` explicitly permits another configured HTTPS
  endpoint; request input cannot alter it.
- `LIBRARY_S3_BUCKET`
- `LIBRARY_S3_REGION` — exactly `ca-east-006` for the hosted reference profile. The portable
  opt-in accepts an operator-configured lowercase alphanumeric/hyphen SigV4 signing region.
- `LIBRARY_S3_ACCESS_KEY_ID`
- `LIBRARY_S3_SECRET_ACCESS_KEY`

No real value belongs in the repository.

## Actions

All requests are POSTed JSON objects with `action`. Answers are JSON. Successful answers have
`ok: true`; refusals have `ok: false` and a stable snake-case `error`.

### `open_upload`

Body: `opId`, `itemId`, `expectedChunks`, `totalSealedBytes`.

Opens a `shelf@2` resumable upload session. The same operation id with the same shape returns the
same manifest; the same id with a different shape is `operation_conflict`. Chunk ids are not carried
here, so even a worst-case large import does not need one huge request.

### `add_chunks`

Body: `manifestId`, `chunks`, where each entry is
`{ "chunkId": "<64 lowercase hex>", "sealedBytes": 43..262186 }` and at most 512 entries are in one
batch.

Adds chunk declarations transactionally. Replaying identical entries is idempotent; a repeated chunk
id with a different byte count is `operation_conflict`. While another open first upload is already
holding the same chunk id at a different byte count, the batch is `chunk_upload_in_progress`:
same-length concurrent first uploads may share the canonical object because the plaintext chunk id
and accounting length agree, but a different compression generation must wait for ledgered dedupe
rather than overwrite that object with uncertain size accounting.

### `sign_upload`

Body: `manifestId`, `chunkId`.

Returns `alreadyPresent: true` when the chunk id is already ledgered, regardless of which valid
recompression generation produced the device's sealed copy; the server never overwrites that object
through an ordinary upload. Otherwise the database first records signing evidence and the function
re-checks the ledger for a completion that won the race before returning a presigned PUT URL valid
for 900 seconds. A racing ledgered generation receives the same dedupe success without a PUT
capability. That evidence delays later object deletion until the non-revocable signed PUT can no
longer land.

### `complete_chunk`

Body: `manifestId`, `chunkId`.

When the chunk is not already ledgered, HEADs the canonical object through a server-side signed URL
and ledgers it only when the landed `content-length` exactly equals the declared sealed size.
Missing or wrong-sized objects are `upload_incomplete`; database quota refusal is `quota_exceeded`.
When any valid generation is already ledgered, completion is successful deduplication without a
canonical-object HEAD; the database completion path can instead queue an obsolete canonical duplicate
for object-only cleanup.

### `commit_upload`

Body: `manifestId`.

Atomically verifies that every declared chunk id is ledgered, that the declared byte sum is the
manifest total, and then marks the upload committed. A chunk already hosted in another recompression
generation is successful deduplication, not an overwrite. Retry after a successful commit is
idempotent. Missing or wrong-total chunks are `upload_incomplete`.

### `sign_rewrite`

Body: `opId`, `chunkId`, `sealedBytes`.

Starts an exact-once hosted recompaction write for a live-referenced chunk. The declared rewritten
size must be smaller than the ledgered size. The database creates one signing operation per chunk
and returns a rewrite-specific object key,
`owner/<user id>/chunks/<chunk id>/rewrite/<operation id>`; the function signs a 900-second PUT for
that key. Versioned keys avoid overwriting the currently readable object while signed PUTs are still
outstanding.

### `complete_rewrite`

Body: `opId`, `chunkId`.

Reads the durable rewrite operation, HEADs its rewrite-specific object, and completes only when the
landed size exactly equals the declared size. Completion atomically switches the ledger object key
and size, deducts the byte delta through the existing usage trigger, and queues only the superseded
object for deletion after signed-URL drainage. Missing or wrong-sized object evidence cancels the
rewrite without changing accounting; cancelled rewrite objects are deleted through the same lifecycle
boundary after their 16-minute drain. Exact completion retry uses the durable completed receipt.

### `sign_download`

Body: `chunkId`.

Returns a presigned GET URL valid for 900 seconds when the caller's ledger contains the chunk. A
chunk with pending deletion evidence is `chunk_deleting`.

### `export_chunks`

Body: optional `afterChunkId` (default `null`) and optional `limit` (default `128`, maximum
`256`), plus the active `deviceId` required of non-erasure actions.

Returns ledgered ciphertext chunks in ascending chunk-id order. Each row carries only the opaque
chunk id, exact sealed byte count and a presigned GET URL valid for 900 seconds. `cursor` is the
last returned chunk id, or the incoming cursor when the page is empty. `complete` is false when
another chunk remains beyond the page; an empty page is complete because there is no later key to
continue from. Malformed input or malformed/noncanonical ledger object-key state fails closed
rather than signing exportable content.

### `cleanup_status`

Body: `itemIds`, one to 200 distinct item UUIDs.

Returns exact service-side `itemRemaining` cleanup evidence for each requested item without
preparing or deleting objects. Hosted clients batch this read for live items pulled from another
device so an ordinary first admission does not cost one mutation-shaped cleanup call per item.

### `erase_account`

Body: `operationId`.

The first call requires only a verified member JWT: this is the leave path and must remain available when the device is missing, revoked, incompatible or unable to open the library key. The database moves
the union of ledgered and upload-expected ciphertext objects into the durable deletion outbox and
removes the member's product rows in one transaction. The function verifies every claimed row as
that member/chunk's canonical or rewrite object key before mutation, confirms due signed object
DELETEs and rewrite-generation cleanup, and answers honest retryable `202`/`objects_pending` while
external object evidence remains. Once those rows are empty, `shelf_finish_account_erasure` deletes
the Supabase Auth user and marks the minimal erasure receipt `finished` in one database transaction.

The random operation id is the exact-retry credential after that Auth deletion: an unauthenticated
retry can only finish or acknowledge the receipt it names, a different signed-in member is
`forbidden`, and without a receipt the endpoint still requires a verified member session. Operation
ids are unique across erasure receipts. Finishing erasure does not purge the minimal receipt; its
retention/purge period remains a separate founder decision.

### `delete_item_chunks`

Body: `itemId`.

For a tombstoned item, the function first captures and removes the item's references; for a live
item it uses only replacement references already captured by sync admission and never captures the
item's current content. It writes durable deletion outbox rows, claims a bounded batch of at most 16
objects, verifies every claimed row as that member/chunk's canonical or rewrite object key before
mutation, issues signed DELETEs, and removes chunk ledger rows only after object deletion succeeds
or the object is already absent. `remaining` is the user-wide pending count and `itemRemaining` the
exact per-item count; a client with pending evidence must repeat the action until the per-item count
is zero. External failure is retryable `deletion_incomplete`; malformed deletion evidence fails
closed as `storage_read_failed`; usage remains counted until confirmed removal.

## Refusal codes

- `bad_json` (400), `invalid_request` (400), `method_not_allowed` (405), `too_large` (413)
- `not_signed_in` (401), `account_required` (403), `forbidden` (403),
  `device_not_registered` (403)
- `manifest_not_found` (404), `item_not_found` (404), `chunk_not_found` (404),
  `rewrite_not_found` (404), `erasure_not_found` (404)
- `invalid_manifest` (400), `invalid_chunk_batch` (400), `invalid_deletion_claim` (400),
  `invalid_cleanup_status` (400), `invalid_export` (400), `invalid_erasure` (400),
  `invalid_rewrite` (400)
- `operation_conflict` (409), `manifest_not_open` (409), `manifest_expired` (409),
  `manifest_overflow` (409)
- `unexpected_chunk` (409), `upload_incomplete` (409), `quota_exceeded` (409), `chunk_deleting`
  (409), `chunk_size_conflict` (409), `item_not_tombstoned` (409), `deletion_lease_mismatch` (409),
  `chunk_referenced` (409), `chunk_upload_in_progress` (409), `rewrite_not_referenced` (409),
  `rewrite_in_progress` (409),
  `rewrite_cancelled` (409), `rewrite_expired` (409), `rewrite_size_conflict` (409),
  `rewrite_incomplete` (409)
- `rate_limited` (429)
- `server_misconfigured` (500), `storage_unavailable` (503), `storage_write_failed` (503),
  `deletion_incomplete` (503), `erasure_incomplete` (503), `storage_read_failed` (503)

## Upload allowance admission

The fixed decimal 5 GB allowance is enforced before object upload as well as at ledger completion.
`add_chunks` inserts a batch transactionally, then reserves every unledgered declared chunk in the
member's open uploads once per plaintext chunk id. `sign_upload` re-checks the same total immediately
before marking signed-PUT evidence. If ledgered bytes plus reservations exceed the allowance, both
paths fail with `quota_exceeded` and no signed URL is issued. Already-ledgered chunks add no
reservation, so hosted deduplication remains available at a full allowance. Reservations are
conservative while an upload remains `open` (including an expired row awaiting lifecycle abort),
move into usage when completion ledgering succeeds, and end when the upload is committed or aborted.

## Fixed hourly abuse ceilings

Per member: 60 open uploads, 600 chunk batches, 5,000 upload signatures, 5,000 completions, 5,000
rewrite signatures, 5,000 rewrite completions, 120 commits, 10,000 download signatures, 120
deletion actions, 600 batched cleanup-status reads, 600 object-export pages and 12 erasure actions
per hour. These are abuse ceilings, not product plan limits; stored bytes remain governed by the
fixed 5 GB allowance.

## Deliberate boundaries

- No plaintext item metadata ever enters this function.
- No cross-member object key exists; objects are either canonical
  `owner/<user id>/chunks/<chunk id>` or that member/chunk's rewrite-specific
  `.../rewrite/<operation id>` generation. Once a rewrite generation is ledgered, obsolete
  canonical first-upload duplicates are object-only cleanup and never logical chunk deletion.
- Local expired-upload/incomplete-object cleanup, rewrite-generation cleanup and erasure object
  orchestration exist through the deletion outbox and `library-sweep`. Hosted client recompaction
  orchestration, production lifecycle rules/scheduler deployment, Canada-region evidence and real
  B2 integration remain open release work.
- A successful local mock or synthetic loopback object is not production B2 evidence.

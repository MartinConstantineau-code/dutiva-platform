# `library-storage`

Library's ciphertext object-session edge function. This source is local-only: there is no Supabase
project, Backblaze B2 bucket, deployment or client integration yet.

The member never receives an object-store key. The function verifies the member JWT, uses
service-role database RPCs for ledger writes, and returns a short-lived SigV4 presigned URL for one
opaque chunk object. Chunks travel directly between the device and the S3-compatible store.

## Configuration

Required secrets/environment:

- `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`
- `LIBRARY_S3_ENDPOINT` — canonical HTTPS origin, or loopback HTTP only for a disposable local
  store; no userinfo, path, query or fragment
- `LIBRARY_S3_BUCKET`
- `LIBRARY_S3_REGION`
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
id with a different byte count is `operation_conflict`.

### `sign_upload`

Body: `manifestId`, `chunkId`.

Returns `alreadyPresent: true` when the exact chunk is already ledgered. Otherwise the database
first records signing evidence, then the function returns a presigned PUT URL valid for 900
seconds. That evidence delays later object deletion until the non-revocable signed PUT can no
longer land. A different ledgered size for the same chunk id is `chunk_size_conflict`; hosted
recompaction is deliberately not implemented by this slice.

### `complete_chunk`

Body: `manifestId`, `chunkId`.

HEADs the object through a server-side signed URL and ledgers it only when the landed
`content-length` exactly equals the declared sealed size. Missing or wrong-sized objects are
`upload_incomplete`; database quota refusal is `quota_exceeded`.

### `commit_upload`

Body: `manifestId`.

Atomically verifies that every declared chunk is ledgered at exact size, that their byte sum is the
manifest total, and then marks the upload committed. Retry after a successful commit is idempotent.
Missing, wrong-sized or wrong-total chunks are `upload_incomplete`.

### `sign_download`

Body: `chunkId`.

Returns a presigned GET URL valid for 900 seconds when the caller's ledger contains the chunk. A
chunk with pending deletion evidence is `chunk_deleting`.

### `delete_item_chunks`

Body: `itemId`.

The item must already be tombstoned in the sync ledger. The function writes durable deletion outbox
rows, removes the item's references, claims a bounded batch of at most 16 objects, issues signed
DELETEs, and removes chunk ledger rows only after object deletion succeeds or the object is already
absent. `remaining` is the truthful pending count; a client erasing an item with more chunks must
repeat the action until it is zero. External failure is retryable `deletion_incomplete`; usage
remains counted until confirmed removal.

## Refusal codes

- `bad_json` (400), `invalid_request` (400), `method_not_allowed` (405), `too_large` (413)
- `not_signed_in` (401), `account_required` (403)
- `manifest_not_found` (404), `item_not_found` (404), `chunk_not_found` (404)
- `invalid_manifest` (400), `invalid_chunk_batch` (400), `invalid_deletion_claim` (400)
- `operation_conflict` (409), `manifest_not_open` (409), `manifest_expired` (409),
  `manifest_overflow` (409)
- `unexpected_chunk` (409), `upload_incomplete` (409), `quota_exceeded` (409), `chunk_deleting`
  (409), `chunk_size_conflict` (409), `item_not_tombstoned` (409), `deletion_lease_mismatch` (409),
  `chunk_referenced` (409)
- `rate_limited` (429)
- `server_misconfigured` (500), `storage_unavailable` (503), `storage_write_failed` (503),
  `deletion_incomplete` (503)

## Fixed hourly abuse ceilings

Per member: 60 open uploads, 600 chunk batches, 5,000 upload signatures, 5,000 completions, 120
commits, 10,000 download signatures and 120 deletion actions per hour. These are abuse ceilings, not
product plan limits; stored bytes remain governed by the fixed 5 GB allowance.

## Deliberate boundaries

- No plaintext item metadata ever enters this function.
- No cross-member object key exists; objects remain `owner/<user id>/chunks/<chunk id>`.
- Local expired-upload/incomplete-object cleanup and erasure object orchestration exist through
  the deletion outbox and `library-sweep`. Hosted recompaction/overwrite semantics, production
  lifecycle rules/scheduler deployment, Canada-region evidence and real B2 integration remain open
  release work.
- A successful local mock or synthetic loopback object is not production B2 evidence.

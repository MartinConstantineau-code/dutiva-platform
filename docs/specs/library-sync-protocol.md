# Spec: Library synchronization protocol `DLS1`

**Status:** proposed backend-neutral protocol extraction (2026-12-27); no
production endpoint, client migration or interactive-sync authorization.
**Decision record:** [ADR-0045](../adr/0045-local-first-storage-backend.md)
**Pilot plan:** [Library pilot preparation](../plans/library-pilot.md)
**Reference implementation:** [Library backend](../../backends/library/README.md)
**Related format:** [Library object-only backup format `DLB1`](library-backup-format.md)

`DLS1` is the portable ciphertext synchronization protocol extracted from
Library's disposable Supabase/PostgreSQL reference implementation. It separates
the protocol contract from Supabase Auth, PostgREST, service-role edge
functions, project refs, pg_cron/pg_net and edge-function paths. Those are one
compatibility adapter, not the architecture.

This document does not choose the first endpoint ownership, identity/pairing or
object-provider profile. It defines the ordering, exact-retry, ciphertext
transport, upload-session, object-lifecycle and refusal semantics an endpoint
must implement before the Library client may treat it as interactive
multi-device sync.

Object storage alone does not implement `DLS1`. It stores immutable ciphertext
objects but cannot provide compare-write admission, exact retry, monotonic
revisions, per-member serialization, conflict receipts, tombstones, upload
reservations or transactional reference replacement.

`DLS1` is not the [generic row replication contract](generic-replication.md).
It shares that contract's local-first exact-retry and server-ordering
principles, but Library needs compare-write admission over mixed item and
collection feeds, committed object manifests, chunk dedupe/recompaction,
object lifecycle evidence and account-erasure object orchestration. Any future
shared synchronization library or unified protocol must reconcile those
scopes explicitly rather than pretending either document already covers the
other.

## In plain language

This proposed protocol describes how an Archive service can keep encrypted information ordered across devices without depending on a particular hosting vendor. Its status above is not evidence that a production endpoint is running. See [Archive](../wiki/Library-App.md).

## More technical details

## 1. Scope and trust boundary

The endpoint is an ordering and lifecycle service, not a content authority.
It must not receive plaintext item content, titles, file names, notes, tags,
collection names, search text, thumbnails, library keys, file keys or recovery
codes.

The endpoint necessarily sees operational metadata:

- member and device identifiers or their profile-specific pseudonyms;
- item, collection, manifest, operation, chunk and rewrite identifiers;
- ciphertext lengths, object sizes, revision order, timestamps, quota use,
  rate windows, tombstone state and lifecycle state;
- plaintext-content-derived chunk ids used for within-library dedupe. These
  are opaque in ordinary use but can confirm a known candidate chunk to an
  endpoint operator who can read the ledger.

A profile must disclose and minimize this metadata. It must also state its
rollback, withholding and fork behavior. `DLS1` itself requires correct server
ordering and durable receipts but does not yet prove endpoint honesty to
offline devices; signed transcripts or cross-device chain verification remain
an open hardening question under ADR-0045.

The member's device/core remains the only content authority. The endpoint's
authority is limited to admission ordering, durable exact-retry receipts,
object-reference integrity, quota/local policy and lifecycle completion
evidence.

## 2. Protocol layering

`DLS1` has three separable surfaces:

1. **member synchronization**: device inventory, recovery envelopes,
   compare-write admission, ordered feed and export metadata;
2. **member object sessions**: resumable upload manifests, chunk signing and
   completion, recompaction generations, download signing, per-item cleanup
   and account-erasure object orchestration;
3. **operator lifecycle execution**: expired upload aborts, tombstone retention,
   object deletion batches, rewrite-generation drain and erasure finishing.

The first two are member-facing protocol. The third is an operator/implementation
surface, but its externally visible states and honest incomplete/completed
evidence are part of conformance because members rely on them for deletion,
erasure and cost behavior.

Authentication and pairing are a profile binding. `DLS1` assumes each member
request carries proof that resolves to exactly one member identity. The
reference Supabase adapter uses a member bearer token. The first
member-controlled binding is [`DLP1`](library-portable-pairing.md), where a
pairing-issued credential resolves to one member and one device. Any other
member-controlled profile may use different credentials provided the same
operation semantics are preserved. Registration does not transfer or wrap a
library key by itself; invitation/check-code or recovery-code key transfer is
a separate product ceremony.

## 3. Transport binding

A conforming HTTPS binding accepts one bounded JSON object per operation and
returns one bounded JSON object. Successful answers contain `ok: true`.
Definitive refusals contain `ok: false` and one stable snake-case `error`
code. An uncertain transport outcome is not a logical outcome: clients retry
the same durable operation exactly.

The reference adapter uses action names inside the JSON object. A portable
binding may map the same operations to resource paths, but it must preserve
the exact fields, fingerprints, state transitions, ordering and refusal codes
in this specification. Endpoint or function path names are deployment details.

Transport rules:

- HTTPS except reviewed loopback disposable test endpoints; plaintext HTTP must
  not carry member credentials across a network link;
- no credentialed redirect following;
- request bodies are bounded before parsing;
- malformed JSON, arrays, non-object values and over-ceiling bodies are
  refused before unbounded work;
- transport JSON object member order is not semantic;
- clients must not emit duplicate object member names; endpoints should reject
  duplicates when their JSON parser can detect them. The current reference
  JavaScript parser follows ordinary last-value-wins `JSON.parse` behavior,
  so duplicate rejection is a known hardening difference to close before a
  production profile;
- UUID text is case-insensitive at the transport boundary and normalized to
  lowercase hyphenated form before storage, fingerprinting or comparison;
- response success alone is not commit evidence unless the operation contract
  says the response is the durable receipt.

Reference request-envelope ceilings are:

| Surface | Outer JSON request ceiling | Reason |
|---|---:|---|
| member synchronization | 96 MiB | admits the largest canonical-base64 item record plus bounded envelope overhead |
| member object sessions | 1 MiB | admits the largest bounded chunk-declaration batch and operation metadata; object bytes never pass through this envelope |
| operator lifecycle worker | 16 KiB | bounded lifecycle page parameters only |

A resource-oriented portable binding may split these ceilings by operation,
but it must document exact operation ceilings, refuse over-ceiling bodies
before parsing, never accept less than the semantic maximum payload and never
use an unbounded body read.

### 3.1 Canonical padded base64

Ciphertext is canonical padded base64:

- only the standard alphabet `A-Z`, `a-z`, `0-9`, `+` and `/`;
- length divisible by four;
- at most two trailing `=` padding characters;
- no whitespace, URL-safe substitution or omitted padding;
- unused padding bits must be zero, so two transport strings cannot decode to
  the same bytes.

Implementations must measure decoded-byte ceilings after canonical validation,
not trust the encoded string length alone. Golden vectors for these rules are
in [`library-sync-vectors.json`](library-sync-vectors.json).

### 3.2 Operation identities, exact retry and payload fingerprints

Every mutation must be exactly-once under uncertain transport. The protocol
uses two complementary mechanisms:

1. client-generated lowercase UUID operation ids chosen before first network
   use, with durable endpoint receipts keyed by member and operation id;
2. naturally idempotent state transitions keyed by durable protocol state,
   such as completing one declared manifest chunk, committing one manifest,
   repeating a signed download or continuing object cleanup.

Operation-id operations are sync writes, device rename/revocation, wrapped
recovery-envelope writes, upload opens, recompaction signing and account
erasure. Reusing the id with the same semantic payload returns the original
outcome without another logical write. Reusing it with any different payload
is `operation_conflict`. Upload-open and rewrite-signing shape comparison is
direct field equality. Recompaction completion reuses the signing operation
id and is exact through that operation's durable state rather than a separate
payload fingerprint. The operations below additionally use a payload
fingerprint because ciphertext or a stable logical payload must be compacted
into durable receipt storage.

Fingerprint algorithms use SHA-256 hex text. Where ciphertext is part of the
payload, the fingerprint first hashes the decoded canonical ciphertext bytes,
then hashes a minified JSON object with the exact member insertion order shown
below. Transport JSON order remains irrelevant; this canonical object exists
only for fingerprinting.

Sync write fingerprint, version 2:

```json
{"v":2,"targetKind":"item","targetId":"<uuid>","writeKind":"upsert","baseRevision":null,"ciphertextSha256":"<64 lowercase hex>","manifestId":"<uuid or null>"}
```

Device rename fingerprint, version 1:

```json
{"v":1,"targetDeviceId":"<uuid>","ciphertextSha256":"<64 lowercase hex>"}
```

Device revocation fingerprint, version 1:

```json
{"v":1,"action":"revoke_device","targetDeviceId":"<uuid>"}
```

A wrapped recovery-envelope write fingerprint is simply the SHA-256 of the
decoded canonical ciphertext bytes; there is no additional JSON wrapper.

Fingerprints compare exact semantic payloads, not transport formatting.
UUIDs are lowercase before fingerprinting. `baseRevision` is either JSON
`null` or a safe positive integer.

The endpoint treats operation ids as opaque client input. The first Library
client additionally derives metadata-write operation ids and ciphertext
deterministically under the library key from the exact target, write kind,
base revision, manifest reference and plaintext, and derives upload-open
operation ids from the exact chunk shape and object-upload epoch—the latest
admitted server revision, with terminal rotations chaining from the prior id.
Browser vault persistence is asynchronous; if a restart loses only a
just-prepared envelope while the semantic local write survives, regeneration
is byte-identical and exact replay can settle the first network attempt.
Record compression is not guaranteed byte-stable across zstd or core versions,
so exact regeneration is a same-version optimization; semantic feed
reconciliation remains the recovery path after such an upgrade. If the
returning feed row is visible first, the client semantically reconciles a row
exactly equal to its dirty local record as already-applied desired state
instead of rebasing a duplicate. Using the admitted revision as the epoch
keeps an uncertain first upload replay stable across metadata edits before
admission, while making a post-cleanup return a fresh logical upload. This
deterministic client profile does not weaken endpoint requirements: durable
receipts and `operation_conflict` remain mandatory for every operation id,
however a client chooses it.

## 4. Common request and refusal rules

Every non-registration member operation names the caller's active `deviceId`
unless its contract explicitly says otherwise. An absent, malformed, unknown
or revoked device is refused before mutation. Registration is the only device
inventory bootstrap.

Active-device authorization precedes exact-operation replay in the reference
adapter. If the caller is revoked after a mutation commits but before its
response is successfully retried, the retry can fail closed as a revoked or
unregistered device rather than reveal the durable outcome. Exactly-once
safety still holds because the receipt prevents a second logical write, but
the caller may permanently lack the outcome. Self-revocation is therefore not
an acknowledged sign-out flow; graceful local sign-out and receipt-only replay
after revocation are separate hardening/product decisions. All exact-replay
statements below are subject to this access-control boundary.

The reference adapter also claims its fixed per-action rate window before
resolving most exact-operation receipts. Enough prior traffic can therefore
rate-limit an exact retry and hide a durable outcome even though the retry
would not apply twice. Erasure is the deliberate exception because an existing
erasure receipt bypasses a fresh rate claim. A production profile should
either resolve exact receipts before consuming fresh quota or disclose the
same bounded liveness limitation; this is conformance evidence, not a reason
to retry with a new operation id.

The cross-surface refusal vocabulary includes the following stable codes;
individual operations use only the subset their contract and implementation
surface make possible:

- `bad_json` (400), `invalid_request` (400), `method_not_allowed` (405),
  `too_large` (413);
- `not_signed_in` (401), `account_required` (403), `forbidden` (403),
  `device_not_registered` (403), `device_revoked` (403);
- `operation_conflict` (409), `rate_limited` (429);
- `server_misconfigured` (500), `sync_write_failed` (503),
  `sync_read_failed` (503), `storage_write_failed` (503),
  `storage_read_failed` (503), `storage_unavailable` (503).

The operation-specific stable vocabulary is:

- synchronization shape/admission: `invalid_write` (400), `invalid_feed`
  (400), `invalid_device` (400), `device_conflict` (409),
  `manifest_not_found` (404), `upload_incomplete` (409), `chunk_deleting`
  (409);
- upload/session shape and state: `invalid_manifest` (400),
  `invalid_chunk_batch` (400), `invalid_export` (400),
  `manifest_not_open` (409), `manifest_expired` (409),
  `manifest_overflow` (409), `unexpected_chunk` (409),
  `quota_exceeded` (409), `chunk_size_conflict` (409),
  `chunk_upload_in_progress` (409), `chunk_not_found` (404);
- recompaction: `invalid_rewrite` (400), `rewrite_not_referenced` (409),
  `rewrite_in_progress` (409), `rewrite_not_found` (404),
  `rewrite_cancelled` (409), `rewrite_expired` (409),
  `rewrite_size_conflict` (409), `rewrite_incomplete` (409);
- object cleanup and erasure: `invalid_deletion_claim` (400),
  `invalid_cleanup_status` (400), `invalid_erasure` (400),
  `item_not_found` (404), `erasure_not_found` (404),
  `item_not_tombstoned` (409), `deletion_lease_mismatch` (409),
  `chunk_referenced` (409), `deletion_incomplete` (503),
  `erasure_incomplete` (503).

Operation-specific sections constrain when these apply. A refusal's HTTP
status is part of the compatibility binding, but the stable `error` string is
the primary cross-adapter contract.

The endpoint applies bounded abuse ceilings. The reference values are product
pilot defaults, not plan limits: per member and hour, 60 device registrations,
120 renames, 120 revocations, 60 recovery-envelope writes, 300 sync writes,
600 feed reads, 120 export pages, 600 object-export pages, 12 erasure
actions, 60 upload opens, 600 chunk batches, 5,000 upload signatures, 5,000
upload completions, 5,000 rewrite signatures, 5,000 rewrite completions,
120 commits, 10,000 download signatures, 120 deletion actions and 600 batched
cleanup-status reads.

## 5. Device inventory

### 5.1 `register_device`

Request fields: `deviceId` and `labelCiphertext`.

The label ciphertext is canonical base64 decoding to 40 through 1,024 bytes.
The endpoint never opens it. Registration:

- is exactly once for the member/device id pair;
- replays the identical id and label as already registered;
- refuses the same id with a different label as `device_conflict`;
- refuses a revoked id permanently; replacement uses a fresh device id, not
  resurrection of the revoked registration;
- is inventory/access control only, not proof of key transfer or possession.

Success answer: `{ ok: true, registered: true }`.

### 5.2 `rename_device`

Request fields: `deviceId`, `opId`, `targetDeviceId`, `labelCiphertext`.

The target must be active. The operation replaces its label ciphertext exactly
once. Exact replay returns the durable outcome; altered reuse is
`operation_conflict`. Missing or revoked targets fail closed. Success is
`{ ok: true, renamed: true, outcome: "renamed"|"replayed" }`, where exact
replay of an already-applied operation reports `replayed`.

### 5.3 `revoke_device`

Request fields: `deviceId`, `opId`, `targetDeviceId`.

The target's current registration is revoked exactly once. Exact replay
returns the durable outcome; altered reuse is `operation_conflict`; a distinct
operation for an already revoked target is `device_revoked`. Success is
`{ ok: true, revoked: true, outcome: "revoked"|"replayed" }`.

Revocation is registration access control only. It does not erase local files,
delete hosted ciphertext objects, revoke an external identity-provider session
or rotate the library key. Because hosted devices share the library key,
revocation is not key-compromise remediation.

### 5.4 `inspect_devices`

Request field: `deviceId`.

Returns `{ ok: true, devices }` with the same ciphertext device rows carried
by `export` and no other member data. This narrow read is registration
preflight: unlike ordinary member operations, it is available to a credential
whose device is pending registration so the client can prove that existing
device ciphertext authenticates under its library key before writing a label
that could otherwise poison inventory. It exposes no sync rows, object
metadata, usage gauge or recovery envelope.

This preflight does not meaningfully widen access in a pairing-issued-device
profile: that credential is already authorization to register its bound
device, after which ordinary inventory becomes available. Credential-bound
profiles still require the operation's `deviceId` to equal the credential's
bound device. The read shares the `export` rate budget because it is a narrow
metadata-export subset.

## 6. Wrapped recovery envelope

### 6.1 `put_recovery_key`

Request fields: `deviceId`, `opId`, `ciphertext`.

The ciphertext is canonical base64 decoding to 32 through 4,096 bytes. It is a
wrapped recovery envelope; neither the recovery code nor the unwrapped library
key enters the endpoint.

The endpoint verifies the ciphertext fingerprint, stores the envelope
transactionally and writes a durable operation receipt. Exact replay returns
the original `inserted` or `replaced` outcome without another logical write,
even after a later replacement. Altered reuse is `operation_conflict`. Success
is `{ ok: true, stored: true, outcome: "inserted"|"replaced" }`. A later
distinct operation may replace the envelope; whether clients expose rotation
is a product decision outside this protocol slice.

## 7. Compare-write synchronization

### 7.1 `write`

Request fields:

```json
{
  "action": "write",
  "deviceId": "<uuid>",
  "opId": "<uuid>",
  "targetKind": "item|collection",
  "targetId": "<uuid>",
  "writeKind": "upsert|delete",
  "baseRevision": null,
  "ciphertext": "<canonical base64>",
  "manifestId": "<uuid or null>"
}
```

`baseRevision` is conditional synchronization evidence. `null` means the
target must not exist. Otherwise it must equal the target's current server
revision. A mismatch is not a transport failure: the endpoint durably receipts
`{ outcome: "conflict", serverRevision: null }` for that operation id and
returns it successfully. A correct write returns
`{ outcome: "applied", serverRevision: <number> }`. Both successful answers
include `ok: true` alongside those exact fields.

Ciphertext ceilings after decoding:

- item records: 40 bytes through 64 MiB;
- collection records: 40 bytes through 1 MiB.

The outer synchronization request transport ceiling is 96 MiB, enough for the
largest canonical base64 item record without unbounded memory use.

Rules:

- exact replay returns the original durable outcome without another write;
- altered operation-id reuse is `operation_conflict`;
- item upserts require `manifestId` naming a committed, unexpired upload
  manifest for the same item that lifecycle has not already marked as orphan
  cleanup;
- collection writes never have a manifest;
- item upsert admission atomically replaces the item's opaque chunk-reference
  set from the manifest and refuses missing or deleting chunks. It does not
  require the ledgered byte count to equal the manifest declaration because a
  valid recompaction generation may have a different sealed length; initial
  ledgering still requires exact landed object-size evidence before any such
  rewrite;
- item deletes omit `manifestId`, keep existing references for lifecycle
  deletion, set server tombstone metadata and carry the latest sealed record
  ciphertext so a later restore can recover the item state;
- a delete with `baseRevision: null` may create a tombstoned row for a target
  the endpoint has never seen. That row is forward deletion evidence for other
  devices, not proof that the target previously existed;
- a write either commits all metadata/reference/receipt effects or none.

### 7.2 Revision allocation and serialization

The endpoint allocates server revisions from one monotonic ordering authority.
The reference uses one database sequence shared across members. A portable
member-controlled endpoint may use a narrower sequence scope only when the
client-visible ordering guarantees remain equivalent for one member.

For each member, writer admission is serialized through commit. A committed
higher revision must not become visible while a lower admitted revision for
that member remains uncommitted. Device clocks are never ordering authority.

Revisions are ordering evidence, not contiguous row numbers: rolled-back or
cross-member sequence allocations may leave gaps, and clients must use
strictly-greater cursor comparison rather than expecting `cursor + 1`.
Revisions are not a complete history log. Latest rows are a forward sync feed:
a row updated several times while a device is away is represented by its
newest state.

The shared cross-member reference sequence can create traffic-timing gaps.
Whether that correlation is acceptable is an explicit pilot metadata decision;
a member-controlled endpoint should avoid cross-member shared ordering when
the deployment serves more than one member.

### 7.3 `feed`

Request fields: `deviceId`, optional `cursor` default `0`, optional `limit`
default/maximum `50`.

The answer returns newest sealed item/collection rows with `serverRevision`
greater than the cursor, ordered across both kinds:

```json
{
  "rows": [
    {
      "targetKind": "item",
      "targetId": "<uuid>",
      "recordVersion": 2,
      "ciphertext": "<canonical base64>",
      "tombstoned": false,
      "serverRevision": 1,
      "serverUpdatedAt": "<timestamp>"
    }
  ],
  "cursor": 1,
  "complete": true
}
```

The current `shelf@2` profile uses `recordVersion` 2 for items and 1 for
collections. Paging is bounded by both row count and 8 MiB of decoded
ciphertext. A single larger record is returned alone so the largest accepted
item record can synchronize. `cursor` is the last returned server revision,
or the incoming cursor when the page is empty. `complete` is truthful across
row and byte limits: it is false whenever another row remains beyond the
returned page.

A malformed row shape, unknown kind, invalid ciphertext or non-monotonic page
is server corruption for client purposes; clients must fail closed rather than
skip it as a future-version row.

## 8. Export metadata

### 8.1 `export`

Request fields: `deviceId`, optional `cursor`, optional `limit` with the same
paging contract as `feed`.

The answer contains one ciphertext export page: the same sealed sync rows plus
`ok`, `allowanceBytes`, `storedBytes`, `metadataBytes`, `usageUpdatedAt`,
`devices`, `recoveryKey` or null, `cursor` and `complete`. Device rows carry
only `deviceId`, ciphertext `labelCiphertext`, `registeredAt` and
`revokedAt`; the recovery row carries only `format`, ciphertext, `createdAt`
and `updatedAt`. `metadataBytes` is the separate sealed item/collection
metadata-byte measurement. The answer contains no plaintext titles, file
names, notes, search text, thumbnails, library keys or recovery codes. Object
bytes are exported separately through signed object downloads.

## 9. Object upload sessions

Chunk ids are 64 lowercase hex characters. In the current `shelf@2` format
they are plaintext-content-derived within-library dedupe ids. Object bytes
remain sealed ciphertext. A chunk declaration's `sealedBytes` is an integer
from 43 through 262,186 bytes. The canonical first-upload object key is
`owner/<member id>/chunks/<chunk id>`; there is no cross-member object key.
Valid recompaction generations use the rewrite-specific shape in section 10.

The endpoint enforces one configured object-byte allowance per member before
object upload as well as at ledger completion. The reference compatibility
profile uses a fixed 5 GB allowance; a portable profile may choose another
explicit allowance but must not make admission unbounded. `add_chunks`
reserves every unledgered declared chunk once per plaintext chunk id across
the member's open uploads. `sign_upload` re-checks ledgered bytes plus
reservations immediately before recording signed-PUT evidence. Already
ledgered chunks add no reservation, so dedupe remains available at a full
allowance. Reservations are conservative while an upload remains open,
including an expired row awaiting lifecycle abort; they move into usage when
completion ledgering succeeds and end when the upload is committed or
aborted.

### 9.1 `open_upload`

Request fields: `deviceId`, `opId`, `itemId`, `expectedChunks`,
`totalSealedBytes`.

`expectedChunks` is an integer from 0 through 1,048,576. `totalSealedBytes`
is an integer from 0 through 17,223,909,376 and must be consistent with the
minimum/maximum sealed chunk sizes: at least `expectedChunks * 43` and at
most `expectedChunks * 262186`. Consequently an empty upload declaration has
zero total bytes.

Opens one resumable upload session. The same operation id with the same
item/chunk-count/byte-total shape returns the same manifest; altered reuse is
`operation_conflict`. Success is
`{ ok: true, manifestId, state, expiresAt }`. The reference session expires
24 hours after opening; expired open sessions are lifecycle-abort work rather
than silent deletion. Chunk ids are deliberately absent so a worst-case large
import does not require one huge request.

### 9.2 `add_chunks`

Request fields: `deviceId`, `manifestId`, `chunks`, where each entry is
`{ "chunkId": "<64 lowercase hex>", "sealedBytes": 43..262186 }`; one through
512 entries per batch, with no duplicate chunk id inside the batch.

Adds declarations transactionally. Success is `{ ok: true, inserted }`,
where `inserted` counts newly inserted declarations and is zero for an exact
repeat batch. Replaying identical entries across batches is idempotent;
repeating a chunk id with a different byte count is `operation_conflict`.
Adding beyond the manifest's declared chunk count is `manifest_overflow`.
While another open first upload holds the same chunk id at a different byte
count, the batch is `chunk_upload_in_progress`. Same-length concurrent first
uploads may share the canonical object; different compression generations must
wait for ledgered dedupe rather than overwrite the object with uncertain size
accounting.

### 9.3 `sign_upload`

Request fields: `deviceId`, `manifestId`, `chunkId`.

If any valid recompression generation of the chunk is already ledgered, the
answer is `{ ok: true, alreadyPresent: true, sealedBytes }` and no object is
overwritten. Otherwise the endpoint records signing evidence, re-checks the
ledger for a completion that won the race, and only then returns
`{ ok: true, alreadyPresent: false, url, expiresIn }`; `expiresIn` is 900
seconds in the reference profile. If the re-check finds a ledgered generation,
the answer is dedupe success and no PUT capability is issued. That evidence
delays later object deletion until a non-revocable signed PUT can no longer
land.

Signed object URLs are capabilities. Clients accept only HTTPS, or plaintext
HTTP at reviewed loopback/private test addresses; they reject malformed,
credentialed or fragment-bearing URLs.

### 9.4 `complete_chunk`

Request fields: `deviceId`, `manifestId`, `chunkId`.

If the chunk is not already ledgered, the endpoint reads object evidence and
ledgers it only when landed byte length exactly equals the declared sealed
size. Missing or wrong-sized objects are `upload_incomplete`; quota refusal is
`quota_exceeded`. If a valid generation is already ledgered, completion is
successful deduplication without requiring the canonical object; obsolete
canonical duplicates may be queued for object-only cleanup. Success is
`{ ok: true, completed: true, sealedBytes }` in either case. An expired open
or aborted manifest refuses completion before this dedupe check; because such
an upload can no longer be admitted, that state refusal may hide the outcome
of a completion whose first response was lost, but cannot apply the chunk
twice.

### 9.5 `commit_upload`

Request fields: `deviceId`, `manifestId`. Success is
`{ ok: true, committed: true }`.

The endpoint atomically verifies the exact declared chunk count, that every
declared chunk is ledgered, and that the declared byte sum matches the
manifest total before marking the upload committed. Retry after success is
idempotent even after the original expiration time; a still-open manifest must
be unexpired at first commit. Missing chunks, wrong count or wrong total are
`upload_incomplete`; an aborted manifest is `manifest_not_open` and an expired
uncommitted manifest is `manifest_expired`.

Commit also queues obsolete canonical first-upload duplicates for object-only
cleanup when the valid ledger generation is rewrite-specific. Such cleanup
never removes the logical chunk ledger and still waits for signed-URL
drainage.

Only a committed, unexpired and non-orphaned manifest may be named by an item
upsert compare-write.

## 10. Recompaction generations

### 10.1 `sign_rewrite`

Request fields: `deviceId`, `opId`, `chunkId`, `sealedBytes`.

Starts an exact-once recompaction write for a live-referenced chunk. The new
declared size must be smaller than the ledgered size. At most one signing
operation may exist for a chunk; a different operation is
`rewrite_in_progress`. The reference signing operation expires one hour after
creation. An exact signing retry while still signing returns the same
operation/key and refreshes signed-PUT drainage evidence. Because the object
key may already have become the readable ledger object, the reference fails
closed with `operation_conflict` if a signing retry first observes the
operation after completion; the exact recovery operation is `complete_rewrite`
with the same operation id. Signing success is
`{ ok: true, url, expiresIn, objectKey, declaredSealedBytes }`, with
`expiresIn` 900 seconds in the reference profile.

The endpoint returns a rewrite-specific object key of the reference shape:

```text
owner/<member id>/chunks/<chunk id>/rewrite/<operation id>
```

Versioned keys prevent overwriting the currently readable object while signed
PUTs remain outstanding.

### 10.2 `complete_rewrite`

Request fields: `deviceId`, `opId`, `chunkId`.

The endpoint reads the durable rewrite operation and completes only when the
landed object size exactly equals the declared size. Completion atomically:

- switches the ledger object key and size;
- applies the byte-size accounting delta;
- queues only the superseded object for deletion after signed-URL drainage;
- writes the durable completion receipt.

Missing or wrong-sized object evidence cancels the rewrite without changing
accounting. An expired signing operation is `rewrite_expired` to completion
and is cancelled by signing/cleanup paths before reuse or object drain.
Cancelled rewrite objects become deletion work only after their 16-minute
signed-PUT drain. Exact completion retry uses the durable completed receipt.
Success is `{ ok: true, completed: true, sealedBytes }`.

## 11. Download and object cleanup

### 11.1 `sign_download`

Request fields: `deviceId`, `chunkId`.

Returns `{ ok: true, url, expiresIn, sealedBytes }` for a short-lived
signed GET URL, 900 seconds in the reference profile, when the member ledger
contains the chunk. A chunk with pending deletion evidence is
`chunk_deleting`.

### 11.2 `export_chunks`

Request fields: `deviceId`, optional `afterChunkId` default `null`, optional
`limit` default `128`, maximum `256`.

Returns `{ ok: true, chunks, cursor, complete }`. Each chunk row is
`{ chunkId, sealedBytes, url, expiresIn }` with one short-lived signed GET
URL, 900 seconds in the reference profile. Rows are in ascending chunk-id
order. `cursor` is the last returned chunk id, or the incoming cursor when
the page is empty. `complete` is false when another chunk exists beyond the
page; an empty page is complete because there is no later key to continue
from. The endpoint validates canonical member/chunk object-key shape before
signing and treats malformed ledger state as server corruption, not
exportable content.

Object export is ciphertext transport only: the chunk id, byte length and
object URL are visible operational metadata, never plaintext item metadata or
file bytes.

### 11.3 `cleanup_status`

Request fields: `deviceId`, `itemIds`, one to 200 distinct item UUIDs.

Returns `{ ok: true, items }`, one `{ itemId, itemRemaining }` row per
requested item, with exact service-side cleanup evidence. It does not prepare
or delete objects. This is a batch read so a device can reconcile live items
pulled from another device without one mutation-shaped cleanup call per item.

### 11.4 `delete_item_chunks`

Request fields: `deviceId`, `itemId`.

For a tombstoned item, the endpoint first captures and removes the item's
references. For a live item it uses only replacement references captured by
sync admission and never captures the item's current content. It writes
durable deletion outbox rows, claims a bounded batch of at most 16 objects,
verifies every claimed row as that member/chunk's canonical or rewrite object
key before object mutation, issues signed object deletes and removes chunk
ledger rows only after object deletion succeeds or the object is already
absent.

Success is `{ ok: true, prepared, deleted, remaining, itemRemaining }`.
`remaining` is user-wide operational backlog information; `itemRemaining` is
exact evidence for the named item. A client with nonzero per-item evidence
must repeat until zero. External failure is retryable `deletion_incomplete`;
usage remains counted until confirmed removal.

## 12. Lifecycle execution and retention

The endpoint operator must provide lifecycle execution equivalent to the
reference worker:

- abort expired open uploads in bounded pages and queue deterministic object
  cleanup only for chunks not protected by items or other useful uploads;
- prepare expired committed-but-never-item-admitted uploads for object
  cleanup in bounded pages, with deterministic handoff when several uploads
  reference the same chunk;
- prepare object deletion for tombstoned items only after the configured
  retention period, 30 days in the reference profile. This retention removes
  ciphertext object references/bytes; it does not by itself purge the sealed
  sync row or tombstone metadata, which remains visible in feed/export until
  a separate product retention rule exists;
- claim due durable deletion rows in bounded keyset pages;
- verify that every deletion row names either the canonical object key or the
  member/chunk rewrite-specific generation before object mutation;
- confirm an object row only after a successful or already-absent delete;
- drain cancelled rewrite generations after their signed-PUT drain;
- finish erasure receipts only when object and rewrite cleanup evidence is
  empty;
- return honest incomplete state when external object or database work fails.

Object stores may hide rather than physically erase deleted versions. The
profile must disclose provider hidden-version and unfinished-upload lifecycle
behavior separately. Endpoint deletion evidence means the protocol's durable
object rows are complete; it must not be overstated as immediate provider-side
physical erasure.

## 13. Account erasure

### 13.1 `erase_account`

Request field: `operationId`.

The first call requires only verified member identity, not an active device.
Erasure must remain available when the device is missing, revoked, incompatible
or unable to open the library key.

The endpoint moves the union of ledgered and upload-expected ciphertext objects
into the durable deletion outbox and removes the member's product rows in one
transaction. Current rewrite-generation keys are included through the ledger;
still-signing or cancelled rewrite rows remain as separate cleanup evidence
until their rewrite-specific objects are drained and confirmed. It verifies
every claimed row as that member/chunk's canonical or rewrite object key
before mutation. While external object evidence remains, the answer is honest
retryable `202`/`objects_pending` or an incomplete retry state. Once object
and rewrite cleanup rows are empty, the finish step removes the external
identity row when the profile has one and completes the minimal erasure
receipt in one transaction.

A coherent erasure answer is
`{ ok: true, erased: true, stage, chunkCount, sealedBytes, deletedObjects }`:
HTTP 202 while `stage` is `objects_pending`, HTTP 200 once `finished`.
External/database uncertainty instead returns retryable HTTP 503
`erasure_incomplete` with the number of objects confirmed in that attempt;
clients must treat that as unknown progress, not failure of the overall
erasure operation.

The random operation id is the exact-retry credential after external identity
removal: an unauthenticated retry can finish or acknowledge only the receipt
it names, a different member is `forbidden`, and without a receipt the
endpoint still requires verified member identity. Operation ids are unique
across erasure receipts. Receipt retention/purge remains an explicit product
decision outside this extraction.

## 14. State machines that must be atomic

A conforming endpoint must make these transitions atomic:

1. sync compare-write admission, current-row update, chunk-reference
   replacement, revision allocation and exact-retry receipt;
2. recovery-envelope write and its receipt;
3. device rename/revocation and its receipt;
4. chunk declaration batch insertion and open-upload reservation accounting;
5. chunk object-size verification, ledger insert/update and usage accounting;
6. upload commit verification and manifest state transition;
7. rewrite completion, ledger object-key/size switch, usage delta, superseded
   object queueing and receipt;
8. item deletion-reference capture and durable deletion-outbox insertion;
9. object deletion confirmation and deletion-row removal;
10. erasure row removal, object-outbox creation, finish receipt and external
    identity deletion where applicable.

Portable PostgreSQL is an appropriate substrate because these are transactional
ordering semantics. A different substrate is acceptable only if it preserves
the same atomicity, serialization and recovery behavior.

## 15. Required conformance evidence

A conformance harness must distinguish transport success from committed state
and restoration evidence. Before a client integration, run the same cases
against the disposable reference implementation, the candidate portable
endpoint and a lossy/adversarial test double. Minimum cases:

- canonical base64, padding-bit, UUID normalization and payload fingerprint
  vectors;
- exact retry after timeout/commit uncertainty for every mutation;
- altered operation id/payload conflict;
- stale and correct `baseRevision` compare-write behavior;
- cross-kind feed ordering, row limit, byte budget and truthful completion;
- device registration/rename/revocation and revoked-device refusal;
- recovery-envelope insert/replace replay after later replacement;
- upload open/add/sign/complete/commit ordering, interruption, partial object,
  wrong byte size, duplicate chunk and dedupe;
- rewrite smaller-size enforcement, cancellation, drainage and exact retry;
- object deletion, replacement cleanup, tombstone retention and per-item exact
  completion;
- export paging and metadata minimization;
- erasure begin/finish, uncertain commit, unauthenticated exact retry and
  incomplete object evidence;
- endpoint rollback, stale feed, withheld rows, forked ordering and tampered
  object references, with detection or an explicit bounded limitation;
- clock skew, token expiry/renewal, endpoint unavailability and malformed or
  partial responses;
- browser/native object URL and CORS behavior where the profile uses direct
  object access.

The machine-checkable canonicalization and fingerprint vectors are in
[`library-sync-vectors.json`](library-sync-vectors.json). They are necessary
but not sufficient conformance evidence.

## 16. Reference compatibility notes

The disposable Supabase implementation currently supplies the reference
semantics, but these are adapter details rather than protocol requirements:

- Supabase Auth member JWTs and `auth.users` identity rows;
- service-role database RPC calls from Deno edge functions;
- PostgREST exposure of device rows;
- `library-sync`, `library-storage` and `library-sweep` edge paths;
- pg_cron/pg_net scheduler invocation and Supabase Vault secrets;
- a fixed hosted 5 GB object allowance;
- Backblaze B2 object endpoint and Canada East signing-region pinning.

A member-controlled endpoint need not reproduce those names or services. It
must reproduce the protocol semantics or version them explicitly as a new
protocol.

## 17. Open profile decisions

`DLS1` extraction does not settle:

- who operates the first endpoint;
- member identity, pairing and recovery-credential representation for profiles beyond the accepted first portable `DLP1` binding;
- who signs object operations in a member-owned object-store profile;
- whether a constrained Dutiva-hosted convenience profile is needed;
- whether exact-operation receipts may be replayed by a revoked device without
  widening post-revocation access;
- whether exact-operation replay should resolve before consuming fresh rate
  budget in the production profile;
- cross-member revision metadata and retention minimization;
- erasure receipt and tombstone retention periods;
- signed-transcript/fork-detection hardening;
- production provider, quota, egress, hidden-version and cost behavior.

Those decisions gate implementation activation, but they do not change the
atomic ordering and exact-retry requirements above.

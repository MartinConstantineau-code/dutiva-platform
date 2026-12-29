# Spec: Library object-only backup format `DLB1`

**Status:** implemented_in_part implementation contract for the approved first
Library pilot milestone (2026-12-27); no production deployment or interactive
multi-device sync authorization.

**Decision frame:** [ADR-0055](../adr/0055-library.md) and [ADR-0045](../adr/0045-local-first-storage-backend.md) are the current decision records. References to archived ADR-0028 are format provenance, not independent current decision truth.

Current implementation state: `core/dutiva-core/src/shelf_backup.rs` is exposed
through `LibraryCore` for begin, exact resumable publication, read-back
validation, cancellation, expired incomplete-prefix sweeping, backup
listing/manifest opening, validated part retrieval and validated restore
inputs. The Flutter bridge and UniFFI adapter
mirror that surface. Native and browser vaults both use the same scrubbed
`SQLCipher` snapshot path: native through a private temporary file, browser
through a unique memory-VFS database removed after export. The Library app's
native Settings screen can publish/resume/cancel and list backups, and native
first-run setup can restore a validated backup before the first vault opens;
browser first-run setup can do the same before the first OPFS vault is
published. On both platform families the vault is published only after every
external sealed file is written and read back. Browser restore replaces the
library-items key inside the vault's first-publication Web Lock. Opening the
app's Backup screen also invokes best-effort sweep of incomplete prefixes
after the conservative 24-hour grace period. Core tests assemble a real
restored vault/files and open the content, prove expired-prefix sweeping
without deletion of complete/recent/foreign/active objects, and the browser
matrix opens restored content in Chromium, Firefox and WebKit.
`tool/library_s3_provider_test.py` proves the publication, validated
restore-input and incomplete-prefix sweep paths against a disposable pinned
`rclone serve s3` fixture, including SigV4 object round trips and wrong-secret
refusal; it is S3-shaped provider evidence, not production validation of a
third-party provider.
Production provider validation of expiry/revocation, quota, consistency and
cost remains unfinished; this document is therefore not evidence that the
whole milestone is complete.

This is Library's point-in-time encrypted backup/export object format. It uses
member-controlled object storage only. It is **not** interactive sync, does not
order concurrent writes, and must not be presented as multi-device continuity.

The design copies ciphertext rather than re-encrypting plaintext: the vault
object is a consistent SQLCipher snapshot, and file objects are the same sealed
bytes the app already keeps locally or in ciphertext object storage.

`DLB1` does not replace the library key ceremony. Restoring requires the
library key, normally brought to an empty replacement device through the
existing recovery code or device-transfer flow.

## In plain language

Archive’s backup format packages encrypted information for later recovery. Backup and live synchronization are different operations; this contract does not authorize production deployment or interactive multi-device sync. See [Archive](../wiki/Library-App.md).

## More technical details

## 1. Trust and privacy boundary

The object store is transport and durable ciphertext storage, not a party. It
may see object names, object sizes, access timing, request ordering and whether
two backups differ. It must not see plaintext item content, titles, notes,
tags, file names, collection names, search text, thumbnails, the library key,
file keys or a plaintext SQLite database.

A correct backup object set contains only:

1. a SQLCipher online-backup vault snapshot, already encrypted under the
   library-derived store key;
2. sealed item files/chunks in the same ciphertext form the app already keeps;
3. one sealed manifest, written last.

The live SQLite database file and its WAL/SHM/journal sidecars are never copied
as live files. Only the core's consistent snapshot bytes become the vault
object.

The vault snapshot is scrubbed before publication. It must not become a
credential bundle: hosted session tokens and owner session identity, the
object-storage access key id and secret, member-owned inference/speech endpoint
keys, hosted device registration material, pending hosted device
rename/revocation exact-retry markers, and the durable hosted account-erasure
receipt are removed from the snapshot. That receipt can resume erasure without a
normal session, so it is an operational credential rather than library content.
Library
content metadata, item place, settings and non-secret sync reconciliation state
remain so the library can reopen with its content intact. Hosted synchronization
is not credential- or device-continuity: after re-registration the normal hosted
sync reconciliation rules must prove or repair that state before further hosted
writes are trusted.

Restore therefore is content- and metadata-exact, not credential-exact. The
person must re-enter object-storage credentials or sign in/register hosted
sync again after restore. This is intentional: possessing a backup and the
library recovery key must not silently reuse operational credentials or device
identity on a replacement device.

## 2. Object layout

Backup objects live under the same library-scoped root as ADR-0028 `own`
storage:

```text
{member prefix}libraries/{library-root}/backups/{backup-id}/
```

`library-root` is the existing non-secret library root derivation used by
`shelf_own.rs`. `backup-id` is:

```text
b<UTC YYYYMMDDHHMMSSffffff>-<random lowercase UUID>
```

The stamp is exactly twenty fixed-width ASCII digits (14 date/time digits plus
six microseconds digits). The random half prevents timestamp collisions and
oracle-free guessing within the member's bucket. The stamp is operational
metadata for retention and display; the object host already observes write
timing.

Within one backup prefix:

```text
vault/00000000
vault/00000001
…
files/<stored-file-name>/00000000
files/<stored-file-name>/00000001
…
manifest
```

- `stored-file-name` is the opaque local ciphertext file name already used by
  Library, such as `<chunk-id hex>.chunk` or `<item uuid>.shelf`. It is never
  the person's original file name and must contain only ASCII alphanumerics,
  `.`, `_` or `-`.
- Every vault and file payload is split into parts of at most 8 MiB. The last
  part may be smaller. A zero-length payload is invalid.
- `manifest` is written only after every other object in the backup has been
  accepted. Its presence is what makes the backup visible as complete.

Object storage is not treated as compare-write storage. Rewriting the same
part with byte-identical ciphertext during exact retry is acceptable. A backup
implementation must not rely on object versioning, object locking or entity
tags for correctness.

## 3. Manifest object

The manifest object bytes are:

```text
"DLB1" || nonce (24 bytes) || ciphertext || Poly1305 tag (16 bytes)
```

The plaintext is UTF-8 JSON sealed with XChaCha20-Poly1305 under the library
key, using associated data:

```text
dutiva library backup manifest v1
```

The plaintext object has this logical shape:

```json
{
  "v": 1,
  "created_at": "RFC 3339 UTC completion time",
  "store_key": "library-v1",
  "scrubbed": [
    "hosted_account_operations",
    "hosted_device_registration",
    "hosted_session",
    "member_endpoint_credentials",
    "object_store_credentials"
  ],
  "vault": {
    "len": 123,
    "parts": [
      { "object": "vault/00000000", "len": 123, "blake3": "64 lowercase hex" }
    ]
  },
  "files": [
    {
      "name": "0123…ab.chunk",
      "len": 456,
      "parts": [
        {
          "object": "files/0123…ab.chunk/00000000",
          "len": 456,
          "blake3": "64 lowercase hex"
        }
      ]
    }
  ]
}
```

Rules:

- `v` must be exactly `1` for this version. Unknown versions fail closed.
- `created_at` is when the complete manifest was first written, not the start
  of the backup attempt.
- `store_key` must be `library-v1`, meaning the SQLCipher snapshot key is the
  current library-derived store key from the `shelf` format. A vault still
  relying on a legacy random store key must be migrated before backup; it must
  not be exported as if the recovery code alone could open it.
- `scrubbed` is a sorted list of operational credential classes removed before
  publication. Version 1 requires exactly the five classes shown. A reader
  treats a missing or unknown class as a format error rather than guessing
  whether credentials survived in the backup. `member_endpoint_credentials`
  covers member-owned inference/speech API keys when present;
  `hosted_account_operations` covers the durable hosted account-erasure receipt.
- `len` is the ciphertext byte length of the concatenated payload.
- `blake3` is the lowercase hexadecimal BLAKE3 hash of that exact object part's
  ciphertext bytes. Part hashes, lengths and ordering together validate the
  reassembled payload.
- File entries are sorted by `name`; parts are sorted by object suffix.
- The manifest contains no item title, original file name, notes, tags,
  collection name, search text, plaintext hash, plaintext length or plaintext
  content. Opaque ciphertext file names and ciphertext sizes are the permitted
  metadata.
- The manifest is complete only if every part it names is present, opens to
  the recorded hash and assembles to the recorded lengths. Extra objects under
  the backup prefix are ignored for restore and are cleanup candidates.

## 4. What the backup contains

The vault snapshot is the metadata authority for the backup. It is produced by
the existing encrypted SQLCipher online backup path (`snapshot.rs`), never by
copying the live database file or sidecars.

The file set is every external ciphertext payload needed by that snapshot:
`shelf@2` chunks and legacy `shelf@1` item files, including payloads for items
in Recently deleted that the snapshot still represents. The backup includes
items regardless of whether their place is `device`, `own` or `synced`.

A backup writer may obtain sealed bytes from the device's local ciphertext
copies or fetch exactly the named sealed object from an already configured
`own`/hosted source. It must validate what it accepts before recording it as
backup data. In particular, a `shelf@2` chunk must open and recompute to its
chunk id before publication.

The vault snapshot is captured before file publication begins. Later library
writes do not join the backup. Because item plaintext and chunk identities are
immutable after import, copying them after the vault snapshot preserves the
snapshot's meaning. `shelf@2` recompaction may change a chunk's ciphertext
generation without changing its id or plaintext. The native writer therefore
defers recompaction and final file deletion while a backup job is active. It
must still authenticate the bytes it publishes, and once a part generation is
recorded for the job an exact retry may not silently replace it with a
different generation. If a needed payload is missing or no longer valid, the
backup fails closed; it must not silently omit the payload or substitute
another object.

## 5. Exact retry and interruption

A backup publication is bound to the exact object-storage location visible when
it starts. Changing the endpoint, bucket, prefix, or region during the job fails
publication closed rather than splitting one backup across two locations.
Rotating the access key or secret for the same location does not change the
backup's meaning and may continue normally. If the location must change, the
incomplete prefix remains explicit garbage; it is removed by exact cancellation
against the original location or by the later retention sweep, never confused
with a complete backup.

The publishing operation is durable local work in the encrypted vault:

1. `begin` captures the consistent vault snapshot, the sorted file list and a
   random backup id in one core-owned operation, then records the active job.
2. Every payload part is uploaded before its completion is recorded locally.
3. A retry after process death, network loss or object-store failure resumes
   the same job and normally sends only parts not recorded complete. If a
   recorded part must be repaired or its earlier object-store effect is
   uncertain, the implementation may rewrite it only with byte-identical
   ciphertext for the same captured snapshot; a changed generation is a job
   error, never silent divergence.
4. Before the manifest is first written, the writer reads back every payload
   object, checks each length/hash and authenticates file ciphertext again.
   The manifest is written last. A crash after a successful manifest write is
   still a complete backup even if the client did not observe success; resume
   republishes the exact locally committed manifest bytes and then closes the
   local job.
5. If a needed local payload has become unavailable, the job remains explicit
   failed/resumable work until the person cancels it or the payload is
   recovered. Cancelling never deletes a completed backup manifest.

Only one active backup job per library is allowed. Starting backup while one
exists returns/resumes that job rather than creating a second writer.

Incomplete backup prefixes with no active local job are garbage. A sweep may
remove them after a conservative grace period of at least 24 hours. It must
never remove a prefix with a valid complete manifest unless the person explicitly
deletes that backup. Retention count/policy is a later product decision, not
implicit garbage collection. In this object-only slice the grace comparison uses
the backup identifier's UTC start time and the sweeping device's clock; it is a
conservative mitigation, not a distributed cross-device active-job lock or a
trusted-server-time proof.

## 6. Restore

Version 1 restore is **fresh/empty-library restore only**. It is not a merge
into an inhabited library.

Required sequence:

1. Bring the library key to the replacement device through the existing
   recovery-code or device-transfer ceremony.
2. Configure or select the member-controlled object storage.
3. List only backup prefixes whose sealed manifests open under the current
   library key. Wrong-key or corrupted manifests fail closed and are never
   treated as empty libraries.
4. Verify and download every vault and file part named by the selected
   manifest into temporary owner-only local storage. Part length, part hash,
   total length, object layout, scrub class list and file-name rules must all
   match.
5. Validate ciphertext before publication where the format permits it:
   `shelf@2` chunks must open to their ids; the vault must be a SQLCipher
   snapshot readable with the restored library-derived store key when opened.
6. Publish the restored ciphertext files and vault snapshot atomically as far
   as the platform permits, then open the vault and run the core's normal
   integrity checks. A failure leaves the existing empty vault untouched or
   restores its prior state; it never partially replaces it silently.
7. Only after open/verification succeeds may temporary files be removed.

Restored items come back with the metadata and deletion state represented by
the scrubbed snapshot. Object-storage credentials, hosted sessions, hosted
device registration and hosted account-operation receipts do not come back;
the person explicitly re-establishes those after the library opens. Items whose ciphertext objects are absent or
invalid are not half-restored: the restore fails before publication.

Non-empty restore, selective item restore, merge conflict handling and
cross-library-key conversion are outside `DLB1` version 1.

## 7. Non-goals and ordering boundary

`DLB1` is not a synchronization protocol. It has no ordering authority, no
compare-write admission, no multi-writer conflict rule, no device registry and
no tombstone propagation beyond the point-in-time metadata already inside the
snapshot.

The existing `own` mirror remains a mutable last-writer-wins replication route.
A backup implementation may reuse its S3-compatible transport and credential
storage, but must not treat mirror completion as backup completion. Interactive
multi-device sync remains gated on the separate protocol specification, golden
vectors and protocol-correct endpoint.

## 8. Validation requirements

Before this milestone can be called implemented, disposable evidence must cover:

- manifest golden vectors, version rejection, wrong-key failure and corrupted
  ciphertext/tag failure;
- no plaintext SQLite header or sensitive fixture title, note, tag, original
  file name, collection name or file content in any backup object;
- consistent backup while another write is attempted, with the backup either
  retaining its pre-begin snapshot or failing closed;
- exact resume after interruption before a part, after a part before local
  completion recording, before the manifest, and after the manifest before the
  client result;
- corrupted/missing vault, file part and manifest objects;
- multipart boundary cases, including a payload larger than 8 MiB, a legacy
  `shelf@1` item and a `shelf@2` chunked item;
- restore onto a fresh empty device using the recovery code, with metadata,
  collections, Recently deleted state and plaintext item content equivalent to
  the original;
- restore refusal with the wrong library key;
- incomplete-prefix garbage collection without deletion of complete backups;
- native and browser storage behavior, including owner-only temporary files;
- English and French UI copy that says backup/restore honestly and never calls
  the artifact interactive sync.

Compile success, a happy-path export, or object-upload success without actual
restore evidence is not completion evidence.

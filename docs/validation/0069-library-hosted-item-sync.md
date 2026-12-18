# Validation 0069: Library hosted item metadata sync

Date: 2026-12-18. This record covers the first client implementation of
Dutiva-hosted Library item metadata synchronization. It builds on validation
0068's encrypted dirty/exact-retry state and the already validated hosted
collection, object-upload, object-download and cache-repair slices.

## Implementation evidence

`LibraryCore::library_sync_metadata` now synchronizes the mixed
collection/item metadata feed. Collection writes are still admitted first
because item records carry collection membership. Item upserts are prepared
only after the object manifest they name is committed; delete tombstones do
not need object bytes. Recently deleted remains part of the encrypted item
upsert. Moving an item away writes an encrypted `remove` tombstone; deleting
it for good writes an encrypted `erase` tombstone. The server still receives
only ciphertext plus the opaque ids, revision, size and manifest data needed
for synchronization and quota.

Every item write is prepared inside the encrypted vault before first network
use with a random hyphenated operation id, exact base revision, random-nonce
ciphertext, record stamp and (for upserts) committed manifest id. An
uncertain network result retries that byte-for-byte operation. A server
conflict clears only the operation envelope; the next mutation/retry uses a
new operation id and the newly pulled server revision as its base.

Feed application is atomic with cursor advancement. A clean replica applies
an item record as `synced`, applies `remove` by moving the item back to
`device`, and applies `erase` by removing the item record. Dirty local desired
state is not overwritten; the server row becomes its base revision. A hosted
remove/erase tombstone cannot silently overwrite a dirty local upsert: sync
fails closed as `sync_conflict` before the shared cursor can skip it. An
explicit later delete can still be pushed as the person's destructive
resolution. General non-destructive item conflict UX remains unresolved
product policy and is not invented here.

Deleting a collection now dirties member item records in the same transaction,
because membership is part of the item record and replicas otherwise could be
asked to apply an item naming a collection they no longer have. Device-copy
edits after hosted removal no longer silently re-upload the item: only a
current `synced` place, including an explicit move back, can dirty an upsert.
If object bytes were already committed before first metadata admission, moving
away still writes a tombstone rather than discarding the only lifecycle
evidence those objects exist. Store migration 63 makes commit intent durable
before the first commit network call, so even a lost commit response cannot
make removal falsely decide that no server ciphertext may exist. Recently
deleted items remain eligible for object upload because their encrypted item
record is still an upsert while the retention window can restore them. A
definitive server refusal that the manifest named by an item upsert is stale
rotates object-upload evidence and clears the old session's commit intent, so
the next serialized pass re-uploads before preparing a fresh metadata write. Hosted object steps take the same core
sequence guard as metadata sync, and hosted item/upload evidence counts as
library content that blocks key adoption into a non-empty vault.

The public collection-sync name is now metadata sync:
`LibraryMetadataSync`, `library_sync_metadata` and `librarySyncMetadata`.
The Flutter bridge and UniFFI source and generated Kotlin/Swift outputs were
regenerated in the same working tree. The Library app's serialized hosted
pass now commits object transfer before metadata because the server admits an
item upsert only after the manifest it names.

## Validation

- `cargo test -p dutiva-core --features library`: 206 passed, 0 failed, 5
  explicitly input-dependent tests ignored.
- Focused fake-server regressions cover: waiting for committed objects;
  byte-for-byte exact retry; pull without object bytes; remove versus erase;
  collection-before-item ordering; conflict rebase under a replacement
  operation id; Recently deleted as an upsert; malformed item-feed fail
  closed; collection deletion dirtying member items; committed-object removal
  retaining tombstone evidence; device-copy edits not silently re-syncing;
  and a remote erase failing closed against a dirty local replica. Additional
  regressions cover first upload after Recently deleted, uncertain-commit
  removal evidence, stale-manifest rotation/re-upload, key-adoption blocking
  on hosted item/upload evidence, and preservation of a valid local chunk
  compression-generation length when a pulled record names the same plaintext
  chunk.
- `bash tool/backend_checks_local.sh library-deno`: 67 passed, 0 failed.
- Flutter Library analysis passed with no issues; Flutter Library tests
  passed 71/71.
- `python3 backends/library/supabase/tests/library_hosted_object_client.py`
  passed against disposable local Supabase, edge handlers and an
  S3-compatible object server. In addition to object upload/download evidence,
  the real core synchronized one item, a second vault/device pulled it as
  `synced`, and that second device downloaded and confirmed the same hosted
  object ciphertext.
- `dart run tool/check_docs.dart` passed.

Full `tool/gates.sh` passed on the final tree, including workspace Rust, product feature composition, shelf JPEG XL composition, Flutter analyze/tests, real-Chrome voice tests, static/backend contracts, generated-file checks and documentation validation.

## Boundaries

This is metadata synchronization, not release-complete hosted Library. It
does not expose hosted sign-in/sync UI, create a production project or bucket,
deploy anything, or merge the branch. Object recompaction orchestration,
device revocation/rename/replacement UX, recovery-envelope/second-device UX,
safe sign-out and physical-device/browser evidence remain open. Sparse-replica
orchestration also remains open: a remote `remove` moves a clean replica back
to `device` even when that device has not downloaded every chunk, because the
product rule for coordinated multi-device download-before-removal is not
established. This implementation does not invent that policy.

A committed upload manifest whose item metadata is never admitted still needs
a backend lifecycle design for object reclamation. The client now preserves a
tombstone when the person removes such an item and can rotate/re-upload after
a definitive stale-manifest refusal, but server-side reclamation of
committed-but-unadmitted objects is not claimed here. Non-destructive item
conflict resolution UX and same-name collection conflict policy also remain
unresolved product decisions; this implementation fails closed where silent
resurrection or overwriting would otherwise be possible.

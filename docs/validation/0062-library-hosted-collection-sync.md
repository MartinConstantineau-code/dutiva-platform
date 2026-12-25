# Validation 0062: Library hosted collection sync

Date: 2026-12-18. This record covers the first hosted metadata-sync vertical
slice: collections only, through the real Rust core, real `library-sync` edge
transport, disposable local Supabase, two encrypted vaults and two registered
device identities. It does not claim item metadata or object synchronization.

## Reproduced defect

Validations 0051 and 0052 proved the backend's conditional sync admission and
encrypted object path, and validations 0059–0061 proved hosted sign-in and
device registration/inventory. The client still could not synchronize even a
collection: every mutation remained only in the encrypted vault. A naive client
implementation would have been unsafe because hosted collection records use
random-nonced authenticated encryption, while the backend stores receipts even
for conflict outcomes. Regenerating a ciphertext after an uncertain network
effect, or rebasing a conflicted operation under the same operation id, would
violate exact retry and become a permanent `operation_conflict`.

## Implemented correction

- Store migration 60 adds dirty hosted collection state, a shared server-feed
  cursor, and durable operation envelopes inside the encrypted vault. Creating,
  renaming and deleting a collection mark that state in the same transaction as
  the visible mutation. Existing collections are backfilled dirty but are never
  sent until a member signs in, registers a device and explicitly runs sync.
- The core prepares one operation's random id, exact base revision, write kind,
  random-nonce ciphertext and record stamp durably before the first network
  call. `Offline` leaves the byte-for-byte operation unchanged for retry.
- Pulls consume the server feed in server-admission order. Collection records
  use the same sealed plaintext shape and compression envelope as Library's
  person-hosted records; transport ordering remains hosted-server order rather
  than the `own` route's device timestamps. A dirty local row is never
  overwritten by a pulled row; the pulled state becomes its new base revision.
- A conflict clears only the terminal operation envelope. After the newer
  server state is read, the retry is a replacement operation with a new id.
- A collection deleted before first server admission is resolved locally
  without manufacturing an unnecessary hosted tombstone, but only before any
  operation envelope exists. Once an envelope exists its first network effect
  is unknowable after an uncertain failure, so exact retry must settle it
  before the delete becomes a new server-ordered write. Item feed rows are not
  skipped: because the feed cursor is shared and item application is not yet
  implemented, the sync fails closed as `unsupported_sync_target` rather than
  advancing past them.
- `LibraryCore::library_sync_collections()` is exposed in both binding surfaces
  in the same commit, with generated Dart/Kotlin/Swift regenerated. Its name
  and documentation state the collection-only scope.

## Defect corrected during validation

The first full-workspace test run reproduced two implementation defects that
the narrower composition had hidden: migration 60 was applied while
`SCHEMA_VERSION` still said 59, making file-backed stores fail as
`schema_newer_than_app`; and one supposed invalid-base64 test vector was in
fact valid canonical base64. The schema version is now 60 and the vector now
exercises a truly invalid character, while nonzero padding bits remain
separately rejected. Review of the exact-retry state machine then exposed two
further state-boundary defects: deletion before first admission could discard
a prepared operation whose network effect was uncertain, and hosted sync state
was missing from the empty-vault check used by library-key adoption. Both are
corrected; hosted sync is also serialized because pull/push is one
server-ordered sequence. The JPEG XL feature composition then reproduced a
dead-code defect because the not-yet-used hosted item record shape had been
moved into a feature wider than its only implementation; the item shape is
back with the `own` implementation until hosted item sync actually shares it.

## Regression evidence

Commands run locally on 2026-12-18:

- `cargo test -q -p dutiva-core --no-default-features --features library
  hosted_collection`: passed, 10/10. Covered initial push, exact uncertain
  retry, session renewal, a newer local mutation surviving an uncertain older
  write, preservation of a prepared uncertain write across deletion, remote
  upsert and delete application, idempotent re-pull, conflict/rebase with a
  new operation id, tamper fail-closed recovery, refusal to skip an item row,
  deletion before first admission, and adoption's empty-vault boundary.
- Canonical base64 inverse tests passed, including whitespace rejection and
  non-zero padding-bit rejection.
- `cargo clippy -q -p dutiva-core --no-default-features --features library
  --all-targets -- -D warnings`: passed.
- Migration-60 backfill regression evidence passed directly: an existing
  collection becomes dirty with its preserved mutation stamp while the feed
  cursor remains zero.
- Full workspace `cargo test -q`: passed, 993/993 in `dutiva-core`; only the
  five pre-existing explicit external-input/measurement fixtures were ignored.
- The JPEG XL composition passed its required Clippy and test gate after the
  item-record placement correction.
- `tool/check_product_features.sh`: passed, including native, wasm and bridge
  product-feature compositions.
- `backends/library/supabase/tests/library_hosted_client_auth.sh`: passed after
  disposable `supabase db reset`. The test used real local Supabase Auth and
  Mailpit for the first interactive sign-in, registered two distinct devices in
  two independently encrypted vaults holding the same library key, pushed a
  collection from the first, pulled it on the second, renamed it on the second
  and pulled the rename on the first, then deleted it on the first and pulled
  the tombstone on the second. Because GoTrue correctly rate-limits repeated
  email links for one account, the second vault copied the already proven test
  session after the interactive path; this is validation harness setup, not the
  missing production recovery-envelope flow.
- `cargo check -q -p dutiva_bridge --no-default-features --features library`
  and `cargo check -q -p dutiva-uniffi --no-default-features --features
  library`: passed.
- Flutter bridge generation completed and canonicalized seven shared type
  groups. UniFFI was built with its normal feature set before Kotlin/Swift
  generation; generation completed (local ktlint/swift-format binaries remain
  unavailable, as before).

`tool/gates.sh` completed with `== all gates passed` on the final code,
including the real-Chrome browser speech suite. The disposable local Supabase
client script was also rerun on the final code and passed its ignored live test
(1/1) after a full database reset. No skipped test is counted as passed.

## Boundaries and remaining defects

- This is not full Library metadata sync. Item records require object upload,
  committed manifests and their own client orchestration; object download,
  deletion and hosted recompaction also remain unimplemented.
- The mixed-feed fail-closed boundary is correctness-preserving but not a
  release shape: once item rows can exist, collection sync cannot proceed until
  item application lands.
- A remote collection whose name case-insensitively matches a different local
  collection currently fails closed as `name_taken` rather than violating the
  local invariant. The product conflict-resolution rule for concurrent same-name
  collections remains unresolved; this slice does not invent one.
- There is still no production Supabase project, B2 bucket, deployed function,
  production migration or launch authorization. The Library app still has no
  hosted sign-in/device/sync UI.
- The second-device validation shares the correct library key by construction;
  the hosted recovery-envelope cryptographic client flow remains the missing
  production path for obtaining it on a new device.
- Auth-user deletion, erasure-receipt retention/purge, device revocation,
  rename/replacement semantics and safe Library sign-out remain open.

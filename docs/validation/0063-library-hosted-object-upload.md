# Validation 0063: Library hosted object upload

Date: 2026-12-18. This record covers the hosted object-upload client slice:
manifest preparation, deterministic chunk declaration, signed object upload,
completion evidence and idempotent commit through the real Rust core. It does
not claim hosted item metadata sync, object download, deletion orchestration,
hosted recompaction or release-ready Library sync.

## Reproduced defect

Validation 0062 synchronized collections only. A `synced` item still had no
client path for putting its ciphertext chunks into the hosted object ledger, so
no item record could honestly reference a committed manifest. A direct naive
implementation would also have been unsafe: `open_upload` is exact only under
its random operation id, chunk declarations are byte-length exact, presigned
PUTs are external capabilities, and a lost upload/completion/commit response is
indistinguishable from a request that never arrived.

## Implemented correction

- Store migration 61 adds durable hosted upload sessions and per-chunk local
  completion evidence inside the encrypted vault. The random operation id is
  written before `open_upload` can first reach the network. The server's
  manifest and object ledger remain authoritative; local rows coordinate exact
  retry only. Those rows intentionally do not cascade with `shelf_items`:
  deleting mutable item state must not erase evidence of an upload whose
  network effect is uncertain.
- The core derives each item's deterministic unique chunk set and sealed-byte
  total from its current `shelf@2` manifest, deduplicating repeated chunk ids
  inside the item. Declarations are sent in deterministic batches of at most
  512.
- `library_hosted_uploads()` prepares manifests and names the sealed chunk
  files still needing completion evidence. `library_hosted_put()` first proves
  the app-supplied ciphertext opens to the keyed chunk id its file name claims;
  corrupt bytes are never certified to the hosted ledger. `commit_upload` is
  idempotent and retried under the same manifest after uncertainty.
- Presigned object URLs are confined before use to HTTPS, or plaintext HTTP
  only at loopback/private addresses used by the reviewed disposable object
  service. Userinfo, fragments, malformed authorities, non-default schemes and
  plaintext public HTTP are refused before ciphertext is sent.
- A terminal `manifest_expired`/not-open refusal is the only condition that
  rotates a session, and it rotates the whole session under a new operation id;
  the already-sent operation is never mutated. A lost commit response no longer
  takes that path: full local declaration evidence skips redeclaration so the
  idempotent commit itself can be retried.
- Recompaction now refuses chunks referenced by `synced` items until hosted
  rewrite orchestration exists. Otherwise a rewrite could change sealed length
  after a byte-exact declaration or bypass the server rewrite flow.
- `LibraryCore::library_hosted_uploads`, `library_hosted_put` and
  `library_hosted_commit_uploads` are exposed in the Flutter bridge and UniFFI
  in the same commit, with generated Dart/Kotlin/Swift regenerated. The Library
  app's `hostedObjectSync` is the thin byte carrier: it reads only the files
  the core names and hands back ciphertext it cannot interpret.
- `backends/library/supabase/tests/library_hosted_object_client.py` is a
  reproducible disposable integration drill. It runs local Supabase Auth and
  PostgREST, source edge handlers, a pinned S3-compatible object server and a
  loopback proxy that routes only Library's function paths, then drives the
  real core. `tool/backend_checks_local.sh library-supabase` now includes it.

## Defects corrected during validation

Regression tests reproduced several client state-machine defects before they
were committed. First, a lost commit response was routed back through
declaration; because the real backend correctly refuses declarations on a
committed manifest, that would have rotated away from the very commit needing
retry. Second, “no local chunk rows” was briefly conflated with “all chunks
complete,” leaving a fresh upload looking ready before declaration. Declaration
rows are now written only after deterministic server declaration succeeds, and
their complete presence is the skip condition. Third, exact retry of an
`open_upload` operation whose expired manifest had already been swept to
`aborted` was treated as a malformed response rather than terminal evidence;
the client now rotates only that terminal session under a new operation id.
Review of the object URL boundary also reproduced fragment acceptance in the
first parser; fragments are now refused outright. Full feature composition
caught two further defects before commit: the private-address helper was not
compiled into shelf-only cores, and `shelf_set_place` was still gated on the
optional `own` client even though `synced` placement is part of the base shelf.
Migration 61 initially cascaded upload evidence with item deletion; the rows
now survive deletion so exact-retry evidence cannot be erased with mutable
item state.

## Regression evidence

Commands run locally on 2026-12-18:

- `cargo test -q -p dutiva-core --no-default-features --features library
  hosted_`: passed, 23/23 with two explicit external-input/live fixtures
  ignored and not counted. Covered declaration/commit idempotence, exact
  open-upload retry including a swept `aborted` manifest, deterministic
  uncertain PUT retry, deduplicated uncertain completion retry, uncertain
  commit retry, terminal manifest rotation, corrupt-byte refusal before
  network, recompaction protection, and presigned URL confinement.
- `cargo test -q -p dutiva-core --no-default-features --features library`:
  passed, 182/182 with the five explicit external-input/live fixtures ignored
  and not counted.
- `cargo clippy -q -p dutiva-core --no-default-features --features library
  --all-targets -- -D warnings`: passed.
- `python3 backends/library/supabase/tests/library_hosted_object_client.py`:
  passed. The real core signed in through local Supabase Auth/Mailpit,
  registered a device, imported a file, marked it `synced`, opened/declared a
  manifest through the source edge handler, PUT ciphertext through signed URLs
  to the disposable S3-compatible service, completed every chunk, committed
  once, and verified repeat commit/upload passes were idempotent.
- `store::tests::migration_61_upload_evidence_survives_item_deletion` passed:
  after migration from version 60, deleting the mutable item row does not
  cascade away the durable upload operation or chunk evidence.
- Flutter library analysis passed. The focused app test `hosted object sync
  carries only the sealed chunks the core names` passed, proving the app moves
  only named ciphertext files and leaves missing device bytes queued.
- Flutter bridge generation completed and canonicalized seven shared type
  groups. UniFFI was built with its normal feature set before Kotlin/Swift
  generation; generation completed (local ktlint/swift-format binaries remain
  unavailable, as before).
- `tool/check_product_features.sh` and `dart run tool/check_docs.dart`: passed.

- `tool/gates.sh`: passed in full after the final corrections, including
  formatting; workspace Clippy; 1004/1004 core tests with six explicit
  external-input fixtures ignored and not counted; native/wasm product feature
  composition; JPEG XL composition and tests; local-voice composition; every
  Flutter app's format/analyze/test cycle; real-Chrome browser speech tests;
  documentation, migration, request-envelope, CI-contract, generated-file,
  wording, PWA and voice-build checks. `cargo deny` remains the script's
  explicitly optional unavailable-tool skip, not a passed test.

## Boundaries and remaining defects

- This is not full hosted item sync. Item records, downloads, deletion,
  recompaction rewrite orchestration, expiry/abort recovery beyond terminal
  rotation, and cross-device behavior remain unimplemented.
- Committed objects can exist before item metadata admission. Until item sync
  and deletion orchestration land, moving/deleting `synced` items is not a
  release-safe lifecycle even though local placement now permits marking items
  `synced` for this client slice.
- The Library app still has no hosted sign-in/device/sync UI and does not
  invoke `hostedObjectSync` automatically; this slice supplies and validates
  the client mechanism required by item sync.
- There is still no production Supabase project, B2 bucket, deployed function,
  production migration or launch authorization. The S3-compatible container is
  not evidence of B2 behavior.

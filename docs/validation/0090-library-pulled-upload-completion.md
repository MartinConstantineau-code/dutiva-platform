# Validation 0090: Library pulled-item upload completion

Date: 2026-12-19. This record covers the hosted-sync completion defect exposed
by real two-profile Chromium validation of a replacement device syncing a
multi-chunk item back to the first device. It uses only disposable local
Supabase/object-store infrastructure and synthetic content. It does not claim
production deployment, production migration evidence, physical-device evidence,
or merge.

## Reproduced defect and root cause

In the browser drill, the receiving device pulled the multi-chunk item and
later opened/downloaded it byte-exactly, yet six manual hosted sync passes still
reported that encrypted files were waiting. The clean-run network evidence
showed metadata feed traffic but no object download during those sync passes;
downloads happened only when the person opened the item.

A focused Rust reproduction then failed before the correction: after one vault
pulled a sealed hosted item record without object bytes,
`library_hosted_uploads()` returned an upload job for that clean pulled item.
Root cause: object-upload preparation scanned every synced item rather than only
items with local metadata work or unfinished upload evidence. The receiving
device therefore created a duplicate upload manifest for ciphertext the server
had already committed. Because its chunk files were remote-only and no byte-less
completion path existed, that duplicate manifest could remain forever
incomplete even though the server ledger already contained every object.

A second root cause boundary accompanied it: clients which had already created
those duplicate sessions carried them in the encrypted vault with no distinction
from uncertain work, and a receiving device which later edited pulled metadata
still needed a safe way to name a committed manifest without downloading or
re-uploading every ciphertext chunk first.

Live validation then exposed a third, server-side defect. Once a chunk had been
recompacted, deletion evidence for its superseded object generation still uses
that same keyed chunk id. Sync admission joined that evidence by chunk id alone,
so a receiving device's later metadata write was refused as `chunk_deleting`
even though the ledger's current rewrite generation was live and not deleting.
The storage path already had a current-generation deletion test; sync admission
had not been aligned with it.

## Implemented correction

- Hosted object-upload preparation now scans only synced items whose local
  hosted metadata state is dirty or which already carry unfinished upload
  evidence. A clean pulled item is not re-admitted merely because this device
  received it, so no duplicate server manifest is created for passive sync.
- Store migration 67 retires only clean, uncommitted upload sessions with no
  durable commit intent. Dirty sessions remain because their metadata write
  still needs them; sessions with commit intent remain because their network
  effect is uncertain and exact retry must resolve them. Open duplicate server
  manifests left without commit intent expire under the existing server
  lifecycle instead of becoming independent object evidence.
- Backend migration `20261219010000_library_generation_deletion.sql` makes
  sync admission use the same generation-aware deletion test as the storage
  path. A pending deletion for a superseded generation no longer blocks the
  live rewrite generation; pending deletion of the current generation still
  fails closed as `chunk_deleting`.
- `LibraryCore::library_hosted_complete_present(item, name)` is the new core
  primitive for a chunk this device does not hold. It asks the hosted server
  ledger whether the declared chunk object is already present and records local
  manifest completion only from that authoritative answer. It returns `false`
  when the object is absent, never certifies local possession, and does not
  bypass later end-to-end authentication: a downloaded object still must open
  under the library key before use.
- Library's byte carrier uses that primitive only when reading the named local
  chunk file fails. When the device does hold bytes, the existing path still
  proves those exact ciphertext bytes open to their keyed chunk id before
  signing, uploading, or completing them.
- The Flutter bridge and UniFFI expose the new facade method in the same
  commit, with Dart, Kotlin and Swift generated surfaces regenerated.

## Regression and integration evidence

Commands ran locally on 2026-12-19 unless noted:

- Pre-fix focused Rust reproduction failed with a one-item upload job whose
  chunk list contained the pulled item's remote-only chunk where no such job
  should have existed for clean metadata.
- Post-fix `cargo test -q -p dutiva-core --features library
  hosted_item_pull_applies_a_sealed_record_without_object_bytes` passed. In a
  shared fake hosted backend it proves clean pull creates no duplicate upload
  job, a later receiving-device metadata edit does require a committed
  manifest, byte-less server-ledger completion finishes every missing chunk,
  no object PUT is repeated, commit exact-retries to an empty queue, and the
  edited metadata pushes.
- `cargo test -q -p dutiva-core --features library
  hosted_complete_present_is_false_until_the_server_ledgers_the_chunk` passed,
  proving the byte-less path returns `false` before server object evidence and
  `true` after it.
- Pre-fix disposable `library-sql` replay failed at the new regression with
  exactly `chunk_deleting` when only the superseded generation was pending
  deletion. Post-fix, that regression requires admission to apply, while a
  deletion row for the ledger's current rewrite generation must still raise
  exactly `chunk_deleting`.
- `cargo test -q -p dutiva-core --features library migration_67` passed,
  proving migration 67 removes only clean/no-commit-intent duplicate sessions
  and preserves dirty, commit-intent and committed evidence.
- `cargo test -q -p dutiva-core --features library
  hosted_rewrite_blocks_object_upload_shape_until_completed` passed. It now
  proves both halves of the corrected boundary: a clean admitted item is not
  re-admitted, while a later dirty item still cannot certify byte lengths
  until its pending hosted rewrite completes.
- `cargo clippy -p dutiva-core --no-default-features --features library
  --all-targets -- -D warnings` passed.
- `cargo test -q -p dutiva-core --features library` passed 266/266 counted
  tests with 5 existing environment-gated or optional-input tests explicitly
  ignored and not counted.
- Focused Flutter regression `hosted object sync completes a missing chunk
  already ledgered by another device` passed. It proves the workspace asks the
  core to complete the missing ledgered chunk instead of uploading bytes, then
  commits metadata and reports the pass complete. `flutter analyze` reported no
  issues and the full Library app suite passed 123/123.
- `dart format` over the edited Dart files and `git diff --check` passed.

- `python3 backends/library/supabase/tests/library_hosted_object_client.py`
  passed against disposable local Supabase/PostgREST/edge/object-store
  infrastructure. The live test proves clean pull creates no upload job, a
  receiving-device metadata edit creates exactly one manifest, every missing
  chunk completes from the server ledger, commit and metadata admission pass,
  and the rewritten object still downloads/authenticates byte-exactly.
- Canonical `bash tool/backend_checks_local.sh library-sql` passed after the
  generation-deletion correction, including all SQL suites, migration rollback,
  quota races and sync races. The generation regression passed both directions:
  obsolete-generation deletion admitted and current-generation deletion raised
  `chunk_deleting`.
- `python3 backends/library/supabase/tests/library_supabase_e2e.py` passed:
  local reset/auth, device identities/rename/revocation, recovery envelope,
  resumable upload, second-device decrypt, export, erasure and end-to-end
  completion. The first attempt hit only a disposable loopback port collision
  from a stale test object server; after that environment process was stopped,
  the unmodified test passed.
- A fresh real two-profile headed-Chromium validation passed 44 applicable
  assertions out of 45, with the remaining real-403 assertion not applicable to
  this recovery path. The receiving device's first manual sync before any
  open/download reached done (`sync_tries_a_download = ["done"]`,
  `sync_completed_before_open = true`); after a metadata edit while chunks were
  remote-only the next sync also reached done; object writes stayed 19 before
  and after that edit (`objects_reuploaded_after_edit = 0`); the final download
  was byte-exact at 2,109,552 bytes with sha256
  `300d8e410e909c5cef67caaa43f17e938b74b7d8cc853fb3830da8b066cb09e0`; and the
  French completion copy was exactly `La synchronisation chiffrée est à jour.`
  There were zero console errors, zero page errors and zero app/API failures;
  static font aborts were Chromium cancellation noise. Browser artifacts:
  `/home/ubuntu/screencasts/rec-48e634b2-2002-4010-956c-744e1d5d7a1e/rec-48e634b2-2002-4010-956c-744e1d5d7a1e-edited.mp4`,
  `/tmp/library-multichunk-e2e/evidence.json`,
  `/tmp/library-multichunk-e2e-evidence.zip`, and screenshots under
  `/tmp/library-multichunk-e2e/`.
- The Chromium run's flattened-text omissions and typography/scanner internals
  were inspected visually and classified as extraction/scanner artifacts, not
  product defects. The disposable edge stack again required the documented
  `supabase functions serve --env-file` environment workaround; that tooling
  detail was not treated as product evidence.

Final full-tree `tool/gates.sh` evidence completed after those focused and
integration checks: workspace Rust passed 1089/1089 counted tests with 6
pre-existing ignored tests, the JPEG XL composition passed 220/220 counted
tests with 6 ignored, the speech composition passed 16/16 counted tests with 7
ignored, `cargo deny --workspace check advisories bans sources` reported
`advisories ok, bans ok, sources ok`, `check_docs` was clean across 255
Markdown files, every app/package analysis and test suite passed (including
Invest 181/181, HR 140/140, Press 69/69, Ops 99/99, Sentinel 46/46, Careers
42/42, Library 123/123 and Wellness 588/588), the real-Chrome browser speech
suite passed 5/5, and the run ended `== all gates passed`. The complete
transcript is `/tmp/gates-library-completion.out`.

## Boundaries

The server ledger remains ciphertext-only: it learns opaque chunk ids, sizes,
timestamps and object metadata required for quota/sync, never plaintext or the
library key. Byte-less completion does not mean the receiving device possesses
or has plaintext-authenticated the chunk; it means the server already ledgers
the ciphertext object. Any later read still authenticates end to end under the
library key. This slice does not implement QR transfer, physical-device proof,
production/B2 evidence, or merge.

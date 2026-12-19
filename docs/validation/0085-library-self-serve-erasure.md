# Validation 0085: Library self-serve hosted erasure

Date: 2026-12-19. This record covers Library's self-serve hosted account
erasure path from the destructive bilingual client action through the core's
exact-retry server operation, device vault wipe, cryptographic rekey, external
sealed-file deletion and honest incomplete states. It builds on validation
0084's local backend Auth-erasure completion. It does not claim a production
Supabase project, production object bucket, deployment, production migration,
or merge.

## Reproduced defects and root causes

1. Before this slice, the generic vault wipe did not delete Library's shelf or
   hosted-sync tables. Focused hosted-erasure regressions established that rows
   and registration/sync evidence survived a supposedly wiped vault. The root
   cause was an incomplete hand-maintained table list in `Store::wipe`.
2. Reviewing that fix exposed the same class of defect across products:
   assistant proposals, privacy state, money feelings and vault topic tables
   were absent from the same hand-maintained wipe list. A mutation check that
   removed `DELETE FROM agent_proposals;` made the new schema-enumerating
   regression fail exactly with `left: ["agent_proposals"]`.
3. Crypto-shredding the SQLCipher vault was not enough: a cached plaintext
   manifest, a waiting device-transfer secret, rewrite handoff state and the
   person-owned object client could remain in process memory after the erased
   library was rekeyed. A mutation check with the new cleanup lines removed
   failed exactly on the surviving transfer secret and plaintext-manifest
   cache.
4. Library ciphertext chunk files live outside the SQLCipher vault, so deleting
   database rows alone could not remove the encrypted bytes the app keeps on
   the device.

## Implemented correction

- `Store::wipe` now uses one explicit batch covering every product table in the
  final migrated schema, including Library shelf/hosted tables and the
  previously omitted cross-product personal-data tables. A schema-enumerating
  regression requires every final user table to be named, while FTS5 shadow
  tables remain owned by their virtual table.
- `library_erase_account` is exposed through the core facade, the Flutter
  bridge and UniFFI in the same change, with generated code regenerated. The
  durable random operation id is written before first network use and is reused
  exactly after an uncertain effect. The core accepts only the backend's strict
  erasure response shape.
- Hosted metadata, object, device and transfer work is serialized across the
  network operation and wipe. Open imports/streams refuse before any network
  effect with `busy`; a pre-commit refusal or uncertain network effect forgets
  nothing.
- Once the server commits or accepts erasure, the core signs out, wipes the
  vault, clears a waiting transfer secret, plaintext manifests, rewrite
  handoff state and the person-owned object client, then rekeys the empty
  SQLCipher store under a fresh random library key using the interrupted-key
  adoption probe path. `Rejected("delete_incomplete")` is honest post-commit
  cleanup state, never uncertainty about whether erasure began.
- The Library workspace persists the fresh key bytes through the platform key
  store, invokes the ordinary sealed-file deletion sweep so now-orphaned
  ciphertext files are deleted, clears opened plaintext/piece/thumbnail state,
  and verifies that no items, collections, deleted rows, files, auth session or
  registration evidence remain before showing success.
- The active hosted screen exposes a destructive bilingual Delete account and
  library action after device inventory. Its confirmation states the local
  consequences and that copies in the person's own storage, on another device,
  exported or opened outside Library are not deleted there. Distinct bilingual
  outcomes cover complete erasure, server cleanup still finishing, and device
  cleanup still incomplete.

## Regression and integration evidence

Commands and checks run locally on 2026-12-19 unless noted:

- Mutation sensitivity: with the in-memory cleanup lines removed, the focused
  regressions failed exactly on a surviving transfer secret and plaintext
  manifest cache. With `DELETE FROM agent_proposals;` removed, the wipe schema
  contract failed exactly with `left: ["agent_proposals"]`.
- `cargo test -q -p dutiva-core --no-default-features --features library hosted_ --lib`
  passed 82/82 applicable tests (2 existing optional-input tests ignored and
  not counted). This includes finished erasure wiping/rekeying, pending and
  post-commit failure honesty, import busy refusal, pre-commit refusal,
  uncertain exact retry, bearer-operation retry after session loss, plaintext
  manifest cleanup, transfer-secret cleanup and own-client cleanup.
- `cargo test -q -p dutiva-core --lib store::tests::wipe_batch_names_every_product_table`
  passed; the test also executes the wipe batch so missing-table regressions
  fail rather than passing as a name-only check.
- `cargo clippy -p dutiva-core --no-default-features --features library --lib --tests -- -D warnings`
  passed.
- `cargo clippy -p dutiva-core --target wasm32-unknown-unknown --no-default-features --features library --lib --tests -- -D warnings`
  passed.
- `python3 backends/library/supabase/tests/library_hosted_object_client.py`
  passed with `LIBRARY HOSTED OBJECT CLIENT PASSED` and `LIVE_RC=0` against the
  disposable local Supabase/edge/object-server stack after the final core
  memory-cleanup change. This includes the real-core erasure crypto-shredding
  drill: the key changes, the session is gone, registration and rows are gone,
  the old refresh token is rejected, and reopening the rekeyed empty vault
  shows no items.
- Flutter validation in `apps/library`: `flutter test` passed 117/117 and
  `flutter analyze` reported no issues. Widget coverage includes complete
  erasure/file deletion/key persistence, server-cleanup incomplete honesty,
  device-cleanup incomplete honesty, key-persistence failure honesty,
  pre-commit refusal, busy refusal, uncertain retry and bilingual confirmation.
- Real headed-Chromium delta validation at phone size passed 16/16 browser
  assertions. It verified the destructive action and lengthened English/French
  confirmation copy without horizontal overflow or clipping, destructive red
  styling (`#9A3B2E`, the light-theme negative token), cancellation preserving
  the session, and the English happy path returning to email sign-in with an
  empty library. There were zero application/API/console/page failures. The
  recording is `/home/ubuntu/screencasts/library-erase-delta-phone/rec-49d27d67-664d-4f0c-96f1-b08e018861eb-edited.mp4`;
  key screenshots and evidence are under `/tmp/library-erase-delta-e2e/` and
  `/tmp/library-erase-delta-evidence.zip`.
- The same browser validation run reported the backend/static suites still
  green on this tree: Deno 74/74, all 11 Library PostgreSQL/RLS suites, edge
  configuration 2/2, UniFFI check, product surface/feature composition, and an
  OSV scan of 847 packages with no known vulnerabilities.
- `dart run tool/check_docs.dart` passed (`249 Markdown files`), Dart formatting
  passed with zero changed files, and `git diff --check` was clean.
- Full `tool/gates.sh` evidence is recorded in the final commit evidence only
  after the exact final tree passes; no interrupted gate run is counted.

No skipped or environment-gated test is counted as passed.

## Boundaries

This is disposable local-stack evidence only. There is no production Supabase
project, B2 bucket, deployment, production migration or merge. Physical B2
hidden-version/lifecycle behavior and physical-device keystore behavior remain
unproven.

At the commit this record validated, the flow still required an active
registered device; that boundary was a defect corrected after this record. A
signed-in unregistered, incompatible or key-lost vault now keeps the same
self-serve erasure path, with only the verified member session required.
Copies already in the person's
own storage, on other devices, exported or opened outside Library are not
deleted and are disclosed in the confirmation.

SQLCipher rekeying and the platform key store are separate writes. A process
killed between them can leave the already-wiped empty vault unopenable. That is
fail-closed cleanup state, not recovery of erased content; starting fresh
removes the empty copy and unfinished server erasure remains server-owned or
can be erased again after sign-in.

The browser delta did not re-exercise the French server-incomplete path, OPFS
sealed-file sweep, server-side Auth deletion query, exact-retry backend edge
cases, tablet/desktop widths, or the device-cleanup-incomplete browser copy;
those remain covered by the stated widget, Rust, backend/live and prior browser
evidence rather than by the delta browser run.

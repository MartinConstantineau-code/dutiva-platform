# Validation 0083: Library large uploads on metered networks

Date: 2026-12-18. This record covers ADR-0028 decision 8 for Dutiva-hosted
encrypted sync: chunk uploads for anything over 100 MB use Wi-Fi or another
unmetered connection first unless the person says otherwise. It does not claim
production deployment, physical-device evidence, or a cellular-browser drill.

## Reproduced defect

Before the correction, the widget regression `a large hosted upload waits on a
metered network without blocking a small item` failed: with the device fake
reporting a metered network, both `large.chunk` and `small.chunk` were handed
to the fake core's object-upload sink. The workspace never supplied network
state to the core's hosted chunk-write primitive, and the core had no large
upload policy to enforce.

## Implemented correction

- `ShelfSettings` now carries the per-device consent
  `large_uploads_on_metered`, stored in the encrypted vault's `meta` rows. No
  store schema migration is required and the consent is not synchronized to
  another device.
- `LibraryCore::library_hosted_put(item, name, bytes, unmetered)` receives the
  app's current network answer. For a synced item strictly over 100,000,000
  decimal bytes, a metered answer stops with stable `InvalidShelf`
  `large_upload_waits` before chunk signing or object network use unless that
  consent is on. Exactly 100,000,000 bytes is not "over 100 MB". Small items
  continue on the same network.
- Library's byte carrier reads the Network Information state it already uses
  for device maintenance, skips the rest of a refused large item, keeps the
  pass honest as incomplete, and continues unrelated jobs. The minute device
  maintenance timer retries deferred work when the network becomes unmetered;
  turning the setting on also starts a retry.
- Settings has the bilingual per-device control. Manual hosted sync says large
  files are waiting for Wi-Fi or another unmetered connection rather than
  reporting encrypted sync up to date.
- The Flutter bridge and UniFFI expose the changed/added facade methods in the
  same commit, with Dart, Kotlin and Swift generated surfaces regenerated.

The boundary is deliberate: this is the chunk/object network rule for
Dutiva-hosted encrypted sync. Tiny manifest/control envelopes can still be
prepared as part of sync, and an already-started chunk cannot be recalled if
the network type changes mid-request. The person's own S3-compatible storage
remains their own network/policy choice.

## Regression evidence

Commands run locally on 2026-12-18:

- Pre-fix widget regression failed with
  `['large.chunk', 'small.chunk']` where only `['small.chunk']` was permitted.
- Post-fix focused widget regressions passed:
  - a large hosted upload waits on metered without blocking the small item;
  - the deferred upload retries when the network becomes unmetered.
- Settings regressions passed in English/phone/light and French/laptop/dark:
  the control is visible, starts off, and toggles the core setting in both
  directions.
- `cargo test -p dutiva-core --features library
  hosted_large_uploads_wait_for_metered_permission`: passed. It proves no
  chunk sign/PUT/completion network call for the over-threshold item on a
  metered network, an independent small item still uploads, explicit consent
  permits the large item, and the exact decimal boundary remains allowed.
- `cargo test -p dutiva-core --features library hosted_`: passed, 74/74 with
  the 2 existing environment-gated Supabase tests explicitly ignored rather
  than counted.
- `cargo clippy -p dutiva-core --no-default-features --features library
  --all-targets -- -D warnings`: passed.
- Flutter analysis in `apps/library`: passed with no issues.
- `flutter test` in `apps/library`: passed, 109/109.
- `cd apps/invest-wear && ./gradlew :core-check:test` with Java 25 and the
  freshly built all-product UniFFI library: build successful; the committed
  Kotlin generated surface compiles against the real core.
- `dart run tool/check_docs.dart`: clean across 248 Markdown files.
- `dart run tool/fr_review.dart`: regenerated 5923 strings after the new
  bilingual copy.
- `git diff --check`: passed after selective whitespace cleanup of newly
  generated UniFFI lines.
- `bash tool/backend_checks_local.sh library-supabase` with the reviewed
  disposable Supabase/object-server toolchain: passed (`SUPABASE_RC=0`),
  including local Auth/PostgREST/edge/device/rename/upload/export/erasure and
  the real-core hosted object client drill. This is integration no-regression
  evidence; the metered decision itself is enforced before server contact and
  is therefore proven by the core/workspace regressions above.
- Final `tool/gates.sh` completed with `== all gates passed`. Its workspace
  Rust suite passed 1066/1066 counted tests with the 6 existing
  external-input/measurement fixtures explicitly ignored and not counted; its
  Library Flutter suite passed 109/109; and formatting, Clippy/feature
  matrices, native/WASM/JPEG-XL/local-voice composition, every app/package
  analysis/test, the real-Chrome browser voice regression, binding-generation
  checks, documentation/static contracts and the dependency scan all ran in
  that pass.

No skipped or environment-gated test is counted as passed.

## Boundaries

Swift compilation remains unrun because no Swift toolchain is installed on this
Linux machine; the generated Swift surface is committed for parity. Chromium's
desktop Network Information implementation does not expose a cellular type, so
this record does not claim a real cellular-browser automation drill. There is
still no production Supabase project, object bucket, deployment or merge.

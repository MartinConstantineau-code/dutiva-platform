# Validation 0087: Library hosted device revocation

Date: 2026-12-19. This record covers exact-retry revocation of a Library hosted
device registration across the database, edge, core, both binding surfaces and
the Library app. It does not claim a production Supabase project, production
object bucket, deployment, production migration, or merge.

Revocation here is access-control and inventory housekeeping for the current
registration only. It is not key-compromise remediation: device ids are
client-generated, Supabase Auth sessions are account-level, and hosted devices
share the library key. It does not erase files already on the target device,
delete ciphertext objects, revoke the Auth session, or rotate/replace the
library key.

## Reproduced defect and root cause

Before implementation the inventory schema already carried `revoked_at`, but no
reviewed rate action, service primitive, edge action, core operation, binding or
UI existed. A focused edge regression received HTTP 400 because `revoke_device`
was an unknown action, and the inactive-caller regression also received HTTP
400 rather than the required HTTP 403 `device_not_registered` boundary.

While adding the core regression, the first implementation hung before its
first network call. The root cause was a store mutex guard produced in a Rust
`match` scrutinee remaining alive while the arm attempted to lock the same
store again. The operation construction was changed to read the existing value
in a separate block before matching. The same risky shape in device rename was
corrected at the same time; no claim is made that the shipped rename path had
been observed deadlocking.

## Implemented correction

- Migration `20261219000000_library_device_revocation.sql` adds
  `revoke_device` to the reviewed rate-limit actions and device-operation
  actions, then adds service-only `shelf_revoke_device`. The account row lock
  serializes device mutations; exact retry returns `replayed`, operation/payload
  mismatch returns `operation_conflict`, and a distinct operation for an
  already revoked target returns `device_revoked`.
- `library-sync` accepts `revoke_device` only after the active-caller device
  boundary, canonicalizes UUIDs, rate-limits the action, sends a canonical
  payload fingerprint and passes through only `revoked`/`replayed` outcomes.
- The core exposes `library_revoke_device`. It refuses a malformed target and
  self-revocation, requires this device's completed registration, serializes
  device mutations, stores a random operation id in the encrypted vault before
  the first send, renews an expired session once, replays the same operation
  after uncertainty, and clears only definite pre-commit refusals.
- Flutter bridge and UniFFI expose the same operation in this commit with
  generated code regenerated.
- The hosted device inventory shows a destructive revoke action only for
  another active device. The bilingual confirmation states the exact limits:
  no erasure of files already on the device, no Auth-session revocation and no
  shared-key change. Cancellation is non-destructive; failures stay in the
  dialog for retry; revoked rows remain visible without rename/revoke actions.
- Documentation no longer lists revocation as open. Device replacement/key
  rotation and the hosted recovery-envelope format remain open separately.

## Regression and integration evidence

Commands and checks run locally on 2026-12-19 unless noted:

- Focused pre-fix backend regression reproduced the HTTP 400 failures above;
  after implementation `library-sync/router.test.ts` passed 25/25.
- Full Library Deno validation passed 77/77.
- `bash tool/backend_checks_local.sh library-sql` passed with
  `LIBRARY SYNC RACE PASSED`, including first revocation, exact retry replay,
  operation conflict, already-revoked/missing-device/account refusals,
  service-only execution, migration inclusion, rollback coverage and the
  concurrent exact-retry race. An earlier same-day invocation exited 2 with an
  empty log before output; rerunning the unchanged canonical command passed,
  so that invocation is treated as an environment failure and is not counted
  either as product evidence or as a product defect.
- `python3 backends/library/supabase/tests/library_supabase_e2e.py` passed with
  `LIBRARY SUPABASE DEVICE REVOCATION PASSED` and `LIBRARY SUPABASE END TO END
  PASSED`: exact retry replayed, operation reuse conflicted, the revoked device
  identity received HTTP 403 `device_not_registered`, export retained the row
  with `revokedAt`, and the rest of the hosted storage/sync/export/erasure
  drill passed.
- Focused core revocation tests passed 3/3: durable operation shape, exact
  uncertain-effect recovery after vault reopen, and no blockage after a
  definite pre-commit refusal.
- `cargo test -q -p dutiva-core --no-default-features --features library --lib`
  passed 257/257 applicable tests; 5 existing ignored tests were not counted.
- Native and WASM focused clippy passed with `-D warnings`:
  `cargo clippy -q -p dutiva-core --no-default-features --features library --lib --tests`
  and the same target/features for `wasm32-unknown-unknown`.
- `python3 backends/library/supabase/tests/library_hosted_object_client.py`
  passed with `LIBRARY HOSTED OBJECT CLIENT PASSED`. The real core, disposable
  Supabase/edge services and flat object server proved two distinct encrypted
  vault/device identities, revocation through the real edge, revoked inventory,
  and HTTP 403 `device_not_registered` when the revoked identity next attempted
  hosted sync, without weakening key transfer or registration.
- Flutter validation in `apps/library` passed 121/121 tests and
  `flutter analyze` reported no issues. The new widget regressions cover
  cancel/confirm, failure remaining retryable, self-action absence, revoked-row
  action removal, truthful EN copy and FR/dark/wide rendering.
- UniFFI Rust compilation/tests passed for the Library feature, generated
  Kotlin passed 33/33 JVM tests with zero skipped/failed/error tests, and both
  generated binding surfaces contain `libraryRevokeDevice`. Swift compilation
  was not run because `swift` is not installed on this machine; this is not
  counted as Swift evidence.
- `python3 tool/library_migration_contract_test.py`, the migration scanner,
  request-envelope contract, backend edge config contract and CI static
  contracts passed.
- `dart run tool/check_docs.dart` passed across 252 Markdown files;
  `fr_review` and `gen_strings` checks passed. Dart formatting, Deno fmt,
  cargo fmt and `git diff --check` were clean.

- Real headed-Chromium evidence used two independent browser profiles on the
  rebuilt compile-time-configured WASM app and disposable local stack. Profile A
  activated with a real emailed code; profile B adopted the same library key
  through the real DLT1/DLT2 comparison flow and registered as its own device
  with a fresh real code. Both devices were verified in inventory through the
  accessibility semantics (`aria-label` group) and visually; the first harness's
  flattened `inner_text` omission was identified as a Flutter web text-extraction
  artifact, not a product failure.
- The browser drill passed all final assertions: no self-revoke control, exactly
  one revoke control for the other active device, truthful confirmation copy,
  non-destructive cancellation, success copy, revoked inventory without another
  revoke action, persistence after reload, zero console/page errors, zero
  unexpected application/API failures and zero horizontal overflow at phone
  size. Static font preload aborts were the already-observed browser noise and
  were not counted as application/API failures.
- The captured network evidence contains exactly one `revoke_device` envelope.
  Its action, active caller UUID, operation UUID and target UUID were well
  formed, and no plaintext device label appeared in sync payloads. After
  revocation the second device's real feed request received HTTP 403 with
  `{"ok":false,"error":"device_not_registered"}`.
- Browser artifacts are under `/tmp/library-revoke-e2e`, including inventory
  before revocation, the confirmation dialog, post-revocation inventory, the
  revoked-device sync attempt, reload persistence and semantic verification.
  Recording/artifact links are recorded in the issue evidence rather than as
  repository binaries.

Full-gate evidence is recorded in the final commit evidence only after the
exact final tree passes; no interrupted gate run is counted.

## Boundaries

This is disposable local-stack and browser evidence only. There is no
production Supabase project, B2 bucket, deployment, production migration or
merge. No physical-device keystore, physical B2 lifecycle behavior, QR-camera
scanning or production region evidence is claimed.

The validation does not prove key replacement or compromise remediation. It
also does not prove that a revoked device's local files are erased, that its
Supabase Auth session is revoked, or that ciphertext already in object storage
becomes unreadable to a key holder; the implementation and copy deliberately do
not claim those effects.

Exact uncertain network interruption is proved in core regression and exact
backend retry is proved in SQL/Deno/live edge drills; the browser drill proves
one well-formed operation envelope but does not force a network interruption
mid-revocation. Swift compilation is environment-limited as noted above.

Browser observation, not counted as a revocation failure: when the revoked
device itself reaches the signed-in setup/inventory state, another still-active
row can still render a revoke action even though the server authoritatively
rejects that revoked caller with HTTP 403. Revoked target rows correctly lose
their actions. Client-side hiding in that state is a separate UX hardening
candidate, not evidence of a server authorization gap.

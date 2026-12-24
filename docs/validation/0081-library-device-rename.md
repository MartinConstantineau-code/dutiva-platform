# Validation 0081: Library hosted device rename

Date: 2026-12-18. This record covers self-serve rename of an active hosted
Library device. It does not implement or claim device revocation/replacement,
recovery-envelope rotation, production deployment or physical-device release
evidence.

## Reproduced defect

Before implementation, device inventory was read-only. A person who typed a
poor device label during activation had no self-serve correction path, while
`library_register_device` correctly kept registration labels immutable so an
uncertain first registration could be retried byte-for-byte. The pre-fix widget
regression `an active hosted device can be renamed and the inventory refreshes`
failed because no `rename-device-<id>` control existed.

The root cause was not merely a missing button. A correct rename has to cross
four boundaries at once:

1. the server must remain ciphertext-only and must never receive the label;
2. a rename after a lost response must not create a second, differently sealed
   network effect;
3. renaming this vault's own device must not split server state from the local
   durable registration ciphertext;
4. a rename made by another key-holding device must not leave this vault
   offering the stale pre-rename ciphertext later.

## Implemented correction

- Migration `20261218000000_library_device_rename.sql` adds the reviewed
  `rename_device` rate action, owner-readable opaque device-operation receipts,
  canonical ciphertext validation and service-role-only
  `shelf_rename_device`. The account row lock serializes one member's device
  mutation; exact replay is evidence only when action, target and payload hash
  match, while a mismatched reuse is `operation_conflict`. Missing targets are
  `invalid_device` and revoked targets are `device_revoked`.
- `library-sync` authenticates first, requires an active caller device,
  validates canonical base64 without decoding plaintext, rate-limits the
  action, fingerprints only the target plus ciphertext digest and calls the
  service-role RPC.
- `LibraryCore::library_rename_device(device_id, label)` validates the same
  1–80 character device-label rule, seals `{v, label}` under the vault library
  key with the target device id as associated data, stores operation id,
  label and ciphertext durably before first network use, and serializes hosted
  device mutations in the vault. An uncertain operation is replayed
  byte-for-byte before a newer requested label becomes a strictly later
  operation. Authenticated inventory evidence of an uncertain first registration
  is accepted as server evidence before any stale retry is sent, and a
  registration ciphertext conflict is re-proven through authenticated inventory
  rather than blindly overwriting a valid rename. Definite permanent
  refusals clear only operations that provably never landed;
  `operation_conflict` remains fail-closed evidence.
- When the target is this vault's current device, local registration label,
  registration ciphertext and pending-operation removal commit in one
  encrypted-vault transaction.
- Device inventory remains ciphertext-authenticated. When this vault's own
  server row carries a newer authenticated ciphertext, inventory adopts it into
  local registration state; that reconciliation is serialized with rename so
  an old inventory snapshot cannot overwrite a just-completed rename.
- The Flutter bridge and UniFFI expose the method in the same commit, with
  Dart, Kotlin and Swift generated surfaces regenerated. Library's hosted
  device list exposes Rename only for active rows, collects the replacement in
  an adaptive dialog, refreshes inventory after success, and leaves revoked
  rows without the action.

## Regression evidence

Commands run locally on 2026-12-18:

- `python3 tool/library_migration_contract_test.py`: passed, 3 tests.
- `python3 tool/migration_contract_scanner_test.py`: passed, 2 tests.
- Disposable PostgreSQL migration/test suite (`library-sql` evidence log):
  passed with `SQL_RC=0`, including exact rename/replay evidence, one receipt,
  replacement ciphertext equality, mismatched-operation conflict, short-label
  and missing-device `invalid_device`, revoked-device refusal, account-required
  refusal, authenticated-member execute denial, quota races and rollback.
- Canonical Deno validation from `backends/library/supabase/functions`
  (`deno test --allow-env --allow-read=. --allow-net=127.0.0.1 .`): passed,
  70/70. The rename cases cover inactive-caller refusal, malformed ciphertext
  never reaching the database, uppercase id canonicalization, exact RPC shape,
  payload hash vector and operation-conflict propagation.
- `cargo test -q -p dutiva-core --features library hosted_device --`: passed,
  8/8. Coverage includes sealed transport without plaintext, current-device
  registration consistency, bad-label/no-network refusal, exact byte-for-byte
  recovery across vault reopen before a newer label, distinct later operation
  id/ciphertext, authenticated remote-rename adoption, inventory-as-registration
  evidence without a duplicate mutation, conflict recovery through authenticated
  inventory, and existing inventory tamper refusal.
- `cargo clippy -p dutiva-core --no-default-features --features library
  --all-targets -- -D warnings`: passed.
- `backends/library/supabase/tests/library_hosted_client_auth.sh`: passed
  after disposable `supabase db reset`. Real local Supabase Auth/Mailpit,
  PostgREST and the edge runtime registered two distinct key-holding devices;
  the first renamed the second, the second adopted that authenticated rename
  through inventory, renamed itself, and both inventories exposed the final
  ciphertext label.
- `bash tool/backend_checks_local.sh library-supabase`: passed. The real
  disposable Supabase/object-server drill printed `LIBRARY SUPABASE DEVICE
  RENAME PASSED`, exact replay as `replayed`, mismatched reuse as
  `operation_conflict`, export of the renamed ciphertext label, and
  `LIBRARY HOSTED OBJECT CLIENT PASSED` before `SUPABASE_E2E_RC=0`.
- Flutter analysis: passed with no issues.
- `flutter test` in `apps/library`: passed, 105/105. The widget regression now
  renames another active device and this device, verifies exact fake-core
  calls, refreshed inventory rows, current-registration consistency and no
  rename control on a revoked row; a second regression covers the dialog in
  French, dark theme and laptop width.
- `cd apps/invest-wear && ./gradlew :core-check:test` with Java 25 and the
  freshly built all-product UniFFI library: build successful; committed Kotlin
  generated surface compiles against the real core.
- Real headed-Chromium validation passed before the final registration-conflict
  recovery hardening was added. That later delta is limited to core registration
  recovery, rejected-error text fallback and documentation; the browser-visible
  rename UI path is unchanged. The browser run used a fresh disposable profile,
  rebuilt compile-time-configured Flutter web/WASM build, disposable
  Supabase/Mailpit and object store. A synthetic account
  activated with real emailed code `839077` as `Rename Before Lynx`; the
  visible dialog saved `Rename After Lynx`; the current-device line and
  inventory updated, the old label disappeared, a full browser reload retained
  the renamed registration, manual sync answered exactly `Encrypted sync is up
  to date.`, and exactly one captured `rename_device` envelope contained
  neither plaintext label. There were zero console/page/application/API
  failures and zero horizontal-overflow violations; all six `shelf_devices`
  reads were HTTP 200. Fourteen static font `net::ERR_ABORTED` entries were
  probed as HTTP 200 and are the known Chromium font-cancellation artifact,
  not product failures. The evidence JSON, screenshots, archive and edited
  recording accompany the issue-#5 evidence note for this commit.
- Swift compilation remains unrun because no Swift toolchain is installed on
  this Linux machine; the generated Swift surface is committed for parity.

- Final `tool/gates.sh`: passed end to end (`GATES_RC=0`), including Rust
  formatting/Clippy/tests (1064 passed, 6 explicitly ignored optional-input
  tests not counted), product-feature composition, cargo-deny, WASM Clippy,
  shelf_jxl/local-voice validation, documentation/static/generated contract
  checks, every Flutter member's format/analyze/tests, and real-Chrome browser
  speech tests. `git diff --check` also passed.
- The disposable live Supabase client-auth drill was rerun after the final
  registration-conflict recovery change and passed again (`LIVE_FINAL_RC=0`).

No skipped test is counted as passed.

## Boundaries and remaining release defects

- There is still no production Supabase project, B2 bucket, deployed function,
  production migration, scheduler secret or launch authorization.
- Rename is account/library-key shared-device semantics, not proof that
  revocation is a security boundary. Device revocation/replacement remains
  unresolved because device ids are client-generated, Supabase sessions are
  account-level and all hosted devices share the library key.
- QR scanning, negative browser transfer paths, large multi-chunk browser
  transfer, physical devices, production region/provider evidence and the
  founder-decided recovery-envelope format/rotation remain open.

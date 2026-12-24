# Validation 0086: Library erasure from pending device activation

Date: 2026-12-19. This record covers the follow-up correction to validation
0085: a signed-in Library member whose vault cannot finish hosted device
activation can still erase the account and this device's library. It does not
claim a production Supabase project, production object bucket, deployment,
production migration, or merge.

## Reproduced defect and root cause

Before the correction, self-serve erasure was impossible from the truthful
signed-in-but-unregistered state. A focused core regression failed with
`InvalidShelf("device_not_registered")`; a focused backend regression received
HTTP 400 instead of HTTP 200 when `erase_account` carried only the verified
member session and operation id; the pending hosted screen had no destructive
action at all.

The root cause was a mistaken device gate at two layers. The edge router
validated an active `deviceId` before dispatch even though the erasure stored
procedure deliberately accepts a verified member, removes every device row,
and never needs a device identity. The core repeated that assumption by
requiring local registration and sending `deviceId`, even though its public
erasure operation takes no device parameter. This also stranded incompatible
or not-yet-registered vaults behind the very state erasure exists to escape.

## Implemented correction

- `library-storage` now validates the operation id shape up front, then
  authenticates the member. `erase_account` no longer validates or looks up a
  device, while its existing exact retry path still treats the globally unique
  operation id as a bearer retry credential after Auth deletion.
- Non-erasure storage actions keep the active registered-device requirement;
  the change is scoped only to account erasure.
- The core's `library_erase_account` no longer requires local registration or
  sends a device identity. No public binding signature changed because the
  facade already exposed the operation without a device parameter.
- The signed-in pending/incompatible hosted screen now exposes the same
  destructive bilingual action as the active screen. Cancellation remains
  non-destructive, and the confirmation's copy and consequences are unchanged.

## Regression and integration evidence

Commands and checks run locally on 2026-12-19 unless noted:

- Focused regressions passed after implementation:
  - `hosted_signed_in_unregistered_erasure_wipes_the_device_vault` verifies
    sign-in erasure without registration, exactly one server erasure call,
    session removal and zero hosted rows;
  - `erase_account first call needs only a verified member session` verifies
    HTTP 200 and backend erasure admission with no `deviceId`;
  - the widget regression verifies the pending destructive action, cancellation
    and completed erasure.
- `cargo test -q -p dutiva-core --no-default-features --features library hosted_ --lib`
  passed 83/83 applicable tests, with 2 existing optional-input tests ignored
  and not counted.
- Native and WASM focused clippy passed with `-D warnings`:
  `cargo clippy -q -p dutiva-core --no-default-features --features library --lib --tests`
  and the same target/features for `wasm32-unknown-unknown`.
- Full Library Deno validation passed 75/75, including the new no-device
  erasure regression and the existing active-device requirements for
  non-erasure storage actions.
- `python3 backends/library/supabase/tests/library_hosted_object_client.py`
  passed with `LIBRARY HOSTED OBJECT CLIENT PASSED` and `LIVE_RC=0` against the
  disposable local Supabase/edge/object-server stack. Because the real core no
  longer sends a device identity for erasure, this live drill proves the edge
  path accepts the corrected request while preserving the rest of the hosted
  object workflow.
- Flutter validation in `apps/library` passed 118/118 tests and `flutter analyze`
  reported no issues.
- Real headed-Chromium validation used two independent browser profiles on the
  rebuilt compile-time-configured WASM app and disposable local stack. Profile
  A activated normally; profile B was a fresh vault signed into the same
  account with a second real emailed code, so registration met inventory
  ciphertext keyed to a different library key. That is the real
  signed-in-but-unregistered incompatible state, with no mocks or product
  weakening. All browser assertions passed: destructive action visible at phone
  size, confirmation copy complete with zero horizontal overflow, cancellation
  preserving pending sign-in, erasure completing with the exact complete copy,
  return to email sign-in, empty library, zero console/page/application/API
  failures, and zero `auth.users` rows remaining for the account email.
  Evidence is under `/tmp/library-erase-pending-e2e/` and
  `/tmp/library-erase-pending-evidence.zip`; the recording is
  `/home/ubuntu/screencasts/library-erase-pending/rec-2d83f1ea-415e-4cb3-931c-9a1b040dac1a-edited.mp4`.
- The browser run independently re-ran and passed WASM clippy, Rust erase tests
  3/3, Flutter analyze, Flutter 118/118, Deno 75/75, UniFFI check, docs/binding
  parity across 250 Markdown files, all 11 Library PostgreSQL/RLS suites, edge
  configuration 2/2, product surface checks and an OSV scan of 847 packages.
- `deno fmt`, Dart formatting and `git diff --check` were clean.
- Full `tool/gates.sh` evidence is recorded in the final commit evidence only
  after the exact final tree passes; no interrupted gate run is counted.

No skipped or environment-gated test is counted as passed.

## Boundaries

This is disposable local-stack evidence only. There is no production Supabase
project, B2 bucket, deployment, production migration or merge. Physical B2
hidden-version/lifecycle behavior and physical-device keystore behavior remain
unproven.

The browser run did not re-exercise the active-device happy path, incomplete
server/device cleanup from the pending state, French rendering of the pending
screen chrome, QR scanning, physical devices, production, or large multi-chunk
content. Those boundaries are covered only where explicitly evidenced here or
in validation 0085; they are not silently broadened.

A browser screenshot initially suggested that a manually typed pending-device
label had reset to `This device`. Inspection of the harness showed it had
reopened the hosted route, constructing a fresh settings screen; the captured
reset is therefore harness navigation state, not proof of a product regression.
No erasure or activation behavior depended on that label.

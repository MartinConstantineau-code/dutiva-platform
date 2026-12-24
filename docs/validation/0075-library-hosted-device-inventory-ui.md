# Validation 0075: Library hosted device inventory and activation key guard

Date: 2026-12-18. This record covers the Library app surfacing the hosted
device inventory whose core/backend path was already validated in
[0061](0061-library-hosted-device-inventory.md), plus the independently keyed
activation defect found while wiring that inventory. The inventory is still
read-only: rename, revocation, replacement, safe sign-out and hosted
recovery/second-device transfer remain open.

## Reproduced defects

### Missing inventory in the activated screen

The activated hosted screen showed only the signed-in email/current-device line
and manual sync button. It never called the existing `library_devices()` core
API, so a person could not see which devices the account said held the library,
even though the server returned ciphertext labels and the core could already
open them locally.

A focused widget regression was added before the correction. With the fake core
already able to return a current tablet and revoked old phone, the activated
screen was expected to show `Devices with this library` and those labels. The
pre-correction run failed because the title did not exist (`Found 0 widgets`),
reproducing the missing-inventory defect.

### Independently keyed vault could register as a hosted device

While the inventory path was being wired, review of the registration sequence
showed that `library_register_device` wrote a new device registration without
first reading/decrypting existing device inventory. A fresh vault with an
independent library key could therefore sign into the same account and register
as another device. Its future labels and metadata would not open on the real
library devices.

The focused regression added before the correction arranged an existing device
label sealed under a different library key and expected activation to fail. The
pre-correction run instead returned `Ok` with a newly registered device UUID,
reproducing the defect. This was a core registration defect, not a UI defect.

## Implemented corrections

### Inventory UI

- The app's `CorePort` now exposes the already binding-complete
  `libraryDevices()` method; no new core facade or binding API was needed.
- `Workspace.hostedDevices()` delegates that core read without adding a client
  side rule.
- Once activation is active, `hosted.dart` reads the inventory once for the
  active device id and displays each locally decrypted label. It marks this
  device and any revoked device; labels remain ciphertext on the server.
- A failed inventory read is shown as a device-list problem without implying
  that encrypted sync itself failed. Manual Sync now refreshes the inventory,
  giving the person a visible retry after connectivity or account state changes.

### Activation key-consistency guard

- Before creating a new durable hosted registration identity, the core now
  reads the account inventory and proves every device ciphertext opens under
  this vault's library key. This ordering matters: a wrongly keyed vault does
  not first create ciphertext that would become unreadable after the person
  adopts the correct recovery key.
- Before an owed exact retry, the same proof runs again. Exact retry remains
  byte-for-byte because no replacement ciphertext is generated.
- After a successful registration write and before the durable `registered`
  marker is written, the core re-reads inventory. This narrows the simultaneous
  first-registration race without changing exact-retry semantics.
- Any active inventory row that cannot validate, decode or authenticate maps
  to the context-specific stable refusal `incompatible_devices`;
  network/session errors remain retryable as their original errors.
- The activation screen has bilingual copy for that refusal. It says the key
  may not match every registered device or a device registration may be
  damaged, and directs a new-device person to the recovery-code/device-transfer
  paths that already exist locally. It does not claim a repair path that does
  not yet exist.

No server schema, edge function, binding surface or production configuration
changed. The server still stores ciphertext only and receives no library key or
key fingerprint.

## Regression evidence

Commands run locally on 2026-12-18:

- Pre-correction focused widget regression: failed with zero instances of
  `Devices with this library`, as expected.
- Pre-correction independently keyed registration regression: registration
  returned `Ok` with a fresh device UUID instead of failing closed.
- Post-correction focused inventory regression: passed for current, additional
  and revoked rows.
- `hosted_registration_refuses_an_independently_keyed_device_inventory`:
  passed. It also proves no wrongly keyed durable registration was written and
  that adopting the correct recovery key then permits compatible activation.
- `hosted_registration_rechecks_device_keys_after_a_racing_registration`:
  passed. It proves a row appearing during registration prevents completion
  and prevents a further exact network retry while incompatible.
- `flutter test test/app_test.dart --plain-name 'the active hosted device list renders'`: 8/8 passed across phone/laptop, English/French and light/dark, including a 77-character device label with no test exception.
- `flutter test test/app_test.dart --plain-name 'a hosted device-list failure is explained and retried with sync'`: passed.
- `flutter test test/app_test.dart --plain-name 'hosted activation explains an incompatible device key'`: passed.
- `flutter analyze` in `apps/library`: no issues.
- Full `flutter test` in `apps/library`: 99/99 passed.
- Full Library core composition `cargo test -q -p dutiva-core --no-default-features --features library`: 226 passed, 0 failed, 5 explicitly ignored live/external tests not counted as passed.
- `dart run tool/fr_review.dart`: regenerated the review list at 5912 strings.
- `git diff --check`: passed.

No skipped test was counted as passed.

## Disposable live backend evidence

`backends/library/supabase/tests/library_hosted_client_auth.sh` passed against
a reset disposable local Supabase/Mailpit stack. The real core test covers the
interactive emailed-code sign-in, first device registration, exact retry,
wrongly keyed session-copied vault refusal with `incompatible_devices`, the
account inventory remaining at one device after that refusal, a distinct
same-key second vault/device, and collection metadata pull. It uses the real
Supabase Auth/PostgREST/RLS path; no production resource or credential was
used.

The independent final-tree validation also ran:

- targeted hosted Rust tests: 64 passed, 0 failed, 2 explicit live/external
  ignores not counted as passed;
- Deno: 69 passed, 0 failed;
- Library PostgreSQL/RLS runner: passed across schema, storage, sync,
  export/erasure, lifecycle, recovery, recompaction, rollback, quota-race and
  sync-race suites;
- edge config contract: 2/2 passed;
- OSV scan: 847 locked packages, no known vulnerabilities (two accepted
  unmaintained advisories).

## Real browser integration evidence

Independent browser automation validated the final tree in real headed Chromium
with a fresh disposable browser profile, a rebuilt compile-time configured
Flutter web/WASM build, disposable local Supabase/Mailpit and disposable
object-store setup. No production resource or credential was used.

- Fresh synthetic account `library-final-tree-1797614159@example.ca` activated
  with the real emailed six-digit code `377599`; English and French Mailpit
  sections carried the same code.
- Device label `Final Tree Chromium Lynx` activated successfully.
- The active screen showed `Devices with this library` with decrypted label
  `Final Tree Chromium Lynx` and subtitle `This device`.
- Four real PostgREST `shelf_devices` reads returned HTTP 200, consistent with
  the new pre-registration/post-write consistency proofs plus initial inventory
  display and manual-sync refresh.
- Manual Sync now completed with exactly `Encrypted sync is up to date.` and
  the inventory remained correct after its refresh.
- There were zero console errors, zero page errors, zero failed browser
  requests and zero horizontal-overflow violations at the desktop browser size.
- The previously observed Chromium static-font `net::ERR_ABORTED` artifact did
  not recur in this run; the prior caveat remains documented rather than hidden.

Artifacts on this machine:

- recording `/home/ubuntu/screencasts/library-final-tree-inventory/library-final-tree-inventory-edited.mp4`;
- evidence archive `/tmp/library-devices-final-tree-e2e-evidence.zip`;
- evidence JSON `/tmp/library-devices-final-tree-e2e/evidence.json`;
- activation inventory `/tmp/library-devices-final-tree-e2e/04-device-inventory-after-activation.png`;
- post-sync inventory `/tmp/library-devices-final-tree-e2e/05-device-inventory-after-manual-sync.png`.

## Boundaries and remaining release defects

- The simultaneous first-registration race is narrowed, not eliminated. If an
  incompatible row is inserted after another device's post-write proof, the
  ciphertext-only server has no founder-approved key-consistency fingerprint or
  other server-visible proof with which to compare devices. Inventing such a
  fingerprint would change the privacy architecture, so it remains a product
  decision. Revocation/replacement and recovery semantics are therefore still
  required before release.
- Wrong-key activation was not browser-tested because no truthful production
  recovery/second-device UI flow exists to create that state. Rust and live
  disposable-backend evidence cover the guard directly.
- Multi-device rows and revoked rows were not browser-tested. Device-list
  failure/retry behavior, French rendering, dark theme, long labels and revoked
  rows are covered by widget tests, not this browser pass.
- Object upload/movement was outside this focused browser run; it remains
  evidenced in validation 0074.
- There is still no production Supabase project, B2 bucket, deployment,
  production Auth template, production smoke or merge.
- Device rename/revocation/replacement actions, safe sign-out, hosted recovery
  envelope/second-device flow, Auth-user deletion, erasure-receipt retention
  decisions, browser quota/eviction proof and physical-device evidence remain
  open.

## Final gate evidence

`tool/gates.sh` completed on the implementation tree before this record-only
completion edit, ending with `== all gates passed`. The run covered Rust
formatting, Clippy and tests; the per-product native/WASM feature matrix; WASM
preview Clippy; JPEG XL and local-voice Clippy/tests; Dart formatting and
Flutter analysis/tests across apps, packages and the site; real-Chrome browser
speech tests; documentation validation; acceptance-index contracts; backend,
migration, request-envelope and CI static contract tests; assistant and wording
checks; and every generated-surface check. The script reported its standing
`cargo deny` skip because `cargo-deny` is not installed on this machine; that
is not claimed as passed evidence. Live/disposable and real-browser validation
outside the gate script is evidenced separately above.

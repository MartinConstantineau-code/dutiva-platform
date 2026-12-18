# Validation 0061: Library hosted device inventory

Date: 2026-12-17/18. This record covers the client read half of hosted device
registration: a signed-in Library core can read the member's device rows through
PostgREST RLS and open each ciphertext label locally with the library key. It
does not expose device management UI, revoke or rename a device, transfer a
vault, sync metadata or objects, create a project or deploy anything.

## Reproduced defect

Validation 0060 made registration writable, but the registered device remained
write-only to the client. A second device or future device-management surface
could not display even the labels the member had encrypted for themselves,
although the backend already owned the correct owner-scoped `shelf_devices`
rows. Treating the rows as plaintext would violate decision 2; trusting an
unauthenticated ciphertext would let a corrupted or malicious row masquerade as
a device.

## Implemented correction

- `LibraryCore::library_devices()` uses the signed-in session (renewing once
  after `SignedOut`) and reads `shelf_devices` through the authenticated
  PostgREST boundary.
- Each row's PostgreSQL `bytea` hex transport is decoded, its device id is
  validated, and its label opens only as the versioned device-label envelope
  sealed under this vault's library key with the device id in its associated
  data.
- A malformed, wrongly keyed or tampered row fails the inventory as
  `InvalidShelf("unreadable")`; no partial row is shown as trusted.
- The shared `LibraryDevice` type is exposed in the same commit through the
  Flutter bridge and UniFFI, with generated Dart, Kotlin and Swift surfaces
  regenerated.

## Regression evidence

Commands run locally on 2026-12-18:

- `cargo test -q -p dutiva-core --no-default-features --features library
  hosted_devices_open_only_authenticated_ciphertext_labels`: passed. The test
  proved exact id/label/registration-time/revocation projection and tamper
  refusal.
- `cargo test -q -p dutiva-core --no-default-features --features library`:
  passed, 160 tests with 4 ignored only for explicit external-input or
  measurement fixtures.
- `backends/library/supabase/tests/library_hosted_client_auth.sh`: passed
  after disposable `supabase db reset`. The live test used real local Supabase
  Auth/Mailpit sign-in, registered the same device twice through `open_hosted`,
  read exactly one device row through real PostgREST RLS, and opened its label
  locally.
- `cargo check -q -p dutiva-core --no-default-features --features library`,
  `cargo check -q -p dutiva_bridge --no-default-features --features library`,
  and `cargo check -q -p dutiva-uniffi --no-default-features --features
  library`: passed.
- Flutter bridge generation completed and canonicalized seven shared type
  groups; UniFFI Kotlin/Swift generation completed (local ktlint/swift-format
  binaries remain unavailable, as before).

Full-gate evidence is recorded in the commit validation summary. No skipped
test is counted as passed.

## Boundaries and remaining release defects

- There is still no production Supabase project, B2 bucket, deployed function,
  production migration or launch authorization.
- The Library app still opens the offline testing-build core and shows no
  hosted sign-in, device-registration or device-inventory UI.
- Device revocation/rename/replacement, recovery-envelope upload, conditional
  metadata sync, object upload/download, deletion, hosted recompaction
  orchestration and safe Library sign-out semantics remain unimplemented
  client work.
- If an encrypted vault is cloned onto another device, the clone currently
  carries the same logical hosted device id. Whether that is acceptable
  logical-device semantics remains a product/architecture decision; this slice
  does not invent one.

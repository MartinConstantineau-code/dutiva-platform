# Validation 0060: Library hosted device registration

Date: 2026-12-17. This record covers the second hosted client-integration slice:
a signed-in Library core can self-provision its fixed-allowance account row and
register one stable device id with an encrypted device label. It does not sync
metadata or objects, upload a recovery envelope, enable app sign-in, create a
project or deploy anything.

## Reproduced defects

1. Before this slice `LibraryCore` had no hosted device-registration method.
   Even after sign-in, the validated `register_device` backend boundary was
   unreachable through the product core and both client binding surfaces.
2. The first live implementation attempt was executed against disposable local
   Supabase and failed with `Rejected("42501")`: account provisioning posted an
   empty row, so PostgreSQL had no authenticated `user_id` to insert. The
   correction posts the session's own user id; RLS still prevents provisioning
   anyone else's row.
3. Device-label encryption uses a random nonce. If ciphertext were regenerated
   after an uncertain network result, the server's existing row would correctly
   answer `device_conflict`. The implementation therefore writes the complete
   device id/label/ciphertext triple into the encrypted vault before the first
   network call and reuses those bytes byte-for-byte on retry.

## Implemented correction

- `LibraryCore::library_register_device(label)` validates a non-empty label of
  at most 80 characters, creates or reuses this vault's stable hyphenated
  device UUID, seals `{v, label}` with XChaCha20-Poly1305 under the library
  key and a device-bound context, stores the exact canonical base64 ciphertext
  locally, then registers it through `library-sync`.
- The shared `shelf_seal` helper now owns the nonce-plus-XChaCha20-Poly1305
  envelope construction also used by member-hosted `own` records, rather than
  adding a second drifting implementation.
- The Supabase remote first upserts only the caller's `shelf_accounts` row with
  duplicate provisioning ignored, then calls `register_device`. The server
  remains ciphertext-only: it receives no plaintext label or key material.
- A different label for the same vault is `device_conflict` rather than a
  silent no-op or accidental server conflict. Renaming/replacing a registered
  device remains future product work.
- The Flutter bridge and UniFFI adapter expose the same method in the same
  commit, with generated Dart, Kotlin and Swift surfaces regenerated.

## Regression evidence

Commands run locally on 2026-12-17:

- `cargo test -q -p dutiva-core --no-default-features --features library
  hosted_device_registration_reuses -- --nocapture`: passed. The test proved
  empty-label refusal, an offline first attempt, byte-identical retry after
  reopening the vault, a hyphenated UUID accepted by the backend contract,
  canonical padded base64 vectors and transport shape, no plaintext label in
  the transport string, and `device_conflict` for a changed label.
- `cargo test -q -p dutiva-core --no-default-features --features library`:
  passed, 159 tests with 4 ignored only for explicit external-input or
  measurement fixtures.
- `backends/library/supabase/tests/library_hosted_client_auth.sh`: passed
  after a disposable `supabase db reset` against local Supabase, Mailpit,
  Auth, PostgREST and the real `library-sync` edge runtime. After real email-link sign-in it provisioned
  the account and registered the same device twice through `open_hosted`;
  the duplicate registration succeeded idempotently.
- `cargo check -q -p dutiva-core --no-default-features --features library`:
  passed.
- `cargo check -q -p dutiva_bridge --no-default-features --features library`:
  passed.
- `cargo check -q -p dutiva-uniffi --no-default-features --features library`:
  passed.

Full-gate evidence is recorded in the commit validation summary. No skipped
test is counted as passed.

## Boundaries and remaining release defects

- There is still no production Supabase project, B2 bucket, deployed function,
  production migration or launch authorization.
- The Library app still opens the offline testing-build core and shows no
  hosted sign-in or device-registration UI.
- Recovery-envelope upload, conditional metadata sync, object upload/download,
  deletion, hosted recompaction orchestration, device revocation/rename and
  safe Library sign-out semantics remain unimplemented client work.

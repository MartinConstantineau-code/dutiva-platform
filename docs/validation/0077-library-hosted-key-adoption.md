# Validation 0077: Library hosted second-device key adoption

Date: 2026-12-18. This record covers the key-adoption boundary between
Library's existing serverless DLT1/DLT2 device transfer and hosted sync. It is
not device rename/revocation, recovery-envelope rotation, production deployment
or physical-device evidence.

## Reproduced defects

Hosted sync introduced key-bound or order-bound local evidence and one key
lifecycle race that the original “empty vault” adoption boundary did not count:

1. Durable hosted device-registration metadata. That ciphertext may already
   have had network effect even when its completion marker is absent. Rekeying
   after it would orphan the exact retry or make a sent row unreadable.
2. An advanced hosted sync cursor. Rekeying with that cursor preserved could
   skip server admission order the vault had already consumed.
3. First-time registration itself was not serialized against key adoption.
   Adoption could theoretically slip between compatibility proof, ciphertext
   generation and the durable write that now blocks rekeying.

Focused regressions were added before correction. The first two pre-correction
runs failed by returning `Ok(())` from recovery-code adoption where `not_empty`
was required; the race regression returned a registered device id instead of
`busy`:

- `hosted_device_registration_counts_as_library_content_for_adoption`
- `hosted_sync_cursor_counts_as_library_content_for_adoption`
- `hosted_registration_refuses_to_race_key_adoption`

## Implemented correction

`shelf_empty` now fails closed when any durable hosted registration entry
exists or the hosted sync cursor is nonzero. Hosted rewrite rows also count
directly, although their chunk parent already counts. Signing in alone still
does not block adoption: the account session and owner marker are not sealed
under the library key, and a second device must be able to sign in before or
after the key ceremony. A registration, hosted content/exact-retry state or
advanced cursor means the vault is no longer a blank recipient.

First-time registration now serializes key compatibility proof, ciphertext
creation and the durable triplet write against key adoption. Once that triplet
exists, adoption itself fails closed, so the network registration does not hold
the key lifecycle lock. If adoption is already in progress, registration
answers `busy` and can be retried. This serialization is local to one vault;
it does not claim to resolve simultaneous first registration from two devices.

The disposable hosted live test no longer gives its second vault the correct
key directly. That vault starts with a different library key, carries the same
account session only to avoid GoTrue's repeated-email rate limit, performs the
real DLT1 invitation/DLT2 offer key transfer, adopts the key, registers as a
distinct device and then pulls hosted metadata. No plaintext key or hosted
recovery envelope crosses the server.

## Regression evidence

Commands run locally on 2026-12-18:

- Pre-correction focused regressions: the registration/cursor adoption cases
  failed with `Ok(())` instead of `InvalidShelf(not_empty)`, and the lifecycle
  case returned a device id instead of `busy`, reproducing the defects.
- Post-correction
  `cargo test -p dutiva-core --no-default-features --features shelf counts_as_library_content_for_adoption`:
  3/3 passed.
- `hosted_sign_in_alone_does_not_block_key_adoption`: passed, preserving the
  required second-device order.
- `cargo test -p dutiva-core --no-default-features --features shelf hosted_registration`:
  4/4 passed,
  including exact ciphertext reuse, wrong-key inventory refusal, tamper refusal
  and the key-adoption race.
- `backends/library/supabase/tests/library_hosted_client_auth.sh`: passed
  against reset disposable local Supabase/Mailpit on the final tree. The second
  vault used the real DLT transfer before registration, then registered
  distinctly and synced; the same test's safe-sign-out assertions still passed.
- Full shelf composition
  `cargo test -q -p dutiva-core --no-default-features --features shelf`:
  189 passed, 0 failed, 4 explicitly ignored live/external tests not counted as
  passed.
- `cargo clippy -q -p dutiva-core --no-default-features --features shelf --all-targets -- -D warnings`: passed.
- Full Library composition
  `cargo test -q -p dutiva-core --no-default-features --features library`:
  237 passed, 0 failed, 5 explicitly ignored live/external tests not counted as
  passed.
- `cargo clippy -q -p dutiva-core --no-default-features --features library --all-targets -- -D warnings`: passed.
- `dart run tool/check_docs.dart`: clean across 242 Markdown files.
- Full `tool/gates.sh`: `== all gates passed`. The run again printed
  `skipped: cargo deny (cargo install --locked cargo-deny)` because
  cargo-deny is not installed here; that skipped dependency-security check is
  not counted as passed evidence.

No skipped test was counted as passed.

## Boundaries and remaining defects

- This does not decide or implement the hosted recovery-envelope format,
  rotation or replacement product semantics. The existing interactive transfer
  remains serverless.
- Browser/UI evidence of a two-device hosted transfer is still absent; this is
  core-level live backend evidence.
- Device rename/revocation/replacement and the simultaneous first-registration
  key-consistency race remain open.
- No production Supabase project, B2 bucket, deployment, production smoke or
  merge exists.

# Validation 0059: Library hosted sign-in foundation

Date: 2026-12-17. This record covers the first hosted client-integration slice:
Library's core and both binding surfaces can now open against a Library Supabase
project, request a sign-in link/code, accept the signed-in landing URL and read
the signed-in email offline. It does not enable sign-in in the Library app,
sync metadata or upload objects, create a project or deploy anything.

## Reproduced defects

Two defects were established before correction:

1. `LibraryCore` had no hosted constructor or product-scoped sign-in surface.
   Its only opening path hard-wired `Offline("library")`, so even a correct
   local Supabase project could not authenticate through the core.
2. While validating the hosted sign-in link flow, the first live attempt did
   not receive Auth's expected `303` response. The cause was reproduced in the
   core's ordinary native HTTP transport: redirects were followed by default.
   A redirect could therefore carry a credentialed or private product request
   to a target the caller did not name. The redirect regression server showed
   the target being contacted before the correction; after the correction the
   original `303` is returned and the target is not contacted.

## Implemented correction

- `Supabase::library` now gives Library its own product domain, self-serve
  sign-up and app redirect (`https://library.dutiva.ca/app`). No other
  product's project, account, memory vault or keychain is shared.
- `LibraryCore::open_hosted` opens the same encrypted, library-key-checked
  vault as device-only Library but binds Library's Supabase remote instead of
  the offline testing-build remote. The unwrapped library key remains in
  memory only.
- `request_code`, `verify_code`, `accept_link` and `signed_in_email` are now
  Library facade methods. Sign-out is deliberately not exposed in this slice:
  the generic product sign-out wipes local records, and Library needs a
  product-specific decision/implementation for device-only items before that
  is safe.
- The Flutter bridge and UniFFI adapter expose the same constructor and
  methods in the same commit, with generated Dart, Kotlin and Swift surfaces
  regenerated.
- The core's ordinary native HTTP client now uses `max_redirects(0)`. A
  redirect is a response for the caller's protocol to handle, never silent
  retransmission to another authority. This matches the existing member-owned
  endpoint boundary.

## Regression evidence

Commands run locally on 2026-12-17:

- `cargo test -q -p dutiva-core --no-default-features --features library
  library_sign_in`: passed; the loopback Auth fixture proved the Library OTP
  request uses the Library app redirect and `create_user: true`.
- `cargo test -q -p dutiva-core --no-default-features --features library
  hosted_sign_in`: passed; a fake Library-scoped remote proved code
  verification stores the session in the encrypted product vault and
  `signed_in_email` reads it offline.
- `cargo test -q -p dutiva-core --lib
  ordinary_requests_do_not_follow_redirects`: passed ten consecutive times;
  the redirect target was not contacted. During full-suite validation the
  first regression server was found to be timing-sensitive because it closed
  the socket without reading the request; the fixture now reads the request
  first, removing that unrelated reset race.
- `backends/library/supabase/tests/library_hosted_client_auth.sh`: passed
  against the disposable local Supabase stack and Mailpit. The test opened a
  real core vault with `open_hosted`, requested a sign-in email, followed the
  emailed GoTrue verify link without following its redirect, passed the
  fragment-bearing landing URL to `accept_link`, and read the same synthetic
  email back offline. The ignored test is not counted as evidence when skipped;
  this command executed it explicitly.
- `cargo check -q -p dutiva_bridge --no-default-features --features library`:
  passed after the Flutter adapter change.
- `cargo check -q -p dutiva-uniffi --no-default-features --features
  library`: passed after the UniFFI adapter change.
- `cargo clippy -q -p dutiva-core --no-default-features --features library
  --all-targets -- -D warnings`: passed.

Full-gate evidence is recorded in the commit validation summary. No skipped
test is counted as passed.

## Boundaries and remaining release defects

- There is still no production Supabase project, B2 bucket, deployed function,
  production migration or launch authorization.
- The Library app still opens the offline testing-build core and shows no
  sign-in UI. Enabling hosted sign-in in the app remains future work and must
  preserve the ADR-0028 testing-build notice until a real authorized project
  exists.
- Recovery-envelope upload, conditional metadata sync, object upload/download,
  deletion and hosted recompaction orchestration remain unimplemented client
  work. Device registration is covered separately in Validation 0060.
- Browser ordinary synchronous XHR remains a separate platform constraint:
  streamed and member-selected endpoints already use the redirect-refusing
  worker, while ordinary browser product calls still depend on canonical
  compile-time product endpoints. Do not treat the native redirect correction
  as browser-wide redirect proof.
- The safe sign-out behavior for a vault containing device-only or unsynced
  Library items is unresolved and must not be copied blindly from products
  whose sign-out wipes only server-backed cache.

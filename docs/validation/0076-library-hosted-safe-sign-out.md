# Validation 0076: Library hosted safe sign-out

Date: 2026-12-18. This record covers product-safe Library sign-out after
hosted activation. It does not close device rename/revocation/replacement,
the hosted recovery-envelope second-device flow, Auth-user deletion, erasure
receipt retention, production deployment or physical-device release evidence.

## Reproduced defect

The activated hosted screen had no `Sign out` action. The only shared core
sign-out primitive erased the whole local vault, which is unsafe for Library
because device-only items or not-yet-synced ciphertext may be the only copies.
Library therefore had no truthful way to end a hosted session without either
keeping a live refresh token forever or destroying local data.

A focused widget regression was added before implementation. After activation
it expected `Sign out`; the pre-correction run failed with `Found 0 widgets`,
reproducing the missing flow.

Post-implementation review found a second UI gap and one revocation gap in
the first correction:
the pending-device-setup branch (for example after `incompatible_devices` or
an interrupted exact retry) still had no Sign out action even though the vault
was signed in. Extending the incompatible-device regression with that
expectation failed before the correction; the pending branch now exposes the
same safe sign-out and the regression proves it ends the sign-in without
completing registration.

The revocation gap was subtler: the first correction treated every logout
`SignedOut` answer as proof that the whole auth session was gone. A rejected
access token does not prove the refresh token is dead, so that shape could
abandon a still-live refresh token server-side. A regression scripting one
access-token refusal failed before the correction (`["access"]` rather than
`["access", "renewed"]`). Safe sign-out now refreshes once after that answer;
only a refused refresh proves the session absent, while a fresh access token
still refused for logout is an uncertain `Server(sign_out_refused)` outcome
that preserves the local session for retry.

While validating the summary, review also found that its first `UNION` shape
collapsed different kinds of waiting work when they belonged to the same item:
a dirty hosted item with an open upload counted as one step rather than two.
The focused regression was extended before correction and failed with count 1
instead of 2, reproducing that undercount. The corrected query counts each
category of owed work and mirrors the exact cleanup candidate predicate
(`dirty = 0`, a server revision and `object_cleanup_done = 0`), so a dirty
never-admitted item is not falsely counted as object cleanup.

## Implemented correction

- The backend trait now has an optional session-revocation primitive. Backends
  without it answer `Offline`; they do not pretend revocation happened.
- Supabase implements GoTrue's bodyless `POST /auth/v1/logout?scope=local`
  with the anon key and current bearer token. HTTP 204 is success; HTTP
  401/403 is an access-token refusal that must be proved through refresh,
  not assumed to mean the whole session is already gone.
- The shared core now has a preservation-sign-out primitive. It renews an
  expired access token first so revocation is attempted against a live session.
  If logout refuses that token, it refreshes once and retries with the fresh
  access token. Only a refused refresh proves the session already gone. If
  revocation succeeds or the session is proven absent, only the encrypted
  session row is cleared. The vault, owner marker, items, registration, sync
  state and files remain. If the network effect is uncertain, including a
  fresh token still refused for logout, the local session remains so the
  person can retry rather than abandoning a possibly live refresh token.
- Library exposes `library_sign_out_summary()` and `library_sign_out()` on
  the product facade. The offline summary distinguishes items only on this
  device, items in the person's own storage, items chosen for Dutiva sync and
  distinct owed hosted sync/upload/rewrite/object-cleanup units. It does not
  decide deletion.
- Both binding surfaces expose the summary and method in the same commit,
  with Flutter bridge and Kotlin/Swift UniFFI code regenerated.
- The hosted screen now has Sign out whenever the vault is signed in, both
  after activation and while device setup is still pending. Its adaptive
  confirmation says nothing is deleted and shows the local counts before the
  person chooses. Cancelling
  does nothing. Confirming calls the core flow, resets the local sign-in form
  and says the library stayed on the device. An uncertain failure remains
  retryable.
- The generic destructive sign-out/wipe remains separate and is not reused.

## Regression evidence

Commands run locally on 2026-12-18:

- Pre-correction widget regression: failed with zero instances of `Sign out`.
- Focused post-fix Rust regression: 7/7 passed, covering offline counts,
  data/registration preservation, renewal before revocation, renewal after an
  access-token refusal, already revoked refresh tokens, a fresh-token logout
  refusal staying retryable and uncertain-effect retry.
- `library_sign_out_summary_distinguishes_places_and_waiting_work`: passed;
  it now proves distinct dirty-item/upload work is not collapsed and an
  unadmitted dirty item is not misreported as object cleanup.
- `library_sign_out_preserves_the_vault_and_registration`: passed, including
  preserved content/registration, idempotent repeated sign-out and continued
  `different_account` protection after sign-out.
- `library_sign_out_renews_an_expired_access_token_before_revocation`: passed;
  revocation used the renewed access token.
- `library_sign_out_renews_when_the_access_token_is_refused`: passed; a first
  access-token refusal caused one refresh and a fresh-token retry.
- `library_sign_out_keeps_the_session_when_a_fresh_token_is_still_refused`:
  passed; the impossible/inconsistent fresh-token refusal stayed retryable
  instead of abandoning a possibly live refresh token.
- `library_sign_out_accepts_an_already_revoked_refresh_token`: passed; no
  logout call was needed because the session was already gone server-side.
- `library_sign_out_keeps_the_session_when_revocation_is_uncertain`: passed;
  an offline revocation left the session retryable and a retry ended it.
- `flutter test test/app_test.dart --plain-name 'hosted sign-out'`: 4/4 passed
  for confirm/preserve, cancellation, uncertain retry and French confirmation.
- `flutter test test/app_test.dart --plain-name 'hosted activation explains an incompatible device key'`: passed, including safe sign-out from the pending-device branch.
- Full `flutter test` in `apps/library`: 103/103 passed.
- `flutter analyze` in `apps/library`: no issues.
- Full Library core composition `cargo test -q -p dutiva-core --no-default-features --features library`: 233 passed, 0 failed, 5 explicitly ignored live/external tests not counted as passed. A test-only accidental edit made one hosted-item conflict regression fail during review; that edit was reverted and the regression passed again.
- `cargo clippy -p dutiva-core --no-default-features --features library --all-targets -- -D warnings`: passed.
- `cargo check -p dutiva-uniffi --no-default-features --features library`: passed.
- `dart run tool/check_docs.dart`: clean across 241 Markdown files.
- `git diff --check`: clean after generated-binding whitespace normalization.

No skipped test was counted as passed.

## Disposable live backend evidence

`backends/library/supabase/tests/library_hosted_client_auth.sh` passed against
a reset disposable local Supabase/Mailpit stack. In addition to the existing
sign-in/registration/inventory/sync assertions, the real core sign-out:
cleared only the session, preserved the durable device registration, and then
GoTrue refused the copied refresh token. This uses real Supabase Auth behavior;
no production resource or credential was used.

## Real browser integration evidence

Independent browser automation validated the active-flow implementation in
real headed Chromium with a fresh disposable browser profile, rebuilt
compile-time-configured Flutter web/WASM build, disposable local
Supabase/Mailpit and disposable object-store setup. No production resource or
credential was used. Later review added the pending-device Sign out action and
the fail-closed access-token-refusal refresh path; neither changed the
valid-token active flow exercised here, and both are covered by the widget and
Rust regressions above.

- A synthetic 94-byte `signout-note` text file imported through the real
  browser file picker before activation.
- Fresh account `library-signout-1797618014@example.ca` activated with real
  emailed six-digit code `867377`; English and French Mailpit sections carried
  the same code.
- Device label `Signout Chromium Lynx` activated successfully and `Sign out`
  appeared with the active inventory.
- The confirmation truthfully showed `1 item on this device only`, no
  own-storage items, no synced items and `0 sync or cleanup steps are waiting`.
- Cancel kept `Encrypted sync is on` and issued no logout request.
- Reopening and confirming Sign out returned the email form with exactly
  `Signed out. This library stayed on this device.`
- Browser capture showed exactly one `POST /auth/v1/logout?scope=local`, with
  response HTTP 204.
- The shelf still showed `signout-note`, Document, 94 B afterward.
- There were zero console errors, zero page errors and zero horizontal-overflow
  violations across the hosted, confirmation, post-sign-out and shelf states.

Strict network instrumentation captured four static Lucide font requests as
`net::ERR_ABORTED` at startup (`lucide.ttf` and three variable weights). A
same-build probe showed the font URLs being served with HTTP 200 and
completing; no auth, logout, activation, object-store or other application/API
request failed. This is reported as browser font-loading/strict-scan residue,
not hidden and not claimed as a product defect. The previously documented
`MaterialIcons-Regular.otf` artifact did not recur.

Artifacts on this machine:

- recording `/home/ubuntu/screencasts/library-safe-signout-e2e/library-safe-signout-e2e-edited.mp4`;
- evidence archive `/tmp/library-signout-e2e-evidence.zip`;
- evidence JSON `/tmp/library-signout-e2e/evidence.json`;
- active screen `/tmp/library-signout-e2e/06-active-sign-out-visible.png`;
- confirmation counts `/tmp/library-signout-e2e/07-signout-confirmation-counts.png` and its crop;
- cancellation `/tmp/library-signout-e2e/08-cancel-keeps-session.png`;
- post-sign-out form `/tmp/library-signout-e2e/09-after-signout-form-success.png`;
- preserved item `/tmp/library-signout-e2e/10-item-remains-after-signout.png`.

## Boundaries and remaining defects

- Browser-level interrupted sign-out retry was not tested; Rust and widget
  tests cover the uncertain-effect state machine.
- Browser re-sign-in/exact durable-registration reuse, mobile layout, dark
  theme, multi-device/revoked rows and object movement were outside this pass.
- French confirmation is widget-tested; browser evidence is English.
- Safe sign-out does not revoke other devices and does not rename, revoke or
  replace device registrations. Those semantics remain open.
- The simultaneous first-registration key-consistency race documented in
  validation 0075 remains open.
- There is still no production Supabase project, B2 bucket, deployment,
  production Auth template, production smoke or merge.

## Final gate evidence

After all implementation, generated-binding and test edits were complete,
`tool/gates.sh` passed end to end with `== all gates passed`. The run emitted
`skipped: cargo deny (cargo install --locked cargo-deny)` because that tool is
not installed on this machine; the skip is disclosed here and is not counted as
dependency-security evidence. After the gate run, the final-tree disposable
Supabase script `backends/library/supabase/tests/library_hosted_client_auth.sh`
also passed (`1 passed; 0 failed`), including GoTrue's post-logout refresh-token
refusal. This record's completion wording is the only edit after those runs and
does not alter implementation, generated code or tests.

# Validation 0106: Sentinel managed-enrollment product control

Date: 2026-12-19
Status: disposable PostgreSQL/PostgREST/core and widget validation; no production migration, deployment, device agent, managed execution or merge

> Later extension: validation 0107 adds terminal managed-asset offboarding.
> The status snapshot is now eight reviewed fields, not seven, because
> migration 0062 adds `offboarded`. Read the seven-field statements below as
> this slice's point-in-time evidence, not the final status semantics.

## Evidence gap and reproduced failure

Validation 0105 proved only the backend read model. The product still had no
core API, binding surface or asset-screen control for managed enrollment. The
new core regression tests were copied into a clean checkout of commit
`484aaf2a` (the backend read-model commit, before product integration) and
`cargo check -p dutiva-core --no-default-features --features sentinel --tests`
failed with 12 compile errors. The first was exact:

```text
error[E0599]: no method named `sentinel_managed_enrollment_status` found for struct `sentinel::SentinelCoreRef<'a>` in the current scope
```

While reviewing the first product implementation, two more concrete defects
were reproduced. First, the one-time invitation secret was rendered only inside
the successful-status branch. If minting succeeded but the follow-up status
reread failed, the unrecoverable secret disappeared from the screen. Restoring
that shape made the regression test fail exactly with zero widgets for the
64-character secret. The corrected implementation keeps the secret visible
independently of the status reread. Second, a deletion-pending organization's
host still read `enrollable: true` even though invitation issuance refuses that
organization; the disposable SQL assertion failed with `got true, want false`.
Migration 0061 corrected the read model so `enrollable` includes the same
live-organization boundary as issuance.

## Implemented correction

The Sentinel core now exposes four managed-control operations on its product
facade:

- `sentinel_managed_enrollment_status(asset)`;
- `sentinel_managed_invite(asset)`;
- `sentinel_managed_withdraw_invitation(asset, invitation)`;
- `sentinel_managed_revoke_enrollment(asset, enrollment)`.

Each operation first requires a locally known owner/admin membership and then
uses the server as authority. Asset, invitation and enrollment identifiers are
UUID-validated before the network. Null/missing server authority is mapped to
`not_found`; false withdrawal/revocation outcomes are mapped to
`managed_state_changed` rather than treated as success.

The status parser is deliberately fail-closed. It accepts exactly the reviewed
seven fields, exact booleans, known lifecycle states, canonical lowercase UUID
identifiers and RFC 3339 expiries. Active enrollments must carry their
withdrawal identifier and expiry; other enrollment states must not.
Outstanding invitations must carry their cancellation identifier and expiry;
other invitation states must not. Invitation answers must contain exactly the
invitation id and a 64-character lowercase hexadecimal one-use secret.
Malformed server data is `bad_managed_status`. The core never persists the
secret.

The Flutter bridge and UniFFI adapter expose the same product surface in the
same change, with generated Dart, Kotlin and Swift binding source regenerated.
The Sentinel asset screen shows the control only to owners/admins for host or
device assets already admitted by the server. It presents exact
enrollment/invitation state and actionable expiry, requires confirmation
before minting, cancellation or revocation, does not silently replace an
outstanding invitation, refreshes authority state after a changed-state
failure, offers an explicit check-again action after a status failure, and
keeps a minted secret visible even when the reread fails. Copying the secret
succeeds only after the platform clipboard accepts it and then says so in the
bilingual interface. The copy states that these are database-authority changes
only: they install nothing, change nothing on the asset, and are not network,
device, rollback or execution proof. All new user-facing strings are
bilingual; new French strings remain marked `[FR self-authored]`.

## Regression, mutation and live integration evidence

Focused and full core validation passed:

- `cargo clippy -p dutiva-core --no-default-features --features sentinel --all-targets -- -D warnings`: exit 0;
- `cargo test -p dutiva-core --no-default-features --features sentinel`:
  121 passed, 0 failed, 2 ignored. The two ignored tests are the disposable
  live-harness entry points; they were not counted as passing there. Both were
  executed explicitly by the live harness below.

Mutation sensitivity was checked in two places:

- broadening invitation-secret parsing back to uppercase hexadecimal made
  `managed_invitation_shape_is_fail_closed` fail by accepting
  `ABAB…` as a token;
- nesting the one-time secret back inside the successful-status branch made
  the widget regression fail because the secret had zero renderers after the
  injected reread failure.

Both implementations were restored byte-identically after the drills.

The canonical Sentinel SQL validation passed after migration 0061: 1,156
`ok` assertions, including the deletion-pending `enrollable=false` regression,
plus the managed authority race and migration rollback drill.

The canonical disposable live check passed:

```sh
bash tool/backend_checks_local.sh sentinel-live
```

It creates a new PostgreSQL 18 container, applies the stand-in plus all 61
Sentinel migrations and disposable fixture identities, starts bare PostgREST
14.1 with a scoped JWT secret, places only a test `/rest/v1` adapter in front
of it, signs disposable member JWTs, and drives the real Rust core over HTTP.
No production project, member data or device is involved.

The first live core test created an organization, queued and synced a real
host asset, read the empty managed status, minted an invitation, validated its
shape, withdrew it twice as exact terminal retry, rejected a wrong invitation
id as `managed_state_changed`, minted a second invitation, and confirmed
a foreign tenant's host asset is not enumerable (`not_found`). It printed
`SENTINEL_LIVE_INVITATION_PASSED`.

The harness then inserted an active enrollment fixture directly in SQL because
the proof-bearing enrollment endpoint remains non-deployed. The second live
core test reopened the same encrypted vault, read the exact active enrollment,
revoked it twice as exact terminal retry, verified the second invitation
was withdrawn with it, rejected a wrong enrollment id as
`managed_state_changed`, and printed `SENTINEL_LIVE_REVOCATION_PASSED`. The
harness independently counted exactly one revocation row and zero outstanding
invitations before printing `SENTINEL LIVE POSTGREST CORE PASSED`.

Product validation passed:

- Sentinel `flutter analyze`: no issues;
- Sentinel Flutter suite: all tests passed through final counter `+56`,
  including English/French, dark/laptop, ordinary-member hiding,
  unsupported-kind and pending-first-admission hiding, confirmation refusal,
  changed-state refresh, cancellation, revocation, retry after a failed status
  reread and the failed-reread one-time-secret regression;
- `packages/dutiva_l10n` analysis and tests: no issues, all tests passed;
- Kotlin UniFFI/JVM validation: 33 tests, 0 skipped, 0 failures and 0 errors
  against the real all-products native library;
- `dart run tool/check_wording.dart`: clean;
- full `tool/gates.sh` on the implementation tree: `== all gates passed`,
  exit 0, including Sentinel analyze/test, dependency-security, WASM, static
  contracts, generated-catalogue checks and documentation validation. After
  this evidence line was inserted, `dart run tool/check_docs.dart` was rerun
  clean for the final documentation-only delta.

## Documentation corrections in the same change

`docs/wiki/Core.md` documents the four product-core calls and the two new
failure codes. `docs/wiki/Sentinel-App.md` documents the owner/admin asset
control surface, one-time secret handling, explicit cancellation before
replacement, and the database-authority-only boundary. The French review
catalogue was regenerated. The Sentinel integration handoff now points here
rather than treating foreign-asset product integration as unproven.

## Boundary

This proves the real product/core/binding/UI path against disposable migrated
PostgreSQL and PostgREST. It does not prove the non-deployed proof-bearing
enrollment endpoint, device key generation, agent installation, QR/manual
secret transfer, native executor, network delivery, dispatch, rollback,
execution, offboarding uninstall, production TLS/WAF/credentials, a production
migration or a physical-device/browser accessibility matrix. The active
enrollment in the live drill was inserted directly as a disposable SQL fixture
precisely because managed enrollment execution remains unauthorized and
unimplemented. Swift compile evidence remains absent on this Linux runner.

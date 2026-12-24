# Validation 0112: Sentinel managed-plan review reservation

Date: 2026-12-20
Status: disposable validation complete; no production migration, deployment,
device agent, command admission, dispatcher use, execution or merge

## Evidence gap

Validation 0111 gave owners and admins confirmed approval/withdrawal actions,
but an approved plan still could not receive its required review reservation
through the member-facing product. Before migration 0064, a disposable
PostgreSQL 18 probe through the schema at migration 0063 reproduced:

```text
ERROR: function public.sentinel_managed_reserve_review(unknown, unknown, text) does not exist
```

The only reservation RPC was the four-argument service-role surface. It took an
actor explicitly, was not executable by a member-facing authenticated caller,
and therefore could not honestly be wired to the product as a person action.

## Implemented correction

Migration 0064 adds a three-argument authenticated public reservation surface.
It derives the actor from `auth.uid()` rather than accepting caller-supplied
identity. The internal reservation path now distinguishes tenant administrator,
tenant member, authenticated foreign caller and service principal evidence, and
refuses an authenticated call whose explicit internal actor differs from
`auth.uid()`. The service-only four-argument public function remains outside the
authenticated exposed-function surface for existing inert backend authority
fixtures. Reservation semantics are unchanged: the exact approved immutable plan
and lowercase SHA-256 parameter digest are revalidated under the backend's
parent-to-child locks; an exact retry reconciles `already_reserved` only while
current authority remains admissible. That reconciliation is evidence, not fresh
authority.

The Sentinel core exposes the mutation only after strict canonical UUID/digest
validation. It accepts exactly `reserved_for_review` or `already_reserved`;
`refused` maps to `managed_state_changed`, while null, boolean, wrong-case or
otherwise malformed responses fail as `bad_managed_plan_page`. Flutter bridge
and UniFFI expose the same logical method in the same change, with generated
code regenerated and merged additions-only where raw UniFFI output otherwise
reintroduces formatting drift.

The asset-screen review card now requires explicit confirmation before reserving
an approved unreserved plan. Its bilingual copy states that the act records only
review evidence and is not command admission, network delivery, device execution
or rollback proof. A reserved row keeps withdrawal visible but does not offer a
second reservation.

## Evidence

Canonical disposable PostgreSQL 18 validation passed end-to-end, including the
complete `sentinel_test.sql`, managed race and migration rollback suites. The
new regressions prove that the service-only four-argument public function is not
member-facing, direct internal actor impersonation is refused, a wrong digest is
refused, the exact plan actor can reserve once, an exact retry is
`already_reserved`, an ordinary member is refused, audit rows use
`tenant_admin` for the member-facing action, and no auth user identifier is
embedded. The exact authenticated exposed-function allowlist was deliberately
updated for the new reviewed RPC.

Focused core regressions passed 2/2 for exact RPC payload, accepted
`reserved_for_review`/`already_reserved` outcomes, changed-state mapping,
malformed response fail-closed behavior and malformed input rejection. Mutation
sensitivity was demonstrated by replacing strict outcome validation with an
unchecked wildcard acceptance: `managed_plan_review_reservation_fails_closed`
failed with `Ok(())`; the strict implementation was restored and both focused
tests passed.

Final disposable PostgreSQL 18 + bare PostgREST 14.1 validation passed through
real JWT enforcement. The real core approved the pending plan, reserved it for
review, repeated the exact reservation, reread reservation evidence, withdrew
the approval and reread withdrawal evidence. Independent SQL assertions found
exactly one `reserved_for_review` and one `already_reserved` tenant-admin audit
row for the plan. Markers included `SENTINEL_LIVE_PLAN_PAGE_CORE_PASSED`,
`SENTINEL_LIVE_REVOCATION_PASSED`, `SENTINEL_LIVE_OFFBOARDING_PASSED`,
`SENTINEL_LIVE_AUDIT_EXPORT_PASSED`, `SENTINEL LIVE MANAGED PLAN REVIEW
RESERVATION PASSED`, `SENTINEL LIVE MANAGED PLAN READ PASSED` and `SENTINEL
LIVE POSTGREST CORE PASSED`. The independently verified managed-audit export had
16 rows in a genesis chain with terminal hash
`9211c3f2d2a8abf6c30ef7c9db237e1d23986aa42b1e16ade0206a43407aca18`.

Focused Sentinel core clippy passed with warnings denied. Sentinel analysis had
no issues. The complete Sentinel Flutter suite passed 68/68, including
confirmation cancellation, exact fake-core invocation, reservation visibility,
button removal after reservation and continued withdrawal availability.
Generated Kotlin bindings passed 33 tests with 0 failures on the JVM. Swift
generation completed, but no Swift compile evidence is claimed because no Swift
executable is installed in this environment.

`tool/check_product_features.sh` passed every per-product and aggregate
binding composition. The generated French review catalogue checked up to date
at 5,997 strings, generated native strings checked up to date, and
`dart run tool/check_docs.dart` was clean across 277 Markdown files. WASM clippy
for the browser core passed with warnings denied. The full canonical
`tool/gates.sh` run passed end-to-end on the final tree.

## Boundary

This completes only the review-reservation database-evidence action surface. It
does not create command admission, dispatch, a signed command envelope, device
execution, network connectivity, rollback, uninstall, production credentials,
production deployment or release authorization. Command admission remains a
separate later integration gate and must independently revalidate current
authority.

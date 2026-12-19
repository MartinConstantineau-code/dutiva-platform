# Validation 0107: Sentinel managed-asset offboarding product control

Date: 2026-12-19
Status: disposable PostgreSQL/PostgREST/core and widget validation; no production migration, deployment, device agent, managed execution or merge

## Evidence gap and reproduced failures

Validation 0106 integrated enrollment, invitation cancellation and enrollment
revocation, but terminal managed-asset offboarding still had no product core,
binding or screen integration. The status snapshot also had no terminal
offboarding fact, so an archived host or device could not be distinguished
from one whose database authority record was permanently terminal.

Two independent reproductions were established before implementation:

1. A clean checkout of commit `246a7ee0` with the new core regression added
   failed `cargo check -p dutiva-core --no-default-features --features sentinel --tests`
   with `error[E0599]` twice because
   `sentinel_managed_offboard_asset` did not exist on `SentinelCoreRef`.
2. The exact managed-status SQL assertion failed before migration 0062:
   the returned object had only the prior seven fields and no
   `offboarded: false`, while the test expected the reviewed eight-field
   snapshot.

These were implementation defects in the product slice, not test skips or
documentation findings.

## Implemented correction

Migration 0062 extends the administrator-only status read model with exact
`offboarded` database-authority state. The fact comes from the immutable
offboarding evidence row in the same stable read-committed statement as the
organization, asset, newest enrollment and newest invitation. It carries no
secret, digest, key material, parameter or execution capability.

The product facade now exposes `sentinel_managed_offboard_asset(asset)`. The
core first requires locally known owner/admin membership and validates the
asset UUID before any network call. The server RPC's false outcome becomes
`managed_state_changed`; true is the only success shape. Offboarding is exact
under retry: if the first server authority reduction succeeds but local
reconciliation is lost, calling the same method again reaches the already
terminal server outcome and reruns synchronization. After acceptance the core
synchronizes the server-visible estate so the local archive marker comes from
the server's row rather than a device timestamp.

The Flutter bridge and UniFFI adapter expose the same operation and the added
`offboarded` status field in the same change, with generated Dart, Kotlin and
Swift binding source regenerated. Generated Kotlin/Swift additions are
additions-only relative to the previous committed files and remain
whitespace-insensitively identical to raw generator output; `git diff --check`
is clean.

The asset screen now offers offboarding only behind explicit destructive
confirmation. Its copy states the exact boundary: Sentinel's authority record
is terminally archived, waiting invitations are withdrawn and enrollments are
revoked; nothing is uninstalled, recovered, or changed on the network or
device. When offboarded, the screen shows that terminal authority state and
does not offer the action again once local reconciliation has archived the
asset. For an administrator, an offboarded host or device also does not offer
the ordinary unarchive action. While terminal state is still unknown or
unavailable to an administrator for an archived managed-capable asset, the
screen fails closed rather than offering unarchive. A host or device archived
outside managed offboarding still offers unarchive when its status is not
offboarded.

## Regression and mutation evidence

Core regression coverage proves:

- exact server RPC arguments and success mapping;
- exact retry after offboarding;
- changed state for a missing/foreign asset;
- owner/admin checking before any managed network call;
- local reconciliation of the server's archive marker;
- exact retry when the first authority reduction succeeds but a synchronized
  row response is lost, followed by successful reconciliation on the repeated
  call.

Widget regression coverage proves confirmation refusal changes nothing,
confirmation performs offboarding, enrollment/invitation states become
revoked/withdrawn, the local asset is archived, terminal copy appears, all
managed mutation actions disappear, and the ordinary archive/unarchive action
is absent at the bottom of the page. A separate regression proves an ordinary
archived managed-capable asset still offers unarchive when `offboarded` is
false. Separate regressions prove an offboarded asset hides the ordinary
archive action even before local reconciliation, and that an archived
managed-capable asset hides unarchive while offline with pending row
synchronization and terminal state unknown. French visibility is covered.

Mutation sensitivity was checked by replacing the predicate that detects a
terminal or unknown managed archive state with `false` while retaining the
surrounding negation: the offboarding widget regression failed exactly
because one `archive` widget remained visible. The implementation was
restored and the regression passed again.

## Disposable backend and live integration evidence

Canonical Sentinel SQL validation passed after migration 0062: 1,158 `ok`
assertions, plus the managed authority race and migration rollback drill.
The assertions include the exact eight-field empty status, `offboarded=true`
and `enrollable=false` after offboarding, immutable retry evidence,
invitation/enrollment withdrawal, terminal archive behavior and the existing
direct table-privilege refusals.

The canonical disposable live check passed:

```sh
bash tool/backend_checks_local.sh sentinel-live
```

It builds a new PostgreSQL 18 container, applies the stand-in plus all 62
Sentinel migrations and disposable fixture identities, starts bare PostgREST
14.1 behind only the test `/rest/v1` adapter, signs disposable member JWTs,
and drives the real Rust core over HTTP. No production project, member data
or device is involved.

After the existing invitation/revocation phases, the real core offboarded the
same host twice. It observed `offboarded=true`, `enrollable=false`,
`enrollment_state=revoked`, `invitation_state=withdrawn`, and a non-null local
`archived_at` after synchronization. It printed
`SENTINEL_LIVE_OFFBOARDING_PASSED`. The harness independently verified exactly
one offboarding evidence row, `archived_at` present, exactly one enrollment
revocation row, zero outstanding invitations, and audit outcomes
`offboarded>already_offboarded` before printing
`SENTINEL LIVE POSTGREST CORE PASSED`.

Focused product validation passed:

- Sentinel core suite: 122 passed, 0 failed, 2 ignored; the ignored tests are
  the two live-harness entry points and were explicitly executed above;
- Flutter bridge Rust check with Sentinel enabled: exit 0;
- Sentinel `flutter analyze`: no issues;
- Sentinel widget suite: all tests passed through final counter `+60`;
- Kotlin UniFFI/JVM validation: 33 tests passed, build successful, against
  the real all-products native library;
- full `tool/gates.sh` on the implementation tree: `== all gates passed`,
  exit 0, including Sentinel analyze/test, dependency-security, WASM, static
  contracts, generated-catalogue checks and documentation validation.

## Unresolved boundary decision

Ordinary members cannot read the administrator-only managed status. They can
still see Sentinel's ordinary asset archive control. When an archived asset
is terminally offboarded, the server trigger remains the authority and
rejects clearing the archive marker, but an ordinary member has no
administrator-only preflight hiding that control. Solving that honestly
needs either a deliberately reviewed non-secret terminal fact in the asset
row or a different member/operator authority model; this slice does not
invent that policy.

Migration 0062 adds one field to the exact reviewed status object. A server
that still runs only migration 0060/0061 therefore fails closed as malformed
rather than silently guessing terminal state. Backend-before-client release
ordering is required. This slice does not deploy either side, so no
production ordering decision was taken.

## Boundaries

This validation proves database authority reduction, exact retry,
tenant-scoped backend behavior, local estate reconciliation, binding parity
and product presentation in disposable infrastructure. It does not prove
agent uninstall, compromise recovery, network delivery, device stop or
rollback, command dispatch, managed execution, data-access removal,
production connectivity, production credentials/TLS/WAF, deployment,
production migration or physical-device behavior. Swift compilation evidence
is absent because the Swift executable is unavailable on this machine. The
active enrollment fixture remains direct disposable SQL because proof-bearing
enrollment and device agents remain non-deployed.

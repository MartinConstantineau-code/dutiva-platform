# Validation 0111: Sentinel managed-plan approval actions

Date: 2026-12-19
Status: in-progress disposable validation; no production migration, deployment,
device agent, command admission, dispatcher use, execution or merge

## Evidence gap

Validation 0110 made exact plan review visible, but the product still offered no
owner/admin action surface for the authenticated backend mutations. Migration
0019 and its later exact-retry/audit revisions expose
`sentinel_managed_approve_plan` and `sentinel_managed_withdraw_approval`; the
product core, Flutter bridge, UniFFI adapter and asset screen did not.

## Implemented correction

The Sentinel core now exposes approval and withdrawal methods for an exactly
reviewed plan. Approval sends the reviewed canonical plan identifier, lowercase
SHA-256 parameter digest and the plan's own immutable expiry as the deterministic
approval expiry. A response lost after server commitment can therefore be
retried with identical authority facts; backend exact reconciliation is not
fresh authority, and admission/execution remain separate later gates.
Withdrawal binds the immutable plan identifier and is exact-retry safe.
Malformed client facts, malformed approval identifiers, null/non-boolean
responses and unavailable changed state fail closed.

The Flutter bridge and UniFFI adapter expose the same methods in this change,
with generated code regenerated. Sentinel's plan-review card requires explicit
confirmation before either action. Its copy states the exact boundary: database
approval authority/evidence only, never command admission or recall, network
delivery, device execution or rollback proof.

## Evidence

Focused core regressions passed 2/2 for exact RPC facts, canonical RFC3339
microsecond expiry, malformed/changed-state fail-closed behavior and exact
withdrawal calls. Sentinel analysis passed with no issues. The complete Sentinel
Flutter suite passed 67/67, including confirmation cancellation, exact fake-core
calls, approval state, withdrawal state and bilingual destructive/authority copy
coverage already present in the surface tests.

Mutation sensitivity was demonstrated by replacing approval-id canonical
validation with unchecked string return. The focused regression failed as
expected (`managed_plan_approval_actions_fail_closed`); the strict implementation
was restored and the same two focused tests passed.

Final disposable PostgreSQL 18 + bare PostgREST 14.1 validation passed through
real JWT enforcement. In the same harness the real core read the pending plan,
approved it using its exact digest and immutable expiry, reread the approval,
withdrew it, and reread withdrawal evidence. Markers included
`SENTINEL_LIVE_PLAN_PAGE_CORE_PASSED`, `SENTINEL_LIVE_REVOCATION_PASSED`,
`SENTINEL_LIVE_OFFBOARDING_PASSED`, `SENTINEL_LIVE_AUDIT_EXPORT_PASSED`,
`SENTINEL LIVE MANAGED PLAN READ PASSED` and `SENTINEL LIVE POSTGREST CORE
PASSED`. The independently verified managed-audit export had 14 rows in a
genesis chain with terminal hash
`996a215781f8d6667da176c59ad96189955a13a8cb9b0997b6a4304d0a57d8b5`.

Final binding and static evidence passed: `tool/check_product_features.sh`
exit 0, generated Kotlin bindings 33 passed and 0 failed on the JVM, Sentinel
Flutter analysis had no issues, the complete Sentinel Flutter suite passed
67/67, `dart run tool/check_docs.dart` was clean across 276 Markdown files, and
the generated French review catalogue checked up to date at 5,995 strings. The
full canonical `tool/gates.sh` run passed end-to-end on the final tree.

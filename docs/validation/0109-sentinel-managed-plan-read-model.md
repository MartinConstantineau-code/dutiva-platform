# Validation 0109: Sentinel managed-plan review read model

Date: 2026-12-19
Status: disposable PostgreSQL/PostgREST validation; no production migration,
deployment, device agent, command admission approval surface, execution or merge

## Evidence gap and reproduced failure

ADR-0037 requires a managed approval to bind the exact target, operation,
parameter bytes and policy version, and Gate E requires real managed-control
surfaces rather than fixtures. Before migration 0063 the backend had authority
tables and mutations but no administrator-safe read model exposing that exact
evidence for review without direct authority-table access, secrets or auth user
identifiers.

The regression assertion was added before implementation. The pre-fix canonical
Sentinel SQL run reproduced the missing boundary as:

```text
ERROR: function public.sentinel_managed_plan_page(uuid, uuid, bigint, uuid, integer) does not exist
```

## Implemented correction

Migration `0063_managed_plan_read_model.sql` adds
`public.sentinel_managed_plan_page`, a narrow security-invoker wrapper over a
private explicitly `stable` implementation. It is owner/admin-only, asset
scoped, keyset paginated newest-first and bounded at 20 rows per page. A
supporting `(organization_id,asset_id,created_at desc,id desc)` index matches
the cursor ordering.

Each page has exactly ten reviewed metadata fields: read version, tenant,
asset, exact input cursor halves, limit, exact next cursor halves, continuation
state and rows. Each row has exactly 24 reviewed evidence fields:

- immutable plan, asset, enrollment and grant identifiers;
- non-secret organization-membership identifiers for the plan actor,
  enrollment actor, grant issuer and approver;
- enrollment/grant expiry and revocation evidence;
- capability, policy version, immutable parameter format, exact parameter
  bytes as lowercase hex and their exact digest;
- plan creation/expiry;
- approval identifier, approver membership, approval creation/expiry,
  withdrawal and review-reservation evidence.

Rows are raw database evidence. They carry no auth user identifier, invitation
secret, token digest, private key, device public key or device-key fingerprint.
Membership row identifiers are exposed because tenant administrators already
use that non-secret organizational identity scope for control surfaces.

Missing, foreign, unauthorized or unsupported-kind assets return null. A
partial cursor, out-of-range page size or unrepresentable cursor timestamp
returns null rather than erroring or enumerating. Timestamp cursor input is
round-trip checked because PostgreSQL timestamp conversion of an extreme
`bigint` can otherwise wrap silently.

The implementation reads through one stable-function snapshot. It does not
assemble the asset check and page rows from different committed instants. The
read authorizes nothing by itself and is never command admission, dispatch,
network delivery, device execution, rollback or connectivity proof.

## Regression and mutation evidence

The first post-implementation run caught a real input-validation defect: the
extreme cursor probe did not error, but PostgreSQL conversion wrapped and the
function returned rows. The regression expected a null refusal. The cursor is
now round-trip validated, and the corrected suite passes that probe.

Canonical validation passed on the final implementation:

- `bash tool/backend_checks_local.sh sentinel-sql`: exit 0;
- 1,202 `ok` assertion notices in disposable PostgreSQL output;
- 35 assertions specifically naming the managed-plan review boundary;
- exact public/private volatility and authenticated/anon/service/dispatcher/
  audit-exporter privilege boundaries;
- the reviewed exposed-RPC allowlist updated deliberately for the new function;
- cursor-index presence;
- exact ten-field page and 24-field row shapes;
- forbidden auth/secret/key-field absence;
- unsigned, ordinary-member, foreign, unsupported-kind, malformed-cursor,
  zero-limit, over-limit and unrepresentable-cursor refusals;
- exact cursor echo and three-page newest-first keyset traversal without
  repeated rows;
- exact parameter bytes/digest, approval evidence, approver membership and
  review-reservation evidence;
- no approval/withdrawal/reservation evidence on a pending plan;
- exact enrollment/grant expiry and revocation epoch evidence;
- `MANAGED AUTHORITY RACE PASSED`, including concurrent newer-plan insertion
  while four independent sessions read the same second page: every reader
  returned exactly the same older terminal row without boundary duplication;
- `MANAGED MIGRATION ROLLBACK PASSED`.

Mutation sensitivity was checked by weakening the keyset comparison so the
boundary row could be returned again. The same canonical suite failed exactly
at:

```text
FAIL managed-plan review keyset paging does not repeat its boundary row: got f, want t
```

The implementation was restored byte-identically after that drill.

Live disposable validation used PostgreSQL 18, all real migrations, bare
PostgREST 14.1 behind the test-only `/rest/v1` adapter, synthetic tenant JWTs,
direct SQL fixtures and the real Rust core. No production project, member,
device or execution path was involved. The final run passed:

- the existing real-core invitation, revocation, offboarding and audit-export
  completion markers;
- `SENTINEL LIVE MANAGED PLAN READ PASSED`;
- exact first/second page traversal through real PostgREST JWT enforcement;
- exact cursor echo, terminal continuation state, ten-page metadata fields and
  24 row fields;
- exact approved/pending parameter hex and digest bytes;
- exact approval identifier and review-reservation evidence;
- forbidden auth/secret/key-field absence;
- foreign-caller null refusal;
- independent audit verification of 12 rows as a genesis chain, terminal hash
  `6d551392f915ab73d348ce580a10b778cb9a4dd834fd611194c1e7d9fa8d0789`;
- `SENTINEL LIVE POSTGREST CORE PASSED`, exit 0.

`dart run tool/check_docs.dart`, the Sentinel migration-contract tests, the
SQL-aware migration scanner and the complete `tool/gates.sh` suite all passed
on the final tree. The full gate ended with `== all gates passed`, exit 0.
No check was skipped or weakened for this slice.

## Boundary

This is one backend read-model prerequisite only. It is not the managed plan
approval product surface, core strict-shape integration, Flutter/UniFFI binding
integration, approval/withdrawal action integration, a signed command,
dispatcher evidence, device execution, native rollback, production migration,
deployment evidence or release authorization. Those remain separate Gate E/C/D
work.

# ADR closure J–Q — independent bounded verification, 2026-12-08

**Incomplete; no production certification.** Continuation of
[phase H](adr-phase-h-closure.md) and the
[acceptance matrix](adr-final-acceptance.md). No ADR amended, no product
backend changed, no member data, external service request or deployment.
Do not treat a proposed correction or static inspection as acceptance.

## Baseline

Platform main 81c5a5a11162830d11f125cbfdacd73a713e768c; matrix SHA-256
0abdd979bab2b62397ec08b877d016d5b4ba1619ac9af5ffd701999a63dc4dbb.
HR, Ops, Wellness and Invest main still match the phase-H pinned heads.
Press, Sentinel and Library named projects still return 404. Membership
search did not establish alternative paths. Node 22.16.0, TypeScript and
Python available; Rust, Dart/Flutter, Deno, PostgreSQL, Docker and direct
GitLab cloning unavailable. All tests used synthetic data.

## J — organization authority

Actual Ops helper supabase/functions/_shared/agentAuthorization.ts from
3577032bae29dd727b7bec12228a0e0158459f3a40bb3f3ffa96afe2323ca7b4,
SHA-256 c22644c5e2e3161ce53b7a08742282661cd7e2ef40cb38fa574b808ebc14aaab:
128 action-kind × ceiling × execution-stage combinations passed;
3 additional expected-behavior checks passed (canonical key ordering,
array ordering distinction, omitted-kind default); 5 observation tests
reproduced malformed input defaulting to act. Ops migration 0007 has
a database validity constraint, so this is defensive hardening, not
proof of exploitable production access. Candidate preserves omitted kind
default and all 128 legitimate combinations, refuses malformed container
or explicitly invalid kind value; 141 candidate assertions passed and
strict TypeScript check passed. Candidate is uncommitted in Ops; full
checks, callers and database behavior not reproduced.

HR advisor-agent-action/index.ts lines 416–437, Ops ops-ai/proposals.ts
lines 246–309: expiry checked before current-authority read and claim;
final conditional claim lacks expiration predicate. A timing gap is
identified statically, not reproduced against the database. Add exact
expiry at database claim time, and review transactional freshness of
membership, module, role, ceiling and digest with actor/tenant scope
and single-consumption; use real concurrent sessions and deliberately
delayed authority reads. External effects cannot be rolled back by DB
transaction; test ambiguity/undo separately. No unilateral policy change.

The preceding phase-I HR payload date/email patch remains locally tested
(39 cases) but uncommitted pending full HR checks and email compatibility
review. No backend change pushed here.

## K — memory lifecycle

Reviewed Wellness migration 20261207000000_portal_memory_consent_v2.sql
and Invest 0041_memory_consent_v2.sql: account epoch lock, owner-scoped
receipt, distinct withdrawal revision bump, revoke-all epoch bump,
tombstone, stale positive operation rejection and current snapshot on
receipt replay present in the apply RPC. Invest additionally gates
positive operations on access entitlement. Legacy positive routes and
direct insert/delete restrictions appear in each migration.

2026-12-14 update: both migrations now avoid PostgreSQL's volatile-default
table rewrite for `change_seq` (the column is added, existing rows are
backfilled as rows, then the sequence default and NOT NULL constraint are
installed). Disposable PostgreSQL 18 cutover fixtures now insert legacy
mirrored memory rows before the v2 migration and verify after it that the
founder-approved positive consent state remains retrieval-eligible, each
old row gains a unique sequence at revision 0, a wrong observed revision
is stale, and a correct versioned operation continues from the migrated
revision. Full Invest (`264` RLS checks, `0` failed) and Wellness suites
pass with that verification in the migration path. Live disposable
PostgREST 14.1 RPC evidence in both products shows exact creation replay,
altered-operation key conflict, legacy positive consent failing closed,
and unconditional withdrawal clearing consent. Concurrent
grant/withdraw/revoke-all races, erasure and client reconciliation remain
covered by the existing suites. Production row counts, migration timing,
production application and a real invited-member sync remain operational
gates; no production migration or member data access was performed.

## L — inference and voice

Actual Wellness fetchGuard.ts and _shared/voicePermits.ts from
77526462b4f0e2366e24376102ae537b066fcb3e9b475fe9bc47406bd2b0f65d:
SHA-256 076377b592bcabd525663b6d5a49d1295b7f567b4a1cedd91882ed4c87a4121b
and fb7733002e6d9a7ad33c4655c178ccf28e872568db6b002a06042f4bd692bd7a.
22 helper checks: 11 fetch guard (10 expected restriction/normalization
checks, one observation), 11 voice digest/config/UUID/Unicode checks.
Observation: arbitrary allowlisted public-health path preserved, even
a synthetic private marker. mira-chat/tools.ts 402–419 sends the
selected URL to an external fetch service; web_search 364–378 relies
on generic-query instruction and length cap. Path restriction is not
proof of private-context exclusion. Review trusted exact public URLs
and independent data minimization for model-generated search terms;
do not silently remove an approved capability. No external requests
made and no live leakage asserted. Helper tests do not execute SQL
permit issuance/consumption, safety routing or dispatch revocation.

Wellness external-inference migration 20261209000000 removes residency
exemption, requires consent for cloud/Bedrock and excludes external
mixed ambient/embed routes. In-service inference authorized; hosted
activation and named processor/privacy review remain separate.

## M — Library

ADR-0028 decisions 10/11 and ratification L310/L312 remain open.
Core shelf.rs L1226–1232 and L2063 explicitly reject synced storage.
Existing own storage is not evidence for Dutiva-managed synced storage.
Backend 404, Android playback gate deferred under web-first decision.
Need authorized backend repo, encrypted-only metadata and quota
reservation/accounting against mock S3 and disposable DB, atomic quota
limit under concurrency, no over-quota deletion, interrupted upload
resume, recovery, erasure, isolation. No provisioning. Legal/privacy
and actual provider residency verification separately required.

## N — implementation parity

Eight actual native cargokit.properties files at baseline retrieved
and SHA-256 verified against local copies: all 24 profile assignments
select expected product and debug extras. Old grep check reproduced
acceptance of a release flag containing the correct product plus
another product and preview. New check_native_product_flags.py and
test_native_product_flags.py, committed cf456d2a1d7ae6013f49554e52c0a3e6cf5feb56,
reject such drift and are invoked from check_product_features.sh.
All 8 current configs and 12 mutated configs checked, 3 unittest groups
passed; CLI passed. Committed checker/test hashes match tested sources.
No actual Rust/Flutter/native/web builds or accessibility, bilingual
visual or device tests rerun. Explicit expected debug extras are current
configuration policy, update when authorized architecture changes.

## O — atomic closure

Matrix-only check rerun: 359 unique anchors, 262 binding, 54 previous
local passes, 189 partial, 17 operational partial, 2 unverified; 97
nonbinding. Generated local machine-readable queue retaining each
binding anchor's exact source, prior evidence, commit and exception.
All 262 independent atomic status fields unresolved; route suggestions
are triage only. Deduplicate Library ratifications against decisions
10/11; split compound ADR-0001 inference and ADR-0025 current/historic
topology. Need individual assertions and full-source context before
status changes. No new complete atomic inventory claimed.

## P — integration

MR !144 remains draft, main unchanged. Prior branch pipeline
3168413095 had 8 quota-failed jobs including six required. HR, Wellness,
Invest unchanged quota failures; Ops nominal success but both security
jobs failed quota. Do not merge based solely on isolated checks.
Ops and HR product candidates remain local. New platform guard is on
MR branch only; full mandatory gates not run. Preserve gate failures,
do not bypass. Source commit != integration test != deployed revision.

## Q — release readiness

Invest .gitlab-ci.yml lines 48–72 contains main-branch Vercel production
deploy and Supabase function deploy gated on configured CI variables;
do not retry deploy-bearing main pipeline as a test-only operation.
Use isolated non-production runner, verify rule selection, migration
upgrade/rollback, exact deployed revisions, provider configuration and
consent notices, product/host isolation and synthetic smoke tests
only after separate release authorization. Privacy/legal and founder
decisions in phase H remain open. No live service, secrets, settings or
provider activation changed.

## Reproduction and scope

Local execution: 158 actual-source Node assertions including 6
observations of existing weak boundaries; 141 candidate Node assertions;
strict TypeScript check; 3 native guard unittest groups (8 baseline
files and 12 mutation cases), matrix-only integrity check.
Do not sum as independent architectural acceptance tests; cases overlap
and test only helper/configuration semantics. Product source/patches
are not copied into the public platform repository. Preserve local
package separately; mandatory product and platform gates remain open.

The program has advanced through J–Q at bounded scope; none is declared
fully accepted. Restore test environment and access, resolve the
transactional tests, integrate the narrow corrections, and complete
atomic verification before release. No background work is implied.

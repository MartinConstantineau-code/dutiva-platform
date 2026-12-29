# Sentinel managed protection: engineering foundation

Governing decision: [ADR-0037](../archive/adr/0037-sentinel-managed-protection.md).

## This tranche

The Sentinel-only Rust module `sentinel_management` defines an inert
capability catalogue, immutable target/plan identities and a hypothetical
enrollment, grant and exact-plan approval matcher. It deliberately returns
a planning-contract match, never an execution authorization. It has no
credentials, network, persistence, host calls or binding/UI entry points.
All capabilities are planned; all currently require individual approval
until operation-specific standing-grant rules are implemented and tested.

## Threat model and next gates

| Risk | Required production control | Evidence still needed |
| --- | --- | --- |
| Cross-tenant or replacement-device targeting | Server-bound tenant/asset/enrollment identity; independent executor verification | Two-tenant and re-enrollment integration tests |
| Forged or stale grants | Fresh membership and delegated-role check, server-issued scoped grant, revocation and expiry | RLS and concurrent revoke/dispatch tests |
| Approval rebinding or replay | Canonical immutable payload digest, signature, atomic single-use consumption and idempotent command ledger | Concurrent consumption, replay and mutation tests |
| Compromised executor or supply chain | Signed packages and commands, restricted operation schema, isolated privilege and secure enrollment | Signature, rotation and compromised-agent drills |
| Firewall lockout | Preflight management path, staged change and local recovery | Isolated lab connectivity and failure tests |
| Encryption data loss | Customer-controlled verified recovery material, power and recovery readiness | Lab reboot, interruption and recovery drills |
| False success | Independent check, explicit partial/unknown outcomes and immutable audit evidence | Fault injection, drift and offboarding tests |

The simulator does not implement or prove those server/executor controls.
Never turn its result into a command. No blanket prohibition on managed
security execution is introduced by this development boundary.

## Dependency order

1. Inert catalogue and planning matcher (this tranche).
2. Backend enrollment, role-scoped grants, revocation, one-use authorization
   and audit, with adversarial integration tests. Use Sentinel's own backend.
3. Signed command envelope and executor simulator, then isolated native agent
   and provider-adapter lab.
4. Host firewall adapter with connectivity-preserving staging and recovery.
5. Encryption adapter after demonstrated recovery drills.
6. Desired state, drift and bounded standing-grant enforcement.
7. Additional endpoint, cloud, network, backup and identity adapters.

No production release or client deployment is claimed. Backend write access,
test infrastructure and platform choices must be established before live
execution work.

## Second tranche: test-only execution lifecycle

The `sentinel_management_lab.rs` test module models firewall and encryption
preflight, a second authorization check at simulated application, single
application per plan, one unresolved run per tenant/asset, exact-plan
evidence, reported success distinct from verified success, unknown/partial
outcomes and recovery observations. It is compiled only with tests. No
real command, signed envelope, storage, recovery-key handling or adapter
exists yet. Its boolean inputs model evidence; they are not evidence.
The in-memory ledger does not prove durable or concurrent replay safety.
Six additional test cases are authored. Test execution and compilation
remain pending CI or a compatible local Rust toolchain.

The production enrollment protocol remains a separate backend change:
administrator-authorized one-use enrollment invitation; proof of possession
of a device-generated key; immutable tenant/asset/enrollment binding;
fresh role and revocation reads; durable one-use command admission and
an independent executor check. Offboarding revokes the enrollment and
cancels pending work; replacement identity cannot inherit old approvals.
Actual cryptographic formats, transactions, RLS and adversarial tests must
be implemented in the Sentinel backend before connecting any executor.

## Third tranche: signed-command interoperability contract

The test-only reference in `tool/sentinel_command_contract.test.mjs`
uses Ed25519 over an ASCII, LF-delimited, domain-separated version 1
envelope with a fixed field order. It binds the key, command, tenant,
asset, enrollment, actor, grant, approval, capability, policy version,
SHA-256 of exact payload bytes and issue/expiry timestamps. Identifiers
are constrained ASCII; integers have canonical decimal spelling; extra
or missing fields are rejected. Proposed command lifetime is at most
300 seconds. The synthetic fixture key is public, never a trust anchor.

Local execution with Node 22.16.0: six tests passed. Python cryptography
46.0.4 independently reproduced the fixture signature and verified it.
The reference has no runtime integration and the tests do not prove
server authorization, enrollment, concurrency or replay protection.
Signature verification can succeed twice; atomic consumption is required.

For production, resolve the signing key through a provisioned, revocable
tenant-scoped trust anchor, never from the envelope. Match the envelope
against fresh authenticated enrollment, role, grant, policy and approval
records, and consume the command/approval once in a database transaction.
Recheck on the executor, reject unsupported typed payloads, and retain
durable outcome and recovery evidence. The signed digest binds exact
bytes but does not itself establish the semantics of those bytes.
No live operation or private client key was used.

## Fourth tranche: durable admission and replay fixture

The Python standard-library test `tool/sentinel_admission_test.py` uses a
temporary SQLite database, independent connections and a serialized write
transaction. It checks current synthetic role, enrollment, key identity,
grant and exact approval binding before atomically recording one admission
per command and approval plus an audit outcome. It models revocation,
key rotation and replacement enrollment. A failed audit insert rolls back
the admission. The eight-worker contention case accepts one request and
records seven replays. All six tests passed locally on Python 3.13.5;
the six earlier Node cryptographic tests also passed on rerun.

This is a reference fixture, not the production database or an executor.
The caller's fixture flag is not cryptographic verification, and the clock
is injected for deterministic tests. The audit is transactional but not
tamper-evident or append-only against a privileged writer. PostgreSQL
implementation must use authenticated identities, server time, actual
signature verification, constraints and locking, RLS, protected audit
storage and fresh revalidation at dispatch/execution. Test admission
versus concurrent revocation and multi-tenant isolation in PostgreSQL
before exposing any client operation. No live client systems were touched.

## Fifth tranche: device enrollment and offboarding fixture

The isolated Node test `tool/sentinel_enrollment_contract.test.mjs` uses
ephemeral Ed25519 keys and an in-memory SQLite database. It models scoped
administrator invitations with random opaque tokens (only their SHA-256
digests are persisted), a random challenge, proof of possession bound to
the invitation, tenant, asset and public key, atomic consumption, competing
invitation withdrawal, active-key uniqueness, and revocation. Replacement
enrollment receives a new identity. Offboarding withdraws outstanding
invitations even when no device has enrolled.

Seven tests passed on Node 22.16.0, and the earlier six command-envelope
and six admission tests passed again (19 executed tests in total; 12 Rust
tests still unexecuted). Node's SQLite API emits an experimental-feature
warning. This fixture is deliberately not a production identity service:
the role table, asset scope, expiry and clock are synthetic, no durable
key store, RLS, audit or transport is provided, no physical device is
authenticated, and active-key uniqueness does not permanently ban a
previously revoked key. Production must bind verified inventory and the
authenticated inviter, securely deliver one-use tokens, enforce expiry
using server time, bound and rate-limit requests, prevent reactivation of
compromised keys, establish key custody/rotation and revoke linked
command grants atomically with offboarding. A real client-side agent
must keep private keys in the supported platform's secure store.
No real client systems or credentials were used.

## Sixth tranche: integrated enrollment and signed admission

The test-only `tool/sentinel_integration_contract.test.mjs` reuses the
enrollment and signature fixtures and models transactional admission,
dispatch revalidation and signed device receipts. Signer trust is looked
up by tenant and signer ID. Exact canonical approval is required even
for a correctly signed modified command. The fixture rejects replay,
expired or revoked authority at dispatch, replacement enrollment and
foreign or revoked device receipt keys. A successful signed receipt
moves a run only to awaiting independent verification.

Local Node 22.16.0: 19 tests passed (13 existing plus six integration
cases); Python 3.13.5: six existing admission tests passed. There are 25
executed tests and 12 unexecuted Rust tests across the branch. This is
an in-memory integration fixture, not a deployed agent or backend.
Its grant is simplified; the separate SQLite admission fixture exercises
more detailed scope matching and durable audit transactions. No actual
network transport, independent evidence collector, timeout reconciliation,
durable integration ledger or production key management is implemented.
A revoked device receipt leaves an applying run unresolved; production
must reconcile it without assuming no external change occurred. No
client system was modified.

## Seventh tranche: durable reconciliation and desired-state evidence

The test-only `tool/sentinel_reconciliation_test.py` uses file-backed
SQLite and independent connections. A receipt moves an operation to
awaiting evidence; a timed-out operation becomes unknown, not failed
or successful. An unresolved operation blocks a second operation on
the same tenant/asset. Synthetic independent observations are bound to
tenant, asset, enrollment, policy revision, sequence and observation
time. A matching post-start observation verifies desired state; a
mismatch requires recovery. Drift and stale coverage are distinct.
An audit failure rolls back the evidence and transition. A new policy
cannot close an unresolved operation from an earlier revision.

Eight tests passed on Python 3.13.5; the six admission and 19 integrated
Node tests passed again (33 executed, 12 Rust tests outstanding).
The 30-second timeout and 60-second freshness interval are fixture
values, not production requirements. No real evidence collector,
authentication, actual recovery operation, durable dispatch integration
or historical-policy reconciliation procedure is implemented. The
independent-source flag is hypothetical, not authentication. The
fixture's seeded policy and target are fixed, and the simple string
comparison is not a platform-specific security check. Production
requires typed evidence, authenticated sources, server-derived time,
versioned policy history, protected audit and an operator recovery
workflow for unresolved old versions and replacement enrollments.

## Eighth tranche: platform-specific firewall observation contracts

The lab-only `tool/sentinel_adapter_contract.py` distinguishes three
non-equivalent observations: Linux nftables IPv4/IPv6 input base-chain
default policies, Windows enabled/blocked inbound defaults for all
three ActiveStore profiles, and macOS application firewall enablement.
Windows and macOS inputs are collector-normalized projections, not
native command output. Strict parsing rejects malformed, duplicate,
oversized and incomplete data as unknown where it affects the observed
predicate. No network reachability, full ruleset effectiveness or
compliance verdict follows from a match.

The native source contracts are based on the libnftables JSON schema
(https://man.archlinux.org/man/libnftables-json.5.en), Microsoft
Get-NetFirewallProfile documentation
(https://learn.microsoft.com/en-us/powershell/module/netsecurity/get-netfirewallprofile),
and Apple's application firewall description
(https://support.apple.com/en-us/guide/security/seca0e83763f/web).
The proposed adapter matrix is Linux nftables and LUKS, Windows native
firewall and BitLocker, macOS application firewall and FileVault.
Actual platform support, policy ownership conflicts, privileges,
management connectivity, recovery material availability, and rollback
or irreversible-action disclosures require isolated native lab tests.
Do not claim that FileVault, BitLocker and LUKS share recovery semantics.
No encryption collector or deployment adapter is implemented here.

Nine new tests passed on Python 3.13.5; the 14 earlier Python and 19
integrated Node tests passed again (42 executed, 12 Rust outstanding).
No live host calls or security changes were made. Native tools and
Rust were unavailable locally. The 1 MiB snapshot limit is a proposed
lab bound, not a deployed product setting.

## Ninth tranche: encryption observation and recovery readiness

The test-only `tool/sentinel_encryption_contract_test.py` models normalized
BitLocker conversion and key-protection status independently, FileVault
pending/enabled states, and LUKS active mapping plus explicit coverage.
Mapping state alone does not establish encryption of all required data.
An exact declared volume inventory is required; missing, duplicate or
unsupported observations remain unknown. Conversion in progress is not
verified protection. The synthetic readiness matcher binds client, asset,
enrollment, volume, technology and policy to fresh customer recovery,
restore-test, power, platform and ownership prerequisites. It rejects
extra fields (including recovery secrets); it is not a secret store.

Platform references: Microsoft Get-BitLockerVolume
(https://learn.microsoft.com/powershell/module/bitlocker/get-bitlockervolume),
Apple FileVault deployment
(https://support.apple.com/en-ca/guide/deployment/dep0a2cb7686/web),
cryptsetup mapping status
(https://www.man7.org/linux/man-pages/man8/cryptsetup-status.8.html).
These are normalized synthetic contracts, not native collectors.

Six new tests passed on Python 3.13.5. All previous executable tests
also passed (29 Python and 19 Node cases overall; 12 Rust tests still
unexecuted). The 300-second readiness freshness bound is a proposed
fixture value, not a production requirement. No encryption, key recovery,
native configuration snapshot or rollback was executed. Trusted inventory,
authenticated evidence and native lab recovery drills remain necessary.

## Tenth tranche: signed package verification and compatibility

The lab-only `tool/sentinel_package_contract.mjs` verifies Ed25519-signed
canonical package manifests, SHA-256 artifact integrity, signer package
scope and revocation, declared OS/architecture, capability and package
identity, and strictly increasing integer revisions. Its result is a
fixture verification, never permission to install. Eight new Node tests
passed. A combined rerun passed 27 Node and 29 Python tests (56 executed;
12 Rust tests remain unexecuted). The Python suite reports unclosed
SQLite connection ResourceWarnings in the earlier admission fixture.

The 4 KiB manifest and 16 MiB artifact bounds, revision scheme, platform
list and two capability kinds are provisional laboratory choices. Native
capability discovery, persisted trusted release metadata and rollback
floor, key rotation and compromise recovery, vendor package signature
checks, safe staging and revalidation before installation remain
production requirements. No package is downloaded, unpacked or installed.

An isolated Linux network namespace could be created locally, but native
nftables, cryptsetup and Rust tools were unavailable; Windows/macOS labs
are also unavailable. No native configuration change or recovery drill
was attempted. The next milestone is an isolated native firewall lab with
a testable adapter, not another claim of production readiness.

## Eleventh tranche: disposable native Linux firewall lab

`tool/sentinel_linux_firewall_lab.py` starts a fresh Linux user/network
namespace, refuses the parent namespace or non-loopback interfaces, and
uses two ephemeral loopback TCP listeners. The optional nftables test
checks an empty ruleset, validates a fixed laboratory rule, applies it
only in the disposable namespace, checks service denial and management
connectivity, observes the rule, deletes its own table and checks restored
connectivity. No production configuration is accepted; no real client is
targeted. This is a lab harness, not a privileged production adapter.
Run `python tool/sentinel_linux_firewall_lab.py` on an isolated Linux
runner with Python, unshare, ip and nftables. A skipped mutation test is
not release evidence.

Local results: parent-namespace refusal and actual isolated loopback
connectivity passed. Firewall mutation/restoration was skipped because
nftables is absent; package retrieval also failed at DNS resolution.
Rust and cryptsetup are unavailable. The 29 earlier Python tests passed
with ResourceWarning promoted to errors after explicit SQLite connection
closure in both admission and reconciliation fixtures; 27 Node tests
passed again. Total: 58 passed, 1 skipped native mutation test, 12
unexecuted Rust tests. No client or parent namespace firewall was changed.
GitLab CI and backend access remain blocked; no production deployment
or merge is claimed.

## Twelfth tranche: local agent discovery and restart journal

The laboratory module `tool/sentinel_agent_lab.py` discovers actual OS,
architecture and tool presence without invoking those tools. Presence
does not prove executable trust, platform compatibility or privilege.
Execution is never enabled. Its POSIX local SQLite journal checks a
private owned directory and private regular file, rejects a database
symlink at initialization, records a synthetic operation before apply,
rejects replay and a second unresolved operation, and maps interrupted
runs to unknown after reopening. Only a matching synthetic observation
can release that state. This is not a production service, key store,
authorization layer or executor. The path must have trusted ancestors
and exclusive agent ownership; the fixture does not protect against a
same-UID attacker or path substitution after initialization. The
journal is unencrypted and contains only synthetic IDs and digests.
Windows storage, authenticated receipts, service supervision, verified
executable paths, durable health reporting and actual update execution
remain pending.

Seven new tests passed on Python 3.13.5. The combined regression run
passed 36 Python, 27 Node and two native namespace tests (65 total).
One nftables mutation case remains skipped and 12 Rust tests remain
unexecuted (78 authored overall). Actual discovery reported Linux
x86_64, with nftables and cryptsetup missing. GitLab CI and backend
access remain blocked. No client system or host protection was changed.

## Thirteenth tranche: update ledger and authenticated health fixture

The laboratory update ledger in `tool/sentinel_update_contract.mjs`
reuses signed package verification, stages the exact manifest and artifact
digests, persists an increasing revision floor in SQLite, rechecks
signer trust at simulated application, and keeps installed revision
separate from staged revision. Interrupted application becomes unknown;
new staging is blocked until matching synthetic observation. The
companion health fixture uses short-lived one-use challenges and
Ed25519 verification against a synthetic current enrollment directory.
It authenticates a reported status, not security effectiveness.

Ten new tests passed on Node 22.16.0. Regression: 37 Node tests,
36 Python tests with ResourceWarning promoted to errors, and two
namespace tests passed. One native nftables mutation test is skipped
and 12 Rust tests remain unexecuted (88 authored, 75 passed).
Node SQLite is experimental. No real packages or host services were
installed, no health reports traveled over a network.

The update database assumes a single fresh lab agent and private
trusted storage; its initial revision floor is zero. Production needs
verified installed-version bootstrap, protected storage against rollback
or deletion, authoritative release trust, scoped client authorization,
exclusive service ownership, actual package staging and installation,
and a recovery/cancellation protocol for blocked staged or unknown
updates. The heartbeat fixture has an in-memory challenge map and a
proposed 30-second lifetime; authenticated issuance, rate limits,
expiry cleanup, durable replay protection and secure transport remain
necessary. Native service supervision is not implemented. Rust,
nftables, cryptsetup, backend write access and GitLab CI quota are still
unavailable. No merge or production deployment is claimed.

## Fourteenth tranche: transactional rollout controls

The lab module `tool/sentinel_rollout_contract.py` persists an immutable
tenant/version rollout, exact enrollment set, half-open maintenance window,
parallel admission limit and failure threshold. SQLite transactions enforce
the parallel budget under contention. Unknown operations retain capacity
and block another admission for the same enrollment across versions.
Failure thresholds and manual pause stop new admissions without falsely
claiming cancellation of an in-flight operation. Nine tests passed on
Python 3.13.5, including concurrent requests and reopening a paused rollout.
Regression: 45 Python, 37 Node and two namespace tests passed (84 total).
One native firewall mutation is skipped; 12 Rust tests remain unexecuted
(97 authored overall).

These are synthetic rollout admission and outcome transitions, not
production dispatch, authorization, supervision or a client service.
The maintenance window uses a caller-supplied synthetic integer clock;
fresh grant and independent verification facts are hypothetical. Budgets
and pauses are scoped to a rollout version, not global tenant limits;
exclusion across versions uses enrollment rather than stable asset identity.
Unknown outcomes intentionally lack an automatic resume path. Production
requires authenticated actor and client approvals, authoritative clock,
asset-level locking through re-enrollment, tenant-wide stop controls,
integrated durable audit and reconciliation, authorization rechecks at
dispatch/execution, and a recovery/resume workflow. No native protections
were changed. GitLab CI quota and backend write access remain blocked.

## Fifteenth tranche: bounded standing-grant remediation planning

The laboratory fixture `tool/sentinel_enforcement_contract.py` models a
single narrow operation, restoration of a managed firewall rule, as a
proposal only. It matches synthetic current tenant, stable asset,
enrollment, policy revision, desired state, unexpired standing grant
and fresh drift evidence. It refuses superseded observations, paused
tenants and critical assets; known high-impact actions require individual
approval, and unsupported operations cannot be proposed. A transaction
deduplicates evidence and serializes proposals per stable asset, limits
proposal cadence and escalates failed outcomes without automatic retry.

Nine new tests passed on Python 3.13.5. Local regression: 54 Python,
37 Node and two namespace tests passed (93 total); one native firewall
mutation skipped and 12 Rust tests remain unexecuted (106 authored).
The 60-second evidence freshness, five-minute cooldown and two proposals
per rolling hour are provisional fixture choices, not production policy.
Evidence at identical timestamps is not ordered; production needs a
trusted monotonic observation sequence. This is not an authorization
service: actor/grant issuance, evidence collection, independent settlement,
server time, exact rule parameters, native reversibility and safety checks,
protected audit and a reviewed escalation-resolution workflow remain
unimplemented. No command was dispatched and no client or host protection
changed. CI quota and backend access remain blockers; no merge is claimed.

## Sixteenth tranche: security control dependencies and orchestration

The lab module `tool/sentinel_orchestration_contract.py` plans deterministic
candidate waves over a tenant's exact asset enrollments, policy versions,
capability support and desired control revisions. It rejects dependency
cycles, missing prerequisites, duplicate steps, conflicting desired
revisions for one control and foreign tenant inputs. Independent evidence
must match the entire step and remain fresh, including its transitive
prerequisites. Busy assets cannot satisfy prerequisites or receive a new
candidate; at most one candidate per stable asset is emitted per wave.
Pausing yields no candidates. These are planning results, not dispatch or
execution grants.

Ten new tests passed. Local regression on Python 3.13.5 and Node 22.16.0:
64 Python tests (ResourceWarning treated as error), 37 Node tests and
two native namespace tests passed (103 total); the native nftables
mutation case was skipped and 12 Rust tests remain unexecuted (116
authored). The 60-second freshness bound and lexical candidate ordering
are provisional lab choices. Inventory and independent verification
inputs are synthetic. The planner detects conflicts in desired
revisions, not semantic conflicts between OS policies. It does not
persist plans, enforce concurrency across invocations, resolve historical
evidence or establish the minimum dependency set for any capability.
An emitted candidate may require additional recovery and approval gates.
No native control was changed.

### Production integration critical path

Stop treating the number of fixture tests as release evidence. The next
runtime tranche needs a writable Sentinel backend and an isolated lab
runner with Rust and native firewall tooling. Integrate the following
in dependency order:

1. Persist authenticated enrollment, scoped grants, immutable policy and
   exact approvals in the Sentinel backend with tenant RLS and service
   authorization tests; implement revocation and protected audit.
2. Persist approved plans and dependency edges. Compute eligibility
   against authenticated independent evidence and stable asset identity
   in the same admission transaction; enforce asset locking across
   enrollment replacements, current rollout budgets and tenant pause.
3. Add a signed, short-lived, typed firewall command and native agent
   adapter. Verify current authority at dispatch and execution; record
   intent durably, preserve management connectivity and reconcile unknown
   outcomes. Use the existing isolated Linux firewall lab first.
4. Require an actual firewall apply/verify/restore test, including fault
   injection and recovery, before broadening to encryption. Encryption
   additionally requires native recovery-readiness and interruption drills.
5. Add accessible product UX and independent evidence integration before
   enabling client enrollment or claiming a shipped protection capability.

GitLab CI quota and backend write access remain blocked. The required
native tools and Rust are absent locally. No production service or
merged engineering branch is claimed.

## Seventeenth tranche: backend integration candidate

Reviewed actual Sentinel backend main at
`9600b2c4782e225de75c1690ec13abe2861c8165060d129401782eb17b6c50f5`,
including existing organization/asset composite keys, RLS and grants,
role helpers, migration 0011 and the PostgreSQL test harness.
A proposed next migration and negative SQL test are in
`tool/sentinel_backend_candidate/` on the platform branch for review and
transfer to the backend repository. They are not active migrations.
Backend permissions are still absent and PostgreSQL is unavailable
locally; no SQL tests were run, no schema was deployed and no backend
change was committed. Rerun of existing fixtures: 64 Python and 37
Node tests passed; native lab and Rust were not rerun in this tranche.
See the candidate README for exact integration steps and unresolved
security controls. The candidate is storage-only, not a production
authorization or dispatch implementation.

## Eighteenth tranche: backend review reservation candidate

Added candidate migration 0013 and negative SQL tests in
`tool/sentinel_backend_candidate/` for service-only exact-plan review
reservation and approval withdrawal. The candidate checks server time,
current owner/admin membership, asset/organization status, revocation
and ambiguous enrollment, using parent-to-child locks and a unique
reservation. It does not confer execution permission and has no
dispatch path. The owner/admin-only and read-committed-only conditions
are provisional conservative implementation choices; delegated role
semantics and concurrent revocation/admission tests are still needed.

Backend main was rechecked and remains at the same revision; its write
permission is still unavailable. PostgreSQL is absent locally, so the
SQL and test script were authored but not executed or deployed. See
the candidate README for exact test invocation and limitations.

## Nineteenth tranche: authenticated grant-authority candidate

Reviewed the backend JWT authentication helper and service/user DB
separation. Candidate 0014 proposes individual grant issuance and
revocation RPCs deriving actor identity from auth.uid(), current scoped
owner/admin membership, asset/enrollment binding, server-side expiry,
revocation and lock order. It removes the ordinary service role's direct
grant and grant-revocation insert privilege. Negative SQL tests cover
client and service privilege boundaries, foreign and ordinary member
callers, invalid scope, expiry, unsupported capability and revoked
enrollment. The 24-hour lifetime and owner/admin-only delegation are
provisional, not final product policy.

Local regression was rerun: 64 Python tests (ResourceWarning promoted
to errors) and 37 Node tests passed; native lab and Rust not rerun.
PostgreSQL and Deno are unavailable and the backend repository is still
read-only. No candidate SQL was executed or deployed; there is no
authenticated enrollment proof or signed command dispatch. See the
candidate README for test ordering and limitations.

## Twentieth tranche: device invitation and proof candidate

Candidate 0015 and its negative SQL test implement proposed invitation
issuance, one-time consumption and enrollment withdrawal. A portable
WebCrypto proof verifier binds the exact invitation, organization, asset
and Ed25519 public key; five new Node tests passed. The SQL trusts a
future service to verify the proof and is not a production authorization
boundary by itself. Ten-minute invitation and 30-day enrollment
lifetimes are provisional. No endpoint, native credential provisioning,
or uninstall was implemented.

Local regression: 64 Python tests, 42 distinct Node tests and two
native namespace tests passed (108 total). One firewall mutation skipped
and 12 Rust tests remain unexecuted. PostgreSQL and Deno unavailable;
candidate SQL tests are authored, not executed. Backend permissions and
CI quota remain blocked; no production deployment or merge.

## Consolidation: rounds 21–23

Re-audited the four backend candidates against the backend's existing
schema, RPC and role conventions. Corrected the unreleased enrollment
signature format to bind the invitation token digest (V2), added a
proof-to-consumption service boundary with five tests, strengthened
the candidate public-key constraint and corrected the superseded
invitation SQL fixture. SQL remains unexecuted. The service boundary
has no endpoint and still needs a dedicated scoped DB principal;
ordinary service-role bypass is a release blocker.

Consolidated overlapping Python/Node/Rust CI jobs and added a strict
native gate for an explicitly provisioned disposable lab runner.
Local unified validation passed 64 Python, 47 Node and two real
namespace tests (113 total), with one skipped native mutation test.
Strict native mode returned nonzero as intended because nftables is
absent. Rust, PostgreSQL and Deno remain unavailable. No production
capability was enabled or merged. See the integration handoff for
remaining dependency-ordered work and release acceptance gates.

See the [integration handoff](0037-sentinel-integration-handoff.md) for
consolidated evidence, exact commands and remaining release gates.

## Twenty-fourth tranche: inert backend authority chain validated

The candidate SQL was reconciled with the consolidated Sentinel backend and
integrated as migrations 0015–0020. Validation first reproduced a real
candidate defect: migration 0015 could not apply because its public-key
alteration was split into an invalid fragment and a duplicated trailing
constraint. The migration was repaired before integration. The public RPC
surface was also corrected to Sentinel's established boundary: privileged
implementations live in `sentinel_private`; public entry points are narrow
security-invoker wrappers. Without that correction the existing Sentinel
invariant rejected four security-definer functions callable through the
exposed schema.

Migration 0019 closes the generic-service fabrication gap for the inert
authority records: plans, approvals and approval withdrawals are now created
only through authenticated RPCs that derive the actor from `auth.uid()`, bind
the exact enrollment/grant/plan/digest, lock parent-to-child, enforce current
owner/admin membership, expiry, revocation and ambiguous-enrollment checks,
and keep withdrawal/revocation idempotent. The broad service role retains no
direct insert/update/delete privilege on managed authority tables and no
proof-bearing invitation consumption grant. Clients have no direct table
privilege.

Disposable PostgreSQL 18 evidence: the complete `sentinel_test.sql` migration
and regression chain passed, including the new final-state managed-authority
tests. `managed_race.sh` then passed in the same disposable database: eight
concurrent sessions racing one invitation produced exactly one enrollment,
and concurrent grant revocation/plan creation committed one revocation while
no resulting plan could subsequently be reserved for review. This is real
PostgreSQL concurrency evidence, not a mock. Migration 0020 and
`managed_erasure_test.sql` also passed: verified account erasure removes the
erased grantee's inert grant chain, pseudonymizes other managed-authority
personnel fields with a non-member nil marker, preserves another member's
grant, and verifies that no managed authority field still names the erased
member. Active audit retention and offboarding/rotation semantics remain
unresolved release blockers.

The boundary remains inert. There is no trusted enrollment HTTP endpoint,
TLS/rate-limit enforcement, dedicated scoped database principal, actual
proof-of-possession wiring, typed immutable policy registry, operation
parameters, signed command admission, signer trust, rollout budget,
protected audit, dispatch/execution recheck, reconciliation, device agent or
native adapter. SQL cannot verify Ed25519; the JavaScript proof service is
still an injected-RPC fixture. No production migration, endpoint deployment,
client security change or managed execution occurred.

## Twenty-fifth tranche: expanded disposable native firewall evidence

`tool/sentinel_linux_firewall_lab.py` still confines every mutation to a
fresh Linux user/network namespace and refuses the parent namespace, any
non-loopback interface or a nonempty starting ruleset. It now runs eight
native scenarios rather than the original three: parent refusal, baseline
loopback connectivity, exact apply/evidence/rollback, invalid nftables input
refused before kernel mutation, management-port-blocking input refused before
apply, abrupt helper-process termination after a real applied mutation, an
injected partial firewall state followed by the same abrupt termination, and
a fault-injected extra rule that removes the loopback management path.

The interruption scenarios integrate the durable journal fixture with actual
kernel observation. An applied rule is reconciled only when exact service-drop
evidence exists and no extra rule is present. The partial and management-loss
states remain `unknown`, cannot be closed as success, block retry and are
rolled back while service and management connectivity are restored and no
policy state remains.

On this disposable Linux runner, `unshare`, `ip`, `nft`, Python and Rust are
available. Strict mode executed all eight native tests with zero skips. The
companion checks passed 64 Python fixture tests, 47 Node fixture/service
tests and the 12 Rust `sentinel_management.rs` tests. This replaces the
earlier local result in which nftables and Rust were unavailable. It remains
laboratory evidence only: no external network path, Windows/macOS host,
production adapter crash, kernel/power interruption, persistent offboarding,
independent remote observation, production privilege boundary, signed
dispatch or client device was involved. The partial state is deliberately
injected; it is not claimed to be a naturally occurring kernel fault. No host
or production firewall was changed.

# Rounds 15–20 — finite closure program: execution evidence and open release gates

Baseline platform main 163ff3d8020e5b101b9b44acf8e925b21e39320e.
All review changes are consolidated in existing draft !138
(audit/adr-round-14-client-privacy), including the round-14 rejected
privacy correction. No new production migration applied, provider
contacted, real user/application data accessed, settings changed or
deployment authorized. Review changes are not an architecture certificate.

## R15 — stabilization

Reran all 64 previously established local cases/groups and strict
TypeScript verification of the actual HR pure submission helper.
Node 22.16.0 and Python 3.13.5; synthetic data only. Actual Rust,
PostgreSQL, Dart/Flutter and Deno remain unavailable here. Local
toolchain discovery, including the prior install blocker, does not
substitute for real execution. No browser restriction bypass.
The latest known platform main pipeline 3165733659 failed required
jobs on CI quota. Wellness project/group permissions still null.
Do not declare !138 integration-tested from optional job summaries.
The stabilization exit criterion is open.

## R16 — withdrawal recovery, existing client path

Commits 56b9b049a6ac684f400d528b6a6658c4c7e42396 and
f1f04c73e543fdb5fb8ab39850772d3770e7b443 extend the actual
core/dutiva-core/src/memory.rs implementation. A new positive
consent request is refused while a false-consent operation remains
pending or rejected. A new explicit false request requeues a
rejected false operation, retaining its order and attempts; rejected
positive grants are not requeued. Local revoke-all also selects
already-off synced confirmed rows with rejected withdrawals.
Two Rust tests added, not executed. The SQL statements match
the tested normalized statements in closure_sql.py.

This is a conservative candidate change to consent toggling: a
member cannot immediately regrant before acknowledgement, even
offline. The existing local revoke-all still covers only known
rows, not all server memories. Existing stale queued grants,
server rejection, remote withdrawal confirmation, rejected deletion
recovery, the journey pattern restore path, UI/localization,
and newer explicit grant reconciliation require actual review
and tests. A retry after an explicit request is not proof of
remote completion. The full round-12/13 v2 protocol (durable
versioned local schema/outbox, actual wire dispatch, epoch pull,
versioned create/confirm/withdraw, all legacy writer retirement)
is **not integrated**. PostgreSQL candidates remain withheld.
No new policy acceptance inferred from proceeding with this program.

## R17 — browser own-provider transport

Commit f2a675dc26c25914922d4a36f6b4f5563bcd1e44 adds an explicit
wasm-only own_endpoint marker to the existing HTTP Client. new_own
sets it; the synchronous XHR send refuses it before constructing
XHR. Ordinary product server calls and the native redirect-disabled
ureq client retain their existing path. All four known member-own
Client::new_own callsites (probe, chat, speech, transcription) are
covered by that constructor. No claim that other transports or
routes are covered.

This deliberately suspends browser own-provider network use in
the candidate, rather than permitting an unsafe redirect-following
transport. It is not the requested final asynchronous integration.
The existing error mapping may report unreachable/offline rather
than a dedicated capability refusal; review UI, no silent hosted
fallback, call voice behavior and availability policy before merge.
The safe browser activation choice is proposed, not yet released.

New [worker test](../../tool/round15-20-verification/worker-transport.test.mjs)
actually executes the isolated round-7 worker source under Node
Fetch with two loopback HTTP fixtures, no external network.
Nine focused subchecks passed (Node reports ten including the
parent test): direct response, five redirect statuses each same-
and cross-origin, response bound, timeout and invalid size.
Zero redirect-target contacts. This is **not** execution in
Chromium/WebKit, proof of browser cookies/CORS semantics, bridge
integration, or Rust compilation. Browser integration remains open.

## R18 — organization proposal scope

Commit 409937887565341d48dc22f601a0fd333b07368d adds actual
store schema migration 0041_agent_organization.sql and bumps the
schema version from 40 to 41. New proposals in HR, Press, Ops and
Sentinel store the current membership's organization when filed.
Apply (including automatic path), decline (can call a product
handler) and undo check that stored and current organization
match. Absent membership or old unbound organization proposal
refuses effects. Non-organization product proposals are unchanged.
A Press regression checks new binding, mismatched and null binding,
and same-scope execution; unexecuted Rust test.

This is a local anti-confusion check, NOT fresh server authorization.
No immutable actor identity, transactionally fresh role/module or
ceiling, target/payload/approval receipt or organization server
mutation gate is implemented. A workspace change between generating
a candidate and filing it must be addressed by originating context;
current candidate only captures scope at filing. Lists, dedupe,
logs and cap/withdraw reconciliation are not yet scope-filtered.
Legacy pending proposals remain unbound and may block regeneration
until reviewed; legacy undo can be refused. Do not guess their
organization or silently erase history. A schema 41 vault will
be refused by an older schema 40 app (existing schema guard):
review upgrade/rollback and recovery before release. The actual
server-side freshness and revocation exit criterion is open.

## R19 — trusted speech authorization

Wellness source portal-voice/handler.ts inspected at main
d495743187e50a83ee750345e5e46d05a36c67aa24235ae8f10c34e290e3a8d8.
Both parts and legacy speak routes still take caller text and
configure an upstream after auth/member/rate limit; no trusted
per-text authorization gate is established. Wellness write access
unavailable, so no backend change installed.

[Candidate authorization helper](../../tool/round15-20-verification/voice-authorization.mjs)
validates an exact bounded text, configured server voice, route,
language, owner and provider configuration revision, and sends
only the digest/permit tuple to an injected atomic consumer.
The consumer must be a trusted server implementation checking
current membership, consent generation, provider availability,
expiry, one-use state and trusted non-safety classification.
It must not be provided by the client. Helper refuses malformed,
disabled, mismatched or unavailable conditions. Eight executable
Node tests passed with a fake consumer; actual trusted permit
issuance, database atomic consumption, auth and safety checking,
expiry, real server handler and per-part revocation remain
unimplemented. The fake revocation/one-use tests do not prove
database concurrency. Bind the exact dispatched text and config
before upstream call; no truncation after authorization. Review
Unicode canonicalization and streaming dispatch (revocation
between parts) before release. Separate transcription consent,
local authored text policy and safety recording/platform/caption
path remain distinct. No June server activation.

## R20 — decision-level traceability

The round-11 grouped matrix is augmented by three machine-readable
source indices:
- [ADRs 0001–0012](adr-decision-anchors-0001-0012.json): 113 anchors
- [ADRs 0013–0024](adr-decision-anchors-0013-0024.json): 103 anchors
- [ADRs 0025–0036](adr-decision-anchors-0025-0036.json): 143 anchors

All 36 ADR blob IDs match the current review branch's ADR tree,
all 359 anchor IDs unique, no missing ADR in the inventory. The
mechanical extraction captures numbered decision/rule anchors;
it also includes historical/proposed material and omits some
unnumbered prose. Review source context, amendments, applicability,
binding status and evidence for each; zero marked verified.
This is a review inventory, not exhaustive atomic requirements
or a compliance certificate.

## Executed evidence

| Suite | Result |
|---|---:|
| Existing Node consent/receipt/compatibility tests | 36/36 |
| Existing SQLite transactional reference | 10/10 |
| Existing confirmation-overlay statement checks | 4/4 |
| Existing cleanup tests | 3/3 |
| Existing rejected privacy SQL tests | 8/8 |
| Existing HR helper | 3/3 groups |
| New withdrawal and proposal migration SQL tests | 7/7 |
| New isolated worker checks | 9/9 subchecks |
| New voice helper | 8/8 |

88 cases/groups/subchecks passed, including 64 rerun and 24 new.
The Node worker parent test is not counted twice. Includes deliberate
old-defect reproductions, fake dependencies and reference/isolated
SQL evidence; not 88 production acceptance tests. Strict
TypeScript HR helper check passed. New files and relevant schema
hashes matched local test files, including:
- closure_sql.py: 90377f3c628b4fcbcba580cf150abcb0f2daa7adcdc88ad488dec73bc1be2600
- worker-transport.test.mjs: 1cbf1ba8e14b66b163f89add799b78f13989562abb8ef42522f9aac637572ba6
- actual isolated own_fetch_worker.js: 339157e3ddec5582676f1c8a663d8c384fe319254cceaf2f4294c27b7bc2e834
- voice-authorization.mjs: 4aefaa16bb5c5314a86abcd85c61c9c8efeae4c9eb1af7b0b59cfde20432f0a2
- voice-authorization.test.mjs: 0a8965a53c85607ae7b4f2380ea510e3ebfaee5206baadb6ef3b70f17acb65cc
- migration 0041_agent_organization.sql: e179512b501381d800ee91c9119eb07192c5ce7c310588f4a835e474e2decd9c

Reproduce new suites from review checkout (synthetic/loopback only):
```sh
python3 tool/round15-20-verification/closure_sql.py
node --test tool/round15-20-verification/worker-transport.test.mjs
node --test tool/round15-20-verification/voice-authorization.test.mjs
```
The SQLite test uses actual migration 0002, 0033, 0034 and 0041
copies verified by SHA-256 and the candidate SQL statements.
It does not execute Store migration registration, Rust scope
checks, Rust transaction ownership or all product vault migrations.

## Finite exit gates (do not mark closed from this report)

| Round | Gate | Evidence required | Status |
|---|---|---|---|
| 15 | Stabilization | Required CI/local Rust, PostgreSQL and product/binding tests, !138 review, actual merge | Blocked |
| 16 | Versioned consent | Accepted compatibility, actual migrated core/backends, two-session PostgreSQL, withdrawal and old-client bypass denial | Partial; blocked |
| 17 | Browser transport | Approved capability behavior, real worker integration and browser redirect/CORS/credential tests | Partial; blocked |
| 18 | Organization authorization | Fresh server-side exact actor/organization/action authorization and revocation before mutation; scope and migration tests | Partial; blocked |
| 19 | Voice safety | Authorized Wellness changes, trusted issuer and atomic consumer, actual route integration and safety tests | Partial; blocked |
| 20 | Architecture acceptance | Every binding requirement resolved to accepted status, evidence and actual runtime verification, applicable privacy/legal review | Indexed; open |

Only review artifacts and candidate changes have been committed.
Do not convert unresolved founder/legal policy or production
deployments into implicit approvals. Consolidate in !138 rather
than additional untested MR layers. Next action is obtaining real
runner capacity and Wellness access, then executing the exit gates;
further reference-only rounds will not certify production readiness.

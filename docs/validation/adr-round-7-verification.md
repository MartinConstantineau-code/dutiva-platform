# Round 7 — transactional consent, settlement integrity and executable contract fixtures

Baseline: platform round 6 head 94f6aec2e248079fccd87aad6182870752c96c3a. This branch is stacked on !133, !132, !131 and !130. HR changes extend [HR !10](https://gitlab.com/dutiva-canada/hr/-/merge_requests/10). No main branch update or deployment.

## Candidate production changes

### Local memory state and outbox

In the shared core, confirmation, individual consent changes and local
revoke-all previously updated the row separately from insertion into the
sync outbox. An insert error or interrupted operation could leave local
state changed without its corresponding queued operation. The candidate
patch in core/dutiva-core/src/memory.rs wraps both in one transaction,
including the two operations for a closed Wellness pattern. A helper
allows the existing local revoke-all loop to commit as a unit.

Three Rust regressions inject an outbox failure using temporary SQLite
triggers: confirmation, individual consent withdrawal, and failure on
the second row of revoke-all. Each checks rollback and a successful
retry. These are committed but not executed. The local revoke-all still
only covers records on the initiating device. A failed withdrawal now
rolls back rather than being falsely reported as persisted; the UI must
surface that error and must not present the action as successful.
Server consent epochs, atomic server confirmation with an explicit
consent flag, unknown-device records and stale explicit grant handling
remain unimplemented. Existing account.rs journey-gate reopening can
restore remembered pattern consent; reconcile that with the proposed
fresh-consent rule rather than silently changing the accepted behavior.

### Careers durable submission outcome

HR !10 previously reserved an application and performed its send, but
the outcome handler used two independent updates and ignored their
errors. The round 7 draft adds a service-only settlement RPC to the
unmerged migration 0264. It verifies reservation, queued application,
associated job, allowed outcome and channel, and writes both records
in a single transaction. Settled outcomes cannot be overwritten by
another settlement. The scan counts a submission only after persisted
settlement. The manual handler returns an unconfirmed-outcome error
if settlement cannot be established; it must not trigger another send.
The existing reservation prevents automatic retry.

Added SQL fixtures for missing reservation, wrong job, non-service
privilege, injected second-write failure, successful settlement and
attempted overwrite. The previous two-session cap test remains.
Neither SQL nor Deno tests have run. Required before merge: validate
the migration on a disposable database, run parallel contention,
check role grants, regenerate types, verify UI treatment of ambiguous
outcomes and develop explicit reconciliation of stuck reservations.
Do not infer delivery failure from a lost response. Conservative
capacity accounting and legacy board restrictions remain review items.

## Executed proposed-consent reference model

The executable fixture is
[consent-contract.test.mjs](../../tool/round7-prototypes/consent-contract.test.mjs).
Run from the repo root: `node --test tool/round7-prototypes/consent-contract.test.mjs`.
Local Node 22.16.0: 12 tests, 12 passed, zero failed/skipped. Repository
file content SHA-256 was verified against the executed fixture:
06fd600237c44a591a86ac3fa3f4c446e6d56fb1bc45f6b683dc0dd037b8c0f0.

The model tests confirm/revoke/replay, stale explicit grants, account
epoch invalidation, fresh grant, altered payload with duplicate key,
idempotent withdrawal and revoke-all, competing grants, closed pattern
confirmation, owner isolation and final deletion. It is deliberately
an in-memory sequential reference model, not a migration, production
implementation or evidence of database contention. It chooses to
reject a stale initial confirmation entirely; that choice and
the legacy-client cutover remain open for founder review.

Production receipts must distinguish historical operation outcome
from current authorization state: replay of a successful old grant
may return its prior receipt without restoring access. The client
must not interpret that old acknowledgement as current consent.
Require current revision/epoch reconciliation and actual server context
checks. Test stale create-with-consent and pattern-switch restore
paths too. The reference fixture does not model retention,
expiry, SQL locking, outbox migration or real authentication.

## Browser worker prototype — blocked before execution

[own_fetch_worker.js](../../tool/round7-prototypes/own_fetch_worker.js)
is a standalone prototype of an asynchronous worker using Fetch
redirect:error, credential/cookie omission, no-store, no-referrer,
bounded response size and timeout. It is not integrated with the
Rust/Wasm HTTP seam or deployed. The caller's configured endpoint
validation and authenticated bridge are not implemented.

[test_browser_fetch.py](../../tool/round7-prototypes/test_browser_fetch.py)
provides a loopback-only fixture for five redirect statuses at same
and different origins, a direct success, size limit and timeout
(13 planned cases). The JavaScript syntax check and Python compilation
passed locally. Headless Chromium 144.0.7559.96 launched, but its
administrator policy blocked loopback navigation with
ERR_BLOCKED_BY_ADMINISTRATOR. Zero browser cases ran; no attempt to
bypass that policy. Repository file hashes match the local fixtures.
Run on an authorized test machine with Chromium and Playwright;
production integration, cross-origin CORS/HTTPS, Safari/WebKit,
cancellation and full request/response limits remain required.
The round 6 Node Fetch result does not prove browser safety.
Prototype files are isolated under tool/, not app assets.

## Organization and voice server gates

A fresh GitLab source search for agent_ceiling in HR, Press, Ops and
Sentinel returned the respective ceiling migration and (in the three
business repos) SQL tests, but no edge function occurrences in the
returned matches. This supports the existing concern that stored
policy and local checks are not equivalent to enforcement at the
server action boundary. Search coverage is not proof of absence of
all equivalent controls. No blanket RLS change: manual domain actions
and assistant-originated actions must remain distinct. Implement
organization-bound proposal identity and server authorization checks
in a reviewed action path, with current membership/role/module/expiry
and ceiling; revalidate queued actions and grouped plans. A local
cache alone cannot guarantee instant offline revocation. Round 6's
missing/malformed policy correction remains untested; an invalid
policy may suppress or withdraw pending suggestions.

Wellness project 87969851 still exposes no project/group access in
the connector response; previous branch creation returned 403.
No new write was attempted. Server-generated voice remains gated
by the proposed trusted text/voice/safety/consent authorization and
requires backend access. Do not activate June server synthesis or
replace offline crisis handling.

## Merge and validation gates

No production deployment, external job submission, live database
access or migration application. Local rustc/cargo, PostgreSQL,
Deno and Dart binaries are unavailable; do not claim product tests
passed. Review latest pipeline job details, not merely pipeline
summary (allow-failure jobs can yield success with warnings).
Platform !130 remains the initial blocked dependency. Invest !16
remains a draft with required SQL checks blocked. HR !10 and this
stack must not be promoted until the actual tests and policy review
succeed. The versioned consent protocol, browser integration,
trusted voice authorization and complete organization revocation
remain outstanding; do not represent these prototypes as completed
production controls.

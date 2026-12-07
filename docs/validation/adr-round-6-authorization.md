# Round 6 — authorization integrity and cross-device consent design

Baseline: platform round 5 head dc34e27be6c883d49fbaaac3d45741338da97fa6. This branch is stacked on !132, !131 and !130. HR changes extend the existing draft [HR !10](https://gitlab.com/dutiva-canada/hr/-/merge_requests/10), not main. No deployment or live data access.

## Completed candidate changes

### Careers (R4-02)

The round 5 handler reconstructed board slug by source, using the last
configured board for automatic submission and the first for manual
submission. With multiple employers on Greenhouse this is not a
destination identity. Round 6 records the exact board slug at discovery,
uses it for both send paths, rejects redirecting discovery requests,
and verifies the application, candidate, board, source and external id
inside the locked reservation. Legacy rows without verified provenance
refuse sending; do not guess or backfill from the current settings.
The existing source/external-id uniqueness remains conservative and
can suppress a collision across boards; review dedupe separately.
Client updates cannot alter job route identity or forge application
delivery status. The known web client skip path remains available
before reservation; queued packages are treated as potentially in flight.
Old unreserved queued packages and compatibility with native skip UI
require review before release.

Tests added: wrong/removed board, direct authenticated route and
submission-status writes, plus a separate two-session PostgreSQL
contention harness (cap=1 must produce one reservation). Run the SQL
fixture and `bash supabase/tests/candidate_submission_concurrency.sh`
only on a disposable migrated loopback DB. No actual ATS submission
is required. The generated schema types still need regeneration. The
reservation is the authorization point, not proof of external delivery;
settlement errors, response ambiguity, consent changes and crash recovery
remain release gates. A first patch attempt exposed a replacement-string
expansion error in the SQL; the draft was corrected from the prior
immutable revision and checked for a single transaction and RPC
definition before the final commit. No migration applied.

### Organization ceilings (ADR-0034)

Static trace: `agent.rs` reads product-specific caps and defaults an
unlisted kind to Act (still bounded by the kind's intrinsic ceiling).
HR reads the cached active organization record in `hr_actions.rs`;
Ops/Press/Sentinel read per-organization metadata from the shared
core. In the old path missing or malformed cached JSON became an
empty cap list, indistinguishable from an explicitly valid empty map.

Round 6 adds `caps_from_synced` to reject this ambiguity: a known
organization's absent or invalid policy yields Off for every kind;
a valid empty object still adds no restrictions. HR's missing record
and the three shared metadata readers use the helper. Added regression
tests for null, array, unknown kind/level, valid empty and valid
restrictive policy. This conservative candidate change may suppress
or withdraw pending suggestions when the organization's policy has not
been synchronized; it does not change manual domain permissions or
prove freshness. No-active-organization behavior is unchanged.
The existing HR test covers local admin ceiling changes and proposal
withdrawal. Full revocation remains unresolved: a valid but stale
cache is not a live authorization.

### Redirect isolation (R4-03)

Local synthetic Node 22.16.0 Fetch test refused 301, 302, 303, 307 and
308 with redirect:error; the target HTTP listener received zero
requests. Reproduction: `node tool/test_own_redirect_fetch.mjs`.
This demonstrates Fetch semantics in Node, not browser/Wasm integration.
Two local Chromium worker attempts timed out; browser verification is
not claimed. Round 5 native no-redirect code remains unexecuted.
The synchronous XHR used by the production core has no redirect-error
option. Do not treat responseURL checks after receipt or CORS as a
pre-dispatch safeguard.

## Proposed memory consent revision protocol — founder review required

This is a candidate contract, not a new accepted ADR or a migration.
Current core `memory.rs` queues Confirm and Consent{allow} independently
without a server version or operation identity. It also implements
global withdrawal by looping over locally visible consented rows; a
memory present only on another device is not necessarily in that list.
In Wellness a closed patterns switch queues confirm followed by
consent(false); the intermediate server confirmation may briefly grant
consent. Round 5's no-op confirm fixes repeated confirmation after
withdrawal, not these broader issues.

Propose a product-local account consent epoch (monotonic server integer)
and a per-memory consent revision. An operation carries a random
idempotency id, memory id, observed epoch and revision, action and
explicit desired consent. The server derives owner from auth, locks
the account epoch first, then owned live memory, and records the
operation outcome in the same transaction. No cross-product identifier.
A duplicate returns its prior outcome without mutating current state.
Never use a device clock to establish authorization order.

- Confirm is one-way and consent is explicit in the request. Repeating
  confirmation cannot grant consent; stale initial confirmation may
  confirm content only if the reviewed contract permits, without
  granting access. A closed journey switch must never produce an
  intermediate positive grant.
- A grant requires the exact current epoch and memory revision,
  confirmed live row, and the relevant product eligibility controls.
  Increment revision when granting; stale grants are rejected and
  must not be silently replayed with refreshed versions. User must
  explicitly choose again after reconciling state.
- Withdrawal is a privacy-preserving operation: once per unique id,
  clear consent and increment revision even if already revoked.
  Repeated delivery of the same id is a no-op, not another revocation.
  Account revoke-all increments epoch and clears all owned live
  server memories atomically, not only those visible on a device.
  Deletion remains final and content-free.
- Local UI can immediately withdraw and suppress context; server-bound
  grants remain pending until acknowledged. Atomic SQLite outbox and
  row update, server receipt before deleting op, and pull/rebase on
  stale version. Offline grant UX and local-only assistant eligibility
  need approval. Avoid a misleading claim of immediate server-wide
  withdrawal while an offline device has not synced.
- Cutover: first deploy version-aware clients and migration in test;
  do not keep a permissive legacy grant RPC callable alongside the
  new path. Decide when old clients become read/revoke-only, how
  queued legacy grants are discarded/reconfirmed, receipt retention
  and expiry, and rollback that cannot reenable stale grants.
  Keep both product backends and binding surfaces aligned.

Acceptance matrix: confirm -> revoke -> replay; consent-on -> revoke ->
replay; device A offline grant vs device B revoke-all; stale initial
confirm; two competing grants; closed Wellness pattern confirm;
lost response/retry; same op id altered payload; other user; final
tombstone; expiry; local-only record never sent; server context
excluded immediately after committed withdrawal; old-client grant
refusal. Test actual SQL concurrency and core outbox, not just a
pure model. Explicit policy choice: whether stale offline grants
ever regain access automatically (recommend no), and the legacy
compatibility boundary. Do not activate until accepted.

## Proposed browser transport implementation boundary

Use an asynchronous Fetch broker in a separate worker, or make the
own-provider call path asynchronous end to end. The synchronous
Rust/Wasm worker cannot block its own event loop waiting for Fetch.
If a separate worker uses a bounded shared-memory response protocol,
only the Wasm worker may wait; keep the UI thread responsive, bound
bytes and duration, copy request data intentionally, clear buffers
and prohibit persistence/analytics. Use redirect:error at dispatch
and no automatic retry/fallback to an external origin. Keep existing
backend and public model-asset transport separate. Test both same
and cross origin, all redirect codes, protocol downgrade, CORS
failure, direct success, cancellation, body forwarding and no
credential/log leakage on real Chromium and Safari/WebKit. Do not
disable an accepted browser own-provider feature without a reviewed
release decision; if no safe transport can be implemented, explicit
temporary suspension is the safer proposed release gate.

## Voice and organization release boundaries

Wellness project 87969851 remains read-only for this connector;
round 5 proposed migration/test are still available. Generated server
speech remains reserved under ADR-0004. Before activation, design a
server-owned short-lived speech authorization bound to member,
approved voice, language, exact text digest, trusted safety
classification, route and consent generation. Never issue generated
speech permission for a safety reply; fixed recording/platform/caption
path remains independent of network. Treat device-authored text as a
separate route requiring an approved server safety/consent policy,
not a caller-declared non-crisis flag. Check permission at dispatch,
reject replay or altered text, and ensure logs contain no content.
Do not activate server June or weaken offline crisis handling.

For organization revocation: proposal provenance must identify owning
organization and actor, not merely the currently active organization.
Server action checks must read current membership/module/expiry and
organization ceiling for that proposal, not a cached UI decision.
Audit direct approval, grouped plans, local automatic actions and
outbox replay; reject stale queued actions on membership loss and
withdraw affected proposals without crossing tenants. An offline
device cannot know a newly revoked permission; choose explicit
offline behavior (recommend no org-mutating assistant action without
fresh authority; manual domain behavior remains distinct). Specify
cache freshness/lease and recovery, and how local-only reversible
organization work is handled. A valid empty policy is not revocation
proof. Test role/ceiling changes on two devices, org switch while
proposal waits, expired consultant, absent/malformed policy, lost
connection and direct server bypass.

## Verification and limits

CI quota and missing local Rust, PostgreSQL and Deno toolchains
still prevent running the real product suites. No browser test
passed; the Node experiment is separately scoped. The round 6
platform and HR code changes are drafts requiring review and actual
execution. The memory revision, browser integration, trusted voice
authorization and full organization revocation contracts remain
proposals, not implemented policy. Do not merge or deploy on the
basis of static review alone.

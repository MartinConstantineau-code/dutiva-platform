# Round 13 — versioned creation and migration compatibility

Baseline: platform main b3f239a1e65b7a141855540c16cbf92c67d4077c; source of existing-row consent candidates:
[round 12](adr-round-12-contracts.md). Wellness access remains unavailable.
Review artifacts only; no production migration, new authorization path,
client cutover, user-data access, or policy acceptance in this round.

## 1. Versioned create, closing the candidate RPC inventory

| Product | Candidate (load after round 12 in disposable DB) | SQL test fixture |
|---|---|---|
| Invest | [create](round-13-compatibility/invest-create-v2.candidate.sql) | [tests](round-13-compatibility/invest-create-v2.test.sql) |
| Wellness | [create](round-13-compatibility/wellness-create-v2.candidate.sql) | [tests](round-13-compatibility/wellness-create-v2.test.sql) |

Existing core memory.rs create_fields contains timestamps for confirmation
and assistant consent; supabase.rs push_memory sends direct table create.
The candidate replaces that particular *proposed* positive path with an
explicitly versioned create RPC. It takes operation ID, immutable memory
ID, expected account epoch, explicit allow and a constrained fields object.
Owner/domain/scope and confirmation/consent timestamps are server-derived;
the caller cannot supply them in fields. It creates confirmed member-kept
rows only, not server-side drafts. A carried/imported row cannot grant
consent on create. Wellness pattern grants and model-proposed pattern
creation are denied pending reviewed journey policy.

The account row is locked before evaluating the operation, matching the
round-12 candidate. An old create after account revoke-all returns stale.
An exact replay returns the historical result plus current state; changed
content or intent under the same ID returns key_conflict. Duplicate
memory IDs, including tombstones, are never overwritten. Another owner's
row is not returned. An operation receipt stores a digest of canonical
JSON fields, not raw text. Both RPCs revoke execution from public,
anon, authenticated and service_role; do not grant access before the
complete coordinated cutover.

The candidate makes conservative choices that are not yet approved
product behavior: stale creates are rejected entirely, including
no-consent creates; local content must be preserved for review, not
lost. Field limits, server-created time replacing legacy device time,
empty provenance, accepted date formats/normalization, and the
distinction between member-kept model proposals and trusted server
drafts require compatibility/UX review. Current authenticated request
identity does not itself prove a particular UI gesture. A digest can
still be sensitive and guessable for low-entropy text; review keyed
digest, canonicalization stability and receipt retention/erasure
before activation. Receipts are not a content log. Treat exact
timestamps and snapshot ordering as unresolved, including the
legacy updated_at cursor and transaction-start now() triggers.

The separate fixture checks fresh create, global withdrawal then
replay, changed payload, stale new ID, fresh nonconsented create,
duplicate ID, imported grant denial, owner injection, tombstone
and foreign row denial, and absence of raw text in receipts.
These tests have NOT run in PostgreSQL. Ten structural assertions
per candidate passed (review marker, transaction boundaries, lock,
epoch check, conflict handling, revocation, no execute grant,
snapshot and digest). These are source checks only.

## 2. Legacy outbox compatibility and account-level receipt

[Compatibility adapter](../../tool/round13-prototypes/compatibility.mjs)
and [tests](../../tool/round13-prototypes/compatibility.test.mjs) are
isolated Node fixtures, not a production migration or app module.

| Existing operation | Proposed migration classification |
|---|---|
| Create (any old consent value) | Preserve content, hold for review |
| Confirm | Hold for explicit confirmation/consent review |
| Consent true | Fresh user choice required; never rebase into new grant |
| Consent false | Preserve withdrawal intent and local suppression |
| Delete | Preserve deletion intent and tombstone |
| Patch (only six ordinary patchable fields) | Hold until row reconciled |
| Invalid or ownership/authorization fields | Quarantine without discarding |

This is deliberately a classifier, not a dispatcher. It does not
convert an old operation into a fresh authorization, mint new
operation identities, mutate local data or release queued work.
During migration retain original operation ordering, per-row dependencies,
stable identities for new intents, rejected/pending state and
privacy-preserving local suppression. Never replay a pending patch
against a row that was deleted or not created. Do not automatically
drop content if the server rejected a stale create. Legacy
withdrawal/delete handling must be proven in the actual server API,
including unknown server rows and repeated delivery. A reintroduced
legacy unversioned withdraw must participate in the epoch/revision
protocol if allowed; otherwise it can invalidate the new contract.
A receipt or HTTP success is not permission to release later work.

Round 12's receipt adapter only handles individual row-shaped states.
Round 13 adds an account-wide revoke-all receipt reducer: requires
matching operation ID, null memory_id and state, exact decimal-string
epoch and recognized status; epoch must advance beyond observed
epoch and not be older than current acknowledged local epoch.
On rejection, conflict or invalid/old receipt, keep pending and
suppress context. On valid success, acknowledge only that operation;
continue suppressing context and require full version-aware pull.
This is a proposed conservative reducer. Caller must bind the
authenticated account and product, preserve independent later pending
operations, and keep suppression until a reviewed reconciliation
condition is met. No snapshot is proof of future authorization.

## 3. Inventory of actual cutover privileges

[Read-only catalog inspection](round-13-compatibility/inspect-consent-cutover.sql)
lists relevant table/column privileges (including inherited grants),
RLS policies, enabled triggers, RPC signatures and actual execute
privileges for client/service roles. It selects schema metadata, not
member rows. Run on a disposable migrated DB or authorized catalog
inspection. Not executed here. The report is necessary but not
sufficient: inspect all application/service-role writers, context
readers, old web builds, imported records and erasure procedures
in addition to the catalog.

Required staged cutover:
1. Load round-12 and round-13 candidates in test only; execute both
   SQL fixture sets for both backends, two-session create-vs-revoke
   tests, and access/receipt/erasure checks.
2. Implement version-aware pull and transactional outbox/schema migration
   in actual Rust, with preserved content, explicit fresh choices,
   stable operation IDs, global withdrawal, account binding,
   localized status and conflict UX. Use both candidate adapters
   as specifications, not unreviewed production dependencies.
3. Verify every legacy positive INSERT/RPC/mirror/service writer
   is either retired or governed by the same protocol. Protect
   authorization from direct writes and all old readers. Catalog
   inspection must confirm the intended grants; direct API negative
   tests must prove denial. Handle ordinary patches and deletes
   with consistent row/version/lock semantics and final tombstones.
4. Confirm compatible app/backends and approved old-client treatment
   before granting v2 execution. Do not leave version-unaware paths
   callable for positive consent. No permissive rollback.
5. On a synthetic migrated account, exercise old/new app builds,
   two-device grants/revokes, stale create, duplicate requests,
   lost response, pull cursor, account erasure, closed pattern,
   device-only exclusion and context suppression. Obtain actual
   PostgreSQL/Rust/binding/browser evidence before release.

Decision closure remains open for D12-01/02/03 (stale content treatment,
legacy clients and receipt lifecycle, Wellness pattern restore). Other
round-12 decisions (browser, org, speech, identity, provider routing,
Canadian residency/consent and irreversible actions) remain proposed.
No new accepted policy or production feature was installed.

## 4. Executed tests and source verification

Node 22.16.0: 12/12 new compatibility tests passed. Repository
content SHA-256 matches executed local files:
- compatibility.mjs: 893516acca2d30baf810a1b00789a65f2521926ea42b9b8cff2ae6749882ebea
- compatibility.test.mjs: 1537d617595b375a32b78f5c4661de83a5d6def41caebe4728a0cd823b81ea25

Reran the previously hash-verified local suites: 12 Node consent,
12 row receipt, 10 SQLite versioned model, 4 overlay query, 3
cleanup and 3 Careers helper groups passed. All together 56/56
cases/groups, including the 12 new tests. The 44 prior cases
are a rerun, not new coverage. No new strict TypeScript check
claimed. No PostgreSQL, Rust, Dart/Flutter or Deno runtime here.
No production integration or browser test executed. Neither SQL
candidate is deployable in its current location or permission state.
The round-11 compliance matrix remains open for actual acceptance.

Latest inspected platform main pipeline 3165712915 failed all
required jobs with ci_quota_exceeded. Wellness project access and
group access null; the earlier 403 has not been resolved. Invest and
HR merged product tests/deployments remain unverified from previous
rounds. No production pipeline retried or protection setting changed.
The highest-value next step is a real disposable PostgreSQL and Rust
test environment with approved compatibility decisions; do not
activate these candidates on the basis of reference tests alone.

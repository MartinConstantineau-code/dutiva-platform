# Round 12 — coordinated authorization contracts and implementation candidates

Baseline: platform main 5217d8b9b99e6554c68f0425ec8580ebe1cca265; Invest main
8f9d64197131f7f3d3c2743c107d88e248bf3a70a7bcea5691c999535e467aaa;
Wellness main d495743187e50a83ee750345e5e46d05a36c67aa24235ae8f10c34e290e3a8d8.
This round is authorized implementation preparation, not implicit approval
of every outstanding disputed policy. No ADR status was changed, no
production code path was activated, no live user data was accessed.

## A. Versioned consent — concrete existing-row candidate

The following review files are outside deployable Supabase migration
directories. Do not copy them into an automatic deployment until the
coordinated cutover and required tests below are complete.

| Product | Candidate SQL | Disposable DB test |
|---|---|---|
| Invest | [candidate](round-12-contracts/invest-consent-v2.candidate.sql) | [fixture](round-12-contracts/invest-consent-v2.test.sql) |
| Wellness | [candidate](round-12-contracts/wellness-consent-v2.candidate.sql) | [fixture](round-12-contracts/wellness-consent-v2.test.sql) |

Both candidates use a product-local account epoch, per-row bigint
revision, and owner-scoped operation receipts. They serialize v2
operations by locking the account then owned memory row; mutation and
receipt are part of the same transaction. A repeated identical operation
returns its historical result and a freshly read authorization snapshot;
a changed payload with the same operation ID is refused. No memory text
is retained in the receipt. Owner derives from auth.uid(), not the
request. Confirm requires explicit allow, grant requires current epoch
and revision and confirmation, withdraw advances revision even if already
withdrawn, and revoke-all advances epoch and updates all owned live
rows. The candidate preserves Invest's access predicate for positive
operations. Wellness's pattern-specific positive consent is conservatively
denied in the candidate pending review of the journey-gate behavior.

Versions are decimal strings in the response to avoid lossy JSON numbers.
The state response is null for absent/foreign rows or account-only
operations. Neither RPC is granted to authenticated, anon or service_role.
The fixtures run as the database owner with synthetic JWT claims after
loading the candidate on an isolated database; they check withheld
privileges, fresh grant, replay, withdrawal, stale row/account versions,
changed receipt payload, foreign owner, explicit false confirmation,
and idempotent global revoke-all. The SQL has **not been parsed or
executed by PostgreSQL** in this environment. Eight structural assertions
per candidate passed (review marker, transaction boundaries, locks,
receipt key, revoked RPC, no execution grant, fresh snapshot call).
These are not SQL syntax, privilege or concurrency proof.

Important boundaries: this is an existing-row RPC subset, not a complete
production migration. Direct authenticated INSERT, legacy confirm/grant,
legacy mirror, service-role writers, original context readers and
ordinary deletion still exist. A legacy write can change consent without
advancing the revision. Exposing the v2 RPC before eliminating those
paths would therefore be unsafe. Device-only memories must not be sent.
The schema addition and exact pull cursor behavior require migration
tests; in particular, existing updated_at uses transaction now(), and
concurrent transactions may need a monotonic pull/change protocol.
Receipts currently keep identifiers and version metadata indefinitely
until account deletion; retention, abuse/rate limits, custom erasure and
receipt expiry/replay semantics must be reviewed before activation.
The proposed account epoch is product-local, not a cross-product identity.

### Client integration seam

Current platform core/dutiva-core/src/supabase.rs (baseline lines
1204, 1227, 1234) still sends Create via direct table write, Confirm via
legacy RPC, and Consent via the old allow flag. memory.rs owns local
state/outbox and pending overlay. Proposed implementation:

1. Add an acknowledged server epoch/revision to synchronized local rows
   and a stable operation ID plus observed version and explicit intent
   to durable outbox entries. Persist the ID before the first attempt.
   Distinguish acknowledged state, desired state and local suppression.
2. Extend state pull to include current epoch/revision; account-only
   responses and tombstones have explicit wire shapes. Bind product,
   owner and operation to the authenticated request/response.
3. Replace positive create/confirm/grant dispatch with version-aware
   RPCs. Implement versioned create separately with validated fields,
   fixed owner/scope, immutable ID, no model-created unconfirmed client
   drafts and safe server time. No silent refresh/retry of a stale grant.
4. Global withdrawal is one durable account operation, not a loop over
   local rows. Suppress local context immediately after persistence;
   display remote withdrawal as pending until confirmed. Reconcile
   all rows and unknown-device records after response.
5. Apply receipts and pull in the same durable local transaction as
   outbox acknowledgement. Reject stale response versions; never
   interpret a historical successful receipt alone as permission.
   Quarantine mismatched keys/conflicts, reconcile after denial or
   lost response; do not silently discard a failed withdrawal.
6. Add binding/UI states and bilingual pending/denied/reconfirm copy.
   Explicitly separate device-only assistant eligibility from synced
   remote consent and from the independent Wellness journey gate.

The [row-scoped receipt adapter](../../tool/round12-prototypes/consent-receipt.mjs)
is a candidate wire reducer, not a production binding. Its caller must
supply the last acknowledged state, separate pending local withdrawal,
and authenticated account/product binding. It accepts current row-shaped
responses, rejects invalid/older/conflicting versions and prevents an
old result from enabling context if the current snapshot denies it.
It does not yet handle null-state/global receipts, expiration, current
eligibility, server access withdrawal after response, outbox persistence
or retry/quarantine orchestration. Its mayRead is only a preliminary
consent eligibility condition, never sufficient authorization.
In particular, a server snapshot is current at the server transaction
boundary, not a proof of continued authorization after another device
revokes it. A rejected withdrawal or key conflict must be surfaced and
reconciled, not treated as an acknowledgement. keepPending is not an
instruction to automatically retry a grant. Production code must
enforce these additional distinctions.

### Cutover gates (no parallel unversioned positive path)

Stage 0: restore CI and verify the already merged replay fixes, obtain
Wellness access, inspect actual applied grants/triggers and every legacy
reader/writer at a pinned revision. Stage 1: review the candidate SQL
in disposable PostgreSQL, implement versioned create and account-state
pull plus exact receipt contract, verify role grants, RLS, concurrent
sessions, account erasure, expiry and rollback. Stage 2: implement
client persistence and version-aware dispatch, old-client compatibility
and bilingual UI; migrate both product backends and clients in test.
Stage 3: coordinated cutover in one reviewed release: deny legacy
positive direct writes/RPCs, retire legacy mirror grants and ensure
all assistant context reads enforce the new state. Include service
writers and old browser builds; do not allow a parallel bypass.
Old clients must be explicitly handled; no unversioned positive
grant is allowed once v2 is enabled. Preserve deletion and withdrawal
access, subject to reviewed compatibility. Verify actual running
versions before activation. Rollback must not silently re-enable old
grant paths. Stage 4: monitor content-free results, failures and
version conflicts; verify no sensitive receipt payloads in logs.

Acceptance: real two-session grant-vs-withdraw and grant-vs-revoke-all,
duplicate/altered op ID, owner/RLS isolation, stale initial confirmation
and create, no consent on draft/closed pattern, deletion finality,
version-aware direct insert and mirror denial, no service bypass,
old-client revoke and grant refusal, lost acknowledgement, out-of-order
pull and receipt, server context absent after withdrawal, offline
suppression, device-only exclusion and account erasure. Execute both
backend suites plus Rust/bindings and browser tests before release.

## B. Browser inference transport contract

Current platform core/dutiva-core/src/http.rs:161 new_own disables
native redirects; :213 send uses synchronous XHR on Wasm. The isolated
round 7 Fetch worker is not wired in. Keep the existing native proof
separate from actual browser validation. Proposed boundary:
asynchronous dedicated own-provider transport, with request ID,
configured exact endpoint identity, allowed method/headers, bounded
request and response body, deadline and cancellation. Only the
authenticated app worker selects the configured address and key;
no generic page-origin proxy. Validate address before dispatch,
reject userinfo/fragments and unapproved scheme, use redirect:error,
credentials:omit, cache:no-store and no-referrer. No retry via another
origin, automatic server fallback or responseURL-after-disclosure
substitute. Use async bridge end-to-end or a separately reviewed bounded
worker broker; do not block the worker that must resolve its own
promise. Never persist payloads/keys or emit them in logs. Keep public
model/asset and Dutiva backend traffic separate. Review local/private
address and DNS policy with own-provider exceptions. Existing browser
feature must not be represented as verified. No new browser integration
was coded or executed in round 12; this is a concrete integration contract.

Acceptance: authorized Chromium and WebKit; direct success and all
301/302/303/307/308 same/cross-origin and scheme changes; zero target
contacts; cancellation, oversize, CORS refusal, no cookies/referrer,
key/address change, no alternate route, UI responsiveness, own chat
and speech streaming/parts. If integration fails, explicitly suspend
affected browser own-provider activation by approved release decision;
do not silently weaken the endpoint boundary.

## C. Organization action authorization contract

Current agent.rs caps_from_synced (line 177), agent_store_org_ceiling
(line 398), agent_approve (line 726) and agent_apply (line 947) are
the local seams. Existing fail-closed invalid-cache change does not
prove fresh authority. Prior backend review found ceiling migrations
and tests but did not prove every server mutation consults them.

Proposed: proposal carries immutable organization, actor, action kind,
target identity, payload digest, product, proposal ID, expiry and
observed authorization revision. For a server-mutating assistant
action, the authenticated product server derives actor from JWT and
loads current membership, role/module scope/consultant expiry,
organization ceiling, member limits and intrinsic product ceiling.
Validate exact proposal and targets, same organization, approval and
expiry; lock relevant policy and target records before mutation.
Perform authorization, mutation and idempotent receipt in one
transaction where possible. External or irreversible actions retain
their existing human approval boundary; manual domain operations
must not be silently reclassified as autonomous. Never trust a UI
role or cached allow bit. A stored proposal's owning organization
does not change with the active workspace. Denied/revoked operations
must not replay automatically; log content-free reason and reconcile.

Recommended policy: no assistant-driven organization mutation while
current server authority cannot be established; explicit review of
local-only reversible work and manual domain UX. This is not an
accepted new offline policy or an implemented server gate. Acceptance
includes role/ceiling revocation and tenant switch during proposal,
consultant expiry, stale queue, direct bypass, grouped partial
failure, same ID/different payload, current deny even after old allow,
separate manual operations, and no cross-tenant data. Product-specific
server action entrypoints and RLS still require a fresh implementation
audit.

## D. Trusted speech authorization contract

Wellness portal-voice handler remains a separate release gate.
Local June and approved recording/platform/caption safety remain
unchanged; do not activate a June server. Proposed server-generated
speech route requires authenticated member, active entitled route
and processor, trusted safety classification, exact text digest,
approved voice/version/language, current consent generation, short
expiry and one-use operation identity. Authorization issued only
for an eligible non-safety text by a trusted product server; a
caller-supplied safety flag cannot authorize generated safety speech.
At dispatch verify the same owner/text/voice/route/consent, expiry
and replay status; preserve no content in authorization or logs.
Define whether and how trusted authorization of locally authored
text is allowed before implementing that separate route. Protect
against replay and text alteration; provider off/missing consent
fails closed. Fixed crisis playback remains available offline,
independent of paid/provider availability.

Acceptance: unauthenticated/direct API access, foreign owner,
altered text/voice, expired/replayed permit, consent revoked between
prepare and dispatch, provider off, trusted safety classification,
no generated safety audio, no hidden network fallback, no audio
retention. No server voice code changed; Wellness write access
remains unavailable.

## E. Decision closure sheet (recommended, not accepted by this report)

| ID | Decision requiring explicit review | Recommended direction | Dependency |
|---|---|---|---|
| D12-01 | Stale offline positive grants and stale initial create/confirm | Never automatically restore access; retain content without consent only under reviewed UI/record rules | Consent schema and client cutover |
| D12-02 | Old-client behavior and receipt lifecycle | Read/withdraw/delete-only for old clients; explicit reconfirmation, retention and anti-replay policy before expiry | Both backends and app compatibility |
| D12-03 | Wellness pattern restoration | Fresh explicit choice after withdrawal; no silent grant on gate reopen | Journey UX and trusted server eligibility |
| D12-04 | Direct own-model/speech and platform cloud speech routes | Narrow explicit member-owned exceptions only if verified; product gateway for Dutiva-managed providers | ADR-0001/0014/0018 |
| D12-05 | Browser own-provider capability when safe transport unavailable | Explicitly suspend affected activation rather than send unsafely | ADR-0008/0018, worker implementation |
| D12-06 | Organization offline autonomy | No server-mutating assistant action without current authority; review local-only reversible and manual cases separately | ADR-0034 and product roles |
| D12-07 | Generated speech authorization | Trusted server provenance; no generated safety reply; separate local-text policy | ADR-0003/0004/0014 |
| D12-08 | HR/Careers identity boundary | Keep existing recorded shared backend exception until approved separation; no expansion | ADR-0002/0026/0035 |
| D12-09 | Canadian inference and embedding consent | Residency is not itself consent; distinguish public corpus from private retrieval | ADR-0001/0005, privacy/legal |
| D12-10 | Press memory and irreversible Library deletion | Explicit confirmation before personal memory retention, no ordinary autonomous irreversible deletion; reconcile recorded exceptions | ADR-0034/0028 |

Treat the decisions as review items; do not convert them into accepted
ADRs merely because code/test candidates exist. Other proposed ADRs
remain proposed until their acceptance and release gates are met.

### Implementation closure addendum (2026-12)

This addendum records implementation review, not ADR acceptance:

- D12-01/D12-02 are enforced by the merged versioned consent cutover:
  positive creation/confirmation/grants carry current epoch and revision,
  replay is receipt-bound, stale positive authorization cannot restore
  withdrawn access, and legacy unversioned positive paths are closed.
- D12-03 is satisfied for explicit per-memory withdrawal: reopening the
  Wellness patterns gate restores only rows the gate itself withdrew,
  while an explicit nonshared/withdrawn row remains withdrawn. The
  regression is `patterns_switch_withdraws_and_restores_only_what_it_withdrew`.
- D12-04/D12-05 are implemented by the product-gateway inference path and
  redirect-refusing worker transport; unsafe browser-owned transport
  remains unavailable when those controls are absent.
- D12-06 is implemented for Ops, Press, Sentinel and HR server mutations
  through current server-side organization authority.
- D12-07 is implemented in Wellness by trusted digest artifacts and
  one-use generated-speech permits; locally authored generated speech
  remains unauthorized unless a separate approved policy is written.
- D12-08 remains the recorded HR/Careers shared-backend exception; no
  expansion was made.
- D12-09 is implemented in Wellness migration
  `20261209000000_external_inference_consent`: Bedrock and cloud providers
  are external inference alike, Canadian residency no longer satisfies
  consent, and external providers are barred from the mixed `mira_embed`
  route until public corpus indexing and private retrieval are separated.
  Bedrock rows remain disabled; exact processor/consent wording still
  requires privacy review before activation.
- D12-10 is implemented as a protective restriction: Press/Sentinel/chat
  memory-retention proposals are classified `record`, so they cannot use
  ADR-0034's ordinary autonomous `organize` ceiling and require explicit
  approval. Library's Alma duplicate cleanup was verified to use only
  reversible Recently deleted; it cannot permanently delete.

Exact unresolved conflict: ADR-0034's recorded history includes a Press
memory exception under which Paige could keep review-queue memories
without asking (`organize`, logged, undoable). The implementation above
is intentionally stricter and does not amend the ADR text. Founder
decision required: either ratify explicit confirmation for personal
memory retention as the superseding rule, or restore the recorded Press
exception as a bounded exception. Until then the stricter behavior stays.

## F. Verification and delivery

Node 22.16.0: new receipt adapter 12/12 tests passed. Both committed
files match the locally executed SHA-256:
- consent-receipt.mjs: 0de0663f36fd09f4308bfd1a86432a810ce38904db5e810173484f1f79c58c33
- consent-receipt.test.mjs: ba1c204fed55eec3e7bdfcf9c0803e16813d55901c49baff0da81aecd290fb7e

Existing hash-verified local fixtures rerun: 12 Node consent, 10
SQLite consent, 4 confirmation overlay, 3 cleanup and 3 HR helper
groups, all passed. Strict TypeScript helper check passed. Total:
44/44 cases/groups across six suites. Run the new fixture from the
platform root with `node --test tool/round12-prototypes/consent-receipt.test.mjs`.
The 44 count includes model tests, isolated SQL statements, deliberate
old-defect reproduction and pure helper tests, not full product tests.
No PostgreSQL, Rust, Dart, Flutter or Deno runtime available. No new
browser result. SQL structural checks were only source inspection.

Latest inspected main pipelines: platform 3165684755, Invest
3165633393, HR 3165633695, all failed quota. Invest deploy:supabase
and deploy:vercel failed in the inspected pipeline. Wellness project
permissions remain null; earlier branch creation denied 403.
No production pipeline retried, no deploy or settings change.
Merge only the documentation/review artifacts; they do not activate
either SQL candidate. The round 11 compliance evidence remains open
for production acceptance. Next implementation gate is actual test
capacity, policy decisions and the coordinated client/backend cutover,
not another independent production migration.

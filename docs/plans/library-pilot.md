# Library pilot preparation

**Status:** active; approved pilot profile, implemented in part; provider and production evidence pending (reconciled 2026-12-29)
**Next review:** Before provider selection, production pilot activation, client release or migration beyond the approved pilot scope.
**Package:** [Backend architecture index](../architecture/backend/README.md)
**Decision records:** [ADR-0045](../adr/0045-local-first-storage-backend.md), [ADR-0055](../adr/0055-library.md#8-first-portable-backend-pilot), [ADR-0048](../adr/0048-pricing-cost.md)
**Migration plan:** [Supabase migration plan](supabase-migration.md)
**Inventory:** [Library pilot hosted-capability inventory](../validation/library-pilot-inventory.md)
**Implementation boundary:** [Library backend](../../backends/library/README.md)

This document prepares the ADR-0045 Library pilot. It is not
production migration authorization, provider selection, protocol implementation
or client-release approval.

## How to read this plan

Archive is the first pilot for making encrypted backups and synchronization less dependent on one server provider. It starts with backups, and does not authorize moving a live project or releasing the client. Start with [scope](#4-pilot-scope) and [required evidence](#5-required-pilot-evidence).

## More technical details

## 1. Why Library is the pilot

Library is the first implementation target because it is already closest to
the target architecture and because it is still greenfield:

- hosted Library has no production Supabase project, object bucket, deployed
  edge function, scheduler or member data;
- large bytes are already separated into external S3-compatible encrypted
  object storage rather than Supabase Storage;
- hosted metadata is ciphertext-oriented and bounded;
- the existing source already has exact retry, conditional write admission,
  object lifecycle, export and erasure semantics worth preserving as the
  conformance baseline.

The pilot's purpose is to avoid creating the first production dependency in
the wrong shape. It is not to migrate live data.

## 2. Approved first bring-your-own-cloud target

Approved pilot target: **encrypted object storage plus a small
protocol-correct sync endpoint**. The founder approved this target on
2026-12-27, with object-only encrypted backup/export as the first
implementation milestone before interactive sync.

- The object store stores immutable ciphertext chunks/backup/export objects.
  It is not a database and receives no plaintext metadata.
- The sync endpoint owns compare-write admission, exact retry, revision
  allocation, feed paging, conflict receipts, upload sessions, quota/local
  policy, tombstones and lifecycle receipts.
- Portable PostgreSQL is an acceptable implementation substrate for that
  endpoint where its transactional semantics are genuinely useful. Supabase
  Auth, PostgREST, managed edge functions, pg_cron/pg_net and project-specific
  service-role credentials are replaceable adapters, not the target contract.
- Dutiva-hosted sync, if offered, is an optional constrained profile rather
  than the required path.

Plain object storage alone is sufficient only for immutable ciphertext
artifacts. It is not sufficient for multi-device interactive sync. An
object-only Library mode must therefore be one of:

1. local backup/export/import only;
2. a single-writer or manually serialized mode with explicit fork/lost-update
   behavior; or
3. out of pilot scope.

It must not be presented as full multi-device sync.

Library already has an `own` S3-compatible mirror carried forward under ADR-0055 in the core/app:
sealed chunks, item/collection records and tombs under member-controlled object
storage, with no Dutiva account. That existing route is useful evidence and
implementation substrate, but it is a mutable last-writer-wins mirror rather
than a point-in-time backup or the approved full sync target. The first
milestone is therefore specifically **immutable encrypted backup/export and
restore evidence**, not another name for the existing mirror.

## 3. Accountless baseline

The pilot baseline is local Library use with no Dutiva account and no hosted
network dependency. Hosted or member-endpoint sync activation is optional and
explicit. A member must be able to:

1. create and use a local Library;
2. export an encrypted backup/recovery package;
3. restore that package and prove the contents;
4. leave hosted sync disabled indefinitely;
5. inspect or delete local data without contacting a hosted service.

Any feature that cannot work without a hosted service must be named in the
interface and documentation rather than hidden.

## 4. Pilot scope

The full target profile, first backup/export milestone, self-hosted
PostgreSQL endpoint and DLP1 device pairing are approved. Credential custody,
provider/hosting operation, metadata and retention choices remain open and
gate endpoint/interactive-sync work; see section 6.

### 4.1 Protocol extraction before refactoring

Extract the existing edge/PostgreSQL behavior into a portable synchronization
protocol specification before changing the core. The specification must cover
at least:

- canonical transport encodings: JSON field ordering where relevant,
  canonical padded base64, UUID normalization, operation-id rules and payload
  fingerprints;
- request byte ceilings and ciphertext-size bounds;
- device registration, ciphertext labels, rename and revocation;
- wrapped recovery-envelope write/replacement and exact retry;
- item/collection compare-write admission using `baseRevision`;
- exact-retry durable outcome receipts, including conflict receipts;
- server revision allocation and cross-kind feed ordering;
- feed cursor, row limit, byte budget and truthful completion;
- upload manifest open/add/sign/complete/commit sequencing;
- object dedupe, recompression generations and rewrite cancellation/drain;
- object deletion, tombstone retention and per-item cleanup evidence;
- export metadata/pages;
- erasure begin/finish, uncertain-commit recovery and minimal receipt state;
- stable refusal codes and retryability.

The current Library implementation is the reference behavior, but the target
contract must not name Supabase tables, RPC names, project refs or edge-function
paths as required semantics.

### 4.2 Golden vectors and conformance harness

Before a production endpoint exists, build machine-checkable golden vectors and
a conformance harness that can run the same cases against:

- the existing disposable PostgreSQL/Supabase-shaped reference implementation;
- the first backend-neutral/member-controlled endpoint implementation;
- a malicious or lossy test double for rollback/fork/adversarial behavior.

Golden vectors should cover canonicalization and refusal behavior as well as
successful flows. Conformance evidence must distinguish transport success from
actual committed state and restoration evidence.

### 4.3 Member-controlled endpoint profile

Define the first member-controlled endpoint profile narrowly. It needs only
the Library sync/object metadata surface; it does not need a generalized
Dutiva account, billing system, AI gateway, public distribution or community
service.

The profile must state:

- who operates the endpoint;
- how devices authenticate and how pairing/recovery works;
- where endpoint state lives;
- how backup/export/erasure works;
- what metadata the endpoint can see;
- how endpoint compromise, rollback, withholding and fork behavior are
  detected or bounded;
- how the member migrates the endpoint or recovers from endpoint loss.

### 4.4 Member-owned object-storage adapter

Define the first object-storage adapter narrowly. Existing Library source
points toward S3-compatible semantics and Backblaze B2 Canada East, but this
document does not choose the production provider. The adapter contract must
separate:

- canonical object key derivation and ownership;
- signed PUT/GET/HEAD/DELETE or equivalent capability delegation;
- credential custody and rotation;
- bucket/container lifecycle rules, hidden versions and incomplete uploads;
- CORS/browser/native-shell differences;
- quota, egress and provider failure behavior;
- provider migration/export evidence.

### 4.5 Client integration only after evidence

Do not refactor the Library client against a new endpoint until the protocol,
golden vectors and disposable endpoint fixtures exist. UI work must keep local
operation independent of hosted availability and must surface sync endpoint
state honestly.

## 5. Required pilot evidence

The pilot is not complete because code compiles or a happy-path sync passes.
At minimum, disposable-fixture evidence must cover:

| Area | Required evidence |
|---|---|
| Local baseline | create/read/update/delete works with no account and no endpoint |
| Backup/recovery | actual encrypted export and restoration, wrong recovery secret, corrupted package, interrupted restore |
| Device activation | second-device activation, exact retry, revoked device refusal, replacement device recovery |
| Sync admission | exact retry, altered operation id, stale `baseRevision`, cross-kind ordering, paging byte/row completion |
| Failure injection | endpoint unavailable, partial response, timeout after commit uncertainty, network interruption, clock skew |
| Uploads | interrupted upload, partial object, wrong byte size, duplicate chunk, dedupe/recompression generation, expired upload, exact retry |
| Object lifecycle | replacement deletion, tombstone retention, rewrite cancellation/drain, object already absent, failed DELETE remains incomplete |
| Export | complete metadata and object references, large/paged export, export after conflicting writes |
| Erasure | begin/finish, uncertain commit, lost/revoked device, auth/account removal ordering, object evidence incomplete then complete |
| Security boundaries | endpoint cannot read plaintext, malformed ciphertext fails closed, oversized input refused before unbounded work |
| Endpoint adversarial behavior | rollback, stale feed, withheld rows, forked ordering and tampered object references are detected or explicitly bounded |
| Portability | restore/sync evidence survives endpoint loss or migration using only member-held recovery material plus portable ciphertext artifacts |
| Cost/quota | member-visible provider quota/egress behavior and any Dutiva-hosted allowance measured separately |

Browser evidence must use real browser storage/CORS behavior where applicable.
Native evidence must use real platform key storage and file/network behavior
where applicable. Local mock evidence does not prove production provider
behavior.

## 6. Explicit founder decisions

**Founder input recorded 2026-12-28** (decommission sequencing conversation,
also recorded in the [decommission runbook](../operations/supabase-decommission-runbook.md)):

- cost follows [ADR-0048](../adr/0048-pricing-cost.md), which incorporates
  the refined 2026-12-28 decision: zero-cost configuration with optional paid
  convenience substitutions;
- personal products move toward accountless local-first operation, endorsed
  subject to being designed well; the identity/pairing design in decision 3
  must treat accountless local use as the primary mode rather than a degraded
  one;
- local-only operation for a transition period is explicitly acceptable —
  interactive multi-device sync is not a launch blocker for the pilot;
- hosted non-HR projects contain no valuable data and may be deleted
  per-product once the product runs local-first (see the runbook for the
  full sequencing decision).

The founder subsequently resolved items 1–3, now recorded in ADR-0055.
Only items 4–8 remain open; they gate endpoint and interactive-sync
implementation rather than the already approved backup/export milestone.
A paid hosted convenience option remains possible under ADR-0048 but
cannot be required and is not approved by this plan.

1. **Done:** the founder approved object storage plus a small sync endpoint as
   the first full bring-your-own-cloud target, with object-only encrypted
   backup/export implemented first.
2. **Done:** the founder chose the portable self-hosted PostgreSQL endpoint as
   the first endpoint shape. It must not become a generalized Dutiva account
   backend by default.
3. **Done:** the founder chose pairing-issued device credentials for endpoint
   authentication. The accepted profile is [`DLP1`](../specs/library-portable-pairing.md):
   bootstrap and additional-device pairing secrets are hash-only endpoint
   evidence, device credentials are member/device-bound and hash-only
   endpoint-side, and Library-key transfer remains the separate recovery or
   device-transfer ceremony. Local accountless use remains independent.
4. **Credential custody:** decide who holds object-store credentials in the
   member-owned profile, who may sign object operations, and how rotation or
   compromise is handled.
5. **Dutiva-hosted convenience profile:** decide whether any Dutiva-hosted
   Library sync pilot is needed before member-controlled evidence exists, and
   if so what data/limits apply. No Supabase project should be created merely
   because the existing compatibility source names one.
6. **Metadata minimization:** decide whether the shared cross-member revision
   sequence, plaintext-content-derived chunk ids, retention timing and other
   visible operational metadata are acceptable for the pilot or must change
   before activation.
7. **Deletion/receipt retention:** decide erasure receipt retention/purge,
   tombstone retention and provider hidden-version disclosure.
8. **Provider/cost evidence:** choose the first disposable object provider
   only after technical requirements and cost evidence are reviewed. Do not
   implement multiple providers simultaneously. The reviewed evidence and
   validation shape are in [Library object-provider evidence](../validation/library-provider-evidence.md);
   the provider choice itself remains open.

## 7. Non-goals for this pilot

- no production migration, deployment or cutover;
- no hosted Supabase project, B2 bucket or scheduler creation by default;
- no plaintext indexing, thumbnails or search on the endpoint;
- no generalized identity consolidation across products;
- no billing or entitlement system;
- no hosted AI;
- no community/public sharing feature;
- no promise that object storage alone provides multi-device sync;
- no weakening of product isolation or cross-product data boundaries.

## 8. Immediate implementation sequence

1. Implement and validate object-only encrypted backup/export first, using
   the [`DLB1` backup format](../specs/library-backup-format.md) as the
   implementation contract. This milestone must not synchronize live database
   files and must not claim interactive multi-device sync. As of 2026-12-27 the
   native core publication/validation/cancellation primitives, validated
   restore inputs, app orchestration/UI, browser publication/restore and
   incomplete-prefix sweeping are implemented on `main`; production-shaped
   provider validation remains open and real Backblaze B2 validation is
   currently deferred by the founder.
2. Write the portable synchronization protocol specification and golden
   vectors before refactoring interactive sync in the core. The proposed
   extraction is [`DLS1`](../specs/library-sync-protocol.md), with canonical
   vectors in [`library-sync-vectors.json`](../specs/library-sync-vectors.json);
   full endpoint conformance evidence now exists — the 27-case corpus passes
   in full against the portable binding, with adversarial nonconformance
   detection evidence alongside it (see step 3).
3. Build the conformance harness against the existing disposable reference
   implementation, following the
   [endpoint conformance design](../architecture/backend/library-sync-conformance.md). The 27-case
   endpoint-neutral runner passes in full against both disposable profiles
   (27/27 portable-local including the two `DLP1` pairing cases, 25 passed
   with those two correctly skipping reference-local), host-only without
   Docker, with protocol section 15 coverage mapped in validation 0263. The
   adversarial-doubles meta-harness
   ([validation 0262](../validation/0262-library-sync-adversarial-doubles.md))
   closes the adverse-case gap: lossy-transport faults all recover
   byte-identically, four misordering-endpoint MITM variants are detected
   with matrix-predicted anchors and zero harness errors, object-tamper
   behavior matches the documented ciphertext-opacity design, and the
   rollback/fork, resurrection and clock-skew limits are machine-recorded
   honesty entries rather than passes. Its first run caught and fixed a real
   corpus vacuity — feed-page ordering/completion assertions now enforce the
   DLS1 section 7.3 wire contract. The initial
   [synchronization alternatives evaluation](../validation/library-sync-alternatives.md)
   explains why established replication/sync libraries are design references
   rather than drop-in replacements; revisit that evaluation before choosing
   an implementation framework.
4. Implement the narrowest member-controlled endpoint adapter needed by the
   approved portable PostgreSQL/`DLP1` pairing profile. The first
   direct-PostgreSQL adapter slice exists under
   [`backends/library/portable/`](../../backends/library/portable/README.md);
   it has disposable live pairing/device-credential evidence only and still
   requires production hardening, provider evidence and client integration.
5. Prove backup/recovery and second-device activation before interactive
   multi-device sync expansion.
6. Only then integrate the Library client behind explicit configuration.
7. Keep any Dutiva-hosted compatibility deployment optional, isolated and
   evidence-gated.

## 9. Exit evidence

The pilot may be considered successful only when a member can use Library
locally plus their chosen own-cloud profile without a mandatory Dutiva account
for the supported scope, and when every missing hosted or community feature is
named rather than hidden. Evidence must include actual restoration and adverse
path behavior, not only successful backup creation or happy-path sync.

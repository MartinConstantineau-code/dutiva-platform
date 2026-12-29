# Supabase migration plan

**Status:** active staged implementation plan under accepted ADR-0045 (reconciled 2026-12-29)
**Next review:** Before any provider change, production migration or decommission action; follow the operational gates and product-specific evidence.
**Authority:** execution sequencing, not new decision, implementation or production authorization.
**Package:** [Backend architecture index](../architecture/backend/README.md)
**Decision record:** [ADR-0045](../adr/0045-local-first-storage-backend.md) (successor to archived ADR-0040)
**Target architecture:** [backend target architecture](../architecture/backend/architecture.md)
**Historical context:** [Supabase migration documentation audit](../architecture/backend/supabase-migration-audit.md)
**Operational deletion gates:** [decommission runbook](../operations/supabase-decommission-runbook.md)

## How to read this plan

This plan sequences a gradual move away from depending on Supabase. Existing hosted products stay in place until each replacement is ready and verified. The [backend target](../architecture/backend/architecture.md) explains the direction; the [decommission runbook](../operations/supabase-decommission-runbook.md) owns the operational gates.

## More technical details

## Contents

- [1. Migration principles](#1-migration-principles)
- [2. Workstreams](#2-workstreams)
- [3. Phases](#3-phases)
- [4. Product migration matrix](#4-product-migration-matrix)
- [5. Migration tactics](#5-migration-tactics)
- [6. Operational requirements before production use](#6-operational-requirements-before-production-use)
- [7. Risk register](#7-risk-register)
- [8. Immediate next actions](#8-immediate-next-actions)
- [9. Done means](#9-done-means)

This plan moves the platform away from Supabase as the backend center under
the accepted ADR-0045 direction without pretending the current product backends
can simply be switched off. It is adapter-first, evidence-gated and
product-specific. Existing hosted projects are compatibility backends until
their product-specific dependencies are retired; Library has no hosted
project. Infrastructure cost follows [ADR-0048](../adr/0048-pricing-cost.md).
The [decommission runbook](../operations/supabase-decommission-runbook.md)
distinguishes the approved pre-launch deletion path from full preservation;
HR remains protected. No deletion or deployment is authorized by this plan.

## 1. Migration principles

1. **No big-bang cutover.** The protocol, adapters, conformance suite and
   product cutovers land independently.
2. **No data movement before protocol evidence.** Exact retry, ordering,
   tombstones, conflict handling, export, erasure and rollback are proven in
   disposable fixtures before live data is touched.
3. **No plaintext widening.** Migration must reduce or hold constant what a
   server can read; it must never use convenience as a reason to decrypt or
   replicate plaintext more broadly.
4. **No hidden fallback.** A member choosing local or own-cloud operation
   must not silently become a Dutiva-managed user.
5. **No mandatory paid infrastructure or hidden upgrade.** Maintain the
   zero-cost configuration required by ADR-0048; hosted quotas and cost
   ceilings require an explicit degradation/exit path. Paid convenience
   substitutions are allowed only by explicit choice, never the only copy
   of member data or route to export.
6. **Product isolation stays.** Cost reduction never becomes a reason for a
   shared auth pool, shared database or cross-product identifier.
7. **Backward compatibility is explicit.** Existing clients either keep a
   supported Supabase adapter path or fail closed with a migration-required
   state; they never guess.

## 2. Workstreams

| Workstream | Owns | First deliverable |
|---|---|---|
| Protocol | Versioned operation envelopes, receipts, revisions, tombstones, errors, transport bounds | Written protocol spec plus golden vectors |
| Core abstraction | Backend-neutral `Remote`/capability interfaces, adapter selection, accountless operation | Core compile-time/runtime seam with existing Supabase adapter behind it |
| Sync adapters | Supabase compatibility adapter, member-controlled endpoint adapter, managed constrained adapter | Two adapters passing one conformance suite |
| Object storage | Library ciphertext object-store client, signed URL/redirect rules, resumable upload/download | Reusable S3-compatible storage component |
| Identity | Accountless mode, product-local identity abstraction, own/organization identity configuration | Identity capability matrix per product |
| Control planes | Product-specific verdict/audit/multi-user requirements | Written verdict inventory for every product |
| Product migration | Per-product cutover, rollback, export/import and user communication | Library pilot plan, then personal products, then business products |
| Operations | Cost/quota ceilings, monitoring, provider evidence, incident/runbook, decommission | Managed-capability register |

## 3. Phases

### Phase 0 — Decision freeze and capability inventory

**Goal:** turn the direction into exact product requirements before writing
migration code.

- Establish controlling decisions. **Done:** active ADR-0045, ADR-0046,
  ADR-0048 and ADR-0055 carry the accepted direction; ADR-0040 is archived.
- Inventory every edge function, RPC, table, cron, bucket, webhook, auth use,
  push token store, billing entitlement and public route by capability.
  **Initial static inventory done:** [Phase 0 managed-backend inventory](../validation/phase0-managed-backend-inventory.md)
  and its machine-readable ledger. Its object classifications remain heuristic
  pending product review.
- Classify each as: removable, localizable, ciphertext-syncable,
  member/organization controllable, managed-only, or unresolved.
- Inventory verdicts separately from ordinary replicated rows.
- **Done:** Library’s first bring-your-own-cloud profile and pairing approach are recorded in ADR-0055; remaining pilot choices are in the [Library pilot plan](library-pilot.md).
- Decide which products support accountless use and which features remain
  account-only.

**Exit evidence:** one capability/verdict matrix per product; founder-approved
first profile; no production change.

### Phase 1 — Backend-neutral contract in the core

**Goal:** make the current architecture portable before adding a second
backend.

- Split backend use into narrow capability interfaces rather than one implicit
  Supabase-shaped `Remote` surface.
- Name operation envelope fields independent of PostgREST/RPC/edge-function
  routes.
- Keep Supabase as the first adapter behind the same semantics.
- Preserve existing exact-retry, compare-write, server-revision, tombstone,
  refusal-code and crash-recovery behavior.
- Write canonical golden fixtures for operation fingerprints and error
  semantics.
- Refactor documentation so product rules refer to the portable contract and
  adapter documentation carries Supabase specifics.

**Exit evidence:** current Supabase behavior passes the new conformance suite;
no member-visible migration; both bindings compile through the same product
facades.

### Phase 2 — Shared conformance harness

**Goal:** make backend replacement testable.

Library has an implemented local conformance runner and vectors; its exact scope and limits live in the [Library conformance design](../architecture/backend/library-sync-conformance.md). Reuse that pattern for other product contracts rather than restarting the Library work. Extend disposable coverage as applicable against:

- the current Supabase adapter;
- a loopback member-controlled sync endpoint;
- the selected managed constrained adapter, if one is used;
- object-storage fixtures for ciphertext artifacts.

Required cases include:

- exact retry after a lost response;
- altered facts under the same operation id;
- duplicate/out-of-order admission;
- stale-base conflict;
- delete/upsert tombstone race;
- crash before first send, after send, after server commit and after local
  acknowledgement;
- malformed/corrupt ciphertext;
- redirect attempts on credentialed endpoints;
- oversized request/response bodies;
- export and erasure after uncertain commit;
- managed-service outage and quota/cost ceiling simulation.

**Exit evidence:** adapters cannot be merged unless they pass the same suite;
failures are deterministic and product-readable.

### Phase 3 — Library pilot

**Goal:** prove encrypted object storage plus backend-neutral sync on the
product already closest to the target.

Library is the first portable-backend pilot under ADR-0055. The approved
shape is encrypted object backup/restore first, followed by immutable
ciphertext objects and a small portable PostgreSQL sync endpoint using DLP1
pairing. The pilot must not broaden plaintext visibility. The [Library pilot
plan](library-pilot.md) is the single place for progress, detailed gates and
remaining implementation decisions.

Pilot scope:

1. **Done:** [Library capability inventory](../validation/library-pilot-inventory.md)
   established that object storage alone is not full multi-device sync.
2. **Decided:** portable PostgreSQL endpoint, DLP1 authentication and backup-first
   sequencing per ADR-0055.
3. Complete the approved member-controlled endpoint, its remaining hardening,
   provider and client evidence after backup/restore milestones. The pilot
   plan and [conformance design](../architecture/backend/library-sync-conformance.md)
   delimit what local evidence proves.
4. Keep Dutiva-hosted sync optional and constrained; the member's own endpoint
   is not second-class.
5. Prove second-device activation, recovery code use, interrupted upload,
   exact retry, object cleanup, erasure and rollback in disposable fixtures.
6. Ship only behind explicit configuration until the founder accepts live
   evidence.

**Exit evidence:** a member can use Library with local + own cloud and no
Dutiva account for the supported scope; any missing hosted/community feature
is named, not hidden.

### Phase 4 — Accountless and encrypted personal sync

**Goal:** move the personal products' private records away from mandatory
managed plaintext infrastructure.

Candidate order after Library: Wellness private records, Invest private
portfolio records, then Careers candidate-private records. This order is
proposed, not decided.

For each product:

- separate private records from shared/public/multi-party records;
- implement accountless local operation and export/restore;
- implement encrypted sync through the portable endpoint;
- move deterministic evaluation and extraction into the core where possible;
- leave shared/community/verdict capabilities on the existing control plane
  until their own migration decision;
- write migration import/export tooling with exact counts and rollback;
- update privacy copy only after implementation evidence exists.

**Exit evidence:** private product use is local-first with optional own-cloud
sync; remaining managed dependencies are enumerated and justified.

### Phase 5 — Managed constrained control plane

**Goal:** replace per-product Supabase dependence with a small explicit
managed capability only where still justified.

For every managed capability, write a register entry:

- product and capability;
- data classes stored;
- why member/organization-controlled infrastructure cannot provide it;
- plaintext exposure;
- provider quota/cost ceiling, alert threshold and zero-cost configuration;
- degradation behavior;
- backup/export/erasure behavior;
- adapter/implementation;
- retirement path.

Candidates likely to remain managed in some form include billing entitlement
verification, abuse control, community coordination, push token registration
and public/shared workflow state. None is approved merely by appearing here.

**Exit evidence:** every managed database/service has a written justification
and ceiling; no unmanaged implicit dependency remains.

### Phase 6 — Organization products

**Goal:** decide and implement the HR/Careers/Press/Ops/Sentinel control-plane
model.

This is deliberately later because these products involve organizations,
employees, security findings, legal/compliance records, collaboration and
audit. They cannot be treated as simple personal encrypted sync.

For each product, decide:

- which records are local drafts/cache;
- which rows are shared organizational state;
- which writes are verdicts;
- whether the organization can operate the control plane;
- whether Dutiva must operate a neutral control plane for some workflows;
- how employee/data-subject rights work in organization-operated deployments;
- how updates, security patches, backup, audit and incident response are
  supported.

Possible outcomes include organization-operated control planes, small managed
control planes, or a hybrid. A Press/Ops/Sentinel business-suite consolidation
remains a separate product-boundary decision requiring explicit amendment of the
active product/identity records; this migration does not smuggle it in.

**Exit evidence:** product-specific control-plane ADRs or amendments, with
deployment, migration and rollback evidence.

### Phase 7 — Supabase deprecation

**Goal:** retire Supabase only where a product no longer depends on it.

For each product:

1. freeze new Supabase-only feature work once its replacement is accepted;
2. run the replacement in parallel only where parallel operation cannot create
   divergent authority; otherwise use export/import cutover rather than dual
   writes;
3. rehearse migration on synthetic copies;
4. export live data with exact counts and integrity evidence;
5. cut over by product capability, not necessarily by whole product;
6. keep rollback open for a defined window;
7. delete/export remaining data according to the product's retention and
   privacy commitments;
8. rotate/delete credentials, remove cron/webhooks and close projects only
   after post-cutover evidence is accepted.

**Exit evidence:** no hidden production dependency, credential, cron, webhook,
billing check, public route or push path remains on the retired project.

## 4. Product migration matrix

| Product | Near-term migration posture | Likely managed remainder | Major blocker |
|---|---|---|---|
| Library | Pilot own-cloud encrypted object/sync architecture | Optional hosted ciphertext sync metadata, account/session index | Transactional ordering and device registration without trusted plaintext |
| Wellness | Private records local/encrypted sync first; community remains separate | Community moderation/coordination, push, optional hosted convenience | Community is inherently multi-user; server knowledge corpus/licensing |
| Invest | Private portfolio and deterministic analytics local/encrypted sync first | Market-data distribution, optional audit/verdict service, billing | Which calculations are merely local analytics versus authoritative verdicts |
| Careers | Candidate-private records local first; employer/job workflows separate | Job-board/public distribution, employer coordination, anti-abuse | HR/Careers shared-account exception and employer workflow authority |
| HR | Backend-neutral control plane; organization-operated option evaluated | Compliance/audit/identity/billing where Dutiva is neutral authority | Employee data rights, legal exposure, existing live migration risk |
| Press | Local drafts; organization newsroom workflow and public distribution separated | Publishing coordination, abuse control, organization workflow | Multi-user editorial state and public infrastructure |
| Ops | Local drafts/cache; organizational finance/governance control plane | Multi-user records and audit | Authoritative finance/governance state |
| Sentinel | Local/organization-controlled estate data where lawful; managed scanning carefully separated | Authorized scan orchestration, evidence integrity, abuse prevention | Security-sensitive operations and customer deployment support |

## 5. Migration tactics

### Prefer export/import over dual-write for private encrypted data

Dual-writing private records to two authorities creates ordering and rollback
ambiguity. For personal encrypted records, prefer a versioned export/import or
a one-way migration with a defined freeze window. If live coexistence is
needed, one backend must be read-only compatibility evidence, never a second
authority.

### Use adapter shadowing only for reads and non-authoritative validation

A new adapter can shadow-read or validate operations in a disposable/synthetic
environment. It must not become a second write authority in production unless
the protocol explicitly defines one authority chain and rollback semantics.

### Treat auth and data migration separately

A person may keep local data while changing sign-in or sync endpoint. Do not
couple account migration to ciphertext migration unless the protocol requires
it. Endpoint switching closes the old vault/session first, as ADR-0012 already
requires conceptually.

### Preserve exact operation history where it is evidence

Operation ids and receipts are migration evidence. Do not rewrite them into
new facts. Where a new protocol cannot represent legacy receipt metadata,
store a migration manifest rather than pretending the operation was born in
the new system.

### Cut over capabilities, not only products

A product may use own-cloud sync for private records while still using a
managed control plane for community, verdicts or billing. Migration is complete
per capability when that capability no longer depends on Supabase.

## 6. Operational requirements before production use

- a managed-capability register with owner, provider quota/cost ceiling, data
  class and retirement path;
- alerting before quota or budget exhaustion;
- incident states written in English and French;
- backup/restore drills for managed control planes;
- support runbooks distinguishing Dutiva-managed, member-operated and
  organization-operated failure;
- versioned protocol upgrade and rollback procedure;
- provider exit procedure for each managed service;
- privacy notices and store disclosures updated before activation;
- security review of endpoint validation, credential storage, redirect
  behavior, logging and cross-product namespace isolation.

## 7. Risk register

| Risk | Consequence | Mitigation |
|---|---|---|
| Object storage is mistaken for a transactional database | Lost update, split brain, corrupted sync order | Require a protocol-correct sync endpoint or managed ordering service for multi-writer sync |
| Ordering host forks or rolls back device views | Devices converge to different states despite valid ciphertext | Explicit fork/rollback threat model, chained ordering evidence or fail-closed reconciliation, adversarial conformance drills |
| Member-run endpoints are unreliable | Sync appears broken; support burden rises | Plain setup/tests, explicit ownership copy, graceful offline queue, no hidden fallback |
| Organization control planes become custom forks | Upgrade and security patch failure | One versioned supported package/configuration; no per-customer source forks |
| Provider terms, quota or cost changes | Hosted convenience fails unexpectedly | ADR-0048 zero-cost configuration, adapter replaceability, export path, ceiling alerts, retirement rehearsal |
| Migration exposes plaintext | Privacy regression | Ciphertext-by-default protocol, migration review, no plaintext widening gate |
| Verdict authority becomes ambiguous | Client or sync endpoint writes consequential state | Explicit verdict inventory; fail closed until authority is named |
| Auth migration creates cross-product correlation | Violates ADR-0046 | Product-local identities by default; pairwise/no-consolidation safeguards remain separate |
| Legacy clients write through old direct paths | Conflict with new ordering/admission | Fail closed or compatibility adapter with explicit cutover ordering |
| Quota or budget exhaustion looks like product failure | Members lose trust | Degraded bilingual states, local-first continuity, clear sync status |
| Protocol version skew fragments devices | Permanent conflicts or rollback | Version negotiation, minimum-supported-version errors, migration manifests |

## 8. Immediate next actions

1. **Decisions settled:** active ADRs control the backend, identity, cost and
   Library pilot direction. Do not reopen the approved first profile.
2. **Library evidence:** follow the [Library pilot plan](library-pilot.md).
   Backup/export and restore primitives, DLS1/DLP1 contracts, canonical vectors
   and disposable endpoint conformance exist in part; real provider,
   client integration and production hardening are not established by that
   evidence.
3. Validate remaining pilot gates before expanding interactive sync.
4. Review the heuristic [Phase 0 managed-backend inventory](../validation/phase0-managed-backend-inventory.md)
   per product; establish capability/authority inventories and choose subsequent
   migration scope when needed.
5. Follow the decommission runbook's per-product gates. Local-only transition
   is accepted for pre-launch non-HR products; full preservation applies
   when its premises require it. This plan does not approve deletion.

## 9. Done means

The migration is done for a capability when:

- local operation and export work without the managed backend;
- the replacement adapter passes the shared conformance suite;
- exact retry, ordering, conflicts, tombstones and erasure are proven;
- member/organization ownership and failure responsibility are plain in the
  product copy;
- existing data is migrated with counts/integrity evidence or deliberately
  left behind under a disclosed retention/deletion decision;
- rollback is rehearsed or consciously closed;
- production credentials/crons/webhooks/routes tied to the old backend are
  inventoried and retired;
- the wiki, ADRs, privacy notices and store copy describe what is actually
  true.

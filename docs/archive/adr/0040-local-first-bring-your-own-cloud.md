# ADR-0040: Local-first backends and bring-your-own-cloud [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0045](../../adr/0045-local-first-storage-backend.md).
**Date:** 2026-12-26
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva product, its backend, synchronization,
identity, object storage, assistant gateway, billing and deployment
architecture.
**Builds on:** [ADR-0001](0001-native-platform.md),
[ADR-0002](0002-identity-and-cross-domain-memory.md),
[ADR-0005](0005-local-first.md),
[ADR-0006](0006-who-pays.md),
[ADR-0012](0012-wellness-own-model-own-storage.md),
[ADR-0018](0018-one-ai-pattern.md),
[ADR-0028](0028-library-native-app.md),
[ADR-0035](0035-sign-in-and-consolidation.md).
**Companion documents:** [backend documentation index](../backend/README.md),
[target architecture](../../architecture/backend/architecture.md),
[migration plan](../../plans/supabase-migration.md), and
[documentation audit](../../architecture/backend/supabase-migration-audit.md).

## Contents

- [Context](#context)
- [Decision](#decision)
- [Consequences](#consequences)
- [Open questions](#open-questions)
- [Binding rules](#binding-rules)

## Context

The accepted platform backend is currently an isolated Supabase project per
product: Postgres with row-level security, GoTrue sign-in, PostgREST reads
and Deno edge functions. That shape protected product isolation and let the
first native platform ship quickly, but it makes Supabase the structural
center of every product even where the product is otherwise local-first.

The founder's direction on 2026-12-26 is to move away from that center:

- local-first is the default for functionality, personal data, inference,
  extraction, storage and speech;
- people may bring their own cloud or storage where a service is needed;
- managed database services are used only on free tiers and in limited
  circumstances;
- Dutiva must not turn a managed free tier, a proprietary backend feature
  or a centralized account graph into a hidden product dependency.

Several existing decisions already point this way. ADR-0005 says offline is
whole and the server is optional piece by piece. ADR-0012 lets a Wellness
member choose device-only storage or a server they control. ADR-0018 makes
device and member-owned inference first-class. ADR-0028 gives Library an
end-to-end encrypted own-storage route. What is missing is a backend-neutral
platform architecture: today's sync, admission, auth, RLS, edge-function,
migration and validation contracts are still written around Supabase.

This ADR establishes the replacement boundary. Acceptance does **not**
authorize an immediate production migration, a specific provider, a new
protocol implementation, or the removal of any live backend.

## Decision

### 1. The encrypted local vault is the center of every product

A product must remain useful with no Dutiva backend session. Local reads,
local writes, local search, local extraction, device inference, safety,
export and deletion of local data are not backend features. Backend sign-in
is an opt-in capability needed only for synchronization, multi-device
continuity, shared/multi-user work, managed verdicts or hosted convenience.

The local vault remains product-scoped and encrypted. Product data, keys,
sessions, assistant conversations and memory do not cross products by
default under ADR-0002.

### 2. Backend capabilities are separated, not treated as one Supabase project

Every backend dependency must be named as one of these capabilities:

1. **encrypted object/blob storage** for ciphertext or large public artifacts;
2. **synchronization transport** for operation envelopes, receipts,
   revisions, tombstones and recovery;
3. **identity/session service** for a product-local or organization-local
   account;
4. **verdict/control plane** for authoritative multi-user state,
   compliance, financial settlement, entitlement, abuse control or audit;
5. **AI gateway** where Dutiva-managed inference is explicitly activated;
6. **public distribution** for public pages, public newsroom content,
   job postings and model/asset distribution;
7. **notification delivery** for wake signals only, never record content;
8. **billing/entitlement verification** where a paid managed feature exists;
9. **community/multi-user coordination** where several people share one
   visible state.

A product may use different implementations for different capabilities.
No single managed database project is assumed to own them all.

### 3. Bring-your-own-cloud is a first-class backend shape

A person or organization may choose a backend they control when the product
capability permits it. The first supported shapes are architectural classes,
not vendor endorsements:

- **encrypted object storage:** S3-compatible object storage for ciphertext
  chunks, encrypted backups and content-addressed artifacts;
- **member/organization-controlled sync endpoint:** an HTTPS endpoint that
  implements Dutiva's versioned synchronization protocol;
- **organization-controlled control plane:** a deployment operated by the
  organization for workflows whose verdicts and audit records it is entitled
  to control;
- **private-network endpoint:** loopback, local-network or otherwise private
  endpoints under the existing private-address rules where the product and
  platform allow them.

Member-owned credentials are endpoint-bound, entered by the member, kept in
that product's encrypted vault, never synced, never shown again, and sent
only to their configured endpoint. Credentialed calls refuse redirects.
Unsupported or unavailable endpoints fail honestly; they never silently fall
back to Dutiva-managed processing.

### 4. Managed databases are limited infrastructure, not the product center

A Dutiva-managed database service may be used only where it is the smallest
reasonable way to provide a capability that genuinely requires Dutiva-operated
coordination, and only within a documented provider free tier. If the
capability outgrows that tier, it must move to member/organization-controlled
infrastructure, be redesigned smaller, or stop; growth never silently upgrades
Dutiva into a paid database dependency. Examples that may justify one after
review are:

- a small product-local identity/session index where accountless use cannot
  provide the feature;
- durable ordering/receipt state for hosted synchronization;
- abuse/rate-limit or entitlement state for a managed public or paid feature;
- multi-user coordination metadata that cannot be computed by one member's
  device;
- ciphertext-only sync metadata and object ledgers.

A managed database must not be used merely because it is convenient, because
Supabase already provides it, or because a free tier exists. Existing paid or
larger managed backends are legacy migration state, not precedent. Each use
names: the data class, why a device or member-controlled endpoint cannot
provide it, the provider free-tier ceiling, the degradation behavior when the
ceiling is hit, the export path and the retirement path.

### 5. Plaintext is never the default server payload

If the server does not need to read content to deliver the capability, the
server receives ciphertext or nothing. Personal records, memories,
conversations, files, titles, notes and extracted document text are private
by default. A managed service may store only the minimum metadata required
for ordering, quota, abuse control or recovery.

Where server-readable context is genuinely needed — for example a moderated
community post or an explicitly activated Dutiva-managed AI turn — the feature
must say exactly what is readable, why, under which consent, and how the
member can use the product without it.

### 6. Supabase becomes one adapter, not the architecture

The core synchronization contract must become backend-neutral: versioned
operation envelopes, durable client operation identities, exact-retry
receipts, server admission ordering, tombstones, bounded payloads and stable
refusal codes. Supabase/PostgREST/edge functions may implement that contract
as a legacy or managed adapter. A member-controlled endpoint, an
organization-controlled control plane, or another managed service may implement
the same contract without changing product domain rules.

No product rule may call Supabase-specific concepts — GoTrue, PostgREST,
service roles, database webhooks, project refs or edge-function action
routes — except inside the Supabase adapter and its migration/compatibility
documentation.

### 7. Authority is split into content, ordering and verdict authority

The current rule "the server writes verdicts" remains necessary, but it is
too broad for encrypted local-first data. The successor model distinguishes:

- **content authority:** the member's plaintext content belongs to the local
  vault; a ciphertext host cannot validate or reinterpret what it cannot read;
- **ordering authority:** a sync service may assign monotonic admission order
  or revision identifiers to opaque operation envelopes so devices converge;
- **verdict authority:** only a reviewed control plane may write balances,
  compliance outcomes, security findings, employment workflow state,
  entitlements, execution results or other verdicts with multi-user or legal
  effect.

A user-owned object store can hold ciphertext but cannot provide transactional
ordering by itself. A user-controlled sync endpoint can provide ordering only
if it implements the protocol. A managed Dutiva control plane is required only
when Dutiva is the neutral verdict authority; otherwise the organization or
member-controlled control plane should own that role.

### 8. Product isolation remains binding

Moving away from Supabase does not authorize consolidation. Products still do
not share accounts, plaintext data, credentials, inference caches, telemetry
identifiers or vaults. A future business-suite or identity-provider decision
remains separate under ADR-0035 and its unresolved gates.

A member may use the same cloud provider for several products, but each
product must use separate credentials, namespaces, encryption keys and failure
behavior. No cross-product correlation may be created by Dutiva.

### 9. Safety and degradation stay local and explicit

Crisis detection, fixed safety replies, help cards, local data access and
export never depend on a managed service, a model, a network or a paid tier.
When a backend capability is unavailable, the product states what still works,
what is waiting, what cannot be done and where the data is. It never shows a
raw network error and never silently moves content to another processor.

### 10. Migration is adapter-first and evidence-gated

No production backend is removed until the portable protocol, adapter
conformance, export/restore, rollback and product-specific cutover evidence
exist. Existing Supabase projects remain the live compatibility backends
during migration. A backend source edit alone never authorizes production
migration, deployment, data movement, credential deletion or service
termination.

## Consequences

- The platform gains a backend-neutral synchronization and service contract;
  product domain rules stay in the Rust core.
- Supabase-specific implementation moves behind adapters and migration
  tooling rather than remaining the canonical architectural boundary.
- Library is the closest existing proof shape because it already separates
  ciphertext object storage, wrapped keys and member-owned S3-compatible
  storage, but its hosted transaction/order machinery still needs a
  backend-neutral protocol.
- Personal products can move earlier than business products because their
  data can often remain local or ciphertext-only. HR, Careers, Press, Ops and
  Sentinel need separate review because shared organizational state, audit,
  compliance, employee data and security findings may genuinely require a
  control plane.
- Pricing and entitlement design must distinguish free local/own-cloud use
  from paid managed convenience. Device and member-owned-cloud use remains
  free to the member under ADR-0033's direction, apart from the member's own
  provider costs.
- ADR-0012's member-run Supabase shape becomes a legacy implementation of
  the broader member-controlled sync-endpoint decision, not the long-term
  protocol assumption.
- Managed service free tiers are an operational constraint, not a product
  promise. The architecture must survive a provider changing or removing a
  free tier.

## Open questions

1. Which exact bring-your-own-cloud profiles are supported first: encrypted
   object storage only, consumer file-sync storage such as iCloud/Drive-style
   storage, object storage plus a small sync service, or a full
   member-controlled application backend?
2. Can a synchronization protocol provide transactional admission ordering
   over plain object storage, or is a small sync service required whenever
   more than one device can write?
3. What prevents an ordering host from withholding, rolling back or forking
   device views even when it cannot read ciphertext: signed transcripts,
   cross-device chain verification, or another explicit fork-detection rule?
4. Which products support accountless local use at launch or migration, and
   which actions remain account-only?
5. Which managed capabilities, if any, are acceptable on free tiers in
   production rather than only in development or pilot use?
6. What plaintext metadata is unavoidable for multi-device sync, abuse
   prevention, billing and recovery, and what is its retention period?
7. How are organization-owned control planes deployed, upgraded, audited and
   supported without making every customer installation a custom fork?
8. How are push notification wake signals delivered without central device
   token infrastructure, and which products may simply go without push?
9. How are paid entitlements verified when the data plane is member-owned?
10. What is the migration order for Wellness and Invest, and which server-side
    verdicts those products still require after deterministic/local evaluation
    is moved into the core?
11. Does ADR-0035's proposed central identity remain necessary, or should
    product-local/member-controlled identity become the long-term default?
12. What data-residency and legal requirements apply when the member chooses
    the cloud provider and region?
13. How are own-cloud endpoint configuration and credentials provisioned on a
    second device without syncing those credentials: manual re-entry, a
    member-visible transfer, or another explicit mechanism?
14. Which existing public/community features cannot be reasonably provided in
    a bring-your-own-cloud deployment, and how are those limits disclosed?

## Binding rules

- Local-first is the default; a backend dependency must be justified per
  capability.
- Personal plaintext never goes to a backend by default.
- Member-owned cloud credentials stay in the product vault, endpoint-bound
  and never synced.
- No hidden fallback from `device` or `own` to Dutiva-managed infrastructure.
- Backend protocols are versioned and backend-neutral outside adapters.
- Exact retry, admission ordering, tombstones, conflict evidence and stable
  refusal codes survive every migration.
- Managed database use requires a written capability justification, provider
  free-tier ceiling, degradation/stop path, export path and retirement path.
- Product isolation, safety-first behavior, bilingual degraded states and
  self-serve export/erasure remain binding.

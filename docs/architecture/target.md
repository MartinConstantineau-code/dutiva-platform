# Dutiva target architecture

**Status:** active explanatory target architecture (reconciled 2026-12-29)
**Authority:** active [ADRs](../adr/README.md) control; [wiki](../wiki/Home.md) describes current implementation and [validation](../validation/README.md) supplies dated proof. This synthesis neither supersedes decisions nor claims implementation.
**Source:** the completed 44-decision v0.4 questionnaire and the reconciled v0.4 comparison.

This is the approved direction for Dutiva as a whole, not a description of everything already built. The apps stay separate, share a foundation, protect personal information and use outside services only for justified needs. See [how the platform works today](../wiki/Architecture.md).

## More technical details

## 1. Executive specification

Dutiva is a family of independent product applications built on shared foundations. Personal structured data is local-first in encrypted device vaults. Product rules live in one portable shared core, while apps remain thin clients. Online services exist only where coordination, shared state, exact verdicts, external provider effects or controlled ownership genuinely require them. Those services are small, product-scoped, portable and evidence-tested rather than organized around a managed backend provider.

Synchronization is an exact-operation protocol, not file copying or best-effort upload. Servers receive ciphertext or nothing unless plaintext is strictly necessary for a documented capability. For authoritative shared or external outcomes, devices draft locally and the named control plane issues verdicts; private local outcomes remain core-owned. Large files and backup chunks share one encrypted object layer, while live synchronization remains separate.

Security is privacy-preserving by default: product-isolated identity, accountless/pairing modes where possible, no automatic cross-product correlation, standard authentication mechanisms, server/database authorization enforcement, proven encryption now, and careful hybrid post-quantum migration over time.

Operations are intentionally small: simple portable services, PostgreSQL-backed durable jobs where asynchronous work exists, privacy-preserving observability, scale-conscious design, and objective triggers before adding complex infrastructure.

Delivery uses **GitHub as canonical source control and GitLab as mirror** as the approved direction. Until a migration is explicitly executed, the current operational truth remains unchanged. Validation is risk-tiered, executable, dated and sized for a solo developer.

## 2. Binding architecture principles

Binding force comes from the active ADRs; the principles below summarize them.

1. **Shared foundation, separate products.** Products remain independently usable apps sharing one app foundation rather than becoming a super-app.
2. **The core owns rules.** Important product rules are not rewritten separately in each app or service.
3. **Local-first personal data.** Encrypted SQLite is the canonical structured local store.
4. **Authority is explicit.** Data is classified by content ownership, ordering authority and verdict authority, not vague local/cloud labels.
5. **Ciphertext-or-nothing by default.** Plaintext server visibility is a justified exception, never the default.
6. **Exact synchronization.** Durable operation identifiers, outbox state, atomic acknowledgements and adversarial protocol evidence are required.
7. **Named control planes write shared/external verdicts.** Private records and local calculations stay core-owned (ADR-0045).
8. **Product isolation.** Backend machinery may be shared, but private data, credentials and authorization boundaries are not merged.
9. **Small portable operations.** Complexity is deferred until measured need, but design remains scale-conscious.
10. **Evidence before claims.** Architecture claims require executable, dated validation appropriate to risk.

## 3. Decision architecture by layer

### Frontend and product applications

| Decision | Result | Architecture direction |
|---|---|---|
| FE-01 | Approve | Use one shared app foundation, adding device-specific pieces only when truly needed. |
| FE-02 | Approve | Use one shared design system across Dutiva products, adapted appropriately to each device. |
| FE-03 | Approve | Clearly explain exact work/sync states instead of a simple online/offline indicator. |
| FE-04 | Approve | Require bilingual English/French support and accessibility from the start. |
| FE-05 | Approve | Keep separate product apps sharing a common foundation rather than one large super-app. |

### Backend and service architecture

| Decision | Result | Architecture direction |
|---|---|---|
| BE-01 | Approve | Keep important product rules in one shared core/rulebook rather than rewriting them separately in each app or service. |
| BE-02 | Approve | Use a few small, well-organized services rather than scattered hosted functions or many microservices. |
| BE-03 | Resolved | Use Go as the default for new small control-plane services, with justified multi-language exceptions: Rust for the portable core/exact protocol-critical reuse and TypeScript for existing/transitional backends where migration is unjustified. |
| BE-04 | Approve | Share backend machinery/templates/operations patterns, not private product data or authorization boundaries. |
| BE-05 | Approve | Devices own private content and drafts; named control planes issue authoritative shared/external verdicts (ADR-0045). |
| BE-06 | Approve | Require durable, receipted background work and protection against duplicate external effects. |

### Data, storage, synchronization and recovery

| Decision | Result | Architecture direction |
|---|---|---|
| DB-01 | Approve | Use encrypted SQLite as the canonical local home for structured personal records. |
| DB-02 | Approve | Use PostgreSQL only where server-side shared or exact state truly requires it. |
| DB-03 | Approve | Prefer portable/user-controllable PostgreSQL hosting; managed services only as documented exceptions. |
| DB-04 | Approve | Classify data by content ownership, ordering authority and verdict authority rather than broad local/cloud labels. |
| DB-05 | Approve | Use encrypted-or-nothing server synchronization by default, with plaintext only as a justified exception. |
| DB-06 | Approve | Use durable exact-operation synchronization with operation receipts and atomic server acknowledgements. |
| DB-07 | Approve | Use one encrypted object/chunk layer for large files and backups while keeping live sync separate; ordinary OS backups are optional extra protection. |

### Communication, contracts and protocol behavior

| Decision | Result | Architecture direction |
|---|---|---|
| API-01 | Approve | Use purposeful typed commands/sync operations, with REST/OpenAPI where suitable. |
| API-02 | Approve | Require machine-checkable contracts for stable interfaces and protocol specifications/test examples for synchronization. |
| API-03 | Approve | Require exact retry and concurrency protection so retries cannot duplicate effects or silently overwrite concurrent changes. |
| API-04 | Approve | Use compatible interface evolution and standardized safe error responses. |
| API-05 | Approve | Use durable job/file/webhook boundaries by default; realtime only as optional change-hint layer or bounded response stream when justified. |

### Security, identity and privacy

| Decision | Result | Architecture direction |
|---|---|---|
| SEC-01 | Approve | Product-isolated and accountless/pairing identity remain first-class; no standing central sign-in target (ADR-0046). |
| SEC-02 | Resolved | Use a need-based posture: accountless/pairing first; choose managed sign-in, Keycloak or Ory per concrete cloud-backed account product need; avoid custom identity and central cross-product identity. |
| SEC-03 | Approve | Use appropriate standards-based browser, native, passkey and device/pairing authentication mechanisms. |
| SEC-04 | Approve | Use simple server-enforced permission rules plus database row-level protection for sensitive shared state. |
| SEC-05 | Approve | Use proven encryption now while preparing careful hybrid post-quantum migration and full key lifecycle controls. |
| SEC-06 | Approve | Require strict privacy minimization plus product-specific security threat evidence. |

### Runtime and operations

| Decision | Result | Architecture direction |
|---|---|---|
| RT-01 | Approve | Choose runtime ownership per capability: local/member-controlled where possible, Dutiva-hosted only when genuinely needed. |
| RT-02 | Approve | Use simple operations now with scale-conscious design and objective triggers before adding complex infrastructure. |
| RT-03 | Approve | Use one durable PostgreSQL-backed job model for scheduled/background work instead of scattered cron-triggered functions. |
| RT-04 | Approve | Use privacy-preserving, product-scoped, high-signal operational observability. |
| RT-05 | Approve | Use product-specific evidence-based cost, recovery and service-level targets rather than universal promises. |

### Delivery, source control and release discipline

| Decision | Result | Architecture direction |
|---|---|---|
| DEV-01 | Change | Use GitHub as the canonical source and GitLab as the mirror. |
| DEV-02 | Approve | Use conservative scoped CI gates with automatic escalation to broader/full validation for shared or unclear risk. |
| DEV-03 | Approve | Use immutable releases plus automated evidence about what was built and deployed. |
| DEV-04 | Approve | Use controlled production promotion and safe staged database migrations. |
| DEV-05 | Approve | Keep architecture decisions, how-it-works documentation and validation evidence clearly separated. |

### Quality, validation and evidence

| Decision | Result | Architecture direction |
|---|---|---|
| QA-01 | Approve | Use automation/simulation by default, real engine automation where possible, and targeted physical-device evidence for high-risk capabilities. |
| QA-02 | Approve | Require automated adversarial protocol tests for synchronization and exact-retry behavior before broad endpoint support expands. |
| QA-03 | Approve | Use automated bilingual/accessibility/design/adaptive experience gates with targeted device review when justified. |
| QA-04 | Approve | Use deterministic core/server enforcement plus pinned models, golden evaluations, canary comparison and rollback for AI changes. |
| QA-05 | Approve | Use risk-tiered, executable, dated evidence sized for solo sustainability rather than broad manual compliance checklists. |

## 4. Integrated target shape

### Applications

Each product is independently distributed and self-service, with shared design, localization, accessibility, offline-state and app-platform foundations. English and French are first-class from the start. Interfaces communicate exact work/sync states rather than hiding uncertainty behind a simple online/offline badge. Device-specific behavior is added only where genuinely needed, while the shared foundation remains the default.

### Core and services

The portable shared core owns nontrivial product rules, memory behavior, synchronization logic and assistant constraints. Online functionality is organized into a few small, well-organized services per product/capability area rather than scattered hosted functions or a large microservice fleet. Go is the default for new small control-plane services, while Rust remains the portable core language and may fit exact protocol-critical reuse; TypeScript remains transitional where existing backend or deployment integration makes migration unjustified. Existing implementation patterns may transition gradually; target architecture does not require a rewrite merely to match the diagram.

Named control planes issue verdicts for authoritative shared or external outcomes such as shared settlement, organizational workflow state, moderation, signing and security-control actions. Sync admission and lifecycle receipts record their own operational outcomes, not the correctness of private records. The [backend authority model](backend/architecture.md#3-authority-model) explains this distinction under ADR-0045.

### Data and recovery

Encrypted SQLite is the canonical device store for structured personal records. PostgreSQL is used only where server-side shared or exact state genuinely requires it. Hosting remains portable or user-controllable where practical; managed services are documented exceptions rather than the architectural center.

Synchronization never copies a live database file. Writes enter a durable local outbox in the same transaction as the domain mutation. Operations carry stable identifiers bound to their payload/intent. Server processing commits domain state, dedup outcome, journal/receipt and audit metadata atomically. Pull cursors advance only from authoritative ordering, never merely because a push succeeded.

Large files and backup chunks use one encrypted object/chunk layer. Backup snapshots are recovery artifacts, not multi-writer replication. Live synchronization is separate. Ordinary operating-system backups may provide additional protection but are not the product recovery design.

### Communication

Remote communication uses purposeful typed commands and synchronization operations. REST/OpenAPI is appropriate for suitable public or simple surfaces, but synchronization and exact operations are governed by protocol specifications, machine-checkable contracts and canonical test vectors.

Retryable actions require stable request/operation identity, payload binding, expected revisions where appropriate, bounded retries and explicit conflict/error behavior. Interfaces evolve compatibly and use standardized safe errors that do not leak internals. Realtime is not the default; it is limited to narrow justified cases such as contentless change hints with polling fallback or bounded response streaming.

### Security and privacy

Identity is product-isolated by default. Accountless/pairing operation is first-class where it fits. There is no standing central sign-in target; any concrete future identity capability must follow ADR-0046’s pairwise/no-consolidation safeguards. Browser, native, passkey and device/pairing authentication use appropriate standards-based mechanisms. Possession of a device registration or sync cursor is not authorization by itself.

Authorization is enforced server-side and, for sensitive PostgreSQL-backed shared state, reinforced by database row-level protection. Permissions remain simple and auditable rather than highly dynamic for its own sake. Cryptography uses proven mechanisms now, protected local vault keys, explicit device enrollment/rotation/revocation/recovery, and careful hybrid post-quantum migration without custom primitives or solo substitution.

Telemetry is minimized, product-scoped and opt-in where client-generated. Product-specific threat evidence must cover malicious endpoints, withheld updates, metadata inference, replay/fork/rollback behavior, device theft, restore coercion, secret leakage and assistant misuse.

### Runtime and operations

Runtime ownership follows capability need: local-only where possible, member/organization-controlled where ownership matters, and Dutiva-operated control planes only where coordination genuinely requires them. The initial operating model uses simple portable services and PostgreSQL-backed jobs. Kubernetes, service mesh, Redis and dedicated queue systems are deferred until objective measured triggers show which exact problem they solve.

Background work uses one durable job model with fencing, retry ceilings, cancellation, dead-letter handling and reconciliation for external provider effects. Observability is high-signal, redacted, product-scoped and privacy-preserving. Cost, recovery and service-level targets are product/capability-specific and evidence-based rather than universal promises. [ADR-0048](../adr/0048-pricing-cost.md) controls the durable zero-cost configuration and optional paid-substitution boundary; [backend architecture](backend/architecture.md) describes capability ownership.

### Delivery and validation

The approved source-control direction is GitHub canonical and GitLab mirror. This is a directional decision, not an already completed migration. A migration plan must reverse mirror direction deliberately, preserve exact branch/tag synchronization, move or recreate CI trust boundaries, protect secrets, define cutover/rollback and update documentation only after verification.

CI uses conservative scoped gates with automatic escalation for shared core, cross-product, build-system, deployment, release or unclear inputs. Releases are immutable and supported by automated evidence about what was built and deployed. Production rollout is controlled, with safe expand/migrate/contract database evolution. Architecture decisions, how-it-works documentation and validation evidence remain distinct.

Testing is automation-first. Real SQLite/PostgreSQL/browser/runtime automation is used where practical; physical-device testing is targeted to high-risk capabilities rather than universally blocking deployment. Synchronization and exact-retry behavior require adversarial protocol tests. AI behavior requires deterministic enforcement plus pinned models, golden evaluations, canary comparison and rollback for model changes. Evidence is risk-tiered, executable, dated and sized for solo operation.

## 5. Evidence tracks

### BE-03 — server language: resolved provisionally

The narrow TypeScript/Go/Rust comparison was completed on 2026-12-29. All three implementations passed the same correctness harness; performance measurements overlapped and were too noisy to choose a throughput winner. Go showed the strongest solo-operational balance: low memory, a single deployable binary, fast warm builds and straightforward auditability. The recorded decision is Go as the default for new small control-plane services, with justified multi-language exceptions rather than language exclusivity. This remains subject to validation on one real product migration slice before wide rollout.

### SEC-02 — identity provider: resolved as need-based

The evidence comparison was completed on 2026-12-29. It did not justify one universal provider. The recorded decision is need-based: accountless/pairing remains first; managed sign-in, Keycloak or Ory are selected only when a concrete cloud-backed account product requires them. Ory is the most promising self-hosted candidate for first-party product accounts, managed sign-in remains the lowest-operational-burden option, and Keycloak is reserved for concrete organization/federation needs. Provider-specific pilots must still verify passkeys/MFA, session revocation, export/delete, region/subprocessors, realistic cost and product isolation before adoption. Custom identity and central cross-product identity remain excluded.

## 6. Important cross-layer consequences

1. **GitHub canonical affects delivery, not product architecture.** CI, mirrors, permissions, release evidence and documentation must move coherently; source-control migration does not itself change runtime/data decisions.
2. **Ciphertext-or-nothing constrains server features.** Search, analytics, AI processing, support tooling and sharing cannot assume plaintext access. Server-readable cases need explicit justification and product-specific boundaries.
3. **Exact sync depends on several layers jointly.** DB-04/DB-06, API-03, QA-02 and server verdict authority must be implemented as one coherent protocol, not as independent partial features.
4. **Portable PostgreSQL enables backend neutrality.** It supports exact shared state and durable jobs without making Supabase or another managed provider the center.
5. **Product isolation constrains convenience.** Central accounts, shared telemetry, cross-product AI memory and consolidated databases must not silently weaken isolation.
6. **AI quality and safety are separate concerns.** Model quality may vary by provider/version, but autonomy, memory, credential and safety enforcement remain deterministic and outside the model.
7. **Simple operations do not mean fragile operations.** Durability, backup/restore, rollback, redacted observability and objective scale triggers remain mandatory.
8. **Evidence is part of architecture.** A requirement without executable dated evidence is a design intention, not validated implementation truth.

## 7. Non-goals and exclusions

- No wholesale adoption of the greenfield v0.3 bundle.
- No implementation-code change implied by this specification.
- No automatic supersession of accepted ADRs.
- No merger of product databases, credentials or authorization boundaries.
- No live SQLite file synchronization.
- No server-readable plaintext by default.
- No custom identity system or custom cryptographic primitives.
- No universal uptime promise or universal physical-device testing gate.
- No Kubernetes/service mesh/dedicated queue adoption without measured need.
- No realtime-first architecture.

## 8. Adoption constraints

Before implementation authority changes, the approved direction must be translated into the repository's normal governance artifacts: decision records where needed, how-it-works documentation, capability matrices, migration plans and dated validation evidence. Existing accepted ADRs remain controlling until formally amended or superseded through that process.

Migration cost is treated separately from architectural merit. A target can be strategically correct while still requiring staged adoption. In particular, GitHub-canonical migration, backend service consolidation, sync protocol hardening, object/chunk recovery, identity-provider selection and server-language selection each require their own scoped plan and evidence.

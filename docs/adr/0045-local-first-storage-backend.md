# ADR-0045 — Local-first storage, synchronization and backend capabilities

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** ADR-0005, ADR-0040, ADR-0041, storage/sync portions of ADR-0001, plus relevant backend-neutral capability constraints from ADR-0020/0022/0023/0024/0028.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

Personal products should remain useful offline. Information should stay protected on the device, and services receive encrypted information or nothing unless a documented exception needs readable data. Shared decisions and external outcomes still require the responsible authority.

The binding decision follows. See the [product and platform guides](../README.md) for current behavior and limitations.

## Decision

### 1. Local-first means offline-wholeness

Personal products must remain coherent and useful without network access. Offline support is explicit per feature rather than vague. Safety behavior must not depend on network, model, server availability or subscription state. Server functionality is an optional enhancement unless a capability is inherently shared or cloud-backed.

### 2. Encrypted local structured store

Encrypted SQLite — or an explicitly reviewed encrypted local equivalent — is the canonical structured store for personal product records. Product vaults remain isolated by product/install/device context as appropriate. A live SQLite database file is never synchronized as a file.

### 3. Exact operation synchronization

Synchronization is a core-owned exact-operation protocol. Writes enter a durable local outbox in the same transaction as the domain mutation. Operations carry stable identifiers bound to payload/intent. Server processing must atomically commit domain state, deduplication outcome, journal/receipt and audit metadata. Pull cursors advance only from authoritative ordering.

### 4. Data authority is explicit

Every data class is classified by:

- content authority: who can change the content;
- ordering authority: who orders competing operations;
- verdict authority: who decides authoritative shared or external outcomes.

Local ownership of content does not disappear merely because a server transports, orders or stores ciphertext. The local core may commit private records and deterministically calculate private outcomes (including local exact-money ledgers). A verdict is an authoritative shared or external consequential outcome that requires a named control plane; clients cannot write or grant that authority. Admission/order receipts authenticate ordering and committed transport state, not the truth of private content. Devices retain drafts or pending intent until the responsible control plane confirms its verdict.

### 5. Ciphertext or nothing by default

Servers receive ciphertext or no data unless plaintext is strictly required for a documented capability. Plaintext visibility is a product-specific justified exception with explicit minimization, retention, authorization, audit and threat evidence. Analytics, support, search, AI processing or convenience are not automatic plaintext justifications.

### 6. Backend capabilities are separated

Backend functionality is decomposed by capability rather than centered on a managed-backend vendor: synchronization transport/admission, object storage, identity/device trust, exact verdict/control plane, notifications, billing/entitlements, jobs, migrations and observability. A capability may be absent, local, member-controlled, Dutiva-operated or third-party-operated depending on need.

### 7. Bring-your-own-cloud is first-class

Where a product supports BYOC or member-controlled infrastructure, it must be a first-class ownership mode rather than an afterthought. Credentials, endpoint behavior, tenancy, backup/restore and migration behavior must be explicit. Member-owned endpoints or storage never silently become Dutiva-controlled data paths.

### 8. PostgreSQL is justified server state

PostgreSQL is used only where server-side shared state, exact verdicts, durable jobs or controlled ownership truly require it. Portable/user-controllable hosting is preferred. Managed database services are documented exceptions rather than the center of the architecture. Product databases remain separate. Infrastructure cost and optional paid substitutions follow [ADR-0048](0048-pricing-cost.md#1-meaningful-free-use); no paid service is an unavoidable foundation.

### 9. Large bytes use one encrypted object/chunk layer

Large files, media, archives and backup chunks use one encrypted object/chunk architecture with content addressing, integrity verification, bounded memory behavior and restore evidence. Live synchronization remains separate. Backup snapshots are recovery artifacts, not multi-writer replication. Ordinary OS backups may add protection but are not the product recovery design.

### 10. Durable backend work

Scheduled/background work uses a small number of durable PostgreSQL-backed job/control-plane mechanisms where needed. Jobs require fencing, retry ceilings, cancellation, dead-letter handling and reconciliation for external provider effects. Durable queued jobs are preferred over scattered cron-triggered functions or unmanaged retry loops.

### 11. Contracts and operations

Stable interfaces use machine-checkable contracts. Exact operations require protocol specifications, canonical test vectors, adversarial retry/fork/replay tests and safe error behavior. Realtime is not default; contentless change hints or bounded response streams require justification. Observability is product-scoped, redacted, privacy-preserving and high-signal.

### 12. Migration discipline

Migration from transitional backend implementations is adapter-first and evidence-gated. Existing TypeScript backends may remain where migration is unjustified. Go is the default for new small control-plane services. Rust may own exact protocol-critical shared logic. Language choice never excuses duplicated product rules or weak evidence.

## Boundaries and non-goals

- No live database-file synchronization.
- No merging product databases, credentials, vault namespaces or authorization boundaries.
- No plaintext-by-default server convenience.
- No universal requirement for every product to use the same hosting provider or same server capability set.
- No realtime infrastructure merely because sync exists.
- No expansion of Firebase/Supabase/managed-backend dependence in transitional apps.

## Evidence and activation gates

Before broad sync support expands, evidence must cover adversarial retries, duplicate delivery, forked devices, offline mutation, interrupted acknowledgements, rollback/replay attempts, cursor correctness, erasure and restore behavior. Object/chunk recovery requires restore drills, disk-full/interruption behavior and memory/performance measurements. Durable jobs require external-effect duplicate-prevention evidence.

## Deferred or unresolved items

- Exact per-product plaintext exceptions, if any, require separate product evidence and approval.
- Deployment/hosting topology remains dependent on the public-surface/deployment review.
- BYOC provider support is added only per concrete product need.
- Exact operation format and canonical vectors are contract work, not assumed implementation. Library’s approved pilot is recorded in [ADR-0055](0055-library.md); the [DLS1 protocol](../specs/library-sync-protocol.md) and [pilot plan](../plans/library-pilot.md) own its contract and evidence gates.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0040 | Backbone for local-first/BYOC/backend-capability separation, amended for resolved v0.4 decisions. |
| ADR-0041 | Backbone for encrypted local store and exact sync protocol substantially intact. |
| ADR-0005 | Offline-wholeness and explicit server-use principles absorbed; stale stand-alone proposal superseded. |
| ADR-0001 | Storage/backend portions redistributed here rather than duplicated in the platform constitution. |
| Product ADRs | Backend implementation details subordinated to portable capability architecture. |

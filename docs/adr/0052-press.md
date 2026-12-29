# ADR-0052 — Press product direction

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** Press portions of ADR-0019 and ADR-0022.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

Communication helps organizations manage editorial and communications work. Drafting, approval and publication are separate, and an assistant cannot publish outside approved authority.

The binding decision follows. See the [product and platform guides](../README.md) for current behavior and limitations.

## Decision

### 1. Press is a self-serve organization product

Press is organization-scoped and self-serve from the start. Organizations can sign up, configure, use, pay, export and leave without manual Dutiva intervention. It serves editorial/communications workflows without requiring a sales or onboarding gate.

### 2. Native/core product architecture

Press uses the shared native/core platform. Core-owned rules govern lifecycle, validation and domain invariants; the server remains authoritative for shared organization state and exact verdicts. Encrypted local organization caching supports offline/read/responsive behavior without transferring authority to the client.

### 3. Editorial authority remains explicit

Drafting, review, approval, publication and external distribution states are explicit. A model may assist with drafting or organization, but it does not publish, send or alter externally visible content outside approved action authority. Human/editorial approval boundaries are product-critical.

### 4. Paige is the Press assistant

Paige is the Press-specific assistant identity. Shared execution, model, credential, safety and autonomy mechanics come from ADR-0047. Paige's context access is tenant- and role-bounded. It must not cross organization boundaries or use another product's personal data.

### 5. Memory/proposal exceptions are narrow or deferred

Any Press-specific exception involving memory confirmation, grouped proposals, organization ceilings or publication-like actions must be explicitly narrowed and evidenced before activation. The unresolved ADR-0034 exception is not a general license for automatic memory or publication behavior.

### 6. Backend implementation is capability-based

Original Supabase/cron/project assumptions are implementation history. Target backend behavior follows ADR-0045: separated capabilities, PostgreSQL only where shared/exact state or durable jobs require it, portable operations, exact contracts and evidence-gated migration.

## Boundaries and non-goals

- No automatic external publication or distribution by model output.
- No cross-tenant context use.
- No plaintext server visibility beyond explicit organization capability requirements.
- No dependence on a particular managed backend as architectural truth.
- No generic memory exception broadened beyond its approved Press-specific evidence.

## Evidence and activation gates

- Editorial action automation requires deterministic enforcement, visible proposal state, expiry, audit, undo/retraction path and tenant-permission evidence.
- Publication/external distribution requires exact-operation and duplicate-prevention evidence.
- Organization cache/sync requires adversarial stale-access and authorization evidence.
- Any assistant memory exception requires provenance/consent/expiry evidence or explicit narrowing.

## Deferred or unresolved items

- Exact editorial lifecycle and publication integrations are product specs.
- Press memory/proposal exceptions remain deferred until concrete evidence exists.
- Exact migration state belongs in implementation documentation, not decision truth.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0019 | Press native-product substance absorbed; stale topology removed. |
| ADR-0022 | Durable Press organization/domain/editorial/cache architecture carried forward with backend/AI amendments. |

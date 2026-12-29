# ADR-0051 — HR and Careers product direction

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** HR portions of ADR-0019, ADR-0020, ADR-0021, ADR-0026.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

Personnel serves organizations and Carrières serves candidates within the HR product boundary. Shared organization decisions require authorized server actions, and personal candidate records stay distinct.

The binding decision follows. See the [product and platform guides](../README.md) for current behavior and limitations.

## Decision

### 1. HR is a self-serve organization product

HR is organization-scoped and self-serve: an organization can sign up, configure, use, pay, export and leave without requiring manual Dutiva intervention. Human support may be available but is never required to start.

### 2. Native/core workspace direction

HR uses the shared native/core platform for durable product rules, local organization cache, synchronization/outbox behavior and thin-client apps. Core-owned rules remain portable; server verdicts remain authoritative where shared organization state requires them. Migration sequencing and old repository/backend placement are history, not active architecture.

### 3. Organization data remains organization-scoped

HR organization data, roles, permissions and workflows are tenant-isolated. Encrypted local organization caching may support offline/read/responsive behavior, but it does not make the client authoritative. Authorization is server-enforced and role-aware.

### 4. Ellis is the HR assistant

Ellis is the HR-specific assistant identity. It may use only explicitly approved workspace context for the member's role and task. Shared execution, credentials, safety, model and autonomy mechanics come from ADR-0047. Ellis must not write organization records outside approved action authority, must not invent legal/compliance certainty and must use consistent non-legal-advice boundaries where appropriate.

### 5. Careers is the candidate-facing app inside the HR product boundary

Careers is a separate candidate-facing application but remains within the HR product/account boundary as a documented narrow exception. This is not precedent for broader cross-product consolidation. A person who is both candidate and organization member may have one HR-product account where product design requires it, while candidate data still has its own domain/cache and strict visibility rules.

### 6. Candidate/employer visibility remains strict

Employers must never see candidate-side private controls, reflections or unrelated personal data through the wrong app. Candidate application/material visibility is explicit and role-scoped. Careers auto-apply or similarly consequential assistant behavior is not a blanket permission; it requires explicit product evidence, consent, logs, undo/withdrawal behavior and deterministic enforcement.

### 7. Careers does not merge into Wellness or other personal products

HR/Careers data is never joined with Wellness or other personal products. Carried-memory/share mechanisms follow strict one-item member-controlled rules from ADR-0046/ADR-0047 where applicable; Dutiva Web/HR does not silently receive personal-product content.

## Boundaries and non-goals

- No cross-product account/data consolidation beyond the documented HR/Careers exception.
- No employer visibility into private candidate state outside explicit application boundaries.
- No legal advice claims.
- No automatic assistant writes or auto-apply without approved authority/evidence.
- No stale React/native migration details as active target truth.

## Evidence and activation gates

- Tenant isolation, role permissions and candidate/employer visibility require automated adversarial authorization evidence.
- Local organization cache/sync requires exact-operation and stale-access evidence.
- Ellis context/action behavior requires deterministic enforcement tests and legal/compliance wording review.
- Auto-apply or external submission behavior requires explicit consent, audit, undo/withdrawal and duplicate-prevention evidence.

## Deferred or unresolved items

- Exact Careers auto-apply policy remains unresolved until evidence and product design are approved.
- Exact module scope and migration state belong in current implementation documentation and product specs.
- Organization autonomy ceilings and stale-access exceptions require concrete design before activation.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0019 | HR native-product substance absorbed; stale topology removed. |
| ADR-0020 | Durable HR architecture absorbed; migration/cutover details moved to history/validation. |
| ADR-0021 | Ellis-specific identity/context/safety/action/legal boundaries retained; shared AI mechanics moved to ADR-0047. |
| ADR-0026 | Careers narrow HR-product exception retained with explicit non-precedent language. |

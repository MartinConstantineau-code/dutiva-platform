# ADR-0048 — Pricing, entitlements and cost boundaries

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** ADR-0006, ADR-0033, and cost/access portions of product records.
**Implementation status:** decision truth only; see wiki and validation for current state

## Decision

### 1. Meaningful free use

Products should provide meaningful free or on-device use where feasible. A person must be able to understand and evaluate the product without artificial dependency on paid cloud infrastructure when local/device capability can satisfy the need.

### 2. Safety is never sold

Safety, crisis behavior, moderation needed for safety, core accessibility and essential protection behavior must not depend on paid access, model quality tier or invitation status. A paid tier may improve convenience or capability, never basic safety.

### 3. Device and member-controlled use is not metered as Dutiva cost

On-device execution, member-owned models/endpoints and member-controlled storage are not metered as Dutiva-hosted usage merely because the product supports them. Product UX must disclose who operates and pays for member-controlled providers.

### 4. Server-side entitlement authority

Entitlements and usage allowances are enforced server-side where server capability is involved. Clients may display or cache state, but they do not grant themselves paid capability. Product databases and entitlement boundaries remain isolated.

### 5. Cost ceilings and sustainability

Dutiva-hosted expensive capabilities require explicit cost ceilings, capacity controls, entitlement rules and operational evidence. Invitation, waitlist or paid limitation may be temporary cost controls; they must not be represented as permanent architecture unless explicitly decided.

### 6. Simple product-specific pricing

Pricing should be simple, understandable and product-specific rather than a complex cross-product bundle by default. Annual pricing follows consistent commercial rules. Prices, plan names, packaging and exact allowances are commercial/product documentation, not architecture decision truth.

### 7. No hidden cross-product subsidy through data consolidation

Cost pressure is never a justification for merging product databases, identities, telemetry or authorization boundaries. Shared implementation machinery may reduce cost only while preserving isolation.

## Boundaries and non-goals

- No paid safety gate.
- No architecture ADR containing mutable exact prices.
- No unlimited Dutiva-hosted AI or compute commitment without cost controls.
- No metering of member-owned providers as if they were Dutiva infrastructure.
- No cross-product commercial bundle that weakens product isolation.

## Evidence and activation gates

- Any cloud AI or high-cost server capability requires measured unit-cost, usage projection, abuse-control and entitlement evidence before broad activation.
- Temporary invitation/capacity controls require explicit review/removal criteria.
- Billing or entitlement implementation requires server-authority and audit evidence.
- Product-specific recovery/support commitments must align with sustainable solo operations.

## Deferred or unresolved items

- Exact prices, plan names and allowances move to product/commercial documentation.
- Product-specific trial, credit-pack, invite or migration behavior is commercial/operations design, not architecture.
- Invest-specific pricing and access boundaries remain product decisions under legal/evidence constraints.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0006 | Durable free/safety/entitlement/cost-ceiling principles absorbed; stale commercial details superseded. |
| ADR-0033 | Pricing principles carried forward; exact prices/plans externalized. |
| Product ADRs | Access/invite/cost details subordinated to this record and product-specific evidence. |

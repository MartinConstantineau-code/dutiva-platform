# ADR-0054 — Sentinel product direction

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** Sentinel portions of ADR-0019, ADR-0024, ADR-0037.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

Contrôle supports security assessment and evidence, with controlled managed protection as a conditional direction. No assessment guarantees safety, and assistant output does not authorize device changes.

The binding decision follows. See the [product and platform guides](../README.md) for current behavior and limitations.

## Decision

### 1. Sentinel is a self-serve organization security product

Sentinel is organization-scoped and self-serve. It provides assessment, evidence, posture and — only under strict gates — managed protection for client systems. It is not a guarantee of safety and must not use language implying complete protection.

### 2. Assessment foundations remain central

Sentinel preserves organization isolation, asset verification, probe tiers, findings, posture scoring, compliance evidence, review discipline and clear informational-tooling language. Evidence must distinguish observation, inference, verified control state and remediation outcome.

### 3. Managed protection is a controlled long-term direction

Sentinel may evolve toward an authorized security control plane that installs, configures, enforces, maintains and verifies protections, including bounded automated remediation. This direction is conditional, not an implementation claim. Client authorization, scope, rollback, verification, incident controls and audit evidence are mandatory before activation.

### 4. Models never execute authority

Model output is never execution authority. Deterministic domain code, signed/exact change requests, scoped permissions, policy evaluation, client authorization and server verdicts control what may run. A model may summarize, prioritize or draft proposals only within ADR-0047 constraints.

### 5. Remediation requires strict action discipline

Any automated or assisted remediation requires explicit authorization, exact scope, preflight validation, dry-run/rollback plan, audit log, verification evidence, failure containment, cancellation and incident handling. Destructive or availability-impacting action requires stricter approval and may be prohibited by default.

### 6. Organization and client isolation

Sentinel tenants, assets, findings, credentials, control-plane state and evidence remain isolated. Credentials or access grants are minimized, scoped, revocable and never shared across organizations or products.

### 7. Backend implementation is capability-based

Assessment/probe/control-plane capabilities follow ADR-0045: exact operations, durable jobs, PostgreSQL where shared/exact state truly requires it, portable service design and evidence-gated migration. Original backend/cron details are implementation history.

## Boundaries and non-goals

- No safety guarantee or absolute security claim.
- No unbounded automated remediation.
- No model-directed control-plane execution.
- No cross-tenant credential/evidence sharing.
- No implementation claims for managed protection before evidence exists.

## Evidence and activation gates

Managed protection activation requires at minimum: explicit client authorization design, scoped credential/permission evidence, deterministic execution-boundary tests, rollback rehearsal, verification probes, audit immutability/tamper evidence, incident-response procedure, failure-mode analysis, external-effect reconciliation and targeted real-environment validation.

Assessment/probe behavior requires proof that probes are safe, bounded, authenticated, tenant-scoped and do not create harmful side effects.

## Deferred or unresolved items

- Exact managed-protection service catalog and supported control types.
- Exact client authorization/grant UX and legal language.
- Probe-tier details, verification methodology and rollback mechanics.
- Human review/approval operating model.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0019 | Sentinel native-product substance absorbed; stale topology removed. |
| ADR-0024 | Assessment/evidence/organization-isolation foundations carried forward, subordinated to managed-protection direction. |
| ADR-0037 | Managed protection carried forward conditionally with strict authorization/evidence gates. |

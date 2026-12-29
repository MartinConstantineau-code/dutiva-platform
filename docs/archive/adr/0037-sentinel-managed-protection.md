# ADR-0037: Sentinel as an authorized security control plane [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0054](../../adr/0054-sentinel.md).
**Date:** 2026-12-08
**Deciders:** Martin Constantineau (founder)
**Applies to:** Sentinel's app, product core, backend and client execution integrations.
**Builds on:** [ADR-0024](0024-sentinel-native.md), [ADR-0034](0034-assistant-autonomy.md), [ADR-0031](0031-per-product-cores.md), [ADR-0002](0002-identity-and-cross-domain-memory.md).

## Decision

Sentinel shall grow from posture assessment into an opt-in, vendor-neutral security control plane that installs, configures, enforces, maintains and verifies protections for clients. Authorized external changes and bounded automated remediation are supported product capabilities, not permanent non-goals. This supersedes ADR-0024's blanket no-remediation rule for the managed protection path; the existing read-only probe path remains unchanged. No capability is represented as implemented until its release evidence exists.

Prefer proven OS-native, open-source and commercial security technologies; justify proprietary security engines separately. The platform may execute client-approved changes and narrowly preauthorized policy actions through deterministic domain code. Vigil can prepare and submit typed proposals through the same authorization path; neither model output nor generic assistant autonomy is execution authority. ADR-0034's existing action ceilings and verdict restrictions remain intact; any expansion of Vigil's own autonomous action kinds follows its amendment process. The deterministic enforcement service is separately authorized by the client, not an assistant-permission bypass.

## Roadmap

| Stage | Scope |
| --- | --- |
| 1. Assess | Verified inventory, read-only posture checks, evidence and coverage. |
| 2. Plan | Typed recommendations, prerequisites, change previews, supported targets and recovery plans. |
| 3. Deploy | Client-approved installation and configuration: host firewalls first, disk encryption after recovery readiness, then endpoint protection and patching. |
| 4. Maintain | Desired state, drift correction, staged updates, VPN/DNS controls, certificates, backups and endpoint protection. |
| 5. Enforce | Explicitly preauthorized bounded remediation and containment, then network/cloud hardening, identity/MFA, data protection, secrets and workload controls. |
| 6. Extend | Authorized endpoints, servers, networks, cloud, databases and mobile; evidence for compliance and optional managed services. |

Stages are dependency-ordered, not dates. Vendor selection, platform coverage, agent packaging and managed-service commitments remain open. Mobile/web apps are management surfaces; privileged execution uses supported native agents or delegated provider integrations.

## Execution architecture

- Separate read-only assessment and privileged execution. Preserve probe verification, private-address restrictions, rate limits and audit requirements. A managed device uses a separate authenticated enrollment and execution channel, never the probe gate as a write path.
- Require explicit tenant-owner or delegated administrator grants for identified assets, action kinds, policy versions, bounds, expiry and revocation; ownership proof alone does not grant management. Enforce tenant and target scope in server and executor, independently of UI or model. No offline stale grants, cross-tenant credentials or arbitrary shell tools.
- Use typed, versioned adapters, minimum privileges, short-lived scoped credentials, signed packages and commands, authenticated device identities, freshness and replay protection. Maintain product isolation and server-side authority.
- Separate plan, authorization, execution and verification. Bind approval to the exact target, operation, parameters and policy version. Revalidate immediately before execution; use idempotency, concurrency controls, explicit outcomes and reconciliation for ambiguous or partial changes.
- Provide dry runs where supported, staged rollout, maintenance windows, health checks, kill switch and customer-controlled recovery. Preserve management connectivity when changing firewall rules; require verified recovery-key availability before encryption. Do not log secrets or falsely promise rollback for irreversible changes. High-impact actions require explicit approval and tested recovery; narrowly scoped reversible actions may run under a recorded standing grant.
- Log requests, refusals, grants, revocation, actor, target, policy, result and verification in tenant-scoped tamper-resistant audit evidence. No finding resolves until its independent check passes. Report unsupported, failed, partial and unknown states honestly.
- Support customer offboarding, export, agent removal and revocation; preserve customer access to encrypted data and recovery materials. Collect only necessary telemetry. Maintain bilingual accessible management UX and clear control status.

## Engineering and release gates

Start with inert capability schemas, threat model, enrollment/grant design, simulator and policy/refusal tests. Then build a minimal firewall adapter against isolated lab machines; add encryption only after recovery and interruption drills. Expand adapter by adapter. Each release requires supported-platform compatibility, negative tenant/role/target/replay/revocation tests, signed supply chain, dry-run/approval tests, fault injection and recovery evidence, independent verification, audit and offboarding tests. Record operational readiness and customer-facing limitations before enabling production. No live client changes are authorized by this ADR alone: actual client grants are mandatory.

## Consequences

Sentinel is designed to protect as well as observe. Current implementations remain read-only outside Sentinel until the new execution path is built and verified; this is implementation status, not a product prohibition. Existing finding and probe invariants stay binding. No security guarantee, implied 24/7 SOC, or unverified deployment claim.

# Sentinel managed protection: engineering foundation

Governing decision: [ADR-0037](../adr/0037-sentinel-managed-protection.md).

## This tranche

The Sentinel-only Rust module `sentinel_management` defines an inert
capability catalogue, immutable target/plan identities and a hypothetical
enrollment, grant and exact-plan approval matcher. It deliberately returns
a planning-contract match, never an execution authorization. It has no
credentials, network, persistence, host calls or binding/UI entry points.
All capabilities are planned; all currently require individual approval
until operation-specific standing-grant rules are implemented and tested.

## Threat model and next gates

| Risk | Required production control | Evidence still needed |
| --- | --- | --- |
| Cross-tenant or replacement-device targeting | Server-bound tenant/asset/enrollment identity; independent executor verification | Two-tenant and re-enrollment integration tests |
| Forged or stale grants | Fresh membership and delegated-role check, server-issued scoped grant, revocation and expiry | RLS and concurrent revoke/dispatch tests |
| Approval rebinding or replay | Canonical immutable payload digest, signature, atomic single-use consumption and idempotent command ledger | Concurrent consumption, replay and mutation tests |
| Compromised executor or supply chain | Signed packages and commands, restricted operation schema, isolated privilege and secure enrollment | Signature, rotation and compromised-agent drills |
| Firewall lockout | Preflight management path, staged change and local recovery | Isolated lab connectivity and failure tests |
| Encryption data loss | Customer-controlled verified recovery material, power and recovery readiness | Lab reboot, interruption and recovery drills |
| False success | Independent check, explicit partial/unknown outcomes and immutable audit evidence | Fault injection, drift and offboarding tests |

The simulator does not implement or prove those server/executor controls.
Never turn its result into a command. No blanket prohibition on managed
security execution is introduced by this development boundary.

## Dependency order

1. Inert catalogue and planning matcher (this tranche).
2. Backend enrollment, role-scoped grants, revocation, one-use authorization
   and audit, with adversarial integration tests. Use Sentinel's own backend.
3. Signed command envelope and executor simulator, then isolated native agent
   and provider-adapter lab.
4. Host firewall adapter with connectivity-preserving staging and recovery.
5. Encryption adapter after demonstrated recovery drills.
6. Desired state, drift and bounded standing-grant enforcement.
7. Additional endpoint, cloud, network, backup and identity adapters.

No production release or client deployment is claimed. Backend write access,
test infrastructure and platform choices must be established before live
execution work.

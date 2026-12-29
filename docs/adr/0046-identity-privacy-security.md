# ADR-0046 — Identity, privacy, security, cryptography and device trust

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** ADR-0002, ADR-0032, ADR-0035, ADR-0039, plus security/privacy portions of product records and v0.4 SEC decisions.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

The approved direction is to keep private information and permissions separate between products. Use an account only when the product needs one; prefer device-based use or pairing otherwise. A person may explicitly carry a copy of eligible content, but this does not connect the products or give the receiving assistant permission to read it. Personnel and Carrières are two apps inside the documented HR product/account boundary ([ADR-0051, section 5](0051-hr-careers.md#5-careers-is-the-candidate-facing-app-inside-the-hr-product-boundary)); this does not give employers access to private candidate records. Public model files may also be shared under [ADR-0047](0047-ai-speech-autonomy.md), not private information. The detailed decision defines exceptions and safeguards. This is approved policy, not proof that every part is built.

The binding requirements follow. For current implementation, return to [Understanding Dutiva](../README.md).

## Decision

### 1. Product isolation is mandatory

Dutiva products remain independently usable and isolated. Private data, credentials, sessions, keychains, vault namespaces, telemetry identifiers and authorization boundaries are not merged. Backend machinery and implementation patterns may be shared; private product state is not.

### 2. Carried-memory crossing remains narrow

Memory or personal content crosses products only as a member-carried copy through an explicit OS/share-sheet-style flow: one item at a time, shown in full, confirmed by the member and kept locally in the receiving product. The carried copy has no automatic assistant consent, no hidden provenance bridge and no live synchronization back to the source. Unconfirmed drafts and device-only memories have no share action. Dutiva Web/HR never receives a carried item, and Wellness is never joined with it.

### 3. Accountless and pairing first

Products prefer accountless or device/pairing operation where it satisfies the actual need. A conventional account is introduced only when a concrete cloud-backed or organization-backed capability requires it. There is no default central cross-product identity.

### 4. Need-based identity provider selection

Custom identity is excluded. For concrete product needs, choose among managed sign-in, Ory or Keycloak based on fit:

- managed sign-in may be selected where low operational burden and suitable export/session/passkey/region/pricing evidence justify it;
- Ory is the leading self-hosted candidate for first-party product accounts, with Hydra/login/consent added only when standards-based delegated authorization is actually required;
- Keycloak is reserved primarily for organization, federation or enterprise-SSO needs because of its operational weight.

No provider becomes a universal Dutiva identity layer by default. Each product/provider pilot must verify passkeys/MFA, session revocation, export/delete, region/subprocessors, realistic cost and product isolation before adoption.

### 5. Shared-sign-in safeguards survive even though the standing target is retired

ADR-0035 is retired as a standing shared-sign-in target. If a future concrete identity capability ever links products or convenience modes, it must preserve pairwise identifiers, avoid stable cross-product subjects where possible, minimize what the provider knows, prohibit product-data consolidation and make erasure/withdrawal explicit.

### 6. Standards-based authentication and device trust

Browser, native, passkey and device/pairing authentication use appropriate standards-based mechanisms. Device registration, pairing credentials and sync cursors are not authorization by themselves. Sensitive server actions require explicit authorization checks independent of transport possession.

### 7. Browser vault hardening is conditional

Where browser/authenticator support permits, passkey PRF may wrap browser vault keys so encrypted vaults cannot be opened without the passkey. Support must be detected honestly. Unsupported browsers must not overclaim. Passkey loss can mean loss of unsynced local-only data unless an explicit recovery material exists; wording must make that consequence clear.

### 8. Authorization is server-enforced

Authorization is enforced server-side and, for sensitive PostgreSQL-backed shared state, reinforced by database row-level protection. Rules remain simple, auditable and product-scoped. Client checks may improve experience but never establish authority.

### 9. Cryptography is proven and migration is hybrid

Current cryptography uses proven standard mechanisms. Post-quantum migration uses hybrid constructions — classical plus post-quantum together — never solo substitution. Exact implementations require validation evidence. Key lifecycle controls include generation, storage, rotation, revocation, recovery, erasure and device transfer.

### 10. Privacy minimization and telemetry

Telemetry is minimized, product-scoped and opt-in where client-generated. It must not use identifiers stable across products. Metadata, logs, analytics, crash reporting and support tooling require explicit privacy review. Privacy/localness copy must never overclaim what the implementation proves.

### 11. Threat evidence is product-specific

Products must maintain evidence for relevant threats: malicious endpoints, withheld updates, metadata inference, replay/fork/rollback, device theft, restore coercion, secret leakage, passkey loss, provider compromise, malicious organization members, assistant misuse and unsafe recovery flows. Evidence is executable, dated and proportional to risk.

## Boundaries and non-goals

- No central cross-product identity or data graph.
- No custom cryptographic primitives or custom identity system.
- No universal identity provider mandate.
- No weakening of product isolation for convenience or cost.
- No claim of passkey/browser protection where platform support does not exist.
- No solo post-quantum substitution.

## Evidence and activation gates

- Each account/provider pilot must complete the SEC-02 product-specific evidence checklist before adoption.
- Browser vault hardening requires real-browser support/fallback/loss evidence.
- Cryptographic migration requires exact test vectors, interoperability checks and rollback/rotation evidence.
- Product threat models require executable validation proportionate to risk, not static assertion.

## Deferred or unresolved items

- No identity provider is preselected for a product until concrete need exists.
- Key recovery and transfer details remain product-specific within this boundary.
- Browser capability matrix and fallback wording require evidence.
- Central sign-in remains retired unless a future explicit decision reopens it.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0002 | Strict product isolation and memory-crossing rules carried forward. |
| ADR-0032 | Conditional passkey/PRF browser hardening carried forward. |
| ADR-0035 | Standing shared-sign-in target rejected/retired; privacy safeguards preserved. |
| ADR-0039 | Hybrid post-quantum direction carried forward substantially intact. |

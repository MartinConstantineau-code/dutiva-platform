# Personal AI reuse review — 2026-12-08

**Disposition:** selective reuse only; no independent Personal AI product, workspace, or runtime is imported. This is a source-level triage and engineering handoff, not an accepted ADR or a claim that any candidate has shipped.

Source: `martin.constantineau/personal-ai` main at `1f674a764e4035d6bf451ab644f37612db67f687`.
Target baseline: `martin.constantineau/dutiva-platform` main at `abf0875b796c7d50b2aba9176b659cfc2adaf5cd`.

## Decision rule

Reuse a capability only when it fills a demonstrated Dutiva gap, fits an existing owning module and product scope, has a concrete product consumer, and costs less to maintain than an independent implementation. Prefer adapting narrowly scoped algorithms and regression tests over copying crates, schemas, services or generated code. Do not add a runtime dependency on Personal AI. Repository consolidation is not authorization to consolidate member data or deployed security boundaries.

## Candidate disposition

| Source | Decision and target |
| --- | --- |
| `crates/pai-workflows/src/lib.rs` | **Highest-value design candidate:** ordered steps, explicit tool allowlist, persisted progress and resume. Extend the existing product proposal mechanism in `core/dutiva-core/src/agent.rs` only for a concrete workflow; HR already has grouped actions in `hr_agent.rs`. Do not import its separate runner or database. |
| `crates/pai-tasks/src/lib.rs` | **Conditional:** durable scheduling, atomic lease acquisition and crash recovery patterns for product-owned jobs. The existing local SQLite claim and eventual last-writer-wins sync do not provide cross-device exclusive execution; a crash after a side effect can replay it. Require authoritative claims, fencing and idempotent effects before adopting. |
| `crates/pai-broker/src/lib.rs` | **Conditional:** capability and resource-fit checks for future authorized inference selection. Current broker accepts any supplied peer as a trusted device and returns a generic remote placeholder. Retain only deterministic selection ideas; no peer execution, discovery, RPC, automatic fallback or provider-policy changes without an authorized design. Existing `model_api.rs` and `dutiva_device_ai` own model access. |
| `crates/pai-documents/src/lib.rs` | **Conditional:** preserve page/section provenance in retrieval where a current product actually needs citations. Existing `doc_text.rs` reads PDF/DOCX/XLSX and Library's `shelf.rs` already reads EPUB chapters. Do not introduce another parser stack, document database or generic RAG service. Keep bounded extraction, product-specific consent and untrusted-source handling. |
| `crates/pai-models/src/lib.rs` | **Conditional, low priority:** offline import of verified public model packs if a real distribution need arises. Existing ADR-0030 store pins public model files and hashes. Do not adopt arbitrary manifests, filename-based trust or unrestricted removable-media discovery. No shared private data. |
| `crates/pai-audit/src/lib.rs` | **Test patterns only:** recursive secret redaction is useful as defense in depth, but key-substring matching does not protect secrets in free text or unknown fields. Keep existing product audit and disclosure rules; use allowlisted structured fields and synthetic leak tests. |
| `pai-agent`, `pai-tools`, `pai-permissions`, `pai-memory`, `pai-storage`, `pai-identity`, `pai-inference` | **Do not import:** overlapping platform foundations and incompatible policy/identity/storage models. Keep Dutiva's existing core, consent, limits, and product-local authority. |
| `pai-sync`, `pai-mesh`, `pai-share`, `pai-apps`, `pai-ffi`, `pai-config`, `pai-core` | **Do not import:** independent app/device/account ecosystem, sharing, relay, migration and guest execution do not fit existing product boundaries. |
| `pai-voice`, `pai-vision`, `pai-media`, `pai-notify`, `pai-oauth`, `connectors/email`, `connectors/gitlab` | **Defer:** no demonstrated unmet product requirement in this review. Reuse narrow provider/connector patterns only for an explicitly scoped consumer; no generic host tool, broad credential store or new media service. |
| CLI, Flutter desktop, standalone app packages, release scripts, examples, lockfile, legacy ADRs and CI | **Exclude:** no second product shell or build system. Retain source history in the source repository, not in the platform tree. |

## Engineering acceptance for any later extraction

1. Map the change to the owning product, current code and accepted ADRs: [native platform](../archive/adr/0001-native-platform.md), [identity and memory](../archive/adr/0002-identity-and-cross-domain-memory.md), [AI pattern](../archive/adr/0018-one-ai-pattern.md), [shared models](../archive/adr/0030-shared-model-store.md), [per-product cores](../archive/adr/0031-per-product-cores.md) and [assistant autonomy](../archive/adr/0034-assistant-autonomy.md). Sentinel's deterministic managed-protection authorization remains separate under [ADR-0037](../archive/adr/0037-sentinel-managed-protection.md).
2. Preserve product/tenant scope, action ceilings, revocation, consent, server verdict authority, crisis routing and binding parity. A workflow or scheduled execution must re-check authorization at each step and on resume. Stop at the first refusal; never replay a completed external effect merely because a checkpoint was lost.
3. For durable execution, test competing claims, stale leases, crash before/after effects, retries, cancellation, expiry, revoked permission, partial completion, product isolation and audit redaction. Use synthetic fixtures; no real member records or credentials.
4. For inference or document reuse, test denied routes, unavailable providers, hash mismatch, oversized/malformed input, untrusted instructions, provenance and consent. Keep portable feature composition, dependencies, and product-specific restrictions.
5. If source code is actually reused, preserve applicable MIT copyright/license notice and provenance; verify dependencies and run the owning repository gates. No copied code or runtime activation is accepted just because this review exists.

## Outcome

No production code, source repository data, deployment settings or product authority changed in this review. A repository-tree inventory and targeted source reads identified candidate capabilities but did not establish a missing, production-ready component safe to import wholesale. No build or runtime tests were run. A future extraction should be small and justified by a concrete use case, not a requirement to migrate everything. Keep the source repository intact until any required extraction is independently accepted and verified.

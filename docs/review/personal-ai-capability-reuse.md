# Personal AI: selective capability reuse review

Date: 2026-12-08
Status: initial source-based review; no runtime migration or new ADR authority.
Source: martin.constantineau/personal-ai @ 1f674a764e4035d6bf451ab644f37612db67f687
Target baseline: martin.constantineau/dutiva-platform @ abf0875b796c7d50b2aba9176b659cfc2adaf5cd

## Boundary

Personal AI remains an independent product, workspace, release and data plane. The founder's direction is to include only durable, necessary capabilities in Dutiva, not import Personal AI as a product or a second runtime. Reuse concepts, small implementation units and regression cases only when a concrete Dutiva gap is demonstrated. Repository consolidation of Dutiva product backends does not imply consolidation with Personal AI.

Dutiva remains authoritative for its product-owned facades, data scope, server write and verdict authority, assistant action ceilings, consent, portability and shared model store (ADR-0001, 0002, 0018, 0030, 0031, 0034, 0037). This record does not authorize new execution, provider access, identity linking or cross-product data flow.

## Capability disposition

| Personal AI capability / evidence | Dutiva disposition |
| --- | --- |
| pai-core, pai-config, pai-storage, pai-identity, pai-memory, pai-sync, pai-ffi | Retain Dutiva implementations; do not import PAI types, migrations, shared-vault keys, identity, FFI or database. Review isolated regression cases only for a proven gap. |
| pai-agent, pai-permissions, pai-tools | Dutiva agent.rs already enforces per-product settings, ceilings, proposals and organization limits. Do not install a second policy engine or general-purpose tool registry. Consider bounded loops, schema validation and cancellation as patterns for a specific approved use case; no generic filesystem, shell, email-send or remote execution authority. |
| pai-models (ModelPackIndex, ModelManager, scan/adopt, hardware fit) | Candidate: inspect safe removable-media import and device-fit checks, if an approved product needs them. Dutiva model_store.dart already verifies pinned hashes and content addresses under ADR-0030; preserve its pins, revisions, sharing, signature guard and deletion semantics. No automatic adoption by filename, unpinned artifacts, arbitrary catalog or competing store. |
| pai-documents (Extractor, Section, SearchHit, PDF/EPUB/DOCX tests) | Candidate: compare page-level provenance, section-aware retrieval and parser regression cases. Dutiva shelf.rs already reads PDF, office and EPUB text and doc_text handles DOCX; do not duplicate parsers or introduce PAI DocumentStore/Embedder. Use existing product-local indexing and consent. Confirm an actual citation/structure gap before changes. |
| pai-tasks (claim_task, finish_task, claim_and_run), pai-workflows (step validation, saved cursor, narrowed tool set), pai-notify | Candidate: durable claims, bounded workflow validation and safe recovery, only for a named product operation. Existing agent proposal queue and background-look rules govern; resume must reauthorize, use idempotency keys and never repeat an irreversible side effect. Notifications remain product-local and opt-in. Do not port the scheduler, workflow database, template executor or notification service wholesale. |
| pai-audit (redact, AuditLog) | Candidate: compare recursive secret-redaction regression cases with Dutiva's existing logs. Key-name heuristics are insufficient for tokens in strings, errors and nested payloads. Preserve product-local audit retention and avoid recording sensitive input in the first place. No second audit database. |
| pai-inference, pai-voice, pai-vision, pai-media, services/media-gen | Defer unless a product-specific modality gap is established. Existing device AI, speech and model_api.rs are authoritative. Reuse isolated provider contract tests only after endpoint, credential, crisis/context and dependency review. Do not add an inference daemon or hosted media service speculatively. |
| pai-broker, pai-mesh, pai-share, pai-sync pairing/circles/relay/CRDT | Defer: cross-device placement and guest execution require separate threat model, revocation, enrollment and explicit authority. A local-only fit heuristic may be considered separately. No remote workload routing, shared identity, common vault, relay or guest execution import. |
| pai-apps, pai-agent appops, apps/cli, apps/desktop, examples, PAI deployment/build configuration | Keep independent. No PAI app host, PWA catalog, CLI, branding, Flutter shell, bindings, service topology or build tooling in Dutiva. |
| pai-oauth, connectors/email, connectors/gitlab | Defer until a named Dutiva product needs a specific authorized integration. No personal credentials, general send/write tools or account linkage. Use scoped adapters and product server authority. |

## Priority for follow-up verification

1. Library: compare existing extraction results with page/section citation fixtures; improve the existing path only if missing and useful.
2. Shared model store: compare offline import, digest mismatch and device-fit cases against current supported platforms and pinned-model policy.
3. Product-owned job reliability: identify a concrete duplicate-execution or interrupted-workflow failure before proposing a small claims/idempotency helper.
4. Audit and input validation: identify missing negative tests in current product pathways; add regression tests rather than replace existing security services.

These are investigation priorities, not approval to add modules or dependencies. No candidate has yet passed the extraction gate.

## Extraction gate

Each candidate must document an existing or approved product consumer, a reproducible gap in the current Dutiva code, why adapting the existing implementation is preferable to a second implementation, a minimal dependency/feature footprint (including WASM and modest-device builds), and product-local data flow. Add positive and negative tests, including cancellation/revocation, malformed input, authorization and failure recovery as applicable. Keep adapters generated and wiki consistent when their surfaces change. Run relevant targeted tests, build/parity checks and CI before merge; no unverified shipping claims. Do not broaden ADR permissions by importing permissive behavior from Personal AI.

For source copying, verify file-level provenance and applicable licenses first: Personal AI's root LICENSE says MIT, while its Cargo.toml declares Apache-2.0. Resolve the discrepancy for any copied code and preserve required notices; Dutiva's proprietary license is not a substitute for upstream attribution. Review dependency licenses and avoid copying machine-local configuration or credentials.

## Evidence and limits

The initial comparison examined both repository trees, PAI architecture/workspace, implementation entry points for model management, documents, permissions, tools, audit, tasks, workflows, sync crypto and placement; Dutiva workspace, AGENTS, ADR-0030/0031/0034, agent.rs, model_api.rs, model_store.dart, shelf.rs, HR DOCX export, Cargo features and repository licenses. It is not a line-by-line security audit or test run. No PAI code, user data, credentials or dependencies were imported; no runtime changes are proposed in this review. Keep Personal AI intact while candidates are individually verified.

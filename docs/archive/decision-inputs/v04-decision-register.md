# Dutiva v0.4 decision register

Status: complete. This register records the founder's decision-by-decision answers to the v0.4 working hypothesis. It is not an ADR and does not modify implementation authority.

Outcome: 44 decisions completed — 43 approved/resolved, 1 change. BE-03 was resolved on 2026-12-29 as Go-default with justified multi-language exceptions after evidence. SEC-02 was resolved on 2026-12-29 as a need-based posture: accountless first, with the provider chosen per concrete product need. The one change from the v0.4 working hypothesis is DEV-01: GitHub canonical with GitLab mirror.

| Decision | Answer | Date | Notes |
|---|---|---|---|
| Meta | Use v0.4 as working hypothesis | 2026-12-28 | Decision-by-decision review selected. |
| FE-01 | Approve | 2026-12-28 | Use one shared app foundation, adding device-specific pieces only when truly needed. |
| FE-02 | Approve | 2026-12-28 | Use one shared design system across Dutiva products, adapted appropriately to each device. |
| FE-03 | Approve | 2026-12-28 | Clearly explain exact work/sync states instead of a simple online/offline indicator. |
| FE-04 | Approve | 2026-12-28 | Require bilingual English/French support and accessibility from the start. |
| FE-05 | Approve | 2026-12-28 | Keep separate product apps sharing a common foundation rather than one large super-app. |
| BE-01 | Approve | 2026-12-28 | Keep important product rules in one shared core/rulebook rather than rewriting them separately in each app or service. |
| BE-02 | Approve | 2026-12-28 | Use a few small, well-organized services rather than scattered hosted functions or many microservices. |
| BE-03 | Resolved | 2026-12-29 | Use Go as the default for new small control-plane services, with justified multi-language exceptions: Rust for the portable core/exact protocol-critical reuse and TypeScript for existing/transitional backends where migration is unjustified. |
| BE-04 | Approve | 2026-12-28 | Share backend machinery/templates/operations patterns, not private product data or authorization boundaries. |
| BE-05 | Approve | 2026-12-28 | Devices own local drafts; servers issue final verdicts for shared or exact outcomes. |
| BE-06 | Approve | 2026-12-28 | Require durable, receipted background work and protection against duplicate external effects. |
| DB-01 | Approve | 2026-12-28 | Use encrypted SQLite as the canonical local home for structured personal records. |
| DB-02 | Approve | 2026-12-28 | Use PostgreSQL only where server-side shared or exact state truly requires it. |
| DB-03 | Approve | 2026-12-28 | Prefer portable/user-controllable PostgreSQL hosting; managed services only as documented exceptions. |
| DB-04 | Approve | 2026-12-28 | Classify data by content ownership, ordering authority and verdict authority rather than broad local/cloud labels. |
| DB-05 | Approve | 2026-12-28 | Use encrypted-or-nothing server synchronization by default, with plaintext only as a justified exception. |
| DB-06 | Approve | 2026-12-28 | Use durable exact-operation synchronization with operation receipts and atomic server acknowledgements. |
| DB-07 | Approve | 2026-12-28 | Use one encrypted object/chunk layer for large files and backups while keeping live sync separate; ordinary OS backups are optional extra protection. |
| API-01 | Approve | 2026-12-28 | Use purposeful typed commands/sync operations, with REST/OpenAPI where suitable. |
| API-02 | Approve | 2026-12-28 | Require machine-checkable contracts for stable interfaces and protocol specifications/test examples for synchronization. |
| API-03 | Approve | 2026-12-28 | Require exact retry and concurrency protection so retries cannot duplicate effects or silently overwrite concurrent changes. |
| API-04 | Approve | 2026-12-28 | Use compatible interface evolution and standardized safe error responses. |
| API-05 | Approve | 2026-12-28 | Use durable job/file/webhook boundaries by default; realtime only as optional change-hint layer or bounded response stream when justified. |
| SEC-01 | Approve | 2026-12-28 | Product-isolated and accountless/pairing identity remain first-class; central sign-in is optional and privacy-preserving. |
| SEC-02 | Resolved | 2026-12-29 | Use a need-based posture: accountless/pairing first; choose managed sign-in, Keycloak or Ory per concrete cloud-backed account product need; avoid custom identity and central cross-product identity. |
| SEC-03 | Approve | 2026-12-28 | Use appropriate standards-based browser, native, passkey and device/pairing authentication mechanisms. |
| SEC-04 | Approve | 2026-12-28 | Use simple server-enforced permission rules plus database row-level protection for sensitive shared state. |
| SEC-05 | Approve | 2026-12-28 | Use proven encryption now while preparing careful hybrid post-quantum migration and full key lifecycle controls. |
| SEC-06 | Approve | 2026-12-28 | Require strict privacy minimization plus product-specific security threat evidence. |
| RT-01 | Approve | 2026-12-28 | Choose runtime ownership per capability: local/member-controlled where possible, Dutiva-hosted only when genuinely needed. |
| RT-02 | Approve | 2026-12-28 | Use simple operations now with scale-conscious design and objective triggers before adding complex infrastructure. |
| RT-03 | Approve | 2026-12-28 | Use one durable PostgreSQL-backed job model for scheduled/background work instead of scattered cron-triggered functions. |
| RT-04 | Approve | 2026-12-28 | Use privacy-preserving, product-scoped, high-signal operational observability. |
| RT-05 | Approve | 2026-12-28 | Use product-specific evidence-based cost, recovery and service-level targets rather than universal promises. |
| DEV-01 | Change | 2026-12-28 | Use GitHub as the canonical source and GitLab as the mirror. |
| DEV-02 | Approve | 2026-12-28 | Use conservative scoped CI gates with automatic escalation to broader/full validation for shared or unclear risk. |
| DEV-03 | Approve | 2026-12-28 | Use immutable releases plus automated evidence about what was built and deployed. |
| DEV-04 | Approve | 2026-12-28 | Use controlled production promotion and safe staged database migrations. |
| DEV-05 | Approve | 2026-12-28 | Keep architecture decisions, how-it-works documentation and validation evidence clearly separated. |
| QA-01 | Approve | 2026-12-28 | Use automation/simulation by default, real engine automation where possible, and targeted physical-device evidence for high-risk capabilities. |
| QA-02 | Approve | 2026-12-28 | Require automated adversarial protocol tests for synchronization and exact-retry behavior before broad endpoint support expands. |
| QA-03 | Approve | 2026-12-28 | Use automated bilingual/accessibility/design/adaptive experience gates with targeted device review when justified. |
| QA-04 | Approve | 2026-12-28 | Use deterministic core/server enforcement plus pinned models, golden evaluations, canary comparison and rollback for AI changes. |
| QA-05 | Approve | 2026-12-28 | Use risk-tiered, executable, dated evidence sized for solo sustainability rather than broad manual compliance checklists. |

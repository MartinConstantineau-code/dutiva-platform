# ADR-0043 — Platform architecture, client/core boundaries and public web surface

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** ADR-0001, ADR-0008, ADR-0031, ADR-0025, ADR-0027, and shared platform portions of ADR-0019.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

Dutiva is a family of separate apps built on shared foundations. Apps on different devices should follow the same product rules, but their actual capabilities must be verified. Public pages and product information remain isolated where required.

The binding decision follows. See the [product and platform guides](../README.md) for current behavior and limitations.

## Decision

### 1. Shared foundation, independently distributed products

Dutiva products are separate applications, not one super-app. They share a portable Rust core, bindings, design/localization foundations and validation patterns. Shared source never means shared product data, shared private containers or merged authorization boundaries.

### 2. Rust core owns portable rules

`dutiva-core` owns nontrivial product rules, storage behavior, synchronization logic, memory rules, assistant constraints, fixed-precision money rules and domain invariants. UI clients render, collect input and transport operations; they do not reimplement product rules. The core remains portable and must not depend on UI toolkits, platform SDKs or binding generators.

### 3. Thin Flutter/native clients

Flutter is the default shared client technology. Thin native/platform pieces are allowed where Flutter cannot provide a required capability, but they remain adapters over the same core. Every client is adaptive across phone, tablet, laptop/desktop and browser form factors, while feeling native to the device it runs on.

### 4. Web apps are same-code product apps

A product's web app is the same Flutter/core application compiled for the browser, not a separate product rewrite. Browser parity is an aspiration constrained by evidence, never a blanket claim. OPFS/IndexedDB/WebCrypto/passkeys/push/share/speech support, Safari behavior, storage eviction, streaming and offline behavior require a per-product capability matrix, automated real-browser evidence and honest fallback wording. A browser fallback must not silently weaken encryption, authentication, data durability or user control; if it does, the feature is unavailable or clearly degraded rather than implied to be equivalent.

### 5. Per-product core surfaces

Each product builds only its own umbrella core feature surface, facade and generated binding surface. Product-specific modules do not leak into unrelated product release builds. Preview/testing surfaces stay out of release builds unless explicitly approved for a testing build.

### 6. Public web presence is privacy-preserving

The marketing/public site is bilingual, static where practical, generated from shared design/language sources, and avoids analytics, cookies, third-party resources and unnecessary JavaScript. Public pages remain fast, indexable and accessible. Forms or interactive public surfaces post only to the owning product boundary, never to a shared cross-product backend. Public claims follow canonical-facts discipline: implementation-backed facts win over aspirational copy, hedges are not upgraded into stronger claims, and load-bearing claims need a maintained source of truth plus checks where practical.

### 7. Product web origins remain isolated

Each product web app uses its own browser origin/subdomain so service workers, browser storage, vault namespaces and sessions do not mix across products. Redirects may exist for legacy addresses, but they must not weaken origin isolation.

### 8. Deployment topology is operationally re-evaluated

The existing one-Vercel-project topology is current implementation history, not a permanent target requirement. Separate origins and unified public presentation remain valuable, but deployment coupling, rollback coupling, cost, portability and managed-platform dependence must be explicitly re-evaluated before the consolidated target is adopted. Any future topology must preserve immutable revision-pinned deploys, product-scoped rollback where practical, rollback evidence, secret/trust-boundary separation and product isolation. A deployment convenience must not become a cross-product failure or release-coupling boundary without explicit approval.

### 9. Source-control direction

The approved direction is GitHub canonical and GitLab mirror. Until the migration is deliberately executed and verified, current operational source-control truth does not change merely because this record states the direction. Migration requires exact branch/tag synchronization, CI trust-boundary migration, secret protection, cutover/rollback evidence and documentation updates.

### 10. Single maintained repository

Founder direction, 2026-12-29: `dutiva-platform` is the sole maintained repository. Treat other Dutiva repositories as retired and unavailable, not as current sources of code, public claims or build inputs. This does not itself retire a public endpoint, erase data, authorize a production cutover or prove replacement parity. Rebuild or explicitly retire missing public functions in this repository, with the existing isolation, authorization, language and release gates. Preserve dated historical evidence. See [web cutover work](../wiki/Roadmap.md#known-gaps).

## Boundaries and non-goals

- No merger of product databases, credentials, vaults, sessions or authorization boundaries.
- No rewrite of existing products merely to match the target diagram.
- No claim that browser parity means identical security or capability across all browsers.
- No permanent commitment to one hosting provider without cost/portability review.
- No expansion of Firebase/Supabase/managed-backend dependence in transitional apps.

## Evidence and activation gates

- Browser storage/security claims require automated real-browser evidence across the supported browser matrix, including storage eviction, private-mode/clear-data behavior, passkey capability and product-vault isolation; targeted physical-device review is required for high-risk capabilities.
- Web app offline behavior requires explicit per-product evidence, defined unsupported cases and user-visible degradation wording in both languages.
- Browser release claims must distinguish supported, degraded, unsupported and untested states; untested means unclaimed.
- Deployment topology changes require immutable deploy evidence, product-scoped rollback rehearsal, secret/trust-boundary review and portability/cost comparison.
- GitHub-canonical migration requires its own cutover/rollback plan before any repository operation.

## Deferred or unresolved items

- Final hosting/deployment topology after Vercel coupling review.
- Detailed GitHub canonical migration plan.
- Exact browser capability matrix per product.
- Product-specific public surfaces that remain transitional or React-backed must be represented as current implementation truth, not target truth.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0001 | Platform/core/client foundation carried forward, with backend/storage/inference overlap distributed to ADR-0045 and ADR-0047. |
| ADR-0008 | Same-code web-app direction carried forward with explicit browser limits/evidence. |
| ADR-0031 | Per-product core surface carried forward substantially intact. |
| ADR-0025 | Public-web privacy/static/shared-design principles carried forward; stale topology removed. |
| ADR-0027 | Origin/subdomain isolation carried forward; one-Vercel coupling explicitly re-evaluated. |
| ADR-0019 | Shared native-platform premise absorbed; product-specific substance moved to product records. |

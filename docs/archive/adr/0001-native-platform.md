# ADR-0001: Native-first Dutiva platform — shared Rust core, Flutter clients, and governed inference [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0043](../../adr/0043-platform-public-surface.md), [ADR-0044](../../adr/0044-experience-accessibility.md), [ADR-0045](../../adr/0045-local-first-storage-backend.md), [ADR-0047](../../adr/0047-ai-speech-autonomy.md).
**Date:** 2026-11-08
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva product and device client.
**History:** [Original rationale and amendments](../../validation/0001-platform-decision-history.md).
**Validation:** [Native-platform spike](../../validation/0001-native-platform-spike.md).
This consolidation does not resolve outstanding policy questions.

## Context

Dutiva's eight independently distributed bilingual products share a
Flutter and Rust platform: Wellness, Invest, HR, Careers, Library,
Press, Ops and Sentinel. Product data and authority remain isolated.
The current assistant names and domain rules belong in each product's
ADR, not in the foundational platform contract.

## Direction

Native-first, shared source, capability-adaptive interfaces, local-first
responsiveness and member-controlled memory. One canonical production
web app at each product's `/app`, and governed on-device,
in-service/self-hosted and external inference. Legacy shells are
transitional, not competing product implementations.

## Forces at play

Maintainability for a small team; efficient starts, memory, binaries,
scrolling and battery use; sensitive-data isolation and consent; server
authority over verdicts; native functionality, accessibility, bilingual
accuracy, applicable disclosures and account deletion.

## Decision

### 1. Clients: Flutter

Use one shared Flutter source base for independently distributed
products. The platform repository is the canonical frontend source.
The shared design system and localization package govern semantic
tokens, equal light/dark themes, bilingual messages and hedge strength.
Meet WCAG 2.2 AA, screen-reader and keyboard access, scalable text,
accessible touch targets and reduced motion.

Native capabilities use platform channels/plugins; where Flutter lacks
device support, use thin native clients over the same Rust core.
[ADR-0017](0017-one-shared-look.md) governs shared visual architecture.
[ADR-0008](0008-web-apps.md) governs the web app and
[ADR-0027](0027-one-project-app-subdomains.md) its canonical origin
and deployment. Public pages remain fast and indexable; no legacy
route duplicates member functionality.

### 2. Core: Rust (`dutiva-core`)

Rust owns portable state, storage, domain rules, memory, synchronization
and shared assistant rules. Thin adapters expose the product's own
facade to Flutter and native clients; shared source does not mean a
shared product binary or data container.
[ADR-0031](0031-per-product-cores.md) governs product-specific features,
facades and binding generation. The portable core does not depend on
platform SDKs, UI frameworks or binding generators. Use fixed-precision
money and shared conversion rules.

- **Storage:** SQLCipher-encrypted SQLite and native platform secure
  key storage. Browser storage follows ADR-0008; the proposed
  passkey-bound wrapping in [ADR-0032](0032-web-vault-key-on-the-passkey.md)
  is not a production-wide guarantee.
- **Synchronization:** offline-first writes, durable outbox, idempotent
  operations, tombstones and server-authoritative verdicts. Generic
  member-owned rows are ordered by the server's atomic admission order,
  never by a device clock; each operation carries a durable idempotence
  identity and the server assigns its timestamp/revision
  ([generic replication](../../specs/generic-replication.md)). Memory has a
  recorded distinct implementation contract: field-level patches in server
  arrival order, final tombstones and separate confirmation/consent
  operations
  ([memory specification](../../specs/memory-record.md)). This records
  the existing divergence, not a new conflict-resolution decision;
  reconcile the scope and consent-revocation guarantees before altering
  either contract. No client writes a server-owned verdict.
- **Local inference:** capability-appropriate retrieval, embeddings,
  ambient work, conversation and reasoning. Shared selection and
  product-specific context/action boundaries follow
  [ADR-0018](0018-one-ai-pattern.md).

### 3. Backend: Supabase

An isolated product-owned Supabase project is the default boundary.
ADR-0026 records the existing HR/Careers project/account exception;
no further consolidation is authorized. Owner- and tenant-scoped RLS,
server authorization, migration-compatible synchronization, row-level
consent and product-owned edge functions/evals remain required.

The server owns authoritative verdicts; clients read dated results and
draft changes offline. Push carries wake signals or fixed text, not
record content. Product accounts, vaults and service credentials remain
isolated. [ADR-0002](0002-identity-and-cross-domain-memory.md) governs
explicit member-carried copies; [ADR-0035](0035-sign-in-and-consolidation.md)
is a proposal, not authorization to federate or consolidate.
[ADR-0030](0030-shared-model-store.md) permits only pinned public model
assets and minimal manifest sharing, not private data or credentials.

### 4. Memory layer

A typed record carries product domain, kind, source, provenance,
storage scope, assistant consent, confirmation, expiry and review.
Local retrieval vectors stay on the device. The
[memory record specification](../../specs/memory-record.md) owns exact
fields, invariants and the existing sync contract.

1. **Confirmation:** model proposals remain drafts until confirmed.
   The recorded Press exception in
   [ADR-0034](0034-assistant-autonomy.md) requires explicit reconciliation;
   this decision does not generalize or revoke it.
2. **Isolation:** explicit member-carried copies only, subject to
   ADR-0002; no shared identity or server-side correlation graph.
3. **Member control:** visible, traceable, editable and deletable.
   Delete erases content in the affected store and propagates a
   minimal final tombstone; offline peers receive it on sync.
4. **Relevance:** review and expiry exclude stale records from context.
5. **Consent:** row-level eligibility is enforced before retrieval
   and context assembly.

Server-accessible memories are encrypted at rest and RLS-protected,
not end-to-end encrypted. External inference receives only necessary,
consented context. Device-only memories remain local unless explicitly
shared for a specific turn, without server retention of that memory
as specified in the memory contract. Category-level end-to-end
encryption remains possible where server functionality is unnecessary.
Library's separately approved E2EE boundary is not weakened.

### 5. Inference locations and provider governance

On-device, in-service/self-hosted and external inference are authorized.
Dutiva-managed external requests use the product-owned server gateway;
Dutiva credentials never reach clients. In-service inference is not
limited to fallback. The accepted member-owned chat/speech and platform
cloud speech routes in ADR-0018, ADR-0014 and ADR-0003 are recorded
exceptions pending founder reconciliation; neither extend nor revoke
them through this consolidation.

- **Provider independence:** configurable OpenAI-compatible external
  routes, aggregators or direct vendor contracts behind the gateway;
  no required application rebuild for a provider switch.
- **Privacy:** Dutiva-managed external providers must guarantee zero
  retention and no training on member data, with tested route-specific
  enforcement of applicable privacy settings. Noncompliant providers
  are ineligible.
- **Routing:** prefer capability-appropriate local processing;
  memory embeddings and ambient work remain local. Public knowledge
  indexing and the Canadian-managed inference proposal in ADR-0005
  require separate reconciliation. ADR-0018 records hosted AI off
  until explicitly reenabled; architectural authorization is not
  operational activation.
- **Consent:** enforce member-specific consent on the server, disclose
  relevant providers in notices/store disclosures before changes,
  and complete applicable privacy-impact and legal review. Canadian
  residency alone does not settle the proposed consent exemption.
- **Cost and transparency:** eval-justified tiers, prompt budgets,
  per-member/global spend controls, explicit retry/degraded states,
  content-free cost/token telemetry, and visible provider and location.
- **Promotion:** applicable evaluations must pass before any model or
  provider change is promoted. Crisis and domain-specific boundaries
  remain binding; no inference route can grant new action authority.

Detailed provider fields, OpenRouter privacy flags and route guard
names remain recorded in the
[historical record](../../validation/0001-platform-decision-history.md);
they are implementation identifiers, not separate architecture.

### 6. Device reach

| Platform | Client | Requirement |
|---|---|---|
| Android / iOS | Flutter | Phones and tablets |
| Linux / Windows | Flutter | Desktop |
| Web | Flutter / Wasm | Canonical /app |
| Googlebook OS / ChromeOS | Flutter Android | arm64-v8a, x86_64; adaptive windows; keyboard/mouse/trackpad |
| watchOS | SwiftUI / UniFFI | Glances, quick capture, complications |
| Wear OS | Compose / UniFFI | Tiles, quick capture |
| visionOS | SwiftUI + RealityKit / UniFFI | Windows first; volumes/spaces where appropriate |
| Android XR | Compose / UniFFI | Spatial interfaces |
| Meta Quest | Compose or native panel / UniFFI | Evaluate before implementation |
| Future devices | Flutter or native adapters | Same core |

This is device architecture, not a claim of shipping on every platform.
macOS was identified as a possible Flutter target, not a committed
release target in this ADR. Select Cargo features by product and device
capability; watches carry needed storage, sync and memory. Companion
sync uses paired-phone transport or direct backend where required,
with the same core protocol. Generate consistent design tokens and
localization for Dart, Swift and Kotlin; adapt interaction to hardware
without duplicating domain rules. All clients reside in this repository.

## Options considered

### UI and client

#### Option A: Flutter + Rust core (chosen)

Shared UI and portable core across the chosen platforms; more initial
bridge/toolchain work, less repeated product implementation.

#### Option B: Kotlin Multiplatform + Compose Multiplatform

Not selected: evaluated desktop runtime, web maturity and team
maintenance trade-offs against the chosen shared Rust core.

#### Option C: Fully native per platform (SwiftUI, Jetpack Compose, GTK4)

Not selected as the default because independent UIs increase
maintenance; still appropriate for thin clients where necessary.

#### Option D: Keep the React apps, wrap with Capacitor / Tauri

Not selected: the founder approved a native-first redesign rather than
retaining webview-based member implementations.

### Core language

Rust selected over pure Dart for a portable, long-lived storage, sync,
encryption and domain foundation. The original comparison is preserved
in the [decision history](../../validation/0001-platform-decision-history.md).

### Inference deployment options

Aggregator or direct vendor behind the gateway; in-service/self-hosted;
on-device. All three execution locations are authorized under section 5,
subject to their distinct privacy, reliability, capability and evaluation
constraints. No specific provider is activated by this ADR.

## Trade-off analysis

Shared source reduces duplication but introduces bridge and release
engineering costs. Local reads/drafts improve resilience without
moving authoritative verdicts off the server. Server-accessible memory
enables authorized assistant context but requires explicit privacy
boundaries. External aggregation can reduce integration costs while
adding processors and consent obligations. Device models reduce
network dependence but have capability and quality constraints.

## Consequences

Product-specific builds, shared domain services and independently
distributed apps. Verify changes across affected product bindings,
Rust tests, Flutter widget/golden tests, platform integration, server
checks and model evaluations. Release engineering must support signed
builds, store review, staged rollout and migration-safe sync; iOS
requires an appropriate Apple build environment. Keep the recorded
performance and accessibility requirements, not blanket claims of
universal compatibility or store approval.

## Open questions

1. Which external providers meet the privacy and evaluation requirements?
2. Complete Quebec Law 25 privacy-impact and legal review of cloud
   inference and any cross-border processing; settle ADR-0005's proposed
   consent exemption and corpus-embedding scope.
3. Reconcile direct member-owned and platform speech routes with the
   external gateway direction.
4. Resolve the HR/Careers shared account/backend boundary.
5. Reconcile memory confirmation and irreversible actions with ADR-0034.
6. Determine the authoritative scope of generic versus memory
   replication, including consent withdrawal under stale queued writes.
7. Revisit device capabilities, additional E2EE categories and new
   native framework targets when justified by evidence.

## Validation evidence

[Native-platform spike](../../validation/0001-native-platform-spike.md)
retains the implementation findings, benchmarks and outstanding proof.
[Original rationale and amendments](../../validation/0001-platform-decision-history.md)
retains earlier comparisons, fields and configuration details.

## Outstanding work

Complete recorded OS/device, live sync, push, hardware and provider
verification; legal/privacy review and updated provider disclosures
before activation; retire legacy member routes. Resolve the open
questions explicitly rather than treating implementation as approval.

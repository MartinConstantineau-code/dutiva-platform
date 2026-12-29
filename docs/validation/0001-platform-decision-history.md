# Historical decision record: ADR-0001

Preserved from the [round 3 baseline](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/4e1712f3100c9c5b3196462fc0167bf7f845920d/docs/adr/0001-native-platform.md). The current [ADR-0001](../archive/adr/0001-native-platform.md) governs; this record preserves original rationale, schema sketches, identifiers and comparisons. Relative ADR links are adjusted for this directory.

# ADR-0001: Native-first Dutiva platform — shared Rust core, Flutter clients, and governed inference

**Status:** Accepted (2026-12-06, confirmed by the founder)
**Date:** 2026-11-08
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Wellness, Invest, HR, Careers, Library, Press, Ops,
Sentinel, every later Dutiva product and every device client.
**Amended:** 2026-11-08 — device reach added. 2026-12-06 — accepted;
`/app` confirmed as canonical; eight-product context corrected;
architectural decisions separated from validation evidence.
**Audit reconciliation (draft):** clarifies authorized inference locations and
cross-references accepted exceptions; unresolved policy questions remain open.

## Context

Dutiva's eight standalone bilingual (en/fr) products and assistants:
Wellness (Mira), Invest (Tally), HR (Ellis), Careers (Claire), Library
(Alma), Press (Paige), Ops (Helm) and Sentinel (Vigil).

`/app` is the canonical production surface: one shared Flutter codebase
over a shared Rust core, powering independently distributed standalone
products across web, Android, iOS, Linux, Windows and future devices.
Legacy shells are transitional, not product implementations or sources of
truth.

The default backend boundary is an isolated Supabase project and a
product-owned server AI gateway. ADR-0026 records the existing HR/Careers
shared-backend exception; its continued scope needs reconciliation with the
standalone-product direction. Dutiva-managed external providers must meet
the retention, training and consent requirements in section 5. Operational
availability is distinct from architectural authorization (ADR-0018).

## Direction

1. **Cross-platform first.** One shared Flutter codebase (`/app`) powers
   independently distributed standalone products across web, Android, iOS,
   Linux, Windows and future devices. Full client redesign and rebuild
   accepted.
2. **Performance by design.** Fast cold starts, low memory usage, small
   binaries, smooth scrolling on mid-range Android and battery efficiency.
3. **Memory as the product.** Retain relevant personal information over
   time and act on the member's behalf through domain-specific apps.
4. **Governed inference.** Authorize on-device, in-service/self-hosted
   and external inference. Dutiva-managed external calls pass through the
   product-owned server gateway; provider independence avoids single-vendor
   dependency.

## Forces at play

- **Maintainability.** One developer supported by AI agents; minimize
  duplication and maintenance overhead.
- **Privacy.** Sensitive data remains isolated by product (PIPEDA; Quebec
  Law 25).
- **Server authority.** Owner-scoped RLS, row-level consent, server-owned
  verdicts. Models propose; code decides.
- **Store compliance.** Native functionality, applicable health, financial
  and AI disclosures, and in-app account deletion.

## Decision

```
/app — Flutter (Dart)
  One shared codebase, eight independently distributed standalone products
  Wellness · Invest · HR · Careers
  Library · Press · Ops · Sentinel

  Web · Android · iOS · Linux · Windows
  Future devices through the shared core

  dutiva_design — tokens, typography, components
  dutiva_l10n   — en/fr
       │
       │ flutter_rust_bridge
       ▼
dutiva-core — Rust
  One library across all products and platforms

  store  — encrypted on-device SQLite, migrations, typed queries
  memory — provenance, scope, consent, expiry, retrieval
  sync   — offline-first replication, tombstones, conflicts
  ai     — on-device embeddings, small models, context assembly
  domain — shared client/server rules
       │
       │ HTTPS (PostgREST, edge functions, realtime)
       ▼
Supabase — isolated product projects (ADR-0026 exception)
  PostgreSQL · RLS · Deno/TypeScript
  Verdicts · AI gateway · APNs/FCM · Accounts
       │
       │ OpenAI-compatible API
       ▼
Server-side inference
  In-service / self-hosted models, or external providers
  Database-configured external provider chains
  External providers: zero retention · no training on member data
```

### 1. Clients: Flutter

One shared Flutter codebase (`/app`) powers independently distributed
standalone products across web, Android, iOS, Linux and Windows. This
repository is the sole frontend source of truth.

`dutiva_design` defines semantic tokens, typography, components and equal
light/dark themes.

Accessibility requires WCAG 2.2 AA, screen reader support, keyboard
navigation, scalable text, accessible touch targets and reduced motion.

`dutiva_l10n` uses `{ en, fr }` Dart `Msg` pairs, without code generation.
ARB exports are optional. Preserve factual accuracy and never strengthen
hedged claims.

Native capabilities use platform channels or established plugins:
on-device speech (iOS Speech, Android SpeechRecognizer, local Linux
models), APNs/FCM push, secure key storage (Keychain/Keystore/libsecret)
and biometric app lock.

Web builds run at `/app` on each product host. Public pages remain fast
and indexable. Legacy routes must not duplicate member functionality.

### 2. Core: Rust (`dutiva-core`)

One shared Rust library owns application state and domain logic across all
products and platforms. Flutter uses `flutter_rust_bridge`; native
Swift/Kotlin clients use UniFFI. [ADR-0031](../archive/adr/0031-per-product-cores.md)
keeps one crate while slicing features and facades so each product
distribution builds only its own surface.

- **Store** — SQLCipher-encrypted SQLite; native keys reside in platform
  secure storage. Browser vault key storage is governed by
  [ADR-0008](../archive/adr/0008-web-apps.md); passkey-bound wrapping is proposed in
  [ADR-0032](../archive/adr/0032-web-vault-key-on-the-passkey.md), not a general production
  guarantee.
- **Memory** — typed records, provenance, consent, lifecycle and retrieval
  (section 4).
- **Sync** — offline-first, per-product Supabase replication, tombstones
  and row-level last-writer-wins using device timestamps; server wins
  ties. Clients cannot write server-owned verdicts.
- **On-device AI** — embeddings and capability-appropriate local models
  for retrieval, ambient tasks, conversation and reasoning, subject to
  the shared assistant pattern ([ADR-0018](../archive/adr/0018-one-ai-pattern.md)).
- **Domain rules** — one implementation of shared client/server logic,
  including fixed-precision money and FX calculations.

### 3. Backend: Supabase

One Supabase project per product is the default boundary. ADR-0026,
decision 2, records the existing HR/Careers shared project and accounts;
it is not authorization to consolidate any other products. Retain existing
migrations, RLS, consent columns, edge functions and eval harnesses.

- **Push** — APNs/FCM; wake signals and fixed text only, never record
  content.
- **Sync** — change-feed reads, batched upserts, RLS enforcement and
  server-side conflict resolution for server-owned rows.
- **Verdicts** — server-generated only. Offline clients read and draft;
  verdicts arrive on sync.

Product identities, databases and memory vaults are isolated, subject to
ADR-0026's recorded HR/Careers backend and account exception. Cross-product
memory requires explicit member-carried copies
([ADR-0002](../archive/adr/0002-identity-and-cross-domain-memory.md)). The proposed unified
sign-in in [ADR-0035](../archive/adr/0035-sign-in-and-consolidation.md) does not supersede
ADR-0002. Public model files alone may be shared under
[ADR-0030](../archive/adr/0030-shared-model-store.md); accounts, credentials and member
records must not enter that store.

### 4. Memory layer

Every memory is a typed record.

| Field         | Meaning                                      |
| ------------- | -------------------------------------------- |
| `domain`      | Product vault                                |
| `kind`        | Fact, preference, goal, pattern, event, etc. |
| `source`      | Record author                                |
| `provenance`  | Originating records or conversation turns    |
| `scope`       | `device_only` or `synced`                    |
| `consent`     | Assistant access authorization               |
| `confirmed_at` | Member confirmation timestamp                |
| `expires_at`  | Expiration timestamp                         |
| `review_at`   | Review timestamp                             |
| `embedding`   | On-device retrieval vector                   |

Rules:

1. **Confirmation.** Models propose; members confirm. Unconfirmed
   memories remain drafts.
2. **Isolation.** Product-specific vaults. Cross-product transfers
   require explicit member-carried copies
   ([ADR-0002](../archive/adr/0002-identity-and-cross-domain-memory.md)).
3. **Member control.** Memories are visible, traceable, editable and
   deletable. Deletion erases content immediately, with tombstones
   propagating across devices and servers.
4. **Relevance.** Review dates govern retrieval; stale memories decay out
   of retrieval before deletion.
5. **Consent.** Row-level consent is enforced during context assembly.

**Encryption boundary.** Server-accessible memories are encrypted at
rest, protected by RLS and not end-to-end encrypted. Cloud inference
receives only necessary, consented context per turn. `device_only`
memories remain local unless explicitly shared for a specific turn.
Category-level end-to-end encryption remains possible where server-side
functionality is unnecessary.

### 5. Inference locations and provider governance

Inference may execute on the device, within a Dutiva-controlled service
(including self-hosted models), or through an external provider. External
inference operated by Dutiva must pass through each product's server-side
AI gateway. Dutiva's provider credentials must never be distributed to
clients, and clients must not call Dutiva-managed external vendors directly.

ADR-0018 and ADR-0014 also record accepted member-owned model and speech
provider configurations, including member-supplied keys. These are distinct
from Dutiva-managed routes. Reconciliation of their direct external calls,
and ADR-0003's platform cloud speech route, with the founder's external
inference gateway direction is an outstanding policy question; this edit
does not broaden or revoke those existing decisions.

- **Provider independence** — external OpenAI-compatible provider records:
  `endpoint`, `model`, `api_key_env`, `enabled`, `kind`. Switch providers
  through routing configuration, not application code.
- **Privacy** — mandatory zero retention and no training on member data
  for Dutiva-managed external providers.
  Every provider requires tested `routingPrefs` enforcement (OpenRouter:
  `provider.data_collection: "deny"`). Noncompliant providers are
  ineligible.
- **Inference hierarchy** — use capability-appropriate on-device inference;
  in-service/self-hosted inference is authorized, not limited to fallback;
  authorized external inference is subject to gateway, consent and privacy
  controls. Embeddings and ambient processing remain local, enforced by
  `guard_cloud_routes`. Reconciliation of product knowledge-corpus indexing
  under ADR-0005 remains open. ADR-0018 governs the shared assistant choices
  and records the operational cloud-off decision; architectural authorization
  alone does not activate a provider.
- **Consent** — server-enforced `requires_consent` using member-specific
  records. Consent notices and store disclosures must identify the relevant
  external providers and precede provider changes. Residency alone does not
  resolve the outstanding consent-policy reconciliation with ADR-0005.
- **Cost control** — route-specific model tiers, eval-justified
  escalation, prompt budgets, per-member and global spend caps, explicit
  retry-later states, token and cost telemetry without content.
- **Transparency** — responses expose `meta.provider` and `meta.where` in
  the UI.
- **Evaluation** — all model and provider changes require passing
  applicable eval suites before promotion.

### 6. Device reach

Flutter is the default client framework. Where native device support is
insufficient, use platform-specific thin clients over `dutiva-core`. All
clients reside in this repository.

Bindings: one binding-agnostic Rust API, two thin adapters:

- `packages/dutiva_bridge/rust` — `flutter_rust_bridge` for Flutter.
- `bindings/uniffi` — UniFFI for native Swift/Kotlin clients.

| Platform | Client | Requirements |
| --- | --- | --- |
| Android / iOS | Flutter | Phones and tablets |
| Linux / Windows | Flutter | Desktop |
| Web | Flutter / Wasm | `/app` |
| Googlebook OS / ChromeOS | Flutter Android build | `arm64-v8a`, `x86_64`, adaptive layouts, resizable windows, keyboard/mouse/trackpad support; no touchscreen dependency |
| watchOS | SwiftUI / UniFFI | Glances, quick capture, complications |
| Wear OS | Compose for Wear / UniFFI | Tiles, quick capture |
| visionOS | SwiftUI + RealityKit / UniFFI | Windows first; volumes and spaces where appropriate |
| Android XR | Compose for XR / UniFFI | Spatial interfaces |
| Meta Quest | Compose or native panel / UniFFI | Evaluate before implementation |
| Future devices | Flutter or native bindings | Shared core |

Device requirements:

- **Modular builds** — Cargo features (`store`, `sync`, `memory`, `ai`)
  selected by device capability. Watches carry storage, sync and required
  memory functionality. Local inference requires sufficient hardware.
- **Companion sync** — paired-phone synchronization through
  WatchConnectivity or Wear Data Layer; direct backend synchronization
  when necessary. Both use the same core protocol.
- **Design consistency** — one JSON token source generates Dart, Swift
  and Kotlin constants. Shared typography, colours, accessibility
  requirements and en/fr localization.
- **Device-specific interaction** — interfaces adapt to device
  capabilities; state, memory, domain rules and semantics remain in the
  shared core.

## Options considered

### UI and client

#### Option A: Flutter + Rust core (chosen)

| Dimension      | Assessment                                                                        |
| -------------- | --------------------------------------------------------------------------------- |
| Complexity     | High at the start (two client languages, a bridge), then flat as products are added   |
| Cost           | One UI codebase and one core for every product and platform                           |
| Performance    | AOT-compiled UI with its own renderer; hot paths and storage in Rust              |
| Platform reach | Web, Android, iOS, Linux and Windows from one codebase; macOS available if wanted |
| Familiarity    | New: Dart and Rust both have to be learned                                        |

**Pros:** the only mature option where one UI codebase covers iOS,
Android and Linux natively; the core is reusable by every future product,
by the web build (Wasm) and by servers; pixel-consistent design system
across platforms.
**Cons:** two languages plus TypeScript on the server; the bridge adds
build complexity; Flutter widgets mimic, rather than are, platform
controls; Flutter web has a heavy first load (fine for the signed-in
app, wrong for marketing pages).

#### Option B: Kotlin Multiplatform + Compose Multiplatform

| Dimension      | Assessment                                                    |
| -------------- | ------------------------------------------------------------- |
| Complexity     | Medium: one language (Kotlin) for logic and UI                |
| Cost           | One codebase                                                  |
| Performance    | Native on Android; good on iOS; Linux desktop runs on the JVM |
| Platform reach | iOS, Android stable; desktop via JVM; web (Wasm) younger      |
| Familiarity    | New                                                           |

**Pros:** one language end to end; best-in-class Android.
**Cons:** Linux means shipping a JVM app — higher memory and slower
start, against the efficiency requirement; smaller ecosystem for Linux
native integration.

#### Option C: Fully native per platform (SwiftUI, Jetpack Compose, GTK4)

**Pros:** the best platform fit and the smallest binaries.
**Cons:** three UIs per product, multiplied by every app in the
ecosystem — not sustainable for this team size. A shared Rust core would
still be needed, so this costs strictly more than A.

#### Option D: Keep the React apps, wrap with Capacitor / Tauri

**Pros:** fastest to ship; reuses everything.
**Cons:** still a web view — misses the speed and efficiency goal and
the "native first" direction; Apple's minimum-functionality review risk.
Rejected because a client rebuild is accepted.

### Core language

**Rust (chosen)** vs **pure Dart** (with `drift` for SQLite). Pure Dart
is simpler — one client language — and fast enough for screens. Rust
earns its place because the core is meant to outlive the UI: it is
shared by every future product, compiles to Wasm for the web and runs on
servers, and it is the right home for encryption, sync, on-device
embeddings and local models. Moving from Dart to Rust later would mean
rewriting the core while it holds live user data, which is the worst
time to do it.

### Inference deployment options

| Option                                                                        | Verdict                                                                                                                           |
| ----------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| **Aggregator (OpenRouter or a cheaper equivalent) behind the provider chain** | Chosen — price and model competition, one wire, switching is a row change, zero-retention routing per call                        |
| Direct vendor APIs                                                            | Kept possible (same row shape) for a route where a vendor contract is cheaper or required; not the default                        |
| In-service / self-hosted                                                      | Authorized; reliability, deployment cost and applicable evaluation govern routing. A single founder-operated machine is a reliability risk. |
| On-device only                                                                | Preferred where capability and evaluation permit; hardware limits and unavailable capabilities require a defined fallback or degraded state. |

## Trade-off analysis

- **Build cost now vs build cost per product later.** A costs the most to
  set up and the least per added product or platform. Given that the
  ecosystem already spans eight products, A has the lowest total cost.
- **Native feel vs one design system.** Flutter draws its own controls.
  The products already have a strong designed identity (tokens, two
  designed themes), so consistency across platforms is worth more here
  than matching each OS's stock widgets. Platform conventions that
  matter (back gesture, text selection, accessibility, keyboard) are
  covered by the framework and verified per release.
- **Local-first vs "the server writes verdicts".** Local-first makes the
  app fast and usable offline; server verdicts keep one source of truth.
  The split: the client owns drafts, reads and member-entered rows; the
  server owns authoritative verdicts and server-side AI outputs. Local
  assistant outputs follow ADR-0018 and its product-specific restrictions.
  Offline shows the last synced
  verdicts, clearly dated.
- **Privacy vs assistant usefulness.** Full end-to-end encryption would
  blind the server-side assistant and the verdict engine. The decision
  is encryption at rest plus scoping plus device-only items, with the
  boundary written down (section 4) rather than implied.
- **Aggregator price vs control.** An aggregator adds a party between
  the member and the model. That is acceptable only with per-call
  zero-retention routing, a named provider in the consent notice, and
  telemetry that never carries content.

## Consequences

**Easier**

- Adding a product or platform: a new independently distributed product
  surface on the same Flutter codebase, core and design packages.
- Speed: local reads, native rendering, and no network on the critical
  path for most screens.
- Switching models or aggregators: a row change, gated by evals.
- Store approval: native push, voice and app lock are real native value.

**Harder**

- Three languages to maintain (Dart, Rust, TypeScript on the server).
- Release engineering: signing, store review, staged rollouts and
  migration-safe sync across app versions that coexist in the field.
- Testing: Rust unit tests, Dart widget and golden tests, integration
  tests per platform, plus the existing server and eval suites.
- iOS builds need macOS (a Mac or a hosted CI runner).

**To revisit**

- On-device model size and quality once mid-range phones can serve
  conversation-grade models.
- End-to-end encryption for specific memory categories.
- Whether Flutter gains watchOS or visionOS targets; until then those
  devices are native clients over UniFFI (section 6).

## Open questions

1. **Which lower-cost OpenAI-compatible aggregators satisfy the privacy
   bar?** Each candidate must meet section 5 before any route changes.
2. **Data residency.** Aggregators and upstream providers may process
   personal information outside Quebec and Canada. Quebec Law 25 privacy
   impact assessment and legal review must finish before cloud inference
   is enabled for members.
3. **External inference exception scope.** Reconcile member-owned cloud
   credentials (ADR-0014, ADR-0018), platform cloud speech (ADR-0003), and
   the external gateway direction without silently weakening accepted
   decisions.
4. **Product identity boundary.** Resolve whether the recorded HR/Careers
   shared backend (ADR-0026) is retained or superseded.
5. **Memory and autonomy.** Reconcile explicit confirmation (section 4)
   with ADR-0034's narrow Press memory exception and general autonomy rules.

## Validation evidence

Spike results, benchmarks, implementation findings, emulator limits,
resolved defects, test results and outstanding verification requirements
live in
[Validation: ADR-0001 native-platform spike](../validation/0001-native-platform-spike.md).

## Outstanding work

- Complete the unresolved device, operating-system, live-sync, push,
  hardware-performance and provider-rollout verification listed in the
  validation record.
- Complete the Quebec Law 25 privacy impact assessment and legal review
  for cloud inference.
- Update product consent notices and store disclosures to name the
  aggregator before provider activation.
- Retire or narrow legacy public routes without duplicating member
  functionality owned by `/app`.

# ADR-0001: Native-first Dutiva platform — shared Rust core, Flutter clients, aggregator cloud inference

**Status:** Accepted (2026-12-06, confirmed by the founder)
**Date:** 2026-11-08
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Wellness, Dutiva Invest, and every later Dutiva app
and device.
**Amended:** 2026-11-08 — moved to `dutiva-platform`; device reach
(spatial computing, smartwatches, other devices) added as section 6;
Invest replaces Wellness as the first product and the spike. 2026-12-06 —
accepted; action items 5 and 6 updated from the product backends' current
migrations and edge functions; `/app` confirmed as the canonical product
surface, the stale React-portal context rewritten, and the context widened
to the eight apps and assistants already in the platform.

## Context

Wellness (`wellness.dutiva.ca`) and Invest (`invest.dutiva.ca`) are
bilingual (en/fr) product hosts served on Vercel, and the first two of an
eight-app family already in this repository: Wellness, Invest, HR,
Careers, Library, Press, Ops and Sentinel. Their eight assistants are
Mira, Tally, HR's Advisor, Careers' Claire, Library, Press's Paige, Ops's
Helm and Sentinel's Vigil. The signed-in product surface is `/app`:
one cross-platform Flutter application in this repository, running over
the shared Rust core and targeting web, Android, iOS, Linux, Windows and
later device classes. On the product host, the
browser `/app` path serves that app's web build. The legacy web shell
answers public and legacy paths outside `/app`; it is not a parallel
member app, product implementation, or source of truth. Each product has
its own Supabase project (Postgres + RLS + Deno edge functions), carries
an AI companion (Mira, Tally), and routes server-side model calls through
a **provider chain stored as data** (`portal_ai_providers` /
`portal_ai_routes` in Wellness, `ai_model_providers` / `ai_model_routes`
in Invest): ordered rungs, consent-gated cloud rungs, telemetry without
bodies or PII. OpenRouter is staged in both as the cloud rung, disabled,
with `provider.data_collection: "deny"` on every call.

The direction is:

1. **Cross-platform `/app` first.** Each product is one cross-platform
   Flutter application across web, Android, iOS, Linux, Windows and future
   device targets. `/app` is the canonical signed-in surface moving
   forward; public and legacy web routes exist only around it. A full
   redesign and rebuild of the client is accepted.
2. **Speed and efficiency are requirements**, not polish: fast cold
   start, low memory, small binaries, smooth scrolling on mid-range
   Android, good battery behaviour.
3. **These apps are the heart of a larger ecosystem** whose job is to
   hold, over time, the relevant information about one person, and to
   use it on their behalf. Memory is the product, and the apps are how
   people get at it.
4. **Cloud inference goes through an aggregator** — OpenRouter, or a
   cheaper OpenAI-compatible service of the same kind — not a direct
   contract with one model vendor.

Forces at play:

- One developer (plus AI agents) builds and maintains this. Every extra
  codebase is paid for again in every app of the ecosystem.
- The data is health-adjacent (Wellness) and financial (Invest). Mixing
  them by default is a trust and legal risk (PIPEDA; Quebec Law 25).
- The existing server rules work and stay: RLS scopes every row to its
  owner, consent is a column on the row, the server writes verdicts,
  the model proposes and code disposes.
- App Store and Play policy: a wrapped website gets rejected for
  minimum functionality; health, finance and third-party AI each carry
  disclosure duties; account deletion must exist in the app.

## Decision

Build one platform and many thin apps on it:

```
 Apps (the eight products, and later ones) ── Flutter (Dart)
   Web · Android · iOS · Linux · Windows; further devices through the same core
   shared packages: dutiva_design (tokens, components), dutiva_l10n (en/fr)
        │  flutter_rust_bridge
 dutiva-core ── Rust, one library for every app and platform
   store    encrypted SQLite on the device, migrations, typed queries
   memory   items with provenance, scope, consent, expiry; retrieval
   sync     offline-first replication to Supabase, tombstones, conflicts
   ai       on-device rung (embeddings, small models), context assembly
   domain   pure rules shared with the server where both must agree
        │  HTTPS (PostgREST, edge functions, realtime)
 Supabase per product ── Postgres + RLS, edge functions (Deno, TypeScript)
   verdicts, AI gateway (provider chain), push (APNs/FCM), accounts
        │  OpenAI-compatible wire
 Cloud inference ── OpenRouter or an equivalent aggregator, as data rows
```

### 1. Clients: Flutter

Every app is a Flutter app, one cross-platform codebase compiled for
web, Android, iOS, Linux and Windows. UI is rebuilt from scratch against
a shared design-system package that carries
the semantic tokens (light and dark as designed peers), typography and
components. Strings stay `{ en, fr }` pairs in a shared localization
package (amended 2026-11-10: as Dart `Msg` pairs ported from each
product's catalogue, not ARB files, so every French string sits beside
its English for hedge review and nothing is code-generated; an ARB
export for translators can be produced from them later); the "never
upgrade a hedge" rule and both
products' fact sheets keep governing copy.

Native capabilities go through platform channels or established plugins:
on-device speech (iOS Speech, Android SpeechRecognizer, a local model on
Linux), APNs/FCM push, Keychain/Keystore/libsecret for keys, Face ID /
fingerprint app lock.

The **web app** is the Flutter build of the same app, served at `/app` on
the product host. The **marketing and legacy shell** stays outside the
signed-in app: small public pages remain fast and indexable, and they do
not implement member functionality that `/app` owns.

### 2. Core: Rust (`dutiva-core`)

All state that matters lives in one Rust library, called from Dart
through generated bindings (`flutter_rust_bridge`; UniFFI stays an option
if a pure Swift/Kotlin client ever appears). It owns:

- **Store** — SQLite with SQLCipher-class encryption at rest; the key is
  held in the platform secure store, never in app files.
- **Memory engine** — the ecosystem's center (see 4).
- **Sync** — offline-first replication against each product's Supabase:
  row-level replication, tombstones, last-writer-wins per row with the
  writing device's clock (the server wins ties), and server-owned rows
  (verdicts) that the client never writes. Wellness's `deviceSync.ts` +
  `portal_sync_tombstones` is the prior art to port. Amended 2026-12-06:
  row-level, not field-level, conflict resolution; the first port favours
  the proven Wellness shape over a larger sync engine.
- **On-device AI rung** — embeddings and small local models for ambient
  and retrieval work, so the cloud is used for conversation and
  reasoning only.
- **Shared domain rules** — logic the client and server must compute
  identically (Invest's fixed-precision money and FX, for one), so one
  implementation exists, not one in Rust and one in TypeScript that
  drift apart.

### 3. Backend: Supabase stays, one project per product

No backend rebuild. Migrations, RLS, consent columns, edge functions and
eval harnesses carry over. Changes:

- **Push** moves from web push (`sw.js`, VAPID) to APNs/FCM; the
  "push a wake, fixed text, no record content" rule carries over as is.
- **Sync endpoints**: change-feed reads and batched upserts that respect
  RLS, plus server-side conflict rules for server-owned rows.
- **The server writes verdicts.** Offline, the app reads and drafts;
  verdicts arrive on the next sync. The client never recomputes them.

A shared Dutiva identity and cross-product memory are **out of scope for
this record** (see Open questions). Each product keeps its own project
and its own vault.

### 4. Memory layer

Every memory is a typed record, never a loose string:

| Field                      | Meaning                                                                             |
| -------------------------- | ----------------------------------------------------------------------------------- |
| `domain`                   | `wellness`, `invest`, … — which vault it belongs to                                 |
| `kind`                     | fact, preference, goal, pattern, event, …                                           |
| `source`                   | who or what produced it: member-entered, member-confirmed, model-proposed, imported |
| `provenance`               | the rows or turns it came from                                                      |
| `scope`                    | `device_only`, `synced`, `shared_with_assistant`                                    |
| `confirmed_at`             | null until the member confirms a model-proposed memory                              |
| `expires_at` / `review_at` | when it lapses or should be re-asked                                                |
| `embedding`                | on-device vector for retrieval                                                      |

Rules:

1. **Model proposes, member confirms.** A model-proposed memory is a
   draft until confirmed (Invest's `invest_memories` and Wellness's Mira
   memory already lean this way).
2. **Vaults are per domain.** Nothing crosses from Wellness to Invest or
   back. Crossing is a later, explicit, per-item or per-category opt-in.
3. **Visible, editable, deletable.** The member can list every memory,
   see where it came from, correct it, and delete it. Delete means gone
   on every device and on the server (tombstoned, then purged).
4. **Relevance is earned.** Items carry review dates; stale items decay
   out of retrieval before they are deleted.
5. **Consent stays a column on the row**, checked where context is
   assembled, so an assistant cannot read past it.

**Encryption boundary, stated plainly.** Cloud inference needs readable
context, so memories that an assistant may use are **not** end-to-end
encrypted from the server: they are encrypted at rest, scoped by RLS,
and sent per turn only as the minimum needed. Items marked
`device_only` never leave the device unless the member shares a
specific one in a specific turn (the pattern `clientContextAllowed()`
already follows). End-to-end encryption for whole categories is
possible later, at the cost of server-side features for those items.

### 5. Cloud inference: aggregator behind the existing provider chain

Model calls stay server-side, in each product's AI gateway edge function
(`mira-chat`, `invest-ai`), resolving routes from the provider-chain
tables. The native apps never hold a provider key and never call a model
vendor directly.

- **Provider-agnostic wire.** Every provider is an OpenAI-compatible
  row: `endpoint`, `model`, `api_key_env`, `enabled`, `kind`. OpenRouter
  is the first cloud provider. A cheaper aggregator is added as another
  row and promoted by changing routes — a data change, not a code change.
- **Eligibility bar for any aggregator.** A provider is enabled only if
  it can guarantee, on every call, that the upstream does not keep or
  train on prompts (OpenRouter: `provider.data_collection: "deny"`,
  already enforced in `routingPrefs`). Each provider gets its own
  `routingPrefs` entry and a test like
  `routingPrefs.test.ts`. No such guarantee, no row.
- **Rung order per route.** On-device first where the task fits
  (embeddings, ambient summaries, classification), then cloud
  (consent-gated) for conversation and reasoning, with self-hosted
  (`judge.dutiva.ca`) kept as a fallback and for moderation. Embedding
  and ambient routes never go to the cloud (`guard_cloud_routes` today).
- **Consent names the provider.** Cloud rungs stay `requires_consent`,
  resolved server-side from the member's own row. The consent notice and
  the store disclosures name the actual aggregator; changing aggregator
  means updating the notice before the route flips.
- **Cost control** is built in, not bolted on: a model tier per route
  (small model for routine turns, larger only where evals show it is
  needed), the existing prompt budgets (`fitChatPrompt`), per-member and
  global spend caps that fail to a clear "try later" state, and
  telemetry of tokens and cost per route — never bodies.
- **The reply records where it ran** (`meta.provider`, `meta.where`), as
  both products already do, and the app shows it.
- **Evals gate every model or provider change.** The Mira, moderation
  and Tally eval suites run against a candidate route before it is
  promoted.

### 6. Device reach: spatial computing, watches and what comes next

The platform must extend natively to spatial computing (Apple Vision
Pro / visionOS, Android XR, Meta Quest), smartwatches (watchOS, Wear OS)
and device classes not yet known. Flutter does not reach all of them:
it has no watchOS or visionOS target (a Flutter app runs on Vision Pro
only as an iPad app), and Wear OS support is partial. So the rule is:

> **The core is the product; every UI is a thin, replaceable client.**

- **Two binding surfaces over one core.** The `flutter_rust_bridge`
  adapter (built as `packages/dutiva_bridge/rust`, inside the Flutter
  plugin) serves the Flutter apps; `bindings/uniffi`
  (UniFFI) generates Swift and Kotlin for native clients. The core's
  public API is written once, binding-agnostic, and both crates are thin
  adapters over it.
- **Native clients where Flutter cannot go:**

  | Device class | Client | Notes |
  |---|---|---|
  | Android/iOS phone and tablet | Flutter | the main mobile apps |
  | Linux/Windows desktop | Flutter | the main desktop apps |
  | Web | Flutter web/Wasm | `/app` in the browser |
  | Googlebook OS laptops (and Chromebooks) | Flutter, the Android build | Android-based laptop OS on Intel, Qualcomm and MediaTek: ship arm64-v8a and x86_64, touchscreen not required, resizable windows, keyboard / mouse / trackpad first-class, adaptive layouts for large screens |
  | Apple Watch | SwiftUI (watchOS) over UniFFI | glances, quick capture, complications |
  | Wear OS | Jetpack Compose for Wear over UniFFI | tiles, quick capture |
  | Vision Pro | SwiftUI + RealityKit (visionOS) over UniFFI | windows first, volumes and spaces where they earn it |
  | Android XR | Jetpack Compose for XR over UniFFI | same core, same memory |
  | Meta Quest | Android-based; Compose or a native panel app over UniFFI | evaluate when wanted |

- **Cargo features per device class.** `store`, `sync`, `memory` and
  `ai` are features. A watch build carries `store` + `sync` and the
  narrow slice of memory it shows; on-device inference ships only where
  the hardware carries it.
- **Companion-aware sync.** A watch syncs through its paired phone
  (WatchConnectivity, the Wear Data Layer) when it can and directly to
  the backend when it must; both paths run the same core sync protocol,
  so the server sees one kind of client.
- **Device-neutral design tokens.** `dutiva_design` is generated from a
  single token source (JSON) that also emits Swift and Kotlin constants,
  so a watch face and a headset window use the same colours, type scale
  and en/fr strings as the phone.
- **Interaction is per device, meaning is shared.** Each client designs
  for its device (a glance on the wrist, a window in space); what a
  memory, a verdict or a check-in *is* stays in the core.

## Options considered

### UI and client

#### Option A: Flutter + Rust core (chosen)

| Dimension      | Assessment                                                                        |
| -------------- | --------------------------------------------------------------------------------- |
| Complexity     | High at the start (two client languages, a bridge), then flat as apps are added   |
| Cost           | One UI codebase and one core for every app and platform                           |
| Performance    | AOT-compiled UI with its own renderer; hot paths and storage in Rust              |
| Platform reach | Web, Android, iOS, Linux and Windows from one codebase; macOS available if wanted |
| Familiarity    | New: Dart and Rust both have to be learned                                        |

**Pros:** the only mature option where one UI codebase covers iOS,
Android and Linux natively; the core is reusable by every future app,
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
Rejected now that a rebuild is accepted.

### Core language

**Rust (chosen)** vs **pure Dart** (with `drift` for SQLite). Pure Dart
is simpler — one client language — and fast enough for screens. Rust
earns its place because the core is meant to outlive the UI: it is
shared by every future app, compiles to Wasm for the web and runs on
servers, and it is the right home for encryption, sync, on-device
embeddings and local models. Moving from Dart to Rust later would mean
rewriting the core while it holds live user data, which is the worst
time to do it.

### Cloud inference

| Option                                                                        | Verdict                                                                                                                           |
| ----------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| **Aggregator (OpenRouter or a cheaper equivalent) behind the provider chain** | Chosen — price and model competition, one wire, switching is a row change, zero-retention routing per call                        |
| Direct vendor APIs                                                            | Kept possible (same row shape) for a route where a vendor contract is cheaper or required; not the default                        |
| Self-hosted only                                                              | Not viable as the only cloud rung: one machine is a single point of failure for every member. Kept as fallback and for moderation |
| On-device only                                                                | Not enough model quality for conversation on mid-range phones yet; used for embeddings and ambient work                           |

## Trade-off analysis

- **Build cost now vs build cost per app later.** A costs the most to
  set up and the least per added app or platform. Given that the
  ecosystem is meant to grow beyond two apps, A has the lowest total
  cost.
- **Native feel vs one design system.** Flutter draws its own controls.
  The products already have a strong designed identity (tokens, two
  designed themes), so consistency across platforms is worth more here
  than matching each OS's stock widgets. Platform conventions that
  matter (back gesture, text selection, accessibility, keyboard) are
  covered by the framework and verified per release.
- **Local-first vs "the server writes verdicts".** Local-first makes the
  app fast and usable offline; server verdicts keep one source of truth.
  The split: the client owns drafts, reads and member-entered rows; the
  server owns verdicts and AI outputs. Offline shows the last synced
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

- Adding a product or a platform: a new Flutter app on the same core
  and design packages.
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

- Whether a shared Dutiva identity and cross-product memory are wanted
  (ADR-0002).
- On-device model size and quality once mid-range phones can serve
  conversation-grade models.
- End-to-end encryption for specific memory categories.
- ~~Whether Flutter web is good enough for the signed-in web app, or the
  web needs its own thin client over `dutiva-core` (Wasm).~~ Settled by
  [ADR-0008](0008-web-apps.md): the same Flutter app, built for the web,
  over the same core in Wasm.
- Whether Flutter gains watchOS or visionOS targets; until then those
  devices are native clients over UniFFI (section 6).

## Open questions

1. **One Dutiva identity or one per product?** A shared sign-in and a
   cross-domain memory are the natural next step for the ecosystem, and
   the riskiest for privacy. Decide in ADR-0002 before any cross-domain
   feature. (Decided 2026-11-10 in
   [ADR-0002](0002-identity-and-cross-domain-memory.md): one identity per
   product, no server-side link, and memory crosses only as a
   member-carried copy.)
2. **Which cheaper aggregator, if any, besides OpenRouter?** Each
   candidate is checked against the eligibility bar in section 5 first.
3. **Data residency.** Aggregators and their upstreams mostly run
   outside Quebec and Canada. Quebec Law 25 asks for a privacy impact
   assessment before personal information is sent outside Quebec; this
   needs doing (and legal review) before the cloud rung is enabled for
   members.
4. **When the remaining legacy shell shrinks further.** Member-facing
   functionality is no longer a parallel implementation: `/app` is
   the source of truth moving forward, and the legacy shell is limited to
   public and legacy routes until those routes are retired or narrowed.

## Spike results (2026-11-09, in progress)

The Invest cash ledger, end to end, as far as this machine allowed.

**Built and verified**

- `dutiva-core`: fixed-precision money, a SQLCipher store (raw 256-bit
  key; a wrong key does not open it; no plaintext on disk), the ledger
  (server rows and the member's pending entries kept apart), an outbox
  with idempotency keys, and the sync engine against Supabase (GoTrue
  email codes, PostgREST reads with numerics cast to text, `invest-bot`
  writes). 20 unit tests, including a lost response retried without a
  double post, a refused entry kept with its reason without blocking
  the queue, offline stopping the queue in order, a token renewed
  mid-sync, and a different person signing in starting from nothing.
  Clippy pedantic clean. The watch build (`--no-default-features`)
  compiles.
- Server: `record-cash` accepts an `opId`; migration `0026` posts each op
  once per holder. Verified on PostgreSQL 18 (replay, overdraft,
  cross-holder refusal, key scope, guards, no client grant, re-run).
  Applied to the INVEST project on 2026-11-09 (recorded as `0026`) and
  merged to Invest `main` (`d5d0d4e`).
- `dutiva_bridge` (flutter_rust_bridge 2.13 + cargokit) and the Invest
  app: email-code sign-in, an adaptive ledger (one pane on phones, two
  from 840 px), the record form, pending and refused states, sync on
  launch, resume, pull and after each entry, en/fr, both themes.
- **Android native libraries** for arm64-v8a (3.9 MB), armeabi-v7a
  (3.2 MB) and x86_64 (4.2 MB), cross-compiled from a plain Windows shell:
  the core, SQLCipher with libtomcrypt, and rustls. They depend only on
  Android's `libc`, `libm`, `libdl` and `liblog`.
- **Linux release build, end to end:** Flutter UI → bridge → core with
  SQLCipher. First measured with OpenSSL: bundle 36 MB (Flutter engine
  17 MB, Rust core with SQLCipher, OpenSSL and rustls 9.1 MB, Dart code
  5.9 MB); with libtomcrypt in place of OpenSSL, 31 MB and 4.6 MB. It
  launches,
  stores its key in the system keyring and opens the encrypted book.
  WSL timings (software rendering, a fresh keyring) are not
  representative and are not recorded as results.

**Found**

1. **SQLCipher's vendored OpenSSL was the costliest part of the stack, so
   it is gone.** It built from source per target (about 45 minutes per
   Android ABI here) and needed a Unix-style Perl and shell, so on Windows
   it built only from Git Bash, never from Android Studio or Gradle.
   **Decided 2026-11-09: SQLCipher with libtomcrypt.** `core/dutiva-sqlcipher`
   compiles SQLCipher 4.19 and libtomcrypt 1.18.2 (from `sqlcipher-src`)
   into one static library that rusqlite links in place of a system
   `sqlcipher`; pkg-config is switched off repo-wide so a system copy
   can never be picked up. The libtomcrypt configuration mirrors
   `sqlite-wasm-rs`'s SQLCipher build minus its WebAssembly-only parts,
   and keeps the OS random source (`/dev/urandom`, `CryptGenRandom`) with
   no clock fallback, so a failed random source fails the open. A test
   checks `PRAGMA cipher_provider` is `libtomcrypt`. Result: Android
   builds from a plain Windows shell in about 4 minutes per ABI, with no
   Perl, and the libraries are less than half the size. The format is the
   one SQLCipher's WebAssembly build uses, so it also serves the future
   web app.
2. **Windows needs Developer Mode** for any Flutter app with plugins.
3. **Linux needs a keyring with a login collection.** Without one the
   key store waits; the app now says what it is waiting for.
4. `sync` is reserved in Dart; the binding is `sync_()`. Error types
   cross the bridge as a plain enum plus a code, so no second code
   generator (freezed) is needed.

**The second binding surface (2a), 2026-11-10.** The same core, reached
from Kotlin and Swift with no Flutter involved:

- `bindings/uniffi` (UniFFI 0.32.2) exposes the bridge's surface (one
  object, plain records, one error enum) over `dutiva-core` built with
  only `store`, `sync` and `preview`: the watch slice of section 6, with
  no memory engine or on-device AI. The generated Kotlin and Swift are
  committed beside it; the generator is its own host-only crate so its
  CLI never reaches a device build.
- `Core::open_preview` (feature `preview`): an encrypted in-memory book
  seeded with two sample accounts and an always-offline backend. Every
  local rule runs for real. It serves SwiftUI and Compose previews,
  demos, and the binding checks below.
- **Kotlin, run:** 33 JUnit tests on JVM 25 (Gradle 9.9, JNA 5.19)
  against the Linux build of the core: the preview book's rules,
  refusals as typed exceptions (`DutivaException.Overdraft`…), French
  amounts and exact decimals, an encrypted file that refuses a wrong
  key, and 64 entries recorded from 8 threads on one core.
- **Swift, run:** the same 6 checks under Swift Testing with Swift 6.4.2
  on Linux, through the generated Swift and C header as SwiftPM modules.
  An Apple build (watchOS, visionOS) links the same sources against the
  `staticlib`; it needs macOS and was not run here.
- **Wear OS, built:** `apps/invest-wear`, Kotlin with Compose for Wear OS
  1.7 (AGP 9.5, compile SDK 37.2, min SDK 33), opens the preview book and
  shows cash per currency, each account, quick deposits and withdrawals,
  pending entries with cancel, and recent history, in en/fr. Gradle
  builds the core for arm64-v8a (3.8 MB), armeabi-v7a (3.1 MB) and
  x86_64 (4.1 MB) through cargo-ndk; the release APK with all three is
  13.9 MB (R8 on). It has run on a Wear OS 5 emulator (below), but not on
  a physical watch, and it has no sign-in or phone-companion sync: those
  come with the watch product work.
- Found: current androidx releases require compile SDK 37; Java 25
  wants `--enable-native-access` for JNA; on Android, `kotlin.test` needs
  its JUnit 5 adapter named; UniFFI's generated Swift module map names
  Darwin, so the Linux check carries its own.

**On Android, 2026-11-10.** The Flutter app ran on the Android 17
emulator (API 37.2, x86_64, 16 KB memory pages), built on Windows once
Developer Mode was on.

- The x86_64 release APK is 24.8 MB. A cold start to the first screen
  took 3.2 s on a heavily loaded laptop; that is an emulator figure, not
  a phone one.
- **Normal build:** it opens the sign-in screen and creates `invest.db`
  in the app's private files, readable only by the app. The first bytes
  are random, not the `SQLite format 3` header, and neither the database
  nor its write-ahead log holds any plain SQL text. The database key is
  stored wrapped by `flutter_secure_storage`, whose wrapping key comes
  from the Android Keystore; it is never stored raw.
- **Preview build** (`--dart-define=DUTIVA_PREVIEW=true`): it opens the
  sample book. Recording a deposit, the pending state and projected
  balance, and cancelling through the confirm dialog all worked on the
  device.
- **Two bugs** showed up only on the device, and both are now fixed and
  covered by tests:
  - The keyboard covered the record sheet. The sheet read the keyboard
    height from the screen's context instead of its own.
  - The phone's account page still offered Sync in preview.
- **Emulator setup:** this emulator image needed software rendering
  (`-gpu swiftshader_indirect`) and three-button navigation. Gesture
  navigation crashed SurfaceFlinger's region sampling, and `screencap`
  failed the same way, so screenshots were taken from the emulator host
  side. Its UWB service also crash-loops. None of this involves the app.

**Wellness on Android, 2026-12-06.** The same Android 17 emulator image
(API 37, x86_64, Google Play, GMS core 26.11.36) booted and ran the
configured Wellness debug build once three-button navigation was selected
with `cmd overlay enable-exclusive --category
com.android.internal.systemui.navbar.threebutton`. Before that switch the
image's gesture-navigation region sampling repeatedly crashed
SurfaceFlinger and took the package service down with it. The x86_64
split debug APK installed, cold-started in 8.9 s, and drew the member
sign-in screen; debug memory was 386 MB PSS / 490 MB RSS, with the
notification permission still undecided until the reminders switch asks
for it. Firebase client dart-defines were not available, so native
reminders stayed hidden and no live push registration or delivery was
validated. These are emulator figures and a sign-in-surface check, not
physical-phone or push evidence.

The Wear OS 7 signed emulator image did not boot far enough to run the
watch app. It never reached adb in two tries of 10 minutes or more on a
memory-constrained laptop, and again did not reach adb after nine
minutes on 2026-12-06 with about 20 GB free. That is an emulator-image
limit, not evidence against the app: a Wear OS 5 emulator (API 34,
x86_64) booted normally on the same machine, installed the debug APK,
and cold-started the preview in 3.5 s. The app drew the portfolio,
cash and account rows, scrolled without a crash, and measured 88 MB
PSS / 207 MB RSS in the debug build. These are emulator figures, not a
physical watch's.

**Not yet done:** the Wear OS app on a physical watch or the signed
Wear OS 7 emulator image, iOS and the Apple watch and headset builds
(need macOS), a live sync against the Invest project (needs a
signed-in holder), and cold-start and memory on real hardware.

## Action items

1. [x] Create the `dutiva-platform` repo and move this file there as
       ADR-0001 (2026-11-08).
2. [ ] **Spike** (before the product is rebuilt): Invest's Portfolio
       cash ledger end to end — Flutter screen → `dutiva-core` (money as
       fixed-precision decimals) → encrypted SQLite → record a deposit
       offline → sync to the Invest Supabase project — on Android and
       Linux, then iOS on a hosted macOS runner. Measure cold start,
       binary size, memory, and bridge ergonomics; record results here.
2a. [x] Prove the second binding surface (2026-11-10: Kotlin and Swift
       run, Wear OS APK built; see Spike results): the same core call from a
       UniFFI-generated Kotlin test, so native watch and XR clients are
       a known quantity before they are needed.
3. [x] Specify the memory record and its sync rules as a schema +
       migration draft, mapping the existing `invest_memories` and Mira
       memory rows onto it (2026-11-10: `docs/specs/memory-record.md`
       and its drafts in `docs/specs/memory/`. The product backends now
       carry the implementations: Wellness's
       `20261120000000_portal_memory_items` and Invest's
       `0030_invest_memory_vault`. It refines section 4: `source` names
       the author only, `scope` splits from a consent column, and a delete
       erases the content at once and keeps a tombstone).
4. [x] Port the design tokens and the en/fr catalogues into
       `dutiva_design` and `dutiva_l10n` (2026-11-10, for Invest: tokens
       in one JSON source generating Dart and Kotlin; the shared common,
       status, error and vocabulary catalogues; for Wellness, its own
       token file and its shared catalogue, the same day; on 2026-11-11,
       Android and Apple string resources generated from the catalogue
       for native clients, and Swift token output for both products.
       See the wiki's Design system and Internationalization pages).
5. [x] Add APNs/FCM to `portal-notify` alongside web push (2026-11-28:
       Wellness's `portal_device_tokens` migration is applied and
       `portal-notify` carries fixed-text APNs and FCM send paths beside
       web push. Wellness's Android/iOS token registration is implemented
       in the platform; the native channels still need founder-set secrets,
       Android Firebase configuration, iOS signing/provisioning and live
       device verification before a device can receive one).
6. [x] AI gateway: add spend caps and per-route cost telemetry; add a
       `routingPrefs` entry and test for each new aggregator before its
       row exists (implemented in the Wellness and Invest backends:
       priced telemetry, usage/spend ceilings, cloud-off tests, and
       OpenRouter `provider.data_collection: "deny"` routing-pref tests.
       Provider rows remain disabled; live activation, budget values and
       alerting remain rollout verification).
7. [ ] Privacy impact assessment (Law 25) for the cloud rung; update the
       Wellness and Invest consent notices to name the aggregator.
8. [x] Write ADR-0002 (shared identity and cross-domain memory):
       [ADR-0002](0002-identity-and-cross-domain-memory.md), accepted
       2026-11-10.

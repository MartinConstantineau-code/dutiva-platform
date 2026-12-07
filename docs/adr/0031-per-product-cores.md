# ADR-0031: Each app builds only its own product's core

**Status:** Accepted (2026-12-03, the founder's go-ahead). Every product
now has its owned core facade, generated Flutter product surface and UniFFI
product object; the monolithic object surface is retired. Every app's
Flutter web and native bridge build names only its product. The UniFFI
crate also carries one Cargo feature per product; Invest Wear builds
`invest,preview` and compiles a generated Invest-only Kotlin binding, while
the committed Kotlin/Swift sources remain the all-products check surface. The build order is at the end.
**Date:** 2026-11-26
**Deciders:** Martin Constantineau (founder)
**Applies to:** `core/dutiva-core`, `packages/dutiva_bridge/rust`,
`bindings/uniffi`, every Flutter app, the native clients.
**Amends:** [ADR-0001](0001-native-platform.md) (one core for every
device: still one crate, but each app builds its own part of it), and
AGENTS.md's "Two binding surfaces" (the adapters are split per product).
**Builds on:** [ADR-0002](0002-identity-and-cross-domain-memory.md)
(nothing crosses between products), the performance-first rule (build
for modest hardware).

## Current reading

Each independently distributed app builds only its product's owned Rust facade and generated binding surface over shared services. The aggregate bindings are a check surface, not a production application API. Production preview code and stand-ins remain excluded; the recorded Invest Wear preview exception is not a shipping release. Shared data types may use a data-only codec seam; product rules must not acquire cross-domain dependencies. Detailed implementation chronology is preserved in the linked validation record.

The dated text below preserves decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **Every app ships every product.** `dutiva_bridge` depends on
  `dutiva-core` with its default features (about 30: Invest's trades and
  Charter, Wellness's Mira, guide and crisis rules, HR's workspace and PDF
  export, Ops, Press, Sentinel, Careers, Library's shelf) plus `preview`,
  the seeded book. Library's phone binary and its WebAssembly carry
  Invest's order book and HR's document export. The core's features were
  built so a watch could leave things out; no Flutter app uses them.
- **What that costs.** A bigger download and a slower first start in the
  browser (the whole core is compiled to WebAssembly for each app),
  more code reachable in each app than it needs, and a build that grows
  with every product, which works against building for modest hardware.
- **One surface, written three times.** The core has about 987 public
  functions across 74 `impl Core` blocks. The Flutter bridge
  (`api/core.rs`, about 19,000 lines, 781 functions) and the UniFFI
  adapter (`lib.rs`, about 19,000 lines, 773 functions) mirror it by
  hand, and AGENTS.md has every change land in both in the same commit.
  For one maintainer it is the largest standing cost in the repo and the
  likeliest place for the two surfaces to drift.
- **Rules written twice.** Ops, Press and Sentinel's testing builds run
  on stand-in cores written in Dart (`apps/*/lib/local_core.dart`,
  about 3,250 lines together) that repeat rules the Rust modules own
  (roles and their ranks, modules, exact cents). Architecture rule 1
  says apps never reimplement a rule; these will drift from `ops.rs`,
  `press.rs` and `sentinel.rs`. The core already has what they stand in
  for: an always-offline core in memory (`preview`, `offline.rs`).

## Decision

1. **One product feature per app.** `dutiva-core` gains one umbrella
   feature per product (`invest`, `wellness`, `hr`, `careers`, `press`,
   `ops`, `sentinel`, `library`), each turning on only that product's
   existing features. `default` becomes `store` and `sync` only.
2. **The bridge builds per product.** `dutiva_bridge` takes the same
   product features and passes them on. Each app's build names its own
   (cargokit's features for a device, `tool/build_web_core.sh <app>` for
   the browser). The adapter's functions are grouped in one module per
   product (`api/invest.rs`, `api/hr.rs`, ...) behind that product's
   `cfg`, so an app's generated Dart holds only its own surface.
3. **`preview` stays out of release builds.** It is its own bridge
   feature, on in debug and test builds and for the testing builds of a
   product with no backend yet, never in a release build.
4. **Per-product facades in the core.** New domain code goes behind a
   product's own type (`InvestCore`, `HrCore`, ...) over the shared store,
   sync and memory, rather than another `impl Core` block. Existing
   blocks move one product at a time, Library first (the newest and most
   separate), each in its own commit with both adapters regenerated.
5. **Adapters generated where the tools allow.** UniFFI's proc-macros
   export straight from the facades (`#[uniffi::export]`) and
   flutter_rust_bridge reads the facades directly, so a function is
   written once in the core and its two faces are generated. What can't
   be generated (`snapshot.rs`, the browser-only vault) stays hand-written
   in the bridge, as today.
6. **Serverless testing builds are retired.** Ops, Press and Sentinel have
   live backends, so every build names its own backend; a build without it
   is not configured. Their production `local_core.dart` stand-ins are
   deleted rather than replaced by another client-side rule copy. Widget
   tests may keep test-only fakes under `test/`; they never ship.

## Implementation evidence

The dated migration chronology, measurements and transitional states are preserved in [the product-core migration record](../validation/0031-product-core-migration.md). The accepted decisions above and consequences below govern the end state.

## Consequences

- An app's binary and WebAssembly hold its own product's code and the
  shared base. `tool/check_voice_builds.dart` grows a sibling check: no
  other product's module in an app's build.
- A core API change is written once; the adapters are regenerated, not
  edited. The parity rule in `check_docs.dart` checks generated output
  instead of hand-written pairs.
- Product implementation rules run through narrow borrowing contexts. The
  crate-private `Core` methods that remain are shared store, sync, account,
  memory and assistant services or product-context constructors, not a
  behavior surface adapters may call.

## Build order

1. Product features in `dutiva-core` and the bridge; each app names its
   own; `default` shrinks. Measure each app's release size and its
   WebAssembly before and after (record it here).
2. `preview` behind its own bridge feature, off in release builds.
3. Ops, Press and Sentinel require their live backends; the production Dart
   stand-ins deleted.
4. Library's surface into `LibraryCore`, both adapters generated from it.
5. The other products, one at a time.

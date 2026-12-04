# ADR-0031: Each app builds only its own product's core

**Status:** Accepted (2026-12-03, the founder's go-ahead). The feature
foundation is built the same day: one umbrella feature per product in the
core, `default` shrunk to `store,sync`, and both adapters explicitly
naming `all-products` while their surfaces remain monolithic.
The build order is at the end.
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
6. **The stand-in cores go.** Ops, Press and Sentinel's testing builds
   open the real core in memory (decision 3's `preview`, empty: no app
   ships a demo, ADR-0019 decision 5). `local_core.dart` is deleted, and
   the widget tests' fakes extend `CorePort` directly, as Invest's do.

## Implementation notes

2026-12-03 — the first independent-feature checks found couplings the old
all-products build hid: Library's own-server address rule now shares the
small private-host helper rather than the model client; memory's Wellness
journey consent check is compiled only with the journal; and Press is
included in the remote patch surface its ceiling write already used.
`tool/check_product_features.sh` now checks `store,sync`, every product
umbrella, `preview` and `all-products` in isolation, natively and for
wasm32 when that target is installed. The bridge does not
expose product-named features yet: its generated surface still references
every product, so they would not compile.

Baseline for the first vertical split: a release build of Library's current
monolithic bridge WebAssembly from this foundation is 17,937,673 bytes
(17.1 MiB). Wellness's existing build artifact has the same byte count,
as expected while every app compiles the same `all-products,preview`
bridge. No reduction is expected from this foundation alone.

## Consequences

- An app's binary and WebAssembly hold its own product's code and the
  shared base. `tool/check_voice_builds.dart` grows a sibling check: no
  other product's module in an app's build.
- A core API change is written once; the adapters are regenerated, not
  edited. The parity rule in `check_docs.dart` checks generated output
  instead of hand-written pairs.
- Moving 987 functions is weeks of work. Doing it product by product
  keeps the tree releasable after each step.

## Build order

1. Product features in `dutiva-core` and the bridge; each app names its
   own; `default` shrinks. Measure each app's release size and its
   WebAssembly before and after (record it here).
2. `preview` behind its own bridge feature, off in release builds.
3. Ops, Press and Sentinel on the real core in memory; the Dart stand-ins
   deleted.
4. Library's surface into `LibraryCore`, both adapters generated from it.
5. The other products, one at a time.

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

## Implementation notes

2026-12-03 — the first independent-feature checks found couplings the old
all-products build hid: Library's own-server address rule now shares the
small private-host helper rather than the model client; memory's Wellness
journey consent check is compiled only with the journal; and Press is
included in the remote patch surface its ceiling write already used.
`tool/check_product_features.sh` now checks `store,sync`, every product
umbrella, `preview` and `all-products` in isolation, natively and for
wasm32 when that target is installed.

2026-12-03 — the founder chose the typed-stub path for the first vertical
split rather than waiting for generated per-product Dart surfaces. The
bridge now has product-named features. In a product build the generated
surface is unchanged, but methods outside that product compile as typed
stubs: they keep their signatures, return an internal `unsupported_product`
failure (or an empty value for the few infallible methods), and never reach
another product's core. Library was the first slice; the same wiring now
covers every app's web and native bridge. `tool/build_web_core.sh <app>`
builds `--no-default-features --features <product>`; Invest and Wellness
add `preview` in debug builds only, preserving their preview entry points
while keeping it out of release builds. The adapter's conversion helpers
and product-level free functions are grouped behind the same product
features, so a product build compiles only the helpers its real methods
use. The shared device-assistant, own-model, carry and account-export
surface used by Invest and Wellness compiles for both personal products.
`tool/check_product_surface.py` statically proves that every release bridge
call an app makes is real in that app's product build. Android reads the
same per-build cargo flags through cargokit's Gradle plugin; iOS reads them
from each app's shared `cargokit.properties` during its pod build, and
Linux desktop reads them in cargokit's CMake integration. The transitional
`core-everything` feature is removed.

Baseline for the first vertical split: a release build of Library's
monolithic bridge WebAssembly from the feature foundation was 17,937,673
bytes (17.1 MiB), or 5,950,040 bytes gzip. With typed stubs and no
`core-everything`, Library's release WebAssembly is 8,020,249 bytes
(7.6 MiB), 9,917,424 bytes smaller (55.3%; 2,595,013 bytes gzip, 56.4%
smaller). The first typed-stub artifact was copied into a release Flutter
web build and Library booted to its shelf in Chrome with cross-origin
isolation. The final no-`core-everything` artifact is compile-checked for
native and wasm32 and measured here. Library's native Linux release
`libdutiva_bridge.so` was 16,486,624 bytes against a 23,069,152-byte
monolithic baseline in the first typed-stub slice, 6,582,528 bytes smaller
(28.5%) before the helper-removal tranche.

The same monolithic baseline's remaining largest personal apps measure:
Invest's release WebAssembly is 7,304,015 bytes, 10,633,658 smaller
(59.3%; 2,289,646 bytes gzip, 61.5% smaller); Wellness's is 7,278,770
bytes, 10,658,903 smaller (59.4%; 2,295,350 bytes gzip, 61.4% smaller).
Their release builds also leave `preview` out, as decision 3 requires;
debug builds keep it. The remaining product release WebAssembly builds
measure: HR 9,054,663 bytes, 8,883,010 smaller (49.5%; 2,916,417 bytes
gzip, 51.0% smaller); Careers 6,751,316 bytes, 11,186,357 smaller
(62.4%; 2,150,458 bytes gzip, 63.9% smaller); Press 5,966,412 bytes,
11,971,261 smaller (66.7%; 1,772,135 bytes gzip, 70.2% smaller); Ops
6,596,071 bytes, 11,341,602 smaller (63.2%; 1,983,882 bytes gzip, 66.7%
smaller); Sentinel 5,922,901 bytes, 12,014,772 smaller (67.0%; 1,768,866
bytes gzip, 70.3% smaller). Every product build is compile-checked
natively and for wasm32.

2026-12-04 — the founder chose to retire the serverless testing mode rather
than add empty offline product cores. Ops, Press and Sentinel already have
live backends, so their apps now require the backend configuration and
their production stand-ins are removed. The widget-test doubles move under
`test/`; they are not shipped and are not a runtime mode.

2026-12-04 — Library is the first generated per-product Flutter surface.
`api/library.rs` owns a `LibraryCore` object for the shelf, the person's own
storage, the browser vault calls and Library's agent surface. At first it
delegated to the monolithic bridge; no rule moved or changed.
`tool/gen_library_bridge.sh` runs flutter_rust_bridge with only
`crate::api::library` as input, writes `lib/src/rust_library/` and
`rust/src/frb_generated_library.rs`, and canonicalizes the shared data types
to the monolithic generated copy for now so `dutiva_assistant` and
`dutiva_web` keep one Dart type identity while products move one at a time.
`package:dutiva_bridge/library.dart` exposes only Library's methods and data
types. In a product-only Library build the Rust crate compiles this product
glue instead of the monolithic generated glue; every other product still uses
the typed-stub monolith. `dutiva_web` and `dutiva_notice` now take
product-generic vault/background-look callbacks rather than naming the
monolithic core type.

Library's release WebAssembly is now 6,044,052 bytes (2,309,635 gzip): another
1,976,197 bytes smaller than the 8,020,249-byte typed-stub build (24.6%;
11.0% gzip), and 66.3% smaller than the 17,937,673-byte monolithic baseline
(61.2% gzip). Its native Linux release `libdutiva_bridge.so` is 9,638,240
bytes, 41.5% smaller than the 16,486,624-byte typed-stub measurement and
58.2% smaller than the 23,069,152-byte monolithic baseline. The final artifact
booted Library to its shelf in Chrome 156 with cross-origin isolation. At
that point this was still step 4's first tranche, not its completion: the
core's `impl Core` shelf methods had not yet moved into a `dutiva-core`
`LibraryCore` facade, the UniFFI adapter remained monolithic, and the
generated shared Dart data types were not yet canonicalized into a
product-neutral shared surface.

2026-12-04 — Library's shelf and own-storage rules begin moving behind
the core facade. Their implementations now live on a crate-private
borrowing `LibraryCore`; the monolithic `Core` keeps the same public
signatures as compatibility delegations while every caller moves. This
covers the shelf, its media/recompression and collection methods, and the
person's own storage/sync methods. The shared agent implementation stays
on `Core` because it is not Library-only. No public core API or binding
surface changed in this tranche, so neither adapter needed regeneration;
the owned public `LibraryCore`, direct adapter generation and removal of
the compatibility delegations remain ahead.

2026-12-04 — `dutiva_core::LibraryCore` is now an owned public facade. It
holds the shared core and exposes Library's shelf, media, collection,
own-storage/sync, browser-vault and agent methods; internally the shelf
implementation still shares one borrowing migration seam with the
compatibility surface. The Flutter product object now converts this facade
directly rather than the monolithic bridge object, and its generated Dart is
regenerated. UniFFI also has a `LibraryCore` object over the same facade,
except for the browser-only snapshot calls. This is still not the end state:
`Core::open_library` and the shelf/own compatibility delegations remain, the
UniFFI crate still depends on `all-products`, adapter conversion glue is
copied rather than generated straight from the facade, and product-neutral
shared Dart types remain ahead. Library's rebuilt release WebAssembly is
6,043,655 bytes, essentially unchanged from the previous product-surface
measurement.

2026-12-04 — Library's compatibility surface is removed. `LibraryCore::open`
is now the only public core constructor for the shelf; `Core::open_library`
and the public shelf/own delegations are gone, and Library's tests use the
facade directly. Both adapters remove the monolithic shelf/own methods too:
Flutter and UniFFI callers use their `LibraryCore` objects, and the Kotlin
and Swift checks are migrated to them. Library's generated Dart now keeps
only shared assistant/bridge types canonical with the monolithic surface;
shelf records are Library product types. The UniFFI crate still depends on
`all-products`, adapter conversion glue is still copied rather than
generated straight from the facade, the borrowing implementation seam
remains inside `dutiva-core`, and the other products remain ahead.

2026-12-04 — Library's Flutter adapter now uses flutter_rust_bridge's
mirrors for the facade's records. `api/library.rs` re-exports the core's
shelf/own types and its placeholder mirrors compile-check their shape, so
the product methods pass and return the facade's own records instead of
copying them field by field. The duplicate shelf/own adapter records and
conversion helpers are removed from the monolith. Product codegen uses
`--type-64bit-int`: Library's file sizes and offsets are bounded well below
the web integer range (files are capped at 16 GiB), so Dart sees plain `int`
rather than `PlatformInt64`/`BigInt`; the shared browser vault keeper now
compares either representation. Shared assistant records still convert
through the monolith so their Dart type identity stays canonical, while
shelf records are generated directly in Library's `library.dart` and the
temporary `library_types.dart` split is gone. UniFFI's conversion glue and
`all-products` dependency, the borrowing implementation seam and the other
products remain ahead. Library's rebuilt release WebAssembly is
6,033,496 bytes (2,313,844 after gzip), 9,958 bytes below the compatibility
removal measurement.

2026-12-04 — Library's facade records move into `core/dutiva-types`, a
small data-only crate shared by the core and adapters. `dutiva-core` still
re-exports the same public types, so its API shape is unchanged; the Flutter
mirrors now compile-check the shared records through that re-export. UniFFI
uses its remote-record mirrors against the same types, deleting Library's
adapter-local shelf/own records and conversion helpers rather than copying
every field. Because the facade's true integer widths now cross UniFFI,
Kotlin/Swift shelf sizes, offsets and stream times are unsigned (`ULong` /
`UInt64`); the binding checks are updated. The UniFFI crate still depends
on `all-products` and remains monolithic for the other products, the
internal borrowing seam remains inside `dutiva-core`, and the other
products remain ahead.

2026-12-04 — the shared assistant records (`AgentSettings`, `AgentCap`,
`AgentProposal`, `AgentStep` and `AgentRun`) move into `dutiva-types` as
well. `dutiva-core` re-exports them through `dutiva_core::agent`; the
Flutter monolith and Library product surface use compile-checked mirrors
of the same records and UniFFI uses remote mirrors, deleting the agent
field-by-field conversion glue from both adapters. The monolithic Flutter
surface remains the canonical Dart type identity during the product
migration, so shared assistant records do not fork into a second Dart type.
The UniFFI crate still depends on `all-products`, the internal borrowing
seam remains inside `dutiva-core`, and the product facades beyond Library
remain ahead.

2026-12-04 — Library's internal borrowing seam is narrowed. Its
crate-private implementation context no longer dereferences to the whole
monolithic `Core`: it exposes only shared store access, whether the backend
is Library's, and Library's own state. Library's shelf proposal, action and
undo rules now sit on that context rather than on `Core`, so they cannot
accidentally depend on unrelated monolithic methods. The borrowing context
itself remains while shared agent orchestration runs through `Core`; the
UniFFI `all-products` dependency and product facades beyond Library remain
ahead.

2026-12-04 — the local/own-assistant records (`OwnModel`, `ChatLine`,
`AssistantTurn`, `AssistantReply` and `LocalProposal`) move into
`dutiva-types` as well. Their shapes were already identical across the core
and both adapters, so `dutiva-core` re-exports them through
`dutiva_core::assistant`, Flutter uses compile-checked mirrors, UniFFI uses
remote records, and the adapters pass them straight through rather than
copying every field. `AssistantEvent` intentionally stays in the core
because both adapters flatten that enum into their streaming FFI record.
The generated Dart/Kotlin/Swift shapes are unchanged. Invest's rebuilt
release WebAssembly is 7,199,822 bytes (2,265,054 after gzip), 104,193
bytes below the typed-stub measurement; Wellness's is 7,174,472 bytes
(2,270,588 after gzip), 104,298 below. One Wellness-specific memory test is
now gated on `journal`, so Invest-only core tests compile and pass. The
UniFFI `all-products` dependency, the remaining borrowing seam and product
facades beyond Library remain ahead.

2026-12-04 — Library's assistant proposal, apply and undo rules move from
shared `agent.rs` into `shelf.rs`, behind the same crate-private Library
implementation context. The action constants stay re-exported through
`agent.rs` for API compatibility; HR's shared-agent block, the remaining
borrowing seam, UniFFI's `all-products` dependency and product facades
beyond Library remain ahead.

2026-12-04 — HR's assistant sweep moves into `hr_agent.rs`. Its
candidate, apply, can-undo and undo rules no longer live in shared
`agent.rs`; the action constants stay re-exported there for compatibility.
The task lookup the Advisor's undo path needs moves beside HR's tasks in
`hr_compliance.rs`, which also lets `hr_workspace` compile without the
optional shared-agent feature. The remaining borrowing seam, UniFFI's
`all-products` dependency and product facades beyond Library remain ahead.

2026-12-04 — Careers' exact-shape facade records move into
`dutiva-types`: the board filter, facets and posting; the résumé fields;
the agent scan and tool result; and Claire's own-model, thread, message,
reply and device-turn records. `dutiva-core` re-exports them at the same
module paths, Flutter uses compile-checked mirrors and UniFFI remote
records, deleting the matching field-by-field conversion glue from both
adapters. Records that reshape sync state (`CareersProfile`,
`CareersApplication`, agent settings and packages) intentionally remain
adapter conversions. Generated Kotlin/Swift shapes are unchanged apart
from documentation; the generated Dart fields and constructors are
unchanged, while flutter_rust_bridge no longer emits its incidental
`CareersBoardFilter.default_()` convenience constructor for the external
record. Careers' rebuilt release WebAssembly is 6,642,923 bytes
(2,123,040 after gzip), 108,393 below the typed-stub measurement. One
Careers-only test fake is now feature-gated correctly for memory and
check-in methods. UniFFI's `all-products` dependency, the remaining
borrowing seam and product facades beyond Library remain ahead.

2026-12-05 — Press' exact-shape facade records move into `dutiva-types`:
attachments, calendar items and desk counts; Paige's own-model, thread,
message, reply, action and device-turn records; content/link drafts; and
the review-queue, sweep-run and report records. `dutiva-core` re-exports
them at the same module paths, Flutter uses compile-checked mirrors and
UniFFI remote records, deleting the matching field-by-field conversion
glue from both adapters. Records that reshape sync state or hide derived
membership facts intentionally remain adapter conversions. Generated
Kotlin/Swift shapes are unchanged apart from documentation. Generated
Dart fields and constructors are unchanged, while flutter_rust_bridge no
longer emits incidental `default_()` constructors for the external
`PressAttachment`, `PressDraft` and `PressLinkMeta` records; no Press app
call site used them. Press' rebuilt release WebAssembly is
5,854,319 bytes (1,744,579 after gzip), 112,093 below the typed-stub measurement. UniFFI's `all-products` dependency, the
remaining borrowing seam and product facades beyond Library remain ahead.

2026-12-05 — Sentinel's exact-shape facade records move into
`dutiva-types`: verification, proof, scope, check-parameter, gate, import,
intel, posture, probe-run, sweep-run, finding-event, team, invite,
watch-summary, attachment and Vigil conversation records. Their serde
annotations move with them because the core stores or syncs several as
rows; `dutiva-types` remains data-only and has no binding-generator
dependency. `dutiva-core` re-exports them at the same module paths,
Flutter uses compile-checked mirrors and UniFFI remote records, deleting
the matching field-by-field conversion glue from both adapters. Records
that reshape sync state or hide derived membership facts intentionally
remain adapter conversions. Generated Kotlin/Swift shapes are unchanged
apart from documentation. Generated Dart fields and constructors are
unchanged, while flutter_rust_bridge no longer emits incidental
`default_()` constructors for the external `SentinelAttachment`,
`SentinelCheckParams`, `SentinelScope` and `SentinelStackItem` records;
no Sentinel app call site used them. Sentinel's rebuilt release
WebAssembly is 5,802,676 bytes (1,736,756 after gzip), 120,225 below the
typed-stub measurement. UniFFI's `all-products` dependency, the remaining borrowing seam and product facades beyond
Library remain ahead.

2026-12-05 — Ops' exact-shape facade records move into `dutiva-types`:
account balances, audit/export/recent-item records, team and invitations,
record references and workflow runs; attachments; and Helm's own-model,
conversation, tool, turn, reply, proposal, outcome, drafting, memory,
plan-step, settled and summary records. `dutiva-core` re-exports them at the same
module paths, Flutter uses compile-checked mirrors and UniFFI remote
records, deleting the matching field-by-field conversion glue from both
adapters. Records that reshape sync state or derive membership/reach facts
intentionally remain adapter conversions. Generated Kotlin/Swift shapes
are unchanged apart from documentation. Generated Dart fields and
constructors are unchanged, while flutter_rust_bridge no longer emits its
incidental `OpsAttachment.default_()` convenience constructor for the
external record; no Ops app call site used it. Ops' rebuilt release
WebAssembly is 6,471,167 bytes (1,948,904 after gzip), 124,904 below the
typed-stub measurement. UniFFI's `all-products` dependency, the remaining borrowing seam and product facades beyond
Library remain ahead.

2026-12-05 — Invest's exact-shape facade records move into `dutiva-types`:
trend and overnight records; stress legs; trade draft, past-trade,
recording, break, outcome and recurring records; check-up reasons and held
states; goal, topic, rule and rule-condition inputs; thesis driver/check
inputs; and Tally's send result. `dutiva-core` re-exports them at the same
module paths, Flutter uses compile-checked mirrors and UniFFI remote
records, deleting the matching field-by-field conversion glue from both
adapters. Records that reshape server views or carry richer adapter-only
structure intentionally remain adapter conversions. Generated Kotlin/Swift
shapes are unchanged apart from documentation and ordering; generated Dart
fields and constructors are unchanged, with richer documentation carried
from the shared records. Invest's rebuilt release WebAssembly is
7,180,559 bytes (2,269,792 after gzip), 123,456 below the typed-stub
measurement. UniFFI's `all-products` dependency, the remaining borrowing
seam and product facades beyond Library remain ahead.

2026-12-05 — Wellness's assistant and guidance exact-shape facade records
move into `dutiva-types`: Mira's proposal, message, source, page, unsent
and thread-summary records; the member's own speech-provider settings; the
field-guide line and version records; and practice's exercise-answer and
path-enrollment records. `dutiva-core` re-exports them at the same module
paths, Flutter uses compile-checked mirrors and UniFFI remote records,
deleting the matching field-by-field conversion glue from both adapters.
Mira's streaming event intentionally remains an adapter conversion because
both FFI surfaces flatten its enum, and voice/speech/lipsync runtime types
remain in the core because they carry behavior. Generated Kotlin/Swift
shapes are unchanged apart from documentation and ordering; generated Dart
fields and constructors are unchanged, with richer documentation carried
from the shared records. Wellness's rebuilt release WebAssembly is
7,163,039 bytes (2,276,932 after gzip), 115,731 below the typed-stub
measurement. UniFFI's `all-products` dependency, the remaining borrowing
seam and product facades beyond Library remain ahead.

2026-12-05 — More of Wellness's exact-shape facade records move into
`dutiva-types`: the member's community standing and fixed topics; private
notes' request, thread, block, inbox, message and thread-view records; the
Sunday letter; and habits. `dutiva-core` re-exports them at the same module
paths, Flutter uses compile-checked mirrors and UniFFI remote records,
deleting the matching field-by-field conversion glue from both adapters.
`PostOutcome` and `ReminderPrefs` stay in the core because they carry
behavior or domain defaults; `SharedCheckin` and `NoteRequestOutcome` stay
adapter conversions because their FFI shapes intentionally hide fields.
Generated Kotlin/Swift shapes are unchanged apart from documentation and
ordering; generated Dart fields and constructors are unchanged. Wellness's
rebuilt release WebAssembly is 7,160,947 bytes (2,276,949 after gzip),
117,823 below the typed-stub measurement. UniFFI's `all-products`
dependency, the remaining borrowing seam and product facades beyond
Library remain ahead.

2026-12-05 — Wellness's journey, record and guide-check exact-shape facade
records move into `dutiva-types`: glance days, day cards, journal entries,
record items and record lines, milestones, private topics, gentle checks and
link candidates. `dutiva-core` re-exports them at the same module paths,
Flutter uses compile-checked mirrors and UniFFI remote records, deleting the
matching field-by-field conversion glue from both adapters; the reshaped
`Glance` and `ProviderNote` parents now pass those nested records straight
through. `JourneyPrivacy` stays in the core with its domain constructor, and
the review desk stays unsplit because its appraisals/topics carry bilingual
and evidence shapes the FFI surfaces intentionally reshape. Generated
Kotlin/Swift shapes are unchanged apart from documentation and ordering;
generated Dart fields and constructors are unchanged. Wellness's rebuilt
release WebAssembly is 7,159,269 bytes (2,274,370 after gzip), 119,501 below
the typed-stub measurement. UniFFI's `all-products` dependency, the
remaining borrowing seam and product facades beyond Library remain ahead.

2026-12-05 — HR's first exact-shape facade records move into `dutiva-types`:
analytics month points, counts, expiries and expiry buckets, and current-leave
rows. `dutiva-core` re-exports them at the same paths, Flutter uses
compile-checked mirrors and UniFFI remote records, and both adapters pass those
nested records straight through the remaining analytics conversion, which still
intentionally narrows day counts and attention/case/milestone rows for FFI.
Generated Kotlin/Swift shapes are unchanged apart from documentation and
ordering; generated Dart fields and constructors are unchanged. HR's rebuilt
release WebAssembly is 8,942,118 bytes (2,901,754 after gzip), 112,545 below
the typed-stub measurement. HR's larger document, flow, hiring, advisor,
action, model and settings blocks, UniFFI's `all-products` dependency, the
remaining borrowing seam and product facades beyond Library remain ahead.

2026-12-05 — HR's compliance-score exact-shape records move into
`dutiva-types`: score snapshots, components and results, plus workspace
notifications. Both adapters now pass those records straight through; generated
shapes are unchanged apart from documentation and ordering. HR's rebuilt
release WebAssembly is 8,941,758 bytes (2,901,695 after gzip), 112,905 below
the typed-stub measurement.

2026-12-05 — HR's action exact-shape records move into `dutiva-types`:
proposed actions, action items and outcomes. Both adapters pass them straight
through, including Advisor replies' nested action cards. HR's rebuilt release
WebAssembly is 8,941,128 bytes (2,901,466 after gzip), 113,535 below the
typed-stub measurement.

2026-12-05 — HR's model-provider and route records move into `dutiva-types`.
Both adapters pass them straight through. HR's rebuilt release WebAssembly is
8,940,620 bytes (2,901,684 after gzip), 114,043 below the typed-stub
measurement.

2026-12-05 — HR's settings exact-shape records move into `dutiva-types`:
the organization, team members and invitations. Both adapters pass them
straight through in both directions. HR's rebuilt release WebAssembly is
8,939,294 bytes (2,901,027 after gzip), 115,369 below the typed-stub
measurement.

2026-12-05 — HR's Advisor exact-shape records move into `dutiva-types`:
the member's own model settings, conversation threads and messages, chat lines
and device-model turns. `dutiva-core` re-exports them at the same paths,
Flutter uses compile-checked mirrors and UniFFI remote records, deleting the
matching field-by-field conversion glue from both adapters. Generated
Kotlin/Swift shapes are unchanged apart from documentation and ordering;
generated Dart fields and constructors are unchanged. HR's rebuilt release
WebAssembly is 8,938,326 bytes (2,900,498 after gzip), 116,337 below the
typed-stub measurement. HR's larger document, flow and hiring blocks, UniFFI's
`all-products` dependency, the remaining borrowing seam and product facades
beyond Library remain ahead.

2026-12-05 — HR's smaller exact-shape support, attachment, organization-close
and calendar records move into `dutiva-types`. Both adapters pass them straight
through. HR's rebuilt release WebAssembly is 8,937,286 bytes (2,900,223 after
gzip), 117,377 below the typed-stub measurement.

2026-12-05 — HR's candidate-assessment exact-shape records move into
`dutiva-types`: data lines, claims, skills, screenings, work samples,
interviews, authenticity scores and the assembled assessment. Both adapters
pass them straight through. HR's rebuilt release WebAssembly is 8,930,249
bytes (2,898,561 after gzip), 124,414 below the typed-stub measurement.

2026-12-05 — HR's document, signing, workflow, knowledge, schema-driven
record and memory-fact exact-shape records move into `dutiva-types`, with the
Advisor reply and document export file. Both adapters pass them straight
through in both directions. HR's rebuilt release WebAssembly is 8,912,187
bytes (2,889,463 after gzip), 142,476 below the typed-stub measurement. The
HR records still copied in the adapters are the deliberate exceptions:
sync-state reshapes, narrowed integer fields, analytics' narrowed parent and
adapter-shaped door/pay results.

2026-12-05 — The final exact-shape shared-input/output records move into
`dutiva-types`: Invest's Charter compiled line and the shared `NewMemory`
input used by Invest and Wellness. `dutiva-core` re-exports both at their
existing paths, Flutter uses compile-checked mirrors and UniFFI remote
records, and both adapters pass them straight through in both directions.
`CashTotal` intentionally stays in `dutiva-core` and the adapters because
`ledger.rs` is part of the portable store/sync base while `dutiva-types` is
product-feature-gated; reshaped memory views and review-source evidence stay
adapter conversions. Generated Kotlin/Swift and Dart shapes are unchanged
apart from documentation. Invest's rebuilt release WebAssembly is 7,179,606
bytes (2,269,620 after gzip), 124,409 below the typed-stub measurement;
Wellness's is 7,158,524 bytes (2,274,419 after gzip), 120,246 below. UniFFI's
`all-products` dependency, the remaining borrowing seam and product facades
beyond Library remain ahead.

2026-12-05 — Careers is the second product with an owned core facade.
`dutiva_core::CareersCore` opens the Careers vault and exposes only account,
sync, vault, shared assistant, résumé, board, application, job-search-agent,
Claire and export/delete methods. Internally it still delegates to the
monolithic `Core`; this first facade slice narrows the ownership boundary
without moving Careers' rules or changing either adapter. No WebAssembly size
change is expected because no adapter calls the facade yet.


2026-12-05 — Careers is the second product with a generated Flutter product
surface. `api/careers.rs` adapts the owned `CareersCore`;
`tool/gen_careers_bridge.sh` writes `lib/src/rust_careers/` and
`frb_generated_careers.rs`, and the app now initializes `RustLibCareers` and
opens `CareersCore` on devices, in the browser vault and in the background
look. Shared assistant, account, sync and still-overlapping Careers data types
keep the monolithic Dart type identity through `tool/frb_careers_types.py`
while the compatibility surface remains. Careers' release WebAssembly is
4,799,396 bytes (1,885,176 after gzip), 1,951,920 below the typed-stub
measurement and 1,843,527 below the shared-types build. The monolithic
compatibility methods and UniFFI's Careers surface remain ahead.

2026-12-05 — Careers' UniFFI surface catches up with Flutter. The adapter
now exposes a `CareersCore` object over the owned facade for account,
sync, shared-assistant, board, application, job-search-agent, Claire and
export/delete calls; Kotlin and Swift are regenerated. The stateless résumé
read/prefill helpers remain free functions in both adapters, and the
browser-only vault snapshot/change calls stay Flutter-only under ADR-0008.
While aligning the product object, `agent_set_act` was added to the Careers
facade and Flutter product surface so the shared-assistant controls match
Library's. Careers' rebuilt release WebAssembly is 4,805,923 bytes
(1,888,556 after gzip), 6,527 above the previous product-surface measurement;
the monolithic compatibility methods and UniFFI's `all-products` dependency
remain ahead.

2026-12-05 — Careers' compatibility surface is removed. Its constructor
and product methods are crate-private implementation details on `Core`; the
public core surface is `CareersCore`, which both adapters already use. The
Flutter monolith loses `open_careers`, the Careers methods and the résumé
compatibility free functions, while Careers-specific adapter records move
into `api/careers.rs` and become product-owned Dart types. UniFFI's
monolithic object loses the same constructor and methods; the stateless
résumé helpers remain free functions in both product surfaces. Shared
assistant, account, sync and error types keep the monolithic Dart identity
for the shared packages. Careers' rebuilt release WebAssembly is essentially
unchanged at 4,806,779 bytes (1,888,926 after gzip), 1,944,537 below the
typed-stub measurement. The remaining borrowing seam inside `dutiva-core`,
UniFFI's `all-products` dependency and the other products remain ahead.

2026-12-05 — Press is the third product with an owned core facade.
`dutiva_core::PressCore` opens the Press vault and exposes only account,
sync, vault, shared-assistant, desk, newsroom, review/sweep and Paige
methods. Internally it still delegates to the monolithic `Core`; this facade
slice narrows the ownership boundary without moving Press's rules or
changing either adapter. No WebAssembly size change is expected because no
adapter calls the facade yet.

2026-12-05 — Press is the second workspace product with a generated
Flutter product surface. Its app opens `RustLibPress`/`PressCore`; the
generated bridge carries Press's methods plus shared account, sync, vault and
assistant methods instead of every product's typed stubs. Press product
records still use the monolithic generated Dart type identities while both
surfaces compile during the migration. The measured Press WebAssembly
runtime is 4,150,678 bytes (gzip 1,530,643), down 1,815,734 bytes from the
typed-stub measurement of 5,966,412. Press's monolithic compatibility
methods, UniFFI product object and other products remain ahead.

2026-12-05 — Kotlin and Swift now expose Press's owned product object.
UniFFI `PressCore` opens the Press vault and carries account, sync,
shared-assistant, desk, newsroom, review/sweep and Paige methods. The
monolithic `DutivaCore` compatibility methods remain while the migration
continues, so this adds a product-native surface without a breaking change
or expected WebAssembly change.

2026-12-05 — Press leaves the monolithic compatibility surface. Core's
Press constructor and product methods are crate-private implementation
details; the public core surface is `PressCore`. Flutter's monolith loses
`openPress` and the Press methods; Press-specific adapter records,
conversions and mirrors move into `api/press.rs`, so they generate as
product-owned Dart types. UniFFI's monolith loses the same constructor and
methods while `PressCore` remains. Press's measured WebAssembly runtime is
4,164,928 bytes (gzip 1,530,601), 1,801,484 bytes below the typed-stub
measurement of 5,966,412; the small increase over the first product-surface
measurement comes from product-owned generated type glue. The facade still
delegates internally to `Core`; that seam and other products remain ahead.

2026-12-05 — Sentinel has an owned core facade. `dutiva_core::SentinelCore`
opens the Sentinel vault and exposes only account, sync, vault,
shared-assistant, estate, verification, findings, controls, review/sweep,
team and Vigil methods. Internally it still delegates to the monolithic
`Core`; this facade slice narrows the ownership boundary without moving
Sentinel's rules or changing either adapter. No WebAssembly size change is
expected because no adapter calls the facade yet.

2026-12-05 — Sentinel has a generated Flutter product surface. Its app
opens `RustLibSentinel`/`SentinelCore`; the generated bridge carries
Sentinel's methods plus shared account, sync, vault and assistant methods
instead of every product's typed stubs. Sentinel product records still use
the monolithic generated Dart type identities while both surfaces compile.
The measured Sentinel WebAssembly runtime is 4,099,017 bytes (gzip
1,527,237), down 1,823,884 bytes from the typed-stub measurement of
5,922,901. Sentinel's monolithic compatibility methods, UniFFI product
object and other products remain ahead.

2026-12-05 — Kotlin and Swift now expose Sentinel's owned product object.
UniFFI `SentinelCore` opens the Sentinel vault and carries account, sync,
shared-assistant, estate, verification, findings, controls, review/sweep,
team and Vigil methods. The monolithic compatibility methods remain while
migration continues, so this adds the product-native surface without a
breaking change or expected WebAssembly change.

2026-12-05 — Sentinel leaves the monolithic compatibility surface. Core's
Sentinel constructor and product methods are crate-private implementation
details; the public core surface is `SentinelCore`. Flutter's monolith loses
`openSentinel` and the Sentinel methods; adapter records, conversions and
mirrors move into `api/sentinel.rs` and generate as product-owned Dart types.
UniFFI's monolith loses the same constructor and methods while `SentinelCore`
remains. Sentinel's measured WebAssembly runtime is 4,107,918 bytes (gzip
1,529,090), 1,814,983 bytes below the typed-stub measurement of 5,922,901.
The facade still delegates internally to `Core`; that seam and other products
remain ahead.

2026-12-05 — Ops has an owned core facade. `dutiva_core::OpsCore` opens the
Ops vault and exposes only account, sync, vault, shared-assistant,
organization, records, relationships, work, finance, governance and Helm
methods. Internally it still delegates to monolithic `Core`; no adapter or
behavior changes, so no WebAssembly size change is expected.

2026-12-05 — Ops has a generated Flutter product surface. Its app opens
`RustLibOps`/`OpsCore`; the generated bridge carries Ops's methods plus shared
account, sync, vault and assistant methods instead of every product's typed
stubs. Ops product records still use monolithic generated Dart type identities
while both surfaces compile. The measured Ops WebAssembly runtime is
4,918,825 bytes (gzip 1,750,752), down 1,677,246 bytes from the typed-stub
measurement of 6,596,071. Ops's monolithic compatibility methods, UniFFI
product object and other products remain ahead.

2026-12-05 — Kotlin and Swift now expose Ops's owned product object. UniFFI
`OpsCore` opens the Ops vault and carries account, sync, shared-assistant,
organization, records, relationships, work, finance, governance and Helm
methods. The monolithic compatibility methods remain while migration
continues, so this adds the product-native surface without a breaking change
or expected WebAssembly change.

2026-12-05 — Ops leaves the monolithic compatibility surface. Core's Ops
constructor and product methods are crate-private implementation details;
the public core surface is `OpsCore`. Flutter's monolith loses `openOps` and
the Ops methods; adapter records, conversions and mirrors move into
`api/ops.rs` and generate as product-owned Dart types. UniFFI's monolith
loses the same constructor and methods while `OpsCore` remains. Ops's
measured WebAssembly runtime is 4,944,883 bytes (gzip 1,749,865), 1,651,188
bytes below the typed-stub measurement of 6,596,071. The facade still
delegates internally to `Core`; that seam and other products remain ahead.

2026-12-05 — Invest has an owned core facade. `dutiva_core::InvestCore`
opens the Invest vault and exposes only account, sync, vault, ledger,
portfolio, checkups, trades, Charter, news, shared-assistant and Tally
methods. Internally it still delegates to monolithic `Core`; no adapter or
behavior changes, so no WebAssembly size change is expected.

2026-12-05 — Invest has a generated Flutter product surface. The app uses
`RustLibInvest`/`InvestCore`; unlike the workspace products, Invest also
needs the shared memory and local-assistant methods on its facade. Shared
record identity still comes from the monolithic adapter during migration,
and the preview constructor remains debug-only. Invest WebAssembly is
5,612,697 bytes (2,065,296 gzip), 1,567,125 bytes below the typed-stub
7,179,822-byte build.

2026-12-05 — Invest has a UniFFI product object. Kotlin and Swift expose
`InvestCore` with Invest's account, memory, ledger, portfolio, assistant
and shared sync methods; the monolithic object remains during migration.

2026-12-05 — Wellness has an owned core facade. `dutiva_core::WellnessCore`
opens the Wellness vault and exposes only account, sync, vault, memory,
check-in, community, journey, guide, Mira, voice, reminder, habit and
shared-assistant methods. It still delegates internally to `Core`; no
adapter or behavior changes.

2026-12-05 — Wellness has a generated Flutter product surface. The app uses
`RustLibWellness`/`WellnessCore`; the surface also carries the shared memory
and local-assistant methods Wellness and Invest both need. Mira's voice,
lipsync, guide-link and crisis helpers move into `api/wellness_voice.rs`, a
sibling adapter module included in both the monolithic and product codegen
inputs so exactly one Rust type backs each Dart type during migration. The
preview constructor remains debug-only. Wellness WebAssembly is 5,806,489
bytes (2,102,433 gzip), 1,472,281 bytes below the typed-stub 7,278,770-byte
build.

2026-12-05 — Wellness has a UniFFI product object. Kotlin and Swift expose
`WellnessCore` with Wellness's account, memory, check-in, community,
journey, guide, Mira, voice-settings, reminder, habit and shared-assistant
methods; browser-only vault snapshot/change calls stay Flutter-only, and the
monolithic object remains during migration.

2026-12-05 — Invest and Wellness leave the monolithic compatibility surface.
Their product behavior is only on `InvestCore` and `WellnessCore` in Flutter
and UniFFI; the matching `Core` methods are crate-private implementation
seams, and the monolith keeps HR and the shared account/sync/assistant base.
Their generated Dart records still share the monolithic type identity where
shared assistant and still-overlapping records cross package boundaries, now
through a hidden data-only codec seam rather than product methods. Invest no
longer uses `--type-64bit-int`, so its web serializers match those shared
`PlatformInt64` types. `wellness_voice` is a Wellness-only product codegen
input.

2026-12-05 — HR has an owned core facade. `HrCore` opens HR's vault and
exposes account, sync, vault, shared assistant-autonomy, organization,
records, documents, hiring, analytics, compliance, export/delete, support
and Hart methods. It delegates to `Core` internally while adapters migrate.

2026-12-05 — HR has a generated Flutter product surface. `RustLibHr` and
`HrCore` carry its account, sync, vault, shared assistant-autonomy,
organization, records, documents, hiring, analytics, compliance,
export/delete, support and Hart methods, plus its pure statutory/document
functions. The records still keep the monolithic Dart type identity through
canonical re-exports while shared packages are generalized; the product
build carries only HR's generated glue. `dutiva_web` and `dutiva_notice`
use their already generalized product forms. HR WebAssembly is 7,287,704 bytes
(2,676,678 gzip), 1,766,959 bytes below the typed-stub 9,054,663-byte build.

2026-12-05 — HR has a UniFFI product object. Kotlin and Swift expose
`HrCore` with HR's account, sync, shared assistant-autonomy, organization,
records, documents, hiring, analytics, compliance, export/delete, support
and Advisor methods; browser-only vault snapshot/change calls stay
Flutter-only, and the monolithic object remains during migration.

2026-12-05 — HR leaves the monolithic compatibility surface. Every product
behavior is only on its owned product object in Flutter and UniFFI; the
matching `Core` methods are crate-private implementation seams. The Flutter
monolith now carries only shared generated types, the hidden data-only codec
seam, and transitional free functions.

2026-12-05 — the UniFFI crate splits its Cargo features per product. Each
product-only native check compiles with `preview`, and `preview` no longer
pulls Invest and Wellness together: it composes with the product whose
seeded book a client opens. The native binding checks and Invest's Wear
client use the owned product objects rather than the retired monolithic
`DutivaCore`; cross-product negative calls leave the runtime test suite
because the product types now refuse them at compile time. Invest Wear is
still a preview-only client until watch sign-in lands, so its build carries
`preview` in every build type transitionally; it is not a production release
build, and the no-preview-in-release rule still applies to shipped apps.
The host release `cdylib` is 9,185,760 bytes (4,041,453 gzip) for
`invest,preview`, against 24,067,680 bytes (9,754,203 gzip) for the
all-products build.

2026-12-05 — the Flutter monolith stops carrying duplicate transitional
free functions. Pure HR catalogue/rule helpers live in HR's product surface;
the personal products carry their own-model helpers; the unused `init_app`
shim is gone. Stateful behavior belongs on product objects. Pure helpers may
remain free functions inside the owning product's generated surface — and, in
UniFFI, feature-gated global functions because UniFFI has no product
namespaces. Shared browser-vault and background-look helpers now take
product-core callbacks; their monolithic conveniences are gone.

2026-12-05 — HR's adapter records move out of the transitional Flutter
monolith into `api/hr.rs`. Their generated Dart records now live in HR's
product `hr.dart` rather than the shared `core.dart`; only the eight shared
assistant/bridge records still canonicalize to the monolithic Dart identity.
This is the product-specific type-ownership pattern the other product
surfaces follow next.

2026-12-05 — Invest's ledger adapter records begin the personal-product
type split. `Account`, `CashMove`, `CashTotal` and `Entry` move into
`api/invest.rs`, so their generated Dart records live in Invest's product
surface instead of the transitional monolith. The hidden codec seam keeps
only the personal records still shared through the monolithic Dart identity;
each product-owned extraction removes its own fields from that seam.

2026-12-05 — Invest's headline records follow the ledger extraction.
`Headline`, `NewsDay` and `News` move into `api/invest.rs`; their generated
Dart records are product-owned in Invest's surface. The personal codec seam
shrinks by the same three records.

2026-12-05 — Invest's Charter adapter records move into `api/invest.rs`.
The draft, math, rules-pack, review, waiting and decision records are
product-owned in the generated Invest surface; the personal codec seam loses
those eighteen fields and keeps only records not yet extracted.

2026-12-05 — Invest's portfolio, call and value-trend adapter records move
into `api/invest.rs`. Exact input records re-exported from `dutiva-types`
are visible through the product module for generated code while the
transitional monolith keeps its own copy only for records not yet extracted.

2026-12-05 — Invest's remaining trading and check-up adapter records move
into `api/invest.rs`: exact input mirrors, drafts, fills, watchlist,
recurring contributions, scenarios, stress, business checks, thesis and
alert records. Their generated Dart types are product-owned end to end; the
transitional monolith no longer re-exports Invest's `dutiva-types` input
records, avoiding split type identity.

2026-12-05 — Invest's type split is complete. Steadying and Tally records
move into `api/invest.rs`; the only Invest types still canonicalized through
the transitional monolith are the genuinely shared failure, sync, memory and
local-assistant records.

2026-12-05 — Wellness's adapter records move into `api/wellness.rs`,
completing the personal-product type split. The transitional Flutter
monolith now carries only shared failure, sync, memory, agent and
local-assistant records; product Dart types generate in their own surfaces.
Streaming methods whose event types are product-owned compile in product
builds, not in the aggregate `all-products` adapter check: that aggregate
keeps only one generated codec and cannot encode product-owned event types
without reintroducing duplicate implementations.

2026-12-05 — the Flutter bridge no longer defaults to the aggregate product
build. Its default feature set is empty: apps already name their product
feature explicitly for web and native builds, while `all-products` remains
only an explicit aggregate check surface. The binding wiki now describes the
shared generated surface as type glue rather than a compatibility application
surface.

2026-12-05 — Careers is the first business-product implementation-ownership
tranche. Its board, application, export/delete, job-search-agent and Claire
rules now implement `CareersCoreRef`, a crate-private borrowing context with
only shared store/session/model services and Careers' remote. `CareersCore`
delegates product methods to that context rather than `Core`; shared
account/sync/vault/assistant methods still use the shared core, and the
agent/sync orchestrators enter Careers only through the narrow context.

2026-12-05 — Press follows Careers' implementation-ownership pattern. Its
desk, newsroom, review/sweep and Paige rules now implement `PressCoreRef`,
with only shared store/session/model services, organization assistant
ceilings and Press's remote visible. `PressCore` delegates product methods
to that context; shared account/sync/vault/assistant methods still use the
shared core, and assistant/sync orchestration enters Press through the
narrow seam.

2026-12-05 — Sentinel follows the same implementation-ownership pattern.
Its estate, verification, findings, controls, review/sweep, team and Vigil
rules now implement `SentinelCoreRef`, with only shared store,
account/session/model services, organization assistant ceilings and
Sentinel's remote visible. `SentinelCore` delegates product methods to
that context; shared account/sync/vault/assistant methods still use the
shared core, and assistant/sync orchestration enters Sentinel through the
narrow seam.

2026-12-05 — Ops follows the same implementation-ownership pattern. Its
organization, records, relationships, work, finance, governance and Helm
rules now implement `OpsCoreRef`, with only shared store,
account/session/model services, organization assistant ceilings and Ops's
remote visible. `OpsCore` delegates product methods to that context;
shared account/sync/vault/assistant methods still use the shared core, and
assistant/sync orchestration enters Ops through the narrow seam.


2026-12-05 — Invest starts the personal-product implementation-ownership
migration. Portfolio, checkup, trade, Charter, news, Steady and Tally-call
rules now implement `InvestCoreRef`, a crate-private borrowing context with
shared store/session/sync services and Invest's remote. `InvestCore`
delegates those product methods to the context; account/sync/vault/memory,
shared assistant still use the shared core. The ledger remained
transitional only until Wellness's duplicate surface was removed.


2026-12-05 — Tally joins Invest's implementation context. Her server
conversation, review-inbox, reaction/undo, availability, interview and
own-model turn rules now implement `InvestCoreRef`; the context exposes only
the shared assistant turn/brain services those rules compose. Settling or
forgetting a local assistant conversation remains a shared assistant service,
and the persona callback still receives `Core` because the shared assistant
owns that seam. The cash ledger was then still transitional.


2026-12-05 — Wellness's accidental cash-ledger facade methods are removed.
Wellness never had a cash ledger; those methods were monolithic compatibility
surface left after the product facade split. Neither adapter exposed them on
`WellnessCore`, so no app or native client API changes. Their removal lets
the remaining ledger ownership tranche treat cash as Invest's alone rather
than a cross-product duplicate.


2026-12-05 — Invest's cash ledger joins its implementation context.
Accounts, entries, manual cash recording, totals, cancellation and rejection
dismissal now implement `InvestCoreRef`; only the send-in-progress marker is
exposed as a shared sync service. `InvestCore` delegates those methods to
the context. This completes Invest's direct product-rule ownership except
for the shared assistant persona seam documented above.


2026-12-05 — HR moves behind its borrowing implementation context. Its
organization/member, record, document/signing, hiring, analytics,
compliance, export/delete, support, model-route and Advisor rules now
implement `HrCoreRef`, with only shared store/session/sync, brain/model and
assistant-action services visible. `HrCore` delegates product methods to
that context; shared account/sync/vault and assistant-autonomy methods still
use the shared core, and assistant/sync orchestration enters HR through the
narrow seam.


2026-12-05 — Wellness moves behind its borrowing implementation context.
Check-ins, the guide, habits, journal and record, community, notes, media,
practice, live updates, reminders, Mira, voice and the Knowledge Centre now
implement `WellnessCoreRef`; the context exposes only shared store/session,
memory/account, model/assistant and sync services plus Wellness's remote.
`WellnessCore` delegates product methods to that context. The shared
assistant still owns the persona/system-message seam and enters Wellness's
letter rules through the narrow context; sync and assistant-agent
orchestration do the same. Invest ledger sync tests are now feature-gated
so a Wellness-only test build no longer requires Invest's context.


2026-12-05 — the shared assistant's last whole-core seam is closed. A
`Persona` no longer carries a system callback taking `Core`; the shared
assistant dispatches the prompt build by domain, and Mira's and Tally's
system prompts receive `WellnessCoreRef` or `InvestCoreRef`. Mira's prompt
uses only the memory context her rules may read; Tally's uses only Invest's
portfolio, Charter and memory context. The shared assistant still owns the
conversation, crisis, brain/model and proposal machinery. Stale
"transitional Core" implementation comments are renamed: the remaining
crate-private `Core` methods are shared store/sync/account/memory/assistant
services or product-context constructors, not a compatibility behavior
surface.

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

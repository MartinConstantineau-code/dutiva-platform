# Implementation log

<!-- evidence-metadata
date: 2026-12-26
environment: unspecified
result: informational
products: hr, careers, invest, wellness, press, ops, sentinel, library
-->

**Status:** historical implementation evidence moved from
[the roadmap](../wiki/Roadmap.md) on 2026-12-26. Entries are dated completion
notes, not current implementation truth. Current truth belongs in the wiki;
current remaining work belongs in the roadmap.

## Contents

- [2026-12-15](#2026-12-15)
- [2026-12-11](#2026-12-11)
- [2026-12-08](#2026-12-08)
- [2026-12-07](#2026-12-07)
- [2026-12-06](#2026-12-06)
- [2026-12-05](#2026-12-05)
- [2026-12-04](#2026-12-04)
- [2026-12-03](#2026-12-03)
- [2026-12-01](#2026-12-01)
- [2026-11-30](#2026-11-30)
- [2026-11-28](#2026-11-28)
- [2026-11-27](#2026-11-27)
- [2026-11-26](#2026-11-26)
- [2026-11-25](#2026-11-25)
- [2026-11-24](#2026-11-24)
- [2026-11-22](#2026-11-22)
- [2026-11-21](#2026-11-21)
- [2026-11-20](#2026-11-20)
- [2026-11-19](#2026-11-19)
- [2026-11-18](#2026-11-18)
- [2026-11-17](#2026-11-17)
- [2026-11-16](#2026-11-16)
- [2026-11-15](#2026-11-15)
- [2026-11-13](#2026-11-13)
- [2026-11-12](#2026-11-12)
- [2026-11-11](#2026-11-11)
- [2026-11-10](#2026-11-10)
- [2026-11-09](#2026-11-09)
- [2026-11-08](#2026-11-08)
- [2026-11 (date incomplete)](#2026-11-date-incomplete)

## 2026-12-15

- Browser stream cancellation is exact per call
  ([validation](../validation/0008-browser-own-transport.md); ADR-0008): generated Flutter stream
  calls carry a browser-local token through the bridge into the redirect-safe worker transport, the
  worker aborts only the matching Fetch while concurrent same-kind streams continue, and real
  Flutter/Wasm concurrent-cancellation harnesses pass in Chromium and WebKit. The product-facing core
  API is unchanged; cancellation remains transport metadata with no payload, endpoint, permit or
  credential.

## 2026-12-11

- ADR-0017 build-order step 2 lands: Wellness moves onto the shared token names, values, shapes,
  motion and platform text, keeping only hero art, mood colours, `artTint` and Lora titles as its
  feature layer; DM Sans, the parallel Wellness component theme and `GoldButton` are retired.
  Shared-component audit fixes also cover date validity, Markdown safety and semantics, reduced
  motion, adaptive pickers, Places query/locale reporting, high-contrast component themes, focus-ring
  resize measurement, assistant busy/error states and token generation.

## 2026-12-08

- HR Advisor writes move behind server-issued one-use proposal authority ([HR app](../wiki/HR-App.md);
  ADR-0020/0034): `advisor-chat` files immutable organization/actor/action/target/payload/expiry
  authority, `advisor-agent-action` freshly rereads membership, role, module scope, consultant expiry
  and ceiling before consuming it once and writing through the member's RLS, exact target ids replace
  mutable-title rematching, declines stand only after server withdrawal is confirmed (an unreachable
  or no-longer-pending row remains pending for recovery), replay/cross-workspace rebinding/offline
  local fallback are refused, and grouped partial failure remains explicit. PostgreSQL migration/RLS
  and concurrency evidence lives in the HR backend merge; production migration/function deployment
  remains unverified and not claimed.

## 2026-12-07

- Browser member-owned inference and speech move onto the redirect-safe worker transport
  ([Core](../wiki/Core.md), [validation](../validation/0008-browser-own-transport.md); ADR-0008/0018):
  the bridge pool prestarts a nested Fetch worker, exact endpoint/method/header validation is repeated
  there, redirects are transport failure before any target request, browser cookies/referrers stay
  out, bodies are bounded, timeouts abort, native and browser redirect behavior match, and real
  Flutter/Wasm harnesses pass in Chromium and WebKit with streamed replies, network-observed
  cancellation and zero redirect-target contacts. Non-loopback private-LAN HTTP activation remains an
  explicit open limit, not silently approved.

## 2026-12-06

- HR's assistant Hart is renamed **Ellis** ([ADR-0021](../archive/adr/0021-hr-advisor-ai.md), amended):
  user-facing HR strings, prompts, portraits and the marketing/help/legal pages now say Ellis;
  canonical app addresses move to `/ellis`, with `/hart` and `/advisor` accepted as legacy routes; the
  site's Hart help-page addresses redirect to Ellis; internal `advisor`/`hr_advisor_*` contracts
  remain stable. Library's assistant is named **Alma** in the shared assistant surfaces and ADR-0001's
  eight-assistant context.

- Wellness native reminders register device tokens end to end ([Wellness
  app](../wiki/Wellness-App.md), ADR-0001 item 5): Android asks notification permission and saves its
  FCM registration token, iOS saves the operating system's APNs device token through Runner's direct
  platform channel, the core/server contract is exposed through `CorePort`, rotation is refreshed
  after a later open without prompting, and both-off/sign-out/erasure remove the registration. Android
  Firebase project details are runtime dart-defines; APNs/FCM delivery secrets stay server-side. 9
  reminder widget tests, 6 lifecycle tests and vault wiring tests. Live hardware delivery still waits
  on founder Android Firebase configuration, Apple/Firebase secrets and iOS signing.

- Invest Check-ups takes the web app's D42 holdings triage in the native app ([Invest
  app](../wiki/Invest-App-Screens.md#check-ups)): one next step, state cards as overview and filters, fixed
  collapsible Needs you / Waiting on the app / On track groups, search, a persisted compact-row
  choice, progressive disclosure and rows that open the existing detailed card inline. Server
  statuses, scheduling and writes stay in the core/server; the change is Flutter/catalogue/tests only.

## 2026-12-05

- ADR-0031 is complete: the monolithic behavior surface is gone; every product's behavior sits behind
  owned product objects in the core, Flutter and UniFFI, adapter type ownership is product-local,
  duplicate free functions are retired, native UniFFI builds compose per product feature, and
  implementation rules run through narrow borrowing product contexts (the shared-assistant persona
  seam closed). Quick gates pass on the merged tree.

- Invest reaches Kotlin and Swift as a product object ([ADR-0031](../archive/adr/0031-per-product-cores.md),
  step 7): UniFFI exposes `InvestCore` while the monolithic compatibility object remains.

- Invest gets its generated Flutter product surface ([ADR-0031](../archive/adr/0031-per-product-cores.md),
  step 6): the app uses `RustLibInvest`/`InvestCore`, including memory and the shared local-assistant
  surface, while shared record identity still comes from the monolithic adapter during migration.

- Invest gets its owned core facade ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 5):
  `dutiva_core::InvestCore` narrows the product object to account, sync, vault, ledger, portfolio,
  checkups, trades, Charter, news, shared assistant and Tally methods. It still delegates internally
  and no adapter calls it yet.

- Ops leaves the monolithic compatibility surface ([ADR-0031](../archive/adr/0031-per-product-cores.md), step
  5): core constructor/product methods become crate-private, Flutter and UniFFI monoliths lose those
  methods, and Ops records generate as product-owned Dart types. Ops’s WebAssembly runtime is
  4,944,883 bytes (gzip 1,749,865), 1,651,188 bytes below the typed-stub build.

- Kotlin and Swift expose Ops’s product core ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 5):
  UniFFI `OpsCore` carries account, sync, shared assistant, organization, records, relationships,
  work, finance, governance and Helm methods while the monolithic compatibility surface remains.

- Ops moves to its generated Flutter product surface ([ADR-0031](../archive/adr/0031-per-product-cores.md),
  step 5): the app opens `RustLibOps`/`OpsCore`, with shared account, sync, vault and assistant
  methods product-local. Ops’s WebAssembly runtime is 4,918,825 bytes (gzip 1,750,752), 1,677,246
  bytes below the typed-stub build.

- Ops gets its owned core facade ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 5):
  `dutiva_core::OpsCore` narrows the product object to account, sync, vault, shared assistant,
  organization, records, relationships, work, finance, governance and Helm methods. It still delegates
  internally and no adapter calls it yet.

- Sentinel leaves the monolithic compatibility surface ([ADR-0031](../archive/adr/0031-per-product-cores.md),
  step 5): core constructor/product methods become crate-private, Flutter and UniFFI monoliths lose
  those methods, and Sentinel records generate as product-owned Dart types. Sentinel’s WebAssembly
  runtime is 4,107,918 bytes (gzip 1,529,090), 1,814,983 bytes below the typed-stub build.

- Kotlin and Swift expose Sentinel’s product core ([ADR-0031](../archive/adr/0031-per-product-cores.md), step
  5): UniFFI `SentinelCore` carries account, sync, shared assistant, estate, verification, findings,
  controls, review/sweep, team and Vigil methods while the monolithic compatibility surface remains.

- Sentinel moves to its generated Flutter product surface
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 5): the app opens
  `RustLibSentinel`/`SentinelCore`, with shared account, sync, vault and assistant methods
  product-local. Sentinel’s WebAssembly runtime is 4,099,017 bytes (gzip 1,527,237), 1,823,884 bytes
  below the typed-stub build.

- Sentinel gets its owned core facade ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 5):
  `dutiva_core::SentinelCore` narrows the product object to account, sync, vault, shared assistant,
  estate, verification, findings, controls, review/sweep, team and Vigil methods. It still delegates
  internally and no adapter calls it yet, so there is no expected WASM or public binding change.

- Press leaves the monolithic compatibility surface ([ADR-0031](../archive/adr/0031-per-product-cores.md),
  step 5): core constructor/product methods become crate-private, Flutter and UniFFI monoliths lose
  those methods, and Press records generate as product-owned Dart types. Press’s WebAssembly runtime
  is 4,164,928 bytes (gzip 1,530,601), 1,801,484 bytes below the typed-stub build.

- Kotlin and Swift expose Press’s product core ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 5):
  UniFFI `PressCore` carries account, sync, shared assistant, desk, newsroom, review/sweep and Paige
  methods while the monolithic compatibility surface remains during the migration.

- Press moves to its generated Flutter product surface ([ADR-0031](../archive/adr/0031-per-product-cores.md),
  step 5): the app opens `RustLibPress`/`PressCore`, while shared account, sync, vault and assistant
  methods remain product-local. Press’s WebAssembly runtime is 4,150,678 bytes (gzip 1,530,643),
  1,815,734 bytes below the typed-stub build. The monolithic compatibility surface and UniFFI split
  remain ahead.

- Press gets its owned core facade ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 5):
  `dutiva_core::PressCore` narrows the product object to account, sync, vault, shared assistant, desk,
  newsroom, review/sweep and Paige methods. It still delegates internally to the monolithic core and
  no adapter calls it yet, so there is no expected WASM or public binding change.

- Careers leaves the monolithic compatibility surface ([ADR-0031](../archive/adr/0031-per-product-cores.md),
  step 5): its public constructor and product methods are only on `CareersCore` in the core, Flutter
  and UniFFI; Careers data types become product-owned Dart types while shared assistant/account/sync
  types keep monolithic identity. Careers WebAssembly is essentially unchanged at 4,806,779 bytes
  (1,888,926 gzip). The core still delegates internally and UniFFI still depends on all products.

- Careers gets its UniFFI product object ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 5):
  Kotlin and Swift expose `CareersCore` over the owned facade, while stateless résumé helpers stay
  free functions and browser vault calls remain Flutter-only. `agent_set_act` joins Careers'
  shared-assistant product surface; Careers WebAssembly is 4,805,923 bytes (1,888,556 gzip).
  Monolithic compatibility methods and UniFFI's all-products dependency remain ahead.

- Careers gets its generated Flutter product surface ([ADR-0031](../archive/adr/0031-per-product-cores.md),
  step 5): the app uses `RustLibCareers`/`CareersCore` on device, web vault and background look;
  still-overlapping types keep monolithic Dart identity during migration. Careers WebAssembly is
  4,799,396 bytes (1,885,176 gzip), 1,951,920 below the typed-stub measurement. Monolithic
  compatibility methods and UniFFI remain ahead.

- Careers gets its owned core facade ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 5):
  `dutiva_core::CareersCore` narrows the product object to account, sync, vault, shared assistant,
  résumé, board, application, job-search-agent, Claire and export/delete methods. It still delegates
  internally to the monolithic core and no adapter calls it yet, so there is no expected WASM or
  public binding change.

- Invest’s Charter compiled lines and the shared memory input move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): `CompiledLine` and `NewMemory` are
  re-exported by the core, mirrored compile-checked in Flutter and remote-mirrored in UniFFI, and
  passed straight through both adapters. Invest WebAssembly is 7,179,606 bytes (2,269,620 gzip),
  124,409 below the typed-stub measurement; Wellness is 7,158,524 bytes (2,274,419 gzip), 120,246
  below. `CashTotal` stays in the portable core base; reshaped memory/review records still convert
  intentionally.

- HR’s document, signing, workflow, knowledge, schema-driven record and memory-fact records move into
  `dutiva-types` ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4). HR WebAssembly is 8,912,187
  bytes (2,889,463 gzip), 142,476 below the typed-stub measurement.

- HR’s candidate-assessment records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4). HR WebAssembly is 8,930,249 bytes (2,898,561
  gzip), 124,414 below the typed-stub measurement.

- HR’s smaller support, attachment, organization-close and calendar records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4). HR WebAssembly is 8,937,286 bytes (2,900,223
  gzip), 117,377 below the typed-stub measurement.

- HR’s Advisor records move into `dutiva-types` ([ADR-0031](../archive/adr/0031-per-product-cores.md), step
  4): own-model settings, conversation threads/messages, chat lines and device-model turns are
  re-exported by the core, mirrored compile-checked in Flutter and remote-mirrored in UniFFI. HR
  WebAssembly is 8,938,326 bytes (2,900,498 gzip), 116,337 below the typed-stub measurement.

- HR’s settings records move into `dutiva-types` ([ADR-0031](../archive/adr/0031-per-product-cores.md), step
  4): organization, team-member and invitation records are re-exported by the core, mirrored
  compile-checked in Flutter and remote-mirrored in UniFFI. HR WebAssembly is 8,939,294 bytes
  (2,901,027 gzip), 115,369 below the typed-stub measurement.

- HR’s model-provider/route records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): the core re-exports the same records,
  Flutter uses compile-checked mirrors and UniFFI remote mirrors. HR WebAssembly is 8,940,620 bytes
  (2,901,684 gzip), 114,043 below the typed-stub measurement.

- HR’s action records move into `dutiva-types` ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4):
  proposed actions, items and outcomes are re-exported by the core, mirrored compile-checked in
  Flutter and remote-mirrored in UniFFI. HR WebAssembly is 8,941,128 bytes (2,901,466 gzip), 113,535
  below the typed-stub measurement.

- HR’s compliance-score records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): snapshots, components/results and workspace
  notifications are re-exported by the core, mirrored compile-checked in Flutter and remote-mirrored
  in UniFFI. HR WebAssembly is 8,941,758 bytes (2,901,695 gzip), 112,905 below the typed-stub
  measurement.

- HR’s first exact-shape facade records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): analytics month points, counts,
  expiries/buckets and current-leave rows are re-exported by the core; Flutter uses compile-checked
  mirrors, UniFFI uses remote records, and both adapters pass them through the remaining narrowing
  analytics conversion. HR WebAssembly is 8,942,118 bytes (2,901,754 gzip), 112,545 below the
  typed-stub measurement; larger HR document/flow/hiring/advisor/action/model/settings blocks remain
  ahead.

- Wellness’s journey/record exact-shape facade records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): glance/day cards, journal entries, record
  items/lines, milestones, private topics, gentle checks and link candidates are re-exported by the
  core; Flutter uses compile-checked mirrors, UniFFI uses remote records, and both adapters drop the
  matching conversion glue. Wellness WebAssembly is 7,159,269 bytes (2,274,370 gzip), 119,501 below
  the typed-stub measurement; privacy behavior and reshaped review-desk records still stay outside the
  shared data crate.

- More Wellness exact-shape facade records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): community standing/topics, notes
  inbox/thread records, the Sunday letter and habits are re-exported by the core; Flutter uses
  compile-checked mirrors, UniFFI uses remote records, and both adapters drop the matching conversion
  glue. Wellness WebAssembly is 7,160,947 bytes (2,276,949 gzip), 117,823 below the typed-stub
  measurement; behavior-bearing records and intentionally field-hiding outcomes still convert
  intentionally.

- Wellness’s assistant/guidance exact-shape facade records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): Mira
  proposal/message/source/page/unsent/thread, own-provider, guide line/version, exercise-answer and
  path-enrollment records are re-exported by the core; Flutter uses compile-checked mirrors, UniFFI
  uses remote records, and both adapters drop the matching conversion glue. Wellness WebAssembly is
  7,163,039 bytes (2,276,932 gzip), 115,731 below the typed-stub measurement; Mira streaming events
  and behavior-bearing voice types still convert intentionally.

- Invest’s exact-shape facade records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): trend/overnight, stress/trade, recurring,
  check-up reason/held-state, goal/topic/rule, thesis-input and Tally-send records are re-exported by
  the core; Flutter uses compile-checked mirrors, UniFFI uses remote records, and both adapters drop
  the matching conversion glue. Invest WebAssembly is 7,180,559 bytes (2,269,792 gzip), 123,456 below
  the typed-stub measurement; sync/view-reshaped records still convert intentionally.

- Ops’ exact-shape facade records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): balance/audit/export/recent-item,
  team/invitation, record-reference/workflow-run, attachment and Helm records are re-exported by the
  core; Flutter uses compile-checked mirrors, UniFFI uses remote records, and both adapters drop the
  matching conversion glue. Ops WebAssembly is 6,471,167 bytes (1,948,904 gzip), 124,904 below the
  typed-stub measurement; sync-reshaped records still convert intentionally.

- Sentinel’s exact-shape facade records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4):
  verification/proof/scope/check/gate/import/intel/posture/run, team/invite/watch-summary, attachment
  and Vigil records are re-exported by the core; Flutter uses compile-checked mirrors, UniFFI uses
  remote records, and both adapters drop the matching conversion glue. Sentinel WebAssembly is
  5,802,676 bytes (1,736,756 gzip), 120,225 below the typed-stub measurement; sync-reshaped records
  still convert intentionally.

- Press’ exact-shape facade records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): attachment, calendar/desk-count, Paige,
  draft/link, review, sweep and report records are re-exported by the core; Flutter uses
  compile-checked mirrors, UniFFI uses remote records, and both adapters drop the matching conversion
  glue. Press WebAssembly is 5,854,319 bytes (1,744,579 gzip), 112,093 below the typed-stub
  measurement; sync-reshaped records still convert intentionally.

## 2026-12-04

- Library’s compatibility surface is removed ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4):
  `LibraryCore::open` is the only public core constructor for the shelf, the monolithic core and both
  adapters no longer carry shelf/own methods, Kotlin and Swift checks use `LibraryCore`, and Library’s
  generated Dart keeps shared assistant types canonical while shelf records become product types. The
  all-products UniFFI dependency, hand-written adapter conversion glue, the internal borrowing seam
  and the other products remain ahead.

- Careers’ exact-shape facade records move into `dutiva-types`
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): board, résumé, agent-scan/tool and Claire
  records are re-exported by the core, Flutter uses compile-checked mirrors, UniFFI uses remote
  records, and both adapters drop the matching conversion glue. Careers WebAssembly is 6,642,923 bytes
  (2,123,040 gzip), 108,393 below the typed-stub measurement; sync-reshaped records still convert
  intentionally. UniFFI’s all-products dependency, the remaining borrowing seam and other-product
  facades remain ahead.

- HR’s assistant sweep moves into `hr_agent.rs` ([ADR-0031](../archive/adr/0031-per-product-cores.md), step
  4): candidates, apply and undo now live with HR’s workspace rules, `agent.rs` keeps the shared
  scheme plus compatibility re-exports, and the task lookup used by Advisor undo moves beside HR’s
  tasks so `hr_workspace` composes without `agent`. The borrowing seam, UniFFI’s all-products
  dependency and other-product facades remain ahead.

- Library’s assistant rules move into `shelf.rs` ([ADR-0031](../archive/adr/0031-per-product-cores.md), step
  4): proposal, apply and undo logic now lives with Library’s product module behind its narrow
  implementation context, while `agent.rs` keeps only the shared scheme and compatibility re-exports.
  HR’s shared-agent block, the remaining borrowing seam, UniFFI’s all-products dependency and
  other-product facades remain ahead.

- Local/own-assistant records move into `dutiva-types` ([ADR-0031](../archive/adr/0031-per-product-cores.md),
  step 4): `OwnModel`, `ChatLine`, `AssistantTurn`, `AssistantReply` and `LocalProposal` are shared
  data records re-exported by the core; Flutter uses compile-checked mirrors, UniFFI uses remote
  records, and both adapters drop their field-by-field conversion glue. `AssistantEvent` remains a
  core enum intentionally flattened for FFI streaming. Invest WebAssembly is 7,199,822 bytes and
  Wellness 7,174,472, each about 104 KB below the typed-stub measurements. UniFFI’s all-products
  dependency, the remaining borrowing seam and other-product facades remain ahead.

- Library’s internal borrowing seam is narrowed ([ADR-0031](../archive/adr/0031-per-product-cores.md), step
  4): the crate-private implementation context no longer dereferences to the whole monolithic core,
  shelf proposal/action/undo rules sit on that context, and only the shared store, backend fact and
  shelf state are exposed. The borrowing context itself, shared agent orchestration through `Core`,
  UniFFI’s all-products dependency and other-product facades remain ahead.

- Shared assistant records move into `dutiva-types` ([ADR-0031](../archive/adr/0031-per-product-cores.md),
  step 4): the core re-exports `AgentSettings`, `AgentCap`, `AgentProposal`, `AgentStep` and
  `AgentRun`; Flutter’s monolith and Library surface use compile-checked mirrors, UniFFI uses remote
  mirrors, and both adapters drop their agent conversion glue. The monolith remains the canonical Dart
  type identity during migration; UniFFI’s all-products dependency, the borrowing seam and
  other-product facades remain ahead.

- Library’s facade records move into the data-only `dutiva-types` crate
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): the core re-exports the same public types,
  Flutter mirrors compile-check them through the facade, and UniFFI remote-record mirrors pass them
  straight through with adapter-local shelf/own DTOs and conversion helpers deleted. Generated native
  integer types now follow the facade’s unsigned widths; Kotlin/Swift checks are updated. The UniFFI
  crate remains monolithic for other products, the borrowing seam remains, and other products remain
  ahead.

- Library’s Flutter product adapter uses generated mirrors of the facade records
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4): shelf/own methods pass and return
  `dutiva-core`’s own records, the duplicate adapter DTOs and conversion helpers leave the monolith,
  Dart shelf sizes/offsets become plain `int` under `--type-64bit-int`, and the temporary
  `library_types.dart` split is gone. Library WebAssembly is 6,033,496 bytes (9,958 below the
  compatibility removal). Shared assistant types remain canonical with the monolith; UniFFI conversion
  glue, its all-products dependency, the internal borrowing seam and the other products remain ahead.

- Library’s core facade becomes owned and public ([ADR-0031](../archive/adr/0031-per-product-cores.md), step
  4): `dutiva_core::LibraryCore` exposes the shelf, own storage/sync, browser vault and agent surface;
  Flutter’s product object converts it directly with regenerated Dart, and UniFFI gains a matching
  `LibraryCore` object except for the browser-only snapshot calls. Compatibility delegations, the
  all-products UniFFI dependency, hand-written adapter conversion glue and product-neutral shared Dart
  types remain ahead.

- Library’s shelf and own-storage rules begin moving behind the core facade
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4 internal tranche): their implementations now
  live on a crate-private borrowing `LibraryCore`, while the monolithic core keeps the same public
  methods as compatibility delegations. All 723 core tests pass with no public API, adapter or
  behavior change; the owned public facade, generated adapters and delegation removal remain ahead.

- Library becomes the first generated per-product Flutter surface
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), step 4 first tranche): `LibraryCore` covers the
  shelf, own storage, browser vault and agent calls; product-only Rust glue replaces the monolithic
  glue in Library builds; and shared web-vault/background-look helpers accept product callbacks.
  Library WebAssembly falls to 6,044,052 bytes (24.6% beyond the typed-stub build, 66.3% under the
  monolith) and its Linux bridge library to 9,638,240 bytes. Chrome boot, 50 widget tests, shared
  package tests and product feature checks pass. The core facade, UniFFI split and product-neutral
  shared Dart types remain ahead.

- Ops, Press and Sentinel retire serverless testing builds
  ([ADR-0031](../archive/adr/0031-per-product-cores.md), amended): their backends are live and required,
  production `local_core.dart` stand-ins and testing notices are removed, and the remaining in-memory
  doubles are test-only under `test/`. Widget suites pass: Ops 92, Press 58, Sentinel 43.

## 2026-12-03

- The transitional `core-everything` bridge feature is removed
  ([ADR-0031](../archive/adr/0031-per-product-cores.md)): conversion helpers and product-level free functions
  are grouped behind the same product features, so web and native builds compile only the product they
  ship. Measured against the 17,937,673-byte monolithic WebAssembly (5,950,040 gzip): Library
  8,020,249 bytes (55.3% smaller), Invest 7,304,015 (59.3%), Wellness 7,278,770 (59.4%), HR 9,054,663
  (49.5%), Careers 6,751,316 (62.4%), Press 5,966,412 (66.7%), Ops 6,596,071 (63.2%), Sentinel
  5,922,901 (67.0%). The generated Dart surface remains monolithic; unavailable product methods keep
  typed-stub signatures.

- Native mobile and Linux desktop join the typed-stub product builds
  ([ADR-0031](../archive/adr/0031-per-product-cores.md)): each app's shared `cargokit.properties` names its
  per-build cargo flags, read by Android's Gradle plugin, iOS's pod build and Linux's CMake
  integration, so native release builds compile only the app's real product methods too. Shell
  extraction and the CMake parsing logic checked statically; no Android SDK, macOS/Xcode or CMake
  desktop build on this Linux VM.

- Every app's web and Android bridge is a typed-stub product build
  ([ADR-0031](../archive/adr/0031-per-product-cores.md)): the generated surface is still monolithic, but other
  products' methods compile as same-signature stubs; Invest and Wellness keep `preview` in debug only.
  The static `check_product_surface.py` guard keeps an app's release bridge calls inside its product,
  and the shared device-assistant/account-export methods are correctly available to both personal
  products. Measured against the 17,937,673-byte monolithic WebAssembly: Library 12,166,636 bytes
  (32.2% smaller), Invest 13,828,780 (22.9%), Wellness 13,729,817 (23.5%).

- Web deployment is hardened against stale or partial browser builds: `tool/deploy_web.sh` now
  rebuilds each requested app's browser core itself, refreshes Wellness's and Invest's pinned
  device-model runtimes, writes a revision/worktree/asset marker for every hardened build, and refuses
  a missing, changed or incomplete runtime before assembly; production also refuses a build made from
  a dirty worktree, with `--allow-incomplete-web` available for previews only. The Wellness deployment
  instructions now describe the unified `dutiva-website` deployment rather than the retired copy into
  the Wellness repo.

## 2026-12-01

- Every web app offers to install itself and behaves like an installed app
  ([ADR-0008](../archive/adr/0008-web-apps.md)): the install card Wellness and Invest had (the browser's
  prompt, or on iPhone how to add it from Share) is now shared (`InstallCard` in `dutiva_web`, its
  words `InstallText`) and at the top of Settings in HR, Careers, Press, Ops, Sentinel and Library
  too, which held the browser's prompt back and never showed it. On Android with no prompt it says how
  to install from Chrome's menu, and to open the page in Chrome first when another app opened it in
  its own browser tab (which can't install). Every manifest now sends a link opened while the
  installed app is open to its window (`launch_handler`, `navigate-existing`; `handle_links` where
  Chrome supports it), and every page neither pulls to refresh nor bounces at its edges
  (`overscroll-behavior: none`); `tool/check_pwa.dart` guards both. Tests for the card in both
  languages and on each platform.

- The bottom bar reaches the bottom of a phone's browser in every app, as it does in an app: a browser
  paints the strip under the page (over the gesture handle) in the page's colour, and the bar was a
  lighter panel, so it read as a bar floating over a band (Wellness in a Chrome tab). In a browser the
  bar now takes the page's colour, with a hairline over it (`bottomBarColor`, `BottomBarEdge` in
  `frame.dart`; the shared and Wellness themes), and `paintBrowserBar` also paints the page's
  background in a theme chosen in the app, so the strip matches a dark bar on a light phone; HR,
  Press, Ops, Sentinel, Careers and Library now call it too (Wellness and Invest did). Apps on a
  device are unchanged.

- Invest's check-ups carry their structure, goals, topics and history in the app
  ([plan](../archive/plans/invest-native.md), phase 10; [Invest app](../wiki/Invest-App-Screens.md#check-ups),
  [Core](../wiki/Core-Invest.md#check-ups)): each card says the **kind of bet**, the **normal drop**, the
  **next review** (the market's guess marked) and what it isn't betting on, lists **what must go
  right**, what's left **to finish** and what's **worth fixing** (the web's lint, ported to the core
  as `thesis_spec.rs`, so one with something left reads **Not ready** and Today groups it **To
  finish**), and each business check's measure; **Write a check-up** and **Edit** write all of it, a
  check is given how it's measured (loosening a reached one asks why), **History** shows the
  check-up's log under the holder's days with saves merged and what moved in its checks and drivers;
  **goals** and **topics** are added, changed and removed (a topic marked as looked at). Straight to
  their tables as the web writes them, so no server work. Store migration 36; both bindings
  regenerated (Dart, Kotlin, Swift); Rust and widget tests. Nothing of Check-ups is left on the old
  web app.

- Invest writes check-ups, alert rules and accounts in the app ([plan](../archive/plans/invest-native.md),
  phase 9; [Invest app](../wiki/Invest-App-Screens.md#check-ups), [Core](../wiki/Core-Invest.md#check-ups)): **Write
  a check-up** for a holding (its reason and role; one per holding; an off-track one asks why it
  changes, kept in its history) with **Edit** and delete; alert rules made, changed, switched on or
  off and deleted, each up to six conditions on the server's seven measures, on everything held and
  watched or on named tickers (a rule that drafts orders stays as it is, on, off and delete aside);
  **Add an account** (at a broker or for practice, CAD or USD) and **Rename** in Portfolio. Straight
  to their tables under owner RLS, as the web wrote them; the server's guards keep verdicts and
  balances, so no server work. Store migration 35; both bindings regenerated (Dart, Kotlin, Swift);
  Rust and widget tests. What it left is phase 10, the next row.

- The wording audit, applied in every app, in both languages
  ([Internationalization](../wiki/Internationalization.md#rules)): the crisis line is "9‑8‑8"
  everywhere (catalogues and the core's fixed replies); an app open in another tab says "Close it
  there and it opens here"; contractions in English; curly apostrophes; no space before ? ! ; in
  French; neutral French instead of the point médian; "l’application", "compétence", "entrevue",
  "facultatif"; done-lines with a subject; plural empty lists and "leave blank for…" hints; lines that
  promised the cloud AI or "the web app" made true. Wellness's check-in asks "How are you feeling
  today?" and Listeners is Messages ([ADR-0010](../archive/adr/0010-wellness-home-grove.md), amended); Vigil
  is "he"; HR shows a refusal's reason, never its code, and Ellis's starters say "au Québec", "sous le
  régime fédéral"; the background notification carries the app's name in the person's language; each
  Android launcher name follows the language; Press hides "Show in the newsroom" for a logo or photo
  with no file. `tool/check_wording.dart` keeps the rules (gates and CI). Invest still has no screen
  to write a check-up, add an account or change a rule: its lines now say so.

## 2026-11-30

- HR's assistant is **Hart** ([ADR-0021](../archive/adr/0021-hr-advisor-ai.md), amended), and every assistant
  converses the same way (the Advisor audit): shared pieces in `dutiva_assistant` (`SendOnEnter`,
  `ConversationFollow`, `AnswerWidth`, `CopyReply`, `CutShortNotice`, `ReplyTools`) drawn by Hart,
  Claire, Tally, Mira, Paige, Helm and Vigil, checked by `tool/check_assistant.dart`; Enter sends on a
  computer, a conversation opens at its newest message and follows a new reply to its start, answers
  keep a readable width, copy as plain text and ask for the rest when they stopped too soon. Hart:
  addresses under `/hart` (old `/advisor` links land), the conversation beside its list on a computer
  with its own title, rename (`rename_hr_advisor_thread`) and delete (a server conversation on the
  server first), a search past ten, starters from the workspace, what each reply showed kept with it,
  a device model's words as they come, "Dutiva" shown off while the cloud AI is (shared "Where it
  thinks" too, for Tally and Mira). Markdown draws nested lists and symbols as icons. Both bindings
  regenerated; Rust and widget tests.

## 2026-11-28

- A model on the device, ready ([ADR-0018](../archive/adr/0018-one-ai-pattern.md), amended): one shared setup
  card (`DeviceSetupGate`) in all seven assistants while no model here can answer, a warm-up on
  opening and on coming back (AICore `warmup`, Apple `prewarm`, Chrome and Gemma in the browser), and
  AICore's busy, background and quota refusals each answered. Not yet run on a phone.

- Cloud AI off, and one brain for every assistant ([ADR-0018](../archive/adr/0018-one-ai-pattern.md),
  amended): the cloud providers are switched off on `dutiva` and `INVEST`, and `brain.rs` holds where
  all six assistants think (Mira, Tally, Ellis, Claire, Paige, Helm, Vigil), their own models and the
  `CLOUD_AI` switch; with it off, the default is `device`.

- Press, Ops and Sentinel connected to their own live backends
  ([Testing](../wiki/Testing.md#live-backend-launch-checks)): three separate Supabase Micro projects
  in `ca-central-1`, migrations `0001`–`0008` applied, functions deployed, email-code auth and
  scheduler Vault wiring configured, and security advisors clean. `tool/deploy_web.sh` no longer
  builds the three as serverless testing builds: it requires each project's
  `PRESS_`/`OPS_`/`SENTINEL_SUPABASE_URL` and publishable key, requires the browser core, and the
  resulting wasm carries the project URL. Synthetic two-account organization, invitation, ceiling,
  Press memory undo, Ops sweep and Sentinel unverified-probe refusal checks ran live and were cleaned
  up. Not yet: production web deployment (the combined deployment still needs HR's React build),
  model-provider keys, a feed/prompt-driven Press sweep row, a positive verified Sentinel probe and a
  complete Sentinel manual sweep.


- The organization ceiling reaches Ops, Press and Sentinel
  ([ADR-0034](../archive/adr/0034-assistant-autonomy.md), amended;
  [Core](../wiki/Core-Assistant-Autonomy.md#the-assistants-autonomy)): migration 0007 in each backend repository adds the
  checked `agent_ceiling` object (committed only, never applied by the client); the core reads it with
  the organization record, exposes `*_agent_ceiling` and `*_set_agent_ceiling` in both regenerated
  binding surfaces, and each app's organization settings lets an owner or admin lower exactly the
  kinds its assistant proposes (Ops `record`/`remind`, Press `remind`/`record`/`organize`, Sentinel
  `record`/`organize`/`verdict`). One Rust test per product mirrors HR's; one widget test per app. Not
  yet: the migrations applied to live projects.

## 2026-11-27

- The apps' test fakes no longer copy the assistant's queue: Careers, HR, Invest, Library and
  Wellness—and Sentinel's testing-build stand-in—now delegate levels, pause, later, mute, weekly
  choices, dedupe, pending/log state and undo bookkeeping to `AgentStandIn`, keeping only the
  product-specific candidates and apply/undo hooks. `AgentStandIn` can carry a stable test id and an
  app-supplied way back for an approved proposal.

- The regenerated bindings and browser core checked: Swift 6.4.2's `swift-check` and the JVM Kotlin
  check both run against the UniFFI core, now with one test each for `agent_later`, `agent_mute`,
  `agent_unmute`, `agent_set_weekly` and `hr_agent_ceiling` (33 core tests in each language, plus the
  6 Swift design-token tests). `tool/build_web_core.sh` is executable again and names any app; its
  browser build keeps the wasm features section for wasm-bindgen and builds SQLCipher's C with
  `-ftls-model=local-exec`, the TLS model the bare wasm target accepts. HR's, Careers' and Library's
  browser cores build, and `cargo clippy` for `wasm32-unknown-unknown` passes.


- How much each assistant may do ([ADR-0034](../archive/adr/0034-assistant-autonomy.md)), amended: one answer
  of Ellis (HR) with two or more allowed writes is one grouped `hr.advisor_plan` (`AgentStep` steps in
  order through `hr_run_action`); a run stops at the first refusal, its undo record keeps what ran,
  and Undo cancels a created task still open or returns a completed task to its earlier status. HR
  words and grouped-plan widget coverage added; no public core surface changed.

- Paige's kept review-queue memories can be undone: accepting one keeps the server memory's id in the
  proposal's undo record, Press joins the core's undo rules, and Undo calls `press-ai`'s RLS-checked
  `forget-memory` in the Press backend. The settings line no longer says a memory cannot be taken
  back. One Rust test accepts and undoes a memory; one Press widget test shows Undo in the log. Not
  yet: the backend function deployed and the path exercised against a live Press project (the project
  does not exist).

- iOS projects for HR, Ops, Press, Sentinel, Careers and Library, and the look while closed through
  BGTaskScheduler in all eight apps ([ADR-0034](../archive/adr/0034-assistant-autonomy.md)): the same two
  switches as Android, each app's existing task identifier in `BGTaskSchedulerPermittedIdentifiers`,
  launch handlers re-registered under the UIScene lifecycle, and the quiet word as a passive
  notification with no sound, badge or content. The Rust bridge's Apple static library now carries
  SQLCipher, and `dutiva_device_ai` builds in Swift 5 language mode. All eight debug iOS device builds
  passed without code signing; HR installed and launched on an iPhone 17 simulator (iOS 26.5) to its
  no-server build notice, and Library's signed simulator build opened its encrypted store to the empty
  shelf and key notice. `dutiva_notice`: analyze and 5 tests. Not yet: an observed BGTaskScheduler
  run, notification permission end-to-end, physical hardware, signing, TestFlight or the App Store.

- Android launcher and adaptive icons for HR, Ops, Press, Sentinel, Careers and Library: each app's
  mark (maple leaf, helm, page, lantern, briefcase, shelf), a themed monochrome variant, bitmaps for
  Android before 8.0, and a launch screen with the shared light or dark page and the app's mark.
  `tool/brand_icons.py` now also derives Android's adaptive layers from the web icons, including HR's
  older maple leaf. All six release builds were checked on an Android 17 emulator in light, dark and
  themed-icon modes. Not yet: signing, physical hardware and iOS icons.

- Android release background looks checked on an Android 17 emulator with synthetic accounts
  ([Testing](../wiki/Testing.md#on-a-device)): Invest, Wellness, HR and Careers registered their
  WorkManager jobs and ran closed workers in fresh processes; live server reads completed for all
  four. HR also proved offline-created tasks reaching the server, and Wellness's and HR's quiet words
  posted once, privately and without content, with no repeat on a second look. The device pass found
  and fixed malformed request URIs in HR's embedded selects and Invest's trades/check-up selects
  (whitespace, raw JSON operators and unexpanded constants); regression tests cover the URI-safe
  lists. Not yet: Invest's and Careers' notifications (no suggestion without domain seeding), exact
  offline-write replication for Invest, Wellness and Careers, physical hardware, and any server-backed
  look for Ops, Press or Sentinel (no backend project).

- Ops, Press and Sentinel's testing builds tell the truth about the look while closed
  ([ADR-0034](../archive/adr/0034-assistant-autonomy.md)): with no server, the switch is disabled with the
  build's notice, the quiet-word switch is hidden, and opening the app cancels a stale schedule and
  clears those testing choices. All three release testing builds were checked on an Android 17
  emulator (no job remained). One widget test per app; `dutiva_notice` and all three apps analyze
  clean. Not yet: server-backed background looks (Ops, Press and Sentinel have no backend project).

- Library's Android look while closed and quiet word checked on an Android 17 emulator
  ([ADR-0034](../archive/adr/0034-assistant-autonomy.md); [Library
  app](../wiki/Library-App.md#android-and-ios)): with the app closed, WorkManager ran the look against
  the same encrypted library, the low-importance private notification said only that a suggestion
  waited, and tapping it opened the waiting suggestions. `dutiva_notice` fixes what the device check
  showed: Library's device-only look has no network constraint; the quiet word uses one stable
  notification id and marks suggestions told only after showing it, never merely because a look ran
  with telling off. 4 shared tests; Library's 47 app tests. Not yet: the new apps' icons, signing and
  iOS.

- The assistant as one product ([ADR-0034](../archive/adr/0034-assistant-autonomy.md), amended): one shared
  line in every app's settings, Invest and Wellness on the shared look while closed, and
  `tool/check_assistant.dart` in the gates and CI (8 apps, 31 actions). "Fewer like this"
  (`agent_mute`, `agent_unmute`) and a weekly look on a chosen day (`agent_set_weekly`; origin
  `weekly`). Both bindings regenerated. 2 Rust tests; widget tests: shared 1, Ops 1.

- How much each assistant may do ([ADR-0034](../archive/adr/0034-assistant-autonomy.md)), amended: "Why this?"
  and "Later" on every suggestion (store migration 34: a proposal's origin and the day it comes back;
  `agent_later`), and grouped suggestions (`AgentStep`): HR's new person's first weeks as one, Press's
  follow-ups of one campaign as one. Paige may keep the review queue's memories without asking (not
  yet undoable: Press's server can't forget one). Invest and Wellness build for Android again with
  `compileSdk` 37 (the notification plugin needs it; cargokit reads `android-37.0`). Both bindings
  regenerated. 3 Rust tests; widget tests: shared 1, Press 1. HR, Ops, Press, Sentinel, Careers and
  Library get Android projects (`ca.dutiva.<app>`; Flutter's default icons for now) and the look while
  closed with its quiet word (`dutiva_notice`'s `backgroundLook` and `BackgroundLookSwitches`, off by
  default); the Android Rust build is shared in `~/.dutiva/cargo-android`. Not yet: the new apps'
  icons, signing and iOS.

- How much each assistant may do ([ADR-0034](../archive/adr/0034-assistant-autonomy.md)), amended again. The
  organization's ceiling on HR: an admin lowers a kind for every member (HR project migration 0253,
  `organizations.agent_ceiling`, applied), the lowest of the person's, the kind's and the
  organization's holding (`hr_agent_ceiling`, `hr_set_agent_ceiling`, `AgentSettings.org_caps`; both
  bindings regenerated); the shared settings say so. One queue: Tally's and Mira's offers in a local
  conversation and Ellis's (HR) proposed changes wait with the other suggestions, settled from either
  side. Ops (Helm) and Press (Paige) at step 5, with the stand-in's `AgentStandIn` in
  `dutiva_assistant`. Invest and Wellness look after a background sync, and a new `dutiva_notice`
  says, if asked, that something waits. 4 Rust tests; widget tests: Ops 3, Press 3, HR 1, Invest 1,
  shared 1. Not yet: Ops, Press and Sentinel's ceiling (no backend).

- How much each assistant may do ([ADR-0034](../archive/adr/0034-assistant-autonomy.md)), amended: Careers'
  auto-apply is kept, on the candidate's recorded consent (HR project migration
  `candidate_auto_submit_consent`: when, which wording, the daily limit; the server's check refuses it
  otherwise; `careers_consent_auto_submit`, `careers_withdraw_auto_submit`; both bindings
  regenerated); the consent screen on the agent's page, a higher limit asking again, stopped in one
  tap. Wellness at step 5: Mira offers the Sunday letter, a low-battery version of a habit, and a
  better time for the reminder, each opened for the member to finish. `dutiva_assistant` takes the
  theme's own colours where the shared tokens aren't there. 3 Rust tests; Careers 1 and Wellness 4
  widget tests. Not yet: the organization ceiling; the HR web portal's own auto-apply option asking
  for consent.

- How much each assistant may do ([ADR-0034](../archive/adr/0034-assistant-autonomy.md)), step 5 for Careers,
  Invest and Sentinel, on the shared screens of `dutiva_assistant`. Careers: each package the
  job-search agent prepared is a `send` suggestion, sent or skipped by the candidate; `auto_submit` is
  retired (refused, set back to review on sync, noted in the log). Invest: reminders for check-up
  questions and decisions, cancelling a draft about to end, and a draft sale back to the Charter's
  limit on one holding, never a trade. Sentinel: an attestation renewed, the review queue in the same
  card, and, only when asked, a risk accepted again or a finding acknowledged (`verdict`). "Look now"
  proposes every kind up to its ceiling; a product's refusal is kept as `failed`. 8 Rust tests; 3
  Careers, 4 Invest and 3 Sentinel widget tests. Not yet: Wellness (its own review first), the
  organization ceiling, `auto_submit` closed on the server.

- How much each assistant may do ([ADR-0034](../archive/adr/0034-assistant-autonomy.md)), steps 3 and 4 for
  HR: the shared screens move to a package, `dutiva_assistant` (the first-use question, the
  suggestions, the settings section and the log; an app gives its workspace and its words), Library's
  now drawn by it; Ellis (HR) prepares four kinds of task from the organization's records on the
  device (an expiring certification, a policy due for review, a performance review coming up, an
  overdue task's new date), all `record` so none runs alone, written in the organization's language,
  undone by cancelling; 5 Rust tests, 5 widget tests, `HrAgent` in `dutiva_l10n`. Amended in the ADR:
  the sweep runs on the device, not the server, so no server job and no new privacy-notice line; the
  organization ceiling (decision 8) waits. Not yet: the other apps (step 5), the ceiling.

## 2026-11-26

- How much each assistant may do ([ADR-0034](../archive/adr/0034-assistant-autonomy.md);
  [Core](../wiki/Core-Assistant-Autonomy.md#the-assistants-autonomy); [Library
  app](../wiki/Library-App.md#help-with-tidying)), build steps 1 and 2: the core's `agent.rs` (feature
  `agent`, store migration 33) with the level, the kinds and their ceilings, proposals, approval,
  decline, undo, expiry, the day's limit and the log, 9 Rust tests; both bindings, Dart, Kotlin and
  Swift regenerated; Library's two proposals (exact copies, an author's items) and its screens: the
  first-use question, suggestions on the shelf, the settings section and "What Library did", 8 widget
  tests. `AgentText` in `dutiva_l10n` holds the words every app will share. Not yet: the other apps'
  screens (step 3), HR's weekly sweep (step 4, needs HR's backend), the Kotlin and Swift checks run
  against it.

- A visual audit of dutiva.ca and the web apps, and its fixes
  ([ADR-0027](../archive/adr/0027-one-project-app-subdomains.md), Amended). Contact, service status, the
  jurisdiction tool and the job board's front page leave HR's React build: the site builds them
  (`site/lib/pages/support.dart`) with no form, cookie banner or third-party script; `/careers`
  becomes Dutiva Careers' page; `/pr` redirects to Press's app; the tool links Ontario's ESA at its
  right address (`00e41`). Marks drawn for Careers (the briefcase its app shows), Press (a page) and
  Ops (a helm) by `tool/brand_icons.py`, on the site and as their web icons. Every door of HR, Press,
  Ops and Sentinel carries one bar (`dutiva_design/door_bar.dart`, `DoorText`): the mark and name, the
  theme and language switches, and on the web the way back to dutiva.ca; Press and Ops take Lora
  titles. Site polish: narrow columns keep the page's left edge, the home hero breathes, the footer's
  columns even out, French header links stay on one line from 360 px, comparison tables scroll by
  keyboard, the free plan shows as CA$0.00, carried titles end "| Dutiva", /privacy and 404 in Lora,
  every app on a side listed at a product page's end, the stylesheet served without comments.
  Library's kind chips fade at the edge they run past. Site, HR, Press, Ops, Sentinel and Library
  tests pass, with new site tests and a door-bar test.

## 2026-11-25

- One copy of each model per device, shared by every Dutiva app
  ([ADR-0030](../archive/adr/0030-shared-model-store.md); [Memory and
  AI](../wiki/Memory-and-AI.md#on-the-device)). `dutiva_device_ai`'s `model_store.dart` holds the
  rules — content-addressed under SHA-256, a manifest of the apps that list each file, the pinned list
  as the only way in, a hash check before every load — with 14 tests (unpinned refused, corrupted
  refused, gone when the last app unlists it). Android: each app's read-only `ContentProvider` behind
  the `ca.dutiva.models.SHARED` signature permission; `GemmaFile` asks installed peers before
  downloading and becomes the holder after. Web: `deploy/models/` for `models.dutiva.ca`, a static
  origin keeping the files in its OPFS behind `frame-ancestors 'self' https://*.dutiva.ca`, answered
  through a hidden frame and MessagePorts; the Gemma and ear workers
  `want`/`send`/`give`/`use`/`unuse` — the ear's four ONNX files served cross-origin in Chrome with
  hashes matching their pins. Desktop: `$XDG_DATA_HOME/dutiva/models`, `%LOCALAPPDATA%\Dutiva\models`,
  `~/Library/Application Support/Dutiva/models`, exercised on Linux (WSL) and Windows. Screens: the
  sharing switch, "also used by" and "still used by" lines on "Where [assistant] thinks", EN and FR,
  widget-tested at phone and laptop in light and dark. Not yet seen: two apps sharing Gemma on one
  emulator (host memory), the web Gemma path end to end, iOS and macOS (no Mac runner; the App Group
  is a founder action). | ([ADR-0028](../archive/adr/0028-library-native-app.md) steps 2 and 3; [Library
  app](../wiki/Library-App.md); [Core](../wiki/Core-Library.md#library)). The founder chose to finish the web
  app before the Android half of the playback spike. Core `shelf.rs` (feature `shelf`, now in the
  default list; migration 28): `open_library` with no backend (`offline.rs`, moved out of
  `preview.rs`), the library key held in memory and checked, imports judged from the bytes and sealed
  chunk by chunk, words read for an FTS5 index (PDF, Word, Excel, EPUB, text, subtitles), an image's
  thumbnail, EPUB chapters, items, collections, Recently deleted for 30 days, where each item was left
  off, usage; 15 Rust tests; both bindings, Dart, Kotlin and Swift regenerated, a Library test in each
  of Kotlin and Swift (28 each, both run). `apps/library`: four places, the key's notice before the
  first file, viewers and players, sealed files in OPFS or the app's folder, the web shell and icons;
  24 widget tests; `dutiva_l10n/library.dart` (4 tests). Seen in Chrome on the real core in
  WebAssembly, cross-origin isolated, with what was kept checked byte by byte. Found: the app pages'
  security policy needs `blob:` in `connect-src`, `media-src` and `frame-src` for Library, or no file
  can be added. Not yet: a phone build, the share sheet, sync, `shelf@2`.

## 2026-11-24

- Every app live on its own subdomain from one Vercel project
  ([ADR-0027](../archive/adr/0027-one-project-app-subdomains.md); [Build and
  toolchain](../wiki/Build-and-Toolchain.md)): `hr.`, `careers.`, `invest.`, `wellness.`, `press.`,
  `ops.` and `sentinel.dutiva.ca/app`, with `dutiva.ca/app` and `/careers/portal` redirecting with
  their paths. dutiva.ca now serves the site from `site/` (moved from `dutiva-canada/website`) with
  HR's public pages ported in English and French (legal hub and 26 policies, help, guides, blog, FAQ,
  about, pricing, templates, known limitations, changelog, comparisons: 64 pages); HR's React build
  keeps only contact, status, the jurisdiction tool, the public job board, `/sign`, the demo and the
  workspace confirmation. Press, Ops and Sentinel have no Supabase project yet, so their web builds
  are testing builds: no sign-in, an empty in-memory stand-in, a standing notice, and "not available
  in this testing build" for anything the server would answer. Invest and Wellness are proxied to
  their old projects for their non-app pages.

## 2026-11-22

- One AI pattern for every assistant, built ([ADR-0018](../archive/adr/0018-one-ai-pattern.md) as amended;
  [Memory and AI](../wiki/Memory-and-AI.md#on-the-device);
  [Core](../wiki/Core-Invest.md#one-assistant-on-the-device)): one core module, `assistant.rs`, replaces
  `local.rs` and `tally_local.rs` (where the assistant thinks: `dutiva`, `device`, `own`; the person's
  own model private or a cloud provider with their own key, for Mira too; the turn built after the
  crisis check; the conversations in one pair of tables, migration 22, Wellness's `local` migrated to
  `own`); no server on the device: `packages/dutiva_mind` and the browser's service-worker relay are
  gone, and `dutiva_device_ai` runs the platform's model first (Gemini Nano, Apple's, Chrome's) and
  Gemma 4 on Android and in the browser, streaming its words to the screen; one shared "Where
  [assistant] thinks" screen (`WhereItThinks`) in each product's words, for Mira and Tally; both
  bindings. Not yet run on a phone or an iPhone.

- The Charter's last two web-only pieces, native: the guided annual review ([Invest
  app](../wiki/Invest-App-Screens.md#the-charter-and-drop-mode); [Core](../wiki/Core-Invest.md#writing-the-charter))
  in the web's order (tests first, goals as the server read them, the drop rehearsed again, what
  changes and why, signing again), due from thirty days before its day as the web's `reviewDue` reads
  it; and quiet hours keeping the device's IANA zone (`iana-time-zone` 0.1.65, in the `charter`
  feature only). "Go over it on the web app" and "Write it on the web app" are gone. 2 Rust tests, 3
  widget tests, Kotlin and Swift checks.

- The native Invest app's redesign, phase 8: writing the Charter ([plan](../archive/plans/invest-native.md);
  [Invest app](../wiki/Invest-App-Screens.md#the-charter-and-drop-mode);
  [Core](../wiki/Core-Invest.md#writing-the-charter)). No holder could write a Charter once sign-in moved to
  `/app` (the live database had none). Core `charter_draft.rs` ports the web's body, math, lint (CH1
  to CH25), clause compiler and "what this part becomes"; a draft starts on the server, each edit goes
  through its field's rule on the device and is sent 700 ms later (a sync and signing send it too, so
  offline edits survive). `tally_interview` sends a chat turn in interview mode on one article. The
  app's builder: ten articles in the web's words (401 strings ported, French included), a list on
  phones and side by side on wide windows, the figures under each field, what is left, and Ask Tally.
  Both bindings regenerated; 8 Rust tests, 7 widget tests, Kotlin and Swift checks.

- The native Invest app's redesign, phase 7: headlines ([plan](../archive/plans/invest-native.md); [Invest
  app](../wiki/Invest-App-Screens.md#today-and-steadying); [Core](../wiki/Core-Invest.md#headlines)). Core `news.rs`
  (feature `news`, migration 21) reads the shared `invest_market_news` for what is held and watched
  plus the general market, and the holder's muted sources, on every sync; the web's `newsDedupe` rules
  are ported whole (canonical links, junk, mutes by normalized source, same-day clusters with the free
  copy winning, symbol recovery, the day sort, the hard-paywall list) and Today's headlines hide on an
  anxious day and in drop mode. Today ends with five headlines about what you own (or the market's);
  each check-up opens its holding's list with price stories folded; Your plan keeps the muted sources
  and the paywall choice. Both bindings regenerated; 10 widget tests, 9 Rust tests. "Trades and
  headlines come to this app next" is gone. Left on the web: the Topics news context and the "may bear
  on" note; Tally's news digest stays off (D26).

- Dutiva HR's first native slice ([ADR-0019](../archive/adr/0019-hr-press-ops-sentinel-native.md); [HR
  app](../wiki/HR-App.md)): core `hr.rs` (now feature `hr_rules`), Ontario's s. 57 notice bands,
  termination pay in lieu and s. 22 overtime in decimal, Québec and Federal never figured; both
  adapters expose it as free functions, Dart regenerated. `apps/hr`: five destinations (bar, Cupertino
  bar, rail), an empty workspace with no sample data, the two estimates, All areas with language,
  theme and the 988 line, HR's Lora titles on the shared palette; the web app with HR's own mark and
  no share target. `HrCommon` and `HrEstimates`, on the French review list. 5 Rust tests, 12 widget
  tests. Not yet: Kotlin and Swift regenerated (Linux), a device or the web build seen.

- The web app has what the phone has ([ADR-0016](../archive/adr/0016-wellness-mind-on-the-phone.md) and
  ADR-0004, amended): Mira thinks in the browser with Gemma 4 E2B's web build (2.0 GB, LiteRT-LM on
  WebGPU in a worker; the service worker answers the core at the phone's own address, so the core is
  unchanged; on the founder's laptop a warm turn takes 1.2 s), and June speaks in the browser
  (`dutiva-speech`'s `WebEngine` in WebAssembly, `bindings/june-web`; the same audio as the device
  engine within rounding; on the laptop the warm-up runs at 1.31 times real time). Both come from the
  same "Mira & your data" screens, in their web words. The relay answered on the live site the same
  day. Not yet seen: either one on a phone's browser.

## 2026-11-21

- Mira's mind on the member's phone ([ADR-0016](../archive/adr/0016-wellness-mind-on-the-phone.md), [Memory
  and AI](../wiki/Memory-and-AI.md#on-the-device)): `packages/dutiva_mind` downloads Gemma 4 E2B (2.6
  GB, pinned, SHA-256 checked, Wi-Fi first), runs it with LiteRT-LM on the phone and answers the
  core's local-model calls on `127.0.0.1` behind a token; the core is unchanged. "Mira & your data" →
  "On this phone": the offer where the phone has 6 GB, the download, its check, Use and Remove. 8 app
  tests, 6 Kotlin tests. Not yet run on a phone.

- June on every member's phone ([Voice](../wiki/Voice.md#june-on-the-device), ADR-0004 amended): the
  listening test chose Pocket TTS; her files ship as two on-demand Google Play asset packs
  (`june_model`, `june_voice`, filled by `tool/june_packs.dart` after an `approved.rs` hash check),
  fetched through `JunePacks.kt` (Play Asset Delivery 2.3.0); "Mira & your data" → "Mira's own voice"
  offers the download (size, Wi-Fi first, progress, Remove), and the screen says what the core decided
  once she loads. Release builds don't carry the engine yet: measured on an arm64 release build, its
  CPU pins (dotprod, fp16) also reach `serde_json` and the core's day arithmetic, so a phone without
  them would crash; the engine needs its own library, loaded after the CPU check. 8 app tests, 3
  package tests, 3 Kotlin tests. Not yet seen on a phone through Play.

- The web app listens on the device ([Voice](../wiki/Voice.md#the-ear-in-a-browser)): a speech model
  in a worker (Moonshine tiny for English, about 28 MB; Whisper tiny for French, about 41 MB;
  Transformers.js 4.3.2 on ONNX Runtime Web, CPU, one thread), downloaded once and kept in the
  browser's cache. The core's route becomes `device` in the browser; Dutiva's service hears phrases
  only while the model first downloads (`LocalFirst`, 8 tests), and a ring on the mic shows the
  download. Runtime fetched by `tool/fetch_web_ear.sh`, kept by the browser's HTTP cache (the service
  worker leaves it alone). Measured in Chrome on a laptop with the live headers, warm: a 4-second
  English phrase word for word in 0.24 s, a 6-second French one in 1.5 s (Whisper base: 3.8 s, too
  slow for a phone). Not yet timed on a phone. Mira's voice in the browser is a woman's: a voice known
  by its name to be a man's is never hers (`herVoice`, before: the first local voice, which on Windows
  could be "Microsoft Richard").

- The native Invest app's redesign, phase 6: your data, the web and the watch
  ([plan](../archive/plans/invest-native.md); [Invest app](../wiki/Invest-App-Screens.md#your-data); [Wear
  OS](../wiki/Wear-OS.md#today-on-the-watch)). The core's export and erasing now serve Invest (every
  table the web's export reads plus check-up answers, a check-up's history and chat attachments'
  records; `delete-account` through `invest-bot`); Your data on Your plan hands the copy to the share
  sheet and erases after the platform's question. The watch opens with Today: drop mode's own words,
  the value and its change, trades waiting. The web build goes beside the Invest web app at `/app/`,
  not in its place, since some writing is still the web app's. 1 Rust test, 2 widget tests.

- The native Invest app's redesign, phase 5: the Charter and drop mode
  ([plan](../archive/plans/invest-native.md); [Invest app](../wiki/Invest-App-Screens.md#the-charter-and-drop-mode);
  [Core](../wiki/Core-Invest.md#the-charter)). Core `charter.rs` (feature `charter`, migration 19) reads
  every version with the server's read and the decision log; drop mode is the server's `stress`
  verdict, and Today then opens with the holder's own words for that drop. Signing a draft, confirming
  or withdrawing a waiting risk edit, answering decisions. Both bindings regenerated; the preview has
  a Charter. 3 Rust tests, 4 widget tests.

- The native Invest app's redesign, phase 4: Tally ([plan](../archive/plans/invest-native.md); [Invest
  app](../wiki/Invest-App-Screens.md#tally); [Core](../wiki/Core-Invest.md#tally)). Core `tally.rs` (feature `tally`,
  migration 18) reads conversations, messages and the review inbox on each sync; a message goes
  through `crisis_signal` first and a crisis turn is never sent (fixed words, the 9-8-8 and 911
  route); a turn through `invest-ai` `chat` lands as filed; reactions, undo, accept and dismiss. In
  the Invest repo, `invest-ai` gained the same crisis rule over the core's export. Both bindings
  regenerated; the preview has a conversation and a proposal. Tally tab, conversations, crisis card
  and review inbox, strings ported (`InvestTally`). 3 Rust tests, 4 widget tests.

- The native Invest app's redesign, phase 3: trades ([plan](../archive/plans/invest-native.md); [Invest
  app](../wiki/Invest-App-Screens.md#trades); [Core](../wiki/Core-Invest.md#trades)). Core `trades.rs` (feature
  `trades`, migration 17) reads orders, fills, the watchlist, recurring contributions and scenarios on
  each sync; drafts, approves and cancels; records a trade through `execute-order` with the Charter's
  out-of-plan gate read as an outcome (a twenty-word reason, then the cooling-off, D34), a past trade
  through `import-fill`, dividends and splits; the watchlist and recurring contributions; "what if
  prices moved?" replayed on the device; the year's realized gains as CSV. Both bindings, Dart, Kotlin
  and Swift regenerated; the preview has sample trades. Trades screen from Portfolio and Today's next
  step, "Sleep on it" beside every yes, strings ported with the web's French (`InvestTrades`). 7 Rust
  tests, 7 widget tests (68 in all). Seen at phone width in the desktop app's browser pane on the
  preview, on the real core in Wasm (Today's next step, Portfolio's card, the groups, a trade's sheet
  and its confirm, a refusal inside the sheet, the watchlist, a contribution, "what if" at -10 %); not
  seen on a device or signed in.

- Invest is a web app too ([ADR-0008](../archive/adr/0008-web-apps.md); [Invest
  app](../wiki/Invest-App.md#on-the-web)): `apps/invest/web` with Invest's manifest, icons, offline
  shell, vault store, install offer and passkey lock; the book kept in the browser. The browser-only
  parts move from Wellness into the shared `packages/dutiva_web` (`openWebVault`, `paintBrowserBar`,
  `InstallOffer`), and `tool/check_pwa.dart` guards both apps' web shells in the pre-commit gate.
  Wellness's manifest and page now paint the current light background (`#FDF8EC`, it said `#F6F3EA`).
  Seen in the desktop app's browser pane on the real core in Wasm; the offline shell in control and
  installing not yet seen. Not served: it replaces the Invest repo's web app at parity (phase 6).

- The native Invest app's redesign, phase 2: check-ups ([plan](../archive/plans/invest-native.md); [Invest
  app](../wiki/Invest-App-Screens.md#check-ups); [Core](../wiki/Core-Invest.md#check-ups)). Core `checkups.rs`
  (feature `checkups`, migration 16) reads every check-up, its answers, goals, topics, alerts and
  alert rules with their runs on each sync; ports the web's scheduling of each business check and
  which status to show, with the reason as parts; answers through `answer-check`, questions through
  `save-checks` (a reached one's removal needs a reason), alert triage, all straight to the server.
  Both bindings, Dart, Kotlin and Swift regenerated; the preview has sample check-ups. Check-ups
  screen and Today's holdings by state, strings ported with the web's French (`InvestCheckups`). 8
  Rust tests, 6 widget tests (57 in all). Not seen on a device.

- Mira's voice on the member's own provider ([ADR-0014](../archive/adr/0014-wellness-own-voice.md);
  [Core](../wiki/Core-Wellness.md#miras-voice); [Wellness](../wiki/Wellness-App.md)): `own_voice.rs` (any
  `OpenAI` audio API: `https` with the member's own key, or `http` at a private address; the key in
  the vault, never read back; two switches; `own@1` as the call's voice, each sentence's lip track
  estimated; transcription as an upload, else JSON), in both bindings with Dart, Kotlin and Swift
  regenerated; "Her voice" on Mira & your data and its setup page with OpenRouter, OpenAI and "On my
  computer" presets. 8 Rust tests, 3 app tests. Not heard against a real provider.

- The native Invest app's redesign, phase 1: reading the portfolio ([plan](../archive/plans/invest-native.md);
  [Invest app](../wiki/Invest-App-Screens.md#the-portfolio); [Core](../wiki/Core-Invest.md#the-portfolio)). In the
  core, `portfolio.rs` (feature `portfolio`, migration 15): each Invest sync reads holdings, their
  prices, exchange rates, the whole book's daily values, the XEQT.TO closes and the overnight
  insights, whole, and keeps them for offline reading; the book is marked by the web's `markBook`
  rules (feed price, else last trade, else what was paid; one conversion path; no rate, no total). 9
  Rust tests; both bindings carry `portfolio`, `value_trend` and `overnight`, with Dart, Kotlin and
  Swift regenerated; the preview book has a sample portfolio. Today shows the value, its change since
  the last check, the trend with the index in words, and what changed overnight; Portfolio its top
  (against what was paid, cash apart) and the holdings, biggest share first. Amounts hide on an
  anxious day; percentages stay. Strings ported from the web with its French (`InvestPortfolio`);
  `formatPct` and `formatDay` match the web's. 7 new app tests, 52 in all. Holdings by check-up state
  move to phase 2. Not seen on a device: the emulator image crashes at boot and C: is short of space.

- Mira's voice in the browser ([ADR-0008](../archive/adr/0008-web-apps.md); [Voice](../wiki/Voice.md)):
  `dutiva_voice` had no browser side, so on `wellness.dutiva.ca/app` every call was captions only and
  the server's voice was never asked for (seen on a phone: "No voice on this device"). Now
  `src/browser_speech_web.dart` answers in a browser: the browser's on-device voice
  (`speechSynthesis`, `localService` only, a Canadian one first; word starts from `boundary`), Web
  Audio as the player (lines in order, heard time from the audio clock), and the browser's recognizer
  never offered. 16 voice tests and 506 Wellness tests pass; `test/browser_speech_test.dart` (5 tests,
  `--platform chrome`) did not load here (the test runner stalled fetching CanvasKit). Not heard yet:
  the preview build has no call, and the local browser has no voices.

## 2026-11-20

- The native Invest app's redesign, phase 0 ([plan](../archive/plans/invest-native.md);
  [ADR-0013](../archive/adr/0013-invest-steadying.md); [Invest app](../wiki/Invest-App.md)): five tabs (Today,
  Portfolio, Check-ups, Tally, Your plan); Today opens on "How do you feel about money today?" and
  hides amounts on an anxious day, with "Show amounts anyway"; Your plan holds the steadying settings
  and "Delete my check-ins". In the core, `steady.rs` (feature `steady`, migration 14; on this device
  only, Invest only; 6 Rust tests), in both bindings with Dart, Kotlin and Swift regenerated. Invest's
  tokens take the calm palette (cream, paper, navy ink, forest; moss and parchment in dark), contrast
  measured. 7 new app tests, 45 in all. Check-ups and Tally's chat say what comes and that the web app
  has them. Not seen on a device yet.

## 2026-11-19

- Home's welcome to the founder's hero spec, and the prototype's mood words
  ([ADR-0010](../archive/adr/0010-wellness-home-grove.md), decision 4; [Wellness](../wiki/Wellness-App.md)):
  the welcome is `hero_banner.dart`, the hills filling the card with the date, a gold rule and
  "Welcome back, {name}." on a dark fade at its foot, a gold frame inside the edge, no sub-line on a
  phone, quieter (not hidden) under low stimulation; hero tokens and radii replace the palette-drawn
  hills' tokens. The check-in's mood reads Struggling, Low, Steady, Good, Bright and "I don't know
  yet" with the prototype's colours as tokens (`mood1` to `mood5`, `moodUnsure`), a relabel by
  position with no data change. Report is in a new `danger` colour. 1 new native string [FR
  self-authored] (108); 447 Wellness app tests. The paintings' provenance and licence are still
  unrecorded.

- The prototype's look, from its source ([ADR-0010](../archive/adr/0010-wellness-home-grove.md), decision 4;
  [Design system](../wiki/Design-System.md#wellness)): the founder sent the prototype's HTML and three
  paintings. Light is now the prototype's palette, reproduced (cream page, paper cards, navy ink,
  forest green, gold; four values a shade darker to hold the contrast floor; no ambient glow); dark
  keeps the original deep moss, never navy. Type is Lora for titles and DM Sans for everything else,
  both OFL and bundled, replacing Newsreader and the platform font. Cards lift on a soft shadow under
  their hairline; buttons are 46 high and bold; `GoldButton` draws the gold pill ("Post gently", "Talk
  it through with Mira"). The paintings (`apps/wellness/assets/art/`): Home's hills behind the
  welcome, with dusk rising under the words as the prototype has it; Journey's seedbed; the listeners'
  bench. Low stimulation leaves them out. Seen in a local preview build
  (`integration_test/four_places_preview.dart`, web): Home, light.

- Mira's corner, and Circles and Listeners named ([ADR-0010](../archive/adr/0010-wellness-home-grove.md);
  [Wellness](../wiki/Wellness-App.md)): Mira's place opens on her corner (`mira_corner.dart`): the
  shared header, who she is and is not, the way into her conversation with four lines to start from
  (each waits in her composer), and the ways on: today's check-in, the journey, people, and the
  reading card. Her conversation opens over the corner, so Back returns there. Circles carries its
  title; Listeners' notice gains the 9-8-8 line. 21 more native strings [FR self-authored]. Not built
  from the concept, and not to be faked: named listeners, "listeners here now", wait times and
  members' counts. There are no listeners yet (ADR-0007, decision 4), and counts are decision 2's row.

- Journey as the concept draws it, and reading offered one way everywhere
  ([ADR-0010](../archive/adr/0010-wellness-home-grove.md); [Wellness](../wiki/Wellness-App.md)): Journey opens
  with the shared header (`brand_header.dart`, also Home's) and "Your story, held in one place", then
  the shelves, who can see the journey, the week, the twelve weeks, "Patterns, noticed with Mira" (the
  patterns the member kept, each to talk over), the milestones with "Mark a milestone" (it opens Your
  record, where a milestone is made), the paths and the days. The library and the Knowledge Centre
  share one mark each and one card (`learn_links.dart`): after Home's end, as two shelves on Journey,
  and under the rooms in Circles. In French, Journey is "Mon parcours", since "Parcours" is the paths.
  9 more native strings [FR self-authored]. Not built from the concept: named seasons, the four
  counts, and "Ask Mira to look again" (the core has none of them).

- Five places, and Home as the concept draws it ([ADR-0010](../archive/adr/0010-wellness-home-grove.md),
  decision 3; [Wellness](../wiki/Wellness-App.md)): the bar and the rail hold Home, Journey (Story),
  Mira (her conversation, her own place), Listeners (Talk's inbox under a line saying listeners are
  not here yet) and Circles (the rooms); You opens from Home's header; Ctrl+1 to Ctrl+5. Home gains a
  header (mark, name, "Grow at your pace", light or dark, You), a welcome painted in code from new
  `hero*` tokens with the member's name and "Go gently today." in gold, a sage-tinted check-in titled
  "How is your system today?" with mood as six tiles and energy on a slider. Gold returns as an accent
  only (`gold`, `goldSoft`); sage and clay stay. 11 more native strings [FR self-authored]. Not built:
  the check-in count, public support counts, post tags.

- Home, from a recording of the live app on an iPhone ([Wellness](../wiki/Wellness-App.md)): the
  pauses under "You're caught up" sit two by two below 600 wide, since four across broke "Box
  breathing" mid-word, and its mark is the timer the pause itself uses; the check-in's, the grove's
  and the composer card's titles are in the display face like every other card title; the room chips
  lose their tick, like every other choice; a post's actions start where its words do; the mood dots
  run clay, neutral, sage so neighbours stay apart; and the welcome card is a little shorter. No new
  strings or tests.

- Proposed: Home redrawn around the grove ([ADR-0010](../archive/adr/0010-wellness-home-grove.md);
  [Wellness](../wiki/Wellness-App.md)), on the `wellness-home-grove` branch: the welcome as a card
  with the date and palette-drawn hills (left out under low stimulation), Mira's corner on the warm
  panel, a dot beside each mood word, the stream titled "Your grove" with one line saying what it is,
  the composer as a card ("Post gently"), a post header with the handle's mark and when and where on
  the full width, and "You're caught up" as a card. No core or server change. 10 new native strings
  [FR self-authored]; 1 new Wellness app test. Not built, and waiting on sign-off: public support
  counts, a check-in counter, five places, post tags, content notes and Save.

- 9-8-8 is a link wherever the app names it ([Wellness](../wiki/Wellness-App.md)): the line under
  Mira's conversation, the hard-day card's care line, the line under a pause and the footnote of the
  library and the Knowledge Centre all offer to call or text the line, or say how else to reach it
  where the device can't place a call (`reach_988.dart`, moved out of Mira's screen). Also from the
  audit: a sensory word longer than its fifth of the row shrinks to fit, "Talk it through with Mira"
  carries her sparkles like the pause beside it, and box breathing's mark is a timer, since a bare
  square read as an unticked box. 1 new Wellness app test.

- The Wellness web app on CanvasKit, and Mira still where she's small
  ([Wellness](../wiki/Wellness-App-Running.md#running-it)): skwasm crashed drawing Mira's figure (Flutter
  3.47.9's engine; reproduced in Chrome with and without a GPU), which Phase 1 put on Home, so
  signed-in Chrome, Edge and Android visits froze; CanvasKit draws it cleanly. Measured at phone size
  with the CPU slowed 4x: idle on Home and Talk went from about 16 frames a second to 56, and in
  Mira's conversation from 12 to 56, once her avatars and the figure atop an empty conversation hold a
  still pose (`MiraFigure.animate`); she moves in calls. Left: one slow frame (about 330 ms at 4x) the
  first time Talk or Mira opens.

- Mira's conversation, audited from an iPhone ([Wellness](../wiki/Wellness-App.md)): the video call
  and the mic stop being offered once listening can't start on the device (on the founder's iPhone the
  mic stream fails to start in the browser, shown as "couldn't reach the speech service"; why is not
  yet known); 9-8-8 under the conversation is a link to call or text; Edit and resend is a quiet
  aside; thumbs only on her latest reply; on a phone the header keeps her presence line and puts her
  earlier conversations and the practices under More (a history icon on wide windows); the header
  washes with the page colour when the conversation scrolls under it. 6 tests. The iOS tab bar's
  selected tab has no pill by design (the platform's own bar).

## 2026-11-18

- Wellness's sign-in drawn as the web portal drew it ([Wellness](../wiki/Wellness-App.md)): the bar
  with the leaf mark, the theme and language switches, one soft card, the field with its placeholder
  and the pill button, in both themes and languages, phone to laptop; 9 tests. New tokens:
  `radius.mark` (12), `size.titleLarge` (24) and the card's `shadow` tone. Still different from the
  web: the app's body font (Roboto on the web, the platform's elsewhere, where the web used Inter).

- Wellness keeps its original palette ([Design system](../wiki/Design-System.md#wellness)): the
  founder's direction, the core colours never change. The November 18 palette (navy header, metallic
  gold, a brighter green, a green-charcoal page) is undone in both themes, its role names (`header`,
  `gold`, `goldSoft`) kept on the original colours; the light `accent` and `clay` a shade darker to
  hold 4.5:1 on `surface2`. The catalogue test counts the strings Phase 1 added (box breathing, who
  can see your journey).

- Days counted on the calendar ([Wellness](../wiki/Wellness-App.md)): a day when the clocks change is
  23 or 25 hours, so counting in 24-hour steps slipped by one around a change. Story's twelve-week
  chart started its window at 1 a.m. after 1 November (days and seasons one off), and Mira's today and
  yesterday, the Days card's Yesterday and a week's quiet reminders could slip near midnight.
  `lib/calendar.dart` counts calendar days for all four; 3 tests. The offline shell now asks the
  server itself for the page, never the browser's HTTP cache, so a page kept from before a header
  changed can't run a new build under its old Content-Security-Policy. The cause, found on the live
  site: Vercel's "not modified" reply carries no Content-Security-Policy, and the app's page hadn't
  changed since the first web deploy, so a browser that first opened it before `'unsafe-eval'` was
  allowed kept the stricter policy, and the Phase 1 build, which evaluates at startup, stopped there.
  `tool/web_shell.dart` now stamps each build's version into the page (`dutiva-build`), so every build
  is a new page with current headers, and the shell precaches from the server. The browser bar's theme
  colours follow the November 18 page colours.

- Proposed: Wellness looks and feels like a social network
  ([ADR-0009](../archive/adr/0009-wellness-feels-social.md); [the social feed
  spec](../specs/wellness-social-feed.md), awaiting sign-off). The founder chose: support counts for
  the author only; Following and For you tabs, For you ranked on the device from the member's private
  topics, never by engagement; the private journey woven into the member's own feed, marked "Only
  you"; a clear end. Adds today's check-in row, quiet following, profiles and shared milestones.
  Nothing built yet.

- Scrolling measured and smoothed ([Design system](../wiki/Design-System.md#native-feel)): in Chrome,
  Home, Story and You hold about 56 frames a second under wheel and touch, with no long frames. What
  felt rough was the mouse wheel: Flutter moves a 100 px notch in one frame, where the browser's pages
  glide. `GlideBinding` (`dutiva_design`) now spreads a notch over about 150 ms in both web apps;
  trackpad, touch and reduced motion are unchanged. The vault keeper no longer copies each snapshot
  once more on the page's thread.

- Wellness's member app is the native web app, live at `wellness.dutiva.ca/app`
  ([ADR-0008](../archive/adr/0008-web-apps.md); [Wellness](../wiki/Wellness-App-Running.md#running-it)); the landing
  pages, the privacy policy and the staff console stay on the Wellness repo's site. Two faults the
  local checks missed, found live and fixed: the strict policy forbade the eval flutter_rust_bridge's
  loader needs (rolled back within minutes, then allowed on `/app` only), and the core sent request
  bodies as a view of shared memory, which browsers refuse, so every request with a body failed as
  offline (`http.rs` now copies the body). Local checks now run with the production headers. The app's
  two inline scripts moved to `web/boot.js`; the manifest is relative to wherever the app is served;
  reminders hide when the build has no push key (the live site has none).

- The web's worker pool starts small ([Wellness](../wiki/Wellness-App-Running.md#running-it)):
  `tool/frb_pool.dart` rewrites flutter_rust_bridge's generated handler after codegen so the web pool
  starts with two workers, not one per CPU thread (it still grows when all are busy); `--check` in the
  pre-commit gate. Vault ready 403–445 ms against 484–1001 ms, five loads each in Chrome.

- A speed pass on the Wellness web app (the founder's direction: super fast, C or C++ wherever it
  helps; [Wellness](../wiki/Wellness-App-Running.md#running-it)): `wasm-opt -O3` (Binaryen) on the release
  core, 8% smaller raw; the page preloads the core, the compiled app and the renderer together; the
  core starts after the first frame. First frame 320–440 ms (was 470–590) and the vault ready 570–740
  ms, warm, on this laptop. Not done: a smaller worker pool at start, and the same pass on a device.

- The four places spec, the rest that doesn't wait on the server
  ([spec](../specs/wellness-four-places.md); [Wellness](../wiki/Wellness-App.md)): Story's Add (one
  filled button; a sheet asks for a page, a record item or a guide line), and Home's stream live, with
  new posts fading and rising in, or waiting behind a "New posts" line that floats over the page so
  nothing moves while the member reads below. 6 strings [FR self-authored], 3 tests. "Held" still
  waits on the server.

- Reminders in the Wellness app, delivered by Web Push ([ADR-0008](../archive/adr/0008-web-apps.md), decision
  3; [Wellness](../wiki/Wellness-App-Running.md#running-it)): `RemindersCard` on You in the web's words (the
  switches, the time, the days, a quiet week; blocked, unsupported and failed saves each said), the
  browser subscribed on the first switch and forgotten when both are off (`web/push.js`,
  `push_offer*.dart`), the address and keys kept through the core. Offered only where a push can
  arrive (no device push yet). 6 tests. Not seen with a real push: the build needs the product's
  public VAPID key.

- Reminders in the core ([Core](../wiki/Core.md)): `reminders.rs` (feature `reminders`), the web's
  rhythm for one quiet daily push (`reminder_prefs`, `save_reminder_prefs`, `save_push_endpoint`,
  `drop_push_endpoint`; time, weekdays and quiet-week rules; 4 tests), in both bindings with Kotlin,
  Swift and Dart regenerated; the web's 16 reminder strings ported (`WellnessReminders`). The screen
  and the browser's subscription come next.

- The app lock and carrying in the browser ([ADR-0008](../archive/adr/0008-web-apps.md), decision 3;
  [Wellness](../wiki/Wellness-App-Running.md#running-it)): the lock is a passkey on the device's own
  authenticator (`web/passkey_lock.js`; `web_lock*.dart` and `app_lock.dart` kept identical in
  Invest), offered only where the browser has one; `CarryInbox` receives through the manifest's share
  target (`?text=`, read once, the address cleared; 1 test), sending already goes through the
  browser's share sheet. Seen in Chrome: a shared text shown in full to keep. The passkey prompt
  itself not triggered in checks.

- The installable Wellness web app ([ADR-0008](../archive/adr/0008-web-apps.md), decision 2;
  [Wellness](../wiki/Wellness-App-Running.md#running-it)): an offline shell (`web/sw.js`: pages network-first
  with the cached app as fallback, the app's files cache-first, other origins never touched) stamped
  by `tool/web_shell.dart` after each build with a hashed version and a precache list; the renderer
  served from the app (`--no-web-resources-cdn`); an install card in You (`web/install.js`, the
  browser's prompt, or Safari's Share menu on iPhone and iPad; 4 strings, 4 tests); the release core
  5.4 MB (1.9 MB gzipped). Seen in Chrome: opened with the server stopped. The install prompt itself
  not seen (the embedded browser offers none).

- The web vault kept between visits ([ADR-0008](../archive/adr/0008-web-apps.md), decision 5, its open
  question 1 settled; [Core](../wiki/Core.md), [Wellness](../wiki/Wellness-App.md)): `snapshot.rs` in
  the core (`vault_snapshot`, `vault_changes`, `restore_vault_snapshot`; 4 tests), in the Flutter
  bridge only. The web app opens the real core with the saved bytes restored, keeps them in OPFS when
  the change count moves and when the tab is hidden, and wraps the database key under a
  non-extractable WebCrypto key in IndexedDB. Seen in Chrome: saved encrypted, the same vault reopened
  after a reload, the core's HTTP from a browser worker. Sign-in against the real project not tried.

## 2026-11-17

- The real core in the browser ([ADR-0008](../archive/adr/0008-web-apps.md); [Build and
  toolchain](../wiki/Build-and-Toolchain.md)): `tool/build_web_core.sh` builds the bridge and
  `dutiva-core` for the web on nightly with shared memory (frb's worker pool), SQLCipher's C included;
  `sqlite-wasm-rs` takes the page's clock and randomness (`wasm-bindgen` feature). The Wellness app,
  built for Wasm in preview mode, runs on the real core in Chrome: Story's shelves from the core and a
  Mira suggestion confirmed into What Mira remembers, written to SQLCipher in Wasm. Not built: the
  vault kept between visits (OPFS), its key, sign-in from the browser, the offline shell, the passkey
  lock, Web Push and Web Share.

- Wellness on big screens ([spec](../specs/wellness-four-places.md), Wide windows;
  [Wellness](../wiki/Wellness-App.md)): Talk's two panes from 1200 wide (a new layout token,
  `twoPanes`): the inbox beside the open conversation, Mira by default and whenever she's asked for, a
  note thread opened in the pane, not as a page. Every page now keeps the one reading column on a wide
  window (`ReadingColumn`): All rooms, a room, a thread, the library, the Knowledge Centre and the
  notes ran the full width before. Seen in a browser at 1600; 4 new tests at desktop sizes up to 2560
  (255 Wellness app tests).

- [ADR-0008](../archive/adr/0008-web-apps.md), accepted: each app is also a web app (a PWA), the same Flutter
  app and core built for the web, with parity as the rule; it settles ADR-0001's open question about
  the web. The spike: the whole core and the bridge crate compile for `wasm32-unknown-unknown` with
  clippy clean. The store keeps its code (rusqlite on `sqlite-wasm-rs`'s SQLCipher, the same v4
  format); HTTP goes through one seam, `http.rs` (`ureq` on a device, synchronous XHR in a browser
  worker); live updates expose their rules as a protocol an adapter drives (`LiveWatch::url`, `join`,
  `heartbeat`, `read`). Nothing changed on a device: 256 core tests. The Flutter web build, the PWA
  shell and the browser equivalents (passkey lock, Web Push, Web Share) are not built.

- The four places in the Wellness app ([ADR-0007](../archive/adr/0007-wellness-social-first.md),
  [spec](../specs/wellness-four-places.md), signed off with its open questions at their defaults;
  [Wellness](../wiki/Wellness-App.md)): Home (today, then the member's rooms and the square in posting
  order, a clear "You're caught up" end with the pauses and a read), Talk (Mira pinned above the notes
  inbox; Mira opens on Talk's stack from anywhere), Story (the private line, the shelves, the path,
  the glance, Your days) and You (the two faces, the hard-day card, settings); the bar or rail with
  labels and no badges, a fade between places, Ctrl+1 to Ctrl+4, and Back within a place before Home
  (it used to jump Home from a page open in another tab). The pulse card is gone; notes moved from the
  community to Talk. 19 new native strings [FR self-authored]; 250 Wellness app tests, the four places
  across phone and laptop, EN and FR, light and dark. Still to come from the spec: "held", Talk's two
  columns, Story's Add, the stream's "New posts" line.

- The crisis check in every composer ([ADR-0007](../archive/adr/0007-wellness-social-first.md), decision 5;
  [Wellness](../wiki/Wellness-App-Experience.md#the-community)): posts, replies, edits, private notes, note
  requests and check-in shares ask the core's `crisis_signal` on the device before sending, and the
  support card shows at once, offline included; a failed send keeps the words; the edit sheet now
  meets a server crisis hold with the card too (it ignored it). 6 new Wellness app tests (237 in all).

- [ADR-0007](../archive/adr/0007-wellness-social-first.md), accepted: Wellness is one therapeutic social
  product. One person with a private face and a handle that never join on the server; four places
  (Home, Talk, Story, You), the same on phone, laptop and web, replacing the web's single scroll and
  the native app's four tabs; social mechanics that serve feeling better (posting order, "held"
  visible to the author only, no counts, streaks or directory); trained, supervised volunteer
  listeners, never called counsellors; the core's crisis check in every composer; Story as the
  member's whole history, Health Connect and HealthKit included; adults only, joining as an agreement
  and trust earned by behaviour; and a design bar (one design language, specs signed off before code,
  every state designed, checked on a device). The Wellness repo's fact sheet, `AGENTS.md` and specs
  updated to match. Nothing built yet.

- An unsent crisis turn survives a restart ([ADR-0005](../archive/adr/0005-local-first.md), decision 3;
  [Core](../wiki/Core-Wellness.md#mira), [Wellness](../wiki/Wellness-App.md)): the vault holds one per thread
  (`mira_unsent`, `mira_unsent_photos`, migration 9) with the words, language, photos as blobs and
  flags, written before the send is tried and local only; `mira_hold_unsent` / `mira_unsent` /
  `mira_clear_unsent` / `mira_retry_unsent` in both bindings, only a crisis signal held, erasure and
  sign-out forgetting it with `Store::wipe`. The app reads it before any network call — bubble, route
  line and card back on a restart — and the core's retry resends on the connectivity stream, the
  foreground sync and the screen's backoff (30 s to 5 min), re-checks the signal, reads the newest
  page first so a lost response never sends twice, and refuses a hold past `UNSENT_MAX_AGE_SECS` (one
  day) until the member's "Send now" or "Remove" (EN/FR). Mira opened offline has no thread, yet Send
  works: a crisis turn shows the card and holds under no thread (`UNSENT_NO_THREAD`), and
  `mira_thread` moves it onto the thread the network names, keeping its time. `connectivity_plus`
  7.3.2 names the network's return. 13 new core tests, 45 Wellness app tests (the five scenarios
  across phone and laptop, EN and FR, light and dark), Kotlin and Swift checks extended.

## 2026-11-16

- Wellness's `detectCrisis` on the core's export ([ADR-0005](../archive/adr/0005-local-first.md), decision 3):
  `_shared/crisis.export.json` is `export/crisis.json` byte for byte (10d7803, sha256 d3b27264…),
  re-vendored by `scripts/sync-crisis.mjs` with the platform commit + hash beside it; `check:crisis`
  in `npm run check` fails on drift or an unknown `v`; `_shared/crisis.ts` builds the matcher, the
  normalize steps and the thread window from the export and fails closed on an unreadable one. The
  export's 54 cases hold against the TypeScript matcher; the EN/FR recall set is green — no core gaps.

## 2026-11-15

- A crisis turn never waits on the network ([ADR-0005](../archive/adr/0005-local-first.md), decision 3;
  [Core](../wiki/Core-Wellness.md#mira), [Mira's voice](../wiki/Voice.md#safety-replies-the-servers-mark)):
  `safety.rs`, the server's `detectCrisis` ported as a pure rule over `src/data/crisis.json` (EN and
  FR, the obfuscations and the benign cases alike, case for case), `crisis_signal`, `thread_crisis`
  (the 4-message window) and `think_source` (the seam a later device model enters through — a crisis
  turn is never a model's) in both bindings; `tool/gen_crisis.dart` exports the data and the core's
  own case answers for the server, with `--check` in CI; and Wellness's Mira asks it before sending:
  the fixed route line and the 9-8-8 card at once, the member's words unsent until the network
  returns, 911 where no call can be placed. The Wellness server switching to the export is the
  Wellness repo's own round. 10 new core tests, 6 Wellness app tests, Kotlin and Swift 17 each (Swift
  not run).

## 2026-11-13

- C2's review fixed ([ADR-0004](../archive/adr/0004-voice-sources.md), amended; [Mira's
  voice](../wiki/Voice.md)): a safety reply is known by the server's mark (`"safety": true` on
  `mira-chat`'s `delta` and `replace`), which the core parses and the call carries onto every later
  sentence of the reply, so `line_source` keeps it from June (recording, else the platform voice, else
  captions); the app's own key-matching plan is gone. A part's caption indices are its sentence's,
  placed on the line by `sentence_starts` (`place_part`, a two-sentence fixture). The pack's voice
  only with an approved recipe (`pack_voice`). A failed exact line ends unfinished, so the call's
  no-voice note shows. Android's player drains by its head and the known latency, and reports a heard
  time that never double-counts. `next_part` is async in the bridge; `push_bytes` scans each byte
  once; `lipsync_line_key` replaces the app's spacing rule; `speak_route` is gone. 227 core tests, 143
  Wellness, 16 Kotlin, 16 Swift (not run). Server work required before June: `mira-chat` must send the
  mark.

## 2026-11-12

- Mira's face, release C1 ([plan](../plans/mira-avatar.md), [Mira's voice](../wiki/Voice.md)): her
  lips in the core (`lipsync.rs`, feature `lipsync`, `LipsyncLine` in both bindings), the call's
  greeting phase (`greet`), `packages/dutiva_mira` (her figure, its rig and generated art,
  `tool/gen_mira.dart`), her palette (`mira.json`, a day and an evening room), word starts from
  Android's voice, and in Wellness her face on the call strip, her figure on Mira's tab and the video
  call. 191 core tests, 119 Wellness app tests, 188 `dutiva_mira` tests. Not yet committed or watched
  on a device.

- Mira's voice in Wellness, both releases ([ADR-0003](../archive/adr/0003-voice-processing.md), [Mira's
  voice](../wiki/Voice.md)): the core's routes, spoken text, sentences and `portal-voice`
  (`voice.rs`), the voice call machine (`call.rs`) in both bindings as `VoiceCall`,
  `packages/dutiva_voice` (Android's on-device recognizer and local voices, the microphone with a
  voice detector for Dutiva's service), dictation in the check-in, the journal and Mira's composer,
  Read aloud, voice replies, and the call (open mic or tap-to-talk, sentence by sentence, the screen
  kept on during calls only). 155 core tests, 94 Wellness app tests. Not yet checked on a device; iOS
  waits for a Mac.


- C2's app half ([ADR-0004](../archive/adr/0004-voice-sources.md), [Mira's voice](../wiki/Voice.md)): the PCM
  player in `dutiva_voice` (`DevicePlayer`, Android's `AudioTrack` in streaming mode, heard time from
  its timestamps), Wellness on `speak_plan` and `line_source` (recorded lines and June through the
  player with exact lips, the platform voice, captions; a line that fails finishes in captions; safety
  replies by the core's rule), the recorded pack's place and index (`apps/wellness/assets/voice/`, no
  line recorded yet), the pace learned from the platform voice alone. 138 Wellness app tests, 11
  `dutiva_voice`. No app asks `speak_route` now. The server's speak action and the recordings are not
  built.

- C2's core half, June's exact speech path ([ADR-0004](../archive/adr/0004-voice-sources.md), proposed;
  [Mira's voice](../wiki/Voice.md)): `SpeakSource`, `speak_plan` and `line_source` with the safety
  rule; voices as data (`june@1`, recipes, `voices_match`); `SpeechPart`, a WAV reader and
  `SpeechStream`, the pull stream of `portal-voice`'s NDJSON wire format (defined in `speech.rs`, held
  to fixtures); the track's `voice` and `timing` keys; `LipsyncLine::exact`; pronunciation as core
  data with `tool/gen_pronunciation.dart`. Both bindings; 221 core tests, 16 Kotlin. The app, the PCM
  player and the server are not built.

## 2026-11-11

- The French review list: `tool/fr_review.dart` lists every string whose French still needs a reviewer
  (793), with its English and the screens it shows on, as `docs/review/french.md` and `.csv`;
  `--check` keeps it current.

- The separate-accounts paragraph for Invest's and Wellness's privacy notices, drafted in both
  languages for legal review ([draft](../drafts/privacy-separate-accounts.md)); every bottom sheet in
  both apps opens above the tab bar.

- ADR-0002's carried memory, built: `carry_text`, `carried_text` and `keep_carried` in the core and
  both bindings, `packages/dutiva_carry` (the share sheet out, an Android share target in),
  `CarryText` in both languages, and each app's send sheet and "Keep this?" screen in its own look. A
  memory kept on this device only cannot be sent. Receiving on iOS waits for a share extension (a
  Mac). 135 core tests, 38 Invest and 84 Wellness app tests.

- Wellness: Your data on You (`account.rs`: what Mira may read and "Stop sharing everything", consent
  to services outside Canada, "Download my data" through the share sheet, "Delete account" through
  `portal-account`), "Discuss with Mira" on a past day, the review desk's re-indexing for Mira, and
  habits first in FG5. 134 core tests, 81 Wellness app tests.

- Wellness: the journal in Your days (`journal.rs`, store migration 8: private pages, shared with Mira
  one by one and indexed through `portal-embed`), the Sunday letter, Your record on You (`record.rs`)
  with its switch for Mira, record items in the provider notes with the member's name, and guide links
  to a record item. 130 core tests, 77 Wellness app tests.

- Wellness: habits on Today (`habits.rs`, store migration 6: small kindnesses ticked on the day,
  low-battery versions, offline-first), the glance and Your days (`days.rs`), Mira's photos
  (`mira_send_with_photos`, re-encoded on the device, sent with the turn only) and renaming, the
  guide's earlier versions and provider notes (migration 7), FG3 and habit links, and the Knowledge
  Centre's review desk for staff. 124 core tests, 72 Wellness app tests.

- Builds and brands: cargokit's Windows runner now exits with the build tool's code, so a failed Rust
  build fails the Android build instead of packaging the last library (both apps); the debug APK
  carries the core again. Wellness and Invest have their own launcher icons (adaptive, with a themed
  variant, from each web app's favicon; `tool/brand_icons.py` for the bitmaps) and launch screens in
  both themes, Android and iOS. The field guide's links and sign pairs: store migration 5,
  `set_guide_line_link`, `pair_guide_line`, FG5 (`guide::suggest_link`); a linked line opens its
  pause, exercise, path or read. 116 core tests, Kotlin and Swift 13 each, 65 Wellness app tests.

- Wellness on the Android emulator (release build, fake core), with what it showed fixed: stacked
  cards now keep a gap, Edit shows only where the core says a post can change (`editable`), Back on
  another tab returns to Today, the sent-request row and the topic title. Found and fixed: post
  queries never asked for `media_path`, so photos on posts could not show. Then the pieces not built
  yet: Today's pause tiles, "From the library" and the community pulse (`community_pulse`); Mira's
  conversations, edit and resend, and Helpful / Not helpful; Bot replies (`hide_bots`); the whole
  shelf; the guide's gentle checks (`guide::gentle_checks`). 113 core tests, Kotlin and Swift 13 each,
  63 Wellness app tests.

- ADR-0002's rules in Dutiva Web's `AGENTS.md` (the HR repo), as in Invest's and Wellness's, with
  Dutiva Web's two of its own: it never receives a carried item, and Wellness is never joined with it;
  the sunset `/wellness` portal stays unrouted.

- Fonts: Newsreader (OFL) bundled in `dutiva_design` for Wellness's titles, one variable file with its
  weight and optical size set from the style, its licence on the app's licence page. Text and money
  stay in the platform's own font (the founder's decision): Inter and JetBrains Mono are the web's
  only. 22 design tests.

- Wellness: live updates (`live.rs`: the Realtime channel for a room, a conversation and the member's
  notes, the 45 s poll kept while it is down), editing a post and appeals (posts, notes, note
  requests), reporting a note, the library's pick for the time of day and the Knowledge Centre (areas,
  topics with how sure they are, where sources differ, their sources). Both apps: an opt-in sync while
  closed on Android (WorkManager, hourly, on a network), unverified on a device. 107 core tests,
  Kotlin 12 and Swift 12, 56 Wellness app tests.

- Wellness: room search, a room refreshing every 45 s while open, the 9-8-8 dial button on the support
  card, sharing a check-in to the square (opt-in each time), private notes (`notes.rs`: inbox,
  requests, threads, blocks, reports), photos (`media.rs`: re-encoded on the device, uploaded to the
  private bucket, reviewed first), and the library (`library.rs`: themes, reads with their sources,
  paired exercises, the pause row). Both apps: the app lock (Face ID, fingerprint or passcode,
  `local_auth`) and a sync every 15 minutes while open. 99 core tests; 50 Wellness and 36 Invest app
  tests.

- Wellness: Mira's greeting on Today, the pauses (breathe, ground, soften; never stored), guided
  practices and paths (`practice.rs`: runs and their reflections, one path at a time, finished when
  the last step is checked), and the community (`community.rs`: rooms, threads and replies under
  handles, every post through `community-submit` with the server's verdict, a crisis hold met with
  support, reports). A Community tab. 93 core tests, Kotlin and Swift 11 each, 40 Wellness app tests.

- Mira's conversation and the field guide, in Wellness. Mira: `mira.rs` (the `mira-chat` stream read
  as server-sent events, a failed turn taken back, proposals kept only on the member's word), a Mira
  tab, "Tell Mira instead" and "Build my guide with Mira". The field guide: `guide.rs` and store
  migration 4 (nine sections, the core's kinds per section, the hard-day card never shared or written
  by Mira, archive on remove, "Still true?" at 120 days), the day's mode on the check-in on its own
  queue, the hard-day card on Today, Mira's guide lines. 84 core tests, Kotlin and Swift 10 each, 31
  Wellness app tests.

- Wellness's check-in on Today: `checkin.rs` in the core (one per day, the web's rules, saves queued
  by revision, a PostgREST upsert on `portal_checkins` and the 14 newest days pulled; store migration
  3), `save_checkin`, `checkin` and `recent_checkins` in both bindings, and the web's card in its
  words (`WellnessToday`); a sync sends check-ins before memories. 66 core tests, Kotlin and Swift 8
  each, 20 Wellness app tests.

- Item 4 is done: `tool/gen_tokens.dart` also writes Swift tokens for both products (plain Swift,
  SwiftUI colours where SwiftUI exists), with 6 Swift Testing tests against the JSON in `swift-check`,
  run on Linux with Swift 6.4.2.

- Native string resources (item 4): `tool/gen_strings.dart` writes Android `strings.xml` and an Apple
  String Catalog from `dutiva_l10n`. The Wear app's strings now come from the catalogue
  (`InvestLedger`, shared with the phone app); the account count is a plural on both.

## 2026-11-10

- The second binding surface (item 2a): UniFFI with the core called from Kotlin and Swift (6 tests
  each), and a Wear OS client built.

- Android on the Android 17 emulator (x86_64, 16 KB pages): the encrypted database and its
  Keystore-wrapped key checked on the device, and the preview build's flows. Two device-only bugs
  fixed.

- This wiki, and `tool/check_docs.dart`.

- The native pass (AGENTS.md rule 8): rounded native shapes (founder's decision), Portfolio and You as
  a bottom bar or Cupertino tab bar on phones and a rail on wide windows, adaptive dialogs, switches
  and segmented controls, predictive back, swipe to remove a memory, haptics, edge-to-edge system
  bars. 32 app tests.

- The Invest app's Memories screen: reviews, Tally's drafts, kept memories with their consent and
  device-only state, an undoable removal, revoke-all, in the web's words where it has them; 11 widget
  tests. On the emulator it showed three fixes: sheets clear of the navigation bar, selections in
  signal green (not blue), near-square floating buttons.

- The memory engine in `dutiva-core` (feature `memory`, now in both adapters): store migration 2,
  every rule of the spec, an outbox with ordered, idempotent ops, a cursor pull that keeps unsent
  changes, and the Supabase calls written against the Invest draft. 23 new Rust tests, two devices on
  one fake server included.

- Item 8: [ADR-0002](../archive/adr/0002-identity-and-cross-domain-memory.md), accepted. One account per
  product, no server-side link between products, and memory crosses only as a member-carried copy
  through the share sheet; Wellness is never joined with Dutiva Web. Its binding rules are in this
  repo's `AGENTS.md`.

- Item 3: [the memory record spec](../specs/memory-record.md), with draft schemas for Invest and
  Wellness (table, invariants, RLS, consent functions, the context view, backfill and mirror triggers)
  and the device's store. The device draft is checked with SQLite; the Postgres drafts are not run.

- Item 4 for Invest: the design tokens in one JSON source generating Dart and Kotlin, with the brand's
  contrast floor tested; Invest's shared catalogue (common, statuses, error codes, vocabulary) and
  money rules ported into `dutiva_l10n`. The app now shows CA$ amounts, the standing disclaimer, the
  web's sign-in copy, "portfolio" for "book", near-square corners and the fixed status colours.

- The Invest web app takes the native shapes (D37): the four radius tokens in its `tokens.css`, and
  every button, field, panel and sheet moved onto them.

- Quick fixes: four error messages reworded out of retired words (web and native, now caught by both
  vocabulary tests); a failed sync shows as a chip; Invest web's phone lists no longer overflow in
  French; the Invest checkout keeps LF so `npm run check` passes on Windows. 34 app tests.

- ADR-0002's three questions answered: a carried memory shows no origin, only confirmed memories can
  be sent, and Dutiva Web never receives one. Its rules copied into Invest's and Wellness's
  `AGENTS.md`; the core test now checks what a carried copy sends to the server. 35 app tests.

- The memory spec's six questions answered (section 9). The core gives plans and goals a 90-day review
  and picks each product's server tables by domain; the Wellness draft refuses a Mira-proposed
  `pattern`. 52 core tests.

- Item 4 for Wellness: its tokens in `tokens/wellness.json` (the generator now emits one set per
  product, Invest's output unchanged), and its shared catalogue in `dutiva_l10n` (61 strings, the copy
  rule's banned words, sign-in errors). Contrast measured in both themes: two light pairs on
  `surface2` fall short in the web's own palette and are pinned as known gaps.


- `apps/wellness`, the second app: its own store identity, account and encrypted vault
  (`Core::open_wellness`, a sync with no cash ledger, `open_wellness_preview`, in both bindings),
  `wellnessTheme`, invite-only sign-in, Today with the time-of-day welcome and ambient light, What
  Mira knows (proposals, "Still true?", kept, Forget, Teach Mira) and You. 16 app tests; 54 core;
  Kotlin and Swift 7 each.
## 2026-11-09

- The Rust core: the encrypted store (SQLCipher with libtomcrypt, no OpenSSL), money, the cash ledger,
  offline-first sync with Supabase.

- The Flutter Invest app over the core: sign-in, accounts, totals, recording, adaptive phone and
  laptop layouts, en/fr, light and dark.

- The Linux release build launches and creates its encrypted database.

- Cash per currency, month headers, cancelling an untried entry (race-safe against a running sync),
  settings for language and theme.

## 2026-11-08

- The `dutiva-platform` repository, with ADR-0001 (item 1), and the Android build set up for
  Googlebook OS and Chromebooks (arm64-v8a and x86_64).

## 2026-11 (date incomplete)

- June on the device: `core/dutiva-speech` behind `local-voice` — Pocket TTS `english_2026-10`
  (`xn-ptts` @ `7efa269`, `xn` 0.2.11), hash-checked app-private assets, `june-pocket@1`, safety
  refused before the model, English only, no clipped endings, v1 tracks on the written sentence; the
  device check and `local` in `speak_plan`; both bindings; `tool/pocket_voice` builds the asset set
  offline. The app half: `LocalVoice` wired through `MiraSpeaker` with the exact player and lips, real
  `cancel`, `tune` for the listening board, June's files installed debug-only by
  `tool/install_june.dart`, Wellness debug Android builds carrying `local-voice` (arm64
  `+dotprod,+fp16`, x86-64-v2, 16 KB pages). Heard on an x86_64 emulator (≈0.06 audio-s per gen-s, ~1
  GB resident — under real time, as the device check reports); a mid-range arm64 phone, the 18 M
  comparison and the listening test are open.

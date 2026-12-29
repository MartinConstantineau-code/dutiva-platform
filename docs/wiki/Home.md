# Dutiva platform: engineering wiki

## Contents

- [Reading map](#reading-map)
- [Decision orientation](#decision-orientation)
- [Pages](#pages)
- [Detailed implementation pages](#detailed-implementation-pages)
- [The shape of it in one paragraph](#the-shape-of-it-in-one-paragraph)

The native Dutiva platform: one Rust core, one shared Flutter codebase
and thin clients over it for phones, laptops, watches and, later,
headsets. It powers eight independently distributed standalone products:
Wellness, Invest, HR, Careers, Library, Press, Ops and Sentinel. The
repository also carries three transitional imported personal-app
implementations (KindBudget, Nova and standalone GenAI) as consolidation
inputs; they are not core-native products.

This wiki documents **how the platform is actually built**, as of the
code in this repository.

## Reading map

- [`AGENTS.md`](../../AGENTS.md): the rules every change follows.
- [`docs/README.md`](../README.md): what each documentation area is for,
  which kind of truth it carries, and when drafts/plans/evidence must move.
- [ADR index](../adr/README.md): decision truth in numeric order. This is
  the canonical index of all ADRs; do not copy every status into this page.
- [Validation index](../validation/README.md): dated local, disposable and
  production evidence.
- `docs/specs/`: durable product and format contracts. Their own status
  lines say whether they are proposed, partially implemented or implemented;
  see [the memory record](../specs/memory-record.md),
  [Library's `shelf` formats](../specs/shelf-format.md),
  [Library object-only backup format](../specs/library-backup-format.md) and
  [Library synchronization protocol](../specs/library-sync-protocol.md), and
  [Library portable pairing profile](../specs/library-portable-pairing.md).
- Each product's fact sheet for what the product may claim: HR
  `docs/CANONICAL_FACTS.md` in `dutiva-canada/hr`; Invest `docs/FACTS.md`
  in `dutiva-canada/invest`; Wellness `docs/CANONICAL_FACTS.md` in
  `dutiva-canada/wellness`; Press, Ops and Sentinel `docs/FACTS.md` in
  `pr`, `ops` and `cyber-security`. Library has no fact sheet yet, so its
  public page may claim only what [Library app](Library-App.md) says is
  built. Invest is informational tooling, not investment advice.

## Decision orientation

Read [the ADR index](../adr/README.md) for every decision. The usual entry
points are:

- [ADR-0001](../archive/adr/0001-native-platform.md): the shared native platform
  shape and the options it rejected.
- [ADR-0002](../archive/adr/0002-identity-and-cross-domain-memory.md): product
  isolation and member-carried memory.
- [ADR-0005](../archive/adr/0005-local-first.md): the proposed local-first product
  direction.
- [ADR-0018](../archive/adr/0018-one-ai-pattern.md): one assistant pattern across
  device, member-owned and Dutiva-managed execution.
- [ADR-0031](../archive/adr/0031-per-product-cores.md): per-product core surfaces.
- [ADR-0040](../archive/adr/0040-local-first-bring-your-own-cloud.md): the accepted
  post-Supabase backend direction and its target/migration documentation
  package.
- [ADR-0041](../archive/adr/0041-personal-data-storage.md): encrypted SQLite as the
  personal-data store, with live database-file synchronization prohibited and
  backup/recovery before interactive bring-your-own-cloud sync.

An ADR's status is a decision status only. Implementation and production
verification belong in the wiki and validation evidence, not in compressed
summaries here.

When the code and a page disagree, the page is wrong: fix it in the same
change. `dart run tool/check_docs.dart` catches the drift it can detect
(see [Testing](Testing.md)).

## Pages

| Page | What it covers |
|---|---|
| [Architecture](Architecture.md) | Layers, repo layout, Cargo features, threading, how a call travels |
| [Core](Core.md) | `dutiva-core`: shared modules, the `Core` API, money, errors; product rules split into detailed pages |
| [Store and encryption](Store-and-Encryption.md) | SQLCipher with libtomcrypt, the key, schema, migrations, wipe |
| [Sync](Sync.md) | Shared sync invariants: the outbox, ordering, idempotency, cancelling, sessions, the error contract; product behavior split into detailed pages |
| [Bindings](Bindings.md) | flutter_rust_bridge and UniFFI: the two surfaces, type mapping, regeneration |
| [Invest app](Invest-App.md) | The Flutter app: boot, `Book`, `CorePort`, preview mode, settings; screen detail is split out |
| [HR app](HR-App.md) | The HR Flutter app (ADR-0019): the shell, the empty workspace, the statutory estimates from the core, the web app with no share target |
| [Press app](Press-App.md) | The Press Flutter app (ADR-0022): the five destinations, the newsroom's own act, pitches sent from the person's mail |
| [Ops app](Ops-App.md) | The Ops Flutter app (ADR-0023): the five destinations, reach from the membership, the one record form, drafts and invitations handed to the person's mail |
| [Sentinel app](Sentinel-App.md) | The Sentinel Flutter app (ADR-0024): the five destinations, proving ownership, probe policies an admin widens, triage that never resolves |
| [Library app](Library-App.md) | The Library Flutter app (ADR-0028): a testing build that keeps every file on this device, or a compile-time-configured hosted build with encrypted sign-in/device activation and explicit per-item Dutiva sync; the shelf, collections, search, viewers and players, Recently deleted, where the sealed bytes live |
| [Careers app](Careers-App.md) | The Careers Flutter app (ADR-0026): the candidate's board, applications, Claire and profile, the résumé read on the device, the agent set up here and run on the server |
| [Wellness app](Wellness-App.md) | The Wellness Flutter app: its own account and vault, shell/structure, the preview vault; experience and run detail are split out |
| [Wear OS](Wear-OS.md) | The native watch client over UniFFI, and the JVM and Swift checks |
| [Imported personal apps](Imported-personal-apps.md) | The transferred KindBudget, Nova and standalone GenAI source snapshots, their exact pins, operating boundary and unmerged draft-pull-request caveats |
| [Design system](Design-System.md) | `dutiva_design`: tokens, themes, spacing, layout rules |
| [Unifying the look](Unifying-the-Look.md) | The brief for redesigning any app to the shared look (ADR-0017): what to read, what is decided, what is open, the rules, what done means |
| [Internationalization](Internationalization.md) | `dutiva_l10n`: en/fr pairs, placeholders, money and date formats |
| [Mira's voice](Voice.md) | Dictation, read aloud, the voice call and the video call (her lip-synced figure) in Wellness: where speech goes (ADR-0003), the core's rules, `dutiva_voice`, `dutiva_mira`, the app |
| [Carrying memories](Carrying-Memories.md) | One memory from one Dutiva app to another, by the member's hand: the core's rules, `dutiva_carry`, the shared words, each app's screens |
| [Memory and AI](Memory-and-AI.md) | The memory record and cloud inference: device/core and backend implementations, with live rollout verification mixed |
| [Backend](Backend.md) | Shared current Supabase backend truth and validation/deployment boundaries; product backend behavior is split into detailed pages |
| [Build and toolchain](Build-and-Toolchain.md) | Versions, machine setup, every build, running on emulators |
| [Testing](Testing.md) | What is tested where, fakes, the preview book, the pre-commit gate |
| [Roadmap](Roadmap.md) | Current implementation state, next work, blockers and known gaps; completion history is in validation evidence |


## Detailed implementation pages

The largest references are split by ownership. The parent page keeps the
shared contract and orientation; these pages carry the product or
screen-level detail.

- Core product rules: [Wellness](Core-Wellness.md),
  [Invest](Core-Invest.md), [HR](Core-HR.md), [Press](Core-Press.md),
  [Ops](Core-Ops.md), [Sentinel](Core-Sentinel.md),
  [Careers](Core-Careers.md), [Library](Core-Library.md), and
  [assistant autonomy](Core-Assistant-Autonomy.md).
- Backend product detail: [Library](Backend-Library.md),
  [Press](Backend-Press.md), [Ops](Backend-Ops.md),
  [Sentinel](Backend-Sentinel.md), [Invest](Backend-Invest.md),
  [Wellness](Backend-Wellness.md), and
  [HR/Careers](Backend-HR-Careers.md).
- Sync product detail: [Sentinel](Sync-Sentinel.md),
  [Invest](Sync-Invest.md), [HR/Careers](Sync-HR-Careers.md),
  [Ops](Sync-Ops.md), [Press](Sync-Press.md), and
  [Wellness](Sync-Wellness.md).
- App detail: [Invest screens](Invest-App-Screens.md),
  [Wellness experience](Wellness-App-Experience.md),
  [Wellness Mira/data controls](Wellness-App-Mira-Data.md), and
  [running Wellness](Wellness-App-Running.md).

## The shape of it in one paragraph

`dutiva-core` (Rust 2024) owns everything that must behave the same on
every device: an encrypted SQLite store (SQLCipher with libtomcrypt, no
OpenSSL), fixed-precision money, the cash ledger, and offline-first sync
with Supabase through an ordered outbox with idempotency keys. Two thin
adapters expose the same API: `flutter_rust_bridge` for the Flutter apps
(iOS, Android, Googlebook OS and Chromebook through the Android build,
Linux) and UniFFI for native Swift and Kotlin clients (watchOS, Wear OS,
visionOS, Android XR). The apps render and collect input; they never
compute a balance or a rule. Every user-facing string is an en/fr pair,
every colour a semantic token, and every screen adapts from a phone to a
laptop window.

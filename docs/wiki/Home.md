# Dutiva platform: engineering wiki

This is the detailed reference for the same documentation system as [Understanding Dutiva](../README.md). Start there to explore by subject, or use this page when you need the implementation, tests and engineering details.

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

For current product names and their earlier engineering identifiers, use the [product naming decision](../brand/product-names.md).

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
- Product claims follow the [main product guides](../README.md#our-products), current decisions, code and dated evidence in this repository. Preserve existing legal wording until reviewed. External fact sheets are retired, not current authority. Invest is informational tooling, not investment advice.

## Decision orientation

Read [the ADR index](../adr/README.md) for every decision. The usual entry
points are:

- [ADR-0043](../adr/0043-platform-public-surface.md): platform shape,
  client/core boundaries and public web surface.
- [ADR-0044](../adr/0044-experience-accessibility.md): shared design,
  bilingual experience and cognitive accessibility.
- [ADR-0045](../adr/0045-local-first-storage-backend.md): encrypted local-first
  storage, exact synchronization and portable backend capabilities.
- [ADR-0046](../adr/0046-identity-privacy-security.md): product isolation,
  accountless/pairing-first identity, privacy and security boundaries.
- [ADR-0047](../adr/0047-ai-speech-autonomy.md): AI execution, speech,
  models and deterministic action authority.
- [ADR-0048](../adr/0048-pricing-cost.md): zero-cost deployment configuration,
  optional paid convenience, and entitlement boundaries.
- [Backend target](../architecture/backend/architecture.md): integrated explanatory backend direction (not current implementation).
- Product decision records [ADR-0049](../adr/0049-wellness.md) through
  [ADR-0056](../adr/0056-product-consolidation.md): product-specific scope,
  exceptions and consolidation boundaries.

An ADR's status is a decision status only. Implementation and production
verification belong in the wiki and validation evidence, not in compressed
summaries here.

When the code and a page disagree, the page is wrong: fix it in the same
change. `dart run tool/check_docs.dart` catches the drift it can detect
(see [Testing](Testing.md)).

## Pages

Product labels below use official names first and retain earlier engineering names for recognition.

| Page | What it covers |
|---|---|
| [Architecture](Architecture.md) | Layers, repo layout, Cargo features, threading, how a call travels |
| [Core](Core.md) | `dutiva-core`: shared modules, the `Core` API, money, errors; product rules split into detailed pages |
| [Store and encryption](Store-and-Encryption.md) | SQLCipher with libtomcrypt, the key, schema, migrations, wipe |
| [Sync](Sync.md) | Shared sync invariants: the outbox, ordering, idempotency, cancelling, sessions, the error contract; product behavior split into detailed pages |
| [Bindings](Bindings.md) | flutter_rust_bridge and UniFFI: the two surfaces, type mapping, regeneration |
| [Dutiva Investissement (Invest)](Invest-App.md) | The Flutter app: boot, `Book`, `CorePort`, preview mode, settings; screen detail is split out |
| [Dutiva Personnel (HR)](HR-App.md) | The HR Flutter app (ADR-0051): the shell, the empty workspace, the statutory estimates from the core, the web app with no share target |
| [Dutiva Communication (Press)](Press-App.md) | The Press Flutter app (ADR-0052): the five destinations, the newsroom's own act, pitches sent from the person's mail |
| [Dutiva Gestion (Ops)](Ops-App.md) | The Ops Flutter app (ADR-0053): the five destinations, reach from the membership, the one record form, drafts and invitations handed to the person's mail |
| [Dutiva Contrôle (Sentinel)](Sentinel-App.md) | The Sentinel Flutter app (ADR-0054): the five destinations, proving ownership, probe policies an admin widens, triage that never resolves |
| [Dutiva Archive (Library)](Library-App.md) | The Library Flutter app (ADR-0055): a testing build that keeps every file on this device, or a compile-time-configured hosted build with encrypted sign-in/device activation and explicit per-item Dutiva sync; the shelf, collections, search, viewers and players, Recently deleted, where the sealed bytes live |
| [Dutiva Économie](Economie-App.md) | The Économie Flutter app shell: accountless local-first exact money, the four restored Today/Activity/Goals/Coach destinations, honest previews and the browser-persistence seam |
| [Dutiva Carrières (Careers)](Careers-App.md) | The Careers Flutter app (ADR-0051): the candidate's board, applications, Claire and profile, the résumé read on the device, the agent set up here and run on the server |
| [Dutiva Santé (Wellness)](Wellness-App.md) | The Wellness Flutter app: its own account and vault, shell/structure, the preview vault; experience and run detail are split out |
| [Wear OS](Wear-OS.md) | The native watch client over UniFFI, and the JVM and Swift checks |
| [Imported personal apps](Imported-personal-apps.md) | The transferred KindBudget, Nova and standalone GenAI source snapshots, their exact pins, operating boundary and merged-source-pull-request caveats |
| [Design system](Design-System.md) | `dutiva_design`: tokens, themes, spacing, layout rules |
| [Unifying the look](Unifying-the-Look.md) | The brief for redesigning any app to the shared look (ADR-0044): what to read, what is decided, what is open, the rules, what done means |
| [Internationalization](Internationalization.md) | `dutiva_l10n`: en/fr pairs, placeholders, money and date formats |
| [Mira's voice](Voice.md) | Dictation, read aloud, the voice call and the video call (her lip-synced figure) in Wellness: where speech goes (ADR-0047), the core's rules, `dutiva_voice`, `dutiva_mira`, the app |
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
  [Careers](Core-Careers.md), [Library](Core-Library.md),
  [Économie](Core-Economie.md), and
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

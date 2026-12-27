# Dutiva platform: engineering wiki

The native Dutiva platform: one Rust core, one shared Flutter codebase
and thin clients over it for phones, laptops, watches and, later,
headsets. It powers eight independently distributed standalone products:
Wellness, Invest, HR, Careers, Library, Press, Ops and Sentinel.

This wiki documents **how the platform is actually built**, as of the
code in this repository. Read it alongside:

- [`AGENTS.md`](../../AGENTS.md): the rules every change follows.
- [ADR-0001](../adr/0001-native-platform.md): why the platform is shaped
  this way and the options it rejected. Measurements and implementation
  evidence are in
  [the validation record](../validation/0001-native-platform-spike.md).
- [ADR-0002](../adr/0002-identity-and-cross-domain-memory.md)
  (accepted): one account per product, no server-side link between
  products, and memory crosses only when the member carries it.
- [ADR-0003](../adr/0003-voice-processing.md) (accepted, amended
  2026-11-12): where a member's voice is processed, and that nothing of
  it is stored.
- [ADR-0004](../adr/0004-voice-sources.md) (proposed): where Mira's
  voice comes from, one contract for every source, the same voice on the
  device before the server. The core/app/server pieces are implemented;
  recordings, hosting secrets and device listening verification are not
  done.
- [ADR-0005](../adr/0005-local-first.md) (proposed): local-first.
  Offline is whole, safety never needs the network, Mira thinks on the
  device first, and the server is pay-per-use in Canada. Not built.
- [ADR-0006](../adr/0006-who-pays.md) (proposed): who pays. Free on
  the device with a small daily server allowance, a paid subscription
  for heavy server use, and safety never paid for. Not built.
- [ADR-0007](../adr/0007-wellness-social-first.md) (accepted
  2026-11-17): Wellness is one therapeutic social product. One person
  with a private face and a handle; four places (Home, Talk, Story,
  You) the same on every surface; trained listeners; the crisis check
  in every composer; the record as the member's whole history; and a
  design bar every screen is held to. The four places are built;
  listeners, trust levels and the wider record are not.
- [ADR-0008](../adr/0008-web-apps.md) (accepted 2026-11-17): each app
  is also a web app, a progressive web app built from the same Flutter
  app and the same core compiled to Wasm, with parity as the rule and
  the browser's limits as the only exceptions. Wellness first, then
  Invest. Wellness's is live at `wellness.dutiva.ca/app`; Invest's is
  not built.
- [ADR-0010](../adr/0010-wellness-home-grove.md) (proposed
  2026-11-19): Home is redrawn around the grove, after the founder's
  concept recording. Built on today's data: the welcome card, Mira's
  corner, "Your grove", the composer card, the post header and the
  caught-up card. Public counts, a check-in counter, five places and
  post tags are listed there as open decisions, not built.
- [ADR-0011](../adr/0011-wellness-open-signup-ai-invite.md) (accepted
  2026-11-19): anyone may sign up for Wellness; its cloud AI (Mira's
  server turns, the server voice, embeddings, bot replies) stays
  invite-only, decided on the server; safety is never invite-only; a
  member's own local model is allowed.
- [ADR-0012](../adr/0012-wellness-own-model-own-storage.md) (accepted
  2026-11-19): Mira on the member's own model (a private address only;
  the talk kept in the vault; a crisis turn never reaches it), and
  their words where they choose: synced, this device only, or their own
  server, with the technical parts folded away.
- [ADR-0014](../adr/0014-wellness-own-voice.md) (accepted 2026-11-21):
  a member may give Mira their own voice service, on their own
  computer or in the cloud with their own key (OpenRouter, OpenAI),
  kept in the vault and sent only to that provider; two switches,
  her voice and her ears; never a safety reply. Amends ADR-0006,
  decision 6, and AGENTS.md rule 5, for speech only.
- [ADR-0016](../adr/0016-wellness-mind-on-the-phone.md) (accepted 2026-11-21):
  Mira's mind on the member's phone: Gemma 4 E2B downloaded once from a
  pinned Hugging Face revision and checked by SHA-256, run by LiteRT-LM
  behind a token on `127.0.0.1`, used by the core as the member's own
  model (ADR-0012) with no core change. Android, phones with 6 GB.
- [ADR-0013](../adr/0013-invest-steadying.md) (proposed 2026-11-20):
  Invest keeps every feature and steadies hard days: a daily check-in,
  plan first on a drop, "Sleep on it", fewer reasons to keep looking,
  and Tally on the core's crisis rule. Drawn in the prototype
  (`docs/prototypes/invest-calm.html`); not built.
- [ADR-0009](../adr/0009-wellness-feels-social.md) (proposed
  2026-11-18): Wellness looks and feels like a social network. The
  mainstream feed's form (the check-in row, For you and Following,
  profiles, following) without its hooks: no public counts, For you
  ranked on the device from the member's private topics, the private
  journey woven into the member's own feed, and a clear end. Designed
  in [the social feed spec](../specs/wellness-social-feed.md), awaiting
  sign-off. Phases 1–5 are built in the Flutter app and core: the two
  tabs and post actions, private moments, today's check-in row, quiet
  profiles and following, composer audience, topics and saved shelves,
  and the member's feed settings.
- [ADR-0017](../adr/0017-one-shared-look.md) (accepted 2026-11-22):
  one shared look across every Dutiva app and site, from one shared
  token base under one set of role names; a product adds only its
  accent, its own roles and its title face. A shared look is never
  shared infrastructure. Invest's role names and dark moss, one green,
  the platform's font, Invest's web on the calm palette. Not built.
- [ADR-0019](../adr/0019-hr-press-ops-sentinel-native.md) (accepted
  2026-11-22): HR, Press, Ops and Sentinel become Flutter apps in this
  repo, each product repo keeps only its own backend, the HR repo ends
  up holding only HR, Press, Ops and Sentinel start on fresh Supabase
  projects, and no app ships a demo in any build (a demo lives on a separate test or
  landing site). Not built.
- [ADR-0020](../adr/0020-hr-native-workspace.md) (accepted
  2026-11-22): HR's whole workspace native, HR modules only, at full
  parity before it ships; HR keeps its Supabase project; the core caches
  an organization's records and syncs them; the React workspace retired
  at cutover. Being built: sign-in, the door, people, cases, tasks,
  policies, compliance, notifications, Ellis.
- [ADR-0022](../adr/0022-press-native.md) (accepted 2026-11-23):
  Dutiva Press native and self-serve for any organization, its own
  Supabase project, the specs' domain kept with the core holding its
  rules, Paige on ADR-0018, the newsroom as plain HTML outside the app.
  Being built over a fake.
- [ADR-0024](../adr/0024-sentinel-native.md) (accepted 2026-11-23):
  Dutiva Sentinel native and self-serve for any organization, its own
  Supabase project, the specs' checks, gate and findings kept with the
  core holding their rules, five destinations, Vigil on ADR-0018 at the
  top of every page, tier-2 port scans only on addresses proven by a
  file challenge. Built through step 5 over a fake.
- [ADR-0023](../adr/0023-ops-native.md) (accepted 2026-11-23):
  Dutiva Ops native and self-serve for any organization, its own
  Supabase project, the specs' modules kept with the core holding their
  rules and exact amounts, five destinations (finance and governance
  meet under Entities), Helm on ADR-0018 at the top of every page.
  To be built over a fake.
- [ADR-0025](../adr/0025-one-marketing-site.md) (accepted 2026-11-23):
  one marketing site, dutiva.ca, for every product, in its own repo
  (`dutiva-canada/website`): static HTML from a small Dart generator, no
  scripts or trackers, the shared tokens, each product's fact sheet
  enforced by tests, Press, Ops and Sentinel marked in development. Built;
  dutiva.ca's cutover waits on its list.
- [ADR-0021](../adr/0021-hr-advisor-ai.md) (accepted 2026-11-22): HR's
  Ellis on ADR-0018: all three places to think, the server decides
  what `dutiva` sees, a local model sees only the conversation, and a
  crisis turn gets HR's fixed reply and 988 on every place.
- [ADR-0026](../adr/0026-careers-native-app.md) (accepted 2026-11-23):
  the candidate portal becomes Dutiva Careers, `apps/careers`, on HR's
  project and accounts with its own core domain `careers`; the public
  job board stays crawlable HTML; Claire on ADR-0018 with the crisis
  rule; the job-search agent stays on the server; an export added; the
  HR app's applications inbox built first. Steps 0 to 4 built: the
  inbox in Hiring, the core's `careers` domain in both bindings, and the
  app with Claire, the tools and the agent; the cutover (step 5) prepared.
- [ADR-0027](../adr/0027-one-project-app-subdomains.md) (accepted
  2026-11-24): the marketing site moves here as `site/` with HR's public
  pages; one Vercel project serves every domain; each app on its own
  subdomain at `/app` (`hr.`, `careers.`, `invest.`, `wellness.`,
  `press.`, `ops.`, `sentinel.dutiva.ca`); Ops, Press and Sentinel require
  their live backends.
- [ADR-0028](../adr/0028-library-native-app.md) (accepted
  2026-11-24): Dutiva Library, `apps/library`, a private vault for a
  person's own documents, books, films, music and photos; its own
  product and project; end-to-end encrypted in 1 MiB chunks, so the
  server holds ciphertext only; search, thumbnails and playback on the
  device, no transcoding; synced or this-device-only items; no sharing
  or public links in v1; files in Backblaze B2 Canada East, accounts in
  Supabase Canada; 5 GB synced free. Built: `shelf@1`, the core's
  `shelf` domain and `apps/library` as a testing build (every item on
  this device), seen in Chrome. Not built: the project, sync, a second
  device, the recovery code; encrypted playback measured in Chrome, not
  yet on a phone.
- [ADR-0029](../adr/0029-shelf-compression-dedup.md) (accepted
  2026-11-24): `shelf@2`, compress then encrypt: content-defined chunks
  with a sealed manifest, deduplication inside one library only (keyed
  chunk ids), zstd per chunk with recompaction while charging, JPEG to
  JPEG XL restored bit for bit, every transform checked before the
  original is let go; nothing lossy; the allowance counts what is
  stored; no claim without its benchmark. Step 1 measures real
  libraries with `tool/shelf_bench.py`.
- [ADR-0030](../adr/0030-shared-model-store.md) (accepted
  2026-11-25): one copy of each model per device, shared by every
  Dutiva app: a content-addressed store for pinned public model files
  only, every file hash-checked by every app before it loads; Android
  through a signature-permission provider, iOS and macOS through a
  models-only App Group, desktop folders, the web through
  `models.dutiva.ca`; on by default with an off switch. Amends
  ADR-0018 decision 9 and ADR-0002 decision 5 for model files only.
- [ADR-0031](../adr/0031-per-product-cores.md) (proposed
  2026-11-26): each app builds only its own product's core: one product
  feature per app, the bridge split per product, `preview` out of
  release builds, per-product facades with both adapters generated from
  them, and the production Dart stand-in cores retired now that Ops,
  Press and Sentinel have live backends.
- [ADR-0032](../adr/0032-web-vault-key-on-the-passkey.md) (proposed
  2026-11-26): in the browser, the vault's key opens only with the
  passkey (WebAuthn PRF). Unlocking never makes a passkey. Invest has
  an opt-in preview of the browser vault wrapping.
- [ADR-0034](../adr/0034-assistant-autonomy.md) (proposed
  2026-11-26): how much each assistant may do, chosen by the person:
  `off`, `suggest` (the default), `prepare` (proposals to approve) or
  `act` (routine actions within limits, logged and undoable); a ceiling
  per kind of action (money, sending and records never run alone;
  verdicts stay suggestions); organizations set a ceiling for members.
- [ADR-0035](../adr/0035-sign-in-and-consolidation.md) (proposed
  2026-11-28): one opt-in Dutiva sign-in as an identity layer, not a
  data merge; product records stay in per-product projects, a personal
  suite is rejected, a Press/Ops/Sentinel business suite is left as a
  separate product-boundary question, and pairwise product identifiers
  plus privacy/legal review gate any implementation.
- [ADR-0036](../adr/0036-invest-calls.md) (proposed 2026-12-01):
  Invest makes calls on the holder's own book, at the internal tier
  only: what to buy (Tally researches, every claim cited), where to hold
  it (the Charter's placement rules), when to enter (staged tranches on
  trend) and exit (thesis break, trailing line, cap), how much (A6 caps),
  orders still waiting for a yes, and a track record on every call.
  [Plan](../plans/invest-calls.md); not built.
- [ADR-0039](../adr/0039-post-quantum-cryptography.md) (accepted
  2026-12-24): post-quantum migration is hybrid, never solo substitution:
  Library device transfer uses hybrid X25519 + ML-KEM-768, and Sentinel's
  managed signing migrates toward hybrid Ed25519 + ML-DSA-65.
- [ADR-0040](../adr/0040-local-first-bring-your-own-cloud.md) (proposed
  2026-12-26): local-first backends and bring-your-own-cloud. The encrypted
  local vault becomes the center, backend services become replaceable
  capabilities, member/organization-controlled cloud is first-class, managed
  databases are constrained coordination infrastructure, and Supabase becomes
  one adapter rather than the architecture. Not accepted or built.
  [Backend architecture package index](../backend/README.md).
- [ADR-0018](../adr/0018-one-ai-pattern.md) (accepted 2026-11-22):
  one AI pattern for every assistant. `dutiva`, `device` or `own`; the
  core builds every turn; safety before any model; local conversations
  in the vault; one device package behind one local address; one
  settings screen shape. Not built.
- `docs/specs/`: specs for what is designed but not built, such as
  [the memory record](../specs/memory-record.md) and
  [Library's `shelf` formats](../specs/shelf-format.md).
- Each product's fact sheet for what the product may claim:
  `docs/FACTS.md` in the Invest repo, `docs/CANONICAL_FACTS.md` in the
  Wellness repo. Invest is informational tooling, not investment advice.

When the code and a page disagree, the page is wrong: fix it in the same
change. `dart run tool/check_docs.dart` catches the drift it can detect
(see [Testing](Testing.md)).

## Pages

| Page | What it covers |
|---|---|
| [Architecture](Architecture.md) | Layers, repo layout, Cargo features, threading, how a call travels |
| [Core](Core.md) | `dutiva-core`: modules, the `Core` API, money, errors |
| [Store and encryption](Store-and-Encryption.md) | SQLCipher with libtomcrypt, the key, schema, migrations, wipe |
| [Sync](Sync.md) | The outbox, ordering, idempotency, cancelling, sessions, the error contract |
| [Bindings](Bindings.md) | flutter_rust_bridge and UniFFI: the two surfaces, type mapping, regeneration |
| [Invest app](Invest-App.md) | The Flutter app: boot, `Book`, `CorePort`, screens, preview mode, settings |
| [HR app](HR-App.md) | The HR Flutter app (ADR-0019): the shell, the empty workspace, the statutory estimates from the core, the web app with no share target |
| [Press app](Press-App.md) | The Press Flutter app (ADR-0022): the five destinations, the newsroom's own act, pitches sent from the person's mail, the fake it is built over |
| [Ops app](Ops-App.md) | The Ops Flutter app (ADR-0023): the five destinations, reach from the membership, the one record form, drafts and invitations handed to the person's mail, the fake it is built over |
| [Sentinel app](Sentinel-App.md) | The Sentinel Flutter app (ADR-0024): the five destinations, proving ownership, probe policies an admin widens, triage that never resolves, the fake it is built over |
| [Library app](Library-App.md) | The Library Flutter app (ADR-0028): a testing build that keeps every file on this device, or a compile-time-configured hosted build with encrypted sign-in/device activation and explicit per-item Dutiva sync; the shelf, collections, search, viewers and players, Recently deleted, where the sealed bytes live, the fake it is built over |
| [Careers app](Careers-App.md) | The Careers Flutter app (ADR-0026): the candidate's board, applications, Claire and profile, the résumé read on the device, the agent set up here and run on the server, the fake it is built over |
| [Wellness app](Wellness-App.md) | The Wellness Flutter app: its own account and vault, Today, what Mira knows, the preview vault |
| [Wear OS](Wear-OS.md) | The native watch client over UniFFI, and the JVM and Swift checks |
| [Design system](Design-System.md) | `dutiva_design`: tokens, themes, spacing, layout rules |
| [Unifying the look](Unifying-the-Look.md) | The brief for redesigning any app to the shared look (ADR-0017): what to read, what is decided, what is open, the rules, what done means |
| [Internationalization](Internationalization.md) | `dutiva_l10n`: en/fr pairs, placeholders, money and date formats |
| [Mira's voice](Voice.md) | Dictation, read aloud, the voice call and the video call (her lip-synced figure) in Wellness: where speech goes (ADR-0003), the core's rules, `dutiva_voice`, `dutiva_mira`, the app |
| [Carrying memories](Carrying-Memories.md) | One memory from one Dutiva app to another, by the member's hand: the core's rules, `dutiva_carry`, the shared words, each app's screens |
| [Memory and AI](Memory-and-AI.md) | The memory record and cloud inference: device/core and backend implementations, with live rollout verification mixed |
| [Backend](Backend.md) | The current product Supabase backends, what the core calls, and their validation/deployment boundaries |
| [Build and toolchain](Build-and-Toolchain.md) | Versions, machine setup, every build, running on emulators |
| [Testing](Testing.md) | What is tested where, fakes, the preview book, the pre-commit gate |
| [Roadmap](Roadmap.md) | What is done, what is next, what is waiting on something |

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

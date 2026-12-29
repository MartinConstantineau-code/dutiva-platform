# Testing

Dutiva checks product rules, app screens and shared components at the level that owns each behavior. Local tests and tests against a live service are different kinds of evidence. See [validation records](../validation/README.md) for actual results.

## Build and test modes

A test passing does not mean a service has launched. These are different ways to run Dutiva:

| Mode | What it means |
|---|---|
| Ordinary configured app | Uses its own real core and configured service. Offline behavior varies by product; see [Sync](Sync.md). |
| Missing service settings | Santé (unless its own server is selected), Investissement, Personnel, Carrières, Communication, Gestion and Contrôle stop ordinary startup with a configuration message; they do not silently switch to a simulated account. |
| Deliberate preview | Santé and Investissement have explicit preview paths using sample data rather than a signed-in account. Preview is not the normal missing-configuration fallback. |
| Archive local vault | Archive opens a real device vault without hosted settings or a paired portable endpoint. A testing notice does not mean its files are fake. |
| Injected test core | Widget tests can supply an in-memory substitute for the core. It exercises screens and selected rules, not production authentication, encryption or network delivery. |
| Live verification | A dated test of a named deployed environment and scope; see the [validation register](../validation/README.md). |

More technical details: startup branches are in [Wellness](../../apps/wellness/lib/main.dart), [Invest](../../apps/invest/lib/main.dart), [HR](../../apps/hr/lib/main.dart), [Careers](../../apps/careers/lib/main.dart), [Library](../../apps/library/lib/main.dart), [Press](../../apps/press/lib/main.dart), [Ops](../../apps/ops/lib/main.dart) and [Sentinel](../../apps/sentinel/lib/main.dart). The product test folders inject substitutes independently of these startup branches.

## More technical details

## Contents

- [Build and test modes](#build-and-test-modes)
- [Where each thing is tested](#where-each-thing-is-tested)
- [Live backend launch checks](#live-backend-launch-checks)
- [The core](#the-core)
- [The app](#the-app)
- [The shared packages](#the-shared-packages)
- [On a device](#on-a-device)
- [Names against a real project, without an account](#names-against-a-real-project-without-an-account)
- [The docs check](#the-docs-check)
- [Before committing](#before-committing)

Back to [Home](Home.md). Each rule is tested once, in the layer that
owns it: domain rules in Rust, screens in Dart, the bindings in the
languages that use them.

## Where each thing is tested

| Layer | Tests | Against |
|---|---|---|
| `dutiva-core` | 640 Rust tests with `--all-features` (2026-11-24; on Linux, after `tool/fetch_libjxl.sh`, since `shelf_jxl` builds libjxl) | A fake `Remote`, an encrypted in-memory store, temporary files, and a corpus of odd images (`src/fixtures/shelf_*`) |
| `dutiva-jxl` | 2 Rust tests | libjxl refusing what isn't a JPEG, and pixels encoded with their size checked; the round trips are the core's |
| `dutiva-speech` | 23 Rust tests (16 run without the model, 7 asset-backed tests ignored) | The engine's text, ending and track without the model; `DUTIVA_POCKET_ASSETS=<dir> cargo test -p dutiva-speech --features local-voice,dutiva-core/wellness -- --ignored` runs the real model and June's voice state through the whole contract |
| Store migration 2 | `core/dutiva-core/src/migrations/check_0002.py` | SQLite: every memory constraint accepts and refuses what it should |
| Invest app | 191 Flutter tests (`apps/invest/test`) | `FakeCore`, an in-memory `CorePort`; malformed-number copy and the header-only realized-gains export boundary included |
| Invest browser preview | `tool/invest_browser_preview_matrix.sh`, in non-quick full gates | A rebuilt debug-only preview in Chromium, Firefox and WebKit: browser-accessible copyable text and the realized-export date-line/currency drill in Pacific/Kiritimati and Pacific/Pago_Pago; synthetic offline preview data, not release or production evidence |
| Invest signed browser export | `bash tool/backend_checks_local.sh invest-browser-export` | A rebuilt signed-in release-WASM browser in Chromium, Firefox and WebKit against disposable loopback PostgreSQL/PostgREST: exact date-line export inclusion/refusal with per-fill currency and exactly one realized-export RPC per click; synthetic fixture data, not a Supabase project or production evidence |
| Wellness app | 595 Flutter tests (`apps/wellness/test`) | Its own `FakeCore` and a scripted ear, voice, player, speech parts, call and lip line (`fake_speech.dart`): sign-in, memories and carrying them, Mira's voice (dictation, read aloud, voice replies, the call; June's voice: her recording, the server, a line that fails to captions with its note, a safety reply never on the server (the server's mark; with no recording, the platform voice or captions), a pack with no approved recipe, the pace), her figure and the video call (its greeting, captions, layouts at large text, reduced motion), `MiraSpeaker` on its own (`mira_speaker_test.dart`: each source, the deadlines, the pace), the recorded pack's index over a tiny fixture (`voice_pack_test.dart`), a crisis turn (the fixed line and the 9-8-8 card at once, offline and on, the unsent message and its resend, the thread window, the 911 variant, the dial), the check-in, the journal and the Sunday letter, Your record, Your data, Mira, the field guide, pauses, practices, paths, the community with notes, photos, edits, appeals and live updates, the library and the Knowledge Centre, and the app lock, no ledger |
| Library app | 157 Flutter tests (`apps/library/test`) | `FakeCore` (sealing as the identity) over in-memory files: every place at phone and laptop sizes, in English and French, light and dark, the testing notice and the key's notice; a file kept, opened, edited (a refusal in words), saved as a copy, deleted and brought back; kinds, a file this device can't open, a book by chapter with where it was left off, collections and their names, search, Recently deleted, settings, hosted sign-in/device activation, inventory, rename and revocation in both languages and themes, revoked-registration recovery, interrupted exact registration, incompatible-device activation copy, inventory failure retry, hosted object sync/repair/recompaction and ledgered-missing-chunk completion orchestration, object-only backup publication, expired incomplete-prefix cleanup and first-run restore orchestration, pinned copyable backup failure visibility without history movement, first-run failure auto-scrolling respecting reduced motion and backup-unit wrapping, self-serve hosted erasure completion/server/device/key-incomplete/refusal/uncertain-retry/bilingual confirmation and signed-in unregistered-device erasure, and sizes and times in each language |
| `dutiva_files` | 7 tests (`packages/dutiva_files/test`) | Owner-only exact file/string/stream writes, no-replace refusal, owner-only directory creation and exclusive directory creation |
| Owner-only file filesystem | `packages/dutiva_files/tool/filesystem_test.py`, in non-quick full gates | Disposable loop-mounted ext4/vfat evidence: exact owner-only writes, syscall-observed no-replace publication and fsync ordering, a hidden-existing-target race, vfat fail-closed behavior, and ext4 disk-full cleanup |
| Native vault restore filesystem | `tool/vault_snapshot_blockdevice_test.py`, in non-quick full gates | Disposable loop-mounted ext4/vfat evidence: exact vault bytes/mode, no-replace restore, vfat fail-closed behavior, disk-full cleanup, interrupted-restore retry, and preservation of an existing vault |
| `dutiva_vault` | 6 tests (`packages/dutiva_vault/test`) | Native vault filename validation, database/WAL/SHM/journal quarantine without replacement, confirmed bilingual device recovery failure behavior, and reboot only after quarantine succeeds |
| `dutiva_carry` | 2 tests (`test/dutiva_carry_test.dart`) | The inbox over a stand-in channel: what arrives waits until taken, once |
| `dutiva_voice` | 28 tests (`packages/dutiva_voice/test`) | The voice detector (a phrase, a click, the length limit), the fallback ear, and the channel to the device (word starts and the PCM player included: parts, heard time, cancel and stop, caps) |
| `dutiva_design` | 103 tests (`packages/dutiva_design/test`) | Both products' generated tokens, Mira's palette (day and evening rooms), Invest's theme, a page footer appearing without losing scroll position, a too-tall footer scrolling instead of consuming the page, and footer focus never taking unscrollable keyboard scrolling |
| `dutiva_mira` | 191 tests (`packages/dutiva_mira/test`) | The rig against goldens recorded from the prototype's `rig.js` (`test/goldens`), the generated art, the painter, and the figure at phone and laptop sizes, both rooms, under reduced motion, small boxes and a keyboard |
| `dutiva_l10n` | 49 tests (`packages/dutiva_l10n/test`) | Both ported catalogues (Wellness's check-in, Mira, field guide, practices and community included), Invest's native ledger strings, and the formatters |
| Kotlin bindings | 33 JUnit 5 tests (`apps/invest-wear/core-check`) | The real core and its preview book, on the JVM, a file kept in Library (sealed, opened, found, and refused under another library key), the crisis rule (self, others and benign cases, the thread window, `think_source`), the speaking plan, the safety mark on a call, the pack's recipe check, exact speech (the fixture stream, a WAV made on the device, refusals), exact lip lines of one and two sentences, and the assistant's later, fewer-like-this, unmute, weekly day and HR ceiling calls |
| Swift bindings | 33 Swift Testing tests (`bindings/uniffi/swift-check`) | The real core, on Linux; the same Library file, crisis rule, speaking plan, safety mark, recipe check, exact speech, exact lip lines and assistant calls as Kotlin |
| Swift tokens | 6 Swift Testing tests (`swift-check`, `DesignTokenTests`) | Both products' generated Swift tokens against their JSON |
| Wear app | 4 unit tests (`MoneyTest.kt`) | Plain Kotlin |
| Docs | `tool/check_docs.dart` | The wiki and the code |
| Product feature composition | `tool/check_product_features.sh`, including `tool/remote_feature_parity_test.py` | Each product umbrella compiles alone; the real Supabase adapter's method gates match the `Remote` trait so a product build cannot silently fall back to an offline default. The script's `shared` and per-product shards are the same units CI runs in parallel |
| Cross-product isolation | `tool/check_cross_product_isolation.py`, `tool/cross_product_isolation_test.py` and `tool/test_cross_product_browser_isolation.py` | Source-controlled Android/iOS/browser container boundaries plus a real-browser vault namespace probe: unique Android/iOS application ids, no shared user/keychain/app-group entitlement, product-scoped browser vault and service-worker namespaces |
| The assistant | `tool/check_assistant.dart` | Every app draws the shared assistant pieces and words each action the core can propose |
| Generated tokens | `tool/gen_tokens.dart --check` | The token source and its outputs |
| Mira's art | `tool/gen_mira.dart --check` | The art generators and palette, and `packages/dutiva_mira`'s generated art |
| French to review | `tool/fr_review.dart --check` | The list of French a reviewer still has to approve (`docs/review/french.md` and `.csv`) is current with the catalogues and the apps |
| Generated strings | `tool/gen_strings.dart --check` | The catalogue and the native string resources; each entry's placeholders match its declared arguments in both languages |
| Pronunciation export | `tool/gen_pronunciation.dart --check` | The core's pronunciation data (`core/dutiva-core/src/data/pronunciation.json`) and the export the server reads (`core/dutiva-core/export/pronunciation.json`); a Rust test compares them too |
| Crisis export | `tool/gen_crisis.dart --check` | The core's crisis data (`core/dutiva-core/src/data/crisis.json`) and the export the server will read (`core/dutiva-core/export/crisis.json`); the cases' answers come from the Rust rule itself (the `crisis_cases` example) and a Rust test reads the export back |
| Exact speech fixtures | `speech::tests` in `dutiva-core` | `src/fixtures/speech_tracks.json` and `speech_stream.ndjson`: tracks and stream lines the server must produce and the core accepts, and lines the core refuses, each with its code; `speech_line.json`: the stream's two parts placed on one line of two sentences (each sentence's start, each part's words on the line, the caption revealed in order) |

## Live backend launch checks

The following is dated evidence, not a current deployment inventory. Later deployment records can change its outstanding items; check the [validation register](../validation/README.md) before repeating these claims.

2026-11-28 — Press, Ops and Sentinel each have a separate Supabase
project in `ca-central-1`, migrations `0001`–`0008` applied in order,
their edge functions deployed, email one-time-code auth pointed at the
app's `/app` address, and scheduler secrets in Vault. The security
advisors show no security findings. Two synthetic accounts per product
signed up, created an organization, invited and claimed the second
account, and saved the organization ceiling as an admin while a member's
update changed no row. Press accepted a seeded pending memory suggestion
through live `press-ai` and removed it through `forget-memory`; Ops's
manual sweep returned `ok` and wrote run
`d2e30ed0-0755-47b0-a0ab-e9ea593cb855`; Sentinel's probe gate refused an
unverified asset with `not_verified` and wrote its audit rows. Every
synthetic account, organization and row was removed afterwards.

Still not proven live: a real model-provider round trip (the provider
keys/routing are not configured), a feed/prompt-driven Press sweep row,
a positive Sentinel probe against a publicly verifiable asset, and a
complete Sentinel manual sweep (the direct smoke timed out after the
Vault-backed invocation was accepted). The web apps compile with their
project URL and publishable key embedded; production deployment of the
combined site is blocked until the [single-repository web cutover gaps](Roadmap.md#known-gaps) are resolved.

2026-11-28, round-2 confirmation — the three projects were checked
against their merged backend trees under `backends/`. Press, Ops and Sentinel each
report migrations `0001`–`0008`; every expected function is deployed;
`press-desk-daily`/`press-desk-feeds`, `ops-sweep` and
`sentinel-bot-daily` are scheduled; email one-time-code auth points at
each app's `/app` address; autoconfirm is off; and the security advisors
return no warning or error findings. Sentinel still has one performance
advisor warning (`multiple_permissive_policies` on `sentinel_watch`),
carried into the round-2 advisor item. The required live sign-in check
still waits for Martin's test account/inbox, so item 1 is confirmed
operationally but not closed.

## The core

The Rust tests are named for the rule they hold:

- **Money:** accepts plain and localized amounts; refuses what a ledger
  cannot hold; server decimals stay exact.
- **Store:** a wrong key does not open the file, and no plaintext
  reaches the disk; the cipher is SQLCipher with libtomcrypt; migrations
  are idempotent.
- **Ledger:** pending entries project without touching the synced
  balance; a withdrawal cannot overdraw the projected balance; unknown
  accounts and bad amounts are refused; totals add up per currency and
  never across; only an untried pending entry can be cancelled; rejected
  entries stop counting and can be dismissed.
- **Sync:**
  - an offline deposit reaches the server once;
  - a lost response is retried with the same id and not double-posted;
  - a refused entry keeps its reason and does not block the rest;
  - offline stops the queue in order;
  - an expired token is renewed mid-sync;
  - another person signing in starts from nothing;
  - a cancelled entry never reaches the server;
  - an entry cannot be cancelled while it is being sent;
  - an entry whose send failed cannot be cancelled;
  - a wrong code signs nobody in.
- **Supabase:** error codes come from any body shape (a database rule's
  `P0001` included); sessions parse with either expiry field.
- **Memory, on the device** (`memory.rs`, 15):
  - what the member types is confirmed, consented and queued;
  - bad memories are refused;
  - a device-only memory never queues or reaches the assistant;
  - a carried copy arrives with no consent;
  - a draft stays out of context until confirmed, and declining deletes
    it everywhere;
  - forgetting an unsent memory leaves nothing to send, while forgetting
    a synced one erases it and queues the tombstone;
  - a pull keeps unsent edits and consent, and a server tombstone
    removes the memory and its queue;
  - moving a memory to the device gives it a new id;
  - review and expiry take a memory out of context;
  - plans and goals get a 90-day review, other kinds none;
  - each product's memory calls use its own table prefix;
  - revoke-all, `memory_deleted`, and sign-out wiping memories.
- **Memory sync, two devices on one fake server** (`api.rs`, 8):
  - a memory reaches every device, and a delete erases the server's text
    and reaches every device;
  - edits on two devices merge per field, and a consent withdrawal
    sticks;
  - a model draft waits for the member;
  - a lost response resends with no duplicate, and a forget after a
    tried send still tells the server;
  - a device-only memory never reaches the server;
  - the pull pages through more than 500 changes.

  The fake follows the Invest draft's rules: duplicate creates ignored,
  tombstones final, consent only on confirmed memories, a server clock
  on every write.
- **Safety** (`safety.rs`, 10): the whole recall set the server's
  `detectCrisis` answers — self-harm and harm-to-others, English and
  French, and the benign cases — through `crisis_signal`; the
  obfuscations (zero-width characters, leetspeak, spaced letters, curly
  apostrophes; `988` left alone); the normalization steps one by one,
  including where JavaScript's `\S` and Rust's whitespace split differ
  (NEL, Unicode separators); the French right-boundary rule in code;
  `thread_crisis`'s window; `think_source` never giving a model a
  crisis turn; empty and very long input and a fuzz pass over arbitrary
  UTF-8; and the export read back, case for case.
- **Preview:** the preview book runs every local rule and stays offline.

The fake server in `api.rs` keeps a real balance and applies each
`op_id` once, as the real one must. It accepts only the code `123456`,
and it can be scripted to fail the next sends, apply a send but lose the
response, rotate the access token (to force a renewal), or **pause** a
send. The cancel test uses the pause: it holds a send open on one thread
while the test tries to cancel on another.

Run them on Linux, with every feature, so the preview tests run too:

```bash
cargo test -p dutiva-core --all-features
```

## The app

Widget tests drive the **whole app** (`InvestApp`) over `FakeCore`: two
CAD accounts, RRSP and TFSA, with one pending deposit on the TFSA. The
fake can be told to fail a cancel and counts sync calls. `pumpApp` sets
the window size, theme, language and preview flag.

Every screen is checked:

- **At phone size** (400 by 860) and **laptop size** (1280 by 800).
- **In English and French.**
- **In light and dark.**

A new screen gets the same treatment.

Groups today: the preview book; the account list (totals in CA$, both
languages, dark, the standing disclaimer on the ledger and at sign-in);
the ledger (month headers in both languages, the cancel flow, a cancel
the sync beat, the record sheet staying above the keyboard, the two-pane
laptop layout); settings (switching and remembering language and theme,
sign-out confirming first, unknown stored values); memories:
- Memories opened from settings, with the waiting count;
- accepting and dismissing a draft, and answering "still true?";
- adding a device-only memory;
- editing the words and withdrawing Tally's access;
- removal both undone and let through;
- revoke-all after confirming;
- a refused memory saying why;
- French, dark, on a laptop (the form is a dialog);
- the form staying above the keyboard and clear of a navigation bar.

Native feel:
- a phone gets a bottom bar and a laptop window a rail;
- tapping the current tab returns it to its first screen;
- each tab keeps its place;
- iOS gets the Cupertino tab bar, sliding segmented control and alert
  dialog (`debugDefaultTargetPlatformOverride`);
- a memory swiped away goes when not undone;
- before sign-in, the settings sheet still offers language.

`FakeCore` holds four memories (one from Tally, one typed, one draft,
one due for review) so every section shows.

`strings_test.dart` scans every pair in `lib/strings.dart` against
Invest's vocabulary and checks that EN and FR carry the same
placeholders, and that sign-in, legal and status words come from the
ported catalogue.

## The shared packages

- **`dutiva_design`** holds the brand's contrast floor in both themes
  (text and status colours 4.5:1 on every rung, control borders 3:1,
  labels on fills 4.5:1), checks the maths against the two ratios
  `BRAND.md` publishes, and checks the status map, the native rounded
  corners, motion at most 150 ms, and that the theme carries the tokens.
  For Wellness it measures the floor the web states (text, accent and
  clay 4.5:1 on every surface, edges 3:1, button labels 4.5:1) in both
  themes, with the two known light gaps pinned exactly.
- **`dutiva_l10n`**:
  - every ported pair has both languages and the same placeholders;
  - all 127 common strings and every error message pass Invest's
    vocabulary;
  - the disclaimer carries the phrases Invest's `FACTS.md` requires;
  - server and GoTrue codes map to sentences;
  - Wellness's 61 strings avoid the copy rule's banned words (the two
    standing notices aside), keep the notices' hedges in both languages,
    and use the typographic apostrophe in French;
  - plurals work;
  - money is never a bare `$` in either language, and exact decimals
    are never rounded.

Conventions:

- **Build expected French amounts with `formatMoney`.** They contain
  narrow no-break spaces that look like plain ones.
- **Find buttons by type and label** (`find.widgetWithText(FilledButton,
  ...)`), since a label like "Cancel entry" can appear on two buttons.
- **Avoid `tester.pageBack()` in French tests.** It looks for the English
  "Back" tooltip; tap `find.byType(BackButton)` instead.
- **Check that a regression test fails without its fix** before relying
  on it.

## On a device

Widget tests cannot catch everything: the keyboard covering the record
sheet showed up only on the Android emulator. Before calling a screen
done, run the preview build on an emulator or a device
([Build and toolchain](Build-and-Toolchain.md#running-on-an-emulator)).

Device results:

- **2026-11-27, Android 17 emulator, Library debug:** with the app closed,
  WorkManager ran the look against the same encrypted library, the quiet
  low-importance notification said only that a suggestion waited, and tapping
  it opened the waiting suggestions.
- **2026-11-27, Android 17 emulator, Ops release testing build:** the
  assistant's settings showed “Sync while the app is closed” disabled with
  “Not available in this testing build: it needs the server.”, hid the
  quiet-word switch, and `dumpsys jobscheduler` had no Ops job. A server-backed
  look could not be checked: Ops has no backend project or test account.
- **2026-11-27, Android 17 emulator, Press and Sentinel release testing
  builds:** each showed the same disabled switch and testing notice, hid the
  quiet-word switch, and had no WorkManager job. Server-backed looks could
  not be checked: neither product has a backend project.
- **2026-11-27, Android 17 emulator, Invest release:** with a synthetic
  account, the assistant's settings offered both switches at “Do the legwork
  for me”, Android asked for notification permission, WorkManager registered
  `invest.sync`, and a forced closed-app worker ran in a fresh process to
  `SUCCESS`. After malformed request URIs were fixed, explicit sync and the
  closed worker both completed the live server sequence, including
  `invest_goals` and the four trades endpoints, with expanded selects and no
  misleading offline state. No notification was posted: the account had no
  suggestion and producing one needs portfolio, Charter, check-up or decision
  seeding. Upload of a newly-created offline Invest write was not proven.
- **2026-11-27, Android 17 emulator, Wellness release:** with a synthetic
  account, both switches were offered, Android asked for notification
  permission, WorkManager registered `wellness.sync`, and a forced closed-app
  worker ran to `SUCCESS`. The worker's live server reads completed through
  check-ins, guide data, habits/logs, journal entries and health items. Mira
  posted exactly one quiet low-importance private notification (“Mira left
  something for you, whenever you like.”), with no suggestion content; a
  second look neither duplicated nor updated it. Upload of a newly-created
  offline Wellness write was not proven.
- **2026-11-27, Android 17 emulator, HR release:** with a synthetic
  organization, both switches were offered, Android asked for notification
  permission, WorkManager registered `hr.look`, and forced closed-app workers
  ran in fresh processes to `SUCCESS`. Two tasks created offline through the
  UI were absent server-side before the closed worker and present after it.
  Hart posted exactly one quiet low-importance private notification
  (“A suggestion is waiting for you.”), with no suggestion content; a second
  look neither duplicated nor updated it. After malformed embedded selects
  were fixed, foreground and closed-background sync proceeded through every
  formerly failing table and the misleading “You are offline” notice did not
  appear.
- **2026-11-27, Android 17 emulator, Careers release:** with a synthetic
  candidate, both switches were offered, Android asked for notification
  permission, WorkManager registered `careers.look`, and a forced closed-app
  worker ran in a fresh process to `SUCCESS` with live server reads through
  candidate profiles, public job postings, agent settings and external
  applications. Sign-in used the approved synthetic admin-auth setup after
  Supabase rate-limited ordinary email sending. No notification was posted:
  the account had no awaiting generated application package, and producing
  one needs profile, job and agent seeding. Write replication was not proven.
- **2026-11-27, iPhone 17 simulator, iOS 26.5, HR and Library debug:** HR
  installed and launched, rendering the build's truthful “no Dutiva HR server
  set” notice. Library's normally signed simulator build opened its encrypted
  store to the empty shelf and key notice; an unsigned (`--no-codesign`)
  simulator build could not use the keychain (`errSecMissingEntitlement`,
  -34018). All eight apps' debug iOS device builds completed without code
  signing. Neither a BGTaskScheduler run nor the notification-permission flow
  was observed; this build has no server account to sign in to, and iOS
  chooses when refresh tasks run.
- **2026-11-27, Android 17 emulator, HR, Ops, Press, Sentinel, Careers and
  Library release icons:** each app installed and showed its own launcher icon
  in light and dark system modes (maple leaf, helm, page, lantern, briefcase
  and shelf); themed monochrome icons stayed distinct, and cold launches
  showed the app mark over the shared light or dark page rather than the
  default blank screen. On API 37 the splash badge is Android's circular
  system shape; the pre-31 rounded-mark path was not exercised there.

## Names against a real project, without an account

A fake server cannot catch a misspelt table, column or function. The
real project can, with no account and no data written, using only the
public key the web app ships:

- **Tables and columns:** `GET /rest/v1/<table>?select=<columns>&limit=0`
  with the key as `apikey` and bearer. A missing column answers `42703`,
  a missing table `PGRST205`; a correct one answers `200 []` (row-level
  security hides every row from an anonymous caller).
- **Functions granted only to members:** `POST /rest/v1/rpc/<name>` with
  the core's parameter names. Correct names answer `42501` (permission
  denied, so the function never runs); wrong ones `PGRST202`.

On 2026-11-11 every table, column and review-desk function the Wellness
core uses answered as present on Wellness's project. Edge functions
(`mira-chat`, `portal-embed`) need a member's token, so they are checked
only with a signed-in run.

## The docs check

`dart run tool/check_docs.dart`, from the repository root, fails when:

- **A link breaks:** a relative Markdown link in `docs/` points at a file
  that does not exist.
- **A page is missing from the index:** a wiki page is not linked from
  `Home.md`.
- **The parity rule breaks:** a public `Core` method in `api.rs` is
  missing from the Flutter adapter or the UniFFI adapter, or from
  [Core](Core.md).
- **A core module is undocumented:** a module in `core/dutiva-core/src`
  is not named in [Core](Core.md).
- **An error kind is undocumented:** a `CoreError` variant is not named
  in [Core](Core.md).
- **The documentation system drifts:** an ADR is missing from the canonical
  ADR index or its status disagrees, a long wiki page lacks Contents,
  current-truth backend ownership wording regresses, a plan/spec/backend/brand/design
  document lacks controlled Status metadata, or a validation record is missing
  from the validation index. `python3
  tool/gen_validation_index.py --check` verifies that the generated
  validation index is current.

## Before committing

Product-local work should start with the scoped gates rather than the full
sweep: `tool/gates_app.sh <product>` for one app,
`tool/gates_backend.sh <product>` for one backend, and
`tool/gates_member.sh <workspace-member>` for one Flutter app/package. The
full matrix below remains the shared-change and release sweep.

From [`AGENTS.md`](../../AGENTS.md):

```bash
cargo fmt --check && cargo clippy --all-targets -- -D warnings && cargo test
dart format --set-exit-if-changed lib test   # per app or package; width 100
flutter analyze && flutter test              # per app or package
dart run tool/check_docs.dart
python3 tool/gen_validation_index.py --check
dart run tool/gen_tokens.dart --check
dart run tool/gen_strings.dart --check
dart run tool/gen_pronunciation.dart --check
dart run tool/gen_crisis.dart --check
dart run tool/fr_review.dart --check
```

The required `core-regressions` job executes the core library tests with
all product features and the seeded preview when core or Cargo inputs
change, even when the full local Rust and Flutter runner is not enabled.
It does not replace the full device, binding and browser release matrix.
On the optional local runner, `gates-rust` owns workspace-wide Rust checks
while `gates-rust-features` runs the shared foundation/aggregate shard and
product composition shards as independent matrix jobs. Product-specific
bridge inputs skip unrelated product shards; shared core or workspace input
runs them conservatively.

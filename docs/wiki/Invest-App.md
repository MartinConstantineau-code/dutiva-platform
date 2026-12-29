# Invest app

[Lire le survol en français (à réviser)](../fr/Invest-App.md)

## Overview

**Dutiva Investissement** is the [current product name](../brand/product-names.md). The implementation reference below retains the earlier name, Invest, used by the code and existing app strings.

**Purpose.** Investissement helps people understand their portfolio and record financial activity.

**What you can do.** See holdings and changes, record cash and trades, check in about money, review investments, manage your Charter and use Tally’s suggestions. See [the screens](Invest-App-Screens.md#screens).

**Your information and choices.** See [your data](Invest-App-Screens.md#your-data), [sign-in](Invest-App-Screens.md#sign-in) and [Tally](Invest-App-Screens.md#tally) for choices and limits.

**Availability and limits.** It is informational tooling, not investment advice. Sign-in is invite-only. The app includes the later redesign features, not just the initial portfolio and check-in screens. Full parity with every former web feature and live release readiness are not established by this reference.

For shared information boundaries, see [Privacy and security](../README.md#privacy-and-security). For other shared topics, return to [Understanding Dutiva](../README.md). For deeper product rules, see [the detailed product reference](Invest-App-Screens.md).

## More technical details

## Contents

- [Overview](#overview)
- [More technical details](#more-technical-details)
- [Files](#files)
- [Boot](#boot)
- [`CorePort` and `Book`](#coreport-and-book)
- [Tally's suggestions](#tallys-suggestions)
- [The app lock](#the-app-lock)
- [Failures into words](#failures-into-words)
- [Formatting](#formatting)
- [Preview mode](#preview-mode)
- [On the web](#on-the-web)
- [Icons and assets](#icons-and-assets)

Back to [Home](Home.md). Dutiva Invest's Flutter app (`apps/invest`,
package `dutiva_invest`, application id `ca.dutiva.invest`). It runs on
iOS, Android (also the Googlebook OS and Chromebook build) and Linux.
The five-tab redesign (Today, Portfolio, Check-ups, Tally, Your plan) includes the money check-in and steadying settings ([ADR-0050](../adr/0050-invest.md)), portfolio, trades, check-ups, Charter, account forms and Tally. The [historical plan](../archive/plans/invest-native.md) records successive implementation phases, including phases 9 and 10. Use the [screen reference](Invest-App-Screens.md) for current feature detail, rather than the phase numbers as a release checklist.

Detailed split pages:

- [Invest-App-Screens](Invest-App-Screens.md)

## Files

| File | What it holds |
|---|---|
| `lib/main.dart` | Boot: preferences, the key, opening the core, `InvestApp`, the signed-in or signed-out root. |
| `lib/core_port.dart` | `CorePort`, the app's whole view of the core, and `RustCore`, the real one. |
| `lib/book.dart` | `Book`, the one `ChangeNotifier` every screen reads. |
| `lib/home_shell.dart` | The signed-in app: Today, Portfolio, Check-ups, Tally and Your plan, as a bottom bar (Cupertino on iOS) or a rail on wide windows, each tab with its own stack. Tally's tab carries the count waiting for the holder unless counts are hidden. |
| `lib/assistant.dart` | Tally's suggestions in Invest's words (`investLook`) for the shared screens of `dutiva_assistant` (ADR-0047): an approved reminder opens Check-ups or the Charter, an approved draft sale opens Trades. |
| `lib/today_screen.dart` | Today: the money check-in ("How do you feel about money today?") and its answer, the one next step and one check-up question at a time inside the day's budget, then the portfolio's value, what changed overnight and the reference cards; focus mode keeps the tab to what needs an answer. |
| `lib/portfolio_view.dart` | The portfolio as both tabs draw it: Today's value card, Portfolio's top (value, against what was paid, cash apart, the trend with the index in words), the self-contained holding cards and their density-controlled detail, what changed overnight, and the trend chart. |
| `lib/amounts.dart` | `shownMoney`: an amount, or "Amount hidden" when the core says to hide amounts today. Every amount on Today and in Portfolio goes through it. |
| `lib/your_data.dart` | Your data on Your plan: a copy of everything handed to the share sheet as a dated JSON file, and erasing the account after the platform's question. |
| `lib/charter_builder.dart` | Writing the Charter: the ten articles (a list on phones, beside the article on wide windows), each article's fields bound to the core's draft by path, the figures under them, what each part becomes, what is left (`lintLine`), and Tally's interview on an article. |
| `lib/charter_screen.dart` | The Charter: its state, drop lines, rules, the annual review, a waiting risk edit, signing a draft and the decision log; Your plan's `CharterCard` and Today's `DropCard`. |
| `lib/tally_thinks.dart` | Where Tally thinks: the shared screen (`dutiva_device_ai`'s `WhereItThinks`) in Invest's words, over the book (ADR-0047 and ADR-0050). |
| `lib/tally_screen.dart` | Tally: the review inbox and memories, conversations, a conversation with the composer (reactions, undo, proposals), the crisis card (`CrisisCard`), and the inbox to accept or dismiss proposals. |
| `lib/idea_details.dart` | Curated detail rows for idea and extraction cards, including expectation inputs, the rough price-implied shadow and dated evidence inputs. |
| `lib/calibration_report.dart` | The internal Calls screen's expectation-calibration inspection card: it renders the server's opaque research-only report envelope bilingually and never recomputes or activates it. |
| `lib/trades_screen.dart` | Trades: every trade from draft to done in its group, a trade's sheet (record it, approve it, sleep on it, cancel it; the Charter's pause), drafting one, recording a past trade, a dividend or a split, the watchlist, recurring contributions, "what if prices moved?" and this year's gains as a CSV; Portfolio's `TradesCard`. |
| `lib/checkups_screen.dart` | Check-ups: the triage above the detailed cards; writing a check-up; the detailed card with the server's status and the reason in words, its structure, check-up questions to answer (Yes, No, Not sure yet) with how each is measured, to add, change or remove (a reached one asks why), and its history (`CheckupHistory`); goals and topics to add, change or remove, alerts to triage and the alert rules (on or off at a switch); and Today's holdings by check-up state (`HeldByStateCard`). |
| `lib/checkups_triage.dart` | Check-ups' holdings triage (the web's D42 structure, adapted to the native shell): one clear next step, state cards that are overview and filters, fixed collapsible needs/waiting/on-track groups, search, compact rows persisted as a preference, progressive disclosure, and rows that open their detailed card inline. |
| `lib/status_chip.dart` | A status in its one fixed colour, shared by Check-ups' rows and detailed cards. |
| `lib/build_stamp.dart` (+ `_web`, `_stub`) | The web build's own stamp, read back from the page's `dutiva-build` meta (stamped by `tool/web_shell.dart`); the server's stamp, fetched fresh past any cache; the reload that runs a newer build. Null and nothing on a device. |
| `lib/update_notice.dart` | The update line at Today's top: once per session the running build's stamp is compared with the server's, and only a real difference shows "A newer version is ready — tap to reload" — a failed fetch never does. |
| `lib/sections.dart` | The scan structure every tab shares (the founder's neurodivergent-friendly organization, 2026-12-08): `SectionLabel` names a chunk, `Disclosure` is a section the holder opens and closes with its count in the header (closed content is not in the tree at all), `CappedList` bounds a list behind a counted "show all". |
| `lib/checkup_forms.dart` | Writing a check-up (`CheckupForm`: the holding, why the holder owns it, its role, kind of bet, normal drop, what must go right, next review and what it isn't betting on; an off-track one asks why it changes), a check-up question with how it's measured (`CheckForm`), a goal (`GoalForm`), a topic (`TopicForm`) and an alert rule (`RuleForm`: its conditions, the holdings it watches, how often it runs, on or off), each a sheet on phones and a dialog when wide (`showInvestForm`); the rewrite reason (`askRewriteReason`). |
| `lib/thesis_text.dart` | A check-up's structure and status in words (the web's `thesis.ts` and `verdict.ts`): each finding as its fix-it line, a check's measure ("Gross margin below 47% · 2 quarters in a row · Results report"), the normal drop, the next review and the status reason shared by rows and detailed cards. |
| `lib/account_form.dart` | Adding an account (its name, at a broker or for practice, CAD or USD) and renaming one. |
| `lib/headlines.dart` | Headlines: Today's `HeadlinesCard`, a holding's list (`showHoldingNews`: a sheet on phones, a dialog when wide), the shared `NewsList` (days, rows, folded price stories, more and fewer, the paywall line, muted sources), and Your plan's `MutedSources`. |
| `lib/plan_screen.dart` | Your plan: steadying (the check-in on or off, hide amounts, delete my check-ins), appearance, language, display preferences, the lock, background sync, account, the core's version, the running build's stamp and the disclaimer. |
| `lib/adaptive.dart` | Native behaviour per platform: `confirm` dialogs, `AdaptiveChoice` segmented controls, `Feel` haptics. |
| `lib/sign_in.dart` | Email, then the emailed sign-in link or the email's code typed by hand. |
| `lib/incoming_links.dart` | The emailed sign-in link opening the app on a phone or tablet (App Links, Universal Links), through `app_links`. |
| `lib/ledger_screen.dart` | Portfolio: sync status, the portfolio's top and holdings, then the cash ledger (accounts, totals, each account's ledger, entry actions, adding and renaming an account). |
| `lib/record_sheet.dart` | The record form: a bottom sheet on phones, a dialog on wide windows. |
| `lib/memories_screen.dart` | Memories: reviews, Tally's drafts, kept memories, and the add and edit form. |
| `lib/carry_screens.dart` | Sending a memory to another Dutiva app, and the screen for one that arrived ([Carrying memories](Carrying-Memories.md)). |
| `lib/settings.dart` | Appearance, language, holding display density and group visibility, the six shared sensory/attention settings, their shared controls, and the sign-in screen's settings sheet. |
| `lib/failures.dart` | Every failure as one sentence. |
| `lib/strings.dart` | Every string the app shows, through `S`: ported catalogue entries where the web says the same thing, native-only pairs otherwise. |
| `lib/web_core.dart` | The book in the browser: opens the core through `dutiva_web`'s `openWebVault`, its vault named `invest` ([On the web](#on-the-web)). |
| `lib/web_lock*.dart` | The app lock in the browser: a passkey (`web/passkey_lock.js`). |
| `web/` | The web app's page, manifest, offline shell, icons and scripts ([On the web](#on-the-web)). |

Money and date formatting comes from `dutiva_l10n`
([Internationalization](Internationalization.md#money-and-dates-formatmoney-formatmonth-formatwhen-formatday-formatpct)).

## Boot

`main()`:

1. Initializes the bridge (`RustLib.init()`).
2. Reads the theme and language preferences **before the first frame**,
   so the app opens as the member left it. If preferences fail, it uses
   the system's.
3. Starts `_boot()` and shows the app at once. A blank screen covers the
   usual few milliseconds; after 2 seconds it says it is waiting for the
   device's key store, which can happen when the platform asks the
   person to unlock it.

`_boot()`:

- **Preview build** (`--dart-define=DUTIVA_PREVIEW=true`): opens
  `DutivaCore.preview()` and returns a `Book` with `preview: true`.
- **Otherwise:**
  1. Requires `SUPABASE_URL` and `SUPABASE_ANON_KEY` from
     `--dart-define`; without them it shows a configuration error. The
     app never contains server addresses or keys in source.
  2. Reads the 32-byte key from `flutter_secure_storage`
     (`dutiva.invest.db_key.v1`), or creates one with `Random.secure()`
     on first run.
  3. Opens `invest.db` in the application-support directory.

A startup failure logs only its type and message (never keys or book
data) and shows a sentence: configuration, a known `Failure`, or a
generic store error. Missing browser cross-origin isolation uses the shared
unsupported-setup explanation and has no destructive action. A browser vault
opening failure instead uses the shared browser-specific explanation and
offers "Start fresh on this browser", behind a destructive confirmation; it
forgets the browser vault and reloads, so entries not yet synced never reach
the server. A native `StoreLocked` open failure instead offers the confirmed
"Start fresh on this device" quarantine/reboot recovery documented in
[Store and encryption](Store-and-Encryption.md#native-unreadable-copy-recovery).

## `CorePort` and `Book`

**`CorePort`** lists the calls the app needs: sign-in, accounts,
totals, entries, record, cancel, dismiss, last sync time and sync; the
memory record and carrying; steadying (`steady`, `setMoneyFeeling`,
`showAmountsToday`, `setSteadySettings`, `forgetMoneyFeelings`); and the
portfolio (`portfolio`, `valueTrend`, `overnight`); and check-ups
(`checkups`, `answerCheck`, `addCheck`, `removeCheck`,
`setAlertStatus`, `saveCheckup`, `deleteCheckup`, `saveRule`,
`setRuleEnabled`, `deleteRule`); and accounts (`addAccount`,
`renameAccount`).
`RustCore` forwards each to the bridge. Tests use `FakeCore`, an
in-memory implementation, so every screen can be checked in both
languages and themes without the native library ([Testing](Testing.md)).

**`Book`** holds what the screens show: `email`, `accounts`, `totals`,
`lastSyncAt`, `syncing`, the last `syncFailure`, the memories, `steady`
(today as the core's steadying rules see it), the `portfolio`, `trend`
(the last 30 daily values) and `longTrend` (400), what changed overnight
in each language (`overnightIn`), the check-ups in each language as of
now (`checkupsIn`), and a `revision` that
open lists watch to reload. It never computes a balance, and never
decides whether to ask or to hide amounts: `amountsHidden` and the
question come from the core. `today` is the device's calendar day
(`clock` is injectable for tests).

- `signedIn` is `preview || email != null`.
- `record` writes through the core, reloads, then starts a sync without
  waiting.
- `cancel` reloads even when the core refuses, so the screen always
  matches the device.
- `sync` does nothing when signed out or in preview. A request made while
  one runs follows it once rather than being dropped. On `SignedOut` it
  re-reads the email; the book and the queue stay.

The shared `dutiva_sync` triggers sync when connectivity returns, when the
app returns to the foreground, and every 15 minutes while open.

## Tally's suggestions

[ADR-0047](../adr/0047-ai-speech-autonomy.md); the core's `agent.rs` and
`trades.rs` (see [Core](Core-Assistant-Autonomy.md#the-assistants-autonomy)). Once there is
a portfolio, Today asks once how much Tally should do (never in drop
mode, nor in the preview). At "Do the legwork for me" Tally prepares, on
Today: a reminder to answer a check-up's questions (Do it opens
Check-ups), a reminder to look back on a decision (opens the Charter),
cancelling a draft about to end, and, when the Charter is in breach on
one holding, a draft sale back to the limit (Do it drafts it and opens
Trades, where it waits for the holder's OK). Tally never places a trade.
The You tab holds the level, what Tally looks at, pause, Look now and
"What Tally did". What Tally offered in a conversation kept on this
device (a memory to keep, a ticker to watch) waits there too; a watch
approved opens the watchlist's form. With "Sync while the app is closed"
on (Android and iOS), the sync is followed by Tally's look, and "Tell me when a
suggestion waits" (off by default; the system asks first) sends a quiet
notification once per new suggestion, never what it is
(`dutiva_notice`). On an Android 17 emulator the closed worker's live sync
completed; no notification has been posted there because the synthetic
account had no suggestion. `test/assistant_test.dart` drives it, in English and
French, phone and laptop, light and dark, and checks the words against
`bannedIn`.

## The app lock

In You, where the device supports it, the same lock as Wellness's
(`app_lock.dart`, Face ID, fingerprint or passcode through `local_auth`):
asked on launch and whenever the app returns from the background.

## Failures into words

`failureMessage` maps each `FailureKind` to one sentence:

- **What the device itself reports** (invalid amount, overdraft against
  the projected balance, already sent, offline, signed out, a store or
  server failure) reads from `S`. These meanings are native-only: the
  web has no offline queue or device copy.
- **A refusal from the server** (`rejected`, with its code) reads from
  Invest's ported error catalogue through `investErrorMessage(code)`:
  the same sentence the web app shows for that code, with GoTrue's codes
  folded in ([Internationalization](Internationalization.md#invests-catalogue-packagedutiva_l10ninvestdart)).

## Formatting

Amounts are formatted as text by `dutiva_l10n`'s `formatMoney` and never
parsed into a double. A currency is never a bare `$`: `CA$1,234.50` in
English, `1 234,50 $ CA` in French. Months read "November 2026",
"novembre 2026"; dates "Nov 10, 2026, 15:03", "10 nov. 2026, 15 h 03"
([Internationalization](Internationalization.md#money-and-dates-formatmoney-formatmonth-formatwhen-formatday-formatpct)).
Data values use the data face with tabular figures (`dataStyle`), at the
token sizes ([Design system](Design-System.md#type)). Percentages come
from the core rounded and are only given their decimal mark
(`formatPct`: `2.3%`, `2,3 %`); days read "Oct 22, 2026" (`formatDay`).
The trend chart reads the daily values as numbers only to place its
line; every amount it labels is the core's exact text.

## Preview mode

`flutter run --dart-define=DUTIVA_PREVIEW=true` (or the same flag on
`flutter build`) opens the core's preview book: two sample CAD accounts
and a sample portfolio in memory, nobody signed in, no Supabase settings
needed. The app says
so on screen, hides Sync, sign-out, and adding or renaming an account,
and never syncs. Everything else
runs the real core: recording, overdraft, pending, cancelling, totals.
It is for demos and device checks; nothing persists.

## On the web

The same app in the browser, an installable progressive web app
([ADR-0043](../adr/0043-platform-public-surface.md)). The historical redesign plan records the native app taking over the web address on 2026-11-22. The [December 23 deployment record](../validation/site-deploy-2026-12-23.md) records a successful HTTP response at Invest's `/app`, while retaining the existing app build and noting unresolved app-link credentials. Neither that response nor the archived plan proves current feature parity or a fresh deployment of this snapshot.

- **`web/`** is Wellness's shell with Invest's names: the manifest
  ("Dutiva Invest", standalone, `floor` as the page and bar colour,
  `#F7EEDA`; the icons `tool/brand_icons.py invest` draws; the share
  target that receives a carried memory), the page (the browser's bar
  in each theme's `floor`, `#F7EEDA` and `#0F1B14`), the offline shell
  `sw.js` (its caches `dutiva-invest-…`; no push handler, since
  Invest's server sends no web push yet), `vault_store.js`,
  `install.js`, `passkey_lock.js`, `vault_passkey.js` and `boot.js`.
- **The book** is kept between visits as Wellness's vault is, through
  the shared `dutiva_web` (`openWebVault`): the core's encrypted bytes
  in the site's private files, its key wrapped by WebCrypto, one window
  at a time. A second says "Dutiva Invest is open in another window or
  tab" with "Use it here", which takes the vault over; a window opened
  from an emailed sign-in link takes it over at once, since the tab that
  asked for the link stays open on a phone. The window that lost the
  vault makes one best-effort final save (up to 750 ms), then saves
  nothing more and reloads to wait. If the vault itself cannot open, the startup
  error offers the confirmed "Start fresh on this device" recovery above.
- **Passkey vault preview** ([ADR-0046](../adr/0046-identity-privacy-security.md)).
  On a test origin, Invest can use two successful passkey unlocks to
  change the wrapping of the vault's existing key. The encrypted
  portfolio stays in place. Once the key is protected by the passkey,
  the browser asks for it before opening a saved vault after a reload.
- **Your plan** offers "Install Dutiva Invest" where the browser has
  an install prompt, on iPhone or iPad says how to add it from Share,
  and on Android how to install it from Chrome's menu (`InstallCard`,
  the card every app shares from `dutiva_web`); the browser's bar
  follows the theme chosen. Installed, a link to the app opens in its
  window (the manifest's `launch_handler`), and the page neither pulls
  to refresh nor bounces at its edges.
- **`tool/check_pwa.dart`** (in the pre-commit gate) fails if either
  app's `web/` stops being an installable, offline web app: the
  manifest's display, colours, icons and share target, the page's
  scripts and colours, nothing from another origin, and the offline
  shell unstamped and same-origin. It also fails on an icon or favicon
  that is not a real PNG at the manifest's stated size, and on any PNG
  staged in git, in any app or package, that does not start with the
  8-byte PNG signature: a PNG copied through a text path (CRLF turned to
  LF) is stored as it is, since `.gitattributes`' `binary` only stops
  git's own conversion.

```bash
tool/build_web_core.sh invest --dev      # in WSL; preview is a debug-only core feature
cd apps/invest && flutter build web --debug --wasm --no-web-resources-cdn --dart-define=DUTIVA_PREVIEW=true
dart run tool/web_shell.dart invest      # stamps the offline shell; from the repo root
```

`tool/invest_browser_preview_matrix.sh` is the automated browser-evidence
build instead of a manual demo build. It adds the explicit
`DUTIVA_PREVIEW_NOW=2027-01-15T12:00:00` preview clock, rebuilds the current
web core and application, and runs the Chromium/Firefox/WebKit preview matrix.
The fixed clock exists only for that deliberate debug evidence build; normal
preview and production-shaped builds read the device clock.

Serve `build/web` with `Cross-Origin-Opener-Policy: same-origin` and
`Cross-Origin-Embedder-Policy: require-corp`. Seen (2026-11-21, the
preview, the desktop app's browser pane): Today on the real core in
Wasm, cross-origin isolated, the manifest and both theme colours
served. Not yet seen: the offline shell in control (the pane refuses
service workers), installing, Safari, and the app signed in.

## Icons and assets

The launcher icon is the web's favicon, three rising bars in signal green
on deep green: an adaptive icon with a themed variant, and bitmaps for
Android 7 and iOS drawn by `tool/brand_icons.py`. The launch screen is
the app's own background (`void`, `#F4F6F7` and `#06080A`) with the mark,
on Android 12's system splash, a layer list before, and iOS.

Icons in the UI come from `lucide_icons_flutter` only. There is no emoji in the UI
or the copy.

### Typed financial numbers

The core validates thousands grouping before removing separators. Cash permits
only two fractional digits; trade quantities, prices and ratios reject a lone
ambiguous comma such as `1,234`. Use `1234`, `1 234` or `1.234` to make
intent explicit. No malformed grouping is silently rewritten.

Annual realized-gains exports require a server read of the requested year's
sales, bounded by the calendar year of the device's current IANA time zone.
`now` carries the current instant; its numeric RFC 3339 offset does not choose
or override that zone. The screen says so in both languages because the
correct home/travel tax-zone rule is not a decision the app may invent. The
RPC returns one JSON array assembled in one SQL snapshot, so a
PostgREST `max-rows` page cannot silently truncate a year. The server enforces
the 100,000-fill export ceiling before materializing the JSON answer, refusing
`realized_export_too_large`; offline, unavailable-zone or incomplete reads fail
rather than sharing the local cache or a partial CSV. A header-only year says
there is nothing to export instead of opening the share sheet. The seeded
preview remains local-only. CSV fields are escaped. Every server row must keep
its contracted shape before export: exact fixed-precision decimal text, a
positive quantity, nonnegative price/basis, a UTC RFC 3339 timestamp and a
realized gain representable exactly in the core's decimal type. Every row
must also carry a known execution-time `currency`; rows written before the
server preserved that fact export it as explicit null, and null or blank
currency fails closed as `bad_realized_fill` rather than sharing an
unlabeled or partial CSV. The CSV appends `currency` after `filled_at`;
`price`, `avg_cost_at_fill` and `realized_pnl` are in that fill currency,
while cash settlement conversion into the account currency is a separate
ledger concern. Malformed or unrepresentable rows fail closed as
`bad_realized_fill` rather than producing a blank or silently wrong money
cell.

The seeded preview includes one deterministic sale at
`2026-12-31T10:30:00Z`, the first half-hour of 2027 in Pacific/Kiritimati and
still 2026 in Pacific/Pago_Pago. The non-quick full-gates browser matrix opens
the real debug-only preview in Chromium, Firefox and WebKit under both IANA
zones with the explicit preview clock in January 2027. In each engine the
Kiritimati run shares exactly one CSV row and the Pago Pago run instead says
there are no sales and does not share. That is automated browser-engine proof
of the browser `Intl` zone path in the debug preview, not signed-in or
physical-browser evidence.

`tool/invest_browser_signed_export_matrix.sh` is the signed-in release-WASM
counterpart, run through `bash tool/backend_checks_local.sh invest-browser-export`.
It rebuilds the current release web core/application, starts disposable
loopback PostgreSQL/PostgREST infrastructure, signs in through the real browser
UI with the synthetic fixture code, and seeds one sale at the previous year's
UTC date-line instant chosen relative to each browser's own current year. In
Chromium, Firefox and WebKit the Kiritimati run shares exactly one server CSV
row while the Pago Pago run says there are no sales and does not share; each
click is also counted as exactly one `invest_realized_fills_export` RPC through
PostgREST. This is authenticated release-browser integration evidence over
synthetic disposable data, not a Supabase project, physical browser,
installed-PWA or production deployment.

# Invest app

Back to [Home](Home.md). Dutiva Invest's Flutter app (`apps/invest`,
package `dutiva_invest`, application id `ca.dutiva.invest`). It runs on
iOS, Android (also the Googlebook OS and Chromebook build) and Linux.
Today it covers the Portfolio cash ledger: sign-in, accounts, totals,
recording cash, cancelling, and sync.

## Files

| File | What it holds |
|---|---|
| `lib/main.dart` | Boot: preferences, the key, opening the core, `InvestApp`, the signed-in or signed-out root. |
| `lib/core_port.dart` | `CorePort`, the app's whole view of the core, and `RustCore`, the real one. |
| `lib/book.dart` | `Book`, the one `ChangeNotifier` every screen reads. |
| `lib/home_shell.dart` | The signed-in app: Portfolio and You, as a bottom bar (Cupertino on iOS) or a rail on wide windows, each tab with its own stack. |
| `lib/you_screen.dart` | You: memories, appearance, language, account, the core's version and the disclaimer. |
| `lib/adaptive.dart` | Native behaviour per platform: `confirm` dialogs, `AdaptiveChoice` segmented controls, `Feel` haptics. |
| `lib/sign_in.dart` | Email, then the emailed code. |
| `lib/ledger_screen.dart` | Accounts, totals, sync status, each account's ledger, entry actions. |
| `lib/record_sheet.dart` | The record form: a bottom sheet on phones, a dialog on wide windows. |
| `lib/memories_screen.dart` | Memories: reviews, Tally's drafts, kept memories, and the add and edit form. |
| `lib/carry_screens.dart` | Sending a memory to another Dutiva app, and the screen for one that arrived ([Carrying memories](Carrying-Memories.md)). |
| `lib/settings.dart` | Appearance and language preferences, their shared controls, and the sign-in screen's settings sheet. |
| `lib/failures.dart` | Every failure as one sentence. |
| `lib/strings.dart` | Every string the app shows, through `S`: ported catalogue entries where the web says the same thing, native-only pairs otherwise. |

Money and date formatting comes from `dutiva_l10n`
([Internationalization](Internationalization.md#money-and-dates-formatmoney-formatmonth-formatwhen)).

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
generic store error.

## `CorePort` and `Book`

**`CorePort`** lists the twelve calls the app needs: sign-in, accounts,
totals, entries, record, cancel, dismiss, last sync time and sync.
`RustCore` forwards each to the bridge. Tests use `FakeCore`, an
in-memory implementation, so every screen can be checked in both
languages and themes without the native library ([Testing](Testing.md)).

**`Book`** holds what the screens show: `email`, `accounts`, `totals`,
`lastSyncAt`, `syncing`, the last `syncFailure`, and a `revision` that
open lists watch to reload. It never computes a balance.

- `signedIn` is `preview || email != null`.
- `record` writes through the core, reloads, then starts a sync without
  waiting.
- `cancel` reloads even when the core refuses, so the screen always
  matches the device.
- `sync` does nothing while a sync runs, when signed out, or in preview.
  On `SignedOut` it re-reads the email; the book and the queue stay.

The root syncs when the app returns to the foreground
(`AppLifecycleListener.onResume`).

## Screens

The app is built to feel native on each device
([Design system](Design-System.md#native-feel)).

### Navigation

Signed in, the app has two destinations, in the web's words:

- **Portfolio:** the cash ledger.
- **You:** memories, preferences and the account, as on the web's You
  page.

Here is how the shell navigates:

- **On a phone,** a bottom bar: Material 3's navigation bar on Android,
  the Cupertino tab bar on iOS.
- **On a wide window** (840 px and up), a navigation rail at the side.
- **Each tab keeps its own stack,** so the bar stays while you drill
  in, and switching tabs keeps each tab's place.
- **Back** pops within the current tab first (predictive back on
  Android, swipe back on iOS).
- **Tapping the current tab** returns it to its first screen.
- **The You tab carries a badge** with the number of memories waiting.

### Sign-in

Email, then a code, in the web app's words (ported from its
catalogue). Sign-in is invite-only: the server sends codes only to
invited emails (`create_user: false`), and an email with no invitation
gets the web's "This email has no invitation" message. "Use a different
email" goes back a step. The standing disclaimer sits at the foot of the
screen.

### Ledger

- **Phone:** the account list; tapping an account opens its ledger as
  its own page.
- **Wide** (840 px and up: tablet, laptop window, desktop): the list,
  360 px wide, beside the selected account's ledger. The first account
  is selected by default.

The account list shows:

- **A status line:** "Synced just now", "Synced N min ago", or a time;
  "Not synced yet" before the first sync. A sync failure replaces it with
  a pill-shaped chip, not a banner (the brand keeps banners for blocking
  states): outlined and quiet for offline, warning-tinted for anything
  else, gone after the next good sync. The preview build shows a fixed
  banner instead: sample accounts, on this device only, nothing syncs.
- **Cash per currency** across accounts, shown only with two or more
  accounts, with the projected total when entries are pending.
- **Each account** with its balance.
- **Two standing lines:** this records cash moved elsewhere, and Dutiva
  does not move money; then Invest's disclaimer: informational and
  educational tooling, not investment advice, and Dutiva is not a
  registered dealer or adviser (Invest `docs/FACTS.md` requires those
  phrases).

An account's ledger shows the synced balance, the projected one when
entries are pending, and entries grouped under month headers ("November
2026", "novembre 2026"). Each amount carries its sign (`+` in, `−` out).
A pending entry, in the `signal` colour, says it is waiting to sync and,
while it can still be taken back, offers **Cancel entry**, which asks to
confirm first. A rejected entry, in `neg`, shows the server's reason and
offers **Dismiss**. The actions sit under the description, so long
French labels never squeeze it.

The app bar has **Sync** (hidden in preview). Pull to refresh works too,
with the platform's own indicator.

### Record cash

Deposit or withdrawal, the amount (any of the accepted formats, see
[Core](Core.md#money)), and an optional note of up to 200 characters.
Errors show under the field. On a phone the sheet reads the keyboard
height from its own context and scrolls, so the keyboard never covers
the form or the Record button; a widget test opens a simulated keyboard
to hold that.

### Memories

Opened from the **Memories** row at the top of You, which says how many
memories are waiting ("2 waiting"). It is the web app's You page memory
section, in its words (ported to `InvestMemoryText`), over the core's
memory record ([Core](Core.md#memory)).

- **Still true?** Memories whose review date has passed, with **Still
  true** (asked again in 90 days) and **Not anymore** (deleted).
- **Waiting for your OK:** Tally's drafts, with **Accept** (kept, and
  Tally may read it) and **Dismiss** (deleted).
- **The kept memories:** each shows its kind, its source ("Added by
  you" or "From Tally"; a copy carried in from another app reads "Added
  by you", per ADR-0002), its subject (a symbol) and badges:
  - "On this device only";
  - an eye-off icon when Tally can't read it;
  - a clock while a change waits to sync.

  **Stop Tally reading all memories** asks first, then withdraws
  consent from every memory.
- **Add a memory, or tap one to edit:**
  - the words, up to 4,000 characters, with the web's example;
  - the kind: fact, preference, plan or philosophy;
  - **Tally can read this**;
  - **Keep on this device only**, which never syncs and which Tally
    never reads.

  The form is a bottom sheet on a phone (above the tab bar, like every
  sheet in the app) and a dialog on a wide window.
  Its fields scroll, and its buttons stay above the keyboard and clear of
  the system's navigation bar (the record sheet does the same).
- **Send to another app** (in a kept memory's form, never for a draft or
  one kept on this device only): a sheet shows the exact words and names
  Dutiva Wellness, then the share sheet. A memory shared into Invest opens
  "Keep this?": the words in full, a kind, "Keep on this device only", and
  nothing kept until **Keep it** ([Carrying memories](Carrying-Memories.md)).
- **Swipe a memory away,** or tap Remove in its form.
- **Removing is undoable:** the memory leaves the screen at once with a
  "Removed: …" notice and **Undo**, and is deleted only when the notice
  closes without Undo (it times out; it is not left on screen).

### You

The second tab, top to bottom:

- **Memories**, with what is waiting.
- **Appearance:** follow the system, light or dark.
- **Language:** follow the system, English or French.
- **Account,** outside preview: "Signed in as" the email, and **Sign
  out** (in `neg`).
- **The core's version** and the standing disclaimer.

Appearance and language are native segmented controls: sliding on iOS,
Material 3 elsewhere. Signing out asks first in the platform's own
dialog, with Sign out as the destructive action. When entries are
pending it says how many will be lost, with a separate sentence for
exactly one.

Before sign-in there is no tab bar. The sign-in screen keeps a settings
sheet with appearance and language.

Preferences are stored in plain platform preferences
(`shared_preferences`, keys `invest.theme` and `invest.language`), not
in the encrypted book. They hold nothing personal, and they must apply
before the book opens and after sign-out. Values the app does not
understand fall back to the system's.

## The app lock

In You, where the device supports it, the same lock as Wellness's
(`app_lock.dart`, Face ID, fingerprint or passcode through `local_auth`):
asked on launch and whenever the app returns from the background. The
app also syncs every 15 minutes while open.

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
([Internationalization](Internationalization.md#money-and-dates-formatmoney-formatmonth-formatwhen)).
Data values use the data face with tabular figures (`dataStyle`), at the
token sizes ([Design system](Design-System.md#type)).

## Preview mode

`flutter run --dart-define=DUTIVA_PREVIEW=true` (or the same flag on
`flutter build`) opens the core's preview book: two sample CAD accounts
in memory, nobody signed in, no Supabase settings needed. The app says
so on screen, hides Sync and sign-out, and never syncs. Everything else
runs the real core: recording, overdraft, pending, cancelling, totals.
It is for demos and device checks; nothing persists.

## Icons and assets

The launcher icon is the web's favicon, three rising bars in signal green
on deep green: an adaptive icon with a themed variant, and bitmaps for
Android 7 and iOS drawn by `tool/brand_icons.py`. The launch screen is
the app's own background (`void`, `#F4F6F7` and `#06080A`) with the mark,
on Android 12's system splash, a layer list before, and iOS.

Icons in the UI come from `lucide_icons_flutter` only. There is no emoji in the UI
or the copy.

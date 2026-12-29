# Internationalization: `dutiva_l10n`

## Overview

Dutiva apps use Canadian English and Canadian French. Both languages must say the same thing, including the same limits and degree of certainty. New French text that has not been approved must be reviewed before release.

[Understanding Dutiva](../README.md) · [Detailed reference index](Home.md)

## More technical details

Back to [Home](Home.md). Every Dutiva app ships in Canadian English and
Canadian French (`packages/dutiva_l10n`).

## Rules

- **Every user-facing string is an en/fr pair.** No string reaches a
  screen without both languages.
- **Never upgrade a hedge.** EN and FR carry the same hedge strength.
  "Records cash you moved" is not "manages your money"; "points at" is
  not "detects".
- **Reuse the product's catalogue first.** Where the web app already
  says the same thing, the native app uses its ported string, whose
  French is authored.
- **Mark self-authored French.** French written in this repo, not ported
  from an approved catalogue, is marked `[FR self-authored]` where it is
  defined, and needs review before release. Everything a reviewer still
  has to approve is listed, with its English and the screens it shows on,
  in [docs/review/french.md](../review/french.md) (and `french.csv` for a
  spreadsheet). The source list in `tool/fr_review.dart` is authoritative
  for included catalogues and shared/native strings; do not maintain a
  second list here. Regenerate with `dart tool/fr_review.dart`; `--check`
  fails when the output is stale.
- **Follow the product's vocabulary.** Invest retires some words from
  what a holder reads ("book" becomes "portfolio", "thesis" becomes "why
  I own it"); Wellness never uses clinical, surveillance or scorekeeping
  words ("symptoms", "monitor", "streaks"). Tests enforce both.
- **Public claims must match verified implementation and current decisions.**
  Use the product guides, active decisions and implementation evidence in
  this repository; no external fact sheet is current authority. Preserve
  legal wording until reviewed and follow [the product naming reference](../brand/product-names.md).
  See [ADR-0043](../adr/0043-platform-public-surface.md).
- **No emoji** in any string.
- **One way to write it, in every app** (the wording audit, 2026-12-01;
  `tool/check_wording.dart` fails a string that breaks a rule it can
  see):
  - The crisis line is "9‑8‑8", with non-breaking hyphens, in both
    languages and in the core's fixed replies.
  - English uses contractions ("can't", "you're"), except in the legal
    notices (disclaimers), which keep the existing approved words ("is
    not a registered dealer or adviser"). Apostrophes are curly
    (’) in both languages; quotation marks are “ ” in English and « » in
    French.
  - French puts no space before ? ! or ; (colons and « » keep theirs).
  - French is neutral rather than doubled: reword ("à votre rythme",
    "Session ouverte avec…"), use a doublet only when there's no other
    way, and never a point médian.
  - French says "l’application" in a sentence, "compétence" for a
    province or the federal system, "entrevue" for an interview,
    "facultatif" for optional, and "relance" for a follow-up.
  - An app's name is feminine in French ("Dutiva RH est ouverte").
  - Words a person says to an assistant (starters, seeds) use "tu";
    the apps speak to the person with "vous".
  - A line saying what an assistant did names the thing, not a missing
    subject: "« {title} » reporté au {to}", never "A reporté…".
  - Empty lists are plural ("No tasks yet."), field hints say "leave
    blank for today", and an app open in another tab says: "Close it
    there and it opens here."
  - The launcher name (`android/app/src/main/res/values{,-fr}/strings.xml`,
    `app_name`) is each app's `appName`, in both languages.

## The API (`package:dutiva_l10n/dutiva_l10n.dart`)

```dart
class Msg { const Msg(this.en, this.fr); final String en; final String fr; }

const supportedLocales = [Locale('en', 'CA'), Locale('fr', 'CA')];

context.t(S.signOut)                           // the string in the current locale
context.tf(S.codeSent, {'email': email})       // fills {email}
context.isFrench                               // for formatting choices
plural(n, one, other)                          // English singular at 1, French below 2
```

- **`Msg.of(locale)`** returns `fr` for any French locale and `en` for
  everything else. Two `Msg` with the same text are equal.
- **`tf`** replaces `{name}` placeholders. A missing value leaves the
  placeholder visible, so a test catches it.
- **`plural`** picks the singular in English only at 1, and in French
  below 2 ("0 règle", "1 règle", "2 règles").

## Invest's catalogue (`package:dutiva_l10n/invest.dart`)

Ported from the Invest web app (`dutiva-canada/invest`, commit
`d5d0d4e`), entry for entry:

| Part | From the web's | What it holds |
|---|---|---|
| `InvestCommon` | `src/i18n/common.ts`, `common` (127 strings) | Chrome, sign-in, the standing disclaimer, shared feedback |
| `investStatus`, `statusLabel(s)` | `common.ts`, `STATUS_LABEL` (42) | The word for each stored status; unknown ones read as themselves |
| `investErrors`, `investErrorMessage(code)` | `src/i18n/errors.ts`, `CODES` (82), `GENERIC`, `ALIASES` | One sentence per stable server error code |
| `investBannedTerms`, `bannedIn(text, french:)` | `src/i18n/vocabulary.ts` | Words that never reach the screen, and what to say instead |

`investErrorMessage` also folds the GoTrue codes the native core receives
directly (`otp_expired`, `otp_disabled`, `over_email_send_rate_limit`
and others) onto the web's messages; the web app matches those by their
English text instead. Raw server text never reaches the screen.

Screen-specific catalogues (check-ups, Tally, trades) move over with
their screens. Change a ported string in the web catalogue and here
together.

Both vocabulary tests cover the error messages: the web exports its
error and warning tables (`ERROR_MESSAGES`, `WARNING_MESSAGES`) for its
test, and the native test fails on any retired word. The codes keep
their internal names (`thesis_not_found`); only the text a member reads
follows the vocabulary.

## Wellness's catalogue (`package:dutiva_l10n/wellness.dart`)

Ported from the Wellness web app (Wellness repo, commit `995b633`),
the strings a first native Wellness screen needs. Each entry names its
web key beside it.

| Part | From the web's | What it holds |
|---|---|---|
| `WellnessCommon` (41) | `landing.ts` (`brand_name`, `disclaimer`), `portal.ts` | The brand, the standing disclaimer, Mira's 9-8-8 notice, invite-only sign-in, the shell, loading and failure, You's basics |
| `WellnessMemoryText` (20) | `portal.ts` | Mira's "Remember this" proposal, her drawer's memories, You's "What Mira knows" |
| `WellnessMira` (30), `miraBusyLabel` | `portal.ts` at `c04af9f`; the crisis turn's fixed words ported from `mira-chat`'s `safety.ts` (ADR-0047) | Mira's conversation: presence, the empty conversation and its three starters (which speak to Mira in "tu", as the web's do), thinking, slow and busy lines, the composer, Stop, Send, earlier messages, the three failures, the crisis route lines and card and the unsent note (the app speaks to the member in "vous", as its community crisis card does — the server's own route line says "tu"), and "Tell Mira instead" with its starting line |
| `WellnessGuide` (97), `GuideStarter`, `guideSections` | `guide.ts` at `c04af9f`, and `footer_care` from `portal.ts` | The field guide: the page, nine section titles and descriptions, kinds, writing, sharing, "Still true?", day modes, the hard-day card with its fixed 9-8-8 line, Mira's guide lines, and the 26 starter lines with their kind and mode |
| `WellnessArrival`, `WellnessPause`, `WellnessExercise`, `WellnessPaths` (58) | `portal.ts` at `c04af9f`, and `guide_pause_yours` | Mira's greeting fallback and the ways to her and to a pause; the three pauses with their steps and the 9‑8‑8 line; guided practices; paths |
| `WellnessLibrary`, `WellnessLibraryPick`, `WellnessKnowledge` (in `practice.dart`, 114 with the others there) | `portal.ts` (`library_*`, `knowledge_*`) at `c04af9f` | The library: its intro, the pause row's label, reading time, search, themes and what each answers, "Talk this over with Mira", the paired exercise, the pick for the time of day, the Knowledge Centre (areas, sureness, differences, sources; its French self-authored on the web), and the footnote (exempt from the copy rule's word list, as the disclaimer is, since it names what the shelf is not) |
| `WellnessCommunity` (132) | `community.ts` at `c04af9f`, and the community rules as seeded (policy v1) | Rooms, posts and their statuses, writing, search, reporting, the support card for a crisis hold (with its 9‑8‑8 call button), standing notices, the handle with its errors, private notes, photos, sharing a check-in to the square, editing and appeals |
| `WellnessToday` (32), `dailyIndex` | `portal.ts` at commit `c04af9f`; `src/lib/dayPhase.ts` | The check-in on Today: its title and hint, mood and energy as five words each (the French agrees with "humeur" and "énergie"), the seven daily prompts and "Another question", the note's placeholder and Mira hint, Save, Update, the three thanks and the failed save; `dailyIndex` picks the day's prompt as the web does |
| `wellnessBannedTerms`, `wellnessBannedIn(text)` | `supabase/functions/_shared/guide.ts`, `BANNED_TERMS` | The copy rule's words (clinical, surveillance and scorekeeping framing), in both languages |
| `wellnessSignInError(code, verifying:)` | (native) | A GoTrue `error_code` as one of the web's sign-in sentences |

- **All of it is self-authored French.** The web marks its own French
  `[FR self-authored — no design handoff]`, so nothing here is approved
  French yet.
- **The copy rule reaches further here.** The web applies `BANNED_TERMS`
  to the field guide's strings; the native test applies it to every
  Wellness string except the two standing notices, which name what the
  product is not ("not ... treatment", "not a therapist").
- **The notices keep their hedges in both languages:** a test pins
  "self-tracking", "does not provide", "not a crisis service", "not a
  therapist" and 9-8-8 against their French.
- Screen catalogues (today, the guide, the community, practices) move
  over with their screens.

## Locale resolution

`MaterialApp` gets `supportedLocales`, the global Material localization
delegates, and a resolution callback: a French system locale gives
`fr-CA`, anything else `en-CA`. The member can override the system in
You (follow the system, English, French). The choice is stored
outside the encrypted portfolio copy, so it applies before sign-in and
after sign-out ([Invest app](Invest-App-Screens.md#you)).

## Money and dates (`formatMoney`, `formatMonth`, `formatWhen`, `formatDay`, `formatPct`)

Formatted from the core's exact text, never through a double. A currency
is never a bare `$`: a CAD and USD portfolio cannot tell CA$ from US$ by
the glyph (Invest `BRAND.md`).

| | English (en-CA) | French (fr-CA) |
|---|---|---|
| CAD | `CA$1,234.50` | `1 234,50 $ CA` |
| USD | `US$1,234.50` | `1 234,50 $ US` |
| Other currency | `EUR 1,234.50` | `1 234,50 EUR` |
| Negative | `−CA$20.50` | `−20,50 $ CA` |
| Month | November 2026 | novembre 2026 |
| Date and time | Nov 10, 2026, 15:03 | 10 nov. 2026, 15 h 03 |
| Day (`formatDay`) | Oct 22, 2026 | 22 oct. 2026 |
| Percent (`formatPct`) | 2.3% | 2,3 % (a narrow no-break space, U+202F, before `%`) |

`formatPct` takes the core's rounded, unsigned percent as text and only
changes the decimal mark; `formatDay` reads `YYYY-MM-DD` as the date it
names, never shifted by a time zone. Both match the web app's.

- **Spaces:** French groups thousands with a no-break space (U+00A0), as
  fr-CA does, and every space inside an amount is a no-break space, so a
  currency marker never wraps away from its figure.
- **Minus sign:** negative amounts take a true minus sign (U+2212).
- **Other currencies in French:** the web app writes `$ EUR` for a
  non-dollar currency in French; the native formatter writes the code
  alone.
- **Tests** build expected amounts with `formatMoney` or spell the
  no-break spaces out.
- **The Wear client** has the same rules in Kotlin (`Money.kt`), with the
  same test cases.

The core accepts amounts typed either way: `"1 234,50"` and `"1,234.50"`
are both 1234.50 ([Core](Core.md#money)).

## Invest's native strings (`InvestLedger`)

What the native Invest apps say about the cash ledger on the device (the
web has no such screen): cash, account counts, pending entries, the
preview note, quick deposit and withdrawal labels, cancelling, the core's
version, and the failures the device reports itself. All of it is
`[FR self-authored]`. The phone app's `S` points at these entries, and the
watch reads the same ones through generated resources, so the two say the
same thing. `accountsOne` and `accounts` are a plural pair, read with
`plural()`.

## Native clients

Kotlin and Swift clients read the same catalogue through generated
resources. `tool/gen_strings.dart` imports the catalogue (the `Msg` class
is plain Dart, `lib/src/msg.dart`, so the catalogues load outside Flutter)
and writes one string set per native client:

```bash
dart run tool/gen_strings.dart           # after changing a string a native client uses
dart run tool/gen_strings.dart --check   # fails if a generated file is stale
dart run tool/fr_review.dart --check     # fails if the French review list is stale
```

| Output | For |
|---|---|
| `packages/dutiva_l10n/native/android/<set>/values/strings.xml`, `values-fr/strings.xml` | Android and Wear OS: a resource directory the app adds to its source set |
| `packages/dutiva_l10n/native/apple/<set>/Localizable.xcstrings` | watchOS and visionOS: a String Catalog with both languages |

- **A set names its entries.** Each entry gives the resource name, the
  catalogue `Msg` (checked by the Dart compiler) and its arguments in
  order. A native client gets only the strings it uses, not the whole
  catalogue.
- **Placeholders become positional arguments:** `{amount}` as `%1$s`
  (Android) or `%1$@` (Apple), a count as `%1$d` or `%1$lld`. The
  generator fails if an entry's English or French uses a placeholder it
  does not declare, or leaves one out.
- **Plurals** (`Entry.plural`, a singular and an other form) become
  Android `<plurals>` and an Apple plural variation with `one` and
  `other`. Both platforms put French 0 and 1 in `one`, as `plural()` does.
  French also has a `many` category (round millions, "1 000 000 de
  comptes"); the catalogue has no such form, so `many` repeats `other`.
- **Escaping:** Android's apostrophes, quotes, `@` and `?` are escaped;
  a literal `%` is doubled in a string with arguments.
- **Sets today:** `invest`, the Wear OS app's 16 strings. Wellness has no
  native client yet, so no set. The String Catalog has no Swift client to
  build it yet; it has not been opened in Xcode.

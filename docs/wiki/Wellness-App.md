# Wellness app: `apps/wellness`

Back to [Home](Home.md). Dutiva Wellness's native Flutter app (iOS,
Android, Googlebook OS and Chromebook through the Android build, Linux),
over the same core as Invest. It is Wellness's own app: its own store
identity (`ca.dutiva.wellness`), its own account on Wellness's Supabase
project, its own encrypted database and key, and no cash ledger
([ADR-0002](../adr/0002-identity-and-cross-domain-memory.md)).

## What it is today

It holds what is real in the core: sign-in, the day's welcome, the
day's check-in, and the member's memories. Mira's conversation, the
field guide and the community come with their own screens.

| Screen | What it shows |
|---|---|
| Sign-in | The web's invite-only flow: invited email, then the emailed code. Problems read in clay, as on the web. |
| Today | The welcome by time of day (the web's `dayPhase`), "This is your space. Arrive as you are", the day's check-in, what waits on the member said softly ("2 waiting for you"), the card into what Mira remembers, and the standing disclaimer. A failed sync shows as a chip. |
| What Mira knows | "Still true?" for memories past their review date (Yes, Not anymore); Mira's proposals (Remember this, No thanks); everything kept, with who said it ("you told her", "suggested by Mira"), where it lives ("on this device") and whether Mira may read it; Forget; and Teach Mira. |
| You | What Mira knows, theme and language, the account (sign out asks first), the core's version, the disclaimer. |

## Structure (`lib/`)

| File | What it does |
|---|---|
| `main.dart` | Boot: preferences, `RustLib.init`, the vault (`DutivaCore.openWellness` with a key from the secure store under `dutiva.wellness.db_key.v1`, or `DutivaCore.wellnessPreview()`), the theme, locales, sign-in or the shell. |
| `core_port.dart` | `CorePort`: sign-in, sync and the memory calls the app uses; `RustCore` over the bridge. No ledger calls. |
| `vault.dart` | `Vault`, the app's `ChangeNotifier`: email, memories split into drafts, due and kept, `waiting`, sync with its failure. |
| `home_shell.dart` | Today and You: a bottom bar on phones (the Cupertino tab bar on iOS), a rail from 840; a stack per tab; the ambient light behind both. |
| `atmosphere.dart` | `dayPhase` and the greeting; `Atmosphere`, the web's three pools of warm light (`glow1`-`glow3`) on the page. Still: motion is for content. |
| `today_screen.dart`, `memories_screen.dart`, `you_screen.dart`, `sign_in.dart` | The screens above; `SyncChip`. |
| `checkin_card.dart` | The check-in on Today ([below](#the-check-in)). |
| `settings.dart` | `Prefs` (theme and language, plain preferences under `wellness.*`), `PreferenceControls`, the sign-in screen's settings button. |
| `adaptive.dart` | Platform dialogs, segmented choices and haptics, as in the Invest app. |
| `failures.dart` | A `Failure` as a sentence; sign-in refusals read through `wellnessSignInError`. |
| `strings.dart` | The 20 native-only strings, all `[FR self-authored]`; everything else comes from `package:dutiva_l10n/wellness.dart`. |

The theme is `wellnessTheme` from `package:dutiva_design/wellness.dart`
([Design system](Design-System.md#wellness)): sage owns interaction,
clay is the warm second accent and the colour of a problem, cards are
paper on the page, titles in the display face (Newsreader, with the
platform's serif standing in until it is bundled).

## The check-in

The web's `TodayEntryCard`, in its words (`WellnessToday`, ported at
Wellness commit `c04af9f`):

- **"How are you arriving?"** Mood and energy as five words each
  (Heavy to Bright, Drained to Full), chips that clear when tapped
  again. Words, never numbers; a screen reader hears "Mood 3 of 5".
- **One reflective prompt a day**, the web's `dailyIndex` over seven, and
  "Another question" moves to the next.
- **The note**, a field that grows, with "Mira can read today's note."
  under it: the consent is disclosed where it is written.
- **Save today** once anything is said; **Update** once the day has a
  check-in. It comes back filled in all day, and a sync from another
  device fills it in unless the member has started changing it.
- **The thanks:** softer after a heavy day (mood 1 or 2), noticing
  after a bright one (4 or 5), plain otherwise; any edit takes it away.
  A failed save says so and keeps the words.
- The day is the device's local date (`Vault.todayKey`), as on the web.
- **Not yet checked on a device or emulator.** The x86_64 preview APK
  builds (25.3 MB), but the Android 17 emulator did not boot on the
  machine that wrote it (under 2.5 GB of memory free); the card is
  covered by the widget tests only.

Not native yet, because their screens are not: the day's mode (the field
guide), sharing the note to the public square, "Tell Mira instead" and
the slow minute offered after a heavy day.

## Running it

```bash
cd apps/wellness && flutter run --dart-define=DUTIVA_PREVIEW=true      # the preview vault, no server
cd apps/wellness && flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
cd apps/wellness && flutter build apk --release --target-platform android-arm64,android-x64
```

The Supabase settings are Wellness's own project, never Invest's or
Dutiva Web's. The launch activity is
`ca.dutiva.wellness/ca.dutiva.dutiva_wellness.MainActivity`.

**Live sync is unverified:** the core's memory calls are written
against the memory spec's `portal_memory_items` draft, which is not
applied to the Wellness project yet ([Roadmap](Roadmap.md)). The
check-in's table, `portal_checkins`, is applied there, but the native
path has not run against it yet. A sync sends and pulls check-ins
before memories, so a memory call failing against the unapplied draft
does not hold a check-in back.

## Tests

`flutter test` in `apps/wellness`: 20 tests over a fake `CorePort`
(`test/fake_core.dart`).

- Sign-in: invite-only refusals, a bad email, a wrong code, all in clay;
  the right code opens Today.
- Today: the welcome by phase, in French at night in the dark theme; a
  failed sync as a chip that clears; the preview's note, with no sign-out.
- The check-in: words and no numbers, Save waiting for something said,
  a chip that clears, the day's prompt and the next; a heavy day's and a
  bright day's thanks, Update replacing the day; today's check-in coming
  back filled in, in French and dark; a failed save keeping the words,
  in a laptop window.
- What Mira knows: every part listed; keeping a proposal, "Not anymore",
  Forget; Teach Mira, where "on this device only" turns off Mira's
  reading, and a typed memory is readable by default.
- You: sign-out asks first; theme and language apply at once.
- A wide window gets a rail; back pops within the tab first.
- `strings_test.dart`: the native strings keep Wellness's copy rule, the
  typographic apostrophe, and claim nothing the web does not.

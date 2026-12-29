# Wellness app: `apps/wellness`

[Lire le survol en français (à réviser)](../fr/Wellness-App.md)

## Overview

**Dutiva Santé** is the [current product name](../brand/product-names.md). The implementation reference below retains the earlier name, Wellness, used by the code and existing app strings.

**Purpose.** Santé brings together personal wellbeing, conversations and community.

**What you can do.** Check in, take a pause, use guided practices, keep memories and talk to Mira. See [everyday features](Wellness-App-Experience.md).

**Your information and choices.** Wellness has its own account and protected storage. See [your data](Wellness-App-Experience.md#your-data) and [how Mira works](Wellness-App-Experience.md#mira).

**Availability and limits.** Santé is for adults. Account sign-up and access to cloud AI are different: cloud AI is invite-only. The quiet Held reaction is implemented; it needs an online community service. See [the social feed](Wellness-App-Experience.md#homes-social-feed), [what it is today](#what-it-is-today) and [voice limitations](Voice.md).

For shared information boundaries, see [Privacy and security](../README.md#privacy-and-security). For other shared topics, return to [Understanding Dutiva](../README.md). For deeper product rules, see [the detailed product reference](Wellness-App-Experience.md).

## More technical details

## Contents

- [Overview](#overview)
- [More technical details](#more-technical-details)
- [What it is today](#what-it-is-today)
- [The scan structure](#the-scan-structure)
- [Structure (`lib/`)](#structure-lib)
- [The app lock](#the-app-lock)
- [Icon and launch screen](#icon-and-launch-screen)
- [Tests](#tests)

Back to [Home](Home.md). Dutiva Wellness's native Flutter app (iOS,
Android, Googlebook OS and Chromebook through the Android build, Linux),
over the same core as Invest. It is Wellness's own app: its own store
identity (`ca.dutiva.wellness`), its own account on Wellness's Supabase
project, its own encrypted database and key, and no cash ledger
([ADR-0046](../adr/0046-identity-privacy-security.md)).

[ADR-0049](../adr/0049-wellness.md)
makes Wellness one therapeutic social product, organized in four places
(Home, Talk, Story, You), designed in
[the four places spec](../specs/wellness-four-places.md). The four
places are built. The Held gesture is implemented in the app and core, with backend schema and access rules in the repository. It is an online action; the author alone can see the count. See [Home’s social feed](Wellness-App-Experience.md#homes-social-feed). Source implementation does not establish current live deployment.

Detailed split pages:

- [Wellness-App-Experience](Wellness-App-Experience.md)
- [Wellness-App-Mira-Data](Wellness-App-Mira-Data.md)
- [Wellness-App-Running](Wellness-App-Running.md)

## What it is today

It holds what is real in the core: sign-in, the day's welcome and
Mira's greeting, the day's check-in, Mira's conversation, pauses, guided
practices, paths, the field guide, the community, and the member's
memories.

| Screen | What it shows |
|---|---|
| Sign-in | Open sign-up (ADR-0049): any email, then the emailed code; the same code signs in or makes the account (the core asks with `create_user` on, for Wellness only, and the database gives a new account its member row). The cloud AI stays invite-only, decided by the server (`mira_ai_access`): without it Mira's chat answers with her fixed invite-only words, the greeting keeps the app's own line, there is no weekly letter, and voice stays on the device. Drawn as the web portal drew it (the founder's direction, 2026-11-18): a bar with the leaf mark (on the web, back to the home page; the brand's name beside it from 640 wide), the theme switch and the language switch, then one soft card on the page colour with the mark, the title, the field (its label for screen readers, `you@example.com` as its placeholder), the adult declaration (Wellness is for people 18 and over; the declaration is kept with its version in the new account's user metadata and the database stamps its date server-side, never a birth date; the database refuses a new auth user without the declaration or with a different declaration version) and the pill button. Send stays unavailable until the declaration is made, and Verify stays dimmed until the code is whole. Problems read in clay, as on the web. The standing disclaimer isn't on this card (it is the site footer's and the hard-day card's), as on the web. |
| Home | Today, then people ([ADR-0049](../adr/0049-wellness.md) draws it). The shared brand header opens You; what waits on the member is a quiet line ("2 waiting for you"), then "Needs you": the private moments asking for a yes or a tick, ahead of the check-in row and reading. The social feed's For you and Following tabs follow (see [Home's social feed](Wellness-App-Experience.md#homes-social-feed)), each capped at the first three posts behind "Show all" and ending at "You're caught up" with a quiet way on. A failed sync shows as a chip. |
| Talk | Every conversation in one inbox: Mira pinned first, then note requests open because they wait on the member. Sent requests, conversations and blocks are counted collapsible groups; each growing group shows three rows behind "Show all". Before the member has a community name, Mira alone, with a line saying where notes come from. From 1200 wide (`wellnessTwoPanes`, a desktop window or browser) the inbox and the open conversation sit side by side: Mira until a note thread is opened, and Mira again whenever she's asked for from anywhere. |
| Story | "Only you see this. Mira reads what you let her." (its eye opens Your data). Add (a filled button, not in the preview) asks what: a page (Your days' composer, brought into view), something for the record, or a line for the field guide. "Needs you" answers first, then the shelves (What Mira knows, the field guide, Your record, the hard-day card once it has a line, the library). Your days follow the shelves, three day groups behind "Show all"; reference — the privacy card, the week at a glance, the mood chart, Mira's patterns, the milestones and paths — sit after them in one counted disclosure, closed until asked for. |
| What Mira knows | "Still true?" for memories past their review date (Yes, Not anymore); Mira's proposals (Remember this, No thanks); everything kept, with who said it ("you told her", "suggested by Mira"), where it lives ("on this device") and whether Mira may read it (an eye to change it); send to another app; Forget; and Teach Mira. Each of the due, draft and kept groups shows three rows behind "Show all". |
| Mira | Her conversation, in Talk's stack (opened from anywhere; asking again while open keeps one): earlier messages on request, three starters when empty, the reply streaming in, thinking or still working or what she is looking up, Stop, failures in her words with the member's text back in the composer, the 9-8-8 notice always under it (its 9-8-8 a link: call or text the line, or, on a device that can't place a call, how else to reach it), and her proposals (a memory to keep, a line for the guide). Only her latest reply asks for a thumb (an earlier one keeps a rating it was given, and Read aloud); Edit and resend is a quiet aside under the newest message. On a phone her header keeps her name and presence line, with the calls beside them and her earlier conversations (three at first behind "Show all") and the practices under More; a wide window gives each its own button. The header takes a wash of the page colour once the conversation scrolls under it. Once listening cannot start on the device (the mic stream or recognizer refuses), the mic, the voice call and the video call stop being offered until the app opens again. See [Mira](Wellness-App-Experience.md#mira). |
| All rooms | From Home's stream: a handle first when one is missing (with the community rules), then the grove, capped at three posts behind "Show all"; the rooms directory is capped the same way, with the ways onward and the bot switch in counted disclosures. A room's posts keep the composer first and cap threads and search results at three. A thread's replies stay a conversation. The server decides every post; the author sees a held or refused post's status and reason; a crisis hold shows the support card (9-8-8, Mira). Reporting, deleting one's own. See [The community](Wellness-App-Experience.md#the-community). |
| Pause | From Home ("Take a pause", and the tiles after "You're caught up"), and "Take a slow minute" after a heavy check-in: breathe (one slow minute, six breaths following a circle), ground, soften; the member's first two hard-day "what helps" lines; the 9‑8‑8 line always at the bottom. Never stored. |
| Practices | From Mira's "Practices", or her suggestion: the guided exercises, three at first behind "Show all", one step at a time, with room to write where it helps and one optional closing line. |
| Field guide | From Story: nine sections with the member's lines, adding (kinds, day modes, starters), editing, "Still true?", removing (asks first), the Mira switch per section (never the hard-day card), and "Build my guide with Mira". See [The field guide](Wellness-App-Experience.md#the-field-guide). |
| Hard-day card | From Story and You, once the card has a line: letters (the newest first, the rest behind "Show all"), what helps, worth remembering, people and places — the other groups capped at three behind "Show all" — and fixed at the bottom the 9-8-8 line and the disclaimer. |
| You | The member's two faces side by side (the private one, "Only you see this side", and the handle, "The only name others see") and the hard-day card stay visible. Theme and language, sensory access, social feed settings, the Sunday letter, reminders and Mira's controls sit under "Wellbeing controls"; Mira & your data, Your data and the account (sign out asks first) sit under "Privacy and account". Both are counted disclosures, open because they are the work of this place and closable once set; the core's version and the disclaimer remain at the foot. |

## The scan structure

Since 2026-12-10 the native app follows the same attention-first scan as
Invest (`sections.dart`): each place answers what needs the member before
reference or reading; a growing inventory shows three rows in its existing
order behind a counted "Show all", with "Show fewer" to put it back; and
reference material sits behind a counted `Disclosure`. A closed disclosure
is not in the widget tree, so nothing hidden holds focus or reads to a
screen reader. Where the member has chosen "Hide numbers like these", the
counts become words or disappear (`scanCount` and `cappedShowAll`).
The turns inside conversations (Mira, note threads and community replies)
are not capped: they are exchanges, not inventories. Inventories of those
conversations still are.

## Structure (`lib/`)

| File | What it does |
|---|---|
| `main.dart` | Boot: preferences, `RustLib.init`, the vault (`DutivaCore.openWellness` with a key from the secure store under `dutiva.wellness.db_key.v1`, or `DutivaCore.wellnessPreview()`), the theme, locales, sign-in or the shell. The server is the build's or the member's own ([below](Wellness-App-Mira-Data.md#own-server-at-boot)); a connect link in the web app's address is offered once. |
| `core_port.dart` | `CorePort`: sign-in, sync and the memory calls the app uses; `RustCore` over the bridge. No ledger calls. |
| `vault.dart` | `Vault`, the app's `ChangeNotifier`: email, memories split into drafts, due and kept, `waiting`, sync with its failure. |
| `home_shell.dart` | Five places since [ADR-0049](../adr/0049-wellness.md) (Home, Journey, Mira, Messages (named Listeners until 2026-12-01), Circles; You opens from Home's header; Mira opens in her own place, Ctrl+1 to Ctrl+5), where the rest of this row says four: a bottom bar on phones (the Cupertino tab bar on iOS), a rail from 840, labels always shown and no badges. Each place has its own stack; Back pops within a place first, then goes Home. Mira opens on Talk's stack, or in Talk's second pane from 1200 wide (the shell holds which conversation is open there). Switching fades over `WellnessMotion.fast` (instant with reduced motion, as are pages, sheets and dialogs: see the Design system page), and Ctrl+1 to Ctrl+5 switch places inside a focus scope that keeps them working (in the browser, which keeps Ctrl+1 to Ctrl+8 for its own tabs, Alt+1 to Alt+5 too). The ambient light sits behind all five. Each place and You have an address (`/app/journey`, `/app/you`, Mira's conversation `/app/mira/talk`) and a tab title; Escape goes back and Ctrl+K finds a place ([On a computer](Design-System.md#on-a-computer)). |
| `atmosphere.dart` | `dayPhase` and the greeting; `Atmosphere`, the web's three pools of warm light (`glow1`-`glow3`) on the page. Still: motion is for content. |
| `home_screen.dart`, `talk_screen.dart`, `story_screen.dart`, `you_screen.dart` | The four places; `SyncChip` and `QuietLine` (one quiet line, the whole line the target) in `home_screen.dart`. |
| `feed_screen.dart` | Home's social feed (`WellnessFeed`): the attention row, tabs, private moments, the check-in row, capped post lists, profiles, milestones and paging. |
| `community_stream.dart` | Circles' grove stream (`CommunityStream`) and its end (`CaughtUp`). |
| `mira_corner.dart` | `MiraCorner`, the first screen of Mira's place: the way into her conversation first, with who she is and is not and the ways onward in counted disclosures. |
| `brand_header.dart` | `BrandHeader`, the header Home and Journey share: the mark, the name, "Grow at your pace", light or dark, and the way to You. |
| `learn_links.dart` | `LearnLinks`, the one card that opens the library and the Knowledge Centre (after Home's end, under the rooms in Circles), and the two marks every door to them uses. |
| `memories_screen.dart`, `sign_in.dart` | What Mira knows, and sign-in. |
| `checkin_card.dart` | The check-in on Home ([below](Wellness-App-Experience.md#the-check-in)), with the day's mode once day modes have lines. |
| `pause_screen.dart`, `practices_screen.dart`, `paths_card.dart`, `today_more.dart` | The pauses, the guided practices, and paths (on Story); the pause tiles and "From the library" at Home's end. |
| `community_screen.dart` | All rooms, a room, a thread, `PostCard` (with its room's name in the stream), the `Composer`, the support card, reporting, and `wordsInCrisis`. |
| `notes_screen.dart` | The notes inbox (Talk's body, under its lead) and a note conversation, including earlier messages on request. |
| `mira.dart`, `mira_screen.dart` | `MiraConversation` (the thread, the draft, the turn in flight, Stop) and its screen. |
| `reach_988.dart` | `Text988`, a line of text with each "9-8-8" in it a link, and `reach988`, the sheet it opens: call or text the line, or how else to reach it where the device can't place a call. Under Mira's conversation, on the hard-day card, under a pause and at the foot of the library and the Knowledge Centre. |
| `guide_screen.dart`, `hard_day_screen.dart` | The field guide and the hard-day card. |
| `settings.dart` | `Prefs` (theme and language, the letter, voice replies, plain preferences under `wellness.*`), `PreferenceControls`, the theme and language the sign-in bar switches. |
| `days_cards.dart`, `habits_card.dart` | The glance and Your days (pages, the letter, "Discuss with Mira", capped at three day groups) on Story, and the habits on Home (capped at three). `sections.dart` holds the shared scan parts: `SectionLabel`, `Disclosure`, `CappedList` and `CappedWrap`. `sync_state_line.dart` is the shared thin-client rendering of a journal page’s, record item’s, habit row’s or day tick’s pending/refused synchronization state in member-facing English or French, never as the server’s raw code. |
| `voice.dart` | `Speech` (where to listen, and the core's speaking plan from the facts it reports, per language), `MicButton` (in the check-in note, the journal and Mira's composer), `CallController`, `CallControls` and `CallStrip` ([Mira's voice](Voice.md)). |
| `mira_speaker.dart` | `MiraSpeaker`: each sentence where the core says (her recording or June through the player, the platform voice, or captions), each a core `LipsyncLine` that moves her lips and the caption; a sentence of a safety reply (the server's mark, carried by the call) asked of the core as one; an exact line that fails finishes in captions and ends unfinished, so the call shows its note. |
| `voice_pack.dart` | `VoicePack`: the recorded pack's index (`assets/voice/index.json`: its voice, its recipe, its lines, their tracks and WAV files); its voice is reported only through the core's recipe check, and a caption finds its line by the core's `line_key` ([Mira's voice](Voice.md#the-recorded-pack)). |
| `mira_figure.dart`, `video_call_screen.dart` | Her figure (`package:dutiva_mira`): `CallFigure` on the call strip and in the video call, `TabFigure` on Mira's tab; and `VideoCallScreen`, the video call. |
| `carry_screens.dart` | Sending a memory to another Dutiva app, and "Keep this?" for one that arrived ([Carrying memories](Carrying-Memories.md)). |
| `record_screen.dart`, `your_data.dart` | Your record, and Your data (sharing, consent, the copy through the share sheet (`share_plus`), erasing). |
| `mira_data_screen.dart`, `mira_thinks.dart`, `mira_device.dart`, `own_server_sheet.dart` | Mira & your data ([below](Wellness-App-Mira-Data.md#mira--your-data)): where Mira thinks and where the words are kept; the shared "Where Mira thinks" screen in Wellness's words; a turn handed to the model on this device; the own-server sheet. `ChoiceCard`, `StateChip`, `SectionHeading` and `QuietNote` are its parts. |
| `own_server.dart`, `restart.dart`, `page_address.dart` | A server of the member's own: the connect link's reading (`https` only), which server and which vault the core opens (`serverFor`, `vaultFileName`, `webVaultName`); `RestartHost` and `AppRestart`, which open the app again from a new boot (the page reloads on the web); and the web's address bar (`clearPageQuery`, `reloadPage`). |
| `adaptive.dart` | Platform dialogs (`confirm`, and `adaptiveAction` for any `AlertDialog.adaptive` action: Cupertino on iOS and macOS), segmented choices and haptics, as in the Invest app; and `ReadingColumn`, the one reading column (720) every page keeps on a wide window, so a desktop's width goes to margins, never to longer lines. `ReadingColumn` lets the wheel over its margins scroll it (`MarginWheel`). |
| `failures.dart` | A `Failure` as a sentence; sign-in refusals read through `wellnessSignInError`. |
| `strings.dart` | The 187 native-only strings, all `[FR self-authored]` (listed for review in [docs/review/french.md](../review/french.md)); everything else comes from `package:dutiva_l10n/wellness.dart`. |

The theme is `wellnessTheme` from `package:dutiva_design/wellness.dart`
([Design system](Design-System.md#wellness)): the shared base's palette,
roles, controls, shapes, motion and platform text, with Lora only for
titles and Wellness's hero, mood and painting tint as feature colours
(ADR-0044).

## The app lock

In You, where the device supports it: "Lock with Face ID, fingerprint or
passcode". Turning it on asks once; then the app asks on launch and
whenever it returns from the background, before anything shows. The
device checks it (`local_auth`); the app never sees it. Android's main
activity is a `FlutterFragmentActivity` with `USE_BIOMETRIC`; iOS
carries `NSFaceIDUsageDescription`. The lock wraps the root navigator
(`MaterialApp.builder`), so a sheet, a dialog, Pause or a call pushed
over the app is covered too; the app under it stays mounted but stilled
(no tickers), out of reach of touch, keyboard and screen readers, and is
back as it was on unlock, never rebuilt. A device that can no longer
unlock has "Sign out" on the lock screen, asked first in the platform's
dialog: it erases this device's copy and turns the lock off.
`AppLock.lockedOf(context)` tells a screen that must not go on behind the
lock (a call's microphone) that it is covered. Invest keeps its own copy
of `app_lock.dart`, without the sign-out. 5 tests (`app_lock_test.dart`).

## Icon and launch screen

The launcher icon is a sprout before a low sun, on a hill, on sage
(redrawn 2026-11-29; the master is `packages/dutiva_design/marks/wellness.svg`): an adaptive icon (`mipmap-anydpi-v26`, vector foreground) with a
themed variant for Android 13's tinted icons, and bitmaps for Android 7
and iOS drawn by `tool/brand_icons.py`. The launch screen is the app's
own background (`#FDF8EC`, dark `#0F1B14`, the shared base's `floor`; the window behind the app uses it too, so a resize never flashes white) with the mark: the system
splash on Android 12 and later, a layer list before, a storyboard colour
asset on iOS. Seen on the Android 17 emulator.

## Tests

`flutter test` in `apps/wellness`: 84 tests over a fake `CorePort`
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
- Mira: starters that fill the composer, the 9-8-8 notice; a reply
  streaming in and a memory she proposes kept on the device; a failure
  in her words (French, dark) with the text given back; "Tell Mira
  instead"; the preview with no Mira.
- A crisis turn (ADR-0047): offline, the fixed line and the 9-8-8 card
  at once and the member's words unsent, then going when the network
  returns; online, the card at once and her reply after; the line and
  card in the member's language, an others-only signal's 911 line; a
  benign turn unmarked, and a crisis three messages back still marked;
  the 911 variant where no call can be placed; the dial button dialling
  9-8-8.
- A held crisis turn (ADR-0047): a restarted app showing
  the bubble and the card before any network call; the network's
  return, the foreground and the connectivity stream each sending it
  once, with connectivity return also starting the vault's coalesced sync;
  a lost response never sending twice; a day-old hold waiting on
  "Send now" and "Remove"; the hold gone with the thread's delete;
  Mira opened offline holding a crisis turn under no thread, showing the
  card, and sending it once on the thread's arrival —
  each at phone and laptop, English and French, light and dark — and an
  ordinary turn opened offline keeping its words and holding nothing.
- The field guide: nine sections and the empty count, the hard-day
  card unshared, a starter filling the field, a line added and the
  count, a section shared; "Still true?" and a removal that asks first;
  the day's mode on Today with only that mode's notes, cleared on a
  second tap, and no question without day modes; the hard-day card with
  its fixed 9-8-8 line (French, dark); a guide line from Mira added in
  the member's words.
- Arriving: Today's own line, and Mira's greeting when she has one.
- Pauses: breathe counting six breaths, ground walking five steps to its
  closing line, the 9‑8‑8 line; a slow minute after a heavy check-in.
- A guided practice with a note where it helps; a path started, its
  steps checked, finished to revisit.
- The community: a handle under the rules (taken, then chosen); a post
  published, one refused with its reason, a crisis hold met with the
  support card and Mira; a report.
- Community: a busy room searched; a note request, a conversation and a
  block; no private-note button for a new member; the 9-8-8 dial button;
  a check-in shared to the square once, then off again; no sharing
  without a handle.
- The library: a theme chosen, a read opened with its source, talked
  over with Mira.
- The app lock: locked until the device says yes; off, never asked.
- What Mira knows: every part listed; keeping a proposal, "Not anymore",
  Forget; Teach Mira, where "on this device only" turns off Mira's
  reading, and a typed memory is readable by default.
- You: sign-out asks first; theme and language apply at once.
- A wide window gets a rail; back pops within the tab first.
- On a computer (`desktop_test.dart`): each place has an address and a
  tab title (`/app/journey`; You at `/app/you`, Mira's conversation at
  `/app/mira/talk`, from wherever she is opened); the rail names its
  places beside their icons from 1280 px; Ctrl+K finds a place; the wheel
  over the reading column's margins scrolls it; the lock is worded for a
  computer and asks first.
- Mira & your data (`mira_data_test.dart`): "Find it for me" finding
  Ollama, a model chosen, tried and used, then back to the cloud (phone
  and laptop, English and French, light and dark); nothing found, and a
  token needed; a public address and a non-address refused under
  Advanced, a home address asked; the token hidden until shown;
  forgetting the model asking first; the invite-only chip and line;
  device-only asking first, and back to synced; a connect link filling
  the own server's fields, an `http` one refused, and the way back to
  Dutiva's asking first; sign-in's own-server line; a connect link as
  the address offered, never applied unasked; Mira's "On your computer"
  line, no photo button and the local model's reply; the connect link,
  vault naming and server rules; and the screen's colour pairs against
  the contrast floor in both themes.
- `strings_test.dart`: the native strings keep Wellness's copy rule, the
  typographic apostrophe, and claim nothing the web does not.

Weekly habit counts group by habit identity, not the display name. Monthly
low-battery summaries exclude days after the requested local date.

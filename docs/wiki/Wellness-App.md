# Wellness app: `apps/wellness`

## Contents

- [What it is today](#what-it-is-today)
- [The scan structure](#the-scan-structure)
- [Structure (`lib/`)](#structure-lib)
- [The check-in](#the-check-in)
- [Mira](#mira)
- [Arriving, pauses, practices and paths](#arriving-pauses-practices-and-paths)
- [Home's social feed](#homes-social-feed)
- [The community](#the-community)
- [Small kindnesses and your days](#small-kindnesses-and-your-days)
- [Mira's suggestions](#miras-suggestions)
- [Your record](#your-record)
- [Your data](#your-data)
- [Mira & your data](#mira--your-data)
  - [Her voice: the member's own provider](#her-voice-the-members-own-provider)
  - [Own server at boot](#own-server-at-boot)
- [The library](#the-library)
- [The app lock](#the-app-lock)
- [The field guide](#the-field-guide)
- [Icon and launch screen](#icon-and-launch-screen)
- [Running it](#running-it)
- [Tests](#tests)

Back to [Home](Home.md). Dutiva Wellness's native Flutter app (iOS,
Android, Googlebook OS and Chromebook through the Android build, Linux),
over the same core as Invest. It is Wellness's own app: its own store
identity (`ca.dutiva.wellness`), its own account on Wellness's Supabase
project, its own encrypted database and key, and no cash ledger
([ADR-0002](../adr/0002-identity-and-cross-domain-memory.md)).

[ADR-0007](../adr/0007-wellness-social-first.md) (accepted 2026-11-17)
makes Wellness one therapeutic social product, organized in four places
(Home, Talk, Story, You), designed in
[the four places spec](../specs/wellness-four-places.md). The four
places are built. Still to come from the spec: the "held" gesture,
which waits on the server.

## What it is today

It holds what is real in the core: sign-in, the day's welcome and
Mira's greeting, the day's check-in, Mira's conversation, pauses, guided
practices, paths, the field guide, the community, and the member's
memories.

| Screen | What it shows |
|---|---|
| Sign-in | Open sign-up (ADR-0011): any email, then the emailed code; the same code signs in or makes the account (the core asks with `create_user` on, for Wellness only, and the database gives a new account its member row). The cloud AI stays invite-only, decided by the server (`mira_ai_access`): without it Mira's chat answers with her fixed invite-only words, the greeting keeps the app's own line, there is no weekly letter, and voice stays on the device. Drawn as the web portal drew it (the founder's direction, 2026-11-18): a bar with the leaf mark (on the web, back to the home page; the brand's name beside it from 640 wide), the theme switch and the language switch, then one soft card on the page colour with the mark, the title, the field (its label for screen readers, `you@example.com` as its placeholder), the adult declaration (Wellness is for people 18 and over; the declaration is kept with its version in the new account's user metadata and the database stamps its date server-side, never a birth date; the database refuses a new auth user without the declaration or with a different declaration version) and the pill button. Send stays unavailable until the declaration is made, and Verify stays dimmed until the code is whole. Problems read in clay, as on the web. The standing disclaimer isn't on this card (it is the site footer's and the hard-day card's), as on the web. |
| Home | Today, then people ([ADR-0010](../adr/0010-wellness-home-grove.md), proposed, draws it). The shared brand header opens You; what waits on the member is a quiet line ("2 waiting for you"), then "Needs you": the private moments asking for a yes or a tick, ahead of the check-in row and reading. The social feed's For you and Following tabs follow (see [Home's social feed](#homes-social-feed)), each capped at the first three posts behind "Show all" and ending at "You're caught up" with a quiet way on. A failed sync shows as a chip. |
| Talk | Every conversation in one inbox: Mira pinned first, then note requests open because they wait on the member. Sent requests, conversations and blocks are counted collapsible groups; each growing group shows three rows behind "Show all". Before the member has a community name, Mira alone, with a line saying where notes come from. From 1200 wide (`wellnessTwoPanes`, a desktop window or browser) the inbox and the open conversation sit side by side: Mira until a note thread is opened, and Mira again whenever she's asked for from anywhere. |
| Story | "Only you see this. Mira reads what you let her." (its eye opens Your data). Add (a filled button, not in the preview) asks what: a page (Your days' composer, brought into view), something for the record, or a line for the field guide. "Needs you" answers first, then the shelves (What Mira knows, the field guide, Your record, the hard-day card once it has a line, the library). Your days follow the shelves, three day groups behind "Show all"; reference — the privacy card, the week at a glance, the mood chart, Mira's patterns, the milestones and paths — sit after them in one counted disclosure, closed until asked for. |
| What Mira knows | "Still true?" for memories past their review date (Yes, Not anymore); Mira's proposals (Remember this, No thanks); everything kept, with who said it ("you told her", "suggested by Mira"), where it lives ("on this device") and whether Mira may read it (an eye to change it); send to another app; Forget; and Teach Mira. Each of the due, draft and kept groups shows three rows behind "Show all". |
| Mira | Her conversation, in Talk's stack (opened from anywhere; asking again while open keeps one): earlier messages on request, three starters when empty, the reply streaming in, thinking or still working or what she is looking up, Stop, failures in her words with the member's text back in the composer, the 9-8-8 notice always under it (its 9-8-8 a link: call or text the line, or, on a device that can't place a call, how else to reach it), and her proposals (a memory to keep, a line for the guide). Only her latest reply asks for a thumb (an earlier one keeps a rating it was given, and Read aloud); Edit and resend is a quiet aside under the newest message. On a phone her header keeps her name and presence line, with the calls beside them and her earlier conversations (three at first behind "Show all") and the practices under More; a wide window gives each its own button. The header takes a wash of the page colour once the conversation scrolls under it. Once listening cannot start on the device (the mic stream or recognizer refuses), the mic, the voice call and the video call stop being offered until the app opens again. See [Mira](#mira). |
| All rooms | From Home's stream: a handle first when one is missing (with the community rules), then the grove, capped at three posts behind "Show all"; the rooms directory is capped the same way, with the ways onward and the bot switch in counted disclosures. A room's posts keep the composer first and cap threads and search results at three. A thread's replies stay a conversation. The server decides every post; the author sees a held or refused post's status and reason; a crisis hold shows the support card (9-8-8, Mira). Reporting, deleting one's own. See [The community](#the-community). |
| Pause | From Home ("Take a pause", and the tiles after "You're caught up"), and "Take a slow minute" after a heavy check-in: breathe (one slow minute, six breaths following a circle), ground, soften; the member's first two hard-day "what helps" lines; the 9‑8‑8 line always at the bottom. Never stored. |
| Practices | From Mira's "Practices", or her suggestion: the guided exercises, three at first behind "Show all", one step at a time, with room to write where it helps and one optional closing line. |
| Field guide | From Story: nine sections with the member's lines, adding (kinds, day modes, starters), editing, "Still true?", removing (asks first), the Mira switch per section (never the hard-day card), and "Build my guide with Mira". See [The field guide](#the-field-guide). |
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
| `main.dart` | Boot: preferences, `RustLib.init`, the vault (`DutivaCore.openWellness` with a key from the secure store under `dutiva.wellness.db_key.v1`, or `DutivaCore.wellnessPreview()`), the theme, locales, sign-in or the shell. The server is the build's or the member's own ([below](#own-server-at-boot)); a connect link in the web app's address is offered once. |
| `core_port.dart` | `CorePort`: sign-in, sync and the memory calls the app uses; `RustCore` over the bridge. No ledger calls. |
| `vault.dart` | `Vault`, the app's `ChangeNotifier`: email, memories split into drafts, due and kept, `waiting`, sync with its failure. |
| `home_shell.dart` | Five places since [ADR-0010](../adr/0010-wellness-home-grove.md) (Home, Journey, Mira, Messages (named Listeners until 2026-12-01), Circles; You opens from Home's header; Mira opens in her own place, Ctrl+1 to Ctrl+5), where the rest of this row says four: a bottom bar on phones (the Cupertino tab bar on iOS), a rail from 840, labels always shown and no badges. Each place has its own stack; Back pops within a place first, then goes Home. Mira opens on Talk's stack, or in Talk's second pane from 1200 wide (the shell holds which conversation is open there). Switching fades over `WellnessMotion.fast` (instant with reduced motion, as are pages, sheets and dialogs: see the Design system page), and Ctrl+1 to Ctrl+5 switch places inside a focus scope that keeps them working (in the browser, which keeps Ctrl+1 to Ctrl+8 for its own tabs, Alt+1 to Alt+5 too). The ambient light sits behind all five. Each place and You have an address (`/app/journey`, `/app/you`, Mira's conversation `/app/mira/talk`) and a tab title; Escape goes back and Ctrl+K finds a place ([On a computer](Design-System.md#on-a-computer)). |
| `atmosphere.dart` | `dayPhase` and the greeting; `Atmosphere`, the web's three pools of warm light (`glow1`-`glow3`) on the page. Still: motion is for content. |
| `home_screen.dart`, `talk_screen.dart`, `story_screen.dart`, `you_screen.dart` | The four places; `SyncChip` and `QuietLine` (one quiet line, the whole line the target) in `home_screen.dart`. |
| `feed_screen.dart` | Home's social feed (`WellnessFeed`): the attention row, tabs, private moments, the check-in row, capped post lists, profiles, milestones and paging. |
| `community_stream.dart` | Circles' grove stream (`CommunityStream`) and its end (`CaughtUp`). |
| `mira_corner.dart` | `MiraCorner`, the first screen of Mira's place: the way into her conversation first, with who she is and is not and the ways onward in counted disclosures. |
| `brand_header.dart` | `BrandHeader`, the header Home and Journey share: the mark, the name, "Grow at your pace", light or dark, and the way to You. |
| `learn_links.dart` | `LearnLinks`, the one card that opens the library and the Knowledge Centre (after Home's end, under the rooms in Circles), and the two marks every door to them uses. |
| `memories_screen.dart`, `sign_in.dart` | What Mira knows, and sign-in. |
| `checkin_card.dart` | The check-in on Home ([below](#the-check-in)), with the day's mode once day modes have lines. |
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
| `mira_data_screen.dart`, `mira_thinks.dart`, `mira_device.dart`, `own_server_sheet.dart` | Mira & your data ([below](#mira--your-data)): where Mira thinks and where the words are kept; the shared "Where Mira thinks" screen in Wellness's words; a turn handed to the model on this device; the own-server sheet. `ChoiceCard`, `StateChip`, `SectionHeading` and `QuietNote` are its parts. |
| `own_server.dart`, `restart.dart`, `page_address.dart` | A server of the member's own: the connect link's reading (`https` only), which server and which vault the core opens (`serverFor`, `vaultFileName`, `webVaultName`); `RestartHost` and `AppRestart`, which open the app again from a new boot (the page reloads on the web); and the web's address bar (`clearPageQuery`, `reloadPage`). |
| `adaptive.dart` | Platform dialogs (`confirm`, and `adaptiveAction` for any `AlertDialog.adaptive` action: Cupertino on iOS and macOS), segmented choices and haptics, as in the Invest app; and `ReadingColumn`, the one reading column (720) every page keeps on a wide window, so a desktop's width goes to margins, never to longer lines. `ReadingColumn` lets the wheel over its margins scroll it (`MarginWheel`). |
| `failures.dart` | A `Failure` as a sentence; sign-in refusals read through `wellnessSignInError`. |
| `strings.dart` | The 187 native-only strings, all `[FR self-authored]` (listed for review in [docs/review/french.md](../review/french.md)); everything else comes from `package:dutiva_l10n/wellness.dart`. |

The theme is `wellnessTheme` from `package:dutiva_design/wellness.dart`
([Design system](Design-System.md#wellness)): the shared base's palette,
roles, controls, shapes, motion and platform text, with Lora only for
titles and Wellness's hero, mood and painting tint as feature colours
(ADR-0017, build-order step 2).

## The check-in

The web's `TodayEntryCard`, in its words (`WellnessToday`, ported at
Wellness commit `c04af9f`):

- **"How are you arriving?"** Mood and energy as five words each
  (Struggling, Low, Steady, Good, Bright, with "I don't know yet"; Drained to Full), chips that clear when tapped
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
- **Checked on the Android 17 emulator** (2026-11-11, an x86_64 release
  build over the tests' fake core, so no server): Today with the
  check-in, the pause tiles, paths and "From the library"; the community
  home, a room, notes and a conversation; Mira and her conversations;
  You, the library and the Knowledge Centre; dark mode in French. The
  pulse, the app lock (the emulator had no screen lock) and anything
  reaching Wellness's server were not seen on a device.

Also on the card: the day's mode once the field guide has one ("What
kind of day is it?"), with its notes capped at three behind "Show all";
"Tell Mira instead", the slow minute offered after
a heavy day (a breathing pause), the support card on a crisis hold, and
sharing the note to the public square, off every time.

## Mira

The web's `MiraChat`, in its words (`WellnessMira`, ported at Wellness
commit `c04af9f`), over the core's `mira_*` calls:

- She is readied before she is opened: once the app has settled (1.5 s
  after the shell first draws) her artwork is recorded
  (`warmMiraArt`), and her newest conversation and the list of
  conversations are fetched quietly (`MiraConversation.prefetch`), so
  going to her never waits on the network. Her messages show before her
  thumbs arrive, and the list opens with the last one read while it
  refreshes. Opening her before that still loads her then.
- The member's words show at once; hers stream in. While she works:
  "Mira is thinking…", "Still working" after 45 s, or what she is looking
  up.
- **Stop** stops reading. The server still saves the reply, so the
  conversation loads again at once and 12 s later.
- **A failure** says so in the web's words (rate limited, not set up, or
  not reachable) and puts the member's text back in the composer; the
  core has taken their message back.
- **A crisis turn never waits on the network** (ADR-0005): before the
  words go out, the core's `crisis_signal` checks them — and
  `thread_crisis` the thread's last four messages — on the device. On a
  signal the fixed route line and the 9-8-8 support card show at once,
  whatever the network says, and the turn is held in the vault
  (`mira_hold_unsent`) before the send is tried — so a close, a
  force-stop or a restart loses neither the words nor the card, both
  back from `mira_unsent` before any network call. Online the message
  still goes to the server, whose reply and safety mark win; offline
  the member's words stay in the thread as unsent — never the generic
  failure — and go by themselves when the network returns:
  `connectivity_plus` names the return, a successful sync does for the
  foreground, and while her screen is open a backoff retries (30 s,
  doubling to 5 min). The core's `mira_retry_unsent` re-reads the
  thread's newest page first, so a send whose response was lost never
  goes twice, and the crisis check runs again on the resend. Past the
  core's day limit the hold goes quiet instead — the bubble offers
  "Send now" and "Remove", the member's own choice, with the route
  line and the card unchanged either way. Opened with no network, Mira
  has no thread yet, and Send still works: a crisis turn shows the line
  and the card at once and holds under no thread (the core's empty id),
  then the core moves it onto the thread the network names and it goes
  as any held turn; an ordinary turn keeps its words in the composer
  and asks for the thread again. The card calls or texts
  9-8-8 where the device can place a call, and says 911 and how else
  to reach the line where it can't; it stays until the member lets it
  go, in their language, either theme, any size. `think_source` is the
  seam a later device model enters through: a crisis turn is never a
  model's.
- **Proposals:** "Remember this" (Yes, Just this device, No thanks)
  keeps the memory in the native vault; "A line for your guide" can be
  edited, then added to its section. Others (exercises, screeners, paths)
  wait for their screens.
- **Sources:** under a knowledge-backed reply, the web's quiet line —
  a book icon, "Sources:" (French sets "Sources :", a narrow no-break
  space before the colon), the titles a middle dot apart, at the
  smallest size in `text3`, each linked title a full 48 dp target —
  its room reaches past the line's own box (a standard box is only
  hit where it was laid out), so the row's render claims the band
  and the words keep the line's spacing. Keyboard and mouse get the
  manners a link owes: Tab wears an `accent` ring drawn around the
  words, a hover or a press turns the underline solid one shade
  stronger, and Enter opens the target — all painted, never laid out.
  Each title opens what it names: a member read in the library — the
  slug arrives in the reply's own language (the server's French reads
  end `-fr`), so it is used as given; when the app's language has
  switched since the reply, the other variant gets one try — add or
  strip `-fr`, never twice — and anything unknown opens the shelf
  alone — a topic its Knowledge Centre page, plain text when the topic
  can't be found, never a dead link; and a corpus source its original
  in the browser (`url_launcher`), only for `https` — any other scheme,
  or a URL that won't parse, is plain text. The screen asks the core
  for the topic list and the shelf's reads once, not once per reply.
  Only her replies carry it: the core drops sources from a member's
  message whatever its meta holds, and the speaker never reads the
  line — it reads only the reply's words.
- "Tell Mira instead" on the check-in, and "Build my guide with Mira" on
  a section, open her with the web's starting line in the composer.
  They never send.
- Her greeting on Today is in [Arriving](#arriving-pauses-practices-and-paths).
- **Her conversations** from the app bar: the list (most recently
  active first, each with its title or "Conversation", when, and its
  newest line), "New conversation" (the old ones stay; an empty newest
  one is reused), and Delete, which asks "Delete?" first.
- **Edit and resend** under the member's newest message: it and her
  reply come back out, and the words return to the composer.
- **Helpful / Not helpful** under each of her replies; a second tap on
  the other replaces the answer, and they load with the conversation.
- **Photos:** up to three with a message ("Add a photo"), shown as
  thumbnails before sending; the core re-encodes them and sends them with
  that turn only. A message that carried photos says so ("photo
  attached").
- **Renaming** a conversation from the list.
- **Voice:** a mic in the composer, "Read aloud" under her replies,
  voice replies, and the voice call from the app bar, each only where
  the device or Dutiva's service can do it ([Mira's voice](Voice.md)).
- **Her figure and the video call:** a small illustrated Mira atop the
  empty thread, then in the app bar, listening while the member writes
  and thinking while she replies; her face beside the call strip; and
  the video call (the camera button beside the phone), Mira full screen
  with captions, opening with her greeting. The member's camera is never
  opened ([Mira's voice](Voice.md#the-call)).
- **A bubble (Android 11+):** "Float as a bubble" in her menu (a button
  on a wide window) floats her conversation over other apps, as
  messaging apps' chat heads do. Only when the member asks; hidden where
  the device has no bubbles and inside the bubble itself. When bubbles
  are off for the app it says so and opens the system's setting; on
  Android 13+ it asks for notifications first. The bubble's window
  (`MiraBubbleActivity`) draws the same Flutter engine as the app
  (`WellnessEngine.kt`): one vault, one conversation, one app lock, never
  a second open of the encrypted database. An engine draws in one window
  at a time, so the window left behind rebuilds when it's next shown; the
  Dart side (`mira_bubble.dart`, `bubble_view.dart`) is told which window
  it draws in and shows only her conversation in the bubble. The
  notification carries her name, her presence line and her face (drawn
  off screen), nothing from the member's record, and stays out of the
  shade. Tests: `test/mira_bubble_test.dart`, over a fake port.

## Arriving, pauses, practices and paths

- **Mira's greeting** under the welcome, asked for each time Today opens
  (as on the web); while there is none, Today's own line ("Mira's here
  when you want to talk through your day."). Under it, "Talk it through
  with Mira" and "Take a pause".
- **Paths** on Story ("For you today"): the member's active path with
  its steps to check, or one suggestion (a sleep path in the evening,
  else the web's daily pick) and the others on request. Only an active
  path is the member's: once one is finished the offers return
  (leaving out finished paths unless every path is finished), and each
  finished paths are listed under them three at a time behind "Show all",
  "yours to revisit", each opening to its steps as they were kept. A start, a step or a leave reloads
  Story's milestones.
- **Mira's suggestions** of an exercise or a path start it only on the
  member's yes.
- The pauses open from Today ("Take a pause"), from the slow minute on
  the check-in and from the library's pause row.
- **At Home's end,** after "You're caught up": four pause tiles ("A
  pause, whenever you need one") and "From the library" (one read a
  day, picked by the member's local day, as the check-in's prompt). The read stays quiet when out of reach, and isn't in the
  preview. Paths are on Story.

## Home's social feed

[ADR-0009](../adr/0009-wellness-feels-social.md) and
[the feed spec](../specs/wellness-social-feed.md), Home (`feed_screen.dart`).
The older grove stream is on Circles (`community_stream.dart`).

- **Two tabs:** For you and Following in the adaptive segmented control;
  they cross-fade over the fast motion token (instantly with reduced
  motion) while each keeps its scroll place. For you is ranked in the
  core on the device from topic overlap,
  recency and variety — never on the server and never by reactions,
  replies, views or counts. Following is posting order. Private moments
  are woven only into For you; they stay in the vault until the member
  chooses an action.
- **Posts:** the grown `PostCard` names its room and keeps Held,
  Save, Reply and Talk to Mira count-free. Counts are exposed only to
  the author as the quiet "people held this" line; hard-topic covers and
  moderation states stay the server's words.
- **The check-in row:** the member's circle first, then followed
  members' shared check-ins for their 24 hours. A circle opens the
  full-screen viewer: sideways swipes, mouse drags, arrow keys or, on a
  wide window, side arrows move between check-ins; down or Escape closes,
  and Held is the only action on someone else's circle. Write privately
  sits in the viewer's overflow when the member's trust tier allows it;
  one's own circle carries Take down there. Sharing enters only through
  `community-submit`; one left unreviewed through its day expires closed,
  never publishes. There are no timers or progress bars.
- **Profiles:** handle, the optional about line, shared milestones and
  posts, and Follow. Nobody sees follower counts, join dates, trust or
  followed-by lines. The overflow offers Write privately where trust
  allows, then Mute, Block and Report; block goes through the core's
  `set_handle_blocked`, which
  the server resolves from the handle so user ids do not cross to the
  client.
- **Milestones:** marking one writes only the vault. Sharing opens the
  composer with its audience deliberately unset; the member chooses the
  square or followers before Send. `share_milestone` posts the member's
  words with the date they chose (`kind = milestone`, `milestone_on`)
  and marks the vault copy shared only after the server accepts it.
- **Attention and caps:** For you lifts the private moments that need a
  yes or a tick into "Needs you" before the check-in row; when nothing
  waits it says so. Both tabs show three posts behind "Show all".
- **Ends and arrivals:** For you ends after its cap with one quiet way
  on and Switch to Following. Following shows "You're caught up" and
  loads one older page only when Show older posts is tapped
  (`following_feed_page`, thirty at a time). Pulling refreshes either
  tab. Live room updates are merged without discarding older loaded
  pages; while the member is scrolled down, new posts wait behind the
  floating "New posts" line rather than moving the page.
- **States:** the feed stays readable without a handle, offline keeps
  what was loaded with its quiet note, private moments and the member's
  circle never wait on the network, and a muted or suspended account
  sees the pause in place of the composer card. Loading uses still
  placeholders, never shimmer.

## The community

The web's `/community`, in its words (`WellnessCommunity`):

- A handle comes first, with the community rules (policy v1 as seeded)
  and separate checkboxes for reading the rules and declaring oneself an adult;
  the server records both acceptances on the handle. A beta handle made
  before that declaration — recorded server-side with the current text
  version and date, and not moved by entering the same handle again —
  reads back as `adult_required`: the setup shows the existing name, and
  entering it again with both boxes checked affirms it instead of
  duplicating or renaming the handle. Refusals read in the
  web's words.
- Rooms with their descriptions; the public square is open to every
  member, other rooms are joined first.
- A room: its prompt, the composer, then its threads (older ones on
  request), three at first behind "Show all"; search results are capped
  the same way. A thread: the first post, its replies, and the composer.
- What the server decided: published (in the list), held or refused
  (the author sees the status and reason), rate limited, muted or
  suspended (said plainly). A crisis hold shows the support card with
  9-8-8 and "Talk to Mira about it", never a refusal.
- The report sheet opens above the tab bar (on the root navigator) so it
  is never covered.
- **Search** once a room has eight threads (300 ms after typing stops,
  two characters or more).
- **Live updates:** an open room, the notes inbox and a conversation
  watch the server's Realtime channel (`live_watch`) and fetch again when
  it says something changed. While the channel is down, refused or lost,
  they poll every 45 seconds (a room only while its tab shows) and try the
  channel again. Where the member explicitly paged older Mira or note
  history, refreshes merge with the open history by `(created_at, id)` and
  message id: rows evicted only because the fixed-size newest page moved
  forward stay continuous, rows inside the page's authoritative coverage
  follow the server exactly, overlap is shown once, and a page belonging to
  another conversation is never applied. Once Mira or note backward paging has
  reached the oldest row, a continuous refresh does not offer the older
  page again; if a refresh shares no row with the open history, backward
  paging stays available because continuity is not proven. Not yet run
  against Wellness's Realtime.
- **Editing and appeals:** the member's own post has Edit (a sheet; the
  server decides again, and a post waiting for a person says it cannot be
  edited now). A refused, removed, hidden or expired post, note or note
  request has "Appeal — a person looks", once. Someone else's note can be
  reported, from the conversation.
- **Private notes** from the Notes button: requests to answer stay open,
  while the member's own refused or expired ones, conversations and
  blocks are counted disclosures; every growing group shows three rows
  behind "Show all". Asking to write from a post is established members
  only; a note held for crisis meets the support card.
- **Photos** on posts and notes: picked from the gallery, re-encoded by
  the core, reviewed by a person before anyone else sees them; an
  unreviewed photo note expires closed rather than reaching the peer.
- **The support card** dials 9-8-8 (it opens the dialer; the member
  calls).
- **The crisis check in every composer** ([ADR-0007](../adr/0007-wellness-social-first.md),
  decision 5): a post, a reply, an edit, a private note, a note request
  and a check-in shared to the square ask the core's `crisis_signal`
  on the device before the words leave (`wordsInCrisis`), and on a
  signal the support card shows at once, whatever the network says.
  The server's crisis lane still decides what is published. A send
  that fails keeps the member's words and says what went wrong once the
  card is let go; one that went closes as usual. A check-in share says
  "saved" before the share's answer, so its card is never late.
- **Sharing a check-in** to the public square, from the check-in card:
  off every time, never remembered, only with an active handle.
- **Bot replies:** a switch at the foot of the rooms, on by default; off
  hides the house bot's posts in rooms, threads and search. The core
  keeps the choice on the device and on the account.

## Small kindnesses and your days

- **Small kindnesses** (habits), a quiet card below the check-in: tick
  what you did ("What you didn't do doesn't count against you"), add one,
  remove one in two taps. More than three stay behind "Show all". With
  day modes, each can carry a low-battery version; on a low-battery day it
  leads, "counts as kept".
- **Your week, gently:** seven soft pools of light (deeper on brighter
  days), one line about showing up ("2 check-ins, 3 habits kept"), and
  the averages behind Details; this month's low-battery days when the
  member has day modes.
- **Your days:** "Write a private page" opens a quiet composer ("Private
  — nothing is shared unless you choose."); then the Sunday letter when
  there is one; then the days, newest first: today for its pages, and
  each earlier day with mood, energy, the note, the habits kept and the
  pages written that day. The inventory opens with three day groups and
  "Show all"; "Earlier days" adds fourteen.
- **A page** shows "Let Mira read this" (then "Shared with Mira"), Edit
  and Delete; delete asks once, in the platform's dialog (the web asks
  "Sure?" in place). A page's day is the member's own.
- **The Sunday letter:** off until the member turns it on in You (a
  setting on the device, as on the web). Then, the first time Today opens
  on a Sunday, Mira writes a short reflection from what the member chose
  to share; it stays through the week. A Sunday missed is not caught up.
- **Discuss with Mira:** a day with a check-in offers it, as on the web;
  Mira opens with "Can we talk about {day}?" in the composer, unsent.

## Mira's suggestions

[ADR-0034](../adr/0034-assistant-autonomy.md); `lib/assistant.dart` over
the shared screens of `dutiva_assistant` (`MiraHost`, since a memory's
`decline` is already the vault's), the core's `agent.rs` and
`journal.rs` (see [Core](Core.md#the-assistants-autonomy)). Once the
member has a habit or a check-in, Today asks once, below the habits, how
much Mira should do (never in focus, nor in the preview). At "Do the
legwork for me" she offers there: this week's Sunday letter (Do it writes
it, wherever she thinks), a low-battery version for a habit in a week with
low-battery days (opens the habit's own editor, for the member's words),
and a better time for the check-in reminder (opens the reminders). You
holds the level, what Mira looks at, pause, Look now and "What Mira did".
What she offered to remember in a conversation kept on this device waits
there too. With "Sync while the app is closed" on (Android and iOS), the sync is
followed by her look, and "Let me know when Mira leaves a suggestion"
(off by default; the system asks first) sends one quiet notification per
new suggestion, with no count and never what it is (`dutiva_notice`).
Checked on an Android 17 emulator: the closed worker completed live server
reads, Mira's quiet word was low-importance, private and posted once, and a
second look did not repeat it. Nothing is sent, and the words keep the field
guide's rule.

## Your record

From You, as on the web: "Your record" with the web's explanation, a
form (kind as chips, name, note, a date from the platform's picker,
"Add to record"), then the items, newest first, each with its kind, note
and date, an eye for "Let Mira read" / "Mira can read", and remove (a
button, or a swipe). A locally pending or refused version is named in
member-facing English or French on the item; a conflict says Dutiva has a
newer version and that the version here was not erased, never the server’s
raw `sync_conflict` code. The app bar opens the provider notes. A guide line
linked to an item opens Your record with the item marked, and FG7 offers
"Open Your record".

## Your data

From You, as on the web's "Your data": the "Who can see your journey"
card — one switch per part (the mood chart, the milestones, the journal,
Mira's patterns), each closing what she may read there and opening it
shares the same things again. The switches sync as consent state: every
device, the embedding writer and Mira's server-side context enforce the
same state; how many pages, record items and
check-ins Mira may read ("2 entries shared with Mira.") with "Stop sharing
everything"; "Let Mira use services outside Canada", off by default and
disabled while it cannot be read; "Download my data", a JSON copy handed
to the platform's share sheet (on Linux, saved in Downloads; the file in
the app's cache is cleared by the next copy). On desktop Linux and macOS the
copy is created owner-only (`0600`) before any byte is written and
atomically replaces a same-day copy; a filesystem that cannot enforce
that fails closed. Finally, "Delete account" is
asked once in the platform's dialog ("Yes, delete everything"), after
which the app is back at sign-in. The preview shows it too, with no
account: the count and stopping it work on the sample vault; consent,
the copy and erasing are disabled.

## Mira & your data

Mira's own voice (June on the phone from Google Play's packs, ADR-0004,
`june_setup.dart`), added 2026-11-21, is offered only where the phone can
run it, downloads once with its size shown, and has Remove.

[ADR-0012](../adr/0012-wellness-own-model-own-storage.md). One row on You
("Mira & your data", under the preferences, above Your data; not in the
preview) opens a calm screen of two choices, each a set of large
selectable cards (`ChoiceCard`: an icon in a soft circle, a title, one
plain line, a state chip, and for the chosen one the accent border and a
check, so the choice reads without colour). Nothing technical shows on
it: addresses, tokens and keys sit under "Advanced" on the pages it
opens.

- **Where Mira thinks** ([ADR-0018](../adr/0018-one-ai-pattern.md)).
  One card names where she thinks now ("Dutiva's cloud", "Mira thinks on
  this device", or "Your own model" with its name) with "On", or "Invite
  only" when the server's `cloud_ai_access` says no (ADR-0011), with a
  gentle line that a model of the member's own still works; unknown
  (offline) shows nothing rather than guess. It opens the shared "Where
  Mira thinks" screen (`mira_thinks.dart`: `dutiva_device_ai`'s
  `WhereItThinks` in Wellness's words, `WellnessThinks`), the same screen
  Invest's Tally has:
  - three choices: Dutiva's cloud, this device, your own model;
  - **this device:** the platform's own model (Gemini Nano, Apple's,
    Chrome's: "Get" it where it can be fetched), else Gemma 4 E2B,
    "Download Gemma 4 E2B (2.6 GB)" (2.0 GB in a browser), Wi-Fi only on
    a phone, its progress, Stop, and Remove (asked first); once it can
    answer, Mira thinks there;
  - **your own model:** "Find it for me" tries the core's
    `own_model_suggestions` and names what it found; the found models
    as chips; under a folded "Advanced", the address (`http` only on
    this computer or the home network, `https` for a provider), the key
    or token (obscured, never filled back; empty keeps a kept one) and
    the model's name. A plain note says a cloud provider receives what
    the member says, under its terms; "Use this model" keeps it and
    switches; "Forget this model" asks first (an adaptive dialog:
    Cancel, keep the conversations, or delete them too:
    `clear_own_model(forget_talks)`).
  Back on Mira & your data after a change, Mira's conversations are the
  new mind's and a line says so.
- **A turn on this device** (`mira_device.dart`): the core builds it
  (`assistant_turn`, after the crisis check, filing the member's words),
  `dutiva_device_ai` streams the engine's words into her bubble as they
  come, and the core files the whole reply (`assistant_answer`); a model
  that can't answer gives the words back to the composer; Stop keeps
  what had arrived. A crisis turn never reaches the model: the core files
  the fixed reply and the 9-8-8 card shows. Her greeting on Today and the
  Sunday letter are asked of the same model (`assistant_ask`).
- **Where your words are kept.** Three cards: "Synced with Dutiva" (the
  default), "This device only" (asked first in the adaptive confirm, then
  `set_storage_mode('device')`; the card links to Your data for the copy
  that is the member's backup; back to synced asks nothing), and "Your
  own server", which opens a sheet (a dialog from 840): paste the connect
  link (`https://…/app/?server=…&key=…`) and the address and public key
  fill themselves under "Advanced"; "Connect" keeps them and opens the
  app again. "Back to Dutiva's server" asks first, then does the same.
- **Mira.** On her own model her header says "On your computer ·
  <model>" under her presence line, on this device "Mira thinks on this
  device", and the photo button is gone (a local model reads none; the
  core refuses `local_no_photos`).
  Switching minds reloads her conversation (`MiraConversation.brainChanged`):
  the core answers every Mira call from the mind chosen, so the threads
  shown are that mind's. A model's failures read in plain words
  (`miraFailure`: not answering, a missing model, a token needed).
  The crisis path is unchanged.

### Her voice: the member's own provider

A third section on Mira & your data, **Her voice**
([ADR-0014](../adr/0014-wellness-own-voice.md)), with one card that opens
`OwnVoiceScreen` (`own_voice_setup.dart`): presets for OpenRouter,
OpenAI and "On my computer" (Kokoro's usual address, which speaks but
doesn't listen) fill the address and models; the member's key is typed
once, saved into the vault and never shown again ("A key is kept");
after saving, the line naming where speech goes, then two switches,
"Mira speaks with this voice" and "Mira listens through this service"
(each off without its model), and "Forget this service" after a
confirm. A switch asks the core again where speech goes
(`Speech.refresh`). The card says "Through {host}" once kept. A call in
the member's voice goes through `serverSpeech` with `own@1`
(`core.ownSpeech`, one part per sentence). 3 tests (`own_voice_test.dart`).

### Own server at boot

The member's own server is kept in the plain preferences
(`wellness.server_url`, `wellness.server_key`; `Prefs.ownServer`), since
the app needs it before any vault opens. `main.dart` and the background
sync open the core against it when both are set (`serverFor`), and
against the build's `SUPABASE_URL` and key otherwise. Each server keeps
its own vault, so records never mix: on a device the file is
`wellness.db` for Dutiva's and `wellness-<host>-<tag>.db` for another
(the tag is eight hex digits of the address); in the browser the vault
is `dutivaVault('wellness')` or `dutivaVault('wellness-<tag>')`, each
with its own window lock. Switching servers saves the preferences, then
`AppRestart` opens the app again: a new tree and a new boot on a device,
a page reload on the web. The vault for the new server starts signed
out, and sign-in shows one quiet line, "Signing in to your own server:
<host>", with "Use Dutiva's server". A connect link opened as the web
app's own address is offered in a confirm ("Connect to this server?"),
never applied unasked, and dropped from the address bar either way; a
server that isn't `https` is refused.

## The library

From You: the pause row, search, "What would help right now?" with one
card per theme that has something (the web's order), then that theme's
exercises and reads. Each growing group shows three behind "Show all". A
read opens in place as plain text with its source,
"Talk this over with Mira" and its paired exercise. The footnote says
what the shelf is not, with 9-8-8.

Arriving also shows one exercise for the time of day ("For this
morning"…: the web's kinds per phase, rotating daily among equals) and,
when there are topics, the way into the **Knowledge Centre**. A search
also lists matching topics. The Knowledge Centre groups topics by area
in the web's order; a topic shows its paragraphs, "Talk this over with
Mira", its related read (opened in the library), "How sure is this?",
where sources differ or stop short, and its sources with what each was
used for and what to keep in mind. A draft says it waits for review
(only staff see one). "Or see the whole shelf." opens every theme at
once.

**The review desk** (staff only; the server decides who): from the
Knowledge Centre's app bar. Sources to approve, topics to publish and
what is live, each with both languages, the passages behind it and what
is worth a look. Going ahead asks for one confirmation; sending back (or
withdrawing something live) needs a note; a topic says which sources
must be approved first. After the desk loads and after each decision,
the app makes what review let through findable by Mira; when the
embedding model is down, a notice says how many items wait, with "Try
again". Each review group shows three rows behind "Show all".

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

## The field guide

The web's `GuidePage` (`WellnessGuide`, ported at `c04af9f`), reached
from You:

- Nine sections in a fixed order, the count ("3 lines across 2
  sections") and "Private. Mira reads a section only if you let her."
  No progress, nothing to complete.
- Adding a line offers only the kinds the core accepts for the section
  (`guide_section_kinds`); day modes take a mode. Starters fill the
  field and never save; they are open by default in an empty section.
- A line from Mira says "with Mira". A line not affirmed for 120 days
  asks "Still true?". A locally pending or refused version is named in
  member-facing English or French on the line; a conflict says Dutiva has
  a newer version and that the version here was not erased, never the
  server’s raw `sync_conflict` code.
- **Day modes on Today:** once s4 has a line, the check-in asks "What
  kind of day is it?" (unset by default; tapping again clears it) and
  shows the member's own notes for the mode picked.
- **The hard-day card:** a quiet link under the check-in once s6 has a
  line.
- **Gentle checks** under a line being written (the core's FG1, FG4,
  FG7): a long line can become a note, grading words get one kinder
  wording to take, a diagnosis or medicine is pointed to the record.
  Each has "Keep as is"; none blocks adding the line.
- **Links:** any line can point at a pause, an exercise, a path or a
  read ("Link"), and opens it in one tap; each picker group shows three
  choices behind "Show all". While a move is written, FG5
  offers the exercise or pause it names; the link goes with the line
  when it is added.
- **Sign pairs (s5):** a move can answer a sign ("When …"); the section
  shows each sign with the moves under it, then the rest; a section's
  inventory shows three logical groups behind "Show all".
- **Habits in links:** a line can link to a habit; opening it ticks the
  habit for today or sets its low-battery version. FG3 offers that
  version when a big move is linked to a habit.
- **Earlier versions:** a version is kept when the member leaves the
  guide after changing it (and before the list opens); the list shows
  three behind "Show all", and "Bring back" restores one and keeps the
  result as a new version.
- **Notes for my provider** (app bar, and Your record's): the name on the
  account when there is one, the last 30 days in the member's own words
  and counts, the lines they ticked "In my provider notes" (s9, s5, s8),
  and Your record by kind, to copy. Journal pages never go in.
- **Record items in links:** a line can link to an item on Your record.
- Not native yet: markers (off on the web too).

## Icon and launch screen

The launcher icon is a sprout before a low sun, on a hill, on sage
(redrawn 2026-11-29; the master is `packages/dutiva_design/marks/wellness.svg`): an adaptive icon (`mipmap-anydpi-v26`, vector foreground) with a
themed variant for Android 13's tinted icons, and bitmaps for Android 7
and iOS drawn by `tool/brand_icons.py`. The launch screen is the app's
own background (`#FDF8EC`, dark `#0F1B14`, the shared base's `floor`; the window behind the app uses it too, so a resize never flashes white) with the mark: the system
splash on Android 12 and later, a layer list before, a storyboard colour
asset on iOS. Seen on the Android 17 emulator.

## Running it

```bash
cd apps/wellness && flutter run --dart-define=DUTIVA_PREVIEW=true      # the preview vault, no server
cd apps/wellness && flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
cd apps/wellness && flutter build apk --release --target-platform android-arm64,android-x64
```

Android push registration additionally takes the Wellness Firebase app's
public configuration as dart-defines (none is a delivery secret; APNs
signing keys and FCM service-account credentials stay in the backend).
iOS registers with APNs directly through Runner and needs no Firebase
configuration:

```bash
--dart-define=FIREBASE_PROJECT_ID=...
--dart-define=FIREBASE_SENDER_ID=...
--dart-define=FIREBASE_ANDROID_API_KEY=...
--dart-define=FIREBASE_ANDROID_APP_ID=...
```

The Firebase Android app is package `ca.dutiva.wellness`; the iOS bundle
and the backend's APNs topic are `ca.dutiva.dutivaWellness`. Without the
Android dart-defines the app still runs; Android reminders stay hidden, as
they do when a platform cannot receive push.

The Supabase settings are Wellness's own project, never Invest's or
Dutiva Web's. The launch activity is
`ca.dutiva.wellness/ca.dutiva.dutiva_wellness.MainActivity`.

**On the web ([ADR-0008](../adr/0008-web-apps.md)):** `web/` holds the
page, the manifest ("Dutiva Wellness", standalone, the theme's
background in both themes) and the icons `tool/brand_icons.py` draws.
The app builds for Wasm with the real core: `tool/build_web_core.sh`
builds the core and bridge into `web/pkg/`, then Flutter builds the
app. With `DUTIVA_PREVIEW=true` it opens the core's seeded preview vault
in the browser (SQLCipher in memory, nothing sent). Seen in Chrome: the
four places, Story's shelves from the core, and a Mira suggestion
confirmed into What Mira remembers.

```bash
tool/build_web_core.sh wellness           # in WSL (--dev: a debug core, faster to build)
cd apps/wellness && flutter build web --wasm --no-web-resources-cdn --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
dart run tool/web_shell.dart wellness     # stamps the offline shell; from the repo root
```

`--dart-define=DUTIVA_PREVIEW=true` builds the preview instead, and
`-t integration_test/four_places_preview.dart` the tests' fake core.

**The installable app:** `web/sw.js` is the offline shell. The page
tries the network first, asking the server itself rather than the
browser's HTTP cache so its headers (the Content-Security-Policy above
all) are always current, and falls back to the cached app. The app's own
files use the cache for the page's stamped build first, then the
network. A build cache counts only after a completion marker is written
following its whole precache; if the page names a build whose complete
cache is absent, the worker uses the network rather than another build's
files. Offline, it serves only a cached page stamped with its own build,
so a slow network or interrupted update cannot mix two builds. An open
tab keeps the cache for the build it is running until it closes or moves
on, so cleanup never pulls its files out from under it. The renderer
stays cache-first while the page is the worker's build, its cache named
for its files. Until 2026-11-20 the app's files were cache-first without
this version check, so a page fetched fresh ran the previous build's
code: every member was one build behind after a deploy, and a browser
that rarely visited far behind. Until 2026-12-03 a four-second network
timeout could still fall back to the previous build during an update.
The shell never touches another origin, so the member's data goes only
through the core. `tool/web_shell.dart` stamps it after each build: a
version hashed from the built files, so a new build is a new cache (the
version goes into the page too, as
`dutiva-build`, so each build changes the page and every browser fetches
it whole: a "not modified" reply carries no Content-Security-Policy, and
a page that never changed kept the policy of the copy first cached; the
precache is fetched from the server, never the HTTP cache), and what a cold start needs, precached (about
18 MB raw). The app runs on skwasm, Flutter's faster renderer, which draws on its own
thread (`flutter build web --wasm`; a browser without WasmGC falls back to
the JavaScript build on CanvasKit by itself). From 2026-11-18 to
2026-11-19 it was forced onto CanvasKit: Flutter 3.47.9's skwasm corrupted
its memory drawing Mira's figure. Flutter 3.50.1 fixed it: a minute of
her animating, in Chrome with and without a GPU, gave no error. Measured
on a phone-size page with the CPU slowed 4x, skwasm held about 60 frames a
second through tab switches, page changes and scrolling where CanvasKit
dropped one to nine frames each, and opening You took a 67 to 117 ms
frame against CanvasKit's 280 ms. `tool/web_shell.dart` precaches the
renderer the bootstrap starts. Mira moves only where she's large and in a call; her avatars
(Home's greeting, Talk's row, her header) and her figure atop an empty
conversation hold a still pose that follows her expression
(`MiraFigure.animate`): redrawn every frame, her drawing held a phone's
browser near 12 to 16 frames a second, idle. The renderer is served from the app
(`--no-web-resources-cdn`), not Google's CDN: no third party on a visit,
and it opens offline. Its variant is cached on first use in a cache of its
own, named for the renderer's files (`RENDERER_VERSION`, stamped by
`tool/web_shell.dart`), so a new build with the same renderer still opens
offline; a new renderer starts a new one. A notification's tap focuses
only a window inside the app's scope. Pushes arrive with no payload; the worker shows
the web's fixed reminder, one at a time and silent. You offers "Install
Dutiva Wellness" where the browser has an install prompt
(`web/install.js`), on iPhone or iPad says how to add it from
Safari's Share menu, and on Android how to install it from Chrome's
menu, opening the page in Chrome first when another app opened it in its
own browser tab (`InstallCard`, shared from `dutiva_web`); background
sync's switch is hidden in the browser. Installed, a link to the app
opens in its window (the manifest's `launch_handler`), and the page
neither pulls to refresh nor bounces at its edges.

**The app lock in the browser** (`web/passkey_lock.js`, `web_lock*.dart`,
the same files in Invest): a passkey on the device's own authenticator
(Face ID, Touch ID, Windows Hello, a fingerprint), user verification
required, made when the lock is turned on (`enroll`, through
`deviceEnroll`) and asked for at each unlock. Unlocking never makes one:
with no passkey kept (the site's storage cleared), the app stays locked
and "Sign out" is the way out. Offered only where the browser has such an
authenticator. Like the lock on a phone it covers the app; the vault's key
is kept apart and does not wait for it, so it keeps out someone who picks
up the open device, not someone with the browser's developer tools.
Binding the vault's key to the passkey (WebAuthn PRF) is planned in
[ADR-0032](../adr/0032-web-vault-key-on-the-passkey.md).

**Reminders** (`reminders_card.dart`, on You; `web/push.js`;
`device_push.dart` and `native_push.dart` on Android/iOS; `reminders.rs`
in the core): the web's rhythm for one quiet daily push, in the web's
words. A switch turned on while this browser has no subscription (the
first one on, or any change in a second browser while reminders are
already on) asks the browser's permission and subscribes it (with the
product's public key, `--dart-define=VAPID_PUBLIC=...`, the web's
`VITE_VAPID_PUBLIC`); the address and keys go to the server through the
core. On Android and iOS the same switch asks the system's notification
permission and saves the native address through `save_device_token`: FCM
on Android, the operating system's APNs device token on iOS through
Runner's direct platform channel (Firebase's iOS app-delegate proxy
stays off). A later open re-saves a rotated token without prompting;
both off, sign-out and erasure remove the server registration as their rules require. While
on: the time, the days (one always stays) and a quiet week. Both off
unsubscribe and forget the address. Notifications blocked, a browser
that can't (on iPhone, before the app is installed) and a failed save
each read as the web's line. Native delivery still needs the founder's
APNs/FCM server secrets, Android's Firebase dart-defines, iOS signing and
a live hardware wake. A refusal from the browser's push service reads as the
failed save. 9 widget tests plus 6 native-registration tests.

**Carrying a memory** (ADR-0002) in the browser: sending uses the
browser's share sheet (`navigator.share`, through `share_plus`);
receiving uses the manifest's share target, which posts the text to the
offline shell (a `POST` to `./?share-target`, so the words never sit in
an address or a server log); `sw.js` keeps it in the `dutiva-carry`
cache and opens the app at its plain address, `CarryInbox` takes it once
(the cache emptied as it is read), and the app shows it in full to keep
or let go. An address's `?text=` from an older manifest is still read
once and cleared. Seen in Chrome, before the move to `POST`: "Keep
this?" with the shared words, and the address cleared; the `POST` path
not yet seen in a browser.
The release core goes through `wasm-opt -O3` (Binaryen, when
installed): 5.2 MB, 1.9 MB gzipped.

**Speed (measured 2026-11-18, Chrome, this laptop under load,
localhost so download time is out):** the page preloads the core, the
compiled app and the renderer together, so the core's download no
longer waits for Dart to start; the core starts after the first frame,
so the opening screen paints at once. First frame 320–440 ms and the
vault ready 570–740 ms on a warm start (the offline shell), against
470–590 ms for the first frame before. On a real network the download
adds about 5 MB gzipped in all, once. The page notes both times
(`dutivaFirstFrameMs`, `dutivaVaultReadyMs`), sent nowhere. flutter_rust_bridge's web pool now starts with two workers instead of
one per CPU thread (`tool/frb_pool.dart` rewrites the generated handler
after codegen; the pool still adds workers when all are busy): measured
five loads each, the vault was ready at 403–445 ms against 484–1001 ms
with twelve. A first visit after a new build also compiles the core
once (about 600 ms more here); the browser keeps the compiled code after
that. Not done: the same pass on a device. Seen in Chrome: the
worker in control, the renderer from the app, and the app opened with
its server stopped. The install prompt itself wasn't seen: the embedded
browser used for checks doesn't offer one.

Serve `build/web` with `Cross-Origin-Opener-Policy: same-origin` and
`Cross-Origin-Embedder-Policy: require-corp` (ADR-0008, decision 6).
Outside the preview, the browser opens the real core with its vault
kept between visits (`web_core.dart` over `dutiva_web`'s
`openWebVault`, shared with Invest; `web/vault_store.js`): the
core's encrypted bytes in the site's private file system, saved when
they change and when the tab is hidden, and its key wrapped by a
non-extractable WebCrypto key in IndexedDB. One window at a time: the
window that opens the vault holds a Web Lock (`claim`) while it is open,
since a second tab would save its own copy over the first's or bring
back a vault the first signed out of; another window says the app is
open elsewhere and opens it itself once that window closes. The shared
store can also hand the vault to a newer window (`takeOverVault`, and
`openWebVault(takeOver:)`, which Invest uses for its sign-in links and
a "Use it here" button); Wellness doesn't offer it yet. Signing out
or erasing the account also clears Mira's greeting, the letter, an
unkept guide edit and a "Download my data" copy left in a device's
cache; in the browser that copy is handed over from memory (the share
sheet, or a download). Seen in Chrome: the vault
saved encrypted (no SQLite header), the same vault reopened after a
reload, and a sign-in request from a browser worker answered offline
by an unreachable test address.

**Live (2026-11-18; unified hosting since 2026-11-28):**
`wellness.dutiva.ca/app` serves this app from this repo's one Vercel
project, replacing the old member app; the landing pages, the privacy
policy and the staff console (`/community/review`) come from the
Wellness repo's site in the same deployment, and `/fr/app` and the
member community pages redirect here. How:

1. In this repo, run `tool/deploy_web.sh --build wellness --sites
   wellness --wellness-site <wellness repo> --prod` with the live
   project's public address in `WELLNESS_SUPABASE_URL` and its
   publishable key in `WELLNESS_SUPABASE_ANON_KEY`. The script rebuilds
   the browser core, refreshes the pinned device-model runtimes, builds
   and stamps the app, validates the hardened build marker and assets,
   assembles the product site, and deploys.
2. After a rollback, promote the known-good deployment by hand (`vercel
   promote <url>`).

`/app` has its own headers there (`deploy/hosted/wellness.json` in this
repo, applied on the Wellness host by `deploy/vercel.dart`):
cross-origin isolation, and a policy with scripts only from the site,
never inline, Wasm compiled and eval allowed (flutter_rust_bridge's
loader evaluates one line at start). The policy may frame
`https://models.dutiva.ca` for the shared model store (ADR-0030). The
first deploy forbade eval and failed to open;
it was rolled back within minutes. Seen live in Chrome: the app opens
(first frame 608 ms, vault ready 946 ms, cold), and a code request for
an uninvited address gets the server's invite-list answer. The live
site sets no push key, so reminders aren't offered (as on the old app).
Not tried live: signing in with an invited address. `mira-chat` already
exposes its `x-mira-member-id` header to browsers on both of its
streamed answers, so the core reads it in the browser as on a device.

**The memory vault is live** on the Wellness project since 2026-11-20
(its migration `20261120000000_portal_memory_items`, from the memory
spec's draft): `portal_memory_items` and its functions answer, and a
signed-in sync of memories has yet to be watched end to end. Mira's
`mira-chat` reads the vault's `portal_memory_context` (live
2026-11-20), so a memory kept in this app is in her context
([Roadmap](Roadmap.md)). A project without the vault
leaves memories queued and still lands its sync
([Sync](Sync.md#memories)). The check-in's table, `portal_checkins`,
the field guide's tables and `mira-chat` are applied there and written
to the web's contract. A sync sends and pulls check-ins and the guide
before memories, so a memory failure does not hold them back.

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
- A crisis turn (ADR-0005): offline, the fixed line and the 9-8-8 card
  at once and the member's words unsent, then going when the network
  returns; online, the card at once and her reply after; the line and
  card in the member's language, an others-only signal's 911 line; a
  benign turn unmarked, and a crisis three messages back still marked;
  the 911 variant where no call can be placed; the dial button dialling
  9-8-8.
- A held crisis turn (ADR-0005, decision 3): a restarted app showing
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

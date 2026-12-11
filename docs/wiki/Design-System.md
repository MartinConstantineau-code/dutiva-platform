# Design system: `dutiva_design`

Back to [Home](Home.md). Colour, type, shape, spacing and motion for
every Dutiva client (`packages/dutiva_design`).

Every app is moving to one shared base
([ADR-0017](../adr/0017-one-shared-look.md), accepted 2026-11-22, not
built beyond its first step): Invest's role names, Invest's dark moss,
one green, the platform's own font, and Invest's web on the calm
palette. Step 1 is in: the shared base is `tokens/dutiva.json`, which
Invest and HR read; Wellness still has its own file until step 2. An agent redesigning any app starts at
[Unifying the look](Unifying-the-Look.md).

## One token source, every client

Each product's tokens live in one file in `packages/dutiva_design/tokens/`
(ADR-0001, section 6), over the shared base `dutiva.json` where the file
names it (`"base": "dutiva"`, ADR-0017). The base holds every shared
role (surfaces, lines, text, the one green, the statuses), the shapes,
the type scale, spacing, layout and motion; a product's file adds only
new roles, new keys, its own status words and its faces.
`tool/gen_tokens.dart` merges the two and fails if a product redefines
anything the base sets, or puts one status word under two colours. It
writes each client's constants:

| Source | Flutter | Compose (Wear OS now, Android XR later) | Swift (watchOS, visionOS) |
|---|---|---|---|
| `dutiva.json` + `invest.json` | `lib/src/tokens.g.dart`, in `dutiva_design.dart`: `DutivaTokens`, `Radii`, `TypeScale`, `Space`, `Fonts`, `Motion` | `native/kotlin/ca/dutiva/design/DutivaTokens.kt` | `native/swift/DutivaTokens.swift` |
| `wellness.json` | `lib/src/wellness_tokens.g.dart`, in `wellness.dart`: `WellnessTokens`, `WellnessRadii`, `WellnessTypeScale` and the rest | `native/wellness/kotlin/ca/dutiva/design/WellnessTokens.kt`, a folder of its own so the Invest watch app does not compile it | `native/wellness/swift/WellnessTokens.swift`, likewise |
| `hr.json` (shares every token, ADR-0019) | `lib/src/hr_tokens.g.dart`, in `hr.dart`: `HrFonts`, HR's one token of its own (Lora for titles); `hrTheme` is the shared theme with titles in Lora. Every colour is read from `DutivaTokens.of` | none | none |
| `mira.json` | `lib/src/mira_tokens.g.dart`, a part of `wellness.dart`: `MiraInk` (one name per colour of Mira and her room) and `MiraPalette`, a theme extension with the **day room** (light theme) and the **evening room** (dark theme). Her skin, hair and clothes are the same in both; the evening room is the day's room colours dimmed, the lamp and window glow its own. `wellnessTheme` installs the one for its brightness. Every colour `tool/gen_mira.dart` draws is a name here | none | none |

```bash
dart run tool/gen_tokens.dart           # after editing a token file
dart run tool/gen_tokens.dart --check   # fails if a generated file is stale
```

Never edit a generated file.

**The Swift output** is plain Swift, so it compiles on Linux as well as
on Apple platforms:

- `DutivaColor` (`WellnessColor`) holds one colour as `0xAARRGGBB` in
  sRGB, with `red`, `green`, `blue` and `alpha` as fractions. Where
  SwiftUI exists, `.color` gives the SwiftUI `Color`.
- `DutivaTokens.dark` and `.light` are `DutivaColors`, one property per
  semantic name; Invest's has `status(_:)`, the same mapping as Dart and
  Kotlin.
- `DutivaTokens.Radius`, `Size`, `Space` and `Layout` hold points as
  `Double`, `Font` the family names, and `Motion` each duration as a
  Swift `Duration`.

The Swift check (`bindings/uniffi/swift-check`, the `DesignTokenTests`
suite) compares every colour in both themes and the scales against the
JSON, on Linux with Swift 6.4.2. No Apple app uses the Swift output yet,
and it has not been built with Xcode.

The rest of this page is Invest's: its `docs/BRAND.md` is the spec and
its `src/styles/tokens.css` the web implementation. The brand calls the
look "obsidian terminal": a dark, quiet instrument console where the
numbers are what glow. Wellness's are [below](#wellness).

## Rules

From Invest's `BRAND.md`, and enforced where a test can:

- **Semantic tokens, never literals.** Screens read colours through
  `DutivaTokens.of(context)` by meaning (`panel`, `text2`, `neg`), never
  as hex values, and never branch on the theme.
- **Two designed themes.** Dark is the signature; light is a designed
  peer, not an inversion. Verify every screen in both.
- **The contrast floor** (`test/tokens_test.dart`, both themes): every
  text and status colour holds 4.5:1 on every surface rung; control
  borders (`lineStrong`) hold 3:1; labels on filled controls (`onFill`)
  hold 4.5:1 on every fill. The test's maths reproduces the ratios
  `BRAND.md` publishes (4.72:1, 4.57:1).
- **One accent.** `signal` owns interaction: links, focus, primary
  actions, selections. Status colours carry status only.
- **A move carries its sign.** A delta always shows `+` or `−`; hue
  never carries direction alone.
- **Shapes are native:** rounded the way Android and iOS round. Buttons
  and chips are pills; fields 12 px; cards and floating buttons 16 px;
  dialogs and sheets 28 px. This is the founder's decision (2026-11-10),
  for the native apps and the web alike. Invest's `BRAND.md` records it
  as decision D37 in `EXPERIENCE.md`, with the same radius scale, and it
  replaces the old near-square rule. The web follows it through the
  same four tokens in its `tokens.css` (`rounded-field`, `-panel`,
  `-sheet`, `-pill`).
- **Motion is functional:** short, and the platform's own page
  transitions (predictive back on Android, Cupertino on iOS).
- **Icons** come from `lucide_icons_flutter` only. No emoji anywhere.
- **Every screen is adaptive:** phone, tablet, and a resizable laptop
  window are all first-class; keyboard, mouse and trackpad work
  everywhere; nothing assumes touch.

## Cognitive accessibility

[ADR-0038](../adr/0038-cognitive-accessibility.md) makes
neurodivergent-accessibility behavior part of the shared platform rather
than a per-app treatment:

- `dutiva_access` owns the seven device-local access settings. High
  contrast (`<app>.high_contrast`) strengthens text, secondary text,
  borders and controls inside the product palette, and joins the
  device's own high-contrast request; it is not a separate theme.
- `dutiva_design/motion.dart` owns `motionStyle(context)` plus the
  picker and Cupertino-popup wrappers for surfaces Flutter does not
  expose to it, and `motionDuration` for implicit control animations.
  Reduced motion stills page transitions, sheets, dialogs and small
  fold-out motion while preserving native navigation and back gestures.
- `dutiva_access` also owns the scan primitives: `SectionLabel`,
  `Disclosure`, `CappedList` and `CappedWrap`. Apps keep only their own
  count wording. Expansion is explicit, order is stable, and long
  collections never become unlimited streams. Invest’s holdings stay in
  fixed ticker order, so market moves never rearrange them.
- `MeasureBar` is the shared bounded-measure pattern: a written label,
  exact digits, a restrained visual bar and optional plain-language
  detail. Use it for percentages, scores and bounded progress, never for
  indeterminate loading.
- Product copy stays calm: no artificial urgency, streak pressure,
  comparison loops or reward theatrics. Direction uses words, signs and
  arrows rather than alarm or reward colours. Domain terms such as an
  emergency fund or a real operational severity are still allowed.

## Native feel

Every screen should feel native on the device it runs on
([`AGENTS.md`](../../AGENTS.md), rule 8). Mobile form factors come
first. The tokens set the look; the platform sets the behaviour.

| Area | Rule | Invest app today |
|---|---|---|
| Shapes | Rounded as the platforms round: pill buttons and chips, 16 px cards, 28 px sheets and dialogs | Done (theme) |
| Navigation | Bottom navigation bar on phones (the Cupertino tab bar on iOS), navigation rail on wide windows; each tab keeps its own stack | Done: Portfolio and You (`home_shell.dart`) |
| Controls | `Switch.adaptive`, adaptive dialogs, segmented controls and progress indicators | Done (`adaptive.dart`): Cupertino on iOS, Material 3 elsewhere |
| Back and transitions | Predictive back on Android, swipe back on iOS | Done: `PredictiveBackPageTransitionsBuilder`, `enableOnBackInvokedCallback` in the manifest; back pops within a tab first; tapping the current tab returns to its root |
| Scrolling | In the browser a mouse wheel glides, as on the pages around the app; a trackpad and touch keep Flutter's own physics; reduced motion moves a notch at once | Done in both apps (`package:dutiva_design/wheel_glide.dart`, `GlideBinding` first in `main`): Flutter alone moves a 100 px notch in one frame. Measured in Chrome (2026-11-18), Home, Story and You hold about 56 frames a second, with no long frames, under wheel and touch |
| The paintings in the dark theme | The Journey, Listeners and other paintings are on cream paper: in the dark theme they never sit on the page as a bright slab | Done (2026-11-20): `artTint` (a colour token: white in the light theme, a dusk sage, #9AA08C, in the dark) multiplies `ArtBanner`'s painting, so the paper becomes dusk and the painting keeps its colours, muted. White applies no filter. Reviewed in a dark-mode pass of every place at phone and laptop sizes |
| Reduced motion everywhere | The system's setting or the app's own stills every page, sheet, dialog and fold-out, not only the app's own animations | Done in every app (ADR-0038): Flutter's page transitions, sheets and dialogs don't check `disableAnimations` on their own. `StilledPageTransitionsBuilder` wraps each platform's builder (and its delegated transition) to show the page at once; `motionStyle(context)` (`dutiva_design/motion.dart`) gives every sheet and dialog `AnimationStyle.noAnimation`; the date/time picker and Cupertino-popup wrappers cover Flutter's exceptions; `motionDuration(context, duration)` stills the few implicit control animations. Windows and Fuchsia get the fade forwards explicitly, as Linux does. Page-motion coverage is `packages/dutiva_design/test/page_motion_test.dart`; sheet and dialog coverage is Wellness's `motion_test.dart` |
| Motion cost in the browser | Anything moving redraws the whole screen in the browser (no layer cache), so what is costly to draw is paid on every frame of every scroll, tab switch and transition | Measured on a phone-size page with the CPU slowed 4x (2026-11-19, three runs each): Mira's still avatar (her full vector drawing, on Home and Listeners) cost eight or nine dropped frames after each tab switch. A still figure is now drawn once into an image (`SnapshotWidget`, redrawn when she changes): switching to Listeners went from 8 to 2 dropped frames, Home 9 to 3, closing a page 150 to 83 ms, Mira's conversation opening 250 to 183 ms. Tried and not kept (no gain measured): the slide instead of the fade forwards in the browser, no fade on tab switches, removing the hero's and the cards' shadows. Still open: the first time each screen or scroll shows (the browser compiling its shaders) and building You or Mira's conversation take one long frame (about 270 and 180 ms at 4x slower, a quarter of that on a recent phone) |
| Lists | Swipe actions where a list invites them | Done for memories (swipe away, then Undo) |
| Feedback | Haptics on commits and toggles | Done (`Feel`: a tick for a choice, a firm tap on save, send or remove) |
| System bars | Edge to edge, bar icons styled per theme | Done (`systemBarsFor`, edge-to-edge at start) |
| Keyboard and bars | Sheets and forms clear of both | Done (tested at a 400 px keyboard and a 64 px navigation bar) |
| Touch targets | At least 48 px | Done: buttons are 48 px tall; Material pads smaller hit areas to 48 |
| Type | The platform's own fonts, tabular figures for money; a product's title face where ADR-0017 allows one | Invest: done, the system font throughout (money with tabular figures). HR: the platform font, with Lora for page and card titles (`hrTheme`, `hrDisplay`; the founder's decision, 2026-11-22). Wellness: the bundled DM Sans, with Lora for titles (the founder's direction, 2026-11-19, replacing Newsreader and the platform font) |

## Colour tokens

| Token | Use | Dark | Light |
|---|---|---|---|
| `void_` | Page void, overscroll | `#0B140E` | `#F7EEDA` |
| `floor` | App floor, app bar | `#0F1B14` (moss) | `#FDF8EC` (cream: Wellness's and the prototypes' page, the founder's decision, 2026-11-22) |
| `panel` | Panels, cards | `#16241B` | `#FFFEF9` (paper) |
| `raised` | Sheets, dialogs, banners | `#1C2D22` | `#FBF6E9` |
| `line` | Hairline borders, decorative | `#2A3D30` | `#E2D9C4` |
| `lineStrong` | Control borders (3:1) | `#71877A` | `#7A7466` |
| `text1` | Primary text | `#F1EAD6` (parchment) | `#18233A` (navy ink) |
| `text2` | Secondary text | `#D6DCCB` | `#3D4A63` |
| `text3` | Labels, muted text, disabled controls | `#A9B3A6` | `#5C667B` |
| `signal` | Interaction accent | `#7FBF9A` | `#27573A` (forest) |
| `signalSoft` | Accent wash, selections, the check-in card | `#7FBF9A` at 14% | `#27573A` at 10% |
| `pos` | Outcome-positive statuses | `#7FBF9A` | `#27573A` |
| `neg` | Failures, destructive actions, outcome-negative statuses | `#F0A898` | `#9A3B2E` |
| `warn` | Stale, degraded, caution, "needs a look" | `#D9B95A` (gold) | `#7A5B0A` |
| `info` | In flight, informational | `#A9C2E8` | `#13294E` |
| `onFill` | Label on a filled control | `#0F1B14` | `#FFFFFF` |
| `scrim` | Behind a modal | black at 72% | `#0A1730` at 45% |
| `ambient` | A faint gold warmth over the floor | `#D9B95A` at 5% | `#D4AF37` at 8% |
| `navy`, `navySoft` | Every app: the ink accent (a thread's knots, a meter's fill); its wash | `#A9C2E8`, at 14% | `#13294E`, at 8% |
| `gold`, `goldSoft` | Every app: care moments, the decisions about a person (text, a card's edge); its fill | `#D9B85C`, `#1F281B` | `#7A5F10`, `#F3E5B8` |
| `clay`, `claySoft` | Every app: a warm highlight; its fill | `#CF9070`, `#36261B` | `#8E5235`, `#F0DFD0` |

`ambient` is Invest's own; every other row is the shared base
(`dutiva.json`), the one palette every app uses (ADR-0017, Amended).

These are the calm palette (the founder's choice, 2026-11-20,
[ADR-0013](../adr/0013-invest-steadying.md)), drawn from
`docs/prototypes/invest-calm.html`; they replace the web brand's
near-black and signal green in the native apps (the phone app and the
watch). The tightest pairs: `text3` on `void` in light (5.0:1),
`text3` on `raised` and `lineStrong` on `raised` in dark (6.69:1,
3.76:1); `tokens_test.dart` measures every one.

`DutivaTokens.of` falls back to `dark` when a theme carries no tokens.
Themes switch without blending the two palettes.

## Status colours

Each status has one fixed colour, set once in the token file and read
with `t.status('pending')`. A screen never picks a status colour itself.

| Colour | Statuses |
|---|---|
| `pos` | healthy, on_track, achieved, executed, accepted, tailwind, verified, resolved, met, strong |
| `warn` | drifting, behind, expired, stale, medium, exposed, partial, expiring, reopened |
| `neg` | broken, missed, failed, headwind, rejected, critical, high, gap, refused, lapsed |
| `info` | queued, acknowledged, monitor, low, guarded |
| `signal` | draft, new, pending, live |
| `text3` | cancelled, dismissed, archived, not_applicable |
| `text2` | active, and any status not listed |

`rejected` is the native app's addition (an entry the server refused);
it reads like `failed`. Sentinel's words (ADR-0024) name a finding's
severity (`critical`, `high`, `medium`, `low`; `info` reads as text),
a posture band (`strong`, `guarded`, `exposed`; `critical`), an asset
proven (`verified`), a finding a passing check closed (`resolved`) or
that came back (`reopened`), a control's state (`met`, `partial`,
`gap`, `not_applicable`), a refused probe and a lapsed attestation; each
chip also says its word. A pending cash entry is a proposed move, so it
takes `signal`; `warn` is for what is stale or degraded, such as a sync
failure.

## Type

| Token | Size | Use |
|---|---|---|
| `TypeScale.labelSmall` | 11 | The smallest labels |
| `TypeScale.label` | 12 | Labels, footnotes, timestamps |
| `TypeScale.bodySmall` | 13 | Secondary lines |
| `TypeScale.body` | 15 | Body text and prose (Wellness's size, the founder's decision, 2026-11-22) |
| `TypeScale.bodyLarge` | 17 | Emphasized body, long prose |
| `TypeScale.data` | 14 | Data values: figures, tables, money (`dataStyle`'s default) |
| `TypeScale.dataLarge` | 15 | A larger data value, such as account balances in lists |
| `TypeScale.title` | 20 | Sheet and dialog titles |
| `TypeScale.input` | 22 | Amount and code fields |
| `TypeScale.heroSmall` | 28 | A secondary hero figure (cash across accounts) |
| `TypeScale.hero` | 32 | The hero figure (an account's balance) |

The web uses two faces: **Inter** (`Fonts.text`) for chrome and prose,
and **JetBrains Mono** (`Fonts.data`) for data values. The native apps
use **the platform's own font** instead (SF Pro, Roboto), as AGENTS.md
asks: the founder's decision, 2026-11-11. Neither face is bundled, and
the token names stay for the web. Data values go through
`dataStyle(size:, color:, weight:)`: the system font with tabular
figures, so columns of money line up. It does not fall back to the
system monospace, which on Android reads as typewriter text (seen on the
emulator, 2026-11-10).

## Shape, spacing, layout, motion

| Token | Value |
|---|---|
| `Radii.control` | 12: text fields, notices |
| `Radii.panel` | 16: cards, banners, floating buttons |
| `Radii.sheet` | 28: dialogs and bottom sheets |
| `Radii.pill` | 999: buttons (as `StadiumBorder`) and chips |
| `Space.xs` … `Space.xxl` | 4, 8, 12, 16, 24, 32 |
| `wideBreakpoint` | 840: at this width and above, layouts go two-pane |
| `readingColumn` | 720: a page of reading and forms |
| `paperColumn` | 820: a document, at about its paper width |
| `workingColumn` | 1200: a list, a grid or a dashboard |
| `twoPanes` | 1200: from here a list and the item opened from it sit side by side |
| `railExtended` | 1280: from here the rail names its places beside their icons |
| `minTarget` | 44: the smallest touch target on narrative surfaces |
| `Motion.fast` | 150 ms |

## On a computer

The apps are phone first; on a laptop or a desktop browser they behave
as pages on a computer do (the desktop audit, 2026-11-30, on HR, then
every app). The pieces are shared, so an app takes them rather than
drawing its own:

- **`frame.dart`.** `DutivaPage` is a page: its content in a column
  (`PageWidth.reading`, `paper`, `working` or `full`) while the page
  scrolls from anywhere in the window, its scroll bar at the window's
  edge; its app bar lined up with the column; its text selectable; an
  optional footer that stays in view (Save on a long form). `TwoPanes`
  sets a list and the item opened from it side by side from
  `twoPanes`. `DutivaRail` is the rail every app draws: labels beside the
  icons from `railExtended`, the product's mark and name at the top
  (`RailBrand`), an action pinned to the bottom (`RailAction`: an app's
  settings). `DesktopKeys` gives the keyboard Escape (back a page, or out
  of a field), Home, End, Page Up and Page Down (the page in view),
  Ctrl+K or ⌘K (the find box, `showQuickFind`: places and, in HR,
  people, cases and templates) and Ctrl+1… (Alt+1… in the browser, whose
  Ctrl+digits switch tabs). `FocusRingLayer` draws one ring around the
  key in focus when the keyboard moves it. `MarginWheel` lets the wheel
  over a narrow column's margins scroll it (Wellness's `ReadingColumn`).
  `keepSemanticsOn` keeps the page's text readable by the browser (find
  in page, screen readers, translation) from the first frame.
  `confirmComputerLock` says, before the browser asks to save a passkey
  for the app lock, what it is about to ask; `LockText` words the lock
  for a computer (Windows Hello, Touch ID or a passkey, not Face ID).
- **`places.dart`.** Every page has an address and a tab title: the app
  is `/app`, a place `/app/people`, a record `/app/people/<id>`, the title
  "Ada Lovelace · People · Dutiva HR". The browser's Back and Forward,
  a bookmark and a link reach the page, on each app's own stacks (one per
  place). `useAppPathUrls` (in `main`, before `runApp`) gives the apps
  plain paths, without a trailing slash; `PlacesDelegate` and
  `PlacesParser` go to `MaterialApp.router`; a shell mixes in
  `PlacesShell` (its places' paths and names, `resolvePlace` for an
  address no stack holds) and opens a record with `openPlace`. The
  deploy serves every `/app/<path>` without a file extension from the
  app's page (`deploy/vercel.dart`, `deploy/middleware.js`).
- **`markdown.dart`.** `MarkdownText` draws an assistant's reply
  (paragraphs, headings, lists nested by their indent, bold, italic,
  code, links) instead of showing its asterisks; the person's own words
  stay as typed. A symbol a model writes (⚠, ✅, ❌, 📌, 💡…) is drawn as
  the matching Lucide icon in the text's colour, and any other emoji is
  left out rather than drawn in a font the page may not have;
  `markdownPlain` gives the words without marks, for Copy.

### A conversation (`dutiva_assistant`, the Advisor audit, 2026-11-30)

Every assistant's conversation draws the same pieces from
`packages/dutiva_assistant/lib/conversation.dart`, with the app's own
look (`tool/check_assistant.dart` checks each app):

- **`SendOnEnter`** wraps the box (`TextInputAction.newline`): on a
  computer Enter sends and Shift+Enter adds a line, a word being
  composed never sent; a phone's return key adds a line. The hint says
  so on a computer (`ConversationText.enterSends`).
- **`ConversationFollow`**: the list opens at its newest message
  (`toEnd`) and a new reply shows from its first line (`toNewest`, on
  the reply's key).
- **`AnswerWidth`**: a message as wide as `answerMaxWidth` allows
  (most of a phone's pane, never past a comfortable line).
- **`CopyReply`**, **`CutShortNotice`** and **`ReplyTools`** (both, with
  what the app adds beside Copy): Copy gives plain text; an answer that
  stopped before it was finished (the core's mark, or `endsMidSentence`)
  says so, with Continue sending `ConversationText.keepGoingAsk`.
- **`date_input.dart`.** `DateInput` takes a date typed as `YYYY-MM-DD`
  or picked from the calendar, and reads it back in words.

Each app's `test/desktop_test.dart` checks them at a wide window.

## Theme

`dutivaTheme(tokens, brightness)` builds the Material 3 `ThemeData`:

- **Surfaces:** scaffold and app bar on `floor`, flat (no elevation, no
  tint when scrolled). Cards on `panel` with `Radii.panel` corners and a
  `line` edge; dialogs and bottom sheets on `raised` with `Radii.sheet`
  corners. Notices (snack bars) float, with `Radii.control` corners.
- **Navigation:** the bar on `panel` and the rail on `floor`, the
  selected destination in `signal` over a `signalSoft` indicator.
- **Controls:** text fields with `Radii.control` and `lineStrong`
  borders, `signal` at 2 px when focused and `neg` on error. Filled,
  outlined and text buttons are pills; filled buttons are `signal` with
  an `onFill` label and at least 48 px tall. Switches turn `signal` when
  on.
- **Disabled controls** dim to `text3`, never to a faded accent.
- **Selections and the cursor** use `signal` and `signalSoft`. The colour
  scheme's `secondaryContainer` is `signalSoft`, so selected chips and
  segmented buttons take the accent wash, never `info` blue.
- **Chips** are pills, `lineStrong`-edged, with a `signal` checkmark
  when selected.
- **Floating action buttons** are `signal` with `onFill`, with
  `Radii.panel` corners and a slight lift.
- **Page transitions** are the platform's: predictive back on Android,
  Cupertino on iOS and macOS, fade-forwards on Linux.
- **System bars:** `systemBarsFor(brightness)` gives transparent bars
  with icons that read on the theme; the app sets it at its root and in
  the app bar theme.
- **Type:** Material 2021 typography at the sizes above, in `Fonts.text`,
  coloured `text1`.

The app passes `dutivaTheme(DutivaTokens.light, Brightness.light)` and
the dark equivalent to `MaterialApp`, and the member picks the mode on
You ([Invest app](Invest-App.md#you)).

## On the watch

The Wear OS client builds its Wear Material 3 colour scheme from
`DutivaTokens.dark` in the generated Kotlin. Watch faces are dark, so
the watch uses the signature theme only ([Wear OS](Wear-OS.md)).

## Wellness

`package:dutiva_design/wellness.dart`, from `tokens/wellness.json`,
ported from the Wellness repo's `src/index.css` (commit `995b633`). The
web calls it "calm & organic": warm cream, sage and clay in light, deep
moss in dark. The founder kept it (2026-11-18): the November 18 palette
(navy, metallic gold, a brighter green, a green-charcoal page) was undone,
and its role names stay on the original colours. Before the prototype's
light palette (below), two light colours were a shade darker than the
web's to hold 4.5:1 on `surface2`. Its colour roles are its own, not
Invest's; the table is `tokens/wellness.json` as it is:

| Token | Use | Dark | Light |
|---|---|---|---|
| `bg` | The page | `#141A13` | `#FDF8EC` |
| `surface` | Cards, sheets | `#1D251B` | `#FFFEF9` |
| `surface2` | Sunken areas | `#10160E` | `#F7EEDA` |
| `header` | The header (and hero surfaces): the page colour | `#141A13` | `#FDF8EC` |
| `text`, `text2`, `text3` | Primary, secondary, muted text | `#E9E7DA`, `#A6AF97`, `#8A947E` | `#18233A`, `#3D4A63`, `#5F6A80` |
| `border`, `borderStrong` | Hairlines; control edges | `#2D382A`, `#66755D` | `#DDDBD4`, `#868C99` |
| `accent`, `accentStrong` | Sage: actions, selection; pressed | `#93AF8B`, `#ABC5A2` | `#3A744A`, `#27573A` |
| `accentFg`, `accentSoft` | Label on a filled button; the sage wash | `#141A13`, `#28351F` | `#FFFFFF`, `#DDEBD6` |
| `clay`, `claySoft` | The warm second accent; its wash | `#CF9070`, `#36261B` | `#955738`, `#F0DFD0` |
| `gold`, `goldSoft` | The gold accent; Mira's panels (dark: a moss a step above the surface, 2026-11-20) | `#D9B85C`, `#1F281B` | `#8A6D14`, `#F3E5B8` |
| `field` | Input fill | `#1D251B` | `#FFFEF9` |
| `shadow` | The soft card's shadow tone, at 3% and 20% | `#323C28` | `#0A1730` |
| `glow1`-`glow3` | The ambient light behind member surfaces: equal to the page in both themes, so the page is one even colour (dark lost its olive-brown pools, 2026-11-20) | `#141A13` | `#FDF8EC` |

- **No status colours.** Soft counts only: nothing is scored or flagged.
- **Rounder than Invest,** as the web already is: the brand mark 12,
  fields 16, cards 24, the largest surfaces 32, buttons and chips pills.
- **The prototype's look since 2026-11-19**
  ([ADR-0010](../adr/0010-wellness-home-grove.md), decision 4): light is
  the prototype's palette (cream, paper, navy ink, forest green, gold),
  dark stays the deep moss; cards lift on a soft shadow; `GoldButton`
  draws the gold pill. Where the lines above say sage and clay lead,
  that now holds for dark only.
- **Home's hero** (`hero*` colours, `WellnessRadii.hero`, `heroFrame`,
  `heroFramePhone`): the dark fade under the words, the pale text, the
  gold rule and frame, the same in both themes since they sit on the
  painting. **Mood colours** (`mood1` to `mood5`, `moodUnsure`) are the
  check-in's dots. **`danger`** is for Report and nothing decorative.
- **Two faces,** both OFL, bundled in `dutiva_design` from
  github.com/google/fonts: **DM Sans** for chrome and prose (four fixed
  weights, `wellnessTextFamily`) and **Lora** for page and card titles
  (`fonts/Lora.ttf` and `fonts/Lora-Italic.ttf`, unmodified variable
  files). `wellnessDisplay` sets Lora's weight (500) through
  `wellnessDisplayFamily`; the platform's serif covers what it cannot
  draw. `registerWellnessFontLicenses()` puts its licence on the app's
  licence page.
- **Type** runs from 12 (labels) through 15 (body) and 17 (reading) to
  20, 30 and 36 for card, section and page titles, and 24 for the
  sign-in card's title.
- **Motion:** 150 ms for small changes; content settles in over 500 ms.
- **One reading column,** 720 (`wellnessReadingColumn`).
- **Contrast** (`test/wellness_tokens_test.dart`, both themes): text,
  accent and clay at 4.5:1 on the page, surfaces and fields; control
  edges at 3:1; button labels at 4.5:1 resting and pressed. Two light
  pairs fall short in the web's own palette and are pinned as known
  gaps: `accent` on `surface2` (4.24:1) and `clay` on `surface2`
  (4.36:1). Fix them in the web's `index.css` first, then here.
- **Not ported yet:** the time-of-day atmospheres (morning, afternoon,
  evening, night glows) and a Wellness theme builder; both come with
  `apps/wellness`.

# Wellness: the four places, design spec

**Status:** accepted design spec, signed off by the founder (2026-11-17),
with the open questions taken at their defaults (section 10)
([ADR-0049](../adr/0049-wellness.md)).
**Covers:** the structure of the whole product. That is the four places
(Home, Talk, Story, You), the components they share, and the flows
between them, on phone first, then wide.
**Doesn't cover yet:** listener matching and its screens; trust levels'
own screens; Story's medications, appointments and health-platform
data. Each gets its own spec once this one is signed off.

The spec uses the tokens of `packages/dutiva_design/tokens/wellness.json`
by name (`accent`, `accentSoft`, `clay`, `surface`, `text2`, the radii,
the spaces). It uses no literal colour or size.

## In plain language

This approved design describes a calm, consistent Santé experience across Home, Talk, Story and You. It does not cover every feature or establish that all the screens are built. See [Santé](../wiki/Wellness-App.md).

## More technical details

## 1. What the member should feel

- **One place, not four apps.** Moving between places never changes
  the look, the type, the way a card behaves or the way something is
  confirmed.
- **Calm, then warm.** The first screen is the member's own day, then
  people. Nothing blinks, counts at them or asks for attention.
- **Always safe.** Wherever the member can type, the support card is
  one signal away, and it looks the same everywhere.
- **Always clear whose face is showing.** In the community it's the
  handle. In Story and Talk-with-Mira it's the member themself. The two
  never appear in the same frame.

## 2. Navigation

| | Phone (< 840) | Wide (≥ 840: tablet, laptop, web) |
|---|---|---|
| Where | Bottom bar, the platform's own (Material navigation bar; Cupertino tab bar on iOS) | Navigation rail at the leading edge; content in `layout.readingColumn`, centred |
| Items | Home, Talk, Story, You, in that order, each with a label always shown | The same four, labels shown |
| Icons (lucide) | `house`, `messagesSquare`, `bookOpen`, `circleUser` | The same |
| Badges | None. What's waiting is said softly inside the place ("2 waiting for you"), never as a count on the bar | The same |

- **Each place keeps its own stack.** Leaving a place and coming back
  returns to where the member was.
- **Back** follows the platform: predictive back on Android, swipe back
  on iOS. Back at a place's root goes to Home; back at Home leaves the
  app.
- **Mira has no place of her own.** She's at the top of Talk, and she
  has a "Discuss with Mira" button on anything she can discuss: a day,
  a journal page, a record item, a post the member wrote.

## 3. The places

### Home: "today, then people"

> Proposed to be replaced by [Wellness: the social feed](wellness-social-feed.md)
> ([ADR-0049](../adr/0049-wellness.md)), once signed off.

From top to bottom, in one scroll:

1. **The greeting.** The time-of-day welcome and Mira's line, in the
   display face, with the ambient light behind. No card.
2. **Today's card.** The check-in (mood and energy words, the day's
   question, the growing note), then the small kindnesses, collapsed to
   one line once done. "Also share to the square" sits in the note's
   action row, off every time.
3. **What's waiting**, only when something is: a reply to the member's
   post, a note request, a "Still true?". One quiet line each, opening
   where it belongs.
> **Moved 2026-11-29** ([ADR-0049](../adr/0049-wellness.md),
> amended): items 4 and 5, and the stream's states below, are Circles'
> now, above its rooms directory. Home ends with the pauses and a read.

4. **The community stream.** The member's rooms and the square, newest
   first, in posting order:
   - each post is a card with the handle, the room, the time and the
     words (three lines, then "more");
   - the photo, if any, is shown in full width at 16:9, cropped
     gently;
   - the actions: "held" (the gesture), Reply, and the overflow
     (report; edit and delete on one's own).
   Room chips above the stream filter it (All, then each joined room).
   The composer is a card at the top of the stream: "Share with your
   rooms", opening the composer sheet (component 4.3).
5. **The end.** "You're caught up" with a small leaf mark, and below it
   one way on: a room's prompt, or "Take a pause". No more loading past
   this point.

States:

| State | What it shows |
|---|---|
| No handle yet | The stream is readable, with one card in its place: "Choose a name for the community", the rules, then the handle step. Today's card is unchanged. |
| Muted or suspended | The stream is readable; the composer card says plainly what's limited and until when, in `text2`, never in red. |
| Offline | The stream shows what was loaded, with "Showing what was here when you were last online" in its header. The composer still opens; crisis words still meet the card. |
| Quiet community | "The rooms are quiet right now", with the newest room prompt. |
| Loading | The greeting and today's card come from the vault and never wait. The stream shows three still placeholder cards: no shimmer. |

### Talk: "every conversation, one inbox"

1. **Mira, pinned first.** Her figure (`TabFigure`), her last line or
   "Talk with Mira", and a voice-call button.
2. **Requests**, when any: "sam would like to write to you", with the
   note, Accept and Not now. Declining is quiet.
3. **Conversations**, newest first: private notes now, and listener
   conversations once they exist. Each row has the other's handle, the
   last line and the time. Unread shows as the handle in the title
   weight, never a dot with a number.
4. **The search field** appears once there are more than eight
   conversations.

**One conversation view (component 4.4) for all of them.** Mira's
thread, a note thread and later a listener's differ only in the header:
- Mira's: her figure, Call, and Practices;
- a note's: the handle, Block and Report;
- a listener's: their handle, a "Listener" label, and End.

The composer, bubbles, photos, held-unsent states and the support card
are the same in all three.

States: an empty inbox ("Mira's here whenever you want her; people you
write with will show here"); offline (each thread readable, sends held
as they are for Mira); a blocked conversation (readable, no composer,
"You blocked sam" with Unblock in the overflow).

### Story: "your history, only yours"

A header says once, plainly: "Only you see this. Mira reads what you
let her." It sits beside the eye icon for Mira's access, which opens
Your data's sharing.

1. **The timeline**, newest first, one row per day. Each day groups
   that day's check-in words, journal pages, record items and Mira's
   memories made that day. A day opens to its full view with "Discuss
   with Mira". Weeks get a soft divider with the week's glance ("Kept
   5 days this week"), counted as accumulation.
2. **Shelves** above the timeline, as a row of four cards (two by two
   on phones):
   - Your record (conditions, medications and providers, as entered);
   - Field guide;
   - Hard-day card;
   - What Mira knows (with "2 to look at" when proposals wait).
3. **Add** (a single filled button): a journal page, a record item, or
   a guide line. The sheet asks which.

States: an empty Story ("This is where your days collect. Start with
today's check-in."), which links to Home's card. Offline makes no
difference: Story is the vault's.

### You

1. **Your two faces**, side by side (stacked on phones):
   - the private face: name, email, "Only you";
   - the shared face: the handle's avatar mark and handle, standing in
     plain words, and "Change handle" where allowed.
2. **Settings:** theme, language, the Sunday letter, voice replies, the
   app lock, notifications.
3. **Your data:** sharing with Mira, services outside Canada, download,
   delete account.
4. **Help and safety:** the community rules, the hard-day card, 9-8-8,
   and the standing disclaimer.
5. **The account:** sign out (which asks first), and the version.

## 4. Shared components

Each is built once in `apps/wellness/lib` (moving to `dutiva_design`
when a second app needs it). Each has a golden test in both themes.

| # | Component | Used in | The rules |
|---|---|---|---|
| 4.1 | **Card** | Everywhere | `surface` on the page, the card theme's radius, `space.lg` padding, one idea per card, no shadow in dark mode, a hairline border at 3:1 |
| 4.2 | **PersonMark** | Posts, conversations, You | The handle's initial on a soft tint picked from the handle (never a photo of the member), or Mira's figure; the "Listener" or "Bot" label beside the name, never on the mark |
| 4.3 | **Composer** | Home, Talk, edit and note sheets | A field that starts at one line and grows; photo and mic actions on the leading side, Send on the trailing side; `wordsInCrisis` before every send; the support card replaces the field on a signal; the words stay on any failure |
| 4.4 | **Conversation view** | Mira, notes, listeners | Bubbles: the member's in `accentSoft`, others' on `surface`; time shown on the day's first message and after 20 minutes of quiet; held, unsent and failed shown under the bubble in `text2` with the action ("Send now", "Remove") |
| 4.5 | **Support card** | Every composer, crisis holds | Already built (`SupportCard`); it stays identical everywhere: the title, the body, Call 9-8-8, Talk to Mira, Not now |
| 4.6 | **Confirm** | Delete, block, sign out, leave a room | The platform's dialog (adaptive), the destructive action named in its button ("Block sam"), never "OK" |
| 4.7 | **Quiet line** | What's waiting, standing, offline | One line, `text2`, an optional leading icon, the whole line the tap target (≥ `layout.target`) |
| 4.8 | **Caught-up end** | Home's stream, long threads | The leaf mark, one sentence, one way on |

## 5. The flows between places

| Flow | From → to | What happens |
|---|---|---|
| Share a day | Home's card → Home's stream | The switch, off every time; after Save the card says "Saved", and the share's result shows under it (published, being reviewed, not posted with its reason, or the support card) |
| Talk about a post | Home's stream → Talk | "Write privately" on another's post (established members) opens the request sheet; once accepted, the conversation is in Talk |
| Discuss with Mira | Story's day, a record item, a member's own post → Talk | Talk opens on Mira's thread with the item quoted above the composer, removable before sending |
| Waiting for a listener (later) | Talk | Mira keeps company in the same view, with the listener's arrival announced as a line, not a takeover |
| A crisis, anywhere | Any composer | The support card at once, the same card; Talk to Mira opens her thread; the words stay unsent until the member chooses |
| The hard-day card | You, Story, the support card | One tap, from all three |

## 6. Motion

- Switching places cross-fades over `motion.fastMs`, with no slide: the
  places sit side by side, not on top of one another.
- Going deeper in a place uses the platform's page transition, and a
  sheet slides up over `motion.settleMs`.
- A new post or message arrives with a short fade and rise of 8 dp. One
  arriving while the member is reading further down doesn't move the
  page: "New posts" shows as a quiet line at the top.
- Haptics: a light tap on Send and Save and on toggles; nothing on
  scroll or arrival.
- With reduced motion, everything is an instant change.

## 7. Wide windows

- **The rail plus one reading column,** with nothing in a second column
  except in Talk. There, at ≥ 1200 wide, the inbox and the open
  conversation sit side by side.
- **Home's stream stays one column.** The width goes to margins, not
  to more posts.
- **Keyboard:** Tab order follows reading order, and Enter sends in a
  single-line field (Shift+Enter for a new line). Escape closes a sheet.
  Ctrl+1 to Ctrl+4 switch places.

## 8. What moves from today's app

| Today | Goes to |
|---|---|
| Today tab | The top of Home |
| Community tab: rooms, threads | Home's stream, with the room chips; a room opens as a page in Home's stack |
| Community: Notes | Talk |
| Mira tab | Talk, pinned first |
| You: What Mira knows, the field guide, Your record, Your days, the hard-day card | Story's shelves and timeline |
| You: settings, Your data, the account | You |
| The library, practices, pauses | A "Library" shelf in Story, Home's caught-up end, and Mira's suggestions |

## 9. Done means

- Each place and component built as specified, with widget tests at
  phone and laptop sizes, in English and French, light and dark.
- Each screen seen on the Android emulator at phone and laptop sizes,
  in both themes and both languages, and compared with this spec.
  Differences are fixed or brought back here.
- Contrast is measured for every new pair of colours (4.5:1 for text,
  3:1 for control borders).
- No screen beyond the four places and their stacks.

## 10. Settled at sign-off

The founder signed off without answering these, so each takes the
default proposed here. Any of them can be reopened.

1. **Names:** Home, Talk, Story, You. In French: Accueil, Échanges, Mon
   parcours, Vous [FR self-authored].
2. **"Held"** is the only gesture, as `docs/DECISIONS.md` in the
   Wellness repo agreed. Its build waits on the server, so the stream
   ships without it first.
3. **The library** is a shelf in Story, and is also offered at Home's
   caught-up end.
4. **The stream** shows joined rooms plus the square.

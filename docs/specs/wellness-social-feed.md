# Wellness: the social feed, design spec

**Status:** proposed design spec awaiting the founder's sign-off
([ADR-0049](../adr/0049-wellness.md); ADR-0049: designed before built).
**Covers:** Home as a social feed:
- the check-in row and the two tabs;
- the composer and the post card;
- the private moments woven into the feed;
- profiles and following;
- the member's topics;
- the feed's ends.

**Replaces:** Home in [Wellness: the four places](wellness-four-places.md),
section 3. Talk, Story and You stay as specified there, with the
additions in section 8.

It uses the tokens of `packages/dutiva_design/tokens/wellness.json` by
name and no literal colour or size, like the four-places spec.

## In plain language

This proposed design describes a familiar social feed without ranking or counting people. It is a design proposal; see [Santé’s current implementation](../wiki/Wellness-App.md) for what is actually built.

## More technical details

## 1. What the member should feel

- **Like the apps they know.** They open on a feed, see faces at the
  top, scroll rich cards, follow people, and tap a handle to see who
  someone is. Nothing needs learning.
- **Better for having come.** Nothing ranks people, counts at them or
  pulls them on. The feed ends, and its end offers something good: a
  pause, Mira, a room's prompt.
- **Their journey is there with them.** Today's check-in, a line from a
  week ago and a milestone to share sit between posts. They're always
  marked "Only you", and never mistaken for a post.

## 2. Home, from top to bottom (phone first)

1. **The app bar**, pinned, on the ambient light:
   - the Wellness wordmark in the display face at the leading edge;
   - at the trailing edge, Search (`search`) and Activity (`bell`).
     Activity never has a badge or a dot. What's new is said inside
     Activity, and by a quiet line in the feed (item 5).
   On scroll down the bar hides, and on scroll up it returns, as
   mainstream feeds do. With reduced motion it stays.
2. **The check-in row** (section 4): circles of today's shared
   check-ins, the member's own first. It scrolls sideways.
3. **The tabs:** **For you** and **Following**, as a segmented control
   under the row. Each tab remembers where the member was in it, and
   the last tab chosen is kept.
4. **The composer card:** the member's mark and "What's on your mind?",
   with Photo and Check-in actions. It opens the composer sheet
   (four-places component 4.3), with the room or "Your followers" as
   the audience. The audience starts on the square, and the sheet says
   where the post goes before Send.
5. **The feed** (section 3): post cards, with private moments woven in.
   It also has quiet lines for what's waiting ("sam replied to you"),
   at most one, at the top.
6. **The end** (section 7).

Wide windows (≥ 840):
- the feed stays one reading column, centred, as in the four-places
  spec;
- the check-in row and the tabs sit above it in the same column;
- at ≥ 1200, a side column on the trailing edge holds the member's
  rooms (open one) and their topics (section 6). It never holds
  "trending" or "who to follow".

## 3. The feed

### The post card (four-places component 4.1, grown)

Top to bottom:

1. **The header row:**
   - the PersonMark;
   - the handle, in the title weight;
   - then in `text2`: the room, or "Following" when it reached the
     member through a followed handle, then a dot and the time ("2 h",
     "Tue");
   - the overflow at the trailing edge: Report, Mute this handle, Not
     interested in this topic; Edit and Delete on one's own.
2. **The words.** Five lines, then "more". Body size, `lineHeights`
   from the tokens.
3. **The media, edge to edge** within the card, for a photo or (later)
   a video poster:
   - up to 4:5 tall, never cropped to hide a face;
   - a video never plays until tapped.
   The milestone style (section 5) replaces the media for a shared
   milestone.
4. **The action row**, icon buttons with labels in reading order:
   - **Held** (`handHeart`): the one gesture;
   - **Reply** (`messageCircle`);
   - **Save** (`bookmark`), into Story's Saved shelf, private;
   - **Talk to Mira** (`sparkles`), on any post; it opens Talk with the
     post quoted.
   No counts beside any of them. On the member's own post, a quiet line
   under the row says "4 people held this", in `text2`. It's the only
   number, and only the author sees it.

Tapping the card opens the thread as a page in Home's stack. Tapping
the handle or mark opens the profile.

### Private moments (ADR-0049)

They're drawn on the device from the vault, and look unlike any post:

- the card on `accentSoft`, with no PersonMark;
- a lock mark and "Only you" as its first line, in `text2`;
- one action, at most, plus "Hide" in its overflow.

| Moment | When | Its action |
|---|---|---|
| Today's check-in | First in the feed until done today; then a one-line summary once | The check-in, inline, as today's card is now |
| A week ago | When a journal page or check-in from 7, 30 or 365 days ago exists | "Open the day" (Story) |
| A milestone to share | When the member marks a Story item as a milestone | "Share as a post…" (the sheet shows it in full; audience off until chosen) |
| Mira's line | Once a day, when Mira has one | "Talk with Mira" |
| Habits | Once a day, until ticked | The small kindnesses, inline |

Their placement:

- at most one private moment every five posts, and never two in a row;
- today's check-in is always first, until it's done;
- with "Private moments in my feed" off (You), only today's check-in
  stays, as a one-line link to Story.

They hide while the app is in the background: the app-switcher
snapshot shows the feed's posts, never private moments. When the app
lock is on, the lock covers all of it, as now.

### For you and Following

- **Following:**
  - posts from followed handles and joined rooms, plus the square, in
    posting order;
  - chips under the tabs filter by room (All, then each room), as the
    stream's chips do now.
- **For you:**
  - chosen on the device by ADR-0049: the member's topics,
    then how recent, with variety;
  - no chips;
  - a post shows why it's here in its header, in `text2`: "Because you
    follow sleep".
- **"Not interested in this topic"** takes the topic out of For you on
  this device. It's undone in Story's topics.
- **Hard topics** never appear in For you. In Following they appear
  with the safe-messaging cover ("This post talks about self-harm. Show
  it"), as rooms show them.

## 4. The check-in row

- **The circles:** the member's own circle comes first:
  - before today's check-in, it shows their mark with a plus, and
    opens the check-in;
  - after it, it shows their word.
  The other circles are handles who shared a check-in today, from
  people followed and rooms joined, newest first.
- **A circle:** the PersonMark at 56, ringed in `accent` when not yet
  opened today and in `border` once opened, with the mood word under
  it, never the handle alone. The ring is the only "new" signal, and
  it has no number.
- **Opening one** shows a full-screen card on the ambient light: the
  mood word in the display face, the line if any, the handle and the
  time.
  - Swipe sideways, drag with a mouse, use the arrow keys or, on a
    wide window, use the side arrows for the next. Swipe down or
    Escape closes it.
  - Its one action is Held. "Write privately" sits in the overflow
    where trust allows.
  - Nothing advances on a timer, and no progress bars run.
- **Sharing one's own:** at the end of the check-in, "Also share to
  today's row", off every time, with the same crisis check as every
  composer. A shared check-in goes after 24 hours, and the member can
  take it down at any time from their circle.

## 5. Profiles and milestones

**A profile** is a page in the current place's stack:

1. **The header:**
   - the PersonMark at 80;
   - the handle in the display face;
   - their "about" line (up to 140 characters, through moderation);
   - Follow or Following, a filled button that toggles, with a haptic
     tick;
   - the overflow: Write privately (where trust allows), Mute, Block,
     Report.
2. **Shared milestones:** a sideways row of milestone cards, newest
   first.
3. **Their posts**, newest first, with the feed's end at the bottom.

A profile has no counts, join date, trust level, "followed by" or
"also follows". The member's own profile adds "Edit about" and opens
from You.

**A milestone** is a post with a style of its own:

- a `claySoft` panel with a small leaf mark;
- the member's own words in the display face ("Back at work, three
  days a week");
- the date they chose.

It's made only from Story, by the member. Mira may suggest one in Talk;
she never makes or posts one.

## 6. Topics (in Story, private)

- **The shelf:** a Topics shelf joins Story's shelves: "What you're
  working on". It holds chips the member picks from a fixed, moderated
  list, in both languages, and can be empty.
- **Where topics come from:** each topic has a source, the member's own
  pick or a suggestion from Mira they confirmed (ADR-0049's memory
  rule). The vault keeps it, and it's never sent.
- **The shelf says what topics do:** "For you shows posts about these.
  They stay on this device."
- **"Not interested" topics** are listed under it, each with Undo.

## 7. The ends

- **For you:**
  - after at most 30 posts: the leaf mark, "You're caught up", and one
    way on (Take a pause; a room's prompt; Talk with Mira), as
    four-places component 4.8;
  - then "Switch to Following" as a text button.
- **Following:**
  - "You're caught up" where the member last left off, or after a
    day's posts;
  - then "Show older posts", a text button that loads one page per
    tap. It never loads on its own.
- **Pull to refresh** on both tabs, and a "New posts" quiet line when
  newer ones wait (as now). The page never moves under the member.

## 8. Changes to Talk, Story and You

- **Talk:** "Talk to Mira" on a post, a profile's "Write privately" and
  a check-in's "Write privately" all land here, as the four-places flows
  say.
- **Story:**
  - the Topics shelf (section 6);
  - a Saved shelf (posts saved from the feed, private);
  - "Mark as a milestone" on a day, a journal page or a record item.
- **You:**
  - "Your profile" opens the member's own profile;
  - "Private moments in my feed" (on by default) and "Share check-ins
    to today's row" (asks every time; it never switches to always) sit
    under Settings.

## 9. Motion

- The bar hides and returns over `motion.fastMs`.
- Tabs cross-fade over `motion.fastMs`.
- A new post fades and rises 8 dp, as now.
- The check-in viewer opens from the circle it came from: a scale and a
  fade over `motion.settleMs`. Swiping between check-ins follows the
  finger.
- Haptics: Held, Follow, Save and Send get a light tap. Scrolling,
  arrivals and opening a check-in get none.
- With reduced motion, everything is an instant change and the bar
  stays shown.

## 10. Every state

| State | What it shows |
|---|---|
| No handle yet | The feed is readable. The composer card reads "Choose a name for the community", and the member's circle opens the check-in (sharing to the row needs a handle) |
| No topics | For you shows newest posts from the square and joined rooms, with a private moment first: "Tell For you what you're working on", leading to Story's Topics |
| Following nobody | Following shows joined rooms and the square, with a quiet line: "Follow people from their profile" |
| Empty row | The member's own circle only |
| Offline | What was loaded, with "Showing what was here when you were last online"; private moments still show (they're the vault's) |
| Muted or suspended | The feed and the row are readable; the composer card says what's limited and until when, in `text2` |
| Loading | Private moments and the member's circle never wait; posts show three still placeholder cards, with no shimmer |
| Crisis in any composer | The support card, the same everywhere (four-places 4.5) |

## 11. New components

Each comes from `dutiva_design`'s tokens. Each gets a golden test in
both themes, and a widget test at phone and laptop sizes in English
and French.

| # | Component | The rules |
|---|---|---|
| 11.1 | **PostCard** (grown) | Section 3: header, words, edge-to-edge media, the action row without counts, the author's quiet line |
| 11.2 | **PrivateMoment** | `accentSoft`, lock and "Only you", one action, Hide; never a PersonMark |
| 11.3 | **CheckinCircle** and **CheckinViewer** | Section 4: the ring as the only signal; no timers or progress bars |
| 11.4 | **ProfileHeader** | Section 5: no counts; Follow as a toggling filled button |
| 11.5 | **MilestoneCard** | `claySoft`, the leaf, the member's words in the display face |
| 11.6 | **FeedTabs** | The adaptive segmented control: For you, Following |
| 11.7 | **TopicChips** | A fixed list in both languages; selected chips on `accentSoft` |

## 12. Words (new `Msg` pairs)

New French is marked `[FR self-authored]` in `dutiva_l10n` and goes
through `tool/fr_review.dart`.

- "For you" / "Pour vous";
- "Following" / "Abonnements";
- "What's on your mind?" / "Qu'avez-vous en tête ?";
- "Only you" / "Vous seul·e";
- "Because you follow {topic}" / "Parce que vous suivez {topic}";
- "Follow" / "Suivre", and "Following" / "Abonné·e";
- "Also share to today's row" / "Partager aussi dans la rangée du jour";
- "{n} people held this" / "{n} personnes ont accueilli ceci" (author
  only);
- "Private moments in my feed" / "Moments privés dans mon fil";
- "What you're working on" / "Ce sur quoi vous travaillez";
- "Show older posts" / "Afficher les publications plus anciennes".

## 13. Done means

- The four-places spec's "Done means" (section 9), for every new screen
  and component.
- **A test that no private moment reaches the server:** the fake
  server records every request, and no request after a feed session
  holds a private moment's words, a topic or a Story item.
- **A test that For you's order never depends on reactions, replies or
  views:** the same pool with different counts gives the same order.
- **A test that no number shows** on another's post, a profile or a
  circle, in both languages.

## 14. Open questions, with defaults

The founder may answer these at sign-off; otherwise each takes its
default.

1. **The tab names in French:** "Pour vous" and "Abonnements" (as
   Threads and Instagram say in French).
2. **Search:** handles, rooms and topics only, never people's posts by
   keyword, so a member can't look someone's history up by subject.
3. **"About" lines:** off until the member writes one; moderated like
   posts.
4. **Video:** not in this build (ADR-0049: after text and photos, once
   moderation can carry it). Its card is designed (a poster, tap to
   play, never autoplay), so it fits later.
5. **Quoting or reposting:** none. Quote-posts drive pile-ons; "Talk to
   Mira" and Reply cover what's useful.

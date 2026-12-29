# Wellness app experience

This is the detailed guide to Santé’s everyday screens, including check-ins, community, personal records and Mira. Start with [Santé](Wellness-App.md) for the product overview and limits.

## More technical details

## Contents

- [The check-in](#the-check-in)
- [Mira](#mira)
- [Arriving, pauses, practices and paths](#arriving-pauses-practices-and-paths)
- [Home's social feed](#homes-social-feed)
- [The community](#the-community)
- [Small kindnesses and your days](#small-kindnesses-and-your-days)
- [Mira's suggestions](#miras-suggestions)
- [Your record](#your-record)
- [Your data](#your-data)
- [The library](#the-library)
- [The field guide](#the-field-guide)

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
- **A crisis turn never waits on the network** (ADR-0047): before the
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

[ADR-0049](../adr/0049-wellness.md) and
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
  moderation states stay the server's words. Held is implemented in [the app](../../apps/wellness/lib/community_screen.dart), [the core](../../core/dutiva-core/src/community.rs) and [the backend migration](../../backends/wellness/supabase/migrations/20261203000000_community_holds_saves.sql); [the SQL test](../../backends/wellness/supabase/tests/holds_saves.test.sql) describes the author-only count. These source files do not establish deployment or a passing live test.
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
- **The crisis check in every composer** ([ADR-0049](../adr/0049-wellness.md)): a post, a reply, an edit, a private note, a note request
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

[ADR-0047](../adr/0047-ai-speech-autonomy.md); `lib/assistant.dart` over
the shared screens of `dutiva_assistant` (`MiraHost`, since a memory's
`decline` is already the vault's), the core's `agent.rs` and
`journal.rs` (see [Core](Core-Assistant-Autonomy.md#the-assistants-autonomy)). Once the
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

# ADR-0009: Wellness looks and feels like a social network [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0049](../../adr/0049-wellness.md).
**Date:** 2026-11-18
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Wellness: its native app, its web app and its
server. No other product.
**Amends:** [ADR-0007](0007-wellness-social-first.md), decisions 1, 2
and 3, and its rejection of "a conventional feed". Everything else in
ADR-0007 stands.

## Current reading

The founder-selected four mechanics are recorded here; the design specification remains proposed. ADR-0010 subsequently places the Grove in Circles, not Home, and changes navigation. The approved private ranking, author-only support counts, finite feed, no engagement ranking and member-only private moments stand; no proposed public counts are adopted.

The dated text below retains original rationale and decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **The founder's direction (2026-11-18):** Wellness should feel and
  look like Facebook, TikTok, Threads and X, with a large focus on
  therapeutic effect and mental health, and with the member's
  mental-health journey built into it.
- **What ADR-0007 built is the opposite shape.** It has one stream in
  posting order below today's card, no follows and no recommendations,
  and the private side never shares a frame with the community. It's
  calm, but it doesn't read as a social network: it reads as a journal
  with a community underneath.
- **What makes those apps feel alive** is mostly form:
  - the feed is the home screen;
  - posts are rich cards with an action row;
  - people as well as topics can be followed;
  - a row of short-lived updates sits at the top;
  - profiles;
  - full-screen media.
- **What makes them harmful** is mostly mechanics:
  - public counts and the comparison they invite;
  - ranking by engagement;
  - endless scroll and autoplay;
  - streaks.
  Both kinds can be separated, and the founder chose four of the
  mechanics question by question (below).

## Decision

### 1. Borrow the form, refuse the hooks

Wellness takes the mainstream feed's form:

- **The feed was Home (superseded by ADR-0010's November 29 amendment).** It has a row of today's check-ins at the top,
  two tabs, a composer, and rich post cards with an action row.
- **People can be followed**, as well as rooms.
- **Handles have a profile.**
- **Media is shown edge to edge.** Short video comes later, as ADR-0007
  says.

It keeps out the mechanics that reward distress and frequency. Each was
chosen by the founder on 2026-11-18:

| Question | Chosen | So |
|---|---|---|
| Who sees a post's support count | **The author only** | ADR-0007 stands: givers are anonymous, and no count is public |
| How the feed is ordered | **Following and For you** | Two tabs. Following is in posting order. For you is chosen by relevance to the member, never by reactions, replies, views or watch time |
| The private journey in the feed | **Woven in, visible only to the member** | Amends ADR-0007, decision 1 (below) |
| Where the feed ends | **A clear end** | ADR-0007 stands: "You're caught up", then one way on; older posts come only when asked |

Still refused, as in ADR-0007:

- follower, following, like and view counts anywhere, the member's own
  included, and lists of who follows whom;
- points, levels, streaks, "who's online" and member directories;
- autoplay, and endless loading.

### 2. For you is chosen on the device, from the member's own topics

For you orders a pool of recent published posts (from the square, the
public rooms, joined rooms and followed people) by how close each is to
what the member is working on.

- **The member chooses their topics:** sleep, anxiety, grief, work,
  and so on. They do it in Story, privately, and can change them any
  time. Mira may suggest a topic; the member confirms it, as with any
  memory.
- **The ranking runs in the core, on the device,** against the topics
  in the vault. The server serves the pool and never learns the
  member's topics, so ADR-0007's "the two faces never join on the
  server" holds.
- **What counts:** the topic overlap, how recent the post is, and
  variety (no more than two posts in a row from one room or person).
  **What never counts:** reactions, replies, views, time spent, or
  anything about the people who wrote the posts.
- **Hard topics aren't amplified:** a post the server marks as about
  self-harm or suicide is never chosen for For you. It stays in its
  room and in Following, under safe-messaging rules.
- **For you has an end:** at most 30 posts, then "You're caught up".

### 3. The private journey is woven into the member's own feed

ADR-0007, decision 1, said that no record item is ever shown in a
community frame. That changes as follows:

- **What may appear in the member's own feed:** private moments, shown
  only to them, between posts. Examples:
  - today's check-in;
  - "A week ago you wrote…";
  - a Story milestone they could share;
  - Mira's line for the day.
- **They come from the vault, on the device.** They're never sent, and
  never mixed into what the server sees.
- **They look private, always:** the private card style, with "Only
  you" and a lock mark, so they can't be mistaken for posts. Nothing
  in them is a post until the member posts it, shown in full first,
  off by default every time (ADR-0007's crossing rule, unchanged).
- **The member can turn it off:** a "Private moments in my feed"
  switch in You, on by default. It hides them from the feed; they're
  still in Story.
- **Screens that others may see:** private moments are hidden while
  the app is in the background, so they don't show in the app switcher.
  Screenshots are the member's own choice and stay allowed.

Still true: no back-reference from a post to the entry it came from,
no community content in Mira's context unless the member brings it, and
nothing private on another member's screen, ever.

### 4. Today's check-ins: a row that fades

A row at the top of Home holds the day's check-ins that members chose to
share:

- one word of mood and, optionally, one line;
- gone after 24 hours;
- the member's own circle comes first, and opens the check-in.

The rules for it:

- **No counts:** no "seen by", no view count, no reactions count.
- **The same crisis check** applies as in every composer (ADR-0007,
  decision 5).
- **Sharing is off by default every time,** as for posts.

### 5. Following is quiet

- **What a member can follow:** a handle, or a room.
- **The followed member is never told.** Nobody can see who follows
  whom, and there are no counts.
- **Blocking** removes the follow both ways.
- **Following someone grants nothing:** no way to write privately,
  which stays behind trust levels (ADR-0007, decision 7).

### 6. Profiles show what the member chose

A handle's profile shows:

- its mark;
- a short line the member wrote about themself;
- the milestones they shared;
- their posts.

It has Follow, and "Write privately" where trust allows. It never shows
counts, trust levels, join dates or anything from the private face.

## Consequences

- **A new design spec comes before code:**
  [Wellness: the social feed](../../specs/wellness-social-feed.md). It
  replaces Home in [the four places](../../specs/wellness-four-places.md),
  section 3, and adds profiles, the check-in row and the topics.
- **Core work:** the member's topics in the vault, each with consent
  and a source; For you's ranking over a pool; private moments read
  from the vault. All of it lands in both bindings (`AGENTS.md`).
- **Server work:**
  - follows (handle and room) with blocking;
  - the For you pool endpoint;
  - shared check-ins that expire after 24 hours;
  - profiles' "about" line and shared milestones, through moderation;
  - a "hard topic" mark on published posts.
  The server still writes every verdict.
- **Moderation load rises** with follows, profiles and the check-in
  row. ADR-0007 already requires people for moderation before the
  community opens past invitation.
- **The fact sheet** changes only once these are built.

## Options considered

- **Keep ADR-0007's single stream.** Rejected by the founder: it
  doesn't feel like the social products members know.
- **Copy the mainstream mechanics as well** (public counts, engagement
  ranking, endless scroll). Rejected: they reward distress and
  frequency, against the product's purpose.
- **Rank For you on the server with the member's topics.** Rejected: it
  would join the private face to the shared one on the server. On the
  device, the topics never leave the vault.
- **Keep the journey out of the feed.** Offered; the founder chose to
  weave it in, private, with the safeguards in decision 3.

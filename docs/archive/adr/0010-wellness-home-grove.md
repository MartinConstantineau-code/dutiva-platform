# ADR-0010: Home is redrawn around the grove [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0049](../../adr/0049-wellness.md).
**Original status:** see the pre-migration revision; decision substance below is retained as history.

**Date:** 2026-11-19
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Wellness: its native app and its web app. No
other product.
**Amends:** [ADR-0007](0007-wellness-social-first.md), decision 8 (the
greeting is now a card), and the Home section of
[Wellness: the four places](../../specs/wellness-four-places.md). The
changes proposed below would also amend ADR-0007, decisions 2 and 3,
and [ADR-0009](0009-wellness-feels-social.md), decision 1; none of
those is built.

## Current reading

Current accepted navigation is Home, Journey, Mira, Messages and Circles, with the Grove in Circles. ADR-0017 governs shared tokens, typography and access settings; product art remains a permitted distinction. Decision 2 is not accepted merely because the concept was approved. Public counts, check-in counts and unapproved post features still require sign-off. The asset licence and release gates remain binding.

The dated text below retains original rationale and decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **The founder's direction (2026-11-19):** a screen recording of a
  Home concept, and "implement a design like that", starting with the
  first tab, matched "in a way that it looks and feels like a unified
  product".
- **The concept, top to bottom:** a welcome card with the date; the
  check-in as coloured mood tiles with sliders; Mira's corner on a warm
  panel; a composer card; "Your grove", a finite feed of rich post
  cards with a tag, a supportive gesture and its count, replies and
  save; a "You're all caught up" card.
- **Where it fits what exists:** the palette (cream, sage, clay), the
  finite feed, posting order, the clear end and privacy by default are
  already the product's.
- **Where it departs** from accepted decisions is listed under
  "Proposed, not built".

## Decision

### 1. Built: Home's form, on today's data and rules

On the `wellness-home-grove` branch, with no change to the core, the
server or the four places:

- **The welcome is a card:** the date, the time-of-day greeting in the
  display face and Home's line, above two soft hills drawn from the
  palette. Low stimulation leaves the hills out. The words never sit on
  the drawing, so their contrast is the card's.
- **Mira's corner:** her arrival line and the ways to her and to a
  pause sit on the warm panel under the welcome.
- **Mood words carry a dot,** from clay at the heavy end to sage at the
  bright one. The word still carries the meaning.
- **The stream is "Your grove"** ("Votre bosquet"), titled in the
  display face, with one line saying what kind of feed it is.
- **The composer is a card:** what it is for, a field's shape naming
  the room, and "Post gently". The sheet it opens is unchanged, crisis
  check included.
- **A post's header** is the handle's mark, the handle on its own line,
  then when and where on the full width, so nothing squeezes.
- **The end is a card:** "You're caught up", one sentence, then the
  pauses and a read as before.

### 2. Proposed, not built

Each of these is in the concept and reverses or outruns a decision. The
founder chose to match the concept; each still needs its sign-off here
before code, because each changes what the product promises.

| In the concept | What it changes | What it needs |
|---|---|---|
| A support count on every post ("I hear you · 18") | ADR-0007, decision 3, and ADR-0009, decision 1: the count is the author's alone | The "held" gesture in the core and both bindings, the server's count, and a new rule for who sees it |
| "0 check-ins held in your journey" on the check-in | ADR-0007, decision 8: no number counting at the member | A worded form, and the hide-counts setting honoured |
| Tags on posts, the content-note cover, Save, and filters by kind | Nothing reversed | New fields on a post, in the core, the server and both bindings |
| A care-team note on a member's post | Nothing reversed, but as drawn it tells every reader that a named member was offered support | The author-only form: readers get the general 9-8-8 line, never who was contacted |

### 3. Chosen by the founder on 2026-11-19, and built

Shown the live Home beside the concept, the founder chose:

- **Five places, replacing ADR-0007's four** (decision 2 there, and its
  amendment that Mira is not a place): Home, Journey, Mira, Listeners
  and Circles, in the bar on phones and the rail on wide windows.
  - Journey is Story, renamed.
  - Mira's conversation is her own place; she opens there from anywhere.
  - Listeners holds Talk's inbox (private notes) under one line saying
    trained listeners are not here yet. ADR-0007, decision 4, stands:
    nothing is promised before listeners exist.
  - Circles is the rooms.
  - You has no place in the bar: it opens from Home's header.
- **Gold as an accent only.** Sage and clay stay the palette (the
  2026-11-18 decision stands); `gold` returns for small marks and lines
  of type, dark enough in the light theme to hold 4.5:1.
- **The welcome is painted in code:** a dusk landscape from the `hero*`
  tokens, the same in both themes, with the date, "Welcome back" and the
  member's name, and "Go gently today." in gold. No image file; low
  stimulation leaves the painting out.
- **Home's header:** the leaf mark, "Dutiva Wellness", "Grow at your
  pace", the light-or-dark switch and the way to You.
- **The check-in:** a sage-tinted card titled "How is your system
  today?", mood as six tiles (the five words and "Not sure yet") and
  energy on a slider like sensory load.

- **Journey** (the concept's second recording): the shared header and
  "Your story, held in one place"; who can see the journey moved up;
  "Patterns, noticed with Mira" lists the patterns the member kept; "Mark
  a milestone" opens Your record, where a milestone is made.
- **Reading, one way everywhere:** the library and the Knowledge Centre
  share a mark each and one card, after Home's end, as shelves on
  Journey and under the rooms in Circles.

- **Mira's corner:** her place opens on a page saying who she is and is
  not, with the way into her conversation and the ways on from her.
- **Listeners and Circles, as far as is true today.** The concept shows
  named listeners, "12 listeners here now", a typical wait and members'
  counts. None of that exists, so none of it is drawn: Listeners says
  listeners are not here yet and gives the 9-8-8 line; Circles shows the
  real rooms under its title.

Not built from the concept's Journey: seasons the member names, the four
counts (check-ins, journal entries, milestones, days) and "Ask Mira to
look again". The core holds no named season and no request for a new
look, and the counts are decision 2's row.

Not built from the concept: the count of check-ins. The device keeps
twelve weeks of them, so a count "in your journey" would be wrong, and
decision 2's row still stands.

### 4. The prototype's look, from its source (2026-11-19)

The founder sent the prototype's HTML and three paintings, and chose:

- **Light reproduces the prototype's palette in full,** background
  included: cream, paper, navy ink, forest green and gold. This replaces
  the 2026-11-18 decision to keep sage and clay, for light only. Four
  values are a shade darker than the prototype's so text holds 4.5:1 and
  control edges 3:1.
- **Dark keeps the deep moss green** the app was first built with. No
  navy in dark.
- **Type is the prototype's:** Lora for titles, DM Sans for the rest,
  replacing Newsreader and the platform font (decided 2026-11-11).
- **Cards, buttons and the gold button** follow the prototype's shadow,
  height, weight and gradient.
- **The paintings are the founder's images:** the hills on Home, the
  seedbed on Journey, the bench on Listeners.
- **Home's welcome follows the founder's hero spec** (`hero_banner.dart`):
  the hills fill the card, the words sit on a dark fade at its foot, the
  date in small capitals with a gold rule, "Welcome back, {name}." with
  its second sentence in pale gold italics, a thin gold frame inside the
  edge, and no sub-line on a phone. Low stimulation keeps the painting,
  quieter. Where the paintings came from and their licence is not on
  record yet; it has to be before a store release.
- **The check-in's mood words are the prototype's six:** Struggling, Low,
  Steady, Good, Bright, and "I don't know yet", each with the
  prototype's colour (tokens `mood1` to `mood5`, `moodUnsure`). The
  words changed by position; no saved check-in changed. The prototype's
  line that "I don't know yet" counts as a check-in is not adopted: that
  choice alone saves nothing.
- **Report is drawn in the danger colour** (`danger`, new in both themes).

## Consequences

- Home looks like the concept today wherever today's data allows it.
- The rows above are the open decisions. Until each is signed off, the
  app keeps ADR-0007's and ADR-0009's rules.
- The four places spec's Home section is out of date on the greeting,
  the composer and the end; it is updated when this ADR is accepted.

## Amended 2026-11-29: the grove moves to Circles

The founder moved "Your grove" off Home (2026-11-29): from its title to
"You're caught up", the stream now opens the Circles tab, above the rooms
directory, at a section's size under Circles' own title. Home keeps
today: the welcome, the check-in, habits, what waits, then the pauses, a
read and the learn links, with no "caught up" card of its own.

- **"All rooms"** scrolls Circles down to the directory instead of
  opening it as a page.
- **No name yet:** the grove stays readable, with its "Choose a name"
  card; the name's setup stands where the rooms will be, and the card
  scrolls to it.
- **Unchanged:** the stream itself (order, chips, composer, live posts,
  the end card), and everything decision 2 still waits on.


## Amended 2026-12-01: the check-in's question and the Messages place

The wording audit found two lines that sounded off, and the founder
approved the changes (2026-12-01):

- **The check-in asks "How are you feeling today?"** ("Comment vous
  sentez-vous aujourd’hui?"), on Home's card and on the check-in it
  opens. "How is your system today?" read as clinical, and its French
  read like a question about a computer.
- **Listeners is named Messages.** The place holds private notes with
  other members, and trained listeners are not here yet, so the name no
  longer promises them. Its line still says they are not here; decision
  4 of ADR-0007 stands.
- **Journey is "Mon cheminement" in French**, so "parcours" means only
  the Library's paths; milestones are "jalons".

# ADR-0010: Home is redrawn around the grove

**Status:** Proposed (2026-11-19): the founder asked for Home to be
built like the concept recording of that day; the parts that reverse an
accepted decision wait on sign-off
**Date:** 2026-11-19
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Wellness: its native app and its web app. No
other product.
**Amends:** [ADR-0007](0007-wellness-social-first.md), decision 8 (the
greeting is now a card), and the Home section of
[Wellness: the four places](../specs/wellness-four-places.md). The
changes proposed below would also amend ADR-0007, decisions 2 and 3,
and [ADR-0009](0009-wellness-feels-social.md), decision 1; none of
those is built.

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
| Five places: Home, Journey, Mira, Listeners, Circles | ADR-0007, decision 2, and its amendment: four places, Mira not a fifth | A new spec for navigation; Listeners cannot be a place before listeners exist (decision 4's gate) |
| Tags on posts, the content-note cover, Save, and filters by kind | Nothing reversed | New fields on a post, in the core, the server and both bindings |
| A care-team note on a member's post | Nothing reversed, but as drawn it tells every reader that a named member was offered support | The author-only form: readers get the general 9-8-8 line, never who was contacted |

## Consequences

- Home looks like the concept today wherever today's data allows it.
- The rows above are the open decisions. Until each is signed off, the
  app keeps ADR-0007's and ADR-0009's rules.
- The four places spec's Home section is out of date on the greeting,
  the composer and the end; it is updated when this ADR is accepted.

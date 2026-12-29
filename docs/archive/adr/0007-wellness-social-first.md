# ADR-0007: Wellness is one therapeutic social product [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0049](../../adr/0049-wellness.md).
**Date:** 2026-11-17
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Wellness: its native app (`apps/wellness`), its
web portal and its server (the Wellness repo). No other product.
**Builds on:** [ADR-0002](0002-identity-and-cross-domain-memory.md)
(one account per product, nothing joined across products),
[ADR-0005](0005-local-first.md) (a crisis turn never waits on the
network), [ADR-0006](0006-who-pays.md) (safety is never paid for).
**Supersedes, in the Wellness repo:** the founder questionnaire's
"single surface + Mira drawer" and the one-scroll rules
(`docs/PORTAL_REBUILD.md`), and the post-v1 direction "AI-first, not
volunteer-first" with its refusal of a listener tier
(`docs/PORTAL_REBUILD.md`, `docs/wiki/Roadmap.md`,
`docs/wiki/Unified-Home.md`, `docs/wiki/Moderation.md`).

## Current reading

The accepted product boundary and safeguards stand. [ADR-0009](0009-wellness-feels-social.md) records founder-selected feed mechanics (the design spec remains proposed); [ADR-0010](0010-wellness-home-grove.md) records five destinations, the Grove in Circles, and Messages rather than Listeners. Its unapproved public support counts and check-in counts remain unapproved. [ADR-0011](0011-wellness-open-signup-ai-invite.md) opens app registration, not unrestricted paid AI or automatic permission to join community surfaces. Private/public record boundaries and listener readiness remain mandatory.

The dated text below preserves the original rationale and decision history; explicitly superseded statements are not independent requirements.

## Amendment (proposed, 2026-11-18)

**Status:** Proposed — approved only when the founder signs off the
merge request that carries it (Phase 1, slice S4). It is not accepted
yet, and nothing in it is built on the strength of this text alone.

Mira is a persistent presence anchored in Talk, with her own space
within it:

- at the top of Talk's inbox she shows her figure, her last line (or
  "Talk with Mira" when she has said nothing yet) and a voice-call
  button;
- the check-in reflection and every "Discuss with Mira" entry point
  open her conversation in Talk, with the item quoted above the
  composer — they are not a second surface;
- her greeting stays on Home as the member arrives.

What does not change: she is still not a fifth place. The four
places — Home, Talk, Story, You — stand, and decision 2's table is
unchanged. Talk still holds every conversation in one inbox; Mira is
the first row in it, not a place beside it.

Reason: the November 18 design, which the founder chose on the call
that day, gives Mira a corner of her own. It is newer than this ADR
(November 17), and the Mira corner is the part of the design the
founder loved. The amendment records the design's prominence instead
of redesigning it away.

## Context

- **The vision changed.** Wellness is to become a social network first,
  in the way 7 Cups is: a place people come back to for each other,
  built to be therapeutic rather than to hold attention. It's also to be
  where a member keeps their whole mental-health history and what bears
  on it. Trained volunteers are wanted, which the earlier direction
  refused.
- **What exists.** The pieces are all built, but as separate parts:
  - the day's check-in, habits, the journal and the Sunday letter;
  - Mira, the private companion;
  - the community: handles, rooms, threads, private notes, photos
    reviewed by a person, appeals, the house bot, and a crisis hold
    that meets the member with the support card;
  - the field guide, the hard-day card and Your record.
  On the web they sit on one scroll with Mira in a drawer. In the
  native app they're four tabs: Today, Mira, Community, You.
- **Where they disagree.** The web portal's rules say there is no tab
  row and that community is "a resident of the home, not a second
  home". The platform's rule 8 (`AGENTS.md`) asks for a bottom bar on
  phones and a rail on wide windows. Both can't hold, and neither
  describes a social-first product.
- **The fact sheet** (`docs/CANONICAL_FACTS.md`) calls Wellness "a
  private, non-clinical self-tracking space". That still holds of the
  private side; it no longer describes the whole product.
- **Why 7 Cups-like services struggle.** The software isn't the hard
  part. The hard parts are:
  - the uneven quality of volunteer listeners;
  - harm that moves into one-to-one chats;
  - minors on the platform;
  - listener burnout;
  - engagement mechanics (points, levels, streaks) that reward
    frequency over feeling better.

## Decision

### 1. One product, one person, two faces

Wellness is one product. A member is one person, with two faces:

- **The private face:** their name, their record, Mira and everything
  she knows. Only the member sees it, and Mira where they allow.
- **The shared face:** their handle, the only identity anyone else ever
  sees.

The two never join on the server:

- no back-reference from a post to the entry it came from;
- no community content in Mira's context;
- no record item ever shown in a community frame.

Anything crosses from private to shared only by the member's explicit
act. It's one item at a time, shown in full first, and off by default
every time. This is ADR-0002's carried-memory rule, applied inside one
product.

### 2. Four places, the same on every surface

The product has four places, with the same names, order and content on
phone, tablet, laptop and the web portal:

| Place | What it holds |
|---|---|
| **Home** | Today on top: the check-in, habits, what's waiting. Below it, the member's community in posting order: their rooms and the square. One stream with a clear "you're caught up" end. |
| **Talk** | Every conversation in one inbox: Mira, a listener (decision 4), private notes. One composer, one crisis check (decision 5), one support card. |
| **Story** | The member's private history (decision 6): the timeline, Your record, the journal, the field guide and the hard-day card, and what Mira knows. |
| **You** | The handle, standing and trust level; settings; Your data; the account. |

How they're shown:

- On phones they're the bottom bar. On wide windows and on the web
  they're the rail.
- Mira isn't a fifth place. She's in Talk, and she's a button on
  anything she can discuss: a day, a record item, a post the member
  wrote.

The web portal's single scroll, "no tab row" and the Mira drawer are
superseded. Its other rules stay and now apply everywhere:

- predictability: the same layout every day;
- the reading and sensory budgets;
- accumulation, never loss;
- one gentle ritual;
- adjacent language;
- calm defaults.

### 3. Social mechanics that serve feeling better

The community is the centre of the product, built against engagement
mechanics:

- **Ordering:** posts in posting order, never ranked by reaction. No
  infinite scroll and no autoplay.
- **Reactions:** supportive gestures only, the agreed "held" direction.
  The count is visible to the author alone and the giver is anonymous to
  the room.
- **No scoreboards:** no follower or like counts, no points, levels or
  streaks, no "who's online" or wait-time counters, and no member
  directory.
- **Hard topics:** self-harm and suicide follow safe-messaging
  guidelines. Such content isn't amplified, and a post that holds it
  meets the support card, as the crisis lane does today.
- **Video comes after text and photos,** once moderation can carry it.
- **The server writes every verdict,** as now. Moderation grows by
  tiers: automated screening, then community moderators drawn from
  trusted members, then staff. It never grows by silent overload.

### 4. Listeners: trained volunteers, never "counsellors"

Trained volunteers are designed in, as **listeners** ("écoutants"). In
copy they're never called counsellors, therapists or clinicians: some
provinces protect counselling and psychotherapy titles, and the product
stays non-clinical. A listener:

- **gets in through a gate:** an application, Dutiva's training and
  certification, a police vulnerable-sector check, and an agreement;
- **is supervised:** a paid, qualified supervisor reviews escalations
  and samples conversations;
- **has protected wellbeing:** capped sessions, enforced breaks,
  debriefs, and stepping back at any time without penalty;
- **works only in Talk:** matched one-to-one conversations that stay on
  the platform. Exchanged contact details are caught as private notes'
  are now, and the member can end, block or report at any time;
- **hands off a crisis warmly** to 9-8-8. Mira keeps company while a
  member waits. A listener is never the crisis service.

The house bot's "listener" role is renamed, so that "listener" always
means a trained person. Bots stay disclosed and never enter a
one-to-one conversation unless the member opts in.

### 5. Safety is one rule in every composer

Every text a member sends gets the core's `crisis_signal` check on the
device before it leaves, with the same route line and support card as
Mira's crisis turn (ADR-0005, decision 3). That covers a post, a reply,
a private note, a listener conversation or a message to Mira. The
server's crisis lane still decides what's published. The support card
is never limited, metered or sold (ADR-0006, decision 2).

### 6. The record grows into the member's whole history

Story becomes one private timeline of what bears on the member's mental
health:

- check-ins, journal pages and record items;
- medications and their changes, appointments and providers;
- life events;
- sleep, activity and heart-rate variability from Health Connect and
  HealthKit, once the member connects them.

The rules for it:

- **The member enters or connects every row.** Mira never asserts one,
  and nothing is inferred into it.
- **It's private by structure:** local-first in the encrypted vault,
  never in a community frame, read by Mira only where the member
  allows.
- **Sharing with a provider** is a copy the member chooses and sends:
  "Notes for my provider", growing into a time-limited copy. Wellness
  never contacts a provider itself.
- **Health data is sensitive** (Law 25): express consent for each new
  kind of data, and export and erasure stay self-serve.

### 7. Joining is an agreement; trust is earned

- **Who can join:** adults (18 and over), invitation-only while early
  access lasts.
- **No health screening:** joining doesn't take a health questionnaire.
  Gathering health data before consent, and turning away people who are
  struggling, are both refused.
- **Joining means agreeing** to the community's culture: the rules, in
  plain words, accepted before a handle.
- **Trust is earned by behaviour,** not declared. Time, constructive
  participation and a clean report history unlock, in order:
  1. replying;
  2. posting photos;
  3. private notes;
  4. applying as a listener;
  5. community moderation.
  The server keeps the levels. A member never sees another's level.
- **Losing trust** narrows what a member can do in the community, never
  their private side. A member kept out of the community keeps Home's
  today, Mira, Story and the support card.

### 8. Design is the product

Wellness has to be exceptionally well designed: calm, warm, and as
polished as the best consumer apps, without their attention mechanics.
That's held by these rules, not taste alone.

- **One design language across the four places.** One card, one
  composer, one conversation view, one support card and one way to
  confirm, all from `dutiva_design`'s tokens and shared components. A
  post, a note, a listener chat and Mira's thread are the same
  conversation view with a different person in it. A new screen reuses
  them or adds to the design system; it never invents a one-off.
- **Designed before built.** Each place, and each flow across places
  (sharing a day to a room, Mira while waiting for a listener, a crisis
  in any composer), gets a design spec first: phone size first, then
  wide. It covers every state, both themes and both languages, and the
  founder signs it off before code.
- **Native in every detail** (`AGENTS.md`, rule 8): the platform's
  navigation, controls, transitions, back gestures, haptics on commits,
  and edge-to-edge drawing.
- **Every state designed.** Empty, loading, offline, failed, held,
  refused, crisis and "you're caught up" are part of the design, never
  defaults. An empty room invites; a failure says what happened and what
  to do next.
- **Motion with meaning:** short, calm, serving continuity (where
  something came from, where it went), never decoration. Reduced motion
  is honoured.
- **Type and space carry the calm.** One idea per card, short line
  lengths, generous spacing, and the display face for titles. Nothing
  shouts: no red, no badges counting at the member, no confetti.
- **Accessibility is part of the bar:** contrast at 4.5:1 for text and
  3:1 for controls in both themes, screen readers, large text without
  breakage, keyboard and pointer everywhere.
- **Checked before called done.** Each screen is seen on a device or
  emulator at phone and laptop sizes, light and dark, English and
  French, and compared with its spec. Any difference is a defect.

### 9. Still out of scope

- Any clinical act: assessment, diagnosis, treatment plans.
- Paid licensed therapists. That needs licensed professionals and a
  legal review first, and the non-clinical claims don't soften in the
  meantime.
- Minors.
- Any join with another Dutiva product (ADR-0002).

## Consequences

- **The fact sheet changes.** It describes the direction. It allows
  claims only for what's built: no claim about listeners until listeners
  exist, and no member counts or outcomes.
- **Design comes first.** Before any of this is built:
  - the design specs for the four places and the cross-place flows
    (the first is [Wellness: the four places](../../specs/wellness-four-places.md));
  - the shared components (decision 8).
- **The native app reorganizes from four tabs to the four places.**
  Today becomes the top of Home; Community moves into Home and Talk;
  Mira moves into Talk; the record, the guide and what Mira knows move
  into Story.
- **The web portal follows the same structure.** Its one-scroll rules
  are replaced by decision 2.
- **Core work:**
  - one inbox across Mira, notes and listener conversations;
  - the crisis check in every composer;
  - trust levels read from the server;
  - medications, appointments and health-platform data in the store,
    each behind its own consent.
  Each lands in both bindings (`AGENTS.md`).
- **Server work:**
  - listener applications, training records, matching, supervision and
    session caps;
  - trust levels;
  - moderation tiers;
  - the renamed bot role.
- **Operations:**
  - Listeners need a training programme, a supervisor and a
    vulnerable-sector-check process before the first listener
    conversation.
  - Moderation needs people before the community opens past invitation.
  These are budget decisions, made before the build, not after.
- **Legal review before listeners or a public launch:**
  - the listener agreement and title use;
  - the privacy notice for health-platform data and the timeline;
  - Law 25's privacy-impact assessment.

## Options considered

- **Keep the private tool, with community as a pulse on it** (the
  earlier direction). Rejected: it can't be the social-first product
  the vision asks for.
- **A conventional feed** (ranked, with counts and follows). Rejected:
  the mechanics reward distress and frequency, against the product's
  purpose.
- **Bots instead of volunteers.** Rejected as the main form of human
  presence: peer support's value is a person. Disclosed bots stay as a
  first reply to a quiet post.
- **Separate apps for the community and the record.** Rejected: one
  person and one history belong in one product, and two apps would
  split the trust and the safety rules.

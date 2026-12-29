# ADR-0013: Invest steadies hard days [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0050](../../adr/0050-invest.md).
**Date:** 2026-11-20
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Invest: its native app, its web app and its
server. Not built in the app; drawn in
[`docs/prototypes/invest-calm.html`](../../prototypes/invest-calm.html).
**Builds on:** [ADR-0002](0002-identity-and-cross-domain-memory.md)
(nothing joins Invest with Wellness),
[ADR-0005](0005-local-first.md), decision 3 (crisis detection is the
core's), [ADR-0011](0011-wellness-open-signup-ai-invite.md), decision 4
(a crisis turn never reaches a model).

## Current reading

Proposed except the founder-selected defaults in decisions 1, 2 and 6. ADR-0017 governs the shared visual system. ADR-0036 creates an internal-tier-only exception for tailored calls; the external product remains informational. ADR-0034 governs autonomy, with money actions never autonomous. Check-ins remain product-local and cannot change authoritative verdicts.

The dated text below retains original rationale and decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **Money is a common source of worry**, and the moments Invest
  matters most (a drop, a big draft order, a run of bad news) are the
  ones where people decide worst. Invest already leans on this: the
  behaviour contract (Charter A8), the cooling-off on plan edits during
  a drop, finite headlines, a calm confirm with no countdown, and the
  sensory panel shared with Wellness.
- **The founder's direction (2026-11-20):** keep every Invest feature,
  with a bit of a focus on mental health within Invest.
- **Invest is not a mental-health service** and not investment advice
  (Invest's `docs/FACTS.md`). Whatever it does on a hard day has to
  stay inside both lines.

## Decision

Every Invest feature stays. A steadying layer sits on top of them, set
by the person on a calm day (it is part of Charter A8) and followed by
the app on a hard one.

1. **A daily check-in on Today, on by default.** "How do you feel about
   money today?": settled, a bit uneasy, anxious, or skip (one tap, and
   never asked twice in a day). It changes only how Today looks:
   *anxious* hides amounts and headlines (states and percentages stay,
   with "Show amounts anyway") and leads with "nothing needs a decision
   today". It never changes a rule, an alert or a verdict. It can be
   turned off in Your plan.
2. **Plan first on a drop.** When the portfolio falls past the person's
   drop line (10, 15, 20 or 30% from its high; 20% by default, matching
   the sample contract), Today opens on their own A8 words and the end
   date of the waiting period; the figures are one tap away ("Show me
   the numbers"). Drafts, alerts and recurring deposits keep running;
   every order still waits for a yes. The server's sweep decides that
   the line was crossed (rule 3); the app only draws it.
3. **"Sleep on it" next to every yes.** Approving a draft order offers
   "Sleep on it, ask me tomorrow", which keeps the draft unchanged and
   brings it back the next morning. On an anxious day or inside a drop
   window the dialog says why it might help. It is an offer, never a
   gate or a timer.
4. **Fewer reasons to keep looking.** After four looks in a day, one
   line says prices update overnight and nothing is new since the
   sweep. Quiet hours hold alerts and Tally's lines until morning. A
   "Hide dollar amounts" setting shows states and percentages only.
5. **How it felt, in the decision log.** An out-of-plan trade can carry
   how the person felt; at check-back Tally lays the feeling next to
   the outcome, in words, without a grade.
6. **Tally on worry and on crisis.**
   - Worry: she names the feeling, reads back the person's own plan
     and memories, and offers to re-read the plan or step away. She
     never says whether to buy or sell.
   - Crisis: detection is the core's rule (`dutiva_core::safety`,
     `crisis_signal` and `thread_crisis`, data in
     `core/dutiva-core/src/data/crisis.json`), the same one the
     Wellness server runs. A crisis turn gets fixed words and the
     9-8-8 card (call or text, any time, English or French; 9-1-1 for
     immediate danger); no model writes it, on the server or on the
     device (`think_source`). The card stays for the core's window of
     turns.
   - Standalone: Invest shows no link to Wellness. Nothing is joined
     with it (ADR-0002); a memory reaches Wellness only if the person
     carries it there themselves, as for any memory.
7. **Check-ins are Invest's and the person's.** They stay in the
   Invest vault, are never sent to another Dutiva app, are read by no
   one at Dutiva, ride in Tally's context only as "today: anxious" (no
   history), and can be deleted on their own from Your data.

## Consequences

- **The core gains the state, not the app** (rule 1): the check-in
  record, the drop line and its window, the look count, quiet hours
  and the hide-amounts setting live in `dutiva-core` and both bindings;
  the drop-line crossing is the server sweep's verdict. Invest's build
  needs the core's `safety` feature, which Wellness already uses.
- **The words:** every new string is an `{ en, fr }` pair in
  `dutiva_l10n`, French marked `[FR self-authored]`, with the same
  hedge strength in both (FACTS.md governs any claim; no promise that
  this improves wellbeing).
- **The prototype holds a snapshot of the crisis data** (version
  `v` 1). When `crisis.json`'s `v` moves, the snapshot is refreshed;
  the app itself reads the core and never copies it.
- **Order:** the native app needs Today and the Charter before this
  layer has somewhere to live; the check-in and Tally's crisis route
  can come first, since they need only Today and Tally.

- **The palette (2026-11-20):** the native apps take the prototype's
  calm palette as Invest's tokens (`tokens/invest.json`): cream, paper,
  navy ink and forest green in light, moss and parchment in dark, gold
  for warmth. The web app keeps its own brand until its owner decides.
- **Phase 0 is built** ([plan](../plans/invest-native.md)): the check-in,
  hide amounts and the settings, in the core (`steady.rs`, on this
  device only) and the native app. The drop line, Sleep on it, quiet
  hours, the look count and Tally's replies wait for their phases.

## Open questions

- **Sign-up.** The prototype says self-serve (AGENTS.md: self-serve,
  every product), but Invest's sign-in is invite-only today
  ([Invest app](../../wiki/Invest-App.md)) and ADR-0011 left it so.
  Opening it is a separate decision.
- **The look count's threshold** (four) and whether the drop line may
  be off entirely.
- **Whether a check-in may ever prompt Tally** to start a conversation
  (today: no, she answers only when asked).

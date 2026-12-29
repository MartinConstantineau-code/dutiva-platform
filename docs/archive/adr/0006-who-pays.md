# ADR-0006: Who pays — free on the device, paid for heavy server use, safety never [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0048](../../adr/0048-pricing-cost.md).
**Date:** 2026-11-14
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva app that costs money per use; first Dutiva
Wellness (Mira's server turns). Invest follows the same shape when its
AI costs per use.
**Builds on:** [ADR-0005](0005-local-first.md) (local-first: what runs
on the device costs nothing per use),
[ADR-0002](0002-identity-and-cross-domain-memory.md) (one account per
product, nothing joined across products).

## Current reading

This remains Proposed; [ADR-0033](0033-pricing.md) governs the accepted pricing decisions and proposed plan catalogue, with sales currently described as preview-only. [ADR-0011](0011-wellness-open-signup-ai-invite.md), [ADR-0014](0014-wellness-own-voice.md) and [ADR-0018](0018-one-ai-pattern.md) amend the blanket own-key prohibition; Dutiva credentials remain server-only. Safety remains outside invitations, payments and meters. A spend ceiling must be defined as either a hard cap or an escalation threshold before enforcement; no cap semantics are changed here. Device/own usage is free to the member under the recorded pricing direction, not a claim of zero total operating cost.

The dated text below preserves the original rationale and decision history; explicitly superseded statements are not independent requirements.

## Context

- **No capital to carry members.** The founder can't fund members' use
  out of pocket, so each member's server use has to be paid for, by
  that member or by someone acting for them.
- **What costs money per use:** under ADR-0005, Mira's server turns
  and embeddings, through a managed provider in Canada. Later, Mira's
  server voice. Everything on the device costs nothing per use:
  - the store, the library, the exercises and the field guide;
  - June;
  - in Phase 2, Mira's light turns on the platform's own model.
- **A rough cost, to confirm** (corrected 2026-11-14):
  - At Claude Haiku 5.5's Canada price (US$0.11 and US$0.55 per million
    input and output tokens; see ADR-0005), a deep turn of about 3,000
    input and 300 output tokens costs about US$0.0005, a twentieth of a
    cent.
  - Ten deep turns a day is about US$0.15 an active member a month;
    thirty a day, about US$0.45.
  - The first draft used the previous Haiku's price and overstated the
    cost about tenfold.
  - The per-turn cost logging now in the Wellness provider chain will
    give the real figures.
  - At these prices the store's commission and the fixed costs of
    running the product weigh more in the price than the model does.
- **Store rules.** Inside an app, Google Play and the App Store
  generally require their own billing for digital services, take a
  commission (commonly 15% for a small developer), handle payment and
  refunds, and in Canada generally collect the sales taxes as the
  merchant of record. The current rules and tax handling are to be
  confirmed before launch.
- **Existing billing.** Dutiva Web, the HR product, already uses
  Stripe, with Checkout, a webhook and advisor packs, in its own
  Supabase project.
- **The product's nature.** Wellness is a non-clinical wellness tool
  with crisis routes. Its fact sheet doesn't state prices today
  (`docs/CANONICAL_FACTS.md`, "Do not state: pricing").

## Decision

1. **Free is what costs nothing per use, plus a small daily
   allowance.**
   - Everything that runs on the device is free. That includes Mira's
     device turns, once ADR-0005's Phase 2 lands.
   - Each free member gets a small daily allowance of server turns. Its
     size is set from the cost logs, not guessed.
   - Past the allowance, Mira's next turn goes to the device where it
     can, else her `offline` message and offers (ADR-0005, decision 4).
     She says plainly that today's server turns are used up, and when
     they come back. There's no surprise and no nagging.
2. **Safety is never paid for.** Crisis detection, the fixed safety
   replies, the help card and 9-8-8 cost nothing and are never limited.
   A crisis turn never counts against the allowance, and never meets a
   paywall, an upsell or a "used up" message.
3. **A paid subscription for heavy server use.** It may cover:
   - more server turns, or unlimited ones within a fair-use cap;
   - the deep knowledge;
   - later, Mira's server voice;
   - backup across devices.
   It's billed:
   - **in the apps,** through the store's own billing (Google Play
     Billing, Apple's in-app purchase);
   - **on the web portal,** through Stripe, in the product's own
     account and Supabase project, never Dutiva Web's (ADR-0002).
   The price is set from the cost logs, with the store's commission
   counted, so a subscriber covers their own use with a margin.
4. **The server decides what a member may use.** Entitlements are
   server data, per product:
   - the server verifies a store purchase with the store's own server
     API and notifications, and a web purchase through Stripe's webhook;
   - it counts the allowance and enforces it when a turn is asked for;
   - the apps show what the server says (remaining turns, plan,
     renewal) and never decide it (AGENTS.md rule 3);
   - one member's entitlement never links to another product's account.
5. **A ceiling the founder sets.** A monthly spending ceiling for the
   whole product, as server data (ADR-0005, open question 4).
   - When it's near, free allowances shrink first. When it's reached,
     free turns go to the device or `offline`, while subscribers keep
     their turns within the fair-use cap. Safety is never affected.
   - The founder is alerted before the ceiling is reached, not after.
6. **What isn't done:**
   - **Members' own AI keys.** They break AGENTS.md rule 5, send health
     conversations outside the product's privacy promises, and few
     members could manage them. (Narrowed by
     [ADR-0014](0014-wellness-own-voice.md) narrows it again, for
     speech: a member's own speech provider may use their own key,
     kept in their vault and sent only to that provider.
     [ADR-0011](0011-wellness-open-signup-ai-invite.md): a member's own
     *local* model, with no key, is allowed.)
   - **Advertising, or selling or sharing data.** Neither fits a
     wellness product's privacy posture.
   - **An employer link.** An organization may buy subscriptions as
     codes a member redeems. Nothing connects the member to the buyer:
     no usage, no names, no reports beyond a count of codes redeemed.
     The HR product (Dutiva Web) never receives any of it (ADR-0002).
7. **Order of work:**
   1. cost logging (ADR-0005's Wellness work);
   2. the allowance and the ceiling, enforced on the server;
   3. entitlements and store billing in the apps, and Stripe on the web
      portal;
   4. prices, once the logs have a few weeks of real use.

## Options considered

### Option A: Everything free, capped by a ceiling

- **Pros:** the simplest; no billing to build.
- **Cons:** the founder pays for all use; the ceiling eventually stops
  everyone; it doesn't grow.

### Option B: Paid only (no free tier)

- **Pros:** every server turn is paid for.
- **Cons:** a barrier to the people a wellness tool should reach; and
  the device features, which cost nothing, would be withheld for no
  reason.

### Option C: Members' own AI keys

- **Cons:** see decision 6. Rejected.

### Option D: Free on the device, a small allowance, paid for heavy use, safety never (chosen)

- **Pros:**
  - costs follow use;
  - the device-first direction (ADR-0005) keeps lowering the cost of
    free members;
  - safety is untouched;
  - the stores handle payment, refunds and taxes in the apps.
- **Cons:**
  - billing and entitlements to build and test on three platforms;
  - the stores' commission;
  - a fair-use cap to explain.

### Option E: Credits only (packs of turns)

- **Pros:** pay as you go, and nothing recurring for occasional users.
- **Cons:** members count turns, which is a poor fit for someone
  having a hard day. Kept as a possible complement to the subscription
  (open question 3), never as the only way.

## Consequences

- **The Wellness repo:**
  - allowances, the ceiling and entitlements as server data and
    functions;
  - store purchase verification (Google Play Developer API, App Store
    Server API, the stores' server notifications);
  - Stripe in the product's own account;
  - the fact sheet gains prices once they're decided.
- **The core:** reads the entitlement and the remaining allowance
  (`Offline`-safe: the last known values, shown as such). Both
  bindings.
- **The apps:**
  - the store billing plugins, in platform plugins, never in the core;
  - a plan screen;
  - the allowance shown gently, never on a crisis turn;
  - restore purchases;
  - every string a bilingual `Msg`.
- **Legal:** subscriptions sold to Quebec consumers fall under Quebec's
  consumer protection rules: disclosure, renewal, cancellation. The
  terms, the privacy notice and the store listings change. Counsel and
  an accountant review before launch.
- **Equity:** some members can't pay. Open question 4 keeps a path for
  them.

## Rules for code (binding once accepted)

- Safety features are never metered, limited or upsold, and a crisis
  turn never counts against an allowance.
- The server decides entitlements and allowances; apps display them.
- Purchases are verified on the server, with the store's or Stripe's
  own API, never trusted from the client.
- No provider keys in any client; no member-supplied keys.
- Billing data stays in the product's own project; nothing links it to
  another product.

## Open questions

1. Prices: monthly and yearly, in CAD, from the cost logs.
2. The size of the free daily allowance, and the subscription's
   fair-use cap.
3. Whether to offer credit packs beside the subscription.
4. Access for members who can't pay: free codes through community
   partners, a reduced price, or a larger free allowance on request.
5. A free trial of the subscription, and its terms under Quebec's
   rules.
6. Whether Invest takes the same shape, and when.

## Action items

1. Cost logging first (ADR-0005's Wellness work, already prompted).
2. A Wellness design for allowances, the ceiling and entitlements,
   with the founder's alert, as server data and functions.
3. The billing plugins and plan screen in the apps; restore purchases;
   tests over the fake core in both languages and themes, phone and
   laptop, and offline (ADR-0005).
4. Counsel and an accountant: Quebec subscription rules, taxes, the
   terms and the privacy notice.
5. Set prices from a few weeks of logs, and update the fact sheet.

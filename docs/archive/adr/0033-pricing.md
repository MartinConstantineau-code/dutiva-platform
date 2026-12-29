# ADR-0033: Pricing — one shape for every app, prices shown one app at a time [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0048](../../adr/0048-pricing-cost.md).
**Original status:** see the pre-migration revision; decision substance below is retained as history.

**Date:** 2026-11-26
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva product's plans and prices, the site's
`/pricing` and `/plans` pages (`site/lib/pricing.dart`,
`site/lib/pages/pricing.dart`).
**Builds on:** [ADR-0002](0002-identity-and-cross-domain-memory.md) (nothing
joins one product's people with another's),
[ADR-0005](0005-local-first.md) (what runs on the device costs nothing per
use), [ADR-0006](0006-who-pays.md) (who pays; answers its open question 1
for HR and proposes it for the rest), [ADR-0025](0025-one-marketing-site.md)
(a product not open states no price).

## Current reading

The accepted HR plan decisions and preview-only public display amendments are distinct from proposed non-HR prices, bundles and agent budgets. No plan is represented as purchasable until sale activation, billing enforcement and release checks are explicitly approved. Safety remains unmetered; the device/own usage rule governs member pricing, not total service operating costs. ADR-0034 governs permitted autonomous actions and its specific Careers consent exception; pricing cannot grant action authority.

The dated text below preserves decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- ADR-0006 settled the shape (free on the device, a small allowance, paid
  for heavy server use, safety never) but left the prices open.
- HR already sold plans on Stripe: a free waitlist of 5 seats for 3 months,
  Starter CA$24, Growth CA$49, Professional CA$99, monthly only, with yearly
  promised as "coming soon". A waitlist is a gate someone waits on, which
  the self-serve rule (AGENTS.md, 2026-11-17) calls a gap.
- The founder's pricing proposal (2026-11-26) sets every app's plans from
  worst-case cost: each paid plan covers a subscriber using its whole
  allowance every day, after the store's or Stripe's fee, with cautious
  assumptions (CA$1.40 per US dollar, AI cost tripled).
- Wellness's fact sheet says not to state pricing; Press, Ops and Sentinel
  are not open; Invest is by invitation. Their prices cannot be public yet.

## Decision

1. **One shape everywhere.** Every app has a free plan that never expires.
   Business apps share one ladder (Free, Starter, Growth, Professional);
   personal apps have one paid plan each. Prices in CAD, before tax; yearly
   billing is exactly ten times monthly (two months free). Device, own-model
   and own-storage use is free and unlimited on every plan; safety is never
   counted or sold; leaving is never an extra.
2. **HR, accepted.** Free is open to everyone with no time limit (1 user,
   5 active employees, 20 Advisor replies a month). Yearly billing is on.
   Scale, CA$199 a month, for 101 to 250 active employees (25 users, 1,000
   Advisor replies). Partner, CA$199 a month, for HR consultants: up to 10
   client organizations at Starter limits, CA$15 per extra client, a client
   raised to Growth for CA$25 more, one invoice. Starter, Growth,
   Professional, the packs and the overage are unchanged.
3. **The other apps, proposed.** Press CA$19 / 39 / 89; Ops CA$19 / 49 /
   99 (CA$5 per extra entity); Sentinel CA$29 / 69 / 149 (CA$15 per 10
   assets, priced so that Starter plus extra assets never undercuts
   Growth); a monthly add-on is ten times its price a year, like the plans; Wellness Plus and Invest Plus CA$7.99; Library 200 GB CA$4.99,
   500 GB CA$8.99, 1 TB CA$15.99 (no 2 TB until download costs are
   confirmed: at Backblaze's list price it loses money below CA$27.99);
   Careers Plus CA$9.99 or a 3-month pass CA$24.99 that does not renew.
4. **Original price-display rollout (superseded by the preview amendments below).** `site/lib/pricing.dart` holds every plan
   and a switch, `pricesLive`. A product's prices appear on the site only
   once its id is there; until then its block says its plans are not
   listed yet. HR is the only one on. The site's tests hold that no price
   of a switched-off app appears on any page. `tool/build.dart --preview`
   builds the whole menu, every switch on, outside `public/`, for review.
5. **HR's pricing page is built here.** `/pricing` and `/fr/tarifs` move
   from HR's carried page to `site/lib/pages/pricing.dart`, its words
   ported from HR's catalogue. The carried answers that described the
   waitlist are rewritten through the importer's `FIXES`.
6. **Bundles, proposed, sold as separate codes.** Any 2 apps on one side,
   15% off; any 3, 20% off; Personal Pass CA$219 a year; Business Suite
   CA$690 / 1,490 / 2,990 a year; Dutiva Complete CA$1,590. Yearly only,
   bought once on the web from a small pass service with its own Stripe
   account and project, which issues one code per app, each signed with
   that product's own key and recorded as used only in that product. No
   single code works everywhere: the same number in every product's
   database is the link ADR-0002 forbids. The pass service deletes the
   codes once redeemed or after 90 days. `bundlesLive` stays off until
   the service exists.

   **Amended 2026-11-26 (the founder):** every app's prices and the
   bundles are switched on, as an early preview, and none can be bought
   or switched to yet, HR's included: each plan and bundle says **Early
   preview**, every app's plans carry a line saying they aren't on sale,
   and no plan card has a button (HR's say "Not available yet"). Prices
   appear only on `/plans`, HR's `/pricing` and its page; a product page
   that is not open yet states none. Using an app is unchanged: HR's
   workspace still opens on its free plan.

   **Amended 2026-11-30 (the founder, after the site's visual audit):**
   status is said once, quietly. Every plan and bundle still says
   **Early preview** and no plan card has a button, but the line that
   they aren't on sale appears once at the top of `/plans` and of HR's
   `/pricing`, not under every app, and HR's cards no longer each say
   "Not available yet".

   **Amended 2026-11-30 (the founder): HR's templates by plan.** Free
   has the core templates only (10); each plan adds the ones that make
   sense for its size of team: Starter up to 10 employees (24 in all),
   Growth up to 50 (40), Professional up to 100 (47); Scale and Partner
   have all 50, and Partner gives every client all 50. Each plan includes
   everything below it; Free holds only templates the library marks
   `core`, and the group termination notice, which the library calls
   required from 50 employees, comes with Growth. The list is
   `site/lib/hr_templates.dart`.

   **Amended 2026-12-12:** the platform core now ships all 50 templates,
   and `tool/hr_templates/export.mjs` reads the catalogue's
   `customTemplates` as well as `docTemplates`. Still not enforced: HR's
   `src/config/planEntitlements.ts` gives every plan, Free included,
   `all_templates_visible`. That entitlement split must change before a
   plan is sold.

   **Implementation note, 2026-12-27:** Dutiva Économie and Dutiva
   Intelligence join the preview-only menu with founder-approved prices:
   Économie Plus CA$5.99 a month (40 Coach server turns a day) and
   Intelligence Plus CA$9.99 a month (60 Intelligence server turns a day).
   They are early-preview rows only, consistent with the 2026-11-26 display
   amendment: no sale, checkout, activation, entitlement enforcement or date
   is authorized by their presence.

7. **Price stability: no scheduled increases.** Prices change only when
   the margin guard says so (a plan's worst-case margin below 20%, or a
   change in a provider's price, the exchange rate or a store fee), never
   on a calendar. Then, in order:
   - **Give more before charging more:** when costs fall, allowances rise
     and prices stay.
   - **Fix costs before prices:** Library moves or splits storage to a
     provider with free downloads in Canada before its price rises; the
     Team Personal Pass discount is trimmed before any personal list price.
   - **New costs get new add-ons:** a feature with a new cost (Mira's
     server voice) launches as its own add-on, never folded into a plan.
   - **Existing subscribers keep their price** for as long as they stay
     subscribed; a raised price applies to new subscribers only.
   - **Business contracts only** may carry a yearly increase of at most
     Canada's CPI, capped at 3%, with 60 days' notice. Personal plans never
     do.

8. **Agents: outcomes and standing agents, a hidden budget, proposed.**
   As the apps' assistants become agents, plans count what an agent
   delivers (documents drafted, cases prepared, sweeps, jobs reviewed) and
   how many standing agents run in the background (proposed: Free 1;
   Starter 3, Growth 10, Professional 25, HR Scale 50; personal Plus 5),
   never model calls or credits. Each plan has a monthly compute budget on
   the server, sized so a full allowance stays above the margin guard's
   20%. Every task is estimated and capped before it runs; one that would
   pass the remaining budget asks first, and none stops mid-task without
   saying why. Drafts sit inside the budget; consequential actions (a
   submitted application, a filed record, a sent pitch) are the counted
   limits, and each still waits for a person (AGENTS.md rule 3). Larger
   models are a separate option. Device and own-model agents are never
   counted. No agent works across products on the server (ADR-0002), so no
   plan or bundle sells one. Safety is outside every meter.

## Consequences

- **HR's repo and Stripe must match before paid sales are activated:** an open Free
  plan with no waitlist and no expiry; yearly prices; Scale and Partner as
  products, with Partner billing several organizations to one payer. The
  site shows what can be bought.
- HR's legal pages (terms, refund policy) are reviewed for the yearly and
  Partner terms.
- Switching a product on is one line in `pricesLive`, a test update, and
  that product's fact sheet stating its prices.
- Every price passes the margin guard (the pricing proposal) before it is
  switched on, and is reviewed when a provider, the exchange rate or a
  store fee changes.
- Billing keeps each subscriber's price with the subscription (Stripe and
  the stores both support it), so a later price change never reaches an
  existing subscriber. HR's business terms gain the CPI clause, reviewed
  by counsel.
- The thinnest margins (the pricing proposal, Price stability): Team
  Personal Pass, Library 1 TB, Wellness Plus yearly. They are the first
  watched.
- Before any agent ships: the per-task estimate and cap, the standing-agent
  count and the compute budget as server data in each product's project,
  per-task cost logging, and the outcome units on the plan screens. Personal
  plans do not ship agents without them.

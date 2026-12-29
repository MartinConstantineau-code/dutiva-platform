# ADR-0019: HR, Press, Ops and Sentinel on the native platform, one product per repo [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0043](../../adr/0043-platform-public-surface.md), [ADR-0051](../../adr/0051-hr-careers.md), [ADR-0052](../../adr/0052-press.md), [ADR-0053](../../adr/0053-ops.md), [ADR-0054](../../adr/0054-sentinel.md).
**Date:** 2026-11-22
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Web (the HR product, repo `dutiva-canada/hr`),
Dutiva Press (`dutiva-canada/pr`), Dutiva Ops (`dutiva-canada/ops`),
Dutiva Sentinel (`dutiva-canada/cyber-security`), and this repo.
**Builds on:** [ADR-0001](0001-native-platform.md) (the native
platform; one Supabase project per product),
[ADR-0002](0002-identity-and-cross-domain-memory.md) (nothing joins
one product's people with another's),
[ADR-0008](0008-web-apps.md) (web apps at parity),
[ADR-0017](0017-one-shared-look.md) (one shared look),
[ADR-0018](0018-one-ai-pattern.md) (one AI pattern).

## Current reading

ADR-0031 governs product-only builds and generated facades over shared Rust services; ADR-0027 governs web deployment. Press, Ops and Sentinel have live backends per ADR-0031; production stand-ins are retired. The one-backend-per-product principle and no-demo rule stand, with ADR-0026's recorded HR/Careers exception. Each product's domain-specific authorization and AI rules remain in its own ADR.

The dated text below retains original rationale and decision history; explicitly superseded deployment and implementation descriptions are historical.

## Context

- **The HR repo holds more than HR.** `dutiva-canada/hr` (package
  `dutiva-web`, React 19 + Vite + Tailwind) carries, beside HR, the
  Invest portal (`src/features/invest`, `invest-ai`, `invest-bot`,
  `invest-market-sync`, about 32 migrations), the press portal
  (`src/features/pr`, `pr-*` functions, about 10 migrations), a health
  portal (`src/features/health`, `health-*` functions, about 10
  migrations), and the business functions Ops is carved from (CRM,
  finance, governance, specialists, revenue, operations views). All of
  it shares one Supabase project, which ADR-0001 section 3 and
  ADR-0002 do not allow.
- **Press, Ops and Sentinel are specs only** (2026-10-31), each
  planned as its own React + Vite site with its own palette
  ("obsidian terminal", graphite and brass, a watchtower look).
- **New prototypes (2026-11-22)** for HR, Press and Ops all use the
  calm Dutiva palette and the same page structure. The HR prototype
  puts mental health first: a wellbeing register with no information
  about individuals, an Advisor that switches to supportive mode on a
  crisis turn, and a sensory and access panel.
- **The founder's direction (2026-11-22):** redesign HR so the
  ecosystem works together; the HR repo ends up holding only HR; do
  Press and Ops the same way, each in its own repo; build Sentinel.

## Decision

1. **Native platform.** HR, Press, Ops and Sentinel are built as
   Flutter apps on `dutiva-core`, like Invest and Wellness, with the
   web app at parity (ADR-0008). The React sites are retired once each
   app reaches them.
2. **Apps here, backends in the product repo.** The apps live in this
   repo: `apps/hr`, `apps/press`, `apps/ops`, `apps/sentinel`, sharing
   `dutiva-core`, `dutiva_design` and `dutiva_l10n`. Each product repo
   keeps only that product's backend (Supabase migrations, RLS, edge
   functions), its fact sheet and its specs.
3. **One product per repo.** `dutiva-canada/hr` ends up holding only
   HR. The Invest, press and health portals and the Ops functions
   leave it, with their functions and migrations, after their own
   product has what it needs.
4. **Fresh Supabase projects, nothing moved.** Press, Ops and Sentinel
   each start on a new project of their own, from their specs'
   migrations. No rows are copied out of HR's project; HR's copies of
   those tables are dropped after the cutover.
5. **No demo in any app, in any build.** An app shows only the
   organization's real, empty-at-first workspace, in release,
   development and preview builds alike: no sample workspace, no
   demo mode and no switch to one (the founder's direction,
   2026-11-22). A demo of a product (Maple Grove Bakery, Northgate
   Logistics) lives only on a separate test site or the landing site,
   outside the app. HR's demo-by-default workspace mode is removed
   from the HR app, not gated. Fixtures inside test code stay: no
   one sees them. This reaches Invest's and Wellness's preview books
   too (`DUTIVA_PREVIEW`, opened from the app); they leave the apps,
   while the core's preview stays for the binding tests
   (`Core::open_preview`), which are test code.
6. **One shared look (ADR-0017) wins over the specs.** Press, Ops and
   Sentinel take the shared base; their `docs/BRAND.md` are rewritten
   to it, keeping only their name and their mark. The specs' own
   palettes are retired.
7. **HR's colours are the one shared palette** (ADR-0017, Amended,
   point 5): the shared `signal` drives links, focus, selection and
   primary actions; the shared `navy` marks threads and meters, the
   shared `gold` its care moments (decisions about a person); its top
   bar is the cream page, like every app's. Its titles are in Lora
   (ADR-0017, Amended, point 3), its only token of its own.
8. **Mental health is shared safety, not shared data.** Every app's
   crisis handling reads the core's crisis data
   (`core/dutiva-core/src/data/crisis.json`, exported by
   `tool/gen_crisis.dart`), so each product answers a crisis turn
   alike. HR may name Wellness as a resource; it never links to a
   member's Wellness account or data (ADR-0002, decision 4).

9. **Mobile first, and a web app.** Every screen is designed at
   phone size first, then widened (AGENTS.md rules 7 and 8), and each
   app ships as an installable, offline web app at parity with the
   phone (ADR-0008), as Invest and Wellness do.
10. **The assistant works offline, by the one AI pattern.** Each
    app's assistant (HR's Advisor, Press's, Ops's Helm, Sentinel)
    follows [ADR-0018](0018-one-ai-pattern.md), as Tally and Mira
    do: `dutiva`, `device` and `own`; with no connection, `device`
    runs the model on the phone, computer or browser through
    `dutiva_device_ai`, and the conversation stays on the device. A
    crisis turn never reaches a `device` or `own` model: it gets the
    product's fixed safety reply and the crisis card, from the core's
    crisis rule. Each product adopts ADR-0018 in an ADR of its own
    (its decision 10) before its assistant ships: it names the
    assistant, its fixed safety reply, what it may see, and whether
    an own cloud key is allowed.

## Build order

1. ADR-0017 step 1: the shared base (`dutiva.json`) and the merging
   generator, with HR's, Press's, Ops's and Sentinel's token files.
2. `apps/hr` at the prototype's screens, over a `CorePort` and an
   in-memory fake, at phone and laptop sizes, EN and FR, light and
   dark. HR's domain rules (statutory notice, overtime, the
   compliance score) move into the core as fixed-precision decimal.
3. HR's backend reshaped in `dutiva-canada/hr`: demo mode out of
   release builds; the other products' code, functions and migrations
   removed once their own product stands.
4. Press, then Ops, then Sentinel: backend in its repo on a fresh
   project, app here.

## Consequences

- All applicable product apps share Rust services but build only their own
  product surface (ADR-0031); shared changes are checked across products.
- The HR repo shrinks to one product; every cross-product path that
  ran inside one Supabase project goes away.
- The specs in `pr`, `ops` and `cyber-security` change where they
  name React, Vite or their own palettes.

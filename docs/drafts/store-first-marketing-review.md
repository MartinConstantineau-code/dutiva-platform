# Dutiva store-first landing concept — review only

**Status:** Founder-directed target-state marketing design, not implemented architecture or an approved launch. December 23, 2026.

[Open the standalone English / Québec French HTML prototype](../prototypes/dutiva-store-first-landing.html).

## Positioning and audience

One record. Every function.

Your business operations, local-first, Canadian compliance built in.

For organizations and individuals.

The first impression is one record system, not HR or a collection of apps. Individual use is named above the fold and visible in the primary navigation, with a dedicated Personal section. Wellness and Careers are peers and bridges; employer access never extends to private individual records. Personal has its own route and equal visibility; its existing product routes must remain discoverable. No product-specific assistant naming in the hero.

## Wireframe

1. Compact header, Dutiva wordmark, Views, Personal, Pricing and FAQ; language switch.
2. Text-only hero, exact tagline and subheading, explicit audience line. Two CTAs: Start free and See it work. No screenshot, video, delayed animation or HR-first content.
3. Six equally sized cards in a single desktop row, 3-column tablet grid and 2-column phone grid; each has an icon, name, single sentence and direct link. One store/access strip beneath them.
4. Three peer durability blocks: statutory provenance, English and Québec French output, local-first device records and optional sync.
5. Personal: one prominent section, a short private-scope statement and direct navigation. No extra personal feature grid on the landing page.
6. Trust: three concise lines; footer contains proposed free-first pricing, FAQ, privacy/AI disclosure, and Ellis mention once per locale.

Typography: one sans-serif stack, regular and bold. Neutral canvas and one green accent. The prototype has its own standalone CSS; implementation must map it to the actual design tokens, existing brand assets and both themes. French is self-authored review copy.

## Cards and current destinations

| View | Icon | Copy |
|---|---|---|
| HR | Document | Employment compliance grounded in ESA, LNT and CLC. |
| Press | Megaphone | Plan campaigns, draft releases and track media coverage. |
| Core | Records grid | Manage contacts, finance and governance records. |
| Sentinel | Shield | Register assets and schedule compliance checks. |
| Wellness | Heart | Keep employee journals private from employers. |
| Careers | Briefcase | Organizations post roles; candidates apply. |

Current destinations remain accessible: HR, Press, Ops (target Core), Sentinel, Wellness, Careers and the current For You page. Personal will retain access to Novera, Library, Wellness and Careers. Naming changes and route redirects require approval.

## FAQ and search metadata

The prototype includes five FAQ entries: what Dutiva is, individual usage, employer visibility, cloud dependency and compliance guidance. FAQ answers are limited to two short sentences.

Meta title: Dutiva | Local-first Canadian operations and personal records

Meta description: Local-first records for Canadian organizations and individuals. Six connected business views and a private personal space.

The prototype intentionally includes noindex. Remove only when the release gates are satisfied.

## Pricing consistency

The proposed platform tiers are Free, Plus and Teams; these names and any entitlements or prices are unapproved placeholders, not a replacement for [the accepted pricing ADR](../adr/0033-pricing.md). The existing detailed feature tables remain accessible through the current plans page. No plan entitlement is changed by this proposal.

Follow-up implementation must use one shared pricing template, a dedicated English and French pricing URL per product, a consistent compare-plans control, and a clear plan-difference summary derived from the complete feature tables. Preserve all feature rows, qualifiers, previews, limits and billing notes. Distinguish capacity-only changes from new capabilities; do not invent exclusions or paid features. Preserve old pricing links with redirects. Review any new three-tier packaging separately with the founder.

## Release gates

- The current account and data architecture is governed by [ADR-0002](../adr/0002-identity-and-cross-domain-memory.md) and [ADR-0035](../adr/0035-sign-in-and-consolidation.md). The latter proposes shared sign-in while maintaining product boundaries. The single-store identity, access model and CRDT direction in the brief are target requirements, not verified production capabilities. Amend the ADRs with the founder before implementation. Do not join existing product databases or loosen wellness/personal isolation.
- Validate data authorization, employer-blindness and individual export on every supported platform; prove offline core operation, optional synchronization, and the actual reconciliation protocol.
- Verify provenance coverage for compliance documents, not unrelated personal records. Verify dual-language generated output. Review privacy-law language with evidence; technical design alone cannot establish legal compliance.
- Keep current sign-in, plan status, data boundaries, and product readiness accurately stated until those gates pass. The prototype is not a sign-in flow; Start free demonstrates navigation to the draft pricing area. Links marked as current point to the current marketing pages, not the target system.
- Test desktop, mobile, keyboard, both languages, light and dark, and actual navigation in the integrated marketing site. Static HTML structure and local/known-route links were checked; JavaScript syntax checked. Browser rendering was unavailable in this environment, so visual verification remains open.

No production page, plan table, authorization rule, route or backend is changed by this design-only draft.

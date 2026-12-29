# Dutiva store-first landing concept — review only

**Status:** draft — founder-directed target-state marketing design, not implemented architecture or an approved launch. December 23, 2026.
**Next review:** before implementation or treatment as an approved launch surface.

[Open the standalone English / Québec French HTML prototype](../prototypes/dutiva-store-first-landing.html).

## Positioning and audience

One record. Every function.

Your business operations, local-first, Canadian compliance built in.

For organizations and individuals.

The first impression is one record system, not HR or a collection of apps. Individual use is named above the fold and visible in the primary navigation, with a dedicated Personal section. Wellness and Careers are peers and bridges; employer access never extends to private individual records. Personal has its own route and equal visibility; its existing product routes must remain discoverable. No product-specific assistant naming in the hero.

## Wireframe

1. Compact header, existing Dutiva brand mark, Platform, Personal, Pricing and FAQ; language and theme controls.
2. Text-only hero, exact tagline set on two lines (forest-green emphasis on the second), exact subheading, explicit audience line. Two CTAs: Start free and See it work. No screenshot, video, delayed animation or HR-first content.
3. Six equally sized cards in a single desktop row, 3-column tablet grid and 2-column phone grid; each has an icon, name, single sentence and direct link. One store/access strip beneath them, with a short rule from each card on wide screens to express the shared store.
4. Three peer durability blocks: statutory provenance, English and Québec French output, local-first device records and optional sync.
5. Personal: one prominent forest-green section, a short private-scope statement and direct navigation. No extra personal feature grid on the landing page.
6. Trust: three concise lines; footer contains proposed free-first pricing, FAQ, privacy/AI disclosure, and Ellis mention once per locale.

Typography: Manrope, regular and bold, embedded with its OFL notice and French glyphs. Use the existing Dutiva mark and shared brand token colours: light cream, navy ink, forest green; the dark palette uses the shared moss/parchment tones. The stand-alone prototype supports a theme switch and an initial system preference. Card geometry, link affordances and typography are consistent across views. Implement it using generated design tokens and the established brand assets, not hardcoded production colours. French is self-authored review copy.

## Cards and current destinations

| View | Icon | Copy |
|---|---|---|
| HR | Document | Draft employment documents with ESA, LNT and CLC citations. |
| Press | Megaphone | Plan campaigns, draft releases and track coverage. |
| Core | Records grid | Keep contacts, finances and governance records together. |
| Sentinel | Shield | Register assets, schedule checks and document findings. |
| Wellness | Heart | Private wellbeing journals. No employer access. |
| Careers | Briefcase | Publish roles. Find work. Apply. |

Current destinations remain accessible: HR, Press, Ops (target Core), Sentinel, Wellness, Careers and the current For You page. Personal will retain access to Novera, Library, Wellness and Careers. Naming changes and route redirects require approval.

## FAQ and search metadata

The prototype includes five FAQ entries: what Dutiva is, individual usage, employer visibility, cloud dependency and compliance guidance. FAQ answers are limited to two short sentences.

Meta title: Dutiva | Local-first Canadian operations and personal records

Meta description: Dutiva connects business operations and personal records in one local-first platform. Canadian compliance built in.

The prototype intentionally includes noindex. Remove only when the release gates are satisfied.

## Pricing consistency

The proposed platform tiers are Free, Plus and Teams; these names and any entitlements or prices are unapproved placeholders, not a replacement for [the accepted pricing ADR](../archive/adr/0033-pricing.md). The existing detailed feature tables remain accessible through the current plans page. No plan entitlement is changed by this proposal.

Follow-up implementation must use one shared pricing template, a dedicated English and French pricing URL per product, a consistent compare-plans control, and a clear plan-difference summary derived from the complete feature tables. Preserve all feature rows, qualifiers, previews, limits and billing notes. Distinguish capacity-only changes from new capabilities; do not invent exclusions or paid features. Preserve old pricing links with redirects. Review any new three-tier packaging separately with the founder.

## Release gates

- The current account and data architecture is governed by [ADR-0002](../archive/adr/0002-identity-and-cross-domain-memory.md) and [ADR-0035](../archive/adr/0035-sign-in-and-consolidation.md). The latter proposes shared sign-in while maintaining product boundaries. The single-store identity, access model and CRDT direction in the brief are target requirements, not verified production capabilities. Amend the ADRs with the founder before implementation. Do not join existing product databases or loosen wellness/personal isolation.
- Validate data authorization, employer-blindness and individual export on every supported platform; prove offline core operation, optional synchronization, and the actual reconciliation protocol.
- Verify provenance coverage for compliance documents, not unrelated personal records. Verify dual-language generated output. Review privacy-law language with evidence; technical design alone cannot establish legal compliance.
- Keep current sign-in, plan status, data boundaries, and product readiness accurately stated until those gates pass. The prototype is not a sign-in flow; Start free demonstrates navigation to the draft pricing area. Links marked as current point to the current marketing pages, not the target system.
- Test desktop, mobile, keyboard, both languages, light and dark, and actual navigation in the integrated marketing site. Static HTML structure, local/known-route links, JavaScript syntax, both font subsets' visible glyph coverage and palette text contrast were checked. Main contrast pairs exceed 4.5:1. Narrow headline widths were measured; the French headline may naturally wrap at 320 px. Browser rendering was unavailable in this environment, so visual verification remains open.

No production page, plan table, authorization rule, route or backend is changed by this design-only draft.

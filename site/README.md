# site: dutiva.ca

The Dutiva marketing site at **dutiva.ca**: one static site for the whole
ecosystem and HR's public pages, in English (no prefix) and French
(`/fr`). The decisions behind it are ADR-0025
(`docs/archive/adr/0025-one-marketing-site.md`) and ADR-0027 (it lives here, in
the platform's Dart workspace).

```
lib/site.dart          Lang, Msg (en/fr pairs), the page layout and components
lib/products.dart      The ten products, their paths, status and marks
lib/money.dart         formatMoney, a port of the platform's (never a bare $)
lib/pricing.dart       Every app's plans and the bundles, each app's prices switched on
                       one at a time (pricesLive; ADR-0033)
lib/pages/             One file per page: home and privacy, sides (For you, For
                       organizations), hr, invest, wellness, coming (Press, Ops,
                       Sentinel: in development); parts.dart, the shared cards
lib/hr_pages.dart      Renders HR's carried pages from content/hr/*.json
lib/build.dart         Builds every page, the hashed assets, 404, sitemap, robots
content/hr/            HR's pages as JSON, from tool/import_hr (never edit)
assets/site.css        The look, over the generated tokens
assets/tokens.css      Generated from packages/dutiva_design/tokens/dutiva.json
public/                The built site, committed; Vercel serves it as it is
redirects.json         HR's old doors and app addresses, for the hosting config
tool/                  build.dart, gen_tokens.dart, serve.dart, import_hr/
test/site_test.dart    Links, hreflang, money, emoji, size, each product's claims
```

| Page | English | French |
|---|---|---|
| Home | `/` | `/fr` |
| For you | `/for-you` | `/fr/pour-vous` |
| For organizations | `/for-organizations` | `/fr/pour-les-organisations` |
| Dutiva Personnel | `/hr` | `/fr/rh` |
| Dutiva Investissement | `/novera` | `/fr/novera` |
| Dutiva Santé | `/wellness` | `/fr/mieux-etre` |
| Dutiva Économie | `/economy` | `/fr/economie` |
| Dutiva Intelligence | `/intelligence` | `/fr/intelligence` |
| Dutiva Communication | `/press` | `/fr/presse` |
| Dutiva Gestion | `/ops` | `/fr/ops` |
| Dutiva Contrôle | `/sentinel` | `/fr/sentinel` |
| Dutiva Carrières | `/careers` | `/fr/carrieres` |
| Dutiva Archive | `/library` | `/fr/bibliotheque` |
| Personnel pricing | `/hr/pricing` | `/fr/rh/tarifs` |
| Investissement pricing | `/novera/pricing` | `/fr/novera/tarifs` |
| Santé pricing | `/wellness/pricing` | `/fr/mieux-etre/tarifs` |
| Économie pricing | `/economy/pricing` | `/fr/economie/tarifs` |
| Intelligence pricing | `/intelligence/pricing` | `/fr/intelligence/tarifs` |
| Communication pricing | `/press/pricing` | `/fr/presse/tarifs` |
| Gestion pricing | `/ops/pricing` | `/fr/ops/tarifs` |
| Contrôle pricing | `/sentinel/pricing` | `/fr/sentinel/tarifs` |
| Carrières pricing | `/careers/pricing` | `/fr/carrieres/tarifs` |
| Archive pricing | `/library/pricing` | `/fr/bibliotheque/tarifs` |
| Plans for every app | `/plans` | `/fr/forfaits` |
| Privacy on this site | `/privacy` | `/fr/confidentialite` |
| Security and trust | `/security` | `/fr/securite` |
| HR's pages (carried) | `/about`, `/legal/*`, `/help/*`, `/guides/*`, `/blog/*`, … | HR's French slugs, unchanged |

The old HR pricing addresses redirect to the canonical product pricing page.
All ten dedicated pages and the catalogue render their comparisons from
the same plan data and full feature matrices; the differences-only view
does not change any entitlements or sale status. The home presents the
founder's shared-store direction without claiming an implemented unified
identity or store. Personal and all existing product routes remain
discoverable.

## Commands

```bash
dart pub get
dart run tool/build.dart                # after any change: rebuilds public/
dart run tool/build.dart --preview      # every price shown, into build/preview/ (not public/)
dart run tool/serve.dart                # http://localhost:4321, with clean URLs
dart run tool/gen_tokens.dart           # after the platform's dutiva.json changes
node tool/import_hr/import_hr.mjs ../../dutiva-hr   # re-carry HR's pages (needs its node_modules)
```

## Before committing

```bash
dart format --set-exit-if-changed lib tool test
dart analyze
dart test
dart run tool/build.dart --check
dart run tool/gen_tokens.dart --check
```

## Hosting

Vercel, as a static project: no build step (`public/` is committed),
clean URLs, no trailing slash, strict headers in `vercel.json` (one
script allowed, the site's own theme switch). The site sets no cookies and
loads nothing from another origin; the theme choice stays in the visitor's
browser.

One Vercel project serves this site with every app (ADR-0027); the
hosting config in `deploy/` reads this folder's `vercel.json` headers and
`redirects.json`. HR's old interactive pages (contact, status, the
jurisdiction tool, the job board) are built here now, in `lib/pages/support.dart`
(ADR-0027, Amended 2026-11-26); its React build keeps only its shell routes
(signing, the demo, the job board's postings, the workspace confirmation).

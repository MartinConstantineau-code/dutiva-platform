# Product names

**Status:** active product naming truth (last amended 2026-12-27).

The official names of Dutiva's products. Use these everywhere a product is
named: the site, the apps, email, store listings, legal pages and press.

Decided 2026-11-29. Marketing amendment 2026-12-23: Novera as the bilingual
marketing name for Invest. Marketing amendment 2026-12-24 (the founder):
the suite is renamed with French-first names, the same in both languages.
App strings, service addresses and internal identifiers retain the earlier
names (Invest/Placements, and the per-app codebases) until a separate
migration is approved.

Marketing amendment 2026-12-27 (the founder): KindBudget is named Dutiva
Économie; the merged Nova and GenAI assistant product is named Dutiva
Intelligence.

| Name (both languages) | Domain | Earlier name |
|---|---|---|
| Dutiva Personnel | HR | Dutiva HR / Dutiva RH |
| Dutiva Santé | Wellness | Dutiva Wellness / Dutiva Mieux-être |
| Dutiva Communication | Press | Dutiva Press / Dutiva Presse |
| Dutiva Carrières | Careers | Dutiva Careers / Dutiva Carrières |
| Dutiva Gestion | Ops | Dutiva Ops / Dutiva Opérations |
| Dutiva Investissement | Investments | Dutiva Novera (Invest) |
| Dutiva Contrôle | Oversight | Dutiva Sentinel |
| Dutiva Archive | Documents | Dutiva Library / Dutiva Bibliothèque |
| Dutiva Économie | Budgeting | KindBudget |
| Dutiva Intelligence | Personal assistant | Nova and GenAI |

## Rules

- **"Dutiva" stays the same in both languages.** It is the brand.
- **The descriptive word is French, in both languages.** The 2026-12-24
  names are the product names as coined; they are not translated. This
  satisfies Quebec's Charter of the French language (as amended by
  Bill 96, in force June 1, 2025) by construction: the descriptive part
  of each trademark is French everywhere the product appears.
- **Short forms** (in navigation, inside a sentence once the full name has
  appeared): drop "Dutiva" and keep the word — "Personnel", "Santé",
  "Communication", "Carrières", "Gestion", "Investissement", "Contrôle",
  "Archive", "Économie", "Intelligence" — in English and French text alike.
- Plan names follow the product: marketing uses "Investissement Plus",
  "Santé Plus" and the like in both languages. Existing in-app plan names
  remain until the app migration.

## Where the names live in code

- Site: `site/lib/products.dart` (`name`, `navLabel`).
- Apps: each app's `appName` in `packages/dutiva_l10n/lib/src/<app>/common.dart`,
  and `apps/invest/lib/strings.dart` for Invest. These keep the earlier
  names until the migration is approved; the site's names lead.

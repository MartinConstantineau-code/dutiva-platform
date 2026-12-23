# Product names

The official names of Dutiva's products, in English and French. Use these
everywhere a product is named: the site, the apps, email, store listings,
legal pages and press.

Decided 2026-11-29. Marketing amendment 2026-12-23: Novera is the approved bilingual marketing name for Invest. App strings, service address and internal identifiers retain Invest/Placements until a separate migration is approved.

| English | French |
|---|---|
| Dutiva HR | Dutiva RH |
| Dutiva Careers | Dutiva Carrières |
| Dutiva Wellness | Dutiva Mieux-être |
| Dutiva Library | Dutiva Bibliothèque |
| Dutiva Novera (marketing; formerly Invest) | Dutiva Novera (marketing; auparavant Placements) |
| Dutiva Press | Dutiva Presse |
| Dutiva Ops | Dutiva Opérations |
| Dutiva Sentinel | Dutiva Sentinel |

## Rules

- **"Dutiva" stays the same in both languages.** It is the brand.
- **The descriptive word is translated.** Quebec's Charter of the French
  language, as amended by Bill 96 (in force June 1, 2025), requires the
  generic or descriptive part of a trademark to appear in French. "HR",
  "Wellness", "Invest" and the like are descriptive, so each has a French
  form.
- **Sentinel is a coined name**, not a description, so it stays as is.
- **HR is "Dutiva HR"**, not "Dutiva" alone, so the company and the HR
  product are never confused.
- **Short forms** (in navigation, inside a sentence once the full name has
  appeared): drop "Dutiva" and keep the translated word — "Novera",
  "Opérations", "Presse", "RH". Never use the English short form in French
  text.
- Plan names follow the product: marketing uses "Novera Plus" in both languages. Existing in-app plan names remain until the app migration.

## Where the names live in code

- Site: `site/lib/products.dart` (`name`, `navLabel`).
- Apps: each app's `appName` in `packages/dutiva_l10n/lib/src/<app>/common.dart`,
  and `apps/invest/lib/strings.dart` for Invest.

# AGENTS.md

Instructions for AI coding agents working in `site/`. The platform's
root `AGENTS.md` applies too.

## What this is

The Dutiva marketing site (dutiva.ca): static pages presenting every
Dutiva product, and HR's public pages (legal hub and policies, help,
guides, blog, FAQ, about, pricing, templates, known limitations,
changelog, comparisons), built by a small Dart generator into `public/`.
The site and hosting decisions are now consolidated in the platform's ADR-0043. Each app is on
its own subdomain at `/app` (`hr.`, `careers.`, `invest.`, `wellness.`).
Every app is in development (the founder, 2026-11-29), and the pages are
written to stay true when one launches: an app's status lives only in its
switches in `lib/products.dart`. `stage` (`Stage.development` or
`Stage.live`) gives the eyebrow's middle and a product page's "where
it stands" line; while every app shares the stage (`allInDevelopment`),
the **In development** chips stay off the rows, cards and group headings
and the one line about stage (`stageLine`) says it once a page instead —
the home, the two sides and the plans catalogue included (the founder,
2026-12-23: better than repeating it a million times). The day stages
differ, the per-item chips return and the mixed line names the marked
apps; a product's own page always says it once in the eyebrow, since a
reader can land there directly. `access` says how to get in (**Open to
sign up**, **By invitation**, **No sign-in yet**) — it differs app to app,
so its chip stays per item in every state; `previewNote` says what an app
keeps where a reader should know before trying it (Press, Ops and Sentinel
save to the organization's account; Library keeps files on the device). Write
the words around them so they read the same either way: no "today", "early
build" or "coming" in prose; flip `stage` to `Stage.live` and nothing else
needs editing. Plans and bundles not on sale yet carry **Early preview**
(`earlyPreview`, ADR-0048), which is about the price, not the app — on the
bundles table it is said once in the section's heading, not on every row
(the founder, 2026-12-23).

**Product pages are short** (the founder, 2026-11-29): what the app is, its key points, how to start and where it stands; the rest of the tour goes in one fold at the end, `everything(l, [...])` in `lib/site.dart` (a `<details>` that opens without a script). A link to something inside the fold points to a page of its own instead (every product's **See plans** goes to its own pricing URL). **About** is the company's own page (`lib/pages/about.dart`), in the company's voice, with no personal presence.

**What's new** (`/whats-new`, `lib/pages/changes.dart`) is every app's dated log for people: add each change a person can see or use at the top, in plain words, with the apps it touches, and never rewrite a published entry. The security and trust page says only what is so; each app's band links to it.

**Editorial product previews** (`lib/pages/product_previews.dart`) open all ten product pages and the founder-approved corporate home is text-led and value-first, with ten peer product cards and a prominent Personal section. The shared-store/local-first direction is a target, not a live claim; use explicit direction wording until the architecture gates pass. Do not claim a central cross-product identity or one sign-in. Use static semantic HTML with bilingual, fictional example data; never misrepresent an illustration as live app output. The two audience pages may retain inline SVG drawings (`mockPair`). One cached stylesheet has a 58 KB budget (`test/site_test.dart`), increased for the distinct responsive previews. Preserve the complete plan and feature comparison matrices in both languages.

## Structure

The site has two sides, as a bank has personal and business: **For you**
(`/for-you`: Wellness, Invest, Careers, Library) and **For organizations**
(`/for-organizations`: HR, Press, Ops, Sentinel; Wellness too, which an
organization can offer). Library's page (`/library`) has no fact sheet
behind it yet, so it claims only what `docs/wiki/Library-App.md` says is
built (the founder asked for a page per product, 2026-11-27). Careers' page (`/careers`) carries HR's
own words for its job board. Each
product sets its `side` in
`lib/products.dart`; the header marks the page's side, and every product
page ends with the other apps on its side (`lib/pages/parts.dart`).

The footer is the company's: every app, the company's pages and where each
app's policies live. What belongs to one app sits in that app's **band**
above the footer, on its pages (`lib/pages/bands.dart`; a page names its app
in `Page.app`). The header's **Help** (`/support`) is help with every app;
HR's own Help Centre keeps `/help`. A link that belongs to one app goes in
its band, never in the footer.

## Rules

1. **Each product's fact sheet governs its page.** HR:
   `dutiva-canada/hr` `docs/CANONICAL_FACTS.md`; Invest:
   `dutiva-canada/invest` `docs/FACTS.md`; Wellness:
   `dutiva-canada/wellness` `docs/CANONICAL_FACTS.md`; Press, Ops,
   Sentinel: `docs/FACTS.md` in `pr`, `ops`, `cyber-security`. These
   repositories remain frontend/content inputs even though their backend
   source has moved to this repository's `backends/` tree. Where an
   accepted platform ADR is newer than a fact sheet, the ADR wins (Wellness
   access, ADR-0049; Press, Ops and Sentinel self-serve, ADR-0052 through ADR-0054).
   Claim only what is built; a product in development speaks in the future
   tense, with no date and no price. `test/site_test.dart` holds each
   page's required lines and forbidden words; add to it when a fact sheet
   adds one.
   **Prices** live in `lib/pricing.dart` (ADR-0048) with a switch per app,
   `pricesLive`: an app's prices show only once it is switched on, and the
   tests hold that no other app's price appears anywhere. Since 2026-11-26
   every app and the bundles are on, each plan and bundle marked **Early
   preview** and none buyable yet (no plan card has a button), on the plans
   page and each product's dedicated pricing page; a product page that is not open yet still
   states no price. Review the whole
   menu with `dart run tool/build.dart --preview` (writes `build/preview/`,
   never `public/`). Switch an app on only with its fact sheet stating its
   prices.
2. **Bilingual everything.** Every string is a `Msg(en, fr)`. Where the
   product's own catalogue already says it, port the string as it is;
   mark new French `// [FR self-authored]`. EN and FR carry the same
   hedge strength. Follow each product's vocabulary (Invest: "portfolio",
   never "book").
3. **Money is never a bare `$`:** `formatMoney` (`CA$24.00`,
   `24,00 $ CA`).
4. **No emoji. No trackers, cookies, forms or third-party requests, and
   one script only:** `assets/theme.js`, the light and dark switch, which
   keeps the visitor's choice in their own browser and sends nothing. The
   site works fully without it (the theme then follows the device). The CSP
   in `vercel.json` allows only this site's own script, styles, images and
   font.
5. **Design tokens, not literals.** Colours, radii, sizes and spacing come
   from `assets/tokens.css`, generated from the platform's shared base
   (`packages/dutiva_design/tokens/dutiva.json`, ADR-0044), read
   directly. Rerun `dart run tool/gen_tokens.dart`; never edit it by hand.
   Both themes (light and dark) follow the visitor's system setting; check
   both, and phone and laptop widths.
6. **Fast.** No JavaScript beyond the theme switch, one stylesheet, locally served subset fonts (Lora for calm product titles; Manrope regular and bold for the corporate home), hashed assets cached forever.
   The tests hold the size budget.
7. **Nothing joins one product's people with another's** (the platform's
   ADR-0046): this site links to each app; it never signs anyone in or
   shares anything between products.
8. **HR's carried pages are data.** `content/hr/*.json` comes from the
   HR repo's own modules through `tool/import_hr/import_hr.mjs` (run it
   again, never edit the JSON by hand); `lib/hr_pages.dart` renders it.
   A line a newer ADR overrides goes in the script's `FIXES`, with its
   ADR. HR's contact, status, jurisdiction tool and job board are built
   here (`lib/pages/support.dart`; ADR-0043) with no
   form and no script: contact is addresses, status is what the team
   reports (update `statusAsOf` with it), and the tool is two questions
   answered by links. Signing, the demo and the job board's postings stay
   on HR's React build; `redirects.json` lists the old doors for the
   hosting config.
9. **No demo inside any app.** A product demo may live here, outside the
   apps (ADR-0043); none exists yet.

## Before committing

```bash
dart format --set-exit-if-changed lib tool test
dart analyze
dart test
dart run tool/build.dart --check
dart run tool/gen_tokens.dart --check
```

`public/` is generated: rebuild it with `dart run tool/build.dart` and
commit it with the change that caused it.

- **The assistants page** (`pages/assistants.dart`, `/assistants`): each assistant is shown with its portrait from the drawn set in `docs/design/assistants/`, approved for the site by the founder on 2026-11-30 and rendered to `assets/assistants/*.webp` by `tool/portraits_webp.py` (run it again when the set changes). Each line repeats what the app's own page says.

## Held since the 2026-11-30 audit

- **The corporate home** presents the Dutiva parent brand, ten equally prominent product cards, the shared-store direction stated as a goal, Personal as first-class navigation and section, all ten distinct product routes and the full company footer.
- **One way into an app:** every product's button reads **Open the app**, never "testing build", so nothing needs rewording when an app launches.
- **A standing notice once per page:** a product's disclaimer sits at its opening, not again in "where it stands".
- **Titles read as lines:** a one-sentence page title has no closing period (`headline()` in `lib/site.dart`, applied to HR's carried titles too); a two-sentence title keeps its stops.
- **The company's voice everywhere:** no person is named as author or contact, on any page; HR's carried bylines and answers are rewritten by the importer's `FIXES`.
- **`theme.js`** also lets Escape close the phone menu; the privacy notice says so.

## Marketing amendment (2026-12-23, repositioned the same day)

The founder approved the ecosystem landing and Personal as a first-class
scope, then directed the editorial repositioning the same day: the brand
promise is **Everything that matters, in good order.** / **L’essentiel,
en bon ordre.** — the value; the shared store and the rest of the architecture are its evidence, worded
as direction, never as the promise itself. The current production copy must
qualify future-state claims until ADR-0046 and the implementation support
the promised access/sync/output behavior. A central cross-product identity
or one-sign-in claim is not approved direction. The
product cards carry the canonical names of docs/brand/product-names.md
(Ops, never a hybrid); keep every current route. Every page that shows
the apps uses a single compact shared development notice derived from the
product stages (`stageLine`); a product page's own status lives in its
eyebrow.

Each product has a canonical `<product path>/pricing` and
`<French product path>/tarifs`, linked from its own page and the all-plan
catalogue. Legacy HR pricing addresses redirect permanently. Every product
uses the same comparison control and dedicated pricing template; the
difference table projects only unequal rows from the full canonical
comparison. Keep every full matrix, HR Scale/Partner distinctions, billing
notes, and template tiers. No price, entitlement or sale status changes;
the proposed three-tier platform packaging is a separate review. The
catalogue keeps a 244 KB raw / 36 KB gzip cap, HR pricing an 80 KB raw cap,
and all other pages retain the 40 KB raw cap.

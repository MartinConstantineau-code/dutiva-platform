# ADR-0025: One marketing site for every product (hosting amended by ADR-0027)

**Status:** Accepted (2026-11-23). Built: `dutiva-canada/website`, every
product's page in English and French, served from a preview address. The
cutover of dutiva.ca waits on the list in Cutover.
**Amended 2026-11-24** by [ADR-0027](0027-one-project-app-subdomains.md): the site moves into this repo as `site/` and takes HR's public pages; `dutiva-canada/website` is archived; one Vercel project serves it with every app.
**Date:** 2026-11-23
**Deciders:** Martin Constantineau (founder)
**Applies to:** the public pages of every Dutiva product, the new repo
`dutiva-canada/website`, and the marketing parts of `dutiva-canada/hr`,
`dutiva-canada/invest` and `dutiva-canada/wellness`.
**Builds on:** [ADR-0001](0001-native-platform.md) (marketing sites stay
small static pages, not Flutter),
[ADR-0002](0002-identity-and-cross-domain-memory.md) (nothing joins one
product's people with another's), [ADR-0008](0008-web-apps.md) (each app
is its own web app), [ADR-0017](0017-one-shared-look.md) (one shared
look), [ADR-0019](0019-hr-press-ops-sentinel-native.md) (one product per
repo; a demo lives only outside the apps),
[ADR-0020](0020-hr-native-workspace.md) (decision 10: HR's marketing site
moves to its own website repo).

## Current reading

ADR-0027 explicitly supersedes the separate website repository, copied-token generation and old app addresses. The site is in site/ and shares the web deployment, with public content distinct from app storage and authentication. Product facts and honest release status remain binding; ADR-0033 governs preview pricing. ADR-0027 records interactive route and product-site exceptions to the initial static-only plan.

**Marketing amendment (2026-12-23, founder-approved; repositioned the
same day):** the corporate home uses “Everything that matters, in good
order.” as the brand promise, six equal view cards and first-class
Personal navigation. The earlier “One record. Every function.” tagline
was superseded the same day: the architecture is evidence for the
promise, not the promise itself. Preserve every
public product page and keep current access and storage scopes accurately
stated; ADR-0002 and ADR-0035 are not superseded by marketing. The home uses
locally served Manrope (400/700), existing brand tokens, both themes, and
the current logo. Other page typefaces remain unchanged. Each product has
its own bilingual pricing page and identical comparison controls, with a
differences-only projection plus the complete feature tables. The legacy
HR pricing URL redirects. ADR-0033 prices, entitlements, preview rules and
product identities remain binding; proposed platform packaging and store
migration require separate decisions.

The dated text below retains original rationale and decision history; explicitly superseded deployment and implementation descriptions are historical.

## Context

- **Three marketing sites, each inside a product repo.** dutiva.ca is the
  HR repo's React site: HR's landing, pricing, a legal hub of 26
  policies, help, blog, guides, careers, and "door" pages for Invest,
  Wellness and PR. invest.dutiva.ca and wellness.dutiva.ca each have their
  own React landing beside their app. Press, Ops and Sentinel have none.
- **They have drifted.** The HR site still sells "the operations around
  it" (now Dutiva Ops), says every door is by invitation (Wellness's
  sign-up is open, ADR-0011), and calls the Press product "Dutiva PR".
  Invest's web brand still describes the retired "obsidian terminal".
- **ADR-0020 (decision 10)** moves HR's marketing site to its own website
  repo; **ADR-0019** wants one product per repo. Nothing yet presents the
  six products together.
- **The founder's choices (2026-11-23):** one site at dutiva.ca for the
  ecosystem; plain HTML from a small generator, not a framework; a page
  for each product, those not yet open marked "in development"; the repo
  is `dutiva-canada/website`.

## Decision

1. **One site, dutiva.ca, in its own repo.** `dutiva-canada/website`
   holds the public pages of every product: the home page (the six
   products, how every Dutiva app works), one page per product and the
   site's own privacy notice. English has no prefix; French lives under
   `/fr` with its own slugs (`/hr` and `/fr/rh`, `/wellness` and
   `/fr/mieux-etre`, `/press` and `/fr/presse`).
2. **Static HTML from a small Dart generator.** Each page is Dart code
   over `Msg(en, fr)` pairs; `tool/build.dart` writes `public/`, which is
   committed and served as it is (Vercel, no build step). No JavaScript,
   no cookies, no forms, no analytics, nothing loaded from another
   origin; one stylesheet and one subset font (Lora), hashed and cached
   forever. The CSP allows nothing else.
3. **The shared look, from the shared base.** The site's CSS custom
   properties are generated from a copy of `tokens/dutiva.json`
   (`tool/gen_tokens.dart`, whose `--check` compares the copy with this
   repo's). This is how ADR-0017 decision 3 reaches the marketing site:
   the generator sits in the website repo, the source stays here. The
   system font for text, Lora for the titles of the calm products' pages
   (HR, Wellness, Press, Ops, the home page), both themes from the
   visitor's setting.
4. **Each product's fact sheet governs its page**, and an accepted ADR
   newer than the fact sheet wins (Wellness's open sign-up, ADR-0011;
   Press, Ops and Sentinel self-serve, ADR-0022 to 0024). Strings the
   product's catalogue already has are ported as they are; new French is
   marked `[FR self-authored]`. The site's tests hold each page's
   required lines (its standing disclaimer, Invest's "invite-only" and
   "Asking doesn't guarantee a spot", Sentinel's "nothing detected
   within the checks that ran") and the words its fact sheet forbids.
5. **A product not yet open says so.** Press, Ops and Sentinel each get a
   page in the future tense: what it will be, its required framing, "not
   open yet", no date, no price and no waitlist (none exists; a question
   goes to support@dutiva.ca).
6. **The site links to each app; it holds no account.** Calls to action
   go to the product's own app (`dutiva.ca/app`, `invest.dutiva.ca/app`,
   `wellness.dutiva.ca/app`) or its own invite request. Nothing on the
   site signs anyone in, stores anything, or carries anything between
   products (ADR-0002).
7. **Marks.** HR uses the Dutiva maple leaf; Invest, Wellness and
   Sentinel their app icons (Sentinel's lantern, the founder's choice,
   2026-11-23, drawn by `tool/brand_icons.py`). Press and Ops have no mark
   of their own yet (their app icons are the Dutiva leaf); the site shows
   their initial on the shared green until each mark is drawn.

## Cutover

dutiva.ca moves to the new site's Vercel project only when all of this
holds; until then the site deploys to a preview address.

1. **HR's web app stays reachable.** `/app/*` and `/sign/*` keep serving
   HR's web app (ADR-0020): either the website project rewrites them to
   HR's project, or `tool/deploy_hr_web.sh` deploys the app into the
   website's `public/app`.
2. **HR's other pages are carried or redirected.** The legal hub (the
   site's HR page links `/legal` and `/fr/juridique`), help, FAQ, about,
   contact, status, changelog, known limitations, guides, blog,
   templates, comparisons, tools and careers are ported to the website
   repo or kept reachable; the door pages redirect (`/investors` to
   `/invest`, `/wellbeing` to `/wellness`, `/public-relations` to
   `/press`, and their French slugs), and `/employer` to `/app`.
3. **The invite and waitlist forms keep a home.** Invest's invite request
   and HR's waitlist post to their own product's backend; until this site
   has a way to reach them without a shared service, its buttons go to
   the product's own site.
4. **The fact sheets catch up:** Wellness's `CANONICAL_FACTS.md` (open
   sign-up, ADR-0011), Press's `FACTS.md` (self-serve, ADR-0022), HR's
   `CANONICAL_FACTS.md` (the app at `/app`, operations moved to Ops).
5. **Search engines are told:** the sitemap submitted, old URLs
   redirected permanently, never left to 404.

## Consequences

- One place to change what Dutiva says about any product, in both
  languages, under tests that know each fact sheet.
- Product repos lose their landing pages over time; each keeps its app's
  web build, backend, fact sheet and specs.
- The site cannot take a form until a product's backend offers it one;
  every self-serve step happens in the product's own app.
- A seventh product adds a page and a row in `lib/products.dart`.


## Amendment — 2026-12-23 (founder-approved marketing redesign)

- The corporate homepage presents Dutiva as an eight-product ecosystem.
  HR is the featured example, not the identity of the parent brand. Each
  standalone product has its own bilingual marketing page, distinct
  illustrative preview and route to its app and applicable plans.
- Keep the full existing pricing architecture on `/pricing` and `/plans`
  (and their French counterparts): every tier, feature row, explanation,
  access qualifier and proposed-price notice remains. Product-specific
  plan anchors and responsive styling aid navigation without changing
  prices or entitlements.
- Novera is the approved bilingual **marketing** name for Invest, at
  `/novera` and `/fr/novera`. Previous Invest landing paths permanently
  redirect; the internal product ID, application URL, backend and app
  strings are unchanged by this site-only change.
- Illustrations are fictional, not screenshots or live app data. The HR
  example links to the official statute and explicitly requires review.
  Preserve independent product access, current availability and privacy
  boundaries. No additional JavaScript, tracking or cross-product login.

## Amendment — 2026-12-23 (editorial repositioning, founder-directed)

Same day, later direction: the brand positioning moves from the
architecture (“One record. Every function.”) to the value the
architecture serves.

- **Tagline.** “Everything that matters, in good order.” /
  “L’essentiel, en bon ordre.” The supporting line: thoughtfully
  designed tools for organizations and individuals, built in Canada,
  with privacy at their core. The tagline states the value; the shared
  store, the per-product accounts and the encryption are the evidence
  for it, and stay worded as direction and fact exactly as before.
- **Canonical product names everywhere.** The home's six cards use the
  names in docs/brand/product-names.md without invention: the “Core
  (Ops)” hybrid is gone; the card is Ops/Opérations. Novera is the
  marketing name in both languages in every current surface (the dated
  What's new entries keep the names their day used).
- **Navigation vocabulary.** The header's “Platform” becomes
  “Products”, matching the footer; “platform” stops being a marketing
  word for the product family.
- **Editorial standards.** Marketing copy across the site: no SaaS
  filler, no implementation detail presented as customer value, no
  absolute a fact sheet can't carry, French written as French rather
  than translated word for word. The shared store, one sign-in, universal offline use
  and statutory compliance are never stated as existing capabilities;
  direction wording stays until the architecture gates in ADR-0035 pass.
- The visual identity, pricing information architecture, availability
  states, entitlements and honest release status of the earlier
  amendment are unchanged.

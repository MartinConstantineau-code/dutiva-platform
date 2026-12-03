# Devin: the marketing site (dutiva.ca) and the one Vercel project

Paste after `shared-rules.md`.

---

## Task

Bring the Dutiva marketing site in `site/` to cutover: every product
presented truthfully from its fact sheet, HR's public pages carried
over, fast and static, and the one Vercel project (`dutiva-website`)
routing every host as ADR-0027 sets it.

## Repositories

- `martin.constantineau/dutiva-platform` (write): `site/`, `deploy/`,
  `tool/deploy_web.sh`.
- Read-only, for the fact sheets: `dutiva-canada/hr`
  (`docs/CANONICAL_FACTS.md`), `dutiva-canada/invest` (`docs/FACTS.md`),
  `dutiva-canada/wellness` (`docs/CANONICAL_FACTS.md`),
  `dutiva-canada/pr`, `dutiva-canada/ops`, `dutiva-canada/cyber-security`
  (each `docs/FACTS.md`).

## Read first

`site/AGENTS.md` (its rules are binding), `site/README.md`,
ADR-0025 (one marketing site), ADR-0027 (one project, app subdomains),
ADR-0017 (one shared look), ADR-0019 decision 5 (no demo in an app),
`deploy/vercel.dart`, `deploy/middleware.js`, `site/redirects.json`,
`site/test/site_test.dart`.

## Where it stands

The generator, the pages and HR's carried pages are built; dutiva.ca's
cutover waits on its list. Each app lives at `https://<product>.dutiva.ca/app`.
Invest and Wellness are served whole by the same project since 2026-11-28 (app at `/app`, their React sites elsewhere).
Press, Ops and Sentinel run testing builds the site never links; their
pages say "in development", future tense, no date, no price. Library
(ADR-0028) is not built and is not on the site.

## Work, one merge request each

1. **Fact-sheet audit.** For every product page, check each claim
   against its fact sheet (or a newer accepted ADR, which wins). Add
   each required line and forbidden word to `site/test/site_test.dart`.
   Remove or rephrase any claim not built. Report every change in a
   table: page, old line, new line, source.
2. **HR's carried pages.** Rerun `tool/import_hr/import_hr.mjs` against
   the HR repo; never hand-edit `content/hr/*.json`. Overrides go in the
   script's `FIXES` with their ADR. Confirm every old English and French
   slug still resolves, and `redirects.json` covers `dutiva.ca/app` and
   `dutiva.ca/careers/portal` (permanent).
3. **Speed and size.** No JavaScript, one stylesheet, one subset font,
   hashed assets. Measure each page's transfer size and the Lighthouse
   performance and accessibility scores on a phone profile; tighten the
   size budget in the tests to what you measure plus a small margin.
4. **Accessibility and themes.** Every page in light and dark (system
   setting), at 360 px and 1440 px: 4.5:1 text, 3:1 borders, visible
   focus, a skip link, `lang` set per language, headings in order.
   Screenshots of each template in the merge request.
5. **Routing check.** A script (Dart, in `tool/`) that reads the
   generated Vercel config and asserts, per host: the site at
   `dutiva.ca` and `www`, each app's `/app` on its subdomain only, the
   COOP and COEP headers on every Flutter web app, `/sign/*` and
   `/fr/sign/*` on HR's host going to the app's page, the CSP the site
   allows, and no app reachable on another app's host. Wire it into the
   pre-commit list in `AGENTS.md` and the wiki.
6. **Cutover checklist.** A section in `site/README.md`: every DNS
   record (Cloudflare), every domain to add to the Vercel project, every
   auth redirect URL to add to each Supabase project, and the order to
   do them in, with a rollback. Do not perform any of it.

## Out of scope

Forms, analytics, cookies, trackers or third-party requests (none are
allowed). A product demo (it may live here one day, outside any app,
but none is asked for now). Any change to an app.

## Done

`dart test` in `site/` and the routing check pass; the pre-commit gate
passes; the site is built and previewed locally at both widths in both
themes and both languages; the cutover checklist is ready for the
founder.

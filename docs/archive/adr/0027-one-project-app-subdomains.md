# ADR-0027: One Vercel project, each app on its own subdomain, the site in this repo [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0043](../../adr/0043-platform-public-surface.md).
**Date:** 2026-11-24
**Deciders:** Martin Constantineau (founder)
**Applies to:** the marketing site (moved here as `site/`), the hosting
of every web app, `tool/deploy_web.sh`, and the Press, Ops and Sentinel
web builds until each has a backend.
**Amends:** [ADR-0025](0025-one-marketing-site.md) (the site's repo, and
its cutover), [ADR-0020](0020-hr-native-workspace.md) (HR's app address),
[ADR-0026](0026-careers-native-app.md) (Careers' app address),
[ADR-0008](0008-web-apps.md) (where each web app is served).
**Builds on:** [ADR-0002](0002-identity-and-cross-domain-memory.md)
(nothing joins one product's people with another's),
[ADR-0019](0019-hr-press-ops-sentinel-native.md) (no demo in any app).

## Current reading

This ADR is authoritative for web hosting, canonical /app routes, host isolation and shared deployment; ADR-0030 adds the public-model origin only. The December 4 amendment and ADR-0031 retire production stand-ins for Press, Ops and Sentinel; Library retains its recorded device-only mode. Shared deployment and rollback create a shared availability boundary, not authorization to share data or credentials. Verify host rewrites, security headers, worker scope and product-specific secrets before release.

The dated text below retains original rationale and decision history; explicitly superseded deployment and implementation descriptions are historical.

## Context

- The marketing site lived in `dutiva-canada/website` and copied this
  repo's tokens; it had no backend and needed none.
- HR's web app was at `dutiva.ca/app` and Careers' at
  `dutiva.ca/careers/portal`, on the same origin as the marketing pages.
  Invest and Wellness were each at their own subdomain, from their own
  Vercel project.
- Press, Ops and Sentinel have backends written but no Supabase project:
  the organization's free plan holds two projects, HR's and Invest's.
  The founder needs to open their apps and test them now.

## Decision

1. **The site lives here, in `site/`.** Its generator reads
   `packages/dutiva_design/tokens/dutiva.json` directly (no copy). It
   absorbs HR's public pages (legal hub and policies, help, guides,
   blog, FAQ, about, pricing, templates, known limitations, changelog,
   comparisons) with their English and French slugs unchanged.
   `dutiva-canada/website` is archived. There is no marketing backend:
   a form posts to its own product's backend (ADR-0002), never to a
   shared one.
2. **One Vercel project serves every domain** (`dutiva-website`, team
   Dutiva Canada). `tool/deploy_web.sh` assembles the site, the HR React
   build for the routes still interactive (contact, status, the
   jurisdiction tool, the public job board, e-signing, the demo, the
   workspace confirmation), and each Flutter web build under a private
   prefix; host-conditioned rewrites and headers in `deploy/` route each
   host. Every deploy carries every app; one rollback rolls back all.
3. **Each app on its own subdomain, at `/app`:** `hr.dutiva.ca/app`,
   `careers.dutiva.ca/app`, `invest.dutiva.ca/app`,
   `wellness.dutiva.ca/app`, `press.dutiva.ca/app`, `ops.dutiva.ca/app`,
   `sentinel.dutiva.ca/app`. Each is its own browser origin, so no app
   shares storage or a service worker with the site or another app. The
   old addresses (`dutiva.ca/app`, `dutiva.ca/careers/portal`) redirect
   permanently; an installed copy at the old address must be installed
   again.
4. **Invest and Wellness are proxied for now.** Their hosts point at
   this project, which passes every path through to their old projects
   until their landing pages, invite request and staff console move.
   (Amended 2026-11-28: they moved; see the amendment below.)
5. **A build without a backend is a testing build.** When an app is
   built with no `SUPABASE_URL` (Press, Ops and Sentinel today), it
   skips sign-in and opens on an in-memory stand-in, empty, with a
   standing notice that nothing is saved or sent. The stand-in never
   writes a verdict, a finding or a model's answer: what needs the
   server says it is unavailable in this build. It holds no sample data,
   so it is not a demo (ADR-0019). A build with a backend is unchanged
   and carries none of it. The site does not link to a testing build;
   those products' pages stay "not open yet".

   **Amended 2026-11-25 (the founder):** the site now links each testing
   build as an **early preview**, at its `/app` only, always with a line
   saying what the build keeps (Press, Ops and Sentinel: empty, nothing
   saved or sent; Dutiva Library, ADR-0028: files kept on the device).
   Those products' pages still say they are not open yet.

   **Amended 2026-12-04 (the founder):** Press, Ops and Sentinel have
   live backends and their serverless testing mode is retired
   (ADR-0031, amended). A build of one of them without its backend is not
   configured. Library's device-only testing build remains governed by
   ADR-0028 until its backend exists.

   **Amended 2026-11-26 (the founder):** contact, service status, the
   jurisdiction tool and the job board's front page leave the React
   build: the site builds them in its own design (`site/lib/pages/
   support.dart`) with no form, cookie banner or third-party script.
   Contact lists addresses (support, privacy, security, accessibility,
   sales); status is what the team reports, dated; the tool's two
   questions are answered by following links; `/careers` is Dutiva
   Careers' page, linking its app. The React build keeps its shell
   routes only (signing, the demo, the job board's postings, the
   workspace confirmation). `/pr` and `/fr/pr`, the old Press sign-in,
   redirect to `press.dutiva.ca/app`.

## Consequences

- One place to deploy, one config to read; the cost is the whole upload
  on every deploy and one shared rollback.
- Each new subdomain needs its DNS record (Cloudflare) and its domain on
  the project; HR's Supabase project needs the new app addresses in its
  auth redirect allow-list.
- Press, Ops and Sentinel builds pass their own project's address; their
  testing builds ended on 2026-12-04.

## Amended 2026-11-28: Invest and Wellness move in

The proxy let the two apps' sites fall behind: their old projects were
deployed by hand, apart from this one, and wellness.dutiva.ca served a
week-old app (one without the browser's model) while every other app had
moved on. So the one project now answers both hosts whole, and their old
projects retire.

- **The app at `/app`** is built with the others (`tool/deploy_web.sh
  --build wellness,invest`, each with its own `WELLNESS_` or `INVEST_`
  public Supabase address and key) and kept under `/_wellness/` and
  `/_invest/`.
- **Every other path is the product's React site** (landing, invite
  request, privacy, Wellness's community review, Invest's legal pages and
  `.well-known` app links), built from its own repo (`--sites
  wellness,invest`) into `/_wellness_site/` and `/_invest_site/`, its
  pages from its one `index.html`. Wellness's retired addresses
  (`/fr/app`, the community's old paths) redirect to `/app/` as before.
- **The routing is the middleware's** (`deploy/middleware.js`), as the
  proxy was: it runs before the filesystem, so the site's own `/`,
  `/privacy` and `/fr` never answer on those hosts.
- **The headers stay what each host had** on its own project
  (`deploy/hosted/<app>.json`: its policies, Wellness's microphone for
  Mira's voice, Invest's `noindex`), applied by host. Moving them to the
  shared app headers is a later change, made on purpose.
- **The same addresses**, so each browser keeps what it holds there: the
  sign-in, the passkeys, the vault and a downloaded model.
- **Invest's daily sweep is this project's cron** (`/api/cron/invest-sweep`,
  07:45 UTC, `deploy/api/`). It calls `invest-bot` with the sweep secret
  only, the one credential that call takes; no service key is kept here
  (Invest's settings take `INVEST_` names beside HR's). The sweep secret
  was replaced at the move, so the old project's cron can never run a
  second sweep.

**The offline shell now covers the page.** Each app's page is `/app` (the
site drops trailing slashes) and its worker `/app/sw.js`, whose default
scope is `/app/`: the page itself fell outside it, so no app opened
offline (checked on ops.dutiva.ca, 2026-11-28: worker active, page not
controlled). `boot.js` now registers the worker with the page as its
scope (`/app`), the site sends `Service-Worker-Allowed: /app` with each
`/app/sw.js`, and each `sw.js` resolves its files against the app's
folder (`BASE`), not the scope. The old `/app/` registration is let go.
`tool/check_pwa.dart` checks both.


# Surgical site deployment — 2026-12-23 (verification record)

<!-- evidence-metadata
date: 2026-12-26
environment: production
result: passed
products: hr, careers, invest, wellness, press, ops, sentinel, library
-->

**Status: live in production.** dutiva.ca serves the store-first editorial
redesign (branch `design/store-first-landing-review`, head `5f798c96`,
including the pricing-page batch — sized plan grids, single-said money
facts, dedicated-page jump navs with sticky comparison headers, and the
bundles signpost — and the decision-language pricing pass,
redeployed by the same incremental path) as of 2026-12-26. Intermediate heads `301c17d1`, `56081695` and `4984f32f` each
shipped the same way: incremental blob upload, byte-exact tree
verification, promote, production probe in both languages. On 2026-12-26 the
branch integrated main upstream (the shared-store direction wording and
Sentinel's hedged one-liner rode along with the decision-language pricing
pass, both claim-strength corrections the amendment requires).

## Why the deploy did not use `tool/deploy_web.sh`

The hardened pipeline deploys the whole web surface as one unit, and this
machine had none of its prerequisites: no Flutter app builds
(`apps/*/build/web`), no wellness/HR React sibling checkouts at the expected
paths, no Supabase project keys in the environment. Building all eight apps
fresh would have taken hours and — worse — shipped their in-development
state to production unreviewed, which the founder did not ask for. The
founder directed "Deploy" for the marketing site.

## What was done instead

A byte-exact surgical replacement of only the marketing-site files inside
the one Vercel project (`dutiva-website`, ADR-0027), through the Vercel API:

1. Listed production deployment `dpl_FUJCGYPfubrE8RpHjb6jicjKfJrn`'s file
   tree (`GET /v6/deployments/:id/files`) — 1,031 source files.
2. Classified every file: 857 kept untouched (every app build, both hosted
   React sites, `_models`, the `_web` shell, `api/`, `middleware.js`,
   `package.json` — all referenced by their existing SHA-1 blob digests,
   never re-uploaded, never re-built); 171 site files replaced with the
   branch build; 2 retired (`/pricing`, `/fr/tarifs` — both now 308-redirect
   to the per-product pricing pages, from `site/redirects.json`).
3. `vercel.json` regenerated with `deploy/vercel.dart` (adds exactly those
   two redirects; rewrites/crons byte-identical), except the 14 CSP header
   rules for the React-shell and `/app` routes, where production's exact
   rules were preserved because those bytes did not change (the current
   React repo's CSP no longer matches the shell build that is deployed).
4. Rehearsed the exact 1,049-file array on a throwaway project
   (`dutiva-deploy-probe`, deleted after): tree matched with zero missing,
   zero wrong hash; Vercel regenerated `out/middleware` and
   `out/api/cron/invest-sweep` server-side; the new homepage, plans page and
   French-first rows fetched and verified through the rehearsal URL.
5. Created the identical deployment on the real project
   (`dpl_HLpqhKg9pPq3hiuswhxNHq5aATQA`), re-verified the tree, promoted.
   Production is the promote-copy `dutiva-website-dwqfqq1by`.

The scripts are in `temp/deploy_*.py` (operational record, not tooling).

## Post-deploy verification

- dutiva.ca: all eight French-first names, the new hero ("When it matters
  most."), the rows, "See all", the new footer — present; zero old product
  names. French side: all probes pass (« Tout voir », « Pour vous »,
  « Spécialisés. Des identités distinctes. Conçus au Canada. »).
- `/pricing` → 308 → `/hr/pricing` (new redirect live).
- All app hosts answer 200 at `/app` (wellness, invest, hr, ops).
- `tool/live_smoke.py`: 11 passed, 2 failed — the two failures are the
  Invest app-link placeholders (`REPLACE_WITH` in assetlinks.json and the
  Apple Team ID), which failed identically **before** the deploy. Not a
  regression; a standing release requirement (real Apple/Android signing
  identities) that only the founder can satisfy.

## Caveats

- **Production now runs the branch ahead of its merge.** MR !189 still
  waits on CI minutes/the `glrt-` runner token. Merging it changes no
  content — production already is this branch — but the merge is what makes
  main honest. Until then, a deploy of main would regress the site.
- The React shell (`/sign`, `/demo`) is exactly as it was before — its
  routes were already not serving in production (pre-existing; the shell
  build in the deployment is stale and its `/sign` root path never had a
  rewrite). This deploy neither fixed nor degraded it.
- Rollback if ever needed: `vercel promote` or the rollback API back to
  `dpl_FUJCGYPfubrE8RpHjb6jicjKfJrn` (kept as a rollback candidate).

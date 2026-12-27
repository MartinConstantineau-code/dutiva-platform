# Backend import verification and cutover gates (2026-12-08)

<!-- evidence-metadata
date: 2026-12-08
environment: production
result: passed
products: hr, careers, invest, wellness, press, ops, sentinel
-->

## Final position

The backend consolidation is merged and the production web/backend cutover has been executed without GitLab CI runners. Canonical MR !147 merged into `main` as `ecb52c8825f43454e6d8908d134cae8377d8379e`; follow-up production-cutover fixes include `7468949` (`0255` replayability) and `05fcfa0` (function import maps). Fork-only continuation MR !150 was closed as superseded.

Product runtime boundaries remain separate: HR `khtwpxnvziiyplaflwru`, Invest `agzqfnalvgzlyhclwllm`, Wellness `oxvlggxlovwcdrzfgmcm`, Press `eaiznmniqpqajmxjipnm`, Ops `gihgqwxcrpvnlabnhfdx`, and Sentinel `jtvclevrecfdfsszodyl`. No cross-project data migration, replication, shared service key or shared identity change was performed. Personal AI remains independent; only merged MR !149's documented capability review is present.

## Local acceptance evidence

`docs/validation/backend-no-ci-verification.md` is the gate log. In summary, the local runner-independent evidence is:

- pinned backend import integrity: 952/952 files, zero failures;
- HR/Careers Node authorization/submission tests: 123/123;
- HR Vitest operational contracts: 48 files, 586/586 tests;
- HR full migration replay and candidate reservation replay on PostgreSQL 17: passed;
- HR attachment scanner harness: passed;
- HR Deno: 39/39 edge entrypoints typecheck, shared cloud-off tests passed;
- Invest SQL/RLS: passed, including 215 enumerated checks; Invest Deno 231/231 tests and 3/3 entrypoints;
- Wellness SQL, memory-consent and voice-permit concurrency tests: passed; Wellness Deno 20/20 tests (35 steps) and 8/8 entrypoints;
- Ops SQL and Deno passed (42/42 tests, 65 steps);
- Press SQL, newsroom and Deno passed (20/20 tests);
- Sentinel SQL and Deno passed (40/40 tests, 4 steps);
- focused Rust/Careers compatibility checks passed; no unreviewed credential finding remains in the pinned import.

A production-equivalent HR replay was also run before the live migration: the fetched production-only 2026 migration variants were applied first, then canonical `0252`–`0265` were replayed over that state. This exposed and fixed the one non-idempotent policy creation in `0255_public_job_postings_security_invoker.sql`; the rerun passed. The ordinary full HR replay still passed after that fix.

## Composite preview evidence

At clean committed revision `30c1c6337ce28f6238977225047b2d4738923652`, the full composite assembly produced 737 MiB (`hr` 59, `careers` 55, `press` 54, `ops` 56, `sentinel` 54, `library` 56, `wellness` 205, `invest` 177). Every app's hardening marker recorded `worktree_clean=1` and `complete=1`. HR's React build prerendered 138 pages with SEO validation; Wellness and Invest React sites built successfully.

Preview deployment `dpl_7o3SmfWDD5kzLTF8GJMjgFX8q9YC` (`https://dutiva-website-894ivzmnw-dutiva-canada.vercel.app`) reached READY. Smoke results included:

- `/` and `/fr` 200; old `/app` 308 to `https://hr.dutiva.ca/app`;
- `/careers` 200 and the operational React shell routes for job postings, signing, demo and workspace confirmation all 200;
- every product host's `/app` 200 with `<base href="/app/">`;
- Wellness and Invest public sites and Invest `.well-known/assetlinks.json` 200;
- unauthenticated `/api/cron/invest-sweep` 401;
- direct private prefixes 404;
- browser runtime probes 200 for HR/Wellness Flutter WASM, June, Ear and Invest LiteRT-LM artifacts;
- restrictive security headers and product-scoped CSP connect sources on representative apps.

This validated routing, assembly, cron protection and rollback-unit shape. It was not proof of authenticated product behavior.

## Production web cutover and rollback

The consolidated production build from merge commit `ecb52c8825f43454e6d8908d134cae8377d8379e` deployed as `dpl_CkXiu9gNxPfSDSJsdedshbNq9ire`. Vercel initially staged it because the project uses staged production deployments; `vercel promote` then promoted it successfully.

Post-promotion smoke returned 200 for `/`, `/fr`, all eight product `/app` routes, the Wellness and Invest public sites, the legacy React job/signing/auth-confirm shell routes, and Invest asset links. `/app` still redirected to `https://hr.dutiva.ca/app`; unauthenticated `/api/cron/invest-sweep` returned 401. Runtime artifact sizes matched the preview evidence, including HR `main.dart.wasm` 3,933,272 bytes, Wellness `main.dart.wasm` 4,842,618 bytes, June `june_bg.wasm` 6,367,414 bytes, Ear `ort-wasm-simd-threaded.wasm` 14,264,838 bytes and Invest `litertlm_wasm_internal.wasm` 23,955,905 bytes.

Web rollback was exercised, not merely asserted: previous deployment `dpl_4nNLNMFAh2zHNJ7hJ4z3RGz6Ja1m` was promoted, smoke returned `/` 200 with the old 9,001-byte response, then the consolidated deployment was re-promoted and `/` returned the new 9,003-byte response. HR `/app` stayed 200 and the cron stayed 401 throughout. This verifies the Vercel rollback path. It does not rollback any database migration.

The composite Vercel project remains disconnected from Git. It has exactly one cron definition, `/api/cron/invest-sweep` at `45 7 * * *`; legacy Invest's duplicate cron is disabled. Legacy Invest and Wellness Vercel projects carry only convenience `*.vercel.app` domains.

## Production Supabase synchronization

Before mutation, schema-only dumps were captured for all six products (`public` and `storage` schemas), live edge-function source backups were captured, HR migration history was fetched, and unauthenticated function smoke baselines were recorded. Schema dumps are rollback artifacts for shape, not data backups and not a rehearsed restore.

Migrations applied and functions redeployed product-by-product:

| Product | Migrations applied | Functions after deploy | Unauthenticated smoke |
| --- | ---: | ---: | --- |
| Press | 2 (`0009`–`0010`) | 2 | zero status changes, no 5xx |
| Ops | 2 (`0009`–`0010`) | 2 | zero status changes, no 5xx |
| Sentinel | 3 (`0009`–`0011`) | 3 | zero status changes, no 5xx |
| Invest | 2 (`0040`–`0041`) | 3 | zero status changes, no 5xx |
| Wellness | 3 (`20261207000000`–`20261209000000`) | 8 | zero status changes, no 5xx |
| HR | 14 (`0252`–`0265`) | 39 | zero status changes across the 38 pre-existing functions, no 5xx |

The new HR `advisor-agent-action` function is live; an anonymous empty POST returns controlled `400 {"error":"bad_request"}`. The public job-postings view returns 200; production currently contains zero job-posting rows, so an empty result is expected.

Post-cutover dry runs report `upToDate: true` with no pending migrations for Invest, Wellness, Press, Ops and Sentinel. HR is also up to date when using the deliberate migration-push workdir described below.

### HR ledger reconciliation

HR production had manually applied equivalents of canonical migrations `0252`–`0263` under timestamped 2026 ledger versions, plus two invalid duplicate ledger rows (`0024_reconcile_billing_schema` and `0194b`) with null stored statements. The timestamped duplicate rows were marked reverted with Supabase's repair command; the two invalid rows were first exported to `hr-invalid-ledger-rows.json` in the local evidence directory and then removed through Supabase's management SQL API. No table data was altered by those ledger operations.

The repository still preserves the complete historical duplicate-prefix migration files for archaeological replay. Supabase's remote ledger cannot represent two files with the same numeric version, so `tool/backend_hr_migration_workdir.sh` prepares a non-mutating push workdir that excludes only the already-applied non-ledger duplicates `0024_reconcile_billing_schema.sql` and `0194_dutiva_pr_growth.sql`. That workdir's pre-push dry run listed exactly `0252`–`0265`; all 14 applied successfully, and a post-push dry run reported the remote database up to date.

`tool/backend_deploy.sh` deploys product-scoped functions with server-side bundling, never uses `--prune`, and now passes each product's `supabase/functions/deno.json` import map when present. It still deliberately does not push schema migrations.

## Verification limits and remaining operational risk

- Edge-function smoke was unauthenticated. It proves deploy reachability and controlled auth/bad-request behavior, not authenticated end-to-end product behavior.
- Database schema rollback was not exercised in production. Some migrations include reverse notes, and schema/function artifacts were captured, but data rollback depends on Supabase backup/restore procedures rather than these schema-only dumps.
- Live function deployment is now synchronized to the consolidated source, but no secret values were inspected or copied. Product-scoped secrets remain in Supabase/Vercel environments.
- GitLab pipelines still cannot provide evidence because the available runners fail immediately with `ci_quota_exceeded`; the local gates above are the acceptance evidence.

## Legacy repository retirement position

The six pinned upstream heads still match `backends/sources.json`; the source repositories have zero GitLab tags/releases, no project webhooks and no open issues. HR and Invest side branches are ancestors of pinned `main`. The open license-only MRs in Wellness, Press, Ops and Sentinel add the same license text already present at the platform root; their substance is preserved but the MRs still need explicit close/land decisions.

Invest's non-runtime GitLab schedule `weekly eval:tally` (`4528632`) was reversibly deactivated because this consolidation does not use GitLab runners. No production GitLab schedule was found.

Legacy repositories are **not yet deletion candidates**. HR, Wellness and Invest remain operational frontend source dependencies: `tool/deploy_web.sh` still builds the HR React shell for crawlable/prerendered job postings, signing, demo compatibility and workspace confirmation, plus the Wellness and Invest public React sites. HR job-posting SEO/prerendering is a real product requirement; redirecting those pages to Flutter without a prerendered implementation would not be parity. Press, Ops and Sentinel have no discovered runtime deploy dependency beyond source history, but they also require explicit preservation/retirement confirmation.

No legacy repository was archived or deleted.

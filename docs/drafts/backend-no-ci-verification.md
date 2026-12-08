# No-CI backend verification — 2026-12-08

This round used direct GitLab APIs and local Node execution, not a CI runner.

## Original staged import (e841559296cfc5c6e0b7c8e05d2ced6e03adfc21)

All 923 pinned imported files were reconstructed from MR !147's full raw Git diff (19,701,567 characters). For each file, the exact UTF-8 bytes were reconstructed from the added lines, respecting final-newline markers. SHA-256 of the Git blob header plus bytes matched the independent pinned upstream Git SHA-256 object ID, and the diff's destination SHA-1 ID and mode matched the destination tree. All six products passed: HR 462, Wellness 175, Invest 119, Press 68, Ops 54, Sentinel 45. Total 18,990,707 bytes; no missing, differing or mode-mismatched file. The raw-diff route avoided the bulk per-file connector limit.

A targeted credential-pattern scan covered all these bytes (PEM marker, Supabase secret, GitLab/GitHub token, AWS access ID, Stripe live key, OpenAI-like key, JWT literal). Three matches were investigated against the source: HR googleCalendar.test.ts uses an ABCD synthetic key fixture; googleCalendar.ts strips PEM delimiters; Wellness social-psychology SQL contains hyphenated prose matching the broad key regex. No actual secret was identified by these patterns. This is not a comprehensive entropy, credential-history or private data review. The offline verifier pins the two PEM marker exceptions to exact original blob hashes.

## Local execution

Node 22.16.0, clean environment, no network and no production credentials. The exact five HR/Careers files were retrieved, copied locally and independently compared to the GitLab content SHA-256 before execution:

- scripts/test-advisor-validation.mjs: 4478e62b45a7c6c88873844ed53025e0e7a1474a32b5888caaec0f487bc68544
- scripts/test-candidate-submission-outcome.mjs: 0f5f25f68f4a4df055e64353a62d7b9e466a01e532dd9b13ab76b208a210ac86
- supabase/functions/_shared/agentAuthorization.ts: 928dcde3330648a1409fb7bf38b96b9ab4d714c7b6e412007c9f54f7fbc51659
- supabase/functions/_shared/agentActionPayload.ts: 08611fb752f21e068c4a33b6b5eda19b9898032fadf603a13ee068c7b330d3b7
- supabase/functions/candidate-job-agent/submission-outcome.ts: d41903f57a4a92a9cdec0d2b8856bada609e28bea4ad6d044ed850c825fe28dc

Command: node --experimental-strip-types --test scripts/test-advisor-validation.mjs scripts/test-candidate-submission-outcome.mjs
Result: 123 tests, 123 pass, 0 fail, 0 skipped. These are synthetic server-helper tests; not live DB/RLS proof.

## Dependency correction

A static relative-import scan of the original imported JS/TS files identified missing Invest src/data dependencies. Two commits restored 29 shared domain modules, not the old React shell, under the original backend-relative paths. The modules were selected as direct imports and their transitive dependencies (callTax, charterDraft, confusables); source hashes and paths are now added to the manifest. The expanded 952-file allowlist was subsequently verified in full at 2e5ffe92817ebbeef8521037fc237dbffed0744a: 19,379,144 bytes, 952/952 matching SHA-256 Git blob IDs and destination modes, no extra or missing tracked product files. The additional 29 files had no targeted credential-pattern hits. A follow-up relative-reference scan counted 970 JS/TS import-like references; only the HR env.mjs comment remained unresolved after recognizing .js-to-.ts source resolution. This is static evidence, not a successful Deno bundle or complete runtime dependency proof. The Invest API's Supabase bare type import needs Deno/package resolution review; its legacy cron test's .js import is a TypeScript/Vitest resolution convention. HR's six frontend-alias test files need cross-contract reconciliation with native sources; do not blindly import the legacy React app or discard those tests. The HR env.mjs relative import in a comment is not a dependency.

## Still not proven

No PostgreSQL, Deno, Docker or GitLab network clone is available in the local execution environment; the GitLab connector permits source and merge-request actions but does not expose deployment environment, hooks, schedules, secret administration or archive/delete actions. Database/RLS suites, full Deno checks, live schema ledger, deployment/rollback smoke, and legacy frontend routing retirement remain open. Keep all source repositories and production deployments intact. No CI runner is needed for the completed source comparison or Node tests.

## Manual checks

Use `bash tool/backend_checks_local.sh integrity` and `bash tool/backend_checks_local.sh hr-node` on the migration branch. Each of the five supported SQL modes initializes a fresh private Unix-socket-only Postgres cluster and removes it at exit; the three Deno modes use source-owned tasks in a cleared environment. The script fails when tools are absent. It is a convenience entry point, not evidence that the missing runtime suites ran. Full HR SQL/edge, Invest and Wellness edge dependency resolution and host verification remain separate. GitLab CI is optional for this cutover; equivalent direct test evidence is required instead.

## Additional independent checks

The expanded manifest was independently checked against all six upstream pinned trees and the destination raw diff and modes at 2e5ffe92817ebbeef8521037fc237dbffed0744a: 952/952 blobs, 19,379,144 bytes, no extra or missing product files, no source manifest discrepancy. The targeted scan for PEM, Supabase, GitHub/GitLab, AWS, Stripe and JWT markers found only the Google Calendar parser/fixture and Stripe synthetic test values; the latter have obvious test sequences, not actual credentials. This is targeted screening, not a comprehensive secret scan. The local Node test run was repeated with the five SHA-256-verified files: 123 passed, zero failures/skips. A dedicated `hr-proposal-sql` local mode now runs the standalone synthetic HR proposal SQL suite on a fresh socket-only cluster. The separate Careers reservation SQL suite still requires a fully migrated disposable HR baseline. This mode has not been executed here because PostgreSQL is absent.

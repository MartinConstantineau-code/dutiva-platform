# No-CI backend verification — 2026-12-08

<!-- evidence-metadata
date: 2026-12-15
environment: local
result: passed
products: hr, careers, invest, wellness, press, ops, sentinel, library
-->

2026-12-15 verifier correction: the pinned-blob check proves the immutable import at `9374cab5263917857af683e1122b9f9c7a6ee495`. Comparing those one-time import pins with the living post-cutover backend source produced expected drift (modified remediations and added migrations/functions/tests), not evidence of import corruption. Current backend correctness is verified by the product SQL/Deno/runtime gates.

## Current local evidence at `7a28b4689387aed5855f5ae1fbadc987f2232344`

This supersedes the older “not proven” notes below for the gates listed here. All commands were run locally on the consolidation branch with Node v22.23.5, npm 10.9.9, Deno 2.9.8, PostgreSQL 17.12, Rust 1.100.0, gitleaks 8.30.1 and OSV Scanner 2.7.1; no GitLab CI runner was used. Raw redacted logs are in the session's `/home/ubuntu/backend-gate-logs/` evidence directory.

Commits after `7a28b46` merged target `main` (only merged MR !149 documentation) and added verification/deployment documentation; they did not change the backend test inputs. As a final post-documentation check at `9374cab5263917857af683e1122b9f9c7a6ee495`, `integrity` again reported 952/952 pinned blobs verified with zero failures and `hr-node` again reported 123/123 passed. The full suite table remains the controlling evidence for the unchanged inputs.

| Gate | Command | Verified result |
| --- | --- | --- |
| Pinned import integrity | `bash tool/backend_checks_local.sh integrity` | 952/952 pinned blobs verified; 0 failures |
| HR/Careers Node contracts | `bash tool/backend_checks_local.sh hr-node` | 123/123 tests passed |
| HR Vitest edge contracts | `bash tool/backend_checks_local.sh hr-vitest` | 48/48 files, 586/586 tests passed |
| HR Deno entrypoints | `bash tool/backend_checks_local.sh hr-deno` | 39/39 edge entrypoints typechecked; `_shared/cloudOff_test.ts` 4/4 passed |
| HR full SQL replay | `bash tool/backend_checks_local.sh hr-candidate-sql` | all migrations replayed on a disposable socket-only cluster; candidate reservation test passed |
| HR advisor SQL | `bash tool/backend_checks_local.sh hr-proposal-sql` | passed |
| HR attachment scanner | `bash tool/backend_checks_local.sh hr-scanner` | harness ALL PASS |
| Invest SQL/RLS | `bash tool/backend_checks_local.sh invest-sql` | passed; 215 RLS enumeration checks, 0 failed |
| Invest Deno | `bash tool/backend_checks_local.sh invest-deno` | 231/231 tests passed; 3/3 entrypoints typechecked with the upstream lockfile |
| Wellness SQL | `bash tool/backend_checks_local.sh wellness-sql` | passed, including memory-consent and voice-permit concurrency tests |
| Wellness Deno | `bash tool/backend_checks_local.sh wellness-deno` | 20/20 tests (35/35 steps) passed; 8/8 entrypoints typechecked with the upstream lockfile |
| Ops SQL | `bash tool/backend_checks_local.sh ops-sql` | passed |
| Ops Deno | `bash tool/backend_checks_local.sh ops-deno` | 42/42 tests (65/65 steps) passed; source-defined checks completed |
| Press SQL | `bash tool/backend_checks_local.sh press-sql` | passed |
| Press Deno/newsroom | `bash tool/backend_checks_local.sh press-deno` | 20/20 tests passed, including newsroom/API checks |
| Sentinel SQL | `bash tool/backend_checks_local.sh sentinel-sql` | passed |
| Sentinel Deno | `bash tool/backend_checks_local.sh sentinel-deno` | 40/40 tests (4/4 steps) passed; source-defined checks completed |
| Rust compile | `cargo check --workspace --exclude dutiva-jxl` | passed; `dutiva-jxl` remains excluded only because the documented external `third_party/libjxl` fetch has not been run |
| Pocket voice compile | `(cd tool/pocket_voice && cargo check)` | passed |
| Careers native compatibility | `cargo test -p dutiva-core --features careers,store a_candidate_applies_offline_and_the_sync_sends_it_once` | passed; native posting lookup accepts both ids and public slugs |

The two intentional pinned-source patches are documented in `backends/source-blobs.json`: the HR migration ledger repair and the Wellness voice-test dependency correction. They are test/schema correctness fixes, not runtime boundary changes. Invest and Wellness Deno dependency versions now use the upstream lockfiles copied to `tool/backend-deno-invest.lock` and `tool/backend-deno-wellness.lock`; the shared import map resolves `@supabase/supabase-js` to the pinned JSR package.

Security/dependency verification at the same revision:

- `gitleaks dir` reports no leaks after exact fingerprint allowlisting of 26 reviewed fixtures/examples/content hashes in `.gitleaksignore`; no real credential was found.
- OSV dependency scanning no longer reports the remediated `cookie`, `url`, `serde_json` or `sqlcipher-src` versions. Remaining Rust advisories are unmaintained transitive-package notices only (`basic-toml`, `paste`, `chrono`, `humantime`), not known exploitable vulnerabilities in the pinned versions.
- License scanning found no copyleft-only runtime dependency requiring action. Scanner `UNKNOWN` results are Dart/SDK or first-party packages without machine-readable license metadata; manually reviewed nonstandard Rust license files are permissive (`allo-isolate` Apache-2.0, `model2vec-rs` MIT, `ptts` MIT/Apache-2.0).

## Historical first-round evidence (before the later local gates)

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

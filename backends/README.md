# Product backends — consolidation staging

Founder direction, 2026-12-08: consolidate backend source and the native clients in dutiva-platform. The target is one canonical source repository, not one database or runtime security boundary.

## Layout

| Directory | Ownership |
| --- | --- |
| `wellness/` | Wellness Supabase schema, edge functions, tests and relevant tooling |
| `invest/` | Invest/Novera Supabase schema, functions, tests and scheduled sweep |
| `hr/` | HR and Careers existing shared backend, including attachment scanning |
| `press/` | Press backend and public newsroom handler |
| `ops/` | Ops backend |
| `sentinel/` | Sentinel backend |
| Library | Device-local by current ADR; no new backend is created |

Each product keeps its original `supabase/migrations`, `functions`, `tests`, configuration and relative imports. Migration numbers and order are preserved per project. Do not combine migration ledgers, service roles, databases, secrets, authorization policies or model budgets. HR/Careers retains its recorded exception.

## Source transfer

[sources.json](sources.json) pins the six product repository commits and the exact Supabase inventory. All six pinned Supabase trees and the selected ancillary allowlist have been transferred: 887 Supabase files and 65 supporting files (including 29 required Invest shared domain modules). GitLab tree comparison found no missing, unexpected or mode-mismatched files in the allowlist. Full pinned byte/mode parity has been independently verified for 952 files via GitLab's raw diff and upstream SHA-256 blob IDs; runtime tests and cutover gates remain open. See the [no-CI verification record](../docs/drafts/backend-no-ci-verification.md). The script reads tracked Git objects only, checks the pins, path boundaries, expected file counts, conflicting destinations and executable bits, and never overwrites a file or deploys. Use existing trusted local clones of the named source repositories under a single directory (wellness, invest, hr, pr, ops, cyber-security).

```sh
python3 tool/import_backends.py --source-root ../backend-checkouts
python3 tool/import_backends.py --source-root ../backend-checkouts --apply
python3 tool/import_backends.py --source-root ../backend-checkouts --verify
```

The first command is a dry-run. Inspect the staged tree, perform secret scanning and all dependency/test checks, then commit the verified changes. Keep upstream repos frozen for the cutover, compare current heads with these pins, and reconcile any later commits. Do not archive or delete source repositories until runtime deployment and rollback have been proven.

## Scope and gates

- The public platform target must not receive private-only legacy Dutiva Web contents, credentials or member data. Its current visibility and proprietary license are separate issues for the founder.
- Migrate only the selected backend code, source-owned migrations, configuration, tests, and needed deployment/runtime/tooling dependencies. Do not copy the legacy React frontends, generated builds, node_modules, database exports, training artifacts or redundant branches. The allowlist is a starting inventory; verify relative imports, required scripts, CI and public content separately.
- Check each product's database tests on an isolated disposable environment and Deno typecheck/lint/test. Preserve historical migration ordering and already-applied migration identities. Do not run production migrations, change cron schedules or deploy functions merely because files moved.
- Reconcile the product's environment templates, deployment manifests, test dependencies, knowledge/eval tooling and any legacy public routes still needed by `tool/deploy_web.sh`. Never copy live secrets. Transfer the Invest sweep and Press newsroom routing only after host routing and authentication are tested.
- Rewire CI and deployment from these directories, validate source parity and rollback per product, and obtain review before switching the production source of truth. Library has no new server and the contributions fork remains a development workflow.
- No changes to database content, credentials, inference activation, legal/privacy gates, or product boundaries are authorized by the source consolidation.

This is a staged migration, not a release or evidence that the imported backend suites pass.

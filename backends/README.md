# Product backends

## Layout

| Directory | Ownership |
| --- | --- |
| `wellness/` | Wellness Supabase schema, edge functions, tests and relevant tooling |
| `invest/` | Invest/Novera Supabase schema, functions, tests and scheduled sweep |
| `hr/` | HR and Careers existing shared backend, including attachment scanning |
| `press/` | Press backend and public newsroom handler |
| `ops/` | Ops backend |
| `sentinel/` | Sentinel backend |
| `library/` | Local Supabase reference schema/functions and portable PostgreSQL endpoint source; no hosted project, bucket or deployment yet |

Compatibility backends keep their original `supabase/migrations`, `functions`, `tests`, configuration and relative imports. The [backend target](../docs/architecture/backend/architecture.md) governs new capability adapters; the [Library pilot](../docs/plans/library-pilot.md) governs the portable endpoint. Migration numbers and order are preserved per project. Do not combine migration ledgers, service roles, databases, secrets, authorization policies or model budgets. HR/Careers retains its recorded exception.

## Source transfer and current truth

[sources.json](sources.json) pins the six product repository commits and the exact Supabase inventory used for the import. All six pinned Supabase trees and the selected ancillary allowlist were transferred: 887 Supabase files and 65 supporting files (including 29 required Invest shared domain modules). Full pinned byte/mode parity is recorded for 952 files; the live production web/backend cutover, edge-function synchronization, migration-ledger reconciliation and rollback evidence are recorded in [backend-cutover-verification.md](../docs/validation/backend-cutover-verification.md).

`backends/` is now the deployed backend source of truth. Legacy repositories remain historical backend evidence and, for HR/Wellness/Invest, still supply their public React site or fact-sheet inputs to `tool/deploy_web.sh`; they are not where backend fixes are made. Do not archive or delete source repositories until those remaining frontend/content dependencies and preservation decisions are explicitly resolved.

The importer remains useful for audit/re-verification of the original transfer, not for ordinary backend development. `tool/verify_backend_blobs.py` likewise verifies the immutable transferred tree at its recorded verification revision (`9374cab5263917857af683e1122b9f9c7a6ee495`); it is not a freeze on the living backend source. Post-cutover changes intentionally add or modify backend files and are verified by the product SQL/Deno/runtime gates, not by continued byte parity with the import. The importer reads tracked Git objects only, checks the pins, path boundaries, expected file counts, conflicting destinations and executable bits, and never overwrites a file or deploys:

```sh
python3 tool/import_backends.py --source-root ../backend-checkouts --verify
```

## Scope and gates

- Never copy live secrets, generated builds, node_modules, database exports, training artifacts or member data into this repository.
- Check each changed product independently with `tool/gates_backend.sh <product> static`, `deno`, `vitest` where that product has a suite and, on an isolated disposable PostgreSQL service, `sql`. Preserve historical migration ordering and already-applied migration identities. Do not run production migrations, change cron schedules or deploy functions merely because source moved or merged. CI delegates its per-product backend matrix jobs to the same script and uses per-matrix change rules so a product-local backend edit runs that product's jobs; shared validation inputs run the affected matrix.
- Keep the product's environment templates, deployment manifests, test dependencies, knowledge/eval tooling and legacy public routes required by `tool/deploy_web.sh` accurate. The Invest sweep and Press newsroom routing are already cut over; changes still require host routing and authentication smoke.
- Library has no Supabase project, deployed edge function or object bucket; `library/` is local disposable-database and loopback-object preparation only. Its existing compatibility end-to-end drill is `tool/backend_checks_local.sh library-supabase` (`supabase start` plus a pinned VersityGW S3-compatible container), covering ciphertext upload/sync/export and product-row/object erasure but not production/provider evidence. [Library's backend README](library/README.md) records compatibility deployment actions without authorizing them. [Portable conformance](../docs/architecture/backend/library-sync-conformance.md) records additional disposable evidence; neither route authorizes production provisioning. The contributions fork remains a development workflow.
- No change to database content, credentials, inference activation, legal/privacy gates, or product boundaries is authorized merely by editing backend source.

This is the post-cutover operating tree. Migration or function changes still require their own validation, deployment and post-deploy smoke; import parity alone is never proof of production behavior.

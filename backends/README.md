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

`backends/` is the deployed backend source of truth. `dutiva-platform` is the only maintained repository. Retired repositories are not backend, frontend or documentation inputs. The remaining web cutover gap is tracked in the [roadmap](../docs/wiki/Roadmap.md#known-gaps).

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

## Supabase compatibility-backend conventions

These conventions apply to existing Supabase compatibility work under `backends/`, not to the backend-neutral target or new provider provisioning. Read [current backend behavior](../docs/wiki/Backend.md), [synchronization](../docs/wiki/Sync.md), the product backend and [AGENTS.md](../AGENTS.md) first. Product-specific contracts and controlling ADRs take precedence over generic conventions. Existing hosted projects use Postgres row-level security, GoTrue and Deno functions; Library remains a local reference, with no hosted project. The core's requests are the compatibility contract.

### Region, projects, environments

- Region `ca-central-1` for the existing hosted compatibility projects. Data about Canadians stays in Canada; any exception or external processor must follow ADR-0046 and ADR-0047, not this setup note.
- Preserve the existing project/authorization boundaries documented in the backend wiki; never query, replicate or key across projects or extend the HR/Careers exception.
- Work against the local stack (`supabase start`) and a scratch branch.
  Nothing is applied to the live project from a session unless the founder
  explicitly authorizes that exact operational action: ordinarily a migration
  ends in a merge request, and the founder applies it.

### Migrations

- Timestamped SQL in `supabase/migrations/`, forward-only, idempotent
  where Postgres allows (`if not exists`, `create or replace`). A change
  to a live table is a new migration, never an edit of an old one.
- Every table has RLS enabled in the migration that creates it, with
  policies in the same migration. No table is reachable by `anon` unless
  the migration says why.
- Money and quantities are `numeric`, never `float` or `real`. The core
  selects them with `::text`; keep column names stable or the core's
  selects break.
- Names the core already sends (tables, columns, functions, error codes)
  are frozen. Find them by grepping the core
  (`core/dutiva-core/src/<domain>*.rs` for `/rest/v1/`, `/functions/v1/`,
  `/rpc/`, `/storage/v1/`) and the app's fake
  (`apps/<app>/test/fake_core.dart`) for refusal codes. A rename needs a
  core change in the same release.

### Row-level security

- Scope by `auth.uid()`: a person's own rows by `user_id`; an
  organization's rows through a membership table with role and, where
  the product has them, scopes and expiry.
- Write a test that enumerates what `anon`, a signed-in stranger, each
  role, an out-of-scope member and an expired grant can read and write,
  table by table (pgTAP or SQL run in CI). It is the evidence RLS holds.
- Verdict columns (statuses, scores, balances, findings, evaluations)
  are written only by edge functions with the service role, never by a
  client policy.
- Run `supabase db lint` and the security and performance advisors; fix
  every error-level item.

### Edge functions

- Deno, TypeScript, latest stable `supabase-js`. One function per
  product area with an `action` field, as the core already calls them.
- Verify the caller's JWT, then act with the least privilege needed.
- Refusals are JSON `{ ok: false, error: "<stable_code>" }` with the
  right status (400, 401, 403, 404, 409, 429). Codes are snake_case,
  stable and listed in the function's README; the app turns each into a
  sentence. `rate_limited` and `*_write_failed` mean "try later".
- Writes the core may resend carry an `opId`; apply each once (a unique
  constraint, not a read-then-write).
- Model calls go through the product's server-side AI gateway and its
  provider chain, with spend caps and per-route cost telemetry. Provider
  keys live only in function secrets. For products with a crisis path, follow its ADR and tested fixed-response rules; never bypass a crisis guard. Existing provider chains do not authorize hosted inference activation (ADR-0047).
- Push sends a wake with fixed text, never record content.

### Auth

- Email one-time codes. `redirect_to` lands on the product's app,
  `https://<product>.dutiva.ca/app` (ADR-0043); every app address must be
  on the project's redirect allow-list, which is a founder action.
- Self-serve sign-up unless an accepted ADR says otherwise. Consult the current product's account rules, including Invest's invite-only sign-in and Wellness's server-enforced cloud AI invitation boundary (ADR-0049). These are distinct from approval to activate cloud AI.
- The email templates are bilingual and carry no emoji.

### Every person can leave

Preserve each product's export and erasure contract, with tests for the relevant product and account/organization scope. This is a requirement, not evidence that every export or erasure path is complete. Follow the product rules and [privacy decision](../docs/adr/0046-identity-privacy-security.md); distinguish independent copies, organization retention and pending versus confirmed remote deletion.

### Done means

Migrations and functions in a merge request; the narrowest relevant
`tool/gates_backend.sh <product>` modes pass; the RLS enumeration test and
function tests pass; the core's tests that name this product still pass
against the local stack where the platform's testing page says how; a
README section lists every function action, its body, its answer and its
refusal codes; and the founder actions are listed with exact commands.

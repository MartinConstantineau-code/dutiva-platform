# Validation 0260 — self-hosted Supabase compatibility scaffold and portable sweep endpoints

<!-- evidence-metadata
date: 2026-12-28
environment: disposable
result: passed
products: invest, wellness, press, ops, sentinel, library, hr
-->

Date: 2026-12-28
Status: implemented; static, SQL and tooling evidence passing — **no product is deletion-ready**

## Scope

The founder intends to delete every hosted Supabase project except HR. This
record covers the compatibility scaffold built so that deletion could one day
happen without losing product behavior: `backends/compat/` (vendored upstream
runtime, operator scripts), the deterministic per-product render/init tooling
in `tool/backend_compat*.py`, the machine-checkable decommission matrix at
`docs/backend/supabase-decommission-matrix.json`, the runbook at
`docs/backend/supabase-decommission-runbook.md`, and the portable sweep/cron
endpoint migrations for invest (`0075_invest_portable_sweep.sql`), wellness
(`20261227000000_portable_cron_endpoints.sql`) and library
(`20261227010000_compat_internal_sweep_endpoint.sql`).

## Evidence

### Disposable-database SQL evidence (all passing, 2026-12-28)

- **Invest:** `node backends/invest/scripts/test-rls.mjs` — full migration
  chain 0001–0075 applies to a throwaway PostgreSQL 18 cluster; the RLS
  enumeration, concurrency suites and step 11
  `invest_portable_sweep_test.sql` pass; `test:rls passed`, exit 0.
  Endpoint-admission assertions green: vault HTTPS endpoint wins;
  settings-derived `http://api-gw:8000/functions/v1/invest-bot` admitted only
  with `app.settings.allow_internal_edge_http`; arbitrary plaintext hosts
  (including 169.254.169.254 shapes) refused even then; query strings,
  whitespace secrets and short secrets refused; refusals record no request in
  the recording `net.http_post` shim; dispatch body is `{"action":"run-all"}`
  with the `x-invest-sweep` header and bounded timeout.
- **Wellness:** `node backends/wellness/scripts/test-db.mjs` — full chain
  including `20261227000000_portable_cron_endpoints.sql` applies; every
  `.test.sql` passes including `portable_cron_endpoints.test.sql`;
  erasure/consent/voice-permit/sync concurrency pass; `test:db passed`,
  exit 0. The admission test proves the legacy hosted HTTPS fallback is
  preserved exactly when no vault secret or base setting exists, and the
  internal gateway derivation is admitted only under the same strict rule.
  The wellness test shim records would-be `net.http_post` requests into
  `public.compat_net_http_requests`; it never opens network connections.
- **Library:** `PGHOST=127.0.0.1 PGPORT=55432 bash tool/gates_backend.sh library sql`
  against a scratch PostgreSQL 18 cluster — `library backend sql gate passed`,
  exit 0, including the extended `library_sweep_schedule_test.sql` (14
  endpoint-admission assertions; exact path `/functions/v1/library-sweep`
  mandatory; 5s timeout; minimum secret length enforced).

One harness note: invest and wellness node runners each spin a throwaway
cluster on the same default port; running them concurrently loses a port race.
Run them sequentially. This is harness ergonomics, not product behavior.

### Static and tooling evidence (all passing, 2026-12-28)

- `py -3 tool/backend_compat_test.py` — 19 tests pass: inventory truth
  (verify_jwt per function from `config.toml`, env refs, private schemas,
  internal-table runtime bindings), render contents and exact policy,
  invest `src` mount (`backends/invest/src` → `/home/src`, required by the 48
  function files importing `../../../src/data/*`), init-env HS256 key minting,
  storage import path versioning, runtime-binding SQL idempotence, ledger
  seeding, matrix coverage/determinism/currency, cron `values`-list job
  detection, byte-for-byte render determinism and LF-only fallback import map.
- `py -3 tool/ci_static_contracts_test.py` — the backend-static-contract wiring
  tests pass; `backend_compat_test.py` is now wired into `tool/gates.sh` and
  the CI `backend-static-contracts` job, so matrix or render drift is a merge
  gate. (Unrelated tests in that file error on this Windows host with cp1252
  decoding failures — pre-existing environment limitations, green on Linux CI.)
- `py -3 tool/backend_compat.py check` — exit 0, zero problems: inventory
  shape valid, all six non-HR rendered trees current byte-for-byte (compose,
  function policy, import map, magic-link template, scripts, vendored upstream
  files), committed matrix current.

### Defects found and fixed during this validation

- Rendered compose artifacts were stale: invest's function source mount
  pointed at nonexistent `packages/dutiva_invest_core` instead of
  `backends/invest/src`, and the manifests predated the portable migrations.
  `check` now recomputes every deterministic rendered file byte-for-byte and
  fails on drift (`stale_rendered_file`/`stale_rendered_inventory`).
- `deno.jsonc` fallback import map was written with CRLF on Windows;
  `newline="\n"` fixed and pinned by test.
- `PRODUCT_BRAND` French names were double-encoded mojibake
  (`Mieux-Ãªtre`, `OpÃ©rations`, `BibliothÃ¨que`) and would have shipped in
  magic-link email subjects; corrected to `Mieux-être`, `Opérations`,
  `Bibliothèque`.
- Cron inventory missed jobs scheduled through `values` lists
  (press `press-desk-feeds`/`press-desk-daily`, sentinel `sentinel-bot-daily`);
  scanner extended and pinned by test.
- Upstream fidelity confirmed: `upstream/db/init/data.sql` is empty exactly as
  upstream `supabase/docker` ships it; the `98-data.sh` mount is upstream's
  own no-op. Vendored db init files compare equal to upstream.

## What this evidence does not prove (open blockers)

- **No Docker on the authoring machine**: no rendered runtime has ever been
  brought up; `smoke.py` has never run against a live stack
  (`production_runtime_evidence_missing`).
- No live hosted export or scratch restore rehearsal has run
  (`live_export_restore_unproven`); export/restore scripts are static-contract
  tested only.
- Edge-secret transfer, SMTP/auth redirects, storage object bytes, cron vault
  configuration, client redeploys: all unproven, per-product blockers in the
  matrix. Invest additionally requires retiring the Vercel cron
  `deploy/api/cron/invest-sweep.js`; wellness requires realtime socket smoke
  and push/AI keys; press/ops/sentinel require organization workflow smoke.
- HR remains `theoretical-path-only-do-not-delete`: legacy residue audit and
  hardcoded-cron-URL portability are unstarted prerequisites.
- The ci_static_contracts suite's non-compat tests were not green on this
  host (Windows cp1252); only the compat-wiring tests were verified here.

**Deletion readiness: false for every product.** The matrix is the truth;
this record is evidence about the scaffold, not permission to delete.

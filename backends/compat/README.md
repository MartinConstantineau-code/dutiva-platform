# Dutiva self-hosted Supabase compatibility runtime

**Status:** scaffolded and statically validated; **no product is deletion-ready**.
This tree exists so that hosted Supabase projects can one day be deleted without
losing product behavior. It is evidence infrastructure, not a production runtime
claim. The binding readiness verdicts live in
[`docs/operations/supabase-decommission-matrix.json`](../../docs/operations/supabase-decommission-matrix.json),
and the operator procedure lives in
[`docs/operations/supabase-decommission-runbook.md`](../../docs/operations/supabase-decommission-runbook.md).
Read both before starting anything here.

## What this is

For each non-HR product (`invest`, `wellness`, `press`, `ops`, `sentinel`,
`library`) the tooling in `tool/backend_compat*.py` renders a deterministic,
product-specific Docker Compose runtime that reproduces the hosted Supabase
control plane the product backends were written against:

- **PostgreSQL 17** (`supabase/postgres:17.6.1.136`) with `pg_cron`, `pg_net`,
  `pgcrypto`, `vector` and the upstream `auth`/`storage`/`realtime` scaffolding
  roles, plus a `dutiva_compat` migration ledger that records content hashes —
  a hash mismatch is a hard failure, because migration history is evidence.
- **GoTrue** (`supabase/gotrue:v2.200.0`) for `/auth/v1/*`.
- **PostgREST** (in the `supabase/postgres` image distribution, exposed as the
  `rest` service) for `/rest/v1/*`.
- **Realtime** (`supabase/realtime:v2.190.20`) for `/realtime/v1/*`.
- **Storage** (`supabase/storage-api:v1.112.8`) with the file backend and
  imgproxy, for `/storage/v1/*`.
- **Edge runtime** (`supabase/edge-runtime:v1.82.0`) with a Dutiva main router
  that dispatches exactly the product's deployable functions, applies each
  function's own `verify_jwt` policy from `config.toml` (not one process-wide
  switch), and never exposes the gateway-minted internal key to user code.
- **Kong 3.9** as the API gateway on `/auth/v1`, `/rest/v1`, `/realtime/v1`,
  `/storage/v1`, `/functions/v1`, vendored from upstream `supabase/docker`.
- A product migration runner plus `configure_runtime.sh`, which seeds the
  vault secrets and database settings the portable sweep/cron migrations use.

HR is deliberately **not** rendered: its hosted project carries the legacy
monorepo residue and its path is theoretical-only. See the runbook.

## Layout

- `upstream/` — vendored upstream `supabase/docker` material: Kong declarative
  config and entrypoint, the edge-runtime main/events/metrics/logging router,
  the database init roles/scripts, and `compat.sql` with Dutiva additions
  (pg_cron/pg_net/vector extensions, `app.settings.edge_function_base` and
  `app.settings.allow_internal_edge_http` presets). `upstream/db/init/data.sql`
  is an empty file exactly as upstream ships it; the `98-data.sh` init hook is
  upstream's own no-op placeholder.
- `scripts/` — operator/runtime scripts copied verbatim into every render:
  `migrate.sh`, `configure_runtime.sh`, `smoke.py`, `export_hosted.sh`,
  `export_runtime_bindings.py`, `export_storage.py`, `import_storage.py`,
  `seed_compat_ledger.py`, `restore_bootstrap.sh`, `realtime-entrypoint.sh`.
- `rendered/` — **generated, gitignored**. Regenerate with the CLI below.
  After `init-env` it contains deployment secrets; never commit it.
- `policy/` — reserved for future per-deployment policy overrides.

## Commands

Run from the repository root. Python is `py -3` on Windows, `python3` on
Linux/macOS.

```sh
# Machine-readable dependency inventory for every product (or one).
py -3 tool/backend_compat.py inventory [--product invest]

# The decommission matrix: deterministic, committed at
# docs/operations/supabase-decommission-matrix.json. `check` fails when it drifts.
py -3 tool/backend_compat.py matrix --write

# Render one or all non-HR runtimes into backends/compat/rendered/.
py -3 tool/backend_compat.py render [product]

# Mint deployment-local secrets (HS256 anon/service JWTs, database password,
# storage S3 keys, sweep secrets). Refuses non-HTTPS public URLs except
# loopback; atomically writes .env and functions.env mode 0600; never overwrites a
# configured file without --force. Force rotates API/application secrets but
# preserves POSTGRES_PASSWORD because rotating existing database role passwords
# is a separate live-SQL operation.
py -3 tool/backend_compat.py init-env backends/compat/rendered/<product> \
  --public-url https://<host> [--site-url https://<app>]

# Static validation: inventory shape, rendered-artifact staleness byte-for-byte,
# matrix currency. Exit 1 on any error.
py -3 tool/backend_compat.py check
```

`render` is deterministic and validated byte-for-byte in
`tool/backend_compat_test.py` (24 tests, wired into `tool/gates.sh` and the CI
`backend-static-contracts` job). Editing any product migration, function
config, upstream vendored file or script makes the committed matrix and/or
previously rendered trees stale; re-run `matrix --write` and `render`, and
review the diff.

## Security model

- Scheduler/sweep endpoints resolve in this order: vault secret URL wins;
  otherwise the database-wide `app.settings.edge_function_base` plus the
  function path; otherwise the exact legacy hosted fallback (wellness only).
- Plaintext HTTP is admitted **only** for the exact internal gateway derivation
  (`http://api-gw:8000/functions/v1/...`) and only when
  `app.settings.allow_internal_edge_http` is on. Arbitrary plaintext hosts,
  query strings, whitespace-padded secrets and short secrets are refused with
  no request emitted. This admission matrix is pinned by SQL tests
  (`backends/*/supabase/tests/*portable*` / `library_sweep_schedule_test.sql`).
- The cron-shared secrets are minted per deployment by `init-env` and travel
  only through the migration container environment; scripts never print them.
- `.env`/`functions.env` are mode 0600 and the whole `rendered/` tree is
  gitignored.
- Hosted preservation exports product-owned database role attributes and
  memberships so restored access-control entries can resolve. Role passwords
  are never exported; a role marked login needs a separate deliberate local
  credential decision.

## Evidence boundaries

Everything here is static and disposable-database evidence. The following are
**proven nowhere yet** and block deletion (see the matrix blockers):

- Docker bring-up of any rendered runtime (`smoke.py` against a live stack) —
  Docker is unavailable on the machine this scaffold was built on.
- Live hosted export (`export_hosted.sh`) and scratch restore rehearsal
  (`restore_bootstrap.sh`) with real data.
- Edge-secret transfer, SMTP/auth redirect behavior, storage object migration,
  cron vault configuration against a running stack.
- Client redeploys pointing at the compatibility endpoint.

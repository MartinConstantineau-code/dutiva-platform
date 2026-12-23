# RLS enumeration test

`rls_enumeration.sql` applies the real policies to four callers and
asserts exactly what each can reach:

- **anon** — the public key alone
- **stranger** — a signed-in account with no `invest_access` grant
- **member** — a granted account, reaching only its own rows
- **lapsed** — the same claims after the grant row is deleted

It also asserts the write guards the core relies on: order transitions
only from `draft`/`queued`, charter writes forced to `draft`, verdict
columns a client can never set, the memory vault's invariants, and the
usage RPCs staying service-only.

The same run validates the annual realized-fill export as one exact JSON
array at 0, 1, 500, 1,000 and 2,002 rows; enforces the 100,000/100,001
server ceiling; proves a settlement-RPC-written fill exports the same
execution-time currency while pre-0067 rows expose explicit null rather than
an omitted key; and races a committed concurrent write against an active
100,000-row export so
both internal passes prove they share the calling query's stable snapshot.

`realized_export_postgrest_auth.py` is a loopback-only live transport
check included in `invest-postgrest` in `tool/backend_checks_local.sh`. It
starts disposable PostgreSQL/PostgREST containers, proves a valid bearer
exports one synthetic row with its execution currency, and proves an
expired bearer is refused as `401 JWT expired` before any row is returned.

`apps/invest/test/browser_signed_export.py` extends that transport proof into
the real signed-in release-WASM browser. Run it through
`bash tool/backend_checks_local.sh invest-browser-export`: the command rebuilds
the current release web core/application, signs in through the browser UI with
the synthetic fixture code, and proves the Kiritimati/Pago Pago date-line
boundary in Chromium, Firefox and WebKit. Each click must reach
`invest_realized_fills_export` exactly once through the disposable PostgREST
transport. It uses no Supabase project, production endpoint or member data.

`internal_tier_postgrest.py` uses the same disposable transport model for
ADR-0036's internal tier. It proves an unconfirmed internal-domain bearer
reads and writes nothing internal, a confirmed bearer reads exactly its own
rows, a bearer whose internal `email` claim went stale after a server-side
email change reads nothing, direct call-verdict writes never reach the
database, and demoting an admin to client empties the same bearer's internal
reads at once. It is included in `invest-postgrest` in
`tool/backend_checks_local.sh`.

`row_sync_postgrest.py` also drives real public-core probes in the
Invest-only feature composition. Besides the lost-response row-sync retry,
`invest-export-probe` exports through the authenticated disposable transport
in fresh local vaults and asserts exact internal-tier counts: zero for an
unconfirmed or stale internal-domain identity and exactly one call, score,
theme and idea card for a confirmed owner. The same harness caps PostgREST at
1,000 rows and proves the public core still reads all 1,001 synthetic
watchlist, recurring-contribution, scenario and position rows through keyset
pages, then repeats that proof for 1,001 synthetic check-up, goal, scan-topic
and alert-rule rows. It holds 1,001 synthetic positions whose symbols have
matching market-price rows, proves one unchunked filtered price response is
capped at 1,000 without the target, and proves the public core prices all
1,001 holdings through bounded symbol chunks. It then stages a 1,001-message
Tally conversation, proves the direct ascending transcript response is capped
at 1,000 without the target, and proves the public core's thread reread keeps
every message through keyset pages. It finally stages 1,001 synthetic
accounts, Charter versions and muted news sources, proves each direct first
response is capped at 1,000 without its target (including the Charter draft),
and proves the public core keeps every row through keyset pages. It then
stages 6,001 watched symbols, proves the old direct headline query's 78,168-byte
request line is rejected while a small scoped query succeeds, and proves the
public core posts the scope to the server-side latest-headlines RPC and keeps
exactly the boundary headline at rank 100 while excluding rank 101.

`export_paging_postgrest.py` caps disposable PostgREST at 500 rows and stages
501 synthetic watchlist rows, muted news sources and manual market snapshots.
It proves each direct first response is capped without its ordered target and
then drives the real public-core export in a fresh local vault. The member copy
must contain all 501 rows of each shape: an id-keyed table, a text-keyed table
and a composite-keyed market snapshot table. One text cursor carries encoded punctuation.

Run it with `npm run test:rls`:

- **CI** — the `test:rls` job runs it against a `postgres:18` service.
- **Local** — with `PGHOST`/`PGPORT`/`PGUSER`/`PGPASSWORD` set it uses
  that server; otherwise it needs `initdb`/`pg_ctl` on `PATH` (or set
  `PG_BIN` to the Postgres `bin` directory) and spins up a throwaway
  cluster itself.

`local_shims.sql` makes the migrations apply on plain Postgres: the
`auth` schema and `request.jwt.claims`-backed `auth.uid()`, the
`storage` schema, the `anon`/`authenticated`/`service_role` roles and
Supabase's default privileges. On a real Supabase Postgres (or
`supabase start`) the shims are skipped — the auth schema is already
real.

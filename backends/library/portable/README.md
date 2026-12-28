# Portable Library endpoint

**Status:** implementation slice (2026-12-27). The adapter has live smoke evidence against
disposable PostgreSQL 18 and the repository's test-only SigV4 object double. It is not yet full
`DLS1` conformance evidence, production hardening evidence, provider evidence or client integration.

This directory is the first backend-neutral/member-controlled Library endpoint adapter. It reuses
the reviewed edge routers and PostgreSQL functions while removing the Supabase Auth, PostgREST,
service-role client library, project reference and edge-function path requirements. PostgreSQL
remains the protocol substrate because `DLS1` needs atomic compare-write, revision allocation,
exact-operation receipts, object lifecycle transitions and erasure state.

## Components

- `sql/0000_postgres_compat.sql` — minimal PostgreSQL compatibility shape for the reviewed Library
  migrations. It creates local `anon`, `authenticated` and `service_role` role names plus the small
  `auth` schema/functions the migrations reference. It is not Supabase software and does not contact
  a Supabase service.
- `sql/9999_portable_identity.sql` — portable bearer-token binding. Only lowercase SHA-256 token
  hashes are stored. Token rows belong to the portable deployment's authentication state, not to
  `DLS1` ciphertext state.
- `migrate.sh` — applies the compatibility prelude, the reviewed Library migrations and the portable
  identity schema in one PostgreSQL transaction.
- `functions/postgres_backend.ts` — direct PostgreSQL implementation of the sync, storage and sweep
  backend interfaces. Endpoint logic deliberately calls the same reviewed SQL functions; it does not
  reimplement compare-write, quota, lifecycle, revision or receipt rules in TypeScript.
- `functions/server.ts` — one small HTTP server exposing `/sync`, `/storage`, `/sweep` and
  `/health`.
- `tests/live_test.py` — thin portable-local wrapper around
  `tool/library_sync_conformance.py`. The resulting 24-case report is portable adapter evidence only;
  it is not full `DLS1` conformance or production-shaped provider validation.

## Setup contract

Requirements validated here: PostgreSQL 18 in a disposable container, PostgreSQL client tools, Deno
2.9.9, Docker and Bash. Apply migrations to an empty scratch database:

```bash
backends/library/portable/migrate.sh 'postgres://postgres:<owner-password>@127.0.0.1:5432/postgres'
```

Then create a login password for the local `service_role` compatibility role and provision a member
token hash. Do not paste real secrets into shell history; use a secret manager or an interactive
prompt in operational scripts.

```sql
alter role service_role login password '<generated-database-password>';
select public.library_portable_provision_member(
  '<member uuid>',
  '<lowercase sha256 hex of generated bearer token>',
  null
);
```

The plaintext bearer token is shown once to the operator/member and never stored by the endpoint.
Revocation/expiry are ordinary updates to `library_portable_tokens`; account erasure deletes the
compatibility auth row, which cascades token rows.

Run the server with the reviewed configuration surface:

```bash
LIBRARY_PG_URL='postgres://service_role:<generated-database-password>@127.0.0.1:5432/postgres' \
LIBRARY_PORTABLE_HOST=127.0.0.1 \
LIBRARY_PORTABLE_PORT=43200 \
LIBRARY_S3_ENDPOINT='https://<operator-controlled-s3-endpoint>' \
LIBRARY_S3_BUCKET='<bucket>' \
LIBRARY_S3_REGION='<sigv4-region>' \
LIBRARY_S3_ACCESS_KEY_ID='<key id>' \
LIBRARY_S3_SECRET_ACCESS_KEY='<secret>' \
LIBRARY_S3_ALLOW_CONFIGURED_HTTPS_ENDPOINT=1 \
LIBRARY_SWEEP_SECRET='<generated sweep secret>' \
deno run --config backends/library/portable/deno.json --allow-env --allow-net \
  backends/library/portable/functions/server.ts
```

`LIBRARY_PORTABLE_HOST` defaults to loopback. Expose the service through a reviewed TLS reverse
proxy or private network binding before member use; the adapter does not terminate TLS itself.
`LIBRARY_S3_ALLOW_CONFIGURED_HTTPS_ENDPOINT=1` is explicit operator opt-in for a portable provider
endpoint. Without it the shared hosted validation still accepts only the approved Backblaze B2
Canada East HTTPS endpoint or loopback test doubles. Plain HTTP remains loopback-only.
`LIBRARY_WEB_ORIGINS` may name exact additional browser origins.

## Security boundary

The endpoint is trusted ciphertext infrastructure. It must never receive vault keys, recovery keys,
plaintext library content or plaintext object-store secrets from members. It does receive ciphertext
metadata and can refuse or withhold service; protocol rollback/fork detection remains
client/integration work. The bearer-token table is operational authentication state and is not
exported as library content.

The database role used by the endpoint is powerful because the ported schema uses service-role RPC
and direct ledger read patterns. Deploy it in a dedicated database/cluster, use generated passwords,
restrict network access, keep PostgreSQL backups encrypted, and do not reuse the role for other
products. Do not merge product databases, credentials or authorization boundaries.

## Validation

Local evidence commands:

```bash
python3 tool/library_portable_contract_test.py
(
  cd backends/library/portable
  deno task check
  deno task test
)
python3 backends/library/portable/tests/live_test.py
```

The live smoke currently proves migration application, token authentication,
wrong/expired/revoked-token refusal, unregistered-device refusal, device registration exact retry,
rename/revocation exact retry, post-revocation exact-replay fail-closed boundary,
revoked-device resurrection refusal, upload open exact retry/conflict, signed object PUT, completion exact retry, manifest commit, sync
compare-write exact retry, feed/export evidence, response-loss exact retry, mixed feed paging, decoded-ciphertext byte-budget paging,
concurrent compare-write serialization, recompaction cancellation/exact-retry/generation
download evidence, tombstone object-cleanup preparation/download-capability refusal during
signed-URL drainage, accelerated tombstone-retention preparation/sweep deletion
to exact per-item zero, rate-limited exact retry, invalid canonical-base64 refusal, chunk declaration idempotence/conflict/overflow, missing/partial-object completion
refusal, premature commit refusal, interrupted object PUT retry, batched cleanup-status array
transport, signed download, byte-exact object retrieval, quota-reservation refusal, an authorized
empty lifecycle sweep, signed-URL deletion drainage, account-erasure object deletion/auth-token
cascading, unauthenticated exact erasure retry and post-erasure token refusal. It does not yet prove the full adverse-path conformance matrix,
concurrent upload races, interrupted/partial erasure recovery, clock-skew
matrices, token renewal/rotation or real provider behavior.

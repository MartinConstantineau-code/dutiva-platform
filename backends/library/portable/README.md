# Portable Library endpoint

**Status:** implementation slice (2026-12-29). The adapter passes the full 27-case `DLS1`
conformance corpus under its own authentication and deployment binding — real migration chain, real
pairing/device-credential lifecycle, real HTTP server — against disposable PostgreSQL 18 and the
repository's test-only SigV4 object double, with corpus coverage of every black-box-testable
protocol section 15 bullet and adversarial nonconformance-detection evidence alongside
(validations 0261, 0262, 0263). A conformance pass is a gate for client integration, not production
authorization: it is not yet production hardening evidence, provider evidence or complete product
client integration.

This directory is the first backend-neutral/member-controlled Library endpoint adapter. It reuses
the reviewed edge routers and PostgreSQL functions while removing the Supabase Auth, PostgREST,
service-role client library, project reference and edge-function path requirements. PostgreSQL
remains the protocol substrate because `DLS1` needs atomic compare-write, revision allocation,
exact-operation receipts, object lifecycle transitions and erasure state.

The core now has portable client transport and first high-level pairing primitives
(`core/dutiva-core/src/portable.rs`, `core/dutiva-core/src/shelf.rs`):
endpoint validation, `DLP1` secret generation, pairing/rotation calls, exact interrupted-rotation
recovery, durable exact pairing claims, pairing-bound registration-id seeding and action-shaped
sync/storage HTTP. Pairing preparation and submission are separate so browser clients can make
the exact encrypted claim durable before first network use. The app now has a fresh-device
pairing UI slice: first-run endpoint/pairing input, process-memory secret carrying, automatic
endpoint-access pairing after the vault opens, explicit pre-pairing endpoint correction that
abandons only the unfinished claim in the same open vault, and an explicit Settings finish step
that can route through recovery-code/device-transfer key adoption before key-bound encrypted
registration. Completing portable registration now starts the same serialized
object-before-metadata interactive sync orchestration as the reference hosted profile. The
active portable settings surface exposes manual sync retry plus endpoint device inventory,
rename and revocation through the same endpoint-neutral core operations. A live
two-device probe proves first upload, metadata pull, authenticated chunk download/opening,
reverse metadata sync and revocation loss of endpoint access against this disposable adapter.
The live pairing probe also expires a credential at the endpoint, proves access is cleared,
recovers with a fresh pairing as a replacement device, registers it, explicitly revokes the old
inventory row and syncs again with the item's synced placement preserved.
Metadata writes and upload opens now derive deterministic exact-retry identities/ciphertext
under the library key, and feed application semantically reconciles a row exactly equal to the
dirty local record as already-applied desired state. Core regressions simulate browser vault
retention gaps for metadata envelopes and upload rows; real browser interruption evidence is
still missing. A signed-out vault that already belongs to a portable member can now recover
endpoint access with a fresh pairing: adoption atomically retires only the local registration
identity, pairs a replacement device identity, preserves content/sync state, and leaves the old
server device row for explicit inventory review/revocation. The first-run choice is still
either/or with backup restore; pairing a restored vault is part of the unfinished existing-vault
endpoint migration. It is deliberately not yet integrated key transfer pairing UX, browser
exact-retry sync durability evidence or rollback/fork detection.

## Components

- `sql/0000_postgres_compat.sql` — minimal PostgreSQL compatibility shape for the reviewed Library
  migrations. It creates local `anon`, `authenticated` and `service_role` role names plus the small
  `auth` schema/functions the migrations reference. It is not Supabase software and does not contact
  a Supabase service.
- `sql/9999_portable_identity.sql` — `DLP1` pairing/device-credential binding. Pairing secrets and
  device credentials are generated client/operator-side; only lowercase SHA-256 hashes are stored.
  Credential rows are member/device-bound, expiring, rotatable and revoked with their device row.
- `provision_pairing.py` — operator bootstrap tool. It generates the first pairing secret locally,
  provisions only its hash through PostgreSQL and prints the person-copyable secret once.
- `migrate.sh` — applies the compatibility prelude, the reviewed Library migrations and the portable
  identity schema in one PostgreSQL transaction.
- `functions/postgres_backend.ts` — direct PostgreSQL implementation of the sync, storage and sweep
  backend interfaces. Endpoint logic deliberately calls the same reviewed SQL functions; it does not
  reimplement compare-write, quota, lifecycle, revision or receipt rules in TypeScript.
- `functions/server.ts` — one small HTTP server exposing `/pairing`, `/sync`, `/storage`,
  `/sweep` and `/health`.
- `tests/live_test.py` — thin portable-local wrapper around
  `tool/library_sync_conformance.py`. The resulting 27-case report is portable adapter evidence only;
  it is not full `DLS1` conformance or production-shaped provider validation.

## Setup contract

Requirements validated here: PostgreSQL 18 in a disposable container, PostgreSQL client tools, Deno
2.9.9, Docker and Bash. Apply migrations to an empty scratch database:

```bash
backends/library/portable/migrate.sh 'postgres://postgres:<owner-password>@127.0.0.1:5432/postgres'
```

Then create a login password for the local `service_role` compatibility role and provision the
first bootstrap pairing. Do not paste real secrets into shell history; use a secret manager or an
interactive prompt in operational scripts.

```sql
alter role service_role login password '<generated-database-password>';
```

```bash
LIBRARY_PG_ADMIN_URL='postgres://postgres:<owner-password>@127.0.0.1:5432/postgres' python3 backends/library/portable/provision_pairing.py --member-id '<generated member uuid>'
```

The plaintext `DLP1` pairing secret is shown once to the operator/member and never stored by the
endpoint. The first device claims it by generating its own device credential locally and sending
only that credential's hash. Additional pairings are created by an already paired active device.
Device credentials expire after 180 days and are rotated through `/pairing`; revocation is atomic
with `DLS1` device revocation. If every credential is lost, expired or revoked, the operator
re-issues a fresh bootstrap pairing; that recovers endpoint access only, never the Library key.
Account erasure deletes the compatibility auth row, which cascades pairing, claim and credential rows.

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

`LIBRARY_PORTABLE_HOST` defaults to loopback. Expose member access through a reviewed TLS reverse
proxy before member use; the adapter does not terminate TLS itself. A plaintext private-network
binding is deployment-internal only: it must not be the client-visible endpoint, because bearer
credentials would otherwise cross a network link without transport protection.
`LIBRARY_S3_ALLOW_CONFIGURED_HTTPS_ENDPOINT=1` is explicit operator opt-in for a portable provider
endpoint. Without it the shared hosted validation still accepts only the approved Backblaze B2
Canada East HTTPS endpoint or loopback test doubles. Plain HTTP remains loopback-only.
`LIBRARY_WEB_ORIGINS` may name exact additional browser origins.

## Security boundary

The endpoint is trusted ciphertext infrastructure. It must never receive vault keys, recovery keys,
plaintext library content or plaintext object-store secrets from members. It does receive ciphertext
metadata and can refuse or withhold service; protocol rollback/fork detection remains
client/integration work. Pairing, claim-receipt and device-credential tables are operational authentication state and
are not exported as library content. Wrong-secret claim throttling is currently per-process and
per-remote-address; reverse-proxy deployment, durable distributed throttling and operational
monitoring remain production-hardening work.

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
python3 tool/library_portable_client_probe.py   # transport, pairing/registration and two-device interactive sync
```

The client probe additionally runs the real Rust transport and high-level client against a fresh disposable endpoint:
pairing claim, device registration, narrow device inventory, usage export, credential rotation,
successor use and previous-credential refusal; then two paired vaults synchronize an encrypted
item record and its object bytes, open the original plaintext after authenticated download,
reverse a metadata edit and prove revocation removes the second device's endpoint access. The
interactive probe also closes and reopens the native vault between manifest preparation and
byte upload, and again after receiver registration, proving those persisted operations resume
without pairing, registration or manifest conflict.

The live smoke currently proves migration application, bootstrap pairing claim exact retry after a
dropped committed response, malformed/unknown/expired/consumed pairing refusal, altered claim
conflict, pending-credential registration boundary, member/device credential mismatch refusal,
additional-device pairing creation exact retry/conflict, credential rotation exact retry after a
dropped commit, previous-credential fallback when rotation never reached the endpoint,
wrong/expired/revoked credential refusal, unregistered-device refusal, device registration exact
retry, rename/revocation exact retry, post-revocation credential failure, revoked-device
resurrection refusal, upload open exact retry/conflict, signed object PUT, completion exact retry,
manifest commit, sync compare-write exact retry, feed/export evidence, response-loss exact retry,
mixed feed paging, decoded-ciphertext byte-budget paging, concurrent compare-write serialization,
recompaction cancellation/exact-retry/generation download evidence, tombstone object-cleanup
preparation/download-capability refusal during signed-URL drainage, accelerated tombstone-retention
preparation/sweep deletion to exact per-item zero, rate-limited exact retry, invalid canonical-base64
refusal, chunk declaration idempotence/conflict/overflow, missing/partial-object completion refusal,
premature commit refusal, interrupted object PUT retry, batched cleanup-status array transport,
signed download, byte-exact object retrieval, quota-reservation refusal, an authorized empty
lifecycle sweep, signed-URL deletion drainage, account-erasure object deletion/auth/credential
cascading, unauthenticated exact erasure retry and post-erasure credential refusal. It does not yet
prove the full adverse-path conformance matrix, concurrent upload races, interrupted/partial
erasure recovery, clock-skew matrices, production pairing throttling, database backup/recovery or
real provider behavior.

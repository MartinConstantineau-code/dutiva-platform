# Validation 0052: Library local end-to-end ciphertext sync

<!-- evidence-metadata
date: 2026-12-17
environment: local
result: passed
products: library
-->

Date: 2026-12-17. This record covers ADR-0028 step 4's local end-to-end slice
only. It is not production deployment, B2 behavior, client integration, device
pairing/key transfer, export, erasure or release evidence.

## Implemented boundary

`backends/library/supabase/tests/library_supabase_e2e.py` now proves one
ciphertext library flow against the real local Supabase CLI stack and a real
local S3-compatible object server:

- `supabase start` provides the disposable database, GoTrue Auth, Kong and
  PostgREST services. `supabase db reset` recreates the database and applies
  every Library migration in timestamp order.
- A member is created through GoTrue's admin API and signs in through the real
  password-token endpoint; the flow uses the returned member JWT, not a forged
  database principal.
- Two ciphertext-labelled device identities are registered through
  `library-sync`. Registration is exact-retry by client-generated device id;
  an unregistered device is refused before upload, sync or download work.
- `library-storage` opens a resumable upload, registers the real shelf@2 chunk
  ids and sizes, signs each chunk PUT, verifies landed object sizes, completes
  exact retries and commits the manifest.
- The object server is VersityGW's POSIX-backed S3-compatible server in a
  disposable Docker container/volume, pinned by digest
  (`versity/versitygw@sha256:6c597c8e9f7aa4ea25ebc1c414349949d1b385a08eac84705e1ec2a876bb8158`).
  It validates the presigned SigV4 requests; a one-character signature tamper
  receives 403. It is not Supabase Storage and is not evidence about B2
  behavior.
- The first chunk upload is cut by stopping the object server after signing
  and before landing. The PUT fails, the server is restarted, the same signed
  operation is retried, and completion succeeds only after the object lands.
- The sealed item record is written through `library-sync`, exact-retried and
  read back through the server-revision feed in byte-identical continuous
  canonical base64.
- The second registered device identity reads the feed and receives fresh
  signed GET URLs. Starting with no local plaintext or chunks, it downloads the
  sealed record/chunks and the core's real shelf@2 implementation opens the
  record, manifest and chunks and compares the exact original bytes.

The two edge handlers run from source on the host and connect to the real
local Supabase services. They are not executed inside Supabase's edge-runtime
container: the production-shaped endpoint correctly rejects plaintext HTTP to
a non-loopback object-store address, while the container cannot use the host's
loopback interface. This preserves the fail-closed transport rule instead of
weakening it for Docker. Deployed edge-runtime evidence remains a separate
production prerequisite.

## Device boundary

`20261217040000_library_devices.sql` adds service-only exact device
registration. Device labels are ciphertext; no pairing key, library key or
plaintext label crosses the server. Every storage, sync-write and feed action
now requires an active registered `deviceId` and returns
`device_not_registered` otherwise. This is device inventory/enforcement only.
It does not implement ADR-0028's invitation/check-code key transfer or the
recovery-envelope endpoint.

## Defects corrected while implementing

1. PostgreSQL's `encode(bytea, 'base64')` inserts MIME line breaks every 76
   characters. The original sync migration compared that wrapped form with the
   continuous transport string, so ciphertext longer than 57 bytes was refused;
   feed projection returned the wrapped representation. Reproduced live, both
   are corrected append-only in `20261217030000_library_sync_base64.sql`, with
   SQL regression coverage for long input and continuous feed output.
2. The first version of this slice edited the already-pushed sync migration in
   place. That violated the repository's forward-only migration rule before
   commit; the correction is now a new timestamped migration and the pushed
   migration content is unchanged.
3. Device registration initially used the existing rate-limit function but the
   table's action check did not admit `register_device`. Live evidence
   reproduced the check-constraint failure; the migration now expands the
   constraint and rate-limit action atomically with the endpoint contract.
4. The first local object path used the small Python SigV4 fixture. That
   fixture remains useful for mid-stream partial-object evidence in
   `library-live`, but it was not strong enough proof of an S3-compatible
   server. The authoritative local end-to-end script now uses the real
   VersityGW server described above.

## Regression evidence

Commands run locally on 2026-12-17:

- `bash tool/backend_checks_local.sh library-supabase`: passed
  `SUPABASE LOCAL DB RESET PASSED`, `SUPABASE LOCAL AUTH PASSED`,
  `LIBRARY SUPABASE DEVICE IDENTITIES PASSED`,
  `LIBRARY SUPABASE RESUMABLE UPLOAD PASSED`,
  `LIBRARY SUPABASE SECOND DEVICE DECRYPT PASSED` and
  `LIBRARY SUPABASE END TO END PASSED`.
- `bash tool/backend_checks_local.sh library-sql`: passed all schema, storage
  and sync suites plus migration rollback, quota race and sync race. The sync
  suite now has 66 assertions, including exact device-registration retry,
  label conflict, invalid label shape, revoked-id refusal, account
  preconditions and service-only execution.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check and
  39/39 tests, including device enforcement, exact registration RPC shape,
  canonical ciphertext validation, object-session behavior, sync admission,
  feed failure behavior and stable transport refusals.
- `bash tool/backend_checks_local.sh library-live`: passed
  `LIVE BACKEND POSTGREST PASSED`, `LIBRARY LIVE POSTGREST PASSED`,
  `LIBRARY LIVE EDGE OBJECT PASSED`, `LIBRARY LIVE SYNC PASSED` and
  `LIBRARY LIVE END TO END PASSED` in disposable PostgreSQL/PostgREST with
  real edge handlers. This complementary fixture still proves a mid-stream cut
  cannot leave a partial object behind.
- `cargo clippy -p dutiva-core --features library --example
  library-hosted-e2e-crypto -- -D warnings`: passed.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- No Supabase project, production migration, deployed edge function, B2
  bucket, Canada East object evidence, production CORS or deployment smoke
  exists.
- VersityGW is an S3-compatible local validation server, not Backblaze B2.
  Provider-specific listing, lifecycle, multipart, retention and error behavior
  remain unproven.
- The second device proves registered identity plus ciphertext download and
  shelf@2 decryption. It does not prove the human-checked DLT invitation
  transfer, recovery-code envelope, platform key storage or Flutter client
  sync integration.
- Device registration is not device authentication beyond possession of the
  member JWT and an active opaque device id; per-device credentials/revocation
  semantics remain future design work if required.
- Recently-deleted retention sweeps, orphan object garbage collection,
  recompaction, export/erasure and the metadata-byte allowance decision remain
  open.
- The largest record path remains bounded but not performance-proven.

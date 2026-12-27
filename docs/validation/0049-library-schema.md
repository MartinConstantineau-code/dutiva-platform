# Validation 0049 — Library hosted-storage schema foundation

## Scope and authorization

ADR-0028 step 4 and `docs/devin/archive/backend-library.md` authorize local
preparation of Library's own backend schema. This slice creates only source
and disposable-database evidence. It does **not** create a Supabase project,
apply a production migration, create a Backblaze B2 bucket, deploy a
function, activate sign-in, or connect the Library client to hosted sync.

## Implemented boundary

`backends/library/supabase/migrations/20261217000000_library_schema.sql` creates the
first hosted-storage schema foundation:

- `shelf_accounts`: one self-created row per auth user, with the launch
  allowance fixed at exactly 5,000,000,000 bytes (5 GB, the decimal storage
  unit; binary GiB would silently grant more);
- `shelf_devices`: registered-device rows whose labels are ciphertext, with
  pairing/authentication key material deliberately absent until that protocol
  is implemented;
- `shelf_keys`: one versioned wrapped recovery envelope per
  member, with no recovery code or unwrapped key column;
- `shelf_items` and `shelf_collections`: latest sealed record ciphertext,
  exact operation identities, tombstone lifecycle timestamps, and one shared
  change sequence;
- `shelf_sync_operations`: durable exact-retry receipts independent of the
  latest row, with canonical ciphertext payload hashes and no plaintext;
- `shelf_chunks`: deduplicated ciphertext chunk ledger with canonical
  owner-scoped object keys;
- `shelf_item_chunks`: opaque item-to-chunk references used for
  referential integrity and garbage-collection evidence, with ordering kept
  inside encrypted item manifests;
- `shelf_manifests` and `shelf_manifest_chunks`: resumable `shelf@2` upload
  session rows carrying only opaque chunk ids and sealed sizes;
- `shelf_usage`: server-maintained stored-byte rollup, with chunk admission
  refused once the decimal 5 GB allowance would be exceeded.

The schema deliberately has no plaintext title, file-name, tag, note, search,
thumbnail, library-key or file-key column. It also has no sharing table or
public-link surface. Chunk object keys are `owner/<user id>/chunks/<chunk id>`
because ADR-0029's within-library deduplication makes the older item-scoped
object path impossible; ADR-0028 now records that reconciliation explicitly.

## Row-level security evidence

`backends/library/supabase/tests/library_test.sql` ran in a fresh disposable
PostgreSQL 18 database through `bash tool/backend_checks_local.sh library-sql`.
It passed 95 assertions ending in `LIBRARY PASSED`, including:

- anonymous callers have no shelf table privilege and cannot create an account;
- a member can create only her own fixed-allowance account, not another
  member's;
- a member cannot change or delete her account entitlement directly;
- device and recovery-key-envelope writes are service-only;
- a provisioned account starts with zero usage; owners read their own
  ciphertext metadata and usage;
- a signed-in stranger reads zero rows in every table and cannot alter the
  owner's device row;
- members cannot write item, chunk, sync-receipt or usage ledgers directly, and
  table privileges are narrow rather than inherited broad Supabase defaults;
- invalid object keys, missing or referenced chunk deletion, duplicate chunk identities,
  concurrent open manifests for one item, and non-launch allowances fail;
- a chunk shared by two items is counted once in usage;
- chunk-size corrections and hard deletion update stored bytes without
  counting manifest references twice;
- item and collection records share one server revision sequence, row
  updates receive a fresh database-owned revision, and internal shelf
  functions are not executable by members;
- sync operation identities are unique, applied receipts require a server
  revision and conflict receipts cannot claim one;
- legacy `shelf@1` uploads and chunks outside the 43–262,186-byte sealed
  `shelf@2` size envelope fail, while an empty file may have a zero-chunk manifest;
- stored chunk identity cannot move owners without corrupting usage;
- chunks may fill the 5 GB allowance exactly but one byte past it is refused;
- account erasure cascades rows without recreating usage; only the account
  usage provisioning trigger is security-definer, with an empty fixed search
  path;
- every shelf table has row security enabled, authenticated select is limited
  to shelf ciphertext metadata, only account self-provisioning is insertable,
  and the service role has exact maintenance privileges plus sequence usage;
- no plaintext content or key columns exist in the shelf schema.

## CI/local gates

`library-sql` is now a canonical local backend validation mode. In addition
to the 95-assertion RLS/schema suite, `LIBRARY MIGRATION ROLLBACK PASSED`
proved that a simulated migration-runner failure inside one transaction left
neither `shelf_accounts` nor `shelf_change_seq`, and that the migration could
then reapply cleanly. `LIBRARY QUOTA RACE PASSED` ran five overlapping
last-43-byte write rounds in real PostgreSQL sessions; exactly one writer
committed each round, the loser surfaced `quota_exceeded`, usage ended exactly
at the allowance, and cleanup restored it. The Library migration is covered
by the migration-runner transaction/pipeline contract, and the shared-runner
scratch SQL matrix includes all three checks as merge gates whenever runner
quota is available.

## Corrections made during validation

The first local draft used 5 GiB (5,368,709,120 bytes). That was more than
the founder-approved “5 GB” and silently more generous than the approved
decimal allowance, so the schema and regression evidence were corrected to exactly
5,000,000,000 bytes before commit. The first draft also admitted legacy
`shelf@1` uploads and used a loose chunk/manifest ceiling; the backend brief
requires the current `shelf@2` contract, so upload format and byte limits were
corrected to the specification before commit. Validation also reproduced an
account-erasure failure in which cascading chunk deletion tried to recreate
the usage row after its account key was gone; the trigger was corrected so
deletions never recreate usage, and regression evidence now proves cascade
closure. Plaintext chunk positions were also removed before commit: ordering
and offsets remain inside the encrypted item manifest, while the server keeps
only the reference set needed for referential integrity and garbage
collection. Validation also exposed that Supabase-shaped broad default
privileges would otherwise leave table-level write privilege in place beneath
RLS and deny the service role no explicit sequence/maintenance contract; the
schema now revokes anonymous/member table privileges, grants members only
ciphertext select plus account insertion, grants service exact maintenance
privileges, and regression-proves those catalog grants. `docs/specs/shelf-format.md` was corrected to match ADR-0029's
accepted within-library sharing disclosure rather than the older overbroad
claim that no item/chunk association is visible.

## Boundaries

This is schema/RLS evidence only. It does not implement or prove:

- `library-storage` presigned upload/download sessions;
- B2 Canada East region placement, credentials, lifecycle rules, invoice or
  allowance cost;
- sync application, exact retry endpoint semantics, second-device pairing,
  recovery-envelope cryptographic format definition, export or erasure;
- hosted account registration/sign-in deployment configuration;
- endpoint abuse ceilings/rate limits, or the product decision whether
  encrypted item/collection metadata bytes count toward the same allowance
  (the schema hard cap currently covers ledgered chunk bytes);
- operation-receipt retention/purge policy, tombstone retention execution, or
  object deletion/lifecycle execution;
- real S3/B2 interaction, client integration, browser/device behavior, or
  production migration readiness.

Those remain open release blockers. The database hard cap covers ledgered
chunks; it does not by itself prove quota enforcement for bytes uploaded to an
object store before their ledger row exists. The future `library-storage`
function must reserve/check open upload manifests under the account lock,
sign exact-size writes, purge incomplete objects, and reconcile uncertainty
before retry. The future sync writer must likewise hold per-member admission
serialization through commit; a sequence value alone does not prove that a
high-watermark reader cannot miss a lower revision committed later. Apart
from fixed-allowance account self-provisioning, the schema is
deliberately restrictive now rather than creating direct member ledger write
paths that future server endpoints would have to retract.

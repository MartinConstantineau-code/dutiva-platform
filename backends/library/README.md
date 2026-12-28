# Library backend

Library's hosted backend source is local preparation only. No Supabase project, Backblaze B2
bucket, deployed edge function, production migration or scheduler exists yet; only disposable local end-to-end client validation exists.
Do not create or mutate production resources merely because this source is present.

The local backend is ciphertext-only. `library-sync` handles device inventory/rename, wrapped recovery
envelopes, sync rows, export and erasure metadata; `library-storage` signs per-chunk object
operations; `library-sweep` is the internal object-lifecycle worker primitive. Migration
`20261217090000_library_sweep_schedule.sql` installs a private pg_cron/pg_net caller that posts to it
every five minutes after the founder stores the deployed URL and shared secret in Vault. The
authoritative local end-to-end drill is:

```sh
bash tool/backend_checks_local.sh library-supabase
```

That drill uses `supabase start` and a pinned S3-compatible container. It is not evidence of
Backblaze B2 behavior, Canada-region placement, production CORS, production Auth configuration or
deployed edge-runtime behavior. `bash tool/backend_checks_local.sh library-conformance` runs the
initial endpoint-neutral 26-case protocol subset against disposable reference-local and
reference-local (24 pass/2 profile skips) and portable-local (26 pass) profiles and writes JSON reports under `/tmp`; it is local protocol evidence only,
not full `DLS1` conformance or production/provider evidence.

## Founder actions before any hosted cutover

These actions are listed exactly so the founder can authorize and perform them deliberately. They
must not be run by an engineering agent without explicit authorization. Angle-bracketed values are
operator-chosen or printed by the provider; never write real secrets or project keys to this
repository.

### 1. Create the Supabase project in Canada

Use the Supabase organization that owns Dutiva's product projects. Choose the instance size only
after the cost decision; do not treat any size named here as a product-plan decision.

```sh
LIBRARY_DB_PASSWORD="$(openssl rand -base64 36 | tr -d '\n')"
supabase projects create dutiva-library \
  --org-id <supabase-organization-id> \
  --db-password "$LIBRARY_DB_PASSWORD" \
  --region ca-central-1 \
  --size <approved-instance-size> \
  --yes
PROJECT_REF=<project-ref-printed-by-supabase>
```

Keep the database password in Dutiva's approved secret store, not in shell history, files or the
repository. Record only the non-secret project ref in the deployment evidence when the project is
authorized.

### 2. Create the Backblaze B2 Canada East bucket

Backblaze says the account's data region is chosen when the B2 account is created and cannot be
changed later. Create or select the B2 account in **Canada East** (Toronto), then create a private
bucket. The bucket name is operator-chosen because bucket names are globally unique.

B2 buckets are versioned. Overwriting or re-uploading one object key can leave hidden older
versions, and an unfinished large-file upload can remain provider-side. Library therefore needs the
minimum positive hidden-version deletion lifecycle and unfinished-large-file cancellation. The
lifecycle does not replace `library-sweep`; it is the provider-side backstop for object versions
that overwrite/re-upload semantics can leave behind. It also means hidden ciphertext versions may
remain provider-side until B2 processes the one-day lifecycle rule, so launch copy and the legal
review must not claim immediate physical erasure.

```sh
LIBRARY_B2_BUCKET=<approved-globally-unique-bucket-name>
b2 bucket create \
  --lifecycle-rule '{"daysFromHidingToDeleting":1,"daysFromUploadingToHiding":null,"daysFromStartingToCancelingUnfinishedLargeFiles":1,"fileNamePrefix":""}' \
  --cors-rules '[{"corsRuleName":"library-app-chunks","allowedOrigins":["https://library.dutiva.ca"],"allowedHeaders":["content-type","range"],"allowedOperations":["s3_get","s3_head","s3_put","s3_delete"],"exposeHeaders":["etag"],"maxAgeSeconds":3600}]' \
  "$LIBRARY_B2_BUCKET" allPrivate
```

Verify and preserve non-secret evidence:

```sh
b2 bucket get "$LIBRARY_B2_BUCKET"
```

The output must show the private bucket, the lifecycle rule and the exact CORS rule. Do not enable
object lock or public access. Do not add an object-expiry rule (`daysFromUploadingToHiding` must
stay null): deletion timing is database-led through the lifecycle outbox and `library-sweep`.

Create a bucket-scoped application key with only the object operations the edge functions need:

```sh
b2 key create \
  --bucket "$LIBRARY_B2_BUCKET" \
  dutiva-library-edge \
  readFiles,writeFiles,deleteFiles
```

Store the printed application key id and application key in the approved secret store immediately;
B2 prints the secret only once. Do not use the master application key.

Copy the bucket's S3 endpoint from the B2 bucket details. For the approved Canada East account it
must be exactly `https://s3.ca-east-006.backblazeb2.com`, and the signing region must be exactly
`ca-east-006`. Do not invent an AWS-style region such as `ca-east-1`; that name does not identify
Backblaze's Canada East region. The edge functions refuse any other non-loopback endpoint or signing
region rather than silently writing outside Canada East.

```sh
LIBRARY_S3_ENDPOINT=https://s3.ca-east-006.backblazeb2.com
LIBRARY_S3_REGION=ca-east-006
```

### 3. Configure function secrets

`SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` are Supabase's managed edge
function environment. Set only Library's custom values:

```sh
LIBRARY_SWEEP_SECRET="$(openssl rand -hex 32)"
B2_APPLICATION_KEY_ID=<b2-application-key-id>
B2_APPLICATION_KEY=<b2-application-key>
supabase secrets set --remote="$PROJECT_REF" \
  LIBRARY_S3_ENDPOINT="$LIBRARY_S3_ENDPOINT" \
  LIBRARY_S3_BUCKET="$LIBRARY_B2_BUCKET" \
  LIBRARY_S3_REGION="$LIBRARY_S3_REGION" \
  LIBRARY_S3_ACCESS_KEY_ID="$B2_APPLICATION_KEY_ID" \
  LIBRARY_S3_SECRET_ACCESS_KEY="$B2_APPLICATION_KEY" \
  LIBRARY_SWEEP_SECRET="$LIBRARY_SWEEP_SECRET" \
  LIBRARY_WEB_ORIGINS=https://library.dutiva.ca
```

`LIBRARY_WEB_ORIGINS` is a CORS origin, so it deliberately has no `/app` path. Store
`LIBRARY_SWEEP_SECRET` in the approved secret store for the database scheduler; it is not a member
credential. For local browser development, set `LIBRARY_WEB_ORIGINS` to the exact loopback origin
and port (for example `http://localhost:5173`) in the local environment only. Loopback is not
accepted by default and must never be added to the production value.

### 4. Apply migrations and deploy functions only after explicit approval

Dry-run first and attach the output to the deployment evidence:

```sh
supabase db push --dry-run --remote="$PROJECT_REF" --workdir backends/library
```

Only after the founder authorizes the production migration:

```sh
supabase db push --remote="$PROJECT_REF" --workdir backends/library --yes
supabase functions deploy library-storage library-sync library-sweep \
  --remote="$PROJECT_REF" --workdir backends/library --use-api --yes
```

Inventory evidence:

```sh
supabase migration list --remote="$PROJECT_REF" --workdir backends/library --output-format json
supabase functions list --remote="$PROJECT_REF" --workdir backends/library --output-format json
```

### 5. Store scheduler configuration in Vault

After the function deployment exists, use the Supabase Vault UI, or another approved secret path
that does not retain secret-bearing SQL in editor history, to create exactly these two Vault
secrets:

- name `library-sweep-url`, value `https://<project-ref>.supabase.co/functions/v1/library-sweep`
  (or the approved custom-domain equivalent with the same `/functions/v1/library-sweep` path);
- name `library-sweep-secret`, the same generated `LIBRARY_SWEEP_SECRET` value configured as an
  edge-function secret.

Migration `20261217090000_library_sweep_schedule.sql` schedules `library-sweep` every five minutes
when pg_cron and pg_net are available. Missing or malformed Vault values fail closed without a
request. A queued pg_net request id is not execution evidence. Do not dump `net.http_request_queue`
or response rows into evidence because request metadata can carry the shared secret; record only
non-secret counts/statuses and the endpoint/object evidence.

### 6. Configure Auth sign-in addresses

Library's sign-in email is the committed bilingual copied-code template
`supabase/templates/magic_link.html`; it deliberately does not use a browser-only
magic link because the same activation path must work in the web app and native
shells. Review the exact remote difference first, then push only the declared
configuration:

```sh
supabase config diff --remote="$PROJECT_REF" --workdir backends/library
supabase config push --remote="$PROJECT_REF" --workdir backends/library --yes
```

In the Supabase project's **Authentication → URL Configuration** page:

- set Site URL to `https://library.dutiva.ca/app`;
- do not add a broad wildcard. The current copied-code core request names no redirect destination,
  so no Redirect URLs entry is needed for this flow. If a future client reintroduces a browser-link
  callback, add only the narrowest exact path or narrowly scoped wildcard in the same commit/deploy
  evidence as that client change.

### 7. Complete the production smoke before release

After the authorized deployment, and before any member use, record synthetic-fixture evidence for:

- Supabase project region `ca-central-1` and migration/function inventory;
- B2 Canada East/Toronto placement, private bucket access, exact lifecycle and CORS rules;
- a real signed PUT/GET/HEAD/DELETE ciphertext object round trip against B2, including browser
  CORS preflight from `https://library.dutiva.ca`;
- deployed edge-function behavior for auth refusal, quota refusal, exact retry, sync, export,
  erasure and object cleanup;
- a synthetic hosted sign-in email carrying the bilingual copied code, followed by real code
  verification, exact-retry device registration and a hosted encrypted sync pass;
- repeated production scheduling of `library-sweep`: the active `cron.job` row exists, pg_net
  responses show recent non-secret request status/count evidence, and endpoint/object cleanup
  evidence proves actual execution;
- provider storage/egress cost evidence sufficient for the allowance/plan decision.

A successful local VersityGW drill is not a substitute for any of these checks.

### 8. Browser-shaped local object validation

The browser uploads chunks directly to the object store after `library-storage` signs them. A
local drill therefore needs two non-production accommodations in addition to the edge-function
environment:

- publish the disposable object endpoint where both the browser and the edge runtime can reach it
  (when the edge runtime is in Docker, host-only loopback is not enough; use the reviewed
  disposable Docker-bridge binding/proxy);
- configure that disposable bucket with an exact loopback-origin CORS rule for the app origin,
  allowing only the object operations/headers the signed flow needs. Never use a wildcard origin
  or treat this local rule as production evidence.

Without the second rule, signing can succeed while the browser PUT fails before any bytes travel.
Production evidence still requires the exact B2 rule and browser preflight above.

### 9. Finish legal/commercial review before launch

ADR-0028 requires legal review before launch covering what a provider of private encrypted storage
must do in Canada, including mandatory reporting. That review must also consider the B2 versioning
and one-day hidden-version lifecycle boundary above. Server-side enforcement of the fixed 5 GB
synced allowance is implemented and locally validated, including open-upload reservations before
signed PUTs. Sealed item/collection metadata bytes are measured and reported separately as exact
stored ciphertext evidence; they are not charged against the allowance while the product policy
decision remains open. The commercial allowance/plan decision remains open until real provider costs are
known; do not invent pricing or claim a saving not supported by measurements.

## Current non-goals

The founder actions above do not authorize production migration, deployment, hosted AI, member-data
access, object-provider substitution, paid-plan activation or client release. Hosted sign-in/device
activation UI and hosted client object/recompaction orchestration now have local disposable evidence.
Finished account erasure now deletes the Supabase Auth identity in the same database transaction
that completes the exact receipt, but the founder-decided recovery-envelope format/rotation,
device revocation/replacement and erasure-receipt retention/purge remain separate engineering or
founder-decision work.

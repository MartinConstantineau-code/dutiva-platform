# `library-sweep`

Library's internal ciphertext-object lifecycle edge function. This source is local-only: there is
no Supabase project, deployed scheduler, Backblaze B2 bucket or production evidence yet. The
`20261217090000_library_sweep_schedule.sql` migration installs the database-side pg_cron/pg_net
caller for a future authorized deployment.

The sweep is not a member endpoint. It requires the `x-library-sweep` secret before reading the
request body or doing database/object work. Its Supabase configuration disables gateway member-JWT
verification because an internal scheduler cannot authenticate as a member; the function's own
secret check is the boundary.

## Configuration

Required secrets/environment:

- `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`
- `LIBRARY_SWEEP_SECRET`
- `LIBRARY_S3_ENDPOINT` — exactly `https://s3.ca-east-006.backblazeb2.com` for a non-loopback
  store, or loopback HTTP only for a disposable local store; no userinfo, path, query or fragment
- `LIBRARY_S3_BUCKET`
- `LIBRARY_S3_REGION` — exactly `ca-east-006`
- `LIBRARY_S3_ACCESS_KEY_ID`
- `LIBRARY_S3_SECRET_ACCESS_KEY`

No real value belongs in the repository. The database scheduler separately reads Vault secrets
`library-sweep-url` and `library-sweep-secret`; missing or malformed values fail closed without an
HTTP request.

## Request and answer

POST an empty body or a JSON object with optional bounded integers `itemLimit`, `manifestLimit`,
`userLimit` and `deleteBatch` (each defaulting below the database maxima) plus optional boolean
`prepare`. The request envelope is capped at 16 KiB.

With `prepare` not false, the sweep first aborts bounded expired uploads and prepares bounded
30-day tombstoned-item object deletion. It then reads a bounded keyset page of user identities with
durable deletion work, claims due object rows, verifies that every row is either the canonical
`owner/<user id>/chunks/<chunk id>` object key or that member/chunk's rewrite-specific
`.../rewrite/<operation id>` generation, sends a short-lived signed DELETE, and confirms the exact
object row only after 200, 202, 204 or 404. It separately drains cancelled recompaction objects
after their 16-minute signed-PUT drain and removes their rewrite cleanup rows after object evidence.
Finally it finishes pending erasure receipts whose object outbox and rewrite cleanup rows are empty; that finish deletes the Supabase Auth user and completes the exact receipt in one database transaction.

A successful answer has `ok: true` plus truthful counts and completion booleans. External object or
database failure returns retryable `sweep_incomplete`; a deletion row outside the canonical/rewrite object-key shapes fails closed
before object mutation. Chunks with signed-PUT evidence are not claimable until their database
`not_before` drain boundary.

## Deliberate boundaries

- This worker plus its database caller is not proof of deployed scheduling, latency or B2 behavior.
- It processes bounded pages per invocation and relies on repeated scheduling.
- It never receives plaintext metadata, a library key or a recovery code.

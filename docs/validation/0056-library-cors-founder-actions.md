# Validation 0056: Library browser CORS and founder-action runbook

Date: 2026-12-17. This record covers one reproduced browser-boundary correction
and the exact unauthorized founder-action list for Library's future hosted
backend. It does not create a Supabase project, create a B2 bucket, apply a
production migration, deploy functions, schedule the sweep or authorize launch.

## Reproduced defect

Before the correction, Library's shared edge-function CORS helper accepted any
`http://localhost` or `http://127.0.0.1` origin by default, with any port. A
direct check before the fix returned the loopback origin:

```text
Origin: http://localhost:5173
Access-Control-Allow-Origin: http://localhost:5173
```

That default would also have applied after production deployment. Loopback
origins are useful only for deliberately configured local development; they are
not production browser origins.

## Implemented correction

`backends/library/supabase/functions/_shared/cors.ts` no longer has a built-in
loopback origin pattern. `https://library.dutiva.ca` remains the production
origin, and exact comma-separated origins in `LIBRARY_WEB_ORIGINS` are the only
additional browser origins. A local development browser must therefore name its
exact origin, including port, instead of relying on an implicit wildcard-port
loopback allowance.

[`backends/library/README.md`](../../backends/library/README.md) now lists the
founder actions required before any hosted cutover:

1. create the Supabase project in `ca-central-1`;
2. create the Backblaze B2 account/bucket in Canada East/Toronto, private, with
   exact lifecycle, CORS and bucket-scoped application-key settings;
3. configure function secrets without writing them to the repository;
4. dry-run, then separately authorize and apply migrations and deploy the three
   functions;
5. configure the exact Auth Site URL and Redirect URL for
   `https://library.dutiva.ca/app` without a broad wildcard;
6. record production region, bucket, lifecycle/CORS, signed-object, browser
   preflight, edge-function, scheduler and cost smoke evidence before release;
7. complete the ADR-0028 legal review, including mandatory-reporting duties and
   the provider-side hidden-version retention boundary, plus real-cost
   allowance/plan review.

The B2 lifecycle rule is technically necessary because B2 buckets are versioned:
overwriting or re-uploading one object key can leave hidden older versions. The
listed rule uses the minimum positive `daysFromHidingToDeleting: 1`, cancels
unfinished large-file uploads after one day and deliberately does not hide
current objects by age. It is a provider-side backstop, not a replacement for
the database-led deletion outbox and `library-sweep`. Because provider lifecycle
processing is not immediate physical erasure, launch copy and legal review must
not claim immediate physical deletion.

## Regression evidence

Commands run locally on 2026-12-17:

- Pre-fix direct CORS check: reproduced `Access-Control-Allow-Origin:
  http://localhost:5173` for that loopback origin.
- Post-fix direct CORS check: the same origin received fallback
  `https://library.dutiva.ca`, which a browser does not accept for the loopback
  origin.
- `deno task test` in `backends/library/supabase/functions`: 58/58 passed,
  including regression coverage that loopback and unknown origins fall back by
  default, the production origin is accepted, and an exact configured loopback
  origin is accepted without opening other ports.
- `dart run tool/check_docs.dart`: clean across 221 Markdown files.
- Full `tool/gates.sh`: `== all gates passed`.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- No production resource was created or modified.
- The exact commands are operational preparation, not authorization. Production
  migration, deployment, scheduling and member use remain forbidden until the
  founder explicitly authorizes them.
- The runbook cannot prove real B2 behavior, Canada-region evidence, browser
  preflight behavior or provider cost before the bucket and deployment exist.
- Hosted client sign-in/sync integration, interactive hosted device transfer,
  hosted client recompaction orchestration, Auth-user deletion, erasure-receipt
  retention/purge and production scheduler implementation remain open.
- The B2 application-key capabilities are least-privilege for the current
  object operations. If a future implementation lists object versions or uses
  multipart upload, the capability and smoke evidence must be reviewed in the
  same change.

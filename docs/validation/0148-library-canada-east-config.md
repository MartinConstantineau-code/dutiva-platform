# Validation 0148: Library Canada East object configuration

Date: 2026-12-20

## Scope

This validation closes one configuration defect in ADR-0028's Library storage
provider/region prerequisite: the hosted `library-storage` and `library-sweep`
edge functions must not silently operate against a non-Backblaze endpoint or a
Backblaze region outside Canada East.

This is configuration and disposable-transport evidence only. It does not
create a Backblaze account or bucket, apply a production migration, deploy an
edge function, prove provider behavior, prove invoice/cost/lifecycle/CORS
behavior, or authorize launch.

## Reproduction and root cause

Before the fix, this direct configuration probe printed:

```text
wrong-region accepted
```

for `https://s3.us-west-004.backblazeb2.com` with signing region
`us-west-004`. A new regression test then failed in the same way before the
implementation change: `s3Config` returned a configuration object where the
test required `null`.

The root cause was that `s3Config` validated only the shape of the endpoint
and region. Any canonical HTTPS S3-compatible endpoint and syntactically valid
region were accepted. That contradicted ADR-0028's approved provider/region
boundary and the backend runbook's warning not to invent an AWS-style region.
A deployment misconfiguration could therefore write Library ciphertext outside
Canada East while appearing to be a normal object-store setup.

Backblaze's [official S3 documentation](https://www.backblaze.com/apidocs/introduction-to-the-s3-compatible-api)
states that bucket endpoints have the form `s3.<region>.backblazeb2.com` and
that a Backblaze account is associated with one region. Its [data-region
documentation](https://www.backblaze.com/docs/en/cloud-storage-data-regions)
states that the Canada East / CA East region is in Toronto and that the
account region is fixed at account creation. Independently resolving the
endpoint names on 2026-12-20 showed:

```text
s3.ca-east-006.backblazeb2.com resolves and presents a valid TLS certificate covering that host
s3.ca-east-1.backblazeb2.com does not resolve
```

This confirmed the concrete region label used by the endpoint; the earlier
disposable fixtures' `ca-east-1` string was an invented AWS-style label, not a
Backblaze Canada East region identifier.

## Implemented correction

`backends/library/supabase/functions/library-storage/s3.ts` now defines the
approved hosted object boundary exactly:

- region: `ca-east-006`;
- non-loopback endpoint: `https://s3.ca-east-006.backblazeb2.com`.

Configuration fails closed when the signing region differs, when a
non-loopback endpoint is any other host, or when the endpoint is otherwise
non-canonical. Plaintext HTTP remains loopback-only for disposable local
object stores. Loopback remains an endpoint exception only so the existing
SigV4 transport can be validated without claiming Backblaze behavior; even on
loopback the signing region must be the exact approved region.

Both object functions are covered because `library-storage` and
`library-sweep` share this configuration/signature module. Disposable fixture
configuration and the local SigV4 object harnesses now use `ca-east-006`.
Documentation in `backends/library/README.md` and the two function READMEs is
synchronized with the enforced boundary.

## Regression evidence

The focused pre-fix regression failed as described above. After the fix:

```text
deno test --allow-all library-storage/s3.test.ts
3 passed | 0 failed
```

The focused suite now proves:

- exact Canada East endpoint/region configuration is accepted;
- US West endpoint/region configuration is refused;
- the correct endpoint with the wrong region is refused;
- the correct region with a generic non-Backblaze host is refused;
- even loopback cannot use the invented `ca-east-1` signing region;
- loopback with `ca-east-006` remains usable for disposable transport proof;
- malformed, plaintext non-loopback, userinfo, path, query, fragment,
  whitespace, bad-bucket and whitespace-secret configurations remain refused.

The independent botocore SigV4 vectors were regenerated for `ca-east-006`.
PUT, GET, HEAD and DELETE signatures all match the TypeScript signer exactly,
so the region correction did not weaken the existing signing evidence.

Canonical related suites passed on the final tree:

```text
bash tool/backend_checks_local.sh library-deno
77 passed | 0 failed
```

```text
bash tool/backend_checks_local.sh library-live
LIVE BACKEND POSTGREST PASSED
LIBRARY LIVE RECOVERY ENVELOPE PASSED
LIBRARY LIVE RECOMPACTION PASSED
LIBRARY LIVE REPLACEMENT CLEANUP PASSED
LIBRARY LIVE LIFECYCLE SWEEP PASSED
LIBRARY LIVE POSTGREST PASSED
LIBRARY LIVE EDGE OBJECT PASSED
LIBRARY LIVE SYNC PASSED
LIBRARY LIVE END TO END PASSED
LIBRARY LIVE EXPORT ERASURE PASSED
LIBRARY LIVE LIFECYCLE PASSED
```

```text
bash tool/backend_checks_local.sh library-supabase
SUPABASE LOCAL DB RESET PASSED
SUPABASE LOCAL AUTH PASSED
LIBRARY SUPABASE DEVICE IDENTITIES PASSED
LIBRARY SUPABASE DEVICE RENAME PASSED
LIBRARY SUPABASE DEVICE REVOCATION PASSED
LIBRARY SUPABASE RECOVERY ENVELOPE PASSED
LIBRARY SUPABASE RESUMABLE UPLOAD PASSED
LIBRARY SUPABASE SECOND DEVICE DECRYPT PASSED
LIBRARY SUPABASE EXPORT PASSED
LIBRARY SUPABASE ERASURE PASSED
LIBRARY SUPABASE END TO END PASSED
LIBRARY HOSTED OBJECT CLIENT PASSED
```

These live/disposable suites prove that the corrected exact region still works
through real object signing, PostgreSQL/PostgREST, local Supabase-shaped
infrastructure, upload, download, rewrite, sweep, export and erasure paths.
They do not prove Backblaze behavior.

The changed Python fixtures compile with `python3 -m py_compile`. The final
tree passed `dart run tool/check_docs.dart` (`clean (313 Markdown files)`),
`python3 tool/check_acceptance_index.py --matrix-only` (359/359 indexed
anchors), and the complete canonical platform gates (`/home/ubuntu/gates-0148.log`,
exit 0, final marker `== all gates passed`). `git diff --check` passed. The
acceptance matrix now records ADR-0028-L310 as a partial operational gap rather
than wholly unverified; the remaining unverified Library row is the separate
free-allowance clause.

## Boundary and remaining blocker

The actual Canada East release blocker still requires an authorized Backblaze
account/bucket and non-secret evidence of the bucket region, private access,
least-privilege key capabilities, lifecycle rule, CORS rule, object operations,
cost/invoice and deployed edge-function configuration. This validation only
prevents the codebase from silently accepting a wrong provider/region and
proves the corrected configuration shape in disposable infrastructure.

No production deployment, production migration, merge, release authorization,
provider credential use or real member data access occurred.

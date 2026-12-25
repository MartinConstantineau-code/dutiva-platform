# Validation 0108: Sentinel managed-audit export product integration

Date: 2026-12-19
Status: disposable PostgreSQL/PostgREST/core, independent-verifier and widget validation; no production migration, deployment, device agent, managed execution or merge

## Evidence gap and reproduced failure

Migrations 0040 and 0041 already exposed bounded managed-audit pages to
tenant owners/admins, and `tool/sentinel_audit_verify.py` could independently
verify page files. The product still had no way for an owner or admin to
obtain that evidence: the core, both binding surfaces and Sentinel's export
screen had no managed-audit export operation, and the independent verifier
accepted only separate page files rather than a product export file.

The failure was reproduced before implementation in a clean copy at commit
`629e3c8b`. Adding the product-facing core call there failed compilation with
`error[E0599]`: `sentinel_managed_audit_export_json` did not exist on
`SentinelCoreRef`. This was a missing implementation, not a skipped test or
an audit-only finding.

## Implemented correction

The Sentinel core now downloads the active organization's managed-audit
export from genesis through `sentinel_managed_audit_export`, always using
bounded pages of 100 rows. It requires locally known owner/admin membership
before any export network call. A null server response maps to `admin_only`;
other malformed server shapes fail closed as `bad_managed_audit_export`.

Before returning anything, the core verifies every page and row:

- exact page keys (`export_version`, hash domain, tenant, cursor, limit,
  next cursor, continuation flag and rows) and exact row keys;
- export version 1, the reviewed hash domain and the active organization;
- the exact cursor requested, bounded page size and row count;
- canonical lowercase UUIDs and non-empty action/outcome values;
- actor-role shape, integer microsecond timestamps and lowercase SHA-256 hex;
- exact PostgreSQL `detail_text` decoding semantically to the row's `detail`
  object, because JSONB object serialization is not canonical;
- strictly increasing row sequence order;
- a null previous hash on the first exported row and exact chain links after
  it, including across page boundaries and after an empty first page;
- every row hash by independently recomputing SHA-256 over the canonical
  LF-delimited preimage: domain, organization id, command id or empty,
  action, outcome, actor role, exact `detail_text`, epoch microseconds and
  previous hash or empty.

The product export is one JSON array containing the exact verified server
page objects, not a rewritten or lossy record format. One empty continuation
page is tolerated for a possible read-committed race; a second consecutive
non-progress empty page fails closed. A defensive 10,000-page client guard
prevents an endless or resource-exhausting server sequence from looping
forever; exceeding it is a failed export, not a partial success. This guard
is a client resource ceiling, not a server retention or tenant-data policy.

Because rows are append-only and hash-linked, a valid export is a verified
genesis prefix through its terminal included row. If sequence allocation and
commit order ever expose a later row without an earlier predecessor, the
missing chain link makes verification fail rather than silently exporting a
broken chain.

The Flutter bridge and UniFFI adapter expose the same operation in the same
change; generated Dart, Kotlin and Swift binding source was regenerated. The
independent Python verifier now accepts the product's single JSON array of
pages while preserving its prior separate-page input. Its genesis-first-row
check was also corrected so an empty first page cannot bypass validation of
the first actual row.

Sentinel Settings now shows the managed-audit export only to a member whose
workspace role is owner/admin. The bilingual copy states the exact boundary:
the evidence records database outcomes only and is not proof of network
delivery, execution, rollback or uninstall. The action downloads the verified
JSON and saves it as `sentinel-managed-audit-YYYY-MM-DD.json` through the
same owner-only export path as the estate export. Verification failure uses
the exact bilingual `bad_managed_audit_export` copy and saves nothing.
Ordinary members do not see the control.

## Regression and mutation evidence

Focused Sentinel core validation passed 5/5 tests covering:

- two-page export of 101 rows from genesis, exact cursors, limits,
  organization arguments and unchanged page evidence;
- a one-page empty chain;
- owner/admin enforcement before any export network call;
- tampered row hash refusal;
- malformed page-shape refusal;
- a validly rehashed but broken chain link;
- `detail`/`detail_text` mismatch;
- foreign-tenant row refusal;
- uppercase/noncanonical UUID refusal;
- unexpected page keys and missing row keys;
- repeated non-progress empty continuation pages.

While strengthening those tests, the first uppercase-UUID case was itself a
no-op because the fixture UUID contained no letters. The fixture was
corrected to use hex letters, after which the test genuinely exercised the
canonical-format rejection. All 5 focused tests then passed.

Mutation sensitivity was checked by replacing the production row-digest
comparison with `false`. The tampered-evidence regression failed exactly
because the otherwise invalid zero hash was exported; the implementation was
restored and the same regression passed again.

Independent verifier validation passed 16/16 tests, including valid chains,
continuous pages, tampered hashes/details, broken links, gaps, genesis and
middle-export rules, wrong domains, ordering, tenant mismatch, uppercase
UUIDs, null-command preimages, an empty first page followed by a genesis row,
and loading the product's one-file page array.

Widget validation covered owner export visibility and success filename /
content, exact French failure copy with zero save calls, and ordinary-member
hiding. Focused tests passed, then the complete Sentinel Flutter suite passed
through final counter `+63` with no failures.

## Disposable live integration evidence

The canonical disposable live check passed on the final implementation tree:

```sh
bash tool/backend_checks_local.sh sentinel-live
```

It builds a new PostgreSQL 18 container, applies the stand-in plus all
Sentinel migrations and disposable fixture identities, starts bare PostgREST
14.1 behind only the test `/rest/v1` adapter, signs disposable member JWTs,
and drives the real Rust core over HTTP. No production project, member data
or device is involved.

After the real core completed invitation, revocation and exact offboarding
flows, it exported managed-audit evidence through the same product method and
printed `SENTINEL_LIVE_AUDIT_EXPORT_PASSED`. The harness wrote the returned
product JSON array to a disposable file and independently ran
`tool/sentinel_audit_verify.py` against it. The independent verifier passed:

```text
sentinel audit verification: 12 row(s) verified for ee4a2f80-cba0-4fdb-be96-5a62f6154858; genesis chain; terminal hash 7c2f2d885a1744958d46c5624ed00bacebe3888abb45e9c912d0bed960251ce5
```

The harness then printed `SENTINEL LIVE POSTGREST CORE PASSED`. This is real
disposable backend/core/independent-verifier evidence, not a mock-only pass.

Additional focused validation passed:

- Sentinel core feature clippy with tests: exit 0, warnings denied;
- Sentinel core feature suite: 127 passed, 0 failed, 2 ignored; the ignored tests are the live-harness entry points and were explicitly executed;
- Sentinel `flutter analyze`: no issues;
- Kotlin UniFFI/JVM validation: 33 tests passed, build successful, against
  the real all-products native library;
- Python verifier tests: 16 passed;
- full `tool/gates.sh` on the implementation tree: `== all gates passed`,
  exit 0, including dependency-security, WASM, Sentinel analyze/test, static
  contracts, generated-catalogue checks, documentation validation and real
  Chrome browser speech tests.

## Boundaries

This validation proves tenant-visible access to hash-chained database audit
evidence through disposable PostgreSQL/PostgREST, strict client verification,
owner-only file handling, binding parity and independent verification. It
does not prove network delivery, device execution, connectivity, rollback,
agent uninstall, compromise recovery, data-access removal, production
credentials/TLS/WAF, production deployment, production migration,
large-archive streaming behavior beyond the documented client guard,
physical-device behavior or a point-in-time snapshot of rows committed after
the terminal page was read. Swift compilation evidence is absent because the
Swift executable is unavailable on this machine.

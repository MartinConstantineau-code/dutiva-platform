# Validation 0033 — Invest alert-backfill transport limits

## Defect

The Invest alert-text backfill read each PostgREST response with unbounded
`res.json()` and error bodies with unbounded `res.text()`. It also selected the
whole matching alert set into one response and one in-memory array. The script
uses a service-role key, so its configured URL is normally Dutiva-controlled;
the remaining defect is local runner memory/cost exposure if the endpoint is
wrong, compromised or hostile, plus incomplete operation when a large result
exceeds ordinary PostgREST response or row limits.

## Reproduction

The response-reading seam was first extracted unchanged as `readBackfillJson`.
`/tmp/repro-backfill-response-cap.ts` drives that exact pre-fix implementation
and the corrected implementation with an 8 MiB-plus JSON padding body. It now
prints:

```text
before:accepted:8388608
after:too_large
```

No project, service key, member data or network was involved.

## Correction

The backfill now reads at most 8 MiB per page and 16 KiB per error body.
Declared over-ceiling lengths are refused before reading; lying/chunked streams
are counted as they arrive. Rows are fetched by keyset in stable id-ordered pages of 500
and handed to the rewrite loop one page at a time rather than accumulated.
Select and update requests carry a 30-second wall-clock timeout. Non-array
pages and malformed rows fail closed with distinct errors.

## Evidence

- Focused `scripts/backfillHttp_test.ts`: 7/7 tests passed for exact-ceiling
  acceptance, streamed over-limit refusal, declared error-body refusal,
  stable-order two-page keyset processing, non-array failure, malformed-row
  failure and an empty first page.
- Canonical `bash tool/backend_checks_local.sh invest-deno` includes the new
  script regression and typechecks both backfill files: 325/325 tests passed.
- No production project, service-role key or member data was accessed.

## Boundary

This is an opt-in local one-off repair runner, not deployed edge code. The
backfill itself was not run against a real project. SDK/database response
buffering in ordinary edge paths remains a separate boundary.

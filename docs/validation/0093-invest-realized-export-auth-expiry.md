# Validation 0093: Invest realized-export authentication expiry

Date: 2026-12-19
Status: disposable transport/core validation; no production data, deployment or merge

## Scope and evidence gap

Issue #4 requires export evidence for authentication expiration and refusal,
not only member-scope SQL. Validation 0092 explicitly left PostgREST token
expiry unproven. This slice closes that boundary with a real disposable
PostgREST transport check and export-specific core renewal regressions. No
production runtime behavior is changed.

## Implemented verification

`backends/invest/supabase/tests/realized_export_postgrest_auth.py` starts
loopback-only disposable `postgres:18` and `postgrest/postgrest:v14.1`
containers, applies the real Invest migration chain, inserts one synthetic
member/fill, then calls the actual `invest_realized_fills_export` RPC twice:

- a correctly signed unexpired bearer returns `200` with exactly one row;
- the same bearer shape with an expired `exp` returns exactly `401` and
  `JWT expired`, with no export rows.

In the core, the realized export uses the same session-refresh boundary as
other server reads. Export-specific regressions now prove:

- an already expired stored session is renewed before realized rows are read,
  and the export RPC receives the rotated access token;
- when renewal fails, export returns `SignedOut` before any realized-fill
  request, so no partial CSV can be shared;
- when the one server-array request itself is offline, export propagates
  `Offline` rather than falling back to cached fills or sharing partial CSV.
  The export contract intentionally has no second page: one transport failure
  means no export answer.

## Evidence

- `python3 backends/invest/supabase/tests/realized_export_postgrest_auth.py`
  output:

  ```text
  realized export PostgREST auth passed: valid=200 rows=1 expired=401 message='JWT expired'
  ```

- `cargo test -q -p dutiva-core --features invest export` passed 10/10.
- Invest-feature Rust validation passed 202/202 counted tests, with one
  pre-existing ignored shell test.
- `python3 -m py_compile` passed for the new live-transport harness.
- Final full-tree gate evidence is recorded below only after that run
  completes.

## Full-tree verification

The final tree passed the complete `tool/gates.sh` sequence, ending `== all
gates passed`. Relevant evidence inside that run:

- workspace Rust: 1097/1097 counted tests, 6 pre-existing ignored;
- Invest Flutter: 181/181;
- documentation validation: clean across 258 Markdown files;
- browser speech in real Chrome: 5/5;
- dependency security (`cargo deny advisories bans sources`), feature
  composition, workspace Clippy, WASM Clippy, generated catalogues, backend
  static contracts and the remaining configured application/backend gates all
  passed before the final success line.

This is validation-harness evidence only. It does not weaken or bypass the
existing product/runtime tests.

## Boundaries

This proves transport refusal of an expired bearer and the core's renewal /
no-partial-export boundary in disposable fixtures. It does not prove a GoTrue
refresh-token rotation round trip, production Supabase/Auth configuration,
production deployment, live project behavior, physical devices or merge
readiness. The PostgREST image and PostgreSQL image are pinned local
validation fixtures, not production infrastructure evidence.

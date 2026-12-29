# Validation 0261 — Library DLS1 conformance harness first increment

<!-- evidence-metadata
date: 2026-12-28
environment: disposable
result: passed
products: library
-->

Date: 2026-12-28
Status: **superseded in part on merge (2026-12-28)** — see the note below;
first-increment black-box conformance evidence passing as recorded.
**a conformance pass is a gate for client integration, not production
authorization** (docs/architecture/backend/library-sync-conformance.md section 8)

> **Merger note (same day).** A parallel session implemented a much broader
> harness on `main` — a 26-case runner covering upload sessions,
> compare-write/feed, recompaction, lifecycle, export/erasure, rate limits and
> the `DLP1` pairing surface — and the merge took that implementation
> wholesale. What this record uniquely contributes and the tree retains:
> the **host-only fixture arrangement** (no Docker, no Supabase CLI —
> scratch initdb PostgreSQL, pinned PostgREST v14.1 host binary, shared shape
> proxy/object double, host Deno edge servers) in
> `tool/library_sync_reference_fixture.py`, whose smoke evidence below is
> unchanged and still reproducible; and the non-vacuity method. What did not
> survive the merge: this record's 15-case declarative manifest and DSL
> runner, subsumed by the broader implementation. The fixture chain
> correction (22 migrations) did survive and is load-bearing in the merged
> tree.
>
> **Wiring addendum (same day, later).** The host-only provisioning is now
> wired into the merged 26-case runner: `reference_local_fixture` and
> `portable_local_fixture` provision adaptively — Docker when available,
> host-native scratch PostgreSQL 18 (initdb trust auth on loopback) plus the
> pinned PostgREST v14.1 host binary otherwise — with all other components
> shared. Evidence on this Dockerless Windows machine, both profiles against
> the same fixture directory:
>
> - `--profile reference-local`: **24 passed, 0 failed, 2 skipped** — the
>   skips are exactly the two `DLP1` pairing cases, which require the
>   portable endpoint binding by design (`pairing:dlp1`, `control:pairing`
>   capabilities the reference arrangement honestly lacks);
> - `--profile portable-local`: **26 passed, 0 failed, 0 skipped** — the
>   complete corpus, including both pairing cases, compare-write conflicts,
>   concurrent writes, recompaction generations, tombstone retention
>   lifecycle, erasure drainage, quota reservation and response-loss exact
>   retries.
>
> Every case in the corpus therefore passes in at least one profile, and the
> portable binding passes all of them — the first full-corpus conformance
> evidence for the backend-neutral implementation, produced with zero Docker
> and zero hosted infrastructure. Two Windows portability defects were fixed
> to get there: bare `bash` resolution silently hits WSL bash under
> CreateProcess search order (System32 precedes PATH) even when git-bash is
> first on PATH — both shell invocations now resolve through `shutil.which`;
> and `migrate.sh` needed an explicit bash interpreter since Windows has no
> shebang execution.

## Scope

Milestone 3 of the [Library pilot plan](../plans/library-pilot.md):
turn the reference-specific Library tests into a portable conformance suite,
per the design in
[library-sync-conformance.md](../architecture/backend/library-sync-conformance.md). This
record covers the first implemented increment:

- `tool/library_sync_reference_fixture.py` — the host-only disposable
  reference arrangement;
- `docs/specs/library-sync-conformance-cases.json` — the machine-readable
  case manifest, initial groups;
- `tool/library_sync_conformance.py` — the endpoint-neutral operation runner;
- `backends/library/supabase/tests/library_live_fixture.sql` — chain
  corrected to all 22 migrations (it had silently missed
  `20261227010000_compat_internal_sweep_endpoint.sql`, leaving the
  Docker-based reference fixtures one migration behind the truth).

## Evidence

### Host-only reference fixture (new capability)

`py -3 tool/library_sync_reference_fixture.py --smoke` — exit 0 on this
Windows operator machine with **no Docker and no Supabase CLI**:

- scratch PostgreSQL 18 cluster created by `initdb` in a throwaway directory;
  the full 22-migration chain applies through `library_live_fixture.sql`;
- pinned PostgREST v14.1 host binary (the same version the Docker-based
  `library_live_postgrest.py` reference uses; the Windows release zip is
  sha256-pinned in fixture source, fetched into a machine-local toolchain
  cache outside the repo);
- the Supabase shape proxy (`/auth/v1/user` + `/rest/v1` adapter) and the
  SigV4-validating S3 object double are imported from the Docker fixture
  module, so both arrangements share one implementation of those doubles;
- `library-storage` and `library-sync` edge handlers run from source under
  the host Deno 2.9.7;
- smoke evidence: real member operations through the live edge servers —
  register_device accepted (200 `{registered: true}`), same-label
  re-registration idempotent, altered-label re-registration 409
  `device_conflict`, feed answers the registered device, bad token 401.

This matters beyond convenience: conformance evidence previously required
Docker everywhere, which is absent on this machine and not guaranteed on
minimal CI. The fixture is loopback-only with trust auth and fixture tokens —
it is conformance-test infrastructure, not a production arrangement.

### Conformance runner and manifest (first increment)

`py -3 tool/library_sync_conformance.py --profile reference-local --report
<path>` — **exit 0; summary `{"total": 15, "pass": 14, "fail": 0, "error": 0,
"noted": 1}`**:

- Canonical transport (4.1): valid padded base64 accepted through admission;
  interior whitespace, URL-safe `-`/`_` substitution and interior padding all
  refused 400 `invalid_request` at the transport boundary. The duplicate
  member-name hardening case is recorded as **noted**, not passed: the
  reference binding keeps JSON last-value-wins, and the manifest says so
  rather than silently diverging.
- Device inventory (4.2): register idempotency and label conflict;
  rename exact retry (`outcome: renamed` then `replayed` — receipt evidence,
  not re-execution), altered reuse 409 `operation_conflict`, missing target
  400 `invalid_device`; revoke exact retry (`revoked` then `replayed`),
  post-revocation mutation refused 403 `device_not_registered` at the access
  boundary, revoked-device resurrection refused 403 `device_revoked`.
- Recovery envelope (4.3): insert, exact replay returning the original
  receipt outcome, replacement by a distinct operation, replay of the first
  operation after replacement still returning its own recorded outcome
  (exactly-once receipt semantics), altered reuse 409 `operation_conflict`.

The runner distinguishes transport uncertainty from definitive outcomes: a
dropped or errored connection is never a pass. Every expectation compares
exact status, exact stable refusal and exact response-body subset.

### Non-vacuity evidence

A conformance harness that cannot fail is worthless, so it was deliberately
broken two ways:

- unit level: `check_expect` detects status, error-code and body divergences
  (direct assertions);
- live level: a scratch copy of the manifest with one corrupted expectation
  (demanding 409 where the truth is 403 for `device_revoked`) was run against
  the real arrangement — the runner reported
  `FAIL device.revoke.no-resurrection: step4: status 403 != 409` and exited
  nonzero. The harness goes red when endpoint behavior diverges from
  expectation, and the exercise independently reconfirmed the true 403
  semantics.

## Honest limits

- Groups 4.4–4.8 (compare-write/feed, upload sessions, recompaction,
  download/deletion/lifecycle, export/erasure) are covered by the merged
  26-case corpus evidenced in the addendum above. The lossy/adversarial
  doubles of design section 5 were implemented the following day — see
  validation 0262, which also records the corpus strengthening (feed-page
  wellformedness) the first adversarial run exposed as necessary.
- The conformance run is not wired into default gates: it needs PostgreSQL
  and Deno host binaries and takes on the order of a minute. Manifest
  structure is statically validated in `tool/library_sync_vector_test.py`
  which remains part of `tool/gates.sh`.
- PostgREST is pinned for Windows only so far; other platforms supply
  `DUTIVA_PGRST` until their pins are added.
- This is black-box HTTP evidence over the reference binding. It is not
  evidence about real Backblaze B2 behavior, browser/native clients,
  production availability, or cryptographic fork/rollback detection — all
  still open pilot evidence rows.

## Reproduce

```bash
py -3 tool/library_sync_reference_fixture.py --smoke
py -3 tool/library_sync_conformance.py --profile reference-local \
    --fixture-dir temp/conformance-fixture \
    --report temp/library-conformance-report.json
py -3 tool/library_sync_conformance.py --profile portable-local \
    --fixture-dir temp/conformance-fixture \
    --report temp/library-conformance-portable-report.json
py -3 tool/library_sync_vector_test.py
```

Requires on PATH: PostgreSQL 15+ binaries (`initdb`, `pg_ctl`, `psql`) and
Deno 2.x; the pinned PostgREST zip is fetched on first use. Everything is
loopback-only and disposable; state lives in a throwaway temp directory.

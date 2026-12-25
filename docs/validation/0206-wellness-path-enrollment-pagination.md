# Validation 0206: Wellness path-enrolment pagination

Date: 2026-12-23
Status: locally validated; controlled CI pending

## Scope

This validation covers the real public Wellness core's online read of a
member's path-enrolment history. It does not redesign path-step writes,
member-facing practice copy, exercise/path catalogue paging, or the online-only
practice model.

## Reproducible failure

PostgREST was configured explicitly with `PGRST_DB_MAX_ROWS=1000` in the
disposable loopback fixture. A finished enrolment was deliberately the oldest
of 1,001 server-held rows, so the ordinary newest-first response contained
exactly 1,000 rows and omitted it. The real public Wellness core answered with
the incomplete history:

```text
RuntimeError: capped path-enrolment collection omitted server-held history: direct_first_page_rows=1000 direct_target_present=False core_result={'enrollment_rows': 1000, 'target_present': False}
```

The failing evidence is `/home/ubuntu/path-page-prefix.log`, SHA-256
`0cde9515a21ec209fdb3aa43760b37cd83a1edeb9b3efe911e709ddc1cd3d938`, final
`rc:1`. This was synthetic data in disposable loopback containers. The first
fixture-staging attempt put all 1,000 rows in one oversized `psql` command and
failed with the operating system's argument-list limit before reaching product
code; the fixture was batched and the product probe rerun. That harness
correction is not product evidence.

## Root cause

`fetch_paths` read `portal_path_enrollments` as one PostgREST response ordered
by `started_at.desc`. PostgREST can cap that response independently of the
client's intent. Although practice reads are online-only rather than cache
replacement, the core still presented the capped first page as if it were the
member's complete enrolment history. Finished paths could therefore disappear
from the public core answer.

## Correction

The Supabase adapter now reads enrolments in keyset pages ordered by
`started_at.desc,id.desc`. The id tie-break makes the order total when two
enrolments share a start timestamp. The next page requests rows either older
than the cursor start or at the same start with a lower id. The end of the
collection is only an empty page; a smaller non-empty page is never assumed to
be the end because a server-side cap can be below any client constant.

Every row key is validated before use. A malformed enrolment id/start timestamp
or a duplicated enrolment across pages fails closed with a server/pagination
error rather than presenting partial or repeated history. The public API and
bindings do not change.

The repository-owned PostgreSQL/PostgREST harness now stages 1,000 finished
filler enrolments plus the older target and proves that the real public core
returns all 1,001 rows with the oldest target at position 1,000. Validation
also exposed two stale adapter/type documentation sentences claiming the server
writes and clears `finished_at`; those comments now match the corrected wiki:
the finish write carries it.

## Regression evidence

The standalone fixed-tree disposable probe ended `rc:0` and printed:

```text
wellness path-enrolment pagination probe: {"direct_first_page_rows": 1000, "direct_target_present": false, "enrollment_rows": 1001, "target_position": 1000, "target_present": true}
```

Its evidence is `/home/ubuntu/path-page-live-final.log`, SHA-256
`dbb0e5cf574c2c95e9aa72f64a40f2b48a968bc1e3f69f41d336306ba31ca71f`.

The repository-owned real PostgreSQL/PostgREST member-row harness passed with
the same exact result:

```text
wellness core path-enrolment pagination probe: {"enrollment_rows": 1001, "ordinary_first_page_rows": 1000, "target_position": 1000, "target_present": true}
```

It also re-ran the existing member-row concurrency, conflict-resolution,
collection-pagination and active-path evidence. The log is
`/home/ubuntu/path-page-member-live.log`, SHA-256
`45a8a1d2e18c677cd08e65be1beb20e9b731f188875accba4b78c8cfebda3518`, final
`rc:0`.

Focused loopback transport regressions prove that the keyset request advances
both the start timestamp and id, continues until an empty page, and fails
closed on a duplicate page row. The focused evidence is
`/home/ubuntu/path-page-rust-focused.log`, SHA-256
`aa71d6639992c42abb9b6386dea9a70004d286fdbc669b62945fc16aaeef8b19`; 2/2
focused tests passed, `rc:0`.

## Mutation evidence

`/home/ubuntu/path-page-mutations.log`, SHA-256
`e0dfd0f948d2b6e44d3211b570e987f3802fc28f5db884519f0198d030833a37`, ends
`detected:3/3`, `restored control rc:0` and `rc:0`. The injected defects were:

- treating the first capped page as the complete enrolment collection;
- not advancing the keyset cursor;
- accepting a duplicated page row instead of failing closed.

`supabase.rs` was restored byte-for-byte after the mutations; the printed
restored and original SHA-256 values are both
`411338ee169e6c0fa96bba1188ef0cbbf0d5fb5504323a35910a8604b5c8c4fb`.

## Static, Rust and documentation evidence

- Static contracts: `/home/ubuntu/path-page-static.log`, SHA-256
  `6765a4bbfa0ec6e8bcd28039c24fe9c2fdfd364b3e000bd9ba99208358a8e120`;
  49/49 passed, `rc:0`.
- Strict Rust evidence: `/home/ubuntu/path-page-rust.log`, SHA-256
  `1d4820c120bfed673d58210024932aa25df99ad13b2953e3f2480bc400131bdc`;
  `cargo fmt --all --check`, strict Wellness Clippy, and 459 Wellness core
  tests passed, `rc:0`.
- The first strict Clippy attempt failed because extracting the new probe mode
  into `main` pushed that validation-only example to 102/100 lines. That was
  an integration-observability defect, not a product assertion failure. The
  mode was extracted into a helper without weakening the lint or assertions,
  and the strict evidence above is the corrected rerun.

- Documentation validation with this validation record present:
  `/home/ubuntu/path-page-docs-final.log`, SHA-256 `c1d8105f838141a722eaa3e72bd3fdd711e8cbc63b254df753f2de583fa36c38`; 371 Markdown files
  clean, `rc:0`.

Canonical full gates: `/home/ubuntu/gates-0206.log`, SHA-256
`c22c4949bb2a8bb305b181d8bfc4c15048e0b774cd6f7161ab9ec9747c5ea2da`; the log
ends `== all gates passed`, `rc:0`.

## Boundaries

This is real-public-core, disposable PostgreSQL/PostgREST evidence with
synthetic rows. It is not hosted Supabase evidence, production deployment
evidence, a production migration, physical-device evidence or access to real
member data. It does not claim complete paging of the exercise/path catalogues
themselves, nor server-side verification/race resolution of path-step writes.
No merge or deployment is authorized.

# Validation 0204: Wellness member-row collection pagination

Date: 2026-12-23
Status: locally validated; controlled CI pending

## Scope

This validation covers the ordinary Wellness member-row collections whose
server answers replace device cache rows outside device-held work: journal
entries, record items, guide lines, habit rows, and recent habit-tick states.
It does not change member-visible behavior, conflict-resolution UX, schema,
bindings, or deployment state.

## Reproducible failure

PostgREST was configured explicitly with `PGRST_DB_MAX_ROWS=1000` in the
disposable loopback fixture. A clean, already-synced habit row was deliberately
placed outside the first ordinary habit page by 1,000 synthetic rows. After the
next real public-core pull, the pre-fix implementation answered:

```text
RuntimeError: a capped ordinary habit collection replaced the cache with an incomplete page: target_present=False filler_rows=1000
```

The failing evidence is `/home/ubuntu/pagination-prefix.log`, SHA-256
`a42be2d4e0f6c7de981a341b9d849b9de5c1a8dbe5ed02bd1481a08a04efb647`, final
`rc:1`. `target_present=False` is the data loss: the server still had the row,
but the device treated a capped page as the complete collection and replaced
the cache with that incomplete answer.

## Root cause

The Supabase adapter read each of these collections as one PostgREST response
and passed that response to the store as if it were complete. PostgREST can cap
a collection response independently of the client's intent. The store's
replacement rule is correct only for a complete collection: it removes clean
cache rows the server no longer holds while preserving device-held work. A
truncated response therefore caused clean server-held rows to disappear from
the device.

Targeted conflict-evidence reads added in validation 0203 protect conflicted
rows only. They are not collection paging and did not protect ordinary clean
rows.

## Correction

The Supabase adapter now reads unbounded UUID-keyed collections in keyset pages
ordered by `id`. It requests the next page with `id > cursor` and stops only
when the server returns an empty page. It does not infer completion from a
requested page size, because the server-side cap may be lower than any client
constant.

Recent habit-tick states have no single-row id. Their keyset advances the real
composite key `(habit_id, day)` in lexical key order:

```text
habit_id > cursor_habit
OR (habit_id = cursor_habit AND day > cursor_day)
```

Every page row is validated before being applied. A missing/malformed key or a
duplicated row/key across pages fails closed with a server/pagination error;
the partial answer is never applied as a complete cache replacement. Journal,
record, guide-line and habit collections use the UUID helper. Habit-tick
states use the composite-key helper.

Guide sections are not treated as an unbounded member-row collection: the
product schema admits only the fixed nine guide sections. Targeted conflict
reads still do not widen ordinary retention. Complete ordinary paging also does
not make member-facing conflict-resolution UX a decided product behavior.

## Regression evidence

The live disposable PostgreSQL/PostgREST regression now stages one clean target
row at the end of each keyset ordering, caches it before the overflow, inserts
1,000 rows ordered before it, verifies that the direct first response is capped
at exactly 1,000 rows and omits the target, then pulls through the real public
Wellness core again. It requires every target row and all 1,000 filler rows to
remain visible for each collection:

- journal entries: target plus 1,000 filler rows;
- record items: target plus 1,000 filler rows;
- guide lines: target plus 1,000 filler rows;
- habit rows: target plus 1,000 filler rows;
- habit ticks: target state plus 1,000 filler states.

The final live rerun ended `rc:0` and printed:

```text
wellness core habit targeted-resolution probe: {"habit_id": "dcb3b5d2-7e37-4d04-b07e-9a21bbbf6246", "ordinary_collection_rows": 1000, "ordinary_first_page_omitted": true, "use_server_new_operations": 0}
wellness core collection-pagination probe: {"guide_filler_rows": 1000, "guide_target_present": true, "habit_filler_rows": 1000, "habit_target_present": true, "journal_filler_rows": 1000, "journal_target_present": true, "ordinary_first_page_rows": 1000, "record_filler_rows": 1000, "record_target_present": true, "tick_filler_rows": 1000, "tick_target_present": true}
```

The evidence is `/home/ubuntu/pagination-live-final.log`, SHA-256
`7fa3bc2c1144d8b60a53d36429c5d7026e9db5b1527d566d08654f8454cfb700`.
The first line still independently proves exact targeted resolution evidence
when the first ordinary page omits the conflicted habit; the second is the
complete-paging regression.

Focused transport regressions in `supabase.rs` prove that UUID paging continues
until an empty page, duplicate page rows fail closed, and the habit-tick cursor
advances both parts of the composite key. These tests use a loopback HTTP
fixture for request-shape and failure behavior; they are not a substitute for
the disposable PostgreSQL/PostgREST integration evidence above.

## Additional defects and evidence corrections found during validation

1. Strict Clippy caught missing documentation backticks in the new helper.
   The first strict evidence attempt therefore failed with `rc:101`
   (`/home/ubuntu/pagination-rust-clippy-failure.log`, SHA-256
   `f524b49074ee780c25743a6e97af8e74943a1da115421ea4ca378083dfceb4f6`). The
   documentation was corrected mechanically; no lint was weakened.
2. The first expanded live fixture insert exposed a fixture setup error:
   direct guide-line fixture rows must carry the same synthetic member JWT
   claim as other direct fixture writes because the server-owned guide trigger
   intentionally stamps ownership from `auth.uid()`. The fixture now sets that
   claim explicitly. This was disposable-fixture staging, not a product
   behavior change.
3. Validation 0203's live harness printed `targeted_read_exact: true` as a
   fixed label once complete ordinary paging made a present conflicted row part
   of the ordinary collection again. That fixed label was no longer exact
   evidence of which branch ran. The label was removed rather than preserving
   misleading output. The exact targeted-read branch remains regression-tested
   against the fake remote's deliberately truncated collection; the live 0204
   proof concerns complete ordinary paging.

## Mutation evidence

`/home/ubuntu/pagination-mutations.log`, SHA-256
`6b383b3271954da400456626126256b513eb1d29cdb06c7dbe96287f9254643c`, ends
`detected:3/3` and `rc:0`. The injected defects were:

- treating the first UUID-keyed page as complete;
- treating the first composite-key habit-tick page as complete;
- accepting a duplicate UUID page row instead of failing closed.

The restored control passed.

## Static, Rust and documentation evidence

- Static contracts: `/home/ubuntu/pagination-static.log`, SHA-256
  `840c43ea2cb0ebee083ada3e82922dd92bcc7956ffd53fd19f924584cd0164b9`;
  47/47 passed, `rc:0`.
- Strict Rust evidence: `/home/ubuntu/pagination-rust.log`, SHA-256
  `2649454febea614d335f67121ede716d941e6e0ae954963151d3735646ce7f3d`;
  `cargo fmt --all --check`, strict Wellness Clippy, and 457 Wellness core
  tests passed, `rc:0`.
- Documentation validation: `/home/ubuntu/pagination-docs.log`, SHA-256
  `226addf324812c45c3b4d6a67b14d75837ca27e2241574fa0bad28a68f585aee`;
  369 Markdown files clean, `rc:0`.
- Canonical full gates: `/home/ubuntu/gates-0204.log`, SHA-256
  `0eb05a130e3f8b5ee7bafe7a9739e5a377725ac3229613b99973fa69f589327d`;
  final lines `== all gates passed` and `rc:0`.

## Boundaries

This is encrypted device-vault, real-core and disposable PostgreSQL/PostgREST
integration evidence. It is not production deployment evidence, a production
migration, physical-device evidence, or a hosted Supabase project test. It does
not claim that every bounded catalogue, fixed-size consent collection, chat
view, or append-only view uses this same member-row paging rule; those are
separate synchronization shapes. No merge or deployment is authorized.

# Validation 0207: Wellness practice-catalogue pagination

Date: 2026-12-23
Status: locally validated; controlled CI pending

## Scope

This validation covers the real public Wellness core's online reads of the
practice catalogues: exercises, growth paths, and the steps belonging to those
paths. It does not redesign path-step writes, path lifecycle transitions,
member-facing practice copy, or the online-only practice model.

## Reproducible failure

PostgREST was configured explicitly with `PGRST_DB_MAX_ROWS=1000` in the
disposable loopback fixture. The fixture placed one target exercise after a
capped first exercise page, one target path after a capped first path page, and
1,001 steps on one path. Direct reads proved each first response was capped at
1,000 rows. The real public Wellness core still presented those partial answers
as complete:

```text
RuntimeError: capped practice catalogue omitted server-held rows: exercise_rows=1000 want=1001 result={'exercise_rows': 1000, 'path_rows': 1000, 'target_exercise_present': False, 'target_path_present': False, 'target_path_step_rows': 1000, 'target_step_present': False}
```

The failing evidence is `/home/ubuntu/practice-catalog-prefix.log`, SHA-256
`3f2be5f439ad5a6e0ed901af0dca20a921dfb2d1695c03e6073dbab82e4b4f57`, final
`rc:1`. This was synthetic data in disposable loopback containers. A separate
direct fixture probe also established the root embedded-resource behavior:
`PGRST_DB_MAX_ROWS=1000` capped `portal_path_steps` embedded under
`portal_paths` at 1,000 rows.

## Root cause

`fetch_exercises` read `portal_exercises` as one response. `fetch_paths` read
`portal_paths` as one response and embedded `portal_path_steps` inside it.
PostgREST can cap each response independently of the client's intent, and the
embedded step collection was itself capped. The core therefore omitted
catalogue exercises, catalogue paths, and path steps without any error, even
though practice reads are online-only and the member was not told the catalogue
might be incomplete.

## Correction

The Supabase adapter now reads all three catalogue tables as UUID-keyed keyset
collections. Completion is only an empty page; a smaller non-empty page is
never assumed to be the end because a server-side cap can be below any client
constant. Exercises are sorted locally by category/id after the complete read,
preserving the catalogue's category presentation deterministically. Paths are
sorted locally by created-at/id after the complete read, preserving the
catalogue's creation order deterministically.

Path steps are no longer embedded in the path response. They are read as
their own complete UUID-keyset collection, validated, grouped by `path_id`, and
attached to their paths. A malformed id/timestamp or a duplicated page row
fails closed with a server/pagination error rather than presenting partial or
repeated catalogue data. The public API and bindings do not change.

The repository-owned PostgreSQL/PostgREST harness now stages the capped
exercise, path, and embedded-step fixtures and proves that the real public
core returns all 1,001 exercises, all 1,001 paths, and all 1,001 steps on the
step target path.

## Regression evidence

The standalone fixed-tree disposable probe ended `rc:0` and printed:

```text
wellness practice-catalogue pagination probe: {"direct_embedded_step_rows": 1000, "direct_exercise_rows": 1000, "direct_path_rows": 1000, "exercise_rows": 1001, "path_rows": 1001, "target_exercise_present": true, "target_path_present": true, "target_path_step_rows": 1001, "target_step_present": true}
```

Its evidence is `/home/ubuntu/practice-catalog-live.log`, SHA-256
`3c5646a208e163e316e22e6882297361091f7777d37c9ee9c3bea1a3c81f8e15`.

The repository-owned real PostgreSQL/PostgREST member-row harness passed with
the same exact catalogue result:

```text
wellness core practice-catalogue pagination probe: {"direct_embedded_step_rows": 1000, "direct_exercise_rows": 1000, "direct_path_rows": 1000, "exercise_rows": 1001, "path_rows": 1001, "target_exercise_present": true, "target_path_present": true, "target_path_step_rows": 1001, "target_step_present": true}
```

It also re-ran the existing member-row concurrency, conflict-resolution,
collection-pagination, path-enrolment pagination and active-path evidence. The
log is `/home/ubuntu/practice-catalog-member-live.log`, SHA-256
`f6e97e19a9eab116cc4615f5ee5a9670bc403399b57766e9911e632cee172a65`, final
`rc:0`.

Focused loopback transport regressions prove that exercise pages advance by
id, path pages complete before created-at ordering, steps are read separately
rather than embedded, duplicate step rows fail closed, and malformed path
creation timestamps fail closed. The focused evidence is
`/home/ubuntu/practice-rust-focused.log`, SHA-256
`934b77eaf9d8fdef5f3d9f844588e4880e7576c1c30e9e5f193cb698cbedb765`; 4/4
focused tests passed, `rc:0`.

## Mutation evidence

`/home/ubuntu/practice-catalog-mutations.log`, SHA-256
`469b57f51d660233e9669e2fe8f996e61e803455df6b0fe8a078e5bbeb6edc4a`, ends
`detected:4/4`, `restored control rc:0` and `rc:0`. The injected defects were:

- treating the first capped exercise page as complete;
- treating the first capped path page as complete;
- dropping separately read path steps instead of attaching them;
- accepting a duplicated page row instead of failing closed.

`supabase.rs` was restored byte-for-byte after the mutations; the printed
restored and original SHA-256 values are both
`ac76ecdb7879abb238cd97f5b689a6436f80509f0b38ba12f06f511992e2e840`.

## Static, Rust and documentation evidence

- Static contracts: `/home/ubuntu/practice-static.log`, SHA-256
  `0a08021752c21a176845b9c200e1c388c6a8a9de3542fccec9a544aedde21f33`;
  50/50 passed, `rc:0`.
- Strict Rust evidence: `/home/ubuntu/practice-rust.log`, SHA-256
  `a2227e2075c49811c573a29f575de6f1fbdbc828e61d14b344e180fe1d347547`;
  `cargo fmt --all --check`, strict Wellness Clippy, and 463 Wellness core
  tests passed, `rc:0`.
- The first focused malformed-timestamp regression was itself incomplete
  because its fake transport did not supply the empty final page needed before
  row validation ran. It was corrected and rerun; no product assertion was
  weakened. The first strict Clippy attempt also caught one test-style
  integration defect (`assert_is_empty`); the assertion was rewritten without
  weakening it and the strict evidence above is the corrected rerun.
- Documentation validation with this validation record present:
  `/home/ubuntu/practice-docs-final.log`, SHA-256 `b07aab49f1fcb7523b827a2d689c2a5bfb1933d722bac7db92202fd07c17961c`; 372 Markdown files
  clean, `rc:0`.

Canonical full gates passed: `/home/ubuntu/gates-0207.log`, SHA-256
`24f048b0802b76a9f9d1d8bbf42045a1d4e72c396b82ebe1668141cd8b181d80`, ends
`== all gates passed`, `rc:0`. An earlier full-gates attempt stopped during a
WebAssembly build because the VM disk was exhausted before the run completed;
that infrastructure failure is preserved as
`/home/ubuntu/gates-0207-diskfail.log`, SHA-256
`77c4a7644682885b40b9bfd572e8b7192f43681a888552c0305ac7e1b95bbf69`. Unused
Docker artifacts were removed, no assertion or implementation was changed for
that infrastructure failure, and the same canonical gates were rerun cleanly
as the successful evidence above.

## Boundaries

This is real-public-core, disposable PostgreSQL/PostgREST evidence with
synthetic rows. It is not hosted Supabase evidence, production deployment
evidence, a production migration, physical-device evidence or access to real
member data. It does not claim server-side verification/race resolution of
path-step writes or lifecycle transitions. The practice catalogues remain
online-only server reads. No merge or deployment is authorized.

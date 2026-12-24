# Validation 0205: Wellness active-path server authority

Date: 2026-12-23
Status: locally validated; controlled CI pending

## Scope

This validation covers Wellness's documented rule that a member has one active
growth path at a time. It does not redesign path-step progression, member-facing
error copy, exercise/path catalogue paging, or the online-only practice model.

## Reproducible failure

Before the correction, a disposable PostgreSQL/PostgREST fixture applied the
real migrations and made two authenticated member writes for active enrolments
in two different paths. Both writes were admitted:

```text
RuntimeError: two different active paths were admitted for one member: first_status=201 second_status=201 active_state=2|3d13226c-58a7-4687-843f-0c7dd196522d,3fcd5955-ebab-4d4b-baa0-a27c24ec22fd
```

The failing evidence is `/home/ubuntu/active-path-prefix.log`, SHA-256
`894d980a2f2d49dfef1a4785bcb950178bfb6a4a4885560a8627244d159f9b99`, final
`rc:1`. This was synthetic data in disposable loopback containers.

## Root cause

The server's original partial unique index was scoped to
`(user_id, path_id) WHERE status = 'active'`. That enforced only one active
enrolment in the same path. The product rule is stronger: one active path per
member. The core's fresh read before `start_path` is a useful pre-check, but it
cannot be the verdict because two devices can both read before either write is
committed. A direct or retried write can likewise bypass the fresh-read order.

## Correction

A new forward-only migration,
`20261223010000_one_active_path_per_member.sql`, creates the correct partial
unique index on `(user_id) WHERE status = 'active'` and drops the redundant
narrower index. PostgreSQL therefore rejects a second active enrolment even
when writes race or a client behaves incorrectly. Finished and dropped
enrolments remain history and do not block a later active path.

The migration intentionally does not rewrite existing duplicate active
enrolments. If the index cannot be created on an existing database, those rows
are real data corruption and choosing which progress to keep is an explicit
product/data-remediation decision. This validation does not invent that
decision and does not apply a production migration.

Regressions were added at two levels:

- `active_path_server.test.sql`, run by the Wellness disposable SQL suite,
  proves sequential refusal, dropped-path reuse and per-member scoping;
- `member_row_sync_postgrest.py` now proves authenticated PostgREST sequential
  and concurrent writes, including the exact unique-constraint response and
  dropped-then-restarted lifecycle.

The wiki was corrected in the same change: the server index is the race
verdict, and the practice methods document their online errors. Investigation
also exposed two stale wiki facts about `finished_at`: the finish write, not
the server, carries that timestamp, and the current core does not reopen a
finished path.

## Integration evidence

The standalone fixed-tree disposable probe ended `rc:0` and printed:

```text
wellness active-path server-authority probe: {"concurrent_accepted": 1, "dropped_then_restarted": true, "exactly_one_active_after_race": true, "second_active_refused": true, "sequential_active_rows": 1}
```

Its evidence is `/home/ubuntu/active-path-live.log`, SHA-256
`45363a9301b7a880d33705538df2ae72bec9f63156d8672110ea31fcb6aa4f9e`.

The repository-owned real PostgreSQL/PostgREST member-row harness passed with
the same exact active-path line. It also re-ran the existing member-row
concurrency, conflict-resolution and collection-pagination evidence. The log
is `/home/ubuntu/active-path-member-live.log`, SHA-256
`31d8beeee2386c61ffec2e5b5bc77c302fd55f6f54c3672b106ea3bab7d9c486`, final
`rc:0`.

The PostgreSQL 18 disposable SQL suite applied the final migration ordering
and passed every `.test.sql` suite plus the existing concurrency probes:
`/home/ubuntu/active-path-sql-final.log`, SHA-256
`e35d5c9322440b3c78311c4b8e374b300489ba33035b1c0767c4f00714a51e53`, final
`test:db passed`, `rc:0`.

## Mutation evidence

`/home/ubuntu/active-path-mutations.log`, SHA-256
`d9db5519cacf567525c33eb92fdbdf9fac190318c202f7794406938ae4cc927f`, ends
`detected:2/2`, `restored control rc:0` and `rc:0`. The injected defects were:

- restoring the too-narrow `(user_id, path_id)` active index;
- removing the partial `status = 'active'` filter so dropped history wrongly
  blocked a later path.

The first corrected mutation harness expected the wrong failure label and
reported `NOT DETECTED` even though the probe had failed for the expected
reason. That observability defect was corrected and the full mutation run was
repeated against the restored tree.

## Static and documentation evidence

- Static contracts: `/home/ubuntu/active-path-static.log`, SHA-256
  `95c37b75781181dfd2bea604fd6920da2fa4e169dd1c9d486428aaa77269e719`;
  48/48 passed, `rc:0`.
- Wellness migration contracts:
  `/home/ubuntu/active-path-migration-contract.log`, SHA-256
  `d1a8bc7e41f00391089be69d2476b0ac688af280dc79280b2ed2589cbe796708`;
  2/2 passed, `rc:0`.
- Documentation validation with this validation record present:
  `/home/ubuntu/active-path-docs-final.log`, SHA-256
  `4985774c44eca78c718ac55f0a3b4b2514a492fb831ce305a6aadd48310f1e43`; 370 Markdown files clean, `rc:0`.
- Canonical full gates: `/home/ubuntu/gates-0205.log`, SHA-256
  `491a1ff274b99bffc79933377f861fabbccc4cacea41e4bbcc3cdf8c56c293ec`;
  final lines `== all gates passed` and `rc:0`.

## Boundaries

This is disposable PostgreSQL/PostgREST evidence with synthetic rows. It is not
production deployment evidence, a production migration, access to real member
data or a physical-device test. The racing writer currently receives the
database's exact unique-constraint refusal; no member-facing copy decision or
domain-specific error presentation is claimed here. This validation does not
claim server-side verification of step-completion semantics, nor complete
paging of the practice catalogues/enrolment reads. No merge or deployment is
authorized.

Controlled CI evidence remains to be recorded.

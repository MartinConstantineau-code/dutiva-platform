# Validation 0201: Wellness check-in/day-mode conflict-resolution evidence

Date: 2026-12-23
Status: implemented; canonical gates passed

## Scope

This validation covers the technical prerequisites for resolving Wellness
check-in content conflicts and independent day-mode conflicts. It proves that
a conflicted device keeps authoritative resolution evidence beside the local
version, that accepting the server copy is device-local reconciliation rather
than a network mutation, that keeping local work deliberately rebases that
exact version as a new operation, and that the independent column group is not
erased or misreported.

It also covers three defects discovered while validating that prerequisite:
schema-version drift after adding the encrypted-vault migration, conflicts
older than the ordinary 84-day pull window missing resolution evidence, and
authoritative content/mode clears that leave no shared physical row. The live
server drill exposed a fourth defect in the conditional upsert itself: the
proposed insert omitted the preserved day mode, so a valid content clear could
violate `portal_checkins_something_logged` before PostgreSQL reached the
conflict-update path.

This is not member-facing conflict-resolution UX, a production migration, a
production deployment, or authorization to merge, deploy, activate hosted AI
or change privacy policy.

## Reproduction

The initial pre-fix probe reproduced the missing primitives directly:
conflicted check-in content and day mode were visible, but no core, facade,
binding, migration, or live-harness resolution primitive existed:

`/home/ubuntu/checkin-resolution-prefix.log`
SHA-256: `074a8a31ed72334f66243c34f8e13e4f6b3a9cdce9a6edb14516defbb18c722e`

After the first vault migration was added, the live drill reproduced encrypted-vault reopen failure `Store("schema_newer_than_app")`:

`/home/ubuntu/checkin-resolution-schema-failure.log`
SHA-256: `59fafe8c9333198cf4907875bdb98de30468f2fac6ce48910684c4be74b81d37`

The out-of-window regression initially failed with `InvalidCheckin`: a visible
conflict older than the ordinary 84-day window had no authoritative copy to
resolve:

`/home/ubuntu/checkin-resolution-outwindow-prefix.log`
SHA-256: `5d9cd47c18185f91e4ec7a83b9d9a005369cd3852cabb0a1db0c02a6eb2b7cc2`

The absent-row regression initially left the clean independent day mode as
`Some("steady")` after the server admitted both a content clear and a mode
clear that removed the shared physical row:

`/home/ubuntu/checkin-resolution-clear-prefix.log`
SHA-256: `e1b086c311d7e529f230d3ad542095864bcf08bd8a989a744fb8146ca7ac6e74`

The live drill then reproduced the server upsert defect as SQLSTATE `23514`.
Focused SQL evidence reproduced the same root cause before the correction and
proved the corrected function afterward:

`/home/ubuntu/checkin-resolution-clear-sql-evidence.log`
SHA-256: `732d50b10b1e7daf92994530d305de96a3d3b6b5bc24c44873feec11959215a4`

## Root causes

1. The conditional-write work preserved refused local content and day-mode
   groups but did not retain the server's post-refusal values as device-local
   evidence. Without the server-issued revision and value, use-server could
   not be distinguished from a network overwrite and keep-local could not
   name the correct compare-write base.
2. The vault schema version was manually maintained separately from the
   migration list. Adding migration 0080 without a matching manual bump made
   newly migrated vaults look newer than the application that created them.
3. Pulls read only the 84 newest physical rows and states. A conflicted row
   outside that window stayed visible locally but could never refresh the
   authoritative copy needed by the resolution primitives.
4. Check-in content and day mode are independent column groups sharing one
   legacy physical row. Once both groups are cleared on the server, there is
   no physical row to copy. Absence plus a server-issued revision is therefore
   meaningful authoritative state, not missing evidence.
5. PostgreSQL validates the proposed `INSERT` row before applying
   `ON CONFLICT`. The content upsert omitted `day_mode` from that proposed
   row even though the conflict-update path correctly preserved it; a valid
   content clear over a mode-only row therefore failed the
   `portal_checkins_something_logged` constraint before update preservation
   could run.

## Corrections

Migration 0080 adds hidden device-local copy fields for the independent
content and mode groups. They are resolution evidence only: they are not
rendered as extra check-ins, are not written back implicitly, and are cleared
when the exact local operation is admitted or explicitly reconciled.

`SCHEMA_VERSION` is now derived from `MIGRATIONS.len()`; adding a migration is
the only schema-version change. A reopen regression covers a migrated vault.

Conflicted days are included in targeted PostgREST row/state reads even when
outside the ordinary window. The targeted read is synchronization evidence,
not widened ordinary retention: once both conflicts are resolved, ordinary
pruning may remove the out-of-window local row again.

A server state row with a server-issued revision but no physical row is now
treated as authoritative absence. Clean independent content or mode groups
clear locally and may remove the empty shared row; conflicted groups are not
overwritten and instead keep hidden evidence of the authoritative empty value.
Use-server accepts that evidence device-locally. Keep-local mints a new
operation over the exact server-issued base revision.

The forward-only server migration
`20261223000000_checkin_content_clear_upsert.sql` corrects the conditional
upsert's proposed insert so it carries the existing independent day mode while
still leaving the conflict-update column list content-only. Already pushed
migration content was not edited.

The Flutter bridge and UniFFI surfaces expose the four resolution primitives
in the same commit, with generated code regenerated. The probe exposes direct-day reads, content clearing, and all four resolution operations for the live
harness. Wiki synchronization, store and core API documentation were updated
with the implemented behavior.

## Regression evidence

Implementation patch before this validation record:

- `/home/ubuntu/checkin-resolution-0201.patch`, SHA-256 `589845c0275038262dcdb5362c54dfb54f9c147fb12a4e4935b95f60ffa12d57`.

Schema regression evidence:

- `/home/ubuntu/checkin-resolution-schema-fix.log`, SHA-256 `221389b9f7f309c4c11b0110545d03d7bac7b78341e452691f1fa1117e805429`: `migrated_vault_reopens_at_current_schema` and `migrations_are_idempotent` each passed 1/1.

Out-of-window regression evidence:

- `/home/ubuntu/checkin-resolution-outwindow-core.log`, SHA-256 `d04971dcd8a64970a7d29345262a602864d3537ae40800e87520a127451dc293`: `checkin_resolution_reads_a_conflict_outside_the_recent_window` passed 1/1.

Absent-row/content-clear regression evidence:

- `/home/ubuntu/checkin-resolution-clear-focused.log`, SHA-256 `51b1f620402e291e20eb97e63850241646f9e3d5896aba9dc8194e56270a96cb`: `checkin_resolution_reads_an_authoritative_content_clear_when_the_row_is_gone` passed 1/1.
- `/home/ubuntu/checkin-resolution-clear-content-focused.log`, SHA-256 `3374ba7a7e316428bb4c2ab8c2bdef8fe538aeccae3af253b36dceed606f1c63`: `checkin_use_server_resolution_accepts_an_authoritative_content_clear` passed 1/1.

Strict Rust evidence after the final corrections:

- `/home/ubuntu/checkin-resolution-rust.log`, SHA-256 `ee93d6eb6bd4a5c9ee38ef35c6900a54f3defa5dda39e9d16bf0faa2bc3faa01`: formatting, strict clippy, bridge/UniFFI compilation, static contracts and nine exact focused tests passed. An earlier evidence command used unqualified names with `--exact`, selected zero tests, and was not counted; the corrected fully qualified evidence above is the evidence of record.

Disposable PostgreSQL/PostgREST integration evidence:

- `/home/ubuntu/checkin-resolution-live-postgrest.log`, SHA-256 `0854e747ec3893da7b373f5a18d4e284d48767ef364eaf2cb50aa17ad5ed5f19`; exit `rc:0`. Exact proof lines:

```text
wellness core check-in conflict-resolution probe: {"authoritative_mode_clear": true, "content_keep_local": true, "content_keep_local_state": "1|3", "content_use_server_state": "4|2", "content_use_server_without_network_mutation": true, "mode_clear_state": "<none>|2", "mode_keep_local": true, "mode_keep_local_state": "full|3", "mode_use_server_state": "steady|2", "mode_use_server_without_network_mutation": true}
wellness core absent-row check-in conflict-resolution probe: {"clean_mode_cleared": true, "content_state": "<none>|2", "day": "2026-11-21", "mode_state": "<none>|2", "use_server_content_clear": true, "use_server_without_network_mutation": true}
wellness core out-of-window check-in conflict-resolution probe: {"content_state": "5|2", "day": "2025-01-01", "mode_state": "<none>|2", "ordinary_retention_not_widened": true, "outside_recent_window": true, "use_server_cleared_mode": true, "use_server_content": true}
```

The `|2` and `|3` suffixes are exact server operation counts. They prove that
use-server reconciliation performed no network mutation and that keep-local
was admitted once as a deliberate new operation. The out-of-window proof also
asserts that ordinary retention was not widened.

Mutation evidence:

- `/home/ubuntu/checkin-resolution-mutations.log`, SHA-256 `b56febc210824c4dda0bae2c721f66fe7c12c0cbc59b726770eff5d9d1191fb4`; 9/9 detected: content-copy capture, use-server clearing the refusal, keep-local using the authoritative base, authoritative-clear value handling, independent-group preservation, absence application, absent-content evidence, out-of-window targeted reads, and derived schema versioning. Mutation testing exposed evidence-observability weaknesses in the harness and tests; those were corrected and the evidence rerun rather than weakening assertions.

Static, migration and binding evidence:

- `/home/ubuntu/checkin-resolution-static-all.log`, SHA-256 `71b474d96a26f92bd4632cb72bd94d4cd1f65d0fa5ec2205182098798f6defe9`: 44/44 static contracts passed.
- `/home/ubuntu/checkin-resolution-migration-contract.log`, SHA-256 `fc5b81559866396afc49f94ecbca784f05b65309bdb63eec96c4c4832d02e0d8`: Wellness migration-contract and SQL scanner checks passed.
- `/home/ubuntu/checkin-resolution-product-features.log`, SHA-256 `056cb02b4860202b6e09cfc33a5b2de11b9447759beec69ff911d8fcfcbeb37c`: product feature composition checks passed.
- `/home/ubuntu/checkin-resolution-uniffi-build.log`, SHA-256 `2ed7e4cf36a6866b513f6682368c7486e7906851df1f11b17c702d8af47850dd`: UniFFI compilation passed.
- `/home/ubuntu/checkin-resolution-kotlin.log`, SHA-256 `a447d78d58c03820079526ee71111527205dde57f9db66a3a3dfa0d19d50c9e3`: 33 Kotlin/JVM tests passed against the regenerated UniFFI surface with `--rerun-tasks`; an earlier up-to-date invocation was not counted.
- `/home/ubuntu/checkin-resolution-swift.log`, SHA-256 `2bc4d889ed054e354e99df2a40f3fa4b1efdaf3a655747b917f0fd42f6fb2148`: 33 core Swift tests passed, plus 6 token tests.
- `/home/ubuntu/checkin-resolution-flutter-analyze.log`, SHA-256 `293b02cc19e41ed65f8d8bbc41d78eae1864b9bacf69b426fc058ae63274537c`: no Flutter analysis issues.
- `/home/ubuntu/checkin-resolution-dart-format.log`, SHA-256 `294371e70005d4192b07ddf9b4c4b78e268a7aee3cb1392a25a3e583c86c235f`: 58 Dart files checked with zero changes required.

Validation also corrected evidence-process defects before closure: the probe
now reads a conflicted day directly instead of relying on the 84-row recent
list, the Kotlin command forces test execution, and strict test selections use
fully qualified exact names. These corrections preserve rather than weaken the
behavioral assertions.

## Full gates

Canonical `tool/gates.sh` passed end to end, including strict Rust checks,
product feature composition, dependency security, WASM/native/binding checks,
Flutter application and package suites, browser matrices, documentation checks
and the required Linux native runtime drill:

- `/home/ubuntu/gates-0201.log`, SHA-256 `7c4e96d7acac9fb22889b05a2a7f317d1836b1573504e5f67f784d6399121665`; ended `linux native runtime: passed`, `== all gates passed`, `rc:0`.

The gate run changed only the executable bit of
`packages/dutiva_bridge/cargokit/run_build_tool.sh`; that mode noise was
restored and is not part of the correction.

Final documentation validation is clean across 366 Markdown files:
`/home/ubuntu/docs-0201.log`
SHA-256: `b28664d64481c8e644dff0e1af81dd9c1635ce220902b182664662cd740e5716`

## Boundaries

This is device-local encrypted-vault, binding, SQL and disposable
PostgreSQL/PostgREST integration evidence. It is not physical-device evidence,
production deployment evidence, a production migration, or member-facing
resolution UX. The exact Wellness conflict-resolution design remains undecided
and must not be inferred from these primitives. No merge or deployment is
authorized.

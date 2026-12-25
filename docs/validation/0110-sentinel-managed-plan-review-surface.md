# Validation 0110: Sentinel managed-plan review product surface

Date: 2026-12-19
Status: disposable PostgreSQL/PostgREST validation; no production migration,
deployment, device agent, approval action surface, command admission, execution
or merge

## Evidence gap and reproduced failure

Validation 0109 exposed only the backend read model. Until this slice the
product core had no public managed-plan review method, no Flutter bridge or
UniFFI surface for it, and no asset-screen review card. The first strict core
regression reproduced that boundary as a compile failure:

```text
error[E0599]: no method named `sentinel_managed_plan_page` found for struct
`sentinel::SentinelCoreRef<'_>`
```

The slice also needed to prove that a client does not trust PostgreSQL/PostgREST
JSON merely because it parses: approval binding review requires exact target,
operation, parameters, policy version and temporal evidence, with malformed or
tampered evidence failing closed before a thin UI renders it.

## Implemented correction

The Sentinel core now exposes
`sentinel_managed_plan_page(asset,before_epoch,before_id,limit)` on its owning
product facade. It is online and owner/admin-only before network. It sends the
active organization, validated UUID asset and exact cursor halves to migration
0063's bounded RPC, treats the server's non-enumerating null as `not_found`,
and strictly validates the answer before returning typed records.

Validation covers:

- exactly ten reviewed page keys and 24 reviewed row keys;
- read version, tenant, asset, cursor and limit echoes;
- canonical UUIDs and positive microsecond epochs;
- newest-first `(created_at,plan_id)` ordering and exact next-cursor equality;
- bounded rows and no empty progress page;
- lowercase hexadecimal parameter bytes and their SHA-256 digest binding;
- the sole reviewed
  `DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-DROP-V1` parameter format;
- canonical LF-delimited text, exact `loopback_service_drop` operation and
  distinct nonzero canonical TCP service/management ports;
- approval consistency, including the rule that a review reservation is
  approval-linked evidence and cannot exist without that approval.

The core derives the operation and port fields so the UI stays thin. Unknown
or tampered shapes fail closed as `InvalidSentinel("bad_managed_plan_page")`.
The method remains database evidence only: not command admission, dispatch,
network delivery, device execution, rollback or connectivity proof.

The Flutter bridge and UniFFI adapter expose the same logical method and typed
records in the same change. Flutter generated code was regenerated with
`tool/gen_sentinel_bridge.sh`; UniFFI Kotlin/Swift code was regenerated from
the all-products `dutiva-uniffi` library. UniFFI conversion helpers are
product-feature gated so Invest and other non-Sentinel compositions still
compile independently.

Sentinel's asset screen now has a bilingual managed-plan review card
for owners/admins on server-admitted host/device assets. It shows the typed
operation and ports, capability/policy version, parameter format, exact plan
identifier and digest, plan/enrollment/grant/approval expiry, withdrawal,
review reservation and revocation facts. It pages strictly through the server's
cursor with **Show earlier plans**, recovers exactly from a malformed-server
failure through **Check again**, hides the surface from ordinary members and
unsupported/pending assets, and states that the rows are database review
records rather than command, network, device or rollback proof. No invitation
secret, token digest, auth user identifier, private key or device key is
rendered.

## Regression, mutation and integration evidence

Focused core validation passed:

- `managed_plan_review_page_is_exact_and_fail_closed`;
- `managed_plan_review_cursor_and_ordering_are_exact`;
- `managed_plan_review_page_is_admin_only_before_network`;
- 3 passed, 0 failed.

The exact-shape regression covers malformed and tampered page/row shapes,
forbidden auth-user keys, missing or incorrect digest, uppercase hexadecimal,
uppercase UUIDs, unknown parameter formats, invalid expiry/order/cursor echoes,
empty progress pages and an approval-less review reservation. The fake server
call payload was checked exactly.

Mutation sensitivity was demonstrated by weakening the approval/reservation
invariant so approval-less reservation evidence could pass. The focused test
failed exactly with:

```text
called `Result::unwrap()` on an `Err` value:
InvalidSentinel("bad_managed_plan_page")
```

The strict implementation was restored and the same focused suite again passed
3/3.

Live disposable validation used PostgreSQL 18, all real migrations, bare
PostgREST 14.1 behind the test-only `/rest/v1` adapter, synthetic tenant JWTs,
direct SQL fixtures and the real Rust core. No production project, member,
device or execution path was involved. The final current-tree run passed:

- `SENTINEL_LIVE_PLAN_PAGE_CORE_PASSED` through real PostgREST JWT enforcement;
- first-page pending-plan evidence and second-page approved/reserved-plan
  evidence through the typed core, including exact typed operation and ports;
- raw exact cursor traversal and forbidden-field absence;
- `SENTINEL_LIVE_REVOCATION_PASSED`,
  `SENTINEL_LIVE_OFFBOARDING_PASSED` and
  `SENTINEL_LIVE_AUDIT_EXPORT_PASSED`;
- independent audit verification of 12 rows as a genesis chain, terminal hash
  `f7e65caf299c0d2eb743f3763d5d5794c125052f634cc6ee4d43d2704d26174c`;
- `SENTINEL LIVE MANAGED PLAN READ PASSED` and
  `SENTINEL LIVE POSTGREST CORE PASSED`, exit 0.

Widget validation covered exact evidence rendering, dark/laptop display,
French copy, approval/withdrawn/reservation evidence, plan identity, parameter
format, plan/enrollment/grant expiry, cursor paging to the twenty-first row,
malformed-server failure and recovery, member hiding and no member-side plan RPC
call. The complete Sentinel Flutter suite passed 66/66 on the final UI tree.

Static/binding validation passed on the final generated binding shape:

- Sentinel `flutter analyze`: no issues;
- `tool/check_product_features.sh`: exit 0, including per-product native/WASM
  bridge composition and product-gated UniFFI composition;
- generated Kotlin bindings on the JVM: 33 passed, 0 failed;
- `packages/dutiva_l10n` Flutter tests: 49 passed;
- `dart run tool/gen_strings.dart --check`: up to date;
- `dart run tool/check_docs.dart`: clean (275 Markdown files).

## Completion evidence

The final current-tree live run and complete Sentinel widget suite passed as
recorded above. The first full-gates run exposed one process defect: the new
self-authored French strings had not yet been added to the generated review
catalogue. `dart run tool/fr_review.dart` regenerated `docs/review/french.md`
and `docs/review/french.csv`; no wording was changed by that regeneration. On
the final tree, Sentinel `flutter analyze` had no issues, the complete
`packages/dutiva_l10n` suite passed, generated strings and documentation checks
passed, and the full canonical `tool/gates.sh` run exited 0.

## Boundary

This closes only the review/read product surface. It does not implement or
authorize plan approval, withdrawal, review reservation, command admission,
dispatcher use, signed command transport, agent execution, rollback, production
migration/deployment, physical-device proof or release. Those remain separate
Gate E/C/D work.

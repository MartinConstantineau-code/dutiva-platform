# Validation 0105: Sentinel managed-enrollment status read model

Date: 2026-12-19
Status: disposable PostgreSQL validation; no production migration, deployment, device agent, execution or merge

> Later correction: validation 0106 reproduced one boundary error in this
> read model. A deletion-pending organization's live host still read
> `enrollable: true`; migration 0061 corrected it. Read this document as the
> migration-0060 evidence record, not the final status semantics. Validation
> 0107 later adds migration 0062's eighth `offboarded` field.

## Evidence gap and reproduced failure

ADR-0037 Gate E requires real enrollment and managed-control status surfaces
rather than fixtures. Before migration 0060 there was no administrator-safe
backend read model that could report enrollment/invitation lifecycle state
and the identifiers needed for withdrawal or cancellation without exposing
secrets or authority tables. The regression assertions were added first. The
pre-fix canonical Sentinel SQL run failed immediately at the new privilege
boundary because the function did not exist:

```text
ERROR: function "public.sentinel_managed_enrollment_status(uuid,uuid)" does not exist
```

## Implemented correction

Migration `0060_managed_enrollment_status.sql` adds
`public.sentinel_managed_enrollment_status(p_org,p_asset)`, a narrow
security-invoker wrapper over its private implementation. For an owner or
administrator it returns one reviewed object:

- `enrollable`;
- `enrollment_state`: `none`, `active`, `expired` or `revoked`;
- `enrollment_id` and `enrollment_expires_at` only while active;
- `invitation_state`: `none`, `outstanding`, `expired`, `withdrawn` or
  `consumed`;
- `invitation_id` and `invitation_expires_at` only while outstanding.

The object has exactly seven fields. It carries no invitation plaintext,
token digest, public or private key material, command parameters or execution
capability. Signed-out callers, ordinary members, foreign callers, the broad
service role and the dedicated verifier/dispatcher/exporter principals have
no access. Missing assets return null rather than becoming enumerable.

The wrapper and implementation are explicitly `stable`. The asset, newest
enrollment and newest invitation are read in one SQL statement with lateral
subselects, so those facts share one read-committed snapshot. This avoids
assembling a status from different committed instants.
The result remains database authority state only: it is not network, device,
agent, dispatch, rollback or execution proof.

## Regression and mutation evidence

The first implementation run failed only because the deliberate exposed-RPC
allowlist correctly rejected the new public function. The allowlist was then
updated deliberately; this was a reviewed API addition, not a weakened test.

The first fixture attempt also exposed that direct historical fixture inserts
could not use `service_role` because managed authority tables intentionally
deny that broad principal. The test now creates those time-shifted fixtures
as the migration owner inside disposable SQL; all product authorization
assertions still execute as `authenticated` callers.

The corrected canonical run passed:

- `bash tool/backend_checks_local.sh sentinel-sql`: passed with 1,155 `ok`
  assertion notices in the SQL output;
- exact empty status shape, exact seven-key boundary and stable wrapper/
  implementation volatility markers;
- signed-out, foreign, ordinary-member, missing-asset and unsupported-domain
  refusals;
- no token, token digest, public-key fingerprint, public key or parameters in
  the result;
- expired/revoked enrollment fixtures;
- expired/withdrawn invitation fixtures;
- outstanding invitation state, exact cancellation identifier, exact expiry
  and RFC 3339 JSON timestamp shape;
- consumed invitation state with no cancellation identifier;
- active enrollment state, exact withdrawal identifier, exact expiry and
  RFC 3339 JSON timestamp shape;
- revoked enrollment state after withdrawal with no withdrawal identifier;
- `MANAGED AUTHORITY RACE PASSED`;
- `MANAGED MIGRATION ROLLBACK PASSED`.

Mutation sensitivity was then checked by changing the active-enrollment branch
to report `expired`. The same canonical suite failed exactly at:

```text
FAIL managed status reports the active enrollment: got expired, want active
```

The implementation was restored byte-identically in that drill. A subsequent
review-only hardening change made the wrapper and implementation explicitly
`stable` and switched the comparison clock to `statement_timestamp()`; the
canonical suite was rerun after that final form. The timestamp transport was
also directly probed: PostgreSQL JSON emits values such as
`2026-12-19T20:01:02.123456+00:00`, which is RFC 3339 text accepted by the
client parsers, so no custom timestamp rewrite was introduced.

Independent Sentinel fixture validation also passed: Python 97/97, Node
64/64 and the Linux firewall laboratory 11/11 with zero skips. Static
migration-contract checks passed 4/4 and 2/2; documentation validation was
clean across 270 Markdown files.

`tool/gates.sh` was then run over the full repository. It completed with
`== all gates passed` and exit status 0, including formatting, Clippy, Rust
tests, dependency advisories/bans/sources, browser-core Clippy, Flutter
analysis/tests, generated-code checks, documentation checks, migration
contracts, PWA/voice/binding-pool checks and the real-Chrome browser speech
suite. That evidence is repository-wide; it does not change the narrower
backend boundary recorded below.

## Documentation corrections in the same change

`docs/wiki/Sentinel-App.md` now describes migration 0060 and the correct
0015–0060 inert boundary. The Sentinel integration handoff now counts the
eleven current native laboratory tests, references the 0015–0060 backend
chain, records this read model, and stops treating the already completed
cross-namespace external-network-loss drill as though no such drill existed.
It still correctly excludes physical/production external-network evidence and
independent observation outside that laboratory.

## Boundary

This is disposable PostgreSQL evidence for one backend read model. It is not
a product UI, Flutter/UniFFI binding integration, live PostgREST request,
production migration, deployed project, device enrollment endpoint, agent,
network proof, execution evidence or release authorization. Those remain
separate Gate E/C/D work.

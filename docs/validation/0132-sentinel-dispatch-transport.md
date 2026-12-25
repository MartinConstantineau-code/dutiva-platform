# Validation 0132: Sentinel disposable dispatcher transport

Date: 2026-12-20

## Scope

This validation connects two already verified laboratory boundaries without
turning either into production authority: the non-deployed authenticated
dispatcher-preflight endpoint now returns the exact signed command work package
it has already validated, and a disposable transport client carries that package
to the POSIX agent laboratory for its independent scope, signer-pin,
cryptographic and replay checks. The signed package in the live drill is the
version-2 exact loopback rollback validated in validation 0131.

## Reproduction and root cause

Before this slice, the endpoint internally loaded and validated the exact work
package, then discarded it and answered only:

```json
{"status":"verified_at_recheck","command_id":"..."}
```

A dispatcher therefore had no signed parameters, signature or device/signer key
material to transport. The first regression expectation for the exact `work`
object failed before implementation. The root cause was the preflight response
contract, not missing cryptographic validation.

Implementation also exposed a live-harness defect: `sentinel_live_fixture.sql`
applied migrations only through 0065 even though 0066, 0067 and 0068 existed.
The disposable harness is now fully migrated through 0068, and the Sentinel
migration contract test now requires both SQL validation harnesses to include
every migration file so this omission cannot silently recur.

Running the strict validation entry point exposed a second pre-existing harness
defect: the native suite executed and passed 18 tests, then
`tool/sentinel_validate.sh native` failed because its exact no-skip count was
still hardcoded to the pre-rollback count of 11. The strict count is now 18;
adding another native test must deliberately update that gate rather than
silently changing coverage.

## Implemented correction

The dispatcher endpoint still performs the same ordered database boundary:
distributed dispatcher ceiling, atomic first-dispatch claim or exact retry
reconciliation, exact work lookup, strict shape/key/canonical-signature
validation, and immediate execution-authority recheck. It now returns the exact
validated `work` object with `verified_at_recheck` only after that recheck
answers `ready`.

`tool/sentinel_dispatch_lab.py` is deliberately small laboratory transport
code. It:

- sends one bounded JSON POST carrying the internal dispatch secret;
- never follows a redirect while carrying that credential;
- reads at most 96 KiB;
- accepts only the exact top-level response shape, the requested command echo,
  the exact work fields, the exact signed-command envelope fields, and the
  requested tenant/command scope;
- returns `None` for refusal, redirect, malformed, oversized, missing, extra or
  cross-scope responses; and
- never executes the package and never treats the endpoint's serialized recheck
  as authority at a later execution instant.

The existing `DeviceKey.accept_command_work` boundary remains the consumer. It
independently requires matching device key material, enrolled tenant/asset/
enrollment scope, a tenant-scoped local signer pin, canonical cryptographic
verification and durable first-begin replay intent.

The disposable live harness now runs the real copied Deno
`sentinel-managed-dispatch` handler against real migrated PostgreSQL/PostgREST.
It signs and admits one exact version-2 rollback command, fetches the verified
work through the transport client, prepares exact laboratory drop state inside a
new Linux network namespace, executes the signed rollback, proves journal
closure, and proves exact retry cannot execute again.

## Regression evidence

- Canonical `bash tool/backend_checks_local.sh sentinel-deno` passed: 78 tests,
  99 steps, including the exact-work response contract and malformed-work
  refusals.
- `PYTHONPATH=tool python3 -m unittest tool/sentinel_dispatch_lab_test.py`:
  3/3 passed, covering exact response acceptance, correct request/body/secret,
  missing or tampered shapes, cross-tenant/cross-command envelopes, refusal,
  redirect and oversize responses.
- `python3 tool/sentinel_dispatch_mutation_test.py`: unmutated control passed,
  then 5/5 mutations were detected
  (`shape_validation_disabled`, `redirect_followed`,
  `envelope_shape_validation_disabled`, `cross_tenant_accepted` and
  `oversize_accepted`).
- Canonical `bash tool/backend_checks_local.sh sentinel-live` passed. The drill
  printed:

  ```text
  evidence dispatch_transport rollback_observed=true exact_claim_rows=1 duplicate_execution_refused=true
  SENTINEL LIVE DISPATCH TRANSPORT PASSED
  ```

  In that drill the wrong internal secret produced no work and no dispatch
  claim; two correct exact fetches returned exactly equal work objects while leaving
  exactly one database claim row; the fetched work executed the signed rollback
  to `observed`; a repeated process execution was refused because exact retry
  is not execution permission; and post-expiry identical work reconciled only
  as exact journal evidence.
- Canonical `bash tool/backend_checks_local.sh sentinel-sql` passed.
- `python3 tool/sentinel_agent_lab_test.py`: 68/68 passed.
- `bash tool/sentinel_validate.sh python`: 161/161 passed.
- `bash tool/sentinel_validate.sh node`: 64/64 passed.
- `bash tool/sentinel_validate.sh native`: 18/18 passed with zero skipped.
- `PYTHONPATH=tool python3 tool/sentinel_linux_firewall_lab.py`: 18/18 passed.
- `python3 tool/sentinel_migration_contract_test.py`: 5/5 passed, including
  complete migration coverage in both SQL validation harnesses.
- `python3 -m py_compile` passed for the changed Python harnesses, and
  `git diff --check` passed.
- Full `tool/gates.sh` passed.

## Boundary

This is authenticated disposable laboratory transport only. The shared dispatch
secret authenticates an internal dispatcher-service caller; it is not device
identity, customer authorization, execution permission or production transport.
`verified_at_recheck` is evidence only about a serialized database instant and
never proves network dispatch, device execution or later authority. Production
dispatcher service identity/credential custody, execution-channel routing,
verified TLS termination/deployment, installable or supervised agent behavior,
production rollback/uninstall, signer-pin provisioning/authenticated revocation
artifact distribution, compromise recovery, independent remote host
verification, deployment, migration application, merge and release
authorization remain open.

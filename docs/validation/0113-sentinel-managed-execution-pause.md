# Validation 0113: Sentinel emergency managed-execution pause control

Date: 2026-12-20
Status: disposable validation complete; no production migration, deployment,
device agent, command admission integration, dispatcher use, execution or merge

## Evidence gap

Migration 0046 audit work already protected emergency-pause
administration and exact retries as database evidence. However, the product
still had no administrator-only way to read the current pause state or use that
control through the owning core and clients. Before migration 0065, a
disposable PostgreSQL 18 probe through the schema at migration 0064 reproduced:

```text
ERROR: function public.sentinel_managed_execution_status(uuid) does not exist
```

A product control without a server-backed status read would have had to guess
or trust local state, which is not acceptable for an emergency authority
control.

## Implemented correction

Migration 0065 adds `sentinel_managed_execution_status`: a stable,
administrator-only read model returning only the exact organization, paused
state and first pause timestamp. Missing/foreign organizations and callers
without Sentinel administrator authority receive no tenant data. The public RPC
is a narrow security-invoker wrapper over the private implementation; broad
service, dispatcher, receipt-verifier, enrollment-verifier and audit-exporter
roles do not receive access. The existing pause mutation remains the only write path and its
audit rows still record database-flag evidence only.

The Sentinel core exposes `sentinel_managed_execution_status` and
`sentinel_managed_set_execution_paused`. The status parser is fail-closed: it
requires exactly the reviewed three keys, the exact lowercase organization
echo, a boolean paused state, a nonnegative integer timestamp or null, and
consistency between the paused state and timestamp presence. A null RPC result
means unauthorized/missing and maps to `not_found`; malformed shapes fail as
`bad_managed_status`. The mutation binds the exact active organization and
requested boolean, accepts only a server `true` result, and maps `false` to
`managed_state_changed`.

Flutter bridge and UniFFI expose the same logical methods and typed status in
the same change, with generated code regenerated and merged additions-only
where raw UniFFI output otherwise reintroduces formatting drift. Sentinel
Settings shows the emergency control only to owners/admins, requires explicit
confirmation before pause/resume, rereads server state after mutation, shows an
unavailable state instead of guessing, and states that pausing is database
authority only. It is not proof that any device stopped, rolled back, received
a network message or executed work.

## Evidence

Canonical disposable PostgreSQL 18 validation passed end-to-end on the final
tree: 1,231 `ok` assertions, zero `not ok`, the complete managed race and the
migration rollback suite. New regressions prove authenticated administrator
access; anonymous, ordinary-member, foreign, broad-service, dispatcher,
command-verifier, receipt-verifier, enrollment-verifier and audit-exporter
denial; explicit
stable volatility of wrapper and implementation; initial unpaused state;
paused state visibility; exact pause retry preservation of the first pause
timestamp; resume visibility; and exact resume retry behavior.

Focused core regressions passed 2/2 for exact RPC payloads, strict response
parsing, exact pause/retry/resume state handling, malformed responses, wrong or
uppercase organization echoes, inconsistent/missing/negative timestamps, extra
or missing keys, malformed mutation results, changed-state mapping and
admin-only-before-network behavior. Mutation sensitivity was demonstrated by
removing the paused/timestamp consistency check: the regression failed with
`Ok(SentinelManagedExecutionStatus { paused: true,
paused_at_epoch_microseconds: None })`; the strict implementation was restored
and the focused tests passed.

Final disposable PostgreSQL 18 + bare PostgREST 14.1 validation passed through
real JWT enforcement. The real core read the initial unpaused state, paused,
reread the preserved first timestamp after an exact pause retry, resumed,
performed the exact resume retry, and printed
`SENTINEL_LIVE_EXECUTION_PAUSE_PASSED`. The harness independently enforced the
exact audit outcome sequence
`paused>already_paused>resumed>already_resumed` and confirmed that a foreign
authenticated caller received no pause-status data. Markers included
`SENTINEL LIVE MANAGED EXECUTION PAUSE PASSED` and `SENTINEL LIVE POSTGREST
CORE PASSED`. The independently verified managed-audit export had 20 rows in a
genesis chain with terminal hash
`bbbcd5df60b82ada1e340a22eebfe49ad22ffc70037c31a5e24fcc91810b3e7d`.

Sentinel analysis had no issues. The complete Sentinel Flutter suite passed
71/71, including owner pause/resume confirmation, exact fake-core invocation,
bilingual unavailable copy and member hiding. Generated Kotlin bindings passed
on the JVM after compile and test execution; Swift generation completed, but no
Swift compile evidence is claimed because no Swift executable is installed in
this environment.

The generated French review catalogue was updated to 6,009 strings. The full
canonical `tool/gates.sh` run passed end-to-end on the final tree.

## Boundary

This completes only the administrator-facing emergency pause status/control
integration for database authority. It does not implement or prove command
admission integration, dispatch, network delivery, device stop, rollback,
execution, connectivity, uninstall, compromise recovery, production
credentials/TLS/WAF, deployment or release authorization. Future command
admission and dispatcher behavior must independently revalidate this pause and
the rest of current authority at every relevant serialized database instant.

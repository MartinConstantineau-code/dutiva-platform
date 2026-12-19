# Validation 0096: Wellness Mira device-calendar time zones

Date: 2026-12-19
Status: disposable synthetic validation; no production migration, deployment or merge

## Reproduced defect and root cause

Issue #3 requires historically correct Wellness date handling through travel,
DST and date-line cases. Native check-in days and new journal `local_day`
values are already captured on the device's current calendar, but Mira's
server context still interpreted "today" from the stored profile time zone
(or the Toronto fallback). The native core also did not tell the server the
device's current IANA zone.

The regression `mira-chat uses the device calendar zone carried by the
request for member dates` sent a valid request-zone value directly to the
real `mira-chat` handler with a loopback model provider. Before the fix the
provider prompt contained the stored-zone day:

```text
TODAY (member's calendar): 2026-12-19
```

when the device's valid request zone was already on `2026-12-20`. The exact
failure was:

```text
expected device day 2026-12-20 in prompt
```

Root cause: `mira-chat` had no validated request calendar zone and always
used `portal_members.timezone`; the native client never supplied the current
device zone. After travel, or for a member whose stored zone was unset or
stale, server chat/greeting/letter context could use the wrong calendar day
even though the device's rows were captured correctly.

## Implemented correction

- `mira-chat` accepts optional `timeZone` on chat, greeting,
  check-in-reflection and letter calls. It must be a valid IANA zone; a
  malformed or wrongly typed value is refused as `invalid_timezone` before
  context assembly or any provider call.
- A valid request zone is the effective member calendar zone for server
  context, member-day allowance boundaries and Mira's date-sensitive tools.
  The stored profile zone remains the compatibility fallback for clients
  that cannot supply one; Toronto remains the last-resort fallback.
- The native core now includes the device's current IANA zone, when the
  platform exposes one, in those four Mira calls. Fixed-offset-only platforms
  do not invent a zone.
- The Core wiki now records the request contract and fallback behavior.

No database schema, binding surface or public core API change was needed.

## Evidence

Pre-fix reproduction:

- the focused Deno handler regression failed with the stored-zone prompt day
  `2026-12-19` instead of the device request day `2026-12-20`, despite the
  request carrying a valid IANA zone.

Post-fix focused evidence:

- `deno test ... supabase/functions/mira-chat/timezone_test.ts` passed 2/2:
  the real handler/loopback-provider path used the request day in the actual
  provider prompt, and `+05:30` was refused before context or outbound model
  access;
- `cargo test -q -p dutiva-core --features wellness supabase::tests::`
  passed 16/16, including exact wire regressions proving chat, greeting,
  check-in-reflection and letter requests carry the device zone exposed by
  the host.

Broader evidence:

- `cargo test -q -p dutiva-core --features wellness` passed 396/396 counted
  tests, with one pre-existing ignored test;
- canonical `bash tool/backend_checks_local.sh wellness-deno` passed 84 tests
  (64 steps) and typechecked every Wellness edge entrypoint;
- `dart run tool/check_docs.dart` was clean across 261 Markdown files;
- `cargo fmt --all --check` and `git diff --check` passed.

## Full-tree verification

`tool/gates.sh` ended `== all gates passed`. The run included Rust format,
Clippy and the shared core suite, dependency-security scanning, WASM Clippy,
product-feature composition, Flutter analysis/tests, real-Chrome browser
speech checks, generated-catalogue checks, static backend contracts and
documentation validation.

## Boundaries

This proves request/context date selection in disposable synthetic handler
and core wire paths. It does not prove production deployment, physical-device
travel, browser timezone behavior on every browser, provider model behavior,
or merge readiness. No production data, provider, migration or deployment was
used.

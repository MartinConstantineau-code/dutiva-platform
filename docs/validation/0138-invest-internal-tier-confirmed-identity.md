# Validation 0138: Invest internal-tier confirmed identity

Date: 2026-12-20

## Scope

This validation closes the ADR-0036 internal-tier identity gap in Invest's
call, score and research-idea boundary. The internal tier now means the
deliberate admin grant or a current server-side auth identity whose
internal-domain address is confirmed. A bearer token's stale email claim is
not authority.

The evidence uses disposable PostgreSQL 18, PostgREST 14.1 and Deno edge
source with synthetic identities. It is not a Supabase project, production
deployment or member-data test.

## Reproduction and root cause

Before the correction, the focused Deno regression reproduced the edge
failure: an unconfirmed `staff@dutiva.ca` caller received `200` from the
`calls` action instead of the required `403` (`3 passed | 1 failed`).

Before the correction, canonical Invest SQL reproduced the database failure
after migrations through 0065 and after the existing 263 RLS enumeration
checks had passed:

```text
ERROR: FAIL: unconfirmed internal-domain holder reads no calls
```

The root cause was that two layers trusted different insufficient email
evidence. PostgreSQL's `invest_is_internal()` trusted the bearer token's
`email` claim. The edge helper checked only the email domain, while `caller`
discarded `email_confirmed_at`. Thus an invited holder with an unconfirmed
internal-domain address could reach tailored internal surfaces, and a stale
token could retain the internal tier after the server identity's address
changed. Migration 0010 had already required confirmation for the automatic
internal access grant, but migration 0037's call/idea predicate had not
carried that rule through.

## Implemented correction

Migration `0066_internal_tier_confirmed_identity.sql` redefines
`invest_is_internal()` as either:

- an `invest_access` admin grant for the current `auth.uid()`; or
- a current `auth.users` row for that user whose `email_confirmed_at` is
  present and whose current lowercase address ends in `@dutiva.ca`.

The JWT email is no longer consulted by that predicate. The admin grant
remains the deliberate operator exception.

The edge identity path now carries `email_confirmed_at` in `Caller`.
`isInternalDutivaAccount` accepts only a complete current auth identity with
both an internal-domain address and confirmation. Bearer actions, weekly
ideas and sweep classification pass the complete identity object rather than
only an email string. A missing or unconfirmed identity resolves external;
the safe side of the boundary.

`tool/backend_checks_local.sh invest-postgrest` now includes a dedicated
internal-tier PostgREST transport harness in addition to the existing
row-sync proof.

## Regression evidence

Canonical Invest SQL passed, including the new
`internal_tier_confirmation_test.sql` regression. The same run preserved the
existing realized-export, concurrency, Charter, erasure, memory-consent,
invite-claim and row-sync suites and ended `test:rls passed`; the RLS
enumeration still reported `263 checks, 0 failed`.

The new SQL regression proves:

- a manually invited but unconfirmed internal-domain holder reads no calls,
  scores, themes or idea cards and cannot write idea themes;
- a confirmed internal-domain holder reads exactly its own rows on those
  surfaces;
- after the server identity changes from `changed@dutiva.ca` to
  `changed@example.ca`, a bearer still claiming `changed@dutiva.ca` reads no
  internal rows; and
- an external-domain admin keeps exactly the deliberate operator exception.

Canonical Invest Deno passed: 332 tests, 0 failed, including the four new
`invest-ai/internalTier.test.ts` regressions for unconfirmed internal,
confirmed internal, confirmed external and admin identities, plus the
`invest-bot/internalTier.test.ts` proof that the unconfirmed identity cannot
apply an internal research idea. Entrypoint `deno check` also passed.

Canonical Invest PostgREST passed with both existing row-sync evidence and
the new internal-tier harness:

```text
invest row-sync PostgREST concurrency passed: exact retry/key conflict, device-order and never-present races, legacy direct delete/upsert compatibility, late/uppercase tombstones, RPC-delete/direct-create, merge/delete race, and real-core lost-response retry plus upsert/delete round trip
internal-tier PostgREST passed: unconfirmed=empty confirmed=own direct_call_write=refused stale_jwt=empty admin=own
```

In that live disposable PostgreSQL/PostgREST transport proof:

- the unconfirmed internal-domain bearer received empty result sets for
  calls, scores, themes and idea cards;
- the confirmed internal-domain bearer read exactly its own synthetic call,
  score and theme;
- even the confirmed internal bearer could not insert a call verdict
  directly, and no `HACK` row reached PostgreSQL;
- the unconfirmed bearer could not write an internal idea theme;
- after a server-side email change, the same stale internal-domain bearer
  read no internal rows; and
- the external-domain admin retained only its deliberate exception.

`python3 -m py_compile` passed for the new live harness.

## Boundary

The disposable PostgREST fixture proves the direct REST and RLS boundary with
locally signed synthetic JWTs. It does not prove Supabase/GoTrue production
token issuance, production auth settings, hosted provider behavior,
production migration, deployment, merge or release.

The validation closes the confirmed/stale internal-identity defect. It does
not close every remaining ADR-0036 acceptance item: broader clause-by-clause
end-to-end evidence, rollout review, export timezone semantics, physical
device/browser coverage and any founder policy decisions remain separate
work.

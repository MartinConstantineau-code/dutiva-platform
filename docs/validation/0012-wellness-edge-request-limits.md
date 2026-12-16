# Wellness edge request-body limits — 2026-12-16

This is regression evidence for implemented edge-memory boundaries. It is
not hosted-provider activation, production-provider integration evidence or
production deployment evidence.

## Defects reproduced and confirmed

`portal-account`, `portal-embed`, `community-submit` and
`community-review` parsed request JSON without an outer byte ceiling. Their
inner product rules did not bound the JSON document itself: irrelevant
padding could make the envelope arbitrarily large while the useful fields
remained small and valid.

Before the correction, both account/embed handlers parsed padded
1,048,586-byte envelopes and continued to ordinary authentication:

```text
portal-account 401 {"error":"unauthorized"} bytes 1048586
portal-embed 401 {"error":"unauthorized"} bytes 1048586
```

The community endpoints parsed only after member/staff authentication, so
the same unauthenticated fixture did not reach their parser. The defect was
nevertheless present for authenticated members and staff: after those checks
they used the same unbounded `req.json()` pattern for envelopes whose
legitimate content is short text, ids and routing fields. Media bytes were
never legitimate JSON input; they use storage.

## Correction

All four endpoints now use Wellness's existing bounded streaming JSON reader
with a 64 KiB outer transport ceiling. Legitimate bodies carry operation or
source ids, actions, short member/staff text and small routing fields. This
is not a new post-length, appeal-length, indexing or erasure policy.

Declared numeric length and actual streamed byte count are both enforced; a
false small length cannot stream past the ceiling. Over-limit input returns
413 `request_too_large` before authentication, member/staff lookup,
database work or model/provider work. Malformed JSON, JSON null and JSON
arrays retain the endpoints' existing empty-object validation behavior
rather than risking property access on a non-object.

`community-submit` and `community-review` now keep their testable handlers
in `handler.ts`; each `index.ts` is only the thin `Deno.serve` adapter. This
makes the transport boundary executable in regression tests without starting
a server as a test side effect.

## Evidence

Focused Deno validation passed 16/16 tests across the four endpoints:

- declared over-limit refusal before authentication;
- exact-ceiling envelopes reaching ordinary authentication rather than the
  transport refusal;
- false-small streamed-length refusal;
- malformed/null/array input staying on ordinary authentication validation.

Canonical `tool/backend_checks_local.sh wellness-deno` validation passed
55/55 test files (57 steps) and type-checked every Wellness edge
entrypoint, including the refactored community endpoints. Full
`tool/gates.sh` evidence is recorded with the commit evidence.

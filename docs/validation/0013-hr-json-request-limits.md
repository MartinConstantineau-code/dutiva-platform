# HR/Careers and Sentinel-probe JSON request limits — 2026-12-16

This is regression evidence for implemented edge-memory boundaries. It is
not hosted-provider activation, production-provider integration evidence or
production deployment evidence.

## Defect reproduced and confirmed

Every HR/Careers edge endpoint that accepted JSON used the unbounded
`req.json()` request-body parser. The same pattern remained in Sentinel's
secret-authenticated operator smoke endpoint, `sentinel-probe`. Irrelevant
padding could therefore grow an otherwise ordinary JSON envelope far beyond
its legitimate fields, costing edge memory before product validation ran.

The unauthenticated HR beta-signup endpoint gave direct pre-fix evidence.
A padded 1,048,587-byte JSON object with no legitimate signup fields was
parsed completely and reached ordinary field validation:

```text
POST create-beta-signup → 422
{"error":"A valid email address is required.","field":"email"}
```

Most other HR endpoints authenticate before parsing; unauthenticated large
input already stopped at authentication. The defect still remained for
authenticated members, organization staff, internal service callers and the
public endpoints that did parse first.

## Correction

HR/Careers now has a shared streaming JSON reader in
`backends/hr/supabase/functions/_shared/httpBody.ts`. It enforces both the
declared numeric `content-length` and the actual streamed byte count. A
false small length cannot stream past the ceiling.

Endpoint ceilings are transport memory ceilings, not product input policy:

- `advisor-chat`: 32 MiB, room for four image data URLs at the existing
  7,000,000-character cap plus bounded extracted document text and routing
  fields;
- authenticated/public support tickets and staff replies: 128 KiB, room for
  the worst UTF-8 encoding of existing 20,000-character text plus fields;
- support analytics batches: 256 KiB, room for at most fifty small events;
- other HR/Careers JSON endpoints: 64 KiB for ids, actions, checkout or
  integration choices, bounded operational text and small routing fields;
- `sentinel-probe`: 64 KiB for one asset id and check kind.

Over-limit input is 413 `request_too_large`. Endpoints that already treated
malformed JSON as an empty object keep that behavior; endpoints with an
explicit invalid-JSON response keep that response. Non-object JSON no
longer risks property access on `null`.

`tool/request_envelope_contract_test.py` now fails if direct unbounded
`req.json()` or `request.json()` parsing returns to any product edge
function. The contract covers JSON parsing only; provider webhooks and
inbound email that deliberately read raw text are outside this slice and
still need their own separately sized evidence.

## Evidence

Post-fix loopback evidence:

- the same padded beta-signup body now returns 413
  `{"error":"request_too_large"}`;
- the same padded body against secret-authenticated `sentinel-probe` now
  returns 413 `{"error":"request_too_large"}` before asset lookup.

Focused Deno evidence passed 15/15 tests, including:

- shared declared-length, exact-ceiling, false-small streamed-length,
  malformed-input and non-object behavior;
- `delete-personal-account` over-limit refusal before authentication;
- an exact-ceiling erasure envelope reaching ordinary authentication;
- malformed/null/array input staying on ordinary validation;
- `advisor-chat` multimodal-envelope over-limit refusal.

Canonical `tool/backend_checks_local.sh hr-deno` passed: every HR edge
entrypoint type-checked and all 15 focused/shared tests passed. Canonical
`tool/backend_checks_local.sh sentinel-deno` passed 67/67 test files (96
steps), including `sentinel-probe` type-checking. Full `tool/gates.sh`
evidence is recorded with the commit evidence.

# AI gateway request-body limits — 2026-12-16

This is regression evidence for an implemented edge-memory boundary. It is
not hosted-provider activation, production-provider integration evidence or
production deployment evidence.

## invest-ai defect reproduced

`invest-ai` parsed each holder-controlled request with `req.json()` before
checking the fields inside it. The handler already capped chat text and each
attachment's base64 characters, but those product caps did not bound the
outer JSON document. Before the correction, a valid 9,437,241-byte envelope
containing ordinary chat fields plus irrelevant padding reached normal turn
logic in the synthetic no-provider fixture:

```json
{"status":503,"bytes":9437241,"body":"{\"error\":\"cloud_off\"}"}
```

Thus the oversized envelope was accepted as input rather than refused at the
transport boundary. This is a memory/cost boundary defect independent of
whether any provider is configured.

## invest-ai correction

`invest-ai` now reads at most 8 MiB of JSON through a bounded streaming
reader. The limit is a transport ceiling, not a message-length policy: it
leaves room for one attachment at the existing 6,000,000-character base64
cap plus bounded chat text and small routing fields. The declared numeric
length is enforced when present and the actual streamed byte count is
enforced regardless, so neither an explicit over-limit length nor a false
small length can pass. Over-limit input returns 413 `request_too_large`
before authentication-dependent turn work, usage claims, provider resolution
or upstream model work. A valid envelope exactly at the ceiling still follows
the ordinary turn path.

Malformed JSON, JSON null and JSON arrays normalize to the endpoint's
existing empty-object validation path instead of throwing during property
access; they do not bypass validation, authorization, usage accounting or
server-side verdicts. The tiny transport helper is product-local under
`backends/invest/supabase/functions/_shared/`; it is intentionally copied
rather than made a cross-product backend dependency.

## invest-ai evidence

Focused Deno validation passes 5/5 tests: the four new envelope cases plus
the existing `cloud_off` regression. The cases cover declared over-limit
refusal before a usage claim, exact-ceiling acceptance, false-small
streamed-length refusal, and malformed/non-object ordinary validation.
Canonical `tool/backend_checks_local.sh invest-deno` validation passed
296/296 tests and type-checked every Invest edge entrypoint for the
`invest-ai` slice. Full `tool/gates.sh` passed for that commit.

## invest-bot defect reproduced

`invest-bot` had the same outer-envelope defect even though its legitimate
bodies are small. Before the correction, a valid 1,048,605-byte `run-all`
envelope with irrelevant padding and the synthetic sweep secret was parsed,
dispatched the sweep and returned:

```json
{"status":200,"bytes":1048605,"sweeps":1,"body":"{\"ok\":true,\"users\":1}"}
```

That proves the padding was accepted before action dispatch. It was not a
legitimate large cron payload: ordinary bodies carry ids, exact decimal
text, dates, notes and small rule/symbol arrays.

## invest-bot correction and evidence

`invest-bot` now uses the same product-local bounded streaming reader with
a 256 KiB outer transport ceiling. This is deliberately generous for the
endpoint's legitimate bodies and is not a new product input-length policy.
The declared numeric length and actual streamed byte count are both
enforced. Over-limit input returns 413 `request_too_large` before sweep
secret comparison, sweep dispatch, member authorization or deterministic
engine work. A valid envelope exactly at the ceiling still runs.

Malformed JSON, JSON null and JSON arrays normalize to the existing
empty-object path and therefore still fail ordinary authorization or action
validation rather than throwing during property access.

Focused Deno validation passes 9/9 tests: the four new envelope cases plus
the five existing sweep-auth regressions. The cases cover declared
over-limit refusal before sweep dispatch, exact-ceiling acceptance,
false-small streamed-length refusal, and malformed/non-object ordinary
authorization validation. Canonical
`tool/backend_checks_local.sh invest-deno` validation passes 300/300 tests
and type-checks every Invest edge entrypoint. Full-gate evidence is
recorded with the commit evidence.

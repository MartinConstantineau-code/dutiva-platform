# AI gateway request-body limits — 2026-12-16

This is regression evidence for an implemented edge-memory boundary. It is
not hosted-provider activation, production-provider integration evidence or
production deployment evidence.

## Defect reproduced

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

## Correction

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

## Evidence

Focused Deno validation passes 5/5 tests: the four new envelope cases plus
the existing `cloud_off` regression. The cases cover declared over-limit
refusal before a usage claim, exact-ceiling acceptance, false-small
streamed-length refusal, and malformed/non-object ordinary validation.
Canonical `tool/backend_checks_local.sh invest-deno` validation passes
296/296 tests and type-checks every Invest edge entrypoint. Full
`tool/gates.sh` evidence is recorded with the commit evidence.

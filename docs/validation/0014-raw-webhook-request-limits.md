# Raw webhook/request body limits

Date: 2026-12-16
Branch: `audit/dec-13-platform-remediation`

## Defect and reproduction

Provider webhooks and the public Invest invite endpoint read their complete
raw text bodies before applying any byte ceiling. JSON endpoints had just
been bounded in `0013-hr-json-request-limits.md`, but raw signature-verified
bodies still bypassed that boundary:

- HR `stripe-webhook`: `await req.text()` before Stripe signature verification.
- HR `resend-webhook`: `await req.text()` before Svix signature verification.
- HR `inbound-email`: `await req.text()` before Svix signature verification.
- HR `integration-webhook`: `await req.text()` before lookup/signature verification.
- Invest `invest-invite`: `await req.text()` before applying the existing
  4,000-character product cap.

Direct pre-fix loopback evidence for Stripe: a 1,048,576-byte invalid body
with a configured test signing secret returned HTTP 400
`{"error":"Invalid signature."}`. That response proves the request crossed
the unbounded raw-body read and reached signature verification. The defect
was memory/cost exposure, not a signature bypass.

## Correction

The shared HR and Invest body helpers now expose `readTextAtMost`, using the
same declared-length fast refusal and streaming actual-byte ceiling as the
JSON readers. The endpoint limits are outer transport ceilings, not product
input policy:

| Endpoint | Ceiling | Rationale |
|---|---:|---|
| `stripe-webhook` | 1 MiB | one signed Stripe event object |
| `inbound-email` | 1 MiB | signed inbound metadata; message content is fetched separately and already truncated |
| `integration-webhook` | 1 MiB | one signed integration event payload stored as JSONB |
| `resend-webhook` | 256 KiB | signed delivery event metadata |
| `invest-invite` | 16 KiB | conservative byte ceiling derived from the existing 4,000-UTF-16-unit body cap |

Oversize input is HTTP 413 `request_too_large` before signature verification,
integration lookup, invite parsing, rate limiting, or storage. Valid UTF-8
text at or under the ceiling keeps the existing raw-text signature semantics.
`report-error` already had a 64 KiB cancelling stream and was not weakened.

`tool/request_envelope_contract_test.py` now forbids direct unbounded
`req.json()`, `req.text()`, `req.arrayBuffer()`, `req.blob()` and
`req.formData()` parsing in production edge-function source. Test fixture
servers are outside the production-edge scan.

## Regression evidence

Focused/canonical validation after the correction:

- `tool/backend_checks_local.sh hr-deno`: passed; focused shared tests are
  now 18/18, including raw-text declared-length refusal, streamed over-limit
  refusal, and exact-ceiling UTF-8 preservation.
- `tool/backend_checks_local.sh invest-deno`: passed, 303/303 tests plus all
  entrypoint checks; the new shared raw-text tests passed.
- `python3 tool/request_envelope_contract_test.py`: passed.

Loopback endpoint evidence after the correction:

| Endpoint/body | Result |
|---|---|
| `stripe-webhook`, 1 MiB + 1 byte | 413 `request_too_large` |
| `stripe-webhook`, exactly 1 MiB with invalid signature | 400 `Invalid signature.` (reached ordinary signature validation) |
| `resend-webhook`, 256 KiB + 1 byte | 413 `request_too_large` |
| `inbound-email`, 1 MiB + 1 byte | 413 `request_too_large` |
| `integration-webhook`, 1 MiB + 1 byte | 413 `request_too_large` |
| `invest-invite`, 16 KiB + 1 byte | 413 `request_too_large` |
| `invest-invite`, exactly 16 KiB of ASCII | 400 `invite_invalid` (reached the existing product cap path) |

Full-gate evidence is recorded with the commit evidence note.

## Remaining boundary

These are local endpoint and disposable-loopback evidence, not production
deployment evidence. They do not activate providers, use real webhook secrets,
access real member data, deploy functions, or prove Supabase edge/WAF behavior.

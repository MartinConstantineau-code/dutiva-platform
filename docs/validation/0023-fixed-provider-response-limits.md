# Validation 0023 — fixed-provider upstream response limits

## Defect

Several backend upstream readers still buffered fixed-provider or
platform-controlled response bodies without an outer memory ceiling. Direct
pre-fix reproductions showed:

- Wellness `judge.ambientCall` accepted a 1,048,676-byte model completion
  body (`accepted:1048676`).
- HR `resendSend` accepted a Stripe-like fixed-provider JSON response body
  carrying 100 KiB of irrelevant padding (`accepted`).
- Press's newsroom checked its intended 2 MiB answer ceiling only after
  `Response.text()` had already buffered the complete upstream body.

Related unmetered reads existed in Wellness embedding and push-provider
error handling, HR captcha verification, workspace account probes, Stripe
checkout/portal creation, Resend send/inbound-email reads, Google
OAuth/Calendar, support scanning, and Stripe overage metering.

## Root cause

The codebase had bounded member-controlled request envelopes and the major
model/market/live-web upstreams, but small fixed-provider control-plane
APIs were treated as implicitly trustworthy. `Response.json()` and
`Response.text()` buffer the whole body before product code can enforce a
size limit, so even a "small response" endpoint became a memory/cost input
if the provider path was malformed, compromised, hostile or misconfigured.

## Correction

- Wellness ambient judge completions and non-Bedrock embedding responses
  now use the 1 MiB model-response transport ceiling before JSON parsing.
- Wellness APNs/FCM OAuth/FCM send provider metadata is read through a
  64 KiB ceiling. Over-ceiling metadata is treated as absent evidence and
  therefore transient, never as dead-token evidence.
- HR fixed-provider JSON and error text now use bounded helpers. Captcha,
  workspace probes, Stripe checkout/portal/meter, Resend send, Google
  OAuth/Calendar and support-scan output have a 64 KiB ceiling.
- HR's Resend Receiving API read has a 4 MiB outer ceiling, deliberately
  above the separate stored text/HTML truncation limits.
- Press's newsroom RPC read now enforces its existing 2 MiB ceiling while
  streaming instead of after buffering.

These are transport memory/cost ceilings, not provider payload or product
output policy.

## Regression evidence

- Post-fix reproductions now print `refused` for the same oversized judge
  and Resend bodies.
- HR `_shared/httpBody_test.ts`: 10/10 Deno tests passed, including exact
  and over-ceiling fixed-provider JSON/text behavior.
- HR Vitest canonical validation: 54/54 files and 636/636 tests passed,
  including `resendSend` small/oversize success and bounded error output.
- Wellness focused evidence: 7/7 steps passed across judge, embedding and
  push-provider boundaries; canonical Wellness validation passed 69 tests
  (59 steps) plus edge-entrypoint typechecks.
- Press newsroom focused and canonical evidence passed 21/21 tests,
  including an over-2 MiB RPC body producing the ordinary 502 unavailable
  page. Canonical HR Deno validation passed 20/20 tests plus edge-entrypoint
  typechecks.

## Remaining boundary

AWS Bedrock response decoding remains SDK-managed. Invest `invest-ai`'s
SSE adapter reads an internally generated response whose model content is
already bounded upstream; Press/Ops eval runners and the Invest backfill
script are operator/test tools rather than deployed member-facing runtime
paths.

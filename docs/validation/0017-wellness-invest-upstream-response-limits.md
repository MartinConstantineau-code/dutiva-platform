# Wellness and Invest model-upstream response limits

Date: 2026-12-16
Branch: `audit/dec-13-platform-remediation`

## Defect and reproduction

Wellness's Mira model path and Invest's Tally model path parsed successful
OpenAI-compatible/Puter completion JSON with unbounded `Response.json()`.
Mira also accumulated provider server-sent-event bytes without an outer
response ceiling, while Invest's direct vision completion used the same
unbounded JSON parse. Request envelopes were already bounded, but malformed,
compromised or hostile selected provider data could still make the edge
isolate buffer arbitrary response bytes.

Direct pre-fix loopback reproduction against the real production call paths:

- Wellness `runModel` accepted a completion carrying 1,048,576 content
  characters and returned content length 1,048,576.
- Invest `postChatCompletion` accepted the same shaped completion and
  returned text length 1,048,576.

This was edge memory/cost exposure, not evidence of a production provider
attack.

## Correction

Both products now use a 1 MiB outer transport ceiling before parsing or
accumulating provider-controlled model data:

- Mira's non-streamed OpenAI-compatible and Puter completions parse through
  a bounded response reader.
- Mira's SSE byte count is enforced as chunks arrive and the stream is
  cancelled after the ceiling.
- Mira's OpenAI-compatible embedding responses use the same bounded reader.
- Invest's shared OpenAI-compatible/Puter chat completion parser uses the
  same boundary.
- Invest's direct vision completion uses the same bounded parser.

Over-limit or malformed responses keep each caller's existing upstream
failure behavior: Mira records the failed rung and may fall through the
provider chain; Invest surfaces the existing model failure. No provider
authorization, prompt, route, token budget or output policy changed.

## Regression evidence

Post-fix direct reproduction: the same 1,048,576-character completion now
fails as `model_response_too_large`; Mira records the failed rung rather
than returning it, and Invest rejects before exposing text.

Focused loopback regression evidence:

- Wellness `mira-chat/providerResponseBody_test.ts`: 5/5 passed, covering
  exact-ceiling acceptance, over-ceiling refusal, declared-length refusal,
  streamed SSE cutoff and malformed JSON.
- Invest `_shared/chatResponseBody_test.ts`: 4/4 passed, covering
  exact-ceiling acceptance, over-ceiling refusal, declared-length refusal
  and malformed JSON.

Canonical validation after the correction:

- `tool/backend_checks_local.sh wellness-deno`: passed, 60 tests/57 steps
  plus all Wellness edge entrypoint typechecks.
- `tool/backend_checks_local.sh invest-deno`: passed, 307/307 tests plus
  all Invest edge entrypoint typechecks.

Full-gate evidence is recorded with the commit evidence note.

## Remaining boundary

AWS Bedrock responses are decoded inside the official SDK and accumulated
by the product Bedrock adapters; that SDK-managed event/body boundary still
needs separate evidence. Public web/search/fetch and other non-model
third-party responses also remain separate. This is local loopback evidence
only: no hosted AI activation, provider credential use, production
deployment, production migration or merge.

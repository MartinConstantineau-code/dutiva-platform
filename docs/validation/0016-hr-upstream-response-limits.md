# HR model-upstream response limits

Date: 2026-12-16
Branch: `audit/dec-13-platform-remediation`

## Defect and reproduction

HR's shared model-upstream reader used unbounded `upstream.json()` for
non-streamed completions and accumulated server-sent-event bytes without an
outer response ceiling. Several callers also parsed successful completion
JSON directly or read complete upstream error bodies before slicing a short
log prefix. Request envelopes were already bounded, but a malformed,
compromised or hostile selected provider could still make the edge isolate
buffer arbitrary response data.

Direct pre-fix reproduction against the real `readUpstreamCompletion`: a
plain JSON completion carrying 1,048,576 content characters resolved
successfully with text length 1,048,576. The total response body exceeded
1 MiB before parsing. This was edge memory/cost exposure, not evidence of a
production provider attack.

## Correction

`backends/hr/supabase/functions/_shared/modelUpstream.ts` now defines a
1 MiB completion-response transport ceiling:

- plain JSON completions are parsed through the shared bounded body reader;
- SSE bytes are counted as received and the stream is cancelled at the same
  ceiling;
- `readUpstreamJson` centralizes the bounded non-streamed parse for direct
  callers;
- upstream error diagnostics are read through a 16 KiB ceiling rather than
  buffering an arbitrary body merely to slice a 300/500-character prefix.

The boundary is applied to Advisor chat, Advisor action extraction,
candidate AI/chat, candidate job scoring/generation, support first-line
answers, and the law monitor's fixed model-assisted analysis/recovery calls.
Over-limit or malformed responses keep each caller's existing upstream-failure
path. No route, prompt, token budget, provider authorization or product
output-length policy changed.

## Regression evidence

Post-fix direct reproduction: the same 1,048,576-character completion now
fails with `upstream response exceeded its byte ceiling` instead of resolving.

Focused Vitest evidence in `_shared/modelUpstream.test.ts` covers:

- exact-ceiling plain JSON accepted;
- over-ceiling plain JSON refused;
- declared over-ceiling JSON refused before reading;
- SSE crossing the ceiling refused;
- oversized upstream error text replaced by the bounded diagnostic;
- existing streaming/reasoning and redirect behavior preserved.

Validation after the correction:

- Focused `_shared/modelUpstream.test.ts`: 34/34 passed.
- Canonical `tool/backend_checks_local.sh hr-vitest`: 51/51 files, 621/621
  tests passed.
- Canonical `tool/backend_checks_local.sh hr-deno`: passed; focused Deno
  suites remain 18/18 and every HR edge entrypoint type-checked.

Full-gate evidence is recorded with the commit evidence note.

## Remaining boundary

This slice covers HR's OpenAI-compatible model completion/inference responses
and their short error bodies. Public job-board, web-search, legislation-page
and other non-model third-party responses still need separate sizing evidence.
Wellness's Mira provider path and Invest's provider path remain separate.
This is local/disposable evidence only: no hosted AI activation, provider
credential use, production deployment, production migration or merge.

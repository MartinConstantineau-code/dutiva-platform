# Organization-assistant upstream response limits

Date: 2026-12-16
Branch: `audit/dec-13-platform-remediation`

## Defect and reproduction

Press, Ops and Sentinel model dispatch called `await res.json()` on a
successful provider completion response. The request path bounded member and
organization input, but a malformed, compromised or hostile upstream could
still return an arbitrarily large JSON body and make the edge isolate buffer
and parse it. Redirect refusal did not bound the response from the selected
provider authority itself.

Direct pre-fix reproduction against Sentinel's real `complete` implementation
with an injected upstream response: a JSON completion carrying 1,048,576
characters of content was accepted (`ok=true`, text length 1,048,576). The
total response body was larger than 1 MiB before JSON parsing. This was an
edge memory/cost exposure, not proof that a production provider behaved
maliciously.

## Correction

The three product-local `_shared/httpBody.ts` helpers now expose a bounded
upstream JSON reader. An over-ceiling declared wire length is refused before
reading; otherwise the body stream is counted and cancelled at the ceiling.
`press-ai`, `ops-ai` and `sentinel-ai` non-streamed completion responses are
capped at 1 MiB before JSON parsing. Ordinary replies with their current
token ceilings are orders of magnitude smaller. Over-limit or malformed data
returns the existing ordinary `upstream` failure shape; no provider behavior
or product output-length policy is otherwise changed.

The duplication is deliberate product-local backend code: Press, Ops and
Sentinel remain independently deployable and do not share runtime credentials
or services.

## Regression evidence

Focused `_shared/modelUpstreamBody_test.ts` evidence in each product covers:

- exact-ceiling valid completion accepted;
- over-ceiling completion refused as `upstream`;
- declared over-ceiling response refused before reading;
- streamed body unable to bypass the ceiling;
- malformed JSON remaining an ordinary upstream failure;
- the existing redirect-refusal regression still passing.

Results: 6/6 focused tests passed independently for Sentinel, Press and Ops.

Canonical backend validation after the correction:

- `tool/backend_checks_local.sh sentinel-deno`: 72/72 files passed (96 steps).
- `tool/backend_checks_local.sh press-deno`: 21/21 files passed.
- `tool/backend_checks_local.sh ops-deno`: 56/56 files passed (74 steps).

Full-gate evidence is recorded with the commit evidence note.

## Remaining boundary

This slice covers only Press, Ops and Sentinel non-streamed organization-
assistant completion responses. HR's stream-capable upstream path, Wellness's
Mira provider calls, Invest's provider calls, and non-model third-party API
responses still need separate sizing evidence. This is local/disposable
validation only: no hosted AI activation, provider credential use, production
deployment, production migration or merge.

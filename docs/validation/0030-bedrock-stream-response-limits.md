# Validation 0030 — Bedrock stream response limits

## Defect

Both Bedrock adapters accumulated decoded model output without an application
ceiling. Invest's text path concatenated every ConverseStream text delta, and
its vision path used non-streamed Converse, so the SDK materialized the whole
response before the adapter could inspect it. Wellness's Converse accumulator
similarly accepted unbounded text and tool-argument deltas. A malformed,
compromised or hostile upstream event stream could therefore consume edge
memory even though ordinary model token limits are much smaller.

## Reproduction

Two direct loopback-free drills used the real adapters with injected wires;
no AWS credential or network call was involved.

- Invest pre-fix: `/tmp/repro-bedrock-cap.ts` printed
  `accepted:1048577` for one 1 MiB-plus-one-byte text delta.
- Invest post-fix: the same drill prints
  `refused:model_response_too_large`.
- Wellness pre-fix: `/tmp/repro-wellness-bedrock-cap.ts` printed
  `accepted:1048577` through the real `ConverseAccumulator`.
- Wellness post-fix: the same drill prints
  `refused:model_response_too_large`.

## Correction

Invest text and vision now share one streamed reader. Vision uses
ConverseStream rather than non-streamed Converse, and the reader accepts at
most 1 MiB of decoded model text in aggregate before failing closed. Wellness's
Converse accumulator counts text and tool-argument deltas toward one shared
1 MiB decoded-output ceiling and refuses the first over-ceiling delta before
appending it.

## Evidence

- Focused Invest Bedrock regression: 27/27 tests passed, including exact-ceiling
  acceptance, over-limit text refusal, over-limit streamed vision refusal,
  timeout closure and stalled-stream timeout behavior.
- Focused Wellness Bedrock accumulator regression: 4/4 tests passed, including
  exact-ceiling acceptance, over-limit text refusal and tool-argument ceiling
  accounting.
- Canonical `bash tool/backend_checks_local.sh invest-deno`: 318/318 tests
  passed plus all edge entrypoint typechecks.
- Canonical `bash tool/backend_checks_local.sh wellness-deno`: 76/76 tests
  (64 steps) passed plus all edge entrypoint typechecks.

## Boundary

The cap begins after the AWS SDK materializes an individual decoded event;
SDK-managed event/frame decoding before the adapter can inspect it remains a
separate boundary. Wellness InvokeModel embedding bodies also remain
SDK-buffered. This slice does not activate Bedrock credentials, call AWS,
deploy production, access member data or authorize a merge.

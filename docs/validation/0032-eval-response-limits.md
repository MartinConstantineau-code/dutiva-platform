# Validation 0032 — assistant eval response limits

## Defect

Press and Ops golden-eval runners read each deployed assistant response with
unbounded `res.text()` before JSON parsing. The eval endpoint is operator
configuration, not a fixed compile-time authority: a wrong, compromised or
hostile endpoint could make the local runner allocate unbounded memory while
remaining inside the runner's 120-second wall-clock timeout.

## Reproduction

The response-reading seam was first extracted unchanged as `readEvalAnswer`.
`/tmp/repro-eval-response-cap.ts` then drove the real Press and Ops functions
with a valid JSON body carrying a 1 MiB padding string. Pre-fix both printed
`accepted:1048576`; after correction both print `eval_response_too_large`.
No deployed project, credential or member data was involved.

## Correction

Each eval runner now reads at most 1 MiB of response body. A declared
over-ceiling length is refused before reading, and a lying or chunked stream is
counted as it arrives. Over-ceiling input becomes the ordinary scored eval
failure `{ error: "eval_response_too_large" }`; malformed JSON within the
ceiling remains `not_json`.

## Evidence

- Focused Press eval-response regression: 4/4 tests passed for exact-ceiling
  acceptance, declared-length refusal, streamed-length refusal and malformed
  JSON compatibility.
- Focused Ops eval-response regression: 4/4 tests passed for the same cases.
- Canonical `bash tool/backend_checks_local.sh press-deno`: 81/81 edge tests
  (191 steps) plus 21/21 newsroom tests passed.
- Canonical `bash tool/backend_checks_local.sh ops-deno`: 60/60 tests
  (74 steps) passed.

## Boundary

These runners are opt-in local validation tools, not deployed edge code. This
slice does not execute the golden eval against a deployed project, activate a
provider, deploy production, access member data or authorize a merge.

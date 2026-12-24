# Validation 0047 — Press/Ops/Sentinel/HR model provider endpoint URLs

## Defect

Press, Ops, Sentinel and HR model-provider rows name the OpenAI-compatible
base URL used for assistant completions. Those calls can carry member or
organization content plus a bearer credential. The base URL was trimmed and
concatenated directly into the upstream URL, so a malformed, plaintext
non-loopback, whitespace-padded, query/fragment-bearing, or credentialed row
could become the upstream authority.

HR's core registration rule already required HTTPS, but its string parsing
still accepted URL userinfo, query strings and fragments into stored provider
rows.

## Reproduction

Regression fixtures gave each real upstream caller a loopback endpoint with
URL userinfo and a synthetic bearer key. Before correction the endpoint was
contacted instead of failing closed:

```text
Press:    FAILED | 5 passed | 1 failed
Ops:      FAILED | 5 passed | 1 failed
Sentinel: FAILED | 5 passed | 1 failed
HR:       FAILED | 1 passed | 1 failed
```

A focused Rust regression also reproduced the HR registration defect before
correction:

```text
panicked: Ok("https://user@llm.maple.ca/v1")
```

All network fixtures were loopback-only and synthetic; no real provider,
credential, member content or production endpoint was used.

## Correction

All four edge upstream transports now validate the configured base URL
immediately before use: HTTPS outside loopback-only disposable validation, no
userinfo, query string, fragment or surrounding whitespace. Valid loopback
fixtures remain usable. Invalid rows follow each product's existing upstream
failure shape rather than creating a new member-facing semantics.

HR registration now parses the candidate as a URL and rejects plaintext,
credentials, query strings, fragments and whitespace before the row is
written. Registration remains an input boundary only; the edge revalidation
is the serving trust boundary because rows are operator-controlled data and
may predate the stricter registration rule.

## Regression evidence

- Post-fix focused evidence:
  - Press `_shared/modelUpstreamBody_test.ts`: 7/7 passed;
  - Ops `_shared/modelUpstreamBody_test.ts`: 7/7 passed;
  - Sentinel `_shared/modelUpstreamBody_test.ts`: 7/7 passed;
  - HR `_shared/modelUpstreamRedirect_test.ts`: 3/3 passed;
  - each credentialed-endpoint fixture had zero upstream hits;
  - exact-ceiling, over-ceiling, streamed, malformed-response and redirect
    behavior stayed intact.
- HR core focused evidence: the expanded address regression passes, including
  userinfo, query and fragment rejection.
- Canonical backend validation:
  - Press Deno: 83 tests passed (191 steps), plus 21/21 backend tests;
  - Ops Deno: 62 tests passed (74 steps);
  - Sentinel Deno: 78 tests passed (96 steps);
  - HR Deno: 26/26 passed;
  - HR Vitest: 56/56 files, 647/647 tests.

## Boundary

This is transport validation in disposable fixtures. It does not activate a
hosted provider, prove a real model endpoint, decide the unresolved HR
external-processor boundary, invent private-network production semantics, or
prevent DNS rebinding. Provider rows remain operator-controlled data; this
hardens failure behavior rather than making an untrusted row safe.

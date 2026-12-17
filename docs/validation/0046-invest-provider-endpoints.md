# Validation 0046 — Invest provider endpoint URLs

## Defect

Invest provider-chain rows name the OpenAI-compatible endpoint used by Tally's
chat, ambient and vision calls. Those calls can carry holder-derived portfolio
or message content plus the provider bearer credential. The endpoint string was
concatenated directly into the upstream URL, so a malformed, plaintext
non-loopback, whitespace-padded, query/fragment-bearing, or credentialed row
could become the upstream authority.

## Reproduction

A regression fixture gave the real shared completion caller a loopback endpoint
with URL userinfo and a synthetic bearer key. Before correction the caller did
not fail closed; it completed normally and the endpoint was contacted:

```text
invest model refuses a credentialed provider endpoint before any upstream call
error: AssertionError: Expected function to reject.

FAILED | 4 passed | 1 failed
```

The fixture was loopback-only and synthetic; no real provider, credential,
member/holder content or production endpoint was used.

## Correction

Invest now applies the same transport rule as Wellness: HTTPS outside
loopback-only disposable validation, no userinfo, query string, fragment or
surrounding whitespace. Bedrock rows remain the deliberate exception because
their `endpoint` is an AWS region rather than a URL.

Provider resolution normalizes or refuses OpenAI-compatible endpoints. The
shared completion transport validates immediately before any upstream call,
and the vision path applies the same check before its direct completion call.
Valid loopback fixtures remain usable.

## Regression evidence

- Pre-fix reproduction: the new credentialed-endpoint regression failed as
  shown above.
- Post-fix focused evidence: `_shared/chatResponseBody_test.ts` 5/5 passed,
  including zero upstream hits and `provider_endpoint_invalid` for the
  credentialed endpoint while exact-ceiling, over-ceiling and malformed-response
  behavior stayed intact.
- Canonical `invest-deno`: 326 tests passed, 0 failed; Invest edge entrypoints
  and scripts typechecked.

## Boundary

This is transport validation in disposable fixtures. It does not activate a
hosted provider, prove a real model endpoint, resolve the provider-specific
external-consent decision, or prevent DNS rebinding. Provider rows remain
operator-controlled data; this hardens failure behavior rather than making an
untrusted row safe.

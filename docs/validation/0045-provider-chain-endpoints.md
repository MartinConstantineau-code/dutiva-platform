# Validation 0045 — Wellness provider-chain endpoint URLs

## Defect

Wellness provider-chain rows name the OpenAI-compatible endpoint used for
model, embedding and ambient judge calls. Those calls can carry member-derived
text plus provider or Cloudflare Access credentials. The endpoint string was
concatenated directly into the upstream URL, so a malformed, plaintext
non-loopback, whitespace-padded, query/fragment-bearing, or credentialed row
could become the upstream authority.

## Reproduction

A regression fixture gave the real model caller a loopback endpoint with URL
userinfo. Before correction the endpoint was contacted and its synthetic
completion was accepted:

```text
mira model refuses a credentialed provider endpoint before any upstream call
Actual:   { provider: { endpoint: "http://user@127.0.0.1:...", ... },
            reply: { content: "contacted", ... } }
Expected: null

FAILED | 5 passed | 1 failed
```

The fixture was loopback-only and synthetic; no real provider, credential,
member content or production endpoint was used.

## Correction

Provider resolution now normalizes or refuses OpenAI-compatible endpoints
through the shared Wellness endpoint rule: HTTPS outside loopback-only
disposable validation, no userinfo, query string, fragment or surrounding
whitespace. Bedrock rows remain the deliberate exception because their
`endpoint` is an AWS region rather than a URL.

Every OpenAI-compatible call path also revalidates immediately before use:
plain and streamed Mira completions, Mira embeddings, the portal indexer, and
ambient judge calls. An invalid direct caller input fails as
`provider_endpoint_invalid` before any upstream request. Valid loopback test
providers remain usable.

## Regression evidence

- Pre-fix reproduction: the new credentialed-endpoint regression failed as
  shown above.
- Post-fix focused evidence: `providerResponseBody_test.ts` 6/6 passed,
  including zero upstream hits and `provider_endpoint_invalid` telemetry for
  the credentialed endpoint while exact-ceiling, over-ceiling, streamed and
  malformed-response behavior stayed intact.
- Provider-resolution evidence: invalid HTTP rows are omitted, a valid
  loopback row is normalized without its trailing slash, and a Bedrock region
  row is preserved.
- Canonical `wellness-deno`: 80 tests passed (64 steps), 0 failed; all Wellness
  edge entrypoints typechecked.

## Boundary

This is transport validation in disposable fixtures. It does not activate a
hosted provider, prove a real model endpoint, resolve the provider-specific
external-consent decision, or prevent DNS rebinding. Provider rows remain
operator-controlled data; this hardens failure behavior rather than making an
untrusted row safe.

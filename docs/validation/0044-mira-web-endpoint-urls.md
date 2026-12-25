# Validation 0044 — Mira web search/fetch endpoint URLs

## Defect

Mira's `web_search` and `web_fetch` tools POST with
`Authorization: Bearer $MIRA_SEARCH_KEY` to operator-configurable endpoint
URLs. The URLs were not validated before use. A malformed, plaintext
non-loopback, whitespace-padded, query/fragment-bearing, or credentialed
override could therefore become the authority for a credential-bearing upstream
call.

## Reproduction

Regression fixtures pointed each endpoint at a loopback server with URL
userinfo. Before correction the credentialed endpoint was contacted and its
response entered the tool flow:

```text
mira web search refuses a credentialed endpoint before any upstream call
Actual:   EXTERNAL SEARCH RESULTS ...
Expected: web search not configured — answer from the curated corpus or stay hedged

mira web fetch refuses a credentialed endpoint before any upstream call
Actual:   empty page
Expected: web fetch not configured

FAILED | 4 passed | 2 failed
```

The fixtures were loopback-only and synthetic; no real search provider,
credential, member content or production endpoint was used.

## Correction

Both tools now apply Wellness's shared provider endpoint transport rule before
any upstream call: HTTPS outside loopback-only disposable validation, with no
userinfo (including empty userinfo), query string, fragment or surrounding
whitespace. The rule now lives in `_shared/providerEndpointUrl.ts`; the voice
engine re-exports it for its existing callers rather than keeping a second
copy. An invalid override is treated as unconfigured, so neither the search
bearer nor the model-generated query/URL leaves through it. Valid loopback
fixtures remain available for integration tests.

## Regression evidence

- Pre-fix reproduction: the two new tests failed as shown above.
- Post-fix focused evidence: `webResponseBody_test.ts` and
  `portal-voice/handler.test.ts` passed together (14 tests, 30 steps),
  including zero upstream hits for credentialed search/fetch endpoints,
  empty-userinfo refusal in the shared provider rule, and preservation of
  exact-ceiling/over-ceiling response behavior.
- Canonical `wellness-deno`: 78 tests passed (64 steps), 0 failed; all Wellness
  edge entrypoints typechecked.

## Boundary

This validates endpoint transport selection in disposable loopback fixtures. It
does not activate hosted AI or web search, prove the real Ollama service,
reassess the external-processor consent decision, or resolve DNS rebinding.
Member cloud consent still gates whether these tools are offered at all.

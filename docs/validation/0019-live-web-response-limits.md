# Live-web response limits

Date: 2026-12-16
Branch: `audit/dec-13-platform-remediation`

## Defect and reproduction

Mira's web search/fetch tools and the shared HR/Press live-web search path
parsed provider-controlled JSON or RSS text with unbounded `Response.json()`
or `Response.text()`. The model only receives short excerpts, but the edge
first buffered whatever the search, fetch, Brave, Google News or Wikipedia
backend returned.

Direct reproduction evidence:

- Pre-fix Wellness `web_search` accepted a loopback JSON response carrying
  256 KiB of padding and returned its ordinary excerpted result.
- The pre-fix HR and Press shared implementations, extracted unchanged from
  the prior commit, each accepted the same over-ceiling Brave-shaped body
  and returned one result.

This was edge memory/cost exposure, not evidence of a production provider
attack.

## Correction

The three product-local implementations now refuse live-web response bodies
over 256 KiB before parsing:

- Mira's Ollama-shaped web search and web fetch responses;
- HR's Brave, Google News RSS and Wikipedia responses;
- Press's Brave, Google News RSS and Wikipedia responses.

256 KiB is far above the few KiB of titles, links and excerpts these tools
actually use. It is an outer edge-memory transport ceiling, not product
input or output policy. Over-limit and malformed responses retain the
existing unavailable/failed-backend behavior; no query, source, consent or
result-shaping rule changed.

## Regression evidence

Post-fix direct evidence:

- The same over-ceiling Wellness search response now returns
  `web search unavailable` rather than an ordinary result.
- The same over-ceiling Brave-shaped body now yields zero HR results and
  zero Press results.

Focused regression coverage:

- Wellness `mira-chat/webResponseBody_test.ts`: 4/4 passed, covering exact
  256 KiB acceptance and over-ceiling refusal for both search and fetch.
- HR `_shared/webSearch.test.ts`: 12/12 passed, including exact-ceiling
  Brave acceptance, over-ceiling Brave refusal and isolation of valid
  Wikipedia results from an over-ceiling RSS response.
- Press `_shared/webSearch.test.ts`: 5 test groups/12 steps passed with the
  same exact/over/RSS isolation coverage.

Canonical validation after the correction:

- `tool/backend_checks_local.sh wellness-deno`: passed, 64 tests/57 steps
  plus entrypoint typechecks.
- `tool/backend_checks_local.sh hr-vitest`: passed, 51/51 files and 624/624
  tests.
- `tool/backend_checks_local.sh press-deno`: passed all edge/newsroom
  checks and tests.

Full-gate evidence is recorded with the commit evidence note.

## Remaining boundary

This slice does not size market-data, job-board, legislation, Stripe,
captcha, email, push-notification, scan or other non-model third-party
responses. Those remain separate evidence units. No hosted AI activation,
provider credential use, production deployment, production migration or
merge occurred.

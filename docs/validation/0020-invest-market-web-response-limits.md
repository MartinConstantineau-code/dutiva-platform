# Invest market and web response limits

Date: 2026-12-16
Branch: `audit/dec-13-platform-remediation`

## Defect and reproduction

Invest's non-model upstream paths parsed provider-controlled market, news
and calendar responses with unbounded `Response.text()` or `Response.json()`:

- Yahoo chart and CoinGecko quote responses;
- Google News RSS and Brave responses used by Tally's read tools and the sweep;
- Yahoo's crumb and quoteSummary calendar responses.

Direct pre-fix reproduction: a monkeypatched Yahoo-shaped chart response of
1,048,785 bytes was accepted by `fetchQuote` and produced an ordinary quote
(`accepted 1048785`). This was edge memory/cost exposure in synthetic test
conditions, not evidence of a production-provider attack.

## Correction

The response readers now enforce streamed/declared byte ceilings before
parsing:

- Yahoo chart and CoinGecko quote bodies: 1 MiB;
- Google News RSS and Brave bodies: 256 KiB;
- Yahoo crumb bodies: 4 KiB;
- Yahoo quoteSummary calendar bodies: 64 KiB.

The ceilings are outer edge memory/cost bounds, not product quote, news or
calendar policy. Oversize or malformed upstream data keeps the existing
best-effort unavailable/failed behavior; no symbol routing, decimal-preserving
parser, headline extraction, earnings-date rule, consent or data-shaping rule
changed.

## Regression evidence

Post-fix direct reproduction: the same 1,048,785-byte chart response is now
refused (`refused`).

Focused regression coverage passed 37/37:

- Yahoo chart exact 1 MiB acceptance and one-byte-over refusal;
- CoinGecko oversized-response refusal before parsing;
- Google News RSS and Brave exact 256 KiB acceptance;
- Google News RSS and Brave one-byte-over refusal surfaced as ordinary
  `fetch_failed` tool outcomes;
- sweep RSS exact 256 KiB acceptance and one-byte-over refusal;
- exact 4 KiB crumb and exact 64 KiB calendar acceptance;
- one-byte-over calendar and crumb refusal without fabricating dates.

Canonical validation:

- `tool/backend_checks_local.sh invest-deno`: passed 315/315 tests plus all
  edge-entrypoint typechecks.

Full-gate evidence is recorded with the commit evidence note.

## Remaining boundary

This slice does not size job-board, legislation, Stripe, captcha, email,
push-notification, scan, CT/DNS/source-feed or other remaining non-model
third-party responses. Those remain separate evidence units. No hosted AI
activation, provider credential use, production deployment, production
migration or merge occurred.

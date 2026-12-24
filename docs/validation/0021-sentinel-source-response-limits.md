# Sentinel source response limits

Date: 2026-12-16
Branch: `audit/dec-13-platform-remediation`

## Defect and reproduction

Sentinel's public security-evidence inputs parsed provider-controlled JSON
with unbounded `Response.json()`:

- CISA KEV, NVD recent-CVE and GitHub advisory feed ingestion;
- Cloudflare DNS-over-HTTPS answers;
- crt.sh certificate-transparency answers.

The normalized evidence is small and shaped, but the edge first buffered
whatever those public upstreams returned. Direct pre-fix reproduction: a
4,194,405-byte crt.sh-shaped answer was accepted and produced an ordinary
certificate observation (`accepted 4194405`). This was synthetic edge
memory/cost exposure, not evidence of a production-provider attack.

## Correction

The response readers now enforce streamed/declared byte ceilings before
JSON parsing:

- CISA KEV: 8 MiB;
- NVD recent-CVE page: 16 MiB;
- GitHub advisories: 4 MiB;
- DNS-over-HTTPS: 64 KiB;
- crt.sh: 4 MiB.

These are outer edge memory/cost bounds, not feed, DNS, certificate or
security-evidence policy. Oversize or malformed upstream data keeps the
ordinary stalled-feed or failed-check path; no extraction, normalization,
matching, severity, consent or evidence interpretation rule changed.

## Regression evidence

Post-fix direct reproduction: the same over-ceiling crt.sh-shaped answer is
refused with `ct_response_too_large`.

Focused regression coverage passed 4/4:

- exact-ceiling acceptance and one-byte-over refusal for DNS TXT answers;
- exact-ceiling acceptance and one-byte-over refusal for CT answers;
- exact-ceiling acceptance for all three intelligence feeds through the real
  `ingest` path;
- one-byte-over refusal for all three intelligence feeds, surfaced as
  ordinary `feed_stalled` warnings rather than a sweep failure.

Canonical validation: `tool/backend_checks_local.sh sentinel-deno` passed
76/76 test files (96 steps). Full-gate evidence is recorded with the commit
evidence note.

## Remaining boundary

This slice does not size HR job-board/legislation or remaining cloud API
responses (Stripe, captcha, email, push notification, scan, calendar and
similar fixed-provider APIs). Those remain separate evidence units. No hosted
AI activation, provider credential use, production deployment, production
migration or merge occurred.

# Validation 0026 — web-push endpoint network boundary

## Defect

Wellness push subscriptions are member-supplied rows. Before this correction,
`portal-notify` constructed a VAPID audience from whatever endpoint was stored
and POSTed to it. A malformed or hostile subscription could therefore make the
server contact a plaintext, loopback, IP-literal, credentialed, non-web-port,
single-label or otherwise internal network target. The request is payload-free
and its VAPID audience is scoped to the endpoint origin, but the endpoint is
still a server-side network boundary.

## Reproduction

The web-push implementation was first extracted without behavior change so it
could be driven directly. Before endpoint validation,
`/tmp/repro-push-endpoint.ts` used the real `pushWeb` implementation against a
plaintext loopback server and printed `target_hits:1;status:201`. After the
correction the same drill prints `target_hits:0;status:0`.

## Correction

`pushWeb` now validates the endpoint before parsing the VAPID key, signing, or
sending. Accepted endpoints are public-shaped HTTPS hostnames at most 2,048
characters long. Credentials, non-default ports, IP literals, single-label
hosts, localhost-style names and obvious internal suffixes fail closed. A
refusal is transient status `0`, never dead-token evidence. Redirects remain
refused and the existing ten-second provider timeout remains in force.

## Evidence

- The loopback reproduction changed exactly from `target_hits:1;status:201`
  to `target_hits:0;status:0`.
- Regression coverage proves a public HTTPS endpoint is contacted exactly once
  and that plaintext loopback, HTTPS IP-literal, localhost, credentialed,
  non-web-port, single-label and oversized endpoints produce status `0` with
  zero fetch calls.
- Focused `portal-notify` evidence passed 5/5 test files (9 steps), including
  the existing timeout and response-body boundaries.
- Canonical Wellness validation passed before commit, and full `tool/gates.sh`
  passed before commit.

## Boundary

DNS rebinding remains outside this boundary because the edge runtime exposes
no resolver hook; production egress/WAF evidence remains a separate release
prerequisite. This correction does not cap the number of subscription rows a
member can create, does not validate or prune existing rows in place, and does
not activate APNs/FCM/web-push credentials. No production deployment, database
migration, member-data access, credential use, or merge was performed.

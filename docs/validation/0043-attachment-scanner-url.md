# Validation 0043 — support attachment scanner endpoint URL

## Defect

`support-attachment-scan` used `SUPPORT_ATTACHMENT_SCAN_URL` directly as the
scanner fetch target. That request can carry the scanner bearer credential and
always carries a five-minute signed object address. A malformed, plaintext
non-loopback, whitespace-padded, query/fragment-bearing, or credentialed URL
was therefore accepted as a trusted outbound authority.

## Reproduction

The loopback integration harness runs the real edge module against disposable
PostgREST, storage and scanner stand-ins. With validation removed as a mutation
of the pre-fix behavior, a credentialed scanner URL was accepted:

```text
status=200 body={"processed":1,"clean":1,...}
hits=[('/scan', 'Basic ...', '{"url":".../object/sign/...?token=signed",...}')]
storage=1
credentialed scanner URL was not refused before scanner/storage work
```

The signed object address left the edge worker through the configured endpoint,
and the URL userinfo caused a basic-authorization header rather than the
configured scan bearer. No real object, scanner, project or credential was used.

## Correction

The shared operator-endpoint validator now accepts HTTPS endpoints and
loopback-only plaintext validation endpoints. It rejects malformed input,
surrounding whitespace, URL userinfo (including empty userinfo), query strings,
fragments, plaintext non-loopback endpoints, and hostnames that merely resemble
loopback. `support-attachment-scan` validates before any storage signing or
scanner fetch; a configured but invalid endpoint returns `server_config` while
an absent endpoint remains the deliberate inert `no_scanner` state.

A repeatable loopback harness now executes the real edge module on an ephemeral
port. Canonical local `hr-scanner` validation includes both the scanner service
harness and this edge-transport harness. The focused Deno contract also checks
that endpoint validation is wired before the scanner fetch, and the CI/static
contract keeps the focused test in the shared-runner HR Deno job.

## Regression evidence

- Mutation sensitivity: removing endpoint validation made the harness fail as
  shown above; the exact fixed file was restored byte-for-byte.
- `ATTACHMENT SCAN URL HARNESS PASSED`: the invalid credentialed loopback URL
  returned 500 `server_config` with zero scanner hits and zero storage-signing
  calls; the valid loopback URL processed the fixture exactly once with
  `Authorization: Bearer scan-secret` and the signed object address.
- Focused scanner URL tests: 4/4 passed, including HTTPS acceptance, loopback
  exceptions, disguised-loopback rejection, transport smuggling rejection and
  endpoint wiring.
- Canonical `hr-deno`: 24/24 tests passed after adding the endpoint contract.
- Canonical `hr-scanner`: the existing service harness passed all checks and
  the new edge URL harness passed.

## Boundary

This is transport validation for an operator-configured endpoint, not proof of
a deployed scanner, production DNS/TLS configuration, ClamAV efficacy, or a
production scan backlog. It does not resolve DNS rebinding because the edge
runtime exposes no resolver hook. Plaintext loopback remains available only for
disposable validation.

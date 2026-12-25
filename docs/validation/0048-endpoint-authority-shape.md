# Validation 0048 — canonical endpoint URL authorities

## Defect

The endpoint validators added for provider, scanner and verifier transport
used WHATWG URL parsing plus a loose authority extraction. WHATWG parsing
repairs some noncanonical spellings before validation. In particular,
`https:models.example/v1` and `https:////models.example/v1` are parsed as if
they were `https://models.example/v1`, so the configured string was accepted
even though it was not the canonical absolute URL the operator wrote or the
validator documented.

The same normalization is used by `fetch`, so this was not evidence of a
different secret-carrying authority. It was still a validation defect: a
malformed configured endpoint could pass a rule that claimed malformed URLs
failed closed.

## Reproduction

Regression cases for both spellings were added before correction. Focused
pre-fix evidence failed in every affected surface:

```text
Wellness provider chain:       FAILED | 1 passed | 1 failed
Invest provider chain:         FAILED | 5 passed | 1 failed
Press model upstream:          FAILED | 6 passed | 1 failed
Ops model upstream:            FAILED | 6 passed | 1 failed
Sentinel model upstream:       FAILED | 6 passed | 1 failed
HR model upstream:             FAILED | 2 passed | 1 failed
HR scanner endpoint:           FAILED | 3 passed | 1 failed
Sentinel verifier transport:   FAILED | 0 passed (4 steps) | 1 failed (1 step)
HR core registration:          test result: FAILED. 0 passed; 1 failed
```

## Correction

Every affected validator now requires a nonempty authority in the configured
string's own `scheme://authority` prefix before applying the existing HTTPS,
loopback, userinfo, query, fragment and whitespace rules. HR provider
registration applies the same authority-shape check in Rust.

The correction does not change valid endpoint behavior. Loopback-only
disposable validation remains valid; HTTPS endpoints keep their exact path
and port, with trailing slashes normalized only where the caller already did
so.

## Regression evidence

Post-fix focused evidence:

- Wellness `providerChainEndpoint_test.ts`: 2/2 passed;
- Invest `chatResponseBody_test.ts`: 6/6 passed;
- Press `modelUpstreamBody_test.ts`: 7/7 passed;
- Ops `modelUpstreamBody_test.ts`: 7/7 passed;
- Sentinel `modelUpstreamBody_test.ts`: 7/7 passed;
- HR `modelUpstreamRedirect_test.ts`: 3/3 passed;
- HR `scanUrl_test.ts`: 4/4 passed;
- Sentinel `managedVerifierTransport.test.ts`: 1/1 file passed (5 steps);
- HR core focused Rust regression: 1/1 passed.

Canonical backend validation:

- Wellness Deno: 81 tests passed (64 steps), 0 failed;
- Invest Deno: 327/327 passed;
- Press Deno: 83 tests passed (191 steps), plus 21/21 backend tests;
- Ops Deno: 62 tests passed (74 steps);
- Sentinel Deno: 78 tests passed (96 steps);
- HR Deno: 26/26 passed;
- HR Vitest: 56/56 files, 647/647 tests.

## Boundary

This is canonical input validation only. It does not activate providers,
prove real endpoints, decide external-processor consent, prevent DNS
rebinding, or make an untrusted operator row safe.

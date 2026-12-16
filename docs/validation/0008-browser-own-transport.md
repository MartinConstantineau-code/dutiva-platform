# Browser own-endpoint transport validation

This is execution evidence for the browser half of ADR-0008's own-provider
transport contract. Fixtures are loopback-only and synthetic; no member
record, real provider, credential or private speech/text is used.

## Implementation

`core/dutiva-core/src/http.rs` keeps ordinary non-streaming product backend
calls on the existing browser XHR path. Streamed product calls and
member-selected inference and speech endpoints (`Client::new_own`) instead use
the exact worker source in `core/dutiva-core/src/own_transport_worker.js`:

- Fetch in a nested worker, so the synchronous core seam does not use
  redirect-following browser XHR for these endpoints;
- the bridge pool starts that worker in its JavaScript preamble before the
  core worker can block on shared memory (`packages/dutiva_bridge/rust/src/web_transport.rs`
  and `tool/frb_pool.dart`); the core can adopt it or warm a fallback worker;
- a request-scoped shared-memory reply and a monotonically increasing
  request identity, checked exactly by the caller; response bytes are read
  while Fetch is still downloading, so streamed chat pieces reach the product
  before the response completes;
- endpoint validation at the core boundary and again in the worker: HTTP or
  HTTPS only, no userinfo or fragment; GET/POST/PATCH/DELETE/PUT only;
  model/speech endpoint kinds carry no query, while the generic `request`
  kind may carry its action/signed query (product speech and Library S3);
  only `authorization`, `apikey`, `content-type`, `accept`, `range` and the
  two signed-S3 checksum/date headers, each bounded;
- `redirect: error`, `credentials: omit`, `cache: no-store`,
  `referrerPolicy: no-referrer`, bounded request/response/header bytes and a
  Fetch `AbortController` timeout; stream cancellation carries only a
  generated per-call token over a same-origin `BroadcastChannel` (no payload,
  endpoint or credential), and the worker aborts only the matching Fetch;
  dropping a Rust response reader early also posts the exact request identity
  to that worker;
- no payload, credential or endpoint logging in the transport;
- no alternate-provider route or fallback in the transport;
- native own-endpoint 3xx responses are normalized to transport failure, so
  native and browser behavior agree that redirects are refused rather than
  exposed as usable responses; native own-endpoint request bodies and
  response headers carry the same byte ceilings.

## Executable checks

`python3 tool/test_own_transport_browser.py --browser chromium` and the same
command with `--browser webkit` execute the exact embedded worker source in
actual browsers against two loopback fixtures. Current direct-worker result:
25/25 checks pass in Chromium and WebKit, zero redirect-target contacts (this
VM launched Chromium through its system Chrome executable). The cases cover direct
POST success with a synthetic authorization body, HTTP 301, 302, 303, 307
and 308 for same-origin, cross-origin and HTTP-to-HTTPS scheme-change
redirects, response limit, timeout, query, fragment, userinfo and CORS
refusal. The direct fixture verifies that the configured Authorization
header and synthetic body reach only the configured endpoint and that the
browser Cookie and Referer are absent. The scheme-change fixture is a raw
TCP listener; even a TLS handshake there would count as contact, and none
occurred.

`python3 tool/test_own_transport_bridge.py --browser chromium` and the
same command with `--browser webkit` build a disposable Flutter harness
against the real Wellness Flutter/Wasm bridge and core, served with the
hosted app's cross-origin isolation and a Content-Security-Policy matching
the app's `worker-src 'self' blob:` and loopback/HTTPS connect rules.
Current result in both browsers: pass. Each run verifies cross-origin
isolation, direct and slow model probes, all five redirect statuses refused
with zero target contacts, an actual own-chat call whose streamed pieces
reach Dart carrying the synthetic fixture key, a second chat call proving an
endpoint/key change uses the new endpoint and key, stream cancellation
observed as an aborted write at the fixture server, an actual own-speech
part and multipart transcription carrying their separate synthetic voice
key, a signed-in synthetic product voice-permit/speech stream whose wire
chunks reach Dart before the whole response finishes, no Cookie or Referer
on those requests, and continued UI event-loop ticks while a slow request is
in flight. The script prints only statuses and booleans, not provider request
payloads.

`cargo test -p dutiva-core own_ --lib` passes for the native client across
the same five redirect statuses and methods, with zero contacts at the
redirect target, plus oversized-request and oversized-response-header
refusals.

## Known limits kept explicit

- The deployed app CSPs already permit HTTPS endpoints and loopback HTTP
  endpoints used by development/self-hosted arrangements. They do not
  encode arbitrary RFC1918/private-LAN HTTP endpoints; CSP cannot express
  those ranges precisely. Browser activation for non-loopback private HTTP
  endpoints remains a release/policy decision and is not verified here.
- These are loopback synthetic integration tests, not production deployment
  or real-provider evidence.

## Follow-up network lifecycle regression (2026-12-08)

The exact merged worker at platform main 81c5a5a11162830d11f125cbfdacd73a713e768c
(SHA-256 f47b9e01a491d74f2ee93e922aadce881ca84f7251fec58df55b70348b789126)
was exercised via Node 22.16.0 worker_threads and native Fetch against a
disposable loopback HTTP server. The header-cap branch signaled refusal
but did not cancel the unconsumed body; the fixture completed the entire
1,638,400-byte response after refusal. The test uses a reduced header
budget to exercise the same branch (not a measurement at the shipping
header cap). The correction aborts the controller on all incomplete exits,
while leaving normally consumed bodies alone. Request, response, and
authorization inputs are synthetic.

Reproduce: `node --test tool/test_own_transport_lifecycle.mjs`.
Original worker: six of seven subtests passed, one failed (header network
termination); corrected worker: seven of seven passed twice, including
actual server-side abort, stream progress, exact and kind cancellation,
unrelated request completion, zero redirect-target contacts and reuse.
Node reports eight tests including the parent. Both JS syntax checks
passed. This is network/worker-protocol evidence, not actual browser
Fetch/CORS/cookie evidence, Wasm bridge execution, or a production claim.
Chromium 144 was available but navigation to the loopback fixture was
blocked by administrator policy; no workaround attempted. Full browser,
Rust/Flutter and repository gates remain outstanding. No change to
provider activation, endpoint policy or ADR acceptance classifications.

### Worker message boundary follow-up (2026-12-08)

Starting from d9553c438882e8d86102de3059b290bb5c183048, the Node worker
regression was expanded to test the internal shared-memory protocol.
Malformed budgets were not independently bounded, an active duplicate
request identity could replace cancellation ownership, and a malformed
control message could terminate the worker adapter. These are defensive
internal-protocol findings, not evidence of an external attack or a
reachable production bypass. The Rust caller already supplies fixed
budgets and sequential identities.

The worker now validates the shared control/output layout, independent
header/request/body ceilings, typed request bytes and active identity
uniqueness before dispatch. Invalid control blocks cannot receive a
failure safely and are ignored. Thirteen malformed budget/body variants
are refused without fixture network contact; a duplicate cannot replace
the original controller, and malformed control blocks do not prevent a
subsequent valid request. All ten subtests passed twice under Node
22.16.0 (eleven reported tests including the parent); the baseline failed
the new cases. JS syntax checks passed. Run
`node --test tool/test_own_transport_lifecycle.mjs`.
Browser, Rust/Wasm integration and mandatory gates remain outstanding.

### Endpoint authority validation follow-up (2026-12-13)

A boundary review found two malformed-member-endpoint defects before any
real provider was involved: the voice validator accepted
`https://member:secret@example.com/v1` even though the browser worker
refuses userinfo, and the shared chat validator accepted an empty host such
as `https://:443/v1` plus impossible ports. Focused regressions failed as
expected before the correction (`https://member:secret@example.com/v1` in
`own_voice::tests::https_anywhere_http_only_at_home`; `https://:443/v1` in
`assistant::tests::own_addresses_are_cloud_or_private`).

The shared validator now requires a nonempty host, no userinfo, bracketed
IPv6, and a numeric port in 1–65535 for member-owned inference and speech
endpoints. Focused results after the correction: 1/1 chat-address test and
7/7 voice tests pass. Full evidence on this branch: Rust workspace 893
passed / 0 failed / 4 ignored, native clippy clean, wasm preview clippy
clean, product-feature matrix clean, and documentation validation clean.
This is synthetic validation only; no hosted provider was activated.

### Product streaming follow-up (2026-12-15)

A browser product-streaming defect was reproduced before the correction with
the real Flutter/Wasm bridge in Chromium. The synthetic product voice fixture
wrote three NDJSON wire parts about 300 ms apart, but the product stream
surfaced only one chunk after the whole response (`ok:913:144`).

Root cause: product streaming used the ordinary browser XHR transport, whose
response body is exposed only after completion, even though the same core on
native transports streams reader chunks into `SpeechStream`. The correction
puts streamed product calls on the redirect-refusing asynchronous worker
transport and bounds the worker's product `apikey` header; it does not widen
endpoint authority, credentials, cookies or referrer behavior.

Post-correction real Flutter/Wasm bridge evidence:

- Chromium: product speech chunks surfaced at about 9, 308 and 610 ms
  (`ok:9,308,610:144`); every harness check passed, the product stream carried
  the synthetic bearer token and API key without Cookie/Referer, redirects
  never contacted their target, cancellation aborted the fixture write, and
  UI ticks continued.
- WebKit: product speech chunks surfaced at about 6, 309 and 610 ms
  (`ok:6,309,610:144`); the same harness checks passed with zero redirect-target
  contacts.
- Direct embedded worker: 25/25 checks passed in Chromium and WebKit with zero
  redirect-target contacts.

The full repository gate sequence passed for the implementation tree before
this evidence paragraph was appended; documentation validation was rerun after
the append. Fixtures are loopback-only and synthetic; this is not production or
hosted-provider evidence.

### Product stream cancellation follow-up (2026-12-15)

A cancellation defect was reproduced before the correction with the real
Flutter/Wasm bridge in Chromium. The harness cancelled a long synthetic product
speech stream after its first wire chunk; the fixture nevertheless completed
the whole response (`productCancelCompleted: true`) and no generic `request`
cancellation signal reached the worker-transport broadcast channel.

Root cause: the generated `synthesizeWithPermitStream` returned the raw Rust
stream without the existing browser cancellation wrapper, and the app's
`SpeechParts` seam had no cancellation operation a stopped or failed line
could propagate. The correction wraps the generated stream as the generic
`request` operation kind, adds idempotent `SpeechParts.cancel`, and invokes it
when exact server speech is stopped, disposed or failed. Native stream closure
continues to reach Rust directly; the browser broadcast carries only the kind,
never text, endpoint, permit or credential material.

Post-correction evidence:

- Focused Wellness speaker tests: 38/38 passed, including stop cancelling a
  server stream still arriving and a late part cancelling its upstream stream.
- Chromium real Flutter/Wasm bridge: the first long-stream chunk arrived and
  the harness cancelled it; the fixture observed the network write aborted
  (`productCancelAborted: true`), the whole response did not complete, and the
  cancellation channel carried `request`; every harness check passed.
- WebKit real Flutter/Wasm bridge: the same evidence passed. The harness
  allows 250 ms for a just-finished blocking core task to return its worker to
  the pool so this test measures cancellation rather than WebKit cold-worker
  instantiation.

Fixtures remain loopback-only and synthetic. The cancellation channel is
operation-kind scoped, not individual-request scoped; concurrent same-kind
streams in one browser context remain an explicit transport limitation.

### Exact stream cancellation follow-up (2026-12-15)

The prior kind-scoped cancellation fallback was reproduced as a concurrent-stream
defect without changing the repository: the current exact-token regression was run
against the pre-correction worker extracted from
`e984b098e5fb3847c9f652816673e5b3bace8781`. Two active requests intentionally shared
the `chat` kind. After the legacy `chat` broadcast, the unrelated same-kind request
failed (`actual 1, expected 0` for its completion state) instead of finishing;
the baseline run failed the exact-token, early-cancellation, duplicate-token and
malformed-token cases as well (7 passed, 5 failed including the parent).

Root cause: Dart stream cancellation could not name the Rust request it belonged
to, so the bridge broadcast only an operation kind. Every concurrent same-kind
worker-transport request in the same browser context was therefore aborted. The
correction keeps the product-facing core API unchanged and treats cancellation as binding
transport metadata: the generated Dart stream call creates a browser-local unique
token, passes it through the Flutter bridge as an optional transport argument,
and scopes it to the synchronous streaming call in the core's browser transport.
The worker validates the token's shape, rejects duplicate active ownership, keeps
a bounded early-cancellation set, and aborts only the Fetch whose exact token is
broadcast. Direct request-identity cancellation remains intact. No payload,
endpoint, permit or credential crosses the cancellation channel.

Post-correction evidence:

- Node worker lifecycle: 12/12 tests pass, including exact-token cancellation of
  one active `chat` stream while another active `chat` stream completes all
  1,638,400 fixture bytes, malformed token refusal, duplicate-token refusal and a
  token cancelled before its request starts never reaching the network.
- Direct embedded worker in real browsers: 25/25 checks pass in Chromium (system
  Chrome executable) and WebKit, with zero redirect-target contacts.
- Real Flutter/Wasm bridge in Chromium: pass. Two independent signed-in synthetic
  Wellness cores streamed product speech concurrently; cancellation aborted the
  target fixture write (`productCancelAborted: true`), did not abort the sibling,
  and the sibling completed (`productSiblingCompleted: true`,
  `productSpeechCancel: ok:48:1696:676`). The cancellation channel carried exact
  `cancel:t...` messages and no bare `chat`, `speech` or `request` kind.
- Real Flutter/Wasm bridge in WebKit: the same concurrent evidence passed
  (`productSpeechCancel: ok:48:1703:676`).
- Native clippy for the aggregate Flutter bridge and wasm preview clippy for the
  core both pass.

The harness deliberately warms extra flutter_rust_bridge workers before the
concurrent measurement; otherwise a fresh worker can spend seconds instantiating
the debug Wasm module and the test measures worker startup rather than
cancellation. Fixtures remain loopback-only and synthetic. This is browser and
worker-protocol evidence, not production or hosted-provider evidence. A
cancellation posted before any transport worker has even subscribed to the
same-origin channel cannot be retroactively delivered by that channel; real core
startup prewarms the transport, and cancellation once a request is active is the
evidence above.

### Shared-runner transport gates (2026-12-16)

A further validation defect was reproduced without changing product code:
`browser-own-transport`, the Chromium command, the WebKit command and the
Node lifecycle command were all absent from `.gitlab-ci.yml`, while
`tool/gates.sh` also did not execute them. The direct browser evidence above
was therefore repeatable manually but was not an executable merge contract.

The correction adds two scoped shared-runner jobs. `browser-own-transport`
uses the pinned Playwright image already recorded in the toolchain table and
initially ran the exact embedded worker in Chromium and WebKit against
loopback-only synthetic fixtures. `own-transport-node` runs the same worker's Node lifecycle
harness in the pinned Node image. Both are input-scoped because the browser
image is large; `.gitlab-ci.yml`, the worker and the relevant harness are the
inputs. `tool/ci_static_contracts_test.py` now fails if either job or command
is removed.

Current evidence, before commit:

- `python3 tool/test_own_transport_browser.py --browser chromium --executable
  /home/ubuntu/.local/bin/google-chrome`: exit `0`, `25` cases, no failures,
  zero redirect-target contacts.
- `python3 tool/test_own_transport_browser.py --browser webkit`: exit `0`,
  `25` cases, no failures, zero redirect-target contacts.
- `node --test tool/test_own_transport_lifecycle.mjs`: exit `0`, `12/12`
  passed.
- `python3 tool/ci_static_contracts_test.py`: `7/7` passed.
- GitLab CI lint for the merged YAML: valid, with no errors or warnings.

This is wiring for existing synthetic loopback validation, not new production,
provider, credential, physical-device or hosted-service evidence. Actual
pipeline execution still depends on the unresolved GitLab shared-runner quota
recorded in the release-validation work item.

### Firefox transport coverage (2026-12-16)

Firefox was reproducibly absent from the executable browser matrix: before the
correction, `python3 tool/test_own_transport_browser.py --browser firefox`
exited `2` with argparse's invalid-choice error (`choose from 'chromium',
'webkit'`), and `.gitlab-ci.yml` contained no `--browser firefox` command.

The harness now accepts Firefox, and the scoped shared-runner job executes it
with the same loopback-only synthetic fixtures. In the pinned Playwright image
(Firefox 159.0 at `/ms-playwright/firefox-1572/firefox/firefox`), the exact
embedded worker passed 25 cases with no failures and zero redirect-target
contacts:

```json
{"browser": "firefox", "cases": 25, "failures": [], "targetContacts": 0}
```

`python3 tool/ci_static_contracts_test.py` passes 7/7 and now fails if the
Firefox command is removed. GitLab CI lint for the merged YAML is valid with
no errors or warnings. This expands browser-engine coverage for the same
synthetic worker contract; it is not production, provider, credential,
physical-device or hosted-service evidence, and actual shared-runner execution
still depends on the unresolved GitLab compute quota.

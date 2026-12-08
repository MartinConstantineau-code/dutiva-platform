# Browser own-endpoint transport validation

This is execution evidence for the browser half of ADR-0008's own-provider
transport contract. Fixtures are loopback-only and synthetic; no member
record, real provider, credential or private speech/text is used.

## Implementation

`core/dutiva-core/src/http.rs` keeps ordinary product backend calls on the
existing browser XHR path. Member-selected inference and speech endpoints
(`Client::new_own`) instead use the exact worker source in
`core/dutiva-core/src/own_transport_worker.js`:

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
  HTTPS only, no userinfo, query or fragment; GET/POST/PATCH/DELETE/PUT only;
  only `authorization`, `content-type` and `accept` headers, each bounded;
- `redirect: error`, `credentials: omit`, `cache: no-store`,
  `referrerPolicy: no-referrer`, bounded request/response/header bytes and a
  Fetch `AbortController` timeout; stream cancellation carries only the
  operation kind over a same-origin `BroadcastChannel` (no payload, endpoint
  or credential), and the worker aborts the matching Fetch; dropping a Rust
  response reader early also posts the exact request identity to that worker;
- no payload, credential or endpoint logging in the transport;
- no alternate-provider route or fallback in the transport;
- native own-endpoint 3xx responses are normalized to transport failure, so
  native and browser behavior agree that redirects are refused rather than
  exposed as usable responses; native own-endpoint request bodies and
  response headers carry the same byte ceilings.

## Executable checks

`python3 tool/test_own_transport_browser.py --browser chromium` and the same
command with `--browser webkit` execute the exact embedded worker source in
actual browsers against two loopback fixtures. Current result in both:
24/24 checks pass, zero redirect-target contacts. The cases cover direct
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
key, no Cookie or Referer on those requests, and continued
UI event-loop ticks while a slow request is in flight. The script prints
only statuses and booleans, not provider request payloads.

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

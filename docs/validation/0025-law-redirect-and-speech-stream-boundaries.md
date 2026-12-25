# Validation 0025 — law redirect and generated-speech stream boundaries

## Defects

The law monitor used fetch's automatic redirect mode for legislation HTML,
XML, HEAD and zip-range requests. A compromised or misconfigured public
source could redirect the server to an arbitrary internal or external target.
The request carries no member content or credential, but it is still a
server-side request-forgery and unselected-network-contact boundary.

`portal-voice` returned generated-speech provider audio as an uncapped
stream. The path did not buffer the body in the edge function, but a hostile
or broken provider could keep the invocation and client consuming an
unbounded response despite the 2,000-character input cap.

## Reproduction

Before correction, `/tmp/repro-law-redirect.ts` served a loopback 302 to a
second loopback target and the real law fetch followed it:
`target_hits:1;ok:true`. After correction the same drill prints
`target_hits:0;ok:false`.

Before correction, `/tmp/repro-tts-response.ts` passed a 9 MiB fake provider
stream through the real generated-speech handler and printed
`accepted:9437184`. After correction it prints `refused_after:8388608`: the
stream terminates at the 8 MiB ceiling instead of accepting the ninth MiB.

## Correction

Legislation fetching now follows at most three redirects manually. Every
redirect target must be credentialless HTTPS, use no non-default explicit
port, and remain inside the reviewed law-authority host set before it is
contacted. The same host guard remains the SSRF boundary for model-suggested
replacement URLs and now lives in `lawHosts.ts`, avoiding a network-layer
dependency on the model-recovery module. Redirect refusal is fail-closed:
the source becomes unavailable rather than silently reading an unselected
host. The whole redirect chain shares the existing request timeout.

Generated speech now checks a declared `content-length` before streaming and
counts a lying or absent-length stream while passing it through. At most
8 MiB is emitted; crossing the ceiling errors the stream. Bytes already sent
cannot be withdrawn, but neither the edge invocation nor the client can
consume an unbounded response. The ceiling is transport cost evidence, not
speech-length policy.

## Evidence

- The two reproductions above changed exactly as stated.
- HR law regression coverage proves an allowed law-authority redirect is
  followed and recorded while an arbitrary loopback target is not contacted.
  Canonical HR Vitest passed 56/56 files and 645/645 tests.
- Wellness regression coverage accepts exactly 8 MiB, refuses a declared
  over-ceiling body before streaming, and errors a lying stream at the
  ceiling. Canonical Wellness validation passed 71 tests (62 steps) plus
  entrypoint checks.
- `deno check` passed for the real `monitor-law-changes` and `portal-voice`
  entrypoints before the canonical runs.
- `dart run tool/check_docs.dart` passed (190 Markdown files) and full
  `tool/gates.sh` passed before commit.

## Boundary

This does not make external legislation sources truthful; change detection
remains evidence for review, not legal advice. It also does not bound AWS
Bedrock SDK-managed transport or Supabase SDK-managed database/storage
calls. No production deployment, hosted-provider activation, credential use,
database migration, or merge was performed.

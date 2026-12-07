# Round 5 — implementation remediation and remaining verification

Baseline: round 4 head bd152e180956cf230505ea70dfc93b81dae55f8f.
Round 3 !130 and round 4 !131 remain open. Round 5 is stacked on round 4.
All changes below are candidate changes, not deployed corrections.

| Finding | Deliverable | State |
|---|---|---|
| R4-01 Invest replay | [Invest !16](https://gitlab.com/dutiva-canada/invest/-/merge_requests/16) | Draft, migration 0040 and RLS tests committed; required check/test:rls blocked by CI quota. |
| R4-01 Wellness replay | [proposed files](round-5-wellness-proposed/README.md) | Branch creation denied (HTTP 403); source is readable but not writable with current access. Migration and test replacement preserved here, not installed in Wellness. |
| R4-02 Careers | [HR !10](https://gitlab.com/dutiva-canada/hr/-/merge_requests/10) | Draft, migration 0264, handler, unit and synthetic SQL tests committed. CI reported passed with warnings but both listed security jobs failed on quota; no SQL or Deno execution. |
| R4-03 own providers | Platform round 5: http.rs, assistant.rs, own_voice.rs | Native scoped client refuses redirects; loopback GET/POST regression added. Browser unchanged; Rust test not executed. |
| R4-04 voice service | Wellness proposal README and round 4 report | Release gate remains open: backend write access, trusted server safety/consent contract and tests required. |

## R4-01 — confirmed replay, not general consent ordering

Both candidate migrations lock the live owned row, return an idempotent
success when confirmation already exists, and otherwise preserve initial
confirmation, consent and review behavior. The RPC signature and grants
are unchanged. Tests exercise revoke, repeated confirm, explicit grant
and revoke-all. Invest's existing test includes initial confirmation
and foreign-owner denial; Wellness still needs an explicit draft-first
test as well as its existing fixtures. No fix is claimed for replay of
an explicit consent(on) or a stale initial confirmation concurrent with
a global withdrawal. A cross-device consent epoch/version protocol and
compatibility plan are still needed. No migration has run on any live DB.

## R4-02 — fresh authorization and serialized claims

HR migration 0264 adds a service-only reservation RPC and private ledger.
Candidate/profile and application row locks serialize competing claims;
automatic claims additionally lock current settings, require enabled
auto-submit and the same recorded consent timestamp/version, verify cap
and current configured board. The external send is attempted only after
a successful reservation. Missing RPC/errors refuse sending. Manual
approval still requires the authenticated candidate's application.
A unique reservation prevents another automatic/manual attempt on the
same application. An external request is bounded and does not follow
redirects.

Deliberately conservative implementation choices for review:
- A reserved attempt consumes the UTC-day budget even on failure or
  manual-required outcome; old submitted rows and unresolved queued
  claims count too. Manual approval is not itself capped, but its
  reservations count toward subsequent automatic eligibility.
- The database claim is the authorization linearization point. A
  withdrawal after the claim cannot guarantee cancellation of an
  already in-flight request. A lost result is not automatically retried;
  a queued/failed claim needs explicit reconciliation.
- The existing multiple-board mapping is keyed by ATS source rather than
  immutable board identity. This must be verified/corrected before
  enabling sends for multiple boards of the same ATS; the new board
  membership check alone does not prove the exact original board.
- Generated database types were not regenerated from a migrated dev DB.
  The RPC cast is confined to one boundary; regenerate both copies and
  remove the cast before release.

Required pre-merge tests: real two-session contention at cap=1,
revocation while preparation is running, failed DB lookup, stale
consent/version, duplicate manual/automatic attempts, ambiguous
delivery, UTC rollover and settlement; verify actual RLS/privilege
denials and exact board identity. SQL fixture is sequential, not proof
of concurrency. Exercise fake ATS only. Existing handler semantics for
review/disabled and user-scoped access must remain intact. Ensure
application and job status updates cannot report a success incorrectly.

## R4-03 — native redirect hardening, browser gap

The existing native client is ureq 3.5.1 (Cargo.lock). The dedicated
own-provider constructor configures max_redirects(0); ureq returns the
original redirect response instead of following it. Shared own-model
probe/chat and Wellness own-speech/transcription use that constructor.
Probe refuses redirects rather than invoking its alternate listing path.
Ordinary backend/asset clients retain their behavior. A synthetic
loopback test checks GET 302 and POST 307 and asserts the redirect
listener receives no connection. See the version-specific upstream
[configuration source](https://docs.rs/crate/ureq/3.5.1/source/src/config.rs).
Rust was not installed in the audit environment, so the test has not run.

Browser synchronous XHR does not offer redirect rejection; the existing
browser path is unchanged. Do not call this a complete credential or
content-isolation fix. Design an async worker Fetch transport with
redirect:error (or another reviewed fail-closed mechanism), preserving
worker ownership, existing UI/adapter contracts and direct-route policy.
Test origin/scheme changes, 301/302/303/307/308, credentials, JSON,
audio, missing provider, errors and logs on real native and browser
targets. Review other product-specific transports, proxy and DNS
boundaries separately. No blanket provider route approval is implied.

## Remaining verification

No live product settings, credentials, migration application or data
were accessed or changed. Runtime tests are blocked by quota/toolchain
availability. Organization authorization revocation, voice trusted
safety provenance, Library irreversible actions, Press memory exception
and outstanding founder policy decisions are not closed. Do not merge
drafts or deploy until their actual required gates succeed.

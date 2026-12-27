# Devin: Dutiva Sentinel, over its fake, ready for its project

Paste after `shared-rules.md`.

---

## Task

Sentinel is built through ADR-0024's step 5 over a fake. Make the client
ready for step 6 (its project, live): the core's requests match the
backend in `dutiva-canada/cyber-security`, ownership proof and probe
policies behave exactly as the server will enforce them, and the app is
seen on a device and in the browser.

## Repositories

- `martin.constantineau/dutiva-platform` (write): `apps/sentinel`, the core's
  `sentinel*` modules (`sentinel.rs`, `sentinel_book.rs`,
  `sentinel_tests.rs`, `sentinel_vigil.rs`), the bindings.
- `dutiva-canada/cyber-security` (read-only): specs, `docs/FACTS.md`,
  the control catalogue's seed, migrations, `sentinel-bot`,
  `sentinel-probe`.

## Read first

`docs/wiki/Sentinel-App.md`, `docs/wiki/Core.md` (Sentinel), ADR-0019,
ADR-0024 (decisions 4 to 6 most of all), ADR-0018 (Vigil), ADR-0027.

## Where it stands

Five destinations, Vigil at the top of every page, triage that never
resolves on its own, probe policies an admin widens, tier-2 port scans
only on addresses proven by a file challenge. All over
`apps/sentinel/test/fake_core.dart`. The core already names
`sentinel_findings` and `sentinel_risk_accepts`.

## Work, one merge request each

1. **Contract match** between every `sentinel*` request and
   `dutiva-canada/cyber-security`: a table in the wiki; client fixes
   here, backend gaps listed for `backend-sentinel.md`.
2. **The probe gate, both sides.** Tests in the core and the app that an
   unproven address, a private or reserved address, an expired proof and
   a policy that was not widened are each refused with the server's code
   and shown in words; nothing in the client can start a probe the
   server would refuse.
3. **Vigil's limits.** The estate goes only to `dutiva`, never to a local
   model; what a member pastes may go to their own model; what Vigil
   proposes waits in Watch's review inbox. Tests for each.
4. **Seen** on an Android emulator and in Chrome (testing build),
   keyboard only once, both themes and languages.
5. **The wiki** updated.

## Rules that bite here

- Findings, posture marks and their bands are server verdicts; the app
  shows them with `tokens.status(...)`.
- Triage never marks a finding resolved; the next check does.

## Done

Pre-commit gate passes; the contract table and the gate tests are in;
the testing build is seen on an emulator and in Chrome.

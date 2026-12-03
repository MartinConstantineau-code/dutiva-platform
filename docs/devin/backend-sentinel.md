# Devin: Sentinel's Supabase backend and the probe gate, built locally

Paste after `shared-rules.md` and `supabase-conventions.md`.

---

## Task

ADR-0024 step 2 and the server half of step 5: Sentinel's backend in
`dutiva-canada/cyber-security`, with the control catalogue's seed,
self-serve, RLS, the lockdown, `sentinel-bot` (the sweep),
`sentinel-ai` (Vigil) and `sentinel-probe`, built and tested on the
local stack. Do not create a project, and never send a probe to any
address outside the local test network.

## Repositories

- `dutiva-canada/cyber-security` (write): migrations, functions, the
  seed, specs, `docs/FACTS.md`.
- `martin.constantineau/dutiva-platform` (read-only): `core/dutiva-core/src/sentinel*.rs`,
  `apps/sentinel/test/fake_core.dart`, `docs/wiki/Sentinel-App.md`,
  ADR-0019, ADR-0024 (decision 6 above all), ADR-0018.

## Contract

The core names `sentinel_findings`, `sentinel_risk_accepts`,
`sentinel-bot` (`verify-asset`, `import-report`), `sentinel-ai`,
`accept-suggestion`, `delete-account`. Grep for the rest.

## Work, one merge request each

1. **Specs aligned to ADR-0024** (step 1, if not done).
2. **Schema, seed and lockdown**: the estate, assets, proofs, policies,
   findings, risk accepts, the control catalogue seeded; RLS with the
   enumeration test for `anon`, each role and a stranger.
3. **Ownership proof**: a file challenge per asset, a random token,
   checked over HTTPS with a timeout, expiring; DNS proof if the ADR
   allows it.
4. **The probe gate in code, not in a prompt**: `sentinel-probe` refuses
   an unproven asset, an expired proof, a private, loopback, link-local,
   multicast or reserved address (IPv4 and IPv6, after DNS resolution,
   re-checked at connect time against rebinding), a policy an admin has
   not widened, and a rate over its limit. Every probe and refusal is
   written to an audit table that no client can change. Tests for each
   refusal, against a local target only.
5. **`sentinel-bot`**: the sweep writes findings and posture marks as
   verdicts; triage never resolves a finding; the next check does.
6. **`sentinel-ai` for Vigil** through the AI gateway: the estate goes
   only to `dutiva`; the crisis rule; spend caps and cost rows.
7. **Export and erasure**, tested.
8. **Contract test** replaying the core's Sentinel requests locally.
9. **Founder actions** for the day the project exists, ending with
   `https://sentinel.dutiva.ca/app` allow-listed and the app built with
   `SUPABASE_URL`.

## Done

`supabase db reset` and every test pass locally, the gate's refusal
tests included; the contract test passes; founder actions listed.

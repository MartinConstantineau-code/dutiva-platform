# Devin: Ops's Supabase backend, built locally

Paste after `shared-rules.md` and `supabase-conventions.md`.

---

## Task

ADR-0023 step 2, and the server half of step 5: Ops's backend in
`dutiva-canada/ops`, built and tested on the local stack, ready to apply
once a paid plan allows its project. Do not create a project.

## Repositories

- `dutiva-canada/ops` (write): migrations, functions, specs,
  `docs/FACTS.md`.
- `martin.constantineau/dutiva-platform` (read-only): `core/dutiva-core/src/ops*.rs`,
  `apps/ops/test/fake_core.dart`, `package:dutiva_l10n/ops.dart`
  (`OpsRules.codes`, the refusal codes), `docs/wiki/Ops-App.md`,
  ADR-0019, ADR-0023, ADR-0018.

## Contract

Function names the core uses include `ops-ai` (with actions such as
`draft-document`, `draft-plan`, `draft-comms`, `review-memories`,
`confirm-proposal`, `dismiss-proposal`), `ops-sweep`, and
`delete-account`; the table `helm_memories`. Grep the core for the
rest. Refusal codes such as `terminal_stage`, `bad_status`,
`no_version` must match `OpsRules.codes` exactly.

## Work, one merge request each

1. **Specs aligned to ADR-0023** (step 1, if not done).
2. **Schema**: the shared organization model, the modules' tables
   (work, records, relationships, finance, governance), numeric money,
   RLS in the same migrations, self-serve.
3. **RLS enumeration test** (the consequence ADR-0023 names): each role,
   a consultant out of scope, an expired grant, a stranger; a module a
   consultant isn't granted is unreadable.
4. **`ops-sweep`**: due work, filings by their due day, reminders as
   fixed-text wakes.
5. **`ops-ai` for Helm** through the AI gateway, with the crisis rule,
   spend caps and cost rows; Helm's memories confirmed before they are
   kept.
6. **Export and erasure**, tested.
7. **Contract test** replaying the core's Ops requests on the local stack.
8. **Founder actions** for the day the project exists, ending with the
   app built with `SUPABASE_URL` and `https://ops.dutiva.ca/app`
   allow-listed.

## Done

`supabase db reset` and every test pass locally; the contract test
passes; founder actions listed.

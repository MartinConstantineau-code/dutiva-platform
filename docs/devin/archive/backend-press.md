# Devin: Press's Supabase backend, built locally

Paste after `shared-rules.md` and `supabase-conventions.md`.

---

## Task

ADR-0022 step 2, and the server half of step 5: Press's backend in
`dutiva-canada/pr`, built and tested on the local stack, ready to apply
the day a paid Supabase plan allows its project. No project exists yet;
do not create one.

## Repositories

- `dutiva-canada/pr` (write): `supabase/migrations` (`0001_shared`,
  `0002_press`, then more), `supabase/functions`, the specs,
  `docs/FACTS.md`.
- `martin.constantineau/dutiva-platform` (read-only): `core/dutiva-core/src/press*.rs`,
  `apps/press/test/fake_core.dart`, `docs/wiki/Press-App.md`, ADR-0019,
  ADR-0022, ADR-0018.

## Contract

Function names the core uses include `press-ai` (with actions such as
`write-release`, `media-list`, `prep-brief`, `crisis-draft`,
`check-prompts`), `press-desk` (`sync-feeds`, `fetch-meta`),
`accept-suggestion`, `dismiss-suggestion`; the table `press_access`.
Grep the core for the rest; where ADR-0022 and the specs disagree, the
ADR wins and the specs are corrected in the same merge request.

## Work, one merge request each

1. **Specs aligned to ADR-0022** (step 1, if not done).
2. **Schema**: the shared organization model and Press's tables,
   org-scoped, self-serve sign-up and set-up, RLS in the same migrations.
3. **RLS enumeration test** for each role and a stranger.
4. **`press-desk`, the sweep**: feeds synced on a schedule, metadata
   fetched with a timeout and an allow-list of schemes, nothing sent.
5. **`press-ai` for Paige** on ADR-0018 through the AI gateway, with the
   crisis rule, spend caps and cost rows. Pitches are drafted, never
   sent: the person sends from their own mail.
6. **Export and erasure** per organization, tested.
7. **A contract test** that runs the core's Press tests (or a script
   replaying the core's requests) against the local stack.
8. **Founder actions** for the day the project exists: create it in
   `ca-central-1`, apply, deploy, allow-list `https://press.dutiva.ca/app`,
   then build the app with `SUPABASE_URL` so the testing build ends.

## Done

`supabase db reset` and every test pass locally; the contract test
passes; founder actions listed.

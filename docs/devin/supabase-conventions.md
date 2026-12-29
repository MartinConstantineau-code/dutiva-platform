# Supabase compatibility-backend conventions

Paste this after `shared-rules.md` in a session that changes one of the
current Supabase compatibility backends. These conventions are scoped to the
deployed Supabase architecture; they are not the post-Supabase target
direction accepted in ADR-0045.

---

Existing hosted Supabase compatibility backends use product-scoped projects
(Postgres with row-level security, GoTrue sign-in, Deno edge functions),
with the recorded HR/Careers exception. Library has no hosted project; no
new project is required by these conventions. Source lives
in the platform repository under `backends/<product>` after the verified
cutover. The native apps reach it only through the Rust core; the core's
requests are the contract. Read `docs/wiki/Backend.md`, `docs/wiki/Sync.md`
and `backends/README.md` before you start.

## Region, projects, environments

- Region `ca-central-1` for every project. Data about Canadians stays in
  Canada.
- Preserve the existing project/authorization boundaries documented in the backend wiki; never query, replicate or key across projects or extend the HR/Careers exception.
- Work against the local stack (`supabase start`) and a scratch branch.
  Nothing is applied to the live project from a session unless the founder
  explicitly authorizes that exact operational action: ordinarily a migration
  ends in a merge request, and the founder applies it.

## Migrations

- Timestamped SQL in `supabase/migrations/`, forward-only, idempotent
  where Postgres allows (`if not exists`, `create or replace`). A change
  to a live table is a new migration, never an edit of an old one.
- Every table has RLS enabled in the migration that creates it, with
  policies in the same migration. No table is reachable by `anon` unless
  the migration says why.
- Money and quantities are `numeric`, never `float` or `real`. The core
  selects them with `::text`; keep column names stable or the core's
  selects break.
- Names the core already sends (tables, columns, functions, error codes)
  are frozen. Find them by grepping the core
  (`core/dutiva-core/src/<domain>*.rs` for `/rest/v1/`, `/functions/v1/`,
  `/rpc/`, `/storage/v1/`) and the app's fake
  (`apps/<app>/test/fake_core.dart`) for refusal codes. A rename needs a
  core change in the same release.

## Row-level security

- Scope by `auth.uid()`: a person's own rows by `user_id`; an
  organization's rows through a membership table with role and, where
  the product has them, scopes and expiry.
- Write a test that enumerates what `anon`, a signed-in stranger, each
  role, an out-of-scope member and an expired grant can read and write,
  table by table (pgTAP or SQL run in CI). It is the evidence RLS holds.
- Verdict columns (statuses, scores, balances, findings, evaluations)
  are written only by edge functions with the service role, never by a
  client policy.
- Run `supabase db lint` and the security and performance advisors; fix
  every error-level item.

## Edge functions

- Deno, TypeScript, latest stable `supabase-js`. One function per
  product area with an `action` field, as the core already calls them.
- Verify the caller's JWT, then act with the least privilege needed.
- Refusals are JSON `{ ok: false, error: "<stable_code>" }` with the
  right status (400, 401, 403, 404, 409, 429). Codes are snake_case,
  stable and listed in the function's README; the app turns each into a
  sentence. `rate_limited` and `*_write_failed` mean "try later".
- Writes the core may resend carry an `opId`; apply each once (a unique
  constraint, not a read-then-write).
- Model calls go through the product's server-side AI gateway and its
  provider chain, with spend caps and per-route cost telemetry. Provider
  keys live only in function secrets. A crisis turn never reaches a
  model; it gets the product's fixed reply and 9-8-8.
- Push sends a wake with fixed text, never record content.

## Auth

- Email one-time codes. `redirect_to` lands on the product's app,
  `https://<product>.dutiva.ca/app` (ADR-0043); every app address must be
  on the project's redirect allow-list, which is a founder action.
- Self-serve sign-up unless an accepted ADR says otherwise (Invest's
  sign-in is invite-only today; Wellness's cloud AI is invite-only,
  decided on the server, ADR-0049).
- The email templates are bilingual and carry no emoji.

## Every person can leave

Each product has an export of all of the person's (or organization's)
rows and an erasure that deletes only that product's account and data.
Both are tested.

## Done means

Migrations and functions in a merge request; the narrowest relevant
`tool/gates_backend.sh <product>` modes pass; the RLS enumeration test and
function tests pass; the core's tests that name this product still pass
against the local stack where the platform's testing page says how; a
README section lists every function action, its body, its answer and its
refusal codes; and the founder actions are listed with exact commands.

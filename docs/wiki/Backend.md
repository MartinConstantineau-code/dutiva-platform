# Backend

Back to [Home](Home.md). Each product keeps its own Supabase project:
Postgres with row-level security, GoTrue for sign-in, and Deno edge
functions. There is no backend rebuild, and none of it lives in this
repository.

## Where the backend lives

| Product | Repository | Owns |
|---|---|---|
| Invest | `dutiva-canada/invest` | Migrations, RLS, the `invest-bot` and `invest-ai` edge functions, `docs/FACTS.md` |
| Wellness | `dutiva-canada/wellness` | Migrations, RLS, `mira-chat` and the portal functions, `docs/CANONICAL_FACTS.md` |

A schema or policy change happens there, in a migration. This repo
changes only the client side of the contract.

Each product's people live only in its own project. There is no shared
account, and nothing queries, replicates or keys across projects
([ADR-0002](../adr/0002-identity-and-cross-domain-memory.md), accepted).

## What the core calls (Invest)

All through `core/dutiva-core/src/supabase.rs`
([Sync](Sync.md#over-supabase) has the request and error handling):

| Call | Endpoint | Body or query |
|---|---|---|
| Request a code | `POST /auth/v1/otp` | `{ email, create_user: false }`: invite-only, so unknown emails get no code and no account |
| Verify a code | `POST /auth/v1/verify` | `{ type: "email", email, token }` |
| Renew a session | `POST /auth/v1/token?grant_type=refresh_token` | `{ refresh_token }` |
| Record cash | `POST /functions/v1/invest-bot` | `{ action: "record-cash", opId, accountId, kind, amount, note }` |
| Accounts | `GET /rest/v1/invest_accounts` | `id, name, kind, base_currency, cash_balance::text, status`, oldest first |
| Cash events | `GET /rest/v1/invest_cash_events` | `id, account_id, kind, amount::text, currency, balance_after::text, note, created_at`, newest first, limit 500 |

Every request sends the anon key as `apikey`. Reads and writes carry the
member's access token as the bearer, so RLS scopes every row to them.
Sign-in calls use the anon key as the bearer.

## The contract the core relies on

- **`invest-bot` applies each `opId` once.** A resend after a lost
  response must not post twice.
- **Refusals carry a stable code** in `error` (edge functions) or
  `error_code` (GoTrue). The app turns codes into sentences
  ([Invest app](Invest-App.md#failures-into-words)).
- **`ledger_write_failed` and `rate_limited`** mean "try later": the
  core keeps the entry queued instead of marking it rejected.
- **Numerics come back as text** through `::text` casts, so no amount
  passes through a JSON float.
- **The server computes balances** and writes `balance_after`. The
  device only shows them.

## Configuration

The apps contain no server address or key. Builds pass them in:

```bash
flutter run --dart-define=SUPABASE_URL=https://<project>.supabase.co --dart-define=SUPABASE_ANON_KEY=<anon key>
```

The anon key is public (the web app ships it too); RLS is what protects
the data. No service-role key, provider key or secret ever goes into a
client.

## Status

The live sync against the Invest project is **not verified yet**. It
needs `invest-bot` deployed with the `record-cash` action and an invited,
signed-in holder. That work is on hold while Supabase work is postponed
([Roadmap](Roadmap.md)).

## Planned

From ADR-0001, section 3:

- **Push** moves from web push to APNs and FCM (`portal-notify`), keeping
  the rule: push a wake with fixed text, never record content.
- **Sync endpoints** for change-feed reads and batched upserts under
  RLS, with server-side conflict rules for server-owned rows.
- **The AI gateway** gains spend caps and per-route cost telemetry.

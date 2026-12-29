# Backend: Invest

Investissement has server functions for selected investment features and account deletion. Research calls are restricted to the internal tier; this is not evidence of public availability. See [the product guide](Invest-App.md).

## More technical details

## Contents

- [Invest internal-tier confirmed identity](#invest-internal-tier-confirmed-identity)
- [Invest's edge functions](#invests-edge-functions)
- [Invest's exact decimal arithmetic](#invests-exact-decimal-arithmetic)
- [What the core calls (Invest)](#what-the-core-calls-invest)
- [Invest personal erasure](#invest-personal-erasure)

## Invest internal-tier confirmed identity

Invest's ADR-0050 call and research-idea surfaces are internal-tier only.
Migration `0069_internal_tier_confirmed_identity.sql` makes the database
predicate use the current server-side auth identity: either the caller has
the deliberate admin grant, or its current `auth.users` address is a
confirmed `@dutiva.ca` address. A bearer token's stale `email` claim is not
authority, and ordinary product access does not make an unconfirmed
internal-domain address internal. The edge functions apply the same rule to
the complete auth user object they resolve; a missing or unconfirmed
identity falls to the external tier. Calls and scores remain server-written
verdicts: even an internal holder cannot insert them directly through
PostgREST. The operator grant is evaluated on each request, so demoting an
admin to client removes the exception at once. The disposable
PostgreSQL/PostgREST harness also drives the real Invest-only core export:
confirmed owners receive their internal call, score, theme and idea-card
rows while unconfirmed or stale-identity bearers receive none.

## Invest's edge functions

Invest's server-side model calls refuse redirects before a target can
receive holder context, an image or a configured bearer key; the provider
authority written in the route row must answer the request itself.
OpenAI-compatible/Puter text completions and vision completions are read
through a 1 MiB declared/streamed transport ceiling before JSON parsing.
Bedrock text and vision both use ConverseStream; the adapter accumulates at
most 1 MiB of decoded model text and fails closed beyond it. This is
edge-memory headroom for malformed, compromised or hostile provider data,
not output policy. SDK-managed event/frame decoding before the adapter can
inspect it remains a separate boundary.

Invest's public market and live-web upstreams have separate outer transport
ceilings. Yahoo chart and CoinGecko quote bodies read at most 1 MiB before
decimal-preserving JSON parsing; Google News RSS and Brave result bodies
read at most 256 KiB before extraction; Yahoo's crumb body reads at most
4 KiB and each quoteSummary calendar body at most 64 KiB. CoinGecko quote
calls stop waiting after 15 seconds. These are edge-memory ceilings and
wall-clock backstops for provider-controlled data, not quote, news or
calendar policy; only small shaped quote fields, five results or one
earnings date are used. The cron sweep dispatch likewise stops waiting for
acceptance after 15 seconds, while the internal weekly-ideas generation call
has a 120 second transport backstop rather than generation policy.

## Invest's exact decimal arithmetic

Invest's TypeScript money path (`backends/invest/src/data/fx.ts`) keeps
values as scaled `BigInt` integers with 28 fractional decimal places, the
same fractional-digit ceiling as the core's decimal representation. Text
needing a nonzero twenty-ninth fractional digit is rejected as outside the
representation; it is never truncated into a nearby amount. Trailing zeroes
past the scale may be dropped because that does not change the value. A
multiplication or division whose exact result needs another digit rounds
half away from zero to the 28-place representation; it never truncates the
remainder toward zero. Member-entered grouping and decimal-mark validation
still happens before this representation is built.

PostgREST numeric columns are read together with text casts so JavaScript's
binary number parsing is never the authoritative value. That includes goal
targets and baselines and position target weights, not only cash, quantity
and price columns. Rule and goal verdicts compare those decimal strings
exactly; a price, weight, cash value or target differing only below binary
floating-point resolution still compares as a different number. Verdict
`eval_detail` keeps the observed decimal as text, while display formatting
may round it for the member. Goal pace warnings use the same fixed-decimal
arithmetic even though they are heuristic warnings rather than achievement
verdicts. Rule sanitization and goal acceptance preserve
canonical decimal text and reject precision outside the representation.
Whole-number JSONB criteria stay numeric because exact integers in the
safe range survive both JSON and JavaScript without reinterpretation,
letting pre-decimal-text clients continue to edit them. Fractional JSONB
criteria are text; a client too old to represent that text must leave the
rule uneditable rather than rewrite it through binary floating point.

The calls pass uses the same fixed-decimal path for position aggregation,
cash and sleeve room, entry levels, tranche sizes, trim quantities and the
non-registered gain estimate and the call scorecard. Their JSON payload carries these quantities,
prices and amounts as decimal text; numeric JSON remains readable for rows
written before the change. A tranche opens only on the exact decimal
comparison — there is no floating-point tolerance — and crypto/security
quantities floor by exact integer division. Tally's citation guard may turn
the text back into a number only to recognize a quoted figure; it is not
used to compute the call. The out-of-plan trade gate reads the same exact
marked book: a position at its cost cap stays exactly at it instead of
crossing through binary floating error; the momentum guardrail likewise
compares exact closes with no epsilon. Server-derived market technicals
(moving averages, returns, RSI and volatility) use the same scaled-decimal
arithmetic, including decimal square-root rounding, and their numeric
snapshot columns read through exact text aliases. Provider JSON is parsed
by a decimal-preserving scanner, so the provider's numeric text is not
collapsed to a binary double before canonicalization. The decision log's
trade evidence writes and reads quantity as canonical decimal text, so the
server's audit payload does not reshape a precise order quantity either.
Charter monitor verdicts use the same fixed-decimal path for invested
totals, holding and theme shares, sleeve drift, registered-room use,
drawdowns, pre-commitments and stress-edit triggers. Server evaluation
reads the exact marked book and casts daily snapshot values to text before
comparing them. `eval_detail` still carries legacy JSON-number fields for
display compatibility. Charter projection and signing checks — goal
funding, required-return solving, rehearsal scoring, runway estimation,
fee-drag what-ifs and lint thresholds — use the same fixed-decimal
arithmetic internally, then convert to JSON numbers only at the legacy
display boundary. The Charter body itself still stores plan amounts as
JSON numbers; numeric text a draft cannot preserve exactly in that
representation is refused rather than silently rounded, as is numeric
text in a holder-written clause. Server gates read the marked book only
through exact decimal text; the former numeric live-portfolio projection
adapter is no longer available for that path. Migrating the stored
Charter representation to decimal text is a separate compatibility
decision, not assumed here.

## What the core calls (Invest)

All through `core/dutiva-core/src/supabase.rs`
([Sync](Sync.md#over-supabase) has the request and error handling). Edge
JSON envelopes have transport memory ceilings before parsing: `invest-ai`
reads at most 8 MiB (room for one attachment at its existing
6,000,000-character base64 cap plus bounded text/routing fields), while
`invest-bot` reads at most 256 KiB for its ids, exact decimal text, dates,
notes and small rule/symbol arrays. The public `invest-invite` raw text
envelope reads at most 16 KiB, a conservative byte ceiling derived from its
existing 4,000-UTF-16-unit product cap. Oversize input is 413
`request_too_large`; these are not message-length product policies.

| Call | Endpoint | Body or query |
|---|---|---|
| Request a code | `POST /auth/v1/otp?redirect_to=https://invest.dutiva.ca/app` (encoded) | `{ email, create_user: false }`: invite-only, so unknown emails get no code and no account; `redirect_to` lands the mailed link on the app. GoTrue reads it from the query string only, and falls back to `site_url` when it is not on the allow list |
| Verify a code | `POST /auth/v1/verify` | `{ type: "email", email, token }` |
| Whose tokens | `GET /auth/v1/user` | Bearer the link's `access_token` — `accept_link` checks it before keeping a session |
| Renew a session | `POST /auth/v1/token?grant_type=refresh_token` | `{ refresh_token }` |
| Record cash | `POST /functions/v1/invest-bot` | `{ action: "record-cash", opId, accountId, kind, amount, note }` |
| Accounts | `GET /rest/v1/invest_accounts` | `id, name, kind, base_currency, cash_balance::text, status`, oldest first |
| Cash events | `GET /rest/v1/invest_cash_events` | `id, account_id, kind, amount::text, currency, balance_after::text, note, created_at`, newest first, limit 500 |
| Holdings | `GET /rest/v1/invest_positions` | `id, account_id, asset_class, symbol, quantity::text, avg_cost::text, currency, target_weight_pct::text, last_price::text`, oldest first |
| Prices | `GET /rest/v1/invest_market_snapshots` | `asset_class, symbol, source, price::text, currency:fundamentals->>currency, quote_name, as_of`, for the symbols held (`symbol=in.(…)`); skipped when nothing is held |
| Exchange rates | `GET /rest/v1/fx_rates` | `from_ccy, to_ccy, rate::text, as_of` |
| Daily values | `GET /rest/v1/invest_book_snapshots` | `mark_date, value::text, currency`, the whole book only (`account_id=is.null`), newest first, limit 400 |
| Market index | `GET /rest/v1/invest_benchmark_marks` | `mark_date, close::text` for `XEQT.TO`, newest first, limit 400 |
| Check-ups | `GET /rest/v1/invest_theses` | `id, asset_class, symbol, thesis, thesis_fr, intent, checks, status, eval_detail, last_evaluated_at, reaffirmed_at, broken_since, next_review`, oldest first |
| Answers | `GET /rest/v1/invest_check_answers` | `id, thesis_id, check_id, answer, created_at`, newest first, limit 2000 |
| Goals | `GET /rest/v1/invest_goals` | `id, title, metric, op, target::text, deadline, status, observed:eval_detail->>observed, last_evaluated_at`, oldest first |
| Topics | `GET /rest/v1/invest_scan_items` | `id, theme, direction, symbols, note, last_reviewed_at`, oldest first |
| Alerts | `GET /rest/v1/invest_signals` | `id, symbol, title, body, title_fr, body_fr, status, created_at`, kind `alert`, status `new` or `acknowledged`, newest first, limit 50 |
| Alert rules | `GET /rest/v1/invest_strategies` | `id, name, enabled, cadence`, oldest first |
| Rule runs | `GET /rest/v1/invest_bot_runs` | `id, strategy_id, status, created_at`, newest first, limit 100 |
| Answer a check | `POST /functions/v1/invest-bot` | `{ action: "answer-check", thesisId, checkId, answer }`; answers `{ ok, status }`; an exact retry of the latest answer inside the 24-hour correction window is folded by the database instead of duplicating history, while the evaluation still runs again |
| Questions | `POST /functions/v1/invest-bot` | `{ action: "save-checks", thesisId, checks, reason? }`; answers `{ ok, checks, status }`, or 409 `rewrite_reason_required` |
| Your data | `GET /rest/v1/<table>?select=*&user_id=eq.<me>&order=id.asc&limit=1000&offset=…` | each table of the copy, 1,000 rows a page |
| Erase the account | `POST /functions/v1/invest-bot` | `{ action: "delete-account", operationId }`; see Invest erasure below |
| Charter | `GET /rest/v1/invest_charters` | `id, version, status, body, change_reason, signed_at, signed_name, stress_edit, effective_at, confirmed_at, eval_state, eval_detail, last_evaluated_at, sync_revision`, newest version first |
| Write the Charter draft | `POST /rest/v1/rpc/invest_charter_draft_sync_write` | `{ p_operation_id, p_draft_id, p_base_revision, p_body, p_op }`; compare-writes or compare-deletes the member's one draft and exactly replays the durable receipt; direct member draft writes are closed |
| Decisions | `GET /rest/v1/invest_decisions` | `id, kind, what, why, expected, check_at, outcome, outcome_note, created_at`, newest first, limit 200 |
| Sign, confirm, withdraw, answer | `POST /functions/v1/invest-bot` | `{ action: "sign-charter", draftId, name, reason, baseRevision, body, operationId }`; `{ action: "confirm-charter" \| "withdraw-charter", id, operationId }`; `{ action: "answer-decision", id, outcome, note, operationId }`. All four commit through service-only `invest_charter_lifecycle_commit`, which revalidates state and writes the lifecycle mutation plus durable exact retry receipt atomically; `invest_charter_lifecycle_replay` lets the edge return that receipt before first-time preconditions |
| Conversations | `GET /rest/v1/invest_chat_threads` | `id, title, closed_at, updated_at`, most recent first, limit 50 |
| Messages | `GET /rest/v1/invest_chat_messages` | `id, thread_id, role, content, action, action_undone, sources, feedback, created_at` for those threads, newest first, limit 600; one thread's, oldest first, after a turn |
| Review inbox | `GET /rest/v1/agent_suggestions` | `id, kind, title, title_fr, payload, created_at`, status `pending`, newest first, limit 100 |
| A turn | `POST /functions/v1/invest-ai` | `{ action: "chat", text, threadId }` (never a crisis turn: the device keeps it); answers `{ ok, threadId, messageId, reply, actions, warnings, crisis? }` |
| Reaction, undo, status | `POST /functions/v1/invest-ai` | `{ action: "reaction", messageId, event }`; `{ action: "undo-chat-action", messageId }`; `{ action: "model-status" }` |
| Accept a proposal | `POST /functions/v1/invest-bot` | `{ action: "accept-suggestion", suggestionId }` |
| Dismiss a proposal | `PATCH /rest/v1/agent_suggestions?id=eq.…&status=eq.pending` | `{ status: "dismissed", resolved_at }` |
| Orders | `GET /rest/v1/invest_orders` | `id, account_id, asset_class, symbol, side, quantity::text, mode, order_type, limit_price::text, status, signal_id, strategy_id, requested_price::text, executed_price::text, executed_at, note, error, cooling_until, override_reason, created_at`, newest first, limit 500 |
| Fills | `GET /rest/v1/invest_order_fills` | `id, order_id, account_id, asset_class, symbol, side, quantity::text, price::text, currency, avg_cost_at_fill::text, filled_at`, newest first, limit 2000 |
| Watchlist | `GET /rest/v1/invest_watchlist` | `id, asset_class, symbol, created_at`, oldest first |
| Recurring | `GET /rest/v1/invest_recurring_contributions` | `id, account_id, amount::text, cadence, next_run_on, enabled`, oldest first |
| Scenarios | `GET /rest/v1/invest_stress_scenarios` | `id, name, shocks`, oldest first |
| Draft an order | `POST /rest/v1/invest_orders` or `PATCH ?id=eq.…` | the holder's own row with `user_id`, `Prefer: return=representation`; still online because it can become a verdict-bearing order |
| Approve or cancel | `PATCH /rest/v1/invest_orders?id=eq.…&status=in.(draft,queued)` | `{ status: "queued" \| "cancelled" }`; an empty answer (or `order_not_open`) means it was no longer open |
| Unwatch, stop, forget | `DELETE` on the table `?id=eq.…` | |
| Record a trade | `POST /functions/v1/invest-bot` | `{ action: "execute-order", orderId, fillPrice, quantity: null, reason?, expected?, glass? }`; answers `{ ok }`, `{ ok, status: "cooling", coolingUntil }`, or 409 `charter_out_of_plan`, `charter_reason_short`, `charter_cooling`, `charter_guardrail_*` with `breaks, glass, needs, words, minWords, coolingUntil` |
| A past trade | `POST /functions/v1/invest-bot` | `{ action: "import-fill", orderId, price, quantity, filledAt? }` on a draft filed with note `import` |
| Dividend, split | `POST /functions/v1/invest-bot` | `{ action: "record-dividend", accountId, symbol, amount }`; `{ action: "record-split", accountId, symbol, ratio }`; a split also accepts a client-supplied `opId` |
| Alert triage | `PATCH /rest/v1/invest_signals?id=eq.…` | `{ status, dismissed_at }` (the day only when dismissed) |
| Overnight | `GET /rest/v1/invest_signals` | `id, title, body, title_fr, body_fr, created_at`, kind `insight`, status `new`, in the feed, newest first, limit 5 |

Every request sends the anon key as `apikey`. Reads and writes carry the
member's access token as the bearer, so RLS scopes every row to them.
Sign-in calls use the anon key as the bearer. Browser-facing edge functions
answer through the shared allowlist in `_shared/cors.ts`: preflights and
responses are stamped at the `Deno.serve` boundary with `withCors(req, ...)`,
so the canonical HR and Careers origins receive their own origin rather than
the marketing fallback.

## Invest personal erasure

Invest erasure is the authenticated `POST /functions/v1/invest-bot`
`{ action: "delete-account" }` call. Chat bytes are outside Postgres, so
the function first removes the caller's deterministic `chat/<uid>` storage
prefix and stops before touching the account when that fails. Migration
`0057_atomic_account_erasure.sql` then performs the database erasure in
one `invest_erase_account` transaction (with its 0055 operation receipt): it locks every member-keyed table,
refuses any unknown public table carrying `user_id` as a schema gap,
deletes the rows and the `auth.users` identity together, verifies that no
member-keyed rows remain, and commits only a minimal
`invest_erasure_cleanups` receipt naming the storage prefix.

The post-commit pass sweeps that prefix again, catching a concurrent
device upload admitted just before the database locks. If storage removal
still fails the response is `delete_incomplete` with
`accountDeleted: true`, never success; the durable receipt remains and
every `run-all` sweep retries it for 48 hours after erasure — long enough
to cover the tail of a still-valid access token on another device — and the
receipt is deleted only after a final empty sweep once that window closes;
that final sweep is also what marks the operation receipt `complete`.
A member-facing failure therefore never claims
that bytes or rows are gone when they are not, while the server retains
exactly the minimum operational state needed to finish the erasure.

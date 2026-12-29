# Backend

Some Dutiva features need a service outside the device, such as signing in, shared work or sending notifications. This page describes the services actually represented by the current code, not the future server design. See [how Dutiva works](Architecture.md) and [the approved direction](../adr/0045-local-first-storage-backend.md).

## More technical details

## Contents

- [Where the backend lives](#where-the-backend-lives)
- [Outbound redirect boundary](#outbound-redirect-boundary)
- [Organization assistant upstreams](#organization-assistant-upstreams)
- [Lost-response erasure operation receipts](#lost-response-erasure-operation-receipts)
- [Native handling of incomplete erasure](#native-handling-of-incomplete-erasure)
- [The contract the core relies on](#the-contract-the-core-relies-on)
- [Configuration](#configuration)
- [Status](#status)
- [Planned](#planned)

Back to [Home](Home.md). This page describes current implementation and
compatibility state, not the [accepted backend target](../architecture/backend/architecture.md).
Existing hosted projects use Postgres with row-level security, GoTrue
for sign-in and Deno edge functions; HR/Careers has its recorded shared
project, and Library has no hosted project. Supabase is a compatibility
backend, not a mandatory future dependency. There is no merged product
database. Since the
verified production cutover recorded in
[`backend-cutover-verification.md`](../validation/backend-cutover-verification.md),
product-owned backend source lives in this repository under `backends/`:
a schema, policy or function change is made here, validated locally or in
CI, then deployed to only that product's project. Other Dutiva repositories are retired and are not implementation or claim inputs. The [web cutover gap](Roadmap.md#known-gaps) records public functions that still need replacement or explicit retirement.

Detailed split pages:

- [Backend-Library](Backend-Library.md)
- [Backend-Press](Backend-Press.md)
- [Backend-Ops](Backend-Ops.md)
- [Backend-Sentinel](Backend-Sentinel.md)
- [Backend-Invest](Backend-Invest.md)
- [Backend-Wellness](Backend-Wellness.md)
- [Backend-HR-Careers](Backend-HR-Careers.md)

## Where the backend lives

| Product | Backend source | Supabase project | Owns |
|---|---|---|---|
| HR and Careers | `backends/hr` | `khtwpxnvziiyplaflwru` | the recorded shared HR/Careers project, migrations, RLS and edge functions |
| Invest | `backends/invest` | `agzqfnalvgzlyhclwllm` | migrations, RLS, `invest-bot`, `invest-ai` and `invest-sweep-health` |
| Wellness | `backends/wellness` | `oxvlggxlovwcdrzfgmcm` | migrations, RLS, `mira-chat` and portal functions |
| Press | `backends/press` | `eaiznmniqpqajmxjipnm` | migrations, RLS and edge functions |
| Ops | `backends/ops` | `gihgqwxcrpvnlabnhfdx` | migrations, RLS and edge functions |
| Sentinel | `backends/sentinel` | `jtvclevrecfdfsszodyl` | migrations, RLS and edge functions |
| Library | `backends/library` | none | local schema/RLS plus undeployed reference `library-storage`/`library-sync`/`library-sweep` and portable direct-PostgreSQL endpoint source only; no project, bucket, production endpoint or hosted deployment yet (ADR-0055) |

`tool/backend_deploy.sh` inventories and deploys product-scoped edge
functions through Supabase's server-side bundler. It deliberately never
prunes functions or pushes schema migrations; production migration pushes
are a separate reviewed operation, with HR's duplicate-prefix archaeology
handled by `tool/backend_hr_migration_workdir.sh`.

`tool/check_backend_project_isolation.py` keeps the project boundary
executable in production backend inputs. Migrations, schema snapshots and
edge-function source must not hard-code another product's concrete Supabase
project URL, and must not introduce `postgres_fdw`, `dblink`, foreign tables
or servers, or custom replication publications/subscriptions. Library has no
approved project ref yet, so no concrete Supabase project URL is allowed in
its backend inputs until that separate provisioning decision is made.
`tool/backend_project_isolation_test.py` mutation-proves the scanner.

Each product `supabase/config.toml` is deployment input, not reference
commentary: a public endpoint, cron worker authenticated by its own secret,
provider webhook, or member endpoint that must accept a durable erasure
receipt after JWT expiry explicitly pins `verify_jwt = false`. The in-handler
public/secret/member authentication remains the real boundary; member-facing
functions without that requirement stay on the gateway JWT path.
`tool/backend_edge_config_test.py` and `tool/sentinel_config_test.py` guard
the reviewed inventory. Source configuration is not evidence that production
has been redeployed.

Migration files do not open, commit, roll back or savepoint their own outer
transaction: the migration runner owns that boundary, and an embedded `COMMIT`
would make a runner failure look applied while leaving partial schema or data
changes. Every product backend ledger (Press, Ops, HR, Invest, Wellness, Sentinel
and Library) is covered by migration-contract regressions.

Disposable SQL validation uses a local PostgreSQL 18 or newer cluster when one
is installed. Older local PostgreSQL cannot replay the current migration
syntax, so `tool/backend_checks_local.sh` instead starts a loopback-only
`postgres:18` Docker container and removes it at exit. The official image
first starts a socket-only temporary initialization server, stops it, and then
starts the durable TCP server, so an in-container readiness probe is not
evidence that the host/client TCP path is usable. Every Docker-backed SQL or
live harness therefore uses shared `tool/wait_postgres.sh` against the exact
client host and port. The helper requires a real `select 1` SQL read to remain
successful for at least two seconds before migrations are applied;
`pg_isready` alone is not readiness evidence. GitLab's disposable PostgreSQL
service jobs use the same rule. Both database paths use a fresh synthetic
database; neither touches a real project.
`tool/backend_checks_local.sh wellness-postgrest` additionally replays
Wellness's migration chain in disposable PostgreSQL behind real PostgREST,
then races authenticated journal/record operations over HTTP to prove the
member-row exact-retry, altered-operation `key_conflict` and
delete/tombstone barriers at the transport a client uses.
`tool/backend_checks_local.sh invest-postgrest` does the same for Invest's
server-ordered member-row admission and legacy direct-write compatibility,
including exact retry, altered-operation `key_conflict`, never-present
delete/upsert ordering, late tombstone no-ops, uppercase UUID keys and the
legacy merge/delete race. It also drives the real public Invest facade through
a Supabase-shaped loopback gateway for a watchlist upsert/delete round trip,
including a committed response dropped before the caller so the durable
operation's exact retry is exercised. Only the public path/auth shape and
unrelated empty assistant read are fixture-shaped, while row transport, JWT
authorization, RLS, receipts and triggers run in real PostgREST/PostgreSQL. They are still loopback-only
synthetic evidence, not a Supabase project or deployment proof.
The contract also rejects statements that cannot run inside the runner's
transaction, such as concurrent indexes, `VACUUM` and database-level role or
system operations. These static deployment-auth and migration contracts run in
`tool/gates.sh` and in the untagged `backend-static-contracts` branch and
merge-request job; `tool/ci_static_contracts_test.py` pins that executable
coverage. Product SQL, Deno and Vitest validation use the same
`tool/gates_backend.sh <product>` entrypoint locally and in CI, so one
backend can be checked without paying for the others. A configured job is
not pipeline evidence: shared-runner quota, temporary project-runner
validation and the optional local full-gates runner remain separate
release-readiness evidence concerns.

Each product's people live only in its own project. There is no shared
account, and nothing queries, replicates or keys across projects
([ADR-0046](../adr/0046-identity-privacy-security.md), accepted).

## Outbound redirect boundary

Server-side outbound calls name their redirect behaviour. Credentialed,
mutating, inference, speech and external-processor calls refuse redirects:
a redirect must not carry member or organization content, a signed URL,
an access token or a provider key to a host the route did not select.
Canonical public market, threat-intelligence, DNS and certificate feeds
also fail rather than silently accepting an unselected host. The law
monitor follows at most three public legislation-page moves manually,
revalidating every target as credentialless HTTPS on the reviewed
law-authority host set before contact and recording the final address;
Press's member-chosen public URL reader follows redirects manually,
revalidating every hop as public HTTP(S) before contact.

## Organization assistant upstreams

Press, Ops and Sentinel dispatch server-side model completions through
their shared `_shared/modelUpstream.ts` shape. Those calls refuse redirects
before a target can receive organization context or a configured bearer
key; the provider authority written in the route row must answer itself.
Successful non-streamed completion responses are read through a 1 MiB
declared/streamed byte ceiling before JSON parsing; oversize, malformed or
unreadable upstream data remains an ordinary upstream failure. This is an
edge memory/cost ceiling for a malformed, compromised or hostile provider,
not an output-length policy. Press's live-web Brave, Google News RSS and Wikipedia responses are
also read through a 256 KiB ceiling before parsing. The public newsroom's
Press RPC reads enforce its 2 MiB answer ceiling while streaming, rather
than buffering the whole body before comparing its length.

Sentinel's public security-evidence upstreams are bounded before JSON
parsing. CISA KEV reads at most 8 MiB, NVD's recent-CVE page at most
16 MiB, GitHub advisories at most 4 MiB, DNS-over-HTTPS answers at most
64 KiB and crt.sh certificate-log answers at most 4 MiB. These are outer
edge-memory ceilings for provider-controlled data, not feed or evidence
policy; oversized data keeps the ordinary stalled-feed or failed-check
path rather than being buffered whole.

Press, Ops and Sentinel member/cron JSON envelopes also have transport
memory ceilings before parsing. `press-ai`, `ops-ai` and `sentinel-ai` read
at most 32 MiB, room for four image data URLs at their existing
7,000,000-character caps plus bounded text/context and routing fields; one
Press kit upload is smaller than that. `sentinel-bot` reads at most 16 MiB,
room for the worst UTF-8 encoding of an nmap report at its existing
five-million-code-unit cap plus ids and small routing fields. `press-desk`
and `ops-sweep` read at most 64 KiB for their action, ids and small routing
fields. `sentinel-probe` reads at most 64 KiB for one asset id and check
kind. Oversize input is 413 `request_too_large`; these are edge-memory
ceilings, not product input-size policies.

## Lost-response erasure operation receipts

The native core creates one random `operationId` in the encrypted vault
before the first account-erasure call and reuses that exact id on retry.
The server commits the matching service-role operation receipt in the same
transaction as the auth-account deletion: Invest
`invest_erasure_operations` (migration 0055), Wellness
`portal_erasure_operations` (migration 20261214000200), HR/Careers
`personal_erasure_operations` (migration 0287, moved from `started` to
`account_deleted` by the auth-delete trigger), Press
`press_erasure_operations` (migration 0016), Ops
`ops_erasure_operations` (migration 0013), and Sentinel
`sentinel_erasure_operations` (migration 0014). Thus a lost response is
distinguishable from a pre-commit failure: retrying the bearer operation id
can only finish or acknowledge the erasure receipt it names; it cannot read
member data or delete a different account. `complete` is not an early
request-success marker: for deterministic-prefix storage it is written only
when the final post-token-window sweep is about to retire the cleanup
receipt, and for exact-key/no-storage products only after their committed
cleanup or verification work is done. A replay during the live sweep window
may still answer that the member need not act, but the operation receipt
remains internally incomplete until that final state exists.

How long a `complete` operation receipt itself may be retained is still an
unresolved founder privacy/data-retention decision. Deleting it immediately
would make a very late duplicate indistinguishable from a forged or mistaken
id; retaining it forever keeps operational metadata longer than erasure
requires. Until that decision is made, implementations must not silently
purge or repurpose the receipt.

Those erasure endpoints are `verify_jwt = false` in their product
`supabase/config.toml` files so an expired or already-deleted member JWT can
reach this narrow recovery path instead of being rejected generically at the
gateway. This does not delegate authentication to the gateway: every initial
member action still authenticates the bearer inside the function (and sweeps
use their in-band secrets), while the unauthenticated path is limited to a
high-entropy operation id whose receipt already exists.

## Native handling of incomplete erasure

The products above use `delete_incomplete` only after the auth-account
transaction has committed. The core therefore treats that code as terminal
account closure, not as a retryable refusal: it wipes the device first and
then returns `Rejected("delete_incomplete")` so the app can say what is
still unfinished. The apps show the shared bilingual `ErasureText.serverFinishing`
message: the account is closed, some server files still need deletion, and
the member does not need to try again. The core never turns that state into
success; a pre-commit refusal still leaves the device signed in and its
local records intact.

## The contract the core relies on

- **`invest-bot` applies each operation once.** A resend after a lost
  response must not post twice; the same `opId` with a different account,
  kind, amount or note is 409 `op_id_conflict`. A dividend's key is always
  derived from the entry's account, symbol, amount, note and recording day,
  so older clients' fresh random keys cannot duplicate it. A split without
  a key derives one the same way from its canonical ratio text, and the
  database-owned position write remembers the key that last moved it.
  Accepting a suggestion carries the
  suggestion's own id the same way, so a retry cannot duplicate its cash,
  order, schedule or other single-row write.
- **A fill settles in one database transaction.** `execute-order` hands
  the computed order, cash, fill and position writes to
  `invest_execute_fill`; either the whole settlement exists or none of it
  does. Positions and portfolio history are server-written rows, and a
  client cannot delete an account ledger. A backdated import may append
  behind the position's existing fills, never before them. Cash settlement
  converts the fill through the one exact FX path when the quote currency
  differs from the account currency. Price and stored cost basis must remain
  in one currency: if the symbol's current quote currency no longer matches
  the position's stored cost-basis currency, execution fails closed as
  `fill_currency_mismatch` rather than mixing them. If the quote has no
  currency fact, execution fails closed as `fill_currency_unknown`; the
  position or account currency is never substituted for an unknown quote
  currency. A usable snapshot currency is trimmed and uppercased before
  settlement. Every new fill stores that execution-time currency with its
  price and cost basis; the settlement RPC requires it and rejects a
  mismatched position currency at the database boundary too. Rows written
  before migration 0067 keep `currency` null:
  their execution-time currency was never stored and is not backfilled by
  inference. The annual export carries the key explicitly, including null
  for those legacy rows, and the client refuses unknown or blank currency
  rather than sharing an unlabeled or partial CSV. Currency conversion or
  re-denomination of existing cost basis is not implemented.
  Quantities, prices and split ratios typed by a member are normalized in
  the core from its strict locale rules: grouping separators are accepted
  only in their proper places, and ambiguous fractional text is refused
  rather than guessed. The edge repeats the canonical positive fixed-input
  boundary (never zero or negative, at most 1,000,000,000,000, and at most
  28 fractional digits, including trailing zeros past that width) for
  quantities, prices and split ratios because the
  edge is not the trust boundary. Migration `0071_fill_numeric_bounds`
  repeats magnitude and precision validation for fill quantity/price and
  exact fixed-precision/nonnegative/finite validation for settlement
  numerics
  inside `invest_execute_fill`, so direct callers cannot turn an
  over-precision input into a generic internal error or write rows the
  fixed-precision client cannot represent. Refusals stay stable as
  `invalid_quantity`, `invalid_price`, `invalid_ratio` or
  `invalid_settlement`.
  Migration `0073_split_position_bounds` moves split execution into the
  service-only `invest_apply_split` transaction. The RPC locks the account
  and position in settlement order, requires exactly one matching position
  (an asset-class ambiguity fails closed), repeats the positive member-ratio
  boundary, calculates scale-28 quantity multiplication and average-cost
  division with exact integer-scaled half-away arithmetic, writes the
  operation key, and returns replay evidence for an exact retry. Position
  rows carry nonnegative finite scale-28 quantity/average-cost constraints,
  so a direct service write cannot store numerics the fixed-decimal client
  cannot represent. Existing rows whose extra fractional digits are only
  zeros are canonicalized; truly invalid rows fail migration validation
  closed.
  Member cash entries have the narrower cash contract: positive, at most
  1,000,000,000 and at most two fractional digits, including trailing zeros
  past cents. `record-cash` and assistant-created recurring contributions
  repeat that boundary before ledger arithmetic or row insertion. Migration
  `0072_member_cash_amount_bounds` repeats it inside `invest_post_cash` and
  `invest_post_cash_once`, and constrains direct recurring-contribution row
  writes. Existing rows whose extra fractional digits are only zeros are
  canonicalized without changing value; truly invalid rows fail validation
  closed rather than being repaired by inference. Refusals stay stable as
  `invalid_amount`, while zero and negative postings keep their existing
  `amount_nonpositive` code.
- **Refusals carry a stable code** in `error` (edge functions) or
  `error_code` (GoTrue). The app turns codes into sentences
  ([Invest app](Invest-App.md#failures-into-words)).
- **`ledger_write_failed` and `rate_limited`** mean "try later": the
  core keeps the entry queued instead of marking it rejected.
- **Numerics come back as text** through `::text` casts, so no amount
  passes through a JSON float.
- **Replicated member rows are server-ordered.** Invest migration
  `0039_row_sync` adds the watchlist, recurring-contribution and scenario
  tombstone ledger; `0056_server_ordered_row_sync` makes server stamps and
  `sync_revision` the only ordering authority; `0065_row_sync_exact_receipts`
  binds retry receipts to exact mutation facts; and
  `0068_row_sync_admission_serialization` serializes independent admissions
  for one member row before mutation, keeps legacy direct row writes in the
  same atomic tombstone boundary, and keeps tombstone stamps/revisions
  server-owned while preserving the legacy upsert path without letting a
  late upsert recreate deletion evidence beside a live row. Device clocks
  never decide conflicts.
- **The server computes balances** and writes `balance_after`. The
  device only shows them.
- **Invest expectation research is deterministic before it is modelled.**
  Market sync keeps estimate inputs in `invest_market_snapshots.fundamentals`
  as one dated scrape-owned snapshot, refreshed best-effort and bounded per
  sweep. The public analysis page wins field by field, key statistics fill
  gaps, and the cookie/crumb quoteSummary payload already used for asset
  identity fills omitted inputs; `estimatesSource` records which of those
  Yahoo surfaces contributed rather than hiding the mixed provenance.
  `reverseImpliedShadow`, `bankResidualIncomeShadow`,
  `insurerResidualIncomeShadow`, `reitDistributionShadow`,
  `cyclicalNormalizedEarningsShadow` and `deepGapShadow` there are transitional
  shadow artifacts only; call evaluation reads none of them. Bank-shaped
  equities additionally carry the deterministic
  `bank_residual_income_shadow_v1` artifact and insurer-shaped equities the
  deterministic `insurer_residual_income_shadow_v1` artifact: dated Yahoo
  inputs are translated through explicit residual-income assumptions into
  required return on equity, never fair value, a target,
  evidence, or proof about bank/insurer operations, while the owner-cash-flow
  model remains unsupported for those shapes. REIT-shaped equities carry
  `reit_distribution_shadow_v1`, translating visible distribution yield into
  required perpetual distribution growth without treating distributions as
  FFO/AFFO or proving payout safety. Deep-cyclical equities carry
  `cyclical_normalized_earnings_shadow_v1`, translating market value over at
  least four years of consistently denominated average accounting earnings
  into required perpetual normalized-earnings growth without claiming the
  window spans a full cycle or that accounting earnings are cash flow. Supported
  operating companies additionally carry the deterministic
  `deep_gap_shadow_v2` artifact: dated revenue-growth inputs are translated
  through visible margin and cash-conversion scenario assumptions into a
  low-confidence owner-cash-flow evidence range, then compared with the
  reverse-implied requirement using combined uncertainty. The cautious case
  applies bounded five-year margin/conversion compression; the base and strong
  cases assume stable economics rather than inventing improvement. It is never
  direct cash-flow evidence, proof, a probability, or a call input. Successful
  estimate refreshes also write the
  first frozen row for that date/model into `invest_expectation_snapshots`;
  `invest_expectation_outcomes` later measures those frozen rows at 1, 3, 6
  and 12 months against `XEQT.TO` as research-only calibration evidence,
  including CAD-normalized returns when dated FX history is available.
  `invest_expectation_calibration_reports` stores the derived daily aggregate:
  coverage by model/version and benchmark-adjusted outcome buckets by shallow
  or deep model, gap, confidence and horizon; shallow confidence is explicitly
  `unscored` rather than borrowing the reverse-implied input-fit confidence.
  It is generated deterministically
  from bounded frozen rows, carries explicit research-only limitations, and is
  internal-read/service-write like the source rows. The internal `invest-ai`
  calls read returns the newest same-version report as a server-written JSON
  envelope (`calibrationReport`) beside calls and scores. A read failure or a
  malformed/non-research report is explicit, never silently treated as a good
  report; the device caches the envelope as opaque evidence and does not
  recompute any aggregate or activation rule from it. None of these tables
  contains holder-private positions, theses or notes, and none changes a
  stance. Equity calls use only the shallow expectation gap as
  positioning evidence: a fragile gap stops a fresh entry, a favorable one only
  supports it, and unknown inputs are named missing. Weekly internal ideas
  receive the same deterministic rows before the model turn; their payloads
  carry curated expectation and evidence-input fields, while advice-like
  wording and citations outside the supplied rows are rejected. Official SEC
  8-K guidance excerpts, verified cross-listed Canadian SEC 8-K/6-K excerpts,
  and issuer-verified Canadian GlobeNewswire guidance excerpts may ground
  model-proposed guidance atoms, but atoms survive only when deterministic
  validation proves their citations, shape, independence, horizon, units and
  explicit excerpt numbers. Accepted official document excerpts persist in
  shared internal `invest_guidance_documents` rows with source and extractor
  provenance. When guidance and consensus are commensurate, deterministic code
  may add a low-confidence guidance-minus-consensus divergence atom; it is a
  cited comparison input, never independent evidence, a score, or a call gate.
  PR Newswire, Business Wire and SEDAR+ are not scraped; they require
  authorized full-text access before ingestion.

## Configuration

The apps contain no server address or key. Builds pass them in:

```bash
flutter run --dart-define=SUPABASE_URL=https://<project>.supabase.co --dart-define=SUPABASE_ANON_KEY=<anon key>
```

The anon key is public (the web app ships it too); RLS is what protects
the data. No service-role key, provider key or secret ever goes into a
client.

Public HR intake (beta and support) hashes rate-limit identities with
`PUBLIC_INTAKE_SALT` (or `SUPPORT_NOTIFY_SECRET` during the transition);
without either secret the endpoint fails closed rather than using a known
salt. Its IP identity is the platform-controlled `cf-connecting-ip`, never
the caller-influenced first `x-forwarded-for` entry; where the platform
header is absent locally, requests share the limited `unknown` bucket. Before
commercial public intake opens, operations must set `CAPTCHA_SECRET_KEY`,
`CAPTCHA_PROVIDER` and `PUBLIC_INTAKE_REQUIRE_CAPTCHA=true`: the last flag
makes a missing CAPTCHA secret fail closed, so the control cannot be lost by
configuration drift.

## Status

As of 2026-12-06:

- **Invest's backend implementation is present in `backends/invest`, but
  live rollout is not verified here.** The canonical tree carries
  `record-cash` with `opId` handling in `invest-bot`, the memory vault in
  migration `0030_invest_memory_vault`, its housekeeping schedule in `0034`,
  and `invest-ai` reading `invest_memory_items`. The legacy Invest
  repository is historical reference only. Confirming that these migrations
  and functions are applied/deployed, then running a sync with an invited
  signed-in holder, remains open.
- **Wellness's memory vault is live.** `portal_memory_items` has been
  applied since 2026-11-20 and `mira-chat` reads
  `portal_memory_context`. The housekeeping and device-token migrations
  were applied 2026-11-28. A real native member turn still has not been
  watched end to end.
- **`portal-notify` implements all three push channels.** Web push,
  APNs and FCM all send the same fixed-text wake, with dead tokens
  pruned. Wellness's platform apps now implement owner-scoped token
  registration, rotation refresh and removal; native delivery remains
  inactive until the founder sets the APNs/FCM secrets, supplies
  Android's client Firebase configuration, completes iOS signing and
  verifies a live wake on hardware.
- **AI-gateway controls are implemented but inactive.** Wellness and
  Invest carry provider-chain routing tests, OpenRouter zero-retention
  routing preferences, priced cost telemetry and spend/usage ceiling
  machinery. Cloud provider rows remain disabled, Dutiva cloud AI is off
  under ADR-0047, and live budget/alert behaviour is unverified.

## Planned

From ADR-0043:

- **Generic sync endpoint consolidation** beyond the implemented
  product-specific compare-and-write RPCs. The inventoried mutable-row
  surfaces now use server-ordered idempotent admission; remaining work is
  architectural consolidation, migration/deployment verification, legacy
  direct-write cutover decisions and any newly discovered feature-specific
  surface.
- **Native push activation**: founder-set Apple/Firebase secrets, the
  Android client Firebase dart-defines, iOS signing-capability
  verification and a live wake on Android/iOS hardware. Token registration
  itself is implemented.
- **Cloud re-enable verification** after the legal/consent gate: active
  budget values, cost alerts, evals, provider enablement and rollback.

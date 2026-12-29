# Cost audit — 2026-12-28

**Status:** draft point-in-time audit (2026-12-28); billing figures are
dated evidence, not standing truth — re-run before relying on them.

Evidence-gathered audit of everything the platform currently pays or could
pay, read-only, against the founder's refined rule: **cost is a
configuration choice, never an architectural requirement** — a complete
zero-cost configuration must always exist, paid convenience substitutions
are legitimate, and both modes coexist. This audit changes nothing; each
surface lists its finding, its current cost, and the zero-cost-compatible
configuration the rule requires to exist.

## Headline: one recurring cost exists

**Vercel Pro, $18/month** (billed cost December 2026 to date, FOCUS billing
export, team `dutiva-canada`, single member). Every other metered surface
measures zero or is inside the Pro plan's included usage credits
(all usage-billed lines round to $0.000000001 — effective usage value
≈$9.89/month, fully absorbed by plan credits).

## Surface-by-surface

### 1. Vercel hosting — $18/month, convenience, keep for now

- **What pro buys:** the team itself. Vercel's Terms of Service (updated
  2026-10-19, section 4) restrict Hobby to "personal or non-commercial
  use". Dutiva is unambiguously commercial — dutiva.ca markets a paid
  product — so **hobby is not a compliant downgrade path even though usage
  would fit hobby limits trivially**. The $18/month is therefore the
  minimum cost of hosting this marketing surface *on Vercel at all*.
- **Usage is negligible:** bandwidth and function invocations are rounding
  errors; largest usage value is deployment storage ($8.49/month effective,
  credit-absorbed) — old deployments accumulating. No action needed.
- **Zero-cost configuration the rule requires:** the marketing site is
  static plus a handful of serverless routes (the invest-sweep cron being
  the active one). GitLab Pages (same platform as the repo, free,
  commercial use allowed) or Cloudflare Pages can host the static surface
  at $0; the cron routes either retire with their products (invest-sweep
  retires when invest does) or move to free-tier schedulers. This
  migration is real but bounded work — it exists as an option, which is
  what the rule requires. **Recommendation: treat Pro as the approved
  convenience expense for now; revisit at launch or when it exceeds
  ~$20/month.** Cancelling pro today would force the migration work
  immediately for $18/month of savings — poor trade while build velocity
  matters more.
- **Cleanup observed:** the `dutiva-deploy-probe-*` project visible in
  early-December billing no longer exists in the project list — already
  cleaned. Three projects remain: `dutiva-website` (active),
  `invest` and `dutiva-wellness` (frozen, negligible usage; they retire
  with their products' decommissioning).

### 2. The POSTGRES_* env vars mystery — solved, zero cost

`dutiva-website` carries `POSTGRES_URL`/`POSTGRES_*` variables. They are
**not** a paid database: they come from the free Supabase↔Vercel
integration (`icfg_XtGAR7Y8qhM9NnUN8ukj3HmN`, capabilities `billable:
false`), which syncs connection env vars from the linked Supabase project
into Vercel. No metered resource exists on the Vercel side. Whether the
site's code still uses them is a code question, not a cost one — no
action on cost grounds.

### 3. Supabase — presumed free tier, verification step outstanding

The management API token on this machine is invalid (HTTP 401), so plan
tiers could not be read programmatically. Circumstantial evidence for
free tier everywhere: no paid-plan feature usage appears in any product
inventory, the founder reports no payment recollection, and free is the
default. **One-click verification for the founder:** open
https://supabase.com/dashboard/org/_/billing for each org and confirm
"Free" — or provide a fresh access token and the audit completes
programmatically. Either way, the decommission direction removes most of
these projects entirely; HR's project stays on free tier.

### 4. AI providers — zero current spend in decommission scope

- Invest: every AI provider row lands `enabled = false` by migration
  design (0025, 0028 — "Everything lands switched off"). The daily
  invest-sweep cron is **deterministic** — it evaluates goals/rules and
  refreshes headlines; verified: no LLM invocation in the invest-bot
  handler. Market data is Yahoo Finance scraping, free. **The daily cron
  currently costs nothing beyond trivial compute.**
- Bedrock/OpenRouter provider rows exist but disabled; even their keys
  being configured costs nothing while disabled.
- HR's Advisor is the platform's real AI surface — outside decommission
  scope. Its usage is pay-per-token convenience metering, inherently
  compatible with the rule because the zero-cost configuration
  (ADR-0018's self-hosted/disabled paths) exists architecturally.

### 5. GitLab — free tier, compute minutes are the real constraint

The `dutiva-canada` group namespace exhausts its free compute minutes
(pipelines fail `ci_quota_exceeded` since 2026-12-07 — behavioral evidence
of free tier, no paid minutes). The platform repo now lives in the
personal namespace with its own free 400 minutes/month. Cost is $0; the
constraint is capacity, not money. Paid minutes would be a convenience
purchase under the rule, not a requirement.

### 6. Stripe / payments — nothing live in platform scope

No Stripe keys, live-mode artifacts or payment routes exist in the
platform repo's deploy surface or invest. (HR's own billing design is
Dutiva_Web-internal and pre-launch.)

### 7. Integrations — cubic (AI review) on its free open-source plan,
supabase env-sync free, gh-issues free. No cost.

## What the rule requires going forward

1. **Every new service adoption documents its zero-cost configuration**
   at adoption time — the seam along which a paid convenience can be
   removed without the product ceasing to function.
2. **Sync-endpoint shape recommendation** (carried from the pilot
   questions): validate against **free-tier object storage first**
   (Cloudflare R2: 10 GB free, zero egress fees — the only major provider
   whose free tier does not meter reads). Member-owned storage is the
   zero-cost-absolutist variant; a future paid hosted endpoint is the
   convenience variant. All three are the same DLS1/DLB1 protocol — the
   conformance harness exists precisely so endpoint substitution is
   provable, which makes cost a configuration in the literal sense the
   founder's rule requires.
3. **Recurring review:** this audit should re-run before launch and after
   any new paid adoption. The billing export query is mechanical; the
   per-surface analysis is the work.

## Verification items for the founder

- [ ] Supabase org billing pages: confirm "Free" on every org (or supply a
      fresh access token for programmatic verification).
- [ ] Confirm Vercel Pro is the approved convenience expense (~$18/month)
      — no action needed if yes; it is the only recurring platform cost.

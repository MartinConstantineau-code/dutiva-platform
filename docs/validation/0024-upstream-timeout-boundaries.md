# Validation 0024 — fixed-provider upstream timeout boundaries

## Defect

Several deployed fixed-provider upstream calls had a response-byte ceiling
but no wall-clock ceiling. A stalled Stripe, captcha, account-probe, email,
calendar, push, market, or internal generation endpoint could consume an
edge/cron invocation until the platform's outer lifetime killed it. The
Invest cron sweep regression file also existed in the consolidated tree but
was outside every executable test harness, so it supplied no regression
evidence.

## Reproduction

Before the correction, `/tmp/repro-provider-timeout.ts` monkeypatched
`fetch` and called the real Resend helper. The helper invoked the transport
with no abort signal and printed `no_timeout_signal`. Manual inventory found
the same missing timeout class in the HR fixed-provider paths listed below,
Wellness push/APNs/FCM calls, Invest's CoinGecko quote call, Invest cron
sweep dispatch, and the internal weekly-ideas call.

## Correction

HR now has a product-local `providerFetch` transport helper. It preserves a
caller-supplied cancellation signal, otherwise applying a 15 second ceiling
to captcha, GitHub/GitLab probes, Stripe checkout/portal/meter calls, Resend,
the Receiving API, Google OAuth/Calendar, and the internal signing-invite
call. The support scanner already had its explicit scanner timeout. Hugging Face legislation inference uses the existing
120 second model budget and legislation zip range fetches use 18 seconds.
Wellness push/APNs/FCM OAuth/FCM sends use a 10 second provider ceiling.
Invest's CoinGecko quote and cron dispatch calls use 15 seconds; weekly
ideas uses 120 seconds because model generation can legitimately occupy most
of that budget. These are wall-clock transport backstops, not provider SLAs
or product timing policy.

The Invest cron sweep test is now included in the executable Vitest harness,
so its authentication, dispatch and timeout-signal assertions run instead of
remaining inert source text.

## Evidence

- The pre-fix reproduction printed `no_timeout_signal`; after the correction
  it prints `timeout_signal_present`.
- `providerFetch` regression coverage proves a stalled fake provider is
  aborted at a short injected ceiling and that caller-supplied cancellation
  is preserved.
- Wellness push regression coverage proves a stalled fake provider aborts;
  over-ceiling response metadata remains transient rather than dead-token
  evidence.
- Invest market regression coverage proves the real CoinGecko path passes an
  abort signal. The cron regression proves both sweep-secret and Vercel
  cron-secret dispatches pass one.
- Canonical HR validation passed: Deno tests 20/20 plus entrypoint checks,
  and Vitest 56/56 files / 643 tests including the newly connected Invest
  cron file.
- Canonical Wellness validation passed: 70 tests (59 steps) plus entrypoint
  checks.
- Canonical Invest validation passed: 315/315 plus entrypoint checks.
- Full `tool/gates.sh` passed before commit.

## Boundary

The injected `fetch` adapters used by Sentinel, Press and Ops are pass-through
transport adapters; their external call sites pass explicit stall/timeout
signals. Supabase SDK-managed database/storage calls and AWS Bedrock SDK
transport remain separate runtime boundaries and are not claimed here. No
production deployment, hosted-provider activation, credential use, database
migration, or merge was performed.

# Plan: Invest expectation-gap research

**Status:** active supporting port reference (2026-12-16). The first implementation was
explored in legacy `dutiva-canada/invest` merge request 21; this plan is
the canonical `dutiva-platform` port. The legacy merge request is
reference material only and must not be merged or deployed as the
production path. The deeper research contract and follow-up phases live in
[invest-expectations-deep.md](invest-expectations-deep.md).
**Next review:** Before relying on completion of any port phase or changing the shallow call gate; use the deep plan for follow-up research.

## How to read this plan

This research asks how a company might perform compared with what its price already assumes. It is not a price prediction or a recommendation for everyone. The [deeper research plan](invest-expectations-deep.md) is a separate experimental layer, not a second active call gate.

## More technical details

## Decision frame

Invest's forward-looking research question is not only "will this
company succeed?" but "will it succeed beyond what the market already
expects?" The product answer is expectation-gap research with explicit
evidence, assumptions and falsification — never certainty, a price
target, fair-value claim, or a universal buy recommendation.

ADR-0050 remains binding: calls are internal-tier only, the server writes
every verdict, order proposals still wait for the holder, and external
holders see nothing new.

## Canonical placement

- `backends/invest/src/data/`: pure deterministic expectation and
  evidence modules, ported as TypeScript domain logic.
- `backends/invest/supabase/functions/_shared/market.ts`: bounded
  best-effort Yahoo estimate and identity collection.
- `backends/invest/supabase/functions/invest-bot/`: market-sync cache
  writes and the shallow call gate.
- `backends/invest/supabase/functions/invest-ai/`: weekly-idea grounding,
  validation, and internal review payloads.
- `apps/invest/`: native Flutter review-inbox rendering of curated
  bilingual fields. The core keeps the payload opaque; no Rust core
  recomputation or binding change is needed for this slice.
- `packages/dutiva_l10n/`: every new holder-facing string as an
  `{ en, fr }` pair, with call reason mappings for new server codes.

The old React `SuggestionDetail` implementation is not ported. It is
useful only as a behavioural reference; the native inbox owns the member
surface.

## Port phases

### Phase 1 — deterministic inputs and shallow shadow

Port the pure modules:

- `expectations.ts`: Yahoo analysis parsing, forward-estimate types,
  shallow expectation scoring, reverse-implied five-year owner-cash-flow
  growth shadow, conservative business-shape classification, and payload
  shaping.
- `evidenceAtoms.ts`: dated, cited input facts with validation and
  commensurability rules.

Keep the boundaries already proven in the exploration:

- forward P/E is only a shallow proxy for market expectations;
- reverse-implied growth is a translation of price into required
  operational performance under visible assumptions, never fair value or
  a target;
- unsupported or unknown business shapes fail closed;
- evidence atoms are input facts only. Revenue, EPS, margin and cash
  conversion are context, never substitutes for owner-cash-flow evidence;
- no deep-gap score, probability, verdict, guidance extraction, snapshot
  migration, calibration activation, or new autonomous action.

Tests are Deno tests under `backends/invest/supabase/functions/` so the
canonical backend test command covers them.

### Phase 2 — collection and cache

Extend the canonical market provider and sweep:

- scrape Yahoo analysis pages best-effort, never blocking price sync;
- use the unofficial cookie+crumb quote-summary route only for business
  identity (`assetProfile,price`) when available;
- refresh estimates about once a day, bounded per sweep;
- atomically replace dated estimate inputs so stale fields cannot inherit
  a fresh date;
- store the reverse-implied shadow as a transitional JSONB artifact in
  `fundamentals.reverseImpliedShadow`; call evaluation never reads it.

No database migration is needed for this phase because `fundamentals` is
already JSONB. A versioned snapshot table remains later work.

### Phase 3 — internal research grounding

Wire `invest-ai` weekly ideas to the deterministic rows:

- load cached expectation payloads for watched/news symbols;
- fetch at most three missing headline symbols before the model turn;
- require the model to explain what appears priced in, what evidence
  supports or contradicts it, and what must happen beyond that case;
- reject advice-like wording and invalid citations;
- include curated expectation, reverse-implied, business-shape and
  evidence-input fields in internal idea payloads;
- keep the external tier unchanged.

### Phase 4 — shallow call positioning gate

Port only the shallow positioning gate in `src/data/calls.ts`:

- missing/unknown equity expectations are missing data;
- a fragile shallow gap blocks a fresh buy before trend entry;
- a favorable shallow gap only supports an entry and never overrides
  thesis, Charter, cash, account, trend or sizing gates;
- reverse-implied shadow, business-shape exclusions and evidence atoms do
  not directly change stances in this slice.

Add bilingual reason copy for `expectations_stretched` and
`expectations_supportive`.

### Phase 5 — native review rendering

Extend `apps/invest` idea-detail rendering to show curated fields only:

- shallow expectation inputs and gap;
- reverse-implied required growth, assumptions and sensitivity;
- business shape/status;
- evidence inputs with metric, value, sign, confidence, horizon and date;
- sources as links.

No raw camelCase keys, object dumps, machine enum values, version counters
or metadata rows. Widget tests cover English/French and light/dark at
phone size; the existing core contract stays unchanged.

### Phase 6 — documentation correction

Update stale platform guidance that still names legacy `dutiva-canada/invest`
as the write repo for backend work. Historical ADR text may keep its
decision-history references, but operational docs must say backend source
is canonical under `backends/invest`.

## Validation

Run the canonical backend checks:

```sh
cd backends/invest
deno test --allow-all --import-map=../../tool/backend-deno-imports.json --lock=../../tool/backend-deno-invest.lock supabase/functions/
deno check --import-map=../../tool/backend-deno-imports.json --lock=../../tool/backend-deno-invest.lock <function entrypoints>
```

Run targeted native validation:

```sh
cd apps/invest
dart format --set-exit-if-changed lib test
flutter analyze
flutter test test/tally_test.dart test/strings_test.dart
```

Run `dart run tool/check_docs.dart` from the repository root after docs
edits. Full platform gates are broader than this slice; run them when the
merge request is otherwise ready and local time permits.

## Not in this port

- production deployment or production migration;
- live provider enablement or any inference activation change;
- recovery of retired external repositories (not a prerequisite);
- guidance extraction, full evidence ranges, final deep-gap scoring,
  sector-aware valuation families, calibration activation, or automatic
  order behaviour;
- any external-tier call, advice posture, or claim of predictive accuracy.

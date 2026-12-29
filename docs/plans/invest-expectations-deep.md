# Plan: deep Invest expectation engine

**Status:** active canonical research plan (2026-12-16). Input expansion, the first reverse-implied shadow model, the bank and insurer residual-income shadow models, the first deep-gap evidence-range shadow, conservative business-shape exclusions, citation-checked deterministic evidence atoms, versioned research snapshots, a shadow outcome harness, deterministic calibration reporting, and narrow SEC/cross-listed-SEC/GlobeNewswire official-guidance extraction slices are implemented for internal research review only. The shallow first-pass heuristic in [the port plan](invest-expectations.md) remains the only active expectation assessment in call gates; the shadow model, snapshots, outcomes and guidance atoms have no call effect.
**Next review:** Before any promotion of research-only outputs into call gates, new data-source activation or claim of predictive performance.

This canonical implementation stores shared market/research rows only. Guidance extraction currently covers US-reporting companies through official SEC EDGAR 8-K exhibits, verified cross-listed Canadian companies through SEC EDGAR 8-K/6-K exhibits, and other Canadian-listed companies through bounded GlobeNewswire release lookup. Canadian rows require exact ticker metadata or SEC filer identity plus an issuer-name match, a recent dated release/filing, and explicit numeric operating guidance; otherwise no row exists. Extraction is model-proposed but deterministically citation/shape/excerpt validated before use. Public document rows are also persisted in `invest_guidance_documents` with source, extractor version, canonical URL, publication time and excerpt as first-write-wins internal citation evidence; they contain no holder-private fact.

## How to read this plan

The deeper research explores what business results a price may already imply and what evidence could challenge those assumptions. It runs for internal research review only; the existing [first-pass assessment](invest-expectations.md) remains the active one for call gates. Start with [purpose](#purpose) and [non-goals](#non-goals).

## More technical details

## Purpose

The first slice asks whether valuation looks broadly ahead of consensus growth. The deeper engine must answer a more exact question:

> **What operational result does the current price already require, and what independent evidence says the company can do better or worse than that result?**

The answer is a range with assumptions and confidence, never a fair-value verdict, price target, probability, or instruction to buy or sell.

## Non-goals

- No “fair value”, target price, upside percentage, or intrinsic-value claim.
- No universal list of “good stocks to buy now”.
- No model-written verdict. Model-extracted evidence is a proposal; deterministic code validates, scores, and disposes.
- No claim that a reverse valuation is what the market consciously believes. It is a translation of price into one explicit set of assumptions.
- No cross-user leakage. Public market evidence can be shared; a holder's thesis, position, and private notes stay user-scoped.
- No false precision for businesses whose economics the selected model cannot represent.

## Output contract

For a supported equity, the deep assessment has five separate parts:

| Part            | Meaning                                                                               |
| --------------- | ------------------------------------------------------------------------------------- |
| `implied`       | The operational outcome the current price appears to require under stated assumptions |
| `evidenceRange` | The cautious/base/strong outcome supported by dated, cited evidence                   |
| `gap`           | Whether evidence appears ahead of, near, or behind the implied requirement            |
| `confidence`    | How complete, fresh, broad, independent, and model-appropriate the inputs are         |
| `assumptions`   | Discount-rate, terminal, normalization, currency, and model-fit assumptions           |

`gap` keeps the existing words — `favorable`, `balanced`, `fragile`, `unknown` — but the deep engine must never reuse the shallow score formula and call it the same measurement. `confidence` is `low`, `medium`, or `high`; it is not a probability and never hides missing data.

## Inputs

The same Yahoo analysis page already used by the first slice supplies the additional input-expansion fields. Because Yahoo sometimes omits that embedded payload from Canadian pages, the scraper now uses the same cookie/crumb-backed quoteSummary payload already used for asset identity as an explicit fallback; provenance records which of the analysis page, key-statistics page and quoteSummary endpoint contributed. Verified available shapes include current/next-year estimate averages, low/high ranges, analyst counts, EPS estimate history, revision counts, revenue estimates, trailing financial history, margins, cash flow, debt, cash, and four quarters of earnings surprises. Long-horizon consensus growth, sector, and industry aggregates are not consistently populated and must be optional.

| Input group         | Examples                                                                   | Initial source posture                                                           |
| ------------------- | -------------------------------------------------------------------------- | -------------------------------------------------------------------------------- |
| Market identity     | symbol, currency, exchange, quote type, sector, industry, quote date       | Existing quote feed plus best-effort crumb-backed Yahoo asset profile            |
| Valuation           | market cap, forward/trailing P/E, price/sales                              | Yahoo embedded quote summary plus provenance-tagged quoteSummary fallback        |
| Consensus estimates | current/next-year EPS and revenue average/low/high, analyst counts         | Yahoo embedded quote summary plus provenance-tagged quoteSummary fallback        |
| Estimate revisions  | 7/30/60/90-day EPS trend, up/down revision counts                          | Yahoo embedded quote summary plus provenance-tagged quoteSummary fallback        |
| Cash economics      | operating cash flow, free cash flow, margins, cash, debt, returns          | Yahoo embedded quote summary plus provenance-tagged quoteSummary fallback, approximate and sometimes stale |
| Realized history    | annual revenue/earnings/margin, quarterly estimate-versus-actual surprises | Yahoo embedded quote summary plus provenance-tagged quoteSummary fallback        |
| Sector context      | sector/industry valuation and growth                                       | Not implemented; authoritative licensed-source design is in [the data-source plan](../drafts/invest-expectation-data-sources.md) |
| Official guidance   | revenue, margin, capex, volume, backlog or milestone guidance              | Later filing/press-release ingestion; never inferred from news alone             |
| Demand evidence     | backlog, bookings, adoption, pricing, unit volume, regulatory milestones   | Later cited extraction, weighted only when relevant and dated                    |
| Thesis evidence     | the holder's drivers, checks, milestones, and falsification criteria       | Existing user-scoped thesis data                                                 |

Every input carries `value`, `asOf`, `source`, and unit. Mixed currencies are normalized or the assessment is unknown; they are never silently combined.

## Evidence atoms

The deep engine does not compare prose with a valuation multiple. It first reduces evidence to explicit atoms:

```ts
{
  kind: "consensus" | "revision" | "history" | "guidance" | "guidance_vs_consensus" | "demand" | "risk" | "thesis_driver",
  metric: "revenue_growth" | "eps_growth" | "owner_cash_flow_growth" | "margin" | "cash_conversion" | "milestone",
  horizonYears: number,
  direction: "supports" | "contradicts" | "neutral",
  value: number | string | null,
  unit: string | null,
  range?: { low: number; base: number; high: number },
  asOf: string,
  sourceIds: string[],
  independence: "market" | "company" | "realized" | "holder" | "derived",
  confidence: "low" | "medium" | "high"
}
```

Rules:

1. An atom must be commensurable with the implied metric before it can affect the numeric gap. Revenue growth never offsets a cash-flow requirement merely because both sound positive.
2. Consensus and revisions are market-endogenous evidence: useful, but never enough alone to prove success beyond market expectations.
3. Guidance is company-authored evidence: relevant and dated, but discounted for bias.
4. Realized history is evidence of capacity, not a forecast.
5. Holder thesis evidence can matter most, but only when it is specific, dated, and checkable.
6. A model may extract atoms from official documents or news only with citations. It may not assign the final gap or override numeric validation.

Initial independence weights are calibration priors, not truths: holder-verified and realized evidence highest, company guidance middle, market-endogenous consensus/revisions lowest, uncorroborated news lowest. Calibration can replace them.

Implemented `evidence_atoms_v1` is deliberately narrower than the full evidence model. It deterministically derives only atoms already supported by the Yahoo input expansion: next-year revenue/EPS consensus growth, 30-day EPS revision, trailing margin, free-cash-flow conversion, and latest positive-to-positive annual revenue/EPS growth. Each atom carries the dated estimate snapshot and the exact `expectations:{symbol}` citation id supplied to the research model. Validation rejects malformed shapes, missing or uncited sources, future dates, inconsistent kind/independence roles, unordered ranges, missing values, wrong units, and negative or non-finite horizons. `isEvidenceAtomCommensurable` allows only five-year owner-cash-flow-growth percentage atoms into the eventual numeric comparison. Because Yahoo supplies no forward owner-cash-flow estimate, the first atom set normally has zero commensurate atoms; revenue, EPS, margin, and cash conversion are context, not substitutes. In this version `direction` describes only the sign or neutrality of the raw input — never whether the market-implied requirement is beaten. These atoms appear in internal review and model input only. They do not compute a deep gap and have no call effect.

`guidance_vs_consensus` is a derived comparison atom, not independent evidence. It is built only after a model-proposed company-guidance atom has passed citation/excerpt validation and only when a deterministic consensus atom has the same metric, horizon and unit. Its value/range is the guidance-minus-consensus percentage-point difference; positive means guidance is above consensus, negative means below it, and a range crossing consensus stays neutral. It cites both inputs, uses the older input date, is always low confidence in v1, and never affects scoring or calls.

## Market-implied outcome

The first deep model applies only to cash-generative operating companies with positive normalized cash economics. It translates market value into the cash-flow growth required by a transparent two-stage owner-cash-flow approximation:

```text
requiredEquityValue ≈ marketCap

value(g) = Σ ownerCashFlow₀ × (1 + g)^t / (1 + r)^t   for t = 1…5
         + ownerCashFlow₀ × (1 + g)^5 × (1 + terminalG)
           / (r − terminalG) / (1 + r)^5

solve g so value(g) ≈ requiredEquityValue
```

The engine reports `g` as **required annual owner-cash-flow growth over five years**, with a range produced by sensitivity assumptions — for example discount rates around 8–11% and terminal growth around 2–3%. Exact defaults are implementation constants and must be visible in the UI.

Implemented `reverse_implied_shadow_v1` uses five years, a 9% base discount rate, 2.5% base terminal growth, sensitivity across 8%, 9% and 11% discount rates crossed with 2%, 2.5% and 3% terminal growth, and a deliberately bounded required-growth envelope of −80% to +150% per year. The market cap is the dated Yahoo estimate snapshot's market cap, not a live intraday valuation; `estimatesAsOf` is therefore part of the interpretation. Confidence is always `low` in this version because normalized multi-year cash flow cannot yet be verified and the public business-identity feed is brittle. Missing revenue/capitalization context is recorded, and net debt above 20% of market value or total debt above 50% of market value is recorded as a material capitalization warning.

Important constraints:

- Yahoo's `freeCashflow` is closer to a levered free-cash-flow-to-equity approximation than audited owner earnings. The first model therefore compares it with equity market value rather than pretending it is clean FCFF; cash, debt, leases, and other capitalization effects lower confidence when material.
- Negative, near-zero, or highly volatile cash flow is not forced through the formula. The output is unknown or a clearly labeled alternate model.
- Loss-to-profit and negative-to-positive crossovers never become meaningful percentages.
- Share dilution, buybacks, stock compensation, leases, pensions, minority interests, and acquisition effects are not invented. Missing adjustments lower confidence.
- Banks, insurers, REITs, early-stage biotech, and deep cyclicals need different models. A shape without an implemented model is `unsupported`, never forced through owner-cash-flow valuation.

Implemented initial exclusions use Yahoo `quoteType`, `sector`, and `industry` only. Non-equity ETFs/indexes/mutual funds are `etf_index`; bank and insurance industries, other financial-services companies, REITs and other real-estate asset owners, energy/basic-materials and commodity industries, and biotechnology companies are unsupported model families. The biotechnology rule is deliberately conservative: it does not try to distinguish a cash-generative platform company from a milestone-dependent one in v1. Missing identity is `unknown`, so the reverse-implied output fails closed rather than guessing. This is model-fit classification only — never a quality judgment.

Implemented `bank_residual_income_shadow_v1` covers only the deterministic bank-shaped subset. For a verified equity whose industry is bank-like, it translates price/book into a perpetual return-on-equity requirement with the constant-growth residual-income approximation `P/B = (ROE − g) / (r − g)`, solved as `ROE = P/B × (r − g) + g`. Base assumptions are a 9% cost of equity and 2.5% book-value compounding; sensitivity crosses 8%, 9% and 11% cost of equity with 2%, 2.5% and 3% compounding. The output reports price/book, current return on equity, book value per share and fiscal date when Yahoo supplies them, tagged with the listing quote currency. It is still only a price-expectations translation: not fair value, a target price, evidence that the requirement will be met, a deep gap, or a call input. Missing price/book is `unknown`; non-bank shapes, non-positive book value, or price/book outside a broad 0.1–10 sanity envelope are `unsupported`. Confidence stays low because tangible book, payout capacity, credit-cycle normalization, capital rules and dilution are not modeled. Bank-shaped companies remain unsupported by the owner-cash-flow model rather than being forced through the wrong formula.

Implemented `insurer_residual_income_shadow_v1` covers only the deterministic insurer-shaped subset. For a verified equity whose industry is insurance-like, it uses the same residual-income expectations translation as the bank model, but with insurer-specific assumptions: a 10% cost of equity and 2% book-value compounding in the base case; sensitivity crosses 9%, 10% and 12% cost of equity with 1%, 2% and 3% compounding. The higher cost and lower compounding range make underwriting, reserve, catastrophe and investment-portfolio risk visible rather than pretending insurer book value is bank book value. The output reports price/book, current return on equity, book value per share and fiscal date when Yahoo supplies them, tagged with the listing quote currency. It is not fair value, a target price, evidence that the requirement will be met, proof about underwriting or reserves, a deep gap, or a call input. Missing price/book is `unknown`; non-insurer shapes, non-positive book value, or price/book outside a broad 0.1–6 sanity envelope are `unsupported`. Confidence stays low because reserve quality, underwriting profitability, investment leverage, payout capacity, capital rules and dilution are not modeled. Insurer-shaped companies remain unsupported by the owner-cash-flow model rather than being forced through the wrong formula.

Implemented `reit_distribution_shadow_v1` covers only the deterministic REIT-shaped subset. For a verified equity whose industry is REIT-like, it translates the visible distribution yield into required perpetual distribution growth with the constant-growth approximation `yield ≈ r − g`, hence `g = r − yield`. The base cost of equity is 8%, with 7%, 8% and 10% sensitivity. This is deliberately narrow: it does not treat distributions as FFO or AFFO, does not prove payout safety, and does not model leverage, asset quality, maintenance capital or reinvestment. It is not fair value, a target price, evidence that the requirement will be met, a deep gap, or a call input. Missing yield is `unknown`; non-REIT shapes or yields outside a broad 0.1%–15% sanity envelope are `unsupported`. Confidence stays low.

Implemented `cyclical_normalized_earnings_shadow_v1` covers only the deterministic deep-cyclical subset. It averages realized accounting earnings over up to six visible annual rows, requiring at least four distinct fiscal years and one consistent currency matching the listing currency. Market cap divided by that normalized earnings base becomes a normalized price/earnings multiple, translated into required perpetual normalized-earnings growth with `P/E = (1 + g) / (r − g)`, solved as `g = ((P/E)r − 1) / ((P/E) + 1)`. The base cost of equity is 9%, with 8%, 9% and 11% sensitivity. The normalized multiple must remain inside a broad 2–100 sanity envelope. The visible window is not proven to span a full cycle; commodity prices, share-count change, accounting quality and reinvestment are unmodeled, and normalized accounting earnings are not cash flow. It is not fair value, a target price, evidence that the requirement will be met, a deep gap, or a call input. Missing or short history and currency mismatch are `unknown`; non-cyclical shapes, non-positive normalized earnings, mixed currencies or out-of-envelope multiples are `unsupported`. Confidence stays low.

Candidate later model families:

| Business shape                    | Model family                                                                         |
| --------------------------------- | ------------------------------------------------------------------------------------ |
| Cash-generative operating company | Two-stage owner-cash-flow requirement                                                |
| Bank                              | Implemented residual-income return-on-equity requirement shadow                       |
| Insurer                           | Implemented insurer residual-income return-on-equity requirement shadow               |
| REIT/asset owner                  | Implemented REIT distribution shadow; recurring asset cash flow/AFFO remains later work |
| Deep cyclical                     | Implemented normalized-earnings shadow; full-cycle cash-flow normalization remains later work |
| Milestone biotech/venture         | Milestone requirement tree: required milestones versus evidence, never a precise DCF |
| ETF/index                         | Not a company expectation model; use sleeve/benchmark logic instead                  |

## Comparing evidence with the implied requirement

Only compare like with like. If the implied metric is five-year owner-cash-flow growth, the evidence range must estimate the same horizon and metric or be converted through explicit margin/cash-conversion assumptions.

```text
delta = evidence.base − implied.required
margin = max(3 percentage points, half the combined uncertainty width)

delta ≥ +margin  → favorable
delta ≤ −margin  → fragile
otherwise        → balanced
```

The margin is a starting calibration prior. It is not a significance test. Low confidence never becomes high conviction by widening or narrowing this formula.

Implemented `deep_gap_shadow_v2` is the current deliberately narrow comparison. It uses the same three dated revenue-growth inputs when present: next-year consensus revenue growth, trailing twelve-month revenue growth, and the latest positive-to-positive annual revenue growth. It takes their median as the base and widens revenue uncertainty by the larger of five percentage points or half the input spread. It then translates that revenue range through explicit five-year margin and cash-conversion scenarios: the base/strong case assumes stable economics, while the cautious case compresses margins and cash conversion by bounded percentages derived from margin volatility and current free-cash-flow-to-operating-cash-flow conversion. The comparison uses `reverse_implied_shadow_v1` only when that model is `cash_generative` for an operating company. Margin and cash conversion determine scenario uncertainty; they are not direct owner-cash-flow-growth evidence, and EPS, guidance-divergence atoms and prose never enter the numeric range as substitutes. The v2 calibration priors are explicit: margin downside is 15% when margin history is missing, otherwise `clamp(8 + marginVolatilityPct / 2, 8, 20)` and at least 15% when current margin evidence is non-positive; cash-conversion downside is 5%, 10% or 15% when conversion is at least 80%, at least 50%, or below 50%; conversion above 150% is outside the sanity envelope and fails closed. The strong case does not invent margin or conversion improvement. Confidence is always low because this remains indirect owner-cash-flow evidence and the stress conversion is uncalibrated. Missing revenue-growth, margin or valid cash-conversion evidence is `insufficient_evidence`; unsupported or unknown reverse-implied models fail closed in the same direction. The output is research-only and never a verdict, probability, target, or call input.

The engine must also report the largest contradiction, not only the net result. Example: strong backlog may support revenue while falling cash conversion contradicts owner-cash-flow growth. A single net score must not hide that conflict.

## Confidence

Confidence is deterministic and separate from the gap. Inputs:

- input coverage and freshness;
- analyst breadth and estimate dispersion;
- agreement between consensus, guidance, history, and independent evidence;
- source independence;
- model fit for the business shape;
- currency/accounting normalization completeness;
- whether key fields are actual, approximate, or missing.

`low` confidence can appear in research but never blocks or strengthens a call. `medium` can annotate internal calls. Only `high` confidence may eventually tighten sizing or block a fresh entry, and only after calibration shows the deep model adds value over the shallow heuristic.

## Persistence and versioning

The first slices store inputs in `invest_market_snapshots.fundamentals`; the reverse-implied and business-shape shadow models also write their complete outputs there as nested transitional artifacts. Canonical migration `0052_expectation_snapshots.sql` adds the versioned snapshot table:

```sql
invest_expectation_snapshots (
  asset_class text not null,
  symbol text not null,
  as_of date not null,
  model_version text not null,
  inputs jsonb not null,
  implied jsonb not null,
  evidence jsonb not null,
  assessment jsonb not null,
  created_at timestamptz not null default now(),
  primary key (asset_class, symbol, as_of, model_version)
)
```

This table is shared market/research data, contains no holder-private notes or positions, and is written only by the service role. User-specific synthesis stays in user-scoped tables or review payloads. Every numeric object carries units and provenance so older rows remain interpretable. Inputs are whitelisted scrape-owned market fields rather than a blind copy of `fundamentals`; the first write for a key wins, and duplicate sweeps do not rewrite that day/model snapshot.

`invest_expectation_outcomes` measures each frozen snapshot at 1, 3, 6 and 12 months against the fixed calibration benchmark `XEQT.TO`. It stores raw symbol and benchmark returns plus excess return, bucketed later by shallow gap and confidence. This is a calibration harness only: it does not score evidence, compute a deep gap, or alter calls. Version 1 also stores the quote currency, dated FX endpoints, CAD-normalized symbol return, and CAD-normalized excess return when a dated Yahoo FX series is available; missing history leaves the normalized fields empty rather than substituting a current rate. Official guidance excerpts also persist in shared `invest_guidance_documents` rows keyed by document/extractor version; review payloads keep their citations, and divergence atoms remain derived comparison inputs.

The assessment itself carries `modelVersion`. Any threshold, weight, formula, or normalization change requires a new version; history is never silently rewritten.


## Canadian guidance source boundary

Implemented ingestion is intentionally limited to sources whose full text can be used without bypassing access controls:

- SEC EDGAR for US-reporting companies and verified cross-listed Canadian issuers. For `.TO`/`.V` symbols the lookup uses the US-reporting base ticker only when the SEC filer name also matches the market-data quote name; foreign private issuer `6-K` filings are included only for those verified Canadian symbols.
- GlobeNewswire for Canadian releases with exact TSX/TSXV ticker metadata and an issuer-name match.

Not implemented yet:

- PR Newswire Canada/CNW. Its public RSS provides headlines and summaries rather than complete release text; direct article pages are access-controlled to automated clients, and full-text content APIs/feeds are commercial content products requiring authorization.
- Business Wire. Public RSS is explicitly a headline feed; full-text Atom/NX/FTP feeds are media-partner/licensed products. Automated collection of article pages is not a substitute for that license.
- SEDAR+. CSA materials do not document a public filing API equivalent to EDGAR. SEDAR+ terms restrict automated access/scraping and product/database construction from public information without authorization, so Invest must not scrape or bypass it.

The correct expansion path for those distributors is an authorized full-text feed/API with documented retention and redistribution rights, not CAPTCHA avoidance, undocumented endpoints, or page scraping. Until then absence of a row is correct behavior.

## Model boundary

The model may:

- extract guidance or demand evidence atoms from cited official documents/news;
- explain the deterministic result in both languages;
- point out contradictions and missing evidence;
- draft research questions and falsification criteria.

The model may not:

- compute or alter the deterministic gap;
- invent missing estimates, guidance, or valuation inputs;
- convert confidence into probability;
- produce a price target, fair value, or buy/sell instruction;
- use a holder's private thesis or position as shared training/market data.

## Product integration

1. **Research cards** show what the price appears to require, the first low-confidence evidence range, and the cited evidence inputs gathered so far; the largest contradiction remains later work.
2. **Thesis review** links the evidence atoms back to drivers and falsification criteria. A thesis that cannot name evidence capable of beating the implied requirement is incomplete, not automatically false.
3. **Internal calls** begin in shadow mode: deep results are stored and shown but do not change stance. After calibration, only high-confidence fragile gaps may tighten or block fresh entries. Favorable gaps still never force a buy.
4. **External tier** receives educational wording only, never a posture that reads as personalized advice.
5. **Calibration reports** compare shallow and deep assessments against later benchmark-adjusted outcomes and realized operational evidence.

Example English wording:

> What the price may already expect: about 14–18% annual owner-cash-flow growth for five years. Evidence gathered so far supports roughly 10–13%, with low confidence because cash-flow data is approximate.

Example French wording:

> Ce que le prix semble déjà attendre : une croissance annuelle d'environ 14 à 18 % des flux de trésorerie disponibles pendant cinq ans. Les données recueillies appuient plutôt 10 à 13 %, avec une confiance faible parce que les données de trésorerie sont approximatives.

These are examples of framing, not output templates the model may reuse verbatim.

## Calibration

The deep engine is not “accurate” because its math is more elaborate. Before activation it must beat the shallow heuristic on held-out, time-stamped outcomes:

- benchmark-adjusted 1/3/6/12-month returns by gap bucket;
- whether favorable/fragile labels monotonically separate outcomes after costs;
- false favorable and false fragile rates;
- calibration by confidence bucket;
- coverage — how often the model can honestly assess a symbol;
- realized operational outcomes where evidence atoms can be checked.

The initial activation bar is directional evidence across enough independent episodes to be meaningful, not one good or bad stock. If deep and shallow disagree, shadow-mode outcomes decide which gate changes.

Implemented reporting writes one derived row per day/version in `invest_expectation_calibration_reports`. The internal Calls surface exposes the newest same-version report through `invest-ai`'s calls read as an opaque server-written envelope, then renders coverage, outcome buckets, counts and limitations bilingually. This is inspection only: the app does not recompute aggregates and nothing reads the report to change a call, size, or gate. Internal review can also inspect the latest JSON report directly with:

```sql
select report
from public.invest_expectation_calibration_reports
order by as_of desc
limit 1;
```

The report separates shallow and deep buckets, keeps model versions and coverage explicit, counts unique symbols and FX-normalized coverage, and carries limitation labels. Shallow confidence is explicitly `unscored` because the shallow heuristic has no calibrated confidence dimension; it must not borrow reverse-implied input-fit confidence. The report is evidence for a human activation decision only; nothing reads it to change a call, size, or gate.

## Implementation phases

| Phase                       | Scope                                                                                               | Activation                                        |
| --------------------------- | --------------------------------------------------------------------------------------------------- | ------------------------------------------------- |
| 0 — current                 | Shallow forward-P/E versus consensus-growth heuristic                                               | Active in this MR                                 |
| 1 — this design             | Product, data, model, calibration contract                                                          | Canonical spec active                             |
| 2 — input expansion         | Parse verified cash-flow, history, revision-count, estimate-range fields with units/provenance      | Active data collection; no scoring or call effect |
| 3 — reverse-implied shadow  | Deterministic owner-cash-flow requirement for supported companies                                   | Active internal shadow review; no call effect     |
| 4 — persistence/calibration | Versioned expectation snapshots, benchmark outcome measurement and deterministic aggregate reports | Implemented research-only shadow                  |
| 5 — evidence atoms          | Official guidance/history extraction with citations and validation                                  | Narrow US/cross-listed SEC and Canadian GlobeNewswire slices implemented research-only; licensed distributor feeds pending |
| 6 — deep-gap shadow         | Explicit low-confidence revenue, margin and cash-conversion scenario range versus reverse-implied owner-cash-flow requirement | Implemented research-only shadow; no call effect    |
| 7 — business-shape models   | Initial exclusions active; bank, insurer, REIT and deep-cyclical shadows implemented; other asset owners, milestone companies and ETFs remain phased | Partially implemented research-only shadow          |
| 8 — activation              | High-confidence gaps affect sizing/gates only after measured benefit                                | Requires a new D44 decision update                |

## Test requirements

- Parser tests prove embedded-page and quoteSummary-fallback extraction keep the same units and shape, and merged provenance names every contributing Yahoo surface.
- Golden numeric cases for stable growth, high growth, negative cash flow, cash-rich, highly indebted, loss-to-profit crossover, zero terminal growth, and missing analyst breadth.
- No `NaN`, infinite, or sign-flipped percentages; mismatched currencies and units fail closed.
- Model-fit tests prove unsupported business shapes are not forced through owner-cash-flow valuation; bank and insurer tests include golden residual-income arithmetic, REIT and cyclical tests include golden distribution/normalized-earnings arithmetic, and all shape tests cover sensitivity ranges and fail-closed inputs.
- Evidence-atom validation tests prove uncited, uncommensurable, stale, or malformed atoms cannot affect the score.
- Deep-gap golden tests prove revenue/EPS/margin inputs are not silently substituted, scenario conversion assumptions stay visible, missing evidence fails closed, and favorable/balanced/fragile thresholds use the combined uncertainty rule.
- Snapshot tests prove model versions and inputs are reproducible.
- Calibration-report tests prove snapshots/outcomes join deterministically by identity, deep and shallow outcomes stay separate, invalid or unmatched rows cannot enter a bucket, and coverage is reported by model/version without activating a gate.
- Bilingual vocabulary tests for every user-facing label.
- Mobile review-card tests in dark and light themes.
- Eval cases proving the assistant explains uncertainty and never upgrades the result into advice.

## Open decisions

1. Whether the discount-rate assumption is a fixed product constant, a Charter-level hurdle, or a sensitivity-only range.
2. Which licensed or authoritative data source can supply sector/industry estimates and longer-horizon consensus consistently; the evaluation design is now in [the data-source plan](../drafts/invest-expectation-data-sources.md), with vendor selection pending trial and written rights.
3. How much company-specific evidence must be quantitative before it can affect the numeric gap.
4. Whether holders can inspect and override assumptions locally for research, without changing the shared calibrated assessment.

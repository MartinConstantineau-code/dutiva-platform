# Plan: authoritative Invest expectation data sources

**Status:** draft design plan (2026-12-17). No vendor is selected, no paid
feed is authorized, and no ingestion is implemented. This plan closes the
design gap behind open decision 2 in [the deep expectation-engine
plan](../plans/invest-expectations-deep.md): where sector/industry expectations and
longer-horizon consensus should come from without scraping or brittle public
pages.
**Next review:** before vendor selection, paid feed evaluation or ingestion implementation.

## Purpose

The expectation engine currently depends on Yahoo public/quoteSummary surfaces for consensus estimates, revisions, valuation inputs and business identity. Those surfaces are useful for research prototypes but are not an authoritative or stable product input: Canadian coverage is inconsistent, long-horizon and sector/industry aggregates are often absent, the terms do not give Dutiva a clear downstream product right, and provenance is too brittle for calibration.

The future input layer must answer three questions with licensed, dated, point-in-time evidence:

1. What do analysts expect this company to earn, sell, generate in cash flow, or achieve over the relevant horizon?
2. How broad, dispersed and recently revised is that expectation?
3. What does the company's sector or industry already expect, so company-specific evidence is not confused with a rising or falling tide?

The answer remains research evidence only. It is never a fair-value claim, target price, probability, or buy/sell instruction.

## Non-goals

- No scraping of vendor, exchange, SEDAR+, PR Newswire/CNW, Business Wire, or other access-controlled content.
- No use of public web pages as a substitute for a license.
- No raw vendor database copy inside Invest.
- No automatic activation of new consensus inputs into calls, sizing, or external-tier advice.
- No assumption that an internal-use license permits customer-facing redistribution or derived analytics.
- No cross-listed ticker guessing: a US consensus row must never be attached to a Canadian symbol unless the issuer/security mapping is verified.

## Source findings

Only official vendor documentation is treated as evidence here. Marketing coverage claims still require a paid trial or written confirmation before selection.

### LSEG I/B/E/S and Global Aggregates

LSEG's [I/B/E/S Estimates API](https://developers.lseg.com/en/api-catalog/refinitiv-data-platform/estimates-API) documents 23 generic estimate measures and 26 KPI measures, 890+ contributors and over 18,000 analysts. LSEG states that I/B/E/S history reaches 1976 for the US and 1985 for Canada, covers more than 60,000 companies, includes industry-specific KPIs across 15 industries, and updates through the API with a two-hour delay for private users or four-hour delay for public users.

The public measure material includes revenue, EPS, cash-flow-per-share, cash earnings, FFO, ROE, book value, EBITDA, capex, net debt, gross margin and related measures. That breadth is directly relevant to the owner-cash-flow, bank/insurer residual-income, REIT and cyclical model families, although exact entitlement by measure must be confirmed.

LSEG's [I/B/E/S Global Aggregates](https://www.lseg.com/en/data-catalogue/company-data/ibes-estimates/global-aggregates) are explicitly designed for market, region, country, sector, industry and index-level bottom-up earnings expectations. LSEG documents more than 16,000 indices, 16 measures with over 112 datatypes, monthly history from 1985 and weekly history from 2006, and forecast, valuation and revision data at market/industry/sector level. This is the cleanest documented match for the missing sector-context input. Because the product description says aggregates use index constituents and share weights from MSCI, FTSE and S&P providers, the order must also clarify whether the needed underlying constituent/classification rights are included.

LSEG also publishes a clear [redistribution model](https://www.lseg.com/en/data-analytics/market-data/data-redistribution): delivering licensed data or analytics incorporating it to downstream customers is redistribution, and even derived data can carry licensing obligations. Therefore a cheap/internal entitlement is not enough if any part of the output reaches members.

### S&P Capital IQ Estimates and GICS

S&P's [Capital IQ Estimates](https://www.spglobal.com/market-intelligence/en/solutions/capital-iq-estimates) documents consensus estimates, broker/analyst coverage, surprise analysis, detailed estimates, consensus analysis, industry-specific operating metrics across 14 sectors, company guidance, estimate revisions and point-in-time snapshot data. S&P states that the snapshot product captures updates every two hours with history since August 2016. Its API guide separately describes frequent intraday estimate/guidance updates and long annual/quarterly history; exact frequency, entitlement and history by dataset must be confirmed in the order form rather than inferred from marketing pages.

S&P's [GICS dataset](https://www.marketplace.spglobal.com/en/datasets/gics-(90)) documents current classifications for more than 50,000 active public companies in more than 120 countries and history for more than 97,000 companies in more than 135 countries from 1985. GICS supplies sector, industry group, industry and sub-industry identity under one widely recognized taxonomy. Because S&P co-developed GICS with MSCI, a combined Capital IQ Estimates + GICS evaluation is commercially attractive: one vendor conversation could cover both business identity and expectations.

S&P's public licensing terms make the default position restrictive: copying, distributing, displaying, retaining in a database, or creating derivative works requires explicit permission in the order. Dutiva must therefore treat internal display, member display, derived expectation-gap outputs, immutable calibration snapshots and post-termination retention as explicit contract points.

### FactSet Estimates

FactSet's [Estimates API](https://developer.factset.com/api-catalog/factset-estimates-api) documents global coverage since 1999, over 19,000 active companies across more than 90 countries, consensus/detail/ratings/surprise/segments/actuals/guidance, rolling and fixed fiscal-period consensus, product/geographic segment estimates, and a metrics endpoint. Its public data-item documentation includes financial-statement items such as free cash flow and share repurchases, EPS long-term growth, and industry metrics including banks and airlines.

FactSet is a credible alternative, especially if segment-level or industry-specific metrics become central. Its public documentation does not make sector/industry aggregate expectations as explicit as LSEG Global Aggregates, and public third-party terms reinforce that downstream applications/redistribution require the correct order form. A trial must prove Canadian long-horizon coverage and sector aggregate availability before it can be primary.

### Bloomberg point-in-time enterprise data

Bloomberg's [Company Financials, Estimates and Pricing Point-in-Time](https://professional.bloomberg.com/products/data/enterprise-catalog/cofi/) dataset documents corporate-action-adjusted point-in-time historical and ongoing company actuals, consensus estimates, company guidance, pricing and security-master data in one connected solution. Its public material describes Parquet delivery and identifiers such as Bloomberg Company ID, FIGI and Fundamental Ticker. That is a strong technical fit for calibration and identity resolution.

Bloomberg is not a first outreach priority for this design because the reviewed public material does not evidence small-company/self-serve packaging, Canadian measure-level coverage, sector/industry aggregate depth, or downstream redistribution rights. If written answers show viable terms, it can join the enterprise evaluation track; strong brand recognition alone is not a reason to pay enterprise cost.

### Cost-sensitive consensus alternatives

Enterprise price can make the theoretically cleanest source the wrong product choice for Dutiva, so lower-cost licensed sources must be evaluated rather than dismissed by brand. They are challengers, not canonical sources, until they pass the same written gates for the input role they would serve.

[Zacks Data](https://zacksdata.com/datasets/consensus-data/) is the strongest documented challenger. Its official consensus material covers US and Canadian equities and documents consensus estimates/recommendations plus underlying analyst estimates, ratings, target prices and surprises. Zacks documents six daily-updated estimate datasets: quarterly/annual EPS for 5,000 companies, five-year expected EPS growth for 1,800 companies, quarterly/annual revenue for 4,500 companies, quarterly/annual EBITDA, EBIT, pre-tax income and cash flow for 3,500 companies, line-of-business/geographic revenue and non-financial metrics for narrower universes, and target prices for 5,100 companies. It states that each dataset includes analyst counts, recent changes and mean/median/high/low/standard deviation. Its history material reaches annual EPS from 1979, quarterly EPS from 1982, broker recommendations from 1985, and sales estimates/target prices from 2000.

Zacks also documents [sector and industry classification](https://zacksdata.com/datasets/sector-industry-classification/) across 16 sectors, 63 medium industries and 289 expanded industries, plus API, bulk-file, scheduled SFTP and enterprise delivery. Its delivery material explicitly names custom licensing, redistribution and derived-data rights. The missing public proof is material: exact cash-flow measure definitions, point-in-time correction semantics, Canadian depth by business shape, and whether sector/industry consensus aggregates are available rather than only classifications. Those are trial blockers, not reasons to exclude Zacks.

Finnhub's [startup/enterprise material](https://www.finnhub.io/pricing-startups-and-enterprise) advertises enterprise global coverage and commercial redistribution rights. Its separate [public pricing matrix](https://finnhub.io/pricing) documents 20+ years of history and five forward years for EPS and revenue, plus EBITDA, EBIT, dividend-per-share, free-cash-flow, capex and operating-cash-flow estimates. Direct FCF/OCF estimates are especially relevant because they could reduce today's explicit cash-conversion assumptions. However, lower tiers are personal-use only, and the public material reviewed here does not sufficiently prove Canadian depth by business shape, analyst counts/dispersion for every measure, exact measure definitions, correction semantics, or sector taxonomy/aggregate depth. Finnhub is therefore a budget-sensitive enterprise evaluation, not a canonical input on public marketing alone.

[Intrinio's EPS-estimate packaging](https://account.intrinio.com/products/eps-estimates) resells Zacks data; its public plan material distinguishes personal use from commercial/display and business-wide startup use. It may reduce procurement friction or cost, but it is not independent evidence of methodology because the upstream source is Zacks. Evaluate Intrinio only if its packaging is materially easier or cheaper than direct Zacks while preserving the required history, measures, redistribution and retention rights.

### Morningstar and Visible Alpha

Morningstar's [Investment Details API](https://developer.morningstar.com/direct-web-services/documentation/data-and-research/equity-data) documents consensus estimates, equity fundamentals, industry-classification packages and application-database access. It is worth keeping as a price/packaging alternative, but the public material reviewed here does not evidence the required long-horizon consensus and sector aggregate depth strongly enough to make it the first evaluation.

[Visible Alpha](https://www.marketplace.spglobal.com/en/datasets/visible-alpha-estimates-(1714423281)), now part of S&P, offers deeper model-line consensus and driver-level assumptions from sell-side models, with point-in-time positioning and thousands of active companies. That depth may become useful for high-confidence evidence atoms, but it is more complex than the first broad input-gap requirement. It should be treated as a possible S&P add-on, not assumed to replace the broad Capital IQ/I/B/E/S-style coverage evaluation.

### Yahoo and other public surfaces

Yahoo remains useful as a prototype fallback and cross-check, not as the authoritative product source. It may continue supplying market-data fields already used by the shallow model where no better licensed replacement exists, but every field must remain provenance-tagged and optional. Sector context must not come from scraped sector ETF holdings, public dashboards, undocumented endpoints, or one-off web tables.

## Evaluation criteria

The input layer is authoritative for Invest only if all nine gates pass; a candidate source is authoritative for a role only when it passes the gates relevant to that role:

| Gate | Required evidence |
| ---- | ---------------- |
| Coverage | TSX/TSXV and US-listed equities held or researched by Invest, including banks, insurers, REITs and cyclicals where applicable. |
| Measures | EPS, revenue, cash-flow or cash-flow proxy, long-term growth, revisions, analyst count/dispersion, plus model-family KPIs where available. |
| Sector context | Bottom-up sector/industry growth, valuation and revision aggregates with a stable taxonomy and dated constituents. |
| Point-in-time | The exact estimate value and timestamp as first observed, including corrections; no silent restatement of calibration inputs. |
| Identity | Stable company/security identifiers and an auditable mapping from ticker/exchange/currency, ideally ISIN or equivalent. |
| Delivery | Documented API/bulk/feed suitable for scheduled service ingestion, not manual exports or per-user desktop entitlement. |
| Rights | Written permission for internal analytics, immutable research snapshots, derived outputs, any member-facing display, retention, backup, and post-termination use/purge. |
| Calibration fit | Sufficient history or forward accumulation support to compare shallow/deep labels with later outcomes without look-ahead bias. |
| Cost and packaging | Written total cost, unit of licensing, and implementation packaging that are viable for a small self-serve product rather than only a large institution. |

The gates apply to the input layer as a whole, not necessarily to one vendor in isolation. A source can become canonical for one role — company consensus, classification, or sector aggregates — when it passes the gates relevant to that role. Hybrid sourcing is allowed, but every additional vendor must justify its cost, license burden and operational complexity. A source failing a role-relevant gate can still be a fallback or comparison feed, but cannot become canonical for that role.

## Recommended source posture

Do not buy or integrate yet. Run a time-boxed two-track vendor evaluation:

1. **Authoritative enterprise track: S&P Capital IQ Estimates Snapshot + GICS.** Evaluate when one order can cover estimates, point-in-time snapshots and taxonomy. Its explicit point-in-time positioning is a strong fit for calibration, and GICS gives a stable sector hierarchy.
2. **Authoritative enterprise track: LSEG I/B/E/S Estimates + I/B/E/S Global Aggregates.** Evaluate in parallel as an equally serious alternative. It has the clearest documented sector aggregate product, deep Canadian history, broad measure coverage and industry KPIs.
3. **Cost-sensitive consensus track: Zacks direct.** Evaluate in parallel rather than after the enterprise vendors. Its Canadian/US consensus coverage, measure dispersion, classification taxonomy and delivery model could be enough at a much more practical cost, but only if written answers close the point-in-time, measure-definition and sector-aggregate gaps.
4. **Cost-sensitive consensus track: Finnhub enterprise.** Evaluate whether its advertised FCF/OCF measures and redistribution rights are actually available for the Canadian matrix. Its missing public sector-context evidence makes it less complete than the leaders, but its measure set is unusually aligned with owner-cash-flow research.
5. **Fallback evaluations: FactSet Estimates, Bloomberg if terms are viable, then Intrinio packaging or Morningstar.** FactSet is especially relevant for industry metrics, free-cash-flow items and segment estimates. Bloomberg has strong point-in-time packaging but unproven small-product economics. Intrinio is only a procurement/packaging alternative to Zacks, not independent validation. Morningstar remains a price/packaging alternative pending stronger public evidence.

Price both single-vendor and hybrid outcomes. In particular, cost-effective company consensus from Zacks or Finnhub plus separately licensed sector aggregates may beat an enterprise bundle, but only when the combined rights, identity mapping, point-in-time history and operating complexity remain auditable. Do not force one vendor to win every role if a compliant best-of-breed combination is materially more viable.

The choice is evidence-driven, not brand-driven. A trial must use the same fixed symbol matrix for every vendor: large Canadian banks (for example `RY.TO` and `TD.TO`), insurers (`MFC.TO`, `SLF.TO`), REITs (`REI-UN.TO`, `CAR-UN.TO`), energy/materials cyclicals (`CNQ.TO`, `SU.TO`), US mega-cap operating companies (`AAPL`, `MSFT`), cross-listed Canadian companies (`SHOP.TO`/`SHOP`), a TSXV issuer, an ETF (`XEQT.TO`), and symbols with little or no analyst coverage, using each vendor's own symbology. ETF/index rows must resolve as unsupported rather than being forced into company consensus.

## Data contract

The future ingestion layer normalizes vendor data into three narrow input families. Raw responses stay ephemeral unless the license explicitly permits retention; only whitelisted, unit-bearing fields enter research snapshots.

### Company consensus input

```ts
{
  kind: "company_consensus",
  vendor: "sp" | "lseg" | "factset" | "zacks" | "finnhub" | "intrinio" | string,
  vendorInstrumentId: string,
  vendorIssuerId: string | null,
  isin: string | null,
  symbol: string,
  exchange: "TSX" | "TSXV" | "NYSE" | "NASDAQ" | string,
  issuerName: string | null,
  assetClass: "equity",
  listingCurrency: "CAD" | "USD" | string,
  estimateCurrency: "CAD" | "USD" | string | null,
  metric: "eps" | "revenue" | "cash_flow_per_share" | "cash_flow_growth" | "ffo" | "roe" | "long_term_growth" | string,
  vendorMeasureCode: string,
  measureDefinition: string | null,
  fiscalPeriod: string,
  fiscalPeriodType: "quarter" | "annual" | "long_term" | string,
  fiscalYearEnd: string | null,
  horizonYears: number | null,
  statistic: "mean" | "median" | "low" | "high" | "count" | "revision_up" | "revision_down",
  value: string | number | null,
  unit: "cad_per_share" | "usd_per_share" | "percent" | "cad_millions" | "usd_millions" | "count" | string,
  estimateCount: number | null,
  dispersionPct: number | null,
  dispersionStdDev: string | number | null,
  dispersionStdDevUnit: string | null,
  revisionWindowDays: number | null,
  vendorRevisionId: string | null,
  supersedesRevisionId: string | null,
  vendorAsOf: string,
  fetchedAt: string,
  licenseScope: string
}
```

Percentages and ratios may use JSON numbers only when the provider's precision is not financially material. Money and per-share amounts use fixed-precision decimal strings with an explicit currency/unit. Mixed currencies fail closed; conversion requires the same dated FX rules already used by calibration. Cross-listed issuer consensus often uses the issuer's reporting currency rather than the local listing currency, so the input must preserve both the listing currency and the estimate currency and fail closed unless the conversion frame is explicit. No vendor measure is assumed to be owner-cash-flow growth: if the vendor supplies cash-flow or cash-flow-growth estimates, any conversion into the owner-cash-flow evidence range remains an explicit deterministic assumption with its own model version. Vendor “long-term growth” may be an EPS-specific multi-year projection rather than a cash-flow forecast; its exact measure definition and fiscal frame are part of the input, never normalized away.

### Sector expectation input

```ts
{
  kind: "sector_expectation",
  vendor: "sp" | "lseg" | "factset" | "zacks" | "finnhub" | "intrinio" | string,
  taxonomy: "gics" | "ibes" | "trbc" | "rbics" | "zacks" | string,
  taxonomyVersion: string,
  sectorCode: string,
  industryGroupCode: string | null,
  industryCode: string | null,
  region: "canada" | "us" | "north_america" | "global" | string,
  metric: "eps_growth" | "revenue_growth" | "forward_pe" | "revision_breadth" | "long_term_growth" | string,
  vendorMeasureCode: string,
  measureDefinition: string | null,
  horizonYears: number | null,
  statistic: "mean" | "median" | "aggregate" | "count" | string,
  value: string | number | null,
  unit: "percent" | "multiple" | "count" | string,
  constituentAsOf: string | null,
  priceAsOf: string | null,
  estimateAsOf: string | null,
  vendorRevisionId: string | null,
  vendorAsOf: string,
  fetchedAt: string,
  licenseScope: string
}
```

Sector context explains the tide around the company. It never substitutes for company-specific owner-cash-flow evidence and never offsets a company-level contradiction. Building Dutiva's own bottom-up aggregates from company consensus is not the first path: it would require licensed current and historical constituent membership/weights, survivorship-correct history, and explicit derived-data rights. A vendor aggregate product is simpler to audit; internal aggregation can be reconsidered only after those inputs and rights exist.

Hybrid sourcing creates a taxonomy constraint: a company classification and a sector aggregate can join only when they use the same dated taxonomy/version or a licensed deterministic crosswalk with its own version. Never join by sector label or approximate name. If the taxonomies cannot be audited, sector context is absent for that assessment.

A valuation ratio such as forward P/E also mixes two clocks: the price date and the estimate vintage. Sector valuation inputs must preserve `priceAsOf` and `estimateAsOf` separately; when a vendor exposes only one composite timestamp, the adapter may copy it into both fields only if the vendor documents that meaning. Otherwise the ratio is not usable as expectation evidence.

### Classification input

```ts
{
  kind: "classification",
  vendor: "sp" | "lseg" | "factset" | "zacks" | "msci" | string,
  vendorInstrumentId: string,
  vendorIssuerId: string | null,
  isin: string | null,
  symbol: string,
  exchange: "TSX" | "TSXV" | "NYSE" | "NASDAQ" | string,
  issuerName: string | null,
  assetClass: "equity",
  taxonomy: "gics" | "ibes" | "trbc" | "rbics" | "zacks" | string,
  taxonomyVersion: string,
  sectorCode: string,
  sectorLabel: string,
  industryGroupCode: string | null,
  industryCode: string | null,
  subIndustryCode: string | null,
  effectiveFrom: string,
  effectiveTo: string | null,
  vendorAsOf: string,
  fetchedAt: string,
  licenseScope: string
}
```

The classifier must be stable enough for historical calibration. If taxonomy labels change but codes stay stable, render current labels while preserving the dated code/version in the snapshot.

## Identity resolution

The resolver is deterministic and fail-closed:

1. Start from the listing's symbol, exchange, quote type, currency and issuer name.
2. Prefer a vendor security identifier or ISIN over a bare ticker. When the vendor exposes a symbol-resolution endpoint, require exact exchange/currency plus issuer-name agreement.
3. Treat cross-listed securities as distinct listings that may share the same issuer consensus. Record both the listing identity and issuer identity; never infer the mapping from a ticker prefix alone.
4. Refuse ambiguous, delisted, ETF/index, or corporate-action mismatches. `unknown` is correct behavior.
5. Store the resolver evidence and timestamp in provenance so later symbol changes do not rewrite history.

The existing SEC cross-listed Canadian validation remains the model for issuer-name matching, but it is not sufficient for vendor identity because the SEC row is not a licensed estimates identifier.

## Storage and ingestion architecture

The canonical frozen input remains `invest_expectation_snapshots.inputs`; model versions already make snapshots interpretable. Vendor consensus, sector context and classification inputs are whitelisted there with `vendorAsOf`, `fetchedAt`, taxonomy version and license scope. Sector aggregates are not symbol-private, but they are licensed vendor data and remain service-write/internal-read.

If repeated reuse makes direct sector lookups expensive, a later migration may add a narrow `invest_expectation_context_snapshots` table keyed by taxonomy/version/region/sector/as-of/model-version. That table must store only licensed fields needed by the engine, never raw vendor payloads. This is an optimization, not a second source of truth.

Ingestion is a service-role batch separate from the model call:

1. Resolve the research universe deterministically.
2. Fetch company consensus, classification and sector context with bounded concurrency and vendor rate limits.
3. Validate units, dates, fiscal periods, analyst counts, instrument identity and license scope.
4. Write immutable first-write-wins expectation snapshots. Under the current daily snapshot key, a same-day vendor correction must not rewrite the frozen row; if the trial shows intraday corrections are material, the ingestion migration must first add an explicit correction/ingestion-version key rather than weakening immutability.
5. Emit warnings, not partial success, when a vendor slice is missing. The model may explain absence but may not invent inputs.
6. Keep provider credentials only in edge secrets. No vendor key enters the client, generated code, logs, tests or committed fixtures.
7. Send no holder identity, position, thesis, note or account fact to the vendor. Symbol resolution is a service-level batch; where feasible its timing and composition must not let a vendor infer one holder's portfolio or research interest.

Yahoo fields remain separate provenance-tagged fallback inputs. A later migration can prefer licensed fields without erasing old rows; comparison reports must keep the source posture visible because vendor and Yahoo consensus are not interchangeable measurements.

## Use in the expectation engine

Initial use is deliberately conservative:

- Longer-horizon company consensus can become evidence atoms only when metric, horizon, unit and currency are commensurable or explicitly convertible.
- Analyst breadth and dispersion affect deterministic confidence, not the numeric gap directly.
- Revision breadth is market-endogenous evidence: useful context, never proof of success beyond expectations by itself.
- Analyst recommendations, target prices and vendor ranking products (including a vendor's own score/rank) are not initial evidence atoms: they embed opinion and valuation choices rather than directly measurable operating expectations. They can be reconsidered later only as separately licensed, explicitly labeled market-sentiment context.
- Sector expectations are context and confidence inputs in v1. They do not offset company-specific evidence until calibration shows independent benefit.
- Licensed classification replaces brittle Yahoo sector/industry identity for business-shape selection only after mapping tests prove banks, insurers, REITs and cyclicals classify as expected and ETFs fail closed as unsupported.
- Missing vendor data never falls back silently for the same field inside one assessment. Provenance must say whether the value is licensed authoritative, Yahoo fallback, or absent.

No input becomes an activation gate until the existing calibration report shows benefit across enough independent episodes. External users continue receiving educational wording only.

## Licensing and product-rights checklist

The vendor evaluation is blocked until written answers cover:

1. internal analytics and storage in immutable research snapshots;
2. display of raw consensus/sector values to internal users;
3. display of raw or derived values to members, if ever desired;
4. derived expectation-gap outputs, including whether they remain licensed data;
5. retention required for audit/calibration and backup copies;
6. deletion or purge obligations on termination;
7. use in AI prompts, model explanations, eval fixtures, and any model training or fine-tuning;
8. per-user, per-query, redistribution, database and derived-data fees;
9. attribution requirements;
10. whether delayed/private/public API entitlements differ;
11. rights for Canadian securities and cross-listed issuer mapping;
12. whether historical point-in-time rows can be backfilled and retained.

LSEG's public redistribution documentation is explicit that customer-facing analytics can be redistribution even when data is transformed. S&P's public terms default against copying, distribution, database retention and derivative works unless the order permits them. FactSet's public third-party terms likewise separate downstream redistribution from ordinary access. Therefore “we only show a derived gap” is not a compliance answer by itself.

## Vendor trial acceptance tests

Before selection, run the same test matrix against each candidate and record the results in this plan:

- Every in-scope large-cap Canadian matrix name resolves to the correct issuer/security or is recorded as a material coverage gap; TSXV and low-coverage failures fail closed, and ETF/index rows resolve as unsupported.
- Required measures exist with units, currency, fiscal period, analyst count, mean/median/low/high and revision timestamps for banks, insurers, REITs, cyclicals and operating companies.
- Long-term or multi-year growth is present often enough to be useful, and absence is distinguishable from zero.
- Sector/industry aggregate rows carry taxonomy version, region, constituent date and vendor timestamp.
- Sector valuation rows expose price and estimate timestamps separately, or the vendor documents one composite timestamp with that exact meaning.
- Corrections are point-in-time or explicitly labeled; the trial proves whether a corrected estimate can silently replace history.
- Cross-listed tickers resolve to the same issuer only through verified identifiers, never ticker stripping.
- Snapshot replay of the same vendor/as-of input is deterministic.
- The vendor confirms every required use right in writing.

## Vendor evaluation outreach pack

Use one identical written questionnaire for every candidate; do not rely on a sales call or a marketing page alone. A verbal “yes” is not evidence. The minimum questions are:

1. Exact coverage for the fixed symbol matrix, broken down by exchange, security type, business shape and measure.
2. Exact definitions, fiscal frames, currencies and units for revenue, EPS, cash flow, cash-flow-per-share, FCF, OCF, FFO, EBITDA/EBIT, ROE and long-term growth.
3. Whether mean, median, high, low, standard deviation, analyst count, revision counts and revision timestamps are available for each measure.
4. Which sector/industry taxonomy is included, whether history is included, whether bottom-up sector growth/valuation/revision aggregates are available or only company classifications, and whether valuation aggregates expose separate price and estimate as-of timestamps.
5. Earliest point-in-time history, update cadence, correction behavior, whether historical rows include delisted companies or document survivorship scope, and a sample proving whether a corrected estimate can silently replace an earlier estimate.
6. Stable company/security identifiers, exchange/currency resolution, corporate-action handling, and verified cross-listed issuer mapping.
7. API/bulk/SFTP delivery, rate limits, backfill mechanism and service-account suitability.
8. Written answers to every licensing/product-rights item above, explicitly including immutable snapshots, derived outputs, AI prompts/evals, backups and post-termination retention or purge.
9. Total monthly/annual cost and every per-seat, per-query, per-security, per-sector, redistribution or derived-data fee.
10. A time-boxed sample/API trial using Dutiva's fixed matrix, with no obligation to buy.

A candidate that cannot answer point-in-time behavior and rights in writing does not proceed to implementation, however good its coverage looks.

## Implementation phases after a vendor decision

| Phase | Scope | Activation |
| ----- | ----- | ---------- |
| 1 — contract and sample | Written rights checklist plus fixed-symbol sample files/API trial | No code dependency; no purchase implied by this design |
| 2 — adapter contract | Vendor-neutral TypeScript parser/normalizer and golden fixtures built only from license-permitted sample or synthetic data | Research-only, no production ingestion |
| 3 — identity slice | Deterministic instrument/classification resolver with fail-closed tests | Internal shadow only |
| 4 — consensus slice | Company consensus inputs in versioned snapshots, replacing nothing initially | Internal shadow only |
| 5 — sector-context slice | Sector/industry expectations stored and rendered as internal context | Internal shadow only |
| 6 — calibration comparison | Measure whether licensed inputs improve coverage/confidence/outcomes over Yahoo-derived rows | No activation without measured benefit |
| 7 — product decision | Decide internal display, member display or derived-only exposure based on the signed rights | Requires explicit product/compliance decision |

## Decision recommendation

The next concrete action is not implementation. After explicit founder approval to contact vendors, it is to send the outreach pack to S&P, LSEG, Zacks and Finnhub using the fixed matrix, data contract and rights checklist above. S&P and LSEG remain the authoritative enterprise baseline: S&P for explicit point-in-time snapshots plus GICS packaging, LSEG for documented sector aggregates and Canadian estimate history. Zacks and Finnhub must be evaluated in parallel as cost-sensitive challengers because either could make the difference between a viable licensed input layer and an enterprise feed Dutiva cannot afford. FactSet, Bloomberg, Intrinio packaging and Morningstar remain fallbacks if the trials show better practical coverage, rights or cost.

Until a license exists, absence of authoritative sector/consensus inputs is correct behavior. The engine should remain low-confidence and research-only rather than scraping a brittle substitute.

import { describe, expect, it } from "./testExpect.ts";
import {
  buildExpectationEvidenceAtoms,
  isEvidenceAtomCommensurable,
  normalizeEvidenceAtoms,
  validateEvidenceAtom,
  type EvidenceAtom,
} from "../../../src/data/evidenceAtoms.ts";

const NOW = new Date("2026-12-15T12:00:00Z");
const SOURCE = "expectations:AAPL";

const ownerCashFlowAtom: EvidenceAtom = {
  kind: "guidance",
  metric: "owner_cash_flow_growth",
  horizonYears: 5,
  direction: "supports",
  value: 12,
  unit: "pct",
  asOf: NOW.toISOString(),
  sourceIds: [SOURCE],
  independence: "company",
  confidence: "medium",
};

describe("validateEvidenceAtom", () => {
  it("accepts a cited numeric atom in the implied metric and horizon", () => {
    expect(validateEvidenceAtom(ownerCashFlowAtom, [SOURCE], NOW)).toEqual({
      valid: true,
      errors: [],
      commensurableWithOwnerCashFlow: true,
    });
    expect(isEvidenceAtomCommensurable(ownerCashFlowAtom)).toBe(true);
  });

  it("requires a citation from the closed source list", () => {
    const result = validateEvidenceAtom(ownerCashFlowAtom, ["news:1"], NOW);
    expect(result.valid).toBe(false);
    expect(result.errors).toContain("uncited_source");
  });

  it("keeps non-cash-flow evidence valid but not numerically commensurable", () => {
    const atom = {
      ...ownerCashFlowAtom,
      kind: "consensus",
      metric: "revenue_growth",
      independence: "market",
    } as const;
    const result = validateEvidenceAtom(atom, [SOURCE], NOW);
    expect(result.valid).toBe(true);
    expect(result.commensurableWithOwnerCashFlow).toBe(false);
  });

  it("rejects false precision, bad ranges, missing values and future dates", () => {
    expect(
      validateEvidenceAtom(
        { ...ownerCashFlowAtom, value: null, range: { low: 8, base: 5, high: 12 } },
        [SOURCE],
        NOW,
      ).errors,
    ).toEqual(expect.arrayContaining(["invalid_range"]));
    expect(
      validateEvidenceAtom({ ...ownerCashFlowAtom, value: null }, [SOURCE], NOW).errors,
    ).toContain("missing_value");
    expect(
      validateEvidenceAtom({ ...ownerCashFlowAtom, asOf: "2026-12-16T12:00:00Z" }, [SOURCE], NOW)
        .errors,
    ).toContain("future_as_of");
    expect(
      validateEvidenceAtom({ ...ownerCashFlowAtom, unit: "USD" }, [SOURCE], NOW).errors,
    ).toContain("invalid_unit");
    expect(
      validateEvidenceAtom({ ...ownerCashFlowAtom, value: "strong" }, [SOURCE], NOW).errors,
    ).toContain("invalid_value_type");
  });

  it("normalizes only well-formed persisted atoms", () => {
    expect(normalizeEvidenceAtoms([ownerCashFlowAtom, { kind: "consensus" }])).toEqual([
      ownerCashFlowAtom,
    ]);
  });
});

describe("buildExpectationEvidenceAtoms", () => {
  const inputs = {
    nextYearRevenueGrowthPct: 15,
    nextYearRevenueAnalystCount: 8,
    nextYearEpsGrowthPct: 20,
    nextYearEpsAnalystCount: 8,
    epsRevision30dPct: 2.4,
    operatingMarginPct: 31,
    freeCashflow: 100_000_000,
    operatingCashflow: 125_000_000,
    annualFinancials: [
      { year: 2025, revenue: 110, earnings: 20, profitMarginPct: 18.2, currency: "USD" },
      { year: 2024, revenue: 100, earnings: 16, profitMarginPct: 16, currency: "USD" },
      { year: 2023, revenue: 90, earnings: 10, profitMarginPct: 11.1, currency: "USD" },
    ],
    estimatesAsOf: NOW.toISOString(),
  };

  it("builds cited deterministic atoms without owner-cash-flow proxies", () => {
    const atoms = buildExpectationEvidenceAtoms(inputs, SOURCE);
    expect(atoms.map((a) => `${a.kind}:${a.metric}`)).toEqual([
      "consensus:revenue_growth",
      "consensus:eps_growth",
      "revision:eps_growth",
      "history:margin",
      "risk:cash_conversion",
      "history:revenue_growth",
      "history:eps_growth",
    ]);
    expect(atoms.every((a) => a.asOf === NOW.toISOString())).toBe(true);
    expect(atoms.every((a) => a.sourceIds.join(",") === SOURCE)).toBe(true);
    expect(
      atoms.find((a) => a.metric === "revenue_growth" && a.kind === "consensus"),
    ).toMatchObject({
      direction: "supports",
      value: 15,
      confidence: "medium",
      independence: "market",
    });
    expect(atoms.find((a) => a.metric === "cash_conversion")).toMatchObject({
      value: 80,
      direction: "neutral",
      confidence: "low",
      independence: "realized",
    });
    expect(atoms.find((a) => a.metric === "eps_growth" && a.kind === "history")).toMatchObject({
      value: 25,
      direction: "supports",
    });
    expect(atoms.some(isEvidenceAtomCommensurable)).toBe(false);
    expect(atoms.every((a) => validateEvidenceAtom(a, [SOURCE], NOW).valid)).toBe(true);
  });

  it("does not compute earnings growth across a loss-to-profit crossover", () => {
    const atoms = buildExpectationEvidenceAtoms(
      {
        ...inputs,
        annualFinancials: [
          { year: 2025, revenue: 110, earnings: 20, profitMarginPct: 18.2, currency: "USD" },
          { year: 2024, revenue: 100, earnings: -2, profitMarginPct: -2, currency: "USD" },
        ],
      },
      SOURCE,
    );
    expect(atoms.some((a) => a.kind === "history" && a.metric === "eps_growth")).toBe(false);
    expect(atoms.some((a) => a.kind === "history" && a.metric === "revenue_growth")).toBe(true);
  });

  it("returns no uncited atoms", () => {
    expect(buildExpectationEvidenceAtoms(inputs, "")).toEqual([]);
    expect(buildExpectationEvidenceAtoms({ ...inputs, estimatesAsOf: undefined }, SOURCE)).toEqual(
      [],
    );
  });
});

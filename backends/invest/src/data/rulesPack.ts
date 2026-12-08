/**
 * The Canada rules pack (docs/CHARTER.md A4.2): every registered-account
 * figure the Charter uses, versioned, with a source and a retrieval date.
 * Nothing here is hard-coded in UI strings — copy reads these numbers and
 * names the pack's version and date beside any tax figure (Charter §5).
 *
 * Refreshed each January. Users confirm their own room in CRA My Account;
 * the CRA's own figures can lag, so the app never treats them as exact.
 */

export interface RulesPack {
  version: string;
  /** The tax year the pack is for — older than the current year → CH21. */
  taxYear: number;
  retrieved: string;
  source: string;
  tfsaAnnualLimit: Record<number, number>;
  rrspDollarLimit: Record<number, number>;
  rrspEarnedIncomePct: number;
  rrspOvercontributionBuffer: number;
  overcontributionPenaltyMonthlyPct: number;
  rrspDeadline: Record<number, string>;
  fhsaAnnual: number;
  fhsaLifetime: number;
  fhsaCarryforwardMax: number;
  hbpWithdrawalLimit: number;
  /** T1135 — cost of foreign property held outside registered accounts. */
  foreignPropertyReportingThreshold: number;
  superficialLossWindowDays: number;
}

export const RULES_PACK: RulesPack = {
  version: "2026.1",
  taxYear: 2026,
  retrieved: "2026-11-07",
  source: "CRA — MP, DB, RRSP, DPSP, ALDA, TFSA limits, YMPE and YAMPE table",
  // 2027 not yet announced as of retrieval.
  tfsaAnnualLimit: { 2026: 7000 },
  rrspDollarLimit: { 2026: 33810, 2027: 35390 },
  rrspEarnedIncomePct: 18,
  rrspOvercontributionBuffer: 2000,
  overcontributionPenaltyMonthlyPct: 1,
  rrspDeadline: { 2026: "2027-03-01" },
  fhsaAnnual: 8000,
  fhsaLifetime: 40000,
  fhsaCarryforwardMax: 8000,
  hbpWithdrawalLimit: 60000,
  foreignPropertyReportingThreshold: 100000,
  superficialLossWindowDays: 30,
};

/** CH21 — the pack is for a tax year that has passed. */
export const rulesPackStale = (pack: RulesPack, now: Date = new Date()) =>
  pack.taxYear < now.getFullYear();

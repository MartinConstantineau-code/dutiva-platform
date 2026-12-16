/**
 * Service-role persistence for versioned expectation snapshots and their
 * research-only outcome measurements. Missing tables or feeds degrade to
 * warnings: this calibration harness must never block price sync, calls,
 * or thesis evaluation before it is calibrated and explicitly activated.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import {
  EXPECTATION_CALIBRATION_BENCHMARK,
  EXPECTATION_CALIBRATION_CURRENCY,
  EXPECTATION_OUTCOME_HORIZONS,
  expectationHorizonDue,
  type ExpectationOutcomeDbRow,
  expectationOutcomeRow,
  type ExpectationSnapshotDbRow,
} from "../../../src/data/expectationSnapshots.ts";
import { type DailyClose, fetchQuote } from "./market.ts";

const num = (v: unknown): number | null => {
  const n = Number(v);
  return Number.isFinite(n) && n > 0 ? n : null;
};

export async function writeExpectationSnapshot(
  sb: SupabaseClient,
  row: ExpectationSnapshotDbRow,
): Promise<boolean> {
  const { error } = await sb.from("invest_expectation_snapshots").upsert(row, {
    onConflict: "asset_class,symbol,as_of,model_version",
    ignoreDuplicates: true,
  });
  return !error;
}

async function benchmarkIssuedMarks(
  sb: SupabaseClient,
  dates: string[],
): Promise<{ marks: Map<string, number>; failed: boolean }> {
  const marks = new Map<string, number>();
  let failed = false;
  for (const date of [...new Set(dates)].slice(0, 100)) {
    const { data, error } = await sb
      .from("invest_benchmark_marks")
      .select("close")
      .eq("symbol", EXPECTATION_CALIBRATION_BENCHMARK)
      .lte("mark_date", date)
      .order("mark_date", { ascending: false })
      .limit(1)
      .maybeSingle();
    if (error) {
      failed = true;
      continue;
    }
    const close = num(data?.close);
    if (close !== null) marks.set(date, close);
  }
  return { marks, failed };
}

function inputCurrency(inputs: Record<string, unknown>): string | null {
  const raw = inputs.quoteCurrency ?? inputs.currency;
  const text = typeof raw === "string" ? raw.trim().toUpperCase() : "";
  return /^[A-Z]{3}$/.test(text) ? text : null;
}

function closeOnOrBefore(
  history: DailyClose[] | undefined,
  date: string,
): number | null {
  let out: number | null = null;
  for (const row of history ?? []) {
    if (row.date > date) break;
    const close = num(row.close);
    if (close !== null) out = close;
  }
  return out;
}

interface CalibrationFxSeries {
  current: number | null;
  history?: DailyClose[];
}

async function fetchCalibrationFxSeries(
  currencies: string[],
): Promise<{ series: Map<string, CalibrationFxSeries>; failed: boolean }> {
  const entries = await Promise.all(
    currencies.slice(0, 8).map(async (currency) => {
      const quote = await fetchQuote(
        `${currency}${EXPECTATION_CALIBRATION_CURRENCY}=X`,
        "other" as never,
        "2y",
      ).catch(() => null);
      return [
        currency,
        quote
          ? {
            current: num(quote.price) ??
              closeOnOrBefore(quote.history, "9999-12-31"),
            history: quote.history,
          }
          : null,
      ] as const;
    }),
  );
  return {
    series: new Map(
      entries.flatMap(([currency, series]) =>
        series ? [[currency, series] as const] : []
      ),
    ),
    failed: entries.some(([, series]) => series === null) ||
      currencies.length > 8,
  };
}

/** Measure due snapshots at 1/3/6/12 months. Rows are shared and keyed by
    snapshot identity plus horizon; duplicate sweeps do not rewrite history. */
export async function expectationOutcomesPass(
  sb: SupabaseClient,
  now = new Date(),
): Promise<{ measured: number; warnings: string[] }> {
  const warnings: string[] = [];
  const firstDue = new Date(now.getTime() - 30 * 86_400_000).toISOString()
    .slice(0, 10);
  const { data: snapshots, error } = await sb
    .from("invest_expectation_snapshots")
    .select(
      "asset_class,symbol,as_of,model_version,inputs,implied,evidence,assessment",
    )
    .lte("as_of", firstDue)
    .order("as_of")
    .limit(500);
  if (error) {
    return { measured: 0, warnings: ["expectation_outcomes_read_failed"] };
  }
  const rows = (snapshots ?? []) as unknown as ExpectationSnapshotDbRow[];
  if (!rows.length) return { measured: 0, warnings };

  /* A snapshot with its 12-month row is finished. Skip those keys before
     fetching marks so completed research rows do not consume the mark and write budget on every sweep. */
  const completed = new Set<string>();
  const { data: completedRows, error: completedError } = await sb
    .from("invest_expectation_outcomes")
    .select("asset_class,symbol,as_of,model_version")
    .eq("horizon_months", 12)
    .gte("as_of", rows[0]?.as_of ?? firstDue)
    .limit(1000);
  if (completedError) {
    warnings.push("expectation_outcomes_completed_read_failed");
  }
  for (const row of completedRows ?? []) {
    completed.add(
      `${row.asset_class}:${row.symbol}:${row.as_of}:${row.model_version}`,
    );
  }
  const pendingRows = rows.filter((row) =>
    !completed.has(
      `${row.asset_class}:${row.symbol}:${row.as_of}:${row.model_version}`,
    )
  );
  if (!pendingRows.length) return { measured: 0, warnings };

  const symbols = [...new Set(pendingRows.map((row) => row.symbol))];
  const { data: markRows, error: markError } = await sb
    .from("invest_market_snapshots")
    .select("asset_class,symbol,price")
    .eq("source", "feed")
    .in("symbol", symbols);
  if (markError) warnings.push("expectation_outcomes_marks_failed");
  const closingMarks = new Map<string, number>();
  for (const row of markRows ?? []) {
    const price = num(row.price);
    if (price !== null) {
      closingMarks.set(`${row.asset_class}:${row.symbol}`, price);
    }
  }

  const { data: benchmarkQuote } = await sb
    .from("invest_market_snapshots")
    .select("price")
    .eq("source", "feed")
    .eq("asset_class", "etf")
    .eq("symbol", EXPECTATION_CALIBRATION_BENCHMARK)
    .maybeSingle();
  let benchmarkClosing = num(benchmarkQuote?.price);
  if (benchmarkClosing === null) {
    const { data: latestBenchmark } = await sb
      .from("invest_benchmark_marks")
      .select("close")
      .eq("symbol", EXPECTATION_CALIBRATION_BENCHMARK)
      .lte("mark_date", now.toISOString().slice(0, 10))
      .order("mark_date", { ascending: false })
      .limit(1)
      .maybeSingle();
    benchmarkClosing = num(latestBenchmark?.close);
  }

  const issued = await benchmarkIssuedMarks(
    sb,
    pendingRows.map((row) => row.as_of),
  );
  if (issued.failed) {
    warnings.push("expectation_outcomes_benchmark_history_failed");
  }

  const currencies = [
    ...new Set(
      pendingRows
        .map((row) => inputCurrency(row.inputs))
        .filter((currency): currency is string =>
          currency !== null && currency !== EXPECTATION_CALIBRATION_CURRENCY
        ),
    ),
  ];
  const fx = await fetchCalibrationFxSeries(currencies).catch(() => ({
    series: new Map<string, CalibrationFxSeries>(),
    failed: true,
  }));
  if (fx.failed) warnings.push("expectation_outcomes_fx_failed");

  const outcomes: ExpectationOutcomeDbRow[] = [];
  for (const snapshot of pendingRows) {
    const currency = inputCurrency(snapshot.inputs);
    const fxSeries = currency === null ? undefined : fx.series.get(currency);
    const fxIssuedRate =
      currency === null || currency === EXPECTATION_CALIBRATION_CURRENCY
        ? null
        : closeOnOrBefore(fxSeries?.history, snapshot.as_of);
    const fxClosingRate =
      currency === null || currency === EXPECTATION_CALIBRATION_CURRENCY
        ? null
        : fxSeries?.current ?? null;
    const closing = closingMarks.get(
      `${snapshot.asset_class}:${snapshot.symbol}`,
    );
    if (closing === undefined) continue;
    for (const horizon of EXPECTATION_OUTCOME_HORIZONS) {
      if (!expectationHorizonDue(snapshot.as_of, horizon, now)) continue;
      const shaped = expectationOutcomeRow({
        snapshot,
        horizonMonths: horizon,
        closingMark: closing,
        benchmarkIssuedMark: issued.marks.get(snapshot.as_of) ?? null,
        benchmarkClosingMark: benchmarkClosing,
        fxIssuedRate,
        fxClosingRate,
        now,
      });
      if (shaped) outcomes.push(shaped);
      if (outcomes.length >= 200) break;
    }
    if (outcomes.length >= 200) break;
  }
  if (!outcomes.length) return { measured: 0, warnings };
  const { error: writeError } = await sb.from("invest_expectation_outcomes")
    .upsert(outcomes, {
      onConflict: "asset_class,symbol,as_of,model_version,horizon_months",
      ignoreDuplicates: true,
    });
  if (writeError) {
    warnings.push("expectation_outcomes_write_failed");
    return { measured: 0, warnings };
  }
  return { measured: outcomes.length, warnings };
}

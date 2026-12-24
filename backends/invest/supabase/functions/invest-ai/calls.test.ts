import { assertEquals } from "jsr:@std/assert";
import { EXPECTATION_CALIBRATION_REPORT_VERSION } from "../../../src/data/expectationCalibration.ts";
import { investAiHandler } from "./handler.ts";

type Row = Record<string, unknown>;
type State = { calibrationError?: { message: string } | null };

function rows(table: string): unknown {
  if (table === "invest_expectation_calibration_reports") {
    return [{
      as_of: "2026-12-16",
      report_version: EXPECTATION_CALIBRATION_REPORT_VERSION,
      generated_at: "2026-12-16T12:00:00Z",
      report: {
        reportVersion: EXPECTATION_CALIBRATION_REPORT_VERSION,
        generatedAt: "2026-12-16T12:00:00Z",
        activation: "research_only",
        snapshotCount: 1,
        outcomeCount: 0,
        matchedOutcomeCount: 0,
        unmatchedOutcomeCount: 0,
        coverage: [],
        buckets: [],
        limitations: ["research_only_not_activation"],
      },
    }];
  }
  if (table === "invest_idea_themes") {
    return [{ theme: "Canadian banks", enabled: true }];
  }
  return [];
}

function single(table: string): unknown {
  if (table === "invest_access") return { role: "client" };
  if (table === "profiles") return { prefs: {} };
  return null;
}

function queryFor(
  table: string,
  state: State,
): PromiseLike<{ data: unknown; error: unknown }> & Row {
  const q: Row = {
    select: () => q,
    eq: () => q,
    in: () => q,
    order: () => q,
    limit: () => q,
    not: () => q,
    is: () => q,
    maybeSingle: () => Promise.resolve({ data: single(table), error: null }),
    then: (
      resolve: (v: { data: unknown; error: unknown }) => unknown,
      reject?: (e: unknown) => unknown,
    ) =>
      Promise.resolve({
        data: rows(table),
        error: table === "invest_expectation_calibration_reports"
          ? state.calibrationError ?? null
          : null,
      }).then(resolve, reject),
  };
  return q as PromiseLike<{ data: unknown; error: unknown }> & Row;
}

function client(state: State = {}) {
  return {
    auth: {
      getUser: () =>
        Promise.resolve({
          data: {
            user: {
              id: "00000000-0000-4000-8000-000000000001",
              email: "admin@dutiva.ca",
              email_confirmed_at: "2026-01-01T00:00:00Z",
            },
          },
          error: null,
        }),
    },
    from: (table: string) => queryFor(table, state),
  };
}

function request() {
  return new Request("https://functions.example/invest-ai", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer test",
    },
    body: JSON.stringify({ action: "calls" }),
  });
}

Deno.test("invest-ai calls returns the latest research calibration envelope", async () => {
  const res = await investAiHandler(request(), client() as never);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.calibrationReport.asOf, "2026-12-16");
  assertEquals(
    body.calibrationReport.reportVersion,
    EXPECTATION_CALIBRATION_REPORT_VERSION,
  );
  assertEquals(body.calibrationReport.report.activation, "research_only");
  assertEquals(body.ideaThemes, ["Canadian banks"]);
});

Deno.test("invest-ai calls keeps calls readable when calibration reads fail", async () => {
  const res = await investAiHandler(
    request(),
    client({ calibrationError: { message: "database unavailable" } }) as never,
  );
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.calibrationReport, { error: "read_failed" });
  assertEquals(body.calls, []);
});

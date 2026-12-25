import { assertEquals } from "jsr:@std/assert";
import { evaluateCharter } from "../../../src/data/charterEval.ts";
import { emptyCharterBody } from "../../../src/data/charterRules.ts";

Deno.test("charter position cap compares exact decimal shares", () => {
  const e = evaluateCharter({
    body: emptyCharterBody(new Date("2026-01-01T00:00:00Z")),
    positions: [{ symbol: "ABC", valueBase: 0.07, costBase: 0.07 }],
    bets: [],
    history: [],
    signedAt: null,
    portfolioValue: 0.7,
    now: new Date("2026-01-02T00:00:00Z"),
  });
  const monitor = e.monitors.find((m) => m.id === "position:ABC");
  assertEquals(monitor?.now, 10);
  assertEquals(monitor?.status, "drifting");
});

Deno.test("charter drawdown trigger compares exact decimal history", () => {
  const body = emptyCharterBody(new Date("2026-01-01T00:00:00Z"));
  body.behaviour.precommitments = [{
    id: "p1",
    drawdownPct: 15,
    myWords: "hold",
  }];
  const e = evaluateCharter({
    body,
    positions: [],
    bets: [],
    history: [0.07, 0.059500000000000004],
    signedAt: null,
    now: new Date("2026-01-02T00:00:00Z"),
  });
  const monitor = e.monitors.find((m) => m.id === "drawdown");
  assertEquals(monitor?.status, "drifting");
  assertEquals(e.precommitmentId, undefined);
});

Deno.test("charter evaluation accepts exact decimal text inputs", () => {
  const e = evaluateCharter({
    body: emptyCharterBody(new Date("2026-01-01T00:00:00Z")),
    positions: [{ symbol: "ABC", valueBase: "0.07", costBase: "0.07" }],
    bets: [],
    history: ["0.07", "0.059500000000000004"],
    signedAt: null,
    portfolioValue: "0.7",
    now: new Date("2026-01-02T00:00:00Z"),
  });
  const monitor = e.monitors.find((m) => m.id === "position:ABC");
  assertEquals(monitor?.now, 10);
  assertEquals(monitor?.status, "drifting");
});

import { assert, assertEquals } from "jsr:@std/assert";
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { emptyCharterBody, normalizeBody } from "../../../src/data/charterRules.ts";
import { confirmCharter, signCharter } from "./charter.ts";

function signableBody() {
  const b = emptyCharterBody();
  b.position.takeHomeMonthly = 5000;
  b.position.essentialSpendMonthly = 3000;
  b.position.otherIncomeMonthly = 0;
  b.position.emergencyCash = 20000;
  b.position.emergencyFloorMonths = 3;
  b.position.netWorth = 100000;
  b.position.employment = "salaried";
  b.goals = [{
    id: "g1",
    name: "Retire",
    targetReal: 10000,
    targetDate: "2045-01-01",
    priority: "essential",
    flexibility: "fixed",
    accounts: ["rrsp"],
    assignedBalance: 0,
    monthlyContribution: 500,
    notes: "",
  }];
  b.rehearsal.date = new Date().toISOString().slice(0, 10);
  b.rehearsal.portfolioValue = 100000;
  b.rehearsal.answers = { 15: "hold", 25: "hold", 35: "hold", 50: "hold" };
  b.governance.falsification = [{ id: "f1", text: "My plan still works if markets fall." }];
  return normalizeBody(b);
}

function query(rows: Record<string, unknown>[]) {
  const q = {
    select: () => q,
    eq: () => q,
    is: () => q,
    order: () => q,
    limit: () => q,
    update: () => {
      throw new Error("direct charter update used");
    },
    insert: () => {
      throw new Error("direct review insert used");
    },
    then: (resolve: (v: { data: Record<string, unknown>[]; error: null }) => unknown) =>
      resolve({ data: rows, error: null }),
  };
  return q;
}

function client(options: { rpcError?: { message: string; details?: string | null }; rpc?: (args: Record<string, unknown>) => void }) {
  const draftBody = signableBody();
  const row = {
    id: "draft-1",
    user_id: "user-1",
    version: 0,
    status: "draft",
    sync_revision: 41,
    body: draftBody,
    rules_pack: "",
  };
  const sb = {
    from: (table: string) => {
      if (table === "invest_charters") return query([row]);
      return query([]);
    },
    rpc: (_name: string, args: Record<string, unknown>) => {
      options.rpc?.(args);
      return Promise.resolve({
        data: options.rpcError ? null : { result: "ok" },
        error: options.rpcError ?? null,
      });
    },
  };
  return sb as unknown as SupabaseClient;
}

function confirmClient(options: { rpcError?: { message: string; details?: string | null }; rpc?: (args: Record<string, unknown>) => void }) {
  const base = {
    user_id: "user-1",
    body: signableBody(),
    rules_pack: "",
  };
  const rows = [
    { ...base, id: "active-1", version: 1, status: "signed", stress_edit: false, confirmed_at: null },
    {
      ...base,
      id: "waiting-1",
      version: 2,
      status: "signed",
      stress_edit: true,
      confirmed_at: null,
      effective_at: "2026-12-01T00:00:00.000Z",
    },
  ];
  const sb = {
    from: (table: string) => query(table === "invest_charters" ? rows : []),
    rpc: (_name: string, args: Record<string, unknown>) => {
      options.rpc?.(args);
      return Promise.resolve({
        data: options.rpcError ? null : { result: "ok" },
        error: options.rpcError ?? null,
      });
    },
  };
  return sb as unknown as SupabaseClient;
}

const live = { marked: [], theses: [], totalValue: "100000" };
const signInput = {
  draftId: "draft-1",
  name: "Sam",
  reason: "The annual review is complete and the plan still fits.",
  review: [{ id: "f1", result: "held" }],
};

Deno.test("sign charter commits through the compare-and-sign RPC", async () => {
  const sentRows: Record<string, unknown>[] = [];
  const res = await signCharter(
    client({ rpc: (args) => sentRows.push(args) }),
    "user-1",
    signInput,
    live,
  );
  assertEquals(res.status, 200);
  assert(sentRows.length === 1, "sign commit RPC was not called");
  const sent = sentRows[0];
  assertEquals(sent.p_draft_id, "draft-1");
  assertEquals(sent.p_base_revision, 41);
  assertEquals(sent.p_version, 1);
  assertEquals(sent.p_review_what, "Annual review — version 1");
  assertEquals((sent.p_review_payload as { results: unknown[] }).results, signInput.review);
});

Deno.test("sign charter maps a compare conflict instead of overwriting", async () => {
  const res = await signCharter(
    client({ rpcError: { message: "sync_conflict", details: null } }),
    "user-1",
    signInput,
    live,
  );
  assertEquals(res.status, 409);
  assertEquals(await res.json(), { error: "sync_conflict" });
});

Deno.test("confirm charter commits through the lifecycle RPC", async () => {
  const sentRows: Record<string, unknown>[] = [];
  const res = await confirmCharter(
    confirmClient({ rpc: (args) => sentRows.push(args) }),
    "user-1",
    { id: "waiting-1" },
  );
  assertEquals(res.status, 200);
  assert(sentRows.length === 1, "confirm commit RPC was not called");
  assertEquals(sentRows[0], {
    p_user_id: "user-1",
    p_charter_id: "waiting-1",
    p_supersedes: "active-1",
  });
});

Deno.test("confirm charter maps a lost withdraw race without confirming it", async () => {
  const res = await confirmCharter(
    confirmClient({ rpcError: { message: "nothing_waiting", details: null } }),
    "user-1",
    { id: "waiting-1" },
  );
  assertEquals(res.status, 409);
  assertEquals(await res.json(), { error: "charter_nothing_waiting" });
});

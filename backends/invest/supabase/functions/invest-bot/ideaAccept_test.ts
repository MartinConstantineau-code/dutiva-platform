import { assertEquals } from "jsr:@std/assert";
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { applySuggestion } from "./handler.ts";

type Row = Record<string, unknown>;

type Query = {
  select: () => Query;
  eq: () => Query;
  maybeSingle: () => Promise<{ data: Row | null }>;
  upsert: (row: Row, opts?: Row) => Promise<{ error: null }>;
  insert: (row: Row) => Promise<{ error: null }>;
};

function client(existingThesis: Row | null) {
  const watchlist: Row[] = [];
  const theses: Row[] = [];
  const query: Query = {
    select: () => query,
    eq: () => query,
    maybeSingle: () => Promise.resolve({ data: existingThesis }),
    upsert: (row) => {
      watchlist.push(row);
      return Promise.resolve({ error: null });
    },
    insert: (row) => {
      theses.push(row);
      return Promise.resolve({ error: null });
    },
  };
  return {
    sb: { from: () => query } as unknown as SupabaseClient,
    watchlist,
    theses,
  };
}

const idea = {
  symbol: "VRT",
  assetClass: "equity",
  thesis: "AI data-center power demand keeps its backlog growing.",
  thesisFr: "La demande d’énergie pour l’IA fait croître son carnet.",
  betKind: "compounder",
  proveWrong: "Backlog conversion slows for two quarters.",
};

Deno.test("idea accept: watchlists the symbol and starts its thesis draft", async () => {
  const { sb, watchlist, theses } = client(null);
  const answer = await applySuggestion(sb, "u1", "idea", idea, { internal: true });
  assertEquals(answer, { ok: true, applied: true, thesisStarted: true });
  assertEquals(watchlist[0], {
    user_id: "u1",
    asset_class: "equity",
    symbol: "VRT",
  });
  assertEquals(theses[0]?.status, "unscanned");
  assertEquals(theses[0]?.archetype, "compounder");
  assertEquals(theses[0]?.not_betting_on, "Backlog conversion slows for two quarters.");
});

Deno.test("idea accept: an existing thesis is never overwritten", async () => {
  const { sb, watchlist, theses } = client({ id: "already-here" });
  const answer = await applySuggestion(sb, "u1", "idea", idea, { internal: true });
  assertEquals(answer, { ok: true, applied: true, thesisStarted: false });
  assertEquals(watchlist.length, 1);
  assertEquals(theses.length, 0);
});

Deno.test("idea accept: the external tier is refused", async () => {
  const { sb, watchlist, theses } = client(null);
  const answer = await applySuggestion(sb, "u1", "idea", idea, { internal: false });
  assertEquals(answer, { ok: false, error: "forbidden", status: 403 });
  assertEquals(watchlist.length, 0);
  assertEquals(theses.length, 0);
});

Deno.test(
  "call rule feedback accept: review is acknowledged without rewriting a strategy",
  async () => {
    const { sb } = client(null);
    const answer = await applySuggestion(
      sb,
      "u1",
      "rule_tune",
      { callRule: "entry_open", reason: "calls_underperform" },
      { internal: true },
    );
    assertEquals(answer, { ok: true, applied: true });
  },
);

Deno.test("memory accept: confirmation is not assistant consent", async () => {
  const inserted: Row[] = [];
  const sb = {
    from: () => ({
      insert: (row: Row) => {
        inserted.push(row);
        return Promise.resolve({ error: null });
      },
    }),
  } as unknown as SupabaseClient;

  const answer = await applySuggestion(sb, "u1", "memory", {
    text: "Prefers broad index funds",
    kind: "preference",
  });

  assertEquals(answer, { ok: true, applied: true });
  assertEquals(inserted.length, 1);
  assertEquals(inserted[0]?.assistant_consent_at, null);
  assertEquals(typeof inserted[0]?.confirmed_at, "string");
});

Deno.test("goal accept preserves exact decimal text and rejects excess precision", async () => {
  const inserted: Row[] = [];
  const sb = {
    from: () => ({
      insert: (row: Row) => {
        inserted.push(row);
        return Promise.resolve({ error: null });
      },
    }),
  } as unknown as SupabaseClient;
  const goal = {
    title: "Exact book target",
    metric: "book_value",
    op: "gte",
    target: "150.1234567890123456789012345678",
    baseline: "100.0000000000000000000000000001",
  };

  assertEquals(await applySuggestion(sb, "u1", "goal", goal, { internal: true }), {
    ok: true,
    applied: true,
  });
  assertEquals(inserted[0]?.target, goal.target);
  assertEquals(inserted[0]?.baseline, goal.baseline);

  inserted.length = 0;
  assertEquals(
    await applySuggestion(sb, "u1", "goal", {
      ...goal,
      target: "0.10000000000000000000000000001",
    }, { internal: true }),
    { ok: false, error: "incomplete_goal" },
  );
  assertEquals(inserted.length, 0);
});

/**
 * Deno tests — the real accept handler (acceptCharterClause) and the
 * chat gate (gateClauseActions) over a fake Supabase client: the
 * compare-and-swap, the signed-row lock, the double accept and the
 * malformed shape (CHARTER.md §5, step 6).
 */
import { assert, assertEquals } from "jsr:@std/assert";
import { acceptCharterClause, gateClauseActions, interviewOpening } from "./charterClause.ts";
import { hashCharterBody, type CharterClausePayload } from "../../../src/data/charterInterview.ts";
import { emptyCharterBody, normalizeBody } from "../../../src/data/charterRules.ts";
import type { CharterBody } from "../../../src/data/charterTypes.ts";

/* ---- a tiny fake of the supabase-js chain the handler uses ---- */

interface Row {
  id: string;
  user_id: string;
  status: string;
  body: unknown;
  updated_at: string;
}

const deepEq = (a: unknown, b: unknown): boolean => JSON.stringify(a) === JSON.stringify(b);
/* postgrest-js writes eq.${value} — an object value serializes as
   "eq.[object Object]" and PostgREST 400s (22P02). The fake refuses
   the same way so a body-object eq can't pretend to compare. */
const scalar = (v: unknown) => v == null || typeof v !== "object";
const PG_ERR = { code: "22P02", message: "invalid input syntax" };

/** `afterSelect` runs after each maybeSingle — the hook for a draft
    that moved or signed between the read and the update. Selects hand
    back snapshots (structuredClone), like the wire would. */
function fakeSb(rows: Row[], afterSelect?: (call: number) => void) {
  type Q = { col: string; val: unknown };
  let calls = 0;
  let seq = 100;
  const badEq = (conds: Q[]) => conds.some((c) => !scalar(c.val));
  const match = (conds: Q[]) =>
    rows.filter((r) => conds.every((c) => deepEq(r[c.col as keyof Row], c.val)));
  const table = () => ({
    select: (_cols: string) => {
      const conds: Q[] = [];
      const q = {
        eq(col: string, val: unknown) {
          conds.push({ col, val });
          return q;
        },
        maybeSingle: async () => {
          if (badEq(conds)) return { data: null, error: PG_ERR };
          const data = match(conds)[0] ?? null;
          const snap = data ? structuredClone(data) : null;
          afterSelect?.(++calls);
          return { data: snap, error: null };
        },
      };
      return q;
    },
    update: (vals: Record<string, unknown>) => {
      const conds: Q[] = [];
      const q = {
        eq(col: string, val: unknown) {
          conds.push({ col, val });
          return q;
        },
        select: (_cols: string) => ({
          /* The CAS semantics Postgres gives for free: the update only
             touches rows still matching every eq — and the trigger
             bumps updated_at on what it touches. */
          then: (resolve: (v: { data: unknown[] | null; error: unknown }) => void) => {
            if (badEq(conds)) resolve({ data: null, error: PG_ERR });
            const hit = match(conds);
            for (const r of hit) {
              Object.assign(r, vals);
              r.updated_at = `t${++seq}`;
            }
            resolve({ data: hit.map((r) => ({ id: r.id })), error: null });
          },
        }),
      };
      return q;
    },
  });
  return { from: (_t: string) => table() };
}

/* ---- fixtures ---- */

const draftBody = (): CharterBody => {
  const b = emptyCharterBody();
  b.allocation.otherThemeCapPct = 15;
  return normalizeBody(b);
};

const tightenClause = (body: CharterBody): CharterClausePayload => ({
  article: "a5",
  field: "allocation.otherThemeCapPct",
  value: 10,
  text: "Keep speculative themes under 10%.",
  baseHash: hashCharterBody(body),
});

const sbRow = (body: unknown, status = "draft"): Row => ({
  id: "ch-1",
  user_id: "u-1",
  status,
  body,
  updated_at: "t1",
});

/* ---- V3: the accept ---- */

Deno.test("accept — a tightening clause patches the draft body", async () => {
  const body = draftBody();
  const rows = [sbRow(body)];
  const r = await acceptCharterClause(fakeSb(rows) as never, "u-1", {
    ...tightenClause(body),
  } as never);
  assertEquals(r, { ok: true, applied: true, flags: [] });
  assertEquals(
    ((rows[0].body as CharterBody).allocation as { otherThemeCapPct: number }).otherThemeCapPct,
    10,
  );
});

Deno.test("accept — only a signed row means no_draft_charter, never a write", async () => {
  const body = draftBody();
  const rows = [sbRow(body, "signed")];
  const r = await acceptCharterClause(fakeSb(rows) as never, "u-1", {
    ...tightenClause(body),
  } as never);
  assertEquals(r.ok, false);
  assertEquals(r.error, "no_draft_charter");
  assertEquals(
    ((rows[0].body as CharterBody).allocation as { otherThemeCapPct: number }).otherThemeCapPct,
    15,
  );
});

Deno.test("accept — a moved draft answers charter_changed with the difference + hash", async () => {
  const body = draftBody();
  const clause = tightenClause(body);
  const moved = draftBody();
  (moved.allocation as { otherThemeCapPct: number }).otherThemeCapPct = 12;
  const rows = [sbRow(moved)];
  const r = await acceptCharterClause(fakeSb(rows) as never, "u-1", { ...clause } as never);
  assertEquals(r.ok, false);
  assertEquals(r.error, "charter_changed");
  assertEquals(r.conflict?.field, "allocation.otherThemeCapPct");
  assertEquals(r.conflict?.proposed, 10);
  assertEquals(r.conflict?.current, 12);
  assertEquals(r.conflict?.hash, hashCharterBody(moved));
  // The holder's confirm carries that hash back — then it writes.
  const r2 = await acceptCharterClause(
    fakeSb(rows) as never,
    "u-1",
    { ...clause } as never,
    r.conflict!.hash,
  );
  assertEquals(r2, { ok: true, applied: true, flags: [] });
});

Deno.test("accept — a stale confirm hash doesn't write either", async () => {
  const body = draftBody();
  const clause = tightenClause(body);
  const moved = draftBody();
  (moved.allocation as { otherThemeCapPct: number }).otherThemeCapPct = 12;
  const rows = [sbRow(moved)];
  const r = await acceptCharterClause(
    fakeSb(rows) as never,
    "u-1",
    { ...clause } as never,
    "stale-hash",
  );
  assertEquals(r.ok, false);
  assertEquals(r.error, "charter_changed");
});

Deno.test("accept — a draft that moved between read and write updates zero rows", async () => {
  const body = draftBody();
  const clause = tightenClause(body);
  const rows = [sbRow(structuredClone(body))];
  /* The select hands the accept a snapshot; the stored row then moves
     (another turn, a Builder edit — which the trigger stamps with a
     new updated_at). The CAS matches nothing — zero rows, never
     applied: true. */
  const sb = fakeSb(rows, (call) => {
    if (call === 1) {
      (rows[0].body as { allocation: { otherThemeCapPct: number } }).allocation.otherThemeCapPct =
        11;
      rows[0].updated_at = "t2";
    }
  });
  const r = await acceptCharterClause(sb as never, "u-1", { ...clause } as never);
  assertEquals(r.ok, false);
  assertEquals(r.error, "charter_changed");
  assertEquals(r.applied, undefined);
  // And the row is untouched — the CAS refused it, nobody overwrote.
  assertEquals(
    (rows[0].body as { allocation: { otherThemeCapPct: number } }).allocation.otherThemeCapPct,
    11,
  );
});

Deno.test("accept — a draft signed between read and write answers no_draft_charter", async () => {
  const body = draftBody();
  const clause = tightenClause(body);
  const rows = [sbRow(structuredClone(body))];
  /* The row signs in the Builder between the accept's read and its
     update: eq("status","draft") matches nothing; the re-read finds
     no draft left. */
  const sb = fakeSb(rows, (call) => {
    if (call === 1) {
      rows[0].status = "signed";
      rows[0].updated_at = "t2";
    }
  });
  const r = await acceptCharterClause(sb as never, "u-1", { ...clause } as never);
  assertEquals(r.ok, false);
  assertEquals(r.error, "no_draft_charter");
});

Deno.test("accept — a double accept shows the difference instead of writing twice", async () => {
  const body = draftBody();
  const clause = tightenClause(body);
  const rows = [sbRow(body)];
  const sb = fakeSb(rows) as never;
  const r1 = await acceptCharterClause(sb, "u-1", { ...clause } as never);
  assertEquals(r1, { ok: true, applied: true, flags: [] });
  /* The same clause again: baseHash names the pre-write body — the
     accept reads it as a difference to review, not a re-write. */
  const r2 = await acceptCharterClause(sb, "u-1", { ...clause } as never);
  assertEquals(r2.ok, false);
  assertEquals(r2.error, "charter_changed");
});

Deno.test("accept — a flagged clause needs the flag confirm (D40)", async () => {
  const body = draftBody();
  /* Buy/sell wording beside a holdings noun flags — the clause is
     good to file, but the accept must see the kinds the holder
     confirmed; a bare or partial confirm asks again. */
  const clause: CharterClausePayload = {
    ...tightenClause(body),
    text: "Rebalance by selling the fund that is above its band.",
  };
  const rows = [sbRow(body)];
  const sb = fakeSb(rows) as never;
  /* No confirm at all — the card's list isn't the holder's word. */
  const r1 = await acceptCharterClause(sb, "u-1", { ...clause } as never);
  assertEquals(r1.ok, false);
  assertEquals(r1.error, "needs_flag_confirm");
  assertEquals(r1.flags, ["buy_sell"]);
  /* A partial or wrong list asks again — never writes. */
  const r2 = await acceptCharterClause(sb, "u-1", { ...clause } as never, undefined, [
    "projection",
  ]);
  assertEquals(r2.ok, false);
  assertEquals(r2.error, "needs_flag_confirm");
  assertEquals(r2.flags, ["buy_sell"]);
  assertEquals(
    ((rows[0].body as CharterBody).allocation as { otherThemeCapPct: number }).otherThemeCapPct,
    15,
  );
  /* The confirmed kinds write — and the row keeps the server's list. */
  const r3 = await acceptCharterClause(sb, "u-1", { ...clause } as never, undefined, ["buy_sell"]);
  assertEquals(r3, { ok: true, applied: true, flags: ["buy_sell"] });
  assertEquals(
    ((rows[0].body as CharterBody).allocation as { otherThemeCapPct: number }).otherThemeCapPct,
    10,
  );
});

Deno.test("accept — an unflagged clause needs no flag confirm", async () => {
  const body = draftBody();
  const rows = [sbRow(body)];
  const r = await acceptCharterClause(fakeSb(rows) as never, "u-1", {
    ...tightenClause(body),
  } as never);
  assertEquals(r, { ok: true, applied: true, flags: [] });
});

Deno.test(
  "accept — a value that doesn't match the schema is refused before any write",
  async () => {
    const body = draftBody();
    const rows = [sbRow(body)];
    // The golden-case shape that would break every Charter read.
    const r = await acceptCharterClause(fakeSb(rows) as never, "u-1", {
      article: "a4",
      field: "accounts",
      value: { tfsa: true, rrsp: false },
      text: "my accounts",
      baseHash: hashCharterBody(body),
    } as never);
    assertEquals(r.ok, false);
    assertEquals(r.error, "clause_refused:bad_shape");
    // And a numeric field carrying an object.
    const r2 = await acceptCharterClause(fakeSb(rows) as never, "u-1", {
      article: "a5",
      field: "allocation.otherThemeCapPct",
      value: { pct: 10 },
      text: "cap",
      baseHash: hashCharterBody(body),
    } as never);
    assertEquals(r2.ok, false);
    assertEquals(r2.error, "clause_refused:bad_shape");
  },
);

/* ---- W1: the fake speaks PostgREST ---- */

Deno.test("fake — an object eq value 400s the way PostgREST would", async () => {
  /* The round-2 CAS did .eq("body", draft.body) — postgrest-js writes
     eq.[object Object] and Postgres answers 22P02. The fake refuses
     the same, so a body-object compare can't pretend to work again. */
  const sb = fakeSb([sbRow(draftBody())]);
  const { data, error } = await (
    sb as never as {
      from: (t: string) => {
        select: (c: string) => {
          eq: (
            col: string,
            v: unknown,
          ) => {
            maybeSingle: () => Promise<{ data: unknown; error: unknown }>;
          };
        };
      };
    }
  )
    .from("invest_charters")
    .select("id")
    .eq("body", { any: "object" })
    .maybeSingle();
  assertEquals(data, null);
  assertEquals((error as { code: string }).code, "22P02");
});

/* ---- X4: the server decides the opening ---- */

/** invest_chat_messages — enough of the wire for the opening query. */
function fakeMsgs(
  msgs: {
    thread_id: string;
    role: string;
    user_id?: string;
    meta?: { interviewArticle?: string };
  }[],
) {
  type Q = { col: string; val: unknown };
  const read = (m: Record<string, unknown>, col: string) => {
    const [k, op] = col.split("->>");
    return op ? (m[k] as Record<string, unknown>)?.[op] : m[col];
  };
  const table = () => ({
    select: (_c: string) => {
      const conds: Q[] = [];
      const q = {
        eq(col: string, val: unknown) {
          conds.push({ col, val });
          return q;
        },
        limit: async (_n: number) => ({
          data: msgs
            .filter((m) => conds.every((c) => read(m as never, c.col) === c.val))
            .map((m) => ({ id: "m" })),
          error: null,
        }),
      };
      return q;
    },
  });
  return { from: (_t: string) => table() };
}

Deno.test("opening — server-derived from the thread's stamped turns", async () => {
  // Fresh thread → opens.
  assertEquals(await interviewOpening(fakeMsgs([]) as never, null, "u-1", "a3"), true);
  // No earlier interview turn for THIS article → opens.
  assertEquals(
    await interviewOpening(
      fakeMsgs([
        { thread_id: "t1", user_id: "u-1", role: "user", meta: { interviewArticle: "a4" } },
      ]) as never,
      "t1",
      "u-1",
      "a3",
    ),
    true,
  );
  // An earlier a3 turn exists → not an opening (a rewritten opening
  // still lands in interview mode; a retried send that stamped keeps
  // the follow-up mode).
  assertEquals(
    await interviewOpening(
      fakeMsgs([
        { thread_id: "t1", user_id: "u-1", role: "user", meta: { interviewArticle: "a3" } },
      ]) as never,
      "t1",
      "u-1",
      "a3",
    ),
    false,
  );
  // Another holder's or another thread's a3 turn doesn't count.
  assertEquals(
    await interviewOpening(
      fakeMsgs([
        { thread_id: "t9", user_id: "u-1", role: "user", meta: { interviewArticle: "a3" } },
      ]) as never,
      "t1",
      "u-1",
      "a3",
    ),
    true,
  );
});

/* ---- S1/S2: the gate ---- */

Deno.test("gate — no draft Charter answers no_draft_charter, not bad_field", () => {
  const reply = {
    en: "I've drafted a clause.",
    fr: "J'ai rédigé une clause.",
    warnings: [] as string[],
    actions: [
      {
        kind: "draft_charter_clause",
        payload: { article: "a5", field: "allocation.otherThemeCapPct", value: 10, text: "cap" },
      },
    ],
  };
  gateClauseActions(reply as never, { interview: true, currentBody: null });
  assertEquals(reply.actions.length, 0);
  assertEquals(reply.warnings.includes("clause_refused:no_draft_charter"), true);
  assertEquals(reply.en.includes("No clause was filed"), true);
});

Deno.test("gate — a clause outside interview mode never files", () => {
  const reply = {
    en: "Here is what I found.",
    fr: "Voici ce que j'ai trouvé.",
    warnings: [] as string[],
    actions: [
      {
        kind: "draft_charter_clause",
        payload: { article: "a5", field: "allocation.otherThemeCapPct", value: 10, text: "cap" },
      },
      { kind: "draft_watch_item", payload: { symbol: "XEQT" } },
    ],
  };
  gateClauseActions(reply as never, { interview: false, currentBody: draftBody() });
  assertEquals(reply.actions.length, 1);
  assertEquals(reply.actions[0].kind, "draft_watch_item");
  assertEquals(reply.warnings.includes("clause_refused:not_interview"), true);
  // The refusal changes the reply — in both languages.
  assertEquals(reply.en.includes("No clause was filed"), true);
  assertEquals(reply.fr.includes("Aucune clause"), true);
});

Deno.test("gate — inside interview mode a refused clause is dropped and named", () => {
  const reply = {
    en: "I've drafted a clause.",
    fr: "J'ai rédigé une clause.",
    warnings: [] as string[],
    actions: [
      {
        kind: "draft_charter_clause",
        payload: {
          article: "a3",
          field: "rehearsal.answers.15",
          value: "sell",
          text: "aggressive",
        },
      },
    ],
  };
  gateClauseActions(reply as never, { interview: true, currentBody: draftBody() });
  assertEquals(reply.actions.length, 0);
  assertEquals(reply.warnings.includes("clause_refused:risk_profile"), true);
  // "I've drafted a clause" can't stand unqualified — the refusal appends.
  assertEquals(reply.en.includes("No clause was filed"), true);
  assertEquals(reply.fr.includes("Aucune clause"), true);
});

Deno.test("gate — inside interview mode a valid clause files untouched", () => {
  const reply = {
    en: "I've drafted a clause.",
    fr: "J'ai rédigé une clause.",
    warnings: [] as string[],
    actions: [
      {
        kind: "draft_charter_clause",
        payload: {
          article: "a5",
          field: "allocation.otherThemeCapPct",
          value: 10,
          text: "Keep speculative themes under 10%.",
        },
      },
    ],
  };
  gateClauseActions(reply as never, { interview: true, currentBody: draftBody() });
  assertEquals(reply.actions.length, 1);
  assertEquals(reply.warnings.length, 0);
  assertEquals(reply.en.includes("No clause was filed"), false);
});

Deno.test("gate — a flagged clause files with its kinds named, server-written flags", () => {
  const reply = {
    en: "I've drafted a clause.",
    fr: "J'ai rédigé une clause.",
    warnings: [] as string[],
    actions: [
      {
        kind: "draft_charter_clause",
        payload: {
          article: "a5",
          field: "allocation.sleeves.core.reason",
          value: "Rebalance by selling the fund above its band.",
          text: "Rebalance by selling the fund above its band.",
          /* A flag the model or client planted is overwritten — the
             server's own scan is the only list that stores (D40). */
          flags: ["security", "made_up"],
        },
      },
    ],
  };
  gateClauseActions(reply as never, { interview: true, currentBody: draftBody() });
  assertEquals(reply.actions.length, 1);
  assertEquals((reply.actions[0].payload as Record<string, unknown>).flags, ["buy_sell"]);
  assertEquals(reply.warnings, ["clause_flagged:buy_sell"]);
  /* A flag isn't a refusal — nothing appends to the reply text. */
  assertEquals(reply.en.includes("No clause was filed"), false);
});

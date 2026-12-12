/**
 * backfill-alert-text — one-off repair for alerts filed before the sweep
 * wrote their text in words: their body is the bare observed number
 * ("-26.770307793345008"). Recomposes title/body in both languages from
 * the stored eval_detail with the same helper the sweep now uses.
 *
 *   deno run --allow-all scripts/backfill-alert-text.ts
 *
 * Needs SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in the env. Idempotent:
 * rows already in words rewrite to the same text.
 */
import { alertText } from "../supabase/functions/invest-bot/handler.ts";
import type { PlannedSignal } from "../src/data/planRun.ts";

const url = Deno.env.get("SUPABASE_URL");
const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
if (!url || !key) {
  console.error("SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY required");
  Deno.exit(1);
}

const headers = {
  apikey: key,
  authorization: `Bearer ${key}`,
  "content-type": "application/json",
};

interface Row {
  id: string;
  symbol: string | null;
  body: string | null;
  eval_detail: {
    metric: string;
    op: string;
    value: number;
    value2?: number;
    observed: number;
    symbol: string | null;
  } | null;
}

const res = await fetch(
  `${url}/rest/v1/invest_signals?select=id,symbol,body,eval_detail` +
    `&kind=eq.alert&status=neq.dismissed&eval_detail=not.is.null`,
  { headers },
);
if (!res.ok) {
  console.error(`select failed: ${res.status} ${await res.text()}`);
  Deno.exit(1);
}
const rows = (await res.json()) as Row[];

let rewritten = 0;
let skipped = 0;
for (const row of rows) {
  const d = row.eval_detail;
  if (!d || typeof d.observed !== "number") {
    skipped++;
    continue;
  }
  const sig = {
    symbol: row.symbol,
    observed: d.observed,
    evalDetail: d,
  } as PlannedSignal;
  const text = alertText(sig);
  if (row.body === text.en) {
    skipped++;
    continue;
  }
  const up = await fetch(`${url}/rest/v1/invest_signals?id=eq.${row.id}`, {
    method: "PATCH",
    headers,
    body: JSON.stringify({
      title: text.en,
      title_fr: text.fr,
      body: text.en,
      body_fr: text.fr,
    }),
  });
  if (!up.ok) {
    console.error(`update ${row.id} failed: ${up.status} ${await up.text()}`);
    continue;
  }
  rewritten++;
  console.log(`${row.symbol ?? "?"}: ${text.en}`);
}
console.log(`done: ${rewritten} rewritten, ${skipped} already fine, of ${rows.length}`);

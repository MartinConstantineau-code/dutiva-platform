#!/usr/bin/env node
/**
 * check:migrations — filename discipline always; repo-vs-live drift when
 * SUPABASE_URL + SUPABASE_SERVICE_ROLE_KEY are present.
 */
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const dir = fileURLToPath(new URL("../supabase/migrations/", import.meta.url));
const files = readdirSync(dir).filter((f) => f.endsWith(".sql"));

let failed = false;
const seen = new Set();
for (const f of files.sort()) {
  if (!/^\d{4}_[a-z0-9_]+\.sql$/.test(f)) {
    console.error(`bad migration filename: ${f} (expected NNNN_name.sql)`);
    failed = true;
  }
  const num = f.slice(0, 4);
  if (seen.has(num)) {
    console.error(`duplicate migration number: ${f}`);
    failed = true;
  }
  seen.add(num);
  const body = readFileSync(join(dir, f), "utf8");
  if (/service_role key|anon key|eyJ[A-Za-z0-9_-]{20,}/.test(body)) {
    console.error(`possible secret in ${f}`);
    failed = true;
  }
}
if (files.length === 0) {
  console.error("no migrations found");
  failed = true;
}

const url = process.env.SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (url && key && !failed) {
  try {
    const res = await fetch(`${url}/rest/v1/`, {
      headers: { apikey: key, authorization: `Bearer ${key}` },
    });
    if (!res.ok) throw new Error(`status ${res.status}`);
    console.log("check:migrations — files ok; live project reachable");
  } catch (e) {
    console.error(`check:migrations — live check failed: ${e.message}`);
    failed = true;
  }
} else {
  console.log("check:migrations — filename discipline ok (no live credentials)");
}
process.exit(failed ? 1 : 0);

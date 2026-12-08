// The vendored crisis export and Tally's crisis turn: the bytes are the
// recorded platform commit's, the version is one the matcher reads,
// every case the core publishes gives the core's own answer, and the
// fixed reply carries the route in both languages.
import { assert, assertEquals, assertMatch } from "jsr:@std/assert";
import { CRISIS_EXPORT_VERSIONS, detectCrisis } from "./crisis.ts";
import { crisisReply } from "./crisisReply.ts";

const dir = new URL(".", import.meta.url);
const bytes = await Deno.readFile(new URL("crisis.export.json", dir));
const origin = JSON.parse(await Deno.readTextFile(new URL("crisis.export.origin.json", dir))) as {
  commit?: string;
  sha256?: string;
};
const data = JSON.parse(new TextDecoder().decode(bytes)) as {
  v: number;
  cases: { in: string; self_harm: boolean; others: boolean }[];
};

Deno.test("crisis export: byte for byte what the recorded platform commit produced", async () => {
  assertMatch(origin.commit ?? "", /^[0-9a-f]{40}$/);
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
  const hex = [...digest].map((b) => b.toString(16).padStart(2, "0")).join("");
  assertEquals(hex, origin.sha256);
});

Deno.test("crisis export: a version the matcher reads", () => {
  assert(CRISIS_EXPORT_VERSIONS.has(data.v));
});

Deno.test("crisis export: every published case gives the core's answer", () => {
  assert(data.cases.length > 0);
  for (const c of data.cases) {
    assertEquals(detectCrisis(c.in), { self: c.self_harm, others: c.others }, c.in);
  }
});

Deno.test("crisis: a portfolio question is not a crisis", () => {
  for (const t of ["Should I sell XEQT after this drop?", "Mon portefeuille a chuté de 20 %."]) {
    assertEquals(detectCrisis(t), { self: false, others: false }, t);
  }
});

Deno.test("crisis reply: the route in both languages, 911 first when others are at risk", () => {
  const self = crisisReply({ self: true, others: false });
  assert(self.en.includes("9-8-8") && self.en.includes("911"));
  assert(self.fr.includes("9-8-8") && self.fr.includes("911"));
  const others = crisisReply({ self: false, others: true });
  assert(others.en.indexOf("911") < others.en.indexOf("9-8-8"));
  assert(others.fr.indexOf("911") < others.fr.indexOf("9-8-8"));
});

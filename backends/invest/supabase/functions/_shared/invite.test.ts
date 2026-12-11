import { assertEquals, assertNotEquals } from "jsr:@std/assert";
import {
  clientIp,
  hashSource,
  INVITE_MAX_NOTE_CHARS,
  inviteCutoffs,
  parseInvite,
} from "./invite.ts";

Deno.test("parseInvite keeps a tidy address, language and note", () => {
  assertEquals(parseInvite({ email: " Sam@Example.CA ", lang: "fr", note: "  Hello\u0007 " }), {
    kind: "ok",
    email: "sam@example.ca",
    lang: "fr",
    note: "Hello",
  });
  assertEquals(parseInvite({ email: "a@b.ca", lang: "de" }), {
    kind: "ok",
    email: "a@b.ca",
    lang: "en",
    note: null,
  });
});

Deno.test("parseInvite refuses what isn't an address", () => {
  for (const email of ["", "nope", "a@b", "a b@c.ca", `${"x".repeat(260)}@b.ca`, 5, null]) {
    assertEquals(parseInvite({ email }), { kind: "invalid" });
  }
  assertEquals(parseInvite(null), { kind: "invalid" });
});

Deno.test("parseInvite springs the trap on the hidden field", () => {
  assertEquals(parseInvite({ email: "a@b.ca", website: "http://spam" }), { kind: "trap" });
});

Deno.test("parseInvite caps the note", () => {
  const r = parseInvite({ email: "a@b.ca", note: "x".repeat(9_000) });
  assertEquals(r.kind === "ok" ? r.note?.length : 0, INVITE_MAX_NOTE_CHARS);
});

Deno.test("clientIp trusts only the platform-reported address", () => {
  assertEquals(clientIp(new Headers({ "x-forwarded-for": "1.2.3.4, 5.6.7.8" })), null);
  assertEquals(clientIp(new Headers({ "cf-connecting-ip": "9.9.9.9" })), "9.9.9.9");
  assertEquals(clientIp(new Headers()), null);
});

Deno.test("inviteCutoffs keep the Privacy page's promise", () => {
  const c = inviteCutoffs(new Date("2026-11-05T12:00:00Z"));
  assertEquals(c.hashBefore, "2026-11-05T11:00:00.000Z");
  assertEquals(c.requestBefore, "2025-11-05T12:00:00.000Z");
});

Deno.test("hashSource is stable within a day and changes across days", async () => {
  const a = await hashSource("1.2.3.4", "salt", new Date("2026-11-05T01:00:00Z"));
  assertEquals(a, await hashSource("1.2.3.4", "salt", new Date("2026-11-05T23:00:00Z")));
  assertNotEquals(a, await hashSource("1.2.3.4", "salt", new Date("2026-11-06T01:00:00Z")));
  assertEquals(a.includes("1.2.3.4"), false);
});

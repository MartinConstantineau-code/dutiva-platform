import { assertEquals } from "jsr:@std/assert";
import {
  readJsonAtMost,
  readJsonObjectAtMost,
  readProviderJsonAtMost,
  readProviderTextAtMost,
  readTextAtMost,
  SMALL_PROVIDER_RESPONSE_LIMIT,
} from "./httpBody.ts";

function request(body: string, headers: Record<string, string> = {}): Request {
  return new Request("https://functions.example/hr", {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body,
  });
}

Deno.test("a declared over-limit JSON body is refused before reading", async () => {
  const read = await readJsonAtMost(request("{}", { "content-length": "65" }), 64);
  assertEquals(read, { kind: "too_large" });
});

Deno.test("an exact-ceiling JSON object still parses", async () => {
  const base = '{"pad":""}';
  const body = base.replace('"pad":""', `"pad":"${"x".repeat(64 - base.length)}"`);
  assertEquals(body.length, 64);
  const read = await readJsonAtMost(request(body), 64);
  assertEquals(read.kind, "ok");
});

Deno.test("a false small length cannot stream past the ceiling", async () => {
  const read = await readJsonAtMost(
    request(`${"x".repeat(65)}`, { "content-length": "4" }),
    64,
  );
  assertEquals(read, { kind: "too_large" });
});

Deno.test("malformed JSON is distinguished from the transport refusal", async () => {
  assertEquals(await readJsonAtMost(request("not json"), 64), { kind: "bad_json" });
});

Deno.test("non-object JSON uses the ordinary empty-object validation path", async () => {
  for (const body of ["null", "[]", "true", '"text"']) {
    assertEquals(await readJsonObjectAtMost(request(body), 64), {});
  }
});

Deno.test("a declared over-limit raw text body is refused before reading", async () => {
  assertEquals(await readTextAtMost(request("x", { "content-length": "65" }), 64), null);
});

Deno.test("a false small length cannot stream raw text past the ceiling", async () => {
  assertEquals(await readTextAtMost(request("x".repeat(65), { "content-length": "4" }), 64), null);
});

Deno.test("exact-ceiling raw text keeps its bytes for signature verification", async () => {
  const body = "é".repeat(32); // 64 UTF-8 bytes, decoded as 32 text characters.
  assertEquals(new TextEncoder().encode(body).length, 64);
  assertEquals(await readTextAtMost(request(body), 64), body);
});

Deno.test("fixed-provider JSON accepts a small response and refuses over-ceiling output", async () => {
  assertEquals(await readProviderJsonAtMost(new Response('{"ok":true}')), { ok: true });
  const large = `{"pad":"${"x".repeat(SMALL_PROVIDER_RESPONSE_LIMIT)}"}`;
  assertEquals(await readProviderJsonAtMost(new Response(large)), null);
});

Deno.test("fixed-provider error text is bounded before slicing or logging", async () => {
  assertEquals(await readProviderTextAtMost(new Response("bad request")), "bad request");
  assertEquals(
    await readProviderTextAtMost(new Response("x".repeat(SMALL_PROVIDER_RESPONSE_LIMIT + 1))),
    "response_too_large",
  );
});

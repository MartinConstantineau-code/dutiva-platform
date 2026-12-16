import { assertEquals } from "jsr:@std/assert";
import { readTextAtMost } from "./httpBody.ts";

function request(body: string, headers: Record<string, string> = {}): Request {
  return new Request("https://functions.example/invest", {
    method: "POST",
    headers: { "content-type": "text/plain", ...headers },
    body,
  });
}

Deno.test("a declared over-limit invite body is refused before reading", async () => {
  assertEquals(await readTextAtMost(request("x", { "content-length": "16385" }), 16 * 1024), null);
});

Deno.test("a false small length cannot stream an invite body past the ceiling", async () => {
  assertEquals(
    await readTextAtMost(request("x".repeat(16 * 1024 + 1), { "content-length": "4" }), 16 * 1024),
    null,
  );
});

Deno.test("exact-ceiling raw text is preserved", async () => {
  const body = "é".repeat(8 * 1024); // 16 KiB as UTF-8.
  assertEquals(new TextEncoder().encode(body).length, 16 * 1024);
  assertEquals(await readTextAtMost(request(body), 16 * 1024), body);
});

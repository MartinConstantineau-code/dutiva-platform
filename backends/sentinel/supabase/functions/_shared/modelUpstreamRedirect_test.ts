import { assert, assertEquals } from "@std/assert";
import { complete } from "./modelUpstream.ts";

Deno.test("model upstream refuses a redirect before its target is contacted", async () => {
  let targetHits = 0;
  let targetAuthorization: string | null = null;
  let targetBody = "";
  const target = Deno.serve(
    { hostname: "127.0.0.1", port: 0 },
    async (req) => {
      targetHits += 1;
      targetAuthorization = req.headers.get("authorization");
      targetBody = await req.text();
      return Response.json({
        choices: [{ message: { content: "redirected" } }],
        usage: { prompt_tokens: 1, completion_tokens: 1 },
      });
    },
  );
  const targetPort = target.addr.transport === "tcp" ? target.addr.port : 0;
  const source = Deno.serve({ hostname: "127.0.0.1", port: 0 }, () =>
    new Response(null, {
      status: 302,
      headers: { location: `http://127.0.0.1:${targetPort}/chat/completions` },
    })
  );
  const sourcePort = source.addr.transport === "tcp" ? source.addr.port : 0;
  try {
    const result = await complete(
      {
        base_url: `http://127.0.0.1:${sourcePort}`,
        secret_ref: "SYNTHETIC_KEY",
      },
      "sk-synthetic-fixture",
      {
        model: "fixture",
        messages: [{ role: "user", content: "synthetic prompt" }],
      },
      2_000,
    );
    assertEquals(result.ok, false);
    assertEquals(targetHits, 0);
    assertEquals(targetAuthorization, null);
    assert(!targetBody.includes("synthetic prompt"));
  } finally {
    await source.shutdown();
    await target.shutdown();
  }
});

import { assert, assertEquals, assertRejects } from "jsr:@std/assert";
import { postChatCompletion } from "./chat.ts";

Deno.test("invest model completion refuses a redirect before its target is contacted", async () => {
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
        choices: [{ message: { content: "{\"text\":\"redirected\"}" } }],
        usage: { prompt_tokens: 1, completion_tokens: 1 },
      });
    },
  );
  const targetPort = target.addr.transport === "tcp" ? target.addr.port : 0;
  const source = Deno.serve({ hostname: "127.0.0.1", port: 0 }, () =>
    new Response(null, {
      status: 302,
      headers: { location: `http://127.0.0.1:${targetPort}/v1/chat/completions` },
    })
  );
  const sourcePort = source.addr.transport === "tcp" ? source.addr.port : 0;
  try {
    await assertRejects(() =>
      postChatCompletion({
        endpoint: `http://127.0.0.1:${sourcePort}`,
        apiKey: "sk-synthetic-fixture",
        model: "fixture",
        system: "synthetic system",
        user: "synthetic prompt",
        maxTokens: 8,
      })
    );
    assertEquals(targetHits, 0);
    assertEquals(targetAuthorization, null);
    assert(!targetBody.includes("synthetic prompt"));
  } finally {
    await source.shutdown();
    await target.shutdown();
  }
});

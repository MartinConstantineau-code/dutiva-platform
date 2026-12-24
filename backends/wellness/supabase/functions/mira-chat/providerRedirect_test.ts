import { assert, assertEquals } from "jsr:@std/assert";
import { runModel, type Provider } from "./providers.ts";

Deno.test("mira model completion refuses a redirect before its target is contacted", async () => {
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
        choices: [{ message: { content: "redirected", tool_calls: [] } }],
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
  const keyName = "MIRA_REDIRECT_TEST_KEY";
  Deno.env.set(keyName, "sk-synthetic-fixture");
  const provider: Provider = {
    id: "provider-fixture",
    kind: "openai",
    endpoint: `http://127.0.0.1:${sourcePort}`,
    model: "fixture",
    apiKeyEnv: keyName,
    secretKeyEnv: null,
    cfIdEnv: null,
    cfSecretEnv: null,
    requiresConsent: false,
    rung: 1,
  };
  const db = {
    from: () => ({ insert: () => Promise.resolve({ data: null, error: null }) }),
  };
  try {
    const result = await runModel(
      db as never,
      "user-fixture",
      "mira_chat",
      [provider],
      [{ role: "user", content: "synthetic prompt" }],
      [],
    );
    assertEquals(result, null);
    assertEquals(targetHits, 0);
    assertEquals(targetAuthorization, null);
    assert(!targetBody.includes("synthetic prompt"));
  } finally {
    Deno.env.delete(keyName);
    await source.shutdown();
    await target.shutdown();
  }
});

import { assert, assertEquals, assertRejects } from "jsr:@std/assert";
import { modelProviderBaseUrl, postChatCompletion } from "./modelUpstream.ts";

Deno.test("model provider endpoints require HTTPS outside loopback validation", () => {
  assertEquals(modelProviderBaseUrl("https://models.example/v1/"), "https://models.example/v1");
  assertEquals(modelProviderBaseUrl("http://127.0.0.1:11434/v1"), "http://127.0.0.1:11434/v1");
  for (const bad of [
    "http://models.example/v1",
    "https://user@models.example/v1",
    "https://models.example/v1?x=1",
    "https://models.example/v1#x",
    " https://models.example/v1",
    "ftp://models.example/v1",
    "not a url",
    "https:models.example/v1",
    "https:////models.example/v1",
  ]) {
    assertEquals(modelProviderBaseUrl(bad), null, bad);
  }
});

Deno.test("model upstream refuses a credentialed provider endpoint before any upstream call", async () => {
  let hits = 0;
  const server = Deno.serve({ hostname: "127.0.0.1", port: 0 }, () => {
    hits += 1;
    return Response.json({ choices: [] });
  });
  const port = server.addr.transport === "tcp" ? server.addr.port : 0;
  try {
    await assertRejects(
      () =>
        postChatCompletion(
          {
            base_url: `http://user@127.0.0.1:${port}/v1`,
            secret_ref: "SYNTHETIC_KEY",
          },
          "sk-synthetic-fixture",
          {
            model: "fixture",
            messages: [{ role: "user", content: "synthetic prompt" }],
          },
          2_000,
        ),
      Error,
      "provider_endpoint_invalid",
    );
    assertEquals(hits, 0);
  } finally {
    await server.shutdown();
  }
});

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
      return Response.json({ choices: [] });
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
    await assertRejects(() =>
      postChatCompletion(
        {
          base_url: `http://127.0.0.1:${sourcePort}/v1`,
          secret_ref: "SYNTHETIC_KEY",
        },
        "sk-synthetic-fixture",
        {
          model: "fixture",
          messages: [{ role: "user", content: "synthetic prompt" }],
        },
        2_000,
      )
    );
    assertEquals(targetHits, 0);
    assertEquals(targetAuthorization, null);
    assert(!targetBody.includes("synthetic prompt"));
  } finally {
    await source.shutdown();
    await target.shutdown();
  }
});

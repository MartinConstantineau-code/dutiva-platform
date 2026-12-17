import { assertEquals } from "@std/assert";
import { complete, MODEL_UPSTREAM_RESPONSE_LIMIT, modelProviderBaseUrl } from "./modelUpstream.ts";

const provider = { base_url: "http://127.0.0.1:9", secret_ref: null };

function completionBody(content: string): string {
  return JSON.stringify({ choices: [{ message: { content } }] });
}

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
    return new Response(completionBody("contacted"), {
      status: 200,
      headers: { "content-type": "application/json" },
    });
  });
  const port = server.addr.transport === "tcp" ? server.addr.port : 0;
  try {
    const result = await complete(
      { base_url: `http://user@127.0.0.1:${port}`, secret_ref: null },
      "synthetic-key",
      { model: "fixture", messages: [] },
      1_000,
    );
    assertEquals(result, { ok: false, error: "upstream" });
    assertEquals(hits, 0);
  } finally {
    await server.shutdown();
  }
});

function staticResponse(body: string, headers: Record<string, string> = {}): Promise<Response> {
  return Promise.resolve(
    new Response(body, {
      status: 200,
      headers: { "content-type": "application/json", ...headers },
    }),
  );
}

Deno.test("model upstream accepts a completion exactly at the response ceiling", async () => {
  const base = completionBody("");
  const padding = MODEL_UPSTREAM_RESPONSE_LIMIT - new TextEncoder().encode(base).length;
  const content = "x".repeat(padding);
  const body = completionBody(content);
  assertEquals(new TextEncoder().encode(body).length, MODEL_UPSTREAM_RESPONSE_LIMIT);

  const result = await complete(
    provider,
    null,
    { model: "fixture", messages: [] },
    1_000,
    () => staticResponse(body),
  );

  assertEquals(result, {
    ok: true,
    completion: {
      text: content,
      reasoning: "",
      promptTokens: null,
      completionTokens: null,
      totalTokens: null,
    },
  });
});

Deno.test("model upstream refuses an over-ceiling completion body", async () => {
  const body = completionBody("x".repeat(MODEL_UPSTREAM_RESPONSE_LIMIT));
  const result = await complete(
    provider,
    null,
    { model: "fixture", messages: [] },
    1_000,
    () => staticResponse(body),
  );
  assertEquals(result, { ok: false, error: "upstream" });
});

Deno.test("model upstream refuses a declared over-ceiling completion before reading", async () => {
  const body = completionBody("small");
  const result = await complete(
    provider,
    null,
    { model: "fixture", messages: [] },
    1_000,
    () => staticResponse(body, { "content-length": String(MODEL_UPSTREAM_RESPONSE_LIMIT + 1) }),
  );
  assertEquals(result, { ok: false, error: "upstream" });
});

Deno.test("model upstream cannot stream past the response ceiling", async () => {
  const encoder = new TextEncoder();
  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(encoder.encode(completionBody("")));
      controller.enqueue(encoder.encode("x".repeat(MODEL_UPSTREAM_RESPONSE_LIMIT)));
      controller.close();
    },
  });
  const result = await complete(
    provider,
    null,
    { model: "fixture", messages: [] },
    1_000,
    () => Promise.resolve(new Response(body, { status: 200 })),
  );
  assertEquals(result, { ok: false, error: "upstream" });
});

Deno.test("malformed upstream JSON remains an ordinary upstream failure", async () => {
  const result = await complete(
    provider,
    null,
    { model: "fixture", messages: [] },
    1_000,
    () => staticResponse("not json"),
  );
  assertEquals(result, { ok: false, error: "upstream" });
});

import { assertEquals } from "@std/assert";
import { complete, MODEL_UPSTREAM_RESPONSE_LIMIT } from "./modelUpstream.ts";

const provider = { base_url: "http://127.0.0.1:9", secret_ref: null };

function completionBody(content: string): string {
  return JSON.stringify({ choices: [{ message: { content } }] });
}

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

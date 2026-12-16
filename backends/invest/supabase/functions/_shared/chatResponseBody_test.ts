import { assertEquals, assertRejects } from "jsr:@std/assert";
import { INVEST_MODEL_RESPONSE_LIMIT, postChatCompletion } from "./chat.ts";
import { readJsonResponseAtMost } from "./httpBody.ts";

function completionBody(content: string): string {
  return JSON.stringify({ choices: [{ message: { content } }] });
}

async function withJsonResponse<T>(
  body: string,
  headers: Record<string, string>,
  run: (port: number) => Promise<T>,
): Promise<T> {
  const server = Deno.serve({ hostname: "127.0.0.1", port: 0 }, () =>
    new Response(body, {
      status: 200,
      headers: { "content-type": "application/json", ...headers },
    })
  );
  const port = server.addr.transport === "tcp" ? server.addr.port : 0;
  try {
    return await run(port);
  } finally {
    await server.shutdown();
  }
}

function call(port: number): Promise<{ text: string }> {
  return postChatCompletion({
    endpoint: `http://127.0.0.1:${port}`,
    model: "fixture",
    system: "synthetic system",
    user: "synthetic prompt",
    maxTokens: 8,
  });
}

Deno.test("invest model accepts a completion exactly at the response ceiling", async () => {
  const base = completionBody("");
  const padding = INVEST_MODEL_RESPONSE_LIMIT - new TextEncoder().encode(base).length;
  const content = "x".repeat(padding);
  const body = completionBody(content);
  assertEquals(new TextEncoder().encode(body).length, INVEST_MODEL_RESPONSE_LIMIT);
  const result = await withJsonResponse(body, {}, call);
  assertEquals(result.text, content);
});

Deno.test("invest model refuses an over-ceiling completion body", async () => {
  await withJsonResponse(completionBody("x".repeat(INVEST_MODEL_RESPONSE_LIMIT)), {}, async (port) => {
    const err = await assertRejects(() => call(port), Error, "model_response_too_large");
    assertEquals(err.message, "model_response_too_large");
  });
});

Deno.test("invest upstream JSON refuses a declared over-ceiling length before reading", async () => {
  const read = await readJsonResponseAtMost(
    new Response(completionBody("small"), {
      headers: { "content-length": String(INVEST_MODEL_RESPONSE_LIMIT + 1) },
    }),
    INVEST_MODEL_RESPONSE_LIMIT,
  );
  assertEquals(read, { kind: "too_large" });
});

Deno.test("malformed invest upstream JSON remains an ordinary upstream failure", async () => {
  await withJsonResponse("not json", {}, async (port) => {
    await assertRejects(() => call(port), Error, "model_response_bad_json");
  });
});

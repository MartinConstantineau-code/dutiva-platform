import { assertEquals } from "jsr:@std/assert";
import { ambientCall, JUDGE_MODEL_RESPONSE_LIMIT } from "./judge.ts";

function rows(data: unknown[]) {
  const q: any = Promise.resolve({ data, error: null });
  for (const method of ["select", "eq", "in", "order"]) q[method] = () => q;
  q.insert = () => Promise.resolve({ data: null, error: null });
  return q;
}

function db() {
  return {
    from: (table: string) =>
      rows(
        table === "portal_ai_routes"
          ? [{
            rung: 1,
            provider_id: "model-provider",
            requires_consent: false,
          }]
          : [{
            id: "model-provider",
            kind: "openai",
            endpoint: "https://model.invalid",
            model: "test-model",
            api_key_env: null,
            secret_key_env: null,
            cf_id_env: null,
            cf_secret_env: null,
          }],
      ),
  } as any;
}

async function withResponse(responseBody: string, run: () => Promise<void>) {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = (() =>
    Promise.resolve(
      new Response(responseBody, { status: 200 }),
    )) as typeof fetch;
  try {
    await run();
  } finally {
    globalThis.fetch = originalFetch;
  }
}

Deno.test("judge accepts a model response exactly at the transport ceiling", async () => {
  const content = "x".repeat(JUDGE_MODEL_RESPONSE_LIMIT - 64);
  const body = JSON.stringify({ choices: [{ message: { content } }] });
  assertEquals(
    new TextEncoder().encode(body).byteLength <= JUDGE_MODEL_RESPONSE_LIMIT,
    true,
  );
  await withResponse(body, async () => {
    const result = await ambientCall(db(), {
      temperature: 0,
      messages: [{ role: "user", content: "moderate" }],
    });
    assertEquals(result?.content, content);
  });
});

Deno.test("judge refuses a streamed model response over the transport ceiling", async () => {
  const content = "x".repeat(JUDGE_MODEL_RESPONSE_LIMIT);
  const body = JSON.stringify({ choices: [{ message: { content } }] });
  assertEquals(
    new TextEncoder().encode(body).byteLength > JUDGE_MODEL_RESPONSE_LIMIT,
    true,
  );
  await withResponse(body, async () => {
    const result = await ambientCall(db(), {
      temperature: 0,
      messages: [{ role: "user", content: "moderate" }],
    });
    assertEquals(result, null);
  });
});

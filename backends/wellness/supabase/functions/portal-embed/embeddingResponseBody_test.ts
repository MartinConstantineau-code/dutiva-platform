import { assertEquals, assertRejects } from "jsr:@std/assert";
import {
  EMBED_MODEL_RESPONSE_LIMIT,
  readEmbeddingResponse,
} from "./handler.ts";

Deno.test("embedding responses accept JSON exactly within the transport ceiling", async () => {
  const embedding = [0.1, 0.2];
  const parsed = await readEmbeddingResponse(
    new Response(JSON.stringify({ data: [{ embedding }] })),
  );
  assertEquals(
    (parsed as { data: { embedding: number[] }[] }).data[0].embedding,
    embedding,
  );
});

Deno.test("embedding responses refuse one byte over the transport ceiling", async () => {
  const padding = "x".repeat(EMBED_MODEL_RESPONSE_LIMIT);
  const body = JSON.stringify({ data: [{ embedding: [0.1], padding }] });
  const error = await assertRejects(() =>
    readEmbeddingResponse(new Response(body))
  );
  assertEquals(
    error instanceof Error ? error.message : String(error),
    "embed_response_too_large",
  );
});

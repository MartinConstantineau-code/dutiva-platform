import { assertEquals } from "jsr:@std/assert";
import { routingPrefs } from "./chat.ts";

Deno.test("routingPrefs: OpenRouter calls never reach an upstream that keeps prompts", () => {
  assertEquals(routingPrefs("https://openrouter.ai/api"), {
    provider: { data_collection: "deny" },
  });
});

Deno.test("routingPrefs: every other host gets nothing extra", () => {
  for (const e of [
    "https://api.puter.com",
    "https://judge.dutiva.ca",
    "https://evilopenrouter.ai",
    "not a url",
  ]) {
    assertEquals(routingPrefs(e), {});
  }
});

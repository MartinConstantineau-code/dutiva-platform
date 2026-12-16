import { assertEquals } from "jsr:@std/assert";
import { INVEST_LIVE_WEB_RESPONSE_LIMIT } from "../_shared/toolExec.ts";
import { fetchText } from "./handler.ts";

const byteLength = (text: string) => new TextEncoder().encode(text).length;

Deno.test("sweep RSS responses accept exactly the live-web ceiling and refuse one byte more", async () => {
  const originalFetch = globalThis.fetch;
  const exact = "x".repeat(INVEST_LIVE_WEB_RESPONSE_LIMIT);
  const over = "x".repeat(INVEST_LIVE_WEB_RESPONSE_LIMIT + 1);
  assertEquals(byteLength(exact), INVEST_LIVE_WEB_RESPONSE_LIMIT);
  try {
    globalThis.fetch = (() => Promise.resolve(new Response(exact))) as typeof fetch;
    assertEquals(await fetchText("https://news.google.com/rss/search?q=apple"), exact);
    globalThis.fetch = (() => Promise.resolve(new Response(over))) as typeof fetch;
    assertEquals(await fetchText("https://news.google.com/rss/search?q=apple"), null);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

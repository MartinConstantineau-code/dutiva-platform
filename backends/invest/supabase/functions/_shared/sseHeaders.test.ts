import { assertEquals } from "jsr:@std/assert";
import { json, SSE_HEADERS } from "./db.ts";

/* 2026-11-08: the streamed chat reply shipped without CORS headers, so the
   browser dropped every streamed turn ("reply didn't go through") while
   JSON responses — which carry them — worked. Same origin rules, both. */
Deno.test("the chat stream carries the same CORS headers as JSON responses", () => {
  const fromJson = json({}).headers;
  for (const h of [
    "access-control-allow-origin",
    "access-control-allow-methods",
    "access-control-allow-headers",
  ]) {
    assertEquals((SSE_HEADERS as Record<string, string>)[h], fromJson.get(h), h);
  }
  assertEquals(SSE_HEADERS["content-type"], "text/event-stream");
});

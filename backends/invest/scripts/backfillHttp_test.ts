import { assert, assertEquals } from "jsr:@std/assert";
import {
  BACKFILL_ERROR_BODY_LIMIT,
  BACKFILL_PAGE_RESPONSE_LIMIT,
  BACKFILL_PAGE_SIZE,
  forEachPagedBackfillRow,
  readBackfillError,
  readBackfillJson,
} from "./backfillHttp.ts";

const bytes = new TextEncoder();

function exactBody(): string {
  const skeleton = '{"pad":""}';
  return `{"pad":"${
    "x".repeat(BACKFILL_PAGE_RESPONSE_LIMIT - bytes.encode(skeleton).length)
  }"}`;
}

Deno.test("backfill json accepts an exact-ceiling page", async () => {
  const read = await readBackfillJson(
    new Response(exactBody(), { status: 200 }),
  );
  assertEquals(read.kind, "ok");
});

Deno.test("backfill json refuses a streamed over-ceiling page", async () => {
  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(
        bytes.encode("x".repeat(BACKFILL_PAGE_RESPONSE_LIMIT + 1)),
      );
      controller.close();
    },
  });
  const read = await readBackfillJson(new Response(body, { status: 200 }));
  assertEquals(read.kind, "too_large");
});

Deno.test("backfill error reading refuses a declared over-ceiling body", async () => {
  const text = await readBackfillError(
    new Response("{}", {
      status: 500,
      headers: { "content-length": String(BACKFILL_ERROR_BODY_LIMIT + 1) },
    }),
  );
  assertEquals(text, "<response body too large>");
});

Deno.test("backfill pages stream rows one page at a time in stable id order", async () => {
  const first = Array.from(
    { length: BACKFILL_PAGE_SIZE },
    (_, i) => ({ id: String(i) }),
  );
  const second = [{ id: String(BACKFILL_PAGE_SIZE) }];
  const calls: { url: string; init?: RequestInit }[] = [];
  const seen: string[] = [];
  const result = await forEachPagedBackfillRow({
    selectUrl: "https://example.test/rest/v1/invest_signals?select=id",
    headers: { apikey: "synthetic" },
    fetcher: (url, init) => {
      calls.push({ url, init });
      return Promise.resolve(
        new Response(JSON.stringify(calls.length === 1 ? first : second)),
      );
    },
    onRow: (row) => {
      seen.push(String(row.id));
      return Promise.resolve();
    },
  });
  assertEquals(result, { kind: "ok", rows: BACKFILL_PAGE_SIZE + 1 });
  assertEquals(seen.length, BACKFILL_PAGE_SIZE + 1);
  assertEquals(calls.length, 2);
  assert(calls[0].url.includes("order=id.asc"));
  assert(calls[0].url.includes(`limit=${BACKFILL_PAGE_SIZE}`));
  assert(!calls[0].url.includes("id=gt."));
  assert(calls[1].url.includes(`id=gt.${BACKFILL_PAGE_SIZE - 1}`));
  assertEquals(calls[0].init?.redirect, "error");
  assert(calls[0].init?.signal instanceof AbortSignal);
});

Deno.test("backfill paging fails closed for a non-array page", async () => {
  const result = await forEachPagedBackfillRow({
    selectUrl: "https://example.test/rest/v1/invest_signals?select=id",
    headers: {},
    fetcher: () => Promise.resolve(new Response("{}")),
    onRow: () => Promise.resolve(),
  });
  assertEquals(result, {
    kind: "error",
    detail: "select failed: bad_rows",
    rows: 0,
  });
});

Deno.test("backfill paging fails closed for a malformed row", async () => {
  const result = await forEachPagedBackfillRow({
    selectUrl: "https://example.test/rest/v1/invest_signals?select=id",
    headers: {},
    fetcher: () => Promise.resolve(new Response("[null]")),
    onRow: () => Promise.resolve(),
  });
  assertEquals(result, {
    kind: "error",
    detail: "select failed: bad_row",
    rows: 0,
  });
});

Deno.test("backfill paging accepts an empty first page", async () => {
  const result = await forEachPagedBackfillRow({
    selectUrl: "https://example.test/rest/v1/invest_signals?select=id",
    headers: {},
    fetcher: () => Promise.resolve(new Response("[]")),
    onRow: () => Promise.resolve(),
  });
  assertEquals(result, { kind: "ok", rows: 0 });
});

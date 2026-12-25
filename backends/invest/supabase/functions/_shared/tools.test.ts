import { assert, assertEquals } from "jsr:@std/assert";
import {
  gateToolCall,
  MAX_CALLS_PER_ROUND,
  parseToolCalls,
  READ_TOOLS,
  runToolRound,
  sanitizeQuery,
  toolPromptBlock,
  toolResultsBlock,
  type ToolExecutor,
} from "./tools.ts";
import { INVEST_LIVE_WEB_RESPONSE_LIMIT, readToolExecutors, readToolRegistry } from "./toolExec.ts";
import { chatSystemPrompt, FORBIDDEN_KINDS } from "./chat.ts";

const REG = readToolRegistry({ webSearch: false });

Deno.test("the gate admits a registered read tool with declared params", () => {
  const g = gateToolCall({ tool: "get_quote", args: { symbol: " aapl " } }, REG);
  assert(g.ok);
  if (g.ok) assertEquals(g.args, { symbol: "AAPL" });
});

Deno.test("the gate refuses with a reason, never throws", () => {
  const cases: [string, Record<string, unknown>, string][] = [
    ["execute_order", { symbol: "AAPL" }, "unknown_tool"],
    ["web_search", { query: "what is an ETF" }, "unknown_tool"], // no provider key
    ["get_quote", { symbol: "AAPL", account: "x" }, "undeclared_param:account"],
    ["get_quote", {}, "missing_param:symbol"],
    ["get_quote", { symbol: "AMAT,AMD,ARM" }, "bad_param:symbol"],
    ["get_quote", { symbol: 42 }, "bad_param:symbol"],
    ["search_news", { query: "$4,051" }, "bad_param:query"],
  ];
  for (const [tool, args, reason] of cases) {
    const g = gateToolCall({ tool, args }, REG);
    assert(!g.ok, tool);
    if (!g.ok) assertEquals(g.reason, reason, `${tool} ${JSON.stringify(args)}`);
  }
});

Deno.test("no forbidden kind is ever a tool", () => {
  for (const k of FORBIDDEN_KINDS) assert(!(k in READ_TOOLS));
  for (const t of Object.values(READ_TOOLS)) assertEquals(t.tier, "read");
});

Deno.test("sanitizeQuery keeps words and years, drops the holder's figures", () => {
  assertEquals(sanitizeQuery("Shopify earnings 2026"), "Shopify earnings 2026");
  assertEquals(sanitizeQuery("my 24,150 XEQT position up 8.2%"), "my XEQT position up");
  assertEquals(sanitizeQuery("worth $33350\nnow"), "worth now");
  assert(sanitizeQuery("x ".repeat(200)).length <= 100);
});

Deno.test("parseToolCalls reads a tool turn, caps and dedupes it", () => {
  const calls = parseToolCalls(
    JSON.stringify({
      tool_calls: [
        { tool: "get_quote", args: { symbol: "AAPL" } },
        { tool: "get_quote", args: { symbol: "AAPL" } },
        { tool: "get_quote", args: { symbol: "MSFT" } },
        { name: "search_news", args: { query: "Apple" } },
        { tool: "get_quote", args: { symbol: "NVDA" } },
      ],
    }),
  );
  assertEquals(calls?.length, MAX_CALLS_PER_ROUND);
  assertEquals(calls?.[2], { tool: "search_news", args: { query: "Apple" } });
  // A normal reply is not a tool turn.
  assertEquals(parseToolCalls('{"reply":{"en":"Hi.","fr":"Salut."},"sources":[]}'), null);
  assertEquals(parseToolCalls("not json"), null);
});

Deno.test("runToolRound runs allowed calls and returns refusals as outcomes", async () => {
  const executors: Record<string, ToolExecutor> = {
    get_quote: ({ symbol }) =>
      Promise.resolve({
        id: `quote:${symbol}`,
        ok: true,
        data: { price: 271.4 },
        figures: [271.4],
      }),
    search_news: () => Promise.reject(new Error("network down")),
  };
  const r = await runToolRound(
    [
      { tool: "get_quote", args: { symbol: "AAPL" } },
      { tool: "search_news", args: { query: "Apple" } },
      { tool: "fill_order", args: {} },
    ],
    REG,
    executors,
  );
  assertEquals(
    r.map((x) => [x.tool, x.ok, x.reason ?? null]),
    [
      ["get_quote", true, null],
      ["search_news", false, "fetch_failed"],
      ["fill_order", false, "unknown_tool"],
    ],
  );
});

Deno.test("toolResultsBlock stays whole JSON under its cap", () => {
  const items = Array.from({ length: 5 }, (_, i) => ({ title: `headline ${i} `.repeat(40) }));
  const block = toolResultsBlock(
    [{ id: "news:apple", tool: "search_news", ok: true, data: items }],
    1_200,
  );
  const json = JSON.parse(block.slice(block.indexOf("[")));
  assert(block.length < 1_400);
  assert(json[0].data.length >= 1 && json[0].data.length < 5);
  assertEquals(json[0].data[0].title, items[0].title);
});

Deno.test("the prompt lists only registered tools, and chat carries it", () => {
  const block = toolPromptBlock(REG);
  assert(block.includes("get_quote(") && block.includes("search_news("));
  assert(!block.includes("web_search("));
  assert(toolPromptBlock(readToolRegistry({ webSearch: true })).includes("web_search("));
  assert(chatSystemPrompt(false, block).endsWith(block));
  assertEquals(chatSystemPrompt(false, ""), chatSystemPrompt(false));
});

const byteLength = (text: string) => new TextEncoder().encode(text).length;

const rssBody = (pad: string) =>
  `<rss><channel><item><title>Apple earnings 2026 - Example News</title>` +
  `<link>https://example.com/apple</link><source>Example News</source>` +
  `<pubDate>Tue, 03 Nov 2026 12:00:00 GMT</pubDate><description>${pad}</description>` +
  `</item></channel></rss>`;

const braveBody = (pad: string) =>
  JSON.stringify({
    web: {
      results: [{
        title: "Apple earnings 2026",
        url: "https://example.com/apple",
        description: "Apple earnings 2026",
      }],
    },
    pad,
  });

Deno.test("read-tool web responses accept exactly the live-web ceiling", async () => {
  const originalFetch = globalThis.fetch;
  const rssPad = INVEST_LIVE_WEB_RESPONSE_LIMIT - byteLength(rssBody(""));
  const bravePad = INVEST_LIVE_WEB_RESPONSE_LIMIT - byteLength(braveBody(""));
  const rss = rssBody("x".repeat(rssPad));
  const brave = braveBody("x".repeat(bravePad));
  assertEquals(byteLength(rss), INVEST_LIVE_WEB_RESPONSE_LIMIT);
  assertEquals(byteLength(brave), INVEST_LIVE_WEB_RESPONSE_LIMIT);
  try {
    globalThis.fetch = ((input: Request | URL | string) => {
      const url = String(input);
      if (url.includes("news.google.com")) return Promise.resolve(new Response(rss));
      if (url.includes("api.search.brave.com")) return Promise.resolve(new Response(brave));
      return Promise.reject(new Error(`unexpected fetch ${url}`));
    }) as typeof fetch;
    const executors = readToolExecutors({ assetClassOf: () => undefined, braveKey: "key" });
    assertEquals((await executors.search_news({ query: "apple" })).ok, true);
    assertEquals((await executors.web_search({ query: "apple" })).ok, true);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

Deno.test("read-tool web responses refuse one byte over the live-web ceiling", async () => {
  const originalFetch = globalThis.fetch;
  const rssPad = INVEST_LIVE_WEB_RESPONSE_LIMIT - byteLength(rssBody("")) + 1;
  const bravePad = INVEST_LIVE_WEB_RESPONSE_LIMIT - byteLength(braveBody("")) + 1;
  const rss = rssBody("x".repeat(rssPad));
  const brave = braveBody("x".repeat(bravePad));
  try {
    globalThis.fetch = ((input: Request | URL | string) => {
      const url = String(input);
      if (url.includes("news.google.com")) return Promise.resolve(new Response(rss));
      if (url.includes("api.search.brave.com")) return Promise.resolve(new Response(brave));
      return Promise.reject(new Error(`unexpected fetch ${url}`));
    }) as typeof fetch;
    const executors = readToolExecutors({ assetClassOf: () => undefined, braveKey: "key" });
    const outcomes = await runToolRound(
      [
        { tool: "search_news", args: { query: "apple" } },
        { tool: "web_search", args: { query: "apple" } },
      ],
      readToolRegistry({ webSearch: true }),
      executors,
    );
    assertEquals(outcomes.map((o) => [o.tool, o.ok, o.reason]), [
      ["search_news", false, "fetch_failed"],
      ["web_search", false, "fetch_failed"],
    ]);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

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
import { readToolRegistry } from "./toolExec.ts";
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

import { assertEquals } from "jsr:@std/assert";
import { canonicalizeUrl as clientCanonicalizeUrl } from "../../../src/data/newsDedupe.ts";
import {
  canonicalizeUrl,
  decodeEntities,
  interleaveNewsFeeds,
  mentionsHolding,
  newsKind,
  newsQueries,
  newsThemeQueries,
  parseRssItems,
} from "./news.ts";

const RSS = `<?xml version="1.0"?><rss><channel>
<item><title>Apple unveils new MacBook lineup - Free Press</title>
<link>https://a.com/story?utm_source=rss&amp;id=1</link>
<source>Free Press</source><pubDate>Tue, 28 Oct 2025 14:00:00 GMT</pubDate>
<description>Apple showed new laptops.</description></item>
<item><title>AAPL260117C00150000 chain - Options Board</title>
<link>https://b.com/junk</link><source>Options Board</source>
<pubDate>Tue, 28 Oct 2025 14:00:00 GMT</pubDate></item>
<item><title>Markets steady ahead of Bank of Canada - Wire</title>
<link>https://c.com/macro</link><source>Wire</source>
<pubDate>Tue, 28 Oct 2025 15:00:00 GMT</pubDate></item>
<item><title>Form 4 Acme Corp For: 30 October By Free Press - Free Press</title>
<link>https://d.com/filing</link><source>Free Press</source>
<pubDate>Tue, 28 Oct 2025 16:00:00 GMT</pubDate></item>
</channel></rss>`;

Deno.test("parseRssItems strips the source suffix and junk rows", () => {
  const items = parseRssItems(RSS, { symbol: "AAPL" });
  assertEquals(items.length, 3);
  assertEquals(items[0].title, "Apple unveils new MacBook lineup");
  assertEquals(items[0].source, "Free Press");
  // canonicalized before the (symbol, url) upsert — tracking params gone
  assertEquals(items[0].url, "https://a.com/story?id=1");
  // ' By <source>' boilerplate is the same redundancy, stripped too
  assertEquals(items[2].title, "Form 4 Acme Corp For: 30 October");
});

Deno.test("parseRssItems tags the symbol only when the story names it", () => {
  const items = parseRssItems(RSS, { symbol: "AAPL", name: "Apple" });
  assertEquals(items[0].symbol, "AAPL");
  // the macro story never names Apple — the tag doesn't lie
  assertEquals(items[1].symbol, "");
  // a ticker the story never writes out doesn't tag either
  const bare = parseRssItems(RSS, { symbol: "AAPL" });
  assertEquals(bare[0].symbol, "");
});

Deno.test("parseRssItems linked mode emits per-symbol rows with theme provenance", () => {
  const items = parseRssItems(RSS, {
    symbol: "",
    linked: ["AMD", "ARM"],
    viaTheme: "chip supply",
  });
  assertEquals(items.length, 6);
  assertEquals(items[0].symbol, "AMD");
  assertEquals(items[0].via_theme, "chip supply");
  assertEquals(items[1].symbol, "ARM");
});

Deno.test("parseRssItems tags when the publisher IS the holding", () => {
  // Production case: an IR feed's 'Press Release & Webcast' never writes
  // the company in title or deck — 'Microsoft' as the source is the tag.
  const rss = `<?xml version="1.0"?><rss><channel>
<item><title>Press Release &amp; Webcast</title>
<link>https://ir.example.com/1</link><source>Microsoft</source>
<pubDate>Tue, 28 Oct 2025 14:00:00 GMT</pubDate>
<description>Quarterly update.</description></item>
<item><title>Markets steady on rates</title>
<link>https://ir.example.com/2</link><source>Reuters</source>
<pubDate>Tue, 28 Oct 2025 15:00:00 GMT</pubDate>
<description>Macro wrap.</description></item>
</channel></rss>`;
  const items = parseRssItems(rss, { symbol: "MSFT", name: "Microsoft Corporation" });
  assertEquals(items[0].symbol, "MSFT");
  // 'Reuters' is a wire publisher — 'Microsoft' isn't inside it.
  assertEquals(items[1].symbol, "");
});

Deno.test("mentionsHolding matches symbol or query name, with word bounds", () => {
  assertEquals(mentionsHolding("Solana rallies", { symbol: "SOL", name: "Solana" }), true);
  assertEquals(mentionsHolding("Consolidated results", { symbol: "SOL" }), false);
  assertEquals(mentionsHolding("SHOP drops", { symbol: "SHOP.TO" }), true);
});

Deno.test("mentionsHolding catches the short brand, never a generic token", () => {
  // 'Sandisk' is the name's first token — the full phrase never appears.
  assertEquals(
    mentionsHolding("Earnings call transcript: Sandisk beats estimates", {
      symbol: "SNDK",
      name: "SanDisk Corporation",
    }),
    true,
  );
  // 'Advanced' is generic — a macro headline isn't an AMD story.
  assertEquals(
    mentionsHolding("Advanced economies slow as rates bite", {
      symbol: "AMD",
      name: "Advanced Micro Devices",
    }),
    false,
  );
  // The registry suffix isn't part of the written name.
  assertEquals(
    mentionsHolding("Form 4 Advanced Micro Devices For: 30 October", {
      symbol: "AMD",
      name: "Advanced Micro Devices, Inc.",
    }),
    true,
  );
});

Deno.test("newsKind classifies what the headline IS", () => {
  assertEquals(newsKind("Acme raises guidance"), "event");
  assertEquals(newsKind("Analyst upgrades Acme"), "view");
  assertEquals(newsKind("Acme shares plunge 12%"), "move");
  assertEquals(newsKind("Fidelity raises stake in Acme"), "filing");
  assertEquals(newsKind("Form 4 Acme Corp For: 30 October By Investing.com"), "filing");
  assertEquals(newsKind("Form 424B5 Acme Corp For: 29 October"), "filing");
  assertEquals(newsKind("3 Canadian Energy Stocks With Net Margins Over 12%"), "view");
  assertEquals(newsKind("5 Quantum Computing Stocks Investors Should Be Watching in 2027"), "view");
  assertEquals(newsKind("Apple Stock Heads Toward All-Time High: What's Going On?"), "move");
  assertEquals(newsKind("Press Release & Webcast"), "event");
  assertEquals(
    newsKind("Acme vs. Widget Co: Comparing Revenue Growth Trends Between These Companies"),
    "view",
  );
  assertEquals(newsKind("Advanced Micro Devices, Inc. (AMD.F) Seasonal returns chart"), "view");
  assertEquals(newsKind("The week ahead for markets"), "news");
});

Deno.test("newsQueries general feed first, held symbols lead, deduped", () => {
  const qs = newsQueries([
    { symbol: "SHOP.TO", assetClass: "equity" },
    { symbol: "XEQT.TO", assetClass: "etf", held: true },
    { symbol: "XEQT.TO", assetClass: "etf" },
  ]);
  assertEquals(qs[0].symbol, "");
  assertEquals(qs[1].symbol, "XEQT.TO");
  assertEquals(qs.length, 3);
});

Deno.test("newsThemeQueries merges identical titles and caps symbols", () => {
  const qs = newsThemeQueries([
    { query: "US-China trade restrictions", symbols: ["amd", "amat"] },
    { query: "us-china trade restrictions", symbols: ["ARM"] },
    { query: "", symbols: ["X"] },
  ]);
  assertEquals(qs.length, 1);
  assertEquals(qs[0].symbols.sort(), ["AMD", "AMAT", "ARM"].sort());
});

Deno.test("interleaveNewsFeeds round-robins so no feed starves", () => {
  const out = interleaveNewsFeeds<number | string>([[1, 2, 3], ["a"], ["x", "y"]]);
  assertEquals(out, [1, "a", "x", 2, "y", 3]);
});

Deno.test("canonicalizeUrl strips tracking params and sorts", () => {
  assertEquals(
    canonicalizeUrl("HTTPS://WWW.A.com/p/?b=2&utm_source=x&a=1#f"),
    "https://a.com/p/?a=1&b=2",
  );
});

Deno.test("canonicalizeUrl is the client's — same output for every case", () => {
  const cases = [
    "HTTPS://WWW.A.com/p/?b=2&utm_source=x&a=1#f",
    "http://a.com/x",
    "https://a.com:8443/x",
    "https://a.com:443/x",
    "http://a.com:8080/",
    "https://a.com/",
    "  not a url ",
  ];
  for (const c of cases) assertEquals(canonicalizeUrl(c), clientCanonicalizeUrl(c));
  assertEquals(canonicalizeUrl("https://a.com:8443/x"), "https://a.com:8443/x");
});

Deno.test("decodeEntities decodes once, numeric entities included", () => {
  assertEquals(decodeEntities("&amp;lt;b&amp;gt;"), "&lt;b&gt;");
  assertEquals(
    decodeEntities("Moody&#39;s &#x27;cut&#x27; &quot;A&quot; &amp; B"),
    `Moody's 'cut' "A" & B`,
  );
  assertEquals(decodeEntities("&bogus; &#0;"), "&bogus; &#0;");
  const rss = `<rss><channel><item><title>S&amp;P&#8217;s &amp;amp; rally - Wire</title>
<link>https://a.com/1</link><source>Wire</source></item></channel></rss>`;
  assertEquals(parseRssItems(rss, { symbol: "" })[0].title, "S&P’s &amp; rally");
});

Deno.test("mentionsHolding matches tickers case-sensitively, names not", () => {
  assertEquals(mentionsHolding("Is it time to buy?", { symbol: "IT" }), false);
  assertEquals(mentionsHolding("Gartner (IT) beats", { symbol: "IT" }), true);
  assertEquals(mentionsHolding("Prices on the rise", { symbol: "ON" }), false);
  assertEquals(mentionsHolding("APPLE rallies", { symbol: "AAPL", name: "Apple" }), true);
});

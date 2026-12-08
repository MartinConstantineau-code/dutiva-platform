/* _shared/news — headline ingest for the shared invest_market_news table:
   Google News RSS fetch/parse, junk filtering, and the deterministic kind
   classifier. Keep JUNK_HEADLINE and the KIND_* regexes in sync with
   src/data/newsDedupe.ts; canonicalizeUrl is imported from there. */
import { canonicalizeUrl } from "../../../src/data/newsDedupe.ts";

export const JUNK_HEADLINE =
  /\bprediction markets?\b|\btokenized stock\b|\bto usd live\b|live price,? marketcap|^current price of\b|\bstock price,?\s*news,?\s*quote\b|\bstock forecasts?\s*$|\binteractive stock chart\b|\bseasonal returns? chart\b|\byahoo!?\s*finance\s+(?:canada|uk|u\.k\.|australia|india|singapore|malaysia|new zealand|hong kong)\s*$|[–—-]\s*yahoo!?\s*finance\s*$|\b[A-Z]{1,6}\d{6}[CP]\d{8}\b|\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\w*\.?\s+\d{4}\s+[\d.]+\s+(?:call|put)\b|\bdepository receipts?\b|[–—]\s*[A-Z]{2,10}:[A-Z0-9]{1,15}\s*$|\bfirst investing account\b|\binvesting for beginners\b|\bbeginner'?s guide to investing\b|\bhow to start investing\b|\bour ai is (?:still )?(?:holding|buying|picking|backing)\b|\bstocks? our ai\b/i;

const KIND_VIEW =
  /\banalyst|price target|rating|upgrad|downgrad|initiat|reiterat|maintain(?:s|ed|ing)?\b|overweight|underweight|outperform|underperform|\b(?:buy|sell|hold) rating|price prediction|stock prediction|price forecast|\bforecasts?\s*[:–—]|within reach|should you (?:buy|sell)|stocks? to (?:buy|watch)|top \d+ stocks?|best\b.{0,25}\bstocks?|is\b.{0,25}\ba (?:buy|sell)\b|\b\d+\s+[^.,:!?]{1,30}?\bstocks?\b|\bbeginners?\b|\bbasics\b|\bexplained\b|what to (?:look|watch) for|comparing\b[^.]{0,45}\b(?:growth|trends?|revenues?|earnings|valuations?)|\bseasonal returns?\b/i;

const KIND_FILING =
  /\b(?:raises?|boosts?|lifts?|increases?|lowers?|cuts?|trims?|reduces?|decreases?|discloses?|initiates?|opens?|closes?|exits?|grows?|expands?|takes?)\s+(?:\S+\s){0,4}(?:stake|holdings?|positions?)\b|\b(?:buys?|sells?|purchases?|acquires?|raises?|boosts?|lowers?|cuts?|trims?|reduces?|increases?|initiates?|discloses?|exits?|closes?|opens?)\s+(?:\S+\s){0,3}shares?\s+(?:of|in)\b|\b(?:stake|holdings?|positions?)\b[^.]{0,25}\b(?:raised|boosted|increased|lowered|cut|trimmed|reduced|sold|bought|acquired|purchased|disclosed|initiated|opened|closed|exited)\b|\bforms?\s*\d+[a-z0-9-]*\b|\bsc\s*13[dg]\b/i;

const KIND_EVENT =
  /\bearnings|guidance|merger|acqui|takeover|buyout|\bipo\b|bankrupt|lawsuit|\bsues\b|\bsued\b|settlement|\bsec\b|\bfda\b|approv|recall|layoff|appoint|resign|\bce[foost]\b|launch|unveil|announce|contract|partnership|dividend|buyback|stock split|spin-?off|delist|halt(?:ed|s|suspension)?\b|sanction|export (?:controls?|ban|rules)|antitrust|investigat|verdict|fined|plead|press release|webcast/i;

const KIND_MOVE =
  /\bfell|falls|drops?|dropped|sinks?|sank|rises?|rose|jumps?|jumped|soars?|soared|plunges?|plunged|slides?|slid|slumps?|slumped|gains?|climbs?|climbed|rall(?:y|ies|ied)|surges?|surged|tumbles?|tumbled|rebounds?|rebounded|mov(?:es?|ed|ing)\b[^.]{0,15}(?:up|down|higher|lower)|(?:up|down)(?: by)? \d+(?:\.\d+)?%|moving (?:today|now)|(?:are|is|was|were) (?:up|down) \d|hits? (?:a )?(?:new )?(?:record|high|low|all-time)|sells? off|selloff|sell-off|trades? (?:up|down|lower|higher)|(?:nears?|approach(?:es)?|heads? toward)\s+(?:a\s+|an\s+|the\s+)?(?:new\s+)?(?:record|high|low|all-time)/i;

export type NewsKind = "event" | "news" | "view" | "move" | "filing";

/* What the headline IS, not whether it matters — filing/view run first:
   filing churn borrows analyst verbs, analyst churn borrows event verbs. */
export function newsKind(title: string): NewsKind {
  if (KIND_FILING.test(title)) return "filing";
  if (KIND_VIEW.test(title)) return "view";
  if (KIND_EVENT.test(title)) return "event";
  if (KIND_MOVE.test(title)) return "move";
  return "news";
}

/* ── URL dedupe — canonical before the (symbol, url) upsert ───────────── */

/* One implementation for ingest and display — two copies drifted (the
   server dropped every port and the client kept non-default ones). */
export { canonicalizeUrl };

/* ── RSS parsing ──────────────────────────────────────────────────────── */

/** CA-edition Google News RSS for a query — free, unofficial, rate-limited. */
export function googleNewsUrl(query: string): string {
  return `https://news.google.com/rss/search?q=${encodeURIComponent(query)}&hl=en-CA&gl=CA&ceid=CA:en`;
}

function xmlText(block: string, tag: string): string {
  const m = block.match(new RegExp(`<${tag}[^>]*>([\\s\\S]*?)</${tag}>`));
  if (!m) return "";
  const raw = m[1];
  const cdata = raw.match(/^<!\[CDATA\[([\s\S]*?)\]\]>$/);
  const text = cdata ? cdata[1] : raw;
  return decodeEntities(text.replace(/<[^>]+>/g, "")).trim();
}

const NAMED_ENTITIES: Record<string, string> = {
  amp: "&",
  lt: "<",
  gt: ">",
  quot: '"',
  apos: "'",
  nbsp: " ",
};

/** One pass, so "&amp;lt;" decodes once to "&lt;" — never on to "<". */
export function decodeEntities(text: string): string {
  return text.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (whole, body: string) => {
    if (body[0] === "#") {
      const hex = body[1] === "x" || body[1] === "X";
      const code = hex ? Number.parseInt(body.slice(2), 16) : Number.parseInt(body.slice(1), 10);
      return Number.isFinite(code) && code > 0 && code <= 0x10ffff
        ? String.fromCodePoint(code)
        : whole;
    }
    return NAMED_ENTITIES[body.toLowerCase()] ?? whole;
  });
}

/* First tokens that can't stand alone — 'Advanced Micro Devices' can't
   tag every 'advanced economies' headline. The short brand is the name
   token worth matching ('SanDisk Corporation' → 'sandisk'). */
const NAME_GENERIC = new Set([
  "bank",
  "banks",
  "royal",
  "national",
  "first",
  "united",
  "american",
  "canadian",
  "british",
  "general",
  "new",
  "north",
  "south",
  "east",
  "west",
  "central",
  "global",
  "international",
  "world",
  "group",
  "capital",
  "advanced",
  "modern",
  "digital",
  "great",
  "grand",
  "major",
  "premier",
  "superior",
  "imperial",
  "pacific",
  "atlantic",
  "northern",
  "southern",
  "western",
  "eastern",
  "one",
  "two",
  "three",
  "five",
  "seven",
]);

/* Trailing legal/corporate suffixes are part of the registry name, not
   the way headlines write it — 'Advanced Micro Devices, Inc.' must still
   match a title that says only 'Advanced Micro Devices'. */
const NAME_SUFFIX =
  /[,\s]+(?:inc|corp|corporation|ltd|llc|lp|plc|s\.?a\.?|n\.?v\.?|ag|se|co|company|holdings|group|class\s+[a-z]|cl\.?\s*[a-z])\.?$/i;

const coreName = (name: string) => name.trim().replace(NAME_SUFFIX, "").trim();

/** The title or deck mentions the tracked asset — by symbol, by the name
    the query ran under, or by the name's distinctive first token
    ('Sandisk beats' never writes 'SanDisk Corporation'). A story Google
    returned for a query but that never names the asset keeps its row but
    drops the symbol tag rather than claim a relation that isn't there.
    Tickers match case-sensitively as whole words — "IT" and "ON" are
    tickers, "it" and "on" are English; names stay case-insensitive. */
export function mentionsHolding(text: string, meta: { symbol: string; name?: string }): boolean {
  const name = coreName(meta.name ?? "") || (meta.name ?? "");
  const ticker = meta.symbol.trim().replace(/\.(TO|V|US)$/, "");
  const names = [name.trim()].filter((t) => t.length >= 2);
  const first = name.split(/[\s,]+/)[0] ?? "";
  if (first.length >= 4 && !NAME_GENERIC.has(first.toLowerCase())) names.push(first);
  const word = (t: string, flags: string) =>
    new RegExp(`\\b${t.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\b`, flags);
  if (ticker.length >= 2 && word(ticker, "").test(text)) return true;
  return names.some((t) => word(t, "i").test(text));
}

export interface NewsRow {
  symbol: string;
  title: string;
  url: string;
  source: string;
  published_at: string | null;
  via_theme: string | null;
  kind: NewsKind;
}

/**
 * RSS `<item>` blocks → headline rows. Google News titles carry the source
 * as a " - Source" suffix; the `<source>` element carries it properly, so
 * prefer that and strip the suffix. Missing/malformed fields drop the item.
 * `linked` mode tags rows to declared symbols without the text-match check
 * (a thematic headline rarely names the holding); `viaTheme` records the
 * provenance on every emitted row.
 */
export function parseRssItems(
  xml: string,
  meta: {
    symbol: string;
    name?: string;
    linked?: string[];
    viaTheme?: string;
  },
  maxItems = 12,
): NewsRow[] {
  const items: NewsRow[] = [];
  for (const m of xml.matchAll(/<item>([\s\S]*?)<\/item>/g)) {
    const block = m[1];
    let title = xmlText(block, "title");
    const source = xmlText(block, "source");
    const suffix = ` - ${source}`;
    if (source && title.endsWith(suffix)) title = title.slice(0, -suffix.length);
    /* Boilerplate embeds the publisher too — 'Form 4 X For: 30 Oct By
       Investing.com' beside an 'Investing.com Canada' source. Strip a
       trailing ' By <pub>' only when it IS the source — never a 'Led by
       CEO' phrase. Twin rule of src's cleanTitle. */
    const by = title.match(/\s+by\s+([A-Za-z0-9.&' -]{1,40})$/i);
    if (by?.index !== undefined && source) {
      const pub = by[1].toLowerCase().replace(/[^a-z0-9]+/g, "");
      const src = source.toLowerCase().replace(/[^a-z0-9]+/g, "");
      if (pub.length >= 3 && src.startsWith(pub)) title = title.slice(0, by.index).trimEnd();
    }
    const url = xmlText(block, "link");
    if (!title || !url || JUNK_HEADLINE.test(title)) continue;
    const summary = xmlText(block, "description").slice(0, 240);
    const pub = xmlText(block, "pubDate");
    const pubMs = pub ? Date.parse(pub) : NaN;
    const base = {
      title: title.slice(0, 300),
      url: canonicalizeUrl(url.slice(0, 500)),
      source: source.slice(0, 120),
      published_at: Number.isFinite(pubMs) ? new Date(pubMs).toISOString() : null,
      via_theme: meta.viaTheme ?? null,
      kind: newsKind(title),
    };
    if (meta.linked && meta.linked.length > 0) {
      for (const sym of meta.linked) {
        items.push({ symbol: sym, ...base });
        if (items.length >= maxItems) break;
      }
    } else {
      /* The publisher can BE the holding — an IR feed's 'Press Release &
         Webcast' never writes the name in title or deck, but 'Microsoft'
         as the source is the mention. 'Thomson Reuters' still misses a
         bare 'Reuters' source — the name must match whole. */
      const symbol =
        meta.symbol && mentionsHolding(`${title} ${summary} ${source}`, meta) ? meta.symbol : "";
      items.push({ symbol, ...base });
    }
    if (items.length >= maxItems) break;
  }
  return items;
}

/* ── Query planning ───────────────────────────────────────────────────── */

export interface NewsTarget {
  symbol: string;
  assetClass: string;
  name?: string;
  held?: boolean;
}

/** One general market feed plus one feed per distinct symbol (asset-class
    hint keeps "SHOP" from returning dress shops). Held positions lead —
    under the cap a symbol you own never loses its feed to a watch name. */
export function newsQueries(
  targets: NewsTarget[],
  maxSymbolFeeds = 12,
): { query: string; symbol: string; assetClass: string; name?: string }[] {
  const queries: { query: string; symbol: string; assetClass: string; name?: string }[] = [
    { query: "stock market Canada", symbol: "", assetClass: "" },
  ];
  const seen = new Set<string>();
  const ordered = [...targets].sort((a, b) => Number(b.held ?? false) - Number(a.held ?? false));
  for (const t of ordered) {
    const sym = t.symbol.trim().toUpperCase();
    if (!sym || seen.has(sym)) continue;
    seen.add(sym);
    const hint = t.assetClass === "crypto" ? "crypto" : "stock";
    const name = t.name && t.name.trim() ? t.name.trim() : undefined;
    const term = name ?? sym.replace(/\.(TO|V|US)$/, "");
    queries.push({ query: `${term} ${hint}`, symbol: sym, assetClass: t.assetClass, name });
    if (queries.length > maxSymbolFeeds) break;
  }
  return queries;
}

/** One headline feed per distinct scan item — the item's own note (or its
    theme when no note exists) is the query; declared symbols get the
    linkage claim rather than a text match. */
export function newsThemeQueries(
  items: { query: string; symbols: string[] }[],
  maxThemeFeeds = 8,
): { query: string; symbols: string[] }[] {
  const byTitle = new Map<string, { query: string; symbols: Set<string> }>();
  for (const it of items) {
    const query = it.query.trim().slice(0, 120);
    if (!query) continue;
    const entry = byTitle.get(query.toLowerCase()) ?? { query, symbols: new Set<string>() };
    for (const s of it.symbols) {
      const sym = s.trim().toUpperCase();
      if (sym) entry.symbols.add(sym);
    }
    byTitle.set(query.toLowerCase(), entry);
  }
  const out: { query: string; symbols: string[] }[] = [];
  for (const e of byTitle.values()) {
    out.push({ query: e.query, symbols: [...e.symbols].slice(0, 8) });
    if (out.length >= maxThemeFeeds) break;
  }
  return out;
}

/* Feeds share one run budget — round-robin so the first feed can't drain
   it and starve the rest, every run, in the same order. */
export function interleaveNewsFeeds<T>(feeds: T[][]): T[] {
  const out: T[] = [];
  const longest = Math.max(0, ...feeds.map((f) => f.length));
  for (let i = 0; i < longest; i++) {
    for (const f of feeds) {
      const item = f[i];
      if (item !== undefined) out.push(item);
    }
  }
  return out;
}

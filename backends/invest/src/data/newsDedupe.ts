/**
 * newsDedupe — canonicalizes URLs ahead of the (symbol, url) upsert so the
 * same story can't double-file (tracking params, syndicated reposts),
 * plus the display-side module: same-event clustering, kind classification,
 * source normalization, and the paywall list.
 */

import type { NewsKind } from "./types.ts";

const TRACKING_PARAMS = new Set([
  "utm_source",
  "utm_medium",
  "utm_campaign",
  "utm_term",
  "utm_content",
  "utm_id",
  "fbclid",
  "gclid",
  "ocid",
  "ref",
  "ref_src",
  "mc_cid",
  "mc_eid",
  "igshid",
]);

export function canonicalizeUrl(raw: string): string {
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    return raw.trim();
  }
  if (url.protocol === "http:") url.protocol = "https:";
  url.hostname = url.hostname.toLowerCase().replace(/^www\./, "");
  // Snapshot the keys before mutating — deleting during live iteration skips.
  for (const key of Array.from(url.searchParams.keys())) {
    if (TRACKING_PARAMS.has(key.toLowerCase())) url.searchParams.delete(key);
  }
  url.searchParams.sort();
  url.hash = "";
  // strip the default port and trailing slash on bare paths — a non-default
  // port distinguishes URLs and must survive
  if (url.port === "443" || (url.protocol === "http:" && url.port === "80")) url.port = "";
  let out = url.toString();
  if (url.pathname === "/" && !url.search) out = out.replace(/\/$/, "");
  return out;
}

/** Dedupe key for a headline row — canonical URL, never the title. */
export function newsDedupeKey(symbol: string, url: string): string {
  return `${symbol.toUpperCase()}:${canonicalizeUrl(url)}`;
}

export interface NewsLike {
  symbol: string;
  url: string;
}

/** Filter a batch to unique (symbol, canonical-url) pairs, first wins. */
export function dedupeNews<T extends NewsLike>(items: T[]): T[] {
  const seen = new Set<string>();
  return items.filter((i) => {
    const key = newsDedupeKey(i.symbol, i.url);
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

/* ── Display-side headline handling ─────────────────────────────────────
   Ported from the hr portal (src/features/invest/data/newsDedupe.ts).
   Exact-title equality can't see that two outlets rewrote the same wire —
   rows cluster on content-token overlap within the publish-day. Keep
   JUNK_HEADLINE in sync with supabase/functions/_shared/news.ts. */

export const JUNK_HEADLINE =
  /\bprediction markets?\b|\btokenized stock\b|\bto usd live\b|live price,? marketcap|^current price of\b|\bstock price,?\s*news,?\s*quote\b|\bstock forecasts?\s*$|\binteractive stock chart\b|\bseasonal returns? chart\b|\byahoo!?\s*finance\s+(?:canada|uk|u\.k\.|australia|india|singapore|malaysia|new zealand|hong kong)\s*$|[–—-]\s*yahoo!?\s*finance\s*$|\b[A-Z]{1,6}\d{6}[CP]\d{8}\b|\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\w*\.?\s+\d{4}\s+[\d.]+\s+(?:call|put)\b|\bdepository receipts?\b|[–—]\s*[A-Z]{2,10}:[A-Z0-9]{1,15}\s*$|\bfirst investing account\b|\binvesting for beginners\b|\bbeginner'?s guide to investing\b|\bhow to start investing\b|\bour ai is (?:still )?(?:holding|buying|picking|backing)\b|\bstocks? our ai\b/i;

/* Headline boilerplate — these words inflate overlap between unrelated
   stories, so they don't count toward 'same event'. */
const STOP = new Set([
  "a",
  "an",
  "the",
  "and",
  "or",
  "of",
  "on",
  "in",
  "to",
  "is",
  "it",
  "at",
  "as",
  "by",
  "be",
  "do",
  "so",
  "if",
  "up",
  "out",
  "off",
  "per",
  "via",
  "vs",
  "for",
  "with",
  "from",
  "this",
  "that",
  "says",
  "after",
  "over",
  "amid",
  "into",
  "what",
  "why",
  "how",
  "than",
  "then",
  "more",
  "most",
  "should",
  "could",
  "would",
  "about",
  "here",
  "you",
  "your",
  "now",
  "new",
  "its",
  "are",
  "was",
  "were",
  "has",
  "have",
  "had",
  "not",
  "but",
  "all",
  "can",
  "will",
  "just",
  "may",
  "say",
  "saw",
  "got",
  "gets",
  "stock",
  "stocks",
  "share",
  "shares",
  "investor",
  "investors",
  "today",
  "market",
  "markets",
  "inc",
  "plc",
  "corp",
  "ltd",
  "nasdaq",
  "nyse",
]);

function fingerprint(title: string): Set<string> {
  const out = new Set<string>();
  for (const tok of title
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .split(/\s+/)) {
    /* Pure numbers reword differently across outlets ('6%' vs '6.0%')
       and only dilute the overlap. */
    if (tok.length >= 2 && !STOP.has(tok) && !/^\d+$/.test(tok)) out.add(tok);
  }
  return out;
}

function jaccard(a: Set<string>, b: Set<string>): number {
  let inter = 0;
  for (const tok of a) if (b.has(tok)) inter++;
  return inter / (a.size + b.size - inter);
}

function intersects(a: Set<string>, b: Set<string>): number {
  let n = 0;
  for (const tok of a) if (b.has(tok)) n++;
  return n;
}

/* ── Headline kind — signal vs churn ────────────────────────────────── */

/* What the headline IS, not whether it matters. Precedence is deliberate:
   filing churn borrows analyst verbs, analyst churn borrows event verbs,
   so 'filing' then 'view' run first. 'event' wins over 'move' — 'Stock
   Jumps on FDA Approval' reports an approval. */
const KIND_VIEW =
  /\banalyst|price target|rating|upgrad|downgrad|initiat|reiterat|maintain(?:s|ed|ing)?\b|overweight|underweight|outperform|underperform|\b(?:buy|sell|hold) rating|price prediction|stock prediction|price forecast|\bforecasts?\s*[:–—]|within reach|should you (?:buy|sell)|stocks? to (?:buy|watch)|top \d+ stocks?|best\b.{0,25}\bstocks?|is\b.{0,25}\ba (?:buy|sell)\b|\b\d+\s+[^.,:!?]{1,30}?\bstocks?\b|\bbeginners?\b|\bbasics\b|\bexplained\b|what to (?:look|watch) for|comparing\b[^.]{0,45}\b(?:growth|trends?|revenues?|earnings|valuations?)|\bseasonal returns?\b/i;

const KIND_FILING =
  /\b(?:raises?|boosts?|lifts?|increases?|lowers?|cuts?|trims?|reduces?|decreases?|discloses?|initiates?|opens?|closes?|exits?|grows?|expands?|takes?)\s+(?:\S+\s){0,4}(?:stake|holdings?|positions?)\b|\b(?:buys?|sells?|purchases?|acquires?|raises?|boosts?|lowers?|cuts?|trims?|reduces?|increases?|initiates?|discloses?|exits?|closes?|opens?)\s+(?:\S+\s){0,3}shares?\s+(?:of|in)\b|\b(?:stake|holdings?|positions?)\b[^.]{0,25}\b(?:raised|boosted|increased|lowered|cut|trimmed|reduced|sold|bought|acquired|purchased|disclosed|initiated|opened|closed|exited)\b|\bforms?\s*\d+[a-z0-9-]*\b|\bsc\s*13[dg]\b/i;

const KIND_EVENT =
  /\bearnings|guidance|merger|acqui|takeover|buyout|\bipo\b|bankrupt|lawsuit|\bsues\b|\bsued\b|settlement|\bsec\b|\bfda\b|approv|recall|layoff|appoint|resign|\bce[foost]\b|launch|unveil|announce|contract|partnership|dividend|buyback|stock split|spin-?off|delist|halt(?:ed|s|suspension)?\b|sanction|export (?:controls?|ban|rules)|antitrust|investigat|verdict|fined|plead|press release|webcast/i;

const KIND_MOVE =
  /\bfell|falls|drops?|dropped|sinks?|sank|rises?|rose|jumps?|jumped|soars?|soared|plunges?|plunged|slides?|slid|slumps?|slumped|gains?|climbs?|climbed|rall(?:y|ies|ied)|surges?|surged|tumbles?|tumbled|rebounds?|rebounded|mov(?:es?|ed|ing)\b[^.]{0,15}(?:up|down|higher|lower)|(?:up|down)(?: by)? \d+(?:\.\d+)?%|moving (?:today|now)|(?:are|is|was|were) (?:up|down) \d|hits? (?:a )?(?:new )?(?:record|high|low|all-time)|sells? off|selloff|sell-off|trades? (?:up|down|lower|higher)|(?:nears?|approach(?:es)?|heads? toward)\s+(?:a\s+|an\s+|the\s+)?(?:new\s+)?(?:record|high|low|all-time)/i;

/** Title heuristic — also the ingest-side classifier; the sync stores its
    verdict and rows it missed fall back to this at render. */
export function newsKind(title: string): NewsKind {
  if (KIND_FILING.test(title)) return "filing";
  if (KIND_VIEW.test(title)) return "view";
  if (KIND_EVENT.test(title)) return "event";
  if (KIND_MOVE.test(title)) return "move";
  return "news";
}

/* Stored 'news' is the weakest verdict — the classifier that wrote it may
   predate patterns added since; re-run the live heuristic. Stronger stored
   kinds (event/view/move/filing) stand. The badge, the sort, and the
   digest input all resolve through this one path. */
export function effectiveKind(n: { kind?: NewsKind | null; title: string }): NewsKind {
  return n.kind && n.kind !== "news" ? n.kind : newsKind(n.title);
}

/* Template-generated mover recaps — 'Moved Down by 3.05% on Oct 29: Facts
   Behind the Movement', 'Why X Stock Is Sinking Today' — machine-written
   churn that adds nothing beyond the mark the book already computes. Not
   junk (it may be the only coverage of a real move), so it keeps its row
   and badge — but sorts below everything, filing included. Display-side
   only: the stored kind stays honest. */
const CHURN_HEADLINE =
  /\bfacts behind the (?:move|movement)\b|\bmoved? (?:up|down|higher|lower) by [\d.]+%|\b(?:stock|shares) (?:is|are) (?:sinking|jumping|falling|tumbling|soaring|plunging|rising|sliding) today\b/i;

export function isChurnHeadline(title: string): boolean {
  return CHURN_HEADLINE.test(title);
}

/* A story mostly about the price: a dollar level, a breakout, a % move,
   a 52-week or record high — beside the template churn above. The
   check-up drawer folds these under "Price moves" (D18). */
const PRICE_HEADLINE =
  /\$\s?\d|\bbreak(?:out|s out)\b|\b(?:all-time|record|52-week) (?:high|low)\b|\b(?:stock|shares) (?:rises?|falls?|jumps?|drops?|slides?|surges?|climbs?|soars?|sinks?|rall(?:y|ies)|tumbles?|plunges?)\b|\b(?:up|down|gains?|falls?|drops?|rises?) [\d.]+%|\b[\d.]+% (?:gain|drop|rise|fall|jump|slide)\b/i;

export function isPriceHeadline(title: string): boolean {
  return isChurnHeadline(title) || PRICE_HEADLINE.test(title);
}

/* The display pipeline shared by NewsList and the digest input: recover
   the book tag from paren-tickers first so clustering, chips, and
   annotations all agree on the same linkage. */
export function linkNewsItems<T extends ClusterRow>(
  items: T[],
  book?: ReadonlySet<string>,
  names?: ReadonlyMap<string, string>,
): T[] {
  const cleaned = items.map((n) => ({ ...n, title: cleanTitle(n.title, n.source) }));
  const tagged =
    book?.size && book.size > 0
      ? cleaned.map((n) =>
          n.symbol ? n : { ...n, symbol: inferSymbolTag(n.title, book, names, n.source) },
        )
      : cleaned;
  return clusterNews(tagged, { preferSymbols: book });
}

/* Twin of the ingest-side denylist (supabase/functions/_shared/news.ts)
   — a first token this generic can't stand alone as a company mention.
   Keep the lists identical. */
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

const wordRe = (t: string) => new RegExp(`\\b${t.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\b`, "i");

const coreName = (name: string) => name.trim().replace(NAME_SUFFIX, "").trim();

/* Publisher boilerplate inside the title itself — 'Form 4 X For: 30 Oct
   By Investing.com' sitting beside an 'Investing.com Canada' source is
   redundant. Strip a trailing ' By <pub>' only when the pub's normalized
   name prefixes the item's own source — never a 'Led by CEO' phrase. */
export function cleanTitle(title: string, source: string | null | undefined): string {
  if (!source) return title;
  const by = title.match(/\s+by\s+([A-Za-z0-9.&' -]{1,40})$/i);
  if (!by || by.index === undefined) return title;
  const pub = normalizeSource(by[1]);
  const src = normalizeSource(source);
  return pub.length >= 3 && src.startsWith(pub) ? title.slice(0, by.index).trimEnd() : title;
}

/* Display-side linkage fallback — rows ingested before tagging improved
   arrive symbol='' while the ticker or the short brand sits literally in
   the title. Paren tokens ('(SNDK)', '(AMD.F)') lead — the exchange
   suffix strips for the book lookup ('AMD.F' → 'AMD'); then the company
   name phrase, then its distinctive first token ('Sandisk' → SNDK). Bare
   word-match stays out — 'ARM' in 'arm earnings' is not a tag. */
export function inferSymbolTag(
  title: string,
  book: ReadonlySet<string>,
  names?: ReadonlyMap<string, string>,
  source?: string | null,
): string {
  const parens = title.match(/\(([A-Z][A-Z0-9.]{0,7})\)/gi) ?? [];
  for (const p of parens) {
    const tok = p.slice(1, -1).toUpperCase();
    if (book.has(tok)) return tok;
    const base = tok.split(".")[0];
    if (book.has(base)) return base;
  }
  const matchName = (haystack: string): string => {
    if (!names) return "";
    for (const [sym, name] of names) {
      const key = sym.toUpperCase();
      if (!book.has(key)) continue;
      const core = coreName(name);
      if ((core || name) && wordRe(core || name).test(haystack)) return key;
      const first = core.split(/[\s,]+/)[0] ?? "";
      if (
        first.length >= 4 &&
        first.toLowerCase() !== key.toLowerCase() &&
        !NAME_GENERIC.has(first.toLowerCase()) &&
        wordRe(first).test(haystack)
      )
        return key;
    }
    return "";
  };
  const titleHit = matchName(title);
  if (titleHit) return titleHit;
  /* The publisher IS the company — an IR feed's bare 'Press Release &
     Webcast' names no entity in the title; 'Microsoft' as the source is
     the tag. The full company name must match — 'Thomson Reuters' stays
     untagged by every Reuters wire. */
  if (source) return matchName(source);
  return "";
}

/* Within a publish-day, order by kind then recency: events and news
   first, analyst notes and price-move writeups last. */
export const NEWS_KIND_ORDER: Record<NewsKind, number> = {
  event: 0,
  news: 1,
  view: 2,
  move: 3,
  filing: 4,
};

/* ── Source names ───────────────────────────────────────────────────── */

/* Publisher names vary by edition and punctuation — 'Yahoo Finance' vs
   'Yahoo! Finance Canada'. Normalizing to bare alphanumerics keeps mutes
   and the paywall list stable across variants. */
export function normalizeSource(source: string): string {
  return source.toLowerCase().replace(/[^a-z0-9]+/g, "");
}

/* Membership test: exact match, plus a longer source starting with a
   listed key ('Reuters Canada' follows 'Reuters'). */
export function sourceInSet(keys: ReadonlySet<string>, source: string): boolean {
  const k = normalizeSource(source);
  if (keys.has(k)) return true;
  for (const key of keys)
    if (key.length >= 3 && k.length > key.length && k.startsWith(key)) return true;
  return false;
}

/* localStorage key for 'I'm subscribed — show subscription-only sources'.
   A device display pref, not account data. */
export const NEWS_PAYWALL_PREF = "dutiva.news.showPaywalled";

/* Hard-paywall publishers, as named in the Google News <source> tag.
   Metered walls (Globe and Mail, Forbes, Morningstar) are deliberately
   excluded — they serve free articles too. */
export const PAYWALL_SOURCES: ReadonlySet<string> = new Set([
  "Barron's",
  "Bloomberg",
  "Business Insider",
  "Financial Times",
  "Haaretz",
  "Harvard Business Review",
  "Investor's Business Daily",
  "MarketWatch",
  "Reuters",
  "Seeking Alpha",
  "The Athletic",
  "The Economist",
  "The Information",
  "The New York Times",
  "The Telegraph",
  "The Wall Street Journal",
  "WSJ",
]);

const PAYWALL_KEYS: ReadonlySet<string> = new Set([...PAYWALL_SOURCES].map(normalizeSource));

/** Case/punctuation-insensitive hard-paywall test. */
export function isPaywalledSource(source: string): boolean {
  return sourceInSet(PAYWALL_KEYS, source);
}

/** Whether the reader opted hidden paywalled rows back in — shared so the
    digest summarizes exactly the set that renders, no more. */
export function readNewsPaywallPref(): boolean {
  try {
    return localStorage.getItem(NEWS_PAYWALL_PREF) === "1";
  } catch {
    return false;
  }
}

interface ClusterRow {
  title: string;
  source?: string | null;
  symbol?: string;
  publishedAt?: string | null;
  viaTheme?: string | null;
  kind?: NewsKind | null;
}

/**
 * Newest-first in, deduped out — the display-side counterpart of the URL
 * dedupe above: same-day stories cluster on token overlap (Jaccard ≥0.35,
   ≥2 shared content tokens). `symbolAware` (default) only merges rows
   that share a symbol tag or where one side is unscoped; rows claiming
   the same `viaTheme` merge across symbols — a theme tag is a linkage
   claim, not a mention. `preferSymbols` picks the surviving tag. Returns
   copies; the input rows are never mutated.
 */
export function clusterNews<T extends ClusterRow>(
  items: T[],
  {
    symbolAware = true,
    preferSymbols,
  }: { symbolAware?: boolean; preferSymbols?: ReadonlySet<string> } = {},
): T[] {
  const kept: {
    idx: number;
    fp: Set<string>;
    sym: string;
    day: string;
    theme: string | null;
  }[] = [];
  const out: T[] = [];
  for (const item of items) {
    if (JUNK_HEADLINE.test(item.title)) continue;
    // Merges rewrite symbol/theme/kind — on a copy, never the caller's row.
    const n: T = { ...item };
    const fp = fingerprint(n.title);
    const day = (n.publishedAt ?? "").slice(0, 10);
    const sym = (n.symbol ?? "").toUpperCase();
    const theme = n.viaTheme ?? null;
    /* Clusters anchor on their founder's fingerprint — membership is
       'resembles the founder', no transitive chaining. A short founder
       is permissive, so a merge also needs ≥2 overlapping tokens. */
    const dup =
      fp.size > 0
        ? kept.find(
            (k) =>
              k.day === day &&
              (!symbolAware ||
                k.sym === sym ||
                k.sym === "" ||
                sym === "" ||
                (theme !== null && theme === k.theme)) &&
              intersects(fp, k.fp) >= 2 &&
              jaccard(fp, k.fp) >= 0.35,
          )
        : undefined;
    if (!dup) {
      kept.push({ idx: out.length, fp, sym, day, theme });
      out.push(n);
      continue;
    }
    const keptRow = out[dup.idx] as ClusterRow;
    const keptPaywalled = isPaywalledSource(keptRow.source ?? "");
    const inPaywalled = isPaywalledSource(n.source ?? "");
    /* The accessible copy wins the merge — a paywalled founder must not
       swallow the free version of the same story; the twin donates its
       symbol/theme/kind before merging away. */
    if (keptPaywalled && !inPaywalled) {
      if (sym === "" && dup.sym !== "") n.symbol = dup.sym;
      if (!n.viaTheme && dup.theme) n.viaTheme = dup.theme;
      if (!n.kind && keptRow.kind) n.kind = keptRow.kind;
      out[dup.idx] = n;
      dup.sym = ((n.symbol ?? "") as string).toUpperCase() || dup.sym;
      dup.theme = theme ?? dup.theme;
      continue;
    }
    if (!keptPaywalled && inPaywalled) {
      if (!keptRow.symbol && sym !== "") keptRow.symbol = sym;
      if (!keptRow.viaTheme && n.viaTheme) keptRow.viaTheme = n.viaTheme;
      if (!keptRow.kind && n.kind) keptRow.kind = n.kind;
      if (sym !== "") dup.sym = sym;
      dup.theme = theme ?? dup.theme;
      continue;
    }
    /* Same story under a symbol tag beats the unscoped copy — the tag
       is information. Across same-theme copies, a book symbol wins. */
    const betterTag =
      sym !== "" &&
      (dup.sym === "" ||
        (preferSymbols ? preferSymbols.has(sym) && !preferSymbols.has(dup.sym) : false));
    if (betterTag) {
      if (!n.kind && keptRow.kind) n.kind = keptRow.kind;
      if (!n.viaTheme && dup.theme) n.viaTheme = dup.theme;
      out[dup.idx] = n;
      dup.sym = sym;
      dup.theme = theme ?? dup.theme;
    } else {
      if (!keptRow.kind && n.kind) keptRow.kind = n.kind;
    }
  }
  return out;
}

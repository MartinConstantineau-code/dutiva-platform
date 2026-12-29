//! Headlines (Invest; phase 7 of `docs/archive/plans/invest-native.md`): the
//! third-party stories about what the holder owns, as the web app shows
//! them, ported from the Invest repo (`src/data/newsDedupe.ts`,
//! `listNews` in `src/data/provider.ts`, `src/components/NewsList.tsx`).
//!
//! Each Invest sync reads `invest_market_news` (shared; `symbol = ''` is
//! the general market) for the symbols held and watched plus the general
//! rows, newest first, [`HEADLINES_KEPT`] at most, and the holder's muted
//! sources (`invest_news_source_mutes`), so the list reads offline. Every
//! rule that shapes the list lives here, none in an app:
//!
//! - a title's mojibake is repaired; the same story twice (one symbol,
//!   one canonical URL) is kept once; junk page titles are dropped;
//! - a muted source is matched after normalizing, so muting "Reuters"
//!   also hides "Reuters Canada";
//! - stories of one day cluster on shared words, and the free copy wins
//!   over a hard-paywalled one; a row without a symbol recovers one from
//!   a ticker in parentheses or the company's name;
//! - hard-paywalled sources are hidden unless the holder chose to see
//!   them (a setting on this device, never synced);
//! - within a day, stories about what the holder owns come first, then
//!   template price churn sinks, then by kind (event, news, analysis,
//!   price move, filing);
//! - only an `http` or `https` link opens.
//!
//! Steadying (ADR-0013): Today draws no headlines on a day the holder
//! answered `anxious`, or while the Charter is in drop mode (`stress`,
//! the server's verdict). "Show amounts anyway" brings back amounts, not
//! headlines.
//!
//! Muting and unmuting go straight to the server (owner RLS, as the web
//! does) and land on the device once it answers; nothing is queued
//! offline. The headlines themselves are the server's: the device never
//! writes one.

use std::collections::{HashMap, HashSet};
use std::sync::OnceLock;

use regex::{Regex, RegexBuilder};
use rusqlite::params;
use serde::Deserialize;
use time::format_description::well_known::Rfc3339;
use time::{Date, Duration, OffsetDateTime};

use crate::error::{CoreError, Result};
use crate::ledger::InvestCoreRef;
use crate::store::Store;

/// Headlines one read brings (the web's `listNews` limit).
pub(crate) const HEADLINES_KEPT: u32 = 100;
/// Today shows this many, and never more (a finite card, never a feed).
pub const TODAY_ROWS: u32 = 5;
/// A holding shows this many before "more".
pub const HOLDING_ROWS: u32 = 5;
/// …and this many at most once expanded.
pub const HOLDING_MAX_ROWS: u32 = 12;

const READ_AT: &str = "news.read_at";
const SHOW_PAYWALLED: &str = "news.show_paywalled";

// ── what the server sends ─────────────────────────────────────────────

/// One headline (`invest_market_news`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerHeadline {
    /// Server id.
    pub id: String,
    /// The instrument it was filed under; empty for the general market.
    #[serde(default)]
    pub symbol: String,
    /// Word for word, as the publisher wrote it.
    pub title: String,
    /// Where it lives.
    pub url: String,
    /// The publisher.
    pub source: Option<String>,
    /// When it was published.
    pub published_at: Option<String>,
    /// The topic that brought it in.
    pub via_theme: Option<String>,
    /// The server's read: `event`, `news`, `view`, `move` or `filing`.
    pub kind: Option<String>,
}

/// One muted source (`invest_news_source_mutes`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerMute {
    /// The publisher, as the holder muted it.
    pub source: String,
}

/// Everything one read brings.
#[derive(Debug, Clone, PartialEq, Eq, Default, Deserialize)]
pub struct ServerNews {
    /// Newest first.
    pub headlines: Vec<ServerHeadline>,
    /// The holder's muted sources.
    pub mutes: Vec<ServerMute>,
}

// ── what the screens get ──────────────────────────────────────────────

/// One headline, as a row shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HeadlineView {
    /// Server id.
    pub id: String,
    /// Word for word (the publisher's own sign-off trimmed when it only
    /// repeats the source).
    pub title: String,
    /// The link, when it is one a browser may open (`http`, `https`).
    pub url: Option<String>,
    /// The publisher.
    pub source: Option<String>,
    /// When it was published.
    pub published_at: Option<String>,
    /// `event`, `news`, `view`, `move` or `filing`.
    pub kind: String,
    /// The instrument's chip; none for the general market, or inside
    /// that instrument's own list.
    pub symbol: Option<String>,
    /// The topic that brought it in.
    pub via_theme: Option<String>,
}

/// One day of headlines.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewsDayView {
    /// `today`, `yesterday`, `earlier` or `undated`.
    pub when: String,
    /// The holder's calendar day, `YYYY-MM-DD`; none when undated.
    pub day: Option<String>,
    /// In the order to show them.
    pub rows: Vec<HeadlineView>,
}

/// Headlines for Today or for one holding.
#[derive(Debug, Clone, PartialEq, Eq)]
#[allow(clippy::struct_excessive_bools)] // independent facts about one list, each shown on its own
pub struct NewsView {
    /// `owned` (Today, stories about what the holder owns), `market`
    /// (Today, nothing about what they own: the general market) or
    /// `holding`.
    pub scope: String,
    /// Today draws no headlines: `anxious` (the day's check-in) or
    /// `drop` (the Charter's drop mode). Nothing else is filled then.
    pub hidden: Option<String>,
    /// Nothing to show at all (the empty state).
    pub empty: bool,
    /// The stories, a day at a time.
    pub days: Vec<NewsDayView>,
    /// Stories behind "more".
    pub more: u32,
    /// Expanded past the first rows: "show fewer" applies.
    pub can_show_fewer: bool,
    /// Stories mostly about the price, folded at the end (a holding
    /// only).
    pub price: Vec<HeadlineView>,
    /// Only price stories: there is no news about the business.
    pub no_business: bool,
    /// Hard-paywalled stories hidden, and their sources (sorted).
    pub paywalled_hidden: u32,
    /// Their sources.
    pub paywalled_sources: Vec<String>,
    /// The holder chose to see hard-paywalled sources on this device.
    pub show_paywalled: bool,
    /// Sources the holder muted, as they muted them.
    pub muted: Vec<String>,
    /// When this device last read headlines; none before the first sync.
    pub read_at: Option<String>,
}

// ── the rules (newsDedupe.ts) ─────────────────────────────────────────

fn re(pattern: &str) -> Regex {
    RegexBuilder::new(pattern)
        .case_insensitive(true)
        .build()
        .unwrap_or_else(|e| panic!("bad news pattern: {e}"))
}

macro_rules! pattern {
    ($name:ident, $src:expr) => {
        fn $name() -> &'static Regex {
            static R: OnceLock<Regex> = OnceLock::new();
            R.get_or_init(|| re($src))
        }
    };
}

// Keep JUNK in step with the Invest repo's `JUNK_HEADLINE`
// (`src/data/newsDedupe.ts`, `supabase/functions/_shared/news.ts`).
pattern!(
    junk,
    r"\bprediction markets?\b|\btokenized stock\b|\bto usd live\b|live price,? marketcap|^current price of\b|\bstock price,?\s*news,?\s*quote\b|\bstock forecasts?\s*$|\binteractive stock chart\b|\bseasonal returns? chart\b|\byahoo!?\s*finance\s+(?:canada|uk|u\.k\.|australia|india|singapore|malaysia|new zealand|hong kong)\s*$|[–—-]\s*yahoo!?\s*finance\s*$|\b[A-Z]{1,6}\d{6}[CP]\d{8}\b|\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\w*\.?\s+\d{4}\s+[\d.]+\s+(?:call|put)\b|\bdepository receipts?\b|[–—]\s*[A-Z]{2,10}:[A-Z0-9]{1,15}\s*$|\bfirst investing account\b|\binvesting for beginners\b|\bbeginner'?s guide to investing\b|\bhow to start investing\b|\bour ai is (?:still )?(?:holding|buying|picking|backing)\b|\bstocks? our ai\b"
);
pattern!(
    kind_view,
    r"\banalyst|price target|rating|upgrad|downgrad|initiat|reiterat|maintain(?:s|ed|ing)?\b|overweight|underweight|outperform|underperform|\b(?:buy|sell|hold) rating|price prediction|stock prediction|price forecast|\bforecasts?\s*[:–—]|within reach|should you (?:buy|sell)|stocks? to (?:buy|watch)|top \d+ stocks?|best\b.{0,25}\bstocks?|is\b.{0,25}\ba (?:buy|sell)\b|\b\d+\s+[^.,:!?]{1,30}?\bstocks?\b|\bbeginners?\b|\bbasics\b|\bexplained\b|what to (?:look|watch) for|comparing\b[^.]{0,45}\b(?:growth|trends?|revenues?|earnings|valuations?)|\bseasonal returns?\b"
);
pattern!(
    kind_filing,
    r"\b(?:raises?|boosts?|lifts?|increases?|lowers?|cuts?|trims?|reduces?|decreases?|discloses?|initiates?|opens?|closes?|exits?|grows?|expands?|takes?)\s+(?:\S+\s){0,4}(?:stake|holdings?|positions?)\b|\b(?:buys?|sells?|purchases?|acquires?|raises?|boosts?|lowers?|cuts?|trims?|reduces?|increases?|initiates?|discloses?|exits?|closes?|opens?)\s+(?:\S+\s){0,3}shares?\s+(?:of|in)\b|\b(?:stake|holdings?|positions?)\b[^.]{0,25}\b(?:raised|boosted|increased|lowered|cut|trimmed|reduced|sold|bought|acquired|purchased|disclosed|initiated|opened|closed|exited)\b|\bforms?\s*\d+[a-z0-9-]*\b|\bsc\s*13[dg]\b"
);
pattern!(
    kind_event,
    r"\bearnings|guidance|merger|acqui|takeover|buyout|\bipo\b|bankrupt|lawsuit|\bsues\b|\bsued\b|settlement|\bsec\b|\bfda\b|approv|recall|layoff|appoint|resign|\bce[foost]\b|launch|unveil|announce|contract|partnership|dividend|buyback|stock split|spin-?off|delist|halt(?:ed|s|suspension)?\b|sanction|export (?:controls?|ban|rules)|antitrust|investigat|verdict|fined|plead|press release|webcast"
);
pattern!(
    kind_move,
    r"\bfell|falls|drops?|dropped|sinks?|sank|rises?|rose|jumps?|jumped|soars?|soared|plunges?|plunged|slides?|slid|slumps?|slumped|gains?|climbs?|climbed|rall(?:y|ies|ied)|surges?|surged|tumbles?|tumbled|rebounds?|rebounded|mov(?:es?|ed|ing)\b[^.]{0,15}(?:up|down|higher|lower)|(?:up|down)(?: by)? \d+(?:\.\d+)?%|moving (?:today|now)|(?:are|is|was|were) (?:up|down) \d|hits? (?:a )?(?:new )?(?:record|high|low|all-time)|sells? off|selloff|sell-off|trades? (?:up|down|lower|higher)|(?:nears?|approach(?:es)?|heads? toward)\s+(?:a\s+|an\s+|the\s+)?(?:new\s+)?(?:record|high|low|all-time)"
);
pattern!(
    churn,
    r"\bfacts behind the (?:move|movement)\b|\bmoved? (?:up|down|higher|lower) by [\d.]+%|\b(?:stock|shares) (?:is|are) (?:sinking|jumping|falling|tumbling|soaring|plunging|rising|sliding) today\b"
);
pattern!(
    price_story,
    r"\$\s?\d|\bbreak(?:out|s out)\b|\b(?:all-time|record|52-week) (?:high|low)\b|\b(?:stock|shares) (?:rises?|falls?|jumps?|drops?|slides?|surges?|climbs?|soars?|sinks?|rall(?:y|ies)|tumbles?|plunges?)\b|\b(?:up|down|gains?|falls?|drops?|rises?) [\d.]+%|\b[\d.]+% (?:gain|drop|rise|fall|jump|slide)\b"
);
pattern!(by_publisher, r"\s+by\s+([A-Za-z0-9.&' -]{1,40})$");
pattern!(paren_ticker, r"\(([A-Z][A-Z0-9.]{0,7})\)");
pattern!(
    name_suffix,
    r"[,\s]+(?:inc|corp|corporation|ltd|llc|lp|plc|s\.?a\.?|n\.?v\.?|ag|se|co|company|holdings|group|class\s+[a-z]|cl\.?\s*[a-z])\.?$"
);

const TRACKING: &[&str] = &[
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
];

/// Headline boilerplate: these words don't count toward "the same story".
const STOP: &[&str] = &[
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
];

/// A first word too generic to stand alone for a company's name.
const NAME_GENERIC: &[&str] = &[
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
];

/// Hard-paywall publishers. Metered walls (the Globe and Mail, Forbes,
/// Morningstar) are left out: they serve free articles too.
pub const PAYWALL_SOURCES: &[&str] = &[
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
];

/// UTF-8 read once as Latin-1 upstream: the common sequences repaired.
const MOJIBAKE: &[(&str, &str)] = &[
    ("â€œ", "“"),
    ("â€\u{201c}", "–"),
    ("â€\u{201d}", "—"),
    ("â€™", "’"),
    ("â€˜", "’"),
    ("â€¦", "…"),
    ("â€¢", "•"),
    ("Â ", " "),
    ("Ã©", "é"),
    ("Ã¨", "è"),
    ("Ã ", "à"),
    ("Ã§", "ç"),
    ("Ãª", "ê"),
    ("Ã´", "ô"),
];

fn repair(title: &str) -> String {
    if !title.contains(['â', 'Ã', 'Â']) {
        return title.to_owned();
    }
    MOJIBAKE
        .iter()
        .fold(title.to_owned(), |t, (bad, good)| t.replace(bad, good))
}

/// The same story under another address (tracking parameters, `www.`,
/// `http`) reads as one: the canonical form of a link, for comparing.
pub(crate) fn canonical_url(raw: &str) -> String {
    let raw = raw.trim();
    let Some((scheme, rest)) = raw.split_once("://") else {
        return raw.to_owned();
    };
    let mut scheme = scheme.to_ascii_lowercase();
    if scheme == "http" {
        scheme = "https".into();
    }
    let rest = rest.split('#').next().unwrap_or_default();
    let (before_query, query) = rest.split_once('?').unwrap_or((rest, ""));
    let (authority, path) = before_query
        .find('/')
        .map_or((before_query, ""), |i| before_query.split_at(i));
    let mut host = authority.to_ascii_lowercase();
    if let Some(h) = host.strip_prefix("www.") {
        host = h.to_owned();
    }
    if let Some(h) = host.strip_suffix(":443") {
        host = h.to_owned();
    }
    let mut params: Vec<&str> = query
        .split('&')
        .filter(|p| !p.is_empty())
        .filter(|p| {
            let key = p.split('=').next().unwrap_or_default().to_ascii_lowercase();
            !TRACKING.contains(&key.as_str())
        })
        .collect();
    params.sort_by_key(|p| p.split('=').next().unwrap_or_default());
    let path = if path == "/" { "" } else { path };
    if params.is_empty() {
        format!("{scheme}://{host}{path}")
    } else {
        let path = if path.is_empty() { "/" } else { path };
        format!("{scheme}://{host}{path}?{}", params.join("&"))
    }
}

/// A link a browser may open: `http` or `https` only.
pub(crate) fn safe_link(url: &str) -> Option<String> {
    let url = url.trim();
    let lower = url.to_ascii_lowercase();
    (lower.starts_with("https://") || lower.starts_with("http://")).then(|| url.to_owned())
}

/// What the headline is: `filing`, `view`, `event`, `move`, or `news`.
/// Filings borrow analysts' verbs and analysts borrow events', so they
/// are tried first; an event wins over a move ("jumps on FDA approval"
/// reports an approval).
pub(crate) fn kind_of(title: &str) -> &'static str {
    if kind_filing().is_match(title) {
        "filing"
    } else if kind_view().is_match(title) {
        "view"
    } else if kind_event().is_match(title) {
        "event"
    } else if kind_move().is_match(title) {
        "move"
    } else {
        "news"
    }
}

/// A stored `news` is the weakest read and may predate newer patterns:
/// the title is read again. Stronger stored kinds stand.
fn effective_kind(kind: Option<&str>, title: &str) -> String {
    match kind {
        Some(k) if !k.is_empty() && k != "news" => k.to_owned(),
        _ => kind_of(title).to_owned(),
    }
}

fn kind_rank(kind: &str) -> u8 {
    match kind {
        "event" => 0,
        "news" => 1,
        "view" => 2,
        "move" => 3,
        _ => 4,
    }
}

fn is_churn(title: &str) -> bool {
    churn().is_match(title)
}

fn is_price(title: &str) -> bool {
    is_churn(title) || price_story().is_match(title)
}

/// A publisher's name, bare: lower case, letters and digits only.
pub(crate) fn normalize_source(source: &str) -> String {
    source
        .chars()
        .flat_map(char::to_lowercase)
        .filter(char::is_ascii_alphanumeric)
        .collect()
}

/// In the set as is, or a longer name starting with one in it
/// ("Reuters Canada" follows "Reuters").
fn source_in(keys: &HashSet<String>, source: &str) -> bool {
    let k = normalize_source(source);
    keys.contains(&k)
        || keys
            .iter()
            .any(|key| key.len() >= 3 && k.len() > key.len() && k.starts_with(key.as_str()))
}

fn paywall_keys() -> &'static HashSet<String> {
    static K: OnceLock<HashSet<String>> = OnceLock::new();
    K.get_or_init(|| {
        PAYWALL_SOURCES
            .iter()
            .map(|s| normalize_source(s))
            .collect()
    })
}

/// A hard-paywalled publisher.
pub(crate) fn is_paywalled(source: Option<&str>) -> bool {
    source.is_some_and(|s| source_in(paywall_keys(), s))
}

/// The publisher's sign-off inside the title (" By Investing.com") is
/// trimmed when it only repeats the source; a phrase like "led by its
/// CEO" stays.
fn trim_sign_off(title: &str, source: Option<&str>) -> String {
    let Some(source) = source else {
        return title.to_owned();
    };
    let Some(c) = by_publisher().captures(title) else {
        return title.to_owned();
    };
    let (Some(all), Some(name)) = (c.get(0), c.get(1)) else {
        return title.to_owned();
    };
    let publisher = normalize_source(name.as_str());
    if publisher.len() >= 3 && normalize_source(source).starts_with(&publisher) {
        title[..all.start()].trim_end().to_owned()
    } else {
        title.to_owned()
    }
}

fn word(token: &str) -> Option<Regex> {
    RegexBuilder::new(&format!(r"\b{}\b", regex::escape(token)))
        .case_insensitive(true)
        .build()
        .ok()
}

fn core_name(name: &str) -> String {
    name_suffix().replace(name.trim(), "").trim().to_owned()
}

/// A row filed with no symbol, about something the holder owns: a ticker
/// in parentheses first ("(AMD.F)" reads as AMD), then the company's
/// name, then its distinctive first word ("Sandisk"); then the source
/// when the publisher is the company itself. A bare word in the title
/// is never a tag ("arm" is not ARM).
fn infer_symbol(
    title: &str,
    book: &HashSet<String>,
    names: &[(String, String)],
    source: Option<&str>,
) -> String {
    for c in paren_ticker().captures_iter(title) {
        let tok = c[1].to_uppercase();
        if book.contains(&tok) {
            return tok;
        }
        let base = tok.split('.').next().unwrap_or_default();
        if book.contains(base) {
            return base.to_owned();
        }
    }
    let by_name = |haystack: &str| -> String {
        for (symbol, name) in names {
            let key = symbol.to_uppercase();
            if !book.contains(&key) {
                continue;
            }
            let core = core_name(name);
            let whole = if core.is_empty() {
                name.as_str()
            } else {
                core.as_str()
            };
            if !whole.trim().is_empty() && word(whole).is_some_and(|r| r.is_match(haystack)) {
                return key;
            }
            let first = core
                .split(|c: char| c.is_whitespace() || c == ',')
                .next()
                .unwrap_or_default();
            let lower = first.to_lowercase();
            if first.chars().count() >= 4
                && lower != key.to_lowercase()
                && !NAME_GENERIC.contains(&lower.as_str())
                && word(first).is_some_and(|r| r.is_match(haystack))
            {
                return key;
            }
        }
        String::new()
    };
    let hit = by_name(title);
    if !hit.is_empty() {
        return hit;
    }
    source.map_or_default(by_name)
}

fn fingerprint(title: &str) -> HashSet<String> {
    title
        .to_lowercase()
        .split(|c: char| !(c.is_ascii_lowercase() || c.is_ascii_digit()))
        .filter(|t| t.len() >= 2 && !STOP.contains(t) && !t.bytes().all(|b| b.is_ascii_digit()))
        .map(str::to_owned)
        .collect()
}

fn shared(a: &HashSet<String>, b: &HashSet<String>) -> usize {
    a.intersection(b).count()
}

#[allow(clippy::cast_precision_loss)] // word counts in one headline
fn jaccard(a: &HashSet<String>, b: &HashSet<String>) -> f64 {
    let inter = shared(a, b);
    inter as f64 / (a.len() + b.len() - inter) as f64
}

/// One row on its way through the list.
#[derive(Debug, Clone)]
struct Row {
    id: String,
    symbol: String,
    title: String,
    url: String,
    source: Option<String>,
    published_at: Option<String>,
    via_theme: Option<String>,
    kind: Option<String>,
}

impl From<&ServerHeadline> for Row {
    fn from(h: &ServerHeadline) -> Self {
        Self {
            id: h.id.clone(),
            symbol: h.symbol.clone(),
            title: repair(&h.title),
            url: h.url.clone(),
            source: h.source.clone(),
            published_at: h.published_at.clone(),
            via_theme: h.via_theme.clone(),
            kind: h.kind.clone(),
        }
    }
}

struct Kept {
    idx: usize,
    fp: HashSet<String>,
    sym: String,
    day: String,
    theme: Option<String>,
}

/// Stories of one day that share enough words read as one (Jaccard at
/// least 0.35, with two words in common at least, against the cluster's
/// first story; no chaining). Only stories with the same symbol, or
/// where one has none, or that came in through the same topic, merge.
/// The free copy wins over a hard-paywalled one; a symbol tag wins over
/// none, and one the holder owns over one they don't.
#[allow(clippy::too_many_lines)]
fn cluster(rows: Vec<Row>, prefer: &HashSet<String>) -> Vec<Row> {
    let mut kept: Vec<Kept> = Vec::new();
    let mut out: Vec<Row> = Vec::new();
    for mut n in rows {
        if junk().is_match(&n.title) {
            continue;
        }
        let fp = fingerprint(&n.title);
        let day: String = n
            .published_at
            .as_deref()
            .unwrap_or_default()
            .chars()
            .take(10)
            .collect();
        let sym = n.symbol.to_uppercase();
        let theme = n.via_theme.clone();
        let dup = if fp.is_empty() {
            None
        } else {
            kept.iter_mut().find(|k| {
                k.day == day
                    && (k.sym == sym
                        || k.sym.is_empty()
                        || sym.is_empty()
                        || (theme.is_some() && theme == k.theme))
                    && shared(&fp, &k.fp) >= 2
                    && jaccard(&fp, &k.fp) >= 0.35
            })
        };
        let Some(dup) = dup else {
            kept.push(Kept {
                idx: out.len(),
                fp,
                sym,
                day,
                theme,
            });
            out.push(n);
            continue;
        };
        let kept_row = &mut out[dup.idx];
        let kept_paywalled = is_paywalled(kept_row.source.as_deref());
        let in_paywalled = is_paywalled(n.source.as_deref());
        if kept_paywalled && !in_paywalled {
            if sym.is_empty() && !dup.sym.is_empty() {
                n.symbol.clone_from(&dup.sym);
            }
            if n.via_theme.is_none() && dup.theme.is_some() {
                n.via_theme.clone_from(&dup.theme);
            }
            if n.kind.is_none() && kept_row.kind.is_some() {
                n.kind.clone_from(&kept_row.kind);
            }
            let new_sym = n.symbol.to_uppercase();
            *kept_row = n;
            if !new_sym.is_empty() {
                dup.sym = new_sym;
            }
            if theme.is_some() {
                dup.theme = theme;
            }
            continue;
        }
        if !kept_paywalled && in_paywalled {
            if kept_row.symbol.is_empty() && !sym.is_empty() {
                kept_row.symbol.clone_from(&sym);
            }
            if kept_row.via_theme.is_none() && n.via_theme.is_some() {
                kept_row.via_theme.clone_from(&n.via_theme);
            }
            if kept_row.kind.is_none() && n.kind.is_some() {
                kept_row.kind.clone_from(&n.kind);
            }
            if !sym.is_empty() {
                dup.sym = sym;
            }
            if theme.is_some() {
                dup.theme = theme;
            }
            continue;
        }
        let better_tag = !sym.is_empty()
            && (dup.sym.is_empty() || (prefer.contains(&sym) && !prefer.contains(&dup.sym)));
        if better_tag {
            if n.kind.is_none() && kept_row.kind.is_some() {
                n.kind.clone_from(&kept_row.kind);
            }
            if n.via_theme.is_none() && dup.theme.is_some() {
                n.via_theme.clone_from(&dup.theme);
            }
            *kept_row = n;
            dup.sym = sym;
            if theme.is_some() {
                dup.theme = theme;
            }
        } else if kept_row.kind.is_none() && n.kind.is_some() {
            kept_row.kind = n.kind;
        }
    }
    out
}

fn instant(s: &str) -> Option<OffsetDateTime> {
    let s = s.trim();
    OffsetDateTime::parse(s, &Rfc3339)
        .ok()
        .or_else(|| OffsetDateTime::parse(&s.replacen(' ', "T", 1), &Rfc3339).ok())
}

fn ymd(d: Date) -> String {
    format!("{:04}-{:02}-{:02}", d.year(), u8::from(d.month()), d.day())
}

/// What a screen asks for.
struct Ask<'a> {
    /// The holding's own symbol; none for Today.
    holding: Option<&'a str>,
    now: OffsetDateTime,
    expanded: bool,
    show_paywalled: bool,
}

/// What the store holds for the list.
struct Held {
    headlines: Vec<ServerHeadline>,
    mutes: Vec<String>,
    /// What the holder owns, upper case.
    owned: HashSet<String>,
    /// Each owned symbol with its quote name, sorted by symbol.
    names: Vec<(String, String)>,
}

fn to_view(r: &Row, hide: Option<&str>) -> HeadlineView {
    let tag = (!r.symbol.is_empty() && Some(r.symbol.as_str()) != hide).then(|| r.symbol.clone());
    HeadlineView {
        id: r.id.clone(),
        title: r.title.clone(),
        url: safe_link(&r.url),
        source: r.source.clone(),
        published_at: r.published_at.clone(),
        kind: effective_kind(r.kind.as_deref(), &r.title),
        symbol: tag,
        via_theme: r.via_theme.clone(),
    }
}

#[allow(clippy::too_many_lines)]
fn view(h: &Held, ask: &Ask<'_>) -> NewsView {
    // What the read keeps (`listNews`): one copy of each story, no junk,
    // no muted source.
    let muted: HashSet<String> = h.mutes.iter().map(|m| normalize_source(m)).collect();
    let mut seen = HashSet::new();
    let items: Vec<Row> = h
        .headlines
        .iter()
        .map(Row::from)
        .filter(|r| {
            seen.insert(format!(
                "{}:{}",
                r.symbol.to_uppercase(),
                canonical_url(&r.url)
            ))
        })
        .filter(|r| !junk().is_match(&r.title))
        .filter(|r| r.source.as_deref().is_none_or(|s| !source_in(&muted, s)))
        .collect();

    // Today: what the holder owns, else the general market; a holding:
    // its own.
    let (scope, scoped, prefer, rows_first, rows_max) = if let Some(symbol) = ask.holding {
        let symbol = symbol.to_uppercase();
        let mine: Vec<Row> = items
            .into_iter()
            .filter(|r| r.symbol.to_uppercase() == symbol)
            .collect();
        (
            "holding",
            mine,
            HashSet::new(),
            HOLDING_ROWS,
            HOLDING_MAX_ROWS,
        )
    } else {
        let owned: Vec<Row> = items
            .iter()
            .filter(|r| !r.symbol.is_empty() && h.owned.contains(&r.symbol.to_uppercase()))
            .cloned()
            .collect();
        if owned.is_empty() {
            ("market", items, h.owned.clone(), TODAY_ROWS, TODAY_ROWS)
        } else {
            ("owned", owned, h.owned.clone(), TODAY_ROWS, TODAY_ROWS)
        }
    };
    let empty = scoped.is_empty();

    // The display's pipeline (`linkNewsItems`).
    let names: &[(String, String)] = if ask.holding.is_some() { &[] } else { &h.names };
    let linked: Vec<Row> = scoped
        .into_iter()
        .map(|mut r| {
            r.title = trim_sign_off(&r.title, r.source.as_deref());
            if r.symbol.is_empty() && !prefer.is_empty() {
                r.symbol = infer_symbol(&r.title, &prefer, names, r.source.as_deref());
            }
            r
        })
        .collect();
    let clustered = cluster(linked, &prefer);

    let (visible, walled): (Vec<Row>, Vec<Row>) = if ask.show_paywalled {
        (clustered, Vec::new())
    } else {
        clustered
            .into_iter()
            .partition(|r| !is_paywalled(r.source.as_deref()))
    };
    let mut paywalled_sources: Vec<String> = walled
        .iter()
        .filter_map(|r| r.source.clone())
        .filter(|s| !s.is_empty())
        .collect::<HashSet<_>>()
        .into_iter()
        .collect();
    paywalled_sources.sort();

    // A holding's price stories sit last, folded (a check-up watches the
    // business, not the price).
    let (business, price): (Vec<Row>, Vec<Row>) = if ask.holding.is_some() {
        visible.into_iter().partition(|r| {
            effective_kind(r.kind.as_deref(), &r.title) != "move" && !is_price(&r.title)
        })
    } else {
        (visible, Vec::new())
    };

    let shown = if ask.expanded { rows_max } else { rows_first } as usize;
    let today = ask.now.date();
    let yesterday = today.checked_sub(Duration::days(1));
    let mut days: Vec<NewsDayView> = Vec::new();
    let mut by_day: HashMap<Option<String>, usize> = HashMap::new();
    let mut day_rows: Vec<Vec<Row>> = Vec::new();
    for r in business.iter().take(shown) {
        let local = r
            .published_at
            .as_deref()
            .and_then(instant)
            .map(|t| t.to_offset(ask.now.offset()).date());
        let key = local.map(ymd);
        let at = *by_day.entry(key.clone()).or_insert_with(|| {
            let when = match local {
                None => "undated",
                Some(d) if d == today => "today",
                Some(d) if Some(d) == yesterday => "yesterday",
                Some(_) => "earlier",
            };
            days.push(NewsDayView {
                when: when.into(),
                day: key,
                rows: Vec::new(),
            });
            day_rows.push(Vec::new());
            days.len() - 1
        });
        day_rows[at].push(r.clone());
    }
    let hide = ask.holding.map(str::to_uppercase);
    for (day, mut rows) in days.iter_mut().zip(day_rows) {
        // About what the holder owns first, churn last, then by kind.
        rows.sort_by_key(|r| {
            (
                u8::from(r.symbol.is_empty()),
                u8::from(is_churn(&r.title)),
                kind_rank(&effective_kind(r.kind.as_deref(), &r.title)),
            )
        });
        day.rows = rows.iter().map(|r| to_view(r, hide.as_deref())).collect();
    }
    let capped = business.len().min(rows_max as usize);
    NewsView {
        scope: scope.into(),
        hidden: None,
        empty,
        days,
        more: u32::try_from(capped - business.len().min(shown)).unwrap_or(0),
        can_show_fewer: ask.expanded && capped > rows_first as usize,
        no_business: business.is_empty() && !price.is_empty(),
        price: price.iter().map(|r| to_view(r, hide.as_deref())).collect(),
        paywalled_hidden: u32::try_from(walled.len()).unwrap_or(u32::MAX),
        paywalled_sources,
        show_paywalled: ask.show_paywalled,
        muted: h.mutes.clone(),
        read_at: None,
    }
}

impl Store {
    /// Replaces the device's copy of the headlines and mutes with what the
    /// server sent, in one step.
    pub(crate) fn replace_news(&mut self, n: &ServerNews) -> Result<()> {
        let tx = self.conn.transaction()?;
        tx.execute_batch("DELETE FROM headlines; DELETE FROM news_mutes;")?;
        for (seq, h) in n.headlines.iter().take(HEADLINES_KEPT as usize).enumerate() {
            tx.execute(
                "INSERT OR IGNORE INTO headlines (id, seq, symbol, title, url, source,
                   published_at, via_theme, kind)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                params![
                    h.id,
                    i64::try_from(seq).unwrap_or(i64::MAX),
                    h.symbol,
                    h.title,
                    h.url,
                    h.source,
                    h.published_at,
                    h.via_theme,
                    h.kind
                ],
            )?;
        }
        for m in &n.mutes {
            tx.execute(
                "INSERT OR IGNORE INTO news_mutes (source) VALUES (?1)",
                [&m.source],
            )?;
        }
        tx.execute(
            "INSERT INTO meta (key, value) VALUES (?1, ?2)
             ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![
                READ_AT,
                OffsetDateTime::now_utc()
                    .format(&Rfc3339)
                    .unwrap_or_default()
            ],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// The symbols whose headlines a sync reads: held and watched.
    pub(crate) fn news_symbols(&self) -> Result<Vec<String>> {
        let mut out: Vec<String> = self
            .conn
            .prepare(
                "SELECT upper(symbol) FROM positions UNION SELECT upper(symbol) FROM watchlist",
            )?
            .query_map([], |r| r.get(0))?
            .collect::<std::result::Result<Vec<String>, _>>()?;
        out.retain(|s| !s.is_empty());
        out.sort();
        out.dedup();
        Ok(out)
    }

    fn held_news(&self) -> Result<Held> {
        let headlines = self
            .conn
            .prepare(
                "SELECT id, symbol, title, url, source, published_at, via_theme, kind
                 FROM headlines ORDER BY seq",
            )?
            .query_map([], |r| {
                Ok(ServerHeadline {
                    id: r.get(0)?,
                    symbol: r.get(1)?,
                    title: r.get(2)?,
                    url: r.get(3)?,
                    source: r.get(4)?,
                    published_at: r.get(5)?,
                    via_theme: r.get(6)?,
                    kind: r.get(7)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let mutes = self
            .conn
            .prepare("SELECT source FROM news_mutes ORDER BY source COLLATE NOCASE")?
            .query_map([], |r| r.get(0))?
            .collect::<std::result::Result<Vec<String>, _>>()?;
        let owned: HashSet<String> = self
            .conn
            .prepare("SELECT DISTINCT upper(symbol) FROM positions")?
            .query_map([], |r| r.get(0))?
            .collect::<std::result::Result<_, _>>()?;
        let mut names: Vec<(String, String)> = self
            .conn
            .prepare(
                "SELECT upper(p.symbol), max(m.quote_name) FROM positions p
                 JOIN price_marks m ON upper(m.symbol) = upper(p.symbol)
                 WHERE m.quote_name IS NOT NULL AND m.quote_name <> ''
                 GROUP BY upper(p.symbol)",
            )?
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?
            .collect::<std::result::Result<_, _>>()?;
        names.sort();
        Ok(Held {
            headlines,
            mutes,
            owned,
            names,
        })
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl InvestCoreRef<'_> {
    fn news_only(&self) -> Result<()> {
        if self.remote.domain() == "invest" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    /// Reads the headlines and mutes and replaces the device's copy (a
    /// step of Invest's sync, after the watchlist). A failed read keeps
    /// the last copy.
    pub(crate) fn read_news(&self, session: &crate::remote::Session) -> Result<()> {
        let symbols = self.db().news_symbols()?;
        let n = self.remote.fetch_news(&session.access_token, &symbols)?;
        self.db().replace_news(&n)
    }

    /// Headlines for Today (`symbol` empty) or for one holding, as of
    /// `now` (RFC 3339 with the holder's offset, so "today" is theirs;
    /// the device's clock when empty). `expanded` shows a holding's
    /// rows past the first ones (Today never grows).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a bad time or another product; a
    /// store failure.
    pub(crate) fn news(&self, symbol: &str, now: &str, expanded: bool) -> Result<NewsView> {
        self.news_only()?;
        let now = if now.is_empty() {
            OffsetDateTime::now_utc()
        } else {
            instant(now).ok_or(CoreError::InvalidMessage)?
        };
        let symbol = symbol.trim();
        let db = self.db();
        let show_paywalled = db.meta_get(SHOW_PAYWALLED)?.as_deref() == Some("1");
        let read_at = db.meta_get(READ_AT)?;
        if symbol.is_empty() {
            let anxious = db.steady(&ymd(now.date()))?.feeling.as_deref() == Some("anxious");
            let hidden = if anxious {
                Some("anxious")
            } else if db.charter_in_stress()? {
                Some("drop")
            } else {
                None
            };
            if let Some(why) = hidden {
                return Ok(NewsView {
                    scope: "owned".into(),
                    hidden: Some(why.into()),
                    empty: false,
                    days: Vec::new(),
                    more: 0,
                    can_show_fewer: false,
                    price: Vec::new(),
                    no_business: false,
                    paywalled_hidden: 0,
                    paywalled_sources: Vec::new(),
                    show_paywalled,
                    muted: Vec::new(),
                    read_at,
                });
            }
        }
        let held = db.held_news()?;
        let mut v = view(
            &held,
            &Ask {
                holding: (!symbol.is_empty()).then_some(symbol),
                now,
                expanded,
                show_paywalled,
            },
        );
        v.read_at = read_at;
        Ok(v)
    }

    /// Shows or hides hard-paywalled sources, on this device only.
    ///
    /// # Errors
    /// Another product; a store failure.
    pub(crate) fn set_show_paywalled(&self, show: bool) -> Result<()> {
        self.news_only()?;
        self.db().meta_set(SHOW_PAYWALLED, show.then_some("1"))
    }

    fn news_online(&self, call: impl Fn(&str, &str) -> Result<()>) -> Result<()> {
        let session = self.fresh_session()?;
        match call(&session.access_token, &session.user_id) {
            Err(CoreError::SignedOut) => {
                let s = self.renew(&session)?;
                call(&s.access_token, &s.user_id)
            }
            other => other,
        }
    }

    /// Hides a publisher's headlines everywhere the holder reads them
    /// (`invest_news_source_mutes`). Muting one already muted is fine.
    ///
    /// # Errors
    /// `Rejected("source_required")` for an empty name; another product;
    /// the online errors.
    pub(crate) fn mute_news_source(&self, source: &str) -> Result<()> {
        self.news_only()?;
        let source = source.trim();
        if source.is_empty() {
            return Err(CoreError::Rejected("source_required".into()));
        }
        self.news_online(|token, user| self.remote.put_news_mute(token, user, source))?;
        self.db().conn.execute(
            "INSERT OR IGNORE INTO news_mutes (source) VALUES (?1)",
            [source],
        )?;
        Ok(())
    }

    /// Shows a muted publisher's headlines again.
    ///
    /// # Errors
    /// Another product; the online errors.
    pub(crate) fn unmute_news_source(&self, source: &str) -> Result<()> {
        self.news_only()?;
        let source = source.trim();
        self.news_online(|token, user| self.remote.delete_news_mute(token, user, source))?;
        self.db()
            .conn
            .execute("DELETE FROM news_mutes WHERE source = ?1", [source])?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn h(id: &str, symbol: &str, title: &str, source: &str, at: &str) -> ServerHeadline {
        ServerHeadline {
            id: id.into(),
            symbol: symbol.into(),
            title: title.into(),
            url: format!("https://news.example/{id}"),
            source: (!source.is_empty()).then(|| source.into()),
            published_at: (!at.is_empty()).then(|| at.into()),
            via_theme: None,
            kind: None,
        }
    }

    /// Fourteen titles that share no word but the company's and one more.
    const WORDS: [&str; 14] = [
        "alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india",
        "juliet", "kilo", "lima", "mike", "november",
    ];

    fn held(headlines: Vec<ServerHeadline>) -> Held {
        Held {
            headlines,
            mutes: Vec::new(),
            owned: ["SHOP.TO".to_owned(), "SNDK".to_owned()].into(),
            names: vec![
                ("SHOP.TO".into(), "Shopify Inc.".into()),
                ("SNDK".into(), "Sandisk Corporation".into()),
            ],
        }
    }

    fn ask(holding: Option<&str>) -> Ask<'_> {
        Ask {
            holding,
            now: instant("2026-11-22T15:00:00-05:00").unwrap(),
            expanded: false,
            show_paywalled: false,
        }
    }

    fn titles(v: &NewsView) -> Vec<String> {
        v.days
            .iter()
            .flat_map(|d| d.rows.iter().map(|r| r.title.clone()))
            .collect()
    }

    #[test]
    fn links_read_as_one_whatever_their_tracking() {
        assert_eq!(
            canonical_url("http://www.Example.com/a?utm_source=x&b=2&a=1#top"),
            "https://example.com/a?a=1&b=2"
        );
        assert_eq!(canonical_url("https://example.com/"), "https://example.com");
        assert_eq!(
            canonical_url("https://example.com:443/x"),
            "https://example.com/x"
        );
        assert_eq!(canonical_url("not a link"), "not a link");
        assert_eq!(safe_link("javascript:alert(1)"), None);
        assert_eq!(
            safe_link(" HTTPS://example.com/a ").as_deref(),
            Some("HTTPS://example.com/a")
        );
    }

    #[test]
    fn a_headline_says_what_it_is() {
        assert_eq!(kind_of("Shopify reports Q3 earnings"), "event");
        assert_eq!(kind_of("Analyst raises Shopify price target"), "view");
        assert_eq!(kind_of("Vanguard Group boosts stake in Shopify"), "filing");
        assert_eq!(kind_of("Shopify shares jump 6%"), "move");
        assert_eq!(kind_of("Stock jumps on FDA approval"), "event");
        assert_eq!(kind_of("A quiet week in Ottawa"), "news");
        assert_eq!(
            effective_kind(Some("view"), "Shopify reports earnings"),
            "view"
        );
        assert_eq!(
            effective_kind(Some("news"), "Shopify reports earnings"),
            "event"
        );
        assert!(is_churn(
            "SNDK Moved Down by 3.05% on Oct 29: Facts Behind the Movement"
        ));
        assert!(is_price("Shopify hits 52-week high"));
        assert!(!is_price("Shopify reports Q3 earnings"));
    }

    #[test]
    fn sources_match_across_editions_and_mojibake_is_repaired() {
        let keys: HashSet<String> = [normalize_source("Reuters")].into();
        assert!(source_in(&keys, "Reuters Canada"));
        assert!(!source_in(&keys, "Thomson"));
        assert!(is_paywalled(Some("The Wall Street Journal")));
        assert!(!is_paywalled(Some("The Globe and Mail")));
        assert_eq!(repair("Push â€\u{201d} 8"), "Push — 8");
        assert_eq!(
            trim_sign_off(
                "Form 4 Shopify For: 30 Oct By Investing.com",
                Some("Investing.com Canada")
            ),
            "Form 4 Shopify For: 30 Oct"
        );
        assert_eq!(
            trim_sign_off("Growth led by CEO", Some("Reuters")),
            "Growth led by CEO"
        );
    }

    #[test]
    fn a_row_with_no_symbol_finds_what_the_holder_owns() {
        let book: HashSet<String> = ["SNDK".to_owned(), "AMD".to_owned()].into();
        let names = vec![
            ("AMD".into(), "Advanced Micro Devices, Inc.".into()),
            ("SNDK".into(), "Sandisk Corporation".into()),
        ];
        assert_eq!(
            infer_symbol("Chips rally (AMD.F)", &book, &names, None),
            "AMD"
        );
        assert_eq!(
            infer_symbol("Advanced Micro Devices beats", &book, &names, None),
            "AMD"
        );
        assert_eq!(
            infer_symbol("Sandisk slides after guidance", &book, &names, None),
            "SNDK"
        );
        // "Advanced" alone is too generic to stand for the company.
        assert_eq!(
            infer_symbol("Advanced degrees pay", &book, &names, None),
            ""
        );
    }

    #[test]
    fn the_same_story_twice_is_one_row_and_the_free_copy_wins() {
        let v = view(
            &held(vec![
                h(
                    "1",
                    "SHOP.TO",
                    "Shopify Q3 revenue climbs on merchant growth",
                    "Bloomberg",
                    "2026-11-22T13:00:00Z",
                ),
                h(
                    "2",
                    "",
                    "Shopify Q3 revenue climbs on strong merchant growth",
                    "CBC",
                    "2026-11-22T12:00:00Z",
                ),
                h(
                    "3",
                    "SHOP.TO",
                    "Shopify Stock Price, News, Quote & History",
                    "Yahoo",
                    "2026-11-22T11:00:00Z",
                ),
            ]),
            &ask(None),
        );
        assert_eq!(v.scope, "owned");
        // The owned scope keeps only rows filed under what is owned, so the
        // CBC copy is not in it: Bloomberg stays, and is paywalled.
        assert_eq!(v.paywalled_hidden, 1);
        assert_eq!(v.paywalled_sources, ["Bloomberg"]);
        assert_eq!(titles(&v), Vec::<String>::new());

        let mut market = held(vec![
            h(
                "1",
                "",
                "Shopify Q3 revenue climbs on merchant growth",
                "Bloomberg",
                "2026-11-22T13:00:00Z",
            ),
            h(
                "2",
                "",
                "Shopify Q3 revenue climbs on strong merchant growth",
                "CBC",
                "2026-11-22T12:00:00Z",
            ),
        ]);
        market.owned.clear();
        let v = view(&market, &ask(None));
        assert_eq!(v.scope, "market");
        assert_eq!(
            titles(&v),
            ["Shopify Q3 revenue climbs on strong merchant growth"]
        );
        assert_eq!(v.paywalled_hidden, 0);
    }

    #[test]
    fn today_is_five_rows_at_most_and_the_holders_stories_lead_each_day() {
        let mut rows = vec![
            h(
                "a",
                "SHOP.TO",
                "Shopify Moved Down by 3% on Nov 22: Facts Behind the Movement",
                "Zacks",
                "2026-11-22T14:00:00Z",
            ),
            h(
                "b",
                "SHOP.TO",
                "Shopify launches a new checkout",
                "CBC",
                "2026-11-22T13:00:00Z",
            ),
            h(
                "c",
                "SNDK",
                "Analyst upgrades Sandisk",
                "Globe",
                "2026-11-21T13:00:00Z",
            ),
        ];
        for (i, w) in WORDS.iter().take(6).enumerate() {
            rows.push(h(
                &format!("x{i}"),
                "SNDK",
                &format!("Sandisk {w}"),
                "Wire",
                "2026-11-20T10:00:00Z",
            ));
        }
        let v = view(&held(rows), &ask(None));
        assert_eq!(v.days[0].when, "today");
        assert_eq!(v.days[0].rows[0].title, "Shopify launches a new checkout");
        assert_eq!(v.days[0].rows[0].kind, "event");
        assert_eq!(v.days[1].when, "yesterday");
        assert_eq!(v.days[2].when, "earlier");
        assert_eq!(titles(&v).len(), 5);
        // Today never grows: nothing behind "more".
        assert_eq!(v.more, 0);
    }

    #[test]
    fn a_holdings_price_stories_sit_last_and_its_own_chip_is_left_off() {
        let mut rows = vec![
            h(
                "p",
                "SHOP.TO",
                "Shopify shares jump 6% to record high",
                "Wire",
                "2026-11-22T14:00:00Z",
            ),
            h(
                "e",
                "SHOP.TO",
                "Shopify reports Q3 earnings",
                "CBC",
                "2026-11-22T13:00:00Z",
            ),
            h(
                "o",
                "SNDK",
                "Sandisk reports earnings",
                "CBC",
                "2026-11-22T13:00:00Z",
            ),
        ];
        for (i, w) in WORDS.iter().enumerate() {
            rows.push(h(
                &format!("s{i}"),
                "SHOP.TO",
                &format!("Shopify {w}"),
                "Wire",
                "2026-11-19T10:00:00Z",
            ));
        }
        let a = ask(Some("shop.to"));
        let v = view(&held(rows.clone()), &a);
        assert_eq!(v.scope, "holding");
        assert_eq!(v.price.len(), 1);
        assert_eq!(v.price[0].symbol, None);
        assert_eq!(titles(&v).len(), 5);
        assert_eq!(v.more, 7);
        assert!(!v.can_show_fewer);
        let wide = view(
            &held(rows),
            &Ask {
                expanded: true,
                ..a
            },
        );
        assert_eq!(titles(&wide).len(), 12);
        assert_eq!(wide.more, 0);
        assert!(wide.can_show_fewer);
    }

    #[test]
    fn muted_sources_and_junk_never_reach_a_list() {
        let mut hd = held(vec![
            h(
                "1",
                "SHOP.TO",
                "Shopify opens a Montreal office",
                "Reuters Canada",
                "2026-11-22T13:00:00Z",
            ),
            h(
                "2",
                "SHOP.TO",
                "Shopify opens a Toronto office",
                "CBC",
                "2026-11-22T12:00:00Z",
            ),
            h(
                "3",
                "SHOP.TO",
                "SHOP.TO prediction markets heat up",
                "CBC",
                "2026-11-22T11:00:00Z",
            ),
        ]);
        hd.mutes = vec!["Reuters".into()];
        let v = view(
            &hd,
            &Ask {
                show_paywalled: true,
                ..ask(None)
            },
        );
        assert_eq!(titles(&v), ["Shopify opens a Toronto office"]);
        assert_eq!(v.muted, ["Reuters"]);
        assert!(!v.empty);
        let none = view(&held(Vec::new()), &ask(None));
        assert!(none.empty);
    }
}

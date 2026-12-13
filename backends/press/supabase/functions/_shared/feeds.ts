/**
 * Feed parsing and mention dedupe — pure, ported from the portal's
 * pr-mentions-feed/handlers.ts. Shared by press-desk (sync-feeds) and
 * press-ai (a chat-logged mention dedupes on the same unwrapped URL).
 * Dropped from the port: the coverage-digest tone tallies and the negative
 * alert helpers — Press sends no email (the desk never acts externally).
 */

export interface FeedItem {
  title: string
  link: string
  /** ISO timestamp, or null when the feed didn't carry a parseable date. */
  publishedAt: string | null
  /** Outlet/site name when the feed declares one (RSS <source>, Atom source). */
  source: string
}

const ENTITY_MAP: Record<string, string> = {
  amp: '&',
  lt: '<',
  gt: '>',
  quot: '"',
  apos: "'",
  nbsp: ' ',
  /* Latin-1 + punctuation entities that news feeds actually carry — French
     coverage especially (é, è, à, ç, œ) and typographic quotes/dashes. */
  eacute: 'é',
  Eacute: 'É',
  egrave: 'è',
  ecirc: 'ê',
  euml: 'ë',
  agrave: 'à',
  acirc: 'â',
  auml: 'ä',
  icirc: 'î',
  iuml: 'ï',
  ocirc: 'ô',
  ouml: 'ö',
  ugrave: 'ù',
  ucirc: 'û',
  uuml: 'ü',
  ccedil: 'ç',
  oelig: 'œ',
  rsquo: '’',
  lsquo: '‘',
  ldquo: '“',
  rdquo: '”',
  hellip: '…',
  mdash: '—',
  ndash: '–',
  bull: '•',
  trade: '™',
  reg: '®',
  copy: '©',
}

export function decodeEntities(s: string): string {
  return s.replace(/&(#x[0-9a-f]+|#[0-9]+|\w+);/gi, (m, key: string) => {
    const k = key.toLowerCase()
    if (k.startsWith('#x') || k.startsWith('#')) {
      const n = parseInt(k.startsWith('#x') ? k.slice(2) : k.slice(1), k.startsWith('#x') ? 16 : 10)
      // A malformed numeric reference is text, never a parser crash.
      if (!Number.isFinite(n) || n < 0 || n > 0x10ffff || (n >= 0xd800 && n <= 0xdfff)) return m
      return String.fromCodePoint(n)
    }
    return ENTITY_MAP[key] ?? ENTITY_MAP[k] ?? m
  })
}

function stripTags(s: string): string {
  return s.replace(/<[^>]*>/g, '')
}

/** Pull a tag's text, tolerating CDATA wrappers and missing tags. */
function tagText(block: string, tag: string): string {
  const re = new RegExp(
    `<${tag}(?:\\s[^>]*)?>([\\s\\S]*?)</${tag}>`,
    'i',
  )
  const m = block.match(re)
  if (!m) return ''
  const inner = m[1].replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1')
  return decodeEntities(stripTags(inner)).trim()
}

/** Atom <link> carries the target in an href attribute. */
function atomLink(block: string): string {
  const alternates = [...block.matchAll(/<link\s[^>]*>/gi)]
    .map((m) => m[0])
    .filter((t) => !/rel=["']?(?!alternate)/i.test(t) || /rel=["']alternate["']?/i.test(t))
  const tag = alternates[0] ?? block.match(/<link\s[^>]*>/i)?.[0] ?? ''
  const href = tag.match(/href=["']([^"']+)["']/i)?.[1] ?? ''
  return decodeEntities(href).trim()
}

/**
 * Google Alerts wraps every link in a /url?rct=j&url=… redirect — store the
 * real destination so dedupe keys and "View" clicks point at the article.
 * Also unwraps the regional Google hosts (google.ca, google.fr, …).
 */
export function unwrapGoogleRedirect(link: string): string {
  let current = link
  // Google redirects can wrap another redirect; the core follows the same
  // small chain and stops at the first non-redirect.
  for (let depth = 0; depth < 3; depth++) {
    try {
      const u = new URL(current)
      if (
        !/^(?:www\.)?google\.[a-z]{2,3}(?:\.[a-z]{2})?\.?$/.test(u.hostname) ||
        u.pathname !== '/url'
      ) return current
      const target = u.searchParams.get('url') ?? u.searchParams.get('q')
      if (!target || !/^https?:\/\//i.test(target)) return current
      current = target
    } catch {
      return current
    }
  }
  return current
}

/** The mention address in the same canonical form as the core: redirects
    already unwrapped, credentials and literal IPs refused, scheme/host/default
    port normalized, trailing dot and slashes folded, fragments and tracking
    parameters dropped. Invalid or non-public addresses are no address. */
export function canonicalizeMentionUrl(input: string): string {
  try {
    const raw = input.trim()
    if (raw.length > 2000) return ''
    const u = new URL(raw)
    if (
      (u.protocol !== 'https:' && u.protocol !== 'http:') || u.username !== '' || u.password !== ''
    ) {
      return ''
    }
    let host = u.hostname.toLowerCase()
    if (host.startsWith('[') || /^\d+\.\d+\.\d+\.\d+$/.test(host)) return ''
    if (host.endsWith('.')) {
      host = host.replace(/\.+$/, '')
      u.hostname = host
    }
    if (host === '' || !host.includes('.')) return ''
    u.hash = ''
    const kept: [string, string][] = []
    for (const [key, value] of u.searchParams.entries()) {
      const k = key.toLowerCase()
      if (
        !k.startsWith('utm_') &&
        !['fbclid', 'gclid', 'mc_cid', 'mc_eid', 'ocid', 'cmpid', 'ref'].includes(k)
      ) kept.push([key, value])
    }
    u.search = ''
    for (const [key, value] of kept) u.searchParams.append(key, value)
    const out = u.toString()
    const end = out.indexOf('?') === -1 ? out.length : out.indexOf('?')
    return out.slice(0, end).replace(/\/+$/, '') + out.slice(end)
  } catch {
    return ''
  }
}

function toIso(raw: string): string | null {
  if (!raw) return null
  const t = Date.parse(raw)
  return Number.isNaN(t) ? null : new Date(t).toISOString()
}

/** Only canonical public http(s) values are real links — a feed can carry
   javascript:/data: hrefs that must never reach an href downstream. Anything
   else drops to linkless, where dedupe falls back to the title. */
function httpLink(link: string): string {
  return canonicalizeMentionUrl(link)
}

/** Channel/feed title — used as the mention's source fallback. */
function feedTitle(xml: string): string {
  return tagText(xml.slice(0, xml.search(/<(item|entry)[\s>]/i) + 1 || xml.length), 'title')
}

/** Tolerant RSS 2.0 + Atom parser. Returns newest-first order as published. */
export function parseFeedItems(xml: string): FeedItem[] {
  const channelTitle = feedTitle(xml)
  const items: FeedItem[] = []

  /* RSS 2.0 — a <guid> that is a permalink stands in when <link> is absent
     (some feeds only carry guid). Non-URL guids stay ignored. */
  for (const m of xml.matchAll(/<item[\s>]([\s\S]*?)<\/item>/gi)) {
    const block = m[1]
    const guid = tagText(block, 'guid')
    const link = tagText(block, 'link') || (/^https?:\/\//i.test(guid) ? guid : '')
    items.push({
      title: tagText(block, 'title'),
      link: httpLink(unwrapGoogleRedirect(link)),
      publishedAt: toIso(
        tagText(block, 'pubDate') || tagText(block, 'date') || tagText(block, 'dc:date'),
      ),
      source: tagText(block, 'source') ||
        hostnameOf(unwrapGoogleRedirect(link)) ||
        channelTitle,
    })
  }

  /* Atom — <id> is often the entry URL when no alternate <link> exists. */
  for (const m of xml.matchAll(/<entry[\s>]([\s\S]*?)<\/entry>/gi)) {
    const block = m[1]
    const id = tagText(block, 'id')
    const link = atomLink(block) || (/^https?:\/\//i.test(id) ? id : '')
    items.push({
      title: tagText(block, 'title'),
      link: httpLink(unwrapGoogleRedirect(link)),
      publishedAt: toIso(tagText(block, 'published') || tagText(block, 'updated')),
      source: tagText(block, 'source') ||
        hostnameOf(unwrapGoogleRedirect(link)) ||
        channelTitle,
    })
  }

  return items.filter((i) => i.title !== '' || i.link !== '')
}

function hostnameOf(link: string): string {
  try {
    return new URL(link).hostname.replace(/^www\./, '')
  } catch {
    return ''
  }
}

/** Dedupe one parsed batch against what the desk already stores — the
   read-then-insert half, with the unique index as the race backstop. A
   linked item keys on its URL (the pr_mentions unique index's key). A
   linkless item — no <link> and no URL-shaped guid — can't use that key,
   so it dedupes on its normalized title against the desk's linkless rows;
   an item with neither link nor title carries no key at all and drops. */
export function dedupeFeedItems(
  items: FeedItem[],
  known: { urls: Set<string>; linklessTitles: Set<string> },
): FeedItem[] {
  const seenUrls = new Set<string>()
  const seenTitles = new Set<string>()
  return items.filter((i) => {
    if (i.link !== '') {
      if (known.urls.has(i.link) || seenUrls.has(i.link)) return false
      seenUrls.add(i.link)
      return true
    }
    const key = i.title.trim().toLowerCase()
    if (key === '') return false
    if (known.linklessTitles.has(key) || seenTitles.has(key)) return false
    seenTitles.add(key)
    return true
  })
}

/* GEO answer classification — pure, ported from the portal's
   pr-geo-check/handlers.ts. The portal measured one fixed brand (Dutiva,
   dutiva.ca); Press measures each organization's own: its name, and the
   domain of its website (`press_orgs.website`, migration 0004).

     cited      the answer carries the organization's domain
     mentioned  the name appears as a word, without the domain
     absent     neither

   Directional by design: what one configured model says from its own
   knowledge, not what any assistant shows a particular person (DESK.md). */

export type GeoResult = 'cited' | 'mentioned' | 'absent'

function escapeRe(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

export function classifyGeoAnswer(
  answer: string,
  opts: { domains: string[]; brands: string[] },
): GeoResult {
  for (const domain of opts.domains) {
    if (domain === '') continue
    // Bounded both ends: "maple.cafe" or "notmaple.ca" don't cite maple.ca.
    const re = new RegExp(`\\b${escapeRe(domain.toLowerCase())}\\b`, 'i')
    if (re.test(answer)) return 'cited'
  }
  for (const brand of opts.brands) {
    if (brand.trim() === '') continue
    // A lookalike hostname ("maple.careers") is not a mention of the name.
    const re = new RegExp(`(?<![\\w.])${escapeRe(brand.trim())}(?!\\w|\\.\\w)`, 'i')
    if (re.test(answer)) return 'mentioned'
  }
  return 'absent'
}

/** The organization's footprint: its name, and its site's bare domain. */
export function brandFootprint(
  org: { name: string; website: string },
): { domains: string[]; brands: string[] } {
  let domain = ''
  try {
    if (org.website) domain = new URL(org.website).hostname.toLowerCase().replace(/^www\./, '')
  } catch { /* no usable site: cited can't be told from mentioned */ }
  return { domains: domain ? [domain] : [], brands: org.name.trim() ? [org.name.trim()] : [] }
}

/** The first ~220 characters, whitespace collapsed: the machine note. */
export function answerExcerpt(answer: string, max = 220): string {
  const flat = answer.replace(/\s+/g, ' ').trim()
  return flat.length <= max ? flat : `${flat.slice(0, max - 1).trimEnd()}…`
}

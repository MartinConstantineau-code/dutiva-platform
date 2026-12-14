/* The newsroom's pages: data in, HTML strings out (NEWSROOM.md). Pure — no
   fetch, no clock, no environment — so the same module renders on Vercel's
   Edge runtime and under `deno test`.

   Every value from the database is text: escaped on the way out, bodies
   split into paragraphs at blank lines and line breaks. No HTML from the
   database is trusted, ever. The page carries no script but its JSON-LD data
   block, no font, no form, no tracking. */

export type Lang = 'en' | 'fr'

export interface NewsroomOrg {
  name: string
  slug: string
  newsroomEmail: string
}

export interface NewsroomRelease {
  slug: string
  titleEn: string
  titleFr: string
  bodyEn: string
  bodyFr: string
  /** UTC ISO instant, as the database sends it. */
  publishedAt: string
}

export interface NewsroomAsset {
  kind: string
  title: string
  bodyEn: string
  bodyFr: string
  storageKey: string | null
  /** The public press-file address the handler builds for a stored file. */
  fileUrl?: string | null
}

export interface Newsroom {
  org: NewsroomOrg
  releases: NewsroomRelease[]
  assets: NewsroomAsset[]
}

export interface NewsroomReleasePage {
  org: NewsroomOrg
  release: NewsroomRelease
}

export const ORIGIN = 'https://press.dutiva.ca'
/** Datelines are read in Eastern time until an organization can set its own. */
export const DATELINE_TIME_ZONE = 'America/Toronto'

const other = (lang: Lang): Lang => (lang === 'en' ? 'fr' : 'en')
const locale = (lang: Lang) => (lang === 'en' ? 'en-CA' : 'fr-CA')

// ── Addresses ────────────────────────────────────────────────────────────────

export function indexPath(lang: Lang, org: string): string {
  const o = encodeURIComponent(org)
  return lang === 'en' ? `/newsroom/${o}` : `/fr/salle-de-presse/${o}`
}

export function releasePath(lang: Lang, org: string, release: string): string {
  return `${indexPath(lang, org)}/${encodeURIComponent(release)}`
}

// ── Words ────────────────────────────────────────────────────────────────────
// [FR self-authored] Every French string below is the desk's own, not a
// ported catalogue entry: review with the French list.

const words = {
  en: {
    newsroomOf: (org: string) => `${org} newsroom`,
    indexDescription: (org: string) => `News releases and press kit from ${org}.`,
    releases: 'News releases',
    noReleases: 'No releases are published yet.',
    kit: 'Press kit',
    contact: 'Media contact:',
    switchTo: 'Français',
    allReleases: (org: string) => `All releases from ${org}`,
    onlyIn: 'This release is available in French.',
    onlyInLink: 'Lire le communiqué en français',
    listOnlyIn: 'In French',
    kitOnlyIn: 'Available in French:',
    downloadFactSheet: 'Open the fact sheet (PDF)',
    footer: "Published with Dutiva Press. Releases are the organization's own words.",
    kinds: { boilerplate: 'About', fact_sheet: 'Fact sheet', other: 'More' } as Record<
      string,
      string
    >,
    notFoundTitle: 'Not found',
    notFound: 'Nothing is published at this address.',
    errorTitle: 'Unavailable',
    error: 'This newsroom cannot be shown right now. Please try again in a few minutes.',
  },
  fr: {
    newsroomOf: (org: string) => `Salle de presse de ${org}`,
    indexDescription: (org: string) => `Communiqués et dossier de presse de ${org}.`,
    releases: 'Communiqués',
    noReleases: 'Aucun communiqué n’est encore publié.',
    kit: 'Dossier de presse',
    contact: 'Relations avec les médias\u00a0:',
    switchTo: 'English',
    allReleases: (org: string) => `Tous les communiqués de ${org}`,
    onlyIn: 'Ce communiqué est offert en anglais.',
    onlyInLink: 'Read the release in English',
    listOnlyIn: 'En anglais',
    kitOnlyIn: 'Offert en anglais\u00a0:',
    downloadFactSheet: 'Ouvrir la fiche d’information (PDF)',
    footer:
      'Publié avec Dutiva Press. Les communiqués sont ceux de l’organisation, dans ses propres mots.',
    kinds: {
      boilerplate: 'À propos',
      fact_sheet: 'Fiche d’information',
      other: 'Autres renseignements',
    } as Record<string, string>,
    notFoundTitle: 'Page introuvable',
    notFound: 'Rien n’est publié à cette adresse.',
    errorTitle: 'Indisponible',
    error:
      'Cette salle de presse ne peut pas être affichée pour l’instant. Veuillez réessayer dans quelques minutes.',
  },
} as const

// ── Escaping ─────────────────────────────────────────────────────────────────

export function escapeHtml(value: string): string {
  return value.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`)
}

/** JSON for a `<script type="application/ld+json">` block: nothing in it can
    close the element or open a comment. */
export function jsonForScript(value: unknown): string {
  return JSON.stringify(value)
    .replace(/</g, '\\u003c')
    .replace(/>/g, '\\u003e')
    .replace(/&/g, '\\u0026')
    .replace(/\u2028/g, '\\u2028')
    .replace(/\u2029/g, '\\u2029')
}

/** A body as paragraphs: a blank line starts one, a single break stays a break. */
export function paragraphs(body: string): string {
  return body
    .replace(/\r\n?/g, '\n')
    .split(/\n[ \t]*\n+/)
    .map((p) => p.trim())
    .filter((p) => p.length > 0)
    .map((p) => `<p>${p.split('\n').map(escapeHtml).join('<br>')}</p>`)
    .join('\n')
}

const EMAIL = /^[A-Za-z0-9._%+-]+@[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/

// ── Dates ────────────────────────────────────────────────────────────────────

export function formatDate(iso: string, lang: Lang): string {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return ''
  return new Intl.DateTimeFormat(locale(lang), {
    year: 'numeric',
    month: 'long',
    day: 'numeric',
    timeZone: DATELINE_TIME_ZONE,
  }).format(d)
}

// ── A release's languages ────────────────────────────────────────────────────

export function titleOf(r: NewsroomRelease, lang: Lang): string {
  return (lang === 'en' ? r.titleEn : r.titleFr).trim()
}

function bodyOf(r: NewsroomRelease, lang: Lang): string {
  return lang === 'en' ? r.bodyEn : r.bodyFr
}

/** A release is in a language when it has a headline in it. */
export function hasLang(r: NewsroomRelease, lang: Lang): boolean {
  return titleOf(r, lang).length > 0
}

function summary(text: string, max = 160): string {
  const flat = text.replace(/\s+/g, ' ').trim()
  if (flat.length <= max) return flat
  const cut = flat.slice(0, max - 1)
  const space = cut.lastIndexOf(' ')
  return `${(space > 80 ? cut.slice(0, space) : cut).trimEnd()}…`
}

// ── The page shell ───────────────────────────────────────────────────────────

interface Head {
  lang: Lang
  title: string
  description: string
  /** Absolute. */
  canonical: string
  /** Absolute, per language; `x-default` goes to English when it is there. */
  alternates: Partial<Record<Lang, string>>
  ogType: 'website' | 'article'
  siteName: string
  publishedAt?: string
  noindex?: boolean
  jsonLd?: unknown
}

/* Colours: the shared Dutiva palette's light and dark rungs
   (dutiva-platform packages/dutiva_design/tokens/dutiva.json: floor, text1,
   text2, text3, signal, line), copied here because the page carries no
   stylesheet. Each text colour holds at least 4.5:1 on its floor. */
const STYLE = `
:root{color-scheme:light dark;--floor:#FDF8EC;--text1:#18233A;--text2:#3D4A63;--text3:#5C667B;--signal:#27573A;--line:#E2D9C4}
@media (prefers-color-scheme:dark){:root{--floor:#0F1B14;--text1:#F1EAD6;--text2:#D6DCCB;--text3:#A9B3A6;--signal:#7FBF9A;--line:#2A3D30}}
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%;text-size-adjust:100%}
body{margin:0;background:var(--floor);color:var(--text1);font:1.0625rem/1.6 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
.page{max-width:42rem;margin:0 auto;padding:1.25rem 1rem 3rem}
header{display:flex;flex-wrap:wrap;gap:.5rem 1rem;align-items:baseline;justify-content:space-between;border-bottom:1px solid var(--line);padding-bottom:.75rem;margin-bottom:1.5rem}
header .org{font-weight:600;color:var(--text1);text-decoration:none}
a{color:var(--signal);text-underline-offset:.15em}
a:focus-visible{outline:2px solid var(--signal);outline-offset:2px}
h1{font-size:1.75rem;line-height:1.25;margin:0 0 .5rem}
h2{font-size:1.25rem;margin:2rem 0 .75rem}
h3{font-size:1.0625rem;margin:1.25rem 0 .25rem}
.dateline,.meta{color:var(--text2);font-size:.9375rem;margin:0 0 1.25rem}
.notice{border-left:3px solid var(--signal);padding:.5rem .75rem;margin:1rem 0;color:var(--text1)}
ul.releases{list-style:none;margin:0;padding:0}
ul.releases li{padding:.75rem 0;border-bottom:1px solid var(--line)}
ul.releases time,.tag{display:block;color:var(--text2);font-size:.875rem;font-variant-numeric:tabular-nums}
.kit-image{max-width:min(100%,24rem);height:auto;border:1px solid var(--line);border-radius:.5rem;background:#fff}
footer{margin-top:3rem;padding-top:.75rem;border-top:1px solid var(--line);color:var(--text3);font-size:.875rem}
`.trim()

function shell(head: Head, header: string, main: string): string {
  const w = words[head.lang]
  const links: string[] = [`<link rel="canonical" href="${escapeHtml(head.canonical)}">`]
  for (const l of ['en', 'fr'] as const) {
    const href = head.alternates[l]
    if (href) {
      links.push(`<link rel="alternate" hreflang="${l}" href="${escapeHtml(href)}">`)
    }
  }
  const xDefault = head.alternates.en ?? head.alternates.fr
  if (xDefault) {
    links.push(`<link rel="alternate" hreflang="x-default" href="${escapeHtml(xDefault)}">`)
  }
  const og = [
    ['og:type', head.ogType],
    ['og:title', head.title],
    ['og:description', head.description],
    ['og:url', head.canonical],
    ['og:site_name', head.siteName],
    ['og:locale', head.lang === 'en' ? 'en_CA' : 'fr_CA'],
  ]
  if (head.alternates[other(head.lang)]) {
    og.push(['og:locale:alternate', head.lang === 'en' ? 'fr_CA' : 'en_CA'])
  }
  if (head.publishedAt) og.push(['article:published_time', head.publishedAt])
  const meta = og.map(([p, c]) => `<meta property="${p}" content="${escapeHtml(c)}">`)
  const ld = head.jsonLd === undefined
    ? ''
    : `\n<script type="application/ld+json">${jsonForScript(head.jsonLd)}</script>`
  return `<!doctype html>
<html lang="${locale(head.lang)}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeHtml(head.title)}</title>
<meta name="description" content="${escapeHtml(head.description)}">
${head.noindex ? '<meta name="robots" content="noindex">\n' : ''}${links.join('\n')}
${meta.join('\n')}
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>${STYLE}</style>${ld}
</head>
<body>
<div class="page">
${header}
<main>
${main}
</main>
<footer><p>${escapeHtml(w.footer)}</p></footer>
</div>
</body>
</html>
`
}

function pageHeader(lang: Lang, org: NewsroomOrg, switchHref?: string): string {
  const w = words[lang]
  const sw = switchHref
    ? `<a href="${escapeHtml(switchHref)}" hreflang="${other(lang)}" lang="${
      locale(other(lang))
    }">${escapeHtml(w.switchTo)}</a>`
    : ''
  return `<header><a class="org" href="${escapeHtml(indexPath(lang, org.slug))}">${
    escapeHtml(w.newsroomOf(org.name))
  }</a>${sw}</header>`
}

function contactLine(lang: Lang, org: NewsroomOrg): string {
  const email = org.newsroomEmail.trim()
  if (!EMAIL.test(email)) return ''
  const at = email.indexOf('@')
  const href = `mailto:${encodeURIComponent(email.slice(0, at))}@${email.slice(at + 1)}`
  const e = escapeHtml(email)
  return `<p class="meta">${escapeHtml(words[lang].contact)} <a href="${
    escapeHtml(href)
  }">${e}</a></p>`
}

// ── The index ────────────────────────────────────────────────────────────────

function releaseItem(lang: Lang, org: NewsroomOrg, r: NewsroomRelease): string {
  const date = `<time datetime="${escapeHtml(r.publishedAt)}">${
    escapeHtml(formatDate(r.publishedAt, lang))
  }</time>`
  if (hasLang(r, lang)) {
    return `<li>${date}<a href="${escapeHtml(releasePath(lang, org.slug, r.slug))}">${
      escapeHtml(titleOf(r, lang))
    }</a></li>`
  }
  const o = other(lang)
  const title = titleOf(r, o) || r.slug
  return `<li>${date}<span class="tag">${escapeHtml(words[lang].listOnlyIn)}</span><a href="${
    escapeHtml(releasePath(o, org.slug, r.slug))
  }" hreflang="${o}" lang="${locale(o)}">${escapeHtml(title)}</a></li>`
}

function kitItem(lang: Lang, a: NewsroomAsset): string {
  const mine = (lang === 'en' ? a.bodyEn : a.bodyFr).trim()
  const theirs = (lang === 'en' ? a.bodyFr : a.bodyEn).trim()
  const label = a.title.trim() || words[lang].kinds[a.kind] || words[lang].kinds.other
  const file = a.fileUrl
    ? a.kind === 'logo' || a.kind === 'photo'
      ? `<p><img class="kit-image" src="${escapeHtml(a.fileUrl)}" alt="${
        escapeHtml(label)
      }" loading="lazy"></p>`
      : a.kind === 'fact_sheet'
      ? `<p><a href="${escapeHtml(a.fileUrl)}">${escapeHtml(words[lang].downloadFactSheet)}</a></p>`
      : ''
    : ''
  let text = ''
  if (mine) {
    text = paragraphs(mine)
  } else if (theirs) {
    const o = other(lang)
    text = `<p class="notice">${escapeHtml(words[lang].kitOnlyIn)}</p>
<div lang="${locale(o)}">${paragraphs(theirs)}</div>`
  }
  if (!file && !text) return ''
  return `<section><h3>${escapeHtml(label)}</h3>
${[file, text].filter((s) => s).join('\n')}</section>`
}

export function renderIndex(n: Newsroom, lang: Lang): string {
  const w = words[lang]
  const { org } = n
  const self = ORIGIN + indexPath(lang, org.slug)
  const alt = ORIGIN + indexPath(other(lang), org.slug)
  const list = n.releases.length
    ? `<ul class="releases">\n${n.releases.map((r) => releaseItem(lang, org, r)).join('\n')}\n</ul>`
    : `<p>${escapeHtml(w.noReleases)}</p>`
  const kit = n.assets.map((a) => kitItem(lang, a)).filter((s) => s).join('\n')
  const main = [
    `<h1>${escapeHtml(w.newsroomOf(org.name))}</h1>`,
    contactLine(lang, org),
    `<h2>${escapeHtml(w.releases)}</h2>`,
    list,
    kit ? `<h2>${escapeHtml(w.kit)}</h2>\n${kit}` : '',
  ].filter((s) => s).join('\n')
  return shell(
    {
      lang,
      title: w.newsroomOf(org.name),
      description: w.indexDescription(org.name),
      canonical: self,
      alternates: lang === 'en' ? { en: self, fr: alt } : { en: alt, fr: self },
      ogType: 'website',
      siteName: w.newsroomOf(org.name),
    },
    pageHeader(lang, org, indexPath(other(lang), org.slug)),
    main,
  )
}

// ── One release ──────────────────────────────────────────────────────────────

export function renderRelease(p: NewsroomReleasePage, lang: Lang): string {
  const w = words[lang]
  const { org, release: r } = p
  const o = other(lang)
  const self = ORIGIN + releasePath(lang, org.slug, r.slug)
  const alternates: Partial<Record<Lang, string>> = {}
  for (const l of ['en', 'fr'] as const) {
    if (hasLang(r, l)) alternates[l] = ORIGIN + releasePath(l, org.slug, r.slug)
  }
  const back = `<p class="meta"><a href="${escapeHtml(indexPath(lang, org.slug))}">${
    escapeHtml(w.allReleases(org.name))
  }</a></p>`
  const switchHref = hasLang(r, o) ? releasePath(o, org.slug, r.slug) : undefined

  if (!hasLang(r, lang) && hasLang(r, o)) {
    // Never silent mixing: say which language it is in, and link there.
    const theirs = titleOf(r, o)
    const main = [
      `<h1 lang="${locale(o)}">${escapeHtml(theirs)}</h1>`,
      `<p class="notice">${escapeHtml(w.onlyIn)} <a href="${
        escapeHtml(releasePath(o, org.slug, r.slug))
      }" hreflang="${o}" lang="${locale(o)}">${escapeHtml(w.onlyInLink)}</a></p>`,
      back,
    ].join('\n')
    return shell(
      {
        lang,
        title: `${theirs} | ${w.newsroomOf(org.name)}`,
        description: w.onlyIn,
        canonical: self,
        alternates,
        ogType: 'article',
        siteName: w.newsroomOf(org.name),
        noindex: true,
      },
      pageHeader(lang, org, switchHref),
      main,
    )
  }

  const headline = titleOf(r, lang) || r.slug
  const body = bodyOf(r, lang)
  const date = formatDate(r.publishedAt, lang)
  const main = [
    '<article>',
    `<h1>${escapeHtml(headline)}</h1>`,
    `<p class="dateline"><time datetime="${escapeHtml(r.publishedAt)}">${
      escapeHtml(date)
    }</time></p>`,
    paragraphs(body),
    '</article>',
    contactLine(lang, org),
    back,
  ].filter((s) => s).join('\n')
  return shell(
    {
      lang,
      title: `${headline} | ${w.newsroomOf(org.name)}`,
      description: summary(body) || headline,
      canonical: self,
      alternates,
      ogType: 'article',
      siteName: w.newsroomOf(org.name),
      publishedAt: r.publishedAt,
      jsonLd: {
        '@context': 'https://schema.org',
        '@type': 'NewsArticle',
        headline,
        datePublished: r.publishedAt,
        inLanguage: locale(lang),
        url: self,
        mainEntityOfPage: self,
        publisher: { '@type': 'Organization', name: org.name },
      },
    },
    pageHeader(lang, org, switchHref),
    main,
  )
}

// ── Refusals ─────────────────────────────────────────────────────────────────

/** One body for every 404: an unknown address and an unpublished one look the same. */
export function renderNotFound(lang: Lang): string {
  return renderPlain(lang, words[lang].notFoundTitle, words[lang].notFound)
}

export function renderUnavailable(lang: Lang): string {
  return renderPlain(lang, words[lang].errorTitle, words[lang].error)
}

function renderPlain(lang: Lang, title: string, text: string): string {
  return `<!doctype html>
<html lang="${locale(lang)}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>${escapeHtml(title)}</title>
<style>${STYLE}</style>
</head>
<body>
<div class="page">
<main>
<h1>${escapeHtml(title)}</h1>
<p>${escapeHtml(text)}</p>
</main>
<footer><p>${escapeHtml(words[lang].footer)}</p></footer>
</div>
</body>
</html>
`
}

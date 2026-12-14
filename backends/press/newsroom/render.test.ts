import {
  assert,
  assertEquals,
  assertMatch,
  assertNotMatch,
  assertStringIncludes,
} from '@std/assert'
import {
  escapeHtml,
  formatDate,
  jsonForScript,
  type Newsroom,
  type NewsroomRelease,
  paragraphs,
  renderIndex,
  renderNotFound,
  renderRelease,
} from './render.ts'

const org = { name: 'Érable & Cie', slug: 'erable-cie', newsroomEmail: 'press@erable.example' }

const both: NewsroomRelease = {
  slug: 'launch',
  titleEn: 'We launch',
  titleFr: 'Nous lançons',
  bodyEn: 'First paragraph.\nSame paragraph.\n\nSecond paragraph.',
  bodyFr: 'Premier paragraphe.\n\nDeuxième.',
  publishedAt: '2026-11-20T15:00:00Z',
}
const englishOnly: NewsroomRelease = {
  slug: 'older',
  titleEn: 'Older news',
  titleFr: '',
  bodyEn: 'Only English.',
  bodyFr: '',
  publishedAt: '2026-11-02T15:00:00Z',
}

const newsroom: Newsroom = {
  org,
  releases: [both, englishOnly],
  assets: [
    {
      kind: 'boilerplate',
      title: 'About',
      bodyEn: 'About us.',
      bodyFr: 'À propos.',
      storageKey: null,
    },
    {
      kind: 'fact_sheet',
      title: '',
      bodyEn: 'Facts.',
      bodyFr: '',
      storageKey: 'org/facts.pdf',
      fileUrl: 'https://press-project.supabase.co/functions/v1/press-file?key=facts',
    },
    {
      kind: 'logo',
      title: 'Logo',
      bodyEn: '',
      bodyFr: '',
      storageKey: 'org/logo.png',
      fileUrl: 'https://press-project.supabase.co/functions/v1/press-file?key=logo',
    },
  ],
}

function jsonLd(html: string): Record<string, unknown> {
  const m = html.match(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/)
  assert(m, 'a JSON-LD block')
  return JSON.parse(m[1])
}

function links(html: string): string[] {
  return [...html.matchAll(/<link rel="(?:canonical|alternate)"[^>]*>/g)].map((m) => m[0])
}

Deno.test('escapeHtml leaves no markup', () => {
  assertEquals(
    escapeHtml(`<a href="x">'&'</a>`),
    '&#60;a href=&#34;x&#34;&#62;&#39;&#38;&#39;&#60;/a&#62;',
  )
})

Deno.test('a <script> title renders inert everywhere', () => {
  const evil: NewsroomRelease = {
    ...both,
    titleEn: '<script>alert(1)</script>',
    bodyEn: '<img src=x onerror=alert(1)>\n\n</script><script>alert(2)</script>',
  }
  const evilOrg = { ...org, name: '"><script>alert(3)</script>' }
  for (
    const page of [
      renderRelease({ org: evilOrg, release: evil }, 'en'),
      renderIndex({ org: evilOrg, releases: [evil], assets: [] }, 'en'),
    ]
  ) {
    // The only script element is the JSON-LD data block.
    const scripts = [...page.matchAll(/<script\b[^>]*>/g)].map((m) => m[0])
    assert(scripts.every((s) => s === '<script type="application/ld+json">'), scripts.join())
    assertNotMatch(page, /<script>alert/)
    assertNotMatch(page, /<img/)
    assertStringIncludes(page, '&#60;script&#62;alert(1)&#60;/script&#62;')
  }
  const ld = renderRelease({ org: evilOrg, release: evil }, 'en')
  const block = ld.match(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/)![1]
  assertNotMatch(block, /</)
  assertEquals(jsonLd(ld).headline, '<script>alert(1)</script>')
})

Deno.test('jsonForScript cannot close its element', () => {
  const out = jsonForScript({ a: '</script><!--', b: '\u2028' })
  assertNotMatch(out, /[<>&\u2028]/)
  assertEquals(JSON.parse(out), { a: '</script><!--', b: '\u2028' })
})

Deno.test('bodies become paragraphs from line breaks', () => {
  assertEquals(
    paragraphs('One.\nStill one.\n\n\nTwo <b>.\r\n\r\nThree.'),
    '<p>One.<br>Still one.</p>\n<p>Two &#60;b&#62;.</p>\n<p>Three.</p>',
  )
  assertEquals(paragraphs('  \n\n '), '')
})

Deno.test('dates are long-form per language', () => {
  assertEquals(formatDate('2026-11-20T15:00:00Z', 'en'), 'November 20, 2026')
  assertEquals(formatDate('2026-11-20T15:00:00Z', 'fr'), '20 novembre 2026')
  // Late evening in Toronto is still that day there.
  assertEquals(formatDate('2026-11-21T03:00:00Z', 'en'), 'November 20, 2026')
})

Deno.test('a release page: lang, title, description, canonical, hreflang, Open Graph', () => {
  const en = renderRelease({ org, release: both }, 'en')
  assertStringIncludes(en, '<html lang="en-CA">')
  assertStringIncludes(en, '<title>We launch | Érable &#38; Cie newsroom</title>')
  assertStringIncludes(
    en,
    '<meta name="description" content="First paragraph. Same paragraph. Second paragraph.">',
  )
  assertEquals(links(en), [
    '<link rel="canonical" href="https://press.dutiva.ca/newsroom/erable-cie/launch">',
    '<link rel="alternate" hreflang="en" href="https://press.dutiva.ca/newsroom/erable-cie/launch">',
    '<link rel="alternate" hreflang="fr" href="https://press.dutiva.ca/fr/salle-de-presse/erable-cie/launch">',
    '<link rel="alternate" hreflang="x-default" href="https://press.dutiva.ca/newsroom/erable-cie/launch">',
  ])
  assertStringIncludes(en, '<meta property="og:type" content="article">')
  assertStringIncludes(en, '<meta property="og:locale" content="en_CA">')
  assertStringIncludes(en, '<meta property="og:locale:alternate" content="fr_CA">')
  assertStringIncludes(
    en,
    '<meta property="article:published_time" content="2026-11-20T15:00:00Z">',
  )
  assertStringIncludes(en, '<p>First paragraph.<br>Same paragraph.</p>')
  assertStringIncludes(en, 'November 20, 2026')
  assertStringIncludes(en, '<a href="mailto:press@erable.example">press@erable.example</a>')
  assertNotMatch(en, /Nous lançons<\/h1>/)
  assertNotMatch(en, /noindex/)

  const fr = renderRelease({ org, release: both }, 'fr')
  assertStringIncludes(fr, '<html lang="fr-CA">')
  assertStringIncludes(fr, '<h1>Nous lançons</h1>')
  assertStringIncludes(fr, '20 novembre 2026')
  assertStringIncludes(
    fr,
    '<link rel="canonical" href="https://press.dutiva.ca/fr/salle-de-presse/erable-cie/launch">',
  )
  assertStringIncludes(fr, 'Publié avec Dutiva Press.')
  assertNotMatch(fr, /First paragraph/)
})

Deno.test('NewsArticle JSON-LD is valid and complete', () => {
  const ld = jsonLd(renderRelease({ org, release: both }, 'fr'))
  assertEquals(ld, {
    '@context': 'https://schema.org',
    '@type': 'NewsArticle',
    headline: 'Nous lançons',
    datePublished: '2026-11-20T15:00:00Z',
    inLanguage: 'fr-CA',
    url: 'https://press.dutiva.ca/fr/salle-de-presse/erable-cie/launch',
    mainEntityOfPage: 'https://press.dutiva.ca/fr/salle-de-presse/erable-cie/launch',
    publisher: { '@type': 'Organization', name: 'Érable & Cie' },
  })
})

Deno.test('a release missing the page language says so and links the other, never mixing', () => {
  const fr = renderRelease({ org, release: englishOnly }, 'fr')
  assertStringIncludes(fr, 'Ce communiqué est offert en anglais.')
  assertStringIncludes(fr, 'href="/newsroom/erable-cie/older" hreflang="en" lang="en-CA"')
  assertStringIncludes(fr, '<h1 lang="en-CA">Older news</h1>')
  assertNotMatch(fr, /Only English/)
  assertStringIncludes(fr, '<meta name="robots" content="noindex">')
  assertNotMatch(fr, /application\/ld\+json/)
  // Alternates name only the language it is in.
  assertEquals(links(fr).slice(1), [
    '<link rel="alternate" hreflang="en" href="https://press.dutiva.ca/newsroom/erable-cie/older">',
    '<link rel="alternate" hreflang="x-default" href="https://press.dutiva.ca/newsroom/erable-cie/older">',
  ])

  const en = renderRelease({ org, release: englishOnly }, 'en')
  assertStringIncludes(en, 'Only English.')
  assertNotMatch(en, /Français/) // no switch to a page that is only a notice
  assertNotMatch(en, /hreflang="fr"/)
})

Deno.test('the index: releases newest first with dates, the kit, the contact, public files', () => {
  const en = renderIndex(newsroom, 'en')
  assertStringIncludes(en, '<title>Érable &#38; Cie newsroom</title>')
  assertStringIncludes(
    en,
    '<meta name="description" content="News releases and press kit from Érable &#38; Cie.">',
  )
  assertEquals(links(en), [
    '<link rel="canonical" href="https://press.dutiva.ca/newsroom/erable-cie">',
    '<link rel="alternate" hreflang="en" href="https://press.dutiva.ca/newsroom/erable-cie">',
    '<link rel="alternate" hreflang="fr" href="https://press.dutiva.ca/fr/salle-de-presse/erable-cie">',
    '<link rel="alternate" hreflang="x-default" href="https://press.dutiva.ca/newsroom/erable-cie">',
  ])
  assert(en.indexOf('We launch') < en.indexOf('Older news'))
  assertStringIncludes(en, '<time datetime="2026-11-20T15:00:00Z">November 20, 2026</time>')
  assertStringIncludes(en, '<a href="/newsroom/erable-cie/launch">We launch</a>')
  assertStringIncludes(en, '<h2>Press kit</h2>')
  assertStringIncludes(en, '<h3>About</h3>\n<p>About us.</p>')
  assertStringIncludes(en, '<h3>Fact sheet</h3>')
  assertStringIncludes(
    en,
    '<img class="kit-image" src="https://press-project.supabase.co/functions/v1/press-file?key=logo" alt="Logo" loading="lazy">',
  )
  assertStringIncludes(
    en,
    '<a href="https://press-project.supabase.co/functions/v1/press-file?key=facts">Open the fact sheet (PDF)</a>',
  )
  assertStringIncludes(en, 'mailto:press@erable.example')
  assertStringIncludes(en, '<meta property="og:type" content="website">')
  assertNotMatch(en, /application\/ld\+json/)

  const fr = renderIndex(newsroom, 'fr')
  assertStringIncludes(fr, '<title>Salle de presse de Érable &#38; Cie</title>')
  assertStringIncludes(fr, '<a href="/fr/salle-de-presse/erable-cie/launch">Nous lançons</a>')
  // The English-only release is listed as English, linking to its English page.
  assertMatch(
    fr,
    /En anglais<\/span><a href="\/newsroom\/erable-cie\/older" hreflang="en" lang="en-CA">Older news<\/a>/,
  )
  // The fact sheet is English only: labelled, marked, not passed off as French.
  assertStringIncludes(fr, 'Offert en anglais\u00a0:</p>\n<div lang="en-CA"><p>Facts.</p></div>')
  assertStringIncludes(fr, 'Relations avec les médias\u00a0:')
})

Deno.test('the index with no releases says so', () => {
  const page = renderIndex({ ...newsroom, releases: [] }, 'en')
  assertStringIncludes(page, 'No releases are published yet.')
})

Deno.test('a contact that is not an address is not rendered', () => {
  const page = renderIndex(
    { ...newsroom, org: { ...org, newsroomEmail: 'javascript:alert(1)' } },
    'en',
  )
  assertNotMatch(page, /mailto:|javascript:/)
  assertNotMatch(renderIndex({ ...newsroom, org: { ...org, newsroomEmail: '' } }, 'en'), /mailto:/)
})

Deno.test('a percent in a contact address cannot become a mail header', () => {
  const page = renderIndex(
    { ...newsroom, org: { ...org, newsroomEmail: 'press%3Fsubject%3Dx@erable.example' } },
    'en',
  )
  assertStringIncludes(page, 'href="mailto:press%253Fsubject%253Dx@erable.example"')
  assertStringIncludes(page, '>press%3Fsubject%3Dx@erable.example</a>')
})

Deno.test('pages load no scripts, styles, forms or emoji', () => {
  for (
    const page of [
      renderIndex(newsroom, 'en'),
      renderRelease({ org, release: both }, 'fr'),
      renderNotFound('en'),
    ]
  ) {
    assertNotMatch(
      page,
      /<script\s+src|<link rel="(?:stylesheet|preload|preconnect)"|<iframe|<form/,
    )
    assertNotMatch(page, /\p{Extended_Pictographic}/u)
    assertStringIncludes(
      page,
      '<meta name="viewport" content="width=device-width, initial-scale=1">',
    )
    assertStringIncludes(page, 'prefers-color-scheme:dark')
  }
})

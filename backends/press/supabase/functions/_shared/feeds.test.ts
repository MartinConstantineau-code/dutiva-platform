/* Ported from the portal's pr-mentions-feed.test.ts (the digest and alert helpers it covered are not ported: Press sends no email). */
import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  canonicalizeMentionUrl,
  decodeEntities,
  dedupeFeedItems,
  parseFeedItems,
  unwrapGoogleRedirect,
} from './feeds.ts'

describe('decodeEntities', () => {
  it('decodes named and numeric entities', () => {
    expect(decodeEntities('Caf&eacute; &amp; Co &#8212; fine')).toBe('Café & Co — fine')
    expect(decodeEntities('&#x27;quoted&#x27;')).toBe("'quoted'")
  })

  it('leaves unknown entities alone', () => {
    expect(decodeEntities('a &bogus; b')).toBe('a &bogus; b')
  })

  it('leaves malformed and out-of-range numeric entities as text instead of throwing', () => {
    expect(decodeEntities('a &#999999999999999999999; b')).toBe('a &#999999999999999999999; b')
    expect(decodeEntities('a &#x110000; b')).toBe('a &#x110000; b')
    expect(decodeEntities('a &#55296; b')).toBe('a &#55296; b')
    expect(decodeEntities('a &#123abc; b')).toBe('a &#123abc; b')
  })
})

describe('canonicalizeMentionUrl', () => {
  it('matches the core canonical form', () => {
    expect(canonicalizeMentionUrl('HTTPS://Gazette.ca.:443/a//?utm_source=x&id=7#top')).toBe(
      'https://gazette.ca/a?id=7',
    )
  })

  it('refuses credentials and literal IP addresses', () => {
    for (
      const bad of [
        `https://user:${'secret'}@gazette.ca/a`,
        'https://127.0.0.1/a',
        'https://[::1]/a',
      ]
    ) {
      expect(canonicalizeMentionUrl(bad)).toBe('')
    }
  })

  it('refuses an overlong address as the core does', () => {
    expect(canonicalizeMentionUrl(`https://gazette.ca/${'a'.repeat(2000)}`)).toBe('')
  })
})

describe('unwrapGoogleRedirect', () => {
  it('extracts the real target from a Google redirect link', () => {
    expect(
      unwrapGoogleRedirect(
        'https://www.google.com/url?rct=j&sa=t&url=https%3A%2F%2Fexample.com%2Fstory&ct=ga',
      ),
    ).toBe('https://example.com/story')
  })

  it('unwraps a nested redirect chain as the core does', () => {
    const inner = 'https://google.ca/url?q=' + encodeURIComponent('https://news.example/story')
    const outer = 'https://www.google.com/url?url=' + encodeURIComponent(inner)
    expect(unwrapGoogleRedirect(outer)).toBe('https://news.example/story')
  })

  it('returns ordinary links unchanged', () => {
    expect(unwrapGoogleRedirect('https://cbc.ca/news/x')).toBe('https://cbc.ca/news/x')
    expect(unwrapGoogleRedirect('not a url')).toBe('not a url')
  })
})

describe('parseFeedItems', () => {
  it('parses an RSS 2.0 feed with CDATA and entities', () => {
    const xml = `<?xml version="1.0"?>
      <rss version="2.0"><channel>
        <title>Dutiva alerts</title>
        <item>
          <title><![CDATA[HR firm <b>Dutiva</b> expands &amp; grows]]></title>
          <link>https://www.google.com/url?rct=j&url=https%3A%2F%2Foutlet.ca%2Fstory-1</link>
          <pubDate>Mon, 10 Nov 2025 09:00:00 GMT</pubDate>
          <source url="https://outlet.ca">Outlet News</source>
        </item>
        <item>
          <title>Second story</title>
          <link>https://other.example/page</link>
        </item>
      </channel></rss>`
    const items = parseFeedItems(xml)
    expect(items).toHaveLength(2)
    expect(items[0].title).toBe('HR firm Dutiva expands & grows')
    expect(items[0].link).toBe('https://outlet.ca/story-1')
    expect(items[0].source).toBe('Outlet News')
    expect(items[0].publishedAt).toBe(new Date('2025-11-10T09:00:00Z').toISOString())
    // No <source> — falls back to the link's host, not the feed title.
    expect(items[1].source).toBe('other.example')
    expect(items[1].publishedAt).toBeNull()
  })

  it('parses an Atom feed (link href, published)', () => {
    const xml = `<?xml version="1.0"?>
      <feed xmlns="http://www.w3.org/2005/Atom">
        <title>Sector watch</title>
        <entry>
          <title>Atom story</title>
          <link rel="alternate" href="https://site.example/a1"/>
          <published>2025-11-08T14:30:00Z</published>
        </entry>
      </feed>`
    const items = parseFeedItems(xml)
    expect(items).toHaveLength(1)
    expect(items[0].link).toBe('https://site.example/a1')
    expect(items[0].publishedAt).toBe('2025-11-08T14:30:00.000Z')
    expect(items[0].source).toBe('site.example')
  })

  it('drops items with neither title nor link', () => {
    const xml =
      `<rss><channel><title>T</title><item><description>only a description</description></item></channel></rss>`
    expect(parseFeedItems(xml)).toHaveLength(0)
  })

  it('uses a permalink <guid> when an RSS item has no <link>', () => {
    const xml = `<rss><channel><title>T</title>
      <item>
        <title>Guid story</title>
        <guid isPermaLink="true">https://outlet.example/story-9</guid>
      </item>
      <item>
        <title>Non-url guid stays linkless</title>
        <guid isPermaLink="false">tag:example.com,2025:x1</guid>
      </item>
    </channel></rss>`
    const items = parseFeedItems(xml)
    expect(items[0].link).toBe('https://outlet.example/story-9')
    expect(items[1].link).toBe('')
    expect(items[1].title).toBe('Non-url guid stays linkless')
  })

  it('uses a URL-shaped <id> when an Atom entry has no alternate link', () => {
    const xml = `<feed xmlns="http://www.w3.org/2005/Atom"><title>T</title>
      <entry>
        <title>Id story</title>
        <id>https://site.example/entry-1</id>
      </entry>
      <entry>
        <title>Uuid id stays linkless</title>
        <id>urn:uuid:1225c695-cfb8-4ebb-aaaa-80da344efa6a</id>
      </entry>
    </feed>`
    const items = parseFeedItems(xml)
    expect(items[0].link).toBe('https://site.example/entry-1')
    expect(items[1].link).toBe('')
  })

  it('returns nothing for non-feed input', () => {
    expect(parseFeedItems('<html><body>not a feed</body></html>')).toHaveLength(0)
    expect(parseFeedItems('')).toHaveLength(0)
  })

  it('drops non-http links — a feed can carry a javascript: href', () => {
    /* The link goes straight into pr_mentions.url and out to an <a href>
       in the portal — a malicious or hijacked feed a user added could
       plant an executable scheme. The item stays, linkless. */
    const rss = `<rss><channel><title>T</title>
      <item>
        <title>Bad link story</title>
        <link>javascript:alert(document.cookie)</link>
      </item>
    </channel></rss>`
    const rssItems = parseFeedItems(rss)
    expect(rssItems).toHaveLength(1)
    expect(rssItems[0].link).toBe('')
    expect(rssItems[0].title).toBe('Bad link story')

    const atom = `<feed xmlns="http://www.w3.org/2005/Atom"><title>T</title>
      <entry>
        <title>Bad atom link</title>
        <link rel="alternate" href="data:text/html;base64,PGI+eDwvYj4="/>
      </entry>
    </feed>`
    const atomItems = parseFeedItems(atom)
    expect(atomItems).toHaveLength(1)
    expect(atomItems[0].link).toBe('')
  })
})

describe('dedupeFeedItems', () => {
  const item = (
    link: string,
    title = 'Story',
  ): { link: string; title: string; publishedAt: null; source: string } => ({
    link,
    title,
    publishedAt: null,
    source: 'Outlet',
  })
  const known = (urls: string[] = [], titles: string[] = []) => ({
    urls: new Set(urls),
    linklessTitles: new Set(titles.map((t) => t.trim().toLowerCase())),
  })

  it('keeps fresh urls, drops desk-known and in-batch repeat links', () => {
    const out = dedupeFeedItems(
      [
        item('https://a.ca/1'),
        item('https://b.ca/2'),
        item('https://a.ca/1'),
        item('https://c.ca/3'),
      ],
      known(['https://c.ca/3']),
    )
    expect(out.map((i) => i.link)).toEqual(['https://a.ca/1', 'https://b.ca/2'])
  })

  it('linkless items log once — deduped on their normalized title', () => {
    const out = dedupeFeedItems(
      [item('', 'Trade deal signed'), item('', 'trade deal SIGNED'), item('', 'Other piece')],
      known(),
    )
    expect(out.map((i) => i.title)).toEqual(['Trade deal signed', 'Other piece'])
  })

  it('drops a linkless item whose title the desk already logged', () => {
    const out = dedupeFeedItems([item('', 'Known headline')], known([], ['known headline']))
    expect(out).toEqual([])
  })

  it('an item with no link and no title has no dedupe key — dropped', () => {
    const out = dedupeFeedItems([item('', '  ')], known())
    expect(out).toEqual([])
  })
})

describe('unwrapGoogleRedirect — regional hosts', () => {
  it('unwraps google.ca and google.co.uk redirects too, never a lookalike', () => {
    expect(unwrapGoogleRedirect('https://www.google.ca/url?q=https://news.example/a')).toBe(
      'https://news.example/a',
    )
    expect(unwrapGoogleRedirect('https://google.co.uk/url?url=https://news.example/b')).toBe(
      'https://news.example/b',
    )
    expect(unwrapGoogleRedirect('https://google.ca./url?url=https://news.example/c')).toBe(
      'https://news.example/c',
    )
    expect(unwrapGoogleRedirect('https://google.evil.example/url?url=https://x.example/')).toBe(
      'https://google.evil.example/url?url=https://x.example/',
    )
    expect(unwrapGoogleRedirect('https://www.google.com/url?url=javascript:alert(1)')).toBe(
      'https://www.google.com/url?url=javascript:alert(1)',
    )
  })
})

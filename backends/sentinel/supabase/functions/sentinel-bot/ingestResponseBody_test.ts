import { assert, assertEquals } from '@std/assert'
import { estateHarness } from '../_shared/testing/fakeDb.ts'
import type { Net } from '../_shared/probe.ts'
import { GHSA_RESPONSE_LIMIT, KEV_RESPONSE_LIMIT, NVD_RESPONSE_LIMIT } from '../_shared/sources.ts'
import { ingest } from './sweep.ts'

const NOW = new Date('2026-12-16T12:00:00Z')
const bytes = (text: string) => new TextEncoder().encode(text).length
const net: Net = {
  resolve: () => Promise.resolve([]),
  connect: () => Promise.resolve({ open: false }),
  rawGet: () => Promise.resolve(null),
  pinnedGet: () => Promise.resolve(null),
}

function feedUrls() {
  const since = new Date(NOW.getTime() - 2 * 86_400_000).toISOString().slice(0, 19) + '.000'
  const until = NOW.toISOString().slice(0, 19) + '.000'
  return {
    kev: 'https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json',
    nvd:
      `https://services.nvd.nist.gov/rest/json/cves/2.0?lastModStartDate=${since}&lastModEndDate=${until}&resultsPerPage=2000`,
    ghsa: 'https://api.github.com/advisories?per_page=100&sort=updated&type=reviewed',
  }
}

const kevBody = (pad: string) => JSON.stringify({ vulnerabilities: [], pad })
const nvdBody = (pad: string) => JSON.stringify({ vulnerabilities: [], pad })
const ghsaBody = (pad: string) => JSON.stringify([{ pad }])

function padded(body: (pad: string) => string, limit: number, extra = 0) {
  const size = limit - bytes(body('')) + extra
  return body('x'.repeat(size))
}

function installFeeds(
  h: ReturnType<typeof estateHarness>,
  bodies: { kev: string; nvd: string; ghsa: string },
) {
  const urls = feedUrls()
  h.web.set(urls.kev, () => new Response(bodies.kev))
  h.web.set(urls.nvd, () => new Response(bodies.nvd))
  h.web.set(urls.ghsa, () => new Response(bodies.ghsa))
}

Deno.test('intelligence feeds accept exactly their response ceilings', async () => {
  const bodies = {
    kev: padded(kevBody, KEV_RESPONSE_LIMIT),
    nvd: padded(nvdBody, NVD_RESPONSE_LIMIT),
    ghsa: padded(ghsaBody, GHSA_RESPONSE_LIMIT),
  }
  assertEquals(bytes(bodies.kev), KEV_RESPONSE_LIMIT)
  assertEquals(bytes(bodies.nvd), NVD_RESPONSE_LIMIT)
  assertEquals(bytes(bodies.ghsa), GHSA_RESPONSE_LIMIT)
  const h = estateHarness()
  installFeeds(h, bodies)
  const warnings = await ingest({ deps: h.deps, net, now: NOW })
  assertEquals(warnings, [])
})

Deno.test('intelligence feeds refuse one byte over their response ceilings', async () => {
  const h = estateHarness()
  installFeeds(h, {
    kev: padded(kevBody, KEV_RESPONSE_LIMIT, 1),
    nvd: padded(nvdBody, NVD_RESPONSE_LIMIT, 1),
    ghsa: padded(ghsaBody, GHSA_RESPONSE_LIMIT, 1),
  })
  const warnings = await ingest({ deps: h.deps, net, now: NOW })
  assertEquals(warnings.length, 3)
  assert(warnings.every((w) => w.code === 'feed_stalled'))
  assert(warnings.some((w) => w.detail?.includes('kev_response_too_large')))
  assert(warnings.some((w) => w.detail?.includes('nvd_response_too_large')))
  assert(warnings.some((w) => w.detail?.includes('ghsa_response_too_large')))
})

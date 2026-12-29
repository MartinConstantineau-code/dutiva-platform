import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import test from 'node:test'

// Import actual middleware as ESM regardless of the repository's package type.
const source = await readFile(new URL('../middleware.js', import.meta.url), 'utf8')
const { default: middleware } = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`)
const request = (host, path) => middleware(new Request(`https://${host}${path}`))

test('isolated apps use the correct private build, including deep links and files', () => {
  for (const app of ['wellness', 'invest']) {
    const host = `${app}.dutiva.ca`
    for (const [path, target] of [['/app', `/_${app}`], ['/app/history', `/_${app}`], ['/app/main.dart.wasm', `/_${app}/main.dart.wasm`]]) {
      assert.equal(request(host, path).headers.get('x-middleware-rewrite'), `https://${host}${target}`)
    }
  }
})

test('only known public landing/pricing paths redirect to the platform static site', () => {
  const cases = [['wellness', '/', '/wellness'], ['wellness', '/fr/tarifs', '/fr/mieux-etre/tarifs'], ['invest', '/', '/novera'], ['invest', '/pricing', '/novera/pricing']]
  for (const [app, path, destination] of cases) {
    const response = request(`${app}.dutiva.ca`, path)
    assert.equal(response.status, 307)
    assert.equal(response.headers.get('location'), `https://dutiva.ca${destination}`)
  }
})

test('missing legacy routes, private prefixes and app-link metadata fail closed', () => {
  for (const [host, path] of [['wellness.dutiva.ca', '/community/review'], ['wellness.dutiva.ca', '/privacy'], ['invest.dutiva.ca', '/.well-known/assetlinks.json'], ['invest.dutiva.ca', '/_hr/index.html'], ['dutiva.ca', '/_wellness/index.html']]) {
    const response = request(host, path)
    assert.equal(response.status, 404)
    assert.equal(response.headers.get('x-robots-tag'), 'noindex')
  }
})

test('existing retired member paths and API routing remain distinct', () => {
  assert.equal(request('wellness.dutiva.ca', '/fr/app/history').headers.get('location'), '/app/')
  assert.equal(request('invest.dutiva.ca', '/api/cron/invest-sweep'), undefined)
})

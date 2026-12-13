import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import { deskHarness, ORG } from '../_shared/testing/fakeDb.ts'
import { handle } from './router.ts'

const ASSET = '44444444-4444-4444-8444-444444444444'
const OBJECT = '55555555-5555-4555-8555-555555555555'
const KEY = `${ORG}/${ASSET}/${OBJECT}`
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1])

function seed(h: ReturnType<typeof deskHarness>, visible = true) {
  h.db.seed('press_assets', {
    id: ASSET,
    org_id: ORG,
    kind: 'logo',
    title: 'Logo',
    storage_key: KEY,
    newsroom_visible: visible,
  })
  h.db.objects[`press-assets/${KEY}`] = { bytes: PNG, contentType: 'image/png' }
}

describe('press-file', () => {
  it('serves a currently visible asset with its type', async () => {
    const h = deskHarness()
    seed(h)
    const res = await handle(new Request(`https://fn.example/press-file?key=${KEY}`), h.deps)
    expect(res.status).toBe(200)
    expect(res.headers.get('content-type')).toBe('image/png')
    expect(res.headers.get('cache-control')).toBe('no-store')
    expect(new Uint8Array(await res.arrayBuffer())).toEqual(PNG)
  })

  it('does not serve a closing organization’s file', async () => {
    const h = deskHarness()
    seed(h)
    h.db.rows('press_orgs')[0].closing_requested_at = new Date().toISOString()
    const res = await handle(new Request(`https://fn.example/press-file?key=${KEY}`), h.deps)
    expect(res.status).toBe(404)
  })

  it('does not serve hidden, unknown or malformed files', async () => {
    const h = deskHarness()
    seed(h, false)
    for (const key of [KEY, `${ORG}/${ASSET}/55555555-5555-4555-8555-555555555556`, '../x', '']) {
      const res = await handle(new Request(`https://fn.example/press-file?key=${key}`), h.deps)
      expect(res.status).toBe(404)
    }
    const missing = await handle(
      new Request(
        `https://fn.example/press-file?key=${ORG}/${ASSET}/55555555-5555-4555-8555-555555555556`,
      ),
      h.deps,
    )
    expect(missing.status).toBe(404)
  })
})

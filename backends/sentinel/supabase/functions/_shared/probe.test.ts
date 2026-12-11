import { assert, assertEquals, assertRejects } from '@std/assert'
import { AddressRefused, fetchSurface, type GateAsset, type Net } from './probe.ts'

const ASSET: GateAsset = {
  id: 'a1',
  kind: 'domain',
  identifier: 'shop.example',
  internal: false,
  verification: 'verified',
  probe_max_tier: 1,
  probe_ports: [],
}

/** A network whose name answers come from `answers` in turn (the last one
    repeats), and which records the literal addresses and URLs it is asked to
    contact. */
function fakeNet(answers: string[][]): Net & {
  pinned: { address: string; url: string; host: string }[]
  resolves: number
} {
  let i = 0
  const pinned: { address: string; url: string; host: string }[] = []
  const state = {
    pinned,
    resolves: 0,
    resolve: () => {
      state.resolves++
      return Promise.resolve(answers[Math.min(i++, answers.length - 1)])
    },
    connect: () => Promise.resolve({ open: false }),
    rawGet: () => Promise.resolve(null),
    pinnedGet: (address: string, url: string, host: string) => {
      pinned.push({ address, url, host })
      return Promise.resolve({ status: 200, headers: { server: 'x' } })
    },
  } as Net & { pinned: typeof pinned; resolves: number }
  return state
}

Deno.test('tier 1 sends nothing to a name that resolves to a private address', async () => {
  const net = fakeNet([['10.0.0.4']])
  await assertRejects(() => fetchSurface(net, ASSET, ['/admin']), AddressRefused)
  assertEquals(net.pinned, [])
})

Deno.test('tier 1 refuses a name with any private answer among public ones', async () => {
  const net = fakeNet([['93.184.215.14', '169.254.169.254']])
  await assertRejects(() => fetchSurface(net, ASSET, []), AddressRefused)
  assertEquals(net.pinned, [])
})

Deno.test('tier 1 pins the validated public address, so later rebinding cannot move the socket', async () => {
  // Public when the probe resolves once, private if the name were ever resolved again.
  const net = fakeNet([['93.184.215.14'], ['127.0.0.1']])
  const out = await fetchSurface(net, ASSET, [])
  assertEquals(out.status, 200)
  assertEquals(net.resolves, 1)
  assert(net.pinned.length > 0)
  assert(net.pinned.every((p) => p.address === '93.184.215.14'))
})

Deno.test('tier 1 runs as before on a name that stays public', async () => {
  const net = fakeNet([['93.184.215.14']])
  const o = await fetchSurface(net, ASSET, ['/admin'])
  assertEquals(o.status, 200)
  assertEquals(o.paths, [{ path: '/admin', status: 200 }])
  assert(net.pinned.some((p) => p.url === 'https://shop.example' && p.host === 'shop.example'))
})

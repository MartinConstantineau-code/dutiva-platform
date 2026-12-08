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
    repeats), and which records every URL it is asked to fetch. */
function fakeNet(answers: string[][]): Net & { fetched: string[] } {
  let i = 0
  const fetched: string[] = []
  return {
    fetched,
    resolve: () => Promise.resolve(answers[Math.min(i++, answers.length - 1)]),
    connect: () => Promise.resolve({ open: false }),
    rawGet: () => Promise.resolve(null),
    fetch: (input: string | URL | Request) => {
      fetched.push(String(input))
      return Promise.resolve(new Response('ok', { status: 200, headers: { server: 'x' } }))
    },
  } as Net & { fetched: string[] }
}

Deno.test('tier 1 sends nothing to a name that resolves to a private address', async () => {
  const net = fakeNet([['10.0.0.4']])
  await assertRejects(() => fetchSurface(net, ASSET, ['/admin']), AddressRefused)
  assertEquals(net.fetched, [])
})

Deno.test('tier 1 refuses a name with any private answer among public ones', async () => {
  const net = fakeNet([['93.184.215.14', '169.254.169.254']])
  await assertRejects(() => fetchSurface(net, ASSET, []), AddressRefused)
  assertEquals(net.fetched, [])
})

Deno.test('tier 1 drops what came back when the name rebinds to a private address', async () => {
  // Public for the check before the first request, private right after it.
  const net = fakeNet([['93.184.215.14'], ['127.0.0.1']])
  const err = await assertRejects(() => fetchSurface(net, ASSET, []), AddressRefused)
  assertEquals(err.reason, 'private_address')
  assertEquals(net.fetched.length, 1)
})

Deno.test('tier 1 runs as before on a name that stays public', async () => {
  const net = fakeNet([['93.184.215.14']])
  const o = await fetchSurface(net, ASSET, ['/admin'])
  assertEquals(o.status, 200)
  assertEquals(o.paths, [{ path: '/admin', status: 200 }])
  assert(net.fetched.includes('https://shop.example'))
})

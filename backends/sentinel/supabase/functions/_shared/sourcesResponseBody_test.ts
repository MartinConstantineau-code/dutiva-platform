import { assertEquals, assertRejects } from '@std/assert'
import {
  CT_RESPONSE_LIMIT,
  ctCertificates,
  DOH_RESPONSE_LIMIT,
  verificationTxt,
} from './sources.ts'

const bytes = (text: string) => new TextEncoder().encode(text).length

const dohBody = (pad: string) =>
  JSON.stringify({
    AD: false,
    Answer: [{ type: 16, data: '"sentinel-verification=abc"' }],
    pad,
  })

Deno.test('verification TXT accepts exactly the DNS response ceiling and refuses one byte more', async () => {
  const base = bytes(dohBody(''))
  const exact = dohBody('x'.repeat(DOH_RESPONSE_LIMIT - base))
  const over = dohBody('x'.repeat(DOH_RESPONSE_LIMIT - base + 1))
  assertEquals(bytes(exact), DOH_RESPONSE_LIMIT)
  const exactFetch = (() => Promise.resolve(new Response(exact))) as typeof fetch
  assertEquals(await verificationTxt(exactFetch, 'example.ca'), [
    'sentinel-verification=abc',
    'sentinel-verification=abc',
  ])
  const overFetch = (() => Promise.resolve(new Response(over))) as typeof fetch
  await assertRejects(
    () => verificationTxt(overFetch, 'example.ca'),
    Error,
    'doh_response_too_large',
  )
})

const ctBody = (pad: string) =>
  JSON.stringify([{
    not_after: '2027-01-01T00:00:00',
    issuer_name: 'O=Fixture CA',
    name_value: 'example.ca',
    pad,
  }])

Deno.test('CT responses accept exactly the certificate-log ceiling and refuse one byte more', async () => {
  const base = bytes(ctBody(''))
  const exact = ctBody('x'.repeat(CT_RESPONSE_LIMIT - base))
  const over = ctBody('x'.repeat(CT_RESPONSE_LIMIT - base + 1))
  assertEquals(bytes(exact), CT_RESPONSE_LIMIT)
  const exactFetch = (() => Promise.resolve(new Response(exact))) as typeof fetch
  assertEquals((await ctCertificates(exactFetch, 'example.ca')).length, 1)
  const overFetch = (() => Promise.resolve(new Response(over))) as typeof fetch
  await assertRejects(() => ctCertificates(overFetch, 'example.ca'), Error, 'ct_response_too_large')
})

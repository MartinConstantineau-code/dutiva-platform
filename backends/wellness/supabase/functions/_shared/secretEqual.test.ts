import { assert } from 'jsr:@std/assert'
import { secretEquals } from './secretEqual.ts'

Deno.test('secretEquals matches only the exact key', () => {
  assert(secretEquals('k3y-abc', 'k3y-abc'))
  assert(!secretEquals('k3y-abd', 'k3y-abc'))
  assert(!secretEquals('k3y-ab', 'k3y-abc'))
  assert(!secretEquals('k3y-abcd', 'k3y-abc'))
  assert(!secretEquals('', 'k3y-abc'))
})

Deno.test('secretEquals never matches an unset key', () => {
  assert(!secretEquals('', ''))
  assert(!secretEquals('anything', ''))
})

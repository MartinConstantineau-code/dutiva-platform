import { assertEquals } from 'jsr:@std/assert'
import {
  finishWellnessErasureCleanup,
  removeWellnessMediaPrefix,
} from './erasureCleanup.ts'

function storageHarness(count: number, failRemove = false) {
  let objects = Array.from({ length: count }, (_, i) => ({
    name: `f${String(i).padStart(4, '0')}.jpg`,
  }))
  const removed: string[][] = []
  const db = {
    storage: {
      from: (_bucket: string) => ({
        list: (_prefix: string, opts: { limit: number }) =>
          Promise.resolve({ data: objects.slice(0, opts.limit), error: null }),
        remove: (keys: string[]) => {
          removed.push(keys)
          if (!failRemove) {
            const names = new Set(keys.map((key) => key.split('/').pop()))
            objects = objects.filter((object) => !names.has(object.name))
          }
          return Promise.resolve({ error: failRemove ? { message: 'down' } : null })
        },
      }),
    },
  }
  return { db, removed, objects: () => objects }
}

Deno.test('wellness erasure media: removes every object in a paged member prefix', async () => {
  const harness = storageHarness(201)
  const result = await removeWellnessMediaPrefix(harness.db, 'u1')
  assertEquals(result, { ok: true, removed: 201 })
  assertEquals(harness.removed.length, 3)
  assertEquals(harness.removed.flat().length, 201)
  assertEquals(harness.removed[0][0], 'member/u1/f0000.jpg')
  assertEquals(harness.objects().length, 0)
})

Deno.test('wellness erasure media: a remove failure is incomplete, never success', async () => {
  const harness = storageHarness(1, true)
  const result = await removeWellnessMediaPrefix(harness.db, 'u1')
  assertEquals(result, { ok: false, removed: 0, error: 'media_delete_failed' })
})


function cleanupHarness() {
  const operations: string[] = []
  const db = {
    storage: {
      from: () => ({
        list: () => Promise.resolve({ data: [], error: null }),
        remove: () => Promise.resolve({ error: null }),
      }),
    },
    from: (_table: string) => ({
      delete: () => ({
        eq: () => {
          operations.push('delete')
          return Promise.resolve({ error: null })
        },
      }),
      update: () => ({
        eq: () => {
          operations.push('update')
          return Promise.resolve({ error: null })
        },
      }),
    }),
  }
  return { db, operations }
}

Deno.test('wellness erasure media: an empty prefix keeps the receipt during the token-tail window', async () => {
  const h = cleanupHarness()
  const result = await finishWellnessErasureCleanup(
    h.db,
    'u1',
    0,
    new Date(Date.now() + 60_000).toISOString(),
  )
  assertEquals(result, { ok: true, retired: false })
  assertEquals(h.operations, ['update'])
})

Deno.test('wellness erasure media: an empty prefix retires the receipt after the window', async () => {
  const h = cleanupHarness()
  const result = await finishWellnessErasureCleanup(
    h.db,
    'u1',
    0,
    new Date(Date.now() - 60_000).toISOString(),
  )
  assertEquals(result, { ok: true, retired: true })
  assertEquals(h.operations, ['delete'])
})

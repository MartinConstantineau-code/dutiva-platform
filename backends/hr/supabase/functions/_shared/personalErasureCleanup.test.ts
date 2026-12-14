import { describe, expect, it } from 'vitest'
import {
  finishPersonalErasureCleanup,
  removePersonalObjects,
} from './personalErasureCleanup'

function harness({
  buckets = ['support-attachments'],
  entries = {} as Record<string, { id: string | null; name: string }[]>,
  failRemove = false,
}) {
  const removed: string[][] = []
  const admin = {
    storage: {
      listBuckets: () =>
        Promise.resolve({ data: buckets.map((id) => ({ id, name: id })), error: null }),
      from: (_bucket: string) => ({
        list: (folder: string, opts: { limit: number; offset: number }) => {
          const all = entries[folder] ?? []
          return Promise.resolve({
            data: all.slice(opts.offset, opts.offset + opts.limit),
            error: null,
          })
        },
        remove: (keys: string[]) => {
          removed.push(keys)
          return Promise.resolve({ error: failRemove ? { message: 'down' } : null })
        },
      }),
    },
  }
  return { admin, removed }
}

describe('personal erasure storage cleanup', () => {
  it('walks nested uid prefixes and removes every object', async () => {
    const h = harness({
      entries: {
        u1: [{ id: null, name: 'entry' }],
        'u1/entry': Array.from({ length: 101 }, (_, i) => ({
          id: `object-${i}`,
          name: `f${i}`,
        })),
      },
    })
    const result = await removePersonalObjects(h.admin as never, 'support-attachments', 'u1')
    expect(result).toEqual({ ok: true, removed: 101 })
    expect(h.removed.flat()).toHaveLength(101)
    expect(h.removed[0][0]).toBe('u1/entry/f0')
  })

  it('treats only the absent legacy health bucket as already empty', async () => {
    const h = harness({ buckets: [] })
    await expect(removePersonalObjects(h.admin as never, 'health-journal-images', 'u1'))
      .resolves.toEqual({ ok: true, removed: 0 })
    await expect(removePersonalObjects(h.admin as never, 'support-attachments', 'u1'))
      .resolves.toEqual({ ok: false, removed: 0, error: 'storage_bucket_missing' })
  })

  it('reports a storage remove failure as incomplete', async () => {
    const h = harness({
      entries: { u1: [{ id: 'object-1', name: 'file' }] },
      failRemove: true,
    })
    await expect(removePersonalObjects(h.admin as never, 'support-attachments', 'u1'))
      .resolves.toEqual({ ok: false, removed: 0, error: 'storage_remove_failed' })
  })

  it('keeps an empty-prefix receipt during the token-tail window and retires it after', async () => {
    for (const [sweepUntil, expected] of [
      [new Date(Date.now() + 60_000).toISOString(), 'update'],
      [new Date(Date.now() - 60_000).toISOString(), 'delete'],
    ] as const) {
      const operations: string[] = []
      const chain = (op: string) => ({
        eq: () => ({
          eq: () => {
            operations.push(op)
            return Promise.resolve({ error: null })
          },
        }),
      })
      const admin = {
        storage: {
          listBuckets: () =>
            Promise.resolve({
              data: [{ id: 'support-attachments', name: 'support-attachments' }],
              error: null,
            }),
          from: () => ({
            list: () => Promise.resolve({ data: [], error: null }),
            remove: () => Promise.resolve({ error: null }),
          }),
        },
        from: () => ({
          update: () => chain('update'),
          delete: () => chain('delete'),
        }),
      }
      await expect(
        finishPersonalErasureCleanup(
          admin as never,
          'u1',
          'support-attachments',
          0,
          sweepUntil,
        ),
      ).resolves.toEqual({ ok: true, retired: expected === 'delete' })
      expect(operations).toEqual([expected])
    }
  })
})

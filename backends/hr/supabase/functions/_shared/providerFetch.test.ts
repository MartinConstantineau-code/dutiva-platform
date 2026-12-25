import { afterEach, describe, expect, it, vi } from 'vitest'
import { providerFetch } from './providerFetch'

describe('providerFetch timeout boundary', () => {
  afterEach(() => vi.unstubAllGlobals())

  it('aborts a stalled provider at the requested ceiling', async () => {
    vi.stubGlobal('fetch', vi.fn().mockImplementation((_input: unknown, init?: RequestInit) =>
      new Promise((_resolve, reject) => {
        init?.signal?.addEventListener('abort', () => reject(new DOMException('aborted', 'AbortError')))
      })
    ))
    await expect(providerFetch('https://provider.invalid', {}, 20)).rejects.toMatchObject({
      name: 'AbortError',
    })
  })

  it('keeps a caller-supplied signal instead of replacing it', async () => {
    const controller = new AbortController()
    let seen: AbortSignal | null | undefined
    vi.stubGlobal('fetch', vi.fn().mockImplementation((_input: unknown, init?: RequestInit) => {
      seen = init?.signal
      return Promise.resolve(new Response('{}'))
    }))
    await providerFetch('https://provider.invalid', { signal: controller.signal }, 20)
    expect(seen).toBe(controller.signal)
  })
})

import { assertEquals } from 'jsr:@std/assert'
import { handleVoiceRequest } from './handler.ts'

Deno.test(
  'portal-voice: transcription with no provider answers cloud_off before any outbound request',
  async () => {
    const originalFetch = globalThis.fetch
    let outbound = 0
    globalThis.fetch = ((...args: Parameters<typeof fetch>) => {
      outbound += 1
      return originalFetch(...args)
    }) as typeof fetch
    try {
      const res = await handleVoiceRequest(
        new Request('https://functions.example/?action=transcribe&lang=en', {
          method: 'POST',
          headers: { authorization: 'Bearer test', 'content-type': 'audio/webm' },
          body: new Uint8Array([1, 2, 3]),
        }),
        {
          env: { get: () => undefined },
          getUser: async () => ({ id: 'member-1' }),
          isMember: async () => true,
          allow: async () => true,
          engineFor: () => ({
            synthesize: async () => ({
              pcm: new Int16Array(),
              sampleRate: 16000,
            }),
          }),
          consumePermit: async () => 'ok',
          checkPermit: async () => 'ok',
        },
      )
      assertEquals(res.status, 503)
      assertEquals(await res.json(), { error: 'cloud_off' })
      assertEquals(outbound, 0)
    } finally {
      globalThis.fetch = originalFetch
    }
  },
)

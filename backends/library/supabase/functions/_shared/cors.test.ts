import { assertEquals } from '@std/assert'

import { CORS_FALLBACK_ORIGIN, withCors } from './cors.ts'

function answer(origin: string): string | null {
  return withCors(
    new Request('http://edge.local/', { headers: { Origin: origin } }),
    new Response(null),
  ).headers.get('Access-Control-Allow-Origin')
}

Deno.test('loopback and unknown browser origins are not production CORS origins', () => {
  const previous = Deno.env.get('LIBRARY_WEB_ORIGINS')
  Deno.env.delete('LIBRARY_WEB_ORIGINS')
  try {
    assertEquals(answer('http://localhost:5173'), CORS_FALLBACK_ORIGIN)
    assertEquals(answer('http://127.0.0.1:5173'), CORS_FALLBACK_ORIGIN)
    assertEquals(answer('https://evil.example'), CORS_FALLBACK_ORIGIN)
    assertEquals(answer(CORS_FALLBACK_ORIGIN), CORS_FALLBACK_ORIGIN)

    Deno.env.set('LIBRARY_WEB_ORIGINS', 'http://localhost:5173')
    assertEquals(answer('http://localhost:5173'), 'http://localhost:5173')
    assertEquals(answer('http://localhost:5174'), CORS_FALLBACK_ORIGIN)
  } finally {
    if (previous === undefined) Deno.env.delete('LIBRARY_WEB_ORIGINS')
    else Deno.env.set('LIBRARY_WEB_ORIGINS', previous)
  }
})

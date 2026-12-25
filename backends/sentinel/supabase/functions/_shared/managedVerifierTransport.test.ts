import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import { verifierRestConfig } from './managedVerifierTransport.ts'

function deps(env: Record<string, string | undefined>) {
  return {
    env: (name: string) => env[name],
    fetch: () => Promise.resolve(new Response('unused')),
  }
}

describe('verifierRestConfig transport boundary', () => {
  it('accepts HTTPS remote REST configuration', () => {
    const config = verifierRestConfig(deps({
      SUPABASE_REST_URL: 'https://db.example.com/rest/v1/',
      SENTINEL_COMMAND_VERIFIER_JWT: 'jwt',
    }))
    expect(config).toEqual({ restUrl: 'https://db.example.com/rest/v1/', jwt: 'jwt' })
  })

  it('accepts plaintext HTTP only on loopback for disposable validation', () => {
    for (
      const base of [
        'http://127.0.0.1:3039/rest/v1',
        'http://localhost:3039/rest/v1',
        'http://[::1]:3039/rest/v1',
      ]
    ) {
      const config = verifierRestConfig(deps({
        SUPABASE_REST_URL: base,
        SENTINEL_COMMAND_VERIFIER_JWT: 'jwt',
      }))
      expect(config?.restUrl).toBe(base)
    }
  })

  it('fails closed for plaintext non-loopback REST configuration', () => {
    for (
      const base of [
        'http://db.example.com/rest/v1',
        'http://192.168.1.20:54321/rest/v1',
        'http://kong:8000/rest/v1',
        'https://db.example.com/rest/v1?token=1',
        'https://db.example.com/rest/v1#fragment',
        'https://user:pass@db.example.com/rest/v1',
        'postgres://db.example.com/rest/v1',
        ' https://db.example.com/rest/v1',
        'not a url',
        'https:db.example.com/rest/v1',
        'https:////db.example.com/rest/v1',
      ]
    ) {
      expect(verifierRestConfig(deps({
        SUPABASE_REST_URL: base,
        SENTINEL_COMMAND_VERIFIER_JWT: 'jwt',
      }))).toBeNull()
    }
  })

  it('validates the derived SUPABASE_URL REST address too', () => {
    expect(verifierRestConfig(deps({
      SUPABASE_URL: 'https://db.example.com/',
      SENTINEL_COMMAND_VERIFIER_JWT: 'jwt',
    }))).toEqual({ restUrl: 'https://db.example.com/rest/v1', jwt: 'jwt' })
    expect(verifierRestConfig(deps({
      SUPABASE_URL: 'http://db.example.com',
      SENTINEL_COMMAND_VERIFIER_JWT: 'jwt',
    }))).toBeNull()
    expect(verifierRestConfig(deps({
      SUPABASE_URL: 'http://127.0.0.1:3039',
      SENTINEL_COMMAND_VERIFIER_JWT: 'jwt',
    }))).toEqual({ restUrl: 'http://127.0.0.1:3039/rest/v1', jwt: 'jwt' })
  })

  it('still requires the verifier credential', () => {
    expect(verifierRestConfig(deps({
      SUPABASE_REST_URL: 'https://db.example.com/rest/v1',
    }))).toBeNull()
  })
})

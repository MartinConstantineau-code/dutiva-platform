import { assertEquals } from 'jsr:@std/assert'
import { resolveProviders } from './providerChain.ts'
import { providerBaseUrl } from './providerEndpointUrl.ts'

function queryResult(rows: Record<string, unknown>[]) {
  return {
    select() { return this },
    eq() { return this },
    in() { return this },
    order() { return this },
    then(resolve: (value: { data: Record<string, unknown>[] }) => unknown) {
      return Promise.resolve({ data: rows }).then(resolve)
    },
  }
}

function dbFixture(
  routes: Record<string, unknown>[],
  providers: Record<string, unknown>[],
) {
  return {
    from(table: string) {
      return queryResult(table === 'portal_ai_routes' ? routes : providers)
    },
  }
}

Deno.test('provider endpoints require a canonical absolute URL authority', () => {
  assertEquals(providerBaseUrl('https://models.example/v1/'), 'https://models.example/v1')
  for (const bad of [
    'https:models.example/v1',
    'https:////models.example/v1',
  ]) {
    assertEquals(providerBaseUrl(bad), null, bad)
  }
})

Deno.test('provider resolution refuses invalid HTTP endpoints and preserves bedrock regions', async () => {
  const routes = [
    { rung: 1, provider_id: 'valid', requires_consent: false },
    { rung: 2, provider_id: 'invalid', requires_consent: false },
    { rung: 3, provider_id: 'bedrock', requires_consent: false },
  ]
  const providers = [
    {
      id: 'valid',
      kind: 'self_hosted',
      endpoint: 'http://127.0.0.1:8080/',
      model: 'fixture',
      api_key_env: null,
      secret_key_env: null,
      cf_id_env: null,
      cf_secret_env: null,
    },
    {
      id: 'invalid',
      kind: 'self_hosted',
      endpoint: 'http://user@127.0.0.1:8080',
      model: 'fixture',
      api_key_env: null,
      secret_key_env: null,
      cf_id_env: null,
      cf_secret_env: null,
    },
    {
      id: 'bedrock',
      kind: 'bedrock',
      endpoint: 'ca-central-1',
      model: 'ca.amazon.nova-lite-v1:0',
      api_key_env: 'BEDROCK_AWS_ACCESS_KEY_ID',
      secret_key_env: 'BEDROCK_AWS_SECRET_ACCESS_KEY',
      cf_id_env: null,
      cf_secret_env: null,
    },
  ]
  const resolved = await resolveProviders(dbFixture(routes, providers) as never, 'mira_chat', true)
  assertEquals(resolved.map((p) => [p.id, p.endpoint]), [
    ['valid', 'http://127.0.0.1:8080'],
    ['bedrock', 'ca-central-1'],
  ])
})

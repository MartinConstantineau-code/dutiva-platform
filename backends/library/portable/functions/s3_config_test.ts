import { assertEquals } from '@std/assert'
import { s3Config } from '../../supabase/functions/library-storage/s3.ts'

function env(values: Record<string, string>): (name: string) => string | undefined {
  return (name) => values[name]
}

const base = {
  LIBRARY_S3_BUCKET: 'library-test',
  LIBRARY_S3_REGION: 'ca-east-006',
  LIBRARY_S3_ACCESS_KEY_ID: 'localkey',
  LIBRARY_S3_SECRET_ACCESS_KEY: 'localsecret',
}

Deno.test('hosted object configuration still accepts approved B2 Canada East', () => {
  const config = s3Config(env({
    ...base,
    LIBRARY_S3_ENDPOINT: 'https://s3.ca-east-006.backblazeb2.com',
  }))
  assertEquals(config?.endpoint, 'https://s3.ca-east-006.backblazeb2.com')
  assertEquals(config?.region, 'ca-east-006')
})

Deno.test('hosted object configuration still rejects a non-B2 HTTPS endpoint', () => {
  assertEquals(
    s3Config(env({
      ...base,
      LIBRARY_S3_ENDPOINT: 'https://objects.example.test',
    })),
    null,
  )
})

Deno.test('portable opt-in accepts configured HTTPS endpoint and signing region', () => {
  const config = s3Config(env({
    ...base,
    LIBRARY_S3_ENDPOINT: 'https://objects.example.test',
    LIBRARY_S3_REGION: 'us-east-1',
    LIBRARY_S3_ALLOW_CONFIGURED_HTTPS_ENDPOINT: '1',
  }))
  assertEquals(config?.endpoint, 'https://objects.example.test')
  assertEquals(config?.region, 'us-east-1')
})

Deno.test('portable opt-in does not permit plaintext non-loopback HTTP or malformed regions', () => {
  for (
    const [endpoint, region] of [
      ['http://objects.example.test', 'us-east-1'],
      ['https://objects.example.test', 'US-EAST-1'],
      ['https://objects.example.test', 'bad_region'],
    ]
  ) {
    assertEquals(
      s3Config(env({
        ...base,
        LIBRARY_S3_ENDPOINT: endpoint,
        LIBRARY_S3_REGION: region,
        LIBRARY_S3_ALLOW_CONFIGURED_HTTPS_ENDPOINT: '1',
      })),
      null,
    )
  }
})

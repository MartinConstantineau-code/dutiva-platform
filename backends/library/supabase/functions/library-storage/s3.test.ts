import { assertEquals } from '@std/assert'
import { libraryObjectKey, presignObject, type S3Config, s3Config } from './s3.ts'

const CHUNK = 'a'.repeat(64)
const USER = '00000000-0000-0000-0000-000000000001'
const NOW = new Date('2026-01-02T03:04:05Z')

function config(): S3Config {
  return {
    endpoint: 'http://127.0.0.1:9000',
    bucket: 'library-test',
    region: 'ca-east-1',
    accessKeyId: 'localkey',
    secretAccessKey: 'localsecret',
  }
}

Deno.test('presigned PUT matches independent botocore SigV4 evidence', async () => {
  const url = await presignObject(config(), 'PUT', libraryObjectKey(USER, CHUNK), NOW, 900)
  assertEquals(
    url,
    'http://127.0.0.1:9000/library-test/owner/00000000-0000-0000-0000-000000000001/chunks/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=localkey%2F20260102%2Fca-east-1%2Fs3%2Faws4_request&X-Amz-Date=20260102T030405Z&X-Amz-Expires=900&X-Amz-SignedHeaders=host&X-Amz-Signature=0383f464e345a46a5865082fec20c15de6e3f4e0ef9b35f9879a2437c1a350eb',
  )
})

Deno.test('presigned methods have distinct independent botocore signatures', async () => {
  const signatures = {
    GET: '4672f88698d7be362e9fe928ba11fb3edd74f4929994a2f26399f95430c6ea1b',
    HEAD: '03092d5fcf8c142ef9c2fa8d88b1b5bdd0a7d052ec3a50dbcfd1ee901a0044ab',
    DELETE: '5fd88c9586f58d6484778c5f2968386021bbd0079c4c19c7a01c94da24bc73a6',
  } as const
  for (const [method, signature] of Object.entries(signatures)) {
    const url = await presignObject(
      config(),
      method as 'GET' | 'HEAD' | 'DELETE',
      libraryObjectKey(USER, CHUNK),
      NOW,
      900,
    )
    assertEquals(new URL(url).searchParams.get('X-Amz-Signature'), signature)
  }
})

Deno.test('object endpoint configuration fails closed', () => {
  const base: Record<string, string> = {
    LIBRARY_S3_ENDPOINT: 'https://s3.example.test',
    LIBRARY_S3_BUCKET: 'library-test',
    LIBRARY_S3_REGION: 'ca-east-1',
    LIBRARY_S3_ACCESS_KEY_ID: 'key',
    LIBRARY_S3_SECRET_ACCESS_KEY: 'secret',
  }
  const env = (values: Record<string, string>) => (name: string) => values[name]
  assertEquals(s3Config(env(base))?.endpoint, 'https://s3.example.test')
  for (
    const endpoint of [
      'http://s3.example.test',
      'https://user@s3.example.test',
      'https://s3.example.test/path',
      'https://s3.example.test/?x=1',
      ' https://s3.example.test',
    ]
  ) {
    assertEquals(s3Config(env({ ...base, LIBRARY_S3_ENDPOINT: endpoint })), null)
  }
  assertEquals(
    s3Config(env({ ...base, LIBRARY_S3_ENDPOINT: 'http://127.0.0.1:9000' }))?.endpoint,
    'http://127.0.0.1:9000',
  )
  assertEquals(s3Config(env({ ...base, LIBRARY_S3_BUCKET: 'bad_bucket' })), null)
  assertEquals(s3Config(env({ ...base, LIBRARY_S3_SECRET_ACCESS_KEY: 'has space' })), null)
})

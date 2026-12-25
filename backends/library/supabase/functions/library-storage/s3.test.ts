import { assertEquals } from '@std/assert'
import { libraryObjectKey, presignObject, type S3Config, s3Config } from './s3.ts'

const CHUNK = 'a'.repeat(64)
const USER = '00000000-0000-0000-0000-000000000001'
const NOW = new Date('2026-01-02T03:04:05Z')

function config(): S3Config {
  return {
    endpoint: 'http://127.0.0.1:9000',
    bucket: 'library-test',
    region: 'ca-east-006',
    accessKeyId: 'localkey',
    secretAccessKey: 'localsecret',
  }
}

Deno.test('presigned PUT matches independent botocore SigV4 evidence', async () => {
  const url = await presignObject(config(), 'PUT', libraryObjectKey(USER, CHUNK), NOW, 900)
  assertEquals(
    url,
    'http://127.0.0.1:9000/library-test/owner/00000000-0000-0000-0000-000000000001/chunks/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=localkey%2F20260102%2Fca-east-006%2Fs3%2Faws4_request&X-Amz-Date=20260102T030405Z&X-Amz-Expires=900&X-Amz-SignedHeaders=host&X-Amz-Signature=4508a9c036d3690c038b3de3982799e10556c3c8e1e0aa1880e75c8ab20e589e',
  )
})

Deno.test('presigned methods have distinct independent botocore signatures', async () => {
  const signatures = {
    GET: '25d7230a6d42a6a9607a8717b8127937d85f5a6aea773fa3293c8d65d348a4d8',
    HEAD: '0135200c4851143a44d6f3244ea9583553e6c0ef72721df78f5ced08d4a81ade',
    DELETE: '192394ef8b3b7df051b9bc2c21ff633bedf5d756a5953f663516f36c85cc713a',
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
    LIBRARY_S3_ENDPOINT: 'https://s3.ca-east-006.backblazeb2.com',
    LIBRARY_S3_BUCKET: 'library-test',
    LIBRARY_S3_REGION: 'ca-east-006',
    LIBRARY_S3_ACCESS_KEY_ID: 'key',
    LIBRARY_S3_SECRET_ACCESS_KEY: 'secret',
  }
  const env = (values: Record<string, string>) => (name: string) => values[name]
  assertEquals(s3Config(env(base))?.endpoint, 'https://s3.ca-east-006.backblazeb2.com')
  for (
    const endpoint of [
      'http://s3.ca-east-006.backblazeb2.com',
      'https://user@s3.ca-east-006.backblazeb2.com',
      'https://s3.ca-east-006.backblazeb2.com/path',
      'https://s3.ca-east-006.backblazeb2.com/?x=1',
      ' https://s3.ca-east-006.backblazeb2.com',
    ]
  ) {
    assertEquals(s3Config(env({ ...base, LIBRARY_S3_ENDPOINT: endpoint })), null)
  }
  assertEquals(
    s3Config(env({ ...base, LIBRARY_S3_ENDPOINT: 'http://127.0.0.1:9000' }))?.endpoint,
    'http://127.0.0.1:9000',
  )
  for (
    const values of [
      {
        LIBRARY_S3_ENDPOINT: 'https://s3.us-west-004.backblazeb2.com',
        LIBRARY_S3_REGION: 'us-west-004',
      },
      {
        LIBRARY_S3_ENDPOINT: 'https://s3.ca-east-006.backblazeb2.com',
        LIBRARY_S3_REGION: 'us-west-004',
      },
      {
        LIBRARY_S3_ENDPOINT: 'https://s3.example.test',
        LIBRARY_S3_REGION: 'ca-east-006',
      },
      {
        LIBRARY_S3_ENDPOINT: 'http://127.0.0.1:9000',
        LIBRARY_S3_REGION: 'ca-east-1',
      },
    ]
  ) {
    assertEquals(s3Config(env({ ...base, ...values })), null)
  }
  assertEquals(s3Config(env({ ...base, LIBRARY_S3_BUCKET: 'bad_bucket' })), null)
  assertEquals(s3Config(env({ ...base, LIBRARY_S3_SECRET_ACCESS_KEY: 'has space' })), null)
})

/* SigV4 S3-compatible object access for Library ciphertext chunks. The
   endpoint configuration is canonical and fail-closed; plaintext HTTP is
   accepted only for loopback disposable stores. */

export const LIBRARY_B2_REGION = 'ca-east-006'
export const LIBRARY_B2_ENDPOINT = 'https://s3.ca-east-006.backblazeb2.com'

export interface S3Config {
  endpoint: string
  bucket: string
  region: string
  accessKeyId: string
  secretAccessKey: string
}

function loopbackHost(hostname: string): boolean {
  const h = hostname.toLowerCase()
  return h === 'localhost' || h === '127.0.0.1' || h === '[::1]' || h === '::1'
}

function cleanSecret(value: string | undefined): string | null {
  if (!value || value.length > 256 || /[\s\p{Cc}]/u.test(value)) return null
  return value
}

/** Reads and validates the object-store configuration. HTTP is loopback-only;
    production-shaped configuration must be canonical HTTPS without userinfo,
    query, fragment or an endpoint path. */
export function s3Config(env: (name: string) => string | undefined): S3Config | null {
  const rawEndpoint = env('LIBRARY_S3_ENDPOINT')
  const bucket = env('LIBRARY_S3_BUCKET')
  const region = env('LIBRARY_S3_REGION')
  const accessKeyId = cleanSecret(env('LIBRARY_S3_ACCESS_KEY_ID'))
  const secretAccessKey = cleanSecret(env('LIBRARY_S3_SECRET_ACCESS_KEY'))
  if (
    !rawEndpoint || rawEndpoint !== rawEndpoint.trim() || !bucket || !region || !accessKeyId ||
    !secretAccessKey
  ) {
    return null
  }
  let endpoint: URL
  try {
    endpoint = new URL(rawEndpoint)
  } catch {
    return null
  }
  if (
    endpoint.username || endpoint.password || endpoint.search || endpoint.hash ||
    endpoint.pathname !== '/' || rawEndpoint !== endpoint.origin
  ) return null
  const loopback = loopbackHost(endpoint.hostname)
  if (
    endpoint.protocol !== 'https:' &&
    !(endpoint.protocol === 'http:' && loopback)
  ) {
    return null
  }
  // The hosted backend has one approved object provider and region. A generic
  // HTTPS endpoint is not evidence of Canada East placement, and a wrong B2
  // region can otherwise look like an ordinary credential/object failure.
  // Loopback remains exempt only so disposable object stores can validate the
  // exact SigV4 transport without claiming provider behavior. The portable
  // operator-controlled profile may explicitly opt into another HTTPS endpoint
  // and signing region; request input cannot widen either setting.
  const configuredHttpsAllowed = env('LIBRARY_S3_ALLOW_CONFIGURED_HTTPS_ENDPOINT') === '1'
  if (!loopback && !configuredHttpsAllowed && endpoint.origin !== LIBRARY_B2_ENDPOINT) return null
  if (!/^[a-z0-9][a-z0-9.-]{1,62}$/.test(bucket) || bucket.includes('..')) return null
  if (configuredHttpsAllowed) {
    if (!/^[a-z0-9][a-z0-9-]{0,31}$/.test(region)) return null
  } else if (region !== LIBRARY_B2_REGION) {
    return null
  }
  return { endpoint: endpoint.origin, bucket, region, accessKeyId, secretAccessKey }
}

function awsEncode(value: string): string {
  return encodeURIComponent(value).replace(
    /[!'()*]/g,
    (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  )
}

function awsDate(now: Date): { short: string; long: string } {
  const pad = (n: number) => String(n).padStart(2, '0')
  const short = `${now.getUTCFullYear()}${pad(now.getUTCMonth() + 1)}${pad(now.getUTCDate())}`
  return {
    short,
    long: `${short}T${pad(now.getUTCHours())}${pad(now.getUTCMinutes())}${
      pad(now.getUTCSeconds())
    }Z`,
  }
}

function hex(bytes: ArrayBuffer | Uint8Array): string {
  const view = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes)
  return [...view].map((b) => b.toString(16).padStart(2, '0')).join('')
}

async function sha256(text: string): Promise<string> {
  return hex(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)))
}

async function hmac(
  key: Uint8Array<ArrayBuffer> | string,
  value: string,
): Promise<Uint8Array<ArrayBuffer>> {
  const raw = typeof key === 'string' ? new TextEncoder().encode(key) : key
  const imported = await crypto.subtle.importKey(
    'raw',
    raw,
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  )
  return new Uint8Array(await crypto.subtle.sign('HMAC', imported, new TextEncoder().encode(value)))
}

function objectUrlPath(config: S3Config, key: string): string {
  const encodedKey = key.split('/').map(awsEncode).join('/')
  return `/${awsEncode(config.bucket)}/${encodedKey}`
}

/** Creates a path-style SigV4 presigned URL for one object method. Only `host`
    is signed; object size is verified by the server after landing rather than
    trusting a member-supplied length. */
export async function presignObject(
  config: S3Config,
  method: 'PUT' | 'GET' | 'HEAD' | 'DELETE',
  key: string,
  now: Date,
  expiresSeconds = 900,
): Promise<string> {
  if (!/^[A-Za-z0-9/_-]+$/.test(key) || key.includes('..') || key.startsWith('/')) {
    throw new Error('invalid_object_key')
  }
  if (!Number.isInteger(expiresSeconds) || expiresSeconds < 60 || expiresSeconds > 3600) {
    throw new Error('invalid_expiry')
  }
  const endpoint = new URL(config.endpoint)
  const stamp = awsDate(now)
  const credential = `${config.accessKeyId}/${stamp.short}/${config.region}/s3/aws4_request`
  const params: Array<[string, string]> = [
    ['X-Amz-Algorithm', 'AWS4-HMAC-SHA256'],
    ['X-Amz-Credential', credential],
    ['X-Amz-Date', stamp.long],
    ['X-Amz-Expires', String(expiresSeconds)],
    ['X-Amz-SignedHeaders', 'host'],
  ]
  params.sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0)
  const canonicalQuery = params.map(([k, v]) => `${awsEncode(k)}=${awsEncode(v)}`).join('&')
  const path = objectUrlPath(config, key)
  const host = endpoint.host
  const canonicalRequest = [
    method,
    path,
    canonicalQuery,
    `host:${host}`,
    '',
    'host',
    'UNSIGNED-PAYLOAD',
  ].join('\n')
  const scope = `${stamp.short}/${config.region}/s3/aws4_request`
  const stringToSign = [
    'AWS4-HMAC-SHA256',
    stamp.long,
    scope,
    await sha256(canonicalRequest),
  ].join('\n')
  const dateKey = await hmac(`AWS4${config.secretAccessKey}`, stamp.short)
  const regionKey = await hmac(dateKey, config.region)
  const serviceKey = await hmac(regionKey, 's3')
  const signingKey = await hmac(serviceKey, 'aws4_request')
  const signature = hex(await hmac(signingKey, stringToSign))
  return `${config.endpoint}${path}?${canonicalQuery}&X-Amz-Signature=${signature}`
}

export function libraryObjectKey(userId: string, chunkId: string): string {
  return `owner/${userId}/chunks/${chunkId}`
}

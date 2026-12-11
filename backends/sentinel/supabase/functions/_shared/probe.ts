/* The probe (ENGINE.md, Verification and probe policy; dutiva-platform
   ADR-0024, decision 6): read-only by construction, aimed only at an asset
   row, never a free-form target.

   - `isPublicAddress`: public unicast only. Private, loopback, link-local,
     shared (CGNAT), multicast, documentation, benchmarking, reserved and
     unspecified ranges are refused, so nothing reaches Dutiva's own network
     or a cloud's metadata service. The native core holds the same table
     (`sentinel_address_public`).
   - `gate`: a passive check always evaluates; an internal asset is never
     probed; an active probe needs a verified asset and a tier within
     min(asset policy, organization ceiling); tier 2 needs declared ports,
     a current address proof, and the budget (one per asset per hour, 200
     active probes per organization a day).
   - `fetchSurface` (tier 1): what a browser does, a GET of the asset's own
     address and of declared paths, after every address the name resolves
     to is checked public. The request is then pinned to one of those exact
     addresses: the socket never resolves the name again, while TLS and the
     Host header still use the asset's name. A later DNS rebinding cannot
     move an in-flight probe onto a private address.
   - `connectScan` (tier 2): a TCP connect to each declared port on each
     proven address the name still resolves to; nothing is sent, a banner
     the service volunteers is read (256 bytes at most).
   - `fetchChallenge`: the file challenge read straight from one address
     (a plain HTTP GET over a socket to that IP), so a proof names the
     address that answered. */

// ── Addresses ───────────────────────────────────────────────────────────────

function v4(s: string): number[] | null {
  const m = s.match(/^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/)
  if (!m) return null
  const o = m.slice(1).map(Number)
  return o.every((n) => n <= 255) ? o : null
}

function v6(s: string): number[] | null {
  if (!s.includes(':')) return null
  let text = s.toLowerCase().replace(/^\[|\]$/g, '')
  // An embedded IPv4 tail (::ffff:1.2.3.4).
  const tail = text.match(/(\d+\.\d+\.\d+\.\d+)$/)
  if (tail) {
    const o = v4(tail[1])
    if (!o) return null
    text = text.slice(0, -tail[1].length) +
      `${((o[0] << 8) | o[1]).toString(16)}:${((o[2] << 8) | o[3]).toString(16)}`
  }
  const halves = text.split('::')
  if (halves.length > 2) return null
  const parse = (h: string) => (h === '' ? [] : h.split(':'))
  const head = parse(halves[0]), back = halves.length === 2 ? parse(halves[1]) : []
  const fill = halves.length === 2 ? 8 - head.length - back.length : 0
  if (fill < 0 || (halves.length === 1 && head.length !== 8)) return null
  const groups = [...head, ...Array(fill).fill('0'), ...back]
  if (groups.length !== 8 || !groups.every((g) => /^[0-9a-f]{1,4}$/.test(g))) return null
  return groups.map((g) => parseInt(g, 16))
}

function v4Public([a, b, c]: number[]): boolean {
  return !(
    a === 0 || a === 10 || a === 127 || a >= 224 ||
    (a === 100 && b >= 64 && b <= 127) ||
    (a === 169 && b === 254) ||
    (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && b === 168) ||
    (a === 192 && b === 0 && (c === 0 || c === 2)) ||
    (a === 198 && (b === 18 || b === 19)) ||
    (a === 198 && b === 51 && c === 100) ||
    (a === 203 && b === 0 && c === 113)
  )
}

export function isPublicAddress(addr: string): boolean {
  const a4 = v4(addr.trim())
  if (a4) return v4Public(a4)
  const s = v6(addr.trim())
  if (!s) return false
  // ::ffff:a.b.c.d is the IPv4 address.
  if (s.slice(0, 5).every((g) => g === 0) && s[5] === 0xffff) {
    return v4Public([s[6] >> 8, s[6] & 0xff, s[7] >> 8, s[7] & 0xff])
  }
  return (s[0] & 0xe000) === 0x2000 &&
    !(s[0] === 0x2001 && s[1] === 0x0db8) &&
    !(s[0] === 0x2001 && s[1] < 0x0200) &&
    s[0] !== 0x2002 &&
    !(s[0] === 0x3fff && s[1] < 0x1000)
}

// ── The gate ────────────────────────────────────────────────────────────────

export const ASSET_HOURLY = 1
export const ORG_DAILY = 200
export const MAX_PORTS = 64

export interface GateAsset {
  id: string
  identifier: string
  kind: string
  verification: string
  internal: boolean
  probe_max_tier: number
  probe_ports: number[]
}

export interface Proof {
  asset_id: string
  address: string
  expires_at: string
}

export type Refusal =
  | 'internal'
  | 'not_verified'
  | 'over_policy'
  | 'no_ports'
  | 'no_proof'
  | 'private_address'
  | 'rate_limited'
  | 'daily_ceiling'

/** Why a probe of `tier` may not run on `asset`; null when it may. */
export function gate(input: {
  asset: GateAsset
  ceiling: number
  tier: 0 | 1 | 2
  proofs: Proof[]
  budget: { assetHour: number; orgDay: number }
  now: Date
}): Refusal | null {
  const { asset, tier } = input
  if (tier === 0) return null
  if (asset.internal) return 'internal'
  if (asset.verification !== 'verified') return 'not_verified'
  if (tier > Math.min(asset.probe_max_tier, input.ceiling, 2)) return 'over_policy'
  if (tier === 2) {
    if (asset.probe_ports.length === 0) return 'no_ports'
    const current = input.proofs.filter((p) =>
      p.asset_id === asset.id && isPublicAddress(p.address) &&
      Date.parse(p.expires_at) > input.now.getTime()
    )
    if (current.length === 0) return 'no_proof'
    if (input.budget.assetHour >= ASSET_HOURLY) return 'rate_limited'
  }
  if (input.budget.orgDay >= ORG_DAILY) return 'daily_ceiling'
  return null
}

// ── Contact ─────────────────────────────────────────────────────────────────

export interface Net {
  /** A name's A and AAAA addresses; an IP resolves to itself. */
  resolve(name: string): Promise<string[]>
  /** Connects, reads what the service volunteers, closes. Sends nothing. */
  connect(
    address: string,
    port: number,
    timeoutMs: number,
  ): Promise<{ open: boolean; banner?: string }>
  /** One plain HTTP GET over a socket to `address`, `Host: host`; the body. */
  rawGet(
    address: string,
    port: number,
    host: string,
    path: string,
    timeoutMs: number,
  ): Promise<{ status: number; body: string } | null>
  /** One GET of `url` connected directly to the already validated `address`.
      TLS certificate verification/SNI and the Host header keep the asset's
      hostname; DNS is never consulted for the connection. Headers only — the
      probe does not need response bodies. */
  pinnedGet(
    address: string,
    url: string,
    host: string,
    timeoutMs: number,
  ): Promise<{ status: number; headers: Record<string, string> } | null>
}

/** The host part of an asset's identifier (an origin's host, or the name). */
export function hostOf(asset: { kind: string; identifier: string }): string {
  if (asset.kind === 'service' || asset.kind === 'deploy') {
    return new URL(asset.identifier).hostname.replace(/^\[|\]$/g, '')
  }
  return asset.identifier
}

/** Every address the asset's host resolves to, and whether all are public. */
export async function resolvePublic(net: Net, asset: { kind: string; identifier: string }) {
  const addresses = await net.resolve(hostOf(asset))
  return { addresses, allPublic: addresses.length > 0 && addresses.every(isPublicAddress) }
}

/** A tier-1 request refused because the asset's name resolved to an
    address that isn't public unicast. The callers log it as a refused probe
    ('private_address'). */
export class AddressRefused extends Error {
  readonly reason = 'private_address' as const
  constructor() {
    super('private_address')
  }
}

/** Tier 1: the asset's own page and declared paths, never following a
    redirect off it. The name is resolved once, every answer is validated,
    and every request is pinned to one of those exact addresses. */
export async function fetchSurface(net: Net, asset: GateAsset, forbiddenPaths: string[]) {
  const origin = asset.kind === 'service' || asset.kind === 'deploy'
    ? asset.identifier
    : `https://${asset.identifier}`
  const { addresses, allPublic } = await resolvePublic(net, asset)
  if (!allPublic) throw new AddressRefused()
  const host = hostOf(asset)

  const get = async (url: string) => {
    for (const address of addresses) {
      const res = await net.pinnedGet(address, url, host, 8000)
      if (res) return res
    }
    throw new Error('unreachable')
  }

  const res = await get(origin)
  let redirectsToHttps: boolean | null = null
  if (origin.startsWith('https://')) {
    try {
      const plain = await get(origin.replace(/^https:/, 'http:'))
      const loc = plain.headers['location'] ?? ''
      redirectsToHttps = plain.status >= 300 && plain.status < 400 && loc.startsWith('https://')
    } catch (e) {
      if (e instanceof AddressRefused) throw e
      redirectsToHttps = null
    }
  }
  const paths: { path: string; status: number }[] = []
  for (const path of forbiddenPaths.slice(0, 20)) {
    try {
      const r = await get(new URL(path, origin).toString())
      paths.push({ path, status: r.status })
    } catch (e) {
      if (e instanceof AddressRefused) throw e
      paths.push({ path, status: 0 })
    }
  }
  return { status: res.status, headers: res.headers, redirectsToHttps, paths }
}

/** Tier 2: proven addresses the name still resolves to, declared ports only. */
export async function connectScan(net: Net, asset: GateAsset, proofs: Proof[], now: Date) {
  const { addresses } = await resolvePublic(net, asset)
  const proven = new Set(
    proofs.filter((p) => p.asset_id === asset.id && Date.parse(p.expires_at) > now.getTime()).map((
      p,
    ) => p.address),
  )
  const targets = addresses.filter((a) => proven.has(a) && isPublicAddress(a))
  const ports = [...new Set(asset.probe_ports)].slice(0, MAX_PORTS)
  const open: { port: number; banner?: string }[] = []
  for (const address of targets) {
    for (const port of ports) {
      const r = await net.connect(address, port, 2000)
      if (r.open && !open.some((o) => o.port === port)) {
        open.push({ port, banner: r.banner?.slice(0, 256) })
      }
    }
  }
  return { addresses: targets, ports, open }
}

/** The file challenge, from one address. */
export async function fetchChallenge(
  net: Net,
  address: string,
  host: string,
  token: string,
): Promise<'ok' | 'mismatch' | 'unreachable'> {
  if (!isPublicAddress(address)) return 'unreachable'
  const r = await net.rawGet(address, 80, host, '/.well-known/sentinel-verify.txt', 5000)
  if (!r) return 'unreachable'
  if (r.status < 200 || r.status >= 300) return 'unreachable'
  return r.body.trim() === token ? 'ok' : 'mismatch'
}

type Socket = {
  read(p: Uint8Array): Promise<number | null>
  write(p: Uint8Array): Promise<number>
  close(): void
}

async function raceTimeout<T>(promise: Promise<T>, timeoutMs: number): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined
  try {
    return await Promise.race([
      promise,
      new Promise<T>((_, reject) => {
        timer = setTimeout(() => reject(new Error('timeout')), timeoutMs)
      }),
    ])
  } finally {
    clearTimeout(timer)
  }
}

async function writeAll(conn: Socket, bytes: Uint8Array) {
  for (let at = 0; at < bytes.length;) {
    at += await conn.write(bytes.subarray(at))
  }
}

function concatChunks(chunks: Uint8Array[]): Uint8Array {
  const size = chunks.reduce((n, c) => n + c.length, 0)
  const out = new Uint8Array(size)
  let at = 0
  for (const chunk of chunks) {
    out.set(chunk, at)
    at += chunk.length
  }
  return out
}

async function readResponseText(
  conn: Socket,
  timeoutMs: number,
  maxBytes: number,
  headersOnly: boolean,
) {
  const deadline = Date.now() + timeoutMs
  const chunks: Uint8Array[] = []
  let size = 0
  const buf = new Uint8Array(4096)
  while (size < maxBytes) {
    const left = deadline - Date.now()
    if (left <= 0) throw new Error('timeout')
    const n = await raceTimeout(conn.read(buf), left)
    if (n === null) break
    if (n > 0) {
      chunks.push(buf.slice(0, n))
      size += n
      const text = new TextDecoder().decode(concatChunks(chunks))
      if (headersOnly && text.includes('\r\n\r\n')) return text
    }
  }
  return new TextDecoder().decode(concatChunks(chunks))
}

function parseResponse(
  text: string,
): { status: number; headers: Record<string, string>; body: string } | null {
  const at = text.indexOf('\r\n\r\n')
  if (at < 0) return null
  const lines = text.slice(0, at).split('\r\n')
  const status = Number(lines[0]?.split(' ')[1] ?? 0)
  if (!Number.isFinite(status) || status <= 0) return null
  const headers: Record<string, string> = {}
  for (const line of lines.slice(1)) {
    const colon = line.indexOf(':')
    if (colon <= 0) continue
    const name = line.slice(0, colon).trim().toLowerCase()
    const value = line.slice(colon + 1).trim()
    headers[name] = headers[name] ? `${headers[name]}, ${value}` : value
  }
  return { status, headers, body: text.slice(at + 4) }
}

/** One HTTP(S) GET bound to a literal address. `host` remains the authority
    for TLS verification/SNI and Host while `address` alone decides where the
    socket goes; this is the anti-rebinding primitive tier 1 needs. */
async function socketGet(
  address: string,
  port: number,
  host: string,
  hostHeader: string,
  path: string,
  secure: boolean,
  timeoutMs: number,
  maxBytes: number,
  headersOnly: boolean,
): Promise<{ status: number; headers: Record<string, string>; body: string } | null> {
  let conn: Socket | null = null
  const started = Date.now()
  const remaining = () => {
    const left = timeoutMs - (Date.now() - started)
    if (left <= 0) throw new Error('timeout')
    return left
  }
  try {
    conn = await Deno.connect({
      hostname: address,
      port,
      transport: 'tcp',
      signal: AbortSignal.timeout(remaining()),
    })
    if (secure) {
      conn = await raceTimeout(Deno.startTls(conn as Deno.TcpConn, { hostname: host }), remaining())
    }
    await raceTimeout(
      writeAll(
        conn,
        new TextEncoder().encode(
          `GET ${path} HTTP/1.1\r\nHost: ${hostHeader}\r\nUser-Agent: DutivaSentinel-probe\r\nAccept: */*\r\nConnection: close\r\n\r\n`,
        ),
      ),
      remaining(),
    )
    const text = await readResponseText(conn, remaining(), maxBytes, headersOnly)
    return parseResponse(text)
  } catch {
    return null
  } finally {
    try {
      conn?.close()
    } catch {
      // Closed already.
    }
  }
}

/** The live network, in Deno. */
export const liveNet: Net = {
  async resolve(name) {
    if (v4(name) || v6(name)) return [name]
    const out: string[] = []
    for (const type of ['A', 'AAAA'] as const) {
      try {
        out.push(...(await Deno.resolveDns(name, type)))
      } catch {
        // No record of that type.
      }
    }
    return out
  },
  async connect(address, port, timeoutMs) {
    let conn: Deno.TcpConn | null = null
    try {
      conn = await Deno.connect({
        hostname: address,
        port,
        transport: 'tcp',
        signal: AbortSignal.timeout(timeoutMs),
      })
      const buf = new Uint8Array(256)
      const n = await Promise.race([
        conn.read(buf),
        new Promise<null>((ok) => setTimeout(() => ok(null), 500)),
      ])
      return {
        open: true,
        banner: n ? new TextDecoder().decode(buf.subarray(0, n)).trim() : undefined,
      }
    } catch {
      return { open: false }
    } finally {
      try {
        conn?.close()
      } catch {
        // Closed already.
      }
    }
  },
  async rawGet(address, port, host, path, timeoutMs) {
    const r = await socketGet(address, port, host, host, path, false, timeoutMs, 8192, false)
    return r ? { status: r.status, body: r.body } : null
  },
  async pinnedGet(address, url, host, timeoutMs) {
    try {
      const u = new URL(url)
      if (u.protocol !== 'https:' && u.protocol !== 'http:') return null
      const secure = u.protocol === 'https:'
      const port = u.port ? Number(u.port) : secure ? 443 : 80
      const path = `${u.pathname || '/'}${u.search}`
      const r = await socketGet(address, port, host, u.host, path, secure, timeoutMs, 16384, true)
      return r ? { status: r.status, headers: r.headers } : null
    } catch {
      return null
    }
  },
}

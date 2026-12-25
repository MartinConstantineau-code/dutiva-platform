/** Fixed-provider calls need a wall-clock ceiling as well as a body ceiling:
   a stalled provider must become the caller's ordinary failure, not consume
   the edge invocation indefinitely. This is transport evidence, not an SLA. */
export const FIXED_PROVIDER_TIMEOUT_MS = 15_000

export function providerFetch(
  input: string | URL | Request,
  init: RequestInit = {},
  timeoutMs = FIXED_PROVIDER_TIMEOUT_MS,
): Promise<Response> {
  if (init.signal) return fetch(input, init)
  return fetch(input, { ...init, signal: AbortSignal.timeout(timeoutMs) })
}

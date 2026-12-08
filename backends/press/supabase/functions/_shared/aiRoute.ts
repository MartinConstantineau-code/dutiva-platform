import type { Db } from './deps.ts'
import { resolveApiKey, type UpstreamProvider } from './modelUpstream.ts'

/**
 * Model-route lookup — ported from the portal's `_shared/aiRoute.ts` onto
 * Press's route keys (ASSISTANT.md, model routing):
 *
 *   press_ai         chat and every op
 *   press_ai_vision  a chat turn with an image (falls back to press_ai when
 *                    that route declares the `image` modality)
 *   press_geo        the sweep's answer checks (falls back to press_ai)
 *
 * Each key is tried in order; the first active route whose provider is
 * active wins, lowest `priority` first. The key comes only from the env var
 * the provider's `secret_ref` names.
 */
export interface ResolvedRoute {
  routeKey: string
  modelName: string
  providerKey: string
  provider: UpstreamProvider
  providerMetadata: unknown
  apiKey: string | null
  config: unknown
}

export const ROUTES = {
  ai: ['press_ai'],
  vision: ['press_ai_vision', 'press_ai'],
  geo: ['press_geo', 'press_ai'],
} as const

interface ProviderRow {
  provider_key: string
  base_url: string | null
  secret_ref: string | null
  status: string
  metadata?: unknown
}

export type RouteResult = { route: ResolvedRoute } | {
  error: 'cloud_off' | 'no_key' | 'route_lookup'
}

export async function resolveRoute(
  admin: Db,
  routeKeys: readonly string[],
  envGet: (name: string) => string | undefined,
): Promise<RouteResult> {
  for (const routeKey of routeKeys) {
    const { data: routes, error } = await admin
      .from('ai_model_routes')
      .select('id, model_name, config, provider_id, priority')
      .eq('route_key', routeKey)
      .eq('status', 'active')
      .order('priority', { ascending: true })
      .limit(5)
    if (error) return { error: 'route_lookup' }
    for (
      const row of (routes ?? []) as {
        model_name: string
        config: unknown
        provider_id: string | null
      }[]
    ) {
      if (!row.provider_id) continue
      const { data: p } = await admin
        .from('ai_model_providers')
        .select('provider_key, base_url, secret_ref, status, metadata')
        .eq('id', row.provider_id)
        .maybeSingle()
      const provider = p as ProviderRow | null
      if (!provider || provider.status !== 'active') continue
      const key = resolveApiKey(provider.secret_ref, envGet)
      if ('missingSecret' in key) return { error: 'no_key' }
      return {
        route: {
          routeKey,
          modelName: row.model_name,
          providerKey: provider.provider_key,
          provider: { base_url: provider.base_url, secret_ref: provider.secret_ref },
          providerMetadata: provider.metadata,
          apiKey: key.apiKey,
          config: row.config,
        },
      }
    }
  }
  return { error: 'cloud_off' }
}

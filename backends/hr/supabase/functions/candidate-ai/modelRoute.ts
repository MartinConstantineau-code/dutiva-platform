import type { SupabaseClient } from "npm:@supabase/supabase-js@2";

export interface CandidateModelProvider {
  id: string;
  provider_key: string;
  base_url: string;
  secret_ref: string | null;
  status: string;
}

export interface CandidateModelRoute {
  model_name: string;
  config: { max_tokens?: number; temperature?: number } | null;
}

export interface ActiveCandidateModelRoute {
  route: CandidateModelRoute;
  provider: CandidateModelProvider;
}

/** Looks up candidate_ai, then its configured advisor_chat fallback. Every
    rung inactive means the cloud is off — one typed refusal, no provider walk. */
export async function findCandidateModelRoute(
  adminClient: SupabaseClient,
): Promise<
  ActiveCandidateModelRoute | { error: "cloud_off" } | {
    error: string;
    status: 500;
  }
> {
  for (const routeKey of ["candidate_ai", "advisor_chat"]) {
    const { data: route, error: routeError } = await adminClient
      .from("ai_model_routes")
      .select(
        "id, model_name, config, provider:ai_model_providers(id, provider_key, base_url, secret_ref, status)",
      )
      .eq("route_key", routeKey)
      .eq("status", "active")
      .order("priority", { ascending: true })
      .limit(1)
      .maybeSingle();
    if (routeError) return { error: routeError.message, status: 500 };
    const provider = route?.provider as
      | CandidateModelProvider
      | null
      | undefined;
    if (route && provider && provider.status === "active") {
      return {
        route: {
          model_name: route.model_name,
          config: route.config as CandidateModelRoute["config"],
        },
        provider,
      };
    }
  }
  return { error: "cloud_off" };
}

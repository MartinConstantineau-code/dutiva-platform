import type { SupabaseClient } from "npm:@supabase/supabase-js@2";

export interface SupportProvider {
  provider_key: string;
  base_url: string;
  secret_ref: string | null;
  status: string;
}

export interface SupportModelRoute {
  model_name: string;
  config: unknown;
  provider: SupportProvider;
}

/** The support helper reuses advisor_chat. No active provider is cloud_off —
    never another endpoint, key or silent fallback. */
export async function findSupportAdvisorRoute(
  admin: SupabaseClient,
): Promise<SupportModelRoute | { error: "cloud_off" }> {
  const { data: route } = await admin
    .from("ai_model_routes")
    .select(
      "model_name, config, provider:ai_model_providers(provider_key, base_url, secret_ref, status)",
    )
    .eq("route_key", "advisor_chat")
    .eq("status", "active")
    .order("priority", { ascending: true })
    .limit(1)
    .maybeSingle();
  const provider = route?.provider as SupportProvider | null | undefined;
  if (!route || !provider || provider.status !== "active") {
    return { error: "cloud_off" };
  }
  return { ...(route as Omit<SupportModelRoute, "provider">), provider };
}

import { assertEquals } from "jsr:@std/assert";
import { activeModelRoute as sharedModelRoute } from "./aiRoute.ts";
import { activeModelRoute as advisorModelRoute } from "../advisor-chat/requestSetup.ts";
import { findCandidateModelRoute } from "../candidate-ai/modelRoute.ts";
import { findSupportAdvisorRoute } from "../support-firstline/modelRoute.ts";

function inactiveRouteClient() {
  const q: Record<string, unknown> = {
    select: () => q,
    eq: () => q,
    order: () => q,
    limit: () => q,
    maybeSingle: () =>
      Promise.resolve({
        data: {
          model_name: "model-off",
          config: null,
          provider: {
            id: "provider-off",
            provider_key: "provider-off",
            base_url: "https://provider.example",
            secret_ref: null,
            status: "inactive",
          },
        },
        error: null,
      }),
  };
  return { from: () => q };
}

async function withoutOutbound<T>(run: () => Promise<T>): Promise<[T, number]> {
  const originalFetch = globalThis.fetch;
  let outbound = 0;
  globalThis.fetch = ((...args: Parameters<typeof fetch>) => {
    outbound += 1;
    return originalFetch(...args);
  }) as typeof fetch;
  try {
    return [await run(), outbound];
  } finally {
    globalThis.fetch = originalFetch;
  }
}

Deno.test("advisor-chat: no enabled provider answers cloud_off before any outbound request", async () => {
  const [result, outbound] = await withoutOutbound(() =>
    advisorModelRoute(inactiveRouteClient() as never)
  );
  assertEquals(outbound, 0);
  assertEquals(result instanceof Response, true);
  const res = result as Response;
  assertEquals(res.status, 503);
  assertEquals(await res.json(), { error: "cloud_off" });
});

Deno.test("candidate-ai: no enabled provider resolves cloud_off before any outbound request", async () => {
  const [result, outbound] = await withoutOutbound(() =>
    findCandidateModelRoute(inactiveRouteClient() as never)
  );
  assertEquals(result, { error: "cloud_off" });
  assertEquals(outbound, 0);
});

Deno.test("support-firstline: no enabled provider resolves cloud_off before any outbound request", async () => {
  const [result, outbound] = await withoutOutbound(() =>
    findSupportAdvisorRoute(inactiveRouteClient() as never)
  );
  assertEquals(result, { error: "cloud_off" });
  assertEquals(outbound, 0);
});

Deno.test("health-ai shared route: no enabled provider resolves cloud_off before any outbound request", async () => {
  const [result, outbound] = await withoutOutbound(() =>
    sharedModelRoute(inactiveRouteClient() as never, [
      "health_ai",
      "advisor_chat",
    ])
  );
  assertEquals(result, { error: "cloud_off" });
  assertEquals(outbound, 0);
});

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const env = process.env;
let handler: (req: Request) => Promise<Response>;

const ready = {
  SUPABASE_URL: "https://sb.example",
  SUPABASE_SERVICE_ROLE_KEY: "k",
};

function call(auth?: string) {
  return handler(
    new Request("https://x/api/cron/sweep", auth ? { headers: { authorization: auth } } : {}),
  );
}

beforeEach(async () => {
  vi.resetModules();
  handler = (await import("./sweep.js")).default;
});

afterEach(() => {
  process.env = env;
  vi.unstubAllGlobals();
});

describe("api/cron/sweep", () => {
  it("rejects a missing or wrong bearer", async () => {
    process.env = { ...env, ...ready, INVEST_SWEEP_SECRET: "s3", CRON_SECRET: undefined };
    expect((await call()).status).toBe(401);
    expect((await call("Bearer nope")).status).toBe(401);
    expect((await call("Bearer s3x")).status).toBe(401);
  });

  it("rejects everything when no secret is configured", async () => {
    process.env = { ...env, ...ready, INVEST_SWEEP_SECRET: undefined, CRON_SECRET: undefined };
    expect((await call("Bearer ")).status).toBe(401);
    expect((await call("Bearer undefined")).status).toBe(401);
  });

  it("answers 202 on dispatch, never awaits", async () => {
    process.env = { ...env, ...ready, INVEST_SWEEP_SECRET: "s3", CRON_SECRET: undefined };
    const fetchSpy = vi.fn().mockResolvedValue(new Response("{}"));
    vi.stubGlobal("fetch", fetchSpy);
    const res = await call("Bearer s3");
    expect(res.status).toBe(202);
    expect(fetchSpy).toHaveBeenCalledOnce();
    const [url, init] = fetchSpy.mock.calls[0];
    expect(url).toBe("https://sb.example/functions/v1/invest-bot");
    expect(JSON.parse(init.body)).toEqual({ action: "run-all" });
    expect(init.headers["x-invest-sweep"]).toBe("s3");
    expect(init.signal).toBeInstanceOf(AbortSignal);
  });

  it("accepts Vercel's CRON_SECRET bearer and forwards the sweep secret", async () => {
    process.env = { ...env, ...ready, INVEST_SWEEP_SECRET: "s3", CRON_SECRET: "c9" };
    const fetchSpy = vi.fn().mockResolvedValue(new Response("{}"));
    vi.stubGlobal("fetch", fetchSpy);
    // With CRON_SECRET set, the sweep secret no longer authenticates the route.
    expect((await call("Bearer s3")).status).toBe(401);
    const res = await call("Bearer c9");
    expect(res.status).toBe(202);
    expect(fetchSpy.mock.calls[0][1].headers["x-invest-sweep"]).toBe("s3");
    expect(fetchSpy.mock.calls[0][1].signal).toBeInstanceOf(AbortSignal);
  });

  it("is misconfigured without the edge sweep secret", async () => {
    process.env = { ...env, ...ready, INVEST_SWEEP_SECRET: undefined, CRON_SECRET: "c9" };
    expect((await call("Bearer c9")).status).toBe(500);
  });
});

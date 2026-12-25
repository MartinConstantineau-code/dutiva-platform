import { assertEquals } from "jsr:@std/assert";
import {
  PORTAL_ACCOUNT_REQUEST_LIMIT,
  portalAccountHandler,
} from "../portal-account/handler.ts";
import {
  PORTAL_EMBED_REQUEST_LIMIT,
  portalEmbedHandler,
} from "../portal-embed/handler.ts";
import {
  COMMUNITY_SUBMIT_REQUEST_LIMIT,
  communitySubmitHandler,
} from "../community-submit/handler.ts";
import {
  COMMUNITY_REVIEW_REQUEST_LIMIT,
  communityReviewHandler,
} from "../community-review/handler.ts";

type Handler = (req: Request) => Promise<Response>;

function request(body: string, headers: Record<string, string> = {}): Request {
  return new Request("https://functions.example/wellness", {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body,
  });
}

function exactEnvelope(limit: number, action?: string): string {
  const base = JSON.stringify(
    action === undefined ? { pad: "" } : { action, pad: "" },
  );
  const pad = "x".repeat(limit - base.length);
  return base.replace('"pad":""', `"pad":"${pad}"`);
}

const noUserClient = () => ({
  auth: { getUser: () => Promise.resolve({ data: { user: null }, error: null }) },
});

const cases: [string, Handler, number, string | undefined][] = [
  [
    "portal-account",
    (req) => portalAccountHandler(req, noUserClient as never),
    PORTAL_ACCOUNT_REQUEST_LIMIT,
    undefined,
  ],
  [
    "portal-embed",
    (req) => portalEmbedHandler(req),
    PORTAL_EMBED_REQUEST_LIMIT,
    "revoke",
  ],
  [
    "community-submit",
    communitySubmitHandler,
    COMMUNITY_SUBMIT_REQUEST_LIMIT,
    "create_handle",
  ],
  [
    "community-review",
    communityReviewHandler,
    COMMUNITY_REVIEW_REQUEST_LIMIT,
    "digest",
  ],
];

for (const [name, handler, limit, action] of cases) {
  Deno.test(`${name}: a declared over-limit request envelope is refused before authentication`, async () => {
    const res = await handler(
      request("{}", { "content-length": String(limit + 1) }),
    );
    assertEquals(res.status, 413);
    assertEquals(await res.json(), { error: "request_too_large" });
  });

  Deno.test(`${name}: a valid envelope exactly at the transport ceiling reaches ordinary authentication`, async () => {
    const body = exactEnvelope(limit, action);
    assertEquals(body.length, limit);
    const res = await handler(request(body));
    assertEquals(res.status, 401);
    assertEquals(await res.json(), { error: "unauthorized" });
  });

  Deno.test(`${name}: a false small length cannot stream past the request ceiling`, async () => {
    const res = await handler(
      request(`${exactEnvelope(limit, action)} `, { "content-length": "4" }),
    );
    assertEquals(res.status, 413);
    assertEquals(await res.json(), { error: "request_too_large" });
  });

  Deno.test(`${name}: malformed and non-object JSON stay on ordinary authentication validation`, async () => {
    for (const body of ["not json", "null", "[]"]) {
      const res = await handler(request(body));
      assertEquals(res.status, 401);
      assertEquals(await res.json(), { error: "unauthorized" });
    }
  });
}

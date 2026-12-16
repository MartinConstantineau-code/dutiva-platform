import { assertEquals } from "jsr:@std/assert";
import { readJsonObjectAtMost } from "./httpBody.ts";
import {
  DELETE_PERSONAL_ACCOUNT_REQUEST_LIMIT,
  deletePersonalAccountHandler,
} from "../delete-personal-account/handler.ts";
import { ADVISOR_CHAT_REQUEST_LIMIT, readChatRequest } from "../advisor-chat/requestSetup.ts";

function request(body: string, headers: Record<string, string> = {}): Request {
  return new Request("https://functions.example/hr", {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body,
  });
}

function exactEnvelope(limit: number): string {
  const base = '{"pad":""}';
  const pad = "x".repeat(limit - base.length);
  return base.replace('"pad":""', `"pad":"${pad}"`);
}

const noUserClient = () => ({
  auth: { getUser: () => Promise.resolve({ data: { user: null }, error: null }) },
});

Deno.test("delete-personal-account: a declared over-limit envelope is refused before authentication", async () => {
  Deno.env.set("SUPABASE_URL", "https://example.invalid");
  Deno.env.set("SUPABASE_ANON_KEY", "anon");
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service");
  const res = await deletePersonalAccountHandler(
    request("{}", { "content-length": String(DELETE_PERSONAL_ACCOUNT_REQUEST_LIMIT + 1) }),
    noUserClient as never,
  );
  assertEquals(res.status, 413);
  assertEquals(await res.json(), { error: "request_too_large" });
});

Deno.test("delete-personal-account: an exact-ceiling envelope reaches ordinary authentication", async () => {
  const body = exactEnvelope(DELETE_PERSONAL_ACCOUNT_REQUEST_LIMIT);
  assertEquals(body.length, DELETE_PERSONAL_ACCOUNT_REQUEST_LIMIT);
  const res = await deletePersonalAccountHandler(request(body), noUserClient as never);
  assertEquals(res.status, 401);
  assertEquals(await res.json(), { error: "Invalid user token" });
});

Deno.test("delete-personal-account: malformed and non-object JSON stay on ordinary validation", async () => {
  for (const body of ["not json", "null", "[]"]) {
    const res = await deletePersonalAccountHandler(request(body), noUserClient as never);
    assertEquals(res.status, 401);
    assertEquals(await res.json(), { error: "Invalid user token" });
  }
});

Deno.test("advisor-chat: a declared over-limit multimodal envelope is refused before parsing", async () => {
  const result = await readChatRequest(
    request("{}", { "content-length": String(ADVISOR_CHAT_REQUEST_LIMIT + 1) }),
  );
  assertEquals(result instanceof Response, true);
  const res = result as Response;
  assertEquals(res.status, 413);
  assertEquals(await res.json(), { error: "request_too_large" });
});

Deno.test("the shared object reader keeps malformed JSON distinct from ordinary valid input", async () => {
  assertEquals(await readJsonObjectAtMost(request("not json"), 64), {});
  assertEquals(await readJsonObjectAtMost(request('{"message":"hi"}'), 64), { message: "hi" });
});

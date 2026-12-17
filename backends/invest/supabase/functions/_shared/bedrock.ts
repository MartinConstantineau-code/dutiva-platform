/**
 * bedrock.ts — the Amazon Bedrock rung (ADR-0005): managed inference that
 * stays in Canada. A `bedrock` provider row's `endpoint` names the AWS
 * region (`bedrock-runtime.ca-central-1.amazonaws.com`), `model` names a
 * model or inference-profile id, and `api_key_env` names the edge-secret
 * prefix the SigV4 credentials live under — `<P>_ACCESS_KEY_ID`,
 * `<P>_SECRET_ACCESS_KEY`, optional `<P>_SESSION_TOKEN`. Nothing AWS is
 * ever read from the holder or stored in the row.
 *
 * Canada only: the row is valid load only in ca-central-1 or ca-west-1
 * with a Canada-scoped id — the `ca.` cross-Region profile (routes only
 * between the two Canadian Regions, AWS 2026-10-27) or a bare in-region
 * model id. A `us.`/`global.`/other-geo id is refused at load, so a
 * miskeyed row can never route a holder's prompt out of the country.
 *
 * Calls go through the Converse API on the official AWS SDK for
 * JavaScript v3 — ConverseStream for text, Converse for image reads —
 * never hand-rolled signing. The SDK imports lazily so a disabled or
 * absent Bedrock rung costs a cold start nothing. The wire is a seam:
 * tests and evals inject a fake instead of touching AWS.
 */

/** The only Regions a `bedrock` row may name (data stays in Canada). */
export const BEDROCK_CANADA_REGIONS = ["ca-central-1", "ca-west-1"] as const;

/* AWS cross-Region profile ids are `<geo>.<model-id>`; bare ids are
   in-region models. Canada-only is an ALLOWLIST, not a denylist: a `ca.`
   profile or a bare id from a known model provider — anything else,
   including a geo scope AWS adds later, is refused. The provider names
   are the vendors Amazon Bedrock documents: Anthropic, Amazon (Nova,
   Titan), Cohere, Meta (Llama), Mistral, AI21, DeepSeek, Stability. */
const KNOWN_MODEL_PROVIDERS = new Set([
  "anthropic",
  "amazon",
  "cohere",
  "meta",
  "mistral",
  "ai21",
  "deepseek",
  "stability",
]);

/** Region named by a provider endpoint, or null when none parses. */
export function bedrockRegion(endpoint: string): string | null {
  const m = /([a-z]{2}-[a-z]+-\d)/.exec(String(endpoint ?? ""));
  return m ? m[1] : null;
}

/** True when the model/profile id keeps inference in Canada. */
export function bedrockCanadaModelOk(model: string): boolean {
  const prefix = String(model ?? "")
    .split(".")[0]
    .toLowerCase();
  return prefix === "ca" || KNOWN_MODEL_PROVIDERS.has(prefix);
}

/**
 * Whether the model can take image input — checked when a `bedrock` row
 * is loaded for `invest_ai_vision`, so a text-only model is refused for
 * that route instead of failing per image. Kept as a small allowlist of
 * multimodal families (Claude 3+, Nova lite/pro); extend as rows change.
 */
export function bedrockModelSees(model: string): boolean {
  return /anthropic\.claude-(3|4|5|opus|sonnet|haiku)|amazon\.nova-(lite|pro)/.test(
    String(model ?? ""),
  );
}

/** Why a provider row is refused for a route at load, or null when it stands. */
export function bedrockRouteError(
  p: { endpoint: string; model: string },
  route: string,
): string | null {
  const region = bedrockRegion(p.endpoint);
  if (!region || !BEDROCK_CANADA_REGIONS.includes(region as never)) {
    return "bedrock_region";
  }
  if (!bedrockCanadaModelOk(p.model)) return "bedrock_model_scope";
  if (route === "invest_ai_vision" && !bedrockModelSees(p.model)) return "bedrock_no_vision";
  return null;
}

export interface BedrockCreds {
  accessKeyId: string;
  secretAccessKey: string;
  sessionToken?: string;
}

/** SigV4 credentials from the edge secrets the row names — never the row itself. */
export function bedrockCreds(
  apiKeyEnv: string | null,
  env: { get(name: string): string | undefined } = Deno.env,
): BedrockCreds | null {
  if (!apiKeyEnv) return null;
  const accessKeyId = env.get(`${apiKeyEnv}_ACCESS_KEY_ID`);
  const secretAccessKey = env.get(`${apiKeyEnv}_SECRET_ACCESS_KEY`);
  if (!accessKeyId || !secretAccessKey) return null;
  const sessionToken = env.get(`${apiKeyEnv}_SESSION_TOKEN`);
  return { accessKeyId, secretAccessKey, ...(sessionToken ? { sessionToken } : {}) };
}

/* The SDK loads only when a Bedrock rung is actually called — a provider
   row that stays disabled never pays the ~900 KB module into cold start. */
type SdkModule = typeof import("npm:@aws-sdk/client-bedrock-runtime@3.1169.0");
let sdkModule: Promise<SdkModule> | null = null;
function sdk(): Promise<SdkModule> {
  return (sdkModule ??= import("npm:@aws-sdk/client-bedrock-runtime@3.1169.0"));
}

/** What a text call hands back — the same shape every rung reports. */
export interface BedrockReply {
  text: string;
  promptTokens: number | null;
  completionTokens: number | null;
  /** Time to the model's first streamed token — the eval's TTFT metric. */
  ttftMs: number | null;
  latencyMs: number;
}

/**
 * The transport seam — the real wire signs with the SDK; tests and evals
 * inject one that never leaves the process. Events mirror ConverseStream:
 * contentBlockDelta deltas carry `delta.text`, the terminal `metadata`
 * carries `usage.inputTokens`/`outputTokens`.
 */
export interface BedrockWire {
  streamText(
    args: {
      modelId: string;
      system: { text: string }[];
      messages: { role: string; content: { text?: string; image?: unknown }[] }[];
      inferenceConfig: { maxTokens: number; temperature: number };
    },
    signal?: AbortSignal,
  ): AsyncIterable<Record<string, unknown>>;
  streamImage(
    args: {
      modelId: string;
      messages: { role: string; content: { text?: string; image?: unknown }[] }[];
      inferenceConfig: { maxTokens: number; temperature: number };
    },
    signal?: AbortSignal,
  ): AsyncIterable<Record<string, unknown>>;
}

async function bedrockWire(p: {
  endpoint: string;
  apiKeyEnv: string | null;
}): Promise<BedrockWire> {
  const creds = bedrockCreds(p.apiKeyEnv);
  if (!creds) throw new Error("bedrock_credentials");
  const { BedrockRuntimeClient, ConverseStreamCommand } = await sdk();
  const client = new BedrockRuntimeClient({
    region: bedrockRegion(p.endpoint) ?? "ca-central-1",
    credentials: creds,
  });
  return {
    async *streamText(args, signal?: AbortSignal) {
      const res = await client.send(new ConverseStreamCommand(args as never), {
        abortSignal: signal,
      } as never);
      for await (const ev of res.stream ?? []) yield ev as unknown as Record<string, unknown>;
    },
    async *streamImage(args, signal?: AbortSignal) {
      const res = await client.send(new ConverseStreamCommand(args as never), {
        abortSignal: signal,
      } as never);
      for await (const ev of res.stream ?? []) yield ev as unknown as Record<string, unknown>;
    },
  };
}

const num = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? v : null);

/** The largest model text the adapter accumulates. This is edge-memory
    headroom for malformed or hostile upstream events, not output policy. */
export const BEDROCK_TEXT_RESPONSE_LIMIT = 1024 * 1024;

interface BedrockStreamRead {
  text: string;
  promptTokens: number | null;
  completionTokens: number | null;
  ttftMs: number | null;
}

const utf8 = new TextEncoder();

async function readBedrockStream(
  stream: AsyncIterable<Record<string, unknown>>,
  timeoutMs: number,
  started: number,
  deadline: AbortSignal,
): Promise<BedrockStreamRead> {
  let text = "";
  let textBytes = 0;
  let ttftMs: number | null = null;
  let promptTokens: number | null = null;
  let completionTokens: number | null = null;
  const it = stream[Symbol.asyncIterator]();
  /* One timeout for the whole stream, raced on every read — a fresh
     timer+listener per read would leak one pair per delta. */
  let timeoutReject: (e: Error) => void = () => {};
  const timer = setTimeout(
    () => timeoutReject(new Error("model_timeout")),
    Math.max(1, timeoutMs - (Date.now() - started)),
  );
  const onAbort = () => timeoutReject(new Error("model_timeout"));
  const timeout = new Promise<never>((_, rej) => {
    timeoutReject = rej;
  });
  deadline.addEventListener("abort", onAbort, { once: true });
  try {
    for (;;) {
      const { done, value: ev } = await Promise.race([it.next(), timeout]);
      if (done) break;
      const delta = (ev as { contentBlockDelta?: { delta?: { text?: string } } }).contentBlockDelta
        ?.delta?.text;
      if (typeof delta === "string" && delta) {
        const deltaBytes = utf8.encode(delta).byteLength;
        if (textBytes + deltaBytes > BEDROCK_TEXT_RESPONSE_LIMIT) {
          throw new Error("model_response_too_large");
        }
        if (ttftMs === null) ttftMs = Date.now() - started;
        textBytes += deltaBytes;
        text += delta;
      }
      const usage = (ev as { metadata?: { usage?: Record<string, number> } }).metadata?.usage;
      if (usage) {
        promptTokens = num(usage.inputTokens) ?? promptTokens;
        completionTokens = num(usage.outputTokens) ?? completionTokens;
      }
    }
  } finally {
    clearTimeout(timer);
    deadline.removeEventListener("abort", onAbort);
    /* An early exit (timeout, error) closes the stream — fire-and-forget:
       awaiting return() on a generator suspended on a stalled await
       would hang past the deadline. */
    void it.return?.().catch(() => {});
  }
  return { text, promptTokens, completionTokens, ttftMs };
}

/* A hung upstream gets the same bound every rung gets — the caller passes
   the turn's remaining budget. The signal reaches client.send, and each
   read of the stream races it too: a stall that sends no events still
   dies as model_timeout inside the budget, so the walk moves on. */
export async function bedrockConverse(
  p: { endpoint: string; model: string; apiKeyEnv: string | null },
  system: string,
  user: string,
  maxTokens: number,
  timeoutMs: number,
  wire?: BedrockWire,
): Promise<BedrockReply> {
  const started = Date.now();
  const deadline = AbortSignal.timeout(timeoutMs);
  const w = wire ?? (await bedrockWire(p));
  const stream = await w.streamText(
    {
      modelId: p.model,
      system: [{ text: system }],
      messages: [{ role: "user", content: [{ text: user }] }],
      inferenceConfig: { maxTokens, temperature: 0.2 },
    },
    deadline,
  );
  const read = await readBedrockStream(stream, timeoutMs, started, deadline);
  if (!read.text) throw new Error("model_empty");
  return { ...read, latencyMs: Date.now() - started };
}

/** Vision through the same API: the image rides a Converse content block. */
export async function bedrockConverseImage(
  p: { endpoint: string; model: string; apiKeyEnv: string | null },
  prompt: string,
  imageDataUrl: string,
  maxTokens: number,
  timeoutMs: number,
  wire?: BedrockWire,
): Promise<BedrockReply> {
  const m = /^data:(image\/(png|jpe?g|webp|gif));base64,(.*)$/s.exec(imageDataUrl);
  if (!m) throw new Error("bedrock_image_format");
  const format = m[2].replace("jpg", "jpeg") as "png" | "jpeg" | "webp" | "gif";
  const bytes = Uint8Array.from(atob(m[3]), (c) => c.charCodeAt(0));
  const started = Date.now();
  const deadline = AbortSignal.timeout(timeoutMs);
  const w = wire ?? (await bedrockWire(p));
  const stream = await w.streamImage(
    {
      modelId: p.model,
      messages: [
        {
          role: "user",
          content: [{ text: prompt }, { image: { format, source: { bytes } } }],
        },
      ],
      inferenceConfig: { maxTokens, temperature: 0.1 },
    },
    deadline,
  );
  const read = await readBedrockStream(stream, timeoutMs, started, deadline);
  if (!read.text) throw new Error("vision_empty");
  return { ...read, latencyMs: Date.now() - started };
}

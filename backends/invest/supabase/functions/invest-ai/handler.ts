/**
 * invest-ai — Tally. Actions:
 *   chat | draft-strategy | draft-thesis | draft-swot | draft-scan |
 *   review-memories | undo-chat-action | reaction | voice | news-digest
 *
 * The model proposes inside a declared action grammar; code disposes.
 * Every AI artifact lands reviewable — drafts and suggestions, never verdicts.
 * Telemetry records route/latency/tokens only — never message bodies or PII.
 */
import { type CrisisSignal, detectCrisis } from "../_shared/crisis.ts";
import { crisisReply } from "../_shared/crisisReply.ts";
import {
  adviceTier,
  buildDraftPrompt,
  chatSystemPrompt,
  collectContextFigure,
  collectMessageFigures,
  countAdviceWording,
  countBareCurrency,
  countBoilerplate,
  countCheckWording,
  countPortfolioBreaks,
  countProseRuleMismatch,
  countUnrounded,
  countUnverifiedFigures,
  DEDUPE_BY_IDENTITY_KINDS,
  dedupeReplyActions,
  DRAFT_FIELD_SPECS,
  draftSystemPrompt,
  dropInvalidSymbolActions,
  echoesPrompt,
  errorCode,
  extractReplyJson,
  flagSymbolConfusion,
  isLongDraft,
  leadingTickerMismatch,
  maskTriggerLevels,
  parseChatReply,
  parseDigestLines,
  parseDigestLinks,
  parseInvestChatAction,
  parseVoiceLine,
  postChatCompletion,
  readInvestModelJson,
  proseLevels,
  REACTION_VOCABULARY,
  ReplyContractError,
  routingPrefs,
  stripCitedSourceTail,
  suggestionTitle,
  TICKER,
  undoChatAction,
  verifyReplyClaims,
  verifyWhatIfFigures,
  WRITE_EVENT_VOCABULARY,
} from "../_shared/chat.ts";
import { digestLinkWord, shapeChatContext } from "../_shared/context.ts";
import { providerBaseUrl } from "../_shared/providerEndpointUrl.ts";
import { SYSTEM_DIGEST, SYSTEM_DIGEST_LINKS, SYSTEM_VOICE } from "../_shared/ambient.ts";
import { replyVoiceIssues } from "../_shared/plainVoice.ts";
import { DEPTH_MAX_SENTENCES, isDepthAsk } from "../_shared/depth.ts";
import {
  ANSWER_NOW,
  MAX_TOOL_ROUNDS,
  parseToolCalls,
  runToolRound,
  TOOL_RESULTS_MAX_CHARS,
  toolPromptBlock,
  type ToolResult,
  toolResultsBlock,
  toolTrace,
} from "../_shared/tools.ts";
import { readToolExecutors, readToolRegistry } from "../_shared/toolExec.ts";
import { callsExecutor } from "../_shared/callsTool.ts";
import { whatIfExecutor, whatIfLevers, whatIfResults } from "../_shared/whatIf.ts";
import { bedrockConverse, bedrockConverseImage, bedrockRouteError } from "../_shared/bedrock.ts";
import { charterContextSummary, hashCharterBody } from "../_shared/charterContext.ts";
import { gateClauseActions, interviewOpening } from "../_shared/charterClause.ts";
import { interviewMode, interviewSystemBlock } from "../../../src/data/charterInterview.ts";
import { loadCharters } from "../_shared/charter.ts";
import { normalizeBody } from "../../../src/data/charterRules.ts";
import { decDiv, decimalText, decMul, decRound, decSub } from "../../../src/data/fx.ts";
import {
  aiSpendReport,
  type CeilingDeps,
  costTelemetry,
  monthSpend,
  notifyStaffOnce,
  openSpendGate,
  allRungsSkippedByCeiling,
  rungSkippedByCeiling,
} from "../_shared/aiCost.ts";
import {
  callTimeout,
  CHAT_PROMPT_BUDGET_CHARS,
  cleanExtractedPositions,
  fitChatPrompt,
  MAX_TOKENS,
  startTurn,
  subTurn,
  takeRetry,
  type Turn,
  type ExtractedPosition,
} from "../_shared/limits.ts";
import {
  auditRun,
  caller,
  corsPreflight,
  isInternalDutivaAccount,
  json,
  loadBook,
  loadIntel,
  requireAccess,
  serviceClient,
  SSE_HEADERS,
} from "../_shared/db.ts";
import { markBook } from "../../../src/data/bookkeeping.ts";
import { compareOp, type MetricContext, observeMetric } from "../../../src/data/rules.ts";
import { normalizeChecks } from "../../../src/data/checks.ts";
import {
  isArchetype,
  lintErrors,
  lintThesis,
  normalizeDrawdown,
  normalizeDrivers,
  normalizeNextReview,
  type ThesisShape,
} from "../../../src/data/thesisSpec.ts";
import { snapKey, type StrategyRule } from "../../../src/data/types.ts";
import { expectationPayload } from "../../../src/data/expectations.ts";
import {
  EXPECTATION_CALIBRATION_REPORT_VERSION,
  expectationCalibrationReportEnvelope,
} from "../../../src/data/expectationCalibration.ts";
import {
  buildGuidanceConsensusDivergenceAtoms,
  type EvidenceAtom,
  isEvidenceAtomCommensurable,
} from "../../../src/data/evidenceAtoms.ts";
import { normalizeGuidanceAtoms } from "../../../src/data/guidance.ts";
import { fetchEquityExpectations } from "../_shared/market.ts";
import { fetchCanadianGuidanceDocument } from "../_shared/canadianGuidance.ts";
import { persistGuidanceDocuments } from "../_shared/guidanceDocuments.ts";
import { fetchSecGuidanceDocument } from "../_shared/secGuidance.ts";
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { GENAI_OFF } from "../../../src/data/genai.ts";
import { readJsonObjectAtMost } from "../_shared/httpBody.ts";

const ROUTE_CHAT = "invest_ai";
const ROUTE_VISION = "invest_ai_vision";
/* Ambient calls (voice lines, news digest) are high-frequency one-liners —
   they ride a separate cheap tier so the quality rung's cost only lands on
   turns a human actually reads. Same provider tables, different route key. */
const ROUTE_AMBIENT = "invest_ai_ambient";

const MODEL_ACTIONS = new Set([
  "draft-strategy",
  "draft-thesis",
  "draft-swot",
  "draft-scan",
  "draft-goal",
  "voice",
  "news-digest",
]);

/* The edge function's wall clock — 150 s on Supabase's free plan, 400 s
   on paid. Every model call and the draft batch finish inside it. */
const EDGE_WALL_MS = Number(Deno.env.get("EDGE_WALL_MS") ?? "") || 150_000;

/** Hard outer transport bound for one Tally request envelope. The useful
    payload is at most one attachment whose existing base64 cap is
    6,000,000 characters plus bounded text and small routing fields; this
    is an edge-memory ceiling, not a message-length policy. */
export const INVEST_AI_REQUEST_LIMIT = 8 * 1024 * 1024;

/* Burst and daily ceilings on model calls, per holder, across routes. */
const USAGE_BURST_PER_MIN = 8;
const USAGE_DAILY = 400;

/** Claim id, null when a ceiling is hit, "error" when the claim failed. */
async function claimUsage(
  sb: SupabaseClient,
  userId: string,
  route: string,
  /* A server-paced batch (one draft after another) isn't a burst of
     clicks — it claims against the daily ceiling only. */
  burstLimit = USAGE_BURST_PER_MIN,
): Promise<string | null | "error"> {
  const { data, error } = await sb.rpc("ai_claim_usage", {
    p_user: userId,
    p_route: route,
    p_units: 1,
    p_burst_limit: burstLimit,
    p_daily_limit: USAGE_DAILY,
  });
  if (error) return "error";
  return (data as string | null) ?? null;
}

/* The upfront actions share one settlement rule: a completed model-action
   response finalizes its claim; validation, unavailable providers and
   failures deny it. Without this the row stayed 'claimed' forever even
   though voice had already paid for (or never made) its model call. */
async function settleClaimedAction(
  sb: SupabaseClient,
  claimId: string | null,
  work: () => Promise<Response>,
): Promise<Response> {
  try {
    const res = await work();
    if (claimId) {
      await sb
        .from("ai_usage_claims")
        .update({ state: res.status < 400 ? "finalized" : "denied" })
        .eq("id", claimId);
    }
    return res;
  } catch (e) {
    if (claimId) {
      await sb.from("ai_usage_claims").update({ state: "denied" }).eq("id", claimId);
    }
    throw e;
  }
}

// Chat kinds map onto the suggestion vocabulary (DB check-constrained).
const SUGGESTION_KIND: Record<string, string> = {
  draft_positions: "extraction",
  add_watchlist: "watchlist",
  record_cash: "cash",
  propose_order: "order",
  pin_memory: "memory",
};

// ---------- attachments → vision extraction -------------------------------

interface AttachmentInput {
  name: string;
  mime: string;
  dataBase64?: string;
  storageKey?: string;
}

async function callVisionModel(
  p: Provider,
  prompt: string,
  imageDataUrl: string,
  turn: Turn,
): Promise<{
  text: string;
  latencyMs: number;
  promptTokens: number | null;
  completionTokens: number | null;
}> {
  /* Same bounds as text calls — a hung vision upstream used to hold the
     whole turn open with no timeout at all. */
  const timeout = callTimeout(turn);
  if (timeout === null) throw new Error("turn_deadline");
  const started = Date.now();
  if (p.kind === "bedrock") {
    return await bedrockConverseImage(p, prompt, imageDataUrl, MAX_TOKENS.vision, timeout);
  }
  const key = p.apiKeyEnv ? Deno.env.get(p.apiKeyEnv) : undefined;
  const endpoint = providerBaseUrl(p.endpoint);
  if (!endpoint) throw new Error("provider_endpoint_invalid");
  const res = await fetch(`${endpoint}/v1/chat/completions`, {
    method: "POST",
    redirect: "error",
    headers: {
      "content-type": "application/json",
      ...(key ? { authorization: `Bearer ${key}` } : {}),
    },
    signal: AbortSignal.timeout(timeout),
    body: JSON.stringify({
      model: p.model,
      temperature: 0.1,
      max_tokens: MAX_TOKENS.vision,
      ...routingPrefs(endpoint),
      messages: [
        {
          role: "user",
          content: [
            { type: "text", text: prompt },
            { type: "image_url", image_url: { url: imageDataUrl } },
          ],
        },
      ],
    }),
  });
  const latencyMs = Date.now() - started;
  if (!res.ok) throw new Error(`vision_http_${res.status}`);
  const j = (await readInvestModelJson(res)) as {
    choices?: { message?: { content?: unknown } }[];
    usage?: { prompt_tokens?: unknown; completion_tokens?: unknown };
  };
  const text = j?.choices?.[0]?.message?.content;
  if (typeof text !== "string") throw new Error("vision_empty");
  const n = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? v : null);
  return {
    text,
    latencyMs,
    promptTokens: n(j?.usage?.prompt_tokens),
    completionTokens: n(j?.usage?.completion_tokens),
  };
}

/** Tolerant positions extraction: first JSON object with a positions array. */
function extractPositions(text: string): ExtractedPosition[] {
  const j = ((): unknown => {
    const start = text.indexOf("{");
    const end = text.lastIndexOf("}");
    if (start < 0 || end <= start) return null;
    try {
      return JSON.parse(text.slice(start, end + 1));
    } catch {
      return null;
    }
  })();
  const arr = (j as { positions?: unknown[] } | null)?.positions;
  if (!Array.isArray(arr)) return [];
  return arr
    .map((p) => p as Record<string, unknown>)
    .filter((p) => typeof p.symbol === "string" && p.quantity !== undefined)
    .map((p) => ({
      symbol: String(p.symbol).toUpperCase(),
      quantity: String(p.quantity),
      ...(p.avgCost !== undefined ? { avgCost: String(p.avgCost) } : {}),
      ...(typeof p.currency === "string" ? { currency: p.currency } : {}),
    }));
}

/* Statement images, PDFs and plain-text exports — nothing executable or
   renderable as a page from the bucket. */
const ATTACHMENT_MIME = /^(image\/(png|jpeg|webp|gif|heic)|application\/pdf|text\/(plain|csv))$/;

/** The one ceiling gate every rung walk shares (ADR-0006). */
function ceilingDepsFor(sb: SupabaseClient, userId: string): CeilingDeps {
  return {
    spend: (id) => monthSpend(sb, id),
    telemetry: (ev) => telemetry(sb, userId, ev as never),
    notice: (key, kind, detail) => notifyStaffOnce(sb, key, kind, detail),
  };
}

async function ingestAttachments(
  sb: SupabaseClient,
  userId: string,
  messageId: string | null,
  consent: boolean,
  attachments: unknown,
  warnings: string[],
  turn: Turn,
): Promise<{ positions: ExtractedPosition[]; attachmentId: string | null }> {
  if (!Array.isArray(attachments) || attachments.length === 0) {
    return { positions: [], attachmentId: null };
  }
  /* The composer carries one attachment per turn. Enforcing that here keeps
     a direct caller from turning one chat claim into an unbounded batch of
     vision calls. */
  if (attachments.length > 1 && !warnings.includes("too_many_attachments")) {
    warnings.push("too_many_attachments");
  }
  attachments = attachments.slice(0, 1);
  const visionProviders = await resolveProviders(sb, ROUTE_VISION, consent);
  const gate = await openSpendGate(sb);
  const ceiling = ceilingDepsFor(sb, userId);
  const extracted: ExtractedPosition[] = [];
  let attachmentId: string | null = null;
  for (const a of attachments as AttachmentInput[]) {
    const mime = String(a?.mime ?? "");
    const sizeBytes = a?.dataBase64 ? Math.floor(a.dataBase64.length * 0.75) : 0;
    /* Checked before anything is written: the upload runs as the service
       role, so the key is always minted here (a client key could land in
       another holder's folder) and an oversized or unexpected file never
       reaches storage. */
    if (a?.dataBase64 && a.dataBase64.length > 6_000_000) {
      warnings.push("attachment_too_large");
      continue;
    }
    if (!ATTACHMENT_MIME.test(mime)) {
      if (!warnings.includes("attachment_unsupported")) {
        warnings.push("attachment_unsupported");
      }
      continue;
    }
    const storageKey = `chat/${userId}/${crypto.randomUUID()}`;
    const { data: row, error: rowErr } = await sb
      .from("invest_chat_attachments")
      .insert({
        user_id: userId,
        message_id: messageId,
        storage_key: storageKey,
        mime,
        size_bytes: sizeBytes,
        extraction_status: "pending",
      })
      .select("id")
      .single();
    if (rowErr || !row) {
      // Without the row there is no map back to the bytes: never store them.
      if (!warnings.includes("attachment_store_failed")) {
        warnings.push("attachment_store_failed");
      }
      continue;
    }
    attachmentId = row.id ?? null;
    /* The bytes persist under the row's storage_key — a metadata-only
       trail can't render the file it describes. Storage failures warn;
       the row still carries honest metadata. */
    if (a.dataBase64) {
      try {
        const bytes = Uint8Array.from(atob(a.dataBase64), (c) => c.charCodeAt(0));
        const { error } = await sb.storage.from("invest-chat").upload(storageKey, bytes, {
          contentType: mime || "application/octet-stream",
        });
        if (error && !warnings.includes("attachment_store_failed")) {
          warnings.push("attachment_store_failed");
        }
      } catch {
        if (!warnings.includes("attachment_store_failed")) {
          warnings.push("attachment_store_failed");
        }
      }
    }
    // Only images are read today — other stored files warn, never skip silently.
    if (!mime.startsWith("image/")) {
      if (!warnings.includes("attachment_unsupported")) {
        warnings.push("attachment_unsupported");
      }
      continue;
    }
    if (!a.dataBase64) continue;
    if (visionProviders.length === 0) {
      warnings.push("vision_no_route");
      continue;
    }
    /* Walk the vision rungs like text calls do, with telemetry per try;
       only rows that are a real ticker and a positive quantity file. */
    let read: {
      positions: ReturnType<typeof extractPositions>;
      dropped: number;
    } | null = null;
    for (const vp of visionProviders) {
      if (await rungSkippedByCeiling(ceiling, gate, vp, ROUTE_VISION)) continue;
      try {
        const r = await callVisionModel(
          vp,
          'Extract positions from this statement image. Reply JSON only: {"positions":[{"symbol":"X","quantity":"1","avgCost":"2","currency":"CAD"}]} — symbol is the ticker as printed, quantity the number of units, avgCost the cost per unit if shown, currency the three-letter currency when shown.',
          `data:${mime};base64,${a.dataBase64}`,
          turn,
        );
        await telemetry(sb, userId, {
          route: ROUTE_VISION,
          provider_id: vp.id,
          rung: vp.rung,
          latency_ms: r.latencyMs,
          prompt_tokens: r.promptTokens,
          completion_tokens: r.completionTokens,
          outcome: "ok",
          ...costTelemetry(gate.prices.get(vp.id), r.promptTokens, r.completionTokens),
        });
        const cleaned = cleanExtractedPositions(extractPositions(r.text));
        read = { positions: cleaned.kept, dropped: cleaned.dropped };
        break;
      } catch (e) {
        await telemetry(sb, userId, {
          route: ROUTE_VISION,
          provider_id: vp.id,
          rung: vp.rung,
          latency_ms: 0,
          outcome: "error",
          detail: {
            err: errorCode(e, e instanceof Error ? e.name : "unknown"),
          },
        });
      }
    }
    if (read) {
      extracted.push(...read.positions);
      if (read.dropped > 0) {
        warnings.push(`vision_rows_dropped:${read.dropped}`);
      }
      if (read.positions.length === 0) warnings.push("vision_empty");
    } else {
      warnings.push("vision_extraction_failed");
    }
    if (row) {
      await sb
        .from("invest_chat_attachments")
        .update({
          extraction_status: read?.positions.length ? "done" : "failed",
        })
        .eq("id", row.id);
    }
  }
  return { positions: extracted, attachmentId };
}

// ---------- SSE framing ----------------------------------------------------

/* The response opens before the turn runs, not after: a turn can sit
   silent for tens of seconds on a slow model call, and an open
   connection carrying zero bytes is what home proxies and middleboxes
   kill — the holder sees "reply didn't go through" on a turn that had
   already persisted. Send a comment line at once, keep the socket warm
   with heartbeat comments (SSE clients ignore them), then frame the
   outcome — delta chunks + done on success, a single error event
   carrying the inner status/body on failure. */
function sseChat(work: () => Promise<Response>): Response {
  const stream = new ReadableStream({
    async start(controller) {
      const enc = new TextEncoder();
      const send = (type: string, data: unknown) =>
        controller.enqueue(enc.encode(`event: ${type}\ndata: ${JSON.stringify(data)}\n\n`));
      try {
        controller.enqueue(enc.encode(`: open\n\n`));
      } catch {
        /* holder already gone — run anyway, the turn still persists */
      }
      const hb = setInterval(() => {
        try {
          controller.enqueue(enc.encode(`: hb\n\n`));
        } catch {
          /* gone mid-turn — the work still lands server-side */
        }
      }, 5000);
      try {
        const res = await work();
        if (res.ok) {
          const payload = (await res.json()) as {
            reply?: { en?: string };
          };
          // Progressive UI contract: delta events then a terminal done.
          const words = String(payload.reply?.en ?? "").split(/(\s+)/);
          for (let i = 0; i < words.length; i += 8) {
            send("delta", { text: words.slice(i, i + 8).join("") });
          }
          send("done", payload);
        } else {
          let errBody: unknown = { error: "request_failed" };
          try {
            errBody = await res.json();
          } catch {
            /* opaque body — the status is the whole story */
          }
          send("error", { status: res.status, body: errBody });
        }
      } catch {
        try {
          send("error", { status: 500, body: { error: "stream_error" } });
        } catch {
          /* stream already gone */
        }
      } finally {
        clearInterval(hb);
        try {
          controller.close();
        } catch {
          /* already closed */
        }
      }
    },
  });
  return new Response(stream, { headers: SSE_HEADERS });
}

// ---------- provider chain: self-hosted → cloud(consent) ----------

interface Provider {
  id: string;
  /** Where it runs — 'self_hosted' (Dutiva's server) or 'cloud'. */
  kind: string;
  endpoint: string;
  model: string;
  apiKeyEnv: string | null;
  requiresConsent: boolean;
  rung: number;
}

/** Where a provider runs, as the holder reads it (meta.where). */
function whereOf(p: { kind: string }): "dutiva" | "canada" | "cloud" {
  return p.kind === "self_hosted" ? "dutiva" : p.kind === "bedrock" ? "canada" : "cloud";
}

async function resolveProviders(
  sb: SupabaseClient,
  route: string,
  hasConsent: boolean,
): Promise<Provider[]> {
  const { data: routes } = await sb
    .from("ai_model_routes")
    .select("rung, provider_id, requires_consent")
    .eq("route", route)
    .eq("enabled", true)
    .order("rung", { ascending: true });
  if (!routes?.length) return [];
  const ids = routes.map((r) => r.provider_id);
  const { data: providers } = await sb
    .from("ai_model_providers")
    .select("id, kind, endpoint, model, api_key_env, enabled")
    .in("id", ids)
    .eq("enabled", true);
  const byId = new Map((providers ?? []).map((p) => [p.id, p]));
  const out: Provider[] = [];
  for (const r of routes) {
    const p = byId.get(r.provider_id);
    if (!p) continue;
    if (r.requires_consent && !hasConsent) continue; // consent-gated rung skipped
    /* A `bedrock` row that would leave Canada — wrong region, a us./global.
       profile — is refused at load: the rung drops before a prompt ever
       reaches it, and the warn names the row for ops. */
    if (p.kind === "bedrock") {
      const why = bedrockRouteError({ endpoint: p.endpoint, model: p.model }, route);
      if (why) {
        console.warn(`provider ${p.id} refused for ${route}: ${why}`);
        continue;
      }
    }
    const endpoint = p.kind === "bedrock" ? p.endpoint : providerBaseUrl(p.endpoint);
    if (!endpoint) continue;
    out.push({
      id: p.id,
      kind: String(p.kind ?? "cloud"),
      endpoint,
      model: p.model,
      apiKeyEnv: p.api_key_env,
      requiresConsent: r.requires_consent,
      rung: r.rung,
    });
  }
  return out;
}

/* Where Tally runs, for the You page: each route's rungs in order (model
   names and where they run — never endpoints or key names), whether the
   holder's cloud setting lets each one answer, and what answered last.
   Read-only; no model call, no usage claim. */
async function modelStatus(
  sb: SupabaseClient,
  userId: string,
  consent: boolean,
  internal = false,
): Promise<Response> {
  const { data: routes } = await sb
    .from("ai_model_routes")
    .select("route, rung, provider_id, requires_consent, enabled")
    .in("route", [ROUTE_CHAT, ROUTE_AMBIENT, ROUTE_VISION])
    .order("rung", { ascending: true });
  const { data: providers } = await sb
    .from("ai_model_providers")
    .select("id, kind, model, enabled");
  const byId = new Map((providers ?? []).map((p) => [String(p.id), p]));
  const rungs = (routes ?? []).flatMap((r) => {
    const p = byId.get(String(r.provider_id));
    if (!p) return [];
    const on = r.enabled !== false && p.enabled !== false;
    return [
      {
        route: String(r.route),
        rung: Number(r.rung),
        model: String(p.model),
        where: whereOf({ kind: String(p.kind ?? "cloud") }),
        requiresConsent: r.requires_consent === true,
        // Would this rung answer for this holder today?
        active: on && (!r.requires_consent || consent),
      },
    ];
  });
  const { data: last } = await sb
    .from("ai_telemetry_events")
    .select("route, provider_id, created_at")
    .eq("user_id", userId)
    .eq("outcome", "ok")
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  const lp = last ? byId.get(String(last.provider_id)) : undefined;
  return json({
    consent,
    rungs,
    last: lp
      ? {
          route: String(last!.route),
          model: String(lp.model),
          where: whereOf({ kind: String(lp.kind ?? "cloud") }),
          at: String(last!.created_at),
        }
      : null,
    /* ADR-0006 — the staff view: daily cost by route, the month against
       each ceiling, open notices. Aggregates only; the holder asking
       gets the same shape minus this block. */
    ...(internal ? { spend: await aiSpendReport(sb) } : {}),
  });
}

async function callModel(
  p: Provider,
  system: string,
  user: string,
  turn: Turn,
  maxTokens: number,
): Promise<{
  text: string;
  promptTokens: number | null;
  completionTokens: number | null;
  latencyMs: number;
}> {
  /* A cold-loading tuned model can take most of a minute — a bounded
     wait keeps a hung upstream from pinning the invocation open, and the
     turn's own deadline keeps the last call inside the edge wall clock. */
  const timeout = callTimeout(turn);
  if (timeout === null) throw new Error("turn_deadline");
  const started = Date.now();
  /* The Bedrock rung speaks ConverseStream through the AWS SDK, not the
     OpenAI-compatible wire — same reply contract back. */
  if (p.kind === "bedrock") {
    const r = await bedrockConverse(p, system, user, maxTokens, timeout);
    return {
      text: r.text,
      promptTokens: r.promptTokens,
      completionTokens: r.completionTokens,
      latencyMs: r.latencyMs,
    };
  }
  const key = p.apiKeyEnv ? Deno.env.get(p.apiKeyEnv) : undefined;
  const r = await postChatCompletion({
    endpoint: p.endpoint,
    apiKey: key,
    model: p.model,
    system,
    user,
    maxTokens,
    signal: AbortSignal.timeout(timeout),
  });
  return {
    text: r.text,
    promptTokens: r.promptTokens,
    completionTokens: r.completionTokens,
    latencyMs: Date.now() - started,
  };
}

/* One bounded retry on transient upstream failure — a cold-loading model
   throws fetch/timeout/5xx/empty flakes that heal on the second shot; a
   4xx (a bad request stays bad) doesn't, so it passes straight through.
   The retry comes out of the turn's single retry budget (limits.ts), so a
   flake and a contract repair can't both spend one on the same turn. */
async function callModelRetry(
  p: Provider,
  system: string,
  user: string,
  turn: Turn,
  maxTokens: number,
): ReturnType<typeof callModel> {
  try {
    return await callModel(p, system, user, turn, maxTokens);
  } catch (e) {
    const msg = e instanceof Error ? e.message : "";
    if (/^model_http_4/.test(msg) || msg === "turn_deadline" || !takeRetry(turn)) throw e;
    return await callModel(p, system, user, turn, maxTokens);
  }
}

// ---------- context block: numbers the reply may cite ----------

async function buildContext(sb: SupabaseClient, userId: string) {
  const book = await loadBook(sb, userId);
  const intel = await loadIntel(sb, userId);
  /* The holder's own Charter — draft first, else the signed one — so a
     turn can answer with the plan's own numbers. Read-only context,
     never instructions, scoped to this turn only. */
  const charters = await loadCharters(sb, userId).catch(() => []);
  const charter =
    charters.find((c) => c.status === "draft") ??
    charters.find((c) => c.status === "signed") ??
    null;
  /* pin_memory is in the action grammar — the model is taught it can
     remember, so its pins have to come back around. An action kind that
     writes into a void would be capability advertising. */
  /* What the Ask Tally buttons ask about has to be here to be answered:
     the holder's posture, the alerts that went off lately. */
  const memoryNow = new Date().toISOString();
  const [{ data: mems }, { data: prof }, { data: fired }] = await Promise.all([
    sb
      .from("invest_memory_items")
      .select("kind, subject_kind, subject_ref, text")
      .eq("user_id", userId)
      .is("deleted_at", null)
      .not("confirmed_at", "is", null)
      .not("assistant_consent_at", "is", null)
      .or(`expires_at.is.null,expires_at.gt.${memoryNow}`)
      .or(`review_at.is.null,review_at.gt.${memoryNow}`)
      .order("updated_at", { ascending: false })
      .limit(15),
    sb
      .from("invest_user_profile")
      .select("risk,horizon,goal,mandate")
      .eq("user_id", userId)
      .maybeSingle(),
    sb
      .from("invest_signals")
      .select("title, symbol, body, created_at")
      .eq("user_id", userId)
      .neq("status", "dismissed")
      .gte("created_at", new Date(Date.now() - 14 * 86_400_000).toISOString())
      .order("created_at", { ascending: false })
      .limit(8),
  ]);
  const base =
    (book.accounts.find((a) => a.status === "active") ?? book.accounts[0])?.baseCurrency ?? "CAD";
  const marked = markBook(book.positions, book.accounts, book.snapshots, book.fxRates, base);
  const sources = new Set<string>(["book", "marks", "strategies", "theses", "goals"]);
  // Numbers the reply may legitimately cite — claim verification runs against this set.
  const { ctx, numbers } = shapeChatContext({
    marked: {
      totalValue: marked.totalValue,
      cashTotal: marked.cashTotal,
      positions: marked.positions.map((p) => ({
        symbol: p.position.symbol,
        // The quote feed's company name — the model otherwise binds a ticker
        // to a business from recall, which is how an AMAT card came out
        // describing AMD.
        name:
          book.snapshots.get(snapKey(p.position.assetClass, p.position.symbol))?.quoteName ?? null,
        quantity: p.position.quantity,
        avgCost: p.position.avgCost,
        avgCostCcy: p.position.currency,
        price: p.mark,
        priceCcy: p.markCcy,
        valueBase: p.valueBase,
        weightPct: p.weightPct,
        unrealizedGainPct: p.unrealizedGainPct,
      })),
    },
    baseCurrency: base,
    watchlist: [...book.watchSymbols.keys()],
    alerts: intel.strategies,
    checkups: intel.theses,
    goals: intel.goals,
    recentAlerts: (fired ?? []).map((s) => ({
      title: String(s.title ?? ""),
      symbol: s.symbol as string | null,
      observed: s.body,
      at: String(s.created_at ?? ""),
    })),
    holder: prof as Record<string, unknown> | null,
    memories: (mems ?? []).map((x) => ({
      kind: String(x.kind),
      symbol: x.subject_kind === "symbol" ? (x.subject_ref as string | null) : null,
      text: String(x.text),
    })),
  });
  const held = new Set(marked.positions.map((p) => p.position.symbol.toUpperCase()));
  /* The holder's own asset class for a symbol — get_quote prices a held
     coin as crypto, not as a same-named listed ticker. */
  const classes = new Map<string, string>();
  for (const [sym, cls] of book.watchSymbols) {
    classes.set(sym.toUpperCase(), cls);
  }
  for (const p of book.positions) {
    classes.set(p.symbol.toUpperCase(), p.assetClass);
  }
  /* What's invested — the what-if projection's binding profile reads
     it the way charterEval does. */
  const investable = Number(marked.totalValue);
  return {
    ctx,
    sources,
    numbers,
    held,
    classes,
    charter,
    investable: Number.isFinite(investable) ? investable : null,
    currency: base,
  };
}

/** Stable key fragment from payload identity fields — never free text. */
export function suggestionKeyPart(payload: Record<string, unknown>): string {
  /* A clause's identity is the field it would write — two re-drafts for
     the same article+field are revisions, not two cards. */
  const clause =
    payload.article && payload.field ? `${payload.article}:${payload.field}` : payload.article;
  const id =
    payload.attachmentId ?? payload.symbol ?? payload.strategyId ?? payload.accountId ?? clause ??
    payload.id ?? "";
  return String(id).slice(0, 40) || "x";
}

/** FNV-1a over the canonical payload — content identity for dedupe keys. */
function payloadHash(payload: unknown): string {
  const s = JSON.stringify(payload);
  let h = 0x811c9dc5;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h.toString(16);
}

/** Warning codes reduced to their kind — "unverified_number:72" is a
    holder's figure; "unverified_number" is a rate. A clause refusal's
    code IS the kind — the rule it broke is the measurement. */
function warningKinds(warnings: string[]): string[] {
  return [...new Set(warnings.map((w) => (w.startsWith("clause_refused:") ? w : w.split(":")[0])))];
}

async function telemetry(
  sb: SupabaseClient,
  userId: string,
  e: Record<string, unknown>,
): Promise<void> {
  await sb.from("ai_telemetry_events").insert({ user_id: userId, ...e });
}

/** Files a crisis turn: the holder's words and Tally's fixed reply, in
    the claimed thread or a new one; no model, no provider, no usage
    claim. The payload has a chat turn's shape, marked `crisis`. */
async function crisisTurn(
  sb: SupabaseClient,
  userId: string,
  claimedThread: string | null,
  text: string,
  signal: CrisisSignal,
): Promise<Response> {
  let threadId = claimedThread;
  if (!threadId) {
    const { data: t } = await sb
      .from("invest_chat_threads")
      .insert({ user_id: userId, title: text.trim().slice(0, 60) })
      .select("id")
      .single();
    threadId = t?.id ?? null;
  }
  if (!threadId) return json({ error: "thread_failed" }, 500);
  const reply = crisisReply(signal);
  await sb.from("invest_chat_messages").insert({
    thread_id: threadId,
    user_id: userId,
    role: "user",
    content: text.trim(),
  });
  const { data: msg } = await sb
    .from("invest_chat_messages")
    .insert({
      thread_id: threadId,
      user_id: userId,
      role: "assistant",
      content: reply.en,
      action: { fr: reply.fr, actions: [], warnings: [], crisis: true },
      sources: [],
      meta: { provider: "none", crisis: true },
    })
    .select("id")
    .single();
  return json({
    ok: true,
    threadId,
    messageId: msg?.id ?? null,
    reply,
    sources: [],
    actions: [],
    warnings: [],
    tools: [],
    crisis: true,
  });
}

async function chat(
  sb: SupabaseClient,
  userId: string,
  consent: boolean,
  internal: boolean,
  body: Record<string, unknown>,
  turn: Turn,
): Promise<Response> {
  const text = String(body.text ?? "").slice(0, 8000);
  const hasAttachments = Array.isArray(body.attachments) && body.attachments.length > 0;
  if (!text.trim() && !hasAttachments) {
    return json({ error: "empty_message" }, 400);
  }

  /* A client-supplied threadId must resolve to this holder's thread —
     the service role writes across RLS, so without the check a bearer
     token could file messages into another holder's transcript. */
  const claimedThread = typeof body.threadId === "string" ? body.threadId : null;
  if (claimedThread) {
    const { data: owned } = await sb
      .from("invest_chat_threads")
      .select("id")
      .eq("id", claimedThread)
      .eq("user_id", userId)
      .maybeSingle();
    if (!owned) return json({ error: "thread_not_found" }, 404);
  }
  /* A crisis turn (phase 4 of the native plan): fixed words and the
     9-8-8 route, before any usage claim, context read or provider. The
     turn never reaches a model. */
  const signal = detectCrisis(text);
  if (signal.self || signal.others) {
    return await crisisTurn(sb, userId, claimedThread, text, signal);
  }
  /* Conversational continuity — the model otherwise answers each turn
     stateless, so "the second one" and "what did you file" have no
     referents. The thread's recent turns ride the prompt; a new thread
     has none to carry. */
  let history: { role: string; content: string }[] = [];
  if (claimedThread) {
    const { data: turns } = await sb
      .from("invest_chat_messages")
      .select("role, content")
      .eq("thread_id", claimedThread)
      /* Owner's rows and conversational roles only — a 'system' row or a
         row someone else wrote into this thread never rides the prompt. */
      .eq("user_id", userId)
      .in("role", ["user", "assistant"])
      .order("created_at", { ascending: false })
      .limit(12);
    history = (turns ?? []).reverse().map((m) => ({
      role: String(m.role),
      content: String(m.content).slice(0, 600),
    }));
  }
  const attachNames = hasAttachments
    ? (body.attachments as { name?: string }[])
        .map((a) => a.name)
        .filter(Boolean)
        .join(", ")
    : "";

  // Usage claim before the model call — ceilings enforced, fail closed,
  // never refunded.
  const claimed = await claimUsage(sb, userId, ROUTE_CHAT);
  if (claimed === "error") return json({ error: "usage_claim_failed" }, 402);
  if (claimed === null) return json({ error: "rate_limited" }, 429);
  const claim = { id: claimed };

  const providers = await resolveProviders(sb, ROUTE_CHAT, consent);
  if (providers.length === 0) {
    await sb.from("ai_usage_claims").update({ state: "denied" }).eq("id", claim.id);
    return json({ error: "cloud_off" }, 503);
  }
  /* ADR-0006 — prices and ceilings are data, loaded once per turn. An
     unpriced or tokenless call logs a null cost rather than a guess; a
     rung at its Toronto monthly ceiling stops serving and the turn
     walks on. Every rung walk in this file goes through the same gate. */
  const gate = await openSpendGate(sb);
  const ceiling = ceilingDepsFor(sb, userId);

  const { ctx, sources, numbers, held, classes, charter, investable, currency } =
    await buildContext(sb, userId);
  /* The Charter body once, for the clause gate and the what-if read —
     normalized the same way on every use (a malformed stored body gates
     nothing and crashes nothing, W2). */
  let charterBody: ReturnType<typeof normalizeBody> | undefined;
  try {
    charterBody = charter?.body ? normalizeBody(charter.body) : undefined;
  } catch {
    charterBody = undefined;
  }
  /* Interview mode (CHARTER.md step 6): the request's own fields decide —
     mode+article, never the prompt text. The full Charter context and
     the clause action exist only inside an interview (TALLY.md); outside
     one, a short status line is all Tally sees of the Charter. */
  const interview = interviewMode(body);
  /* A turn opens the interview when the thread holds no earlier
     interview turn for this article — the server decides from stored
     turns (user messages stamped meta.interviewArticle), never from a
     client flag, so an aborted first send or a rewritten opening still
     opens correctly. A fresh thread always opens. */
  const opening = interview
    ? await interviewOpening(sb, claimedThread, userId, interview.article)
    : false;
  if (interview) {
    const charterCtx = charterContextSummary(charter, interview.article);
    if (charterCtx) ctx.charter = charterCtx;
  } else if (charter) {
    ctx.charterStatus = `${charter.status} v${charter.version}`;
  }
  /* A2 goals by id and name — the what_if call names one of them (or
     the holder's own words for it); the list is tiny and read-only. */
  if (charterBody) {
    ctx.charterGoals = charterBody.goals.map((g) => ({
      id: g.id,
      name: g.name,
    }));
  }
  /* Figures the holder supplied are traceable — echoing one back is not
     a claim. Kept apart too: on a what-if turn the card's figures plus
     this set are the whole permitted figure space (D41). */
  const holderFigures = new Set<string>();
  collectMessageFigures(holderFigures, text);
  for (const f of holderFigures) numbers.add(f);
  /* The prompt fits the window or the server cuts its start — the
     portfolio. Oldest history goes first, then memories, recent alerts
     and the watchlist; what was cut is counted in telemetry. */
  /* Depth mode (D36) × interview (step 6): an analysis ask gets the
     structured voice and a bigger output cap, paid from the prompt
     budget — but only on the holder's own words; the opening turn the
     server derived never reads as a depth ask. */
  const depth = isDepthAsk(text) && !(interview && opening);
  const chatCap = depth ? MAX_TOKENS.chatDeep : MAX_TOKENS.chat;
  const depthChars = depth ? (MAX_TOKENS.chatDeep - MAX_TOKENS.chat) * 4 : 0;
  // The interview block counts against the same budget — off the fitted prompt.
  const interviewBlock = interview ? `\n\n${interviewSystemBlock(interview.article)}` : "";
  /* Room is kept for the tool rounds' results, so a tool turn fits too. */
  const fitted = fitChatPrompt(
    ctx,
    history,
    text,
    CHAT_PROMPT_BUDGET_CHARS -
      MAX_TOOL_ROUNDS * TOOL_RESULTS_MAX_CHARS -
      depthChars -
      interviewBlock.length,
  );
  const user = fitted.user;
  /* Read tools (AGENTS.md rule 8): a live quote and a news search always;
     a general web search when a provider key is set. The gate in tools.ts
     runs on every call; results come back as TOOL_RESULTS, and what they
     hold becomes citable — sources by id, figures into the number set. */
  const braveKey = Deno.env.get("BRAVE_SEARCH_API_KEY") ?? "";
  /* what_if registers only when a Charter exists — the read needs a
     body to project over (draft first, else the signed one). */
  const registry = readToolRegistry({
    webSearch: !!braveKey,
    whatIf: !!charterBody,
    /* The holder's own calls (dutiva-platform ADR-0036): internal tier only. */
    calls: internal,
  });
  const executors = readToolExecutors({
    assetClassOf: (s) => classes.get(s.toUpperCase()) as never,
    braveKey: braveKey || undefined,
  });
  if (internal) executors.read_calls = callsExecutor({ sb, userId });
  if (charterBody) {
    executors.what_if = whatIfExecutor({
      body: charterBody,
      investable,
      currency,
    });
  }
  /* Depth mode × interview (D36, step 6): an "explain"/"compare" ask
     keeps the interview's one-or-two-questions contract while the
     explanation gets the depth cap — the block tells Tally to explain
     fully, then return to the next question. */
  const system = chatSystemPrompt(internal, toolPromptBlock(registry), depth) + interviewBlock;
  const used: ToolResult[] = [];

  let out: {
    text: string;
    latencyMs: number;
    provider: Provider;
    promptTokens: number | null;
    completionTokens: number | null;
  } | null = null;
  let reply: ReturnType<typeof parseChatReply> | null = null;
  let lastErr: unknown = null;
  let ceilingSkipped = 0;
  for (const p of providers) {
    /* A rung at its Toronto monthly ceiling stops serving — telemetered,
       the founder noticed once per month, and the turn walks to the next
       rung (or out through the "Tally is unavailable" path). */
    if (await rungSkippedByCeiling(ceiling, gate, p, ROUTE_CHAT)) {
      ceilingSkipped++;
      continue;
    }
    try {
      /* observe → act: up to MAX_TOOL_ROUNDS rounds of read tools, each
         followed by one more call over the results. A turn is one usage
         claim, bounded by the rounds and the turn deadline. */
      let prompt = user;
      let r = await callModelRetry(p, system, prompt, turn, chatCap);
      for (let round = 0; round < MAX_TOOL_ROUNDS; round++) {
        const calls = parseToolCalls(r.text);
        if (!calls) break;
        const results = await runToolRound(calls, registry, executors);
        used.push(...results);
        for (const res of results) {
          if (!res.ok) continue;
          sources.add(res.id);
          for (const s of res.sources ?? []) sources.add(s);
          for (const f of res.figures ?? []) collectContextFigure(numbers, f);
        }
        const last = round === MAX_TOOL_ROUNDS - 1;
        prompt = `${prompt}\n\n${toolResultsBlock(results)}${last ? ANSWER_NOW : ""}`;
        r = await callModelRetry(p, system, prompt, turn, chatCap);
      }
      let rep;
      let served = r;
      try {
        rep = parseChatReply(r.text);
      } catch (pe) {
        if (!(pe instanceof ReplyContractError)) throw pe;
        /* A contract flake isn't fatal — one corrective shot names what
           the model dropped before the turn dies on it. It spends the
           turn's one retry; with none left, the rung walk moves on. */
        if (!takeRetry(turn)) throw pe;
        served = await callModel(
          p,
          system,
          `${prompt}\n\nYour previous reply failed the reply contract — reply JSON only, with both "en" and "fr" reply strings present.`,
          turn,
          chatCap,
        );
        rep = parseChatReply(served.text);
      }
      out = {
        text: served.text,
        latencyMs: served.latencyMs,
        provider: p,
        promptTokens: served.promptTokens,
        completionTokens: served.completionTokens,
      };
      reply = rep;
      break;
    } catch (e) {
      lastErr = e;
      await telemetry(sb, userId, {
        route: ROUTE_CHAT,
        provider_id: p.id,
        rung: p.rung,
        latency_ms: 0,
        outcome: "error",
        detail: { err: errorCode(e, e instanceof Error ? e.name : "unknown") },
      });
    }
  }
  if (!out || !reply) {
    await sb.from("ai_usage_claims").update({ state: "denied" }).eq("id", claim.id);
    if (allRungsSkippedByCeiling(ceilingSkipped, providers.length)) {
      return json({ error: "cap_reached" }, 429);
    }
    if (lastErr instanceof ReplyContractError) {
      return json({ error: lastErr.message }, 502);
    }
    return json({ error: "model_unavailable" }, 503);
  }
  reply.warnings.push(...verifyReplyClaims(reply, sources, numbers));
  /* §5 step 6, D41 — the projection the card carries is the reply's
     whole figure space, plus the holder's own input and the turn's other
     tool data. A number beyond that is a projection the model computed
     itself — flagged `projection:<figure>` (D40's flag, on the turn). */
  const whatIf = whatIfResults(used);
  if (whatIf.some((r) => r.kind === "ok")) {
    const allowed = new Set<number>();
    for (const r of whatIf) {
      if (r.kind === "ok") {
        for (const f of r.figures) allowed.add(f);
      }
    }
    for (const f of holderFigures) {
      const n = Number(f);
      if (Number.isFinite(n)) allowed.add(n);
    }
    for (const r of used) {
      if (r.tool !== "what_if" && r.ok) {
        for (const f of r.figures ?? []) allowed.add(f);
      }
    }
    reply.warnings.push(...verifyWhatIfFigures(reply, allowed));
  }
  // A reply that just restates the ask didn't answer it — flag it so the
  // transcript shows the gate saw it too.
  if (echoesPrompt(reply.en, text)) reply.warnings.push("echo_reply");
  // Order proposals are an internal-register artifact: the external prompt
  // never lists the kind, and anything that slips through is dropped here —
  // not filed, not rendered.
  if (!internal) {
    reply.actions = reply.actions.filter((a) => a.kind !== "propose_order");
  }
  // A symbol field that isn't one ticker can't file a card — drop and warn.
  reply.actions = dropInvalidSymbolActions(reply.actions, reply.warnings);
  // One review card per identity per turn — two same-symbol drafts in a
  // single reply are a model error; the first files, repeats drop and warn.
  reply.actions = dedupeReplyActions(reply.actions, reply.warnings);
  /* §5, checked on the server (CHARTER.md step 6): a draft_charter_clause
     files only in interview mode, and only against the allowlist —
     field, schema, limit direction and the text rules all hold. The
     refusal is named in the reply's warnings and appended to its text:
     the holder hears it, it is never a silent drop. */
  gateClauseActions(reply, {
    interview: !!interview,
    currentBody: charterBody,
    ownSymbols: [...classes.keys()],
  });
  // A draft describing a different holding than its target flags for the
  // reviewer — it still files, but the chip says what the text is about.
  const confused = flagSymbolConfusion(reply.actions, held, reply.warnings);
  /* The served call's telemetry carries what the gates saw — warning kinds
     only (the detail after ':' can be a holder's figure or symbol) — so
     the invented-number and advice rates are measurable in production. */
  await telemetry(sb, userId, {
    route: ROUTE_CHAT,
    provider_id: out.provider.id,
    rung: out.provider.rung,
    latency_ms: out.latencyMs,
    prompt_tokens: out.promptTokens,
    completion_tokens: out.completionTokens,
    outcome: "ok",
    ...costTelemetry(gate.prices.get(out.provider.id), out.promptTokens, out.completionTokens),
    detail: {
      warnings: warningKinds(reply.warnings),
      /* The lever is the whole picture a what-if leaves in telemetry —
         never the value, never Charter text (D41). */
      ...(whatIf.length ? { whatif: whatIfLevers(whatIf) } : {}),
      ...(used.length ? { tools: toolTrace(used) } : {}),
      voice: replyVoiceIssues(reply, depth ? DEPTH_MAX_SENTENCES : undefined),
      ...(depth ? { depth: true } : {}),
      ...(fitted.trimmed.length ? { trimmed: fitted.trimmed } : {}),
      ...(fitted.over ? { overBudget: true } : {}),
    },
  });

  /* Thesis drafting — model proposes targets, code disposes: every
     draft_thesis routes through the grounded draft pipeline. symbol "*"
     fans out to one draft per held/watched symbol; concrete actions draft
     one after the other in the same batch, their authored payload riding
     the prompt as context. Neither action files a literal card. */
  const starred = reply.actions.filter(
    (a) => a.kind === "draft_thesis" && String(a.payload.symbol ?? "").trim() === "*",
  );
  const thesisDrafts = reply.actions.filter(
    (a) =>
      a.kind === "draft_thesis" &&
      TICKER.test(
        String(a.payload.symbol ?? a.payload.ticker ?? "")
          .trim()
          .toUpperCase(),
      ),
  );
  if (starred.length > 0 || thesisDrafts.length > 0) {
    /* Draft actions on a question turn are capability overreach — a QA
       ask isn't a drafting ask. They still file (the inbox is review),
       but the warning marks the turn so the transcript says the model
       proposed something nobody requested. */
    if (!/draft|thes|thesis|thèse|propos|ébauch|brouillon|watch|surveill|scan/i.test(text)) {
      reply.warnings.push("unsolicited_draft");
    }
    reply.actions = reply.actions.filter((a) => !starred.includes(a) && !thesisDrafts.includes(a));
    const bookRef: DraftBookRef = {
      book: await loadBook(
        sb,
        userId,
        thesisDrafts.map((a) => String(a.payload.symbol ?? a.payload.ticker ?? "")),
      ),
    };
    const seen = new Set<string>();
    const authored = new Set<string>();
    const entries: {
      symbol: string;
      assetClass?: string;
      input?: Record<string, unknown>;
    }[] = [];
    for (const a of thesisDrafts) {
      const sym = String(a.payload.symbol ?? a.payload.ticker ?? "")
        .trim()
        .toUpperCase();
      authored.add(sym);
      const cls = String(a.payload.assetClass ?? "");
      const key = `${cls}:${sym}`;
      if (!seen.has(key)) {
        seen.add(key);
        entries.push({
          symbol: sym,
          assetClass: cls || undefined,
          input: a.payload,
        });
      }
    }
    const push = (symbol: string, assetClass: string) => {
      const key = `${assetClass}:${symbol.toUpperCase()}`;
      if (
        seen.has(key) ||
        authored.has(symbol.toUpperCase()) ||
        !TICKER.test(symbol.toUpperCase())
      ) {
        return;
      }
      seen.add(key);
      entries.push({ symbol, assetClass });
    };
    if (starred.length > 0) {
      /* "All my holdings" means all UNCOVERED ones — a live thesis or a
         pending thesis card already answers the symbol; the wildcard fills
         gaps, it doesn't churn artifacts under review. Explicit
         draft_thesis actions bypass this — that's the update path. */
      const [{ data: live }, { data: pend }] = await Promise.all([
        sb.from("invest_theses").select("symbol").eq("user_id", userId),
        sb
          .from("agent_suggestions")
          .select("payload")
          .eq("user_id", userId)
          .eq("kind", "thesis")
          .eq("status", "pending"),
      ]);
      const covered = new Set<string>();
      for (const r of live ?? []) covered.add(String(r.symbol).toUpperCase());
      for (const p of pend ?? []) {
        const sym = String((p.payload as Record<string, unknown>)?.symbol ?? "")
          .trim()
          .toUpperCase();
        if (sym) covered.add(sym);
      }
      for (const p of bookRef.book!.positions) {
        if (!covered.has(p.symbol.toUpperCase())) push(p.symbol, p.assetClass);
      }
      for (const [symbol, assetClass] of bookRef.book!.watchSymbols) {
        if (!covered.has(symbol.toUpperCase())) push(symbol, assetClass);
      }
    }
    /* Sequential drafting on a serial model runs minutes — past any
       request wall-clock. WaitUntil keeps the isolate filing after the
       reply returns; the queue fills card by card while the transcript
       reports what was queued. No waitUntil support → fall back to a
       bounded synchronous slice. */
    const batch = fileDraftBatch(
      { sb, userId, internal, providers, kind: "draft-thesis", turn },
      entries.slice(0, 20),
      body.lang,
      bookRef,
    );
    const edge = (
      globalThis as {
        EdgeRuntime?: { waitUntil?: (p: Promise<unknown>) => void };
      }
    ).EdgeRuntime;
    if (edge?.waitUntil) {
      edge.waitUntil(batch);
      reply.warnings.push(`drafts_queued:${entries.length}`);
    } else {
      const done = await batch;
      if (done.ids.length) {
        reply.warnings.push(`drafts_filed:${done.ids.length}`);
      }
      for (const s of done.failed) reply.warnings.push(`draft_failed:${s}`);
    }
  }

  // Thread + message rows — the reply persists; actions stay pending review.
  let threadId = claimedThread;
  let reusedThread = false;
  if (!threadId) {
    const title = (text.trim() || attachNames).slice(0, 60);
    /* A stream that dies client-side after reaching the function retried
       once verbatim — the fallback re-posts with threadId still null.
       Same holder + same title + minutes apart is a retry, not a new
       conversation; reuse the thread the first attempt just minted
       instead of filing a duplicate. */
    const { data: recent } = await sb
      .from("invest_chat_threads")
      .select("id")
      .eq("user_id", userId)
      .eq("title", title)
      .is("closed_at", null)
      .gte("created_at", new Date(Date.now() - 15 * 60 * 1000).toISOString())
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();
    threadId = recent?.id ?? null;
    if (!threadId) {
      const { data: t } = await sb
        .from("invest_chat_threads")
        .insert({ user_id: userId, title })
        .select("id")
        .single();
      threadId = t?.id ?? null;
    } else {
      reusedThread = true;
    }
  }
  if (!threadId) return json({ error: "thread_failed" }, 500);
  const userContent = text.trim() || (attachNames ? `attachment: ${attachNames}` : "");
  /* The retried call that landed in the reused thread would re-log the
     same user message — skip the duplicate row when the identical text
     already landed minutes ago. Claimed threads never dedupe: 'yes' is
     a legitimate repeat in a live conversation. */
  if (reusedThread) {
    const { data: dup } = await sb
      .from("invest_chat_messages")
      .select("id")
      .eq("thread_id", threadId)
      .eq("role", "user")
      .eq("content", userContent)
      .gte("created_at", new Date(Date.now() - 15 * 60 * 1000).toISOString())
      .limit(1)
      .maybeSingle();
    if (!dup) {
      await sb.from("invest_chat_messages").insert({
        thread_id: threadId,
        user_id: userId,
        role: "user",
        content: userContent,
        ...(interview ? { meta: { interviewArticle: interview.article } } : {}),
      });
    }
  } else {
    await sb.from("invest_chat_messages").insert({
      thread_id: threadId,
      user_id: userId,
      role: "user",
      content: userContent,
      ...(interview ? { meta: { interviewArticle: interview.article } } : {}),
    });
  }
  const { data: msg } = await sb
    .from("invest_chat_messages")
    .insert({
      thread_id: threadId,
      user_id: userId,
      role: "assistant",
      content: reply.en,
      action: {
        fr: reply.fr,
        actions: reply.actions,
        warnings: reply.warnings,
        ...(used.length ? { tools: toolTrace(used) } : {}),
        /* The projection card renders from the server's result — never
           from the model's text (D41). */
        ...(whatIf.length ? { whatIf } : {}),
      },
      sources: reply.sources,
      // Which provider answered — the transcript shows the route that
      // served, not a guess. Telemetry keeps the aggregate view.
      meta: {
        provider: out.provider.id,
        model: out.provider.model,
        where: whereOf(out.provider),
      },
    })
    .select("id")
    .single();

  // Attachments: vision extraction proposes draft positions for review.
  const extraction = await ingestAttachments(
    sb,
    userId,
    msg?.id ?? null,
    consent,
    body.attachments,
    reply.warnings,
    turn,
  );
  if (extraction.positions.length > 0) {
    reply.actions.push({
      kind: "draft_positions",
      payload: {
        positions: extraction.positions,
        /* The review card's identity is the attachment it came from. Without
           it every extraction keyed `extraction:undefined`, so a newer
           statement superseded an older unrelated one and a deleted
           attachment could never expire its card. */
        ...(extraction.attachmentId ? { attachmentId: extraction.attachmentId } : {}),
      },
    });
  }
  // The message was inserted before ingestion — persist new actions/warnings.
  if (msg?.id && hasAttachments) {
    await sb
      .from("invest_chat_messages")
      .update({
        action: {
          fr: reply.fr,
          actions: reply.actions,
          warnings: reply.warnings,
          ...(used.length ? { tools: toolTrace(used) } : {}),
          ...(whatIf.length ? { whatIf } : {}),
        },
      })
      .eq("id", msg.id);
  }

  // Every AI artifact lands in the review queue — nothing persists applied.
  let superseded = false;
  for (const a of reply.actions) {
    const title = suggestionTitle(a.kind, a.payload);
    const kind =
      SUGGESTION_KIND[a.kind] ?? (a.kind.startsWith("draft_") ? a.kind.slice(6) : a.kind);
    const keyPart = suggestionKeyPart(a.payload);
    const ownSymbol = String(a.payload.symbol ?? a.payload.ticker ?? "")
      .trim()
      .toUpperCase();
    const confusedWith = confused.get(`${a.kind}:${ownSymbol}`) ?? null;
    // A newer proposal supersedes any pending card for the same identity —
    // the inbox holds one card per target, not a stack of revisions.
    let staleIds: string[] = [];
    if (DEDUPE_BY_IDENTITY_KINDS.has(a.kind) && keyPart !== "x") {
      const { data: pendings } = await sb
        .from("agent_suggestions")
        .select("id, payload")
        .eq("user_id", userId)
        .eq("kind", kind)
        .eq("status", "pending");
      staleIds = (pendings ?? [])
        .filter((p) => suggestionKeyPart((p.payload ?? {}) as Record<string, unknown>) === keyPart)
        .map((p) => p.id as string);
    }
    const { error: insErr } = await sb.from("agent_suggestions").insert({
      user_id: userId,
      kind,
      status: "pending",
      title: title.en,
      title_fr: title.fr,
      payload: {
        ...a.payload,
        messageId: msg?.id ?? null,
        // The card shows the flag, not just the transcript — the reviewer
        // accepts from this row.
        ...(confusedWith ? { flag: `symbol_confusion:${confusedWith}` } : {}),
        /* A clause remembers the draft it was written against — if the
           draft has moved at accept time, the holder is shown the
           difference and asked again instead of an overwrite (§5).
           The hash runs over the normalized body, same as accept. */
        ...(a.kind === "draft_charter_clause"
          ? {
              baseHash: charter?.body ? hashCharterBody(normalizeBody(charter.body)) : null,
            }
          : {}),
      },
      // No thread or message id in the key: an identical proposal re-emitted
      // in any later turn hits the pending dedupe index instead of stacking
      // review cards. The payload hash keeps two *different* same-kind drafts
      // from colliding on the shared key part.
      dedupe_key: `chat:${a.kind}:${keyPart}:${payloadHash(a.payload)}`,
    });
    // The new card filed — any older pending card for the same target lapses.
    if (!insErr && staleIds.length > 0) {
      await sb.from("agent_suggestions").update({ status: "expired" }).in("id", staleIds);
      reply.warnings.push(`suggestion_superseded:${keyPart.toUpperCase()}`);
      superseded = true;
    }
  }
  // Supersession warnings land after the message insert — persist them so
  // the stored transcript shows what the live payload showed.
  if (superseded && msg?.id) {
    await sb
      .from("invest_chat_messages")
      .update({
        action: {
          fr: reply.fr,
          actions: reply.actions,
          warnings: reply.warnings,
          ...(used.length ? { tools: toolTrace(used) } : {}),
          ...(whatIf.length ? { whatIf } : {}),
        },
      })
      .eq("id", msg.id);
  }
  await sb.from("ai_usage_claims").update({ state: "finalized" }).eq("id", claim.id);
  const payload = {
    ok: true,
    threadId,
    messageId: msg?.id ?? null,
    reply: { en: reply.en, fr: reply.fr },
    sources: reply.sources,
    actions: reply.actions,
    warnings: reply.warnings,
    tools: toolTrace(used),
    adviceTier: adviceTier(reply.en),
  };
  return json(payload);
}

/* Field specs name the enums too — the accept path validates them as
   closed sets, so a draft that invents values files an unappliable card. */
const RULE_METRICS = new Set([
  "day_change_pct",
  "vs_ma50",
  "price",
  "value_floor",
  "weight_pct",
  "unrealized_gain_pct",
  "cash_above",
]);
const RULE_OPS = new Set(["lt", "gt", "between"]);

interface DraftDeps {
  sb: SupabaseClient;
  userId: string;
  internal: boolean;
  providers: Provider[];
  /** Hyphen form — "draft-thesis". */
  kind: string;
  /** The request's clock; each draft in a batch gets its own retry. */
  turn: Turn;
}

/* The quote feed's company name grounds a bare ticker — a draft asked for
   "VRT" with no name drafts whatever VRT-ish business the model recalls
   (that's how a VRT card came out describing "VRTX" video surveillance).
   The ref is shared across a batch so the book loads once. */
type DraftBookRef = {
  book: Awaited<ReturnType<typeof loadBook>> | null;
  /* The holder's stated posture — who the draft is written for, not
     market data. Fetched once per request and shared across a batch
     like the book; absent profile means an honestly generic draft. */
  holder?: Record<string, unknown> | null;
  holderLoaded?: boolean;
};

/* One draft per call — the pipeline: prompt → parse → reformat → symbol
   gate → file. Returns the card id, or the error it would have sent. A
   model throw degrades to a named error rather than the opaque 500. */
async function fileDraft(
  deps: DraftDeps,
  input: Record<string, unknown>,
  bookRef: DraftBookRef,
): Promise<{
  id?: string;
  text?: string;
  error?: Record<string, unknown>;
  status?: number;
}> {
  const { sb, userId, internal, providers, kind } = deps;
  /* Ground a symbol-bearing draft with the quote feed's company name —
     the model drafts "Vertiv Holdings (VRT)", not a recalled lookalike. */
  const inSym = String(input.symbol ?? input.ticker ?? "").trim();
  /* The same context the engine evaluates against — carried to the flag
     pass so a rule already true at filing can't pretend it's a watch.
     ctxNumbers feeds figure verification: a thesis number that appears
     nowhere in the context was invented, not cited. */
  let ruleCtx: MetricContext | null = null;
  let ctxNumbers: number[] = [];
  if (["draft-thesis", "draft-swot"].includes(kind) && inSym) {
    bookRef.book ??= await loadBook(sb, userId, [inSym]);
    /* Holder posture rides input.holder — outside `context` so it never
       enters the figure-verifier's number set or the anchor list. Only
       non-null slots ship: a missing horizon stays missing rather than
       becoming an invention prompt. */
    if (!bookRef.holderLoaded) {
      bookRef.holderLoaded = true;
      const { data: prof } = await sb
        .from("invest_user_profile")
        .select("risk,horizon,goal,mandate")
        .eq("user_id", userId)
        .maybeSingle();
      bookRef.holder = prof ?? null;
    }
    if (bookRef.holder) {
      const holder: Record<string, string> = {};
      for (const k of ["risk", "horizon", "goal", "mandate"] as const) {
        const v = bookRef.holder[k];
        if (typeof v === "string" && v.trim()) holder[k] = v.trim();
      }
      if (Object.keys(holder).length) input = { ...input, holder };
    }
    const cls = String(input.assetClass ?? "");
    let snap = cls ? bookRef.book.snapshots.get(snapKey(cls, inSym)) : undefined;
    if (!snap) {
      const up = inSym.toUpperCase();
      for (const [k, v] of bookRef.book.snapshots) {
        if (k.split(":").pop()?.toUpperCase() === up) {
          snap = v;
          break;
        }
      }
    }
    if (snap?.quoteName && !input.name) {
      input = { ...input, name: snap.quoteName };
    }
    /* The bare ticker prompt is why drafts read as sector boilerplate —
       'X is poised to benefit from growing demand'. Hand the model the
       observable record: mark, momentum, volatility, range, and the
       position's own cost/weight — then require the draft to anchor in
       it. A thesis it can't ground is a thesis it shouldn't file. */
    if (snap) {
      const up = inSym.toUpperCase();
      const base =
        (bookRef.book.accounts.find((a) => a.status === "active") ?? bookRef.book.accounts[0])
          ?.baseCurrency ?? "CAD";
      const marked = markBook(
        bookRef.book.positions,
        bookRef.book.accounts,
        bookRef.book.snapshots,
        bookRef.book.fxRates,
        base,
      );
      const held = marked.positions.find(
        (p) => p.position.symbol.toUpperCase() === up && p.position.assetClass === snap.assetClass,
      );
      /* Raw floats carry 16 significant digits — '35.11533383384679' is a
         misread prompt ('0.018085…' read as 1.81%). Round to 4 decimals so
         the figure the model echoes is the figure that was supplied.
         Number(null) is 0 — null/blank must stay null or missing fields
         ship as real zeros ('ma50: 0'). */
      const ctxNum = (v: unknown): number | null => {
        if (v === null || v === undefined || v === "") return null;
        const n = Number(v);
        return Number.isFinite(n) ? Number(n.toFixed(4)) : null;
      };
      /* For price-like fields an exact 0 is a missing sentinel, not a
         quote — a 200-day MA of $0 or a 52-week low of $0 can't exist.
         Return/vol fields keep 0: a flat week or flat day is a real 0%. */
      const NO_ZERO = new Set([
        "price",
        "prevClose",
        "ma50",
        "ma200",
        "week52High",
        "week52Low",
        "rsi14",
        "vol30d",
      ]);
      /* Null slots are an invention prompt — 'anchor on ma200: null'
         teaches it to make the number up. Hand over only what exists. */
      const context: Record<string, unknown> = {
        price: ctxNum(snap.price) ?? snap.price,
        held: !!held,
      };
      /* priceCcy tells it which currency the mark speaks — a US equity
         drafts USD prices against a CAD book, and unlabeled numbers invite
         mixed-currency prose. */
      const pxCcy = snap.fundamentals?.currency;
      if (typeof pxCcy === "string" && pxCcy) context.priceCcy = pxCcy;
      for (const [k, v] of [
        ["prevClose", snap.prevClose],
        ["ma50", snap.ma50],
        ["ma200", snap.ma200],
        ["rsi14", snap.rsi14],
        ["return7d", snap.return7d],
        ["return30d", snap.return30d],
        ["vol30d", snap.vol30d],
        ["week52High", snap.week52High],
        ["week52Low", snap.week52Low],
      ] as [string, unknown][]) {
        const n = ctxNum(v);
        if (n !== null && !(NO_ZERO.has(k) && n === 0)) context[k] = n;
      }
      /* The day's own move is the metric every drift rule reaches for —
         compute it so a day_change_pct rule or prose figure traces to a
         supplied number instead of the model's arithmetic. */
      const px = decimalText(snap.price);
      const pc = decimalText(snap.prevClose);
      if (px !== null && pc !== null && pc !== "0") {
        context.dayChangePct = Number(
          decRound(decMul(decSub(decDiv(px, pc), "1"), "100"), 4),
        );
      }
      /* price rules compare against the quote as-is — label its currency
         so a CAD avgCost is never filed as a threshold on a USD quote. */
      const quoteCcy = snap.fundamentals?.currency;
      if (typeof quoteCcy === "string" && quoteCcy) context.priceCcy = quoteCcy;
      if (held) {
        for (const [k, v] of [
          ["quantity", held.position.quantity],
          ["avgCost", held.position.avgCost],
          /* The holding's marked worth — without it the model reads
             'quantity' as the valuation ('valued at 0.57806 ETH'). */
          ["positionValue", held.valueBase],
          ["weightPct", held.weightPct],
          ["unrealizedGainPct", held.unrealizedGainPct],
        ] as [string, unknown][]) {
          const n = ctxNum(v);
          if (n !== null) context[k] = n;
        }
        /* Currency labels so quoted figures denominate honestly —
           avgCost speaks the position's currency, positionValue the book's. */
        if (context.positionValue != null) context.positionValueCcy = base;
        if (context.avgCost != null) {
          context.avgCostCcy = held.position.currency;
        }
        /* A token holding (fractional dust under ~0.1% of book) drafting a
           'core' thesis is posturing — say what it is so the model argues
           for keeping or closing it instead. */
        const wp = ctxNum(held.weightPct);
        if (wp !== null && wp < 0.1) context.dustHolding = true;
      }
      input = { ...input, context };
      ctxNumbers = Object.values(context)
        .map((v) => Number(v))
        .filter((n) => Number.isFinite(n));
      ruleCtx = {
        snapshot: snap,
        position: held?.position ?? null,
        markedBookValue: marked.totalValue,
        bookCash: marked.cashTotal,
        baseCurrency: base,
        fxRates: bookRef.book.fxRates,
      };
    }
  }
  /* The prompt gives each of the (at most three) sentences a job and
     asks for both languages (D11); the flags below report what comes
     back long, unrounded, advice-like or English-only. The envelope
     lives in _shared so the model eval scores candidates on exactly what
     production sends. */
  const prompt = buildDraftPrompt(kind, input);
  /* Drafts get their own system prompt — the chat one teaches the
     {reply, actions} envelope, so a general model wraps the draft in an
     action instead of answering {text, fields}. */
  /* Walk the rung chain like chat/voice/digest do — a cold or failing
     primary must not sink the draft when a fallback rung is configured.
     The serving provider's id/model is what lands in telemetry and the
     card payload, not the assumed rung-one provider. */
  const gate = await openSpendGate(sb);
  const ceiling = ceilingDepsFor(sb, userId);
  let r: Awaited<ReturnType<typeof callModel>> | null = null;
  let servedBy: Provider | null = null;
  let lastErr: unknown = null;
  let ceilingSkipped = 0;
  for (const p of providers) {
    if (await rungSkippedByCeiling(ceiling, gate, p, ROUTE_CHAT)) {
      ceilingSkipped++;
      continue;
    }
    try {
      r = await callModelRetry(p, draftSystemPrompt(), prompt, deps.turn, MAX_TOKENS.draft);
      servedBy = p;
      await telemetry(sb, userId, {
        route: ROUTE_CHAT,
        provider_id: p.id,
        rung: p.rung,
        latency_ms: r.latencyMs,
        prompt_tokens: r.promptTokens,
        completion_tokens: r.completionTokens,
        outcome: "ok",
        ...costTelemetry(gate.prices.get(p.id), r.promptTokens, r.completionTokens),
        detail: { draft: kind },
      });
      break;
    } catch (e) {
      lastErr = e;
      await telemetry(sb, userId, {
        route: ROUTE_CHAT,
        provider_id: p.id,
        rung: p.rung,
        latency_ms: 0,
        outcome: "error",
        detail: { err: errorCode(e, e instanceof Error ? e.name : "unknown") },
      });
    }
  }
  if (!r || !servedBy) {
    if (allRungsSkippedByCeiling(ceilingSkipped, providers.length)) {
      return { error: { error: "cap_reached" }, status: 429 };
    }
    return {
      error: {
        error: "model_unreachable",
        detail: errorCode(lastErr),
      },
      status: 502,
    };
  }
  // Drafts land in the suggestion queue — reviewable before they persist.
  // Structured fields make the artifact appliable; missing fields get one
  // reformat pass over the model's own text before failing loudly at accept.
  let parsed = extractReplyJson(r.text) as {
    text?: unknown;
    fields?: Record<string, unknown>;
  } | null;
  let fields = parsed?.fields && typeof parsed.fields === "object" ? parsed.fields : {};
  if (Object.keys(fields).length === 0) {
    try {
      const fix = await callModelRetry(
        servedBy,
        "You reformat drafts into strict JSON. Reply JSON only.",
        `Reformat into {"fields":{${DRAFT_FIELD_SPECS[kind] ?? ""}}}:\n${r.text.slice(0, 6000)}`,
        deps.turn,
        MAX_TOKENS.reformat,
      );
      await telemetry(sb, userId, {
        route: ROUTE_CHAT,
        provider_id: servedBy.id,
        rung: servedBy.rung,
        latency_ms: fix.latencyMs,
        prompt_tokens: fix.promptTokens,
        completion_tokens: fix.completionTokens,
        outcome: "ok",
        ...costTelemetry(gate.prices.get(servedBy.id), fix.promptTokens, fix.completionTokens),
        detail: { draft: kind, reformat: true },
      });
      parsed = extractReplyJson(fix.text) as {
        fields?: Record<string, unknown>;
      } | null;
      fields = parsed?.fields && typeof parsed.fields === "object" ? parsed.fields : {};
    } catch {
      // leave fields empty — accept will fail loudly
    }
  }
  // Same gate as chat actions: a symbol field that isn't one ticker files
  // an unappliable card — fail loudly here instead of queueing garbage.
  const actionKind = kind.replace("-", "_");
  const draftSym = String(fields.symbol ?? fields.ticker ?? "")
    .trim()
    .toUpperCase();
  if (["draft_thesis", "draft_swot"].includes(actionKind) && draftSym && !TICKER.test(draftSym)) {
    return {
      error: { error: "invalid_symbol", detail: draftSym.slice(0, 40) },
    };
  }
  /* Two confusion signals the held-symbol check can't see on the draft
     path: the model returning a DIFFERENT valid ticker than asked, or a
     body that names a foreign ticker before its own target. Either way
     the flag rides the card — the reviewer sees it before accepting. */
  const asked = String(input.symbol ?? input.ticker ?? "")
    .trim()
    .toUpperCase();
  const bodyText = String(fields.thesis ?? fields.note ?? r.text ?? "");
  const foreign =
    draftSym && asked && draftSym !== asked
      ? draftSym
      : leadingTickerMismatch(
          draftSym || asked,
          bodyText,
          /* The snapshot's quoteName already sits on input.name — a draft
             that opens with its own company name ("Advanced Micro
             Devices, Inc.") isn't confused even when product acronyms
             like GPU follow it. */
          typeof input.name === "string" ? input.name : null,
        );
  /* A mismatched symbol isn't just a flag — `{...input, ...fields}` would
     let the model's 'AST' overwrite the asked 'ASTS', so an accept writes
     a thesis on the wrong target. The flag reports the confusion; the
     payload still targets the position it was asked for. */
  if (draftSym && asked && draftSym !== asked) {
    fields = { ...fields, symbol: asked };
  }
  /* The reply contract's {text, fields.thesis} ambiguity splits the
     draft: the model writes the rich prose into `text` and a summary
     into `fields.thesis` — and only `fields.thesis` persists. When the
     outer text is substantially richer, it IS the draft. */
  if (actionKind === "draft_thesis") {
    const outer = String(
      (parsed as Record<string, unknown> | null)?.text ?? fields.text ?? "",
    ).trim();
    const inner = String(fields.thesis ?? "").trim();
    if (outer.length > Math.max(inner.length * 1.4, 120)) {
      fields = { ...fields, thesis: outer };
    }
  }
  /* Fabricated source tails — the model sometimes appends a Yahoo-style
     "Stock Price, News, Quote & History" citation it was never given.
     Strip it from the thesis and flag the fabrication for the reviewer. */
  let sourceCited: string | null = null;
  if (typeof fields.thesis === "string") {
    const cleaned = stripCitedSourceTail(fields.thesis);
    if (cleaned.cited) {
      fields = { ...fields, thesis: cleaned.text };
      sourceCited = cleaned.cited;
    }
  }
  /* Same wrong-direction phrasing the rule-title sanitize fixes — 'a drop
     of more than -5%' in prose reads the wrong direction; strip the sign
     the same way so persisted prose matches the rule vocabulary. The
     noun-sign family needs a rewrite, not a strip: 'an unrealized gain of
     -15%' is a loss — flip the noun, keep the number. 'below -18' forms
     are thresholds, not values — left alone. */
  if (actionKind === "draft_thesis" && typeof fields.thesis === "string") {
    const fixed = fields.thesis
      .replace(
        /\b(drop|decline|fall|decrease|dip|loss)(s|en|ed|d|ing|ping|ning|es|e)?((\s+of)?\s+more than)\s*-\s*(\d)/gi,
        "$1$2$3 $5",
      )
      .replace(
        /\b(gain|profit)(s)?\s+(of|at)\s*-\s*(\d)/gi,
        (_m, _n, s, p, d) => `loss${s ?? ""} ${p} ${d}`,
      )
      .replace(
        /\bloss(es)?\s+(of|at)\s*-\s*(\d)/gi,
        (_m, es, p, d) => `gain${es ? "s" : ""} ${p} ${d}`,
      );
    if (fixed !== fields.thesis) fields = { ...fields, thesis: fixed };
  }
  /* Rule sanity before the flag chain. A dead-metric rule is one
     sanitizeRules would silently drop at apply — dropping it at filing
     keeps the card honest about what lands. A rule already satisfied at
     filing fires the instant it's accepted ('price lt 350' on a $180
     quote, 'vs_ma50 lt 504.8' — a dollar MA stuffed into a percent
     metric). A percent-metric threshold past a plausible bound is
     unit-confused garbage that never tells the truth. */
  let rulesDead = 0;
  let rulesTripped = 0;
  let rulesImplausible = 0;
  let rulesInverted = 0;
  /* Rules left out because they were already true — kept on the card so
     the reviewer sees which level it was and today's number, not just a
     count. */
  const droppedRules: (StrategyRule & { bucket: string; observed: number | string })[] = [];
  const PCT_MAX: Record<string, number> = {
    day_change_pct: 60,
    vs_ma50: 150,
    weight_pct: 100,
  };
  /* Direction check: a pct-move rule that fires on a RALLY is a confirm
     filed as a warning — 'drift: day_change_pct gt 2' alerts on the day
     the thesis is working. Break and drift buckets both carry it. */
  const INVERTED_PCT = new Set(["day_change_pct", "vs_ma50", "unrealized_gain_pct"]);
  const sanitize = (r: unknown): StrategyRule | null => {
    const o = (r ?? {}) as Record<string, unknown>;
    const metric = String(o.metric ?? "");
    const op = String(o.op ?? "");
    const value = decimalText(o.value);
    const title = String(o.title ?? "")
      .trim()
      .slice(0, 120);
    if (!RULE_METRICS.has(metric) || !RULE_OPS.has(op) || value === null || !title) {
      return null;
    }
    const value2 = decimalText(o.value2);
    return {
      type: "signal",
      severity: "insight",
      metric: metric as StrategyRule["metric"],
      op: op as StrategyRule["op"],
      value,
      ...(op === "between" && value2 !== null ? { value2 } : {}),
      /* 'a drop of more than -5%' reads the wrong direction — the rule
         means 'moves below -5%', the words should say 'more than 5%'. */
      title: title
        .replace(
          /\b(drop|decline|fall|decrease|dip|loss)(s|en|ed|d|ing|ping|ning|es|e)?((\s+of)?\s+more than)\s*-\s*(\d)/gi,
          "$1$2$3 $5",
        )
        .replace(/(\$\d[\d,]*)\.00\b/g, "$1"),
    };
  };
  let checkWording = 0;
  let priceMoved = 0;
  if (actionKind === "draft_thesis") {
    for (const bucket of ["breakRules", "driftRules"] as const) {
      const raw = fields[bucket];
      if (!Array.isArray(raw)) continue;
      const kept: StrategyRule[] = [];
      for (const r of raw.slice(0, 6)) {
        const rule = sanitize(r);
        if (!rule) {
          rulesDead++;
          continue;
        }
        if (ruleCtx) {
          const observed = observeMetric(rule, ruleCtx);
          if (observed !== null && compareOp(observed, rule.op, rule.value, rule.value2)) {
            /* Already true at filing protects nothing and flips the
               verdict the moment it's accepted — drop it, keep the flag. */
            rulesTripped++;
            droppedRules.push({
              ...rule,
              bucket,
              observed,
            });
            continue;
          } else {
            const bound = PCT_MAX[rule.metric];
            if (bound !== undefined && Math.abs(Number(rule.value)) > bound) {
              rulesImplausible++;
            }
            if (rule.metric === "unrealized_gain_pct" && Number(rule.value) < -100) {
              rulesImplausible++;
            }
            if (rule.op === "gt" && Number(rule.value) > 0 && INVERTED_PCT.has(rule.metric)) {
              rulesInverted++;
            }
          }
        }
        kept.push(rule);
      }
      fields = { ...fields, [bucket]: kept };
    }
    /* Business checks (D15): stored only in a shape the holder can be
       asked — blanks and overlong questions drop, ids are minted at
       accept. The wording flag counts what came back. */
    checkWording = countCheckWording(fields.checks);
    fields = { ...fields, checks: normalizeChecks(fields.checks) };
    /* P2 / L6: number rules never stay in a check-up. Whatever survived
       the sanity pass is kept aside as position rules — accepting the
       draft files them as this holding's price alert, and the flag says
       so. The thesis structure (D17) is normalized like everything else. */
    const kept = [
      ...((fields.breakRules as StrategyRule[] | undefined) ?? []),
      ...((fields.driftRules as StrategyRule[] | undefined) ?? []),
    ];
    priceMoved = kept.length;
    fields = {
      ...fields,
      breakRules: [],
      driftRules: [],
      ...(kept.length ? { positionRules: kept } : {}),
      drivers: normalizeDrivers(fields.drivers),
      expectedDrawdown: normalizeDrawdown(fields.expectedDrawdown) ?? undefined,
      nextReview: normalizeNextReview(fields.nextReview) ?? undefined,
      archetype: isArchetype(fields.archetype) ? fields.archetype : undefined,
    };
  }
  /* Figure grounding: every number in the thesis must trace to the
     context block — 'below its 200-day MA of $405.00' when ma200 was
     never supplied is invention, not analysis. Rule thresholds do NOT
     count as allowed: a fabricated level filed as a rule would launder
     itself into the prose ('200-day MA of $480' paired with a $480
     breakRule — the invention verifies itself). A legitimately derived
     threshold traces to the context figure it was anchored on anyway.
     1% tolerance covers rounding of context figures. */
  let unverifiedFigs = 0;
  if (actionKind === "draft_thesis" && ctxNumbers.length) {
    unverifiedFigs = countUnverifiedFigures(
      maskTriggerLevels(String(fields.thesis ?? ""), proseLevels(fields)),
      ctxNumbers,
    );
  }
  /* A thesis with no evaluable rule can never leave 'unscanned' — the
     eval only observes what a rule measures. Filed anyway (the prose may
     be worth accepting) but the flag tells the reviewer the card carries
     no criteria; the chip explains the wall of Unscanned. */
  const evaluable = (rs: unknown) => Array.isArray(rs) && rs.length > 0;
  const noRules =
    actionKind === "draft_thesis" &&
    !evaluable(fields.breakRules) &&
    !evaluable(fields.driftRules) &&
    !evaluable(fields.checks);
  const ruleSanity =
    actionKind === "draft_thesis" && rulesDead + rulesTripped + rulesImplausible + rulesInverted > 0
      ? [
          rulesDead ? `${rulesDead} dead` : "",
          rulesTripped ? `${rulesTripped} already true` : "",
          rulesImplausible ? `${rulesImplausible} implausible` : "",
          rulesInverted ? `${rulesInverted} wrong direction` : "",
        ]
          .filter(Boolean)
          .join(", ")
      : null;
  /* D11: a reason is at most 3 short sentences in the holder's voice,
     with rounded numbers and no advice — in both languages. Each miss is
     a flag the reviewer sees, not a silent rewrite. */
  const thesisEn = actionKind === "draft_thesis" ? String(fields.thesis ?? "") : "";
  const thesisFr =
    actionKind === "draft_thesis" && typeof fields.thesisFr === "string"
      ? stripCitedSourceTail(fields.thesisFr).text.trim()
      : "";
  if (actionKind === "draft_thesis") {
    fields = { ...fields, thesisFr: thesisFr || undefined };
  }
  const longDraft =
    actionKind === "draft_thesis" && (isLongDraft(thesisEn) || isLongDraft(thesisFr));
  const advice = actionKind === "draft_thesis" ? countAdviceWording(`${thesisEn} ${thesisFr}`) : 0;
  const unrounded = actionKind === "draft_thesis" ? countUnrounded(`${thesisEn} ${thesisFr}`) : 0;
  const noFrench = actionKind === "draft_thesis" && thesisEn.trim().length > 0 && !thesisFr;
  /* The prompt's phrase ban has teeth: a draft that passes every harder
     check but still leans on 'dominant'/'strong fundamentals'/'core
     holding' gets marked so the reviewer weighs the adjectives, not just
     the numbers. Sits last — the mildest of the flags. */
  const boilerplate =
    actionKind === "draft_thesis" ? countBoilerplate(String(fields.thesis ?? "")) : 0;
  /* The prose and the rules must say the same thing: a threshold in the
     prose that no kept rule holds (7% against an 8% warning, or a level
     whose rule was dropped) is a promise the app won't keep. */
  // D17: the prose's levels must be its triggers' levels.
  const keptValues = actionKind === "draft_thesis" ? proseLevels(fields) : [];
  const rulesDisagree =
    actionKind === "draft_thesis" ? countProseRuleMismatch(thesisEn, keptValues) : 0;
  const portfolioBreaks =
    actionKind === "draft_thesis" ? countPortfolioBreaks(fields.breakRules) : 0;
  const bareCurrency = actionKind === "draft_thesis" ? countBareCurrency(thesisEn) : 0;
  /* The principles' error-level lint (D17 §9) on what would be filed —
     the review drawer shows the same findings in words. */
  const notReady =
    actionKind === "draft_thesis"
      ? lintErrors(lintThesis({ ...fields, intent: fields.intent } as ThesisShape)).map((f) => f.id)
      : [];
  /* Flags aren't mutually exclusive — a confused-symbol draft can also
     invent figures and lean on boilerplate, and a single slot used to show
     only the first. `flag` keeps the head slot for old readers; `flags`
     carries every warning earned, in severity order. */
  const flags = [
    foreign ? `symbol_confusion:${foreign}` : null,
    sourceCited ? `unverified_source:${sourceCited}` : null,
    unverifiedFigs > 0 ? `unverified_figures:${unverifiedFigs}` : null,
    noRules ? "no_evaluable_rules" : null,
    ruleSanity ? `rule_sanity:${ruleSanity}` : null,
    rulesDisagree > 0 ? `rules_disagree:${rulesDisagree}` : null,
    portfolioBreaks > 0 ? `portfolio_deal_breaker:${portfolioBreaks}` : null,
    checkWording > 0 ? `check_wording:${checkWording}` : null,
    priceMoved > 0 ? `price_rules_moved:${priceMoved}` : null,
    notReady.length ? `not_ready:${notReady.join(",")}` : null,
    advice > 0 ? `advice_wording:${advice}` : null,
    longDraft ? "long_draft" : null,
    unrounded > 0 ? `unrounded:${unrounded}` : null,
    bareCurrency > 0 ? `bare_currency:${bareCurrency}` : null,
    noFrench ? "no_french" : null,
    boilerplate > 0 ? `boilerplate:${boilerplate}` : null,
  ].filter((f): f is string => f !== null);
  const flag = flags[0] ?? null;
  const title = suggestionTitle(kind.replace("-", "_"), fields);
  /* Identity, not content: a re-draft of the same target supersedes the
     stale pending card (the chat filing loop does the same) — otherwise the
     unique pending index turns a second "draft all" run into file_failed. */
  const dedupeKey = `tally:${kind}:${
    String(input.symbol ?? "")
      .trim()
      .toUpperCase() || payloadHash(input)
  }`;
  await sb
    .from("agent_suggestions")
    .update({ status: "expired" })
    .eq("user_id", userId)
    .eq("dedupe_key", dedupeKey)
    .eq("status", "pending");
  const { data: sug, error: sugErr } = await sb
    .from("agent_suggestions")
    .insert({
      user_id: userId,
      kind: kind.replace("draft-", "") === "swot" ? "swot" : kind.replace("draft-", ""),
      status: "pending",
      title: title.en,
      title_fr: title.fr,
      payload: {
        ...input,
        ...fields,
        model: servedBy.model,
        modelWhere: whereOf(servedBy),
        /* The reply envelope ('{"text":…,"fields":{…}}') is wire format,
           not draft prose — persist the unwrapped text or nothing. */
        text: typeof parsed?.text === "string" ? parsed.text : r.text,
        ...(flag ? { flag } : {}),
        ...(flags.length ? { flags } : {}),
        ...(droppedRules.length ? { droppedRules } : {}),
      },
      dedupe_key: dedupeKey,
    })
    .select("id")
    .single();
  if (sugErr) {
    return {
      error: { error: "file_failed", detail: sugErr.code ?? "unknown" },
    };
  }
  return { id: sug?.id ?? undefined, text: r.text };
}

/* A batch of drafts — strictly sequential: the self-hosted rung serves
   one request at a time, so parallel calls queue at the model and the
   trailing ones outlive their 110s upstream window (a chunk of four
   filed one card and timed out three). One after the other gives every
   call the full window. One book load up front — every entry's name
   lookup reuses it. */
async function fileDraftBatch(
  deps: DraftDeps,
  entries: {
    symbol: string;
    assetClass?: string;
    input?: Record<string, unknown>;
  }[],
  lang: unknown,
  bookRef: DraftBookRef,
  /* Drafts already paid for by the request's own claim (the draft action
     claims one up front; a chat turn's claim covers the reply, not drafts). */
  prepaid = 0,
): Promise<{
  ids: string[];
  failed: string[];
  failures: { symbol: string; reason: string }[];
}> {
  const CHUNK = 1;
  const ids: string[] = [];
  const failed: string[] = [];
  const failures: { symbol: string; reason: string }[] = [];
  if (entries.length) {
    bookRef.book ??= await loadBook(deps.sb, deps.userId, entries.map((e) => e.symbol));
  }
  for (let i = 0; i < entries.length; i += CHUNK) {
    const chunk = entries.slice(i, i + CHUNK);
    /* Each draft is a model call or two, so each is counted — a batch of
       twenty used to cost one claim. Out of time or over the daily
       ceiling, the rest report why instead of dying with the isolate. */
    let stop: string | null = callTimeout(deps.turn) === null ? "turn_deadline" : null;
    if (!stop && i >= prepaid) {
      const c = await claimUsage(deps.sb, deps.userId, ROUTE_CHAT, USAGE_DAILY);
      if (c === "error") stop = "usage_claim_failed";
      else if (c === null) stop = "rate_limited";
    }
    if (stop) {
      for (const e of entries.slice(i)) {
        failed.push(String(e.symbol));
        failures.push({ symbol: String(e.symbol), reason: stop });
      }
      void telemetry(deps.sb, deps.userId, {
        route: ROUTE_CHAT,
        provider_id: deps.providers[0]?.id ?? "none",
        rung: deps.providers[0]?.rung ?? 0,
        latency_ms: 0,
        outcome: "error",
        detail: { err: `draft:${stop}`, unfiled: entries.length - i },
      }).catch(() => {});
      break;
    }
    const results = await Promise.allSettled(
      chunk.map((e) =>
        fileDraft(
          { ...deps, turn: subTurn(deps.turn) },
          {
            /* Authored payload rides the prompt as context — identity fields
               stay code-known so a bad authored assetClass can't misfile. */
            ...(e.input ?? {}),
            symbol: e.symbol,
            assetClass: e.assetClass ?? e.input?.assetClass,
            lang,
          },
          bookRef,
        ),
      ),
    );
    results.forEach((r, j) => {
      const sym = String(chunk[j].symbol);
      if (r.status === "fulfilled" && r.value.id) {
        ids.push(r.value.id);
        return;
      }
      failed.push(sym);
      /* Failures here die before callModel — the provider-loop telemetry
         never sees them, so a click that never reaches the model is
         invisible in prod data. The holder and telemetry both get the
         stable code only: raw exceptions carry DB and endpoint detail,
         and the symbol is book data, not an outcome. */
      const reason =
        r.status === "rejected" ? "internal" : errorCode(r.value.error?.error, "draft_failed");
      failures.push({ symbol: sym, reason });
      void telemetry(deps.sb, deps.userId, {
        route: ROUTE_CHAT,
        provider_id: deps.providers[0]?.id ?? "none",
        rung: deps.providers[0]?.rung ?? 0,
        latency_ms: 0,
        outcome: "error",
        detail: { err: `draft:${reason}` },
      }).catch(() => {});
    });
  }
  return { ids, failed, failures };
}

async function draft(
  sb: SupabaseClient,
  userId: string,
  consent: boolean,
  internal: boolean,
  kind: string,
  body: Record<string, unknown>,
  turn: Turn,
): Promise<Response> {
  const providers = await resolveProviders(sb, ROUTE_CHAT, consent);
  if (providers.length === 0) return json({ error: "cloud_off" }, 503);
  const deps: DraftDeps = { sb, userId, internal, providers, kind, turn };

  /* A thesis per holding: "each of my holdings" means one card per symbol,
     not one card with every symbol stuffed in the identity field — that is
     where the eleven-ticker blob came from. Invalid entries skip; the batch
     reports what filed and what didn't. */
  const rawEntries = Array.isArray(body.entries)
    ? body.entries
    : Array.isArray(body.symbols)
      ? body.symbols
      : null;
  const entries =
    kind === "draft-thesis" && rawEntries
      ? rawEntries
          .map((e) => (typeof e === "string" ? { symbol: e } : e))
          .filter(
            (e): e is { symbol: string; assetClass?: string } =>
              typeof e === "object" &&
              e !== null &&
              typeof (e as { symbol?: unknown }).symbol === "string" &&
              TICKER.test(
                String((e as { symbol: string }).symbol)
                  .trim()
                  .toUpperCase(),
              ),
          )
          .slice(0, 20)
      : null;
  if (rawEntries && kind === "draft-thesis") {
    const valid = entries ?? [];
    /* Symbols the entry filter dropped report as failed — and an explicit
       batch never falls through to a single draft, which is where a card
       with no real symbol came from. */
    const validSyms = new Set(valid.map((e) => e.symbol));
    const failed: string[] = [];
    const failures: { symbol: string; reason: string }[] = [];
    for (const e of rawEntries) {
      const s = typeof e === "string" ? e : String((e as { symbol?: unknown })?.symbol ?? "");
      if (s && !validSyms.has(s)) {
        failed.push(s);
        failures.push({ symbol: s, reason: "invalid_entry" });
      }
    }
    const batch = await fileDraftBatch(deps, valid, body.lang, { book: null }, 1);
    failed.push(...batch.failed);
    failures.push(...batch.failures);
    return json({
      ok: true,
      suggestionIds: batch.ids,
      filed: batch.ids.length,
      failed,
      failures,
    });
  }
  const single = await fileDraft(deps, body, { book: null });
  if (single.error) return json(single.error, single.status ?? 422);
  return json({ ok: true, suggestionId: single.id ?? null, text: single.text });
}

/**
 * Ambient voice tier (TALLY.md): one model line per holder write, parsed
 * from a closed event vocabulary. Lands in the current thread; throttled,
 * failed or malformed calls degrade to null — never an error, never a
 * disturbed save.
 */
async function voice(
  sb: SupabaseClient,
  userId: string,
  consent: boolean,
  body: Record<string, unknown>,
  turn: Turn,
): Promise<Response> {
  const event = String(body.event ?? "");
  if (!(WRITE_EVENT_VOCABULARY as readonly string[]).includes(event)) {
    return json({ error: "unknown_event" }, 400);
  }
  const providers = await resolveProviders(sb, ROUTE_AMBIENT, consent);
  if (providers.length === 0) return json({ error: "cloud_off" }, 503);

  // Throttle: at most one voiced line per 60s — bursts go quiet.
  const { data: last } = await sb
    .from("invest_chat_messages")
    .select("created_at")
    .eq("user_id", userId)
    .not("action->>voice", "is", null)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (last && Date.now() - new Date(String(last.created_at)).getTime() < 60_000) {
    return json({ ok: true, line: null });
  }

  // Enrich with the account's base currency so the line can name it —
  // the *event's* account, not whichever happens to sort first.
  const detail: Record<string, unknown> =
    body.detail && typeof body.detail === "object"
      ? { ...(body.detail as Record<string, unknown>) }
      : {};
  if (event === "cash_recorded" && !detail.currency) {
    const account = detail.accountId
      ? ((
          await sb
            .from("invest_accounts")
            .select("id, base_currency")
            .eq("id", String(detail.accountId))
            .eq("user_id", userId)
            .maybeSingle()
        ).data ?? null)
      : await defaultAccount(sb, userId);
    detail.currency = String(account?.base_currency ?? "CAD");
  }
  const detailJson = JSON.stringify(detail).slice(0, 1000);
  const gate = await openSpendGate(sb);
  const ceiling = ceilingDepsFor(sb, userId);
  let line: { en: string; fr: string } | null = null;
  let ceilingSkipped = 0;
  for (const p of providers) {
    if (await rungSkippedByCeiling(ceiling, gate, p, ROUTE_AMBIENT)) {
      ceilingSkipped++;
      continue;
    }
    try {
      const r = await callModel(
        p,
        SYSTEM_VOICE,
        `EVENT ${event}\nDETAIL ${detailJson}`,
        turn,
        MAX_TOKENS.voice,
      );
      line = parseVoiceLine(r.text);
      await telemetry(sb, userId, {
        route: ROUTE_AMBIENT,
        provider_id: p.id,
        rung: p.rung,
        latency_ms: r.latencyMs,
        prompt_tokens: r.promptTokens,
        completion_tokens: r.completionTokens,
        outcome: "ok",
        ...costTelemetry(gate.prices.get(p.id), r.promptTokens, r.completionTokens),
      });
      if (line) break;
    } catch (e) {
      await telemetry(sb, userId, {
        route: ROUTE_AMBIENT,
        provider_id: p.id,
        rung: p.rung,
        latency_ms: 0,
        outcome: "error",
        detail: {
          err: errorCode(e, e instanceof Error ? e.name : "unknown"),
          voice: event,
        },
      });
    }
  }
  if (!line) {
    if (allRungsSkippedByCeiling(ceilingSkipped, providers.length)) {
      return json({ error: "cap_reached" }, 429);
    }
    return json({ ok: true, line: null });
  }

  // The holder's current *open* thread — most recently active, created on
  // first turn. A closed thread stays closed; ambient lines never reopen it.
  const { data: thread } = await sb
    .from("invest_chat_threads")
    .select("id")
    .eq("user_id", userId)
    .is("closed_at", null)
    .order("updated_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  let threadId = (thread?.id as string | undefined) ?? null;
  if (!threadId) {
    const { data: t } = await sb
      .from("invest_chat_threads")
      .insert({ user_id: userId, title: "Tally" })
      .select("id")
      .single();
    threadId = (t?.id as string | undefined) ?? null;
  }
  if (!threadId) return json({ ok: true, line: null });
  await sb.from("invest_chat_messages").insert({
    thread_id: threadId,
    user_id: userId,
    role: "assistant",
    content: line.en,
    action: { fr: line.fr, voice: event },
    sources: [],
  });
  await sb
    .from("invest_chat_threads")
    .update({ updated_at: new Date().toISOString() })
    .eq("id", threadId);
  return json({ ok: true, line });
}

/* News digest — display-tier commentary, same contract as voice: model
   lines returned for render, nothing persisted, nothing reviewable needed
   because nothing writes. Degrades to lines:null, never an error. */
async function newsDigest(
  sb: SupabaseClient,
  userId: string,
  consent: boolean,
  body: Record<string, unknown>,
  turn: Turn,
): Promise<Response> {
  const providers = await resolveProviders(sb, ROUTE_AMBIENT, consent);
  if (providers.length === 0) return json({ error: "cloud_off" }, 503);
  /* Headlines come from the shared table by id — the client names which
     rows and how they link to the book (a closed vocabulary), never the
     text the model reads. */
  const asked = Array.isArray(body.items)
    ? (body.items as Record<string, unknown>[]).slice(0, 12)
    : [];
  const ids = asked.map((i) => String(i?.id ?? "")).filter((x) => /^[0-9a-f-]{36}$/.test(x));
  if (ids.length === 0) return json({ ok: true, lines: null });
  const { data: rows } = await sb
    .from("invest_market_news")
    .select("id, title, source, kind, symbol")
    .in("id", ids);
  const linkOf = new Map(
    asked.map((i) => [
      String(i?.id ?? ""),
      typeof i?.link === "string" &&
      /^(thesis:(healthy|drifting|broken|unscanned)|position|watch|scan)$/.test(i.link)
        ? i.link
        : undefined,
    ]),
  );
  const kept = rows ?? [];
  const items = kept.map((r, i) => ({
    i,
    title: r.title,
    source: r.source ?? undefined,
    kind: r.kind ?? undefined,
    symbol: r.symbol || undefined,
    link: digestLinkWord(linkOf.get(String(r.id))),
  }));
  if (items.length === 0) return json({ ok: true, lines: null });
  const payload = JSON.stringify(items).slice(0, 8000);

  /* Inside one check-up (D18): its drivers and triggers, read here for
     this holder only — the client names the check-up, never the text. */
  const refs = new Map<string, { kind: "driver" | "check"; id: string }>();
  let checkup = "";
  const thesisId = String(body.thesisId ?? "");
  if (/^[0-9a-f-]{36}$/.test(thesisId)) {
    const { data: th } = await sb
      .from("invest_theses")
      .select("drivers, checks")
      .eq("id", thesisId)
      .eq("user_id", userId)
      .maybeSingle();
    const clip = (v: unknown) =>
      String(v ?? "")
        .replace(/\s+/g, " ")
        .trim()
        .slice(0, 200);
    const listed: string[] = [];
    ((th?.drivers ?? []) as { id?: string; text?: string }[]).slice(0, 4).forEach((d, n) => {
      if (!d?.id || !clip(d.text)) return;
      refs.set(`D${n + 1}`, { kind: "driver", id: d.id });
      listed.push(`D${n + 1}: ${clip(d.text)}`);
    });
    (
      (th?.checks ?? []) as {
        id?: string;
        bucket?: string;
        label?: string;
        question?: string;
      }[]
    )
      .slice(0, 8)
      .forEach((c, n) => {
        const words = clip(c?.label) || clip(c?.question);
        if (!c?.id || !words) return;
        refs.set(`C${n + 1}`, { kind: "check", id: c.id });
        listed.push(
          `C${n + 1} (${c.bucket === "drift" ? "early warning" : "deal-breaker"}): ${words}`,
        );
      });
    if (refs.size) checkup = `\nCHECKUP\n${listed.join("\n")}`;
  }
  const system = checkup ? SYSTEM_DIGEST + SYSTEM_DIGEST_LINKS : SYSTEM_DIGEST;

  const gate = await openSpendGate(sb);
  const ceiling = ceilingDepsFor(sb, userId);
  let lines: { en: string[]; fr: string[] } | null = null;
  let links: { newsId: string; kind: "driver" | "check"; id: string }[] = [];
  let ceilingSkipped = 0;
  for (const p of providers) {
    if (await rungSkippedByCeiling(ceiling, gate, p, ROUTE_AMBIENT)) {
      ceilingSkipped++;
      continue;
    }
    try {
      const r = await callModel(
        p,
        system,
        `ITEMS ${payload}${checkup}`,
        turn,
        checkup ? MAX_TOKENS.digestLinks : MAX_TOKENS.digest,
      );
      // Advice-like line pairs drop — nothing reviews the digest before it renders.
      lines = parseDigestLines(r.text);
      // Pairs naming a real headline and a real item survive; the rest drop.
      links = checkup
        ? parseDigestLinks(r.text, kept.length, new Set(refs.keys())).map((l) => ({
            newsId: String(kept[l.i].id),
            ...refs.get(l.to)!,
          }))
        : [];
      await telemetry(sb, userId, {
        route: ROUTE_AMBIENT,
        provider_id: p.id,
        rung: p.rung,
        latency_ms: r.latencyMs,
        prompt_tokens: r.promptTokens,
        completion_tokens: r.completionTokens,
        outcome: "ok",
        ...costTelemetry(gate.prices.get(p.id), r.promptTokens, r.completionTokens),
      });
      if (lines) break;
    } catch (e) {
      await telemetry(sb, userId, {
        route: ROUTE_AMBIENT,
        provider_id: p.id,
        rung: p.rung,
        latency_ms: 0,
        outcome: "error",
        detail: {
          err: errorCode(e, e instanceof Error ? e.name : "unknown"),
          digest: true,
        },
      });
    }
  }
  if (!lines && ceilingSkipped === providers.length && providers.length > 0) {
    return json({ error: "cap_reached" }, 429);
  }
  return json({ ok: true, lines, links });
}

const ASSET_CLASSES = new Set(["equity", "etf", "crypto", "bond", "cash", "other"]);
const cls = (v: unknown): string => (ASSET_CLASSES.has(String(v)) ? String(v) : "equity");

async function defaultAccount(
  sb: SupabaseClient,
  userId: string,
): Promise<{ id: string; base_currency: string | null } | null> {
  const { data } = await sb
    .from("invest_accounts")
    .select("id, base_currency")
    .eq("user_id", userId)
    .eq("status", "active")
    .order("created_at")
    .limit(1)
    .maybeSingle();
  return data;
}

/** Newest row id matching `match`, or null — targets a reversal to one row. */
async function newestRowId(
  sb: SupabaseClient,
  table: string,
  userId: string,
  match: Record<string, unknown>,
): Promise<string | null> {
  let q = sb.from(table).select("id").eq("user_id", userId);
  for (const [k, v] of Object.entries(match)) {
    if (v === undefined || v === null || v === "") continue;
    q = q.eq(k, v);
  }
  const { data } = await q.order("created_at", { ascending: false }).limit(1).maybeSingle();
  return (data?.id as string | undefined) ?? null;
}


async function undoOperationId(suggestionId: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(`invest-undo:${suggestionId}`),
  );
  const hex = [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20, 32)}`;
}

/**
 * Reverse one accepted suggestion. Only kinds whose applied row is cleanly
 * identifiable are undone; upsert kinds (thesis, extraction, profile, …) can
 * have overwritten prior state, so they refuse rather than guess.
 */
async function reverseApplied(
  sb: SupabaseClient,
  userId: string,
  kind: string,
  payload: Record<string, unknown>,
  opId: string,
): Promise<{ ok: boolean; reason?: string }> {
  switch (kind) {
    case "watchlist": {
      const { error } = await sb
        .from("invest_watchlist")
        .delete()
        .eq("user_id", userId)
        .eq("asset_class", cls(payload.assetClass))
        .eq("symbol", String(payload.symbol ?? "").toUpperCase());
      return error ? { ok: false, reason: "write_failed" } : { ok: true };
    }
    case "memory": {
      const id = await newestRowId(sb, "invest_memory_items", userId, {
        source: "model_proposed",
        text: String(payload.text ?? ""),
      });
      if (!id) return { ok: true };
      const { error } = await sb
        .from("invest_memory_items")
        .update({ deleted_at: new Date().toISOString() })
        .eq("id", id)
        .is("deleted_at", null);
      return error ? { ok: false, reason: "write_failed" } : { ok: true };
    }
    case "order": {
      const id = await newestRowId(sb, "invest_orders", userId, {
        status: "draft",
        symbol: String(payload.symbol ?? "").toUpperCase(),
        side: String(payload.side ?? ""),
        quantity: String(payload.quantity ?? ""),
      });
      if (!id) return { ok: true };
      const { error } = await sb
        .from("invest_orders")
        .update({
          status: "cancelled",
        })
        .eq("id", id);
      return error ? { ok: false, reason: "write_failed" } : { ok: true };
    }
    case "cash": {
      const k = String(payload.kind ?? "deposit");
      // Cash-in kinds (deposit, dividend) reverse to a withdrawal; a
      // withdrawal reverses to a deposit.
      const flip =
        k === "deposit" || k === "dividend" ? "withdrawal" : k === "withdrawal" ? "deposit" : null;
      const amount = String(payload.amount ?? "");
      if (!flip || !amount) return { ok: false, reason: "not_undoable" };
      const account = payload.accountId
        ? { id: String(payload.accountId), base_currency: null }
        : await defaultAccount(sb, userId);
      if (!account) return { ok: false, reason: "account_not_found" };
      /* Reversing cash is still a ledger write: use the same atomic RPC as
         record-cash rather than reading a JSON numeric, inserting the event
         and then updating the balance in separate writes. */
      const { error } = await sb.rpc("invest_post_cash_once_exact", {
        p_user: userId,
        p_account: account.id,
        p_kind: flip,
        p_amount: amount,
        p_note: "undo",
        p_op: opId,
      });
      if (error) {
        const msg = error.message ?? "";
        return {
          ok: false,
          reason: ["invalid_kind", "amount_nonpositive", "invalid_amount", "account_not_found", "overdraft"].includes(msg)
            ? msg
            : "ledger_write_failed",
        };
      }
      return { ok: true };
    }
    case "strategy": {
      const id = await newestRowId(sb, "invest_strategies", userId, {
        name: String(payload.name ?? ""),
        enabled: false,
      });
      if (!id) return { ok: true };
      const { error } = await sb.from("invest_strategies").delete().eq("id", id);
      return error ? { ok: false, reason: "write_failed" } : { ok: true };
    }
    case "goal": {
      const id = await newestRowId(sb, "invest_goals", userId, {
        title: String(payload.title ?? ""),
      });
      if (!id) return { ok: true };
      const { error } = await sb.from("invest_goals").delete().eq("id", id);
      return error ? { ok: false, reason: "write_failed" } : { ok: true };
    }
    case "scan": {
      const id = await newestRowId(sb, "invest_scan_items", userId, {
        theme: String(payload.theme ?? ""),
        direction: String(payload.direction ?? ""),
      });
      if (!id) return { ok: true };
      const { error } = await sb.from("invest_scan_items").delete().eq("id", id);
      return error ? { ok: false, reason: "write_failed" } : { ok: true };
    }
    case "recurring": {
      const id = await newestRowId(sb, "invest_recurring_contributions", userId, {
        amount: String(payload.amount ?? ""),
        cadence: String(payload.cadence ?? ""),
      });
      if (!id) return { ok: true };
      const { error } = await sb.from("invest_recurring_contributions").delete().eq("id", id);
      return error ? { ok: false, reason: "write_failed" } : { ok: true };
    }
    default:
      return { ok: false, reason: "not_undoable" };
  }
}

/**
 * Undo a chat turn's actions for real: pending suggestions are withdrawn
 * (expired), accepted ones are reversed where the applied row is safely
 * identifiable. The message is flagged undone only when nothing failed —
 * the flag is a report, not a hope.
 */
async function undoChat(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  const messageId = String(body.messageId ?? "");
  const { data: msg } = await sb
    .from("invest_chat_messages")
    .select("*")
    .eq("id", messageId)
    .eq("user_id", userId)
    .maybeSingle();
  if (!msg) return json({ error: "message_not_found" }, 404);
  if (msg.action_undone) return json({ error: "already_undone" }, 409);
  const actions = (Array.isArray(msg.action?.actions) ? msg.action.actions : [])
    .map((a: unknown) => parseInvestChatAction(a))
    .filter(
      (a: ReturnType<typeof parseInvestChatAction>): a is NonNullable<typeof a> => a !== null,
    );

  // Suggestions this message produced — chat inserts carry payload.messageId.
  const { data: linked } = await sb
    .from("agent_suggestions")
    .select("id,kind,status,payload")
    .eq("user_id", userId)
    .eq("payload->>messageId", messageId);
  const linkedFor = (chatKind: string) =>
    (linked ?? []).filter(
      (s) =>
        s.kind ===
        (SUGGESTION_KIND[chatKind] ??
          (chatKind.startsWith("draft_") ? chatKind.slice(6) : chatKind)),
    );

  const results: Record<string, unknown>[] = [];
  let allOk = true;
  const now = new Date().toISOString();
  for (const a of actions) {
    const decision = undoChatAction(a);
    const rows = linkedFor(a.kind);
    if (rows.length === 0) {
      results.push({ kind: a.kind, ok: true, skipped: "nothing_persisted" });
      continue;
    }
    for (const sug of rows) {
      if (sug.status === "pending") {
        const { error } = await sb
          .from("agent_suggestions")
          .update({ status: "expired", resolved_at: now })
          .eq("id", sug.id)
          .eq("status", "pending");
        results.push({
          kind: sug.kind,
          suggestionId: sug.id,
          ok: !error,
          undo: "expire_pending",
          ...(error ? { reason: "write_failed" } : {}),
        });
        if (error) allOk = false;
      } else if (sug.status === "accepted" && decision.ok) {
        const r = await reverseApplied(
          sb,
          userId,
          sug.kind,
          (sug.payload ?? {}) as Record<string, unknown>,
          await undoOperationId(String(sug.id)),
        );
        /* A reversed apply is not an accepted state — expired frees the
           dedupe key without counting as a dismissal. */
        if (r.ok) {
          await sb
            .from("agent_suggestions")
            .update({ status: "expired", resolved_at: now })
            .eq("id", sug.id)
            .eq("status", "accepted");
        }
        results.push({ kind: sug.kind, suggestionId: sug.id, ...r });
        if (!r.ok) allOk = false;
      } else if (sug.status === "accepted") {
        results.push({
          kind: sug.kind,
          suggestionId: sug.id,
          ok: false,
          reason: decision.ok ? "not_undoable" : decision.reason,
        });
        allOk = false;
      } else {
        results.push({
          kind: sug.kind,
          suggestionId: sug.id,
          ok: true,
          skipped: sug.status,
        });
      }
    }
  }
  if (!allOk) return json({ error: "undo_incomplete", results }, 409);
  await sb.from("invest_chat_messages").update({ action_undone: true }).eq("id", messageId);
  return json({ ok: true, results });
}

/* ── Weekly ideas (ADR-0036) ─────────────────────────────────────────── */

const IDEA_DEFAULT_THEMES = [
  "AI compute and semiconductors",
  "space and satellite",
  "quantum",
  "crypto L1",
  "infrastructure",
  "emerging tech",
];
const IDEA_ASSET_CLASSES = new Set(["equity", "etf", "crypto", "bond", "other"]);

async function sweepSecretMatches(given: string | null, expected: string | undefined) {
  if (!given || !expected) return false;
  const enc = new TextEncoder();
  const [a, b] = await Promise.all([
    crypto.subtle.digest("SHA-256", enc.encode(given)),
    crypto.subtle.digest("SHA-256", enc.encode(expected)),
  ]);
  const x = new Uint8Array(a);
  const y = new Uint8Array(b);
  let diff = 0;
  for (let i = 0; i < x.length; i++) diff |= x[i] ^ y[i];
  return diff === 0;
}

function jsonArray(text: string): unknown[] | null {
  const start = text.indexOf("[");
  const end = text.lastIndexOf("]");
  if (start < 0 || end <= start) return null;
  try {
    const v = JSON.parse(text.slice(start, end + 1));
    return Array.isArray(v) ? v : null;
  } catch {
    return null;
  }
}

async function readIdeaThemes(
  sb: SupabaseClient,
  userId: string,
): Promise<{ themes: string[]; customized: boolean }> {
  const { data } = await sb
    .from("invest_idea_themes")
    .select("theme,enabled")
    .eq("user_id", userId)
    .order("created_at");
  const rows = data ?? [];
  const enabled = rows
    .filter((r) => r.enabled)
    .map((r) => String(r.theme))
    .filter(Boolean);
  return {
    themes: enabled.length ? enabled : [...IDEA_DEFAULT_THEMES],
    customized: rows.length > 0,
  };
}

/** Tally's weekly idea pass. It proposes review cards only: no price, no
    size, no account, and no thesis verdict. Sources are the ids handed to
    the model, so every case has to cite evidence the server supplied. */
const WEEKLY_IDEAS_PROVIDER_BUDGET_MS = 45_000;
const WEEKLY_IDEAS_WALL_MS = 100_000;

/** One provider gets a bounded slice of the batch clock. A slow or hung
    rung must not consume the whole edge wall before the next rung is tried. */
export function weeklyIdeasProviderTurn(turn: Turn, now: number, wallDeadline: number): Turn {
  return {
    deadline: Math.min(turn.deadline, wallDeadline, now + WEEKLY_IDEAS_PROVIDER_BUDGET_MS),
    retriesLeft: 1,
  };
}

async function weeklyIdeas(
  sb: SupabaseClient,
  userId: string,
  turn: Turn,
  force = false,
): Promise<Response> {
  const [{ data: accessRow }, { data: authUser }] = await Promise.all([
    sb.from("invest_access").select("role").eq("user_id", userId).maybeSingle(),
    sb.auth.admin.getUserById(userId),
  ]);
  const internal =
    accessRow?.role === "admin" || isInternalDutivaAccount(authUser?.user);
  if (!internal) return json({ error: "forbidden" }, 403);

  const since = new Date(Date.now() - 7 * 86_400_000).toISOString();
  const { data: recent } = await sb
    .from("agent_suggestions")
    .select("id")
    .eq("user_id", userId)
    .eq("kind", "idea")
    .gte("created_at", since)
    .limit(1);
  if (!force && recent?.length) return json({ ok: true, skipped: "weekly_cadence", filed: 0 });

  const { data: profRow } = await sb
    .from("profiles")
    .select("prefs")
    .eq("user_id", userId)
    .maybeSingle();
  const consent = (profRow?.prefs as Record<string, unknown> | null)?.cloudConsent === true;
  const providers = await resolveProviders(sb, ROUTE_CHAT, consent);
  if (providers.length === 0) return json({ error: "cloud_off" }, 503);
  const claim = await claimUsage(sb, userId, ROUTE_CHAT);
  if (claim === "error") return json({ error: "usage_claim_failed" }, 402);
  if (claim === null) return json({ error: "rate_limited" }, 429);

  const [themeState, { data: watch }, { data: news }] = await Promise.all([
    readIdeaThemes(sb, userId),
    sb.from("invest_watchlist").select("symbol,asset_class").eq("user_id", userId),
    sb
      .from("invest_market_news")
      .select("symbol,title,url,published_at")
      .order("published_at", { ascending: false })
      .limit(24),
  ]);
  const estimateSymbols = [
    ...new Set(
      [...(watch ?? []), ...(news ?? [])]
        .map((row) =>
          String(row.symbol ?? "")
            .trim()
            .toUpperCase(),
        )
        .filter((symbol) => TICKER.test(symbol)),
    ),
  ].slice(0, 80);
  const { data: estimateRows } = estimateSymbols.length
    ? await sb
        .from("invest_market_snapshots")
        .select("asset_class,symbol,quote_name,fundamentals")
        .eq("source", "feed")
        .eq("asset_class", "equity")
        .in("symbol", estimateSymbols)
    : { data: [] };
  const useThemes = themeState.themes;
  const quoteNames = new Map<string, string>();
  const expectationsByKey = new Map<string, Record<string, unknown>>();
  for (const row of estimateRows ?? []) {
    const assetClass = String(row.asset_class ?? "");
    const symbol = String(row.symbol ?? "").toUpperCase();
    if (!assetClass || !TICKER.test(symbol)) continue;
    const quoteName = String(row.quote_name ?? "").trim();
    if (quoteName) quoteNames.set(symbol, quoteName);
    const fundamentals =
      row.fundamentals && typeof row.fundamentals === "object"
        ? (row.fundamentals as Record<string, unknown>)
        : null;
    expectationsByKey.set(
      `${assetClass}:${symbol}`,
      expectationPayload(fundamentals, `expectations:${symbol}`),
    );
  }
  /* Ideas usually come from the fresh headlines. Scrape at most three of
     those symbols before the model turn so the model can reason from the
     same deterministic rows the card will carry; the price sync remains the
     persistent cache for watched symbols. */
  const newsSymbols = [
    ...new Set(
      (news ?? [])
        .map((row) =>
          String(row.symbol ?? "")
            .trim()
            .toUpperCase(),
        )
        .filter((symbol) => TICKER.test(symbol)),
    ),
  ];
  await Promise.all(
    newsSymbols
      .filter((symbol) => !expectationsByKey.has(`equity:${symbol}`))
      .slice(0, 3)
      .map(async (symbol) => {
        const fetched = await fetchEquityExpectations(symbol);
        if (fetched) {
          expectationsByKey.set(
            `equity:${symbol}`,
            expectationPayload({ ...fetched }, `expectations:${symbol}`),
          );
        }
      }),
  );
  const expectationRows: Record<string, unknown>[] = [...expectationsByKey.entries()]
    .map(([key, payload]) => {
      const [assetClass, symbol] = key.split(":");
      return {
        key,
        id: `expectations:${symbol}`,
        assetClass,
        symbol,
        ...payload,
      } as Record<string, unknown>;
    })
    .filter((row) =>
      row.expectationsMissing !== true ||
      row.impliedStatus === "cash_generative" ||
      row.bankImpliedStatus === "supported" ||
      row.insurerImpliedStatus === "supported" ||
      row.reitImpliedStatus === "supported" ||
      row.cyclicalImpliedStatus === "supported"
    );
  const guidanceCandidates = [
    ...expectationRows
      .filter((row) =>
        row.impliedStatus === "cash_generative" ||
        row.bankImpliedStatus === "supported" ||
        row.insurerImpliedStatus === "supported" ||
        row.reitImpliedStatus === "supported" ||
        row.cyclicalImpliedStatus === "supported"
      )
      .map((row) => String(row.symbol ?? "")),
    ...newsSymbols,
  ].filter((symbol, index, all) => TICKER.test(symbol) && all.indexOf(symbol) === index);
  const guidanceRows = (
    await Promise.all(
      guidanceCandidates.slice(0, 3).map(async (symbol) => {
        if (symbol.endsWith(".TO") || symbol.endsWith(".V")) {
          const quoteName = quoteNames.get(symbol);
          return await fetchSecGuidanceDocument(symbol, new Date(), quoteName) ??
            await fetchCanadianGuidanceDocument(symbol, quoteName);
        }
        return await fetchSecGuidanceDocument(symbol);
      }),
    )
  )
    .filter((row): row is NonNullable<typeof row> => row !== null)
    .slice(0, 2);
  /* Public citation rows are shared audit evidence. Persistence is service
     role/first-write-wins and must not block research generation. */
  await persistGuidanceDocuments(sb, guidanceRows);
  const guidanceTextById = new Map(guidanceRows.map((row) => [row.id, row.excerpt]));
  const sources = (news ?? []).slice(0, 24).map((n, i) => ({
    id: `news:${i + 1}`,
    symbol: n.symbol,
    title: n.title,
    url: n.url,
    publishedAt: n.published_at,
  }));
  const system = `You research investment ideas for the holder's own internal book. Reply JSON only: an array of at most 3 ideas. Each object: {"symbol":"TICKER","assetClass":"equity|etf|crypto|bond|other","theme":"English theme","themeFr":"thème français","case":"English case with citations","caseFr":"French case with citations","proveWrong":"what would prove it wrong","proveWrongFr":"ce qui le réfuterait","betKind":"compounder|index|cyclical|priced_for_perfection|cash_option|crypto_network|milestone","citations":["news:1"],"guidanceAtoms":[{"kind":"guidance","metric":"revenue_growth|eps_growth|owner_cash_flow_growth|margin|cash_conversion|milestone","horizonYears":1,"direction":"supports|contradicts|neutral","value":null,"unit":"pct","range":{"low":0,"base":0,"high":0},"asOf":"ISO date","sourceIds":["guidance:SYMBOL:ACCESSION"],"independence":"company","confidence":"low|medium|high"}]}. Rules: never set a price, target, size, account, or a buy/sell instruction; every material claim needs a citation id from the supplied sources; cite only supplied news, expectations, or guidance ids; no markdown. When an expectations row is supplied for the symbol, the case must explain what the market appears to expect, what evidence supports or contradicts it, and what must happen beyond that priced-in case; never contradict its deterministic expectationGap. When implied* fields are supplied, treat them only as a rough translation of price into required owner-cash-flow growth under the stated assumptions — never as fair value, a target, evidence, or a verdict — never contradict the deterministic impliedBusinessShape or unsupported status, never invent a missing sector or industry, and never compare required owner-cash-flow growth directly with revenue or EPS growth without naming the different metrics. When bankImplied* or bankRequired* fields are supplied, treat them only as a rough translation of price/book into required return on equity under the stated assumptions — never as fair value, a target, evidence, or a verdict — and never treat the difference from current return on equity as a calibrated gap. When insurerImplied* or insurerRequired* fields are supplied, treat them only as a rough insurer-specific translation of price/book into required return on equity under the stated assumptions — never as fair value, a target, evidence, a verdict, or proof about underwriting, reserves, investments, or capital — and never treat the difference from current return on equity as a calibrated gap. When reitImplied* or reitRequired* fields are supplied, treat them only as a rough translation of distribution yield into required perpetual distribution growth under the stated assumptions — never as FFO/AFFO evidence, payout safety, fair value, a target, a verdict, evidence, or a call input. When cyclicalImplied* or cyclicalRequired* fields are supplied, treat them only as a rough translation of market value over normalized multi-year accounting earnings into required perpetual normalized-earnings growth under the stated assumptions — never as cash-flow evidence, proof of a full cycle, fair value, a target, a verdict, evidence, or a call input. When deepGap*, deepEvidence* or deepExpectationGap fields are supplied, treat them only as a low-confidence shadow comparison built from revenue growth translated through explicit margin and cash-conversion scenarios — never as direct owner-cash-flow evidence, proof, a probability, a verdict, or a call input. Treat evidenceAtoms as dated, cited input facts only — never as a computed deep expectation gap, never as proof that the price-implied requirement is met, and never treat revenue, EPS, margin or cash-conversion atoms as owner-cash-flow evidence. guidanceAtoms are optional model-proposed atoms, only for explicit forward-looking company statements in supplied official guidance rows: copy only numbers and horizons stated there, use independence company, cite the guidance row id, omit the array when no exact guidance is present, and never infer guidance from realized results, analyst estimates, news commentary, or forward-looking-risk boilerplate. When no row exists, say estimates are missing rather than inferring valuation.`;
  const user = JSON.stringify({
    themes: useThemes,
    alreadyWatching: (watch ?? []).map((w) => `${w.asset_class}:${w.symbol}`),
    expectations: expectationRows,
    guidance: guidanceRows,
    sources,
  });
  let filed = 0;
  const failures: string[] = [];
  const wallDeadline = Date.now() + WEEKLY_IDEAS_WALL_MS;
  for (const p of providers) {
    if (Date.now() >= wallDeadline) {
      failures.push("turn_deadline");
      break;
    }
    try {
      const providerTurn = weeklyIdeasProviderTurn(turn, Date.now(), wallDeadline);
      const out = await callModelRetry(p, system, user, providerTurn, 1800);
      await telemetry(sb, userId, {
        route: ROUTE_CHAT,
        provider_id: p.id,
        rung: p.rung,
        latency_ms: out.latencyMs,
        prompt_tokens: out.promptTokens,
        completion_tokens: out.completionTokens,
        outcome: "ok",
        detail: { kind: "weekly_ideas" },
      });
      const validSourceIds = new Set([
        ...sources.map((s) => s.id),
        ...expectationRows.map((row) => String(row.id)),
        ...guidanceRows.map((row) => row.id),
      ]);
      const ideas = (jsonArray(out.text) ?? []).slice(0, 3).flatMap((raw) => {
        if (!raw || typeof raw !== "object") return [];
        const r = raw as Record<string, unknown>;
        const symbol = String(r.symbol ?? "")
          .trim()
          .toUpperCase();
        const assetClass = String(r.assetClass ?? "");
        const citations = Array.isArray(r.citations) ? r.citations.map(String) : [];
        const guidanceAtoms = normalizeGuidanceAtoms(
          r.guidanceAtoms,
          [...validSourceIds],
          guidanceTextById,
        );
        const required = [r.case, r.caseFr, r.proveWrong, r.proveWrongFr, r.theme, r.themeFr].every(
          (x) => typeof x === "string" && String(x).trim().length >= 12,
        );
        const forbidden = ["price", "target", "size", "account", "quantity"].some(
          (k) => r[k] !== undefined,
        );
        const adviceLike = [r.case, r.caseFr, r.proveWrong, r.proveWrongFr].some(
          (x) => adviceTier(String(x ?? "")) === "advice_like",
        );
        if (
          !TICKER.test(symbol) ||
          !IDEA_ASSET_CLASSES.has(assetClass) ||
          !required ||
          forbidden ||
          adviceLike ||
          !isArchetype(r.betKind) ||
          citations.length === 0 ||
          citations.some((c) => !validSourceIds.has(c))
        )
          return [];
        return [
          {
            symbol,
            assetClass,
            theme: String(r.theme).slice(0, 120),
            themeFr: String(r.themeFr).slice(0, 120),
            case: String(r.case).slice(0, 2400),
            caseFr: String(r.caseFr).slice(0, 2400),
            proveWrong: String(r.proveWrong).slice(0, 800),
            proveWrongFr: String(r.proveWrongFr).slice(0, 800),
            betKind: r.betKind,
            citations,
            guidanceAtoms,
          },
        ];
      });
      const ideaExpectations = new Map<string, Record<string, unknown>>();
      for (const idea of ideas) {
        const key = `${idea.assetClass}:${idea.symbol}`;
        ideaExpectations.set(key, expectationsByKey.get(key) ?? { expectationsMissing: true });
      }
      for (const idea of ideas) {
        const title = `${idea.symbol}: ${idea.theme}`;
        const key = `${idea.assetClass}:${idea.symbol}`;
        const expectationData = ideaExpectations.get(key) ?? { expectationsMissing: true };
        const deterministicAtoms = Array.isArray(expectationData.evidenceAtoms)
          ? (expectationData.evidenceAtoms as EvidenceAtom[])
          : [];
        /* Model-proposed guidance atoms have already passed deterministic
           citation/shape/excerpt validation; invalid ones never reach here. */
        const inputAtoms = [...deterministicAtoms, ...idea.guidanceAtoms];
        const divergenceAtoms = buildGuidanceConsensusDivergenceAtoms(inputAtoms);
        const evidenceAtoms = [...inputAtoms, ...divergenceAtoms].slice(0, 12);
        const citedIds = new Set([
          ...idea.citations,
          ...deterministicAtoms.flatMap((atom) => atom.sourceIds),
          ...idea.guidanceAtoms.flatMap((atom) => atom.sourceIds),
        ]);
        const { error } = await sb.from("agent_suggestions").insert({
          user_id: userId,
          kind: "idea",
          status: "pending",
          title,
          title_fr: `${idea.symbol} : ${idea.themeFr}`,
          payload: {
            ...idea,
            ...expectationData,
            evidenceAtoms,
            evidenceAtomCount: evidenceAtoms.length,
            commensurateEvidenceAtomCount: evidenceAtoms.filter(isEvidenceAtomCommensurable).length,
            thesis: idea.case,
            thesisFr: idea.caseFr,
            sources: [
              ...sources.filter((source) => citedIds.has(source.id)),
              ...expectationRows.filter((row) => citedIds.has(String(row.id))),
              ...guidanceRows.filter((row) => citedIds.has(row.id)),
            ],
          },
          dedupe_key: `idea:${idea.assetClass}:${idea.symbol}`,
        });
        if (!error) filed++;
      }
      await sb.from("ai_usage_claims").update({ state: "finalized" }).eq("id", claim);
      return json({ ok: true, filed, considered: ideas.length });
    } catch (e) {
      failures.push(errorCode(e, e instanceof Error ? e.name : "unknown"));
    }
  }
  await sb.from("ai_usage_claims").update({ state: "denied" }).eq("id", claim);
  return json({ error: "model_unavailable", detail: failures }, 503);
}

export async function investAiHandler(req: Request, client?: SupabaseClient): Promise<Response> {
  const turn = startTurn(Date.now(), EDGE_WALL_MS);
  if (req.method === "OPTIONS") return corsPreflight();
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const sb = client ?? serviceClient();
  const body = await readJsonObjectAtMost(req, INVEST_AI_REQUEST_LIMIT);
  if (body === null) return json({ error: "request_too_large" }, 413);
  const preaction = String(body.action ?? "chat");
  if (
    preaction === "weekly-ideas" &&
    (await sweepSecretMatches(
      req.headers.get("x-invest-sweep"),
      Deno.env.get("INVEST_SWEEP_SECRET"),
    ))
  ) {
    /* The sweep must not wait on a model batch: queue the batch when the
       runtime supports it and answer the caller immediately. Outside the
       edge runtime (tests and local tooling) keep the synchronous answer. */
    const work = weeklyIdeas(sb, String(body.userId ?? ""), turn);
    const edge = (
      globalThis as {
        EdgeRuntime?: { waitUntil?: (p: Promise<unknown>) => void };
      }
    ).EdgeRuntime;
    if (edge?.waitUntil) {
      edge.waitUntil(
        work.catch((e) => {
          console.error("weekly ideas batch failed", e instanceof Error ? e.message : String(e));
        }),
      );
      return json({ ok: true, queued: true }, 202);
    }
    return await work;
  }
  const me = await caller(req, sb);
  if (!me) return json({ error: "unauthorized" }, 401);
  const access = await requireAccess(sb, me.id);
  if (!access.ok) return json({ error: access.error }, access.status);
  // Cloud-rung consent lives in the holder's profile prefs — the request
  // body can't assert it.
  const { data: prof } = await sb
    .from("profiles")
    .select("prefs")
    .eq("user_id", me.id)
    .maybeSingle();
  const internal = access.role === "admin" || isInternalDutivaAccount(me);
  // Consent is asked for, never assumed — the internal tier widens what
  // Tally may propose, not where a holder's book is sent.
  const consent = (prof?.prefs as Record<string, unknown> | null)?.cloudConsent === true;
  const action = String(body.action ?? "chat");

  /* Switched-off GenAI actions (D26) are refused before any claim or model
     call — the app hides them, and an old tab or a direct call can't run
     them either. Chat's own drafting tools don't come through here. */
  if (GENAI_OFF.has(action)) return json({ error: "feature_off" }, 410);

  /* Every model-calling action except chat (which claims inside, with its
     own finalize/deny bookkeeping) takes a claim up front. */
  let modelClaim: string | null = null;
  if (MODEL_ACTIONS.has(action)) {
    const claimed = await claimUsage(
      sb,
      me.id,
      action === "news-digest" || action === "voice" ? ROUTE_AMBIENT : ROUTE_CHAT,
    );
    if (claimed === "error") return json({ error: "usage_claim_failed" }, 402);
    if (claimed === null) return json({ error: "rate_limited" }, 429);
    modelClaim = claimed;
  }

  try {
    switch (action) {
      case "chat": {
        const turnWork = () => chat(sb, me.id, consent, internal, body, turn);
        return (req.headers.get("accept") ?? "").includes("text/event-stream")
          ? sseChat(turnWork)
          : await turnWork();
      }
      case "draft-strategy":
      case "draft-thesis":
      case "draft-swot":
      case "draft-scan":
      case "draft-goal":
        return await settleClaimedAction(sb, modelClaim, () =>
          draft(sb, me.id, consent, internal, action, body, turn),
        );
      case "review-memories": {
        const { data: mems } = await sb
          .from("invest_memory_items")
          .select("*")
          .eq("user_id", me.id)
          .eq("source", "model_proposed")
          .is("deleted_at", null)
          .order("created_at", { ascending: false })
          .limit(50);
        // Keep the action's older wire shape beside the vault columns: a
        // client written for invest_memories still reads source/symbol.
        const review = (mems ?? []).map((m) => ({
          ...m,
          source: "tally",
          symbol: m.subject_kind === "symbol" ? m.subject_ref : null,
        }));
        return json({ ok: true, review });
      }
      case "model-status":
        return await modelStatus(sb, me.id, consent, internal);
      case "calls": {
        if (!internal) return json({ error: "forbidden" }, 403);
        const [
          { data: calls, error: callsErr },
          { data: scores, error: scoresErr },
          { data: calibrationRows, error: calibrationErr },
        ] = await Promise.all([
          sb
            .from("invest_calls")
            .select(
              "id,symbol,asset_class,stance,reasons,entry,exit,size,placement,defaults_used,missing,mark::text,mark_as_of,sleeve,benchmark_symbol,benchmark_mark::text,issued_at",
            )
            .eq("user_id", me.id)
            .is("superseded_at", null)
            .order("issued_at", { ascending: false }),
          sb
            .from("invest_call_scores")
            .select(
              "call_id,horizon_months,symbol,asset_class,stance,reasons,sleeve,benchmark_symbol,symbol_return_pct::text,benchmark_return_pct::text,excess_vs_benchmark_pct::text,excess_vs_doing_nothing_pct::text,measured_at",
            )
            .eq("user_id", me.id)
            .order("measured_at", { ascending: false })
            .limit(500),
          sb
            .from("invest_expectation_calibration_reports")
            .select("as_of,report_version,generated_at,report")
            .eq("report_version", EXPECTATION_CALIBRATION_REPORT_VERSION)
            .order("as_of", { ascending: false })
            .limit(1),
        ]);
        if (callsErr || scoresErr) return json({ error: "read_failed" }, 500);
        const themeState = await readIdeaThemes(sb, me.id);
        return json({
          ok: true,
          calls: calls ?? [],
          scores: scores ?? [],
          ideaThemes: themeState.themes,
          ideaThemesCustomized: themeState.customized,
          calibrationReport: expectationCalibrationReportEnvelope(
            calibrationRows?.[0] ?? null,
            calibrationErr !== null,
          ),
        });
      }
      case "idea-themes": {
        if (!internal) return json({ error: "forbidden" }, 403);
        if (!Array.isArray(body.themes)) {
          const state = await readIdeaThemes(sb, me.id);
          return json({ ok: true, themes: state.themes, customized: state.customized });
        }
        const seen = new Set<string>();
        const themes: string[] = [];
        for (const raw of body.themes.slice(0, 8)) {
          const theme = String(raw ?? "")
            .replace(/\s+/g, " ")
            .trim();
          if (theme.length < 2 || theme.length > 80) return json({ error: "invalid_theme" }, 400);
          const key = theme.toLowerCase();
          if (seen.has(key)) continue;
          seen.add(key);
          themes.push(theme);
        }
        if (themes.length === 0) return json({ error: "invalid_theme" }, 400);
        const { error } = await sb.rpc("invest_replace_idea_themes", {
          p_user: me.id,
          p_themes: themes,
        });
        if (error) return json({ error: "write_failed" }, 500);
        return json({ ok: true, themes, customized: true });
      }
      case "ideas":
        if (!internal) return json({ error: "forbidden" }, 403);
        return await weeklyIdeas(sb, me.id, turn, true);
      case "undo-chat-action":
        return await undoChat(sb, me.id, body);
      case "voice":
        return await settleClaimedAction(sb, modelClaim, () =>
          voice(sb, me.id, consent, body, turn),
        );
      case "news-digest":
        return await settleClaimedAction(sb, modelClaim, () =>
          newsDigest(sb, me.id, consent, body, turn),
        );
      case "reaction": {
        const event = String(body.event ?? "");
        if (!(REACTION_VOCABULARY as readonly string[]).includes(event)) {
          return json({ error: "unknown_reaction" }, 400);
        }
        const messageId = String(body.messageId ?? "");
        const feedback = event === "helpful" ? "up" : "down";
        const { data: rows, error } = await sb
          .from("invest_chat_messages")
          .update({ feedback })
          .eq("id", messageId)
          .eq("user_id", me.id)
          .select("id");
        if (error) return json({ error: "write_failed" }, 500);
        if (!rows?.length) return json({ error: "message_not_found" }, 404);
        /* Why it was marked down (0018). A separate write so a function
           deployed before the migration still saves the up/down flag. */
        await sb
          .from("invest_chat_messages")
          .update({ feedback_reason: event === "helpful" ? null : event })
          .eq("id", messageId)
          .eq("user_id", me.id);
        return json({ ok: true, feedback });
      }
      default:
        return json({ error: "unknown_action" }, 400);
    }
  } catch (e) {
    /* Run rows are member-readable. Keep only a stable code there; the
       raw exception stays in operator logs because it can carry schema or
       environment detail. */
    console.error("invest-ai action failed", { action, error: e });
    await auditRun(sb, me.id, {
      status: "failed",
      summary: `ai:${action} failed`,
      warningDetails: [{ code: "internal", detail: errorCode(e, "internal_error") }],
    });
    return json({ error: "internal" }, 500);
  }
}

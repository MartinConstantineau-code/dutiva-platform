/**
 * The bedrock provider kind — the SDK half. providerChain's wire is
 * OpenAI-compatible HTTP; Bedrock isn't, so `kind === 'bedrock'` rows
 * dispatch here. The row carries no URLs: `endpoint` names the AWS
 * region (must be a Canadian one — see bedrockConverse.ts), `model`
 * the model or inference-profile id, and `api_key_env`/`secret_key_env`
 * the edge-secret NAMES the IAM key pair lives under. Secrets are
 * never in the row and never come from a client (AGENTS.md rule 5).
 *
 * Chat uses ConverseStream (mapped in bedrockConverse.ts onto the same
 * ModelReply shape the OpenAI SSE loop produces — same events reach
 * chatStream.ts). Embeddings use InvokeModel for Cohere Embed
 * Multilingual, 1024 dimensions.
 *
 * Signing is the official AWS SDK for JavaScript v3 over npm: —
 * @aws-sdk/client-bedrock-runtime@3.1164.0 (published 2026-11-06).
 * Hand-rolled SigV4 is a security bug waiting to happen. The request
 * handler is @smithy/fetch-http-handler so the transport is plain
 * fetch in Deno and Node alike (no node:http polyfill needed).
 */
import {
  BedrockRuntimeClient,
  ConverseStreamCommand,
  InvokeModelCommand,
  type Message,
  type SystemContentBlock,
  type ToolConfiguration,
} from 'npm:@aws-sdk/client-bedrock-runtime@3.1164.0'
import { FetchHttpHandler } from 'npm:@smithy/fetch-http-handler@5.8.1'
import {
  bedrockCanadaError,
  bedrockChatCapable,
  cohereEmbedBody,
  ConverseAccumulator,
  readCohereEmbed,
  toConverse,
  toToolConfig,
  type EmbedInputType,
} from './bedrockConverse.ts'
import type { ChatMessage, ModelReply, Provider } from './providers.ts'

export interface BedrockCredentials {
  accessKeyId: string
  secretAccessKey: string
}

/** Edge-secret lookup — the row names the vars; the values live in
    function secrets only. Missing pair = the rung can't serve. */
export function bedrockCredentials(p: Provider, env: (name: string) => string | undefined): BedrockCredentials {
  const accessKeyId = p.apiKeyEnv ? env(p.apiKeyEnv) : undefined
  const secretAccessKey = p.secretKeyEnv ? env(p.secretKeyEnv) : undefined
  if (!accessKeyId || !secretAccessKey) throw new Error('bedrock_no_credentials')
  return { accessKeyId, secretAccessKey }
}

export function bedrockClient(p: Provider, creds: BedrockCredentials): BedrockRuntimeClient {
  const err = bedrockCanadaError(p)
  if (err) throw new Error(err)
  return new BedrockRuntimeClient({
    region: p.endpoint,
    credentials: creds,
    requestHandler: new FetchHttpHandler(),
  })
}

/** One streamed Converse call — ConverseStream events fold through the
    shared accumulator into the ModelReply shape callers already hold. */
export async function converseStream(
  p: Provider,
  creds: BedrockCredentials,
  messages: ChatMessage[],
  tools: unknown[],
  onDelta: ((acc: ModelReply) => void) | null,
  signal?: AbortSignal,
): Promise<ModelReply> {
  if (tools.length && !bedrockChatCapable(p.model)) throw new Error('bedrock_no_tool_use')
  const client = bedrockClient(p, creds)
  const { system, messages: convMessages } = toConverse(messages)
  const res = await client.send(
    new ConverseStreamCommand({
      modelId: p.model,
      system: system.length ? (system as SystemContentBlock[]) : undefined,
      // The mapper emits the wire shape verbatim — the SDK's member
      // types are unions, so the boundary casts once, at the seam.
      messages: convMessages as Message[],
      toolConfig: toToolConfig(tools) as ToolConfiguration | undefined,
      inferenceConfig: { maxTokens: 450 },
    }),
    { abortSignal: signal },
  )
  const acc = new ConverseAccumulator()
  if (!res.stream) throw new Error('bedrock_no_stream')
  for await (const event of res.stream) {
    acc.push(event as unknown as Record<string, unknown>, onDelta)
  }
  return acc.acc
}

/** Cohere Embed via InvokeModel — 1024-dim vectors. `inputType` rides
    to Cohere unchanged: search_document indexing, search_query matching. */
export async function bedrockEmbed(
  p: Provider,
  creds: BedrockCredentials,
  text: string,
  inputType: EmbedInputType,
  signal?: AbortSignal,
): Promise<{ vector: number[]; inputTokens?: number }> {
  const client = bedrockClient(p, creds)
  const res = await client.send(
    new InvokeModelCommand({
      modelId: p.model,
      contentType: 'application/json',
      accept: 'application/json',
      body: JSON.stringify(cohereEmbedBody(text, inputType)),
    }),
    { abortSignal: signal },
  )
  const body = JSON.parse(new TextDecoder().decode(res.body))
  const out = readCohereEmbed(body)
  if (!out) throw new Error('embed_empty')
  // The bedrock token-count header beats the body's optional field —
  // it's what billing counts. httpHeaders sits outside the typed
  // ResponseMetadata contract, so read it loosely.
  const meta = res.$metadata as { httpHeaders?: Record<string, string> } | undefined
  const headerTokens = meta?.httpHeaders?.['x-amzn-bedrock-input-token-count']
  const inputTokens = headerTokens != null ? Number(headerTokens) : out.inputTokens
  return { vector: out.vector, inputTokens: Number.isFinite(inputTokens) ? inputTokens : undefined }
}

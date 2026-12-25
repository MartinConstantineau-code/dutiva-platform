import { assertEquals } from 'jsr:@std/assert'
import {
  MIRA_MODEL_RESPONSE_LIMIT,
  runModel,
  runModelStream,
  type Provider,
} from './providers.ts'
import { readJsonResponseAtMost } from '../_shared/httpBody.ts'

function provider(port: number, endpoint = `http://127.0.0.1:${port}`): Provider {
  return {
    id: 'provider-fixture',
    kind: 'openai',
    endpoint,
    model: 'fixture',
    apiKeyEnv: null,
    secretKeyEnv: null,
    cfIdEnv: null,
    cfSecretEnv: null,
    requiresConsent: false,
    rung: 1,
  }
}

function telemetryDb() {
  const rows: Record<string, unknown>[] = []
  return {
    rows,
    db: {
      from: () => ({
        insert: (row: Record<string, unknown>) => {
          rows.push(row)
          return Promise.resolve({ data: null, error: null })
        },
      }),
    },
  }
}

function completionBody(content: string): string {
  return JSON.stringify({ choices: [{ message: { content } }] })
}

async function withJsonResponse<T>(
  body: string,
  headers: Record<string, string>,
  run: (port: number) => Promise<T>,
): Promise<T> {
  const server = Deno.serve({ hostname: '127.0.0.1', port: 0 }, () =>
    new Response(body, {
      status: 200,
      headers: { 'content-type': 'application/json', ...headers },
    })
  )
  const port = server.addr.transport === 'tcp' ? server.addr.port : 0
  try {
    return await run(port)
  } finally {
    await server.shutdown()
  }
}

Deno.test('mira model refuses a credentialed provider endpoint before any upstream call', async () => {
  let hits = 0
  const server = Deno.serve({ hostname: '127.0.0.1', port: 0 }, () => {
    hits += 1
    return new Response(completionBody('contacted'), { headers: { 'content-type': 'application/json' } })
  })
  const port = server.addr.transport === 'tcp' ? server.addr.port : 0
  const telemetry = telemetryDb()
  try {
    const result = await runModel(
      telemetry.db as never,
      'user-fixture',
      'mira_chat',
      [provider(port, `http://user@127.0.0.1:${port}`)],
      [{ role: 'user', content: 'synthetic prompt' }],
      [],
    )
    assertEquals(result, null)
    assertEquals(hits, 0)
    assertEquals(
      (telemetry.rows.at(-1)?.detail as { err?: string } | undefined)?.err,
      'provider_endpoint_invalid',
    )
  } finally {
    await server.shutdown()
  }
})

Deno.test('mira model accepts a completion exactly at the response ceiling', async () => {
  const base = completionBody('')
  const padding = MIRA_MODEL_RESPONSE_LIMIT - new TextEncoder().encode(base).length
  const content = 'x'.repeat(padding)
  const body = completionBody(content)
  assertEquals(new TextEncoder().encode(body).length, MIRA_MODEL_RESPONSE_LIMIT)
  const telemetry = telemetryDb()
  const result = await withJsonResponse(body, {}, async (port) =>
    await runModel(
      telemetry.db as never,
      'user-fixture',
      'mira_chat',
      [provider(port)],
      [{ role: 'user', content: 'synthetic prompt' }],
      [],
    )
  )
  assertEquals(result?.reply.content, content)
  assertEquals(telemetry.rows.at(-1)?.outcome, 'ok')
})

Deno.test('mira model refuses an over-ceiling completion body', async () => {
  const telemetry = telemetryDb()
  const result = await withJsonResponse(
    completionBody('x'.repeat(MIRA_MODEL_RESPONSE_LIMIT)),
    {},
    async (port) =>
      await runModel(
        telemetry.db as never,
        'user-fixture',
        'mira_chat',
        [provider(port)],
        [{ role: 'user', content: 'synthetic prompt' }],
        [],
      ),
  )
  assertEquals(result, null)
  assertEquals(telemetry.rows.at(-1)?.outcome, 'error')
  assertEquals(
    (telemetry.rows.at(-1)?.detail as { err?: string } | undefined)?.err,
    'model_response_too_large',
  )
})

Deno.test('mira upstream JSON refuses a declared over-ceiling length before reading', async () => {
  const read = await readJsonResponseAtMost(
    new Response(completionBody('small'), {
      headers: { 'content-length': String(MIRA_MODEL_RESPONSE_LIMIT + 1) },
    }),
    MIRA_MODEL_RESPONSE_LIMIT,
  )
  assertEquals(read, { kind: 'too_large' })
})

Deno.test('mira model cannot stream past the response ceiling', async () => {
  const telemetry = telemetryDb()
  const server = Deno.serve({ hostname: '127.0.0.1', port: 0 }, () => {
    const event = `data: ${JSON.stringify({
      choices: [{ delta: { content: 'x'.repeat(MIRA_MODEL_RESPONSE_LIMIT) } }],
    })}\n\n`
    return new Response(event, { headers: { 'content-type': 'text/event-stream' } })
  })
  const port = server.addr.transport === 'tcp' ? server.addr.port : 0
  try {
    const result = await runModelStream(
      telemetry.db as never,
      'user-fixture',
      'mira_chat',
      [provider(port)],
      [{ role: 'user', content: 'synthetic prompt' }],
      [],
      null,
    )
    assertEquals(result, null)
    assertEquals(
      (telemetry.rows.at(-1)?.detail as { err?: string } | undefined)?.err,
      'model_response_too_large',
    )
  } finally {
    await server.shutdown()
  }
})

Deno.test('malformed mira upstream JSON remains an ordinary upstream failure', async () => {
  const telemetry = telemetryDb()
  const result = await withJsonResponse('not json', {}, async (port) =>
    await runModel(
      telemetry.db as never,
      'user-fixture',
      'mira_chat',
      [provider(port)],
      [{ role: 'user', content: 'synthetic prompt' }],
      [],
    )
  )
  assertEquals(result, null)
  assertEquals(
    (telemetry.rows.at(-1)?.detail as { err?: string } | undefined)?.err,
    'model_response_bad_json',
  )
})

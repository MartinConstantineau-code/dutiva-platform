import { assertEquals } from 'jsr:@std/assert'
import { runChatTurn } from './chatStream.ts'
import type { ChatTurnDeps, TurnModelReply } from './chatStream.ts'

Deno.test('chat stream: the client can reconstruct the exact filed reply bytes', async () => {
  const events: Array<Record<string, unknown>> = []
  let savedText = ''
  let trustedText = ''
  const raw = '  **Noted.** Walks help you.  '
  const deps: ChatTurnDeps = {
    emit: (o) => events.push(o as Record<string, unknown>),
    now: () => 0,
    lang: 'en',
    crisis: null,
    markCrisis: null,
    echo: 'Mornings',
    shape: 'full',
    message: 'Mornings',
    legalLimit: false,
    memberRowId: 'member-row',
    messages: [],
    turnTools: [],
    sources: [],
    runModelStream: (_tools, onDelta) => {
      const acc: TurnModelReply = { content: raw, toolCalls: [] }
      onDelta(acc)
      return Promise.resolve({ reply: acc, provider: { id: 'test-provider' } })
    },
    executeTool: () => Promise.resolve({ text: '' }),
    logSafety: () => {},
    saveReply: (content) => {
      savedText = content
      return Promise.resolve({ id: 'reply-row' })
    },
    recordTrustedText: (content, messageId) => {
      assertEquals(messageId, 'reply-row')
      trustedText = content
    },
  }
  await runChatTurn(deps)

  // Applying the wire semantics — append deltas, drop on restart, replace
  // whole — must yield the exact persisted artifact whose digest a speech
  // permit binds. Leading/trailing transport whitespace is the regression:
  // deltas alone cannot prove that artifact byte-for-byte.
  let reconstructed = ''
  for (const e of events) {
    if (e.type === 'delta') reconstructed += String(e.text)
    if (e.type === 'restart') reconstructed = ''
    if (e.type === 'replace') reconstructed = String(e.text)
  }
  assertEquals(savedText, '**Noted.** Walks help you.')
  assertEquals(trustedText, savedText)
  assertEquals(reconstructed, savedText)
  assertEquals(
    events.some((e) => e.type === 'delta') &&
      events.some((e) => e.type === 'replace' && e.text === savedText),
    true,
  )
  assertEquals(events[events.length - 1], {
    type: 'done',
    messageId: 'reply-row',
    proposals: [],
  })
})

Deno.test('chat stream: a marked reply carries the mark on its exact replacement and is never trusted', async () => {
  const events: Array<Record<string, unknown>> = []
  let trusted = 0
  const raw = 'You matter. Call or text 9-8-8.'
  const deps: ChatTurnDeps = {
    emit: (o) => events.push(o as Record<string, unknown>),
    now: () => 0,
    lang: 'en',
    crisis: { self: true, others: false },
    markCrisis: { self: true, others: false },
    echo: 'I feel unsafe',
    shape: 'full',
    message: 'I feel unsafe',
    legalLimit: false,
    memberRowId: 'member-row',
    messages: [],
    turnTools: [],
    sources: [],
    runModelStream: (_tools, onDelta) => {
      const acc: TurnModelReply = { content: raw, toolCalls: [] }
      onDelta(acc)
      return Promise.resolve({ reply: acc, provider: { id: 'test-provider' } })
    },
    executeTool: () => Promise.resolve({ text: '' }),
    logSafety: () => {},
    saveReply: () => Promise.resolve({ id: 'reply-row' }),
    recordTrustedText: () => {
      trusted++
    },
  }
  await runChatTurn(deps)
  const replacement = events.find((e) => e.type === 'replace')
  assertEquals(replacement?.text, raw)
  assertEquals(replacement?.safety, true)
  assertEquals(trusted, 0)
})

Deno.test('chat stream: the fixed legal-limit answer records trusted speech authority', async () => {
  const events: Array<Record<string, unknown>> = []
  let trusted = 0
  const deps: ChatTurnDeps = {
    emit: (o) => events.push(o as Record<string, unknown>),
    now: () => 0,
    lang: 'en',
    crisis: null,
    markCrisis: null,
    echo: 'Mornings',
    shape: 'full',
    message: 'Mornings',
    legalLimit: true,
    memberRowId: 'member-row',
    messages: [],
    turnTools: [],
    sources: [],
    runModelStream: () => Promise.reject(new Error('the model must not run')),
    executeTool: () => Promise.resolve({ text: '' }),
    logSafety: () => {},
    saveReply: () => Promise.resolve({ id: 'reply-row' }),
    recordTrustedText: (_content, messageId) => {
      if (messageId === 'reply-row') trusted++
    },
  }
  await runChatTurn(deps)
  assertEquals(trusted, 1)
  assertEquals(events.some((e) => e.type === 'done' && e.messageId === 'reply-row'), true)
})

Deno.test('chat stream: a reshaped light answer is fixed server text with trusted speech authority', async () => {
  const events: Array<Record<string, unknown>> = []
  let trustedText = ''
  const raw = `**Hello.** ${'It sounds like you are carrying quite a lot today. '.repeat(5)}`
  const deps: ChatTurnDeps = {
    emit: (o) => events.push(o as Record<string, unknown>),
    now: () => 0,
    lang: 'en',
    crisis: null,
    markCrisis: null,
    echo: 'hello',
    shape: 'light',
    message: 'hello',
    legalLimit: false,
    memberRowId: 'member-row',
    messages: [],
    turnTools: [],
    sources: [],
    runModelStream: (_tools, onDelta) => {
      const acc: TurnModelReply = { content: raw, toolCalls: [] }
      onDelta(acc)
      return Promise.resolve({ reply: acc, provider: { id: 'test-provider' } })
    },
    executeTool: () => Promise.resolve({ text: '' }),
    logSafety: () => {},
    saveReply: () => Promise.resolve({ id: 'reply-row' }),
    recordTrustedText: (content, messageId) => {
      assertEquals(messageId, 'reply-row')
      trustedText = content
    },
  }
  await runChatTurn(deps)
  const replacement = events.find((e) => e.type === 'replace')
  assertEquals(replacement?.text, 'Hi — glad you stopped by. How’s today going?')
  assertEquals(replacement?.safety, undefined)
  assertEquals(trustedText, replacement?.text)
})

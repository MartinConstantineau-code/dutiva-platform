import { assertEquals, assertThrows } from 'jsr:@std/assert'
import {
  BEDROCK_STREAM_RESPONSE_LIMIT,
  ConverseAccumulator,
} from './bedrockConverse.ts'

Deno.test('bedrock stream accumulator joins ordinary text and records usage', () => {
  const acc = new ConverseAccumulator()
  acc.push({ contentBlockDelta: { delta: { text: 'Hello' } } }, null)
  acc.push({ contentBlockDelta: { delta: { text: ' there' } } }, null)
  acc.push({ metadata: { usage: { inputTokens: 12, outputTokens: 3 } } }, null)
  assertEquals(acc.acc.content, 'Hello there')
  assertEquals(acc.acc.usage, { prompt_tokens: 12, completion_tokens: 3 })
})

Deno.test('bedrock stream accumulator accepts the exact response ceiling', () => {
  const acc = new ConverseAccumulator()
  acc.push(
    { contentBlockDelta: { delta: { text: 'x'.repeat(BEDROCK_STREAM_RESPONSE_LIMIT) } } },
    null,
  )
  assertEquals(acc.acc.content?.length, BEDROCK_STREAM_RESPONSE_LIMIT)
})

Deno.test('bedrock stream accumulator refuses over-limit text before appending', () => {
  const acc = new ConverseAccumulator()
  assertThrows(
    () =>
      acc.push(
        { contentBlockDelta: { delta: { text: 'x'.repeat(BEDROCK_STREAM_RESPONSE_LIMIT + 1) } } },
        null,
      ),
    Error,
    'model_response_too_large',
  )
  assertEquals(acc.acc.content, '')
})

Deno.test('bedrock stream accumulator counts tool arguments toward the same ceiling', () => {
  const acc = new ConverseAccumulator()
  acc.push(
    { contentBlockStart: { contentBlockIndex: 0, start: { toolUse: { toolUseId: 'c1', name: 'draft' } } } },
    null,
  )
  assertThrows(
    () =>
      acc.push(
        {
          contentBlockDelta: {
            contentBlockIndex: 0,
            delta: { toolUse: { input: 'x'.repeat(BEDROCK_STREAM_RESPONSE_LIMIT + 1) } },
          },
        },
        null,
      ),
    Error,
    'model_response_too_large',
  )
})

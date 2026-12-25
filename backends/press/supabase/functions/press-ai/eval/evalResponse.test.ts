import { assertEquals } from '@std/assert'
import { EVAL_RESPONSE_LIMIT, readEvalAnswer } from './eval.ts'

const bytes = new TextEncoder()

function exactBody(): string {
  const skeleton = '{"pad":""}'
  return `{"pad":"${'x'.repeat(EVAL_RESPONSE_LIMIT - bytes.encode(skeleton).length)}"}`
}

Deno.test('Paige eval answer accepts exact-ceiling JSON', async () => {
  const answer = await readEvalAnswer(new Response(exactBody(), { status: 200 }))
  assertEquals((answer.body as { error?: unknown }).error, undefined)
  assertEquals(answer.status, 200)
})

Deno.test('Paige eval answer refuses a declared over-ceiling body before reading it', async () => {
  const answer = await readEvalAnswer(
    new Response('{}', {
      status: 200,
      headers: { 'content-length': String(EVAL_RESPONSE_LIMIT + 1) },
    }),
  )
  assertEquals(answer.body, { error: 'eval_response_too_large' })
})

Deno.test('Paige eval answer refuses a streamed over-ceiling body', async () => {
  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(bytes.encode('x'.repeat(EVAL_RESPONSE_LIMIT + 1)))
      controller.close()
    },
  })
  const answer = await readEvalAnswer(new Response(body, { status: 200 }))
  assertEquals(answer.body, { error: 'eval_response_too_large' })
})

Deno.test('Paige eval answer keeps malformed JSON as an ordinary eval failure', async () => {
  const answer = await readEvalAnswer(new Response('not json', { status: 500 }))
  assertEquals(answer.status, 500)
  assertEquals((answer.body as { error?: string }).error, 'not_json')
})

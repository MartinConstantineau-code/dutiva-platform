// No network: exercise the exact pure edge helper with synthetic responses.
// node --experimental-strip-types --test scripts/test-candidate-submission-outcome.mjs
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { sendReservedApplication } from '../supabase/functions/candidate-job-agent/submission-outcome.ts'

test('2xx is accepted under the existing contract without retaining body', async () => {
  let calls = 0
  const result = await sendReservedApplication(async () => {
    calls++
    return new Response('synthetic private content', {status: 201})
  })
  assert.equal(calls, 1)
  assert.deepEqual(result, {status:'submitted',channel:'greenhouse_api',response:null,error:null})
})

test('definitive Greenhouse rejections settle failed, never retrying', async () => {
  for (const status of [400,401,403,404,422]) {
    let calls = 0
    const result = await sendReservedApplication(async () => {
      calls++
      return new Response('synthetic private content', {status})
    })
    assert.equal(calls, 1)
    assert.equal(result.status, 'failed')
    assert.equal(result.response, null)
    assert.equal(result.error, `HTTP ${status}`)
  }
})

test('ambiguous non-2xx outcomes are unconfirmed, not a resend instruction', async () => {
  for (const status of [408,409,425,429,500,503]) {
    let calls = 0
    const result = await sendReservedApplication(async () => {
      calls++
      return new Response('synthetic private content', {status})
    })
    assert.equal(calls, 1)
    assert.equal(result.status, 'unconfirmed')
    assert.equal(result.response, null)
    assert.equal(result.error, `HTTP ${status}`)
  }
})

test('lost response and timeout do not retry or retain exception content', async () => {
  for (const error of [new TypeError('synthetic private content'), new DOMException('synthetic private content','TimeoutError')]) {
    let calls = 0
    const result = await sendReservedApplication(async () => { calls++; throw error })
    assert.equal(calls, 1)
    assert.deepEqual(result, {status:'unconfirmed',channel:'greenhouse_api',response:null,error:'submission_outcome_unconfirmed'})
  }
})

import test from 'node:test'
import assert from 'node:assert/strict'
import handler from '../api/cron/invest-sweep.js'

function withEnv(t) {
  const keys = ['CRON_SECRET', 'INVEST_SUPABASE_URL', 'INVEST_SUPABASE_ANON_KEY', 'INVEST_SWEEP_SECRET']
  const old = Object.fromEntries(keys.map((k) => [k, process.env[k]]))
  process.env.CRON_SECRET = 'cron-secret'
  process.env.INVEST_SUPABASE_URL = 'https://invest.example'
  process.env.INVEST_SUPABASE_ANON_KEY = 'anon-key'
  process.env.INVEST_SWEEP_SECRET = 'sweep-secret'
  t.after(() => {
    for (const k of keys) {
      if (old[k] === undefined) delete process.env[k]
      else process.env[k] = old[k]
    }
  })
}

function cronRequest() {
  return new Request('https://deploy.example/api/cron/invest-sweep', {
    headers: { authorization: 'Bearer cron-secret' },
  })
}

test('a quick downstream rejection is not reported as dispatched', async (t) => {
  withEnv(t)
  const oldFetch = globalThis.fetch
  t.after(() => { globalThis.fetch = oldFetch })
  globalThis.fetch = async () => new Response('unauthorized', { status: 401 })

  const res = await handler(cronRequest(), {})
  assert.equal(res.status, 502)
  assert.deepEqual(await res.json(), { dispatched: false, downstreamStatus: 401 })
})

test('a quick downstream acceptance dispatches', async (t) => {
  withEnv(t)
  const oldFetch = globalThis.fetch
  t.after(() => { globalThis.fetch = oldFetch })
  globalThis.fetch = async () => new Response('{}', { status: 202 })

  const res = await handler(cronRequest(), {})
  assert.equal(res.status, 202)
  assert.deepEqual(await res.json(), { dispatched: true })
})

test('a delayed downstream rejection is still awaited and surfaced', async (t) => {
  withEnv(t)
  const oldFetch = globalThis.fetch
  t.after(() => { globalThis.fetch = oldFetch })
  globalThis.fetch = async () => {
    await new Promise((ok) => setTimeout(ok, 30))
    return new Response('unauthorized', { status: 401 })
  }

  const res = await handler(cronRequest(), {})
  assert.equal(res.status, 502)
  assert.deepEqual(await res.json(), { dispatched: false, downstreamStatus: 401 })
})

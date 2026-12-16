import { afterEach, describe, expect, it, vi } from 'vitest'

async function agentModule() {
  return await import('./boardFetch')
}

const bytes = (text: string) => new TextEncoder().encode(text).length

const boardBody = (pad: string) =>
  JSON.stringify({
    jobs: [{
      id: 42,
      title: 'Payroll Specialist',
      location: { name: 'Toronto, ON' },
      absolute_url: 'https://boards.greenhouse.io/acme/jobs/42',
      content: 'Run payroll.',
      pad,
    }],
  })

const formBody = (pad: string) => JSON.stringify({ questions: [], pad })

afterEach(() => {
  vi.unstubAllGlobals()
})

describe('job-board response byte ceilings', () => {
  it('accepts exactly the posting ceiling and refuses one byte more', async () => {
    const { fetchBoardPostings, JOB_BOARD_RESPONSE_LIMIT } = await agentModule()
    const base = bytes(boardBody(''))
    const exact = boardBody('x'.repeat(JOB_BOARD_RESPONSE_LIMIT - base))
    const over = boardBody('x'.repeat(JOB_BOARD_RESPONSE_LIMIT - base + 1))
    expect(bytes(exact)).toBe(JOB_BOARD_RESPONSE_LIMIT)
    vi.stubGlobal('fetch', async () => new Response(exact, { status: 200 }))
    const postings = await fetchBoardPostings({ ats: 'greenhouse', slug: 'acme' })
    expect(postings).toHaveLength(1)
    expect(postings[0].external_id).toBe('42')
    vi.stubGlobal('fetch', async () => new Response(over, { status: 200 }))
    await expect(fetchBoardPostings({ ats: 'greenhouse', slug: 'acme' })).resolves.toEqual([])
  })

  it('accepts exactly the application-form ceiling and refuses one byte more', async () => {
    const { fetchGreenhouseApplicationForm, GREENHOUSE_FORM_RESPONSE_LIMIT } = await agentModule()
    const base = bytes(formBody(''))
    const exact = formBody('x'.repeat(GREENHOUSE_FORM_RESPONSE_LIMIT - base))
    const over = formBody('x'.repeat(GREENHOUSE_FORM_RESPONSE_LIMIT - base + 1))
    expect(bytes(exact)).toBe(GREENHOUSE_FORM_RESPONSE_LIMIT)
    vi.stubGlobal('fetch', async () => new Response(exact, { status: 200 }))
    await expect(fetchGreenhouseApplicationForm('acme', '42')).resolves.toEqual(JSON.parse(exact))
    vi.stubGlobal('fetch', async () => new Response(over, { status: 200 }))
    await expect(fetchGreenhouseApplicationForm('acme', '42')).resolves.toBeNull()
  })
})

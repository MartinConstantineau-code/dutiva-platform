/**
 * Model-assisted recovery for monitor-law-changes — when a page stays broken,
 * the model suggests a replacement URL; the host allowlist is the SSRF guard
 * that keeps a suggestion from pointing the fetch anywhere else.
 */
import type { PageConfig } from './pages.ts'
import { readUpstreamJson } from '../_shared/modelUpstream.ts'
import { providerFetch } from '../_shared/providerFetch.ts'

/** Ask the model to suggest a likely current URL for a legislation page that moved. */
export async function findNewUrl(
  page: PageConfig,
  statusCode: number,
  hfToken: string,
): Promise<string | null> {
  if (!hfToken) return null
  try {
    const res = await providerFetch('https://api-inference.huggingface.co/v1/chat/completions', {
      method: 'POST',
      headers: { Authorization: `Bearer ${hfToken}`, 'Content-Type': 'application/json' },
      redirect: 'error',
      body: JSON.stringify({
        model: 'mistralai/Mistral-7B-Instruct-v0.3',
        messages: [
          {
            role: 'system',
            content:
              'You are a Canadian legal research assistant. When given a broken or moved ' +
              'government legislation URL, output ONLY the most likely current URL for that ' +
              'specific law — no explanation, no markdown, just the raw URL. ' +
              'Use official government domains: ontario.ca/laws, laws-lois.justice.gc.ca, ' +
              'bclaws.gov.bc.ca, qp.alberta.ca, legisquebec.gouv.qc.ca, laws.gnb.ca, ' +
              'nslegislature.ca, assembly.nl.ca, princeedwardisland.ca, web2.gov.mb.ca, ' +
              'qp.gov.sk.ca, justice.gov.nt.ca, nunavutlegislation.ca, legislation.yukon.ca.',
          },
          {
            role: 'user',
            content:
              `The following URL for "${page.law_name}" (${page.jurisdiction}) returned HTTP ${statusCode}:\n` +
              `${page.url}\n\n` +
              'What is the most likely current official URL for this legislation?',
          },
        ],
        max_tokens: 80,
        temperature: 0.1,
      }),
    }, 120_000)
    if (!res.ok) return null
    const data = (await readUpstreamJson(res)) as {
      choices?: { message?: { content?: unknown } }[]
    }
    const rawSuggested = data.choices?.[0]?.message?.content
    const suggested = typeof rawSuggested === 'string' ? rawSuggested.trim() : null
    if (suggested && /^https?:\/\/.+\..+/.test(suggested)) return suggested
    return null
  } catch {
    return null
  }
}

/** Plain-English summary of a detected change, for an HR audience. */
export async function summarizeChange(
  lawName: string,
  jurisdiction: string,
  snippet: string,
  hfToken: string,
): Promise<string> {
  if (!hfToken) return `Change detected on ${lawName}. Review the legislation page directly.`
  try {
    const res = await providerFetch('https://api-inference.huggingface.co/v1/chat/completions', {
      method: 'POST',
      headers: { Authorization: `Bearer ${hfToken}`, 'Content-Type': 'application/json' },
      redirect: 'error',
      body: JSON.stringify({
        model: 'mistralai/Mistral-7B-Instruct-v0.3',
        messages: [
          {
            role: 'system',
            content:
              'You are a Canadian employment law specialist. Summarize detected changes ' +
              'to employment legislation in 2-3 plain-English sentences. Focus on employer ' +
              'and HR obligations: what must employers do differently, and by when.',
          },
          {
            role: 'user',
            content:
              `A change was detected on the ${jurisdiction} "${lawName}" legislation page. ` +
              `Excerpt:\n\n${snippet.slice(0, 1800)}\n\n` +
              'What changed and what does it mean for employers?',
          },
        ],
        max_tokens: 220,
        temperature: 0.2,
      }),
    }, 120_000)
    if (!res.ok) return `Change detected on ${lawName}. Review the legislation page.`
    const data = (await readUpstreamJson(res)) as {
      choices?: { message?: { content?: unknown } }[]
    }
    const content = data.choices?.[0]?.message?.content
    return (
      (typeof content === 'string' ? content.trim() : null) ??
      `Change detected on ${lawName}. Review the legislation page.`
    )
  } catch {
    return `Change detected on ${lawName}. Review the legislation page.`
  }
}

export { ALLOWED_LAW_HOST_SUFFIXES, isAllowedLawHost } from './lawHosts.ts'

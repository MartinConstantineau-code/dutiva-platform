import { readJsonAtMost } from '../_shared/httpBody.ts'
import {
  boardJobsUrl,
  normalizeGreenhouse,
  normalizeLever,
  type BoardConfig,
  type DiscoveredPosting,
} from './handlers.ts'

export const BOARD_FETCH_TIMEOUT_MS = 15000
/* Board payloads are provider-controlled memory input. A large legitimate
   board can carry many HTML job descriptions, so the posting ceiling is
   generous; one application form is small. These are transport ceilings, not
   job-discovery policy. */
export const JOB_BOARD_RESPONSE_LIMIT = 8 * 1024 * 1024
export const GREENHOUSE_FORM_RESPONSE_LIMIT = 256 * 1024

export async function fetchBoardPostings(board: BoardConfig): Promise<DiscoveredPosting[]> {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), BOARD_FETCH_TIMEOUT_MS)
  try {
    const res = await fetch(boardJobsUrl(board), {
      signal: controller.signal,
      redirect: 'error',
      headers: { Accept: 'application/json', 'User-Agent': 'dutiva-candidate-agent/1.0' },
    })
    if (!res.ok) return []
    const read = await readJsonAtMost(res, JOB_BOARD_RESPONSE_LIMIT)
    if (read.kind !== 'ok') return []
    return board.ats === 'greenhouse'
      ? normalizeGreenhouse(read.value, board.slug)
      : normalizeLever(read.value, board.slug)
  } catch {
    return []
  } finally {
    clearTimeout(timer)
  }
}

export async function fetchGreenhouseApplicationForm(boardSlug: string, externalId: string) {
  try {
    const res = await fetch(
      `https://boards-api.greenhouse.io/v1/boards/${boardSlug}/jobs/${externalId}?questions=true`,
      {
        redirect: 'error',
        signal: AbortSignal.timeout(BOARD_FETCH_TIMEOUT_MS),
        headers: { Accept: 'application/json', 'User-Agent': 'dutiva-candidate-agent/1.0' },
      },
    )
    if (!res.ok) return null
    const read = await readJsonAtMost(res, GREENHOUSE_FORM_RESPONSE_LIMIT)
    return read.kind === 'ok' ? read.value : null
  } catch {
    return null
  }
}

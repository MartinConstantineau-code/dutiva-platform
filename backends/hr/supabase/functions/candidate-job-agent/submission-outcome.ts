// Reserved external send. Do not infer failure or permission to retry from
// an HTTP error, redirect rejection, timeout, or lost response. No provider
// response body is retained; it may echo private application content.
export interface SubmissionOutcome {
  status: 'submitted' | 'manual_required' | 'failed' | 'unconfirmed'
  channel: 'greenhouse_api' | 'manual'
  response: null
  error: string | null
}

export async function sendReservedApplication(
  send: () => Promise<Response>,
): Promise<SubmissionOutcome> {
  try {
    const res = await send()
    // The current connector contract treats HTTP 2xx as acceptance, not
    // proof the employer reviewed the application. Ignore the body.
    void res.body?.cancel().catch(() => {})
    if (res.ok) {
      return { status: 'submitted', channel: 'greenhouse_api', response: null, error: null }
    }
    // Greenhouse's ordinary 4xx answers are definitive rejections of this
    // request (validation, authorization, no such posting). Ambiguous
    // throttling/conflict/timeout answers stay unconfirmed; 5xx and lost
    // responses do too, because the request may have reached the server.
    if (res.status >= 400 && res.status < 500 && ![408, 409, 425, 429].includes(res.status)) {
      return { status: 'failed', channel: 'greenhouse_api', response: null, error: `HTTP ${res.status}` }
    }
    return { status: 'unconfirmed', channel: 'greenhouse_api', response: null, error: `HTTP ${res.status}` }
  } catch {
    return { status: 'unconfirmed', channel: 'greenhouse_api', response: null, error: 'submission_outcome_unconfirmed' }
  }
}

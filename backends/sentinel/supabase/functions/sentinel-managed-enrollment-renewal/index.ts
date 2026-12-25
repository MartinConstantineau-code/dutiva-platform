import {
  createManagedEnrollmentRenewalHandler,
  liveManagedEnrollmentRenewalDeps,
} from '../_shared/managedEnrollmentRenewalEndpoint.ts'
import { fail } from '../_shared/http.ts'

let handler: ((req: Request) => Promise<Response>) | null = null

Deno.serve(async (req) => {
  handler ??= createManagedEnrollmentRenewalHandler(liveManagedEnrollmentRenewalDeps())
  try {
    return await handler(req)
  } catch {
    return fail('verifier_unavailable', 503)
  }
})

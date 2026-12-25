import {
  createManagedEnrollmentHandler,
  liveManagedEnrollmentDeps,
} from '../_shared/managedEnrollmentEndpoint.ts'
import { fail } from '../_shared/http.ts'

let handler: ((req: Request) => Promise<Response>) | null = null

Deno.serve(async (req) => {
  handler ??= createManagedEnrollmentHandler(liveManagedEnrollmentDeps())
  try {
    return await handler(req)
  } catch {
    return fail('verifier_unavailable', 503)
  }
})

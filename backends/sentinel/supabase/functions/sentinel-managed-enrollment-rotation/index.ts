import {
  createManagedEnrollmentRotationHandler,
  liveManagedEnrollmentRotationDeps,
} from '../_shared/managedEnrollmentRotationEndpoint.ts'
import { fail } from '../_shared/http.ts'

let handler: ((req: Request) => Promise<Response>) | null = null

Deno.serve(async (req) => {
  handler ??= createManagedEnrollmentRotationHandler(liveManagedEnrollmentRotationDeps())
  try {
    return await handler(req)
  } catch {
    return fail('verifier_unavailable', 503)
  }
})

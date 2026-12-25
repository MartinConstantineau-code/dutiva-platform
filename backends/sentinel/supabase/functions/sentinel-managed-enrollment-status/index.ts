import {
  createManagedEnrollmentStatusHandler,
  liveManagedEnrollmentStatusDeps,
} from '../_shared/managedEnrollmentStatusEndpoint.ts'
import { fail } from '../_shared/http.ts'

let handler: ((req: Request) => Promise<Response>) | null = null

Deno.serve(async (req) => {
  handler ??= createManagedEnrollmentStatusHandler(liveManagedEnrollmentStatusDeps())
  try {
    return await handler(req)
  } catch {
    return fail('verifier_unavailable', 503)
  }
})

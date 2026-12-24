import {
  createManagedExecutionHandler,
  liveManagedExecutionDeps,
} from '../_shared/managedExecutionEndpoint.ts'
import { fail } from '../_shared/http.ts'

let handler: ((req: Request) => Promise<Response>) | null = null

Deno.serve(async (req) => {
  handler ??= createManagedExecutionHandler(liveManagedExecutionDeps())
  try {
    return await handler(req)
  } catch {
    return fail('verifier_unavailable', 503)
  }
})

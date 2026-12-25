import {
  createManagedDispatchHandler,
  liveManagedDispatchDeps,
} from '../_shared/managedDispatchEndpoint.ts'
import { fail } from '../_shared/http.ts'

let handler: ((req: Request) => Promise<Response>) | null = null

Deno.serve(async (req) => {
  handler ??= createManagedDispatchHandler(liveManagedDispatchDeps())
  try {
    return await handler(req)
  } catch {
    return fail('verifier_unavailable', 503)
  }
})

import {
  createManagedCommandHandler,
  liveManagedCommandDeps,
} from '../_shared/managedCommandEndpoint.ts'
import { fail } from '../_shared/http.ts'

let handler: ((req: Request) => Promise<Response>) | null = null

Deno.serve(async (req) => {
  handler ??= createManagedCommandHandler(liveManagedCommandDeps())
  try {
    return await handler(req)
  } catch {
    return fail('verifier_unavailable', 503)
  }
})

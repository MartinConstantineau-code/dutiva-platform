import {
  createManagedAuditExportHandler,
  liveManagedAuditExportDeps,
} from '../_shared/managedAuditExportEndpoint.ts'
import { fail } from '../_shared/http.ts'

let handler: ((req: Request) => Promise<Response>) | null = null

Deno.serve(async (req) => {
  handler ??= createManagedAuditExportHandler(liveManagedAuditExportDeps())
  try {
    return await handler(req)
  } catch {
    return fail('exporter_unavailable', 503)
  }
})

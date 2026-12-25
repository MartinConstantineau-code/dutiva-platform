/* Entrypoint: the implementation is in handler.ts so the erasure-recovery
   contract can be tested without opening a listener. */
import { withCors } from '../_shared/cors.ts'
import { deletePersonalAccountHandler } from './handler.ts'

Deno.serve(async (req) => {
  const res = await deletePersonalAccountHandler(req)
  return withCors(req, res)
})

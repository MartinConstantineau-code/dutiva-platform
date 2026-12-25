/* portal-account entrypoint: the implementation is in handler.ts so its
   erasure-recovery contract can be tested without opening a listener. */
import { portalAccountHandler } from './handler.ts'

Deno.serve((req) => portalAccountHandler(req))

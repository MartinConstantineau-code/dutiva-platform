import { portalEmbedHandler } from './handler.ts'

Deno.serve((req) => portalEmbedHandler(req))

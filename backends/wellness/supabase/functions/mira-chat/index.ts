import { miraChatHandler } from './handler.ts'

Deno.serve((req) => miraChatHandler(req))

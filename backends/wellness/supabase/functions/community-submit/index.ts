import { communitySubmitHandler } from './handler.ts'

Deno.serve((req) => communitySubmitHandler(req))

import { communityReviewHandler } from './handler.ts'

Deno.serve((req) => communityReviewHandler(req))

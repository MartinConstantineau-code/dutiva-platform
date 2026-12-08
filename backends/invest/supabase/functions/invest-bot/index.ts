import { investBotHandler } from "./handler.ts";

Deno.serve((req) => investBotHandler(req));

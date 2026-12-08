import { investAiHandler } from "./handler.ts";

// Deno.serve passes (request, connection info): only the request goes on,
// or the handler would take the connection info as its database client.
Deno.serve((req) => investAiHandler(req));

import { json, serviceClient } from "../_shared/db.ts";
import { sweepHealthHandler } from "./health.ts";

Deno.serve(async (req: Request) => {
  if (req.method !== "GET") return json({ error: "method_not_allowed" }, 405);
  return await sweepHealthHandler(serviceClient());
});

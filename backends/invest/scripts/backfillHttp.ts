/** Response reading for the one-off alert backfill. Kept at the transport
    seam so the memory boundary is directly testable without a project. */
import {
  readJsonResponseAtMost,
  readTextAtMost,
} from "../supabase/functions/_shared/httpBody.ts";

/* A backfill page holds at most 500 short signal rows. This is a local
   runner transport ceiling for a wrong or hostile database endpoint, not
   product capacity policy. */
export const BACKFILL_PAGE_RESPONSE_LIMIT = 8 * 1024 * 1024;
export const BACKFILL_ERROR_BODY_LIMIT = 16 * 1024;

export type BackfillJsonRead =
  | { kind: "ok"; value: unknown }
  | { kind: "too_large" }
  | { kind: "bad_json" };

export async function readBackfillJson(
  res: Response,
): Promise<BackfillJsonRead> {
  return await readJsonResponseAtMost(res, BACKFILL_PAGE_RESPONSE_LIMIT);
}

export async function readBackfillError(res: Response): Promise<string> {
  const text = await readTextAtMost(res, BACKFILL_ERROR_BODY_LIMIT);
  return text === null ? "<response body too large>" : text.slice(0, 300);
}

export const BACKFILL_PAGE_SIZE = 500;
export const BACKFILL_FETCH_TIMEOUT_MS = 30_000;

export type BackfillRowsRead =
  | { kind: "ok"; rows: number }
  | { kind: "error"; detail: string; rows: number };

type FetchLike = (input: string, init?: RequestInit) => Promise<Response>;

/** Walks one stable id-ordered PostgREST selection a page at a time. Rows
    are handed to the caller and dropped before the next page rather than
    accumulated in the runner. Updates made by the caller do not affect the
    selection, ordering or filter. */
export async function forEachPagedBackfillRow(
  args: {
    selectUrl: string;
    headers: Record<string, string>;
    onRow: (row: Record<string, unknown>) => Promise<void>;
    fetcher?: FetchLike;
  },
): Promise<BackfillRowsRead> {
  const fetcher = args.fetcher ?? fetch;
  let rows = 0;
  let lastId = "";
  for (;;) {
    const keyset = rows === 0 ? "" : `&id=gt.${lastId}`;
    const pageUrl =
      `${args.selectUrl}&order=id.asc&limit=${BACKFILL_PAGE_SIZE}${keyset}`;
    const res = await fetcher(pageUrl, {
      headers: args.headers,
      redirect: "error",
      signal: AbortSignal.timeout(BACKFILL_FETCH_TIMEOUT_MS),
    });
    if (!res.ok) {
      return {
        kind: "error",
        detail: `select failed: ${res.status} ${await readBackfillError(res)}`,
        rows,
      };
    }
    const read = await readBackfillJson(res);
    if (read.kind !== "ok") {
      return { kind: "error", detail: `select failed: ${read.kind}`, rows };
    }
    if (!Array.isArray(read.value)) {
      return { kind: "error", detail: "select failed: bad_rows", rows };
    }
    const page = read.value as unknown[];
    for (const row of page) {
      if (
        !row || typeof row !== "object" || Array.isArray(row) ||
        typeof (row as { id?: unknown }).id !== "string" ||
        (row as { id: string }).id.length === 0
      ) {
        return { kind: "error", detail: "select failed: bad_row", rows };
      }
      await args.onRow(row as Record<string, unknown>);
      rows++;
    }
    if (page.length < BACKFILL_PAGE_SIZE) return { kind: "ok", rows };
    lastId = String((page[page.length - 1] as { id: string }).id);
  }
}

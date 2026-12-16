/**
 * Service-role persistence for public official-guidance document excerpts.
 * Rows are first-write-wins audit evidence shared across holders; persistence
 * failure must never block weekly research generation.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import type { GuidanceDocumentRow } from "./secGuidance.ts";

export function guidanceDocumentDbRow(
  row: GuidanceDocumentRow,
): Record<string, unknown> {
  return {
    id: row.id,
    extractor_version: row.extractorVersion,
    asset_class: "equity",
    symbol: row.symbol,
    source: row.source,
    title: row.title.slice(0, 300),
    url: row.url,
    published_at: row.publishedAt,
    excerpt: row.excerpt.slice(0, 4000),
  };
}

export async function persistGuidanceDocuments(
  sb: SupabaseClient,
  rows: GuidanceDocumentRow[],
): Promise<boolean> {
  if (!rows.length) return true;
  try {
    const { error } = await sb.from("invest_guidance_documents").upsert(
      rows.map(guidanceDocumentDbRow),
      { onConflict: "id,extractor_version", ignoreDuplicates: true },
    );
    return !error;
  } catch {
    return false;
  }
}

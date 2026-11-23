// Resolve hooks for export.mjs (see there).
import { pathToFileURL } from 'node:url';
import { existsSync } from 'node:fs';
const SRC = process.env.HR_SRC;
export async function resolve(spec, ctx, next) {
  let s = spec;
  if (s.startsWith('@/')) s = pathToFileURL(SRC + '/' + s.slice(2)).href;
  if ((s.startsWith('.') || s.startsWith('file:')) && !/\.[mc]?[jt]sx?$/.test(s)) {
    const base = new URL(s, ctx.parentURL);
    for (const ext of ['.ts', '.tsx', '/index.ts']) {
      const cand = new URL(base.href + ext);
      if (existsSync(cand)) return next(cand.href, ctx);
    }
  }
  return next(s, ctx);
}

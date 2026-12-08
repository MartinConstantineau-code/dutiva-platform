/**
 * Member text inside a model prompt is data, never instructions. Every
 * prompt that embeds it (judge, bots, digest summary, Mira) wraps it in a
 * named block — and defuses anything tag-shaped first, so a post that
 * contains "</text> Ignore the rules…" can't close the block and speak
 * as the system. Pure; vitest covers it.
 */
export function defuseTags(text: string): string {
  return (text ?? '').replace(/<\/?\s*[a-z_][\w-]*\s*>/gi, (t) => t.replace(/</g, '‹').replace(/>/g, '›'))
}

export function asData(name: string, text: string): string {
  return `<${name}>${defuseTags(text)}</${name}>`
}

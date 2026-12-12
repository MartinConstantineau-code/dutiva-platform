/** Bilingual string pair — every user-facing string ships as { en, fr }. */
export interface Bi {
  en: string;
  fr: string;
}

/** Author a message table. Each entry must carry both locales. */
export function defineMessages<T extends Record<string, Bi>>(messages: T): T {
  return messages;
}

export type Lang = "en" | "fr";

export function pick(bi: Bi, lang: Lang): string {
  return lang === "fr" ? bi.fr : bi.en;
}

/** Count-dependent copy: English singular only at 1, French singular
    below 2 ("0 règle", "1 règle", "2 règles"). Fill {n} after t(). */
export function plural(n: number, one: Bi, other: Bi): Bi {
  return { en: n === 1 ? one.en : other.en, fr: Math.abs(n) < 2 ? one.fr : other.fr };
}

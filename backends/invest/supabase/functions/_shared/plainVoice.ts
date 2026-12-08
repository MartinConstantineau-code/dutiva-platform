/**
 * plainVoice.ts — the dispose side of PLAIN_VOICE (chat.ts): what a line
 * Tally wrote does that the beginner voice forbids. The evals fail a case
 * on it, the corpus gate rejects a sample on it, and chat telemetry counts
 * it. It never rewrites or blocks a reply — the chips are for the gates
 * that protect the holder (figures, advice), not for style.
 */
import { countUnrounded } from "./chat.ts";

/** Words the app retired (EXPERIENCE.md vocabulary) — a reply that uses
    one is speaking the database, not the screen. */
const RETIRED_EN =
  /\b(thesis|theses|drifting|unscanned|broken|strateg(?:y|ies)|unrealized|p&l|cost basis|your book)\b/gi;
/* Letter lookarounds, not \b: \b is ASCII-only and never fires beside "é". */
const RETIRED_FR =
  /(?<!\p{L})(thèses?|non analysée?s?|stratégies?|non réalisée?s?|votre livre)(?!\p{L})/giu;

/** Money written to the cent — prose rounds to whole dollars (D2). */
const MONEY_CENTS = /(?:CA\$|US\$|\$)\s?\d[\d,]*\.\d{2}\b|\b\d[\d\s]*,\d{2}\s?\$/;

/** Sentence limits with a little slack over the prompt's (15 words, 4 sentences). */
export const VOICE_MAX_WORDS = 20;
export const VOICE_MAX_SENTENCES = 6;

/**
 * Voice problems in one language's text, as stable kinds:
 * long_sentence, too_many_sentences, retired_word:<word>, unrounded,
 * money_cents. Empty when the line reads the way the app does.
 */
export function voiceIssues(text: string, maxSentences = VOICE_MAX_SENTENCES): string[] {
  const issues = new Set<string>();
  const sentences = text
    .replace(/\s+/g, " ")
    .split(/(?<=[.!?])\s+(?=[A-ZÀ-Ý"«(])/)
    .map((x) => x.trim())
    .filter((x) => x.split(" ").length >= 2);
  if (sentences.length > maxSentences) issues.add("too_many_sentences");
  if (sentences.some((x) => x.split(" ").length > VOICE_MAX_WORDS)) issues.add("long_sentence");
  for (const re of [RETIRED_EN, RETIRED_FR]) {
    for (const m of text.matchAll(re)) issues.add(`retired_word:${m[1].toLowerCase()}`);
  }
  if (countUnrounded(text) > 0) issues.add("unrounded");
  if (MONEY_CENTS.test(text)) issues.add("money_cents");
  return [...issues];
}

/** Both languages, each issue tagged with its language ("fr:long_sentence"). */
export function replyVoiceIssues(
  reply: { en: string; fr: string },
  maxSentences = VOICE_MAX_SENTENCES,
): string[] {
  return [
    ...voiceIssues(reply.en, maxSentences).map((x) => `en:${x}`),
    ...voiceIssues(reply.fr, maxSentences).map((x) => `fr:${x}`),
  ];
}

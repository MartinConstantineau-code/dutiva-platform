/**
 * depth.ts — depth mode (EXPERIENCE.md D36). A holder who asks Tally to
 * analyze, review, explain or compare gets a structured answer instead of
 * the four-sentence default; quick questions keep the short voice. Pure —
 * no imports, so chat.ts, limits and the evals can share it.
 */

/* Letter lookarounds, not \b: \b is ASCII-only and never fires beside "é". */
const DEPTH_EN =
  /(?<!\p{L})(analy[sz]e|analysis|critically|critique|review|assess|evaluate|explain|compare|break ?down|deep[- ]dive|in detail|thorough(?:ly)?|strengths|weaknesses|pros and cons|how is my portfolio doing)(?!\p{L})/iu;
const DEPTH_FR =
  /(?<!\p{L})(analys\p{L}*|critiqu\p{L}*|passe[rz]? en revue|évalu\p{L}*|expliqu\p{L}*|compar\p{L}*|en détail|bilan|forces|faiblesses|approfondi\p{L}*|comment va mon portefeuille)(?!\p{L})/iu;

/** True when the holder's message asks for an analysis, not a quick fact. */
export function isDepthAsk(text: string): boolean {
  return DEPTH_EN.test(text) || DEPTH_FR.test(text);
}

/** Sentences a depth reply may run to — the voice check's ceiling. */
export const DEPTH_MAX_SENTENCES = 16;

/**
 * Rides after the system prompt on a depth turn. It lifts the sentence
 * count only — plain words, short sentences, cited figures and the
 * advice register all still hold.
 */
export const DEPTH_VOICE = `DEPTH — the holder asked for an analysis, so the
4-sentence limit lifts for this reply. Write 8 to 12 short sentences, each
still under 15 words, in short paragraphs separated by a blank line ("\\n\\n"
inside the JSON string). Cover, in this order: (1) the overall picture,
read against CONTEXT.holder; (2) what is working, with figures; (3) what is
at risk — off-track check-ups, deal-breakers hit, the largest losses;
(4) concentration — the largest holdings' share of the portfolio; (5) how
goals stand against their target; (6) what to look at next, as things to
review, never a directive to buy or sell. Skip a part the context holds
nothing for — never invent a figure to fill it. Every figure comes from the
context. Both languages carry the same content. An analysis is still an
answer, not an artifact: no draft actions unless the holder asked for one.`;

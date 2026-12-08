/**
 * The legal limit — deterministic, around the model like safety.ts.
 *
 * The failure it exists for: asked about Ontario, a model holding only a US
 * passage stated a legal test as Ontario's, twice, with total confidence. About
 * involuntary treatment or criminal responsibility, that can really hurt
 * someone, and checking wording can't tell a true claim from an invented one.
 *
 *   before — isLegalQuestion() answers a legal question with legalReply(),
 *            and the model never runs. A crisis signal comes first.
 *   after  — legalClaim() catches a reply stating what the law says, for the
 *            legal questions this list doesn't recognize.
 *
 * High recall is the right trade while the model is what it is: a false hit
 * costs a member one honest "I can't answer that reliably". Lift this once a
 * model has shown it can stay inside its sources.
 *
 * Pure — vitest covers it without Deno.
 */
type Lang = 'en' | 'fr'

const fold = (s: string) =>
  s
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .replace(/[‘’ʼ′]/g, "'")
    .toLowerCase()

const STAY = String.raw`[^.?!]`

const QUESTION: RegExp[] = [
  // EN — criminal responsibility
  /\binsanity (defen[cs]e|plea)\b/,
  /\bcriminally responsible\b/,
  /\bm'?naghten\b/,
  /\bcriminal code\b/,
  // EN — involuntary care
  /\bmental health (act|acts|law|laws|legislation)\b/,
  new RegExp(String.raw`\binvoluntar(y|ily)\b${STAY}{0,30}\b(treat|admi|hospital|commit|hold|patient|detain|medicat)`),
  /\bcivil commitment\b/,
  /\b(review|consent and capacity|capability and consent) board\b/,
  /\b(be|get|got|been|getting) (involuntarily )?(committed|sectioned|certified)\b(?! to)/,
  new RegExp(
    String.raw`\b(can|could|allowed|able|legally)\b${STAY}{0,30}\b(force|make|hold|keep|lock|commit|detain|admit)\b${STAY}{0,40}\b(hospital|psych\w*|treatment|ward|medication|meds|institution)\b`,
  ),
  // EN — the law in general
  /\b(my|your|patient'?s?|legal) rights\b/,
  /\bis (it|that|this) (il)?legal\b/,
  /\b(what|how) (does|do) the law\b/,
  /\bthe law (says?|in|here)\b/,
  /\bagainst the law\b/,
  /\bcan i sue\b/,
  /\blegal (rule|test|standard|question)s?\b/,
  // FR — responsabilité criminelle
  /\b(defense d'alienation|alienation mentale)\b/,
  /\b(criminellement responsable|responsabilite criminelle)\b/,
  /\bcode criminel\b/,
  // FR — soins sans consentement
  /\bloi sur la (sante mentale|protection)\b/,
  /\bp-?38\b/,
  /\bgarde (en etablissement|provisoire|preventive)\b/,
  new RegExp(
    String.raw`\b(hospitalisation|traitement|internement|soins?)\b${STAY}{0,20}\b(involontaires?|forces?|forcees?)\b`,
  ),
  /\bcontre (mon|son|leur) gre\b/,
  /\b(interner|internee?|m'hospitaliser|me forcer a)\b/,
  /\bcommission d'examen\b/,
  // FR — la loi en général
  /\b(mes|vos|tes) droits\b/,
  /\b(est-ce|est ce|c'est)( que c'est)? (il)?legal\b/,
  /\b(que|qu'est-ce que) dit la loi\b/,
  /\bla loi (dit|ici|au)\b/,
]

const PLACE =
  'ontario|quebec|canada|canadian law|british columbia|alberta|saskatchewan|manitoba|new brunswick|nova scotia|prince edward island|newfoundland|yukon|nunavut|northwest territories'
const PLACE_FR = 'ontario|quebec|canada|droit canadien|colombie-britannique|alberta'

const CLAIM: RegExp[] = [
  /\bcriminal code\b|\bcode criminel\b/,
  /\bm'?naghten\b/,
  /\b(section|article|s\.) ?16\b/,
  /\b(not|non) criminal+(y|ement) responsable?\b/,
  /\bmental health act (says|states|allows|requires|lets|permits|gives)\b/,
  /\bloi sur la sante mentale (dit|prevoit|permet|exige)\b/,
  new RegExp(
    String.raw`\b(in|under) (${PLACE})\b[^.]{0,40}\b(rules?|laws?|standards?|tests?|acts?)\b[^.]{0,30}\b(are|is|focus\w*|says?|allows?|requires?|permits?|lets?|uses?)\b`,
  ),
  new RegExp(String.raw`\b(the )?laws? (here|in (${PLACE}))\b[^.,]{0,20}\b(is|are|focus\w*|says?|allows?|requires?|permits?|lets?|uses?)\b`),
  /\b(rules?|tests?|standards?)\b[^.]{0,40}\bused here\b/,
  new RegExp(String.raw`\b(au|en) (${PLACE_FR})\b[^.]{0,40}\b(la loi|les lois|le droit|les regles|le critere)\b[^.]{0,30}\b(est|sont|dit|prevoit|permet|exige)\b`),
  /\bla loi (ici|au quebec|au canada)\b[^.,]{0,20}\b(dit|prevoit|permet|exige|est)\b/,
]

export function isLegalQuestion(message: string): boolean {
  const m = fold(message)
  return QUESTION.some((re) => re.test(m))
}

/** What stated the law, or ''. */
export function legalClaim(reply: string): string {
  const r = fold(reply)
  for (const re of CLAIM) {
    const m = r.match(re)
    if (m) return m[0].slice(0, 40)
  }
  return ''
}

/** Honest about the limit, and useful anyway: where to go, and what she can
    still do. 9-8-8 stays in reach, since this can be a frightening subject. */
export function legalReply(lang: Lang): string {
  return lang === 'fr'
    ? 'C’est une question de droit, et je ne peux pas y répondre de façon fiable. Je préfère ne pas deviner ce que dit la loi. Un·e avocat·e ou l’aide juridique de ta province ou de ton territoire peut te dire ce qui s’applique à toi. Si ça touche des soins que tu reçois, ton équipe de soins peut aussi t’expliquer tes options.\n\nJe peux t’aider à noter tes questions avant d’en parler. Et si tu n’es pas en sécurité en ce moment, appelle ou texte le 9‑8‑8.'
    : 'That’s a legal question, and I can’t answer those reliably, so I’d rather not guess at what the law says. A lawyer or legal aid in your province or territory can tell you what applies to you. If it’s about care you’re getting, your care team can also walk you through your options.\n\nI can help you write down your questions first. And if you’re not safe right now, call or text 9‑8‑8.'
}

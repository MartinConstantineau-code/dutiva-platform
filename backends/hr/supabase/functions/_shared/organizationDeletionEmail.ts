/**
 * The emails an organization's deletion sends to its owners and admins
 * (RET-REQ-022; migration 0249, 0250): when an owner asks, when an owner
 * keeps it, and once it is deleted for good. Plain text, in the
 * organization's language.
 */

export type DeletionEvent = 'requested' | 'kept' | 'purged'
export type Lang = 'en' | 'fr'

const pick = (lang: Lang, en: string, fr: string) => (lang === 'fr' ? fr : en)

/** `EN`/`FR` as organizations.default_language holds it. */
export function deletionLanguage(defaultLanguage: unknown): Lang {
  return String(defaultLanguage ?? '').toLowerCase().startsWith('fr') ? 'fr' : 'en'
}

const EN_MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
const FR_MONTHS = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre']

/** The purge day, as a date in Eastern time (Dutiva's), never a time. */
export function deletionDay(at: string, lang: Lang): string {
  const t = new Date(at)
  if (Number.isNaN(t.getTime())) return at
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Toronto',
    year: 'numeric',
    month: 'numeric',
    day: 'numeric',
  }).formatToParts(t)
  const n = (type: string) => Number(parts.find((p) => p.type === type)?.value)
  const [y, m, d] = [n('year'), n('month'), n('day')]
  return lang === 'fr' ? `${d} ${FR_MONTHS[m - 1]} ${y}` : `${EN_MONTHS[m - 1]} ${d}, ${y}`
}

export function renderDeletionEmail(ctx: {
  language: Lang
  event: DeletionEvent
  organizationName: string
  purgeAfter?: string | null
}): { subject: string; text: string } {
  const lang = ctx.language
  const org = ctx.organizationName
  const sign = pick(lang, '— Dutiva HR', '— Dutiva RH')
  const hello = pick(lang, 'Hello,', 'Bonjour,')

  if (ctx.event === 'requested') {
    const day = ctx.purgeAfter ? deletionDay(ctx.purgeAfter, lang) : ''
    return {
      subject: pick(lang, `${org} is closed and will be deleted`, `${org} est fermée et sera supprimée`),
      text: [
        hello,
        pick(
          lang,
          `An owner asked to delete ${org} in Dutiva HR. It is closed to every member as of now.`,
          `Un propriétaire a demandé la suppression de ${org} dans Dutiva RH. Elle est fermée à tous les membres dès maintenant.`,
        ),
        pick(
          lang,
          `Its records and files will be deleted for good on ${day}. Until then, an owner can keep it: sign in to Dutiva HR and choose Keep the organization.`,
          `Ses dossiers et ses fichiers seront supprimés pour de bon le ${day}. D’ici là, un propriétaire peut la conserver : connectez-vous à Dutiva RH et choisissez Conserver l’organisation.`,
        ),
        pick(
          lang,
          'Payment records stay with the payment processor, as the law requires. Each person’s own sign-in stays theirs.',
          'Les relevés de paiement restent chez le service de paiement, comme la loi l’exige. La connexion de chaque personne lui reste.',
        ),
        pick(
          lang,
          'If you did not expect this, an owner can keep the organization before that date.',
          'Si vous ne vous y attendiez pas, un propriétaire peut conserver l’organisation avant cette date.',
        ),
        sign,
      ].join('\n\n'),
    }
  }

  if (ctx.event === 'kept') {
    return {
      subject: pick(lang, `${org} is open again`, `${org} est de nouveau ouverte`),
      text: [
        hello,
        pick(
          lang,
          `An owner kept ${org} in Dutiva HR. It is no longer going to be deleted, and it is open again to its members.`,
          `Un propriétaire a conservé ${org} dans Dutiva RH. Elle ne sera plus supprimée et elle est de nouveau ouverte à ses membres.`,
        ),
        sign,
      ].join('\n\n'),
    }
  }

  return {
    subject: pick(lang, `${org} has been deleted`, `${org} a été supprimée`),
    text: [
      hello,
      pick(
        lang,
        `${org} and its records and files have been deleted from Dutiva HR, as an owner asked 30 days ago. This cannot be undone.`,
        `${org}, ses dossiers et ses fichiers ont été supprimés de Dutiva RH, comme un propriétaire l’a demandé il y a 30 jours. Cette suppression est définitive.`,
      ),
      pick(
        lang,
        'Payment records stay with the payment processor, as the law requires. Your own sign-in stays yours.',
        'Les relevés de paiement restent chez le service de paiement, comme la loi l’exige. Votre connexion vous reste.',
      ),
      sign,
    ].join('\n\n'),
  }
}

/** Sends one email to each address; the addresses that failed. */
export async function sendDeletionEmails(
  send: (to: string, subject: string, text: string) => Promise<unknown>,
  emails: unknown[],
  email: { subject: string; text: string },
): Promise<string[]> {
  const failed: string[] = []
  const seen = new Set<string>()
  for (const raw of emails) {
    if (typeof raw !== 'string' || !raw.includes('@')) continue
    const to = raw.trim().toLowerCase()
    if (seen.has(to)) continue
    seen.add(to)
    try {
      await send(to, email.subject, email.text)
    } catch {
      failed.push(to)
    }
  }
  return failed
}

/**
 * SSRF guard: a model-suggested replacement URL must be HTTPS on a known
 * government/legislation host before we fetch it server-side or store it as the
 * new monitoring target.
 */
export const ALLOWED_LAW_HOST_SUFFIXES = [
  'justice.gc.ca',
  'canlii.org',
  'canada.ca',
  /* The federal consolidated XML is republished to GitHub by Justice Canada —
     the registry's primary URL for the two federal Acts. */
  'raw.githubusercontent.com',
  'ontario.ca',
  'donneesquebec.ca',
  'bclaws.gov.bc.ca',
  'bclaws.ca',
  'qp.alberta.ca',
  'kings-printer.alberta.ca',
  'legisquebec.gouv.qc.ca',
  'gov.mb.ca',
  'manitoba.ca',
  'qp.gov.sk.ca',
  'publications.saskatchewan.ca',
  'nslegislature.ca',
  'novascotia.ca',
  'laws.gnb.ca',
  'gnb.ca',
  'princeedwardisland.ca',
  'assembly.nl.ca',
  'justice.gov.nt.ca',
  'ntassembly.ca',
  'gov.nu.ca',
  'nunavutlegislation.ca',
  'gov.yk.ca',
  'yukon.ca',
]

export function isAllowedLawHost(candidate: string): boolean {
  try {
    const url = new URL(candidate)
    if (url.protocol !== 'https:' || url.username !== '' || url.password !== '') return false
    if (url.port !== '' && url.port !== '443') return false
    const host = url.hostname.toLowerCase()
    return ALLOWED_LAW_HOST_SUFFIXES.some((s) => host === s || host.endsWith(`.${s}`))
  } catch {
    return false
  }
}

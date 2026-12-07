// import_hr: carries HR's public pages (the dutiva.ca React site in the HR
// repo) into this site as JSON, once, so the Dart generator can render them
// without anyone retyping hundreds of strings (ADR-0025, ADR-0027).
//
//   node tool/import_hr/import_hr.mjs ../../dutiva-hr     (run from site/)
//
// It loads the HR repo's own TypeScript modules (its page registry, message
// catalogue, articles, policies, help, changelog, comparisons, plans and
// templates) through the HR repo's own `jiti` (node_modules), mirrors what
// each React page renders, and writes content/hr/*.json. Nothing is
// rewritten except the few lines in FIXES below, where a newer accepted ADR
// wins over the old copy, the links that ADR-0027 moved (HR's app is at
// https://hr.dutiva.ca/app), and the assistant's name, Ellis (ELLIS, every
// page). The JSON is committed; the HR repo is only read.
//
// Strings are resolved per language: the policy documents' English and French
// editions are not parallel, so every page carries `body.en` and `body.fr`.

import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const HR = path.resolve(process.argv[2] ?? '../../dutiva-hr')
const OUT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../content/hr')
const LANGS = ['en', 'fr']

const { createJiti } = await import(
  pathToFileURL(path.join(HR, 'node_modules/jiti/lib/jiti.mjs')).href
)
const jiti = createJiti(path.join(HR, 'src/index.ts'), {
  alias: { '@': path.join(HR, 'src') },
  interopDefault: true,
})
const load = (rel) => jiti.import(path.join(HR, 'src', rel))

const routes = await load('seo/routes.ts')
const publicPages = await load('seo/publicPages.ts')
const dates = await load('seo/dates.ts')
const site = await load('seo/site.ts')
const { messages } = await load('i18n/messages/index.ts')
const articles = await load('features/marketing/articles/index.ts')
const articleContent = await load('features/marketing/articles/content.ts')
const { LEGAL_HUB_GROUPS } = await load('features/marketing/legal/legalHubData.ts')
const help = await load('features/support/help/helpCenterData.ts')
const helpContent = await load('features/support/help/helpContent.ts')
const { CHANGELOG_ENTRIES } = await load('features/marketing/changelog/changelogEntries.ts')
const comparison = await load('features/marketing/comparison/comparisonPages.ts')
const plans = await load('config/plans.ts')
const { PLAN_COMPARISON } = await load('config/planComparison.ts')
const { templateCategories } = await load('features/documents/data/meta.ts')
const { allTemplates } = await load('features/documents/catalogue.ts')

// ------------------------------------------------------------- the fixes --

/** Where a newer accepted ADR wins over HR's old copy (ADR-0025, decision 4).
    Each must match at least once, so a fix never rots silently. */
const FIXES = [
  // ADR-0020 decision 6 and the founder's self-serve direction: an employer
  // signs in and creates the organization's workspace; HR is not invite-only.
  {
    find: 'Dutiva is currently invite-only. ',
    replace: '',
    why: 'ADR-0020 decision 6 (self-serve sign-up)',
  },
  {
    find: 'Dutiva est actuellement accessible sur invitation seulement. ',
    replace: '',
    why: 'ADR-0020 decision 6 (self-serve sign-up)',
  },
  // ADR-0033: HR's Free plan is open to everyone with no time limit, yearly
  // billing is live, and Scale and Partner exist. The pricing page itself is
  // built in lib/pages/pricing.dart; these are the answers elsewhere.
  {
    find: "See plans — start today, or join the waitlist.",
    replace: "See plans — start free today, or pick a paid plan.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Voir les forfaits — commencez aujourd’hui, ou joignez-vous à la liste d’attente.",
    replace: "Voir les forfaits — commencez gratuitement aujourd’hui, ou choisissez un forfait payant.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "A paid plan skips the waitlist and includes founder-led support.",
    replace: "Free is open to everyone. A paid plan adds room and founder-led support.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Un forfait payant saute la liste d’attente et comprend un soutien mené par le fondateur.",
    replace: "Le forfait gratuit est ouvert à tous. Un forfait payant ajoute de l’espace et un soutien mené par le fondateur.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Free is a waitlist. ",
    replace: "Free is open to everyone, with no time limit. ",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Le gratuit est une liste d’attente. ",
    replace: "Le forfait gratuit est ouvert à tous, sans limite de durée. ",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "monthly billing is available now and annual billing is coming soon.",
    replace: "billed monthly, or yearly at ten times the monthly price (two months free). Scale, for up to 250 employees, is on the pricing page.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "facturation mensuelle disponible maintenant et facturation annuelle à venir.",
    replace: "facturation mensuelle, ou annuelle à dix fois le prix mensuel (deux mois gratuits). Le forfait Scale, jusqu’à 250 employés, figure sur la page des tarifs.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "A paid plan is the open path in — pick one on the pricing page and check out. If you’d rather not pay yet, a waitlist of 5 free seats is available; once those are taken, new signups stay on the list and we email them as seats open.",
    replace: "There’s no trial to run out: the Free plan is open to everyone and has no time limit. Pick a paid plan on the pricing page when you need more users, employees or Advisor replies.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Un forfait payant est la voie d’accès ouverte — choisissez-en un sur la page des tarifs et payez. Si vous préférez ne pas payer pour l’instant, une liste d’attente de 5 places gratuites est disponible; une fois ces places prises, les nouvelles inscriptions restent sur la liste et nous leur écrivons dès qu’une place se libère.",
    replace: "Il n’y a pas d’essai qui expire : le forfait gratuit est ouvert à tous, sans limite de durée. Choisissez un forfait payant sur la page des tarifs quand il vous faut plus d’utilisateurs, d’employés ou de réponses du Conseiller.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "HR consultants managing multiple clients should contact us about consultant pricing and multi-account options.",
    replace: "HR consultants managing several clients can use the Partner plan: up to 10 client organizations on one invoice.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Les conseillers RH qui gèrent plusieurs clients devraient nous contacter pour les tarifs conseillers et les options multi-comptes.",
    replace: "Les conseillers RH qui gèrent plusieurs clients peuvent utiliser le forfait Partner : jusqu’à 10 organisations clientes sur une seule facture.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Paid plans skip the waitlist; free seats are a waitlist of 5. ",
    replace: "",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Les forfaits payants sautent la liste d’attente; les places gratuites sont une liste d’attente de 5. ",
    replace: "",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Pick a plan at dutiva.ca/pricing to start today — paying skips the waitlist and includes founder-led support. If you’d rather not pay yet, leave your email on the waitlist of 5 free seats and we’ll write when one opens. The full product is open to every admitted account.",
    replace: "Sign up at hr.dutiva.ca/app and start on the Free plan, with no time limit, or pick a paid plan at dutiva.ca/pricing for more room and founder-led support.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Choisissez un forfait sur dutiva.ca/tarifs pour commencer aujourd’hui — payer saute la liste d’attente et comprend un soutien mené par le fondateur. Si vous préférez ne pas payer pour l’instant, laissez votre courriel sur la liste d’attente de 5 places gratuites et nous vous écrirons dès qu’une place se libère. Le produit complet est ouvert à chaque compte admis.",
    replace: "Inscrivez-vous sur hr.dutiva.ca/app et commencez avec le forfait gratuit, sans limite de durée, ou choisissez un forfait payant sur dutiva.ca/tarifs pour plus d’espace et un soutien mené par le fondateur.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Free waitlist, Starter",
    replace: "Free, Starter",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "liste d’attente gratuite, Starter",
    replace: "forfait gratuit, Starter",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "A waitlist is available if you’d rather not pay yet.",
    replace: "Or start on the Free plan.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  {
    find: "Une liste d’attente est disponible si vous préférez ne pas payer pour l’instant.",
    replace: "Ou commencez avec le forfait gratuit.",
    why: 'ADR-0033 (HR: open Free, yearly billing, Scale and Partner)',
  },
  // The founder, 2026-11-29: every app is in development, and the words
  // say what is so without a date or a promise.
  {
    find: "Alberta and British Columbia are coming soon.",
    replace: "Alberta and British Columbia are not covered yet.",
    why: "The founder, 2026-11-29: every app is in development, and the words stay true either way",
  },
  {
    find: "L’Alberta et la Colombie-Britannique suivront bientôt.",
    replace: "L’Alberta et la Colombie-Britannique ne sont pas encore couvertes.",
    why: "The founder, 2026-11-29: every app is in development, and the words stay true either way",
  },
  {
    find: "Pick a paid plan on the pricing page when you need more users, employees or Advisor replies.",
    replace: "Paid plans with more users, employees and Advisor replies are on the pricing page.",
    why: "The founder, 2026-11-29: every app is in development, and the words stay true either way",
  },
  {
    find: "Choisissez un forfait payant sur la page des tarifs quand il vous faut plus d’utilisateurs, d’employés ou de réponses du Conseiller.",
    replace: "Les forfaits payants, avec plus d’utilisateurs, d’employés et de réponses du Conseiller, sont présentés sur la page des tarifs.",
    why: "The founder, 2026-11-29: every app is in development, and the words stay true either way",
  },
  {
    find: "start on the Free plan, with no time limit, or pick a paid plan at dutiva.ca/pricing for more room and founder-led support.",
    replace: "start on the Free plan, with no time limit. Paid plans with more room and founder-led support are at dutiva.ca/pricing.",
    why: "The founder, 2026-11-29: every app is in development, and the words stay true either way",
  },
  {
    find: "commencez avec le forfait gratuit, sans limite de durée, ou choisissez un forfait payant sur dutiva.ca/tarifs pour plus d’espace et un soutien mené par le fondateur.",
    replace: "commencez avec le forfait gratuit, sans limite de durée. Les forfaits payants, avec plus d’espace et un soutien mené par le fondateur, sont présentés sur dutiva.ca/tarifs.",
    why: "The founder, 2026-11-29: every app is in development, and the words stay true either way",
  },
  // The founder, 2026-11-29: the site speaks as the company, with no
  // personal presence (About, guides' bylines, the changelog, the FAQ).
  {
    find: " Martin Constantineau is Founder and CEO and the sole director of record.",
    replace: "",
    why: "The founder, 2026-11-29: the company's voice, with no personal presence (the 2026-11-30 audit)",
  },
  {
    find: " Martin Constantineau est fondateur et chef de la direction et l’unique administrateur inscrit.",
    replace: "",
    why: "The founder, 2026-11-29: the company's voice, with no personal presence (the 2026-11-30 audit)",
  },
  {
    find: "founder-led support",
    replace: "support straight from the people who build Dutiva",
    why: "The founder, 2026-11-29: the company's voice, with no personal presence (the 2026-11-30 audit)",
  },
  {
    find: "soutien mené par le fondateur",
    replace: "soutien offert directement par les personnes qui conçoivent Dutiva",
    why: "The founder, 2026-11-29: the company's voice, with no personal presence (the 2026-11-30 audit)",
  },
  {
    find: "Updates from Martin Constantineau, Founder & CEO",
    replace: "Updates from Dutiva",
    why: "The founder, 2026-11-29: the company's voice, with no personal presence (the 2026-11-30 audit)",
  },
  {
    find: "Mises à jour de Martin Constantineau, fondateur et chef de la direction",
    replace: "Mises à jour de Dutiva",
    why: "The founder, 2026-11-29: the company's voice, with no personal presence (the 2026-11-30 audit)",
  },
  {
    find: "Written by Martin Constantineau, Founder & CEO",
    replace: "Written by Dutiva",
    why: "The founder, 2026-11-29: the company's voice, with no personal presence (the 2026-11-30 audit)",
  },
  {
    find: "Rédigé par Martin Constantineau, fondateur et chef de la direction",
    replace: "Rédigé par Dutiva",
    why: "The founder, 2026-11-29: the company's voice, with no personal presence (the 2026-11-30 audit)",
  },
]
const fixHits = new Map(FIXES.map((f) => [f.find, 0]))

function fix(s) {
  let out = s
  for (const f of FIXES) {
    if (out.includes(f.find)) {
      out = out.split(f.find).join(f.replace)
      fixHits.set(f.find, fixHits.get(f.find) + 1)
    }
  }
  return money(out)
}

/* Money is never a bare `$` on this site (formatMoney). Every amount in HR's
   copy becomes a `{money:CUR:amount}` token, which lib/hr.dart renders with
   formatMoney. HR's own prices are CAD; SixFifty, a US vendor, quotes its
   own prices in US dollars. */
function money(s) {
  const usd = /sixfifty/i.test(s)
  const cur = (amount) => (usd && (amount === '75' || amount === '5000') ? 'USD' : 'CAD')
  const tok = (raw) => {
    const amount = raw.replace(/[,\s  ]/g, (c) => (c === ',' && /,\d\d$/.test(raw) ? '.' : ''))
    return `{money:${cur(amount)}:${amount}}`
  }
  return (
    s
      // English: CAD $100, $5 CAD, $5,000, $0.12
      .replace(/CAD \$(\d[\d,]*(?:\.\d+)?)/g, (_, a) => tok(a))
      .replace(/\$(\d[\d,]*(?:\.\d+)?)(?: CAD)?/g, (_, a) => tok(a))
      // French: 100 $ CA, 5 $ CAD, 5 000 $, 0.12 $
      .replace(/(\d{1,3}(?:[\s  ]\d{3})*(?:[.,]\d+)?) \$(?: CAD| CA)?/g, (_, a) => tok(a))
  )
}

// --------------------------------------------------------------- helpers --

const HR_APP = 'https://hr.dutiva.ca/app'

function msg(key) {
  const m = messages[key]
  if (!m) throw new Error(`no message ${key}`)
  return m
}
const t = (key, lang) => fix(msg(key)[lang])
const x = (bi, lang) => fix(bi[lang])
const route = (id) => routes.seoRoute(id)
const p = (id, lang) => route(id).path[lang]
const home = (lang) => (lang === 'fr' ? '/fr' : '/')

/** A link target, with the addresses ADR-0027 moved. */
function href(to) {
  if (to === '/app' || to.startsWith('/app/')) return HR_APP
  if (to === '/#start' || to === '/fr#start') return HR_APP
  return to
}

const monthYear = (iso, lang) => dates.formatArticleMonthYear(iso, lang)

function groupBlocks(blocks, text) {
  const groups = []
  for (const b of blocks) {
    const last = groups.at(-1)
    if (b.type === 'li') {
      if (last?.t === 'list') last.items.push(text(b.text))
      else groups.push({ t: 'list', items: [text(b.text)] })
    } else {
      groups.push({ t: 'p', text: text(b.text) })
    }
  }
  return groups
}

const hero = (lang, eyebrow, title, intro) => ({
  t: 'hero',
  eyebrow: t(eyebrow, lang),
  title: t(title, lang),
  intro: t(intro, lang),
})
const cta = (lang, title, body, action, to) => ({
  t: 'cta',
  title: t(title, lang),
  body: t(body, lang),
  action: t(action, lang),
  href: href(to),
})
const aside = (lang, title, body, action, to) => ({
  t: 'aside',
  title: t(title, lang),
  body: t(body, lang),
  action: t(action, lang),
  href: href(to),
})
const section = (title, blocks, extra = {}) => ({ t: 'section', title, blocks, ...extra })

/** A page from the registry: its paths, title and description as HR's
    <Seo> sets them. */
function registryPage(id, section, bodyFor) {
  const r = route(id)
  return {
    id,
    section,
    path: r.path,
    title: { en: fix(r.title.en), fr: fix(r.title.fr) },
    description: { en: fix(r.description.en), fr: fix(r.description.fr) },
    body: { en: bodyFor('en'), fr: bodyFor('fr') },
  }
}

const titled = new Map(publicPages.allPublicPages().map((pg) => [pg.key, pg]))
function keyedPage(key, section, bodyFor) {
  const pg = titled.get(key)
  if (!pg) throw new Error(`no public page ${key}`)
  return {
    id: key,
    section,
    path: pg.path,
    title: { en: fix(pg.title.en), fr: fix(pg.title.fr) },
    description: { en: fix(pg.description.en), fr: fix(pg.description.fr) },
    body: { en: bodyFor('en'), fr: bodyFor('fr') },
  }
}

const crumbs = (items) => ({ t: 'crumbs', items })
const readMin = (n) => ({ en: `${n} min read`, fr: `${n} min de lecture` })

// ----------------------------------------------------------------- about --

const ORG = site.ORG
const FOUNDER = site.FOUNDER

const about = registryPage('about', 'company', (lang) => [
  hero(lang, 'about_eyebrow', 'about_h1', 'about_intro'),
  section(t('about_s1', lang), [{ t: 'quote', text: t('about_mission', lang) }]),
  section(t('about_s2', lang), [
    { t: 'p', text: t('about_why_p1', lang) },
    { t: 'p', text: t('about_why_p2', lang), strong: true },
    { t: 'p', text: t('about_why_p3', lang) },
    { t: 'p', text: t('about_why_p4', lang) },
    {
      t: 'signature',
      name: `— ${FOUNDER.name}`,
      role: `${FOUNDER.jobTitle[lang]}, ${ORG.legalName}`,
      place: t('about_why_foot', lang),
      photo: 'people/martin-constantineau.jpg',
      photoAlt: t('about_founder_alt', lang),
      link: { label: t('about_founder_linkedin', lang), href: FOUNDER.linkedinUrl },
    },
  ]),
  section(t('about_s3', lang), [
    {
      t: 'cards',
      items: [1, 2, 3, 4].map((i) => ({
        title: t(`about_v${i}t`, lang),
        body: t(`about_v${i}p`, lang),
      })),
    },
  ]),
  section(t('about_s_facts', lang), [
    {
      t: 'facts',
      items: [
        ['about_fact_legal', ORG.legalName],
        ['about_fact_number', ORG.corporationNumber],
        ['about_fact_incorporated', t('about_fact_incorporated_v', lang)],
        ['about_fact_status', t('about_fact_status_v', lang)],
        ['about_fact_founder', FOUNDER.name],
        ['about_fact_city', t('about_fact_city_v', lang)],
        ['about_fact_office', t('about_fact_office_v', lang)],
        ['about_fact_support', ORG.supportEmail],
      ].map(([label, value]) => ({
        label: t(label, lang),
        value,
        ...(label === 'about_fact_support' ? { href: `mailto:${value}` } : {}),
      })),
    },
    { t: 'p', text: t('about_facts_note', lang), small: true },
  ]),
  section(t('about_s4', lang), [
    { t: 'p', text: t('about_built', lang) },
    { t: 'chips', items: [t('about_pill_bilingual', lang)] },
    {
      t: 'links',
      items: [
        [ORG.linkedinUrl, 'about_company_linkedin'],
        [ORG.facebookUrl, 'about_company_facebook'],
        [ORG.redditUrl, 'about_company_reddit'],
        [ORG.googleMapsUrl, 'about_company_google'],
      ].map(([to, key]) => ({ label: t(key, lang), href: to })),
    },
  ]),
  aside(lang, 'about_changelog_t', 'about_changelog_p', 'about_changelog_link', p('changelog', lang)),
  cta(lang, 'about_cta_t', 'about_cta_p', 'about_cta_btn', p('pricing', lang)),
])

// ------------------------------------------------------------------- faq --

const FAQ_GROUPS = [
  ['faq_g_title', [['faq_q1', 'faq_a1'], ['faq_q2', 'faq_a2'], ['faq_q3', 'faq_a3'], ['faq_q13', 'faq_a13']]],
  ['faq_c_title', [['faq_q4', 'faq_a4'], ['faq_q5', 'faq_a5'], ['faq_q6', 'faq_a6']]],
  ['faq_d_title', [['faq_q7', 'faq_a7'], ['faq_q8', 'faq_a8'], ['faq_q9', 'faq_a9']]],
  ['faq_p_title', [['faq_q10', 'faq_a10'], ['faq_q11', 'faq_a11'], ['faq_q12', 'faq_a12'], ['faq_q14', 'faq_a14']]],
  [
    'faq_choose_title',
    [
      ['landing_faq1_q', 'landing_faq1_a'],
      ['faq_q15', 'faq_a15'],
      ['faq_q16', 'faq_a16'],
      ['landing_faq5_q', 'landing_faq5_a'],
      ['landing_faq4_q', 'landing_faq4_a'],
      ['landing_faq6_q', 'landing_faq6_a'],
    ],
  ],
]

const faq = registryPage('faq', 'company', (lang) => [
  hero(lang, 'faq_eyebrow', 'faq_h1', 'faq_intro'),
  ...FAQ_GROUPS.map(([title, items]) =>
    section(t(title, lang), [
      { t: 'faq', items: items.map(([q, a]) => ({ q: t(q, lang), a: t(a, lang) })) },
    ]),
  ),
  cta(lang, 'faq_closing_t', 'faq_closing_p', 'faq_closing_btn', 'mailto:support@dutiva.ca'),
])

// --------------------------------------------------------------- pricing --

const priceFor = (plan, lang) =>
  plan.monthlyPrice === 0
    ? { text: t('landing_free_amt', lang) }
    : { money: String(plan.monthlyPrice), per: t('pricing_mo', lang) }

const PRICING_FAQ = [
  ['pricing_faq_legal_q', 'pricing_faq_legal_a'],
  ['pricing_faq_jur_q', 'pricing_faq_jur_a'],
  ['pricing_faq_billing_q', 'pricing_faq_billing_a'],
  ['pricing_faq_annual_q', 'pricing_faq_annual_a'],
  ['pricing_faq_switch_q', 'pricing_faq_switch_a'],
  ['pricing_faq_refund_q', 'pricing_faq_refund_a'],
  ['pricing_faq_multiclient_q', 'pricing_faq_multiclient_a'],
  [
    'pricing_faq_packs_q',
    plans.PLAN_FEATURE_GATES_ENABLED ? 'pricing_faq_packs_a_entitled' : 'pricing_faq_packs_a',
  ],
]

const ENTITLED_FOOTNOTES = [
  'pricing_fn_active_employees',
  'pricing_fn_rollover',
  'pricing_fn_documents',
  'pricing_fn_signatures',
  'pricing_fn_initial_reply',
  'pricing_fn_review_before_use',
]

function planCard(plan, lang) {
  const purchasable = plans.isPurchasable(plan)
  const paid = plan.monthlyPrice > 0
  /* A visitor here is never signed in: a paid plan's button signs them in
     first, in HR's app, as the React page does. */
  const action = !purchasable
    ? t('pricing_cta_beta_only', lang)
    : paid
      ? t('pricing_cta_signin_first', lang)
      : t(plan.ctaKey, lang)
  return {
    name: t(plan.nameKey, lang),
    desc: t(plans.planDescKey(plan), lang),
    ...(plan.noteKey ? { note: t(plan.noteKey, lang) } : {}),
    price: priceFor(plan, lang),
    ...(paid ? { currency: 'CAD' } : {}),
    features: plans.planFeatureKeys(plan).map((k) => t(k, lang)),
    ...(purchasable ? { action, href: HR_APP } : { action }),
    ...(!purchasable
      ? { badge: t('pricing_beta_only_badge', lang) }
      : plan.popular
        ? { badge: t('landing_growth_popular', lang), popular: true }
        : {}),
  }
}

function cell(c, lang) {
  if (c === true) return { check: true, label: t('pricing_included', lang) }
  if (c === false) return { check: false, label: t('pricing_not_included', lang) }
  return { text: t(c, lang) }
}

const pricing = registryPage('pricing', 'hr', (lang) => [
  hero(lang, 'pricing_eyebrow', 'pricing_h1', 'pricing_intro'),
  ...(plans.PAID_PLANS_DISABLED_DURING_BETA
    ? [{ t: 'notice', text: t('pricing_beta_banner', lang) }]
    : []),
  { t: 'plans', items: plans.PLANS.map((plan) => planCard(plan, lang)) },
  {
    t: 'chips',
    band: true,
    items: ['pricing_trust_stripe', 'pricing_trust_nosetup', 'pricing_trust_cancel', 'pricing_trust_privacy'].map(
      (k) => t(k, lang),
    ),
  },
  section(
    t('pricing_compare_title', lang),
    [
      {
        t: 'table',
        caption: t('pricing_compare_title', lang),
        head: [
          { text: t('pricing_feature_col', lang) },
          ...plans.PLANS.map((plan) => ({ text: t(plan.nameKey, lang), sub: priceFor(plan, lang) })),
        ],
        groups: PLAN_COMPARISON.map((g) => ({
          heading: t(g.headingKey, lang),
          rows: g.rows.map((row) => ({
            th: t(row.labelKey, lang),
            cells: plans.PLANS.map((plan) => cell(row.cells[plan.id], lang)),
          })),
        })),
      },
      {
        t: 'p',
        small: true,
        text: t(
          plans.PLAN_FEATURE_GATES_ENABLED ? 'pricing_compare_note_entitled' : 'pricing_compare_note',
          lang,
        ),
      },
      ...(plans.PLAN_FEATURE_GATES_ENABLED
        ? [{ t: 'list', small: true, items: ENTITLED_FOOTNOTES.map((k) => t(k, lang)) }]
        : []),
    ],
    { intro: t('pricing_compare_sub', lang) },
  ),
  section(t('pricing_faq_title', lang), [
    {
      t: 'cards',
      items: PRICING_FAQ.map(([q, a]) => ({ title: t(q, lang), body: t(a, lang) })),
    },
  ]),
  {
    ...cta(lang, 'pricing_cta_title', 'pricing_cta_body', 'landing_free_cta', HR_APP),
    more: { label: t('pricing_cta_ask', lang), href: `${p('contact', lang)}?topic=sales` },
  },
])

// ------------------------------------------------------------- templates --

const RISK = {
  low: { en: 'Low risk', fr: 'Risque faible', kind: 'low' },
  medium: { en: 'Medium risk', fr: 'Risque moyen', kind: 'medium' },
  high: { en: 'High risk', fr: 'Risque élevé', kind: 'high' },
}

const templates = registryPage('templates', 'hr', (lang) => [
  hero(lang, 'tplPreview_eyebrow', 'tplPreview_h1', 'tplPreview_intro'),
  section(
    `${allTemplates.length} ${t('tplPreview_count', lang)}`,
    templateCategories
      .slice()
      .sort((a, b) => a.order - b.order)
      .flatMap((category) => {
        const list = allTemplates.filter((tpl) => tpl.category === category.id)
        if (list.length === 0) return []
        return [
          { t: 'h3', text: x(category.name, lang) },
          { t: 'p', text: x(category.desc, lang), small: true },
          {
            t: 'cards',
            items: list.map((tpl) => ({
              title: x(tpl.name, lang),
              body: x(tpl.desc, lang),
              tag: { text: RISK[tpl.risk][lang], kind: RISK[tpl.risk].kind },
              chips: tpl.jurisdictions,
            })),
          },
        ]
      }),
  ),
  cta(lang, 'tplPreview_cta_t', 'tplPreview_cta_p', 'tplPreview_cta_btn', p('pricing', lang)),
])

// ---------------------------------------------------------------- guides --

const indexName = (collection) =>
  collection === 'guide' ? { en: 'Guides', fr: 'Guides' } : { en: 'Blog', fr: 'Blogue' }

function articleCard(a, lang, linkLabel) {
  const template = t(a.collection === 'guide' ? 'guidesIdx_published' : 'blog_published', lang)
  return {
    meta: `${template.replace('{date}', monthYear(a.updated, lang))} · ${x(a.topic, lang)} · ${readMin(a.readingMinutes)[lang]}`,
    title: x(a.title, lang),
    body: x(a.summary, lang),
    href: articles.articlePath(a, lang),
    link: linkLabel[lang],
  }
}

const guides = registryPage('guides', 'guides', (lang) => [
  hero(lang, 'guidesIdx_eyebrow', 'guidesIdx_h1', 'guidesIdx_intro'),
  section(t('guidesIdx_section_title', lang), [
    {
      t: 'cards',
      items: articles.GUIDE_ARTICLES.map((g) =>
        articleCard(g, lang, { en: 'Read the guide', fr: 'Lire le guide' }),
      ),
    },
    { t: 'links', items: [{ label: t('tmplGuide_h1', lang), href: p('templateUsage', lang) }] },
  ]),
  aside(lang, 'guidesIdx_toBlog_t', 'guidesIdx_toBlog_p', 'guidesIdx_toBlog_link', p('blog', lang)),
  cta(lang, 'guidesIdx_cta_t', 'guidesIdx_cta_p', 'guidesIdx_cta_btn', p('pricing', lang)),
])

const templateUsage = registryPage('templateUsage', 'guides', (lang) => [
  crumbs([
    { name: 'Dutiva', href: home(lang) },
    { name: 'Guides', href: p('guides', lang) },
    { name: t('tmplGuide_h1', lang) },
  ]),
  hero(lang, 'tmplGuide_eyebrow', 'tmplGuide_h1', 'tmplGuide_intro'),
  section(t('tmplGuide_s1', lang), [
    {
      t: 'cards',
      numbered: true,
      items: [1, 2, 3].map((i) => ({
        title: t(`tmplGuide_st${i}t`, lang),
        body: t(`tmplGuide_st${i}p`, lang),
      })),
    },
  ]),
  section(t('tmplGuide_s2', lang), [
    {
      t: 'cards',
      items: [1, 2, 3, 4].map((i) => ({
        title: t(`tmplGuide_c${i}t`, lang),
        body: t(`tmplGuide_c${i}p`, lang),
      })),
    },
  ]),
  section(t('tmplGuide_s3', lang), [
    { t: 'list', items: [1, 2, 3, 4].map((i) => t(`tmplGuide_bp${i}`, lang)) },
  ]),
  cta(lang, 'tmplGuide_cta_t', 'tmplGuide_cta_p', 'tmplGuide_cta_btn', p('pricing', lang)),
])

function articlePage(a) {
  const collection = a.collection
  return keyedPage(`${collection}Doc:${a.slug}`, collection === 'guide' ? 'guides' : 'blog', (lang) => {
    const idx = route(collection === 'guide' ? 'guides' : 'blog').path[lang]
    const name = indexName(collection)[lang]
    const template = t(collection === 'guide' ? 'guidesIdx_published' : 'blog_published', lang)
    const related = articles.relatedArticles(a)
    return [
      crumbs([{ name: 'Dutiva', href: home(lang) }, { name, href: idx }, { name: x(a.title, lang) }]),
      {
        t: 'doc',
        back: { label: lang === 'fr' ? `Retour à ${name}` : `Back to ${name}`, href: idx },
        kicker: `${template.replace('{date}', monthYear(a.updated, lang))} · ${x(a.topic, lang)} · ${readMin(a.readingMinutes)[lang]}`,
        title: x(a.title, lang),
        ...(collection === 'guide' ? { byline: t('guidesIdx_byline', lang) } : {}),
        lead: x(a.summary, lang),
        sections: articleContent.articleSections(collection, a.slug).map((s) => ({
          ...(s.heading ? { heading: x(s.heading, lang) } : {}),
          blocks: groupBlocks(s.blocks, (bi) => x(bi, lang)),
        })),
        box: {
          title: lang === 'fr' ? 'Passer à la pratique' : 'Put this into practice',
          body:
            lang === 'fr'
              ? 'Dutiva transforme des repères propres à chaque compétence comme ceux-ci en documents RH prêts à réviser pour l’Ontario, le Québec et le régime fédéral.'
              : 'Dutiva turns jurisdiction-specific guidance like this into review-ready HR documents for Ontario, Quebec, and the federal regime.',
          links: [
            { label: lang === 'fr' ? 'Voir les modèles RH' : 'Browse HR templates', href: p('templates', lang) },
            { label: lang === 'fr' ? 'Voir les forfaits' : 'See plans', href: p('pricing', lang) },
          ],
        },
        related: {
          title: lang === 'fr' ? 'Poursuivre la lecture' : 'Keep reading',
          items: related.map((r) => ({ label: x(r.title, lang), href: articles.articlePath(r, lang) })),
        },
        fine: t('disclaimer_full', lang),
      },
    ]
  })
}

// ------------------------------------------------------------------ blog --

const blog = registryPage('blog', 'blog', (lang) => [
  hero(lang, 'blog_eyebrow', 'blog_h1', 'blog_intro'),
  {
    t: 'cards',
    band: true,
    items: articles.BLOG_ARTICLES.map((b) =>
      articleCard(b, lang, { en: 'Read the article', fr: 'Lire l’article' }),
    ),
  },
  aside(lang, 'blog_toGuides_t', 'blog_toGuides_p', 'blog_toGuides_link', p('guides', lang)),
  cta(lang, 'blog_cta_t', 'blog_cta_p', 'blog_cta_btn', p('pricing', lang)),
])

// ----------------------------------------------------- known limitations --

function limitation(text) {
  const i = text.indexOf(' — ')
  return i === -1 ? { t: 'p', text } : { t: 'p', lead: text.slice(0, i), text: ` — ${text.slice(i + 3)}` }
}

const limits = registryPage('knownLimitations', 'company', (lang) => [
  hero(lang, 'limits_eyebrow', 'limits_h1', 'limits_intro'),
  ...[
    ['limits_s1', ['limits_n1', 'limits_n2', 'limits_n3']],
    ['limits_s2', ['limits_a1', 'limits_a2', 'limits_a3']],
    ['limits_s3', ['limits_c1', 'limits_c2', 'limits_c3']],
  ].map(([title, keys]) =>
    section(t(title, lang), [{ t: 'items', items: keys.map((k) => limitation(t(k, lang))) }]),
  ),
  cta(lang, 'limits_cta_t', 'limits_cta_p', 'limits_cta_btn', 'mailto:support@dutiva.ca'),
])

// ------------------------------------------------------------- changelog --

const changelog = registryPage('changelog', 'company', (lang) => [
  hero(lang, 'changelog_eyebrow', 'changelog_h1', 'changelog_intro'),
  {
    t: 'timeline',
    byline: t('changelog_byline', lang),
    items: CHANGELOG_ENTRIES.map((e) => ({
      date: e.date,
      when: `${monthYear(e.date, lang)} · ${e.date}`,
      title: x(e.title, lang),
      body: x(e.body, lang),
    })),
  },
  cta(lang, 'changelog_cta_t', 'changelog_cta_p', 'changelog_cta_btn', p('pricing', lang)),
])

// ----------------------------------------------------------- comparisons --

function comparePage(id) {
  const pg = comparison.comparisonPage(id)
  return registryPage(pg.seoRouteId, 'compare', (lang) => [
    { t: 'hero', eyebrow: x(pg.competitorDisplayName, lang), title: x(pg.h1, lang), intro: x(pg.intro, lang) },
    section(
      t('comparison_col_dimension', lang),
      [
        {
          t: 'table',
          head: [
            { text: t('comparison_col_dimension', lang) },
            { text: t('comparison_col_dutiva', lang) },
            { text: x(pg.competitorDisplayName, lang) },
          ],
          groups: [
            {
              rows: pg.dimensions.map((row) => ({
                th: x(row.label, lang),
                cells: [{ text: x(row.dutiva, lang) }, { text: x(row.competitor, lang) }],
              })),
            },
          ],
        },
      ],
      { intro: x(pg.competitorNote, lang) },
    ),
    section(t('comparison_faq_title', lang), [
      { t: 'cards', items: pg.faq.map((f) => ({ title: x(f.question, lang), body: x(f.answer, lang) })) },
    ]),
    cta(lang, 'comparison_cta_t', 'comparison_cta_p', 'comparison_cta_btn', p('pricing', lang)),
  ])
}

// ----------------------------------------------------------------- legal --

const legalHub = registryPage('legal', 'legal', (lang) => [
  hero(lang, 'legalHub_eyebrow', 'legalHub_h1', 'legalHub_intro'),
  ...LEGAL_HUB_GROUPS.map((g) =>
    section(t(g.titleKey, lang), [
      {
        t: 'cards',
        items: g.rows.map((row) => ({
          title: t(row.titleKey, lang),
          body: t(row.descKey, lang),
          href: routes.legalDocPath(row, lang),
        })),
      },
    ]),
  ),
  {
    t: 'p',
    center: true,
    text: lang === 'fr' ? 'Des questions sur l’un de ces documents ?' : 'Questions about any of these documents?',
    mail: 'legal@dutiva.ca',
  },
])

/** One edition of a policy, read straight from its content module. */
async function edition(slug, lang) {
  try {
    return await load(`features/marketing/legal/content/${slug}.${lang}.ts`)
  } catch {
    return undefined
  }
}

async function policyPage(row) {
  const ed = {}
  for (const lang of LANGS) ed[lang] = await edition(row.slug, lang)
  return keyedPage(`legalDoc:${row.slug}`, 'legal', (lang) => {
    const own = ed[lang]
    const other = ed[lang === 'fr' ? 'en' : 'fr']
    const e = own ?? other
    if (!e) throw new Error(`no edition for ${row.slug}`)
    const meta = []
    const colon = lang === 'fr' ? ' : ' : ': '
    if (e.lastUpdated) {
      meta.push({ label: `${t('legalHub_lastUpdated', lang)}${colon}`, display: e.lastUpdated, iso: dates.parseDisplayDate(e.lastUpdated) })
    }
    if (e.effectiveDate) {
      meta.push({ label: `${t('legalHub_effective', lang)}${colon}`, display: e.effectiveDate, iso: dates.parseDisplayDate(e.effectiveDate) })
    }
    const legal = p('legal', lang)
    return [
      crumbs([
        { name: 'Dutiva', href: home(lang) },
        { name: lang === 'fr' ? 'Juridique et conformité' : 'Legal & compliance', href: legal },
        { name: t(row.titleKey, lang) },
      ]),
      {
        t: 'doc',
        ...(own ? {} : { lang: lang === 'fr' ? 'en' : 'fr', note: t('legalHub_frOnly', lang) }),
        back: { label: t('legalHub_back', lang), href: legal },
        title: fix(e.title),
        meta,
        ...(e.callout?.length ? { callout: e.callout.map(fix) } : {}),
        sections: e.sections.map((s) => ({ heading: fix(s.title), blocks: groupBlocks(s.blocks, fix) })),
      },
    ]
  })
}

// ------------------------------------------------------------------ help --

function contactCta(lang) {
  const policy = routes.legalRowBySlug('support-policy')
  return {
    t: 'cta',
    title: t('help_contact_title', lang),
    body: t('help_contact_body', lang),
    action: t('help_contact_action', lang),
    href: p('contact', lang),
    more: { label: t('help_contact_policy', lang), href: routes.legalDocPath(policy, lang) },
  }
}

const helpCentre = registryPage('help', 'help', (lang) => [
  hero(lang, 'help_eyebrow', 'help_h1', 'help_intro'),
  section(
    t('help_browse_title', lang),
    help.HELP_CATEGORIES.flatMap((c) => {
      const list = help.helpArticlesByCategory(c.id)
      if (list.length === 0) return []
      return [
        { t: 'h3', text: x(c.title, lang) },
        { t: 'p', text: x(c.description, lang), small: true },
        {
          t: 'cards',
          items: list.map((a) => ({ title: x(a.title, lang), body: x(a.summary, lang), href: routes.helpDocPath(a, lang) })),
        },
      ]
    }),
  ),
  contactCta(lang),
])

function helpPage(a) {
  return keyedPage(`helpDoc:${a.slug}`, 'help', (lang) => {
    const idx = p('help', lang)
    const category = help.helpCategory(a.category)
    const related = help.helpArticlesByCategory(a.category).filter((r) => r.slug !== a.slug)
    return [
      crumbs([
        { name: 'Dutiva', href: home(lang) },
        { name: lang === 'fr' ? 'Centre d’aide' : 'Help Centre', href: idx },
        { name: x(a.title, lang) },
      ]),
      {
        t: 'doc',
        back: { label: t('help_back', lang), href: idx },
        kicker: x(category.title, lang),
        title: x(a.title, lang),
        lead: x(a.summary, lang),
        sections: helpContent.helpArticleSections(a.slug).map((s) => ({
          ...(s.heading ? { heading: x(s.heading, lang) } : {}),
          blocks: groupBlocks(s.blocks, (bi) => x(bi, lang)),
        })),
        ...(related.length
          ? {
              related: {
                title: t('help_related_title', lang),
                items: related.map((r) => ({ label: x(r.title, lang), href: routes.helpDocPath(r, lang) })),
              },
            }
          : {}),
        fine: t('disclaimer_full', lang),
      },
      contactCta(lang),
    ]
  })
}

// ------------------------------------------------------------- Ellis --

/* HR's assistant is Ellis, and Ellis is "she" / "elle" (ADR-0021, amended
   2026-12-06; the founder's name and pronoun, in the pattern of the other
   apps' assistants). Every page says so, the legal texts included: the
   longer phrases first (French agreements with them), then the name alone.
   The legal texts' lowercase "le conseiller" for the product too, by its
   phrases, and the two help articles' addresses (the old ones redirect,
   redirects.json); "conseillers" (people) and "conseiller juridique" (legal
   counsel) stay. */
const ELLIS = [
  ["/help/using-the-advisor", "/help/using-ellis"],
  ["/help/advisor-limits-and-review", "/help/ellis-limits-and-review"],
  ["/fr/aide/utiliser-le-conseiller", "/fr/aide/utiliser-ellis"],
  ["/fr/aide/limites-du-conseiller", "/fr/aide/limites-de-ellis"],
  ["helpDoc:using-the-advisor", "helpDoc:using-ellis"],
  ["helpDoc:advisor-limits-and-review", "helpDoc:ellis-limits-and-review"],
  ["Cross-record Advisor memory", "Ellis’s memory across records"],
  ["AI Advisor processing", "processing by Ellis (AI assistant)"],
  ["the Dutiva Advisor and document generator", "Ellis and the document generator"],
  ["the Advisor interface", "Ellis’s interface"],
  ["an Advisor", "an Ellis"],
  ["An Advisor", "An Ellis"],
  ["par le Conseiller par IA", "par Ellis, l’assistante IA"],
  ["des réponses assistées par l’IA du Conseiller", "des réponses d’Ellis, assistées par l’IA"],
  ["du Conseiller Dutiva", "d’Ellis"],
  ["au Conseiller Dutiva", "à Ellis"],
  ["le Conseiller Dutiva", "Ellis"],
  ["AI Advisor Notice", "Notice about Ellis, the AI assistant"],
  ["The AI Advisor interface", "Ellis’s interface"],
  ["HR Advisor", "Ellis"],
  ["The Dutiva Advisor", "Ellis"],
  ["the Dutiva Advisor", "Ellis"],
  ["Dutiva Advisor", "Ellis"],
  ["the AI Advisor’s", "Ellis’s"],
  ["the AI Advisor", "Ellis"],
  ["The AI Advisor", "Ellis"],
  ["our AI Advisor", "Ellis, our AI assistant,"],
  ["an AI Advisor", "an AI assistant like Ellis"],
  ["AI Advisor", "Ellis (AI assistant)"],
  ["the Advisor’s", "Ellis’s"],
  ["The Advisor’s", "Ellis’s"],
  ["the Advisor's", "Ellis's"],
  ["The Advisor's", "Ellis's"],
  ["the Advisor", "Ellis"],
  ["The Advisor", "Ellis"],
  ["Avis relatif au Conseiller assisté par l’IA", "Avis relatif à Ellis, l’assistante IA"],
  ["l’interface du Conseiller par IA", "l’interface d’Ellis, l’assistante IA,"],
  ["du Conseiller RH", "d’Ellis"],
  ["dont Ellis est conçu et encadré", "dont Ellis est conçue et encadrée"],
  ["Le Conseiller Dutiva est un assistant IA", "Ellis est une assistante IA"],
  ["Le Conseiller est ancré", "Ellis est ancrée"],
  ["Le Conseiller Dutiva", "Ellis"],
  ["notre Conseiller IA", "notre assistante IA, Ellis,"],
  ["pas de Conseiller IA", "pas d’assistante IA comme Ellis"],
  ["du Conseiller IA", "d’Ellis"],
  ["au Conseiller IA", "à Ellis"],
  ["le Conseiller IA", "Ellis"],
  ["Le Conseiller IA", "Ellis"],
  ["Conseiller IA", "Ellis (assistante IA)"],
  ["du Conseiller", "d’Ellis"],
  ["au Conseiller", "à Ellis"],
  ["le Conseiller", "Ellis"],
  ["Le Conseiller", "Ellis"],
  ["It works best when you set", "She works best when you set"],
  ["It draws on Dutiva’s HR guidance to ground its answers", "She draws on Dutiva’s HR guidance to ground her answers"],
  ["Il fonctionne mieux lorsque vous précisez", "Elle fonctionne mieux lorsque vous précisez"],
  ["Il s’appuie sur les directives RH de Dutiva", "Elle s’appuie sur les directives RH de Dutiva"],
  ["Utiliser le conseiller ou toute fonctionnalité d’IA", "Utiliser Ellis ou toute fonctionnalité d’IA"],
  ["les réponses du conseiller ou les modèles", "les réponses d’Ellis ou les modèles"],
  ["les messages du conseiller, les générations de documents", "les messages à Ellis, les générations de documents"],
  ["le contenu des messages au conseiller", "le contenu des messages à Ellis"],
  ["des modèles, du conseiller et des contenus générés", "des modèles, d’Ellis et des contenus générés"],
]

function ellis(v) {
  if (typeof v === 'string') {
    let s = v
    for (const [a, b] of ELLIS) s = s.split(a).join(b)
    return s
      .replace(/(?<![A-Za-z_])Advisor(?![A-Za-z_])/g, 'Ellis')
      .replace(/(?<![A-Za-zÀ-ÿ_])Conseiller(?![A-Za-zÀ-ÿ_])(?! juridique)/g, 'Ellis')
      .split('dont Ellis est conçu et encadré').join('dont Ellis est conçue et encadrée')
      .replace(/juridiction/g, 'compétence')
      .replace(/Juridiction/g, 'Compétence')
  }
  if (Array.isArray(v)) return v.map(ellis)
  if (v && typeof v === 'object') return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, ellis(x)]))
  return v
}

// ----------------------------------------------------------------- write --

const files = {
  'about.json': [about, faq, limits, changelog],
  'pricing.json': [pricing, templates],
  'guides.json': [guides, templateUsage, ...articles.GUIDE_ARTICLES.map(articlePage)],
  'blog.json': [blog, ...articles.BLOG_ARTICLES.map(articlePage)],
  'compare.json': [comparePage('hrdownloads'), comparePage('sixfifty')],
  'legal.json': [legalHub, ...(await Promise.all(routes.LEGAL_ROWS.map(policyPage)))],
  'help.json': [helpCentre, ...help.HELP_ARTICLES.map(helpPage)],
}

/* HR's interactive pages (contact, status, the jurisdiction tool, the job
   board) are not imported: the site builds its own at the same paths
   (lib/pages/support.dart; ADR-0027, Amended 2026-11-26). */

for (const f of FIXES) {
  if (fixHits.get(f.find) === 0) throw new Error(`fix "${f.find}" matched nothing; drop it`)
}

mkdirSync(OUT, { recursive: true })
const json = (v) => `${JSON.stringify(v, null, 1)}\n`
for (const [name, pages] of Object.entries(files)) {
  writeFileSync(path.join(OUT, name), json(ellis(pages)))
}
writeFileSync(
  path.join(OUT, 'fixes.json'),
  json(FIXES.map((f) => ({ ...f, hits: fixHits.get(f.find) }))),
)
const photo = readFileSync(path.join(HR, 'public', FOUNDER.photoPath))
mkdirSync(path.resolve(OUT, '../../assets/people'), { recursive: true })
writeFileSync(path.resolve(OUT, '../../assets/people/martin-constantineau.jpg'), photo)

const count = Object.values(files).reduce((n, pages) => n + pages.length, 0)
console.log(`import_hr: wrote ${count} pages to ${path.relative(process.cwd(), OUT)}`)

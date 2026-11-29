// Dutiva Wellness (Dutiva Mieux-être). Claims follow the Wellness repo's
// docs/CANONICAL_FACTS.md, with access as ADR-0011 decided it (open sign-up,
// the cloud AI by invitation); ported strings come from its
// src/i18n/messages/landing.ts. Never name a condition or imply a clinical
// benefit; never claim what is not built (listeners are not).

import '../products.dart';
import '../site.dart';
import 'mocks.dart';
import 'parts.dart';

final _app = Msg.same(wellness.app!);
const _privacy = Msg(
  'https://wellness.dutiva.ca/privacy',
  'https://wellness.dutiva.ca/fr/confidentialite',
);

/// The standing disclaimer, never retyped.
const wellnessDisclaimer = Msg(
  'Dutiva Wellness is a self-tracking and reflection tool. It does not provide medical or '
      'mental-health advice, diagnosis or treatment — and it is not a crisis service.',
  'Dutiva Mieux-être est un outil d’autosurveillance et de réflexion. Il n’offre ni conseil '
      'médical ou en santé mentale, ni diagnostic, ni traitement — et ce n’est pas un service '
      'de crise.',
);

/// Where to turn in a crisis (faq_a1's second half).
const wellnessCrisis = Msg(
  'In crisis or thinking about suicide? Call or text 9-8-8 (Canada, 24/7) — or 911 if you’re '
      'in immediate danger.',
  'En crise ou si vous pensez au suicide ? Appelez ou textez le 9-8-8 (Canada, 24/7) — ou le '
      '911 en cas de danger immédiat.',
);

final wellnessPage = Page(
  app: 'wellness',
  path: wellness.path,
  side: Side.you,
  serifTitles: true,
  title: const Msg(
    'Dutiva Wellness — a private check-in, habit and journal app',
    // [FR self-authored]
    'Dutiva Mieux-être — une application privée de bilans, d’habitudes et de journal',
  ),
  description: const Msg(
    'Daily check-ins, a habit tracker, a private journal and gentle trends, with Mira, a '
        'companion who keeps track alongside you. Non-clinical self-tracking, in English and '
        'French.',
    // [FR self-authored]
    'Bilans quotidiens, suivi d’habitudes, journal privé et tendances en douceur, avec '
        'Mira, un compagnon qui fait le suivi avec vous. Autosurveillance non clinique, en '
        'français et en anglais.',
  ),
  body: (l) => [
    hero(
      l: l,
      aside: mockSvg(l, wellnessMock),
      eyebrow: sideAndStatus(
        wellness,
        access: const Msg(
          'Open to adults 18 and over',
          'Ouvert aux adultes de 18 ans et plus', // [FR self-authored]
        ),
      ),
      title: const Msg(
        'A private space to keep track of how you’re doing',
        'Un espace privé pour suivre comment vous allez',
      ),
      lead: const [
        Msg(
          'Dutiva Wellness is a non-clinical self-tracking space: daily check-ins, habits, a '
              'journal, and gentle trends — with Mira, a companion who keeps track alongside '
              'you. Built for busy minds and nonlinear days.',
          'Dutiva Mieux-être est un espace d’autosurveillance non clinique : bilans quotidiens, '
              'habitudes, journal et tendances en douceur — avec Mira, un compagnon qui fait le '
              'suivi avec vous. Pensé pour les esprits occupés et les journées qui débordent.',
        ),
      ],
      actions: [
        button(_app.of(l), const Msg('Sign up', 'S’inscrire').of(l), primary: true),
        button(_app.of(l), const Msg('Members sign in', 'Espace membres').of(l)),
      ].join(),
    ),
    '<div class="wrap">${notice(l, wellnessCrisis, role: 'note')}</div>',
    section(
      l,
      const Msg('What it does', 'Ce que ça fait'),
      cards(l, const [
        Card(
          Msg('Check in, keep habits', 'Bilans et habitudes'),
          Msg(
            'A short daily check-in and a habit list you mark as you go. The record is yours, '
                'kept private to your account.',
            'Un bref bilan quotidien et une liste d’habitudes à cocher. Le suivi vous appartient '
                'et reste privé à votre compte.',
          ),
        ),
        Card(
          Msg('A private journal', 'Un journal privé'),
          Msg(
            'Write things down as they happen and find them later — entries sit next to your '
                'check-ins and habits, in one place.',
            'Notez les choses au fil du temps et retrouvez-les plus tard — vos entrées restent à '
                'côté de vos bilans et habitudes, au même endroit.',
          ),
        ),
        Card(
          Msg('Trends, not verdicts', 'Des tendances, pas des verdicts'),
          Msg(
            'Insights point at patterns over time. They describe what you logged — they don’t '
                'diagnose.',
            'Les tendances signalent des patterns dans le temps. Elles décrivent ce que vous '
                'avez noté — elles ne posent pas de diagnostic.',
          ),
        ),
        Card(
          Msg('Mira keeps track with you', 'Mira fait le suivi avec vous'),
          Msg(
            'A companion in the app who remembers what you logged and points back at patterns '
                '— so the record doesn’t sit there unread.',
            // [FR self-authored] ("in the portal" became "in the app")
            'Un compagnon dans l’application qui se souvient de ce que vous avez noté et signale '
                'des patterns — pour que votre suivi ne reste pas lettre morte.',
          ),
        ),
        Card(
          Msg('A moderated community', 'Une communauté modérée'), // [FR self-authored]
          Msg(
            'Rooms, threads and private notes, under a name you choose. Every post is screened, '
                'and a person reviews what the screening holds.',
            // [FR self-authored]
            'Des salons, des fils et des notes privées, sous le nom que vous choisissez. Chaque '
                'publication est filtrée, et une personne examine ce que le filtre retient.',
          ),
        ),
      ]),
      tint: true,
    ),
    section(
      l,
      const Msg('Getting started', 'Pour commencer'), // [FR self-authored]
      '${lines(l, const [Msg(
        'Anyone 18 or over can sign up with their email. There is no password: you get a '
            'one-time code.',
        // [FR self-authored]
        'Toute personne de 18 ans et plus peut s’inscrire avec son courriel. Il n’y a pas de '
            'mot de passe : vous recevez un code à usage unique.',
      ), Msg(
        'The cloud AI is invite-only for now.',
        'L’IA infonuagique est sur invitation pour l’instant.', // [FR self-authored]
      ), Msg(
        'If an organization offers you Dutiva Wellness, it never sees your check-ins, habits '
            'or journal entries.',
        // [FR self-authored]
        'Si une organisation vous offre Dutiva Mieux-être, elle ne voit jamais vos bilans, '
            'vos habitudes ni vos entrées de journal.',
      )])}<div class="actions">${button(_app.of(l), const Msg('Sign up', 'S’inscrire').of(l), primary: true)}</div>'
      '${notice(l, wellnessDisclaimer)}'
      '<p class="links"><a href="${_privacy.of(l)}">${esc(const Msg('Privacy notice', 'Avis de confidentialité').of(l))}</a></p>',
    ),
    everything(l, [
      section(
        l,
        const Msg(
          'A companion that reads back, not a service that weighs in',
          'Un compagnon qui relit, pas un service qui juge',
        ),
        lines(l, const [
          Msg(
            'Mira works from what you logged — check-ins, habits, journal entries — and points at '
                'patterns you might not have noticed.',
            'Mira travaille à partir de ce que vous avez noté — bilans, habitudes, entrées de '
                'journal — et signale des patterns que vous n’auriez peut-être pas vus.',
          ),
          Msg(
            'She doesn’t diagnose, treat or replace care. When something looks bigger than '
                'self-tracking, she says so and points to real help.',
            'Elle ne pose pas de diagnostic, ne traite pas et ne remplace pas les soins. Quand '
                'quelque chose dépasse l’autosurveillance, elle le dit et indique de l’aide réelle.',
          ),
        ]),
      ),
    ]),
    moreFrom(l, wellness),
  ].join('\n'),
);

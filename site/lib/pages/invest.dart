// Dutiva Investissement. Claims follow the Invest repo's docs/FACTS.md; ported
// strings come from its src/surfaces/landing/messages.ts, src/i18n/common.ts
// and src/app/Legal.tsx, and the platform's ported catalogue
// (dutiva_l10n/invest.dart). Vocabulary: "portfolio", never "book".

import '../products.dart';
import '../site.dart';
import 'mocks.dart';
import 'parts.dart';

/// Invest's own site, where its invite request still lives (ADR-0027,
/// decision 4); its app is at [invest.app].
const _site = 'https://invest.dutiva.ca';

/// Informational, not advice (common.ts), never retyped.
const investDisclaimer = Msg(
  'Informational and educational tooling — not investment advice. Dutiva is not a registered '
      'dealer or adviser.',
  'Outil d’information et d’éducation — ce n’est pas un conseil en placement. Dutiva n’est '
      'pas un courtier ni un conseiller inscrit.',
);

final investPage = Page(
  app: 'invest',
  path: invest.path,
  side: Side.you,
  title: const Msg(
    'Dutiva Investissement — an investment journal: know why you own it',
    // [FR self-authored]
    'Dutiva Investissement — un journal pour savoir pourquoi vous détenez vos placements',
  ),
  description: const Msg(
    'An investment journal: write down why you own each investment, and Dutiva Investissement '
        'shows in plain words whether that reason still holds. Invite-only. Not investment '
        'advice.',
    // [FR self-authored]
    'Un journal de placements : notez pourquoi vous détenez chaque placement, et Dutiva '
        'Investissement montre en mots simples si cette raison tient toujours. Sur invitation. Ce '
        'n’est pas un conseil en placement.',
  ),
  body: (l) => [
    hero(
      l: l,
      aside: mockSvg(l, investMock),
      eyebrow: sideAndStatus(
        invest,
        extra: const [Msg('English and French', 'français et anglais')],
      ),
      title: const Msg('Know why you own it', 'Sachez pourquoi vous le détenez'),
      lead: const [
        Msg(
          'Write down why you own each investment. Dutiva Investissement checks in with you and shows, '
              'in plain words, whether that reason still holds.',
          'Notez pourquoi vous détenez chaque placement. Dutiva Investissement fait le point avec vous '
              'et montre, en mots simples, si cette raison tient toujours.',
        ),
      ],
      mark: null,
      actions: [
        button(
          '$_site/',
          const Msg('Ask for an invite', 'Demander une invitation').of(l),
          primary: true,
        ),
        button(invest.app!, const Msg('Sign in', 'Se connecter').of(l)),
        button('#how', const Msg('See how it works', 'Voir comment ça marche').of(l)),
        productPlansLink(l, invest),
      ].join(),
    ),
    '<div class="wrap">${notice(l, investDisclaimer)}</div>',
    section(
      l,
      const Msg('How it works', 'Comment ça marche'), // [FR self-authored]
      cards(numbered: true, l, const [
        Card(
          Msg('Say why you own it', 'Dites pourquoi vous le détenez'),
          Msg(
            'Use your own words. Tally can draft it, and you edit and accept it. Then name what '
                'would change your mind.',
            'Utilisez vos propres mots. Tally peut en faire un brouillon, que vous modifiez et '
                'acceptez. Puis nommez ce qui vous ferait changer d’avis.',
          ),
        ),
        Card(
          Msg('Answer a few questions', 'Répondez à quelques questions'),
          Msg(
            'Each quarter, you answer yes, no or not sure yet. The questions are about the '
                'business, not the price.',
            'Chaque trimestre, vous répondez oui, non ou pas encore sûr. Les questions portent '
                'sur l’entreprise, pas sur le cours.',
          ),
        ),
        Card(
          Msg('See where each one stands', 'Voyez où chacun en est'),
          Msg(
            'Each holding reads On track, Needs a look or Off track. The reason is always '
                'written beside it.',
            'Chaque placement indique En bonne voie, À revoir ou Hors de cible. La raison est '
                'toujours écrite à côté.',
          ),
        ),
      ]),
      id: 'how',
    ),
    section(
      l,
      const Msg('What it isn’t', 'Ce que ce n’est pas'),
      lines(l, const [
        Msg(
          'It isn’t investment advice. It won’t tell you what to buy or sell.',
          'Ce n’est pas un conseil en placement. L’outil ne vous dit pas quoi acheter ni vendre.',
        ),
        Msg(
          'It isn’t a live market screen. Prices come from free public feeds and can be late or '
              'wrong.',
          'Ce n’est pas un écran de marché en direct. Les cours viennent de flux publics '
              'gratuits et peuvent être en retard ou erronés.',
        ),
        Msg(
          'It can’t remove risk. Investing can lose money, including what you put in.',
          'L’outil ne supprime pas le risque. Investir peut faire perdre de l’argent, y compris '
              'votre capital.',
        ),
      ]),
    ),
    section(
      l,
      const Msg('Getting in', 'Pour y accéder'), // [FR self-authored]
      '${lines(l, const [Msg('Dutiva Investissement is invite-only. The app and invitation service still use the Invest name. For access, account issues or questions, write to '
          'support@dutiva.ca.', 'Dutiva Investissement est sur invitation seulement. L’application et les invitations utilisent encore le nom Invest. Pour l’accès, les problèmes de compte '
          'ou les questions, écrivez à support@dutiva.ca.'), Msg('We let people in a few at a time, and a person reads each request. Asking doesn’t '
          'guarantee a spot.', 'Nous accueillons les gens quelques-uns à la fois, et une personne lit chaque '
          'demande. Demander ne garantit pas une place.')])}<div class="actions">${button('$_site/', const Msg('Ask for an invite', 'Demander une invitation').of(l), primary: true)}</div>'
      // The disclaimer stands once, at the opening (the 2026-11-30 audit).
      '<p class="links">'
      '<a href="$_site/legal/privacy">${esc(const Msg('Privacy', 'Confidentialité').of(l))}</a> · '
      '<a href="$_site/legal/terms">${esc(const Msg('Terms', 'Conditions').of(l))}</a> · '
      '<a href="$_site/legal/risk">${esc(const Msg('Risk', 'Risques').of(l))}</a></p>',
    ),
    everything(l, [
      section(
        l,
        const Msg('Built around your reasons', 'Conçu autour de vos raisons'),
        cards(l, const [
          Card(
            Msg('A price move isn’t a reason', 'Un mouvement de cours n’est pas une raison'),
            Msg(
              'Price alerts live apart from your check-ups. A bad day doesn’t read as a failed '
                  'plan.',
              'Les alertes de cours sont séparées de votre suivi. Une mauvaise journée ne se lit '
                  'pas comme un plan raté.',
            ),
          ),
          Card(
            Msg('Tally drafts. You decide.', 'Tally rédige. Vous décidez.'),
            Msg(
              'Tally is the built-in AI helper. Every chat reply names the model that wrote it '
                  'and where it ran.',
              'Tally est l’assistant IA intégré. Chaque réponse de clavardage nomme le modèle qui '
                  'l’a écrite et l’endroit où il a tourné.',
            ),
          ),
          Card(
            Msg('Made for people new to this', 'Pensé pour les débutants'),
            Msg(
              'Plain words, one idea at a time, and nothing on a timer. Calm mode makes the text '
                  'larger and shows fewer numbers.',
              'Des mots simples, une idée à la fois et aucune minuterie. Le mode calme agrandit '
                  'le texte et montre moins de chiffres.',
            ),
          ),
          Card(
            Msg('Your portfolio in one place', 'Votre portefeuille au même endroit'),
            Msg(
              'Track your accounts, cash, goals and watchlist. A daily check brings it all up to '
                  'date overnight.',
              'Suivez vos comptes, vos liquidités, vos objectifs et votre liste de surveillance. '
                  'Une vérification quotidienne met tout à jour la nuit.',
            ),
          ),
        ]),
        tint: true,
      ),
    ]),
    moreFrom(l, invest),
  ].join('\n'),
);

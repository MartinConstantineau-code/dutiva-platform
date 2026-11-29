// The assistants page (the founder, 2026-11-29): the seven assistants
// across Dutiva's apps, side by side, and the rules they share. Each one
// is shown with a name badge in its app's colour. The badge stands in for
// a portrait: the drawn set (docs/design/assistants/) is a draft and stays
// off the site until it is ready, and it can replace the badge without
// changing the page. Every line here repeats what the app's own page says.

import '../products.dart';
import '../site.dart';

/// One assistant: its name, its app, its badge colours and its line.
class Assistant {
  const Assistant(this.name, this.product, this.ring, this.ink, this.line);
  final String name;
  final Product product;

  /// The badge's fill (the portraits' ring colour) and its letter's colour,
  /// chosen so the letter reads against the fill.
  final String ring;
  final String ink;
  final Msg line;
}

const assistants = [
  Assistant(
    'Advisor',
    hr,
    '#c39a3a',
    '#1f1a10',
    Msg(
      'Answers HR questions. It names the statute, not just the province, and can draft the '
          'next step for your review.',
      // [FR self-authored]
      'Répond aux questions RH. Il nomme la loi, pas seulement la province, et peut rédiger la '
          'prochaine étape pour que vous la révisiez.',
    ),
  ),
  Assistant(
    'Claire',
    careers,
    '#27573a',
    '#ffffff',
    Msg(
      'Optional. Claire can tailor your resume, draft a cover letter and help you prepare for '
          'interviews.',
      // [FR self-authored]
      'Optionnelle. Claire peut adapter votre CV, rédiger une lettre de présentation et vous '
          'aider à préparer vos entrevues.',
    ),
  ),
  Assistant(
    'Mira',
    wellness,
    '#4f7f57',
    '#ffffff',
    Msg(
      'Keeps track with you. Mira remembers what you logged and points back at patterns, so '
          'the record doesn’t sit there unread.',
      // [FR self-authored]
      'Fait le suivi avec vous. Mira se souvient de ce que vous avez noté et signale des '
          'patterns, pour que votre suivi ne reste pas lettre morte.',
    ),
  ),
  Assistant(
    'Tally',
    invest,
    '#2e6f73',
    '#ffffff',
    Msg(
      'Drafts the reason behind a holding, which you edit and accept. Every reply names the '
          'model that wrote it and where it ran.',
      // [FR self-authored]
      'Rédige la raison derrière un placement, que vous modifiez et acceptez. Chaque réponse '
          'nomme le modèle qui l’a écrite et l’endroit où il a tourné.',
    ),
  ),
  Assistant(
    'Paige',
    press,
    '#a5532f',
    '#ffffff',
    Msg(
      'Writes drafts and makes suggestions. You decide what to use.',
      'Rédige des ébauches et fait des suggestions. Vous décidez de ce que vous retenez.',
    ), // [FR self-authored]
  ),
  Assistant(
    'Helm',
    ops,
    '#8a6a1f',
    '#ffffff',
    Msg(
      'Suggests next steps. You decide which ones to take.',
      'Suggère les prochaines étapes. Vous choisissez celles à suivre.',
    ), // [FR self-authored]
  ),
  Assistant(
    'Vigil',
    sentinel,
    '#2c3d6b',
    '#ffffff',
    Msg(
      'Explains what the checks found, writes drafts and suggests next steps. A person makes '
          'the decision.',
      // [FR self-authored]
      'Explique ce que les vérifications ont trouvé, rédige des ébauches et suggère les '
          'prochaines étapes. Une personne prend la décision.',
    ),
  ),
];

/// The badge: the assistant's initial on its app's colour.
String badge(Assistant a) =>
    '<svg class="badge" viewBox="0 0 56 56" width="56" height="56" aria-hidden="true">'
    '<circle cx="28" cy="28" r="28" fill="${a.ring}"/>'
    '<text x="28" y="37" text-anchor="middle" font-size="26" font-family="Lora, Georgia, serif" '
    'fill="${a.ink}">${a.name[0]}</text></svg>';

String _card(Lang l, Assistant a) {
  final app = a.product.name.of(l);
  final where = l.french ? 'Dans $app' : 'In $app';
  return '<li class="card who">${badge(a)}<h3>${esc(a.name)}</h3>'
      '<p class="who-app"><a href="${a.product.path.of(l)}">${esc(where)}</a></p>'
      '<p>${esc(a.line.of(l))}</p></li>';
}

const assistantsPath = Msg('/assistants', '/fr/assistants');

final assistantsPage = Page(
  path: assistantsPath,
  serifTitles: true,
  title: const Msg(
    'Meet the assistants in Dutiva’s apps | Dutiva',
    'Les assistants des applications Dutiva | Dutiva',
  ), // [FR self-authored]
  description: const Msg(
    'Seven assistants, one in each Dutiva app. They draft and point things out. You decide, '
        'and you choose how much each one may do.',
    // [FR self-authored]
    'Sept assistants, un dans chaque application Dutiva. Ils rédigent et signalent des choses. '
        'Vous décidez, et vous choisissez ce que chacun peut faire.',
  ),
  body: (l) => [
    hero(
      l: l,
      title: const Msg('Meet the assistants', 'Les assistants'),
      lead: [
        const Msg(
          'Each Dutiva app has an assistant with a name of its own. They draft and point things '
              'out. You decide.',
          // [FR self-authored]
          'Chaque application Dutiva a son assistant, avec son propre nom. Ils rédigent et vous '
              'signalent des choses. Vous décidez.',
        ),
        ?stageLine(assistants.map((a) => a.product)),
      ],
    ),
    for (final side in Side.values)
      section(
        l,
        side.label,
        '<ul class="cards crew">\n'
        '${assistants.where((a) => a.product.side == side).map((a) => _card(l, a)).join('\n')}\n'
        '</ul>',
        tint: side == Side.organizations,
      ),
    section(
      l,
      const Msg('What they all share', 'Ce qu’ils ont en commun'), // [FR self-authored]
      cards(l, const [
        Card(
          Msg('You decide', 'Vous décidez'),
          Msg(
            'An assistant drafts and suggests. Nothing it writes is used until you accept it, '
                'and you choose how much each one may do.',
            // [FR self-authored]
            'Un assistant rédige et suggère. Rien de ce qu’il écrit n’est utilisé avant que vous '
                'l’acceptiez, et vous choisissez ce que chacun peut faire.',
          ),
        ),
        Card(
          Msg('You see what it did', 'Vous voyez ce qu’il a fait'),
          Msg(
            'Each assistant lists what it did. A change can be undone while it still can be.',
            // [FR self-authored]
            'Chaque assistant liste ce qu’il a fait. Un changement peut être annulé tant que '
                'c’est encore possible.',
          ),
        ),
        Card(
          Msg('One switch to pause', 'Un seul bouton pour faire une pause'),
          Msg(
            'Pause an assistant at any time. It goes back to suggesting only, until you turn it '
                'back on.',
            // [FR self-authored]
            'Mettez un assistant en pause à tout moment. Il ne fait plus que suggérer, jusqu’à ce '
                'que vous le réactiviez.',
          ),
        ),
        Card(
          Msg('No AI keys in the apps', 'Aucune clé IA dans les applications'),
          Msg(
            'An assistant runs on your device where it can, or reaches its model through '
                'Dutiva’s own server. The apps hold no AI keys.',
            // [FR self-authored]
            'Un assistant tourne sur votre appareil quand c’est possible, ou passe par le '
                'serveur de Dutiva pour joindre son modèle. Les applications ne contiennent '
                'aucune clé IA.',
          ),
        ),
      ]),
    ),
    section(
      l,
      const Msg('More', 'Plus'),
      '<ul class="link-row">'
      '<li><a href="${Chrome.securityPath.of(l)}">${esc(Chrome.security.of(l))}</a></li>'
      '<li><a href="${Chrome.aboutPath.of(l)}">${esc(const Msg('About Dutiva', 'À propos de Dutiva').of(l))}</a></li>'
      '</ul>',
      tint: true,
    ),
  ].join('\n'),
);

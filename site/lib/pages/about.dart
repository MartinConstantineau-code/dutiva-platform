// The company's About page (the founder, 2026-11-29): Dutiva Canada Inc.,
// in the company's voice, with no personal presence. It replaced HR's
// carried About (content/hr/about.json, left out in hr_pages.dart), whose
// founder letter, photo and LinkedIn link are gone. Its company facts are
// the Corporations Canada record's.

import '../products.dart';
import '../site.dart';

String _sideCard(Lang l, Side side) {
  final names = listedFor(side).where((p) => p.side == side).map((p) => p.name.of(l)).toList();
  final list = names.length < 2
      ? names.join()
      : '${names.take(names.length - 1).join(', ')} ${l.french ? 'et' : 'and'} ${names.last}';
  return '<li class="card"><h3>${esc(side.label.of(l))}</h3>'
      '<p>${esc(list)}.</p>'
      '<p class="more"><a href="${side.path.of(l)}">${esc(const Msg('See the apps', 'Voir les applications').of(l))}</a></p></li>';
}

const _facts = [
  (Msg('Legal name', 'Dénomination sociale'), Msg.same('Dutiva Canada Inc.'), null),
  (Msg('Corporation number', 'Numéro de société'), Msg.same('1780679-5'), null),
  (
    Msg('Incorporated', 'Constitution'),
    Msg(
      '27 March 2026, Canada Business Corporations Act',
      '27 mars 2026, Loi canadienne sur les sociétés par actions',
    ),
    null,
  ),
  (Msg('Status', 'État'), Msg('Active', 'Active'), null),
  (Msg('Operating city', 'Ville d’exploitation'), Msg('Ottawa, Ontario', 'Ottawa (Ontario)'), null),
  (
    Msg('Registered office', 'Siège social'),
    Msg(
      '2967 Dundas St. W., Suite 1485, Toronto, ON M6P 1Z2',
      '2967, rue Dundas Ouest, bureau 1485, Toronto (Ontario) M6P 1Z2',
    ),
    null,
  ),
  (Msg('Support', 'Soutien'), Msg.same('support@dutiva.ca'), 'mailto:support@dutiva.ca'),
];

const _elsewhere = [
  ('LinkedIn', 'https://www.linkedin.com/company/dutiva-canada'),
  ('Facebook', 'https://www.facebook.com/dutivacanada'),
  ('Reddit', 'https://www.reddit.com/user/Dutiva'),
];

final aboutPage = Page(
  path: Chrome.aboutPath,
  serifTitles: true,
  title: const Msg(
    'About Dutiva — Canadian apps for organizations and people | Dutiva',
    'À propos de Dutiva — applications canadiennes pour organisations et personnes | Dutiva',
  ), // [FR self-authored]
  description: const Msg(
    'Dutiva Canada Inc. makes apps for Canadian organizations and for people, in English and '
        'French. Founded in Ottawa in 2026.',
    // [FR self-authored]
    'Dutiva Canada Inc. conçoit des applications pour les organisations canadiennes et pour '
        'les personnes, en français et en anglais. Fondée à Ottawa en 2026.',
  ),
  body: (l) {
    final all = Side.values.expand(listedFor).toSet();
    return [
      hero(
        l: l,
        title: const Msg('About Dutiva', 'À propos de Dutiva'),
        lead: [
          const Msg(
            'Dutiva Canada Inc. makes apps for Canadian organizations and for people, in '
                'English and French. The company was founded in Ottawa in 2026.',
            // [FR self-authored]
            'Dutiva Canada Inc. conçoit des applications pour les organisations canadiennes et '
                'pour les personnes, en français et en anglais. L’entreprise a été fondée à '
                'Ottawa en 2026.',
          ),
          ?stageLine(all),
        ],
      ),
      section(
        l,
        const Msg('What we make', 'Ce que nous concevons'), // [FR self-authored]
        '<ul class="cards">\n${Side.values.map((s) => _sideCard(l, s)).join('\n')}\n</ul>',
      ),
      section(
        l,
        const Msg('How we work', 'Notre façon de travailler'), // [FR self-authored]
        cards(l, const [
          Card(
            Msg('Precise', 'Précis'),
            Msg(
              'Dutiva HR names the statute, not just the province. That precision is the '
                  'product.',
              'Dutiva RH nomme la loi, pas seulement la province. Cette précision, c’est le '
                  'produit.',
            ),
          ),
          Card(
            Msg('You decide', 'Vous décidez'),
            Msg(
              'The assistants draft and point things out. You choose how much each one may do.',
              // [FR self-authored]
              'Les assistants rédigent et vous signalent des choses. Vous choisissez ce que '
                  'chacun peut faire.',
            ),
          ),
          Card(
            Msg('Private by design', 'Privé dès la conception'),
            Msg(
              'Each app has its own account, and nothing you put in one is read by another.',
              // [FR self-authored]
              'Chaque application a son propre compte, et aucune ne lit ce que vous mettez dans '
                  'une autre.',
            ),
          ),
          Card(
            Msg('Made in Canada', 'Conçu au Canada'),
            Msg(
              'Every app is built in Ottawa, in English and French from the start.',
              // [FR self-authored]
              'Chaque application est conçue à Ottawa, en français et en anglais dès le départ.',
            ),
          ),
        ]),
        tint: true,
      ),
      section(
        l,
        const Msg('Company facts', 'Fiche de l’entreprise'),
        '<dl class="facts">\n${_facts.map((f) => '<div><dt>${esc(f.$1.of(l))}</dt><dd>${f.$3 == null ? esc(f.$2.of(l)) : '<a href="${f.$3}">${esc(f.$2.of(l))}</a>'}</dd></div>').join('\n')}\n</dl>\n'
        '<p class="fine">${esc(const Msg('These facts match the Corporations Canada record.', 'Ces faits correspondent au dossier de Corporations Canada.').of(l))}</p>',
      ),
      section(
        l,
        const Msg('More about Dutiva', 'Plus sur Dutiva'), // [FR self-authored]
        '<ul class="link-row">${[(const Msg('/assistants', '/fr/assistants').of(l), const Msg('Meet the assistants', 'Les assistants').of(l)), (Chrome.securityPath.of(l), Chrome.security.of(l)), (const Msg('/whats-new', '/fr/nouveautes').of(l), const Msg('What’s new', 'Nouveautés').of(l)), (const Msg('/contact', '/fr/contact').of(l), Chrome.contact.of(l)), for (final e in _elsewhere) (e.$2, l.french ? 'Dutiva sur ${e.$1}' : 'Dutiva on ${e.$1}')].map((e) => '<li><a href="${esc(e.$1)}"${e.$1.startsWith('http') ? ' rel="noopener"' : ''}>${esc(e.$2)}</a></li>').join()}</ul>',
        tint: true,
      ), // [FR self-authored]
    ].join('\n');
  },
);

// The company's About page (the founder, 2026-11-29): Dutiva Canada Inc.,
// in the company's voice, with no personal presence. It replaced HR's
// carried About (content/hr/about.json, left out in hr_pages.dart), whose
// founder letter, photo and LinkedIn link are gone. Its company facts are
// the Corporations Canada record's, linked; what it says of how the apps are
// built is the platform's (docs/wiki/Architecture.md, ADR-0001, -0002,
// -0005, -0008, -0033, -0034), and nothing more.

import '../products.dart';
import '../site.dart';

/// The Corporations Canada record, public (checked 2026-11-29).
const _record = 'https://ised-isde.canada.ca/cc/lgcy/fdrlCrpDtls.html?corpId=17806795';

String _mark(Product p, int size) =>
    '<img${p.id == 'hr' ? ' class="tile"' : ''} src="{asset:${p.mark}}" alt="" '
    'width="$size" height="$size">';

/// The apps a side is made of: those whose own side it is, not those it
/// also offers.
List<Product> _own(Side side) => listedFor(side).where((p) => p.side == side).toList();

/// Every app's mark, beside the opening.
String _cluster(Lang l) =>
    '<div class="mark-cluster" aria-hidden="true">'
    '${Side.values.reversed.expand(_own).map((p) => _mark(p, 64)).join()}</div>';

/// One side's apps, each a row: its mark, its name and what it's for.
String _family(Lang l, Side side) {
  final rows = _own(side).map((p) {
    final external = p.path.of(l).startsWith('http');
    return '<li><a href="${esc(p.path.of(l))}"${external ? ' rel="noopener"' : ''}>'
        '${_mark(p, 40)}<span><strong>${esc(navLabel(p).of(l))}</strong>'
        '<span>${esc(p.area.of(l))}</span></span></a></li>';
  }).join();
  return '<div class="family"><h3>${esc(side.label.of(l))}</h3><ul>$rows</ul>'
      '<p class="more"><a href="${side.path.of(l)}">'
      '${esc(const Msg('See these apps', 'Voir ces applications').of(l))}</a></p></div>';
} // [FR self-authored]

const _holdTo = [
  Card(
    Msg('Your device first', 'Votre appareil d’abord'),
    Msg(
      'What runs on your own device, your own model or your own storage is free and unlimited, on every plan.',
      'Ce qui roule sur votre appareil, votre propre modèle ou votre propre stockage est gratuit et illimité, quel que soit le forfait.',
    ),
  ),
  Card(
    Msg('You decide', 'Vous décidez'),
    Msg(
      'Each assistant drafts, suggests and points things out. You choose how much it may do, and anything with consequences waits for a person.',
      'Chaque assistant rédige, suggère et vous signale des choses. Vous choisissez ce qu’il peut faire, et tout ce qui a des conséquences attend une personne.',
    ),
  ),
  Card(
    Msg('Each app keeps its own', 'Chaque application garde ses données'),
    Msg(
      'Every app has its own account and keeps its own records. Nothing passes from one app to another unless you send it, like an application to an employer.',
      'Chaque application a son propre compte et garde ses propres dossiers. Rien ne passe d’une application à l’autre sans que vous l’envoyiez, comme une candidature à un employeur.',
    ),
  ),
  Card(
    Msg('English and French', 'Français et anglais'),
    Msg(
      'Every app works in both languages from the start, never as an afterthought.',
      'Chaque application fonctionne dans les deux langues dès le départ, jamais après coup.',
    ),
  ),
  Card(
    Msg('Safety is never for sale', 'La sécurité n’est jamais à vendre'),
    Msg(
      'Where an app offers crisis support and the 9-8-8 card, it’s never limited, counted or charged for.',
      'Là où une application offre du soutien en cas de crise et la carte 9-8-8, il n’est jamais limité, compté ni facturé.',
    ),
  ),
  Card(
    Msg('Leaving costs nothing', 'Partir ne coûte rien'),
    Msg(
      'Take what’s yours with you and delete your account whenever you like. You’ll never pay to leave.',
      'Emportez ce qui est à vous et supprimez votre compte quand vous voulez. Vous ne paierez jamais pour partir.',
    ),
  ),
]; // [FR self-authored]

const _built = [
  (
    Msg('One core under every app', 'Un seul noyau sous chaque application'),
    Msg(
      'Each app’s rules live in one shared core, written in Rust, so a rule is written once and every screen agrees with it.',
      'Les règles de chaque application vivent dans un noyau commun, écrit en Rust : une règle est écrite une fois, et chaque écran s’y conforme.',
    ),
  ),
  (
    Msg('On your phone and on the web', 'Sur votre téléphone et sur le Web'),
    Msg(
      'Each app is the same app on phones, computers and the web, built from one shared code, so nothing is rebuilt for each screen.',
      'Chaque application est la même sur les téléphones, les ordinateurs et le Web, construite à partir du même code : rien n’est refait pour chaque écran.',
    ),
  ),
  (
    Msg('Encrypted on your device', 'Chiffré sur votre appareil'),
    Msg(
      'What an app keeps on your device sits in an encrypted database, and its key never leaves the device.',
      'Ce qu’une application garde sur votre appareil se trouve dans une base de données chiffrée, dont la clé ne quitte jamais l’appareil.',
    ),
  ),
  (
    Msg('The server checks every change', 'Le serveur vérifie chaque changement'),
    Msg(
      'The apps record and read; the server decides whether each change is accepted, so no device can bend the rules.',
      'Les applications consignent et lisent; le serveur décide si chaque changement est accepté, pour qu’aucun appareil ne contourne les règles.',
    ),
  ),
  (
    Msg('Exact money', 'Des montants exacts'),
    Msg(
      'Amounts are exact decimals from end to end — never floating-point rounding.',
      'Les montants sont des décimales exactes du début à la fin — jamais d’arrondi en virgule flottante.',
    ),
  ),
]; // [FR self-authored]

const _facts = [
  (Msg('Legal name', 'Dénomination sociale'), Msg.same('Dutiva Canada Inc.')),
  (Msg('Corporation number', 'Numéro de société'), Msg.same('1780679-5')),
  (
    Msg('Incorporated', 'Constitution'),
    Msg(
      '27 March 2026, Canada Business Corporations Act',
      '27 mars 2026, Loi canadienne sur les sociétés par actions',
    ),
  ),
  (Msg('Status', 'État'), Msg('Active', 'Active')),
  (Msg('Operating city', 'Ville d’exploitation'), Msg('Ottawa, Ontario', 'Ottawa (Ontario)')),
  (
    Msg('Registered office', 'Siège social'),
    Msg(
      '2967 Dundas St. W., Suite 1485, Toronto, ON M6P 1Z2',
      '2967, rue Dundas Ouest, bureau 1485, Toronto (Ontario) M6P 1Z2',
    ),
  ),
];

const _elsewhere = [
  ('LinkedIn', 'https://www.linkedin.com/company/dutiva-canada'),
  ('Facebook', 'https://www.facebook.com/dutivacanada'),
  ('Reddit', 'https://www.reddit.com/user/Dutiva'),
];

String _links(List<(String, String)> items) =>
    '<ul class="link-row">${items.map((e) => '<li><a href="${esc(e.$1)}"${e.$1.startsWith('http') ? ' rel="noopener"' : ''}>${esc(e.$2)}</a></li>').join()}</ul>';

final aboutPage = Page(
  path: Chrome.aboutPath,
  serifTitles: true,
  title: const Msg(
    'About Dutiva — Canadian apps for organizations and people | Dutiva',
    'À propos de Dutiva — applications canadiennes pour organisations et personnes | Dutiva',
  ), // [FR self-authored]
  description: const Msg(
    'Dutiva Canada Inc., Ottawa: thoughtfully designed products and services for organizations and individuals, '
        'in English and French — what we make, what we hold to, how it’s built and the public record.',
    // [FR self-authored]
    'Dutiva Canada Inc., Ottawa : des outils soigneusement conçus pour les organisations et les '
        'particuliers, en français et en anglais — ce que nous concevons, ce à quoi nous tenons, '
        'comment c’est construit et le dossier public.',
  ),
  body: (l) {
    final all = Side.values.expand(listedFor).toSet();
    return [
      hero(
        l: l,
        eyebrow: const Msg('About Dutiva', 'À propos de Dutiva'),
        title: const Msg(
          'Software that does the legwork, and leaves the decisions to you.',
          'Des logiciels qui font le gros du travail, et vous laissent les décisions.',
        ),
        lead: [
          const Msg(
            'Dutiva Canada Inc. makes apps for Canadian organizations and for people, in English '
                'and French. Each one helps with real work, explains itself in plain words, and '
                'lets you choose how much its assistant does. The company was founded in Ottawa '
                'in 2026.',
            // [FR self-authored]
            'Dutiva Canada Inc. conçoit des applications pour les organisations canadiennes et '
                'pour les personnes, en français et en anglais. Chacune aide à faire un vrai '
                'travail, s’explique en mots simples et vous laisse choisir ce que fait son '
                'assistant. L’entreprise a été fondée à Ottawa en 2026.',
          ),
          ?stageLine(all),
        ],
        aside: _cluster(l),
      ),
      section(
        l,
        const Msg('What we make', 'Ce que nous concevons'), // [FR self-authored]
        '<div class="families">${Side.values.reversed.map((s) => _family(l, s)).join()}</div>',
        intro: const Msg(
          'Two families of apps, one way of working.',
          'Deux familles d’applications, une seule façon de travailler.',
        ), // [FR self-authored]
      ),
      section(
        l,
        const Msg('What we hold to', 'Ce à quoi nous tenons'), // [FR self-authored]
        cards(l, _holdTo),
        intro: const Msg(
          'The same commitments, in every app and on every plan.',
          'Les mêmes engagements, dans chaque application et sur chaque forfait.',
        ), // [FR self-authored]
        tint: true,
      ),
      section(
        l,
        const Msg('How it’s built', 'Comment c’est construit'), // [FR self-authored]
        '<dl class="built">${_built.map((b) => '<div><dt>${esc(b.$1.of(l))}</dt><dd>${esc(b.$2.of(l))}</dd></div>').join()}</dl>\n'
        '${_links([(Chrome.securityPath.of(l), Chrome.security.of(l)), (const Msg('/whats-new', '/fr/nouveautes').of(l), const Msg('What’s new', 'Nouveautés').of(l))])}',
        intro: const Msg(
          'The same foundations sit under every app.',
          'Les mêmes fondations soutiennent chaque application.',
        ), // [FR self-authored]
      ),
      section(
        l,
        const Msg('Company facts', 'Fiche de l’entreprise'),
        '<dl class="facts">\n${_facts.map((f) => '<div><dt>${esc(f.$1.of(l))}</dt><dd>${esc(f.$2.of(l))}</dd></div>').join('\n')}\n</dl>\n'
        '<p class="fine">${esc(const Msg('These facts match the public record at Corporations Canada.', 'Ces faits correspondent au dossier public de Corporations Canada.').of(l))} '
        '<a href="$_record" rel="noopener">${esc(const Msg('See the record', 'Voir le dossier').of(l))}</a></p>',
        tint: true,
      ), // [FR self-authored]
      section(
        l,
        const Msg('Get in touch', 'Nous joindre'), // [FR self-authored]
        '<div class="touch">'
        '<div><h3>${esc(const Msg('Write to us', 'Écrivez-nous').of(l))}</h3>'
        '<p>${esc(const Msg('We reply in writing, in English or French. No account needed.', 'Nous répondons par écrit, en français ou en anglais. Aucun compte requis.').of(l))}</p>'
        '${_links([(const Msg('/contact', '/fr/contact').of(l), Chrome.contact.of(l)), ('mailto:support@dutiva.ca', 'support@dutiva.ca')])}</div>'
        '<div><h3>${esc(const Msg('Follow Dutiva', 'Suivre Dutiva').of(l))}</h3>'
        '<p>${esc(const Msg('News about the apps as they’re built.', 'Des nouvelles des applications au fil de leur conception.').of(l))}</p>'
        '${_links([for (final e in _elsewhere) (e.$2, e.$1)])}</div>'
        '<div><h3>${esc(const Msg('Meet the assistants', 'Les assistants').of(l))}</h3>'
        '<p>${esc(const Msg('The assistants inside the apps, each with a name and a job.', 'Les assistants des applications, chacun avec un nom et un rôle.').of(l))}</p>'
        '${_links([(const Msg('/assistants', '/fr/assistants').of(l), const Msg('Meet them', 'Les rencontrer').of(l))])}</div>'
        '</div>',
      ), // [FR self-authored]
    ].join('\n');
  },
);

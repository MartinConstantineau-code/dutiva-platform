// What's new: what changed across every Dutiva app, newest first (the
// founder, 2026-11-29: credibility from what is true and dated). Each entry
// is something a person can see or use, in plain words, with the apps it
// touches; the engineering record behind it is docs/wiki/Roadmap.md. HR's
// own dated log stays at /changelog.

import '../products.dart';
import '../site.dart';

class _Change {
  const _Change(this.date, this.apps, this.title, this.body);

  /// ISO date, as `<time datetime>` wants it.
  final String date;

  /// The apps it touches; empty for every app.
  final List<Product> apps;
  final Msg title;
  final Msg body;
}

const _months = [
  ('January', 'janvier'),
  ('February', 'février'),
  ('March', 'mars'),
  ('April', 'avril'),
  ('May', 'mai'),
  ('June', 'juin'),
  ('July', 'juillet'),
  ('August', 'août'),
  ('September', 'septembre'),
  ('October', 'octobre'),
  ('November', 'novembre'),
  ('December', 'décembre'),
];

/// A day from `YYYY-MM-DD`, written out: `26 November 2026`,
/// `26 novembre 2026`.
String longDay(String iso, Lang l) {
  final p = iso.split('-').map(int.parse).toList();
  final m = _months[p[1] - 1];
  return l.french ? '${p[2]} ${m.$2} ${p[0]}' : '${p[2]} ${m.$1} ${p[0]}';
}

/// Newest first. Add to the top; never rewrite an entry once published.
const changes = [
  _Change(
    '2026-12-27',
    [press],
    Msg('Press titles fit small phones', 'Les titres de Presse s’ajustent aux petits téléphones'),
    Msg(
      'A long Press page title now fits its width instead of clipping on a narrow phone screen.',
      // [FR self-authored]
      'Un long titre de la page Presse s’ajuste maintenant à sa largeur au lieu d’être tronqué sur un téléphone étroit.',
    ),
  ),
  _Change(
    '2026-12-27',
    [economie, intelligence],
    Msg('Two personal products join the site', 'Deux produits personnels se joignent au site'),
    Msg(
      'Dutiva Économie and Dutiva Intelligence now have their own pages, illustrative previews and early-preview plan comparisons. Économie is the personal budgeting product; Intelligence is the merged Nova and GenAI assistant product.',
      // [FR self-authored]
      'Dutiva Économie et Dutiva Intelligence ont maintenant leurs propres pages, aperçus illustratifs et comparaisons de forfaits en avant-première. Économie est le produit budgétaire personnel; Intelligence est le produit d’assistant issu de la fusion de Nova et GenAI.',
    ),
  ),
  _Change(
    '2026-12-23',
    [],
    Msg(
      'A new tagline, new product names, clearer pricing',
      'Une nouvelle accroche, de nouveaux noms, des tarifs plus clairs',
    ),
    Msg(
      'The home has new words — Clarity for the decisions that matter — and presents the products side by side, with personal uses easy to find. The products have new names, French first and the same in both languages: Personnel, Santé, Communication, Carrières, Gestion, Investissement, Contrôle and Archive. Each product now has its own pricing page, with plan differences and the full comparison.',
      'L’accueil a de nouveaux mots — La clarté pour les décisions qui comptent — et présente les produits côte à côte, les usages personnels bien en évidence. Les produits portent de nouveaux noms, français d’abord et identiques dans les deux langues : Personnel, Santé, Communication, Carrières, Gestion, Investissement, Contrôle et Archive. Chaque produit a maintenant sa propre page de tarifs, avec les différences et la comparaison complète.',
    ),
  ),
  // [FR self-authored]

  _Change(
    '2026-12-23',
    [],
    Msg('A new Dutiva product website', 'Un nouveau site pour les produits Dutiva'),
    Msg(
      'The company’s website introduces every product on its own page, with clearer navigation and illustrative previews. Detailed plan comparisons remain available. The Invest marketing name is now Novera; its app entry stays the same.',
      'Le site de l’entreprise présente chaque produit sur sa propre page, avec une navigation plus claire et des aperçus illustratifs. Les comparaisons détaillées des forfaits restent accessibles. Le nom commercial d’Invest devient Novera; son accès à l’application reste inchangé.',
    ),
  ), // [FR self-authored]
  _Change(
    '2026-12-06',
    [hr],
    Msg('Hart is now Ellis', 'Hart devient Ellis'),
    Msg(
      'HR’s assistant has a new name, Ellis. Old Hart links still land, and the assistant, portrait '
          'and conversations work as before.',
      // [FR self-authored]
      'L’assistante de RH porte désormais le nom Ellis. Les anciens liens Hart aboutissent '
          'toujours, et l’assistante, son portrait et les conversations fonctionnent comme avant.',
    ),
  ),
  _Change(
    '2026-11-30',
    [hr, careers, wellness, invest, press, ops, sentinel],
    Msg('Meet Hart, and steadier conversations', 'Voici Hart, et des conversations plus stables'),
    Msg(
      'HR’s assistant now has a name, Hart, like the other apps’ assistants. In every app, a '
          'conversation opens at its newest message, a new answer shows from its first line, and '
          'answers keep a comfortable width on a computer, where Enter sends and Shift+Enter adds '
          'a line. Each answer can be copied, and one that stopped before it was finished says so, '
          'with Continue to ask for the rest. In HR, conversations can be renamed and deleted, and '
          'an empty one suggests what to ask from your own workspace.',
      // [FR self-authored]
      'L’assistant de RH porte désormais un nom, Hart, comme ceux des autres applications. Dans '
          'chaque application, une conversation s’ouvre à son message le plus récent, une nouvelle '
          'réponse s’affiche à partir de sa première ligne, et les réponses gardent une largeur '
          'confortable sur un ordinateur, où Entrée envoie et Maj+Entrée ajoute une ligne. Chaque '
          'réponse peut être copiée, et celle qui s’est arrêtée avant la fin le dit, avec '
          'Continuer pour demander la suite. Dans RH, on peut renommer et supprimer une '
          'conversation, et une conversation vide suggère quoi demander à partir de votre espace.',
    ),
  ),
  _Change(
    '2026-11-29',
    [],
    Msg('Official names in English and French', 'Des noms officiels en français et en anglais'),
    Msg(
      'Each app now has its final name in both languages: Dutiva HR is Dutiva RH, Wellness is '
          'Mieux-être, Invest is Placements, Careers is Carrières, Library is Bibliothèque, Press '
          'is Presse and Ops is Opérations. Sentinel keeps its name.',
      'Chaque application porte désormais son nom définitif dans les deux langues : Dutiva RH, '
          'Mieux-être, Placements, Carrières, Bibliothèque, Presse et Opérations. Sentinel garde '
          'son nom.',
    ),
  ),
  _Change(
    '2026-11-28',
    [press, ops, sentinel],
    Msg('Sign in and keep your work', 'Connectez-vous et gardez votre travail'),
    Msg(
      'Press, Ops and Sentinel now sign you in with a code sent to your email, and save what '
          'you enter to your organization’s account, on servers in Canada.',
      'Presse, Opérations et Sentinel vous connectent maintenant avec un code envoyé par '
          'courriel, et enregistrent ce que vous saisissez dans le compte de votre organisation, '
          'sur des serveurs au Canada.',
    ),
  ),
  _Change(
    '2026-11-28',
    [],
    Msg('The assistants think on your device', 'Les assistants réfléchissent sur votre appareil'),
    Msg(
      'Cloud AI is switched off for every assistant. Where your device has a model that can '
          'answer, the assistant uses it, and a short setup card explains what’s needed when it '
          'doesn’t.',
      'L’IA infonuagique est désactivée pour tous les assistants. Quand votre appareil a un '
          'modèle capable de répondre, l’assistant l’utilise, et une courte carte explique ce '
          'qu’il faut sinon.',
    ),
  ),
  _Change(
    '2026-11-28',
    [],
    Msg('Instant replies to the simple things', 'Des réponses instantanées aux choses simples'),
    Msg(
      'A greeting, a thank-you or a goodbye gets an answer at once, without waiting on a model. '
          'Anything that sounds like a crisis is still checked first.',
      'Une salutation, un merci ou un au revoir reçoit une réponse aussitôt, sans attendre un '
          'modèle. Tout ce qui ressemble à une crise est toujours vérifié d’abord.',
    ),
  ),
  _Change(
    '2026-11-28',
    [wellness, invest],
    Msg('Opens without a connection', 'S’ouvre sans connexion'),
    Msg(
      'After your first visit, the Wellness and Invest web apps open even when you’re offline.',
      'Après votre première visite, les applications Web Mieux-être et Placements s’ouvrent même '
          'hors ligne.',
    ),
  ),
  _Change(
    '2026-11-27',
    [],
    Msg('You decide what the assistant may do', 'Vous décidez de ce que l’assistant peut faire'),
    Msg(
      'Choose how much each assistant may do on its own. Every suggestion says why it was made, '
          'can wait until later, and can be undone. In Dutiva HR, an admin can set a limit for '
          'the whole organization.',
      'Choisissez ce que chaque assistant peut faire seul. Chaque suggestion dit pourquoi elle '
          'est faite, peut attendre à plus tard et peut être annulée. Dans Dutiva RH, un '
          'administrateur peut fixer une limite pour toute l’organisation.',
    ),
  ),
  _Change(
    '2026-11-26',
    [],
    Msg('Plans for every app', 'Des forfaits pour chaque application'),
    Msg(
      'The plans page lists the prices we plan for every app and the bundles. They’re an early '
          'preview: none is on sale yet.',
      'La page des forfaits présente les prix prévus pour chaque application et les ensembles. '
          'C’est un aperçu : aucun n’est encore en vente.',
    ),
  ),
  _Change(
    '2026-11-25',
    [library],
    Msg('A private library on your device', 'Une bibliothèque privée sur votre appareil'),
    Msg(
      'Dutiva Library opens at library.dutiva.ca/app: your documents, books, films, music and '
          'photos, each encrypted on your device before it’s kept.',
      'Dutiva Bibliothèque s’ouvre à library.dutiva.ca/app : vos documents, livres, films, '
          'musique et photos, chacun chiffré sur votre appareil avant d’être conservé.',
    ),
  ),
  _Change(
    '2026-11-24',
    [],
    Msg('Every app at its own address', 'Chaque application à sa propre adresse'),
    Msg(
      'Each app opens at /app on its own address: hr., careers., invest., wellness., press., '
          'ops. and sentinel.dutiva.ca.',
      'Chaque application s’ouvre à /app sur sa propre adresse : hr., careers., invest., '
          'wellness., press., ops. et sentinel.dutiva.ca.',
    ),
  ),
  _Change(
    '2026-11-22',
    [wellness],
    Msg('Mira in your browser', 'Mira dans votre navigateur'),
    Msg(
      'On a computer that can run it, Mira now thinks inside your browser, with a model kept on '
          'your device.',
      'Sur un ordinateur qui le permet, Mira réfléchit maintenant dans votre navigateur, avec un '
          'modèle gardé sur votre appareil.',
    ),
  ),
  _Change(
    '2026-11-21',
    [invest],
    Msg('Invest on the web', 'Placements sur le Web'),
    Msg(
      'Dutiva Invest opens as a web app at invest.dutiva.ca/app, with an app lock.',
      'Dutiva Placements s’ouvre comme application Web à invest.dutiva.ca/app, avec un verrou.',
    ),
  ),
  _Change(
    '2026-11-18',
    [wellness],
    Msg('The new Wellness app', 'La nouvelle application Mieux-être'),
    Msg(
      'Dutiva Wellness opens at wellness.dutiva.ca/app. You can install it, lock it, and turn on '
          'one quiet daily reminder.',
      'Dutiva Mieux-être s’ouvre à wellness.dutiva.ca/app. Vous pouvez l’installer, la '
          'verrouiller et activer un rappel quotidien discret.',
    ),
  ),
];

/// /whats-new: every change, newest first, with the apps it touches.
final changesPage = Page(
  path: const Msg('/whats-new', '/fr/nouveautes'),
  title: const Msg('What’s new | Dutiva', 'Nouveautés | Dutiva'),
  description: const Msg(
    'What changed across Dutiva’s apps, newest first, with dates.',
    'Ce qui a changé dans les applications Dutiva, du plus récent au plus ancien, avec les '
        'dates.',
  ),
  body: (l) {
    String apps(_Change c) => c.apps.isEmpty
        ? const Msg('Every app', 'Toutes les applications').of(l)
        : c.apps.map((p) => p.name.of(l)).join(', ');
    final items = changes
        .map(
          (c) =>
              '<li class="card"><p class="kicker"><time datetime="${c.date}">'
              '${longDay(c.date, l)}</time> · ${esc(apps(c))}</p>'
              '<h2>${esc(c.title.of(l))}</h2><p>${esc(c.body.of(l))}</p></li>',
        )
        .join('\n');
    return [
      hero(
        l: l,
        title: const Msg('What’s new', 'Nouveautés'),
        lead: [
          const Msg(
            'What changed across Dutiva’s apps, newest first.',
            'Ce qui a changé dans les applications Dutiva, du plus récent au plus ancien.',
          ),
          ?stageLine(Side.values.expand(listedFor).toSet()),
        ],
      ),
      '<section class="band"><div class="wrap narrow">\n<ol class="timeline">\n$items\n</ol>\n'
          '<p class="fine">${esc(const Msg('Dutiva Personnel keeps its own detailed log:', 'Dutiva Personnel tient aussi son propre journal détaillé :').of(l))} '
          '<a href="${const Msg('/changelog', '/fr/journal-des-modifications').of(l)}">${esc(const Msg('Personnel changelog', 'Journal des modifications de Personnel').of(l))}</a>.</p>\n'
          '</div></section>',
    ].join('\n');
  },
); // [FR self-authored]

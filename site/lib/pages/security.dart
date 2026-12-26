// Security and trust: how Dutiva's apps look after what people keep in
// them, in plain words. Every line here is something the platform does
// today (docs/wiki: Store and encryption, Carrying memories, Memory and AI;
// ADR-0002, ADR-0008, ADR-0030), or is marked as not done yet. Nothing on
// this page promises that nothing can go wrong (site_test.dart holds it to
// that).

import '../products.dart';
import '../site.dart';

/// Where a report goes: the security address (the contact page's), with a subject a filter can
/// find.
const securityReport = Msg(
  'mailto:security@dutiva.ca?subject=Security%20report',
  'mailto:security@dutiva.ca?subject=Signalement%20de%20s%C3%A9curit%C3%A9',
);

/// The page's standing line: no promise that nothing can go wrong.
const securityHonesty = Msg(
  'Nothing on this page promises that a breach can’t happen. It describes what our apps do '
      'today, so you can weigh it for yourself.',
  // [FR self-authored]
  'Rien sur cette page ne promet qu’une brèche est impossible. Elle décrit ce que nos '
      'applications font aujourd’hui, pour que vous puissiez en juger vous-même.',
);

/// One safeguard: what it is, and whether it is in place or still coming.
class _Guard {
  const _Guard(this.title, this.body, {this.done = true});
  final Msg title;
  final Msg body;
  final bool done;
}

const _inPlace = Msg('In place', 'En place'); // [FR self-authored]
const _coming = Msg('In progress', 'En cours'); // [FR self-authored]

String _guards(Lang l, List<_Guard> items) {
  final li = items
      .map(
        (g) =>
            '<li class="card guard">'
            '${chip(l, g.done ? _inPlace : _coming, g.done ? 'open' : 'early')}'
            '<h3>${esc(g.title.of(l))}</h3>'
            '<p>${esc(g.body.of(l))}</p></li>',
      )
      .join('\n');
  return '<ul class="cards guards">\n$li\n</ul>';
}

final securityPage = Page(
  path: const Msg('/security', '/fr/securite'),
  title: const Msg(
    'Security and trust | Dutiva',
    'Sécurité et confiance | Dutiva', // [FR self-authored]
  ),
  description: const Msg(
    'How Dutiva’s apps look after your information: encrypted on your device, a separate '
        'account for each app, an app lock, no AI keys in the apps and what we haven’t done yet.',
    // [FR self-authored]
    'Comment les applications Dutiva prennent soin de vos renseignements : chiffrés sur votre '
        'appareil, un compte distinct par application, un verrou, et ce qui reste à faire.',
  ),
  body: (l) => [
    hero(
      l: l,
      title: const Msg(
        'How Dutiva looks after your information',
        'Comment Dutiva prend soin de vos renseignements', // [FR self-authored]
      ),
      lead: const [
        Msg(
          'What our apps do with what you trust them with, what each one can and can’t see, '
              'and what we haven’t done yet, in plain words.',
          // [FR self-authored]
          'Ce que nos applications font de ce que vous leur confiez, ce que chacune peut voir '
              'ou non, et ce qui reste à faire, en mots simples.',
        ),
      ],
      actions:
          '${button(securityReport.of(l), const Msg('Report a security problem', 'Signaler un problème de sécurité').of(l), primary: true)}' // [FR self-authored]
          '${button(Chrome.privacyPath.of(l), Chrome.privacy.of(l))}',
    ),
    section(
      l,
      const Msg('On your device', 'Sur votre appareil'), // [FR self-authored]
      _guards(l, const [
        _Guard(
          Msg('Encrypted where it’s kept', 'Chiffré là où c’est gardé'), // [FR self-authored]
          Msg(
            'What an app keeps on your phone or computer sits in an encrypted database '
                '(SQLCipher, AES-256). Its key is made on your device and held by the device’s '
                'own key store: the Keychain on Apple devices, the Android Keystore, the '
                'keyring on Linux.',
            // [FR self-authored]
            'Ce qu’une application garde sur votre téléphone ou votre ordinateur se trouve dans '
                'une base de données chiffrée (SQLCipher, AES-256). Sa clé est créée sur votre '
                'appareil et gardée par le magasin de clés de l’appareil : le trousseau sur les '
                'appareils Apple, le Keystore d’Android, le trousseau de Linux.',
          ),
        ),
        _Guard(
          Msg('In your browser too', 'Dans votre navigateur aussi'), // [FR self-authored]
          Msg(
            'Dutiva Personnel, Carrières and Archive keep their copy in your browser encrypted the same '
                'way, under a key kept for that app’s own address alone.',
            // [FR self-authored]
            'Dutiva Personnel, Carrières et Archive gardent leur copie dans votre navigateur, '
                'chiffrée de la même façon, sous une clé réservée à l’adresse de cette '
                'application.',
          ),
        ),
        _Guard(
          Msg('Archive seals each file first', 'Archive scelle chaque fichier d’abord'),
          // [FR self-authored]
          Msg(
            'A file you add to Dutiva Archive is sealed on your device (XChaCha20-Poly1305) '
                'before it is kept or sent anywhere.',
            // [FR self-authored]
            'Un fichier ajouté à Dutiva Archive est scellé sur votre appareil '
                '(XChaCha20-Poly1305) avant d’être gardé ou envoyé où que ce soit.',
          ),
        ),
        _Guard(
          Msg('A new phone starts fresh', 'Un nouveau téléphone repart à neuf'),
          // [FR self-authored]
          Msg(
            'On Android, Dutiva’s apps are never backed up or moved to a new phone by the '
                'system, since their key never leaves the old one. You sign in on the new phone '
                'and what you synced comes back.',
            // [FR self-authored]
            'Sur Android, le système ne sauvegarde jamais les applications Dutiva et ne les '
                'transfère pas vers un nouveau téléphone, puisque leur clé ne quitte jamais '
                'l’ancien. Vous vous connectez sur le nouveau et ce que vous aviez synchronisé '
                'revient.',
          ),
        ),
      ]),
    ),
    section(
      l,
      const Msg('Each app kept apart', 'Chaque application à part'), // [FR self-authored]
      _guards(l, const [
        _Guard(
          Msg('One account for each app', 'Un compte par application'), // [FR self-authored]
          Msg(
            'Each app has its own sign-in and keeps its own data at our end. No sign-in, '
                'session or identifier is shared between apps, so who you are in one is never '
                'joined with who you are in another.',
            // [FR self-authored]
            'Chaque application a sa propre connexion et garde ses propres données chez nous. '
                'Aucune connexion, session ni identifiant n’est partagé entre les applications : '
                'qui vous êtes dans l’une n’est jamais relié à qui vous êtes dans une autre.',
          ),
        ),
        _Guard(
          Msg('You carry things between apps, not us', 'C’est vous qui transférez, pas nous'),
          // [FR self-authored]
          Msg(
            'Moving something from one app to another is your move: one item at a time, '
                'through your device’s share menu, shown to you in full first.',
            // [FR self-authored]
            'Faire passer quelque chose d’une application à une autre, c’est votre geste : un '
                'élément à la fois, par le menu de partage de votre appareil, montré en entier '
                'd’abord.',
          ),
        ),
        _Guard(
          Msg(
            'An employer sees none of your wellbeing',
            'L’employeur ne voit rien de votre mieux-être',
          ),
          // [FR self-authored]
          Msg(
            'An organization that offers its people Dutiva Santé never sees their '
                'check-ins, habits or journal entries.',
            // [FR self-authored]
            'Une organisation qui offre Dutiva Santé à son personnel ne voit jamais ses '
                'bilans, ses habitudes ni ses entrées de journal.',
          ),
        ),
        _Guard(
          Msg(
            'Shared model files, and nothing else',
            'Des fichiers de modèle partagés, rien d’autre',
          ),
          // [FR self-authored]
          Msg(
            'Two Dutiva apps on one device can share one copy of a public model file, so you '
                'download it once. The file is the same for everyone and holds nothing about '
                'you. Sharing does let one app see that another Dutiva app is on the device, '
                'so you can turn it off.',
            // [FR self-authored]
            'Deux applications Dutiva sur un même appareil peuvent partager une copie d’un '
                'fichier de modèle public, pour que vous le téléchargiez une seule fois. Le '
                'fichier est le même pour tout le monde et ne contient rien sur vous. Le partage '
                'laisse une application voir qu’une autre application Dutiva est sur l’appareil; '
                'vous pouvez donc le désactiver.',
          ),
        ),
      ]),
      tint: true,
    ),
    section(
      l,
      const Msg('The app lock', 'Le verrou'), // [FR self-authored]
      _guards(l, const [
        _Guard(
          Msg('On a phone', 'Sur un téléphone'), // [FR self-authored]
          Msg(
            'Turn it on and the app asks for Face ID, a fingerprint or your passcode each time '
                'it opens or comes back. Your device checks it; Dutiva never sees it.',
            // [FR self-authored]
            'Activez-le et l’application demande Face ID, une empreinte ou votre code chaque fois '
                'qu’elle s’ouvre ou revient à l’écran. Votre appareil vérifie; Dutiva ne voit '
                'jamais rien.',
          ),
        ),
        _Guard(
          Msg('In a browser', 'Dans un navigateur'), // [FR self-authored]
          Msg(
            'The lock is a passkey on your device (Windows Hello, Touch ID, a fingerprint). It '
                'covers the app on a shared or unattended computer, but it doesn’t yet seal what '
                'the browser keeps: someone using the browser’s developer tools could still '
                'reach it. Tying that key to your passkey is next.',
            // [FR self-authored]
            'Le verrou est une clé d’accès sur votre appareil (Windows Hello, Touch ID, une '
                'empreinte). Il couvre l’application sur un ordinateur partagé ou laissé sans '
                'surveillance, mais ne scelle pas encore ce que le navigateur garde : quelqu’un '
                'qui utilise les outils de développement du navigateur pourrait encore y accéder. '
                'Lier cette clé à votre clé d’accès est la prochaine étape.',
          ),
          done: false,
        ),
      ]),
    ),
    section(
      l,
      const Msg('The assistants and your words', 'Les assistants et vos mots'),
      // [FR self-authored]
      _guards(l, const [
        _Guard(
          Msg('No AI keys inside the apps', 'Aucune clé d’IA dans les applications'),
          // [FR self-authored]
          Msg(
            'An assistant reaches a model through Dutiva’s own server, or runs on your device. '
                'No app carries a key to an AI provider.',
            // [FR self-authored]
            'Un assistant joint un modèle par le serveur de Dutiva, ou fonctionne sur votre '
                'appareil. Aucune application ne contient de clé d’un fournisseur d’IA.',
          ),
        ),
        _Guard(
          Msg('Your own provider, your own key', 'Votre fournisseur, votre clé'),
          // [FR self-authored]
          Msg(
            'If you choose a provider of your own, the key you type stays in the app’s '
                'encrypted storage and goes only to that provider.',
            // [FR self-authored]
            'Si vous choisissez votre propre fournisseur, la clé que vous entrez reste dans le '
                'stockage chiffré de l’application et ne va qu’à ce fournisseur.',
          ),
        ),
        _Guard(
          Msg('Nothing kept until you confirm it', 'Rien n’est gardé sans votre accord'),
          // [FR self-authored]
          Msg(
            'Something an assistant suggests remembering stays a draft until you confirm it, '
                'and you can delete it any time.',
            // [FR self-authored]
            'Ce qu’un assistant propose de retenir reste une ébauche jusqu’à ce que vous le '
                'confirmiez, et vous pouvez le supprimer en tout temps.',
          ),
        ),
      ]),
      tint: true,
    ),
    section(
      l,
      const Msg('Where your data is kept', 'Où vos données sont conservées'), // [FR self-authored]
      _guards(l, const [
        _Guard(
          Msg('In Canada', 'Au Canada'),
          Msg(
            'Every Dutiva app that keeps your data on a server keeps it in a database in Canada: '
                'Dutiva Personnel and Carrières, Santé, Investissement, Communication, Gestion and Contrôle. Archive keeps '
                'your files on your device.',
            // [FR self-authored]
            'Chaque application Dutiva qui conserve vos données sur un serveur les garde dans '
                'une base de données au Canada : Dutiva Personnel et Carrières, Santé, '
                'Investissement, Communication, Gestion et Contrôle. Archive garde vos fichiers sur votre '
                'appareil.',
          ),
        ),
        _Guard(
          Msg('One app, everywhere', 'Une seule application, partout'),
          Msg(
            'Each app is the same app on phones, computers and the web, built on one shared '
                'core, so the protections on this page aren’t rebuilt for each device.',
            // [FR self-authored]
            'Chaque application est la même sur les téléphones, les ordinateurs et le Web, '
                'construite sur un seul noyau commun : les protections décrites ici ne sont pas '
                'refaites pour chaque appareil.',
          ),
        ),
      ]),
    ),
    section(
      l,
      const Msg('Laws and standards', 'Lois et normes'), // [FR self-authored]
      '${lines(l, const [Msg(
        'Every app, page and notice is written in English and French.',
        // [FR self-authored]
        'Chaque application, page et avis est rédigé en français et en anglais.',
      ), Msg(
        'Dutiva Personnel publishes how it meets Canada’s federal privacy law (PIPEDA) and Quebec’s '
            'Law 25, who processes data for it, and how it makes the app accessible.',
        // [FR self-authored]
        'Dutiva Personnel publie comment elle respecte la loi fédérale sur la protection des '
            'renseignements personnels (LPRPDE) et la Loi 25 du Québec, qui traite des données '
            'pour elle, et comment elle rend l’application accessible.',
      )])}\n'
      '<ul class="link-row">${[(const Msg('/legal/pipeda-compliance', '/fr/juridique/conformite-lprpde'), const Msg('PIPEDA statement', 'Déclaration LPRPDE')), (const Msg('/legal/quebec-law-25', '/fr/juridique/loi-25-quebec'), const Msg('Quebec Law 25', 'Loi 25 du Québec')), (const Msg('/legal/subprocessors', '/fr/juridique/sous-traitants'), const Msg('Subprocessors', 'Sous-traitants')), (const Msg('/legal/accessibility', '/fr/juridique/declaration-accessibilite'), const Msg('Accessibility statement', 'Déclaration d’accessibilité'))].map((e) => '<li><a href="${e.$1.of(l)}">${esc(e.$2.of(l))}</a></li>').join()}</ul>', // [FR self-authored]
      tint: true,
    ),
    section(
      l,
      const Msg('On the web', 'Sur le Web'), // [FR self-authored]
      '${lines(l, const [Msg(
        'Every connection to dutiva.ca and the apps uses HTTPS, and browsers are told never to '
            'use anything else.',
        // [FR self-authored]
        'Chaque connexion à dutiva.ca et aux applications passe par HTTPS, et les navigateurs '
            'reçoivent la consigne de ne jamais utiliser autre chose.',
      ), Msg(
        'Each app runs at its own address (hr.dutiva.ca, library.dutiva.ca and so on), so one '
            'app’s pages can’t read another’s storage.',
        // [FR self-authored]
        'Chaque application fonctionne à sa propre adresse (hr.dutiva.ca, library.dutiva.ca, '
            'etc.) : les pages d’une application ne peuvent pas lire le stockage d’une autre.',
      ), Msg(
        'The pages of Dutiva Personnel, Carrières and Archive run only scripts Dutiva serves itself, '
            'and can’t be shown inside another site.',
        // [FR self-authored]
        'Les pages de Dutiva Personnel, Carrières et Archive n’exécutent que des scripts servis '
            'par Dutiva, et ne peuvent pas être affichées dans un autre site.',
      ), Msg(
        'This site sets no cookies and runs no trackers.',
        'Ce site ne dépose aucun témoin et n’utilise aucun traceur.', // [FR self-authored]
      )])}\n'
      '<p class="links"><a href="${Chrome.privacyPath.of(l)}">${esc(Chrome.privacy.of(l))}</a></p>',
    ),
    section(
      l,
      const Msg('What we haven’t done yet', 'Ce qui reste à faire'), // [FR self-authored]
      '${lines(l, [const Msg(
        'No outside firm has audited or certified Dutiva’s security yet. When one has, it will '
            'be named here.',
        // [FR self-authored]
        'Aucune firme externe n’a encore audité ni certifié la sécurité de Dutiva. Quand ce '
            'sera fait, elle sera nommée ici.',
      ), ?stageLine(Side.values.expand(listedFor).toSet()), const Msg(
        'In a browser, the app lock covers the app but doesn’t yet seal its data (above).',
        // [FR self-authored]
        'Dans un navigateur, le verrou couvre l’application mais ne scelle pas encore ses '
            'données (ci-dessus).',
      )])}\n${notice(l, securityHonesty)}',
      tint: true,
    ),
    '''<section class="band closing">
<div class="wrap">
<h2>${esc(const Msg('Found a problem?', 'Vous avez trouvé un problème ?').of(l))}</h2>
<p>${esc(const Msg('If you think you’ve found a security problem in a Dutiva app or site, write to security@dutiva.ca with what you found and how to see it. Please give us a chance to fix it before you share it. We read every report.', 'Si vous croyez avoir trouvé un problème de sécurité dans une application ou un site Dutiva, écrivez à security@dutiva.ca en décrivant ce que vous avez trouvé et comment le voir. Laissez-nous le temps de le corriger avant de le rendre public. Nous lisons chaque signalement.').of(l))}</p>
<div class="actions">${button(securityReport.of(l), const Msg('Report a security problem', 'Signaler un problème de sécurité').of(l), primary: true)}</div>
</div>
</section>''', // [FR self-authored]
  ].join('\n'),
);

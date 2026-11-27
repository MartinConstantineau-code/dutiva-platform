// The home page (the ecosystem: every product, how they all work) and the
// site's own privacy notice.

import 'dart:convert';

import '../products.dart';
import '../site.dart';
import 'parts.dart';

/// One side's door on the home page: what it is for, its apps, the way in.
String _door(Lang l, Side side, Msg line) =>
    '''<li class="door">
<h2>${esc(side.label.of(l))}</h2>
<p class="door-line">${esc(line.of(l))}</p>
${appRows(l, listedFor(side).where((p) => side == Side.you || !p.offeredByOrganizations))}
<div class="actions">${button(side.path.of(l), Msg('Explore apps ${side.label.en.toLowerCase()}', 'Explorer les applications ${side.label.fr.toLowerCase()}').of(l), primary: true)}</div>
</li>'''; // [FR self-authored]

Page homePage(Map<String, String> assets) => Page(
  path: const Msg('/', '/fr'),
  serifTitles: true,
  title: const Msg(
    'Dutiva — Canadian apps for people and organizations, in English and French',
    'Dutiva — des applications canadiennes pour les personnes et les organisations',
  ), // [FR self-authored]
  description: const Msg(
    'Dutiva Canada Inc. makes apps in English and French. For organizations: HR compliance '
        'support today, with apps for press, operations and security checks in development. '
        'For you: wellbeing, your portfolio, your files and open roles.',
    // [FR self-authored]
    'Dutiva Canada Inc. conçoit des applications en français et en anglais. Pour les '
        'organisations : la conformité RH dès aujourd’hui, et d’autres outils en développement. '
        'Pour vous : mieux-être, portefeuille, fichiers et emplois.',
  ),
  jsonLd: (l) => jsonEncode({
    '@context': 'https://schema.org',
    '@type': 'Organization',
    'name': 'Dutiva Canada Inc.',
    'url': origin,
    'logo': '$origin${assets['marks/dutiva.webp']}',
    'email': 'support@dutiva.ca',
    'address': {'@type': 'PostalAddress', 'addressLocality': 'Ottawa', 'addressCountry': 'CA'},
  }),
  body: (l) => [
    '''<section class="hero hero-home">
<div class="wrap">
<p class="eyebrow">${esc(const Msg('Dutiva Canada Inc. · Ottawa · English and French', 'Dutiva Canada Inc. · Ottawa · français et anglais').of(l))}</p>
<h1>${esc(const Msg('Run your organization. Look after yourself.', 'Gérez votre organisation. Prenez soin de vous.').of(l))}</h1>
<p class="lead">${esc(const Msg('Dutiva makes Canadian apps in English and French: some for the organizations you run, some for you. Each app keeps its own account and its own data.', 'Dutiva conçoit des applications canadiennes en français et en anglais : certaines pour les organisations que vous dirigez, d’autres pour vous. Chaque application garde son propre compte et ses propres données.').of(l))}</p>
</div>
</section>''', // [FR self-authored]
    '''<section class="doors-band">
<div class="wrap">
<ul class="doors">
${_door(l, Side.you, const Msg('Keep a private record of how you’re doing, write down why you own your investments, keep your own files, and look for your next job.', 'Gardez une trace privée de comment vous allez, notez pourquoi vous détenez vos placements, gardez vos propres fichiers et cherchez votre prochain emploi.'))}
${_door(l, Side.organizations, const Msg('HR is open today: ask your questions and get the documents that go with them. Apps for press, operations and security checks are still being built, and you can try an early version of each.', 'Les RH sont ouvertes dès aujourd’hui : posez vos questions et obtenez les documents qui vont avec. Des applications pour la presse, les opérations et les vérifications de sécurité sont encore en construction, et vous pouvez essayer une première version de chacune.'))}
</ul>
</div>
</section>''', // [FR self-authored]
    section(
      l,
      const Msg('How the two sides fit together', 'Comment les deux côtés s’accordent'),
      cards(l, const [
        Card(
          Msg('Hiring and job hunting', 'Recruter et chercher un emploi'),
          Msg(
            'Employers post their roles from Dutiva’s HR workspace, and people looking for work '
                'find them on Dutiva Careers.',
            // [FR self-authored]
            'Les employeurs publient leurs postes depuis l’espace RH de Dutiva, et les gens qui '
                'cherchent un emploi les trouvent sur Dutiva Carrières.',
          ),
        ),
        Card(
          Msg('Wellness, through your employer', 'Mieux-être, offert par votre employeur'),
          Msg(
            'An organization can offer Dutiva Wellness to its people, but it never sees their '
                'check-ins, habits or journal entries.',
            // [FR self-authored]
            'Une organisation peut offrir Dutiva Mieux-être à son personnel, mais elle ne voit '
                'jamais ses bilans, ses habitudes ni ses entrées de journal.',
          ),
        ),
      ]),
    ), // [FR self-authored]
    section(
      l,
      const Msg('True of every Dutiva app', 'Vrai pour chaque application Dutiva'),
      cards(l, const [
        Card(
          Msg('English and French, everywhere', 'En français et en anglais, partout'),
          Msg(
            'Every screen and every message is written in both languages, so you can use the '
                'app in whichever you prefer.',
            // [FR self-authored]
            'Chaque écran et chaque message est rédigé dans les deux langues : utilisez '
                'l’application dans celle que vous préférez.',
          ),
        ),
        Card(
          Msg('Each app keeps to itself', 'Chaque application à part'),
          Msg(
            'Each app has its own sign-in and its own data, and no app reads another’s.',
            // [FR self-authored]
            'Chaque application a sa propre connexion et ses propres données, et aucune ne lit '
                'celles d’une autre.',
          ),
        ),
        Card(
          Msg('Made in Ottawa', 'Conçues à Ottawa'),
          Msg(
            'Dutiva Canada Inc. is a small company in Ottawa that builds its apps for people and '
                'organizations in Canada. If you have a question, write to support@dutiva.ca.',
            // [FR self-authored]
            'Dutiva Canada Inc. est une petite entreprise d’Ottawa qui conçoit ses applications '
                'pour les personnes et les organisations au Canada. Pour toute question, écrivez '
                'à support@dutiva.ca.',
          ),
        ),
      ]),
      tint: true,
    ), // [FR self-authored]
    section(
      l,
      const Msg('An assistant in every app', 'Un assistant dans chaque application'),
      assistants(l),
      intro: const Msg(
        'Each app has its own assistant. It can write a draft or point something out, and you '
            'decide what to do with it.',
        // [FR self-authored]
        'Chaque application a son assistant. Il peut rédiger une ébauche ou vous signaler '
            'quelque chose, et c’est vous qui décidez quoi en faire.',
      ),
    ),
    '''<section class="band closing">
<div class="wrap">
<h2>${esc(const Msg('Not sure where to start?', 'Vous ne savez pas par où commencer?').of(l))}</h2>
<p>${esc(const Msg('Tell us what you’re trying to do, and we’ll point you to the right app.', 'Dites-nous ce que vous voulez faire, et nous vous indiquerons la bonne application.').of(l))}</p>
<div class="actions">${button('mailto:support@dutiva.ca', const Msg('Write to support@dutiva.ca', 'Écrire à support@dutiva.ca').of(l), primary: true)}</div>
</div>
</section>''', // [FR self-authored]
  ].join('\n'),
);

final privacyPage = Page(
  path: const Msg('/privacy', '/fr/confidentialite'),
  title: const Msg(
    'Privacy on this site — Dutiva',
    'Confidentialité de ce site — Dutiva', // [FR self-authored]
  ),
  description: const Msg(
    'What dutiva.ca’s product pages collect: nothing. No forms, cookies or trackers.',
    // [FR self-authored]
    'Ce que les pages produits de dutiva.ca recueillent : rien. Aucun formulaire, témoin ni traceur.',
  ),
  body: (l) => [
    hero(
      l: l,
      title: Chrome.privacy,
      lead: const [
        Msg(
          'This notice covers the pages that present Dutiva’s apps. '
              'Each app has its own privacy notice, linked from its page.',
          // [FR self-authored]
          'Cet avis couvre les pages qui présentent les applications Dutiva. '
              'Chaque application a son propre avis de confidentialité, accessible depuis sa page.',
        ),
      ],
    ),
    section(
      l,
      const Msg('What this site collects', 'Ce que ce site recueille'), // [FR self-authored]
      lines(l, const [
        Msg(
          'No forms: the site asks you for nothing.',
          'Aucun formulaire : le site ne vous demande rien.',
        ), // [FR self-authored]
        Msg('No cookies.', 'Aucun témoin.'), // [FR self-authored]
        Msg(
          'One setting in your browser: if you choose light or dark, that choice is kept in '
              'your browser’s storage and never sent to us. Clearing your browser data removes it.',
          // [FR self-authored]
          'Un seul réglage dans votre navigateur : si vous choisissez le thème clair ou sombre, '
              'ce choix est gardé dans le stockage de votre navigateur et ne nous est jamais '
              'envoyé. Effacer les données de votre navigateur le supprime.',
        ),
        Msg(
          'No analytics, no advertising and no third-party scripts or fonts. The one script, '
              'served from this site, only switches the theme.',
          // [FR self-authored]
          'Aucune analytique, aucune publicité, aucun script ni police de tiers. Le seul '
              'script, servi par ce site, ne fait que changer le thème.',
        ),
        Msg(
          'Like any web server, our hosting provider may keep standard request logs, such as '
              'the address that asked and the page it asked for, to deliver and protect the site.',
          // [FR self-authored]
          'Comme tout serveur web, notre hébergeur peut conserver des journaux de requêtes '
              'courants, comme l’adresse qui a demandé et la page demandée, pour servir et '
              'protéger le site.',
        ),
      ]),
    ),
    section(
      l,
      const Msg('In the apps', 'Dans les applications'), // [FR self-authored]
      '<p>${esc(const Msg('How the apps themselves look after what you keep in them: ', 'Comment les applications elles-mêmes prennent soin de ce que vous y gardez : ').of(l))}' // [FR self-authored]
      '<a href="${Chrome.securityPath.of(l)}">${esc(Chrome.security.of(l))}</a>.</p>',
    ),
    section(
      l,
      Chrome.contact,
      '<p>${esc(const Msg('Questions about privacy? Write to ', 'Des questions sur la confidentialité ? Écrivez à ').of(l))}' // [FR self-authored]
      '<a href="mailto:support@dutiva.ca">support@dutiva.ca</a>.</p>',
    ),
  ].join('\n'),
);

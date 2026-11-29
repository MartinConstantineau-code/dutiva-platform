// The home page (the ecosystem: every product, how they all work) and the
// site's own privacy notice.

import 'dart:convert';

import '../site.dart';
import 'parts.dart';

/// One large door on the home page. The pictogram and chevron are SVG rather
/// than type, keeping the site's no-emoji rule.
String _homeDoor({
  required Lang l,
  required Msg label,
  required Msg line,
  required Msg to,
  required String icon,
  bool featured = false,
}) =>
    '''<li class="home-door${featured ? ' featured' : ''}"><a href="${to.of(l)}">
<span class="door-icon" aria-hidden="true">$icon</span>
<span class="door-copy"><strong>${esc(label.of(l))}</strong><small>${esc(line.of(l))}</small></span>
<svg class="door-chev" viewBox="0 0 24 24" width="24" height="24" aria-hidden="true"><path d="m9 6 6 6-6 6"/></svg>
</a></li>''';

const _briefcaseIcon =
    '<svg viewBox="0 0 24 24" width="26" height="26"><rect x="4" y="8" width="16" height="11" rx="2"/><path d="M9 8V6a2 2 0 0 1 2-2h2a2 2 0 0 1 2 2v2M4 13h16"/></svg>';
const _heartIcon =
    '<svg viewBox="0 0 24 24" width="26" height="26"><path d="M12 20s-7-4.5-9-9a5 5 0 0 1 9-3 5 5 0 0 1 9 3c-2 4.5-9 9-9 9z"/></svg>';

Page homePage(Map<String, String> assets) => Page(
  path: const Msg('/', '/fr'),
  serifTitles: true,
  title: const Msg(
    'Dutiva — Bilingual apps for work and life, made in Canada',
    // [FR self-authored]
    'Dutiva — Applications bilingues pour le travail et le quotidien, conçues au '
        'Canada',
  ),
  description: const Msg(
    'Run your organization and look after yourself: HR compliance for Canadian '
        'employers, and private apps for wellbeing, investing, your files and your next job.',
    // [FR self-authored]
    'Gérez votre organisation et prenez soin de vous : conformité RH pour les employeurs '
        'canadiens, et applications privées pour le mieux-être, les placements, vos fichiers et '
        'votre prochain emploi.',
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
<h1><span>${esc(const Msg('Run your organization.', 'Gérez votre organisation.').of(l))}</span><span class="accent">${esc(const Msg('Look after yourself.', 'Prenez soin de vous.').of(l))}</span></h1>
<p class="lead">${esc(const Msg('Canadian apps in English and French. Pick where to start.', 'Des applications canadiennes en français et en anglais. Choisissez où commencer.').of(l))}</p>
<ul class="home-doors">
${_homeDoor(l: l, label: const Msg('For your organization', 'Pour votre organisation'), line: const Msg('Stay compliant with Federal, Ontario, and Québec rules', 'Respectez les règles fédérales, ontariennes et québécoises'), to: Side.organizations.path, icon: _briefcaseIcon, featured: true)}
${_homeDoor(l: l, label: const Msg('For you', 'Pour vous'), line: const Msg('Private apps for your health, money, career and files', 'Des applications privées pour votre santé, votre argent, votre carrière et vos fichiers'), to: Side.you.path, icon: _heartIcon)}
</ul>
<p class="home-proof">${esc(const Msg.same('Ottawa, Canada · English · Français').of(l))}<br>${esc(const Msg('Separate account and data per app', 'Chaque application a son propre compte et ses propres données').of(l))}</p>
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

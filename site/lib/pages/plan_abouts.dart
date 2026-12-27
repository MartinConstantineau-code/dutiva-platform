// What each feature in a plan comparison is, and how it works: the words in
// the small box that opens from the ⓘ beside a feature's name (the founder,
// 2026-11-29). Grounded in each product's wiki, its ADRs, and HR's pricing
// footnotes and answers; every row of every table has one (site_test).
//
// The box is the browser's own popover (`popovertarget`): no script, so the
// site keeps its one script (AGENTS.md, rule 4).

import '../site.dart';

/// One feature's explanation: what it is, how it works, and, where a limit
/// or a count needs it, one more thing to know.
class About {
  const About(this.what, this.how, [this.note]);
  final Msg what;
  final Msg how;
  final Msg? note;
}

const _whatIs = Msg('What it is.', 'Ce que c’est.');
const _howWorks = Msg('How it works.', 'Comment ça marche.');
const _goodToKnow = Msg('Good to know.', 'Bon à savoir.');
const _close = Msg('Close', 'Fermer');
const _aboutLabel = Msg('About: ', 'À propos : ');

String _aboutTrigger(Lang l, String id, String name) {
  // The ⓘ stays with the name's last word, never alone on a line.
  final cut = name.lastIndexOf(' ');
  final lead = cut < 0 ? '' : name.substring(0, cut + 1);
  final last = cut < 0 ? name : name.substring(cut + 1);
  return '$lead<span class="nowrap">$last<button class="about-btn" popovertarget="$id" '
      'aria-label="${esc(_aboutLabel.of(l))}$name">i</button></span>';
}

String _aboutBox(Lang l, String id, String name, About a) {
  String part(Msg head, Msg body) =>
      '<p><strong>${esc(head.of(l))}</strong> ${esc(body.of(l))}</p>';
  return '<div id="$id" popover class="about" role="dialog" aria-labelledby="$id-t">'
      '<p class="about-title" id="$id-t">$name</p>'
      '${part(_whatIs, a.what)}${part(_howWorks, a.how)}'
      '${a.note == null ? '' : part(_goodToKnow, a.note!)}'
      '<button class="about-close" popovertarget="$id">${esc(_close.of(l))}</button></div>';
}

/// A row header's name, with its ⓘ and the box it opens.
String featureWithAbout(Lang l, String id, Msg label, About? a) {
  final name = esc(label.of(l));
  if (a == null) return name;
  return '${_aboutTrigger(l, id, name)}${_aboutBox(l, id, name, a)}';
} // [FR self-authored]

/// Renders each identical feature explanation once in a long catalogue. Every
/// row keeps its own button; rows with the same label and explanation target
/// the same browser-native popover. The boxes render once at page level rather
/// than inside one product's closed quick view.
class AboutRenderer {
  var _next = 0;
  final _ids = <String, String>{};
  final _boxes = <String>[];

  String get html => _boxes.join('\n');

  String feature(Lang l, Msg label, About? a) {
    final name = esc(label.of(l));
    if (a == null) return name;
    String text(Msg m) => '${m.en}\u0000${m.fr}';
    final key = [
      text(label),
      text(a.what),
      text(a.how),
      if (a.note != null) text(a.note!),
    ].join('\u0001');
    final existing = _ids[key];
    if (existing != null) return _aboutTrigger(l, existing, name);
    final id = 'about-shared-${_next++}';
    _ids[key] = id;
    _boxes.add(_aboutBox(l, id, name, a));
    return _aboutTrigger(l, id, name);
  }
}

// ------------------------------------------------------- shared by apps --

About _localAbout(String who) => About(
  Msg(
    'Use $who with a model that runs on your own device, or with a model you connect yourself.',
    'Utilisez $who avec un modèle qui roule sur votre appareil, ou avec un modèle que vous branchez vous-même.',
  ),
  Msg(
    'Choose where $who thinks in Settings: Dutiva, this device, or your own model. On your device or your own model, nothing goes through Dutiva’s servers.',
    'Choisissez où $who réfléchit dans les paramètres : Dutiva, cet appareil ou votre propre modèle. Sur votre appareil ou votre modèle, rien ne passe par les serveurs de Dutiva.',
  ),
  const Msg(
    'It costs us nothing, so it’s never counted, on any plan.',
    'Cela ne nous coûte rien : ce n’est jamais compté, quel que soit le forfait.',
  ),
);

About _serverAbout(String who, {required bool daily}) => About(
  Msg(
    daily
        ? 'Conversation turns with $who that run on Dutiva’s server, counted per day.'
        : 'Replies from $who that run on Dutiva’s server, counted per month.',
    daily
        ? 'Les échanges avec $who qui passent par le serveur de Dutiva, comptés par jour.'
        : 'Les réponses de $who qui passent par le serveur de Dutiva, comptées par mois.',
  ),
  Msg(
    daily
        ? 'When today’s are used up, $who says so and when they come back. Where your device can, it takes over in the meantime.'
        : 'The count starts fresh each month. When they’re used up, $who says so, and you can keep going on your device or your own model.',
    daily
        ? 'Quand ceux du jour sont épuisés, $who le dit et précise quand ils reviennent. Si votre appareil le peut, il prend le relais entre-temps.'
        : 'Le compte repart à zéro chaque mois. Une fois les réponses épuisées, $who le dit, et vous pouvez continuer sur votre appareil ou votre propre modèle.',
  ),
  const Msg('A crisis message is never counted.', 'Un message de crise n’est jamais compté.'),
);

About _ceilingAbout(String who) => About(
  Msg(
    'Owners and admins decide how much $who may do without asking, for everyone in the organization.',
    'Les propriétaires et les administrateurs décident de ce que $who peut faire sans demander, pour tout le monde dans l’organisation.',
  ),
  const Msg(
    'Each level is a setting: from reminding only, to also recording and organizing. Anything with consequences still waits for a person to confirm it.',
    'Chaque niveau est un paramètre : de simples rappels jusqu’à consigner et organiser. Tout ce qui a des conséquences attend encore qu’une personne le confirme.',
  ),
);

const _crisisAbout = About(
  Msg(
    'If a message reads like someone may be in crisis, the app answers with fixed words and a card to call or text 9-8-8, and 911 if someone else is in danger.',
    'Si un message laisse croire qu’une personne est en crise, l’application répond avec des mots fixes et une carte pour appeler ou texter le 9-8-8, et le 911 si quelqu’un d’autre est en danger.',
  ),
  Msg(
    'That message never reaches an AI model. It’s never counted, limited or charged for, on any plan.',
    'Ce message ne va jamais à un modèle d’IA. Il n’est jamais compté, limité ni facturé, quel que soit le forfait.',
  ),
);

const _helpAbout = About(
  Msg(
    'Write to Dutiva support in English or French, and get a written reply in the language you wrote in.',
    'Écrivez au soutien de Dutiva en français ou en anglais, et recevez une réponse écrite dans la langue de votre message.',
  ),
  Msg(
    'No account is needed to write. Each app also has its own help to check first.',
    'Aucun compte n’est nécessaire pour écrire. Chaque application a aussi sa propre aide à consulter d’abord.',
  ),
);

const _leaveAbout = About(
  Msg(
    'Take what you’ve put in the app with you, as a file you can open elsewhere, and delete your account.',
    'Emportez ce que vous avez mis dans l’application, dans un fichier que vous pouvez ouvrir ailleurs, et supprimez votre compte.',
  ),
  Msg(
    'Both are in Settings. Neither costs anything, on any plan, and neither needs a call to us.',
    'Les deux sont dans les paramètres. Ni l’un ni l’autre ne coûte quoi que ce soit, quel que soit le forfait, et aucun appel n’est nécessaire.',
  ),
);

const _membersAbout = About(
  Msg(
    'The people in your organization who can sign in to it.',
    'Les personnes de votre organisation qui peuvent s’y connecter.',
  ),
  Msg(
    'Invite them by email with a role. Owners and admins manage the team.',
    'Invitez-les par courriel avec un rôle. Les propriétaires et les administrateurs gèrent l’équipe.',
  ),
);

const _addOnPrice = Msg(
  'Its price is under the plans above.',
  'Son prix figure sous les forfaits ci-dessus.',
);

/// The rows every app with an assistant shares, by their English label.
Map<String, About> _assistant(String who, {bool daily = false, bool team = false}) => {
  '$who on your device or your own model': _localAbout(who),
  if (daily) '$who server turns': _serverAbout(who, daily: true),
  if (!daily) '$who server replies': _serverAbout(who, daily: false),
  if (team) 'Choose how far $who may go for your team': _ceilingAbout(who),
  'Crisis reply and the 9-8-8 card': _crisisAbout,
  'Written help in English or French': _helpAbout,
  'Export and deletion when you leave': _leaveAbout,
  'Export and deletion': _leaveAbout,
  'Members': _membersAbout,
};

/// The explanation for a product's row, by its English label.
About? aboutFor(String product, Msg label) => _abouts[product]?[label.en];

/// Every product's explanations, for the test that each row has one.
Map<String, Map<String, About>> get allAbouts => _abouts;

final _abouts = <String, Map<String, About>>{
  'press': {..._assistant('Paige', team: true), ..._press},
  'ops': {..._assistant('Helm', team: true), ..._ops},
  'sentinel': {..._assistant('Vigil', team: true), ..._sentinel},
  'wellness': {..._assistant('Mira', daily: true), ..._wellness},
  'invest': {..._assistant('Tally', daily: true), ..._invest},
  'economie': {..._assistant('Coach', daily: true), ..._economie},
  'intelligence': {..._assistant('Intelligence', daily: true), ..._intelligence},
  'library': {'Written help in English or French': _helpAbout, ..._library},
  'careers': {..._assistant('Claire'), ..._careers},
  'hr': _hr,
};

// --------------------------------------------------------------- Communication --

const _press = <String, About>{
  'Campaigns and editorial calendar': About(
    Msg(
      'Plan campaigns with their channel, goal, budget and dates, and see what’s coming up on a calendar.',
      'Planifiez des campagnes avec leur canal, leur objectif, leur budget et leurs dates, et voyez ce qui s’en vient dans un calendrier.',
    ),
    Msg(
      'The calendar shows a month at a time. Each item opens its record, where you change its dates.',
      'Le calendrier montre un mois à la fois. Chaque élément ouvre sa fiche, où vous changez ses dates.',
    ),
  ),
  'Content drafting and scheduling': About(
    Msg(
      'Write posts, articles and other content, each in English and French, with the date it goes out.',
      'Rédigez des publications, des articles et d’autres contenus, chacun en français et en anglais, avec sa date de parution.',
    ),
    Msg(
      'Paige can draft a piece in both languages for you. It’s saved only when you save it.',
      'Paige peut rédiger un contenu dans les deux langues pour vous. Il n’est enregistré que lorsque vous l’enregistrez.',
    ),
  ),
  'Bilingual releases': About(
    Msg(
      'Press releases written in English and French, side by side.',
      'Des communiqués rédigés en français et en anglais, côte à côte.',
    ),
    Msg(
      'A release can’t go to your newsroom until both languages are written, and it can’t be edited while it’s published. Take it out to edit it again.',
      'Un communiqué ne peut aller dans votre salle de presse que lorsque les deux langues sont rédigées, et il ne peut pas être modifié pendant qu’il est publié. Retirez-le pour le modifier.',
    ),
  ),
  'Media outlets, contacts and lists': About(
    Msg(
      'The outlets and journalists you work with, and named lists of contacts for a story or a beat.',
      'Les médias et les journalistes avec qui vous travaillez, et des listes nommées de contacts pour un sujet ou un secteur.',
    ),
    Msg(
      'A contact is on a list once, and comes off it with one tap.',
      'Un contact figure une seule fois sur une liste, et en sort d’un seul geste.',
    ),
  ),
  'Pitches handed to your own mail': About(
    Msg(
      'Write a pitch to a contact in Communication, then send it from your own email.',
      'Rédigez une proposition à un contact dans Communication, puis envoyez-la de votre propre courriel.',
    ),
    Msg(
      'Communication opens your mail app with the pitch filled in; Communication itself never sends. Mark it sent, then record how it went.',
      'Communication ouvre votre application de courriel avec la proposition remplie; Communication n’envoie jamais rien. Marquez-la comme envoyée, puis notez le résultat.',
    ),
  ),
  'Press kit assets': About(
    Msg(
      'Your boilerplate, fact sheets, logos and photos, kept in one place.',
      'Votre texte de présentation, vos fiches d’information, logos et photos, au même endroit.',
    ),
    Msg(
      'Showing an item in your newsroom is its own step, with its text in both languages. While it’s shown, it can’t be edited or deleted.',
      'Afficher un élément dans votre salle de presse est une étape en soi, avec son texte dans les deux langues. Tant qu’il est affiché, il ne peut être ni modifié ni supprimé.',
    ),
  ),
  'Interview and crisis briefs': About(
    Msg(
      'Interview prep, crisis language and coverage summaries, in English and French.',
      'Préparation d’entrevue, messages de crise et résumés de couverture, en français et en anglais.',
    ),
    Msg(
      'Write them yourself, or ask Paige for a draft that waits for your review.',
      'Rédigez-les vous-même, ou demandez à Paige une ébauche qui attend votre révision.',
    ),
  ),
  'Human approval before publishing or sending': About(
    Msg(
      'Nothing goes public or leaves your desk unless a person does it.',
      'Rien n’est rendu public ni ne quitte votre bureau sans qu’une personne le fasse.',
    ),
    Msg(
      'Publishing to the newsroom is a step you confirm, and pitches leave from your own mail. Paige’s suggestions wait in a review inbox until someone accepts or dismisses them.',
      'La publication dans la salle de presse est une étape que vous confirmez, et les propositions partent de votre propre courriel. Les suggestions de Paige attendent dans une boîte de révision jusqu’à ce qu’on les accepte ou les écarte.',
    ),
  ),
  'Active campaigns': About(
    Msg('Campaigns that are running now.', 'Les campagnes en cours.'),
    Msg(
      'Each campaign has a status. Only the active ones count toward the limit.',
      'Chaque campagne a un statut. Seules les campagnes actives comptent dans la limite.',
    ),
  ),
  'Public newsroom': About(
    Msg(
      'A public page for your organization, in the reader’s language, with your published releases, press kit and press contact.',
      'Une page publique pour votre organisation, dans la langue du lecteur, avec vos communiqués publiés, votre dossier de presse et votre contact de presse.',
    ),
    Msg(
      'Only what you choose to publish appears there. Owners and admins set the press contact email.',
      'Seul ce que vous choisissez de publier y paraît. Les propriétaires et les administrateurs choisissent le courriel du contact de presse.',
    ),
  ),
  'Coverage log and feeds': About(
    Msg(
      'A log of the coverage you get: headline, outlet, link, date and tone. Plus public news feeds you want read for you.',
      'Un journal de la couverture que vous obtenez : titre, média, lien, date et ton. Et des fils de nouvelles publics à lire pour vous.',
    ),
    Msg(
      'Paste a link, and Paige can fill in the details and suggest a tone you can accept. The sweep reads your feeds.',
      'Collez un lien, et Paige peut remplir les détails et suggérer un ton que vous pouvez accepter. La veille lit vos fils.',
    ),
  ),
  'Search keywords and AI answers you track': About(
    Msg(
      'Follow where you rank in search for chosen keywords, and whether AI assistants mention you for chosen questions.',
      'Suivez votre rang dans les recherches pour des mots-clés choisis, et si les assistants d’IA vous mentionnent pour des questions choisies.',
    ),
    Msg(
      'A rank moves only when a person checks it. The sweep’s AI-answer checks are kept apart from your own spot-checks.',
      'Un rang ne change que lorsqu’une personne le vérifie. Les vérifications de la veille sont gardées à part de vos vérifications ponctuelles.',
    ),
    Msg(
      'One AI answer is one reading, not a verdict.',
      'Une réponse d’IA est une lecture, pas un verdict.',
    ),
  ),
  'Coverage sweep': About(
    Msg(
      'An automatic run that reads your feeds and checks the AI-answer questions you track.',
      'Un passage automatique qui lit vos fils et vérifie les questions d’IA que vous suivez.',
    ),
    Msg(
      'How often it runs depends on your plan. The desk shows when it last ran and what it found, and you can ask it to run now.',
      'Sa fréquence dépend de votre forfait. Le bureau montre son dernier passage et ce qu’il a trouvé, et vous pouvez le lancer maintenant.',
    ),
  ),
  'Period reports and review roles': About(
    Msg(
      'Reports on your coverage and published content over a period, and roles for the people who review work before it goes out.',
      'Des rapports sur votre couverture et vos contenus publiés pour une période, et des rôles pour les personnes qui révisent le travail avant sa sortie.',
    ),
    Msg(
      'A report is arithmetic over what your desk recorded. Paige can write its opening paragraph, and you can copy it as Markdown.',
      'Un rapport est un calcul sur ce que votre bureau a consigné. Paige peut en rédiger le premier paragraphe, et vous pouvez le copier en Markdown.',
    ),
  ),
  'Newsroom on your own domain': About(
    Msg(
      'Your public newsroom at an address on your own domain.',
      'Votre salle de presse publique à une adresse de votre propre domaine.',
    ),
    Msg(
      'On the other plans, the newsroom lives at its Dutiva address.',
      'Sur les autres forfaits, la salle de presse est à son adresse Dutiva.',
    ),
  ),
  'Drafts and proposals you review first': About(
    Msg(
      'Paige drafts content, releases, pitches and briefs, and proposes changes to your desk.',
      'Paige rédige des contenus, des communiqués, des propositions et des notes, et propose des changements à votre bureau.',
    ),
    Msg(
      'A draft is saved only by you. A proposal waits in the review inbox until someone accepts or dismisses it.',
      'Une ébauche n’est enregistrée que par vous. Une proposition attend dans la boîte de révision jusqu’à ce qu’on l’accepte ou l’écarte.',
    ),
  ),
}; // [FR self-authored]

// ----------------------------------------------------------------- Gestion --

const _ops = <String, About>{
  'Minutes, resolutions and registers': About(
    Msg(
      'Each entity’s governance records: the minute book, decisions, directors and officers, and shareholders.',
      'Les registres de gouvernance de chaque entité : le livre des procès-verbaux, les décisions, les administrateurs et dirigeants, et les actionnaires.',
    ),
    Msg(
      'Only members with the governance module see them. A minute records what was decided; it certifies nothing.',
      'Seuls les membres qui ont le module de gouvernance les voient. Un procès-verbal consigne ce qui a été décidé; il ne certifie rien.',
    ),
  ),
  'Entity registry and ownership tree': About(
    Msg(
      'Every company and party in your group, and who holds how much of what.',
      'Chaque société et partie de votre groupe, et qui détient quelle part de quoi.',
    ),
    Msg(
      'It’s shown as a tree of holdings. Gestion refuses a loop, so no company can end up owning itself.',
      'Le tout s’affiche en arbre de détention. Gestion refuse les boucles : aucune société ne peut finir par se détenir elle-même.',
    ),
  ),
  'Accounts, deals and capital calls': About(
    Msg(
      'Each entity’s finances: accounts with their balances and movements, deals by stage, and commitments with their capital calls.',
      'Les finances de chaque entité : les comptes avec leurs soldes et mouvements, les transactions par étape, et les engagements avec leurs appels de capital.',
    ),
    Msg(
      'You record what happened; your books stay where they are. Capital received can never pass what was committed.',
      'Vous consignez ce qui s’est passé; vos livres restent où ils sont. Le capital reçu ne peut jamais dépasser ce qui a été engagé.',
    ),
  ),
  'Filings coming due, marked when filed': About(
    Msg(
      'Each entity’s filings and their due dates. Those due within 30 days show on Home.',
      'Les dépôts de chaque entité et leurs échéances. Ceux qui sont dus dans les 30 jours paraissent à l’accueil.',
    ),
    Msg(
      'A filing’s status follows its due date on its own. Record it as filed with the day it happened, or take the mark back if it was a mistake.',
      'Le statut d’un dépôt suit son échéance de lui-même. Indiquez-le comme fait avec la date, ou retirez la mention en cas d’erreur.',
    ),
  ),
  'Commitments and recurring tasks': About(
    Msg(
      'Tasks for you and your team, including ones that repeat every so many days, weeks, months or years.',
      'Des tâches pour vous et votre équipe, y compris celles qui reviennent tous les tant de jours, semaines, mois ou années.',
    ),
    Msg(
      'Late tasks are marked. Your tasks due today and late show on Home.',
      'Les tâches en retard sont signalées. Vos tâches du jour et en retard paraissent à l’accueil.',
    ),
  ),
  'Relationships and work records': About(
    Msg(
      'Your pipeline of companies, contacts and opportunities, with each activity and the correspondence log.',
      'Votre suivi des sociétés, contacts et occasions, avec chaque activité et le journal de correspondance.',
    ),
    Msg(
      'Filter by stage. Won and lost stay in the record, and merging a duplicate contact keeps its history.',
      'Filtrez par étape. Les occasions gagnées et perdues restent au dossier, et fusionner un contact en double garde son historique.',
    ),
  ),
  'Documents with versions and a knowledge base': About(
    Msg(
      'Documents in folders, with tags and versions, plus a knowledge base of procedures, references and notes in English and French.',
      'Des documents dans des dossiers, avec étiquettes et versions, et une base de connaissances de procédures, de références et de notes en français et en anglais.',
    ),
    Msg(
      'Each version is kept as written and never changed. Knowledge entries show when someone last reviewed them.',
      'Chaque version est gardée telle quelle et jamais modifiée. Les fiches de connaissances indiquent quand on les a révisées la dernière fois.',
    ),
  ),
  'Drafts handed to your own mail': About(
    Msg(
      'Write a message to a contact in Gestion, then send it from your own email.',
      'Rédigez un message à un contact dans Gestion, puis envoyez-le de votre propre courriel.',
    ),
    Msg(
      'Gestion opens your mail app with the draft filled in and never sends anything itself. It’s recorded as sent only when you say you sent it.',
      'Gestion ouvre votre application de courriel avec l’ébauche remplie et n’envoie jamais rien. Il n’est noté comme envoyé que lorsque vous le dites.',
    ),
  ),
  'Workflow runs and approvals': About(
    Msg(
      'Repeatable workflows whose steps become tasks, and approvals decided by a manager.',
      'Des flux répétables dont les étapes deviennent des tâches, et des approbations décidées par un gestionnaire.',
    ),
    Msg(
      'A running workflow starts on its schedule, or now if you ask, and each run is kept. A request needs a manager or above, never the person who asked.',
      'Un flux actif démarre selon son horaire, ou maintenant si vous le demandez, et chaque exécution est gardée. Une demande exige un gestionnaire ou plus, jamais la personne qui l’a faite.',
    ),
  ),
  'Human confirmation before consequential acts': About(
    Msg(
      'Helm can suggest and prepare, but anything with consequences waits for a person.',
      'Helm peut suggérer et préparer, mais tout ce qui a des conséquences attend une personne.',
    ),
    Msg(
      'Helm’s proposals wait on Home, under Waiting for your confirm, until someone accepts them.',
      'Les propositions de Helm attendent à l’accueil, sous En attente de votre confirmation, jusqu’à ce qu’on les accepte.',
    ),
  ),
  'Entities': About(
    Msg(
      'The companies, trusts and other entities you manage in Gestion.',
      'Les sociétés, fiducies et autres entités que vous gérez dans Gestion.',
    ),
    Msg(
      'On Growth and Professional, you can add entities beyond the limit.',
      'Sur Growth et Professional, vous pouvez ajouter des entités au-delà de la limite.',
    ),
  ),
  'Extra entity add-on': About(
    Msg(
      'One more entity beyond your plan’s limit.',
      'Une entité de plus au-delà de la limite de votre forfait.',
    ),
    Msg(
      'Available on Growth and Professional, monthly or yearly.',
      'Offert sur Growth et Professional, au mois ou à l’année.',
    ),
    _addOnPrice,
  ),
  'Owner, admin and member roles': About(
    Msg(
      'Each person has a role that decides what they can see and change.',
      'Chaque personne a un rôle qui détermine ce qu’elle peut voir et modifier.',
    ),
    Msg(
      'Owners and admins manage the team, invitations and the organization’s settings.',
      'Les propriétaires et les administrateurs gèrent l’équipe, les invitations et les paramètres de l’organisation.',
    ),
  ),
  'Consultant roles with granted modules': About(
    Msg(
      'Give an outside consultant access to only the modules they need, for a set time.',
      'Donnez à un consultant externe l’accès aux seuls modules dont il a besoin, pour une période fixe.',
    ),
    Msg(
      'Owners and admins set the modules and the access window together. The consultant sees nothing else.',
      'Les propriétaires et les administrateurs choisissent les modules et la période d’accès ensemble. Le consultant ne voit rien d’autre.',
    ),
  ),
  'The audit trail': About(
    Msg(
      'A record of who did what in your organization.',
      'Un registre de qui a fait quoi dans votre organisation.',
    ),
    Msg(
      'Owners and admins read it in Settings.',
      'Les propriétaires et les administrateurs le consultent dans les paramètres.',
    ),
  ),
}; // [FR self-authored]

// ------------------------------------------------------------- Contrôle --

const _sentinel = <String, About>{
  'Verified assets': About(
    Msg(
      'Domains, servers and services you’ve proven are yours.',
      'Les domaines, serveurs et services dont vous avez prouvé qu’ils sont à vous.',
    ),
    Msg(
      'Prove one with a DNS TXT record or a file challenge, then Contrôle can watch it.',
      'Prouvez-le avec un enregistrement DNS TXT ou un fichier de vérification, puis Contrôle peut le surveiller.',
    ),
  ),
  'Passive DNS, certificate and header checks': About(
    Msg(
      'Checks that only look at public information: DNS answers, certificates and security headers.',
      'Des vérifications qui ne regardent que l’information publique : réponses DNS, certificats et en-têtes de sécurité.',
    ),
    Msg(
      'They see only what any visitor could see, and they run on your sweep’s schedule.',
      'Elles ne voient que ce que tout visiteur pourrait voir, et roulent selon l’horaire de votre balayage.',
    ),
  ),
  'Findings, triage and review queue': About(
    Msg(
      'Each problem the checks find, with its evidence, worst first.',
      'Chaque problème trouvé par les vérifications, avec sa preuve, du plus grave au moins grave.',
    ),
    Msg(
      'Acknowledge or dismiss each one with a note. Vigil’s proposals wait in a review inbox until someone accepts them.',
      'Prenez acte de chacun ou écartez-le avec une note. Les propositions de Vigil attendent dans une boîte de révision jusqu’à ce qu’on les accepte.',
    ),
  ),
  'Posture mark and its last 30 readings': About(
    Msg(
      'One overall mark for your estate, with the change since the last one.',
      'Une note globale pour votre parc, avec l’écart depuis la précédente.',
    ),
    Msg(
      'Standing shows your last 30 marks and the four parts the latest is made of.',
      'L’onglet Bilan montre vos 30 dernières notes et les quatre parties de la plus récente.',
    ),
  ),
  'Threat intel tied to your findings': About(
    Msg(
      'Security advisories that touch your assets, shown before the general feed.',
      'Les avis de sécurité qui touchent vos actifs, affichés avant le fil général.',
    ),
    Msg(
      'Each shows the assets it touches. Items known to be exploited are flagged.',
      'Chacun indique les actifs touchés. Ceux que l’on sait exploités sont signalés.',
    ),
  ),
  'Accepted risks, with a reason and an end date': About(
    Msg(
      'When you decide to live with a finding, record why.',
      'Quand vous décidez de vivre avec un constat, notez pourquoi.',
    ),
    Msg(
      'Owners and admins accept a risk with a reason and a date within a year, and can revoke it.',
      'Les propriétaires et les administrateurs acceptent un risque avec une raison et une date dans l’année, et peuvent le révoquer.',
    ),
  ),
  'Import a scan you ran yourself (nmap)': About(
    Msg(
      'Bring in the results of an nmap scan your organization ran itself.',
      'Importez les résultats d’un balayage nmap que votre organisation a fait elle-même.',
    ),
    Msg(
      'Import its XML report from the Estate tab.',
      'Importez son rapport XML depuis l’onglet Parc.',
    ),
  ),
  'Verification required before active probes': About(
    Msg(
      'Contrôle only probes an asset after you’ve proven it’s yours.',
      'Contrôle ne sonde un actif qu’après que vous avez prouvé qu’il est à vous.',
    ),
    Msg(
      'A probe against an unproven or private address is refused, and the refusal is logged.',
      'Une sonde vers une adresse non prouvée ou privée est refusée, et le refus est consigné.',
    ),
  ),
  'Read-only checks, never remediation': About(
    Msg(
      'Contrôle looks and reports; it never changes your systems.',
      'Contrôle observe et rapporte; il ne modifie jamais vos systèmes.',
    ),
    Msg(
      'Fixing a finding is yours to do. Contrôle checks again and closes it once it’s gone.',
      'Corriger un constat vous revient. Contrôle vérifie de nouveau et le ferme une fois réglé.',
    ),
  ),
  'Sweep frequency': About(
    Msg(
      'How often Contrôle runs your checks on its own.',
      'La fréquence à laquelle Contrôle lance vos vérifications de lui-même.',
    ),
    Msg(
      'Watch shows when the sweep last ran, and Run the checks starts one now.',
      'L’onglet Veille montre le dernier balayage, et Lancer les vérifications en démarre un maintenant.',
    ),
  ),
  'Port scans on proven addresses': About(
    Msg(
      'A scan of which ports answer on a server address you’ve proven.',
      'Un balayage des ports qui répondent sur une adresse de serveur que vous avez prouvée.',
    ),
    Msg(
      'It’s an active probe, so an owner or admin turns it on, and it runs only against proven addresses.',
      'C’est une sonde active : un propriétaire ou un administrateur l’active, et elle ne vise que des adresses prouvées.',
    ),
  ),
  'Matched advisories': About(
    Msg(
      'Public security advisories matched to the products and vendors you watch.',
      'Des avis de sécurité publics associés aux produits et fournisseurs que vous surveillez.',
    ),
    Msg(
      'Add products, vendors and keywords to your watch list, and matches show up for you.',
      'Ajoutez des produits, fournisseurs et mots-clés à votre liste de surveillance, et les correspondances s’affichent.',
    ),
  ),
  'Compliance ledger, attestations and exports': About(
    Msg(
      'Your controls under a framework, such as CyberSecure Canada, each with its state and who owns it.',
      'Vos contrôles selon un cadre, comme CyberSécuritaire Canada, chacun avec son état et son responsable.',
    ),
    Msg(
      'Owners and admins assess the controls; members read them. An attestation lasts 90 days at most, and you can export it.',
      'Les propriétaires et les administrateurs évaluent les contrôles; les membres les consultent. Une attestation dure 90 jours au plus, et vous pouvez l’exporter.',
    ),
  ),
  '10-asset add-on': About(
    Msg(
      'Ten more verified assets beyond your plan’s limit.',
      'Dix actifs vérifiés de plus au-delà de la limite de votre forfait.',
    ),
    Msg(
      'Available on any paid plan, monthly or yearly.',
      'Offert sur tout forfait payant, au mois ou à l’année.',
    ),
    _addOnPrice,
  ),
  'Every probe and refusal logged': About(
    Msg(
      'Each probe Contrôle runs, and each one it refuses, is written to the asset’s probe log.',
      'Chaque sonde que Contrôle lance, et chaque sonde qu’il refuse, est inscrite au journal de l’actif.',
    ),
    Msg(
      'Open the asset to see exactly what was checked, and when.',
      'Ouvrez l’actif pour voir exactement ce qui a été vérifié, et quand.',
    ),
  ),
}; // [FR self-authored]

// ------------------------------------------------------------- Santé --

const _wellness = <String, About>{
  'Check-ins, habits and journal': About(
    Msg(
      'A short daily check-in (how you’re arriving, a prompt and a note), small daily habits, and your journal.',
      'Un court bilan quotidien (votre état, une question et une note), de petites habitudes, et votre journal.',
    ),
    Msg(
      'They’re yours. Mira reads only what you let her, and you choose who sees each part of your story.',
      'Ils sont à vous. Mira ne lit que ce que vous lui permettez, et vous choisissez qui voit chaque partie de votre histoire.',
    ),
  ),
  'Exercises, pauses and paths': About(
    Msg(
      'Guided practices one step at a time, quick pauses like a slow breathing minute, and paths that string practices together.',
      'Des pratiques guidées une étape à la fois, des pauses rapides comme une minute de respiration lente, et des parcours qui enchaînent les pratiques.',
    ),
    Msg(
      'Mira may suggest one, but only you start it. A pause is never stored.',
      'Mira peut en suggérer une, mais vous seul la démarrez. Une pause n’est jamais enregistrée.',
    ),
  ),
  'Trends and patterns, not verdicts': About(
    Msg(
      'Your mood chart, your milestones, and the patterns Mira notices over time.',
      'Votre courbe d’humeur, vos jalons et les motifs que Mira remarque avec le temps.',
    ),
    Msg(
      'They describe; they don’t diagnose. Each part has its own switch for who can see it.',
      'Ils décrivent; ils ne posent pas de diagnostic. Chaque partie a son propre interrupteur de visibilité.',
    ),
  ),
  'A private face and handle': About(
    Msg(
      'Two sides of you: a private one only you see, and a handle, the only name others in the community see.',
      'Deux côtés de vous : un côté privé que vous seul voyez, et un pseudonyme, le seul nom que les autres voient dans la communauté.',
    ),
    Msg(
      'Your private side never appears in the community.',
      'Votre côté privé n’apparaît jamais dans la communauté.',
    ),
  ),
  'Home, Talk, Story and You': About(
    Msg(
      'The app’s four places: Home for today and the community, Talk for Mira and notes, Story for your private record, You for your settings and data.',
      'Les quatre lieux de l’application : Accueil pour aujourd’hui et la communauté, Parler pour Mira et les notes, Histoire pour votre dossier privé, Vous pour vos paramètres et vos données.',
    ),
    Msg(
      'Each place keeps where you were as you move between them.',
      'Chaque lieu garde votre position pendant que vous passez de l’un à l’autre.',
    ),
  ),
  'Moderated community': About(
    Msg(
      'Rooms to share in with others, under community rules.',
      'Des salons où partager avec d’autres, selon des règles communautaires.',
    ),
    Msg(
      'Every post is checked before it appears. If one is held or refused, you see why. You can report posts and delete your own.',
      'Chaque publication est vérifiée avant de paraître. Si l’une est retenue ou refusée, vous voyez pourquoi. Vous pouvez signaler des publications et supprimer les vôtres.',
    ),
  ),
  'Crisis check and the 9-8-8 card': About(
    Msg(
      'If something you write suggests you may be in crisis, Santé shows fixed words of support and the 9-8-8 line.',
      'Si ce que vous écrivez laisse croire que vous êtes en crise, Santé affiche des mots de soutien fixes et la ligne 9-8-8.',
    ),
    Msg(
      'The check runs on your device and never waits on the network. It’s never counted or charged for.',
      'La vérification roule sur votre appareil et n’attend jamais le réseau. Elle n’est jamais comptée ni facturée.',
    ),
  ),
  'Deep knowledge': About(
    Msg(
      'Replies from Mira that draw on a library of sources.',
      'Des réponses de Mira qui s’appuient sur une bibliothèque de sources.',
    ),
    Msg(
      'When a reply uses it, its sources are listed under the reply.',
      'Quand une réponse s’en sert, ses sources sont indiquées sous la réponse.',
    ),
  ),
  'Encrypted backup across your devices': About(
    Msg(
      'An encrypted backup of your Santé record, kept with Dutiva so it follows you to your other devices.',
      'Une sauvegarde chiffrée de votre dossier Santé, gardée chez Dutiva pour vous suivre sur vos autres appareils.',
    ),
    Msg(
      'Sign in on another device, and your record comes with you.',
      'Connectez-vous sur un autre appareil, et votre dossier vous suit.',
    ),
  ),
}; // [FR self-authored]

// --------------------------------------------------------------- Invest --

const _invest = <String, About>{
  'Unlimited holdings and accounts': About(
    Msg(
      'Add every account and holding you have. There’s no cap.',
      'Ajoutez tous vos comptes et placements. Il n’y a pas de plafond.',
    ),
    Msg(
      'Your whole portfolio sits in one place, on any plan.',
      'Tout votre portefeuille au même endroit, quel que soit le forfait.',
    ),
  ),
  'TFSA, RRSP, FHSA, LIRA and non-registered accounts': About(
    Msg(
      'The Canadian account types, each with its own rules.',
      'Les types de comptes canadiens, chacun avec ses propres règles.',
    ),
    Msg(
      'Your Charter knows each account’s job and its rules: for example, a LIRA is locked until retirement.',
      'Votre Charte connaît le rôle de chaque compte et ses règles : par exemple, un CRI est immobilisé jusqu’à la retraite.',
    ),
  ),
  'Portfolio ledger, cash and positions': About(
    Msg(
      'Your portfolio’s value and holdings, and a cash ledger for each account.',
      'La valeur et les placements de votre portefeuille, et un registre de liquidités pour chaque compte.',
    ),
    Msg(
      'You record cash moved elsewhere. Dutiva doesn’t hold or move your money.',
      'Vous consignez l’argent déplacé ailleurs. Dutiva ne détient ni ne déplace votre argent.',
    ),
  ),
  'Investment Charter and goals': About(
    Msg(
      'Your written plan for how you invest, in ten articles, plus your goals.',
      'Votre plan écrit de placement, en dix articles, et vos objectifs.',
    ),
    Msg(
      'You sign it. It sets your rules and a pause for hard moments, and it comes back once a year for review.',
      'Vous la signez. Elle fixe vos règles et une pause pour les moments difficiles, et revient une fois par année pour révision.',
    ),
  ),
  'Check-ups against your reasons': About(
    Msg(
      'For each holding, the reason you own it, checked over time.',
      'Pour chaque placement, la raison pour laquelle vous le détenez, vérifiée avec le temps.',
    ),
    Msg(
      'Each check-up shows whether anything you set has been reached, with what needs a look first at the top.',
      'Chaque bilan montre si une condition que vous avez fixée est atteinte, avec ce qui demande un coup d’œil en premier.',
    ),
  ),
  'Business checks: deal-breakers and early warnings': About(
    Msg(
      'Questions about each company that would change your mind: deal-breakers and early warnings.',
      'Des questions sur chaque entreprise qui vous feraient changer d’avis : critères éliminatoires et signes avant-coureurs.',
    ),
    Msg(
      'When one is due, answer Yes, No or Not sure yet. A reached deal-breaker shows the day to decide by.',
      'Quand l’une est due, répondez Oui, Non ou Pas encore sûr. Un critère éliminatoire atteint indique la date limite pour décider.',
    ),
  ),
  'A money check-in, with amounts hidden on hard days': About(
    Msg(
      'A daily question: how do you feel about money today?',
      'Une question quotidienne : comment vous sentez-vous par rapport à l’argent aujourd’hui ?',
    ),
    Msg(
      'Answer anxious, and amounts are hidden for the day, with nothing needing a decision. You can also hide dollar amounts every day.',
      'Répondez anxieux, et les montants sont masqués pour la journée, sans décision à prendre. Vous pouvez aussi masquer les montants tous les jours.',
    ),
  ),
  'Draft orders you review; nothing executes itself': About(
    Msg(
      'Draft a trade, then sleep on it, approve it or cancel it.',
      'Préparez une opération, puis prenez le temps d’y réfléchir, approuvez-la ou annulez-la.',
    ),
    Msg(
      'Investissement never trades for you. You make the trade with your broker, then record it here.',
      'Investissement ne fait jamais d’opération pour vous. Vous la faites chez votre courtier, puis la consignez ici.',
    ),
  ),
  'Watchlist': About(
    Msg(
      'Companies and funds you’re following but don’t own.',
      'Les entreprises et les fonds que vous suivez sans les détenir.',
    ),
    Msg(
      'Each shows its last price. Swipe one away to stop following it.',
      'Chacun affiche son dernier prix. Balayez-le pour cesser de le suivre.',
    ),
  ),
  'Full daily headlines': About(
    Msg(
      'The day’s headlines about what you own, in full.',
      'Les manchettes du jour sur ce que vous détenez, au complet.',
    ),
    Msg(
      'Each opens in your browser, and you can mute any source. On a day you said money feels anxious, they stay out of view.',
      'Chacune s’ouvre dans votre navigateur, et vous pouvez masquer n’importe quelle source. Un jour où l’argent vous rend anxieux, elles restent hors de vue.',
    ),
  ),
  'Active alerts': About(
    Msg(
      'Rules you set that alert you when they’re met.',
      'Des règles que vous fixez et qui vous alertent lorsqu’elles sont remplies.',
    ),
    Msg(
      'Up to 50 can be active at once. Dismiss an alert once you’ve seen it.',
      'Jusqu’à 50 peuvent être actives à la fois. Écartez une alerte une fois vue.',
    ),
  ),
  'Explanations in plain language, not advice': About(
    Msg(
      'Tally explains your numbers and your plan in plain words.',
      'Tally explique vos chiffres et votre plan en mots simples.',
    ),
    Msg(
      'It doesn’t tell you what to buy or sell. Decisions stay yours.',
      'Il ne vous dit pas quoi acheter ou vendre. Les décisions vous reviennent.',
    ),
  ),
}; // [FR self-authored]

// -------------------------------------------------------------- Économie --

const _economie = <String, About>{
  'Daily budget estimate and one next action': About(
    Msg(
      'A simple picture of what you can spend today, with one useful next step.',
      'Un portrait simple de ce que vous pouvez dépenser aujourd’hui, avec une prochaine étape utile.',
    ),
    Msg(
      'The estimate uses the budget entries and assumptions you recorded. It is a planning aid, not a bank balance.',
      'L’estimation utilise les entrées budgétaires et les hypothèses que vous avez consignées. C’est une aide à la planification, pas un solde bancaire.',
    ),
  ),
  'Spending, income, refunds and categories': About(
    Msg(
      'Your money activity, sorted into categories you control.',
      'Vos mouvements d’argent, classés dans des catégories que vous contrôlez.',
    ),
    Msg(
      'Add entries yourself or capture simple notes and receipts. Nothing moves in a bank account.',
      'Ajoutez des entrées vous-même ou capturez des notes et des reçus simples. Aucun mouvement n’a lieu dans un compte bancaire.',
    ),
  ),
  'Savings, debts and contribution tracking': About(
    Msg(
      'Goals for money you want to save, debts you want to reduce and contributions you want to remember.',
      'Des objectifs pour l’argent à épargner, les dettes à réduire et les contributions à retenir.',
    ),
    Msg(
      'Record progress yourself; the app shows pacing and what remains.',
      'Consignez vos progrès vous-même; l’application montre le rythme et ce qui reste.',
    ),
  ),
  'Dated forecasts and plan-ahead scenarios': About(
    Msg(
      'A way to test what your cash picture could look like over the next days or weeks.',
      'Une façon d’évaluer ce que votre portrait de liquidités pourrait donner au fil des prochains jours ou des prochaines semaines.',
    ),
    Msg(
      'Enter a starting amount and dated assumptions. A scenario never becomes a transaction.',
      'Saisissez un montant de départ et des hypothèses datées. Un scénario ne devient jamais une opération.',
    ),
  ),
  'Registered-account contribution records': About(
    Msg(
      'Records you keep for Canadian registered accounts such as a TFSA, RRSP or FHSA.',
      'Des registres que vous gardez pour les comptes enregistrés canadiens comme le CÉLI, le REER ou le CÉLIAPP.',
    ),
    Msg(
      'They help you track what you recorded; they are not tax calculations or filings.',
      'Ils vous aident à suivre ce que vous avez consigné; ce ne sont ni des calculs ni des déclarations fiscales.',
    ),
  ),
  'Export your records': About(
    Msg(
      'Take the budgeting records you entered with you.',
      'Emportez les données budgétaires que vous avez saisies.',
    ),
    Msg(
      'Exports are for portability and backup. You never pay to leave.',
      'Les exports servent à la portabilité et à la sauvegarde. Vous ne payez jamais pour partir.',
    ),
  ),
  'Spending notes and simple receipts read on your device first': About(
    Msg(
      'Simple spending notes and receipts with a clear final-total line are first interpreted on your device.',
      'Les notes de dépenses simples et les reçus dont la ligne de total final est claire sont d’abord interprétés sur votre appareil.',
    ),
    Msg(
      'Cloud assistance is only a fallback for ambiguous language, complex receipts or coach replies you ask for.',
      'L’aide infonuagique n’est qu’un repli pour la langue ambiguë, les reçus complexes ou les réponses de Coach que vous demandez.',
    ),
  ),
  'Encrypted local backup and restore': About(
    Msg(
      'A passphrase-protected copy of your local budgeting record.',
      'Une copie de votre dossier budgétaire local, protégée par une phrase secrète.',
    ),
    Msg(
      'You choose the passphrase when exporting. Restore checks the package before putting records back.',
      'Vous choisissez la phrase secrète lors de l’export. La restauration vérifie l’ensemble avant de remettre les données.',
    ),
  ),
  'Managed encrypted backup across your devices': About(
    Msg(
      'A Dutiva-managed encrypted backup that can move your budgeting record between devices you own.',
      'Une sauvegarde chiffrée gérée par Dutiva qui peut transporter votre dossier budgétaire entre les appareils que vous possédez.',
    ),
    Msg(
      'The contents stay encrypted in transit and at rest; only your chosen recovery secret can open them. Local exports and backup or sync storage you control yourself are not metered.',
      'Le contenu reste chiffré pendant le transport et au repos; seul votre secret de récupération peut l’ouvrir. Les exports locaux et la sauvegarde ou la synchronisation dans un stockage que vous contrôlez ne sont pas comptés.',
    ),
  ),
}; // [FR self-authored]

// ----------------------------------------------------------- Intelligence --

const _intelligence = <String, About>{
  'Text chat on your device or your own model': About(
    Msg(
      'Conversation with Intelligence using a model on your device or one you connect yourself.',
      'Une conversation avec Intelligence au moyen d’un modèle sur votre appareil ou d’un modèle que vous branchez vous-même.',
    ),
    Msg(
      'When that path answers, the conversation does not need Dutiva’s cloud.',
      'Quand cette voie répond, la conversation n’a pas besoin de l’infonuagique de Dutiva.',
    ),
  ),
  'Photo understanding on your device first': About(
    Msg(
      'Attach a photo and ask about it. A vision-capable local model tries first.',
      'Joignez une photo et posez une question à son sujet. Un modèle local à vision essaie d’abord.',
    ),
    Msg(
      'Cloud vision is a fallback when local inference cannot finish, not the first path.',
      'La vision infonuagique est un repli quand l’inférence locale ne peut pas terminer, pas la première voie.',
    ),
  ),
  'Documents and notes searched for context': About(
    Msg(
      'Relevant excerpts from documents and notes you add can ground an answer.',
      'Des extraits pertinents des documents et notes que vous ajoutez peuvent étayer une réponse.',
    ),
    Msg(
      'Extraction and retrieval are local first; only the excerpts needed for a reply become context.',
      'L’extraction et la recherche sont locales d’abord; seuls les extraits nécessaires à une réponse deviennent du contexte.',
    ),
  ),
  'Memory you review and control': About(
    Msg(
      'Facts the assistant remembers for later conversations.',
      'Des faits dont l’assistant se souvient pour les conversations suivantes.',
    ),
    Msg(
      'You can ask it to remember or forget facts, and encrypted backups exclude sync credentials and other secrets.',
      'Vous pouvez lui demander de retenir ou d’oublier des faits, et les sauvegardes chiffrées excluent les identifiants de synchronisation et autres secrets.',
    ),
  ),
  'Voice input and spoken replies': About(
    Msg(
      'Speak to the assistant and hear replies aloud where the device supports it.',
      'Parlez à l’assistant et écoutez les réponses à voix haute lorsque l’appareil le permet.',
    ),
    Msg(
      'On-device speech paths are preferred where available; cloud speech is fallback or a cloud capability.',
      'Les voies vocales sur l’appareil sont privilégiées lorsqu’elles existent; la voix infonuagique est un repli ou une capacité infonuagique.',
    ),
  ),
  'Reminders and routines': About(
    Msg(
      'One-time reminders, recurring routines and a morning briefing.',
      'Des rappels uniques, des routines récurrentes et un briefing du matin.',
    ),
    Msg(
      'Routines that need the server run there; personal records remain local unless you turn sync on.',
      'Les routines qui ont besoin du serveur y sont exécutées; les données personnelles restent locales sauf si vous activez la synchronisation.',
    ),
  ),
  'Cloud fallback when local inference cannot answer': About(
    Msg(
      'When the local model is missing, unsuitable or unable to finish, a cloud model may answer instead.',
      'Quand le modèle local est absent, inadapté ou incapable de terminer, un modèle infonuagique peut répondre à sa place.',
    ),
    Msg(
      'The fallback is explicit in the product design. Cloud-only capabilities still need the cloud.',
      'Le repli est explicite dans la conception du produit. Les capacités propres à l’infonuagique exigent encore l’infonuagique.',
    ),
  ),
  'Cloud sync off by default': About(
    Msg(
      'Conversations, memory, documents and wellbeing entries stay on the device unless you pair sync yourself.',
      'Les conversations, la mémoire, les documents et les entrées de bien-être restent sur l’appareil sauf si vous jumelez vous-même la synchronisation.',
    ),
    Msg(
      'Turning sync on is a separate action. Restoring a backup does not turn it back on.',
      'Activer la synchronisation est un geste distinct. Restaurer une sauvegarde ne la réactive pas.',
    ),
  ),
  'Sync across your devices': About(
    Msg(
      'A paid-plan commitment for keeping chosen assistant data aligned across devices you pair.',
      'Un engagement du forfait payant pour garder les données d’assistant choisies alignées entre les appareils que vous jumelez.',
    ),
    Msg(
      'Sync remains optional and separate from local use; the product still works without it.',
      'La synchronisation reste optionnelle et distincte de l’usage local; le produit fonctionne sans elle.',
    ),
  ),
  'Encrypted local backup and restore': About(
    Msg(
      'A passphrase-protected export of the local assistant record.',
      'Un export du dossier local de l’assistant, protégé par une phrase secrète.',
    ),
    Msg(
      'Restore validates the package, keeps deletion tombstones and refuses conflicting rows atomically.',
      'La restauration valide l’ensemble, conserve les marqueurs de suppression et refuse les lignes conflictuelles de façon atomique.',
    ),
  ),
}; // [FR self-authored]

// -------------------------------------------------------------- Archive --

const _library = <String, About>{
  'Documents, books, photos, audio and video': About(
    Msg(
      'Keep any file you own: documents, books, photos, music, audio and video.',
      'Gardez tout fichier qui vous appartient : documents, livres, photos, musique, audio et vidéo.',
    ),
    Msg(
      'Each file is encrypted on your device, piece by piece, before it’s kept.',
      'Chaque fichier est chiffré sur votre appareil, morceau par morceau, avant d’être gardé.',
    ),
  ),
  'Open and play them in the app, where you left off': About(
    Msg(
      'Read, view and play your files inside Archive.',
      'Lisez, regardez et écoutez vos fichiers dans Archive.',
    ),
    Msg(
      'Books open chapter by chapter, and video and audio pick up where you left off.',
      'Les livres s’ouvrent chapitre par chapitre, et la vidéo et l’audio reprennent là où vous étiez.',
    ),
  ),
  'Collections, tags and notes': About(
    Msg(
      'Group items into collections, and add tags and notes to any item.',
      'Regroupez des éléments en collections, et ajoutez des étiquettes et des notes à n’importe quel élément.',
    ),
    Msg('Deleting a collection keeps its items.', 'Supprimer une collection garde ses éléments.'),
  ),
  'Search, including the words inside files': About(
    Msg(
      'Find items by title, author, tag, note, or the words inside them.',
      'Trouvez des éléments par titre, auteur, étiquette, note ou par les mots qu’ils contiennent.',
    ),
    Msg(
      'Search runs on your device and shows the words around each match.',
      'La recherche roule sur votre appareil et montre les mots autour de chaque résultat.',
    ),
  ),
  'Offline access on the device': About(
    Msg(
      'What’s kept on your device opens without a connection.',
      'Ce qui est gardé sur votre appareil s’ouvre sans connexion.',
    ),
    Msg(
      'Archive works from your device first, and syncs when you’re back online.',
      'Archive fonctionne d’abord à partir de votre appareil, et se synchronise au retour de la connexion.',
    ),
  ),
  'Items on your device or own storage': About(
    Msg(
      'Keep as many items as you like on your device, or on storage you connect yourself.',
      'Gardez autant d’éléments que vous voulez sur votre appareil, ou sur un stockage que vous branchez vous-même.',
    ),
    Msg(
      'It’s never counted. Only the storage synced through Dutiva has a size.',
      'Ce n’est jamais compté. Seul le stockage synchronisé par Dutiva a une taille.',
    ),
  ),
  'A way back after deletion': About(
    Msg(
      'Deleted items go to Recently deleted first.',
      'Les éléments supprimés vont d’abord dans Supprimés récemment.',
    ),
    Msg(
      'Restore them from Settings, or delete them for good after one question.',
      'Restaurez-les depuis les paramètres, ou supprimez-les pour de bon après une question.',
    ),
  ),
  'End-to-end encrypted sync': About(
    Msg(
      'Your files sync between your devices, encrypted so only you can open them.',
      'Vos fichiers se synchronisent entre vos appareils, chiffrés pour que vous seul puissiez les ouvrir.',
    ),
    Msg(
      'Your key stays with you. Dutiva can’t open your files or reset the key.',
      'Votre clé reste avec vous. Dutiva ne peut ni ouvrir vos fichiers ni réinitialiser la clé.',
    ),
    Msg(
      'Keep your key safe: losing it loses the files.',
      'Gardez votre clé en lieu sûr : la perdre, c’est perdre les fichiers.',
    ),
  ),
  'Synced storage': About(
    Msg(
      'How much you can keep synced through Dutiva.',
      'Ce que vous pouvez garder synchronisé par Dutiva.',
    ),
    Msg(
      'Settings shows what you’re using. Files on your device or your own storage don’t count.',
      'Les paramètres montrent ce que vous utilisez. Les fichiers sur votre appareil ou votre stockage ne comptent pas.',
    ),
  ),
  'Over the limit: uploads pause, nothing deleted': About(
    Msg(
      'What happens if you go over your synced storage.',
      'Ce qui arrive si vous dépassez votre stockage synchronisé.',
    ),
    Msg(
      'Nothing is deleted. New uploads pause until you make room or move up, and you can still open everything you’ve kept.',
      'Rien n’est supprimé. Les nouveaux envois s’arrêtent jusqu’à ce que vous fassiez de la place ou changiez de forfait, et vous pouvez toujours ouvrir tout ce que vous avez gardé.',
    ),
  ),
}; // [FR self-authored]

// -------------------------------------------------------------- Carrières --

const _careers = <String, About>{
  'Profile and résumé': About(
    Msg(
      'One profile and résumé you reuse for every application.',
      'Un profil et un CV que vous réutilisez pour chaque candidature.',
    ),
    Msg(
      'Each application starts from them, and you can change the résumé for one application.',
      'Chaque candidature part d’eux, et vous pouvez changer le CV pour une candidature.',
    ),
  ),
  'Résumé read on your device': About(
    Msg(
      'Fill your profile from your résumé file.',
      'Remplissez votre profil à partir de votre CV.',
    ),
    Msg(
      'A PDF, Word or text file is read on your device, and only the fields you left empty are filled.',
      'Un fichier PDF, Word ou texte est lu sur votre appareil, et seuls les champs laissés vides sont remplis.',
    ),
  ),
  'The public job board, with search and filters': About(
    Msg(
      'The postings open today from employers hiring through Dutiva.',
      'Les offres ouvertes aujourd’hui des employeurs qui recrutent avec Dutiva.',
    ),
    Msg(
      'Search, then filter by location, work arrangement, employer, department and lowest salary.',
      'Cherchez, puis filtrez par lieu, mode de travail, employeur, service et salaire minimum.',
    ),
  ),
  'Applying and application tracking': About(
    Msg(
      'Apply with a cover letter and your résumé, then follow each application’s status.',
      'Postulez avec une lettre et votre CV, puis suivez le statut de chaque candidature.',
    ),
    Msg(
      'Before you send, a review names who receives it. Statuses use the same words the employer sees.',
      'Avant l’envoi, une révision indique qui la reçoit. Les statuts emploient les mêmes mots que l’employeur.',
    ),
  ),
  'Withdraw an application': About(
    Msg(
      'Take back an application that hasn’t closed.',
      'Retirez une candidature qui n’est pas fermée.',
    ),
    Msg(
      'You’re asked first. The employer then sees it as withdrawn.',
      'On vous le demande d’abord. L’employeur la voit ensuite comme retirée.',
    ),
  ),
  'AI tool uses': About(
    Msg(
      'Each time you use one of the AI tools: tailoring a résumé, drafting a cover letter, scoring a match or preparing for an interview.',
      'Chaque utilisation d’un outil IA : adapter un CV, rédiger une lettre, évaluer une correspondance ou préparer une entrevue.',
    ),
    Msg(
      'Uses are counted per month, and each result is a draft for you to change.',
      'Les utilisations sont comptées par mois, et chaque résultat est une ébauche à modifier.',
    ),
  ),
  'Tailor a résumé, draft a cover letter, score a match and prepare for an interview': About(
    Msg(
      'Four tools for one posting: tailor your résumé, draft a cover letter, see how well you match, and prepare for the interview.',
      'Quatre outils pour une offre : adapter votre CV, rédiger une lettre, voir votre correspondance et préparer l’entrevue.',
    ),
    Msg(
      'Each gives you a draft. A match score is a working signal; you decide.',
      'Chacun vous donne une ébauche. Un score de correspondance est un indicateur; vous décidez.',
    ),
  ),
  'Prepared packages you send or skip': About(
    Msg(
      'The job-search agent prepares an application for postings that fit what you’re looking for.',
      'L’agent de recherche d’emploi prépare une candidature pour les offres qui correspondent à ce que vous cherchez.',
    ),
    Msg(
      'For each one, approve and send it, skip it, or open the posting.',
      'Pour chacune, approuvez-la et envoyez-la, laissez-la, ou ouvrez l’offre.',
    ),
  ),
  'Jobs reviewed each night': About(
    Msg(
      'How many postings the agent reads for you each night.',
      'Le nombre d’offres que l’agent lit pour vous chaque nuit.',
    ),
    Msg(
      'It watches the boards, roles and places you choose, above the lowest match you set.',
      'Il surveille les sites, postes et lieux que vous choisissez, au-dessus de la correspondance minimale fixée.',
    ),
  ),
  'Approve each one, or let it apply for you': About(
    Msg(
      'Choose whether the agent waits for your approval or applies on your behalf.',
      'Choisissez si l’agent attend votre approbation ou postule en votre nom.',
    ),
    Msg(
      'The choice is said in those words when you make it, and you can change it anytime.',
      'Le choix est énoncé en ces mots au moment de le faire, et vous pouvez le changer en tout temps.',
    ),
  ),
  'Your consent before anything is sent in your name': About(
    Msg(
      'Nothing goes out in your name without your say.',
      'Rien n’est envoyé en votre nom sans votre accord.',
    ),
    Msg(
      'Either you approve each application, or you’ve told the agent ahead of time that it may apply for you.',
      'Soit vous approuvez chaque candidature, soit vous avez permis à l’agent à l’avance de postuler pour vous.',
    ),
  ),
  'How it’s billed': About(
    Msg('How you pay for each plan.', 'Comment vous payez chaque forfait.'),
    Msg(
      'Plus renews monthly or yearly until you cancel. The 3-month pass is paid once and ends on its own, with nothing to cancel.',
      'Plus se renouvelle au mois ou à l’année jusqu’à l’annulation. Le laissez-passer de 3 mois est payé une fois et prend fin de lui-même, sans rien à annuler.',
    ),
  ),
}; // [FR self-authored]

// ------------------------------------------------------------------- HR --

const _hr = <String, About>{
  'Ellis on your device or your own model': About(
    Msg(
      'Use Ellis with a model that runs on your own device, or with a model you connect yourself.',
      'Utilisez Ellis avec un modèle qui roule sur votre appareil, ou avec un modèle que vous branchez vous-même.',
    ),
    Msg(
      'Choose where Ellis thinks: Dutiva, this device, or your own model. On your device or your own model, nothing goes through Dutiva’s servers.',
      'Choisissez où Ellis réfléchit : Dutiva, cet appareil ou votre propre modèle. Sur votre appareil ou votre modèle, rien ne passe par les serveurs de Dutiva.',
    ),
    Msg(
      'It costs us nothing, so it’s never counted, on any plan.',
      'Cela ne nous coûte rien : ce n’est jamais compté, quel que soit le forfait.',
    ),
  ),
  'Workspace users': About(
    Msg(
      'The people in your organization who can sign in to the HR workspace.',
      'Les personnes de votre organisation qui peuvent se connecter à l’espace RH.',
    ),
    Msg(
      'Invite them by email with a role. Owners and admins manage team and access.',
      'Invitez-les par courriel avec un rôle. Les propriétaires et les administrateurs gèrent l’équipe et l’accès.',
    ),
  ),
  'Active employees': About(
    Msg(
      'The employees you keep records on who are still active.',
      'Les employés dont vous tenez les dossiers et qui sont toujours actifs.',
    ),
    Msg(
      'Only active employees count. People you’ve let go or archived don’t.',
      'Seuls les employés actifs comptent. Les personnes parties ou archivées ne comptent pas.',
    ),
  ),
  'Active HR cases': About(
    Msg(
      'Open cases: workplace matters you’re handling for a person.',
      'Les dossiers ouverts : des situations au travail que vous traitez pour une personne.',
    ),
    Msg(
      'Only open cases count toward the limit.',
      'Seuls les dossiers ouverts comptent dans la limite.',
    ),
  ),
  'Open tasks': About(
    Msg('Tasks that aren’t done yet.', 'Les tâches qui ne sont pas encore faites.'),
    Msg('Ticking a task done frees its place.', 'Cocher une tâche comme faite libère sa place.'),
  ),
  'Ellis replies / month': About(
    Msg('Answers from Ellis on Dutiva’s server.', 'Les réponses d’Ellis sur le serveur de Dutiva.'),
    Msg(
      'Each reply names the jurisdiction and legal basis it rests on. The count starts fresh each month.',
      'Chaque réponse indique la compétence et le fondement juridique sur lesquels elle repose. Le compte repart à zéro chaque mois.',
    ),
    Msg(
      'It’s general guidance, not legal advice.',
      'Ce sont des orientations générales, pas un avis juridique.',
    ),
  ),
  'Ellis reply rollover': About(
    Msg(
      'Ellis replies you don’t use, kept for later.',
      'Les réponses d’Ellis que vous n’utilisez pas, gardées pour plus tard.',
    ),
    Msg(
      'On a paid plan, unused replies carry over for 90 days, up to one month’s worth.',
      'Sur un forfait payant, les réponses inutilisées restent 90 jours, jusqu’à l’équivalent d’un mois.',
    ),
    Msg(
      'Replies from packs or overage don’t carry over.',
      'Celles des forfaits prépayés ou du dépassement ne restent pas.',
    ),
  ),
  'Prepaid reply packs': About(
    Msg(
      'Extra Ellis replies you buy ahead, in packs.',
      'Des réponses d’Ellis supplémentaires achetées d’avance, en forfaits.',
    ),
    Msg(
      'On a paid plan, add a pack of 50 or 200 when you need more. Prices are in Common questions below.',
      'Sur un forfait payant, ajoutez un forfait de 50 ou de 200 au besoin. Les prix sont dans Questions fréquentes, plus bas.',
    ),
  ),
  'Opt-in metered overage': About(
    Msg(
      'Extra Ellis replies, billed one by one, only if you turn it on.',
      'Des réponses d’Ellis supplémentaires, facturées à l’unité, seulement si vous l’activez.',
    ),
    Msg(
      'Turn it on in Settings, on a paid plan. It stops at 500 a month.',
      'Activez-le dans les paramètres, sur un forfait payant. Il s’arrête à 500 par mois.',
    ),
  ),
  'Ellis’s memory across records': About(
    Msg(
      'Ellis keeps facts about your organization and its people from one conversation to the next.',
      'Ellis garde des faits sur votre organisation et ses personnes d’une conversation à l’autre.',
    ),
    Msg(
      'See what it keeps for the organization or for one person, then confirm, correct or forget each fact.',
      'Voyez ce qu’il garde pour l’organisation ou pour une personne, puis confirmez, corrigez ou oubliez chaque fait.',
    ),
    Msg(
      'A fact under legal hold stays until the hold ends.',
      'Un fait visé par une conservation légale reste jusqu’à la fin de celle-ci.',
    ),
  ),
  'Employee profiles': About(
    Msg(
      'Each person’s record: their details, their manager, and everything kept on their page.',
      'La fiche de chaque personne : ses renseignements, son gestionnaire et tout ce qui figure à sa page.',
    ),
    Msg(
      'Owners and admins add and edit people. A manager is picked from the team, never someone who reports to that person.',
      'Les propriétaires et les administrateurs ajoutent et modifient les personnes. Le gestionnaire est choisi dans l’équipe, jamais parmi ses subordonnés.',
    ),
  ),
  'Employee notes': About(
    Msg(
      'Notes on a person, kept as written.',
      'Des notes sur une personne, gardées telles qu’écrites.',
    ),
    Msg(
      'Owners and admins write them. Other roles read them and are told why they can’t change them.',
      'Les propriétaires et les administrateurs les rédigent. Les autres rôles les lisent et savent pourquoi ils ne peuvent pas les modifier.',
    ),
  ),
  'Leave records': About(
    Msg(
      'Each person’s leaves, kept on their page.',
      'Les congés de chaque personne, gardés à sa page.',
    ),
    Msg(
      'Record a leave with its dates, alongside the rest of their record.',
      'Consignez un congé avec ses dates, avec le reste de son dossier.',
    ),
  ),
  'Expiry tracking': About(
    Msg(
      'Certifications and documents with an expiry date.',
      'Les certifications et documents qui ont une date d’échéance.',
    ),
    Msg(
      'Those expiring within 30 days come up as suggestions, so a renewal isn’t missed.',
      'Ceux qui arrivent à échéance dans les 30 jours apparaissent en suggestions, pour ne pas manquer un renouvellement.',
    ),
  ),
  'HR cases': About(
    Msg(
      'A private file for a workplace matter that needs handling.',
      'Un dossier privé pour une situation au travail à traiter.',
    ),
    Msg(
      'Owners and admins open cases. A case reminds you to write what the person would be comfortable reading.',
      'Les propriétaires et les administrateurs ouvrent les dossiers. Un dossier vous rappelle d’écrire ce que la personne serait à l’aise de lire.',
    ),
  ),
  'Case notes': About(
    Msg(
      'Notes kept on a case as it moves along.',
      'Des notes gardées au dossier au fil de son évolution.',
    ),
    Msg(
      'Owners and admins write them; other roles read them.',
      'Les propriétaires et les administrateurs les rédigent; les autres rôles les lisent.',
    ),
  ),
  'Tasks': About(
    Msg(
      'To-dos for your team, with due dates.',
      'Des choses à faire pour votre équipe, avec des échéances.',
    ),
    Msg(
      'Any member adds and ticks them. Home shows what’s overdue or due this week.',
      'Tout membre les ajoute et les coche. L’accueil montre ce qui est en retard ou dû cette semaine.',
    ),
  ),
  'Calendar': About(
    Msg(
      'The due dates of your open cases and tasks.',
      'Les échéances de vos dossiers et tâches ouverts.',
    ),
    Msg(
      'See them a month at a time, and move to the month before or after.',
      'Voyez-les un mois à la fois, et passez au mois précédent ou suivant.',
    ),
  ),
  'Compliance findings': About(
    Msg(
      'Gaps found in your HR compliance. They feed your compliance score.',
      'Les lacunes relevées dans votre conformité RH. Elles alimentent votre score de conformité.',
    ),
    Msg(
      'Any member records them. While a critical finding is open, the score is held at 69.',
      'Tout membre les consigne. Tant qu’une constatation critique est ouverte, le score est plafonné à 69.',
    ),
    Msg(
      'The score is a working signal, not a certification.',
      'Le score est un indicateur, pas une certification.',
    ),
  ),
  'Obligations': About(
    Msg(
      'What your organization has to do under the law, kept as a list.',
      'Ce que votre organisation doit faire selon la loi, sous forme de liste.',
    ),
    Msg(
      'Owners and admins add and manage them; everyone can read them.',
      'Les propriétaires et les administrateurs les ajoutent et les gèrent; tout le monde peut les consulter.',
    ),
  ),
  'Policy register': About(
    Msg(
      'Your workplace policies, in one list.',
      'Vos politiques de travail, dans une seule liste.',
    ),
    Msg(
      'Owners and admins add them and mark them for review.',
      'Les propriétaires et les administrateurs les ajoutent et les marquent pour révision.',
    ),
  ),
  'Policy review reminders': About(
    Msg(
      'A reminder when a policy is due for review.',
      'Un rappel quand une politique doit être révisée.',
    ),
    Msg(
      'Ellis can suggest the review as a task. Nothing changes until someone accepts it.',
      'Ellis peut suggérer la révision comme tâche. Rien ne change tant que personne ne l’accepte.',
    ),
  ),
  'Document templates': About(
    Msg(
      'Bilingual templates for HR documents, each saying whether it’s required for your organization. Free has the 10 core ones; each plan adds the ones that make sense for its size of team, up to all 50 on Scale and Partner.',
      'Des modèles bilingues de documents RH, chacun indiquant s’il est requis pour votre organisation. Le forfait gratuit a les 10 modèles de base; chaque forfait ajoute ceux qui conviennent à la taille de son équipe, jusqu’aux 50 sur Scale et Partner.',
    ), // [FR self-authored] (the second sentence)
    Msg(
      'Answer a template’s questions, and the document fills in as you go.',
      'Répondez aux questions d’un modèle, et le document se remplit au fur et à mesure.',
    ),
    Msg(
      'Templates are a starting point for you to review. A lawyer hasn’t approved them for your situation.',
      'Les modèles sont un point de départ à revoir. Aucun avocat ne les a approuvés pour votre situation.',
    ),
  ),
  'Saved documents': About(
    Msg(
      'Documents you create from a template and keep.',
      'Les documents que vous créez à partir d’un modèle et gardez.',
    ),
    Msg(
      'A document counts the first time it’s saved. On Free that’s a lifetime total; paid plans start fresh each calendar month.',
      'Un document compte la première fois qu’il est enregistré. Sur le forfait gratuit, c’est un total pour toujours; les forfaits payants repartent à zéro chaque mois civil.',
    ),
  ),
  'Signature envelopes': About(
    Msg('Sending a document to be signed.', 'L’envoi d’un document pour signature.'),
    Msg(
      'Signers sign in order, each emailed a private link, with no account needed.',
      'Les signataires signent dans l’ordre, chacun recevant un lien privé par courriel, sans compte.',
    ),
    Msg(
      'An envelope counts the first time it’s sent: a lifetime total on Free, monthly on paid plans.',
      'Une enveloppe compte au premier envoi : un total pour toujours sur le forfait gratuit, par mois sur les forfaits payants.',
    ),
  ),
  'PDF export': About(
    Msg('Download a document as a PDF.', 'Téléchargez un document en PDF.'),
    Msg(
      'Each page is marked with who exported it and an export ID.',
      'Chaque page porte le nom de la personne qui l’a exporté et un numéro d’exportation.',
    ),
  ),
  'Word (.docx) export': About(
    Msg(
      'Download a copy of a document as a Word file you can edit.',
      'Téléchargez une copie d’un document en fichier Word modifiable.',
    ),
    Msg(
      'It’s marked the same way as a PDF export.',
      'Elle est marquée de la même façon qu’un export PDF.',
    ),
  ),
  'Document repository': About(
    Msg(
      'All of your organization’s documents in one place, with their history.',
      'Tous les documents de votre organisation au même endroit, avec leur historique.',
    ),
    Msg(
      'A document’s page shows its content, its signers and its history. Signed PDFs are kept to open again from Stored exports.',
      'La page d’un document montre son contenu, ses signataires et son historique. Les PDF signés sont gardés et se rouvrent depuis Exports enregistrés.',
    ),
  ),
  'Guided workflows': About(
    Msg(
      'Calculators and guided decisions that ask one thing at a time.',
      'Des calculateurs et des décisions guidées qui posent une question à la fois.',
    ),
    Msg(
      'Each ends with what to do next and the templates that make it official. Runs stay on your device.',
      'Chacun se termine par la prochaine étape et les modèles qui la rendent officielle. Les parcours restent sur votre appareil.',
    ),
  ),
  'Reference guides': About(
    Msg(
      'Short guides on HR topics, with notes by jurisdiction.',
      'De courts guides sur des sujets RH, avec des notes par compétence.',
    ),
    Msg(
      'They include “instead of this, say that” lists and link to related workflows.',
      'Ils comprennent des listes « au lieu de ceci, dites cela » et renvoient aux flux connexes.',
    ),
  ),
  'Links to official sources': About(
    Msg(
      'A link to the law or government source behind the guidance.',
      'Un lien vers la loi ou la source gouvernementale derrière l’orientation.',
    ),
    Msg(
      'Law changes Dutiva notices are summarized, marked as a machine’s summary, with the source a tap away.',
      'Les changements de loi relevés par Dutiva sont résumés, marqués comme résumés automatiques, avec la source à portée de main.',
    ),
  ),
  'Guided setup': About(
    Msg('Help getting your workspace started.', 'De l’aide pour démarrer votre espace de travail.'),
    Msg(
      'Set up your organization’s profile, where it has people and the language of its documents, then invite your team.',
      'Configurez le profil de votre organisation, les endroits où elle a des employés et la langue de ses documents, puis invitez votre équipe.',
    ),
  ),
  'Operational dashboard': About(
    Msg(
      'One view of what needs attention across your organization.',
      'Une vue de ce qui demande votre attention dans l’organisation.',
    ),
    Msg(
      'It brings together what needs attention, probations ending and who’s on leave, and each row opens its record.',
      'Elle réunit ce qui demande votre attention, les fins de probation et les personnes en congé, et chaque ligne ouvre sa fiche.',
    ),
  ),
  'Operational analytics': About(
    Msg(
      'Figures on your workforce and records: headcount by jurisdiction, and certifications and documents grouped by when they expire.',
      'Des chiffres sur votre effectif et vos dossiers : l’effectif par compétence, et les certifications et documents groupés selon leur échéance.',
    ),
    Msg(
      'Every figure comes from your own records, and each bar’s number is written out too.',
      'Chaque chiffre vient de vos propres dossiers, et le nombre de chaque barre est aussi écrit.',
    ),
  ),
  'Compliance trends': About(
    Msg(
      'Your compliance score over the last six months.',
      'Votre score de conformité des six derniers mois.',
    ),
    Msg(
      'See whether it’s rising or falling, month by month.',
      'Voyez s’il monte ou descend, mois après mois.',
    ),
  ),
  'Case aging insights': About(
    Msg(
      'Your open cases, grouped by how long they’ve been open.',
      'Vos dossiers ouverts, groupés selon depuis combien de temps ils le sont.',
    ),
    Msg(
      'Spot the cases that have waited longest, and open them from the chart.',
      'Repérez les dossiers qui attendent depuis le plus longtemps, et ouvrez-les depuis le graphique.',
    ),
  ),
  'Workforce insights': About(
    Msg('Headcount and turnover over time.', 'L’effectif et le roulement dans le temps.'),
    Msg(
      'Figures come from your own employee records.',
      'Les chiffres viennent de vos propres dossiers d’employés.',
    ),
  ),
  'Communications register': About(
    Msg(
      'A log of workplace messages, kept as a register.',
      'Un registre des messages en milieu de travail.',
    ),
    Msg(
      'Find it in All areas, as the Message log. Ellis can propose an entry; nothing is added until you confirm.',
      'Il se trouve dans Toutes les sections, sous Journal des messages. Ellis peut proposer une entrée; rien n’est ajouté avant votre confirmation.',
    ),
  ),
  'Compensation register': About(
    Msg(
      'Everyone’s pay in one list, with each person’s name.',
      'La rémunération de chacun dans une seule liste, avec le nom de chaque personne.',
    ),
    Msg(
      'Find it in All areas. Amounts are shown as money, and each person’s pay also sits on their page.',
      'Il se trouve dans Toutes les sections. Les montants sont affichés en argent, et la rémunération figure aussi à la page de chaque personne.',
    ),
  ),
  'Wellbeing register': About(
    Msg(
      'Records of wellbeing matters in your workplace.',
      'Des dossiers sur le bien-être dans votre milieu de travail.',
    ),
    Msg(
      'Find it in All areas. Readers can see it and are told why they can’t change it.',
      'Il se trouve dans Toutes les sections. Les lecteurs peuvent le voir et savent pourquoi ils ne peuvent pas le modifier.',
    ),
  ),
  'Help Centre': About(
    Msg(
      'Articles on using Dutiva Personnel, open to anyone.',
      'Des articles sur l’utilisation de Dutiva Personnel, ouverts à tous.',
    ),
    Msg(
      'Read them on this site, in English or French, with no account needed.',
      'Lisez-les sur ce site, en français ou en anglais, sans compte.',
    ),
  ),
  'Support': About(
    Msg('Help from Dutiva by email.', 'L’aide de Dutiva par courriel.'),
    Msg(
      'We reply in writing, in English or French. On a paid plan, your questions come straight to the people who build Dutiva.',
      'Nous répondons par écrit, en français ou en anglais. Sur un forfait payant, vos questions vont directement aux personnes qui conçoivent Dutiva.',
    ),
  ),
  'Support queue priority': About(
    Msg(
      'Where your question sits in the support queue.',
      'La place de votre question dans la file de soutien.',
    ),
    Msg(
      'Paid plans are answered first, and higher plans before them.',
      'Les forfaits payants passent en premier, et les forfaits supérieurs avant eux.',
    ),
  ),
  'Initial reply (business days)': About(
    Msg(
      'How quickly we aim to first reply to you, in business days.',
      'En combien de temps nous visons à vous répondre une première fois, en jours ouvrables.',
    ),
    Msg(
      'It’s a target for the first reply, not for when the problem will be solved.',
      'C’est une cible pour la première réponse, pas pour le moment où le problème sera réglé.',
    ),
  ),
  'Self-serve onboarding': About(
    Msg('Getting started on your own, at your pace.', 'Démarrer seul, à votre rythme.'),
    Msg(
      'The guided setup and the Help Centre walk you through it.',
      'La configuration guidée et le Centre d’aide vous accompagnent.',
    ),
  ),
  'Onboarding walkthrough on request': About(
    Msg(
      'A guided tour of the workspace with Dutiva, when you ask for one.',
      'Une visite guidée de l’espace avec Dutiva, quand vous la demandez.',
    ),
    Msg(
      'Ask for it from Growth up; it’s included on Professional and Scale.',
      'Demandez-la à partir de Growth; elle est comprise sur Professional et Scale.',
    ),
  ),
  'Scheduled onboarding call': About(
    Msg(
      'A call booked with Dutiva to help you set up.',
      'Un appel planifié avec Dutiva pour vous aider à démarrer.',
    ),
    Msg('Included on Professional and Scale.', 'Compris sur Professional et Scale.'),
  ),
}; // [FR self-authored]

// Ported from the Wellness web app (Wellness repo, commit c04af9f):
// src/i18n/messages/guide.ts (the field guide), and footer_care from
// portal.ts; the web key is beside each entry. Text as the web ships it.
// The web's French is self-authored (vous), so it needs the same review
// here before release.
//
// The guide's own rules (Wellness docs/FIELD_GUIDE.md): the member's words
// win; nothing to complete, no progress, no "finish your guide"; it points,
// never detects; the hard-day card is never a "plan" of any kind.

part of '../../wellness.dart';

/// A starter line: it fills the field with its kind and mode; it never
/// saves by itself.
class GuideStarter {
  const GuideStarter(this.section, this.kind, this.text, {this.mode});
  final String section;
  final String kind;
  final String? mode;
  final Msg text;
}

/// The field guide: the page, its nine sections, writing, day modes, the
/// hard-day card and Mira's lines.
abstract final class WellnessGuide {
  static const title = Msg('Your field guide', 'Votre mode d’emploi'); // guide_title
  static const intro = Msg(
    'Notes on how you work, in your words. Add a line whenever one comes to you.',
    'Des notes sur votre façon de fonctionner, dans vos mots. Ajoutez une ligne quand elle vous vient.',
  ); // guide_intro
  static const count = Msg(
    '{lines} lines across {sections} sections',
    '{lines} lignes dans {sections} sections',
  ); // guide_count
  static const countOne = Msg('1 line in 1 section', '1 ligne dans 1 section'); // guide_count_one
  static const emptyCount = Msg(
    'Nothing written yet — any section is a fine place to start.',
    'Rien d’écrit pour l’instant — n’importe quelle section est un bon point de départ.',
  ); // guide_empty_count
  static const open = Msg('Open your guide', 'Ouvrir votre mode d’emploi'); // guide_open
  static const youHint = Msg(
    'Your own notes on how you work — what helps, what drains you, what you’d want others to know.',
    'Vos propres notes sur votre façon de fonctionner — ce qui aide, ce qui vous vide, ce que vous aimeriez que les autres sachent.',
  ); // guide_you_d
  static const private = Msg(
    'Private. Mira reads a section only if you let her.',
    'Privé. Mira ne lit une section que si vous le lui permettez.',
  ); // guide_private
  static const loadingError = Msg(
    'Your guide couldn’t load just now.',
    'Votre mode d’emploi n’a pas pu s’afficher pour l’instant.',
  ); // guide_loading_error
  static const syncPending = Msg(
    'Waiting to sync',
    'En attente de synchronisation',
  ); // [FR self-authored]
  static const syncConflict = Msg(
    'Dutiva has a newer version of this line. The version here was not erased.',
    'Dutiva a une version plus récente de cette ligne. La version présente ici n’a pas été effacée.',
  ); // [FR self-authored]
  static const syncRefused = Msg(
    'Dutiva didn’t accept this version of the line. The version here was not erased.',
    'Dutiva n’a pas accepté cette version de la ligne. La version présente ici n’a pas été effacée.',
  ); // [FR self-authored]

  /// Section titles, s1 to s9 (guide_sN_t).
  static const sectionTitles = {
    's1': Msg('How I work', 'Comment je fonctionne'),
    's2': Msg('What matters to me', 'Ce qui compte pour moi'),
    's3': Msg('Energy: what fills, what drains', 'L’énergie : ce qui remplit, ce qui vide'),
    's4': Msg('My day modes', 'Mes modes de journée'),
    's5': Msg('Early signs and what I try', 'Les premiers signes et ce que j’essaie'),
    's6': Msg('On a hard day', 'Les jours difficiles'),
    's7': Msg('People and places', 'Mes personnes et mes lieux'),
    's8': Msg('What I’d want others to know', 'Ce que j’aimerais que les autres sachent'),
    's9': Msg('Bringing it to care', 'Pour mes rendez-vous'),
  };

  /// What each section holds (guide_sN_d).
  static const sectionHints = {
    's1': Msg(
      'Small facts about your days and your mind.',
      'De petits faits sur vos journées et votre façon de penser.',
    ),
    's2': Msg('The reasons underneath the rest.', 'Les raisons qui portent tout le reste.'),
    's3': Msg(
      'What you notice, and what you do about it.',
      'Ce que vous remarquez, et ce que vous en faites.',
    ),
    's4': Msg(
      'What a full, a steady and a low-battery day can hold. Once this has a line, Today lets you pick the day’s mode.',
      'Ce qu’une journée pleine, stable ou à batterie faible peut contenir. Dès qu’il y a une ligne ici, Aujourd’hui vous laisse choisir le mode du jour.',
    ),
    's5': Msg(
      'Something you notice, and what you try when you do.',
      'Quelque chose que vous remarquez, et ce que vous essayez à ce moment-là.',
    ),
    's6': Msg(
      'Written for yourself, on a steadier day. It becomes your hard-day card on Today. Only you see it.',
      'Écrit pour vous-même, un jour plus stable. Cela devient votre carte pour les jours difficiles, sur Aujourd’hui. Elle n’est visible que par vous.',
    ),
    's7': Msg('Who and where helps, and how.', 'Qui et quels lieux vous font du bien, et comment.'),
    's8': Msg(
      'Words you could hand to someone close.',
      'Des mots que vous pourriez donner à une personne proche.',
    ),
    's9': Msg(
      'Questions and notes for an appointment. Tick a line to include it in Notes for my provider.',
      'Des questions et des notes pour un rendez-vous. Cochez une ligne pour l’inclure dans Notes pour mes rendez-vous.',
    ),
  };

  /// Kinds of line (guide_kind_*).
  static const kinds = {
    'sign': Msg('Sign', 'Signe'),
    'move': Msg('What helps', 'Ce qui aide'),
    'reason': Msg('Why it matters', 'Pourquoi c’est important'),
    'note': Msg('Note', 'Note'),
    'letter': Msg('Letter to a harder day', 'Lettre à un jour plus difficile'),
  };
  static const kindLabel = Msg('Kind of line', 'Type de ligne'); // guide_kind_aria

  static const addPlaceholder = Msg(
    'Add a line in your words…',
    'Ajoutez une ligne dans vos mots…',
  ); // guide_add_ph
  static const add = Msg('Add', 'Ajouter'); // guide_add
  static const starters = Msg('Start from a line', 'Partir d’une ligne'); // guide_starters
  static const startersHint = Msg(
    'Pick one to edit, or write your own.',
    'Choisissez-en une à modifier, ou écrivez la vôtre.',
  ); // guide_starters_d
  static const edit = Msg('Edit', 'Modifier'); // guide_edit
  static const save = Msg('Save', 'Enregistrer'); // guide_save
  static const cancel = Msg('Cancel', 'Annuler'); // guide_cancel
  static const remove = Msg('Remove', 'Retirer'); // guide_remove
  static const fromMira = Msg('with Mira', 'avec Mira'); // guide_from_mira
  static const share = Msg(
    'Let Mira read this section',
    'Laisser Mira lire cette section',
  ); // guide_share
  static const shared = Msg(
    'Mira can read this section',
    'Mira peut lire cette section',
  ); // guide_shared
  static const hardDayUnshared = Msg(
    'This card stays yours alone — Mira doesn’t read it.',
    'Cette carte reste privée — Mira ne la lit pas.',
  ); // guide_s6_unshared
  static const stillTrue = Msg('Still true?', 'Toujours vrai?'); // guide_still_true
  static const stillTrueYes = Msg('Yes', 'Oui'); // guide_still_true_yes
  static const letterPlaceholder = Msg(
    'Dear me, on a hard day…',
    'À moi, un jour difficile…',
  ); // guide_letter_ph

  // Day modes.
  static const modes = {
    'full': Msg('Full', 'Pleine'),
    'steady': Msg('Steady', 'Stable'),
    'low': Msg('Low battery', 'Batterie faible'),
  }; // guide_mode_*
  static const modeLabel = Msg('Today’s mode', 'Le mode d’aujourd’hui'); // guide_mode_aria
  static const modeQuestion = Msg(
    'What kind of day is it?',
    'Quel genre de journée est-ce?',
  ); // guide_mode_q
  static const modeLineLabel = Msg(
    'Which day mode',
    'Quel mode de journée',
  ); // guide_mode_line_aria
  static const smallPlaceholder = Msg(
    'e.g. walk to the corner',
    'p. ex. marcher jusqu’au coin de la rue',
  ); // guide_small_ph
  static const yourModes = Msg(
    'Your notes for this mode',
    'Vos notes pour ce mode',
  ); // guide_your_modes

  // The hard-day card.
  static const hardDayLink = Msg(
    'Your hard-day card',
    'Votre carte pour les jours difficiles',
  ); // guide_hardday_link
  static const hardDayTitle = Msg('For a hard day', 'Pour un jour difficile'); // guide_hardday_t
  static const hardDayFromYou = Msg(
    'From you, on a steadier day',
    'De vous, un jour plus stable',
  ); // guide_hardday_from_you
  static const hardDayMoreLetters = Msg(
    '{n} more letters',
    '{n} autres lettres',
  ); // guide_hardday_more_letters
  static const hardDayHelps = Msg('What helps', 'Ce qui aide'); // guide_hardday_helps
  static const hardDayNotes = Msg('Worth remembering', 'À garder en tête'); // guide_hardday_notes
  static const hardDayPeople = Msg(
    'People and places',
    'Personnes et lieux',
  ); // guide_hardday_people
  static const hardDayEdit = Msg(
    'Edit this card in your guide',
    'Modifier cette carte dans votre mode d’emploi',
  ); // guide_hardday_edit

  /// Fixed on the hard-day card: not editable, not hideable (portal.ts).
  static const footerCare = Msg(
    'Whatever today holds, you don’t have to carry it alone. If you need someone now, call or text 9‑8‑8 (Canada, 24/7), or 911 in immediate danger.',
    'Quoi que la journée vous apporte, vous n’avez pas à tout porter sans soutien. Si vous avez besoin de quelqu’un maintenant, appelez ou textez le 9‑8‑8 (Canada, 24/7), ou le 911 en cas de danger immédiat.',
  ); // footer_care

  // Mira.
  static const withMira = Msg(
    'Build my guide with Mira',
    'Construire mon mode d’emploi avec Mira',
  ); // guide_with_mira
  static const miraSeed = Msg(
    'Can you help me write the “{section}” part of my field guide? Ask me one question at a time.',
    'Peux-tu m’aider à écrire la partie « {section} » de mon mode d’emploi? Pose-moi une question à la fois.',
  ); // guide_mira_seed
  static const proposalTitle = Msg(
    'A line for your guide',
    'Une ligne pour votre mode d’emploi',
  ); // guide_proposal_t
  static const proposalIn = Msg('In “{section}”', 'Dans « {section} »'); // guide_proposal_in
  static const proposalAdd = Msg(
    'Add to my guide',
    'Ajouter à mon mode d’emploi',
  ); // guide_proposal_add
  static const proposalAdded = Msg(
    'Added to your guide',
    'Ajoutée à votre mode d’emploi',
  ); // guide_proposal_added

  /// Starter lines (guide_st_*, GUIDE_STARTERS): first person, each with
  /// its kind and, for day modes, its mode.
  static const startLines = [
    GuideStarter('s1', 'note', Msg('I think best out loud.', 'Je réfléchis mieux à voix haute.')),
    GuideStarter(
      's1',
      'note',
      Msg('Mornings are slow, and that’s fine.', 'Mes matins sont lents, et c’est correct.'),
    ),
    GuideStarter('s1', 'note', Msg('Too many choices freeze me.', 'Trop de choix me figent.')),
    GuideStarter(
      's1',
      'note',
      Msg(
        'I need a little quiet after people.',
        'J’ai besoin d’un peu de calme après avoir vu du monde.',
      ),
    ),
    GuideStarter(
      's2',
      'reason',
      Msg(
        'Being someone my friends can count on.',
        'Être quelqu’un sur qui mes proches peuvent compter.',
      ),
    ),
    GuideStarter(
      's2',
      'reason',
      Msg('Making things with my hands.', 'Fabriquer des choses de mes mains.'),
    ),
    GuideStarter(
      's2',
      'reason',
      Msg('Time outside, even a little.', 'Du temps dehors, même un peu.'),
    ),
    GuideStarter(
      's3',
      'sign',
      Msg('Loud rooms drain me fast.', 'Les pièces bruyantes me vident vite.'),
    ),
    GuideStarter(
      's3',
      'move',
      Msg('A long shower resets me.', 'Une longue douche me remet d’aplomb.'),
    ),
    GuideStarter(
      's3',
      'sign',
      Msg(
        'Back-to-back plans leave nothing for the evening.',
        'Des engagements collés les uns aux autres ne me laissent rien pour la soirée.',
      ),
    ),
    GuideStarter(
      's4',
      'move',
      Msg('Full: I can take on the big task.', 'Pleine : je peux m’attaquer à la grosse tâche.'),
      mode: 'full',
    ),
    GuideStarter(
      's4',
      'move',
      Msg('Steady: one errand, one call.', 'Stable : une course, un appel.'),
      mode: 'steady',
    ),
    GuideStarter(
      's4',
      'move',
      Msg(
        'Low battery: eat something, drink water, step outside once.',
        'Batterie faible : manger quelque chose, boire de l’eau, sortir une fois.',
      ),
      mode: 'low',
    ),
    GuideStarter('s5', 'sign', Msg('I stop answering texts.', 'J’arrête de répondre aux textos.')),
    GuideStarter(
      's5',
      'move',
      Msg(
        'I send one “thinking of you” to one person.',
        'J’envoie un « je pense à toi » à une personne.',
      ),
    ),
    GuideStarter(
      's5',
      'sign',
      Msg('My sleep slips past 1 a.m.', 'Je me couche après 1 h du matin.'),
    ),
    GuideStarter(
      's5',
      'move',
      Msg(
        'Screens off at 11, then the wind-down exercise.',
        'Écrans éteints à 23 h, puis l’exercice pour décompresser.',
      ),
    ),
    GuideStarter('s6', 'note', Msg('This has passed before.', 'C’est déjà passé avant.')),
    GuideStarter(
      's6',
      'move',
      Msg(
        'What helps: a blanket, a show I’ve seen, soup.',
        'Ce qui aide : une couverture, une émission que j’ai déjà vue, une soupe.',
      ),
    ),
    GuideStarter(
      's6',
      'note',
      Msg(
        'What doesn’t help: deciding anything big.',
        'Ce qui n’aide pas : prendre une grande décision.',
      ),
    ),
    GuideStarter(
      's7',
      'note',
      Msg(
        'Sam — good for a walk, not for advice.',
        'Sam — bien pour une marche, pas pour des conseils.',
      ),
    ),
    GuideStarter('s7', 'note', Msg('The library by the canal.', 'La bibliothèque près du canal.')),
    GuideStarter(
      's8',
      'note',
      Msg(
        'If I go quiet, a short text is better than a call.',
        'Si je ne donne plus de nouvelles, un court texto vaut mieux qu’un appel.',
      ),
    ),
    GuideStarter(
      's8',
      'note',
      Msg(
        'Please don’t fix it, just stay.',
        'S’il te plaît, n’essaie pas de régler ça, reste juste là.',
      ),
    ),
    GuideStarter('s9', 'note', Msg('Questions I want to ask.', 'Les questions que je veux poser.')),
    GuideStarter(
      's9',
      'note',
      Msg(
        'What I want my provider to know about my sleep.',
        'Ce que je veux dire sur mon sommeil en rendez-vous.',
      ),
    ),
  ];

  // Gentle checks under a line being written: offers, never errors.
  static const fg1 = Msg(
    'This holds a few ideas. Split it into two lines, or keep it as a note?',
    'Il y a plusieurs idées ici. Les séparer en deux lignes, ou garder une note?',
  ); // guide_fg1
  static const fg1Note = Msg('Keep as a note', 'Garder en note'); // guide_fg1_note
  static const fg4 = Msg(
    'A kinder way to say it:',
    'Une façon plus douce de le dire :',
  ); // guide_fg4
  static const fg4Use = Msg('Use this', 'Utiliser celle-ci'); // guide_fg4_use
  static const fg7 = Msg(
    'This might belong in Your record, where it has its own sharing switch.',
    'Ceci pourrait aller dans Votre dossier, qui a son propre réglage de partage.',
  ); // guide_fg7
  static const dismiss = Msg('Keep as is', 'Garder tel quel'); // guide_dismiss
  static const fg5 = Msg('Link it to {label}?', 'Relier à {label}?'); // guide_fg5
  static const fg5Link = Msg('Link', 'Relier'); // guide_fg5_link

  // Links and sign pairs.
  static const linkAria = Msg('Link this line', 'Relier cette ligne'); // guide_link_aria
  static const linkNone = Msg('No link', 'Aucun lien'); // guide_link_none
  static const linkKinds = {
    'practice': Msg('A pause', 'Une pause'),
    'exercise': Msg('An exercise', 'Un exercice'),
    'path': Msg('A path', 'Un parcours'),
    'read': Msg('A read', 'Une lecture'),
  }; // guide_link_*
  static const pairAria = Msg('Answers which sign', 'Répond à quel signe'); // guide_pair_aria
  static const pairNone = Msg('Not paired', 'Sans signe'); // guide_pair_none
  static const pairWhen = Msg('When', 'Quand'); // guide_pair_when

  // A habit's low-battery version, and FG3.
  static const smallVersion = Msg(
    'Low-battery version',
    'Version batterie faible',
  ); // guide_small_version
  static const smallPlaceholderHabit = Msg(
    'e.g. walk to the corner',
    'p. ex. marcher jusqu’au coin de la rue',
  ); // guide_small_ph
  static const smallCounts = Msg(
    'This counts as kept',
    'Cela compte comme une habitude gardée',
  ); // guide_small_counts
  static const fg3 = Msg(
    'This one may need a good day to start. Want a low-battery version too?',
    'Celle-ci demande peut-être une bonne journée pour commencer. Voulez-vous aussi une version batterie faible?',
  ); // guide_fg3
  static const fg3Add = Msg(
    'Add a smaller version',
    'Ajouter une version plus petite',
  ); // guide_fg3_add
  static const linkHabit = Msg('A habit', 'Une habitude'); // guide_link_habit
  static const linkRecord = Msg('A record item', 'Un élément du dossier'); // guide_link_record
  static const fg7Open = Msg('Open Your record', 'Ouvrir Votre dossier'); // guide_fg7_open

  // Earlier versions and the provider notes.
  static const providerInclude = Msg(
    'In my provider notes',
    'Dans mes notes pour mes rendez-vous',
  ); // guide_provider_include
  static const versions = Msg('Earlier versions', 'Versions précédentes'); // guide_versions
  static const versionsHint = Msg(
    'Every save is kept. Bringing one back keeps today’s too.',
    'Chaque enregistrement est gardé. En ramener un garde aussi celui d’aujourd’hui.',
  ); // guide_versions_d
  static const versionLines = Msg('{n} lines', '{n} lignes'); // guide_version_lines
  static const versionRestore = Msg('Bring back', 'Ramener'); // guide_version_restore
  static const versionRestored = Msg('Brought back', 'Ramené'); // guide_version_restored
  static const versionsEmpty = Msg(
    'No earlier versions yet.',
    'Aucune version précédente pour l’instant.',
  ); // guide_versions_empty
}

/// The provider notes (portal.ts record_provider_note, and the web's
/// providerNote.ts labels): the member's own words and counts to hand over.
abstract final class WellnessProviderNote {
  static const title = Msg(
    'Notes for my provider',
    'Notes pour mes rendez-vous',
  ); // record_provider_note
  static const heading = Msg(
    'Notes for my provider',
    'Notes pour mes rendez-vous',
  ); // providerNote title
  static const period = Msg('Period', 'Période');
  static const days = Msg('days', 'jours');
  static const checkins = Msg('Check-ins', 'Bilans');
  static const moodAvg = Msg('average mood', 'humeur moyenne');
  static const energyAvg = Msg('average energy', 'énergie moyenne');
  static const notes = Msg('What I wrote', 'Ce que j’ai écrit');
  static const habits = Msg('What I kept up', 'Ce que j’ai maintenu');
  static const words = Msg('In my words', 'Dans mes mots');
  static const items = Msg('On my record', 'À mon dossier');
  static const kinds = {
    'condition': Msg('Conditions', 'Problèmes de santé'),
    'medication': Msg('Medications', 'Médicaments'),
    'provider': Msg('Providers', 'Professionnels'),
    'treatment': Msg('Treatments', 'Traitements'),
    'event': Msg('Events', 'Événements'),
  }; // providerNote.ts KIND labels
  static const footer = Msg(
    'Self-reported entries from Dutiva Wellness — my own words, not a clinical assessment.',
    'Entrées autodéclarées de Dutiva Mieux-être — mes propres mots, pas une évaluation clinique.',
  );
  static const copy = Msg('Copy', 'Copier'); // record_note_copy
  static const copied = Msg('Copied', 'Copié'); // record_note_copied
}

/// The sections in the order the guide shows them.
const guideSections = ['s1', 's2', 's3', 's4', 's5', 's6', 's7', 's8', 's9'];

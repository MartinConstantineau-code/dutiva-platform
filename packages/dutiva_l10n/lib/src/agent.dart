// How much an assistant may do (ADR-0034), in the words every app shares
// [FR self-authored]. `{assistant}` is this app's assistant (or the app,
// where it has none of its own). Nothing here nudges anyone toward more:
// every choice is worded as plainly as the others.

import 'msg.dart';

/// The first-use question, the settings section, the suggestions and the
/// log, the same words in every app.
abstract final class AgentText {
  // The first-use question (decision 9), asked once.
  static const question = Msg(
    'How much should {assistant} do for you?',
    'Quelle aide voulez-vous de {assistant}?',
  );
  static const questionBody = Msg(
    'You can change this at any time in Settings.',
    'Vous pouvez changer ce choix en tout temps dans les paramètres.',
  );

  // The three levels.
  static const off = Msg('Just let me work', 'Laissez-moi travailler');
  static const offBody = Msg(
    'No suggestions. Everything works by hand.',
    'Aucune suggestion. Tout fonctionne à la main.',
  );
  static const suggest = Msg('Help when I ask', 'Aidez-moi quand je le demande');
  static const suggestBody = Msg(
    '{assistant} looks only when you ask, and every suggestion waits for you.',
    '{assistant} ne regarde que lorsque vous le demandez, et chaque suggestion vous attend.',
  );
  static const prepare = Msg('Do the legwork for me', 'Préparez le travail pour moi');
  static const prepareBody = Msg(
    '{assistant} looks without being asked and prepares suggestions. Nothing changes until you approve.',
    '{assistant} regarde sans que vous le demandiez et prépare des suggestions. Rien ne change sans votre accord.',
  );

  // Settings.
  static const heading = Msg('Help from {assistant}', 'Aide de {assistant}');

  /// The line every app's settings share: one assistant, one way of
  /// working, each app's choice and data its own.
  static const oneDutiva = Msg(
    '{assistant} is part of Dutiva: the same help, working the same way, in every Dutiva app. What you choose here is for this app only, and what {assistant} sees stays here.',
    '{assistant} fait partie de Dutiva : la même aide, de la même façon, dans chaque application Dutiva. Ce que vous choisissez ici ne vaut que pour cette application, et ce que {assistant} voit y reste.',
  );

  /// Over the levels before the person has picked one: the one in force,
  /// marked, works until they do (the desktop audit, 2026-11-30).
  static const notChosen = Msg(
    // [FR self-authored]
    'Not chosen yet: {assistant} works as marked below until you pick a level.',
    'Pas encore choisi : {assistant} fonctionne comme indiqué ci-dessous jusqu’à ce que vous choisissiez un niveau.',
  );
  static const act = Msg('Do it without asking', 'Le faire sans demander');
  static const actBody = Msg(
    'For changes that can be undone. Each one is listed in What {assistant} did, with Undo.',
    'Pour les changements qui peuvent être annulés. Chacun figure dans Ce que {assistant} a fait, avec Annuler.',
  );
  static const actNeedsPrepare = Msg(
    'Available when {assistant} prepares the work for you.',
    'Offert lorsque {assistant} prépare le travail pour vous.',
  );
  static const pause = Msg('Pause {assistant}', 'Mettre {assistant} en pause');
  static const pauseBody = Msg(
    'Nothing new until you turn it back on. What’s already suggested stays for you to decide.',
    'Rien de nouveau tant que vous ne le réactivez pas. Ce qui est déjà suggéré reste à votre décision.',
  );
  static const lookNow = Msg('Look now', 'Regarder maintenant');
  static const lookedNone = Msg('Nothing to suggest right now.', 'Rien à suggérer pour le moment.');
  static const lookedOne = Msg('1 suggestion', '1 suggestion');
  static const lookedMany = Msg('{n} suggestions', '{n} suggestions');

  // Suggestions.
  static const suggestions = Msg('Suggestions', 'Suggestions');
  static const approve = Msg('Do it', 'Le faire');
  static const decline = Msg('No, thanks', 'Non merci');
  static const declined = Msg(
    '{assistant} won’t suggest that again.',
    '{assistant} ne vous le suggérera plus.',
  );

  // The log (decision 5).
  static const log = Msg('What {assistant} did', 'Ce que {assistant} a fait');
  static const logEmpty = Msg('Nothing yet.', 'Rien pour l’instant.');
  static const undo = Msg('Undo', 'Annuler');
  static const undone = Msg('Undone.', 'Annulé.');
  static const byYou = Msg('Done after you approved', 'Fait avec votre accord');
  static const byRule = Msg(
    'Done without asking, as you allowed',
    'Fait sans demander, comme vous l’avez permis',
  );
  static const stateDeclined = Msg('You said no', 'Vous avez refusé');
  static const stateExpired = Msg('Expired without an answer', 'Expirée sans réponse');
  static const stateWithdrawn = Msg(
    'Withdrawn when you changed the setting',
    'Retirée quand vous avez changé le réglage',
  );
  static const stateUndone = Msg('Undone', 'Annulé');
  static const stateFailed = Msg(
    'Not done: things changed since it was suggested',
    'Pas fait : les choses ont changé depuis la suggestion',
  );
  static const cannotUndo = Msg('This can no longer be undone.', 'Ceci ne peut plus être annulé.');

  // "Fewer like this": a whole kind of suggestion stopped on this device.
  static const mute = Msg('Fewer like this', 'Moins de ce genre');
  static const muted = Msg(
    'Got it: no more like this. You can change that in Settings.',
    'Compris : plus de suggestions de ce genre. Vous pouvez changer cela dans les paramètres.',
  );
  static const mutedTitle = Msg('Not suggested any more', 'Plus suggéré');
  static const unmute = Msg('Suggest again', 'Suggérer de nouveau');

  // The weekly look: on a day the person picks, a look as if asked.
  static const weekly = Msg('A weekly look', 'Un coup d’œil chaque semaine');
  static const weeklyBody = Msg(
    'On this day, {assistant} looks and prepares suggestions, even at “Help when I ask”. Nothing is done without you.',
    'Ce jour-là, {assistant} regarde et prépare des suggestions, même au niveau « Aidez-moi quand je le demande ». Rien ne se fait sans vous.',
  );
  static const weeklyOff = Msg('None', 'Aucun');
  static const weeklyLast = Msg(
    'Last weekly look: {date}, {n} suggestions.',
    'Dernier coup d’œil de la semaine : le {date}, {n} suggestions.',
  );
  static const weeklyToday = Msg(
    'Today’s weekly look: {n} suggestions.',
    'Coup d’œil de la semaine, aujourd’hui : {n} suggestions.',
  );

  /// The days, 1 (Monday) to 7.
  static const days = [
    Msg('Mondays', 'Le lundi'),
    Msg('Tuesdays', 'Le mardi'),
    Msg('Wednesdays', 'Le mercredi'),
    Msg('Thursdays', 'Le jeudi'),
    Msg('Fridays', 'Le vendredi'),
    Msg('Saturdays', 'Le samedi'),
    Msg('Sundays', 'Le dimanche'),
  ];

  // "Later" and "Why this?" on each suggestion.
  static const later = Msg('Later', 'Plus tard');
  static const laterSaid = Msg(
    'Set aside. It comes back in {n} days.',
    'Mise de côté. Elle reviendra dans {n} jours.',
  );
  static const why = Msg('Why this?', 'Pourquoi?');
  static const whyLook = Msg(
    '{assistant} found this without being asked, because you chose “Do the legwork for me”.',
    '{assistant} l’a trouvée sans que vous le demandiez, parce que vous avez choisi « Préparez le travail pour moi ».',
  );
  static const whyAsked = Msg(
    'You asked {assistant} to look (“Look now”).',
    'Vous avez demandé à {assistant} de regarder (« Regarder maintenant »).',
  );
  static const whyWeekly = Msg(
    '{assistant} found this in your weekly look.',
    '{assistant} l’a trouvée lors de votre coup d’œil de la semaine.',
  );
  static const whyChat = Msg(
    '{assistant} offered this in a conversation, and it waits here too.',
    '{assistant} l’a proposée dans une conversation, et elle attend ici aussi.',
  );
  static const whyFromOne = Msg(
    'Made on {date} from one of your records, on this device.',
    'Faite le {date} à partir d’un de vos dossiers, sur cet appareil.',
  );
  static const whyFromMany = Msg(
    'Made on {date} from {n} of your records, on this device.',
    'Faite le {date} à partir de {n} de vos dossiers, sur cet appareil.',
  );
  static const whySteps = Msg(
    '“Do it” does all {n} at once.',
    '« Le faire » fait les {n} d’un coup.',
  );
  static const whyExpires = Msg(
    'If you leave it, it goes away on {date}.',
    'Si vous la laissez, elle disparaît le {date}.',
  );

  /// Why a kind waits, or may not.
  static const whyKinds = {
    'record': Msg(
      'It changes a record others can see, so it always waits for you.',
      'Elle modifie un dossier que d’autres voient : elle attend donc toujours votre accord.',
    ),
    'send': Msg(
      'It reaches another person, so it always waits for you.',
      'Elle joint une autre personne : elle attend donc toujours votre accord.',
    ),
    'money': Msg(
      'It’s about money, so it always waits for you.',
      'Elle touche l’argent : elle attend donc toujours votre accord.',
    ),
    'verdict': Msg(
      'It’s a judgment, so it’s only ever a suggestion.',
      'C’est un jugement : ce n’est jamais qu’une suggestion.',
    ),
  };
  static const whyWaits = Msg(
    'Nothing happens unless you say “Do it”.',
    'Rien ne se passe tant que vous ne dites pas « Le faire ».',
  );

  // The organization's ceiling (an admin's, in HR): how far every
  // member's assistant may go, kind by kind. `{limits}` is a list of
  // `kind: level` in these words.
  static const orgLimits = Msg(
    'Your organization sets how far {assistant} may go: {limits}.',
    'Votre organisation fixe jusqu’où {assistant} peut aller : {limits}.',
  );
  static const orgActLimited = Msg(
    'Your organization keeps this from running without asking.',
    'Votre organisation ne permet pas que cela se fasse sans demander.',
  );

  /// The kinds of action, plainly.
  static const kinds = {
    'read': Msg('reading', 'lire'),
    'organize': Msg('organizing', 'classer'),
    'remind': Msg('reminders', 'rappels'),
    'draft': Msg('drafts', 'brouillons'),
    'record': Msg('changing records', 'modifier des dossiers'),
    'send': Msg('reaching other people', 'joindre d’autres personnes'),
    'money': Msg('anything about money', 'tout ce qui touche l’argent'),
    'verdict': Msg('judgments', 'jugements'),
  };

  /// How far the organization lets a kind go.
  static const caps = {
    'off': Msg('off', 'désactivé'),
    'suggest': Msg('only when asked', 'seulement sur demande'),
    'prepare': Msg('prepared for approval', 'préparé pour approbation'),
    'act': Msg('may run without asking', 'peut se faire sans demander'),
  };

  /// [kind] at [level], in a line: `changing records: off`.
  static Msg cap(String kind, String level) {
    final k = kinds[kind] ?? Msg(kind, kind);
    final l = caps[level] ?? Msg(level, level);
    return Msg('${k.en}: ${l.en}', '${k.fr} : ${l.fr}');
  }
}

/// The background look, for the apps that share its switches
/// (`dutiva_notice`) [FR self-authored]. `{assistant}` is the app's
/// assistant. The notification never says what waits.
abstract final class BackgroundText {
  static const sync = Msg(
    'Sync while the app is closed',
    'Synchroniser quand l’application est fermée',
  );
  static const syncHint = Msg(
    'About once an hour, when you’re online. Your changes go out, the latest comes in, and {assistant} looks for what to suggest.',
    'Environ une fois par heure, avec une connexion. Vos changements partent, les nouveautés arrivent, et {assistant} regarde quoi suggérer.',
  );
  static const lookHint = Msg(
    'About once an hour, {assistant} looks for what to suggest, on this device.',
    'Environ une fois par heure, {assistant} regarde quoi suggérer, sur cet appareil.',
  );
  static const lookOnly = Msg(
    'Look while the app is closed',
    'Regarder quand l’application est fermée',
  );
  static const tell = Msg(
    'Tell me when a suggestion waits',
    'Me prévenir quand une suggestion attend',
  );
  static const tellHint = Msg(
    'A quiet notification when {assistant} finds something while the app is closed, at “Do the legwork for me”. It never says what.',
    'Une notification discrète quand {assistant} trouve quelque chose pendant que l’application est fermée, au niveau « Préparez le travail pour moi ». Elle ne dit jamais quoi.',
  );
  static const waitingOne = Msg('A suggestion is waiting for you.', 'Une suggestion vous attend.');
  static const waitingMany = Msg(
    '{n} suggestions are waiting for you.',
    '{n} suggestions vous attendent.',
  );
}

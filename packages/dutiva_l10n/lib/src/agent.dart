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
    'Quelle aide voulez-vous de {assistant} ?',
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
    '{assistant} looks on its own and prepares suggestions. Nothing changes until you approve.',
    '{assistant} regarde sans que vous le demandiez et prépare des suggestions. Rien ne change sans votre accord.',
  );

  // Settings.
  static const heading = Msg('Help from {assistant}', 'Aide de {assistant}');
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
  static const declined = Msg('It won’t suggest that again.', 'Cette suggestion ne reviendra pas.');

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

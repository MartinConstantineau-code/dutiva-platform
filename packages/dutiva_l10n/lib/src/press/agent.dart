part of '../../press.dart';

/// Paige's suggestions (ADR-0034): what Paige prepares from the desk on
/// the device, in Press's words. A follow-up is only a reminder; closing
/// a campaign past its end is the desk's record, and the review queue's
/// items are accepted or dismissed as on their own screen. The levels,
/// the suggestions card and the log are the shared `AgentText`;
/// `{assistant}` is Paige. [FR self-authored]
abstract final class PressAgent {
  // `press.follow_up`: the pitch {subject}, its follow-up due {date}.
  static const followUp = Msg(
    'Follow up on “{subject}”? You planned it for {date}.',
    'Relancer « {subject} »? Vous l’aviez prévu pour le {date}.',
  );
  static const followUpDone = Msg(
    'Opened “{subject}” to follow up',
    '« {subject} » ouvert pour la relance',
  );

  // `press.follow_ups`: {n} of one campaign's follow-ups due, together.
  static const followUps = Msg(
    'Follow up on {n} pitches for “{campaign}”? Their days have come:',
    'Relancer {n} propositions pour « {campaign} »? Le moment prévu est arrivé :',
  );
  static const followUpsDone = Msg(
    'Opened the follow-ups for “{campaign}”',
    'Relances de « {campaign} » ouvertes',
  );

  /// What the switch to run without asking covers: the review queue's
  /// memories, kept on the server and undoable while they are there.
  static const actWhat = Msg(
    'Saves to Paige’s memory what you approve in the review queue.',
    'Garde dans la mémoire de Paige ce que vous approuvez dans la file de révision.',
  );

  // `press.close_campaign`: {name} ended {date} and is still open.
  static const closeCampaign = Msg(
    'Mark “{name}” as done? It ended {date}.',
    'Marquer « {name} » comme terminée? Elle a pris fin le {date}.',
  );
  static const closeCampaignDone = Msg(
    'Marked “{name}” as done',
    '« {name} » marquée comme terminée',
  );

  // `press.server_suggestion`: the review queue's {title}.
  static const server = Msg('From the review queue: {title}', 'De la file de révision : {title}');
  static const serverDone = Msg(
    'Accepted from the review queue: {title}',
    'Accepté de la file de révision : {title}',
  );

  // The organization's ceiling (admins): how far every member's Paige
  // may go, kind by kind, on the organization's screen.
  static const orgTitle = Msg('How far Paige may go here', 'Jusqu’où Paige peut aller ici');
  static const orgNote = Msg(
    'For everyone in this organization. Each person still chooses their own level, and the lower of the two holds.',
    'Pour tout le monde dans cette organisation. Chaque personne choisit toujours son propre niveau, et le plus bas des deux s’applique.',
  );
  static const capEach = Msg('As each person chooses', 'Selon le choix de chaque personne');

  /// Under the settings: what Paige looks at.
  static const what = Msg(
    'Paige looks at follow-ups you planned, campaigns past their end and still open, and the review queue, on this device. Nothing is sent or published, and every suggestion waits for you.',
    'Paige regarde les suivis que vous avez prévus, les campagnes terminées encore ouvertes et la file de révision, sur cet appareil. Rien n’est envoyé ni publié, et chaque suggestion attend votre accord.',
  );
}

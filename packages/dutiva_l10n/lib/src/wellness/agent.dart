part of '../../wellness.dart';

/// Mira's suggestions (ADR-0034): small offers from the member's own week,
/// each finished by them (approving only opens it), nothing ever sent, no
/// count kept against them. The levels and the log are the shared
/// `AgentText`; `{assistant}` is Mira. [FR self-authored]
abstract final class WellnessAgent {
  // `wellness.letter`.
  static const letter = Msg(
    'It’s Sunday. Would you like Mira to write you this week’s letter?',
    'C’est dimanche. Voulez-vous que Mira vous écrive la lettre de la semaine ?',
  );
  static const letterDone = Msg(
    'Mira wrote this week’s letter',
    'Mira a écrit la lettre de la semaine',
  );

  // `wellness.small_version`: the habit's {name}; {n} low-battery days.
  static const smallVersion = Msg(
    'This week had a few low-battery days. Give “{name}” a low-battery version for days like those?',
    'Cette semaine a eu quelques jours à batterie faible. Donner à « {name} » une version batterie faible pour ces jours-là ?',
  );
  static const smallVersionDone = Msg(
    'Opened “{name}” to give it a low-battery version',
    'A ouvert « {name} » pour lui donner une version batterie faible',
  );

  // `wellness.move_reminder`: the reminder's {time}.
  static const moveReminder = Msg(
    'Your check-in reminder comes at {time}, and most days this week the check-in came another time, or not at all, which is fine. Move it to a time that suits you better?',
    'Votre rappel du bilan arrive à {time}, et la plupart des jours cette semaine le bilan s’est fait à un autre moment, ou pas du tout, ce qui est correct. Le déplacer à un moment qui vous convient mieux ?',
  );
  static const moveReminderDone = Msg(
    'Opened your reminders to choose a time',
    'A ouvert vos rappels pour choisir un moment',
  );

  // `chat.keep_memory`: what Mira offered to remember in a conversation
  // on this device, {value}, waiting here too.
  static const keepMemory = Msg(
    'From a conversation: remember “{value}”?',
    'D’une conversation : retenir « {value} » ?',
  );
  static const keepMemoryDone = Msg('Remembered “{value}”', 'A retenu « {value} »');

  /// Under the settings: what Mira looks at.
  static const what = Msg(
    'Mira looks at your week on this device: the Sunday letter, habits on low-battery days, and when your reminder comes. Each suggestion is yours to take or leave, and nothing is sent anywhere.',
    'Mira regarde votre semaine sur cet appareil : la lettre du dimanche, les habitudes les jours à batterie faible et le moment de votre rappel. Chaque suggestion est à vous de prendre ou de laisser, et rien n’est envoyé nulle part.',
  );
}

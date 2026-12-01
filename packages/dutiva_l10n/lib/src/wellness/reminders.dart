// Ported from the Wellness repo, src/i18n/messages/portal.ts (you_notify_*):
// reminders on You. One quiet push at the member's time, never about
// something already done; the push carries no words (the service worker
// has its own fixed line).

part of '../../wellness.dart';

/// Reminders: the member's rhythm for one quiet daily push.
abstract final class WellnessReminders {
  static const title = Msg('Reminders', 'Rappels'); // you_notify_t
  static const intro = Msg(
    'You set the rhythm — one quiet ping at the time you choose, and never about something already done. If ignored, it simply expires.',
    'Vous choisissez le rythme — un rappel discret à l’heure que vous fixez, et jamais pour quelque chose de déjà fait. Sans réponse, il s’efface.',
  ); // you_notify_b
  static const checkin = Msg('Daily check-in', 'Bilan du jour'); // you_notify_checkin
  static const checkinHint = Msg(
    'A quiet ping only if today’s check-in isn’t done yet.',
    'Un rappel discret seulement si le bilan du jour n’est pas encore fait.',
  ); // you_notify_checkin_d
  static const habits = Msg('Open habits', 'Habitudes ouvertes'); // you_notify_habits
  static const habitsHint = Msg(
    'Included in the same ping when a habit is still open for the day.',
    'Inclus dans le même rappel quand une habitude reste ouverte pour la journée.',
  ); // you_notify_habits_d
  static const time = Msg('Remind me at', 'Me rappeler à'); // you_notify_time
  static const days = Msg('On these days', 'Ces jours-ci'); // you_notify_days
  /// Monday first, space-separated: one short label per day.
  static const weekdays = Msg('Mo Tu We Th Fr Sa Su', 'Lu Ma Me Je Ve Sa Di'); // you_notify_wd
  static const quiet = Msg('Quiet week', 'Semaine sans rappel'); // you_notify_quiet
  static const quietHint = Msg(
    'Paused — reminders resume on their own after this date, or resume now.',
    'En pause — les rappels reprennent seuls après cette date, ou reprenez maintenant.',
  ); // you_notify_quiet_d
  static const quietUntil = Msg(
    'Quiet until {date} — resume',
    'En pause jusqu’au {date} — reprendre',
  ); // you_notify_quiet_off
  static const unsupported = Msg(
    'This browser can’t send reminders — on iPhone they need the app added to your Home Screen.',
    'Ce navigateur ne peut pas envoyer de rappels — sur iPhone, il faut ajouter l’application à l’écran d’accueil.',
  ); // you_notify_unsupported
  static const denied = Msg(
    'Notifications are blocked in this browser — allow them in the site settings to use reminders.',
    'Les notifications sont bloquées dans ce navigateur — autorisez-les dans les réglages du site pour utiliser les rappels.',
  ); // you_notify_denied
  static const deviceOnly = Msg(
    'Your record stays on this device, so we can’t tell when today’s check-in is done — a reminder may still fire after you’ve done it. Sync makes them exact.',
    'Votre dossier reste sur cet appareil — impossible de savoir si le bilan du jour est fait, donc un rappel peut partir après coup. La synchronisation les rend exacts.',
  ); // you_notify_device_d
  static const saveError = Msg(
    'That didn’t save — check your connection and try again.',
    'Ça n’a pas été enregistré — vérifiez la connexion et réessayez.',
  ); // you_notify_save_error
}

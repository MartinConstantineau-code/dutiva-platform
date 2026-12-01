part of '../../press.dart';

/// The Desk: one glance at the desk's state, from stored rows only.
abstract final class PressDesk {
  static const title = Msg('Today at the desk', 'Aujourd’hui au bureau'); // [FR self-authored]
  static const activeCampaigns = Msg('Active campaigns', 'Campagnes actives'); // [FR self-authored]
  static const scheduledWeek = Msg(
    'Scheduled this week',
    'Prévu cette semaine',
  ); // [FR self-authored]
  static const coverage30 = Msg(
    'Coverage, last 30 days',
    'Retombées, 30 derniers jours',
  ); // [FR self-authored]
  static const pitchesWaiting = Msg(
    'Pitches awaiting a reply',
    'Propositions en attente',
  ); // [FR self-authored]
  static const promptsCited = Msg(
    'AI answers citing you',
    'Réponses d’IA qui vous citent',
  ); // [FR self-authored]
  static const comingUp = Msg('Coming up', 'À venir'); // [FR self-authored]
  static const nothingComing = Msg(
    'Nothing is scheduled in the next two weeks.',
    'Rien n’est prévu dans les deux prochaines semaines.',
  ); // [FR self-authored]
  static const latestCoverage = Msg('Latest coverage', 'Dernières retombées'); // [FR self-authored]
  static const noCoverage = Msg(
    // [FR self-authored]
    'No coverage logged yet. Log a mention in Signal when your organization gets coverage.',
    'Aucune retombée consignée pour l’instant. Ajoutez une mention dans Échos quand on parle de votre organisation.',
  );
  static const emptyDesk = Msg(
    // [FR self-authored]
    'Your desk is empty. Start with a campaign in Plan, a release in Studio, or your contacts in Media.',
    'Votre bureau est vide. Commencez par une campagne dans Plan, un communiqué dans Studio ou vos contacts dans Médias.',
  );
}

/// The calendar, as Plan shows it.
abstract final class PressCalendar {
  static const title = Msg('Calendar', 'Calendrier'); // [FR self-authored]
  static const previous = Msg('Previous month', 'Mois précédent'); // [FR self-authored]
  static const next = Msg('Next month', 'Mois suivant'); // [FR self-authored]
  static const none = Msg(
    'Nothing dated this month.',
    'Rien de daté ce mois-ci.',
  ); // [FR self-authored]
  static const note = Msg(
    // [FR self-authored]
    'Campaign spans, scheduled content, release dates and pitch follow-ups. Change a date in its own record.',
    'Durées des campagnes, contenus prévus, dates des communiqués et relances. Une date se change dans sa propre fiche.',
  );
  static const kinds = {
    'campaign': Msg('Campaign', 'Campagne'), // [FR self-authored]
    'content': Msg('Content', 'Contenu'), // [FR self-authored]
    'release': Msg('Release', 'Communiqué'), // [FR self-authored]
    'pitch': Msg('Follow-up', 'Relance'), // [FR self-authored]
  };
}

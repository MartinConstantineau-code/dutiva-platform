// Story's twelve-week mood chart (S3b, new — not ported from the web):
// the member's mood in words across twelve weeks, in four named
// seasons. Words, never numbers: nothing here is scored, averaged or
// ranked, and a day with no check-in — or a check-in with no mood
// picked — is a gap, never a low mood. All French is [FR self-authored].

part of '../../wellness.dart';

/// The mood chart in Story: the river, its seasons, and the words that
/// stand in for it when the picture cannot be seen.
abstract final class WellnessStory {
  static const chartTitle = Msg(
    'Your mood, twelve weeks',
    'Votre humeur, douze semaines',
  ); // [FR self-authored]

  static const chartCaption = Msg(
    'The last twelve weeks, oldest on the left.',
    'Les douze dernières semaines, les plus anciennes à gauche.',
  ); // [FR self-authored]

  /// No check-ins at all in the twelve weeks: an honest empty state,
  /// not a blank hole.
  static const chartEmpty = Msg(
    'Nothing here yet. Your days will gather here as you check in.',
    'Rien ici pour l’instant. Vos journées se rassembleront ici au fil de vos bilans.',
  ); // [FR self-authored]

  /// The seasons, oldest first: each covers three weeks, four across
  /// the twelve. Plain, warm and non-clinical — seasons of a journey,
  /// not grades — and the names live here so renaming them is a
  /// strings change, not a code change. Martin's to rename on review.
  static const seasonFirstSteps = Msg('First steps', 'Premiers pas'); // [FR self-authored]
  static const seasonFindingFooting = Msg(
    'Finding footing',
    'Trouver ses marques',
  ); // [FR self-authored]
  static const seasonSettlingIn = Msg('Settling in', 'S’installer'); // [FR self-authored]
  static const seasonCarryingOn = Msg('Carrying on', 'Continuer'); // [FR self-authored]

  /// The four seasons, oldest first.
  static const seasons = [
    seasonFirstSteps,
    seasonFindingFooting,
    seasonSettlingIn,
    seasonCarryingOn,
  ];

  /// The chart in words: which mood words appear. Fill {words} with
  /// the words, in the scale's order, joined with commas.
  static const summaryWords = Msg(
    'Over the last twelve weeks, your check-ins said: {words}.',
    'Au cours des douze dernières semaines, vos bilans disaient : {words}.',
  ); // [FR self-authored]

  /// Check-ins exist, but none of them picked a mood word.
  static const summaryNoWords = Msg(
    'Over the last twelve weeks, you checked in without picking a mood word.',
    'Au cours des douze dernières semaines, vous avez fait vos bilans sans choisir de mot pour votre humeur.',
  ); // [FR self-authored]

  /// Where the gaps are, by season name. Fill {seasons} with the
  /// season names, joined with commas.
  static const summaryGaps = Msg(
    'Days without a check-in appear in {seasons}.',
    'Des journées sans bilan apparaissent pendant {seasons}.',
  ); // [FR self-authored]

  /// No gaps at all: every day in the window has a mood.
  static const summaryNoGaps = Msg(
    'Every day in these twelve weeks has a check-in.',
    'Chaque journée de ces douze semaines a son bilan.',
  ); // [FR self-authored]

  /// The milestone timeline in Story: the journey as moments, newest
  /// first. A milestone names a moment — a path finished, a moment
  /// added to the record — and never counts, ranks or totals anything.
  static const milestonesTitle = Msg('Milestones', 'Étapes marquantes'); // [FR self-authored]

  /// The record items a day gathers, in Your days: a small label over
  /// the day's items, so the grouping reads as one row per day.
  static const daysRecordLabel = Msg('From your record', 'De votre dossier'); // [FR self-authored]

  /// No milestones yet: an honest empty state, not a blank hole.
  static const milestonesEmpty = Msg(
    'Nothing here yet. Paths you finish and moments you add to your record will gather here.',
    'Rien ici pour l’instant. Les chemins que vous terminez et les moments que vous ajoutez à votre dossier se rassembleront ici.',
  ); // [FR self-authored]

  /// A finished path, on its finish date. Fill {path} with the path's
  /// title, in the member's language.
  static const milestonePathFinished = Msg(
    'Finished the path {path}',
    'Chemin {path} terminé',
  ); // [FR self-authored]
}

part of '../../hr.dart';

/// Guided workflows and knowledge (ADR-0020). [FR self-authored]; the
/// flows' and guides' own words come from the core's library, authored in
/// both languages in the HR web app.
abstract final class HrFlows {
  static const title = Msg('Decide it step by step.', 'Décider, étape par étape.');
  static const intro = Msg(
    'Each workflow asks one thing at a time, shows what to watch, and ends with what to do and which document makes it official. Runs stay on this device.',
    'Chaque processus pose une question à la fois, signale ce qui demande de l’attention, puis indique quoi faire et quel document l’officialise. Les parcours restent sur cet appareil.',
  );
  static const calculators = Msg('Calculators', 'Calculateurs');
  static const guided = Msg('Guided decisions', 'Décisions guidées');
  static const inProgress = Msg('Your runs', 'Vos parcours');
  static const minutes = Msg('About {n} min', 'Environ {n} min');
  static const continueStep = Msg('Continue', 'Continuer');
  static const back = Msg('Back', 'Retour');
  static const enter = Msg('Enter', 'Entrer');
  static const badNumber = Msg(
    'Enter a number of zero or more (whole, unless it is an amount).',
    'Entrez un nombre de zéro ou plus (entier, sauf pour un montant).',
  );
  static const watch = Msg('Watch for', 'Attention');
  static const done = Msg('Where this leads', 'Où cela mène');
  static const makeOfficial = Msg('Make it official', 'L’officialiser');
  static const score = Msg('Score: {n} / 100', 'Résultat : {n} / 100');
  static const yourPath = Msg('Your path', 'Votre parcours');
  static const restart = Msg('Start again', 'Recommencer');
  static const forget = Msg('Forget this run', 'Oublier ce parcours');
  static const complete = Msg('Finished', 'Terminé');

  static const knowledgeTitle = Msg('Know where you stand.', 'Savoir où vous en êtes.');
  static const guides = Msg('Guides', 'Guides');
  static const articles = Msg('In brief', 'En bref');
  static const lawChanges = Msg('Law changes', 'Changements de loi');
  static const lawEmpty = Msg(
    'No changes noticed lately in the laws Dutiva watches.',
    'Aucun changement récent dans les lois que surveille Dutiva.',
  );
  static const machine = Msg(
    'Summarized by software; not yet reviewed by a person. Read the source.',
    'Résumé par un logiciel; pas encore révisé par une personne. Consultez la source.',
  );
  static const readSource = Msg('Read the source', 'Consulter la source');
  static const readingMinutes = Msg('{n} min read', '{n} min de lecture');
  static const instead = Msg('Instead', 'Plutôt');
  static const notThis = Msg('Not this', 'Pas ceci');
  static const notes = Msg('By jurisdiction', 'Selon la juridiction');
  static const related = Msg('Use with', 'À utiliser avec');
}

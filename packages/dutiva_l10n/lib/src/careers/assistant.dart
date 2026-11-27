part of '../../careers.dart';

/// Claire's suggestions (ADR-0034): each package the job-search agent
/// prepared, waiting for the candidate's tap. Applying on their behalf
/// happens only with their recorded consent. The levels, the suggestions card and
/// the log are the shared `AgentText`; `{assistant}` is Claire.
/// [FR self-authored]
abstract final class CareersAssistant {
  // `careers.send_package`: the role {title} at {company}, a {score} match.
  static const sendPackage = Msg(
    'Send your application for {title} at {company}? The agent prepared a tailored résumé and cover letter; read them on the agent’s page first.',
    'Envoyer votre candidature pour {title} chez {company} ? L’agent a préparé un CV adapté et une lettre de motivation; lisez-les d’abord sur la page de l’agent.',
  );
  static const sendPackageScored = Msg(
    'Send your application for {title} at {company} ({score}% match)? The agent prepared a tailored résumé and cover letter; read them on the agent’s page first.',
    'Envoyer votre candidature pour {title} chez {company} (correspondance de {score} %) ? L’agent a préparé un CV adapté et une lettre de motivation; lisez-les d’abord sur la page de l’agent.',
  );
  static const sendPackageDone = Msg(
    'Sent your application for {title} at {company}',
    'A envoyé votre candidature pour {title} chez {company}',
  );

  // The log's notes of the candidate's consent: given (with the daily
  // {cap}) and withdrawn.
  static const consented = Msg(
    'You agreed to applications sent in your name, up to {cap} a day',
    'Vous avez accepté que des candidatures soient envoyées en votre nom, jusqu’à {cap} par jour',
  );
  static const withdrawn = Msg(
    'You stopped applications sent in your name',
    'Vous avez arrêté les candidatures envoyées en votre nom',
  );

  /// Under the settings: what Claire suggests.
  static const what = Msg(
    'Claire shows each application the job-search agent prepared and that waits for you, to send or skip. Only if you agreed to it on the agent’s page does the agent send any on its own.',
    'Claire montre chaque candidature préparée par l’agent de recherche d’emploi qui vous attend, pour l’envoyer ou la laisser. L’agent n’en envoie de lui-même que si vous l’avez accepté sur sa page.',
  );
}

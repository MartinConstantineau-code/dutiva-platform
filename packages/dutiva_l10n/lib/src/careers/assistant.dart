part of '../../careers.dart';

/// Claire's suggestions (ADR-0034): each package the job-search agent
/// prepared, waiting for the candidate's tap. Applying on their behalf is
/// retired: every application waits. The levels, the suggestions card and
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

  // `careers.auto_submit_retired`, in the log and on the agent's page.
  static const retired = Msg(
    'Applying on your behalf was turned off: each application now waits for you to approve it.',
    'La candidature en votre nom a été désactivée : chaque candidature attend maintenant votre accord.',
  );

  /// Under the settings: what Claire suggests.
  static const what = Msg(
    'Claire shows each application the job-search agent prepared, for you to send or skip. Nothing is ever sent without your tap.',
    'Claire montre chaque candidature préparée par l’agent de recherche d’emploi, pour que vous l’envoyiez ou la laissiez. Rien n’est jamais envoyé sans votre accord.',
  );
}

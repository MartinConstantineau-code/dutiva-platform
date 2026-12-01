part of '../../sentinel.dart';

/// Watch, Findings and Intel: what the sweep found and what a person does
/// about it.
abstract final class SentinelFindings {
  // Watch.
  static const watchIntro = Msg(
    'What the last sweep found, and what changed since.',
    'Ce que la dernière ronde a trouvé, et ce qui a changé depuis.',
  ); // [FR self-authored]
  static const noMark = Msg(
    // [FR self-authored]
    'No posture score yet. The daily check computes one once your assets have checks; you can also run them now.',
    'Aucun score de posture pour l’instant. La ronde quotidienne en calcule un dès que vos actifs ont des vérifications; vous pouvez aussi les lancer maintenant.',
  );
  static const posture = Msg('Posture', 'Posture'); // [FR self-authored]
  static const score = Msg('{score} out of 100', '{score} sur 100'); // [FR self-authored]
  static const change = Msg(
    '{delta} since the previous score',
    '{delta} depuis le score précédent',
  ); // [FR self-authored]
  static const bands = {
    'strong': Msg('Strong', 'Solide'), // [FR self-authored]
    'guarded': Msg('Guarded', 'À surveiller'), // [FR self-authored]
    'exposed': Msg('Exposed', 'Exposée'), // [FR self-authored]
    'critical': Msg('Critical', 'Critique'), // [FR self-authored]
  };
  static const nothingDetected = Msg(
    // [FR self-authored]
    'Nothing detected by the checks that ran. That isn’t a guarantee: coverage is what your checks cover.',
    'Rien de détecté par les vérifications effectuées. Ce n’est pas une garantie : la couverture est celle de vos vérifications.',
  );
  static const changed = Msg('Since yesterday', 'Depuis hier'); // [FR self-authored]
  static const newToday = Msg('New', 'Nouveaux'); // [FR self-authored]
  static const reopened = Msg('Reopened', 'Rouverts'); // [FR self-authored]
  static const resolvedToday = Msg('Resolved', 'Résolus'); // [FR self-authored]
  static const expiring = Msg('Expiring soon', 'Échéance proche'); // [FR self-authored]
  static const unverified = Msg('Not verified', 'Non vérifiés'); // [FR self-authored]
  static const queue = Msg('To triage', 'À trier'); // [FR self-authored]
  static const queueEmpty = Msg(
    'Nothing waiting for triage.',
    'Rien en attente de tri.',
  ); // [FR self-authored]
  static const lastSweep = Msg('Last sweep {when}', 'Dernière ronde {when}'); // [FR self-authored]
  static const noSweep = Msg(
    'No sweep has run yet.',
    'Aucune ronde n’a encore eu lieu.',
  ); // [FR self-authored]
  static const heartbeatLate = Msg(
    'The daily sweep is late. Run the checks now, or wait for the next one.',
    'La ronde quotidienne est en retard. Lancez les vérifications maintenant ou attendez la prochaine.',
  ); // [FR self-authored]
  static const runChecks = Msg('Run the checks', 'Lancer les vérifications'); // [FR self-authored]
  static const ran = Msg(
    'The checks ran.',
    'Les vérifications ont été lancées.',
  ); // [FR self-authored]
  static const review = Msg('To review', 'À examiner'); // [FR self-authored]
  static const reviewInSuggestions = Msg(
    'Everything here waits in Vigil’s suggestions, above.',
    'Tout ce qui est ici attend dans les suggestions de Vigil, plus haut.',
  ); // [FR self-authored]
  static const reviewEmpty = Msg('Nothing to review.', 'Rien à examiner.'); // [FR self-authored]
  static const accept = Msg('Accept', 'Accepter'); // [FR self-authored]
  static const dismiss = Msg('Dismiss', 'Écarter'); // [FR self-authored]
  static const accepted = Msg('Accepted.', 'Accepté.'); // [FR self-authored]
  static const suggestionKinds = {
    'check_add': Msg('A check to add', 'Une vérification à ajouter'), // [FR self-authored]
    'check_tune': Msg('A check to adjust', 'Une vérification à ajuster'), // [FR self-authored]
    'watch_add': Msg('Something to watch', 'Quelque chose à surveiller'), // [FR self-authored]
    'remediation': Msg('A plan to fix', 'Un plan de correction'), // [FR self-authored]
    'control_map': Msg(
      'Evidence for a control',
      'Une preuve pour un contrôle',
    ), // [FR self-authored]
    'control_note': Msg('A control note', 'Une note de contrôle'), // [FR self-authored]
    'risk_accept': Msg('A risk to accept', 'Un risque à accepter'), // [FR self-authored]
    'attestation_nudge': Msg(
      'An attestation lapsing',
      'Une attestation qui échoit',
    ), // [FR self-authored]
    'memory': Msg('Something to remember', 'Une chose à retenir'), // [FR self-authored]
    'extraction': Msg('Read from a file', 'Lu dans un fichier'), // [FR self-authored]
    'vigil_action': Msg('Proposed by Vigil', 'Proposé par Vigil'), // [FR self-authored]
  };

  // Findings.
  static const intro = Msg(
    'What the checks found. A finding resolves only when its check passes again.',
    'Ce que les vérifications ont trouvé. Un constat se résout seulement quand sa vérification réussit de nouveau.',
  ); // [FR self-authored]
  static const empty = Msg(
    // [FR self-authored]
    'No findings. Nothing was detected by the checks that ran, which isn’t a guarantee.',
    'Aucun constat. Rien n’a été détecté par les vérifications effectuées, ce qui n’est pas une garantie.',
  );
  static const open = Msg('Open', 'Ouverts'); // [FR self-authored]
  static const closed = Msg('Closed', 'Fermés'); // [FR self-authored]
  static const severities = {
    'critical': Msg('Critical', 'Critique'), // [FR self-authored]
    'high': Msg('High', 'Élevée'), // [FR self-authored]
    'medium': Msg('Medium', 'Moyenne'), // [FR self-authored]
    'low': Msg('Low', 'Faible'), // [FR self-authored]
    'info': Msg('Information', 'Information'), // [FR self-authored]
  };
  static const statuses = {
    'new': Msg('New', 'Nouveau'), // [FR self-authored]
    'acknowledged': Msg('Acknowledged', 'Pris en compte'), // [FR self-authored]
    'dismissed': Msg('Dismissed', 'Écarté'), // [FR self-authored]
    'resolved': Msg('Resolved', 'Résolu'), // [FR self-authored]
    'reopened': Msg('Reopened', 'Rouvert'), // [FR self-authored]
  };
  static const finding = Msg('Finding', 'Constat'); // [FR self-authored]
  static const observed = Msg('Observed', 'Observé'); // [FR self-authored]
  static const expected = Msg('Expected', 'Attendu'); // [FR self-authored]
  static const firstSeen = Msg(
    'First seen {when}',
    'Vu pour la première fois {when}',
  ); // [FR self-authored]
  static const lastSeen = Msg(
    'Last seen {when}',
    'Vu pour la dernière fois {when}',
  ); // [FR self-authored]
  static const resolvedOn = Msg(
    'Resolved {when}: its check passed.',
    'Résolu {when} : sa vérification a réussi.',
  ); // [FR self-authored]
  static const onAsset = Msg('On {asset}', 'Sur {asset}'); // [FR self-authored]
  static const orgWide = Msg(
    'The whole organization',
    'Toute l’organisation',
  ); // [FR self-authored]
  static const acknowledge = Msg('Acknowledge', 'Prendre en compte'); // [FR self-authored]
  static const dismissFinding = Msg('Dismiss', 'Écarter'); // [FR self-authored]
  static const triageNote = Msg('Note (why)', 'Note (pourquoi)'); // [FR self-authored]
  static const dismissNote = Msg(
    'A dismissed finding stays quiet for 30 days; if the problem is still there, it comes back.',
    'Un constat écarté reste silencieux 30 jours; si le problème est toujours là, il revient.',
  ); // [FR self-authored]
  static const history = Msg('History', 'Historique'); // [FR self-authored]
  static const actors = {
    'sweep': Msg('the sweep', 'la ronde'), // [FR self-authored]
    'user': Msg('a person', 'une personne'), // [FR self-authored]
  };
  static const event = Msg('{to}, by {actor}', '{to}, par {actor}'); // [FR self-authored]
  static const acceptRisk = Msg('Accept the risk', 'Accepter le risque'); // [FR self-authored]
  static const acceptRiskIntro = Msg(
    // [FR self-authored]
    'A formal, reasoned acceptance, for at most a year. When it lapses, the finding comes back if the problem is still there.',
    'Une acceptation formelle et motivée, pour un an au plus. À son échéance, le constat revient si le problème est toujours là.',
  );
  static const reason = Msg('Reason', 'Raison'); // [FR self-authored]
  static const until = Msg('Until', 'Jusqu’au'); // [FR self-authored]
  static const riskAccepted = Msg(
    'Risk accepted until {when}',
    'Risque accepté jusqu’au {when}',
  ); // [FR self-authored]
  static const revoke = Msg(
    'Revoke the acceptance',
    'Révoquer l’acceptation',
  ); // [FR self-authored]
  static const revoked = Msg('Acceptance revoked', 'Acceptation révoquée'); // [FR self-authored]

  // Intel.
  static const intelIntro = Msg(
    'Advisories matched to your declared software and watch list first, then the public feed.',
    'Les avis liés à vos logiciels déclarés et à votre liste de veille d’abord, puis le flux public.',
  ); // [FR self-authored]
  static const intelEmpty = Msg(
    'The feed is empty here until the first sweep reads it.',
    'Le flux est vide ici jusqu’à ce que la première ronde le lise.',
  ); // [FR self-authored]
  static const matched = Msg('Matches your estate', 'Touche votre parc'); // [FR self-authored]
  static const feed = Msg('The public feed', 'Le flux public'); // [FR self-authored]
  static const exploited = Msg(
    'Known to be exploited',
    'Exploitation connue',
  ); // [FR self-authored]
  static const cvss = Msg('CVSS {score}', 'CVSS {score}'); // [FR self-authored]
  static const published = Msg('Published {when}', 'Publié {when}'); // [FR self-authored]
  static const affects = Msg('Affects {assets}', 'Touche {assets}'); // [FR self-authored]
  static const readMore = Msg('Read the advisory', 'Lire l’avis'); // [FR self-authored]
  static const sources = {
    'nvd': Msg('NVD', 'NVD'),
    'kev': Msg('CISA KEV', 'CISA KEV'),
    'ghsa': Msg('GitHub advisories', 'Avis GitHub'), // [FR self-authored]
    'advisory': Msg('Advisory', 'Avis'), // [FR self-authored]
  };
  static const englishOnly = Msg(
    'Published in English only.',
    'Publié en anglais seulement.',
  ); // [FR self-authored]
}

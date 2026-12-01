part of '../../sentinel.dart';

/// Standing: the posture over time, the compliance ledger, attestations.
abstract final class SentinelStanding {
  static const intro = Msg(
    'The record: how the posture moved, what the evidence shows, what people attested.',
    'Le dossier : comment la posture a évolué, ce que montrent les preuves, ce que les gens ont attesté.',
  ); // [FR self-authored]
  static const curve = Msg('The last 30 scores', 'Les 30 derniers scores'); // [FR self-authored]
  static const curveEmpty = Msg(
    'No scores yet: the curve starts with the first daily check.',
    'Aucun score pour l’instant : la courbe commence avec la première ronde.',
  ); // [FR self-authored]
  static const curveLabel = Msg(
    'Posture from {from} to {to}: {first} then {last} out of 100.',
    'Posture du {from} au {to} : {first} puis {last} sur 100.',
  ); // [FR self-authored]
  static const components = Msg('What makes it up', 'Ce qui la compose'); // [FR self-authored]
  static const componentNames = {
    'exposure': Msg('Exposure', 'Exposition'), // [FR self-authored]
    'vulnerabilities': Msg('Vulnerabilities', 'Vulnérabilités'), // [FR self-authored]
    'hygiene': Msg('Hygiene', 'Hygiène'), // [FR self-authored]
    'compliance': Msg('Compliance evidence', 'Preuves de conformité'), // [FR self-authored]
  };
  static const counted = Msg(
    'Computed from {n} open findings: {critical} critical, {high} high, {medium} medium, {low} low.',
    'Calculée sur {n} constats ouverts : {critical} critiques, {high} élevés, {medium} moyens, {low} faibles.',
  ); // [FR self-authored]
  static const ledger = Msg('Controls', 'Contrôles'); // [FR self-authored]
  static const ledgerIntro = Msg(
    // [FR self-authored]
    'Evidence for each control in a framework. Passing checks and current attestations add evidence on their own; an owner or admin assesses the rest. This records evidence; it certifies nothing.',
    'Des preuves pour chaque contrôle d’un référentiel. Les vérifications réussies et les attestations à jour en ajoutent d’elles-mêmes; une personne propriétaire ou administratrice évalue le reste. Ceci consigne des preuves; cela n’atteste rien.',
  );
  static const frameworks = {
    'cybersecure_ca': Msg('CyberSecure Canada', 'CyberSécuritaire Canada'), // [FR self-authored]
    'dutiva': Msg('Dutiva’s set', 'L’ensemble Dutiva'), // [FR self-authored]
  };
  static const ledgerEmpty = Msg(
    'The catalogue arrives with the first sync.',
    'Le catalogue arrive avec la première synchronisation.',
  ); // [FR self-authored]
  static const controlStatus = {
    'unassessed': Msg('Not assessed', 'Non évalué'), // [FR self-authored]
    'met': Msg('Met', 'Satisfait'), // [FR self-authored]
    'partial': Msg('In part', 'En partie'), // [FR self-authored]
    'gap': Msg('Gap', 'Écart'), // [FR self-authored]
    'not_applicable': Msg('Doesn’t apply', 'Ne s’applique pas'), // [FR self-authored]
  };
  static const bySweep = Msg('From the evidence', 'D’après les preuves'); // [FR self-authored]
  static const byPerson = Msg(
    'Assessed by a person',
    'Évalué par une personne',
  ); // [FR self-authored]
  static const evidence = Msg('{n} pieces of evidence', '{n} preuves'); // [FR self-authored]
  static const closedBy = Msg('What closes it', 'Ce qui le satisfait'); // [FR self-authored]
  static const assess = Msg('Assess', 'Évaluer'); // [FR self-authored]
  static const assessNote = Msg('Note', 'Note'); // [FR self-authored]
  static const attestations = Msg('Attestations', 'Attestations'); // [FR self-authored]
  static const attestationsEmpty = Msg(
    // [FR self-authored]
    'Nothing attested. An attestation is a person confirming that something is true, like multi-factor sign-in on an account; it lasts 90 days at most.',
    'Rien d’attesté. Une attestation est une personne qui déclare qu’une chose est vraie, comme la connexion multifacteur sur un compte; elle dure 90 jours au plus.',
  );
  static const attest = Msg('Attest', 'Attester'); // [FR self-authored]
  static const claim = Msg('What’s true', 'Ce qui est vrai'); // [FR self-authored]
  static const claims = {
    'mfa': Msg(
      'Multi-factor sign-in is on',
      'La connexion multifacteur est active',
    ), // [FR self-authored]
    'patch_current': Msg(
      'Updates are current',
      'Les mises à jour sont faites',
    ), // [FR self-authored]
    'disk_encrypted': Msg('The disk is encrypted', 'Le disque est chiffré'), // [FR self-authored]
    'screen_lock': Msg('The screen locks', 'L’écran se verrouille'), // [FR self-authored]
    'firewall': Msg('The firewall is on', 'Le pare-feu est actif'), // [FR self-authored]
    'backup_tested': Msg(
      'A backup was restored as a test',
      'Une sauvegarde a été restaurée pour essai',
    ), // [FR self-authored]
    'review_done': Msg('A review was done', 'Un examen a été fait'), // [FR self-authored]
    'training_done': Msg('Training was done', 'La formation a été suivie'), // [FR self-authored]
  };
  static const subject = Msg('About', 'Au sujet de'); // [FR self-authored]
  static const holdsUntil = Msg(
    'Valid until {when}',
    'Valide jusqu’au {when}',
  ); // [FR self-authored]
  static const lapsed = Msg('Lapsed {when}', 'Échue le {when}'); // [FR self-authored]
}

part of '../../sentinel.dart';

/// Vigil's suggestions (ADR-0034): what it prepares from the estate on the
/// device, in Sentinel's words. Findings stay findings: an acknowledgement
/// or a risk accepted again is a suggestion shown only when the member
/// asks, and nothing Vigil prepares runs without a person's approval. The
/// levels, the suggestions card and the log are the shared `AgentText`;
/// `{assistant}` is Vigil. [FR self-authored]
abstract final class SentinelAgent {
  // `sentinel.renew_risk`: the finding's {title}, the accept lapses {date}.
  static const renewRisk = Msg(
    'Accept the risk on “{title}” again for 90 days, for the same reason? It lapses {date}.',
    'Accepter de nouveau le risque sur « {title} » pour 90 jours, pour la même raison? Il expire le {date}.',
  );
  static const renewRiskDone = Msg(
    'Accepted the risk on “{title}” again for 90 days',
    'Risque sur « {title} » accepté de nouveau pour 90 jours',
  );

  // `sentinel.renew_attestation`: {claim} (in words) for {what}, lapsing {date}.
  static const renewAttestation = Msg(
    'Attest again that “{claim}” for {what}? Your attestation lapses {date}. Approve only if it’s still true.',
    'Attester de nouveau « {claim} » pour {what}? Votre attestation expire le {date}. N’approuvez que si c’est toujours vrai.',
  );
  static const renewAttestationDone = Msg(
    'Attested again that “{claim}” for {what}',
    'Attestation renouvelée : « {claim} » pour {what}',
  );

  // `sentinel.acknowledge`: a {severity} finding, {title}, waiting {days} days.
  static const acknowledge = Msg(
    'Mark “{title}” ({severity}) as acknowledged? No one has looked at it in {days} days.',
    'Marquer « {title} » ({severity}) comme pris en compte? Personne ne l’a regardé depuis {days} jours.',
  );
  static const acknowledgeDone = Msg(
    'Marked “{title}” as acknowledged',
    '« {title} » marqué comme pris en compte',
  );

  // `sentinel.server_suggestion`: the review queue's {title}.
  static const server = Msg('From the review queue: {title}', 'De la file de révision : {title}');
  static const serverDone = Msg(
    'Accepted from the review queue: {title}',
    'Accepté de la file de révision : {title}',
  );

  // The organization's ceiling (admins): how far every member's Vigil
  // may go, kind by kind, on the organization's screen.
  static const orgTitle = Msg('How far Vigil may go here', 'Jusqu’où Vigil peut aller ici');
  static const orgNote = Msg(
    'For everyone in this organization. Each person still chooses their own level, and the stricter of the two applies.',
    'Pour tout le monde dans cette organisation. Chaque personne choisit toujours son propre niveau, et le plus strict des deux s’applique.',
  );
  static const capEach = Msg('As each person chooses', 'Selon le choix de chaque personne');

  /// Under the settings: what Vigil looks at.
  static const what = Msg(
    'Vigil looks at risk acceptances and attestations about to lapse, findings no one has looked at in a week, and the review queue, on this device. Acknowledging a finding or accepting a risk again is only suggested when you ask, and every suggestion waits for you.',
    'Vigil regarde les acceptations de risque et les attestations sur le point d’expirer, les constats que personne n’a regardés depuis une semaine et la file de révision, sur cet appareil. Prendre en compte un constat ou accepter de nouveau un risque n’est suggéré que lorsque vous le demandez, et chaque suggestion attend votre accord.',
  );
}

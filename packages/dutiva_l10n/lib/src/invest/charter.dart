// The Charter on the native app (phase 5): its state as the server reads
// it, drop mode, the drop lines in the holder's words, the decision log,
// a risk edit's wait, and signing a draft. The states follow the Invest
// web app's PlanState (src/data/charterTypes.ts); the words are written
// for the native app. [FR self-authored] throughout unless noted.

part of '../../invest.dart';

/// What the Charter screens and Today's drop card say.
abstract final class InvestCharter {
  static const title = Msg('Your Charter', 'Votre charte'); // [FR self-authored]
  static const intro = Msg(
    'The plan you wrote for your money while things were calm, so a hard day can be checked against it.',
    'Le plan que vous avez écrit pour votre argent à tête reposée, pour qu\'une journée difficile se compare à lui.',
  ); // [FR self-authored]
  static const none = Msg(
    'No Charter yet. Write it on the web app, with Tally if you like; it shows here after the next sync.',
    'Pas encore de charte. Rédigez-la dans l\'app Web, avec Tally si vous voulez; elle s\'affiche ici après la prochaine synchronisation.',
  ); // [FR self-authored]
  static const states = {
    'none': Msg('Not written yet', 'Pas encore écrite'),
    'draft': Msg('Written, not signed', 'Écrite, pas signée'),
    'unscanned': Msg('Not checked yet', 'Pas encore vérifiée'),
    'in_policy': Msg('Your portfolio follows it', 'Votre portefeuille la suit'),
    'drifting': Msg('Drifting from it', 'S\'en éloigne'),
    'breach': Msg('A rule is broken', 'Une règle est enfreinte'),
    'stale': Msg('Needs a fresh look', 'À revoir'),
    'stress': Msg('A drop line was crossed', 'Une ligne de baisse a été franchie'),
  }; // [FR self-authored]
  static const signedBy = Msg(
    'Version {v}, signed {date} by {name}',
    'Version {v}, signée le {date} par {name}',
  ); // [FR self-authored]
  static const stale = {
    'snapshot': Msg(
      'Its starting numbers are over a year old.',
      'Ses chiffres de départ ont plus d\'un an.',
    ),
    'review': Msg('Its review date has passed.', 'Sa date de révision est passée.'),
    'rules_pack': Msg(
      'The tax and account rules it uses have changed.',
      'Les règles fiscales et de comptes qu\'elle utilise ont changé.',
    ),
    'rehearsal': Msg(
      'Its drop rehearsal is over a year old.',
      'Sa répétition de baisse a plus d\'un an.',
    ),
  }; // [FR self-authored]

  // ── drop mode (plan first) ─────────────────────────────────────────
  static const dropKicker = Msg(
    'YOUR PLAN FOR THIS DROP',
    'VOTRE PLAN POUR CETTE BAISSE',
  ); // [FR self-authored]
  static const dropLine = Msg(
    'Your portfolio is {pct} below its high. You wrote what you\'d do at a drop of {line}:',
    'Votre portefeuille est à {pct} sous son sommet. Vous avez écrit ce que vous feriez à une baisse de {line} :',
  ); // [FR self-authored]
  static const dropLineNoPct = Msg(
    'Your portfolio has crossed a drop line you set at {line}. You wrote:',
    'Votre portefeuille a franchi une ligne de baisse fixée à {line}. Vous avez écrit :',
  ); // [FR self-authored]
  static const dropCalm = Msg(
    'Nothing needs doing today. Read it once more before you act.',
    'Rien ne presse aujourd\'hui. Relisez-le avant d\'agir.',
  ); // [FR self-authored]
  static const openCharter = Msg('Open your Charter', 'Ouvrir votre charte'); // [FR self-authored]
  static const dropLines = Msg('Your drop lines', 'Vos lignes de baisse'); // [FR self-authored]
  static const dropLineRow = Msg(
    'At {pct} below the high',
    'À {pct} sous le sommet',
  ); // [FR self-authored]
  static const coolingOff = Msg(
    'A trade outside your plan waits {h} hours before you can record it.',
    'Une opération hors plan attend {h} heures avant que vous puissiez l\'enregistrer.',
  ); // [FR self-authored]

  // ── the rules ──────────────────────────────────────────────────────
  static const rules = Msg('Its rules today', 'Ses règles aujourd\'hui'); // [FR self-authored]
  static const ruleKeys = {
    'drawdown': Msg('Drop from the high', 'Baisse depuis le sommet'),
    'sleeve': Msg('Share in {ref}', 'Part dans {ref}'),
    'theme': Msg('Theme {ref}', 'Thème {ref}'),
    'position': Msg('{ref}\'s share', 'Part de {ref}'),
    'runway': Msg('Cash runway', 'Réserve de liquidités'),
    'room': Msg('Contribution room', 'Droits de cotisation'),
    'overrides': Msg('Out-of-plan trades', 'Opérations hors plan'),
    'review_days': Msg('Days to the review', 'Jours avant la révision'),
    'unchecked_bet': Msg('Holdings without a check-up', 'Placements sans suivi'),
  }; // [FR self-authored]
  static const ruleStatus = {
    'on_track': Msg('On track', 'Sur la bonne voie'),
    'drifting': Msg('Drifting', 'S\'éloigne'),
    'broken': Msg('Broken', 'Enfreinte'),
    'unscanned': Msg('Not checked yet', 'Pas encore vérifiée'),
  }; // [FR self-authored]
  static const ruleNow = Msg(
    'Now {now} · limit {limit}',
    'Maintenant {now} · limite {limit}',
  ); // [FR self-authored]
  static const ruleLimit = Msg('Limit {limit}', 'Limite {limit}'); // [FR self-authored]

  // ── the annual review ──────────────────────────────────────────────
  static const review = Msg(
    'Annual review: {date}',
    'Révision annuelle : {date}',
  ); // [FR self-authored]
  static const reviewDue = Msg(
    'Your annual review is due. Go over it on the web app, with Tally if you like.',
    'Votre révision annuelle est due. Revoyez-la dans l\'app Web, avec Tally si vous voulez.',
  ); // [FR self-authored]

  // ── a risk edit's wait ─────────────────────────────────────────────
  static const waiting = Msg(
    'Version {v} changes your risk while markets are down, so it waits until {date}. The version in force stays until you confirm it.',
    'La version {v} change votre risque pendant une baisse : elle attend jusqu\'au {date}. La version en vigueur reste jusqu\'à ce que vous la confirmiez.',
  ); // [FR self-authored]
  static const waitOver = Msg(
    'Version {v}\'s wait is over. Confirm it, or keep the version in force.',
    'L\'attente de la version {v} est terminée. Confirmez-la, ou gardez la version en vigueur.',
  ); // [FR self-authored]
  static const confirm = Msg('Confirm the change', 'Confirmer le changement'); // [FR self-authored]
  static const withdraw = Msg(
    'Keep the version in force',
    'Garder la version en vigueur',
  ); // [FR self-authored]

  // ── signing a draft ────────────────────────────────────────────────
  static const draftReady = Msg(
    'A draft is ready to sign. Read it on the web app first; signing it here makes it your plan.',
    'Une ébauche est prête à signer. Lisez-la d\'abord dans l\'app Web; la signer ici en fait votre plan.',
  ); // [FR self-authored]
  static const sign = Msg('Sign it', 'La signer'); // [FR self-authored]
  static const signName = Msg('Your name', 'Votre nom'); // [FR self-authored]
  static const signReason = Msg(
    'What changed, and why? At least {n} words.',
    'Qu\'est-ce qui change, et pourquoi? Au moins {n} mots.',
  ); // [FR self-authored]
  static const signed = Msg(
    'Signed. It is your plan now.',
    'Signée. C\'est votre plan maintenant.',
  ); // [FR self-authored]

  // ── the decision log ───────────────────────────────────────────────
  static const decisions = Msg('Decisions you logged', 'Décisions inscrites'); // [FR self-authored]
  static const decisionsDue = Msg(
    '{n} asking how it went',
    '{n} demandent comment ça s\'est passé',
  ); // [FR self-authored]
  static const decisionWhy = Msg('Why: {why}', 'Pourquoi : {why}'); // [FR self-authored]
  static const decisionExpected = Msg(
    'You expected: {expected}',
    'Vous attendiez : {expected}',
  ); // [FR self-authored]
  static const decisionAsk = Msg(
    'How did it go?',
    'Comment ça s\'est passé?',
  ); // [FR self-authored]
  static const outcomes = {
    'as_expected': Msg('As I expected', 'Comme prévu'),
    'partly': Msg('Partly', 'En partie'),
    'not_as_expected': Msg('Not as I expected', 'Pas comme prévu'),
  }; // [FR self-authored]
  static const decisionNote = Msg(
    'A note for next time (optional)',
    'Une note pour la prochaine fois (facultatif)',
  ); // [FR self-authored]
  static const decisionCheck = Msg('Asks on {date}', 'Demandera le {date}'); // [FR self-authored]
  static const saved = Msg('Saved.', 'Enregistré.'); // [FR self-authored]
  static const offline = Msg(
    'Your Charter changes on the server, so this needs a connection. Try again once you\'re online.',
    'Votre charte change sur le serveur : il faut une connexion. Réessayez une fois en ligne.',
  ); // [FR self-authored]
}

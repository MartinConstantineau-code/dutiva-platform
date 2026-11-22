part of '../../hr.dart';

/// The statutory estimates (the core's `hr` module): Ontario's notice and
/// overtime minimums; Québec and Federal named, never figured.
abstract final class HrEstimates {
  // Ported (chatWidgets.ts, `chatw_calc_estimate_disclaimer`).
  static const verify = Msg(
    'Estimate — verify against current legislation before relying on it.',
    'Estimation — vérifiez la législation en vigueur avant de vous y fier.',
  );

  static const jurisdiction = Msg('Jurisdiction', 'Juridiction'); // ported (analytics.ts)
  static const ontario = Msg('Ontario', 'Ontario');
  static const quebec = Msg('Québec', 'Québec');
  static const federal = Msg('Federal', 'Fédéral');

  // Statute names, ported (statutoryNotice.ts).
  static const onNoticeStatute = Msg(
    'Employment Standards Act, 2000 (s. 57)',
    'Loi de 2000 sur les normes d’emploi (art. 57)',
  );
  static const qcNoticeStatute = Msg(
    'Act respecting labour standards (s. 82)',
    'Loi sur les normes du travail (art. 82)',
  );
  static const fedNoticeStatute = Msg(
    'Canada Labour Code, Part III (s. 230)',
    'Code canadien du travail, Partie III (art. 230)',
  );
  static const onOvertimeStatute = Msg(
    'Employment Standards Act, 2000 (s. 22)',
    'Loi de 2000 sur les normes d’emploi (art. 22)',
  ); // [FR self-authored]

  // The hedge where no figure is encoded [FR self-authored]: the same
  // strength in both languages.
  static const notEncoded = Msg(
    'Dutiva does not state a figure for this jurisdiction yet. Read the statute, and confirm with qualified counsel.',
    'Dutiva n’avance pas encore de chiffre pour cette juridiction. Consultez la loi et confirmez auprès d’un conseiller juridique qualifié.',
  );

  // Termination pay [FR self-authored, except where noted].
  static const noticeTitle = Msg(
    'Termination pay: the statutory minimum',
    'Indemnité de cessation : le minimum prévu par la loi',
  );
  static const noticeScope = Msg(
    'Statutory minimum notice of individual termination. Not common-law reasonable notice, which may be much higher. Severance is separate.',
    'Préavis minimal prévu par la loi pour une cessation individuelle. Ce n’est pas le préavis raisonnable de common law, qui peut être bien plus élevé. L’indemnité de départ est distincte.',
  );
  static const annualSalary = Msg('Annual salary', 'Salaire annuel');
  static const years = Msg('Completed years', 'Années complètes');
  static const months = Msg('And months', 'Et mois');
  static const calculate = Msg('Estimate', 'Estimer');

  /// Read with `plural(n, weeksOne, weeksOther)`.
  static const weeksOne = Msg('{n} week of notice', '{n} semaine de préavis');
  static const weeksOther = Msg('{n} weeks of notice', '{n} semaines de préavis');
  static const weeklyWage = Msg(
    'At {wage} a week (the salary over 52)',
    'À {wage} par semaine (le salaire divisé par 52)',
  );
  static const noticePay = Msg(
    '{pay}, the statutory minimum',
    '{pay}, le minimum prévu par la loi',
  );

  // Overtime [FR self-authored].
  static const overtimeTitle = Msg('Overtime: one week', 'Heures supplémentaires : une semaine');
  static const overtimeScope = Msg(
    'Hours beyond {threshold} in a work week pay at least one and a half times the regular rate.',
    'Les heures au-delà de {threshold} dans une semaine de travail se paient au moins une fois et demie le taux normal.',
  );
  static const hourlyRate = Msg('Regular hourly rate', 'Taux horaire normal');
  static const hoursWorked = Msg('Hours worked this week', 'Heures travaillées cette semaine');
  static const overtimeHours = Msg(
    '{hours} overtime hours at {rate}',
    '{hours} heures supplémentaires à {rate}',
  );
  static const overtimePay = Msg(
    '{pay} overtime pay for the week',
    '{pay} d’heures supplémentaires pour la semaine',
  );

  static const invalid = Msg(
    'Enter a positive amount, with at most two decimals.',
    'Entrez un montant positif, avec au plus deux décimales.',
  );
}

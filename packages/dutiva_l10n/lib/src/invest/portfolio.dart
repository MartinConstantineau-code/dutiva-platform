// Ported from the Invest web app (dutiva-canada/invest, commit 9f52e72):
// Today's words (src/surfaces/brief/messages.ts) and Portfolio's
// (src/surfaces/portfolio/messages.ts) for the portfolio's value, its
// trend, the holdings and what changed overnight (D20, D21 in its
// docs/EXPERIENCE.md). Authored French from the web app, not
// self-authored here. Keep in step with the web catalogue.

part of '../../invest.dart';

/// What Today and Portfolio say about the portfolio's value.
abstract final class InvestPortfolio {
  static const value = Msg('Portfolio value', 'Valeur du portefeuille');
  static const noValue = Msg('No value yet', 'Pas encore de valeur');
  static const noMarks = Msg(
    'Add a holding to see what it\'s worth.',
    'Ajoutez un placement pour voir sa valeur.',
  );
  static const upSinceLast = Msg(
    'Up {pct} since the last check',
    'En hausse de {pct} depuis la dernière vérification',
  );
  static const downSinceLast = Msg(
    'Down {pct} since the last check',
    'En baisse de {pct} depuis la dernière vérification',
  );
  static const flatSinceLast = Msg(
    'No change since the last check',
    'Aucun changement depuis la dernière vérification',
  );
  static const since = Msg('Since {day}: {change}.', 'Depuis le {day} : {change}.');
  static const up = Msg('up {pct}', 'en hausse de {pct}');
  static const down = Msg('down {pct}', 'en baisse de {pct}');
  static const index = Msg(
    'The market index, over the same days: {change}.',
    'L\'indice du marché, sur les mêmes jours : {change}.',
  );
  static const trackEmpty = Msg(
    'The daily check saves your portfolio\'s value each day. The chart starts after the first one.',
    'La vérification quotidienne note la valeur de votre portefeuille chaque jour. Le graphique commence après la première.',
  );
  static const trackOne = Msg(
    'The chart needs a second daily check. The next value starts the line.',
    'Le graphique attend une deuxième vérification quotidienne. La prochaine valeur lance la courbe.',
  );
  static const vsPaidUp = Msg(
    'Your holdings are up {pct} from what you paid ({paid})',
    'Vos placements sont en hausse de {pct} par rapport à ce que vous avez payé ({paid})',
  );
  static const vsPaidDown = Msg(
    'Your holdings are down {pct} from what you paid ({paid})',
    'Vos placements sont en baisse de {pct} par rapport à ce que vous avez payé ({paid})',
  );
  static const vsPaidFlat = Msg(
    'Your holdings are worth about what you paid ({paid})',
    'Vos placements valent environ ce que vous avez payé ({paid})',
  );
  static const plusCash = Msg('Plus {cash} in cash', 'Plus {cash} en liquidités');
  static const noTotal = Msg(
    'Some prices are missing, so the total isn\'t known yet.',
    'Il manque des cours, donc le total n\'est pas encore connu.',
  );
  static const pricesChecked = Msg('Prices checked {when}.', 'Cours vérifiés {when}.');
  static const holdings = Msg('Holdings', 'Placements');
  static const gainShort = Msg('Gain or loss', 'Gain ou perte');
  static const shareShort = Msg('Share', 'Part');
  static const target = Msg('Target', 'Cible');
  static const fromLastTrade = Msg('Your last trade', 'Votre dernière opération');
  static const fromPaid = Msg('What you paid', 'Prix payé');
  static const noLivePrice = Msg(
    'No live price for this symbol, so this price is used instead.',
    'Pas de cours en direct pour ce symbole. Ce prix est utilisé à la place.',
  );
  static const changed = Msg('What changed overnight', 'Ce qui a changé cette nuit');
  static const changedNone = Msg(
    'Nothing new from the last daily check.',
    'Rien de nouveau depuis la dernière vérification quotidienne.',
  );
}

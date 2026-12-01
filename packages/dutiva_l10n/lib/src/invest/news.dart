// Headlines on the native app (phase 7): what Today, a holding's list
// and Your plan say about the news. Ported from the Invest web app's
// Brief (`headlines`, `marketNews`, `noNews*`), Intelligence (`tabNews`,
// `noNews*`) and You (`mutes`, `noMutes`, `addMute`, `muteInput`,
// `muteRemoved`) messages, and its `formatAgo`
// (src/i18n/format.ts). The list's own words (kinds, days, more, mutes,
// paywalls) are in [InvestCommon], as the web keeps them.

part of '../../invest.dart';

/// What the headline screens say beyond the common catalogue.
abstract final class InvestNews {
  static const headlines = Msg('Headlines about what you own', 'Manchettes sur vos placements');
  static const market = Msg('Market news', 'Nouvelles du marché');
  static const noneTitle = Msg('No news yet', 'Pas encore de nouvelles');
  static const noneBody = Msg(
    'News comes in with the daily check. It covers what you own, your watchlist and the market.',
    'Les nouvelles arrivent avec la vérification quotidienne. Elles couvrent vos placements, votre liste de surveillance et le marché.',
  );
  static const noneHoldingTitle = Msg('No headlines yet', 'Pas encore de manchettes');
  static const noneHoldingBody = Msg(
    'Headlines arrive with the daily check. They match what you own, your reasons and your topics.',
    'Les manchettes arrivent avec la vérification quotidienne. Elles touchent vos placements, vos raisons et vos sujets.',
  );
  static const tab = Msg('News', 'Nouvelles');
  static const mutes = Msg('Muted news sources', 'Sources masquées');
  static const noMutes = Msg(
    'No muted sources. To mute one, use its news card.',
    'Aucune source masquée. Masquez-en une depuis sa carte de nouvelle.',
  );
  static const addMute = Msg('Mute a source', 'Masquer une source');
  static const muteInput = Msg('Source to mute', 'Source à masquer');
  static const muteRemoved = Msg('Showing again: {name}', 'Affichée de nouveau : {name}');
  static const agoNow = Msg('just now', 'à l’instant');
  static const agoMinutes = Msg('{n}m ago', 'il y a {n} min');
  static const agoHours = Msg('{n}h ago', 'il y a {n} h');
  static const agoDays = Msg('{n}d ago', 'il y a {n} j');
}

// Curated detail rendering for Tally's idea and extraction review cards.
// Expectation inputs are dated facts and rough assumptions only: the card
// never renders raw payload keys or treats them as proof, fair value, or a target.

import 'dart:convert';

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

String? _numberText(Object? value) {
  final n = value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
  if (n == null || !n.isFinite) return null;
  var out = n.toStringAsFixed(2);
  while (out.contains('.') && out.endsWith('0')) {
    out = out.substring(0, out.length - 1);
  }
  if (out.endsWith('.')) out = out.substring(0, out.length - 1);
  return out;
}

String? _pctText(Object? value, {required bool french}) {
  final n = _numberText(value);
  return n == null ? null : formatPct(n, french: french);
}

String _decimalText(String n, {required bool french}) => french ? n.replaceAll('.', ',') : n;

String? _signedDecimalText(Object? value, {required bool french}) {
  final number = value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
  final text = _numberText(value);
  if (number == null || text == null) return null;
  final signed = number > 0 ? '+$text' : text;
  return _decimalText(signed, french: french);
}

String _dayText(Object? value, {required bool french}) {
  final raw = value?.toString() ?? '';
  if (raw.length < 10) return raw;
  return formatDay(raw.substring(0, 10), french: french);
}

/// An idea's case, evidence inputs, sources and proof line, decoded from the
/// server-written payload. The core stores this payload opaquely; rendering is
/// deliberately curated here rather than a JSON dump.
class IdeaDetails extends StatelessWidget {
  const IdeaDetails({super.key, required this.payload});
  final String payload;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final decoded = () {
      try {
        return jsonDecode(payload);
      } on FormatException {
        return null;
      }
    }();
    if (decoded is! Map) return const SizedBox.shrink();
    final french = context.isFrench;
    String localized(String en, String fr) {
      final frValue = decoded[fr];
      final enValue = decoded[en];
      if (french && frValue is String && frValue.trim().isNotEmpty) return frValue;
      return enValue is String ? enValue : '';
    }

    final body = localized('case', 'caseFr');
    final wrong = localized('proveWrong', 'proveWrongFr');
    final sources = decoded['sources'] is List ? decoded['sources'] as List : const [];
    final atoms = decoded['evidenceAtoms'] is List ? decoded['evidenceAtoms'] as List : const [];
    final bodyStyle = TextStyle(color: t.text2, fontSize: TypeScale.bodySmall, height: 1.35);
    final label = TextStyle(color: t.text3, fontSize: TypeScale.label);
    void Function()? linkFor(Object? value) {
      if (value is! String) return null;
      final uri = Uri.tryParse(value);
      if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) return null;
      return () => launchUrl(uri);
    }

    Widget section(Msg title, Msg hint, List<Widget> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: Space.sm),
        Text(context.t(title), style: label),
        Text(context.t(hint), style: bodyStyle),
        for (final row in rows) Padding(padding: const EdgeInsets.only(top: 2), child: row),
      ],
    );

    Text rowText(String text) => Text(text, style: bodyStyle);
    final hasExpectations =
        decoded.containsKey('expectationGap') || decoded.containsKey('expectationsMissing');
    final expectationRows = <Widget>[];
    if (hasExpectations) {
      final peNumber = _numberText(decoded['forwardPE']);
      final epsNumber = _pctText(decoded['nextYearEpsGrowthPct'], french: french);
      final revenueNumber = _pctText(decoded['nextYearRevenueGrowthPct'], french: french);
      final revision = _pctText(decoded['epsRevision30dPct'], french: french);
      final hasInput =
          peNumber != null || epsNumber != null || revenueNumber != null || revision != null;
      if (!hasInput && decoded['expectationsMissing'] == true) {
        expectationRows.add(rowText(context.t(InvestExpectations.missing)));
      }
      if (hasInput) {
        final pe = peNumber == null ? '—' : _decimalText(peNumber, french: french);
        final eps = epsNumber ?? '—';
        final revenue = revenueNumber ?? '—';
        expectationRows.add(
          rowText(
            context.tf(InvestExpectations.inputsLine, {'pe': pe, 'eps': eps, 'revenue': revenue}),
          ),
        );
        if (revision != null) {
          expectationRows.add(
            rowText(context.tf(InvestExpectations.revisionLine, {'revision': revision})),
          );
        }
        expectationRows.add(
          rowText(
            '${context.t(InvestExpectations.gap)}: '
            '${context.t(investExpectationGapLabel(decoded['expectationGap']?.toString() ?? ''))}',
          ),
        );
      }
      final estimatesAsOf = decoded['estimatesAsOf'];
      if (estimatesAsOf is String && estimatesAsOf.length >= 10) {
        expectationRows.add(
          rowText(
            context.tf(InvestExpectations.asOf, {
              'date': formatDay(estimatesAsOf.substring(0, 10), french: french),
            }),
          ),
        );
      }
    }

    final impliedRows = <Widget>[];
    if (decoded['impliedBusinessShape'] is String || decoded['impliedStatus'] is String) {
      impliedRows.add(
        rowText(
          '${context.t(InvestExpectations.shape)}: '
          '${context.t(investBusinessShapeLabel(decoded['impliedBusinessShape']?.toString() ?? ''))}',
        ),
      );
      impliedRows.add(
        rowText(
          '${context.t(InvestExpectations.status)}: '
          '${context.t(investImpliedStatusLabel(decoded['impliedStatus']?.toString() ?? ''))}',
        ),
      );
      final required = _pctText(decoded['impliedRequiredCashFlowGrowthPct'], french: french);
      final years = _numberText(decoded['impliedHorizonYears']);
      if (required != null && years != null) {
        impliedRows.add(
          rowText(
            '${context.t(InvestExpectations.requiredGrowth)}: $required · '
            '${context.tf(InvestExpectations.horizonYears, {'n': years})}',
          ),
        );
      }
      final low = _pctText(decoded['impliedRequiredCashFlowGrowthLowPct'], french: french);
      final high = _pctText(decoded['impliedRequiredCashFlowGrowthHighPct'], french: french);
      final range = low != null && high != null
          ? '$low–$high'
          : decoded['impliedRequiredCashFlowGrowthRange']?.toString();
      if (range != null && range.isNotEmpty) {
        impliedRows.add(rowText('${context.t(InvestExpectations.sensitivity)}: $range'));
      }
      final discount = _pctText(decoded['impliedDiscountRatePct'], french: french);
      final terminal = _pctText(decoded['impliedTerminalGrowthPct'], french: french);
      if (discount != null && terminal != null) {
        impliedRows.add(
          rowText(
            context.tf(InvestExpectations.assumptions, {
              'discount': discount,
              'terminal': terminal,
            }),
          ),
        );
      }
      impliedRows.add(
        rowText(
          '${context.t(InvestExpectations.confidence)}: '
          '${context.t(investEvidenceConfidenceLabel(decoded['impliedConfidence']?.toString() ?? ''))}',
        ),
      );
    }

    final deepRows = <Widget>[];
    if (decoded['deepGapStatus'] is String) {
      deepRows.add(
        rowText(
          '${context.t(InvestExpectations.status)}: '
          '${context.t(investDeepGapStatusLabel(decoded['deepGapStatus']?.toString() ?? ''))}',
        ),
      );
      if (decoded['deepExpectationGap'] is String) {
        deepRows.add(
          rowText(
            '${context.t(InvestExpectations.gap)}: '
            '${context.t(investExpectationGapLabel(decoded['deepExpectationGap']?.toString() ?? ''))}',
          ),
        );
      }
      final evidenceBase = _pctText(decoded['deepEvidenceOwnerCashFlowGrowthPct'], french: french);
      if (evidenceBase != null) {
        deepRows.add(rowText('${context.t(InvestExpectations.evidenceBase)}: $evidenceBase'));
      }
      final evidenceLow = _pctText(
        decoded['deepEvidenceOwnerCashFlowGrowthLowPct'],
        french: french,
      );
      final evidenceHigh = _pctText(
        decoded['deepEvidenceOwnerCashFlowGrowthHighPct'],
        french: french,
      );
      final evidenceRange = evidenceLow != null && evidenceHigh != null
          ? '$evidenceLow–$evidenceHigh'
          : decoded['deepEvidenceOwnerCashFlowGrowthRange']?.toString();
      if (evidenceRange != null && evidenceRange.isNotEmpty) {
        deepRows.add(rowText('${context.t(InvestExpectations.evidenceRange)}: $evidenceRange'));
      }
      final deepRequired = _pctText(decoded['deepRequiredOwnerCashFlowGrowthPct'], french: french);
      if (deepRequired != null) {
        deepRows.add(rowText('${context.t(InvestExpectations.requiredGrowth)}: $deepRequired'));
      }
      final delta = _signedDecimalText(decoded['deepDeltaPct'], french: french);
      if (delta != null) {
        deepRows.add(
          rowText(context.tf(InvestExpectations.differenceFromRequirement, {'delta': delta})),
        );
      }
      final marginNumber = _numberText(decoded['deepUncertaintyMarginPct']);
      if (marginNumber != null) {
        deepRows.add(
          rowText(
            context.tf(InvestExpectations.uncertaintyMargin, {
              'margin': _decimalText(marginNumber, french: french),
            }),
          ),
        );
      }
      final inputCount = _numberText(decoded['deepEvidenceInputCount']);
      if (inputCount != null) {
        deepRows.add(
          rowText(context.tf(InvestExpectations.revenueGrowthInputs, {'n': inputCount})),
        );
      }
      final consensusInput = _pctText(decoded['deepConsensusRevenueGrowthPct'], french: french);
      final trailingInput = _pctText(decoded['deepTrailingRevenueGrowthPct'], french: french);
      final annualInput = _pctText(decoded['deepAnnualRevenueGrowthPct'], french: french);
      if (consensusInput != null) {
        deepRows.add(
          rowText(
            context.tf(InvestExpectations.nextYearConsensusRevenueInput, {'value': consensusInput}),
          ),
        );
      }
      if (trailingInput != null) {
        deepRows.add(
          rowText(context.tf(InvestExpectations.trailingRevenueInput, {'value': trailingInput})),
        );
      }
      if (annualInput != null) {
        deepRows.add(
          rowText(context.tf(InvestExpectations.latestAnnualRevenueInput, {'value': annualInput})),
        );
      }
      final fcfMargin = _pctText(decoded['deepFreeCashflowMarginPct'], french: french);
      final operatingMargin = _pctText(decoded['deepOperatingMarginPct'], french: french);
      final profitMargin = _pctText(decoded['deepProfitMarginPct'], french: french);
      final cashConversion = _pctText(decoded['deepCashConversionPct'], french: french);
      if (fcfMargin != null || operatingMargin != null || cashConversion != null) {
        deepRows.add(
          rowText(
            context.tf(InvestExpectations.conversionInputValues, {
              'fcf': fcfMargin ?? '—',
              'operating': operatingMargin ?? profitMargin ?? '—',
              'conversion': cashConversion ?? '—',
            }),
          ),
        );
      }
      final marginCompression = _pctText(decoded['deepMarginDownsideScenarioPct'], french: french);
      final conversionCompression = _pctText(
        decoded['deepCashConversionDownsideScenarioPct'],
        french: french,
      );
      if (decoded['deepGapStatus'] == 'assessed' &&
          marginCompression != null &&
          conversionCompression != null) {
        deepRows.add(
          rowText(
            context.tf(InvestExpectations.conversionScenarioValues, {
              'margin': marginCompression,
              'conversion': conversionCompression,
            }),
          ),
        );
      }
      if (decoded['deepGapStatus'] == 'assessed') {
        deepRows.add(rowText(context.t(InvestExpectations.deepConversionAssumptions)));
      }
      deepRows.add(
        rowText(
          '${context.t(InvestExpectations.confidence)}: '
          '${context.t(investEvidenceConfidenceLabel(decoded['deepGapConfidence']?.toString() ?? ''))}',
        ),
      );
    }

    final bankRows = <Widget>[];
    if (decoded['bankImpliedStatus'] is String) {
      bankRows.add(
        rowText(
          '${context.t(InvestExpectations.status)}: '
          '${context.t(investBankImpliedStatusLabel(decoded['bankImpliedStatus']?.toString() ?? ''))}',
        ),
      );
      final required = _pctText(decoded['bankRequiredReturnOnEquityPct'], french: french);
      if (required != null) {
        bankRows.add(rowText('${context.t(InvestExpectations.requiredReturnOnEquity)}: $required'));
      }
      final low = _pctText(decoded['bankRequiredReturnOnEquityLowPct'], french: french);
      final high = _pctText(decoded['bankRequiredReturnOnEquityHighPct'], french: french);
      final range = low != null && high != null
          ? '$low–$high'
          : decoded['bankRequiredReturnOnEquityRange']?.toString();
      if (range != null && range.isNotEmpty) {
        bankRows.add(rowText('${context.t(InvestExpectations.sensitivity)}: $range'));
      }
      final cost = _pctText(decoded['bankCostOfEquityPct'], french: french);
      final compounding = _pctText(decoded['bankBookCompoundingGrowthPct'], french: french);
      if (cost != null && compounding != null) {
        bankRows.add(
          rowText(
            context.tf(InvestExpectations.bankAssumptions, {'cost': cost, 'growth': compounding}),
          ),
        );
      }
      final currentRoe = _pctText(decoded['bankCurrentReturnOnEquityPct'], french: french);
      if (currentRoe != null) {
        bankRows.add(
          rowText('${context.t(InvestExpectations.currentReturnOnEquity)}: $currentRoe'),
        );
      }
      final priceToBookNumber = _numberText(decoded['bankPriceToBook']);
      if (priceToBookNumber != null) {
        bankRows.add(
          rowText(
            '${context.t(InvestExpectations.priceToBook)}: '
            '${_decimalText(priceToBookNumber, french: french)}',
          ),
        );
      }
      final bookValueNumber = _numberText(decoded['bankBookValuePerShare']);
      final bookValueCurrency = decoded['bankBookValueCurrency']?.toString() ?? '';
      if (bookValueNumber != null && bookValueCurrency.length == 3) {
        bankRows.add(
          rowText(
            '${context.t(InvestExpectations.bookValuePerShare)}: '
            '${formatMoney(bookValueNumber, bookValueCurrency, french: french)}',
          ),
        );
      }
      final bookValueAsOf = decoded['bankBookValueAsOf'];
      if (bookValueAsOf is String && bookValueAsOf.length >= 10) {
        bankRows.add(
          rowText(
            context.tf(InvestExpectations.bookValueAsOf, {
              'date': formatDay(bookValueAsOf.substring(0, 10), french: french),
            }),
          ),
        );
      }
      bankRows.add(
        rowText(
          '${context.t(InvestExpectations.confidence)}: '
          '${context.t(investEvidenceConfidenceLabel(decoded['bankImpliedConfidence']?.toString() ?? ''))}',
        ),
      );
    }

    final insurerRows = <Widget>[];
    if (decoded['insurerImpliedStatus'] is String) {
      insurerRows.add(
        rowText(
          '${context.t(InvestExpectations.status)}: '
          '${context.t(investInsurerImpliedStatusLabel(decoded['insurerImpliedStatus']?.toString() ?? ''))}',
        ),
      );
      final required = _pctText(decoded['insurerRequiredReturnOnEquityPct'], french: french);
      if (required != null) {
        insurerRows.add(
          rowText('${context.t(InvestExpectations.requiredReturnOnEquity)}: $required'),
        );
      }
      final low = _pctText(decoded['insurerRequiredReturnOnEquityLowPct'], french: french);
      final high = _pctText(decoded['insurerRequiredReturnOnEquityHighPct'], french: french);
      final range = low != null && high != null
          ? '$low–$high'
          : decoded['insurerRequiredReturnOnEquityRange']?.toString();
      if (range != null && range.isNotEmpty) {
        insurerRows.add(rowText('${context.t(InvestExpectations.sensitivity)}: $range'));
      }
      final cost = _pctText(decoded['insurerCostOfEquityPct'], french: french);
      final compounding = _pctText(decoded['insurerBookCompoundingGrowthPct'], french: french);
      if (cost != null && compounding != null) {
        insurerRows.add(
          rowText(
            context.tf(InvestExpectations.insurerAssumptions, {
              'cost': cost,
              'growth': compounding,
            }),
          ),
        );
      }
      final currentRoe = _pctText(decoded['insurerCurrentReturnOnEquityPct'], french: french);
      if (currentRoe != null) {
        insurerRows.add(
          rowText('${context.t(InvestExpectations.currentReturnOnEquity)}: $currentRoe'),
        );
      }
      final priceToBookNumber = _numberText(decoded['insurerPriceToBook']);
      if (priceToBookNumber != null) {
        insurerRows.add(
          rowText(
            '${context.t(InvestExpectations.priceToBook)}: '
            '${_decimalText(priceToBookNumber, french: french)}',
          ),
        );
      }
      final bookValueNumber = _numberText(decoded['insurerBookValuePerShare']);
      final bookValueCurrency = decoded['insurerBookValueCurrency']?.toString() ?? '';
      if (bookValueNumber != null && bookValueCurrency.length == 3) {
        insurerRows.add(
          rowText(
            '${context.t(InvestExpectations.bookValuePerShare)}: '
            '${formatMoney(bookValueNumber, bookValueCurrency, french: french)}',
          ),
        );
      }
      final bookValueAsOf = decoded['insurerBookValueAsOf'];
      if (bookValueAsOf is String && bookValueAsOf.length >= 10) {
        insurerRows.add(
          rowText(
            context.tf(InvestExpectations.bookValueAsOf, {
              'date': formatDay(bookValueAsOf.substring(0, 10), french: french),
            }),
          ),
        );
      }
      insurerRows.add(
        rowText(
          '${context.t(InvestExpectations.confidence)}: '
          '${context.t(investEvidenceConfidenceLabel(decoded['insurerImpliedConfidence']?.toString() ?? ''))}',
        ),
      );
    }

    final reitRows = <Widget>[];
    if (decoded['reitImpliedStatus'] is String) {
      reitRows.add(
        rowText(
          '${context.t(InvestExpectations.status)}: '
          '${context.t(investReitImpliedStatusLabel(decoded['reitImpliedStatus']?.toString() ?? ''))}',
        ),
      );
      final required = _pctText(decoded['reitRequiredDistributionGrowthPct'], french: french);
      if (required != null) {
        reitRows.add(
          rowText(context.tf(InvestExpectations.requiredDistributionGrowth, {'value': required})),
        );
      }
      final low = _pctText(decoded['reitRequiredDistributionGrowthLowPct'], french: french);
      final high = _pctText(decoded['reitRequiredDistributionGrowthHighPct'], french: french);
      final range = low != null && high != null
          ? '$low–$high'
          : decoded['reitRequiredDistributionGrowthRange']?.toString();
      if (range != null && range.isNotEmpty) {
        reitRows.add(rowText('${context.t(InvestExpectations.sensitivity)}: $range'));
      }
      final cost = _pctText(decoded['reitCostOfEquityPct'], french: french);
      if (cost != null) {
        reitRows.add(rowText(context.tf(InvestExpectations.reitAssumptions, {'cost': cost})));
      }
      final yieldValue = _pctText(decoded['reitDividendYieldPct'], french: french);
      if (yieldValue != null) {
        reitRows.add(
          rowText(context.tf(InvestExpectations.distributionYield, {'value': yieldValue})),
        );
      }
      reitRows.add(
        rowText(
          '${context.t(InvestExpectations.confidence)}: '
          '${context.t(investEvidenceConfidenceLabel(decoded['reitImpliedConfidence']?.toString() ?? ''))}',
        ),
      );
    }

    final cyclicalRows = <Widget>[];
    if (decoded['cyclicalImpliedStatus'] is String) {
      cyclicalRows.add(
        rowText(
          '${context.t(InvestExpectations.status)}: '
          '${context.t(investCyclicalImpliedStatusLabel(decoded['cyclicalImpliedStatus']?.toString() ?? ''))}',
        ),
      );
      final required = _pctText(
        decoded['cyclicalRequiredNormalizedEarningsGrowthPct'],
        french: french,
      );
      if (required != null) {
        cyclicalRows.add(
          rowText(
            context.tf(InvestExpectations.requiredNormalizedEarningsGrowth, {'value': required}),
          ),
        );
      }
      final low = _pctText(
        decoded['cyclicalRequiredNormalizedEarningsGrowthLowPct'],
        french: french,
      );
      final high = _pctText(
        decoded['cyclicalRequiredNormalizedEarningsGrowthHighPct'],
        french: french,
      );
      final range = low != null && high != null
          ? '$low–$high'
          : decoded['cyclicalRequiredNormalizedEarningsGrowthRange']?.toString();
      if (range != null && range.isNotEmpty) {
        cyclicalRows.add(rowText('${context.t(InvestExpectations.sensitivity)}: $range'));
      }
      final cost = _pctText(decoded['cyclicalCostOfEquityPct'], french: french);
      if (cost != null) {
        cyclicalRows.add(
          rowText(context.tf(InvestExpectations.cyclicalAssumptions, {'cost': cost})),
        );
      }
      final normalized = _numberText(decoded['cyclicalNormalizedEarnings']);
      final normalizedCurrency = decoded['cyclicalNormalizedEarningsCurrency']?.toString() ?? '';
      if (normalized != null && normalizedCurrency.length == 3) {
        cyclicalRows.add(
          rowText(
            context.tf(InvestExpectations.normalizedEarnings, {
              'value': formatMoney(normalized, normalizedCurrency, french: french),
            }),
          ),
        );
      }
      final normalizedPe = _numberText(decoded['cyclicalNormalizedPriceToEarnings']);
      if (normalizedPe != null) {
        cyclicalRows.add(
          rowText(
            context.tf(InvestExpectations.normalizedPriceToEarnings, {
              'value': _decimalText(normalizedPe, french: french),
            }),
          ),
        );
      }
      final years = _numberText(decoded['cyclicalNormalizedEarningsYearCount']);
      if (years != null) {
        cyclicalRows.add(
          rowText(context.tf(InvestExpectations.normalizedEarningsYears, {'n': years})),
        );
      }
      cyclicalRows.add(
        rowText(
          '${context.t(InvestExpectations.confidence)}: '
          '${context.t(investEvidenceConfidenceLabel(decoded['cyclicalImpliedConfidence']?.toString() ?? ''))}',
        ),
      );
    }

    final evidenceRows = <Widget>[];
    for (final raw in atoms.take(7)) {
      if (raw is! Map) continue;
      final metric = raw['metric']?.toString() ?? '';
      final value = raw['unit'] == 'pct'
          ? (_pctText(raw['value'], french: french) ?? raw['value']?.toString() ?? '—')
          : (raw['value']?.toString() ?? '—');
      final horizon = raw['horizonYears'] is num && (raw['horizonYears'] as num) > 0
          ? context.tf(
              raw['horizonYears'] == 1
                  ? InvestExpectations.atomHorizonOne
                  : InvestExpectations.atomHorizonMany,
              {'n': _numberText(raw['horizonYears']) ?? raw['horizonYears'].toString()},
            )
          : null;
      final asOf = raw['asOf'] is String ? _dayText(raw['asOf'], french: french) : null;
      evidenceRows.add(
        rowText(
          [
            context.t(investEvidenceMetricLabel(metric)),
            value,
            context.t(investEvidenceKindLabel(raw['kind']?.toString() ?? '')),
            context.t(investEvidenceDirectionLabel(raw['direction']?.toString() ?? '')),
            context.t(investEvidenceConfidenceLabel(raw['confidence']?.toString() ?? '')),
            ?horizon,
            ?asOf,
          ].join(' · '),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (body.isNotEmpty) Text(body, style: bodyStyle),
          if (wrong.isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            Text(context.t(InvestCallCopy.ideaProveWrong), style: label),
            Text(wrong, style: bodyStyle),
          ],
          if (expectationRows.isNotEmpty)
            section(InvestExpectations.market, InvestExpectations.marketHint, expectationRows),
          if (impliedRows.isNotEmpty)
            section(InvestExpectations.implied, InvestExpectations.impliedHint, impliedRows),
          if (deepRows.isNotEmpty)
            section(InvestExpectations.deepGap, InvestExpectations.deepGapHint, deepRows),
          if (bankRows.isNotEmpty)
            section(InvestExpectations.bankImplied, InvestExpectations.bankImpliedHint, bankRows),
          if (insurerRows.isNotEmpty)
            section(
              InvestExpectations.insurerImplied,
              InvestExpectations.insurerImpliedHint,
              insurerRows,
            ),
          if (reitRows.isNotEmpty)
            section(InvestExpectations.reitImplied, InvestExpectations.reitImpliedHint, reitRows),
          if (cyclicalRows.isNotEmpty)
            section(
              InvestExpectations.cyclicalImplied,
              InvestExpectations.cyclicalImpliedHint,
              cyclicalRows,
            ),
          if (evidenceRows.isNotEmpty)
            section(
              InvestExpectations.evidenceInputs,
              InvestExpectations.evidenceHint,
              evidenceRows,
            ),
          if (sources.isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            Text(context.t(InvestCallCopy.ideaSources), style: label),
            for (final source in sources.take(3))
              if (source is Map && source['title'] is String)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: InkWell(
                    onTap: linkFor(source['url']),
                    child: Text(
                      source['title'] as String,
                      style: bodyStyle.copyWith(color: t.signal),
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

/// The positions read from an attachment, as rows in the holder's language.
class ExtractionDetails extends StatelessWidget {
  const ExtractionDetails({super.key, required this.payload});
  final String payload;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final decoded = () {
      try {
        return jsonDecode(payload);
      } on FormatException {
        return null;
      }
    }();
    if (decoded is! Map || decoded['positions'] is! List) return const SizedBox.shrink();
    final rows = (decoded['positions'] as List).whereType<Map>().toList();
    final style = TextStyle(color: t.text2, fontSize: TypeScale.bodySmall, height: 1.35);
    String line(Map row) {
      final symbol = row['symbol']?.toString() ?? '';
      final quantity = row['quantity']?.toString() ?? '';
      final cost = row['avgCost']?.toString() ?? '';
      final currency = row['currency']?.toString() ?? '';
      if (cost.isEmpty) {
        return context.tf(InvestTally.extractionRowNoCost, {
          'symbol': symbol,
          'quantity': quantity,
        });
      }
      var shownCost = cost;
      if (currency.length == 3) {
        try {
          shownCost = formatMoney(cost, currency, french: context.isFrench);
        } on FormatException {
          // A malformed stored card still renders its raw digits; it must not
          // take the review inbox down.
        } on ArgumentError {
          // An unknown currency code is malformed card data, not a crash.
        }
      }
      return context.tf(InvestTally.extractionRowCost, {
        'symbol': symbol,
        'quantity': quantity,
        'cost': shownCost,
      });
    }

    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final row in rows.take(6)) Text(line(row), style: style),
          if (rows.length > 6)
            Text(context.tf(InvestTally.extractionMore, {'n': '${rows.length - 6}'}), style: style),
        ],
      ),
    );
  }
}

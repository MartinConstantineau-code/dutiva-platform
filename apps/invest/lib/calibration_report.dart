// Internal expectation-calibration inspection. The report is server-written
// research measurement evidence; this widget only decodes and renders it.

import 'dart:convert';

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic>? _object(Object? value) => value is Map<String, dynamic> ? value : null;

List<Map<String, dynamic>> _objects(Object? value) =>
    value is List ? value.whereType<Map<String, dynamic>>().toList() : const [];

num? _number(Object? value) => value is num ? value : null;

String _count(Object? value) => _number(value)?.toInt().toString() ?? '—';

String _pct(Object? value, {required bool french}) {
  final n = _number(value);
  return n == null ? '—' : formatPct(n.toString(), french: french);
}

String _signedPct(Object? value, {required bool french}) {
  final n = _number(value);
  if (n == null) return '—';
  final formatted = formatPct(n.abs().toString(), french: french);
  if (n < 0) return '−$formatted';
  if (n > 0) return '+$formatted';
  return formatted;
}

String _key(Map<String, dynamic> row, String key) {
  final value = row[key];
  return value is String ? value : '';
}

/// The internal calibration report card shown with Invest's calls. It makes
/// the shared research aggregate inspectable without giving it any effect on
/// sizing, stances, orders or external-tier advice.
class CalibrationReportCard extends StatelessWidget {
  const CalibrationReportCard({super.key, required this.reportJson});

  final String? reportJson;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final label = TextStyle(color: t.text3, fontSize: TypeScale.label);
    final body = TextStyle(color: t.text2, fontSize: TypeScale.bodySmall);
    final french = context.isFrench;

    Map<String, dynamic>? envelope;
    if (reportJson != null) {
      try {
        envelope = _object(jsonDecode(reportJson!));
      } on FormatException {
        envelope = null;
      }
    }

    final error = envelope == null ? null : envelope['error'];
    final report = _object(envelope?['report']);
    final coverage = _objects(report?['coverage']);
    final buckets = _objects(report?['buckets']);
    final limitations = report?['limitations'] is List
        ? (report!['limitations'] as List).whereType<String>().toList()
        : const <String>[];

    String statusText;
    if (reportJson == null) {
      statusText = context.t(InvestCallCopy.calibrationNone);
    } else if (error == 'read_failed') {
      statusText = context.t(InvestCallCopy.calibrationUnavailable);
    } else if (error == 'invalid_report' || envelope == null || report == null) {
      statusText = context.t(InvestCallCopy.calibrationInvalid);
    } else {
      statusText = '';
    }

    return Card(
      key: const ValueKey('expectation-calibration-report'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(InvestCallCopy.calibrationTitle),
              style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: Space.xs),
            Text(context.t(InvestCallCopy.calibrationHelp), style: body),
            if (statusText.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              Text(statusText, style: body),
            ],
            if (statusText.isEmpty) ...[
              const SizedBox(height: Space.md),
              Text(
                context.tf(InvestCallCopy.calibrationAsOf, {
                  'date': formatDay('${envelope?['asOf'] ?? ''}', french: french),
                  'time': formatWhen('${envelope?['generatedAt'] ?? ''}', french: french),
                }),
                style: body,
              ),
              const SizedBox(height: Space.xs),
              Text(
                context.tf(InvestCallCopy.calibrationSummary, {
                  'snapshots': _count(report?['snapshotCount']),
                  'outcomes': _count(report?['outcomeCount']),
                  'matched': _count(report?['matchedOutcomeCount']),
                  'unmatched': _count(report?['unmatchedOutcomeCount']),
                }),
                style: body,
              ),
              if (coverage.isNotEmpty) ...[
                const SizedBox(height: Space.md),
                Text(context.t(InvestCallCopy.calibrationCoverage), style: label),
                for (final row in coverage)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      context.tf(InvestCallCopy.calibrationCoverageLine, {
                        'model': context.t(investCalibrationModelLabel(_key(row, 'model'))),
                        'version': _key(row, 'modelVersion'),
                        'assessed': _count(row['assessedCount']),
                        'total': _count(row['snapshotCount']),
                        'coverage': _pct(row['coveragePct'], french: french),
                      }),
                      style: body,
                    ),
                  ),
              ],
              if (buckets.isNotEmpty) ...[
                const SizedBox(height: Space.md),
                Text(context.t(InvestCallCopy.calibrationOutcomes), style: label),
                for (final row in buckets) _CalibrationBucketRow(row: row),
              ],
              if (limitations.isNotEmpty) ...[
                const SizedBox(height: Space.md),
                Text(context.t(InvestCallCopy.calibrationLimitations), style: label),
                for (final limitation in limitations)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '• ${context.t(investCalibrationLimitationLabel(limitation))}',
                      style: body,
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// One outcome bucket, split into scannable lines rather than a wrapped wall
/// of measurements. Values remain server-written aggregate outputs.
class _CalibrationBucketRow extends StatelessWidget {
  const _CalibrationBucketRow({required this.row});

  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final body = TextStyle(color: t.text2, fontSize: TypeScale.bodySmall);
    final french = context.isFrench;
    final model = context.t(investCalibrationModelLabel(_key(row, 'model')));
    final version = _key(row, 'modelVersion');
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$model (${version.isEmpty ? '—' : version})',
            style: body.copyWith(color: t.text1, fontWeight: FontWeight.w600),
          ),
          Text(
            context.tf(InvestCallCopy.calibrationBucketAssessment, {
              'gap': context.t(investCalibrationGapLabel(_key(row, 'expectationGap'))),
              'confidence': context.t(investCalibrationConfidenceLabel(_key(row, 'confidence'))),
              'horizon': context.tf(InvestCallCopy.horizon, {'n': _count(row['horizonMonths'])}),
            }),
            style: body,
          ),
          Text(
            context.tf(InvestCallCopy.calibrationBucketCounts, {
              'count': _count(row['count']),
              'symbols': _count(row['uniqueSymbolCount']),
              'benchmarked': _count(row['benchmarkedCount']),
            }),
            style: body,
          ),
          Text(
            context.tf(InvestCallCopy.calibrationBucketMeanReturns, {
              'symbolMean': _signedPct(row['meanSymbolReturnPct'], french: french),
              'benchmarkMean': _signedPct(row['meanBenchmarkReturnPct'], french: french),
            }),
            style: body,
          ),
          Text(
            context.tf(InvestCallCopy.calibrationBucketReturns, {
              'excess': _signedPct(row['meanExcessVsBenchmarkPct'], french: french),
              'fx': _signedPct(row['meanFxAdjustedExcessVsBenchmarkPct'], french: french),
              'fxCount': _count(row['fxAdjustedCount']),
            }),
            style: body,
          ),
        ],
      ),
    );
  }
}

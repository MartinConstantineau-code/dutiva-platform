// The statutory estimates, from the core's `hr` module (ADR-0019): Ontario's
// termination pay in lieu of notice and one week's overtime. Every amount is
// the core's decimal, formatted with formatMoney; a jurisdiction the core
// has not encoded gets its statute's name and a hedge, never a figure.

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'screens.dart';

Msg _name(Jurisdiction j) => switch (j) {
  Jurisdiction.ontario => HrEstimates.ontario,
  Jurisdiction.quebec => HrEstimates.quebec,
  Jurisdiction.federal => HrEstimates.federal,
};

Msg _noticeStatute(Jurisdiction j) => switch (j) {
  Jurisdiction.ontario => HrEstimates.onNoticeStatute,
  Jurisdiction.quebec => HrEstimates.qcNoticeStatute,
  Jurisdiction.federal => HrEstimates.fedNoticeStatute,
};

/// The three jurisdictions as one choice.
class JurisdictionChoice extends StatelessWidget {
  const JurisdictionChoice({super.key, required this.value, required this.onChanged});
  final Jurisdiction value;
  final ValueChanged<Jurisdiction> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(context.t(HrEstimates.jurisdiction), style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: Space.sm),
      SegmentedButton<Jurisdiction>(
        showSelectedIcon: false,
        segments: [
          for (final j in Jurisdiction.values)
            ButtonSegment(value: j, label: Text(context.t(_name(j)))),
        ],
        selected: {value},
        onSelectionChanged: (s) {
          Feel.selection();
          onChanged(s.single);
        },
      ),
    ],
  );
}

/// An amount field: the decimal keyboard, its error under it.
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.label,
    required this.controller,
    this.error,
    this.fieldKey,
  });
  final String label;
  final TextEditingController controller;
  final String? error;
  final Key? fieldKey;

  static final _digits = FilteringTextInputFormatter.allow(RegExp('[0-9 ,.  ]'));

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.md),
    child: TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [_digits],
      decoration: InputDecoration(labelText: label, errorText: error),
    ),
  );
}

/// The hedge where the core states no figure: the statute, then why.
class NotEncoded extends StatelessWidget {
  const NotEncoded({super.key, required this.statute});
  final Msg statute;

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('not-encoded'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(context.t(statute), style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: Space.xs),
      Quiet(context.t(HrEstimates.notEncoded)),
    ],
  );
}

/// One estimate's answer: the statute, the lines, the figure, the hedge.
class _Answer extends StatelessWidget {
  const _Answer({super.key, required this.statute, required this.lines, required this.figure});
  final Msg statute;
  final List<String> lines;
  final String figure;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(context.t(statute), style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: Space.xs),
      for (final l in lines) Text(l),
      Text(
        figure,
        style: dataStyle(size: TypeScale.dataLarge, weight: FontWeight.w600),
      ),
      const SizedBox(height: Space.xs),
      Quiet(context.t(HrEstimates.verify)),
    ],
  );
}

class TerminationCard extends StatefulWidget {
  const TerminationCard({super.key, required this.core});
  final CorePort core;

  @override
  State<TerminationCard> createState() => _TerminationCardState();
}

class _TerminationCardState extends State<TerminationCard> {
  var _j = Jurisdiction.ontario;
  final _salary = TextEditingController();
  final _years = TextEditingController();
  final _months = TextEditingController();
  HrTerminationPay? _result;
  bool _estimated = false;
  bool _invalid = false;

  @override
  void dispose() {
    _salary.dispose();
    _years.dispose();
    _months.dispose();
    super.dispose();
  }

  void _estimate() {
    final years = int.tryParse(_years.text.trim()) ?? 0;
    final months = int.tryParse(_months.text.trim()) ?? 0;
    try {
      final r = widget.core.terminationPay(_j, years * 12 + months, _salary.text);
      Feel.commit();
      setState(() {
        _result = r;
        _estimated = true;
        _invalid = false;
      });
    } on Failure catch (f) {
      if (f.kind != FailureKind.invalidAmount) rethrow;
      setState(() {
        _invalid = true;
        _estimated = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final french = context.isFrench;
    final r = _result;
    return HrCard(
      title: context.t(HrEstimates.noticeTitle),
      children: [
        Quiet(context.t(HrEstimates.noticeScope)),
        const SizedBox(height: Space.md),
        JurisdictionChoice(
          value: _j,
          onChanged: (j) => setState(() {
            _j = j;
            _estimated = false;
          }),
        ),
        AmountField(
          fieldKey: const ValueKey('salary'),
          label: context.t(HrEstimates.annualSalary),
          controller: _salary,
          error: _invalid ? context.t(HrEstimates.invalid) : null,
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AmountField(
                fieldKey: const ValueKey('years'),
                label: context.t(HrEstimates.years),
                controller: _years,
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: AmountField(
                fieldKey: const ValueKey('months'),
                label: context.t(HrEstimates.months),
                controller: _months,
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        FilledButton(
          key: const ValueKey('estimate-notice'),
          onPressed: _estimate,
          child: Text(context.t(HrEstimates.calculate)),
        ),
        if (_estimated) ...[
          const SizedBox(height: Space.lg),
          if (r == null)
            NotEncoded(statute: _noticeStatute(_j))
          else
            _Answer(
              key: const ValueKey('notice-result'),
              statute: _noticeStatute(_j),
              lines: [
                context.tf(plural(r.weeks, HrEstimates.weeksOne, HrEstimates.weeksOther), {
                  'n': '${r.weeks}',
                }),
                context.tf(HrEstimates.weeklyWage, {
                  'wage': formatMoney(r.weeklyWage, 'CAD', french: french),
                }),
              ],
              figure: context.tf(HrEstimates.noticePay, {
                'pay': formatMoney(r.pay, 'CAD', french: french),
              }),
            ),
        ],
      ],
    );
  }
}

class OvertimeCard extends StatefulWidget {
  const OvertimeCard({super.key, required this.core});
  final CorePort core;

  @override
  State<OvertimeCard> createState() => _OvertimeCardState();
}

class _OvertimeCardState extends State<OvertimeCard> {
  var _j = Jurisdiction.ontario;
  final _rate = TextEditingController();
  final _hours = TextEditingController();
  HrOvertimePay? _result;
  bool _estimated = false;
  bool _invalid = false;

  @override
  void dispose() {
    _rate.dispose();
    _hours.dispose();
    super.dispose();
  }

  void _estimate() {
    try {
      final r = widget.core.overtimePay(_j, _hours.text, _rate.text);
      Feel.commit();
      setState(() {
        _result = r;
        _estimated = true;
        _invalid = false;
      });
    } on Failure catch (f) {
      if (f.kind != FailureKind.invalidAmount) rethrow;
      setState(() {
        _invalid = true;
        _estimated = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final french = context.isFrench;
    final r = _result;
    return HrCard(
      title: context.t(HrEstimates.overtimeTitle),
      children: [
        JurisdictionChoice(
          value: _j,
          onChanged: (j) => setState(() {
            _j = j;
            _estimated = false;
          }),
        ),
        AmountField(
          fieldKey: const ValueKey('rate'),
          label: context.t(HrEstimates.hourlyRate),
          controller: _rate,
          error: _invalid ? context.t(HrEstimates.invalid) : null,
        ),
        AmountField(
          fieldKey: const ValueKey('hours'),
          label: context.t(HrEstimates.hoursWorked),
          controller: _hours,
        ),
        const SizedBox(height: Space.lg),
        FilledButton(
          key: const ValueKey('estimate-overtime'),
          onPressed: _estimate,
          child: Text(context.t(HrEstimates.calculate)),
        ),
        if (_estimated) ...[
          const SizedBox(height: Space.lg),
          if (r == null)
            // Québec's and Federal's overtime rules are not encoded: their
            // labour statutes, named, and the hedge.
            NotEncoded(statute: _noticeStatute(_j))
          else
            _Answer(
              key: const ValueKey('overtime-result'),
              statute: HrEstimates.onOvertimeStatute,
              lines: [
                context.tf(HrEstimates.overtimeScope, {'threshold': r.threshold}),
                context.tf(HrEstimates.overtimeHours, {
                  'hours': french ? r.hours.replaceAll('.', ',') : r.hours,
                  'rate': formatMoney(r.rate, 'CAD', french: french),
                }),
              ],
              figure: context.tf(HrEstimates.overtimePay, {
                'pay': formatMoney(r.pay, 'CAD', french: french),
              }),
            ),
        ],
      ],
    );
  }
}

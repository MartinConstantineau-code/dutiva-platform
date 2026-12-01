// Writing check-ups and alert rules (Invest). A check-up is the holder's
// reason for a holding, in their words, with its role; a new one reads
// "Not checked yet" until the daily check, and its questions are added
// on its card. Changing one that is off track is a rewrite, so the form
// asks why (the core refuses without a reason, before anything is sent).
// An alert rule's conditions are the server's rule model: a measure
// below, above or between, on the holdings it watches, run on its
// schedule; each one met raises an alert. Every write needs a
// connection: none is queued.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'book.dart';
import 'failures.dart';

/// A form as a sheet on phones, a dialog when wide.
Future<T?> showInvestForm<T>(BuildContext context, Widget form) {
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog<T>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(child: form),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
      child: SafeArea(top: false, child: SingleChildScrollView(child: form)),
    ),
  );
}

/// Asks why a check-up that reached a deal-breaker changes (kept in its
/// history); null when the holder steps back.
Future<String?> askRewriteReason(BuildContext context, {required Msg confirm}) =>
    showAdaptiveDialog<String>(
      context: context,
      builder: (_) => _ReasonDialog(confirm: confirm),
    );

/// Owns its field, so the field outlives the dialog's closing animation.
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.confirm});
  final Msg confirm;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t(InvestCheckups.reasonLabel)),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(InvestCheckups.reasonHint)),
          const SizedBox(height: Space.md),
          TextField(
            key: const ValueKey('rewrite-reason'),
            controller: _field,
            maxLength: 500,
            minLines: 2,
            maxLines: 4,
            autofocus: true,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t(InvestCheckups.cancel)),
      ),
      FilledButton(
        key: const ValueKey('rewrite-reason-save'),
        onPressed: () {
          final r = _field.text.trim();
          if (r.isNotEmpty) Navigator.pop(context, r);
        },
        child: Text(context.t(widget.confirm)),
      ),
    ],
  );
}

// ── shared pieces ─────────────────────────────────────────────────────

Widget _title(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(bottom: Space.md),
  child: Text(
    text,
    style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
  ),
);

Widget _label(BuildContext context, Msg label) => Padding(
  padding: const EdgeInsets.only(bottom: Space.xs),
  child: Text(context.t(label), style: TextStyle(color: DutivaTokens.of(context).text2)),
);

/// A choice among a few that scrolls sideways when the row runs out.
Widget _choice<T extends Object>(
  Map<T, String> options,
  T selected,
  ValueChanged<T>? onChanged, {
  Key? key,
}) => Padding(
  key: key,
  padding: const EdgeInsets.only(bottom: Space.md),
  child: SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: AdaptiveChoice<T>(options: options, selected: selected, onChanged: onChanged),
  ),
);

/// A choice among more than fit on a row: the field opens a list.
Widget _dropdown<T extends Object>(
  BuildContext context,
  Msg label,
  Map<T, String> options,
  T selected,
  ValueChanged<T>? onChanged, {
  Key? key,
}) => Padding(
  padding: const EdgeInsets.only(bottom: Space.md),
  child: DropdownButtonFormField<T>(
    key: key,
    initialValue: selected,
    isExpanded: true,
    decoration: InputDecoration(labelText: context.t(label)),
    items: [
      for (final MapEntry(key: v, value: text) in options.entries)
        DropdownMenuItem(
          value: v,
          child: Text(text, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged == null ? null : (v) => v == null ? null : onChanged(v),
  ),
);

Widget _errorLine(BuildContext context, String text, String key) => Padding(
  padding: const EdgeInsets.only(bottom: Space.md),
  child: Text(
    text,
    key: ValueKey(key),
    style: TextStyle(color: DutivaTokens.of(context).neg),
  ),
);

/// The holding kinds a check-up can be for, in Trades' words.
Map<String, String> _classes(BuildContext context, String current) => {
  'etf': context.t(InvestTrades.classFund),
  'equity': context.t(InvestTrades.classStock),
  'crypto': context.t(InvestTrades.classCrypto),
  'bond': context.t(InvestTrades.classBond),
  // A holding of another kind keeps its own.
  if (!const ['etf', 'equity', 'crypto', 'bond'].contains(current)) current: current,
};

/// A form's buttons: the usual ones at the end, and a destructive one
/// at the start when there's room, on its own line when there isn't.
class _Actions extends StatelessWidget {
  const _Actions({required this.children, this.delete});
  final List<Widget> children;
  final Widget? delete;

  @override
  Widget build(BuildContext context) {
    final end = Row(mainAxisAlignment: MainAxisAlignment.end, children: children);
    final delete = this.delete;
    if (delete == null) return end;
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 440
          ? Row(
              children: [
                delete,
                Expanded(child: end),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                end,
                Align(alignment: AlignmentDirectional.centerStart, child: delete),
              ],
            ),
    );
  }
}

// ── a check-up ────────────────────────────────────────────────────────

/// Writes a new check-up, or changes [existing]: its reason and role.
/// [without] are the holdings that have none, offered first.
class CheckupForm extends StatefulWidget {
  const CheckupForm({super.key, required this.book, this.existing, this.without = const []});
  final Book book;
  final Checkup? existing;
  final List<HeldState> without;

  @override
  State<CheckupForm> createState() => _CheckupFormState();
}

class _CheckupFormState extends State<CheckupForm> {
  late final _symbol = TextEditingController(
    text: widget.existing?.symbol ?? widget.without.firstOrNull?.symbol ?? '',
  );
  late final _thesis = TextEditingController(text: widget.existing?.thesis ?? '');
  late String _class =
      widget.existing?.assetClass ?? widget.without.firstOrNull?.assetClass ?? 'etf';
  late String _intent = widget.existing?.intent ?? 'core';
  Msg? _error;
  bool _busy = false;

  bool get _new => widget.existing == null;

  @override
  void dispose() {
    _symbol.dispose();
    _thesis.dispose();
    super.dispose();
  }

  Msg _say(Failure f) => switch (f.code) {
    _ when f.kind == FailureKind.offline => InvestCheckups.writeOffline,
    'checkup_text' => InvestCheckups.thesisInvalid,
    'checkup_exists' => InvestCheckups.exists,
    _ => failureMessage(f),
  };

  Future<void> _save() async {
    final thesis = _thesis.text.trim();
    if (thesis.isEmpty || thesis.characters.length > 4000) {
      setState(() => _error = InvestCheckups.thesisInvalid);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final done = context.t(InvestCheckups.saved);
    setState(() {
      _busy = true;
      _error = null;
    });
    String? reason;
    try {
      while (mounted) {
        try {
          await widget.book.saveCheckup(
            CheckupInput(
              id: widget.existing?.id,
              assetClass: _class,
              symbol: _symbol.text,
              thesis: thesis,
              intent: _intent,
              reason: reason,
            ),
          );
          Feel.commit();
          if (mounted) Navigator.of(context).pop();
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(done)));
          return;
        } on Failure catch (f) {
          if (!mounted) return;
          // Off track: changing it is a rewrite, and its reason is kept.
          if (f.code == 'rewrite_reason_required' && reason == null) {
            reason = await askRewriteReason(context, confirm: InvestCheckups.reasonSave);
            if (reason == null) return;
            continue;
          }
          setState(() => _error = _say(f));
          return;
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final c = widget.existing!;
    final ok = await confirm(
      context,
      title: context.tf(InvestCheckups.deleteAsk, {'symbol': c.symbol}),
      body: context.t(InvestCheckups.deleteBody),
      confirmLabel: context.t(InvestCheckups.deleteCheckup),
      cancelLabel: context.t(InvestCheckups.cancel),
      destructive: true,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final done = context.t(InvestCheckups.deleted);
    setState(() => _busy = true);
    try {
      await widget.book.deleteCheckup(c.id);
      Feel.warning();
      if (mounted) Navigator.of(context).pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));
    } on Failure catch (f) {
      if (mounted) setState(() => _error = _say(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final existing = widget.existing;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(
            context,
            existing == null
                ? context.t(InvestCheckups.write)
                : context.tf(InvestCheckups.editTitle, {'symbol': existing.symbol}),
          ),
          if (_new) ...[
            if (widget.without.isNotEmpty) ...[
              _label(context, InvestCheckups.withoutOne),
              Padding(
                padding: const EdgeInsets.only(bottom: Space.md),
                child: Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.xs,
                  children: [
                    for (final h in widget.without)
                      ChoiceChip(
                        key: ValueKey('checkup-pick-${h.symbol}'),
                        label: Text(h.symbol),
                        selected: _symbol.text.trim().toUpperCase() == h.symbol,
                        onSelected: _busy
                            ? null
                            : (_) => setState(() {
                                _symbol.text = h.symbol;
                                _class = h.assetClass;
                              }),
                      ),
                  ],
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: TextField(
                key: const ValueKey('checkup-symbol'),
                controller: _symbol,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: context.t(InvestTrades.symbol),
                  hintText: context.t(InvestTrades.symbolHint),
                ),
              ),
            ),
            _label(context, InvestTrades.assetClass),
            _choice<String>(
              _classes(context, _class),
              _class,
              _busy ? null : (v) => setState(() => _class = v),
            ),
          ],
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: TextField(
              key: const ValueKey('checkup-thesis'),
              controller: _thesis,
              minLines: 3,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: context.t(InvestCheckups.thesisLabel),
                hintText: context.t(InvestCheckups.thesisHint),
                alignLabelWithHint: true,
              ),
            ),
          ),
          _dropdown<String>(
            context,
            InvestCheckups.roleLabel,
            {
              for (final MapEntry(key: k, value: m) in InvestCheckups.intent.entries)
                k: context.t(m),
            },
            _intent,
            _busy ? null : (v) => setState(() => _intent = v),
            key: const ValueKey('checkup-role'),
          ),
          if (_new)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Text(
                context.t(InvestCheckups.newNote),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            ),
          if (_error case final e?) _errorLine(context, context.t(e), 'checkup-error'),
          _Actions(
            delete: existing == null
                ? null
                : TextButton(
                    key: const ValueKey('checkup-delete'),
                    style: TextButton.styleFrom(foregroundColor: t.neg),
                    onPressed: _busy ? null : _delete,
                    child: Text(context.t(InvestCheckups.deleteCheckup)),
                  ),
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t(InvestCheckups.cancel)),
              ),
              const SizedBox(width: Space.sm),
              FilledButton(
                key: const ValueKey('checkup-save'),
                onPressed: _busy ? null : _save,
                child: Text(context.t(InvestCheckups.saveIt)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── an alert rule ─────────────────────────────────────────────────────

/// The measures read in percent points: 5 means 5%.
const _pctMetrics = {'day_change_pct', 'vs_ma50', 'weight_pct', 'unrealized_gain_pct'};

/// What an alert says when a condition is met, in the holder's language.
String ruleTitle(BuildContext context, String metric, String op, String x, String? y) {
  final french = context.isFrench;
  String v(String n) =>
      _pctMetrics.contains(metric) ? formatPct(n.trim(), french: french) : n.trim();
  final what = context.t(InvestCheckups.ruleWhat[metric] ?? Msg(metric, metric));
  return switch (op) {
    'lt' => context.tf(InvestCheckups.ruleTitleLt, {'what': what, 'x': v(x)}),
    'gt' => context.tf(InvestCheckups.ruleTitleGt, {'what': what, 'x': v(x)}),
    _ => context.tf(InvestCheckups.ruleTitleBetween, {'what': what, 'x': v(x), 'y': v(y ?? '')}),
  };
}

/// One condition as the form holds it. One that keeps its measure and
/// thresholds keeps the words its alert says.
class _Cond {
  _Cond({
    this.id,
    this.metric = 'day_change_pct',
    this.op = 'lt',
    String value = '',
    String? value2,
    this.title,
  }) : value = TextEditingController(text: value),
       value2 = TextEditingController(text: value2 ?? ''),
       _was = (metric, op, value, value2 ?? '');

  factory _Cond.of(RuleCondition c) =>
      _Cond(id: c.id, metric: c.metric, op: c.op, value: c.value, value2: c.value2, title: c.title);

  final String? id;
  String metric;
  String op;
  final TextEditingController value;
  final TextEditingController value2;
  final String? title;
  final (String, String, String, String) _was;

  bool get _unchanged => (metric, op, value.text, value2.text) == _was;

  RuleConditionInput input(BuildContext context) {
    final between = op == 'between';
    return RuleConditionInput(
      id: id,
      metric: metric,
      op: op,
      value: value.text,
      value2: between ? value2.text : null,
      title: title != null && _unchanged
          ? title!
          : ruleTitle(context, metric, op, value.text, between ? value2.text : null),
    );
  }

  void dispose() {
    value.dispose();
    value2.dispose();
  }
}

/// Writes a new alert rule, or changes [existing]. A rule that also
/// drafts orders keeps its conditions: it can be turned on or off, or
/// deleted.
class RuleForm extends StatefulWidget {
  const RuleForm({super.key, required this.book, this.existing});
  final Book book;
  final AlertRule? existing;

  @override
  State<RuleForm> createState() => _RuleFormState();
}

class _RuleFormState extends State<RuleForm> {
  static const _max = 6;

  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _conds = [
    for (final c in widget.existing?.conditions ?? const <RuleCondition>[]) _Cond.of(c),
  ];
  late bool _watchAll = widget.existing?.watchlist ?? true;
  late final _symbols = TextEditingController(text: widget.existing?.symbols.join(', ') ?? '');
  late String _cadence = widget.existing?.cadence ?? 'daily';
  late bool _enabled = widget.existing?.enabled ?? true;
  Msg? _error;
  bool _busy = false;

  bool get _locked => widget.existing != null && !widget.existing!.editable;

  @override
  void initState() {
    super.initState();
    if (_conds.isEmpty && !_locked) _conds.add(_Cond());
  }

  @override
  void dispose() {
    _name.dispose();
    _symbols.dispose();
    for (final c in _conds) {
      c.dispose();
    }
    super.dispose();
  }

  Msg _say(Failure f) => switch (f.code) {
    _ when f.kind == FailureKind.offline => InvestCheckups.writeOffline,
    'rule_name' => InvestCheckups.ruleNameInvalid,
    'rule_value' || 'rule_metric' || 'rule_op' => InvestCheckups.ruleValueInvalid,
    'rule_scope' => InvestCheckups.ruleScopeInvalid,
    'rule_conditions' => InvestCheckups.ruleConditionsMax,
    _ => failureMessage(f),
  };

  Future<void> _write(Future<void> Function() write, Msg done, {bool close = true}) async {
    final messenger = ScaffoldMessenger.of(context);
    final said = context.t(done);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await write();
      Feel.commit();
      if (close && mounted) Navigator.of(context).pop();
      if (close) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(said)));
      }
    } on Failure catch (f) {
      if (mounted) setState(() => _error = _say(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() {
    final symbols = _symbols.text.split(RegExp(r'[\s,;]+')).where((s) => s.isNotEmpty).toList();
    final rule = RuleInput(
      id: widget.existing?.id,
      name: _name.text,
      cadence: _cadence,
      enabled: _enabled,
      watchlist: _watchAll,
      symbols: symbols,
      conditions: [for (final c in _conds) c.input(context)],
    );
    return _write(() => widget.book.saveRule(rule), InvestCheckups.ruleSaved);
  }

  Future<void> _delete() async {
    final r = widget.existing!;
    final ok = await confirm(
      context,
      title: context.tf(InvestCheckups.ruleDeleteAsk, {'name': r.name}),
      body: context.t(InvestCheckups.ruleDeleteBody),
      confirmLabel: context.t(InvestCheckups.ruleDelete),
      cancelLabel: context.t(InvestCheckups.cancel),
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _write(() => widget.book.deleteRule(r.id), InvestCheckups.ruleDeleted);
  }

  Widget _condition(BuildContext context, int i, _Cond c) {
    final t = DutivaTokens.of(context);
    final between = c.op == 'between';
    final number = const TextInputType.numberWithOptions(decimal: true, signed: true);
    return Container(
      key: ValueKey('rule-condition-$i'),
      margin: const EdgeInsets.only(bottom: Space.md),
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.panel),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('rule-metric-$i'),
                  initialValue: c.metric,
                  isExpanded: true,
                  items: [
                    for (final MapEntry(key: k, value: m) in InvestCheckups.ruleWhat.entries)
                      DropdownMenuItem(
                        value: k,
                        child: Text(context.t(m), overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: _busy ? null : (v) => setState(() => c.metric = v ?? c.metric),
                ),
              ),
              if (_conds.length > 1)
                IconButton(
                  key: ValueKey('rule-remove-$i'),
                  tooltip: context.t(InvestCheckups.ruleConditionRemove),
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _conds.removeAt(i).dispose();
                        }),
                  icon: Icon(LucideIcons.x, size: 18, color: t.text3),
                ),
            ],
          ),
          const SizedBox(height: Space.sm),
          _choice<String>(
            {
              for (final MapEntry(key: k, value: m) in InvestCheckups.ruleOp.entries)
                k: context.t(m),
            },
            c.op,
            _busy ? null : (v) => setState(() => c.op = v),
            key: ValueKey('rule-op-$i'),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('rule-value-$i'),
                  controller: c.value,
                  keyboardType: number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: context.t(InvestCheckups.ruleValue)),
                ),
              ),
              if (between) ...[
                const SizedBox(width: Space.md),
                Expanded(
                  child: TextField(
                    key: ValueKey('rule-value2-$i'),
                    controller: c.value2,
                    keyboardType: number,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: context.t(InvestCheckups.ruleValue2)),
                  ),
                ),
              ],
            ],
          ),
          if (_pctMetrics.contains(c.metric))
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(
                context.t(InvestCheckups.rulePctNote),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final existing = widget.existing;
    final onOff = SwitchListTile.adaptive(
      key: const ValueKey('rule-on'),
      contentPadding: EdgeInsets.zero,
      title: Text(context.t(InvestCheckups.ruleOn)),
      value: _enabled,
      onChanged: _busy
          ? null
          : (on) {
              setState(() => _enabled = on);
              // A locked rule's switch is its only change: it goes at once.
              if (_locked) {
                _write(
                  () => widget.book.setRuleEnabled(existing!.id, on),
                  InvestCheckups.ruleSaved,
                  close: false,
                );
              }
            },
    );
    final delete = existing == null
        ? null
        : TextButton(
            key: const ValueKey('rule-delete'),
            style: TextButton.styleFrom(foregroundColor: t.neg),
            onPressed: _busy ? null : _delete,
            child: Text(context.t(InvestCheckups.ruleDelete)),
          );
    if (_locked) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _title(context, existing!.name),
            Text(
              context.t(InvestCheckups.ruleLocked),
              key: const ValueKey('rule-locked'),
              style: TextStyle(color: t.text2),
            ),
            onOff,
            if (_error case final e?) _errorLine(context, context.t(e), 'rule-error'),
            _Actions(
              delete: delete,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.t(InvestCheckups.cancel)),
                ),
              ],
            ),
          ],
        ),
      );
    }
    final cadences = {
      if (_cadence == 'manual') 'manual': context.t(InvestCheckups.cadence['manual']!),
      for (final k in const ['daily', 'weekly', 'monthly'])
        k: context.t(InvestCheckups.cadence[k]!),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(
            context,
            context.t(existing == null ? InvestCheckups.ruleAdd : InvestCheckups.ruleEdit),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: TextField(
              key: const ValueKey('rule-name'),
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: context.t(InvestCheckups.ruleName),
                hintText: context.t(InvestCheckups.ruleNameHint),
              ),
            ),
          ),
          _label(context, InvestCheckups.ruleWhen),
          for (final (i, c) in _conds.indexed) _condition(context, i, c),
          if (_conds.length < _max)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('rule-add-condition'),
                onPressed: _busy ? null : () => setState(() => _conds.add(_Cond())),
                icon: const Icon(LucideIcons.plus, size: 16),
                label: Text(context.t(InvestCheckups.ruleConditionAdd)),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Text(
                context.tf(InvestCheckups.ruleConditionsMax, {'n': '$_max'}),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            ),
          const SizedBox(height: Space.sm),
          _label(context, InvestCheckups.ruleWatch),
          SwitchListTile.adaptive(
            key: const ValueKey('rule-watch'),
            contentPadding: EdgeInsets.zero,
            title: Text(context.t(InvestCheckups.ruleWatchAll)),
            value: _watchAll,
            onChanged: _busy ? null : (v) => setState(() => _watchAll = v),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: TextField(
              key: const ValueKey('rule-symbols'),
              controller: _symbols,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: context.t(
                  _watchAll ? InvestCheckups.ruleSymbolsMore : InvestCheckups.ruleSymbols,
                ),
                hintText: context.t(InvestTrades.symbolHint),
              ),
            ),
          ),
          _dropdown<String>(
            context,
            InvestCheckups.ruleHowOften,
            cadences,
            _cadence,
            _busy ? null : (v) => setState(() => _cadence = v),
            key: const ValueKey('rule-cadence'),
          ),
          onOff,
          if (_error case final e?)
            _errorLine(context, context.tf(e, {'n': '$_max'}), 'rule-error'),
          _Actions(
            delete: delete,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t(InvestCheckups.cancel)),
              ),
              const SizedBox(width: Space.sm),
              FilledButton(
                key: const ValueKey('rule-save'),
                onPressed: _busy ? null : _save,
                child: Text(context.t(InvestCheckups.saveIt)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

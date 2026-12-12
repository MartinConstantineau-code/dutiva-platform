// Writing check-ups, their business checks, goals, topics and alert
// rules (Invest). A check-up is the holder's reason for a holding, in
// their words, with its role, the kind of bet, what must go right, the
// normal drop, the next review and what it isn't betting on; whatever is
// left blank shows on its card as left to finish (the core's lint) and
// never blocks a save. A business check says how it's measured, from the
// business and never the price. Changing one that is off track, or
// loosening a reached check, is a rewrite, so the form asks why (the
// core refuses without a reason, before anything is sent). A goal is
// what the money is for; a topic, something outside the holdings that
// could move them.
// An alert rule's conditions are the server's rule model: a measure
// below, above or between, on the holdings it watches, run on its
// schedule; each one met raises an alert. Every write needs a
// connection: none is queued.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/date_input.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'book.dart';
import 'failures.dart';
import 'thesis_text.dart';

/// A form as a sheet on phones, a dialog when wide.
Future<T?> showInvestForm<T>(BuildContext context, Widget form) {
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog<T>(
      context: context,
      animationStyle: motionStyle(context),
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
    sheetAnimationStyle: motionStyle(context),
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
      animationStyle: motionStyle(context),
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
/// at the start when they all fit on a line; when they don't (a phone, a
/// longer French label), the usual ones come first and the destructive
/// one sits on its own line under them.
class _Actions extends StatelessWidget {
  const _Actions({required this.children, this.delete});
  final List<Widget> children;
  final Widget? delete;

  @override
  Widget build(BuildContext context) {
    final end = Row(mainAxisSize: MainAxisSize.min, children: children);
    final delete = this.delete;
    if (delete == null) return Align(alignment: AlignmentDirectional.centerEnd, child: end);
    return OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      overflowAlignment: OverflowBarAlignment.end,
      overflowDirection: VerticalDirection.up,
      overflowSpacing: Space.sm,
      children: [delete, end],
    );
  }
}

// ── a check-up ────────────────────────────────────────────────────────

/// A choice where nothing chosen is fine: `''` reads "Choose…".
Map<String, String> _orNone(BuildContext context, Map<String, Msg> options) => {
  '': context.t(InvestThesis.choose),
  for (final MapEntry(key: k, value: m) in options.entries) k: context.t(m),
};

/// A field's text, or null when blank.
String? _text(TextEditingController c) {
  final t = c.text.trim();
  return t.isEmpty ? null : t;
}

/// The words for a day field, in the reader's language.
DateInputText _dateText(BuildContext context) => DateInputText(
  hint: context.t(FrameText.dateHint),
  pick: context.t(FrameText.datePick),
  clear: context.t(FrameText.dateClear),
  invalid: context.t(FrameText.dateInvalid),
);

String _readableDay(BuildContext context, String iso) => formatDay(iso, french: context.isFrench);

/// One thing that must go right, as the form holds it.
class _DriverDraft {
  _DriverDraft({this.id, String text = '', this.category = 'growth', this.date})
    : text = TextEditingController(text: text);
  final String? id;
  final TextEditingController text;
  String category;
  String? date;
  bool dateWrong = false;

  DriverInput? input() {
    final words = text.text.trim();
    if (words.isEmpty) return null;
    return DriverInput(id: id, text: words, category: category, checkpointDate: date);
  }
}

/// Writes a new check-up, or changes [existing]: its reason, role, kind
/// of bet, what must go right, the normal drop, the next review and what
/// it isn't betting on. [without] are the holdings that have none,
/// offered first. Anything left blank shows on the card as left to
/// finish; it never blocks the save.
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
  late final _thesis = TextEditingController(text: widget.existing?.ownThesis ?? '');
  late String _class =
      widget.existing?.assetClass ?? widget.without.firstOrNull?.assetClass ?? 'etf';
  late String _intent = widget.existing?.intent ?? 'core';
  late bool _roleTouched = widget.existing != null;
  late String? _archetype = widget.existing?.archetype;
  late final _ddMin = TextEditingController(text: '${widget.existing?.drawdownMin ?? ''}');
  late final _ddMax = TextEditingController(text: '${widget.existing?.drawdownMax ?? ''}');
  late final _drivers = [
    for (final d in widget.existing?.drivers ?? const <CheckupDriver>[])
      _DriverDraft(id: d.id, text: d.ownText, category: d.category, date: d.checkpointDate),
  ];
  late String? _reviewKind = widget.existing?.reviewKind;
  late String? _reviewDate = switch (widget.existing?.reviewDate) {
    final d? when d.length >= 10 => d.substring(0, 10),
    final d => d,
  };
  late final _notBetting = TextEditingController(text: widget.existing?.notBettingOn ?? '');
  List<ThesisArchetype> _archetypes = const [];
  int _words = 0;
  Msg? _error;
  bool _busy = false;
  bool _reviewDateWrong = false;

  bool get _new => widget.existing == null;
  bool get _wrongDates => _reviewDateWrong || _drivers.any((d) => d.dateWrong);

  @override
  void initState() {
    super.initState();
    _words = widget.book.reasonWords(_thesis.text);
    _thesis.addListener(() {
      final n = widget.book.reasonWords(_thesis.text);
      if (n != _words) setState(() => _words = n);
    });
    widget.book.thesisArchetypes().then((a) {
      if (mounted) setState(() => _archetypes = a);
    });
  }

  @override
  void dispose() {
    _symbol.dispose();
    _thesis.dispose();
    _ddMin.dispose();
    _ddMax.dispose();
    _notBetting.dispose();
    for (final d in _drivers) {
      d.text.dispose();
    }
    super.dispose();
  }

  ThesisArchetype? _defaults(String? a) => _archetypes.where((x) => x.archetype == a).firstOrNull;

  /// A kind of bet brings its usual normal drop, and its usual role to a
  /// new check-up, unless the holder already set them.
  void _pickArchetype(String? a) {
    final before = _defaults(_archetype);
    final now = _defaults(a);
    setState(() {
      _archetype = a;
      if (now == null) return;
      final lo = _ddMin.text.trim();
      final hi = _ddMax.text.trim();
      final asBefore = before != null && lo == '${before.minPct}' && hi == '${before.maxPct}';
      if ((lo.isEmpty && hi.isEmpty) || asBefore) {
        _ddMin.text = '${now.minPct}';
        _ddMax.text = '${now.maxPct}';
      }
      if (!_roleTouched && InvestCheckups.intent.containsKey(now.role)) _intent = now.role;
    });
  }

  Msg _say(Failure f) => switch (f.code) {
    _ when f.kind == FailureKind.offline => InvestCheckups.writeOffline,
    'checkup_text' => InvestCheckups.thesisInvalid,
    'checkup_exists' => InvestCheckups.exists,
    'drawdown_range' => InvestThesis.drawdownInvalid,
    'driver_text' || 'driver_category' => InvestThesis.driverInvalid,
    'drivers_max' => InvestThesis.driversMax,
    'invalid_date' => InvestThesis.dateInvalid,
    'not_betting_text' => InvestThesis.notBettingInvalid,
    _ => failureMessage(f),
  };

  /// What's wrong before anything is sent, or null.
  Msg? _check(String thesis, List<DriverInput> drivers) {
    if (_wrongDates) return InvestThesis.dateInvalid;
    if (thesis.isEmpty || thesis.characters.length > 4000) return InvestCheckups.thesisInvalid;
    final lo = _ddMin.text.trim();
    final hi = _ddMax.text.trim();
    if (lo.isNotEmpty || hi.isNotEmpty) {
      final a = int.tryParse(lo);
      final b = int.tryParse(hi);
      if (a == null || b == null || a < 0 || b > 100 || a > b) return InvestThesis.drawdownInvalid;
    }
    if (drivers.any((d) => d.text.characters.length > 240)) return InvestThesis.driverInvalid;
    if (_notBetting.text.trim().characters.length > 600) return InvestThesis.notBettingInvalid;
    return null;
  }

  Future<void> _save() async {
    final thesis = _thesis.text.trim();
    final drivers = [for (final d in _drivers) ?d.input()];
    if (_check(thesis, drivers) case final e?) {
      setState(() => _error = e);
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
              archetype: _archetype,
              drivers: drivers,
              drawdownMin: _text(_ddMin),
              drawdownMax: _text(_ddMax),
              reviewKind: _reviewKind,
              reviewDate: _reviewKind == null ? null : _reviewDate,
              notBettingOn: _text(_notBetting),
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

  Widget _note(BuildContext context, Msg text, {Map<String, String> args = const {}}) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: Text(
      context.tf(text, args),
      style: TextStyle(color: DutivaTokens.of(context).text3, fontSize: TypeScale.bodySmall),
    ),
  );

  Widget _heading(BuildContext context, Msg text) => Padding(
    padding: const EdgeInsets.only(top: Space.sm, bottom: Space.xs),
    child: Text(context.t(text), style: const TextStyle(fontWeight: FontWeight.w600)),
  );

  Widget _driver(BuildContext context, int i, _DriverDraft d) {
    final t = DutivaTokens.of(context);
    return Container(
      key: ValueKey('driver-$i'),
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('driver-text-$i'),
                  controller: d.text,
                  maxLength: 240,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: context.t(InvestThesis.driverText),
                    hintText: context.t(InvestThesis.driverHint),
                  ),
                ),
              ),
              IconButton(
                key: ValueKey('driver-remove-$i'),
                tooltip: context.t(InvestThesis.driverRemove),
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _drivers.removeAt(i).text.dispose();
                      }),
                icon: Icon(LucideIcons.x, size: 18, color: t.text3),
              ),
            ],
          ),
          _dropdown<String>(
            context,
            InvestThesis.driverCategory,
            {
              for (final MapEntry(key: k, value: m) in InvestThesis.category.entries)
                k: context.t(m),
            },
            d.category,
            _busy ? null : (v) => setState(() => d.category = v),
            key: ValueKey('driver-category-$i'),
          ),
          DateInput(
            fieldKey: ValueKey('driver-date-$i'),
            label: context.t(InvestThesis.driverDate),
            value: d.date,
            enabled: !_busy,
            onChanged: (v) => setState(() => d.date = v),
            onValidityChanged: (wrong) => setState(() => d.dateWrong = wrong),
            readable: (iso) => _readableDay(context, iso),
            text: _dateText(context),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final existing = widget.existing;
    final number = const TextInputType.numberWithOptions();
    final hint = InvestThesis.archetypeHint[_archetype];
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
          TextField(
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
          Padding(
            padding: const EdgeInsets.only(top: Space.xs, bottom: Space.md),
            child: Text(
              context.tf(InvestThesis.wordCount, {'n': '$_words'}),
              key: const ValueKey('checkup-words'),
              style: TextStyle(
                color: _words >= 60 && _words <= 120 ? t.text3 : t.status('drifting'),
                fontSize: TypeScale.bodySmall,
              ),
            ),
          ),
          _dropdown<String>(
            context,
            InvestThesis.kindOfBet,
            _orNone(context, InvestThesis.archetype),
            _archetype ?? '',
            _busy ? null : (v) => _pickArchetype(v.isEmpty ? null : v),
            key: const ValueKey('checkup-archetype'),
          ),
          if (hint != null) _note(context, hint),
          _dropdown<String>(
            context,
            InvestCheckups.roleLabel,
            {
              for (final MapEntry(key: k, value: m) in InvestCheckups.intent.entries)
                k: context.t(m),
            },
            _intent,
            _busy
                ? null
                : (v) => setState(() {
                    _intent = v;
                    _roleTouched = true;
                  }),
            key: const ValueKey('checkup-role'),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('checkup-drop-from'),
                  controller: _ddMin,
                  keyboardType: number,
                  decoration: InputDecoration(labelText: context.t(InvestThesis.drawdownFrom)),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: TextField(
                  key: const ValueKey('checkup-drop-to'),
                  controller: _ddMax,
                  keyboardType: number,
                  decoration: InputDecoration(labelText: context.t(InvestThesis.drawdownTo)),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          _note(context, InvestThesis.drawdownHint),
          _heading(context, InvestThesis.drivers),
          _note(context, InvestThesis.driversIntro),
          for (final (i, d) in _drivers.indexed) _driver(context, i, d),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('driver-add'),
              onPressed: _busy || _drivers.length >= 4
                  ? null
                  : () => setState(() => _drivers.add(_DriverDraft())),
              icon: const Icon(LucideIcons.plus, size: 16),
              label: Text(context.t(InvestThesis.driverAdd)),
            ),
          ),
          if (_drivers.length >= 4) _note(context, InvestThesis.driversMax),
          _heading(context, InvestThesis.nextReview),
          _dropdown<String>(
            context,
            InvestThesis.nextReview,
            _orNone(context, InvestThesis.reviewKind),
            _reviewKind ?? '',
            _busy
                ? null
                : (v) => setState(() {
                    _reviewKind = v.isEmpty ? null : v;
                    if (_reviewKind == null) _reviewDateWrong = false;
                  }),
            key: const ValueKey('checkup-review'),
          ),
          if (_reviewKind case final kind?) ...[
            DateInput(
              fieldKey: const ValueKey('checkup-review-date'),
              label: context.t(kind == 'earnings' ? InvestThesis.resultsOn : InvestThesis.reviewOn),
              value: _reviewDate,
              enabled: !_busy,
              onChanged: (v) => setState(() => _reviewDate = v),
              onValidityChanged: (wrong) => setState(() => _reviewDateWrong = wrong),
              readable: (iso) => _readableDay(context, iso),
              text: _dateText(context),
            ),
            const SizedBox(height: Space.xs),
            if (kind == 'earnings') _note(context, InvestThesis.resultsHint),
          ],
          const SizedBox(height: Space.sm),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: TextField(
              key: const ValueKey('checkup-not-betting'),
              controller: _notBetting,
              maxLength: 600,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: context.t(InvestThesis.notBettingOn),
                hintText: context.t(InvestThesis.notBettingHint),
              ),
            ),
          ),
          if (_new) _note(context, InvestCheckups.newNote),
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
                onPressed: _busy || _wrongDates ? null : _save,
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

// ── a business check, with how it's measured ──────────────────────────

/// Writes a business check on [checkup]: a new one, or a change to
/// [existing]. The question is what the holder answers; how it's
/// measured (what it tests, the measure and level, how long, where it's
/// reported) lets the daily check read it from the business, never
/// from the price. Loosening a reached one is a rewrite: the form asks
/// why.
class CheckForm extends StatefulWidget {
  const CheckForm({super.key, required this.book, required this.checkup, this.existing});
  final Book book;
  final Checkup checkup;
  final BusinessCheck? existing;

  @override
  State<CheckForm> createState() => _CheckFormState();
}

class _CheckFormState extends State<CheckForm> {
  late final _question = TextEditingController(text: widget.existing?.question ?? '');
  late String _bucket = widget.existing?.bucket ?? 'drift';
  late String? _driver = widget.checkup.drivers.any((d) => d.id == widget.existing?.driverId)
      ? widget.existing?.driverId
      : null;
  late final _metric = TextEditingController(text: widget.existing?.metric ?? '');
  late String? _op = widget.existing?.operator_;
  late final _level = TextEditingController(text: widget.existing?.threshold ?? '');
  late final _unit = TextEditingController(text: widget.existing?.unit ?? '');
  late String? _persistence = widget.existing?.persistence;
  late String? _source = widget.existing?.source;
  late final _ownLabel = TextEditingController(text: widget.existing?.ownLabel ?? '');
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_question, _metric, _level, _unit, _ownLabel]) {
      c.dispose();
    }
    super.dispose();
  }

  CheckInput _input() => CheckInput(
    id: widget.existing?.id,
    bucket: _bucket,
    question: _question.text.trim(),
    label: _text(_ownLabel),
    driverId: _driver,
    metric: _text(_metric),
    operator_: _op,
    threshold: _text(_level),
    unit: _text(_unit),
    persistence: _persistence,
    source: _source,
  );

  /// The check as it will read, for "Reads as:".
  BusinessCheck _preview() {
    final i = _input();
    return BusinessCheck(
      id: '',
      bucket: i.bucket,
      question: i.question,
      dueAt: '',
      due: false,
      metric: i.metric,
      operator_: i.operator_,
      threshold: i.threshold,
      unit: i.unit,
      persistence: i.persistence,
      source: i.source,
      ownLabel: i.label,
    );
  }

  Msg _say(Failure f) => switch (f.code) {
    _ when f.kind == FailureKind.offline => InvestCheckups.writeOffline,
    'check_question' || 'check_label' => InvestCheckups.questionInvalid,
    'check_max' => InvestCheckups.max,
    'check_metric' || 'check_threshold' || 'check_unit' => InvestThesis.measureTooLong,
    _ => failureMessage(f),
  };

  Future<void> _save() async {
    final q = _question.text.trim();
    if (q.isEmpty || q.characters.length > 200) {
      setState(() => _error = InvestCheckups.questionInvalid);
      return;
    }
    final input = _input();
    final messenger = ScaffoldMessenger.of(context);
    final done = context.t(InvestThesis.checkSaved);
    setState(() {
      _busy = true;
      _error = null;
    });
    String? reason;
    try {
      while (mounted) {
        try {
          await widget.book.saveCheck(widget.checkup.id, input, reason: reason);
          Feel.commit();
          if (mounted) Navigator.of(context).pop();
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(done)));
          return;
        } on Failure catch (f) {
          if (!mounted) return;
          // A reached one loosened: a rewrite, and its reason is kept.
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

  Widget _group(BuildContext context, Msg title) => Padding(
    padding: const EdgeInsets.only(top: Space.sm, bottom: Space.sm),
    child: Text(context.t(title), style: const TextStyle(fontWeight: FontWeight.w600)),
  );

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final existing = widget.existing;
    final drivers = widget.checkup.drivers;
    final readsAs = triggerDetail(context, _preview());
    void changed(_) => setState(() {});
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(
            context,
            '${context.t(existing == null ? InvestCheckups.add : InvestThesis.editCheck)} · '
            '${widget.checkup.symbol}',
          ),
          _group(context, InvestThesis.askGroup),
          TextField(
            key: const ValueKey('check-question'),
            controller: _question,
            maxLength: 200,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: context.t(InvestCheckups.questionLabel),
              hintText: context.t(InvestCheckups.questionHint),
            ),
          ),
          const SizedBox(height: Space.sm),
          _label(context, InvestCheckups.kindLabel),
          _choice<String>(
            {
              'break': context.t(InvestCheckups.kindBreak),
              'drift': context.t(InvestCheckups.kindDrift),
            },
            _bucket,
            _busy ? null : (b) => setState(() => _bucket = b),
          ),
          if (drivers.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Text(
                context.t(InvestThesis.noDrivers),
                key: const ValueKey('check-no-drivers'),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            )
          else
            _dropdown<String>(
              context,
              InvestThesis.tests,
              {'': context.t(InvestThesis.choose), for (final d in drivers) d.id: d.text},
              _driver ?? '',
              _busy ? null : (v) => setState(() => _driver = v.isEmpty ? null : v),
              key: const ValueKey('check-driver'),
            ),
          _group(context, InvestThesis.measureGroup),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: TextField(
              key: const ValueKey('check-metric'),
              controller: _metric,
              onChanged: changed,
              decoration: InputDecoration(
                labelText: context.t(InvestThesis.metric),
                hintText: context.t(InvestThesis.metricHint),
              ),
            ),
          ),
          _dropdown<String>(
            context,
            InvestThesis.direction,
            _orNone(context, InvestThesis.operators),
            _op ?? '',
            _busy ? null : (v) => setState(() => _op = v.isEmpty ? null : v),
            key: const ValueKey('check-operator'),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  key: const ValueKey('check-level'),
                  controller: _level,
                  onChanged: changed,
                  decoration: InputDecoration(labelText: context.t(InvestThesis.level)),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                flex: 2,
                child: TextField(
                  key: const ValueKey('check-unit'),
                  controller: _unit,
                  onChanged: changed,
                  decoration: InputDecoration(
                    labelText: context.t(InvestThesis.unit),
                    hintText: context.t(InvestThesis.unitHint),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          _dropdown<String>(
            context,
            InvestThesis.howLong,
            _orNone(context, InvestThesis.persistence),
            _persistence ?? '',
            _busy ? null : (v) => setState(() => _persistence = v.isEmpty ? null : v),
            key: const ValueKey('check-persistence'),
          ),
          _dropdown<String>(
            context,
            InvestThesis.whereReported,
            _orNone(context, InvestThesis.source),
            _source ?? '',
            _busy ? null : (v) => setState(() => _source = v.isEmpty ? null : v),
            key: const ValueKey('check-source'),
          ),
          if (readsAs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Text(
                context.tf(InvestThesis.readsAs, {'what': readsAs}),
                key: const ValueKey('check-reads-as'),
                style: TextStyle(color: t.text2),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: TextField(
              key: const ValueKey('check-label'),
              controller: _ownLabel,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: context.t(InvestThesis.ownWords),
                hintText: context.t(InvestThesis.ownWordsHint),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Text(
              context.t(InvestThesis.priceNote),
              style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
            ),
          ),
          if (_error case final e?) _errorLine(context, context.tf(e, {'n': '8'}), 'check-error'),
          _Actions(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t(InvestCheckups.cancel)),
              ),
              const SizedBox(width: Space.sm),
              FilledButton(
                key: const ValueKey('check-save'),
                onPressed: _busy ? null : _save,
                child: Text(
                  context.t(existing == null ? InvestCheckups.save : InvestCheckups.saveIt),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── a goal ────────────────────────────────────────────────────────────

/// The goal measures read in percent points: 5 means 5%.
const _pctGoals = {'cash_pct', 'max_weight_pct', 'unrealized_gain_pct', 'thesis_coverage'};

/// Writes a goal (what the money is for), or changes or removes
/// [existing]. New criteria clear the standing verdict until the daily
/// check measures it again.
class GoalForm extends StatefulWidget {
  const GoalForm({super.key, required this.book, this.existing});
  final Book book;
  final InvestGoal? existing;

  @override
  State<GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends State<GoalForm> {
  late final _name = TextEditingController(text: widget.existing?.title ?? '');
  late String _metric = widget.existing?.metric ?? 'cash_pct';
  late String _op = widget.existing?.op ?? 'gte';
  late final _target = TextEditingController(text: widget.existing?.target ?? '');
  late String? _deadline = switch (widget.existing?.deadline) {
    final d? when d.length >= 10 => d.substring(0, 10),
    final d => d,
  };
  Msg? _error;
  bool _busy = false;
  bool _deadlineWrong = false;

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    super.dispose();
  }

  Msg _say(Failure f) => switch (f.code) {
    _ when f.kind == FailureKind.offline => InvestCheckups.writeOffline,
    'goal_title' => InvestThesis.goalTitleInvalid,
    'goal_target' => InvestThesis.goalTargetInvalid,
    'invalid_date' => InvestThesis.dateInvalid,
    _ => failureMessage(f),
  };

  Future<void> _write(Future<void> Function() write, Msg done) async {
    final messenger = ScaffoldMessenger.of(context);
    final said = context.t(done);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await write();
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(said)));
    } on Failure catch (f) {
      if (mounted) setState(() => _error = _say(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final title = _name.text.trim();
    if (_deadlineWrong) {
      setState(() => _error = InvestThesis.dateInvalid);
      return;
    }
    if (title.isEmpty || title.characters.length > 200) {
      setState(() => _error = InvestThesis.goalTitleInvalid);
      return;
    }
    final target = _target.text.replaceAll(RegExp(r'[\s  $%]'), '').replaceAll(',', '.');
    if (double.tryParse(target) == null) {
      setState(() => _error = InvestThesis.goalTargetInvalid);
      return;
    }
    final goal = GoalInput(
      id: widget.existing?.id,
      title: title,
      metric: _metric,
      op: _op,
      target: target,
      deadline: _deadline,
    );
    await _write(() => widget.book.saveGoal(goal), InvestThesis.goalSaved);
  }

  Future<void> _delete() async {
    final g = widget.existing!;
    final ok = await confirm(
      context,
      title: context.tf(InvestThesis.goalDeleteAsk, {'name': g.title}),
      body: context.t(InvestThesis.goalDeleteBody),
      confirmLabel: context.t(InvestThesis.goalDelete),
      cancelLabel: context.t(InvestCheckups.cancel),
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _write(() => widget.book.deleteGoal(g.id), InvestThesis.goalDeleted);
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
            context.t(existing == null ? InvestThesis.goalAdd : InvestThesis.goalEdit),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: TextField(
              key: const ValueKey('goal-title'),
              controller: _name,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: context.t(InvestThesis.goalName)),
            ),
          ),
          _dropdown<String>(
            context,
            InvestThesis.goalWhat,
            {
              for (final MapEntry(key: k, value: m) in InvestCheckups.metric.entries)
                k: context.t(m),
            },
            _metric,
            _busy ? null : (v) => setState(() => _metric = v),
            key: const ValueKey('goal-metric'),
          ),
          _label(context, InvestThesis.goalTarget),
          _choice<String>(
            {'gte': context.t(InvestThesis.goalAtLeast), 'lte': context.t(InvestThesis.goalAtMost)},
            _op,
            _busy ? null : (v) => setState(() => _op = v),
            key: const ValueKey('goal-op'),
          ),
          TextField(
            key: const ValueKey('goal-target'),
            controller: _target,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: InputDecoration(
              labelText: context.t(InvestCheckups.metric[_metric] ?? InvestThesis.goalTarget),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: Space.xs, bottom: Space.md),
            child: _pctGoals.contains(_metric)
                ? Text(
                    context.t(InvestThesis.goalPctNote),
                    style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                  )
                : null,
          ),
          DateInput(
            fieldKey: const ValueKey('goal-deadline'),
            label: context.t(InvestThesis.goalWhen),
            value: _deadline,
            enabled: !_busy,
            onChanged: (v) => setState(() => _deadline = v),
            onValidityChanged: (wrong) => setState(() => _deadlineWrong = wrong),
            readable: (iso) => _readableDay(context, iso),
            text: _dateText(context),
          ),
          Padding(
            padding: const EdgeInsets.only(top: Space.xs, bottom: Space.md),
            child: Text(
              context.t(InvestThesis.goalWhenHint),
              style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
            ),
          ),
          if (_error case final e?) _errorLine(context, context.t(e), 'goal-error'),
          _Actions(
            delete: existing == null
                ? null
                : TextButton(
                    key: const ValueKey('goal-delete'),
                    style: TextButton.styleFrom(foregroundColor: t.neg),
                    onPressed: _busy ? null : _delete,
                    child: Text(context.t(InvestThesis.goalDelete)),
                  ),
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t(InvestCheckups.cancel)),
              ),
              const SizedBox(width: Space.sm),
              FilledButton(
                key: const ValueKey('goal-save'),
                onPressed: _busy || _deadlineWrong ? null : _save,
                child: Text(context.t(InvestCheckups.saveIt)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── a topic ───────────────────────────────────────────────────────────

/// Writes a topic (something outside the holdings that could move
/// them), or changes or removes [existing]. [holdings] are the symbols
/// to tick; none ticked is the whole portfolio.
class TopicForm extends StatefulWidget {
  const TopicForm({super.key, required this.book, required this.holdings, this.existing});
  final Book book;
  final List<String> holdings;
  final ScanTopic? existing;

  @override
  State<TopicForm> createState() => _TopicFormState();
}

class _TopicFormState extends State<TopicForm> {
  late String _theme = widget.existing?.theme ?? 'economy';
  late String _direction = widget.existing?.direction ?? 'monitor';
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late final _ticked = {...?widget.existing?.symbols};
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Msg _say(Failure f) => switch (f.code) {
    _ when f.kind == FailureKind.offline => InvestCheckups.writeOffline,
    'topic_note' => InvestThesis.topicNoteInvalid,
    _ => failureMessage(f),
  };

  Future<void> _write(Future<void> Function() write, Msg done) async {
    final messenger = ScaffoldMessenger.of(context);
    final said = context.t(done);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await write();
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(said)));
    } on Failure catch (f) {
      if (mounted) setState(() => _error = _say(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_note.text.trim().characters.length > 200) {
      setState(() => _error = InvestThesis.topicNoteInvalid);
      return;
    }
    final topic = TopicInput(
      id: widget.existing?.id,
      theme: _theme,
      direction: _direction,
      symbols: [
        for (final s in [...widget.holdings, ..._ticked.where((s) => !widget.holdings.contains(s))])
          if (_ticked.contains(s)) s,
      ],
      note: _text(_note),
    );
    await _write(() => widget.book.saveTopic(topic), InvestThesis.topicSaved);
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: context.t(InvestThesis.topicDeleteAsk),
      body: context.t(InvestThesis.topicDeleteBody),
      confirmLabel: context.t(InvestThesis.topicDelete),
      cancelLabel: context.t(InvestCheckups.cancel),
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _write(() => widget.book.deleteTopic(widget.existing!.id), InvestThesis.topicDeleted);
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final existing = widget.existing;
    final symbols = [...widget.holdings, ..._ticked.where((s) => !widget.holdings.contains(s))];
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(
            context,
            context.t(existing == null ? InvestThesis.topicAdd : InvestThesis.topicEdit),
          ),
          _dropdown<String>(
            context,
            InvestThesis.topicKind,
            {
              for (final MapEntry(key: k, value: m) in InvestCheckups.theme.entries)
                k: context.t(m),
            },
            _theme,
            _busy ? null : (v) => setState(() => _theme = v),
            key: const ValueKey('topic-theme'),
          ),
          _label(context, InvestThesis.topicEffect),
          _choice<String>(
            {
              for (final MapEntry(key: k, value: m) in InvestCheckups.direction.entries)
                k: context.t(m),
            },
            _direction,
            _busy ? null : (v) => setState(() => _direction = v),
            key: const ValueKey('topic-direction'),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: TextField(
              key: const ValueKey('topic-note'),
              controller: _note,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: context.t(InvestThesis.topicNote),
                hintText: context.t(InvestThesis.topicNoteHint),
              ),
            ),
          ),
          if (symbols.isNotEmpty) ...[
            _label(context, InvestThesis.topicHoldings),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                for (final s in symbols)
                  FilterChip(
                    key: ValueKey('topic-holding-$s'),
                    label: Text(s),
                    selected: _ticked.contains(s),
                    onSelected: _busy
                        ? null
                        : (on) => setState(() => on ? _ticked.add(s) : _ticked.remove(s)),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: Space.xs, bottom: Space.md),
              child: Text(
                context.t(InvestThesis.topicHoldingsHint),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            ),
          ],
          if (_error case final e?) _errorLine(context, context.t(e), 'topic-error'),
          _Actions(
            delete: existing == null
                ? null
                : TextButton(
                    key: const ValueKey('topic-delete'),
                    style: TextButton.styleFrom(foregroundColor: t.neg),
                    onPressed: _busy ? null : _delete,
                    child: Text(context.t(InvestThesis.topicDelete)),
                  ),
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t(InvestCheckups.cancel)),
              ),
              const SizedBox(width: Space.sm),
              FilledButton(
                key: const ValueKey('topic-save'),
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
